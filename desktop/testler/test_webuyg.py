import os

from angora import webuyg


def test_adres_duzelt():
    assert webuyg.adres_duzelt("eba.gov.tr") == "https://eba.gov.tr/"
    assert webuyg.adres_duzelt("  https://Mail.Google.com/mail?x=1#a ") == "https://mail.google.com/mail?x=1"
    assert webuyg.adres_duzelt("http://ornek.com.tr/yol") == "http://ornek.com.tr/yol"
    for kotu in ("", "javascript:alert(1)", "file:///etc/passwd", "ftp://x.com", "yerel", "iki kelime.com",
                 "https://kullanici:parola@site.com/"):
        assert webuyg.adres_duzelt(kotu) == "", kotu


def test_kok_alan_ve_izin():
    assert webuyg.kok_alan("mail.google.com") == "google.com"
    assert webuyg.kok_alan("www.turkiye.gov.tr") == "turkiye.gov.tr"
    assert webuyg.kok_alan("e-okul.meb.gov.tr") == "meb.gov.tr"
    assert webuyg.kok_alan("bbc.co.uk") == "bbc.co.uk"
    kok = "https://mail.google.com/"
    assert webuyg.izinli_mi("https://drive.google.com/x", kok)
    assert webuyg.izinli_mi("https://accounts.google.com/signin", "https://www.canva.com/")   # oturum açma sağlayıcısı
    assert not webuyg.izinli_mi("https://evil-google.com/", kok)
    assert not webuyg.izinli_mi("https://google.com.evil.tr/", kok)
    assert not webuyg.izinli_mi("mailto:a@b.com", kok)
    assert webuyg.izinli_mi("https://cdn.ornek.net/", "https://site.com/", ["ornek.net"])
    assert not webuyg.izinli_mi("https://ornek.net.kotu.com/", "https://site.com/", ["ornek.net"])


def test_kimlik_uret():
    assert webuyg.kimlik_uret("Türkiye Gazetesi") == "turkiye-gazetesi"
    assert webuyg.kimlik_uret("Şişli Çiğköfte!") == "sisli-cigkofte"
    assert webuyg.kimlik_uret("", "https://www.eba.gov.tr/") == "www-eba-gov-tr"
    assert webuyg.kimlik_uret("365") == "w-365"
    assert webuyg.kimlik_uret("Gmail", mevcut={"gmail", "gmail-2"}) == "gmail-3"
    assert webuyg.kimlik_gecerli(webuyg.kimlik_uret("¿¿¿"))
    assert webuyg.dbus_parcasi("e-devlet") == "e_devlet"
    assert webuyg.dbus_parcasi("365-uyg") == "w365_uyg"


HTML = """<!doctype html><html><head><title> Gmail - Google'ın e-posta hizmeti </title>
<link rel="manifest" href="/manifest.json"><link rel="icon" href="/favicon.ico">
<link rel="apple-touch-icon" href="https://cdn.site.com/a.png"><link rel="icon" type="image/png" sizes="32x32" href="f32.png">
</head><body>x</body></html>"""


def test_sayfa_coz():
    s = webuyg.sayfa_coz(HTML, "https://mail.google.com/mail/u/0/")
    assert s["ad"] == "Gmail"
    assert s["manifest"] == "https://mail.google.com/manifest.json"
    srcler = [x["src"] for x in s["simgeler"]]
    assert "https://mail.google.com/favicon.ico" in srcler
    assert "https://mail.google.com/mail/u/0/f32.png" in srcler
    apple = [x for x in s["simgeler"] if x["src"].endswith("a.png")][0]
    assert apple["boyut"] == 180


def test_bozuk_html_dusmez():
    s = webuyg.sayfa_coz("<html><head><title>Yarım <link rel=icon href=", "https://a.com/")
    assert isinstance(s["ad"], str)


def test_manifest_ve_simge_secimi():
    m = webuyg.manifest_coz('{"short_name":"Notion","name":"Notion Uygulaması","start_url":"/app",'
                            '"icons":[{"src":"i512.png","sizes":"512x512","type":"image/png"},'
                            '{"src":"i192.png","sizes":"192x192","type":"image/png"},'
                            '{"src":"i48.png","sizes":"48x48","type":"image/png"},'
                            '{"src":"mask.png","sizes":"144x144","purpose":"maskable"}]}', "https://www.notion.so/m.json")
    assert m["ad"] == "Notion" and m["baslangic"] == "https://www.notion.so/app"
    sec = webuyg.simge_sec(m["simgeler"])
    assert sec["src"] == "https://www.notion.so/i192.png"          # 128 üstündeki en küçük PNG
    assert webuyg.simge_sec([{"src": "https://a.com/x.svg", "boyut": 0, "tur": ""},
                             {"src": "https://a.com/f.ico", "boyut": 64, "tur": ""}])["src"].endswith(".svg")
    assert webuyg.simge_sec([{"src": "data:image/png;base64,AAAA", "boyut": 512, "tur": "image/png"}]) is None
    assert webuyg.manifest_coz("bozuk{", "https://a.com/") == {}
    assert webuyg.boyut_oku("16x16 256x256") == 256 and webuyg.boyut_oku("any") == 1024 and webuyg.boyut_oku("") == 0


