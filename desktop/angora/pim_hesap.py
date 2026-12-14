"""Kişiler, Takvim, Hatırlatıcılar ve Mesajlar hesapları (QML'de 'PimHesaplar'; Sistem Ayarları → İnternet Hesapları).

iCloud mantığı: veriler kullanıcının kendi hesabında, açık standartlarla durur; bu bilgisayar ve (ileride) telefon
aynı hesaba bağlanıp eşitler. Kişiler → CardDAV, Takvim/Hatırlatıcılar → CalDAV, Mesajlar → Matrix (uçtan uca şifreli).

  ~/.config/angora/pim-hesaplar.json   hesapların açık bilgileri (sağlayıcı, kullanıcı, sunucu adresleri, açık hizmetler)
  Secret Service (gizli.py)            parola / uygulama parolası / OAuth belirteci / Matrix erişim belirteci

Dosya izlenir: Ayarlar'da eklenen hesap Kişiler/Takvim/Mesajlar'da hemen görünür (ayrı süreçler).
"Angora Hesabı" (Nitrobyte'ın barındıracağı sunucu) hazır olduğunda yalnız ANGORA_HESABI doldurulur."""
import base64
import hashlib
import http.server
import json
import os
import secrets
import socket
import threading
import time
import urllib.parse
import uuid

import requests
from PySide6.QtCore import QObject, Signal, Slot, Property, QFileSystemWatcher, QTimer

from . import gizli
from .araclar import AYAR_DIZINI
from .servis import arka, baslat_arka

DOSYA = os.path.join(AYAR_DIZINI, "pim-hesaplar.json")
AJAN = "AngoraOS/1.0"

# ── Angora Hesabı: tek yer. Sunucu hazır olunca adresler buraya (ya da /etc/angora/angora-hesabi.json) yazılır;
# boşken seçenek hiç gösterilmez (yarım özellik yok). {"dav": "https://…", "matrix": "https://…"}
ANGORA_HESABI = {"dav": "", "matrix": ""}
for _y in ("/etc/angora/angora-hesabi.json",):
    try:
        with open(_y, encoding="utf-8") as _f:
            ANGORA_HESABI.update({k: v for k, v in json.load(_f).items() if k in ANGORA_HESABI and isinstance(v, str)})
    except (OSError, ValueError):
        pass

VARSAYILAN_MATRIX = "matrix.org"

# Google'ın CardDAV/CalDAV'ı yalnız OAuth ile çalışır; istemci kimliği dağıtımla gelir (Google Cloud'da kayıtlı
# "Masaüstü uygulaması" istemcisi). Dosya yoksa Google seçeneği listelenmez.
GOOGLE_ISTEMCI = ("/etc/angora/oauth/google.json", "/usr/share/angora/oauth/google.json")
GOOGLE_KAPSAM = "openid email https://www.googleapis.com/auth/carddav https://www.googleapis.com/auth/calendar"


def _google_istemci():
    for y in (os.path.join(AYAR_DIZINI, "oauth", "google.json"),) + GOOGLE_ISTEMCI:
        try:
            with open(y, encoding="utf-8") as f:
                j = json.load(f)
            j = j.get("installed", j)
            if j.get("client_id"):
                return j
        except (OSError, ValueError):
            continue
    return None


def _alan(ad, etiket, tur="metin", **ek):
    d = {"ad": ad, "etiket": etiket, "tur": tur, "ipucu": "", "varsayilan": ""}
    d.update(ek)
    return d


