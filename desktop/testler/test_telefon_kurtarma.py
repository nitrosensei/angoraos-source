"""Telefon Kurtarma: çıktı çözümleme, kip belirleme, öneriler, yedek akışı (sahte adb / idevicebackup2). Seri numaraları uydurma."""
import datetime
import json
import os
import plistlib
import stat
import sys
import threading

import pytest

from angora import telefon_kurtarma as tk

UDID = "00000000-000AAAAAAAAA0001"
SERI = "TEST0123456"
KURTARMA_SERI = "CPID:8101 CPRV:11 CPFM:03 SCEP:01 BDID:0C ECID:000AAAAAAAAA0001 IBFL:3D SRTG:[iBoot-0000.0.0]"
posix = pytest.mark.skipif(os.name != "posix", reason="sahte araçlar kabuk betiği")


def u(satici, kimlik, seri="", arayuzler=(), usb="1-1", urun="", uretici=""):
    return {"usb": usb, "satici": satici, "urunKimligi": kimlik, "urun": urun, "uretici": uretici, "seri": seri, "arayuzler": list(arayuzler)}


# ── Kipler ──
@pytest.mark.parametrize("aygit,beklenen", [
    (u("05ac", "12a8"), ("iphone", "normal")), (u("05ac", "1281"), ("iphone", "kurtarma")), (u("05ac", "1227"), ("iphone", "dfu")),
    (u("05ac", "024f", urun="Magic Keyboard"), None), (u("18d1", "4ee0", arayuzler=[("ff", "42", "03")]), ("android", "fastboot")),
    (u("2717", "ff48", arayuzler=[("ff", "ff", "00"), ("ff", "42", "01")]), ("android", "adb")),
    (u("04e8", "685d", arayuzler=[("02", "02", "01")]), ("android", "download")), (u("046d", "c52b"), None)])
def test_usb_kip(aygit, beklenen):
    assert tk.usb_kip(aygit) == beklenen


def test_usb_tara(tmp_path):
    def yaz(d, **k):
        (tmp_path / d).mkdir()
        for a, v in k.items():
            (tmp_path / d / a).write_text(v + "\n")
    yaz("usb1", idVendor="1d6b")
    yaz("1-2", idVendor="18D1", idProduct="4EE0", serial=SERI)
    yaz("1-2:1.0", bInterfaceClass="ff", bInterfaceSubClass="42", bInterfaceProtocol="03")
    l = tk.usb_tara(str(tmp_path))
    assert len(l) == 1 and l[0]["seri"] == SERI and tk.usb_kip(l[0]) == ("android", "fastboot")
    assert tk.usb_tara(str(tmp_path / "yok")) == []


ADB = f"""* daemon started successfully
List of devices attached
{SERI}            device usb:1-2 product:lavender model:Redmi_Note_7 device:lavender transport_id:1
TEST2                  unauthorized usb:1-3 transport_id:2
TEST3                  no permissions (user in plugdev group; are your udev rules wrong?); see [http://x] usb:1-4 transport_id:3
TEST4                  recovery usb:1-5 product:x model:y device:z transport_id:4
TEST5                  sideload usb:1-6 transport_id:5
192.168.1.9:5555       device product:tv model:TV device:tv transport_id:6
"""


def test_adb_aygitlari():
    a = tk.adb_aygitlari(ADB)
    assert {k: v["kip"] for k, v in a.items()} == {"1-2": "hazir", "1-3": "yetkisiz", "1-4": "izin-yok", "1-5": "recovery",
                                                  "1-6": "sideload", "192.168.1.9:5555": "hazir"}
    assert a["1-2"]["model"] == "Redmi Note 7" and tk.adb_aygitlari("List of devices attached\n\n") == {}


