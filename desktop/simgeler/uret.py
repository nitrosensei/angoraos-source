"""Angora uygulama simgeleri (SVG). Çalıştır: python3 uret.py
  → scalable/apps/angora-*.svg   açık sürüm (hicolor'daki ad; GTK ve başka uygulamalar da bunu bulur)
  → koyu/angora-*.svg            koyu sürüm (kurulu sistemde /usr/share/angora/koyu; image://simge "?koyu" ile ister)
  → genel/uygulama.svg + koyu/uygulama.svg   simgesi bulunamayan uygulamalar

Dil: düz ve ağırbaşlı.
- Biçim: sürekli eğrilikli "squircle" (süperelips, n = 5); 128 px tuvalde 103 px içerik (824/1024 ızgarası).
- Zeminde yalnız çok hafif dikey geçiş, plakanın altında tek yumuşak gölge. Şekiller düz tek renktir: cam, parlaklık,
  kabartma, şekil gölgesi yok. Katmanlar gölgeyle değil, zemin renginde ince bir boşlukla ayrılır (Simge.ayir).
- Renk paletten gelir (aşağıda). Çoğu zemin nötr (beyaz, gümüş, grafit); renk anlam taşıyan parçada.
- Koyu sürüm: hepsinde aynı kömür zemin; renkli zeminli simgede renk şekle geçer, nötrler açık griye döner.
- Izgara: nesne 20..108 arasında; ana çizgi 6-8, ayrıntı en az 3.5 (32 px'te bir pikselin altına inmesin).
Teknik: Qt'nin SVG çizicisi feGaussianBlur ve <mask> çizer; feDropShadow, feOffset ve clipPath çizmez."""
import math
import os

KOK = os.path.dirname(os.path.abspath(__file__))
ACIK_DIZIN = os.path.join(KOK, "scalable", "apps")
KOYU_DIZIN = os.path.join(KOK, "koyu")

# Nesneler 8..120 (112 px) ızgarasında çizilir; bütün simge 103/112 oranında küçültülür (824/1024).
OLCEK = 103 / 112
KOMUR = ("#3B3B41", "#141417")      # koyu sürümün ortak zemini


# ── Biçim ──────────────────────────────────────────────────────────
def _superelips(cx=64.0, cy=64.0, a=56.0, n=5.0, adim=256):
    """Süperelips noktaları (|x|^n + |y|^n = a^n). Açı parametresi köşelerde noktaları sıklaştırır."""
    p = []
    for i in range(adim):
        t = 2 * math.pi * i / adim
        c, s = math.cos(t), math.sin(t)
        p.append((cx + a * math.copysign(abs(c) ** (2 / n), c), cy + a * math.copysign(abs(s) ** (2 / n), s)))
    return p


def _yol(noktalar):
    return "M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in noktalar) + " Z"


SQ = _yol(_superelips())


def alt_dilim(f, adim=48):
    """Squircle'ın y = f(x) eğrisinin altında kalan parçası (zemine oturan tepe, ufuk)."""
    p = _superelips()
    ic = [q[1] >= f(q[0]) for q in p]
    bas = next(i for i in range(len(p)) if ic[i] and not ic[i - 1])
    parca = []
    for k in range(len(p)):
        i = (bas + k) % len(p)
        if not ic[i]:
            break
        parca.append(p[i])
    x1, x0 = parca[0][0], parca[-1][0]          # sağ kenardan başlar, alttan dolanıp sola varır
    return _yol(parca + [(x0 + (x1 - x0) * k / adim, f(x0 + (x1 - x0) * k / adim)) for k in range(adim + 1)])


def cokgen(noktalar, r):
    """Köşeleri r kadar yuvarlatılmış çokgen. r sayı ya da köşe başına liste."""
    n = len(noktalar)
    rr = r if isinstance(r, (list, tuple)) else [r] * n
    d = []
    for i in range(n):
        (ax, ay), (bx, by), (cx, cy) = noktalar[i - 1], noktalar[i], noktalar[(i + 1) % n]
        u, v = math.hypot(ax - bx, ay - by), math.hypot(cx - bx, cy - by)
        k = min(rr[i], u / 2, v / 2)
        p = (bx + (ax - bx) * k / u, by + (ay - by) * k / u)
        q = (bx + (cx - bx) * k / v, by + (cy - by) * k / v)
        d.append(f"{'L' if d else 'M'}{p[0]:.2f} {p[1]:.2f} Q{bx:.2f} {by:.2f} {q[0]:.2f} {q[1]:.2f}")
    return f'<path d="{" ".join(d)} Z"/>'


def kutu(x, y, w, h, r, don=""):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}"' + (f' transform="rotate({don})"' if don else "") + "/>"


def daire(x, y, r):
    return f'<circle cx="{x}" cy="{y}" r="{r}"/>'


def yol(d, don=""):
    return f'<path d="{d}"' + (f' transform="rotate({don})"' if don else "") + "/>"


def isinlar(cx, cy, r1, r2, n, bas=0.0, son=360.0):
    """Merkezden dışa n kısa çizgi (çentik, diş, kadran bölmesi)."""
    p = []
    for i in range(n):
        a = math.radians(bas + (son - bas) * i / n)
        p.append(f"M{cx + r1 * math.cos(a):.2f} {cy + r1 * math.sin(a):.2f} L{cx + r2 * math.cos(a):.2f} {cy + r2 * math.sin(a):.2f}")
    return " ".join(p)


def halka(cx, cy, r1, r2):
    """Ortası delik daire (r1 dış, r2 iç)."""
    def d(r):
        return f"M{cx - r} {cy} a{r} {r} 0 1 0 {2 * r} 0 a{r} {r} 0 1 0 {-2 * r} 0 Z"
    return f'<path fill-rule="evenodd" d="{d(r1)} {d(r2)}"/>'


