/*
 * ElanTech small square touch sensors (04f3:0c4f, 80x80, 4x4 mm)
 * Copyright (C) 2026 NitroByte (AngoraOS)
 * USB protocol: elan driver, Copyright (C) 2017 Igor Filatov
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */

#define FP_COMPONENT "elantouch"

#include <errno.h>
#include <fcntl.h>
#include <glib/gstdio.h>
#include <math.h>
#include <unistd.h>
#include "drivers_api.h"
#include "elantouch-match.h"

#define ET_STAGES 18
#define ET_THRESHOLD 0.69f
/* A touch is learned only when it matches clearly and shows something new */
#define ET_LEARN_SCORE 0.74f
#define ET_LEARN_OVERLAP 0.85f
#define ET_LEARN_MAX 12
#define ET_ID_LEN 16

#define ET_FRAMES 4             /* frames per attempt */
#define ET_ATTEMPTS 3           /* attempts while the finger stays */
#define ET_FINGER_MIN 2000      /* mean over the background with a finger on */
#define ET_CONTRAST_MIN 120.f
#define ET_BLANK_MEAN 5258
#define ET_BLANK_STD 250

#define ET_EP_OUT (0x1 | FPI_USB_ENDPOINT_OUT)
#define ET_EP_IN (0x3 | FPI_USB_ENDPOINT_IN)
#define ET_EP_IMG (0x2 | FPI_USB_ENDPOINT_IN)
#define ET_TIMEOUT 2000

struct _FpiDeviceElantouch
{
  FpDevice   parent;

  guint16    background[ET_SIZE];
  gboolean   have_background;
  /* enrolling */
  GPtrArray *images;
  guint      same_place;
};

G_DECLARE_FINAL_TYPE (FpiDeviceElantouch, fpi_device_elantouch, FPI, DEVICE_ELANTOUCH, FpDevice)
G_DEFINE_TYPE (FpiDeviceElantouch, fpi_device_elantouch, FP_TYPE_DEVICE)

static const FpIdEntry id_table[] = {
  { .vid = 0x04f3, .pid = 0x0c4f },
  { .vid = 0, .pid = 0, .driver_data = 0 },
};

/* One touch. Runs in a thread, which owns the sensor until it ends. */
typedef struct
{
  GPtrArray *templates;         /* GVariant of each candidate, NULL to enroll */
  gchar     *state_dir;
  gint       match;             /* index of the matching template or -1 */
  gint8      image[ET_SIZE];
} Touch;

static void
touch_free (Touch *touch)
{
  g_clear_pointer (&touch->templates, g_ptr_array_unref);
  g_free (touch->state_dir);
  g_free (touch);
}

/* ---- sensor ---- */

static gboolean
et_write (GUsbDevice *usb, guint8 a, guint8 b, GError **error)
{
  guint8 cmd[2] = { a, b };

  /* never cancelled: a half sent command confuses the sensor */
  return g_usb_device_bulk_transfer (usb, ET_EP_OUT, cmd, 2, NULL, ET_TIMEOUT, NULL, error);
}

static gboolean
et_cmd (GUsbDevice *usb, guint8 a, guint8 b, guint8 *reply, gsize len, guint timeout, GError **error)
{
  gsize got = 0;

  if (!et_write (usb, a, b, error))
    return FALSE;
  if (!g_usb_device_bulk_transfer (usb, ET_EP_IN, reply, len, &got, timeout, NULL, error))
    return FALSE;
  if (got != len)
    {
      g_propagate_error (error, fpi_device_error_new_msg (FP_DEVICE_ERROR_PROTO, "Short reply"));
      return FALSE;
    }
  return TRUE;
}

