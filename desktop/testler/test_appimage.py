import os
import shlex
import struct

from angora import appimage

from conftest import bag_kurulabilir


def elf64(tur_bayti=2, shoff=0x1000, shentsize=64, shnum=3):
    b = bytearray(64)
    b[0:4] = b"\x7fELF"
    b[4], b[5] = 2, 1
    if tur_bayti:
        b[8:11] = b"AI" + bytes([tur_bayti])
    struct.pack_into("<Q", b, 0x28, shoff)
    struct.pack_into("<HH", b, 0x3A, shentsize, shnum)
    return bytes(b)


def appimage_yaz(yol, tur_bayti=2):
    bas = elf64(tur_bayti)
    konum = 0x1000 + 64 * 3
    with open(yol, "wb") as f:
        f.write(bas + b"\0" * (konum - len(bas)) + b"hsqs" + b"\0" * 100)
    return konum


def test_tur_ve_konum(tmp_path):
    y = tmp_path / "Krita-5.2.6-x86_64.AppImage"
    konum = appimage_yaz(y)
    assert appimage.tur(str(y)) == 2
    assert appimage.elf_boyu(str(y)) == konum
    assert appimage.squashfs_konumu(str(y)) == konum
    d = tmp_path / "duz.bin"
    d.write_bytes(elf64(0))
    assert appimage.tur(str(d)) == 0
    (tmp_path / "metin.txt").write_text("merhaba")
    assert appimage.tur(str(tmp_path / "metin.txt")) == 0


def test_squashfs_imzasi_yoksa_hata(tmp_path):
    y = tmp_path / "a.AppImage"
    y.write_bytes(elf64(2) + b"\0" * 0x2000)
    import pytest
    with pytest.raises(ValueError):
        appimage.squashfs_konumu(str(y))


def test_dosyadan_ad():
    assert appimage.dosyadan_ad("/x/Krita-5.2.6-x86_64.AppImage") == "Krita"
    assert appimage.dosyadan_ad("Obsidian-1.7.7.AppImage") == "Obsidian"
    assert appimage.dosyadan_ad("balenaEtcher-1.19.25-x64.AppImage") == "balenaEtcher"
    assert appimage.dosyadan_ad("uygulama.appimage") == "uygulama"


def test_masaustu_coz():
    m = appimage.masaustu_coz("[Desktop Entry]\nName=Krita\nName[tr]=Krita Çizim\nComment=Boya\nIcon=krita\n"
                              "StartupWMClass=krita\nCategories=Graphics;\n")
    assert m == {"ad": "Krita Çizim", "aciklama": "Boya", "simge": "krita", "wmclass": "krita",
                 "kategori": "Graphics;", "mime": ""}
    assert appimage.masaustu_coz("bozuk") == {}


def test_exec_alinti():
    for yol in ("/home/emre/a b/x.AppImage", '/tmp/"t".AppImage'):
        satir = appimage.exec_alinti(yol)
        # .desktop dize kaçışı çözülür (\\ → \), sonra Exec tırnak kuralları: shlex aynı sonucu verir
        assert shlex.split(satir.replace("\\\\", "\\"))[0] == yol
    # $ ve ` Desktop Entry Spec'e göre ters bölüyle kaçar (dize kaçışıyla ikilenmiş hâli)
    assert appimage.exec_alinti("/t/$a`b") == '"/t/\\\\$a\\\\`b"'


def test_bilgi_oku_unsquashfs_ile(tmp_path, monkeypatch):
    y = tmp_path / "Ornek-1.0-x86_64.AppImage"
    konum = appimage_yaz(y)
    monkeypatch.setattr(appimage.shutil, "which", lambda ad: "/usr/bin/" + ad)
    cagri = {}

    def sahte(komut, **_k):
        cagri["komut"] = komut
        hedef = komut[komut.index("-d") + 1]
        os.makedirs(hedef)
        with open(os.path.join(hedef, "ornek.desktop"), "w", encoding="utf-8") as f:
            f.write("[Desktop Entry]\nType=Application\nName=Örnek Uygulama\nIcon=ornek\nStartupWMClass=Ornek\n")
        with open(os.path.join(hedef, "ornek.png"), "wb") as f:
            f.write(b"\x89PNG\r\n\x1a\n")
    b = appimage.bilgi_oku(str(y), sahte)
    assert cagri["komut"][:6] == ["unsquashfs", "-q", "-n", "-o", str(konum), "-d"]
    assert b["ad"] == "Örnek Uygulama" and b["wmclass"] == "Ornek" and b["simge"].endswith("ornek.png")
    import shutil
    shutil.rmtree(b["gecici"])


def test_simge_bul_kok_disina_cikmaz(tmp_path):
    if not bag_kurulabilir(tmp_path):
        import pytest
        pytest.skip("sembolik bağ kurulamıyor")
    kok = tmp_path / "kok"
    kok.mkdir()
    (tmp_path / "gizli.png").write_bytes(b"\x89PNG")
    os.symlink(str(tmp_path / "gizli.png"), str(kok / ".DirIcon"))
    assert appimage.simge_bul(str(kok), "") == ""
    (kok / "ic.png").write_bytes(b"\x89PNG")
    os.remove(str(kok / ".DirIcon"))
    os.symlink("ic.png", str(kok / ".DirIcon"))
    assert appimage.simge_bul(str(kok), "yok").endswith("ic.png")


def test_ekle_liste_kaldir(tmp_path, veri):
    kaynak = tmp_path / "Krita-5.2.6-x86_64.AppImage"
    appimage_yaz(kaynak)
    simge = tmp_path / "s.png"
    simge.write_bytes(b"\x89PNG\r\n\x1a\nxx")
    d = appimage.ekle(str(kaynak), {"ad": "Krita", "simge": str(simge), "wmclass": "krita", "aciklama": "Çizim"})
    metin = open(d, encoding="utf-8").read()
    hedef = os.path.join(str(veri), "angora", "appimage", "krita.AppImage")
    assert os.path.isfile(hedef)
    if os.name != "nt":
        assert os.stat(hedef).st_mode & 0o111
    assert "StartupWMClass=krita" in metin and "%U" in metin and "Name=Krita" in metin
    l = appimage.liste()
    assert len(l) == 1 and l[0]["kimlik"] == "krita" and l[0]["yol"] == hedef and l[0]["boyut"] > 0
    assert appimage.ekle(str(kaynak), {"ad": "Krita"}).endswith("angora-appimage-krita-2.desktop")
    assert appimage.kaldir("krita")
    assert not os.path.exists(hedef) and not os.path.exists(d)
    assert [u["kimlik"] for u in appimage.liste()] == ["krita-2"]
    assert not appimage.kaldir("../x")
    assert os.path.isfile(str(kaynak))           # kullanıcının indirdiği özgün dosyaya dokunulmaz
