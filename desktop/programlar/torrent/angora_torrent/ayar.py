"""Ayarlar ve veri klasörü. Qt'ye bağlı değildir; bozuk ya da eksik alan varsayılana döner, açılışı hiç engellemez."""
import json
import os
import re

VARSAYILAN = {
    # Genel
    "klasor": "", "bitenKlasor": "", "izlenenKlasor": "", "eklerkenSor": True, "bildirim": True, "arkaplan": True, "uyanik": True,
    "varsayilanSirali": False, "onAyir": False,
    # Hız (KB/sn, 0 = sınırsız)
    "indirmeSinir": 0, "yuklemeSinir": 0, "yavasIndirme": 500, "yavasYukleme": 50, "yavasKip": False,
    "takvim": False, "takvimBas": "09:00", "takvimBit": "18:00", "takvimGunler": [0, 1, 2, 3, 4],
    # Bağlantı
    "port": 0, "portEsle": True, "enCokBaglanti": 400, "torrentBaglanti": 80, "yuklemeYuvasi": 0, "utp": True,
    "arabirim": "", "proxyTur": 0, "proxySunucu": "", "proxyPort": 1080, "proxyKullanici": "", "proxyParola": "",
    # Gizlilik
    "dht": True, "pex": True, "lsd": True, "sifreleme": 0, "anonim": False, "ipSuzgec": "",
    # Kuyruk ve paylaşım
    "etkinIndirme": 4, "etkinPaylasim": 6, "etkinToplam": 10, "oranSinir": 0.0, "sureSinir": 0,
}
SINIR = {"indirmeSinir": (0, 10_000_000), "yuklemeSinir": (0, 10_000_000), "yavasIndirme": (1, 10_000_000), "yavasYukleme": (1, 10_000_000),
         "port": (0, 65535), "enCokBaglanti": (10, 5000), "torrentBaglanti": (5, 2000), "yuklemeYuvasi": (0, 1000), "proxyTur": (0, 3),
         "proxyPort": (1, 65535), "sifreleme": (0, 2), "etkinIndirme": (1, 200), "etkinPaylasim": (0, 500), "etkinToplam": (1, 700),
         "oranSinir": (0.0, 1000.0), "sureSinir": (0, 1_000_000)}
SAAT = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")


def veri_dizini():
    d = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "AngoraOS", "torrent")
    os.makedirs(os.path.join(d, "torrentler"), mode=0o700, exist_ok=True)
    os.chmod(d, 0o700)
    return d


def indirilenler():
    """Masaüstünün İndirilenler klasörü (dile göre değişir); bulunamazsa ev klasörü altındaki Downloads."""
    yapi = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "user-dirs.dirs")
    try:
        with open(yapi, encoding="utf-8") as f:
            m = re.search(r'^XDG_DOWNLOAD_DIR="(.+)"', f.read(), re.M)
        if m:
            return m.group(1).replace("$HOME", os.path.expanduser("~"))
    except OSError:
        pass
    return os.path.expanduser("~/Downloads")


def duzelt(a):
    """Her alan kendi türünde ve sınırında; tanınmayan alan atılır."""
    s = dict(VARSAYILAN, takvimGunler=list(VARSAYILAN["takvimGunler"]))
    for k, v in (a.items() if isinstance(a, dict) else ()):
        if k not in s:
            continue
        ilk = VARSAYILAN[k]
        if isinstance(ilk, bool):
            if isinstance(v, bool):
                s[k] = v
        elif isinstance(ilk, (int, float)):
            if isinstance(v, (int, float)) and not isinstance(v, bool) and v == v and abs(v) != float("inf"):
                en_az, en_cok = SINIR[k]
                s[k] = type(ilk)(min(en_cok, max(en_az, v)))
        elif isinstance(ilk, list):
            if isinstance(v, list):
                s[k] = sorted({int(g) for g in v if isinstance(g, (int, float)) and 0 <= g <= 6})
        elif isinstance(v, str) and (not k.startswith("takvimB") or SAAT.match(v)):
            s[k] = v
    s["klasor"] = s["klasor"] or indirilenler()
    return s


def yaz_atomik(yol, veri):
    """Yarım kalan yazma eski dosyayı bozmaz. İçinde proxy parolası olabilir: yalnız sahibi okur."""
    gecici = yol + ".yeni"
    with os.fdopen(os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
        f.write(veri)
        f.flush()
        os.fsync(f.fileno())
    os.replace(gecici, yol)


def json_oku(yol):
    try:
        with open(yol, encoding="utf-8") as f:
            v = json.load(f)
        return v if isinstance(v, dict) else {}
    except (OSError, ValueError):
        return {}


def json_yaz(yol, v):
    yaz_atomik(yol, json.dumps(v, ensure_ascii=False, indent=1).encode())


def oku():
    return duzelt(json_oku(os.path.join(veri_dizini(), "ayar.json")))


def yaz(a):
    json_yaz(os.path.join(veri_dizini(), "ayar.json"), duzelt(a))


def takvimde(a, simdi):
    """Yavaş kip takvimi şu an geçerli mi. Gece yarısını aşan aralık (22:00–06:00) başladığı güne sayılır."""
    if not a["takvim"]:
        return False
    d = simdi.hour * 60 + simdi.minute
    bas, bit = (int(x[:2]) * 60 + int(x[3:]) for x in (a["takvimBas"], a["takvimBit"]))
    g = simdi.weekday()
    if bas <= bit:
        return g in a["takvimGunler"] and bas <= d < bit
    return (g in a["takvimGunler"] and d >= bas) or ((g - 1) % 7 in a["takvimGunler"] and d < bit)
