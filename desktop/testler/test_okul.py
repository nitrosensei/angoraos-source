"""angora/okul.py: MEB sertifikası sabitleme, Firefox politikası, NSS eşitleme, ETA algılama, Sınıf kipi PAM.
Çalıştır (depo kökünden): python -m pytest desktop/testler"""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from angora import okul  # noqa: E402

DEPO_SERTIFIKA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "okul", "meb-fatihca.crt")


# ── Sertifika ──────────────────────────────────────────────────
def test_depodaki_sertifika_sabitlenen_parmak_iziyle_ayni():
    assert okul.sertifika_dogru(DEPO_SERTIFIKA)
    with open(DEPO_SERTIFIKA, "rb") as f:
        der = okul.pem_der(f.read())
    assert len(der) == 899      # https://sertifika.meb.gov.tr/MEB_SERTIFIKASI.cer ile bayt bayt aynı (DER)


def test_degistirilmis_sertifika_reddedilir(tmp_path):
    with open(DEPO_SERTIFIKA, encoding="ascii") as f:
        metin = f.read()
    bozuk = metin.replace("MIIDfzCCAmeg", "MIIDfzCCAmeh")
    y = tmp_path / "bozuk.crt"
    y.write_text(bozuk)
    assert not okul.sertifika_dogru(str(y))
    assert not okul.sertifika_dogru(str(tmp_path / "yok.crt"))
    assert okul.pem_der("çöp") == b""


def test_parmak_izi_gosterimi():
    g = okul.parmak_izi_goster(okul.SERTIFIKA_SHA256)
    assert g.startswith("C4:F8:04:D0") and g.endswith("8E:75") and len(g.split(":")) == 32


# ── Firefox politikası ─────────────────────────────────────────
def test_politika_ekle_baska_politikalara_dokunmaz():
    eski = {"policies": {"DisableTelemetry": True, "Certificates": {"ImportEnterpriseRoots": True, "Install": ["/a.crt"]}}}
    yeni = okul.politika_ekle(eski)
    assert yeni["policies"]["DisableTelemetry"] is True
    assert yeni["policies"]["Certificates"]["Install"] == ["/a.crt", okul.SERTIFIKA_HEDEF]
    assert okul.politika_ekle(yeni) == yeni                       # iki kez eklenmez
    assert eski["policies"]["Certificates"]["Install"] == ["/a.crt"]   # girdi değişmez
    geri = okul.politika_cikar(yeni)
    assert geri == eski


def test_politika_cikar_bos_kalani_temizler():
    assert okul.politika_cikar(okul.politika_ekle({})) == {}
    assert okul.politika_cikar({"policies": {"X": 1}}) == {"policies": {"X": 1}}


def test_json_oku_bozuk_dosya(tmp_path):
    y = tmp_path / "p.json"
    y.write_text("{bozuk")
    assert okul.json_oku(str(y)) == {}
    y.write_text(json.dumps([1, 2]))
    assert okul.json_oku(str(y)) == {}


# ── NSS (Chromium / Firefox profilleri) ────────────────────────
class SahteCertutil:
    """certutil'i taklit eder: her veritabanında takma ad → DER."""
    def __init__(self, der):
        self.db = {}
        self.der = der
        self.komutlar = []

    def __call__(self, komut):
        self.komutlar.append(komut)
        assert komut[0] == "certutil"
        d = komut[komut.index("-d") + 1][4:]
        ad = komut[komut.index("-n") + 1] if "-n" in komut else None
        k = self.db.setdefault(d, {})
        if "-N" in komut:
            os.makedirs(d, exist_ok=True)
            open(os.path.join(d, "cert9.db"), "w").close()
            return 0, b""
        if "-A" in komut:
            k[ad] = self.der
            return 0, b""
        if "-D" in komut:
            return (0, b"") if k.pop(ad, None) is not None else (255, b"")
        if "-L" in komut and ad:
            if ad not in k:
                return 255, b""
            return 0, (k[ad] if "-r" in komut else b"ok")
        if "-L" in komut:
            satirlar = ["Certificate Nickname                                         Trust Attributes",
                        "                                                             SSL,S/MIME,JAR/XPI", ""]
            satirlar += [f"{a:<60} C,," for a in k]
            return 0, "\n".join(satirlar).encode()
        return 1, b""


def _profil(ev, yol):
    d = os.path.normpath(os.path.join(ev, *yol.split("/")))
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "cert9.db"), "w").close()
    return d


def test_nss_kur_ve_tamamen_geri_al(tmp_path):
    ev = str(tmp_path)
    with open(DEPO_SERTIFIKA, "rb") as f:
        der = okul.pem_der(f.read())
    ff = _profil(ev, ".mozilla/firefox/abc.default-esr")
    flat = _profil(ev, ".var/app/com.google.Chrome/.pki/nssdb")
    c = SahteCertutil(der)
    yapilan = okul.nss_esitle(ev, True, c)
    pki = os.path.normpath(os.path.join(ev, ".pki", "nssdb"))
    assert ("olustur", pki) in yapilan
    for d in (pki, ff, flat):
        assert okul.SERTIFIKA_ADI in c.db[d]
    # İkinci eşitlemede yeniden eklenmez
    assert okul.nss_esitle(ev, True, c) == []
    # Firefox politikasının kendi adıyla aktardığı kopya da parmak iziyle bulunup silinir; başka sertifikaya dokunulmaz
    c.db[ff]["fatihca"] = der
    c.db[ff]["Başka Kök"] = b"baska-der"
    sonuc = okul.nss_esitle(ev, False, c)
    assert ("sil", ff, "fatihca") in sonuc
    for d in (pki, ff, flat):
        assert okul.SERTIFIKA_ADI not in c.db[d]
    assert "fatihca" not in c.db[ff] and "Başka Kök" in c.db[ff]
    assert not os.path.exists(okul.NSS_ISARET.replace("~", ev, 1))


