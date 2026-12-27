"""Bluetooth (QML'de Sistem.bt): cihaz listesi, eşleştirme, bağlanma ve eşleştirme ajanı. BlueZ ile doğrudan D-Bus.

Her süreçte (Ayarlar, kabuk):
  - Cihaz listesi BlueZ'in nesne ağacından (ObjectManager) gelir ve olaylarla canlı güncellenir: tür (klavye, fare,
    kulaklık, telefon, saat…: Icon/Class/Appearance), eşleşme/bağlantı durumu, pil (Battery1).
  - esle(adres): Device1.Pair() → Trusted=true → Connect(). Hata iletileri sade Türkçe ("Kod yanlış", "Zaman aşımı"…).
  - Ayarlar → Bluetooth açıkken: tarama (StartDiscovery) ve iOS'taki gibi görünür + eşleştirilebilir kip; sayfa
    kapanınca kapanır. Ayarlar çökse bile BlueZ'in süre sınırı (180 sn) görünürlüğü kendiliğinden kapatır.

Yalnız kabukta (kabuk=True): eşleştirme ajanı (org.bluez.Agent1, KeyboardDisplay, varsayılan ajan). Eşleştirmeyi
hangi süreç başlatırsa başlatsın BlueZ kodu bu ajana sorar; kabuk Angora kartını gösterir (kabuk/BtEsleme.qml):
  - Klavye: "Klavyede 123456 yazıp Enter'a basın" (yazılan rakamlar canlı: KeypressNotify → DisplayPasskey)
  - Telefon: "Eşleştirme kodu 123456 — telefonda da aynı mı?" (RequestConfirmation)
  - Eski cihazlar: PIN girişi (RequestPinCode / RequestPasskey) ya da gösterilen PIN (DisplayPinCode)
  - Dışarıdan gelen eşleştirme isteği (RequestAuthorization), eşleşmemiş cihazın hizmet isteği (AuthorizeService)
Ajan olmadan klavye/telefon gibi kod isteyen cihazlar eşleşemiyordu (2026-11-16)."""
import re

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer

BLUEZ = "org.bluez"
OM = "org.freedesktop.DBus.ObjectManager"
OZ = "org.freedesktop.DBus.Properties"
ADAPTOR = "org.bluez.Adapter1"
CIHAZ = "org.bluez.Device1"
PIL = "org.bluez.Battery1"
AJAN_YOL = "/org/angoraos/BluetoothAjani"
GORUNUR_SURE = 180            # sn; sayfa açıkken düzenli tazelenir

AJAN_XML = """<node><interface name="org.bluez.Agent1">
  <method name="Release"/>
  <method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
  <method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
  <method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
  <method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
  <method name="RequestAuthorization"><arg type="o" direction="in"/></method>
  <method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Cancel"/>
</interface></node>"""

# Tür → (Türkçe ad, MDI simgesi)
TURLER = {
    "klavye": ("Klavye", 0xF030C), "fare": ("Fare", 0xF037D), "kulaklik": ("Kulaklık", 0xF02CB),
    "hoparlor": ("Hoparlör", 0xF04C3), "telefon": ("Telefon", 0xF011C), "saat": ("Saat", 0xF0897),
    "bilgisayar": ("Bilgisayar", 0xF0322), "tablet": ("Tablet", 0xF04F6), "oyun": ("Oyun kumandası", 0xF0297),
    "yazici": ("Yazıcı", 0xF042A), "tv": ("Televizyon", 0xF0502), "araba": ("Araç", 0xF010B),
    "diger": ("Bluetooth cihazı", 0xF00AF),
}
_ICON = [("input-keyboard", "klavye"), ("input-mouse", "fare"), ("input-gaming", "oyun"), ("input-tablet", "tablet"),
         ("audio-headset", "kulaklik"), ("audio-headphones", "kulaklik"), ("audio-card", "hoparlor"),
         ("multimedia-player", "hoparlor"), ("phone", "telefon"), ("computer", "bilgisayar"), ("printer", "yazici"),
         ("video-display", "tv"), ("scanner", "yazici")]


