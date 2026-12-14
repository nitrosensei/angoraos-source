"""Görev Yöneticisi için ekran kartı izleme.
- Kartlar: /sys/class/drm/cardN (ad lspci'den, bir kez okunup önbellekte tutulur)
- İşlem başına kullanım: DRM fdinfo (/proc/PID/fdinfo/N: drm-engine-*, drm-cycles-*, drm-memory-* …);
  i915, xe, amdgpu, nouveau, msm, panfrost, v3d. Aynı istemci (drm-client-id) birden çok fd'de görünse de bir kez sayılır.
- amdgpu: gpu_busy_percent, mem_info_vram_*/gtt_*, pp_dpm_sclk; Intel: gt_act/cur_freq_mhz, xe freq0; hwmon sıcaklık/güç
- NVIDIA sürücüsü: nvidia-smi (arka iş parçacığında, 2 sn'de bir)
Sanal kartlar (virtio, bochs, vmwgfx, qxl…) "sanal" olarak gösterilir; okunamayan her değer sessizce atlanır."""
import glob
import os
import re
import shlex
import shutil
import time

from .araclar import calistir

SATICILAR = {"0x1002": "AMD", "0x10de": "NVIDIA", "0x8086": "Intel", "0x1af4": "Red Hat", "0x1234": "QEMU",
             "0x15ad": "VMware", "0x80ee": "VirtualBox", "0x1b36": "Red Hat", "0x1414": "Microsoft"}
SANAL = {"virtio_gpu", "virtio-gpu", "bochs", "bochs-drm", "vmwgfx", "qxl", "cirrus", "cirrus-qemu", "vboxvideo",
         "hyperv_drm", "vkms", "simpledrm"}
MOTOR_SIRASI = ["3D", "Kopyalama", "Video kod çözme", "Video kodlama", "Video işleme", "Hesaplama"]
VARSAYILAN_MOTORLAR = {"amdgpu": MOTOR_SIRASI[:4], "i915": MOTOR_SIRASI[:4], "xe": MOTOR_SIRASI[:4],
                       "nvidia": ["3D", "Video kod çözme", "Video kodlama"]}
_KALIPLAR = [(re.compile(r"^(video-enhance|vecs|vpe)"), "Video işleme"),
             (re.compile(r"^(enc|vcn_enc|vce|nvenc)"), "Video kodlama"),
             (re.compile(r"^(dec|vcn|uvd|jpeg|vcs|video|bsd|nvdec)"), "Video kod çözme"),
             (re.compile(r"^(dma|sdma|copy|bcs|blit|ce$|tfu)"), "Kopyalama"),
             (re.compile(r"^(compute|ccs|csd|comp)"), "Hesaplama"),
             (re.compile(r"^(gfx|render|rcs|gr|3d|gpu|fragment|vertex|frag|vert|bin)"), "3D")]
_BIRIM = {"": 1, "B": 1, "KiB": 1024, "MiB": 1048576, "GiB": 1073741824, "kB": 1024}


def motor_adi(ham):
    h = ham.lower()
    for k, ad in _KALIPLAR:
        if k.match(h):
            return ad
    return ham


def _oku(yol):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def _sayi(yol, varsayilan=-1):
    m = _oku(yol) if yol else None
    try:
        return int(m.strip()) if m else varsayilan
    except ValueError:
        return varsayilan


def _boyut(v):
    p = v.split()
    try:
        return int(p[0]) * _BIRIM.get(p[1] if len(p) > 1 else "", 1)
    except (ValueError, IndexError):
        return 0


