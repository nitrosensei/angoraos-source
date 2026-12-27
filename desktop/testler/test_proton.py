import hashlib
import io
import json
import os
import struct
import tarfile

import pytest

from angora import oyun, proton


def test_surum_anahtari_ve_siralama(veri):
    assert proton.surum_anahtari("GE-Proton11-19") == (11, 19)
    assert proton.surum_anahtari("GE-Proton9-27-LoL") == (9, 27)
    assert proton.surum_anahtari("Proton 9.0") == (0,)
    for ad in ("GE-Proton9-27", "GE-Proton11-2", "GE-Proton11-19", "bozuk"):
        d = veri / "angora" / "proton" / ad
        d.mkdir(parents=True)
        if ad != "bozuk":
            (d / "proton").write_text("")
            (d / "compatibilitytool.vdf").write_text("")
    assert [s["ad"] for s in proton.kurulu_surumler()] == ["GE-Proton11-19", "GE-Proton11-2", "GE-Proton9-27"]
    assert proton.varsayilan_surum()["ad"] == "GE-Proton11-19"
    proton.varsayilan_ayarla("GE-Proton9-27")
    assert proton.varsayilan_surum()["ad"] == "GE-Proton9-27"
    proton.varsayilan_ayarla("GE-Proton1-1")            # artık kurulu değil → en yeni
    assert proton.varsayilan_surum()["ad"] == "GE-Proton11-19"


YAYINLAR = [
    {"tag_name": "GE-Proton11-19", "published_at": "2026-12-14T10:00:00Z", "assets": [
        {"name": "GE-Proton11-19-aarch64.tar.gz", "browser_download_url": "u/a", "size": 1},
        {"name": "GE-Proton11-19-x86_64.tar.gz", "browser_download_url": "u/x", "size": 599002993},
        {"name": "GE-Proton11-19-x86_64.sha512sum", "browser_download_url": "u/xs", "size": 159}]},
    {"tag_name": "GE-Proton10-34", "published_at": "2026-01-01T00:00:00Z", "assets": [
        {"name": "GE-Proton10-34.tar.gz", "browser_download_url": "u/o", "size": 5},
        {"name": "GE-Proton10-34.sha512sum", "browser_download_url": "u/os", "size": 2}]},
    {"tag_name": "GE-Proton10-33-rc", "prerelease": True, "assets": []},
    {"tag_name": "GE-Proton10-1", "assets": [{"name": "GE-Proton10-1.tar.gz"}]},          # sağlama dosyası yok
]


def test_yayinlari_coz():
    l = proton.yayinlari_coz(json.dumps(YAYINLAR))
    assert [y["etiket"] for y in l] == ["GE-Proton11-19", "GE-Proton10-34"]
    assert l[0]["arsiv"] == "GE-Proton11-19-x86_64.tar.gz" and l[0]["sha_url"] == "u/xs" and l[0]["tarih"] == "2026-12-14"
    assert l[1]["arsiv"] == "GE-Proton10-34.tar.gz"
    assert proton.yayinlari_coz("{bozuk") == []


def test_sha512_coz():
    h = "b" * 128
    assert proton.sha512_coz(f"{h}  GE-Proton11-19-x86_64.tar.gz\n", "GE-Proton11-19-x86_64.tar.gz") == h
    assert proton.sha512_coz(f"{h}  baska.tar.gz\n{'c' * 128}  *a.tar.gz\n", "a.tar.gz") == "c" * 128
    assert proton.sha512_coz("kisa  a.tar.gz", "a.tar.gz") == ""


def _proton_arsivi(etiket, bag=True):
    tampon = io.BytesIO()
    with tarfile.open(fileobj=tampon, mode="w:gz") as t:
        for ad, veri in ((f"{etiket}/proton", b"#!/bin/sh\n"), (f"{etiket}/compatibilitytool.vdf", b'"x" {}')):
            bi = tarfile.TarInfo(ad)
            bi.size = len(veri)
            t.addfile(bi, io.BytesIO(veri))
        if bag:   # Proton'un önek şablonundaki gibi mutlak hedefli bağ (z: → /)
            bi = tarfile.TarInfo(f"{etiket}/files/share/default_pfx/dosdevices/z:")
            bi.type, bi.linkname = tarfile.SYMTYPE, "/"
            t.addfile(bi)
    return tampon.getvalue()


class _Yanit(io.BytesIO):
    def __init__(self, veri):
        super().__init__(veri)
        self.headers = {"Content-Length": str(len(veri))}

    def __enter__(self):
        return self

    def __exit__(self, *_a):
        return False


