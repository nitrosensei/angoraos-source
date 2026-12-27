"""Dışarıdan gelen file:// adresleri çözülmeli: "İndirilenler" kodlu gelir (%C4%B0ndirilenler), çözülmezse "Klasör bulunamadı"."""
import glob
import os
import re
import unittest

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class DosyaAdresiTesti(unittest.TestCase):
    def test_sokulen_adres_cozulur(self):
        kotu = []
        for y in glob.glob(os.path.join(KOK, "uygulamalar", "**", "*.qml"), recursive=True):
            with open(y, encoding="utf-8") as f:
                for i, s in enumerate(f, 1):
                    if re.search(r'replace\(("file://"|/\^file:)', s) and "decodeURIComponent" not in s:
                        kotu.append(f"{os.path.relpath(y, KOK)}:{i}")
        self.assertEqual(kotu, [])

    def test_dosyalar_git_adresi_cozer(self):
        with open(os.path.join(KOK, "uygulamalar", "dosyalar", "Ana.qml"), encoding="utf-8") as f:
            s = f.read()
        self.assertRegex(s, r'function git\(d, gecmiseYazma\) \{[^}]*?indexOf\("file://"\) === 0\) d = decodeURIComponent\(')


if __name__ == "__main__":
    unittest.main()
