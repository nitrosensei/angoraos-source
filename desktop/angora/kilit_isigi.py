"""Büyük Harf Kilidi göstergesi: klavye ışığının (Caps Lock LED) değiştiğini haber verir.

Tuşlar OKUNMAZ: çekirdeğe yalnız ışık olaylarını ver denir (EVIOCSMASK), basılan tuşlar bu sürece hiç ulaşmaz."""
import ctypes
import fcntl
import glob
import os
import select
import struct
import threading

EV_LED, LED_CAPSL = 0x11, 1
EVIOCSMASK = 0x40104593            # _IOW('E', 0x93, struct input_mask)
OLAY = struct.Struct("llHHi")


def _isikli(olay_dizini):
    try:
        with open(olay_dizini + "/device/capabilities/led", encoding="ascii") as f:
            return bool(int(f.read().split()[-1], 16) & (1 << LED_CAPSL))
    except (OSError, ValueError, IndexError):
        return False


def _ac(ad):
    """Yalnız ışık olaylarını veren dosya; süzgeç kurulamazsa aygıt hiç okunmaz."""
    fd = os.open("/dev/input/" + ad, os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
    try:
        turler = (ctypes.c_ubyte * 4).from_buffer_copy(struct.pack("<I", 1 << EV_LED))
        fcntl.ioctl(fd, EVIOCSMASK, struct.pack("IIQ", 0, len(turler), ctypes.addressof(turler)))
    except OSError:
        os.close(fd)
        raise
    return fd


def _simdi():
    for y in glob.glob("/sys/class/leds/*::capslock/brightness"):
        try:
            with open(y, encoding="ascii") as f:
                if f.read().strip() not in ("", "0"):
                    return True
        except OSError:
            pass
    return False


class Izleyici(threading.Thread):
    """degisti(acik): Büyük Harf Kilidi açıldı / kapandı (izleyicinin iş parçacığında çağrılır)."""

    def __init__(self, degisti):
        super().__init__(daemon=True, name="buyuk-harf")
        self._degisti, self._acik, self._fd = degisti, _simdi(), {}

    def isle(self, veri):
        for i in range(0, len(veri) - OLAY.size + 1, OLAY.size):
            _, _, tur, kod, deger = OLAY.unpack_from(veri, i)
            if tur == EV_LED and kod == LED_CAPSL and bool(deger) != self._acik:   # iki klavye: aynı değişiklik bir kez
                self._acik = bool(deger)
                self._degisti(self._acik)

    def _tara(self):
        adlar = {os.path.basename(y) for y in glob.glob("/sys/class/input/event*") if _isikli(y)}
        for ad in set(self._fd) - adlar:
            os.close(self._fd.pop(ad))
        for ad in adlar - set(self._fd):
            try:
                self._fd[ad] = _ac(ad)
            except OSError:
                pass

    def run(self):
        while True:
            self._tara()                       # takılıp çıkarılan klavyeler 15 sn'de bir görülür
            p = select.poll()
            for fd in self._fd.values():
                p.register(fd, select.POLLIN)
            for fd, _ in p.poll(15000):
                try:
                    self.isle(os.read(fd, OLAY.size * 64))
                except OSError:                # klavye çıkarıldı
                    for ad in [a for a, f in self._fd.items() if f == fd]:
                        os.close(self._fd.pop(ad))
