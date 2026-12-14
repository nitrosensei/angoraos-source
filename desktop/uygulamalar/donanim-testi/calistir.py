"""Donanım Testi: tabletin ekranını, dokunmatiğini, tuşlarını, sesini, mikrofonunu, titreşimini, algılayıcılarını,
Wi-Fi/Bluetooth'unu, pilini ve USB'sini tek tek dener; her testin sonucu (geçti/kaldı) ve sonda özet gösterilir.

Çalışan sistemde açılır (Angora Kurtarma'daki testin eksiksiz hali: ses, mikrofon, algılayıcılar ve kablosuz
yalnız sistem açıkken, Android katmanı çalışırken denenebilir). Kurtarma kipinde test için "Kurtarmada Test Et".

Başlatma: python3 /usr/share/angora/uygulamalar/donanim-testi/calistir.py
(angora.calistir'ın uygulama listesine dokunmadan, aynı Sistem/Uyg nesneleriyle Ana.qml'i yükler.)
Kamera testi yok: AngoraOS Mobile'da kamera henüz çalışmıyor (Android kamera katmanı bağlı değil).
"""
import glob
import json
import math
import os
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave

os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
os.environ.setdefault("QT_QPA_PLATFORM", "wayland;xcb")
if os.environ.get("ANGORA_MOBIL") == "1":   # bkz. angora/calistir.py (PowerVR gölgelendirici önbelleği)
    os.environ.setdefault("QT_DISABLE_SHADER_DISK_CACHE", "1")
    os.environ.setdefault("QSG_RHI_DISABLE_DISK_CACHE", "1")
    os.environ.setdefault("QSG_NO_DEPTH_BUFFER", "1")

from PySide6.QtCore import QObject, Signal, Slot, QUrl
from PySide6.QtGui import QGuiApplication, QFont, QIcon
from PySide6.QtQml import QQmlApplicationEngine

BURASI = os.path.dirname(os.path.abspath(__file__))
KOK = os.environ.get("ANGORA_KOK", "/usr/share/angora")
try:                                         # aygıta özgü yollar: profil (/etc/angora/aygit) + sysfs algılama
    from angora import aygit as _aygit
    PIL = _aygit.pil() or "/sys/class/power_supply/battery"
    TITRESIM = _aygit.titresim() or "/sys/class/leds/vibrator"
except ImportError:
    _aygit = None
    PIL = "/sys/class/power_supply/battery"
    TITRESIM = "/sys/class/leds/vibrator"
GECICI = os.path.join(tempfile.gettempdir(), "angora-donanim-testi")

# linux/input-event-codes.h
EV_KEY = 1
TUSLAR = {115: "ses_artir", 114: "ses_azalt", 116: "guc"}
OLAY = struct.Struct("llHHi")   # struct input_event (64 bit)


def _oku(yol, varsayilan=""):
    try:
        with open(yol) as f:
            return f.read().strip()
    except OSError:
        return varsayilan


def _yaz(yol, deger):
    try:
        with open(yol, "w") as f:
            f.write(str(deger))
        return True
    except OSError:
        return False