# yontem: form (bilgileri yaz) | nextcloud (tarayıcıda onay, Login Flow v2) | google (OAuth) | matrix (tarayıcı ya da parola)
# hizmetler: bu sağlayıcının sunabildikleri; logo: simgeler/servis altındaki gömülü SVG
SAGLAYICILAR = [
    {"kimlik": "icloud", "ad": "iCloud", "aciklama": "Apple kişileri, takvimleri ve hatırlatıcıları", "logo": "icloud",
     "renk": "#3693F3", "yontem": "form", "hizmetler": ["kisiler", "takvim", "hatirlatici", "notlar"],
     "carddav": "https://contacts.icloud.com", "caldav": "https://caldav.icloud.com",
     "not": "Apple, başka uygulamalar için uygulamaya özel parola ister. appleid.apple.com → Oturum Açma ve Güvenlik → "
            "Uygulamaya Özel Parolalar bölümünden bir parola oluşturup buraya yapıştırın.",
     "baglanti": "https://account.apple.com/account/manage",
     "alanlar": [_alan("kullanici", "Apple Kimliği (e-posta)"), _alan("parola", "Uygulamaya özel parola", "parola", ipucu="xxxx-xxxx-xxxx-xxxx")]},
    {"kimlik": "google", "ad": "Google", "aciklama": "Google Kişiler ve Google Takvim", "logo": "google", "renk": "#4285F4",
     "yontem": "google", "hizmetler": ["kisiler", "takvim"],
     "carddav": "https://www.googleapis.com/.well-known/carddav", "caldav": "https://apidata.googleusercontent.com/caldav/v2/",
     "not": "Oturum tarayıcınızda açılır; parolanız Angora'ya ulaşmaz.", "alanlar": []},
    {"kimlik": "nextcloud", "ad": "Nextcloud", "aciklama": "Kendi bulut sunucunuz", "logo": "nextcloud", "renk": "#0082C9",
     "yontem": "nextcloud", "hizmetler": ["kisiler", "takvim", "hatirlatici", "notlar"],
     "not": "Sunucu adresini yazın; giriş tarayıcınızda onaylanır ve Angora'ya ayrı bir uygulama parolası verilir.",
     "alanlar": [_alan("sunucu", "Sunucu adresi", ipucu="https://bulut.ornek.com")]},
    {"kimlik": "fastmail", "ad": "Fastmail", "aciklama": "Fastmail kişileri ve takvimleri", "logo": "fastmail", "renk": "#0067B9",
     "yontem": "form", "hizmetler": ["kisiler", "takvim", "hatirlatici", "notlar"],
     "carddav": "https://carddav.fastmail.com", "caldav": "https://caldav.fastmail.com",
     "not": "Fastmail → Ayarlar → Gizlilik ve Güvenlik → Uygulama parolaları bölümünden “Kişiler ve takvimler” için parola oluşturun; Notlar için e-posta (IMAP) erişimini de seçin.",
     "baglanti": "https://app.fastmail.com/settings/security/apps",
     "alanlar": [_alan("kullanici", "E-posta"), _alan("parola", "Uygulama parolası", "parola")]},
    {"kimlik": "dav", "ad": "Diğer (CardDAV / CalDAV)", "aciklama": "Radicale, Baïkal, mailbox.org, Posteo, Zoho…", "logo": "dav",
     "renk": "#5E5CE6", "yontem": "form", "hizmetler": ["kisiler", "takvim", "hatirlatici"],
     "not": "Çoğu sunucuda yalnız alan adını yazmak yeter; adres kendiliğinden bulunur.",
     "alanlar": [_alan("sunucu", "Sunucu adresi", ipucu="https://dav.ornek.com"), _alan("kullanici", "Kullanıcı adı"),
                 _alan("parola", "Parola", "parola")]},
    {"kimlik": "matrix", "ad": "Matrix", "aciklama": "Uçtan uca şifreli mesajlaşma (Element ile aynı ağ)", "logo": "matrix",
     "renk": "#0DBD8B", "yontem": "matrix", "hizmetler": ["mesajlar"],
     "not": "Hesabınız yoksa matrix.org'da ücretsiz açabilirsiniz. Mesajlarınız uçtan uca şifrelenir.",
     "baglanti": "https://app.element.io/#/register",
     "alanlar": [_alan("sunucu", "Sunucu", varsayilan=VARSAYILAN_MATRIX, ipucu=VARSAYILAN_MATRIX),
                 _alan("kullanici", "Kullanıcı adı", ipucu="@ad:matrix.org ya da yalnız ad"), _alan("parola", "Parola", "parola")]},
]
if ANGORA_HESABI["dav"] or ANGORA_HESABI["matrix"]:
    SAGLAYICILAR.insert(0, {
        "kimlik": "angora", "ad": "Angora Hesabı", "aciklama": "Kişiler, takvim ve mesajlar tek hesapta", "logo": "angora",
        "renk": "#111111", "yontem": "form",
        "hizmetler": (["kisiler", "takvim", "hatirlatici"] if ANGORA_HESABI["dav"] else []) + (["mesajlar"] if ANGORA_HESABI["matrix"] else []),
        "carddav": ANGORA_HESABI["dav"], "caldav": ANGORA_HESABI["dav"], "matrix": ANGORA_HESABI["matrix"],
        "not": "", "alanlar": [_alan("kullanici", "Kullanıcı adı ya da e-posta"), _alan("parola", "Parola", "parola")]})