def _gio():
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
        return Gio, GLib
    except (ImportError, ValueError):
        return None, None


def cihaz_turu(o):
    """BlueZ Device1 özelliklerinden tür: önce Icon, sonra Appearance (BLE), sonra Class (klasik)."""
    icon = str(o.get("Icon") or "")
    for on, tur in _ICON:
        if icon.startswith(on):
            return tur
    ap = int(o.get("Appearance") or 0)
    if ap:
        kat = ap >> 6
        if kat == 3 or ap in (0x0C0, 0x0C1, 0x0C2):
            return "saat"
        if kat == 0x0F:
            return {1: "klavye", 2: "fare", 3: "oyun", 4: "oyun", 5: "tablet"}.get(ap & 0x3F, "diger")
        if kat == 1:
            return "telefon"
        if kat == 2:
            return "bilgisayar"
        if kat == 0x25 or kat == 0x29:     # kulak, işitme cihazı
            return "kulaklik"
    sinif = int(o.get("Class") or 0)
    if sinif:
        ana, alt = (sinif >> 8) & 0x1F, (sinif >> 2) & 0x3F
        if ana == 1:
            return "tablet" if alt == 7 else "bilgisayar"
        if ana == 2:
            return "telefon"
        if ana == 4:
            if alt in (1, 2, 6):
                return "kulaklik"
            if alt == 8:
                return "araba"
            if alt in (11, 12, 15, 16):
                return "tv"
            return "hoparlor"
        if ana == 5:
            if alt & 0x30 == 0x10 or alt & 0x30 == 0x30:
                return "klavye"
            if alt & 0x30 == 0x20:
                return "fare"
            return {1: "oyun", 2: "oyun", 5: "tablet"}.get(alt & 0x0F, "diger")
        if ana == 6:
            return "yazici"
        if ana == 7:
            return "saat" if alt == 1 else "diger"
    return "diger"


def hata_metni(hata):
    """Gio hatası → sade Türkçe ileti. Kullanıcı kendisi iptal ettiyse boş metin (pencere gösterilmez)."""
    m = str(getattr(hata, "message", hata) or "")
    r = re.search(r"GDBus\.Error:([\w.]+):?\s*(.*)", m)
    ad, ileti = (r.group(1), r.group(2)) if r else ("", m)
    k = (ad + " " + ileti).lower()
    if "authenticationcanceled" in k or "canceled" in k and "authentication" in k:
        return ""
    if "authenticationfailed" in k:
        return "Kod yanlış ya da cihaz eşleştirmeyi onaylamadı. Yeniden deneyin."
    if "authenticationrejected" in k or "rejected" in k:
        return "Eşleştirme reddedildi."
    if "authenticationtimeout" in k or "noreply" in k or "timeout" in k or "timed out" in k:
        return "Zaman aşımı: cihaz yanıt vermedi. Cihazı yaklaştırıp yeniden deneyin."
    if ("connectionattemptfailed" in k or "page-timeout" in k or "page timeout" in k or "host is down" in k
            or "connection refused" in k or "create-socket" in k):
        return "Cihaz eşleştirme modunda değil ya da çok uzakta. Cihazı eşleştirme moduna alıp yeniden deneyin."
    if "profile-unavailable" in k or "protocol not available" in k or "notavailable" in k:
        return "Bu cihazla kullanılabilecek bir bağlantı türü bulunamadı."
    if "inprogress" in k or "busy" in k:
        return "Başka bir eşleştirme sürüyor; biraz bekleyip yeniden deneyin."
    if "doesnotexist" in k or "unknownobject" in k:
        return "Cihaz artık görünmüyor."
    if "notready" in k:
        return "Bluetooth kapalı."
    return "Bağlanılamadı. Cihazı kapatıp açın ve yeniden deneyin."


