"""Fan denetimi: elle hız ayrıştırma, sınırlar ve sahte hwmon üzerinde yazma (angora-performans, performans_donanim)."""
import importlib.machinery
import importlib.util
import os

import pytest

from angora import performans_donanim as pd

BIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin")


def betik(ad):
    y = importlib.machinery.SourceFileLoader(ad.replace("-", "_"), os.path.join(BIN, ad))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader(y.name, y))
    y.exec_module(m)
    return m


@pytest.fixture
def kok(tmp_path):
    h = tmp_path / "sys/class/hwmon/hwmon3"
    h.mkdir(parents=True)
    (h / "name").write_text("acer\n")
    for i in (1, 2):
        (h / f"pwm{i}_enable").write_text("2\n")
        (h / f"pwm{i}").write_text("99\n")
    return tmp_path


def test_fan_elle():
    f = betik("angora-performans").fan_elle
    assert f("elle:45") == 45
    assert f("elle:5") == pd.FAN_ELLE_EN_AZ
    assert f("elle:200") == 100
    for kotu in ("otomatik", "maks", "elle:", "elle:-5", "elle:4.5", "elle:1000", None):
        assert f(kotu) is None


def test_fan_yuzdesi_ve_kipi(kok):
    h = kok / "sys/class/hwmon/hwmon3"
    assert pd.fan_kipi(str(kok)) == "otomatik"
    assert pd.fan_yuzdesi(str(kok)) == 39
    (h / "pwm2").write_text("255")
    assert pd.fan_yuzdesi(str(kok)) == 100
    for i in (1, 2):
        (h / f"pwm{i}_enable").write_text("1")
    assert pd.fan_kipi(str(kok)) == "elle"
    (h / "pwm2_enable").write_text("0")
    assert pd.fan_kipi(str(kok)) == "ozel"


def test_elle_hiz_yoksa(kok):
    """pwmN olmayan ya da değeri hız saymayan sürücü: elle seçeneği sunulmaz."""
    h = kok / "sys/class/hwmon/hwmon3"
    (h / "pwm2").unlink()
    assert pd.fan_hiz_yollari(str(kok)) == [] and pd.fan_yuzdesi(str(kok)) == -1
    (h / "pwm2").write_text("99")
    (h / "name").write_text("asus")
    assert pd.fan_hiz_yollari(str(kok)) == []


def test_fan_uygula(kok, monkeypatch):
    m = betik("angora-performans")
    yollar, hizlar = pd.fan_denetim_yollari(str(kok)), pd.fan_hiz_yollari(str(kok))
    monkeypatch.setattr(m.pd, "fan_denetim_yollari", lambda: yollar)
    monkeypatch.setattr(m.pd, "fan_hiz_yollari", lambda: hizlar)
    oku = lambda: [pd.oku(p) for p in yollar + hizlar]                    # noqa: E731
    # Sürücü yüzdeye çevirirken aşağı yuvarlar: yazılan değer istenen yüzdenin altına düşmemeli
    for y in range(30, 101):
        assert m.fan_uygula(f"elle:{y}")
        assert int(pd.oku(hizlar[0])) * 100 // 255 == y
    assert m.fan_uygula("elle:30") and oku() == ["1", "1", "77", "77"]
    assert m.fan_uygula("maks") and oku()[:2] == ["0", "0"]
    assert m.fan_uygula("otomatik") and oku()[:2] == ["2", "2"]
