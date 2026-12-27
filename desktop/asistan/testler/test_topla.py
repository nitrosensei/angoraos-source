"""Toplama becerisi ve geri alınabilir işlem günlüğü: birim + geçici klasörde uçtan uca (gerçek ev klasörüne dokunmaz)."""
import asyncio
import json
import os
import signal
import socket
import subprocess
import sys
import time

import pytest

KOK = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path[:0] = [KOK, os.path.normpath(os.path.join(KOK, "..")), os.path.dirname(os.path.abspath(__file__))]

from angora import islem  # noqa: E402
from angora_asistan import araclar, cekirdek, niyet, topla  # noqa: E402
from test_asistan import SahteOrtam, SIMDI  # noqa: E402

pytestmark = pytest.mark.skipif(not sys.platform.startswith("linux"), reason="renameat2 ve /proc Linux'a özgü")


def yaz(yol, icerik=None, yas=3600):
    icerik = str(yol) if icerik is None else icerik
    yol.write_text(icerik, encoding="utf-8")
    t = time.time() - yas
    os.utime(yol, (t, t))
    return yol


def agac(kok):
    """Göreli yol → içerik (bağlar hedefiyle): önce/sonra karşılaştırması."""
    s = {}
    for d, dizinler, dosyalar in os.walk(kok):
        for a in dizinler + dosyalar:
            y = os.path.join(d, a)
            g = os.path.relpath(y, kok)
            s[g] = "-> " + os.readlink(y) if os.path.islink(y) else "/" if os.path.isdir(y) else open(y, encoding="utf-8").read()
    return s


@pytest.fixture
def ev(tmp_path):
    (tmp_path / "Masaüstü").mkdir()
    return tmp_path


@pytest.fixture
def masa(ev):
    return ev / "Masaüstü"


@pytest.fixture
def y(ev):
    return araclar.Yurutucu(SahteOrtam(ev=str(ev)))


def dizin(ev):
    return str(ev / ".local/share/angora/islemler")


def topla_uygula(y, yer="masaustu"):
    p = y.calistir("klasor_topla", {"yer": yer})
    assert p.kart.get("tur") == "plan", p.metin
    return y.onayla(p.kart["jeton"])


# ── Niyet ───────────────────────────────────────────────────────
@pytest.mark.parametrize("s", [
    "masaüstümü topla", "Masaüstümü topla.", "masaüstümü düzenle", "Masaüstünü temizle", "masaüstünü toplar mısın?",
    "Kuzgun, masaüstümü toparla lütfen", "masa üstümü topla", "MASAÜSTÜMÜ TOPLA", "masaustumu duzenle", "masaüstünü düzene sok",
    "masaüstüm çok dağınık, toplar mısın", "masaüstümdeki dosyaları düzenle", "masaüstündeki her şeyi türlerine göre ayır",
    "hadi masaüstümü güzelce topla", "masaüstümü toplasana",
    "masaüstümü toplayabilir misin", "masaüstümü derle topla", "masaüstümü temizler misin", "masaüstünü organize et",
    "masaüstümü toplamanı istiyorum"])
def test_niyet_masaustu(s):
    n = niyet.coz(s, SIMDI)
    assert n and (n.arac, n.arg) == ("klasor_topla", {"yer": "masaustu"}), s


@pytest.mark.parametrize("s", ["indirilenleri topla", "İndirilenler klasörünü düzenle", "indirilenlerimi temizle",
                               "indirilen dosyaları topla", "indirilenleri toplar mısın", "İNDİRİLENLERİ TOPLA",
                               "indirme klasörünü düzenle", "indirdiklerimi toparla"])
def test_niyet_indirilenler(s):
    n = niyet.coz(s, SIMDI)
    assert n and (n.arac, n.arg) == ("klasor_topla", {"yer": "indirilenler"}), s


