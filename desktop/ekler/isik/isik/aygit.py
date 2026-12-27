"""Mystic Light denetleyicisine erişim (hidraw). Tanıma /sys'ten okunur, aygıta hiçbir şey gönderilmez.

Yazmadan önceki güvenlik sırası: rapor boyu bilinen bir aile mi → kart tabloda mı (değilse kullanıcı izni) →
denetleyici yazılımı yeterince yeni mi → şimdiki ayar tam boyda okunabiliyor mu → ancak o zaman yazılır."""
import fcntl
import glob
import json
import os
import select
import time

from . import protokol

DMI = "/sys/class/dmi/id/"
SYS = "/sys/class/hidraw"
# Gerçek donanımda denenmiş kartlar (USB ürün numarası). Diğerleri arayüzde "denenmedi" diye gösterilir.
DENENEN = {0x7C56}


class Hata(Exception):
    """Kullanıcıya gösterilecek hata."""


def ayar_yolu():
    return os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "angora", "isik.json")


def ayar_oku():
    try:
        with open(ayar_yolu(), encoding="utf-8") as f:
            return protokol.ayar_duzelt(json.load(f))
    except (OSError, ValueError):
        return None


def ayar_yaz(a):
    yol = ayar_yolu()
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol + ".yeni", "w", encoding="utf-8") as f:
        json.dump(a, f, ensure_ascii=False, indent=1)
    os.replace(yol + ".yeni", yol)


def _oku(yol, kip="r"):
    try:
        with open(yol, kip) as f:
            return f.read()
    except OSError:
        return b"" if "b" in kip else ""


def _ozellik(no, boy):                                   # HIDIOCGFEATURE (7) / HIDIOCSFEATURE (6)
    return 3 << 30 | boy << 16 | ord("H") << 8 | no


