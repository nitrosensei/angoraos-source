"""Sohbet geçmişi: yalnız bu bilgisayarda, kullanıcının kendi klasöründe (0600). Hiçbir yere gönderilmez.

~/.local/share/angora/asistan/gecmis.jsonl — her satır {"z": zaman, "soru", "yanit", "kaynak"}.
En çok EN_COK kayıt tutulur; Ayarlar'dan tamamen silinebilir, ayar kapalıysa hiç yazılmaz.
"""
import json
import os
import time

DOSYA = os.path.expanduser("~/.local/share/angora/asistan/gecmis.jsonl")
EN_COK = 500


def ekle(soru, yanit, kaynak="", dosya=None):
    dosya = dosya or DOSYA
    os.makedirs(os.path.dirname(dosya), mode=0o700, exist_ok=True)
    satir = json.dumps({"z": int(time.time()), "soru": soru, "yanit": yanit, "kaynak": kaynak}, ensure_ascii=False)
    fd = os.open(dosya, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
    with os.fdopen(fd, "a", encoding="utf-8") as f:
        f.write(satir + "\n")
    _buda(dosya)


def _buda(dosya):
    try:
        if os.path.getsize(dosya) < 400_000:
            return
        with open(dosya, encoding="utf-8") as f:
            satirlar = f.readlines()[-EN_COK:]
        with open(dosya + ".yeni", "w", encoding="utf-8") as f:
            f.writelines(satirlar)
        os.chmod(dosya + ".yeni", 0o600)
        os.replace(dosya + ".yeni", dosya)
    except OSError:
        pass


def oku(n=20, dosya=None):
    try:
        with open(dosya or DOSYA, encoding="utf-8") as f:
            satirlar = f.readlines()[-n:]
    except OSError:
        return []
    sonuc = []
    for s in satirlar:
        try:
            sonuc.append(json.loads(s))
        except ValueError:
            pass
    return sonuc


def sil(dosya=None):
    try:
        os.unlink(dosya or DOSYA)
    except OSError:
        pass