@pytest.mark.parametrize("s", [
    "masaüstü bilgisayar topla", "masaüstümü toplama", "masaüstümü nasıl toplarım", "masaüstü resmini düzenle",
    "masaüstü duvar kağıdını temizle", "dün masaüstümü topladım", "masaüstümü kim topladı", "masaüstümü sil",
    "çöpü temizle", "odamı topla", "bu metni düzenle", "indirilenleri aç", "masaüstünü göster", "eşyaları topla",
    "2 ile 3'ü topla", "masaüstümü toplamadan önce bana sor", "belgelerimi topla", "parayı geri al", "siparişi geri al",
    "geri al dersem ne olur", "geri alma", "masaüstümü topla ve bilgisayarı kapatma"])
def test_niyet_yanlis_pozitif(s):
    n = niyet.coz(s, SIMDI)
    assert n is None or n.arac not in ("klasor_topla", "geri_al", "son_islemler"), s


@pytest.mark.parametrize("s,arac", [
    ("geri al", "geri_al"), ("Geri alır mısın?", "geri_al"), ("son işlemi geri al", "geri_al"), ("bunu geri al", "geri_al"),
    ("masaüstümü eski haline getir", "geri_al"), ("son yaptığını geri al", "geri_al"), ("dosyaları eski yerine koy", "geri_al"),
    ("son işlemler", "son_islemler"), ("son işlemleri göster", "son_islemler"), ("neleri geri alabilirim", "son_islemler"),
    ("işlem geçmişini göster", "son_islemler")])
def test_niyet_geri_al(s, arac):
    n = niyet.coz(s, SIMDI)
    assert n and n.arac == arac, s


@pytest.mark.parametrize("s,b", [
    ("evet", "evet"), ("Evet.", "evet"), ("uygula", "evet"), ("tamam uygula", "evet"), ("evet, onaylıyorum", "evet"),
    ("vazgeç", "hayir"), ("hayır", "hayir"), ("uygulama", "hayir"), ("boş ver", "hayir"), ("hayır evet", "hayir"),
    ("tamam", "belirsiz"), ("olur", "belirsiz"), ("evet ama resimler kalsın", None), ("saat kaç", None), ("", None),
    ("teşekkürler", None), ("evet dersem ne olur", None)])
def test_plan_yaniti(s, b):
    assert niyet.plan_yaniti(s) == b


# ── Sınıflandırma ───────────────────────────────────────────────
@pytest.mark.parametrize("ad,klasor", [
    ("tatil.JPG", "Resimler"), ("Ekran Görüntüsü 2026-12-23 14.05.10.png", "Ekran Görüntüleri"), ("Screenshot_1.png", "Ekran Görüntüleri"),
    ("Ekran Kaydı 2026.mp4", "Videolar"), ("şarkı.flac", "Müzik"), ("yedek.tar.gz", "Arşivler"), ("vlc.deb", "Kurulum Dosyaları"),
    ("dilekçe.udf", "Belgeler"), ("FATURA.PDF", "Belgeler"), ("anahtar teslim proje.pdf", "Belgeler")])
def test_tur(ad, klasor):
    assert topla.tur(ad) == (klasor, "")


@pytest.mark.parametrize("ad,neden", [
    ("Şifrelerim.txt", "hassas"), ("PAROLALAR.xlsx", "hassas"), ("kasa.kdbx", "hassas"), ("Chrome Passwords.csv", "hassas"),
    ("sunucu.pem", "hassas"), ("id_rsa", "hassas"), ("github-recovery-codes.txt", "hassas"), ("anahtarlar.csv", "hassas"),
    ("client_secret_12.json", "hassas"), ("e-imza yedek.zip", "hassas"), ("film.mkv.part", "acik"), ("x.crdownload", "acik"),
    ("~$rapor.docx", "acik"), ("Firefox.desktop", "kisayol"), (".gizli.png", "gizli"), ("uzantisiz", "bilinmeyen"), ("kod.xyz", "bilinmeyen")])
def test_dokunulmayan_ad(ad, neden):
    assert topla.tur(ad) == ("", neden)


