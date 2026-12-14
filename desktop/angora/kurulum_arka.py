"""Kurulum yardımcısı arka ucu. QML'de 'Kurulum'."""
import json
import os
import shutil

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess

from .araclar import calistir
from .dosya import boyut_yazi

KURUCU = "/usr/lib/angora/angora-kur"


class KurulumArka(QObject):
    ilerleme = Signal(int, str)
    bitti = Signal(bool, str)
    disklerHazir = Signal("QVariantList")
    yaninaHazir = Signal(str, "QVariantMap")
    diskIzlencesiKapandi = Signal()

    def __init__(self):
        super().__init__()
        self._surec = None
        self._izlence = None
        self._izlence_saat = None
        self._betik_son = {}
        self._son_hata = ""

    canli = Property(bool, lambda s: os.path.isdir("/run/live/medium"), constant=True)
    efi = Property(bool, lambda s: os.path.isdir("/sys/firmware/efi"), constant=True)

    def _raid(self):
        """Disk denetleyicisi RAID/RST kipinde mi (PCI sınıfı 0104)? Öyleyse diskler listede görünmeyebilir:
        kurulum ekranı BIOS'ta AHCI'ye geçmeyi önerir."""
        k, c = calistir(["lspci", "-n", "-d", "::0104"])
        return k == 0 and bool(c.strip())
    raid = Property(bool, _raid, constant=True)

    def _kurtarma(self):
        """İnternetten kurtarma ile açıldı mı (açılış menüsündeki "AngoraOS Kurtarma" girdisi)?"""
        try:
            with open("/proc/cmdline") as f:
                return any(x.startswith("angora.kurtarma") for x in f.read().split())
        except OSError:
            return False
    kurtarma = Property(bool, _kurtarma, constant=True)

    @Slot()
    def diskleriOku(self):
        k, c = calistir(["lsblk", "-J", "-b", "-p", "-o",
                         "NAME,SIZE,MODEL,TYPE,RM,TRAN,ROTA,VENDOR,FSTYPE,LABEL,PARTLABEL"])
        canli = calistir(["findmnt", "-no", "SOURCE", "/run/live/medium"])[1].strip()
        liste = []
        try:
            for d in json.loads(c).get("blockdevices", []):
                ad = d["name"]
                if d.get("type") != "disk" or any(x in ad for x in ("/loop", "/sr", "/zram", "/ram")):
                    continue
                if canli and canli.startswith(ad):
                    continue
                boyut = int(d.get("size") or 0)
                if boyut < 16e9:
                    continue
                tran = (d.get("tran") or "").lower()
                tur = "NVMe SSD" if tran == "nvme" or "nvme" in ad else "USB disk" if tran == "usb" or d.get("rm") else \
                      "SSD" if not d.get("rota") else "Sabit disk"
                model = " ".join(x for x in ((d.get("vendor") or "").strip(), (d.get("model") or "").strip()) if x) or os.path.basename(ad)
                cocuklar = d.get("children", []) or []
                bolumler = [{"ad": c_.get("name"), "boyut": boyut_yazi(int(c_.get("size") or 0))} for c_ in cocuklar]
                # Kurulu AngoraOS (yeniden yükleme / yedekten geri yükleme için): kurucunun verdiği adlarla tanınır
                angora = any((c_.get("fstype") == "btrfs" and c_.get("label") == "AngoraOS")
                             or (c_.get("fstype") == "crypto_LUKS" and c_.get("partlabel") == "AngoraOS") for c_ in cocuklar)
                sifreli = any(c_.get("fstype") == "crypto_LUKS" and c_.get("partlabel") == "AngoraOS" for c_ in cocuklar) \
                    and not any(c_.get("fstype") == "btrfs" and c_.get("label") == "AngoraOS" for c_ in cocuklar)
                # Yanına kurulabilecek sistem: Windows (NTFS) ya da başka bir Linux (ext4, AngoraOS'un kendisi değil)
                diger = "Windows" if any(c_.get("fstype") == "ntfs" for c_ in cocuklar) else \
                        "Linux" if any(c_.get("fstype") == "ext4" and c_.get("label") not in ("boot", "AngoraOS")
                                       and int(c_.get("size") or 0) >= 30e9 for c_ in cocuklar) else ""
                liste.append({"yol": ad, "model": model, "boyut": boyut, "boyutYazi": boyut_yazi(boyut), "tur": tur,
                              "usb": tran == "usb" or bool(d.get("rm")), "dolu": len(bolumler) > 0, "bolumler": bolumler,
                              "angora": angora, "sifreli": sifreli, "diger": diger})
        except (ValueError, KeyError):
            pass
        self.disklerHazir.emit(liste)

    @Slot(str, result=bool)
    def windowsVar(self, disk):
        """Diskte yanına kurulabilecek bir sistem (Windows ya da Linux) var mı? (Eski ad korunuyor.)"""
        k, c = calistir(["lsblk", "-n", "-b", "-o", "FSTYPE,PARTLABEL,LABEL,SIZE", disk])
        for s in c.splitlines():
            p = s.split()
            if not p:
                continue
            if p[0] == "ntfs" or "Microsoft" in s:
                return True
            if p[0] == "ext4" and "boot" not in p and "AngoraOS" not in p and p[-1].isdigit() and int(p[-1]) >= 30e9:
                return True
        return False

    evHazir = Signal(bool, str)

    @Slot(str, str)
    def evBagla(self, disk, sifre):
        """Yedekten geri yükleme: kurulu sistemin ev klasörleri ~/AngoraOS Diski'ne bağlanır, Yedek açılır.
        Sonuç evHazir(basari, yol | hata) ile gelir."""
        s = QProcess(self)

        def son(_k, _d):
            cikti = bytes(s.readAllStandardOutput()).decode(errors="replace").strip().splitlines()
            s.deleteLater()
            hata = next((x[5:] for x in cikti if x.startswith("HATA ")), "")
            try:
                yol = json.loads(cikti[-1]).get("yol", "") if cikti and not hata else ""
            except ValueError:
                yol = ""
            if yol:
                from .servis import baslat_arka
                baslat_arka(["angora-yedek"])
                self.evHazir.emit(True, yol)
            else:
                self.evHazir.emit(False, hata or "Kurulu sistemin diski açılamadı.")
        s.finished.connect(son)
        s.start("sudo", ["-n", KURUCU, "--ev-bagla"])
        s.write(json.dumps({"disk": disk, "sifre": sifre}).encode())
        s.closeWriteChannel()

    @Slot(str)
    def yaninaBilgi(self, disk):
        """Windows'un yanına kurulabilir mi? Kurucu bilgi kipinde (kök yetkisiyle, hiçbir şeyi değiştirmeden) bakar;
        sonuç yaninaHazir(disk, {uygun, neden | enAz, enCok, oneri, ntfsBoyut}) ile gelir (ntfsresize birkaç saniye sürer)."""
        komut = (["sudo", "-n", KURUCU] if os.path.isdir("/run/live/medium") and shutil.which("sudo") else ["pkexec", KURUCU])
        s = QProcess(self)

        def son(_k, _d):
            try:
                sonuc = json.loads(bytes(s.readAllStandardOutput()).decode(errors="replace").strip().splitlines()[-1])
            except (ValueError, IndexError):
                sonuc = {"uygun": False, "neden": "Disk bilgisi okunamadı."}
            # Bayt değerleri QML'de 2^53'ü aşmaz ama int32'ye sığmaz: gerçek sayı olarak gönder
            self.yaninaHazir.emit(disk, {k: (float(v) if isinstance(v, int) and not isinstance(v, bool) else v)
                                         for k, v in sonuc.items()})
            s.deleteLater()
        s.finished.connect(son)
        s.start(komut[0], komut[1:] + ["--bilgi", disk])

    @Slot("QVariantMap")
    def kur(self, ayar):
        if self._surec:
            return
        komut = ["sudo", "-n", KURUCU] if os.path.isdir("/run/live/medium") and shutil.which("sudo") else ["pkexec", KURUCU]
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.SeparateChannels)
        self._son_hata = ""

        def oku():
            while s.canReadLine():
                satir = bytes(s.readLine()).decode(errors="replace").strip()
                if satir.startswith("ILERLEME "):
                    p = satir.split(" ", 2)
                    self.ilerleme.emit(int(p[1]), p[2] if len(p) > 2 else "")
                elif satir.startswith("HATA "):
                    self._son_hata = satir[5:]

        def son(kod, _d):
            oku()
            hata = bytes(s.readAllStandardError()).decode(errors="replace").strip()
            self._surec = None
            self.bitti.emit(kod == 0, self._son_hata or hata.splitlines()[-1] if (self._son_hata or hata) else "")
        s.readyReadStandardOutput.connect(oku)
        s.finished.connect(son)
        self._surec = s
        s.start(komut[0], komut[1:])
        s.write(json.dumps(dict(ayar)).encode())
        s.closeWriteChannel()

    @Slot(str)
    def klavyeUygula(self, duzen):
        """Seçilen düzen canlı oturumda hemen geçerli olsun (şifreleme parolası doğru düzenle yazılsın)."""
        import subprocess
        yol = os.path.expanduser("~/.config/kxkbrc")
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        with open(yol, "w") as f:
            f.write(f"[Layout]\nLayoutList={duzen}\nUse=true\n")
        subprocess.Popen(["dbus-send", "--session", "--type=signal", "/Layouts", "org.kde.keyboard.reloadConfig"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    @Slot()
    def diskIzlencesiAc(self):
        """Disk İzlencesi (GNOME Diskler). Kurulum penceresinden açılınca KWin odak hırsızlığı önlemesi yeni pencereyi
        kurulum penceresinin ARKASINA koyabiliyor (etkinleştirme belirteci yok); pencere gelince öne getirilir.
        Zaten açıksa öndeki pencere getirilir. Kapanınca disk listesi yenilenir (bölümleme değişmiş olabilir)."""
        import subprocess
        from PySide6.QtCore import QTimer
        from .servis import cocuk_ortami
        if self._izlence is None or self._izlence.poll() is not None:
            try:
                # Ayrı oturumda: kurulum ekranı kapansa da ("Kurmadan Dene") Disk İzlencesi açık kalır
                self._izlence = subprocess.Popen(["gnome-disks"], start_new_session=True, env=cocuk_ortami(),
                                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                                 stderr=subprocess.DEVNULL)
            except OSError as e:
                print("angora: Disk İzlencesi açılamadı:", e)
                self._izlence = None
                return
            if self._izlence_saat is None:
                self._izlence_saat = QTimer(self)
                self._izlence_saat.setInterval(1000)

                def denetle():
                    if self._izlence is None or self._izlence.poll() is not None:
                        self._izlence = None
                        self._izlence_saat.stop()
                        self.diskIzlencesiKapandi.emit()
                self._izlence_saat.timeout.connect(denetle)
            self._izlence_saat.start()
        self._one_getir("w.desktopFileName === 'org.gnome.DiskUtility' || "
                        "String(w.resourceClass).toLowerCase().indexOf('gnome-disks') >= 0")

    def _one_getir(self, kosul, sure=20000):
        """KWin betiği: koşula uyan pencere (açıksa hemen, değilse açıldığında) öne getirilir; betik sonra kaldırılır."""
        self._kwin_betik("angora-kurulum-one",
                         "function f(w) { if (!w || !w.normalWindow || !(%s)) return;\n"
                         "  w.minimized = false; workspace.activeWindow = w;\n"
                         "  if (workspace.raiseWindow) workspace.raiseWindow(w); }\n"
                         "workspace.windowList().forEach(f);\nworkspace.windowAdded.connect(f);\n" % kosul, sure)

    @Slot()
    def ortala(self):
        """Çözünürlük değişince kurulum penceresi ekranın ortasına alınır (Wayland'de pencere kendini konumlayamaz)."""
        self._kwin_betik("angora-kurulum-ortala",
                         "workspace.windowList().forEach(function (w) {\n"
                         "  if (!w.normalWindow || w.pid !== %d) return;\n"
                         "  var a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry;\n"
                         "  w.frameGeometry = { x: Math.round(a.x + (a.width - g.width) / 2),\n"
                         "                      y: Math.round(a.y + (a.height - g.height) / 2), width: g.width, height: g.height };\n"
                         "});\n" % os.getpid(), 3000)

    def _kwin_betik(self, ad, metin, sure):
        from PySide6.QtCore import QTimer
        from PySide6.QtDBus import QDBusConnection, QDBusInterface
        self._betik_no = getattr(self, "_betik_no", 0) + 1
        no = self._betik_no
        dizin = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "angora")
        try:
            os.makedirs(dizin, exist_ok=True)
            yol = os.path.join(dizin, ad + ".js")
            with open(yol, "w") as f:
                f.write(metin)
        except OSError:
            return

        def kwin():
            return QDBusInterface("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", QDBusConnection.sessionBus())
        k = kwin()
        k.call("unloadScript", ad)
        k.call("loadScript", yol, ad)
        k.call("start")
        # Arada aynı betik yeniden yüklendiyse eski zamanlayıcı yenisini kaldırmasın
        QTimer.singleShot(sure, lambda: kwin().call("unloadScript", ad) if self._betik_son.get(ad) == no else None)
        self._betik_son[ad] = no

    @Slot()
    def kurulumuBaslat(self):
        from .servis import baslat_arka
        baslat_arka(["angora-kurulum"])

    @Slot()
    def yenidenBaslat(self):
        calistir(["systemctl", "reboot"])
