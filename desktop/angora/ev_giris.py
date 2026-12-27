"""Ev: Home Assistant'ı bulma, oturum açma ve belirteçleri saklama.

• Keşif: yerel ağda mDNS _home-assistant._tcp (python3-zeroconf; yoksa avahi-browse).
• Oturum: Home Assistant'ın yerel uygulamalar için resmî OAuth2 / IndieAuth akışı. Tarayıcıda HA'nın kendi giriş
  sayfası açılır; yanıt yalnız oturum açarken dinlenen geçici bir yerel adrese (http://127.0.0.1:<kapı>/ev) döner,
  sonra dinleyici kapanır. İsteğe bağlı olarak HA profil sayfasından alınan uzun ömürlü erişim belirteci yapıştırılabilir.
• Saklama: belirteçler Secret Service anahtarlığında (python3-secretstorage), asla düz dosyada değil.
Hiçbir şey bizim sunucularımızdan geçmez; tüm trafik kullanıcının kendi Home Assistant'ına gider."""
import json
import os
import re
import secrets
import shutil
import ssl
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

from PySide6.QtCore import QObject, QTimer, Signal
from PySide6.QtNetwork import QHostAddress, QTcpServer

# Ev uygulamasının istemci kimliği (IndieAuth). Bu adreste yayımlanan sayfa (site: web/src/kok/ev/index.html) yönlendirme adreslerini
# <link rel="redirect_uri" href="http://127.0.0.1:47801/ev"> … biçiminde listeler; HA bunu doğrular.
# HA bu adrese ulaşamazsa (internetsiz ev ağı) istemci kimliği olarak yerel geri dönüş adresi kullanılır.
ISTEMCI_KIMLIGI = "https://angora.org.tr/ev/"
YONLENDIRME_PORTLARI = (47801, 47802, 47803)
YONLENDIRME_YOLU = "/ev"
GIRIS_ZAMAN_ASIMI = 10 * 60 * 1000
VARSAYILAN_ADRES = "http://homeassistant.local:8123"
AJAN = "AngoraOS-Ev/1.0"


class AnahtarlikYok(Exception):
    pass


def adres_duzelt(metin):
    """"homeassistant.local" → "http://homeassistant.local:8123"; sondaki / ve /lovelace… atılır."""
    m = (metin or "").strip()
    if not m:
        return ""
    if "://" not in m:
        m = "http://" + m
    u = urllib.parse.urlsplit(m)
    if not u.hostname:
        return ""
    kapi = u.port
    host = u.hostname if ":" not in u.hostname else "[" + u.hostname + "]"
    if kapi is None and u.scheme == "http" and not re.search(r"\.(ui\.nabu\.casa|duckdns\.org)$", u.hostname):
        kapi = 8123
    netloc = host + (":%d" % kapi if kapi else "")
    yol = u.path.rstrip("/")
    if re.match(r"^/(lovelace|dashboard|config|profile|history|logbook|map|energy|media-browser|todo)(/|$)", yol):
        yol = ""
    return urllib.parse.urlunsplit((u.scheme, netloc, yol, "", ""))


def _http(yontem, url, veri=None, json_veri=None, zaman=15):
    """(kod, gövde-metin). Ağ hatasında kod 0, sertifika hatasında -1."""
    basliklar = {"User-Agent": AJAN, "Accept": "application/json"}
    govde = None
    if json_veri is not None:
        govde = json.dumps(json_veri).encode()
        basliklar["Content-Type"] = "application/json"
    elif veri is not None:
        govde = urllib.parse.urlencode(veri).encode()
        basliklar["Content-Type"] = "application/x-www-form-urlencoded"
    r = urllib.request.Request(url, data=govde, method=yontem, headers=basliklar)
    try:
        with urllib.request.urlopen(r, timeout=zaman) as y:
            return y.status, y.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except urllib.error.URLError as e:
        if isinstance(e.reason, ssl.SSLError):
            return -1, str(e.reason)
        return 0, str(e.reason)
    except (OSError, ValueError) as e:
        return 0, str(e)


