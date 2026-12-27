"""Dock tıklaması: hangi pencere öne gelir, küçültülmüşler küçük kalır."""
import pytest

pytest.importorskip("PySide6.QtCore")
from angora import servis  # noqa: E402


class Sahte:
    """Sistem'in yalnız bu iş için gereken yüzü (kabuk ve D-Bus kurulmadan)."""
    _phoc = None
    _odak_sirala = servis.Sistem._odak_sirala

    def __init__(self, pencereler, sira=()):
        self._pencereler, self._odak_sirasi, self.yapilan = pencereler, list(sira), []

    def uygulamaPencereleri(self, kimlik):
        return self._pencereler

    def pencereIslem(self, k, ne):
        self.yapilan.append((ne, k))

    def _betik_calistir(self, metin, ad, kalici=False):
        self.yapilan.append(metin.split("\n")[1].split(", y =")[0])

    def baslat(self, k):
        self.yapilan.append(("baslat", k))


def p(k, kucuk=False, etkin=False):
    return {"id": k, "kucuk": kucuk, "etkin": etkin}


def tikla(s):
    servis.Sistem.uygulamaOneGetir(s, "firefox", True)
    return s.yapilan


def test_kucultulmusler_kucuk_kalir():
    assert tikla(Sahte([p("a", kucuk=True), p("b"), p("c")], ["a", "c", "b"])) == ['var acik = ["b", "c"], hedef = "c"']


def test_hepsi_kucukse_yalniz_son_kullanilan():
    assert tikla(Sahte([p("a", True), p("b", True)], ["a", "b"])) == ['var acik = [], hedef = "a"']


def test_ekrandaki_tek_etkin_pencere_kuculur():
    assert tikla(Sahte([p("a", True), p("b", etkin=True)])) == [("kucult", "b")]


def test_pencere_yoksa_baslar():
    assert tikla(Sahte([])) == [("baslat", "firefox")]


def test_odak_sirasi():
    s = Sahte([p("a"), p("b", etkin=True)], ["a", "kapanan", "b"])
    s._odak_sirala()
    assert s._odak_sirasi == ["b", "a"]
