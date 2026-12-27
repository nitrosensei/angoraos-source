#!/usr/bin/env python3
"""Önceden çizilmiş Memoji resimlerini üretir (bkz. hazir_uret.qml). Masaüstü oturumunda (3B düzgün çizen GPU ya da
llvmpipe) bir kez çalıştırılır; çıktı desktop/memoji3b/hazir ve desktop/memoji3b/secenek altına konur.
    python3 desktop/memoji3b/hazir_uret.py desktop/memoji3b"""
import os
import sys

from PySide6.QtCore import Property, QObject, QUrl, Slot
from PySide6.QtGui import QGuiApplication, QImage
from PySide6.QtQml import QQmlApplicationEngine

BURA = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(BURA, ".."))           # desktop/angora (geliştirme) ya da kurulu angora paketi


class Uret(QObject):
    yalnizListe = Property(bool, lambda s: "--liste" in sys.argv, constant=True)   # yalnız hazir/hazir.json

    @Slot(str, str)
    def yaz(self, yol, metin):
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        with open(yol, "w", encoding="utf-8") as f:
            f.write(metin + "\n")

    @Slot(QImage, str)
    def kaydet(self, resim, yol):
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        resim.convertToFormat(QImage.Format.Format_ARGB32).save(yol, "PNG")


def main():
    argl = [a for a in sys.argv[1:] if not a.startswith("--")]
    cikti = os.path.abspath(argl[0] if argl else BURA)
    app = QGuiApplication(sys.argv[:1] + [cikti])
    import angora.memoji3b  # noqa: F401 — Angora.Memoji3B (MemojiAg)
    os.environ.setdefault("ANGORA_MEMOJI_KALITE", "yuksek")
    e = QQmlApplicationEngine()
    for d in (os.path.join(BURA, "..", "qml"), "/usr/share/angora/qml"):
        if os.path.isdir(d):
            e.addImportPath(d)
            break
    u = Uret()
    e.rootContext().setContextProperty("Uret", u)
    e.load(QUrl.fromLocalFile(os.path.join(BURA, "hazir_uret.qml")))
    if not e.rootObjects():
        sys.exit(1)
    sys.exit(app.exec())


if __name__ == "__main__":
    main()
