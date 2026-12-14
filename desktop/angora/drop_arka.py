"""NitroDrop istemcisi (QML'de Ayar.drop ve Dosya.drop): angora-drop hizmetiyle (org.angoraos.NitroDrop) konuşur.
Telefon bağlantısı (Ayarlar → NitroDrop → Telefon) aynı nesnede org.angoraos.NitroDrop.Telefon1 arayüzündedir.

Yakındaki aygıtlar, eşleştirme, aktarımlar ve görünürlük hizmetten okunur; burada hiçbir veri uydurulmaz. Hizmet
çalışmıyorsa `hazir` False olur ve liste boş kalır. dbus-python ayrı bir GLib döngüsünde (arka iş parçacığı) çalışır
(muzik_mpris ile aynı yol); sonuçlar Qt sinyalleriyle ana iş parçacığına geçer. python3-dbus / python3-gi yoksa devre dışı."""
import os
import threading

from PySide6.QtCore import QObject, Signal, Slot, Property, QUrl

from .araclar import calistir

AD = "org.angoraos.NitroDrop"
YOL = "/org/angoraos/NitroDrop"
ARAYUZ = "org.angoraos.NitroDrop1"
TELEFON = "org.angoraos.NitroDrop.Telefon1"     # telefon bağlantısı (iPhone/Android: bildirim, mesaj, arama, kişiler)


# Aygıt simgeleri: marka logosu (MDI 7.4.47, doğrulanmış kodlar) ya da paketli SVG (AngoraOS tavşanı,
# desktop/simgeler/uzak/angora.svg → kurulu sistemde /usr/share/angora/uzak); Windows önizlemesinde de görünür.
MDI_APPLE, MDI_WINDOWS, MDI_ANDROID, MDI_LINUX, MDI_AYGITLAR = 0xF0035, 0xF05B3, 0xF0032, 0xF033D, 0xF0FB0
MDI_TELEFON, MDI_TABLET, MDI_DIZUSTU, MDI_EKRAN = 0xF011C, 0xF04F6, 0xF0322, 0xF0379
_BURASI = os.path.dirname(os.path.abspath(__file__))
_YEREL_SIMGE = os.path.normpath(os.path.join(_BURASI, "..", "simgeler", "uzak"))
SIMGE_DIZINI = _YEREL_SIMGE if os.path.isdir(_YEREL_SIMGE) else "/usr/share/angora/uzak"
_MARKA = {
    "iphone": (MDI_APPLE, "#1D1D1F", "iPhone"), "ipad": (MDI_APPLE, "#1D1D1F", "iPad"), "mac": (MDI_APPLE, "#1D1D1F", "Mac"),
    "apple": (MDI_APPLE, "#1D1D1F", "Apple aygıtı"), "windows": (MDI_WINDOWS, "#0078D4", "Windows bilgisayar"),
    "android": (MDI_ANDROID, "#3DDC84", "Android aygıt"), "linux": (MDI_LINUX, "#3A3A3C", "Linux bilgisayar"),
    "angoraos": (0, "#1450E6", "AngoraOS bilgisayar"), "bilinmiyor": (MDI_AYGITLAR, "#8E8E93", "Aygıt"),
}


def simgele(c):
    """Aygıt kaydına simge bilgisi ekler: logo (MDI kodu, 0 = SVG), logoUrl, zemin rengi, cihazSimge, turAdi."""
    tur = c.get("tur") or "bilinmiyor"
    logo, renk, ad = _MARKA.get(tur, _MARKA["bilinmiyor"])
    kasa = c.get("kasa") or ""
    cihaz = {"phone": MDI_TELEFON, "tablet": MDI_TABLET, "laptop": MDI_DIZUSTU, "desktop": MDI_EKRAN, "allInOne": MDI_EKRAN}.get(
        kasa, MDI_TELEFON if tur in ("iphone", "android") else MDI_TABLET if tur == "ipad" else MDI_DIZUSTU)
    c = dict(c)
    c.update(logo=logo, renk=renk, cihazSimge=cihaz, turAdi=ad,
             logoYol=os.path.join(SIMGE_DIZINI, "angora.svg") if tur == "angoraos" else "",
             logoUrl=QUrl.fromLocalFile(os.path.join(SIMGE_DIZINI, "angora.svg")).toString() if tur == "angoraos" else "")
    return c


def _yerli(d):
    """dbus türlerini (Dictionary, Array, String, Int64…) QML'e gidebilecek düz Python türlerine çevirir."""
    import dbus
    if isinstance(d, dbus.Boolean):
        return bool(d)
    if isinstance(d, (dbus.Int16, dbus.Int32, dbus.Int64, dbus.UInt16, dbus.UInt32, dbus.UInt64, dbus.Byte)):
        return int(d)
    if isinstance(d, dbus.Double):
        return float(d)
    if isinstance(d, (dbus.String, dbus.ObjectPath, dbus.Signature)):
        return str(d)
    if isinstance(d, dict):
        return {str(k): _yerli(v) for k, v in d.items()}
    if isinstance(d, (list, tuple)):
        return [_yerli(v) for v in d]
    return d


