"""Dikte: kısa kayıt yolu (VAD'siz, daraltılmış pencere) ve yinelenen cümle temizliği."""
import math
import os
import random
import struct
import sys
import wave

import pytest

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [KOK, os.path.join(KOK, "asistan")]
from angora import dikte  # noqa: E402


def test_yinelenen_cumle_teke_iner():
    assert dikte.tekrari_at("Karanlık temayı aç. Karanlık temayı aç.") == "Karanlık temayı aç."
    assert dikte.temizle("Bugün dolar kaç lira? Bugün dolar kaç lira?") == "Bugün dolar kaç lira?"


@pytest.mark.parametrize("m", ["Evet. Evet.", "Kapıyı aç. Pencereyi kapat.", "Tek cümle", "", "Saat 10.30'da gel."])
def test_digerleri_degismez(m):
    assert dikte.tekrari_at(m) == m


def _wav(yol, konusma):
    r = random.Random(1)
    with wave.open(str(yol), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(16000)
        for i in range(16000 * 5):
            t = i / 16000
            x = r.gauss(0, 300)
            if konusma and 2 < t < 4:
                x += sum(2500 * math.sin(2 * math.pi * f * t) for f in (220, 440, 660, 1200, 2300, 3100))
            w.writeframesraw(struct.pack("<h", int(max(-32000, min(32000, x)))))


@pytest.mark.parametrize("konusma", [True, False])
def test_kisa_yol_yalniz_konusma_varsa(tmp_path, monkeypatch, konusma):
    y = tmp_path / "k.wav"
    _wav(y, konusma)
    cagri = []

    class S:
        returncode, stdout = 0, "Merhaba dünya."
    monkeypatch.setattr(dikte, "model", lambda amac="dikte": "/m/buyuk.bin")
    monkeypatch.setattr(dikte, "_bul", lambda ad: None)
    monkeypatch.setattr(dikte.os, "access", lambda *a: True)
    monkeypatch.setattr(dikte, "_olcum_yaz", lambda *a: None)
    monkeypatch.setattr(dikte.os.path, "isfile", lambda *a: True)
    monkeypatch.setattr(dikte.subprocess, "run", lambda k, **a: cagri.append(k) or S())
    assert dikte.cevir(str(y)) == "Merhaba dünya."
    assert ("-ac" in cagri[0]) is konusma
    assert ("--vad" in cagri[0]) is not konusma
