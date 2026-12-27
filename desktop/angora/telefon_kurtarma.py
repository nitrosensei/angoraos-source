"""Telefon Kurtarma: iş mantığı (Qt'siz; testler/test_telefon_kurtarma.py). Arka uç: telefon_kurtarma_arka.py.

Yalnız okur ve kopyalar: telefona yazılım yüklemez, silmez, sıfırlamaz, bölüm yazmaz. Telefonda durum değiştiren üç
komut vardır, üçü de kullanıcı onayıyla: iPhone yedek şifrelemesi (açma/kapatma), iPhone'u kurtarma kipinden çıkarma
(irecovery -n: auto-boot=true + yeniden başlat) ve Android'i fastboot'tan normal yeniden başlatma (fastboot reboot).

Kurallar: komutlar her zaman liste; seri numarası, UDID, ECID günlüğe ve hata iletisine yazılmaz; yedek parolası komut
satırına değil yalnız alt sürecin ortamına (BACKUP_PASSWORD) konur."""
import datetime
import hashlib
import json
import os
import plistlib
import posixpath
import re
import shutil
import signal
import subprocess
import time

USB = "/sys/bus/usb/devices"
GB = 1000 ** 3
EN_AZ_BOS = 2 * GB              # bundan az yer varken yedek başlatılmaz
DUR_BOS = 500 * 1000 ** 2       # yedek sürerken yer bunun altına inerse durdurulur
KLASOR_ADI = "Telefon Yedekleri"

# kip → (kısa ad, seviye, sade açıklama). seviye: iyi | bekle | sorun
KIPLER = {
    "hazir": ("Bağlı", "iyi", ""),
    "baglaniyor": ("Bağlanıyor", "bekle", "Telefon tanınıyor. Uzun sürerse telefonun kilidini açıp kabloyu yeniden takın."),
    "guven-bekliyor": ("Güven bekliyor", "bekle",
                       "Telefonun kilidini açın ve ekrandaki “Bu Bilgisayara Güven” sorusunda “Güven”e dokunun."),
    "kilitli": ("Kilitli", "bekle", "Telefonun kilidini açın, sonra “Güven”e dokunun."),
    "reddedildi": ("Güvenilmedi", "sorun", "Telefonda “Güvenme” seçildi. Kabloyu çıkarıp takın ve “Güven”e dokunun."),
    "kurtarma": ("Kurtarma kipi", "sorun",
                 "iPhone kurtarma kipinde açılmış; ekranında kablo ve bilgisayar resmi görünür. Çoğu zaman yarıda kalan bir "
                 "güncellemeden sonra olur. Verileriniz silinmeden normal açılmayı denetebilirsiniz."),
    "dfu": ("DFU kipi", "sorun",
            "iPhone'un ekranı siyah ama bilgisayara bağlı (DFU). Bu kipten bilgisayardan çıkarılamaz. Zorla yeniden başlatın: "
            "sesi aç tuşuna basıp bırakın, sesi kıs tuşuna basıp bırakın, sonra Apple logosu gelene kadar yan tuşu basılı tutun."),
    "yetkisiz": ("İzin bekliyor", "bekle",
                 "Telefonun kilidini açın ve “USB hata ayıklamasına izin verilsin mi?” sorusunda “İzin ver”e dokunun."),
    "cevrimdisi": ("Yanıt vermiyor", "bekle", "Telefon yanıt vermiyor. Kilidini açın, kabloyu çıkarıp yeniden takın."),
    "izin-yok": ("Erişilemiyor", "sorun",
                 "Bilgisayar bu telefona erişemedi. Kabloyu çıkarıp takın; olmazsa oturumu kapatıp yeniden açın."),
    "ayiklama-kapali": ("Sınırlı bağlantı", "bekle",
                        "Telefon bağlı, ama durumunun okunması ve yedek alınması için USB hata ayıklaması gerekiyor."),
    "recovery": ("Recovery kipi", "sorun",
                 "Telefon recovery menüsünde açılmış. Normal açmak için ses tuşlarıyla “Reboot system now” satırına gelip güç "
                 "tuşuna basın. “Wipe data / factory reset” bütün verilerinizi siler; onu seçmeyin."),
    "sideload": ("Sideload bekliyor", "sorun",
                 "Telefon bir güncelleme dosyası bekliyor. Vazgeçmek için telefondaki menüden geri dönüp “Reboot system now”u seçin."),
    "fastboot": ("Fastboot kipi", "sorun",
                 "Telefon önyükleyicide (fastboot) bekliyor. Verileriniz yerinde durur; çoğu zaman yeniden başlatmak yeterlidir."),
    "download": ("Samsung Download kipi", "sorun",
                 "Telefon Samsung Download kipinde. Çıkmak için sesi kıs ve güç tuşlarını birlikte, ekran kapanana kadar "
                 "(yaklaşık 10 saniye) basılı tutun."),
}


def kip_bilgisi(kip):
    ad, seviye, metin = KIPLER.get(kip, KIPLER["baglaniyor"])
    return {"kipAd": ad, "seviye": seviye, "kipMetin": metin}


# ── Komut çalıştırma ─────────────────────────────────────────────
def var_mi(arac):
    return shutil.which(arac) is not None


def kos(komut, zaman=10, ortam=None):
    """(kod, stdout, stderr). Hata metnine komut satırı (seri numarası) karışmaz."""
    try:
        r = subprocess.run(komut, capture_output=True, stdin=subprocess.DEVNULL, timeout=zaman,
                           env=dict(os.environ, LC_ALL="C", **(ortam or {})))
        return r.returncode, r.stdout.decode("utf-8", "replace"), r.stderr.decode("utf-8", "replace")
    except subprocess.TimeoutExpired:
        return 124, "", "zaman aşımı"
    except OSError:
        return 127, "", "araç çalıştırılamadı"


