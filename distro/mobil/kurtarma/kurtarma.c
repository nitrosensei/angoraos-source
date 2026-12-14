/*
 * Angora Kurtarma (AngoraOS Mobile) — kurtarma bölümünden açılan dokunmatik + tuşla kullanılan ekran.
 *
 * Android olmadan çalışır: ekrana doğrudan çerçeve tamponundan (/dev/fb0) çizer, dokunmatik ve tuşları
 * /dev/input/event* üzerinden okur, yazıları FreeType ile çizer. Aygıta özgü değerler (ekran yönü, pil yolu…)
 * /etc/kurtarma.conf'tan gelir (derlemede aygit/<aygıt>/aygit.conf'tan üretilir).
 *
 * Kipler:
 *   angora-kurtarma                     ekran (busybox init yeniden başlatır)
 *   angora-kurtarma --sunucu            USB ağı üzerinden tarayıcı sayfası (güncelleme/yedek yükleme, indirme)
 *   angora-kurtarma --goruntu P.png [--boyut GxY] [komut...]
 *                                       ekran açmadan bir kareyi PNG'ye çizer (derleme makinesinde deneme)
 *   angora-kurtarma --yeniden <recovery|bootloader|kapat|sistem>
 *                                       diskleri bırakıp yeniden başlatır (çekirdeğe neden bildirerek)
 *
 * Uzaktan deneme: /run/kurtarma/komut FIFO'suna "tus yukari|asagi|sec", "dokun X Y", "ekran AD" yazılabilir.
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <stdarg.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <poll.h>
#include <time.h>
#include <math.h>
#include <dirent.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/wait.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/reboot.h>
#include <linux/reboot.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <netinet/in.h>
#include <png.h>
#include <ft2build.h>
#include FT_FREETYPE_H

#define DIZI(a) (int)(sizeof(a) / sizeof((a)[0]))
#define ISLEM "/usr/lib/kurtarma/islem.sh"
#define PAY "/usr/share/kurtarma"
#define RUN "/run/kurtarma"

/* ───────────────────────────── Ayarlar ───────────────────────────── */
static char A_AYGIT_AD[128] = "AngoraOS Mobile", A_AYGIT[32] = "", A_SURUM[32] = "", A_IP[32] = "10.15.19.82";
static char A_PIL[128] = "/sys/class/power_supply/battery", A_TITRESIM[128] = "/sys/class/leds/vibrator";
static char A_ISIK[128] = "/sys/class/leds/lcd-backlight", A_VERI[64] = "/veri";
static int A_DONME = 0;

static void ayar_oku(const char *yol)
{
    FILE *f = fopen(yol, "r");
    if (!f) return;
    char s[512];
    while (fgets(s, sizeof s, f)) {
        char *e = strchr(s, '=');
        if (!e || s[0] == '#') continue;
        *e = 0;
        char *v = e + 1;
        v[strcspn(v, "\r\n")] = 0;
        size_t n = strlen(v);
        if (n >= 2 && (v[0] == '"' || v[0] == '\'') && v[n - 1] == v[0]) { v[n - 1] = 0; v++; }
        struct { const char *ad; char *hedef; size_t boy; } t[] = {
            {"AYGIT_AD", A_AYGIT_AD, sizeof A_AYGIT_AD}, {"AYGIT", A_AYGIT, sizeof A_AYGIT},
            {"SURUM", A_SURUM, sizeof A_SURUM}, {"USB_IP", A_IP, sizeof A_IP}, {"PIL", A_PIL, sizeof A_PIL},
            {"TITRESIM", A_TITRESIM, sizeof A_TITRESIM}, {"ARKA_ISIK", A_ISIK, sizeof A_ISIK},
            {"VERI", A_VERI, sizeof A_VERI}};
        for (int i = 0; i < DIZI(t); i++)
            if (!strcmp(s, t[i].ad)) snprintf(t[i].hedef, t[i].boy, "%s", v);
        if (!strcmp(s, "EKRAN_DONME")) A_DONME = !strcmp(v, "normal") ? 0 : atoi(v);
    }
    fclose(f);
}

