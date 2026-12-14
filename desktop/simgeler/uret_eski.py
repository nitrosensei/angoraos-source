"""Angora uygulama simgeleri (SVG). Çalıştır: python3 uret.py  → scalable/apps/angora-*.svg

Dil: Apple + Windows 11 karışımı.
- Apple'dan: 112 px yumuşak kare (rx 26), derinlikli zemin, üstte parlama, ince ışık kenarı, cisim gibi duran nesneler.
- Windows 11 (Fluent) dan: katmanlı nesneler — arkada yarı saydam "akrilik" katman, önde çapraz degradeli ana
  nesne; zemin renginde (siyah değil) yumuşak gölge; ışık sol üstten gelir, nesnelerin sol üst kenarında parlama.
Her uygulamanın kendine ait renk ailesi ve silüeti var; aynı renk iki kez kullanılmaz, zeminler açık / koyu /
renkli diye karışır. Tavşan kulağı imzası yalnızca Ayarlar'ın dişlisinde."""
import math
import os

HEDEF = os.path.join(os.path.dirname(os.path.abspath(__file__)), "scalable", "apps")
os.makedirs(HEDEF, exist_ok=True)


def zemin(r1, r2, r3, k, golge="#000000", acik=False):
    """Üç duraklı çapraz degrade zemin + sol üst ışık + alt koyulaşma + ışık kenarı.
    golge: nesne gölgelerinin rengi (zeminin koyu tonu: Fluent'teki renkli gölge)."""
    kenar = "#000000"
    ko = 0.10 if acik else 0.22
    _GOLGE.update(renk=golge, acik=acik)
    return f'''<defs>
    <linearGradient id="{k}z" x1="0.15" y1="0" x2="0.85" y2="1"><stop offset="0" stop-color="{r1}"/><stop offset="0.55" stop-color="{r2}"/><stop offset="1" stop-color="{r3}"/></linearGradient>
    <radialGradient id="{k}i" cx="0.28" cy="0.12" r="0.75"><stop offset="0" stop-color="#FFFFFF" stop-opacity="{0.0 if acik else 0.30}"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>
    <linearGradient id="{k}a" x1="0" y1="0" x2="0" y2="1"><stop offset="0.6" stop-color="#000000" stop-opacity="0"/><stop offset="1" stop-color="#000000" stop-opacity="{0.04 if acik else 0.16}"/></linearGradient>
    <linearGradient id="{k}r" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="{0.9 if acik else 0.45}"/><stop offset="0.25" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>
    <filter id="{k}s" x="-40%" y="-40%" width="180%" height="190%"><feGaussianBlur stdDeviation="3.6"/></filter>
    <filter id="{k}t" x="-40%" y="-40%" width="180%" height="190%"><feGaussianBlur stdDeviation="1.4"/></filter>
    <filter id="{k}b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="4"/></filter>
  </defs>
  <rect x="8" y="8" width="112" height="112" rx="26" fill="url(#{k}z)"/>
  <rect x="8" y="8" width="112" height="112" rx="26" fill="url(#{k}i)"/>
  <rect x="8" y="8" width="112" height="112" rx="26" fill="url(#{k}a)"/>
  <rect x="8.75" y="8.75" width="110.5" height="110.5" rx="25.25" fill="none" stroke="url(#{k}r)" stroke-width="1.5"/>
  <rect x="8.5" y="8.5" width="111" height="111" rx="25.5" fill="none" stroke="{kenar}" stroke-opacity="{ko}"/>'''


