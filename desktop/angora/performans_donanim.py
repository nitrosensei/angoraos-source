"""Performans uygulamasının donanım katmanı (Qt'siz, saf Python): uygulama (performans_arka.py), kök yardımcısı
(bin/angora-performans) ve kabuk (servis.py: performans tuşu) aynı kuralları buradan okur.

Hepsi /sys ve /proc'tan okunur; okunamayan değer yok sayılır (arayüz o parçayı göstermez). Her işlev isteğe bağlı
`kok` alır: sınamada sahte bir /sys ağacı (ör. /tmp/sahte) verilebilir.
- Oyun bilgisayarı: DMI adları (Nitro, ROG, Legion, Omen, Katana…) ya da ayrı (harici) NVIDIA/AMD/Intel Arc ekran kartı
- Güç modları: platform_profile seçenekleri (çekirdek) → Sessiz / Dengeli / Performans / Turbo kartları;
  platform_profile yoksa power-profiles-daemon'un modları
- Fanlar: hwmon fanN_input; fan denetimi yalnız üretici sürücülerinin yazılabilir pwmN_enable dosyalarında
  (hwmon ABI: 0 = tam hız, 2 = otomatik)
- Pil şarj sınırı: power_supply/BAT*/charge_control_end_threshold
- Oyun hızlandırıcı: sched_ext (/sys/kernel/sched_ext) + /usr/bin/scx_* zamanlayıcıları
- Performans tuşu: üreticinin boş "uygulama tuşu" (NitroSense, Armoury Crate, Omen…) hangi tuş koduyla geliyor"""
import glob
import json
import os
import re

DURUM_YOLU = "/var/lib/angora/performans.json"      # kök yardımcısı yazar, herkes okur
SCX_AYAR = "/etc/default/angora-scx"
VARSAYILAN_DURUM = {"profil": "otomatik", "hizlandirici": "otomatik", "fan": "otomatik", "sarj": None}
KARTLAR = ("sessiz", "dengeli", "performans", "turbo")
HIZLANDIRICILAR = ("lavd", "bpfland")                 # arayüzün tanıdığı zamanlayıcılar (öncelik sırası)
PPD = {"sessiz": "power-saver", "dengeli": "balanced", "performans": "performance", "turbo": "performance"}
# Fan denetimi açılan üretici sürücüleri (hwmon adı). Anakart denetleyicilerinde (nct6775, it87…) pwm_enable'ın
# 2'den büyük değerleri başka anlamlar taşıdığı için onlara dokunulmaz.
FAN_SURUCULERI = {"acer", "asus", "hp", "thinkpad", "dell_smm"}
FAN_ELLE = {"acer", "thinkpad", "dell_smm"}           # pwmN'e yazılan değeri sabit hız sayan sürücüler
FAN_ELLE_EN_AZ = 30                                    # yüzde: elle ayarda fanlar bunun altına inemez (ısınma)


def oku(yol, varsayilan=""):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return varsayilan


def sayi(yol, varsayilan=None):
    try:
        return int(oku(yol, "x"))
    except ValueError:
        return varsayilan


# ── Kimlik (DMI) ve oyun bilgisayarı tanıma ─────────────────────
def dmi(kok=""):
    d = {}
    for alan in ("sys_vendor", "product_name", "product_family", "product_version", "board_name", "board_vendor"):
        v = oku(f"{kok}/sys/class/dmi/id/{alan}")
        if v.lower() in ("to be filled by o.e.m.", "default string", "system product name", "not applicable", "none"):
            v = ""
        d[alan] = v
    return d


def marka(d):
    s = (d.get("sys_vendor") or d.get("board_vendor") or "").lower()
    for anahtar, ad in (("acer", "acer"), ("asus", "asus"), ("lenovo", "lenovo"), ("hewlett", "hp"), ("hp", "hp"),
                        ("micro-star", "msi"), ("msi", "msi"), ("alienware", "alienware"), ("dell", "dell"),
                        ("gigabyte", "gigabyte"), ("razer", "razer"), ("casper", "casper"), ("monster", "monster"),
                        ("medion", "medion"), ("tuxedo", "tuxedo"), ("schenker", "xmg"), ("valve", "valve")):
        if anahtar in s:
            return ad
    return ""


