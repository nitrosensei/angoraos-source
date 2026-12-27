"""Şimdi Çalıyor kapağı: yalıtılmış uygulamanın /tmp'sindeki dosya bulunur."""

from angora.araclar import medya_kapagi


def test_flatpak_kapagi_bulunur(tmp_path, monkeypatch):
    monkeypatch.setenv("XDG_RUNTIME_DIR", str(tmp_path))
    d = tmp_path / ".flatpak" / "com.google.Chrome" / "tmp"
    d.mkdir(parents=True)
    (d / ".com.google.Chrome.sinama ç").write_bytes(b"x")
    (tmp_path / ".flatpak" / "com.google.Chrome" / "gizli").write_bytes(b"x")
    assert medya_kapagi("file:///tmp/.com.google.Chrome.sinama%20%C3%A7") == (
        "file://" + str(d) + "/.com.google.Chrome.sinama%20%C3%A7")
    assert medya_kapagi("file:///tmp/yok-boyle-kapak") == ""
    assert not medya_kapagi("file:///tmp/../gizli").startswith("file://" + str(tmp_path))


def test_obur_adresler_degismez():
    for a in ("", "https://ornek.test/k.jpg", "file:///home/x/k.png"):
        assert medya_kapagi(a) == a