def yay(cx, cy, r, a0, a1):
    """Çember yayı; derece, 0 = yukarı, saat yönünde."""
    def n(a):
        t = math.radians(a)
        return f"{cx + r * math.sin(t):.2f} {cy - r * math.cos(t):.2f}"
    return f"M{n(a0)} A{r} {r} 0 {1 if a1 - a0 > 180 else 0} 1 {n(a1)}"


def disli(cx, cy, r1, r2, n, uc=0.40, dip=0.62):
    """n dişli çark. r1 diş ucu, r2 diş dibi; uc/dip: dişin adıma oranla genişliği (kenarlar uca doğru daralır)."""
    p, adim = [], 2 * math.pi / n
    for i in range(n):
        o = i * adim - math.pi / 2
        for r, a in ((r2, -dip / 2), (r1, -uc / 2), (r1, uc / 2), (r2, dip / 2)):
            p.append((cx + r * math.cos(o + a * adim), cy + r * math.sin(o + a * adim)))
    return cokgen(p, 1.6)


# ── Palet: (açık sürüm, koyu sürüm) ────────────────────────────────
BEYAZ = "#FFFFFF"
MUREKKEP = ("#33353B", "#E6E7EB")   # ana nötr şekil
ORTA = ("#8B8E97", "#91949D")       # ikincil nötr
MAVI = ("#2B6CCB", "#6BA3EE")
KIRMIZI = ("#D0433C", "#E96E65")
TURUNCU = ("#DE7A2C", "#EE9A55")
SARI = ("#E9B63A", "#EDC766")
YESIL = ("#2F9659", "#62C288")
ZEMIN = "url(#_z)"                  # zeminin kendisi: şekilde kesik/boşluk açmak için


# ── Çizim ──────────────────────────────────────────────────────────
class Simge:
    """Bir simgenin tek sürümü. Renk: düz renk ya da (açık, koyu) ikilisi. Şekiller fill/stroke'suz SVG parçalarıdır."""

    def __init__(self, koyu):
        self.koyu = koyu
        self.govde = []
        self.zemin_rengi = KOMUR

    def zemin(self, ust, alt):
        if not self.koyu:
            self.zemin_rengi = (ust, alt)

    def beyaz(self):
        self.zemin("#FFFFFF", "#F0F1F4")

    def gumus(self):
        self.zemin("#EFF0F3", "#D9DBE1")

    def grafit(self):
        self.zemin("#4B4E55", "#303238")

    def renk(self, r):
        return r if isinstance(r, str) else r[self.koyu]

    def dolgu(self, sekil, renk):
        self.govde.append(f'<g fill="{self.renk(renk)}">{sekil}</g>')

    def ayir(self, sekil, kalinlik=4):
        """Şeklin çevresinde zemin renginde boşluk: öndeki parça arkadakinden gölgesiz ayrılır."""
        self.govde.append(f'<g fill="{ZEMIN}" stroke="{ZEMIN}" stroke-width="{2 * kalinlik}" stroke-linejoin="round">{sekil}</g>')

    def icinde(self, sekil, renk):
        """Plakadan taşan şekil: squircle'a kırpılır (Qt clipPath çizmez, mask çizer)."""
        self.govde.append(f'<mask id="_m" maskUnits="userSpaceOnUse" x="0" y="0" width="128" height="128"><path d="{SQ}" fill="#FFFFFF"/></mask>'
                          f'<g mask="url(#_m)"><g fill="{self.renk(renk)}">{sekil}</g></g>')

    def cizgi(self, d, kalinlik, renk, uc="round", don=""):
        self.govde.append(f'<path d="{d}" fill="none" stroke="{self.renk(renk)}" stroke-width="{kalinlik}" '
                          f'stroke-linecap="{uc}" stroke-linejoin="round"' + (f' transform="rotate({don})"' if don else "") + "/>")

    def svg(self):
        # Kenar çizgisi ışık değil sınırdır: açıkta koyu, koyuda açık, her yerde aynı saydamlık (servis.py plakasındaki gibi)
        kenar, op = (BEYAZ, 0.13) if self.koyu else ("#000000", 0.10)
        return f'''<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
  <defs>
    <linearGradient id="_z" gradientUnits="userSpaceOnUse" x1="0" y1="8" x2="0" y2="120"><stop offset="0" stop-color="{self.zemin_rengi[0]}"/><stop offset="1" stop-color="{self.zemin_rengi[1]}"/></linearGradient>
    <filter id="_g" x="-20%" y="-20%" width="140%" height="150%"><feGaussianBlur stdDeviation="1.8"/></filter>
  </defs>
  <g transform="translate(64 64) scale({OLCEK:.5f}) translate(-64 -64)">
    <path d="{SQ}" transform="translate(0 2)" fill="#000000" opacity="0.26" filter="url(#_g)"/>
    <path d="{SQ}" fill="{ZEMIN}"/>
    {"".join(self.govde)}
    <path d="{SQ}" fill="none" stroke="{kenar}" stroke-opacity="{op}" stroke-width="1"/>
  </g>
</svg>
'''


SIMGELER = {}


def simge(ad):
    def kaydet(f):
        SIMGELER[ad] = f
        return f
    return kaydet


# ── Dosyalar: mavi klasör ──
@simge("angora-dosyalar")
def _(s):
    s.beyaz()
    s.dolgu(cokgen([(20, 32), (50, 32), (59, 41), (108, 41), (108, 70), (20, 70)], [8, 5, 5, 8, 0, 0]), ("#1D4F9C", "#3E6FB5"))
    s.dolgu(kutu(20, 49, 88, 48, 8), MAVI)


# ── Sistem Ayarları: çark ──
@simge("angora-ayarlar")
def _(s):
    s.zemin("#8D9099", "#666972")
    r = (BEYAZ, "#C9CBD2")
    s.dolgu(disli(64, 64, 44, 36.5, 16), r)
    s.dolgu(daire(64, 64, 28), ZEMIN)
    s.cizgi(isinlar(64, 64, 8, 30, 6, -90, 270), 5, r, "butt")
    s.dolgu(daire(64, 64, 13), r)
    s.dolgu(daire(64, 64, 5.5), ZEMIN)


