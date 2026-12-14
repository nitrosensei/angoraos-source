"""AngoraOS Kurtarma araçları arka ucu. QML'de 'Kurtarma'.
Kök gerektiren her iş /usr/lib/angora/angora-kurtarma-arac ile yapılır (canlı ortamda sudo -n)."""
import json
import os
import shutil
import subprocess
from .servis import arka
import urllib.request

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess

ARAC = "/usr/lib/angora/angora-kurtarma-arac"
YARDIM = "https://angora.org.tr/yardim"


def _sayi(d):
    """QML'e giden büyük tamsayılar (bayt) int32'ye sığmaz: gerçek sayı olarak gönderilir."""
    if isinstance(d, bool):
        return d
    if isinstance(d, int):
        return float(d)
    if isinstance(d, dict):
        return {k: _sayi(v) for k, v in d.items()}
    if isinstance(d, list):
        return [_sayi(v) for v in d]
    return d


class KurtarmaArka(QObject):
    # komut, yüzde, hız (bayt/sn), kalan (sn), metin
    ilerleme = Signal(str, int, float, int, str)
    bitti = Signal(str, "QVariantMap")
    yardimDegisti = Signal()
    agDurumuHazir = Signal("QVariantMap")

    def __init__(self):
        super().__init__()
        self._surecler = {}
        self._yardim = False
        try:
            kurtarma = "angora.kurtarma" in open("/proc/cmdline").read()
        except OSError:
            kurtarma = False
        if kurtarma:
            arka(self._yardim_bak, self._yardim_yaz)

    def _yardim_bak(self):
        try:
            r = urllib.request.urlopen(urllib.request.Request(YARDIM, method="HEAD"), timeout=8)
            var = 200 <= r.status < 400
        except Exception:  # noqa: BLE001
            var = False
        return var

    def _yardim_yaz(self, var):
        """Çevrimiçi Yardım satırı yalnız sayfa gerçekten açılıyorsa görünür."""
        if bool(var) != self._yardim:
            self._yardim = bool(var)
            self.yardimDegisti.emit()

    def _surum(self):
        """Bu kurtarma ortamının (yüklenecek) AngoraOS sürümü: "0.5 (Mark5)"."""
        try:
            for s in open("/etc/os-release", encoding="utf-8"):
                if s.startswith("VERSION="):
                    return s.split("=", 1)[1].strip().strip('"')
        except OSError:
            pass
        return ""
    calisanSurum = Property(str, _surum, constant=True)

    def _boyut(self):
        """Yüklenecek sistemin diskte kaplayacağı yaklaşık alan (sıkıştırılmış görüntünün ~2,5 katı)."""
        try:
            return float(os.path.getsize("/run/live/medium/live/filesystem.squashfs") * 2.5)
        except OSError:
            return 0.0
    kurulumBoyutu = Property(float, _boyut, constant=True)

    yardimVar = Property(bool, lambda s: s._yardim, notify=yardimDegisti)
    yardimAdresi = Property(str, lambda s: YARDIM, constant=True)

    @Slot()
    def yardimYenile(self):
        arka(self._yardim_bak, self._yardim_yaz)

    @Slot(str, "QVariantMap")
    def calistir(self, komut, veri):
        """Aracı çalıştırır; ILERLEME satırları ilerleme(), son JSON bitti(komut, sonuç) olarak gelir."""
        if komut in self._surecler:
            return
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.SeparateChannels)
        cikti = []

        def oku():
            while s.canReadLine():
                satir = bytes(s.readLine()).decode(errors="replace").rstrip("\n")
                if satir.startswith("ILERLEME "):
                    p = satir.split(" ", 4)
                    try:
                        self.ilerleme.emit(komut, int(p[1]), float(p[2]), int(p[3]), p[4] if len(p) > 4 else "")
                    except (ValueError, IndexError):
                        pass
                elif satir and not satir.startswith(("HATA ", "SATIR ")):
                    cikti.append(satir)

        def son(_k, _d):
            oku()
            self._surecler.pop(komut, None)
            try:
                sonuc = json.loads(cikti[-1]) if cikti else {}
            except ValueError:
                sonuc = {}
            if not sonuc:
                hata = bytes(s.readAllStandardError()).decode(errors="replace").strip().splitlines()
                sonuc = {"tamam": False, "hata": "İşlem tamamlanamadı." + (" " + hata[-1] if hata else "")}
            self.bitti.emit(komut, _sayi(sonuc))
            s.deleteLater()
        s.readyReadStandardOutput.connect(oku)
        s.finished.connect(son)
        self._surecler[komut] = s
        sudo = ["sudo", "-n"] if os.geteuid() != 0 and shutil.which("sudo") else []
        if sudo:
            s.start(sudo[0], sudo[1:] + [ARAC, komut])
        else:
            s.start(ARAC, [komut])
        s.write(json.dumps(dict(veri or {})).encode())
        s.closeWriteChannel()

    @Slot(str, result=bool)
    def suruyor(self, komut):
        return komut in self._surecler

    @Slot()
    def agDurumu(self):
        """Ağ Durumu penceresi: bağlantılar, adresler, internete ve AngoraOS sunucusuna erişim."""
        def is_():
            d = {"baglantilar": [], "internet": False, "sunucu": False}
            try:
                c = subprocess.run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device"], capture_output=True,
                                   text=True, timeout=10).stdout
                for s in c.splitlines():
                    p = s.split(":")
                    if len(p) >= 4 and p[1] in ("ethernet", "wifi") and p[0] != "lo":
                        ip = subprocess.run(["nmcli", "-g", "IP4.ADDRESS", "device", "show", p[0]], capture_output=True,
                                            text=True, timeout=10).stdout.strip().split("|")[0]
                        d["baglantilar"].append({"aygit": p[0], "tur": p[1], "bagli": p[2] == "connected",
                                                 "ad": p[3], "adres": ip})
            except (OSError, subprocess.TimeoutExpired):
                pass
            for anahtar, url in (("internet", "https://deb.debian.org/"), ("sunucu", "https://angora.org.tr/")):
                try:
                    urllib.request.urlopen(urllib.request.Request(url, method="HEAD"), timeout=8)
                    d[anahtar] = True
                except Exception:  # noqa: BLE001
                    pass
            return d
        arka(is_, lambda d: self.agDurumuHazir.emit(d or {}))

    @Slot()
    def yardimAc(self):
        subprocess.Popen(["xdg-open", YARDIM], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
