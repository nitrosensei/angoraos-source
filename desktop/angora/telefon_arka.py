"""Telefonlar ve fotoğraf makineleri: Dosyalar kenar çubuğu (Aygıtlar), Fotoğrafları İçe Aktar, telefondan internet.
QML'de 'Dosya.telefon' (her uygulamada; ilk erişimde oluşur). Aygıtları oturum servisi angora-telefon tanır
(bin/angora-telefon: iPhone eşleştirme, gvfs birimleri, ağ arabirimleri, bildirimler) ve
$XDG_RUNTIME_DIR/angora/aygitlar.json'a yazar; burası o dosyayı izler, bağlama/çıkarma ve içe aktarmayı yapar.
Bluetooth ile internet paylaşımı (BlueZ PAN) da buradadır: Ayarlar → Bluetooth kullanır."""
import hashlib
import json
import os
import shutil
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QFileSystemWatcher, QTimer

from .araclar import calistir
from .servis import arka, baslat_arka

CALISMA = os.environ.get("XDG_RUNTIME_DIR") or os.path.join("/run/user", str(getattr(os, "getuid", lambda: 0)()))
DURUM = os.path.join(CALISMA, "angora", "aygitlar.json")     # bin/angora-telefon ile aynı kalmalı
VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "ice-aktarim")
_YEREL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "simgeler", "aygit"))
SIMGE = (_YEREL if os.path.isdir(_YEREL) else "/usr/share/angora/aygit").replace("\\", "/") + "/"
_SERVIS_YEREL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "angora-telefon"))
SERVIS = "/usr/lib/angora/angora-telefon"

RESIM_UZ = {".jpg", ".jpeg", ".heic", ".heif", ".png", ".gif", ".webp", ".avif", ".dng", ".tif", ".tiff", ".bmp",
            ".cr2", ".cr3", ".nef", ".arw", ".raf", ".orf", ".rw2", ".raw"}
VIDEO_UZ = {".mov", ".mp4", ".m4v", ".3gp", ".avi", ".mkv", ".mts"}
_onizlenir = None


def onizlenir():
    """Qt'nin bu sistemde açabildiği resim uzantıları (kimageformats/heif eklentisi varsa HEIC, AVIF de)."""
    global _onizlenir
    if _onizlenir is None:
        from PySide6.QtGui import QImageReader
        _onizlenir = {"." + bytes(b).decode().lower() for b in QImageReader.supportedImageFormats()}
        if ".jpeg" in _onizlenir or ".jpg" in _onizlenir:
            _onizlenir |= {".jpg", ".jpeg"}
        if ".heif" in _onizlenir or ".heic" in _onizlenir:
            _onizlenir |= {".heic", ".heif"}
    return _onizlenir
AYLAR = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]


def simge_yolu(a):
    """bin/angora-telefon'daki seçimle aynı: iPhone, markalı Android, genel Android, fotoğraf makinesi."""
    tur = (a or {}).get("tur")
    if tur == "iphone":
        return SIMGE + "iphone.svg"
    if tur == "android":
        m = a.get("marka")
        return SIMGE + (f"telefon-{m}.svg" if m and os.path.exists(SIMGE + f"telefon-{m}.svg") else "android.svg")
    if tur == "disk":
        return SIMGE + "disk.svg"
    return SIMGE + "kamera.svg"


def resimler_dizini():
    k, c = calistir(["xdg-user-dir", "PICTURES"], zaman=3)
    d = c.strip() if k == 0 else ""
    return d if d and d != os.path.expanduser("~") else os.path.expanduser("~/Resimler")


def guvenli_ad(ad):
    ad = "".join("-" if ch in '/\\:*?"<>|' else ch for ch in (ad or "").strip()).strip(". ")
    return ad or "Telefon"


def _anahtar(ad, boyut):
    return f"{ad.lower()}|{boyut}"