/* ───────────────────────────── Küçük yardımcılar ───────────────────────────── */
static double simdi(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static int dosya_oku(const char *yol, char *b, int n)
{
    int fd = open(yol, O_RDONLY | O_CLOEXEC);
    if (fd < 0) { if (n) b[0] = 0; return -1; }
    int r = read(fd, b, n - 1);
    close(fd);
    if (r < 0) r = 0;
    b[r] = 0;
    while (r > 0 && (b[r - 1] == '\n' || b[r - 1] == ' ')) b[--r] = 0;
    return r;
}

static long sayi_oku(const char *dizin, const char *ad, long yoksa)
{
    char yol[256], b[64];
    snprintf(yol, sizeof yol, "%s/%s", dizin, ad);
    if (dosya_oku(yol, b, sizeof b) <= 0) return yoksa;
    return strtol(b, NULL, 10);
}

static int dosya_yaz(const char *yol, const char *s)
{
    int fd = open(yol, O_WRONLY | O_CLOEXEC);
    if (fd < 0) return -1;
    int r = write(fd, s, strlen(s));
    close(fd);
    return r < 0 ? -1 : 0;
}

static int var_mi(const char *yol) { return access(yol, F_OK) == 0; }

static void gunluk(const char *bicim, ...)
{
    va_list a;
    va_start(a, bicim);
    vfprintf(stderr, bicim, a);
    va_end(a);
    fputc('\n', stderr);
}

/* ───────────────────────────── Tuval ve çizim ───────────────────────────── */
static int W = 1920, H = 1200;   /* kullanıcının gördüğü (döndürülmüş) boyut */
static uint32_t *tuval;          /* 0x00RRGGBB */
static double O = 1.0;           /* ölçek: kısa kenar / 1200 */
#define P(v) ((int)lround((v) * O))

static int kirp_x0, kirp_y0, kirp_x1, kirp_y1;
static void kirp_sifirla(void) { kirp_x0 = 0; kirp_y0 = 0; kirp_x1 = W; kirp_y1 = H; }
static void kirp(int x, int y, int w, int h)
{
    kirp_x0 = x < 0 ? 0 : x; kirp_y0 = y < 0 ? 0 : y;
    kirp_x1 = x + w > W ? W : x + w; kirp_y1 = y + h > H ? H : y + h;
}

static inline uint32_t karistir(uint32_t d, uint32_t c, int a)
{
    if (a >= 255) return c & 0xffffff;
    if (a <= 0) return d;
    int r = ((c >> 16 & 255) * a + (d >> 16 & 255) * (255 - a)) / 255;
    int g = ((c >> 8 & 255) * a + (d >> 8 & 255) * (255 - a)) / 255;
    int b = ((c & 255) * a + (d & 255) * (255 - a)) / 255;
    return (uint32_t)(r << 16 | g << 8 | b);
}

static inline void nokta(int x, int y, uint32_t c, int a)
{
    if (x < kirp_x0 || y < kirp_y0 || x >= kirp_x1 || y >= kirp_y1) return;
    uint32_t *p = &tuval[y * W + x];
    *p = karistir(*p, c, a * (int)(c >> 24) / 255);
}

/* Renkler 0xAARRGGBB (AA=FF opak) */
#define SIYAH 0xFF000000u
#define BEYAZ 0xFFF5F5F7u
#define METIN2 0xFFA1A1A6u
#define METIN3 0xFF6E6E73u
#define YUZEY 0xFF1C1C1Eu
#define YUZEY2 0xFF2C2C2Eu
#define YUZEY3 0xFF3A3A3Cu
#define VURGU 0xFF0A84FFu
#define KIRMIZI 0xFFFF453Au
#define YESIL 0xFF30D158u
#define SARI 0xFFFFD60Au
#define TURUNCU 0xFFFF9F0Au

static void dolgu(int x, int y, int w, int h, uint32_t c)
{
    int x0 = x < kirp_x0 ? kirp_x0 : x, y0 = y < kirp_y0 ? kirp_y0 : y;
    int x1 = x + w > kirp_x1 ? kirp_x1 : x + w, y1 = y + h > kirp_y1 ? kirp_y1 : y + h;
    int a = c >> 24;
    for (int j = y0; j < y1; j++) {
        uint32_t *p = &tuval[j * W];
        if (a == 255) for (int i = x0; i < x1; i++) p[i] = c & 0xffffff;
        else for (int i = x0; i < x1; i++) p[i] = karistir(p[i], c, a);
    }
}

/* Yuvarlak köşeli dikdörtgen (kenarları yumuşatılmış). kalin > 0 ise yalnız çerçeve. */
static void yuvarlak(int x, int y, int w, int h, int r, uint32_t c, int kalin)
{
    if (w <= 0 || h <= 0) return;
    if (r * 2 > w) r = w / 2;
    if (r * 2 > h) r = h / 2;
    int y0 = y < kirp_y0 ? kirp_y0 : y, y1 = y + h > kirp_y1 ? kirp_y1 : y + h;
    int x0 = x < kirp_x0 ? kirp_x0 : x, x1 = x + w > kirp_x1 ? kirp_x1 : x + w;
    double cx = x + w / 2.0, cy = y + h / 2.0;
    double ir = r - kalin < 0 ? 0 : r - kalin;
    for (int j = y0; j < y1; j++) {
        double py = j + 0.5;
        for (int i = x0; i < x1; i++) {
            double px = i + 0.5;
            /* işaretli uzaklık: içeride eksi */
            double qx = fabs(px - cx) - (w / 2.0 - r), qy = fabs(py - cy) - (h / 2.0 - r);
            double d = sqrt(fmax(qx, 0) * fmax(qx, 0) + fmax(qy, 0) * fmax(qy, 0)) + fmin(fmax(qx, qy), 0) - r;
            double k = 0.5 - d;
            if (k <= 0) continue;
            if (k > 1) k = 1;
            if (kalin > 0) {   /* çerçeve: içteki dikdörtgeni çıkar */
                double ax = fabs(px - cx) - (w / 2.0 - kalin - ir), ay = fabs(py - cy) - (h / 2.0 - kalin - ir);
                double di = sqrt(fmax(ax, 0) * fmax(ax, 0) + fmax(ay, 0) * fmax(ay, 0)) + fmin(fmax(ax, ay), 0) - ir;
                double ki = 0.5 - di;
                if (ki > 1) ki = 1;
                if (ki > 0) k -= ki;
                if (k <= 0) continue;
            }
            nokta(i, j, c, (int)(k * 255));
        }
    }
}

static void daire(int cx, int cy, int r, uint32_t c) { yuvarlak(cx - r, cy - r, 2 * r, 2 * r, r, c, 0); }
static void halka(int cx, int cy, int r, int k, uint32_t c) { yuvarlak(cx - r, cy - r, 2 * r, 2 * r, r, c, k); }

/* ───────────────────────────── PNG ───────────────────────────── */
typedef struct { int w, h; uint32_t *p; /* 0xAARRGGBB */ } Resim;

static Resim resim_yukle(const char *yol, int hw, int hh)
{
    Resim r = {0};
    png_image im;
    memset(&im, 0, sizeof im);
    im.version = PNG_IMAGE_VERSION;
    if (!png_image_begin_read_from_file(&im, yol)) { gunluk("resim yok: %s", yol); return r; }
    im.format = PNG_FORMAT_BGRA;
    uint32_t *ham = malloc(PNG_IMAGE_SIZE(im));
    if (!ham || !png_image_finish_read(&im, NULL, ham, 0, NULL)) { free(ham); png_image_free(&im); return r; }
    int sw = im.width, sh = im.height;
    if (hw <= 0 && hh <= 0) { hw = sw; hh = sh; }
    else if (hw <= 0) hw = sw * hh / sh;
    else if (hh <= 0) hh = sh * hw / sw;
    r.w = hw; r.h = hh;
    r.p = malloc(sizeof(uint32_t) * hw * hh);
    /* alan ortalamalı küçültme (logo büyük → küçük; kenarlar yumuşak kalır) */
    for (int j = 0; j < hh; j++)
        for (int i = 0; i < hw; i++) {
            double x0 = (double)i * sw / hw, x1 = (double)(i + 1) * sw / hw;
            double y0 = (double)j * sh / hh, y1 = (double)(j + 1) * sh / hh;
            double ta = 0, tr = 0, tg = 0, tb = 0, alan = 0;
            for (int y = (int)y0; y < (int)ceil(y1) && y < sh; y++)
                for (int x = (int)x0; x < (int)ceil(x1) && x < sw; x++) {
                    double ax = fmin(x + 1, x1) - fmax(x, x0), ay = fmin(y + 1, y1) - fmax(y, y0);
                    if (ax <= 0 || ay <= 0) continue;
                    double k = ax * ay;
                    uint32_t c = ham[y * sw + x];
                    double a = (c >> 24) / 255.0;
                    ta += a * k; tr += (c >> 16 & 255) * a * k; tg += (c >> 8 & 255) * a * k; tb += (c & 255) * a * k;
                    alan += k;
                }
            uint32_t o = 0;
            if (alan > 0 && ta > 0)
                o = (uint32_t)lround(ta / alan * 255) << 24 | (uint32_t)lround(tr / ta) << 16 |
                    (uint32_t)lround(tg / ta) << 8 | (uint32_t)lround(tb / ta);
            r.p[j * hw + i] = o;
        }
    free(ham);
    png_image_free(&im);
    return r;
}

static void resim_ciz(const Resim *r, int x, int y, int saydam)
{
    if (!r->p) return;
    for (int j = 0; j < r->h; j++)
        for (int i = 0; i < r->w; i++) {
            uint32_t c = r->p[j * r->w + i];
            int a = (c >> 24) * saydam / 255;
            if (a) nokta(x + i, y + j, c | 0xFF000000u, a);
        }
}

/* ───────────────────────────── Yazı (FreeType) ───────────────────────────── */
enum { Y_NORMAL, Y_KALIN, Y_MONO, Y_SIMGE, Y_SAYI };
static FT_Library ft;
static FT_Face yuz[Y_SAYI];
static int yuz_boy[Y_SAYI];

typedef struct { uint32_t cp; uint16_t px; uint8_t yz, dolu; int16_t w, h, sol, ust, ilerle; uint8_t *bmp; } Glif;
#define GLIF_N 8192
static Glif glif[GLIF_N];

static void yazi_yukle(void)
{
    const char *ad[Y_SAYI] = {PAY "/yazi.otf", PAY "/yazi-kalin.otf", PAY "/mono.ttf", PAY "/simge.ttf"};
    if (FT_Init_FreeType(&ft)) { gunluk("FreeType açılamadı"); exit(1); }
    for (int i = 0; i < Y_SAYI; i++)
        if (FT_New_Face(ft, ad[i], 0, &yuz[i])) { gunluk("yazı tipi yok: %s", ad[i]); yuz[i] = NULL; }
    if (!yuz[Y_NORMAL]) { gunluk("temel yazı tipi yok"); exit(1); }
    for (int i = 0; i < Y_SAYI; i++) if (!yuz[i]) yuz[i] = yuz[Y_NORMAL];
}

static FT_Face boy_ayarla(int yz, int px)
{
    if (yuz_boy[yz] != px) { FT_Set_Pixel_Sizes(yuz[yz], 0, px); yuz_boy[yz] = px; }
    return yuz[yz];
}

static Glif *glif_al(int yz, int px, uint32_t cp)
{
    uint32_t h = (cp * 2654435761u) ^ ((uint32_t)px * 40503u) ^ ((uint32_t)yz * 2246822519u);
    for (int i = 0; i < 64; i++) {
        Glif *g = &glif[(h + i) & (GLIF_N - 1)];
        if (g->dolu && g->cp == cp && g->px == px && g->yz == yz) return g;
        if (g->dolu) continue;
        /* çiz */
        int k = yz;
        FT_Face f = boy_ayarla(k, px);
        FT_UInt gi = FT_Get_Char_Index(f, cp);
        if (!gi && yz != Y_SIMGE) {       /* Inter'de yoksa DejaVu'da ara */
            k = Y_MONO; f = boy_ayarla(k, px); gi = FT_Get_Char_Index(f, cp);
        }
        g->dolu = 1; g->cp = cp; g->px = px; g->yz = yz;
        if (FT_Load_Glyph(f, gi, FT_LOAD_DEFAULT | FT_LOAD_TARGET_LIGHT) || FT_Render_Glyph(f->glyph, FT_RENDER_MODE_LIGHT)) {
            g->w = g->h = 0; g->ilerle = px / 3; g->bmp = NULL; return g;
        }
        FT_Bitmap *b = &f->glyph->bitmap;
        g->w = b->width; g->h = b->rows; g->sol = f->glyph->bitmap_left; g->ust = f->glyph->bitmap_top;
        g->ilerle = (f->glyph->advance.x + 32) >> 6;
        g->bmp = (g->w > 0 && g->h > 0) ? malloc(g->w * g->h) : NULL;
        for (int y = 0; y < g->h; y++) memcpy(g->bmp + y * g->w, b->buffer + y * b->pitch, g->w);
        return g;
    }
    /* önbellek doldu: temizle (nadiren) */
    for (int i = 0; i < GLIF_N; i++) { free(glif[i].bmp); glif[i].bmp = NULL; glif[i].dolu = 0; }
    return glif_al(yz, px, cp);
}

static uint32_t utf8(const char **s)
{
    const unsigned char *p = (const unsigned char *)*s;
    uint32_t c = *p++;
    if (c >= 0xF0 && p[0] && p[1] && p[2]) { c = (c & 7) << 18 | (p[0] & 63) << 12 | (p[1] & 63) << 6 | (p[2] & 63); p += 3; }
    else if (c >= 0xE0 && p[0] && p[1]) { c = (c & 15) << 12 | (p[0] & 63) << 6 | (p[1] & 63); p += 2; }
    else if (c >= 0xC0 && p[0]) { c = (c & 31) << 6 | (p[0] & 63); p += 1; }
    *s = (const char *)p;
    return c;
}

/* Taban çizgisi y'de yazar; genişliği döndürür. renk alfa taşır. */
static int yazi(int yz, int px, int x, int y, uint32_t renk, const char *s)
{
    int x0 = x;
    while (*s) {
        uint32_t c = utf8(&s);
        if (c == '\n') break;
        Glif *g = glif_al(yz, px, c);
        if (!g) continue;
        if (g->bmp && renk)
            for (int j = 0; j < g->h; j++)
                for (int i = 0; i < g->w; i++) {
                    int a = g->bmp[j * g->w + i];
                    if (a) nokta(x + g->sol + i, y - g->ust + j, renk, a);
                }
        x += g->ilerle;
    }
    return x - x0;
}

static int yazi_gen(int yz, int px, const char *s) { return yazi(yz, px, 0, 0, 0, s); }
static void yazi_orta(int yz, int px, int cx, int y, uint32_t renk, const char *s) { yazi(yz, px, cx - yazi_gen(yz, px, s) / 2, y, renk, s); }
static void yazi_sag(int yz, int px, int sx, int y, uint32_t renk, const char *s) { yazi(yz, px, sx - yazi_gen(yz, px, s), y, renk, s); }
/* Kutuda dikey ortalı taban çizgisi (Inter büyük harf yüksekliği ≈ 0,73 em) */
static int taban(int ust, int yuk, int px) { return ust + yuk / 2 + (int)lround(px * 0.36); }

/* MDI simgesi: (cx, cy) merkezli */
static void simge(uint32_t cp, int px, int cx, int cy, uint32_t renk)
{
    Glif *g = glif_al(Y_SIMGE, px, cp);
    if (!g || !g->bmp) return;
    int x = cx - g->w / 2, y = cy - g->h / 2;
    for (int j = 0; j < g->h; j++)
        for (int i = 0; i < g->w; i++) {
            int a = g->bmp[j * g->w + i];
            if (a) nokta(x + i, y + j, renk, a);
        }
}

/* Paragrafı satırlara böler (sözcük sınırında). satir[] işaretçileri tampon içine yazılır. */
#define SATIR_EN 48
typedef struct { char tampon[4096]; char *satir[SATIR_EN]; int n; } Sarim;

static void sar(Sarim *s, int yz, int px, int en, const char *metin)
{
    snprintf(s->tampon, sizeof s->tampon, "%s", metin);
    s->n = 0;
    char *p = s->tampon;
    while (*p && s->n < SATIR_EN) {
        char *bas = p, *son_bosluk = NULL, *q = p;
        for (;;) {
            if (*q == 0 || *q == '\n') break;
            char *sonraki = q;
            const char *t = q;
            utf8(&t);
            sonraki = (char *)t;
            char sakla = *sonraki;
            *sonraki = 0;
            int g = yazi_gen(yz, px, bas);
            *sonraki = sakla;
            if (g > en && son_bosluk) { q = son_bosluk; break; }
            if (*q == ' ') son_bosluk = q;
            q = sonraki;
        }
        s->satir[s->n++] = bas;
        if (*q == 0) break;
        *q = 0;
        p = q + 1;
    }
}

/* Paragraf çizer, kullandığı yüksekliği döndürür. hiza: 0 sol, 1 orta */
static int paragraf(int yz, int px, int x, int y, int en, uint32_t renk, const char *metin, int hiza, double aralik)
{
    static Sarim s;
    sar(&s, yz, px, en, metin);
    int satir_boy = (int)lround(px * aralik);
    for (int i = 0; i < s.n; i++) {
        int b = y + (int)lround(px * 0.95) + i * satir_boy;
        if (hiza) yazi_orta(yz, px, x + en / 2, b, renk, s.satir[i]);
        else yazi(yz, px, x, b, renk, s.satir[i]);
    }
    return s.n * satir_boy;
}

/* ───────────────────────────── Simgeler (MDI 7, Tema.qml ile aynı kodlar) ───────────────────────────── */
#define I_BASLAT 0xF0709
#define I_GUC 0xF0425
#define I_GUNCELLE 0xF06B0
#define I_ONAR 0xF05B7      /* wrench */
#define I_AYAR 0xF0493
#define I_YEDEK 0xF006F     /* backup-restore */
#define I_SIL 0xF0A7A
#define I_TEST 0xF04F6      /* tablet */
#define I_BELGE 0xF0219
#define I_PIL 0xF0079
#define I_PIL_SARJ 0xF0084
#define I_USB 0xF0553
#define I_CIP 0xF061A       /* chip: fastboot */
#define I_TIK 0xF012C
#define I_CARPI 0xF0156
#define I_UYARI 0xF0026
#define I_BILGI 0xF02FC
#define I_GERI 0xF0141
#define I_ILERI 0xF0142
#define I_YUKARI 0xF0143
#define I_ASAGI 0xF0140
#define I_INDIR 0xF01DA
#define I_DISK 0xF02CA
#define I_KALKAN 0xF0565
#define I_EV 0xF02DC

/* ───────────────────────────── Çerçeve tamponu ───────────────────────────── */
static int fbfd = -1;
static uint8_t *fbmem;
static size_t fbboy;
static struct fb_var_screeninfo vi;
static struct fb_fix_screeninfo fi;
static int SW, SH;          /* panelin doğal (fiziksel) boyutu */
static int sayfa = 0, cift_sayfa = 0;

static int fb_ac(int uyandir)
{
    fbfd = open("/dev/fb0", O_RDWR | O_CLOEXEC);
    if (fbfd < 0) fbfd = open("/dev/graphics/fb0", O_RDWR | O_CLOEXEC);
    if (fbfd < 0) { gunluk("fb0 açılamadı: %s", strerror(errno)); return -1; }
    if (uyandir) ioctl(fbfd, FBIOBLANK, FB_BLANK_UNBLANK);
    if (ioctl(fbfd, FBIOGET_VSCREENINFO, &vi) || ioctl(fbfd, FBIOGET_FSCREENINFO, &fi)) return -1;
    SW = vi.xres; SH = vi.yres;
    fbboy = (size_t)fi.line_length * vi.yres_virtual;
    if (fi.smem_len && fbboy > fi.smem_len) fbboy = fi.smem_len;
    fbmem = mmap(NULL, fbboy, PROT_READ | PROT_WRITE, MAP_SHARED, fbfd, 0);
    if (fbmem == MAP_FAILED) { gunluk("fb mmap: %s", strerror(errno)); return -1; }
    cift_sayfa = vi.yres_virtual >= 2 * vi.yres && getenv("KURTARMA_TEK_SAYFA") == NULL;
    sayfa = vi.yoffset >= vi.yres ? 1 : 0;
    gunluk("fb: %dx%d sanal %dx%d %dbpp satır %d, R%d/%d G%d/%d B%d/%d A%d/%d, çift sayfa %d",
           vi.xres, vi.yres, vi.xres_virtual, vi.yres_virtual, vi.bits_per_pixel, fi.line_length,
           vi.red.offset, vi.red.length, vi.green.offset, vi.green.length, vi.blue.offset, vi.blue.length,
           vi.transp.offset, vi.transp.length, cift_sayfa);
    return 0;
}

/* Mantıksal (vx,vy) → fiziksel (px,py): plymouth temasıyla aynı yön (saat yönünde derece) */
static inline void mant_fiz(int vx, int vy, int *px, int *py)
{
    switch (A_DONME) {
    case 90: *px = SW - 1 - vy; *py = vx; break;
    case 270: *px = vy; *py = SH - 1 - vx; break;
    case 180: *px = SW - 1 - vx; *py = SH - 1 - vy; break;
    default: *px = vx; *py = vy;
    }
}
static inline void fiz_mant(int px, int py, int *vx, int *vy)
{
    switch (A_DONME) {
    case 90: *vx = py; *vy = SW - 1 - px; break;
    case 270: *vx = SH - 1 - py; *vy = px; break;
    case 180: *vx = SW - 1 - px; *vy = SH - 1 - py; break;
    default: *vx = px; *vy = py;
    }
}

static inline uint32_t piksel_paketle(uint32_t c)
{
    uint32_t r = c >> 16 & 255, g = c >> 8 & 255, b = c & 255;
    uint32_t v = (r >> (8 - vi.red.length)) << vi.red.offset | (g >> (8 - vi.green.length)) << vi.green.offset |
                 (b >> (8 - vi.blue.length)) << vi.blue.offset;
    if (vi.transp.length) v |= ((1u << vi.transp.length) - 1) << vi.transp.offset;
    return v;
}

static void sun(void)
{
    if (fbfd < 0) return;
    int hedef = cift_sayfa ? sayfa ^ 1 : (int)(vi.yoffset / (vi.yres ? vi.yres : 1));
    uint8_t *taban_p = fbmem + (size_t)hedef * vi.yres * fi.line_length;
    int bpp = vi.bits_per_pixel;
    for (int py = 0; py < SH; py++) {
        uint8_t *satir = taban_p + (size_t)py * fi.line_length;
        for (int px = 0; px < SW; px++) {
            int vx, vy;
            fiz_mant(px, py, &vx, &vy);
            uint32_t c = tuval[vy * W + vx];
            if (bpp == 32) ((uint32_t *)satir)[px] = piksel_paketle(c);
            else if (bpp == 16) ((uint16_t *)satir)[px] = (uint16_t)piksel_paketle(c);
            else if (bpp == 24) { uint32_t v = piksel_paketle(c); satir[px * 3] = v; satir[px * 3 + 1] = v >> 8; satir[px * 3 + 2] = v >> 16; }
        }
    }
    if (cift_sayfa) {
        struct fb_var_screeninfo v = vi;
        v.yoffset = hedef * vi.yres;
        v.xoffset = 0;
        if (ioctl(fbfd, FBIOPAN_DISPLAY, &v) == 0) { sayfa = hedef; vi.yoffset = v.yoffset; }
        else { gunluk("FBIOPAN_DISPLAY olmadı (%s); tek sayfaya geçiliyor", strerror(errno)); cift_sayfa = 0; sun(); }
    } else {
        struct fb_var_screeninfo v = vi;
        ioctl(fbfd, FBIOPAN_DISPLAY, &v);   /* bazı sürücüler ekranı ancak böyle tazeler */
    }
}

/* ───────────────────────────── Arka ışık, titreşim ───────────────────────────── */
static int isik_en = 255, isik_kayitli = -1;
static void isik_ayarla(int yuzde)
{
    char yol[200], b[16];
    snprintf(yol, sizeof yol, "%s/brightness", A_ISIK);
    snprintf(b, sizeof b, "%d", yuzde <= 0 ? 0 : (isik_en * yuzde + 99) / 100);
    dosya_yaz(yol, b);
}
static void titret(int ms)
{
    char yol[200], b[16];
    snprintf(yol, sizeof yol, "%s/duration", A_TITRESIM);
    snprintf(b, sizeof b, "%d", ms);
    if (dosya_yaz(yol, b) == 0) {
        snprintf(yol, sizeof yol, "%s/activate", A_TITRESIM);
        dosya_yaz(yol, "1");
    } else {   /* eski timed_output arayüzü */
        snprintf(yol, sizeof yol, "%s/enable", A_TITRESIM);
        dosya_yaz(yol, b);
    }
}
static int titresim_var(void)
{
    char yol[200];
    snprintf(yol, sizeof yol, "%s/activate", A_TITRESIM);
    if (var_mi(yol)) return 1;
    snprintf(yol, sizeof yol, "%s/enable", A_TITRESIM);
    return var_mi(yol);
}

/* ───────────────────────────── Pil ───────────────────────────── */
typedef struct { int var, yuzde, sarj, dolu, takili; double volt, sicaklik, akim_ma; char saglik[32]; } Pil;
static Pil pil;
static double pil_zaman;

static void pil_oku(void)
{
    pil.yuzde = (int)sayi_oku(A_PIL, "capacity", -1);
    pil.var = pil.yuzde >= 0;
    char yol[200], b[64];
    snprintf(yol, sizeof yol, "%s/status", A_PIL);
    dosya_oku(yol, b, sizeof b);
    pil.sarj = !strcmp(b, "Charging");
    pil.dolu = !strcmp(b, "Full");
    long v = sayi_oku(A_PIL, "voltage_now", -1);
    pil.volt = v > 0 ? (v > 100000 ? v / 1e6 : v / 1e3) : 0;
    long t = sayi_oku(A_PIL, "temp", -99999);
    pil.sicaklik = t > -99999 ? t / 10.0 : -1000;
    long a = sayi_oku(A_PIL, "current_now", 0);
    pil.akim_ma = a / 1000.0;
    snprintf(yol, sizeof yol, "%s/health", A_PIL);
    dosya_oku(yol, pil.saglik, sizeof pil.saglik);
    /* Şarj aleti takılı mı: ac/usb/charger "online" */
    pil.takili = 0;
    DIR *d = opendir("/sys/class/power_supply");
    if (d) {
        struct dirent *e;
        while ((e = readdir(d))) {
            if (e->d_name[0] == '.') continue;
            char dz[300];
            snprintf(dz, sizeof dz, "/sys/class/power_supply/%s", e->d_name);
            snprintf(yol, sizeof yol, "%s/type", dz);
            dosya_oku(yol, b, sizeof b);
            if (strcmp(b, "Battery") && sayi_oku(dz, "online", 0) > 0) pil.takili = 1;
        }
        closedir(d);
    }
    if (pil.sarj) pil.takili = 1;
    pil_zaman = simdi();
}

static int usb_bagli(void)
{
    DIR *d = opendir("/sys/class/udc");
    int r = 0;
    if (!d) return 0;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (e->d_name[0] == '.') continue;
        char yol[300], b[64];
        snprintf(yol, sizeof yol, "/sys/class/udc/%s/state", e->d_name);
        dosya_oku(yol, b, sizeof b);
        if (!strcmp(b, "configured")) r = 1;
    }
    closedir(d);
    return r;
}

/* ───────────────────────────── Giriş (dokunmatik + tuşlar) ───────────────────────────── */
#define PARMAK_EN 10
typedef struct { int etkin, x, y, iz; } Parmak;   /* x,y fiziksel piksel */

typedef struct {
    int fd, tus, dokun, slotlu, slot;
    int xmin, xmax, ymin, ymax;
    Parmak p[PARMAK_EN];
    int a_n; Parmak a[PARMAK_EN];   /* A protokolü birikimi */
    int st_x, st_y, st_bas;         /* tek dokunuşlu aygıt */
} Giris;
static Giris girisler[16];
static int giris_n;

static int bit(const unsigned long *b, int i) { return (b[i / (8 * sizeof(long))] >> (i % (8 * sizeof(long)))) & 1; }

