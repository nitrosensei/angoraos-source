"""Electron pencere düğmeleri: tema eşi (angora-uygulama-uyum), ortam değişkeni (servis) ve simge/modül dosyaları."""
import ctypes
import os
import pathlib
import platform
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

import pytest
from test_fan import betik

ELECTRON = pathlib.Path(__file__).resolve().parents[1] / "electron"


@pytest.fixture
def uyum(tmp_path, monkeypatch):
    monkeypatch.setenv("HOME", str(tmp_path))
    return betik("angora-uygulama-uyum")


def test_tema_esi(uyum, tmp_path):
    kok = tmp_path / ".local/share/themes"
    (kok / "AngoraOS-1/gtk-3.0").mkdir(parents=True)
    (kok / "AngoraOS-1/gtk-3.0/gtk.css").write_text("x")
    uyum.electron_tema_esi()
    uyum.electron_tema_esi()                                     # ikinci kez sorunsuz
    assert (kok / "Breeze-AngoraOS-1/gtk-3.0/gtk.css").read_text() == "x"
    assert os.readlink(kok / "Breeze-AngoraOS-2") == "AngoraOS-2"


def test_tema_esi_kullanicininkine_dokunmaz(uyum, tmp_path):
    d = tmp_path / ".local/share/themes/Breeze-AngoraOS-1"
    d.mkdir(parents=True)
    uyum.electron_tema_esi()
    assert d.is_dir() and not d.is_symlink()


def test_cocuk_ortami(monkeypatch):
    servis = pytest.importorskip("angora.servis")
    monkeypatch.setattr(servis.glob, "glob", lambda d: ["var"] if "gtk-3.0/modules" in d else [])
    monkeypatch.setenv("GTK_MODULES", "gail:atk-bridge")
    assert servis.cocuk_ortami()["GTK_MODULES"] == "gail:atk-bridge:angora-electron"
    monkeypatch.setenv("GTK_MODULES", "angora-electron")
    assert servis.cocuk_ortami()["GTK_MODULES"] == "angora-electron"
    monkeypatch.delenv("GTK_MODULES")
    monkeypatch.setattr(servis.glob, "glob", lambda d: [])       # modül kurulu değil
    assert "GTK_MODULES" not in servis.cocuk_ortami()


def test_simgeler():
    """GTK simgesel SVG'de path/rect/circle/ellipse dolgusunu yazı rengiyle ezer: renk yalnız çizgide olmalı."""
    for ad in ("close", "minimize", "maximize", "restore"):
        kok = ET.parse(ELECTRON / f"simge/window-{ad}-symbolic.svg").getroot()
        assert [e.tag.split("}")[-1] for e in kok if isinstance(e.tag, str)] == ["line"]
        assert re.fullmatch(r"#[0-9A-F]{6}", kok[-1].get("stroke"))


@pytest.mark.skipif(not shutil.which("gcc"), reason="gcc yok")
def test_modul_derlenir(tmp_path):
    so = tmp_path / "m.so"
    subprocess.run(["gcc", "-shared", "-fPIC", "-Wall", "-Wextra", "-Werror", "-o", so, ELECTRON / "angora-electron.c"],
                   check=True)
    m = ctypes.CDLL(str(so), mode=os.RTLD_LAZY)
    assert m.gtk_module_init and m.gtk_module_display_init


# Gömülü simgeler (electron/simge.h): Chromium'un kayıt düzenini taklit eden küçük bir program
SIMGE_PROGRAMI = r"""
#define _GNU_SOURCE
#include <stdio.h>
#include "simge.h"
#ifndef TUVAL
#define TUVAL 28
#endif
#ifndef DORDUNCU
#define DORDUNCU "kWindowControlRestoreOldIcon"
#endif
static const Oge kapat[] = {{.k = TUVAL}, {.f = 24}, {.k = 7}, {.f = 23}, {.f = 3.22f}, {.k = 11}, {.f = 20.78f},
                            {.f = 1}, {.k = 11}, {.f = 12}, {.f = 9.78f}, {.k = 27}};
static const Rep rep[] = {{kapat, 12}};
static const char ad[4][64] = {"kWindowControlCloseOldIcon", "kWindowControlMinimizeOldIcon",
                               "kWindowControlMaximizeOldIcon", DORDUNCU};
static const char dolgu[1 << 16] = "kWindowControl";
__attribute__((used)) static const Simge s[] = {{rep, 1, ad[0]}, {rep, 1, ad[1]}, {rep, 1, ad[2]}, {rep, 1, ad[3]},
                                                {rep, 1, dolgu}};
int main(void)
{
    const volatile Simge *v = s;
    int r = simgeleri_boya();
    printf("%d", r);
    for (int i = 0; i < 5; i++)
        printf(" %d", v[i].rep == rep ? 0 : (int)v[i].rep->yol[4].f);
    return 0;
}
"""


