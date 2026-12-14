#!/usr/bin/env python3
"""Fotoğraf duvar kâğıtlarını hazırlar (fotoğrafçılardan ve topluluktan gelenler).

Her fotoğraf için:
  - orijinal oranında, uzun kenarı en fazla 7680 olan tam boy (büyütme yok)
  - kaynak yetiyorsa 16:9 kırpılmış 3840x2160, 2560x1440, 1920x1080
  - depoya girecek 640x360 önizleme
  - kunye.json: konum, fotoğrafçı (EXIF'ten ya da elle), kaynak çözünürlük, uyarılar

Kullanım (derleme makinesinde):
    python3 fotograflar.py <kaynak_dizin> <çıktı_dizin> <önizleme_dizin> <künye.json>
"""

import json
import os
import sys

from PIL import Image, ImageOps
from PIL.ExifTags import TAGS

MAX_LONG = 7680
CROPS = [(3840, 2160), (2560, 1440), (1920, 1080)]
MIN_OK = (1920, 1080)


def exif_artist(im):
    ex = {TAGS.get(k, k): v for k, v in im.getexif().items()}
    for key in ("Artist", "Copyright"):
        v = str(ex.get(key, "")).strip()
        if v:
            return v
    return None


def cover(im, w, h):
    return ImageOps.fit(im, (w, h), Image.LANCZOS, centering=(0.5, 0.5))


def title_from(name):
    return " ".join(p.capitalize() for p in name.replace("_", "-").split("-"))


def main():
    src, out, prev, credits_path = sys.argv[1:5]
    os.makedirs(prev, exist_ok=True)
    old = {}
    if os.path.exists(credits_path):
        old = {c["id"]: c for c in json.load(open(credits_path, encoding="utf-8"))}
    credits = []
    for f in sorted(os.listdir(src)):
        if not f.lower().endswith((".jpg", ".jpeg", ".png", ".webp", ".tif", ".tiff")):
            continue
        pid = os.path.splitext(f)[0]
        im = Image.open(os.path.join(src, f))
        artist = exif_artist(im)
        im = ImageOps.exif_transpose(im).convert("RGB")
        w, h = im.size
        d = os.path.join(out, pid)
        os.makedirs(d, exist_ok=True)

        full = im
        if max(w, h) > MAX_LONG:
            k = MAX_LONG / max(w, h)
            full = im.resize((round(w * k), round(h * k)), Image.LANCZOS)
        full.save(os.path.join(d, f"{pid}-tam.jpg"), "JPEG", quality=94, subsampling=0, optimize=True)
        made = [f"{full.size[0]}x{full.size[1]}"]
        for cw, ch in CROPS:
            if w >= cw and h >= ch:
                cover(im, cw, ch).save(os.path.join(d, f"{pid}-{cw}x{ch}.jpg"), "JPEG", quality=92, optimize=True)
                made.append(f"{cw}x{ch}")
        cover(im, 640, 360).save(os.path.join(prev, f"{pid}.jpg"), "JPEG", quality=82, optimize=True)

        warn = []
        if w < MIN_OK[0] or h < MIN_OK[1]:
            warn.append("1080p altı: yüksek çözünürlüklü aslı istenmeli")
        elif w < 3840:
            warn.append("4K altı: 4K/5K ekranlarda yumuşak görünebilir")
        prevc = old.get(pid, {})
        credits.append({
            "id": pid,
            "baslik": prevc.get("baslik") or title_from(pid),
            "fotografci": prevc.get("fotografci") or artist,
            "lisans": prevc.get("lisans") or "izinli (fotoğrafçıdan ücretsiz, yazılı izin teyit edilecek)",
            "kaynak_cozunurluk": f"{w}x{h}",
            "uretilen": made,
            "uyarilar": warn,
        })
        print(f"{pid:42s} {w}x{h:<6} {', '.join(made[1:]) or '-':32s} {'; '.join(warn)}", flush=True)
    json.dump(credits, open(credits_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
