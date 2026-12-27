"""angora/kalem_arka.py: geometri, silgi isabeti, geri al / yinele, sayfalar, dışa aktarma.
Çalıştır (depo kökünden): python -m pytest desktop/testler"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

import pytest  # noqa: E402
from PySide6.QtCore import QRectF  # noqa: E402
from PySide6.QtGui import QGuiApplication  # noqa: E402

from angora import kalem_arka as ka  # noqa: E402


@pytest.fixture(scope="module", autouse=True)
def uygulama():
    return QGuiApplication.instance() or QGuiApplication([])


def _arka():
    return ka.KalemArka()


def _say(a):
    return a.nesneler.rowCount()


# ── Geometri ───────────────────────────────────────────────────
def test_seyrelt_yakin_noktalari_atar_uclari_tutar():
    l = [0, 0, 0.1, 0.1, 0.2, 0, 5, 5, 5.1, 5, 10, 10]
    s = ka.seyrelt(l)
    assert s[:2] == [0.0, 0.0] and s[-2:] == [10.0, 10.0]
    assert [5.0, 5.0] == s[2:4] and len(s) == 6
    assert ka.seyrelt([3, 4]) == [3.0, 4.0]
    assert ka.seyrelt([1, 2, 3]) == [1.0, 2.0]          # tek sayıda değer: son yarım nokta atılır


def test_sekil_noktalari():
    assert ka.sekil_noktalari("cizgi", 0, 0, 10, 0) == [0, 0, 10, 0]
    d = ka.sekil_noktalari("dikdortgen", 0, 0, 10, 20)
    assert d[:2] == d[-2:] and len(d) == 10
    e = ka.sekil_noktalari("elips", 0, 0, 100, 50)
    assert len(e) == (ka.ELIPS_ADIM + 1) * 2
    assert e[0] == pytest.approx(100) and e[1] == pytest.approx(25)
    o = ka.sekil_noktalari("ok", 0, 0, 100, 0, 4)
    assert o[2:4] == [100, 0] and o[6:8] == [100, 0]
    assert o[4] < 100 and o[8] < 100 and o[5] * o[9] < 0   # iki kanat ucun gerisinde, iki yanda
    assert ka.sekil_noktalari("bilinmeyen", 0, 0, 1, 1) == []


def test_silgi_isabeti():
    cizgi = {"tur": "kalem", "kalinlik": 6, "noktalar": [0, 0, 100, 0]}
    assert ka.vurulur_mu(cizgi, 50, 5, 3)          # 5 <= 3 + 3
    assert not ka.vurulur_mu(cizgi, 50, 10, 3)
    assert not ka.vurulur_mu(cizgi, 300, 0, 10)
    nokta = {"tur": "kalem", "kalinlik": 4, "noktalar": [10, 10]}
    assert ka.vurulur_mu(nokta, 12, 10, 1)
    metin = {"tur": "metin", "x": 0, "y": 0, "boyut": 20, "metin": "Merhaba"}
    assert ka.vurulur_mu(metin, 30, 10, 1) and not ka.vurulur_mu(metin, 500, 10, 1)


def test_renk_dogrula():
    assert ka.renk_dogrula("#ff3b30") == "#ff3b30"
    assert ka.renk_dogrula("kesinlikle-renk-degil") == "#FF3B30"


# ── Model, geri al / yinele ────────────────────────────────────
def test_ekle_geri_al_yinele():
    a = _arka()
    assert a.bos
    a.cizgiEkle("kalem", "#000000", 4, 1, [0, 0, 10, 10, 20, 20])
    a.sekilEkle("dikdortgen", "#ff0000", 4, 0, 0, 50, 50)
    a.metinEkle("#ffffff", 30, 5, 5, "  Soru 1  ")
    assert _say(a) == 3 and not a.bos and a.geriVar and not a.yineleVar
    a.geriAl()
    assert _say(a) == 2 and a.yineleVar
    a.yinele()
    assert _say(a) == 3
    a.geriAl(); a.geriAl()
    a.cizgiEkle("kalem", "#000000", 4, 1, [1, 1, 2, 2])     # yeni iş yineleme geçmişini siler
    assert not a.yineleVar and _say(a) == 2


def test_gecersiz_girdiler_yok_sayilir():
    a = _arka()
    a.cizgiEkle("silgi", "#000", 4, 1, [0, 0, 5, 5])
    a.cizgiEkle("kalem", "#000", 4, 1, [])
    a.sekilEkle("dikdortgen", "#000", 4, 10, 10, 11, 11)     # tıklama: şekil değil
    a.metinEkle("#000", 30, 0, 0, "   ")
    assert _say(a) == 0 and not a.geriVar


def test_silgi_surukleme_tek_adimda_geri_alinir_ve_sira_korunur():
    a = _arka()
    for i in range(5):
        a.cizgiEkle("kalem", "#000", 4, 1, [0, i * 100, 100, i * 100])
    once = [a.nesneler._l[i]["noktalar"][1] for i in range(5)]
    a.silmeBasla()
    a.silNokta(50, 300, 5)      # 4. çizgi (konum 3)
    a.silNokta(50, 100, 5)      # 2. çizgi (konum 1)
    a.silNokta(50, 0, 5)        # 1. çizgi (konum 0)
    a.silmeBitir()
    assert _say(a) == 2
    a.geriAl()
    assert [a.nesneler._l[i]["noktalar"][1] for i in range(5)] == once
    a.yinele()
    assert _say(a) == 2
    a.silNokta(50, 200, 5)      # sürüklemesiz tek dokunuş da geri alınabilir
    assert _say(a) == 1
    a.geriAl()
    assert _say(a) == 2


def test_temizle_ve_zemin_geri_alinir():
    a = _arka()
    a.cizgiEkle("kalem", "#000", 4, 1, [0, 0, 5, 5])
    a.zeminAyarla("kara")
    assert a.zemin == "kara"
    a.temizle()
    assert _say(a) == 0
    a.geriAl()
    assert _say(a) == 1
    a.geriAl()
    assert a.zemin == "ekran"
    a.zeminAyarla("olmayan-zemin")
    assert a.zemin == "ekran"


def test_sayfalar_kendi_nesnelerini_ve_gecmisini_tutar():
    a = _arka()
    a.cizgiEkle("kalem", "#000", 4, 1, [0, 0, 5, 5])
    a.sayfaEkle("beyaz")
    assert a.sayfa == 1 and a.sayfaSayisi == 2 and a.zemin == "beyaz" and _say(a) == 0 and not a.geriVar
    a.cizgiEkle("kalem", "#000", 4, 1, [0, 0, 5, 5])
    a.cizgiEkle("kalem", "#000", 4, 1, [0, 0, 6, 6])
    a.sayfaSec(0)
    assert _say(a) == 1 and a.zemin == "ekran"
    a.sayfaSec(1)
    assert _say(a) == 2
    assert a.sayfaZeminleri == ["ekran", "beyaz"]
    a.sayfaSil(1)
    assert a.sayfaSayisi == 1 and a.sayfa == 0 and _say(a) == 1
    a.sayfaSil(0)                       # son sayfa silinmez, boşaltılır
    assert a.sayfaSayisi == 1 and _say(a) == 0 and a.bos


def test_sayfa_siniri():
    a = _arka()
    hatalar = []
    a.hata.connect(hatalar.append)
    for _ in range(ka.EN_COK_SAYFA + 3):
        a.sayfaEkle("beyaz")
    assert a.sayfaSayisi == ka.EN_COK_SAYFA and hatalar


def test_model_rolleri():
    a = _arka()
    a.cizgiEkle("fosforlu", "#ffcc00", 30, 0.38, [5, 5])       # tek nokta: çizilebilir kısa çizgi olur
    m = a.nesneler
    i = m.index(0, 0)
    roller = {v.data().decode(): k for k, v in m.roleNames().items()}
    assert m.data(i, roller["tur"]) == "fosforlu"
    assert len(m.data(i, roller["yol"])) == 2
    assert m.data(i, roller["saydamlik"]) == pytest.approx(0.38)
    a.metinEkle("#fff", 30, 12, 34, "Merhaba")
    j = m.index(1, 0)
    assert (m.data(j, roller["konumX"]), m.data(j, roller["konumY"])) == (12.0, 34.0)


# ── Dışa aktarma ───────────────────────────────────────────────
def test_sayfa_resmi_ve_pdf(tmp_path):
    s = ka.yeni_sayfa("kara")
    s["nesneler"].append({"tur": "kalem", "renk": "#ffffff", "kalinlik": 8, "saydamlik": 1.0, "noktalar": [0, 50, 200, 50]})
    s["nesneler"].append({"tur": "metin", "renk": "#ffcc00", "boyut": 20, "x": 10, "y": 60, "metin": "a\nb"})
    alan = QRectF(0, 0, 200, 100)
    r = ka.sayfa_resmi(s, alan, 2.0)
    assert (r.width(), r.height()) == (400, 200)
    assert r.pixelColor(5, 5).name() == "#1f3a2e"           # kara tahta zemini
    assert r.pixelColor(200, 100).name() == "#ffffff"       # çizgi (2x ölçek)
    bos = ka.sayfa_resmi(ka.yeni_sayfa("ekran"), alan)
    assert bos.pixelColor(10, 10).alpha() == 0              # ekran zemini saydam
    yol = str(tmp_path / "k.pdf")
    ka.pdf_yaz(yol, [s, ka.yeni_sayfa("ekran"), ka.yeni_sayfa("kareli")], alan)
    with open(yol, "rb") as f:
        veri = f.read()
    assert veri.startswith(b"%PDF") and veri.count(b"/Type /Page\n") + veri.count(b"/Type /Page ") + veri.count(b"/Type/Page") >= 1
