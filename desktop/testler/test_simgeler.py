"""Uygulama simgeleri: açık/koyu takımın bütünlüğü, kurulum betikleri ve image://simge'nin sürüm seçimi."""
import importlib.util
import os
import re
import xml.etree.ElementTree as ET

import pytest

from angora import yollar

MASAUSTU = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
_b = importlib.util.spec_from_file_location("simge_uret", os.path.join(MASAUSTU, "simgeler", "uret.py"))
uret = importlib.util.module_from_spec(_b)
_b.loader.exec_module(uret)
ADLAR = sorted(uret.SIMGELER)


def oku(*yol):
    with open(os.path.join(MASAUSTU, *yol), encoding="utf-8") as f:
        return f.read()


@pytest.mark.parametrize("ad", ADLAR)
def test_dosyalar_guncel_ve_cizilebilir(ad):
    metinler = []
    for koyu in (False, True):
        svg = uret.ciz(ad, koyu)
        assert oku(uret.dosya_yolu(ad, koyu)) == svg, "uret.py değişmiş: python3 desktop/simgeler/uret.py"
        ET.fromstring(svg)
        # Qt'nin SVG çizicisi bunları çizmez
        assert not re.search(r"clipPath|clip-path|feOffset|feDropShadow", svg)
        kimlikler = re.findall(r'\bid="([^"]+)"', svg)
        assert len(kimlikler) == len(set(kimlikler))
        assert set(re.findall(r"url\(#([^)]+)\)", svg)) <= set(kimlikler)
        metinler.append(svg)
    assert metinler[0] != metinler[1]
    assert uret.KOMUR[0] in metinler[1]


def test_her_simgenin_iki_surumu_var():
    acik = set(os.listdir(os.path.join(MASAUSTU, "simgeler", "scalable", "apps")))
    koyu = set(os.listdir(os.path.join(MASAUSTU, "simgeler", "koyu")))
    assert koyu == acik | {"uygulama.svg"} == {a + ".svg" for a in ADLAR}
    kullanilan = set(re.findall(r'^uyg \S+ "[^"]*" "[^"]*" "(angora-[a-z]+)"', oku("kur.sh"), re.M))
    assert kullanilan and kullanilan <= set(ADLAR)


def test_kurulum_koyu_surumu_kopyalar():
    assert 'simgeler/koyu/*.svg "$R/usr/share/angora/koyu/"' in oku("kur.sh")
    mobil = os.path.join(MASAUSTU, "..", "distro", "mobil", "kabuk-kur.sh")
    if os.path.isfile(mobil):
        assert re.search(r"for d in [^;]*\bkoyu\b", oku(mobil))


def test_asistan_simgesi_takimdan_kurulur():
    betik = oku("asistan", "kur.sh")
    for d in ("scalable/apps", "koyu"):
        assert f"simgeler/{d}/angora-asistan.svg" in betik


def test_terminal_angora_simgesini_alir(tmp_path, monkeypatch):
    from angora import araclar
    monkeypatch.setenv("HOME", str(tmp_path / "ev"))
    metin = "[Desktop Entry]\nType=Application\nName=Console\nIcon=org.gnome.Console\nExec=kgx\n"
    sistem = tmp_path / "org.gnome.Console.desktop"
    sistem.write_text(metin, encoding="utf-8")
    assert araclar.masaustu_oku(str(sistem))["simge"] == "angora-terminal"
    # Kullanıcı kendi kopyasında simge seçtiyse onunki geçerlidir
    kendi = tmp_path / "ev" / ".local" / "share" / "applications" / "org.gnome.Console.desktop"
    kendi.parent.mkdir(parents=True)
    kendi.write_text(metin, encoding="utf-8")
    assert araclar.masaustu_oku(str(kendi))["simge"] == "org.gnome.Console"
    assert set(araclar.SIMGELER.values()) <= set(ADLAR)


def test_koyu_simge_yalniz_kendi_simgelerimiz():
    assert yollar.koyu_simge("angora-ayarlar").endswith("koyu/angora-ayarlar.svg")
    for ad in ("firefox-esr", "angora-yok", "/usr/share/icons/hicolor/scalable/apps/angora-ayarlar.svg", "angora-/../x"):
        assert yollar.koyu_simge(ad) == ""


