#!/usr/bin/env python3
# Açılış ekranının bozulma (glitch) parçalarını logo.png'den üretir. Bir kez çalıştırılır, çıktılar depoya girer.
# Kullanım: python3 uret.py  (PySide6 gerekir; görüntü sunucusu gerekmez)
# Her yön (0/90/270 derece, saat yönünde) için: logo, 8 yatay şerit, kırmızı ve camgöbeği renk kopyası.
# Şeritler kullanıcının gördüğü yönde yataydır; döndürülmüş ekranda da yatay görünür.
import os, sys
from PySide6.QtGui import QGuiApplication, QImage, QPainter, QColor, QTransform
from PySide6.QtCore import Qt
a = QGuiApplication(sys.argv[:1] + ["-platform", "offscreen"])
BU = os.path.dirname(os.path.abspath(__file__))
logo = QImage(os.path.join(BU, "logo.png")).convertToFormat(QImage.Format_ARGB32)
SERIT = 8

def renkli(img, renk):
    o = QImage(img.size(), QImage.Format_ARGB32); o.fill(Qt.transparent)
    p = QPainter(o); p.drawImage(0, 0, img)
    p.setCompositionMode(QPainter.CompositionMode_SourceIn); p.fillRect(o.rect(), QColor(renk)); p.end()
    return o

def kaydet(img, ad, d):
    img.transformed(QTransform().rotate(d)).save(os.path.join(BU, f"{ad}-{d}.png"))

for d in (0, 90, 270):
    kaydet(logo, "logo", d)
    kaydet(renkli(logo, "#ff2a4d"), "kirmizi", d)
    kaydet(renkli(logo, "#2af0ff"), "camgobegi", d)
    h = logo.height() // SERIT
    for i in range(SERIT):
        kaydet(logo.copy(0, i * h, logo.width(), h if i < SERIT - 1 else logo.height() - i * h), f"serit{i}", d)
for ad, renk in (("blok-beyaz", "#ffffff"), ("blok-kirmizi", "#ff2a4d"), ("blok-camgobegi", "#2af0ff")):
    b = QImage(8, 8, QImage.Format_ARGB32); b.fill(QColor(renk)); b.save(os.path.join(BU, ad + ".png"))
print("tamam")
