"""Işıklar (desktop/ekler/isik): kart tanıma, paket baytları, güvenlik kuralları. Donanıma dokunmaz."""
import os
import sys

import pytest

EK = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ekler", "isik")
if EK not in sys.path:
    sys.path.append(EK)
from isik import aygit, kartlar, protokol as P, ram  # noqa: E402

B550 = "MPG B550 GAMING PLUS (MS-7C56)"
# Gerçek MS-7C56'nın rapor tanımının özellik bölümü: 0x52 → 184, 0x53 → 724 bayt
TANIM = bytes.fromhex("0600ff0901a10185520901150025ff750895b8b10285530901150025ff750896d402b102c0")


def kart(pid=0x7C56, aile=185, vid=0x1462, seri="", ad=B550):
    return P.kart_bul(aile, vid, pid, seri, ad)


def ayar(acik=True, izin=(), bolgeler=None, **g):
    """g: bütün bölgelerin görünümü; bolgeler verilirse her biri ayrı."""
    return P.ayar_duzelt({"acik": acik, "izin": list(izin), "esitle": bolgeler is None, "genel": g, "bolgeler": bolgeler or {}})


def hepsi():
    for pid in kartlar.KART_185:
        yield kart(pid)
    for pid in kartlar.KART_162:
        yield kart(pid, 162)
    yield kart(0x7B16, 112)
    yield kart(0x9999)
    yield kart(0x9999, 162)
    yield kart(0x9999, 112)


def test_rapor_tanimindan_aile():
    b = P.rapor_boylari(TANIM)
    assert b == {0x52: 185, 0x53: 725} and P.aile_bul(b) == 185
    assert P.aile_bul({0x50: 290, 0x51: 761}) == 761
    assert P.aile_bul({0x52: 64}) is None and P.aile_bul({}) is None and P.aile_bul({0x50: 64}) is None
    assert P.rapor_boylari(b"") == {} and P.rapor_boylari(TANIM[:9]) == {}


def test_kart_bulma():
    k = kart()
    assert (k.ad, k.led, k.en_az, k.bilinen) == ("MPG B550 GAMING PLUS", 6, 6, True)
    assert k.bolgeler == ["JRGB1", "JRAINBOW1", "JRAINBOW2", "ONBOARD"]
    assert not kart(0x9999).bilinen
    # Ortak USB numarası: kart numarası seri numarasının başında
    assert kart(0x0076, vid=0x0DB0, seri="7C56A0123").pid == 0x7C56
    y = P.kart_bul(761, 0x0DB0, 0x0076, "", "MAG X870 TOMAHAWK WIFI (MS-7E51)")
    assert y.bilinen and "JAF" in y.bolgeler
    assert not P.kart_bul(761, 0x0DB0, 0x0076, "", "BASKA").bilinen


def test_tablolar_tutarli():
    assert len(kartlar.KART_185) > 90 and len(kartlar.KART_761) == 44
    for k in hepsi():
        assert k.bolgeler and set(k.bolgeler) <= set(P.YER[k.aile]) and k.led <= len(P.LEDLER[k.aile])
    for z in kartlar.KART_761.values():
        assert set(z.split()) <= set(P.SIRA_761)
    assert set(b for y in P.YER.values() for b in y) | set(P.SIRA_761) - {"JPIPE4", "JPIPE5"} <= set(P.BOLGE_ADI)


def test_sabit_renk_baytlari():
    bos = bytes([0x52]) + bytes(184)
    p = P.paket(kart(), bos, ayar(etki="sabit", renk="#112233", bolgeler={"JRGB1": {"renk": "#FF0000"}}))
    assert p[1:11] == bytes([1, 0xFF, 0, 0, 10 << 2 | 1, 0xFF, 0, 0, 0x80, 0])
    assert p[31:41] == bytes([1, 0x11, 0x22, 0x33, 41, 0x11, 0x22, 0x33, 0x80, 0])
    assert p[74:84] == bytes([1, 0x11, 0x22, 0x33, 41, 0x11, 0x22, 0x33, 0x81, 0])
    for i in range(6):
        assert p[84 + 10 * i] == 1
    assert p[144:184] == bytes(40)                       # bu kartta olmayan LED'ler ve JRGB2


