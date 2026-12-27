"""Doğrulama kodu dosyalarını içe aktarma. Bütün anahtarlar uydurmadır ya da RFC 6238 / resmî belge örnekleridir."""
import base64
import hashlib
import hmac
import json
import os
import struct

import pytest

pytest.importorskip("pyotp")
pytest.importorskip("cryptography")

from angora import anahtar_kasa as K          # noqa: E402
from angora import anahtar_kod_ice as KI      # noqa: E402

S1 = base64.b32encode(b"12345678901234567890").decode()
S256 = base64.b32encode(b"12345678901234567890123456789012").decode()
S512 = base64.b32encode(b"1234567890123456789012345678901234567890123456789012345678901234").decode()


def bagimsiz(ham, t, algo="sha1", hane=6, periyot=30):
    """RFC 4226/6238'in pyotp'siz ikinci hesabı."""
    h = hmac.new(ham, struct.pack(">Q", int(t) // periyot), getattr(hashlib, algo)).digest()
    i = h[-1] & 15
    return str((struct.unpack(">I", h[i:i + 4])[0] & 0x7FFFFFFF) % 10 ** hane).zfill(hane)


def proton(*uriler):
    return json.dumps({"version": 1, "entries": [
        {"id": str(i), "note": n, "content": {"uri": u, "entry_type": t, "name": ad}} for i, (u, t, ad, n) in enumerate(uriler)]})


# RFC 6238 Ek B
@pytest.mark.parametrize("t,sha1,sha256,sha512", [
    (59, "94287082", "46119246", "90693936"), (1111111109, "07081804", "68084774", "25091201"),
    (1111111111, "14050471", "67062674", "99943326"), (1234567890, "89005924", "91819424", "93441116"),
    (2000000000, "69279037", "90698825", "38618901"), (20000000000, "65353130", "77737706", "47863826")])
def test_rfc6238(t, sha1, sha256, sha512):
    r = KI.coz(proton(*[(f"otpauth://totp/Ornek:deneme?secret={s}&issuer=Ornek&algorithm={a}&digits=8&period=30", "Totp", "deneme", "")
                        for s, a in ((S1, "SHA1"), (S256, "SHA256"), (S512, "SHA512"))]))
    assert [K.totp_kod(k["uri"], t)["kod"] for k in r["kodlar"]] == [sha1, sha256, sha512]
    assert [bagimsiz(k["sir"], t, k["algo"].lower(), 8) for k in r["kodlar"]] == [sha1, sha256, sha512]


def test_proton():
    r = KI.coz(proton((f"otpauth://totp/kisi%40ornek.com?secret={S1}&issuer=A%26B%20%2B%20C&algorithm=SHA1&digits=6&period=60", "Totp", "kisi@ornek.com", "not"),
                      ("steam://" + S1, "Steam", "oyuncu", None),
                      (f"otpauth://hotp/X:y?secret={S1}&counter=3", "Totp", "sayaçlı", ""),
                      ("otpauth://totp/bozuk?secret=!!!", "Totp", "bozuk", ""),
                      ("x", "Yeni", "gelecek", "")))
    a, s = r["kodlar"]
    assert r["bicim"] == "Proton Authenticator" and r["acik"]
    assert (a["baslik"], a["kullanici"], a["not"], a["periyot"]) == ("A&B + C", "kisi@ornek.com", "not", 60)
    assert K.totp_kod(a["uri"], 1e9)["kod"] == bagimsiz(a["sir"], 1e9, periyot=60)
    assert (s["tur"], s["kullanici"], s["hane"], K._totp_bilgi(s["uri"])["hane"]) == ("steam", "oyuncu", 5, 5)
    assert len(K.totp_kod(s["uri"], 1e9)["kod"]) == 5
    assert [o["baslik"] for o in r["desteklenmeyen"]] == ["sayaçlı", "bozuk", "gelecek"]
    assert "HOTP" in r["desteklenmeyen"][0]["neden"]


def test_steam_bagimsiz_hesap():
    ham, t = b"12345678901234567890", 1234567890
    k = KI.kayit(base64.b64encode(ham).decode(), "steam")      # Base64 yazılmış Steam anahtarı
    n = int(bagimsiz(ham, t, hane=10))
    beklenen = ""
    for _ in range(5):
        beklenen += "23456789BCDFGHJKMNPQRTVWXY"[n % 26]
        n //= 26
    assert k["sir"] == ham and K.totp_kod(k["uri"], t)["kod"] == beklenen


def test_argon2id_bilinen_deger():
    # Argon2 başvuru uygulamasının test.c değeri (v=19, t=2, m=2^16, p=1)
    assert KI.argon2id(b"password", b"somesalt", 65536, 2).hex() == "09316115d5cf24ed5a15a31a3ba326e5cf32edc24702987c02b6566f61913cf7"


def test_proton_parolali():
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    tuz, n = b"t" * 16, b"n" * 12
    ic = proton((f"otpauth://totp/a?secret={S1}&issuer=Ornek", "Totp", "a", ""))
    v = n + AESGCM(KI.argon2id("çok gizli".encode(), tuz, 19 * 1024, 2)).encrypt(n, ic.encode(), b"proton.authenticator.export.v1")
    d = json.dumps({"version": 1, "salt": base64.b64encode(tuz).decode(), "content": base64.b64encode(v).decode()})
    for p in ("", "yanlış"):
        with pytest.raises(KI.ParolaGerek):
            KI.coz(d, p)
    r = KI.coz(d, "çok gizli")
    assert len(r["kodlar"]) == 1 and r["acik"] is False


def test_aegis_2fas_bitwarden():
    a = KI.coz(json.dumps({"version": 1, "header": {"slots": None}, "db": {"version": 3, "entries": [
        {"type": "totp", "name": "kisi", "issuer": "Ornek", "note": "", "info": {"secret": S256, "algo": "SHA256", "digits": 8, "period": 15}},
        {"type": "steam", "name": "oyuncu", "issuer": "Steam", "info": {"secret": S1, "algo": "SHA1", "digits": 5, "period": 30}},
        {"type": "hotp", "name": "h", "issuer": "", "info": {"secret": S1, "algo": "SHA1", "digits": 6, "counter": 1}},
        {"type": "motp", "name": "m", "issuer": "", "info": {"secret": "aa"}}]}}))
    assert [(k["algo"], k["hane"], k["periyot"], k["tur"]) for k in a["kodlar"]] == [("SHA256", 8, 15, "totp"), ("SHA1", 5, 30, "steam")]
    assert len(a["desteklenmeyen"]) == 2
    f = KI.coz(json.dumps({"schemaVersion": 4, "services": [
        {"name": "Ornek", "secret": S1, "otp": {"tokenType": "TOTP", "account": "kisi", "algorithm": "SHA512"}},
        {"name": "Sayac", "secret": S1, "otp": {"tokenType": "HOTP", "digits": 6}}]}))
    assert (f["bicim"], f["kodlar"][0]["algo"], f["desteklenmeyen"][0]["baslik"]) == ("2FAS", "SHA512", "Sayac")
    b = KI.coz(json.dumps({"encrypted": False, "items": [
        {"name": "Site", "login": {"username": "kisi", "password": "x", "totp": S1}}, {"name": "Kodsuz", "login": {"totp": None}},
        {"name": "Oyun", "login": {"totp": "steam://" + S1}}, {"name": "Not", "login": None}]}))
    assert [(k["baslik"], k["kullanici"]) for k in b["kodlar"]] == [("Site", "kisi"), ("Oyun", "")]


def _pb(no, v):
    return bytes([no << 3 | 2, len(v)]) + v if isinstance(v, bytes) else bytes([no << 3, v])


def test_google_ve_metin():
    def h(ad, tur, hane=1, algo=1):
        return _pb(1, _pb(1, b"12345678901234567890") + _pb(2, ad) + _pb(3, b"Ornek") + _pb(4, algo) + _pb(5, hane) + _pb(6, tur))
    ham = base64.b64encode(h(b"Ornek:kisi", 2, 2, 2) + h(b"sayac", 1) + h(b"md5", 2, 1, 4)).decode()
    from urllib.parse import quote
    r = KI.coz("otpauth-migration://offline?data=" + quote(ham, safe=""))
    assert r["bicim"] == "Google Authenticator" and r["kodlar"][0]["kullanici"] == "kisi"
    assert (r["kodlar"][0]["hane"], r["kodlar"][0]["algo"], len(r["desteklenmeyen"])) == (8, "SHA256", 2)
    m = KI.coz(f"\ufeff# yedek\r\notpauth://totp/Ornek:kisi?secret={S1.lower()}&issuer=Ornek&foo=1\r\n\r\nanlamsız {S256}\r\n")
    assert len(m["kodlar"]) == 1 and len(m["desteklenmeyen"]) == 1
    assert S256 not in json.dumps(m["desteklenmeyen"], ensure_ascii=False)


@pytest.mark.parametrize("metin", ["{", "[]", "{}", "merhaba", '{"version":2,"entries":[]}', '{"version":1,"entries":[]}',
                                   '{"encrypted":true,"data":"x"}', '{"version":1,"header":{},"db":"x"}', "[" * 100000,
                                   '{"schemaVersion":4,"services":[],"servicesEncrypted":"a:b:c"}', '{"version":1,"salt":"x","content":"y"}'])
def test_bozuk_ve_sifreli(metin):
    with pytest.raises(K.KasaHata):
        KI.coz(metin, "parola")


def test_garip_kayitlar_cokertmez():
    r = KI.coz('{"version":1,"entries":[null,1,{"content":[]},{"content":{"entry_type":"Totp","uri":5}},{"content":{"entry_type":"Totp","uri":"otpauth://totp/a?secret=AAAA&digits=x"}}]}')
    assert not r["kodlar"] and len(r["desteklenmeyen"]) == 5


def test_dosya(tmp_path):
    y = tmp_path / "a.json"
    for icerik in (b"", b"\xff\xfe\x00", b"x" * (KI.EN_BUYUK + 1)):
        y.write_bytes(icerik)
        with pytest.raises(K.KasaHata):
            KI.oku(str(y))
    for yol in (tmp_path / "yok", tmp_path):
        with pytest.raises(K.KasaHata):
            KI.oku(str(yol))
    if hasattr(os, "mkfifo"):
        os.mkfifo(tmp_path / "boru")
        with pytest.raises(K.KasaHata):
            KI.oku(str(tmp_path / "boru"))


def test_kasa_birlestirme(tmp_path):
    r = KI.coz(proton((f"otpauth://totp/a?secret={S1}&issuer=Bir", "Totp", "a", ""), (f"otpauth://totp/b?secret={S1}&issuer=Iki", "Totp", "b", ""),
                      (f"otpauth://totp/c?secret={S256}&issuer=Uc", "Totp", "c", "")))
    eski = K.yeni_oge(tur="parola", baslik="Eski", parola="p", totp=f"otpauth://totp/Eski?secret={S256}")
    once = dict(eski)
    yeni, var = KI.ayir(r["kodlar"], [eski])
    assert ([k["baslik"] for k in yeni], [k["baslik"] for k in var]) == (["Bir"], ["Iki", "Uc"])
    a, yol = K.yeni_anahtar(), str(tmp_path / "kasa.akz")
    K.kasa_yaz(a, [eski] + [KI.ogeye(k) for k in yeni], yol)
    l = K.kasa_oku(a, yol)
    assert l[0] == once and l[1]["tur"] == "kod" and "sir" not in l[1]
    assert KI.ayir(r["kodlar"], l)[0] == []


def test_beklenmeyen_hata_disari_cikmaz():
    # int(Infinity) OverflowError verir; iletisi dosya içeriği taşıyabilecek hiçbir hata günlüğe ulaşmamalı
    r = KI.coz('{"version":1,"header":{},"db":{"entries":[{"type":"totp","name":"a","info":{"secret":"%s","digits":Infinity}}]}}' % S1)
    assert r["desteklenmeyen"] == [{"baslik": "a", "neden": "kayıt okunamadı"}]


def test_disa_aktarim_dosyasi_kendiliginden_bulunur(tmp_path):
    uri = f"otpauth://totp/Ornek:ben?secret={S1}&issuer=Ornek"
    d = tmp_path / "Proton Authenticator_export_2026-12-21.json_1797809163.json"
    d.write_text(proton((uri, "Totp", "ben", "")), encoding="utf-8")
    (tmp_path / "rapor.json").write_text(proton((uri, "Totp", "ben", "")), encoding="utf-8")          # adı tanınmayan dosya açılmaz
    (tmp_path / "bitwarden_export_bos.json").write_text("{}", encoding="utf-8")
    assert KI.bul([str(tmp_path), str(tmp_path / "yok")], []) == str(d)
    assert KI.bul([str(tmp_path)], [], [KI.iz(str(d))]) == ""
    kasa = [KI.ogeye(k) for k in KI.oku(str(d))["kodlar"]]
    assert KI.bul([str(tmp_path)], kasa) == ""

