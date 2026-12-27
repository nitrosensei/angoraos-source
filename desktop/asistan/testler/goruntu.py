"""Katmanı offscreen yükleyip ekran görüntüsü alır (geliştirici denetimi; gerçek komut çalışmaz: SahteOrtam).

  QT_QPA_PLATFORM=offscreen python3 desktop/asistan/testler/goruntu.py ÇIKTI_DİZİNİ [MDI_FONT.ttf]

Üç görüntü: ilk-acilis.png (model seçimi), konusma.png (yerel komutlarla gerçek arka uç akışı: ayar, zamanlayıcı,
bilgi, onay kartları), dinliyor.png (dalga biçimi). QML hatası olursa çıkış kodu 1."""
import os
import sys

KOK = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path[:0] = [KOK, os.path.normpath(os.path.join(KOK, "..")), os.path.dirname(os.path.abspath(__file__))]
os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtCore import QUrl, QTimer, qInstallMessageHandler  # noqa: E402
from PySide6.QtGui import QGuiApplication, QFont  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow  # noqa: E402,F401  (rootObjects QQuickWindow olarak gelsin)

from angora_asistan import hizmet  # noqa: E402
from test_asistan import SahteOrtam  # noqa: E402

cikti = sys.argv[1] if len(sys.argv) > 1 else "."
font = sys.argv[2] if len(sys.argv) > 2 else ""
os.makedirs(cikti, exist_ok=True)


class Sistem(hizmet.HafifSistem):
    def kaynak(self, ad):
        if ad.startswith("fonts/") and font:
            return QUrl.fromLocalFile(font).toString()
        return super().kaynak(ad)


hizmet.HafifSistem.kaynak = Sistem.kaynak          # Slot imzası korunur; yalnız yazı tipi yolu
qInstallMessageHandler(lambda tur, baglam, ileti: print("qt:", ileti, file=sys.stderr))
uyg = QGuiApplication(sys.argv)
uyg.setFont(QFont("Segoe UI", 10))
uyarilar = []
sistem = hizmet.HafifSistem()
sistem._a = dict(sistem._a, koyu=True)
arka = hizmet.AsistanArka(SahteOrtam())
arka.disarida_kapan = False
arka.d = dict(arka.d, arka_uc="")
motor = QQmlApplicationEngine()
motor.warnings.connect(lambda l: uyarilar.extend(str(w.toString()) for w in l))
motor.addImportPath(hizmet.angora_qml_dizini())
motor.rootContext().setContextProperty("Sistem", sistem)
motor.rootContext().setContextProperty("Asistan", arka)
motor.load(QUrl.fromLocalFile(os.path.join(hizmet.qml_dizini(), "AsistanPencereDuz.qml")))
if not motor.rootObjects():
    print("QML yüklenemedi", uyarilar)
    sys.exit(1)
pencere = motor.rootObjects()[0]
arka.goster()
adimlar = []


def kaydet(ad):
    def f():
        pencere.grabWindow().save(os.path.join(cikti, ad))
        print("kaydedildi:", ad, pencere.width(), "x", pencere.height())
    return f


def konusma():
    arka.d = dict(arka.d, arka_uc="kapali")
    arka.degisti.emit()
    for soru in ("karanlık modu aç", "sesi yüzde 40 yap", "çay için 3 dakikalık zamanlayıcı kur",
                 "pil ne durumda", "bilgisayarı kapat"):
        arka.gonder(soru)
        QTimer.singleShot(0, lambda: None)
        bitis = __import__("time").monotonic() + 3
        while arka._durum != "bos" and __import__("time").monotonic() < bitis:
            uyg.processEvents()


def dinliyor():
    arka._durum = "dinliyor"
    arka._seviye = 0.7
    arka.degisti.emit()
    arka.seviyeDegisti.emit()


QTimer.singleShot(800, kaydet("ilk-acilis.png"))
QTimer.singleShot(1000, konusma)
QTimer.singleShot(2200, kaydet("konusma.png"))
QTimer.singleShot(2400, dinliyor)
QTimer.singleShot(3000, kaydet("dinliyor.png"))
QTimer.singleShot(3300, uyg.quit)
uyg.exec()
del motor                                   # önce QML motoru: bağlamdaki nesneler silinirken null hatası basmasın
arka.kapanis()
onemli = [u for u in uyarilar if "Cannot open" not in u and "image://simge" not in u]
print("QML uyarıları:", len(onemli))
for u in onemli[:30]:
    print("  ", u)
sys.exit(1 if any("Error" in u or "is not defined" in u or "TypeError" in u for u in onemli) else 0)
