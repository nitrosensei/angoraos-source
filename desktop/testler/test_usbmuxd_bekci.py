"""iPhone kablo hizmeti bekçisi: usbmuxd telefonu görmüyorsa yeniden başlatır, görüyorsa ve yedek sürüyorsa dokunmaz."""
import os
import shutil
import subprocess
import time

import pytest

BETIK = os.path.join(os.path.dirname(__file__), "..", "bin", "angora-usbmuxd-bekci")
pytestmark = pytest.mark.skipif(os.name == "nt" or not shutil.which("timeout"), reason="Linux betiği")


def _kos(tmp_path, gorunen, urun="12a8", mesgul=False, telefon=1, sure=2.0):
    """Sahte /sys ve araçlarla çalıştırır; (hizmetin yeniden başlatılma sayısı, çıkış kodu ya da None) döner."""
    bin_ = tmp_path / "bin"
    bin_.mkdir()
    for i in range(telefon):
        d = tmp_path / "sys" / f"3-{i}"
        d.mkdir(parents=True)
        (d / "idVendor").write_text("05ac\n")
        (d / "idProduct").write_text(urun + "\n")
    (tmp_path / "sys").mkdir(exist_ok=True)
    say, liste = tmp_path / "say", tmp_path / "liste"
    liste.write_text("".join(f"kimlik{i}\n" for i in range(gorunen)))
    for ad, govde in {"idevice_id": f"cat {liste}", "pgrep": "exit 0" if mesgul else "exit 1",
                      "systemctl": f'echo "$@" >> {say}; echo kimlik0 > {liste}'}.items():
        (bin_ / ad).write_text("#!/bin/sh\n" + govde + "\n")
        (bin_ / ad).chmod(0o755)
    p = subprocess.Popen(["sh", BETIK], env={"PATH": f"{bin_}:/usr/bin:/bin", "ANGORA_SYS": str(tmp_path / "sys"), "ANGORA_ARA": "0"},
                         stdout=subprocess.DEVNULL)
    son = time.time() + sure
    while time.time() < son and p.poll() is None and not say.exists():
        time.sleep(.02)
    kod = p.poll()
    p.kill()
    p.wait()
    return (say.read_text().splitlines() if say.exists() else []), kod


def test_kayip_telefon_icin_yeniden_baslatir(tmp_path):
    assert _kos(tmp_path, 0)[0] == ["restart usbmuxd.service"]


def test_ipad_da_sayilir(tmp_path):
    assert _kos(tmp_path, 0, urun="12ab")[0] == ["restart usbmuxd.service"]


def test_gorulen_telefona_dokunmaz(tmp_path):
    assert _kos(tmp_path, 1, sure=.6) == ([], None)


def test_suren_yedek_kesilmez(tmp_path):
    assert _kos(tmp_path, 1, mesgul=True, telefon=2, sure=.6) == ([], None)


def test_telefon_yoksa_biter(tmp_path):
    assert _kos(tmp_path, 0, telefon=0) == ([], 0)


def test_apple_klavyesi_sayilmaz(tmp_path):
    assert _kos(tmp_path, 0, urun="024f") == ([], 0)