def test_resim_turu():
    assert webuyg.resim_turu(b"\x89PNG\r\n\x1a\n....") == "png"
    assert webuyg.resim_turu(b"\x00\x00\x01\x00\x01") == "ico"
    assert webuyg.resim_turu(b"  <svg xmlns='http://www.w3.org/2000/svg'/>") == "svg"
    assert webuyg.resim_turu(b"<html>") == ""


def test_bilgi_al_manifest_ile():
    istenen = []

    def getir(adres, sinir, zaman=12):
        istenen.append(adres)
        if adres.endswith("manifest.json"):
            return adres, b'{"short_name":"Posta","icons":[{"src":"/p256.png","sizes":"256x256","type":"image/png"}]}', "application/json", "utf-8"
        return "https://mail.google.com/mail/u/0/", HTML.encode(), "text/html", "utf-8"
    b = webuyg.bilgi_al("https://mail.google.com/", getir)
    # manifest adı; simge: 128 px üstündeki en küçük PNG (apple-touch-icon 180 < manifest 256)
    assert b["ad"] == "Posta" and b["simge"] == "https://cdn.site.com/a.png" and not b["hata"]
    assert b["adres"] == "https://mail.google.com/mail/u/0/"


def test_bilgi_al_ag_yok():
    def getir(*_a, **_k):
        raise OSError("ağ yok")
    b = webuyg.bilgi_al("https://www.eba.gov.tr/", getir)
    assert b["hata"] and b["ad"] and b["simge"] == ""


def test_bilgi_al_disari_yonlendirme_kabul_edilmez():
    def getir(adres, sinir, zaman=12):
        return "https://baska-site.com/", b"<title>X</title>", "text/html", "utf-8"
    assert webuyg.bilgi_al("https://site.com/", getir)["adres"] == "https://site.com/"


def test_olustur_liste_kaldir(veri):
    k = webuyg.olustur("e-Devlet", "turkiye.gov.tr", b"\x89PNG\r\n\x1a\nx", "png", ["giris.turkiye.gov.tr"])
    assert k == "e-devlet"
    k2 = webuyg.olustur("e-Devlet", "turkiye.gov.tr", None, "", [])
    assert k2 == "e-devlet-2"
    l = webuyg.liste()
    assert [u["kimlik"] for u in l] == ["e-devlet", "e-devlet-2"] and all(u["kayitli"] for u in l)
    desktop = (veri / "applications" / "angora-web-e-devlet.desktop").read_text(encoding="utf-8")
    assert "Exec=angora-webuyg e-devlet\n" in desktop
    assert "StartupWMClass=angora-web-e-devlet\n" in desktop
    assert "Icon=" + webuyg.desktop_kacis(os.path.join(str(veri), "angora", "webuyg", "e-devlet", "simge.png")) in desktop
    assert webuyg.yapilandirma_oku("e-devlet")["alanlar"] == ["giris.turkiye.gov.tr"]
    h = webuyg.hazir_liste()[0]
    assert h["kimlik"] == "e-devlet" and h["kurulu"] is True and h["kurulu_kimlik"] == "e-devlet"
    assert webuyg.kaldir("e-devlet")
    assert not (veri / "angora" / "webuyg" / "e-devlet").exists()
    assert not (veri / "applications" / "angora-web-e-devlet.desktop").exists()
    assert not webuyg.kaldir("../../etc")
    assert [u["kimlik"] for u in webuyg.liste()] == ["e-devlet-2"]


def test_olustur_ad_kacisi(veri):
    k = webuyg.olustur("Kötü\nExec=rm -rf ~", "site.com", None, "", [])
    d = (veri / "applications" / ("angora-web-" + k + ".desktop")).read_text(encoding="utf-8")
    assert d.count("\nExec=") == 1


def test_gecersiz_adres_reddedilir(veri):
    import pytest
    with pytest.raises(ValueError):
        webuyg.olustur("x", "javascript:1", None, "", [])


def test_hazir_liste_neutral():
    kimlikler = {h["kimlik"] for h in webuyg.HAZIR}
    assert "whatsapp" not in kimlikler and "youtube-music" not in kimlikler
    for h in webuyg.HAZIR:
        assert webuyg.adres_duzelt(h["adres"]) and webuyg.kimlik_gecerli(h["kimlik"])
