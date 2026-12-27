"""bin/angora-ses-gur: süzgeç yalnız dahili hoparlör etkinken açılır; kulaklık, HDMI, USB ve Bluetooth'a dokunmaz."""
import importlib.machinery
import importlib.util
import os

import pytest

YOL = os.path.join(os.path.dirname(__file__), "..", "bin", "angora-ses-gur")
y = importlib.machinery.SourceFileLoader("ses_gur", YOL)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("ses_gur", y))
y.exec_module(m)


def cikis(ad, tur, veri="pci", api="alsa"):
    return {"name": ad, "active_port": "p", "ports": [{"name": "k", "type": "Headphones"}, {"name": "p", "type": tur}],
            "properties": {"device.api": api, "device.bus": veri}}


def test_dahili_hoparlor_bulunur():
    assert m.hoparlor([cikis("alsa.HDMI1", "HDMI"), cikis("alsa.hop", "Speaker")]) == "alsa.hop"


@pytest.mark.parametrize("c", [cikis("a", "Headphones"), cikis("a.hdmi-stereo", "Speaker"), cikis("a", "Speaker", "usb"),
                               cikis("a", "Speaker", "bluetooth", "bluez5"), {"name": "bos"}])
def test_digerlerine_dokunmaz(c):
    assert m.hoparlor([c]) == ""


def test_yapilandirma_hedefi_ve_kacis():
    y = m.yapilandirma("alsa_output.pci-0000_00_1f.3.HiFi__Speaker__sink")
    assert 'node.name = "alsa_output.pci-0000_00_1f.3.HiFi__Speaker__sink"' in y and "%(" not in y
    with pytest.raises(ValueError):
        m.yapilandirma('x" }')
