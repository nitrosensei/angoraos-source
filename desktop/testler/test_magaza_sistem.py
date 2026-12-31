"""Mağaza: .deb ile kurulu uygulama Flathub sayfasında da kurulu görünür (forum 67)."""
import pytest

pytest.importorskip("PySide6")
from angora import magaza_arka as m  # noqa: E402


def satir(kimlik, paket, gizli=False):
    return {"id": kimlik, "ad": kimlik, "paket": paket, "gizli": gizli, "korumali": False, "yol": "/x/" + kimlik}


SISTEM = [satir("microsoft-edge", "microsoft-edge-stable"), satir("com.microsoft.Edge", "microsoft-edge-stable", True),
          satir("google-chrome", "google-chrome-stable"), satir("steam", "steam-launcher"), satir("notlar", "baska-notlar")]


def test_eslesme():
    bul = lambda k, a={}: (m.sistemde_bul(k, SISTEM, a) or {}).get("id")  # noqa: E731
    assert bul("com.microsoft.Edge") == "com.microsoft.Edge"      # kimlik aynı (gizli kayıt da sayılır)
    assert bul("com.google.Chrome") == "google-chrome"            # bilinen paket adı
    assert bul("org.x.Steam", {"org.x.steam": ["steam"]}) == "steam"
    assert bul("org.baska.Notlar") is None                        # ad benzerliği yetmez
    assert m.sistemde_bul("org.x.Y", [satir("a", "")], {}) is None


def test_appstream(tmp_path):
    (tmp_path / "a.metainfo.xml").write_text('<component><id>com.valvesoftware.Steam.desktop</id>'
                                             '<launchable type="desktop-id">steam.desktop</launchable></component>')
    (tmp_path / "b.metainfo.xml").write_text("<component><id>org.font</id></component>")
    assert m.appstream_kayitlari(str(tmp_path)) == {"com.valvesoftware.steam": ["steam"]}


def test_ayni_paketin_ikinci_kaydi_gizli(monkeypatch):
    from angora import araclar
    u = lambda k, ad, g=False: {"id": k, "ad": ad, "aciklama": "", "yol": "/usr/share/applications/%s.desktop" % k, "gizli": g}  # noqa: E731
    monkeypatch.setattr(araclar, "uygulamalar", lambda gizlileri_de=False: [u("microsoft-edge", "Microsoft Edge"),
                        u("com.microsoft.Edge", "Microsoft Edge"), u("bleachbit", "BleachBit"), u("bleachbit-root", "BleachBit as Administrator")])

    def calistir(k, zaman=0):
        if k[0] == "dpkg":
            return 0, "\n".join("%s: %s" % ("edge" if "dge" in y else "bleachbit", y) for y in k[2:])
        return 0, "edge\t1\nbleachbit\t2"
    monkeypatch.setattr(m, "calistir", calistir)
    assert [x["id"] for x in m.sistem_uygulamalari() if not x["gizli"]] == ["microsoft-edge", "bleachbit", "bleachbit-root"]