def _(s):
    s.zemin("#8D9099", "#666972")
    r = (BEYAZ, "#C9CBD2")
    s.dolgu(disli(64, 64, 44, 36, 12), r)
    s.dolgu(daire(64, 64, 26), ZEMIN)
    s.cizgi(isinlar(64, 64, 8, 29, 3, -90, 270), 7, r, "butt")
    s.dolgu(daire(64, 64, 12), r)
    s.dolgu(daire(64, 64, 5), ZEMIN)


# ── Mağaza: alışveriş çantası ──
@simge("angora-magaza")
def _(s):
    s.zemin("#3F7FDB", "#2560BC")
    r = (BEYAZ, MAVI[1])
    s.cizgi("M48 50 V41 a16 16 0 0 1 32 0 V50", 6, r)
    s.dolgu(cokgen([(31, 47), (97, 47), (102, 103), (26, 103)], [6, 6, 10, 10]), r)
    s.cizgi("M48 58 a16 16 0 0 0 32 0", 6, ZEMIN)


# ── AngoraOS'u Yükle: üst üste sistem katmanları ──
@simge("angora-kurulum")
def _(s):
    s.beyaz()
    for y, r in ((85, ("#1D4F9C", "#3A639E")), (64, MAVI), (43, ("#7DAAE6", "#B5D2F8"))):
        levha = cokgen([(64, y - 22), (108, y), (64, y + 22), (20, y)], [7, 5, 7, 5])
        s.ayir(levha, 3.5)
        s.dolgu(levha, r)


# ── Emoji ve Simgeler: tek, sakin yüz ──
@simge("angora-emoji")
def _(s):
    s.beyaz()
    koyu = ("#33353B", "#1D1D21")
    s.dolgu(daire(64, 64, 43), SARI)
    s.dolgu('<ellipse cx="50" cy="55" rx="4.6" ry="6.4"/><ellipse cx="78" cy="55" rx="4.6" ry="6.4"/>', koyu)
    s.cizgi("M50 78 Q64 86 78 78", 5, koyu)


def _(s):
    s.beyaz()
    koyu = ("#33353B", "#1D1D21")
    s.dolgu(daire(42, 42, 18), SARI)
    s.dolgu(daire(36, 39, 2.6) + daire(48, 39, 2.6), koyu)
    s.cizgi("M36 49.5 H48", 3.5, koyu)
    s.dolgu(yol("M86 60 C74 51 68 45 68 37 a9.3 9.3 0 0 1 18 -3.5 a9.3 9.3 0 0 1 18 3.5 C104 45 98 51 86 60 Z"), MUREKKEP)
    s.cizgi("M38 70 L34 102 M52 70 L48 102 M27.5 80 H58.5 M25.5 92 H56.5", 5, MUREKKEP)
    s.cizgi("M71 86 H102 M89 73 L102 86 L89 99", 5, MUREKKEP)


def _(s):
    s.beyaz()
    s.dolgu(daire(42, 42, 18), SARI)
    s.dolgu(daire(36, 38, 2.6) + daire(48, 38, 2.6), ("#33353B", "#1D1D21"))
    s.cizgi("M34.5 47 a8.6 8.6 0 0 0 15 0", 3.5, ("#33353B", "#1D1D21"))
    s.dolgu(yol("M86 60 C74 51 68 45 68 37 a9.3 9.3 0 0 1 18 -3.5 a9.3 9.3 0 0 1 18 3.5 C104 45 98 51 86 60 Z"), KIRMIZI)
    s.cizgi("M38 70 L34 102 M52 70 L48 102 M27.5 80 H58.5 M25.5 92 H56.5", 5, MUREKKEP)
    s.cizgi("M71 86 H102 M89 73 L102 86 L89 99", 6, MAVI)


# ── Kurulum Yardımcısı: tamamlanan, sürmekte olan ve bekleyen adım ──
@simge("angora-yardimci")
def _(s):
    s.zemin("#6A66B8", "#4C4895")
    r, iz = (BEYAZ, "#A9A5EE"), ("#9C99D4", "#5B598A")
    s.cizgi("M37 34 V94", 4, iz)
    s.dolgu(daire(37, 34, 11), r)
    s.cizgi("M32 34.5 L35.8 38.3 L42.4 30.6", 3.6, ZEMIN)
    s.dolgu(daire(37, 64, 11), r)
    s.dolgu(daire(37, 94, 11), iz)
    s.dolgu(kutu(60, 30.5, 42, 7, 3.5) + kutu(60, 60.5, 42, 7, 3.5), r)
    s.dolgu(kutu(60, 90.5, 28, 7, 3.5), iz)


# ── Memoji Stüdyosu: tek renk ailesinde, sakin yüzlü portre ──
@simge("angora-memoji")
def _(s):
    s.zemin("#8E7BB5", "#6A5792")
    s.dolgu(yol(alt_dilim(lambda x: 90 + 0.013 * (x - 64) ** 2)), (BEYAZ, "#8674B8"))
    s.dolgu(kutu(54, 68, 20, 34, 10), ("#B8A8DA", "#A696D4"))
    s.dolgu('<ellipse cx="64" cy="56" rx="22" ry="26"/>', ("#DDD3F0", "#D3C8F0"))
    s.dolgu(yol("M41 58 C36 35 47 22 64 22 S92 35 87 58 C85 50 81 45 74 41 C66 45 55 46 47 45 C44 49 42 53 41 58 Z"), ("#382B5C", "#66559C"))
    s.dolgu(daire(55.5, 58, 2.7) + daire(72.5, 58, 2.7), "#382B5C")
    s.cizgi("M57.5 69.5 Q64 73.5 70.5 69.5", 3.2, "#382B5C")