def test_dokunulmayan_baytlar_korunur():
    dolu = bytes([0x52]) + bytes((i * 7 + 3) % 256 for i in range(184))
    for e in P.etkiler(185):
        p = P.paket(kart(), dolu, ayar(etki=e))
        for a, b in ((11, 31), (41, 42), (52, 74), (144, 184)):   # kapaklar, ARGB LED sayıları, Corsair, olmayan LED'ler
            assert p[a:b] == dolu[a:b], (e, a)


def test_gokkusagi_ve_esitleme():
    bos = bytes([0x52]) + bytes(184)
    p = P.paket(kart(), bos, ayar(etki="dalga"))
    assert p[1] == 26 and not p[9] & 0x80 and p[78] & 0x80 and p[82] & 0x31 == 0x31
    p = P.paket(kart(), p, ayar(etki="sabit"))
    assert p[9] & 0x80 and not p[78] & 0x80 and p[82] & 0x30 == 0


def test_kapali_siyah_sabit_renktir():
    p = P.paket(kart(), bytes([0x52]) + bytes(184), ayar(acik=False, etki="dalga"))
    assert p[1:4] == bytes([1, 0, 0]) and p[4] == 0


def test_kalici_bellege_hic_yazilmaz():
    """Son bayt kaydetme bayrağıdır: hangi kart, etki ya da okunan paket olursa olsun 0 (OpenRGB #3536)."""
    for k in hepsi():
        for e in P.etkiler(k.aile):
            p = P.paket(k, bytes([0x52]) + b"\xff" * (k.aile - 1), ayar(etki=e))
            assert len(p) == k.aile and p[0] == 0x52 and p[-1] == 0
    for ad in kartlar.KART_761:
        for e in P.etkiler(761):
            p = P.kurulum(P.kart_bul(761, 0x0DB0, 0x0076, "", ad), ayar(etki=e))
            assert len(p) == 290 and p[0] == 0x50 and p[-1] == 0
    with pytest.raises(aygit.Hata):
        aygit.Aygit._yaz(-1, b"\x52" + b"\x01" * 184)


def test_yanlis_boyda_paket_islenmez():
    for kotu in (bytes(185), bytes([0x52]) + bytes(161), b""):
        with pytest.raises(ValueError):
            P.paket(kart(), kotu, ayar())


def test_bolgelere_ayri_etki():
    """Kart üstü ışıklarla aynı görünümde olmayan 12V başlık onu izlemez; aynıysa izler."""
    bos = bytes([0x52]) + bytes(184)
    p = P.paket(kart(), bos, ayar(etki="dalga", bolgeler={"JRGB1": {"etki": "nefes", "hiz": 0}, "JRAINBOW1": {"etki": "meteor"}}))
    assert (p[1], p[31], p[42], p[74]) == (2, 7, 26, 26) and not p[78] & 0x80
    assert P.paket(kart(), bos, ayar(etki="dalga", bolgeler={"JRAINBOW1": {"etki": "meteor"}}))[78] & 0x80
    y = P.kart_bul(761, 0x0DB0, 0x0076, "", "MAG X870 TOMAHAWK WIFI (MS-7E51)")
    p = P.kurulum(y, ayar(etki="sabit", bolgeler={"JAF": {"etki": "nefes"}}))
    assert p[1] == 2 and p[16 * P.SIRA_761.index("JAF") + 1] == 4


