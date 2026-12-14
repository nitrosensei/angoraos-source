"""Angora tavşanı terminal logosu: branding/logo/kaynak-orijinal.png'den Braille noktalarıyla (karakter başına 2×4 piksel).
Çalıştır: py -3 uret.py   →  angora.txt (fastfetch/neofetch), angora-screenfetch.sh
Küçük boyutta kaybolmasınlar diye gözler ve burun belirginleştirilir; gözler ikinci renkte (Angora mavisi) basılır."""
import os

from PIL import Image, ImageDraw, ImageFilter

GENISLIK = 32                       # sütun
burada = os.path.dirname(os.path.abspath(__file__))
kaynak = os.path.join(burada, "..", "..", "..", "branding", "logo", "kaynak-orijinal.png")

KIRP = (372, 138, 942, 1026)        # logonun sınırları
GOZLER = ((198, 517), (370, 517))   # kırpılmış görüntüde göz merkezleri

im = Image.open(kaynak).convert("L").crop(KIRP)
im = im.point(lambda v: 255 if v > 110 else 0).filter(ImageFilter.MinFilter(5))   # ince siyah çizgiler kalınlaşsın
c = ImageDraw.Draw(im)
for x, y in GOZLER:
    c.ellipse((x - 44, y - 22, x + 44, y + 22), fill=0)
    c.ellipse((x - 9, y - 9, x + 9, y + 9), fill=255)
c.polygon([(255, 600), (313, 600), (284, 628)], fill=0)                             # burun

w = GENISLIK * 2
h = (int(im.height * w / im.width) + 3) // 4 * 4
g = im.resize((w, h), Image.BOX)
NOKTA = [(0, 0, 0x01), (0, 1, 0x02), (0, 2, 0x04), (1, 0, 0x08), (1, 1, 0x10), (1, 2, 0x20), (0, 3, 0x40), (1, 3, 0x80)]
olcek_x, olcek_y = im.width / GENISLIK, im.height / (h // 4)
goz_hucre = {(round(y / olcek_y - 0.5), round(x / olcek_x - 0.5) + d) for x, y in GOZLER for d in (-1, 0, 1)}

satirlar = []          # [(karakter, mavi_mi), ...]
for sy in range(h // 4):
    s = []
    for sx in range(GENISLIK):
        k = 0
        for dx, dy, b in NOKTA:
            if g.getpixel((sx * 2 + dx, sy * 4 + dy)) > 128:
                k |= b
        s.append((chr(0x2800 + k) if k else " ", (sy, sx) in goz_hucre))
    satirlar.append(s)
while satirlar and all(ch == " " for ch, _ in satirlar[-1]):
    satirlar.pop()


def yaz(satir, ana, goz, kacir=lambda t: t):
    out, simdi = "", None
    for ch, mavi in satir:
        r = goz if mavi else ana
        if r != simdi:
            out += r
            simdi = r
        out += kacir(ch)
    return out


with open(os.path.join(burada, "angora.txt"), "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(yaz(s, "$1", "$2").rstrip() for s in satirlar) + "\n")

with open(os.path.join(burada, "angora-screenfetch.sh"), "w", encoding="utf-8", newline="\n") as f:
    f.write("# AngoraOS screenfetch logosu (uret.py ile üretildi)\n")
    f.write('if [[ "$no_color" != "1" ]]; then c1=$(getColor \'white\'); c2=$(getColor \'light blue\'); fi\n')
    f.write('if [ -n "${my_lcolor}" ]; then c1="${my_lcolor}"; c2="${my_lcolor}"; fi\n')
    f.write(f'startline="0"\nlogowidth="{GENISLIK + 2}"\nfulloutput=(\n')
    for s in satirlar + [[(" ", False)] * GENISLIK]:
        s = s + [(" ", False)] * 2
        f.write('"' + yaz(s, "${c1}", "${c2}") + '%s"\n')
    f.write(")\n")

with open(os.path.join(burada, "onizleme.txt"), "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join("".join(ch for ch, _ in s).rstrip() for s in satirlar) + "\n")
print("üretildi:", len(satirlar), "satır,", GENISLIK, "sütun")