def _(s):
    s.zemin("#8E7BB5", "#6A5792")
    s.dolgu(yol(alt_dilim(lambda x: 90 + 0.013 * (x - 64) ** 2)), (BEYAZ, "#8674B8"))
    s.dolgu(kutu(54, 68, 20, 34, 10), ("#B8A8DA", "#A696D4"))
    s.dolgu('<ellipse cx="64" cy="56" rx="22" ry="26"/>', ("#DDD3F0", "#D3C8F0"))
    s.dolgu(yol("M41 58 C36 35 47 22 64 22 S92 35 87 58 C85 50 81 45 74 41 C66 45 55 46 47 45 C44 49 42 53 41 58 Z"), ("#382B5C", "#66559C"))


def _(s):
    s.zemin("#8E7BB5", "#6A5792")
    s.dolgu(yol(alt_dilim(lambda x: 90 + 0.013 * (x - 64) ** 2)), ("#F1EEF7", "#8B7BB8"))
    s.dolgu(kutu(54, 68, 20, 34, 10), ("#C98F6B", "#B98262"))
    s.dolgu('<ellipse cx="64" cy="56" rx="22" ry="26"/>', ("#E3AE8A", "#D6A07C"))
    s.dolgu(yol("M41 60 C35 34 48 21 66 21 C84 21 93 36 87 60 C86 51 82 46 75 42 C66 47 54 47 48 43 C44 48 42 53 41 60 Z"), ("#3B2C2A", "#EDE9F7"))


# ── Görev Yöneticisi: dört kullanım sütunu ──
@simge("angora-gorev")
def _(s):
    s.beyaz()
    x = (25, 46, 67, 88)
    s.dolgu("".join(kutu(a, 26, 15, 76, 4) for a in x), ("#E1E3E8", "#3F4148"))
    s.dolgu("".join(kutu(a, 102 - h, 15, h, 4) for a, h in zip(x, (30, 50, 38, 62))), YESIL)


# ── Yedekleme: buluta çıkan ok ──
@simge("angora-yedek")
def _(s):
    s.zemin("#3E9C93", "#26766E")
    s.dolgu(yol("M39 92 a20 20 0 0 1 -3 -39.8 a28 28 0 0 1 53.5 -4 a22 22 0 0 1 -1.5 43.8 Z"), (BEYAZ, "#6CC6BC"))
    s.cizgi("M63 82 V58 M51.5 68.5 L63 57 L74.5 68.5", 7, ZEMIN)


# ── Ekran Alıntısı: seçim köşeleri ve artı imleç ──
@simge("angora-ekran")
def _(s):
    s.grafit()
    s.cizgi("M24 44 V32 a8 8 0 0 1 8 -8 H44 M84 24 H96 a8 8 0 0 1 8 8 V44 M104 84 V96 a8 8 0 0 1 -8 8 H84 M44 104 H32 a8 8 0 0 1 -8 -8 V84", 7, (BEYAZ, MUREKKEP[1]))
    s.cizgi("M64 48 V80 M48 64 H80", 5, SARI)


# ── Müzik: plak ──
@simge("angora-muzik")
def _(s):
    s.zemin("#D9505C", "#B52F41")
    s.dolgu(daire(64, 64, 43), ("#26272B", "#5A5C65"))
    for r in (35, 27):
        s.govde.append(f'<circle cx="64" cy="64" r="{r}" fill="none" stroke="{s.renk(("#4A4C53", "#7E818B"))}" stroke-width="2"/>')
    s.dolgu(daire(64, 64, 17), (BEYAZ, KIRMIZI[1]))
    s.dolgu(daire(64, 64, 4), ("#26272B", "#1D1D21"))


def _(s):
    s.zemin("#D9505C", "#B52F41")
    s.dolgu(daire(64, 64, 43), ("#26272B", "#DFE0E5"))
    for r in (35, 27):
        s.govde.append(f'<circle cx="64" cy="64" r="{r}" fill="none" stroke="{s.renk(("#4A4C53", "#A9ABB3"))}" stroke-width="2"/>')
    s.dolgu(daire(64, 64, 17), (BEYAZ, "#DB5562"))
    s.dolgu(daire(64, 64, 4), ("#26272B", "#26272B"))


# ── Ev ──
@simge("angora-ev")
def _(s):
    s.zemin("#E8924A", "#CC6A23")
    s.dolgu(cokgen([(64, 22), (109, 62), (95, 62), (95, 103), (33, 103), (33, 62), (19, 62)], [7, 5, 2, 8, 8, 2, 5]), (BEYAZ, TURUNCU[1]))
    s.dolgu(cokgen([(53, 70), (75, 70), (75, 103.5), (53, 103.5)], [4, 4, 0, 0]), ZEMIN)


# ── Uzak Masaüstü: ekran ve imleç ──
@simge("angora-uzak")
def _(s):
    s.gumus()
    s.dolgu(kutu(55, 80, 18, 20, 0) + kutu(42, 95, 44, 6, 3), ORTA)
    s.dolgu(kutu(18, 26, 92, 60, 9), MUREKKEP)
    s.dolgu(kutu(24, 32, 80, 48, 4), ("#2F62AF", "#2C4C7D"))
    s.dolgu(cokgen([(53, 37), (53, 68), (60, 61.5), (65.5, 74), (71.5, 71.3), (66, 59), (75.5, 58.5)], 1.2), BEYAZ)


def _(s):
    s.gumus()
    s.dolgu(kutu(55, 80, 18, 20, 0) + kutu(42, 95, 44, 6, 3), ORTA)
    s.dolgu(kutu(18, 26, 92, 60, 9), MUREKKEP)
    s.dolgu(kutu(24, 32, 80, 48, 4), ("#2F62AF", "#2C4C7D"))
    s.dolgu(cokgen([(54, 38), (54, 71), (62, 63.5), (75, 62)], [2, 2, 1, 2]), BEYAZ)


