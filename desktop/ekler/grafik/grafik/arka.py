"""Ekran Kartı uygulamasının QML arka ucu ('Grafik')."""
import json
import os
import subprocess

from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot

from angora import servis
from angora.araclar import calistir
from angora.servis import arka

from . import ayar, kart, oyun

DIZIN = "/usr/lib/angora-grafik/"
KAYIT = "/var/lib/angora/grafik.json"
CANLI = "/run/angora-grafik.json"
SURE = 15                                                # hız/voltaj denemesinde onay süresi (sn)
GECMIS = ("kullanim", "sicaklik", "guc", "saat", "fan")


def _json(yol):
    try:
        with open(yol, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def ekranlar_coz(metin):
    """kscreen-doctor -j → değişken yenileme (VRR) destekleyen ve desteklemeyen açık ekranlar."""
    try:
        liste = json.loads(metin)["outputs"]
    except (ValueError, KeyError, TypeError):
        return []
    s = []
    for o in liste:
        if not (o.get("connected") and o.get("enabled")):
            continue
        m = next((x for x in o.get("modes", []) if x.get("id") == o.get("currentModeId")), {})
        b = m.get("size", {})
        s.append({"ad": o["name"], "en": b.get("width", 0), "boy": b.get("height", 0), "hz": round(m.get("refreshRate", 0)),
                  "vrrVar": "vrrPolicy" in o, "vrr": o.get("vrrPolicy", 0), "hdrVar": "hdr" in o, "hdr": bool(o.get("hdr"))})
    return s


class GrafikArka(QObject):
    degisti = Signal()
    olcumDegisti = Signal()
    oyunDegisti = Signal()
    ekranDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._kartlar, self._secili = kart.kartlar(), 0
        self._yetenek, self._olcum, self._gecmis = {}, {}, {}
        self._hata, self._mesgul, self._kalan, self._okunuyor, self._od_kapatildi = "", False, 0, False, False
        self._kayitli = {}
        self._oyun, self._ekranlar = oyun.oku(), []
        self._yenile_kart()
        self._zaman = QTimer(self)
        self._zaman.setInterval(1000)
        self._zaman.timeout.connect(self._tik)
        self._zaman.start()
        self._geri = QTimer(self)
        self._geri.setInterval(1000)
        self._geri.timeout.connect(self._say)
        self._tik()
        self.ekranOku()

    @property
    def _k(self):
        return self._kartlar[self._secili] if self._kartlar else None

    def _yenile_kart(self):
        if not self._k:
            return
        self._yetenek = self._k.yetenek()
        d = _json(CANLI) or _json(KAYIT)
        self._ham = d.get(self._k.kimlik, {}) if isinstance(d.get(self._k.kimlik, {}), dict) else {}
        self._ayar = ayar.duzelt(self._ham, self._yetenek)
        for a, v in (self._ham.get("fabrika") or {}).items():    # sürücü ayarlıyken fabrika değerini göstermez
            if self._yetenek.get(a) and isinstance(v, int):
                self._yetenek[a][2] = v
        self._kayitli = dict(self._ayar)

    # ── Ölçüm ──
    def _tik(self):
        k = self._k
        if not k or self._okunuyor:
            return
        self._okunuyor = True
        arka(lambda: (k.kimlik, None if k.uykuda() else k.olc()), self._olculdu)

    def _olculdu(self, s):
        self._okunuyor = False
        if not s or not self._k or s[0] != self._k.kimlik:
            return
        self._olcum = s[1] or {}
        for a in GECMIS:
            g = self._gecmis.setdefault((s[0], a), [])
            g.append(max(0, self._olcum.get(a, 0)))
            del g[:-60]
        self.olcumDegisti.emit()

    @Slot(bool)
    def izle(self, acik):
        """Pencere görünmüyorken kart okunmaz."""
        self._zaman.start() if acik else self._zaman.stop()

    @Property("QVariantMap", notify=olcumDegisti)
    def olcum(self):
        k = self._k
        return {**self._olcum, "uyku": bool(k and not self._olcum),
                "gecmis": {a: list(self._gecmis.get((k.kimlik, a), [])) if k else [] for a in GECMIS}}

    # ── Kart ve ayar ──
    @Property("QVariantMap", notify=degisti)
    def durum(self):
        k = self._k
        return {"var": bool(k), "marka": k.marka if k else "", "ad": k.ad if k else "", "kartlar": [x.ad for x in self._kartlar],
                "secili": self._secili, "hata": self._hata, "mesgul": self._mesgul, "kalan": self._kalan,
                "denendi": bool(k and k.marka == "amd"), "guvenli": bool(k and self._ham.get("guvenli")), "od": self._od()}

    def _od(self):
        if not self._k or self._k.marka != "amd":
            return ""
        return kart.od_durumu(self._yetenek.get("odKapali"), os.path.exists(kart.OD_DOSYA), self._od_kapatildi)

    @Property("QVariantMap", notify=degisti)
    def yetenek(self):
        return self._yetenek

    @Property("QVariantMap", notify=degisti)
    def ayar(self):
        return self._ayar if self._k else dict(ayar.VARSAYILAN)

    @Property("QVariantList", notify=degisti)
    def profiller(self):
        if not self._yetenek.get("profil"):
            return []
        var = kart.profil_coz(kart.oku(self._k.d + "/pp_power_profile_mode"))
        return [{"ad": a, "deger": p} for p, a in ayar.PROFILLER.items() if p in var]

    @Slot(int)
    def kartSec(self, i):
        if 0 <= i < len(self._kartlar) and not self._kalan and not self._mesgul:
            self._secili, self._olcum = i, {}
            self._yenile_kart()
            self.degisti.emit()
            self._tik()

    @Slot(str)
    def kipSec(self, kip):
        if kip == "ozel":
            self.uygula({**self._ayar, "kip": "ozel"})
        else:
            self.uygula({**ayar.hazir(kip, self._yetenek), "egri": self._ayar["egri"]})

    @Slot("QVariantMap")
    def uygula(self, yeni):
        """Özel ayar. Saat ve voltaj değişiyorsa 15 sn içinde onaylanmazsa geri alınır."""
        if not self._k or self._mesgul or self._kalan:
            return
        a = ayar.duzelt(json.loads(json.dumps(yeni)), self._yetenek)
        riskli = ayar.riskli_mi(a, self._kayitli)

        def bitti(hata):
            self._mesgul = False
            self._hata = hata
            if hata:
                self._yardimci(["geri"], None, lambda _h: self._tazele())
                return
            self._ayar = a
            self._ham = {}
            if riskli:
                self._kalan = SURE
                self._geri.start()
            else:
                self.kaydet()
            self.degisti.emit()
        self._yardimci(["dene", self._k.kimlik], json.dumps(a), bitti)

    def _tazele(self):
        self._mesgul = False
        self._yenile_kart()
        self.degisti.emit()

    def _yardimci(self, argumanlar, girdi, sonra, ad="grafik-yardimci", zaman=60):
        self._mesgul = True
        self.degisti.emit()

        def is_():
            try:
                r = subprocess.run(["pkexec", DIZIN + ad, *argumanlar], input=girdi or "", capture_output=True, text=True, timeout=zaman)
            except (OSError, subprocess.SubprocessError):
                return "Ayar uygulanamadı."
            return "" if r.returncode == 0 else (r.stderr.strip().splitlines() or ["Ayar uygulanamadı."])[-1][:200]
        arka(is_, sonra)

    def _say(self):
        self._kalan -= 1
        if self._kalan <= 0:
            self.geriAl()
        else:
            self.degisti.emit()

    @Slot()
    def kaydet(self):
        self._geri.stop()
        self._kalan = 0

        def bitti(hata):
            self._mesgul, self._hata = False, hata
            if not hata:
                self._kayitli = dict(self._ayar)
            self.degisti.emit()
        self._yardimci(["kaydet"], None, bitti)

    @Slot()
    def geriAl(self):
        self._geri.stop()
        self._kalan = 0

        def bitti(hata):
            self._hata = hata
            self._tazele()
        self._yardimci(["geri"], None, bitti)

    @Slot(bool)
    def hizAsirtma(self, ac):
        def bitti(hata):
            self._mesgul, self._hata, self._od_kapatildi = False, hata, not hata and not ac
            self.degisti.emit()
        self._yardimci(["ac" if ac else "kapat"], None, bitti, "grafik-hizasirtma", 600)

    # ── Oyun ──
    @Property("QVariantMap", notify=oyunDegisti)
    def oyun(self):
        return {**self._oyun, **oyun.var(), "masaustu": hasattr(servis, "oyun_ortami")}

    @Slot("QVariantMap")
    def oyunVer(self, d):
        try:
            self._oyun = oyun.yaz({**self._oyun, **json.loads(json.dumps(d))})
        except OSError:
            self._hata = "Oyun ayarı kaydedilemedi."
            self.degisti.emit()
        self.oyunDegisti.emit()

    # ── Ekranlar ──
    @Property("QVariantList", notify=ekranDegisti)
    def ekranlar(self):
        return self._ekranlar

    @Slot()
    def ekranOku(self):
        def bitti(s):
            self._ekranlar = ekranlar_coz(s[1]) if s and s[0] == 0 else []
            self.ekranDegisti.emit()
        arka(lambda: calistir(["kscreen-doctor", "-j"], zaman=8), bitti)

    @Slot(str, int)
    def vrrVer(self, ekran, v):
        if any(e["ad"] == ekran and e["vrrVar"] for e in self._ekranlar) and v in (0, 1, 2):
            arka(lambda: calistir(["kscreen-doctor", "output.%s.vrrpolicy.%s" % (ekran, ("never", "always", "automatic")[v])], zaman=12),
                 lambda _s: self.ekranOku())
