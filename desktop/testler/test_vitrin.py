"""Mağaza vitrini: günün seçkisi döner, herkes sırayla çıkar, görsel yoksa kart yine kurulur."""
import datetime
import re

from angora import resmi, vitrin


def test_gunun_seckisi_donuyor():
    g = datetime.date(2026, 12, 23)
    a, b = vitrin.gunun(g), vitrin.gunun(g + datetime.timedelta(1))
    assert len(a) == vitrin.ADET == len({s[0] for s in a}) and a != b and vitrin.gunun(g) == a
    assert {s[0] for i in range(12) for s in vitrin.gunun(g + datetime.timedelta(i))} == {s[0] for s in vitrin.SECILMIS}


def test_kart():
    for s in vitrin.SECILMIS:
        assert re.fullmatch("#[0-9A-F]{6}", s[4]) and re.fullmatch("#[0-9A-F]{6}", s[5])
        assert "." in s[0] or s[0] in resmi.UYGULAMALAR
    s = vitrin.SECILMIS[1]
    assert vitrin.kart(s)["gorsel"] == ""
    assert vitrin.kart(s, "", ["a"])["gorsel"] == "a"           # istenen sıra yoksa ilki
    assert vitrin.kart(s, "", ["a", "b", "c"])["gorsel"] == "c"


def test_yapay_zeka_web_uygulamalarinin_logosu_var():
    for h in resmi._webler():
        assert resmi.web_simge(h["kimlik"]), h["kimlik"]
    assert resmi.web_simge("../../etc/passwd") == ""
