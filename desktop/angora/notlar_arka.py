"""Notlar arka ucu (QML'de 'Notlar'): klasörler, notlar, zengin metin biçimlendirme, dışa aktarma, eşitleme.

Depo: notlar_depo.py. Eşitleme: notlar_imap.py (iCloud, Fastmail: IMAP "Notes") ve notlar_webdav.py (Nextcloud
Notlar API'si ya da WebDAV). Hesaplar Sistem Ayarları → İnternet Hesapları'ndan (pim_hesap.py) gelir.
Düzenleyici QML TextEdit'tir; biçim işlemleri aynı QTextDocument üzerinde QTextCursor ile yapılır (TextEdit.textDocument
buraya verilir), böylece geri al / yinele de çalışır."""
import html as htmlmod
import os
import re
import shutil
import threading
import time
import urllib.parse
import uuid

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QUrl, QFileSystemWatcher, QSizeF, QMarginsF
from PySide6.QtGui import (QGuiApplication, QTextDocument, QTextCursor, QTextCharFormat, QTextBlockFormat, QTextListFormat,
                           QTextTableFormat, QTextImageFormat, QTextFormat, QTextLength, QFont, QImage, QPdfWriter,
                           QPageSize, QPageLayout, QColor)

from . import notlar_depo as depo
from .servis import arka

SILINENLER = "silinenler"
ESITLEME_ARALIGI = 10 * 60 * 1000
AYLAR = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
GUNLER = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
STILLER = {"baslik": (1, 26), "altbaslik": (2, 20), "ust": (3, 16)}
NOT_SAGLAYICILARI = ("icloud", "fastmail", "nextcloud")
_PX = QTextFormat.Property.FontPixelSize.value
_AILE = QTextFormat.Property.FontFamilies.value
_SABIT = QTextFormat.Property.FontFixedPitch.value
_ZEMIN = QTextFormat.Property.BackgroundBrush.value
_NORMAL, _YARI, _KALIN = QFont.Weight.Normal.value, QFont.Weight.DemiBold.value, QFont.Weight.Bold.value


# ── Dönüştürücüler (iş parçacığında da çalışır) ─────────────────
def ozet(html):
    """HTML → {baslik, onizleme, duz, resim}: Apple Notlar gibi ilk satır başlık, sonraki satır ön izleme."""
    d = QTextDocument()
    d.setHtml(html)
    satirlar = [s.strip() for s in d.toPlainText().replace(" ", "\n").replace("￼", "").split("\n")]
    dolu = [s for s in satirlar if s]
    resim = ""
    b = d.begin()
    while b.isValid() and not resim:
        it = b.begin()
        while not it.atEnd():
            f = it.fragment()
            if f.isValid() and f.charFormat().isImageFormat():
                ad = f.charFormat().toImageFormat().name()
                resim = QUrl(ad).toLocalFile() if ad.startswith("file:") else ad
                break
            it += 1
        b = b.next()
    return {"baslik": (dolu[0] if dolu else "")[:120], "onizleme": (dolu[1] if len(dolu) > 1 else "")[:160],
            "duz": "\n".join(dolu)[:20000], "resim": resim}


def html_md(html):
    d = QTextDocument()
    d.setHtml(html)
    return d.toMarkdown(QTextDocument.MarkdownDialectGitHub)


def temiz(html):
    """Belgenin varsayılan yazı tipini HTML'e gömme: not her aygıtta oradaki düzenleyicinin yazısıyla görünsün."""
    return re.sub(r"<body style=\"[^\"]*\">", "<body>", html, count=1)


def md_html(md):
    d = QTextDocument()
    d.setMarkdown(md, QTextDocument.MarkdownDialectGitHub)
    # Markdown'daki ilk başlık Notlar'ın "Başlık" stilinde görünsün
    b = d.begin()
    while b.isValid():
        lv = b.blockFormat().headingLevel()
        if lv in (1, 2, 3):
            _blok_stil(QTextCursor(b), {1: "baslik", 2: "altbaslik", 3: "ust"}[lv])
        b = b.next()
    return temiz(d.toHtml())


def _blok_stil(c, tur):
    """Bir bloğa paragraf stili: baslik | altbaslik | ust | govde | es."""
    b = c.block()
    bf = b.blockFormat()
    bf.setHeadingLevel(STILLER[tur][0] if tur in STILLER else 0)
    bf.setNonBreakableLines(tur == "es")
    sec = QTextCursor(b)
    sec.setBlockFormat(bf)
    sec.movePosition(QTextCursor.EndOfBlock, QTextCursor.KeepAnchor)
    # Parçaların kendi biçimlerini (kalın, italik, bağlantı) koruyarak yalnız boyut / kalınlık / yazı ailesini değiştir
    it = b.begin()
    parcalar = []
    while not it.atEnd():
        f = it.fragment()
        if f.isValid():
            parcalar.append((f.position(), f.length(), f.charFormat()))
        it += 1
    for bas, uz, cf in parcalar or [(b.position(), 0, b.charFormat())]:
        cf = QTextCharFormat(cf)
        if cf.isImageFormat():
            continue
        cf.clearProperty(_PX)
        cf.clearProperty(_AILE)
        cf.clearProperty(_SABIT)
        cf.clearProperty(_ZEMIN)
        cf.setFontWeight(_NORMAL)
        if tur in STILLER:
            cf.setProperty(_PX, STILLER[tur][1])
            cf.setFontWeight(_KALIN)
        elif tur == "es":
            cf.setFontFamilies(["JetBrains Mono", "monospace"])
            cf.setFontFixedPitch(True)
        if uz:
            x = QTextCursor(b.document())
            x.setPosition(bas)
            x.setPosition(bas + uz, QTextCursor.KeepAnchor)
            x.setCharFormat(cf)
    if not parcalar:
        x = QTextCursor(b)
        cf = QTextCharFormat()
        if tur in STILLER:
            cf.setProperty(_PX, STILLER[tur][1])
            cf.setFontWeight(_KALIN)
        x.setBlockCharFormat(cf)
        c.setBlockCharFormat(cf)
        c.setCharFormat(cf)


