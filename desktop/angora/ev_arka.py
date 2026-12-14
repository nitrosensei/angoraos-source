"""Ev uygulamasının arka ucu: QML'e 'Ev' adıyla açılır (uygulamalar/ev ve kabuktaki Denetim Merkezi Ev karosu).

Kullanıcının kendi Home Assistant'ına (bir ya da birden çok ev) WebSocket ile bağlanır; odaları, aygıtları,
sahneleri, otomasyonları ve kameraları Apple Ev düzeninde sunar. Hiçbir bulut hizmetimiz yok; her şey yereldir.

QML'e açılanlar:
  durum / durumYazi      yok · baglaniyor · bagli · bekliyor · yetki
  evler, etkinEv         kayıtlı evler (HA örnekleri)
  yapi                   {odalar, favoriler, favoriSahneler, sahneler, betikler, otomasyonlar, kameralar, kategoriler}
  karo(kimlik)           tek varlığın karo verisi; karolarDegisti(kimlikler) ile tazelenir ([] = hepsi)
  ozet                   üst durum çizgisi (açık ışık sayısı, oda sıcaklığı) ve çipleri
  ik                     arayüz simgeleri (MDI 7 kodları, resmî ad tablosundan)"""
import json
import os
import time
import uuid
from datetime import datetime, timedelta, timezone

from PySide6.QtCore import Property, QFileSystemWatcher, QObject, QTimer, Signal, Slot

from . import araclar
from . import ev_giris as giris
from . import ev_marka as marka
from . import servis
from .ev_istemci import HaIstemci, VarlikDurumlari

AYAR = os.path.join(araclar.AYAR_DIZINI, "ev.json")
_YEREL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "simgeler", "ev"))
VERI = (_YEREL if os.path.isdir(_YEREL) else "/usr/share/angora/ev")


def _dosya_url(yol):
    return "file:///" + os.path.abspath(yol).replace("\\", "/").lstrip("/")


HA_LOGO = _dosya_url(os.path.join(VERI, "home-assistant.svg"))
HA_LOGO_BEYAZ = _dosya_url(os.path.join(VERI, "home-assistant-beyaz.svg"))


def _mdi_yukle():
    try:
        with open(os.path.join(VERI, "mdi-adlar.json"), encoding="utf-8") as f:
            return {a: int(k, 16) for a, k in json.load(f)["simgeler"].items()}
    except (OSError, ValueError, KeyError) as e:
        print("ev: MDI ad tablosu okunamadı:", e)
        return {}


MDI = _mdi_yukle()


def mdi(ad, yedek="home-outline"):
    """"mdi:sofa" ya da "sofa" → kod noktası."""
    if ad and ad.startswith("mdi:"):
        ad = ad[4:]
    return MDI.get(ad or "", 0) or MDI.get(yedek, 0)


# Arayüz simgeleri (QML: Ev.ik.ampul). Adlar MDI 7.4.47 resmî ad listesinden; yoksa uyarı basılır.
ARAYUZ = {
    "ev": "home", "evCizgi": "home-outline", "evEkle": "home-plus-outline", "evKaldir": "home-remove-outline",
    "ha": "home-assistant", "ampul": "lightbulb", "ampulCizgi": "lightbulb-outline", "termostat": "thermostat",
    "termometre": "thermometer", "nem": "water-percent", "kilit": "lock", "kilitAcik": "lock-open-variant",
    "kalkan": "shield-home", "kalkanTamam": "shield-check-outline", "kamera": "cctv", "kameraYok": "cctv-off",
    "hoparlor": "speaker", "tv": "television", "sahne": "palette-outline", "betik": "script-text-play-outline",
    "otomasyon": "robot-outline", "oynat": "play", "duraklat": "pause", "oynatDuraklat": "play-pause",
    "sonraki": "skip-next", "onceki": "skip-previous", "sesAcik": "volume-high", "sesKapali": "volume-off",
    "ates": "fire", "kar": "snowflake", "otomatik": "thermostat-auto", "guc": "power", "fan": "fan",
    "salinim": "arrow-oscillating", "yukari": "arrow-up", "asagi": "arrow-down", "dur": "stop", "perde": "blinds",
    "supurge": "robot-vacuum", "sarj": "home-lightning-bolt-outline", "yildiz": "star", "yildizCizgi": "star-outline",
    "zil": "bell-outline", "zilRozet": "bell-badge-outline", "arti": "plus", "kapat": "close", "asagiOk": "chevron-down",
    "ileri": "chevron-right", "geri": "chevron-left", "ara": "magnify", "tik": "check", "uyari": "alert-circle-outline",
    "web": "web", "anahtar": "key-variant", "ayar": "cog-outline", "yenile": "refresh", "ag": "lan-connect",
    "agYok": "lan-disconnect", "disAc": "open-in-new", "bilgi": "information-outline", "grafik": "chart-line-variant",
    "nokta": "dots-horizontal", "cikis": "logout", "gunes": "white-balance-sunny", "renk": "palette",
    "isi": "sun-thermometer", "yaprak": "leaf", "ampulGrup": "lightbulb-group", "evAlarm": "home-alert-outline",
}
IK = {}
for _a, _ad in ARAYUZ.items():
    IK[_a] = MDI.get(_ad, 0)
    if MDI and not IK[_a]:
        print("ev: MDI simgesi yok:", _ad)

GORUNUR = {"light", "switch", "input_boolean", "fan", "climate", "cover", "lock", "media_player", "sensor", "binary_sensor",
           "vacuum", "camera", "scene", "script", "automation", "alarm_control_panel", "humidifier", "water_heater", "valve",
           "button", "input_button", "siren", "lawn_mower"}
ACILIR = {"light", "switch", "input_boolean", "fan", "humidifier", "siren", "automation"}     # dokununca aç/kapa
SENSOR_SINIFLARI = {"temperature", "humidity", "carbon_dioxide", "pm25", "pm10", "illuminance", "power", "aqi",
                    "volatile_organic_compounds", "pressure", "moisture", "battery"}
GUVENLIK_IKILI = {"door", "window", "garage_door", "opening", "motion", "occupancy", "presence", "smoke", "moisture",
                  "gas", "carbon_monoxide", "safety", "tamper", "lock", "vibration", "sound"}
# Sıralama: önce denetlenebilir aygıtlar, sonra algılayıcılar
SIRA = {"isik": 0, "anahtar": 1, "fan": 2, "iklim": 3, "perde": 4, "kilit": 5, "alarm": 6, "medya": 7, "supurge": 8,
        "nem": 9, "vana": 10, "dugme": 11, "ikili": 12, "sensor": 13, "kamera": 14}
ODA_SIMGESI = (("salon", "sofa"), ("oturma", "sofa"), ("yatak", "bed"), ("mutfak", "stove"), ("banyo", "shower"),
               ("tuvalet", "toilet"), ("ofis", "desk"), ("çalışma", "desk"), ("calisma", "desk"), ("çocuk", "teddy-bear"),
               ("garaj", "garage"), ("bahçe", "flower-outline"), ("bahce", "flower-outline"), ("balkon", "balcony"),
               ("antre", "door"), ("giriş", "door"), ("koridor", "door"), ("merdiven", "stairs"), ("çamaşır", "washing-machine"),
               ("yemek", "silverware-fork-knife"), ("spor", "dumbbell"), ("çatı", "home-roof"), ("teras", "balcony"),
               ("living", "sofa"), ("bed", "bed"), ("kitchen", "stove"), ("bath", "shower"), ("office", "desk"))
SARI, TURUNCU, MAVI, YESIL, MOR, TURKUAZ, KIRMIZI = "#FFCC00", "#FF9F0A", "#0A84FF", "#30D158", "#BF5AF2", "#64D2FF", "#FF453A"


def _ayar_oku():
    try:
        with open(AYAR, encoding="utf-8") as f:
            a = json.load(f)
            return a if isinstance(a, dict) else {}
    except (OSError, ValueError):
        return {}


def _ayar_yaz(a):
    os.makedirs(os.path.dirname(AYAR), exist_ok=True)
    gecici = AYAR + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(a, f, ensure_ascii=False, indent=2)
    os.replace(gecici, AYAR)


def sayi(v, ondalik=1):
    """22.5 → "22,5"; 22.0 → "22"."""
    try:
        f = float(v)
    except (TypeError, ValueError):
        return str(v)
    m = "%.*f" % (ondalik, f)
    if "." in m:
        m = m.rstrip("0").rstrip(".")
    if m == "-0":
        m = "0"
    return m.replace(".", ",")


def _sirala_anahtari(m):
    tablo = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")
    return (m or "").translate(tablo).lower()


def _ozne(a, k, v=None):
    x = a.get(k)
    return v if x is None else x


class _Kisici:
    """Sürüklemelerde servis çağrılarını seyreltir: en çok aralık başına bir çağrı, son değer mutlaka gider."""

    def __init__(self, aralik=0.2):
        self.aralik = aralik
        self._son = {}
        self._bekleyen = {}

    def calistir(self, anahtar, is_):
        simdi = time.monotonic()
        kalan = self.aralik - (simdi - self._son.get(anahtar, 0))
        if kalan <= 0 and anahtar not in self._bekleyen:
            self._son[anahtar] = simdi
            is_()
            return
        ilk = anahtar not in self._bekleyen
        self._bekleyen[anahtar] = is_
        if ilk:
            QTimer.singleShot(int(max(0, kalan) * 1000) + 1, lambda: self._bosalt(anahtar))

    def _bosalt(self, anahtar):
        is_ = self._bekleyen.pop(anahtar, None)
        if is_:
            self._son[anahtar] = time.monotonic()
            is_()