# Ürün adında oyun serisi: üreticiden bağımsız olanlar herkese, kısa/çok anlamlı adlar yalnız kendi üreticisinde aranır
_OYUN_GENEL = re.compile(r"\b(nitro|predator|helios|triton|rog|tuf|strix|zephyrus|legion|loq|omen|victus|alienware|"
                         r"aorus|excalibur|abra|tulpar|semruk|xmg|stellaris|erazer|machenike|thunderobot)\b", re.I)
_OYUN_MARKA = {
    "msi": re.compile(r"\b(katana|raider|stealth|titan|cyborg|sword|vector|crosshair|pulse|bravo|alpha|delta|"
                      r"leopard|dominator)\b|\bg[feplstv]\d{2}", re.I),
    "dell": re.compile(r"\bg1[5-7]\b", re.I),               # Dell G15 / G16
    "gigabyte": re.compile(r"\bg[5-7]\b", re.I),            # Gigabyte G5 / G6
    "razer": re.compile(r"\bblade\b", re.I),
    "valve": re.compile(r"\b(jupiter|galileo)\b", re.I),    # Steam Deck
}


def oyun_dmi(d):
    """Ürün adı bir oyun serisine aitse o serinin adı, değilse ""."""
    m = marka(d)
    if m == "alienware":
        return "Alienware"
    metin = " ".join(d.get(a, "") for a in ("product_name", "product_family", "product_version", "board_name"))
    k = _OYUN_GENEL.search(metin)
    if k:
        return k.group(1)
    r = _OYUN_MARKA.get(m)
    k = r.search(metin) if r else None
    return k.group(0) if k else ""


def ekran_kartlari(kok=""):
    """PCI ekran denetleyicileri: [{pci, satici, ayri, uyku, surucu}] (ayrı = harici kart)."""
    sonuc = []
    for yol in sorted(glob.glob(f"{kok}/sys/bus/pci/devices/*")):
        sinif = oku(yol + "/class")
        if not sinif.startswith(("0x0300", "0x0302", "0x0380")):
            continue
        satici, aygit = oku(yol + "/vendor").lower(), oku(yol + "/device").lower()
        surucu = os.path.basename(os.path.realpath(yol + "/driver")) if os.path.exists(yol + "/driver") else ""
        ayri = False
        if satici == "0x10de":
            ayri = True                                     # NVIDIA: her zaman ayrı kart
        elif satici == "0x1002":
            # AMD: işlemcinin içindeki (APU) kartın ayrılmış belleği küçüktür; ayrı kartlarda en az 3 GB
            vram = sayi(yol + "/mem_info_vram_total", 0) or 0
            ayri = vram >= 3 * 1024 ** 3
        elif satici == "0x8086":
            ayri = bool(re.match(r"0x(56|e2)", aygit))      # Intel Arc (Alchemist 56xx, Battlemage E2xx)
        sonuc.append({"pci": os.path.basename(yol), "satici": {"0x10de": "NVIDIA", "0x1002": "AMD", "0x8086": "Intel"}.get(satici, ""),
                      "ayri": ayri, "uyku": oku(yol + "/power/runtime_status") == "suspended", "surucu": surucu})
    return sonuc


def oyun_bilgisayari(kok=""):
    """{"oyun": bool, "neden": "dmi"|"ekran-karti"|"", "seri": str, "marka", "model"}"""
    d = dmi(kok)
    m = marka(d)
    model = d.get("product_version") if m == "lenovo" and d.get("product_version") else d.get("product_name") or d.get("board_name")
    seri = oyun_dmi(d)
    if seri:
        return {"oyun": True, "neden": "dmi", "seri": seri, "marka": m, "model": model or ""}
    ayri = [k for k in ekran_kartlari(kok) if k["ayri"]]
    if ayri:
        return {"oyun": True, "neden": "ekran-karti", "seri": ayri[0]["satici"], "marka": m, "model": model or ""}
    return {"oyun": False, "neden": "", "seri": "", "marka": m, "model": model or ""}