def test_gorunen_ad_hilesi():
    assert topla.gorunen("fatura\u202egpj.exe") == "fatura?gpj.exe"
    assert topla.gorunen("a\nb.txt") == "a?b.txt"
    assert topla.gorunen(os.fsdecode(b"bozuk\xff.txt")).endswith(".txt")


# ── Plan ────────────────────────────────────────────────────────
def test_plan_degistirmez_ve_korur(ev, masa, y, monkeypatch):
    yaz(masa / "özgeçmiş.pdf")
    yaz(masa / "yeni.pdf", yas=5)
    yaz(masa / "film.mkv")
    yaz(masa / "film.mkv.part")
    yaz(masa / "tez.odt")
    yaz(masa / ".~lock.tez.odt#")
    yaz(masa / "Parolalar.txt")
    yaz(masa / "Firefox.desktop")
    (masa / "Proje").mkdir()
    (masa / "Proje" / ".git").mkdir()
    dis = yaz(ev / "dis.pdf")
    os.symlink(dis, masa / "bag.pdf")
    os.symlink(ev, masa / "bagklasor")
    os.mkfifo(masa / "boru.pdf")
    s = socket.socket(socket.AF_UNIX)
    monkeypatch.chdir(masa)
    s.bind("soket.pdf")
    with open(yaz(masa / "acik.pdf")) as _, subprocess.Popen(["sleep", "30"], stdin=open(masa / "acik.pdf")) as p:
        r = y.calistir("klasor_topla", {"yer": "masaustu"})
        p.kill()
    s.close()
    assert [d["ad"] for g in r.kart["gruplar"] for d in g["dosyalar"]] == ["özgeçmiş.pdf"]
    kalan = {k["kod"]: k["sayi"] for k in r.kart["kalan"]}
    assert kalan == {"hassas": 1, "acik": 5, "klasor": 1, "kisayol": 1, "bag": 2, "bilinmeyen": 2, "gizli": 1}
    assert not os.path.exists(dizin(ev)) and not (masa / "Belgeler").exists()
    assert "özgeçmiş" not in r.metin and "Parola" not in r.metin          # yazı geçmişe ve modele gider


def test_plan_reddedilen_klasorler(ev, masa, y):
    yaz(masa / "a.pdf")
    (masa / ".git").mkdir()
    assert "git deposu" in y.calistir("klasor_topla", {"yer": "masaustu"}).metin
    os.rmdir(masa / ".git")
    (ev / ".config").mkdir()
    (ev / ".config/user-dirs.dirs").write_text('XDG_DESKTOP_DIR="$HOME/"\n')
    assert "ev klasörünün kendisi" in y.calistir("klasor_topla", {"yer": "masaustu"}).metin
    assert y.calistir("klasor_topla", {"yer": "/etc"}).hata
    assert "bulamadım" in y.calistir("klasor_topla", {"yer": "indirilenler"}).metin


def test_bos_masaustu(y):
    r = y.calistir("klasor_topla", {"yer": "masaustu"})
    assert "toplanacak bir şey yok" in r.metin and not r.kart and not r.hata


def test_satir_cikarma_ve_vazgec(ev, masa, y):
    for a in ("a.pdf", "b.pdf", "c.png"):
        yaz(masa / a)
    once = agac(masa)
    p = y.calistir("klasor_topla", {"yer": "masaustu"})
    y.reddet(p.kart["jeton"])
    assert y.onayla(p.kart["jeton"]).hata and agac(masa) == once
    p = y.calistir("klasor_topla", {"yer": "masaustu"})
    no = {d["ad"]: d["no"] for g in p.kart["gruplar"] for d in g["dosyalar"]}
    y.plan_sec(p.kart["jeton"], [no["a.pdf"], no["c.png"], 99, -1], False)
    y.plan_sec(p.kart["jeton"], [no["c.png"]], True)
    assert y.plan_cikan(p.kart["jeton"]) == [no["a.pdf"]]
    y.onayla(p.kart["jeton"])
    assert sorted(a for a in agac(masa) if "." in a) == ["Belgeler/b.pdf", "Resimler/c.png", "a.pdf"]


