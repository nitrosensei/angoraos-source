"""Chromium ailesinin pencere görünümü (angora-uygulama-uyum: chromium_uydur, tarayici)."""
import json
import os

import pytest
from test_fan import betik


@pytest.fixture
def uyum(tmp_path, monkeypatch):
    m = betik("angora-uygulama-uyum")
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setattr(m, "_chrome_renk", lambda: 0)
    return m


def profil(ev, ayar, isaret=True, dizin=".config/google-chrome"):
    d = ev / dizin
    (d / "Default").mkdir(parents=True)
    (d / "Default/Preferences").write_text(json.dumps(ayar), encoding="utf-8")
    if isaret:
        (d / ".angora-gorunum").touch()
    return d


def oku(d):
    a = json.loads((d / "Default/Preferences").read_text(encoding="utf-8"))
    return a["extensions"]["theme"].get("system_theme"), a["browser"].get("custom_chrome_frame")


def test_esitleme_ezdi(uyum, tmp_path):
    """Google eşitlemesi GTK temasını ezdi: çerçeveyi AngoraOS çizer, kullanıcının teması değişmez."""
    d = profil(tmp_path, {"extensions": {"theme": {"id": "", "system_theme": 0}},
                          "browser": {"custom_chrome_frame": True, "theme": {"saved_local_theme": "x"}}})
    uyum.chromium_uydur(str(d))
    assert oku(d) == (0, False)
    once = (d / "Default/Preferences").stat().st_mtime_ns
    uyum.chromium_uydur(str(d))                                  # ikinci kez: dosya yeniden yazılmaz
    assert (d / "Default/Preferences").stat().st_mtime_ns == once


def test_gtk_secili(uyum, tmp_path):
    """Kullanıcı GTK'yı seçti (saved_local_theme kalıntısı dursa da): sekmeler başlık çubuğunda."""
    d = profil(tmp_path, {"extensions": {"theme": {"system_theme": 1}},
                          "browser": {"custom_chrome_frame": False, "theme": {"saved_local_theme": "x"}}})
    uyum.chromium_uydur(str(d))
    assert oku(d) == (1, True)


def test_kullanici_secimi_korunur(uyum, tmp_path):
    d = profil(tmp_path, {"extensions": {"theme": {"system_theme": 0}}, "browser": {}})      # "Klasik"
    uyum.chromium_uydur(str(d))
    assert oku(d) == (0, None)


def test_eklenti_temasi(uyum, tmp_path):
    """Mağazadan tema kuruluysa (id dolu) eşitleme ezmesi sayılmaz."""
    d = profil(tmp_path, {"extensions": {"theme": {"id": "abc", "system_theme": 0}},
                          "browser": {"theme": {"saved_local_theme": "x"}}})
    uyum.chromium_uydur(str(d))
    assert oku(d) == (0, None)


def test_acik_tarayiciya_dokunulmaz(uyum, tmp_path):
    ayar = {"extensions": {"theme": {"system_theme": 0}}, "browser": {"theme": {"saved_local_theme": "x"}}}
    d = profil(tmp_path, ayar)
    (d / "SingletonLock").touch()
    uyum.chromium_uydur(str(d))
    assert json.loads((d / "Default/Preferences").read_text(encoding="utf-8")) == ayar


def test_tarayici_komutu(uyum, tmp_path, monkeypatch):
    """Yüklü ama açılmamış Flatpak tarayıcı hazırlanır; bir profilin bozuk ayarı diğerini engellemez."""
    os.makedirs(tmp_path / ".local/share/flatpak/app/com.vivaldi.Vivaldi")
    bozuk = tmp_path / ".config/google-chrome/Default"
    bozuk.mkdir(parents=True)
    (bozuk / "Preferences").write_text("[1]")
    uyum.tarayici()
    assert oku(tmp_path / ".var/app/com.vivaldi.Vivaldi/config/vivaldi") == (1, True)
    assert not (tmp_path / ".var/app/org.chromium.Chromium").exists()
