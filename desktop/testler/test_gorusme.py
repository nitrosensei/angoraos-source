"""Görüşme penceresi ve ses aygıtı listesi: yalnız kullanılabilen aygıtlar, telefonun kendi ses düzeyi."""
import json

import pytest

from angora import ses_aygit


def ay(ad, tanim, kapi="", tur="", var_="availability unknown", **p):
    return {"name": ad, "description": tanim, "active_port": kapi or None,
            "ports": [{"name": kapi, "type": tur, "availability": var_}] if kapi else [],
            "properties": {"object.id": "7", **{k.replace("_", "."): v for k, v in p.items()}}}


def test_takili_olmayan_ve_kendi_suzgecimiz_listelenmez():
    l = [ay("alsa_input.a.Mic2", "Stereo Microphone", "[In] Mic2", "Mic", "not available"),
         ay("alsa_input.a.Mic1", "Digital Microphone", "[In] Mic1", "Mic"),
         ay("angora_arama_mik", "Arama mikrofonu"), ay("alsa_output.a.monitor", "Monitor"),
         ay("bluez_input.B4", "JBL Tune Flex 2")]
    s = ses_aygit.ayikla(l, "alsa_input.a.Mic1")
    assert [(x["ad"], x["varsayilan"], x["bt"]) for x in s] == [("Dahili mikrofon", True, False), ("JBL Tune Flex 2", False, True)]


def test_usb_kendi_adiyla():
    s = ses_aygit.ayikla([ay("alsa_input.usb-Blue", "Yeti", "p", "Mic")], "")
    assert s[0]["ad"] == "Yeti"


def test_arama_secimi_ve_cozme():
    pytest.importorskip("PySide6.QtCore")
    from angora import gorusme_arka as g
    ham = {"type": "aa{sv}", "data": [[{"kimlik": {"type": "s", "data": "a"}, "durum": {"type": "s", "data": "beklemede"}},
                                       {"kimlik": {"type": "s", "data": "b"}, "durum": {"type": "s", "data": "suruyor"}}]]}
    assert g.sec_arama(g.coz(json.dumps(ham)))["kimlik"] == "b"
    assert g.coz("bozuk") is None and g.sec_arama(None) is None


def test_telefon_duzeyi_kubik():
    pytest.importorskip("PySide6.QtCore")
    from angora import gorusme_arka as g
    d = {"id": 120, "info": {"props": {"api.bluez5.profile": "headset-audio-gateway", "media.class": "Stream/Output/Audio"},
                             "params": {"Props": [{"volume": (8 / 15) ** 3}]}}}
    k, v = g.telefon_akisi([{"id": 1}, d])
    assert k == "120" and abs(v - 8 / 15) < 1e-6
    assert g.telefon_akisi([]) == ("", 0.0)