HIZMET_ADLARI = {"kisiler": "Kişiler", "takvim": "Takvim", "hatirlatici": "Hatırlatıcılar", "notlar": "Notlar", "mesajlar": "Mesajlar"}


def _yerel_logo(ad):
    yerel = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "simgeler", "servis"))
    kok = yerel if os.path.isdir(yerel) else "/usr/share/angora/servis"
    return (kok.replace("\\", "/") + "/" + ad + ".svg")


def saglayicilar():
    google = _google_istemci() is not None
    l = []
    for s in SAGLAYICILAR:
        if s["kimlik"] == "google" and not google:
            continue
        l.append(dict(s, logoYolu=_yerel_logo(s["logo"])))
    return l


def _saglayici(kimlik):
    return next((s for s in SAGLAYICILAR if s["kimlik"] == kimlik), None)


# ── Dosya ───────────────────────────────────────────────────────
def oku():
    try:
        with open(DOSYA, encoding="utf-8") as f:
            return list(json.load(f).get("hesaplar", []))
    except (OSError, ValueError):
        return []


def _yaz(hesaplar):
    os.makedirs(AYAR_DIZINI, exist_ok=True)
    g = DOSYA + ".yeni"
    with open(g, "w", encoding="utf-8") as f:
        json.dump({"surum": 1, "hesaplar": hesaplar}, f, ensure_ascii=False, indent=2)
    os.chmod(g, 0o600)
    os.replace(g, DOSYA)


def hizmet_hesaplari(hizmet):
    """Bu hizmet açık olan hesaplar (Kişiler/Takvim/Mesajlar arka uçları kullanır)."""
    return [h for h in oku() if (h.get("hizmetler") or {}).get(hizmet)]


def hesap(kimlik):
    return next((h for h in oku() if h.get("kimlik") == kimlik), None)


def hesap_guncelle(kimlik, **alanlar):
    l = oku()
    for h in l:
        if h.get("kimlik") == kimlik:
            h.update(alanlar)
    _yaz(l)


# ── Kimlik bilgisi ──────────────────────────────────────────────
def sir(h):
    return gizli.oku("hesap", h["kimlik"], json_mu=True) or {}


def dav_oturumu(h):
    """Bu hesabın CardDAV/CalDAV oturumu (dav.Oturum). Google'da erişim belirteci gerektikçe yenilenir."""
    from . import dav
    s = sir(h)
    if h.get("saglayici") == "google":
        durum = {"s": s}

        def belirtec():
            x = durum["s"]
            if x.get("access_token") and x.get("bitis", 0) > time.time() + 60:
                return x["access_token"]
            x = _google_yenile(h, x)
            durum["s"] = x
            return x["access_token"]
        return dav.Oturum(belirtec_fn=belirtec)
    return dav.Oturum(s.get("kullanici") or h.get("kullanici", ""), s.get("parola", ""))


def _google_yenile(h, s):
    ist = _google_istemci()
    if not ist or not s.get("refresh_token"):
        raise gizli.GizliHata("Google oturumu yenilenemedi. Hesabı yeniden ekleyin.")
    r = requests.post("https://oauth2.googleapis.com/token", timeout=20, data={
        "client_id": ist["client_id"], "client_secret": ist.get("client_secret", ""),
        "grant_type": "refresh_token", "refresh_token": s["refresh_token"]})
    if r.status_code != 200:
        raise gizli.GizliHata("Google oturumunun süresi dolmuş. Hesabı yeniden ekleyin.")
    j = r.json()
    s = dict(s, access_token=j["access_token"], bitis=time.time() + int(j.get("expires_in", 3600)))
    gizli.sakla("hesap", h["kimlik"], s, f"AngoraOS: {h.get('ad', 'Google')} ({h.get('kullanici', '')})")
    return s


