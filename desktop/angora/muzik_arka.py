"""Müzik arka ucu: kitaplık, oynatma sırası, akış servisleri, aygıt senkronu, MPRIS. QML'de 'Muzik'.

Ses çalma QML'deki MediaPlayer'dadır (QtMultimedia, GStreamer); arka uç sırayı yönetir ve `komut` sinyaliyle
oynatıcıya ne yapacağını söyler, oynatıcı da durumunu `durumBildir/konumBildir/parcaBitti` ile geri bildirir.
Böylece MPRIS, klavye ve arayüz aynı tek yerden yönetilir."""
import os
import shutil
import threading
import time

from PySide6.QtCore import (Qt, QObject, Signal, Slot, Property, QTimer, QAbstractListModel, QModelIndex, QByteArray,
                            QFileSystemWatcher, QUrl)

from .araclar import calistir, zamanlayici
from .servis import arka, baslat_arka
from . import muzik_kitaplik as K
from . import muzik_servisler as SV
from . import muzik_aygit as AY

SIRALANIR = {"baslik", "sanatci", "album", "tur", "sure", "yil", "calma", "eklenme", "sonCalma", "parca", "bicim"}


def _url(yol):
    return QUrl.fromLocalFile(yol).toString() if yol else ""


def _sure_yazi(sn):
    sn = int(sn or 0)
    gun, sn = divmod(sn, 86400)
    saat, sn = divmod(sn, 3600)
    dk = sn // 60
    if gun:
        return f"{gun} gün {saat} saat"
    if saat:
        return f"{saat} saat {dk} dakika"
    return f"{dk} dakika"


# ── Genel liste modeli: her anahtar bir rol ─────────────────────
class ListeModeli(QAbstractListModel):
    sayiDegisti = Signal()

    def __init__(self, anahtarlar, ebeveyn=None):
        super().__init__(ebeveyn)
        self._a = list(anahtarlar)
        self._roller = {Qt.UserRole + 1 + i: QByteArray(a.encode()) for i, a in enumerate(self._a)}
        self._roller[Qt.UserRole + 100] = QByteArray(b"veri")
        self._ters = {Qt.UserRole + 1 + i: a for i, a in enumerate(self._a)}
        self._s = []

    def rowCount(self, ebeveyn=QModelIndex()):
        return 0 if ebeveyn.isValid() else len(self._s)

    def roleNames(self):
        return self._roller

    def data(self, ix, rol=Qt.DisplayRole):
        if not ix.isValid() or not 0 <= ix.row() < len(self._s):
            return None
        if rol == Qt.UserRole + 100:
            return self._s[ix.row()]
        a = self._ters.get(rol)
        return self._s[ix.row()].get(a) if a else None

    def ayarla(self, liste):
        self.beginResetModel()
        self._s = list(liste)
        self.endResetModel()
        self.sayiDegisti.emit()

    def guncelle_yerinde(self, eslesme):
        """eslesme(satir) True dönen satırlar için dataChanged (ör. çalma sayısı değişti)."""
        for i, s in enumerate(self._s):
            if eslesme(s):
                ix = self.index(i, 0)
                self.dataChanged.emit(ix, ix)

    sayi = Property(int, lambda s: len(s._s), notify=sayiDegisti)

    @Slot(int, result="QVariantMap")
    def al(self, i):
        return self._s[i] if 0 <= i < len(self._s) else {}

    @Slot(result="QVariantList")
    def kimlikler(self):
        return [s.get("id") for s in self._s]

    def liste(self):
        return self._s


SARKI_ALANLARI = ["id", "baslik", "sanatci", "album", "albumSanatci", "anahtar", "tur", "yil", "parca", "disk", "sure", "kapak",
                  "calma", "sonCalma", "eklenme", "begeni", "bicim", "bitHizi", "soz", "boyut", "sira"]
ALBUM_ALANLARI = ["anahtar", "ad", "sanatci", "yil", "tur", "kapak", "kapakB", "renk", "sayi", "sure", "eklenme"]
SANATCI_ALANLARI = ["ad", "kapak", "albumSayi", "sarkiSayi"]
TUR_ALANLARI = ["ad", "sayi", "kapaklar", "renk"]
KUYRUK_ALANLARI = ["id", "baslik", "sanatci", "album", "kapak", "sure", "sira"]


