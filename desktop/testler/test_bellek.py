import time

from angora import bellek, ekran_karti


def test_geri_ver_cokmez():
    assert bellek.geri_ver() in (True, False)


def test_dongu_sirayla_calisir_ve_durur(monkeypatch):
    sayac = []
    monkeypatch.setattr(bellek, "geri_ver", lambda: sayac.append(1))
    dur = bellek.kur(anlar=(0.01, 0.02), sik=0.02)
    time.sleep(0.3)
    dur.set()
    assert len(sayac) >= 3
    time.sleep(0.05)
    n = len(sayac)
    time.sleep(0.1)
    assert len(sayac) == n


def test_nvidia_yoksa_yalniz_mesa(tmp_path, monkeypatch):
    mesa = tmp_path / "50_mesa.json"
    mesa.write_text("{}")
    monkeypatch.setattr(ekran_karti, "MESA_EGL", str(mesa))
    assert ekran_karti.mesa_ortam([{"surucu": "amdgpu"}]) == {"__EGL_VENDOR_LIBRARY_FILENAMES": str(mesa)}
    assert ekran_karti.mesa_ortam([{"surucu": "i915"}, {"surucu": "nvidia"}]) == {}
    assert ekran_karti.mesa_ortam([{"surucu": "nouveau"}, {"surucu": ""}]) == {}
    assert ekran_karti.mesa_ortam([]) == {}


def test_mesa_dosyasi_yoksa_dokunulmaz(monkeypatch):
    monkeypatch.setattr(ekran_karti, "MESA_EGL", "/yok/50_mesa.json")
    assert ekran_karti.mesa_ortam([{"surucu": "amdgpu"}]) == {}
