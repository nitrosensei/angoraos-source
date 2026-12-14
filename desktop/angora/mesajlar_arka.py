"""Mesajlar arka ucu (QML'de 'Mesajlar'): Matrix sohbetleri + telefonun SMS'leri tek listede, iMessage gibi.

Matrix (mavi baloncuk): mesajlar_matrix.MatrixHesap, Sistem Ayarları → İnternet Hesapları'ndaki her Matrix hesabı için.
SMS (yeşil baloncuk): mesajlar_sms.NitroSms, NitroDrop telefon bağlantısıyla (Ayarlar → NitroDrop → Telefon) bağlı telefon üzerinden.
Kişi adları ve fotoğrafları Kişiler'den (kisi_veri.kisi_bul) gelir.

Konuşma kimlikleri: "m|<hesap>|<oda>" (Matrix), "s|<cihaz>|<konu>" (SMS).
Okunmamış toplamı: 'okunmamis' özelliği + com.canonical.Unity.LauncherEntry (Dock rozeti standardı)."""
import os
import re
import shutil
import time
import urllib.parse

from PySide6.QtCore import (QObject, Signal, Slot, Property, QAbstractListModel, QModelIndex, Qt, QTimer, QByteArray,
                            QUrl)

from . import pim_hesap
from .araclar import calistir
from .mesajlar_matrix import MatrixHesap, ONBELLEK
from .mesajlar_sms import NitroSms

try:
    from .kisi_veri import kisi_bul as _kisi_bul
except ImportError:         # Kişiler kurulu değilse adlar numara / Matrix adıyla görünür
    _kisi_bul = None

ALANLAR = ["kimlik", "ben", "gonderenKimlik", "gonderen", "zaman", "kanal", "durum", "tur", "metin", "dosya", "dosyaAd",
           "boyut", "en", "boy", "sure", "tepkiler", "ses", "ekKimlik", "ekParca", "yanit", "duzenlendi",
           "ayrac", "grupBasi", "grupSonu"]       # son üçü modelde hesaplanır (baloncuk kuyruğu, tarih ayracı)
AYIRICI = re.compile(r"[,;\s]+")
GUNLER = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
AYLAR = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
GRUP_ARALIGI = 5 * 60 * 1000
AYRAC_ARALIGI = 60 * 60 * 1000
TELEFON = re.compile(r"^\+?[\d\s()\-]{3,20}$")
MATRIX_KULLANICI = re.compile(r"^@[^:\s]+:[^\s]+$")


def kisi(adres):
    if not _kisi_bul or not adres:
        return None
    try:
        return _kisi_bul(adres)
    except Exception:
        return None


def rakam(m):
    return "".join(c for c in m if c.isdigit())


def ses(olay):
    """Sistem sesi (Ayarlar → Ses'teki ayara uyar; ses dosyası yoksa sessiz geçer)."""
    try:
        from . import sesler
        sesler.cal(olay)
    except Exception:
        pass


def _harf(ad):
    p = [x for x in re.split(r"\s+", (ad or "").strip().lstrip("@#+")) if x]
    if not p:
        return ""
    if len(p) == 1:
        return p[0][:1].upper()
    return (p[0][:1] + p[-1][:1]).upper()


def onizleme(i):
    if not i:
        return ""
    t = i.get("tur")
    if t == "resim":
        return "Fotoğraf"
    if t == "video":
        return "Video"
    if t == "ses":
        return "Sesli mesaj" if i.get("ses") else "Ses: " + (i.get("dosyaAd") or "")
    if t == "dosya":
        return "Dosya: " + (i.get("dosyaAd") or "")
    if t == "sifreli":
        return "Şifreli ileti"
    if t == "silindi":
        return "Bu ileti silindi"
    return (i.get("metin") or "").replace("\n", " ")[:160]


def tarih_yazisi(ms):
    """iMessage tarih ayracı: 'Bugün 14:02', 'Dün 09:10', 'Salı 18:30', '3 Kas 2026 10:00'."""
    import datetime
    t = datetime.datetime.fromtimestamp(ms / 1000)
    bugun = datetime.date.today()
    saat = t.strftime("%H:%M")
    fark = (bugun - t.date()).days
    if fark == 0:
        return "Bugün " + saat
    if fark == 1:
        return "Dün " + saat
    if 1 < fark < 7:
        return GUNLER[t.weekday()] + " " + saat
    return f"{t.day} {AYLAR[t.month - 1]}" + (f" {t.year}" if t.year != bugun.year else "") + " " + saat


