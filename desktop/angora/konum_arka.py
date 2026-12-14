"""Konum Servisleri (QML'de 'Konum'). İki kipte çalışır:

Ayarlar (kabuk=False): Gizlilik ve Güvenlik → Konum Servisleri sayfası. Ana anahtar ve konum kaynakları
  (/etc/angora/konum.json; değiştirmek için /usr/lib/angora/angora-gizlilik), konum isteyen uygulamalar ve
  uygulama başına izin (İzin ver / Reddet / Her seferinde sor), son kullanım zamanı.

Kabuk (kabuk=True):
  - GeoClue izin ajanı (org.freedesktop.GeoClue2.Agent, sistem veri yolunda /org/freedesktop/GeoClue2/Agent):
    bir uygulama konum isteyince kullanıcının kararına bakar; karar yoksa kabuk Türkçe izin penceresi gösterir.
  - Menü çubuğundaki konum göstergesi: GeoClue "InUse" (bir uygulama şu an konum kullanıyor).
  - Kendi widget'larımız için mevcut konum (yalnız izin verildiyse; yoksa widget elle seçilen şehri kullanır).

Mimari: GeoClue2 (geoclue-2.0) konumu bulur: Wi‑Fi tabanlı (BeaconDB: api.beacondb.net — Mozilla Location
Service 2024'te kapandı), ağ adresine göre yaklaşık (şehir düzeyi), modem/GPS. Ana anahtar kapalıyken GeoClue
maskelidir: hiçbir uygulama (Flatpak portalı dahil) konum alamaz. Flatpak uygulamaları xdg-desktop-portal
Location portalından gelir; portalın izin deposundaki kararlar ("location" tablosu) bu listede görünür ve
buradan değiştirilir.

Dosyalar: kullanıcının kararları ~/.config/angora/konum-izinleri.json, son kullanım
~/.local/state/angora/konum-kullanim.json (yalnız bu bilgisayarda; hiçbir yere gönderilmez)."""
import json
import os
import re
import shutil
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QFileSystemWatcher, QTimer

from .araclar import calistir
from .servis import arka, yetkili

YARDIMCI = "/usr/lib/angora/angora-gizlilik"            # kapatma: parola sorulmaz
YARDIMCI_AC = "/usr/lib/angora/angora-gizlilik-ac"      # açma: yönetici parolası (polkit auth_admin_keep)
SISTEM_AYAR = "/etc/angora/konum.json"
IZINLER = os.path.expanduser("~/.config/angora/konum-izinleri.json")
KULLANIM = os.path.expanduser("~/.local/state/angora/konum-kullanim.json")
MEVCUT_ONBELLEK = os.path.expanduser("~/.cache/angora/konum-mevcut.json")
AJAN_KIMLIK = "angora-kabuk"
WIDGET_KIMLIK = "angora-widget"
PORTAL = "xdg-desktop-portal"
GC = "org.freedesktop.GeoClue2"
GC_YOL = "/org/freedesktop/GeoClue2/Manager"
AJAN_YOL = "/org/freedesktop/GeoClue2/Agent"
# GeoClue doğruluk düzeyleri
DUZEY_SEHIR, DUZEY_TAM = 4, 8
YENILEME = 30 * 60          # widget konumu en sık yarım saatte bir
KENDI_ADLAR = {WIDGET_KIMLIK: "Widget'lar (Hava Durumu, Namaz Vakitleri…)"}

AJAN_XML = """<node><interface name="org.freedesktop.GeoClue2.Agent">
  <method name="AuthorizeApp"><arg name="desktop_id" type="s" direction="in"/><arg name="req_accuracy_level" type="u" direction="in"/>
    <arg name="authorized" type="b" direction="out"/><arg name="allowed_accuracy_level" type="u" direction="out"/></method>
  <property name="MaxAccuracyLevel" type="u" access="read"/>
</interface></node>"""


def _json(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            v = json.load(f)
        return v if isinstance(v, type(varsayilan)) else varsayilan
    except (OSError, ValueError):
        return varsayilan


def _json_yaz(yol, veri):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=1)
    os.replace(gecici, yol)


def sistem_ayari():
    a = _json(SISTEM_AYAR, {})
    return {"acik": a.get("acik") is True, "wifi": a.get("wifi", True) is not False,
            "gps": a.get("gps", True) is not False, "ip": a.get("ip", True) is not False}