static gboolean
et_frame (GUsbDevice *usb, guint16 *frame, GError **error)
{
  gsize done = 0, got = 0;

  if (!et_write (usb, 0x00, 0x09, error))
    return FALSE;
  while (done < ET_SIZE * 2)
    {
      if (!g_usb_device_bulk_transfer (usb, ET_EP_IMG, (guint8 *) frame + done, ET_SIZE * 2 - done,
                                       &got, ET_TIMEOUT, NULL, error))
        return FALSE;
      if (got == 0)
        {
          g_propagate_error (error, fpi_device_error_new_msg (FP_DEVICE_ERROR_PROTO, "Short image"));
          return FALSE;
        }
      done += got;
    }
  for (gsize i = 0; i < ET_SIZE; i++)
    frame[i] = GUINT16_FROM_LE (frame[i]);
  return TRUE;
}

static void
et_stats (const guint16 *frame, gdouble *mean, gdouble *std)
{
  gdouble s = 0, s2 = 0;

  for (gsize i = 0; i < ET_SIZE; i++)
    {
      s += frame[i];
      s2 += (gdouble) frame[i] * frame[i];
    }
  *mean = s / ET_SIZE;
  *std = sqrt (MAX (0, s2 / ET_SIZE - *mean * *mean));
}

/* 1: finger on, 0: no finger within timeout, -1: error */
static gint
et_finger (GUsbDevice *usb, guint timeout, GError **error)
{
  g_autoptr(GError) err = NULL;
  guint8 r = 0;

  if (!et_cmd (usb, 0x40, 0x3f, &r, 1, timeout, &err))
    {
      if (g_error_matches (err, G_USB_DEVICE_ERROR, G_USB_DEVICE_ERROR_TIMED_OUT))
        return 0;
      g_propagate_error (error, g_steal_pointer (&err));
      return -1;
    }
  return r == 0x55;
}

/* Take the empty image and calibrate, unless a finger is already there */
static gboolean
et_prepare (FpiDeviceElantouch *self, GUsbDevice *usb, gboolean *finger, GError **error)
{
  guint16 frame[ET_SIZE];
  gdouble mean, std;
  guint8 r[2];

  *finger = FALSE;
  for (gint try = 0; try < 3; try++)
    {
      gboolean busy = FALSE;

      if (!et_frame (usb, frame, error))
        return FALSE;
      et_stats (frame, &mean, &std);
      if (mean > ET_BLANK_MEAN + ET_FINGER_MIN / 2 && std > ET_BLANK_STD)
        {
          *finger = TRUE;
          return TRUE;
        }
      if (!et_cmd (usb, 0x40, 0x24, r, 2, ET_TIMEOUT, error))
        return FALSE;
      if (std <= ET_BLANK_STD && fabs (mean - (r[0] * 0xff + r[1])) <= 500)
        {
          memcpy (self->background, frame, sizeof (frame));
          self->have_background = TRUE;
          return TRUE;
        }
      for (gint i = 0; i < 30; i++)
        {
          if (!et_cmd (usb, 0x40, 0x23, r, 1, ET_TIMEOUT, error))
            return FALSE;
          if (busy && r[0] == 0x03)
            break;
          busy |= r[0] == 0x01;
          g_usleep (50000);
        }
    }
  return TRUE;
}

/* ---- templates ---- */

static GPtrArray *
template_images (GVariant *data, gchar **id)
{
  GPtrArray *images = g_ptr_array_new_with_free_func (g_free);
  g_autoptr(GVariant) idv = NULL;
  g_autoptr(GVariant) list = NULL;
  const guint8 *raw;
  gsize len;
  guint8 version;

  *id = NULL;
  if (!data || !g_variant_is_of_type (data, G_VARIANT_TYPE ("(yayaay)")))
    return images;
  g_variant_get (data, "(y@ay@aay)", &version, &idv, &list);
  raw = g_variant_get_fixed_array (idv, &len, 1);
  if (version != 1 || len != ET_ID_LEN)
    return images;
  *id = g_malloc0 (2 * ET_ID_LEN + 1);
  for (gsize i = 0; i < ET_ID_LEN; i++)
    g_snprintf (*id + 2 * i, 3, "%02x", raw[i]);
  for (gsize i = 0; i < g_variant_n_children (list); i++)
    {
      g_autoptr(GVariant) child = g_variant_get_child_value (list, i);

      raw = g_variant_get_fixed_array (child, &len, 1);
      if (len == ET_SIZE)
        g_ptr_array_add (images, g_memdup2 (raw, len));
    }
  return images;
}

