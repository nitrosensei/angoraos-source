"""Memoji Stüdyosu'nu depodan çalıştırır (Windows / macOS / Linux geliştirme önizlemesi).

    pip install PySide6 numpy
    python desktop/memoji3b/onizle.py                 # stüdyo
    python desktop/memoji3b/onizle.py --emoji         # emoji seçici (Memoji sekmesi)
    python desktop/memoji3b/onizle.py --goruntu a.png # birkaç saniye sonra pencere görüntüsünü kaydet ve çık

AngoraOS dışında kamera arka ucu (kamera_arka.py, Linux + ONNX) çoğu zaman yüklenemez; o zaman stüdyo
"kamera yok" yolunu kullanır (elle oluşturma; zaten ana yol). Kayıtlar önizleme klasörüne yazılır,
gerçek ~/.config/angora'ya dokunulmaz.
"""
import os
import sys

DESKTOP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, DESKTOP)
ONIZLEME = os.path.join(os.path.expanduser("~"), ".angora-onizleme")
os.makedirs(ONIZLEME, exist_ok=True)
os.environ.setdefault("ANGORA_KOK", os.path.join(DESKTOP, "veri"))
os.environ["XDG_CACHE_HOME"] = os.path.join(ONIZLEME, "onbellek")
os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtCore import QObject, Property, Signal, Slot, QUrl, QTimer  # noqa: E402
from PySide6.QtGui import QGuiApplication, QFontDatabase  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402

from angora import araclar  # noqa: E402
araclar.AYAR_DIZINI = os.path.join(ONIZLEME, "ayar")
from angora import emoji_arka  # noqa: E402
from angora import memoji3b  # noqa: E402,F401  (MemojiAg → Angora.Memoji3B)

emoji_arka.EmojiArka.SON = os.path.join(araclar.AYAR_DIZINI, "emoji-son.json")
emoji_arka.EmojiArka.MEMOJI = os.path.join(araclar.AYAR_DIZINI, "memoji.json")
emoji_arka.EmojiArka.ONBELLEK = os.path.join(ONIZLEME, "onbellek", "angora", "memoji")


class OnizlemeEmoji(emoji_arka.EmojiArka):
    @Slot(str, result=bool)
    def profilResmiYap(self, yol):
        import shutil
        hedef = os.path.join(ONIZLEME, "profil.png")
        shutil.copyfile(yol, hedef)
        print("önizleme: profil resmi →", hedef)
        return True

    @Slot(str)
    def cikartmaSec(self, yol):
        print("önizleme: çıkartma seçildi →", yol)


class Sistem(QObject):
    """Pencere/Tema'nın okuduğu kadarı: ayarlar."""
    ayarlarDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._a = {"koyu": "--koyu" in sys.argv, "vurgu": "#0A84FF"}

    ayarlar = Property("QVariantMap", lambda s: s._a, notify=ayarlarDegisti)


class Uyg(QObject):
    argumanlarDegisti = Signal()
    istendi = Signal("QStringList")

    def __init__(self, ad, arg):
        super().__init__()
        self._ad, self._arg = ad, arg

    argumanlar = Property("QStringList", lambda s: s._arg, notify=argumanlarDegisti)
    ad = Property(str, lambda s: s._ad, constant=True)

    @Slot()
    def cik(self):
        QGuiApplication.quit()


class KameraYok(QObject):
    """Kamera arka ucu yüklenemediğinde: varMi() false; stüdyo elle oluşturma yolunda çalışır."""
    ifade = Signal("QVariantMap")
    tahmin = Signal("QVariantMap")
    degisti = Signal()

    durum = Property(str, lambda s: "yok", notify=degisti)
    ileti = Property(str, lambda s: "Bu sistemde kamera arka ucu yok.", notify=degisti)
    yuzVar = Property(bool, lambda s: False, notify=degisti)
    fps = Property(float, lambda s: 0.0, notify=degisti)

    @Slot(result=bool)
    def varMi(self):
        return False

    @Slot()
    def baslat(self):
        pass

    @Slot()
    def durdur(self):
        pass

    @Slot()
    def yenidenTahmin(self):
        pass


def mdi_yazi_tipi():
    """Simge yazı tipi (MDI) Linux'ta /usr/share/angora/fonts'ta; burada önbelleğe indirilir."""
    yol = os.path.join(ONIZLEME, "materialdesignicons-webfont.ttf")
    if not os.path.exists(yol):
        try:
            import urllib.request
            urllib.request.urlretrieve(
                "https://cdn.jsdelivr.net/npm/@mdi/font@7.4.47/fonts/materialdesignicons-webfont.ttf", yol)
        except OSError as e:
            print("önizleme: simge yazı tipi indirilemedi:", e)
            return
    QFontDatabase.addApplicationFont(yol)


def main():
    emoji = "--emoji" in sys.argv
    arg = [a for a in sys.argv[1:] if a not in ("--emoji", "--koyu")]
    goruntu = None
    if "--goruntu" in arg:
        i = arg.index("--goruntu")
        goruntu = arg[i + 1]
        del arg[i:i + 2]
    QGuiApplication.setApplicationName("Memoji Stüdyosu")
    uyg = QGuiApplication(sys.argv)
    mdi_yazi_tipi()
    motor = QQmlApplicationEngine()
    motor.addImportPath(os.path.join(DESKTOP, "qml"))
    nesneler = {"Sistem": Sistem(), "Uyg": Uyg("emoji" if emoji else "memoji", arg), "Emoji": OnizlemeEmoji()}
    if not emoji:
        try:
            from angora.kamera_arka import KameraArka
            nesneler["Kamera"] = KameraArka()
        except Exception as e:  # noqa: BLE001  (Linux'a özgü bağımlılıklar)
            print("önizleme: kamera arka ucu yok (%s); elle oluşturma yolu" % e)
            nesneler["Kamera"] = KameraYok()
    for ad, n in nesneler.items():
        motor.rootContext().setContextProperty(ad, n)
    motor.load(QUrl.fromLocalFile(os.path.join(DESKTOP, "uygulamalar", "emoji" if emoji else "memoji", "Ana.qml")))
    if not motor.rootObjects():
        return 1
    if goruntu:
        def kaydet():
            motor.rootObjects()[0].grabWindow().save(goruntu)
            uyg.quit()
        QTimer.singleShot(int(os.environ.get("ANGORA_BEKLE", "6000")), kaydet)
    kod = uyg.exec()
    del motor
    return kod


if __name__ == "__main__":
    sys.exit(main())
