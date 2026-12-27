"""Toplama planı, sonuç ve geri alma kartlarının görüntüleri (geliştirici denetimi; geçici klasörde uydurma dosyalarla).

  QT_QPA_PLATFORM=offscreen python3 desktop/asistan/testler/goruntu_topla.py ÇIKTI_DİZİNİ [acik|koyu]

Çıktı: topla-<kip>-{plan,secim,sonuc,geri,islemler}.png. QML uyarısı varsa çıkış kodu 1."""
import os
import subprocess
import sys
import tempfile
import time

KOK = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path[:0] = [KOK, os.path.normpath(os.path.join(KOK, "..")), os.path.dirname(os.path.abspath(__file__))]
os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")

from PySide6.QtCore import QEvent, Qt, QUrl  # noqa: E402
from PySide6.QtGui import QFont, QGuiApplication, QKeyEvent  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickWindow  # noqa: E402,F401

from angora_asistan import gecmis, hizmet  # noqa: E402
from test_asistan import SahteOrtam  # noqa: E402

cikti, kip = sys.argv[1], (sys.argv[2:] or ["koyu"])[0]
ev = tempfile.mkdtemp()
gecmis.DOSYA = os.path.join(ev, "gecmis.jsonl")
masa = os.path.join(ev, "Masaüstü")
os.makedirs(os.path.join(masa, "Belgeler"))
os.makedirs(os.path.join(masa, "Okul projesi"))
ADLAR = ["Ekran Görüntüsü 2026-12-%02d.png" % i for i in range(1, 15)] + ["tatil fotoğrafı %d.jpg" % i for i in range(1, 9)] + [
    "Özgeçmiş.pdf", "kira sözleşmesi.docx", "bütçe 2026.xlsx", "ders notları.odt", "sunum.pptx", "gezi videosu.mp4", "yedek.zip",
    "çizimler.7z", "vlc_3.0.21_amd64.deb", "Parolalarım.txt", "kasa.kdbx", "Firefox.desktop", "Oyunlar.desktop", "bilinmeyen.xyz"]
for i, a in enumerate(ADLAR):
    with open(os.path.join(masa, a), "wb") as f:
        f.write(b"x" * (1700 * (i + 1) ** 2))
    os.utime(os.path.join(masa, a), (time.time() - 9999,) * 2)
open(os.path.join(masa, "film.mkv.part"), "w").close()

uyg = QGuiApplication(sys.argv)
uyg.setFont(QFont("Inter", 10))
uyarilar = []
sistem = hizmet.HafifSistem()
sistem._a = dict(sistem._a, koyu=kip == "koyu")
ortam = SahteOrtam(ev=ev)
ortam.simdi = __import__("datetime").datetime.now
arka = hizmet.AsistanArka(ortam)
arka.disarida_kapan = False
arka.d = dict(arka.d, arka_uc="kapali", sesli_yanit=False)
motor = QQmlApplicationEngine()
motor.warnings.connect(lambda l: uyarilar.extend(w.toString() for w in l))
motor.addImportPath(hizmet.angora_qml_dizini())
motor.rootContext().setContextProperty("Sistem", sistem)
motor.rootContext().setContextProperty("Asistan", arka)
motor.load(QUrl.fromLocalFile(os.path.join(hizmet.qml_dizini(), "AsistanPencereDuz.qml")))
pencere = motor.rootObjects()[0]
pencere.setColor("#5B6B7F" if kip == "koyu" else "#DCE6F2")


def bekle(sn=0.5):
    son = time.monotonic() + sn
    while time.monotonic() < son or arka._durum != "bos":
        uyg.processEvents()
        time.sleep(0.005)


def tus(k):
    kipler = Qt.ShiftModifier if k == Qt.Key_Backtab else Qt.NoModifier
    for tur in (QEvent.KeyPress, QEvent.KeyRelease):
        uyg.sendEvent(pencere, QKeyEvent(tur, k, kipler, " " if k == Qt.Key_Space else ""))


def sor(s):
    arka.gonder(s)
    bekle(0.8)


def kaydet(ad):
    bekle()
    pencere.grabWindow().save(os.path.join(cikti, f"topla-{kip}-{ad}.png"))
    print(ad, pencere.width(), "x", pencere.height())


arka.goster()
sor("masaüstümü topla")
kaydet("plan")
# Klavye: yazı alanından Shift+Tab ile kartın içine; Enter açar, sonraki denetim liste, Boşluk satırı çıkarır
odaklar = []
for _ in range(24):
    tus(Qt.Key_Backtab)
    bekle(0.02)
    o = pencere.activeFocusItem()
    odaklar.append(o.property("yazi") or "?" if o else "")
    if o and o.y() == 0 and o.parentItem() and str(o.parentItem().property("adet")) == "14":
        tus(Qt.Key_Return)
        bekle(0.3)
        tus(Qt.Key_Tab)
        tus(Qt.Key_Down)
        tus(Qt.Key_Space)
        break
print("odak sırası:", odaklar, "çıkarılan:", arka.y.plan_cikan(arka._plan))
klavye_oldu = len(arka.y.plan_cikan(arka._plan)) == 1
kaydet("secim")
sor("uygula")
kaydet("sonuc")
with open(os.path.join(masa, "Belgeler", "bütçe 2026.xlsx"), "w") as f:
    f.write("sonradan düzenlendi")
open(os.path.join(masa, "yedek.zip"), "w").close()
kart = next(k for m in reversed(arka._konusma) for k in m["kartlar"] if k["tur"] == "islem")
arka.geriAl(kart["id"])
kaydet("geri")
arka.yeniKonusma()
sor("son işlemler")
kaydet("islemler")
del motor
arka.kapanis()
subprocess.run(["rm", "-rf", "--", ev])
uyarilar = [u for u in uyarilar if "Cannot open" not in u]
print("QML uyarıları:", len(uyarilar), *uyarilar[:20], sep="\n  ")
sys.exit(1 if uyarilar or not klavye_oldu else 0)
