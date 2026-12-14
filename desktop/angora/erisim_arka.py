"""QML'de 'Erisim': erişilebilirlik hizmetine (bin/angora-erisim, org.angoraos.Erisim) köprü.
Tüm Angora uygulamalarında vardır (kurulum, Kurulum Yardımcısı, Ayarlar, kabuk). Ayarların kendisi Sistem.ayarla ile
yazılır (Sistem.ayarlar.sesli_anlatim vb.); hizmet ayar dosyasını izler. Çağrılar beklemez (D-Bus hizmeti gerekirse
kendiliğinden başlar)."""
import os

from PySide6.QtCore import QObject, Slot, Property
from PySide6.QtDBus import QDBusConnection, QDBusMessage

from . import erisim


def _renk_filtresi_var():
    # KWin 6: renk körlüğü düzeltmesi yerleşik efekttir (kwin-data: builtin-effects/*.json)
    return os.path.exists("/usr/share/kwin/builtin-effects/colorblindnesscorrection.json")


class ErisimArka(QObject):
    def _gonder(self, yontem, *arg):
        m = QDBusMessage.createMethodCall("org.angoraos.Erisim", "/Erisim", "org.angoraos.Erisim", yontem)
        if arg:
            m.setArguments(list(arg))
        QDBusConnection.sessionBus().send(m)

    ekranOkuyucuVar = Property(bool, lambda s: erisim.ekran_okuyucu_var(), constant=True)
    canliAltyaziVar = Property(bool, lambda s: erisim.canli_altyazi_var(), constant=True)
    renkFiltresiVar = Property(bool, lambda s: _renk_filtresi_var(), constant=True)
    beyazImlecVar = Property(bool, lambda s: os.path.isdir("/usr/share/icons/Breeze_Light"), constant=True)
    # Yavaş tuşlar KWin 6.4 ile geldi (SlowKeysPlugin); 6.3 (trixie) sürümünde yoksa satır hiç görünmez
    yavasTuslarVar = Property(bool, lambda s: any(os.path.exists(d + "/SlowKeysPlugin.so") for d in (
        "/usr/lib/x86_64-linux-gnu/qt6/plugins/kwin/plugins", "/usr/lib/qt6/plugins/kwin/plugins")), constant=True)
    kisayollar = Property("QVariantMap", lambda s: {
        "sesli": erisim.KISAYOL_SESLI, "sesli2": erisim.KISAYOL_SESLI_2, "menu": erisim.KISAYOL_MENU,
        "oku": erisim.KISAYOL_OKU, "yakin": erisim.KISAYOL_YAKIN}, constant=True)
    altyaziRenkleri = Property("QVariantList", lambda s: [a for _, a in erisim.ALTYAZI_RENK], constant=True)

    @Slot(str)
    def degistir(self, ad):
        """Kısayolla aynı: aç/kapa + sesli onay ("Sesli Anlatım açık")."""
        self._gonder("Degistir", ad)

    @Slot()
    def ipucu(self):
        self._gonder("Ipucu", False)

    @Slot(str)
    def soyle(self, metin):
        self._gonder("Soyle", metin)

    @Slot()
    def sustur(self):
        self._gonder("Sustur")

    @Slot()
    def oku(self):
        self._gonder("Oku")

    @Slot()
    def uyandir(self):
        self._gonder("Yenile")
