"""Angora uygulama simgeleri (SVG). Çalıştır: python3 uret.py  → scalable/apps/angora-*.svg (+ genel/uygulama.svg)

Dil: macOS (Big Sur → Sequoia) kuralları, kendi silüetlerimizle. Eski Apple + Fluent karışımı: uret_eski.py.
- Biçim: sürekli eğrilikli "squircle" (süperelips, n = 5) — basit yuvarlak köşe değil. 1024'lük ızgarada 824'lük
  içerik alanı oranı: 128 px tuvalde 103 px; kenarda simgenin kendi yumuşak alt gölgesine yer kalır.
- Işık hep üstten: zeminler ve nesneler yukarıdan aşağı hafifçe koyulaşan düz/yarı düz degrade; çapraz Fluent
  degradesi, yarı saydam "akrilik" katmanlar, parlama şeritleri ve renkli ışıma yok.
- Nesneler cisim gibi ama sade: altlarında tek, yumuşak, aşağı düşen gölge. Bazı simgelerde nesne zeminin içinde
  durur (Dosyalar, Müzik…), bazılarında nesnenin kendisi zemindir (Takvim).
- Küçük boyut: 16/32 px'te okunabilsin diye ince süs yok; ana silüet kalın ve tek parça.
Tavşan kulağı imzası yalnızca Ayarlar'ın dişlisinde."""
import math
import os
import re

KOK = os.path.dirname(os.path.abspath(__file__))
HEDEF = os.path.join(KOK, "scalable", "apps")
os.makedirs(HEDEF, exist_ok=True)

# Nesneler eski 8..120 (112 px) ızgarasında çizilir; bütün simge 103/112 oranında küçültülür (824/1024).
OLCEK = 103 / 112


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


def bant(y0, ust=True):
    """Squircle'ın y0 çizgisinin üstünde (ust) ya da altında kalan parçası: zemini dolduran başlık şeridi için."""
    p = _superelips()
    ic = (lambda q: q[1] <= y0) if ust else (lambda q: q[1] >= y0)
    cikti = []
    for i in range(len(p)):
        a, b = p[i - 1], p[i]
        if ic(b):
            if not ic(a):
                t = (y0 - a[1]) / (b[1] - a[1])
                cikti.append((a[0] + t * (b[0] - a[0]), y0))
            cikti.append(b)
        elif ic(a):
            t = (y0 - a[1]) / (b[1] - a[1])
            cikti.append((a[0] + t * (b[0] - a[0]), y0))
    return _yol(cikti)


# ── Yardımcılar ────────────────────────────────────────────────────
_TANIM = []     # o anki simgenin <defs> içeriği


