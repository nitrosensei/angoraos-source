"""Görev Yöneticisi arka ucu: işlemler, performans, başlangıç, kullanıcılar, hizmetler. QML'de 'Gorev'.
/proc ve /sys doğrudan okunur (psutil gerekmez). Her tikte /proc üzerinde tek geçiş yapılır; değişmeyen
bilgiler (komut satırı, exe, cgroup, uygulama eşleşmesi) işlem başına bir kez okunup önbellekte tutulur.
Yavaş komutlar (loginctl, systemctl, nmcli, pkexec) arka iş parçacığında çalışır."""
import configparser
import glob
import json
import os
import pwd
import re
import shlex
import shutil
import signal
import socket
import struct
import time
from collections import deque

from PySide6.QtGui import QIcon
from PySide6.QtCore import Qt, QObject, Signal, Slot, Property, QTimer, QAbstractListModel, QModelIndex, QByteArray

from . import araclar
from .araclar import calistir
from .servis import arka, baslat_arka, yetkili
from .gorev_gpu import GpuIzleyici

try:
    SAYFA = os.sysconf("SC_PAGE_SIZE")
    SAAT = os.sysconf("SC_CLK_TCK")
except (AttributeError, ValueError, OSError):
    SAYFA, SAAT = 4096, 100

GECMIS = 60                      # grafiklerde tutulan örnek sayısı (60 sn)
PF_KTHREAD = 0x00200000          # çekirdek iş parçacığı bayrağı (/proc/PID/stat flags)
YORUMLAYICI = re.compile(r"^(python[\d.]*|perl[\d.]*|ruby[\d.]*|node(js)?|(ba|da|z)?sh|java|mono|gjs|lua[\d.]*|php[\d.]*)$")
BASLATICI = {"sh", "bash", "dash", "env", "flatpak", "gio", "xdg-open", "exo-open", "snap", "pkexec", "sudo", "bwrap",
             "systemd-run", "dbus-run-session"}
DURUMLAR = {"R": "Çalışıyor", "S": "Uyuyor", "D": "Disk bekliyor", "Z": "Zombi", "T": "Durduruldu", "t": "İzleniyor",
            "I": "Boşta", "X": "Ölü", "P": "Park edildi", "W": "Sayfalanıyor", "K": "Öldürülüyor"}
OZEL_ADLAR = {"kabuk": ("Angora Kabuk", "angora")}
SAYISAL = {"cpu", "bellek", "disk", "gpu", "pid", "sayi", "is"}


def _oku(yol):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return None


def _sayi(yol, varsayilan=-1):
    m = _oku(yol)
    try:
        return int(m.strip()) if m else varsayilan
    except ValueError:
        return varsayilan


def _kucuk(s):
    """Türkçe uyumlu küçük harf (İ→i, I→ı)."""
    return (s or "").replace("İ", "i").replace("I", "ı").lower()


def _kullanici_adi(uid, _o={}):
    if uid not in _o:
        try:
            p = pwd.getpwuid(uid)
            _o[uid] = (p.pw_name, (p.pw_gecos or "").split(",")[0], p.pw_dir)
        except KeyError:
            _o[uid] = (str(uid), "", "")
    return _o[uid]


# ── Tablo modeli: satırlar yerinde güncellenir (kaydırma ve seçim korunur) ──
class SatirModeli(QAbstractListModel):
    ANAHTAR = Qt.UserRole + 1
    VERI = Qt.UserRole + 2
    sayiDegisti = Signal()

    def __init__(self, ebeveyn=None):
        super().__init__(ebeveyn)
        self._s = []          # [[anahtar, veri], ...]

    def rowCount(self, ebeveyn=QModelIndex()):
        return 0 if ebeveyn.isValid() else len(self._s)

    def roleNames(self):
        return {self.ANAHTAR: QByteArray(b"k"), self.VERI: QByteArray(b"veri")}

    def data(self, ix, rol=Qt.DisplayRole):
        if not ix.isValid() or not 0 <= ix.row() < len(self._s):
            return None
        a, v = self._s[ix.row()]
        if rol == self.ANAHTAR:
            return a
        if rol == self.VERI:
            return v
        return None

    sayi = Property(int, lambda s: len(s._s), notify=sayiDegisti)

    @Slot(int, result=str)
    def anahtar(self, i):
        return self._s[i][0] if 0 <= i < len(self._s) else ""

    @Slot(str, result=int)
    def sira(self, a):
        for i, (k, _) in enumerate(self._s):
            if k == a:
                return i
        return -1

    @Slot(str, result="QVariantMap")
    def satir(self, a):
        i = self.sira(a)
        return self._s[i][1] if i >= 0 else {}

    def guncelle(self, yeni):
        """yeni: [(anahtar, veri)]. Satır taşıma/ekleme/silme sinyalleriyle en az değişiklik."""
        s, kok, eski = self._s, QModelIndex(), len(self._s)
        hedef = {a for a, _ in yeni}
        mevcut = {a for a, _ in s}
        i = 0
        while i < len(yeni):
            a, v = yeni[i]
            if i < len(s) and s[i][0] == a:
                if s[i][1] != v:
                    s[i][1] = v
                    ix = self.index(i, 0)
                    self.dataChanged.emit(ix, ix, [self.VERI])
                i += 1
                continue
            if i < len(s) and s[i][0] not in hedef:
                self.beginRemoveRows(kok, i, i)
                mevcut.discard(s[i][0])
                del s[i]
                self.endRemoveRows()
                continue
            if a in mevcut:
                j = next(x for x in range(i + 1, len(s)) if s[x][0] == a)
                self.beginMoveRows(kok, j, j, kok, i)
                s.insert(i, s.pop(j))
                self.endMoveRows()
                if s[i][1] != v:
                    s[i][1] = v
                    ix = self.index(i, 0)
                    self.dataChanged.emit(ix, ix, [self.VERI])
            else:
                self.beginInsertRows(kok, i, i)
                s.insert(i, [a, v])
                mevcut.add(a)
                self.endInsertRows()
            i += 1
        if len(s) > len(yeni):
            self.beginRemoveRows(kok, len(yeni), len(s) - 1)
            del s[len(yeni):]
            self.endRemoveRows()
        if len(s) != eski:
            self.sayiDegisti.emit()


# ── .desktop dizini: süreçleri uygulamalarla eşleştirmek için ────
def _uygulama_dizini():
    liste = araclar.uygulamalar(gizlileri_de=True)
    kimlik, exec_, wm = {}, {}, {}
    for u in liste:
        kimlik[u["id"]] = {"ad": u["ad"], "simge": u["simge"] or u["id"], "yol": u["yol"], "exec": u["exec"]}
        if u["gizli"] and not u["id"].startswith("angora-"):
            continue
        if u["wmclass"]:
            wm.setdefault(u["wmclass"].lower(), u["id"])
        try:
            p = shlex.split(u["exec"])
        except ValueError:
            continue
        while p and (os.path.basename(p[0]) == "env" or ("=" in p[0] and not p[0].startswith("/"))):
            p = p[1:]
        if not p:
            continue
        prog = os.path.basename(p[0])
        if YORUMLAYICI.match(prog):
            betik = [x for x in p[1:] if not x.startswith("-") and "%" not in x]
            if betik:
                exec_.setdefault(os.path.basename(betik[0]), u["id"])
            continue
        if prog in BASLATICI:
            continue
        exec_.setdefault(prog, u["id"])
    return {"kimlik": kimlik, "exec": exec_, "wm": wm}


def _anahtar_yaz(yol, degerler):
    """[Desktop Entry] bölümündeki anahtarları satır satır değiştirir; yorumlar ve yerel adlar korunur."""
    with open(yol, encoding="utf-8", errors="replace") as f:
        satirlar = f.read().splitlines()
    kalan = dict(degerler)
    bolum, son = None, None
    for i, s in enumerate(satirlar):
        t = s.strip()
        if t.startswith("[") and t.endswith("]"):
            if bolum == "Desktop Entry" and son is None:
                son = i
            bolum = t[1:-1]
            continue
        if bolum == "Desktop Entry" and "=" in t and not t.startswith("#"):
            k = t.split("=", 1)[0].strip()
            if k in kalan:
                satirlar[i] = f"{k}={kalan.pop(k)}"
    if kalan:
        if son is None:
            son = len(satirlar)
        while son > 0 and not satirlar[son - 1].strip():
            son -= 1
        for k, v in kalan.items():
            satirlar.insert(son, f"{k}={v}")
            son += 1
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        f.write("\n".join(satirlar) + "\n")
    os.replace(gecici, yol)


