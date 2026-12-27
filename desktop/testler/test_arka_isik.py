"""Ekran ışığı: okuma, adımlar, art arda gelen değerler; Büyük Harf Kilidi izleyicisi yalnız ışık olayını işler."""
import os
import sys
import tempfile
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from angora import arka_isik, kilit_isigi  # noqa: E402


class IsikTesti(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.addCleanup(self.t.cleanup)
        y = mock.patch.object(arka_isik, "SYS", self.t.name)
        y.start()
        self.addCleanup(y.stop)

    def isik(self, ad, simdi, en_cok, tur="raw", durum=None):
        d = os.path.join(self.t.name, "backlight", ad)
        os.makedirs(os.path.join(d, "device"))
        for a, v in (("brightness", simdi), ("max_brightness", en_cok), ("type", tur), ("device/status", durum)):
            if v is not None:
                with open(os.path.join(d, a), "w", encoding="ascii") as f:
                    f.write(str(v))
        return d

    @staticmethod
    def yazici(yol, ham):
        with open(os.path.join(yol, "brightness"), "w", encoding="ascii") as f:
            f.write(str(ham))
        return True

    def test_adimlar(self):
        self.isik("intel_backlight", 19200, 19200)
        i = arka_isik.Isik(arka_isik.ekran_dizini, 1, self.yazici)
        self.assertEqual(i.oku(), 100)
        self.assertEqual([i.adim(-1), i.adim(-1), i.adim(1), i.adim(1), i.adim(1)], [94, 88, 94, 100, 100])
        self.assertEqual(i.adim(-1, ince=True), 98)
        for _ in range(20):
            son = i.adim(-1)
        self.assertEqual(son, 1)                    # ekran tuşla tamamen kararmaz
        self.assertEqual(i.adim(1), 6)

    def test_bagli_ekranin_isigi_secilir(self):
        self.isik("nvidia_0", 50, 100, durum="disconnected")
        dogru = self.isik("intel_backlight", 50, 100, durum="connected")
        self.isik("acpi_video0", 5, 10, tur="firmware")
        self.assertEqual(arka_isik.ekran_dizini(), dogru)

    def test_surukleme_son_degerde_kalir_ve_geri_ziplamaz(self):
        d = self.isik("intel_backlight", 100, 100)

        def yavas(yol, ham):
            time.sleep(0.02)
            return self.yazici(yol, ham)
        i = arka_isik.Isik(arka_isik.ekran_dizini, 1, yavas)
        for v in range(99, 19, -1):
            i.yaz(v)
            self.assertEqual(i.oku(), v)            # yazım sürerken eski değer görünmez
        self.assertTrue(i.yaz(20, bekle=True))
        self.assertEqual(arka_isik._sayi(d, "brightness"), 20)

    def test_isik_yoksa_ve_yazilamazsa(self):
        i = arka_isik.Isik(arka_isik.ekran_dizini, 1, lambda *_: False)
        self.assertEqual((i.oku(), i.adim(1)), (-1, -1))
        self.isik("intel_backlight", 50, 100)
        self.assertEqual(i.adim(1), -1)
        self.assertEqual(i.oku(), 50)

    def test_once_logind_denenir(self):
        with mock.patch.object(arka_isik.subprocess, "run", return_value=mock.Mock(returncode=0)) as r:
            self.assertTrue(arka_isik._yaz_sistem("/sys/class/backlight/intel_backlight", 9600))
        self.assertEqual(r.call_count, 1)
        self.assertEqual(r.call_args[0][0][-4:], ["ssu", "backlight", "intel_backlight", "9600"])


class BuyukHarfTesti(unittest.TestCase):
    def test_yalniz_isik_olayi_ve_bir_kez(self):
        l = []
        with mock.patch.object(kilit_isigi, "_simdi", return_value=False):
            i = kilit_isigi.Izleyici(l.append)
        o = kilit_isigi.OLAY.pack
        i.isle(o(0, 0, 1, 58, 1) + o(0, 0, 0x11, 0, 1) + o(0, 0, 0x11, 1, 1) + o(0, 0, 0, 0, 0))
        i.isle(o(0, 0, 0x11, 1, 1))                 # ikinci klavyenin ışığı
        i.isle(o(0, 0, 0x11, 1, 0))
        self.assertEqual(l, [True, False])


if __name__ == "__main__":
    unittest.main()