# ── Tarayıcıdan geri dönüş (OAuth, Matrix SSO) ───────────────────
class _GeriDonus:
    """127.0.0.1'de rastgele bir bağlantı noktası dinler; tarayıcı yönlendirmesinin sorgu parametrelerini yakalar."""

    def __init__(self):
        sinif = self

        class Isleyici(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query))
                if not q:
                    self.send_response(404)
                    self.end_headers()
                    return
                sinif.sonuc = q
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write("<!doctype html><meta charset=utf-8><title>AngoraOS</title><body style='font:16px sans-serif;"
                                 "text-align:center;padding-top:80px'><h2>Giriş tamamlandı</h2><p>Bu sekmeyi kapatıp "
                                 "AngoraOS'a dönebilirsiniz.</p>".encode())

            def log_message(self, *a):
                pass
        self.sonuc = None
        self.iptal = False
        self.sunucu = http.server.HTTPServer(("127.0.0.1", 0), Isleyici)
        self.sunucu.timeout = 0.5
        self.adres = f"http://127.0.0.1:{self.sunucu.server_address[1]}/"

    def bekle(self, sure=600):
        son = time.time() + sure
        try:
            while self.sonuc is None and not self.iptal and time.time() < son:
                self.sunucu.handle_request()
        finally:
            self.sunucu.server_close()
        return self.sonuc


def tarayicida_ac(url):
    baslat_arka(["xdg-open", url])


# ── Matrix ──────────────────────────────────────────────────────
def matrix_sunucu_bul(ad):
    """'matrix.org' ya da 'https://…' → istemci API'sinin taban adresi (.well-known/matrix/client ile)."""
    ad = (ad or VARSAYILAN_MATRIX).strip().rstrip("/")
    if ad.startswith("@") and ":" in ad:
        ad = ad.split(":", 1)[1]
    taban = ad if ad.startswith(("http://", "https://")) else "https://" + ad
    try:
        r = requests.get(taban + "/.well-known/matrix/client", timeout=15, headers={"User-Agent": AJAN})
        if r.status_code == 200:
            hs = (r.json().get("m.homeserver") or {}).get("base_url")
            if hs:
                return hs.rstrip("/")
    except (requests.RequestException, ValueError):
        pass
    try:
        r = requests.get(taban + "/_matrix/client/versions", timeout=15, headers={"User-Agent": AJAN})
        if r.status_code == 200 and "versions" in r.json():
            return taban
    except (requests.RequestException, ValueError):
        pass
    raise ValueError("Bu adreste bir Matrix sunucusu bulunamadı.")


def matrix_yontemleri(hs):
    r = requests.get(hs + "/_matrix/client/v3/login", timeout=15, headers={"User-Agent": AJAN})
    return [f.get("type") for f in (r.json().get("flows") or [])] if r.status_code == 200 else []


def _cihaz_adi():
    return f"AngoraOS ({socket.gethostname()})"


def matrix_giris(hs, govde):
    govde = dict(govde, initial_device_display_name=_cihaz_adi())
    r = requests.post(hs + "/_matrix/client/v3/login", json=govde, timeout=30, headers={"User-Agent": AJAN})
    if r.status_code == 403:
        raise ValueError("Kullanıcı adı ya da parola yanlış.")
    if r.status_code == 429:
        raise ValueError("Çok fazla deneme yapıldı. Biraz sonra yeniden deneyin.")
    if r.status_code != 200:
        try:
            ileti = r.json().get("error") or ""
        except ValueError:
            ileti = ""
        raise ValueError(ileti or f"Giriş yapılamadı ({r.status_code}).")
    return r.json()


