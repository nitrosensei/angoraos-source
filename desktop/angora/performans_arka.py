"""Performans uygulamasının arka ucu (QML'de 'Performans'): canlı sıcaklık/kullanım/fan, güç modu kartları, fan,
pil şarj sınırı, oyun hızlandırıcı. Okumalar kullanıcı yetkisiyle /sys ve /proc'tan (performans_donanim.py);
değişiklikler kök yardımcısıyla (bin/angora-performans, polkit org.angoraos.performans: etkin oturumda parolasız).
Ekran kartı okuması Görev Yöneticisi'nin izleyicisini kullanır (gorev_gpu.py); uykudaki ayrı kart (hibrit dizüstü)
hiç okunmaz ki pil boşa gitmesin — arayüz onu "uykuda" gösterir."""
import glob
import os
import re

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer
from PySide6.QtDBus import QDBusConnection, QDBusMessage

from . import performans_donanim as pd
from .araclar import calistir
from .gorev_gpu import GpuIzleyici
from .servis import arka, yetkili

YARDIMCI = "/usr/lib/angora/angora-performans"
ARALIK = 1500                       # ms
KART_ADLARI = {"sessiz": "Sessiz", "dengeli": "Dengeli", "performans": "Performans", "turbo": "Turbo"}
MARKA_ADLARI = {"acer": "Acer", "asus": "ASUS", "lenovo": "Lenovo", "hp": "HP", "msi": "MSI", "alienware": "Alienware",
                "dell": "Dell", "gigabyte": "Gigabyte", "razer": "Razer", "casper": "Casper", "monster": "Monster",
                "medion": "Medion", "tuxedo": "TUXEDO", "xmg": "XMG", "valve": "Valve"}


def _oku(yol):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def _islemci_adi():
    m = re.search(r"^model name\s*:\s*(.+)$", _oku("/proc/cpuinfo"), re.M)
    if not m:
        return ""
    ad = re.sub(r"\((R|TM|tm|r)\)|\bCPU\b|\bProcessor\b|@.*$|\d+-Core", "", m.group(1))
    return re.sub(r"\s+", " ", ad).strip()


def _drm_istemcileri():
    """Okunabilen (kendi) işlemlerin DRM fdinfo'ları — Intel gibi kendi doluluk dosyası olmayan kartlar için.
    Arka iş parçacığında çalışır."""
    sonuc = []
    try:
        pidler = [x for x in os.listdir("/proc") if x.isdigit()]
    except OSError:
        return sonuc
    for pid in pidler:
        for fd in GpuIzleyici.drm_fdleri(pid) or []:
            d = GpuIzleyici.fdinfo_oku(pid, fd)
            if d:
                sonuc.append((int(pid), d))
    return sonuc


