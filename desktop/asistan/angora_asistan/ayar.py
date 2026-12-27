"""Asistan ayarları: Angora ayar dosyasında (~/.config/angora/ayarlar.json) "asistan" anahtarı altında.

Ağ sunucusunun API anahtarı ayar dosyasına yazılmaz: ayrı, yalnız kullanıcının okuyabildiği bir dosyada durur
(~/.config/angora/asistan-anahtar, 0600).

arka_uc:
  ""       ilk açılış: kullanıcıya henüz sorulmadı. Bu sırada davranış "kapali" ile aynıdır (hiçbir veri dışarı gitmez).
  "kapali" yalnız yerel komut eşleme (niyet.py); model yok.
  "yerel"  bu bilgisayarda küçük model (llama.cpp); ilk istekte yüklenir, boşta kalınca bellekten atılır.
  "ag"     ağdaki bir Kuzgun / OpenAI uyumlu sunucu (ag_adres).
  "kuzgun" NitroByte'ın Kuzgun hizmeti (ücretsiz hesap). Giriş Kuzgun CLI'nin cihaz koduyla yapılır (`kuzgun giris`);
           adres ve anahtar CLI'nin kendi dosyasından (~/.kuzgun/ayarlar.json, 0600) okunur, burada saklanmaz.
"""
import json
import os

ARKA_UCLAR = ("kapali", "yerel", "ag", "kuzgun")
KUZGUN_SUNUCU = "https://kuzgun.nitrobyte.com.tr"

VARSAYILAN = {
    "arka_uc": "",
    "ag_adres": "",
    "ag_model": "",
    "sesli_yanit": False,       # yanıtı sesli de oku (varsayılan: yalnız yazılı)
    "eller_serbest": True,      # sesle sorulan soruda yanıt okununca yeniden dinle
    "uyandirma": False,         # "Kuzgun" uyandırma sözcüğü (varsayılan KAPALI)
    "model_bosta_sn": 300,      # yerel model bu kadar boşta kalınca bellekten atılır
    "hizmet_bosta_sn": 600,     # katman kapalı, model yok, uyandırma kapalıyken hizmet bu kadar sonra kendini kapatır
    "gecmis": True,             # sohbet geçmişi yerelde tutulsun
    "menu_simgesi": True,       # menü çubuğunda simge
}

_EV_AYAR = os.path.expanduser("~/.config/angora")
ANAHTAR_DOSYASI = os.path.join(_EV_AYAR, "asistan-anahtar")


def _angora():
    try:
        from angora import araclar
        return araclar
    except ImportError:
        return None


def _ham_oku():
    a = _angora()
    if a is not None:
        return a.ayar_oku()
    try:
        with open(os.path.join(_EV_AYAR, "ayarlar.json"), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def oku():
    d = dict(VARSAYILAN)
    kayit = _ham_oku().get("asistan")
    if isinstance(kayit, dict):
        d.update({k: v for k, v in kayit.items() if k in VARSAYILAN})
    if d["arka_uc"] not in ARKA_UCLAR:
        d["arka_uc"] = ""
    return d


def yaz(degisiklik):
    """Yalnız bilinen anahtarlar yazılır; Angora'nın diğer ayarlarına dokunulmaz."""
    a = _angora()
    tum = _ham_oku()
    mevcut = dict(tum.get("asistan") or {})
    for k, v in degisiklik.items():
        if k in VARSAYILAN:
            mevcut[k] = v
    tum["asistan"] = mevcut
    if a is not None:
        a.ayar_yaz(tum)
    else:
        os.makedirs(_EV_AYAR, exist_ok=True)
        yol = os.path.join(_EV_AYAR, "ayarlar.json")
        with open(yol + ".yeni", "w", encoding="utf-8") as f:
            json.dump(tum, f, ensure_ascii=False, indent=2)
        os.replace(yol + ".yeni", yol)
    return oku()


def etkin_arka_uc(d=None):
    d = d or oku()
    return d["arka_uc"] if d["arka_uc"] in ("yerel", "ag", "kuzgun") else "kapali"


def kuzgun_ev():
    return os.environ.get("KUZGUN_EV") or os.path.expanduser("~/.kuzgun")


def kuzgun_hesabi():
    """Kuzgun CLI'nin girişi: {"api", "anahtar"} ya da None (giriş yapılmamış)."""
    try:
        with open(os.path.join(kuzgun_ev(), "ayarlar.json"), encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    if not isinstance(d, dict):
        return None
    anahtar = d.get("api_anahtari") or ""
    api = (d.get("api") or "").rstrip("/")
    if not anahtar or not api.startswith(("https://", "http://")):
        return None
    return {"api": api, "anahtar": anahtar}


def anahtar_oku():
    try:
        with open(ANAHTAR_DOSYASI, encoding="utf-8") as f:
            return f.read().strip()
    except OSError:
        return ""


def anahtar_yaz(deger):
    os.makedirs(_EV_AYAR, exist_ok=True)
    if not deger:
        try:
            os.unlink(ANAHTAR_DOSYASI)
        except OSError:
            pass
        return
    fd = os.open(ANAHTAR_DOSYASI, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(deger.strip())
