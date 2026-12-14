#!/usr/bin/env python3
"""AngoraOS çekirdek panik ekranının resimlerini üretir → drm_panic_angora.h

Panik anında çekirdek yalnız tek renkli bit eşlemleri (8 piksel/bayt) çizebilir ve konsol yazı tipinde Türkçe
harfler (ı ş ğ İ) yoktur. Bu yüzden logo ve iletiler burada Inter yazı tipiyle önceden çizilir, kenar yumuşatma
için her parça KADEME adet "eşik maskesine" bölünür: çekirdek maskeleri sırayla, zeminden parçanın rengine doğru
açılan tonlarla üst üste çizer (yamalar/0001-drm-panic-angora-ekrani.patch).

Kullanım: python3 uret.py [--font DİZİN] [--onizleme önizleme.png]
  Gerekenler: Pillow; Inter-Regular.otf / Inter-Medium.otf (Debian: fonts-inter)
  Çıktı: bu klasördeki drm_panic_angora.h (build.sh çekirdek kaynağına kopyalar)
Metni değiştirince bu betiği yeniden çalıştırıp başlığı depoya ekleyin."""
import argparse
import os

from PIL import Image, ImageDraw, ImageFont

BURASI = os.path.dirname(os.path.abspath(__file__))
DEPO = os.path.dirname(os.path.dirname(BURASI))
LOGO = os.path.join(DEPO, "plymouth", "angora", "logo.png")      # açılış ekranındaki logonun aynısı
KADEME = 5                     # kenar yumuşatma ton sayısı (maske sayısı)

# 1920×1080'e göre ölçüler (4K'da çekirdek 2 kat büyütür)
LOGO_BOY = 96
BASLIK_PT, BASLIK_SATIR = 28, 38
ALT_PT = 18
ARALIK_LOGO, ARALIK_ALT = 36, 20

BEYAZ, GRI = 0xF5F5F7, 0x98989D

METIN = {
    "tr": (["Bilgisayarınız bir sorunla karşılaştı ve", "yeniden başlatılması gerekiyor."],
           "Birkaç saniye içinde kendiliğinden yeniden başlatılacak."),
    "en": (["Your computer ran into a problem and", "needs to restart."],
           "It will restart automatically in a few seconds."),
}


def font_bul(dizin, ad):
    for d in [dizin, "/usr/share/fonts/opentype/inter", "/usr/share/fonts/truetype/inter"]:
        if d and os.path.isfile(os.path.join(d, ad)):
            return os.path.join(d, ad)
    raise SystemExit(f"{ad} bulunamadı (--font ile Inter klasörünü verin)")


def metin_resmi(yazi, font):
    """Gri tonlu (L) sıkı kırpılmış metin resmi."""
    sol, ust, sag, alt = font.getbbox(yazi)
    im = Image.new("L", (sag - sol + 2, alt - ust + 2), 0)
    ImageDraw.Draw(im).text((1 - sol, 1 - ust), yazi, font=font, fill=255)
    return im, ust - 1


def logo_resmi():
    kaynak = Image.open(LOGO).convert("RGBA")
    kutu = kaynak.getchannel("A").getbbox()
    kaynak = kaynak.crop(kutu)
    en = round(kaynak.width * LOGO_BOY / kaynak.height)
    return kaynak.resize((en, LOGO_BOY), Image.LANCZOS).getchannel("A")