def test_plan_suresi_ve_tek_kullanim(masa, y, monkeypatch):
    yaz(masa / "a.pdf")
    p = y.calistir("klasor_topla", {"yer": "masaustu"})
    assert y.bekleyen_var()
    monkeypatch.setattr(y, "PLAN_OMRU", -1)
    assert not y.bekleyen_var()
    assert "süresi geçti" in y.onayla(p.kart["jeton"]).metin and (masa / "a.pdf").exists()


# ── Uygula + geri al ────────────────────────────────────────────
def test_uctan_uca(ev, masa, y):
    (ev / "İndirilenler").mkdir()
    ind = ev / "İndirilenler"
    for a in ("ığüşöç İĞÜŞÖÇ.pdf", "e\u0301 nfd.png", "boşluk  çift.txt", "'tırnak\" & <b>.docx", "yeni\nsatır.pdf"):
        yaz(ind / a)
    yaz(ind / os.fsdecode(b"bozuk\xff.pdf"), "b")
    once = agac(ind)
    r = topla_uygula(y, "indirilenler")
    assert r.metin == "6 dosya 2 klasöre taşındı."
    assert (ind / "Belgeler" / "ığüşöç İĞÜŞÖÇ.pdf").exists()
    j = os.listdir(dizin(ev))
    assert os.stat(dizin(ev)).st_mode & 0o777 == 0o700
    assert all(os.stat(os.path.join(dizin(ev), a)).st_mode & 0o777 == 0o600 for a in j)
    l = y.calistir("son_islemler", {}).kart["liste"]
    assert (l[0]["durum"], l[0]["tasinan"]) == ("uygulandi", 6)
    g = y.calistir("geri_al", {})
    assert g.metin == "6 dosya eski yerine döndü." and agac(ind) == once          # klasörler de kalktı
    assert y.calistir("son_islemler", {}).kart["liste"][0]["durum"] == "geri_alindi"
    assert y.calistir("geri_al", {}).metin == "Geri alınacak bir işlem yok."


def test_cakisma(ev, masa, y):
    (masa / "Belgeler").mkdir()
    yaz(masa / "Belgeler" / "rapor.pdf", "eski")
    yaz(masa / "Belgeler" / "rapor (2).pdf", "eski2")
    yaz(masa / "rapor.pdf", "yeni")
    (masa / "Arşivler").mkdir()
    yaz(masa / "Arşivler" / "y.tar.gz", "eski")
    yaz(masa / "y.tar.gz", "yeni")
    once = agac(masa)
    topla_uygula(y)
    s = agac(masa)
    assert s["Belgeler/rapor.pdf"] == "eski" and s["Belgeler/rapor (2).pdf"] == "eski2"
    assert s["Belgeler/rapor (3).pdf"] == "yeni" and s["Arşivler/y (2).tar.gz"] == "yeni"
    y.calistir("geri_al", {})
    assert agac(masa) == once                                                      # önceden var olan klasörler kaldı


def test_var_olan_klasor_adi_yeniden_kullanilir(masa, y):
    (masa / "resimler").mkdir()
    yaz(masa / "a.png")
    topla_uygula(y)
    assert (masa / "resimler" / "a.png").exists() and not (masa / "Resimler").exists()


def test_yarista_dolan_hedef_ezilmez(ev, masa, y, monkeypatch):
    """Ad, denetimden sonra dolarsa: çekirdek reddeder, yeni ad önce günlüğe yazılır."""
    yaz(masa / "a.pdf", "benim")
    asil, ilk = islem._tasi, [True]

    def araya_gir(kfd, ka, hfd, ha):
        if ilk.pop() if ilk else False:
            yaz(masa / "Belgeler" / "a.pdf", "baskasinin")
        return asil(kfd, ka, hfd, ha)
    monkeypatch.setattr(islem, "_tasi", araya_gir)
    topla_uygula(y)
    s = agac(masa)
    assert s["Belgeler/a.pdf"] == "baskasinin" and s["Belgeler/a (2).pdf"] == "benim"
    y.calistir("geri_al", {})
    assert agac(masa) == {"a.pdf": "benim", "Belgeler": "/", "Belgeler/a.pdf": "baskasinin"}