def test_birlestir():
    adb = [("ff", "42", "01")]
    servis = [{"kimlik": "iphone-" + UDID, "tur": "iphone", "ad": "Deneme iPhone", "model": "iPhone 12", "durum": "guven-bekliyor", "konumlar": []},
              {"kimlik": "android-MTP1", "tur": "android", "ad": "Galaxy", "durum": "hazir", "konumlar": [{}]},
              {"kimlik": "android-" + SERI, "tur": "android", "ad": "x", "durum": "hazir", "marka": "xiaomi", "konumlar": []},
              {"kimlik": "kamera-1", "tur": "kamera"}]
    l = tk.birlestir([u("05ac", "12a8", UDID.replace("-", ""), usb="1-1"), u("2717", "ff48", SERI, adb, "1-2"),
                      u("05ac", "1281", KURTARMA_SERI, usb="1-9"), u("046d", "c52b")], tk.adb_aygitlari(ADB), servis)
    assert [(a["ad"], a["kip"]) for a in l] == [("Deneme iPhone", "guven-bekliyor"), ("Redmi Note 7", "hazir"), ("iPhone", "kurtarma"),
                                               ("Galaxy", "ayiklama-kapali")]
    assert l[0]["seri"] == UDID and l[1]["marka"] == "xiaomi" and l[2]["kimlik"] == "iphone-0x000aaaaaaaaa0001"
    assert l[3]["dosyaVar"] and all(a["kipAd"] and a["seviye"] in ("iyi", "bekle", "sorun") for a in l)
    # Servis henüz görmediyse telefon yine listede
    assert tk.birlestir([u("05ac", "12a8", "ABC")], {}, [])[0]["kip"] == "baglaniyor"


def test_cikis_takibi():
    k = {"kimlik": "iphone-0x1", "tur": "iphone", "kip": "kurtarma"}
    normal = {"kimlik": "iphone-x", "tur": "iphone", "kip": "guven-bekliyor"}
    t = tk.CikisTakibi(k, [k], 0)
    assert [t.gor([k], 5), t.gor([], 10), t.gor([normal], 30)] == ["", "", "acildi"]
    t = tk.CikisTakibi(k, [k, normal], 0)                     # başka bir iPhone zaten takılı: o sayılmaz
    assert [t.gor([normal], 10), t.gor([k, normal], 20)] == ["", "geri-dondu"]
    assert tk.CikisTakibi(k, [k], 0).gor([k], 31) == "olmadi"
    t = tk.CikisTakibi(k, [k], 0)
    assert [t.gor([], 60), t.gor([], 121)] == ["", "acildi"]


# ── Teşhis ──
IOREG = plistlib.dumps({"IORegistry": {"CycleCount": 412, "DesignCapacity": 2815, "NominalChargeCapacity": 2308, "Serial": "GIZLI"}}).decode()


def test_iphone_bilgi():
    genel = "DeviceClass: iPhone\nDeviceName: Deneme: iPhone\nInternationalMobileEquipmentIdentity: 000000000000000\nPhoneNumber: +900000000000\n" \
            "ProductVersion: 18.2\nBuildVersion: 22C152\nSerialNumber: GIZLI\n"
    disk = "AmountDataAvailable: 3000000000\nTotalDataAvailable: 2500000000\nTotalDataCapacity: 114000000000\nTotalDiskCapacity: 128000000000\n"
    b = tk.iphone_bilgi(genel, disk, "BatteryCurrentCapacity: 64\nBatteryIsCharging: true\n", "true\n", IOREG)
    assert b == {"surum": "iOS 18.2", "yapi": "22C152", "sifreli": True, "pil": 64, "sarjda": True, "depoToplam": 128000000000,
                 "depoBos": 3000000000, "veri": 111000000000, "dongu": 412, "saglik": 82}
    assert "GIZLI" not in str(b) and "0000000" not in str(b).replace("000000000", "")
    assert tk.iphone_bilgi("", "", "", "", "ERROR: x") == {"surum": "", "yapi": "", "sifreli": False}
    assert tk.iphone_pil("<?xml bozuk") == {}


def test_kurtarma_bilgi():
    c = "CPID: 0x8101\nECID: 0x000aaaaaaaaa0001\nSRNM: GIZLI\nIMEI: GIZLI\nMODE: Recovery\nPRODUCT: iPhone13,2\nMODEL: d53gap\nNAME: iPhone 12\n"
    assert tk.kurtarma_bilgi(c) == {"ad": "iPhone 12", "model": "iPhone13,2"}
    assert tk.ecid(KURTARMA_SERI) == "0x000aaaaaaaaa0001" and tk.ecid("yok") == ""


