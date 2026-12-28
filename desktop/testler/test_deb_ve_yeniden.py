"""Harici .deb: kurulu pakette durum (aynı/yeni/eski) ve kaldırma; Ayarlar'da kalıcı "yeniden başlat" uyarısı."""
import json
import subprocess

import pytest

from angora import ayar_arka as A
from angora import magaza_arka as M


def _deb(tmp_path, ad, surum):
    k = tmp_path / ("k-%s-%s" % (ad, surum))
    (k / "DEBIAN").mkdir(parents=True)
    k.chmod(0o755)
    (k / "DEBIAN").chmod(0o755)
    (k / "DEBIAN/control").write_text("Package: %s\nVersion: %s\nArchitecture: all\nMaintainer: D <d@d>\nDescription: d\n" % (ad, surum))
    y = tmp_path / ("%s_%s.deb" % (ad, surum))
    subprocess.run(["dpkg-deb", "--root-owner-group", "-b", str(k), str(y)], check=True, capture_output=True)
    return str(y)


@pytest.mark.parametrize("fark,durum", [("", "ayni"), ("+zz1", "yeni"), (None, "eski")])
def test_kurulu_pakette_durum(tmp_path, fark, durum):
    kurulu = subprocess.run(["dpkg-query", "-W", "-f=${Version}", "bash"], capture_output=True, text=True).stdout
    b = M.deb_bilgi(_deb(tmp_path, "bash", "0.0.1" if fark is None else kurulu + fark))
    assert (b["durum"], b["kurulu_surum"], b["korumali"]) == (durum, kurulu, False)


def test_kurulu_degil_ve_korumali(tmp_path):
    b = M.deb_bilgi(_deb(tmp_path, "olmayan-paket-xyz", "1.0"))
    assert (b["durum"], b["kurulu_surum"]) == ("", "")
    assert M.deb_bilgi(_deb(tmp_path, "angora-masaustu", "1.0"))["korumali"]


def test_magaza_acikken_gelen_dosya(tmp_path):
    y = _deb(tmp_path, "a-b", "1.0")
    assert M.deb_argumani(["--yuklu", "file://" + y]) == y
    assert M.deb_argumani([y]) == y
    assert M.deb_argumani(["--oyun", "/yok/x.deb"]) == ""


def test_yeniden_baslat_onceki_acilistan_kalmaz(tmp_path, monkeypatch):
    d = tmp_path / "durum.json"
    d.write_text(json.dumps({"yeniden": True, "zaman": 1}))
    isaret = tmp_path / "yeniden-baslat"
    monkeypatch.setattr(A, "GUNCELLEME_DURUM", str(d))
    monkeypatch.setattr(A, "GUNCELLEME_ILERLEME", str(tmp_path / "yok.json"))
    monkeypatch.setattr(A, "GUNCELLEME_YENIDEN", (str(isaret),))
    bilgi = next(v for v in vars(A).values() if hasattr(v, "guncellemeBilgi")).guncellemeBilgi

    class S:
        _kullanici_magaza = ()
    assert bilgi(S())["durum"]["yeniden"] is False
    isaret.touch()
    assert bilgi(S())["durum"]["yeniden"] is True