# ── Bağlı aygıtlar ve kipleri ────────────────────────────────────
def _oku(yol):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def usb_tara(kok=None):
    """[{usb, satici, urunKimligi, urun, uretici, seri, arayuzler: [(sınıf, alt, protokol)]}]; komut çalıştırmaz."""
    kok = kok or os.environ.get("ANGORA_USB_KOK") or USB
    try:
        adlar = sorted(os.listdir(kok))
    except OSError:
        return []
    liste = []
    for ad in adlar:
        d = os.path.join(kok, ad)
        satici = "" if ":" in ad or ad.startswith("usb") else _oku(d + "/idVendor").lower()
        if not satici:
            continue
        liste.append({"usb": ad, "satici": satici, "urunKimligi": _oku(d + "/idProduct").lower(), "urun": _oku(d + "/product"),
                      "uretici": _oku(d + "/manufacturer"), "seri": _oku(d + "/serial"),
                      "arayuzler": [tuple(_oku(os.path.join(kok, a, "bInterface" + x)).lower()
                                          for x in ("Class", "SubClass", "Protocol"))
                                    for a in adlar if a.startswith(ad + ":")]})
    return liste


def usb_kip(u):
    """(tür, kip) ya da None. kip "adb" ise asıl durumu `adb devices` söyler; "normal" ise angora-telefon servisi."""
    if u["satici"] == "05ac":
        k = u["urunKimligi"]
        if k in ("1227", "1222"):
            return "iphone", "dfu"
        if k in ("1280", "1281", "1282", "1283"):
            return "iphone", "kurtarma"
        if k.startswith("12") or re.search(r"iPhone|iPad|iPod", u["urun"]):
            return "iphone", "normal"
        return None
    if ("ff", "42", "03") in u["arayuzler"]:
        return "android", "fastboot"
    if ("ff", "42", "01") in u["arayuzler"]:
        return "android", "adb"
    if u["satici"] == "04e8" and u["urunKimligi"] in ("685d", "6601", "68c3"):
        return "android", "download"
    return None


ADB_KIP = {"device": "hazir", "unauthorized": "yetkisiz", "authorizing": "yetkisiz", "connecting": "baglaniyor",
           "offline": "cevrimdisi", "recovery": "recovery", "sideload": "sideload", "rescue": "sideload"}


def adb_aygitlari(cikti):
    """`adb devices -l` → {usb yolu ya da seri: {seri, kip, model}}. Ağdaki aygıtlar (usb: alanı yok) seriyle girer."""
    sonuc = {}
    for s in cikti.splitlines():
        m = re.match(r"^(\S+)\s+(no permissions|[a-z]+)\b(.*)$", s)
        if not m or s.startswith(("List of", "*")):
            continue
        seri, durum, kalan = m.groups()
        usb = re.search(r"\busb:(\S+)", kalan)
        model = re.search(r"\bmodel:(\S+)", kalan)
        a = {"seri": seri, "kip": "izin-yok" if durum == "no permissions" else ADB_KIP.get(durum, "baglaniyor"),
             "model": model.group(1).replace("_", " ") if model else ""}
        sonuc[usb.group(1) if usb else seri] = a
    return sonuc


def ecid(seri):
    """Kurtarma/DFU'daki iPhone'un USB seri dizgisinden ECID (irecovery -i için)."""
    m = re.search(r"\bECID:([0-9A-Fa-f]{8,16})\b", seri or "")
    return "0x" + m.group(1).lower() if m else ""


def birlestir(usb, adb, servis):
    """USB taraması + adb durumu + angora-telefon servisinin listesi → uygulamanın aygıt listesi."""
    def sade(s):
        return (s or "").replace("-", "").lower()
    servis = [a for a in servis if a.get("tur") in ("iphone", "android")]
    kullanilan, liste = set(), []

    def servisten(tur, *seriler):
        aranan = {sade(s) for s in seriler if s}
        for i, a in enumerate(servis):
            if a["tur"] == tur and sade(a.get("kimlik", "").split("-", 1)[-1]) in aranan:
                kullanilan.add(i)
                return a
        return {}

    for u in usb:
        k = usb_kip(u)
        if not k:
            continue
        tur, kip = k
        if tur == "iphone":
            s = servisten("iphone", u["seri"], u["usb"])
            ad = "iPad" if "iPad" in u["urun"] else "iPhone"
            a = {"kimlik": s.get("kimlik") or "iphone-" + (ecid(u["seri"]) or u["seri"] or u["usb"]), "ad": ad, "model": "",
                 "seri": u["seri"], "marka": "apple"}
            if kip == "normal":
                a.update(seri=s.get("kimlik", "iphone-").split("-", 1)[1], ad=s.get("ad") or ad, model=s.get("model") or "")
                kip = s.get("durum") or "baglaniyor"
        else:
            s = servisten("android", u["seri"], u["usb"])
            d = adb.get(u["usb"]) or adb.get(u["seri"]) or {}
            if kip == "adb":
                kip = d.get("kip", "baglaniyor")
            a = {"kimlik": "android-" + (u["seri"] or u["usb"]), "ad": d.get("model") or s.get("ad") or "Android telefon",
                 "model": u["uretici"], "seri": d.get("seri") or u["seri"], "marka": s.get("marka") or
                 ("samsung" if u["satici"] == "04e8" else "")}
        a.update(tur=tur, kip=kip, usb=u["usb"], dosyaVar=bool(s.get("konumlar")), servisKimlik=s.get("kimlik", ""))
        liste.append(a)
    for i, s in enumerate(servis):          # USB hata ayıklaması kapalı Android'ler (iPhone hep USB'de görünür)
        if i not in kullanilan and s["tur"] == "android":
            liste.append({"kimlik": s["kimlik"], "tur": "android", "ad": s.get("ad") or "Android telefon",
                          "model": s.get("model") or "", "marka": s.get("marka") or "", "seri": "", "usb": "",
                          "kip": "ayiklama-kapali", "dosyaVar": bool(s.get("konumlar")), "servisKimlik": s["kimlik"]})
    for a in liste:
        a.update(kip_bilgisi(a["kip"]))
    return liste