def test_plandan_sonra_degisen_kaynak(masa, y):
    for a in ("degisen.pdf", "silinen.pdf", "yerinegecen.pdf", "bagolan.pdf", "saglam.pdf"):
        yaz(masa / a)
    p = y.calistir("klasor_topla", {"yer": "masaustu"})
    yaz(masa / "degisen.pdf", "daha uzun yeni içerik")
    os.unlink(masa / "silinen.pdf")
    yaz(masa / "gecici", "x")
    os.replace(masa / "gecici", masa / "yerinegecen.pdf")
    os.unlink(masa / "bagolan.pdf")
    os.symlink("/etc/passwd", masa / "bagolan.pdf")
    r = y.onayla(p.kart["jeton"])
    assert r.metin == "1 dosya 1 klasöre taşındı. 4 dosyaya dokunmadım."
    assert os.listdir(masa / "Belgeler") == ["saglam.pdf"] and os.path.islink(masa / "bagolan.pdf")


def test_denetimle_tasima_arasinda_degisen(masa, y, monkeypatch):
    yaz(masa / "a.pdf", "planlanan")
    asil, ilk = islem._tasi, [True]

    def araya_gir(kfd, ka, hfd, ha):
        if ilk and ilk.pop():
            yaz(masa / "sahte", "sahte")
            os.replace(masa / "a.pdf", masa / "planlanan.xyz")
            os.replace(masa / "sahte", masa / "a.pdf")
        return asil(kfd, ka, hfd, ha)
    monkeypatch.setattr(islem, "_tasi", araya_gir)
    r = topla_uygula(y)
    assert "değiştirildi" in r.kart["atlanan"][0]["neden"] and not r.kart["geriAlinabilir"]
    assert agac(masa) == {"a.pdf": "sahte", "planlanan.xyz": "planlanan"}


def test_sembolik_bag_saldirisi(ev, masa, y):
    """Hedef klasör ya da kök bağa çevrilirse dışarı hiçbir şey çıkmaz: plandan önce, sonra ve geri alırken."""
    kurban = ev / "kurban"
    kurban.mkdir()
    yaz(masa / "a.pdf", "a")
    os.symlink(kurban, masa / "Belgeler")
    r = y.calistir("klasor_topla", {"yer": "masaustu"})
    assert "toplanacak bir şey yok" in r.metin
    os.unlink(masa / "Belgeler")
    p = y.calistir("klasor_topla", {"yer": "masaustu"})
    os.symlink(kurban, masa / "Belgeler")
    r = y.onayla(p.kart["jeton"])
    assert "gerçek bir klasör değil" in r.kart["atlanan"][0]["neden"] and os.listdir(kurban) == []
    os.unlink(masa / "Belgeler")
    topla_uygula(y)
    os.rename(masa / "Belgeler", ev / "kacirilan")
    os.symlink(ev / "kacirilan", masa / "Belgeler")
    r = y.calistir("geri_al", {})
    assert r.kart["atlananSayi"] == 1 and os.listdir(ev / "kacirilan") == ["a.pdf"]
    os.unlink(masa / "Belgeler")
    os.rename(ev / "kacirilan", masa / "Belgeler")
    os.rename(masa, ev / "asil")
    os.symlink(ev / "asil", masa)
    kim = islem.liste(dizin(ev))[0]["id"]
    assert y.calistir("geri_al", {"id": kim}).hata and (ev / "asil/Belgeler/a.pdf").exists()


