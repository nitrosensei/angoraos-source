"""Angora Kalem arka ucu (QML'de 'Kalem'): öğretmenin ekranın üstüne çizdiği sayfaların modeli.

Fatih Kalem'in (yalnız Windows) yerine: kalem, fosforlu kalem, nesne silgisi, çizgi/ok/dikdörtgen/elips, metin;
her sayfanın kendi zemini (ekranın üstü, beyaz tahta, kara tahta, kareli, çizgili), geri al / yinele, sayfa listesi,
PNG ve PDF olarak ~/Resimler/Kalem'e kaydetme.

Koordinatlar tüm ekranları kapsayan mantıksal genel koordinattır (KWin ile aynı; Ekran Alıntısı da böyle çalışır):
her ekranın katmanı nesneleri kendi ekranının köşesine göre kaydırarak çizer, ekranlar arası çizgi iki ekranda görünür.
Çizimin kendisi QML'dedir (QtQuick.Shapes); burada nesne listesi, geri alma kaydı, silgi isabeti ve dışa aktarma
(QPainter) vardır. Saf işlevler (sekil_noktalari, seyrelt, vurulur_mu, sayfa_ciz) testlerde Qt penceresi olmadan
çalışır (desktop/testler/test_kalem.py)."""
import math
import os

from PySide6.QtCore import (Qt, QObject, Signal, Slot, Property, QAbstractListModel, QModelIndex, QPointF, QRectF,
                            QSize, QSizeF, QMarginsF, QByteArray)
from PySide6.QtGui import (QImage, QPainter, QPainterPath, QPen, QColor, QFont, QPdfWriter, QPageSize, QPageLayout,
                           QPolygonF)
from PySide6.QtQuick import QQuickImageProvider

ARACLAR = ("kalem", "fosforlu", "cizgi", "ok", "dikdortgen", "elips", "metin")
SEKILLER = ("cizgi", "ok", "dikdortgen", "elips")
ZEMINLER = ("ekran", "beyaz", "kara", "kareli", "cizgili")
ZEMIN_RENK = {"beyaz": "#FFFFFF", "kara": "#1F3A2E", "kareli": "#FFFFFF", "cizgili": "#FFFFFF", "ekran": "#00000000"}
IZGARA = 40                     # kareli / çizgili zemin aralığı (mantıksal piksel)
IZGARA_RENK = "#C9DDF2"
EN_COK_SAYFA = 60
EN_COK_NOKTA = 20000            # tek çizgide (sınırsız bellek büyümesine karşı)
ELIPS_ADIM = 72


# ── Saf geometri ───────────────────────────────────────────────
def seyrelt(noktalar, esik=1.2):
    """Serbest çizginin art arda çok yakın noktalarını atar (düz liste [x0, y0, x1, y1, …]).
    İlk ve son nokta her zaman kalır; tek noktalı (dokunup bırakılan) çizgi nokta olarak kalır."""
    n = len(noktalar) - len(noktalar) % 2
    if n < 4:
        return [float(v) for v in noktalar[:n]]
    cikti = [float(noktalar[0]), float(noktalar[1])]
    e2 = esik * esik
    for i in range(2, n - 2, 2):
        x, y = float(noktalar[i]), float(noktalar[i + 1])
        dx, dy = x - cikti[-2], y - cikti[-1]
        if dx * dx + dy * dy >= e2:
            cikti += [x, y]
    cikti += [float(noktalar[n - 2]), float(noktalar[n - 1])]
    return cikti[:EN_COK_NOKTA * 2]


def sekil_noktalari(tur, x1, y1, x2, y2, kalinlik=4.0):
    """Şekli çizgi dizisine çevirir: tüm nesneler aynı yolla (çoklu çizgi) çizilir, silinir ve dışa aktarılır."""
    if tur == "cizgi":
        return [x1, y1, x2, y2]
    if tur == "ok":
        aci = math.atan2(y2 - y1, x2 - x1)
        uzunluk = math.hypot(x2 - x1, y2 - y1)
        bas = min(max(14.0, kalinlik * 4.0), max(uzunluk * 0.45, 6.0))
        sol = (x2 - bas * math.cos(aci - math.pi / 6), y2 - bas * math.sin(aci - math.pi / 6))
        sag = (x2 - bas * math.cos(aci + math.pi / 6), y2 - bas * math.sin(aci + math.pi / 6))
        return [x1, y1, x2, y2, sol[0], sol[1], x2, y2, sag[0], sag[1]]
    if tur == "dikdortgen":
        return [x1, y1, x2, y1, x2, y2, x1, y2, x1, y1]
    if tur == "elips":
        cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
        rx, ry = abs(x2 - x1) / 2, abs(y2 - y1) / 2
        l = []
        for i in range(ELIPS_ADIM + 1):
            t = 2 * math.pi * i / ELIPS_ADIM
            l += [cx + rx * math.cos(t), cy + ry * math.sin(t)]
        return l
    return []


