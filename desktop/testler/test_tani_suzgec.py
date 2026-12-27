"""Çökme raporu süzgeci: kullanıcının kendi programı rapora girmez, sistem ve Angora parçaları girer."""
import pytest

from angora import tani as T


@pytest.fixture(autouse=True)
def paketsiz(monkeypatch):
    monkeypatch.setattr(T, "paket_bul", lambda yol: ("", ""))


def _k(exe, **ek):
    return dict({"COREDUMP_EXE": exe, "COREDUMP_COMM": exe.rsplit("/", 1)[-1], "COREDUMP_CMDLINE": exe,
                 "COREDUMP_SIGNAL_NAME": "SIGSEGV", "MESSAGE": ""}, **ek)


@pytest.mark.parametrize("exe", ["/home/ali/.local/bin/arac", "/var/home/ali/x/sunucu", "/root/deneme"])
@pytest.mark.parametrize("birim", ["", "session-2.scope", "user@1000.service"])
def test_kisisel_program_raporlanmaz(exe, birim):
    assert T.cokme_raporu(_k(exe, COREDUMP_UNIT=birim)) is None


def test_sistem_ve_flatpak_raporlanir():
    assert T.cokme_raporu(_k("/usr/libexec/bluetooth/bluetoothd", COREDUMP_UNIT="bluetooth.service"))["kapsam"] == "sistem"
    assert T.cokme_raporu(_k("/usr/lib/angora/angora-kabuk"))["kapsam"] == "kabuk"
    assert T.cokme_raporu(_k("/home/ali/.local/share/flatpak/app/x/files/bin/x"))["kaynak"] == "flatpak"
    assert T.cokme_raporu(_k("/tmp/.mount_abc/uygulama"))["kaynak"] == "appimage"