@pytest.mark.skipif(not shutil.which("gcc") or platform.machine() != "x86_64", reason="gcc/x86_64 yok")
@pytest.mark.parametrize("bayrak, beklenen", [
    ([], f"1 {0xFF} {0xFE} {0x28} {0x28} 0"),                    # dördü boyanır, başka simgeye dokunulmaz
    (["-DTUVAL=29"], "0 0 0 0 0 0"),                             # komut numaraları değişmiş
    (['-DDORDUNCU="kWindowControlYeniIcon"'], "0 0 0 0 0 0"),    # kayıtlardan biri yok
    (['-DDORDUNCU="kWindowControlCloseOldIcon"'], "0 0 0 0 0 0"),   # aynı ad iki kez
])
def test_gomulu_simgeler(tmp_path, bayrak, beklenen):
    (tmp_path / "p.c").write_text(SIMGE_PROGRAMI)
    subprocess.run(["gcc", "-O1", "-fPIE", "-pie", "-Wl,-z,relro,-z,now", "-Wall", "-Werror", *bayrak, "-I", ELECTRON,
                    "-o", tmp_path / "p", tmp_path / "p.c"], check=True)
    c = subprocess.run([tmp_path / "p"], capture_output=True, text=True, check=True)
    assert c.stdout == beklenen


def test_flatpak_electron_izinleri(uyum, tmp_path, monkeypatch):
    modul = tmp_path / "m.so"
    monkeypatch.setattr(uyum, "ELECTRON_MODUL", str(modul))
    assert uyum.flatpak_electron_izinleri("") == []              # modül kurulu değil
    modul.write_bytes(b"1")
    kopya = tmp_path / ".local/share/angora-gtk/libangora-electron.so"
    izin = ["--filesystem=xdg-data/angora-gtk:ro", f"--env=GTK_MODULES={kopya}"]
    assert uyum.flatpak_electron_izinleri("") == izin
    assert kopya.read_bytes() == b"1"
    modul.write_bytes(b"2")                                      # sistem güncellendi
    assert uyum.flatpak_electron_izinleri(f"[Environment]\nGTK_MODULES={kopya}\n") == izin
    assert kopya.read_bytes() == b"2"
    assert uyum.flatpak_electron_izinleri("[Environment]\nGTK_MODULES=benim\n") == []


def test_flatpak_ayarla_bir_kez(uyum, tmp_path, monkeypatch):
    modul = tmp_path / "m.so"
    modul.write_bytes(b"1")
    monkeypatch.setattr(uyum, "ELECTRON_MODUL", str(modul))
    monkeypatch.setattr(uyum.shutil, "which", lambda ad: "/usr/bin/flatpak")
    cagri = []
    monkeypatch.setattr(uyum.subprocess, "run", lambda a, **k: cagri.append(a))
    uyum.flatpak_ayarla()
    assert "--filesystem=xdg-data/themes:ro" in cagri[0] and "--filesystem=xdg-data/angora-gtk:ro" in cagri[0]
    d = tmp_path / ".local/share/flatpak/overrides"
    d.mkdir(parents=True)
    (d / "global").write_text("[Context]\nfilesystems=" + ";".join(a.split("=", 1)[1] for a in cagri[0] if "filesystem" in a)
                              + "\n\n[Environment]\n" + next(a for a in cagri[0] if "--env" in a)[6:] + "\n")
    uyum.flatpak_ayarla()
    assert len(cagri) == 1
