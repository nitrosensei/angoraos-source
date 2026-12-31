"""Wi-Fi: kayıt adı ağ adından farklıyken de bağlanır; eksik eski kayıt bağlantıyı bozmaz."""
import pytest

pytest.importorskip("PySide6")
from angora import servis  # noqa: E402


def sahte(monkeypatch, up=(0, "")):
    cagri = []

    def calistir(k, zaman=0):
        cagri.append(k)
        if "TIMESTAMP,UUID,TYPE" in k:
            return 0, "5:u-eski:802-11-wireless\n9:u-kablo:802-3-ethernet"
        if "802-11-wireless.ssid" in k:
            return 0, "Ev\n"
        if "SECURITY,SSID" in k:
            return 0, "WPA2:Ev\nWPA3:Yeni\\:Ag"
        return up if "up" in k else (0, "")
    monkeypatch.setattr(servis, "calistir", calistir)
    return cagri


def test_kayitli_ag_uuid_ile_acilir(monkeypatch):
    c = sahte(monkeypatch)
    assert servis.wifi_kayitlari() == [("Ev", "u-eski")]
    assert servis.wifi_baglan("Ev", "")[0] == 0 and c[-1][-1] == "u-eski"


def test_yeni_parola_eskiyi_ancak_basarida_siler(monkeypatch):
    c = sahte(monkeypatch)
    assert servis.wifi_baglan("Ev", "12345678")[0] == 0
    assert "wpa-psk" in c[-3] and c[-1][-1] == "u-eski"
    c = sahte(monkeypatch, (4, "Error: Secrets were required, but not provided."))
    k, ileti = servis.wifi_baglan("Ev", "yanlis123")
    assert k and "Parola" in ileti and "u-eski" not in c[-1] and "delete" in c[-1]


def test_yalniz_wpa3(monkeypatch):
    c = sahte(monkeypatch)
    servis.wifi_baglan("Yeni:Ag", "12345678")
    assert any("sae" in k for k in c)
