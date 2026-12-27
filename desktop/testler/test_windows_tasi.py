import json
import os
import sqlite3

import pytest

from angora import windows_tasi as wt

GB = 1024 ** 3


def _yaz(yol, icerik=b"x"):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol, "wb") as f:
        f.write(icerik)


@pytest.fixture
def windows(tmp_path):
    """Sahte Windows bölümü: iki kullanıcı, OneDrive, tarayıcılar, duvar kâğıdı, programlar, hiberfil."""
    k = tmp_path / "win"
    _yaz(str(k / "Windows" / "System32" / "kernel32.dll"))
    u = k / "Users" / "Emre"
    _yaz(str(u / "Desktop" / "not.txt"), b"merhaba")
    _yaz(str(u / "Desktop" / "Kisayol.lnk"))
    _yaz(str(u / "Desktop" / "desktop.ini"))
    _yaz(str(u / "Documents" / "tez" / "bolum1.docx"), b"a" * 1000)
    _yaz(str(u / "Documents" / "~$bolum1.docx"))
    _yaz(str(u / "Pictures" / "tatil.jpg"), b"\xff\xd8\xff" + b"0" * 97)
    _yaz(str(u / "OneDrive" / "Masaüstü" / "bulut.txt"), b"bulut")
    _yaz(str(u / "NTUSER.DAT"))
    (u / "Music").mkdir()
    _yaz(str(k / "Users" / "Public" / "Desktop" / "x.txt"))
    _yaz(str(k / "Users" / "Default" / "Desktop" / "x.txt"))
    _yaz(str(k / "Users" / "Bos" / "AppData" / "x"))
    # Program Files
    for d in ("Microsoft Office", "Steam", "Adobe\\Photoshop 2024", "VideoLAN", "Microsoft\\Edge", "7-Zip"):
        os.makedirs(str(k / "Program Files" / d.split("\\")[0] / (d.split("\\")[1] if "\\" in d else "")), exist_ok=True)
    os.makedirs(str(k / "Program Files (x86)" / "Google" / "Chrome"), exist_ok=True)
    os.makedirs(str(u / "AppData" / "Local" / "Discord"), exist_ok=True)
    os.makedirs(str(u / "AppData" / "Local" / "BraveSoftware" / "Brave-Browser"), exist_ok=True)
    # Duvar kâğıdı
    _yaz(str(u / "AppData" / "Roaming" / "Microsoft" / "Windows" / "Themes" / "TranscodedWallpaper"), b"\xff\xd8\xff\xe0" + b"0" * 20)
    return str(k)


# ── lsblk ────────────────────────────────────────────────────────
def test_bolumleri_ayikla():
    lsblk = {"blockdevices": [
        {"name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "size": 512 * GB, "children": [
            {"name": "nvme0n1p1", "path": "/dev/nvme0n1p1", "fstype": "vfat", "size": GB // 4,
             "parttype": "c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "mountpoints": ["/boot/efi"]},
            {"name": "nvme0n1p3", "path": "/dev/nvme0n1p3", "fstype": "ntfs", "label": "Windows", "size": 200 * GB,
             "parttype": "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7", "mountpoints": [None]},
            {"name": "nvme0n1p4", "path": "/dev/nvme0n1p4", "fstype": "ntfs", "size": GB,
             "parttype": "de94bba4-06d1-4d40-a16a-bfd50179d6ac", "mountpoints": [None]},
            {"name": "nvme0n1p5", "path": "/dev/nvme0n1p5", "fstype": "BitLocker", "size": 100 * GB,
             "mountpoints": [None]},
            {"name": "nvme0n1p6", "path": "/dev/nvme0n1p6", "fstype": "ntfs", "size": 50 * GB, "label": "Veri",
             "mountpoints": ["/media/emre/Veri"]},
            {"name": "nvme0n1p7", "path": "/dev/nvme0n1p7", "fstype": "ext4", "size": 200 * GB, "mountpoints": ["/"]},
        ]}]}
    b = wt.bolumleri_ayikla(lsblk)
    assert [x["aygit"] for x in b] == ["/dev/nvme0n1p3", "/dev/nvme0n1p5", "/dev/nvme0n1p6"]
    assert b[0]["etiket"] == "Windows" and not b[0]["kilitli"] and b[0]["bagli"] == ""
    assert b[1]["kilitli"]
    assert b[2]["bagli"] == "/media/emre/Veri"
    assert wt.bolumleri_ayikla({}) == [] and wt.bolumleri_ayikla(None) == []


