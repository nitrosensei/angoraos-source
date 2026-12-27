"""Bilgisayarın ekran ve klavye arka ışığı. Qt'ye bağımlı değildir.

Okuma /sys'ten doğrudan. Yazma logind'in SetBrightness çağrısıyla: etkin oturumun sahibi olmak yeter, dosya izni ya da
yönetici yetkisi istemez. (Debian'ın brightnessctl paketi /sys dosyasına yazmaya çalışır; kullanıcı yazamadığı için
0.10.16'ya kadar parlaklık tuşu ve kaydırıcısı hiçbir şey yapmıyordu.) brightnessctl yalnız yedek yoldur.

Tablette (Halium) ışığı mobil_arka yönetir."""
import glob
import os
import subprocess
import threading

SYS = "/sys/class"
ADIM = 6.25              # macOS gibi 16 adım; ince ayar 1/64


def _oku(yol, ad):
    try:
        with open(os.path.join(yol, ad), encoding="ascii") as f:
            return f.read().strip()
    except (OSError, UnicodeDecodeError):
        return ""


def _sayi(yol, ad):
    try:
        return int(_oku(yol, ad))
    except ValueError:
        return -1


def ekran_dizini():
    """Dahili ekranın ışığı. Birden çoksa (melez ekran kartı) bağlı ekrana ait olan; eşitlikte systemd'nin sırası:
    firmware, platform, raw."""
    adaylar = []
    for y in sorted(glob.glob(SYS + "/backlight/*")):
        if _sayi(y, "max_brightness") <= 0:
            continue
        durum = _oku(os.path.join(y, "device"), "status")          # raw: device = ekran bağlantısı (card1-eDP-1)
        tur = _oku(y, "type")
        adaylar.append((0 if durum == "connected" else 2 if durum == "disconnected" else 1,
                        {"firmware": 0, "platform": 1}.get(tur, 2), y))
    return min(adaylar)[2] if adaylar else None


def klavye_dizini():
    return next((y for y in sorted(glob.glob(SYS + "/leds/*kbd_backlight*")) if _sayi(y, "max_brightness") > 0), None)


def _yaz_sistem(yol, ham):
    sinif, ad = yol.rstrip("/").split("/")[-2:]
    for komut in (["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
                   "org.freedesktop.login1.Session", "SetBrightness", "ssu", sinif, ad, str(ham)],
                  ["brightnessctl", "-q", "-c", sinif, "-d", ad, "set", str(ham)]):
        try:
            if subprocess.run(komut, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              timeout=5).returncode == 0:
                return True
        except (OSError, subprocess.TimeoutExpired):
            pass
    return False


class Isik:
    """Tek ışık. Kaydırıcı sürüklenirken saniyede onlarca değer gelir: yazıcı tektir, hep en son değeri yazar; böylece
    eski bir değer sonradan yazılıp ışığı geri zıplatmaz."""

    def __init__(self, dizin, en_az, yazici=_yaz_sistem):
        self._dizin, self.en_az, self._yazici = dizin, en_az, yazici
        self._kilit = threading.Condition()
        self._hedef = None          # yazılmayı bekleyen ya da yazılmakta olan yüzde
        self._calisiyor = False
        self.basarisiz = False

    def oku(self):
        """Yüzde (0-100) ya da -1 (ışık yok)."""
        with self._kilit:
            if self._hedef is not None:
                return round(self._hedef)
        return round(self._ham_yuzde())

    def _ham_yuzde(self):
        y = self._dizin()
        if not y:
            return -1
        en_cok, simdi = _sayi(y, "max_brightness"), _sayi(y, "brightness")
        return simdi * 100 / en_cok if en_cok > 0 and simdi >= 0 else -1

    def yaz(self, yuzde, bekle=False):
        """Değeri ayarlar; bekle=True ise yazım bitene kadar bekler ve başarıyı döndürür."""
        with self._kilit:
            self._hedef = max(self.en_az, min(100, float(yuzde)))
            if not self._calisiyor:
                self._calisiyor = True
                threading.Thread(target=self._dongu, daemon=True).start()
            if bekle:
                self._kilit.wait_for(lambda: not self._calisiyor, timeout=12)
                return not self.basarisiz

    def _dongu(self):
        while True:
            with self._kilit:
                hedef = self._hedef
            y = self._dizin()
            tamam = False
            if y:
                en_cok = _sayi(y, "max_brightness")
                ham = round(hedef * en_cok / 100)
                tamam = self._yazici(y, max(1, ham) if self.en_az > 0 else ham)
            with self._kilit:
                if self._hedef == hedef:
                    self._hedef, self._calisiyor, self.basarisiz = None, False, not tamam
                    self._kilit.notify_all()
                    return

    def adim(self, yon, ince=False):
        """Bir adım aç/kıs. Yeni yüzde ya da -1 (ışık yok, yazılamadı)."""
        with self._kilit:
            simdi = self._hedef
        if simdi is None:
            simdi = self._ham_yuzde()
        if simdi < 0:
            return -1
        a = ADIM / 4 if ince else ADIM
        hedef = (round(simdi / a) + (1 if yon > 0 else -1)) * a     # adımlar hep aynı basamaklara oturur
        hedef = max(self.en_az, min(100, hedef))
        return round(hedef) if self.yaz(hedef, bekle=True) else -1


ekran = Isik(ekran_dizini, 1)            # en az %1: ekran tuşla tamamen kararmasın
klavye = Isik(klavye_dizini, 0)