def yokla(taban):
    """Adreste Home Assistant var mı? {tamam, ileti}. Arka planda çağrılır."""
    kod, govde = _http("GET", taban + "/auth/providers", zaman=8)
    if kod == 200:
        try:
            v = json.loads(govde)
            saglayicilar = v.get("providers", v) if isinstance(v, dict) else v
            if isinstance(saglayicilar, list):
                return {"tamam": True, "ileti": ""}
        except ValueError:
            pass
        return {"tamam": False, "ileti": "Bu adreste Home Assistant yok. Adresi kontrol edin."}
    if kod == -1:
        return {"tamam": False, "ileti": "Bu adresin güvenliği doğrulanamadı. Evdeyseniz Home Assistant'ın ev içi adresini deneyin."}
    if kod == 0:
        return {"tamam": False, "ileti": "Home Assistant'a ulaşılamadı. Açık olduğundan ve bilgisayarın aynı ağda olduğundan emin olun."}
    if kod == 404:
        return {"tamam": False, "ileti": "Bu adreste Home Assistant bulunamadı."}
    return {"tamam": False, "ileti": "Home Assistant şu an yanıt vermiyor. Biraz sonra yeniden deneyin."}


def belirtec_al(taban, istemci, kod):
    """Yetki kodunu erişim + yenileme belirtecine çevirir."""
    return _belirtec_istegi(taban, {"grant_type": "authorization_code", "code": kod, "client_id": istemci})


def belirtec_yenile(taban, istemci, yenileme):
    return _belirtec_istegi(taban, {"grant_type": "refresh_token", "refresh_token": yenileme, "client_id": istemci})


def _belirtec_istegi(taban, veri):
    kod, govde = _http("POST", taban + "/auth/token", veri=veri)
    if kod == 200:
        try:
            v = json.loads(govde)
            return {"erisim": v["access_token"], "yenileme": v.get("refresh_token", veri.get("refresh_token", "")),
                    "bitis": time.time() + float(v.get("expires_in", 1800)), "istemci": veri["client_id"]}
        except (ValueError, KeyError):
            return {"hata": "yanit", "ileti": "Giriş tamamlanamadı. Yeniden deneyin."}
    if kod in (400, 401, 403):
        return {"hata": "gecersiz", "ileti": "Girişin süresi dolmuş. Yeniden bağlanın."}
    return {"hata": "ag", "ileti": "Home Assistant'a ulaşılamadı."}


def belirtec_iptal(taban, yenileme):
    """Çıkışta yenileme belirtecini HA'da iptal eder (HA profilindeki oturum listesinden de silinir)."""
    if yenileme:
        _http("POST", taban + "/auth/revoke", veri={"token": yenileme}, zaman=8)


def istemci_sec(taban, kapi):
    """Resmî istemci kimliğini HA kabul ediyor mu? Etmiyorsa (internete çıkamayan HA, sayfa yayında değil)
    geri dönüş adresiyle aynı kökü paylaşan yerel istemci kimliği kullanılır — HA bunu ağ erişimi olmadan doğrular."""
    yonlendirme = "http://127.0.0.1:%d%s" % (kapi, YONLENDIRME_YOLU)
    kod, govde = _http("POST", taban + "/auth/login_flow", json_veri={
        "client_id": ISTEMCI_KIMLIGI, "handler": ["homeassistant", None], "redirect_uri": yonlendirme}, zaman=12)
    if kod == 200:
        try:
            akis = json.loads(govde).get("flow_id")
            if akis:
                _http("DELETE", taban + "/auth/login_flow/" + akis, zaman=5)
        except ValueError:
            pass
        return ISTEMCI_KIMLIGI, yonlendirme
    return "http://127.0.0.1:%d/" % kapi, yonlendirme


# ── Anahtarlık (Secret Service) ─────────────────────────────────
def _anahtarlik():
    try:
        import secretstorage
    except ImportError as e:
        raise AnahtarlikYok("python3-secretstorage kurulu değil") from e
    try:
        b = secretstorage.dbus_init()
        k = secretstorage.get_default_collection(b)
        if k.is_locked() and k.unlock():
            b.close()
            raise AnahtarlikYok("Anahtarlık kilitli")
        return b, k
    except AnahtarlikYok:
        raise
    except Exception as e:  # Secret Service yok / D-Bus yok
        raise AnahtarlikYok(str(e)) from e


def _nitelik(ev_id):
    return {"application": "angora-ev", "ev": ev_id}


def anahtarlik_kaydet(ev_id, ad, veri):
    b, k = _anahtarlik()
    try:
        k.create_item("Ev — " + (ad or "Home Assistant"), _nitelik(ev_id), json.dumps(veri).encode(), replace=True)
    finally:
        b.close()