class CikisTakibi:
    """Kurtarma/fastboot'tan çıkış komutundan sonra: telefon gerçekten normal açıldı mı? (irecovery hep 0 döner.)"""

    def __init__(self, aygit, liste, simdi):
        self.kimlik, self.kip, self.tur, self.t0 = aygit["kimlik"], aygit["kip"], aygit["tur"], simdi
        self.gitti = False
        self.normal = self._normal(liste)

    def _normal(self, liste):
        return sum(a["tur"] == self.tur and a["kip"] not in ("kurtarma", "dfu", "fastboot", "download") for a in liste)

    def gor(self, liste, simdi):
        """"" (sürüyor) | "acildi" | "geri-dondu" | "olmadi" """
        burada = any(a["kimlik"] == self.kimlik and a["kip"] == self.kip for a in liste)
        if burada:
            return "geri-dondu" if self.gitti else ("olmadi" if simdi - self.t0 > 30 else "")
        self.gitti = True
        return "acildi" if self._normal(liste) > self.normal or simdi - self.t0 > 120 else ""


# ── Teşhis: çıktı çözümleme ──────────────────────────────────────
def _sayi(d):
    try:
        return int(str(d).strip())
    except (TypeError, ValueError):
        return None


def anahtar_deger(cikti, izinli):
    """"Anahtar: değer" satırları; yalnız izin verilen anahtarlar (IMEI, telefon numarası vb. hiç alınmaz)."""
    sonuc = {}
    for s in cikti.splitlines():
        k, ayrac, d = s.partition(":")
        if ayrac and k.strip() in izinli:
            sonuc.setdefault(k.strip(), d.strip())
    return sonuc


def iphone_pil(cikti):
    """`idevicediagnostics ioregentry AppleSmartBattery` (XML plist) → {saglik, dongu}."""
    b = cikti.find("<?xml")
    try:
        kok = plistlib.loads(cikti[b:].encode()) if b >= 0 else {}
    except Exception:  # noqa: BLE001  (yarım ya da bozuk çıktı: pil bilgisi gösterilmez)
        return {}
    d = kok.get("IORegistry", kok) if isinstance(kok, dict) else {}
    ic = d.get("BatteryData") if isinstance(d.get("BatteryData"), dict) else {}

    def al(k):
        return _sayi(d.get(k)) or _sayi(ic.get(k))
    sonuc = {}
    if al("CycleCount") is not None:
        sonuc["dongu"] = al("CycleCount")
    simdiki, tasarim = al("NominalChargeCapacity") or al("AppleRawMaxCapacity"), al("DesignCapacity")
    if simdiki and tasarim and tasarim > 500:
        sonuc["saglik"] = min(100, round(100 * simdiki / tasarim))
    return sonuc


def iphone_bilgi(genel, disk, pil, sifreli, ioreg):
    g = anahtar_deger(genel, {"DeviceName", "ProductType", "ProductVersion", "BuildVersion", "DeviceClass"})
    d = anahtar_deger(disk, {"TotalDiskCapacity", "TotalDataCapacity", "TotalDataAvailable", "AmountDataAvailable"})
    p = anahtar_deger(pil, {"BatteryCurrentCapacity", "BatteryIsCharging"})
    sonuc = {"surum": ("iPadOS " if g.get("DeviceClass") == "iPad" else "iOS ") + g["ProductVersion"] if g.get("ProductVersion") else "",
             "yapi": g.get("BuildVersion", ""), "sifreli": sifreli.strip().lower() == "true"}
    if _sayi(p.get("BatteryCurrentCapacity")) is not None:
        sonuc["pil"] = _sayi(p["BatteryCurrentCapacity"])
        sonuc["sarjda"] = p.get("BatteryIsCharging") == "true"
    toplam = _sayi(d.get("TotalDiskCapacity")) or _sayi(d.get("TotalDataCapacity"))
    bos = _sayi(d.get("AmountDataAvailable")) or _sayi(d.get("TotalDataAvailable"))
    if toplam and bos is not None:
        sonuc.update(depoToplam=toplam, depoBos=bos)
    if _sayi(d.get("TotalDataCapacity")) and bos is not None:
        sonuc["veri"] = max(0, _sayi(d["TotalDataCapacity"]) - bos)      # tam yedeğin üst sınırı
    sonuc.update(iphone_pil(ioreg))
    return sonuc


def iphone_oku(udid):
    def c(*komut, zaman=12):
        return kos([*komut], zaman)[1]
    return iphone_bilgi(c("ideviceinfo", "-u", udid), c("ideviceinfo", "-u", udid, "-q", "com.apple.disk_usage"),
                        c("ideviceinfo", "-u", udid, "-q", "com.apple.mobile.battery"),
                        c("ideviceinfo", "-u", udid, "-q", "com.apple.mobile.backup", "-k", "WillEncrypt"),
                        c("idevicediagnostics", "-u", udid, "ioregentry", "AppleSmartBattery"))


def kurtarma_bilgi(cikti):
    """`irecovery -q` → {ad, model}; IMEI, seri ve ECID satırları alınmaz."""
    d = anahtar_deger(cikti, {"NAME", "PRODUCT"})
    return {"ad": d.get("NAME", ""), "model": d.get("PRODUCT", "")}


def prop_coz(cikti):
    return dict(re.findall(r"^\[([^\]]+)\]: \[(.*?)\]\r?$", cikti, re.M))


def android_adi(p):
    for k in ("ro.product.marketname", "ro.product.odm.marketname", "ro.config.marketing_name", "ro.vendor.oplus.market.name",
              "ro.vivo.market.name"):
        if p.get(k):
            return p[k]
    marka, model = p.get("ro.product.brand", ""), p.get("ro.product.model", "")
    return model if model.lower().startswith(marka.lower()) else (marka[:1].upper() + marka[1:] + " " + model).strip()