class IletiModeli(QAbstractListModel):
    """Seçili konuşmanın iletileri. Gruplama (art arda aynı kişiden gelenler tek kuyrukta) ve tarih ayraçları
    burada hesaplanır; QML yalnız çizer."""
    def __init__(self):
        super().__init__()
        self._l = []
        self._roller = {Qt.UserRole + n: QByteArray(a.encode()) for n, a in enumerate(ALANLAR)}

    def roleNames(self):
        return self._roller

    def rowCount(self, ust=QModelIndex()):
        return 0 if ust.isValid() else len(self._l)

    def data(self, ix, rol=Qt.DisplayRole):
        if not ix.isValid() or not (0 <= ix.row() < len(self._l)):
            return None
        a = ALANLAR[rol - Qt.UserRole] if Qt.UserRole <= rol < Qt.UserRole + len(ALANLAR) else None
        return self._l[ix.row()].get(a) if a else None

    def _temiz(self, i):
        d = {a: i.get(a) for a in ALANLAR}
        for a in ("metin", "dosya", "dosyaAd", "gonderen", "gonderenKimlik", "durum", "ekKimlik", "kanal", "tur"):
            d[a] = d[a] or ""
        for a in ("boyut", "en", "boy", "sure", "zaman", "ekParca"):
            d[a] = int(d[a] or 0)
        d["tepkiler"] = list(d["tepkiler"] or [])
        d["yanit"] = dict(d["yanit"] or {})
        d["ben"], d["ses"], d["duzenlendi"] = bool(d["ben"]), bool(d["ses"]), bool(d["duzenlendi"])
        d["ayrac"], d["grupBasi"], d["grupSonu"] = "", True, True
        return d

    @staticmethod
    def _bagli(a, b):
        return (a["tur"] != "bilgi" and b["tur"] != "bilgi" and a["ben"] == b["ben"] and a["kanal"] == b["kanal"]
                and a["gonderenKimlik"] == b["gonderenKimlik"] and 0 <= b["zaman"] - a["zaman"] < GRUP_ARALIGI)

    def _hesapla(self, bas, son):
        """bas..son satırlarının (ve komşularının) grup/ayraç alanlarını yeniden hesaplar, değişenleri bildirir."""
        bas, son = max(0, bas - 1), min(len(self._l) - 1, son + 1)
        if son < bas:
            return
        degisen = []
        for n in range(bas, son + 1):
            x = self._l[n]
            o = self._l[n - 1] if n > 0 else None
            s = self._l[n + 1] if n + 1 < len(self._l) else None
            ayrac = tarih_yazisi(x["zaman"]) if x["zaman"] and (o is None or x["zaman"] - o["zaman"] >= AYRAC_ARALIGI) else ""
            sonraki_ayrac = s is not None and s["zaman"] - x["zaman"] >= AYRAC_ARALIGI
            yeni = (ayrac, not (o and not ayrac and self._bagli(o, x)), not (s and not sonraki_ayrac and self._bagli(x, s)))
            if yeni != (x["ayrac"], x["grupBasi"], x["grupSonu"]):
                x["ayrac"], x["grupBasi"], x["grupSonu"] = yeni
                degisen.append(n)
        if degisen:
            self.dataChanged.emit(self.index(min(degisen)), self.index(max(degisen)))

    def sifirla(self, liste):
        self.beginResetModel()
        self._l = sorted((self._temiz(i) for i in liste), key=lambda x: x["zaman"])
        for n, x in enumerate(self._l):          # sessizce hesapla (sıfırlamada bildirim gerekmez)
            o = self._l[n - 1] if n else None
            s = self._l[n + 1] if n + 1 < len(self._l) else None
            x["ayrac"] = tarih_yazisi(x["zaman"]) if x["zaman"] and (o is None or x["zaman"] - o["zaman"] >= AYRAC_ARALIGI) else ""
            x["grupBasi"] = not (o and not x["ayrac"] and self._bagli(o, x))
            x["grupSonu"] = not (s and s["zaman"] - x["zaman"] < AYRAC_ARALIGI and self._bagli(x, s))
        self.endResetModel()

    def ekle(self, liste, sona):
        var = {x["kimlik"] for x in self._l}
        yeni = [self._temiz(i) for i in liste if i.get("kimlik") not in var]
        if not yeni:
            return
        yeni.sort(key=lambda x: x["zaman"])
        if sona and (not self._l or yeni[0]["zaman"] >= self._l[-1]["zaman"]):
            n = len(self._l)
            self.beginInsertRows(QModelIndex(), n, n + len(yeni) - 1)
            self._l.extend(yeni)
            self.endInsertRows()
            self._hesapla(n, n + len(yeni) - 1)
        elif not sona and (not self._l or yeni[-1]["zaman"] <= self._l[0]["zaman"]):
            self.beginInsertRows(QModelIndex(), 0, len(yeni) - 1)
            self._l[:0] = yeni
            self.endInsertRows()
            self._hesapla(0, len(yeni) - 1)
        else:       # SMS iletileri sırasız gelebilir: zamana göre yerleştir
            for x in yeni:
                n = next((k for k, y in enumerate(self._l) if y["zaman"] > x["zaman"]), len(self._l))
                self.beginInsertRows(QModelIndex(), n, n)
                self._l.insert(n, x)
                self.endInsertRows()
                self._hesapla(n, n)

    def bul(self, kimlik):
        return next((n for n, x in enumerate(self._l) if x["kimlik"] == kimlik), -1)

    def guncelle(self, eski, i):
        n = self.bul(eski)
        if n < 0:
            n = self.bul(i.get("kimlik"))
        if n < 0:
            return
        x = self._temiz(i)
        x["ayrac"], x["grupBasi"], x["grupSonu"] = self._l[n]["ayrac"], self._l[n]["grupBasi"], self._l[n]["grupSonu"]
        self._l[n] = x
        self.dataChanged.emit(self.index(n), self.index(n))

    def alan(self, kimlik, ad, deger):
        n = self.bul(kimlik)
        if n >= 0:
            self._l[n][ad] = deger
            self.dataChanged.emit(self.index(n), self.index(n))

    def sil(self, kimlik):
        n = self.bul(kimlik)
        if n >= 0:
            self.beginRemoveRows(QModelIndex(), n, n)
            self._l.pop(n)
            self.endRemoveRows()
            self._hesapla(n - 1, n)

    def satir(self, kimlik):
        n = self.bul(kimlik)
        return dict(self._l[n]) if n >= 0 else None

    def liste(self):
        return self._l


class _Kopru(QObject):
    olay = Signal(str, str, "QVariant")     # kaynak (hesap kimliği | sms), tür, veri