# ── NitroDrop: yüzeye düşen damla ──
@simge("angora-nitrodrop")
def _(s):
    s.zemin("#355C9A", "#213F72")
    r, iz = (BEYAZ, "#8DB8F2"), ("#8FA8CE", "#52688C")
    s.dolgu(yol("M61 22 a4 4 0 0 1 6 0 C77 34 87 47 87 59 A23 23 0 0 1 41 59 C41 47 51 34 61 22 Z"), r)
    s.cizgi("M37 87 C44 95 84 95 91 87", 6, r)
    s.cizgi("M24 92 C36 110 92 110 104 92", 6, iz)


# ── Launchpad: uygulama ızgarası ──
@simge("angora-launchpad")
def _(s):
    s.gumus()
    kare = [kutu(25 + 29 * i, 25 + 29 * j, 20, 20, 5.5) for j in range(3) for i in range(3)]
    s.dolgu("".join(kare[:4] + kare[5:]), ("#5B5E67", "#C4C6CD"))
    s.dolgu(kare[4], MAVI)


# ── Kişiler: kart fotoğrafı ──
@simge("angora-kisiler")
def _(s):
    s.zemin("#AD9A86", "#857260")
    r = (BEYAZ, "#CDBBA8")
    s.dolgu(daire(64, 64, 43), r)
    s.dolgu(daire(64, 53, 15), ZEMIN)
    s.dolgu(yol("M35 92 C38 79 49 73 64 73 S90 79 93 92 A40 40 0 0 1 35 92 Z"), ZEMIN)


# ── Mesajlar: karşılıklı iki balon ──
@simge("angora-mesajlar")
def _(s):
    s.zemin("#4BAF6E", "#2E8A50")
    s.dolgu(kutu(50, 27, 58, 42, 13), ("#A9D9B9", "#3F7A56"))
    on = kutu(20, 45, 68, 46, 14) + cokgen([(32, 80), (54, 88), (33, 104)], [0, 0, 3])
    s.ayir(on, 4)
    s.dolgu(on, (BEYAZ, YESIL[1]))
    s.cizgi("M35 61 H73 M35 75 H60", 5, ZEMIN)


# ── Anahtar Zinciri: anahtar ──
@simge("angora-anahtar")
def _(s):
    s.zemin("#5F6B7A", "#414B58")
    don = "-45 64 64"
    s.govde.append(f'<g transform="rotate({don})" fill="{s.renk(SARI)}">{halka(36, 64, 22, 8)}'
                   + cokgen([(54, 59), (110, 59), (110, 82), (101, 82), (101, 69), (93, 69), (93, 78), (84, 78), (84, 69), (54, 69)], [0, 3, 2, 2, 1, 1, 2, 2, 1, 0]) + "</g>")


# ── Takvim: ay ızgarası, bugün işaretli (sabit tarih yazılmaz) ──
@simge("angora-takvim")
def _(s):
    s.beyaz()
    s.dolgu(kutu(23, 27, 82, 11, 3), KIRMIZI)
    gun = [(23 + 17.5 * i, 50 + 17.5 * j) for j in range(3) for i in range(5)]
    s.dolgu("".join(kutu(x, y, 12, 12, 3) for i, (x, y) in enumerate(gun) if i not in (0, 8, 14)), ("#A4A7B0", "#8E919A"))
    s.dolgu(kutu(gun[8][0] - 2, gun[8][1] - 2, 16, 16, 4), KIRMIZI)


def _(s):
    s.beyaz()
    s.dolgu(kutu(25, 26, 40, 9, 3), KIRMIZI)
    gun = [(25 + 17 * i, 46 + 15.5 * j) for j in range(4) for i in range(5) if not (j == 0 and i < 2 or j == 3 and i > 2)]
    bugun = (25 + 17 * 3, 46 + 15.5 * 2)
    s.dolgu("".join(kutu(x, y, 10, 10, 2.5) for x, y in gun if (x, y) != bugun), ("#A4A7B0", "#8E919A"))
    s.dolgu(kutu(bugun[0] - 3, bugun[1] - 3, 16, 16, 4), KIRMIZI)


# ── Hatırlatıcılar: işaretlenen madde ──
@simge("angora-hatirlatici")
def _(s):
    s.zemin("#C25F84", "#9C4265")
    s.cizgi(yay(61, 66, 37, 72, 392), 7, ("#E3B1C4", "#6A6D76"))
    s.cizgi("M44 65 L59 80 L101 33", 9, (BEYAZ, "#E58FB0"))


def _(s):
    s.beyaz()
    s.cizgi(yay(61, 66, 37, 72, 392), 7, ("#B4B7BF", "#6A6D76"))
    s.cizgi("M44 65 L59 80 L101 33", 9, TURUNCU)


# ── Notlar: köşesi kıvrık sayfa ──
@simge("angora-notlar")
def _(s):
    s.zemin("#F2CB5C", "#E3AF31")
    s.dolgu(cokgen([(29, 21), (99, 21), (99, 82), (74, 107), (29, 107)], [7, 7, 2, 2, 7]), (BEYAZ, SARI[1]))
    s.dolgu(cokgen([(74, 82), (99, 82), (74, 107)], [4, 2, 2]), ("#D9DBE0", "#A98A3C"))
    s.cizgi("M42 40 H86 M42 56 H86 M42 72 H66", 5, ("#8B8E97", "#5A481B"))


# ── Posta: zarf ──
@simge("angora-posta")
def _(s):
    s.zemin("#4C8DEB", "#2B6CCB")
    s.dolgu(kutu(22, 36, 84, 58, 9), (BEYAZ, MAVI[1]))
    s.cizgi("M27 43 L58.5 68.5 Q64 73 69.5 68.5 L101 43", 5.5, ("#2F72D2", "#22242A"))
    s.cizgi("M28.5 87 L50 66 M99.5 87 L78 66", 4, ("#A9C8F3", "#22242A"))


