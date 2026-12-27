"""Mağaza: yapımcısının deposundan kurulan uygulamalar (Claude)."""
import os
import re

import pytest

from angora import resmi

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def test_arama_ve_kategori():
    for s in ("claude", "Cla", "ANTHROPIC"):
        assert [u["id"] for u in resmi.ara(s)] == ["com.anthropic.Claude"], s
    assert [u["id"] for u in resmi.ara("GEMINI")] == ["web:gemini"]
    assert {"chatgpt", "com.anthropic.Claude", "web:copilot"} <= {u["id"] for u in resmi.ara("yapay")}
    assert resmi.ara("firefox") == [] and resmi.ara("c") == []
    assert resmi.kategoride("Development") and not resmi.kategoride("Game")


def test_flathub_ile_yinelenmez():
    l = resmi.one_al(resmi.hepsi(), [{"id": "com.anthropic.Claude"}, {"id": "org.x.Y"}])
    kimlikler = [u["id"] for u in l]
    assert kimlikler.count("com.anthropic.Claude") == 1 and kimlikler[-1] == "org.x.Y"


def test_her_uygulamanin_simgesi_ve_yonetici_kaydi_var():
    with open(os.path.join(KOK, "bin", "angora-yonetici"), encoding="utf-8") as f:
        y = f.read()
    izinli = re.findall(r"^      ([a-z0-9-]+)\)$", y[y.index("  resmi-kur)"):y.index("  flatpak-kur)")], re.M)
    for k, u in resmi.UYGULAMALAR.items():
        assert resmi.ozet(k)["simge"].startswith("file://")
        assert u["paket"] in izinli
    assert sorted(izinli) == sorted(u["paket"] for u in resmi.UYGULAMALAR.values())


def test_kurulu_paketten_sorulur():
    assert resmi.kurulu(lambda k, zaman=0: (0, "installed")) == set(resmi.UYGULAMALAR)
    assert resmi.kurulu(lambda k, zaman=0: (0, "config-files")) == set()
    assert resmi.kurulu(lambda k, zaman=0: (1, "no packages found")) == set()


def test_kisayol_kullanicininki_once(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    assert resmi.kisayol("com.anthropic.Claude") == "/usr/share/applications/com.anthropic.Claude.desktop"
    d = tmp_path / "applications"
    d.mkdir()
    (d / "com.anthropic.Claude.desktop").write_text("[Desktop Entry]")
    assert resmi.kisayol("com.anthropic.Claude") == str(d / "com.anthropic.Claude.desktop")


def test_web_ayrintisi():
    h = resmi.web_bul("web:gemini")
    assert h and resmi.web_ayrinti(h)["site"] == "https://gemini.google.com/app"
    assert resmi.web_bul("web:yok") is None and resmi.web_bul("org.x.Y") is None


def test_flathub_gorselleri_iki_bicimde_de_okunur():
    pytest.importorskip("PySide6")
    from angora.magaza_arka import _gorseller
    yeni = {"screenshots": [{"sizes": [{"width": "112", "src": "https://d/112.png"}, {"width": "1248", "src": "https://d/1248.png"}]}]}
    eski = {"screenshots": [{"sizes": {"624x351": "https://d/624.png", "1248x702": "https://d/1248.png"}}]}
    assert _gorseller(yeni) == _gorseller(eski) == ["https://d/1248.png"]
    assert _gorseller({"screenshots": [{"sizes": []}, {"sizes": None}]}) == [] and _gorseller({}) == []