def test_ayar_duzelt():
    a = P.ayar_duzelt({"genel": {"hiz": 99, "parlaklik": -4, "etki": "yok", "renk": "kirmizi"}, "acik": "evet", "izin": ["7C56", 5],
                       "bolgeler": {"JRGB1": {"renk": "#ff00aa"}, "X": {}, "JAF": 3}})
    assert a["genel"] == {"etki": "sabit", "hiz": 2, "parlaklik": 0, "gokkusagi": False, "renk": "#0A84FF"} and a["acik"] is True
    assert set(a["bolgeler"]) == {"JRGB1", "JAF"} and a["bolgeler"]["JRGB1"]["renk"] == "#FF00AA" and a["izin"] == ["7C56"]
    assert P.ayar_duzelt([1]) == P.ayar_duzelt(None) == P.VARSAYILAN
    a["genel"]["hiz"] = 0
    assert P.GORUNUM["hiz"] == 1                         # varsayılan paylaşılmaz


def test_karttan_okunan_ayar_geri_yazilabilir():
    p = P.paket(kart(), bytes([0x52]) + bytes(184), ayar(etki="meteor", hiz=2, parlaklik=6, renk="#10AB20"))
    assert P.ayar_cikar(kart(), p)["genel"] == {"etki": "meteor", "hiz": 2, "parlaklik": 6, "gokkusagi": False, "renk": "#10AB20"}


class SahteAygit(aygit.Aygit):
    """Çekirdek yerine bellekteki kart."""

    def __init__(self, k, surum=0x10, paket=None):
        super().__init__(os.devnull, k)
        self.yazilan, self._s, self._p = [], surum, paket or bytes([0x52]) + bytes(k.aile - 1)

    def _surum_oku(self, fd):
        self.surum = self._s
        return self._s

    def _paket_oku(self, fd):
        return self._p

    def _yaz(self, fd, p):
        self.yazilan.append(p)


def test_onaysiz_ve_eski_yazilimda_yazilmaz(monkeypatch):
    monkeypatch.setattr(aygit, "DENENEN", set())
    a = SahteAygit(kart())
    with pytest.raises(aygit.Hata):
        a.uygula(ayar())
    assert not a.yazilan
    a.uygula(ayar(izin=["7C56"]))
    assert len(a.yazilan) == 2 and all(p[-1] == 0 for p in a.yazilan)
    for s in (0, 5):                                     # okunamadı / 0.5: en az 0.6 gerekir
        a = SahteAygit(kart(), surum=s)
        with pytest.raises(aygit.Hata):
            a.uygula(ayar(izin=["7C56"]))
        assert not a.yazilan


def test_denenmis_kart_sormaz(monkeypatch):
    monkeypatch.setattr(aygit, "DENENEN", {0x7C56})
    assert aygit.Aygit("", kart()).izinli(ayar()) and not aygit.Aygit("", kart(0x7C91)).izinli(ayar())


def test_bul(tmp_path, monkeypatch):
    def ekle(no, kimlik, ad, tanim):
        d = tmp_path / "hidraw" / f"hidraw{no}" / "device"
        d.mkdir(parents=True)
        (d / "uevent").write_text(f"HID_ID={kimlik}\nHID_NAME={ad}\nHID_UNIQ=A02\n")
        (d / "report_descriptor").write_bytes(tanim)
    dmi = tmp_path / "dmi"
    dmi.mkdir()
    (dmi / "board_vendor").write_text("Micro-Star International Co., Ltd.\n")
    (dmi / "board_name").write_text(B550 + "\n")
    monkeypatch.setattr(aygit, "DMI", str(dmi) + "/")
    monkeypatch.setattr(aygit, "SYS", str(tmp_path / "hidraw"))
    ekle(0, "0003:0000046D:0000C53F", "Fare", TANIM)
    ekle(1, "0003:00001462:00003FA4", "MSI Ekran", TANIM)            # MSI ama Mystic Light değil
    assert aygit.bul() is None
    ekle(2, "0003:00001462:00007C56", "MSI MYSTIC LIGHT ", TANIM)
    assert aygit.bul().yol == "/dev/hidraw2"
    (dmi / "board_vendor").write_text("ASUSTeK\n")
    assert aygit.bul() is None