def test_sahte_gunluk_disari_cikaramaz(ev, masa):
    """Günlüğe elle '..' yazılsa bile okunmaz."""
    os.makedirs(dizin(ev))
    kurban = yaz(ev / "kurban.txt")
    ad = f"{int(time.time())}-aaaaaaaa"
    with open(os.path.join(dizin(ev), ad + ".jsonl"), "w") as f:
        f.write(json.dumps({"t": "baslik", "ad": "x", "beceri": "x", "kok": str(masa), "zaman": 1,
                            "adimlar": [["a.txt", "../kurban.txt", islem.kimlik(os.stat(kurban))]]}) + "\n")
    with pytest.raises(islem.IslemHatasi):
        islem.geri_al(dizin(ev), ad)
    with pytest.raises(islem.IslemHatasi):
        islem.geri_al(dizin(ev), "../../x")
    assert kurban.exists()


def test_geri_alma_catismalari(ev, masa, y):
    for a in ("duzenlenen", "silinen", "tasinan", "eskiyeridolu", "saglam", "acik"):
        yaz(masa / f"{a}.pdf", a)
    topla_uygula(y)
    b = masa / "Belgeler"
    yaz(b / "duzenlenen.pdf", "kullanıcı bunu düzenledi")
    os.unlink(b / "silinen.pdf")
    os.rename(b / "tasinan.pdf", ev / "tasinan.pdf")
    yaz(masa / "eskiyeridolu.pdf", "sonradan gelen")
    with subprocess.Popen(["sleep", "30"], stdin=open(b / "acik.pdf")) as p:
        r = y.calistir("geri_al", {})
        p.kill()
    neden = {a["ad"]: a["neden"] for a in r.kart["atlanan"]}
    assert "değiştirilmiş" in neden["duzenlenen.pdf"] and "yeni yerinde yok" in neden["silinen.pdf"]
    assert "yeni yerinde yok" in neden["tasinan.pdf"] and "başka bir dosya" in neden["eskiyeridolu.pdf"]
    assert "açık" in neden["acik.pdf"] and r.kart["donen"] == 1
    assert agac(masa) == {"saglam.pdf": "saglam", "eskiyeridolu.pdf": "sonradan gelen", "Belgeler": "/",
                          "Belgeler/duzenlenen.pdf": "kullanıcı bunu düzenledi", "Belgeler/eskiyeridolu.pdf": "eskiyeridolu",
                          "Belgeler/acik.pdf": "acik"}
    i = islem.liste(dizin(ev))[0]
    assert i["durum"] == "kismen"
    os.unlink(masa / "eskiyeridolu.pdf")                                           # engel kalkınca yeniden denenir
    assert y.calistir("geri_al", {"id": i["id"]}).kart["donen"] == 2


KESEN = """
import os, signal, sys
sys.path[:0] = {yollar!r}
from angora import islem
from angora_asistan import topla
asil, n = islem._tasi, [0]
def kes(*a):
    if {once} and n[0] == {k}: os.kill(os.getpid(), signal.SIGKILL)
    asil(*a); n[0] += 1
    if not {once} and n[0] == {k}: os.kill(os.getpid(), signal.SIGKILL)
islem._tasi = kes
if {geri!r}: islem.geri_al({dizin!r}, {geri!r})
else: topla.plan_yap({ev!r}, "masaustu").uygula({dizin!r})
"""


def kes(ev, k, once, geri=""):
    kod = KESEN.format(yollar=[KOK, os.path.dirname(KOK)], k=k, once=once, geri=geri, ev=str(ev), dizin=dizin(ev))
    assert subprocess.run([sys.executable, "-c", kod]).returncode == -signal.SIGKILL