class Donanim(QObject):
    tus = Signal(str)                    # "ses_artir" | "ses_azalt" | "guc"
    sesBitti = Signal(bool)              # hoparlör sesi çalındı mı
    mikrofon = Signal(str)               # JSON: {durum: kaydediyor|caliyor|bitti|hata, seviye: 0–100}
    algilayici = Signal(str, str)        # tür (ivme|isik|yakinlik|pusula|yok), değer
    wifi = Signal(str)                   # JSON liste [{ad, guc}] ya da {"hata": "..."}
    bluetooth = Signal(str)              # JSON liste [{ad, adres}] ya da {"hata": "..."}
    kurtarma = Signal(bool, str)

    def __init__(self):
        super().__init__()
        self._tus_dur = threading.Event()
        self._tus_is = None
        self._algi = None
        os.makedirs(GECICI, exist_ok=True)

    # ── Tuşlar (evdev, salt okuma; kabuk da aynı tuşları okur, kimse kapmaz) ──
    @Slot(bool)
    def tusDinle(self, acik):
        self._tus_dur.set()
        if not acik:
            return
        self._tus_dur = dur = threading.Event()
        aygitlar = []
        for ad_yolu in glob.glob("/sys/class/input/event*/device/capabilities/key"):
            olay = ad_yolu.split("/")[4]
            try:
                bitler = int(_oku(ad_yolu).replace(" ", "") or "0", 16)
            except ValueError:
                continue
            if any(bitler >> k & 1 for k in TUSLAR):
                try:
                    aygitlar.append(os.open("/dev/input/" + olay, os.O_RDONLY | os.O_NONBLOCK))
                except OSError:
                    pass

        def dongu():
            import select
            try:
                while not dur.is_set():
                    hazir, _, _ = select.select(aygitlar, [], [], 0.3)
                    for fd in hazir:
                        try:
                            veri = os.read(fd, OLAY.size * 32)
                        except OSError:
                            continue
                        for i in range(0, len(veri) - OLAY.size + 1, OLAY.size):
                            _, _, tur, kod, deger = OLAY.unpack_from(veri, i)
                            if tur == EV_KEY and deger == 1 and kod in TUSLAR:
                                self.tus.emit(TUSLAR[kod])
            finally:
                for fd in aygitlar:
                    os.close(fd)
        self._tus_is = threading.Thread(target=dongu, daemon=True)
        self._tus_is.start()

    @Slot(result=bool)
    def tusOkunabilir(self):
        return any(os.access(y, os.R_OK) for y in glob.glob("/dev/input/event*"))

    # ── Titreşim ──
    @Slot(result=bool)
    def titresimVar(self):
        return os.access(TITRESIM + "/activate", os.W_OK) or os.access(TITRESIM + "/enable", os.W_OK)

    @Slot(int)
    def titres(self, ms):
        if os.path.exists(TITRESIM + "/activate"):
            if _yaz(TITRESIM + "/duration", int(ms)):
                _yaz(TITRESIM + "/activate", 1)
        else:                                    # eski timed_output arayüzü
            _yaz(TITRESIM + "/enable", int(ms))

    # ── Ekran ışığı (kabukla aynı yol: angora.mobil_arka) ──
    @Slot(result=int)
    def parlaklik(self):
        try:
            from angora import mobil_arka
            if mobil_arka.led_var():
                return mobil_arka.led_oku()
        except ImportError:
            pass
        return -1

    @Slot(int)
    def parlaklikAyarla(self, yuzde):
        try:
            from angora import mobil_arka
            if mobil_arka.led_var():
                mobil_arka.led_yaz(max(1, min(100, int(yuzde))))
        except ImportError:
            pass

    # ── Hoparlör: sol, sağ, iki kanal sırayla üç ton ──
    @Slot()
    def sesCal(self):
        yol = os.path.join(GECICI, "ton.wav")
        hz, sure = 48000, 0.6
        with wave.open(yol, "wb") as w:
            w.setnchannels(2); w.setsampwidth(2); w.setframerate(hz)
            kare = bytearray()
            for f, (sol, sag) in ((523.25, (1, 0)), (659.25, (0, 1)), (783.99, (1, 1))):
                n = int(hz * sure)
                for i in range(n):
                    zarf = min(1.0, i / 2400, (n - i) / 2400)
                    v = int(12000 * zarf * math.sin(2 * math.pi * f * i / hz))
                    kare += struct.pack("<hh", v * sol, v * sag)
            w.writeframes(bytes(kare))

        def is_():
            ok = False
            for komut in (["paplay", yol], ["pw-play", yol], ["aplay", "-q", yol]):
                if shutil.which(komut[0]):
                    try:
                        ok = subprocess.run(komut, timeout=15, capture_output=True).returncode == 0
                    except (OSError, subprocess.TimeoutExpired):
                        ok = False
                    break
            self.sesBitti.emit(ok)
        threading.Thread(target=is_, daemon=True).start()

    # ── Mikrofon: 4 sn kayıt → en yüksek seviye → kaydı geri çal ──
    @Slot()
    def mikrofonDene(self):
        yol = os.path.join(GECICI, "kayit.wav")

        def is_():
            if not shutil.which("parecord"):
                self.mikrofon.emit(json.dumps({"durum": "hata"}))
                return
            self.mikrofon.emit(json.dumps({"durum": "kaydediyor"}))
            try:
                os.unlink(yol)
            except OSError:
                pass
            try:
                subprocess.run(["timeout", "4", "parecord", "--file-format=wav", "--channels=1", yol],
                               timeout=10, capture_output=True)
                with wave.open(yol, "rb") as w:
                    veri = w.readframes(w.getnframes())
                    gen = w.getsampwidth()
            except (OSError, EOFError, wave.Error, subprocess.TimeoutExpired):
                self.mikrofon.emit(json.dumps({"durum": "hata"}))
                return
            enb = 0
            if gen == 2 and len(veri) > 2:
                ornek = struct.unpack("<%dh" % (len(veri) // 2), veri[:len(veri) // 2 * 2])
                ornek = ornek[4800:] if len(ornek) > 9600 else ornek   # ilk 0,1 sn (açılma tıkırtısı) sayılmaz
                enb = max(abs(x) for x in ornek) if ornek else 0
            seviye = round(min(100, enb * 100 / 32767))
            self.mikrofon.emit(json.dumps({"durum": "caliyor", "seviye": seviye}))
            try:
                subprocess.run(["paplay", yol], timeout=15, capture_output=True)
            except (OSError, subprocess.TimeoutExpired):
                pass
            self.mikrofon.emit(json.dumps({"durum": "bitti", "seviye": seviye}))
        threading.Thread(target=is_, daemon=True).start()

    # ── Algılayıcılar (iio-sensor-proxy → monitor-sensor) ──
    @Slot(bool)
    def algilayiciDinle(self, acik):
        if self._algi:
            self._algi.terminate()
            self._algi = None
        if not acik:
            return
        if not shutil.which("monitor-sensor"):
            self.algilayici.emit("yok", "")
            return
        try:
            self._algi = p = subprocess.Popen(["monitor-sensor"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                              text=True, bufsize=1, env=dict(os.environ, LC_ALL="C"))
        except OSError:
            self.algilayici.emit("yok", "")
            return

        def dongu():
            for satir in p.stdout:
                s = satir.strip()
                if s.startswith("=== Has accelerometer"):
                    self.algilayici.emit("ivme_var", s.split("orientation:")[-1].split(",")[0].strip())
                elif s.startswith("=== Has ambient light"):
                    self.algilayici.emit("isik_var", s.split("value:")[-1].split(",")[0].strip())
                elif s.startswith("=== Has proximity"):
                    self.algilayici.emit("yakinlik_var", s.split("near:")[-1].strip(" )"))
                elif s.startswith("=== Has compass"):
                    self.algilayici.emit("pusula_var", "")
                elif s.startswith("Accelerometer orientation changed:"):
                    self.algilayici.emit("ivme", s.split(":", 1)[1].strip())
                elif s.startswith("Light changed:"):
                    self.algilayici.emit("isik", s.split(":", 1)[1].split("(")[0].strip())
                elif s.startswith("Proximity value changed:"):
                    self.algilayici.emit("yakinlik", s.split(":", 1)[1].strip())
                elif s.startswith("Compass heading changed:"):
                    self.algilayici.emit("pusula", s.split(":", 1)[1].strip())
        threading.Thread(target=dongu, daemon=True).start()

    # ── Wi-Fi ve Bluetooth taraması ──
    @Slot()
    def wifiTara(self):
        def is_():
            try:
                subprocess.run(["nmcli", "radio", "wifi", "on"], timeout=10, capture_output=True)
                c = subprocess.run(["nmcli", "-t", "-f", "SSID,SIGNAL", "dev", "wifi", "list", "--rescan", "yes"],
                                   timeout=40, capture_output=True, text=True)
            except (OSError, subprocess.TimeoutExpired):
                self.wifi.emit(json.dumps({"hata": "Wi-Fi taranamadı"}))
                return
            ag = {}
            for satir in c.stdout.splitlines():
                ad, _, guc = satir.replace("\\:", "\x00").rpartition(":")
                ad = ad.replace("\x00", ":")
                if ad and guc.isdigit():
                    ag[ad] = max(int(guc), ag.get(ad, 0))
            self.wifi.emit(json.dumps(sorted(({"ad": a, "guc": g} for a, g in ag.items()), key=lambda x: -x["guc"])))
        threading.Thread(target=is_, daemon=True).start()

    @Slot()
    def btTara(self):
        def is_():
            try:
                subprocess.run(["rfkill", "unblock", "bluetooth"], timeout=10, capture_output=True)
                l = subprocess.run(["bluetoothctl", "list"], timeout=10, capture_output=True, text=True)
                if "Controller" not in l.stdout:
                    self.bluetooth.emit(json.dumps({"hata": "Bluetooth donanımı bulunamadı"}))
                    return
                subprocess.run(["bluetoothctl", "power", "on"], timeout=10, capture_output=True)
                subprocess.run(["bluetoothctl", "--timeout", "12", "scan", "on"], timeout=25, capture_output=True)
                c = subprocess.run(["bluetoothctl", "devices"], timeout=10, capture_output=True, text=True)
            except (OSError, subprocess.TimeoutExpired):
                self.bluetooth.emit(json.dumps({"hata": "Bluetooth taranamadı"}))
                return
            l = []
            for satir in c.stdout.splitlines():
                p = satir.split(" ", 2)
                if len(p) == 3 and p[0] == "Device":
                    l.append({"adres": p[1], "ad": p[2]})
            self.bluetooth.emit(json.dumps(l))
        threading.Thread(target=is_, daemon=True).start()

    # ── Pil ve USB ──
    @Slot(result=str)
    def pil(self):
        if not os.path.isdir(PIL):
            return json.dumps({"var": False})
        d = {"var": True, "yuzde": int(_oku(PIL + "/capacity", "-1") or -1), "durum": _oku(PIL + "/status"),
             "saglik": _oku(PIL + "/health")}
        for ad, dosya, bol in (("gerilim", "voltage_now", 1e6), ("akim", "current_now", 1e3), ("sicaklik", "temp", 10)):
            try:
                d[ad] = round(int(_oku(PIL + "/" + dosya)) / bol, 2)
            except ValueError:
                pass
        takili = False
        for kaynak in glob.glob("/sys/class/power_supply/*/online"):
            if _oku(kaynak) == "1":
                takili = True
        d["takili"] = takili
        return json.dumps(d)

    @Slot(result=str)
    def usb(self):
        udc = glob.glob("/sys/class/udc/*")
        durum = _oku(udc[0] + "/state") if udc else ""
        return json.dumps({"var": bool(udc), "durum": durum, "bagli": durum == "configured"})

    # ── Kurtarmada test: Angora Kurtarma'yı Donanım Testi ekranıyla aç ──
    @Slot()
    def kurtarmadaTest(self):
        def is_():
            try:
                c = subprocess.run(["systemctl", "start", "--no-block", "angora-kurtarmaya-gec@test.service"],
                                   timeout=30, capture_output=True, text=True)
                self.kurtarma.emit(c.returncode == 0, c.stderr.strip())
            except (OSError, subprocess.TimeoutExpired) as e:
                self.kurtarma.emit(False, str(e))
        threading.Thread(target=is_, daemon=True).start()

    @Slot(result=bool)
    def kurtarmaKurulu(self):
        return os.path.exists("/userdata/angora/kurtarma/kurulu")

    def kapat(self):
        self._tus_dur.set()
        self.algilayiciDinle(False)


def main():
    sys.path.insert(0, os.environ.get("ANGORA_PY", "/usr/lib/python3/dist-packages"))
    from angora.servis import Sistem, SimgeSaglayici
    from angora.calistir import Uygulama

    QGuiApplication.setApplicationName("Donanım Testi")
    QGuiApplication.setOrganizationName("AngoraOS")
    QGuiApplication.setDesktopFileName("angora-donanim-testi")
    tema = os.environ.pop("QT_QPA_PLATFORMTHEME", None)
    uyg = QGuiApplication(sys.argv)
    if tema is not None:
        os.environ["QT_QPA_PLATFORMTHEME"] = tema
    uyg.setFont(QFont("Inter", 10))
    QIcon.setThemeName("Papirus-Dark")
    signal.signal(signal.SIGINT, signal.SIG_DFL)

    sistem = Sistem(kabuk=False)
    bilgi = Uygulama("donanim-testi", sys.argv[1:])
    donanim = Donanim()
    uyg.aboutToQuit.connect(donanim.kapat)
    motor = QQmlApplicationEngine()
    motor.addImageProvider("simge", SimgeSaglayici())
    motor.addImportPath(os.path.join(KOK, "qml"))
    motor.rootContext().setContextProperty("Sistem", sistem)
    motor.rootContext().setContextProperty("Uyg", bilgi)
    motor.rootContext().setContextProperty("Donanim", donanim)
    motor.load(QUrl.fromLocalFile(os.path.join(BURASI, "Ana.qml")))
    if not motor.rootObjects():
        return 1
    return uyg.exec()


if __name__ == "__main__":
    sys.exit(main())