def android_pil(dumpsys, kapasite=""):
    d = anahtar_deger(dumpsys, {"level", "scale", "health", "temperature", "AC powered", "USB powered", "Wireless powered",
                                "mSavedBatteryAsoc", "mSavedBatteryUsage", "Capacity level", "Cycle count"})
    sonuc = {}
    if _sayi(d.get("level")) is not None:
        sonuc["pil"] = round(100 * _sayi(d["level"]) / (_sayi(d.get("scale")) or 100))
        sonuc["sarjda"] = "true" in (d.get("AC powered"), d.get("USB powered"), d.get("Wireless powered"))
    if _sayi(d.get("temperature")):
        sonuc["pilIsi"] = _sayi(d["temperature"]) / 10
    if _sayi(d.get("health")) in (3, 4, 5, 6, 7):
        sonuc["pilSorun"] = {3: "asiri-isinma", 4: "olu", 5: "asiri-gerilim", 6: "ariza", 7: "soguk"}[_sayi(d["health"])]
    asoc, kullanim = _sayi(d.get("mSavedBatteryAsoc")), _sayi(d.get("mSavedBatteryUsage"))
    if asoc and 0 < asoc <= 100:                                  # Samsung: pilin kalan kapasite yüzdesi
        sonuc["saglik"] = asoc
    if kullanim and kullanim > 0:
        sonuc["dongu"] = kullanim // 100
    if _sayi(d.get("Cycle count")):
        sonuc["dongu"] = _sayi(d["Cycle count"])
    if "saglik" not in sonuc:
        t = re.search(r"Estimated battery capacity:\s*([\d.]+)", kapasite)
        o = re.search(r"Last learned battery capacity:\s*([\d.]+)", kapasite)
        if t and o and float(t[1]) > 500 and float(o[1]) > 500:
            sonuc["saglik"] = min(100, round(100 * float(o[1]) / float(t[1])))
    return sonuc


def df_coz(cikti):
    """`df -k /data` → (toplam, boş) bayt."""
    for s in cikti.splitlines()[1:]:
        m = re.search(r"\s(\d+)\s+(\d+)\s+(\d+)\s+\d+%\s", s)
        if m:
            return int(m[1]) * 1024, int(m[3]) * 1024
    return None