class Aygit:
    def __init__(self, yol, kart):
        self.yol, self.kart, self.surum = yol, kart, None

    @property
    def denendi(self):
        return self.kart.pid in DENENEN

    def izinli(self, ayar):
        return (self.denendi and self.kart.bilinen) or self.kart.kimlik in ayar["izin"]

    def erisim(self):
        return os.access(self.yol, os.R_OK | os.W_OK)

    def _ac(self):
        try:
            fd = os.open(self.yol, os.O_RDWR | os.O_CLOEXEC)
        except OSError as e:
            raise Hata("Işık denetleyicisine erişilemiyor. Oturumu kapatıp yeniden açın.") from e
        fcntl.flock(fd, fcntl.LOCK_EX)                   # uygulama ile oturum hizmeti aynı anda yazmasın
        return fd

    @staticmethod
    def _sor(fd, istek, sure=0.5):
        """64 baytlık sorgu; yanıtı (ya da None) döner."""
        while select.select([fd], [], [], 0)[0]:         # eskiden kalan yanıtlar
            os.read(fd, 64)
        os.write(fd, bytes(istek).ljust(64, b"\0"))
        son = time.monotonic() + sure
        while (kalan := son - time.monotonic()) > 0 and select.select([fd], [], [], kalan)[0]:
            y = os.read(fd, 64)
            if len(y) >= 3 and y[0] == istek[0]:
                return y
        return None

    def _surum_oku(self, fd):
        if self.surum is None:
            y = self._sor(fd, b"\x01\xB0" + b"\xCC" * 62)
            self.surum = y[2] if y else 0
        return self.surum

    def _paket_oku(self, fd):
        t = bytearray(256)
        t[0] = 0x52
        n = fcntl.ioctl(fd, _ozellik(7, len(t)), t)
        if n not in (self.kart.aile, self.kart.aile + 1) or t[0] != 0x52:
            raise Hata("Kart beklenmeyen bir yanıt verdi; güvenlik için hiçbir şey yazılmadı.")
        return bytes(t[:self.kart.aile])

    @staticmethod
    def _yaz(fd, p):
        if p[-1] != 0:                                   # son bayt = kalıcı belleğe yaz: asla
            raise Hata("Geçersiz paket")
        fcntl.ioctl(fd, _ozellik(6, len(p)), bytearray(p))

    def _denetle(self, fd):
        if self.kart.en_az and self._surum_oku(fd) < self.kart.en_az:
            s = self.surum
            raise Hata("Işık denetleyicisinin yazılımı %s. Bu kartta en az %d.%d gerekiyor; güvenlik için yazılmadı."
                       % ("%d.%d" % (s >> 4, s & 15) if s else "okunamadı", self.kart.en_az >> 4, self.kart.en_az & 15))

    def durum(self):
        """Yalnız okur: (yazılım sürümü metni, şimdiki ayar ya da None)."""
        fd = self._ac()
        try:
            if self.kart.aile == 761:
                return "", None
            s = self._surum_oku(fd)
            p = self._paket_oku(fd)
            return ("%d.%d" % (s >> 4, s & 15) if s else ""), protokol.ayar_cikar(self.kart, p)
        except OSError as e:
            raise Hata("Kart okunamadı: " + (e.strerror or "")) from e
        finally:
            os.close(fd)

    def uygula(self, ayar):
        if not self.izinli(ayar):
            raise Hata("Bu kart için henüz onay verilmedi.")
        fd = self._ac()
        try:
            self._denetle(fd)
            if self.kart.aile == 761:
                self._uygula_761(fd, ayar)
                return
            eski = self._paket_oku(fd)
            yeni = protokol.paket(self.kart, eski, ayar)
            if self.kart.aile == 185:                    # MSI'ın kendi yazılımı gibi: önce şimdiki durum, sonra yenisi
                self._yaz(fd, eski[:-1] + b"\0")
            self._yaz(fd, yeni)
        except OSError as e:
            raise Hata("Karta yazılamadı: " + (e.strerror or "")) from e
        finally:
            os.close(fd)

    def _uygula_761(self, fd, ayar):
        y = self._sor(fd, b"\x01\xBA", 0.05)             # genel ışık anahtarı kapalıysa aç
        if y and y[1] == 0x5A and y[6] == 0:
            self._sor(fd, b"\x01\xBB\0\0\0\0\x01", 0.05)
        for i, b in enumerate(protokol.SIRA_761[:4]):    # ARGB başlıkları 1. nesil kipine
            if b in self.kart.bolgeler:
                self._sor(fd, bytes((1, 0x84, 0, 0, 0, 0, i, 0)), 0.05)
        self._yaz(fd, protokol.kurulum(self.kart, ayar))


def anakart():
    """(üretici MSI mı, kart adı)"""
    return "micro-star" in _oku(DMI + "board_vendor").lower(), _oku(DMI + "board_name").strip()


def bul():
    """Bu bilgisayardaki denetleyici ya da None."""
    msi, ad = anakart()
    if not msi:
        return None
    for d in sorted(glob.glob(os.path.join(SYS, "hidraw*"))):
        u = dict(s.split("=", 1) for s in _oku(d + "/device/uevent").splitlines() if "=" in s)
        try:
            vid, pid = (int(x, 16) for x in u.get("HID_ID", "").split(":")[1:])
        except ValueError:
            continue
        if vid != 0x1462 and (vid, pid) != (0x0DB0, 0x0076):
            continue
        aile = protokol.aile_bul(protokol.rapor_boylari(_oku(d + "/device/report_descriptor", "rb")))
        # MSI klavye, fare ve ekranları da 1462 kullanır: ya adı Mystic Light olmalı ya da numarası kart tablosunda
        kart = protokol.kart_bul(aile, vid, pid, u.get("HID_UNIQ", ""), ad) if aile else None
        if kart and (kart.bilinen or "MYSTIC LIGHT" in u.get("HID_NAME", "").upper()):
            return Aygit("/dev/" + os.path.basename(d), kart)
    return None