PROP = """[ro.product.brand]: [samsung]
[ro.product.model]: [SM-A525F]
[ro.build.version.release]: [14]
[ro.build.version.sdk]: [34]
[ro.build.version.security_patch]: [2024-08-01]
[ro.boot.verifiedbootstate]: [green]
[ro.serialno]: [GIZLI]
"""
PIL = """Current Battery Service state:
  AC powered: false
  USB powered: true
  status: 2
  health: 2
  level: 71
  scale: 100
  temperature: 312
  mSavedBatteryAsoc: 87
  mSavedBatteryUsage: 48211
"""
DF = "Filesystem      1K-blocks     Used Available Use% Mounted on\n/dev/block/dm-49 110000000 99000000  11000000  90% /data\n"


def test_android_bilgi():
    b = tk.android_bilgi(PROP, PIL, "", DF, "3024000.52 1.0\n")
    assert b["ad"] == "Samsung SM-A525F" and b["surum"] == "Android 14" and b["yama"] == "2024-08-01"
    assert (b["pil"], b["sarjda"], b["saglik"], b["dongu"], b["pilIsi"]) == (71, True, 87, 482, 31.2)
    assert b["depoToplam"] == 110000000 * 1024 and b["depoBos"] == 11000000 * 1024 and b["acikGun"] == 35
    assert "GIZLI" not in str(b)
    p = tk.android_pil("  level: 50\n  scale: 100\n  health: 3\n", "  Estimated battery capacity: 5000 mAh\n  Last learned battery capacity: 3900 mAh\n")
    assert p["pilSorun"] == "asiri-isinma" and p["saglik"] == 78
    assert tk.android_adi({"ro.product.marketname": "Redmi Note 12 Pro", "ro.product.model": "x"}) == "Redmi Note 12 Pro"
    assert tk.android_bilgi("", "", "", "", "")["surum"] == ""


def test_fastboot_bilgi():
    assert tk.fastboot_bilgi("product: lavender\nFinished. Total time: 0.001s\n(bootloader) unlocked: yes\n") == {"model": "lavender", "kilitAcik": True}