def test_magaza_ve_paketleme():
    from angora import magaza_arka, resmi
    assert "angora-isik" in resmi.UYGULAMALAR
    assert not magaza_arka._KORUMALI.match("angora-isik") and not magaza_arka._KORUMALI.match("angora-posta")
    for ad in ("angora", "angora-masaustu", "angora-isikli", "angora-postaci"):
        assert magaza_arka._KORUMALI.match(ad)


def yardimci():
    import importlib.machinery
    import importlib.util
    y = importlib.machinery.SourceFileLoader("ram_yardimci", os.path.join(EK, "paket", "ram-yardimci"))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader("ram_yardimci", y))
    onceki, sys.dont_write_bytecode = sys.dont_write_bytecode, True
    y.exec_module(m)
    sys.dont_write_bytecode = onceki
    return m


class SahteHat:
    """0x70'te bir ENE modülü olan bellek hattı; her yazmayı kaydeder."""
    ad, yazilan = b"DIMM_LED-0103", []

    def __init__(self, yol, adres):
        if adres != 0x70:
            raise OSError
        self.yazilan = type(self).yazilan = []

    def var(self):
        return True

    def bayt_oku(self, k):
        return k - 0xA0

    def oku(self, k):
        return (self.ad.ljust(16, b"\0")[k - 0x1000] if 0x1000 <= k < 0x1010 else 5 if k == 0x1C02 else 0)

    def yaz(self, k, d):
        self.yazilan.append((k, d))

    def kapat(self):
        pass


def test_ram_yalniz_izinli_kayitlara_yazar():
    y = yardimci()
    m = y.bul(SahteHat, ["x"])
    assert [(a, n) for _, a, n in m] == [("DIMM_LED-0103", 5)]
    for mod in range(1, 14):
        assert y.uygula(m, mod, 2, (1, 2, 3)) == 1
    w = SahteHat.yazilan
    assert w[:3] == [(0x8010, 1), (0x8011, 3), (0x8012, 2)]        # kırmızı, mavi, yeşil
    assert {k for k, _ in w} == set(range(0x8010, 0x8010 + 15)) | {0x8020, 0x8021, 0x8022, 0x8023, 0x80A0}
    assert {d for k, d in w if k == 0x80A0} == {1}                # 0xAA = kalıcı kaydet: hiç gönderilmez


def test_ram_taninmayan_denetleyiciye_yazmaz(monkeypatch):
    y = yardimci()
    monkeypatch.setattr(SahteHat, "ad", b"BASKA-0001")
    m = y.bul(SahteHat, ["x"])
    assert y.uygula(m, 1, 2, (1, 2, 3)) == 0 and SahteHat.yazilan == []
    for a in (0x36, 0x50, 0x57, 0x6F, 0x78):                      # SPD ve ötesi
        with pytest.raises(ValueError):
            y.Hat("/dev/null", a)


@pytest.mark.parametrize("a", [[], ["uygula"], ["uygula", "14", "2", "FF0000"], ["uygula", "0", "2", "FF0000"], ["uygula", "1", "5", "FF0000"],
                               ["uygula", "1", "2", "FF00"], ["uygula", "1", "2", "FF0000", "x"], ["yaz", "0x50"]])
def test_ram_yardimcisi_kotu_istegi_reddeder(a, capsys):
    assert yardimci().main(a) == 2


def test_ram_istegi():
    assert set(ram.MODLAR) == set(P.ETKILER) and all(1 <= m <= 13 for c in ram.MODLAR.values() for m in c)
    assert ram.istek(ayar(renk="#FF8000", parlaklik=5)) == (1, 2, "7F4000")
    assert ram.istek(ayar(etki="nefes", gokkusagi=True, hiz=2)) == (2, 0, "0A84FF")      # nefeste gökkuşağı yok
    assert ram.istek(ayar(etki="meteor", gokkusagi=True))[0] == 8 and ram.istek(ayar(acik=False)) == (1, 2, "000000")