def test_nss_hic_kurulmamissa_kapatmak_hicbir_seye_dokunmaz(tmp_path):
    ev = str(tmp_path)
    _profil(ev, ".mozilla/firefox/x")
    c = SahteCertutil(b"")
    assert okul.nss_esitle(ev, False, c) == []
    assert c.komutlar == []


def test_takma_ad_ayristirma():
    cikti = ("\nCertificate Nickname                                         Trust Attributes\n"
             "                                                             SSL,S/MIME,JAR/XPI\n\n"
             "MEB fatihca (AngoraOS)                                       C,,\n"
             "fatihca - MEB                                                CT,C,C\n")
    assert okul.nss_takma_adlari(cikti) == ["MEB fatihca (AngoraOS)", "fatihca - MEB"]


# ── Etkileşimli tahta ──────────────────────────────────────────
def _usb(kok, ad, v, p, urun=""):
    d = os.path.join(kok, ad)
    os.makedirs(d)
    for k, deger in (("idVendor", v), ("idProduct", p), ("product", urun)):
        with open(os.path.join(d, k), "w") as f:
            f.write(deger + "\n")


def test_eta_tahtasi_algilama(tmp_path):
    kok = str(tmp_path)
    _usb(kok, "1-1", "6615", "0085", "IRTOUCH")
    _usb(kok, "1-2", "2621", "4501")
    _usb(kok, "1-3", "6615", "0070")           # HID dokunmatik: sürücü gerekmez
    _usb(kok, "1-4", "046d", "c52b")
    l = okul.eta_tahtalari(kok)
    assert [t["kimlik"] for t in l] == ["6615:0085", "2621:4501"]
    assert [t["tur"] for t in l] == ["optical", "otd"]
    assert okul.eta_tahtalari(str(tmp_path / "yok")) == []


def test_busctl_ayristirma():
    assert okul.busctl_deger('s "HDMI-A-1"') == "HDMI-A-1"
    assert okul.busctl_deger("b true") is True and okul.busctl_deger("b false") is False
    assert okul.busctl_deger('as 2 "event3" "event7"') == ["event3", "event7"]
    assert okul.busctl_deger("u 42") == 42


def test_dokunmatik_listesi_ve_esleme():
    ozellik = {("event3", "touch"): "b false", ("event3", "name"): 's "Klavye"',
               ("event7", "touch"): "b true", ("event7", "name"): 's "IRTOUCH InfraRed"', ("event7", "outputName"): 's ""'}
    yazilan = []

    def c(komut):
        if komut[2] == "get-property" and komut[-1] == "devicesSysNames":
            return 0, 'as 2 "event3" "event7"'
        if komut[2] == "get-property":
            return 0, ozellik.get((komut[4].rsplit("/", 1)[1], komut[-1]), "")
        if komut[2] == "set-property":
            yazilan.append(komut[4:])
            return 0, ""
        return 1, ""
    assert okul.dokunmatik_ekranlar(c) == [{"sys": "event7", "ad": "IRTOUCH InfraRed", "cikis": ""}]
    assert okul.dokunmatik_esle(c, "event7", "HDMI-A-1")
    assert yazilan == [["/org/kde/KWin/InputDevice/event7", "org.kde.KWin.InputDevice", "outputName", "s", "HDMI-A-1"]]
    # Kabuk enjeksiyonu / geçersiz ad
    assert not okul.dokunmatik_esle(c, "event7; rm -rf /", "HDMI-A-1")
    assert not okul.dokunmatik_esle(c, "event7", "HDMI A 1\"")


# ── Sınıf kipi ─────────────────────────────────────────────────
SDDM_PAM = """#%PAM-1.0
auth     include        common-auth
-auth    optional       pam_gnome_keyring.so
@include common-account
session  required       pam_limits.so
@include common-session
-session optional       pam_gnome_keyring.so auto_start
"""


def test_pam_ekle_cikar_geri_donusumlu():
    yeni = okul.pam_ekle(SDDM_PAM)
    s = yeni.splitlines()
    assert s.index(okul.PAM_PAROLASIZ) < s.index("auth     include        common-auth")
    assert s.index(okul.PAM_SATIR) < s.index("session  required       pam_limits.so")
    assert okul.pam_ekle(yeni) == yeni
    assert okul.pam_cikar(yeni) == SDDM_PAM


def test_pam_zaten_parolasiz_satir_varsa_tekrar_eklenmez():
    debian = "auth sufficient pam_succeed_if.so user ingroup nopasswdlogin\n" + SDDM_PAM
    yeni = okul.pam_ekle(debian)
    assert yeni.count("nopasswdlogin") == 1
    assert okul.PAM_SATIR in yeni
    assert okul.pam_cikar(yeni) == debian


def test_tmpfs_boyutu():
    assert okul.tmpfs_boyutu_mb(1024) == 512
    assert okul.tmpfs_boyutu_mb(8192) == 2048
    assert okul.tmpfs_boyutu_mb(65536) == 4096


def test_logind_yalniz_ogrenciyi_etkiler():
    assert "KillOnlyUsers=ogrenci" in okul.LOGIND_METIN
    assert "KillUserProcesses=yes" in okul.LOGIND_METIN