# ── QML nesnesi ─────────────────────────────────────────────────
class PimHesaplar(QObject):
    hesaplarDegisti = Signal()
    eklemeDurumu = Signal(str, str)       # bekliyor|tarayici|basarili|hatali|iptal, ileti (başarıda hesap kimliği)

    def __init__(self):
        super().__init__()
        self._hesaplar = oku()
        self._geri = None
        self._iptal = False
        self._sure = False
        self._izleyici = QFileSystemWatcher(self)
        self._izleyici.directoryChanged.connect(lambda _y: self._gecikme.start())
        self._izleyici.fileChanged.connect(lambda _y: self._gecikme.start())
        self._gecikme = QTimer(self)
        self._gecikme.setSingleShot(True)
        self._gecikme.setInterval(300)
        self._gecikme.timeout.connect(self.yenile)
        self._izle()

    def _izle(self):
        os.makedirs(AYAR_DIZINI, exist_ok=True)
        if AYAR_DIZINI not in self._izleyici.directories():
            self._izleyici.addPath(AYAR_DIZINI)
        if os.path.exists(DOSYA) and DOSYA not in self._izleyici.files():
            self._izleyici.addPath(DOSYA)

    @Slot()
    def yenile(self):
        self._hesaplar = oku()
        self._izle()
        self.hesaplarDegisti.emit()

    def _gorunum(self, h):
        s = _saglayici(h.get("saglayici")) or {}
        hz = h.get("hizmetler") or {}
        return {"kimlik": h["kimlik"], "saglayici": h.get("saglayici", ""), "ad": s.get("ad", h.get("saglayici", "")),
                "kullanici": h.get("kullanici", ""), "renk": s.get("renk", "#8E8E93"), "logo": _yerel_logo(s.get("logo", "dav")),
                "sunulan": [{"kimlik": k, "ad": HIZMET_ADLARI[k], "acik": bool(hz.get(k, k == "notlar"))} for k in s.get("hizmetler", [])
                            if k in HIZMET_ADLARI],
                "ozet": ", ".join(HIZMET_ADLARI[k] for k in s.get("hizmetler", []) if hz.get(k, k == "notlar")) or "Etkin özellik yok"}

    hesaplar = Property("QVariantList", lambda s: [s._gorunum(h) for h in s._hesaplar], notify=hesaplarDegisti)
    saglayicilar = Property("QVariantList", lambda s: saglayicilar(), notify=hesaplarDegisti)
    sirDeposu = Property(bool, lambda s: gizli.kullanilabilir(), notify=hesaplarDegisti)

    @Slot(str, result="QVariantMap")
    def saglayici(self, kimlik):
        return next((x for x in saglayicilar() if x["kimlik"] == kimlik), {})

    @Slot(str, str, bool)
    def hizmetAyarla(self, kimlik, hizmet, acik):
        l = oku()
        for h in l:
            if h.get("kimlik") == kimlik:
                h.setdefault("hizmetler", {})[hizmet] = acik
        _yaz(l)
        self.yenile()

    @Slot(str)
    def sil(self, kimlik):
        h = hesap(kimlik)
        if not h:
            return

        def is_():
            try:
                gizli.sil("hesap", kimlik)
            except gizli.GizliHata:
                pass
            if h.get("saglayici") == "matrix" or (h.get("matrix") or {}).get("belirtec_var"):
                try:     # sunucudaki oturumu (bu cihazı) kapat
                    m = h.get("matrix") or {}
                    s = sir(h)
                    if s.get("access_token") and m.get("sunucu"):
                        requests.post(m["sunucu"] + "/_matrix/client/v3/logout", timeout=10,
                                      headers={"Authorization": "Bearer " + s["access_token"]})
                except requests.RequestException:
                    pass
            _yaz([x for x in oku() if x.get("kimlik") != kimlik])
        arka(is_, lambda _r: self.yenile())

    # ── Ekleme ─────────────────────────────────────────────────
    @Slot()
    def iptal(self):
        self._iptal = True
        if self._geri:
            self._geri.iptal = True

    @Slot(str, "QVariantMap", result=str)
    def ekle(self, saglayici, degerler):
        """Hata iletisi döner; boşsa işlem başladı, sonuç eklemeDurumu ile gelir."""
        s = _saglayici(saglayici)
        if not s:
            return "Bilinmeyen hizmet."
        if self._sure:
            return "Başka bir hesap ekleme işlemi sürüyor."
        if not gizli.kullanilabilir():
            return "Parola deposu (anahtarlık) kullanılamıyor; hesap güvenle saklanamaz."
        d = {k: str(v or "").strip() for k, v in dict(degerler).items()}
        for a in s["alanlar"]:
            if s["yontem"] == "matrix" and a["ad"] in ("parola", "kullanici") and not d.get("parola"):
                continue        # Matrix: tarayıcıyla girişte kullanıcı adı ve parola tarayıcıda girilir
            if not d.get(a["ad"]) and not a.get("varsayilan"):
                return a["etiket"] + " gerekli."
        self._sure, self._iptal = True, False
        is_ = {"form": self._form, "nextcloud": self._nextcloud, "google": self._google, "matrix": self._matrix}[s["yontem"]]
        self.eklemeDurumu.emit("bekliyor", "")

        def calis():
            try:
                return ("basarili", is_(s, d))
            except Exception as e:      # ağ, kimlik, sunucu… hepsi kullanıcıya düz bir cümleyle döner
                return ("iptal", "") if self._iptal else ("hatali", str(e) or "Hesap eklenemedi.")

        def bitti(r):
            self._sure = False
            self._geri = None
            r = r or ("hatali", "Hesap eklenemedi.")
            if r[0] == "basarili":
                self.yenile()
            self.eklemeDurumu.emit(r[0], r[1])
        arka(calis, bitti)
        return ""

    def _kaydet(self, s, kullanici, sir_, **ek):
        kimlik = s["kimlik"] + "-" + uuid.uuid4().hex[:8]
        gizli.sakla("hesap", kimlik, sir_, f"AngoraOS: {s['ad']} ({kullanici})")
        h = {"kimlik": kimlik, "saglayici": s["kimlik"], "kullanici": kullanici, "eklenme": time.time(),
             "hizmetler": {k: True for k in s["hizmetler"]}}
        h.update(ek)
        l = [x for x in oku() if not (x.get("saglayici") == s["kimlik"] and x.get("kullanici") == kullanici)]
        _yaz(l + [h])
        return kimlik

    def _dav_dogrula(self, s, sunucu_kart, sunucu_takvim, o):
        """Keşif: en az bir hizmet bulunmalı. {carddav: ev, caldav: ev}"""
        from . import dav
        ek, hata = {}, None
        for tur, adres in (("carddav", sunucu_kart), ("caldav", sunucu_takvim)):
            if not adres:
                continue
            try:
                ek[tur] = dav.kesfet(adres, tur, o)
            except dav.DavHata as e:
                if e.kod in (401, 403):
                    raise ValueError("Kullanıcı adı ya da parola kabul edilmedi.")
                hata = e
        if not ek:
            raise ValueError(str(hata) if hata else "Sunucuda kişi ya da takvim hizmeti bulunamadı.")
        return ek

    def _form(self, s, d):
        from . import dav
        kullanici, parola = d.get("kullanici", ""), d.get("parola", "")
        sunucu = d.get("sunucu", "")
        o = dav.Oturum(kullanici, parola)
        ek = self._dav_dogrula(s, s.get("carddav") or sunucu, s.get("caldav") or sunucu, o)
        hz = {k: (k == "kisiler" and "carddav" in ek) or (k in ("takvim", "hatirlatici") and "caldav" in ek) or k == "notlar" for k in s["hizmetler"]}
        kimlik = self._kaydet(s, kullanici, {"kullanici": kullanici, "parola": parola}, sunucu=sunucu, **ek)
        hesap_guncelle(kimlik, hizmetler=hz)
        return kimlik

    def _nextcloud(self, s, d):
        """Nextcloud Login Flow v2: kullanıcı tarayıcıda onaylar, sunucu Angora'ya ayrı bir uygulama parolası verir."""
        from . import dav
        sunucu = d["sunucu"].rstrip("/")
        if not sunucu.startswith(("http://", "https://")):
            sunucu = "https://" + sunucu
        try:
            r = requests.post(sunucu + "/index.php/login/v2", timeout=20, headers={"User-Agent": "AngoraOS Kişiler ve Takvim"})
        except requests.RequestException:
            raise ValueError("Sunucuya bağlanılamadı. Adresi denetleyin.")
        if r.status_code != 200:
            raise ValueError("Bu adreste Nextcloud bulunamadı.")
        j = r.json()
        tarayicida_ac(j["login"])
        self.eklemeDurumu.emit("tarayici", "")
        son = time.time() + 600
        while time.time() < son and not self._iptal:
            time.sleep(2)
            p = requests.post(j["poll"]["endpoint"], data={"token": j["poll"]["token"]}, timeout=20)
            if p.status_code == 200:
                b = p.json()
                o = dav.Oturum(b["loginName"], b["appPassword"])
                taban = b["server"].rstrip("/") + "/remote.php/dav"
                ek = self._dav_dogrula(s, taban, taban, o)
                return self._kaydet(s, b["loginName"] + "@" + urllib.parse.urlsplit(b["server"]).netloc,
                                    {"kullanici": b["loginName"], "parola": b["appPassword"]}, sunucu=b["server"], **ek)
        raise ValueError("İptal edildi." if self._iptal else "Onay zamanında gelmedi.")

    def _google(self, s, d):
        from . import dav
        ist = _google_istemci()
        if not ist:
            raise ValueError("Google girişi bu sistemde yapılandırılmamış.")
        self._geri = _GeriDonus()
        dogrulayici = secrets.token_urlsafe(64)
        meydan = base64.urlsafe_b64encode(hashlib.sha256(dogrulayici.encode()).digest()).decode().rstrip("=")
        durum = secrets.token_urlsafe(16)
        tarayicida_ac("https://accounts.google.com/o/oauth2/v2/auth?" + urllib.parse.urlencode({
            "client_id": ist["client_id"], "redirect_uri": self._geri.adres, "response_type": "code", "scope": GOOGLE_KAPSAM,
            "code_challenge": meydan, "code_challenge_method": "S256", "access_type": "offline", "prompt": "consent",
            "state": durum}))
        self.eklemeDurumu.emit("tarayici", "")
        q = self._geri.bekle()
        if not q or q.get("state") != durum or "code" not in q:
            raise ValueError("İptal edildi." if self._iptal or not q else "Google girişi tamamlanmadı.")
        r = requests.post("https://oauth2.googleapis.com/token", timeout=20, data={
            "client_id": ist["client_id"], "client_secret": ist.get("client_secret", ""), "code": q["code"],
            "code_verifier": dogrulayici, "grant_type": "authorization_code", "redirect_uri": self._geri.adres})
        if r.status_code != 200:
            raise ValueError("Google girişi doğrulanamadı.")
        j = r.json()
        eposta = requests.get("https://openidconnect.googleapis.com/v1/userinfo", timeout=20,
                              headers={"Authorization": "Bearer " + j["access_token"]}).json().get("email", "")
        sir_ = {"access_token": j["access_token"], "refresh_token": j.get("refresh_token", ""),
                "bitis": time.time() + int(j.get("expires_in", 3600))}
        o = dav.Oturum(belirtec_fn=lambda: sir_["access_token"])
        ek = self._dav_dogrula(s, s["carddav"], s["caldav"], o)
        return self._kaydet(s, eposta, sir_, **ek)

    def _matrix(self, s, d):
        hs = matrix_sunucu_bul(d.get("sunucu") or s.get("matrix") or VARSAYILAN_MATRIX)
        kullanici, parola = d.get("kullanici", ""), d.get("parola", "")
        if parola:
            j = matrix_giris(hs, {"type": "m.login.password", "identifier": {"type": "m.id.user", "user": kullanici},
                                  "password": parola})
        else:
            if "m.login.sso" not in matrix_yontemleri(hs):
                raise ValueError("Bu sunucu tarayıcıyla girişi desteklemiyor; parolanızı yazın.")
            self._geri = _GeriDonus()
            tarayicida_ac(hs + "/_matrix/client/v3/login/sso/redirect?" + urllib.parse.urlencode({"redirectUrl": self._geri.adres}))
            self.eklemeDurumu.emit("tarayici", "")
            q = self._geri.bekle()
            if not q or "loginToken" not in q:
                raise ValueError("İptal edildi." if self._iptal or not q else "Giriş tamamlanmadı.")
            j = matrix_giris(hs, {"type": "m.login.token", "token": q["loginToken"]})
        hs = ((j.get("well_known") or {}).get("m.homeserver") or {}).get("base_url", hs).rstrip("/")
        return self._kaydet(s, j["user_id"], {"access_token": j["access_token"]},
                            matrix={"sunucu": hs, "kullanici_kimligi": j["user_id"], "cihaz": j["device_id"]})

    @Slot(str, result="QVariantMap")
    def matrixYontem(self, sunucu):
        """Arayüz için: sunucu tarayıcıyla girişi destekliyor mu? (engelleyici değil: sonucu matrixYontemGeldi ile döner)"""
        def is_():
            try:
                hs = matrix_sunucu_bul(sunucu)
                return {"sunucu": sunucu, "sso": "m.login.sso" in matrix_yontemleri(hs), "hata": ""}
            except Exception as e:
                return {"sunucu": sunucu, "sso": False, "hata": str(e)}
        arka(is_, lambda r: self.matrixYontemGeldi.emit(r or {}))
        return {}

    matrixYontemGeldi = Signal("QVariantMap")