def test_indir_ve_kur(veri, monkeypatch):
    monkeypatch.setattr(proton, "steam_bagla", lambda: None)
    arsiv = _proton_arsivi("GE-Proton11-19", bag=os.name != "nt")
    yayin = {"etiket": "GE-Proton11-19", "arsiv": "GE-Proton11-19-x86_64.tar.gz", "arsiv_url": "https://ornek.invalid/x", "sha_url": "https://ornek.invalid/xs", "boyut": len(arsiv)}
    sha = hashlib.sha512(arsiv).hexdigest()
    adimlar = []
    hedef = proton.indir_ve_kur(yayin, lambda y, m: adimlar.append(y),
                                getir=lambda url: f"{sha}  GE-Proton11-19-x86_64.tar.gz\n".encode(),
                                ac=lambda istek, timeout=0: _Yanit(arsiv))
    assert os.path.isfile(os.path.join(hedef, "proton")) and adimlar[-1] == 100
    assert [s["ad"] for s in proton.kurulu_surumler()] == ["GE-Proton11-19"]
    assert not [a for a in os.listdir(proton.proton_dizini()) if a.startswith(".indiriliyor")]


def test_indir_sha_uyusmazsa_kurulmaz(veri, monkeypatch):
    monkeypatch.setattr(proton, "steam_bagla", lambda: None)
    arsiv = _proton_arsivi("GE-Proton11-19", bag=False)
    yayin = {"etiket": "GE-Proton11-19", "arsiv": "a.tar.gz", "arsiv_url": "https://ornek.invalid/a", "sha_url": "https://ornek.invalid/s", "boyut": len(arsiv)}
    with pytest.raises(proton.IndirmeHatasi):
        proton.indir_ve_kur(yayin, getir=lambda url: ("0" * 128 + "  a.tar.gz").encode(), ac=lambda i, timeout=0: _Yanit(arsiv))
    assert proton.kurulu_surumler() == []
    assert not [a for a in os.listdir(proton.proton_dizini()) if a.startswith(".indiriliyor")]


def test_disari_cikan_arsiv_reddedilir(tmp_path):
    tampon = io.BytesIO()
    with tarfile.open(fileobj=tampon, mode="w:gz") as t:
        bi = tarfile.TarInfo("../kacak.txt")
        bi.size = 1
        t.addfile(bi, io.BytesIO(b"x"))
    a = tmp_path / "k.tar.gz"
    a.write_bytes(tampon.getvalue())
    (tmp_path / "hedef").mkdir()
    with pytest.raises(tarfile.FilterError):
        proton.guvenli_ac(str(a), str(tmp_path / "hedef"))
    assert not (tmp_path / "kacak.txt").exists()


def test_kaldir_ad_denetimi(veri):
    assert not proton.kaldir("../../x")
    assert not proton.kaldir(".varsayilan")
    assert not proton.kaldir("GE-Proton1-1")


def test_onek_adi_oner():
    assert proton.onek_adi_oner("/x/Setup_Notepad++_8.6.9.exe") == "notepad"
    assert proton.onek_adi_oner("ChromeSetup.exe") == "chrome"
    assert proton.onek_adi_oner("WinRAR-x64-701tr.exe") == "winrar-701tr"
    assert proton.onek_adi_oner("Kurulum.exe") == "program"
    assert proton.onek_adi_oner("Oyunçu Ünlü.msi") == "oyuncu-unlu"
    assert proton.onek_gecerli("notepad") and not proton.onek_gecerli("../x") and not proton.onek_gecerli("")


def test_umu_komutu(veri):
    ortam, argv = proton.umu_komutu("notepad", "/a/b.exe", ["-x"], "/p/GE-Proton11-19")
    assert argv == ["umu-run", "/a/b.exe", "-x"]
    assert ortam["WINEPREFIX"].endswith(os.path.join("angora", "proton-onekler", "notepad"))
    assert ortam["PROTONPATH"] == "/p/GE-Proton11-19" and ortam["GAMEID"] == "umu-default"
    assert proton.umu_komutu("a", "/k/Kur.MSI")[1] == ["umu-run", "msiexec", "/i", "/k/Kur.MSI"]
    assert proton.umu_komutu("a", "/k/b.bat")[1] == ["umu-run", "cmd", "/c", "/k/b.bat"]
    assert "PROTONPATH" not in proton.umu_komutu("a", "/k/x.exe")[0]       # yoksa umu kendi Proton'unu indirir
    with pytest.raises(ValueError):
        proton.umu_komutu("../kotu", "/x.exe")