def _parca_uzaklik2(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    u = dx * dx + dy * dy
    t = 0.0 if u == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / u))
    qx, qy = ax + t * dx - px, ay + t * dy - py
    return qx * qx + qy * qy


def sinir_kutusu(nesne):
    """(x0, y0, x1, y1) — çizgi kalınlığı dahil."""
    if nesne.get("tur") == "metin":
        x, y = nesne.get("x", 0.0), nesne.get("y", 0.0)
        boyut = nesne.get("boyut", 32)
        satirlar = (nesne.get("metin") or "").split("\n")
        en = max(len(s) for s in satirlar) * boyut * 0.6
        return x, y, x + en, y + len(satirlar) * boyut * 1.3
    n = nesne.get("noktalar") or []
    if len(n) < 2:
        return 0.0, 0.0, 0.0, 0.0
    xs, ys = n[0::2], n[1::2]
    k = nesne.get("kalinlik", 0) / 2
    return min(xs) - k, min(ys) - k, max(xs) + k, max(ys) + k


def vurulur_mu(nesne, x, y, yaricap):
    """Silgi (x, y) çevresinde yaricap kadar dokununca bu nesne silinir mi?"""
    x0, y0, x1, y1 = sinir_kutusu(nesne)
    if x < x0 - yaricap or x > x1 + yaricap or y < y0 - yaricap or y > y1 + yaricap:
        return False
    if nesne.get("tur") == "metin":
        return True
    n = nesne.get("noktalar") or []
    esik = yaricap + nesne.get("kalinlik", 0) / 2
    e2 = esik * esik
    if len(n) == 2:
        return (n[0] - x) ** 2 + (n[1] - y) ** 2 <= e2
    for i in range(0, len(n) - 3, 2):
        if _parca_uzaklik2(x, y, n[i], n[i + 1], n[i + 2], n[i + 3]) <= e2:
            return True
    return False


def renk_dogrula(renk, yedek="#FF3B30"):
    c = QColor(str(renk))
    return c.name(QColor.HexArgb if c.alpha() < 255 else QColor.HexRgb) if c.isValid() else yedek


def yeni_sayfa(zemin="beyaz"):
    return {"zemin": zemin if zemin in ZEMINLER else "beyaz", "nesneler": [], "geri": [], "ileri": []}


# ── Çizim (dışa aktarma ve küçük resimler) ──────────────────────
def zemin_ciz(p, zemin, alan, ekran_rengi=None):
    """alan: QRectF (genel koordinat). Ekran zemini: ekran_rengi verilmezse boş bırakılır (saydam)."""
    if zemin == "ekran":
        if ekran_rengi:
            p.fillRect(alan, QColor(ekran_rengi))
        return
    p.fillRect(alan, QColor(ZEMIN_RENK.get(zemin, "#FFFFFF")))
    if zemin in ("kareli", "cizgili"):
        kalem = QPen(QColor(IZGARA_RENK))
        kalem.setWidthF(1.0)
        kalem.setCosmetic(True)
        p.setPen(kalem)
        y = math.floor(alan.top() / IZGARA) * IZGARA
        while y <= alan.bottom():
            p.drawLine(QPointF(alan.left(), y), QPointF(alan.right(), y))
            y += IZGARA
        if zemin == "kareli":
            x = math.floor(alan.left() / IZGARA) * IZGARA
            while x <= alan.right():
                p.drawLine(QPointF(x, alan.top()), QPointF(x, alan.bottom()))
                x += IZGARA


