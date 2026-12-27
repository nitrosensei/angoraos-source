"""Görüşme penceresi arka ucu (angora-gorusme). QML'de 'Gorusme'.

Telefon araması NitroDrop'tadır (org.angoraos.NitroDrop.Telefon1); bu pencere onu gösterir ve yönetir: yanıtla,
kapat, mikrofonu sustur, mikrofon/hoparlör seç, karşı tarafın sesini aç/kıs. Pencere kapansa da görüşme sürer."""
import json
import subprocess
import threading
import time

from PySide6.QtCore import QObject, Property, QTimer, Signal, Slot

from . import ses_aygit

HIZMET = ["org.angoraos.NitroDrop", "/org/angoraos/NitroDrop", "org.angoraos.NitroDrop.Telefon1"]
TEMIZ_MIK = "angora_arama_mik"


def _komut(k, zaman=4):
    try:
        return subprocess.run(k, capture_output=True, text=True, timeout=zaman).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def coz(metin):
    """busctl --json=short (aa{sv} ya da a{sv}) → düz sözlük(ler)"""
    try:
        d = json.loads(metin)["data"][0]
    except (ValueError, KeyError, IndexError, TypeError):
        return None

    def duz(m):
        return {k: v.get("data") if isinstance(v, dict) else v for k, v in m.items()}
    return [duz(x) for x in d] if isinstance(d, list) else duz(d)


def sec_arama(l):
    """Birden çok arama varsa süren, yoksa çalan gösterilir."""
    sira = {"suruyor": 0, "caliyor": 1, "araniyor": 2, "beklemede": 3}
    l = sorted((a for a in l or [] if a.get("durum") in sira), key=lambda a: sira[a["durum"]])
    return l[0] if l else None


def telefon_akisi(nesneler):
    """pw-dump → telefondan gelen sesin (karşı taraf) (akış kimliği, düzeyi 0-1).

    Bu düzey telefonun kendi arama sesidir (HFP hoparlör kazancı, 15 basamak): telefonun ses tuşu buraya yansır, buradan
    değişen telefona gider. Üstüne ayrıca yükseltme YAPILMAZ: telefon sonuna açılınca ses birden patlıyordu."""
    for o in nesneler:
        p = (o.get("info") or {}).get("props") or {}
        if p.get("api.bluez5.profile") == "headset-audio-gateway" and p.get("media.class") == "Stream/Output/Audio":
            v = next((x["volume"] for x in ((o.get("info") or {}).get("params") or {}).get("Props") or []
                      if isinstance(x.get("volume"), (int, float))), 0.0)
            return str(o["id"]), max(0.0, min(1.0, v)) ** (1 / 3)      # kulağın duyduğu ölçek (kübik)
    return "", 0.0


