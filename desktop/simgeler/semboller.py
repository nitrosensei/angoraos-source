"""Angora sembolleri: tek renk, 24'lük ızgara, SF Symbols ağırlığına yakın (çizgi 2.1, yuvarlak uç).
Çalıştır: python3 semboller.py → ../qml/Angora/semboller.js

Simge.qml bir MDI kodunu çizerken o kodun burada bir karşılığı varsa yazı tipi glifi yerine bu SVG'yi çizer;
böylece üst çubuk, Denetim Merkezi ve Ayarlar karoları hiçbir çağıranı değiştirmeden yeni sembolleri kullanır.
Karşılığı olmayan kodlar eskisi gibi MDI glifiyle çizilir. Renk yeri tutucusu: #C0FFEE (Simge'nin rengiyle değişir).
Apple'ın SF Symbols çizimleri kopyalanmadı: hepsi bu dosyada sayıyla kurulan kendi silüetlerimiz."""
import math
import os

C = "#C0FFEE"
CK = 2.1   # çizgi kalınlığı


def cizgi(d, k=CK, op=None):
    o = f' stroke-opacity="{op}"' if op is not None else ""
    return (f'<path d="{d}" fill="none" stroke="{C}" stroke-width="{k}" stroke-linecap="round" '
            f'stroke-linejoin="round"{o}/>')


def dolgu(d, op=None, kural=None):
    o = f' fill-opacity="{op}"' if op is not None else ""
    r = f' fill-rule="{kural}"' if kural else ""
    return f'<path d="{d}" fill="{C}"{o}{r}/>'


def daire(cx, cy, r, op=None):
    o = f' fill-opacity="{op}"' if op is not None else ""
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{C}"{o}/>'


def yay(cx, cy, r, a0, a1):
    """Derece; 0 = yukarı, saat yönünde."""
    def n(a):
        t = math.radians(a)
        return cx + r * math.sin(t), cy - r * math.cos(t)
    x0, y0 = n(a0)
    x1, y1 = n(a1)
    buyuk = 1 if (a1 - a0) % 360 > 180 else 0
    return f"M{x0:.2f} {y0:.2f} A{r} {r} 0 {buyuk} 1 {x1:.2f} {y1:.2f}"


# ── Wi‑Fi: üç yay + nokta; zayıf sinyalde dış yaylar soluk ──
def wifi(guc, yok=False):
    p = [daire(12, 18.6, 1.75, 0.3 if yok else None)]
    for i, r in enumerate((5.2, 9.4, 13.6)):
        acik = (not yok) and i < guc
        p.append(cizgi(yay(12, 18.6, r, -44, 44), op=None if acik else 0.3))
    if yok:
        p.append(cizgi("M4.5 4.5 L19.5 19.5"))
    return "".join(p)


# ── Ses: hoparlör gövdesi + dalgalar ──
HOP = dolgu("M3.5 9.4 a1 1 0 0 1 1 -1 h2.6 l4.1 -3.5 a.8 .8 0 0 1 1.3 .6 v13 a.8 .8 0 0 1 -1.3 .6 l-4.1 -3.5 h-2.6 a1 1 0 0 1 -1 -1 Z")


def ses(dalga):
    p = [HOP]
    if dalga >= 1:
        p.append(cizgi(yay(13.2, 12, 3.6, 50, 130)))
    if dalga >= 2:
        p.append(cizgi(yay(13.2, 12, 7.4, 48, 132)))
    return "".join(p)


SES_YOK = HOP + cizgi("M16 9.5 l5 5 M21 9.5 l-5 5")

# ── Pil (dikey; üst çubuk yatay göstermek için 90° döndürür) ──
PIL_KUTU = (f'<rect x="6.6" y="4.4" width="10.8" height="17.4" rx="2.8" fill="none" stroke="{C}" stroke-width="1.7"/>'
            + dolgu("M10 2.2 h4 a.8 .8 0 0 1 .8 .8 v1.4 h-5.6 v-1.4 a.8 .8 0 0 1 .8 -.8 Z"))
PIL = PIL_KUTU + '<rect x="8.8" y="6.6" width="6.4" height="13" rx="1.3" fill="#C0FFEE"/>'
PIL_SARJ = PIL_KUTU + dolgu("M13.1 6.8 L8.9 13.6 h3.2 l-1.2 5.6 4.2 -6.8 h-3.2 Z")