# ── Torrent: parçalar tek dosyada birleşir ──
@simge("angora-torrent")
def _(s):
    s.zemin("#3FA796", "#1F7A70")
    for x, y in ((24, 24), (53, 24), (82, 24), (24, 53), (82, 53)):
        s.dolgu(kutu(x, y, 22, 22, 5), ("#A9DDD3", "#2F6F68"))
    s.cizgi("M64 46 V88 M44 70 L64 90 L84 70", 9, (BEYAZ, "#5FD0BE"))
    s.cizgi("M30 104 H98", 7, (BEYAZ, "#5FD0BE"))


# ── Ekran Kartı: iki fanlı kart ──
@simge("angora-grafik")
def _(s):
    s.grafit()
    s.dolgu(kutu(20, 40, 6, 52, 3), ("#C9CBD2", "#8E929C"))
    s.dolgu(kutu(28, 40, 80, 44, 9), (BEYAZ, "#E6E7EB"))
    s.dolgu(kutu(42, 84, 40, 7, 2), SARI[1])
    for x, r in ((49, KIRMIZI[1]), (87, YESIL[1])):
        s.dolgu(daire(x, 62, 16), "#3A3D45")
        s.cizgi(isinlar(x, 62, 6, 12, 8), 3.5, (r, r))
        s.dolgu(daire(x, 62, 4), BEYAZ)


# ── Işıklar: anakart yongası, çevresinde renkli LED'ler ──
@simge("angora-isik")
def _(s):
    s.grafit()
    s.cizgi(isinlar(64, 64, 18, 36, 8), 4.5, ("#8E929C", "#6C6F78"))
    s.dolgu(kutu(44, 44, 40, 40, 9), (BEYAZ, "#E6E7EB"))
    for i, r in enumerate((KIRMIZI[1], TURUNCU[1], SARI[1], YESIL[1], "#4FC3C7", MAVI[1], "#9B7BE8", "#E07BB5")):
        a = math.radians(i * 45 - 90)
        s.dolgu(daire(round(64 + 41 * math.cos(a), 2), round(64 + 41 * math.sin(a), 2), 7), r)


# ── Metin Düzenleyici: satırlar ve metin imleci ──
@simge("angora-metin")
def _(s):
    s.beyaz()
    s.dolgu(kutu(21, 34, 48, 7, 3.5) + kutu(21, 52, 38, 7, 3.5) + kutu(21, 70, 48, 7, 3.5) + kutu(21, 88, 30, 7, 3.5), ORTA)
    s.cizgi("M88 28 V100 M77 23 Q88 23 88 32 Q88 23 99 23 M77 105 Q88 105 88 96 Q88 105 99 105", 6, MAVI)


# ── Performans: gösterge ──
@simge("angora-performans")
def _(s):
    s.grafit()
    s.cizgi(yay(64, 68, 40, -125, 125), 8, ("#70737B", "#4A4C54"))
    s.cizgi(yay(64, 68, 40, -125, 45), 8, TURUNCU)
    s.cizgi("M64 68 L82 50", 6, (BEYAZ, MUREKKEP[1]))
    s.dolgu(daire(64, 68, 8), (BEYAZ, MUREKKEP[1]))


# ── Fotoğraflar: manzara karesi ──
@simge("angora-fotograflar")
def _(s):
    s.beyaz()
    s.dolgu(kutu(20, 28, 88, 72, 10), ("#C9DCF0", "#4A6484"))
    s.dolgu(daire(84, 46, 7), SARI)
    s.dolgu(cokgen([(20, 78), (45, 50), (90, 100), (20, 100)], [0, 4, 0, 10]), ("#6F9BCB", "#7DA3CF"))
    s.dolgu(cokgen([(48, 100), (82, 62), (108, 88), (108, 100)], [0, 4, 0, 10]), ("#285A94", "#C3DAF4"))


def _(s):
    s.beyaz()
    s.dolgu(kutu(20, 28, 88, 72, 10), ("#C9DCF0", "#4A6484"))
    s.dolgu(daire(83, 48, 8), SARI)
    s.dolgu(cokgen([(20, 80), (46, 52), (90, 100), (20, 100)], [0, 5, 0, 10]), ("#6F9BCB", "#86ADD9"))
    s.dolgu(cokgen([(50, 100), (80, 68), (108, 96), (108, 100)], [0, 5, 0, 8]), ("#285A94", "#C3DAF4"))


# ── Angora Kalem ──
@simge("angora-kalem")
def _(s):
    s.zemin("#3E7D63", "#285945")
    s.dolgu(kutu(52, 95, 52, 6, 3), SARI)
    r = (BEYAZ, "#8FCDB2")
    govde = (cokgen([(53, 10), (75, 10), (75, 22), (53, 22)], [5, 5, 0, 0]) + cokgen([(53, 27), (75, 27), (75, 78), (53, 78)], 0))
    s.dolgu(f'<g transform="rotate(45 64 58)">{govde}</g>', r)
    s.dolgu(f'<g transform="rotate(45 64 58)">{cokgen([(53, 83), (75, 83), (64, 107)], [0, 0, 2])}</g>', SARI)


def _(s):
    s.zemin("#3E7D63", "#285945")
    s.cizgi("M36 96 C50 106 58 88 71 95 S92 104 103 94", 5, SARI)
    r = (BEYAZ, "#8FCDB2")
    govde = (cokgen([(53, 12), (75, 12), (75, 24), (53, 24)], [5, 5, 0, 0]) + cokgen([(53, 29), (75, 29), (75, 76), (53, 76)], 0))
    s.dolgu(f'<g transform="rotate(45 64 58)">{govde}</g>', r)
    s.dolgu(f'<g transform="rotate(45 64 58)">{cokgen([(53, 80), (75, 80), (64, 104)], [0, 0, 2])}</g>', SARI)