# ── Güç modları ────────────────────────────────────────────────
def profil_secenekleri(kok=""):
    """Çekirdeğin platform profilleri (birden çok sürücü varsa ortak olanlar)."""
    eski = oku(f"{kok}/sys/firmware/acpi/platform_profile_choices")
    if eski:
        return eski.split()
    ortak = None
    for yol in sorted(glob.glob(f"{kok}/sys/class/platform-profile/*/choices")):
        s = oku(yol).split()
        ortak = s if ortak is None else [x for x in ortak if x in s]
    return ortak or []


def profil_simdi(kok=""):
    v = oku(f"{kok}/sys/firmware/acpi/platform_profile")
    if v:
        return v
    degerler = {oku(y) for y in glob.glob(f"{kok}/sys/class/platform-profile/*/profile")} - {""}
    return degerler.pop() if len(degerler) == 1 else ("custom" if degerler else "")


def profil_yollari(kok=""):
    """Yazılacak profil dosyaları: eski tek dosya varsa o (çekirdek tüm sürücülere dağıtır), yoksa her sürücü."""
    eski = f"{kok}/sys/firmware/acpi/platform_profile"
    if os.path.exists(eski):
        return [eski]
    return sorted(glob.glob(f"{kok}/sys/class/platform-profile/*/profile"))


def kartlar(secenekler, ppd_modlari=()):
    """Var olan güç seçeneklerinden mod kartları: [{"k": "sessiz", "profil": "quiet", "ppd": "power-saver"}, …].
    Platform profili yoksa power-profiles-daemon modları kullanılır (yalnız işlemcinin tercihini değiştirir).
    Turbo yalnız "Performans"ın da üstünde bir profil varsa (Acer: performance > balanced-performance; Lenovo: max-power)."""
    s = list(secenekler)
    sonuc = []
    if s:
        sessiz = next((x for x in ("quiet", "low-power", "cool") if x in s), "")
        ust = "max-power" if "max-power" in s else ("performance" if "balanced-performance" in s and "performance" in s else "")
        perf = ("performance" if ust == "max-power" and "performance" in s else
                "balanced-performance" if "balanced-performance" in s else "performance" if "performance" in s else "")
        for k, p in (("sessiz", sessiz), ("dengeli", "balanced" if "balanced" in s else ""), ("performans", perf), ("turbo", ust)):
            if p:
                sonuc.append({"k": k, "profil": p, "ppd": PPD[k] if PPD[k] in ppd_modlari else ""})
        return sonuc
    for k in ("sessiz", "dengeli", "performans"):
        if PPD[k] in ppd_modlari:
            sonuc.append({"k": k, "profil": "", "ppd": PPD[k]})
    return sonuc


def etkin_kart(kart_listesi, profil, ppd=""):
    """Şu anki profile karşılık gelen kart ("" = hiçbiri, ör. kullanıcı başka bir araçla "low-power" seçti)."""
    for k in kart_listesi:
        if k["profil"] and k["profil"] == profil:
            return k["k"]
    if not any(k["profil"] for k in kart_listesi):
        for k in kart_listesi:
            if k["ppd"] and k["ppd"] == ppd:
                return k["k"]
    # Sessiz kartı "quiet" ise ama sistem "low-power"daysa (ör. pil tasarrufu) yine Sessiz sayılır
    if profil in ("low-power", "quiet", "cool"):
        return next((k["k"] for k in kart_listesi if k["k"] == "sessiz"), "")
    return ""


# ── Sıcaklık, fan ──────────────────────────────────────────────
def _hwmonlar(kok=""):
    for yol in sorted(glob.glob(f"{kok}/sys/class/hwmon/hwmon*")):
        yield yol, oku(yol + "/name")