# ── Bluetooth ──
BT = cizgi("M7 7.6 L17 16.4 L12 20.8 V3.2 L17 7.6 L7 16.4")
BT_BAGLI = BT + daire(3.6, 12, 1.5) + daire(20.4, 12, 1.5)

# ── Ağ (küre) ve kablolu ağ (dallanan bağlantı) ──
AG = (f'<circle cx="12" cy="12" r="9" fill="none" stroke="{C}" stroke-width="1.8"/>'
      + cizgi("M12 3 C8.4 6.6 8.4 17.4 12 21 C15.6 17.4 15.6 6.6 12 3 M3.6 9 H20.4 M3.6 15 H20.4", k=1.6))
ETHERNET = (dolgu("M9.2 2.8 h5.6 a1.2 1.2 0 0 1 1.2 1.2 v4 a1.2 1.2 0 0 1 -1.2 1.2 h-5.6 a1.2 1.2 0 0 1 -1.2 -1.2 v-4 a1.2 1.2 0 0 1 1.2 -1.2 Z")
            + dolgu("M3.2 14.8 h5.6 a1.2 1.2 0 0 1 1.2 1.2 v4 a1.2 1.2 0 0 1 -1.2 1.2 h-5.6 a1.2 1.2 0 0 1 -1.2 -1.2 v-4 a1.2 1.2 0 0 1 1.2 -1.2 Z")
            + dolgu("M15.2 14.8 h5.6 a1.2 1.2 0 0 1 1.2 1.2 v4 a1.2 1.2 0 0 1 -1.2 1.2 h-5.6 a1.2 1.2 0 0 1 -1.2 -1.2 v-4 a1.2 1.2 0 0 1 1.2 -1.2 Z")
            + cizgi("M12 9.2 V12 M6 14.8 V12 H18 V14.8", k=1.8))

# ── Konum oku, arama, Denetim Merkezi (iki kaydırıcı) ──
KONUM = dolgu("M20.2 3.8 L4.2 10.6 a.6 .6 0 0 0 .1 1.1 L11 13 L12.3 19.7 a.6 .6 0 0 0 1.1 .1 Z")
ARA = (f'<circle cx="10.4" cy="10.4" r="6.4" fill="none" stroke="{C}" stroke-width="2.2"/>'
       + cizgi("M15.2 15.2 L20.4 20.4", k=2.6))
DENETIM = (cizgi("M3.5 7.5 H20.5 M3.5 16.5 H20.5", k=1.9) + daire(15, 7.5, 3.2) + daire(9, 16.5, 3.2))

# ── Güneş / parlaklık, ay ──
def gunes():
    p = [daire(12, 12, 4.2)]
    for i in range(8):
        a = math.radians(i * 45)
        x0, y0 = 12 + 7 * math.sin(a), 12 - 7 * math.cos(a)
        x1, y1 = 12 + 9.4 * math.sin(a), 12 - 9.4 * math.cos(a)
        p.append(cizgi(f"M{x0:.2f} {y0:.2f} L{x1:.2f} {y1:.2f}", k=2))
    return "".join(p)


def hilal():
    """Büyük daireden kaydırılmış dairenin çıkarıldığı hilal: iki yayın kesişimi hesaplanır."""
    c1, r1 = (11.2, 12.4), 8.6
    c2, r2 = (16.4, 8.0), 7.2
    dx, dy = c2[0] - c1[0], c2[1] - c1[1]
    d = math.hypot(dx, dy)
    a = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
    h = math.sqrt(r1 * r1 - a * a)
    mx, my = c1[0] + a * dx / d, c1[1] + a * dy / d
    p1 = (mx + h * dy / d, my - h * dx / d)
    p2 = (mx - h * dy / d, my + h * dx / d)
    return dolgu(f"M{p1[0]:.2f} {p1[1]:.2f} A{r1} {r1} 0 1 0 {p2[0]:.2f} {p2[1]:.2f} "
                 f"A{r2} {r2} 0 0 1 {p1[0]:.2f} {p1[1]:.2f} Z")


# ── Bildirim (zil), görünüm (yarım daire), erişilebilirlik figürü ──
ZIL = (dolgu("M12 2.8 c-3.7 0 -6.2 2.8 -6.2 6.4 v3.4 l-1.7 2.9 a.9 .9 0 0 0 .8 1.4 h14.2 a.9 .9 0 0 0 .8 -1.4 l-1.7 -2.9 V9.2 c0 -3.6 -2.5 -6.4 -6.2 -6.4 Z")
       + dolgu("M9.4 18.4 h5.2 a2.6 2.6 0 0 1 -5.2 0 Z"))