@pytest.mark.parametrize("once", [True, False])
def test_yarida_kesilme(ev, masa, y, once):
    """SIGKILL, taşımadan hemen önce ve hemen sonra (sonuç satırı yazılamadan); sonra geri almanın ortasında."""
    for i in range(10):
        yaz(masa / f"d{i}.pdf", str(i))
    asil = agac(masa)
    kes(ev, 4, once)
    assert len(os.listdir(masa / "Belgeler")) == 4
    gun = [a for a in os.listdir(dizin(ev)) if a.endswith(".jsonl")]
    with open(os.path.join(dizin(ev), gun[0]), "ab") as f:
        f.write(b'{"t": "sonu')                                                    # yarım kalmış son satır
    r = y.islemleri_toparla()
    assert "yarıda kesilmişti: 4 dosya" in r.metin and y.islemleri_toparla() is None
    i = islem.liste(dizin(ev))[0]
    assert (i["durum"], i["tasinan"]) == ("yarim", 4)
    kes(ev, 2, once, geri=i["id"])
    assert len(os.listdir(masa / "Belgeler")) == 2
    assert not y.calistir("geri_al", {"id": i["id"]}).kart["atlananSayi"]
    assert agac(masa) == asil and islem.liste(dizin(ev))[0]["durum"] == "geri_alindi"


def test_gunluk_yazilamazsa_tasima_yok(ev, masa, y, monkeypatch):
    yaz(masa / "a.pdf")

    def dolu(*a, **k):
        raise OSError(28, "dolu")
    monkeypatch.setattr(islem._Gunluk, "yaz", dolu)
    r = topla_uygula(y)
    assert r.hata and "günlüğü yazılamadı" in r.metin and (masa / "a.pdf").exists()


def test_desteklenmeyen_disk(masa, y, monkeypatch):
    yaz(masa / "a.pdf")

    def yok(*a):
        raise islem.IslemHatasi("bu disk güvenli taşımayı desteklemiyor")
    monkeypatch.setattr(islem, "_tasi", yok)
    r = topla_uygula(y)
    assert not r.kart["geriAlinabilir"] and (masa / "a.pdf").exists() and not (masa / "Belgeler").exists()


def test_bin_dosya(ev, masa, y):
    uz = ["pdf", "png", "mp4", "zip", "deb", "mp3"]
    for i in range(1000):
        yaz(masa / f"dosya {i}.{uz[i % 6]}", str(i))
    once, t = agac(masa), time.monotonic()
    assert topla_uygula(y).metin == "1000 dosya 6 klasöre taşındı."
    assert y.calistir("geri_al", {}).kart["donen"] == 1000
    sure = time.monotonic() - t
    print(f"1000 dosya topla + geri al: {sure:.2f} sn")
    assert agac(masa) == once and sure < 20


def test_saklama_ve_eski_islem(ev, masa, y):
    yaz(masa / "a.pdf")
    topla_uygula(y)
    d = dizin(ev)
    ad = next(a for a in os.listdir(d) if a.endswith(".jsonl"))
    eski = int(time.time()) - 2 * 86400
    s = open(os.path.join(d, ad)).read().split("\n")
    b = json.loads(s[0])
    b["zaman"] = eski
    open(os.path.join(d, ad), "w").write("\n".join([json.dumps(b)] + s[1:]))
    r = y.calistir("geri_al", {})                                                   # eski iş sözle geri alınmaz, listelenir
    assert r.kart["tur"] == "islemler" and (masa / "Belgeler/a.pdf").exists()
    os.rename(os.path.join(d, ad), os.path.join(d, f"{int(time.time()) - 31 * 86400}-{ad[-14:]}"))
    islem.toparla(d)
    assert not [a for a in os.listdir(d) if a.endswith(".jsonl")] and (masa / "Belgeler/a.pdf").exists()