def anahtarlik_oku(ev_id):
    b, k = _anahtarlik()
    try:
        for o in k.search_items(_nitelik(ev_id)):
            if o.is_locked():
                o.unlock()
            try:
                return json.loads(o.get_secret().decode())
            except ValueError:
                return None
        return None
    finally:
        b.close()


def anahtarlik_sil(ev_id):
    b, k = _anahtarlik()
    try:
        for o in k.search_items(_nitelik(ev_id)):
            o.delete()
    finally:
        b.close()


# ── mDNS keşfi ──────────────────────────────────────────────────
def _txt_coz(ozellikler):
    t = {}
    for a, d in (ozellikler or {}).items():
        a = a.decode("utf-8", "replace") if isinstance(a, bytes) else str(a)
        d = d.decode("utf-8", "replace") if isinstance(d, bytes) else ("" if d is None else str(d))
        t[a] = d
    return t


def _kayit(txt, host, kapi):
    adres = txt.get("internal_url") or txt.get("base_url") or ""
    if not adres and host:
        h = host.rstrip(".")
        adres = "http://%s:%d" % (("[%s]" % h) if ":" in h else h, kapi or 8123)
    return {"ad": txt.get("location_name") or "Home Assistant", "url": adres_duzelt(adres), "surum": txt.get("version", ""),
            "uuid": txt.get("uuid", ""), "dis": adres_duzelt(txt.get("external_url", ""))}


def _zeroconf_ile(sure):
    from zeroconf import ServiceBrowser, Zeroconf
    tur = "_home-assistant._tcp.local."
    adlar = []

    class Dinleyici:
        def add_service(self, zc, t, ad):
            adlar.append(ad)

        def update_service(self, zc, t, ad):
            pass

        def remove_service(self, zc, t, ad):
            pass

    zc = Zeroconf()
    try:
        ServiceBrowser(zc, tur, Dinleyici())
        time.sleep(sure)
        sonuc = []
        for ad in dict.fromkeys(adlar):
            b = zc.get_service_info(tur, ad, timeout=1500)
            if not b:
                continue
            adresler = b.parsed_addresses() if hasattr(b, "parsed_addresses") else []
            host = (b.server or "").rstrip(".") or (adresler[0] if adresler else "")
            sonuc.append(_kayit(_txt_coz(b.properties), host, b.port))
        return sonuc
    finally:
        zc.close()


def _avahi_ile():
    if not shutil.which("avahi-browse"):
        return []
    try:
        c = subprocess.run(["avahi-browse", "-rpt", "_home-assistant._tcp"], capture_output=True, text=True, timeout=8).stdout
    except (OSError, subprocess.TimeoutExpired):
        return []
    sonuc = []
    for satir in c.splitlines():
        p = satir.split(";")
        if len(p) < 10 or p[0] != "=":
            continue
        txt = {}
        for parca in re.findall(r'"((?:[^"\\]|\\.)*)"', ";".join(p[9:])):
            if "=" in parca:
                a, d = parca.split("=", 1)
                txt[a] = d.replace("\\032", " ")
        try:
            kapi = int(p[8])
        except ValueError:
            kapi = 8123
        sonuc.append(_kayit(txt, p[6] or p[7], kapi))
    return sonuc


def kesfet(sure=3.0):
    """Ağdaki Home Assistant örnekleri: [{ad, url, surum, uuid, dis}]. Arka planda çağrılır."""
    try:
        bulunan = _zeroconf_ile(sure)
    except ImportError:
        bulunan = _avahi_ile()
    except Exception as e:  # ağ arayüzü yok vb.
        print("ev: mDNS keşfi:", repr(e))
        bulunan = _avahi_ile()
    tekil = {}
    for b in bulunan:
        if b["url"]:
            tekil.setdefault(b["uuid"] or b["url"], b)
    return list(tekil.values())


# ── Tarayıcıda oturum açma: geçici yerel dinleyici ─────────────
_SAYFA = """<!doctype html><html lang="tr"><head><meta charset="utf-8"><title>Ev</title>
<style>body{font:15px/1.5 Inter,system-ui,sans-serif;background:#F5F5F7;color:#1D1D1F;display:flex;align-items:center;
justify-content:center;height:100vh;margin:0}@media(prefers-color-scheme:dark){body{background:#1E1E20;color:#F5F5F7}}
main{text-align:center;max-width:420px}h1{font-size:22px;margin:0 0 8px}p{opacity:.7;margin:0}</style></head>
<body><main><h1>%s</h1><p>%s</p></main></body></html>"""