class BtArka(QObject):
    degisti = Signal()                       # cihaz listesi, tarama, görünürlük
    istekDegisti = Signal()                  # ajan: eşleştirme kartı
    islemBitti = Signal(str, bool, str)      # adres, başarı, ileti (Türkçe; boşsa gösterilmez)
    gucDegisti = Signal(bool)                # Bluetooth açıldı/kapandı (Sistem.durum.btAcik)

    def __init__(self, kabuk=False, parent=None):
        super().__init__(parent)
        self._kabuk = kabuk
        self._bag = None
        self._nesneler = {}
        self._cihazlar = []
        self._adaptor = ""
        self._durumlar = {}                  # adres → "esleniyor" | "baglaniyor" | "kesiliyor"
        self._tarama_istendi = False
        self._taraniyor = False
        self._gorunur_istendi = False
        self._gorunur = False
        self._guc = None
        self._bekleyen_geri = []
        self._istek = {}
        self._cagri = None                   # yanıt bekleyen ajan çağrısı (Gio.DBusMethodInvocation)
        self._onaylanan = set()              # kullanıcının onayladığı eşleştirmeler: eşleşince güvenilir yapılır
        self._ajan_kaydi = None
        self._esleme_suren = 0               # süren Pair/Connect sayısı: tarama bu arada durur (eski denetleyiciler)

        self._oku_zaman = QTimer(self)
        self._oku_zaman.setSingleShot(True)
        self._oku_zaman.setInterval(400)
        self._oku_zaman.timeout.connect(self._oku)
        self._canli = QTimer(self)                 # görünürlüğü süre dolmadan tazeler
        self._canli.setInterval(90000)
        self._canli.timeout.connect(self._gorunur_uygula)
        self._istek_zaman = QTimer(self)           # yanıtlanmayan kart BlueZ'in bekleme süresinden sonra kapanır
        self._istek_zaman.setSingleShot(True)
        self._istek_zaman.timeout.connect(lambda: self._istek_bitir(hata="org.bluez.Error.Canceled"))
        self._tamam_zaman = QTimer(self)
        self._tamam_zaman.setSingleShot(True)
        self._tamam_zaman.setInterval(1100)
        self._tamam_zaman.timeout.connect(lambda: self._istek_ayarla({}))

        Gio, GLib = _gio()
        if not Gio:
            print("angora bt: python3-gi yok; Bluetooth listesi kullanılamaz")
            return
        try:
            self._bag = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        except Exception as e:  # noqa: BLE001
            print("angora bt: sistem veri yoluna bağlanılamadı:", e)
            return
        f = Gio.DBusSignalFlags.NONE
        self._abonelikler = [
            self._bag.signal_subscribe(BLUEZ, OM, "InterfacesAdded", None, None, f, self._sinyal),
            self._bag.signal_subscribe(BLUEZ, OM, "InterfacesRemoved", None, None, f, self._sinyal),
            self._bag.signal_subscribe(BLUEZ, OZ, "PropertiesChanged", None, None, f, self._ozellik_degisti),
        ]
        if kabuk:
            try:
                dugum = Gio.DBusNodeInfo.new_for_xml(AJAN_XML)
                self._ajan_kaydi = self._bag.register_object_with_closures(
                    AJAN_YOL, dugum.interfaces[0], self._ajan_cagri, None, None)
            except Exception as e:  # noqa: BLE001
                print("angora bt: eşleştirme ajanı kurulamadı:", e)
        # bluetoothd yeniden başlayınca (ya da geç açılınca) ajan, tarama ve görünürlük yeniden kurulur
        self._izleme = Gio.bus_watch_name_on_connection(self._bag, BLUEZ, Gio.BusNameWatcherFlags.NONE,
                                                         lambda *_: self._bluez_geldi(), lambda *_: self._bluez_gitti())

    # ── Ömür ───────────────────────────────────────────────────
    # Veri yolu geri çağrıları GLib'den gelir; pencere kapanıp Qt nesnesi silindikten sonra da gelebilir.
    # O durumda zamanlayıcıya dokunmak "Internal C++ object already deleted" ile çökertir (0.9 raporları
    # 9bbb1ec3 / 8acb4487): her geri çağrı önce nesnenin yaşadığına bakar, ölmüşse abonelikleri bırakır.
    def _yasiyor(self):
        try:
            from shiboken6 import isValid
            if isValid(self) and isValid(self._oku_zaman):
                return True
        except Exception:  # noqa: BLE001
            pass
        self._birak()
        return False

    def _birak(self):
        bag, self._bag = self._bag, None
        if not bag:
            return
        Gio, _GLib = _gio()
        for kimlik in getattr(self, "_abonelikler", []):
            try:
                bag.signal_unsubscribe(kimlik)
            except Exception:  # noqa: BLE001
                pass
        self._abonelikler = []
        try:
            if getattr(self, "_izleme", None):
                Gio.bus_unwatch_name(self._izleme)
                self._izleme = None
            if self._ajan_kaydi:
                bag.unregister_object(self._ajan_kaydi)
                self._ajan_kaydi = None
        except Exception:  # noqa: BLE001
            pass

    def _oku_sonra(self, *_):
        if self._yasiyor():
            self._oku_zaman.start()

    # ── Özellikler ─────────────────────────────────────────────
    cihazlar = Property("QVariantList", lambda s: s._cihazlar, notify=degisti)
    taraniyor = Property(bool, lambda s: s._taraniyor, notify=degisti)
    gorunur = Property(bool, lambda s: s._gorunur, notify=degisti)
    adaptorAdi = Property(str, lambda s: str(s._ad_ozellik(s._adaptor, ADAPTOR, "Alias") or ""), notify=degisti)
    istek = Property("QVariantMap", lambda s: s._istek, notify=istekDegisti)

    def _ad_ozellik(self, yol, arayuz, ad):
        return (self._nesneler.get(yol) or {}).get(arayuz, {}).get(ad)

    # ── BlueZ nesne ağacı ──────────────────────────────────────
    def _bluez_geldi(self):
        if not self._yasiyor():
            return
        self._oku()
        if self._kabuk and self._ajan_kaydi:
            self._ajan_kaydet()

    def _bluez_gitti(self):
        if not self._yasiyor():
            return
        self._nesneler, self._adaptor = {}, ""
        self._durumlar.clear()
        self._istek_bitir()
        self._listele()

    def _oku(self, *_):
        if not self._bag:
            return
        Gio, GLib = _gio()
        self._bag.call(BLUEZ, "/", OM, "GetManagedObjects", None, GLib.VariantType("(a{oa{sa{sv}}})"),
                       Gio.DBusCallFlags.NONE, 6000, None, self._okundu)

    def _okundu(self, bag, sonuc):
        if not self._yasiyor():
            return
        try:
            self._nesneler = bag.call_finish(sonuc).unpack()[0]
        except Exception:  # noqa: BLE001  (BlueZ yok)
            self._nesneler = {}
        yeni = next((y for y, i in sorted(self._nesneler.items()) if ADAPTOR in i), "")
        ilk = yeni and yeni != self._adaptor
        self._adaptor = yeni
        self._listele()
        if ilk:
            if self._tarama_istendi:
                self._tarama_uygula()
            # Kabuk açılışta bir kez: önceki oturumdan açık kalmış görünürlük kapanır (Ayarlar açıksa 90 sn içinde
            # kendi tazelemesiyle geri açar)
            if self._gorunur_istendi or (self._kabuk and not getattr(self, "_temizlendi", False)):
                self._temizlendi = True
                self._gorunur_uygula()
        geri, self._bekleyen_geri = self._bekleyen_geri, []
        for g in geri:
            try:
                g()
            except Exception as e:  # noqa: BLE001
                print("angora bt:", repr(e))

    def _listele(self):
        a = (self._nesneler.get(self._adaptor) or {}).get(ADAPTOR, {})
        guc = bool(a.get("Powered"))
        if guc != self._guc:
            self._guc = guc
            self.gucDegisti.emit(guc)
        self._taraniyor = bool(a.get("Discovering")) and self._tarama_istendi and guc
        self._gorunur = bool(a.get("Discoverable")) and guc
        liste = []
        for yol, arayuzler in self._nesneler.items():
            d = arayuzler.get(CIHAZ)
            if not d or (self._adaptor and not yol.startswith(self._adaptor + "/")):
                continue
            eslesik = bool(d.get("Paired") or d.get("Bonded"))
            ad = str(d.get("Name") or "")
            if not ad and not eslesik:
                continue                      # adı duyurulmamış cihazlar listeyi kalabalıklaştırır (iOS da göstermez)
            tur = cihaz_turu(d)
            pil = (arayuzler.get(PIL) or {}).get("Percentage")
            adres = str(d.get("Address") or "")
            liste.append({"adres": adres, "ad": str(d.get("Alias") or ad or adres), "tur": tur,
                          "turAd": TURLER[tur][0], "simge": TURLER[tur][1], "eslesik": eslesik,
                          "bagli": bool(d.get("Connected")), "guvenilir": bool(d.get("Trusted")),
                          "pil": int(pil) if pil is not None else -1, "sinyal": int(d.get("RSSI") or -999),
                          "durum": self._durumlar.get(adres, "")})
        liste.sort(key=lambda c: (not c["eslesik"], not c["bagli"], c["ad"].lower()) if c["eslesik"]
                   else (True, True, -c["sinyal"], c["ad"].lower()))
        self._cihazlar = liste
        self.degisti.emit()

    def _sinyal(self, *_):
        self._oku_sonra()

    def _ozellik_degisti(self, _bag, _gonderen, yol, _arayuz, _sinyal, parametreler):
        if not self._yasiyor():
            return
        try:
            arayuz, degisen, _gecersiz = parametreler.unpack()
        except Exception:  # noqa: BLE001
            return
        if arayuz == CIHAZ:
            if degisen.get("Paired") is True or degisen.get("Bonded") is True:
                if yol in self._onaylanan:
                    self._onaylanan.discard(yol)
                    self._ozellik_yaz(yol, CIHAZ, "Trusted", True)
                if self._istek.get("yol") == yol:
                    self._istek_tamam()
            # Yalnız sinyal gücü değişimi her saniye gelir: listeyi baştan okumaya değmez
            if set(degisen) <= {"RSSI", "ManufacturerData", "ServiceData", "TxPower", "AdvertisingFlags"}:
                return
        self._oku_sonra()

    def _yol(self, adres):
        for yol, i in self._nesneler.items():
            if CIHAZ in i and str(i[CIHAZ].get("Address", "")).upper() == adres.upper():
                return yol
        return ""

    def _ozellik_yaz(self, yol, arayuz, ad, deger, geri=None):
        if not self._bag or not yol:
            return
        Gio, GLib = _gio()
        tip = "b" if isinstance(deger, bool) else "u"

        def bitti(bag, sonuc):
            try:
                bag.call_finish(sonuc)
                ok = True
            except Exception as e:  # noqa: BLE001
                print("angora bt: özellik yazılamadı", ad, e)
                ok = False
            if geri and self._yasiyor():
                geri(ok)
        self._bag.call(BLUEZ, yol, OZ, "Set", GLib.Variant("(ssv)", (arayuz, ad, GLib.Variant(tip, deger))),
                       None, Gio.DBusCallFlags.NONE, 5000, None, bitti)

    def _cagir(self, yol, arayuz, yontem, arg=None, sure=25000, geri=None):
        if not self._bag:
            if geri:
                geri(Exception("Bluetooth hizmeti yok"))
            return
        Gio, GLib = _gio()

        def bitti(bag, sonuc):
            try:
                bag.call_finish(sonuc)
                h = None
            except Exception as e:  # noqa: BLE001
                h = e
            if geri and self._yasiyor():
                geri(h)
        self._bag.call(BLUEZ, yol, arayuz, yontem, arg, None, Gio.DBusCallFlags.NONE, sure, None, bitti)

    # ── Liste, tarama, görünürlük ──────────────────────────────
    @Slot()
    def yenile(self):
        self._oku()

    def yenile_sonra(self, geri):
        """Liste tazelenince geri() (Sistem.btEslesikler / btTara uyumluluğu)."""
        self._bekleyen_geri.append(geri)
        self._oku()

    @Slot(bool)
    def taramaAyarla(self, ac):
        if ac == self._tarama_istendi:
            return
        self._tarama_istendi = ac
        self._tarama_uygula()
        self._listele()

    def _tarama_uygula(self):
        if not self._adaptor:
            return
        if self._tarama_istendi and self._esleme_suren == 0:
            self._cagir(self._adaptor, ADAPTOR, "StartDiscovery", geri=self._oku_sonra)
        else:
            self._cagir(self._adaptor, ADAPTOR, "StopDiscovery", geri=self._oku_sonra)

    @Slot(bool)
    def gorunurAyarla(self, ac):
        """Ayarlar → Bluetooth görünürken: başka cihazlar bu cihazı bulup eşleşme isteyebilir (iOS gibi)."""
        self._gorunur_istendi = ac
        if ac:
            self._canli.start()
        else:
            self._canli.stop()
        self._gorunur_uygula()

    def _gorunur_uygula(self):
        if not self._adaptor:
            return
        a = self._adaptor
        if self._gorunur_istendi:
            # Süre her tazelemede yeniden yazılır: BlueZ sayacı baştan başlatır. Ayarlar kapanmadan çökerse en geç
            # GORUNUR_SURE sonra görünürlük kendiliğinden biter.
            sure = GORUNUR_SURE + (1 if getattr(self, "_sure_tek", False) else 0)
            self._sure_tek = not getattr(self, "_sure_tek", False)
            self._ozellik_yaz(a, ADAPTOR, "DiscoverableTimeout", sure)
            self._eslesebilir_yap()
            self._ozellik_yaz(a, ADAPTOR, "Discoverable", True)
        else:
            self._ozellik_yaz(a, ADAPTOR, "Discoverable", False)
            self._eslesebilir_yap()

    def _eslesebilir_yap(self):
        """Pairable hep açık kalır. Kapalıyken bu bilgisayarın başlattığı eşleştirme de anahtar saklamaz: "eşleşti"
        görünür, bağlantı kopunca silinir (telefon, kulaklık). Yabancıya karşı koruma görünürlük + onay penceresidir."""
        self._ozellik_yaz(self._adaptor, ADAPTOR, "PairableTimeout", 0)
        self._ozellik_yaz(self._adaptor, ADAPTOR, "Pairable", True)

    # ── Eşleştirme, bağlanma ───────────────────────────────────
    def _durum(self, adres, durum):
        if durum:
            self._durumlar[adres] = durum
        else:
            self._durumlar.pop(adres, None)
        self._listele()

    def _esleme_basla(self):
        self._esleme_suren += 1
        if self._tarama_istendi and self._esleme_suren == 1 and self._adaptor:
            # Tarama sürerken eski denetleyiciler bağlantı kuramıyor (sayfa zaman aşımı): eşleşme bitene dek durur
            self._cagir(self._adaptor, ADAPTOR, "StopDiscovery")

    def _esleme_bitti(self):
        self._esleme_suren = max(0, self._esleme_suren - 1)
        if self._esleme_suren == 0 and self._tarama_istendi:
            QTimer.singleShot(1500, self._tarama_uygula)

    @Slot(str)
    def esle(self, adres):
        """Yeni cihaz: eşleştir → güvenilir yap → bağlan. Eşleşmiş cihaz: yalnız bağlan."""
        yol = self._yol(adres)
        if not yol:
            self.islemBitti.emit(adres, False, "Cihaz artık görünmüyor. Eşleştirme moduna alıp yeniden deneyin.")
            return
        if self._durumlar.get(adres):
            return
        d = self._nesneler[yol][CIHAZ]
        if d.get("Paired") or d.get("Bonded"):
            self._baglan(yol, adres)
            return
        self._durum(adres, "esleniyor")
        self._esleme_basla()

        def eslendi(h):
            msj = hata_metni(h) if h else ""
            if h and "AlreadyExists" in str(getattr(h, "message", h)):
                h = None
            if h:
                self._esleme_bitti()
                self._durum(adres, "")
                self.islemBitti.emit(adres, False, msj)
                return
            self._ozellik_yaz(yol, CIHAZ, "Trusted", True,
                              geri=lambda _ok: (self._esleme_bitti(), self._baglan(yol, adres)))
        # Kullanıcı kod yazarken bekler (klavye): BlueZ'in kendi süresi dolana dek
        self._cagir(yol, CIHAZ, "Pair", sure=120000, geri=eslendi)

    def _baglan(self, yol, adres):
        self._durum(adres, "baglaniyor")
        self._esleme_basla()

        def baglandi(h):
            self._esleme_bitti()
            self._durum(adres, "")
            if h:
                # Eşleşti ama profil bağlanamadı: bazı cihazlar (klavye) bağlantıyı kendisi kurar; kısa süre sonra
                # bağlıysa sorun yoktur
                d = (self._nesneler.get(yol) or {}).get(CIHAZ, {})
                if d.get("Connected"):
                    self.islemBitti.emit(adres, True, "")
                else:
                    self.islemBitti.emit(adres, False, hata_metni(h))
            else:
                self.islemBitti.emit(adres, True, "")
            self._oku()
        self._cagir(yol, CIHAZ, "Connect", sure=30000, geri=baglandi)

    @Slot(str)
    def baglantiyiKes(self, adres):
        yol = self._yol(adres)
        if not yol:
            return
        self._durum(adres, "kesiliyor")
        self._cagir(yol, CIHAZ, "Disconnect", sure=15000,
                    geri=lambda h: (self._durum(adres, ""), self.islemBitti.emit(adres, h is None, hata_metni(h) if h else "")))

    @Slot(str)
    def unut(self, adres):
        """Eşleşmeyi siler (yeniden eşleştirmek için)."""
        yol = self._yol(adres)
        if not yol or not self._adaptor:
            return
        Gio, GLib = _gio()
        self._cagir(self._adaptor, ADAPTOR, "RemoveDevice", GLib.Variant("(o)", (yol,)), 10000,
                    geri=lambda h: (self._oku(), self.islemBitti.emit(adres, h is None, "" if h is None else hata_metni(h))))

    @Slot(str)
    def esleIptal(self, adres):
        yol = self._yol(adres)
        if yol:
            self._cagir(yol, CIHAZ, "CancelPairing")

    # ── Eşleştirme ajanı (yalnız kabuk) ────────────────────────
    def _ajan_kaydet(self):
        Gio, GLib = _gio()

        def varsayilan(h):
            if h:
                print("angora bt: varsayılan ajan yapılamadı:", h)

        def kaydedildi(h):
            if h and "AlreadyExists" not in str(getattr(h, "message", h)):
                print("angora bt: ajan kaydedilemedi:", h)
                return
            self._cagir("/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent",
                        GLib.Variant("(o)", (AJAN_YOL,)), 5000, varsayilan)
        self._cagir("/org/bluez", "org.bluez.AgentManager1", "RegisterAgent",
                    GLib.Variant("(os)", (AJAN_YOL, "KeyboardDisplay")), 5000, kaydedildi)

    def _cihaz_ozet(self, yol):
        d = (self._nesneler.get(yol) or {}).get(CIHAZ, {})
        tur = cihaz_turu(d)
        ad = str(d.get("Alias") or d.get("Name") or d.get("Address") or "Bluetooth cihazı")
        return {"yol": yol, "adres": str(d.get("Address") or ""), "ad": ad, "tur": tur,
                "turAd": TURLER[tur][0], "simge": TURLER[tur][1]}

    def _istek_ayarla(self, istek):
        self._istek = istek
        self.istekDegisti.emit()

    def _istek_bitir(self, hata=None):
        """Yanıt bekleyen çağrı varsa reddedilir; kart kapanır."""
        c, self._cagri = self._cagri, None
        if c is not None:
            try:
                c.return_dbus_error(hata or "org.bluez.Error.Canceled", "İptal edildi")
            except Exception:  # noqa: BLE001
                pass
        self._istek_zaman.stop()
        if self._istek:
            self._istek_ayarla({})

    def _istek_tamam(self):
        if self._istek and self._istek.get("durum") != "tamam":
            self._cagri = None
            self._istek_zaman.stop()
            self._istek_ayarla(dict(self._istek, durum="tamam"))
            self._tamam_zaman.start()

    def _ajan_cagri(self, _bag, _gonderen, _yol, _arayuz, yontem, parametreler, cagri):
        args = parametreler.unpack() if parametreler is not None else ()
        if yontem == "Release":
            cagri.return_value(None)
            return
        if yontem == "Cancel":
            cagri.return_value(None)
            self._istek_bitir()
            return
        yol = args[0]
        if yol not in self._nesneler:
            self._oku()
        ozet = self._cihaz_ozet(yol)
        if yontem == "AuthorizeService":
            # Eşleşmiş cihazın hizmeti (ses, dosya…) kendiliğinden; eşleşmemiş cihaz bağlanamaz
            d = (self._nesneler.get(yol) or {}).get(CIHAZ, {})
            if d.get("Paired") or d.get("Bonded"):
                cagri.return_value(None)
                if not d.get("Trusted"):
                    self._ozellik_yaz(yol, CIHAZ, "Trusted", True)
            else:
                cagri.return_dbus_error("org.bluez.Error.Rejected", "Eşleşmemiş cihaz")
            return
        if yontem in ("DisplayPasskey", "DisplayPinCode"):
            cagri.return_value(None)            # bilgi amaçlı: yanıt beklenmez
            self._onaylanan.add(yol)
            if yontem == "DisplayPasskey":
                kod, yazilan = "%06d" % int(args[1]), int(args[2])
            else:
                kod, yazilan = str(args[1]), 0
            ayni = self._istek.get("yol") == yol and self._istek.get("kod") == kod
            if not ayni and self._cagri is not None:
                self._istek_bitir()
            self._istek_ayarla(dict(ozet, tur="anahtar-goster" if yontem == "DisplayPasskey" else "pin-goster",
                                    kod=kod, yazilan=yazilan, durum=""))
            self._istek_zaman.start(90000)
            return
        # Yanıt bekleyenler: önceki istek varsa iptal
        if self._cagri is not None:
            self._istek_bitir()
        tur = {"RequestConfirmation": "onay", "RequestPinCode": "pin-iste", "RequestPasskey": "anahtar-iste",
               "RequestAuthorization": "yetki"}.get(yontem)
        if not tur:
            cagri.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", "Bilinmeyen yöntem")
            return
        self._cagri = cagri
        kod = "%06d" % int(args[1]) if yontem == "RequestConfirmation" else ""
        self._istek_ayarla(dict(ozet, tur=tur, kod=kod, yazilan=0, durum=""))
        self._istek_zaman.start(55000)          # BlueZ ajanı ~60 sn bekler

    @Slot(bool, str)
    def yanitla(self, kabul, deger):
        """Eşleştirme kartının yanıtı. deger: girilen PIN / 6 haneli kod."""
        istek, c = self._istek, self._cagri
        tur = istek.get("tur", "")
        if tur in ("anahtar-goster", "pin-goster"):
            # Yalnız "İptal" vardır: eşleştirme durdurulur
            if not kabul and istek.get("yol"):
                self._cagir(istek["yol"], CIHAZ, "CancelPairing")
            self._istek_bitir()
            return
        if c is None:
            self._istek_bitir()
            return
        _, GLib = _gio()
        self._cagri = None
        try:
            if not kabul:
                c.return_dbus_error("org.bluez.Error.Rejected", "Kullanıcı reddetti")
            elif tur == "pin-iste":
                c.return_value(GLib.Variant("(s)", (str(deger)[:16],)))
            elif tur == "anahtar-iste":
                c.return_value(GLib.Variant("(u)", (int(re.sub(r"\D", "", deger) or 0) % 1000000,)))
            else:
                c.return_value(None)
        except Exception as e:  # noqa: BLE001  (BlueZ beklemekten vazgeçmiş olabilir)
            print("angora bt: yanıt gönderilemedi:", e)
        if kabul and istek.get("yol"):
            self._onaylanan.add(istek["yol"])
        self._istek_zaman.stop()
        self._istek_ayarla({})
