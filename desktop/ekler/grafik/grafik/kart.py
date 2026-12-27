"""Ekran kartını tanır, ölçer ve ayarlar. Yalnız standart kütüphane: yetkili yardımcı da bunu kullanır.

AMD: amdgpu sysfs (hwmon, pp_power_profile_mode, pp_od_clk_voltage, gpu_od/fan_ctrl). NVIDIA: NVML (libnvidia-ml.so.1).
Ayar alanları ve sınırları ayar.py'de; buradaki yaz() yalnız ayar.duzelt'ten geçmiş değer alır."""
import ctypes
import glob
import os
import re

KOK = "/sys"
KIMLIKLER = "/usr/share/libdrm/amdgpu.ids"
OD_BIT = 0x4000                                          # amdgpu.ppfeaturemask: PP_OVERDRIVE_MASK


OD_DOSYA = "/etc/modprobe.d/angora-grafik.conf"          # paket/grafik-hizasirtma yazar


def od_durumu(kapali, dosya, kapatildi=False):
    """AMD hız/voltaj özelliği: "kapali", "acilacak", "acik", "kapanacak" (…acak: yeniden başlatınca) ya da "".
    Özellik açık ama dosya yoksa ayar uygulamanın değildir (ör. çekirdek satırı): düğme gösterilmez."""
    if kapali:
        return "acilacak" if dosya else "kapali"
    return "acik" if dosya else "kapanacak" if kapatildi else ""


class Hata(Exception):
    """Kullanıcıya gösterilecek hata."""


def oku(yol, v=""):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return v


def sayi(yol, v=None):
    try:
        return int(oku(yol), 0)
    except ValueError:
        return v


def yaz_dosya(yol, metin):
    try:
        with open(yol, "w", encoding="ascii") as f:
            f.write(str(metin))
    except OSError as e:
        raise Hata("Sürücü ayarı kabul etmedi (%s: %s)." % (os.path.basename(yol), e.strerror)) from e


# ── AMD ───────────────────────────────────────────────────────────
def amd_adi(aygit, rev):
    for s in oku(KIMLIKLER).splitlines():
        p = [x.strip() for x in s.split(",", 2)]
        if len(p) == 3 and p[0].upper() == "%04X" % aygit and p[1].upper() == "%02X" % rev:
            return p[2]
    return "AMD Radeon"


def od_coz(metin):
    """pp_od_clk_voltage → {"saat": (min, max, şimdi), "bellek": …, "volt": şimdi}; olmayan alan yoktur."""
    bolum, d = "", {}
    for s in metin.splitlines():
        s = s.strip()
        if re.fullmatch(r"OD_\w+:", s):
            bolum = s[:-1]
            continue
        m = re.match(r"(\d+):\s*(\d+)\s*mhz", s, re.I)
        if m and bolum in ("OD_SCLK", "OD_MCLK"):
            d.setdefault(bolum, []).append(int(m[2]))
        m = re.match(r"(-?\d+)\s*mv", s, re.I)
        if m and bolum == "OD_VDDGFX_OFFSET":
            d["volt"] = int(m[1])
        m = re.match(r"(SCLK|MCLK):\s*(\d+)\s*mhz\s+(\d+)\s*mhz", s, re.I)
        if m and bolum == "OD_RANGE":
            d["R" + m[1].upper()] = (int(m[2]), int(m[3]))
    s = {}
    for ad, a, r in (("saat", "OD_SCLK", "RSCLK"), ("bellek", "OD_MCLK", "RMCLK")):
        if d.get(a) and r in d:
            s[ad] = (*d[r], d[a][-1])
    if "volt" in d:
        s["volt"] = d["volt"]
    return s


def profil_coz(metin):
    """pp_power_profile_mode → {"3D_FULL_SCREEN": 1, …}"""
    return {m[2]: int(m[1]) for m in re.finditer(r"^\s*(\d+)\s+([A-Z0-9_]*[A-Z][A-Z0-9_]+)\s*\*?\s*:?", metin, re.M)}