def test_baglama_ciktisi_ve_hata():
    assert wt.baglama_ciktisi("Mounted /dev/sda3 at /media/emre/Windows\n") == "/media/emre/Windows"
    assert wt.baglama_ciktisi("Mounted /dev/sda3 at /media/emre/My Disk.") == "/media/emre/My Disk"
    assert wt.baglama_ciktisi("Error mounting") == ""
    assert "hızlı başlatma" in wt.baglama_hatasi("The disk contains an unclean file system (0, 0).\n"
                                                  "Windows is hibernated, refused to mount.")
    assert "izni" in wt.baglama_hatasi("Error mounting: GDBus.Error:org.freedesktop.UDisks2.Error.NotAuthorizedDismissed")
    assert wt.baglama_hatasi("") == "Disk açılamadı."


# ── Windows bölümü ───────────────────────────────────────────────
def test_windows_mu_ve_hizli_baslatma(windows, tmp_path):
    assert wt.windows_mu(windows)
    assert not wt.windows_mu(str(tmp_path))
    assert not wt.hizli_baslatma_mi(windows)
    _yaz(os.path.join(windows, "hiberfil.sys"), b"HIBR" + b"\0" * 100)
    assert wt.hizli_baslatma_mi(windows)
    _yaz(os.path.join(windows, "hiberfil.sys"), b"\0\0\0\0" + b"\0" * 100)    # devam edilmiş: sıfırlanmış başlık
    assert not wt.hizli_baslatma_mi(windows)


def test_buyuk_kucuk_harf_duyarsiz(windows):
    assert wt._yol(windows, "users", "emre", "DESKTOP")


def test_profiller(windows):
    p = wt.profiller(windows)
    assert [x["ad"] for x in p] == ["Emre"]                  # Public/Default/klasörsüz hesap yok
    k = {x["anahtar"]: x for x in p[0]["klasorler"]}
    assert set(k) == {"masaustu", "belgeler", "resimler", "muzik"}
    assert len(k["masaustu"]["kaynaklar"]) == 2              # Desktop + OneDrive/Masaüstü
    assert p[0]["onedrive"]


def test_dosyalari_gez_atlananlar(windows):
    masa = wt._yol(windows, "Users", "Emre", "Desktop")
    adlar = sorted(g for g, _b, _m in wt.dosyalari_gez(masa))
    assert adlar == ["not.txt"]                               # .lnk ve desktop.ini yok
    belge = wt._yol(windows, "Users", "Emre", "Documents")
    assert [g.replace("\\", "/") for g, _b, _m in wt.dosyalari_gez(belge)] == ["tez/bolum1.docx"]   # ~$ yok
    assert wt.boyut_hesapla([masa, belge]) == (7 + 1000, 2)


def test_dosyalari_gez_sembolik_bag_izlenmez(tmp_path):
    k = tmp_path / "k"
    _yaz(str(k / "a.txt"))
    hedef = tmp_path / "dis"
    _yaz(str(hedef / "gizli.txt"))
    try:
        os.symlink(str(hedef), str(k / "My Music"), target_is_directory=True)
    except (OSError, NotImplementedError):
        pytest.skip("bu sistemde sembolik bağ oluşturulamıyor")
    assert [g for g, _b, _m in wt.dosyalari_gez(str(k))] == ["a.txt"]


