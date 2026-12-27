"""Posta (desktop/ekler/posta): ileti çözme, güvenli gösterim, IMAP ayrıştırma, yerel depo. Ağ kullanmaz."""
import os
import sys
import time

import pytest

EK = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ekler", "posta")
sys.path.append(EK)

from posta import depo, ileti, saglayici, sunucu  # noqa: E402


def html_ileti(govde, ek=""):
    return ("From: =?utf-8?Q?Ay=C5=9Fe?= <ayse@ornek.example>\r\nTo: b@ornek.example\r\nSubject: x\r\n" + ek
            + "Content-Type: text/html; charset=utf-8\r\n\r\n" + govde).encode()


@pytest.mark.parametrize("kotu", [
    '<script>alert(1)</script>', '<img src=x onerror=alert(1)>', '<svg><script>alert(1)</script></svg>', '<iframe src="https://a.example"></iframe>',
    '<a href="javascript:alert(1)">x</a>', '<a href=" jAvA\tscript:alert(1)">x</a>', '<form action="https://a.example"><input name=p></form>',
    '<meta http-equiv="refresh" content="0;url=https://a.example">', '<base href="https://a.example/">', '<object data="file:///etc/passwd"></object>',
    '<link rel="stylesheet" href="https://a.example/a.css">', '<a href="file:///etc/passwd">x</a>', '<img src="file:///etc/passwd">',
    '</body></html><script>alert(1)</script>', '<div style="width:expression(alert(1))">x</div>', '<style></style><script>alert(1)</script></style>'])
def test_zararli_html_ayiklanir(kotu):
    b = ileti.goster(html_ileti("<p>merhaba</p>" + kotu))["html"]
    govde = b[b.index("<body"):].lower()
    assert "merhaba" in govde
    for yasak in ("<script", "onerror", "<iframe", "javascript:", "<form", "<input", "http-equiv", "<base", "<object", "<link", "file:", "expression("):
        assert yasak not in govde, yasak


def test_uzak_resim_engellenir_ve_izinle_gelir():
    ham = html_ileti('<p>a</p><img src="https://iz.example/p.gif"><div style="background:url(https://iz.example/b.png)">x</div>')
    k = ileti.goster(ham)
    assert k["uzak"] >= 1 and "img-src data:;" in k["html"]
    a = ileti.goster(ham, uzak_izin=True)
    assert "https://iz.example/p.gif" in a["html"] and "img-src data: https: http:" in a["html"] and "script-src" not in a["html"]


def test_supheli_baglanti():
    g = ileti.goster(html_ileti('<a href="https://kotu.example/giris">https://www.bankam.com.tr</a> <a href="https://bankam.com.tr/x">www.bankam.com.tr</a> <a href="https://a.example">Tıklayın</a>'))
    assert g["supheli"] == ["https://kotu.example/giris"]


def test_bicimsiz_html_temayi_izler():
    assert ileti.goster(html_ileti("<div>Selam <b>x</b></div>"), koyu=True)["duz"]
    assert not ileti.goster(html_ileti('<table bgcolor="#fff"><tr><td>x</td></tr></table>'), koyu=True)["duz"]


def test_olustur_ve_coz():
    ham = ileti.olustur(("Ayşe Yılmaz", "ayse@ornek.example"), [("Çağrı Öz", "c@ornek.example")], "Ğüşiöç konusu", "<div>Gövde <b>kalın</b></div>",
                        [("", "d@ornek.example")], [("", "gizli@ornek.example")], [], "<a@b>", ["<z@b>"], "")
    d = ileti.coz(ham)
    assert d["konu"] == "Ğüşiöç konusu" and d["kimden"] == [("Ayşe Yılmaz", "ayse@ornek.example")] and d["kime"] == [("Çağrı Öz", "c@ornek.example")]
    assert "Gövde kalın" in d["duz"] and "<b>kalın</b>" in d["html"] and d["yanitlanan"] == "<a@b>"
    assert b"gizli@" not in ham and b"\n" not in ham.replace(b"\r\n", b"")
    taslak = ileti.olustur(("A", "a@b.example"), [], "", "", [], [("", "gizli@ornek.example")], [], "", [], "", True)
    assert ileti.coz(taslak)["bcc"] == [("", "gizli@ornek.example")]


def test_baslik_eklenemez():
    ham = ileti.olustur(("A", "a@b.example"), [("X\r\nBcc: k@k.example", "c@b.example")], "konu\r\nBcc: kotu@k.example", "<div>x</div>", [], [], [], "", [], "")
    baslik = ham.split(b"\r\n\r\n")[0]
    assert not [s for s in baslik.split(b"\r\n") if s.lower().startswith(b"bcc:")]


def test_ek_adi_dizin_disina_cikamaz():
    for ad in ("../../etc/passwd", "/etc/passwd", "a\x00b", "..", "", "c\\..\\d.exe", "x\n.pdf"):
        g = ileti.guvenli_ad(ad)
        assert g and "/" not in g and "\x00" not in g and "\n" not in g and g not in (".", "..") and not g.startswith(".")


def test_bozuk_ileti_cokmez():
    for ham in (b"", b"\xff\xfe\x00", b"Subject: =?utf-8?B?####?=\r\n\r\nx", b"Content-Type: multipart/mixed\r\n\r\nx",
                b"Content-Type: text/html; charset=yok-boyle\r\n\r\n<p>\xe7", b"Date: yarin\r\nFrom: <<>>\r\n\r\n"):
        ileti.coz(ham)
        assert ileti.goster(ham)["html"]