def fdinfo_coz(metin):
    """fdinfo metnini sözlüğe çevirir; DRM istemcisi değilse None."""
    if not metin or "drm-client-id" not in metin:
        return None
    d = {"surucu": "", "id": "", "pdev": "", "motor": {}, "kapasite": {}, "dongu": {}, "toplamDongu": {},
         "ayrilmis": 0, "paylasilan": 0}
    bolgeler = {}
    for s in metin.splitlines():
        k, _, v = s.partition(":")
        v = v.strip()
        try:
            if k == "drm-driver":
                d["surucu"] = v
            elif k == "drm-client-id":
                d["id"] = v
            elif k == "drm-pdev":
                d["pdev"] = v.lower()
            elif k.startswith("drm-engine-capacity-"):
                d["kapasite"][k[20:]] = max(1, int(v.split()[0]))
            elif k.startswith("drm-engine-"):
                d["motor"][k[11:]] = int(v.split()[0])
            elif k.startswith("drm-total-cycles-"):
                d["toplamDongu"][k[17:]] = int(v.split()[0])
            elif k.startswith("drm-cycles-"):
                d["dongu"][k[11:]] = int(v.split()[0])
            elif k.startswith(("drm-resident-", "drm-memory-", "drm-total-")):
                tur, bolge = k[4:].split("-", 1)
                # Öncelik: resident > memory (eski amdgpu) > total
                sira = {"resident": 0, "memory": 1, "total": 2}[tur]
                if bolge not in bolgeler or sira < bolgeler[bolge][0]:
                    bolgeler[bolge] = (sira, _boyut(v))
        except (ValueError, IndexError, KeyError):
            continue
    for bolge, (_, b) in bolgeler.items():
        if bolge.startswith(("vram", "local")):
            d["ayrilmis"] += b
        elif bolge.startswith(("gtt", "system", "stolen", "cpu", "memory")):
            d["paylasilan"] += b
    return d


def _pci_adresi(aygit):
    for yol in (aygit, os.path.dirname(aygit)):
        a = os.path.basename(yol)
        if re.match(r"^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-7]$", a):
            return a
    return ""


def _nv_bus(b):
    """nvidia-smi '00000000:01:00.0' → sysfs '0000:01:00.0'."""
    b = b.strip().lower()
    alan, _, geri = b.partition(":")
    try:
        return "%04x:%s" % (int(alan, 16), geri)
    except ValueError:
        return b


def _nv_sayi(x):
    try:
        return float(x)
    except ValueError:
        return -1.0


