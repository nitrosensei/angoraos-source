from angora.ayar_arka import kalinti_ayristir

BENZETIM = """NOTE: This is only a simulation!
Reading package lists...
The following packages will be REMOVED:
  linux-image-6.12.38+deb13-amd64* libfoo1*
0 upgraded, 0 newly installed, 2 to remove and 0 not upgraded.
Purg linux-image-6.12.38+deb13-amd64 [6.12.38-1]
Remv libfoo1 [1.2-3]
Remv linux-image-6.12.38+deb13-amd64 [6.12.38-1]
"""


def test_kalinti_ayristir():
    assert kalinti_ayristir(BENZETIM) == ["linux-image-6.12.38+deb13-amd64", "libfoo1"]
    assert kalinti_ayristir("") == []
