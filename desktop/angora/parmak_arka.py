"""Parmak izi arka ucu (QML'de 'Parmak'): Sistem Ayarları, Kurulum Yardımcısı ve kilit ekranı kullanır.

fprintd ile konuşmayı /usr/lib/angora/angora-parmak yapar (her satır bir JSON olayı); burada süreç yönetilir.
Kurulum Yardımcısı geçici 'angora-ilk' hesabıyla çalıştığı için yardımcıyı sudo -n ile, açılacak hesabın adıyla çağırır.
Kullanım ayarları:
  Kilit ekranı    ~/.config/angora/ayarlar.json → parmakKilit (varsayılan açık)
  Yönetici onayı  /etc/angora/parmak-izi-yonetici (PAM pam_listfile; kök yazar: angora-yonetici parmak-yonetici)
Okuyucu yoksa (Windows ön izlemesi dahil) okuyucu=False olur, arayüz parmak izi bölümlerini göstermez."""
import json
import os
import getpass

from PySide6.QtCore import QObject, QProcess, QTimer, Signal, Slot, Property
from PySide6.QtGui import QGuiApplication

from . import araclar

YARDIMCI = "/usr/lib/angora/angora-parmak"
YONETICI = "/usr/lib/angora/angora-yonetici"
YONETICI_LISTESI = "/etc/angora/parmak-izi-yonetici"
EN_COK = 5
# fprintd parmak adları → Türkçe (öneri sırası: önce işaret parmakları ve başparmaklar)
ADLAR = {
    "right-index-finger": "Sağ işaret parmağı", "left-index-finger": "Sol işaret parmağı",
    "right-thumb": "Sağ başparmak", "left-thumb": "Sol başparmak",
    "right-middle-finger": "Sağ orta parmak", "left-middle-finger": "Sol orta parmak",
    "right-ring-finger": "Sağ yüzük parmağı", "left-ring-finger": "Sol yüzük parmağı",
    "right-little-finger": "Sağ serçe parmak", "left-little-finger": "Sol serçe parmak",
}


