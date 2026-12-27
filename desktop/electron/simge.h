// AngoraOS: Chromium'un koda gömülü pencere düğmesi simgelerini trafik ışığına çevirir (yalnız bu süreçte, bellekte).
//
// Electron 43 ve öncesi (VS Code) ile OpenAI'nin kendi kabuğu (ChatGPT) düğmeleri GTK simge temasından değil, programa
// gömülü dört gfx::VectorIcon kaydından çizer (kWindowControl{Close,Minimize,Maximize,Restore}OldIcon); bunların
// biçimi hiçbir ayardan gelmez. Kayıtlar salt okunur veri bölümünde (RELRO) durur ve adlarını taşır:
//     struct VectorIcon { const VectorIconRep *rep; size_t n; const char *ad; };
//     struct VectorIconRep { const PathElement *yol; size_t n; };      PathElement: 4 bayt (komut ya da float)
// Dört kaydın dördü de bulunur ve kapat simgesinin çizim komutları bildiğimiz tabloyla birebir aynı çıkarsa kayıtlar
// kendi dairelerimize yönlendirilir. Tek uyumsuzlukta (yeni Chromium düzeni, başka mimari) hiçbir şey değişmez.
#include <link.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

typedef union {
    int32_t k;
    float f;
} Oge;
typedef struct {
    const Oge *yol;
    size_t n;
} Rep;
typedef struct {
    const Rep *rep;
    size_t n;
    const char *ad;
} Simge;

// ui/gfx/vector_icon_types.h, DECLARE_VECTOR_COMMANDS sırası (Chromium 150, 156 ve 159'da aynı)
enum { K_RENK = 3, K_GIT = 7, K_CIZ = 11, K_DAIRE = 24, K_KAPAT = 27, K_TUVAL = 28 };

#define ISIK(r, g, b) \
    {{.k = K_TUVAL}, {.f = 12}, {.k = K_RENK}, {.f = 255}, {.f = r}, {.f = g}, {.f = b}, \
     {.k = K_DAIRE}, {.f = 6}, {.f = 6}, {.f = 5.9f}}
static const Oge isik_yol[3][11] = {ISIK(0xFF, 0x5F, 0x57), ISIK(0xFE, 0xBC, 0x2E), ISIK(0x28, 0xC8, 0x40)};
static const Rep isik[3] = {{isik_yol[0], 11}, {isik_yol[1], 11}, {isik_yol[2], 11}};

static const struct {
    const char *ad;
    int isik;
} simge_adlari[4] = {{"kWindowControlCloseOldIcon", 0},
                     {"kWindowControlMinimizeOldIcon", 1},
                     {"kWindowControlMaximizeOldIcon", 2},
                     {"kWindowControlRestoreOldIcon", 2}};

typedef struct {
    uintptr_t bas, son;
} Aralik;

static int icinde(Aralik a, const void *p, size_t boy)
{
    uintptr_t u = (uintptr_t)p;
    return u >= a.bas && u < a.son && boy <= a.son - u;
}

// Kaydın çizim listesi gerçekten bir çizim mi: bölümlerin içinde ve tuval boyutuyla başlıyor
static int cizim_gecerli(const Simge *s, Aralik oku, Aralik relro)
{
    const Rep *r = s->rep;
    if ((!icinde(relro, r, sizeof *r) && !icinde(oku, r, sizeof *r)) || ((uintptr_t)r & 7))
        return 0;
    return r->n > 2 && r->n <= 400 && !((uintptr_t)r->yol & 3) && icinde(oku, r->yol, r->n * sizeof(Oge)) &&
           r->yol[0].k == K_TUVAL;
}

// Kapat simgesinin (24'lük çizim) ilk komutları: tuval, git, çiz... Komut numaraları değiştiyse eşleşmez
static int komutlar_ayni(const Simge *s)
{
    static const Oge beklenen[] = {{.k = K_TUVAL}, {.f = 24}, {.k = K_GIT}, {.f = 23}, {.f = 3.22f}, {.k = K_CIZ},
                                   {.f = 20.78f}, {.f = 1}, {.k = K_CIZ}, {.f = 12}, {.f = 9.78f}};
    const Rep *r = s->rep;
    return r->n > sizeof beklenen / sizeof *beklenen && memcmp(r->yol, beklenen, sizeof beklenen) == 0 &&
           r->yol[r->n - 1].k == K_KAPAT;
}

// Kayıtları [relro] içinde arar; dördü de tekse ve düzen doğrulanırsa 1 döner
static int simge_bul(Aralik oku, Aralik relro, Simge *bulunan[4])
{
    memset(bulunan, 0, 4 * sizeof *bulunan);
    for (uintptr_t p = (relro.bas + 7) & ~(uintptr_t)7; p + sizeof(Simge) <= relro.son; p += 8) {
        Simge *s = (Simge *)p;
        if (s->n < 1 || s->n > 8 || !icinde(oku, s->ad, 40) || memcmp(s->ad, "kWindowControl", 14) != 0)
            continue;
        for (int i = 0; i < 4; i++) {
            if (strncmp(s->ad, simge_adlari[i].ad, 40) != 0 || !cizim_gecerli(s, oku, relro))
                continue;
            if (bulunan[i])
                return 0;
            bulunan[i] = s;
        }
    }
    return bulunan[0] && bulunan[1] && bulunan[2] && bulunan[3] && komutlar_ayni(bulunan[0]);
}

static int program_bolumleri(struct dl_phdr_info *b, size_t boy, void *veri)
{
    (void)boy;
    Aralik *a = veri; // [0] en büyük salt okunur bölüm (simge adları ve çizimler), [1] RELRO
    for (int i = 0; i < b->dlpi_phnum; i++) {
        const ElfW(Phdr) *p = &b->dlpi_phdr[i];
        Aralik r = {b->dlpi_addr + p->p_vaddr, b->dlpi_addr + p->p_vaddr + p->p_filesz};
        if (p->p_type == PT_LOAD && p->p_flags == PF_R && r.son - r.bas > a[0].son - a[0].bas)
            a[0] = r;
        else if (p->p_type == PT_GNU_RELRO)
            a[1] = r;
    }
    return 1; // yalnız ana program (listede ilk)
}

static int simgeleri_boya(void)
{
    Aralik a[2] = {{0, 0}, {0, 0}};
    Simge *s[4];
    dl_iterate_phdr(program_bolumleri, a);
    if (sizeof(void *) != 8 || !a[0].son || !a[1].son || !simge_bul(a[0], a[1], s))
        return 0;
    const uintptr_t sayfa = (uintptr_t)sysconf(_SC_PAGESIZE);
    for (int i = 0; i < 4; i++) {
        uintptr_t bas = (uintptr_t)s[i] & ~(sayfa - 1);
        size_t boy = (((uintptr_t)(s[i] + 1) + sayfa - 1) & ~(sayfa - 1)) - bas;
        if (mprotect((void *)bas, boy, PROT_READ | PROT_WRITE) != 0)
            return 0;
        s[i]->rep = &isik[simge_adlari[i].isik];
        s[i]->n = 1;
        // RELRO son sayfayı aşağı yuvarlar: o sayfada yazılabilir veri de olabilir, orası yazılabilir bırakılır
        if (bas + boy <= (a[1].son & ~(sayfa - 1)))
            mprotect((void *)bas, boy, PROT_READ);
    }
    return 1;
}
