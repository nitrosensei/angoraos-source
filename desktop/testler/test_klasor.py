"""Uygulamalar ekranı: sıralama ve klasörler (kabuk/klasor.js, Qt'nin kendi JS motorunda)."""
import json
import os

import pytest

pytest.importorskip("PySide6.QtQml")
from PySide6.QtCore import QCoreApplication  # noqa: E402
from PySide6.QtQml import QJSEngine  # noqa: E402

YOL = os.path.join(os.path.dirname(__file__), "..", "kabuk", "klasor.js")
UYG = [{"id": x, "ad": x.upper()} for x in "abcd"]


@pytest.fixture(scope="module")
def js():
    app = QCoreApplication.instance() or QCoreApplication([])
    m = QJSEngine()
    with open(YOL, encoding="utf-8") as f:
        assert not m.evaluate(f.read().replace(".pragma library", "")).isError()

    def cagir(ad, *a):
        s = m.evaluate("JSON.stringify(%s(%s))" % (ad, ",".join(json.dumps(x) for x in a)))
        assert not s.isError(), s.toString()
        return json.loads(s.toString())
    cagir.tut = (app, m)
    return cagir


def kimlikler(l):
    return [x["id"] for x in l]


def test_sira_ve_klasor(js):
    kl = {"klasor:1": {"ad": "K", "uygulamalar": ["a", "c"]}}
    l = js("izgara", UYG, ["d", "klasor:1"], kl)
    assert kimlikler(l) == ["d", "klasor:1", "b"]
    assert kimlikler(l[1]["uygulamalar"]) == ["a", "c"]


def test_kaldirilan_uygulama_kaybettirmez(js):
    kl = {"klasor:1": {"ad": "K", "uygulamalar": ["a", "yok"]}}
    assert kimlikler(js("izgara", UYG, [], kl)) == ["a", "b", "c", "d"]


def test_iki_uygulamadan_klasor(js):
    s = js("birlestir", list("abcd"), {}, "d", "b", "klasor:1", "Araçlar")
    assert s == {"sira": ["a", "klasor:1", "c"], "klasorler": {"klasor:1": {"ad": "Araçlar", "uygulamalar": ["b", "d"]}}}
    s = js("birlestir", s["sira"], s["klasorler"], "a", "klasor:1", "klasor:2", "")
    assert s["sira"] == ["klasor:1", "c"] and s["klasorler"]["klasor:1"]["uygulamalar"] == ["b", "d", "a"]


def test_klasor_klasore_girmez(js):
    kl = {"k1": {"ad": "", "uygulamalar": ["a", "b"]}, "k2": {"ad": "", "uygulamalar": ["c", "d"]}}
    assert js("birlestir", ["k1", "k2"], kl, "k1", "k2", "x", "") == {"sira": ["k1", "k2"], "klasorler": kl}


def test_cikarinca_tek_kalan_dagilir(js):
    kl = {"k1": {"ad": "K", "uygulamalar": ["a", "b"]}}
    assert js("birak", ["c", "k1", "d"], kl, "a", 0) == {"sira": ["a", "c", "b", "d"], "klasorler": {}}


def test_tasi_ve_dagit(js):
    assert js("birak", list("abcd"), {}, "a", 2)["sira"] == ["b", "c", "a", "d"]
    kl = {"k1": {"ad": "K", "uygulamalar": ["a", "b"]}}
    assert js("dagit", ["c", "k1", "d"], kl, "k1") == {"sira": ["c", "a", "b", "d"], "klasorler": {}}