/* Images learned from successful matches, kept next to the prints of the
 * daemon in a file named after the random id inside the template. */
static gchar *
learned_path (const gchar *state_dir, const gchar *id)
{
  return state_dir && id ? g_build_filename (state_dir, ".elantouch", id, NULL) : NULL;
}

static void
learn (const gchar *path, const gchar *old, gsize old_len, const gint8 *image)
{
  g_autofree gchar *dir = g_path_get_dirname (path);
  g_autofree gchar *data = NULL;
  g_autoptr(GError) error = NULL;
  /* full: the oldest one goes */
  gsize skip = old_len >= ET_LEARN_MAX * ET_SIZE ? old_len - (ET_LEARN_MAX - 1) * ET_SIZE : 0;

  if (g_mkdir_with_parents (dir, 0700) != 0)
    return;
  data = g_malloc (old_len - skip + ET_SIZE);
  if (old_len > skip)
    memcpy (data, old + skip, old_len - skip);
  memcpy (data + old_len - skip, image, ET_SIZE);
  if (!g_file_set_contents_full (path, data, old_len - skip + ET_SIZE,
                                 G_FILE_SET_CONTENTS_CONSISTENT, 0600, &error))
    fp_dbg ("could not save the learned image: %s", error->message);
}

static gint
match_templates (Touch *touch, const gint8 *image)
{
  EtProbe *probe = et_probe_new (image);
  gint found = -1;

  for (guint i = 0; i < touch->templates->len && found < 0; i++)
    {
      g_autofree gchar *id = NULL;
      g_autoptr(GPtrArray) images = template_images (g_ptr_array_index (touch->templates, i), &id);
      g_autofree gchar *path = learned_path (touch->state_dir, id);
      g_autofree gchar *learned = NULL;
      gsize len = 0;
      gfloat best = 0, overlap = 0;

      if (images->len && path && g_file_get_contents (path, &learned, &len, NULL))
        {
          len -= len % ET_SIZE;
          for (gsize o = 0; o < len; o += ET_SIZE)
            g_ptr_array_add (images, g_memdup2 (learned + o, ET_SIZE));
        }
      for (guint j = 0; j < images->len; j++)
        {
          EtResult r = et_probe_match (probe, g_ptr_array_index (images, j));

          best = MAX (best, r.score);
          if (r.score >= ET_THRESHOLD)
            overlap = MAX (overlap, r.overlap);
          if (r.score >= ET_LEARN_SCORE && r.overlap >= ET_LEARN_OVERLAP)
            break;
        }
      fp_dbg ("template %u: %u images, score %.2f", i, images->len, best);
      if (best >= ET_THRESHOLD)
        found = i;
      if (path && best >= ET_LEARN_SCORE && overlap < ET_LEARN_OVERLAP)
        learn (path, learned, len, image);
    }
  et_probe_free (probe);
  return found;
}

/* ---- one touch ---- */

/* The clearest of the next frames. FALSE: error, or no usable frame (no error set). */
static gboolean
et_image (FpiDeviceElantouch *self, GUsbDevice *usb, gint8 *image, gboolean *lifted, GError **error)
{
  guint16 frame[ET_SIZE];
  gfloat best = 0;

  for (gint i = 0; i < ET_FRAMES && !*lifted; i++)
    {
      gint8 out[ET_SIZE];
      gdouble mean, std;
      gfloat contrast;
      gint on = et_finger (usb, 200, error);

      if (on < 0)
        return FALSE;
      if (!on)
        {
          *lifted = TRUE;
          break;
        }
      if (!et_frame (usb, frame, error))
        return FALSE;
      et_stats (frame, &mean, &std);
      if (mean < ET_BLANK_MEAN + ET_FINGER_MIN)
        continue;
      contrast = et_enhance (frame, self->have_background ? self->background : NULL, out);
      if (contrast > best)
        {
          best = contrast;
          memcpy (image, out, sizeof (out));
        }
    }
  fp_dbg ("contrast %.0f", best);
  return best >= ET_CONTRAST_MIN;
}