def nesne_ciz(p, nesne):
    renk = QColor(nesne.get("renk", "#000000"))
    if nesne.get("tur") == "metin":
        f = QFont("Inter")
        f.setPixelSize(int(nesne.get("boyut", 32)))
        f.setWeight(QFont.DemiBold)
        p.setFont(f)
        p.setPen(renk)
        satir_y = float(nesne.get("y", 0))
        for s in (nesne.get("metin") or "").split("\n"):
            p.drawText(QPointF(float(nesne.get("x", 0)), satir_y + nesne.get("boyut", 32)), s)
            satir_y += nesne.get("boyut", 32) * 1.3
        return
    n = nesne.get("noktalar") or []
    if len(n) < 2:
        return
    renk.setAlphaF(renk.alphaF() * float(nesne.get("saydamlik", 1.0)))
    kalem = QPen(renk)
    kalem.setWidthF(float(nesne.get("kalinlik", 4)))
    kalem.setCapStyle(Qt.RoundCap)
    kalem.setJoinStyle(Qt.RoundJoin)
    p.setPen(kalem)
    p.setBrush(Qt.NoBrush)
    if len(n) == 2:
        p.drawPoint(QPointF(n[0], n[1]))
        return
    yol = QPainterPath(QPointF(n[0], n[1]))
    for i in range(2, len(n) - 1, 2):
        yol.lineTo(n[i], n[i + 1])
    p.drawPath(yol)


def sayfa_ciz(p, sayfa, alan, olcek=1.0, ekran_rengi=None):
    """Sayfayı (alan: genel koordinatta QRectF) ressama çizer; ressamın (0, 0)'ı alanın sol üst köşesi olur."""
    p.save()
    p.setRenderHint(QPainter.Antialiasing, True)
    p.setRenderHint(QPainter.TextAntialiasing, True)
    p.scale(olcek, olcek)
    p.translate(-alan.x(), -alan.y())
    p.setClipRect(alan)
    zemin_ciz(p, sayfa["zemin"], alan, ekran_rengi)
    for n in sayfa["nesneler"]:
        nesne_ciz(p, n)
    p.restore()


def sayfa_resmi(sayfa, alan, olcek=1.0, ekran_rengi=None):
    r = QImage(QSize(max(1, round(alan.width() * olcek)), max(1, round(alan.height() * olcek))),
               QImage.Format_ARGB32_Premultiplied)
    r.fill(Qt.transparent)
    p = QPainter(r)
    sayfa_ciz(p, sayfa, alan, olcek, ekran_rengi)
    p.end()
    return r


def pdf_yaz(yol, sayfalar, alan):
    """Her sayfa bir PDF sayfası; ekran zeminli sayfalar beyaz zeminle (ekranın kendisi PDF'e girmez)."""
    yazici = QPdfWriter(yol)
    yazici.setCreator("Angora Kalem")
    yazici.setTitle("Angora Kalem")
    yazici.setResolution(96)
    yazici.setPageLayout(QPageLayout(QPageSize(QSizeF(alan.width() * 0.75, alan.height() * 0.75), QPageSize.Point,
                                               "Kalem", QPageSize.ExactMatch),
                                     QPageLayout.Portrait, QMarginsF(0, 0, 0, 0)))
    p = QPainter(yazici)
    for i, s in enumerate(sayfalar):
        if i:
            yazici.newPage()
        sayfa_ciz(p, s, alan, 1.0, "#FFFFFF")
    p.end()


# ── Nesne modeli (QML Repeater'ı yalnız değişen satırları yeniden kurar) ──
class NesneModeli(QAbstractListModel):
    ROLLER = {Qt.UserRole + 1: b"tur", Qt.UserRole + 2: b"renk", Qt.UserRole + 3: b"kalinlik",
              Qt.UserRole + 4: b"saydamlik", Qt.UserRole + 5: b"yol", Qt.UserRole + 6: b"konumX", Qt.UserRole + 7: b"konumY",
              Qt.UserRole + 8: b"metin", Qt.UserRole + 9: b"boyut"}

    def __init__(self):
        super().__init__()
        self._l = []

    def rowCount(self, ust=QModelIndex()):
        return 0 if ust.isValid() else len(self._l)

    def roleNames(self):
        return {k: QByteArray(v) for k, v in self.ROLLER.items()}

    def data(self, i, rol=Qt.DisplayRole):
        if not i.isValid() or not 0 <= i.row() < len(self._l):
            return None
        ad = self.ROLLER.get(rol)
        if ad is None:
            return None
        n = self._l[i.row()]
        ad = ad.decode()
        if ad == "yol":
            if "_yol" not in n:
                v = n.get("noktalar") or []
                n["_yol"] = [QPointF(v[j], v[j + 1]) for j in range(0, len(v) - 1, 2)]
                if len(n["_yol"]) == 1:     # dokunup bırakılan nokta: çizilebilsin diye çok kısa bir çizgi
                    n["_yol"].append(QPointF(v[0] + 0.01, v[1]))
            return n["_yol"]
        if ad in ("konumX", "konumY"):
            return float(n.get("x" if ad == "konumX" else "y", 0.0))
        return n.get(ad, "" if ad in ("metin", "tur", "renk") else 0)

    def sifirla(self, liste):
        self.beginResetModel()
        self._l = liste
        self.endResetModel()

    def ekle(self, konum, nesne):
        self.beginInsertRows(QModelIndex(), konum, konum)
        self._l.insert(konum, nesne)
        self.endInsertRows()

    def cikar(self, konum):
        self.beginRemoveRows(QModelIndex(), konum, konum)
        n = self._l.pop(konum)
        self.endRemoveRows()
        return n