class GpuIzleyici:
    def __init__(self):
        self.adlar = {}                 # PCI adresi → okunaklı ad (lspci)
        self.kartlar = []
        self._onceki = {}               # (pdev|sürücü, istemci) → önceki sayaçlar
        self.nvidia = None              # son nvidia-smi sonucu
        self._nv_mesgul = False
        self.kartlari_bul()

    # ── Kartlar ────────────────────────────────────────────────
    def kartlari_bul(self):
        kartlar = []
        for yol in sorted(glob.glob("/sys/class/drm/card[0-9]*"), key=lambda y: int(re.sub(r"\D", "", os.path.basename(y)) or 0)):
            ad = os.path.basename(yol)
            if not re.fullmatch(r"card\d+", ad):
                continue
            aygit = os.path.realpath(yol + "/device")
            surucu = os.path.basename(os.path.realpath(aygit + "/driver")) if os.path.exists(aygit + "/driver") else ""
            pci = _pci_adresi(aygit)
            satici = SATICILAR.get((_oku(aygit + "/vendor") or _oku(os.path.dirname(aygit) + "/vendor") or "").strip(), "")
            hwmon = sorted(glob.glob(aygit + "/hwmon/hwmon*"))
            saat = None
            if os.path.exists(aygit + "/pp_dpm_sclk"):
                saat = ("dpm", aygit + "/pp_dpm_sclk")
            else:
                for aday in (yol + "/gt_act_freq_mhz", yol + "/gt_cur_freq_mhz", yol + "/gt/gt0/rps_act_freq_mhz",
                             aygit + "/tile0/gt0/freq0/act_freq", aygit + "/tile0/gt0/freq0/cur_freq"):
                    if os.path.exists(aday):
                        saat = ("mhz", aday)
                        break
            guc = ""
            if hwmon:
                for aday in ("power1_average", "power1_input"):
                    if os.path.exists(hwmon[0] + "/" + aday):
                        guc = hwmon[0] + "/" + aday
                        break
            kartlar.append({"ad": ad, "yol": yol, "aygit": aygit, "surucu": surucu, "pci": pci, "satici": satici,
                            "sanal": surucu in SANAL, "saat": saat, "guc": guc,
                            "sicaklik": hwmon[0] + "/temp1_input" if hwmon and os.path.exists(hwmon[0] + "/temp1_input") else "",
                            "mesgul": aygit + "/gpu_busy_percent" if os.path.exists(aygit + "/gpu_busy_percent") else "",
                            "motorlar": list(VARSAYILAN_MOTORLAR.get(surucu, []))})
        # Açılış çerçeve arabelleği (simpledrm) gerçek kart varken gösterilmez
        if any(k["surucu"] != "simpledrm" for k in kartlar):
            kartlar = [k for k in kartlar if k["surucu"] != "simpledrm"]
        eski = {k["ad"]: k["motorlar"] for k in self.kartlar}
        for k in kartlar:
            for m in eski.get(k["ad"], []):
                if m not in k["motorlar"]:
                    k["motorlar"].append(m)
        self.kartlar = kartlar
        self.nvidia_var = bool(shutil.which("nvidia-smi")) and any(k["surucu"] == "nvidia" for k in kartlar)

    def eksik_adlar(self):
        return [k["pci"] for k in self.kartlar if k["pci"] and k["pci"] not in self.adlar]

    @staticmethod
    def adlari_oku(adresler):
        """lspci ile okunaklı adlar (arka iş parçacığında çağrılır)."""
        d = {}
        for a in adresler:
            kod, c = calistir(["lspci", "-mm", "-s", a], zaman=5)
            if kod != 0 or not c.strip():
                d[a] = ""
                continue
            try:
                alan = shlex.split(c.strip().splitlines()[0])
            except ValueError:
                d[a] = ""
                continue
            if len(alan) < 4:
                d[a] = ""
                continue
            satici, aygit = alan[2], alan[3]
            ks = re.search(r"\[([^\]]+)\]", satici)
            satici = (ks.group(1).split("/")[0] if ks else satici.replace(" Corporation", "").replace(", Inc.", "")).strip()
            ka = re.search(r"\[([^\]]+)\]", aygit)
            aygit = ka.group(1) if ka else aygit
            d[a] = aygit if aygit.lower().startswith(satici.lower()) else f"{satici} {aygit}"
        return d

    def kart_adi(self, k):
        if k["pci"] and self.adlar.get(k["pci"]):
            return self.adlar[k["pci"]]
        if self.nvidia and k["pci"] in self.nvidia["kartlar"]:
            return self.nvidia["kartlar"][k["pci"]]["ad"]
        if k["sanal"]:
            return f"Sanal ekran kartı ({k['surucu']})"
        return " ".join(x for x in (k["satici"], k["surucu"] and f"({k['surucu']})") if x) or k["ad"]

    def _kart_sirasi(self, d):
        if d["pdev"]:
            for i, k in enumerate(self.kartlar):
                if k["pci"] == d["pdev"]:
                    return i
        for i, k in enumerate(self.kartlar):
            if k["surucu"] == d["surucu"]:
                return i
        return 0 if self.kartlar else -1

    # ── İşlem başına: DRM fdinfo ───────────────────────────────
    @staticmethod
    def drm_fdleri(pid):
        """İşlemin /dev/dri/* açan fd numaraları; okunamıyorsa None."""
        yol = f"/proc/{pid}/fd"
        try:
            adlar = os.listdir(yol)
        except OSError:
            return None
        sonuc = []
        for fd in adlar:
            try:
                if os.readlink(f"{yol}/{fd}").startswith("/dev/dri/"):
                    sonuc.append(fd)
            except OSError:
                pass
        return sonuc

    @staticmethod
    def fdinfo_oku(pid, fd):
        try:
            with open(f"/proc/{pid}/fdinfo/{fd}", encoding="utf-8", errors="replace") as f:
                return fdinfo_coz(f.read())
        except OSError:
            return None

    def hesapla(self, istemciler, simdi_ns=None):
        """istemciler: [(pid, fdinfo sözlüğü)] → ({pid: {gpu, gpuMotor, gpuBellek}}, {kart sırası: {ham motor: %}},
        {kart sırası: (ayrılmış, paylaşılan)})"""
        simdi_ns = simdi_ns or time.monotonic_ns()
        islem, kart_motor, kart_bellek, gorulen, yeni = {}, {}, {}, set(), {}
        for pid, d in istemciler:
            anahtar = (d["pdev"] or d["surucu"], d["id"])
            if anahtar in gorulen:
                continue
            gorulen.add(anahtar)
            o = self._onceki.get(anahtar)
            yeni[anahtar] = {"t": simdi_ns, "motor": d["motor"], "dongu": d["dongu"], "toplamDongu": d["toplamDongu"]}
            sira = self._kart_sirasi(d)
            motorlar = {}
            if o:
                dt = simdi_ns - o["t"]
                for e, v in d["motor"].items():
                    if e in o["motor"] and dt > 0:
                        motorlar[e] = (v - o["motor"][e]) * 100.0 / (dt * d["kapasite"].get(e, 1))
                for e, v in d["dongu"].items():
                    tt, ov, ot = d["toplamDongu"].get(e), o["dongu"].get(e), o["toplamDongu"].get(e)
                    if tt is not None and ov is not None and ot is not None and tt > ot:
                        motorlar[e] = (v - ov) * 100.0 / (tt - ot)
            motorlar = {e: max(0.0, min(100.0, y)) for e, y in motorlar.items()}
            km = kart_motor.setdefault(sira, {})
            for e, y in motorlar.items():
                km[e] = min(100.0, km.get(e, 0.0) + y)
            ay, pa = kart_bellek.get(sira, (0, 0))
            kart_bellek[sira] = (ay + d["ayrilmis"], pa + d["paylasilan"])
            g = islem.setdefault(pid, {"gpu": 0.0, "gpuMotor": "", "gpuBellek": 0, "_m": {}})
            g["gpuBellek"] += d["ayrilmis"] + d["paylasilan"]
            for e, y in motorlar.items():
                g["_m"][(sira, e)] = g["_m"].get((sira, e), 0.0) + y
        for g in islem.values():
            if g["_m"]:
                (sira, e), y = max(g["_m"].items(), key=lambda x: x[1])
                g["gpu"] = round(min(100.0, y), 1)
                if y >= 0.05:
                    g["gpuMotor"] = f"GPU {max(0, sira)} - {motor_adi(e)}"
            del g["_m"]
        self._onceki = yeni
        return islem, kart_motor, kart_bellek

    # ── NVIDIA (nvidia-smi) ────────────────────────────────────
    @staticmethod
    def nvidia_oku():
        """Arka iş parçacığında çalışır."""
        sonuc = {"kartlar": {}, "sira": {}, "islemler": {}, "bellek": {}}
        k, c = calistir(["nvidia-smi", "--query-gpu=index,pci.bus_id,name,utilization.gpu,utilization.encoder,"
                         "utilization.decoder,memory.used,memory.total,temperature.gpu,clocks.gr,power.draw",
                         "--format=csv,noheader,nounits"], zaman=5)
        if k != 0:
            return None
        for s in c.splitlines():
            p = [x.strip() for x in s.split(",")]
            if len(p) < 11:
                continue
            bus = _nv_bus(p[1])
            sonuc["sira"][p[0]] = bus
            sonuc["kartlar"][bus] = {"ad": p[2], "gpu": _nv_sayi(p[3]), "enc": _nv_sayi(p[4]), "dec": _nv_sayi(p[5]),
                                     "bellek": _nv_sayi(p[6]) * 1048576, "toplam": _nv_sayi(p[7]) * 1048576,
                                     "sicaklik": _nv_sayi(p[8]), "saat": _nv_sayi(p[9]), "guc": _nv_sayi(p[10])}
        k, c = calistir(["nvidia-smi", "pmon", "-c", "1", "-s", "u"], zaman=6)
        basliklar = []
        for s in c.splitlines() if k == 0 else []:
            if s.startswith("#"):
                if "pid" in s and not basliklar:
                    basliklar = s.lstrip("#").split()
                continue
            p = s.split()
            if not basliklar or len(p) < len(basliklar) - 1:
                continue
            d = dict(zip(basliklar, p))
            try:
                pid = int(d.get("pid", "-"))
            except ValueError:
                continue
            degerler = {a: _nv_sayi(d.get(a, "-")) for a in ("sm", "enc", "dec")}
            en = max(degerler, key=degerler.get)
            sonuc["islemler"][pid] = (sonuc["sira"].get(d.get("gpu", "0"), ""), max(0.0, degerler[en]), en)
        k, c = calistir(["nvidia-smi", "--query-compute-apps=pid,used_memory", "--format=csv,noheader,nounits"], zaman=5)
        for s in c.splitlines() if k == 0 else []:
            p = [x.strip() for x in s.split(",")]
            if len(p) >= 2:
                try:
                    sonuc["bellek"][int(p[0])] = _nv_sayi(p[1]) * 1048576
                except ValueError:
                    pass
        return sonuc

    def nvidia_islemleri(self):
        """{pid: (kart sırası, yüzde, motor adı, bellek)}"""
        if not self.nvidia:
            return {}
        sira = {k["pci"]: i for i, k in enumerate(self.kartlar)}
        motor = {"sm": "3D", "enc": "Video kodlama", "dec": "Video kod çözme"}
        s = {}
        for pid, (bus, y, en) in self.nvidia["islemler"].items():
            s[pid] = (sira.get(bus, 0), y, motor[en], self.nvidia["bellek"].get(pid, 0))
        for pid, b in self.nvidia["bellek"].items():
            if pid not in s:
                s[pid] = (0, 0.0, "", b)
        return s

    # ── Kart özetleri (Performans) ─────────────────────────────
    def bilgi(self, kart_motor, kart_bellek, gecmise, atla=()):
        """atla: okunmayacak kart adları (Performans: uykudaki ayrı kart, sysfs okuması onu uyandırmasın)."""
        sonuc = []
        for i, k in enumerate(self.kartlar):
            if k["ad"] in atla:
                continue
            aygit = k["aygit"]
            etiket = {}
            for e, y in kart_motor.get(i, {}).items():
                a = motor_adi(e)
                etiket[a] = max(etiket.get(a, 0.0), y)
            nv = self.nvidia["kartlar"].get(k["pci"]) if self.nvidia and k["surucu"] == "nvidia" else None
            if nv:
                for a, y in (("3D", nv["gpu"]), ("Video kodlama", nv["enc"]), ("Video kod çözme", nv["dec"])):
                    if y >= 0:
                        etiket[a] = max(etiket.get(a, 0.0), y)
            for a in etiket:
                if a not in k["motorlar"]:
                    k["motorlar"].append(a)
            k["motorlar"].sort(key=lambda a: MOTOR_SIRASI.index(a) if a in MOTOR_SIRASI else 99)
            mesgul = _sayi(k["mesgul"]) if k["mesgul"] else -1
            yuzde = mesgul if mesgul >= 0 else (nv["gpu"] if nv and nv["gpu"] >= 0 else max(etiket.values() or [0.0]))
            fd_ay, fd_pa = kart_bellek.get(i, (0, 0))
            ayr_k, ayr_t = _sayi(aygit + "/mem_info_vram_used", -1), _sayi(aygit + "/mem_info_vram_total", -1)
            pay_k, pay_t = _sayi(aygit + "/mem_info_gtt_used", -1), _sayi(aygit + "/mem_info_gtt_total", -1)
            if nv:
                ayr_k, ayr_t = nv["bellek"], nv["toplam"]
            if ayr_k < 0:
                ayr_k = fd_ay
            if pay_k < 0:
                pay_k = fd_pa
            sicaklik = _sayi(k["sicaklik"], -1000) / 1000 if k["sicaklik"] else (nv["sicaklik"] if nv else -1)
            guc = _sayi(k["guc"], -1) / 1e6 if k["guc"] else (nv["guc"] if nv else -1)
            saat = -1
            if k["saat"] and k["saat"][0] == "dpm":
                m = re.search(r"(\d+)\s*[Mm]hz\s*\*", _oku(k["saat"][1]) or "")
                saat = int(m.group(1)) if m else -1
            elif k["saat"]:
                saat = _sayi(k["saat"][1], -1)
            elif nv:
                saat = nv["saat"]
            motorlar = [{"ad": a, "yuzde": round(etiket.get(a, 0.0), 1),
                         "gecmis": gecmise(f"gpu:{k['ad']}:{a}", etiket.get(a, 0.0))} for a in k["motorlar"]]
            sonuc.append({"ad": k["ad"], "sira": i, "isim": self.kart_adi(k), "satici": k["satici"], "surucu": k["surucu"],
                          "sanal": k["sanal"], "pci": k["pci"], "yuzde": round(max(0.0, yuzde), 1),
                          "gecmis": gecmise("gpu:" + k["ad"], max(0.0, yuzde)), "motorlar": motorlar,
                          "ayrilmisKullanilan": max(0, ayr_k), "ayrilmisToplam": max(0, ayr_t),
                          "paylasilanKullanilan": max(0, pay_k), "paylasilanToplam": max(0, pay_t),
                          "sicaklik": round(sicaklik, 1), "guc": round(guc, 1), "saat": int(saat),
                          "islemVerisi": bool(kart_motor.get(i)) or bool(nv)})
        return sonuc