def maskeler(im):
    """L resmi → KADEME adet 1 bit/piksel maske (k. maske: ton ≥ (k-0.5)/KADEME)."""
    pitch = (im.width + 7) // 8
    px = im.load()
    veri = bytearray()
    for k in range(1, KADEME + 1):
        esik = 255 * (k - 0.5) / KADEME
        for y in range(im.height):
            satir = bytearray(pitch)
            for x in range(im.width):
                if px[x, y] >= esik:
                    satir[x // 8] |= 0x80 >> (x % 8)
            veri += satir
    return pitch, bytes(veri)


def dizilim(dil, fontlar):
    """[(ad, x, y, L resmi, renk)], toplam (en, boy) — koordinatlar bileşimin sol üstüne göre."""
    basliklar, alt = METIN[dil]
    parcalar = []
    logo = logo_resmi()
    satirlar = []
    for s in basliklar:
        im, ust = metin_resmi(s, fontlar["baslik"])
        satirlar.append((im, ust))
    alt_im, alt_ust = metin_resmi(alt, fontlar["alt"])
    en = max([logo.width, alt_im.width] + [im.width for im, _ in satirlar])
    y = 0
    parcalar.append(("logo", (en - logo.width) // 2, y, logo, BEYAZ))
    y += logo.height + ARALIK_LOGO
    for i, (im, ust) in enumerate(satirlar):
        parcalar.append((f"baslik{i}", (en - im.width) // 2, y + i * BASLIK_SATIR + ust, im, BEYAZ))
    y += len(satirlar) * BASLIK_SATIR + ARALIK_ALT
    parcalar.append(("alt", (en - alt_im.width) // 2, y + alt_ust, alt_im, GRI))
    boy = max(p[2] + p[3].height for p in parcalar)
    return parcalar, en, boy


def c_dizi(ad, veri):
    satirlar = []
    for i in range(0, len(veri), 16):
        satirlar.append("\t" + ", ".join(f"0x{b:02x}" for b in veri[i:i + 16]) + ",")
    return f"static const u8 {ad}[] = {{\n" + "\n".join(satirlar) + "\n};\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--font", default="")
    ap.add_argument("--onizleme", default="")
    a = ap.parse_args()
    fontlar = {"baslik": ImageFont.truetype(font_bul(a.font, "Inter-Medium.otf"), BASLIK_PT),
               "alt": ImageFont.truetype(font_bul(a.font, "Inter-Regular.otf"), ALT_PT)}

    cikti = ["/* SPDX-License-Identifier: GPL-2.0 or MIT */",
             "/*",
             " * AngoraOS panik ekranı resimleri. OTOMATİK ÜRETİLDİ — elle düzenlemeyin:",
             " *   distro/kernel/panik/uret.py",
             " */",
             "#ifndef __DRM_PANIC_ANGORA_H__", "#define __DRM_PANIC_ANGORA_H__", "",
             f"#define ANGORA_PANIK_KADEME {KADEME}", "",
             "struct angora_panik_parca {",
             "\tu16 x, y, w, h, pitch;\t/* bileşimin sol üstüne göre */",
             "\tu32 renk;\t\t/* xrgb8888 */",
             "\tconst u8 *veri;\t\t/* ANGORA_PANIK_KADEME adet maske, her biri pitch*h bayt */",
             "};", "",
             "struct angora_panik_dil {",
             "\tu16 w, h, n;",
             "\tconst struct angora_panik_parca *parca;",
             "\tconst char *kod_etiketi;",
             "};", ""]
    toplam = 0
    logo_yazildi = False
    onizlemeler = []
    for dil in METIN:
        parcalar, en, boy = dizilim(dil, fontlar)
        tanimlar = []
        for ad, x, y, im, renk in parcalar:
            pitch, veri = maskeler(im)
            dizi = "angora_logo" if ad == "logo" else f"angora_{dil}_{ad}"
            if ad != "logo" or not logo_yazildi:
                cikti.append(c_dizi(dizi, veri))
                toplam += len(veri)
                logo_yazildi = logo_yazildi or ad == "logo"
            tanimlar.append(f"\t{{ {x}, {y}, {im.width}, {im.height}, {pitch}, 0x{renk:06x}, {dizi} }},")
        cikti.append(f"static const struct angora_panik_parca angora_{dil}_parca[] = {{")
        cikti += tanimlar
        cikti.append("};")
        etiket = "Hata kodu" if dil == "tr" else "Error code"
        cikti.append(f"static const struct angora_panik_dil angora_panik_{dil} = {{ {en}, {boy}, {len(parcalar)}, "
                     f"angora_{dil}_parca, \"{etiket}\" }};\n")
        onizlemeler.append((parcalar, en, boy))
    cikti.append("#endif\n")
    hedef = os.path.join(BURASI, "drm_panic_angora.h")
    with open(hedef, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(cikti))
    print(f"{hedef}: {toplam} bayt resim verisi")

    if a.onizleme:   # çekirdeğin çizeceğinin aynısı (maskelerden), 1920×1080
        tuval = Image.new("RGB", (1920, 1080 * len(onizlemeler)), 0)
        for i, (parcalar, en, boy) in enumerate(onizlemeler):
            ox, oy = (1920 - en) // 2, 1080 * i + (1080 - boy) * 45 // 100
            for _ad, x, y, im, renk in parcalar:
                for k in range(1, KADEME + 1):
                    esik = 255 * (k - 0.5) / KADEME
                    r = tuple(((renk >> s) & 0xFF) * k // KADEME for s in (16, 8, 0))
                    maske = im.point(lambda v, e=esik: 255 if v >= e else 0)
                    tuval.paste(r, (ox + x, oy + y), maske)
        tuval.save(a.onizleme)


if __name__ == "__main__":
    main()