def test_oneriler():
    g = datetime.date(2026, 12, 23)
    l = tk.oneriler("android", tk.android_bilgi(PROP, PIL, "", DF, "3024000 1"), None, g)
    assert [o["baslik"] for o in l] == ["Güvenlik yaması eski", "Uzun süredir kapanmadı", "Bu bilgisayarda yedeği yok"]
    l = tk.oneriler("iphone", {"depoToplam": 128 * tk.GB, "depoBos": tk.GB // 2, "saglik": 74, "pil": 10}, 0, g)
    assert l[0]["seviye"] == "kritik" and {"Pil yıpranmış", "Pil azaldı", "Yedek eskimiş"} <= {o["baslik"] for o in l}
    simdi = datetime.datetime(2026, 12, 22).timestamp()
    assert [o["seviye"] for o in tk.oneriler("iphone", {"depoToplam": 128 * tk.GB, "depoBos": 60 * tk.GB, "saglik": 95, "pil": 80}, simdi, g)] == ["iyi"]


def test_metinlerde_yasak_konu_ve_em_dash_yok():
    kok = os.path.join(os.path.dirname(tk.__file__), "..")
    for yol in ("angora/telefon_kurtarma.py", "angora/telefon_kurtarma_arka.py", "uygulamalar/telefon-kurtarma/Ana.qml"):
        with open(os.path.join(kok, yol), encoding="utf-8") as f:
            m = f.read()
        assert "\u2014" not in m and "yakında" not in m.lower()
        for k in ("frp", "icloud kilidi", "etkinleştirme kilidi"):
            assert k not in m.lower()


# ── Yedek klasörü ──
def test_yer_karari():
    assert tk.yer_karari(tk.GB, 0) == "yok" and tk.yer_karari(50 * tk.GB, 60 * tk.GB) == "supheli" and tk.yer_karari(80 * tk.GB, 60 * tk.GB) == "var"


@posix
def test_gizli_dizin(tmp_path):
    secilen = tmp_path / "disk"
    secilen.mkdir(mode=0o755)
    kok = tk.yedek_koku(str(secilen))
    assert tk.yedek_koku(kok) == kok
    os.makedirs(kok, mode=0o755)
    assert tk.gizli_dizin(os.path.join(kok, "iPhone"), kok)
    for d in (kok, os.path.join(kok, "iPhone")):
        assert stat.S_IMODE(os.stat(d).st_mode) == 0o700
    assert stat.S_IMODE(os.stat(secilen).st_mode) == 0o755


def _iphone_yedegi(d, durum="finished"):
    os.makedirs(d)
    for ad, v in (("Info", {"Device Name": "Deneme iPhone", "Product Version": "18.2", "Product Type": "iPhone13,2",
                            "Last Backup Date": datetime.datetime(2026, 12, 1, 9, 0)}),
                  ("Status", {"SnapshotState": durum}), ("Manifest", {"IsEncrypted": True})):
        with open(os.path.join(d, ad + ".plist"), "wb") as f:
            plistlib.dump(v, f)


def test_yedekleri_bul(tmp_path):
    kok = str(tmp_path)
    assert tk.yedekleri_bul(kok) == []
    _iphone_yedegi(os.path.join(kok, "iPhone", UDID))
    _iphone_yedegi(os.path.join(kok, "iPhone", "yarim"), "new")
    os.makedirs(os.path.join(kok, "iPhone", "bos"))
    d = tk.android_dizini(kok, "Redmi: Note/7", SERI)
    assert SERI not in d and ":" not in os.path.basename(d)
    os.makedirs(d)
    assert tk.android_dizini(kok, "Yeni ad", SERI) == d
    tk.android_kaydet(d, {"ad": "Redmi Note 7"}, SERI, [{"paket": "com.ornek", "surum": "3"}], True)
    l = tk.yedekleri_bul(kok)
    assert [(y["tur"], y["tam"]) for y in l][0] == ("android", True) and len(l) == 3
    y = next(y for y in l if y["anahtar"] == "iphone-" + UDID)
    assert y["sifreli"] and y["tam"] and y["zaman"] == datetime.datetime(2026, 12, 1, 9, tzinfo=datetime.timezone.utc).timestamp()
    assert SERI not in open(os.path.join(d, "bilgi.json"), encoding="utf-8").read()


# ── iPhone yedeği ──
def test_cozucu():
    c = tk.Cozucu()
    c.besle("Backup directory is \"/x\"\r\nRequesting backup from device...\r\n")
    assert c.asama == "hazirlik"
    c.besle("*** Waiting for passcode to be entered on the device ***\r\n")
    assert c.asama == "parola"
    c.besle("Receiving files\r\n\r[=====     ]  90% (1.8 MB/2.0 MB)     \r[==")
    assert (c.asama, c.oran) == ("kopya", 0)                      # dosya çubuğu genel ilerleme sayılmaz
    assert c.besle("=       ]  12% Finished\r\n") and c.oran == 0.12
    c.besle("Could not remove 'x': y (2)\r\n[====] 100% Finished\r\nReceived 5 files from device.\r\nBackup Successful.\r\n")
    assert (c.oran, c.sonuc) == (1, "tamam")
    c = tk.Cozucu()
    c.besle("ErrorCode 105: Insufficient free disk space (MBErrorDomain/105)\nBackup Failed (Error Code 105).\n")
    assert c.sonuc == "hata" and "boş yer" in tk.yedek_hatasi(c.hata, c.kod)


def test_yedek_hatasi_kimlik_sizdirmaz():
    assert "Hata 42" in tk.yedek_hatasi("ERROR: device " + UDID + " odd", 42) and UDID not in tk.yedek_hatasi("ERROR: " + UDID)
    assert "yanlış" in tk.yedek_hatasi("Invalid password (MBErrorDomain/207)", 207)
    assert "kilit" in tk.yedek_hatasi("Device locked (MBErrorDomain/208)", 208)


def test_parola_argumanda_degil():
    komut, ortam = tk.sifre_komutu(UDID, True, "çok gizli 1")
    assert "çok gizli 1" not in komut and ortam == {"BACKUP_PASSWORD": "çok gizli 1"} and komut[-1] == "on"


@pytest.fixture
def arac(tmp_path, monkeypatch):
    """PATH'in başına sahte araç koyar."""
    d = tmp_path / "bin"
    d.mkdir()
    monkeypatch.setenv("PATH", str(d) + os.pathsep + os.environ["PATH"])

    def yaz(ad, betik):
        (d / ad).write_text(f"#!{sys.executable}\n" + betik)
        (d / ad).chmod(0o755)
    return yaz


@posix
def test_pty_kos(arac, tmp_path):
    arac("idevicebackup2", "import os,sys,time,signal\n"
         "if 'encryption' in sys.argv:\n"
         "    print('Backup encryption has been enabled successfully.' if os.environ.get('BACKUP_PASSWORD')=='p1' else 'Could not enable backup encryption.'); sys.exit()\n"
         "print('Receiving files'); open(os.path.join(sys.argv[-1],'d'),'w').close()\n"
         "d=[0]\nsignal.signal(signal.SIGINT, lambda *a: d.__setitem__(0,1))\n"
         "for i in range(0,101,20):\n"
         "    print('[==] %3d%% Finished' % i, flush=True); time.sleep(0.3)\n"
         "    if d[0]: print('Backup Aborted.'); sys.exit(1)\n"
         "print('Backup Successful.')\n")
    oranlar, c = [], tk.Cozucu()
    r = tk.pty_kos(tk.yedek_komutu(UDID, str(tmp_path)), c, lambda: oranlar.append(c.oran), threading.Event())
    assert r["durum"] == "tamam" and oranlar[-1] == 1 and stat.S_IMODE(os.stat(tmp_path / "d").st_mode) == 0o600
    e, c = threading.Event(), tk.Cozucu()
    assert tk.pty_kos(tk.yedek_komutu(UDID, str(tmp_path)), c, lambda: c.oran >= 0.2 and e.set(), e)["durum"] == "iptal" and c.oran < 1
    k, o = tk.sifre_komutu(UDID, True, "p1")
    assert tk.pty_kos(k, tk.Cozucu(), lambda: None, threading.Event(), ortam=o)["durum"] == "tamam"
    assert tk.pty_kos(["olmayan-arac-x"], tk.Cozucu(), lambda: None, threading.Event())["durum"] == "hata"


# ── Android ──
def test_goreli_yol():
    assert tk.goreli_yol("/sdcard/DCIM/Camera/a b.jpg") == "DCIM/Camera/a b.jpg"
    assert tk.goreli_yol("/storage/1A2B-3C4D/DCIM/x.jpg") == "SD kart 1A2B-3C4D/DCIM/x.jpg"
    for k in ("/sdcard/../data/x", "/sdcard/DCIM/../../x", "/etc/passwd", "/sdcard//x", "goreli"):
        assert tk.goreli_yol(k) == ""


def test_tarama_coz():
    c = "ERISIM\r\n12 1700000000 /sdcard/DCIM/Camera/a b.jpg\r\n5 1 /sdcard/DCIM/.thumbnails/1.jpg\r\n7 2 /storage/1A2B-3C4D/Download/x.pdf\r\n" \
        "9 3 /sdcard/Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/i.jpg\r\n9 3 /sdcard/Baska/x\r\nfind: hata\r\n"
    erisim, l = tk.tarama_coz(c)
    assert erisim and [(o["goreli"].split("/")[-1], o["kategori"], o["boyut"]) for o in l] == [("a b.jpg", "foto", 12), ("x.pdf", "belge", 7), ("i.jpg", "whatsapp", 9)]
    assert tk.tarama_coz("") == (False, [])


def test_grupla():
    def o(y, b):
        return {"uzak": y, "boyut": b}
    g = list(tk.grupla([o("/a/1", 5), o("/b/1", 5), o("/a/2", 5), o("/a/3", 100)], bayt=50))
    assert [[x["uzak"] for x in y] for y in g] == [["/a/1", "/a/2"], ["/a/3"], ["/b/1"]] and list(tk.grupla([])) == []


def test_uygulamalar():
    assert tk.uygulamalar_coz("package:org.x versionCode:12\r\npackage:com.a\npackage:kotu;rm versionCode:1\nhata\n") == \
        [{"paket": "com.a", "surum": "0"}, {"paket": "org.x", "surum": "12"}]
    assert tk.apk_yollari("package:/data/app/~~a==/org.x-b==/base.apk\npackage:/data/../x.apk\npackage:/data/app/x/split_tr.apk\n") == \
        ["/data/app/~~a==/org.x-b==/base.apk", "/data/app/x/split_tr.apk"]


SAHTE_ADB = """import os,sys,shutil
kok=os.environ['SAHTE_TELEFON']; a=sys.argv[3:]
open(os.environ['SAHTE_GUNLUK'],'a').write(repr(a)+'\\n')
if a[0]=='get-state': print('device'); sys.exit()
if a[0]=='shell':
    p=a[1].split()[-1]; print('package:/data/app/%s/base.apk' % p); sys.exit()
if a[1]=='-a': a.pop(1)
kod=0
for y in a[1:-1]:
    if 'bozuk' in y: open(os.path.join(a[-1],os.path.basename(y)),'w').write('x'); kod=1; continue
    shutil.copy2(kok+y, a[-1])
sys.exit(kod)
"""


@posix
def test_android_kopyala_artimli(arac, tmp_path, monkeypatch):
    arac("adb", SAHTE_ADB)
    tel, dizin, gunluk = tmp_path / "tel", str(tmp_path / "yedek"), tmp_path / "gunluk"
    monkeypatch.setenv("SAHTE_TELEFON", str(tel))
    monkeypatch.setenv("SAHTE_GUNLUK", str(gunluk))
    tk.gizli_dizin(dizin)
    dosyalar = {"/sdcard/DCIM/a b.jpg": "bir", "/sdcard/DCIM/c.jpg": "iki!", "/sdcard/DCIM/bozuk.jpg": "tam dosya", "/sdcard/Download/d.pdf": "belge",
                "/data/app/org.x/base.apk": "apk"}
    for y, i in dosyalar.items():
        os.makedirs(str(tel) + os.path.dirname(y), exist_ok=True)
        with open(str(tel) + y, "w") as f:
            f.write(i)
    _, l = tk.tarama_coz("ERISIM\n" + "".join(f"{len(i)} 100 {y}\n" for y, i in dosyalar.items()))
    assert len(l) == 4
    ilerleme = []
    r = tk.dosya_kopyala(SERI, tk.yeniler(l, {}, dizin), dizin, lambda *a: ilerleme.append(a), threading.Event(), bos=lambda y: 10 ** 12)
    assert (r["biten"], r["hatali"], r["durum"]) == (3, 1, "tamam") and ilerleme[-1][0] == ilerleme[-1][1]
    hedef = os.path.join(dizin, "Dosyalar", "DCIM", "a b.jpg")
    assert open(hedef).read() == "bir" and stat.S_IMODE(os.stat(os.path.dirname(hedef)).st_mode) == 0o700
    assert not os.path.exists(os.path.join(dizin, ".yarim")) and not os.path.exists(os.path.join(dizin, "Dosyalar", "DCIM", "bozuk.jpg"))
    # İkinci çalıştırma: yalnız eksik kalan; yedekten silinen dosya da yeniden istenir
    assert [o["goreli"] for o in tk.yeniler(l, tk.kayit_oku(dizin), dizin)] == ["DCIM/bozuk.jpg"]
    os.remove(hedef)
    assert len(tk.yeniler(l, tk.kayit_oku(dizin), dizin)) == 2
    # Yer yok / iptal
    assert tk.dosya_kopyala(SERI, l, dizin, lambda *a: None, threading.Event(), bos=lambda y: 0)["durum"] == "hata"
    e = threading.Event()
    e.set()
    assert tk.dosya_kopyala(SERI, l, dizin, lambda *a: None, e, bos=lambda y: 10 ** 12)["durum"] == "iptal"
    # APK
    uyg = [{"paket": "org.x", "surum": "3"}]
    k = [tk.apk_kopyala(SERI, uyg, dizin, lambda *a: None, threading.Event(), bos=lambda y: 10 ** 12) for _ in range(2)]
    assert (k[0]["biten"], k[1]["atlanan"]) == (1, 1) and os.path.isfile(os.path.join(dizin, "Uygulamalar", "org.x", "3", "base.apk"))
    # Telefona yalnız okuma komutları gitti
    assert all(s.startswith(("['pull'", "['shell', 'pm path", "['get-state'")) for s in open(gunluk).read().splitlines())
    json.load(open(os.path.join(dizin, "kayit.json")))