def test_utf7():
    for ad in ("Gelen", "İş Dosyaları", "A&B", "日本", "Taslak & Öğe"):
        assert sunucu.utf7_coz(sunucu.utf7(ad)) == ad
    assert sunucu.utf7_coz("&bad") and sunucu.utf7("A&B") == "A&-B"


def test_bilinen_saglayicilar_sifreli():
    for e in ("a@gmail.com", "a@icloud.com", "a@yandex.com.tr", "a@hotmail.com"):
        s = saglayici.bul(e)
        assert s["imap"]["guvenlik"] in ("ssl", "starttls") and s["smtp"]["guvenlik"] in ("ssl", "starttls") and s["kullanici"] == e
    assert saglayici.bul("a@hotmail.com")["microsoft"]
    for kotu in ("a", "a@", "@b.com", "a b@c.com", "a@b", "a@b.com\r\nX: y"):
        assert not saglayici.adres_gecerli(kotu), kotu


def test_katalog_yalniz_sifreli_baglanti():
    x = """<clientConfig version="1.1"><emailProvider id="o"><incomingServer type="imap"><hostname>imap.o.example</hostname><port>143</port>
    <socketType>plain</socketType><username>%EMAILADDRESS%</username></incomingServer><outgoingServer type="smtp"><hostname>smtp.o.example</hostname>
    <port>25</port><socketType>plain</socketType><username>%EMAILADDRESS%</username></outgoingServer></emailProvider></clientConfig>"""
    assert not saglayici.katalog_coz(x, "a@o.example")
    s = saglayici.katalog_coz(x.replace("plain", "SSL").replace("143", "993").replace(">25<", ">465<"), "a@o.example")
    assert s["imap"] == {"sunucu": "imap.o.example", "port": 993, "guvenlik": "ssl"} and s["kullanici"] == "a@o.example"


def test_depo(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    monkeypatch.setenv("HOME", str(tmp_path))
    d = depo.Depo()
    d.adres_ekle("Ayşe Yılmaz", "ayse@ornek.example", 1)
    d.adres_ekle("Işık", "isik@ornek.example", 5)
    assert [x["eposta"] for x in d.adres_ara("AYŞ")] == ["ayse@ornek.example"]
    assert d.adres_ara("%") == [] and d.adres_ara("işi") == [] or d.adres_ara("isik")
    d.hesap_sil("yok")


def test_arka_yardimcilari():
    pytest.importorskip("PySide6.QtWebEngineQuick")
    import datetime
    from posta import arka
    c = datetime.date(2026, 12, 23)

    def g(*a):
        return time.mktime(datetime.datetime(*a, 12).timetuple())
    assert [arka.bolum(g(2026, 12, n), c) for n in (23, 22, 21, 20, 13)] == ["Bugün", "Dün", "Bu Hafta", "Geçen Hafta", "Aralık"]
    assert arka.bolum(g(2025, 11, 3), c) == "Kasım 2025"
    class Bos:
        _bos_yazi = staticmethod(lambda: {"kime": "", "govde": ""})
    for u in ("mailto:ali@o.example?subject=Selam%20Ali&attach=/etc/passwd", "mailto:///ali@o.example?subject=Selam%20Ali", "mailto:/ali@o.example?subject=Selam%20Ali"):
        y = arka.PostaArka.mailto(Bos, u)
        assert (y["kime"], y["konu"]) == ("ali@o.example", "Selam Ali") and "passwd" not in str(y)
    a = arka.PostaArka._alici
    assert a('"Öz, Ali" <ali@o.example>, b@o.example; bozuk') == ([("Öz, Ali", "ali@o.example"), ("", "b@o.example")], ["bozuk"])


def test_yazim_html():
    pytest.importorskip("PySide6.QtGui")
    from PySide6.QtGui import QTextDocument
    from posta import yazim
    b = QTextDocument()
    b.setPlainText("Merhaba <dünya>\nbir\niki")
    yazim.bicim(b, 0, 7, "kalin")
    yazim.liste(b, 17, 21, "sirali")
    assert yazim.html_yaz(b) == "<div><b>Merhaba</b> &lt;dünya&gt;</div><ol><li>bir</li><li>iki</li></ol>"
    yazim.baglanti(b, 0, 7, "javascript:alert(1)", "#00f")
    assert "javascript:alert" not in yazim.html_yaz(b).replace("https://javascript:alert", "")


def test_onde_yalniz_gercekten_acikken(tmp_path, monkeypatch):
    import subprocess
    from posta import bekci
    d = tmp_path / "onde"
    monkeypatch.setattr(depo, "onde_dosyasi", lambda: str(d))
    assert not bekci.uygulama_onde()
    s = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(20)", "posta"])
    try:
        d.write_text(str(s.pid))
        for _ in range(50):
            if bekci.uygulama_onde():
                break
            time.sleep(.05)
        assert bekci.uygulama_onde()
        s.kill()
        time.sleep(.3)                  # beklenmedi: artık (zombi) süreç duruyor, os.kill(pid, 0) hâlâ başarılı
        os.kill(s.pid, 0)
        assert not bekci.uygulama_onde()
    finally:
        s.kill()
        s.wait()
    d.write_text(str(os.getppid()))     # numara başka bir uygulamanın
    assert not bekci.uygulama_onde()