GORUNUM = (f'<circle cx="12" cy="12" r="8.6" fill="none" stroke="{C}" stroke-width="2"/>'
           + dolgu("M12 3.4 a8.6 8.6 0 0 0 0 17.2 Z"))
ERISIM = (daire(12, 5, 2.1) + cizgi("M5.5 9 Q12 10.6 18.5 9 M12 10 V14.2 M12 14.2 L9 20.4 M12 14.2 L15 20.4", k=2.2))

# ── Ekran, Dock, resim ──
EKRAN = (f'<rect x="2.6" y="3.8" width="18.8" height="12.8" rx="2.2" fill="none" stroke="{C}" stroke-width="1.9"/>'
         + cizgi("M12 16.6 V20.2 M8.4 20.6 H15.6", k=1.9))
DOCK = (f'<rect x="2.6" y="3.8" width="18.8" height="16.4" rx="2.6" fill="none" stroke="{C}" stroke-width="1.9"/>'
        + dolgu("M7.6 14.6 h8.8 a1.1 1.1 0 0 1 1.1 1.1 v.6 a1.1 1.1 0 0 1 -1.1 1.1 h-8.8 a1.1 1.1 0 0 1 -1.1 -1.1 v-.6 a1.1 1.1 0 0 1 1.1 -1.1 Z"))
RESIM = (f'<rect x="2.8" y="4.4" width="18.4" height="15.2" rx="2.6" fill="none" stroke="{C}" stroke-width="1.9"/>'
         + dolgu("M5.4 17.4 L9.6 12.2 L12.6 15.6 L15 13.2 L18.6 17.4 Z") + daire(15.6, 8.8, 1.7))

# ── Güç / enerji, kalkan, parmak izi, kilit, kişi ──
ENERJI = dolgu("M13.6 2.4 L5.2 13.4 h5.6 l-1.2 8.2 8.4 -11 h-5.6 Z")
KALKAN = dolgu("M12 2.6 L19.6 5.6 v5.8 c0 4.9 -3.2 8.4 -7.6 10 C7.6 19.8 4.4 16.3 4.4 11.4 V5.6 Z")


def parmak():
    """İç içe kemerler: dış kemer, iki yanı inen orta ve iç kemer, ortada kısa çizgi."""
    return (cizgi(yay(12, 12.6, 9.2, -62, 62), k=1.7)
            + cizgi("M5.6 17.4 V12.6 A6.4 6.4 0 0 1 18.4 12.6 V15.6", k=1.7)
            + cizgi("M8.6 20.2 V12.6 A3.4 3.4 0 0 1 15.4 12.6 V19.6", k=1.7)
            + cizgi("M12 12.6 V16.8", k=1.7))


KILIT = (dolgu("M7.4 10.2 h9.2 a2.4 2.4 0 0 1 2.4 2.4 v6.4 a2.4 2.4 0 0 1 -2.4 2.4 h-9.2 a2.4 2.4 0 0 1 -2.4 -2.4 v-6.4 a2.4 2.4 0 0 1 2.4 -2.4 Z")
         + cizgi("M8.2 10.2 V7.6 a3.8 3.8 0 0 1 7.6 0 V10.2", k=2.1))
KISI = daire(12, 7.6, 4.1) + dolgu("M4.4 19.6 c0 -4 3.4 -6.6 7.6 -6.6 s7.6 2.6 7.6 6.6 a1.1 1.1 0 0 1 -1.1 1.1 H5.5 a1.1 1.1 0 0 1 -1.1 -1.1 Z")

# ── Klavye, fare, uygulamalar, bulut, mikrofon, bilgi ──
def klavye():
    p = [f'<rect x="2.4" y="5.6" width="19.2" height="12.8" rx="2.4" fill="none" stroke="{C}" stroke-width="1.8"/>']
    for y in (8.6, 11.6):
        for x in (5.4, 8.6, 11.8, 15.0, 18.2):
            p.append(f'<rect x="{x - 0.95:.2f}" y="{y - 0.95:.2f}" width="1.9" height="1.9" rx=".5" fill="{C}"/>')
    p.append(cizgi("M8.4 15.1 H15.6", k=1.8))
    return "".join(p)


FARE = (f'<rect x="6.2" y="2.8" width="11.6" height="18.4" rx="5.8" fill="none" stroke="{C}" stroke-width="1.9"/>'
        + cizgi("M12 6.4 V9.4", k=2.2))