static void giris_ac(void)
{
    DIR *d = opendir("/dev/input");
    if (!d) return;
    struct dirent *e;
    while ((e = readdir(d)) && giris_n < DIZI(girisler)) {
        if (strncmp(e->d_name, "event", 5)) continue;
        char yol[300];
        snprintf(yol, sizeof yol, "/dev/input/%s", e->d_name);
        int fd = open(yol, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        unsigned long tus[KEY_CNT / (8 * sizeof(long)) + 1] = {0}, abs_[ABS_CNT / (8 * sizeof(long)) + 1] = {0};
        ioctl(fd, EVIOCGBIT(EV_KEY, sizeof tus), tus);
        ioctl(fd, EVIOCGBIT(EV_ABS, sizeof abs_), abs_);
        char ad[128] = "";
        ioctl(fd, EVIOCGNAME(sizeof ad), ad);
        Giris *g = &girisler[giris_n];
        memset(g, 0, sizeof *g);
        g->fd = fd;
        g->tus = bit(tus, KEY_POWER) || bit(tus, KEY_VOLUMEUP) || bit(tus, KEY_VOLUMEDOWN) || bit(tus, KEY_ENTER);
        struct input_absinfo ax, ay;
        if (bit(abs_, ABS_MT_POSITION_X) && !ioctl(fd, EVIOCGABS(ABS_MT_POSITION_X), &ax) &&
            !ioctl(fd, EVIOCGABS(ABS_MT_POSITION_Y), &ay) && ax.maximum > ax.minimum) {
            g->dokun = 1; g->slotlu = bit(abs_, ABS_MT_SLOT);
            g->xmin = ax.minimum; g->xmax = ax.maximum; g->ymin = ay.minimum; g->ymax = ay.maximum;
        } else if (bit(abs_, ABS_X) && bit(tus, BTN_TOUCH) && !ioctl(fd, EVIOCGABS(ABS_X), &ax) &&
                   !ioctl(fd, EVIOCGABS(ABS_Y), &ay) && ax.maximum > ax.minimum) {
            g->dokun = 2;
            g->xmin = ax.minimum; g->xmax = ax.maximum; g->ymin = ay.minimum; g->ymax = ay.maximum;
        }
        if (!g->tus && !g->dokun) { close(fd); continue; }
        gunluk("giriş %s \"%s\": tuş %d dokunmatik %d (B %d) x %d..%d y %d..%d", e->d_name, ad, g->tus, g->dokun,
               g->slotlu, g->xmin, g->xmax, g->ymin, g->ymax);
        giris_n++;
    }
    closedir(d);
}

/* Etkin parmaklar (mantıksal koordinat), test ekranları için */
static int parmak_n;
static struct { int x, y, kimlik; } parmaklar[PARMAK_EN];

/* Kullanıcı arayüzü olayları */
enum { O_YOK, O_TIK, O_SEC };
static struct { int tur, x, y; } olay;
static int basili, bas_x, bas_y, simdiki_x, simdiki_y, surukle, kaydir_dy;
static double bas_zaman;
static int klavye_kipi;   /* tuşla gezinildi: odak halkası görünsün */
static int odak, odak_sayisi;
static double son_giris;  /* ekran karartma için */
static int ekran_uyku;    /* 0 açık, 1 kısık, 2 kapalı */
static int yeniden_ciz = 1;

/* Test ekranları için ham tuş olayı */
static int tus_kuyrugu[16], tus_kn;

static void ekran_uyandir(void);
static void dokun_test_isaretle(void);
static void tus_isle(int kod);

static void dokunma_guncelle(Giris *g, Parmak *dizi, int n)
{
    int onceki = parmak_n;
    parmak_n = 0;
    for (int i = 0; i < n && parmak_n < PARMAK_EN; i++) {
        if (!dizi[i].etkin) continue;
        int px = (int)((long)(dizi[i].x - g->xmin) * SW / (g->xmax - g->xmin + 1));
        int py = (int)((long)(dizi[i].y - g->ymin) * SH / (g->ymax - g->ymin + 1));
        if (px < 0) px = 0; if (px >= SW) px = SW - 1; if (py < 0) py = 0; if (py >= SH) py = SH - 1;
        int vx, vy;
        fiz_mant(px, py, &vx, &vy);
        parmaklar[parmak_n].x = vx; parmaklar[parmak_n].y = vy; parmaklar[parmak_n].kimlik = dizi[i].iz;
        parmak_n++;
    }
    son_giris = simdi();
    if (ekran_uyku) { if (parmak_n == 0) ekran_uyandir(); return; }
    dokun_test_isaretle();
    if (parmak_n > 0 && onceki == 0) {
        basili = 1; surukle = 0; bas_x = simdiki_x = parmaklar[0].x; bas_y = simdiki_y = parmaklar[0].y;
        bas_zaman = simdi(); klavye_kipi = 0; kaydir_dy = 0;
    } else if (parmak_n > 0 && basili) {
        int dy = parmaklar[0].y - simdiki_y;
        simdiki_x = parmaklar[0].x; simdiki_y = parmaklar[0].y;
        if (abs(simdiki_x - bas_x) > P(28) || abs(simdiki_y - bas_y) > P(28)) surukle = 1;
        if (surukle) kaydir_dy += dy;
    } else if (parmak_n == 0 && basili) {
        basili = 0;
        if (!surukle) { olay.tur = O_TIK; olay.x = simdiki_x; olay.y = simdiki_y; }
    }
    yeniden_ciz = 1;
}

static void giris_oku(Giris *g)
{
    struct input_event ev[64];
    for (;;) {
        int r = read(g->fd, ev, sizeof ev);
        if (r <= 0) break;
        for (int i = 0; i < r / (int)sizeof ev[0]; i++) {
            struct input_event *e = &ev[i];
            if (e->type == EV_KEY && g->tus && e->value == 1 &&
                (e->code == KEY_POWER || e->code == KEY_VOLUMEUP || e->code == KEY_VOLUMEDOWN ||
                 e->code == KEY_ENTER || e->code == KEY_UP || e->code == KEY_DOWN || e->code == KEY_ESC)) {
                son_giris = simdi();
                if (ekran_uyku) { ekran_uyandir(); continue; }
                tus_isle(e->code);
            }
            if (!g->dokun) continue;
            if (g->dokun == 1) {
                if (e->type == EV_ABS) {
                    if (e->code == ABS_MT_SLOT) g->slot = e->value < PARMAK_EN ? e->value : PARMAK_EN - 1;
                    else if (g->slotlu) {
                        Parmak *p = &g->p[g->slot];
                        if (e->code == ABS_MT_TRACKING_ID) { p->etkin = e->value >= 0; p->iz = e->value; }
                        else if (e->code == ABS_MT_POSITION_X) p->x = e->value;
                        else if (e->code == ABS_MT_POSITION_Y) p->y = e->value;
                    } else {   /* A protokolü */
                        Parmak *p = &g->a[g->a_n < PARMAK_EN ? g->a_n : PARMAK_EN - 1];
                        p->etkin = 1;
                        if (e->code == ABS_MT_POSITION_X) p->x = e->value;
                        else if (e->code == ABS_MT_POSITION_Y) p->y = e->value;
                        else if (e->code == ABS_MT_TRACKING_ID) p->iz = e->value;
                    }
                } else if (e->type == EV_SYN && e->code == SYN_MT_REPORT && !g->slotlu) {
                    if (g->a_n < PARMAK_EN) { g->a[g->a_n].iz = g->a[g->a_n].iz ? g->a[g->a_n].iz : g->a_n; g->a_n++; }
                } else if (e->type == EV_SYN && e->code == SYN_REPORT) {
                    if (g->slotlu) dokunma_guncelle(g, g->p, PARMAK_EN);
                    else { dokunma_guncelle(g, g->a, g->a_n); g->a_n = 0; memset(g->a, 0, sizeof g->a); }
                }
            } else {
                if (e->type == EV_ABS && e->code == ABS_X) g->st_x = e->value;
                else if (e->type == EV_ABS && e->code == ABS_Y) g->st_y = e->value;
                else if (e->type == EV_KEY && e->code == BTN_TOUCH) g->st_bas = e->value;
                else if (e->type == EV_SYN && e->code == SYN_REPORT) {
                    Parmak p = {g->st_bas, g->st_x, g->st_y, 0};
                    dokunma_guncelle(g, &p, 1);
                }
            }
        }
    }
}

/* ───────────────────────────── Ekranlar ───────────────────────────── */
enum {
    E_ANA, E_ONAY, E_ISLEM, E_GUNLUK_LISTE, E_GUNLUK, E_PIL, E_BAGLANTI, E_GUNCELLEME, E_YEDEK, E_ONAR,
    E_FABRIKA, E_TEST_LISTE, E_TEST, E_TEST_OZET, E_KAPAT
};
static int ekran = E_ANA, onceki_ekran = E_ANA;
static int yeniden_neden;   /* 0 sistem, 1 kapat, 2 fastboot, 3 kurtarma */

static void ekran_ac(int e)
{
    if (e != E_ONAY && e != E_ISLEM) onceki_ekran = ekran;
    ekran = e; odak = 0; kaydir_dy = 0; yeniden_ciz = 1;
}

/* Basit "anlık mod" düğmesi: dokunulunca ya da odaktayken Güç'e basılınca 1 döndürür */
static int dugme_sira;
typedef struct { int sec, odakta, basik; } DugmeDurum;

static DugmeDurum dugme_kutu(int x, int y, int w, int h)
{
    DugmeDurum d = {0};
    int n = dugme_sira++;
    d.odakta = klavye_kipi && odak == n;
    d.basik = basili && !surukle && bas_x >= x && bas_x < x + w && bas_y >= y && bas_y < y + h &&
              simdiki_x >= x && simdiki_x < x + w && simdiki_y >= y && simdiki_y < y + h;
    if (olay.tur == O_TIK && olay.x >= x && olay.x < x + w && olay.y >= y && olay.y < y + h) {
        d.sec = 1; odak = n; olay.tur = O_YOK;
    } else if (olay.tur == O_SEC && odak == n) {
        d.sec = 1; olay.tur = O_YOK;
    }
    return d;
}

static void odak_halkasi(int x, int y, int w, int h, int r)
{
    yuvarlak(x - P(5), y - P(5), w + P(10), h + P(10), r + P(5), VURGU, P(3));
}

enum { D_NORMAL, D_BIRINCIL, D_TEHLIKE, D_SADE };
static int dugme(int x, int y, int w, int h, const char *metin, int tur)
{
    DugmeDurum d = dugme_kutu(x, y, w, h);
    uint32_t zemin = tur == D_BIRINCIL ? VURGU : tur == D_TEHLIKE ? KIRMIZI : tur == D_SADE ? 0 : YUZEY2;
    uint32_t yz = tur == D_BIRINCIL || tur == D_TEHLIKE ? 0xFFFFFFFFu : tur == D_SADE ? VURGU : BEYAZ;
    if (zemin) yuvarlak(x, y, w, h, h / 2, zemin, 0);
    if (d.basik) yuvarlak(x, y, w, h, h / 2, 0x40FFFFFFu, 0);
    if (d.odakta) odak_halkasi(x, y, w, h, h / 2);
    int px = P(30);
    yazi_orta(Y_KALIN, px, x + w / 2, taban(y, h, px), yz, metin);
    return d.sec;
}

/* Satır: simge + başlık + açıklama + sağ metin + ok */
static int satir(int x, int y, int w, int h, uint32_t sim, uint32_t sim_renk, const char *baslik, const char *aciklama,
                 const char *sag, int ok)
{
    DugmeDurum d = dugme_kutu(x, y, w, h);
    yuvarlak(x, y, w, h, P(22), d.basik ? YUZEY2 : YUZEY, 0);
    if (d.odakta) odak_halkasi(x, y, w, h, P(22));
    int sx = x + P(28);
    if (sim) {
        daire(sx + P(30), y + h / 2, P(30), sim_renk);
        simge(sim, P(36), sx + P(30), y + h / 2, 0xFFFFFFFFu);
        sx += P(84);
    }
    int sag_x = x + w - P(28);
    if (ok) { simge(I_ILERI, P(40), sag_x - P(14), y + h / 2, METIN3); sag_x -= P(44); }
    if (sag && *sag) { yazi_sag(Y_NORMAL, P(28), sag_x, taban(y, h, P(28)), METIN2, sag); }
    if (aciklama && *aciklama) {
        yazi(Y_KALIN, P(32), sx, y + h / 2 - P(6), BEYAZ, baslik);
        yazi(Y_NORMAL, P(25), sx, y + h / 2 + P(30), METIN2, aciklama);
    } else yazi(Y_KALIN, P(32), sx, taban(y, h, P(32)), BEYAZ, baslik);
    return d.sec;
}

/* Kaynaklar */
static Resim logo_kucuk, logo_buyuk, kure[36];
static int kure_n;

static void kaynak_yukle(void)
{
    logo_kucuk = resim_yukle(PAY "/logo.png", 0, P(76));
    logo_buyuk = resim_yukle(PAY "/logo.png", 0, P(200));
    for (int i = 0; i < 36; i++) {
        char yol[128];
        snprintf(yol, sizeof yol, PAY "/kure-%d.png", i);
        if (!var_mi(yol)) break;
        kure[i] = resim_yukle(yol, P(180), P(180));
        kure_n = i + 1;
    }
}

/* Pil göstergesi (küçük, üst çubukta) */
static void pil_simge(int x, int y, int w, int h, int yuzde, int sarj)
{
    yuvarlak(x, y, w, h, h / 4, 0xFF8E8E93u, P(2));
    yuvarlak(x + w + P(2), y + h / 3, P(4), h / 3, P(2), 0xFF8E8E93u, 0);
    int ic = (w - P(8)) * (yuzde < 0 ? 0 : yuzde) / 100;
    uint32_t r = yuzde <= 15 && !sarj ? KIRMIZI : sarj ? YESIL : BEYAZ;
    if (ic > 0) yuvarlak(x + P(4), y + P(4), ic, h - P(8), P(3), r, 0);
}

static void ust_cubuk(const char *baslik, int geri)
{
    int y = P(44), hh = P(80);
    int x = P(64);
    if (geri) {
        DugmeDurum d = dugme_kutu(P(40), y, P(220), hh);
        if (d.basik) yuvarlak(P(40), y, P(220), hh, hh / 2, YUZEY2, 0);
        if (d.odakta) odak_halkasi(P(40), y, P(220), hh, hh / 2);
        simge(I_GERI, P(52), P(40) + P(36), y + hh / 2, VURGU);
        yazi(Y_NORMAL, P(32), P(40) + P(70), taban(y, hh, P(32)), VURGU, "Geri");
        if (d.sec) { ekran_ac(E_ANA); }
        yazi_orta(Y_KALIN, P(36), W / 2, taban(y, hh, P(36)), BEYAZ, baslik);
    } else {
        resim_ciz(&logo_kucuk, x, y + hh / 2 - logo_kucuk.h / 2, 255);
        x += logo_kucuk.w + P(26);
        yazi(Y_KALIN, P(40), x, y + P(36), BEYAZ, baslik);
        yazi(Y_NORMAL, P(25), x, y + P(74), METIN2, A_AYGIT_AD);
    }
    /* sağda: USB ve pil */
    if (simdi() - pil_zaman > 2) pil_oku();
    int sx = W - P(64);
    if (pil.var) {
        char b[32];
        snprintf(b, sizeof b, "%%%d", pil.yuzde);
        int pw = P(56), ph = P(28);
        pil_simge(sx - pw - P(6), y + hh / 2 - ph / 2, pw, ph, pil.yuzde, pil.sarj);
        if (pil.sarj) simge(0xF140B, P(30), sx - pw / 2 - P(6), y + hh / 2, 0xFF000000u);
        int g = yazi_gen(Y_KALIN, P(28), b);
        yazi(Y_KALIN, P(28), sx - pw - P(22) - g, taban(y, hh, P(28)), BEYAZ, b);
        sx -= pw + P(40) + g;
    }
    if (usb_bagli()) {
        simge(I_USB, P(36), sx - P(20), y + hh / 2, METIN2);
    }
}

/* Alt çubuk: tuş göstergesi (Ses+ / Ses− / Güç) */
static void tus_kapagi(int *x, int y, const char *ad, const char *ne)
{
    int px = P(22), h = P(40);
    int g = yazi_gen(Y_KALIN, px, ad) + P(24);
    yuvarlak(*x, y, g, h, P(10), 0xFF8E8E93u, P(2));
    yazi_orta(Y_KALIN, px, *x + g / 2, taban(y, h, px), 0xFFD1D1D6u, ad);
    *x += g + P(12);
    *x += yazi(Y_NORMAL, P(24), *x, taban(y, h, P(24)), METIN3, ne) + P(30);
}

static void alt_ipucu(void)
{
    int y = H - P(78), x = P(64);
    tus_kapagi(&x, y, "Ses +", "yukarı");
    tus_kapagi(&x, y, "Ses −", "aşağı");
    tus_kapagi(&x, y, "Güç", "seç");
}

/* ───────────────────────────── İşlem (betik) yürütme ───────────────────────────── */
typedef struct {
    int calisiyor, bitti, basari, pid, fd;
    char baslik[128], durum[256], sonuc[512], satirlar[6][160];
    int satir_n, yuzde;   /* yuzde < 0: belirsiz */
    char tampon[1024]; int tn;
    double basla;
    int sonra;            /* bittiğinde gidilecek ekran */
    int tamam_ekran;      /* "Tamam"a basınca */
    int sistemi_baslat;   /* başarılıysa "Sistemi başlat" düğmesi de göster */
    int kal;              /* betik "K:" dedi: kendiliğinden yeniden başlatma, ekranda kal */
} Islem;
static Islem islem;

/* Kablosuz güncelleme (docs/mobil.md §12): sistemden "Şimdi Yükle" ya da yeni sürüm açılamadı → işlem kendiliğinden
   başlar; bitince kimse ekrana dokunmazsa sistemle yeniden açılır (başarılıysa 10 sn, olmadıysa 30 sn sonra —
   başarısız güncelleme sistemi değiştirmez). Betik "K:" derse (çekirdek geri yazılamadı) ekranda kalınır. */
static int oto;
static double oto_bitis;
#define OTO_SURE() (islem.basari ? 10.0 : 30.0)

static void islem_baslat(const char *baslik, int tamam_ekran, char *const argv[])
{
    int bo[2];
    if (pipe2(bo, O_CLOEXEC)) return;
    memset(&islem, 0, sizeof islem);
    snprintf(islem.baslik, sizeof islem.baslik, "%s", baslik);
    snprintf(islem.durum, sizeof islem.durum, "Başlıyor…");
    islem.yuzde = -1;
    islem.tamam_ekran = tamam_ekran;
    islem.basla = simdi();
    int pid = fork();
    if (pid == 0) {
        dup2(bo[1], 1);
        int g = open(RUN "/islem.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (g >= 0) dup2(g, 2);
        execv(ISLEM, argv);
        printf("S:1 İşlem başlatılamadı.\n");
        _exit(127);
    }
    close(bo[1]);
    fcntl(bo[0], F_SETFL, O_NONBLOCK);
    islem.pid = pid; islem.fd = bo[0]; islem.calisiyor = 1;
    ekran = E_ISLEM; odak = 0; yeniden_ciz = 1;
}

/* Betik çıktısı: D:durum  Y:yüzde  A:adım (liste satırı)  S:<0|1> sonuç metni */
static void islem_satir(char *s)
{
    if (!strncmp(s, "D:", 2)) snprintf(islem.durum, sizeof islem.durum, "%s", s + 2);
    else if (!strncmp(s, "Y:", 2)) islem.yuzde = atoi(s + 2);
    else if (!strncmp(s, "A:", 2)) {
        if (islem.satir_n == DIZI(islem.satirlar)) {
            memmove(islem.satirlar[0], islem.satirlar[1], sizeof islem.satirlar[0] * (DIZI(islem.satirlar) - 1));
            islem.satir_n--;
        }
        snprintf(islem.satirlar[islem.satir_n++], sizeof islem.satirlar[0], "%s", s + 2);
    } else if (!strncmp(s, "S:", 2)) {
        islem.basari = s[2] == '0';
        snprintf(islem.sonuc, sizeof islem.sonuc, "%s", s[3] ? s + 4 : "");
    } else if (!strncmp(s, "B:", 2)) islem.sistemi_baslat = 1;
    else if (!strncmp(s, "K:", 2)) islem.kal = 1;
    yeniden_ciz = 1;
}

static void islem_oku(void)
{
    if (!islem.calisiyor) return;
    for (;;) {
        int r = read(islem.fd, islem.tampon + islem.tn, sizeof islem.tampon - 1 - islem.tn);
        if (r > 0) {
            islem.tn += r;
            islem.tampon[islem.tn] = 0;
            char *nl;
            while ((nl = memchr(islem.tampon, '\n', islem.tn))) {
                *nl = 0;
                islem_satir(islem.tampon);
                int kalan = islem.tn - (int)(nl + 1 - islem.tampon);
                memmove(islem.tampon, nl + 1, kalan);
                islem.tn = kalan;
            }
            if (islem.tn >= (int)sizeof islem.tampon - 1) islem.tn = 0;
            continue;
        }
        if (r == 0) {
            int st = 0;
            waitpid(islem.pid, &st, 0);
            close(islem.fd);
            islem.calisiyor = 0; islem.bitti = 1;
            int kod = WIFEXITED(st) ? WEXITSTATUS(st) : 1;
            if (!islem.sonuc[0]) {
                islem.basari = kod == 0;
                snprintf(islem.sonuc, sizeof islem.sonuc, "%s", kod == 0 ? "İşlem tamamlandı." : "İşlem tamamlanamadı.");
            }
            if (kod != 0) islem.basari = 0;
            odak = 0;
            yeniden_ciz = 1;
        }
        break;
    }
}

/* Betikten kısa bir liste al (eşzamanlı; yalnız hızlı sorgular). Satırları ayırıp döndürür. */
#define LISTE_EN 32
typedef struct { char satir[LISTE_EN][256]; int n; double zaman; } Liste;

static void liste_al(Liste *l, const char *a1, const char *a2)
{
    l->n = 0;
    l->zaman = simdi();
    int bo[2];
    if (pipe2(bo, O_CLOEXEC)) return;
    int pid = fork();
    if (pid == 0) {
        dup2(bo[1], 1);
        int g = open(RUN "/islem.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (g >= 0) dup2(g, 2);
        execl(ISLEM, ISLEM, a1, a2, (char *)NULL);
        _exit(127);
    }
    close(bo[1]);
    FILE *f = fdopen(bo[0], "r");
    char s[512];
    while (f && fgets(s, sizeof s, f)) {
        s[strcspn(s, "\n")] = 0;
        if (l->n < LISTE_EN && s[0]) snprintf(l->satir[l->n++], sizeof l->satir[0], "%s", s);
    }
    if (f) fclose(f); else close(bo[0]);
    waitpid(pid, NULL, 0);
}

/* "a|b|c" alanını al */
static void alan(const char *s, int i, char *b, int n)
{
    while (i-- > 0 && s) { s = strchr(s, '|'); if (s) s++; }
    if (!s) { b[0] = 0; return; }
    int k = 0;
    while (s[k] && s[k] != '|' && k < n - 1) { b[k] = s[k]; k++; }
    b[k] = 0;
}

/* ───────────────────────────── Onay ekranı ───────────────────────────── */
static struct {
    char baslik[160], metin[1200], evet[64];
    int tehlike;
    char *argv[6]; char arg[6][256];
    char islem_baslik[128];
    int sonra;     /* işlem bitince "Tamam" ekranı */
    int ikinci;    /* çift onay: ikinci soruyu da sor */
    char ikinci_metin[400];
    int asama;
} onay;

static void onay_sor(const char *baslik, const char *metin, const char *evet, int tehlike, const char *islem_baslik,
                     int sonra, const char *a1, const char *a2, const char *a3)
{
    memset(&onay, 0, sizeof onay);
    snprintf(onay.baslik, sizeof onay.baslik, "%s", baslik);
    snprintf(onay.metin, sizeof onay.metin, "%s", metin);
    snprintf(onay.evet, sizeof onay.evet, "%s", evet);
    snprintf(onay.islem_baslik, sizeof onay.islem_baslik, "%s", islem_baslik);
    onay.tehlike = tehlike; onay.sonra = sonra;
    const char *a[] = {ISLEM, a1, a2, a3};
    int k = 0;
    for (int i = 0; i < 4; i++)
        if (a[i]) { snprintf(onay.arg[k], sizeof onay.arg[0], "%s", a[i]); onay.argv[k] = onay.arg[k]; k++; }
    onay.argv[k] = NULL;
    int geri = ekran;
    ekran_ac(E_ONAY);
    onceki_ekran = geri;
}

static void ciz_onay(void)
{
    int en = P(1100), x = (W - en) / 2;
    int y = H / 2 - P(300);
    daire(W / 2, y + P(60), P(60), onay.tehlike ? 0x33FF453Au : 0x330A84FFu);
    simge(onay.tehlike ? I_UYARI : I_BILGI, P(70), W / 2, y + P(60), onay.tehlike ? KIRMIZI : VURGU);
    y += P(160);
    yazi_orta(Y_KALIN, P(46), W / 2, y + P(40), BEYAZ, onay.asama ? "Emin misiniz?" : onay.baslik);
    y += P(80);
    y += paragraf(Y_NORMAL, P(29), x, y, en, METIN2,
                  onay.asama ? (onay.ikinci_metin[0] ? onay.ikinci_metin : "Bu işlem geri alınamaz.") : onay.metin, 1, 1.45);
    y += P(50);
    int bw = P(380), bh = P(92), ara = P(36);
    int bx = W / 2 - bw - ara / 2;
    if (y + bh > H - P(120)) y = H - P(120) - bh;
    if (dugme(bx, y, bw, bh, "Vazgeç", D_NORMAL)) { ekran_ac(onceki_ekran); return; }
    if (dugme(bx + bw + ara, y, bw, bh, onay.asama || !onay.ikinci ? onay.evet : "Devam", onay.tehlike ? D_TEHLIKE : D_BIRINCIL)) {
        if (onay.ikinci && !onay.asama) { onay.asama = 1; odak = 0; yeniden_ciz = 1; return; }
        islem_baslat(onay.islem_baslik, onay.sonra, onay.argv);
    }
}

/* ───────────────────────────── İşlem ekranı ───────────────────────────── */
static void ciz_islem(void)
{
    int y = H / 2 - P(330);
    if (islem.calisiyor) {
        int k = kure_n ? (int)((simdi() - islem.basla) * 18) % kure_n : 0;
        if (kure_n) resim_ciz(&kure[k], W / 2 - kure[k].w / 2, y, 255);
        else resim_ciz(&logo_buyuk, W / 2 - logo_buyuk.w / 2, y, 255);
    } else {
        daire(W / 2, y + P(90), P(80), islem.basari ? 0x3330D158u : 0x33FF453Au);
        simge(islem.basari ? I_TIK : I_UYARI, P(96), W / 2, y + P(90), islem.basari ? YESIL : KIRMIZI);
    }
    y += P(220);
    yazi_orta(Y_KALIN, P(44), W / 2, y + P(36), BEYAZ, islem.baslik);
    y += P(70);
    int en = P(1100), x = (W - en) / 2;
    if (islem.calisiyor) {
        y += paragraf(Y_NORMAL, P(30), x, y, en, METIN2, islem.durum, 1, 1.4);
        y += P(30);
        int bw = P(560), bh = P(10), bx = W / 2 - bw / 2;
        yuvarlak(bx, y, bw, bh, bh / 2, YUZEY3, 0);
        if (islem.yuzde >= 0) {
            int g = bw * (islem.yuzde > 100 ? 100 : islem.yuzde) / 100;
            if (g > 0) yuvarlak(bx, y, g < bh ? bh : g, bh, bh / 2, BEYAZ, 0);
            char b[16];
            snprintf(b, sizeof b, "%%%d", islem.yuzde);
            yazi_orta(Y_NORMAL, P(24), W / 2, y + P(52), METIN3, b);
        } else {   /* belirsiz: kayan parça */
            double t = fmod(simdi() - islem.basla, 1.6) / 1.6;
            int pg = bw / 4, px = bx + (int)((bw + pg) * t) - pg;
            kirp(bx, y, bw, bh);
            yuvarlak(px, y, pg, bh, bh / 2, BEYAZ, 0);
            kirp_sifirla();
        }
        y += P(90);
        for (int i = 0; i < islem.satir_n; i++) {
            yazi_orta(Y_NORMAL, P(24), W / 2, y + P(26), METIN3, islem.satirlar[i]);
            y += P(38);
        }
        yazi_orta(Y_NORMAL, P(24), W / 2, H - P(60), METIN3, "Bitene kadar tableti kapatmayın.");
    } else {
        y += paragraf(Y_NORMAL, P(30), x, y, en, METIN2, islem.sonuc, 1, 1.4);
        y += P(50);
        int bw = P(380), bh = P(92);
        if (islem.basari && islem.sistemi_baslat) {
            int ara = P(36), bx = W / 2 - bw - ara / 2;
            if (dugme(bx, y, bw, bh, "Tamam", D_NORMAL)) ekran_ac(islem.tamam_ekran);
            if (dugme(bx + bw + ara, y, bw, bh, "Sistemi Başlat", D_BIRINCIL)) { yeniden_neden = 0; ekran_ac(E_KAPAT); }
        } else if (dugme(W / 2 - bw / 2, y, bw, bh, "Tamam", D_BIRINCIL)) ekran_ac(islem.tamam_ekran);
        if (oto && oto_bitis > 0 && !islem.kal) {
            char b[160];
            int kalan = (int)(OTO_SURE() - (simdi() - oto_bitis) + 0.99);
            snprintf(b, sizeof b, "Tablet %d sn içinde yeniden başlayacak. Beklemek için ekrana dokunun.", kalan > 0 ? kalan : 0);
            yazi_orta(Y_NORMAL, P(24), W / 2, H - P(60), METIN3, b);
        }
    }
}

/* ───────────────────────────── Yeniden başlatma ───────────────────────────── */

static void diskleri_birak(void)
{
    sync();
    if (fork() == 0) { execl(ISLEM, ISLEM, "birak", (char *)NULL); _exit(0); }
    int st;
    wait(&st);
    sync();
}

static int yeniden_baslat(int ne)
{
    diskleri_birak();
    if (ne == 1) return reboot(RB_POWER_OFF);
    const char *arg = ne == 2 ? "bootloader" : ne == 3 ? "recovery" : NULL;
    if (arg) return (int)syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART2, arg);
    return reboot(RB_AUTOBOOT);
}

static void ciz_kapat(void)
{
    /* Kısa geçiş ekranı: logo + yazı; bir kare çizildikten sonra ana döngü yeniden başlatır */
    resim_ciz(&logo_buyuk, W / 2 - logo_buyuk.w / 2, H / 2 - logo_buyuk.h / 2 - P(40), 255);
    const char *m[] = {"AngoraOS başlatılıyor…", "Kapanıyor…", "Fastboot'a geçiliyor…", "Kurtarma yeniden açılıyor…"};
    yazi_orta(Y_NORMAL, P(30), W / 2, H / 2 + logo_buyuk.h / 2 + P(40), METIN2, m[yeniden_neden]);
}

/* ───────────────────────────── Ana menü ───────────────────────────── */
static void testlere_basla(int hepsi);
static Liste guncelleme_liste, yedek_liste, gunluk_liste;

static int karo(int x, int y, int w, int h, uint32_t sim, uint32_t renk, const char *baslik, const char *alt)
{
    DugmeDurum d = dugme_kutu(x, y, w, h);
    yuvarlak(x, y, w, h, P(30), d.basik ? YUZEY2 : YUZEY, 0);
    if (d.odakta) odak_halkasi(x, y, w, h, P(30));
    int r = P(38);
    daire(x + P(32) + r, y + P(32) + r, r, renk);
    simge(sim, P(46), x + P(32) + r, y + P(32) + r, 0xFFFFFFFFu);
    yazi(Y_KALIN, P(32), x + P(32), y + h - P(68), BEYAZ, baslik);
    yazi(Y_NORMAL, P(24), x + P(32), y + h - P(30), METIN2, alt);
    return d.sec;
}

static char acilis_notu[200];   /* sistem art arda açılamadığı için kendiliğinden açıldıysa */

static void ciz_ana(void)
{
    ust_cubuk("Angora Kurtarma", 0);
    if (acilis_notu[0]) yazi_orta(Y_KALIN, P(24), W / 2, P(142), KIRMIZI, acilis_notu);
    int yatay = W >= H;
    int sutun = yatay ? 3 : 2;
    int x0 = P(64), y0 = P(170), ara = P(24);
    int en = W - 2 * x0;
    int alt = H - P(130);
    int satir_n = yatay ? 3 : 5;
    int kw = (en - ara * (sutun - 1)) / sutun, kh = (alt - y0 - ara * (satir_n - 1)) / satir_n;
    if (kh > P(300)) kh = P(300);
    struct { uint32_t s, r; const char *b, *a; } k[] = {
        {I_BASLAT, YESIL, "Sistemi Başlat", "AngoraOS'u normal açar"},
        {I_GUNCELLE, VURGU, "Güncelleme Yükle", "İmzalı AngoraOS paketini kurar"},
        {I_ONAR, TURUNCU, "Sistemi Onar", "Diski denetler, ayarları düzeltir"},
        {I_YEDEK, 0xFF5E5CE6u, "Yedekle ve Geri Yükle", "Kişisel dosyalarınız ve ayarlarınız"},
        {I_SIL, KIRMIZI, "Fabrika Ayarları", "Kişisel verileri siler"},
        {I_TEST, 0xFF64D2FFu, "Donanım Testi", "Ekran, dokunmatik, tuşlar, pil…"},
        {I_BELGE, 0xFF8E8E93u, "Günlükler", "Son açılış ve çökme kayıtları"},
        {pil.sarj ? I_PIL_SARJ : I_PIL, 0xFF30B0C7u, "Pil", ""},
        {I_USB, 0xFFBF5AF2u, "Bilgisayar Bağlantısı", "USB ile dosya gönder, yedek indir"},
    };
    char pil_alt[64];
    if (pil.var) snprintf(pil_alt, sizeof pil_alt, "%%%d · %s", pil.yuzde, pil.sarj ? "Şarj oluyor" : pil.dolu ? "Dolu" : pil.takili ? "Takılı" : "Pille çalışıyor");
    else snprintf(pil_alt, sizeof pil_alt, "Pil bilgisi okunamadı");
    k[7].a = pil_alt;
    for (int i = 0; i < DIZI(k); i++) {
        int c = i % sutun, s = i / sutun;
        if (karo(x0 + c * (kw + ara), y0 + s * (kh + ara), kw, kh, k[i].s, k[i].r, k[i].b, k[i].a)) {
            switch (i) {
            case 0: yeniden_neden = 0; ekran_ac(E_KAPAT); break;
            case 1: liste_al(&guncelleme_liste, "guncelleme-liste", NULL); ekran_ac(E_GUNCELLEME); break;
            case 2: ekran_ac(E_ONAR); break;
            case 3: liste_al(&yedek_liste, "yedek-liste", NULL); ekran_ac(E_YEDEK); break;
            case 4: ekran_ac(E_FABRIKA); break;
            case 5: ekran_ac(E_TEST_LISTE); break;
            case 6: liste_al(&gunluk_liste, "gunluk-liste", NULL); ekran_ac(E_GUNLUK_LISTE); break;
            case 7: ekran_ac(E_PIL); break;
            case 8: ekran_ac(E_BAGLANTI); break;
            }
            return;
        }
    }
    alt_ipucu();
    /* sağ altta: Fastboot ve Kapat */
    int bh = P(76), by = H - P(96);
    int bw2 = P(220), bw1 = P(250);
    if (dugme(W - P(64) - bw2, by, bw2, bh, "Kapat", D_NORMAL)) { yeniden_neden = 1; ekran_ac(E_KAPAT); }
    if (dugme(W - P(64) - bw2 - P(20) - bw1, by, bw1, bh, "Fastboot", D_NORMAL)) {
        onay_sor("Fastboot'a geçilsin mi?",
                 "Tablet, bilgisayardan yazılım yüklemeye yarayan Fastboot kipinde yeniden başlar. Çıkmak için Güç tuşunu "
                 "uzun basılı tutun ya da bilgisayardan \"fastboot reboot\" yazın.",
                 "Fastboot'a Geç", 0, "", E_ANA, NULL, NULL, NULL);
        onay.argv[0] = NULL;   /* betik yok: doğrudan yeniden başlatılır */
    }
}

/* ───────────────────────────── Pil ekranı ───────────────────────────── */
static void ciz_pil(void)
{
    ust_cubuk("Pil", 1);
    if (simdi() - pil_zaman > 1) pil_oku();
    if (!pil.var) {
        yazi_orta(Y_NORMAL, P(32), W / 2, H / 2, METIN2, "Pil bilgisi okunamadı.");
        return;
    }
    int bw = P(520), bh = P(240), bx = W / 2 - bw / 2, by = P(260);
    yuvarlak(bx, by, bw, bh, P(44), 0xFF8E8E93u, P(8));
    yuvarlak(bx + bw + P(8), by + bh / 3, P(22), bh / 3, P(10), 0xFF8E8E93u, 0);
    int ic = (bw - P(36)) * pil.yuzde / 100;
    uint32_t r = pil.yuzde <= 15 && !pil.sarj ? KIRMIZI : pil.yuzde <= 30 && !pil.sarj ? SARI : YESIL;
    if (ic > 0) yuvarlak(bx + P(18), by + P(18), ic, bh - P(36), P(28), r, 0);
    if (pil.sarj) simge(0xF140B, P(150), W / 2, by + bh / 2, 0xFFFFFFFFu);
    char b[160];
    snprintf(b, sizeof b, "%%%d", pil.yuzde);
    yazi_orta(Y_KALIN, P(96), W / 2, by + bh + P(140), BEYAZ, b);
    snprintf(b, sizeof b, "%s", pil.sarj ? "Şarj oluyor" : pil.dolu ? "Tam dolu" : pil.takili ? "Şarj aleti takılı, şarj olmuyor" : "Pille çalışıyor");
    yazi_orta(Y_NORMAL, P(34), W / 2, by + bh + P(200), METIN2, b);
    char v[48] = "", t[48] = "", a[48] = "";
    if (pil.volt > 0) { snprintf(v, sizeof v, "%.2f V", pil.volt); char *q = strchr(v, '.'); if (q) *q = ','; }
    if (pil.sicaklik > -100) { snprintf(t, sizeof t, "%.1f °C", pil.sicaklik); char *q = strchr(t, '.'); if (q) *q = ','; }
    if (pil.akim_ma != 0) snprintf(a, sizeof a, "%s%.0f mA", pil.akim_ma > 0 ? "+" : "", pil.akim_ma);
    const char *saglik = !strcmp(pil.saglik, "Good") ? "İyi" : pil.saglik[0] ? pil.saglik : "";
    struct { const char *ad, *deger; } d[] = {{"Gerilim", v}, {"Sıcaklık", t}, {"Akım", a}, {"Sağlık", saglik}};
    int n = 0;
    for (int i = 0; i < 4; i++) if (d[i].deger[0]) n++;
    int kw = P(300), ara = P(24), x = W / 2 - (n * kw + (n - 1) * ara) / 2, y = by + bh + P(260);
    for (int i = 0; i < 4; i++) {
        if (!d[i].deger[0]) continue;
        yuvarlak(x, y, kw, P(130), P(24), YUZEY, 0);
        yazi_orta(Y_NORMAL, P(24), x + kw / 2, y + P(46), METIN2, d[i].ad);
        yazi_orta(Y_KALIN, P(36), x + kw / 2, y + P(100), BEYAZ, d[i].deger);
        x += kw + ara;
    }
}

/* ───────────────────────────── Bilgisayar bağlantısı ───────────────────────────── */
static void ciz_baglanti(void)
{
    ust_cubuk("Bilgisayar Bağlantısı", 1);
    int bagli = usb_bagli();
    int y = P(200);
    daire(W / 2, y + P(80), P(80), bagli ? 0x3330D158u : 0x338E8E93u);
    simge(I_USB, P(96), W / 2, y + P(80), bagli ? YESIL : METIN2);
    y += P(200);
    yazi_orta(Y_KALIN, P(40), W / 2, y + P(30), BEYAZ, bagli ? "Bilgisayara bağlı" : "Bilgisayara bağlı değil");
    y += P(70);
    int en = P(1200), x = (W - en) / 2;
    char m[600];
    if (bagli)
        snprintf(m, sizeof m, "Bilgisayarınızda bir internet tarayıcısı açıp adres çubuğuna aşağıdaki adresi yazın. "
                 "Oradan güncelleme yükleyebilir, yedek indirip geri yükleyebilir ve günlükleri alabilirsiniz.");
    else
        snprintf(m, sizeof m, "Tableti USB kablosuyla bilgisayara bağlayın. Bağlanınca bilgisayarınızda bir internet "
                 "tarayıcısı açıp aşağıdaki adrese gidin.");
    y += paragraf(Y_NORMAL, P(30), x, y, en, METIN2, m, 1, 1.45);
    y += P(40);
    char adres[64];
    snprintf(adres, sizeof adres, "http://%s", A_IP);
    int aw = yazi_gen(Y_KALIN, P(56), adres) + P(80);
    yuvarlak(W / 2 - aw / 2, y, aw, P(110), P(28), YUZEY, 0);
    yazi_orta(Y_KALIN, P(56), W / 2, taban(y, P(110), P(56)), BEYAZ, adres);
    y += P(150);
    static Liste ip;
    if (simdi() - ip.zaman > 3) liste_al(&ip, "bilgisayar-ip", NULL);
    char pc[64] = "";
    if (bagli && ip.n) snprintf(pc, sizeof pc, "%s", ip.satir[0]);
    snprintf(m, sizeof m, "Geliştiriciler için: ssh root@%s · telnet %s%s%s", A_IP, A_IP, pc[0] ? " · bilgisayarın adresi " : "", pc);
    yazi_orta(Y_NORMAL, P(24), W / 2, y + P(20), METIN3, m);

    /* AngoraOS açılınca USB tanılama portu açık mı (sistemdeki kayıt; kurtarmada port her zaman açıktır) */
    static Liste su;
    if (su.zaman == 0 || simdi() - su.zaman > 30) liste_al(&su, "sistem-usb", NULL);
    if (su.n && strcmp(su.satir[0], "yok")) {
        int acik = !strcmp(su.satir[0], "tani");
        y += P(70);
        int bw = P(200), bh = P(70);
        char s[160];
        snprintf(s, sizeof s, "Tanılama portu (sistem açılınca): %s", acik ? "Açık" : "Kapalı");
        int sw = yazi_gen(Y_NORMAL, P(28), s);
        int sx = W / 2 - (sw + P(30) + bw) / 2;
        yazi(Y_NORMAL, P(28), sx, taban(y, bh, P(28)), acik ? BEYAZ : METIN2, s);
        if (dugme(sx + sw + P(30), y, bw, bh, acik ? "Kapat" : "Aç", D_NORMAL)) {
            liste_al(&su, "sistem-usb-yaz", acik ? "sarj" : "tani");
            if (!su.n) liste_al(&su, "sistem-usb", NULL);
            yeniden_ciz = 1;
        }
    }
}

/* ───────────────────────────── Güncelleme ───────────────────────────── */
static char secili_dosya[256], secili_ad[256];

static void ciz_guncelleme(void)
{
    ust_cubuk("Güncelleme Yükle", 1);
    if (simdi() - guncelleme_liste.zaman > 3 && !basili) liste_al(&guncelleme_liste, "guncelleme-liste", NULL);
    int x = P(240), en = W - 2 * x, y = P(170);
    int n = 0;
    for (int i = 0; i < guncelleme_liste.n; i++) {
        const char *s = guncelleme_liste.satir[i];
        char tur[16], yol[256], ad[128], ac[128], sag[64];
        alan(s, 0, tur, sizeof tur); alan(s, 1, yol, sizeof yol); alan(s, 2, ad, sizeof ad);
        alan(s, 3, ac, sizeof ac); alan(s, 4, sag, sizeof sag);
        if (strcmp(tur, "paket") && strcmp(tur, "onceki")) continue;
        if (y + P(130) > H - P(260)) break;
        int onceki_mi = !strcmp(tur, "onceki");
        if (satir(x, y, en, P(120), onceki_mi ? I_BASLAT : I_GUNCELLE, onceki_mi ? TURUNCU : VURGU, ad, ac, sag, 1)) {
            snprintf(secili_dosya, sizeof secili_dosya, "%s", yol);
            snprintf(secili_ad, sizeof secili_ad, "%s", ad);
            if (onceki_mi) {
                onay_sor("Önceki sürüme dönülsün mü?",
                         "Şu anki AngoraOS sistemi bir önceki sürümle yer değiştirir. Kişisel dosyalarınız ve ayarlarınız "
                         "önceki sürüme taşınır. İstediğiniz zaman yeniden bu ekrandan geri dönebilirsiniz.",
                         "Önceki Sürüme Dön", 0, "Önceki sürüme dönülüyor", E_ANA, "onceki-surum", NULL, NULL);
            } else {
                static char *argv[] = {ISLEM, "dogrula", secili_dosya, NULL};
                islem_baslat("Paket denetleniyor", E_GUNCELLEME, argv);
            }
            return;
        }
        y += P(140);
        n++;
    }
    if (!n) {
        y = P(220);
        daire(W / 2, y + P(70), P(70), 0x330A84FFu);
        simge(I_GUNCELLE, P(80), W / 2, y + P(70), VURGU);
        y += P(180);
        yazi_orta(Y_KALIN, P(38), W / 2, y + P(30), BEYAZ, "Güncelleme dosyası bulunamadı");
        y += P(70);
    }
    char m[700];
    snprintf(m, sizeof m, "Güncelleme dosyaları (.angora) AngoraOS imzası taşır; imzası tutmayan ya da başka bir aygıt için "
             "hazırlanmış dosya yüklenmez. Bilgisayardan göndermek için tableti USB ile bağlayıp tarayıcıda http://%s "
             "adresini açın. Dosya, tabletin dahili belleğinde angora/guncelleme klasörüne de konabilir.", A_IP);
    int en2 = P(1200);
    paragraf(Y_NORMAL, P(27), (W - en2) / 2, H - P(250), en2, METIN3, m, 1, 1.45);
}

/* Doğrulama başarılıysa onay → kur */
static void dogrulama_sonrasi(void)
{
    if (islem.bitti && islem.basari && !strcmp(islem.baslik, "Paket denetleniyor") && ekran == E_ISLEM) {
        char m[1200];
        snprintf(m, sizeof m, "%s\n\nSistem yeni sürümle değiştirilir; kişisel dosyalarınız ve ayarlarınız yeni sürüme "
                 "taşınır. Şu anki sürüm saklanır, sorun çıkarsa bu ekrandan ona geri dönebilirsiniz. Bu işlem birkaç "
                 "dakika sürer; şarj aleti takılı olsun.", islem.sonuc);
        onay_sor("Güncelleme yüklensin mi?", m, "Yükle", 0, "Güncelleme yükleniyor", E_ANA, "guncelle", secili_dosya, NULL);
        onceki_ekran = E_GUNCELLEME;
    }
}

/* ───────────────────────────── Yedek ───────────────────────────── */
static void ciz_yedek(void)
{
    ust_cubuk("Yedekle ve Geri Yükle", 1);
    if (simdi() - yedek_liste.zaman > 3 && !basili) liste_al(&yedek_liste, "yedek-liste", NULL);
    int x = P(240), en = W - 2 * x, y = P(170);
    int sistem_var = 0;
    for (int i = 0; i < yedek_liste.n; i++) if (!strncmp(yedek_liste.satir[i], "sistem|1", 8)) sistem_var = 1;
    if (sistem_var && satir(x, y, en, P(120), I_INDIR, 0xFF5E5CE6u, "Tablete yedek al",
                            "Kişisel dosyalar ve ayarlar, tabletin kendi belleğine", "", 1)) {
        onay_sor("Yedek alınsın mı?", "Kişisel dosyalarınız (Belgeler, Resimler, İndirilenler…), ayarlarınız, kayıtlı "
                 "Wi-Fi ağları ve eşleşmiş Bluetooth aygıtları tabletin dahili belleğine sıkıştırılmış tek bir dosya olarak "
                 "yedeklenir. Fabrika ayarlarına dönüşte bu yedek silinmez.",
                 "Yedek Al", 0, "Yedek alınıyor", E_YEDEK, "yedek-al", NULL, NULL);
        return;
    }
    if (sistem_var) y += P(150);
    int n = 0;
    for (int i = 0; i < yedek_liste.n; i++) {
        const char *s = yedek_liste.satir[i];
        char tur[16], yol[256], ad[128], ac[128], sag[64];
        alan(s, 0, tur, sizeof tur); alan(s, 1, yol, sizeof yol); alan(s, 2, ad, sizeof ad);
        alan(s, 3, ac, sizeof ac); alan(s, 4, sag, sizeof sag);
        if (strcmp(tur, "yedek")) continue;
        if (!n) { yazi(Y_KALIN, P(26), x + P(8), y + P(26), METIN3, "GERİ YÜKLENEBİLECEK YEDEKLER"); y += P(50); }
        if (y + P(130) > H - P(230)) break;
        if (satir(x, y, en, P(120), I_YEDEK, 0xFF5E5CE6u, ad, ac, sag, 1)) {
            snprintf(secili_dosya, sizeof secili_dosya, "%s", yol);
            onay_sor("Bu yedek geri yüklensin mi?", "Yedekteki dosyalar ve ayarlar şu ankilerin yerine konur. Yedekte "
                     "olmayan yeni dosyalarınız silinmez. Geri yüklemeden önce şu anki durumunuz da ayrıca yedeklenir.",
                     "Geri Yükle", 0, "Yedek geri yükleniyor", E_YEDEK, "yedek-geri", secili_dosya, NULL);
            return;
        }
        y += P(140);
        n++;
    }
    if (!sistem_var) {
        yazi_orta(Y_NORMAL, P(30), W / 2, y + P(60), KIRMIZI, "AngoraOS sistemi bulunamadı ya da açılamadı.");
        y += P(100);
    }
    if (!n && sistem_var) yazi_orta(Y_NORMAL, P(28), W / 2, y + P(40), METIN3, "Henüz alınmış bir yedek yok.");
    char m[600];
    snprintf(m, sizeof m, "Yedeği bilgisayara indirmek ya da bilgisayardaki bir yedeği tablete göndermek için tableti USB ile "
             "bağlayıp tarayıcıda http://%s adresini açın.", A_IP);
    int en2 = P(1200);
    paragraf(Y_NORMAL, P(27), (W - en2) / 2, H - P(200), en2, METIN3, m, 1, 1.45);
}

/* ───────────────────────────── Onar ───────────────────────────── */
static void ciz_onar(void)
{
    ust_cubuk("Sistemi Onar", 1);
    int x = P(240), en = W - 2 * x, y = P(200);
    if (satir(x, y, en, P(140), I_DISK, TURUNCU, "Diski denetle ve onar",
              "Dahili belleği ve AngoraOS sistem dosyasını denetler, bozuk kayıtları düzeltir", "", 1)) {
        onay_sor("Disk denetlensin mi?", "Dahili bellek ve AngoraOS sistem dosyası baştan sona denetlenir, bulunan "
                 "hatalar düzeltilir. Dosyalarınız silinmez. Birkaç dakika sürebilir.",
                 "Denetle", 0, "Disk denetleniyor", E_ONAR, "disk-onar", NULL, NULL);
        return;
    }
    y += P(164);
    if (satir(x, y, en, P(140), I_EV, 0xFF64D2FFu, "Ana ekran ayarlarını sıfırla",
              "Ana ekran, dock ve kabuk ayarları ilk haline döner; dosyalarınız kalır", "", 1)) {
        onay_sor("Ana ekran ayarları sıfırlansın mı?", "Ana ekran düzeni, dock, duvar kâğıdı ve kabuk ayarları ilk haline "
                 "döner. Ana ekran açılmıyor ya da takılıyorsa işe yarar. Eski ayarlar silinmez, yanına yedeklenir. "
                 "Dosyalarınız ve uygulamalarınız etkilenmez.",
                 "Sıfırla", 0, "Ayarlar sıfırlanıyor", E_ONAR, "kabuk-sifirla", NULL, NULL);
        return;
    }
}

/* ───────────────────────────── Fabrika ayarları ───────────────────────────── */
static void ciz_fabrika(void)
{
    ust_cubuk("Fabrika Ayarları", 1);
    int en = P(1200), x = (W - en) / 2, y = P(190);
    yazi(Y_KALIN, P(30), x, y + P(30), BEYAZ, "Silinecekler");
    y += P(56);
    const char *sil[] = {"Kişisel dosyalarınız: Belgeler, Resimler, İndirilenler, Masaüstü ve diğerleri",
                         "Uygulama ayarları, ana ekran düzeni ve hesaplar",
                         "Kayıtlı Wi-Fi ağları ve eşleşmiş Bluetooth aygıtları",
                         "Android uygulamalarının verileri",
                         "Kullanıcı parolası ilk haline (1234) döner"};
    for (int i = 0; i < DIZI(sil); i++) {
        simge(I_CARPI, P(30), x + P(16), y + P(20), KIRMIZI);
        yazi(Y_NORMAL, P(27), x + P(50), y + P(30), METIN2, sil[i]);
        y += P(46);
    }
    y += P(24);
    yazi(Y_KALIN, P(30), x, y + P(30), BEYAZ, "Kalacaklar");
    y += P(56);
    const char *kal[] = {"AngoraOS sistemi ve yüklü güncellemeler", "Tablete alınmış yedekler"};
    for (int i = 0; i < DIZI(kal); i++) {
        simge(I_TIK, P(30), x + P(16), y + P(20), YESIL);
        yazi(Y_NORMAL, P(27), x + P(50), y + P(30), METIN2, kal[i]);
        y += P(46);
    }
    y += P(50);
    int bw = P(380), bh = P(92), ara = P(36), bx = W / 2 - bw - ara / 2;
    if (dugme(bx, y, bw, bh, "Önce Yedek Al", D_NORMAL)) {
        static char *argv[] = {ISLEM, "yedek-al", NULL};
        islem_baslat("Yedek alınıyor", E_FABRIKA, argv);
        return;
    }
    if (dugme(bx + bw + ara, y, bw, bh, "Sıfırla", D_TEHLIKE)) {
        onay_sor("Fabrika ayarlarına dönülsün mü?", "Yukarıda sayılan her şey silinir ve tablet ilk kurulduğu haline döner.",
                 "Sil ve Sıfırla", 1, "Fabrika ayarlarına dönülüyor", E_ANA, "fabrika", NULL, NULL);
        onay.ikinci = 1;
        snprintf(onay.ikinci_metin, sizeof onay.ikinci_metin, "Silinen kişisel veriler geri getirilemez. Yedek almadıysanız "
                 "Vazgeç'e basıp önce yedek alın.");
        onceki_ekran = E_FABRIKA;
    }
}

/* ───────────────────────────── Günlükler ───────────────────────────── */
#define GSATIR_EN 6000
static char *gsatir[GSATIR_EN];
static int gsatir_n, gkaydir;
static char gbaslik[128];

static void gunluk_yukle(const char *yol)
{
    for (int i = 0; i < gsatir_n; i++) free(gsatir[i]);
    gsatir_n = 0;
    FILE *f = fopen(yol, "r");
    if (!f) return;
    int px = P(22);
    int en_kar = (W - P(160)) / (yazi_gen(Y_MONO, px, "M") ? yazi_gen(Y_MONO, px, "M") : 1);
    char s[4096];
    while (fgets(s, sizeof s, f)) {
        s[strcspn(s, "\n")] = 0;
        for (char *q = s; *q; q++) if ((unsigned char)*q < 32 && *q != '\t') *q = ' ';
        /* uzun satırları ekran genişliğinde böl (UTF-8 karakter sayarak) */
        const char *p = s;
        do {
            const char *bas = p;
            int k = 0;
            while (*p && k < en_kar) { utf8(&p); k++; }
            int n = (int)(p - bas);
            if (gsatir_n == GSATIR_EN) { free(gsatir[0]); memmove(gsatir, gsatir + 1, sizeof gsatir[0] * (GSATIR_EN - 1)); gsatir_n--; }
            gsatir[gsatir_n] = strndup(bas, n);
            gsatir_n++;
        } while (*p);
    }
    fclose(f);
}

static int gunluk_gorunur(void) { return (H - P(170) - P(150)) / P(32); }

static void ciz_gunluk_liste(void)
{
    ust_cubuk("Günlükler", 1);
    int x = P(240), en = W - 2 * x, y = P(170);
    int n = 0;
    for (int i = 0; i < gunluk_liste.n && y + P(130) < H - P(40); i++) {
        const char *s = gunluk_liste.satir[i];
        char kimlik[64], ad[128], ac[160], sag[64];
        alan(s, 0, kimlik, sizeof kimlik); alan(s, 1, ad, sizeof ad); alan(s, 2, ac, sizeof ac); alan(s, 3, sag, sizeof sag);
        if (satir(x, y, en, P(120), I_BELGE, 0xFF8E8E93u, ad, ac, sag, 1)) {
            if (fork() == 0) { execl(ISLEM, ISLEM, "gunluk-yaz", kimlik, RUN "/gunluk.txt", (char *)NULL); _exit(1); }
            wait(NULL);
            gunluk_yukle(RUN "/gunluk.txt");
            snprintf(gbaslik, sizeof gbaslik, "%s", ad);
            gkaydir = gsatir_n - gunluk_gorunur();
            if (gkaydir < 0) gkaydir = 0;
            ekran_ac(E_GUNLUK);
            onceki_ekran = E_GUNLUK_LISTE;
            return;
        }
        y += P(140);
        n++;
    }
    if (!n) yazi_orta(Y_NORMAL, P(30), W / 2, H / 2, METIN2, "Gösterilecek günlük bulunamadı.");
}

static void ciz_gunluk(void)
{
    /* üst: geri listeye döner */
    int y = P(44), hh = P(80);
    DugmeDurum d = dugme_kutu(P(40), y, P(220), hh);
    if (d.basik) yuvarlak(P(40), y, P(220), hh, hh / 2, YUZEY2, 0);
    if (d.odakta) odak_halkasi(P(40), y, P(220), hh, hh / 2);
    simge(I_GERI, P(52), P(76), y + hh / 2, VURGU);
    yazi(Y_NORMAL, P(32), P(110), taban(y, hh, P(32)), VURGU, "Geri");
    if (d.sec) { ekran_ac(E_GUNLUK_LISTE); return; }
    yazi_orta(Y_KALIN, P(36), W / 2, taban(y, hh, P(36)), BEYAZ, gbaslik);
    int gor = gunluk_gorunur();
    /* sürükleyerek kaydırma */
    if (kaydir_dy) { gkaydir -= kaydir_dy / P(32); kaydir_dy %= P(32); }
    if (gkaydir > gsatir_n - gor) gkaydir = gsatir_n - gor;
    if (gkaydir < 0) gkaydir = 0;
    int x = P(80), ty = P(170);
    yuvarlak(P(48), ty - P(16), W - P(96), gor * P(32) + P(32), P(20), 0xFF0E0E10u, 0);
    if (!gsatir_n) yazi_orta(Y_NORMAL, P(28), W / 2, ty + P(80), METIN3, "Bu günlük boş.");
    for (int i = 0; i < gor && gkaydir + i < gsatir_n; i++)
        yazi(Y_MONO, P(22), x, ty + P(24) + i * P(32), 0xFFD1D1D6u, gsatir[gkaydir + i]);
    /* kaydırma çubuğu */
    if (gsatir_n > gor) {
        int th = gor * P(32), kh = th * gor / gsatir_n;
        if (kh < P(40)) kh = P(40);
        int ky = ty + (th - kh) * gkaydir / (gsatir_n - gor);
        yuvarlak(W - P(66), ky, P(8), kh, P(4), 0x80FFFFFFu, 0);
    }
    int bh = P(76), by = H - P(110), bw = P(260);
    char b[64];
    snprintf(b, sizeof b, "%d / %d", gsatir_n ? gkaydir + 1 : 0, gsatir_n);
    yazi(Y_NORMAL, P(24), P(64), taban(by, bh, P(24)), METIN3, b);
    if (dugme(W / 2 - bw - P(12), by, bw, bh, "Yukarı", D_NORMAL)) gkaydir -= gor - 2;
    if (dugme(W / 2 + P(12), by, bw, bh, "Aşağı", D_NORMAL)) gkaydir += gor - 2;
    if (gkaydir > gsatir_n - gor) gkaydir = gsatir_n - gor;
    if (gkaydir < 0) gkaydir = 0;
}

/* ───────────────────────────── Donanım testi ───────────────────────────── */
enum { T_DOKUN, T_RENK, T_PARLAK, T_TUS, T_TITRESIM, T_PIL, T_USB, T_SAYI };
static const char *test_ad[T_SAYI] = {"Dokunmatik", "Ekran renkleri", "Parlaklık", "Tuşlar", "Titreşim", "Pil ve şarj", "USB"};
static const char *test_ac[T_SAYI] = {
    "Ekranın her yerine dokunun; çoklu dokunuş da sayılır", "Tek renkli ekranlarda ölü ya da takılı nokta arayın",
    "Arka ışık kademeli olarak kısılıp açılır", "Ses +, Ses − ve Güç tuşlarına basın", "Tablet kısa kısa titrer",
    "Şarj aletini takıp çıkarın", "Tableti USB kablosuyla bilgisayara bağlayın"};
static int test_sonuc[T_SAYI];      /* 0 yapılmadı, 1 geçti, 2 kaldı, 3 atlandı */
static char test_not[T_SAYI][96];
static int test_kipi, test_sira_hepsi, test_asama;
static double test_bas;
/* dokunmatik ızgarası */
#define IZ_S 16
#define IZ_Y 10
static uint8_t izgara[IZ_Y][IZ_S];
static int en_cok_parmak;
/* tuş testi */
static int tus_basildi[3];
/* pil testi */
static int pil_takili_gor, pil_cikik_gor;

static void dokun_test_isaretle(void)
{
    if (ekran != E_TEST || test_kipi != T_DOKUN) return;
    int cw = W / IZ_S, ch = H / IZ_Y;
    for (int i = 0; i < parmak_n; i++) {
        int gx = parmaklar[i].x / cw, gy = parmaklar[i].y / ch;
        if (gx >= 0 && gx < IZ_S && gy >= 0 && gy < IZ_Y) izgara[gy][gx] = 1;
    }
    if (parmak_n > en_cok_parmak) en_cok_parmak = parmak_n;
}

static int test_var(int t) { return t != T_TITRESIM || titresim_var(); }

static void test_baslat(int t)
{
    test_kipi = t; test_asama = 0; test_bas = simdi();
    memset(izgara, 0, sizeof izgara); en_cok_parmak = 0;
    memset(tus_basildi, 0, sizeof tus_basildi);
    pil_takili_gor = pil_cikik_gor = 0;
    tus_kn = 0;
    if (t == T_TITRESIM) titret(400);
    ekran = E_TEST; odak = 0; yeniden_ciz = 1;
}

static void test_bitir(int sonuc)
{
    test_sonuc[test_kipi] = sonuc;
    if (test_kipi == T_PARLAK) isik_ayarla(isik_kayitli > 0 ? isik_kayitli : 60);
    if (test_sira_hepsi) {
        int t = test_kipi + 1;
        while (t < T_SAYI && !test_var(t)) t++;
        if (t < T_SAYI) { test_baslat(t); return; }
        test_sira_hepsi = 0;
        ekran = E_TEST_OZET; odak = 0;
    } else { ekran = E_TEST_LISTE; odak = 0; }
    yeniden_ciz = 1;
    /* sonuçları kaydet */
    FILE *f = fopen(RUN "/test-sonucu.txt", "w");
    if (f) {
        for (int i = 0; i < T_SAYI; i++)
            fprintf(f, "%s: %s%s%s\n", test_ad[i], (const char *[]){"yapılmadı", "geçti", "kaldı", "atlandı"}[test_sonuc[i]],
                    test_not[i][0] ? " — " : "", test_not[i]);
        fclose(f);
    }
}

static void testlere_basla(int hepsi)
{
    memset(test_sonuc, 0, sizeof test_sonuc);
    memset(test_not, 0, sizeof test_not);
    test_sira_hepsi = hepsi;
    test_baslat(T_DOKUN);
}

static const char *sonuc_ad(int s) { return (const char *[]){"", "Geçti", "Kaldı", "Atlandı"}[s]; }

static void ciz_test_liste(void)
{
    ust_cubuk("Donanım Testi", 1);
    int x = P(200), en = W - 2 * x, y = P(160);
    int bw = P(460), bh = P(90);
    if (dugme(W / 2 - bw / 2, y, bw, bh, "Tüm Testleri Sırayla Yap", D_BIRINCIL)) { testlere_basla(1); return; }
    y += bh + P(30);
    int sutun = 2, ara = P(24), kw = (en - ara) / sutun, kh = P(112);
    int k = 0;
    for (int t = 0; t < T_SAYI; t++) {
        if (!test_var(t)) continue;
        int c = k % sutun, s = k / sutun;
        uint32_t renk = test_sonuc[t] == 1 ? YESIL : test_sonuc[t] == 2 ? KIRMIZI : 0xFF48484Au;
        uint32_t sim = test_sonuc[t] == 1 ? I_TIK : test_sonuc[t] == 2 ? I_CARPI : I_TEST;
        if (satir(x + c * (kw + ara), y + s * (kh + ara), kw, kh, sim, renk, test_ad[t], test_ac[t],
                  sonuc_ad(test_sonuc[t]), 0)) {
            test_sira_hepsi = 0; test_baslat(t); return;
        }
        k++;
    }
    y += ((k + 1) / 2) * (kh + ara) + P(10);
    int en2 = P(1300);
    paragraf(Y_NORMAL, P(25), (W - en2) / 2, y, en2, METIN3,
             "Hoparlör, mikrofon, sensörler, Wi-Fi, Bluetooth ve kamera Android donanım katmanıyla çalışır; onları "
             "AngoraOS açıkken Donanım Testi uygulamasıyla deneyin.", 1, 1.4);
}

static void soru_dugmeleri(const char *soru, const char *evet, const char *hayir, int evet_sonuc, int hayir_sonuc, int y)
{
    int en = P(1100);
    y += paragraf(Y_KALIN, P(36), (W - en) / 2, y, en, BEYAZ, soru, 1, 1.35) + P(40);
    int bw = P(420), bh = P(92), ara = P(36), bx = W / 2 - bw - ara / 2;
    if (dugme(bx, y, bw, bh, hayir, D_NORMAL)) { test_bitir(hayir_sonuc); return; }
    if (dugme(bx + bw + ara, y, bw, bh, evet, D_BIRINCIL)) { test_bitir(evet_sonuc); return; }
}

static void test_ust_yazi(const char *s)
{
    yazi_orta(Y_KALIN, P(30), W / 2, P(70), BEYAZ, s);
}

static int test_tus_al(void)
{
    if (!tus_kn) return 0;
    int k = tus_kuyrugu[0];
    memmove(tus_kuyrugu, tus_kuyrugu + 1, sizeof tus_kuyrugu[0] * (--tus_kn));
    return k;
}

static void ciz_test(void)
{
    double t = simdi() - test_bas;
    switch (test_kipi) {
    case T_DOKUN: {
        int cw = W / IZ_S, ch = H / IZ_Y, dolu = 0;
        for (int i = 0; i < parmak_n; i++) {
            int gx = parmaklar[i].x / cw, gy = parmaklar[i].y / ch;
            if (gx >= 0 && gx < IZ_S && gy >= 0 && gy < IZ_Y) izgara[gy][gx] = 1;
        }
        if (parmak_n > en_cok_parmak) en_cok_parmak = parmak_n;
        for (int j = 0; j < IZ_Y; j++)
            for (int i = 0; i < IZ_S; i++) {
                if (izgara[j][i]) dolu++;
                dolgu(i * cw + 1, j * ch + 1, cw - 2, ch - 2, izgara[j][i] ? 0xFF1F6F3Fu : 0xFF1C1C1Eu);
            }
        for (int i = 0; i < parmak_n; i++) {
            halka(parmaklar[i].x, parmaklar[i].y, P(70), P(5), 0xFFFFFFFFu);
            char b[8];
            snprintf(b, sizeof b, "%d", i + 1);
            yazi_orta(Y_KALIN, P(34), parmaklar[i].x, parmaklar[i].y + P(12), 0xFFFFFFFFu, b);
        }
        char b[200];
        snprintf(b, sizeof b, "Yeşile dönmeyen kare kalmayana dek dokunun · %d / %d · en çok %d parmak", dolu, IZ_S * IZ_Y, en_cok_parmak);
        if (parmak_n == 0) {
            int g = yazi_gen(Y_KALIN, P(28), b) + P(60);
            yuvarlak(W / 2 - g / 2, H / 2 - P(80), g, P(76), P(38), 0xD0000000u, 0);
            yazi_orta(Y_KALIN, P(28), W / 2, H / 2 - P(30), BEYAZ, b);
            const char *ip = "Bir yer tepki vermiyorsa: Güç tuşuna basın (kaldı olarak işaretlenir)";
            int g2 = yazi_gen(Y_NORMAL, P(24), ip) + P(60);
            yuvarlak(W / 2 - g2 / 2, H / 2 + P(10), g2, P(64), P(32), 0xD0000000u, 0);
            yazi_orta(Y_NORMAL, P(24), W / 2, H / 2 + P(52), METIN2, ip);
        }
        int k;
        while ((k = test_tus_al()))
            if (k == KEY_POWER || k == KEY_ENTER) {
                snprintf(test_not[T_DOKUN], sizeof test_not[0], "%d / %d kare, en çok %d parmak", dolu, IZ_S * IZ_Y, en_cok_parmak);
                test_bitir(2); return;
            }
        if (dolu == IZ_S * IZ_Y && parmak_n == 0) {
            snprintf(test_not[T_DOKUN], sizeof test_not[0], "en çok %d parmak aynı anda", en_cok_parmak);
            test_bitir(1);
        }
        olay.tur = O_YOK;
        break;
    }
    case T_RENK: {
        static const uint32_t renk[] = {0xFFFF0000u, 0xFF00FF00u, 0xFF0000FFu, 0xFFFFFFFFu, 0xFF000000u, 0xFF808080u};
        static const char *ad[] = {"Kırmızı", "Yeşil", "Mavi", "Beyaz", "Siyah", "Gri"};
        if (test_asama < DIZI(renk)) {
            dolgu(0, 0, W, H, renk[test_asama]);
            if (t < 2.5) {
                char b[160];
                snprintf(b, sizeof b, "%s · %d / %d · sonraki için dokunun ya da Güç'e basın", ad[test_asama], test_asama + 1, DIZI(renk));
                int g = yazi_gen(Y_KALIN, P(26), b) + P(60);
                yuvarlak(W / 2 - g / 2, H - P(140), g, P(70), P(35), 0xC0000000u, 0);
                yazi_orta(Y_KALIN, P(26), W / 2, H - P(94), 0xFFFFFFFFu, b);
            }
            int k, ilerle = 0;
            while ((k = test_tus_al())) if (k == KEY_POWER || k == KEY_ENTER || k == KEY_VOLUMEDOWN) ilerle = 1;
            if (olay.tur == O_TIK) { ilerle = 1; olay.tur = O_YOK; }
            if (ilerle) { test_asama++; test_bas = simdi(); yeniden_ciz = 1; }
        } else {
            soru_dugmeleri("Ekranda hep aynı renkte kalan nokta, çizgi ya da renk bozukluğu gördünüz mü?",
                           "Hayır, sorun yok", "Evet, gördüm", 1, 2, H / 2 - P(160));
        }
        break;
    }
    case T_PARLAK: {
        if (isik_kayitli < 0) {
            char yol[200];
            snprintf(yol, sizeof yol, "%s/brightness", A_ISIK);
            long v = sayi_oku(A_ISIK, "brightness", -1);
            isik_kayitli = v > 0 ? (int)(v * 100 / isik_en) : 60;
            (void)yol;
        }
        /* 0,5 sn'de bir kademe: %10 → %100 → %10 */
        double faz = fmod(t, 6.0) / 6.0;
        int yuzde = 10 + (int)(90 * (faz < 0.5 ? faz * 2 : 2 - faz * 2));
        isik_ayarla(yuzde);
        for (int i = 0; i < 16; i++) {
            int g = i * 255 / 15;
            dolgu(i * W / 16, 0, W / 16 + 1, H / 2, 0xFF000000u | g << 16 | g << 8 | g);
        }
        char b[64];
        snprintf(b, sizeof b, "Parlaklık %%%d", yuzde);
        yazi_orta(Y_KALIN, P(40), W / 2, H / 2 + P(90), BEYAZ, b);
        if (t > 3) soru_dugmeleri("Ekran parlaklığı kademeli olarak azalıp arttı mı?", "Evet", "Hayır", 1, 2, H / 2 + P(150));
        break;
    }
    case T_TUS: {
        int k;
        while ((k = test_tus_al())) {
            if (k == KEY_VOLUMEUP) tus_basildi[0] = 1;
            if (k == KEY_VOLUMEDOWN) tus_basildi[1] = 1;
            if (k == KEY_POWER) tus_basildi[2] = 1;
            titret(30);
        }
        test_ust_yazi("Tabletin kenarındaki tuşlara sırayla basın");
        const char *ad[] = {"Ses +", "Ses −", "Güç"};
        int kw = P(360), kh = P(300), ara = P(60), x = W / 2 - (3 * kw + 2 * ara) / 2, y = H / 2 - kh / 2 - P(40);
        for (int i = 0; i < 3; i++) {
            yuvarlak(x, y, kw, kh, P(40), tus_basildi[i] ? 0xFF1F6F3Fu : YUZEY, 0);
            yuvarlak(x, y, kw, kh, P(40), tus_basildi[i] ? YESIL : YUZEY3, P(4));
            yazi_orta(Y_KALIN, P(52), x + kw / 2, y + kh / 2, BEYAZ, ad[i]);
            yazi_orta(Y_NORMAL, P(28), x + kw / 2, y + kh / 2 + P(60), tus_basildi[i] ? YESIL : METIN3,
                      tus_basildi[i] ? "Çalışıyor" : "Bekleniyor");
            x += kw + ara;
        }
        int bw = P(420), bh = P(88);
        if (dugme(W / 2 - bw / 2, H - P(180), bw, bh, "Bir tuş tepki vermiyor", D_NORMAL)) {
            snprintf(test_not[T_TUS], sizeof test_not[0], "%s%s%s tepki vermedi", tus_basildi[0] ? "" : "Ses + ",
                     tus_basildi[1] ? "" : "Ses − ", tus_basildi[2] ? "" : "Güç");
            test_bitir(2); return;
        }
        if (tus_basildi[0] && tus_basildi[1] && tus_basildi[2]) {
            if (test_asama == 0) { test_asama = 1; test_bas = simdi(); }
            else if (t > 0.8) test_bitir(1);
        }
        break;
    }
    case T_TITRESIM: {
        test_ust_yazi("Titreşim");
        daire(W / 2, H / 2 - P(170), P(90), 0x3364D2FFu);
        simge(0xF0566, P(100), W / 2, H / 2 - P(170), 0xFF64D2FFu);   /* vibrate */
        int k;
        while ((k = test_tus_al())) (void)k;
        soru_dugmeleri("Tablet titredi mi?", "Evet", "Hayır", 1, 2, H / 2 - P(20));
        int bw = P(300), bh = P(80);
        if (dugme(W / 2 - bw / 2, H - P(150), bw, bh, "Yeniden Titret", D_SADE)) titret(400);
        break;
    }
    case T_PIL: {
        if (simdi() - pil_zaman > 0.5) pil_oku();
        if (pil.takili) pil_takili_gor = 1; else pil_cikik_gor = 1;
        test_ust_yazi("Pil ve şarj");
        char b[200];
        int y = H / 2 - P(240);
        daire(W / 2, y, P(90), pil.takili ? 0x3330D158u : 0x338E8E93u);
        simge(pil.takili ? I_PIL_SARJ : I_PIL, P(110), W / 2, y, pil.takili ? YESIL : METIN2);
        y += P(160);
        if (!pil.var) yazi_orta(Y_KALIN, P(36), W / 2, y, KIRMIZI, "Pil okunamıyor");
        else {
            snprintf(b, sizeof b, "%%%d · %s", pil.yuzde, pil.takili ? "Şarj aleti takılı" : "Şarj aleti takılı değil");
            yazi_orta(Y_KALIN, P(40), W / 2, y, BEYAZ, b);
        }
        y += P(70);
        yazi_orta(Y_NORMAL, P(30), W / 2, y, METIN2,
                  !pil_takili_gor ? "Şarj aletini takın." : !pil_cikik_gor ? "Şimdi şarj aletini çıkarın." : "Tamam.");
        int saglam = pil.var && (pil.volt == 0 || (pil.volt > 3.0 && pil.volt < 4.6)) &&
                     (pil.sicaklik < -100 || (pil.sicaklik > -5 && pil.sicaklik < 55));
        if (pil.var && pil_takili_gor && pil_cikik_gor) {
            snprintf(test_not[T_PIL], sizeof test_not[0], "%%%d, %.2f V, %.1f °C", pil.yuzde, pil.volt, pil.sicaklik);
            for (char *q = test_not[T_PIL]; *q; q++) if (*q == '.') *q = ',';
            test_bitir(saglam ? 1 : 2);
            return;
        }
        int bw = P(300), bh = P(84), ara = P(30);
        if (dugme(W / 2 - bw - ara / 2, H - P(180), bw, bh, "Atla", D_NORMAL)) { test_bitir(3); return; }
        if (dugme(W / 2 + ara / 2, H - P(180), bw, bh, "Şarj olmuyor", D_NORMAL)) { test_bitir(2); return; }
        while (test_tus_al()) {}
        break;
    }
    case T_USB: {
        int bagli = usb_bagli();
        test_ust_yazi("USB");
        int y = H / 2 - P(200);
        daire(W / 2, y, P(90), bagli ? 0x3330D158u : 0x338E8E93u);
        simge(I_USB, P(110), W / 2, y, bagli ? YESIL : METIN2);
        y += P(170);
        yazi_orta(Y_KALIN, P(40), W / 2, y, BEYAZ, bagli ? "Bilgisayar tableti tanıdı" : "Tableti USB kablosuyla bilgisayara bağlayın");
        if (bagli) {
            if (test_asama == 0) { test_asama = 1; test_bas = simdi(); }
            else if (t > 1.2) { test_bitir(1); return; }
        }
        int bw = P(300), bh = P(84), ara = P(30);
        if (dugme(W / 2 - bw - ara / 2, H - P(180), bw, bh, "Atla", D_NORMAL)) { test_bitir(3); return; }
        if (dugme(W / 2 + ara / 2, H - P(180), bw, bh, "Tanımıyor", D_NORMAL)) { test_bitir(2); return; }
        while (test_tus_al()) {}
        break;
    }
    }
}

static void ciz_test_ozet(void)
{
    ust_cubuk("Test Sonuçları", 1);
    int gecti = 0, kaldi = 0;
    for (int t = 0; t < T_SAYI; t++) { if (test_sonuc[t] == 1) gecti++; if (test_sonuc[t] == 2) kaldi++; }
    int y = P(170);
    char b[160];
    snprintf(b, sizeof b, kaldi ? "%d test geçti, %d test kaldı" : "%d testin hepsi geçti", gecti, kaldi);
    yazi_orta(Y_KALIN, P(44), W / 2, y + P(40), kaldi ? TURUNCU : YESIL, b);
    y += P(90);
    int x = P(360), en = W - 2 * x;
    for (int t = 0; t < T_SAYI; t++) {
        if (!test_var(t)) continue;
        uint32_t renk = test_sonuc[t] == 1 ? YESIL : test_sonuc[t] == 2 ? KIRMIZI : METIN3;
        uint32_t sim = test_sonuc[t] == 1 ? I_TIK : test_sonuc[t] == 2 ? I_CARPI : 0xF0374;
        yuvarlak(x, y, en, P(86), P(20), YUZEY, 0);
        simge(sim, P(40), x + P(50), y + P(43), renk);
        yazi(Y_KALIN, P(30), x + P(96), taban(y, P(86), P(30)), BEYAZ, test_ad[t]);
        char s[160];
        snprintf(s, sizeof s, "%s%s%s", test_not[t], test_not[t][0] ? " · " : "", test_sonuc[t] ? sonuc_ad(test_sonuc[t]) : "Yapılmadı");
        yazi_sag(Y_NORMAL, P(26), x + en - P(30), taban(y, P(86), P(26)), renk, s);
        y += P(100);
    }
    int bw = P(380), bh = P(88);
    if (dugme(W / 2 - bw / 2, H - P(130), bw, bh, "Bitti", D_BIRINCIL)) ekran_ac(E_TEST_LISTE);
}

/* ───────────────────────────── Tuş işleme ───────────────────────────── */
static void tus_isle(int kod)
{
    yeniden_ciz = 1;
    if (ekran == E_TEST) {
        if (tus_kn < DIZI(tus_kuyrugu)) tus_kuyrugu[tus_kn++] = kod;
        /* testin kendi soruları için de gezinme */
        if (test_kipi == T_TUS || test_kipi == T_DOKUN) return;
        if (test_kipi == T_RENK && test_asama < 6) return;
    }
    if (ekran == E_KAPAT || (ekran == E_ISLEM && islem.calisiyor)) return;
    if (!klavye_kipi && kod != KEY_ESC) {
        klavye_kipi = 1;   /* ilk basış yalnız odağı gösterir; Güç'e yanlışlıkla basmak bir şey seçmez */
        return;
    }
    klavye_kipi = 1;
    switch (kod) {
    case KEY_VOLUMEUP: case KEY_UP: odak = odak > 0 ? odak - 1 : (odak_sayisi ? odak_sayisi - 1 : 0); break;
    case KEY_VOLUMEDOWN: case KEY_DOWN: odak = odak_sayisi ? (odak + 1) % odak_sayisi : 0; break;
    case KEY_POWER: case KEY_ENTER: olay.tur = O_SEC; break;
    case KEY_ESC: if (ekran != E_ANA) ekran_ac(E_ANA); break;
    }
}

static int isik_seviye = -1;
static void ekran_uyandir(void)
{
    ekran_uyku = 0;
    if (fbfd >= 0) ioctl(fbfd, FBIOBLANK, FB_BLANK_UNBLANK);
    isik_ayarla(isik_seviye > 0 ? isik_seviye : 60);
    yeniden_ciz = 1;
}

/* ───────────────────────────── Kare çizimi ───────────────────────────── */
static void kare_ciz(void)
{
    kirp_sifirla();
    for (int g = 0; g < 3; g++) {
        int once = ekran;
        dugme_sira = 0;
        dolgu(0, 0, W, H, SIYAH);
        switch (ekran) {
        case E_ANA: ciz_ana(); break;
        case E_ONAY:
            if (!onay.argv[0]) {   /* Fastboot gibi betiksiz onaylar */
                int en = P(1100), x = (W - en) / 2, y = H / 2 - P(240);
                daire(W / 2, y, P(60), 0x330A84FFu);
                simge(I_CIP, P(70), W / 2, y, VURGU);
                yazi_orta(Y_KALIN, P(46), W / 2, y + P(130), BEYAZ, onay.baslik);
                y += P(170);
                y += paragraf(Y_NORMAL, P(29), x, y, en, METIN2, onay.metin, 1, 1.45) + P(50);
                int bw = P(380), bh = P(92), ara = P(36), bx = W / 2 - bw - ara / 2;
                if (dugme(bx, y, bw, bh, "Vazgeç", D_NORMAL)) ekran_ac(E_ANA);
                else if (dugme(bx + bw + ara, y, bw, bh, onay.evet, D_BIRINCIL)) { yeniden_neden = 2; ekran_ac(E_KAPAT); }
            } else ciz_onay();
            break;
        case E_ISLEM: ciz_islem(); dogrulama_sonrasi(); break;
        case E_GUNLUK_LISTE: ciz_gunluk_liste(); break;
        case E_GUNLUK: ciz_gunluk(); break;
        case E_PIL: ciz_pil(); break;
        case E_BAGLANTI: ciz_baglanti(); break;
        case E_GUNCELLEME: ciz_guncelleme(); break;
        case E_YEDEK: ciz_yedek(); break;
        case E_ONAR: ciz_onar(); break;
        case E_FABRIKA: ciz_fabrika(); break;
        case E_TEST_LISTE: ciz_test_liste(); break;
        case E_TEST: ciz_test(); break;
        case E_TEST_OZET: ciz_test_ozet(); break;
        case E_KAPAT: ciz_kapat(); break;
        }
        odak_sayisi = dugme_sira;
        if (odak >= odak_sayisi && odak_sayisi) odak = odak_sayisi - 1;
        olay.tur = O_YOK;
        if (ekran == once) break;
    }
}

/* ───────────────────────────── Uzaktan komut (deneme) ───────────────────────────── */
static void komut_isle(const char *s)
{
    int x, y;
    char ad[64];
    if (!strncmp(s, "tus ", 4)) {
        if (strstr(s, "yukari")) tus_isle(KEY_VOLUMEUP);
        else if (strstr(s, "asagi")) tus_isle(KEY_VOLUMEDOWN);
        else if (strstr(s, "sec")) tus_isle(KEY_POWER);
    } else if (sscanf(s, "dokun %d %d", &x, &y) == 2) {
        olay.tur = O_TIK; olay.x = x; olay.y = y; klavye_kipi = 0;
    } else if (sscanf(s, "ekran %63s", ad) == 1) {
        const char *adlar[] = {"ana", "onay", "islem", "gunluk-liste", "gunluk", "pil", "baglanti", "guncelleme", "yedek",
                               "onar", "fabrika", "test-liste", "test", "test-ozet", "kapat"};
        for (int i = 0; i < DIZI(adlar); i++)
            if (!strcmp(ad, adlar[i])) {
                if (i == E_GUNCELLEME) liste_al(&guncelleme_liste, "guncelleme-liste", NULL);
                if (i == E_YEDEK) liste_al(&yedek_liste, "yedek-liste", NULL);
                if (i == E_GUNLUK_LISTE) liste_al(&gunluk_liste, "gunluk-liste", NULL);
                if (i == E_KAPAT) return;   /* uzaktan yeniden başlatılmaz */
                ekran_ac(i);
            }
    } else if (sscanf(s, "test %d", &x) == 1 && x >= 0 && x < T_SAYI) {
        test_sira_hepsi = 0; test_baslat(x);
    }
    yeniden_ciz = 1;
}

/* ───────────────────────────── PNG yazma ───────────────────────────── */
static int png_kaydet(const char *yol, const uint32_t *p, int w, int h)
{
    png_image im;
    memset(&im, 0, sizeof im);
    im.version = PNG_IMAGE_VERSION;
    im.width = w; im.height = h; im.format = PNG_FORMAT_BGRA;
    uint32_t *k = malloc(sizeof(uint32_t) * w * h);
    for (int i = 0; i < w * h; i++) k[i] = p[i] | 0xFF000000u;
    int r = png_image_write_to_file(&im, yol, 0, k, 0, NULL);
    free(k);
    return r ? 0 : -1;
}

/* ───────────────────────────── HTTP sunucusu (--sunucu) ───────────────────────────── */
#include "sayfa.h"   /* SAYFA_HTML: tarayıcı sayfası */

static void yaz_hepsi(int c, const void *b, size_t n)
{
    const char *p = b;
    while (n) {
        ssize_t r = write(c, p, n);
        if (r <= 0) { if (r < 0 && errno == EINTR) continue; return; }
        p += r; n -= r;
    }
}

static void yanit(int c, int kod, const char *tur, const char *govde, long boy, const char *ek)
{
    char h[1024];
    const char *ad = kod == 200 ? "OK" : kod == 404 ? "Not Found" : kod == 400 ? "Bad Request" : kod == 507 ? "Insufficient Storage" : "Error";
    int n = snprintf(h, sizeof h, "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nCache-Control: no-store\r\nConnection: close\r\n%s",
                     kod, ad, tur, ek ? ek : "");
    if (boy >= 0) n += snprintf(h + n, sizeof h - n, "Content-Length: %ld\r\n", boy);
    n += snprintf(h + n, sizeof h - n, "\r\n");
    yaz_hepsi(c, h, n);
    if (govde && boy > 0) yaz_hepsi(c, govde, boy);
}

static void yanit_metin(int c, int kod, const char *metin)
{
    yanit(c, kod, "application/json; charset=utf-8", metin, strlen(metin), NULL);
}

static int url_coz(const char *s, char *b, int n)
{
    int k = 0;
    while (*s && *s != '&' && *s != ' ' && k < n - 1) {
        if (*s == '%' && s[1] && s[2]) { char h[3] = {s[1], s[2], 0}; b[k++] = (char)strtol(h, NULL, 16); s += 3; }
        else if (*s == '+') { b[k++] = ' '; s++; }
        else b[k++] = *s++;
    }
    b[k] = 0;
    return k;
}

/* Dosya adı yalnız harf/rakam/._- ; Türkçe harfleri ASCII'ye çevirmez, ama reddeder */
static int ad_gecerli(const char *s)
{
    if (!*s || s[0] == '.' || strlen(s) > 120) return 0;
    for (; *s; s++)
        if (!((*s >= 'a' && *s <= 'z') || (*s >= 'A' && *s <= 'Z') || (*s >= '0' && *s <= '9') || *s == '.' || *s == '-' || *s == '_'))
            return 0;
    return 1;
}

static int bitiyor_mu(const char *s, const char *son)
{
    size_t a = strlen(s), b = strlen(son);
    return a >= b && !strcmp(s + a - b, son);
}

static void akis_gonder(int c, const char *tur, const char *dosya_adi, char *const argv[])
{
    int bo[2];
    if (pipe(bo)) { yanit_metin(c, 500, "{\"hata\":\"boru\"}"); return; }
    int pid = fork();
    if (pid == 0) {
        dup2(bo[1], 1); close(bo[0]); close(bo[1]);
        int g = open(RUN "/sunucu.log", O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (g >= 0) dup2(g, 2);
        execv(argv[0], argv);
        _exit(127);
    }
    close(bo[1]);
    char ek[300] = "";
    if (dosya_adi) snprintf(ek, sizeof ek, "Content-Disposition: attachment; filename=\"%s\"\r\n", dosya_adi);
    yanit(c, 200, tur, NULL, -1, ek);
    char b[65536];
    ssize_t r;
    while ((r = read(bo[0], b, sizeof b)) > 0) yaz_hepsi(c, b, r);
    close(bo[0]);
    waitpid(pid, NULL, 0);
}

static void ekran_png_gonder(int c)
{
    /* Ekrandaki görüntüyü (görünen sayfa) kullanıcının gördüğü yönde PNG olarak gönderir */
    if (fb_ac(0) < 0) { yanit_metin(c, 500, "{\"hata\":\"ekran\"}"); return; }
    struct fb_var_screeninfo v;
    ioctl(fbfd, FBIOGET_VSCREENINFO, &v);
    W = (A_DONME == 90 || A_DONME == 270) ? SH : SW;
    H = (A_DONME == 90 || A_DONME == 270) ? SW : SH;
    uint32_t *p = malloc(sizeof(uint32_t) * W * H);
    uint8_t *t = fbmem + (size_t)v.yoffset * fi.line_length;
    for (int vy = 0; vy < H; vy++)
        for (int vx = 0; vx < W; vx++) {
            int px, py;
            mant_fiz(vx, vy, &px, &py);
            uint32_t d = 0;
            uint8_t *s = t + (size_t)py * fi.line_length + px * (v.bits_per_pixel / 8);
            if (v.bits_per_pixel == 32) d = *(uint32_t *)s;
            else if (v.bits_per_pixel == 16) d = *(uint16_t *)s;
            uint32_t r = (d >> v.red.offset) & ((1u << v.red.length) - 1), g = (d >> v.green.offset) & ((1u << v.green.length) - 1),
                     b = (d >> v.blue.offset) & ((1u << v.blue.length) - 1);
            r <<= 8 - v.red.length; g <<= 8 - v.green.length; b <<= 8 - v.blue.length;
            p[vy * W + vx] = r << 16 | g << 8 | b;
        }
    char yol[] = "/tmp/ekran-XXXXXX";
    int fd = mkstemp(yol);
    if (fd >= 0) close(fd);
    png_kaydet(yol, p, W, H);
    free(p);
    fd = open(yol, O_RDONLY);
    struct stat st;
    if (fd >= 0 && !fstat(fd, &st)) {
        yanit(c, 200, "image/png", NULL, st.st_size, NULL);
        char b[65536];
        ssize_t r;
        while ((r = read(fd, b, sizeof b)) > 0) yaz_hepsi(c, b, r);
        close(fd);
    }
    unlink(yol);
}

static void istek(int c)
{
    char h[8192];
    int n = 0, son = -1;
    while (n < (int)sizeof h - 1) {
        ssize_t r = read(c, h + n, sizeof h - 1 - n);
        if (r <= 0) return;
        n += r;
        h[n] = 0;
        char *e = strstr(h, "\r\n\r\n");
        if (e) { son = (int)(e - h) + 4; break; }
    }
    if (son < 0) return;
    char yontem[8], yol[2048];
    if (sscanf(h, "%7s %2047s", yontem, yol) != 2) return;
    long boy = -1;
    for (char *s = h; s && s < h + son; s = strstr(s, "\r\n")) {
        if (*s == '\r') s += 2;
        if (!strncasecmp(s, "Content-Length:", 15)) boy = atol(s + 15);
    }
    char veri[128];
    snprintf(veri, sizeof veri, "%s/angora", A_VERI);

    if (!strcmp(yontem, "GET") && (!strcmp(yol, "/") || !strncmp(yol, "/?", 2))) {
        yanit(c, 200, "text/html; charset=utf-8", SAYFA_HTML, sizeof SAYFA_HTML - 1, NULL);
    } else if (!strcmp(yontem, "GET") && !strcmp(yol, "/durum.json")) {
        char *argv[] = {ISLEM, "durum-json", NULL};
        akis_gonder(c, "application/json; charset=utf-8", NULL, argv);
    } else if (!strcmp(yontem, "GET") && !strcmp(yol, "/ekran.png")) {
        ekran_png_gonder(c);
    } else if (!strcmp(yontem, "GET") && !strncmp(yol, "/yedek-al", 9)) {
        time_t t = time(NULL);
        struct tm tm;
        localtime_r(&t, &tm);
        char ad[96];
        snprintf(ad, sizeof ad, "angora-yedek-%s-%04d%02d%02d-%02d%02d.tar.gz", A_AYGIT, tm.tm_year + 1900, tm.tm_mon + 1,
                 tm.tm_mday, tm.tm_hour, tm.tm_min);
        char *argv[] = {ISLEM, "yedek-akis", NULL};
        akis_gonder(c, "application/gzip", ad, argv);
    } else if (!strcmp(yontem, "GET") && !strncmp(yol, "/gunluk/", 8)) {
        char kimlik[64];
        url_coz(yol + 8, kimlik, sizeof kimlik);
        if (!ad_gecerli(kimlik)) { yanit_metin(c, 400, "{\"hata\":\"ad\"}"); return; }
        char ad[128];
        snprintf(ad, sizeof ad, "%s.txt", kimlik);
        char *argv[] = {ISLEM, "gunluk-yaz", kimlik, "-", NULL};
        akis_gonder(c, "text/plain; charset=utf-8", ad, argv);
    } else if (!strcmp(yontem, "GET") && !strncmp(yol, "/indir/", 7)) {
        char ad[160];
        url_coz(yol + 7, ad, sizeof ad);
        if (!ad_gecerli(ad) || !bitiyor_mu(ad, ".tar.gz")) { yanit_metin(c, 400, "{\"hata\":\"ad\"}"); return; }
        char dosya[400];
        snprintf(dosya, sizeof dosya, "%s/yedekler/%s", veri, ad);
        int fd = open(dosya, O_RDONLY | O_CLOEXEC);
        struct stat st;
        if (fd < 0 || fstat(fd, &st)) { yanit_metin(c, 404, "{\"hata\":\"yok\"}"); if (fd >= 0) close(fd); return; }
        char ek[300];
        snprintf(ek, sizeof ek, "Content-Disposition: attachment; filename=\"%s\"\r\n", ad);
        yanit(c, 200, "application/gzip", NULL, st.st_size, ek);
        char b[65536];
        ssize_t r;
        while ((r = read(fd, b, sizeof b)) > 0) yaz_hepsi(c, b, r);
        close(fd);
    } else if (!strcmp(yontem, "PUT") && !strncmp(yol, "/yukle?", 7)) {
        char tur[32] = "", ad[160] = "";
        char *q = strstr(yol, "tur="), *a = strstr(yol, "ad=");
        if (q) url_coz(q + 4, tur, sizeof tur);
        if (a) url_coz(a + 3, ad, sizeof ad);
        const char *dizin = !strcmp(tur, "guncelleme") ? "guncelleme" : !strcmp(tur, "yedek") ? "yedekler" : NULL;
        const char *uzanti = dizin && !strcmp(tur, "guncelleme") ? ".angora" : ".tar.gz";
        if (!dizin || !ad_gecerli(ad) || !bitiyor_mu(ad, uzanti) || boy <= 0) {
            yanit_metin(c, 400, "{\"hata\":\"Bu dosya türü kabul edilmiyor. Güncelleme .angora, yedek .tar.gz olmalı; dosya adında yalnız harf, rakam, nokta, tire olsun.\"}");
            return;
        }
        char d[300], dosya[500], parca[520];
        snprintf(d, sizeof d, "%s/%s", veri, dizin);
        mkdir(veri, 0755);
        mkdir(d, 0755);
        struct statvfs sv;
        if (statvfs(d, &sv) == 0 && (double)sv.f_bavail * sv.f_frsize < boy + 64.0 * 1024 * 1024) {
            yanit_metin(c, 507, "{\"hata\":\"Tablette yeterli boş yer yok.\"}");
            return;
        }
        snprintf(dosya, sizeof dosya, "%s/%s", d, ad);
        snprintf(parca, sizeof parca, "%s.parca", dosya);
        int fd = open(parca, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (fd < 0) { yanit_metin(c, 500, "{\"hata\":\"Dosya yazılamadı (dahili bellek açık değil).\"}"); return; }
        long kalan = boy;
        int ilk = n - son;
        if (ilk > 0) { if (ilk > kalan) ilk = (int)kalan; yaz_hepsi(fd, h + son, ilk); kalan -= ilk; }
        static char b[1 << 20];
        while (kalan > 0) {
            ssize_t r = read(c, b, kalan < (long)sizeof b ? kalan : (long)sizeof b);
            if (r <= 0) break;
            yaz_hepsi(fd, b, r);
            kalan -= r;
        }
        fsync(fd);
        close(fd);
        if (kalan) { unlink(parca); yanit_metin(c, 400, "{\"hata\":\"Aktarım yarıda kesildi.\"}"); return; }
        rename(parca, dosya);
        sync();
        yanit_metin(c, 200, "{\"tamam\":true}");
    } else {
        yanit_metin(c, 404, "{\"hata\":\"yok\"}");
    }
}

static int sunucu(void)
{
    signal(SIGCHLD, SIG_IGN);
    signal(SIGPIPE, SIG_IGN);
    int s = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    int bir = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &bir, sizeof bir);
    struct sockaddr_in a = {0};
    a.sin_family = AF_INET;
    a.sin_port = htons(getenv("KURTARMA_PORT") ? atoi(getenv("KURTARMA_PORT")) : 80);
    a.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(s, (struct sockaddr *)&a, sizeof a) || listen(s, 8)) { gunluk("sunucu: %s", strerror(errno)); return 1; }
    if (chdir("/")) {}
    for (;;) {
        int c = accept4(s, NULL, NULL, SOCK_CLOEXEC);
        if (c < 0) continue;
        if (fork() == 0) {
            close(s);
            signal(SIGCHLD, SIG_DFL);
            istek(c);
            shutdown(c, SHUT_WR);
            char b[256];
            struct pollfd pf = {c, POLLIN, 0};
            while (poll(&pf, 1, 500) > 0 && read(c, b, sizeof b) > 0) {}
            close(c);
            _exit(0);
        }
        close(c);
    }
}

/* ───────────────────────────── Ana ───────────────────────────── */
static void boyut_kur(int w, int h)
{
    W = w; H = h;
    O = (W < H ? W : H) / 1200.0;
    free(tuval);
    tuval = calloc((size_t)W * H, sizeof(uint32_t));
    kirp_sifirla();
}

int main(int argc, char **argv)
{
    ayar_oku("/etc/kurtarma.conf");
    if (getenv("KURTARMA_AYAR")) ayar_oku(getenv("KURTARMA_AYAR"));

    if (argc > 1 && !strcmp(argv[1], "--sunucu")) return sunucu();
    if (argc > 2 && !strcmp(argv[1], "--yeniden")) {
        const char *n = argv[2];
        return yeniden_baslat(!strcmp(n, "kapat") ? 1 : !strcmp(n, "bootloader") ? 2 : !strcmp(n, "recovery") ? 3 : 0);
    }

    yazi_yukle();
    if (argc > 2 && !strcmp(argv[1], "--goruntu")) {
        /* Ekransız deneme: komutları uygula, son kareyi PNG'ye yaz */
        int w = 1920, h = 1200, i = 3;
        if (argc > 4 && !strcmp(argv[3], "--boyut")) { sscanf(argv[4], "%dx%d", &w, &h); i = 5; }
        boyut_kur(w, h);
        kaynak_yukle();
        pil_oku();
        kare_ciz();
        for (; i < argc; i++) {
            komut_isle(argv[i]);
            kare_ciz();
            if (ekran == E_ISLEM) {   /* işlem bitene dek bekle */
                while (islem.calisiyor) { usleep(50000); islem_oku(); }
                kare_ciz();
            }
        }
        kare_ciz();
        return png_kaydet(argv[2], tuval, W, H) ? 1 : 0;
    }

    signal(SIGPIPE, SIG_IGN);
    mkdir(RUN, 0755);
    if (fb_ac(1) < 0) return 1;
    int w = SW, h = SH;
    if (A_DONME == 90 || A_DONME == 270) { w = SH; h = SW; }
    boyut_kur(w, h);
    {
        long m = sayi_oku(A_ISIK, "max_brightness", 255);
        isik_en = m > 0 ? (int)m : 255;
        long b = sayi_oku(A_ISIK, "brightness", -1);
        isik_seviye = b > 0 ? (int)(b * 100 / isik_en) : 60;
        if (isik_seviye < 30) isik_seviye = 60;
        isik_ayarla(isik_seviye);
    }
    kaynak_yukle();
    giris_ac();
    pil_oku();
    /* Sistemden "test kipinde aç" istendiyse */
    {
        char k[64];
        if (dosya_oku(RUN "/acilis-kipi", k, sizeof k) > 0) {
            if (!strcmp(k, "test")) ekran = E_TEST_LISTE;
            /* Sistemden "Şimdi Yükle" (guncelleme/kur.istek) ya da yeni sürüm art arda açılamadı (baslat.sh) */
            else if (!strcmp(k, "guncelle")) {
                char *a[] = {(char *)ISLEM, (char *)"otomatik-guncelle", NULL};
                islem_baslat("AngoraOS güncelleniyor", E_ANA, a);
                oto = 1;
            } else if (!strcmp(k, "geri")) {
                char *a[] = {(char *)ISLEM, (char *)"otomatik-geri", NULL};
                islem_baslat("Önceki sürüme dönülüyor", E_ANA, a);
                oto = 1;
            }
        }
    }
    /* Sistem art arda açılamadıysa (initramfs sayacı) nedenini göster */
    {
        char k[32];
        if (dosya_oku(RUN "/neden", k, sizeof k) > 0 && atoi(k) > 0)
            snprintf(acilis_notu, sizeof acilis_notu, "AngoraOS art arda %d kez açılamadı. Sistemi Onar'ı ya da önceki sürüme dönmeyi deneyin.", atoi(k));
    }
    unlink(RUN "/komut");
    mkfifo(RUN "/komut", 0600);
    int kfd = open(RUN "/komut", O_RDWR | O_NONBLOCK | O_CLOEXEC);
    son_giris = simdi();
    double son_kare = 0;
    for (;;) {
        struct pollfd pf[20];
        int n = 0;
        for (int i = 0; i < giris_n; i++) { pf[n].fd = girisler[i].fd; pf[n].events = POLLIN; n++; }
        int ifd = -1, kidx = -1;
        if (islem.calisiyor) { ifd = n; pf[n].fd = islem.fd; pf[n].events = POLLIN; n++; }
        if (kfd >= 0) { kidx = n; pf[n].fd = kfd; pf[n].events = POLLIN; n++; }
        int canli = ekran == E_ISLEM && islem.calisiyor;
        int bekle = (canli || ekran == E_TEST) ? 60 : 1000;
        if (ekran_uyku == 2) bekle = 5000;
        poll(pf, n, yeniden_ciz ? 0 : bekle);
        for (int i = 0; i < giris_n; i++) if (pf[i].revents & POLLIN) giris_oku(&girisler[i]);
        if (ifd >= 0 && pf[ifd].revents) islem_oku();
        if (kidx >= 0 && (pf[kidx].revents & POLLIN)) {
            char b[512];
            int r = read(kfd, b, sizeof b - 1);
            if (r > 0) {
                b[r] = 0;
                for (char *s = strtok(b, "\n"); s; s = strtok(NULL, "\n")) komut_isle(s);
            }
        }
        double t = simdi();
        /* Kendiliğinden başlatılan işlem bitti: dokunulmazsa sistemle yeniden başla (bkz. "oto") */
        if (oto && ekran == E_ISLEM && islem.bitti) {
            if (oto_bitis == 0) oto_bitis = t;
            if (islem.kal || son_giris > oto_bitis) oto = 0;
            else if (t - oto_bitis >= OTO_SURE()) { oto = 0; yeniden_neden = 0; ekran_ac(E_KAPAT); }
        } else if (oto && ekran != E_ISLEM) oto = 0;
        /* ekran karartma: işlem sürerken ve testlerde kararmaz */
        if (!canli && ekran != E_TEST && ekran != E_KAPAT) {
            if (ekran_uyku == 0 && t - son_giris > 120) { ekran_uyku = 1; isik_ayarla(8); }
            if (ekran_uyku == 1 && t - son_giris > 300) {
                ekran_uyku = 2; isik_ayarla(0);
                if (fbfd >= 0) ioctl(fbfd, FBIOBLANK, FB_BLANK_POWERDOWN);
            }
        }
        if (ekran_uyku == 2) continue;
        if (canli || ekran == E_TEST || t - son_kare > 1.0) yeniden_ciz = 1;
        if (yeniden_ciz) {
            yeniden_ciz = 0;
            kare_ciz();
            sun();
            son_kare = simdi();
            if (ekran == E_KAPAT) {
                usleep(600000);
                if (yeniden_neden == 0) {   /* açılış sayacını sıfırla */
                    if (fork() == 0) { execl(ISLEM, ISLEM, "sayac-sifirla", (char *)NULL); _exit(0); }
                    wait(NULL);
                }
                yeniden_baslat(yeniden_neden);
                sleep(5);
                ekran_ac(E_ANA);
            }
        }
    }
}
