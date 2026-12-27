"""Büyütülmüş Angora penceresinin kenarında duvar kâğıdı sızmaz (1 piksellik boşluk görünüyordu)."""
import os
import re

MASAUSTU = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def test_buyutulmus_pencerede_kenar_cizgisi_yok():
    with open(os.path.join(MASAUSTU, "qml", "Angora", "Pencere.qml"), encoding="utf-8") as f:
        govde = f.read().split("id: govde", 1)[1][:900]
    assert re.search(r"border\.width: p\.buyuk \? 0 : 1", govde)
    assert "antialiasing: !p.buyuk" in govde