def _(s):
    s.zemin("#3E7D63", "#285945")
    s.cizgi("M37 91 C50 104 60 84 72 92 S92 101 102 92", 5, SARI)
    don = "45 64 58"
    s.dolgu(f'<g transform="rotate({don})">{cokgen([(54, 34), (74, 34), (74, 80), (64, 101), (54, 80)], [0, 0, 2, 3, 2])}</g>', (BEYAZ, "#8FCDB2"))
    s.dolgu(f'<g transform="rotate({don})">{cokgen([(54, 14), (74, 14), (74, 29), (54, 29)], [5, 5, 0, 0])}</g>', (BEYAZ, "#8FCDB2"))
    s.dolgu(f'<g transform="rotate({don})">{cokgen([(60.2, 93), (67.8, 93), (64, 101)], [0, 0, 3])}</g>', ("#33353B", "#1D1D21"))


# ── Windows'tan Taşı: eski bilgisayardan yenisine aktarım (marka logosu yok) ──
@simge("angora-tasi")
def _(s):
    s.zemin("#6578A6", "#475985")
    eski, yeni = ("#A9B4D0", "#6A7699"), (BEYAZ, "#A9BCEA")
    for x, r in ((17, eski), (68, yeni)):
        s.dolgu(kutu(x, 58, 43, 32, 5) + kutu(x + 16.5, 88, 10, 10, 0) + kutu(x + 9.5, 96, 24, 6, 3), r)
    s.cizgi("M38 47 C42 25 80 23 89 43 M75.5 42 L90 46 L95.5 32", 7, (BEYAZ, SARI[1]))


def _(s):
    s.zemin("#6578A6", "#475985")
    r, ok = (BEYAZ, "#A9BCEA"), (BEYAZ, SARI[1])
    s.dolgu(kutu(33, 28, 70, 54, 8), r)
    s.dolgu(kutu(39, 34, 58, 42, 3), ZEMIN)
    s.dolgu(kutu(24, 88, 88, 7, 3.5), r)
    s.cizgi("M15 55 H74", 16, ZEMIN, "butt")
    s.cizgi("M19 55 H73 M61 42 L74 55 L61 68", 6.5, ok)


def _(s):
    s.zemin("#6578A6", "#475985")
    eski, yeni = ("#A9B4D0", "#5F6B8F"), (BEYAZ, "#A9BCEA")
    for x, r in ((17, eski), (69, yeni)):
        s.dolgu(kutu(x, 57, 42, 31, 5) + kutu(x + 16, 86, 10, 11, 0) + kutu(x + 9, 94, 24, 5, 2.5), r)
        s.dolgu(kutu(x + 5, 62, 32, 21, 2), ZEMIN)
    s.cizgi("M38 45 V41 a8 8 0 0 1 8 -8 H88 M78 22 L89 33 L78 44", 6, yeni)


def _(s):
    s.zemin("#6578A6", "#475985")
    r = (BEYAZ, "#A9BCEA")
    s.dolgu(kutu(17, 38, 30, 52, 6), ("#A3AFCC", "#586385"))
    s.dolgu(kutu(81, 38, 30, 52, 6), r)
    s.cizgi("M54 64 H73 M65.5 55 L74 64 L65.5 73", 5, r)


# ── Saat: plakanın kendisi kadran ──
@simge("angora-saat")
def _(s):
    s.grafit()
    ana = (BEYAZ, MUREKKEP[1])
    s.cizgi(isinlar(64, 64, 38, 45, 12), 4, ("#A3A6AF", ORTA[1]), "butt")
    s.cizgi(isinlar(64, 64, 36, 45, 4), 6, ana, "butt")
    s.cizgi("M64 64 L45 53", 7, ana)
    s.cizgi("M64 64 L81.5 34", 5.5, ana)
    s.cizgi("M64 52 V94", 3, TURUNCU[1])
    s.dolgu(daire(64, 64, 6), TURUNCU[1])


def _(s):
    s.beyaz()
    s.cizgi(isinlar(64, 64, 38, 45, 12), 4, ORTA, "butt")
    s.cizgi(isinlar(64, 64, 36, 45, 4), 6, MUREKKEP, "butt")
    s.cizgi("M64 64 L45 53", 7, MUREKKEP)
    s.cizgi("M64 64 L81.5 34", 5.5, MUREKKEP)
    s.cizgi("M64 52 V94", 3, TURUNCU)
    s.dolgu(daire(64, 64, 6), TURUNCU)


# ── Hesap Makinesi: ekran ve tuş takımı ──
@simge("angora-hesap")
def _(s):
    s.gumus()
    s.dolgu(kutu(24, 23, 80, 20, 5), MUREKKEP)
    x, y = [24 + 21 * i for i in range(4)], (50, 69, 88)
    s.dolgu("".join(kutu(x[i], b, 17, 15, 4) for b in y for i in range(3) if (b, i) not in ((88, 0), (88, 1))) + kutu(24, 88, 38, 15, 4), ("#9699A2", "#74777F"))
    s.dolgu(kutu(87, 50, 17, 15, 4) + kutu(87, 69, 17, 34, 4), TURUNCU)


# ── Kamera: altı kanatlı diyafram ──
@simge("angora-kamera")
def _(s):
    s.gumus()
    s.dolgu(daire(64, 64, 44), ("#33353B", "#8B8E97"))
    s.dolgu(daire(64, 64, 35), ("#B4B7BF", "#33353B"))
    k = [(64 + 15 * math.cos(math.radians(60 * i)), 64 + 15 * math.sin(math.radians(60 * i))) for i in range(6)]
    s.dolgu(cokgen(k, 0.5), ("#24508F", MAVI[1]))
    d = []
    for i in range(6):
        (ax, ay), (bx, by) = k[i], k[(i + 1) % 6]
        d.append(f"M{ax:.2f} {ay:.2f} L{ax + (bx - ax) * 2.6:.2f} {ay + (by - ay) * 2.6:.2f}")
    s.cizgi(" ".join(d), 3, ("#33353B", "#8B8E97"), "butt")


