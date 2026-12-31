"""Yeniden yüklemeden sonra eksik uygulamalar: eski sistemden bulma, paketi yeniden oluşturma, depo kaydı."""
import importlib.machinery
import importlib.util
import os
import subprocess

from angora import geri_arka

_Y = os.path.join(os.path.dirname(__file__), "../bin/angora-uygulama-geri")
_l = importlib.machinery.SourceFileLoader("uygulama_geri", _Y)
G = importlib.util.module_from_spec(importlib.util.spec_from_loader("uygulama_geri", _l))
_l.exec_module(G)


def _yaz(kok, yol, metin):
    y = kok / yol
    y.parent.mkdir(parents=True, exist_ok=True)
    y.write_text(metin)
    return y


def _stanza(ad, ek=""):
    return ("Package: %s\nStatus: install ok installed\nMaintainer: D <d@d>\nArchitecture: all\nVersion: 1.0\n%s"
            "Description: d\n uzun\n\n" % (ad, ek))


def _eski(tmp_path):
    k = tmp_path / "eski"
    _yaz(k, "var/lib/dpkg/status", _stanza("oyun", "Conffiles:\n /etc/oyun.conf 0123\n /etc/yok.conf 0123 obsolete\n")
         + "".join(_stanza(a) for a in ("kitaplik", "onceden", "angora-masaustu", "duran", "arac")))
    adlar = ("oyun", "kitaplik", "angora-masaustu", "duran", "arac")
    _yaz(k, "var/log/dpkg.log", "".join("2026-12-24 10:00:00 install %s:all <none> 1.0\n" % a for a in adlar))
    _yaz(k, "var/lib/apt/extended_states", "Package: kitaplik\nArchitecture: amd64\nAuto-Installed: 1\n\n")
    for a in (*adlar, "onceden"):
        _yaz(k, "usr/share/applications/%s.desktop" % a, "[Desktop Entry]\nType=Application\nName=%s\nName[tr]=%s TR\n%s"
             % (a, a, "NoDisplay=true\n" if a == "arac" else ""))
        _yaz(k, "var/lib/dpkg/info/%s.list" % a, "/.\n/usr\n/usr/share\n/usr/share/applications\n/usr/share/applications/%s.desktop\n%s"
             % (a, "/etc\n/etc/oyun.conf\n/usr/bin\n/usr/bin/oyun\n/usr/bin/kayip\n" if a == "oyun" else ""))
    _yaz(k, "etc/oyun.conf", "kullanıcının ayarı\n")
    _yaz(k, "usr/bin/oyun.asil", "asıl\n").chmod(0o755)
    _yaz(k, "usr/bin/oyun", "yönlendirilen\n")
    _yaz(k, "var/lib/dpkg/diversions", "/usr/bin/oyun\n/usr/bin/oyun.asil\n:\n")
    _yaz(k, "var/lib/dpkg/info/oyun.postinst", "#!/bin/sh\nexit 0\n")
    return k


def test_yalniz_kullanicinin_eksik_uygulamalari(tmp_path):
    k = _eski(tmp_path)
    y = tmp_path / "yeni"
    _yaz(y, "var/lib/dpkg/status", _stanza("duran"))
    # kitaplik bağımlılık, onceden ISO'dan, angora-masaustu korumalı, duran zaten kurulu, arac menüde görünmüyor
    assert [(u["paket"], u["ad"]) for u in G.eksikler(str(k), str(y))] == [("oyun", "oyun TR")]


def test_paket_yeniden_olusur(tmp_path):
    k = _eski(tmp_path)
    (tmp_path / "h").mkdir()
    deb = G.paketle(str(k), G.paketler(str(k))["oyun"], str(tmp_path / "h"))
    b = subprocess.run(["dpkg-deb", "-f", deb], capture_output=True, text=True, check=True).stdout
    assert "Package: oyun" in b and "Status" not in b and "Conffiles" not in b
    c = tmp_path / "c"
    subprocess.run(["dpkg-deb", "-R", deb, str(c)], check=True)
    assert (c / "etc/oyun.conf").read_text() == "kullanıcının ayarı\n"
    assert (c / "DEBIAN/conffiles").read_text() == "/etc/oyun.conf\n"
    assert (c / "usr/bin/oyun").read_text() == "asıl\n"
    assert os.access(c / "DEBIAN/postinst", os.X_OK)


def test_mutlak_baglantiyla_disari_cikilmaz(tmp_path):
    k = _eski(tmp_path)
    dis = tmp_path / "dis"
    _yaz(dis, "gizli", "x")
    (k / "opt").symlink_to(dis)
    with open(k / "var/lib/dpkg/info/oyun.list", "a") as f:
        f.write("/opt/gizli\n")
    (tmp_path / "h").mkdir()
    deb = G.paketle(str(k), G.paketler(str(k))["oyun"], str(tmp_path / "h"))
    assert "gizli" not in subprocess.run(["dpkg-deb", "-c", deb], capture_output=True, text=True).stdout


def test_yalniz_ilgili_depo_tasinir(tmp_path):
    k, y = _eski(tmp_path), tmp_path / "yeni"
    (y / "etc/apt/sources.list.d").mkdir(parents=True)
    _yaz(k, "etc/apt/sources.list.d/oyun.list", "deb [signed-by=/etc/apt/keyrings/oyun.asc] https://ornek.org/apt stable main\n")
    _yaz(k, "etc/apt/sources.list.d/baska.list", "deb https://baska.org/apt stable main\n")
    _yaz(k, "etc/apt/keyrings/oyun.asc", "anahtar")
    _yaz(k, "var/lib/apt/lists/ornek.org_apt_dists_stable_main_binary-amd64_Packages", "Package: oyun\nVersion: 1\n")
    _yaz(k, "var/lib/apt/lists/baska.org_apt_dists_stable_main_binary-amd64_Packages", "Package: baska\nVersion: 1\n")
    G.depolari_tasi(str(k), {"oyun"}, str(y))
    assert os.listdir(y / "etc/apt/sources.list.d") == ["oyun.list"]
    assert (y / "etc/apt/keyrings/oyun.asc").read_text() == "anahtar"


def test_sonuc_satirlari():
    assert geri_arka.sonuclar("pmstatus:x:10:y\n\nSONUC a tamam\n\nSONUC b hata\n") == {"a": True, "b": False}