def islemci_sicakligi(kok=""):
    """(°C, kaynak) — kaynak: "islemci" (paket/Tctl) ya da "sistem" (ACPI ısı bölgesi; işlemciye yakın ama tam o değil)."""
    adaylar = {}
    for yol, ad in _hwmonlar(kok):
        if ad in ("coretemp", "k10temp", "zenpower", "cpu_thermal", "acer", "thinkpad", "acpitz"):
            girdiler = sorted(glob.glob(yol + "/temp*_input"))
            secilen = None
            for g in girdiler:
                etiket = oku(g.replace("_input", "_label")).lower()
                if ad == "coretemp" and etiket.startswith("package"):
                    secilen = g
                    break
                if ad in ("k10temp", "zenpower") and etiket in ("tdie", "tctl"):
                    if secilen is None or etiket == "tdie":
                        secilen = g
            if secilen is None and girdiler and ad in ("acer", "thinkpad", "cpu_thermal", "acpitz", "k10temp", "zenpower"):
                secilen = yol + "/temp1_input" if os.path.exists(yol + "/temp1_input") else None
            if secilen is None and ad == "coretemp" and girdiler:
                degerler = [sayi(g) for g in girdiler]
                degerler = [v for v in degerler if v is not None]
                if degerler:
                    adaylar.setdefault(ad, max(degerler) / 1000)
                continue
            v = sayi(secilen) if secilen else None
            if v is not None and -40000 < v < 150000:
                adaylar.setdefault(ad, v / 1000)
    for ad in ("coretemp", "k10temp", "zenpower", "cpu_thermal", "acer", "thinkpad"):
        if ad in adaylar:
            return round(adaylar[ad], 1), "islemci"
    if "acpitz" in adaylar:
        return round(adaylar["acpitz"], 1), "sistem"
    return None, ""


def uretici_gpu_sicakligi(kok=""):
    """Üretici sürücüsünün bildirdiği ekran kartı sıcaklığı (Acer oyun WMI: temp2). Yoksa None."""
    for yol, ad in _hwmonlar(kok):
        if ad == "acer":
            v = sayi(yol + "/temp2_input")
            if v is not None and 0 < v < 150000:
                return round(v / 1000, 1)
    return None


def _fan_adi(surucu, no, etiket):
    e = etiket.lower()
    if "cpu" in e or "processor" in e or "işlemci" in e:
        return "İşlemci fanı"
    if "gpu" in e or "video" in e or "graphics" in e:
        return "Ekran kartı fanı"
    if "mid" in e:
        return "Orta fan"
    if surucu in ("acer", "hp") and no in (1, 2) and not e:
        return "İşlemci fanı" if no == 1 else "Ekran kartı fanı"
    return f"Fan {no}"


def fanlar(kok=""):
    """[{ad, rpm, anahtar, uretici}] — rpm 0: fan duruyor (gerçek değer)."""
    sonuc = []
    for yol, ad in _hwmonlar(kok):
        for g in sorted(glob.glob(yol + "/fan*_input"), key=lambda y: int(re.sub(r"\D", "", os.path.basename(y)) or 0)):
            rpm = sayi(g)
            if rpm is None or rpm < 0 or rpm > 30000:
                continue
            no = int(re.sub(r"\D", "", os.path.basename(g)) or 0)
            sonuc.append({"ad": _fan_adi(ad, no, oku(g.replace("_input", "_label"))), "rpm": rpm,
                          "anahtar": f"{ad}:{os.path.basename(yol)}:{no}", "uretici": ad in FAN_SURUCULERI})
    # Aynı adlı iki fan (ör. iki "Fan 1"): numarayla ayrılır
    sayac = {}
    for f in sonuc:
        sayac[f["ad"]] = sayac.get(f["ad"], 0) + 1
    for f in sonuc:
        if sayac[f["ad"]] > 1 and not f["ad"].startswith("Fan "):
            f["ad"] += " " + f["anahtar"].rsplit(":", 1)[1]
    return sonuc


def fan_denetim_yollari(kok=""):
    """Üretici sürücülerinin yazılabilir pwmN_enable dosyaları."""
    sonuc = []
    for yol, ad in _hwmonlar(kok):
        if ad not in FAN_SURUCULERI:
            continue
        for p in sorted(glob.glob(yol + "/pwm[0-9]_enable")):
            try:
                if os.stat(p).st_mode & 0o200:
                    sonuc.append(p)
            except OSError:
                pass
    return sonuc


