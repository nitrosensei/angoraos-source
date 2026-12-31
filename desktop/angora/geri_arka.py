"""Yeniden yüklemeden sonra eksik uygulamaları geri getirme penceresi (bin/angora-uygulama-geri)."""
import json
import re

from PySide6.QtCore import Property, QObject, QProcess, Signal, Slot

from .servis import yetkili

LISTE = "/var/lib/angora-geri/liste.json"
YONETICI = "/usr/lib/angora/angora-yonetici"


def liste_oku(yol=LISTE):
    try:
        with open(yol, encoding="utf-8") as f:
            l = json.load(f).get("uygulamalar")
    except (OSError, ValueError, AttributeError):
        return []
    return [u for u in l or [] if isinstance(u, dict) and u.get("paket") and u.get("ad")]


def sonuclar(metin):
    """{"paket": True|False} — "SONUC paket tamam|hata" satırları."""
    return {p: d == "tamam" for p, d in re.findall(r"^SONUC (\S+) (tamam|hata)\s*$", metin, re.M)}


class GeriArka(QObject):
    ilerleme = Signal(int, str)
    bitti = Signal("QVariantList", str)            # kurulamayanların adları, hata iletisi (hiç başlamadıysa)

    def __init__(self):
        super().__init__()
        self._liste = liste_oku()
        self._surec = None

    liste = Property("QVariantList", lambda s: s._liste, constant=True)

    @Slot("QStringList")
    def kur(self, paketler):
        if self._surec or not paketler:
            return
        komut = yetkili([YONETICI, "onceki-uygulamalar", *paketler])
        s = self._surec = QProcess(self)
        s.setProcessChannelMode(QProcess.MergedChannels)
        cikti = []

        def oku():
            m = bytes(s.readAll()).decode(errors="replace")
            cikti.append(m)
            apt = re.findall(r"^(dl|pm)status:[^:]*:(\d+(?:\.\d+)?):", m, re.M)
            if apt:
                tur, oran = apt[-1][0], float(apt[-1][1])
                self.ilerleme.emit(int(oran / 2 if tur == "dl" else 50 + oran / 2), tur)

        def son(kod, _durum):
            oku()
            r = sonuclar("".join(cikti))
            self._surec = None
            if r:
                self.bitti.emit([u["ad"] for u in self._liste if r.get(u["paket"]) is False], "")
            else:
                self.bitti.emit([], "yetki" if kod in (126, 127) else "hata")
        s.readyRead.connect(oku)
        s.finished.connect(son)
        s.start(komut[0], komut[1:])
        s.closeWriteChannel()