class TarayiciGirisi(QObject):
    """Yalnız oturum açma süresince 127.0.0.1'de dinler; yönlendirmeyi alınca ya da zaman aşımında kapanır.
    bitti(kod, istemci_kimligi, hata)"""
    hazir = Signal(str)               # tarayıcıda açılacak adres
    bitti = Signal(str, str, str)

    def __init__(self, taban, parent=None):
        super().__init__(parent)
        self.taban = taban
        self._durum = secrets.token_urlsafe(24)
        self._sunucu = QTcpServer(self)
        self._sunucu.newConnection.connect(self._yeni)
        self._istemci = ""
        self._yonlendirme = ""
        self._bitti = False
        self._zaman = QTimer(self)
        self._zaman.setSingleShot(True)
        self._zaman.timeout.connect(lambda: self._bitir("", "Giriş çok uzun sürdü. Yeniden deneyin."))

    def kapi_ac(self):
        """Dinleyiciyi açar; açılan kapıyı döner (0: açılamadı)."""
        for k in YONLENDIRME_PORTLARI + (0,):
            if self._sunucu.listen(QHostAddress(QHostAddress.LocalHost), k):
                return self._sunucu.serverPort()
        return 0

    def baslat(self, istemci, yonlendirme):
        self._istemci, self._yonlendirme = istemci, yonlendirme
        self._zaman.start(GIRIS_ZAMAN_ASIMI)
        q = urllib.parse.urlencode({"response_type": "code", "client_id": istemci, "redirect_uri": yonlendirme, "state": self._durum})
        self.hazir.emit(self.taban + "/auth/authorize?" + q)

    def iptal(self):
        self._bitir("", "")

    def _bitir(self, kod, hata):
        if self._bitti:
            return
        self._bitti = True
        self._zaman.stop()
        self._sunucu.close()
        self.bitti.emit(kod, self._istemci, hata)

    def _yeni(self):
        while self._sunucu.hasPendingConnections():
            s = self._sunucu.nextPendingConnection()
            s.setProperty("tampon", b"")
            s.readyRead.connect(lambda s=s: self._oku(s))
            s.disconnected.connect(s.deleteLater)

    def _oku(self, s):
        t = bytes(s.property("tampon") or b"") + bytes(s.readAll())
        s.setProperty("tampon", t)
        if b"\r\n\r\n" not in t and len(t) < 16384:
            return
        ilk = t.split(b"\r\n", 1)[0].decode("latin-1").split(" ")
        yol = ilk[1] if len(ilk) > 1 else "/"
        u = urllib.parse.urlsplit(yol)
        q = dict(urllib.parse.parse_qsl(u.query))
        if u.path != YONLENDIRME_YOLU:
            self._yanit(s, 404, "Bulunamadı", "")
            return
        if q.get("state") != self._durum:
            self._yanit(s, 400, "Geçersiz istek", "Bu sayfayı kapatıp Ev uygulamasından yeniden deneyin.")
            return
        if q.get("code"):
            self._yanit(s, 200, "Ev'e bağlandı", "Bu sekmeyi kapatıp Ev uygulamasına dönebilirsiniz.")
            self._bitir(q["code"], "")
        else:
            self._yanit(s, 200, "Giriş tamamlanmadı", "Ev uygulamasına dönüp yeniden deneyebilirsiniz.")
            self._bitir("", "Giriş tamamlanmadı.")

    @staticmethod
    def _yanit(s, kod, baslik, metin):
        govde = (_SAYFA % (baslik, metin)).encode("utf-8")
        s.write(b"HTTP/1.1 %d %s\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n"
                b"Cache-Control: no-store\r\n\r\n" % (kod, b"OK" if kod == 200 else b"Error", len(govde)) + govde)
        s.flush()
        s.disconnectFromHost()


def tarayicida_ac(adres):
    from .servis import baslat_arka
    if os.name != "nt" and (shutil.which("gio") or shutil.which("xdg-open")):
        return baslat_arka(["gio", "open", adres] if shutil.which("gio") else ["xdg-open", adres])
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QDesktopServices
    return QDesktopServices.openUrl(QUrl(adres))