static gboolean
et_touch (FpiDeviceElantouch *self, GUsbDevice *usb, Touch *touch, GCancellable *cancellable, GError **error)
{
  gboolean finger = FALSE, lifted = FALSE, usable = FALSE;
  gint on = 0;

  while (!on)
    {
      if (g_cancellable_set_error_if_cancelled (cancellable, error) ||
          !et_prepare (self, usb, &finger, error) ||
          !et_write (usb, 0x40, 0x31, error))
        return FALSE;
      if (finger && !touch->templates)
        {
          /* enrolling: the finger has to be lifted between touches */
          on = 0;
          g_usleep (50000);
          if (!et_write (usb, 0x00, 0x0b, error))
            return FALSE;
          continue;
        }
      /* short waits, so that cancelling does not have to break a transfer */
      for (gint i = 0; i < 10 && !on; i++)
        {
          if (g_cancellable_set_error_if_cancelled (cancellable, error))
            return FALSE;
          on = et_finger (usb, 300, error);
          if (on < 0)
            return FALSE;
        }
      if (!on && !et_write (usb, 0x00, 0x0b, error))
        return FALSE;
    }

  for (gint i = 0; i < ET_ATTEMPTS && !lifted; i++)
    {
      g_autoptr(GError) err = NULL;

      if (g_cancellable_set_error_if_cancelled (cancellable, error))
        return FALSE;
      if (!et_image (self, usb, touch->image, &lifted, &err))
        {
          if (err)
            {
              g_propagate_error (error, g_steal_pointer (&err));
              return FALSE;
            }
          continue;
        }
      usable = TRUE;
      if (!touch->templates)
        return TRUE;
      touch->match = match_templates (touch, touch->image);
      if (touch->match >= 0)
        return TRUE;
    }
  if (!usable)
    {
      g_propagate_error (error, fpi_device_retry_new (FP_DEVICE_RETRY_TOO_SHORT));
      return FALSE;
    }
  return TRUE;
}

static void
touch_thread (GTask *task, gpointer source, gpointer data, GCancellable *cancellable)
{
  FpiDeviceElantouch *self = source;
  GUsbDevice *usb = fpi_device_get_usb_device (FP_DEVICE (self));
  Touch *touch = data;
  GError *error = NULL;
  gboolean ok = FALSE;

  for (gint try = 0; try < 3; try++)
    {
      g_clear_error (&error);
      ok = et_touch (self, usb, touch, cancellable, &error);
      et_write (usb, 0x00, 0x0b, NULL);
      if (ok || error->domain == FP_DEVICE_RETRY ||
          g_error_matches (error, G_IO_ERROR, G_IO_ERROR_CANCELLED) ||
          g_error_matches (error, G_USB_DEVICE_ERROR, G_USB_DEVICE_ERROR_NO_DEVICE))
        break;
      fp_warn ("sensor error, trying again: %s", error->message);
      g_usleep (200000);
    }
  if (ok)
    g_task_return_boolean (task, TRUE);
  else
    g_task_return_error (task, error);
}

