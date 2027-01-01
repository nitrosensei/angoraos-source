"""Angora Torrent (desktop/programlar/torrent): ayar, IP süzgeci ve motor. Aktarımlar yalnız 127.0.0.1 üzerinde, iki gerçek motor arasında."""
import datetime
import gzip
import os
import sys
import time

import pytest

sys.path.append(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "programlar", "torrent"))
from angora_torrent import ayar, suzgec  # noqa: E402

YEREL = {"listen_interfaces": "127.0.0.1:0", "enable_dht": False, "enable_lsd": False, "enable_upnp": False, "enable_natpmp": False, "allow_multiple_connections_per_ip": True}


def test_ayar_duzeltir():
    a = ayar.duzelt({"indirmeSinir": -5, "port": 99999, "dht": "evet", "takvimBas": "25:00", "takvimGunler": [9, 1, 1, "x"], "oranSinir": float("nan"), "yabanci": 1})
    assert (a["indirmeSinir"], a["port"], a["dht"], a["takvimBas"], a["takvimGunler"], a["oranSinir"]) == (0, 65535, True, "09:00", [1], 0.0)
    assert "yabanci" not in a and a["klasor"] and ayar.duzelt(None)["pex"] is True
    assert ayar.VARSAYILAN["takvimGunler"] == [0, 1, 2, 3, 4]


def test_takvim_gece_yarisini_asar():
    a = ayar.duzelt({"takvim": True, "takvimBas": "22:00", "takvimBit": "06:00", "takvimGunler": [4]})      # cuma gecesi
    t = lambda g, s: ayar.takvimde(a, datetime.datetime(2027, 1, g, s))  # noqa: E731
    assert [t(1, 21), t(1, 23), t(2, 5), t(2, 6), t(2, 23), t(1, 5)] == [False, True, True, False, False, False]


def test_suzgec(tmp_path):
    assert suzgec.satir("001.002.003.004 - 001.002.003.009 , 000 , ad") == ("1.2.3.4", "1.2.3.9")
    assert suzgec.satir("Kötü Ağ:10.0.0.1-10.0.0.9") == ("10.0.0.1", "10.0.0.9")
    assert suzgec.satir("10.1.0.0/16") == ("10.1.0.0", "10.1.255.255") and suzgec.satir("1.2.3.4") == ("1.2.3.4", "1.2.3.4")
    assert [suzgec.satir(x) for x in ("# not", "", "1.2.3.4 - 1.2.3.9 , 200 , izinli", "9.9.9.9-1.1.1.1", "300.1.1.1-301.1.1.1", "merhaba")] == [None] * 6
    with gzip.open(tmp_path / "l.p2p.gz", "wb") as f:
        f.write(b"a:1.1.1.1-1.1.1.2\n\xff\n")
    assert suzgec.oku(str(tmp_path / "l.p2p.gz")) == [("1.1.1.1", "1.1.1.2")]


lt = pytest.importorskip("libtorrent")
from angora_torrent import motor  # noqa: E402


def bekle(kosul, *m, sure=60):
    son = time.time() + sure
    while time.time() < son:
        for x in m:
            x.adim()
        if kosul():
            return True
        time.sleep(0.05)
    return False


class Ortam:
    def __init__(self, tmp, monkeypatch):
        self.tmp, self.mp, self.acik = tmp, monkeypatch, []
        d = tmp / "kaynak" / "Paket"
        (d / "alt").mkdir(parents=True)
        (d / "bir.bin").write_bytes(os.urandom(700_000))
        (d / "alt" / "iki.bin").write_bytes(os.urandom(300_000))
        (d / "uc.txt").write_bytes(b"merhaba" * 100)
        self.kaynak = d
        self.dosya = str(tmp / "p.torrent")
        motor.olustur(str(d), self.dosya, "http://127.0.0.1:1/announce", "açıklama")

    def motor(self, ad, **a):
        self.mp.setenv("XDG_DATA_HOME", str(self.tmp / ("veri-" + ad)))
        m = motor.Motor(dict({"klasor": str(self.tmp / ("inen-" + ad))}, **a), YEREL)
        self.acik.append(m)
        return m

    def tohum(self):
        m = self.motor("A")
        k = m.ekle(motor.torrent_oku(self.dosya), str(self.tmp / "kaynak"), tohum=True)
        assert bekle(lambda: m.durum(k)[0] == "paylasim", m)
        return m, k

    def bagla(self, a, b, k):
        b.es_ekle(k, "127.0.0.1:%d" % a.s.listen_port())


@pytest.fixture
def o(tmp_path, monkeypatch):
    x = Ortam(tmp_path, monkeypatch)
    yield x
    for m in x.acik:
        m.s.pause()


