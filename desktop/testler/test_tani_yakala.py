"""Yakalanmamış hata kaydı: günlük satırında hatanın yeri görünür, iletisi görünmez; tani.py'nin okuduğu alanlar aynı kalır."""
import json
import re

from angora import tani_yakala as Y


def _hata(ileti):
    raise RuntimeError(ileti)


def _yakala(monkeypatch, iz_var=True):
    alanlar = {}
    monkeypatch.setattr(Y, "_gunluge_yaz", alanlar.update)
    try:
        _hata("uydurma-gizli ileti")
    except RuntimeError as e:
        Y._rapor("deneme", type(e), e, e.__traceback__ if iz_var else None)
    return alanlar


def test_satirda_yer_var_ileti_yok(monkeypatch):
    a = _yakala(monkeypatch)
    satir = _hata.__code__.co_firstlineno + 1
    assert a["MESSAGE"] == f"angora-deneme: yakalanmamış hata (RuntimeError, test_tani_yakala.py:{satir})"
    assert "gizli" not in a["MESSAGE"] and "/" not in a["MESSAGE"]


def test_izsiz_hata(monkeypatch):
    assert _yakala(monkeypatch, False)["MESSAGE"] == "angora-deneme: yakalanmamış hata (RuntimeError)"


def test_tani_ayni_alanlari_okur(monkeypatch):
    from angora import tani
    a = _yakala(monkeypatch)
    assert a["SYSLOG_IDENTIFIER"] == "angora-py" and a["ANGORA_UYG"] == "deneme"
    assert a["ANGORA_ISTISNA"].startswith("RuntimeError")
    assert re.fullmatch(r"test_tani_yakala\.py:\d+ _hata", json.loads(a["ANGORA_YIGIN"])[-1])
    r = tani.python_raporu(a)
    assert r and "test_tani_yakala.py" in json.dumps(r, ensure_ascii=False)