def izinler():
    return _json(IZINLER, {}).get("uygulamalar", {}) if isinstance(_json(IZINLER, {}).get("uygulamalar"), dict) else {}


def izin_yaz(kimlik, izin, ad=""):
    v = _json(IZINLER, {})
    u = v.setdefault("uygulamalar", {})
    u.setdefault(kimlik, {})["izin"] = izin
    if ad:
        u[kimlik]["ad"] = ad
    _json_yaz(IZINLER, v)


def wifi_var():
    return any(os.path.exists(os.path.join("/sys/class/net", n, "wireless")) or os.path.exists(os.path.join("/sys/class/net", n, "phy80211"))
               for n in (os.listdir("/sys/class/net") if os.path.isdir("/sys/class/net") else []))


def gps_var():
    """ModemManager'daki bir modem GPS konumu verebiliyor mu (mmcli)."""
    if not shutil.which("mmcli"):
        return False
    kod, cikti = calistir(["mmcli", "-L", "-J"], zaman=8)
    if kod != 0:
        return False
    try:
        modemler = json.loads(cikti).get("modem-list", [])
    except ValueError:
        return False
    for m in modemler:
        kod, c = calistir(["mmcli", "-m", m, "--location-status", "-J"], zaman=8)
        try:
            yetenek = json.loads(c).get("modem", {}).get("location", {}).get("capabilities", []) if kod == 0 else []
        except ValueError:
            yetenek = []
        if any(str(y).startswith("gps") or str(y).startswith("agps") for y in yetenek):
            return True
    return False


def _gio():
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
        return Gio, GLib
    except (ImportError, ValueError):
        return None, None


def uygulama_bilgisi(kimlik):
    """(ad, simge) — .desktop dosyasından; kendi bileşenlerimiz için sabit ad."""
    if kimlik in KENDI_ADLAR:
        return KENDI_ADLAR[kimlik], "angora-ayarlar"
    Gio, _ = _gio()
    if Gio:
        for k in (kimlik, kimlik.removesuffix(".desktop")):
            try:
                b = Gio.DesktopAppInfo.new(k + ".desktop")
            except TypeError:
                b = None
            if b:
                simge = b.get_icon()
                return b.get_name() or kimlik, simge.to_string() if simge else ""
    return kimlik, ""


# ── Flatpak portalı izin deposu (oturum veri yolu) ──────────────────────
def portal_izinleri():
    """{uygulama kimliği: "izin" | "red"} — xdg-desktop-portal Location izinleri."""
    Gio, GLib = _gio()
    if not Gio:
        return {}
    try:
        bag = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        r = bag.call_sync("org.freedesktop.impl.portal.PermissionStore", "/org/freedesktop/impl/portal/PermissionStore",
                          "org.freedesktop.impl.portal.PermissionStore", "Lookup", GLib.Variant("(ss)", ("location", "location")),
                          GLib.VariantType("(a{sas}v)"), Gio.DBusCallFlags.NONE, 3000, None)
        izin = r.unpack()[0]
    except Exception:  # noqa: BLE001 — tablo yoksa (hiç istenmemişse) hata döner
        return {}
    return {app: ("red" if (v[:1] or ["NONE"])[0] == "NONE" else "izin") for app, v in izin.items()}


def portal_izin_yaz(app, izin):
    Gio, GLib = _gio()
    if not Gio:
        return
    try:
        bag = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        hedef = ("org.freedesktop.impl.portal.PermissionStore", "/org/freedesktop/impl/portal/PermissionStore",
                 "org.freedesktop.impl.portal.PermissionStore")
        if izin == "sor":
            bag.call_sync(*hedef, "DeletePermission", GLib.Variant("(sss)", ("location", "location", app)),
                          None, Gio.DBusCallFlags.NONE, 3000, None)
        else:
            bag.call_sync(*hedef, "SetPermission", GLib.Variant("(sbssas)", ("location", True, "location", app,
                          ["EXACT" if izin == "izin" else "NONE", str(int(time.time()))])), None, Gio.DBusCallFlags.NONE, 3000, None)
    except Exception as e:  # noqa: BLE001
        print("angora konum: portal izni yazılamadı:", e)