def fan_kipi(kok=""):
    """"otomatik" | "maks" | "elle" (sabit hız) | "ozel" (karışık) | "" (denetim yok)."""
    yollar = fan_denetim_yollari(kok)
    if not yollar:
        return ""
    d = {sayi(p) for p in yollar}
    if d == {0}:
        return "maks"
    if d and all(v is not None and v >= 2 for v in d):
        return "otomatik"
    if d == {1} and fan_hiz_yollari(kok):
        return "elle"
    return "ozel"


def fan_hiz_yollari(kok=""):
    """Elle hız verilebilen fanların pwmN dosyaları (0-255). Denetlenen her fanın dosyası yazılabilir değilse boş."""
    sonuc = []
    for p in fan_denetim_yollari(kok):
        surucu = oku(os.path.join(os.path.dirname(p), "name"))
        hiz = p[:-len("_enable")]
        try:
            uygun = surucu in FAN_ELLE and os.stat(hiz).st_mode & 0o200
        except OSError:
            uygun = False
        if not uygun:
            return []
        sonuc.append(hiz)
    return sonuc


def fan_yuzdesi(kok=""):
    """Fanların şu anki hız yüzdesi (en yükseği); okunamazsa -1."""
    d = [v for v in (sayi(y) for y in fan_hiz_yollari(kok)) if v is not None]
    return round(max(d) * 100 / 255) if d else -1


# ── Pil ve güç kaynağı ─────────────────────────────────────────
def piller(kok=""):
    return [y for y in sorted(glob.glob(f"{kok}/sys/class/power_supply/*"))
            if oku(y + "/type") == "Battery" and oku(y + "/scope") != "Device"]


def prizde(kok=""):
    """Adaptör takılı mı? Pili olmayan bilgisayar her zaman prizde sayılır."""
    kaynaklar = [y for y in glob.glob(f"{kok}/sys/class/power_supply/*")
                 if oku(y + "/type") in ("Mains", "USB") and oku(y + "/scope") != "Device"]
    if any(oku(y + "/online") == "1" for y in kaynaklar):
        return True
    pil = piller(kok)
    if not pil:
        return True
    # Adaptör bilgisi yoksa pilin durumundan: şarj oluyor/dolu → prizde
    return all(oku(y + "/status") in ("Charging", "Full", "Not charging") for y in pil) and not kaynaklar


def sarj_siniri_yollari(kok=""):
    return [y + "/charge_control_end_threshold" for y in piller(kok) if os.path.exists(y + "/charge_control_end_threshold")]


def sarj_siniri(kok=""):
    y = sarj_siniri_yollari(kok)
    return sayi(y[0]) if y else None


# ── Oyun hızlandırıcı (sched_ext) ──────────────────────────────
def scx_zamanlayicilari(kok=""):
    return [z for z in HIZLANDIRICILAR if os.access(f"{kok}/usr/bin/scx_{z}", os.X_OK)]


def scx_durumu(kok=""):
    """{"destek": çekirdek + en az bir zamanlayıcı, "zamanlayicilar", "durum": enabled/disabled/…, "calisan": "lavd"|…}"""
    cekirdek = os.path.isdir(f"{kok}/sys/kernel/sched_ext")
    z = scx_zamanlayicilari(kok)
    durum = oku(f"{kok}/sys/kernel/sched_ext/state") if cekirdek else ""
    ops = oku(f"{kok}/sys/kernel/sched_ext/root/ops") if cekirdek else ""
    calisan = ""
    if durum == "enabled" and ops:
        calisan = next((x for x in HIZLANDIRICILAR if ops.startswith(x)), ops.split("_")[0])
    return {"destek": cekirdek and bool(z), "zamanlayicilar": z, "durum": durum, "calisan": calisan}


# ── Kayıtlı seçimler ve otomatik kural ─────────────────────────
def durum_oku(yol=DURUM_YOLU):
    d = dict(VARSAYILAN_DURUM)
    try:
        with open(yol, encoding="utf-8") as f:
            v = json.load(f)
        if isinstance(v, dict):
            d.update({k: v[k] for k in VARSAYILAN_DURUM if k in v})
    except (OSError, ValueError):
        pass
    return d