def dg(k, a, b, x1="0.1", y1="0", x2="0.9", y2="1"):
    """Fluent tarzı çapraz nesne degradesi (sol üst açık → sağ alt koyu)."""
    return (f'<defs><linearGradient id="{k}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">'
            f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient></defs>')


def rg(k, a, b, cx="0.35", cy="0.3", r="0.8"):
    return (f'<defs><radialGradient id="{k}" cx="{cx}" cy="{cy}" r="{r}">'
            f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></radialGradient></defs>')


def parlama(k):
    """Nesnenin üst yarısına binen yumuşak parlama (Apple cam etkisi)."""
    return (f'<defs><linearGradient id="{k}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.55"/>'
            f'<stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient></defs>')


_GOLGE = {"renk": "#000000", "acik": False}


def _golgele(govde):
    """<g filter="url(#Xg)">…</g> (büyük gölge) ve url(#Xh) (küçük gölge) gruplarının altına gölge kopyası çizer.
    Qt'nin SVG çizicisi feDropShadow / feOffset zincirini desteklemiyor, yalnızca feGaussianBlur'u destekliyor:
    o yüzden gölge, nesnenin gölge rengine boyanmış, aşağı kaydırılmış ve bulanıklaştırılmış kopyası."""
    import re
    renk, acik = _GOLGE["renk"], _GOLGE["acik"]

    def degistir(m):
        k, tur, ek, ic = m.group(1), m.group(2), m.group(3), m.group(4)
        kopya = re.sub(r'(fill|stroke)="(?!none)[^"]*"', lambda a: f'{a.group(1)}="{renk}"', ic)
        kopya = re.sub(r'(fill|stroke)-opacity="[^"]*"', "", kopya)
        ek_k = re.sub(r'fill="[^"]*"', f'fill="{renk}"', ek)
        if tur == "g":
            dy, op, f = 4.5, (0.40 if acik else 0.60), "s"
        else:
            dy, op, f = 2, (0.30 if acik else 0.45), "t"
        return (f'<g transform="translate(0 {dy})" opacity="{op}" filter="url(#{k}{f})"{ek_k}>{kopya}</g>'
                f'<g{ek}>{ic}</g>')
    return re.sub(r'<g filter="url\(#(\w+?)([gh])\)"([^>]*)>(.*?)</g>', degistir, govde, flags=re.S)


def yaz(ad, govde):
    govde = _golgele(govde)
    with open(os.path.join(HEDEF, ad + ".svg"), "w", encoding="utf-8", newline="\n") as f:
        f.write('<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">\n  ' + govde + "\n</svg>\n")


# ── Dosyalar: gök mavisi; arkada akrilik kağıtlar, önde gülümseyen klasör ──
yaz("angora-dosyalar", zemin("#7FDBFF", "#2F8BFF", "#1659E0", "d", "#0B3A9E")
    + dg("dk", "#9ED4FF", "#5AA9FF") + dg("dn", "#FFFFFF", "#D8ECFF") + parlama("dp") + '''
  <g filter="url(#dg)">
    <path d="M22 40 a8 8 0 0 1 8 -8 h22 a6 6 0 0 1 5 3 l4 6 h37 a8 8 0 0 1 8 8 v8 H22 Z" fill="url(#dk)"/>
    <rect x="50" y="38" width="48" height="30" rx="4" fill="#FFFFFF" fill-opacity="0.6" transform="rotate(-5 74 53)"/>
    <rect x="56" y="41" width="44" height="30" rx="4" fill="#FFFFFF" fill-opacity="0.85" transform="rotate(5 78 56)"/>
    <rect x="22" y="50" width="84" height="54" rx="11" fill="url(#dn)"/>
  </g>
  <rect x="22" y="50" width="84" height="27" rx="11" fill="url(#dp)"/>
  <circle cx="51" cy="74" r="4.4" fill="#1E6BF0"/><circle cx="77" cy="74" r="4.4" fill="#1E6BF0"/>
  <path d="M52.5 85 q11.5 8.5 23 0" fill="none" stroke="#1E6BF0" stroke-width="4.4" stroke-linecap="round"/>''')


# ── Sistem Ayarları: grafit; çift metal dişli, merkezde tavşan kulağı imzası ──
def disli(cx, cy, r1, r2, n, dn=0.0):
    p = []
    for i in range(n * 2):
        a = i * math.pi / n - math.pi / 2 + dn
        r = r1 if i % 2 == 0 else r2
        for d in (-0.09 * 12 / n, 0.09 * 12 / n):
            p.append(f"{cx + r * math.cos(a + d):.2f},{cy + r * math.sin(a + d):.2f}")
    return " ".join(p)


yaz("angora-ayarlar", zemin("#A3A8B1", "#5D626B", "#2E3137", "a", "#111215")
    + dg("am", "#FFFFFF", "#AEB3BC") + dg("ac", "#5E636C", "#2A2D33") + dg("ak", "#E9ECF1", "#9DA2AB") + f'''
  <g filter="url(#ag)">
    <polygon points="{disli(64, 64, 41, 34, 18)}" fill="url(#am)"/>
    <circle cx="64" cy="64" r="29" fill="url(#ac)"/>
    <circle cx="64" cy="64" r="29" fill="none" stroke="#FFFFFF" stroke-opacity="0.18" stroke-width="1.2"/>
    <polygon points="{disli(64, 64, 25, 20, 10, 0.16)}" fill="url(#ak)"/>
    <circle cx="64" cy="64" r="13.5" fill="#3F434A"/>
  </g>
  <path d="M38 40 a36 36 0 0 1 30 -15" fill="none" stroke="#FFFFFF" stroke-opacity="0.7" stroke-width="2" stroke-linecap="round"/>
  <ellipse cx="60" cy="61" rx="2.6" ry="6.5" transform="rotate(-14 60 61)" fill="#F2F4F7"/>
  <ellipse cx="68" cy="61" rx="2.6" ry="6.5" transform="rotate(14 68 61)" fill="#F2F4F7"/>
  <circle cx="64" cy="68" r="4.2" fill="#F2F4F7"/>''')

# ── Mağaza: zümrüt yeşili; arkada akrilik etiket, önde parlak çanta ve yıldız ──
yaz("angora-magaza", zemin("#7CF0A0", "#1DBF63", "#078043", "m", "#035A2E")
    + dg("mc", "#FFFFFF", "#D4F5E1") + dg("ms", "#3EDC7E", "#0A9447") + parlama("mp") + '''
  <g filter="url(#mg)">
    <rect x="66" y="30" width="34" height="24" rx="7" fill="#FFFFFF" fill-opacity="0.35" transform="rotate(14 83 42)"/>
    <path d="M30 50 h68 l-5 47 a8 8 0 0 1 -8 7 H43 a8 8 0 0 1 -8 -7 Z" fill="url(#mc)"/>
  </g>
  <path d="M30 50 h68 l-2.4 22 H32.4 Z" fill="url(#mp)"/>
  <path d="M48 54 v-9 a16 16 0 0 1 32 0 v9" fill="none" stroke="#FFFFFF" stroke-width="5.5" stroke-linecap="round"/>
  <circle cx="48" cy="58" r="3.3" fill="#0A8A43"/><circle cx="80" cy="58" r="3.3" fill="#0A8A43"/>
  <g filter="url(#mh)"><path d="M64 68 l4.4 9.2 10 1.3 -7.3 6.9 1.9 9.9 -9 -4.9 -9 4.9 1.9 -9.9 -7.3 -6.9 10 -1.3 Z" fill="url(#ms)"/></g>''')

# ── AngoraOS'u Yükle: gece laciverti; gümüş disk, parlayan camgöbeği ok ──
yaz("angora-kurulum", zemin("#3B4470", "#1A1E3C", "#0A0B18", "k", "#000000")
    + dg("kd", "#FFFFFF", "#AEB5CB") + dg("ko", "#9BFBFF", "#2D7BFF", "0", "0", "0", "1") + '''
  <g filter="url(#kg)">
    <rect x="24" y="72" width="80" height="30" rx="9" fill="url(#kd)"/>
  </g>
  <rect x="24" y="72" width="80" height="12" rx="9" fill="#FFFFFF" fill-opacity="0.5"/>
  <rect x="34" y="86" width="38" height="4" rx="2" fill="#7E869F"/>
  <circle cx="91" cy="88" r="3.6" fill="#30D158"/><circle cx="91" cy="88" r="7" fill="#30D158" fill-opacity="0.25"/>
  <g filter="url(#kb)" opacity="0.8">
    <path d="M64 22 v34 M47 44 l17 17 l17-17" fill="none" stroke="#3FC8FF" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/>
  </g>
  <path d="M64 22 v34 M47 44 l17 17 l17-17" fill="none" stroke="url(#ko)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>''')

# ── Emoji ve Simgeler: açık zemin; hacimli sarı yüz, degradeli kalp, pırıltı ──
yaz("angora-emoji", zemin("#FFFFFF", "#F4F4F7", "#DADAE2", "e", "#8A6A20", acik=True)
    + rg("ey", "#FFF1A8", "#F59A00", "0.36", "0.28", "0.85") + dg("ek", "#FF6B8B", "#E8174F") + '''
  <g filter="url(#eg)"><circle cx="60" cy="68" r="38" fill="url(#ey)"/></g>
  <ellipse cx="48" cy="44" rx="16" ry="8" transform="rotate(-24 48 44)" fill="#FFFFFF" fill-opacity="0.45"/>
  <ellipse cx="47" cy="61" rx="5" ry="7.5" fill="#5A3A0A"/><ellipse cx="73" cy="61" rx="5" ry="7.5" fill="#5A3A0A"/>
  <circle cx="45.5" cy="58" r="1.6" fill="#FFFFFF"/><circle cx="71.5" cy="58" r="1.6" fill="#FFFFFF"/>
  <path d="M41 76 q19 21 38 0 Z" fill="#5A3A0A"/>
  <path d="M47 79 q13 9 26 0" fill="none" stroke="#FFFFFF" stroke-width="3" stroke-linecap="round"/>
  <g filter="url(#eh)"><path d="M98 28 c4.5-6.5 14-3 12.8 4.4 c-1 6.4-12.8 12.8-12.8 12.8 s-11.8-6.4-12.8-12.8 c-1.2-7.4 8.3-10.9 12.8-4.4 Z" fill="url(#ek)"/></g>
  <path d="M100 98 l2 5 5 2 -5 2 -2 5 -2 -5 -5 -2 5 -2 Z" fill="#FFC21A"/>''')

# ── Kurulum Yardımcısı: gün batımı; parlayan "merhaba" el yazısı ──
yaz("angora-yardimci", zemin("#FFB27A", "#FF5E62", "#B0125B", "y", "#6A0A37")
    + dg("yy", "#FFFFFF", "#FFE0EA", "0", "0", "1", "0") + '''
  <path d="M24 78 c8-32 19-32 15-7 c-3 19 6 19 12 4 c6-15 13-15 13 0 c0 13 8 13 14 -2 c5-12 13-10 13 2 c0 8 5 10 11 4"
        fill="none" stroke="#FFFFFF" stroke-opacity="0.55" stroke-width="12" stroke-linecap="round" stroke-linejoin="round" filter="url(#yb)"/>
  <g filter="url(#yh)">
    <path d="M24 78 c8-32 19-32 15-7 c-3 19 6 19 12 4 c6-15 13-15 13 0 c0 13 8 13 14 -2 c5-12 13-10 13 2 c0 8 5 10 11 4" fill="none" stroke="url(#yy)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>
  </g>''')

# ── Memoji Stüdyosu: pembe-mor; hacimli yüz ve saç ──
yaz("angora-memoji", zemin("#FF8CC6", "#D054F0", "#7A35F0", "mj", "#3D1580")
    + rg("mjc", "#FFE3CC", "#E9B28E", "0.4", "0.35", "0.75") + dg("mjs", "#5A4130", "#2A1C12") + '''
  <g filter="url(#mjg)">
    <path d="M30 70 C24 34 104 34 98 70 L98 92 C88 104 40 104 30 92 Z" fill="url(#mjs)"/>
    <ellipse cx="64" cy="70" rx="29" ry="32" fill="url(#mjc)"/>
    <path d="M35 62 C36 38 92 34 94 60 C80 50 62 46 50 40 C46 50 40 56 35 62 Z" fill="url(#mjs)"/>
  </g>
  <path d="M50 44 C62 40 80 42 88 50" fill="none" stroke="#FFFFFF" stroke-opacity="0.25" stroke-width="3" stroke-linecap="round"/>
  <ellipse cx="53" cy="70" rx="4.2" ry="5.2" fill="#2A1C14"/><ellipse cx="75" cy="70" rx="4.2" ry="5.2" fill="#2A1C14"/>
  <circle cx="51.6" cy="68.2" r="1.5" fill="#FFF"/><circle cx="73.6" cy="68.2" r="1.5" fill="#FFF"/>
  <ellipse cx="46" cy="82" rx="6" ry="4" fill="#F06E6E" fill-opacity="0.38"/><ellipse cx="82" cy="82" rx="6" ry="4" fill="#F06E6E" fill-opacity="0.38"/>
  <path d="M55 86 q9 8 18 0" fill="none" stroke="#C25F5F" stroke-width="3.5" stroke-linecap="round"/>''')

# ── Görev Yöneticisi: siyah; akrilik panel üzerinde parlayan yeşil nabız ──
yaz("angora-gorev", zemin("#3C3C40", "#18181A", "#050506", "g", "#000000") + '''
  <defs>
    <linearGradient id="gf" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#32D74B" stop-opacity="0.55"/><stop offset="1" stop-color="#32D74B" stop-opacity="0"/></linearGradient>
    <linearGradient id="gc" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.10"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0.03"/></linearGradient>
  </defs>
  <rect x="20" y="28" width="88" height="80" rx="12" fill="url(#gc)" stroke="#FFFFFF" stroke-opacity="0.10"/>
  <path d="M24 44 h80 M24 60 h80 M24 76 h80 M24 92 h80 M44 32 v72 M64 32 v72 M84 32 v72" stroke="#FFFFFF" stroke-opacity="0.07" stroke-width="1.5"/>
  <path d="M24 82 L40 82 L48 58 L58 96 L68 46 L77 78 L84 70 L104 70 L104 104 L24 104 Z" fill="url(#gf)"/>
  <path d="M24 82 L40 82 L48 58 L58 96 L68 46 L77 78 L84 70 L104 70" fill="none" stroke="#32D74B" stroke-width="7" stroke-linecap="round" stroke-linejoin="round" filter="url(#gb)" opacity="0.9"/>
  <path d="M24 82 L40 82 L48 58 L58 96 L68 46 L77 78 L84 70 L104 70" fill="none" stroke="#C8FFD2" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="68" cy="46" r="4" fill="#FFFFFF"/>''')

# ── Yedekleme: deniz yeşili; geri saran halka, hacimli saat kadranı ──
yaz("angora-yedek", zemin("#6EF0E0", "#17B8B0", "#07636E", "b", "#03424A")
    + rg("bk", "#FFFFFF", "#CFF3EF", "0.4", "0.3", "0.8") + dg("bw", "#FFFFFF", "#BFF5EE") + '''
  <g filter="url(#bg)">
    <path d="M64 30 a34 34 0 1 1 -32.3 23.5" fill="none" stroke="url(#bw)" stroke-width="7" stroke-linecap="round"/>
    <path d="M37 40 L22 49 L35 58 Z" fill="#FFFFFF" stroke="#FFFFFF" stroke-width="3" stroke-linejoin="round"/>
    <circle cx="64" cy="64" r="24" fill="url(#bk)"/>
  </g>
  <path d="M64 50 v15 l10 6" fill="none" stroke="#08707A" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
  <circle cx="64" cy="65" r="3.4" fill="#08707A"/>
  <path d="M64 44 v3 M84 64 h-3 M64 84 v-3 M44 64 h3" stroke="#08707A" stroke-opacity="0.45" stroke-width="2.5" stroke-linecap="round"/>''')

# ── Ekran Alıntısı: gümüş; koyu seçim köşeleri, cam gibi kırmızı kayıt düğmesi ──
yaz("angora-ekran", zemin("#FFFFFF", "#ECEDF1", "#C3C5CD", "s", "#4A4C55", acik=True)
    + dg("sc", "#4A4A50", "#151517") + rg("sk", "#FF8A7A", "#D80F3C", "0.38", "0.3", "0.8") + '''
  <rect x="34" y="38" width="60" height="52" rx="6" fill="#2F7BFF" fill-opacity="0.10"/>
  <path d="M26 50 v-10 a10 10 0 0 1 10 -10 h12 M80 30 h12 a10 10 0 0 1 10 10 v10 M102 78 v10 a10 10 0 0 1 -10 10 h-12 M48 98 h-12 a10 10 0 0 1 -10 -10 v-10"
        fill="none" stroke="url(#sc)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round" filter="url(#sh)"/>
  <g filter="url(#sg)"><circle cx="64" cy="64" r="18" fill="#FFFFFF"/></g>
  <circle cx="64" cy="64" r="12" fill="url(#sk)"/>
  <ellipse cx="60" cy="58.5" rx="6" ry="3.4" fill="#FFFFFF" fill-opacity="0.55"/>''')

# ── Müzik: kırmızı-pembe; arkada akrilik nota, önde parlak çift nota ──
yaz("angora-muzik", zemin("#FF8AA2", "#FF3B5C", "#C8102E", "mz", "#7A0A1C")
    + dg("mzn", "#FFFFFF", "#FFD0DA") + '''
  <g fill="#FFFFFF" fill-opacity="0.28" transform="rotate(-12 96 40)">
    <rect x="96" y="22" width="5" height="26" rx="2.5"/><ellipse cx="92" cy="48" rx="8" ry="6"/>
  </g>
  <g filter="url(#mzg)" fill="url(#mzn)">
    <path d="M46 40 L96 30 V44 L46 54 Z"/>
    <rect x="46" y="46" width="7.5" height="48" rx="3.5"/>
    <rect x="88.5" y="36" width="7.5" height="48" rx="3.5"/>
    <ellipse cx="41" cy="94" rx="14" ry="10.5" transform="rotate(-18 41 94)"/>
    <ellipse cx="83" cy="84" rx="14" ry="10.5" transform="rotate(-18 83 84)"/>
  </g>
  <ellipse cx="36" cy="90" rx="5" ry="2.6" transform="rotate(-18 36 90)" fill="#FFFFFF" fill-opacity="0.9"/>
  <ellipse cx="78" cy="80" rx="5" ry="2.6" transform="rotate(-18 78 80)" fill="#FFFFFF" fill-opacity="0.9"/>''')

# ── Ev: beyaz; turuncu çatılı ev, pencerede parlayan sıcak ışık ──
yaz("angora-ev", zemin("#FFFFFF", "#F5F5F8", "#DCDCE3", "h", "#7A4A10", acik=True)
    + dg("hc", "#FFC15A", "#FF6A00") + dg("hd", "#FFFFFF", "#FBE9D2") + '''
  <g filter="url(#hg)">
    <path d="M32 64 V96 a8 8 0 0 0 8 8 h48 a8 8 0 0 0 8 -8 V64 Z" fill="url(#hd)"/>
    <path d="M64 24 L108 60 a6 6 0 0 1 -4 11 h-80 a6 6 0 0 1 -4 -11 Z" fill="url(#hc)"/>
  </g>
  <rect x="55" y="79" width="18" height="25" rx="5" fill="url(#hc)"/>
  <circle cx="84" cy="82" r="10" fill="#FFD60A" fill-opacity="0.45" filter="url(#hb)"/>
  <rect x="78" y="76" width="12" height="12" rx="3" fill="#FFD60A"/>
  <path d="M84 76 v12 M78 82 h12" stroke="#FFB000" stroke-width="1.2"/>
  <circle cx="68.5" cy="92" r="1.8" fill="#FFF4D6"/>''')

# ── Uzak Masaüstü: turuncu; arkada akrilik pencere (uzak bilgisayar), önde ekran ve imleç ──
yaz("angora-uzak", zemin("#FFC56A", "#FF8A1F", "#E04A00", "u", "#7A2600")
    + dg("ue", "#FFFFFF", "#ECECF2") + dg("un", "#33497A", "#111830") + '''
  <rect x="44" y="20" width="64" height="44" rx="8" fill="#FFFFFF" fill-opacity="0.32"/>
  <rect x="44" y="20" width="64" height="9" rx="4.5" fill="#FFFFFF" fill-opacity="0.35"/>
  <g filter="url(#ug)">
    <rect x="18" y="36" width="80" height="56" rx="10" fill="url(#ue)"/>
    <path d="M50 92 h16 l4 9 h-24 Z" fill="#E4E4EA"/>
    <rect x="38" y="99" width="40" height="7" rx="3.5" fill="#FFFFFF"/>
  </g>
  <rect x="25" y="43" width="66" height="42" rx="5" fill="url(#un)"/>
  <path d="M34 54 h22 M34 62 h14" stroke="#FFFFFF" stroke-opacity="0.25" stroke-width="4" stroke-linecap="round"/>
  <g filter="url(#uh)"><path d="M64 52 L64 77 L71 70 L76 81 L81 79 L76 68 L86 68 Z" fill="#FFFFFF" stroke="#111830" stroke-width="1.5" stroke-linejoin="round"/></g>''')

# ── NitroDrop: gece mavisi; yayılan ışık halkaları, cam kağıt uçak ──
yaz("angora-nitrodrop", zemin("#3B8BFF", "#1747C8", "#081A5C", "n", "#020A2E")
    + rg("nq", "#7FC4FF", "#1747C8", "0.5", "0.5", "0.5") + dg("nu", "#FFFFFF", "#CFE0FF") + '''
  <circle cx="64" cy="66" r="30" fill="url(#nq)" fill-opacity="0.45"/>
  <circle cx="64" cy="66" r="44" fill="none" stroke="#FFFFFF" stroke-opacity="0.10" stroke-width="3"/>
  <circle cx="64" cy="66" r="32" fill="none" stroke="#FFFFFF" stroke-opacity="0.20" stroke-width="3"/>
  <circle cx="64" cy="66" r="20" fill="none" stroke="#FFFFFF" stroke-opacity="0.38" stroke-width="3"/>
  <g filter="url(#ng)">
    <path d="M40 66 L92 42 L80 92 L66 76 Z" fill="url(#nu)"/>
    <path d="M66 76 L92 42 L60 70 Z" fill="#B9D2FF"/>
    <path d="M60 70 L66 76 L62 88 Z" fill="#8FB2FF"/>
  </g>''')

# ── Launchpad: çivit; cam karolar ızgarası (her karo kendi degradesiyle) ──
renkler = [("#FF8A80", "#FF453A"), ("#FFE082", "#FF9F0A"), ("#7CF0A0", "#30D158"),
           ("#80DEFF", "#0A84FF"), ("#FFFFFF", "#DADAE2"), ("#FF8AD8", "#FF2D92"),
           ("#B39DFF", "#7D5BFF"), ("#7FF5E8", "#00C7BE"), ("#FFB3A7", "#FF6B4A")]
karolar, tanim = [], []
for i, (a, b) in enumerate(renkler):
    x, y = 30 + (i % 3) * 25, 30 + (i // 3) * 25
    tanim.append(dg(f"lk{i}", a, b))
    karolar.append(f'<rect x="{x}" y="{y}" width="18" height="18" rx="5.5" fill="url(#lk{i})"/>'
                   f'<rect x="{x}" y="{y}" width="18" height="8" rx="4" fill="#FFFFFF" fill-opacity="0.35"/>')
yaz("angora-launchpad", zemin("#6F6BFF", "#4338E0", "#24178F", "l", "#120A5A") + "".join(tanim)
    + '\n  <g filter="url(#lh)">' + "".join(karolar) + "</g>")

# ── Kişiler: kum/kapuçino; arkada akrilik kart, önde deri cilt rehber ve kişi silüeti ──
yaz("angora-kisiler", zemin("#F3E1C7", "#C99A6B", "#7E5432", "ki", "#4A2C14")
    + dg("kik", "#B07A4C", "#6E4423") + dg("kis", "#FFFFFF", "#F2E6D8") + rg("kib", "#E6D2BC", "#A88462", "0.4", "0.32", "0.8") + '''
  <rect x="52" y="24" width="52" height="64" rx="8" fill="#FFFFFF" fill-opacity="0.32" transform="rotate(8 78 56)"/>
  <g filter="url(#kig)">
    <rect x="26" y="22" width="68" height="84" rx="10" fill="url(#kik)"/>
    <rect x="36" y="22" width="58" height="84" rx="8" fill="url(#kis)"/>
  </g>
  <path d="M30 34 h6 M30 50 h6 M30 66 h6 M30 82 h6" stroke="#F3E1C7" stroke-opacity="0.85" stroke-width="3" stroke-linecap="round"/>
  <rect x="94" y="32" width="8" height="14" rx="3" fill="#FF9F0A"/><rect x="94" y="50" width="8" height="14" rx="3" fill="#30D158"/>
  <rect x="94" y="68" width="8" height="14" rx="3" fill="#0A84FF"/>
  <circle cx="65" cy="54" r="12.5" fill="url(#kib)"/>
  <path d="M43 92 c2-14 11-20 22-20 s20 6 22 20 Z" fill="url(#kib)"/>''')

# ── Mesajlar: beyaz zemin; arkada akrilik mavi baloncuk, önde parlak yeşil baloncuk ──
yaz("angora-mesajlar", zemin("#FFFFFF", "#F3F6F4", "#D3DDD7", "ms", "#0E6B2E", acik=True)
    + dg("msy", "#7BF29A", "#12B14A") + dg("msm", "#7CC4FF", "#1C7CF0") + parlama("msp") + '''
  <path d="M60 22 h36 a14 14 0 0 1 14 14 v12 a14 14 0 0 1 -14 14 h-6 l-8 8 v-8 h-22 a14 14 0 0 1 -14 -14 v-12 a14 14 0 0 1 14 -14 Z"
        fill="url(#msm)" fill-opacity="0.55"/>
  <g filter="url(#msg)">
    <path d="M64 38 c24 0 42 13 42 30 s-18 30 -42 30 c-5 0 -10 -.6 -14 -1.8 l-16 7.8 4.5 -13.6 C29 85 22 77 22 68 c0 -17 18 -30 42 -30 Z" fill="url(#msy)"/>
  </g>
  <path d="M64 38 c24 0 42 13 42 30 c-14 -9 -70 -9 -84 0 c0 -17 18 -30 42 -30 Z" fill="url(#msp)"/>
  <circle cx="50" cy="69" r="4.6" fill="#FFFFFF"/><circle cx="64" cy="69" r="4.6" fill="#FFFFFF"/><circle cx="78" cy="69" r="4.6" fill="#FFFFFF"/>''')

# ── Anahtar Zinciri: altın-zeytin; arkada akrilik kilit, önde gümüş anahtar halkası ──
yaz("angora-anahtar", zemin("#FBE38A", "#D9A520", "#8A5E00", "az", "#4F3500")
    + dg("azk", "#FFFFFF", "#C9CDD6") + dg("azb", "#FFFFFF", "#B9BEC9", "0", "0", "1", "1") + parlama("azp") + '''
  <rect x="70" y="40" width="36" height="30" rx="7" fill="#FFFFFF" fill-opacity="0.3"/>
  <path d="M77 40 v-6 a11 11 0 0 1 22 0 v6" fill="none" stroke="#FFFFFF" stroke-opacity="0.35" stroke-width="5"/>
  <g filter="url(#azg)">
    <circle cx="46" cy="50" r="22" fill="url(#azk)"/>
    <path d="M60 64 L98 102 l-6 6 -6 -6 -5 5 -6 -6 5 -5 -5 -5 -5 5 -6 -6 5 -5 -5 -5 Z" fill="url(#azb)"/>
  </g>
  <circle cx="46" cy="50" r="9" fill="#B07D00"/>
  <circle cx="46" cy="50" r="9" fill="none" stroke="#6E4E00" stroke-opacity="0.35" stroke-width="2"/>
  <path d="M30 38 a20 20 0 0 1 18 -9" fill="none" stroke="#FFFFFF" stroke-width="3" stroke-linecap="round"/>''')

# ── Takvim: beyaz zemin; kırmızı başlıklı takvim yaprağı, ızgarada vurgulu gün (tarih yazılmaz: sabit olurdu) ──
yaz("angora-takvim", zemin("#FFFFFF", "#F6F6F8", "#D9D9E0", "tk", "#8A1C14", acik=True)
    + dg("tkb", "#FF6A5C", "#E0251B") + dg("tks", "#FFFFFF", "#ECECF1") + parlama("tkp") + '''
  <g filter="url(#tkg)">
    <rect x="22" y="24" width="84" height="82" rx="14" fill="url(#tks)"/>
    <path d="M36 24 h56 a14 14 0 0 1 14 14 v12 H22 v-12 a14 14 0 0 1 14 -14 Z" fill="url(#tkb)"/>
  </g>
  <path d="M36 24 h56 a14 14 0 0 1 14 14 v4 c-24 -6 -60 -6 -84 0 v-4 a14 14 0 0 1 14 -14 Z" fill="url(#tkp)"/>
  <rect x="40" y="18" width="6" height="14" rx="3" fill="#B3B3BD"/><rect x="82" y="18" width="6" height="14" rx="3" fill="#B3B3BD"/>
  <g fill="#C5C5CF">
    <rect x="32" y="60" width="10" height="8" rx="2"/><rect x="47" y="60" width="10" height="8" rx="2"/><rect x="62" y="60" width="10" height="8" rx="2"/><rect x="77" y="60" width="10" height="8" rx="2"/><rect x="92" y="60" width="6" height="8" rx="2"/>
    <rect x="32" y="74" width="10" height="8" rx="2"/><rect x="47" y="74" width="10" height="8" rx="2"/><rect x="77" y="74" width="10" height="8" rx="2"/><rect x="92" y="74" width="6" height="8" rx="2"/>
    <rect x="32" y="88" width="10" height="8" rx="2"/><rect x="47" y="88" width="10" height="8" rx="2"/><rect x="62" y="88" width="10" height="8" rx="2"/>
  </g>
  <circle cx="67" cy="78" r="7.5" fill="#E8352A"/>''')

# ── Hatırlatıcılar: limon yeşili; beyaz kart üzerinde renkli noktalı liste ──
yaz("angora-hatirlatici", zemin("#E9FF9A", "#A3D92E", "#4F8A0C", "ht", "#2E5200")
    + dg("hts", "#FFFFFF", "#E9E8F7") + parlama("htp") + '''
  <rect x="34" y="20" width="70" height="80" rx="12" fill="#FFFFFF" fill-opacity="0.28" transform="rotate(7 69 60)"/>
  <g filter="url(#htg)"><rect x="24" y="26" width="80" height="80" rx="14" fill="url(#hts)"/></g>
  <circle cx="42" cy="46" r="7" fill="#FF9F0A"/><circle cx="42" cy="66" r="7" fill="#0A84FF"/><circle cx="42" cy="86" r="7" fill="#FF453A"/>
  <circle cx="42" cy="46" r="3" fill="#FFFFFF"/>
  <path d="M56 46 h34 M56 66 h28 M56 86 h32" stroke="#B4B2CC" stroke-width="5" stroke-linecap="round"/>''')

# ── Notlar: krem kâğıt zemin; arkada akrilik sayfa, önde sarı şeritli not kâğıdı ve kurşun kalem ──
yaz("angora-notlar", zemin("#FFFDF4", "#FBF3DA", "#E6D6A8", "nt", "#7A5C10", acik=True)
    + dg("nts", "#FFFFFF", "#F4EFE2") + dg("ntb", "#FFE873", "#F5C211") + dg("ntk", "#FFB648", "#E8890C") + parlama("ntp") + '''
  <rect x="34" y="18" width="70" height="84" rx="12" fill="#F5C211" fill-opacity="0.22" transform="rotate(8 69 60)"/>
  <g filter="url(#ntg)">
    <rect x="24" y="24" width="76" height="84" rx="13" fill="url(#nts)"/>
    <path d="M37 24 h50 a13 13 0 0 1 13 13 v7 H24 v-7 a13 13 0 0 1 13 -13 Z" fill="url(#ntb)"/>
  </g>
  <path d="M37 24 h50 a13 13 0 0 1 13 13 v1 c-22 -5 -54 -5 -76 0 v-1 a13 13 0 0 1 13 -13 Z" fill="url(#ntp)"/>
  <path d="M36 60 h52 M36 74 h52 M36 88 h30" stroke="#D9D2BF" stroke-width="4.5" stroke-linecap="round"/>
  <g transform="rotate(40 92 82)">
    <rect x="86" y="54" width="12" height="40" rx="2.5" fill="url(#ntk)"/>
    <path d="M86 94 h12 l-6 11 Z" fill="#F3D9AE"/><path d="M90.2 101.7 L92 105 L93.8 101.7 Z" fill="#4A3A22"/>
    <rect x="86" y="50" width="12" height="7" rx="2" fill="#C9CDD6"/>
  </g>''')

print("simgeler üretildi:", sorted(os.listdir(HEDEF)))
