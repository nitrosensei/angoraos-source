import os

from angora import hafif

MEMINFO_4GB = "MemTotal:        3884512 kB\nMemFree:          812344 kB\nMemAvailable:    2101112 kB\n"
MEMINFO_8GB = "MemTotal:        7980020 kB\nMemAvailable:    5101112 kB\n"


def test_ram_mb():
    assert hafif.ram_mb(MEMINFO_4GB) == 3793
    assert hafif.ram_mb(MEMINFO_8GB) == 7792
    assert hafif.ram_mb("bozuk") == 0
    assert hafif.ram_mb("MemTotal: x kB") == 0


def test_onerilir_esik():
    assert hafif.onerilir(1900)          # 2 GB
    assert hafif.onerilir(3793)          # 4 GB (çekirdeğe görünen)
    assert hafif.onerilir(4608)
    assert not hafif.onerilir(4609)
    assert not hafif.onerilir(7792)      # 8 GB
    assert not hafif.onerilir(0)         # okunamadı → önerme


def test_animasyon_carpani():
    assert hafif.animasyon_carpani({}) == "1"
    assert hafif.animasyon_carpani({"hafif_kip": True}) == "0"
    assert hafif.animasyon_carpani({"hareket_azalt": True}) == "0"
    assert hafif.animasyon_carpani({"hafif_kip": False, "hareket_azalt": False}) == "1"
    assert hafif.animasyon_carpani({"hafif_kip": "evet"}) == "1"      # yalnız gerçek true


def test_kwin_eklentileri_hafif_hepsi_kapali():
    d = hafif.kwin_eklentileri({"hafif_kip": True, "kucultme_efekti": 1})
    assert set(d.values()) == {"false"}
    for e in hafif.AGIR_EFEKTLER + ["magiclampEnabled", "squashEnabled", "kwin4_effect_squashEnabled"]:
        assert d[e] == "false"


def test_kwin_eklentileri_kapaninca_kullanici_secimi_geri_gelir():
    cin = hafif.kwin_eklentileri({"hafif_kip": False})
    assert cin["blurEnabled"] == "true" and cin["magiclampEnabled"] == "true" and cin["squashEnabled"] == "false"
    sikistir = hafif.kwin_eklentileri({"hafif_kip": False, "kucultme_efekti": 1})
    assert sikistir["magiclampEnabled"] == "false" and sikistir["squashEnabled"] == "true"
    assert sikistir["kwin4_effect_squashEnabled"] == "true"
    bozuk = hafif.kwin_eklentileri({"kucultme_efekti": "x"})
    assert bozuk["magiclampEnabled"] == "true"


def test_baloo_yalniz_biz_durdurduysak_acilir(monkeypatch):
    monkeypatch.setattr(hafif, "baloo_komutu", lambda: "/usr/bin/balooctl6")
    assert hafif.baloo_islemi(True, {}) == (["/usr/bin/balooctl6", "disable"], True)
    assert hafif.baloo_islemi(False, {"hafif_baloo": True}) == (["/usr/bin/balooctl6", "enable"], False)
    assert hafif.baloo_islemi(False, {}) == (None, False)
    monkeypatch.setattr(hafif, "baloo_komutu", lambda: None)
    assert hafif.baloo_islemi(True, {}) == (None, False)


def test_sistem_plani_tersinir():
    ac, kapa = hafif.sistem_plani(True), hafif.sistem_plani(False)
    assert set(ac["yaz"]) == set(kapa["sil"])          # açınca yazılan her dosya kapatınca silinir
    assert ac["kapat"] == kapa["ac"]
    assert "zram-size = min(ram, 8192)" in ac["yaz"][hafif.ZRAM_DOSYASI]
    assert "OnUnitActiveSec=\nOnUnitActiveSec=7d" in ac["yaz"][hafif.ZAMANLAYICI_DOSYALARI[0]]


def test_sistem_dosyalari_ac_kapa(tmp_path):
    kok = str(tmp_path)
    os.makedirs(os.path.join(kok, "etc", "angora"))
    open(os.path.join(kok, "etc", "angora", "guncelleme.conf"), "w").close()
    assert not hafif.sistem_acik_mi(kok)
    degisen = hafif.sistem_dosyalari_uygula(True, kok)
    assert hafif.ZRAM_DOSYASI in degisen and hafif.sistem_acik_mi(kok)
    with open(os.path.join(kok, hafif.ZRAM_DOSYASI.lstrip("/")), encoding="utf-8") as f:
        assert f.read() == hafif.ZRAM_ICERIK
    assert hafif.sistem_dosyalari_uygula(True, kok) == []          # ikinci kez: değişiklik yok
    hafif.sistem_dosyalari_uygula(False, kok)
    assert not hafif.sistem_acik_mi(kok)
    assert not os.path.exists(os.path.join(kok, "etc", "systemd", "zram-generator.conf.d"))   # boş .d gider
    assert os.path.exists(os.path.join(kok, "etc", "angora", "guncelleme.conf"))              # başkası kalır
    assert os.path.isdir(os.path.join(kok, "etc", "angora"))


def test_main_kullanim():
    assert hafif.main(["hafif", "yanlis"]) == 2
    assert hafif.main(["hafif", "sistem", "2"]) == 2
