"""Arayüzü çizecek ekran kartının seçimi ve başarısız açılıştan geri dönüş."""
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from angora import ekran_karti as ek  # noqa: E402

INTEL = {"ad": "card1", "surucu": "i915", "pci": "0000:00:02.0", "ilk": True, "ekranli": True}
RTX = {"ad": "card0", "surucu": "nvidia", "pci": "0000:01:00.0", "ilk": False, "ekranli": False}
RX = dict(RTX, surucu="amdgpu", pci="0000:03:00.0")


class Secim(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        for ad, d in (("AYAR", t.name + "/ayar"), ("IZ", t.name + "/iz"), ("NVIDIA_EGL", __file__)):
            y = mock.patch.object(ek, ad, d)
            y.start()
            self.addCleanup(y.stop)
        y = mock.patch.dict(os.environ, {}, clear=False)
        y.start()
        self.addCleanup(y.stop)
        y = mock.patch.object(ek, "kartlar", return_value=[RTX, INTEL])
        y.start()
        self.addCleanup(y.stop)

    def test_kurallar(self):
        self.assertIn("__NV_PRIME_RENDER_OFFLOAD", ek.harici_ortam([RTX, INTEL]))
        self.assertEqual(ek.harici_ortam([INTEL, RX]), {"DRI_PRIME": "pci-0000_03_00_0"})
        self.assertEqual(ek.harici_ortam([INTEL]), {})                                   # harici kart yok
        self.assertEqual(ek.harici_ortam([dict(RTX, ilk=True, ekranli=True), dict(INTEL, ilk=False, ekranli=False)]), {})
        self.assertEqual(ek.harici_ortam([INTEL, dict(RTX, surucu="nouveau")]), {})

    def test_ortam_uygulamalara_gecmez(self):
        o = ek.hazirla(1000)
        self.assertEqual(os.environ["__NV_PRIME_RENDER_OFFLOAD"], "1")
        ek.ilk_kare(o)
        self.assertNotIn("__NV_PRIME_RENDER_OFFLOAD", os.environ)
        self.assertNotIn("__EGL_VENDOR_LIBRARY_FILENAMES", os.environ)
        self.assertTrue(ek.hazirla(1001))

    def test_acilamazsa_dahiliye_doner(self):
        self.assertTrue(ek.hazirla(1000))              # ilk kare hiç gelmedi
        for a in ("__NV_PRIME_RENDER_OFFLOAD", "__EGL_VENDOR_LIBRARY_FILENAMES"):
            os.environ.pop(a, None)
        self.assertEqual(ek.hazirla(1010), {})
        self.assertEqual(ek.hazirla(5000), {})
        self.assertTrue(ek.hazirla(1010 + ek.BEKLE + 1))

    def test_elle_dahili(self):
        with open(ek.AYAR, "w", encoding="ascii") as f:
            f.write("dahili\n")
        self.assertEqual(ek.hazirla(1000), {})


if __name__ == "__main__":
    unittest.main()