def test_indirme_kapatip_devam_ve_bitis(o):
    a, k = o.tohum()
    b = o.motor("B")
    assert b.ekle(motor.torrent_oku(o.dosya)) == k
    b.sinirla(k, 150, 0)                                  # genel sınır yerel ağdaki eşlere uygulanmaz
    o.bagla(a, b, k)
    assert bekle(lambda: b.durumlar[k].total_done > 200_000, a, b)
    with pytest.raises(motor.Hata, match="zaten"):
        b.ekle(motor.torrent_oku(o.dosya))
    b.kapat()
    yarim = b.durumlar[k].total_done
    b2 = o.motor("B")
    assert list(b2.h) == [k] and bekle(lambda: k in b2.durumlar and b2.durumlar[k].total_done >= min(yarim, 200_000), b2)
    b2.sinirla(k, 0, 0)
    o.bagla(a, b2, k)
    assert bekle(lambda: ("bitti", k, "Paket") in b2.olaylar, a, b2)
    for y in ("bir.bin", "alt/iki.bin", "uc.txt"):
        assert (o.tmp / "inen-B" / "Paket" / y).read_bytes() == (o.kaynak / y).read_bytes()
    assert b2.durum(k)[0] == "paylasim" and b2.kayit[k]["bitti"]
    b2.kapat()
    b3 = o.motor("B")                                     # yeniden açılınca "tamamlandı" bir daha bildirilmez
    assert bekle(lambda: k in b3.durumlar and b3.durumlar[k].is_finished, b3)
    bekle(lambda: False, b3, sure=1)
    assert not [x for x in b3.olaylar if x[0] == "bitti"]


def test_magnet_onizleme_ve_dosya_secimi(o):
    a, k = o.tohum()
    b = o.motor("B")
    assert b.onizle(a.magnet(k)) == k and not b.h
    b.onizleme[k].connect_peer(("127.0.0.1", a.s.listen_port()))
    assert bekle(lambda: ("ustveri", k, "") in b.olaylar, a, b)
    p = b.onizleme_params(k)
    d = {x["yol"]: x["i"] for x in motor.dosya_listesi(p.ti)}
    assert sorted(d) == ["Paket/alt/iki.bin", "Paket/bir.bin", "Paket/uc.txt"]
    sec = [0] * p.ti.num_files()
    sec[d["Paket/uc.txt"]] = 4
    b.ekle(p, oncelikler=sec, etiket="Deneme")            # önizleme silinirken: bitince eklenir
    assert bekle(lambda: k in b.h, b)
    o.bagla(a, b, k)
    assert bekle(lambda: b.durumlar[k].is_finished, a, b)
    assert (o.tmp / "inen-B" / "Paket" / "uc.txt").exists() and not (o.tmp / "inen-B" / "Paket" / "bir.bin").exists()
    b.oncelik(k, [d["Paket/bir.bin"]], 7)                 # sonradan istenen dosya da iner
    assert bekle(lambda: b.h[k].file_progress()[d["Paket/bir.bin"]] == 700_000, a, b)
    assert b.kayit[k]["etiket"] == "Deneme"


def test_tasima_ustune_yazmaz_silme_sinirli(o):
    a, k = o.tohum()
    hedef = o.tmp / "hedef"
    (hedef / "Paket").mkdir(parents=True)
    (hedef / "Paket" / "uc.txt").write_text("benim dosyam")
    a.tasi(k, str(hedef))
    assert bekle(lambda: any(x[0] == "hata" for x in a.olaylar), a)
    assert (hedef / "Paket" / "uc.txt").read_text() == "benim dosyam" and (o.kaynak / "uc.txt").exists()
    (o.kaynak / "baska.txt").write_text("torrentte yok")
    a.sil(k)                                              # yalnız listeden
    bekle(lambda: k not in a._silinince, a)
    assert (o.kaynak / "bir.bin").exists() and not os.path.exists(a._dosya(k))
    a.ekle(motor.torrent_oku(o.dosya), str(o.tmp / "kaynak"), tohum=True)
    a.sil(k, True)
    assert bekle(lambda: not (o.kaynak / "bir.bin").exists(), a)
    assert (o.kaynak / "baska.txt").read_text() == "torrentte yok"


def test_sil_ve_hemen_yeniden_ekle(o):
    a, k = o.tohum()
    a.sil(k)
    a.ekle(motor.torrent_oku(o.dosya), str(o.tmp / "kaynak"))
    assert bekle(lambda: k in a.h and k in a.durumlar and a.durumlar[k].is_finished, a)