class TelefonArka(QObject):
    aygitlarDegisti = Signal()
    islemBitti = Signal(str, bool, str)                   # tür (bagla/cikar/bt), başarı, ileti
    baglandi = Signal(str, str)                           # aygıt kimliği, açılacak yol
    taramaBitti = Signal(str, "QVariantList", "QVariantMap")   # kimlik, öğeler, özet
    ilerleme = Signal(str, int, int, str)                 # kimlik, biten, toplam, şu anki dosya
    aktarmaBitti = Signal(str, int, int, str, str)        # kimlik, aktarılan, hatalı, hedef klasör, ileti
    btPaylasimHazir = Signal("QVariantMap")               # adres → {nap, aktif, baglanti}

    def __init__(self, ebeveyn=None):
        super().__init__(ebeveyn)
        self._veri = {"aygitlar": [], "internet": []}
        self._iptal = {}
        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(lambda _d: self._oku())
        self._izci.fileChanged.connect(lambda _d: self._oku())
        os.makedirs(os.path.dirname(DURUM), exist_ok=True)
        self._izci.addPath(os.path.dirname(DURUM))
        # Servis kendi başına yeniden yazmadıkça dosya değişmez; düşmüş servisi fark edip yeniden açmak için seyrek yoklama
        self._yokla = QTimer(self)
        self._yokla.setInterval(15000)
        self._yokla.timeout.connect(self._servis_denetle)
        self._yokla.start()
        self._oku()
        self._servis_denetle()

    # ── Durum ───────────────────────────────────────────────────
    def _oku(self):
        try:
            with open(DURUM, encoding="utf-8") as f:
                v = json.load(f)
        except (OSError, ValueError):
            v = {"aygitlar": [], "internet": []}
        if os.path.exists(DURUM) and DURUM not in self._izci.files():
            self._izci.addPath(DURUM)
        for a in v.get("aygitlar", []):
            a["simge"] = simge_yolu(a)
        if v != self._veri:
            self._veri = v
            self.aygitlarDegisti.emit()

    def _servis_denetle(self):
        pid = self._veri.get("pid", 0)
        if pid and os.path.exists(f"/proc/{pid}"):
            return
        if os.name != "posix":
            return
        yol = SERVIS if os.path.exists(SERVIS) else _SERVIS_YEREL
        if os.path.exists(yol):
            baslat_arka(["python3", yol])

    aygitlar = Property("QVariantList", lambda s: s._veri.get("aygitlar", []), notify=aygitlarDegisti)
    internet = Property("QVariantList", lambda s: s._veri.get("internet", []), notify=aygitlarDegisti)
    simgeDizini = Property(str, lambda s: SIMGE, constant=True)

    def _aygit(self, kimlik):
        return next((a for a in self._veri.get("aygitlar", []) if a.get("kimlik") == kimlik), None)

    @Slot(str, result="QVariantMap")
    def aygit(self, kimlik):
        return self._aygit(kimlik) or {}

    @Slot("QVariantMap", result=str)
    def simge(self, a):
        return simge_yolu(a)

    # ── Bağlama / çıkarma (gvfs) ────────────────────────────────
    @Slot(str, str)
    def bagla(self, kimlik, uri):
        """Konumu bağlar; bağlanınca baglandi(kimlik, yol) — Dosyalar o klasöre gider."""
        def is_():
            k, c = calistir(["gio", "mount", uri], zaman=60)
            if k != 0 and "already mounted" not in c.lower() and "zaten" not in c.lower():
                return False, c.strip()
            # FUSE yolu: gvfsd-fuse /run/user/UID/gvfs altında açar; servis dosyayı güncelleyene kadar beklemeden bul
            k, c = calistir(["gio", "info", "-a", "standard::name", uri], zaman=15)
            for s in c.splitlines():
                if s.startswith("local path:"):
                    return True, s.split(":", 1)[1].strip()
            return True, ""
        def bitti(r):
            ok, deger = r or (False, "")
            if not ok:
                self.islemBitti.emit("bagla", False, self._anlasilir(deger))
            elif deger:
                # Servis durumu birazdan yazar; o ana kadar bağlı göster ki içe aktarma ve kenar çubuğu beklemesin
                for a in self._veri.get("aygitlar", []):
                    for k in a.get("konumlar", []):
                        if k.get("uri") == uri:
                            k["bagli"], k["yol"] = True, deger
                self.aygitlarDegisti.emit()
                self.baglandi.emit(kimlik, deger)
            else:
                self.islemBitti.emit("bagla", False, "Telefon bağlandı ama dosyalarına ulaşılamadı. Bilgisayarı yeniden "
                                                    "başlatmayı ya da kabloyu çıkarıp takmayı deneyin.")
        arka(is_, bitti)

    @staticmethod
    def _anlasilir(ileti):
        k = (ileti or "").lower()
        if "trust" in k or "pair" in k or "lockdown" in k:
            return "Telefonun kilidini açın ve “Bu Bilgisayara Güven” sorusunda “Güven”e dokunun."
        if "locked" in k or "passcode" in k:
            return "Telefonun kilidini açıp yeniden deneyin."
        if "busy" in k or "claim" in k:
            return "Telefona başka bir uygulama bağlı. O uygulamayı kapatıp yeniden deneyin."
        if "not found" in k or "no such" in k:
            return "Telefon bulunamadı. Kablonun takılı olduğundan emin olun."
        return "Telefona bağlanılamadı. Telefonun kilidini açıp kabloyu yeniden takmayı deneyin."

    @Slot(str)
    def cikar(self, kimlik):
        a = self._aygit(kimlik)
        uriler = [k["uri"] for k in (a or {}).get("konumlar", []) if k.get("bagli")]

        def is_():
            hata = ""
            for u in uriler:
                k, c = calistir(["gio", "mount", "-u", u], zaman=30)
                if k != 0:
                    hata = c.strip()
            return hata
        arka(is_, lambda h: self.islemBitti.emit("cikar", not h, "Bir dosya hâlâ açık olabilir. Açık dosyaları kapatıp "
                                                                   "yeniden deneyin." if h else ""))

    # ── Fotoğrafları İçe Aktar ─────────────────────────────────
    def _kayit_yolu(self, a):
        return os.path.join(VERI, hashlib.sha1(a["kimlik"].encode()).hexdigest()[:16] + ".json")

    def _kayit_oku(self, a):
        try:
            with open(self._kayit_yolu(a), encoding="utf-8") as f:
                return set(json.load(f).get("aktarilan", []))
        except (OSError, ValueError):
            return set()

    def _kayit_yaz(self, a, anahtarlar):
        os.makedirs(VERI, exist_ok=True)
        y = self._kayit_yolu(a)
        with open(y + ".yeni", "w", encoding="utf-8") as f:
            json.dump({"aygit": a["kimlik"], "ad": a.get("ad", ""), "aktarilan": sorted(anahtarlar)}, f, ensure_ascii=False)
        os.replace(y + ".yeni", y)

    @staticmethod
    def _kokler(a):
        """Bağlı konumlarda fotoğraf klasörleri: iPhone/kamera DCIM, Android'de her depolamanın DCIM'i (+ Pictures)."""
        kokler = []
        for k in a.get("konumlar", []):
            yol = k.get("yol")
            if not yol or k.get("tur") == "belge" or not os.path.isdir(yol):
                continue
            adaylar = [os.path.join(yol, "DCIM")]
            if k["uri"].startswith(("mtp://", "gphoto2://")):
                try:
                    for d in os.listdir(yol):            # kökte depolamalar (Dahili depolama, SD kart, store_00010001)
                        adaylar += [os.path.join(yol, d, "DCIM"), os.path.join(yol, d, "Pictures")]
                except OSError:
                    pass
            kokler += [d for d in adaylar if os.path.isdir(d)]
        return kokler

    @Slot(str)
    def tara(self, kimlik):
        """Telefondaki fotoğraf ve videoları listeler; daha önce aktarılanları işaretler (ad + boyut)."""
        a = self._aygit(kimlik)
        if not a:
            self.taramaBitti.emit(kimlik, [], {"hata": "Telefon bulunamadı. Kablonun takılı olduğundan emin olun."})
            return
        a = dict(a)
        kayit = self._kayit_oku(a)
        hedef_kok = os.path.join(resimler_dizini(), guvenli_ad(a.get("ad")))

        gorulebilir = onizlenir()

        def is_():
            ogeler = []
            for kok in self._kokler(a):
                for dizin, alt, dosyalar in os.walk(kok):
                    alt[:] = [d for d in alt if not d.startswith(".") and d != ".thumbnails"]
                    for ad in dosyalar:
                        uz = os.path.splitext(ad)[1].lower()
                        if ad.startswith(".") or (uz not in RESIM_UZ and uz not in VIDEO_UZ):
                            continue
                        yol = os.path.join(dizin, ad)
                        try:
                            st = os.stat(yol)
                        except OSError:
                            continue
                        t = time.localtime(st.st_mtime)
                        alt_klasor = f"{t.tm_year:04d}-{t.tm_mon:02d}"
                        hedef = os.path.join(hedef_kok, alt_klasor, ad)
                        try:
                            onceden = _anahtar(ad, st.st_size) in kayit or os.path.getsize(hedef) == st.st_size
                        except OSError:
                            onceden = False
                        ogeler.append({"yol": yol.replace("\\", "/"), "ad": ad, "boyut": st.st_size, "tarih": st.st_mtime,
                                       "ay": f"{AYLAR[t.tm_mon - 1]} {t.tm_year}", "video": uz in VIDEO_UZ,
                                       "onizleme": uz in gorulebilir, "aktarildi": onceden})
            ogeler.sort(key=lambda o: -o["tarih"])
            yeni = [o for o in ogeler if not o["aktarildi"]]
            return ogeler, {"toplam": len(ogeler), "yeni": len(yeni), "yeniBoyut": sum(o["boyut"] for o in yeni),
                            "hedef": hedef_kok.replace("\\", "/"), "ad": a.get("ad", ""), "hata": "" if self._kokler(a) else
                            "Telefonun fotoğraflarına ulaşılamadı. Telefonun kilidini açın ve yeniden deneyin."}
        arka(is_, lambda r: self.taramaBitti.emit(kimlik, *(r or ([], {"hata": "Fotoğraflar okunamadı."}))))

    @Slot(str, "QVariantList", bool)
    def iceAktar(self, kimlik, yollar, sil):
        """Seçilenleri ~/Resimler/<telefon adı>/YYYY-AA/ altına kopyalar; istenirse doğruladıktan sonra telefondan siler."""
        a = self._aygit(kimlik)
        if not a:
            self.aktarmaBitti.emit(kimlik, 0, 0, "", "Telefon bulunamadı. Kablonun takılı olduğundan emin olun.")
            return
        a = dict(a)
        yollar = [str(y) for y in yollar]
        hedef_kok = os.path.join(resimler_dizini(), guvenli_ad(a.get("ad")))
        iptal = threading.Event()
        self._iptal[kimlik] = iptal
        kayit = self._kayit_oku(a)

        def is_():
            biten = hatali = 0
            ileti = ""
            for i, y in enumerate(yollar):
                if iptal.is_set():
                    ileti = "İçe aktarma durduruldu."
                    break
                ad = os.path.basename(y)
                self.ilerleme.emit(kimlik, i, len(yollar), ad)
                try:
                    st = os.stat(y)
                    t = time.localtime(st.st_mtime)
                    dizin = os.path.join(hedef_kok, f"{t.tm_year:04d}-{t.tm_mon:02d}")
                    os.makedirs(dizin, exist_ok=True)
                    hedef = os.path.join(dizin, ad)
                    if os.path.exists(hedef) and os.path.getsize(hedef) != st.st_size:
                        kok, uz = os.path.splitext(ad)
                        n = 2
                        while os.path.exists(hedef):
                            hedef = os.path.join(dizin, f"{kok} {n}{uz}")
                            n += 1
                    if not os.path.exists(hedef):
                        gecici = hedef + ".aktariliyor"
                        shutil.copyfile(y, gecici)
                        try:
                            os.utime(gecici, (st.st_atime, st.st_mtime))
                        except OSError:
                            pass
                        if os.path.getsize(gecici) != st.st_size:
                            os.remove(gecici)
                            raise OSError("boyut tutmadı")
                        os.replace(gecici, hedef)
                    kayit.add(_anahtar(ad, st.st_size))
                    biten += 1
                    if sil:
                        try:
                            os.remove(y)
                        except OSError:
                            hatali += 1
                            ileti = "Bazı dosyalar telefondan silinemedi (telefon izin vermedi); hepsi bilgisayara kopyalandı."
                except OSError as h:
                    hatali += 1
                    if os.path.exists(os.path.join(hedef_kok)) and shutil.disk_usage(hedef_kok).free < 50_000_000:
                        ileti = "Bilgisayarda yeterli boş alan yok."
                        break
                    if not ileti:
                        ileti = "Bazı dosyalar aktarılamadı. Telefonun kilidini açık tutup yeniden deneyin."
                    print("angora: içe aktarılamadı", y, h)
                if biten % 20 == 0:
                    self._kayit_yaz(a, kayit)
            self._kayit_yaz(a, kayit)
            self.ilerleme.emit(kimlik, len(yollar), len(yollar), "")
            return biten, hatali, ileti

        def bitti(r):
            self._iptal.pop(kimlik, None)
            biten, hatali, ileti = r or (0, len(yollar), "İçe aktarma tamamlanamadı.")
            self.aktarmaBitti.emit(kimlik, biten, hatali, hedef_kok.replace("\\", "/"), ileti)
        arka(is_, bitti)

    @Slot(str)
    def iptal(self, kimlik):
        e = self._iptal.get(kimlik)
        if e:
            e.set()

    # ── Bluetooth ile internet paylaşımı (BlueZ PAN / NetworkManager) ──
    @Slot("QVariantList")
    def btPaylasimOku(self, adresler):
        """Eşleşik cihazlardan hangileri internet paylaşabilir (NAP) ve hangisi şu an kullanılıyor."""
        adresler = [str(a) for a in adresler]

        def is_():
            sonuc = {}
            _, aktif = calistir(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"], zaman=4)
            aktifler = {s.rsplit(":", 1)[0] for s in aktif.splitlines() if s.endswith(":bluetooth")}
            for adres in adresler:
                _, c = calistir(["bluetoothctl", "info", adres], zaman=4)
                nap = "00001116-0000-1000-8000-00805f9b34fb" in c.lower() or "NAP" in c
                baglanti = self._bt_baglanti(adres)
                sonuc[adres] = {"nap": nap, "aktif": bool(baglanti and baglanti in aktifler), "baglanti": baglanti}
            return sonuc
        arka(is_, lambda s: self.btPaylasimHazir.emit(s or {}))

    @staticmethod
    def _bt_baglanti(adres):
        _, c = calistir(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"], zaman=4)
        for s in c.splitlines():
            ad, _, tur = s.rpartition(":")
            if tur != "bluetooth":
                continue
            ad = ad.replace("\\:", ":")
            _, b = calistir(["nmcli", "-t", "-g", "bluetooth.bdaddr", "connection", "show", ad], zaman=4)
            if b.strip().replace("\\:", ":").upper() == adres.upper():
                return ad
        return ""

    @Slot(str, str, bool)
    def btPaylasimKullan(self, adres, ad, ac):
        """Telefonun Bluetooth internet paylaşımına bağlanır (yoksa NetworkManager bağlantısını oluşturur) ya da keser."""
        def is_():
            baglanti = self._bt_baglanti(adres)
            if not ac:
                return calistir(["nmcli", "connection", "down", baglanti], zaman=15) if baglanti else (0, "")
            if not baglanti:
                baglanti = f"{ad or adres} İnternet"
                k, c = calistir(["nmcli", "connection", "add", "type", "bluetooth", "con-name", baglanti,
                                 "bluetooth.bdaddr", adres, "bluetooth.type", "panu", "connection.autoconnect", "no",
                                 "ipv4.route-metric", "700", "ipv6.route-metric", "700"], zaman=10)
                if k != 0:
                    return k, c
            return calistir(["nmcli", "connection", "up", baglanti], zaman=40)

        def bitti(r):
            k, c = r or (1, "")
            self.islemBitti.emit("bt", k == 0, "" if k == 0 else
                                 "Telefonda internet paylaşımı açık değil. Telefonda Kişisel Erişim Noktası'nı (Android'de "
                                 "“Bluetooth tethering”i) açıp yeniden deneyin.")
            self.btPaylasimOku([adres])
        arka(is_, bitti)
