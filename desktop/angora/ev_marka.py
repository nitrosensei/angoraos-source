"""Ev: Home Assistant tümleştirme (marka) simgeleri.

Önce kullanıcının kendi Home Assistant'ı denenir (/api/brands/integration/<alan>/<resim>, yeni sürümler;
HA resmî marka sunucusundan kendisi indirip önbellekler). Eski sürümlerde bu yol yoktur; o zaman Home Assistant
arayüzünün de kullandığı brands.home-assistant.io'dan alınır. Sonuç ~/.cache/angora/ev/markalar altında
30 gün saklanır; simgesi olmayan alanlar boş bir ".yok" işaretiyle hatırlanır, böylece her açılışta yeniden
sorulmaz. Bu modüldeki işlevler arka iş parçacığında çağrılır."""
import os
import re
import time
import urllib.error
import urllib.request

ONBELLEK = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "angora", "ev", "markalar")
CDN = "https://brands.home-assistant.io"
OMUR = 30 * 24 * 3600
_ALAN = re.compile(r"^[a-z0-9_]+$")
_PNG = b"\x89PNG\r\n\x1a\n"
AJAN = "AngoraOS-Ev/1.0"


def gecerli(alan):
    return bool(alan) and bool(_ALAN.match(alan))


def _dosya(alan, koyu):
    return os.path.join(ONBELLEK, alan + ("_koyu" if koyu else "") + ".png")


def onbellekte(alan, koyu):
    """Önbellekteki dosya yolu, "" (simgesi yok, biliniyor) ya da None (bilinmiyor / eskimiş)."""
    if not gecerli(alan):
        return ""
    for yol, var in ((_dosya(alan, koyu), True), (os.path.join(ONBELLEK, alan + ".yok"), False)):
        try:
            if time.time() - os.path.getmtime(yol) < OMUR:
                return yol if var else ""
        except OSError:
            pass
    return None


def _al(url, basliklar=None, zaman=10):
    r = urllib.request.Request(url, headers=dict({"User-Agent": AJAN, "Accept": "image/png"}, **(basliklar or {})))
    try:
        with urllib.request.urlopen(r, timeout=zaman) as y:
            veri = y.read(2 * 1024 * 1024)
            return y.status, veri
    except urllib.error.HTTPError as e:
        return e.code, b""
    except (urllib.error.URLError, OSError, ValueError):
        return 0, b""


def indir(alan, koyu, taban="", erisim=""):
    """Simgeyi indirip yolunu döndürür; simgesi yoksa "" ; ağ yoksa None (sonra yeniden denenir)."""
    if not gecerli(alan):
        return ""
    resim = "dark_icon@2x.png" if koyu else "icon@2x.png"
    if taban and erisim:
        k, v = _al(taban.rstrip("/") + "/api/brands/integration/%s/%s?placeholder=no" % (alan, resim),
                   {"Authorization": "Bearer " + erisim})
        if k == 200 and v.startswith(_PNG):
            return _kaydet(alan, koyu, v)
    k, v = _al("%s/%s/%s" % (CDN, alan, resim))
    if k == 200 and v.startswith(_PNG):
        return _kaydet(alan, koyu, v)
    if k == 404:
        try:
            os.makedirs(ONBELLEK, exist_ok=True)
            open(os.path.join(ONBELLEK, alan + ".yok"), "wb").close()
        except OSError:
            pass
        return ""
    return None


def _kaydet(alan, koyu, veri):
    try:
        os.makedirs(ONBELLEK, exist_ok=True)
        yol = _dosya(alan, koyu)
        gecici = yol + ".tmp"
        with open(gecici, "wb") as f:
            f.write(veri)
        os.replace(gecici, yol)
        return yol
    except OSError:
        return None
