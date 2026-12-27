"""Ekran Kartı (desktop/ekler/grafik): kart okuma, sınırlar, fan eğrisi, yardımcı. Sahte sysfs ve sahte NVML; donanıma dokunmaz."""
import importlib.machinery
import importlib.util
import json
import os
import sys

import pytest

EK = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ekler", "grafik")
if EK not in sys.path:
    sys.path.append(EK)
from grafik import arka, ayar, kart, oyun  # noqa: E402

PROFIL = "PROFILE_INDEX(NAME) CLOCK_TYPE(NAME) FPS\n 0 BOOTUP_DEFAULT*:\n   0(  GFXCLK)  0  5\n 1 3D_FULL_SCREEN :\n   0(  GFXCLK)  0\n 2   POWER_SAVING :\n"
OD = "OD_SCLK:\n0: 500Mhz\n1: 2725Mhz\nOD_MCLK:\n0: 97Mhz\n1: 1000MHz\nOD_VDDGFX_OFFSET:\n0mV\nOD_RANGE:\nSCLK:     500Mhz       2950Mhz\nMCLK:     674Mhz       1075Mhz\n"


@pytest.fixture
def amd(tmp_path, monkeypatch):
    d = tmp_path / "devices" / "0000:2d:00.0"
    h = d / "hwmon" / "hwmon2"
    h.mkdir(parents=True)
    for ad, v in {"vendor": "0x1002", "device": "0x73df", "revision": "0xc5", "pp_power_profile_mode": PROFIL, "pp_od_clk_voltage": OD,
                  "power_dpm_force_performance_level": "auto", "gpu_busy_percent": "36", "mem_info_vram_total": "12868124672"}.items():
        (d / ad).write_text(v)
    for ad, v in {"power1_cap": 186000000, "power1_cap_min": 174000000, "power1_cap_max": 186000000, "power1_cap_default": 186000000, "pwm1": 0,
                  "pwm1_enable": 2, "temp1_input": 51000, "temp2_input": 56000, "power1_average": 33000000, "freq1_input": 503000000}.items():
        (h / ad).write_text(str(v))
    (d / "driver").symlink_to("/yok/amdgpu")
    c = tmp_path / "class" / "drm" / "card1"
    c.mkdir(parents=True)
    (c / "device").symlink_to(d)
    m = tmp_path / "module" / "amdgpu" / "parameters"
    m.mkdir(parents=True)
    (m / "ppfeaturemask").write_text("0xfff7ffff")
    monkeypatch.setattr(kart, "KOK", str(tmp_path))
    k, = kart.kartlar()
    k.yazilan = []
    asil = kart.yaz_dosya

    def yaz(yol, v):
        k.yazilan.append((os.path.basename(yol), str(v)))
        if os.path.basename(yol) != "pp_od_clk_voltage":
            asil(yol, v)
    monkeypatch.setattr(kart, "yaz_dosya", yaz)
    return k


def test_amd_okuma(amd):
    y = amd.yetenek()
    assert (y["guc"], y["saat"], y["bellek"], y["volt"], y["fan"], y["odKapali"]) == ([174, 186, 186], [500, 2950, 2725], [674, 1075, 1000], [-150, 0, 0], "dongu", False)
    o = amd.olc()
    assert (o["kullanim"], o["sicaklik"], o["sicakNokta"], o["guc"], o["saat"], o["bellekSicaklik"], o["fanDevir"]) == (36, 51.0, 56.0, 33.0, 503, -1, -1)
    assert kart.profil_coz(PROFIL) == {"BOOTUP_DEFAULT": 0, "3D_FULL_SCREEN": 1, "POWER_SAVING": 2}


def test_amd_yazma(amd):
    a = ayar.duzelt({"profil": "3D_FULL_SCREEN", "guc": 999, "saat": 9999, "bellek": 1050, "volt": -500}, amd.yetenek())
    assert amd.yaz(a) == {"saat": 2725, "bellek": 1000}
    assert [v for k, v in amd.yazilan if k == "pp_od_clk_voltage"] == ["r", "s 1 2950", "m 1 1050", "vo -150", "c"]
    assert ("power1_cap", "186000000") in amd.yazilan and ("pp_power_profile_mode", "1") in amd.yazilan
    amd.yazilan.clear()
    amd.yaz(ayar.duzelt({}, amd.yetenek()))              # Dengeli: her şey fabrika değerine
    assert [v for k, v in amd.yazilan if k == "pp_od_clk_voltage"] == ["r", "c"] and amd.yazilan[2] == ("power_dpm_force_performance_level", "auto")