class ParmakArka(QObject):
    durumDegisti = Signal()
    kayitOlayi = Signal("QVariantMap")      # {sonuc, ileti, bitti, basarili, gecen, asama}
    kayitBasladi = Signal(str)              # ilk yönerge
    kayitBitti = Signal(bool, str)          # başarılı mı, ileti
    silindi = Signal(bool, str)
    denemeOlayi = Signal(str, str)          # yeni kaydın denemesi: sonuç, ileti
    denemeBitti = Signal(bool, str)         # tanındı mı, ileti (vazgeçildiyse boş)
    dogrulamaHazir = Signal()               # okuyucu parmak bekliyor
    dogrulamaOlayi = Signal(str, str)       # sonuç, ileti (tanınmadı, okunamadı…)
    dogrulandi = Signal()
    dogrulamaBitti = Signal(str)            # kullanılamıyor: neden (kayit-yok, okuyucu-yok, hata)

    def __init__(self, sudo=False, denetim=True):
        super().__init__()
        self._sudo = sudo
        self._hedef = ""                    # boş: oturumdaki kullanıcı
        self._hazir = False
        self._okuyucu = False
        self._ad = ""
        self._tur = "press"
        self._asama = 0
        self._parmaklar = []
        self._yetersiz = []                 # hiçbir parmakla eşleşmeyecek eski kayıtlar
        self._desteksiz = ""
        self._yonetici = False
        self._kayit = None
        self._deneme = None
        self._iptal = False
        self._dogrula = None
        self._dogrula_ister = False
        self._dogrula_deneme = 0
        uyg = QGuiApplication.instance()
        if uyg:
            uyg.aboutToQuit.connect(self._kapat)
        if denetim:     # kilit ekranı yalnız doğrulama yapar, durum sormaz
            QTimer.singleShot(0, self.denetle)
        # USB okuyucu takılıp çıkarılınca: Ayarlar / Kurulum Yardımcısı parmak izi bölümünü hemen gösterir-gizler,
        # kilit ekranı okuyucusuz başladıysa takılan okuyucuyla doğrulamaya geçer
        self._denetim = denetim
        self._okuyucu_bekle = False
        try:
            from .donanim_izci import izci
            izci().usbDegisti.connect(self._usb_degisti)
        except ImportError:
            pass

    def _usb_degisti(self):
        if self._denetim and self._kayit is None and self._deneme is None:
            self.denetle()
        if self._okuyucu_bekle and self._dogrula is None:
            self._okuyucu_bekle = False
            self.dogrulaBaslat()

    # ── Özellikler ─────────────────────────────────────────────
    hazir = Property(bool, lambda s: s._hazir, notify=durumDegisti)
    okuyucu = Property(bool, lambda s: s._okuyucu, notify=durumDegisti)
    okuyucuAdi = Property(str, lambda s: s._ad, notify=durumDegisti)
    kaydirmali = Property(bool, lambda s: s._tur == "swipe", notify=durumDegisti)
    asamaSayisi = Property(int, lambda s: s._asama, notify=durumDegisti)
    desteksiz = Property(str, lambda s: s._desteksiz, notify=durumDegisti)
    yoneticiAcik = Property(bool, lambda s: s._yonetici, notify=durumDegisti)
    enCok = Property(int, lambda s: EN_COK, constant=True)
    kayitta = Property(bool, lambda s: s._kayit is not None, notify=durumDegisti)
    deniyor = Property(bool, lambda s: s._deneme is not None, notify=durumDegisti)
    yetersizVar = Property(bool, lambda s: bool(s._yetersiz), notify=durumDegisti)

    @Property(str, notify=durumDegisti)
    def kayitIpucu(self):
        return {"swipe": "Parmağınızı her seferinde aynı hızda, baştan sona kaydırın.",
                "kucuk": "Okuyucu küçük olduğu için kayıt biraz uzun sürer, sonrasında tek dokunuş yeter.",
                }.get(self._tur, "Her dokunuşta parmağınızı biraz oynatın ki farklı bölümleri de okunsun.")

    def _kullanici(self):
        return self._hedef or getpass.getuser()

    @Property("QVariantList", notify=durumDegisti)
    def parmaklar(self):
        adlar = {} if self._hedef else (araclar.ayar_oku().get("parmakAdlari") or {})
        return [{"kimlik": p, "ad": adlar.get(p) or ADLAR.get(p, p), "varsayilanAd": ADLAR.get(p, p),
                 "yetersiz": p in self._yetersiz}
                for p in self._parmaklar]

    @Property("QVariantList", notify=durumDegisti)
    def bosParmaklar(self):
        return [{"kimlik": k, "ad": a} for k, a in ADLAR.items() if k not in self._parmaklar]

    # ── Süreç ──────────────────────────────────────────────────
    def _surec(self, argumanlar, satir, bitti):
        """Yardımcıyı başlatır; her JSON satırı için satir(olay), çıkınca bitti(kod)."""
        komut = [YARDIMCI] + argumanlar + (["--kullanici", self._hedef] if self._hedef else [])
        if self._sudo:
            komut = ["sudo", "-n"] + komut
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.SeparateChannels)
        tampon = bytearray()

        def oku():
            tampon.extend(bytes(s.readAllStandardOutput()))
            while b"\n" in tampon:
                i = tampon.index(b"\n")
                ham = bytes(tampon[:i]).decode("utf-8", "replace").strip()
                del tampon[:i + 1]
                if ham.startswith("{"):
                    try:
                        satir(json.loads(ham))
                    except ValueError:
                        pass
        s.readyReadStandardOutput.connect(oku)
        s.finished.connect(lambda kod, _d: (oku(), bitti(kod), s.deleteLater()))
        s.errorOccurred.connect(lambda h: (bitti(127), s.deleteLater()) if h == QProcess.FailedToStart else None)
        s.start(komut[0], komut[1:])
        return s

    def _var(self):
        return os.path.isfile(YARDIMCI)

    # ── Durum ──────────────────────────────────────────────────
    @Slot()
    def denetle(self):
        self._yonetici_oku()
        if not self._var():
            self._hazir, self._okuyucu = True, False
            self.durumDegisti.emit()
            return

        def satir(o):
            if o.get("olay") == "durum":
                self._okuyucu = bool(o.get("okuyucu"))
                self._ad = o.get("ad", "")
                self._tur = o.get("tur", "press")
                self._asama = int(o.get("asama") or 0)
                self._parmaklar = list(o.get("parmaklar") or [])
                self._yetersiz = list(o.get("yetersiz") or [])
                self._desteksiz = o.get("desteksiz", "")

        def bitti(_kod):
            self._hazir = True
            self.durumDegisti.emit()
        self._surec(["durum"], satir, bitti)

    @Slot(str)
    def hedefAyarla(self, kullanici):
        """Kurulum Yardımcısı: kayıt henüz açılmamış hesap adına yapılır."""
        if kullanici != self._hedef:
            self._hedef = kullanici
            self._parmaklar = []
            self.durumDegisti.emit()

    def _yonetici_oku(self):
        try:
            with open(YONETICI_LISTESI, encoding="utf-8") as f:
                self._yonetici = self._kullanici() in f.read().split()
        except OSError:
            self._yonetici = False

    # ── Kayıt ──────────────────────────────────────────────────
    @Slot(str)
    def kaydet(self, parmak):
        if self._kayit is not None or self._deneme is not None or not self._var():
            return
        son = {"basarili": False, "ileti": ""}

        def satir(o):
            if o.get("olay") == "basladi":
                self._asama = int(o.get("asama") or self._asama)
                self._tur = o.get("tur", self._tur)
                self.kayitBasladi.emit(o.get("ileti", ""))
            elif o.get("olay") == "kayit":
                self.kayitOlayi.emit(o)
                if o.get("bitti"):
                    son["basarili"], son["ileti"] = bool(o.get("basarili")), o.get("ileti", "")
            elif o.get("olay") == "hata":
                son["ileti"] = o.get("ileti", "")

        def bitti(kod):
            if self._kayit is None:
                return
            self._kayit = None
            ok = son["basarili"] and kod == 0
            if ok and parmak not in self._parmaklar:
                self._parmaklar.append(parmak)
            if ok:
                self._yetersiz = [p for p in self._yetersiz if p != parmak]
            self.durumDegisti.emit()
            # Vazgeçildiyse ileti boş: arayüz hata göstermez
            self.kayitBitti.emit(ok, "" if (self._iptal and not ok) else
                                 (son["ileti"] or ("" if ok else "Parmak izi kaydedilemedi.")))
        self._iptal = False
        self._kayit = self._surec(["kaydet", parmak], satir, bitti)
        self.durumDegisti.emit()

    @Slot()
    def kayitIptal(self):
        s = self._kayit
        if s is not None:
            self._iptal = True
            s.terminate()
            QTimer.singleShot(3000, lambda: s.kill() if self._kayit is s else None)

    @Slot(str)
    def dene(self, parmak):
        """Yeni kaydedilen parmağı bir kez okutup tanındığını doğrular (kayıt başarılı görünse de tanınmayabilir)."""
        if self._kayit is not None or self._deneme is not None or not self._var():
            return
        son = {"ileti": ""}

        def satir(o):
            if o.get("olay") == "dogrula":
                self.denemeOlayi.emit(o.get("sonuc", ""), o.get("ileti", ""))
            elif o.get("olay") == "hata":
                son["ileti"] = o.get("ileti", "")

        def bitti(kod):
            if self._deneme is None:
                return
            self._deneme = None
            self.durumDegisti.emit()
            self.denemeBitti.emit(kod == 0, "" if kod == 0 or self._iptal else son["ileti"] or
                                  ("Bu kayıt parmağınızı tanımadı." if kod == 5 else "Okuyucu yanıt vermedi."))
        self._iptal = False
        self._deneme = self._surec(["dene", parmak], satir, bitti)
        self.durumDegisti.emit()

    @Slot()
    def denemeIptal(self):
        s = self._deneme
        if s is not None:
            self._iptal = True
            s.terminate()

    @Slot(str)
    def sil(self, parmak):
        if not self._var():
            return

        def bitti(kod):
            if kod == 0:
                self._parmaklar = [] if parmak == "hepsi" else [p for p in self._parmaklar if p != parmak]
                self._yetersiz = [p for p in self._yetersiz if p in self._parmaklar]
                if not self._hedef:
                    a = araclar.ayar_oku()
                    adlar = dict(a.get("parmakAdlari") or {})
                    for k in (list(adlar) if parmak == "hepsi" else [parmak]):
                        adlar.pop(k, None)
                    a["parmakAdlari"] = adlar
                    araclar.ayar_yaz(a)
            self.durumDegisti.emit()
            self.silindi.emit(kod == 0, "" if kod == 0 else hata.get("ileti", "Parmak izi silinemedi."))
        hata = {}
        self._surec(["sil", parmak], lambda o: hata.update(o) if o.get("olay") == "hata" else None, bitti)

    @Slot(str, str)
    def adDegistir(self, parmak, ad):
        a = araclar.ayar_oku()
        adlar = dict(a.get("parmakAdlari") or {})
        ad = " ".join(ad.split())[:40]
        if ad and ad != ADLAR.get(parmak):
            adlar[parmak] = ad
        else:
            adlar.pop(parmak, None)
        a["parmakAdlari"] = adlar
        araclar.ayar_yaz(a)
        self.durumDegisti.emit()

    @Slot(bool)
    def yoneticiAyarla(self, acik):
        """sudo ve yönetici onayı pencerelerinde parmak izi (yönetici şifresi sorulur)."""
        from .servis import yetkili
        s = QProcess(self)

        def bitti(_kod, _d):
            self._yonetici_oku()
            self.durumDegisti.emit()
            s.deleteLater()
        s.finished.connect(bitti)
        komut = yetkili([YONETICI, "parmak-yonetici", self._kullanici(), "1" if acik else "0"])
        s.start(komut[0], komut[1:])

    # ── Doğrulama (kilit ekranı) ────────────────────────────────
    @Slot()
    def dogrulaBaslat(self):
        self._dogrula_ister = True
        self._dogrula_deneme = 0
        self._dogrula_kopma = 0
        self._okuyucu_ara = 0
        self._dogrula_calistir()

    def _dogrula_calistir(self):
        if self._dogrula is not None or not self._dogrula_ister:
            return
        if not self._var():
            self.dogrulamaBitti.emit("okuyucu-yok")
            return
        neden = {"kod": ""}

        def satir(o):
            olay = o.get("olay")
            if olay == "hazir":
                self._dogrula_deneme = 0
                self._dogrula_kopma = 0
                self._okuyucu_ara = 0
                self.dogrulamaHazir.emit()
            elif olay == "dogrula":
                if o.get("sonuc") == "verify-match":
                    self._dogrula_ister = False
                    self.dogrulandi.emit()
                else:
                    self.dogrulamaOlayi.emit(o.get("sonuc", ""), o.get("ileti", ""))
            elif olay == "hata":
                neden["kod"] = o.get("kod", "hata")

        def bitti(kod):
            self._dogrula = None
            if not self._dogrula_ister or kod == 0:
                return
            if kod == 3:                # okuyucu yok: uykudan dönüşte dahili okuyucu birkaç saniye geç gelir
                self._okuyucu_ara = getattr(self, "_okuyucu_ara", 0) + 1
                if self._okuyucu_ara <= 15:     # ~30 sn boyunca sessizce yeniden ara (USB olayı kaçmış olabilir)
                    QTimer.singleShot(2000, self._dogrula_calistir)
                    return
            if kod in (2, 3):           # kayıtlı parmak yok / okuyucu yok: yalnız şifre
                self._dogrula_ister = False
                self._okuyucu_bekle = kod == 3      # okuyucu sonradan takılırsa doğrulama başlar
                self.dogrulamaBitti.emit(neden["kod"] or ("kayit-yok" if kod == 2 else "okuyucu-yok"))
                return
            if kod == 4:                # okuyucu bir an koptu: sessizce, hemen yeniden bağlan
                self._dogrula_kopma = getattr(self, "_dogrula_kopma", 0) + 1
                if self._dogrula_kopma <= 20:
                    QTimer.singleShot(800, self._dogrula_calistir)
                    return
            # Uykudan dönüş, okuyucu meşgul vb.: birkaç kez yeniden dene
            self._dogrula_deneme += 1
            if self._dogrula_deneme > 6:
                self._dogrula_ister = False
                self.dogrulamaBitti.emit("hata")
                return
            QTimer.singleShot(2000, self._dogrula_calistir)
        self._dogrula = self._surec(["dogrula"], satir, bitti)

    @Slot()
    def dogrulaDurdur(self):
        self._dogrula_ister = False
        self._okuyucu_bekle = False
        if self._dogrula is not None:
            self._dogrula.terminate()

    def _kapat(self):
        """Uygulama kapanırken okuyucuyu düzgünce bırak (yardımcı SIGTERM ile durur)."""
        self._dogrula_ister = False
        for s in (self._dogrula, self._kayit, self._deneme):
            if s is not None and s.state() != QProcess.NotRunning:
                s.terminate()
                if not s.waitForFinished(1500):
                    s.kill()