class MesajlarArka(QObject):
    degisti = Signal()
    konusmalarDegisti = Signal()
    seciliDegisti = Signal()
    yaziyorDegisti = Signal()
    okunduDegisti = Signal()
    hata = Signal(str, str)                 # başlık, ileti
    oneGetir = Signal()
    kaydedildi = Signal(str)                # dosya yolu
    acildi = Signal(str)                    # konuşma kimliği (yeni sohbet başlatıldığında)

    def __init__(self):
        super().__init__()
        self._kopru = _Kopru()
        self._kopru.olay.connect(self._olay)        # iş parçacıklarından kuyruklu
        self._model = IletiModeli()
        for s_ in (self._model.rowsInserted, self._model.rowsRemoved, self._model.modelReset, self._model.dataChanged):
            s_.connect(lambda *_a: self.okunduDegisti.emit())
        self._matrix = {}           # hesap kimliği → MatrixHesap
        self._odalar = {}           # hesap → [oda]
        self._davetler = {}         # hesap → [davet]
        self._durum = {}            # hesap → {durum, hata, ben}
        self._telefonlar = []
        self._secili = ""
        self._yaziyor = []
        self._okunan = {}
        self._daha_var = True
        self._yukleniyor = False
        self._odakta = True
        self._okunmamis_sms = {}    # (cihaz, konu) → sayı (bu oturumda gelen)
        self._bildirimler = {}      # bildirim kimliği → konuşma
        self._son_rozet = -1
        self._dogrulama_uyarisi = False
        self._sec_sonra = ""
        self._sms = NitroSms(lambda t, v: self._olay("sms", t, v))
        self._bildirim_bagla()
        self._gecikme = QTimer(self)
        self._gecikme.setSingleShot(True)
        self._gecikme.setInterval(120)
        self._gecikme.timeout.connect(self._liste_yayinla)
        self._hesap_izle = pim_hesap.PimHesaplar()
        self._hesap_izle.hesaplarDegisti.connect(self._hesaplari_yukle)
        QTimer.singleShot(0, self._hesaplari_yukle)
        QTimer.singleShot(0, self._sms.yenile)
        self._telefon_zamanlayici = QTimer(self)        # telefon menzile girip çıkınca
        self._telefon_zamanlayici.setInterval(20000)
        self._telefon_zamanlayici.timeout.connect(self._sms.yenile)
        self._telefon_zamanlayici.start()
        from PySide6.QtGui import QGuiApplication
        u = QGuiApplication.instance()
        if u:
            u.aboutToQuit.connect(self._kapat)

    def _kapat(self):
        self._rozet(0)          # uygulama kapanınca Dock'ta eski sayı kalmasın
        for m in self._matrix.values():
            m.durdur()

    # ── Hesaplar ────────────────────────────────────────────────
    def _hesaplari_yukle(self):
        hesaplar = {h["kimlik"]: h for h in pim_hesap.hizmet_hesaplari("mesajlar") if h.get("matrix")}
        for k in list(self._matrix):
            if k not in hesaplar:
                self._matrix.pop(k).durdur()
                self._odalar.pop(k, None)
                self._davetler.pop(k, None)
                self._durum.pop(k, None)
        for k, h in hesaplar.items():
            if k not in self._matrix:
                m = MatrixHesap(h, lambda t, v, k=k: self._kopru.olay.emit(k, t, v))
                self._matrix[k] = m
                self._durum[k] = {"durum": "baglaniyor", "hata": "", "ben": m.ben}
                m.baslat()
        self.degisti.emit()
        self._gecikme.start()

    hesapVar = Property(bool, lambda s: bool(s._matrix), notify=degisti)
    telefonVar = Property(bool, lambda s: bool(s._telefonlar), notify=degisti)
    telefonlar = Property("QVariantList", lambda s: s._telefonlar, notify=degisti)
    telefonUygulamasi = Property(bool, lambda s: bool(shutil.which("angora-ayarlar")), constant=True)   # Ayarlar → NitroDrop → Telefon

    @Property("QVariantList", notify=degisti)
    def hesaplar(self):
        return [{"kimlik": k, "ben": d.get("ben", ""), "durum": d.get("durum", ""), "hata": d.get("hata", "")}
                for k, d in self._durum.items()]

    @Property(str, notify=degisti)
    def durumYazisi(self):
        """Kenar çubuğunun altındaki tek satır: bağlanıyor / sorun var."""
        for d in self._durum.values():
            if d["durum"] in ("hata", "cikis"):
                return d["hata"]
        if any(d["durum"] == "baglaniyor" for d in self._durum.values()):
            return "Bağlanıyor…"
        return ""

    dogrulamaUyarisi = Property(bool, lambda s: s._dogrulama_uyarisi, notify=degisti)

    # ── Olaylar (ana iş parçacığı) ──────────────────────────────
    def _olay(self, kaynak, tur, v):
        if kaynak == "sms":
            return self._sms_olay(tur, v)
        if tur == "durum":
            self._durum[kaynak] = {"durum": v["durum"], "hata": v["hata"], "ben": v["ben"]}
            self.degisti.emit()
        elif tur == "odalar":
            self._odalar[kaynak] = v["odalar"]
            self._davetler[kaynak] = v["davetler"]
            self._gecikme.start()
            if self._sec_sonra and any(f"m|{kaynak}|{o['oda']}" == self._sec_sonra for o in v["odalar"]):
                k, self._sec_sonra = self._sec_sonra, ""
                self.sec(k)
                self.acildi.emit(k)
            elif self._secili.startswith("m|" + kaynak + "|"):
                self.seciliDegisti.emit()
        elif tur == "acildi":
            if v.get("hata"):
                self.hata.emit(v.get("baslik") or "Sohbet açılamadı", v["hata"])
            else:
                k = f"m|{kaynak}|{v['oda']}"
                if any(o["oda"] == v["oda"] for o in self._odalar.get(kaynak, [])):
                    self.sec(k)
                    self.acildi.emit(k)
                else:
                    self._sec_sonra = k
        elif tur == "davet":
            for d in v["davetler"]:
                self._bildir("Yeni sohbet daveti", f"{d['davetEden'] or d['ad']} sizi bir sohbete davet etti", "")
        elif tur == "iletiler":
            k = f"m|{kaynak}|{v['oda']}"
            if k == self._secili:
                self._model.ekle(v["iletiler"], v["sona"])
                if v["sona"] and self._odakta:
                    self._okundu_isaretle()
            if v.get("canli"):
                # Bildirim (ve onunla "mesaj" sesi): ilk senkronda, kendi iletilerimde ve sohbet önümde açıkken yok
                # (iMessage gibi). Sesi kabuk, "Mesajlar" bildirimini görünce çalar (Kabuk.qml); Rahatsız Etme'ye uyar.
                for i in v["iletiler"]:
                    if not i["ben"] and i["tur"] not in ("bilgi", "silindi") and not (self._odakta and k == self._secili):
                        self._bildir(i["gonderen"], onizleme(i), k)
            if v["sona"]:
                self._son_guncelle(kaynak, v["oda"], v["iletiler"])
        elif tur == "guncelle":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._model.guncelle(v["gecici"], v["ileti"])
        elif tur == "gitti":
            ses("mesaj-gitti")
        elif tur == "silindi":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._model.sil(v["kimlik"])
        elif tur == "tepki":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._model.alan(v["hedef"], "tepkiler", v["tepkiler"])
        elif tur == "yaziyor":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._yaziyor = v["adlar"]
                self.yaziyorDegisti.emit()
        elif tur == "okundu":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._okunan = v["okunan"]
                self.okunduDegisti.emit()
        elif tur == "gecmisBitti":
            if f"m|{kaynak}|{v['oda']}" == self._secili:
                self._daha_var, self._yukleniyor, self._okunan = v["dahaVar"], False, v["okunan"]
                self.okunduDegisti.emit()
                self.seciliDegisti.emit()
        elif tur == "indirildi":
            self.kaydedildi.emit(v["yol"])
        elif tur == "dogrulama":
            self._dogrulama_uyarisi = True
            self.degisti.emit()
        elif tur == "hata":
            self.hata.emit("İşlem tamamlanamadı", v["ileti"])

    def _son_guncelle(self, hesap, oda, iletiler):
        gercek = [i for i in iletiler if i["tur"] != "bilgi"]
        if not gercek:
            return
        for o in self._odalar.get(hesap, []):
            if o["oda"] == oda:
                o["son"] = gercek[-1]
        self._gecikme.start()

    def _sms_olay(self, tur, v):
        if tur == "cihazlar":
            self._telefonlar = v["cihazlar"]
            self.degisti.emit()
            self._gecikme.start()
        elif tur == "sohbetler":
            self._gecikme.start()
        elif tur == "ileti":
            k = f"s|{v['cihaz']}|{v['konu']}"
            i = v["ileti"]
            i["gonderen"] = self._sms_ad(i["gonderenKimlik"])
            if k == self._secili:
                n = self._model.bul(i["kimlik"])
                if n >= 0:
                    self._model.guncelle(i["kimlik"], i)
                else:
                    self._model.ekle([i], True)
            elif v["yeni"] and not i["ben"]:
                a = (v["cihaz"], v["konu"])
                self._okunmamis_sms[a] = self._okunmamis_sms.get(a, 0) + 1
            if v["yeni"] and not i["ben"] and not (self._odakta and k == self._secili):
                self._bildir(i["gonderen"], onizleme(i), k)      # "mesaj" sesini kabuk bildirimle çalar
            self._gecikme.start()
        elif tur == "yuklendi":
            if self._secili == f"s|{v['cihaz']}|{v['konu']}":
                self._yukleniyor = False
                self._daha_var = False
                self.seciliDegisti.emit()
        elif tur == "ek":       # telefondan eki tamamı geldi (NitroDrop telefon bağlantısı eki vermez; olay gelmez)
            self.kaydedildi.emit(v["yol"])

    def _sms_ad(self, numara):
        k = kisi(numara)
        return (k or {}).get("ad") or numara

    # ── Konuşma listesi ─────────────────────────────────────────
    def _liste_yayinla(self):
        self.konusmalarDegisti.emit()
        self._rozet()

    @Property("QVariantList", notify=konusmalarDegisti)
    def konusmalar(self):
        l = []
        for h, odalar in self._odalar.items():
            for o in odalar:
                k = kisi(o["karsi"]) if o["dm"] else None
                ad = (k or {}).get("ad") or o["ad"]
                son = o.get("son")
                l.append({"kimlik": f"m|{h}|{o['oda']}", "kanal": "matrix", "ad": ad, "harf": _harf(ad),
                          "avatar": (k or {}).get("foto") or o["avatar"], "son": onizleme(son),
                          "zaman": int((son or {}).get("zaman") or 0), "okunmamis": o["okunmamis"],
                          "sifreli": o["sifreli"], "grup": not o["dm"], "davet": False, "adres": o["karsi"]})
            for d in self._davetler.get(h, []):
                l.append({"kimlik": f"d|{h}|{d['oda']}", "kanal": "matrix", "ad": d["ad"], "harf": _harf(d["ad"]),
                          "avatar": "", "son": (d["davetEden"] + " sizi davet etti") if d["davetEden"] else "Sohbet daveti",
                          "zaman": int(time.time() * 1000), "okunmamis": 1, "sifreli": False, "grup": False,
                          "davet": True, "adres": ""})
        for (c, konu), i in self._sms.sohbetler.items():
            if c not in {t["kimlik"] for t in self._telefonlar}:
                continue
            adresler = [a for a in i.get("adresler", [])]
            adlar = [self._sms_ad(a) for a in adresler] or ["Bilinmeyen"]
            ad = ", ".join(adlar)
            k = kisi(adresler[0]) if len(adresler) == 1 else None
            okunmamis = self._okunmamis_sms.get((c, konu), 0) or (0 if i.get("okundu", True) or i["ben"] else 1)
            l.append({"kimlik": f"s|{c}|{konu}", "kanal": "sms", "ad": ad, "harf": _harf(adlar[0]) if len(adlar) == 1 else "",
                      "avatar": (k or {}).get("foto") or "", "son": onizleme(i), "zaman": int(i["zaman"]),
                      "okunmamis": okunmamis, "sifreli": False, "grup": len(adresler) > 1, "davet": False,
                      "adres": adresler[0] if adresler else ""})
        l.sort(key=lambda x: -x["zaman"])
        return l

    @Property(int, notify=konusmalarDegisti)
    def okunmamis(self):
        return sum(1 for k in self.konusmalar if k["okunmamis"])

    def _rozet(self, n=None):
        """Dock rozeti (com.canonical.Unity.LauncherEntry.Update): okunmamış ileti sayısı; 0'da rozet gizlenir."""
        if n is None:
            n = sum(int(k["okunmamis"] or 0) for k in self.konusmalar)
        if n == self._son_rozet:
            return
        bus = self._sms.bus
        if bus is None:
            try:
                import dbus
                bus = dbus.SessionBus()
            except Exception:
                return
        try:
            import dbus
            import dbus.lowlevel
            m = dbus.lowlevel.SignalMessage("/org/angoraos/Mesajlar", "com.canonical.Unity.LauncherEntry", "Update")
            m.append(dbus.String("application://angora-mesajlar.desktop"),
                     dbus.Dictionary({"count": dbus.Int64(n), "count-visible": dbus.Boolean(n > 0)}, signature="sv"),
                     signature="sa{sv}")
            bus.send_message(m)
            bus.flush()
            self._son_rozet = n
        except Exception:
            pass

    # ── Seçili konuşma ──────────────────────────────────────────
    iletiler = Property(QObject, lambda s: s._model, constant=True)
    secili = Property(str, lambda s: s._secili, notify=seciliDegisti)
    yaziyor = Property("QStringList", lambda s: s._yaziyor, notify=yaziyorDegisti)
    dahaVar = Property(bool, lambda s: s._daha_var, notify=seciliDegisti)
    yukleniyor = Property(bool, lambda s: s._yukleniyor, notify=seciliDegisti)

    @Property("QVariantMap", notify=okunduDegisti)
    def okunan(self):
        return self._okunan or {}

    @Property("QVariantMap", notify=okunduDegisti)
    def durumSatiri(self):
        """Son gönderdiğim iletinin altındaki satır: Gönderiliyor… / İletildi / Okundu 14:02 / Gönderilemedi."""
        l = self._model.liste()
        n = next((k for k in range(len(l) - 1, -1, -1) if l[k]["ben"] and l[k]["tur"] != "bilgi"), -1)
        if n < 0:
            return {}
        x = l[n]
        if x["durum"] == "gonderiliyor":
            yazi = "Gönderiliyor…"
        elif x["durum"] == "hata":
            yazi = "Gönderilemedi"
        elif x["kanal"] == "sms":
            yazi = "SMS olarak gönderildi"
        else:
            o = self._okunan or {}
            k = self._model.bul(o.get("kimlik", "")) if o else -1
            if k >= n:
                import datetime
                yazi = "Okundu " + datetime.datetime.fromtimestamp(o["zaman"] / 1000).strftime("%H:%M") if o.get("zaman") else "Okundu"
            else:
                yazi = "İletildi"
        return {"kimlik": x["kimlik"], "yazi": yazi, "hata": x["durum"] == "hata"}

    @Property("QVariantMap", notify=seciliDegisti)
    def seciliBilgi(self):
        k = next((x for x in self.konusmalar if x["kimlik"] == self._secili), None)
        if not k:
            return {}
        d = dict(k)
        if k["kanal"] == "matrix":
            h = self._secili.split("|")[1]
            o = next((o for o in self._odalar.get(h, []) if o["oda"] == self._secili.split("|", 2)[2]), {})
            d["altBaslik"] = (k["adres"] if not k["grup"] else f"{o.get('uyeSayisi', 0)} kişi") or ""
            d["hesap"] = self._durum.get(h, {}).get("ben", "")
        else:
            c = self._secili.split("|")[1]
            tel = next((t for t in self._telefonlar if t["kimlik"] == c), {})
            d["altBaslik"] = (k["adres"] + "  ·  " if k["adres"] and k["adres"] != k["ad"] else "") + "SMS · " + tel.get("ad", "Telefon")
        return d

    @Property(bool, notify=degisti)
    def odakta(self):
        return self._odakta

    @odakta.setter
    def odakta(self, v):
        if v != self._odakta:
            self._odakta = v
            if v:
                self._okundu_isaretle()
            self.degisti.emit()

    @Slot(str)
    def sec(self, kimlik):
        if kimlik == self._secili:
            return
        if self._secili.startswith("m|"):
            self.yaziyorAyarla(False)
        self._secili = kimlik
        self._yaziyor, self._okunan, self._daha_var = [], {}, True
        self._yukleniyor = False
        tur = kimlik.split("|")[0] if kimlik else ""
        if tur == "m":
            _, h, oda = kimlik.split("|", 2)
            m = self._matrix.get(h)
            liste = list(m.zaman_cizelgesi.get(oda, [])) if m else []
            self._model.sifirla(liste)
            if m:
                self._okunan = m.okunma(oda) if m.istemci else {}
                if len(liste) < 30:
                    self._yukleniyor = True
                    m.komut(m.gecmis(oda))
                else:
                    self._daha_var = m.onceki.get(oda) is not None
            self._okundu_isaretle()
        elif tur == "s":
            _, c, konu = kimlik.split("|", 2)
            liste = list(self._sms.iletiler.get((c, int(konu)), {}).values())
            for i in liste:
                i["gonderen"] = self._sms_ad(i["gonderenKimlik"])
            self._model.sifirla(liste)
            self._okunmamis_sms.pop((c, int(konu)), None)
            self._yukleniyor = True
            self._sms.sohbet_iste(c, int(konu))
            QTimer.singleShot(15000, lambda k=kimlik: self._sms_yukleme_bitti(k))     # telefon yanıt vermezse
            self._gecikme.start()
        else:
            self._model.sifirla([])
        self.seciliDegisti.emit()
        self.yaziyorDegisti.emit()
        self.okunduDegisti.emit()

    def _sms_yukleme_bitti(self, kimlik):
        if self._secili == kimlik and self._yukleniyor:
            self._yukleniyor, self._daha_var = False, False
            self.seciliDegisti.emit()

    def _okundu_isaretle(self):
        if not self._odakta or not self._secili.startswith("m|"):
            return
        _, h, oda = self._secili.split("|", 2)
        m = self._matrix.get(h)
        if not m:
            return
        for o in self._odalar.get(h, []):
            if o["oda"] == oda and o["okunmamis"]:
                o["okunmamis"] = 0
                self._gecikme.start()
        m.komut(m.okundu(oda))

    @Slot()
    def dahaYukle(self):
        if self._yukleniyor or not self._daha_var or not self._secili.startswith("m|"):
            return
        _, h, oda = self._secili.split("|", 2)
        m = self._matrix.get(h)
        if m:
            self._yukleniyor = True
            self.seciliDegisti.emit()
            m.komut(m.gecmis(oda))

    def _m(self):
        if not self._secili.startswith("m|"):
            return None, None
        _, h, oda = self._secili.split("|", 2)
        return self._matrix.get(h), oda

    @Slot(str, result=str)
    def gonder(self, metin):
        return self.yanitGonder(metin, "")

    @Slot(str, str, result=str)
    def yanitGonder(self, metin, yanit):
        """Metni gönderir; yanit doluysa (Matrix) o iletiye yanıt olarak alıntılanır."""
        metin = metin.strip("\n ")
        if not metin:
            return ""
        if self._secili.startswith("m|"):
            m, oda = self._m()
            if not m or not m.komut(m.metin_gonder(oda, metin, yanit if yanit and not yanit.startswith("tx:") else "")):
                return "Hesap henüz bağlanmadı."
            self.yaziyorAyarla(False)
            return ""
        if self._secili.startswith("s|"):
            _, c, konu = self._secili.split("|", 2)
            try:
                self._sms.yanitla(c, int(konu), metin)
            except Exception:
                return "Telefona ulaşılamadı. Telefonunuzun yakında ve Bluetooth'un açık olduğundan emin olun (Ayarlar → NitroDrop → Telefon)."
            ses("mesaj-gitti")
            return ""
        return "Önce bir sohbet seçin."

    @Slot(str, str, result=str)
    def duzenle(self, ileti, metin):
        """Kendi Matrix metin iletisini düzenler. Hata iletisi döner (boş: tamam)."""
        metin = metin.strip("\n ")
        m, oda = self._m()
        i = self._model.satir(ileti)
        if not m or not i or not metin:
            return ""
        if not (i["ben"] and i["tur"] == "metin" and not ileti.startswith("tx:")):
            return "Yalnız kendi gönderdiğiniz metin iletilerini düzenleyebilirsiniz."
        if not m.komut(m.duzenle(oda, ileti, metin)):
            return "Hesap henüz bağlanmadı."
        return ""

    @Slot(str, result=bool)
    def silinebilir(self, ileti):
        m, oda = self._m()
        i = self._model.satir(ileti)
        if not m or not i or i["tur"] in ("bilgi", "silindi"):
            return False
        if ileti.startswith("tx:"):
            return i["durum"] == "hata"
        return m.silme_yetkisi(oda, i)

    @Slot(str)
    def sil(self, ileti):
        m, oda = self._m()
        if m:
            m.komut(m.sil(oda, ileti))

    @Slot(result="QVariantMap")
    def sonDuzenlenebilir(self):
        """Yukarı ok: bu sohbette gönderdiğim son metin iletisi (düzenlemek için) ya da boş."""
        if not self._secili.startswith("m|"):
            return {}
        for x in reversed(self._model.liste()):
            if x["ben"] and x["tur"] == "metin" and not x["kimlik"].startswith("tx:"):
                return {"kimlik": x["kimlik"], "metin": x["metin"]}
        return {}

    @Slot(str, result=int)
    def sira(self, ileti):
        """İletinin listedeki satırı (alıntıdan o iletiye kaydırmak için); yüklenmemişse -1."""
        return self._model.bul(ileti)

    @Slot("QVariantList", result=str)
    def dosyaGonder(self, yollar):
        dosyalar = []
        for y in yollar:
            y = QUrl(y).toLocalFile() if str(y).startswith("file:") else str(y)
            if os.path.isfile(y):
                dosyalar.append(y)
        if not dosyalar:
            return "Dosya bulunamadı."
        if self._secili.startswith("m|"):
            m, oda = self._m()
            if not m:
                return "Hesap henüz bağlanmadı."
            for y in dosyalar:
                m.komut(m.dosya_gonder(oda, y))
            return ""
        if self._secili.startswith("s|"):
            _, c, konu = self._secili.split("|", 2)
            try:
                self._sms.yanitla(c, int(konu), "", dosyalar)
            except Exception:
                return "Telefona ulaşılamadı."
            return ""
        return "Önce bir sohbet seçin."

    @Slot(result=str)
    def sesKayitYolu(self):
        d = os.path.join(ONBELLEK, "kayit")
        os.makedirs(d, exist_ok=True)
        return QUrl.fromLocalFile(os.path.join(d, time.strftime("Sesli mesaj %Y-%m-%d %H.%M.%S.ogg"))).toString()

    @Slot(str, int, result=str)
    def sesGonder(self, url, sure_ms):
        y = QUrl(url).toLocalFile() if url.startswith("file:") else url
        if not os.path.isfile(y) or os.path.getsize(y) < 200:
            return "Ses kaydedilemedi."
        if self._secili.startswith("m|"):
            m, oda = self._m()
            if m and m.komut(m.dosya_gonder(oda, y, ses=True, sure=sure_ms)):
                return ""
            return "Hesap henüz bağlanmadı."
        if self._secili.startswith("s|"):
            return self.dosyaGonder([y])
        return "Önce bir sohbet seçin."

    @Slot(str, str)
    def tepki(self, ileti, anahtar):
        m, oda = self._m()
        if m and not ileti.startswith("tx:"):
            m.komut(m.tepki(oda, ileti, anahtar))

    @Slot(str)
    def yenidenGonder(self, ileti):
        m, oda = self._m()
        if m:
            m.komut(m.yeniden_gonder(oda, ileti))

    @Slot(bool)
    def yaziyorAyarla(self, durum):
        m, oda = self._m()
        if m and m.durum == "bagli":
            m.komut(m.yaziyor(oda, durum))

    @Slot(str)
    def katil(self, kimlik):
        _, h, oda = kimlik.split("|", 2)
        m = self._matrix.get(h)
        if m:
            m.komut(m.katil(oda))
            self._sec_sonra = f"m|{h}|{oda}"

    @Slot(str)
    def reddet(self, kimlik):
        _, h, oda = kimlik.split("|", 2)
        m = self._matrix.get(h)
        if m:
            m.komut(m.reddet(oda))
        if self._secili == kimlik:
            self.sec("")

    @Slot(str)
    def sohbettenCik(self, kimlik):
        if not kimlik.startswith("m|"):
            return
        _, h, oda = kimlik.split("|", 2)
        m = self._matrix.get(h)
        if m:
            m.komut(m.sohbetten_cik(oda))
        if self._secili == kimlik:
            self.sec("")

    @Slot(str)
    def kaydet(self, ileti):
        """Dosyayı İndirilenler'e kaydeder (Matrix: indirip çözer; SMS: telefondan tamamını ister)."""
        i = self._model.satir(ileti)
        if not i:
            return
        k, c = calistir(["xdg-user-dir", "DOWNLOAD"], zaman=3)
        hedef_dizin = c.strip() if k == 0 and c.strip() else os.path.expanduser("~/İndirilenler")
        os.makedirs(hedef_dizin, exist_ok=True)
        ad = os.path.basename(i["dosyaAd"] or "dosya") or "dosya"
        hedef = os.path.join(hedef_dizin, ad)
        kok, uz = os.path.splitext(hedef)
        n = 2
        while os.path.exists(hedef):
            hedef, n = f"{kok} ({n}){uz}", n + 1
        if i["kanal"] == "sms":
            _, c, _k = self._secili.split("|", 2)
            self._sms.ek_iste(c, i["ekParca"], i["ekKimlik"])
            return
        if i["dosya"] and os.path.exists(i["dosya"]):
            shutil.copyfile(i["dosya"], hedef)
            self.kaydedildi.emit(hedef)
            return
        m, oda = self._m()
        if m:
            m.komut(m.kaydet(oda, ileti, hedef))

    # ── Yeni sohbet ve bağlantılar ──────────────────────────────
    @staticmethod
    def _alicilar(adres):
        """'Kime:' alanındaki adresler (virgül, noktalı virgül ya da boşlukla ayrılmış @kullanıcılar)."""
        p = [x for x in AYIRICI.split(adres.strip()) if x]
        return p if len(p) > 1 and all(MATRIX_KULLANICI.match(x) for x in p) else []

    @Slot(str, result=str)
    def adresDenetle(self, adres):
        """'matrix' | 'grup' | 'sms' | '' (yazılan adres hangi yoldan gider?)"""
        a = adres.strip()
        if self._alicilar(a):
            return "grup" if self._matrix else ""
        if MATRIX_KULLANICI.match(a):
            return "matrix" if self._matrix else ""
        if TELEFON.match(a) and len(rakam(a)) >= 3:
            return "sms" if self._telefonlar else ""
        return ""

    @Slot(str, result=str)
    def yeniSohbet(self, adres):
        """Kişiyle sohbeti açar (varsa var olanı). Hata iletisi döner; başarıda 'acildi' sinyali gelir."""
        a = adres.strip()
        if MATRIX_KULLANICI.match(a):
            if not self._matrix:
                return "Matrix ile yazışmak için Sistem Ayarları → İnternet Hesapları'ndan bir Matrix hesabı ekleyin."
            h, m = next(iter(self._matrix.items()))
            if m.durum != "bagli":
                return "Hesap henüz bağlanmadı."

            def sonuc(oda):
                self._kopru.olay.emit(h, "acildi", {"oda": oda} if oda else {"hata": "Sohbet açılamadı."})
            g = m.dm_bul_ya_da_ac(a)
            m.komut(g, sonuc)
            return ""
        if TELEFON.match(a) and len(rakam(a)) >= 3:
            if not self._telefonlar:
                return "SMS göndermek için telefonunuzu Ayarlar → NitroDrop → Telefon'dan bağlayın."
            c = self._telefonlar[0]["kimlik"]
            hedef = rakam(a)[-9:]
            for (cc, konu), i in self._sms.sohbetler.items():
                if cc == c and len(i.get("adresler", [])) == 1 and rakam(i["adresler"][0]).endswith(hedef):
                    self.sec(f"s|{c}|{konu}")
                    self.acildi.emit(self._secili)
                    return ""
            self._yeni_sms = (c, a)
            self.sec("")
            self.acildi.emit("y|" + c + "|" + a)
            return ""
        return "Bir telefon numarası ya da @ad:sunucu biçiminde Matrix adresi yazın."

    @Slot(str, str, result=str)
    def grupSohbet(self, adresler, ad):
        """Birden çok Matrix kullanıcısıyla yeni şifreli grup. Hata iletisi döner; başarıda 'acildi' sinyali gelir."""
        kisiler = list(dict.fromkeys(self._alicilar(adresler)))
        if not kisiler:
            return "Grup için birden çok @ad:sunucu adresini virgülle ayırarak yazın."
        if not self._matrix:
            return "Matrix ile yazışmak için Sistem Ayarları → İnternet Hesapları'ndan bir Matrix hesabı ekleyin."
        h, m = next(iter(self._matrix.items()))
        if m.durum != "bagli":
            return "Hesap henüz bağlanmadı."
        kisiler = [k for k in kisiler if k != m.ben]

        async def kur():
            try:
                oda = await m.grup_ac(kisiler, ad.strip())
                self._kopru.olay.emit(h, "acildi", {"oda": oda})
            except Exception as e:      # kullanıcı bulunamadı, sunucu reddetti
                self._kopru.olay.emit(h, "acildi", {"hata": str(e) or "Sunucu isteği reddetti.", "baslik": "Grup oluşturulamadı"})
        if not m.komut(kur()):
            return "Hesap henüz bağlanmadı."
        return ""

    @Slot(str, str, result=str)
    def yeniSmsGonder(self, adres, metin):
        if not self._telefonlar:
            return "Telefon bağlı değil."
        try:
            self._sms.yeni_gonder(self._telefonlar[0]["kimlik"], [adres], metin)
        except Exception:
            return "Telefona ulaşılamadı."
        ses("mesaj-gitti")
        return ""

    @Slot(str, result=str)
    def baglantiAc(self, arg):
        """matrix:u/ad:sunucu, https://matrix.to/#/@ad:sunucu, sms:+90… — hata iletisi döner (boş: açıldı)."""
        a = urllib.parse.unquote(arg.strip())
        hedef = ""
        if a.startswith("matrix:"):
            p = a[7:].split("?")[0].lstrip("/")
            if p.startswith(("u/", "user/")):
                hedef = "@" + p.split("/", 1)[1]
            elif p.startswith(("roomid/", "r/")):
                oda = ("!" if p.startswith("roomid/") else "#") + p.split("/", 1)[1]
                for h, odalar in self._odalar.items():
                    for o in odalar:
                        if o["oda"] == oda:
                            self.sec(f"m|{h}|{oda}")
                            self.acildi.emit(self._secili)
                            return ""
                return "Bu sohbet hesaplarınızda bulunamadı."
        elif "matrix.to/#/" in a:
            p = a.split("matrix.to/#/", 1)[1].split("?")[0]
            if p.startswith("@"):
                hedef = p
        elif a.startswith(("sms:", "smsto:")):
            hedef = a.split(":", 1)[1].split("?")[0].split(",")[0]
        if hedef:
            return self.yeniSohbet(hedef)
        return "Bu bağlantı açılamadı."

    @Slot()
    def telefonYenile(self):
        self._sms.yenile()

    # ── Bildirimler ─────────────────────────────────────────────
    def _bildirim_bagla(self):
        if not self._sms.bus:
            return
        try:
            self._sms.bus.add_signal_receiver(self._bildirim_tiklandi, "ActionInvoked", "org.freedesktop.Notifications",
                                              path="/org/freedesktop/Notifications")
        except Exception:
            pass

    def _bildirim_tiklandi(self, kimlik, eylem):
        k = self._bildirimler.pop(int(kimlik), None)
        if k is not None and eylem == "default":
            if k:
                self.sec(k)
                self.acildi.emit(k)
            self.oneGetir.emit()

    def _bildir(self, baslik, govde, konusma):
        if not self._sms.bus:
            return
        try:
            import dbus
            o = self._sms.bus.get_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications", introspect=False)
            n = o.Notify("Mesajlar", dbus.UInt32(0), "angora-mesajlar", baslik or "Yeni ileti", govde or "",
                         dbus.Array(["default", "Göster"], signature="s"),
                         dbus.Dictionary({"desktop-entry": "angora-mesajlar", "category": "im.received"}, signature="sv"),
                         dbus.Int32(-1), dbus_interface="org.freedesktop.Notifications")
            self._bildirimler[int(n)] = konusma
        except Exception:
            pass