# ── Hedefler, yer, güvenlik ──────────────────────────────────────
def test_hedef_dizinler(tmp_path):
    ev = str(tmp_path)
    ud = ('XDG_DESKTOP_DIR="$HOME/Masaüstü"\nXDG_DOCUMENTS_DIR="$HOME/Belgeler"\nXDG_MUSIC_DIR="$HOME"\n'
          'XDG_PICTURES_DIR="/veri/Resimler"\n')
    h = wt.hedef_dizinler(ev, ud)
    assert h["masaustu"] == ev + "/Masaüstü"
    assert h["resimler"] == "/veri/Resimler"
    assert h["muzik"] == os.path.join(ev, "Müzik")           # "$HOME" = kapatılmış → varsayılan ad
    assert h["indirilenler"] == os.path.join(ev, "İndirilenler")


def test_yer_yeterli_mi():
    assert wt.yer_yeterli_mi(10 * GB, 12 * GB)
    assert not wt.yer_yeterli_mi(10 * GB, 10 * GB + GB // 2)    # en az 1 GB kalmalı
    assert not wt.yer_yeterli_mi(100 * GB, 104 * GB)            # %5 pay


def test_guvenli_hedef_mi(tmp_path):
    kok = str(tmp_path / "win")
    os.makedirs(kok)
    assert not wt.guvenli_hedef_mi(kok, [kok])
    assert not wt.guvenli_hedef_mi(os.path.join(kok, "Users"), [kok])
    assert wt.guvenli_hedef_mi(str(tmp_path / "windows-degil"), [kok])
    assert wt.guvenli_hedef_mi(str(tmp_path / "win2"), [kok])    # ön ek benzerliği yanıltmaz


def test_cakisma_adi():
    var = {"/e/a.txt", "/e/a (Windows).txt"}
    assert wt.cakisma_adi("/e/b.txt", var.__contains__) == "/e/b.txt"
    assert wt.cakisma_adi("/e/a.txt", var.__contains__) == "/e/a (Windows 2).txt"


# ── Kopyalama ────────────────────────────────────────────────────
def test_kopyalayici(windows, tmp_path):
    ev = tmp_path / "ev"
    masa_k = wt._yol(windows, "Users", "Emre", "Desktop")
    belge_k = wt._yol(windows, "Users", "Emre", "Documents")
    _yaz(str(ev / "Masaüstü" / "not.txt"), b"eski icerik farkli")      # çakışma: yeni adla gelir
    isler = [(masa_k, str(ev / "Masaüstü")), (belge_k, str(ev / "Belgeler"))]
    toplam, _ = wt.boyut_hesapla([masa_k, belge_k])
    ilerlemeler = []
    k = wt.Kopyalayici(isler, toplam, [windows], ilerleme=lambda b, t, a: ilerlemeler.append((b, t)))
    s = k.calistir()
    assert s["kopyalanan"] == 2 and not s["hatalar"] and not s["iptal"]
    assert (ev / "Masaüstü" / "not (Windows).txt").read_bytes() == b"merhaba"
    assert (ev / "Masaüstü" / "not.txt").read_bytes() == b"eski icerik farkli"
    assert (ev / "Belgeler" / "tez" / "bolum1.docx").stat().st_size == 1000
    assert ilerlemeler[-1] == (toplam, toplam)
    assert not list((ev / "Belgeler").rglob("*.angora-tasi"))
    # Yeniden çalıştırma: aynı dosyalar atlanır, kopya çoğalmaz
    s2 = wt.Kopyalayici(isler, toplam, [windows]).calistir()
    assert s2["kopyalanan"] == 0 and s2["atlanan"] == 2


def test_kopyalayici_windowsa_yazmaz(windows):
    masa_k = wt._yol(windows, "Users", "Emre", "Desktop")
    s = wt.Kopyalayici([(masa_k, os.path.join(windows, "kopya"))], 10, [windows]).calistir()
    assert s["kopyalanan"] == 0 and s["hatalar"]
    assert not os.path.exists(os.path.join(windows, "kopya"))


def test_kopyalayici_iptal(windows, tmp_path):
    belge_k = wt._yol(windows, "Users", "Emre", "Documents")
    s = wt.Kopyalayici([(belge_k, str(tmp_path / "B"))], 1000, [windows], iptal=lambda: True).calistir()
    assert s["iptal"] and s["kopyalanan"] == 0


# ── Yer imleri ───────────────────────────────────────────────────
CHROME = {"roots": {
    "bookmark_bar": {"type": "folder", "name": "Bookmarks bar", "children": [
        {"type": "url", "name": "Haber <b>", "url": "https://ornek.com/?a=1&b=2"},
        {"type": "url", "name": "Zararlı", "url": "javascript:alert(1)"},
        {"type": "folder", "name": "İş", "children": [{"type": "url", "name": "Nitro", "url": "https://nitro.example"}]}]},
    "other": {"type": "folder", "name": "Other", "children": []},
    "synced": {"type": "folder", "name": "Mobile", "children": [{"type": "url", "name": "", "url": "http://m.example"}]}}}


def test_chromium_agaci():
    a = wt.chromium_agaci(CHROME)
    assert [d["ad"] for d in a] == ["Yer imleri çubuğu", "Mobil yer imleri"]     # boş "Diğer" yok
    assert wt.say(a) == 3                                                           # javascript: atlandı
    assert a[1]["cocuklar"][0]["ad"] == "http://m.example"
    assert wt.chromium_agaci({}) == []


def test_chromium_profilleri(windows):
    ud = os.path.join(wt._yol(windows, "Users", "Emre"), "AppData", "Local", "Google", "Chrome", "User Data")
    _yaz(os.path.join(ud, "Default", "Bookmarks"), json.dumps(CHROME).encode())
    _yaz(os.path.join(ud, "Profile 2", "Bookmarks"), b"{}")
    _yaz(os.path.join(ud, "System Profile", "Bookmarks"), b"{}")
    p = wt.chromium_profilleri(wt._yol(windows, "Users", "Emre"))
    assert [(t, a) for t, a, _y in p] == [("Google Chrome", ""), ("Google Chrome", "Profile 2")]


def _places(yol, kayitlar):
    """Asgari Firefox places.sqlite şeması."""
    c = sqlite3.connect(yol)
    c.executescript("CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT);"
                    "CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER,"
                    " position INTEGER, title TEXT, guid TEXT);")
    c.executemany("INSERT INTO moz_bookmarks VALUES (?,?,?,?,?,?,?)", [
        (1, 2, None, 0, 0, "", "root________"), (2, 2, None, 1, 0, "menu", "menu________"),
        (3, 2, None, 1, 1, "toolbar", "toolbar_____"), (5, 2, None, 1, 3, "unfiled", "unfiled_____")] + kayitlar)
    c.executemany("INSERT INTO moz_places VALUES (?,?)", [(10, "https://a.example"), (11, "place:sort=8"),
                                                          (12, "https://b.example")])
    c.commit()
    c.close()


def test_firefox_agaci(tmp_path):
    y = str(tmp_path / "places.sqlite")
    _places(y, [(20, 1, 10, 3, 1, "A", "x1"), (21, 1, 11, 3, 0, "Son", "x2"), (22, 2, None, 2, 0, "Klasör", "x3"),
                (23, 1, 12, 22, 0, "B", "x4"), (24, 3, None, 2, 1, "", "x5")])
    a = wt.firefox_agaci(y)
    assert a["arac"] == [{"ad": "A", "url": "https://a.example"}]           # place: sorgusu atlandı
    assert a["menu"] == [{"ad": "Klasör", "cocuklar": [{"ad": "B", "url": "https://b.example"}]}]
    assert a["diger"] == []


def test_html_uret_kacis_ve_birlesik():
    h = wt.html_uret([("Chrome — Emre", wt.chromium_agaci(CHROME)), ("Boş", [])],
                     mevcut={"arac": [{"ad": "Firefox araç", "url": "https://f.example"}], "menu": [], "diger": []})
    assert h.startswith("<!DOCTYPE NETSCAPE-Bookmark-file-1>")
    assert 'HREF="https://ornek.com/?a=1&amp;b=2"' in h and "Haber &lt;b&gt;" in h
    assert "javascript:" not in h
    assert 'PERSONAL_TOOLBAR_FOLDER="true"' in h and "https://f.example" in h     # mevcut korunur
    assert "<H3>Windows&#x27;tan</H3>" in h and "Chrome — Emre" in h and "<H3>Boş</H3>" not in h
    assert h.count("<DL><p>") == h.count("</DL><p>")


def test_firefox_profili_ve_ice_aktarma(tmp_path):
    ev = str(tmp_path)
    ff = os.path.join(ev, ".mozilla", "firefox")
    os.makedirs(os.path.join(ff, "abc.default-esr"))
    with open(os.path.join(ff, "profiles.ini"), "w", encoding="utf-8") as f:
        f.write("[Install3B6073811A6ABF12]\nDefault=abc.default-esr\nLocked=1\n\n"
                "[Profile0]\nName=default-esr\nIsRelative=1\nPath=abc.default-esr\n")
    p = wt.firefox_profili(ev)
    assert p == os.path.join(ff, "abc.default-esr")
    with open(os.path.join(p, "prefs.js"), "w", encoding="utf-8") as f:
        f.write('user_pref("browser.startup.page", 3);\nuser_pref("browser.places.importBookmarksHTML", false);\n')
    _places(os.path.join(p, "places.sqlite"), [])
    yedek = wt.firefox_ice_aktarmayi_hazirla(p, "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n")
    assert os.path.exists(yedek)
    prefs = open(os.path.join(p, "prefs.js"), encoding="utf-8").read()
    assert prefs.count("importBookmarksHTML") == 1 and 'importBookmarksHTML", true' in prefs
    assert "browser.startup.page" in prefs
    assert open(os.path.join(p, "bookmarks.html"), encoding="utf-8").read().startswith("<!DOCTYPE")
    assert wt.firefox_profili(str(tmp_path / "yok")) == ""


def test_firefox_aciksa_dokunulmaz(tmp_path):
    p = str(tmp_path)
    try:
        os.symlink("127.0.0.1:+1234", os.path.join(p, "lock"))
    except (OSError, NotImplementedError):
        pytest.skip("bu sistemde sembolik bağ oluşturulamıyor")
    assert wt.firefox_calisiyor(p)
    with pytest.raises(RuntimeError):
        wt.firefox_ice_aktarmayi_hazirla(p, "x")
    assert not os.path.exists(os.path.join(p, "bookmarks.html"))


# ── Duvar kâğıdı, programlar ─────────────────────────────────────
def test_duvar_kagidi(windows):
    d = wt.duvar_kagidi(wt._yol(windows, "Users", "Emre"))
    assert d and d[0].endswith("TranscodedWallpaper") and d[1] == ".jpg"
    assert wt.duvar_kagidi(wt._yol(windows, "Users", "Bos")) is None


def test_program_onerileri(windows):
    adlar = wt.program_dizinleri(windows, [wt._yol(windows, "Users", "Emre")])
    bulunan = [p["ad"] for p in wt.program_onerileri(adlar)]
    for ad in ("Microsoft Office", "Adobe Photoshop", "Steam", "Discord", "Google Chrome", "Brave",
               "VLC / PotPlayer / KMPlayer / MPC-HC", "WinRAR / 7-Zip / WinZip"):
        assert ad in bulunan, ad
    assert not any("Edge" in a for a in bulunan)                    # her Windows'ta var: önerilmez
    assert len(bulunan) == len(set(bulunan))


def test_kisa_desen_tam_parca():
    assert wt._eslesir("zoom", "zoom")
    assert wt._eslesir("zoom", "roaming\\zoom")
    assert not wt._eslesir("zoom", "zoomit64")
    assert wt._eslesir("steam", "steam")
    assert not wt._eslesir("anki", "bankingapp")


def test_flathub_kimlikleri_bicim():
    import re
    for p in wt.PROGRAMLAR:
        assert p["oneriler"], p["ad"]
        for o in p["oneriler"]:
            if "flathub" in o:
                assert re.fullmatch(r"[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}", o["flathub"]), o["flathub"]
                assert o.get("ad")


def test_boyut_yazi():
    assert wt.boyut_yazi(512) == "512 bayt"
    assert wt.boyut_yazi(1_500_000) == "1,5 MB"
    assert wt.boyut_yazi(2_000_000_000) == "2,0 GB"