def _(s):
    s.gumus()
    s.dolgu(daire(64, 64, 44), ("#33353B", "#D5D6DB"))
    s.dolgu(daire(64, 64, 34), ("#A9ACB5", "#5C5F68"))
    k = [(64 + 15 * math.cos(math.radians(60 * i)), 64 + 15 * math.sin(math.radians(60 * i))) for i in range(6)]
    s.dolgu(cokgen(k, 0.5), ("#24508F", "#1B1C20"))
    d = []
    for i in range(6):
        (ax, ay), (bx, by) = k[i], k[(i + 1) % 6]
        d.append(f"M{ax:.2f} {ay:.2f} L{ax + (bx - ax) * 2.02:.2f} {ay + (by - ay) * 2.02:.2f}")
    s.cizgi(" ".join(d), 3, ("#33353B", "#D5D6DB"))


# ── Kuzgun Asistan: kuzgun başı, yandan; uzun gaga ve boğaz tüyleri ──
@simge("angora-asistan")
def _(s):
    s.zemin("#A99CDE", "#8072C2")
    bas = yol("M17.5 66 C25 53 38 46.5 54 44 C60 32 71 26 83 28.5 C99 32 107 47 109 66 C110.5 82 115 98 124 112 V124 H62 "
              "C63 114 61 107 56 101 L64 100.5 C61 95 57 91 51 88 L60 86.5 C57 82 56 78 56.5 72.5 C44 74 31 72.5 19.5 69.8 C16.8 69 16 67.8 17.5 66 Z")
    s.icinde(bas, ("#1E1A30", "#9A89DE"))
    s.cizgi("M28 63.8 L60 60.5", 2.6, ("#9C8FD5", "#29292E"))
    s.dolgu(daire(77, 47.5, 4.4), ("#EDE9FA", "#1D1D21"))


def _(s):
    s.zemin("#A99CDE", "#8072C2")
    bas = yol("M14 63 C17 50 31 43 50 42 C56 31 68 25 81 28 C98 32 106 47 108 66 C109.5 82 114 98 124 112 V124 H62 C63 114 61 107 56 101 L63 100 C60 95 56 91 50 88 L58 86 C55 81 54 76 54 70 C42 71 28 69 20 65 C18 65.5 16 67 15.5 69 C13.8 67 13.6 65 14 63 Z")
    s.icinde(bas, ("#1E1A30", "#9A89DE"))
    s.cizgi("M24 60.5 C36 60 48 60 58 57", 3, ("#A99CDE", "#29292E"))
    s.dolgu(daire(74, 46, 4.6), ("#EDE9FA", "#1D1D21"))


def _(s):
    s.zemin("#57498F", "#382D66")
    r = (BEYAZ, "#B3A6EC")
    s.cizgi("M58 94 V107 M71 94 V107", 4.5, r)
    s.dolgu(yol("M17 47 C25 39 35 35 44 34 C49 26 59 22 69 25 C80 28 85 38 87 49 C90 64 100 79 113 95 a2 2 0 0 1 -1.8 3.2 C102 98 92 96 85 93 C76 100 61 100 51 93 C40 85 37 71 41 58 C41.5 55 41 53 39 52 C32 51.5 24 50.5 17 47 Z"), r)
    s.cizgi("M60 60 C61 76 75 86 99 87", 4.5, ZEMIN)
    s.dolgu(daire(58, 38, 3.8), ZEMIN)


# ── Terminal: komut istemi ──
@simge("angora-terminal")
def _(s):
    s.zemin("#2E3035", "#1B1C1F")
    s.cizgi("M32 44 L52 63 L32 82", 8, (BEYAZ, MUREKKEP[1]))
    s.dolgu(kutu(62, 76, 34, 8, 2), YESIL[1])


# ── Telefon Kurtarma: nabzı dönen telefon ──
@simge("angora-telefon-kurtarma")
def _(s):
    s.beyaz()
    s.dolgu(kutu(36, 18, 56, 92, 12), MUREKKEP)
    s.dolgu(kutu(42, 24, 44, 80, 6.5), ZEMIN)
    s.dolgu(kutu(56, 29, 16, 4, 2), MUREKKEP)
    d = "M21 66 H51 L58 50 L68 82 L75 66 H107"
    s.cizgi(d, 12, ZEMIN, "butt")
    s.cizgi(d, 6, KIRMIZI)


def _(s):
    s.beyaz()
    s.dolgu(kutu(38, 19, 52, 90, 11), MUREKKEP)
    s.dolgu(kutu(44, 25, 40, 78, 6), ZEMIN)
    d = "M20 66 H49 L57 47 L69 84 L76 66 H108"
    s.cizgi(d, 15, ZEMIN, "butt")
    s.cizgi(d, 6.5, KIRMIZI)


# ── Genel uygulama simgesi (simgesi bulunamayan uygulamalar; Windows ön izlemesi) ──
@simge("uygulama")
def _(s):
    s.zemin("#9A9DA6", "#737680")
    r = (BEYAZ, "#B9BBC3")
    s.dolgu(kutu(22, 31, 84, 66, 10), r)
    s.dolgu(kutu(28, 48, 72, 43, 5), ZEMIN)
    s.dolgu(daire(33, 39.5, 3) + daire(43, 39.5, 3) + daire(53, 39.5, 3), ZEMIN)


def dosya_yolu(ad, koyu):
    if koyu:
        return os.path.join(KOYU_DIZIN, ad + ".svg")
    return os.path.join(KOK, "genel", ad + ".svg") if ad == "uygulama" else os.path.join(ACIK_DIZIN, ad + ".svg")


def ciz(ad, koyu):
    s = Simge(koyu)
    SIMGELER[ad](s)
    return s.svg()


def hepsini_uret():
    os.makedirs(ACIK_DIZIN, exist_ok=True)
    os.makedirs(KOYU_DIZIN, exist_ok=True)
    for ad in SIMGELER:
        for koyu in (False, True):
            with open(dosya_yolu(ad, koyu), "w", encoding="utf-8", newline="\n") as f:
                f.write(ciz(ad, koyu))


if __name__ == "__main__":
    hepsini_uret()
    print(f"{len(SIMGELER)} simge üretildi (açık + koyu)")
