import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from angora.okunus import okunus, parcala, sayi  # noqa: E402


def test_sayi():
    assert sayi(0) == "sıfır"
    assert sayi(11) == "on bir"
    assert sayi(100) == "yüz"
    assert sayi(1000) == "bin"
    assert sayi(2026) == "iki bin yirmi altı"
    assert sayi(1001000) == "bir milyon bin"
    assert sayi(345678) == "üç yüz kırk beş bin altı yüz yetmiş sekiz"


def test_okunus():
    assert okunus("Hava 11°C, nem %65.") == "Hava on bir derece, nem yüzde altmış beş."
    assert okunus("Saat 19:05'te") == "Saat on dokuz sıfır beş'te"
    assert okunus("Saat 20:00.") == "Saat yirmi."
    assert okunus("1.250,50 TL") == "bin iki yüz elli virgül elli lira"
    assert okunus("-3 derece") == "eksi üç derece"
    assert okunus("3.5 GB boş") == "üç virgül beş gigabayt boş"
    assert okunus("**Tamam** 👍 [site](https://ornek.com/a?b=1)") == "Tamam site"
    assert okunus("```\nrm -rf x\n```Bitti.") == "Bitti."
    assert okunus("") == ""


def test_parcala():
    p = parcala("Merhaba. Bugün hava parçalı bulutlu olacak. Akşama yağmur bekleniyor, şemsiye alın.")
    assert p[0].startswith("Merhaba. Bugün") and len(p) == 2
    assert all(len(x) <= 220 for x in parcala("uzun kelime " * 100))
    assert " ".join(parcala("uzun kelime " * 100)).split() == ["uzun", "kelime"] * 100
    assert parcala("...") == [] and parcala("") == []


def test_ses_istemci_yedek(monkeypatch, tmp_path):
    """Model yokken angora-ses kendiliğinden yedek motora düşer."""
    from importlib.machinery import SourceFileLoader
    s = SourceFileLoader("angora_ses", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bin", "angora-ses")).load_module()
    monkeypatch.setattr(s, "DIZIN", str(tmp_path))
    monkeypatch.setattr(s, "SOKET", str(tmp_path / "yok.sock"))
    cagri = []
    monkeypatch.setattr(s, "yedek", lambda m, h: cagri.append(m))
    s.soyle("Merhaba", 100, None)
    assert cagri == ["Merhaba"] and not s.kurulu() and s.secili_ses() is None
    assert abs(s.hiz_carpani(100) - 1.05) < 1e-9 and s.hiz_carpani(200) > s.hiz_carpani(0) > 0