def lnk_yap(hedef, ad="", argumanlar="", unicode=True):
    bayrak = 0x2 | (0x4 if ad else 0) | (0x20 if argumanlar else 0) | (0x80 if unicode else 0)
    bas = struct.pack("<I", 0x4C) + b"\x01\x14\x02\x00\x00\x00\x00\x00\xc0\x00\x00\x00\x00\x00\x00\x46" + struct.pack("<I", bayrak)
    bas += b"\0" * (0x4C - len(bas))
    vol = struct.pack("<IIII", 0x11, 3, 0x1234, 0x10) + b"\0"
    yerel = hedef.encode("cp1252") + b"\0"
    sonek = b"\0"
    bas_boy = 0x1C
    vol_ofs = bas_boy
    yerel_ofs = vol_ofs + len(vol)
    sonek_ofs = yerel_ofs + len(yerel)
    boy = sonek_ofs + len(sonek)
    li = struct.pack("<7I", boy, bas_boy, 1, vol_ofs, yerel_ofs, 0, sonek_ofs) + vol + yerel + sonek
    dz = b""
    for s in (ad, argumanlar):
        if s:
            dz += struct.pack("<H", len(s)) + (s.encode("utf-16-le") if unicode else s.encode("cp1252"))
    return bas + li + dz


def test_lnk_coz():
    l = proton.lnk_coz(lnk_yap("C:\\Program Files\\Notepad++\\notepad++.exe", "Metin düzenleyici", "-multiInst"))
    assert l["hedef"] == "C:\\Program Files\\Notepad++\\notepad++.exe"
    assert l["ad"] == "Metin düzenleyici" and l["argumanlar"] == "-multiInst"
    assert proton.lnk_coz(lnk_yap("C:\\a.exe", unicode=False))["hedef"] == "C:\\a.exe"
    assert proton.lnk_coz(b"\x00" * 10) == {} and proton.lnk_coz(lnk_yap("C:\\a.exe")[:0x60]) == {}


def _onek_kur(kok):
    c = kok / "drive_c"
    (c / "Program Files" / "Notepad++").mkdir(parents=True)
    (c / "Program Files" / "Notepad++" / "notepad++.exe").write_bytes(b"MZ")
    (c / "Program Files" / "Notepad++" / "uninstall.exe").write_bytes(b"MZ")
    bm = c / "ProgramData" / "Microsoft" / "Windows" / "Start Menu" / "Programs"
    bm.mkdir(parents=True)
    (c / "users" / "steamuser" / "Desktop").mkdir(parents=True)
    return c, bm


def test_windows_yolu_cevir(tmp_path):
    c, _bm = _onek_kur(tmp_path)
    assert proton.windows_yolu_cevir(str(tmp_path), "C:\\PROGRAM FILES\\notepad++\\NOTEPAD++.EXE") == \
        str(c / "Program Files" / "Notepad++" / "notepad++.exe")
    assert proton.windows_yolu_cevir(str(tmp_path), "C:\\Program Files\\..\\..\\x") == ""
    assert proton.windows_yolu_cevir(str(tmp_path), "D:\\oyun.exe") == ""
    assert proton.windows_yolu_cevir(str(tmp_path), "C:\\yok\\a.exe") == ""


def test_yeni_uygulamalar(tmp_path):
    c, bm = _onek_kur(tmp_path)
    once = proton.kisayollari_tara(str(tmp_path))
    (bm / "Notepad++.lnk").write_bytes(lnk_yap("C:\\Program Files\\Notepad++\\notepad++.exe"))
    (bm / "Uninstall Notepad++.lnk").write_bytes(lnk_yap("C:\\Program Files\\Notepad++\\uninstall.exe"))
    (bm / "Kaldırıcı.lnk").write_bytes(lnk_yap("C:\\Program Files\\Notepad++\\notepad++.exe"))
    (c / "users" / "steamuser" / "Desktop" / "Notepad++ (2).lnk").write_bytes(lnk_yap("C:\\Program Files\\Notepad++\\notepad++.exe"))
    (bm / "Site.lnk").write_bytes(lnk_yap("C:\\yok.exe"))
    l = proton.yeni_uygulamalar(str(tmp_path), once)
    assert [u["ad"] for u in l] == ["Notepad++ (2)"] or [u["ad"] for u in l] == ["Notepad++"]
    assert len(l) == 1 and l[0]["hedef"].endswith("notepad++.exe")
    assert proton.yeni_uygulamalar(str(tmp_path), proton.kisayollari_tara(str(tmp_path))) == []


def test_ico_sec():
    assert proton.ico_sec(["s_1_16x16x32.png", "s_4_256x256x32.png", "s_3_48x48x8.png", "x.txt"]) == "s_4_256x256x32.png"
    assert proton.ico_sec(["a_1_32x32x8.png", "a_2_32x32x32.png"]) == "a_2_32x32x32.png"
    assert proton.ico_sec([]) == ""


