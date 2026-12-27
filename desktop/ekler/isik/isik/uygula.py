"""Oturum açılınca kayıtlı ışık ayarını karta gönderir (angora-isik.service). Ayar karta kalıcı yazılmadığı için gerekir."""
import sys
import time

from . import aygit, ram


def main():
    ayar = aygit.ayar_oku()
    if not ayar or not ayar["oturumda"]:
        return 0
    hata = ram.uygula(ayar) if "RAM" in ayar["izin"] else ""
    if hata:
        print("isik:", hata, file=sys.stderr)
    a = aygit.bul()
    if not a or not a.izinli(ayar):
        return bool(hata)
    for _ in range(20):                                  # uaccess izni oturumla birlikte gelir
        if a.erisim():
            break
        time.sleep(0.5)
    try:
        a.uygula(ayar)
    except aygit.Hata as e:
        print("isik:", e, file=sys.stderr)
        return 1
    return bool(hata)


if __name__ == "__main__":
    sys.exit(main())