class EvArka(QObject):
    durumDegisti = Signal()
    evlerDegisti = Signal()
    kesifDegisti = Signal()
    girisDegisti = Signal()
    yapiDegisti = Signal()
    ozetDegisti = Signal()
    odaOzetleriDegisti = Signal()
    bildirimlerDegisti = Signal()
    karolarDegisti = Signal("QStringList")     # [] = hepsi
    markaHazir = Signal(str)                   # tümleştirme simgesi indirildi (alan)
    adresSonuc = Signal(bool, str, str)        # başarı, ileti, düzeltilmiş adres
    gecmisHazir = Signal(str, "QVariantList")  # kimlik, [[zaman_ms, değer]]
    islemHatasi = Signal(str, str)             # başlık, ileti

    def __init__(self, kabuk=False):
        super().__init__()
        if servis._kopru is None:
            servis._kopru = servis._Kopru()
        self._kabuk = kabuk
        self._ayar = _ayar_oku()
        self._durum = "yok"
        self._yetki_ileti = ""
        self._kesifler = []
        self._kesfediyor = False
        self._giris = {"durum": "", "ileti": ""}
        self._oturum = None                    # TarayiciGirisi
        self._belirtecler = {}                 # ev kimliği → {erisim, yenileme, bitis, istemci, yontem}
        self._anahtarlik_uyari = ""
        self._yapi = self._bos_yapi()
        self._karolar = {}
        self._ozet = {"metin": "", "cipler": []}
        self._oda_ozetleri = {}
        self._bildirimler = {}
        self._yapilandirma = {}
        self._alanlar = []                     # HA sırasıyla [{area_id, name, icon, picture}]
        self._cihazlar = {}
        self._kayitlar = {}
        self._girisler = {}                    # config entry kimliği → {domain, title}
        self._markalar = {}                    # "alan|koyu" → dosya url'si, "" (yok) ya da None (iniyor)
        self._durumlar = VarlikDurumlari()
        self._kirli = set()
        self._yapi_kirli = True
        self._yedekler = {}                    # iyimser güncellemeden önceki durum
        self._kisici = _Kisici()
        self._dogrulayici = None
        self._giris_adresi = ""

        self._istemci = HaIstemci(self)
        self._istemci.durumDegisti.connect(self._istemci_durumu)
        self._istemci.baglandi.connect(self._baglandi)
        self._istemci.yetkiHatasi.connect(self._yetki_hatasi)
        self._istemci.kalici_abone({"type": "subscribe_entities"}, self._varlik_olayi)
        self._istemci.kalici_abone({"type": "persistent_notification/subscribe"}, self._bildirim_olayi)
        for olay in ("area_registry_updated", "device_registry_updated", "entity_registry_updated", "core_config_updated"):
            self._istemci.kalici_abone({"type": "subscribe_events", "event_type": olay}, lambda _o, t=olay: self._kayit_degisti(t))

        self._yayin = QTimer(self)
        self._yayin.setSingleShot(True)
        self._yayin.setInterval(60)
        self._yayin.timeout.connect(self._yayinla)
        self._kayit_zaman = QTimer(self)
        self._kayit_zaman.setSingleShot(True)
        self._kayit_zaman.setInterval(800)
        self._kayit_zaman.timeout.connect(self._kayitlari_al)
        self._sayac = QTimer(self)              # "5 sn sonra yeniden denenecek" yazısı için
        self._sayac.setInterval(1000)
        self._sayac.timeout.connect(self.durumDegisti.emit)

        if kabuk:
            # Uygulamada ev eklenir/kaldırılırsa kabuk da izler
            self._izci = QFileSystemWatcher(self)
            os.makedirs(araclar.AYAR_DIZINI, exist_ok=True)
            self._izci.addPath(araclar.AYAR_DIZINI)
            self._izci.directoryChanged.connect(lambda _d: QTimer.singleShot(300, self._ayar_tazele))
        if self._etkin():
            self._baglan()

    # ── Özellikler ─────────────────────────────────────────────
    def _durum_yazi(self):
        e = self._etkin()
        ad = (e or {}).get("ad") or "Home Assistant"
        if self._durum == "yok":
            return ""
        if self._durum == "baglaniyor":
            return ad + " evine bağlanılıyor…"
        if self._durum == "bekliyor":
            k = self._istemci.sonraki_deneme()
            return "Bağlantı yok" + (" · %d sn sonra yeniden denenecek" % k if k else " · yeniden deneniyor…")
        if self._durum == "yetki":
            return self._yetki_ileti or "Girişin süresi doldu. Yeniden bağlanın."
        return ""

    durum = Property(str, lambda s: s._durum, notify=durumDegisti)
    durumYazi = Property(str, _durum_yazi, notify=durumDegisti)
    surum = Property(str, lambda s: s._istemci.surum, notify=durumDegisti)
    evler = Property("QVariantList", lambda s: [dict(e, etkin=e["id"] == s._ayar.get("etkin")) for e in s._evler()], notify=evlerDegisti)
    etkinEv = Property("QVariantMap", lambda s: s._etkin() or {}, notify=evlerDegisti)
    kesifler = Property("QVariantList", lambda s: s._kesifler, notify=kesifDegisti)
    kesfediyor = Property(bool, lambda s: s._kesfediyor, notify=kesifDegisti)
    giris = Property("QVariantMap", lambda s: s._giris, notify=girisDegisti)
    anahtarlikUyari = Property(str, lambda s: s._anahtarlik_uyari, notify=evlerDegisti)
    yapi = Property("QVariantMap", lambda s: s._yapi, notify=yapiDegisti)
    ozet = Property("QVariantMap", lambda s: s._ozet, notify=ozetDegisti)
    # Oda başlıklarındaki canlı değerler ayrı tutulur: yapı (ve QML'deki Repeater'lar) her sıcaklık değişiminde yeniden kurulmasın
    odaOzetleri = Property("QVariantMap", lambda s: s._oda_ozetleri, notify=odaOzetleriDegisti)
    bildirimler = Property("QVariantList", lambda s: sorted(s._bildirimler.values(), key=lambda b: b.get("zaman", ""), reverse=True),
                           notify=bildirimlerDegisti)
    ik = Property("QVariantMap", lambda s: IK, constant=True)
    varsayilanAdres = Property(str, lambda s: giris.VARSAYILAN_ADRES, constant=True)
    haLogo = Property(str, lambda s: HA_LOGO, constant=True)
    haLogoBeyaz = Property(str, lambda s: HA_LOGO_BEYAZ, constant=True)

    @Slot(str, bool, result=str)
    def marka(self, alan, koyu):
        """Tümleştirme simgesinin dosya adresi; henüz yoksa "" döner, arka planda indirilir ve markaHazir yayılır."""
        if not marka.gecerli(alan):
            return ""
        anahtar = alan + ("|k" if koyu else "|a")
        if anahtar in self._markalar:
            return self._markalar[anahtar] or ""
        yol = marka.onbellekte(alan, koyu)
        if yol is not None:
            self._markalar[anahtar] = _dosya_url(yol) if yol else ""
            return self._markalar[anahtar]
        self._markalar[anahtar] = None
        e = self._etkin() or {}
        taban, erisim = e.get("url", ""), (self._belirtecler.get(e.get("id")) or {}).get("erisim", "")

        def bitti(yol):
            if yol is None:                     # ağ yok: sonra yeniden denensin
                self._markalar.pop(anahtar, None)
                return
            self._markalar[anahtar] = _dosya_url(yol) if yol else ""
            if yol:
                self.markaHazir.emit(alan)
        servis.arka(lambda: marka.indir(alan, koyu, taban, erisim), bitti)
        return ""

    @Slot(str, result="QVariantMap")
    def karo(self, kimlik):
        return self._karolar.get(kimlik) or {}

    # ── Ev kayıtları ───────────────────────────────────────────
    def _evler(self):
        return [e for e in self._ayar.get("evler", []) if isinstance(e, dict) and e.get("id")]

    def _etkin(self):
        evler = self._evler()
        for e in evler:
            if e["id"] == self._ayar.get("etkin"):
                return e
        return evler[0] if evler else None

    def _kaydet(self):
        try:
            _ayar_yaz(self._ayar)
        except OSError as e:
            print("ev: ayarlar yazılamadı:", e)

    def _ayar_tazele(self):
        """(Kabuk) ev.json değişti: etkin ev değiştiyse yeniden bağlan."""
        yeni = _ayar_oku()
        eski_etkin = (self._etkin() or {}).get("id")
        self._ayar = yeni
        self.evlerDegisti.emit()
        e = self._etkin()
        if not e:
            self._istemci.kes()
            self._sifirla()
            self._durum_ayarla("yok")
        elif e["id"] != eski_etkin or self._durum in ("yok", "yetki"):
            self._belirtecler.pop(e["id"], None)
            self._baglan()
        else:
            self._yapi_kirli = True
            self._yayin.start()

    @Slot(str)
    def evSec(self, kimlik):
        if kimlik == (self._etkin() or {}).get("id") and self._durum not in ("yetki", "yok"):
            return
        if not any(e["id"] == kimlik for e in self._evler()):
            return
        self._ayar["etkin"] = kimlik
        self._kaydet()
        self.evlerDegisti.emit()
        self._baglan()

    @Slot(str)
    def evKaldir(self, kimlik):
        e = next((x for x in self._evler() if x["id"] == kimlik), None)
        if not e:
            return
        b = self._belirtecler.pop(kimlik, None)

        def is_():
            if b and b.get("yontem") == "oauth":
                giris.belirtec_iptal(e["url"], b.get("yenileme"))
            try:
                giris.anahtarlik_sil(kimlik)
            except giris.AnahtarlikYok:
                pass
        servis.arka(is_)
        self._ayar["evler"] = [x for x in self._evler() if x["id"] != kimlik]
        self._ayar.get("favoriler", {}).pop(kimlik, None)
        if self._ayar.get("etkin") == kimlik:
            self._ayar["etkin"] = (self._evler() or [{}])[0].get("id", "")
        self._kaydet()
        self.evlerDegisti.emit()
        if self._etkin():
            self._baglan()
        else:
            self._istemci.kes()
            self._sifirla()
            self._durum_ayarla("yok")

    def _ev_ekle(self, url, ad, belirtec, yontem):
        mevcut = next((e for e in self._evler() if e["url"] == url), None)
        kimlik = mevcut["id"] if mevcut else uuid.uuid4().hex[:12]
        if not mevcut:
            self._ayar.setdefault("evler", []).append({"id": kimlik, "ad": ad or "Ev", "url": url})
        belirtec = dict(belirtec, yontem=yontem)
        self._belirtecler[kimlik] = belirtec
        self._ayar["etkin"] = kimlik
        self._kaydet()
        self.evlerDegisti.emit()
        self._anahtarliga_yaz(kimlik, ad, belirtec)
        self._baglan()

    def _anahtarliga_yaz(self, kimlik, ad, belirtec):
        def is_():
            try:
                giris.anahtarlik_kaydet(kimlik, ad, belirtec)
                return ""
            except giris.AnahtarlikYok as e:
                return str(e) or "Anahtarlık yok"

        def geri(hata):
            uyari = "Giriş bilgileri parola deposuna kaydedilemedi; uygulamayı kapatınca yeniden bağlanmanız gerekecek." if hata else ""
            if uyari != self._anahtarlik_uyari:
                self._anahtarlik_uyari = uyari
                self.evlerDegisti.emit()
        servis.arka(is_, geri)

    # ── Keşif ve oturum açma ───────────────────────────────────
    @Slot()
    def kesfet(self):
        if self._kesfediyor:
            return
        self._kesfediyor = True
        self.kesifDegisti.emit()

        def geri(liste):
            kayitli = {e["url"] for e in self._evler()}
            self._kesifler = [dict(k, kayitli=k["url"] in kayitli) for k in (liste or [])]
            self._kesfediyor = False
            self.kesifDegisti.emit()
        servis.arka(giris.kesfet, geri)

    @Slot(str)
    def adresDene(self, metin):
        url = giris.adres_duzelt(metin)
        if not url:
            self.adresSonuc.emit(False, "Bir adres yazın; örneğin homeassistant.local", "")
            return
        servis.arka(lambda: giris.yokla(url), lambda r: self.adresSonuc.emit(bool(r and r["tamam"]), (r or {}).get("ileti", ""), url))

    def _giris_ayarla(self, durum, ileti=""):
        self._giris = {"durum": durum, "ileti": ileti}
        self.girisDegisti.emit()

    @Slot(str)
    def tarayicidaGiris(self, metin):
        url = giris.adres_duzelt(metin)
        if not url:
            return
        self.girisIptal()
        o = giris.TarayiciGirisi(url, self)
        self._oturum = o
        kapi = o.kapi_ac()
        if not kapi:
            self._giris_ayarla("hata", "Giriş başlatılamadı. Yeniden deneyin.")
            return
        self._giris_ayarla("hazirlaniyor")
        o.hazir.connect(self._tarayici_hazir)
        o.bitti.connect(lambda kod, istemci, hata: self._oturum_bitti(o, url, kod, istemci, hata))
        servis.arka(lambda: giris.istemci_sec(url, kapi), lambda r: o.baslat(*r) if self._oturum is o and r else None)

    def _tarayici_hazir(self, adres):
        self._giris_adresi = adres
        self._giris_ayarla("tarayici")
        giris.tarayicida_ac(adres)

    @Slot()
    def tarayiciyiYenidenAc(self):
        if self._oturum and getattr(self, "_giris_adresi", ""):
            giris.tarayicida_ac(self._giris_adresi)

    @Slot()
    def girisIptal(self):
        o, self._oturum = self._oturum, None
        if o:
            o.iptal()
            o.deleteLater()
        if self._dogrulayici:
            self._dogrulayici.kes()
            self._dogrulayici.deleteLater()
            self._dogrulayici = None
        if self._giris["durum"]:
            self._giris_ayarla("")

    def _oturum_bitti(self, o, url, kod, istemci, hata):
        if self._oturum is not o:
            return
        self._oturum = None
        o.deleteLater()
        if not kod:
            self._giris_ayarla("hata" if hata else "", hata)
            return
        self._giris_ayarla("aliniyor")

        def geri(b):
            if not b or b.get("hata"):
                self._giris_ayarla("hata", (b or {}).get("ileti") or "Giriş tamamlanamadı. Yeniden deneyin.")
                return
            ad = next((k["ad"] for k in self._kesifler if k["url"] == url), "Ev")
            self._giris_ayarla("tamam")
            self._ev_ekle(url, ad, b, "oauth")
        servis.arka(lambda: giris.belirtec_al(url, istemci, kod), geri)

    @Slot(str, str)
    def belirtecleGiris(self, metin, belirtec):
        """Uzun ömürlü erişim belirteci (HA → Profil → Güvenlik). Önce bağlanıp doğrular, sonra kaydeder."""
        url = giris.adres_duzelt(metin)
        belirtec = (belirtec or "").strip()
        if not url or not belirtec:
            self._giris_ayarla("hata", "Adresi ve erişim kodunu yazın.")
            return
        self.girisIptal()
        self._giris_ayarla("aliniyor")
        d = HaIstemci(self)
        self._dogrulayici = d

        def tamam(_surum):
            if self._dogrulayici is not d:
                return
            self._dogrulayici = None
            d.kes()
            d.deleteLater()
            ad = next((k["ad"] for k in self._kesifler if k["url"] == url), "Ev")
            self._giris_ayarla("tamam")
            self._ev_ekle(url, ad, {"erisim": belirtec, "yenileme": "", "bitis": 0, "istemci": ""}, "belirtec")

        def red(_ileti):
            if self._dogrulayici is not d:
                return
            self._dogrulayici = None
            d.kes()
            d.deleteLater()
            self._giris_ayarla("hata", "Erişim kodu kabul edilmedi. Home Assistant'ta Profil → Güvenlik bölümünden yeni bir kod oluşturup yapıştırın.")

        def durum(s):
            if s == "bekliyor" and self._dogrulayici is d:
                self._dogrulayici = None
                d.kes()
                d.deleteLater()
                self._giris_ayarla("hata", "Home Assistant'a ulaşılamadı. Adresi kontrol edin.")
        d.baglandi.connect(tamam)
        d.yetkiHatasi.connect(red)
        d.durumDegisti.connect(durum)
        d.baglan(url, lambda geri, _yenile: geri(belirtec))

    @Slot()
    def yenidenGiris(self):
        """Oturum geçersiz: etkin ev için tarayıcıda yeniden giriş."""
        e = self._etkin()
        if e:
            self.tarayicidaGiris(e["url"])

    # ── Bağlantı ───────────────────────────────────────────────
    def _durum_ayarla(self, d):
        if d != self._durum:
            self._durum = d
            if d == "bekliyor":
                self._sayac.start()
            else:
                self._sayac.stop()
        self.durumDegisti.emit()

    def _sifirla(self):
        self._durumlar.temizle()
        self._karolar = {}
        self._alanlar, self._cihazlar, self._kayitlar, self._girisler = [], {}, {}, {}
        self._yapilandirma = {}
        self._bildirimler = {}
        self._yapi = self._bos_yapi()
        self._ozet = {"metin": "", "cipler": []}
        self._oda_ozetleri = {}
        self.odaOzetleriDegisti.emit()
        self.yapiDegisti.emit()
        self.ozetDegisti.emit()
        self.bildirimlerDegisti.emit()
        self.karolarDegisti.emit([])

    def _baglan(self):
        e = self._etkin()
        if not e:
            return
        self._sifirla()
        self._durum_ayarla("baglaniyor")
        kimlik = e["id"]
        self._istemci.baglan(e["url"], lambda geri, yenile: self._belirtec_ver(kimlik, geri, yenile))

    @Slot()
    def yenidenDene(self):
        if self._durum == "yetki":
            self._baglan()
        else:
            self._istemci.simdi_dene()

    def _belirtec_ver(self, kimlik, geri, yenile):
        e = next((x for x in self._evler() if x["id"] == kimlik), None)
        if not e or kimlik != (self._etkin() or {}).get("id"):
            return
        b = self._belirtecler.get(kimlik)
        if b is None:
            def oku():
                try:
                    return {"b": giris.anahtarlik_oku(kimlik)}
                except giris.AnahtarlikYok as h:
                    return {"hata": str(h)}

            def okundu(r):
                r = r or {}
                if r.get("b"):
                    self._belirtecler[kimlik] = r["b"]
                    self._belirtec_ver(kimlik, geri, yenile)
                else:
                    if r.get("hata") and r["hata"] != self._anahtarlik_uyari:
                        self._anahtarlik_uyari = "Giriş bilgileri parola deposundan okunamadı. Yeniden bağlanın."
                        self.evlerDegisti.emit()
                    geri(None)
            servis.arka(oku, okundu)
            return
        if b.get("yontem") == "belirtec" or not b.get("yenileme"):
            geri(b.get("erisim"))
            return
        if not yenile and b.get("bitis", 0) - 60 > time.time():
            geri(b["erisim"])
            return

        def yenilendi(y):
            if not y or y.get("hata") == "ag":
                self._istemci._olu_baglanti()          # ağ sorunu: oturumu silme, sonra yeniden dene
                return
            if y.get("hata"):
                geri(None)
                return
            y["yontem"] = "oauth"
            self._belirtecler[kimlik] = y
            self._anahtarliga_yaz(kimlik, e.get("ad"), y)
            geri(y["erisim"])
        servis.arka(lambda: giris.belirtec_yenile(e["url"], b.get("istemci") or giris.ISTEMCI_KIMLIGI, b["yenileme"]), yenilendi)

    def _istemci_durumu(self, d):
        if d == "bagli":
            return                                     # _baglandi yükleme bitince "bagli" der
        if d in ("baglaniyor", "dogrulaniyor"):
            self._durum_ayarla("bagli" if self._durum == "bagli" and self._karolar else "baglaniyor")
        elif d == "bekliyor":
            self._durum_ayarla("bekliyor")
        elif d == "yetkisiz":
            self._durum_ayarla("yetki")
        elif d == "kapali" and not self._etkin():
            self._durum_ayarla("yok")

    def _yetki_hatasi(self, ileti):
        self._yetki_ileti = "Girişin süresi doldu. Yeniden bağlanın."
        e = self._etkin()
        if e:
            self._belirtecler.pop(e["id"], None)
        self._durum_ayarla("yetki")

    def _baglandi(self, _surum):
        self._durumlar.temizle()
        self._istemci.istek({"type": "get_config"}, self._yapilandirma_geldi)
        self._kayitlari_al()

    def _yapilandirma_geldi(self, basari, s):
        if not basari or not isinstance(s, dict):
            return
        self._yapilandirma = s
        e = self._etkin()
        ad = s.get("location_name")
        if e and ad and e.get("ad") != ad:
            e["ad"] = ad
            self._kaydet()
            self.evlerDegisti.emit()
        self._yapi_kirli = True
        self._yayin.start()

    def _kayit_degisti(self, tur):
        if tur == "core_config_updated":
            self._istemci.istek({"type": "get_config"}, self._yapilandirma_geldi)
        else:
            self._kayit_zaman.start()

    def _kayitlari_al(self):
        def alan(b, s):
            if b and isinstance(s, list):
                self._alanlar = s
                self._yapi_kirli = True
                self._yayin.start()

        def cihaz(b, s):
            if b and isinstance(s, list):
                self._cihazlar = {c["id"]: c for c in s if isinstance(c, dict) and c.get("id")}
                self._yapi_kirli = True
                self._yayin.start()

        def varlik(b, s):
            if b and isinstance(s, list):
                self._kayitlar = {k["entity_id"]: k for k in s if isinstance(k, dict) and k.get("entity_id")}
                self._yapi_kirli = True
                self._yayin.start()
        self._istemci.istek({"type": "config/area_registry/list"}, alan)
        self._istemci.istek({"type": "config/device_registry/list"}, cihaz)
        self._istemci.istek({"type": "config/entity_registry/list"}, varlik)

        def girisler(b, s):
            if b and isinstance(s, list):
                self._girisler = {g["entry_id"]: g for g in s if isinstance(g, dict) and g.get("entry_id")}
                self._yapi_kirli = True
                self._yayin.start()
        self._istemci.istek({"type": "config_entries/get"}, girisler)

    def _varlik_olayi(self, olay):
        degisen = self._durumlar.uygula(olay)
        for k in degisen:
            self._yedekler.pop(k, None)
        if olay.get("r") or len(olay.get("a") or {}) > 3:
            self._yapi_kirli = True            # ilk tam liste ya da silinen varlık: yapıyı baştan kur
        self._kirli |= degisen
        if not self._yayin.isActive():
            self._yayin.start()

    def _bildirim_olayi(self, olay):
        tur = olay.get("type")
        bildirimler = olay.get("notifications") or {}
        if tur == "current":
            self._bildirimler = {}
        for nid, n in bildirimler.items():
            if tur == "removed":
                self._bildirimler.pop(nid, None)
                continue
            self._bildirimler[nid] = {"id": nid, "baslik": n.get("title") or "Home Assistant", "ileti": n.get("message") or "",
                                      "zaman": n.get("created_at") or ""}
            if tur == "added" and self._kabuk:
                servis.baslat_arka(["notify-send", "-a", "Ev", "-i", "angora-ev", n.get("title") or "Home Assistant",
                                    (n.get("message") or "")[:400]])
        self.bildirimlerDegisti.emit()

    @Slot(str)
    def bildirimKapat(self, nid):
        self._bildirimler.pop(nid, None)
        self.bildirimlerDegisti.emit()
        self._istemci.servis("persistent_notification", "dismiss", {"notification_id": nid})

    # ── Varlıklardan karolar ───────────────────────────────────
    @staticmethod
    def _bos_yapi():
        return {"odalar": [], "favoriler": [], "favoriSahneler": [], "sahneler": [], "betikler": [], "otomasyonlar": [],
                "kameralar": [], "kategoriler": {"isik": [], "iklim": [], "guvenlik": [], "medya": []}, "favoriElle": False,
                "bos": True}

    def _birim(self):
        return ((self._yapilandirma.get("unit_system") or {}).get("temperature")) or "°C"

    def _oda(self, eid):
        k = self._kayitlar.get(eid) or {}
        if k.get("area_id"):
            return k["area_id"]
        c = self._cihazlar.get(k.get("device_id") or "")
        return (c or {}).get("area_id") or ""

    def _gizli(self, eid, e):
        alan = eid.split(".", 1)[0]
        if alan not in GORUNUR:
            return True
        k = self._kayitlar.get(eid) or {}
        if k.get("hidden_by") or k.get("disabled_by") or k.get("entity_category"):
            return True
        a = e["a"]
        if alan == "sensor":
            if a.get("device_class") not in SENSOR_SINIFLARI:
                return True
            try:
                float(e["s"])
            except (TypeError, ValueError):
                return e["s"] not in ("unavailable", "unknown")
        if alan == "binary_sensor" and a.get("device_class") in ("update", "problem", "running", "plug", "power", "light", "heat",
                                                                    "cold", "battery_charging", "connectivity"):
            return True
        return False

    def _karo_kur(self, eid, e):
        a = e["a"]
        s = e["s"]
        alan = eid.split(".", 1)[0]
        sinif = a.get("device_class") or ""
        oda = self._oda(eid)
        oda_ad = next((x.get("name", "") for x in self._alanlar if x.get("area_id") == oda), "")
        tam_ad = a.get("friendly_name") or eid.split(".", 1)[1].replace("_", " ").capitalize()
        ad = tam_ad
        if oda_ad and ad.lower().startswith(oda_ad.lower() + " ") and len(ad) > len(oda_ad) + 1:
            kalan = ad[len(oda_ad) + 1:]
            # Oda adı kırpılınca geriye iyelik ekli tek sözcük kalıyorsa (ör. "… Işığı") tam ad korunur
            if " " in kalan.strip() or kalan.rstrip()[-1:].lower() not in "ıiuü":
                ad = kalan[:1].upper() + kalan[1:]
        yok = s in ("unavailable", "unknown") and alan not in ("scene", "button", "input_button", "script")
        k = {"kimlik": eid, "alan": alan, "ad": ad, "tamAd": tam_ad, "oda": oda, "odaAd": oda_ad, "durum": s, "sinif": sinif,
             "acik": False, "renk": SARI, "durumYazi": "", "buyuk": "", "yanitYok": s == "unavailable", "dokun": "ac",
             "parlaklik": -1, "kategori": "", "tur": "diger"}
        u = self._birim()
        if alan == "light":
            k.update(tur="isik", kategori="isik", acik=s == "on")
            modlar = a.get("supported_color_modes") or []
            parlak = a.get("brightness")
            k["parlaklik"] = round(parlak / 255, 3) if (s == "on" and parlak is not None) else (0 if s != "on" else 1)
            k["kisilebilir"] = any(m != "onoff" for m in modlar)
            k["renkli"] = any(m in ("hs", "xy", "rgb", "rgbw", "rgbww") for m in modlar)
            k["sicaklikli"] = "color_temp" in modlar or k["renkli"] and bool(a.get("min_color_temp_kelvin"))
            k["kelvin"] = a.get("color_temp_kelvin") or 0
            k["minKelvin"] = a.get("min_color_temp_kelvin") or 2000
            k["maxKelvin"] = a.get("max_color_temp_kelvin") or 6500
            hs = a.get("hs_color") or [0, 0]
            k["ton"], k["doygunluk"] = float(hs[0] or 0), float(hs[1] or 0) / 100
            k["renkModu"] = a.get("color_mode") or ""
            rgb = a.get("rgb_color")
            if s == "on" and rgb and k["renkModu"] in ("hs", "xy", "rgb", "rgbw", "rgbww") and k["doygunluk"] > 0.12:
                k["renk"] = "#%02X%02X%02X" % tuple(int(x) for x in rgb[:3])
            elif s == "on" and k["kelvin"]:
                k["renk"] = "#FFB340" if k["kelvin"] < 3200 else SARI if k["kelvin"] < 4800 else "#FFF1C4"
            k["durumYazi"] = ("%" + str(max(1, round(k["parlaklik"] * 100)))) if s == "on" and k["kisilebilir"] else ("Açık" if s == "on" else "Kapalı")
            k["simge"] = mdi(a.get("icon"), "lightbulb-group" if a.get("entity_id") else "lightbulb") if s == "on" else \
                mdi(a.get("icon"), "lightbulb-group-outline" if a.get("entity_id") else "lightbulb-outline")
        elif alan in ("switch", "input_boolean"):
            prizli = sinif == "outlet"
            k.update(tur="anahtar", acik=s == "on", renk=YESIL if prizli else SARI, durumYazi="Açık" if s == "on" else "Kapalı")
            k["simge"] = mdi(a.get("icon"), "power-socket-eu" if prizli else ("toggle-switch-variant" if s == "on" else "toggle-switch-variant-off"))
        elif alan == "fan":
            yuzde = a.get("percentage")
            k.update(tur="fan", kategori="iklim", acik=s == "on", renk=TURKUAZ, yuzde=yuzde if yuzde is not None else (100 if s == "on" else 0),
                     adim=a.get("percentage_step") or 1, salinim=a.get("oscillating"), hizli=bool((a.get("supported_features") or 0) & 1))
            k["durumYazi"] = ("%" + str(yuzde)) if s == "on" and yuzde else ("Açık" if s == "on" else "Kapalı")
            k["simge"] = mdi(a.get("icon"), "fan" if s == "on" else "fan-off")
        elif alan == "climate":
            eylem = a.get("hvac_action") or ""
            gecerli = a.get("current_temperature")
            hedef = a.get("temperature")
            alt, ust = a.get("target_temp_low"), a.get("target_temp_high")
            k.update(tur="iklim", kategori="iklim", acik=s not in ("off", "unavailable", "unknown"), dokun="ayrinti",
                     sicaklik=gecerli, hedef=hedef, hedefAlt=alt, hedefUst=ust, mod=s, modlar=a.get("hvac_modes") or [],
                     eylem=eylem, enAz=a.get("min_temp", 7), enCok=a.get("max_temp", 35), adim=a.get("target_temp_step") or 0.5,
                     nem=a.get("current_humidity"), birim=u)
            k["renk"] = TURKUAZ if (eylem == "cooling" or s == "cool") else YESIL if s in ("dry", "fan_only") else TURUNCU
            hedef_yazi = (sayi(alt) + "–" + sayi(ust) + "°") if (s == "heat_cool" and alt is not None and ust is not None) else \
                (sayi(hedef) + "°" if hedef is not None else "")
            ne = {"heating": "Isıtılıyor", "cooling": "Soğutuluyor", "drying": "Nem alınıyor", "fan": "Fan", "idle": "Hedefte",
                  "off": "Kapalı", "preheating": "Ön ısıtma", "defrosting": "Buz çözülüyor"}.get(eylem)
            if not ne:
                ne = {"heat": "Isıtma", "cool": "Soğutma", "heat_cool": "Isıt ve Soğut", "auto": "Otomatik", "dry": "Nem alma",
                      "fan_only": "Fan", "off": "Kapalı"}.get(s, "")
            k["durumYazi"] = "Kapalı" if s == "off" else ne + (" · " + hedef_yazi if hedef_yazi else "")
            k["buyuk"] = sayi(gecerli) + "°" if gecerli is not None else ""
            k["simge"] = mdi(a.get("icon"), "thermostat")
        elif alan == "cover":
            ozellik = a.get("supported_features") or 0
            konum = a.get("current_position")
            k.update(tur="perde", acik=s in ("open", "opening"), renk=MAVI, konum=konum if konum is not None else (100 if s == "open" else 0),
                     konumlu=bool(ozellik & 4), durdur=bool(ozellik & 8))
            if sinif in ("garage", "door", "gate"):
                k["kategori"] = "guvenlik"
            k["durumYazi"] = {"opening": "Açılıyor…", "closing": "Kapanıyor…", "closed": "Kapalı"}.get(s) or \
                (("%" + str(konum) + " açık") if konum is not None and 0 < konum < 100 else "Açık")
            ac, kapali = {"garage": ("garage-open", "garage"), "gate": ("gate-open", "gate"), "door": ("door-open", "door-closed"),
                          "window": ("window-open-variant", "window-closed-variant"), "curtain": ("curtains", "curtains-closed"),
                          "shutter": ("window-shutter-open", "window-shutter"), "awning": ("awning-outline", "awning-outline"),
                          "blind": ("blinds-open", "blinds"), "shade": ("blinds-open", "blinds")}.get(sinif, ("window-shutter-open", "window-shutter"))
            k["simge"] = mdi(a.get("icon"), ac if k["acik"] else kapali)
        elif alan == "lock":
            k.update(tur="kilit", kategori="guvenlik", acik=s in ("unlocked", "open", "unlocking", "opening", "jammed"),
                     renk=TURUNCU if s != "jammed" else KIRMIZI, kodlu=bool(a.get("code_format")))
            k["durumYazi"] = {"locked": "Kilitli", "unlocked": "Kilit açık", "locking": "Kilitleniyor…", "unlocking": "Kilit açılıyor…",
                              "jammed": "Sıkıştı", "open": "Açık", "opening": "Açılıyor…"}.get(s, "")
            k["simge"] = mdi(a.get("icon"), "lock-alert" if s == "jammed" else "lock-open-variant" if k["acik"] else "lock")
        elif alan == "media_player":
            calan = s == "playing"
            k.update(tur="medya", kategori="medya", acik=s not in ("off", "standby", "unavailable", "unknown"), renk=MOR,
                     baslik=a.get("media_title") or "", sanatci=a.get("media_artist") or a.get("media_series_title") or "",
                     album=a.get("media_album_name") or "", ses=a.get("volume_level"), sessiz=bool(a.get("is_volume_muted")),
                     kaynak=a.get("source") or "", kaynaklar=a.get("source_list") or [], ozellik=a.get("supported_features") or 0,
                     calan=calan, kapak=self._resim(a.get("entity_picture")))
            ne = {"playing": "Çalıyor", "paused": "Duraklatıldı", "idle": "Boşta", "off": "Kapalı", "on": "Açık",
                  "standby": "Beklemede", "buffering": "Yükleniyor…"}.get(s, "")
            k["durumYazi"] = ne + (" · " + k["baslik"] if k["baslik"] and s in ("playing", "paused") else "")
            k["dokun"] = "oynat" if s in ("playing", "paused") else "ac"
            tv = sinif in ("tv",)
            k["simge"] = mdi(a.get("icon"), ("television" if k["acik"] else "television-off") if tv else ("speaker" if k["acik"] else "speaker-off"))
        elif alan == "sensor":
            birim = a.get("unit_of_measurement") or ""
            k.update(tur="sensor", acik=False, dokun="ayrinti", deger=e["s"], birim=birim)
            try:
                d = float(s)
                if sinif == "temperature":
                    k["buyuk"] = sayi(d) + "°"
                    k["kategori"] = "iklim"
                elif sinif in ("humidity", "battery", "moisture"):
                    k["buyuk"] = "%" + sayi(d, 0)
                    k["kategori"] = "iklim" if sinif == "humidity" else ""
                elif sinif == "power" and birim == "W" and abs(d) >= 1000:
                    k["buyuk"] = sayi(d / 1000, 2) + " kW"
                else:
                    k["buyuk"] = sayi(d, 1) + (" " + birim if birim else "")
                k["durumYazi"] = {"temperature": "Sıcaklık", "humidity": "Nem", "carbon_dioxide": "CO₂", "pm25": "PM2,5",
                                  "pm10": "PM10", "illuminance": "Işık", "power": "Güç", "aqi": "Hava kalitesi",
                                  "volatile_organic_compounds": "VOC", "pressure": "Basınç", "moisture": "Toprak nemi",
                                  "battery": "Pil"}.get(sinif, "")
            except (TypeError, ValueError):
                k["buyuk"] = "—"
            k["simge"] = mdi(a.get("icon"), {"temperature": "thermometer", "humidity": "water-percent", "carbon_dioxide": "molecule-co2",
                                             "pm25": "blur", "pm10": "blur", "illuminance": "brightness-5", "power": "flash",
                                             "aqi": "leaf", "pressure": "gauge", "moisture": "water", "battery": "battery"}.get(sinif, "gauge"))
        elif alan == "binary_sensor":
            on = s == "on"
            metin = {"motion": ("Hareket algılandı", "Hareket yok"), "occupancy": ("Biri var", "Boş"), "presence": ("Evde", "Dışarıda"),
                     "door": ("Açık", "Kapalı"), "garage_door": ("Açık", "Kapalı"), "window": ("Açık", "Kapalı"), "opening": ("Açık", "Kapalı"),
                     "smoke": ("Duman algılandı", "Normal"), "gas": ("Gaz algılandı", "Normal"), "carbon_monoxide": ("CO algılandı", "Normal"),
                     "moisture": ("Su algılandı", "Kuru"), "battery": ("Pil zayıf", "Normal"), "lock": ("Kilit açık", "Kilitli"),
                     "tamper": ("Kurcalandı", "Normal"), "safety": ("Güvensiz", "Güvenli"), "vibration": ("Titreşim", "Sakin"),
                     "sound": ("Ses algılandı", "Sessiz")}.get(sinif, ("Açık", "Kapalı"))
            simge = {"motion": ("motion-sensor", "motion-sensor-off"), "occupancy": ("motion-sensor", "motion-sensor-off"),
                     "presence": ("home", "home-outline"), "door": ("door-open", "door-closed"), "garage_door": ("garage-open", "garage"),
                     "window": ("window-open-variant", "window-closed-variant"), "opening": ("door-open", "door-closed"),
                     "smoke": ("smoke-detector-alert", "smoke-detector"), "gas": ("smoke-detector-alert", "smoke-detector"),
                     "carbon_monoxide": ("smoke-detector-alert", "smoke-detector"), "moisture": ("water-alert", "water-off"),
                     "battery": ("battery-alert", "battery"), "lock": ("lock-open-variant", "lock")}.get(
                sinif, ("checkbox-marked-circle", "checkbox-blank-circle-outline"))
            tehlike = sinif in ("smoke", "gas", "carbon_monoxide", "moisture", "safety", "tamper")
            k.update(tur="ikili", acik=on, dokun="ayrinti", renk=KIRMIZI if tehlike else TURUNCU,
                     durumYazi=metin[0] if on else metin[1], simge=mdi(a.get("icon"), simge[0] if on else simge[1]),
                     kategori="guvenlik" if sinif in GUVENLIK_IKILI else "")
        elif alan == "vacuum":
            k.update(tur="supurge", acik=s in ("cleaning", "returning"), renk=YESIL, dokun="ac", pil=a.get("battery_level"))
            k["durumYazi"] = {"cleaning": "Temizliyor", "docked": "Şarjda", "returning": "Üsse dönüyor", "paused": "Duraklatıldı",
                              "idle": "Boşta", "error": "Hata"}.get(s, s)
            k["simge"] = mdi(a.get("icon"), "robot-vacuum")
        elif alan == "lawn_mower":
            k.update(tur="supurge", acik=s == "mowing", renk=YESIL, dokun="ac",
                     durumYazi={"mowing": "Biçiyor", "docked": "Şarjda", "paused": "Duraklatıldı", "error": "Hata",
                                "returning": "Üsse dönüyor"}.get(s, s), simge=mdi(a.get("icon"), "robot-mower"))
        elif alan == "alarm_control_panel":
            k.update(tur="alarm", kategori="guvenlik", acik=s.startswith("armed") or s in ("triggered", "arming", "pending"),
                     renk=KIRMIZI if s == "triggered" else MAVI, dokun="ayrinti", kodlu=bool(a.get("code_format")),
                     kodKurulum=bool(a.get("code_arm_required", True)) and bool(a.get("code_format")), ozellik=a.get("supported_features") or 0)
            k["durumYazi"] = {"disarmed": "Devre dışı", "armed_home": "Evde kurulu", "armed_away": "Dışarıda kurulu",
                              "armed_night": "Gece kurulu", "armed_vacation": "Tatilde kurulu", "armed_custom_bypass": "Kurulu",
                              "arming": "Kuruluyor…", "disarming": "Devre dışı bırakılıyor…", "pending": "Bekliyor",
                              "triggered": "ALARM!"}.get(s, s)
            k["simge"] = mdi(a.get("icon"), "bell-ring" if s == "triggered" else "shield-off" if s == "disarmed" else "shield-home")
        elif alan == "camera":
            k.update(tur="kamera", kategori="guvenlik", dokun="ayrinti", resim=self._resim(a.get("entity_picture")),
                     durumYazi={"recording": "Kaydediyor", "streaming": "Canlı", "idle": "Hazır"}.get(s, ""), simge=mdi(a.get("icon"), "cctv"))
        elif alan in ("scene", "script"):
            calisiyor = alan == "script" and s == "on"
            k.update(tur="sahne" if alan == "scene" else "betik", acik=calisiyor, dokun="calistir", renk=SARI,
                     durumYazi="Çalışıyor…" if calisiyor else "", yanitYok=s == "unavailable")
            k["simge"] = mdi(a.get("icon"), "palette-outline" if alan == "scene" else "script-text-play-outline")
        elif alan == "automation":
            k.update(tur="otomasyon", acik=s == "on", renk=YESIL, son=a.get("last_triggered") or "",
                     durumYazi="Açık" if s == "on" else "Kapalı", simge=mdi(a.get("icon"), "robot-outline"))
        elif alan in ("button", "input_button"):
            k.update(tur="dugme", dokun="calistir", durumYazi="Bas", simge=mdi(a.get("icon"), "gesture-tap-button"), yanitYok=s == "unavailable")
        elif alan == "humidifier":
            k.update(tur="nem", kategori="iklim", acik=s == "on", renk=TURKUAZ, nemHedef=a.get("humidity"),
                     durumYazi=("%" + sayi(a.get("humidity"), 0)) if s == "on" and a.get("humidity") is not None else ("Açık" if s == "on" else "Kapalı"),
                     simge=mdi(a.get("icon"), "air-humidifier" if s == "on" else "air-humidifier-off"))
        elif alan == "water_heater":
            k.update(tur="iklim", kategori="iklim", dokun="ayrinti", acik=s not in ("off",), renk=TURUNCU,
                     sicaklik=a.get("current_temperature"), hedef=a.get("temperature"), enAz=a.get("min_temp", 30), enCok=a.get("max_temp", 70),
                     adim=a.get("target_temp_step") or 1, mod=s, modlar=a.get("operation_list") or [], eylem="", birim=u, sicakSu=True,
                     durumYazi="Kapalı" if s == "off" else (sayi(a.get("temperature")) + "°" if a.get("temperature") is not None else "Açık"),
                     buyuk=sayi(a.get("current_temperature")) + "°" if a.get("current_temperature") is not None else "",
                     simge=mdi(a.get("icon"), "water-boiler" if s != "off" else "water-boiler-off"))
        elif alan == "valve":
            k.update(tur="vana", acik=s in ("open", "opening"), renk=MAVI,
                     durumYazi={"open": "Açık", "closed": "Kapalı", "opening": "Açılıyor…", "closing": "Kapanıyor…"}.get(s, s),
                     simge=mdi(a.get("icon"), "valve-open" if s == "open" else "valve-closed"))
        elif alan == "siren":
            k.update(tur="anahtar", acik=s == "on", renk=KIRMIZI, durumYazi="Çalıyor" if s == "on" else "Kapalı",
                     simge=mdi(a.get("icon"), "bullhorn"))
        if yok and k["tur"] not in ("sensor",):
            k["durumYazi"] = "Yanıt Yok" if s == "unavailable" else (k["durumYazi"] or "Bilinmiyor")
            k["acik"] = False
        if k["yanitYok"] and k["tur"] == "sensor":
            k["buyuk"] = "—"
            k["durumYazi"] = "Yanıt Yok"
        k["sira"] = SIRA.get(k["tur"], 20)
        k["degistir"] = alan in ACILIR or k["tur"] in ("perde", "kilit", "medya", "supurge", "vana", "sahne", "betik", "dugme")
        if not k.get("simge"):
            k["simge"] = mdi(a.get("icon"), "help-circle-outline")
        k["degisim"] = e.get("lc") or 0
        k.update(self._kaynak(eid))
        return k

    def _kaynak(self, eid):
        """Varlığın geldiği tümleştirme ve aygıt: {marka (alan adı), markaAd, uretici}."""
        kayit = self._kayitlar.get(eid) or {}
        cihaz = self._cihazlar.get(kayit.get("device_id") or "") or {}
        giris_ = self._girisler.get(kayit.get("config_entry_id") or "") or {}
        alan = giris_.get("domain") or kayit.get("platform") or ""
        uretici = " · ".join(x for x in (cihaz.get("manufacturer"), cihaz.get("model")) if x)
        if not giris_ and not uretici:
            return {"marka": "", "markaAd": "", "uretici": ""}
        return {"marka": alan if marka.gecerli(alan) else "", "markaAd": giris_.get("title") or "", "uretici": uretici}

    def _resim(self, yol):
        if not yol:
            return ""
        if yol.startswith("/"):
            e = self._etkin()
            return (e["url"] if e else "") + yol
        return yol

    def _yayinla(self):
        if self._yapi_kirli:
            self._yapi_kirli = False
            self._kirli = set()
            self._yapi_kur()
            self.karolarDegisti.emit([])
        elif self._kirli:
            degisen, self._kirli = self._kirli, set()
            liste = []
            for eid in degisen:
                e = self._durumlar.d.get(eid)
                if e is None or self._gizli(eid, e):
                    if eid in self._karolar:
                        self._yapi_kirli = True        # görünürken gizlendi / silindi
                    continue
                if eid not in self._karolar:
                    self._yapi_kirli = True            # yeni ya da yeniden görünür oldu
                    continue
                self._karolar[eid] = self._karo_kur(eid, e)
                liste.append(eid)
            if self._yapi_kirli:
                self._yayin.start()
            if liste:
                self.karolarDegisti.emit(liste)
            self._oda_ozetlerini_kur()
            self._ozet_kur()
        if self._durumlar.d and self._durum != "bagli":
            self._durum_ayarla("bagli")

    def _yapi_kur(self):
        karolar = {}
        for eid, e in self._durumlar.d.items():
            if not self._gizli(eid, e):
                karolar[eid] = self._karo_kur(eid, e)
        self._karolar = karolar
        odalar = []
        sirali = sorted(karolar.values(), key=lambda k: (k["sira"], _sirala_anahtari(k["ad"])))
        oda_ogeleri = {}
        for k in sirali:
            if k["tur"] in ("sahne", "betik", "otomasyon", "dugme"):
                continue
            oda_ogeleri.setdefault(k["oda"], []).append(k["kimlik"])
        for x in self._alanlar:
            kim = x.get("area_id")
            ogeler = oda_ogeleri.get(kim, [])
            if not ogeler:
                continue
            odalar.append(self._oda_kur(kim, x.get("name") or kim, x.get("icon"), x.get("picture"), ogeler))
        if oda_ogeleri.get(""):
            odalar.append(self._oda_kur("", "Diğer", "mdi:home-outline", None, oda_ogeleri[""]))
        kat = {"isik": [], "iklim": [], "guvenlik": [], "medya": []}
        for k in sirali:
            if k["kategori"] in kat:
                kat[k["kategori"]].append(k["kimlik"])
        sahneler = [k["kimlik"] for k in sirali if k["tur"] == "sahne"]
        betikler = [k["kimlik"] for k in sirali if k["tur"] in ("betik", "dugme")]
        kimlik = (self._etkin() or {}).get("id", "")
        elle = (self._ayar.get("favoriler") or {}).get(kimlik)
        if elle is not None:
            favoriler = [i for i in elle if i in karolar and karolar[i]["tur"] not in ("sahne", "betik")]
            fav_sahne = [i for i in elle if i in karolar and karolar[i]["tur"] in ("sahne", "betik")]
        else:
            # Varsayılan: ilk sahneler ve her odadan öne çıkan birkaç aygıt
            fav_sahne = (sahneler + betikler)[:4]
            favoriler = []
            for o in odalar:
                for i in o["ogeler"]:
                    if karolar[i]["tur"] in ("isik", "iklim", "kilit", "perde", "medya") and len(favoriler) < 8:
                        favoriler.append(i)
                        break
            favoriler += [i for i in kat["guvenlik"] if karolar[i]["tur"] == "kilit" and i not in favoriler][:2]
        yeni = {
            "odalar": odalar, "favoriler": favoriler, "favoriSahneler": fav_sahne, "sahneler": sahneler, "betikler": betikler,
            "otomasyonlar": [k["kimlik"] for k in sorted(karolar.values(), key=lambda k: _sirala_anahtari(k["ad"])) if k["tur"] == "otomasyon"],
            "kameralar": [k["kimlik"] for k in sirali if k["tur"] == "kamera"], "kategoriler": kat, "favoriElle": elle is not None,
            "bos": not karolar, "birim": self._birim()}
        if yeni != self._yapi:
            self._yapi = yeni
            self.yapiDegisti.emit()
        self._oda_ozetlerini_kur()
        self._ozet_kur()

    def _oda_kur(self, kimlik, ad, simge, resim, ogeler):
        if not simge:
            kucuk = ad.lower()
            simge = next(("mdi:" + s for anahtar, s in ODA_SIMGESI if anahtar in kucuk), "mdi:home-outline")
        return {"kimlik": kimlik, "ad": ad, "simge": mdi(simge), "resim": self._resim(resim) if resim else "", "ogeler": ogeler}

    def _oda_ozetlerini_kur(self):
        yeni = {o["kimlik"] or "_": self._oda_ozeti(o["ogeler"]) for o in self._yapi["odalar"]}
        if yeni != self._oda_ozetleri:
            self._oda_ozetleri = yeni
            self.odaOzetleriDegisti.emit()

    def _oda_ozeti(self, ogeler):
        k = self._karolar
        ogeler = [i for i in ogeler if i in k]
        sic = next((k[i].get("deger") for i in ogeler if k[i]["tur"] == "sensor" and k[i]["sinif"] == "temperature" and not k[i]["yanitYok"]), None)
        if sic is None:
            sic = next((k[i].get("sicaklik") for i in ogeler if k[i]["tur"] == "iklim" and k[i].get("sicaklik") is not None), None)
        nem = next((k[i].get("deger") for i in ogeler if k[i]["tur"] == "sensor" and k[i]["sinif"] == "humidity" and not k[i]["yanitYok"]), None)
        return {"sicaklik": (sayi(sic) + "°") if sic is not None else "", "nem": ("%" + sayi(nem, 0)) if nem is not None else "",
                "isik": sum(1 for i in ogeler if k[i]["tur"] == "isik" and k[i]["acik"])}

    def _ozet_kur(self):
        k = self._karolar
        y = self._yapi
        isiklar = [k[i] for i in y["kategoriler"]["isik"] if i in k]
        acik_isik = [x for x in isiklar if x["acik"]]
        sicakliklar = []
        for o in y["odalar"]:
            oz = self._oda_ozetleri.get(o["kimlik"] or "_") or {}
            if oz.get("sicaklik"):
                try:
                    sicakliklar.append((o["ad"], float(oz["sicaklik"].rstrip("°").replace(",", "."))))
                except ValueError:
                    pass
        cipler = []
        iklimler = [k[i] for i in y["kategoriler"]["iklim"] if i in k and k[i]["tur"] == "iklim"]
        if sicakliklar or iklimler:
            degerler = [s for _, s in sicakliklar] or [x["sicaklik"] for x in iklimler if x.get("sicaklik") is not None]
            if degerler:
                az, cok = min(degerler), max(degerler)
                deger = sayi(az, 0) + "°" if round(az) == round(cok) else sayi(az, 0) + "–" + sayi(cok, 0) + "°"
            else:
                deger = ""
            isitiyor = any(x.get("eylem") == "heating" for x in iklimler)
            cipler.append({"kimlik": "iklim", "ad": "İklim", "deger": deger, "simge": IK["termostat"],
                           "renk": TURUNCU if isitiyor else TURKUAZ, "uyari": False})
        if isiklar:
            cipler.append({"kimlik": "isik", "ad": "Işıklar", "deger": ("%d Açık" % len(acik_isik)) if acik_isik else "Kapalı",
                           "simge": IK["ampul"], "renk": SARI, "uyari": False, "etkin": bool(acik_isik)})
        guv = [k[i] for i in y["kategoriler"]["guvenlik"] if i in k]
        if guv:
            acik_kilit = [x for x in guv if x["tur"] == "kilit" and x["acik"]]
            acik_kapi = [x for x in guv if x["tur"] in ("ikili", "perde") and x["acik"] and x["sinif"] in ("door", "window", "garage_door", "opening", "garage", "gate")]
            tehlike = [x for x in guv if x["tur"] == "ikili" and x["acik"] and x["renk"] == KIRMIZI]
            alarm = next((x for x in guv if x["tur"] == "alarm"), None)
            if tehlike:
                deger = tehlike[0]["durumYazi"]
            elif acik_kilit:
                deger = "%d Kilit Açık" % len(acik_kilit) if len(acik_kilit) > 1 else "Kilit Açık"
            elif acik_kapi:
                deger = "%d Açık" % len(acik_kapi)
            elif alarm and alarm["acik"]:
                deger = alarm["durumYazi"]
            else:
                deger = "Güvende"
            cipler.append({"kimlik": "guvenlik", "ad": "Güvenlik", "deger": deger, "simge": IK["kalkan"],
                           "renk": KIRMIZI if tehlike else TURUNCU if (acik_kilit or acik_kapi) else MAVI,
                           "uyari": bool(tehlike or acik_kilit or acik_kapi)})
        medya = [k[i] for i in y["kategoriler"]["medya"] if i in k]
        calan = [x for x in medya if x.get("calan")]
        if medya:
            cipler.append({"kimlik": "medya", "ad": "Medya", "deger": (calan[0]["tamAd"] if len(calan) == 1 else "%d Çalıyor" % len(calan)) if calan else "Kapalı",
                           "simge": IK["hoparlor"], "renk": MOR, "uyari": False, "etkin": bool(calan)})
        parcalar = []
        if isiklar:
            parcalar.append(("%d ışık açık" % len(acik_isik)) if acik_isik else "Tüm ışıklar kapalı")
        uyarilar = [c for c in cipler if c["uyari"]]
        for c in uyarilar:
            parcalar.append(c["deger"].lower() if c["kimlik"] == "guvenlik" and c["deger"][:1].isdigit() else c["deger"])
        if sicakliklar:
            ad, s = sicakliklar[0]
            parcalar.append("%s %s°" % (ad, sayi(s)))
        self._ozet = {"metin": " · ".join(parcalar), "cipler": cipler}
        self.ozetDegisti.emit()

    # ── Favoriler ──────────────────────────────────────────────
    @Slot(str, result=bool)
    def favoriMi(self, kimlik):
        return kimlik in self._yapi["favoriler"] or kimlik in self._yapi["favoriSahneler"]

    @Slot(str, bool)
    def favori(self, kimlik, ekle):
        ev = (self._etkin() or {}).get("id")
        if not ev:
            return
        liste = list(self._yapi["favoriSahneler"]) + list(self._yapi["favoriler"])
        if ekle and kimlik not in liste:
            liste.append(kimlik)
        if not ekle:
            liste = [i for i in liste if i != kimlik]
        self._ayar.setdefault("favoriler", {})[ev] = liste
        self._kaydet()
        self._yapi_kur()

    # ── Denetim ────────────────────────────────────────────────
    def _iyimser(self, eid, s=None, a=None):
        """Arayüz hemen tepki versin: HA'nın onayını beklemeden yerel durumu değiştir; hata olursa geri al."""
        e = self._durumlar.d.get(eid)
        if not e:
            return
        if eid not in self._yedekler:
            self._yedekler[eid] = {"s": e["s"], "a": dict(e["a"]), "lc": e["lc"], "lu": e["lu"]}
        if s is not None:
            e["s"] = s
        if a:
            e["a"].update(a)
        self._kirli.add(eid)
        if not self._yayin.isActive():
            self._yayin.start()

    def _cagir(self, eid, alan, servis_adi, veri=None, iyimser=None):
        if iyimser:
            self._iyimser(eid, *iyimser)

        def geri(basari, s):
            if basari:
                return
            yedek = self._yedekler.pop(eid, None)
            if yedek:
                self._durumlar.d[eid] = yedek
                self._kirli.add(eid)
                self._yayin.start()
            ad = (self._karolar.get(eid) or {}).get("tamAd") or eid
            self.islemHatasi.emit(ad + " denetlenemedi", (s or {}).get("message") or "Home Assistant isteği yerine getiremedi.")
        self._istemci.servis(alan, servis_adi, veri, eid, geri)

    @Slot(str)
    def dokun(self, eid):
        """Karoya dokunma: aç/kapa, oynat/duraklat, sahneyi çalıştır…"""
        k = self._karolar.get(eid)
        if not k or k["yanitYok"]:
            return
        alan, s = k["alan"], k["durum"]
        if alan in ("light", "switch", "input_boolean", "fan", "humidifier", "siren", "automation"):
            yeni = "off" if s == "on" else "on"
            self._cagir(eid, alan, "turn_" + yeni, iyimser=(yeni,))
        elif alan == "cover":
            if s in ("opening", "closing") and k.get("durdur"):
                self._cagir(eid, alan, "stop_cover")
            elif k["acik"]:
                self._cagir(eid, alan, "close_cover", iyimser=("closing",))
            else:
                self._cagir(eid, alan, "open_cover", iyimser=("opening",))
        elif alan == "valve":
            self._cagir(eid, alan, "close_valve" if k["acik"] else "open_valve", iyimser=("closing" if k["acik"] else "opening",))
        elif alan == "lock":
            self.kilit(eid, not k["acik"], "")
        elif alan == "media_player":
            if s in ("playing", "paused"):
                self._cagir(eid, alan, "media_play_pause", iyimser=("paused" if s == "playing" else "playing",))
            elif k["acik"]:
                self._cagir(eid, alan, "turn_off", iyimser=("off",))
            else:
                self._cagir(eid, alan, "turn_on", iyimser=("on",))
        elif alan == "vacuum":
            self._cagir(eid, alan, "return_to_base" if s == "cleaning" else "start", iyimser=("returning" if s == "cleaning" else "cleaning",))
        elif alan == "lawn_mower":
            self._cagir(eid, alan, "dock" if s == "mowing" else "start_mowing")
        elif alan in ("scene", "script"):
            self._cagir(eid, alan, "turn_on")
        elif alan == "button":
            self._cagir(eid, alan, "press")
        elif alan == "input_button":
            self._cagir(eid, alan, "press")

    @Slot(str, bool)
    def acKapat(self, eid, ac):
        k = self._karolar.get(eid)
        if not k:
            return
        alan = k["alan"]
        if alan in ("light", "switch", "input_boolean", "fan", "humidifier", "siren", "automation", "media_player", "climate", "water_heater"):
            self._cagir(eid, alan, "turn_on" if ac else "turn_off", iyimser=(("on" if alan != "climate" else None) if ac else "off",))

    @Slot(str, float)
    def parlaklik(self, eid, deger):
        """0..1; 0 ışığı kapatır."""
        yuzde = int(round(max(0.0, min(1.0, deger)) * 100))
        if yuzde <= 0:
            self._kisici.calistir(eid, lambda: self._cagir(eid, "light", "turn_off", iyimser=("off",)))
        else:
            self._iyimser(eid, "on", {"brightness": round(yuzde * 2.55)})
            self._kisici.calistir(eid, lambda: self._cagir(eid, "light", "turn_on", {"brightness_pct": yuzde}))

    @Slot(str, int)
    def renkSicakligi(self, eid, kelvin):
        self._iyimser(eid, "on", {"color_temp_kelvin": kelvin, "color_mode": "color_temp"})
        self._kisici.calistir(eid + "k", lambda: self._cagir(eid, "light", "turn_on", {"color_temp_kelvin": int(kelvin)}))

    @Slot(str, float, float)
    def renk(self, eid, ton, doygunluk):
        """ton 0..360, doygunluk 0..1"""
        from PySide6.QtGui import QColor
        c = QColor.fromHsvF((ton % 360) / 360.0, max(0.0, min(1.0, doygunluk)), 1.0)
        self._iyimser(eid, "on", {"hs_color": [ton, doygunluk * 100], "color_mode": "hs", "rgb_color": [c.red(), c.green(), c.blue()]})
        self._kisici.calistir(eid + "r", lambda: self._cagir(eid, "light", "turn_on", {"hs_color": [round(ton, 1), round(doygunluk * 100, 1)]}))

    @Slot(str, float)
    def hedefSicaklik(self, eid, derece):
        alan = eid.split(".", 1)[0]
        self._iyimser(eid, None, {"temperature": derece})
        self._kisici.calistir(eid + "t", lambda: self._cagir(eid, alan, "set_temperature", {"temperature": derece}))

    @Slot(str, float, float)
    def hedefAraligi(self, eid, alt, ust):
        self._iyimser(eid, None, {"target_temp_low": alt, "target_temp_high": ust})
        self._kisici.calistir(eid + "t", lambda: self._cagir(eid, "climate", "set_temperature", {"target_temp_low": alt, "target_temp_high": ust}))

    @Slot(str, str)
    def iklimModu(self, eid, mod):
        alan = eid.split(".", 1)[0]
        if alan == "water_heater":
            self._cagir(eid, alan, "set_operation_mode", {"operation_mode": mod}, iyimser=(mod,))
        else:
            self._cagir(eid, alan, "set_hvac_mode", {"hvac_mode": mod}, iyimser=(mod,))

    @Slot(str, int)
    def perdeKonumu(self, eid, konum):
        konum = max(0, min(100, konum))
        self._iyimser(eid, "open" if konum > 0 else "closed", {"current_position": konum})
        self._kisici.calistir(eid, lambda: self._cagir(eid, "cover", "set_cover_position", {"position": konum}))

    @Slot(str, str)
    def perde(self, eid, komut):
        """ac | kapat | dur"""
        servis_adi = {"ac": "open_cover", "kapat": "close_cover", "dur": "stop_cover"}.get(komut)
        if servis_adi:
            self._cagir(eid, "cover", servis_adi, iyimser=({"ac": "opening", "kapat": "closing"}.get(komut),))

    @Slot(str, bool, str)
    def kilit(self, eid, kilitle, kod):
        veri = {"code": kod} if kod else {}
        self._cagir(eid, "lock", "lock" if kilitle else "unlock", veri, iyimser=("locking" if kilitle else "unlocking",))

    @Slot(str, str, str)
    def alarm(self, eid, kip, kod):
        """kip: disarm | arm_home | arm_away | arm_night"""
        veri = {"code": kod} if kod else {}
        self._cagir(eid, "alarm_control_panel", "alarm_" + kip, veri)

    @Slot(str, str)
    def medya(self, eid, komut):
        servis_adi = {"oynat": "media_play_pause", "sonraki": "media_next_track", "onceki": "media_previous_track",
                      "sessiz": "volume_mute", "ac": "turn_on", "kapat": "turn_off"}.get(komut)
        if not servis_adi:
            return
        k = self._karolar.get(eid) or {}
        veri = {"is_volume_muted": not k.get("sessiz")} if komut == "sessiz" else None
        iyimser = None
        if komut == "oynat":
            iyimser = ("paused" if k.get("durum") == "playing" else "playing",)
        elif komut == "sessiz":
            iyimser = (None, {"is_volume_muted": not k.get("sessiz")})
        self._cagir(eid, "media_player", servis_adi, veri, iyimser=iyimser)

    @Slot(str, float)
    def sesDuzeyi(self, eid, deger):
        deger = round(max(0.0, min(1.0, deger)), 2)
        self._iyimser(eid, None, {"volume_level": deger})
        self._kisici.calistir(eid + "v", lambda: self._cagir(eid, "media_player", "volume_set", {"volume_level": deger}))

    @Slot(str, str)
    def kaynak(self, eid, ad):
        self._cagir(eid, "media_player", "select_source", {"source": ad})

    @Slot(str, int)
    def fanHizi(self, eid, yuzde):
        yuzde = max(0, min(100, yuzde))
        self._iyimser(eid, "on" if yuzde else "off", {"percentage": yuzde})
        self._kisici.calistir(eid, lambda: self._cagir(eid, "fan", "set_percentage", {"percentage": yuzde}))

    @Slot(str, bool)
    def salinim(self, eid, acik):
        self._cagir(eid, "fan", "oscillate", {"oscillating": acik}, iyimser=(None, {"oscillating": acik}))

    @Slot(str, int)
    def nemHedefi(self, eid, yuzde):
        self._iyimser(eid, None, {"humidity": yuzde})
        self._kisici.calistir(eid, lambda: self._cagir(eid, "humidifier", "set_humidity", {"humidity": yuzde}))

    @Slot(str, str)
    def supurge(self, eid, komut):
        servis_adi = {"basla": "start", "duraklat": "pause", "us": "return_to_base", "bul": "locate"}.get(komut)
        if servis_adi:
            self._cagir(eid, "vacuum", servis_adi)

    @Slot(str, bool)
    def otomasyon(self, eid, acik):
        self._cagir(eid, "automation", "turn_on" if acik else "turn_off", iyimser=("on" if acik else "off",))

    @Slot(str)
    def otomasyonCalistir(self, eid):
        self._cagir(eid, "automation", "trigger")

    @Slot(str, str, "QVariantMap")
    def servisCagir(self, alan, servis_adi, veri):
        self._istemci.servis(alan, servis_adi, dict(veri or {}))

    # ── Geçmiş (algılayıcı çizgesi) ────────────────────────────
    @Slot(str, int)
    def gecmis(self, eid, saat):
        bitis = datetime.now(timezone.utc)
        bas = bitis - timedelta(hours=max(1, saat))
        m = {"type": "history/history_during_period", "start_time": bas.isoformat(), "end_time": bitis.isoformat(),
             "entity_ids": [eid], "minimal_response": True, "no_attributes": True, "significant_changes_only": False}

        def geri(basari, s):
            noktalar = []
            if basari and isinstance(s, dict):
                for x in s.get(eid) or []:
                    try:
                        t = x.get("lu") or x.get("lc")
                        noktalar.append([float(t) * 1000, float(x.get("s"))])
                    except (TypeError, ValueError):
                        pass
            if len(noktalar) > 160:                       # çizim için seyrelt
                adim = len(noktalar) / 160
                noktalar = [noktalar[int(i * adim)] for i in range(160)] + [noktalar[-1]]
            e = self._durumlar.d.get(eid)
            if e:
                try:
                    noktalar.append([bitis.timestamp() * 1000, float(e["s"])])
                except (TypeError, ValueError):
                    pass
            self.gecmisHazir.emit(eid, noktalar)
        self._istemci.istek(m, geri)
