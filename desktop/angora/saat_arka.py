"""Saat uygulamasının arka ucu (Kronometre + Zamanlayıcı): QML'de 'Saat'.

Zamanlayıcı uygulama kapansa da çalar: bitiş, kullanıcı oturumundaki systemd'ye geçici bir zamanlayıcı birimi olarak
verilir (systemd-run --user --on-active). Süre dolunca /usr/lib/angora/angora-zamanlayici-bitti bildirim gösterir
ve zil çalar. Durum ~/.config/angora/saat.json'da tutulur; uygulama yeniden açılınca kalan süre ve kronometre
kaldığı yerden görünür.
"""
import json
import os
import subprocess
import time

from PySide6.QtCore import QObject, Signal, Slot, Property

DOSYA = os.path.expanduser("~/.config/angora/saat.json")
BITTI = "/usr/lib/angora/angora-zamanlayici-bitti"
ON_EK = "angora-zamanlayici-"


def _oku():
    try:
        with open(DOSYA, encoding="utf-8") as f:
            d = json.load(f)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _sistemctl(*a):
    try:
        subprocess.run(["systemctl", "--user", *a], capture_output=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        pass


class SaatArka(QObject):
    degisti = Signal()
    hata = Signal(str)

    def __init__(self):
        super().__init__()
        self._d = _oku()
        # Süresi geçmiş zamanlayıcı kaydı temizlenir (zil zaten çaldı)
        z = self._d.get("zamanlayici") or {}
        if z.get("bitis") and z["bitis"] < time.time() * 1000:
            self._d["zamanlayici"] = {"sure": z.get("sure", 0)}
            self._yaz()

    def _yaz(self):
        os.makedirs(os.path.dirname(DOSYA), exist_ok=True)
        gecici = DOSYA + ".yeni"
        with open(gecici, "w", encoding="utf-8") as f:
            json.dump(self._d, f, ensure_ascii=False)
        os.replace(gecici, DOSYA)
        self.degisti.emit()

    # ── Zamanlayıcı ── {"sure": toplam ms, "bitis": epoch ms (çalışırken), "kalan": ms (duraklatılmışken)}
    zamanlayici = Property("QVariantMap", lambda s: s._d.get("zamanlayici") or {}, notify=degisti)

    def _birimleri_durdur(self):
        _sistemctl("stop", ON_EK + "*.timer", ON_EK + "*.service")
        _sistemctl("reset-failed", ON_EK + "*")

    def _kur(self, kalan_ms):
        self._birimleri_durdur()
        sn = max(1, int(round(kalan_ms / 1000)))
        birim = ON_EK + str(int(time.time()))
        try:
            r = subprocess.run(["systemd-run", "--user", "--unit=" + birim, "--on-active=%ds" % sn,
                                "--timer-property=AccuracySec=1s",
                                "--description=Saat: zamanlayıcı", BITTI],
                               capture_output=True, text=True, timeout=10)
            ok = r.returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            ok = False
        if not ok:
            self.hata.emit("Zamanlayıcı kurulamadı.")
        return ok

    @Slot(int)
    def zamanlayiciBasla(self, sure_ms):
        if sure_ms <= 0 or not self._kur(sure_ms):
            return
        self._d["zamanlayici"] = {"sure": sure_ms, "bitis": time.time() * 1000 + sure_ms}
        self._yaz()

    @Slot()
    def zamanlayiciDuraklat(self):
        z = self._d.get("zamanlayici") or {}
        if not z.get("bitis"):
            return
        self._birimleri_durdur()
        self._d["zamanlayici"] = {"sure": z.get("sure", 0), "kalan": max(0, z["bitis"] - time.time() * 1000)}
        self._yaz()

    @Slot()
    def zamanlayiciDevam(self):
        z = self._d.get("zamanlayici") or {}
        if not z.get("kalan") or not self._kur(z["kalan"]):
            return
        self._d["zamanlayici"] = {"sure": z.get("sure", 0), "bitis": time.time() * 1000 + z["kalan"]}
        self._yaz()

    @Slot()
    def zamanlayiciIptal(self):
        self._birimleri_durdur()
        z = self._d.get("zamanlayici") or {}
        self._d["zamanlayici"] = {"sure": z.get("sure", 0)}
        self._yaz()

    # ── Kronometre ── {"basla": epoch ms (çalışırken), "birikmis": ms, "turlar": [ms, …]}
    kronometre = Property("QVariantMap", lambda s: s._d.get("kronometre") or {}, notify=degisti)

    @Slot("QVariantMap")
    def kronometreKaydet(self, k):
        self._d["kronometre"] = {"basla": float(k.get("basla") or 0), "birikmis": float(k.get("birikmis") or 0),
                                 "turlar": [float(x) for x in (k.get("turlar") or [])][:500]}
        self._yaz()