UYGULAMA = "".join(f'<rect x="{x}" y="{y}" width="7.6" height="7.6" rx="2.2" fill="{C}"/>'
                   for x in (3.4, 13) for y in (3.4, 13))
BULUT = dolgu("M7 19.2 h10.6 a4.4 4.4 0 0 0 .6 -8.8 a6.2 6.2 0 0 0 -11.9 1.1 a3.9 3.9 0 0 0 .7 7.7 Z")
MIKROFON = (dolgu("M12 2.6 a3.2 3.2 0 0 1 3.2 3.2 v5.4 a3.2 3.2 0 0 1 -6.4 0 v-5.4 a3.2 3.2 0 0 1 3.2 -3.2 Z")
            + cizgi("M5.8 10.8 a6.2 6.2 0 0 0 12.4 0 M12 17 V20.6 M9 20.8 H15", k=1.9))
BILGI = (f'<circle cx="12" cy="12" r="9" fill="none" stroke="{C}" stroke-width="1.9"/>'
         + daire(12, 7.6, 1.35) + cizgi("M12 11 V16.6", k=2.2))


def disli():
    """Dolu dişli, göbekte delik (evenodd)."""
    n, r1, r2 = 8, 10.2, 7.9
    p = []
    for i in range(n * 2):
        a = i * math.pi / n
        r = r1 if i % 2 == 0 else r2
        for e in (-0.2, 0.2):
            p.append((12 + r * math.sin(a + e), 12 - r * math.cos(a + e)))
    d = "M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in p) + " Z"
    d += " M15.2 12 A3.2 3.2 0 1 0 8.8 12 A3.2 3.2 0 1 0 15.2 12 Z"
    return dolgu(d, kural="evenodd")


# MDI kodu → sembol (Tema.qml'deki Tema.i adlarıyla aynı kodlar; ek olarak üst çubuğun sabit kodları)
SEMBOLLER = {
    0xF05A9: wifi(3), 0xF0925: wifi(3), 0xF0922: wifi(2), 0xF091F: wifi(1), 0xF05AA: wifi(0, yok=True),
    0xF00AF: BT, 0xF00B1: BT_BAGLI,
    0xF057E: ses(2), 0xF057F: ses(1), 0xF075F: SES_YOK,
    0xF0079: PIL, 0xF0084: PIL_SARJ,
    0xF0200: ETHERNET, 0xF0317: AG,
    0xF0390: KONUM, 0xF0349: ARA, 0xF062E: DENETIM,
    0xF00E0: gunes(), 0xF05A8: gunes(), 0xF0594: hilal(),
    0xF009A: ZIL, 0xF03D8: GORUNUM, 0xF02E6: ERISIM,
    0xF0379: EKRAN, 0xF0E54: DOCK, 0xF021F: RESIM,
    0xF140B: ENERJI, 0xF0565: KALKAN, 0xF0483: KALKAN, 0xF0237: parmak(),
    0xF033E: KILIT, 0xF0004: KISI,
    0xF030C: klavye(), 0xF037D: FARE, 0xF003B: UYGULAMA, 0xF015F: BULUT,
    0xF036C: MIKROFON, 0xF02FC: BILGI, 0xF0493: disli(),
}

hedef = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "qml", "Angora", "semboller.js")
with open(hedef, "w", encoding="utf-8", newline="\n") as f:
    f.write(".pragma library\n// ÜRETİLDİ: desktop/simgeler/semboller.py — elle düzenleme, betiği değiştirip yeniden çalıştır.\n")
    f.write("// MDI kodu → 24'lük ızgarada tek renk SVG gövdesi (renk yeri tutucusu " + C + ").\n")
    f.write("var G = {\n")
    for k in sorted(SEMBOLLER):
        f.write(f'    0x{k:05X}: \'{SEMBOLLER[k]}\',\n')
    f.write("}\n")
    f.write('''
function govde(kod) { return G[kod] || "" }

function _hex(v) { var s = Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16); return s.length < 2 ? "0" + s : s }

// renk: QML color. SVG #AARRGGBB okumaz: saydamlık ayrı opacity olarak verilir.
function svg(govde, renk) {
    var h = "#" + _hex(renk.r) + _hex(renk.g) + _hex(renk.b)
    return '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><g opacity="' + renk.a.toFixed(3) + '">'
        + govde.split("''' + C + '''").join(h) + '</g></svg>'
}
''')
print("semboller:", len(SEMBOLLER), "→", os.path.normpath(hedef))