def android_bilgi(getprop, pil, kapasite, df, uptime):
    p = prop_coz(getprop)
    s = {"ad": android_adi(p), "surum": "Android " + p["ro.build.version.release"] if p.get("ro.build.version.release") else "",
         "sdk": _sayi(p.get("ro.build.version.sdk")) or 0, "yama": p.get("ro.build.version.security_patch", ""),
         "yapi": p.get("ro.build.display.id", ""), "kilitAcik": p.get("ro.boot.verifiedbootstate") == "orange"
         or p.get("ro.boot.flash.locked") == "0"}
    s.update(android_pil(pil, kapasite))
    d = df_coz(df)
    if d:
        s["depoToplam"], s["depoBos"] = d
    try:
        s["acikGun"] = int(float(uptime.split()[0]) // 86400)
    except (IndexError, ValueError):
        pass
    return s


def adb(seri, *k):
    return ["adb", "-s", seri, *k]


def android_oku(seri):
    def c(k, zaman=12):
        return kos(adb(seri, "shell", k), zaman)[1]
    return android_bilgi(c("getprop"), c("dumpsys battery"),
                         c("dumpsys batterystats | grep -m4 -i 'battery capacity'", 25), c("df -k /data"), c("cat /proc/uptime"))


def fastboot_bilgi(cikti):
    """`fastboot getvar …` (stderr) → {model, kilitAcik}"""
    d = anahtar_deger(cikti.replace("(bootloader) ", ""), {"product", "unlocked"})
    return {"model": d.get("product", ""), "kilitAcik": d.get("unlocked", "").lower() in ("yes", "true")}


# ── Öneriler ─────────────────────────────────────────────────────
def boyut_yazi(b):
    b, i = float(max(0, b)), 0
    while b >= 1000 and i < 4:
        b, i = b / 1000, i + 1
    return (f"{b:.0f}" if i == 0 else f"{b:.1f}".replace(".", ",")) + " " + ("bayt", "KB", "MB", "GB", "TB")[i]


def oneriler(tur, b, son_yedek=None, bugun=None):
    """Teşhis sonucundan sade öneriler: [{seviye: kritik|uyari|bilgi|iyi, baslik, metin}], önemliden önemsize."""
    bugun = bugun or datetime.date.today()
    l = []

    def ekle(seviye, baslik, metin):
        l.append({"seviye": seviye, "baslik": baslik, "metin": metin})
    if b.get("depoToplam"):
        bos, oran = b["depoBos"], b["depoBos"] / b["depoToplam"]
        if bos < GB or oran < 0.02:
            ekle("kritik", "Depolama dolu", f"Yalnızca {boyut_yazi(bos)} boş. Telefon donabilir, açılmayabilir ya da güncellenemeyebilir. "
                 "Önce yedek alın, sonra büyük videoları ve kullanmadığınız uygulamaları telefondan silin.")
        elif bos < 5 * GB or oran < 0.08:
            ekle("uyari", "Depolama azalıyor", f"{boyut_yazi(bos)} boş kaldı. Yavaşlama ve başarısız güncellemeler çoğu zaman "
                 "bundan olur. En az 10 GB boş yer bırakmaya çalışın.")
    sorun = {"asiri-isinma": "Pil aşırı ısınmış. Telefonu şarjdan çekin, kılıfını çıkarın ve soğumasını bekleyin.",
             "olu": "Telefon pilin ömrünün bittiğini bildiriyor. Pil yetkili serviste değiştirilmeli.",
             "asiri-gerilim": "Pil geriliminde sorun var. Başka bir şarj aleti ve kablo deneyin; sürerse servise götürün.",
             "ariza": "Telefon pilde arıza bildiriyor. Şişme varsa kullanmayın, yetkili servise götürün.",
             "soguk": "Pil çok soğuk. Telefon oda sıcaklığına gelince yeniden bakın."}.get(b.get("pilSorun"))
    if sorun:
        ekle("uyari" if b["pilSorun"] == "soguk" else "kritik", "Pilde sorun var", sorun)
    elif b.get("pilIsi", 0) >= 45:
        ekle("uyari", "Pil sıcak", f"Pil {b['pilIsi']:.0f} °C. Şarjdan çekin ve soğumasını bekleyin.")
    if b.get("saglik") and b["saglik"] < 80:
        ekle("uyari", "Pil yıpranmış", f"Pil ilk günkü kapasitesinin yaklaşık yüzde {b['saglik']} kadarını tutuyor. Ani kapanma ve "
             "yavaşlama bundan olabilir; pil değişimi çoğu zaman düzeltir.")
    if b.get("pil") is not None and b["pil"] < 20 and not b.get("sarjda"):
        ekle("uyari", "Pil azaldı", "Yedek almadan önce telefonu şarj edin; yarıda kapanırsa yedek eksik kalır.")
    try:
        yas = (bugun - datetime.date.fromisoformat(b.get("yama", ""))).days
        if yas > 365:
            ekle("uyari", "Güvenlik yaması eski", f"Son güvenlik yaması {yas // 30} ay önceki. Telefonda Ayarlar → Sistem → Yazılım "
                 "güncelleme bölümüne bakın. Güncelleme gelmiyorsa üretici desteği bitmiş olabilir; banka uygulamalarında dikkatli olun.")
        elif yas > 150:
            ekle("bilgi", "Güncelleme bekliyor olabilir", f"Son güvenlik yaması {yas // 30} ay önceki. Telefonda yazılım güncellemesini denetleyin.")
    except ValueError:
        pass
    if b.get("acikGun", 0) >= 30:
        ekle("bilgi", "Uzun süredir kapanmadı", f"Telefon {b['acikGun']} gündür açık. Yavaşlama ya da bağlantı sorunu varsa önce yeniden başlatın.")
    if tur == "android" and b.get("kilitAcik"):
        ekle("bilgi", "Önyükleyici kilidi açık", "Telefonun yazılım koruması kapalı. Bunu siz yapmadıysanız telefonu aldığınız yere sorun; "
             "bazı banka uygulamaları çalışmayabilir.")
    if son_yedek is None:
        ekle("bilgi", "Bu bilgisayarda yedeği yok", "Herhangi bir onarımdan önce bir yedek alın.")
    elif (time.mktime(bugun.timetuple()) - son_yedek) > 30 * 86400:
        ekle("bilgi", "Yedek eskimiş", "Son yedeğin üzerinden bir aydan fazla geçti.")
    sira = {"kritik": 0, "uyari": 1, "bilgi": 2}
    l.sort(key=lambda o: sira[o["seviye"]])
    if not any(o["seviye"] in ("kritik", "uyari") for o in l):
        l.insert(0, {"seviye": "iyi", "baslik": "Belirgin bir sorun görünmüyor", "metin": "Okunabilen değerler normal."})
    return l


# ── Yedek klasörü ────────────────────────────────────────────────
def yedek_koku(secilen):
    """Kullanıcının seçtiği klasörün içinde kendi klasörümüz (seçilen klasörün izinlerine dokunulmaz)."""
    secilen = os.path.abspath(secilen)
    return secilen if os.path.basename(secilen) == KLASOR_ADI else os.path.join(secilen, KLASOR_ADI)


def gizli_dizin(yol, kok=None):
    """yol'u (kok'un altındaki her basamağıyla) 0700 olarak oluşturur. İzin konamayan diskte (exFAT) False döner."""
    kok = kok or yol
    alt = os.path.relpath(yol, kok)
    basamak, tamam = kok, True
    for parca in [""] + ([] if alt == "." else alt.split(os.sep)):
        basamak = os.path.join(basamak, parca) if parca else basamak
        os.makedirs(basamak, mode=0o700, exist_ok=True)
        try:
            os.chmod(basamak, 0o700)
        except OSError:
            tamam = False
        tamam = tamam and (os.name != "posix" or os.stat(basamak).st_mode & 0o077 == 0)
    return tamam


def bos_yer(yol):
    """yol henüz yoksa var olan ilk üst klasörün diski."""
    while not os.path.isdir(yol) and os.path.dirname(yol) != yol:
        yol = os.path.dirname(yol)
    try:
        return shutil.disk_usage(yol).free
    except OSError:
        return 0


def yer_karari(bos, gereken):
    """"yok" (başlatma) | "supheli" (sor) | "var" """
    if bos < EN_AZ_BOS:
        return "yok"
    return "supheli" if bos < gereken + GB else "var"


def klasor_boyutu(yol):
    t = 0
    for d, _, dosyalar in os.walk(yol):
        for a in dosyalar:
            try:
                t += os.lstat(os.path.join(d, a)).st_size
            except OSError:
                pass
    return t


def _plist(yol):
    try:
        with open(yol, "rb") as f:
            d = plistlib.load(f)
        return d if isinstance(d, dict) else {}
    except Exception:  # noqa: BLE001  (yok, yarım ya da bozuk)
        return {}


def iphone_yedegi(dizin):
    """idevicebackup2 klasörü → {ad, model, surum, zaman, sifreli, tam}; yedek değilse None."""
    b = _plist(os.path.join(dizin, "Info.plist"))
    if not b:
        return None
    durum = _plist(os.path.join(dizin, "Status.plist"))
    zaman = b.get("Last Backup Date") or durum.get("Date")
    return {"tur": "iphone", "ad": str(b.get("Device Name") or "iPhone"), "model": str(b.get("Product Name") or b.get("Product Type") or ""),
            "surum": "iOS " + str(b["Product Version"]) if b.get("Product Version") else "",
            "zaman": zaman.replace(tzinfo=datetime.timezone.utc).timestamp() if isinstance(zaman, datetime.datetime) else 0,
            "sifreli": bool(_plist(os.path.join(dizin, "Manifest.plist")).get("IsEncrypted")),
            "tam": durum.get("SnapshotState") == "finished", "yol": dizin, "anahtar": "iphone-" + os.path.basename(dizin)}


def seri_ozeti(seri):
    return hashlib.sha256(("angora:" + seri).encode()).hexdigest()[:8]


def android_dizini(kok, ad, seri):
    """Aynı telefonun klasörü adı değişse de özetinden bulunur; klasör adında seri numarası yazmaz."""
    ust, oz = os.path.join(kok, "Android"), seri_ozeti(seri)
    try:
        for d in os.listdir(ust):
            if d.endswith(f"({oz})"):
                return os.path.join(ust, d)
    except OSError:
        pass
    ad = re.sub(r'[\\/:*?"<>|\x00-\x1f]', " ", ad or "").strip(" .")[:60] or "Android telefon"
    return os.path.join(ust, f"{ad} ({oz})")


def yedekleri_bul(kok):
    liste = []
    for tur in ("iPhone", "Android"):
        ust = os.path.join(kok, tur)
        try:
            adlar = os.listdir(ust)
        except OSError:
            continue
        for ad in adlar:
            d = os.path.join(ust, ad)
            y = iphone_yedegi(d) if tur == "iPhone" else _android_yedegi(d)
            if y:
                liste.append(y)
    liste.sort(key=lambda y: -y["zaman"])
    return liste


def _android_yedegi(d):
    try:
        with open(os.path.join(d, "bilgi.json"), encoding="utf-8") as f:
            b = json.load(f)
        return {"tur": "android", "ad": str(b["ad"]), "model": "", "surum": str(b.get("surum", "")), "zaman": float(b["zaman"]),
                "sifreli": False, "tam": bool(b.get("tam")), "yol": d, "anahtar": "android-" + str(b.get("ozet", "")),
                "dosya": int(b.get("dosya", 0)), "uygulama": int(b.get("uygulama", 0))}
    except (OSError, ValueError, KeyError, TypeError):
        return None


def json_yaz(yol, veri):
    gecici = yol + ".yeni"
    with open(os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False)
    os.replace(gecici, yol)


# ── iPhone yedeği (idevicebackup2) ───────────────────────────────
def yedek_komutu(udid, dizin):
    return ["idevicebackup2", "-u", udid, "backup", dizin]


def sifre_komutu(udid, ac, parola):
    """(komut, ortam): parola argümanda değil ortamda gider (/proc/PID/environ yalnız sahibine açık)."""
    return ["idevicebackup2", "-u", udid, "encryption", "on" if ac else "off"], {"BACKUP_PASSWORD": parola}


def yedek_hatasi(metin, kod=None):
    k = metin.lower()
    if kod == 105 or "not enough" in k or "no space" in k:
        return "Bilgisayarda yeterli boş yer kalmadı. Yer açın ya da başka bir yedek klasörü seçin."
    if kod == 208 or "device locked" in k or "passcode" in k:
        return "Telefon kilitliydi ya da parola girilmedi. Telefonun kilidini açın, istenirse parolanızı telefonda girip yeniden deneyin."
    if kod == 207 or "invalid password" in k or "wrong password" in k or "incorrect" in k:
        return "Yedek parolası yanlış."
    if "already enabled" in k:
        return "Yedek şifrelemesi zaten açık."
    if "is not enabled" in k:
        return "Yedek şifrelemesi zaten kapalı."
    if "refused to start" in k:
        return "Telefon yedeği başlatmadı. Telefonu yeniden başlatıp deneyin."
    if "no device found" in k or "lockdownd" in k or "could not receive" in k or "mux" in k:
        return "Telefonla bağlantı koptu. Kabloyu denetleyin, telefonun kilidini açıp yeniden deneyin."
    if "find my" in k:
        return "Telefon bu işlemi şu anki ayarlarıyla kabul etmedi."
    return "İşlem tamamlanamadı. Telefonun kilidini açın, kabloyu yeniden takıp deneyin." + (f" (Hata {kod})" if kod else "")


class Cozucu:
    """idevicebackup2 çıktısı (yedek ve şifreleme). besle(parça) → bir şey değiştiyse True."""

    def __init__(self):
        self.asama, self.oran, self.sonuc, self.kod, self.hata = "hazirlik", 0.0, "", None, ""
        self._kalan = ""

    def besle(self, metin):
        parcalar = re.split(r"[\r\n]", self._kalan + metin)
        self._kalan = parcalar.pop()[-4000:]
        once = (self.asama, self.oran, self.sonuc)
        for s in parcalar:
            self._satir(s.strip())
        return once != (self.asama, self.oran, self.sonuc)

    def bitir(self):
        self.besle("\n")

    def _satir(self, s):
        m = re.search(r"\]\s+(\d{1,3})% Finished", s)
        if m:                                                    # genel ilerleme; dosya başına çubukta "Finished" yok
            self.asama, self.oran = "kopya", max(self.oran, min(100, int(m[1])) / 100)
        elif s.startswith("Receiving files"):
            self.asama = "kopya"
        elif "Waiting for passcode" in s or s.startswith("Please confirm"):
            self.asama = "parola"
        elif s.startswith("Backup Successful") or re.match(r"Backup encryption has been (en|dis)abled", s):
            self.sonuc = "tamam"
        elif s.startswith("Backup Aborted") or "cancelled the backup process" in s:
            self.sonuc = "iptal"
        elif s.startswith(("Backup Failed", "Could not", "No device found")) or s.startswith("ERROR"):
            self.sonuc, self.hata = "hata", self.hata or s
            m = re.search(r"Error Code (\d+)", s)
            if m and not self.kod:
                self.kod = int(m[1])
        else:
            m = re.match(r"ErrorCode (\d+): (.*)", s)
            if m and int(m[1]):
                self.kod, self.hata = int(m[1]), m[2]


def pty_kos(komut, cozucu, degisti, iptal, denetle=None, ortam=None):
    """Komutu sözde uçbirimde çalıştırır (boruda satırlar tamponda bekler, "parolanızı girin" geç görünürdü).
    iptal: threading.Event → SIGINT (idevicebackup2 düzgün kapanır), 20 sn sonra SIGKILL. denetle() doluysa da durur."""
    import pty
    import select
    ana, uc = pty.openpty()
    try:
        s = subprocess.Popen(komut, stdin=subprocess.DEVNULL, stdout=uc, stderr=uc, start_new_session=True, umask=0o077,
                             env=dict(os.environ, LC_ALL="C", **(ortam or {})))
    except OSError:
        os.close(ana)
        return {"durum": "hata", "ileti": "Gerekli araç (libimobiledevice-utils) kurulu değil."}
    finally:
        os.close(uc)
    durduruldu, neden, son_denetim = 0.0, "", time.monotonic()
    try:
        while True:
            hazir, _, _ = select.select([ana], [], [], 0.3)
            if hazir:
                try:
                    v = os.read(ana, 65536)
                except OSError:
                    v = b""
                if not v:
                    break
                if cozucu.besle(v.decode("utf-8", "replace")):
                    degisti()
            elif s.poll() is not None:
                break
            simdi = time.monotonic()
            if denetle and not neden and simdi - son_denetim > 3:
                son_denetim, neden = simdi, denetle() or ""
            if (iptal.is_set() or neden) and not durduruldu:
                durduruldu = simdi
                s.send_signal(signal.SIGINT)
            elif durduruldu and simdi - durduruldu > 20:
                s.kill()
    finally:
        os.close(ana)
        if s.poll() is None:
            try:
                s.wait(20)
            except subprocess.TimeoutExpired:
                s.kill()
                s.wait()
    cozucu.bitir()
    if neden:
        return {"durum": "hata", "ileti": neden}
    if cozucu.sonuc == "tamam":
        return {"durum": "tamam", "ileti": ""}
    if iptal.is_set() or cozucu.sonuc == "iptal":
        return {"durum": "iptal", "ileti": ""}
    return {"durum": "hata", "ileti": yedek_hatasi(cozucu.hata, cozucu.kod)}


# ── Android: dosyalar ────────────────────────────────────────────
KATEGORILER = [
    ("foto", "Fotoğraf ve videolar", ("DCIM", "Pictures", "Movies")),
    ("belge", "Belgeler ve indirilenler", ("Documents", "Download")),
    ("ses", "Müzik ve ses kayıtları", ("Music", "Recordings", "Voice Recorder", "MIUI/sound_recorder")),
    ("whatsapp", "WhatsApp fotoğraf, video ve belgeleri", ("Android/media/com.whatsapp/WhatsApp/Media", "WhatsApp/Media")),
]
SD = re.compile(r"^/storage/([0-9A-F]{4}-[0-9A-F]{4})/")


def tara_komutu():
    """Telefonda çalışan sabit betik (değişken girdi yok): klasörlerdeki dosyalar "boyut zaman yol" olarak."""
    dizinler = [f"/sdcard/{d}" for _, _, ds in KATEGORILER for d in ds]
    sd = [f"/storage/[0-9A-F]*-[0-9A-F]*/{d}" for d in ("DCIM", "Pictures", "Movies", "Documents", "Download", "Music")]
    return ("[ -d /sdcard/Android ] && echo ERISIM; for d in " + " ".join(f'"{d}"' for d in dizinler) + " " + " ".join(sd)
            + "; do [ -d \"$d\" ] && find \"$d\" -type f -exec stat -c '%s %Y %n' {} + ; done 2>/dev/null")


def goreli_yol(uzak):
    """Telefondaki yol → yedekteki göreli yol; beklenmeyen kök ya da ".." → "" (dosya atlanır)."""
    m = SD.match(uzak)
    if uzak.startswith("/sdcard/"):
        y = uzak[len("/sdcard/"):]
    elif m:
        y = f"SD kart {m[1]}/" + uzak[m.end():]
    else:
        return ""
    return "" if any(p in ("", ".", "..") for p in y.split("/")) or "\0" in y else y


def kategori_bul(goreli):
    y = re.sub(r"^SD kart [^/]+/", "", goreli)
    return next((k for k, _, ds in KATEGORILER if any(y.startswith(d + "/") for d in ds)), "")


def tarama_coz(cikti):
    """→ (erişim var mı, [{uzak, goreli, boyut, zaman, kategori}])"""
    satirlar, liste = cikti.replace("\r\n", "\n").split("\n"), []
    for s in satirlar:
        m = re.match(r"^(\d+) (\d+) (/.+)$", s)
        g = goreli_yol(m[3]) if m else ""
        if not g or any(p in (".thumbnails", ".trashed", ".Trash", ".nomedia") for p in g.split("/")):
            continue
        k = kategori_bul(g)
        if k:
            liste.append({"uzak": m[3], "goreli": g, "boyut": int(m[1]), "zaman": int(m[2]), "kategori": k})
    return "ERISIM" in satirlar or bool(liste), liste


def yeniler(liste, kayit, dizin):
    """Artımlı: kayıttaki boyut ve zamanı aynı olup yedekte de duran dosyalar yeniden kopyalanmaz."""
    sonuc = []
    for o in liste:
        try:
            if kayit.get(o["goreli"]) == [o["boyut"], o["zaman"]] and \
                    os.path.getsize(os.path.join(dizin, "Dosyalar", *o["goreli"].split("/"))) == o["boyut"]:
                continue
        except OSError:
            pass
        sonuc.append(o)
    return sonuc


def grupla(liste, en_cok=40, bayt=64 * 1000 ** 2):
    """Aynı klasördeki dosyalar tek `adb pull`a: süreç başına düşen süre azalır, ilerleme ve iptal yine sık olur."""
    grup, toplam = [], 0
    for o in sorted(liste, key=lambda o: (posixpath.dirname(o["uzak"]), o["uzak"])):
        if grup and (posixpath.dirname(grup[0]["uzak"]) != posixpath.dirname(o["uzak"]) or len(grup) >= en_cok
                     or toplam + o["boyut"] > bayt):
            yield grup
            grup, toplam = [], 0
        grup.append(o)
        toplam += o["boyut"]
    if grup:
        yield grup


def _bekle(komut, iptal, her=None):
    """Komutu çalıştırır, 0,4 sn'de bir her() çağırır; iptalde süreci bitirir. Çıkış kodu (iptalde None)."""
    try:
        s = subprocess.Popen(komut, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True, **({"umask": 0o077} if os.name == "posix" else {}))
    except OSError:
        return 127
    while True:
        try:
            return s.wait(0.4)
        except subprocess.TimeoutExpired:
            if iptal.is_set():
                s.terminate()
                try:
                    s.wait(5)
                except subprocess.TimeoutExpired:
                    s.kill()
                    s.wait()
                return None
            if her:
                her()


KOPTU = "Telefonla bağlantı koptu. Kopyalananlar duruyor; yeniden başlattığınızda kalan yerden sürer."
YER_BITTI = "Bilgisayarda yer kalmadığı için durduruldu. Kopyalananlar duruyor; yer açıp yeniden başlatın."


def bagli_mi(seri):
    return kos(adb(seri, "get-state"), 10)[1].strip() == "device"


def dosya_kopyala(seri, liste, dizin, ilerleme, iptal, bos=bos_yer):
    """liste'yi dizin/Dosyalar altına kopyalar. Önce .yarim'a çekilir, boyutu tutunca yerine taşınır: yedekte yarım
    dosya kalmaz. Telefondan silinen dosya yedekten silinmez. → {biten, hatali, durum, ileti}"""
    hedef_kok, yarim, kayit_yolu = os.path.join(dizin, "Dosyalar"), os.path.join(dizin, ".yarim"), os.path.join(dizin, "kayit.json")
    kayit = kayit_oku(dizin)
    shutil.rmtree(yarim, ignore_errors=True)
    toplam, bayt, biten, hatali = sum(o["boyut"] for o in liste), 0, 0, 0
    durum, ileti = "tamam", ""
    for grup in grupla(liste):
        gb = sum(o["boyut"] for o in grup)
        if iptal.is_set():
            durum = "iptal"
            break
        if bos(dizin) < gb + DUR_BOS:
            durum, ileti = "hata", YER_BITTI
            break
        gizli_dizin(yarim)
        ad = posixpath.basename(grup[0]["uzak"])
        ilerleme(bayt, toplam, biten, len(liste), ad)
        kod = _bekle(adb(seri, "pull", "-a", *[o["uzak"] for o in grup], yarim), iptal,
                     lambda: ilerleme(bayt + klasor_boyutu(yarim), toplam, biten, len(liste), ad))
        tasinan = 0
        for o in grup:
            gecici = os.path.join(yarim, posixpath.basename(o["uzak"]))
            hedef = os.path.join(hedef_kok, *o["goreli"].split("/"))
            try:
                # Boyut listelemeden sonra değişmiş olabilir (sürmekte olan kayıt): adb hatasız bittiyse o da tam kopyadır
                if os.path.islink(gecici) or not (os.path.getsize(gecici) == o["boyut"] or kod == 0):
                    raise OSError
                gizli_dizin(os.path.dirname(hedef), dizin)
                os.replace(gecici, hedef)
                kayit[o["goreli"]] = [o["boyut"], o["zaman"]]
                tasinan += 1
            except OSError:
                pass
        shutil.rmtree(yarim, ignore_errors=True)
        biten, bayt = biten + tasinan, bayt + gb
        if kod is None:
            durum = "iptal"
            break
        hatali += len(grup) - tasinan
        json_yaz(kayit_yolu, kayit)
        if tasinan < len(grup) and not bagli_mi(seri):
            durum, ileti = "hata", KOPTU
            break
    json_yaz(kayit_yolu, kayit)
    ilerleme(bayt, toplam, biten, len(liste), "")
    return {"biten": biten, "hatali": hatali, "durum": durum, "ileti": ileti}


def kayit_oku(dizin):
    try:
        with open(os.path.join(dizin, "kayit.json"), encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


# ── Android: uygulamalar ─────────────────────────────────────────
PAKET = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$")


def uygulamalar_coz(cikti):
    """`pm list packages -3 --show-versioncode` → [{paket, surum}]"""
    l = [{"paket": m[0], "surum": m[1] or "0"} for m in re.findall(r"^package:(\S+?)(?: versionCode:(\d+))?\r?$", cikti, re.M)
         if PAKET.match(m[0])]
    return sorted(l, key=lambda u: u["paket"].lower())


def uygulamalari_oku(seri):
    return uygulamalar_coz(kos(adb(seri, "shell", "pm list packages -3 --show-versioncode"), 30)[1])


def apk_yollari(cikti):
    """`pm path <paket>` → base.apk + bölünmüş parçalar"""
    return [y for y in re.findall(r"^package:(/\S+\.apk)\r?$", cikti, re.M) if ".." not in y.split("/")]


def apk_kopyala(seri, liste, dizin, ilerleme, iptal, bos=bos_yer):
    """Uygulamalar/<paket>/<sürüm>/*.apk; aynı sürüm zaten varsa atlanır. Uygulamanın verisi (oturum, sohbet) alınamaz."""
    kok, yarim = os.path.join(dizin, "Uygulamalar"), os.path.join(dizin, ".yarim")
    biten = atlanan = hatali = 0
    durum, ileti = "tamam", ""
    for i, u in enumerate(liste):
        if iptal.is_set():
            durum = "iptal"
            break
        ilerleme(i, len(liste), u["paket"])
        hedef = os.path.join(kok, u["paket"], u["surum"])
        if os.path.isdir(hedef):
            atlanan += 1
            continue
        if bos(dizin) < DUR_BOS + GB:
            durum, ileti = "hata", YER_BITTI
            break
        yollar = apk_yollari(kos(adb(seri, "shell", "pm path " + u["paket"]), 20)[1]) if PAKET.match(u["paket"]) else []
        shutil.rmtree(yarim, ignore_errors=True)
        gizli_dizin(yarim)
        kod = _bekle(adb(seri, "pull", *yollar, yarim), iptal) if yollar else 1
        if kod is None:
            durum = "iptal"
            break
        if kod == 0 and len(os.listdir(yarim)) == len(yollar):
            gizli_dizin(os.path.dirname(hedef), dizin)
            os.replace(yarim, hedef)
            biten += 1
        else:
            hatali += 1
            if not bagli_mi(seri):
                durum, ileti = "hata", KOPTU
                break
    shutil.rmtree(yarim, ignore_errors=True)
    return {"biten": biten, "atlanan": atlanan, "hatali": hatali, "durum": durum, "ileti": ileti}


def android_kaydet(dizin, bilgi, seri, uygulamalar, tam):
    """bilgi.json (yedek listesi için) ve okunur uygulama listesi."""
    with open(os.open(os.path.join(dizin, "Uygulama listesi.txt"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w",
              encoding="utf-8") as f:
        f.write("Telefona sonradan yüklenen uygulamalar (paket adı, sürüm)\n\n")
        f.writelines(f"{u['paket']}  {u['surum']}\n" for u in uygulamalar)
    json_yaz(os.path.join(dizin, "bilgi.json"),
             {"ad": bilgi.get("ad") or "Android telefon", "surum": bilgi.get("surum", ""), "zaman": time.time(), "tam": tam,
              "ozet": seri_ozeti(seri), "dosya": len(kayit_oku(dizin)), "uygulama": len(uygulamalar)})