def test_windows_desktop_kaydi(veri):
    yol = veri / "angora" / "proton-onekler" / "notepad"
    yol.mkdir(parents=True)
    hedef = str(yol / "drive_c" / "Program Files" / "Notepad++" / "notepad++.exe")
    k = proton.windows_desktop_yaz("notepad", "Notepad++", hedef)
    assert k == "angora-win-notepad-notepad"
    metin = (veri / "applications" / (k + ".desktop")).read_text(encoding="utf-8")
    assert "Exec=/usr/lib/angora/angora-proton calistir notepad " in metin
    assert "StartupWMClass=notepad++.exe" in metin
    proton.windows_desktop_yaz("notepad", "Başka", hedef)
    l = proton.windows_uygulamalari()
    assert {u["desktop"] for u in l} == {"angora-win-notepad-notepad", "angora-win-notepad-baska"}
    assert l[0]["hedef"] == hedef
    assert proton.windows_kaldir("angora-win-notepad-baska")
    assert yol.exists()
    assert proton.windows_kaldir("angora-win-notepad-notepad", onegi_sil=True)
    assert not yol.exists() and proton.windows_uygulamalari() == []
    assert not proton.windows_kaldir("../../x")


VDF = '''"InstallConfigStore"
{
	"Software"
	{
		"valve"
		{
			"Steam"
			{
				"AutoUpdateWindowEnabled"		"0"
				"Path\\\\x"		"C:\\\\a \\"b\\""
			}
		}
	}
	// yorum
	"Music" { "x" "" }
}
'''


def test_vdf_gidis_donus():
    d = proton.vdf_coz(VDF)
    assert d["InstallConfigStore"]["Software"]["valve"]["Steam"]["AutoUpdateWindowEnabled"] == "0"
    assert d["InstallConfigStore"]["Software"]["valve"]["Steam"]["Path\\x"] == 'C:\\a "b"'
    assert d["InstallConfigStore"]["Music"] == {"x": ""}
    assert proton.vdf_coz(proton.vdf_yaz(d)) == d
    with pytest.raises(ValueError):
        proton.vdf_coz('"a" { "b" "c"')


def test_steam_play_ayarla():
    d = proton.vdf_coz(VDF)
    assert proton.steam_play_ayarla(d)
    stm = d["InstallConfigStore"]["Software"]["valve"]["Steam"]             # büyük/küçük harf: var olan "valve" kullanıldı
    assert stm["CompatToolMapping"]["0"]["name"] == "proton_experimental"
    stm["CompatToolMapping"]["0"]["name"] = "GE-Proton11-19"
    assert not proton.steam_play_ayarla(d)                                  # kullanıcının seçimi korunur
    assert stm["CompatToolMapping"]["0"]["name"] == "GE-Proton11-19"


def test_steam_hazirla(veri, monkeypatch):
    monkeypatch.setattr(proton, "steam_calisiyor", lambda: False)
    monkeypatch.setattr(proton, "steam_bagla", lambda: None)
    assert proton.steam_hazirla()
    yol = veri / "Steam" / "config" / "config.vdf"
    d = proton.vdf_coz(yol.read_text(encoding="utf-8"))
    assert d["InstallConfigStore"]["Software"]["Valve"]["Steam"]["CompatToolMapping"]["0"]["name"] == "proton_experimental"
    yol.write_text('"InstallConfigStore" { }')
    assert not proton.steam_hazirla()                                       # bir kez: işaret dosyası
    assert yol.read_text() == '"InstallConfigStore" { }'


def test_steam_calisirken_yazilmaz(veri, monkeypatch):
    monkeypatch.setattr(proton, "steam_calisiyor", lambda: True)
    monkeypatch.setattr(proton, "steam_bagla", lambda: None)
    assert not proton.steam_hazirla()
    assert not (veri / "Steam" / "config" / "config.vdf").exists()


def test_oyun_deb_ciktisi():
    c = "steam-installer:amd64 installed\nlutris:all not-installed\nmesa-vulkan-drivers:i386 installed\n"
    d = oyun.deb_cikti_coz(c, ["steam-installer", "lutris", "mesa-vulkan-drivers:i386", "gamescope"])
    assert d == {"steam-installer": True, "lutris": False, "mesa-vulkan-drivers:i386": True, "gamescope": False}
    l = [{"tur": "deb", "zorunlu": True, "kurulu": False, "paket": "a"}, {"tur": "deb", "zorunlu": False, "kurulu": False, "paket": "b"},
         {"tur": "flatpak", "zorunlu": True, "kurulu": False, "paket": "c"}]
    assert oyun.eksik_debler(l) == ["a"]


def test_oyun_listesi_betikle_ayni():
    """Merkez'in denetlediği deb paketleri angora-oyun-paketi'nin kurduklarıyla aynı olmalı."""
    betik = open(os.path.join(os.path.dirname(__file__), "..", "bin", "angora-oyun-paketi"), encoding="utf-8").read()
    for b in oyun.BILESENLER:
        if b["tur"] == "deb":
            assert b["paket"] in betik, b["paket"]
