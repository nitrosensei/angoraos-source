/*
 * Small-area touch matcher for ElanTech square sensors
 * Copyright (C) 2026 NitroByte (AngoraOS)
 *
 * An 80x80 (4x4 mm) image holds too few minutiae for NBIS. Instead the ridge
 * images themselves are compared: normalized cross-correlation over all
 * shifts (by FFT) and a range of rotations, weighted by the common area.
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "elantouch-match.h"

#define N 128
#define NN (N * N)
#define ROTATIONS 21
#define ROTATION_STEP 3
/* With 128 points, shifts up to 48 pixels do not wrap around */
#define MAX_SHIFT 48
#define MIN_OVERLAP 0.35f
#define SCALE 42.f

typedef struct { float re, im; } Cpx;

struct _EtProbe
{
  Cpx  *image[ROTATIONS];       /* spectrum of the rotated image */
  Cpx  *mask[ROTATIONS];        /* spectrum of its mask */
  float *area[ROTATIONS];       /* common area for each shift, in pixels */
  float *energy[ROTATIONS];     /* energy of the probe in the common area */
};

static void
fft1 (Cpx *a, int stride, const Cpx *tw, int inverse)
{
  Cpx t[N];

  for (int i = 0; i < N; i++)
    {
      int r = 0;
      for (int b = 1, j = i; b < N; b <<= 1, j >>= 1)
        r = (r << 1) | (j & 1);
      t[r] = a[i * stride];
    }
  for (int len = 2; len <= N; len <<= 1)
    {
      int half = len / 2, step = N / len;
      for (int k = 0; k < half; k++)
        {
          float wr = tw[k * step].re, wi = inverse ? -tw[k * step].im : tw[k * step].im;
          for (int i = k; i < N; i += len)
            {
              Cpx u = t[i], v = t[i + half];
              float re = v.re * wr - v.im * wi, im = v.re * wi + v.im * wr;
              t[i].re = u.re + re;
              t[i].im = u.im + im;
              t[i + half].re = u.re - re;
              t[i + half].im = u.im - im;
            }
        }
    }
  for (int i = 0; i < N; i++)
    a[i * stride] = t[i];
}

static void
fft2 (Cpx *a, int inverse)
{
  Cpx tw[N / 2];

  for (int i = 0; i < N / 2; i++)
    {
      tw[i].re = cosf (2 * (float) M_PI * i / N);
      tw[i].im = -sinf (2 * (float) M_PI * i / N);
    }
  for (int y = 0; y < N; y++)
    fft1 (a + y * N, 1, tw, inverse);
  for (int x = 0; x < N; x++)
    fft1 (a + x, N, tw, inverse);
}

/* spectrum of re + i * im, both ET_EDGE square images (im may be NULL) */
static Cpx *
spectrum (const float *re, const float *im)
{
  Cpx *f = calloc (NN, sizeof (Cpx));

  for (int y = 0; y < ET_EDGE; y++)
    for (int x = 0; x < ET_EDGE; x++)
      {
        f[y * N + x].re = re[y * ET_EDGE + x];
        f[y * N + x].im = im ? im[y * ET_EDGE + x] : 0;
      }
  fft2 (f, 0);
  return f;
}

/* a * conj (b) */
static void
cross (const Cpx *a, const Cpx *b, Cpx *out)
{
  for (int i = 0; i < NN; i++)
    {
      out[i].re = a[i].re * b[i].re + a[i].im * b[i].im;
      out[i].im = a[i].im * b[i].re - a[i].re * b[i].im;
    }
}

static void
blur (const float *in, float *out, float sigma)
{
  float k[33], sum = 0, tmp[ET_SIZE];
  int r = (int) ceilf (sigma * 4);

  if (r > 32)
    r = 32;
  for (int i = 0; i <= r; i++)
    {
      k[i] = expf (-0.5f * i * i / (sigma * sigma));
      sum += i ? 2 * k[i] : k[i];
    }
  for (int pass = 0; pass < 2; pass++)
    {
      const float *s = pass ? tmp : in;
      float *d = pass ? out : tmp;
      int along = pass ? ET_EDGE : 1, across = pass ? 1 : ET_EDGE;

      for (int l = 0; l < ET_EDGE; l++)
        for (int p = 0; p < ET_EDGE; p++)
          {
            float v = 0;
            for (int i = -r; i <= r; i++)
              {
                int q = p + i;
                if (q < 0)
                  q = -q - 1;
                if (q >= ET_EDGE)
                  q = 2 * ET_EDGE - 1 - q;
                v += k[abs (i)] * s[l * across + q * along];
              }
            d[l * across + p * along] = v / sum;
          }
    }
}

static int
cmp_float (const void *a, const void *b)
{
  float x = *(const float *) a, y = *(const float *) b;

  return (x > y) - (x < y);
}

float
et_enhance (const uint16_t *raw, const uint16_t *background, int8_t *out)
{
  float a[ET_SIZE], b[ET_SIZE], c[ET_SIZE], s[ET_SIZE], m;
  double sum = 0, sum2 = 0;

  for (int i = 0; i < ET_SIZE; i++)
    a[i] = (float) raw[i] - (background ? background[i] : 0);
  blur (a, b, 1);
  blur (a, c, 5);
  for (int i = 0; i < ET_SIZE; i++)
    {
      b[i] -= c[i];
      a[i] = b[i] * b[i];
      sum += b[i];
      sum2 += a[i];
    }
  blur (a, s, 7);
  for (int i = 0; i < ET_SIZE; i++)
    c[i] = s[i] = sqrtf (s[i]) + 1e-3f;
  qsort (c, ET_SIZE, sizeof (float), cmp_float);
  m = 0.15f * c[ET_SIZE / 2];
  for (int i = 0; i < ET_SIZE; i++)
    {
      float v = b[i] / (s[i] + m);
      v = v > 3 ? 3 : v < -3 ? -3 : v;
      out[i] = (int8_t) lrintf (v * SCALE);
    }
  sum /= ET_SIZE;
  return (float) sqrt (sum2 / ET_SIZE - sum * sum);
}

