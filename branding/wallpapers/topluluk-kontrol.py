#!/usr/bin/env python3
"""Topluluk duvar kâğıdı gönderimlerinin otomatik ön kontrolü.

Kullanım: python3 topluluk-kontrol.py <dosya> [<dosya> ...]
Çıkış kodu 0: hepsi geçti, 1: en az biri reddedildi.
Geçen dosyalar için GPS bilgisi silinmiş bir kopya <ad>.temiz.jpg olarak yazılır.
"""

import hashlib
import sys

from PIL import Image
from PIL.ExifTags import TAGS

MIN_W, MIN_H = 3840, 2160
AI_HINTS = ("midjourney", "dall", "stable diffusion", "firefly", "generative", "ai generated")


def check(path):
    errors, notes = [], []
    try:
        im = Image.open(path)
        im.verify()
        im = Image.open(path)
    except Exception as e:  # bozuk ya da desteklenmeyen dosya
        return [f"dosya açılamadı: {e}"], notes
    w, h = im.size
    if w < MIN_W or h < MIN_H:
        errors.append(f"çözünürlük düşük: {w}x{h} (en az {MIN_W}x{MIN_H})")
    if h > w:
        errors.append("dikey fotoğraf: yatay olmalı")
    ratio = w / h
    if not 1.3 <= ratio <= 2.4:
        notes.append(f"alışılmadık oran {ratio:.2f}: kırpma gerekebilir")

    ex = {TAGS.get(k, k): v for k, v in im.getexif().items()}
    if not ex.get("Make") and not ex.get("Model"):
        notes.append("EXIF'te kamera bilgisi yok: fotoğrafçıdan asıl dosya istenebilir")
    soft = str(ex.get("Software", "")).lower()
    if any(k in soft for k in AI_HINTS):
        errors.append(f"yapay zekâ izi: Software={ex.get('Software')}")
    if im.mode not in ("RGB", "L"):
        notes.append(f"renk kipi {im.mode}: RGB'ye çevrilecek")

    if not errors:
        exif = im.getexif()
        exif.pop(0x8825, None)  # GPSInfo
        out = path.rsplit(".", 1)[0] + ".temiz.jpg"
        im.convert("RGB").save(out, "JPEG", quality=95, subsampling=0, exif=exif.tobytes())
        notes.append(f"GPS silinmiş kopya: {out}")
    notes.append("sha256 " + hashlib.sha256(open(path, "rb").read()).hexdigest()[:16])
    return errors, notes


def main():
    bad = 0
    for p in sys.argv[1:]:
        errors, notes = check(p)
        print(f"{'RED ' if errors else 'GEÇTİ'}  {p}")
        for e in errors:
            print(f"   ✗ {e}")
        for n in notes:
            print(f"   · {n}")
        bad += bool(errors)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