def test_simge_adresleri_temadan_gecer():
    """Elle yazılmış image://simge adresi tema değişimini izlemez: hepsi Tema.simgeAdresi'nden geçmeli."""
    for kok, _, dosyalar in os.walk(MASAUSTU):
        for d in dosyalar:
            if d.endswith(".qml") and d != "Tema.qml":
                assert "image://simge" not in oku(kok, d), os.path.join(kok, d)


def test_saglayici_koyu_surumu_verir():
    pytest.importorskip("PySide6.QtQuick")
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    from PySide6.QtCore import QSize
    from PySide6.QtGui import QGuiApplication, QIcon
    uyg = QGuiApplication.instance() or QGuiApplication([])
    from angora.servis import SimgeSaglayici
    QIcon.setFallbackSearchPaths(yollar.simge_dizinleri())
    s = SimgeSaglayici()

    def zemin(kimlik):   # simgenin üst orta zemini
        return s.requestImage(kimlik, None, QSize(128, 128)).pixelColor(64, 17).lightnessF()
    for ek in ("", "?plaka"):
        assert zemin("angora-takvim" + ek) > 0.8
    assert zemin("angora-takvim?koyu") < 0.4
    assert zemin("angora-takvim?plaka&koyu") < 0.4
    assert zemin("yok-boyle-simge?koyu") < 0.4 < zemin("yok-boyle-simge")
    del uyg


def test_koyu_gorunumde_ucuncu_taraf_plakasi_koyulasir():
    """Koyu modda Chrome, Spotify gibi uygulamaların plakası beyaz kalmaz; siyah simge kömürde kaybolmaz."""
    pytest.importorskip("PySide6.QtQuick")
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    from PySide6.QtCore import QRect, Qt
    from PySide6.QtGui import QColor, QGuiApplication, QImage, QPainter
    uyg = QGuiApplication.instance() or QGuiApplication([])
    from angora.servis import plakaya_oturt

    def simge(zemin, sekil):
        g = QImage(128, 128, QImage.Format_ARGB32_Premultiplied)
        g.fill(QColor(zemin) if zemin else Qt.transparent)
        p = QPainter(g)
        p.setBrush(QColor(sekil)); p.setPen(Qt.NoPen)
        p.drawEllipse(QRect(24, 24, 80, 80))
        p.end()
        return g

    def bak(g, koyu):
        s = plakaya_oturt(g, 128, koyu)
        return s.pixelColor(64, 17), s.pixelColor(64, 64)
    zemin, orta = bak(simge(None, "#1DB954"), False)
    assert zemin.lightnessF() > 0.8
    zemin, orta = bak(simge(None, "#1DB954"), True)
    assert zemin.lightnessF() < 0.3 and orta.name() == "#1db954"
    zemin, orta = bak(simge(None, "#202020"), True)      # siyah simge açılır
    assert zemin.lightnessF() < 0.3 and orta.lightnessF() > 0.7
    zemin, orta = bak(simge("#FFFFFF", "#111111"), True)     # beyaz kare zemin koyulaşır
    assert zemin.lightnessF() < 0.3 and orta.lightnessF() > 0.7
    zemin, orta = bak(simge("#D97757", "#FFFFFF"), True)     # renkli kare zemine dokunulmaz
    assert zemin.name() == "#d97757"
    del uyg


def test_koyu_adres_plakali_her_simgeye_eklenir():
    assert "(plakali || /(^|\\|)angora-" in oku("qml", "Angora", "Tema.qml")


def test_yeni_kurulan_uygulamanin_simgesi_dosyadan_bulunur(tmp_path):
    from angora import yollar
    for b in ("32x32", "256x256@2"):
        d = tmp_path / "icons/hicolor" / b / "apps"
        d.mkdir(parents=True)
        (d / "ornek.png").write_bytes(b"x")
    assert yollar.yeni_simge("ornek", [str(tmp_path)]).endswith("256x256@2/apps/ornek.png")
    assert yollar.yeni_simge("yok", [str(tmp_path)]) == "" and yollar.yeni_simge("../ornek", [str(tmp_path)]) == ""