static void
touch_start (FpDevice *device, GPtrArray *templates, GAsyncReadyCallback done)
{
  g_autoptr(GTask) task = g_task_new (device, fpi_device_get_cancellable (device), done, NULL);
  const gchar *dir = g_getenv ("STATE_DIRECTORY");
  Touch *touch = g_new0 (Touch, 1);

  touch->match = -1;
  touch->templates = templates;
  if (dir && g_path_is_absolute (dir) && !strchr (dir, ':'))
    touch->state_dir = g_strdup (dir);
  g_task_set_task_data (task, touch, (GDestroyNotify) touch_free);
  /* the thread checks the cancellable itself, it has to stop the sensor */
  g_task_set_return_on_cancel (task, FALSE);
  fpi_device_report_finger_status (device, FP_FINGER_STATUS_NEEDED);
  g_task_run_in_thread (task, touch_thread);
}

/* ---- libfprint ---- */

static void
et_open (FpDevice *device)
{
  GError *error = NULL;

  g_usb_device_claim_interface (fpi_device_get_usb_device (device), 0, 0, &error);
  fpi_device_open_complete (device, error);
}

static void
et_close (FpDevice *device)
{
  GError *error = NULL;

  g_usb_device_release_interface (fpi_device_get_usb_device (device), 0, 0, &error);
  fpi_device_close_complete (device, error);
}

static GPtrArray *
add_template (GPtrArray *list, FpPrint *print)
{
  GVariant *data = NULL;

  g_object_get (print, "fpi-data", &data, NULL);
  g_ptr_array_add (list, data ? data : g_variant_ref_sink (g_variant_new_boolean (FALSE)));
  return list;
}

static void
identify_done (GObject *source, GAsyncResult *res, gpointer user_data)
{
  FpDevice *device = FP_DEVICE (source);
  Touch *touch = g_task_get_task_data (G_TASK (res));
  GError *error = NULL;
  gboolean verify = fpi_device_get_current_action (device) == FPI_DEVICE_ACTION_VERIFY;

  g_task_propagate_boolean (G_TASK (res), &error);
  fpi_device_report_finger_status (device, FP_FINGER_STATUS_NONE);

  if (!error || error->domain == FP_DEVICE_RETRY)
    {
      if (verify)
        {
          fpi_device_verify_report (device, error ? FPI_MATCH_ERROR :
                                    touch->match >= 0 ? FPI_MATCH_SUCCESS : FPI_MATCH_FAIL,
                                    NULL, g_steal_pointer (&error));
        }
      else
        {
          GPtrArray *prints = NULL;

          fpi_device_get_identify_data (device, &prints);
          fpi_device_identify_report (device, touch->match >= 0 ? g_ptr_array_index (prints, touch->match) : NULL,
                                      NULL, g_steal_pointer (&error));
        }
    }
  if (verify)
    fpi_device_verify_complete (device, error);
  else
    fpi_device_identify_complete (device, error);
}

static void
et_verify (FpDevice *device)
{
  FpPrint *print = NULL;

  fpi_device_get_verify_data (device, &print);
  touch_start (device, add_template (g_ptr_array_new_with_free_func ((GDestroyNotify) g_variant_unref), print),
               identify_done);
}

static void
et_identify (FpDevice *device)
{
  GPtrArray *prints = NULL;
  GPtrArray *list = g_ptr_array_new_with_free_func ((GDestroyNotify) g_variant_unref);

  fpi_device_get_identify_data (device, &prints);
  for (guint i = 0; i < prints->len; i++)
    add_template (list, g_ptr_array_index (prints, i));
  touch_start (device, list, identify_done);
}

/* TRUE if the touch shows nothing that is not enrolled yet */
static gboolean
already_covered (FpiDeviceElantouch *self, const gint8 *image)
{
  EtProbe *probe = et_probe_new (image);
  gboolean covered = FALSE;

  for (guint i = 0; i < self->images->len && !covered; i++)
    {
      EtResult r = et_probe_match (probe, g_ptr_array_index (self->images, i));

      covered = r.score >= ET_THRESHOLD && r.overlap >= 0.92f;
    }
  et_probe_free (probe);
  return covered;
}

