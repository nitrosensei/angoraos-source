"""Okul ve Eğitim arka ucu (QML'de 'Okul'; Sistem Ayarları → Okul ve Eğitim).

Okumalar kullanıcı yetkisiyle (angora/okul.py); değişiklikler kök yardımcısıyla (bin/angora-okul, polkit
org.angoraos.okul: yönetici parolası). Sertifika açılıp kapanınca bu kullanıcının tarayıcı veritabanları da hemen
eşitlenir; bilgisayardaki diğer hesaplar kendi sonraki girişlerinde eşitlenir (oturum-ici → python3 -m angora.okul esitle).
Dokunmatik ekran eşleme kullanıcı ayarıdır (KWin), yetki istemez."""
from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer
from PySide6.QtGui import QGuiApplication

from . import okul
from .araclar import calistir
from .servis import arka, yetkili

YARDIMCI = "/usr/lib/angora/angora-okul"
EBA = "https://www.eba.gov.tr"


def _ikili(komut):
    k, c = calistir(komut, zaman=20)
    return k, c


class OkulArka(QObject):
    degisti = Signal()
    mesgulDegisti = Signal()
    sonuc = Signal(str, bool, str)      # iş (sertifika | sinif | esle), başarılı mı, ileti

    def __init__(self):
        super().__init__()
        self._sertifika = False
        self._sinif = False
        self._tahtalar = []
        self._surucu = False
        self._dokunmatik = []
        self._mesgul = ""
        QTimer.singleShot(0, self.yenile)
        try:
            from .donanim_izci import izci
            izci().usbDegisti.connect(self.yenile)       # tahta sonradan takılınca
        except ImportError:
            pass

    sertifika = Property(bool, lambda s: s._sertifika, notify=degisti)
    sinif = Property(bool, lambda s: s._sinif, notify=degisti)
    tahtalar = Property("QVariantList", lambda s: s._tahtalar, notify=degisti)
    surucu = Property(bool, lambda s: s._surucu, notify=degisti)
    dokunmatikler = Property("QVariantList", lambda s: s._dokunmatik, notify=degisti)
    mesgul = Property(str, lambda s: s._mesgul, notify=mesgulDegisti)
    parmakIzi = Property(str, lambda s: okul.parmak_izi_goster(okul.SERTIFIKA_SHA256), constant=True)
    sertifikaBitis = Property(str, lambda s: okul.SERTIFIKA_BITIS, constant=True)
    ogrenciHesabi = Property(str, lambda s: okul.OGRENCI, constant=True)

    @Property("QVariantList", notify=degisti)
    def ekranlar(self):
        return [{"ad": e.name(), "aciklama": f"{e.manufacturer()} {e.model()}".strip() or e.name()}
                for e in QGuiApplication.screens()]

    @Slot()
    def yenile(self):
        def is_():
            import os
            import pwd
            try:
                sinif = os.path.isfile(okul.SINIF_ISARET) and bool(pwd.getpwnam(okul.OGRENCI))
            except KeyError:
                sinif = False
            return (okul.sertifika_kurulu(), sinif, okul.eta_tahtalari(), okul.eta_surucu_kurulu(),
                    okul.dokunmatik_ekranlar(_ikili))

        def bitti(r):
            if r:
                self._sertifika, self._sinif, self._tahtalar, self._surucu, self._dokunmatik = r
                self.degisti.emit()
        arka(is_, bitti)

    def _yardimci(self, ne, ac, sonra=None):
        if self._mesgul:
            return
        self._mesgul = ne
        self.mesgulDegisti.emit()

        def is_():
            r = calistir(yetkili([YARDIMCI, ne, "1" if ac else "0"]), zaman=180)
            if r[0] == 0 and sonra:
                sonra()
            return r

        def bitti(r):
            self._mesgul = ""
            self.mesgulDegisti.emit()
            kod, cikti = r or (1, "")
            if kod not in (0, 126, 127):        # 126/127: parola penceresi kapatıldı ya da yardımcı yok
                self.sonuc.emit(ne, False, cikti.strip()[-400:] or "Bilinmeyen bir hata oluştu.")
            elif kod == 0:
                self.sonuc.emit(ne, True, "")
            self.yenile()
        arka(is_, bitti)

    @Slot(bool)
    def sertifikaAyarla(self, ac):
        self._yardimci("sertifika", ac, okul.esitle)

    @Slot(bool)
    def sinifAyarla(self, ac):
        self._yardimci("sinif", ac)

    @Slot(str, str)
    def dokunmatikEsle(self, sys_adi, cikis):
        def bitti(ok):
            if not ok:
                self.sonuc.emit("esle", False, "Dokunmatik ekran bu ekrana eşlenemedi.")
            self.yenile()
        arka(lambda: okul.dokunmatik_esle(_ikili, sys_adi, cikis), bitti)

    @staticmethod
    def _ac(komut):
        import subprocess
        try:
            subprocess.Popen(komut, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass

    @Slot()
    def kalemAc(self):
        self._ac(["angora-kalem"])

    @Slot()
    def ebaAc(self):
        self._ac(["xdg-open", EBA])