class DropArka(QObject):
    durumDegisti = Signal()
    cihazlarDegisti = Signal()
    senkronDegisti = Signal()
    aktarimlarDegisti = Signal()
    hazirDegisti = Signal()
    gelenIstek = Signal(str, "QVariantMap")            # istek kimliği, {gonderen, tur, model, dosyalar, baglantilar}
    eslesmeKodu = Signal(str, str, str, bool)          # senkron kimliği, ad, 6 haneli kod, biz mi başlattık
    eslesmeBitti = Signal(str, bool, str)              # senkron kimliği, başarılı, ileti
    sonuc = Signal(str, bool, str)                     # işlem, başarılı, ileti (hata iletisi Türkçe, hizmetten)
    telefonDegisti = Signal()
    telefonlarDegisti = Signal()
    # iş parçacıkları arası (GLib → Qt)
    _gelen = Signal(str, object)

    def __init__(self, ust=None):
        super().__init__(ust)
        self._durum, self._cihazlar, self._senkron, self._aktarimlar = {}, [], [], {}
        self._hazir = False
        self._telefon, self._telefonlar, self._bulunan, self._araniyor = {}, [], [], False
        self._glib = self._bag = None
        self._gelen.connect(self._isle)
        try:
            import dbus  # noqa: F401
            from dbus.mainloop.glib import DBusGMainLoop  # noqa: F401
            from gi.repository import GLib  # noqa: F401
        except ImportError:
            print("drop: python3-dbus / python3-gi yok, NitroDrop devre dışı")
            return
        hazir = threading.Event()
        threading.Thread(target=self._dongu, args=(hazir,), daemon=True).start()
        hazir.wait(3)

    # ── GLib iş parçacığı ───────────────────────────────────────
    def _dongu(self, hazir):
        import dbus
        from dbus.mainloop.glib import DBusGMainLoop
        from gi.repository import GLib
        try:
            dongu = DBusGMainLoop()
            self._bag = dbus.SessionBus(mainloop=dongu, private=True)
            self._glib = GLib
            self._bag.add_signal_receiver(self._sinyal, dbus_interface=ARAYUZ, path=YOL, member_keyword="uye")
            self._bag.add_signal_receiver(lambda: self._telefonu_oku(), signal_name="TelefonDurumu", dbus_interface=TELEFON, path=YOL)
            self._bag.add_signal_receiver(self._sahip, signal_name="NameOwnerChanged", dbus_interface="org.freedesktop.DBus",
                                          arg0=AD)
            if self._bag.name_has_owner(AD):
                self._tumunu_oku()
        except Exception as e:
            print("drop: oturum veriyoluna bağlanılamadı:", e)
            hazir.set()
            return
        hazir.set()
        GLib.MainLoop().run()

    def _sahip(self, ad, eski, yeni):
        if yeni:
            self._tumunu_oku()
        else:
            self._gelen.emit("kapandi", None)

    def _cagir(self, uye, *arg, imza=None, isim=None, sonra=None, arayuz=ARAYUZ):
        """Hizmet yöntemini eşzamansız çağırır; sonuç `sonra(yerli_deger)` ya da sonuc sinyaliyle döner."""
        def hata(e):
            ileti = e.get_dbus_message() if hasattr(e, "get_dbus_message") else str(e)
            self._gelen.emit("sonuc", (isim or uye, False, ileti or "NitroDrop hizmetine ulaşılamadı"))

        def tamam(*sonuc):
            deger = (_yerli(sonuc[0]) if len(sonuc) == 1 else [_yerli(x) for x in sonuc]) if sonuc else None
            if sonra:
                sonra(deger)
            elif isim:
                self._gelen.emit("sonuc", (isim, True, ""))

        def yap():
            try:
                self._bag.call_async(AD, YOL, arayuz, uye, imza, list(arg), tamam, hata, timeout=120)
            except Exception as e:
                hata(e)
            return False
        if self._glib:
            self._glib.idle_add(yap)
        else:
            self._gelen.emit("sonuc", (isim or uye, False, "NitroDrop hizmetine ulaşılamadı"))

    def _tumunu_oku(self):
        self._cagir("Durum", sonra=lambda d: self._gelen.emit("durum", d))
        self._cagir("Cihazlar", sonra=lambda d: self._gelen.emit("cihazlar", d))
        self._cagir("SenkronCihazlari", sonra=lambda d: self._gelen.emit("senkron", d))
        self._cagir("Aktarimlar", sonra=lambda d: self._gelen.emit("aktarimlar", d))
        self._telefonu_oku()

    def _telefonu_oku(self):
        self._cagir("Durum", arayuz=TELEFON, sonra=lambda d: self._gelen.emit("telefon", d))
        self._cagir("Telefonlar", arayuz=TELEFON, sonra=lambda d: self._gelen.emit("telefonlar", d))

    def _sinyal(self, *arg, uye=None):
        arg = [_yerli(a) for a in arg]
        if uye == "DurumDegisti":
            self._cagir("Durum", sonra=lambda d: self._gelen.emit("durum", d))
        elif uye == "CihazlarDegisti":
            self._cagir("Cihazlar", sonra=lambda d: self._gelen.emit("cihazlar", d))
            self._cagir("SenkronCihazlari", sonra=lambda d: self._gelen.emit("senkron", d))
        elif uye == "AktarimDegisti":
            self._gelen.emit("aktarim", arg)
        elif uye == "GelenIstek":
            self._gelen.emit("istek", arg)
        elif uye == "EslesmeKodu":
            self._gelen.emit("kod", arg)
        elif uye == "EslesmeBitti":
            self._gelen.emit("eslesme", arg)
            self._cagir("SenkronCihazlari", sonra=lambda d: self._gelen.emit("senkron", d))
            self._cagir("Cihazlar", sonra=lambda d: self._gelen.emit("cihazlar", d))

    # ── Qt iş parçacığı ────────────────────────────────────────
    def _isle(self, tur, d):
        if tur == "kapandi":
            self._durum, self._cihazlar, self._senkron = {}, [], []
            self._hazir_yap(False)
            self.durumDegisti.emit(); self.cihazlarDegisti.emit(); self.senkronDegisti.emit()
        elif tur == "durum":
            self._durum = d or {}
            self._hazir_yap(True)
            self.durumDegisti.emit()
        elif tur == "cihazlar":
            self._cihazlar = [simgele(c) for c in (d or [])]
            self.cihazlarDegisti.emit()
        elif tur == "senkron":
            self._senkron = [simgele(c) for c in (d or [])]
            self.senkronDegisti.emit()
        elif tur == "aktarimlar":
            self._aktarimlar = {a["kimlik"]: a for a in (d or [])}
            self.aktarimlarDegisti.emit()
        elif tur == "aktarim":
            kimlik, a = d
            eski = self._aktarimlar.get(kimlik) or {}
            # Gelen aktarım bitti: "dosya geldi" sesi (yalnız kabukta çalar; Dosyalar/Ayarlar da aynı istemciyi kurar)
            if a.get("yon") == "gelen" and a.get("durum") == "bitti" and eski.get("durum") != "bitti":
                from PySide6.QtGui import QGuiApplication
                if QGuiApplication.desktopFileName() == "angora-kabuk":
                    from . import sesler
                    sesler.cal("dosya-geldi")
            self._aktarimlar[kimlik] = a
            self.aktarimlarDegisti.emit()
        elif tur == "istek":
            self.gelenIstek.emit(d[0], d[1])
        elif tur == "kod":
            self.eslesmeKodu.emit(d[0], d[1], d[2], bool(d[3]))
        elif tur == "eslesme":
            self.eslesmeBitti.emit(d[0], bool(d[1]), d[2])
        elif tur == "sonuc":
            if d[0] == "telefonAra" and not d[1]:
                self._araniyor = False
                self.telefonlarDegisti.emit()
            self.sonuc.emit(*d)
        elif tur == "telefon":
            self._telefon = d or {}
            self.telefonDegisti.emit()
        elif tur == "telefonlar":
            self._telefonlar = d or []
            self.telefonlarDegisti.emit()
        elif tur == "bulunan":
            self._bulunan, self._araniyor = d or [], False
            self.telefonlarDegisti.emit()

    def _hazir_yap(self, h):
        if h != self._hazir:
            self._hazir = h
            self.hazirDegisti.emit()

    # ── QML ────────────────────────────────────────────────────
    hazir = Property(bool, lambda s: s._hazir, notify=hazirDegisti)
    durum = Property("QVariantMap", lambda s: s._durum, notify=durumDegisti)
    cihazlar = Property("QVariantList", lambda s: s._cihazlar, notify=cihazlarDegisti)
    senkronCihazlari = Property("QVariantList", lambda s: s._senkron, notify=senkronDegisti)
    aktarimlar = Property("QVariantList",
                          lambda s: sorted(s._aktarimlar.values(), key=lambda a: a.get("durum") not in ("onay", "suruyor")),
                          notify=aktarimlarDegisti)

    telefon = Property("QVariantMap", lambda s: s._telefon, notify=telefonDegisti)
    telefonlar = Property("QVariantList", lambda s: s._telefonlar, notify=telefonlarDegisti)
    bulunanTelefonlar = Property("QVariantList", lambda s: s._bulunan, notify=telefonlarDegisti)
    telefonAraniyor = Property(bool, lambda s: s._araniyor, notify=telefonlarDegisti)

    @Slot()
    def baslat(self):
        """Hizmet kapalıysa başlatır (systemd kullanıcı birimi)."""
        calistir(["systemctl", "--user", "start", "angora-drop.service"])

    @Slot()
    def yenile(self):
        self._tumunu_oku()

    @Slot(str, "QVariantList")
    def gonder(self, cihaz, yollar):
        yollar = [str(y.toLocalFile() if hasattr(y, "toLocalFile") else y) for y in yollar]
        yollar = [y[7:] if y.startswith("file://") else y for y in yollar]
        self._cagir("Gonder", cihaz, yollar, imza="sas", isim="gonder")

    @Slot(str, str)
    def baglantiGonder(self, cihaz, url):
        self._cagir("BaglantiGonder", cihaz, url, imza="ss", isim="baglanti")

    @Slot(str)
    def panoGonder(self, cihaz):
        self._cagir("PanoGonder", cihaz, imza="s", isim="pano")

    @Slot(str)
    def iptal(self, aktarim):
        self._cagir("Iptal", aktarim, imza="s", isim="iptal")

    @Slot(str, bool)
    def yanitla(self, istek, kabul):
        self._cagir("Yanitla", istek, kabul, imza="sb", isim="yanit")

    @Slot(str)
    def gorunurluk(self, kim):
        self._cagir("Gorunurluk", kim, imza="s", isim="gorunurluk")

    @Slot(bool)
    def apple(self, ac):
        self._cagir("AppleBaglantisi", ac, imza="b", isim="apple")

    @Slot(str)
    def eslestir(self, kimlik):
        self._cagir("Eslestir", kimlik, imza="s", isim="eslestir")

    @Slot(str, bool)
    def eslesmeYanitla(self, kimlik, onay):
        self._cagir("EslesmeYanitla", kimlik, onay, imza="sb", isim="eslesmeYanit")

    @Slot(str)
    def eslesmeyiKaldir(self, kimlik):
        self._cagir("EslesmeyiKaldir", kimlik, imza="s", isim="eslesmeKaldir")

    @Slot(int)
    def appleAra(self, saniye):
        """Paylaş menüsü açıldı: Wi-Fi internetken isteğe bağlı iPhone bağlantısı bu süre açık kalsın."""
        self._cagir("AppleAra", max(10, int(saniye)), imza="u", sonra=lambda _d: None)

    # ── Telefon (iPhone/Android: bildirim, mesaj, arama, kişiler) ──
    def _telefon_sonuc(self, isim):
        def sonra(d):
            ok, ileti = (bool(d[0]), str(d[1])) if isinstance(d, list) and len(d) == 2 else (True, "")
            self._gelen.emit("sonuc", (isim, ok, ileti))
            self._telefonu_oku()
        return sonra

    @Slot()
    def telefonAra(self):
        """Yakındaki telefonları arar (telefonda Ayarlar → Bluetooth ekranı açık olmalı); ~12 sn sürer."""
        self._araniyor = True
        self.telefonlarDegisti.emit()
        self._cagir("TelefonAra", 12, imza="u", arayuz=TELEFON, isim="telefonAra",
                    sonra=lambda d: self._gelen.emit("bulunan", d))

    @Slot(str)
    def telefonEslestir(self, adres):
        self._cagir("TelefonEslestir", adres, imza="s", arayuz=TELEFON, sonra=self._telefon_sonuc("telefonEslestir"))

    @Slot(str)
    def telefonSec(self, adres):
        self._cagir("TelefonSec", adres, imza="s", arayuz=TELEFON, sonra=lambda _d: self._telefonu_oku())

    @Slot()
    def telefonuBirak(self):
        self._cagir("TelefonuBirak", arayuz=TELEFON, sonra=lambda _d: self._telefonu_oku())

    @Slot()
    def bildirimleriBagla(self):
        self._cagir("BildirimleriBagla", arayuz=TELEFON, sonra=self._telefon_sonuc("bildirimleriBagla"))

    @Slot()
    def kisileriEsitle(self):
        self._cagir("KisileriEsitle", arayuz=TELEFON, isim="kisileriEsitle",
                    sonra=lambda n: self._gelen.emit("sonuc", ("kisileriEsitle", True, f"{n} kişi Kişiler'e eklendi.")))


_ortak = None


def ortak(ust=None):
    """Süreç başına tek istemci (Ayar ve Dosya aynı nesneyi paylaşır)."""
    global _ortak
    if _ortak is None:
        _ortak = DropArka(ust)
    return _ortak
