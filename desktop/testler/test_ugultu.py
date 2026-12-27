import array
import math
import random

from angora import ugultu


def ses(sn, tonlar=(), konusma=False):
    r = random.Random(3)
    a = array.array("h")
    for i in range(int(16000 * sn)):
        t = i / 16000
        v = r.gauss(0, 60) + sum(g * math.sin(2 * math.pi * f * t) for f, g in tonlar)
        if konusma and int(t * 3) % 2:          # perdesi kayan, kesik kesik ses
            v += 3000 * math.sin(2 * math.pi * (140 * t + 6 * math.sin(3 * t)))
        a.append(int(v))
    return a.tobytes()


def test_uguldayan_notayi_bulur():
    b = [f for f, _ in ugultu.notalar(ses(3, [(322, 1500), (680, 400)], konusma=True))]
    assert any(abs(f - 322) < 5 for f in b) and any(abs(f - 680) < 5 for f in b)


def test_sessizlikte_ve_konusmada_bir_sey_kesmez():
    assert ugultu.notalar(ses(3)) == [] and ugultu.notalar(ses(3, konusma=True)) == []


def test_denetimler():
    d = ugultu.denetimler([(322.0, 31.0)])
    assert '"n0:Freq" 322.0' in d and '"n0:Gain" -36.0' in d and '"n1:Gain" 0.0' in d