class Amd:
    marka = "amd"

    def __init__(self, yol):
        self.d = os.path.realpath(yol)
        self.kimlik = os.path.basename(self.d)
        self.ad = amd_adi(sayi(self.d + "/device", 0), sayi(self.d + "/revision", 0))
        h = sorted(glob.glob(self.d + "/hwmon/hwmon*"))
        self.h = h[0] if h else self.d + "/yok"
        self.nesil = sayi(self.d + "/ip_discovery/die/0/GC/0/major", 0)

    def uykuda(self):
        return oku(self.d + "/power/runtime_status") == "suspended"

    def yetenek(self):
        y = {"profil": bool(oku(self.d + "/pp_power_profile_mode")), "fan": "", "guc": None, "saat": None, "bellek": None,
             "volt": None, "ofset": None, "bellekOfset": None}
        en = sayi(self.h + "/power1_cap_max")
        if en:
            y["guc"] = [(sayi(self.h + "/power1_cap_min") or 0) // 10**6, en // 10**6, (sayi(self.h + "/power1_cap_default") or en) // 10**6]
        od = od_coz(oku(self.d + "/pp_od_clk_voltage"))
        y["saat"] = list(od["saat"]) if "saat" in od else None
        y["bellek"] = list(od["bellek"]) if "bellek" in od else None
        y["volt"] = [-150, 0, 0] if "volt" in od else None
        if os.path.exists(self.d + "/gpu_od/fan_ctrl/fan_curve"):
            y["fan"] = "surucu"
        elif os.path.exists(self.h + "/pwm1") and self.nesil < 11:   # RDNA 3 ve sonrası pwm1'e yazmayı reddeder
            y["fan"] = "dongu"
        maske = sayi(KOK + "/module/amdgpu/parameters/ppfeaturemask")
        y["odKapali"] = maske is not None and not maske & OD_BIT
        return y

    def olc(self):
        h = lambda ad, b: (lambda v: -1 if v is None else round(v / b, 1))(sayi(self.h + "/" + ad))  # noqa: E731
        g = h("power1_average", 1e6)
        p, en = sayi(self.h + "/pwm1"), sayi(self.h + "/pwm1_max", 255) or 255
        return {"kullanim": sayi(self.d + "/gpu_busy_percent", -1), "sicaklik": h("temp1_input", 1000), "sicakNokta": h("temp2_input", 1000),
                "bellekSicaklik": h("temp3_input", 1000), "saat": int(h("freq1_input", 1e6)), "bellekSaat": int(h("freq2_input", 1e6)),
                "guc": g if g >= 0 else h("power1_input", 1e6), "fanDevir": sayi(self.h + "/fan1_input", -1),
                "fan": -1 if p is None else round(p * 100 / en), "volt": sayi(self.h + "/in0_input", -1),
                "vram": sayi(self.d + "/mem_info_vram_used", 0), "vramToplam": sayi(self.d + "/mem_info_vram_total", 0)}

    def fan_sicakligi(self):
        v = sayi(self.h + "/temp2_input") or sayi(self.h + "/temp1_input")
        return None if v is None else v / 1000

    def fan_ver(self, yuzde):
        if sayi(self.h + "/pwm1_enable") != 1:
            yaz_dosya(self.h + "/pwm1_enable", 1)
        yaz_dosya(self.h + "/pwm1", round(yuzde * (sayi(self.h + "/pwm1_max", 255) or 255) / 100))

    def fan_oto(self):
        fc = self.d + "/gpu_od/fan_ctrl/fan_curve"
        if os.path.exists(fc):
            yaz_dosya(fc, "r")
        elif os.path.exists(self.h + "/pwm1_enable") and sayi(self.h + "/pwm1_enable") != 2:
            yaz_dosya(self.h + "/pwm1_enable", 2)

    def yaz(self, a):
        """Uygular; hız tablosunun fabrika değerlerini döndürür (ayarlıyken okunamaz)."""
        y, fabrika = self.yetenek(), {}
        if y["profil"]:
            no = profil_coz(oku(self.d + "/pp_power_profile_mode"))
            yaz_dosya(self.d + "/power_dpm_force_performance_level", "manual")
            yaz_dosya(self.d + "/pp_power_profile_mode", no.get(a["profil"], 0))
            if a["profil"] not in no or a["profil"] == "BOOTUP_DEFAULT":
                yaz_dosya(self.d + "/power_dpm_force_performance_level", "auto")
        if y["guc"]:
            yaz_dosya(self.h + "/power1_cap", (a["guc"] or y["guc"][2]) * 10**6)
        od = self.d + "/pp_od_clk_voltage"
        if y["saat"] or y["bellek"] or y["volt"]:
            yaz_dosya(od, "r")
            fabrika = {k: v[2] for k, v in od_coz(oku(od)).items() if k in ("saat", "bellek")}
            for alan, komut in (("saat", "s 1 %d"), ("bellek", "m 1 %d"), ("volt", "vo %d")):
                if y[alan] and a[alan]:
                    yaz_dosya(od, komut % a[alan])
            yaz_dosya(od, "c")
        if y["fan"] == "surucu":
            fc = self.d + "/gpu_od/fan_ctrl/fan_curve"
            yaz_dosya(fc, "r")
            if a["fan"] == "egri":
                for i, (t, f) in enumerate(a["egri"]):
                    yaz_dosya(fc, "%d %d %d" % (i, t, f))
                yaz_dosya(fc, "c")
        elif y["fan"] and a["fan"] != "egri":
            self.fan_oto()
        return fabrika


# ── NVIDIA (NVML) ─────────────────────────────────────────────────
class _Pci(ctypes.Structure):
    _fields_ = [("eski", ctypes.c_char * 16), ("alan", ctypes.c_uint), ("yol", ctypes.c_uint), ("aygit", ctypes.c_uint),
                ("kimlik", ctypes.c_uint), ("alt", ctypes.c_uint), ("adres", ctypes.c_char * 32)]


class _Kullanim(ctypes.Structure):
    _fields_ = [("gpu", ctypes.c_uint), ("bellek", ctypes.c_uint)]


class _Bellek(ctypes.Structure):
    _fields_ = [("toplam", ctypes.c_ulonglong), ("bos", ctypes.c_ulonglong), ("dolu", ctypes.c_ulonglong)]


class Nvml:
    """Sürücü sürümünde olmayan işlev None / Hata verir, çökmez."""

    def __init__(self, k=None):
        self.k = k or ctypes.CDLL("libnvidia-ml.so.1")
        if self.cagir("nvmlInit_v2"):
            raise Hata("NVIDIA sürücüsüne ulaşılamadı.")

    def cagir(self, ad, *a):
        try:
            return getattr(self.k, ad)(*a)
        except AttributeError:
            return 13                                    # NVML_ERROR_FUNCTION_NOT_FOUND

    def al(self, ad, *a, tur=ctypes.c_uint, adet=1):
        c = [tur() for _ in range(adet)]
        if self.cagir(ad, *a, *(ctypes.byref(x) for x in c)):
            return None
        c = [x.value if hasattr(x, "value") else x for x in c]
        return c[0] if adet == 1 else c

    def ver(self, ne, ad, *a):
        k = self.cagir(ad, *a)
        if k:
            raise Hata("%s ayarlanamadı: %s" % (ne, {3: "bu kart desteklemiyor", 4: "yetki yok", 13: "sürücü sürümü eski"}.get(k, "NVML hatası %d" % k)))


class Nvidia:
    marka = "nvidia"
    nesil = 0

    def __init__(self, n, tutamac, yol):
        self.n, self.t, self.d = n, tutamac, yol
        self.kimlik = os.path.basename(yol)
        ad = ctypes.create_string_buffer(96)
        self.ad = ad.value.decode("utf-8", "replace") if not n.cagir("nvmlDeviceGetName", tutamac, ad, 96) and ad.value else "NVIDIA GeForce"
        self.ad = self.ad if self.ad.startswith("NVIDIA") else "NVIDIA " + self.ad

    def uykuda(self):
        return oku(self.d + "/power/runtime_status") == "suspended"

    def _aralik(self, ad):
        v = self.n.al(ad, self.t, tur=ctypes.c_int, adet=2)
        return [v[0], v[1], 0] if v and v[1] > v[0] else None

    def yetenek(self):
        n, t = self.n, self.t
        g, gv = n.al("nvmlDeviceGetPowerManagementLimitConstraints", t, adet=2), n.al("nvmlDeviceGetPowerManagementDefaultLimit", t)
        s = n.al("nvmlDeviceGetMaxClockInfo", t, 0)
        fan = n.al("nvmlDeviceGetNumFans", t) and hasattr(n.k, "nvmlDeviceSetFanSpeed_v2")
        return {"profil": False, "fan": "dongu" if fan else "", "guc": [-(-g[0] // 1000), g[1] // 1000, gv // 1000] if g and gv and g[1] > g[0] else None,
                "saat": [300, s, s] if s else None, "bellek": None, "volt": None,
                "ofset": self._aralik("nvmlDeviceGetGpcClkMinMaxVfOffset"), "bellekOfset": self._aralik("nvmlDeviceGetMemClkMinMaxVfOffset"),
                "odKapali": False}

    def olc(self):
        n, t = self.n, self.t
        v = lambda x, b=1: -1 if x is None else round(x / b, 1)  # noqa: E731
        k, b = n.al("nvmlDeviceGetUtilizationRates", t, tur=_Kullanim), n.al("nvmlDeviceGetMemoryInfo", t, tur=_Bellek)
        return {"kullanim": k.gpu if k else -1, "sicaklik": v(n.al("nvmlDeviceGetTemperature", t, 0)), "sicakNokta": -1, "bellekSicaklik": -1,
                "saat": int(v(n.al("nvmlDeviceGetClockInfo", t, 0))), "bellekSaat": int(v(n.al("nvmlDeviceGetClockInfo", t, 2))),
                "guc": v(n.al("nvmlDeviceGetPowerUsage", t), 1000), "fanDevir": -1, "fan": int(v(n.al("nvmlDeviceGetFanSpeed", t))), "volt": -1,
                "vram": b.dolu if b else 0, "vramToplam": b.toplam if b else 0}

    def fan_sicakligi(self):
        return self.n.al("nvmlDeviceGetTemperature", self.t, 0)

    def _fanlar(self):
        return range(self.n.al("nvmlDeviceGetNumFans", self.t) or 0)

    def fan_ver(self, yuzde):
        s = self.n.al("nvmlDeviceGetMinMaxFanSpeed", self.t, adet=2) or [30, 100]
        for i in self._fanlar():
            self.n.ver("Fan", "nvmlDeviceSetFanSpeed_v2", self.t, i, max(s[0], min(s[1], round(yuzde))))

    def fan_oto(self):
        for i in self._fanlar():
            self.n.ver("Fan", "nvmlDeviceSetDefaultFanSpeed_v2", self.t, i)

    def yaz(self, a):
        y, n, t = self.yetenek(), self.n, self.t
        if y["guc"]:
            n.ver("Güç sınırı", "nvmlDeviceSetPowerManagementLimit", t, (a["guc"] or y["guc"][2]) * 1000)
        if y["saat"]:
            if a["saat"]:
                n.ver("En yüksek saat", "nvmlDeviceSetGpuLockedClocks", t, 0, a["saat"])
            else:
                n.cagir("nvmlDeviceResetGpuLockedClocks", t)     # desteklemeyen kartta zaten kilit yoktur
        if y["ofset"]:
            n.ver("Çekirdek hızı", "nvmlDeviceSetGpcClkVfOffset", t, a["ofset"])
        if y["bellekOfset"]:
            n.ver("Bellek hızı", "nvmlDeviceSetMemClkVfOffset", t, a["bellekOfset"])
        if y["fan"] and a["fan"] != "egri":
            self.fan_oto()
        return {}


def kartlar(nvml=Nvml):
    """Ayarlanabilen kartlar; ayrı (çok bellekli) kart önde."""
    s, n = [], None
    for yol in sorted(glob.glob(KOK + "/class/drm/card[0-9]*")):
        if not re.fullmatch(r"card\d+", os.path.basename(yol)):
            continue
        d = os.path.realpath(yol + "/device")
        satici, surucu = oku(d + "/vendor"), os.path.basename(os.path.realpath(d + "/driver"))
        if satici == "0x1002" and surucu == "amdgpu":
            s.append(Amd(d))
        elif satici == "0x10de" and surucu == "nvidia":
            try:
                n = n or nvml()
                t = n.al("nvmlDeviceGetHandleByPciBusId_v2", os.path.basename(d).encode(), tur=ctypes.c_void_p)
                if t:
                    s.append(Nvidia(n, ctypes.c_void_p(t), d))
            except (OSError, Hata):
                continue
    return sorted(s, key=lambda k: -(sayi(k.d + "/mem_info_vram_total", 0) if k.marka == "amd" else 1 << 40))