class GorusmeArka(QObject):
    degisti = Signal()
    aygitDegisti = Signal()
    bitti = Signal()
    _geldi = Signal(object)
    _aygit = Signal(object)

    def __init__(self):
        super().__init__()
        self._a = {}                    # gösterilen arama
        self._kisi = {}
        self._aygitlar = {"cikislar": [], "girisler": []}
        self._sessiz = False
        self._duzey = 0.0
        self._akis = ""
        self._elle = 0.0                # kaydırıcı az önce oynadı: eski ölçüm onu geri çekmesin
        self._bos = 0
        self._mesgul = threading.Lock()
        self._geldi.connect(self._isle)
        self._aygit.connect(self._aygit_isle)
        self._saat = QTimer(self)
        self._saat.setInterval(1000)
        self._saat.timeout.connect(self._oku)
        self._saat.start()
        self._oku()

    def _oku(self):
        def calis():
            if not self._mesgul.acquire(blocking=False):
                return
            try:
                l = coz(_komut(["busctl", "--user", "--json=short", "call", *HIZMET, "Aramalar"]))
                self._geldi.emit(l)
                hat = ("", 0.0)
                if sec_arama(l):
                    try:
                        hat = telefon_akisi(json.loads(_komut(["pw-dump"]) or "[]"))
                    except ValueError:
                        pass
                self._aygit.emit((ses_aygit.gorusme_aygitlari(ses_aygit.aygitlar()), hat))
            finally:
                self._mesgul.release()
        threading.Thread(target=calis, daemon=True).start()

    def _isle(self, l):
        a = sec_arama(l)
        if not a:
            self._bos += 1
            if self._bos == 2 and self._a:      # tek seferlik okuma hatası pencereyi kapatmasın
                self._a = {}
                self.degisti.emit()
                self.bitti.emit()
            elif self._bos == 5 and not self._a:
                self.bitti.emit()
            return
        self._bos = 0
        yeni = a.get("kimlik") != self._a.get("kimlik")
        basladi = a.get("durum") == "suruyor" and (yeni or self._a.get("durum") != "suruyor")
        eski = self._a
        self._a = a
        if yeni:
            self._kisi = self._kisi_bul(str(a.get("numara") or ""), str(a.get("ad") or ""))
        if basladi:
            # Pencere görüşmenin ortasında açıldıysa süre telefonun bildirdiği andan sayılır
            bas = float(a.get("baslangic") or 0)
            self._bas = bas if yeni and not eski and 0 < bas <= time.time() else time.time()
        self.degisti.emit()

    def _aygit_isle(self, dh):
        d, (self._akis, duzey) = dh
        if self._akis and abs(duzey - self._duzey) > 0.01 and time.monotonic() > self._elle:
            self._duzey = duzey
            self.degisti.emit()
        if d != self._aygitlar:
            self._aygitlar = d
            self.aygitDegisti.emit()

    @staticmethod
    def _kisi_bul(numara, ad):
        try:
            from .kisi_veri import kisi_bul
            k = kisi_bul(numara) if numara else None
            if k and k.get("ad"):
                return {"ad": k["ad"], "foto": k.get("foto") or ""}
        except Exception:  # noqa: BLE001  (Kişiler kurulu değil ya da defter okunamadı)
            pass
        return {"ad": ad or numara or "Bilinmeyen numara", "foto": ""}

    # ── QML ─────────────────────────────────────────────────────
    ad = Property(str, lambda s: s._kisi.get("ad", ""), notify=degisti)
    foto = Property(str, lambda s: s._kisi.get("foto", ""), notify=degisti)
    durum = Property(str, lambda s: str(s._a.get("durum") or ""), notify=degisti)
    gelen = Property(bool, lambda s: s._a.get("yon") == "gelen", notify=degisti)
    sesBurada = Property(bool, lambda s: bool(s._a.get("ses_bilgisayarda")), notify=degisti)
    bitirilebilir = Property(bool, lambda s: bool(s._a.get("bitirilebilir")), notify=degisti)
    sure = Property(int, lambda s: int(time.time() - s._bas) if s._a.get("durum") == "suruyor" else 0, notify=degisti)
    _bas = 0.0
    sessiz = Property(bool, lambda s: s._sessiz, notify=degisti)
    duzey = Property(float, lambda s: s._duzey, notify=degisti)
    girisler = Property("QVariantList", lambda s: s._aygitlar["girisler"], notify=aygitDegisti)
    cikislar = Property("QVariantList", lambda s: s._aygitlar["cikislar"], notify=aygitDegisti)

    def _cagir(self, uye):
        k = str(self._a.get("kimlik") or "")
        if k:
            threading.Thread(target=lambda: _komut(["busctl", "--user", "call", *HIZMET, uye, "s", k], 15)).start()

    @Slot()
    def yanitla(self):
        self._cagir("AramaYanitla")

    @Slot()
    def kapat(self):
        self._cagir("AramaReddet" if self._a.get("durum") == "caliyor" else "AramaBitir")

    @Slot()
    def sessizDegistir(self):
        self._sessiz = not self._sessiz
        self.degisti.emit()
        self._sustur(self._sessiz)

    @staticmethod
    def _sustur(acik):
        """Karşı tarafa giden ses susar. Yalnız görüşmenin temiz mikrofonu susar; o yoksa seçili mikrofon."""
        def calis():
            var_ = TEMIZ_MIK in _komut(["pactl", "list", "short", "sources"])
            _komut(["pactl", "set-source-mute", TEMIZ_MIK if var_ else "@DEFAULT_SOURCE@", "1" if acik else "0"])
        threading.Thread(target=calis).start()

    @Slot(str)
    def aygitSec(self, kimlik):
        if kimlik.isdigit():
            threading.Thread(target=lambda: (_komut(["wpctl", "set-default", kimlik]), self._oku()), daemon=True).start()

    @Slot(float)
    def duzeyAyarla(self, d):
        self._duzey = max(0.0, min(1.0, float(d)))
        self._elle = time.monotonic() + 2.5
        self.degisti.emit()
        if self._akis:
            k, v = self._akis, self._duzey ** 3
            threading.Thread(target=lambda: _komut(["pw-cli", "s", k, "Props", "{ volume: %.4f }" % v]), daemon=True).start()

    @Slot()
    def birak(self):
        """Pencere kapanıyor: susturma açık kalırsa kullanıcı onu geri açacak yer bulamaz."""
        if self._sessiz:
            self._sustur(False)
