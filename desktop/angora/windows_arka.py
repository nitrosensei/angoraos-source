"""Windows programı penceresinin arka ucu (QML'de 'Windows'): angora-windows <dosya.exe|.msi> (Dosyalar'da çift tık).
Program Proton ile (umu-run) kendi öneğinde çalışır; bitince önekte yeni Başlat menüsü kısayolu varsa Launchpad'e
eklenir (angora/proton.py). Bottles kuruluysa isteğe bağlı olarak onunla da açılabilir."""
import os
import subprocess

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess, QProcessEnvironment
from PySide6.QtGui import QGuiApplication

from . import proton
from .servis import arka, baslat_arka, cocuk_ortami

BOTTLES = "com.usebottles.bottles"


def masaustu_bildirimi(baslik, govde, simge="wine"):
    baslat_arka(["notify-send", "-a", "Windows Programları", "-i", simge, baslik, govde])


def flatpak_kurulu(kimlik):
    try:
        r = subprocess.run(["flatpak", "info", kimlik], capture_output=True, timeout=10)
        return r.returncode == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


class WindowsArka(QObject):
    durumDegisti = Signal()
    bitti = Signal(int, "QVariantList")          # çıkış kodu, Launchpad'e eklenen uygulamalar [{ad, simge}]

    def __init__(self, yol, parent=None):
        super().__init__(parent)
        self._yol = os.path.abspath(yol) if yol else ""
        self._surec = None
        self._durum = "hazir"                     # hazir | calisiyor | bitti
        self._once = {}
        self._onek = ""
        self._bottles = False
        arka(lambda: flatpak_kurulu(BOTTLES), self._bottles_geldi)

    def _bottles_geldi(self, var):
        self._bottles = bool(var)
        self.durumDegisti.emit()

    yol = Property(str, lambda s: s._yol, constant=True)
    dosyaAdi = Property(str, lambda s: os.path.basename(s._yol), constant=True)
    dosyaVar = Property(bool, lambda s: bool(s._yol) and os.path.isfile(s._yol), constant=True)
    umuVar = Property(bool, lambda s: proton.umu_var(), constant=True)
    bottlesVar = Property(bool, lambda s: s._bottles, notify=durumDegisti)
    durum = Property(str, lambda s: s._durum, notify=durumDegisti)
    onerilenOnek = Property(str, lambda s: proton.onek_adi_oner(s._yol), constant=True)
    kurulumMu = Property(bool, lambda s: s._yol.lower().endswith(".msi") or any(
        k in os.path.basename(s._yol).lower() for k in ("setup", "install", "kurulum")), constant=True)

    @Property(str, constant=True)
    def protonSurumu(self):
        s = proton.varsayilan_surum()
        return s["ad"] if s else ""

    @Slot(result="QVariantList")
    def onekler(self):
        return proton.onekler()

    @Slot(str, result=str)
    def onekDuzelt(self, ad):
        return proton.kimlik_uret(ad)

    @Slot(str)
    def calistir(self, onek):
        onek = proton.kimlik_uret(onek) or proton.onek_adi_oner(self._yol)
        if self._surec is not None or not proton.onek_gecerli(onek):
            return
        self._onek = onek
        yol = proton.onek_yolu(onek)
        os.makedirs(yol, exist_ok=True)
        self._once = proton.kisayollari_tara(yol)
        s = proton.varsayilan_surum()
        ekler, argv = proton.umu_komutu(onek, self._yol, (), s["yol"] if s else None)
        ortam = QProcessEnvironment()
        for k, v in cocuk_ortami().items():
            ortam.insert(k, v)
        for k, v in ekler.items():
            ortam.insert(k, v)
        p = QProcess(self)
        p.setProcessEnvironment(ortam)
        p.setWorkingDirectory(os.path.dirname(self._yol))
        p.setStandardOutputFile(os.path.join(yol, ".son-calisma.log"))
        p.setProcessChannelMode(QProcess.MergedChannels)
        p.finished.connect(self._bitti)
        p.errorOccurred.connect(lambda _h: self._bitti(-1, None) if p.state() == QProcess.NotRunning else None)
        self._surec = p
        self._durum = "calisiyor"
        self.durumDegisti.emit()
        # Pencere kapatılsa da program bitene dek sürer (kısayollar sonra Launchpad'e eklenir)
        QGuiApplication.setQuitOnLastWindowClosed(False)
        p.start(argv[0], argv[1:])

    def _bitti(self, kod, _durum):
        if self._surec is None:
            return
        self._surec = None
        yol = proton.onek_yolu(self._onek)
        eklenen = []
        for u in proton.yeni_uygulamalar(yol, self._once):
            simge = os.path.join(proton.onek_kok(), ".simgeler", self._onek, proton.kimlik_uret(u["ad"]) + ".png")
            if not proton.simge_cikar(u["hedef"], simge):
                simge = ""
            proton.windows_desktop_yaz(self._onek, u["ad"], u["hedef"], simge)
            eklenen.append({"ad": u["ad"], "simge": simge or "wine"})
        self._durum = "bitti"
        self.durumDegisti.emit()
        if eklenen:
            masaustu_bildirimi("Uygulamalar'a eklendi", ", ".join(e["ad"] for e in eklenen), eklenen[0]["simge"])
        elif kod not in (0, None):
            masaustu_bildirimi("Windows programı kapandı", "Ayrıntılar: " + os.path.join(yol, ".son-calisma.log"))
        self.bitti.emit(int(kod if kod is not None else -1), eklenen)
        QGuiApplication.setQuitOnLastWindowClosed(True)
        if not any(w.isVisible() for w in QGuiApplication.topLevelWindows()):
            QGuiApplication.quit()

    @Slot(str, result=bool)
    def uygulamalaraEkle(self, ad):
        """Kurulum gerektirmeyen (taşınabilir) program: dosyanın kendisi Launchpad'e eklenir."""
        onek = self._onek or proton.onek_adi_oner(self._yol)
        if not proton.onek_gecerli(onek):
            return False
        simge = os.path.join(proton.onek_kok(), ".simgeler", onek, proton.kimlik_uret(ad or onek) + ".png")
        if not proton.simge_cikar(self._yol, simge):
            simge = ""
        proton.windows_desktop_yaz(onek, ad or os.path.splitext(os.path.basename(self._yol))[0], self._yol, simge)
        return True

    @Slot()
    def bottlesIleAc(self):
        """Bottles (Flatpak) kendi "programı çalıştır" penceresini açar; dosya belge portalıyla iletilir."""
        baslat_arka(["flatpak", "run", "--file-forwarding", BOTTLES, "@@", self._yol, "@@"])

    @Slot()
    def magazaAc(self):
        baslat_arka(["angora-magaza", "--oyun"])
