// AngoraOS: Electron uygulamalarının pencere düğmeleri (GTK 3 modülü).
//
// Kendi başlığını çizen Electron uygulamaları (titleBarStyle "hidden" + titleBarOverlay: Claude vb.) düğmelerini GTK
// CSS'inden değil, Electron'un içindeki hazır stillerden çizer (44+, freedesktop_nav_button_provider.cc):
//   - simge, GTK simge temasındaki window-close|minimize|maximize|restore-symbolic
//   - GTK tema adı "Breeze" ile başlıyorsa arkada gri yuvarlak yok ve aralıklar dar, yoksa GNOME'un gri yuvarlakları
// Bu modül yalnız Electron süreçlerinde simge temasını AngoraElectron'a (renkli yuvarlaklar), tema adını kullanıcı
// temamızın "Breeze-" önekli eşine (aynı dosyalar; angora-uygulama-uyum kurar) çevirir. Başka süreçte hiçbir şey yapmaz.
// Uygulamanın dosyalarına, bayraklarına ve ayarlarına dokunulmaz.
// Düğmeleri temaya hiç bakmadan çizenler (Electron 43 ve öncesi: VS Code; ChatGPT): simge.h
//
// GTK_MODULES ortam değişkeniyle yüklenir (angora-session, servis.cocuk_ortami). settings.ini'deki gtk-modules Wayland'da
// okunmuyor (denendi).
// Derleme (geliştirme paketi gerekmez; GTK simgeleri süreçte zaten yüklü):
//   gcc -shared -fPIC -O2 -Wall -o libangora-electron.so angora-electron.c
#define _GNU_SOURCE // dl_iterate_phdr (simge.h)
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "simge.h"

#define TEMA_ONEK "Breeze-"
#define SIMGE_TEMASI "AngoraElectron"
#define SEMA "org.gnome.desktop.interface"

// GLib/GTK 3 bildirimleri (kararlı ABI)
extern void g_object_get(void *nesne, const char *ad, ...);
extern void g_object_set(void *nesne, const char *ad, ...);
extern unsigned long g_signal_connect_data(void *nesne, const char *sinyal, void (*islev)(void), void *veri, void *yok,
                                           int bayrak);
extern void g_free(void *);
extern const char *g_get_user_data_dir(void);
extern void *g_settings_schema_source_get_default(void);
extern void *g_settings_schema_source_lookup(void *kaynak, const char *kimlik, int ozyinele);
extern void g_settings_schema_unref(void *);
extern void *g_settings_new(const char *sema);
extern char *g_settings_get_string(void *ayar, const char *anahtar);
extern void *gtk_settings_get_default(void);

// Electron paketi: çalıştırılan dosyanın yanında resources/ içinde uygulama arşivi bulunur (Chrome'da yok)
static int electron_mu(void)
{
    char yol[PATH_MAX], aday[PATH_MAX + 64];
    ssize_t n = readlink("/proc/self/exe", yol, sizeof yol - 1);
    if (n <= 0)
        return 0;
    yol[n] = 0;
    char *son = strrchr(yol, '/');
    if (!son)
        return 0;
    *son = 0;
    static const char *const adlar[] = {"app.asar", "app", "default_app.asar"};
    snprintf(aday, sizeof aday, "%s/icudtl.dat", yol);
    if (access(aday, F_OK) != 0)
        return 0;
    for (size_t i = 0; i < sizeof adlar / sizeof *adlar; i++) {
        snprintf(aday, sizeof aday, "%s/resources/%s", yol, adlar[i]);
        if (access(aday, F_OK) == 0)
            return 1;
    }
    return 0;
}

static void tema_uygula(const char *ad)
{
    void *s = gtk_settings_get_default();
    if (!s || !ad || !*ad || strchr(ad, '/') || strncmp(ad, "Breeze", 6) == 0)
        return;
    // Eşi olmayan temada ada dokunulmaz: GTK bulamadığı temanın yerine açık Adwaita'yı yükler
    char yol[PATH_MAX], yeni[256];
    snprintf(yol, sizeof yol, "%s/themes/" TEMA_ONEK "%s/gtk-3.0/gtk.css", g_get_user_data_dir(), ad);
    if (access(yol, R_OK) != 0)
        return;
    snprintf(yeni, sizeof yeni, TEMA_ONEK "%s", ad);
    g_object_set(s, "gtk-theme-name", yeni, NULL);
}

// Açık/koyu ya da vurgu rengi değişince tema adı da değişir: açık uygulama canlı izler
static void degisti(void *ayar, const char *anahtar, void *veri)
{
    (void)veri;
    char *ad = g_settings_get_string(ayar, anahtar);
    tema_uygula(ad);
    g_free(ad);
}

static void uygula(void)
{
    static int yapildi;
    void *s;
    if (yapildi || !electron_mu() || !(s = gtk_settings_get_default()))
        return;
    yapildi = 1;
    simgeleri_boya();
    g_object_set(s, "gtk-icon-theme-name", SIMGE_TEMASI, NULL);
    char *ad = NULL;
    g_object_get(s, "gtk-theme-name", &ad, NULL);
    tema_uygula(ad);
    g_free(ad);

    void *kaynak = g_settings_schema_source_get_default();
    void *sema = kaynak ? g_settings_schema_source_lookup(kaynak, SEMA, 1) : NULL;
    if (!sema)
        return;
    g_settings_schema_unref(sema);
    void *ayar = g_settings_new(SEMA); // süreç boyunca yaşar
    g_signal_connect_data(ayar, "changed::gtk-theme", (void (*)(void))degisti, NULL, NULL, 0);
    char *simdiki = g_settings_get_string(ayar, "gtk-theme"); // sinyal ancak anahtar bir kez okununca gelir
    g_free(simdiki);
}

__attribute__((visibility("default"))) void gtk_module_init(int *argc, char ***argv)
{
    (void)argc;
    (void)argv;
}

// GTK her ekran açılınca çağırır (ayarlar o zaman okunabilir)
__attribute__((visibility("default"))) void gtk_module_display_init(void *ekran)
{
    (void)ekran;
    uygula();
}