# ── Model sınırı ────────────────────────────────────────────────
def test_modele_ad_gitmez_ve_onaylayamaz(ev, masa, y):
    yaz(masa / "çok özel dosya.pdf")
    gorulen = []

    async def sohbet(ayar, msgs, tools, parca):
        gorulen.append(json.dumps([msgs, tools], ensure_ascii=False))
        return cekirdek._BasitYanit("", [{"id": "1", "name": "geri_al", "arguments": "{}"},
                                         {"id": "2", "name": "klasor_topla", "arguments": '{"yer": "masaustu"}'}])
    b = cekirdek.Beyin(y, ayar_oku=lambda: {"arka_uc": "ag", "ag_adres": "http://x", "ag_model": "m"}, sohbet=sohbet)
    r = asyncio.run(b.isle("ortalık karıştı şu ekranı bir hale yola koysak"))
    assert r["kaynak"] == "model" and r["kartlar"][-1]["tur"] == "plan" and "Uygulayayım mı" in r["metin"]
    assert len(gorulen) == 1 and "özel dosya" not in gorulen[0] + json.dumps(b.gecmis, ensure_ascii=False)
    assert r["kartlar"][-1]["jeton"] not in json.dumps(b.gecmis)
    assert '"geri_al"' not in gorulen[0] and (masa / "çok özel dosya.pdf").exists()


# ── Hizmet: söz ile onay yalnız plan ekrandayken ────────────────
@pytest.fixture
def arka(ev, monkeypatch):
    monkeypatch.setenv("QT_QPA_PLATFORM", "offscreen")
    pytest.importorskip("PySide6.QtQuick")
    from PySide6.QtGui import QGuiApplication
    from angora_asistan import hizmet
    uyg = QGuiApplication.instance() or QGuiApplication([])
    monkeypatch.setattr(hizmet.gecmis, "DOSYA", str(ev / "gecmis.jsonl"))
    a = hizmet.AsistanArka(SahteOrtam(ev=str(ev)))
    a.d = dict(a.d, arka_uc="kapali", sesli_yanit=False)
    a.uyg = uyg
    a.goster()
    yield a
    a.kapanis()


def bekle(a):
    son = time.monotonic() + 5
    while time.monotonic() < son:
        a.uyg.processEvents()
        if a._durum == "bos" and a._gorev is None:
            return
    raise AssertionError("bitmedi")


def sor(a, s, sesle=False):
    a._gonder(s, sesle)
    bekle(a)


def test_soz_ile_onay(arka, masa):
    yaz(masa / "a.pdf")
    sor(arka, "evet")
    assert (masa / "a.pdf").exists()                                               # plan yok: evet bir şey yapmaz
    sor(arka, "masaüstümü topla")
    sor(arka, "tamam")
    assert (masa / "a.pdf").exists() and "uygula" in arka._konusma[-1]["metin"]
    sor(arka, "evet")
    assert (masa / "Belgeler/a.pdf").exists()
    kim = arka._konusma[-1]["kartlar"][0]["id"]
    arka.geriAl(kim)
    bekle(arka)
    assert (masa / "a.pdf").exists()
    assert [k["durum"] for m in arka._konusma for k in m["kartlar"] if k["tur"] == "islem"] == ["geri_alindi"]


def test_plan_ekranda_degilken_evet_gecersiz(arka, masa):
    yaz(masa / "a.pdf")
    for arada in (arka.kapat, lambda: sor(arka, "saat kaç"), arka.yeniKonusma):
        arka.goster()
        sor(arka, "masaüstümü topla")
        arada()
        arka.goster()
        sor(arka, "evet")
        assert (masa / "a.pdf").exists()
    arka._gonder("masaüstümü topla", False)                                        # plan gelirken pencere kapandı
    arka.kapat()
    bekle(arka)
    arka.goster()
    sor(arka, "evet")
    assert (masa / "a.pdf").exists()


def test_sesle_vazgec_pencereyi_kapatmaz(arka, masa):
    yaz(masa / "a.pdf")
    sor(arka, "masaüstümü topla")
    arka._dinleme += 1
    arka._dikte_bitti(arka._dinleme, "Vazgeç.", "")
    assert arka._gorunur and arka._konusma[-1]["metin"] == "Peki, hiçbir şeye dokunmadım." and (masa / "a.pdf").exists()