def dk(k, a, b, y1="0", y2="1"):
    """Üstten ışık alan dikey degrade (üst açık → alt koyu)."""
    _TANIM.append(f'<linearGradient id="{k}" x1="0" y1="{y1}" x2="0" y2="{y2}">'
                  f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>')
    return f"url(#{k})"


def rg(k, a, b, cx="0.4", cy="0.3", r="0.8"):
    _TANIM.append(f'<radialGradient id="{k}" cx="{cx}" cy="{cy}" r="{r}">'
                  f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></radialGradient>')
    return f"url(#{k})"


_SAYAC = [0]


def cisim(ic, renk="#000000", dy=3.0, bulanik=2.6, op=0.28):
    """Nesne + altında tek yumuşak gölge. Qt'nin SVG çizicisi feDropShadow/feOffset zincirini desteklemez,
    feGaussianBlur'u destekler: gölge, nesnenin gölge rengine boyanmış, aşağı kaydırılmış bulanık kopyası."""
    _SAYAC[0] += 1
    f = f"b{_SAYAC[0]}"
    _TANIM.append(f'<filter id="{f}" x="-30%" y="-30%" width="160%" height="170%"><feGaussianBlur stdDeviation="{bulanik}"/></filter>')
    kopya = re.sub(r'(fill|stroke)="(?!none)[^"]*"', lambda m: f'{m.group(1)}="{renk}"', ic)
    kopya = re.sub(r'(fill|stroke)-opacity="[^"]*"', "", kopya)
    return f'<g transform="translate(0 {dy})" opacity="{op}" filter="url(#{f})">{kopya}</g>{ic}'


def yaz(ad, ust, alt, govde, acik=False, yol=None):
    """ust/alt: zemin degradesi. acik: açık zeminli simge (açık masaüstünde kaybolmasın diye ince kenar)."""
    tanim = "".join(_TANIM)
    _TANIM.clear()
    _SAYAC[0] = 0
    kenar = ('<path d="{sq}" fill="none" stroke="#000000" stroke-opacity="0.10" stroke-width="0.7"/>' if acik else
             '<path d="{sq}" fill="none" stroke="url(#_ik)" stroke-width="1.1"/>').format(sq=SQ)
    s = f'''<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
  <defs>
    <linearGradient id="_z" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{ust}"/><stop offset="1" stop-color="{alt}"/></linearGradient>
    <linearGradient id="_ik" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.28"/><stop offset="0.18" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>
    <filter id="_g" x="-20%" y="-20%" width="140%" height="150%"><feGaussianBlur stdDeviation="1.8"/></filter>
    {tanim}
  </defs>
  <g transform="translate(64 64) scale({OLCEK:.5f}) translate(-64 -64)">
    <path d="{SQ}" transform="translate(0 2.2)" fill="#000000" opacity="0.30" filter="url(#_g)"/>
    <path d="{SQ}" fill="url(#_z)"/>
    {govde}
    {kenar}
  </g>
</svg>
'''
    with open(yol or os.path.join(HEDEF, ad + ".svg"), "w", encoding="utf-8", newline="\n") as f:
        f.write(s)


def disli(cx, cy, r1, r2, n, dn=0.0, d=0.09):
    p = []
    for i in range(n * 2):
        a = i * math.pi / n - math.pi / 2 + dn
        r = r1 if i % 2 == 0 else r2
        for e in (-d * 12 / n, d * 12 / n):
            p.append(f"{cx + r * math.cos(a + e):.2f},{cy + r * math.sin(a + e):.2f}")
    return " ".join(p)


# ── Dosyalar: gök mavisi; beyaz klasör, üzerinde gülümseme ──
yaz("angora-dosyalar", "#62C3FF", "#1673EC",
    cisim(f'''<path d="M22 44 a9 9 0 0 1 9 -9 h19 a7 7 0 0 1 5.4 2.6 l4.2 5.4 h38.4 a9 9 0 0 1 9 9 v6 H22 Z" fill="{dk("dk", "#D9EEFF", "#B4D8FF")}"/>
    <rect x="22" y="50" width="84" height="54" rx="11" fill="{dk("dn", "#FFFFFF", "#E2EFFF")}"/>''', "#06328A", op=0.32)
    + '''
    <circle cx="51" cy="73" r="5" fill="#1673EC"/><circle cx="77" cy="73" r="5" fill="#1673EC"/>
    <path d="M51.5 85 q12.5 9.5 25 0" fill="none" stroke="#1673EC" stroke-width="5" stroke-linecap="round"/>''')

# ── Sistem Ayarları: gri; tek parça metal dişli, göbekte tavşan kulağı imzası ──
yaz("angora-ayarlar", "#A7ACB4", "#5F646C",
    cisim(f'''<polygon points="{disli(64, 64, 45, 36.5, 12)}" fill="{dk("am", "#FFFFFF", "#BFC3CA")}"/>
    <circle cx="64" cy="64" r="28" fill="{dk("ac", "#3E4249", "#24272C")}"/>
    <polygon points="{disli(64, 64, 24, 19, 9, 0.17, 0.11)}" fill="{dk("ak", "#ECEEF2", "#A9AEB6")}"/>''', "#1B1D21", op=0.35)
    + '''
    <circle cx="64" cy="64" r="13" fill="#3B3F46"/>
    <ellipse cx="60" cy="60.5" rx="2.8" ry="6.8" transform="rotate(-14 60 60.5)" fill="#F4F5F7"/>
    <ellipse cx="68" cy="60.5" rx="2.8" ry="6.8" transform="rotate(14 68 60.5)" fill="#F4F5F7"/>
    <circle cx="64" cy="68" r="4.4" fill="#F4F5F7"/>''')

# ── Mağaza: zümrüt yeşili; beyaz alışveriş çantası, üzerinde yeşil yıldız ──
yaz("angora-magaza", "#5BE08C", "#0F9C4C",
    '''<path d="M47 54 v-9 a17 17 0 0 1 34 0 v9" fill="none" stroke="#FFFFFF" stroke-width="6" stroke-linecap="round"/>'''
    + cisim(f'''<path d="M29 50 h70 l-5.2 47.5 a8 8 0 0 1 -8 7 H42.2 a8 8 0 0 1 -8 -7 Z" fill="{dk("mc", "#FFFFFF", "#DDF5E6")}"/>''', "#03602C", op=0.32)
    + f'''
    <circle cx="47" cy="59" r="3.4" fill="#0F9C4C"/><circle cx="81" cy="59" r="3.4" fill="#0F9C4C"/>
    <path d="M64 67 l4.7 9.6 10.6 1.4 -7.7 7.3 2 10.4 -9.6 -5.2 -9.6 5.2 2 -10.4 -7.7 -7.3 10.6 -1.4 Z" fill="{dk("ms", "#3FD97E", "#0E9447")}" stroke="{dk("ms2", "#3FD97E", "#0E9447")}" stroke-width="2" stroke-linejoin="round"/>''')

# ── AngoraOS'u Yükle: gece laciverti; gümüş disk, üstünde aşağı bakan ok ──
yaz("angora-kurulum", "#3D4677", "#121530",
    cisim(f'''<rect x="23" y="72" width="82" height="31" rx="10" fill="{dk("kd", "#FFFFFF", "#AEB5CB")}"/>''', "#000000", op=0.45)
    + f'''
    <rect x="34" y="86" width="36" height="4.5" rx="2.25" fill="#7E869F"/>
    <circle cx="92" cy="88" r="4" fill="#30D158"/>'''
    + cisim(f'''<path d="M64 22 v34 M46 42 l18 18 l18 -18" fill="none" stroke="{dk("ko", "#9BF0FF", "#3D8BFF")}" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>''', "#000000", dy=2.4, bulanik=2, op=0.4))

# ── Emoji ve Simgeler: açık zemin; hacimli sarı yüz, köşede kalp ──
yaz("angora-emoji", "#FFFFFF", "#E4E4EA",
    cisim(f'''<circle cx="62" cy="67" r="39" fill="{rg("ey", "#FFE986", "#F7A400", "0.4", "0.28", "0.85")}"/>''', "#7A5410", op=0.30)
    + f'''
    <ellipse cx="49" cy="60" rx="5.4" ry="8" fill="#5A3A0A"/><ellipse cx="75" cy="60" rx="5.4" ry="8" fill="#5A3A0A"/>
    <path d="M41 75 q21 24 42 0 Z" fill="#5A3A0A" stroke="#5A3A0A" stroke-width="2" stroke-linejoin="round"/>
    <path d="M48 79 q14 8 28 0" fill="none" stroke="#FFFFFF" stroke-width="3.4" stroke-linecap="round"/>'''
    + cisim(f'''<path d="M99 27 c4.8 -7 15 -3.2 13.7 4.7 c-1.1 6.9 -13.7 13.7 -13.7 13.7 s-12.6 -6.8 -13.7 -13.7 c-1.3 -7.9 8.9 -11.7 13.7 -4.7 Z" fill="{dk("ek", "#FF6D8C", "#E5194F")}"/>''', "#7A0A25", dy=2, bulanik=1.6, op=0.3),
    acik=True)

# ── Kurulum Yardımcısı: gün batımı; beyaz "merhaba" el yazısı ──
yaz("angora-yardimci", "#FFA36E", "#E3336A",
    cisim('''<path d="M24 78 c8 -32 19 -32 15 -7 c-3 19 6 19 12 4 c6 -15 13 -15 13 0 c0 13 8 13 14 -2 c5 -12 13 -10 13 2 c0 8 5 10 11 4" fill="none" stroke="#FFFFFF" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>''', "#7A0A37", dy=2.6, bulanik=2, op=0.35))

# ── Memoji Stüdyosu: pembe-mor; hacimli yüz ve saç ──
yaz("angora-memoji", "#F98ED0", "#9358F0",
    cisim(f'''<path d="M29 70 C23 33 105 33 99 70 L99 93 C89 105 39 105 29 93 Z" fill="{dk("mjs", "#5E4433", "#2E1F14")}"/>
    <ellipse cx="64" cy="70" rx="29.5" ry="32.5" fill="{rg("mjc", "#FFE3CC", "#E7AE89", "0.42", "0.35", "0.75")}"/>
    <path d="M34.5 62 C35.5 37 92.5 33 94.5 60 C80 50 62 46 50 39.5 C46 50 40 56 34.5 62 Z" fill="{dk("mjt", "#5E4433", "#3A281B")}"/>''', "#3D1580", op=0.32)
    + '''
    <ellipse cx="53" cy="70" rx="4.4" ry="5.6" fill="#2A1C14"/><ellipse cx="75" cy="70" rx="4.4" ry="5.6" fill="#2A1C14"/>
    <ellipse cx="45.5" cy="82" rx="6" ry="4" fill="#F06E6E" fill-opacity="0.35"/><ellipse cx="82.5" cy="82" rx="6" ry="4" fill="#F06E6E" fill-opacity="0.35"/>
    <path d="M55 86 q9 8 18 0" fill="none" stroke="#BC5656" stroke-width="3.8" stroke-linecap="round"/>''')

# ── Görev Yöneticisi: koyu grafit; içte siyah ekran ve yeşil nabız çizgisi ──
yaz("angora-gorev", "#3A3A3E", "#151517",
    f'''<rect x="20" y="26" width="88" height="80" rx="13" fill="#060607"/>
    <path d="M22 46 h84 M22 66 h84 M22 86 h84 M42 28 v76 M64 28 v76 M86 28 v76" stroke="#FFFFFF" stroke-opacity="0.08" stroke-width="1.6"/>
    <path d="M22 82 L40 82 L48 58 L58 96 L68 44 L77 78 L84 70 L106 70 L106 104 L22 104 Z" fill="{dk("gf", "#2FD157", "#060607", "0.35", "1")}" fill-opacity="0.5"/>
    <path d="M22 82 L40 82 L48 58 L58 96 L68 44 L77 78 L84 70 L106 70" fill="none" stroke="{dk("gc", "#7DF59A", "#2FD157")}" stroke-width="5.5" stroke-linecap="round" stroke-linejoin="round"/>''')

# ── Yedekleme: deniz yeşili; geri saran ok halkası, beyaz saat kadranı ──
yaz("angora-yedek", "#5DE2D2", "#0B8B88",
    cisim(f'''<path d="M64 29 a35 35 0 1 1 -33.3 24.2" fill="none" stroke="#FFFFFF" stroke-width="7.5" stroke-linecap="round"/>
    <path d="M37.5 39 L21 49 L35.5 59 Z" fill="#FFFFFF" stroke="#FFFFFF" stroke-width="3.5" stroke-linejoin="round"/>
    <circle cx="64" cy="64" r="24" fill="{dk("bk", "#FFFFFF", "#D6F4F0")}"/>''', "#03424A", op=0.32)
    + '''
    <path d="M64 49 v16 l10.5 6.5" fill="none" stroke="#08707A" stroke-width="5.2" stroke-linecap="round" stroke-linejoin="round"/>''')

# ── Ekran Alıntısı: gümüş; koyu seçim köşeleri, ortada kırmızı kayıt düğmesi ──
yaz("angora-ekran", "#FAFAFC", "#D5D6DC",
    cisim(f'''<path d="M26 51 v-11 a10 10 0 0 1 10 -10 h13 M79 30 h13 a10 10 0 0 1 10 10 v11 M102 77 v11 a10 10 0 0 1 -10 10 h-13 M49 98 h-13 a10 10 0 0 1 -10 -10 v-11"
          fill="none" stroke="{dk("sc", "#4A4A50", "#1C1C1F")}" stroke-width="8.5" stroke-linecap="round" stroke-linejoin="round"/>''', "#000000", dy=2, bulanik=1.6, op=0.22)
    + cisim('''<circle cx="64" cy="64" r="19" fill="#FFFFFF"/>''', "#000000", dy=2.4, bulanik=2.2, op=0.28)
    + f'''
    <circle cx="64" cy="64" r="12.5" fill="{dk("sk", "#FF6A5E", "#D8143C")}"/>''', acik=True)

# ── Müzik: kırmızı-pembe; beyaz çift nota ──
yaz("angora-muzik", "#FF6F8C", "#EC2448",
    cisim(f'''<g fill="{dk("mzn", "#FFFFFF", "#FFE0E6")}">
    <path d="M45 39 L97 29 V44 L45 54 Z"/>
    <rect x="45" y="45" width="8" height="49" rx="4"/>
    <rect x="89" y="35" width="8" height="49" rx="4"/>
    <ellipse cx="40" cy="94" rx="14.5" ry="11" transform="rotate(-18 40 94)"/>
    <ellipse cx="84" cy="84" rx="14.5" ry="11" transform="rotate(-18 84 84)"/></g>''', "#7A0A1C", op=0.32))

# ── Ev: turuncu; beyaz ev, kapı ve sıcak ışıklı pencere ──
yaz("angora-ev", "#FFB547", "#FF7300",
    cisim(f'''<path d="M33 62 V96 a9 9 0 0 0 9 9 h44 a9 9 0 0 0 9 -9 V62 Z" fill="{dk("hd", "#FFF6EA", "#FFE2C2")}"/>
    <path d="M64 22 L109 59 a6.5 6.5 0 0 1 -4.2 11.5 H23.2 a6.5 6.5 0 0 1 -4.2 -11.5 Z" fill="{dk("hc", "#FFFFFF", "#FFF1E0")}"/>''', "#7A3300", op=0.32)
    + f'''
    <rect x="53" y="79" width="19" height="26" rx="5.5" fill="{dk("hk", "#FF9A2E", "#FF7300")}"/>
    <rect x="78" y="76" width="13" height="13" rx="3.5" fill="#FFD23A"/>''')

# ── Uzak Masaüstü: çivit; beyaz ekran, içinde koyu masaüstü ve imleç ──
yaz("angora-uzak", "#8C87FF", "#4A3BD6",
    cisim(f'''<rect x="17" y="30" width="94" height="62" rx="11" fill="{dk("ue", "#FFFFFF", "#E6E6EE")}"/>
    <path d="M54 92 h20 l3.5 9 h-27 Z" fill="#DADAE4"/>
    <rect x="40" y="99" width="48" height="7" rx="3.5" fill="#FFFFFF"/>''', "#1E1466", op=0.32)
    + f'''
    <rect x="24" y="37" width="80" height="48" rx="5.5" fill="{dk("un", "#34497C", "#141B36")}"/>'''
    + cisim('''<path d="M63 47 L63 75 L70.5 67.5 L76 79 L81.5 76.5 L76 65.5 L86.5 65.5 Z" fill="#FFFFFF" stroke="#141B36" stroke-width="1.6" stroke-linejoin="round"/>''', "#000000", dy=1.6, bulanik=1.2, op=0.4))

# ── NitroDrop: gece mavisi; yayılan halkalar, beyaz kâğıt uçak ──
yaz("angora-nitrodrop", "#3B8CFF", "#0B2E9A",
    '''<circle cx="64" cy="66" r="44" fill="none" stroke="#FFFFFF" stroke-opacity="0.13" stroke-width="3.5"/>
    <circle cx="64" cy="66" r="31" fill="none" stroke="#FFFFFF" stroke-opacity="0.24" stroke-width="3.5"/>'''
    + cisim(f'''<path d="M36 66 L94 39 L81 95 L66 78 Z" fill="{dk("nu", "#FFFFFF", "#D5E3FF")}"/>
    <path d="M66 78 L94 39 L59.5 71.5 Z" fill="#B3CCFF"/>
    <path d="M59.5 71.5 L66 78 L61.5 91 Z" fill="#8DAFFF"/>''', "#020A3A", op=0.38))

# ── Launchpad: açık gümüş; renkli karolardan ızgara ──
_lp = [("#FF7A70", "#FF3B30"), ("#FFD66B", "#FF9F0A"), ("#6BE38C", "#28C04E"),
       ("#6BC6FF", "#0A7DF0"), ("#C9CAD3", "#8E8E99"), ("#FF7ACB", "#FF2D8F"),
       ("#AE95FF", "#7451F5"), ("#6BEDE0", "#00BFB3"), ("#FFA690", "#FF6640")]
_karo = "".join(f'<rect x="{29 + (i % 3) * 25.5}" y="{29 + (i // 3) * 25.5}" width="19" height="19" rx="5.5" fill="{dk(f"lk{i}", a, b)}"/>'
                for i, (a, b) in enumerate(_lp))
yaz("angora-launchpad", "#FFFFFF", "#DCDDE3", cisim(_karo, "#20202A", dy=1.6, bulanik=1.4, op=0.22), acik=True)

# ── Kişiler: kum rengi; kahverengi kapaklı rehber, sayfada kişi silüeti ──
yaz("angora-kisiler", "#EBD2AF", "#AD7B4B",
    cisim(f'''<rect x="25" y="21" width="72" height="86" rx="11" fill="{dk("kik", "#A9744A", "#6B4224")}"/>
    <rect x="36" y="21" width="61" height="86" rx="9" fill="{dk("kis", "#FFFFFF", "#F0E5D7")}"/>
    <rect x="97" y="32" width="8" height="15" rx="3" fill="#FF9F0A"/><rect x="97" y="51" width="8" height="15" rx="3" fill="#30D158"/>
    <rect x="97" y="70" width="8" height="15" rx="3" fill="#0A84FF"/>''', "#4A2C14", op=0.32)
    + f'''
    <circle cx="66.5" cy="53" r="13.5" fill="{dk("kib", "#C9AE90", "#A3815F")}"/>
    <path d="M43.5 94 c2 -15 11.5 -21 23 -21 s21 6 23 21 Z" fill="{dk("kib2", "#C9AE90", "#A3815F")}"/>''')

# ── Mesajlar: açık zemin; yeşil konuşma balonu, içinde üç nokta ──
yaz("angora-mesajlar", "#FFFFFF", "#E3E8E5",
    cisim(f'''<path d="M64 31 c25 0 44 14 44 32 s-19 32 -44 32 c-5.4 0 -10.6 -.7 -15.2 -2 l-17.3 8.6 4.8 -14.6 C26 80 20 72 20 63 c0 -18 19 -32 44 -32 Z" fill="{dk("msy", "#6FE68C", "#17B24F")}"/>''', "#0A4A20", op=0.30)
    + '''
    <circle cx="48" cy="63" r="5.4" fill="#FFFFFF"/><circle cx="64" cy="63" r="5.4" fill="#FFFFFF"/><circle cx="80" cy="63" r="5.4" fill="#FFFFFF"/>''',
    acik=True)

# ── Anahtar Zinciri: altın; gümüş anahtar ──
yaz("angora-anahtar", "#FCD96E", "#D19812",
    cisim(f'''<circle cx="46" cy="49" r="23" fill="{dk("azk", "#FFFFFF", "#C4C8D1")}"/>
    <path d="M58 61 L99 102 l-6.5 6.5 -6 -6 -5.5 5.5 -6.5 -6.5 5.5 -5.5 -5 -5 -5.5 5.5 -6.5 -6.5 5.5 -5.5 -6 -6 Z" fill="{dk("azb", "#FAFAFC", "#B5BAC5")}"/>''', "#5A3D00", op=0.35)
    + '''
    <circle cx="46" cy="49" r="9.5" fill="#C08A0C"/>''')

# ── Takvim: beyaz sayfa zemini doldurur; kırmızı başlık, ızgarada vurgulu gün (sabit tarih yazılmaz) ──
_gun = "".join(f'<circle cx="{33 + c * 15.5}" cy="{62 + r * 15}" r="4.2"/>'
               for r in range(3) for c in range(5) if not (r == 2 and c > 2) and not (r == 1 and c == 2))
yaz("angora-takvim", "#FFFFFF", "#ECECF0",
    f'''<path d="{bant(45)}" fill="{dk("tkb", "#FF6A5C", "#E8261C", "0", "0.4")}"/>
    <g fill="#B9B9C4">{_gun}</g>
    <circle cx="64" cy="77" r="9" fill="#E8352A"/>''', acik=True)

# ── Hatırlatıcılar: limon yeşili; beyaz kart üzerinde renkli noktalı liste ──
yaz("angora-hatirlatici", "#DDF77E", "#86C21C",
    cisim(f'''<rect x="23" y="24" width="82" height="82" rx="15" fill="{dk("hts", "#FFFFFF", "#ECEDF3")}"/>''', "#2E5200", op=0.32)
    + '''
    <circle cx="42" cy="46" r="7.5" fill="#FF9F0A"/><circle cx="42" cy="65" r="7.5" fill="#0A84FF"/><circle cx="42" cy="84" r="7.5" fill="#FF453A"/>
    <path d="M57 46 h33 M57 65 h27 M57 84 h31" stroke="#B9B8CC" stroke-width="5.5" stroke-linecap="round"/>''')

# ── Notlar: krem zemin; sarı şeritli not kâğıdı ve kurşun kalem ──
yaz("angora-notlar", "#FFF9E6", "#EEDDAE",
    cisim(f'''<rect x="23" y="23" width="78" height="85" rx="13" fill="{dk("nts", "#FFFFFF", "#F3EEE1")}"/>''', "#6A4C08", op=0.28)
    + f'''
    <path d="M36 23 h52 a13 13 0 0 1 13 13 v8 H23 v-8 a13 13 0 0 1 13 -13 Z" fill="{dk("ntb", "#FFE36A", "#F6BE0F")}"/>
    <path d="M35 60 h54 M35 74 h54 M35 88 h30" stroke="#D8D1BE" stroke-width="5" stroke-linecap="round"/>'''
    + cisim(f'''<g transform="rotate(40 92 82)">
    <rect x="85.5" y="53" width="13" height="41" rx="3" fill="{dk("ntk", "#FFB648", "#EA8A0C")}"/>
    <path d="M85.5 94 h13 l-6.5 12 Z" fill="#F3D9AE"/><path d="M90 102.3 L92 106 L94 102.3 Z" fill="#4A3A22"/>
    <rect x="85.5" y="49" width="13" height="7" rx="2" fill="#C9CDD6"/></g>''', "#5A3A00", dy=2, bulanik=1.6, op=0.3),
    acik=True)

# ── Metin Düzenleyici: açık gri; köşesi kıvrık beyaz sayfa, mavi "A" harfi ve satırlar ──
yaz("angora-metin", "#F4F6FA", "#CED4DF",
    cisim(f'''<path d="M33 20 h44 l21 21 v58 a9 9 0 0 1 -9 9 H33 a9 9 0 0 1 -9 -9 V29 a9 9 0 0 1 9 -9 Z" fill="{dk("mts", "#FFFFFF", "#EEF1F6")}"/>''', "#1B2540", op=0.28)
    + f'''
    <path d="M77 20 v14 a7 7 0 0 0 7 7 h14 Z" fill="#D5DBE6"/>
    <path d="M37 84 L52 44 L67 84 M42.5 71 H61.5" fill="none" stroke="{dk("mta", "#4D9BFF", "#1B63E8")}" stroke-width="7.5" stroke-linecap="round" stroke-linejoin="round"/>
    <path d="M75 58 h12 M75 71 h12 M37 96 h50" stroke="#C3CAD6" stroke-width="5" stroke-linecap="round"/>''', acik=True)

# ── Performans: gece grafiti; yeşilden kırmızıya renklenen hız göstergesi yayı, beyaz ibre ──
_TANIM.append('<linearGradient id="pfy" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#30D158"/>'
              '<stop offset="0.55" stop-color="#FFD60A"/><stop offset="1" stop-color="#FF453A"/></linearGradient>')
yaz("angora-performans", "#33333B", "#0D0D11",
    '''<path d="M38.54 95.46 A36 36 0 1 1 89.46 95.46" fill="none" stroke="#FFFFFF" stroke-opacity="0.10" stroke-width="11" stroke-linecap="round"/>'''
    + cisim('''<path d="M38.54 95.46 A36 36 0 1 1 89.46 95.46" fill="none" stroke="url(#pfy)" stroke-width="11" stroke-linecap="round"/>''', "#000000", dy=2, bulanik=2, op=0.45)
    + cisim('''<path d="M64 70 L82.5 44" fill="none" stroke="#FFFFFF" stroke-width="6.5" stroke-linecap="round"/>
    <circle cx="64" cy="70" r="8" fill="#FFFFFF"/>''', "#000000", dy=2.2, bulanik=1.8, op=0.45)
    + '''
    <circle cx="64" cy="70" r="3.2" fill="#1A1A20"/>''')

# ── Fotoğraflar: beyaz zemin; sekiz renkli taç yaprağından çiçek (yapraklar üst üste binince renkler karışır) ──
_YAPRAK = ["#FF9F0A", "#FFD60A", "#8CD94A", "#30C7A8", "#2FA8F5", "#5B6CF0", "#B35BE6", "#FF4F6E"]
yaz("angora-fotograflar", "#FFFFFF", "#EEEEF2",
    cisim("".join(f'<ellipse cx="64" cy="41" rx="12.5" ry="23" transform="rotate({i * 45} 64 64)" fill="{r}" fill-opacity="0.82"/>'
                  for i, r in enumerate(_YAPRAK)), "#3A2A5A", dy=1.6, bulanik=2.0, op=0.18),
    acik=True)

# ── Genel uygulama simgesi (simgesi bulunamayan uygulamalar; Windows ön izlemesi) ──
yaz("uygulama", "#A3A3AA", "#6A6A72",
    cisim('''<g fill="#FFFFFF"><rect x="36" y="36" width="24" height="24" rx="7"/><rect x="68" y="36" width="24" height="24" rx="7"/>
    <rect x="36" y="68" width="24" height="24" rx="7"/><rect x="68" y="68" width="24" height="24" rx="7"/></g>''', "#202024", dy=1.8, bulanik=1.6, op=0.3),
    yol=os.path.join(KOK, "genel", "uygulama.svg"))

print("simgeler üretildi:", sorted(os.listdir(HEDEF)))