class GorevArka(QObject):
    performansDegisti = Signal()
    siralamaDegisti = Signal()
    sayfaDegisti = Signal()
    filtreDegisti = Signal()
    aralikDegisti = Signal()
    hizmetDegisti = Signal()
    islemSonucu = Signal(bool, str, str)          # başarı, başlık, ayrıntı
    yetkiGerekli = Signal("QVariantList", bool)   # erişilemeyen PID'ler, zorla mı

    def __init__(self):
        super().__init__()
        self._uid = os.getuid()
        self._ben = os.getpid()
        self._sayfa = "islemler"
        self._filtre = ""
        self._aralik = 1000
        self._siralama = {"islem": ["ad", False], "ayrinti": ["ad", False], "kullanici": ["ad", False],
                          "hizmet": ["ad", False], "baslangic": ["ad", False]}
        self._acik = set()                  # açılmış uygulama/kullanıcı satırları
        self._kapali = set()                # kapatılmış bölüm başlıkları
        self._dizin = None                  # .desktop eşleştirme dizini
        self._onbellek = {}                 # (pid, başlama) → değişmeyen bilgiler
        self._onceki = {}                   # pid → (başlama, cpu süresi, okunan, yazılan)
        self._onceki_cpu = None
        self._onceki_disk = {}
        self._onceki_ag = {}
        self._son_zaman = 0.0
        self._islemler = {}
        self._uyelik = None                 # pid → uygulama kimliği (tik başına bir kez hesaplanır)
        self._gecmis = {}
        self._tik_sayisi = 0
        self._oturumlar = None
        self._ag_adlari = {}
        self._ip = {}
        self._hizmetler = {False: [], True: []}
        self._hizmet_kullanici = False
        self._hizmet_yukleniyor = False
        self._baslangic = []
        self._sabit = self._sabit_bilgiler()
        self._diskleri_bul()
        self._arayuzleri_bul()
        self._gpu = GpuIzleyici()
        self._nv_mesgul = False
        self._gpu_adlarini_oku()
        self._performans = {}

        self._m_islem = SatirModeli(self)
        self._m_ayrinti = SatirModeli(self)
        self._m_kullanici = SatirModeli(self)
        self._m_hizmet = SatirModeli(self)
        self._m_baslangic = SatirModeli(self)

        self._zaman = QTimer(self)
        self._zaman.setInterval(self._aralik)
        self._zaman.timeout.connect(self._tik)
        self._zaman.start()
        QTimer.singleShot(0, self._tik)
        QTimer.singleShot(400, self._tik)
        self._dizini_yenile()
        self._oturumlari_oku()
        self._ag_adlarini_oku()
        self._baslangic_oku()

    # ── QML özellikleri ────────────────────────────────────────
    islemModeli = Property(QObject, lambda s: s._m_islem, constant=True)
    ayrintiModeli = Property(QObject, lambda s: s._m_ayrinti, constant=True)
    kullaniciModeli = Property(QObject, lambda s: s._m_kullanici, constant=True)
    hizmetModeli = Property(QObject, lambda s: s._m_hizmet, constant=True)
    baslangicModeli = Property(QObject, lambda s: s._m_baslangic, constant=True)
    performans = Property("QVariantMap", lambda s: s._performans, notify=performansDegisti)
    benimUid = Property(int, lambda s: s._uid, constant=True)

    def _siralama_al(self):
        return {k: {"alan": v[0], "azalan": v[1]} for k, v in self._siralama.items()}

    siralama = Property("QVariantMap", _siralama_al, notify=siralamaDegisti)

    def _sayfa_yaz(self, s):
        if s != self._sayfa:
            self._sayfa = s
            self.sayfaDegisti.emit()
            if s == "hizmetler":
                self.hizmetleriYenile()
            elif s == "baslangic":
                self._baslangic_oku()
            self._yayinla()

    sayfa = Property(str, lambda s: s._sayfa, _sayfa_yaz, notify=sayfaDegisti)

    def _filtre_yaz(self, f):
        if f != self._filtre:
            self._filtre = f
            self.filtreDegisti.emit()
            self._yayinla()

    filtre = Property(str, lambda s: s._filtre, _filtre_yaz, notify=filtreDegisti)

    def _aralik_yaz(self, ms):
        ms = int(ms)
        if ms == self._aralik:
            return
        self._aralik = ms
        if ms <= 0:
            self._zaman.stop()
        else:
            self._zaman.setInterval(ms)
            self._zaman.start()
        self.aralikDegisti.emit()

    aralik = Property(int, lambda s: s._aralik, _aralik_yaz, notify=aralikDegisti)

    hizmetYukleniyor = Property(bool, lambda s: s._hizmet_yukleniyor, notify=hizmetDegisti)
    hizmetKullanici = Property(bool, lambda s: s._hizmet_kullanici, notify=hizmetDegisti)

    @Slot(str, str)
    def siralamaAyarla(self, tablo, alan):
        onceki = self._siralama.get(tablo, ["ad", False])
        if onceki[0] == alan:
            self._siralama[tablo] = [alan, not onceki[1]]
        else:
            self._siralama[tablo] = [alan, alan in SAYISAL and alan != "pid"]
        self.siralamaDegisti.emit()
        self._yayinla()

    @Slot(str)
    def acKapa(self, anahtar):
        if anahtar.startswith("b:"):
            self._kapali.symmetric_difference_update({anahtar})
        else:
            self._acik.symmetric_difference_update({anahtar})
        self._yayinla()

    @Slot()
    def simdiYenile(self):
        self._tik()

    # ── Sabit donanım bilgileri ────────────────────────────────
    def _sabit_bilgiler(self):
        d = {"model": "", "cekirdek": 0, "mantiksal": os.cpu_count() or 1, "yuva": 1, "enYuksekHiz": 0,
             "sanallastirma": "", "sanalMakine": False, "onbellek": [], "frekanslar": [], "sicaklik": ""}
        cpuinfo = _oku("/proc/cpuinfo") or ""
        m = re.search(r"^model name\s*:\s*(.+)$", cpuinfo, re.M) or re.search(r"^(?:Hardware|Model)\s*:\s*(.+)$", cpuinfo, re.M)
        d["model"] = re.sub(r"\s+", " ", m.group(1)).strip() if m else os.uname().machine
        cekirdekler, yuvalar, fiz = set(), set(), "0"
        for s in cpuinfo.splitlines():
            if s.startswith("physical id"):
                fiz = s.split(":", 1)[1].strip()
                yuvalar.add(fiz)
            elif s.startswith("core id"):
                cekirdekler.add((fiz, s.split(":", 1)[1].strip()))
        d["cekirdek"] = len(cekirdekler) or d["mantiksal"]
        d["yuva"] = len(yuvalar) or 1
        bayrak = re.search(r"^flags\s*:\s*(.+)$", cpuinfo, re.M)
        bayraklar = set(bayrak.group(1).split()) if bayrak else set()
        d["sanallastirma"] = "Etkin" if bayraklar & {"vmx", "svm"} else "Kullanılamıyor"
        d["sanalMakine"] = "hypervisor" in bayraklar
        d["enYuksekHiz"] = max(0, _sayi("/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq", 0)) // 1000
        d["frekanslar"] = sorted(glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"))
        # Önbellek: aynı önbelleği paylaşan çekirdekler bir kez sayılır
        toplam, gorulen = {}, set()
        for yol in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cache/index[0-9]*"):
            seviye = (_oku(yol + "/level") or "").strip()
            paylasan = (_oku(yol + "/shared_cpu_list") or "").strip()
            tur = (_oku(yol + "/type") or "").strip()
            boyut = (_oku(yol + "/size") or "").strip()
            if not seviye or (seviye, tur, paylasan) in gorulen:
                continue
            gorulen.add((seviye, tur, paylasan))
            m = re.match(r"(\d+)([KMG]?)", boyut)
            if m:
                kb = int(m.group(1)) * {"": 1, "K": 1, "M": 1024, "G": 1048576}[m.group(2)]
                toplam[seviye] = toplam.get(seviye, 0) + kb
        for seviye in sorted(toplam):
            kb = toplam[seviye]
            d["onbellek"].append([f"L{seviye} önbellek", f"{kb / 1024:.1f} MB".replace(".", ",") if kb >= 1024 else f"{kb} KB"])
        # İşlemci sıcaklığı
        for h in glob.glob("/sys/class/hwmon/hwmon*"):
            if (_oku(h + "/name") or "").strip() in ("k10temp", "coretemp", "zenpower", "cpu_thermal", "acpitz") \
                    and os.path.exists(h + "/temp1_input"):
                d["sicaklik"] = h + "/temp1_input"
                break
        return d

    def _diskleri_bul(self):
        bagli = {}
        for s in (_oku("/proc/mounts") or "").splitlines():
            p = s.split()
            if len(p) < 2 or not p[0].startswith("/dev/"):
                continue
            ad = os.path.basename(os.path.realpath(p[0]))
            adaylar = [ad]
            if ad.startswith("dm-"):
                adaylar = [os.path.basename(x) for x in glob.glob(f"/sys/block/{ad}/slaves/*")] or adaylar
            for a in adaylar:
                ust = os.path.basename(os.path.dirname(os.path.realpath(f"/sys/class/block/{a}")))
                disk = ust if os.path.isdir(f"/sys/block/{ust}") else a
                yer = p[1].replace("\\040", " ")
                bagli.setdefault(disk, [])
                if yer not in bagli[disk]:
                    bagli[disk].append(yer)
        diskler = []
        for yol in sorted(glob.glob("/sys/block/*")):
            ad = os.path.basename(yol)
            if re.match(r"^(loop|ram|zram|sr|fd|dm-|nbd)", ad):
                continue
            boyut = _sayi(yol + "/size", 0) * 512
            if boyut <= 0:
                continue
            model = (_oku(yol + "/device/model") or _oku(yol + "/device/name") or "").strip()
            if ad.startswith("nvme"):
                tur = "SSD (NVMe)"
            elif _sayi(yol + "/removable", 0) == 1:
                tur = "Çıkarılabilir"
            elif _sayi(yol + "/queue/rotational", 1) == 0:
                tur = "SSD"
            else:
                tur = "HDD"
            diskler.append({"ad": ad, "model": model, "tur": tur, "boyut": boyut, "bolumler": bagli.get(ad, [])})
        self._diskler = diskler

    def _arayuzleri_bul(self):
        aglar = []
        for yol in sorted(glob.glob("/sys/class/net/*")):
            ad = os.path.basename(yol)
            if ad == "lo":
                continue
            sanal = re.match(r"^(wg|tun|tap|ppp|wwan)", ad)
            if not os.path.exists(yol + "/device") and not sanal:
                continue
            if os.path.isdir(yol + "/wireless") or os.path.exists(yol + "/phy80211"):
                tur = "Wi-Fi"
            elif sanal:
                tur = "VPN" if ad.startswith(("wg", "tun", "tap")) else "Mobil"
            else:
                tur = "Ethernet"
            hiz = _sayi(yol + "/speed", -1)
            aglar.append({"ad": ad, "tur": tur, "mac": (_oku(yol + "/address") or "").strip(),
                          "hiz": hiz if hiz > 0 else 0, "durum": (_oku(yol + "/operstate") or "").strip()})
        self._aglar = aglar

    def _ip_oku(self):
        ip = {}
        try:
            import fcntl
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            for a in self._aglar:
                try:
                    v = fcntl.ioctl(s.fileno(), 0x8915, struct.pack("256s", a["ad"][:15].encode()))
                    ip[a["ad"]] = {"ipv4": socket.inet_ntoa(v[20:24])}
                except OSError:
                    ip[a["ad"]] = {"ipv4": ""}
            s.close()
        except (ImportError, OSError):
            pass
        for s in (_oku("/proc/net/if_inet6") or "").splitlines():
            p = s.split()
            if len(p) < 6 or p[5] not in ip:
                continue
            kapsam = p[3]
            if kapsam not in ("00", "20"):
                continue
            onceki = ip[p[5]].get("ipv6kapsam")
            if onceki == "00" or (onceki == "20" and kapsam == "20"):
                continue
            try:
                ip[p[5]]["ipv6"] = socket.inet_ntop(socket.AF_INET6, bytes.fromhex(p[0]))
                ip[p[5]]["ipv6kapsam"] = kapsam
            except (ValueError, OSError):
                pass
        self._ip = ip

    # ── Arka plan işleri (yavaş komutlar) ──────────────────────
    def _dizini_yenile(self):
        def bitti(d):
            if d:
                self._dizin = d
                self._onbellek.clear()      # eşleşmeler yeni dizinle yeniden hesaplansın
        arka(_uygulama_dizini, bitti)

    def _oturumlari_oku(self):
        def is_():
            k, c = calistir(["loginctl", "list-sessions", "--no-legend", "--no-pager"], zaman=5)
            if k != 0:
                return None
            oturumlar = []
            for s in c.splitlines():
                p = s.split()
                if not p:
                    continue
                k2, c2 = calistir(["loginctl", "show-session", p[0], "-p", "Id", "-p", "Name", "-p", "User", "-p", "Type",
                                   "-p", "Class", "-p", "State", "-p", "TTY", "-p", "Seat", "-p", "Remote", "-p", "RemoteHost",
                                   "-p", "Active"], zaman=5)
                d = dict(x.split("=", 1) for x in c2.splitlines() if "=" in x)
                if not d.get("Class", "user").startswith("user"):
                    continue
                try:
                    uid = int(d.get("User", "-1"))
                except ValueError:
                    continue
                oturumlar.append({"id": d.get("Id", p[0]), "uid": uid, "ad": d.get("Name", ""), "tur": d.get("Type", ""),
                                  "durum": d.get("State", ""), "tty": d.get("TTY", ""), "koltuk": d.get("Seat", ""),
                                  "uzak": d.get("Remote") == "yes", "uzakMakine": d.get("RemoteHost", ""),
                                  "etkin": d.get("Active") == "yes"})
            return oturumlar

        def bitti(o):
            self._oturumlar = o
            if self._sayfa == "kullanicilar":
                self._yayinla()
        arka(is_, bitti)

    def _gpu_adlarini_oku(self):
        eksik = self._gpu.eksik_adlar()
        if eksik:
            arka(lambda: GpuIzleyici.adlari_oku(eksik), lambda d: self._gpu.adlar.update(d or {}))

    def _nvidia_oku(self):
        if self._nv_mesgul or not self._gpu.nvidia_var:
            return
        self._nv_mesgul = True

        def bitti(r):
            self._nv_mesgul = False
            self._gpu.nvidia = r
        arka(GpuIzleyici.nvidia_oku, bitti)

    def _ag_adlarini_oku(self):
        def is_():
            k, c = calistir(["nmcli", "-t", "-f", "DEVICE,CONNECTION", "device"], zaman=5)
            d = {}
            if k == 0:
                for s in c.splitlines():
                    p = re.split(r"(?<!\\):", s, 1)
                    if len(p) == 2 and p[1] and p[1] != "--":
                        d[p[0]] = p[1].replace("\\:", ":")
            return d
        arka(is_, lambda d: setattr(self, "_ag_adlari", d or {}))

    # ── Örnekleme ──────────────────────────────────────────────
    def _gecmise(self, anahtar, deger):
        g = self._gecmis.get(anahtar)
        if g is None:
            g = self._gecmis[anahtar] = deque(maxlen=GECMIS)
        g.append(round(deger, 2))
        return list(g)

    def _statik(self, pid, comm):
        yol = f"/proc/{pid}"
        try:
            ham = open(yol + "/cmdline", "rb").read()
            komut = [x.decode(errors="replace") for x in ham.split(b"\0") if x]
        except OSError:
            komut = []
        try:
            exe = os.readlink(yol + "/exe")
            if exe.endswith(" (deleted)"):
                exe = exe[:-10]
        except OSError:
            exe = ""
        try:
            uid = os.stat(yol).st_uid
        except OSError:
            uid = -1
        cgroup = ""
        for s in (_oku(yol + "/cgroup") or "").splitlines():
            if s.startswith("0::"):
                cgroup = s[3:]
                break
        birim = ""
        for parca in reversed(cgroup.split("/")):
            if parca.endswith(".service"):
                birim = parca
                break
        # Görünen ad: yorumlayıcıysa betik adı, değilse yürütülebilir dosyanın adı
        arg0 = os.path.basename(komut[0]).split(" ")[0] if komut else ""
        ad = os.path.basename(exe) or arg0 or comm
        betik = ""
        if YORUMLAYICI.match(arg0 or ad) and len(komut) > 1:
            for i in range(1, len(komut)):
                a = komut[i]
                if a == "-m" and i + 1 < len(komut):
                    betik = komut[i + 1]
                    break
                if a == "-c":
                    break
                if not a.startswith("-"):
                    betik = os.path.basename(a)
                    break
            if betik:
                ad = betik
        if not komut and not exe:
            ad = comm
        uyg, uygAd, simge = self._uygulama_bul(komut, exe, comm, cgroup, uid, arg0, betik)
        return {"comm": comm, "komut": " ".join(komut) if komut else f"[{comm}]", "exe": exe, "uid": uid,
                "kullanici": _kullanici_adi(uid)[0] if uid >= 0 else "?", "ad": uygAd or ad, "uyg": uyg,
                "simge": simge, "birim": birim, "kullaniciBirimi": "/user@" in cgroup,
                "io": uid == self._uid}

    def _uygulama_bul(self, komut, exe, comm, cgroup, uid, arg0, betik):
        """(uygulama kimliği, görünen ad, simge) — yalnız oturum sahibinin süreçleri uygulama sayılır."""
        if "angora.calistir" in komut:
            i = komut.index("angora.calistir")
            alt = komut[i + 1] if i + 1 < len(komut) else ""
            if alt in OZEL_ADLAR:
                return "", OZEL_ADLAR[alt][0], OZEL_ADLAR[alt][1]
            kimlik = "angora-" + alt
            d = self._dizin["kimlik"].get(kimlik) if self._dizin else None
            if uid == self._uid:
                return kimlik, d["ad"] if d else alt, d["simge"] if d else kimlik
            return "", d["ad"] if d else "", d["simge"] if d else ""
        if uid != self._uid or not self._dizin:
            return "", "", ""
        kimlikler = self._dizin["kimlik"]
        m = re.search(r"app-flatpak-([A-Za-z0-9._-]+?)-\d+\.scope", cgroup)
        aday = m.group(1) if m else ""
        if not aday:
            m = re.search(r"/app-(?:\w+-)?([^/]+?)(?:-\d+)?(?:@[^/]*)?\.(?:scope|service)$", cgroup)
            aday = m.group(1).replace("\\x2d", "-") if m else ""
        if aday in kimlikler:
            return aday, kimlikler[aday]["ad"], kimlikler[aday]["simge"]
        for n in (betik and os.path.basename(betik), arg0, os.path.basename(exe), comm):
            if not n:
                continue
            k = self._dizin["exec"].get(n) or self._dizin["wm"].get(n.lower())
            if k and k in kimlikler:
                return k, kimlikler[k]["ad"], kimlikler[k]["simge"]
        return "", "", ""

    def _tik(self):
        simdi = time.monotonic()
        dt = simdi - self._son_zaman if self._son_zaman else 0.0
        if 0 < dt < 0.2:              # art arda gelen istekler: geçmişi bozmasın
            return
        self._son_zaman = simdi
        self._tik_sayisi += 1

        # İşlemci toplamları
        cpu_toplam, cekirdekler, cpu_yuzde = 0, [], 0.0
        satirlar = (_oku("/proc/stat") or "").splitlines()
        yeni_cpu = []
        for s in satirlar:
            if not s.startswith("cpu"):
                break
            p = s.split()
            sayilar = [int(x) for x in p[1:9]]
            yeni_cpu.append((sum(sayilar), sayilar[3] + sayilar[4]))
        if self._onceki_cpu and len(self._onceki_cpu) == len(yeni_cpu):
            for i, ((t, b), (t0, b0)) in enumerate(zip(yeni_cpu, self._onceki_cpu)):
                dtop = t - t0
                y = 100.0 * (1 - (b - b0) / dtop) if dtop > 0 else 0.0
                y = max(0.0, min(100.0, y))
                if i == 0:
                    cpu_toplam, cpu_yuzde = dtop, y
                else:
                    cekirdekler.append(round(y, 1))
        self._onceki_cpu = yeni_cpu

        # Süreçler: /proc üzerinde tek geçiş
        islemler, onceki, yeni_onceki, onbellek = {}, self._onceki, {}, self._onbellek
        gorulen = set()
        n = self._tik_sayisi
        drm = []                       # (pid, fdinfo) — yalnızca okunabilen (kendi) işlemler
        is_parcacigi = 0
        try:
            pidler = [x for x in os.listdir("/proc") if x.isdigit()]
        except OSError:
            pidler = []
        for ad in pidler:
            try:
                with open(f"/proc/{ad}/stat", "rb") as f:
                    ham = f.read()
            except OSError:
                continue
            k = ham.rfind(b")")
            alan = ham[k + 2:].split()
            if len(alan) < 22:
                continue
            thr = int(alan[17])
            is_parcacigi += thr
            if int(alan[6]) & PF_KTHREAD:
                continue
            pid = int(ad)
            comm = ham[ham.find(b"(") + 1:k].decode(errors="replace")
            bas = int(alan[19])
            anahtar = (pid, bas)
            gorulen.add(anahtar)
            c = onbellek.get(anahtar)
            if c is None or c["comm"] != comm:
                c = onbellek[anahtar] = self._statik(pid, comm)
            cpu_suresi = int(alan[11]) + int(alan[12])
            try:
                with open(f"/proc/{ad}/statm", "rb") as f:
                    m = f.read().split()
                bellek = (int(m[1]) - int(m[2])) * SAYFA
            except (OSError, IndexError, ValueError):
                bellek = int(alan[21]) * SAYFA
            okunan = yazilan = -1
            if c["io"]:
                try:
                    with open(f"/proc/{ad}/io", "rb") as f:
                        for s in f.read().splitlines():
                            if s.startswith(b"read_bytes"):
                                okunan = int(s.split()[1])
                            elif s.startswith(b"write_bytes"):
                                yazilan = int(s.split()[1])
                except (OSError, ValueError):
                    c["io"] = False
            o = onceki.get(pid)
            cpu = disk = 0.0
            if o and o[0] == bas:
                if cpu_toplam > 0:
                    cpu = max(0.0, (cpu_suresi - o[1]) * 100.0 / cpu_toplam)
                if okunan >= 0 and o[2] >= 0 and dt > 0:
                    disk = max(0.0, (okunan - o[2] + yazilan - o[3]) / dt)
            if okunan < 0:
                disk = -1
            yeni_onceki[pid] = (bas, cpu_suresi, okunan, yazilan)
            # Ekran kartı istemcileri: fd listesi yeni işlemde hemen, sonra 5 tikte bir (kademeli) taranır
            gpu = -1
            if c["io"]:
                gpu = 0
                if "drm" not in c or (pid + n) % 5 == 0:
                    c["drm"] = GpuIzleyici.drm_fdleri(pid) or []
                for fd in c["drm"]:
                    d = GpuIzleyici.fdinfo_oku(pid, fd)
                    if d:
                        drm.append((pid, d))
            islemler[pid] = {"pid": pid, "ppid": int(alan[1]), "durum": alan[0].decode(), "nice": int(alan[16]),
                             "is": thr, "baslama": bas, "cpu": round(cpu, 1), "bellek": bellek, "disk": round(disk),
                             "gpu": gpu, "gpuMotor": "", "gpuBellek": 0, "c": c}
        for a in [a for a in onbellek if a not in gorulen]:
            del onbellek[a]
        self._onceki = yeni_onceki
        gpu_islem, kart_motor, kart_bellek = self._gpu.hesapla(drm)
        for pid, g in gpu_islem.items():
            islemler[pid].update(g)
        for pid, (sira, y, motor, b) in self._gpu.nvidia_islemleri().items():
            x = islemler.get(pid)
            if x and y >= x["gpu"]:
                x["gpu"], x["gpuBellek"] = round(y, 1), max(x["gpuBellek"], int(b))
                x["gpuMotor"] = f"GPU {sira} - {motor}" if y > 0 else x["gpuMotor"]
        self._islemler = islemler
        self._uyelik = None

        # Sistem ölçümleri
        perf = {"cpu": self._cpu_bilgisi(cpu_yuzde, cekirdekler, len(islemler), is_parcacigi),
                "bellek": self._bellek_bilgisi(), "diskler": self._disk_bilgisi(dt), "aglar": self._ag_bilgisi(dt),
                "gpular": self._gpu.bilgi(kart_motor, kart_bellek, self._gecmise), "piller": self._pil_bilgisi()}
        perf["ozet"] = {"islem": len(islemler), "isParcacigi": is_parcacigi,
                        "uygulama": len({p["c"]["uyg"] for p in islemler.values() if p["c"]["uyg"]}),
                        "diskEtkin": max([d["etkin"] for d in perf["diskler"]] or [0]),
                        "gpu": max([g["yuzde"] for g in perf["gpular"]] or [0])}
        self._performans = perf
        self.performansDegisti.emit()

        # Seyrek işler
        if n % 2 == 0:
            self._nvidia_oku()
        if n % 5 == 1:
            self._ip_oku()
        if n % 10 == 0:
            self._arayuzleri_bul()
            self._oturumlari_oku()
        if n % 15 == 0:
            self._ag_adlarini_oku()
        if n % 30 == 0:
            self._diskleri_bul()
            self._gpu.kartlari_bul()
            self._gpu_adlarini_oku()
        if n % 120 == 0:
            self._dizini_yenile()
        if self._sayfa == "hizmetler" and n % 5 == 0:
            self.hizmetleriYenile()
        self._yayinla()

    def _cpu_bilgisi(self, yuzde, cekirdekler, islem, is_parcacigi):
        s = self._sabit
        hiz = 0
        if s["frekanslar"]:
            f = [x for x in (_sayi(y, -1) for y in s["frekanslar"]) if x > 0]
            hiz = sum(f) // len(f) // 1000 if f else 0
        else:
            m = re.findall(r"^cpu MHz\s*:\s*([\d.]+)", _oku("/proc/cpuinfo") or "", re.M)
            hiz = int(sum(float(x) for x in m) / len(m)) if m else 0
        try:
            calisma = float((_oku("/proc/uptime") or "0").split()[0])
        except (ValueError, IndexError):
            calisma = 0
        try:
            tanitici = int((_oku("/proc/sys/fs/file-nr") or "0").split()[0])
        except (ValueError, IndexError):
            tanitici = 0
        sicaklik = _sayi(s["sicaklik"], -1000) / 1000 if s["sicaklik"] else -1
        return {"yuzde": round(yuzde, 1), "cekirdekler": cekirdekler, "hiz": hiz, "gecmis": self._gecmise("cpu", yuzde),
                "model": s["model"], "cekirdekSayisi": s["cekirdek"], "mantiksal": s["mantiksal"], "yuva": s["yuva"],
                "enYuksekHiz": s["enYuksekHiz"], "sanallastirma": s["sanallastirma"], "sanalMakine": s["sanalMakine"],
                "onbellek": s["onbellek"], "sicaklik": round(sicaklik, 1), "islem": islem, "isParcacigi": is_parcacigi,
                "tanitici": tanitici, "calisma": int(calisma)}

    def _pil_bilgisi(self):
        """Dizüstü pilleri (/sys/class/power_supply): düzey, durum, anlık güç, kalan süre, sağlık, döngü (macOS Enerji)."""
        kok, l = "/sys/class/power_supply", []
        try:
            adlar = sorted(os.listdir(kok))
        except OSError:
            return l

        def oku(ad, alan, sayi=True):
            try:
                with open(os.path.join(kok, ad, alan)) as f:
                    v = f.read().strip()
                return int(v) if sayi else v
            except (OSError, ValueError):
                return -1 if sayi else ""
        for ad in adlar:
            if oku(ad, "type", False) != "Battery" or oku(ad, "scope", False) == "Device":   # fare/klavye pilleri değil
                continue
            duzey = oku(ad, "capacity")
            durum = oku(ad, "status", False)
            v = oku(ad, "voltage_now")
            guc = oku(ad, "power_now")
            if guc < 0 and oku(ad, "current_now") >= 0 and v > 0:
                guc = oku(ad, "current_now") * v // 1_000_000
            simdi, dolu, tasarim = oku(ad, "energy_now"), oku(ad, "energy_full"), oku(ad, "energy_full_design")
            if dolu < 0:   # bazı piller mAh bildirir
                simdi, dolu, tasarim = oku(ad, "charge_now"), oku(ad, "charge_full"), oku(ad, "charge_full_design")
                if guc > 0 and v > 0:
                    guc_a = guc * 1_000_000 // v
                else:
                    guc_a = -1
            else:
                guc_a = guc
            kalan = -1
            if guc_a > 0 and simdi >= 0:
                if durum == "Discharging":
                    kalan = int(simdi / guc_a * 3600)
                elif durum == "Charging" and dolu > simdi:
                    kalan = int((dolu - simdi) / guc_a * 3600)
            watt = round(guc / 1_000_000, 1) if guc > 0 else 0.0
            l.append({"ad": ad, "yuzde": duzey, "durum": {"Charging": "Şarj oluyor", "Discharging": "Pil kullanılıyor", "Full": "Dolu",
                                                          "Not charging": "Şarj edilmiyor (prize takılı)"}.get(durum, "Bilinmiyor"),
                      "sarj": durum in ("Charging", "Full", "Not charging"), "guc": watt, "kalan": kalan,
                      "saglik": round(dolu * 100 / tasarim) if dolu > 0 and tasarim > 0 else -1,
                      "dongu": oku(ad, "cycle_count"), "uretici": oku(ad, "manufacturer", False), "model": oku(ad, "model_name", False),
                      "teknoloji": oku(ad, "technology", False),
                      "gecmis": self._gecmise("pil:" + ad, max(0, duzey)), "gucGecmis": self._gecmise("pil:" + ad + ":w", watt)})
        return l

    def _bellek_bilgisi(self):
        m = {}
        for s in (_oku("/proc/meminfo") or "").splitlines():
            p = s.split()
            if len(p) >= 2:
                try:
                    m[p[0].rstrip(":")] = int(p[1]) * 1024
                except ValueError:
                    pass
        toplam = m.get("MemTotal", 0)
        kullanilabilir = m.get("MemAvailable", m.get("MemFree", 0))
        kullanilan = max(0, toplam - kullanilabilir)
        bos = m.get("MemFree", 0)
        yuzde = 100.0 * kullanilan / toplam if toplam else 0
        takas_t = m.get("SwapTotal", 0)
        takas_k = max(0, takas_t - m.get("SwapFree", 0))
        return {"toplam": toplam, "kullanilan": kullanilan, "kullanilabilir": kullanilabilir, "bos": bos,
                "geriKazanilir": max(0, kullanilabilir - bos), "onbellek": m.get("Cached", 0) + m.get("SReclaimable", 0),
                "arabellek": m.get("Buffers", 0), "paylasilan": m.get("Shmem", 0), "kirli": m.get("Dirty", 0),
                "takasToplam": takas_t, "takasKullanilan": takas_k, "yuzde": round(yuzde, 1),
                "gecmis": self._gecmise("bellek", yuzde)}

    def _disk_bilgisi(self, dt):
        istatistik = {}
        for s in (_oku("/proc/diskstats") or "").splitlines():
            p = s.split()
            if len(p) >= 13:
                istatistik[p[2]] = (int(p[5]), int(p[9]), int(p[12]))
        sonuc = []
        for i, d in enumerate(self._diskler):
            st = istatistik.get(d["ad"])
            o = self._onceki_disk.get(d["ad"])
            oku = yaz = etkin = 0.0
            if st and o and dt > 0:
                oku = max(0, st[0] - o[0]) * 512 / dt
                yaz = max(0, st[1] - o[1]) * 512 / dt
                etkin = min(100.0, max(0, st[2] - o[2]) / (dt * 10))
            if st:
                self._onceki_disk[d["ad"]] = st
            k = "disk:" + d["ad"]
            sonuc.append(dict(d, sira=i, oku=round(oku), yaz=round(yaz), etkin=round(etkin, 1),
                              gecmis=self._gecmise(k, etkin), okuGecmis=self._gecmise(k + ":o", oku),
                              yazGecmis=self._gecmise(k + ":y", yaz)))
        return sonuc

    def _ag_bilgisi(self, dt):
        sayac = {}
        for s in (_oku("/proc/net/dev") or "").splitlines()[2:]:
            ad, _, geri = s.partition(":")
            p = geri.split()
            if len(p) >= 9:
                sayac[ad.strip()] = (int(p[0]), int(p[8]))
        sonuc = []
        for a in self._aglar:
            st = sayac.get(a["ad"])
            o = self._onceki_ag.get(a["ad"])
            al = gonder = 0.0
            if st and o and dt > 0:
                al = max(0, st[0] - o[0]) / dt
                gonder = max(0, st[1] - o[1]) / dt
            if st:
                self._onceki_ag[a["ad"]] = st
            ip = self._ip.get(a["ad"], {})
            k = "ag:" + a["ad"]
            sonuc.append(dict(a, al=round(al), gonder=round(gonder), baglanti=self._ag_adlari.get(a["ad"], ""),
                              ipv4=ip.get("ipv4", ""), ipv6=ip.get("ipv6", ""),
                              alGecmis=self._gecmise(k + ":a", al), gonderGecmis=self._gecmise(k + ":g", gonder)))
        return sonuc

    # ── Modelleri doldurma ─────────────────────────────────────
    def _sirala(self, satirlar, tablo):
        alan, azalan = self._siralama.get(tablo, ["ad", False])
        if alan in SAYISAL:
            satirlar.sort(key=lambda v: (v.get(alan) if isinstance(v.get(alan), (int, float)) else -1), reverse=azalan)
        else:
            satirlar.sort(key=lambda v: _kucuk(str(v.get(alan, ""))), reverse=azalan)
        return satirlar

    def _uygulama_uyeligi(self):
        """pid → uygulama kimliği. Uygulamanın kök sürecinin tüm alt süreçleri (başka bir uygulama başlamadıkça) ona aittir."""
        if self._uyelik is not None:
            return self._uyelik
        p = self._islemler
        cocuklar = {}
        for pid, x in p.items():
            cocuklar.setdefault(x["ppid"], []).append(pid)
        uyelik = {}
        for pid, x in p.items():
            u = x["c"]["uyg"]
            if not u:
                continue
            ata, kok = p.get(x["ppid"]), True
            sinir = 0
            while ata and sinir < 64:
                if ata["c"]["uyg"] == u:
                    kok = False
                    break
                ata = p.get(ata["ppid"])
                sinir += 1
            if not kok:
                continue
            yigin = [pid]
            while yigin:
                q = yigin.pop()
                if q in uyelik:
                    continue
                uyelik[q] = u
                for c in cocuklar.get(q, ()):
                    cu = p[c]["c"]["uyg"]
                    if not cu or cu == u:
                        yigin.append(c)
        self._uyelik = uyelik
        return uyelik

    _simge_onbellek = {}

    @classmethod
    def _gercek_simge(cls, ad):
        """Simge temada/diskte gerçekten varsa adı, yoksa "" döner (arayüz o zaman harfli renkli kare çizer).
        Böylece genel "application-x-executable" yedeği ya da simge teması olmayan ortam (Windows önizleme) boş kare göstermez."""
        if not ad:
            return ""
        v = cls._simge_onbellek.get(ad)
        if v is None:
            if ad.startswith("/") or (len(ad) > 2 and ad[1] == ":"):
                v = os.path.isfile(ad)
            else:
                v = QIcon.hasThemeIcon(ad) or QIcon.hasThemeIcon(ad.lower())
            if len(cls._simge_onbellek) > 2000:
                cls._simge_onbellek.clear()
            cls._simge_onbellek[ad] = v
        return ad if v else ""

    def _islem_verisi(self, x, derinlik=0, simge=""):
        c = x["c"]
        return {"tur": "islem", "ad": c["ad"], "pid": x["pid"], "pids": [x["pid"]], "cpu": x["cpu"], "bellek": x["bellek"],
                "disk": x["disk"], "simge": self._gercek_simge(simge or c["simge"]), "uyg": c["uyg"], "derinlik": derinlik, "cocukVar": False, "acik": False,
                "uid": c["uid"], "kullanici": c["kullanici"], "durum": DURUMLAR.get(x["durum"], x["durum"]),
                "komut": c["komut"], "sayi": 1, "nice": x["nice"], "gpu": x["gpu"], "gpuMotor": x["gpuMotor"],
                "gpuBellek": x["gpuBellek"]}

    @staticmethod
    def _gpu_toplam(uyeler):
        """Grup GPU'su: okunabilen üyelerin toplamı (en çok %100); hiçbiri okunamıyorsa -1."""
        degerler = [x["gpu"] for x in uyeler if x["gpu"] >= 0]
        return round(min(100.0, sum(degerler)), 1) if degerler else -1

    @staticmethod
    def _gpu_motoru(uyeler):
        en = max(uyeler, key=lambda x: x["gpu"])
        return en["gpuMotor"] if en["gpu"] > 0 else ""

    def _eslesir(self, f, *metinler):
        return any(f in _kucuk(m) for m in metinler if m)

    def _islem_satirlari(self):
        uyelik = self._uygulama_uyeligi()
        f = _kucuk(self._filtre.strip())
        gruplar, arka_plan, sistem = {}, [], []
        for pid, x in self._islemler.items():
            u = uyelik.get(pid)
            if u:
                gruplar.setdefault(u, []).append(x)
            elif x["c"]["uid"] == self._uid:
                arka_plan.append(x)
            else:
                sistem.append(x)
        uyg_satirlari = []
        kimlikler = self._dizin["kimlik"] if self._dizin else {}
        for u, uyeler in gruplar.items():
            bilgi = kimlikler.get(u, {})
            ad = bilgi.get("ad") or uyeler[0]["c"]["ad"]
            simge = self._gercek_simge(bilgi.get("simge") or u)
            if f and not self._eslesir(f, ad, u):
                uyeler = [x for x in uyeler if self._eslesir(f, x["c"]["ad"], str(x["pid"]), x["c"]["komut"])]
                if not uyeler:
                    continue
            kok = min(uyeler, key=lambda x: x["baslama"])
            k = "u:" + u
            uyg_satirlari.append((k, {"tur": "uyg", "ad": ad, "simge": simge, "uyg": u, "pid": kok["pid"],
                                      "pids": [x["pid"] for x in uyeler], "cpu": round(sum(x["cpu"] for x in uyeler), 1),
                                      "bellek": sum(x["bellek"] for x in uyeler), "disk": sum(max(0, x["disk"]) for x in uyeler),
                                      "gpu": self._gpu_toplam(uyeler), "gpuMotor": self._gpu_motoru(uyeler),
                                      "derinlik": 0, "cocukVar": len(uyeler) > 1, "acik": k in self._acik or bool(f),
                                      "uid": self._uid, "kullanici": kok["c"]["kullanici"], "sayi": len(uyeler),
                                      "komut": kok["c"]["komut"], "durum": ""}, uyeler))
        self._sirala_ciftler(uyg_satirlari, "islem")
        satirlar = []

        def bolum(anahtar, baslik, ogeler):
            if not ogeler and f:
                return
            acik = anahtar not in self._kapali
            satirlar.append((anahtar, {"tur": "baslik", "ad": baslik, "sayi": len(ogeler), "acik": acik, "pids": [],
                                       "derinlik": 0, "cocukVar": True}))
            return acik

        if bolum("b:uyg", "Uygulamalar", uyg_satirlari):
            for k, v, uyeler in uyg_satirlari:
                satirlar.append((k, v))
                if v["acik"] and len(uyeler) > 1:
                    alt = self._sirala([self._islem_verisi(x, 1, v["simge"]) for x in uyeler], "islem")
                    satirlar += [("p:%d" % a["pid"], a) for a in alt]
        for anahtar, baslik, liste in (("b:arka", "Arka plan işlemleri", arka_plan), ("b:sistem", "Sistem işlemleri", sistem)):
            ogeler = [self._islem_verisi(x) for x in liste
                      if not f or self._eslesir(f, x["c"]["ad"], str(x["pid"]), x["c"]["komut"])]
            if bolum(anahtar, baslik, ogeler):
                satirlar += [("p:%d" % a["pid"], a) for a in self._sirala(ogeler, "islem")]
        return satirlar

    def _sirala_ciftler(self, ciftler, tablo):
        alan, azalan = self._siralama.get(tablo, ["ad", False])
        if alan in SAYISAL:
            ciftler.sort(key=lambda c: c[1].get(alan, 0) or 0, reverse=azalan)
        else:
            ciftler.sort(key=lambda c: _kucuk(str(c[1].get(alan, ""))), reverse=azalan)

    def _ayrinti_satirlari(self):
        uyelik = self._uygulama_uyeligi()
        kimlikler = self._dizin["kimlik"] if self._dizin else {}
        f = _kucuk(self._filtre.strip())
        liste = []
        for pid, x in self._islemler.items():
            c = x["c"]
            if f and not self._eslesir(f, c["ad"], str(pid), c["komut"], c["kullanici"]):
                continue
            u = uyelik.get(pid)
            liste.append(self._islem_verisi(x, 0, kimlikler.get(u, {}).get("simge", "") if u else ""))
        return [("p:%d" % v["pid"], v) for v in self._sirala(liste, "ayrinti")]

    def _kullanici_satirlari(self):
        oturumlar = self._oturumlar
        if oturumlar is None:
            oturumlar = [{"id": "", "uid": self._uid, "ad": _kullanici_adi(self._uid)[0], "tur": "", "durum": "active",
                          "tty": "", "koltuk": "", "uzak": False, "uzakMakine": "", "etkin": True}]
        kullanicilar = {}
        for o in oturumlar:
            kullanicilar.setdefault(o["uid"], []).append(o)
        sureler = {}
        for x in self._islemler.values():
            sureler.setdefault(x["c"]["uid"], []).append(x)
        durum_adi = {"active": "Etkin", "online": "Bağlı", "closing": "Kapanıyor", "opening": "Açılıyor"}
        tur_adi = {"wayland": "Wayland", "x11": "X11", "tty": "Konsol", "mir": "Mir", "unspecified": ""}
        ciftler = []
        for uid, os_ in kullanicilar.items():
            ad, tam, _ = _kullanici_adi(uid)
            uyeler = sureler.get(uid, [])
            etkin = any(o["etkin"] for o in os_)
            parca = []
            for o in os_:
                t = tur_adi.get(o["tur"], o["tur"])
                yer = o["uzakMakine"] if o["uzak"] else (o["tty"] or o["koltuk"])
                parca.append(" · ".join(x for x in (t, yer) if x))
            k = "u:%d" % uid
            ciftler.append((k, {"tur": "kullanici", "ad": ad, "tamAd": tam, "uid": uid, "simge": "",
                                "durum": durum_adi.get("active" if etkin else os_[0]["durum"], os_[0]["durum"]),
                                "oturum": ", ".join(x for x in parca if x) or "—",
                                "oturumlar": [o["id"] for o in os_], "cpu": round(sum(x["cpu"] for x in uyeler), 1),
                                "bellek": sum(x["bellek"] for x in uyeler), "disk": sum(max(0, x["disk"]) for x in uyeler),
                                "gpu": self._gpu_toplam(uyeler), "sayi": len(uyeler), "pids": [], "derinlik": 0, "cocukVar": bool(uyeler),
                                "acik": k in self._acik, "ben": uid == self._uid}, uyeler))
        self._sirala_ciftler(ciftler, "kullanici")
        satirlar = []
        for k, v, uyeler in ciftler:
            satirlar.append((k, v))
            if v["acik"]:
                alt = self._sirala([self._islem_verisi(x, 1) for x in uyeler], "kullanici")[:300]
                satirlar += [("p:%d" % a["pid"], a) for a in alt]
        return satirlar

    def _hizmet_satirlari(self):
        kullanici = self._hizmet_kullanici
        pidler = {}
        for pid, x in self._islemler.items():
            c = x["c"]
            if c["birim"] and c["kullaniciBirimi"] == kullanici and (not kullanici or c["uid"] == self._uid):
                if c["birim"] not in pidler or pid < pidler[c["birim"]]:
                    pidler[c["birim"]] = pid
        f = _kucuk(self._filtre.strip())
        liste = []
        for h in self._hizmetler[kullanici]:
            if f and not self._eslesir(f, h["ad"], h["aciklama"]):
                continue
            liste.append(dict(h, pid=pidler.get(h["birim"], 0) if h["etkinlik"] == "active" else 0))
        return [(v["birim"], v) for v in self._sirala(liste, "hizmet")]

    def _baslangic_satirlari(self):
        f = _kucuk(self._filtre.strip())
        liste = [b for b in self._baslangic if not f or self._eslesir(f, b["ad"], b["komut"], b["aciklama"])]
        return [(v["kimlik"], v) for v in self._sirala(liste, "baslangic")]

    def _yayinla(self):
        s = self._sayfa
        if s == "islemler":
            self._m_islem.guncelle(self._islem_satirlari())
        elif s == "ayrintilar":
            self._m_ayrinti.guncelle(self._ayrinti_satirlari())
        elif s == "kullanicilar":
            self._m_kullanici.guncelle(self._kullanici_satirlari())
        elif s == "hizmetler":
            self._m_hizmet.guncelle(self._hizmet_satirlari())
        elif s == "baslangic":
            self._m_baslangic.guncelle(self._baslangic_satirlari())

    # ── İşlem eylemleri ────────────────────────────────────────
    def _hedefler(self, pidler):
        sonuc = []
        for p in pidler:
            try:
                p = int(p)
            except (TypeError, ValueError):
                continue
            if p > 2 and p not in [x for x, _ in sonuc]:
                sonuc.append((p, self._islemler.get(p, {}).get("baslama")))
        return sonuc

    def _canli(self, pid, bas):
        ham = None
        try:
            with open(f"/proc/{pid}/stat", "rb") as f:
                ham = f.read()
        except OSError:
            return False
        alan = ham[ham.rfind(b")") + 2:].split()
        return len(alan) > 19 and (bas is None or int(alan[19]) == bas) and alan[0] != b"Z"

    def _oldur(self, pidler, zorla):
        reddedilen, gonderilen = [], []
        for pid, bas in self._hedefler(pidler):
            try:
                os.kill(pid, signal.SIGKILL if zorla else signal.SIGTERM)
                gonderilen.append((pid, bas))
            except ProcessLookupError:
                pass
            except PermissionError:
                reddedilen.append(pid)
        if gonderilen and not zorla:
            QTimer.singleShot(3000, lambda: self._zorla_bitir(gonderilen))
        if reddedilen:
            self.yetkiGerekli.emit(reddedilen, zorla)

    def _zorla_bitir(self, hedefler):
        for pid, bas in hedefler:
            if self._canli(pid, bas):
                try:
                    os.kill(pid, signal.SIGKILL)
                except OSError:
                    pass

    @Slot("QVariantList")
    def sonlandir(self, pidler):
        """SIGTERM; 3 sn sonra hâlâ çalışıyorsa SIGKILL."""
        self._oldur(pidler, False)

    @Slot("QVariantList")
    def zorlaSonlandir(self, pidler):
        self._oldur(pidler, True)

    @Slot(int)
    def agaciSonlandir(self, pid):
        cocuklar = {}
        for p, x in self._islemler.items():
            cocuklar.setdefault(x["ppid"], []).append(p)
        hepsi, yigin = [], [int(pid)]
        while yigin:
            q = yigin.pop()
            hepsi.append(q)
            yigin += cocuklar.get(q, [])
        self._oldur(list(reversed(hepsi)), False)

    @Slot("QVariantList", bool)
    def yetkiliSonlandir(self, pidler, zorla):
        hedef = " ".join(str(p) for p, _ in self._hedefler(pidler))
        if not hedef:
            return
        betik = f"kill -KILL {hedef} 2>/dev/null; true" if zorla else \
            f"kill -TERM {hedef} 2>/dev/null; sleep 3; kill -KILL {hedef} 2>/dev/null; true"

        def is_():
            return calistir(yetkili(["sh", "-c", betik]), zaman=120)

        def bitti(r):
            if r and r[0] not in (0, 126):
                self.islemSonucu.emit(False, "İşlem sonlandırılamadı", (r[1] or "").strip()[-300:])
        arka(is_, bitti)

    @Slot("QVariantList", bool)
    def askiyaAl(self, pidler, durdur):
        reddedilen = []
        for pid, _ in self._hedefler(pidler):
            try:
                os.kill(pid, signal.SIGSTOP if durdur else signal.SIGCONT)
            except PermissionError:
                reddedilen.append(pid)
            except ProcessLookupError:
                pass
        if reddedilen:
            self.islemSonucu.emit(False, "Erişim reddedildi", "Bu işlem başka bir kullanıcıya ait.")

    @Slot(int, int)
    def oncelikAyarla(self, pid, deger):
        try:
            os.setpriority(os.PRIO_PROCESS, int(pid), int(deger))
            return
        except ProcessLookupError:
            return
        except PermissionError:
            pass

        def bitti(r):
            if r and r[0] not in (0, 126):
                self.islemSonucu.emit(False, "Öncelik değiştirilemedi", (r[1] or "").strip()[-300:])
        arka(lambda: calistir(yetkili(["renice", "-n", str(int(deger)), "-p", str(int(pid))]), zaman=120), bitti)

    @Slot(int, result=str)
    def konum(self, pid):
        x = self._islemler.get(int(pid))
        if x and x["c"]["exe"]:
            return x["c"]["exe"]
        if x:
            ilk = x["c"]["komut"].split(" ")[0]
            return ilk if ilk.startswith("/") else (shutil.which(ilk) or "")
        return ""

    @Slot(int, result="QVariantMap")
    def ozellikler(self, pid):
        pid = int(pid)
        x = self._islemler.get(pid)
        if not x:
            return {}
        c = x["c"]
        durum = {}
        for s in (_oku(f"/proc/{pid}/status") or "").splitlines():
            k, _, v = s.partition(":")
            durum[k] = v.strip()
        try:
            cwd = os.readlink(f"/proc/{pid}/cwd")
        except OSError:
            cwd = ""
        btime = re.search(r"^btime\s+(\d+)", _oku("/proc/stat") or "", re.M)
        baslama = ""
        if btime:
            baslama = time.strftime("%d.%m.%Y %H:%M:%S", time.localtime(int(btime.group(1)) + x["baslama"] / SAAT))
        ust = self._islemler.get(x["ppid"])
        return {"ad": c["ad"], "pid": pid, "ppid": x["ppid"], "ustAd": ust["c"]["ad"] if ust else "",
                "kullanici": c["kullanici"], "durum": DURUMLAR.get(x["durum"], x["durum"]), "nice": x["nice"],
                "is": x["is"], "exe": c["exe"], "cwd": cwd, "komut": c["komut"], "baslama": baslama,
                "birim": c["birim"], "uyg": c["uyg"], "simge": self._gercek_simge(c["simge"]), "rss": durum.get("VmRSS", ""), "sanal": durum.get("VmSize", ""),
                "takas": durum.get("VmSwap", ""), "bellek": x["bellek"], "cpu": x["cpu"], "gpu": x["gpu"],
                "gpuMotor": x["gpuMotor"], "gpuBellek": x["gpuBellek"]}

    @Slot(str)
    def yeniGorev(self, komut):
        komut = komut.strip()
        if not komut:
            return
        try:
            parcalar = shlex.split(komut)
        except ValueError:
            self.islemSonucu.emit(False, "Komut anlaşılamadı", "Tırnak işaretlerini denetleyin.")
            return
        u = (self._dizin or {}).get("kimlik", {}).get(komut[:-8] if komut.endswith(".desktop") else komut)
        if u:
            baslat_arka(["gio", "launch", u["yol"]] if shutil.which("gio") else araclar.exec_ayikla(u["exec"]))
            return
        if not (shutil.which(parcalar[0]) or (os.path.isfile(parcalar[0]) and os.access(parcalar[0], os.X_OK))):
            self.islemSonucu.emit(False, f"“{parcalar[0]}” bulunamadı", "Adı doğru yazdığınızdan emin olun ve yeniden deneyin.")
            return
        baslat_arka(parcalar)

    @Slot(int)
    def oturumuKapat(self, uid):
        uid = int(uid)
        komut = ["loginctl", "terminate-user", str(uid)]

        def is_():
            return calistir(komut if uid == self._uid else yetkili(komut), zaman=120)

        def bitti(r):
            if r and r[0] not in (0, 126):
                self.islemSonucu.emit(False, "Oturum kapatılamadı", (r[1] or "").strip()[-300:])
            self._oturumlari_oku()
        arka(is_, bitti)

    # ── Hizmetler (systemd) ────────────────────────────────────
    @Slot(bool)
    def hizmetTuru(self, kullanici):
        if kullanici != self._hizmet_kullanici:
            self._hizmet_kullanici = kullanici
            self.hizmetDegisti.emit()
            self._yayinla()
            self.hizmetleriYenile()

    @Slot()
    def hizmetleriYenile(self):
        if self._hizmet_yukleniyor:
            return
        kullanici = self._hizmet_kullanici
        self._hizmet_yukleniyor = True
        self.hizmetDegisti.emit()

        def is_():
            on = ["systemctl"] + (["--user"] if kullanici else [])
            birimler = []
            k, c = calistir(on + ["list-units", "--type=service", "--all", "--output=json", "--no-pager"], zaman=20)
            try:
                birimler = json.loads(c) if k == 0 else None
            except ValueError:
                birimler = None
            if birimler is None:
                birimler = []
                k, c = calistir(on + ["list-units", "--type=service", "--all", "--no-legend", "--plain", "--no-pager"], zaman=20)
                for s in c.splitlines():
                    p = s.lstrip("●* ").split(None, 4)
                    if len(p) >= 4:
                        birimler.append({"unit": p[0], "load": p[1], "active": p[2], "sub": p[3],
                                         "description": p[4] if len(p) > 4 else ""})
            dosyalar = {}
            k, c = calistir(on + ["list-unit-files", "--type=service", "--output=json", "--no-pager"], zaman=20)
            try:
                for d in json.loads(c) if k == 0 else []:
                    dosyalar[d.get("unit_file", "")] = d.get("state", "")
            except ValueError:
                k, c = calistir(on + ["list-unit-files", "--type=service", "--no-legend", "--no-pager"], zaman=20)
                for s in c.splitlines():
                    p = s.split()
                    if len(p) >= 2:
                        dosyalar[p[0]] = p[1]
            return birimler, dosyalar

        def bitti(r):
            self._hizmet_yukleniyor = False
            if r:
                self._hizmetler[kullanici] = self._hizmet_listesi(*r)
            self.hizmetDegisti.emit()
            if self._sayfa == "hizmetler":
                self._yayinla()
        arka(is_, bitti)

    def _hizmet_listesi(self, birimler, dosyalar):
        durum_adi = {"active": "Çalışıyor", "inactive": "Durduruldu", "failed": "Başarısız", "activating": "Başlatılıyor",
                     "deactivating": "Durduruluyor", "reloading": "Yenileniyor"}
        baslangic_adi = {"enabled": "Otomatik", "enabled-runtime": "Otomatik", "disabled": "El ile", "static": "Statik",
                         "indirect": "Dolaylı", "masked": "Maskelenmiş", "generated": "Üretilmiş", "alias": "Takma ad",
                         "linked": "Bağlı", "transient": "Geçici"}
        sonuc, gorulen = [], set()
        for b in birimler:
            birim = b.get("unit", "")
            if not birim.endswith(".service") or b.get("load") == "not-found":
                continue
            gorulen.add(birim)
            dosya = dosyalar.get(birim)
            if dosya is None and "@" in birim:
                dosya = dosyalar.get(re.sub(r"@.*\.service$", "@.service", birim))
            etkinlik = b.get("active", "")
            sonuc.append({"tur": "hizmet", "birim": birim, "ad": birim[:-8], "aciklama": b.get("description", ""),
                          "etkinlik": etkinlik, "alt": b.get("sub", ""), "durum": durum_adi.get(etkinlik, etkinlik),
                          "baslangic": baslangic_adi.get(dosya or "", dosya or "—"), "baslangicHam": dosya or "",
                          "pids": [], "derinlik": 0, "cocukVar": False})
        for birim, durum in dosyalar.items():
            if birim in gorulen or "@." in birim or not birim.endswith(".service"):
                continue
            sonuc.append({"tur": "hizmet", "birim": birim, "ad": birim[:-8], "aciklama": "", "etkinlik": "inactive",
                          "alt": "dead", "durum": "Durduruldu", "baslangic": baslangic_adi.get(durum, durum),
                          "baslangicHam": durum, "pids": [], "derinlik": 0, "cocukVar": False})
        return sonuc

    @Slot(str, str)
    def hizmetIslem(self, birim, islem):
        fiil = {"baslat": "start", "durdur": "stop", "yeniden": "restart", "etkinlestir": "enable",
                "devreDisi": "disable"}.get(islem)
        if not fiil or not re.match(r"^[\w@.:\\-]+$", birim):
            return
        kullanici = self._hizmet_kullanici
        komut = ["systemctl"] + (["--user"] if kullanici else []) + [fiil, birim]

        def is_():
            return calistir(komut if kullanici else yetkili(komut), zaman=120)

        def bitti(r):
            if r and r[0] not in (0, 126):
                basliklar = {"start": "Hizmet başlatılamadı", "stop": "Hizmet durdurulamadı", "restart": "Hizmet yeniden başlatılamadı",
                             "enable": "Hizmet etkinleştirilemedi", "disable": "Hizmet devre dışı bırakılamadı"}
                self.islemSonucu.emit(False, basliklar[fiil], (r[1] or "").strip()[-400:])
            self.hizmetleriYenile()
        arka(is_, bitti)

    # ── Başlangıç (XDG autostart) ──────────────────────────────
    def _otomatik_dizinleri(self):
        ev = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "autostart")
        sistem = [os.path.join(d, "autostart") for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":") if d]
        return ev, sistem

    @Slot()
    def baslangicYenile(self):
        self._baslangic_oku()

    def _baslangic_oku(self):
        ev, sistemler = self._otomatik_dizinleri()
        masaustleri = set(x for x in (os.environ.get("XDG_CURRENT_DESKTOP") or "").split(":") if x)
        kayit = {}
        for d in reversed(sistemler):
            for yol in glob.glob(os.path.join(d, "*.desktop")):
                kayit.setdefault(os.path.basename(yol), {})["sistem"] = yol
        for yol in glob.glob(os.path.join(ev, "*.desktop")):
            kayit.setdefault(os.path.basename(yol), {})["kullanici"] = yol
        liste = []
        for dosya, yollar in kayit.items():
            yol = yollar.get("kullanici") or yollar.get("sistem")
            c = configparser.RawConfigParser(strict=False, interpolation=None)
            c.optionxform = str
            try:
                c.read(yol, encoding="utf-8")
            except (configparser.Error, UnicodeDecodeError, OSError):
                continue
            if "Desktop Entry" not in c:
                continue
            b = c["Desktop Entry"]
            if b.get("Type", "Application") != "Application":
                continue
            etkin = b.get("Hidden", "false").lower() != "true" and b.get("X-GNOME-Autostart-enabled", "true").lower() != "false"
            only = [x for x in b.get("OnlyShowIn", "").split(";") if x]
            notin = [x for x in b.get("NotShowIn", "").split(";") if x]
            disi = bool(masaustleri) and ((only and not masaustleri & set(only)) or bool(masaustleri & set(notin)))
            kimlik = dosya[:-8]
            liste.append({"tur": "baslangic", "kimlik": kimlik, "ad": araclar._yerel(b, "Name") or kimlik,
                          "aciklama": araclar._yerel(b, "Comment"), "simge": self._gercek_simge(b.get("Icon", "")),
                          "komut": b.get("Exec", ""), "etkin": etkin, "masaustuDisi": disi,
                          "durum": ("Etkin" if etkin else "Devre dışı") if not disi else "Bu masaüstünde çalışmaz",
                          "konum": "Kullanıcı" if "sistem" not in yollar else "Sistem", "yol": yol,
                          "ozel": "kullanici" in yollar and "sistem" in yollar, "kaldirilir": "sistem" not in yollar,
                          "pids": [], "derinlik": 0, "cocukVar": False})
        self._baslangic = liste
        if self._sayfa == "baslangic":
            self._yayinla()

    @Slot(str, bool)
    def baslangicAyarla(self, kimlik, etkin):
        ev, sistemler = self._otomatik_dizinleri()
        hedef = os.path.join(ev, kimlik + ".desktop")
        try:
            if not os.path.exists(hedef):
                kaynak = next((os.path.join(d, kimlik + ".desktop") for d in sistemler
                               if os.path.exists(os.path.join(d, kimlik + ".desktop"))), None)
                if not kaynak:
                    return
                os.makedirs(ev, exist_ok=True)
                shutil.copyfile(kaynak, hedef)
            degerler = {"Hidden": "false" if etkin else "true"}
            with open(hedef, encoding="utf-8", errors="replace") as f:
                if "X-GNOME-Autostart-enabled" in f.read() or etkin:
                    degerler["X-GNOME-Autostart-enabled"] = "true" if etkin else "false"
            _anahtar_yaz(hedef, degerler)
        except OSError as e:
            self.islemSonucu.emit(False, "Başlangıç ayarı değiştirilemedi", str(e))
        self._baslangic_oku()

    @Slot(str)
    def baslangicKaldir(self, kimlik):
        ev, sistemler = self._otomatik_dizinleri()
        yol = os.path.join(ev, kimlik + ".desktop")
        try:
            if os.path.exists(yol):
                os.remove(yol)
        except OSError as e:
            self.islemSonucu.emit(False, "Öğe kaldırılamadı", str(e))
        self._baslangic_oku()
