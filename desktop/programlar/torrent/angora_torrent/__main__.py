"""Angora Torrent'in kendi başlatıcısı: angora-torrent [--gizli] [dosya.torrent | magnet:…]…
Masaüstünün ortak kütüphanesini (angora: tema, sistem hizmetleri, pencere) kullanır ama ondan ayrı bir programdır."""
import os
import signal
import sys

os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
os.environ.setdefault("QT_QPA_PLATFORM", "wayland;xcb")
os.environ.setdefault("QT_LINUX_ACCESSIBILITY_ALWAYS_ON", "1")

KOK = os.environ.get("ANGORA_KOK", "/usr/share/angora")
ARAYUZ = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "arayuz")
SERVIS = "org.angoraos.Uygulama.torrent"


def main():
    from PySide6.QtCore import QTimer, QUrl
    from PySide6.QtDBus import QDBusConnection, QDBusInterface
    from PySide6.QtGui import QFont, QGuiApplication, QIcon
    from PySide6.QtQml import QQmlApplicationEngine

    from angora import araclar, tani_yakala, yollar
    from angora.calistir import Tekil, Uygulama
    from angora.dosya import Dosya
    from angora.erisim_arka import ErisimArka
    from angora.servis import SimgeSaglayici, Sistem

    tani_yakala.kur("torrent")
    # Göreli yollar burada mutlak olur: çalışan kopya başka bir klasörden başlatılmış olabilir
    arg = [os.path.abspath(a) if not a.startswith("-") and os.path.exists(a) else a for a in sys.argv[1:]]
    QGuiApplication.setApplicationName("Torrent")
    QGuiApplication.setOrganizationName("AngoraOS")
    QGuiApplication.setDesktopFileName("angora-torrent")
    tema = os.environ.pop("QT_QPA_PLATFORMTHEME", None)        # kendi stilini çizer; buradan açılan uygulamalar değişkeni alır
    uyg = QGuiApplication(sys.argv[:1])
    if tema is not None:
        os.environ["QT_QPA_PLATFORMTHEME"] = tema
    uyg.setFont(QFont("Inter", 10))
    uyg.setQuitOnLastWindowClosed(False)                       # pencere kapalıyken indirme sürer; çıkışı Ana.qml verir

    oturum = QDBusConnection.sessionBus()
    if oturum.isConnected() and not oturum.registerService(SERVIS):
        QDBusInterface(SERVIS, "/", "org.angoraos.Uygulama", oturum).call("Goster", arg)
        return 0
    tekil = Tekil()
    if oturum.isConnected():
        oturum.registerObject("/", tekil, QDBusConnection.RegisterOption.ExportAllSlots)

    koyu = araclar.ayar_oku().get("koyu", True)
    QIcon.setThemeName("Papirus-Dark" if koyu else "Papirus")
    QIcon.setThemeSearchPaths([os.path.expanduser("~/.local/share/icons"), "/usr/local/share/icons", "/usr/share/icons"])
    QIcon.setFallbackSearchPaths(yollar.simge_dizinleri() + ["/usr/share/pixmaps"])
    QIcon.setFallbackThemeName("hicolor")

    try:
        from .arka import TorrentArka
    except ImportError as e:
        print("angora-torrent: libtorrent yüklenemedi:", e, file=sys.stderr)
        return 1
    sistem, dosya, bilgi, erisim, arka = Sistem(), Dosya(), Uygulama("torrent", arg), ErisimArka(), TorrentArka()
    tekil.istendi.connect(lambda a: (arka.gosterIstendi.emit(), arka.ac(list(a)), sistem.kendiniOneGetir()))
    tekil.menuEylemi.connect(bilgi.menuEylemi)
    motor = QQmlApplicationEngine()
    motor.addImageProvider("simge", SimgeSaglayici())
    motor.addImportPath(os.path.join(KOK, "qml"))
    b = motor.rootContext()
    for ad, nesne in {"Sistem": sistem, "Dosya": dosya, "Uyg": bilgi, "Erisim": erisim, "ErisimHizmeti": erisim, "T": arka}.items():
        b.setContextProperty(ad, nesne)
    b.setContextProperty("gizliBasla", "--gizli" in arg)
    motor.load(QUrl.fromLocalFile(os.path.join(ARAYUZ, "Ana.qml")))
    if not motor.rootObjects():
        arka.kapat()
        return 1
    # Oturum kapanırken ve bilgisayar kapatılırken de kalınan yer yazılır
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(s, lambda *_: uyg.exit(0))
    QTimer.singleShot(0, lambda: arka.ac(arg))
    goruntu = os.environ.get("ANGORA_GORUNTU")                 # geliştirici: pencereyi resme yazıp çık
    if goruntu:
        QTimer.singleShot(int(os.environ.get("ANGORA_BEKLE", "4000")), lambda: (motor.rootObjects()[0].grabWindow().save(goruntu), uyg.exit(0)))
    kod = uyg.exec()
    arka.kapat()
    import shiboken6
    shiboken6.delete(motor)                                    # önce arayüz: bağlamalar silinmiş arka uca bakıp hata basmasın
    return kod


if __name__ == "__main__":
    sys.exit(main())