class KonumArka(QObject):
    degisti = Signal()
    sonuc = Signal(bool, str)
    istekDegisti = Signal()

    def __init__(self, kabuk=False):
        super().__init__()
        self._kabuk = kabuk
        self._sistem = sistem_ayari()
        self._donanim = {"wifiVar": wifi_var(), "gpsVar": False, "geoclueVar": os.path.exists("/usr/libexec/geoclue")}
        self._uygulamalar = []
        self._mesgul = False
        # kabuk
        self._kullaniliyor = False
        self._son_kullanan = ""
        self._mevcut = {}
        self._bekleyen = []            # [(kimlik, ad, simge, çağrı, düzey)]
        self._oturum_izin = {}         # "Bir kez izin ver" (kabuk oturumu boyunca)
        self._bag = None
        self._ajan_kaydi = 0
        self._izleme = 0
        self._istemci = None
        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(lambda _y: QTimer.singleShot(250, self._ayar_degisti))
        self._izci.fileChanged.connect(lambda _y: QTimer.singleShot(250, self._ayar_degisti))
        for y in ("/etc/angora", os.path.dirname(IZINLER)):
            if os.path.isdir(y):
                self._izci.addPath(y)
        if kabuk:
            self._mevcut = self._onbellek()
            QTimer.singleShot(1500, self._kabuk_baslat)
            self._yenile_saati = QTimer(self)
            self._yenile_saati.setInterval(YENILEME * 1000)
            self._yenile_saati.timeout.connect(lambda: self.widgetIcinIste(False))
            self._yenile_saati.start()
        else:
            self._listele()
            arka(gps_var, self._gps_bulundu)

    # ── Ortak ──────────────────────────────────────────────────────
    def _gps_bulundu(self, var):
        self._donanim["gpsVar"] = bool(var)
        self.degisti.emit()

    def _ayar_degisti(self):
        eski = self._sistem
        self._sistem = sistem_ayari()
        if self._kabuk:
            if self._sistem["acik"] and not eski["acik"]:
                self._ajan_ekle()
            if not self._sistem["acik"]:
                self._kullaniliyor = False
                self._mevcut = {}
                self._oturum_izin = {}
            elif (izinler().get(WIDGET_KIMLIK) or {}).get("izin") != "izin" and not self._oturum_izin.get(WIDGET_KIMLIK):
                self._mevcut = {}           # widget izni geri alındı: elle seçilen şehre dönülür
        else:
            self._listele()
        self.degisti.emit()

    durum = Property("QVariantMap", lambda s: dict(s._sistem, **s._donanim, mesgul=s._mesgul), notify=degisti)
    uygulamalar = Property("QVariantList", lambda s: s._uygulamalar, notify=degisti)

    # ── Ayarlar ────────────────────────────────────────────────────
    def _listele(self):
        kararlar = izinler()
        kullanim = _json(KULLANIM, {})
        portal = portal_izinleri()
        kimlikler = set(kararlar) | set(kullanim) | set(portal)
        kimlikler.discard(PORTAL)
        l = []
        for k in kimlikler:
            if not re.fullmatch(r"[A-Za-z0-9_.\-]{1,255}", k):
                continue
            ad, simge = uygulama_bilgisi(k)
            if k in portal:
                izin, kaynak = portal[k], "portal"
            else:
                izin, kaynak = (kararlar.get(k) or {}).get("izin", "sor"), "angora" if k.startswith("angora") else "uygulama"
            son = (kullanim.get(k) or {}).get("son", "")
            l.append({"kimlik": k, "ad": (kararlar.get(k) or {}).get("ad") or ad, "simge": simge, "izin": izin,
                      "son": son, "kaynak": kaynak, "verildi": (kullanim.get(k) or {}).get("verildi", False)})
        l.sort(key=lambda x: (x["son"] == "", x["ad"].lower()))
        self._uygulamalar = l

    @Slot()
    def yenile(self):
        self._sistem = sistem_ayari()
        self._donanim["wifiVar"] = wifi_var()
        self._listele()
        self.degisti.emit()

    def _yardimci(self, arglar, ac=False):
        if self._mesgul:
            return
        self._mesgul = True
        self.degisti.emit()

        def bitti(r):
            self._mesgul = False
            self._sistem = sistem_ayari()
            ok = r is not None and r[0] == 0
            self.degisti.emit()
            if not ok:
                self.sonuc.emit(False, (r[1].strip() if r else "") or "Ayar değiştirilemedi.")
        arka(lambda: calistir(yetkili([YARDIMCI_AC if ac else YARDIMCI] + arglar), zaman=120), bitti)

    @Slot(bool)
    def anaAnahtar(self, ac):
        self._yardimci(["konum", "ac" if ac else "kapat"], ac=ac)

    @Slot(str, bool)
    def kaynakAyarla(self, kaynak, ac):
        if kaynak in ("wifi", "gps", "ip"):
            self._yardimci(["konum", "kaynak", kaynak, "1" if ac else "0"], ac=ac)

    @Slot(str, str)
    def izinAyarla(self, kimlik, izin):
        if izin not in ("izin", "red", "sor"):
            return
        for u in self._uygulamalar:
            if u["kimlik"] == kimlik and u["kaynak"] == "portal":
                portal_izin_yaz(kimlik, izin)
                break
        else:
            izin_yaz(kimlik, izin)
        self._listele()
        self.degisti.emit()

    # ── Kabuk: GeoClue ajanı ───────────────────────────────────────
    def _kabuk_baslat(self):
        Gio, GLib = _gio()
        if not Gio or not self._donanim["geoclueVar"]:
            return
        try:
            self._bag = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
            dugum = Gio.DBusNodeInfo.new_for_xml(AJAN_XML)
            self._ajan_kaydi = self._bag.register_object_with_closures(
                AJAN_YOL, dugum.interfaces[0], self._ajan_cagri, self._ajan_ozellik, None)
        except Exception as e:  # noqa: BLE001
            print("angora konum: izin ajanı kurulamadı:", e)
            self._bag = None
            return
        # GeoClue her başladığında ajan yeniden eklenir (boşta kalınca kapanır, istek gelince yeniden açılır)
        self._izleme = Gio.bus_watch_name_on_connection(self._bag, GC, Gio.BusNameWatcherFlags.NONE,
                                                         lambda *_: self._ajan_ekle(), lambda *_: self._kapandi())
        self._bag.signal_subscribe(GC, "org.freedesktop.DBus.Properties", "PropertiesChanged", GC_YOL, None,
                                   Gio.DBusSignalFlags.NONE, self._ozellik_degisti)
        if self._sistem["acik"]:
            self._ajan_ekle()
            QTimer.singleShot(5000, lambda: self.widgetIcinIste(False))   # yalnız daha önce izin verildiyse

    def _ajan_ekle(self):
        if not self._bag or not self._sistem["acik"]:
            return
        Gio, GLib = _gio()

        def bitti(bag, sonuc):
            try:
                bag.call_finish(sonuc)
                self._inuse_oku()
            except Exception as e:  # noqa: BLE001
                print("angora konum: GeoClue ajanı eklenemedi:", e)
        self._bag.call(GC, GC_YOL, "org.freedesktop.GeoClue2.Manager", "AddAgent", GLib.Variant("(s)", (AJAN_KIMLIK,)),
                       None, Gio.DBusCallFlags.NONE, 10000, None, bitti)

    def _kapandi(self):
        if self._kullaniliyor:
            self._kullaniliyor = False
            self.degisti.emit()

    def _inuse_oku(self):
        Gio, GLib = _gio()

        def bitti(bag, sonuc):
            try:
                v = bag.call_finish(sonuc).unpack()[0]
                self._kullanim_ayarla(bool(v))
            except Exception:  # noqa: BLE001
                pass
        self._bag.call(GC, GC_YOL, "org.freedesktop.DBus.Properties", "Get",
                       GLib.Variant("(ss)", ("org.freedesktop.GeoClue2.Manager", "InUse")), None, Gio.DBusCallFlags.NONE, 5000, None, bitti)

    def _ozellik_degisti(self, _bag, _gonderen, _yol, _arayuz, _sinyal, parametreler):
        try:
            arayuz, degisen, _ = parametreler.unpack()
        except Exception:  # noqa: BLE001
            return
        if arayuz == "org.freedesktop.GeoClue2.Manager" and "InUse" in degisen:
            self._kullanim_ayarla(bool(degisen["InUse"]))

    def _kullanim_ayarla(self, v):
        v = v and self._sistem["acik"]
        if v != self._kullaniliyor:
            self._kullaniliyor = v
            self.degisti.emit()

    def _en_cok_duzey(self):
        s = self._sistem
        if not s["acik"]:
            return 0
        if (s["wifi"] and self._donanim["wifiVar"]) or s["gps"]:
            return DUZEY_TAM
        return DUZEY_SEHIR if s["ip"] or s["wifi"] else 0

    def _ajan_ozellik(self, _bag, _gonderen, _yol, _arayuz, ozellik):
        _, GLib = _gio()
        if ozellik == "MaxAccuracyLevel":
            return GLib.Variant("u", self._en_cok_duzey())
        return None

    def _ajan_cagri(self, _bag, _gonderen, _yol, _arayuz, yontem, parametreler, cagri):
        _, GLib = _gio()
        if yontem != "AuthorizeApp":
            cagri.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", "Bilinmeyen yöntem")
            return
        kimlik, duzey = parametreler.unpack()
        self._sistem = sistem_ayari()
        izinli = min(int(duzey), self._en_cok_duzey())

        def yanit(ok):
            self._kullanim_kaydet(kimlik, ok)
            cagri.return_value(GLib.Variant("(bu)", (bool(ok and izinli > 0), izinli if ok else 0)))

        if not self._sistem["acik"] or izinli <= 0:
            return yanit(False)
        if kimlik == PORTAL:
            return yanit(True)            # Flatpak: portal kendi izin penceresini gösterdi ve kararı sakladı
        portal = portal_izinleri()
        if kimlik in portal:
            return yanit(portal[kimlik] == "izin")
        karar = (izinler().get(kimlik) or {}).get("izin", "sor")
        if karar == "izin" or self._oturum_izin.get(kimlik):
            return yanit(True)
        if karar == "red":
            return yanit(False)
        ad, simge = uygulama_bilgisi(kimlik)
        self._bekleyen.append((kimlik, ad, simge, yanit))
        self.istekDegisti.emit()

    def _kullanim_kaydet(self, kimlik, verildi):
        if kimlik == PORTAL:
            return
        v = _json(KULLANIM, {})
        ad, _ = uygulama_bilgisi(kimlik)
        v[kimlik] = {"son": time.strftime("%Y-%m-%dT%H:%M:%S%z"), "ad": ad, "verildi": bool(verildi)}
        try:
            _json_yaz(KULLANIM, v)
        except OSError:
            pass
        if verildi and ad != self._son_kullanan:
            self._son_kullanan = ad
            self.degisti.emit()

    kullaniliyor = Property(bool, lambda s: s._kullaniliyor, notify=degisti)
    sonKullanan = Property(str, lambda s: s._son_kullanan, notify=degisti)
    istek = Property("QVariantMap", lambda s: {"kimlik": s._bekleyen[0][0], "ad": s._bekleyen[0][1], "simge": s._bekleyen[0][2]}
                     if s._bekleyen else {}, notify=istekDegisti)

    @Slot(str)
    def yanitla(self, karar):
        """İzin penceresinin yanıtı: "izin" (her zaman), "birKez" (bu oturum), "red"."""
        if not self._bekleyen:
            return
        kimlik, ad, _simge, yanit = self._bekleyen.pop(0)
        if karar == "izin":
            izin_yaz(kimlik, "izin", ad)
        elif karar == "red":
            izin_yaz(kimlik, "red", ad)
        elif karar == "birKez":
            self._oturum_izin[kimlik] = True
        try:
            yanit(karar in ("izin", "birKez"))
        except Exception:  # noqa: BLE001 — GeoClue beklemekten vazgeçmiş olabilir (zaman aşımı); karar yine saklandı
            pass
        # Aynı uygulamanın kuyrukta bekleyen başka istekleri de aynı yanıtı alır
        kalan = []
        for b in self._bekleyen:
            if b[0] == kimlik:
                try:
                    b[3](karar in ("izin", "birKez"))
                except Exception:  # noqa: BLE001
                    pass
            else:
                kalan.append(b)
        self._bekleyen = kalan
        self.istekDegisti.emit()

    # ── Kabuk: widget'lar için mevcut konum ───────────────────────
    def _onbellek(self):
        v = _json(MEVCUT_ONBELLEK, {})
        if v.get("enlem") is None or not self._sistem["acik"] or (izinler().get(WIDGET_KIMLIK) or {}).get("izin") != "izin":
            return {}
        return v

    mevcut = Property("QVariantMap", lambda s: s._mevcut, notify=degisti)
    widgetIzni = Property(str, lambda s: (izinler().get(WIDGET_KIMLIK) or {}).get("izin", "sor"), notify=degisti)

    @Slot(bool)
    def widgetIcinIste(self, sorabilir=True):
        """Widget'lar için mevcut konumu ister. sorabilir=False: yalnız daha önce izin verildiyse (pencere açılmaz)."""
        if not self._bag or not self._sistem["acik"] or self._istemci:
            return
        karar = (izinler().get(WIDGET_KIMLIK) or {}).get("izin", "sor")
        if karar == "red" or (karar != "izin" and not sorabilir):
            return
        Gio, GLib = _gio()
        self._istemci = {"yol": None, "abone": 0}

        def bitir():
            ist = self._istemci
            self._istemci = None
            if not ist or not ist["yol"]:
                return
            if ist["abone"]:
                self._bag.signal_unsubscribe(ist["abone"])
            for yontem, arayuz in (("Stop", "org.freedesktop.GeoClue2.Client"), ("DeleteClient", "org.freedesktop.GeoClue2.Manager")):
                yol = ist["yol"] if yontem == "Stop" else GC_YOL
                par = None if yontem == "Stop" else GLib.Variant("(o)", (ist["yol"],))
                self._bag.call(GC, yol, arayuz, yontem, par, None, Gio.DBusCallFlags.NONE, 5000, None, None)

        def konum_geldi(_b, _g, _y, _a, _s, par):
            _eski, yeni = par.unpack()

            def ozellikler(bag, sonuc):
                try:
                    o = bag.call_finish(sonuc).unpack()[0]
                    self._mevcut = {"ad": "Mevcut konum", "alt": "Konum Servisleri", "kaynak": "konum",
                                    "enlem": round(float(o["Latitude"]), 3), "boylam": round(float(o["Longitude"]), 3),
                                    "dogruluk": int(o.get("Accuracy", 0))}
                    _json_yaz(MEVCUT_ONBELLEK, dict(self._mevcut, zaman=int(time.time())))
                    self.degisti.emit()
                except Exception as e:  # noqa: BLE001
                    print("angora konum: konum okunamadı:", e)
                bitir()
            self._bag.call(GC, yeni, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", ("org.freedesktop.GeoClue2.Location",)),
                           None, Gio.DBusCallFlags.NONE, 5000, None, ozellikler)

        def basladi(bag, sonuc):
            try:
                bag.call_finish(sonuc)
            except Exception as e:  # noqa: BLE001 — izin verilmedi ya da kaynak yok
                print("angora konum: widget konumu alınamadı:", getattr(e, "message", e))
                bitir()

        def ozellik_yazildi(bag, sonuc, sonraki):
            try:
                bag.call_finish(sonuc)
                sonraki()
            except Exception as e:  # noqa: BLE001
                print("angora konum: istemci ayarlanamadı:", e)
                bitir()

        def istemci_geldi(bag, sonuc):
            try:
                yol = bag.call_finish(sonuc).unpack()[0]
            except Exception as e:  # noqa: BLE001
                print("angora konum: GeoClue istemcisi açılamadı:", e)
                self._istemci = None
                return
            self._istemci["yol"] = yol
            self._istemci["abone"] = bag.signal_subscribe(GC, "org.freedesktop.GeoClue2.Client", "LocationUpdated", yol, None,
                                                          Gio.DBusSignalFlags.NONE, konum_geldi)

            def ayarla(ad, deger, sonraki):
                bag.call(GC, yol, "org.freedesktop.DBus.Properties", "Set",
                         GLib.Variant("(ssv)", ("org.freedesktop.GeoClue2.Client", ad, deger)), None, Gio.DBusCallFlags.NONE,
                         5000, None, lambda b, s: ozellik_yazildi(b, s, sonraki))
            baslat = lambda: bag.call(GC, yol, "org.freedesktop.GeoClue2.Client", "Start", None, None, Gio.DBusCallFlags.NONE,  # noqa: E731
                                      30000, None, basladi)
            ayarla("DesktopId", GLib.Variant("s", WIDGET_KIMLIK),
                   lambda: ayarla("RequestedAccuracyLevel", GLib.Variant("u", DUZEY_SEHIR), baslat))
        self._bag.call(GC, GC_YOL, "org.freedesktop.GeoClue2.Manager", "CreateClient", None, None, Gio.DBusCallFlags.NONE,
                       10000, None, istemci_geldi)
        QTimer.singleShot(45000, lambda: bitir() if self._istemci else None)   # konum gelmezse bırak