# ── Sayfa küçük resimleri: image://kalem/<sayfa>/<sürüm> ────────
class SayfaSaglayici(QQuickImageProvider):
    def __init__(self, arka):
        super().__init__(QQuickImageProvider.Image)
        self._arka = arka

    def requestImage(self, kimlik, boyut, istenen):
        try:
            i = int(kimlik.split("/")[0])
        except ValueError:
            i = -1
        a = self._arka
        if not 0 <= i < len(a._sayfalar):
            return QImage()
        en = istenen.width() if istenen.width() > 0 else 240
        olcek = en / max(1.0, a._alan.width())
        return sayfa_resmi(a._sayfalar[i], a._alan, olcek, "#3A3A40")


class KalemArka(QObject):
    degisti = Signal()              # sayfa sayısı/seçili sayfa/zemin/geri al durumu
    kaydedildi = Signal(str)        # dosya yolu
    hata = Signal(str)

    def __init__(self, motor=None):
        super().__init__()
        self._model = NesneModeli()
        self._sayfalar = [yeni_sayfa("ekran")]
        self._sayfa = 0
        self._surum = 0
        self._silinen = None        # silgi hareketi sürerken silinenler (tek geri alma adımı)
        self._alan = QRectF(0, 0, 1920, 1080)   # araç çubuğunun ekranı: küçük resim ve dışa aktarma alanı
        self._model.sifirla(self._sayfalar[0]["nesneler"])
        if motor is not None:
            motor.addImageProvider("kalem", SayfaSaglayici(self))

    def _s(self):
        return self._sayfalar[self._sayfa]

    def _bildir(self):
        self._surum += 1
        self.degisti.emit()

    # ── Özellikler ─────────────────────────────────────────────
    nesneler = Property(QObject, lambda s: s._model, constant=True)
    sayfa = Property(int, lambda s: s._sayfa, notify=degisti)
    sayfaSayisi = Property(int, lambda s: len(s._sayfalar), notify=degisti)
    zemin = Property(str, lambda s: s._s()["zemin"], notify=degisti)
    geriVar = Property(bool, lambda s: bool(s._s()["geri"]), notify=degisti)
    yineleVar = Property(bool, lambda s: bool(s._s()["ileri"]), notify=degisti)
    surum = Property(int, lambda s: s._surum, notify=degisti)
    enCokSayfa = Property(int, lambda s: EN_COK_SAYFA, constant=True)

    @Property(bool, notify=degisti)
    def bos(self):
        """Hiçbir sayfada çizim yok (kapatırken sorulmaz)."""
        return not any(s["nesneler"] for s in self._sayfalar)

    @Property("QVariantList", notify=degisti)
    def sayfaZeminleri(self):
        return [s["zemin"] for s in self._sayfalar]

    # ── Geri alma kaydı ────────────────────────────────────────
    def _kaydet(self, adim):
        s = self._s()
        s["geri"].append(adim)
        del s["geri"][:-200]
        s["ileri"].clear()

    def _uygula(self, adim, geri):
        """adim: {"ekle": [(konum, nesne)…]} | {"sil": [(konum, nesne)…]} | {"zemin": (eski, yeni)}"""
        s = self._s()
        if "zemin" in adim:
            s["zemin"] = adim["zemin"][0 if geri else 1]
            return
        ekle = ("ekle" in adim) != geri
        ogeler = adim.get("ekle") or adim.get("sil") or []
        if ekle:
            for konum, n in sorted(ogeler, key=lambda t: t[0]):
                self._model.ekle(min(konum, len(s["nesneler"])), n)
        else:
            for konum, _n in sorted(ogeler, key=lambda t: -t[0]):
                if 0 <= konum < len(s["nesneler"]):
                    self._model.cikar(konum)

    @Slot()
    def geriAl(self):
        s = self._s()
        if s["geri"]:
            adim = s["geri"].pop()
            self._uygula(adim, True)
            s["ileri"].append(adim)
            self._bildir()

    @Slot()
    def yinele(self):
        s = self._s()
        if s["ileri"]:
            adim = s["ileri"].pop()
            self._uygula(adim, False)
            s["geri"].append(adim)
            self._bildir()

    def _nesne_ekle(self, n):
        s = self._s()
        konum = len(s["nesneler"])
        self._model.ekle(konum, n)
        self._kaydet({"ekle": [(konum, n)]})
        self._bildir()

    # ── Çizim ──────────────────────────────────────────────────
    @Slot(str, str, float, float, "QVariantList")
    def cizgiEkle(self, tur, renk, kalinlik, saydamlik, noktalar):
        """Serbest çizgi (kalem / fosforlu). noktalar: düz liste, genel koordinat."""
        if tur not in ("kalem", "fosforlu"):
            return
        n = seyrelt([float(v) for v in noktalar])
        if len(n) < 2:
            return
        self._nesne_ekle({"tur": tur, "renk": renk_dogrula(renk), "kalinlik": max(0.5, min(120.0, kalinlik)),
                          "saydamlik": max(0.05, min(1.0, saydamlik)), "noktalar": n})

    @Slot(str, str, float, float, float, float, float)
    def sekilEkle(self, tur, renk, kalinlik, x1, y1, x2, y2):
        if tur not in SEKILLER or (abs(x2 - x1) < 2 and abs(y2 - y1) < 2):
            return
        self._nesne_ekle({"tur": tur, "renk": renk_dogrula(renk), "kalinlik": max(0.5, min(120.0, kalinlik)),
                          "saydamlik": 1.0, "noktalar": sekil_noktalari(tur, x1, y1, x2, y2, kalinlik)})

    @Slot(str, float, float, float, float, float, result="QVariantList")
    def sekilOnizleme(self, tur, x1, y1, x2, y2, kalinlik):
        v = sekil_noktalari(tur, x1, y1, x2, y2, kalinlik)
        return [QPointF(v[i], v[i + 1]) for i in range(0, len(v) - 1, 2)]

    @Slot(str, int, float, float, str)
    def metinEkle(self, renk, boyut, x, y, metin):
        metin = metin.strip("\n")[:2000]
        if not metin.strip():
            return
        self._nesne_ekle({"tur": "metin", "renk": renk_dogrula(renk), "boyut": max(10, min(200, boyut)),
                          "x": x, "y": y, "metin": metin, "kalinlik": 0, "saydamlik": 1.0})

    # ── Silgi: bir sürükleme tek geri alma adımı ────────────────
    @Slot()
    def silmeBasla(self):
        self._silinen = []

    @Slot(float, float, float)
    def silNokta(self, x, y, yaricap):
        s = self._s()
        degisti = False
        for i in range(len(s["nesneler"]) - 1, -1, -1):
            if vurulur_mu(s["nesneler"][i], x, y, yaricap):
                n = self._model.cikar(i)
                # Kayıttaki konumlar silme anındaki listeye göre: geri alırken küçükten büyüğe yerine konur
                if self._silinen is not None:
                    self._silinen = [(k - 1 if k > i else k, m) for k, m in self._silinen]
                    self._silinen.append((i, n))
                else:
                    self._kaydet({"sil": [(i, n)]})
                degisti = True
        if degisti:
            self._bildir()

    @Slot()
    def silmeBitir(self):
        silinen, self._silinen = self._silinen, None
        if silinen:
            self._kaydet({"sil": _ozgun_konumlar(silinen)})
            self._bildir()

    @Slot()
    def temizle(self):
        s = self._s()
        if not s["nesneler"]:
            return
        ogeler = list(enumerate(s["nesneler"]))
        self._model.beginResetModel()
        s["nesneler"].clear()
        self._model.endResetModel()
        self._kaydet({"sil": ogeler})
        self._bildir()

    # ── Sayfalar ───────────────────────────────────────────────
    def _sayfaya_gec(self, i):
        self._sayfa = i
        self._silinen = None
        self._model.sifirla(self._sayfalar[i]["nesneler"])
        self._bildir()

    @Slot(str)
    def sayfaEkle(self, zemin):
        if len(self._sayfalar) >= EN_COK_SAYFA:
            self.hata.emit(f"En çok {EN_COK_SAYFA} sayfa açılabilir.")
            return
        self._sayfalar.insert(self._sayfa + 1, yeni_sayfa(zemin))
        self._sayfaya_gec(self._sayfa + 1)

    @Slot(int)
    def sayfaSec(self, i):
        if 0 <= i < len(self._sayfalar) and i != self._sayfa:
            self._sayfaya_gec(i)

    @Slot(int)
    def sayfaSil(self, i):
        if not 0 <= i < len(self._sayfalar):
            return
        if len(self._sayfalar) == 1:
            self._sayfalar[0] = yeni_sayfa(self._sayfalar[0]["zemin"])
            self._sayfaya_gec(0)
            return
        del self._sayfalar[i]
        self._sayfaya_gec(min(self._sayfa if i > self._sayfa else max(0, self._sayfa - 1), len(self._sayfalar) - 1))

    @Slot(str)
    def zeminAyarla(self, zemin):
        s = self._s()
        if zemin in ZEMINLER and zemin != s["zemin"]:
            self._kaydet({"zemin": (s["zemin"], zemin)})
            s["zemin"] = zemin
            self._bildir()

    # ── Dışa aktarma ───────────────────────────────────────────
    @Slot(float, float, float, float)
    def alanAyarla(self, x, y, en, boy):
        if en > 0 and boy > 0:
            self._alan = QRectF(x, y, en, boy)

    def _dizin(self):
        from .ekran_arka import kullanici_dizini
        return kullanici_dizini("PICTURES", "Resimler", "Kalem")

    @Slot(str, float)
    def pngKaydet(self, ekran_adi, olcek):
        """Ekran zemininde ekranın görüntüsü (KWin; çizimler dahil, araç çubuğu QML'de önceden gizlenir),
        tahta zemininde sayfa doğrudan çizilir. olcek: ekranın piksel oranı."""
        from .ekran_arka import yeni_ad, kwin_yakala
        from .servis import arka
        sayfa, alan = self._s(), QRectF(self._alan)
        olcek = max(1.0, min(4.0, olcek or 1.0))

        def is_():
            yol = yeni_ad(self._dizin(), "Kalem", ".png")
            resim = None
            if sayfa["zemin"] == "ekran" and ekran_adi:
                try:
                    resim, _o = kwin_yakala("CaptureScreen", ekran_adi,
                                            secenek={"native-resolution": True, "include-cursor": False})
                except Exception:   # KWin yoksa (ön izleme) ya da izin verilmediyse: siyah zemin üstüne çizim
                    resim = None
            if resim is None or resim.isNull():
                resim = sayfa_resmi(sayfa, alan, olcek, "#000000" if sayfa["zemin"] == "ekran" else None)
            return yol if resim.save(yol, "PNG") else ""
        arka(is_, lambda yol: self.kaydedildi.emit(yol) if yol else self.hata.emit("Resim kaydedilemedi."))

    @Slot()
    def pdfKaydet(self):
        from .ekran_arka import yeni_ad
        try:
            yol = yeni_ad(self._dizin(), "Kalem", ".pdf")
            pdf_yaz(yol, self._sayfalar, self._alan)
        except OSError as e:
            self.hata.emit("PDF kaydedilemedi: " + str(e))
            return
        self.kaydedildi.emit(yol)

    @Slot(str)
    def klasoruAc(self, yol):
        import subprocess
        hedef = os.path.dirname(yol) if yol and os.path.isfile(yol) else self._dizin()
        try:
            subprocess.Popen(["xdg-open", hedef], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
        except OSError:
            pass


def _ozgun_konumlar(silinen):
    """Silgi sürüklemesinde art arda silinen nesnelerin, ilk listedeki konumları (geri alma sırasıyla yerine
    konabilsinler diye). silinen: [(o andaki konum, nesne)] silinme sırasıyla."""
    sonuc = []
    for konum, n in reversed(silinen):
        # Bundan SONRA silinenler, bundan önce yerine konacak: önceki konumlar bunu kaydırır
        k = konum
        for k2, _m in sorted(sonuc, key=lambda t: t[0]):
            if k2 <= k:
                k += 1
        sonuc.append((k, n))
    return sorted(sonuc, key=lambda t: t[0])