def _girintisiz(b):
    """QTextList.remove() maddenin girintisini bloğa yazar; listeden çıkan blok sola yaslansın."""
    bf = b.blockFormat()
    bf.setIndent(0)
    QTextCursor(b).setBlockFormat(bf)


def tarih_yazi(t):
    if not t:
        return ""
    simdi = time.localtime()
    z = time.localtime(t)
    if z.tm_year == simdi.tm_year and z.tm_yday == simdi.tm_yday:
        return time.strftime("%H:%M", z)
    if z.tm_year == simdi.tm_year and simdi.tm_yday - z.tm_yday == 1:
        return "Dün"
    if time.time() - t < 6 * 86400:
        return GUNLER[z.tm_wday]
    return f"{z.tm_mday:02d}.{z.tm_mon:02d}.{z.tm_year}"


def tam_tarih(t):
    if not t:
        return ""
    z = time.localtime(t)
    return f"{z.tm_mday} {AYLAR[z.tm_mon - 1]} {z.tm_year} {z.tm_hour:02d}:{z.tm_min:02d}"


class NotlarArka(QObject):
    klasorlerDegisti = Signal()
    notlarDegisti = Signal()
    durumDegisti = Signal()
    bildirim = Signal(str, str)
    notGeldi = Signal(str, str)        # eşitleme sonrası açık not değiştiyse: klasör, kimlik

    def __init__(self):
        super().__init__()
        self._esitleniyor = False
        self._hatalar = []
        self._son = 0.0
        self._acik = ("", "")
        self._sonra_sil = set()
        self._kilit = threading.Lock()
        depo.klasorler()
        self._zaman = QTimer(self)
        self._zaman.setInterval(ESITLEME_ARALIGI)
        self._zaman.timeout.connect(self.esitle)
        self._zaman.start()
        self._gecikmeli = QTimer(self)
        self._gecikmeli.setSingleShot(True)
        self._gecikmeli.setInterval(5000)
        self._gecikmeli.timeout.connect(self.esitle)
        self._izleyici = QFileSystemWatcher(self)
        from .pim_hesap import DOSYA, AYAR_DIZINI
        os.makedirs(AYAR_DIZINI, exist_ok=True)
        self._izleyici.addPath(AYAR_DIZINI)
        self._hesap_imza = self._imza()
        self._izleyici.directoryChanged.connect(self._hesaplar_degisti)
        arka(depo.eskileri_temizle)
        QTimer.singleShot(400, self.esitle)

    # ── Hesaplar ──────────────────────────────────────────────
    def _hesaplar(self):
        try:
            from . import pim_hesap
            return [h for h in pim_hesap.oku() if h.get("saglayici") in NOT_SAGLAYICILARI
                    and (h.get("hizmetler") or {}).get("notlar", True)]
        except Exception:
            return []

    def _imza(self):
        return tuple(sorted(h["kimlik"] for h in self._hesaplar()))

    def _hesaplar_degisti(self, _y):
        im = self._imza()
        if im == self._hesap_imza:
            return
        eski = set(self._hesap_imza)
        self._hesap_imza = im
        # Kaldırılan hesabın yerel kopyası silinir (hesaptaki notlar silinmez)
        for kimlik, k in list(depo.klasorler().items()):
            if k.get("hesap") and k["hesap"] in eski and k["hesap"] not in im:
                depo.klasor_sil_kalici(kimlik)
        self.klasorlerDegisti.emit()
        self.notlarDegisti.emit()
        self.durumDegisti.emit()
        self.esitle()

    def _hesap_adi(self, h):
        return {"icloud": "iCloud", "fastmail": "Fastmail", "nextcloud": "Nextcloud"}.get(h.get("saglayici"), "Hesap")

    hesapVar = Property(bool, lambda s: bool(s._hesaplar()), notify=durumDegisti)
    esitleniyor = Property(bool, lambda s: s._esitleniyor, notify=durumDegisti)
    hatalar = Property("QVariantList", lambda s: s._hatalar, notify=durumDegisti)
    sonEsitleme = Property(float, lambda s: s._son * 1000, notify=durumDegisti)

    # ── Klasörler ─────────────────────────────────────────────
    @Property("QVariantList", notify=klasorlerDegisti)
    def gruplar(self):
        """[{hesap, ad, kullanici, saglayici, klasorler: [{kimlik, ad, sayi, uzak}]}] — Bu Bilgisayarda önce."""
        sayi = {}
        silinen = 0
        for kl, _, m in depo.notlar():
            if m.get("silinme"):
                silinen += 1
            else:
                sayi[kl] = sayi.get(kl, 0) + 1
        kl = depo.klasorler()
        hesaplar = {h["kimlik"]: h for h in self._hesaplar()}
        sonuc = []
        for hesap, baslik in [("", "Bu Bilgisayarda")] + [(k, self._hesap_adi(h)) for k, h in hesaplar.items()]:
            l = [{"kimlik": k, "ad": v["ad"], "sayi": sayi.get(k, 0), "kok": v.get("uzak") in ("Notes", "/") or k == depo.YEREL}
                 for k, v in sorted(kl.items(), key=lambda x: (not (x[1].get("uzak") in ("Notes", "/") or x[0] == depo.YEREL),
                                                                x[1]["ad"].lower()))
                 if (v.get("hesap") or "") == hesap and not v.get("sil")]
            h = hesaplar.get(hesap, {})
            sonuc.append({"hesap": hesap, "ad": baslik, "kullanici": h.get("kullanici", ""), "saglayici": h.get("saglayici", ""),
                          "klasorler": l})
        sonuc.append({"hesap": SILINENLER, "ad": "", "kullanici": "", "saglayici": "",
                      "klasorler": [{"kimlik": SILINENLER, "ad": "Son Silinenler", "sayi": silinen, "kok": False}] if silinen else []})
        return sonuc

    @Slot(str, str, result=str)
    def klasorEkle(self, ad, hesap):
        ad = " ".join((ad or "").split())[:60]
        if not ad:
            return ""
        k = depo.klasor_ekle(ad, hesap if hesap != SILINENLER else "")
        self.klasorlerDegisti.emit()
        if hesap:
            self._gecikmeli.start()
        return k

    @Slot(str, str)
    def klasorAdDegistir(self, kimlik, ad):
        ad = " ".join((ad or "").split())[:60]
        k = depo.klasorler()
        if not ad or kimlik not in k:
            return
        if k[kimlik].get("hesap"):        # sunucuda yeniden adlandırma yerine: notlar yeni klasöre taşınır
            yeni = depo.klasor_ekle(ad, k[kimlik]["hesap"])
            for _, n, _m in depo.notlar(kimlik):
                depo.tasi(kimlik, n, yeni)
            self._klasor_kaldir(kimlik)
            self._gecikmeli.start()
        else:
            k[kimlik]["ad"] = ad
            depo.klasorleri_yaz(k)
        self.klasorlerDegisti.emit()
        self.notlarDegisti.emit()

    def _klasor_kaldir(self, kimlik):
        k = depo.klasorler()
        if kimlik not in k:
            return
        if k[kimlik].get("hesap") and k[kimlik].get("uzak"):
            k[kimlik]["sil"] = True      # eşitleme sunucudaki klasörü de kaldırır, sonra yerelden siler
            depo.klasorleri_yaz(k)
        else:
            depo.klasor_sil_kalici(kimlik)

    @Slot(str)
    def klasorSil(self, kimlik):
        """Klasördeki notlar Son Silinenler'e (hesabın ana klasörü üzerinden) gider, klasör kaldırılır."""
        k = depo.klasorler()
        if kimlik not in k or kimlik == depo.YEREL:
            return
        hesap = k[kimlik].get("hesap", "")
        ana = depo.YEREL if not hesap else next((x for x, v in k.items() if v.get("hesap") == hesap
                                                 and v.get("uzak") in ("Notes", "/")), depo.YEREL)
        for _, n, m in depo.notlar(kimlik):
            depo.sil_isaretle(kimlik, n)
            if ana != kimlik:
                depo.tasi(kimlik, n, ana)
        self._klasor_kaldir(kimlik)
        self.klasorlerDegisti.emit()
        self.notlarDegisti.emit()
        if hesap:
            self._gecikmeli.start()

    # ── Not listesi ───────────────────────────────────────────
    @Slot(str, str, result="QVariantList")
    def liste(self, klasor, arama):
        arama = (arama or "").strip().casefold()
        k = depo.klasorler()
        l = []
        for kl, kimlik, m in depo.notlar(None if klasor in ("", SILINENLER) or arama else klasor):
            if kl not in k or k[kl].get("sil"):
                continue
            if klasor == SILINENLER:
                if not m.get("silinme"):
                    continue
            elif m.get("silinme"):
                continue
            if arama:
                if arama not in (m.get("duz") or "").casefold():
                    continue
            l.append({"kimlik": kimlik, "klasor": kl, "klasorAd": k[kl]["ad"], "baslik": m.get("baslik") or "Yeni Not",
                      "onizleme": m.get("onizleme") or "", "tarih": tarih_yazi(m.get("degisme")),
                      "degisme": m.get("degisme") or 0, "sabit": bool(m.get("sabit")) and klasor != SILINENLER,
                      "resim": ("file://" + m["resim"]) if m.get("resim") and os.path.isfile(m["resim"]) else "",
                      "salt": bool(m.get("salt")), "kalan": max(0, depo.SILINEN_GUN - int((time.time() - (m.get("silinme") or time.time())) / 86400))})
        l.sort(key=lambda x: (not x["sabit"], -x["degisme"]))
        return l

    @Slot(str, str, result="QVariantMap")
    def bilgi(self, klasor, kimlik):
        m = depo.meta(klasor, kimlik)
        if not m:
            return {}
        k = depo.klasorler().get(klasor, {})
        return {"kimlik": kimlik, "klasor": klasor, "baslik": m.get("baslik") or "Yeni Not", "tarih": tam_tarih(m.get("degisme")),
                "sabit": bool(m.get("sabit")), "silinmis": bool(m.get("silinme")), "salt": bool(m.get("salt")),
                "hesap": k.get("hesap", ""), "klasorAd": k.get("ad", "")}

    # ── Not işlemleri ─────────────────────────────────────────
    @Slot(str, result=str)
    def yeniNot(self, klasor):
        k = depo.klasorler()
        if klasor not in k or k[klasor].get("sil"):
            klasor = depo.YEREL
        kimlik = depo.yeni_kimlik()
        d = QTextDocument()
        _blok_stil(QTextCursor(d), "baslik")
        depo.kaydet(klasor, kimlik, temiz(d.toHtml()), {"baslik": "", "onizleme": "", "duz": "", "resim": ""}, kirli=False)
        m = depo.meta(klasor, kimlik)
        m["yeni"] = True
        depo.meta_yaz(klasor, kimlik, m)
        self.notlarDegisti.emit()
        self.klasorlerDegisti.emit()
        return kimlik

    @Slot(str, str)
    def bosIseTemizle(self, klasor, kimlik):
        """Hiç yazılmadan bırakılan yeni not iz bırakmaz (Apple Notlar gibi)."""
        m = depo.meta(klasor, kimlik)
        if m and m.get("yeni") and not (m.get("duz") or "").strip() and not m.get("resim"):
            depo.kalici_sil(klasor, kimlik)
            self.notlarDegisti.emit()
            self.klasorlerDegisti.emit()

    @Slot(QObject, str, str)
    def yukle(self, belge, klasor, kimlik):
        d = belge.textDocument()
        self._acik = (klasor, kimlik)
        d.setBaseUrl(QUrl.fromLocalFile(depo.ek_dizini(klasor, kimlik) + "/"))
        d.setHtml(temiz(depo.icerik(klasor, kimlik)))
        d.clearUndoRedoStacks()
        d.setModified(False)
        self._ilk = (klasor, kimlik, temiz(d.toHtml()))

    @Slot(QObject, str, str)
    def kaydet(self, belge, klasor, kimlik):
        d = belge.textDocument()
        if not kimlik or klasor not in depo.klasorler():
            return
        html = temiz(d.toHtml())
        oz = ozet(html)
        m = depo.meta(klasor, kimlik)
        if m is None:
            # Not dosyası altından silinmiş (ör. boş not temizliği): yazılan bir şey varsa kaybolmasın, yeniden oluştur
            if not (oz["duz"] or oz["resim"]):
                return
        elif html == depo.icerik(klasor, kimlik) or getattr(self, "_ilk", None) == (klasor, kimlik, html):
            return
        ek = {"yeni": False} if oz["duz"] or oz["resim"] else {}
        depo.kaydet(klasor, kimlik, html, oz, kirli=True, ek_meta=ek)
        self.notlarDegisti.emit()
        if depo.klasorler().get(klasor, {}).get("hesap"):
            self._gecikmeli.start()
        del m

    @Slot(str, str, bool)
    def sabitle(self, klasor, kimlik, acik):
        m = depo.meta(klasor, kimlik)
        if m is None:
            return
        m["sabit"] = acik
        m["kirli"] = True if depo.klasorler().get(klasor, {}).get("hesap") else m.get("kirli")
        depo.meta_yaz(klasor, kimlik, m)
        self.notlarDegisti.emit()

    @Slot(str, str)
    def sil(self, klasor, kimlik):
        depo.sil_isaretle(klasor, kimlik)
        self.notlarDegisti.emit()
        self.klasorlerDegisti.emit()
        if depo.klasorler().get(klasor, {}).get("hesap"):
            self._gecikmeli.start()

    @Slot(str, str)
    def geriAl(self, klasor, kimlik):
        depo.sil_isaretle(klasor, kimlik, geri=True)
        self.notlarDegisti.emit()
        self.klasorlerDegisti.emit()
        if depo.klasorler().get(klasor, {}).get("hesap"):
            self._gecikmeli.start()

    @Slot(str, str)
    def kaliciSil(self, klasor, kimlik):
        m = depo.meta(klasor, kimlik) or {}
        if m.get("uzak"):          # sunucudan silinmesi eşitlemede; sonra yerelden
            m["kirli"] = True
            depo.meta_yaz(klasor, kimlik, m)
            self._gecikmeli.start()
        depo.kalici_sil(klasor, kimlik) if not m.get("uzak") else self._sonra_sil.add((klasor, kimlik))
        self.notlarDegisti.emit()
        self.klasorlerDegisti.emit()

    @Slot(str, str, str)
    def tasi(self, klasor, kimlik, hedef):
        if klasor == hedef or hedef not in depo.klasorler():
            return
        depo.tasi(klasor, kimlik, hedef)
        self.notlarDegisti.emit()
        self.klasorlerDegisti.emit()
        if depo.klasorler().get(klasor, {}).get("hesap") or depo.klasorler().get(hedef, {}).get("hesap"):
            self._gecikmeli.start()

    @Slot(result="QVariantList")
    def tasimaHedefleri(self):
        l = []
        for g in self.gruplar:
            if g["hesap"] == SILINENLER:
                continue
            for k in g["klasorler"]:
                l.append({"kimlik": k["kimlik"], "ad": k["ad"], "grup": g["ad"]})
        return l

    # ── Biçimlendirme ─────────────────────────────────────────
    def _imlec(self, belge, bas, son):
        c = QTextCursor(belge.textDocument())
        c.setPosition(max(0, bas))
        c.setPosition(max(0, son), QTextCursor.KeepAnchor)
        return c

    def _bloklar(self, d, bas, son):
        b = d.findBlock(min(bas, son))
        bit = d.findBlock(max(bas, son))
        while b.isValid():
            yield b
            if b == bit:
                break
            b = b.next()

    @Slot(QObject, int, int, result="QVariantMap")
    def durum(self, belge, bas, son):
        """Araç çubuğu için: imleçteki biçim."""
        d = belge.textDocument()
        c = QTextCursor(d)
        c.setPosition(max(0, min(bas, d.characterCount() - 1)))
        if son > bas:
            c.setPosition(min(bas + 1, d.characterCount() - 1))
        cf = c.charFormat()
        bf = c.blockFormat()
        lst = c.currentList()
        lv = bf.headingLevel()
        stil = {1: "baslik", 2: "altbaslik", 3: "ust"}.get(lv, "es" if cf.fontFixedPitch() else "govde")
        liste = ""
        if lst:
            liste = "onay" if bf.marker() != QTextBlockFormat.MarkerType.NoMarker else (
                "numara" if lst.format().style() == QTextListFormat.ListDecimal else "madde")
        return {"kalin": cf.fontWeight() >= _YARI and lv == 0, "italik": cf.fontItalic(), "alti": cf.fontUnderline() and not cf.isAnchor(),
                "ustu": cf.fontStrikeOut(), "stil": stil, "liste": liste, "tablo": c.currentTable() is not None,
                "baglanti": cf.anchorHref() if cf.isAnchor() else ""}

    @Slot(QObject, int, int, str)
    def stil(self, belge, bas, son, tur):
        d = belge.textDocument()
        c = QTextCursor(d)
        c.beginEditBlock()
        for b in list(self._bloklar(d, bas, son)):
            _blok_stil(QTextCursor(b), tur)
        c.endEditBlock()

    @Slot(QObject, int, int, str)
    def bicim(self, belge, bas, son, ozellik):
        """kalin | italik | alti | ustu — seçim yoksa imleçteki sözcüğe uygulanır."""
        c = self._imlec(belge, bas, son)
        if not c.hasSelection():
            c.select(QTextCursor.WordUnderCursor)
            if not c.hasSelection():
                return
        ic = QTextCursor(c)
        ic.setPosition(c.selectionStart() + 1)
        cf0 = ic.charFormat()
        cf = QTextCharFormat()
        if ozellik == "kalin":
            cf.setFontWeight(_NORMAL if cf0.fontWeight() >= _YARI else _KALIN)
        elif ozellik == "italik":
            cf.setFontItalic(not cf0.fontItalic())
        elif ozellik == "alti":
            cf.setFontUnderline(not cf0.fontUnderline())
        elif ozellik == "ustu":
            cf.setFontStrikeOut(not cf0.fontStrikeOut())
        c.mergeCharFormat(cf)

    @Slot(QObject, int, int, str)
    def listeYap(self, belge, bas, son, tur):
        """madde | numara | onay — aynı tür yeniden seçilirse liste kalkar."""
        d = belge.textDocument()
        c = self._imlec(belge, bas, son)
        mevcut = self.durum(belge, bas, bas)["liste"]
        c.beginEditBlock()
        bloklar = list(self._bloklar(d, bas, son))
        if mevcut == tur:
            for b in bloklar:
                lst = b.textList()
                if lst:
                    lst.remove(b)
                x = QTextCursor(b)
                bf = b.blockFormat()
                bf.setIndent(0)
                bf.setMarker(QTextBlockFormat.MarkerType.NoMarker)
                x.setBlockFormat(bf)
        else:
            lf = QTextListFormat()
            lf.setStyle(QTextListFormat.ListDecimal if tur == "numara" else QTextListFormat.ListDisc)
            lf.setIndent(1)
            for b in bloklar:
                if b.blockFormat().headingLevel():
                    _blok_stil(QTextCursor(b), "govde")
            ilk = QTextCursor(bloklar[0])
            lst = bloklar[0].textList()
            secili = {b.blockNumber() for b in bloklar}
            if lst and all(lst.item(i).blockNumber() in secili for i in range(lst.count())):
                lst.setFormat(lf)          # listenin tamamı seçili: yalnız türü değişir
            else:
                for b in bloklar:          # yalnız seçili maddeler yeni listeye geçer
                    if b.textList():
                        b.textList().remove(b)
                        _girintisiz(b)
                lst = ilk.createList(lf)
            for b in bloklar:
                if b.textList() != lst:
                    if b.textList():
                        b.textList().remove(b)
                    lst.add(b)
                x = QTextCursor(b)
                bf = b.blockFormat()
                bf.setMarker(QTextBlockFormat.MarkerType.Unchecked if tur == "onay" else QTextBlockFormat.MarkerType.NoMarker)
                x.setBlockFormat(bf)
        c.endEditBlock()

    @Slot(QObject, int, result=int)
    def blokBasi(self, belge, konum):
        return belge.textDocument().findBlock(konum).position()

    @Slot(QObject, int, result=bool)
    def onayli(self, belge, konum):
        b = belge.textDocument().findBlock(konum)
        return b.isValid() and b.textList() is not None and b.blockFormat().marker() != QTextBlockFormat.MarkerType.NoMarker

    @Slot(QObject, int)
    def onayDegistir(self, belge, konum):
        b = belge.textDocument().findBlock(konum)
        if not self.onayli(belge, konum):
            return
        bf = b.blockFormat()
        isaretli = bf.marker() == QTextBlockFormat.MarkerType.Checked
        bf.setMarker(QTextBlockFormat.MarkerType.Unchecked if isaretli else QTextBlockFormat.MarkerType.Checked)
        QTextCursor(b).setBlockFormat(bf)

    @Slot(QObject, int, result=int)
    def enterIsle(self, belge, konum):
        """Enter: başlıktan sonra gövdeye geç; boş liste satırında listeden çık. İşlendiyse yeni imleç konumu, yoksa -1."""
        d = belge.textDocument()
        b = d.findBlock(konum)
        c = QTextCursor(d)
        c.setPosition(konum)
        if b.blockFormat().headingLevel() and konum == b.position() + b.length() - 1:
            c.beginEditBlock()
            c.insertBlock()
            _blok_stil(c, "govde")
            c.endEditBlock()
            return c.position()
        if b.textList() and not b.text().strip():
            c.beginEditBlock()
            b.textList().remove(b)
            bf = b.blockFormat()
            bf.setIndent(0)
            bf.setMarker(QTextBlockFormat.MarkerType.NoMarker)
            c.setBlockFormat(bf)
            c.endEditBlock()
            return c.position()
        if b.textList() and b.blockFormat().marker() == QTextBlockFormat.MarkerType.Checked:
            c.beginEditBlock()       # işaretli maddeden sonra yeni madde işaretsiz başlar
            c.insertBlock()
            bf = c.blockFormat()
            bf.setMarker(QTextBlockFormat.MarkerType.Unchecked)
            c.setBlockFormat(bf)
            c.endEditBlock()
            return c.position()
        return -1

    @Slot(QObject, int, int, result=bool)
    def girinti(self, belge, konum, yon):
        """Tab / Shift+Tab: liste maddesini bir düzey içeri ya da dışarı alır. Liste değilse False."""
        b = belge.textDocument().findBlock(konum)
        lst = b.textList()
        if not lst:
            return False
        lf = QTextListFormat(lst.format())
        yeni = lf.indent() + (1 if yon > 0 else -1)
        c = QTextCursor(b)
        c.beginEditBlock()
        if yeni < 1:
            lst.remove(b)
            bf = b.blockFormat()
            bf.setIndent(0)
            bf.setMarker(QTextBlockFormat.MarkerType.NoMarker)
            c.setBlockFormat(bf)
        else:
            lf.setIndent(min(yeni, 6))
            if lf.style() == QTextListFormat.ListDisc and yon > 0:
                lf.setStyle(QTextListFormat.ListCircle)
            elif lf.style() == QTextListFormat.ListCircle and yon < 0:
                lf.setStyle(QTextListFormat.ListDisc)
            onceki = b.previous()
            hedef = None
            while onceki.isValid() and onceki.textList():      # aynı düzeydeki önceki listeye katıl
                if onceki.textList() != lst and onceki.textList().format().indent() == lf.indent():
                    hedef = onceki.textList()
                    break
                onceki = onceki.previous()
            isaret = b.blockFormat().marker()
            if hedef:
                lst.remove(b)
                _girintisiz(b)
                hedef.add(b)
            else:
                c.createList(lf)
            bf = b.blockFormat()
            bf.setMarker(isaret)
            QTextCursor(b).setBlockFormat(bf)
        c.endEditBlock()
        return True

    @Slot(QObject, int, int, int)
    def tablo(self, belge, konum, satir, sutun):
        c = QTextCursor(belge.textDocument())
        c.setPosition(konum)
        tf = QTextTableFormat()
        tf.setBorder(1)
        tf.setBorderStyle(QTextFrameFormatBorder.BorderStyle_Solid)
        tf.setCellPadding(6)
        tf.setCellSpacing(0)
        tf.setBorderCollapse(True)
        tf.setBorderBrush(QColor(142, 142, 147, 140))
        tf.setWidth(QTextLength(QTextLength.PercentageLength, 100))
        c.beginEditBlock()
        if c.block().text():
            c.movePosition(QTextCursor.EndOfBlock)
            c.insertBlock()
            _blok_stil(c, "govde")
        if c.block().textList():
            c.block().textList().remove(c.block())
            bf = c.blockFormat()
            bf.setIndent(0)
            bf.setMarker(QTextBlockFormat.MarkerType.NoMarker)
            c.setBlockFormat(bf)
        c.insertTable(max(1, satir), max(1, sutun), tf)
        c.endEditBlock()

    @Slot(QObject, int, str)
    def tabloIslem(self, belge, konum, islem):
        """satirEkle | sutunEkle | satirSil | sutunSil"""
        c = QTextCursor(belge.textDocument())
        c.setPosition(konum)
        t = c.currentTable()
        if not t:
            return
        h = t.cellAt(c)
        if islem == "satirEkle":
            t.insertRows(h.row() + 1, 1)
        elif islem == "sutunEkle":
            t.insertColumns(h.column() + 1, 1)
        elif islem == "satirSil":
            t.removeRows(h.row(), 1) if t.rows() > 1 else t.removeRows(0, 1)
        elif islem == "sutunSil":
            t.removeColumns(h.column(), 1) if t.columns() > 1 else t.removeRows(0, t.rows())

    def _resim_yaz(self, belge, konum, klasor, kimlik, kaynak_yol=None, imaj=None):
        dizin = depo.ek_dizini(klasor, kimlik)
        os.makedirs(dizin, exist_ok=True)
        if kaynak_yol:
            ad = depo.guvenli_ad(os.path.basename(kaynak_yol))
            hedef = os.path.join(dizin, ad)
            if os.path.exists(hedef):
                k, u = os.path.splitext(ad)
                hedef = os.path.join(dizin, f"{k}-{uuid.uuid4().hex[:6]}{u}")
            shutil.copyfile(kaynak_yol, hedef)
            imaj = QImage(hedef)
        else:
            hedef = os.path.join(dizin, f"Resim-{time.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:4]}.png")
            imaj.save(hedef, "PNG")
        if imaj is None or imaj.isNull():
            try:
                os.remove(hedef)
            except OSError:
                pass
            return False
        f = QTextImageFormat()
        f.setName(QUrl.fromLocalFile(hedef).toString())
        g = min(560, imaj.width())
        f.setWidth(g)
        f.setHeight(imaj.height() * g / max(1, imaj.width()))
        c = QTextCursor(belge.textDocument())
        c.setPosition(konum)
        c.beginEditBlock()
        if c.block().text().strip():
            c.movePosition(QTextCursor.EndOfBlock)
            c.insertBlock()
        c.insertImage(f)
        c.insertBlock()
        c.endEditBlock()
        return True

    @Slot(QObject, int, str, str, str, result=bool)
    def resimEkle(self, belge, konum, klasor, kimlik, url):
        yol = QUrl(url).toLocalFile() if "://" in url else url
        if not os.path.isfile(yol):
            return False
        return self._resim_yaz(belge, konum, klasor, kimlik, kaynak_yol=yol)

    @Slot(result=bool)
    def panodaResim(self):
        md = QGuiApplication.clipboard().mimeData()
        return bool(md and md.hasImage() and not md.hasText())

    @Slot(QObject, int, str, str, result=bool)
    def panodanResim(self, belge, konum, klasor, kimlik):
        im = QGuiApplication.clipboard().image()
        if im.isNull():
            return False
        return self._resim_yaz(belge, konum, klasor, kimlik, imaj=im)

    @Slot(str, result=bool)
    def resimMi(self, url):
        yol = QUrl(url).toLocalFile() if "://" in url else url
        return os.path.splitext(yol)[1].lower() in (".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg", ".heic", ".avif")

    @Slot(QObject, int, int, str)
    def baglanti(self, belge, bas, son, url):
        url = url.strip()
        if url and not re.match(r"^[a-z][a-z0-9+.-]*:", url, re.I):
            url = ("mailto:" + url) if "@" in url and "/" not in url else "https://" + url
        c = self._imlec(belge, bas, son)
        cf = QTextCharFormat()
        if url:
            cf.setAnchor(True)
            cf.setAnchorHref(url)
            cf.setFontUnderline(True)
            cf.setForeground(QColor("#0A84FF"))
        else:
            cf.setAnchor(False)
            cf.setAnchorHref("")
            cf.setFontUnderline(False)
            cf.clearForeground()
        if c.hasSelection():
            c.mergeCharFormat(cf)
        elif url:
            c.insertText(url, cf)
            c.setCharFormat(QTextCharFormat())

    # ── Dışa aktarma ──────────────────────────────────────────
    @Slot(str, str, str, str, result=str)
    def disaAktar(self, klasor, kimlik, tur, hedef_url):
        """tur: html | md | pdf. Hata iletisi döner; boşsa tamam."""
        hedef = QUrl(hedef_url).toLocalFile() if "://" in hedef_url else hedef_url
        html = depo.icerik(klasor, kimlik)
        d = QTextDocument()
        d.setBaseUrl(QUrl.fromLocalFile(depo.ek_dizini(klasor, kimlik) + "/"))
        d.setHtml(html)
        try:
            if tur == "md":
                with open(hedef, "w", encoding="utf-8") as f:
                    f.write(d.toMarkdown(QTextDocument.MarkdownDialectGitHub))
            elif tur == "html":
                import base64
                import mimetypes

                def gom(m):
                    y = QUrl(m.group(2)).toLocalFile() if m.group(2).startswith("file:") else m.group(2)
                    if not os.path.isfile(y):
                        return m.group(0)
                    with open(y, "rb") as f:
                        veri = base64.b64encode(f.read()).decode()
                    return f'{m.group(1)}data:{mimetypes.guess_type(y)[0] or "image/png"};base64,{veri}{m.group(3)}'
                metin = re.sub(r'(<img[^>]*?src=")([^"]+)(")', gom, d.toHtml())
                baslik = htmlmod.escape((depo.meta(klasor, kimlik) or {}).get("baslik") or "Not")
                metin = metin.replace("<head>", f"<head><title>{baslik}</title><style>body{{font-family:Inter,-apple-system,\"Segoe UI\",sans-serif;font-size:15px;line-height:1.45;max-width:760px;margin:40px auto;padding:0 20px}}img{{max-width:100%;height:auto}}</style>", 1)
                with open(hedef, "w", encoding="utf-8") as f:
                    f.write(metin)
            elif tur == "pdf":
                y = QPdfWriter(hedef)
                y.setPageSize(QPageSize(QPageSize.A4))
                y.setPageMargins(QMarginsF(18, 18, 18, 18), QPageLayout.Millimeter)
                y.setTitle((depo.meta(klasor, kimlik) or {}).get("baslik") or "Not")
                y.setCreator("AngoraOS Notlar")
                y.setResolution(300)
                d.setDefaultFont(QFont("Inter", 11))
                d.print_(y)
            else:
                return "Bilinmeyen biçim."
        except OSError as e:
            return "Dosya yazılamadı: " + (e.strerror or str(e))
        return ""

    @Slot(str, str, result=str)
    def onerilenAd(self, klasor, kimlik):
        return depo.guvenli_ad((depo.meta(klasor, kimlik) or {}).get("baslik") or "Not")

    # ── Eşitleme ──────────────────────────────────────────────
    @Slot()
    def esitle(self):
        hesaplar = self._hesaplar()
        if not hesaplar or self._esitleniyor:
            return
        self._esitleniyor = True
        self.durumDegisti.emit()
        acik = self._acik
        once = (depo.meta(*acik) or {}).get("degisme") if acik[1] else None

        def is_():
            from . import pim_hesap
            hatalar = []
            for h in hesaplar:
                ad = self._hesap_adi(h)
                try:
                    sir = pim_hesap.sir(h)
                    if h["saglayici"] in ("icloud", "fastmail"):
                        from . import notlar_imap
                        self._imap_klasor_sil(h, sir)
                        notlar_imap.esitle(h, sir, ozet)
                    else:
                        from . import notlar_webdav
                        self._nc_klasor_sil(h)
                        notlar_webdav.esitle(h, sir, ozet, html_md, md_html)
                except Exception as e:     # ağ, kimlik… hesap başına düz bir cümle
                    hatalar.append({"hesap": ad, "ileti": str(e) or "Eşitlenemedi."})
            for kl, kimlik in list(self._sonra_sil):
                m = depo.meta(kl, kimlik)
                if not m or not m.get("uzak"):
                    depo.kalici_sil(kl, kimlik)
                    self._sonra_sil.discard((kl, kimlik))
            return hatalar

        def bitti(hatalar):
            self._esitleniyor = False
            self._hatalar = hatalar or []
            if not hatalar:
                self._son = time.time()
            self.durumDegisti.emit()
            self.klasorlerDegisti.emit()
            self.notlarDegisti.emit()
            if acik[1]:
                sonra = (depo.meta(*acik) or {}).get("degisme")
                if sonra != once:
                    self.notGeldi.emit(acik[0], acik[1])
        arka(is_, bitti)

    def _imap_klasor_sil(self, h, sir):
        silinecek = [(k, v) for k, v in depo.klasorler().items() if v.get("hesap") == h["kimlik"] and v.get("sil")]
        if not silinecek:
            return
        from . import notlar_imap
        b = notlar_imap.Baglanti(h["saglayici"], sir.get("kullanici") or h.get("kullanici", ""), sir.get("parola", ""))
        try:
            for k, v in silinecek:
                if v.get("uzak") and v["uzak"] != notlar_imap.KOK_KUTU:
                    b.c.delete('"' + v["uzak"] + '"')
                depo.klasor_sil_kalici(k)
        finally:
            b.kapat()

    def _nc_klasor_sil(self, h):
        for k, v in list(depo.klasorler().items()):
            if v.get("hesap") == h["kimlik"] and v.get("sil"):
                depo.klasor_sil_kalici(k)     # kategori, içindeki notlar silinince Nextcloud'da kendiliğinden kalkar

    ev = Property(str, lambda s: os.path.expanduser("~"), constant=True)

    @Slot(str)
    def panoya(self, metin):
        QGuiApplication.clipboard().setText(metin)

    @Slot(str, str)
    def acikNot(self, klasor, kimlik):
        self._acik = (klasor, kimlik)


from PySide6.QtGui import QTextFrameFormat as _QTextFrameFormat   # noqa: E402
QTextFrameFormatBorder = _QTextFrameFormat.BorderStyle
