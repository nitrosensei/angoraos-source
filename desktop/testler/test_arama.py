"""bin/angora-arama: görüşme kartı (süre, Kapat), zil sınırı ve müziğin duraklayıp sürmesi."""
import importlib.machinery
import importlib.util
import os

import pytest

pytest.importorskip("dbus")
pytest.importorskip("gi")
YOL = os.path.join(os.path.dirname(__file__), "..", "bin", "angora-arama")
_y = importlib.machinery.SourceFileLoader("angora_arama", YOL)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("angora_arama", _y))
_y.exec_module(m)


@pytest.fixture
def s(monkeypatch):
    s = m.Servis.__new__(m.Servis)
    s.aramalar, s.duraklatilan, s.telefon_adi, s.sahip = {}, [], "iPhone", "x"
    s.cagri, s.kart, s.kapanan, s.medya = [], [], [], []
    s._cagir = lambda uye, imza="", arg=(), sonra=None: s.cagri.append((uye, arg))

    def bildir(baslik, govde, yerine, eylemler, **k):
        s.kart.append((baslik, govde, yerine, eylemler))
        return yerine or 100 + len(s.kart)
    s._bildir, s._kapat = bildir, s.kapanan.append
    s.temiz = type("T", (), {"ac": lambda _s: s.medya.append("ac"), "kapat": lambda _s: s.medya.append("kapa")})()
    s._medya_duraklat = lambda: (s.medya.append("dur"), s.duraklatilan.append("p"))
    s._medya_surdur = lambda: (s.medya.append("sur"), s.duraklatilan.clear())
    monkeypatch.setattr(m, "bt_kulaklik_koru", lambda acik: None)
    s._pencere_acik = lambda: False
    s.acilan = []
    monkeypatch.setattr(m, "pencere_ac", lambda: s.acilan.append(1))
    s._kisi = lambda numara, ad: (ad or numara, "")
    monkeypatch.setattr(m, "rahatsiz_etme", lambda: True)
    monkeypatch.setattr(m.sesler, "zil_cal", lambda *_: None)
    monkeypatch.setattr(m.sesler, "cal", lambda *_: None)
    yield s
    for a in s.aramalar.values():
        for z in (a.sure, a.saat):
            if z:
                m.GLib.source_remove(z)


def sinyal(durum, ses=True, bitir=True):
    return {"kimlik": "k", "yon": "gelen", "durum": durum, "numara": "", "ad": "Ayşe", "ses_bilgisayarda": ses, "bitirilebilir": bitir}


def test_gorusme_karti_ve_kapat(s):
    s._arama(sinyal("caliyor"))
    s._arama(sinyal("suruyor"))
    a = s.aramalar["k"]
    assert a.sure == 0 and a.saat                       # zil sınırı kalktı, süre işliyor
    assert s.kart[-1] == ("Ayşe", "Görüşme 0:00", 0, ["bitir", "Kapat"])
    ilk = a.nid
    assert s._gorusme_karti(a) and s.kart[-1][2] == ilk     # aynı kart yenilenir
    s._eylem(ilk, "bitir")
    assert ("AramaBitir", ("k",)) in s.cagri
    s._arama(sinyal("bitti"))
    assert s.medya == ["dur", "ac", "kapa", "sur"] and not s.aramalar


def test_kapatilan_ya_da_tiklanan_kart_geri_gelir(s):
    s._arama(sinyal("caliyor"))
    s._arama(sinyal("suruyor"))
    a = s.aramalar["k"]
    s._eylem(a.nid, "default")
    assert s.acilan == [1] and a.nid == 0 and s._gorusme_karti(a) and a.nid
    s._kapandi(a.nid, m.KULLANICI_KAPATTI)
    assert a.nid == 0 and s._gorusme_karti(a) and a.nid


def test_ortada_acilan_hizmet_sureyi_bilir(s):
    s._arama({**sinyal("suruyor"), "yon": "giden", "baslangic": int(m.time.time()) - 75})
    assert s.kart[-1][1] in ("Görüşme 1:15", "Görüşme 1:16") and s.aramalar["k"].yanitlandi


def test_telefon_hatti_bulunur():
    def d(kimlik, **p):
        return {"id": kimlik, "info": {"props": {k.replace("_", "."): v for k, v in p.items()}}}
    ag = {"api.bluez5.profile": "headset-audio-gateway"}
    l = [{"id": 1}, {"id": 100, "info": {"props": {**ag, "media.class": "Stream/Input/Audio"}}},
         {"id": 120, "info": {"props": {**ag, "media.class": "Stream/Output/Audio"}}}]
    assert m.telefon_hatlari(l) == ([100], False)
    assert m.telefon_hatlari(l + [d(84, node_name=m.TEMIZ_MIK)]) == ([100], True)


def test_telefonda_suren_gorusme_kart_acmaz(s):
    s._arama(sinyal("caliyor"))
    s._arama(sinyal("suruyor", ses=False, bitir=False))
    assert len(s.kart) == 1 and s.medya == []


@pytest.mark.parametrize("sn,yazi", [(0, "0:00"), (75, "1:15"), (3675, "1:01:15")])
def test_sure_yazi(sn, yazi):
    assert m.sure_yazi(sn) == yazi


def test_kulaklik_muzik_kipine_doner():
    p = {"off": {}, "a2dp-sink-sbc_xq": {"available": True}, "a2dp-sink": {"available": True}, "headset-head-unit": {"available": True}}
    l = [{"name": "bluez_card.A", "active_profile": "headset-head-unit", "profiles": p},
         {"name": "bluez_card.B", "active_profile": "a2dp-sink", "profiles": p}, {"name": "alsa_card.x", "active_profile": "HiFi"}]
    assert m.muzik_kipi(l) == [("bluez_card.A", "a2dp-sink")]