def politika(oyun, prizde_mi, durum, kart_listesi, zamanlayicilar):
    """Uygulanacak hedef: {"kart": kart ya da None (dokunma), "hizlandirici": "kapali"|"lavd"|…|None}.
    Elle seçim otomatik kuralın önündedir; "otomatik" seçilene dek değişmez."""
    var = [k["k"] for k in kart_listesi]
    p = durum.get("profil", "otomatik")
    if p in var:
        kart = p
    elif p == "otomatik" and oyun and var:
        istek = ("performans", "dengeli") if prizde_mi else ("dengeli", "sessiz")
        kart = next((k for k in istek if k in var), None)
    else:
        kart = None                  # oyun bilgisayarı değil: sistemin kendi ayarına dokunulmaz
    h = durum.get("hizlandirici", "otomatik")
    if h == "kapali" or not zamanlayicilar:
        hiz = "kapali" if zamanlayicilar else None
    elif h in zamanlayicilar:
        hiz = h
    elif h == "otomatik":
        hiz = zamanlayicilar[0] if (oyun and prizde_mi) else "kapali"
    else:
        hiz = "kapali"               # seçilen zamanlayıcı artık kurulu değil
    return {"kart": kart, "hizlandirici": hiz}


# ── Performans tuşu ────────────────────────────────────────────
# KWin kısayolları (servis.py) tuşu çekirdeğin koduyla bildirir: prog1..prog4 (KEY_PROG1..4 → XF86Launch1..4 →
# "Launch (1..4)"), config (KEY_CONFIG → XF86Tools → "Tools"). Aynı kod üreticiye göre başka tuş olabildiği için
# (ör. Lenovo'da prog1 karanlık mod tuşu) yalnız o üreticinin uygulama/performans tuşu kabul edilir. Kaynak:
#   Acer   prog3  acer-wmi.c "P_Key" (0x23, 0x29);  prog1  60-keyboard.hwdb NitroSense/PredatorSense düğmesi (atkbd f5)
#   ASUS   prog3  asus-nb-wmi.c "Armoury Crate" (0x38, ASUS_WMI_KEY_ARMOURY); prog1 hid-asus.c "ROG key" (0x38) ve
#          asus-nb-wmi.c "MyASUS Key" (0x86). ROG USB klavyesinde (hid-asus) prog3 Aura ışık tuşudur: o zaman yalnız prog1.
#   HP     prog2  hp-wmi.c "HP Omen Key" (0x21a5) — Omen/Victus
#   Lenovo prog4  ideapad-laptop.c "Performance toggle" (WMI 0x3d; çekirdek profili kendisi değiştirmediğinde)
#   MSI    config 60-keyboard.hwdb "MSIControl Center" (atkbd 91)
#   Alienware prog3  Fn+F1 performans tuşu (atkbd 68), AngoraOS hwdb'si (70-angora-performans.hwdb) eşler
def _rog_usb_klavye(kok=""):
    return bool(glob.glob(f"{kok}/sys/bus/hid/drivers/asus/0003:0B05:*"))


def tus_bizim_mi(tus, kok=""):
    d = dmi(kok)
    m = marka(d)
    if m == "acer":
        return tus in ("prog1", "prog3")
    if m == "asus":
        return tus == "prog1" or (tus == "prog3" and not _rog_usb_klavye(kok))
    if m == "hp":
        return tus == "prog2" and bool(oyun_dmi(d))
    if m == "lenovo":
        return tus == "prog4"
    if m == "msi":
        return tus == "config"
    if m == "alienware":
        return tus == "prog3"
    return False


def tus_var(kok=""):
    """Bu bilgisayarda performans tuşu tanınıyor mu (oyun serisi + tuşu bilinen üretici): ipucu yazısı için."""
    d = dmi(kok)
    return marka(d) in ("acer", "asus", "hp", "lenovo", "msi", "alienware") and bool(oyun_dmi(d))