def test_amd_fan(amd):
    amd.fan_ver(50)
    assert kart.oku(amd.h + "/pwm1") == "128" and kart.oku(amd.h + "/pwm1_enable") == "1"
    amd.fan_oto()
    assert kart.oku(amd.h + "/pwm1_enable") == "2"
    amd.nesil = 11                                       # RDNA 3: pwm yok, eğri sürücüde (gpu_od yoksa hiç gösterilmez)
    assert amd.yetenek()["fan"] == ""


def test_ayar_sinirlari():
    y = {"guc": [100, 240, 200], "ofset": [-100, 150, 0], "fan": "dongu"}
    a = ayar.duzelt({"kip": "x", "guc": 5, "ofset": float("nan"), "saat": 3000, "volt": -50, "fan": "egri", "profil": "VR", "egri": "bozuk"}, y)
    assert a == {**ayar.VARSAYILAN, "guc": 100, "fan": "egri"}
    assert ayar.duzelt(None, y) == ayar.VARSAYILAN and ayar.duzelt({"guc": True}, y)["guc"] == 0
    assert ayar.hazir("sessiz", y)["guc"] == 150 and ayar.hazir("performans", y)["guc"] == 240
    assert ayar.riskli_mi({**ayar.VARSAYILAN, "saat": 2800}, ayar.VARSAYILAN) and not ayar.riskli_mi({**ayar.VARSAYILAN, "guc": 180}, ayar.VARSAYILAN)
    assert not ayar.riskli_mi(ayar.VARSAYILAN, {**ayar.VARSAYILAN, "saat": 2800})      # fabrika değerine dönüş hep güvenli


def test_fan_egrisi():
    e = ayar.EGRI
    assert [ayar.fan_hizi(e, t) for t in (20, 40, 62.5, 90, 95, None)] == [20, 20, 45, 100, 100, 100]
    kotu = ayar.egri_duzelt([[90, 0], [30, 90], [20, 10], [200, -5], [10, 0]])
    assert all(a[0] < b[0] and a[1] <= b[1] for a, b in zip(kotu, kotu[1:])) and kotu[-1][1] >= 80
    assert ayar.fan_hizi(ayar.egri_duzelt([[30, 0], [50, 0], [70, 0], [85, 0], [100, 0]]), 92) == 100


class SahteNvml:
    """nvmlDevice… işlevleri; çağrılanları tutar."""
    def __init__(self):
        self.c = []

    def nvmlInit_v2(self):
        return 0

    def nvmlDeviceGetName(self, t, ad, n):
        ad.value = b"GeForce RTX 4070"
        return 0

    def nvmlDeviceGetPowerManagementLimitConstraints(self, t, a, b):
        a._obj.value, b._obj.value = 100000, 240000
        return 0

    def nvmlDeviceGetPowerManagementDefaultLimit(self, t, a):
        a._obj.value = 200000
        return 0

    def nvmlDeviceGetGpcClkMinMaxVfOffset(self, t, a, b):
        a._obj.value, b._obj.value = -1000, 1000
        return 0

    def nvmlDeviceSetPowerManagementLimit(self, t, v):
        self.c.append(("guc", v))
        return 0

    def nvmlDeviceSetGpcClkVfOffset(self, t, v):
        self.c.append(("ofset", v))
        return 4 if v == 13 else 0


def test_nvidia():
    s = SahteNvml()
    k = kart.Nvidia(kart.Nvml(s), None, "/yok/0000:01:00.0")
    y = k.yetenek()
    assert k.ad == "NVIDIA GeForce RTX 4070" and (y["guc"], y["ofset"], y["bellekOfset"], y["saat"], y["fan"]) == ([100, 240, 200], [-1000, 1000, 0], None, None, "")
    k.yaz(ayar.duzelt({"guc": 150, "ofset": 75, "bellekOfset": 500}, y))
    assert s.c == [("guc", 150000), ("ofset", 75)]
    assert k.olc()["kullanim"] == -1                     # sürücüde olmayan ölçüm çökertmez
    with pytest.raises(kart.Hata, match="yetki yok"):
        k.yaz(ayar.duzelt({"ofset": 13}, y))


@pytest.fixture
def yrd(tmp_path, monkeypatch, amd):
    y = importlib.machinery.SourceFileLoader("grafik_yardimci", os.path.join(EK, "paket", "grafik-yardimci"))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader("grafik_yardimci", y))
    onceki, yol = sys.dont_write_bytecode, list(sys.path)
    y.exec_module(m)
    sys.dont_write_bytecode, sys.path[:] = onceki, yol
    m.KAYIT, m.DENEME, m.ISARET = (str(tmp_path / x) for x in ("kayit.json", "deneme.json", "isaret"))
    m.hizmetler = []
    monkeypatch.setattr(m, "hizmet", m.hizmetler.append)
    monkeypatch.setattr(m.os, "geteuid", lambda: 0)
    monkeypatch.setattr(m.kart, "kartlar", lambda: [amd])
    monkeypatch.setattr(m.signal, "signal", lambda *a: None)
    return m