static void
enroll_done (GObject *source, GAsyncResult *res, gpointer user_data)
{
  FpDevice *device = FP_DEVICE (source);
  FpiDeviceElantouch *self = FPI_DEVICE_ELANTOUCH (source);
  Touch *touch = g_task_get_task_data (G_TASK (res));
  GError *error = NULL;
  FpPrint *print = NULL;
  GVariantBuilder list;
  guint8 id[ET_ID_LEN];

  g_task_propagate_boolean (G_TASK (res), &error);
  fpi_device_report_finger_status (device, FP_FINGER_STATUS_NONE);
  if (error && error->domain != FP_DEVICE_RETRY)
    {
      fpi_device_enroll_complete (device, NULL, error);
      return;
    }
  /* Ask for another place, but do not insist: the user may not manage it */
  if (!error && self->same_place < 2 && already_covered (self, touch->image))
    {
      self->same_place++;
      error = fpi_device_retry_new (FP_DEVICE_RETRY_REMOVE_FINGER);
    }
  else if (!error)
    {
      self->same_place = 0;
      g_ptr_array_add (self->images, g_memdup2 (touch->image, ET_SIZE));
    }
  fpi_device_enroll_progress (device, self->images->len, NULL, error);
  if (self->images->len < ET_STAGES)
    {
      touch_start (device, NULL, enroll_done);
      return;
    }

  for (gsize i = 0; i < ET_ID_LEN; i++)
    id[i] = g_random_int_range (0, 256);
  g_variant_builder_init (&list, G_VARIANT_TYPE ("aay"));
  for (guint i = 0; i < self->images->len; i++)
    g_variant_builder_add_value (&list, g_variant_new_fixed_array (G_VARIANT_TYPE_BYTE,
                                                                  g_ptr_array_index (self->images, i), ET_SIZE, 1));
  fpi_device_get_enroll_data (device, &print);
  fpi_print_set_type (print, FPI_PRINT_RAW);
  g_object_set (print, "fpi-data",
                g_variant_new ("(y@ay@aay)", 1,
                               g_variant_new_fixed_array (G_VARIANT_TYPE_BYTE, id, ET_ID_LEN, 1),
                               g_variant_builder_end (&list)), NULL);
  g_ptr_array_set_size (self->images, 0);
  fpi_device_enroll_complete (device, g_object_ref (print), NULL);
}

static void
et_enroll (FpDevice *device)
{
  FpiDeviceElantouch *self = FPI_DEVICE_ELANTOUCH (device);

  g_ptr_array_set_size (self->images, 0);
  self->same_place = 0;
  touch_start (device, NULL, enroll_done);
}

static void
fpi_device_elantouch_init (FpiDeviceElantouch *self)
{
  self->images = g_ptr_array_new_with_free_func (g_free);
}

static void
fpi_device_elantouch_finalize (GObject *object)
{
  g_ptr_array_unref (FPI_DEVICE_ELANTOUCH (object)->images);
  G_OBJECT_CLASS (fpi_device_elantouch_parent_class)->finalize (object);
}

static void
fpi_device_elantouch_class_init (FpiDeviceElantouchClass *klass)
{
  FpDeviceClass *dev_class = FP_DEVICE_CLASS (klass);

  G_OBJECT_CLASS (klass)->finalize = fpi_device_elantouch_finalize;

  dev_class->id = "elantouch";
  dev_class->full_name = "ElanTech Touch Fingerprint Sensor";
  dev_class->type = FP_DEVICE_TYPE_USB;
  dev_class->id_table = id_table;
  dev_class->scan_type = FP_SCAN_TYPE_PRESS;
  dev_class->nr_enroll_stages = ET_STAGES;
  /* The sensor is idle until touched; the simulated heat only locks users out */
  dev_class->temp_hot_seconds = -1;

  dev_class->open = et_open;
  dev_class->close = et_close;
  dev_class->enroll = et_enroll;
  dev_class->verify = et_verify;
  dev_class->identify = et_identify;

  fpi_device_class_auto_initialize_features (dev_class);
}