class PerformansArka(QObject):
    donanimDegisti = Signal()
    canliDegisti = Signal()
    mesgulDegisti = Signal()
    hata = Signal(str, str)                     # başlık, ayrıntı

    def __init__(self):
        super().__init__()
        self._bilgisayar = pd.oyun_bilgisayari()
        self._ppd = []                          # power-profiles-daemon modları (arka planda okunur)
        self._ppd_simdi = ""
        self._kartlar = pd.kartlar(pd.profil_secenekleri(), [])
        self._islemci = _islemci_adi()
        self._gpu = GpuIzleyici()
        self._gpu_mesgul = False
        self._nv_mesgul = False
        self._kart_motor, self._kart_bellek = {}, {}    # son DRM taramasından kart başına motor doluluğu
        self._onceki_cpu = None
        self._fan_gorulen = set()               # en az bir kez dönen fanlar (anakartın boş fan girişleri gizlenir)
        self._mesgul = ""
        self._canli = {}
        self._donanim = {}
        self._n = 0
        self._donanim_hazirla()
        eksik = self._gpu.eksik_adlar()
        if eksik:
            arka(lambda: GpuIzleyici.adlari_oku(eksik), self._adlar_geldi)
        self._ppd_oku()
        self._zaman = QTimer(self)
        self._zaman.setInterval(ARALIK)
        self._zaman.timeout.connect(self._tik)
        self._zaman.start()
        QTimer.singleShot(0, self._tik)
        QTimer.singleShot(400, self._tik)

    # ── Donanım (seyrek değişen) ───────────────────────────────
    def _donanim_hazirla(self):
        b = self._bilgisayar
        marka = MARKA_ADLARI.get(b["marka"], "")
        model = b["model"] or ""
        ad = model if not marka or model.lower().startswith(marka.lower()) else f"{marka} {model}"
        scx = pd.scx_durumu()
        sarj = pd.sarj_siniri()
        aciklama = {"sessiz": "Fanlar yavaş, pil uzun gider",
                    "dengeli": "Günlük işler için sessiz ve hızlı",
                    "performans": "Oyun ve ağır işler için tam güç",
                    "turbo": "En yüksek hız; fanlar sonuna kadar döner"}
        self._donanim = {
            "oyun": b["oyun"], "seri": b["seri"], "ad": ad.strip(), "islemci": self._islemci,
            "kartlar": [{"k": k["k"], "ad": KART_ADLARI[k["k"]], "aciklama": aciklama[k["k"]],
                         "yalnizIslemci": not k["profil"]} for k in self._kartlar],
            "fanDenetimi": bool(pd.fan_denetim_yollari()), "fanElle": bool(pd.fan_hiz_yollari()),
            "fanEnAz": pd.FAN_ELLE_EN_AZ,
            "sarjSiniri": sarj is not None,
            "pilVar": bool(pd.piller()),
            "hizlandirici": scx["destek"], "zamanlayicilar": scx["zamanlayicilar"], "tusVar": pd.tus_var(),
        }
        self.donanimDegisti.emit()

    def _adlar_geldi(self, d):
        self._gpu.adlar.update(d or {})

    def _ppd_oku(self):
        def is_():
            k, c = calistir(["powerprofilesctl", "list"], zaman=8)
            modlar = []
            if k == 0:
                modlar = [m for m in ("power-saver", "balanced", "performance")
                          if any(s.strip().lstrip("*").strip().startswith(m + ":") for s in c.splitlines())]
            k2, c2 = calistir(["powerprofilesctl", "get"], zaman=5)
            return modlar, c2.strip() if k2 == 0 else ""

        def bitti(r):
            if not r:
                return
            modlar, simdi = r
            self._ppd_simdi = simdi
            if modlar != self._ppd:
                self._ppd = modlar
                self._kartlar = pd.kartlar(pd.profil_secenekleri(), modlar)
                self._donanim_hazirla()
        arka(is_, bitti)

    donanim = Property("QVariantMap", lambda s: s._donanim, notify=donanimDegisti)
    canli = Property("QVariantMap", lambda s: s._canli, notify=canliDegisti)
    mesgul = Property(str, lambda s: s._mesgul, notify=mesgulDegisti)

    # ── Canlı ölçümler ─────────────────────────────────────────
    def _cpu_kullanim(self):
        s = _oku("/proc/stat").split("\n", 1)[0].split()
        if len(s) < 8 or s[0] != "cpu":
            return None
        sayilar = [int(x) for x in s[1:9]]
        yeni = (sum(sayilar), sayilar[3] + sayilar[4])
        eski, self._onceki_cpu = self._onceki_cpu, yeni
        if not eski or yeni[0] <= eski[0]:
            return None
        return max(0.0, min(100.0, 100.0 * (1 - (yeni[1] - eski[1]) / (yeni[0] - eski[0]))))

    @staticmethod
    def _cpu_frekans():
        degerler = []
        for y in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"):
            try:
                degerler.append(int(_oku(y)))
            except ValueError:
                pass
        return round(sum(degerler) / len(degerler) / 1000) if degerler else 0      # MHz

    def _uykudakiler(self):
        """Çalışma zamanı güç yönetimiyle uyutulmuş kartlar (hibrit dizüstünde boştaki NVIDIA/AMD kart)."""
        return {k["ad"] for k in self._gpu.kartlar if _oku(k["aygit"] + "/power/runtime_status").strip() == "suspended"}

    def _gpu_arka_isler(self, uyku):
        uyanik = [k for k in self._gpu.kartlar if k["ad"] not in uyku and not k["sanal"]]
        # NVIDIA: nvidia-smi yalnız kart uyanıkken (çağrı kartı uyandırır)
        if self._gpu.nvidia_var and not self._nv_mesgul and any(k["surucu"] == "nvidia" for k in uyanik):
            self._nv_mesgul = True

            def nv(r):
                self._nv_mesgul = False
                self._gpu.nvidia = r
            arka(GpuIzleyici.nvidia_oku, nv)
        elif not any(k["surucu"] == "nvidia" for k in uyanik):
            self._gpu.nvidia = None
        # Kendi doluluk dosyası olmayan kartlar (Intel): işlemlerin DRM sayaçlarından
        if not self._gpu_mesgul and any(not k["mesgul"] and k["surucu"] != "nvidia" for k in uyanik):
            self._gpu_mesgul = True

            def drm(r):
                self._gpu_mesgul = False
                # Sayaç farkı iki tarama arasında hesaplanır (aynı veriyle ikinci kez hesaplanırsa %0 çıkar)
                _, self._kart_motor, self._kart_bellek = self._gpu.hesapla(r or [])
            arka(_drm_istemcileri, drm)

    def _gpular(self):
        uyku = self._uykudakiler()
        self._gpu_arka_isler(uyku)
        bilgiler = {g["ad"]: g for g in self._gpu.bilgi(self._kart_motor, self._kart_bellek, lambda a, d: [], atla=uyku)}
        ayrilar = {k["pci"]: k["ayri"] for k in pd.ekran_kartlari()}
        uretici_sicaklik = pd.uretici_gpu_sicakligi()
        sonuc = []
        for k in self._gpu.kartlar:
            if k["sanal"]:
                continue
            ayri = ayrilar.get(k["pci"], False)
            if k["ad"] in uyku:
                sonuc.append({"ad": k["ad"], "isim": self._gpu.kart_adi(k), "ayri": ayri, "uyku": True,
                              "sicaklik": -1, "kullanim": -1, "satici": k["satici"]})
                continue
            g = bilgiler.get(k["ad"])
            if not g:
                continue
            sicaklik = g["sicaklik"] if g["sicaklik"] > 0 else -1
            if sicaklik < 0 and ayri and uretici_sicaklik:
                sicaklik = uretici_sicaklik
            # Intel'de işlem verisi yoksa (henüz okunmadı) doluluk bilinmiyor: 0 yazılmaz
            kullanim = g["yuzde"] if (k["mesgul"] or g["islemVerisi"] or k["surucu"] == "nvidia") else -1
            sonuc.append({"ad": k["ad"], "isim": g["isim"], "ayri": ayri, "uyku": False, "sicaklik": sicaklik,
                          "kullanim": kullanim, "satici": k["satici"], "saat": g["saat"], "guc": g["guc"]})
        # Ayrı kart önce (NitroSense gibi: İşlemci | Ekran kartı)
        sonuc.sort(key=lambda g: (not g["ayri"], g["ad"]))
        return sonuc[:2]

    def _tik(self):
        self._n += 1
        sicaklik, kaynak = pd.islemci_sicakligi()
        kullanim = self._cpu_kullanim()
        fanlar = pd.fanlar()
        for f in fanlar:
            if f["rpm"] > 0:
                self._fan_gorulen.add(f["anahtar"])
        fanlar = [{"ad": f["ad"], "rpm": f["rpm"]} for f in fanlar if f["uretici"] or f["anahtar"] in self._fan_gorulen]
        profil = pd.profil_simdi()
        secim = pd.durum_oku()
        scx = pd.scx_durumu()
        prizde = pd.prizde()
        etkin = pd.etkin_kart(self._kartlar, profil, self._ppd_simdi)
        oyun = self._bilgisayar["oyun"]
        hedef = pd.politika(oyun, prizde, secim, self._kartlar, scx["zamanlayicilar"] if scx["destek"] else [])
        sarj = pd.sarj_siniri()
        self._canli = {
            "cpu": {"sicaklik": sicaklik if sicaklik is not None else -1, "kaynak": kaynak,
                    "kullanim": round(kullanim, 1) if kullanim is not None else -1, "frekans": self._cpu_frekans()},
            "gpular": self._gpular(), "fanlar": fanlar, "prizde": prizde,
            "kart": etkin, "profil": profil, "secim": secim,
            "otoKart": hedef["kart"] or "", "otoHizlandirici": hedef["hizlandirici"] or "",
            "fanKipi": pd.fan_kipi(), "fanYuzde": pd.fan_yuzdesi(), "sarj": sarj if sarj is not None else -1,
            "hizlandirici": {"durum": scx["durum"], "calisan": scx["calisan"]},
        }
        self.canliDegisti.emit()
        if self._n % 4 == 0 and not any(k["profil"] for k in self._kartlar):
            self._ppd_oku()                     # platform profili yok: mod power-profiles-daemon'dan okunur
        if self._n % 40 == 0:                   # ~1 dk: takılan/çıkarılan kart, yeni kurulan zamanlayıcı
            self._gpu.kartlari_bul()
            eksik = self._gpu.eksik_adlar()
            if eksik:
                arka(lambda: GpuIzleyici.adlari_oku(eksik), self._adlar_geldi)
            scx_simdi = pd.scx_durumu()
            if scx_simdi["zamanlayicilar"] != self._donanim.get("zamanlayicilar") or scx_simdi["destek"] != self._donanim.get("hizlandirici"):
                self._donanim_hazirla()

    # ── Değişiklikler (kök yardımcısı) ─────────────────────────
    def _yardimci(self, ne, *argumanlar, basarida=None):
        if self._mesgul:
            return
        self._mesgul = ne
        self.mesgulDegisti.emit()

        def is_():
            return calistir(yetkili([YARDIMCI, ne] + list(argumanlar)), zaman=90)

        def bitti(r):
            self._mesgul = ""
            self.mesgulDegisti.emit()
            self._tik()
            if not r:
                return
            kod, cikti = r
            if kod == 0:
                if basarida:
                    basarida()
            elif kod not in (126, 127):          # 126/127: parola penceresi kapatıldı ya da yardımcı yok
                baslik = {"profil": "Güç modu değiştirilemedi", "fan": "Fan ayarı değiştirilemedi",
                          "sarj": "Şarj sınırı değiştirilemedi", "hizlandirici": "Oyun hızlandırıcı değiştirilemedi"}[ne]
                self.hata.emit(baslik, cikti.strip()[-400:] or "Bilinmeyen bir hata oluştu.")
        arka(is_, bitti)

    @Slot(str)
    def profilSec(self, k):
        if k == "otomatik" or k in [x["k"] for x in self._kartlar]:
            self._yardimci("profil", k)

    @Slot(str)
    def hizlandiriciSec(self, v):
        if v in ("otomatik", "kapali") or v in self._donanim.get("zamanlayicilar", []):
            self._yardimci("hizlandirici", v)

    @Slot(str)
    def fanSec(self, v):
        if v in ("otomatik", "maks") or re.fullmatch(r"elle:\d{1,3}", v):
            self._yardimci("fan", v)

    @Slot(int)
    def sarjSec(self, v):
        if v in (80, 100):
            self._yardimci("sarj", str(v))

    @Slot()
    def sonrakiMod(self):
        """Performans tuşu (uygulama öndeyken): sıradaki mod; kabukta küçük gösterge çıkar."""
        liste = [k["k"] for k in self._kartlar]
        if not liste or self._mesgul:
            return
        simdi = self._canli.get("kart") or self._canli.get("secim", {}).get("profil", "")
        i = liste.index(simdi) if simdi in liste else -1
        yeni = liste[(i + 1) % len(liste)]
        self._gosterge(yeni, liste)
        self._yardimci("profil", yeni)

    def _gosterge(self, kart, liste):
        msj = QDBusMessage.createMethodCall("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac")
        msj.setArguments([f"performans-gosterge:{kart}:{KART_ADLARI[kart]}:{liste.index(kart) + 1}:{len(liste)}"])
        QDBusConnection.sessionBus().send(msj)