static float
cubic (float p0, float p1, float p2, float p3, float t)
{
  return p1 + 0.5f * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)));
}

static void
rotate (const int8_t *in, float degrees, float *out, float *mask)
{
  float c = cosf (degrees * (float) M_PI / 180), s = sinf (degrees * (float) M_PI / 180);
  float o = (ET_EDGE - 1) / 2.f;

#define AT(xx, yy) in[(yy) * ET_EDGE + (xx)]
  for (int y = 0; y < ET_EDGE; y++)
    for (int x = 0; x < ET_EDGE; x++)
      {
        float u = c * (x - o) - s * (y - o) + o, v = s * (x - o) + c * (y - o) + o;
        int i = y * ET_EDGE + x, x0 = (int) floorf (u), y0 = (int) floorf (v);

        out[i] = mask[i] = 0;
        if (degrees == 0)
          {
            out[i] = in[i] / SCALE;
            mask[i] = 1;
          }
        else if (x0 >= 1 && y0 >= 1 && x0 < ET_EDGE - 2 && y0 < ET_EDGE - 2)
          {
            float r[4];
            for (int j = 0; j < 4; j++)
              r[j] = cubic (AT (x0 - 1, y0 - 1 + j), AT (x0, y0 - 1 + j),
                            AT (x0 + 1, y0 - 1 + j), AT (x0 + 2, y0 - 1 + j), u - x0);
            out[i] = cubic (r[0], r[1], r[2], r[3], v - y0) / SCALE;
            mask[i] = 1;
          }
      }
#undef AT
}

EtProbe *
et_probe_new (const int8_t *image)
{
  EtProbe *p = calloc (1, sizeof (EtProbe));
  float img[ET_SIZE], mask[ET_SIZE], sq[ET_SIZE], full[ET_SIZE];
  Cpx *w, *t = malloc (NN * sizeof (Cpx));

  for (int i = 0; i < ET_SIZE; i++)
    full[i] = 1;
  w = spectrum (full, NULL);

  for (int k = 0; k < ROTATIONS; k++)
    {
      Cpx *e;

      rotate (image, (k - ROTATIONS / 2) * ROTATION_STEP, img, mask);
      for (int i = 0; i < ET_SIZE; i++)
        sq[i] = img[i] * img[i];
      p->image[k] = spectrum (img, NULL);
      p->mask[k] = spectrum (mask, NULL);
      p->area[k] = malloc (NN * sizeof (float));
      p->energy[k] = malloc (NN * sizeof (float));

      cross (w, p->mask[k], t);
      fft2 (t, 1);
      for (int i = 0; i < NN; i++)
        p->area[k][i] = t[i].re / NN;
      e = spectrum (sq, NULL);
      cross (w, e, t);
      fft2 (t, 1);
      for (int i = 0; i < NN; i++)
        p->energy[k][i] = t[i].re / NN;
      free (e);
    }
  free (w);
  free (t);
  return p;
}

void
et_probe_free (EtProbe *p)
{
  if (!p)
    return;
  for (int k = 0; k < ROTATIONS; k++)
    {
      free (p->image[k]);
      free (p->mask[k]);
      free (p->area[k]);
      free (p->energy[k]);
    }
  free (p);
}

EtResult
et_probe_match (const EtProbe *p, const int8_t *tmpl)
{
  EtResult best = { 0, 0, 0 };
  float img[ET_SIZE], sq[ET_SIZE];
  Cpx *f, *g, *t = malloc (NN * sizeof (Cpx));

  for (int i = 0; i < ET_SIZE; i++)
    {
      img[i] = tmpl[i] / SCALE;
      sq[i] = img[i] * img[i];
    }
  f = spectrum (img, NULL);
  g = spectrum (sq, NULL);

  for (int k = 0; k < ROTATIONS; k++)
    {
      const Cpx *a = p->image[k], *m = p->mask[k];

      /* two real correlations in one transform: f x image + i * (g x mask) */
      for (int i = 0; i < NN; i++)
        {
          float cr = f[i].re * a[i].re + f[i].im * a[i].im, ci = f[i].im * a[i].re - f[i].re * a[i].im;
          float er = g[i].re * m[i].re + g[i].im * m[i].im, ei = g[i].im * m[i].re - g[i].re * m[i].im;
          t[i].re = cr - ei;
          t[i].im = ci + er;
        }
      fft2 (t, 1);
      for (int dy = -MAX_SHIFT; dy <= MAX_SHIFT; dy++)
        for (int dx = -MAX_SHIFT; dx <= MAX_SHIFT; dx++)
          {
            int i = (dy & (N - 1)) * N + (dx & (N - 1));
            float n = p->area[k][i] / ET_SIZE, c = t[i].re / NN, d, r, s;

            if (n < MIN_OVERLAP || c <= 0)
              continue;
            d = t[i].im / NN * p->energy[k][i];
            if (d < 1)
              continue;
            r = c / sqrtf (d);
            s = r * sqrtf (sqrtf (n));
            if (s > best.score)
              {
                best.score = s;
                best.corr = r;
                best.overlap = n;
              }
          }
    }
  free (f);
  free (g);
  free (t);
  return best;
}