def test_durdur_baslat_ve_gorunum(o):
    a, k = o.tohum()
    b = o.motor("B")
    b.ekle(motor.torrent_oku(o.dosya), baslat=False)
    b.sinirla(k, 100, 0)
    assert bekle(lambda: b.durum(k) == ("durdu", "Duraklatıldı"), b)
    b.baslat(k)
    assert bekle(lambda: b.durum(k)[0] == "iniyor", b)
    o.bagla(a, b, k)
    assert bekle(lambda: b.durumlar[k].total_done > 100_000, a, b)
    e = b.esler(k)
    assert e and e[0]["ip"] == "127.0.0.1" and e[0]["istemci"].startswith("Angora") and e[0]["tohum"] and not e[0]["gelen"]
    p = b.parcalar(k, 10)
    assert p["sayi"] > 10 and len(p["kutular"]) == len(p["bulunur"]) == 10 and p["bulunur"][0] == 1
    iz = {x["id"]: x for x in b.izleyiciler(k)}
    assert iz["*dht"]["durum"] == "Açık" and "http://127.0.0.1:1/announce" in iz
    assert b.izleyici_ekle(k, "udp://t.ornek:80/announce çöp javascript:x http://127.0.0.1:1/announce") == 1
    b.izleyici_sil(k, "udp://t.ornek:80/announce")
    assert len(b.izleyiciler(k)) == 4 and b.kalan(b.durumlar[k]) != 0
    b.sirali(k, True)
    assert bekle(lambda: b.durumlar[k].sequential_download, b)
    b.durdur(k)
    assert bekle(lambda: b.durum(k)[0] == "durdu", b)


def test_oran_siniri(o):
    a, k = o.tohum()
    a.alan(k, "oran", 0.5)
    b = o.motor("B")
    b.ekle(motor.torrent_oku(o.dosya))
    o.bagla(a, b, k)
    assert bekle(lambda: a.durum(k)[1] == "Sınıra ulaştı", a, b)
    a.baslat(k)                                           # elle başlatılan yeniden durdurulmaz
    bekle(lambda: False, a, sure=2.5)
    assert a.durum(k)[0] == "paylasim"


def test_izlenen_ve_biten_klasor(o):
    a, k = o.tohum()
    iz = o.tmp / "izlenen"
    iz.mkdir()
    (iz / "x.torrent").write_bytes(open(o.dosya, "rb").read())
    (iz / "bozuk.torrent").write_bytes(b"d4:spam")
    b = o.motor("B", izlenenKlasor=str(iz), bitenKlasor=str(o.tmp / "biten"))
    assert bekle(lambda: k in b.h, b)
    assert bekle(lambda: sorted(os.listdir(iz)) == ["bozuk.torrent.eklendi", "x.torrent.eklendi"], b)
    o.bagla(a, b, k)
    assert bekle(lambda: (o.tmp / "biten" / "Paket" / "bir.bin").exists() and b.durumlar[k].save_path == str(o.tmp / "biten"), a, b)


def test_gecersiz_girdiler(o, tmp_path):
    for s in ("http://ornek.com", "magnet:?xt=urn:btih:zz", "", "a" * 39):
        with pytest.raises(motor.Hata):
            motor.magnet_oku(s)
    assert motor.anahtar(motor.magnet_oku("A" * 40).info_hashes) == "a" * 40
    (tmp_path / "b.torrent").write_bytes(b"<html>")
    for y in ("b.torrent", "yok.torrent"):
        with pytest.raises(motor.Hata):
            motor.torrent_oku(str(tmp_path / y))
    b = o.motor("B")
    with pytest.raises(motor.Hata):
        b.ekle(motor.torrent_oku(o.dosya), "/proc/olmaz")
    with pytest.raises(motor.Hata):
        b.ayarla({"ipSuzgec": o.dosya})
    assert b.ayar["ipSuzgec"] == "" and not b.h
    assert oct(os.stat(os.path.join(b.dizin, "ayar.json")).st_mode & 0o777) == "0o600"


def test_dosya_yollari_klasorden_cikamaz(o):
    fs = lt.file_storage()
    fs.add_file("x/../../kacak.txt", 10)
    t = lt.create_torrent(fs)
    t.set_hash(0, b"0" * 20) if hasattr(t, "set_hash") else None
    ham = lt.bencode({b"info": {b"name": b"../../kacak", b"piece length": 16384, b"pieces": b"0" * 20, b"length": 10}})
    for d in motor.dosya_listesi(lt.load_torrent_buffer(ham).ti):
        assert ".." not in d["yol"].split("/") and not d["yol"].startswith("/")


def test_arabirim_secilince_yalniz_oradan(o):
    b = o.motor("B")
    b.ayar["arabirim"] = "tun9"
    a = {k: v for k, v in b._oturum_ayari().items()}
    b._ek = {}
    a = b._oturum_ayari()
    assert a["listen_interfaces"] == "tun9:%d" % b.ayar["port"] and a["outgoing_interfaces"] == "tun9"