class MuzikArka(QObject):
    kitaplikDegisti = Signal()
    listelerDegisti = Signal()
    taramaDegisti = Signal()
    gorunumDegisti = Signal()
    calanDegisti = Signal()
    durumDegisti = Signal()
    kuyrukDegisti = Signal()
    servislerDegisti = Signal()
    aygitlarDegisti = Signal()
    esitlemeDegisti = Signal()
    planHazir = Signal(str, "QVariantMap")
    komut = Signal(str, "QVariant")              # oynatıcıya: yukle(url) / oynat / duraklat / konum(ms) / ses(0..1)
    ileti = Signal(str, str)                     # başlık, metin (QML iletişim kutusu ya da bildirim)
    oneGetir = Signal()
    _mprisIstegi = Signal(str, "QVariant")
    _esitlemeIlerleme = Signal(int, int, str)
    _esitlemeBitti = Signal(bool, str)

    def __init__(self, vt_yolu=None):
        super().__init__()
        self._k = K.Kitaplik(vt_yolu or K.VT_YOLU)
        self._sarkilar = {}
        self._renkler = {}
        self._albumler = {}
        self._m_sarki = ListeModeli(SARKI_ALANLARI, self)
        self._m_album = ListeModeli(ALBUM_ALANLARI, self)
        self._m_son = ListeModeli(ALBUM_ALANLARI, self)
        self._m_sanatci = ListeModeli(SANATCI_ALANLARI, self)
        self._m_tur = ListeModeli(TUR_ALANLARI, self)
        self._m_kuyruk = ListeModeli(KUYRUK_ALANLARI, self)
        self._listeler = []
        self._gorunum = {"tur": "hepsi", "deger": ""}
        self._siralama = {"alan": "sanatci", "artan": True}
        self._tarama = {"aktif": False, "yapilan": 0, "toplam": 0}
        # Oynatma durumu
        self._kuyruk, self._orijinal, self._sira = [], [], -1
        self._karisik = bool(self._k.ayar("karisik", False))
        self._tekrar = int(self._k.ayar("tekrar", 0))
        self._ses = float(self._k.ayar("ses", 0.8))
        self._oynuyor = False
        self._konum, self._sure = 0, 0
        self._sayildi = False
        # Servisler, aygıtlar
        self._servisler = {}
        for sinif in SV.SERVISLER:
            try:
                self._servisler[sinif.kimlik] = sinif()
            except Exception as e:
                print("muzik: servis açılamadı", sinif.__name__, e)
        self._aygitlar = []
        self._istatistik = {}
        self._esitleme = {"aktif": False, "aygit": "", "yapilan": 0, "toplam": 0, "metin": ""}
        self._esitleyici = None
        self._esitlemeIlerleme.connect(self._esitleme_ilerledi)
        self._esitlemeBitti.connect(self._esitleme_bitti)

        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(self._dizin_degisti)
        self._bekleyen = set()
        self._izci_zaman = zamanlayici(self, 2000, tek=True)
        self._izci_zaman.timeout.connect(self._degisenleri_tara)
        self._kaydet_zaman = zamanlayici(self, 10000)
        self._kaydet_zaman.timeout.connect(self._durumu_kaydet)
        self._kaydet_zaman.start()
        self._aygit_zaman = zamanlayici(self, 5000)
        self._aygit_zaman.timeout.connect(self.aygitlariYenile)
        self._aygit_zaman.timeout.connect(self._yerel_servisleri_tazele)

        self._yt_zaman = zamanlayici(self, 1200, tek=True)
        self._yt_zaman.timeout.connect(self._yt_oturum)
        self._web = self._web_kur()

        from .muzik_mpris import Mpris
        self._mprisIstegi.connect(self._mpris_istegi)
        self._mpris = Mpris(lambda ad, d: self._mprisIstegi.emit(ad, d))

        self._yukle()
        self._son_durumu_ac()
        QTimer.singleShot(300, self._ilk_tarama)
        QTimer.singleShot(1500, self._servisleri_tazele)
        QTimer.singleShot(800, self.aygitlariYenile)
        QTimer.singleShot(900, self._yerel_servisleri_tazele)
        self._aygit_zaman.start()

    # ── Kitaplık verisi ────────────────────────────────────────
    def _sarki_sozlugu(self, r):
        kapak = r.get("kapak") or ""
        return {"id": r["id"], "yol": r["yol"], "baslik": r["baslik"] or "", "sanatci": r["sanatci"] or "",
                "album": r["album"] or "", "albumSanatci": r["album_sanatci"] or r["sanatci"] or "",
                "anahtar": K.album_anahtari(r["album_sanatci"] or r["sanatci"], r["album"]),
                "tur": r["tur"] or "", "yil": r["yil"] or 0, "parca": r["parca"] or 0, "disk": r["disk"] or 0,
                "sure": r["sure"] or 0, "kapak": _url(K.kapak_yolu(kapak, True)) if kapak else "",
                "kapakB": _url(K.kapak_yolu(kapak)) if kapak else "", "kapakAnahtar": kapak,
                "calma": r["calma"] or 0, "sonCalma": r["son_calma"] or 0, "eklenme": r["eklenme"] or 0, "begeni": r["begeni"] or 0,
                "bicim": r["bicim"] or "", "bitHizi": r["bit_hizi"] or 0, "soz": bool(r["soz"]), "boyut": r["boyut"] or 0,
                "ozet": r["ozet"] or "", "sira": 0}

    def _yukle(self, satirlar=None):
        satirlar = satirlar if satirlar is not None else self._k.sarkilar()
        self._renkler = self._k.renkler()
        self._sarkilar = {r["id"]: self._sarki_sozlugu(r) for r in satirlar}
        self._toplulastir()
        self._listeler_yenile(sinyal=False)
        self._gorunumu_uygula()
        self.kitaplikDegisti.emit()
        self.listelerDegisti.emit()

    def _toplulastir(self):
        albumler, sanatcilar, turler = {}, {}, {}
        for s in self._sarkilar.values():
            a = albumler.get(s["anahtar"])
            if a is None:
                a = albumler[s["anahtar"]] = {"anahtar": s["anahtar"], "ad": s["album"] or "Bilinmeyen Albüm",
                                              "sanatci": s["albumSanatci"] or "Bilinmeyen Sanatçı", "yil": 0, "tur": "",
                                              "kapak": "", "kapakB": "", "renk": "", "sayi": 0, "sure": 0, "eklenme": 0, "_turler": {}}
            a["sayi"] += 1
            a["sure"] += s["sure"]
            a["eklenme"] = max(a["eklenme"], s["eklenme"])
            a["yil"] = max(a["yil"], s["yil"])
            if s["tur"]:
                a["_turler"][s["tur"]] = a["_turler"].get(s["tur"], 0) + 1
            if not a["kapak"] and s["kapak"]:
                a["kapak"], a["kapakB"] = s["kapak"], s["kapakB"]
                a["renk"] = self._renkler.get(s["kapakAnahtar"], "")
        for a in albumler.values():
            t = a.pop("_turler")
            a["tur"] = max(t, key=t.get) if t else ""
            sn = sanatcilar.setdefault(a["sanatci"], {"ad": a["sanatci"], "kapak": "", "albumSayi": 0, "sarkiSayi": 0})
            sn["albumSayi"] += 1
            sn["sarkiSayi"] += a["sayi"]
            if not sn["kapak"]:
                sn["kapak"] = a["kapak"]
            if a["tur"]:
                tr = turler.setdefault(a["tur"], {"ad": a["tur"], "sayi": 0, "kapaklar": [], "renk": ""})
                tr["sayi"] += a["sayi"]
                if a["kapakB"] and len(tr["kapaklar"]) < 4:
                    tr["kapaklar"].append(a["kapakB"])
                if not tr["renk"] and a["renk"]:
                    tr["renk"] = a["renk"]
        self._albumler = albumler
        sira = lambda a: (K._sira_anahtari(a["ad"]), K._sira_anahtari(a["sanatci"]))
        self._m_album.ayarla(sorted(albumler.values(), key=sira))
        self._m_son.ayarla(sorted(albumler.values(), key=lambda a: -a["eklenme"])[:60])
        self._m_sanatci.ayarla(sorted(sanatcilar.values(), key=lambda s: K._sira_anahtari(s["ad"])))
        self._m_tur.ayarla(sorted(turler.values(), key=lambda t: -t["sayi"]))

    sarkiModeli = Property(QObject, lambda s: s._m_sarki, constant=True)
    albumModeli = Property(QObject, lambda s: s._m_album, constant=True)
    sonEklenenModeli = Property(QObject, lambda s: s._m_son, constant=True)
    sanatciModeli = Property(QObject, lambda s: s._m_sanatci, constant=True)
    turModeli = Property(QObject, lambda s: s._m_tur, constant=True)
    kuyrukModeli = Property(QObject, lambda s: s._m_kuyruk, constant=True)

    def _ozet(self):
        toplam_sure = sum(s["sure"] for s in self._sarkilar.values())
        return {"sarki": len(self._sarkilar), "album": len(self._albumler), "sanatci": self._m_sanatci.sayi,
                "sure": toplam_sure, "sureYazi": _sure_yazi(toplam_sure), "boyut": sum(s["boyut"] for s in self._sarkilar.values())}

    ozet = Property("QVariantMap", _ozet, notify=kitaplikDegisti)
    bos = Property(bool, lambda s: not s._sarkilar, notify=kitaplikDegisti)
    klasorler = Property("QStringList", lambda s: s._k.klasorler() or [], notify=kitaplikDegisti)

    def _tarama_al(self):
        t = self._tarama
        return dict(t, oran=(t["yapilan"] / t["toplam"]) if t["toplam"] else 0)

    tarama = Property("QVariantMap", _tarama_al, notify=taramaDegisti)

    # ── Tarama ve izleme ───────────────────────────────────────
    def _varsayilan_klasor(self):
        for ad in ("Müzik", "Music", "Muzik"):
            y = os.path.expanduser("~/" + ad)
            if os.path.isdir(y):
                return y
        try:
            k, c = calistir(["xdg-user-dir", "MUSIC"], zaman=3)
            if k == 0 and c.strip() and os.path.isdir(c.strip()) and c.strip() != os.path.expanduser("~"):
                return c.strip()
        except Exception:
            pass
        return ""

    def _ilk_tarama(self):
        if self._k.klasorler() is None:
            v = self._varsayilan_klasor()
            self._k.ayar_yaz("klasorler", [v] if v else [])
            self.kitaplikDegisti.emit()
        self._tara()

    def _tara(self, yalniz=None):
        if self._tarama["aktif"]:
            if yalniz:
                self._bekleyen.update(yalniz)
                self._izci_zaman.start()
            return
        kokler = self._k.klasorler() or []
        if not kokler and not yalniz:
            self._izle([])
            return
        self._tarama = {"aktif": True, "yapilan": 0, "toplam": 0}
        self.taramaDegisti.emit()

        def is_():
            sonuc = self._k.tara(kokler, ilerleme=lambda y, t: self._tarama.update(yapilan=y, toplam=t), yalniz=yalniz)
            return sonuc, self._k.sarkilar()

        def bitti(v):
            self._tarama = {"aktif": False, "yapilan": 0, "toplam": 0}
            self.taramaDegisti.emit()
            if v:
                (e, g, s), satirlar = v
                if e or g or s or not self._sarkilar:
                    self._yukle(satirlar)
            self._izle(kokler)
            if self._bekleyen:
                self._izci_zaman.start()
        # İlerleme çubuğu için arayüz yarım saniyede bir tazelenir
        z = zamanlayici(self, 400)
        z.timeout.connect(self.taramaDegisti.emit)
        z.start()
        arka(is_, lambda v: (z.stop(), z.deleteLater(), bitti(v)))

    def _izle(self, kokler):
        eski = self._izci.directories()
        if eski:
            self._izci.removePaths(eski)
        dizinler = []
        for kok in kokler:
            for d, altlar, _ in os.walk(kok):
                altlar[:] = [a for a in altlar if not a.startswith(".")]
                dizinler.append(d)
                if len(dizinler) >= 4000:          # inotify sınırına takılmamak için
                    break
        if dizinler:
            self._izci.addPaths(dizinler)

    def _dizin_degisti(self, d):
        self._bekleyen.add(d)
        self._izci_zaman.start()

    def _degisenleri_tara(self):
        b, self._bekleyen = self._bekleyen, set()
        # Yalnız en üstteki değişen klasörler taranır (alt klasörler zaten içinde)
        b = sorted(b)
        ust = [d for i, d in enumerate(b) if not any(d.startswith(x.rstrip(os.sep) + os.sep) for x in b[:i])]
        if ust:
            self._tara(yalniz=ust)

    @Slot()
    def yenidenTara(self):
        self._tara()

    @Slot(str)
    def klasorEkle(self, url):
        yol = QUrl(url).toLocalFile() if url.startswith("file:") else url
        if not yol or not os.path.isdir(yol):
            return
        l = self._k.klasorler() or []
        yol = os.path.abspath(yol)
        if yol not in l:
            l.append(yol)
            self._k.ayar_yaz("klasorler", l)
            self.kitaplikDegisti.emit()
        self._tara()

    @Slot(str)
    def klasorKaldir(self, yol):
        l = [k for k in (self._k.klasorler() or []) if k != yol]
        self._k.ayar_yaz("klasorler", l)
        self._tara()

    @Slot("QVariantList")
    def iceAktar(self, urller):
        """Sürükle-bırak / "Birlikte Aç": klasörler kitaplık klasörü olur, dosyalar tek tek eklenir."""
        dosyalar, klasorler = [], []
        for u in urller:
            u = str(u)
            y = QUrl(u).toLocalFile() if u.startswith("file:") else u
            if os.path.isdir(y):
                klasorler.append(y)
            elif os.path.isfile(y):
                dosyalar.append(y)
        for k in klasorler:
            self.klasorEkle(k)
        if dosyalar:
            arka(lambda: (self._k.dosya_ekle(dosyalar), self._k.sarkilar()), lambda v: v and self._yukle(v[1]))

    @Slot("QStringList", bool)
    def dosyalariAc(self, yollar, cal):
        """Uygulama dosyayla açıldığında (MimeType): ekle ve çal."""
        yollar = [QUrl(y).toLocalFile() if y.startswith("file:") else y for y in yollar if y and not y.startswith("-")]
        yollar = [y for y in yollar if os.path.isfile(y)]
        if not yollar:
            return

        def bitti(v):
            if not v:
                return
            ids, satirlar = v
            self._yukle(satirlar)
            if cal and ids:
                self.cal(ids, 0)
        arka(lambda: (self._k.dosya_ekle(yollar), self._k.sarkilar()), bitti)

    @Slot("QVariantList", bool)
    def kaldir(self, ids, cope):
        ids = [int(i) for i in ids if int(i) in self._sarkilar]
        if not ids:
            return
        yollar = [self._sarkilar[i]["yol"] for i in ids]
        self._k.kaldir(ids, yoksay=not cope)
        if cope:
            for y in yollar:
                calistir(["gio", "trash", y], zaman=10)
        for i in ids:
            self._sarkilar.pop(i, None)
        self._kuyruk = [x for x in self._kuyruk if x not in ids]
        self._orijinal = [x for x in self._orijinal if x not in ids]
        self._sira = min(self._sira, len(self._kuyruk) - 1)
        self._toplulastir()
        self._listeler_yenile()
        self._gorunumu_uygula()
        self._kuyruk_yayinla()
        self.kitaplikDegisti.emit()

    @Slot(int, bool)
    def begen(self, i, deger):
        if i not in self._sarkilar:
            return
        self._k.begen(i, deger)
        self._sarkilar[i]["begeni"] = 1 if deger else 0
        self._m_sarki.guncelle_yerinde(lambda s: s["id"] == i)
        if self.calanKimlik == i:
            self.calanDegisti.emit()

    @Slot(int)
    def dosyaKonumunuAc(self, i):
        s = self._sarkilar.get(i)
        if s:
            baslat_arka(["angora-dosyalar", os.path.dirname(s["yol"])] if shutil.which("angora-dosyalar")
                        else ["xdg-open", os.path.dirname(s["yol"])])

    @Slot(int, result=str)
    def sozler(self, i):
        s = self._sarkilar.get(i)
        return K.sozleri_oku(s["yol"]) if s else ""

    @Slot(int, result="QVariantMap")
    def sarki(self, i):
        return self._sarkilar.get(i) or {}

    # ── Görünümler ─────────────────────────────────────────────
    @Slot(str, str)
    def sarkilariGoster(self, tur, deger):
        """tur: hepsi | album | sanatci | tur | liste | encok | son | begenilen"""
        self._gorunum = {"tur": tur, "deger": deger}
        self._gorunumu_uygula()
        self.gorunumDegisti.emit()

    def _gorunum_sarkilari(self):
        g, v = self._gorunum["tur"], self._gorunum["deger"]
        hepsi = self._sarkilar.values()
        if g == "album":
            return sorted((s for s in hepsi if s["anahtar"] == v), key=lambda s: (s["disk"], s["parca"], K._sira_anahtari(s["baslik"]))), False
        if g == "sanatci":
            return [s for s in hepsi if s["albumSanatci"] == v or s["sanatci"] == v], True
        if g == "tur":
            return [s for s in hepsi if s["tur"] == v], True
        if g == "liste":
            try:
                ids = self._k.liste_sarkilari(int(v))
            except ValueError:
                ids = []
            return [self._sarkilar[i] for i in ids if i in self._sarkilar], False
        if g == "encok":
            return sorted((s for s in hepsi if s["calma"] > 0), key=lambda s: (-s["calma"], -s["sonCalma"]))[:100], False
        if g == "son":
            return sorted((s for s in hepsi if s["sonCalma"] > 0), key=lambda s: -s["sonCalma"])[:100], False
        if g == "begenilen":
            return [s for s in hepsi if s["begeni"]], True
        return list(hepsi), True

    def _gorunumu_uygula(self):
        l, siralanir = self._gorunum_sarkilari()
        if siralanir:
            l = self._sirala(l)
        satirlar = []
        for n, s in enumerate(l):
            d = dict(s)
            d["sira"] = n
            satirlar.append(d)
        kapaklar = []
        for x in satirlar:
            if x["kapakB"] and x["kapakB"] not in kapaklar:
                kapaklar.append(x["kapakB"])
                if len(kapaklar) == 4:
                    break
        sure = sum(x["sure"] for x in satirlar)
        self._gorunum_ozet = {"sayi": len(satirlar), "sure": sure, "sureYazi": _sure_yazi(sure), "kapaklar": kapaklar,
                              "boyut": sum(x["boyut"] for x in satirlar)}
        self._m_sarki.ayarla(satirlar)
        self.gorunumDegisti.emit()

    def _sirala(self, l):
        a, artan = self._siralama["alan"], self._siralama["artan"]
        metin = {"baslik", "sanatci", "album", "tur", "bicim"}
        if a in metin:
            if a == "sanatci":
                anahtar = lambda s: (K._sira_anahtari(s["albumSanatci"]), K._sira_anahtari(s["album"]), s["disk"], s["parca"])
            elif a == "album":
                anahtar = lambda s: (K._sira_anahtari(s["album"]), s["disk"], s["parca"])
            else:
                anahtar = lambda s: (K._sira_anahtari(s[a]) or "￿", K._sira_anahtari(s["baslik"]))
        else:
            anahtar = lambda s: (s.get(a) or 0, K._sira_anahtari(s["baslik"]))
        return sorted(l, key=anahtar, reverse=not artan)

    @Slot(str)
    def sirala(self, alan):
        if alan not in SIRALANIR:
            return
        if self._siralama["alan"] == alan:
            self._siralama = {"alan": alan, "artan": not self._siralama["artan"]}
        else:
            self._siralama = {"alan": alan, "artan": alan not in ("calma", "eklenme", "sonCalma", "yil")}
        self._gorunumu_uygula()
        self.gorunumDegisti.emit()

    gorunum = Property("QVariantMap", lambda s: s._gorunum, notify=gorunumDegisti)
    gorunumOzet = Property("QVariantMap", lambda s: getattr(s, "_gorunum_ozet", {}), notify=gorunumDegisti)
    siralama = Property("QVariantMap", lambda s: s._siralama, notify=gorunumDegisti)

    @Slot(str, result="QVariantMap")
    def album(self, anahtar):
        a = self._albumler.get(anahtar)
        if not a:
            return {}
        d = dict(a)
        d["sureYazi"] = _sure_yazi(a["sure"])
        return d

    @Slot(str, result="QVariantList")
    def albumSarkilari(self, anahtar):
        return sorted((s for s in self._sarkilar.values() if s["anahtar"] == anahtar),
                      key=lambda s: (s["disk"], s["parca"], K._sira_anahtari(s["baslik"])))

    @Slot(str, result="QVariantMap")
    def sanatci(self, ad):
        albumler = sorted((a for a in self._albumler.values() if a["sanatci"] == ad), key=lambda a: (-a["yil"], K._sira_anahtari(a["ad"])))
        bos = ad == "Bilinmeyen Sanatçı"
        sarkilar = [s for s in self._sarkilar.values()
                    if s["albumSanatci"] == ad or s["sanatci"] == ad or (bos and not s["albumSanatci"])]
        enCok = sorted(sarkilar, key=lambda s: (-s["calma"], -s["sonCalma"], K._sira_anahtari(s["baslik"])))[:5]
        turler = {}
        for a in albumler:
            if a["tur"]:
                turler[a["tur"]] = turler.get(a["tur"], 0) + 1
        return {"ad": ad, "albumler": albumler, "enCok": enCok, "sarkiSayi": len(sarkilar),
                "kapak": albumler[0]["kapakB"] if albumler else "", "renk": albumler[0]["renk"] if albumler else "",
                "tur": max(turler, key=turler.get) if turler else "", "ids": [s["id"] for s in self._sirala_sanatci(sarkilar)]}

    def _sirala_sanatci(self, l):
        return sorted(l, key=lambda s: (-(self._albumler.get(s["anahtar"], {}).get("yil") or 0), K._sira_anahtari(s["album"]),
                                        s["disk"], s["parca"]))

    @Slot(str, result="QVariantList")
    def turAlbumleri(self, tur):
        return sorted((a for a in self._albumler.values() if a["tur"] == tur), key=lambda a: K._sira_anahtari(a["ad"]))

    @Slot(str, result="QVariantMap")
    def ara(self, sorgu):
        q = K.kucuk(sorgu).strip()
        if not q:
            return {"sarkilar": [], "albumler": [], "sanatcilar": [], "sayi": 0}
        parcalar = q.split()

        def uyar(*m):
            t = K.kucuk(" ".join(m))
            return all(p in t for p in parcalar)
        sarkilar = [s for s in self._sarkilar.values() if uyar(s["baslik"], s["sanatci"], s["album"])]
        sarkilar.sort(key=lambda s: (not K.kucuk(s["baslik"]).startswith(q), -s["calma"], K._sira_anahtari(s["baslik"])))
        albumler = [a for a in self._albumler.values() if uyar(a["ad"], a["sanatci"])]
        albumler.sort(key=lambda a: (not K.kucuk(a["ad"]).startswith(q), K._sira_anahtari(a["ad"])))
        sanatcilar = [s for s in self._m_sanatci.liste() if uyar(s["ad"])]
        return {"sarkilar": sarkilar[:50], "albumler": albumler[:24], "sanatcilar": sanatcilar[:12],
                "sayi": len(sarkilar) + len(albumler) + len(sanatcilar)}

    # ── Çalma listeleri ───────────────────────────────────────
    def _listeler_yenile(self, sinyal=True):
        l = []
        for x in self._k.listeler():
            ids = self._k.liste_sarkilari(x["id"])
            kapaklar = []
            for i in ids:
                s = self._sarkilar.get(i)
                if s and s["kapakB"] and s["kapakB"] not in kapaklar:
                    kapaklar.append(s["kapakB"])
                    if len(kapaklar) == 4:
                        break
            l.append({"id": x["id"], "kimlik": x["kimlik"], "ad": x["ad"], "sayi": len([i for i in ids if i in self._sarkilar]),
                      "sure": x["sure"], "sureYazi": _sure_yazi(x["sure"]), "kapaklar": kapaklar, "degisme": x["degisme"]})
        self._listeler = l
        if sinyal:
            self.listelerDegisti.emit()

    listeler = Property("QVariantList", lambda s: s._listeler, notify=listelerDegisti)

    @Slot(int, result="QVariantMap")
    def liste(self, i):
        for x in self._listeler:
            if x["id"] == i:
                return x
        return {}

    @Slot(str, result="QVariantMap")
    def akilliListe(self, tur):
        eski = dict(self._gorunum)
        self._gorunum = {"tur": tur, "deger": ""}
        l, _ = self._gorunum_sarkilari()
        self._gorunum = eski
        kapaklar = []
        for s in l:
            if s["kapakB"] and s["kapakB"] not in kapaklar:
                kapaklar.append(s["kapakB"])
                if len(kapaklar) == 4:
                    break
        sure = sum(s["sure"] for s in l)
        return {"sayi": len(l), "sure": sure, "sureYazi": _sure_yazi(sure), "kapaklar": kapaklar}

    @Slot(str, "QVariantList", result=int)
    def listeOlustur(self, ad, ids):
        ad = (ad or "").strip() or "Yeni Çalma Listesi"
        i = self._k.liste_olustur(ad)
        if ids:
            self._k.listeye_ekle(i, [int(x) for x in ids])
        self._listeler_yenile()
        return i

    @Slot(int, str)
    def listeAdlandir(self, i, ad):
        if ad.strip():
            self._k.liste_adlandir(i, ad.strip())
            self._listeler_yenile()

    @Slot(int)
    def listeSil(self, i):
        self._k.liste_sil(i)
        self._listeler_yenile()
        if self._gorunum == {"tur": "liste", "deger": str(i)}:
            self.sarkilariGoster("hepsi", "")

    @Slot(int, "QVariantList")
    def listeyeEkle(self, i, ids):
        self._k.listeye_ekle(i, [int(x) for x in ids if int(x) in self._sarkilar])
        self._listeler_yenile()
        if self._gorunum == {"tur": "liste", "deger": str(i)}:
            self._gorunumu_uygula()

    @Slot(int, "QVariantList")
    def listedenCikar(self, i, siralar):
        self._k.listeden_cikar(i, [int(x) for x in siralar])
        self._listeler_yenile()
        self._gorunumu_uygula()

    @Slot(int, int, int)
    def listeTasi(self, i, kaynak, hedef):
        self._k.liste_tasi(i, kaynak, hedef)
        self._gorunumu_uygula()
        self._listeler_yenile()

    # ── Oynatma ────────────────────────────────────────────────
    def _calan(self):
        if 0 <= self._sira < len(self._kuyruk):
            s = self._sarkilar.get(self._kuyruk[self._sira])
            if s:
                d = dict(s)
                d["url"] = _url(s["yol"])
                d["renk"] = self._renkler.get(s["kapakAnahtar"], "")
                return d
        return {}

    calan = Property("QVariantMap", _calan, notify=calanDegisti)
    calanKimlik = Property(int, lambda s: s._kuyruk[s._sira] if 0 <= s._sira < len(s._kuyruk) else -1, notify=calanDegisti)
    oynuyor = Property(bool, lambda s: s._oynuyor, notify=durumDegisti)
    karisik = Property(bool, lambda s: s._karisik, notify=durumDegisti)
    tekrar = Property(int, lambda s: s._tekrar, notify=durumDegisti)
    ses = Property(float, lambda s: s._ses, notify=durumDegisti)
    sonrakiVar = Property(bool, lambda s: s._sira + 1 < len(s._kuyruk) or (s._tekrar == 1 and bool(s._kuyruk)), notify=kuyrukDegisti)

    def _kuyruk_yayinla(self):
        sonraki = []
        for n, i in enumerate(self._kuyruk[self._sira + 1:self._sira + 201]):
            s = self._sarkilar.get(i)
            if s:
                sonraki.append({"id": i, "baslik": s["baslik"], "sanatci": s["sanatci"], "album": s["album"], "kapak": s["kapak"],
                                "sure": s["sure"], "sira": self._sira + 1 + n})
        self._m_kuyruk.ayarla(sonraki)
        self.kuyrukDegisti.emit()
        self._mpris_guncelle()

    def _yukle_ve_cal(self, oynat=True, konum=0):
        c = self._calan()
        self._konum, self._sure, self._sayildi = konum, int((c.get("sure") or 0) * 1000), False
        self.calanDegisti.emit()
        self._kuyruk_yayinla()
        if c:
            self.komut.emit("yukle", {"url": c["url"], "oynat": oynat, "konum": konum})
        else:
            self.komut.emit("durdur", None)
        self._mpris_guncelle(konum=konum * 1000)

    @Slot("QVariantList", int)
    def cal(self, ids, baslangic):
        ids = [int(i) for i in ids if int(i) in self._sarkilar]
        if not ids:
            return
        baslangic = max(0, min(baslangic, len(ids) - 1))
        self._sayac_kapat()
        self._orijinal = list(ids)
        if self._karisik:
            self._kuyruk = K.karistir(ids, ids[baslangic])
            self._sira = 0
        else:
            self._kuyruk, self._sira = list(ids), baslangic
        self._yukle_ve_cal()

    @Slot("QVariantList")
    def calKarisik(self, ids):
        if not ids:
            return
        if not self._karisik:
            self._karisik = True
            self._k.ayar_yaz("karisik", True)
            self.durumDegisti.emit()
        ids = [int(i) for i in ids]
        self.cal(ids, ids.index(K.karistir(ids)[0]))

    @Slot("QVariantList")
    def sonrakiOlarakCal(self, ids):
        ids = [int(i) for i in ids if int(i) in self._sarkilar]
        if not self._kuyruk:
            self.cal(ids, 0)
            return
        self._kuyruk[self._sira + 1:self._sira + 1] = ids
        self._orijinal += [i for i in ids if i not in self._orijinal]
        self._kuyruk_yayinla()

    @Slot("QVariantList")
    def sonaEkle(self, ids):
        ids = [int(i) for i in ids if int(i) in self._sarkilar]
        if not self._kuyruk:
            self.cal(ids, 0)
            return
        self._kuyruk += ids
        self._orijinal += ids
        self._kuyruk_yayinla()

    @Slot(int)
    def kuyruktanCikar(self, sira):
        if self._sira < sira < len(self._kuyruk):
            del self._kuyruk[sira]
            self._kuyruk_yayinla()

    @Slot(int, int)
    def kuyrukTasi(self, kaynak, hedef):
        if self._sira < kaynak < len(self._kuyruk) and self._sira < hedef < len(self._kuyruk):
            self._kuyruk.insert(hedef, self._kuyruk.pop(kaynak))
            self._kuyruk_yayinla()

    @Slot()
    def kuyruguTemizle(self):
        if self._sira >= 0:
            self._kuyruk = self._kuyruk[:self._sira + 1]
            self._kuyruk_yayinla()

    @Slot(int)
    def kuyruktanCal(self, sira):
        if 0 <= sira < len(self._kuyruk):
            self._sayac_kapat()
            self._sira = sira
            self._yukle_ve_cal()

    @Slot()
    def oynatDuraklat(self):
        if self._sira < 0:
            # Kuyruk boşsa görünen listeyi çal
            ids = self._m_sarki.kimlikler()
            if ids:
                self.cal(ids, 0)
            return
        self.komut.emit("duraklat" if self._oynuyor else "oynat", None)

    @Slot()
    def sonraki(self):
        if not self._kuyruk:
            return
        self._sayac_kapat()
        if self._sira + 1 < len(self._kuyruk):
            self._sira += 1
        elif self._tekrar == 1:
            self._sira = 0
        else:
            self._sira = len(self._kuyruk) - 1
            self.komut.emit("duraklat", None)
            self.komut.emit("konum", 0)
            return
        self._yukle_ve_cal()

    @Slot()
    def onceki(self):
        if not self._kuyruk:
            return
        if self._konum > 3000 or self._sira == 0:
            self.komut.emit("konum", 0)
            return
        self._sayac_kapat()
        self._sira -= 1
        self._yukle_ve_cal()

    @Slot(int)
    def konumaGit(self, ms):
        self._konum = max(0, ms)
        self.komut.emit("konum", self._konum)
        self._mpris.seeked(self._konum * 1000)

    @Slot(int)
    def atla(self, fark_ms):
        self.konumaGit(min(max(0, self._konum + fark_ms), max(0, self._sure - 500)))

    @Slot()
    def karisikDegistir(self):
        self._karisik_ayarla(not self._karisik)

    def _karisik_ayarla(self, acik):
        if acik == self._karisik:
            return
        self._karisik = acik
        self._k.ayar_yaz("karisik", acik)
        if self._sira >= 0:
            simdi = self._kuyruk[self._sira]
            if acik:
                self._orijinal = list(self._kuyruk)
                kalan = self._kuyruk[self._sira + 1:]
                self._kuyruk = self._kuyruk[:self._sira + 1] + K.karistir(kalan)
            else:
                self._kuyruk = list(self._orijinal) or self._kuyruk
                self._sira = self._kuyruk.index(simdi) if simdi in self._kuyruk else 0
            self._kuyruk_yayinla()
        self.durumDegisti.emit()
        self._mpris_guncelle()

    @Slot()
    def tekrarDegistir(self):
        self._tekrar_ayarla((self._tekrar + 1) % 3)

    def _tekrar_ayarla(self, t):
        self._tekrar = t
        self._k.ayar_yaz("tekrar", t)
        self.durumDegisti.emit()
        self.kuyrukDegisti.emit()
        self._mpris_guncelle()

    @Slot(float)
    def sesAyarla(self, v):
        self._ses = max(0.0, min(1.0, v))
        self.durumDegisti.emit()
        self._mpris_guncelle()

    # Oynatıcıdan gelen geri bildirimler
    @Slot(bool)
    def durumBildir(self, oynuyor):
        if oynuyor != self._oynuyor:
            self._oynuyor = oynuyor
            self.durumDegisti.emit()
            self._mpris_guncelle()

    @Slot(int, int)
    def konumBildir(self, konum, sure):
        self._konum = konum
        if sure > 0:
            self._sure = sure
        self._mpris.guncelle(konum=konum * 1000)

    @Slot()
    def parcaBitti(self):
        self._sayac(tamam=True)
        if self._tekrar == 2:
            self._sayildi = False
            self.komut.emit("konum", 0)
            self.komut.emit("oynat", None)
            return
        if self._sira + 1 < len(self._kuyruk) or self._tekrar == 1:
            self._sira = self._sira + 1 if self._sira + 1 < len(self._kuyruk) else 0
            self._yukle_ve_cal()
        else:
            self._oynuyor = False
            self.durumDegisti.emit()
            self.komut.emit("konum", 0)
            self._mpris_guncelle()

    @Slot(str)
    def hataBildir(self, metin):
        c = self._calan()
        print("muzik: oynatma hatası", metin, c.get("yol"))
        if c:
            self.ileti.emit("Şarkı çalınamadı", f"“{c.get('baslik')}” açılamadı. Dosya taşınmış ya da bu biçim desteklenmiyor olabilir.")

    def _sayac(self, tamam):
        """Çalma sayısı: şarkı bitince ya da yarısı geçildikten sonra atlanınca bir artar (Apple Music gibi)."""
        i = self.calanKimlik
        if i < 0 or self._sayildi:
            return
        if tamam or (self._sure and self._konum >= self._sure * 0.5):
            self._k.calindi(i)
            s = self._sarkilar.get(i)
            if s:
                s["calma"] += 1
                s["sonCalma"] = time.time()
            self._m_sarki.guncelle_yerinde(lambda x: x["id"] == i)
        elif self._konum > 1000:
            self._k.calindi(i, atlandi=True)
        self._sayildi = True

    def _sayac_kapat(self):
        self._sayac(tamam=False)

    def _durumu_kaydet(self):
        self._k.ayar_yaz("ses", round(self._ses, 3))
        if self._kuyruk:
            self._k.ayar_yaz("son_durum", {"kuyruk": self._kuyruk[:2000], "orijinal": self._orijinal[:2000], "sira": self._sira,
                                           "konum": self._konum})

    def _son_durumu_ac(self):
        d = self._k.ayar("son_durum") or {}
        k = [i for i in d.get("kuyruk", []) if i in self._sarkilar]
        if k:
            self._kuyruk, self._orijinal = k, [i for i in d.get("orijinal", []) if i in self._sarkilar]
            self._sira = max(0, min(int(d.get("sira", 0)), len(k) - 1))
            QTimer.singleShot(0, lambda: self._yukle_ve_cal(oynat=False, konum=int(d.get("konum", 0))))

    @Slot()
    def kapaniyor(self):
        self._sayac_kapat()
        self._durumu_kaydet()

    # ── MPRIS ──────────────────────────────────────────────────
    def _mpris_guncelle(self, **ek):
        c = self._calan()
        self._mpris.guncelle(oynuyor=self._oynuyor, karisik=self._karisik, tekrar=self._tekrar, ses=self._ses,
                             sonrakiVar=self.sonrakiVar, calan=c, **ek)

    def _mpris_istegi(self, ad, deger):
        if ad == "oynatDuraklat":
            self.oynatDuraklat()
        elif ad == "oynat":
            if self._sira < 0:
                self.oynatDuraklat()
            else:
                self.komut.emit("oynat", None)
        elif ad in ("duraklat", "durdur"):
            self.komut.emit("duraklat", None)
            if ad == "durdur":
                self.konumaGit(0)
        elif ad == "sonraki":
            self.sonraki()
        elif ad == "onceki":
            self.onceki()
        elif ad == "atla":
            self.atla(int(deger))
        elif ad == "konum":
            self.konumaGit(int(deger))
        elif ad == "ses":
            self.sesAyarla(float(deger))
        elif ad == "karisik":
            self._karisik_ayarla(bool(deger))
        elif ad == "tekrar":
            self._tekrar_ayarla(int(deger))
        elif ad == "ac":
            self.dosyalariAc([str(deger)], True)
        elif ad == "one":
            self.oneGetir.emit()
        elif ad == "cik":
            from PySide6.QtGui import QGuiApplication
            self.kapaniyor()
            QGuiApplication.quit()

    mprisEtkin = Property(bool, lambda s: s._mpris.etkin, constant=True)

    # ── Akış servisleri ───────────────────────────────────────
    def _servis_listesi(self):
        return [s.sozluk() for s in self._servisler.values()]

    servisler = Property("QVariantList", _servis_listesi, notify=servislerDegisti)

    @Slot(str, result="QVariantMap")
    def servis(self, kimlik):
        s = self._servisler.get(kimlik)
        return s.sozluk() if s else {}

    def _servisleri_tazele(self):
        for s in self._servisler.values():
            if s.durum == "bagli" and time.time() - (s._ozet.get("guncelleme") or 0) > 1800:
                self.servisYenile(s.kimlik)

    @Slot(str, str)
    def servisBaglan(self, kimlik, arg):
        s = self._servisler.get(kimlik)
        if not s or s.durum == "baglaniyor":
            return
        s.durum, s.hata = "baglaniyor", ""
        self.servislerDegisti.emit()
        if isinstance(s, SV.YouTubeMuzik):          # giriş uygulama içindeki web görünümünde yapılır (Ana.qml)
            return
        arka(lambda: s.baglan(arg) if isinstance(s, SV.Deezer) else s.baglan(), lambda _: self.servislerDegisti.emit())

    @Slot(str)
    def servisIptal(self, kimlik):
        s = self._servisler.get(kimlik)
        if s:
            s.iptal()
            if isinstance(s, SV.YouTubeMuzik) and s.durum == "baglaniyor":
                s.durum = "bagli" if s.oturum_var() else "hazir"
            self.servislerDegisti.emit()

    @Slot(str)
    def servisKes(self, kimlik):
        s = self._servisler.get(kimlik)
        if s:
            if isinstance(s, SV.YouTubeMuzik) and self._web:
                self._web.cookieStore().deleteAllCookies()
                self._web.clearHttpCache()
            s.kes()
            self.servislerDegisti.emit()

    # ── YouTube Music web profili ─────────────────────────────
    def _web_kur(self):
        """Uygulamanın kendi web profili (çerezler ~/.local/share/angora/muzik/web, 0700). QtWebEngine yoksa None."""
        try:
            from PySide6.QtWebEngineQuick import QQuickWebEngineProfile
        except ImportError:
            return None
        yol = os.path.join(K.VERI, "web")
        os.makedirs(yol, mode=0o700, exist_ok=True)
        try:
            os.chmod(yol, 0o700)
        except OSError:
            pass
        pr = QQuickWebEngineProfile(self)
        pr.setStorageName("angora-muzik")
        pr.setOffTheRecord(False)
        pr.setPersistentStoragePath(yol)
        pr.setCachePath(os.path.join(yol, "onbellek"))
        pr.setPersistentCookiesPolicy(QQuickWebEngineProfile.PersistentCookiesPolicy.ForcePersistentCookies)
        from .muzik_ytmusic import TARAYICI
        pr.setHttpUserAgent(TARAYICI)                 # Google girişi gömülü tarayıcı imzasını reddediyor
        cs = pr.cookieStore()
        cs.cookieAdded.connect(lambda c: self._cerez(c, True))
        cs.cookieRemoved.connect(lambda c: self._cerez(c, False))
        cs.loadAllCookies()
        return pr

    def _cerez(self, c, eklendi):
        alan = c.domain().lstrip(".")
        if not (alan == "youtube.com" or alan.endswith(".youtube.com")):
            return
        yt = self._servisler.get("youtube")
        if not yt:
            return
        ad = bytes(c.name().data()).decode("latin-1")
        if eklendi:
            yt.cerezler[ad] = bytes(c.value().data()).decode("latin-1")
        else:
            yt.cerezler.pop(ad, None)
        self._yt_zaman.start()

    def _yt_oturum(self):
        yt = self._servisler.get("youtube")
        if not yt:
            return
        if yt.oturum_var():
            if yt.durum != "bagli":
                yt.durum, yt.hata = "bagli", ""
                self.servislerDegisti.emit()
            if time.time() - (yt._ozet.get("guncelleme") or 0) > 600:
                arka(yt.yenile, lambda _: self.servislerDegisti.emit())
        elif yt.durum == "bagli":
            yt.durum = "hazir"
            self.servislerDegisti.emit()

    webProfil = Property(QObject, lambda s: s._web, constant=True)
    webVar = Property(bool, lambda s: s._web is not None, constant=True)

    def _yerel_servisleri_tazele(self):
        """Spotify masaüstü uygulamasından API'siz okunabilen bilgiler (oturum kullanıcısı, şu an çalan)."""
        sp = self._servisler.get("spotify")
        if sp and hasattr(sp, "yerel_tazele") and not getattr(self, "_yerel_araniyor", False):
            self._yerel_araniyor = True

            def bitti(degisti):
                self._yerel_araniyor = False
                if degisti:
                    self.servislerDegisti.emit()
            arka(sp.yerel_tazele, bitti)

    webOynaticilar = Property("QVariantList", lambda s: [dict(w, logo=SV.simge_url(w["logo"])) for w in SV.WEB_OYNATICILAR],
                              constant=True)

    @Slot(str)
    def servisYenile(self, kimlik):
        s = self._servisler.get(kimlik)
        if s and s.durum == "bagli":
            arka(s.yenile, lambda _: self.servislerDegisti.emit())

    @Slot(str, str)
    def disAc(self, uri, url):
        """spotify: gibi uygulama adresleri, işleyen uygulama kuruluysa onunla; değilse web adresi tarayıcıda açılır."""
        if uri and ":" in uri and not uri.startswith("http"):
            sema = uri.split(":", 1)[0]
            k, c = calistir(["xdg-mime", "query", "default", "x-scheme-handler/" + sema], zaman=3)
            if k == 0 and c.strip():
                baslat_arka(["xdg-open", uri])
                return
        hedef = url or uri
        if hedef:
            baslat_arka(["xdg-open", hedef])

    # ── Aygıtlar ───────────────────────────────────────────────
    aygitlar = Property("QVariantList", lambda s: s._aygitlar, notify=aygitlarDegisti)

    @Slot()
    def aygitlariYenile(self):
        if getattr(self, "_aygit_araniyor", False):
            return
        self._aygit_araniyor = True

        def bitti(l):
            self._aygit_araniyor = False
            if l is None:
                return
            for a in l:
                a.update(self._istatistik.get(a["kimlik"], {}))
            onceki = {a["kimlik"] for a in self._aygitlar}
            if [(a["kimlik"], a["durum"], a.get("bos")) for a in l] != [(a["kimlik"], a["durum"], a.get("bos")) for a in self._aygitlar]:
                self._aygitlar = l
                self.aygitlarDegisti.emit()
            for a in l:
                if a["kimlik"] not in onceki and a["durum"] == "hazir" and a["tur"] != "angora":
                    self.aygitIstatistik(a["kimlik"])
        arka(AY.aygitlari_bul, bitti)

    def _aygit(self, kimlik):
        for a in self._aygitlar:
            if a["kimlik"] == kimlik:
                return a
        return None

    @Slot(str)
    def aygitIstatistik(self, kimlik):
        a = self._aygit(kimlik)
        if not a or a["durum"] != "hazir":
            return

        def bitti(ist):
            if not ist:
                return
            d = {"muzikSayi": ist["sayi"], "muzikBoyut": ist["boyut"], "yonetilen": ist["yonetilen"], "istatistik": True}
            self._istatistik[kimlik] = d
            for x in self._aygitlar:
                if x["kimlik"] == kimlik:
                    x.update(d)
            self._aygitlar = list(self._aygitlar)
            self.aygitlarDegisti.emit()
        arka(lambda: AY.muzik_istatistigi(a), bitti)

    @Slot(str)
    def aygitCikar(self, kimlik):
        a = self._aygit(kimlik)
        if a:
            arka(lambda: AY.cikar(a), lambda ok: (self.aygitlariYenile(), None if ok else
                                                  self.ileti.emit("Aygıt çıkarılamadı", "Aygıttaki dosyalar başka bir uygulamada açık olabilir.")))

    @Slot(str)
    def aygitBagla(self, kimlik):
        a = self._aygit(kimlik)
        if a:
            arka(lambda: AY.bagla(a), lambda _: self.aygitlariYenile())

    @Slot(str, result="QVariantMap")
    def aygitSecimi(self, kimlik):
        return self._k.ayar("aygit:" + kimlik, None) or {"mod": "hepsi", "listeler": [], "sanatcilar": [], "albumler": [],
                                                           "sil": False, "donusum": "", "listeleriYaz": True}

    @Slot(str, "QVariantMap")
    def aygitSecimiKaydet(self, kimlik, secim):
        self._k.ayar_yaz("aygit:" + kimlik, dict(secim))

    def _secili_sarkilar(self, secim):
        if secim.get("mod") != "secili":
            return list(self._sarkilar.values()), [x["id"] for x in self._listeler]
        ids = set()
        for l in secim.get("listeler") or []:
            ids.update(self._k.liste_sarkilari(int(l)))
        sanat = set(secim.get("sanatcilar") or [])
        albumler = set(secim.get("albumler") or [])
        for s in self._sarkilar.values():
            if s["albumSanatci"] in sanat or s["anahtar"] in albumler:
                ids.add(s["id"])
        return [self._sarkilar[i] for i in ids if i in self._sarkilar], [int(x) for x in secim.get("listeler") or []]

    def _plan(self, a, secim):
        sarkilar, listeler = self._secili_sarkilar(secim)
        db = [{"id": s["id"], "yol": s["yol"], "baslik": s["baslik"], "sanatci": s["sanatci"], "album_sanatci": s["albumSanatci"],
               "album": s["album"], "parca": s["parca"], "disk": s["disk"], "sure": s["sure"], "boyut": s["boyut"],
               "bit_hizi": s["bitHizi"], "ozet": s["ozet"]} for s in sarkilar]
        plan = AY.plan_kur(db, a, secim)
        return plan, db, listeler

    @Slot(str, "QVariantMap")
    def esitlemePlani(self, kimlik, secim):
        a = self._aygit(kimlik)
        if not a:
            return
        if a["tur"] == "angora":
            self.planHazir.emit(kimlik, {"ekleSayi": 0, "silSayi": 0, "gereken": 0, "kazanilan": 0, "sigar": True,
                                         "toplam": len(self._secili_sarkilar(secim)[0]), "angora": True})
            return

        def is_():
            plan, _, _ = self._plan(a, secim)
            return {"ekleSayi": len(plan["ekle"]), "silSayi": len(plan["sil"]), "gereken": plan["gereken"],
                    "kazanilan": plan["kazanilan"], "sigar": plan["sigar"], "toplam": plan["toplam"], "bos": plan["bos"]}
        arka(is_, lambda p: p and self.planHazir.emit(kimlik, p))

    esitleme = Property("QVariantMap", lambda s: s._esitleme, notify=esitlemeDegisti)

    @Slot(str, "QVariantMap")
    def esitle(self, kimlik, secim):
        a = self._aygit(kimlik)
        if not a or self._esitleme["aktif"]:
            return
        self.aygitSecimiKaydet(kimlik, secim)
        if secim.get("donusum") and not shutil.which("ffmpeg"):
            self.ileti.emit("Dönüştürme yapılamıyor", "ffmpeg bulunamadı. Dönüştürmeyi kapatıp yeniden deneyin.")
            return
        self._esitleme = {"aktif": True, "aygit": kimlik, "yapilan": 0, "toplam": 0, "metin": "Hazırlanıyor…"}
        self.esitlemeDegisti.emit()

        def is_():
            if a["tur"] == "angora":
                return self._angora_esitle(a, secim)
            plan, db, liste_ids = self._plan(a, secim)
            if not plan["sigar"]:
                return False, "Aygıtta yeterli boş alan yok. Daha az öğe seçin ya da dönüştürmeyi açın."
            hedefler = {}
            for s in db:
                uz, _ = AY.hedef_uzanti(s, secim.get("donusum"))
                hedefler[s["id"]] = AY.hedef_yol(s, uz)
            listeler = []
            if secim.get("listeleriYaz", True):
                for x in self._listeler:
                    if x["id"] in liste_ids:
                        listeler.append({"ad": x["ad"], "hedefler": [hedefler[i] for i in self._k.liste_sarkilari(x["id"]) if i in hedefler]})
            e = AY.Esitleyici(a, plan, secim, listeler, ilerleme=lambda y, t, m: self._esitlemeIlerleme.emit(y, t, m))
            self._esitleyici = e
            return e.calis()
        arka(is_, lambda v: self._esitlemeBitti.emit(bool(v and v[0]), (v or (False, "Beklenmeyen hata"))[1]))

    def _angora_esitle(self, a, secim):
        """NitroDrop eşine senkron (docs/muzik-senkron.md). Bağlantı, imza ve sertifika pini angora-drop servisindedir
        (D-Bus org.angoraos.NitroDrop); burada yalnız müzik uçları çağrılır."""
        istemci = AY.NitroMuzik(a)
        if not istemci.eslesmis():
            return False, "Bu aygıt NitroDrop ile eşleşmemiş. Ayarlar → NitroDrop'tan eşleştirip yeniden deneyin."
        try:
            uzak = istemci.manifest()
        except OSError as e:
            return False, f"Aygıtla bağlantı kurulamadı: {e}"
        sarkilar, _ = self._secili_sarkilar(secim)
        yerel = AY.manifest_kur(list(self._sarkilar.values()), [], self._k.ayar("cihaz_kimligi") or "", "")
        gonder, kaldir = AY.delta(yerel, uzak, [s["ozet"] for s in sarkilar if s["ozet"]])
        ozetten = {s["ozet"]: s for s in sarkilar}
        iptal = threading.Event()
        self._esitleyici = type("Iptal", (), {"iptal": iptal})()
        for n, o in enumerate(gonder):
            if iptal.is_set():
                return False, "Eşzamanlama durduruldu."
            s = ozetten[o]
            self._esitlemeIlerleme.emit(n, len(gonder), "Gönderiliyor: " + s["baslik"])
            try:
                istemci.parca_gonder(o, s["yol"], {k: s[k] for k in ("baslik", "sanatci", "album", "albumSanatci", "parca", "disk", "sure")})
            except OSError as e:
                return False, f"“{s['baslik']}” gönderilemedi: {e}"
        try:
            istemci.uygula({"kaldir": kaldir if secim.get("sil") else []})
        except OSError as e:
            return False, str(e)
        return True, ""

    def _esitleme_ilerledi(self, y, t, m):
        self._esitleme = dict(self._esitleme, yapilan=y, toplam=t, metin=m)
        self.esitlemeDegisti.emit()

    def _esitleme_bitti(self, basari, ileti):
        aygit = self._esitleme.get("aygit", "")
        self._esitleme = {"aktif": False, "aygit": "", "yapilan": 0, "toplam": 0, "metin": ""}
        self._esitleyici = None
        self.esitlemeDegisti.emit()
        a = self._aygit(aygit)
        if basari:
            self.ileti.emit("Eşzamanlama tamamlandı", (a or {}).get("ad", "Aygıt") + " güncel.")
        else:
            self.ileti.emit("Eşzamanlama tamamlanmadı", ileti)
        self._istatistik.pop(aygit, None)
        QTimer.singleShot(500, lambda: (self.aygitlariYenile(), self.aygitIstatistik(aygit)))

    @Slot()
    def esitlemeIptal(self):
        if self._esitleyici:
            self._esitleyici.iptal.set()

    @Slot(float, result=str)
    def sureYazi(self, sn):
        return _sure_yazi(sn)