def _dene(m, monkeypatch, d, kimlik="0000:2d:00.0"):
    import io
    monkeypatch.setattr(m.sys, "stdin", io.StringIO(json.dumps(d)))
    return m.main(["dene", kimlik])


def test_yardimci_dene_kaydet_geri(yrd, amd, monkeypatch, capsys):
    assert _dene(yrd, monkeypatch, {"saat": 99999, "fan": "egri", "kotu": "x"}) == 0
    d = yrd.oku(yrd.DENEME)[amd.kimlik]
    assert d["saat"] == 2950 and "kotu" not in d and d["fabrika"] == {"saat": 2725, "bellek": 1000} and yrd.hizmetler == [True]
    assert not os.path.exists(yrd.KAYIT)                 # onaylanmadan kalıcı değil
    assert yrd.main(["geri"]) == 0 and yrd.oku(yrd.DENEME)[amd.kimlik]["saat"] == 0 and yrd.hizmetler[-1] is False
    _dene(yrd, monkeypatch, {"saat": 2800})
    assert yrd.main(["kaydet"]) == 0 and yrd.oku(yrd.KAYIT)[amd.kimlik]["saat"] == 2800
    with pytest.raises(yrd.kart.Hata):
        _dene(yrd, monkeypatch, {}, "../../etc")
    assert yrd.main(["yaz", "x"]) == 2


def test_acilista_donma_korumasi(yrd, amd, monkeypatch):
    yrd.yaz(yrd.KAYIT, {amd.kimlik: {"kip": "ozel", "saat": 2900, "volt": -100, "guc": 180}})
    gorulen = []
    monkeypatch.setattr(yrd, "dongu", lambda e, son=0: gorulen.append((bool(son), os.path.exists(yrd.ISARET))))
    yrd.main(["servis"])
    assert gorulen == [(True, True)] and not os.path.exists(yrd.ISARET) and yrd.oku(yrd.DENEME)[amd.kimlik]["saat"] == 2900
    os.unlink(yrd.DENEME)
    yrd.yaz(yrd.ISARET, {})                              # önceki açılış yarım kalmış
    yrd.main(["servis"])
    d = yrd.oku(yrd.DENEME)[amd.kimlik]
    assert (d["saat"], d["volt"], d["guc"], d["guvenli"]) == (0, 0, 180, True) and gorulen[-1] == (False, False)


def test_oyun(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_CONFIG_HOME", str(tmp_path))
    monkeypatch.setattr(oyun, "var", lambda: {"mangohud": True, "vkbasalt": True})
    from angora import servis
    y = str(tmp_path / "angora" / "oyun-ortami.conf")
    oyun.yaz({"fps": 120, "keskin": 40, "konum": "x\nLD_PRELOAD=/kotu"})
    assert servis.oyun_ortami() == {"MANGOHUD": "1", "MANGOHUD_CONFIGFILE": str(tmp_path / "angora/mangohud.conf"),
                                    "ENABLE_VKBASALT": "1", "VKBASALT_CONFIG_FILE": str(tmp_path / "angora/vkbasalt.conf")}
    m = (tmp_path / "angora/mangohud.conf").read_text()
    assert "fps_limit=120" in m and "no_display" in m and oyun.oku()["konum"] == "top-left"
    oyun.yaz({})
    assert not os.path.exists(y) and servis.oyun_ortami() == {}
    with open(y, "w", encoding="utf-8") as f:
        f.write("LD_PRELOAD=/kotu\nMANGOHUD=1\n")
    assert servis.oyun_ortami() == {"MANGOHUD": "1"}


def test_ekranlar():
    j = {"outputs": [{"name": "DP-3", "connected": True, "enabled": True, "vrrPolicy": 2, "currentModeId": "4",
                      "modes": [{"id": "4", "size": {"width": 2560, "height": 1440}, "refreshRate": 143.9}]},
                     {"name": "HDMI-A-1", "connected": True, "enabled": True}, {"name": "DP-2", "connected": False}]}
    e = arka.ekranlar_coz(json.dumps(j))
    assert [(x["ad"], x["hz"], x["vrrVar"], x["vrr"]) for x in e] == [("DP-3", 144, True, 2), ("HDMI-A-1", 0, False, 0)] and arka.ekranlar_coz("x") == []


def test_hiz_asirtma_durumu():
    assert [kart.od_durumu(*x) for x in ((True, False), (True, True), (False, True), (False, False, True), (False, False))] == \
        ["kapali", "acilacak", "acik", "kapanacak", ""]
    assert kart.od_durumu(True, False, True) == "kapali"      # açılmadan vazgeçildi
