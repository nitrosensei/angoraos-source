"""Bellek (RAM) ışıkları: yetkili yardımcıyı çağırır (paket/ram-yardimci). Ayar → ENE modu hesabı burada."""
import json
import subprocess

from . import protokol

YARDIMCI = "/usr/lib/angora-isik/ram-yardimci"
# etki: (renkli mod, gökkuşağı modu). ENE'de olmayan etkiler en yakınına düşer.
MODLAR = {"sabit": (1, 1), "nefes": (2, 6), "yanson": (3, 3), "cift": (3, 3), "simsek": (13, 13), "dalga": (11, 11), "halka": (5, 5),
          "gecis": (4, 4), "meteor": (7, 8), "ciftmeteor": (8, 8), "renkdalga": (7, 11), "nabiz": (2, 6), "kayan": (9, 10),
          "vizor": (9, 12), "yigin": (9, 10), "gezegen": (10, 10), "enerji": (6, 6), "saat": (8, 8), "ates": (13, 13)}


def istek(ayar):
    """(mod, hız, "RRGGBB"). ENE'de parlaklık yoktur: renk karartılır (gökkuşağı etkilerinde etkisizdir)."""
    if not ayar["acik"]:
        return 1, 2, "000000"
    g = protokol.gorunum(ayar, "RAM")
    e = protokol.ETKILER[g["etki"]]
    gok = bool(e[2] and (g["gokkusagi"] or not e[1]))
    renk = (255, 60, 0) if g["etki"] == "ates" else protokol.rgb(g["renk"])
    return MODLAR[g["etki"]][gok], (3, 2, 0)[g["hiz"]], "%02X%02X%02X" % tuple(x * g["parlaklik"] // 10 for x in renk)


def _calistir(*a):
    return subprocess.run(["pkexec", "--disable-internal-agent", YARDIMCI, *a], capture_output=True, text=True, timeout=20)


def oku():
    """{"var", "surum", "modul", "led"}; yardımcı ya da denetleyici yoksa var = False."""
    try:
        s = json.loads(_calistir("oku").stdout)
        return s if isinstance(s, dict) else {"var": False}
    except (OSError, ValueError, subprocess.SubprocessError):
        return {"var": False}


def uygula(ayar):
    """Hata metni ya da ""."""
    m, h, r = istek(ayar)
    try:
        return "" if _calistir("uygula", str(m), str(h), r).returncode == 0 else "Bellek ışıkları ayarlanamadı."
    except (OSError, subprocess.SubprocessError):
        return "Bellek ışıkları ayarlanamadı."
