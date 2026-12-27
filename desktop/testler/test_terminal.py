"""Terminal görünümü: düzen metni, kullanıcının kendi düzenlerinin korunması, geri okuma."""
import re

import pytest

pytest.importorskip("PySide6")
from angora import terminal_arka as T      # noqa: E402

BASKA = "{'11111111-2222-3333-4444-555555555555': <{'uuid': <'11111111-2222-3333-4444-555555555555'>, 'name': <'A, {b\\'} c'>, 'night': <{'transparency': <0.2>}>}>}"


def test_her_tema_gecerli():
    for t in T.TEMALAR:
        assert len(t[4].split()) == 16 and all(re.fullmatch("[0-9a-f]{6}", r) for r in [t[2], t[3], *t[4].split()]), t[0]
        d = T.duzen(t[0], 0.3)
        assert d.count("(") == 36 and "'transparency': <0.30>" in d
        assert T.coz("'%s'" % T.KIMLIKLER[0], T.birlestir("@a{sv} {}", d)) == (t[0], 0.3)


def test_baska_duzenler_korunur():
    m = T.birlestir(BASKA, T.duzen("gece", 0.5))
    assert set(T.parcala(m)) == {T.KIMLIKLER[0], "11111111-2222-3333-4444-555555555555"} and "A, {b\\'} c" in m
    m = T.birlestir(m, T.duzen("siyah", 5))
    assert len(T.parcala(m)) == 2 and T.coz(T.KIMLIKLER[0], m) == ("siyah", T.EN_COK)      # sınırı aşamaz
    assert set(T.parcala(T.birlestir(m, ""))) == {"11111111-2222-3333-4444-555555555555"}
    assert T.birlestir(T.birlestir("", T.duzen("gece", 0)), "") == "@a{sv} {}"


def test_baska_duzen_seciliyken_tema_bos():
    assert T.coz("'9f1374fd-f199-429f-bae6-9cf1260f6e3e'", "@a{sv} {}") == ("", 0.0)


def test_iki_kimlik_donusumlu():
    a, b = T.KIMLIKLER
    m = T.birlestir(T.birlestir(BASKA, T.duzen("gece", 0.1)), T.duzen("orman", 0.2, b), b)
    assert a not in m and T.coz("'%s'" % b, m) == ("orman", 0.2) and T.coz(a, m) == ("", 0.0)
