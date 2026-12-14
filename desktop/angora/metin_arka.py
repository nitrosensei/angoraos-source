"""Metin Düzenleyici arka ucu (QML'de 'Metin').

Düzenleyici QML TextEdit'tir; dosya okuma/yazma, kodlama tanıma, renklendirme, arama, biçimlendirme, yazım denetimi,
PDF/yazdırma bu sınıfta, aynı QTextDocument üzerinde yapılır (TextEdit.textDocument buraya verilir) — böylece
geri al / yinele de her işlemde çalışır.

Dosyalar:
  ~/.local/share/angora/metin/taslaklar/<kimlik>.json   kaydedilmemiş değişiklikler (çökme/kapanma sonrası kurtarma)
  ~/.local/share/angora/metin/son.json                  son açılan dosyalar
  ~/.local/share/angora/metin/sozluk.txt                kişisel sözlük (metin_yazim.py)"""
import json
import os
import re
import shutil
import subprocess
import tempfile
import time

from PySide6.QtCore import (QObject, Signal, Slot, Property, QFileSystemWatcher, QAbstractListModel, QModelIndex, Qt,
                            QPointF, QMarginsF, QByteArray, QTimer)
from PySide6.QtGui import (QTextCursor, QTextCharFormat, QTextBlockFormat, QTextListFormat, QFont, QPdfWriter,
                           QPageSize, QPageLayout, QTextDocument, QGuiApplication)

from . import metin_vurgu as vurgu
from . import metin_rtf as rtf
from .metin_yazim import Denetci

VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "metin")
TASLAK = os.path.join(VERI, "taslaklar")
SON = os.path.join(VERI, "son.json")

BUYUK_BAYT = 6 * 1024 * 1024        # bunun üstü: salt okunur yalın görünüm (donmasın)
UZUN_SATIR = 300_000                # tek satırı bundan uzun (sıkıştırılmış JSON vb.) ve 1 MB'tan büyük dosyalar da
RENK_SINIRI = 600 * 1024            # bunun üstünde sözdizimi renklendirmesi kapalı
YAZIM_SINIRI = 400 * 1024
ARAMA_SINIRI = 20000

KODLAMALAR = [  # (python adı, görünen ad)
    ("utf-8", "UTF-8"), ("utf-8-sig", "UTF-8 (imli)"), ("utf-16", "UTF-16"),
    ("cp1254", "Türkçe (Windows-1254)"), ("iso-8859-9", "Türkçe (ISO-8859-9)"),
    ("cp1252", "Batı Avrupa (Windows-1252)"), ("iso-8859-1", "Batı Avrupa (ISO-8859-1)"),
    ("iso-8859-15", "Batı Avrupa (ISO-8859-15)"), ("cp1250", "Orta Avrupa (Windows-1250)"),
    ("cp1251", "Kiril (Windows-1251)"), ("koi8-r", "Kiril (KOI8-R)"), ("cp1253", "Yunanca (Windows-1253)"),
    ("cp1256", "Arapça (Windows-1256)"), ("cp1255", "İbranice (Windows-1255)"), ("gb18030", "Çince (GB18030)"),
    ("big5", "Çince Geleneksel (Big5)"), ("shift_jis", "Japonca (Shift-JIS)"), ("euc-kr", "Korece (EUC-KR)"),
]
KOD_ADI = dict(KODLAMALAR)
ZENGIN_UZANTI = {"rtf"}
_TR_OZEL = {0xF0, 0xD0, 0xFD, 0xDD, 0xFE, 0xDE}           # ğ Ğ ı İ ş Ş (1254 / 8859-9)
_TR_ESLER = {"i": "[iİI]", "İ": "[iİ]", "ı": "[ıI]", "I": "[Iıi]"}


def _yol(y):
    y = str(y or "")
    if y.startswith("file://"):
        from urllib.parse import unquote, urlparse
        y = unquote(urlparse(y).path)
    return y


def kod_coz(veri, kod=""):
    """bytes → (metin, kodlama). Kodlama verilmezse: İM (BOM) → UTF-8 → Türkçe (Windows-1254 / ISO-8859-9)."""
    if kod:
        if kod == "utf-8-sig" or (kod == "utf-8" and veri.startswith(b"\xef\xbb\xbf")):
            return veri.decode("utf-8-sig", "replace"), kod
        return veri.decode(kod, "replace"), kod
    if veri.startswith(b"\xef\xbb\xbf"):
        return veri[3:].decode("utf-8", "replace"), "utf-8-sig"
    if veri.startswith(b"\xff\xfe") or veri.startswith(b"\xfe\xff"):
        return veri.decode("utf-16", "replace"), "utf-16"
    try:
        return veri.decode("utf-8"), "utf-8"
    except UnicodeDecodeError:
        pass
    try:
        return veri.decode("cp1254"), "cp1254"
    except UnicodeDecodeError:
        return veri.decode("iso-8859-9", "replace"), "iso-8859-9"


def satir_sonu(veri_ya_da_metin):
    v = veri_ya_da_metin
    crlf = v.count(b"\r\n" if isinstance(v, bytes) else "\r\n")
    lf = v.count(b"\n" if isinstance(v, bytes) else "\n") - crlf
    cr = v.count(b"\r" if isinstance(v, bytes) else "\r") - crlf
    if crlf > lf and crlf >= cr:
        return "CRLF"
    if cr > lf and cr > crlf:
        return "CR"
    return "LF"


def ikili_mi(veri):
    bas = veri[:8192]
    if bas.startswith((b"\xff\xfe", b"\xfe\xff")):
        return False
    return b"\x00" in bas


def tr_desen(sorgu, bk, tam):
    """Arama deseni. Büyük/küçük harf duyarsızken Türkçe kurallı: i↔İ, ı↔I (ayrıca "i" İngilizce "I"yı da bulur)."""
    if bk:
        govde = re.escape(sorgu)
    else:
        parca = []
        for c in sorgu:
            if c in _TR_ESLER:
                parca.append(_TR_ESLER[c])
            else:
                k, b = c.lower(), c.upper()
                if len(k) == 1 and len(b) == 1 and k != b:
                    parca.append("[" + re.escape(k) + re.escape(b) + "]")
                else:
                    parca.append(re.escape(c))
        govde = "".join(parca)
    if tam:
        govde = r"(?<!\w)" + govde + r"(?!\w)"
    return re.compile(govde)


def _duz_metin(d):
    """Belgenin düz metni (bölünmez boşlukları koruyarak; satırlar \n ile)."""
    parcalar = []
    b = d.begin()
    while b.isValid():
        parcalar.append(b.text())
        b = b.next()
    return "\n".join(parcalar).replace(chr(0x2028), "\n").replace(chr(0xFFFC), "")


_SAYAC = [0]


def _kimlik(d):
    """Belgenin kalıcı kimliği: Python sarmalayıcısının id'si değişebilir, C++ nesnesine yazılan özellik değişmez."""
    k = d.property("angoraKimlik")
    if not k:
        _SAYAC[0] += 1
        k = _SAYAC[0]
        d.setProperty("angoraKimlik", k)
    return k


def _html_duz(metin):
    """Düz metni paragrafları koruyarak zengin metne (HTML) çevirir."""
    import html as h
    return "<html><body>" + "".join("<p>" + (h.escape(s).replace("\t", "&#9;") or "<br>") + "</p>"
                                    for s in metin.split("\n")) + "</body></html>"


class BuyukModel(QAbstractListModel):
    """Çok büyük dosyalar için salt okunur, satır satır görünüm (yalnız ekrandaki satırlar çözülür)."""
    METIN = Qt.ItemDataRole.UserRole + 1
    SINIR = 4000           # bir satırın gösterilen en çok karakteri

    def __init__(self, veri, kod, ust=None):
        super().__init__(ust)
        self._veri = veri
        self._kod = kod
        self._ss = "LF"
        self._bas = [0] + [m.end() for m in re.finditer(b"\n", veri)]
        if self._bas[-1] == len(veri) and len(self._bas) > 1:
            self._bas.pop()

    def rowCount(self, ust=QModelIndex()):
        return 0 if ust.isValid() else len(self._bas)

    def _satir(self, i):
        s = self._bas[i]
        e = self._bas[i + 1] if i + 1 < len(self._bas) else len(self._veri)
        parca = self._veri[s:min(e, s + self.SINIR * 4)]
        t = parca.decode(self._kod, "replace").rstrip("\r\n")
        if e - s > self.SINIR * 4 or len(t) > self.SINIR:
            t = t[:self.SINIR] + " …"
        return t

    def data(self, i, rol=Qt.ItemDataRole.DisplayRole):
        if not i.isValid() or i.row() >= len(self._bas):
            return None
        if rol in (self.METIN, Qt.ItemDataRole.DisplayRole):
            return self._satir(i.row())
        return None

    def roleNames(self):
        return {self.METIN: QByteArray(b"metin")}

    kodlama = Property(str, lambda s: s._kod, constant=True)
    satirSonuYazi = Property(str, lambda s: s._ss, constant=True)

    @Slot(result=int)
    def satirSayisi(self):
        return len(self._bas)

    @Slot(str, int, bool, bool, result=int)
    def bul(self, sorgu, satir, geri, bk):
        """Sonraki/önceki eşleşen satır (yoksa -1). Baştan/sondan sarar."""
        if not sorgu:
            return -1
        rx = tr_desen(sorgu, bk, False)
        n = len(self._bas)
        sira = list(range(satir - 1, -1, -1)) + list(range(n - 1, satir - 1, -1)) if geri \
            else list(range(satir + 1, n)) + list(range(0, satir + 1))
        bitis = time.time() + 3
        for i in sira:
            if rx.search(self._satir(i)):
                return i
            if time.time() > bitis:
                break
        return -1

    @Slot(int, result=str)
    def satir(self, i):
        return self._satir(i) if 0 <= i < len(self._bas) else ""


class MetinArka(QObject):
    dosyaDegisti = Signal(str, bool)        # yol, hâlâ var mı
    yazimHazirDegisti = Signal()
    sonDegisti = Signal()
    _yazim_hazir_ic = Signal()

    def __init__(self):
        super().__init__()
        os.makedirs(TASLAK, exist_ok=True)
        self._vurgu = {}            # id(QTextDocument) → Vurgulayici
        self._belgeler = {}         # id → QTextDocument (yaşam süresi QML'de)
        self._palet = {}
        self._arama = {}            # id → {"liste": [(s,e)], "etkin": i}
        self._modeller = []
        self._kendi = {}            # yol → (mtime, boyut): kendi kaydımızı "dışarıdan değişti" sanmayalım
        self._izci = QFileSystemWatcher(self)
        self._izci.fileChanged.connect(self._izlenen_degisti)
        self._yazim_hazir_ic.connect(self._yazim_yuklendi)
        self._denetci = Denetci(lambda: self._yazim_hazir_ic.emit())

    # ── Yardımcılar ─────────────────────────────────────────────
    @staticmethod
    def _d(belge):
        return belge.textDocument() if hasattr(belge, "textDocument") else belge

    def _vurgulayici(self, belge):
        d = self._d(belge)
        v = self._vurgu.get(_kimlik(d))
        if v is None:
            v = vurgu.Vurgulayici(d, self._denetci)
            if self._palet:
                v.palet(self._palet)
            self._vurgu[_kimlik(d)] = v
            self._belgeler[_kimlik(d)] = d
        return v

    def _yazim_yuklendi(self):
        self.yazimHazirDegisti.emit()
        for v in list(self._vurgu.values()):
            if v._yazim_acik:
                v.rehighlight()
        for v in self._vurgu.values():
            if v._yazim_acik:
                v.rehighlight()

    yazimHazir = Property(bool, lambda s: s._denetci.hazir, notify=yazimHazirDegisti)
    veriDizini = Property(str, lambda s: VERI, constant=True)

    @Slot(result="QVariantList")
    def diller(self):
        return [{"kimlik": k, "ad": a} for k, a in vurgu.DILLER]

    @Slot(result="QVariantList")
    def kodlamalar(self):
        return [{"kimlik": k, "ad": a} for k, a in KODLAMALAR]

    @Slot(str, result=str)
    def kodAdi(self, k):
        return KOD_ADI.get(k, k.upper())

    @Slot(str, result=str)
    def dilAdi(self, k):
        return vurgu.DIL_ADLARI.get(k, "Düz Metin")

    @Slot(str, result="QVariantList")
    def yorumIsareti(self, dil):
        return list(vurgu.YORUM.get(dil, ("", "")))

    @Slot(str, str, result=str)
    def dilBul(self, yol, ilk):
        return vurgu.dil_bul(_yol(yol), ilk)

    @Slot(str, result=str)
    def yerelYol(self, y):
        return _yol(y)

    @Slot(str, result=str)
    def dosyaAdi(self, y):
        return os.path.basename(_yol(y))

    @Slot(str, result=str)
    def klasorAdi(self, y):
        d = os.path.dirname(_yol(y))
        ev = os.path.expanduser("~")
        return "~" + d[len(ev):] if d.startswith(ev) else d

    @Slot(str, result=str)
    def klasor(self, y):
        return os.path.dirname(_yol(y))

    @Slot(str, result=bool)
    def varMi(self, y):
        return os.path.exists(_yol(y))

    @Slot(str, result=bool)
    def klasorMu(self, y):
        return os.path.isdir(_yol(y))

    @Slot(str, str, result=str)
    def birlestir(self, dizin, ad):
        return os.path.join(_yol(dizin), ad)

    @Slot(result="QVariantList")
    def yerler(self):
        """Dosya seçici kenar çubuğu: kullanıcı klasörleri (xdg-user-dirs) ve takılı diskler."""
        ev = os.path.expanduser("~")
        xdg = {}
        try:
            with open(os.path.join(ev, ".config", "user-dirs.dirs"), encoding="utf-8") as f:
                for s in f:
                    m = re.match(r'XDG_(\w+)_DIR="(.*)"', s.strip())
                    if m:
                        xdg[m.group(1)] = m.group(2).replace("$HOME", ev)
        except OSError:
            pass
        sonuc = [{"ad": "Ev", "yol": ev, "simge": 0xF02DC}]
        for anahtar, yedek, simge in (("DESKTOP", "Masaüstü", 0xF0379), ("DOCUMENTS", "Belgeler", 0xF0219),
                                      ("DOWNLOAD", "İndirilenler", 0xF01DA)):
            y = xdg.get(anahtar) or os.path.join(ev, yedek)
            if os.path.isdir(y) and y != ev:
                sonuc.append({"ad": os.path.basename(y), "yol": y, "simge": simge})
        kul = os.environ.get("USER") or os.path.basename(ev)
        for kok in (f"/media/{kul}", f"/run/media/{kul}"):
            try:
                for g in sorted(os.scandir(kok), key=lambda x: x.name.lower()):
                    if g.is_dir():
                        sonuc.append({"ad": g.name, "yol": g.path, "simge": 0xF02CA, "disk": True})
            except OSError:
                pass
        return sonuc

    @Slot(str, bool, str, result="QVariantList")
    def liste(self, dizin, gizli, uzantilar):
        """Dosya seçici: klasörler önce, Türkçe sıralı. uzantilar: "txt,md" (boşsa hepsi)."""
        dizin = _yol(dizin)
        uz = {u.strip().lower() for u in uzantilar.split(",") if u.strip()}
        sonuc = []
        try:
            it = list(os.scandir(dizin))
        except OSError:
            return []
        tablo = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")
        for g in it:
            if not gizli and g.name.startswith("."):
                continue
            try:
                klasor = g.is_dir()
                st = g.stat()
            except OSError:
                continue
            if not klasor and uz and g.name.rsplit(".", 1)[-1].lower() not in uz:
                continue
            sonuc.append({"ad": g.name, "yol": g.path, "klasor": klasor, "boyut": 0 if klasor else st.st_size,
                          "tarih": time.strftime("%d.%m.%Y %H:%M", time.localtime(st.st_mtime)),
                          "anahtar": g.name.translate(tablo).lower()})
        sonuc.sort(key=lambda o: (not o["klasor"], o["anahtar"]))
        return sonuc

    @Slot(str, result=str)
    def yeniKlasor(self, dizin):
        dizin = _yol(dizin)
        ad, i = "Yeni Klasör", 2
        while os.path.exists(os.path.join(dizin, ad)):
            ad, i = f"Yeni Klasör {i}", i + 1
        try:
            os.makedirs(os.path.join(dizin, ad))
            return os.path.join(dizin, ad)
        except OSError:
            return ""

    # ── Açma ────────────────────────────────────────────────────
    @Slot(str, result="QVariantMap")
    def bilgi(self, yol):
        """Açmadan önce: var mı, ne kadar büyük, zengin mi, ikili mi, yazılabilir mi."""
        yol = _yol(yol)
        if not os.path.isfile(yol):
            return {"var": os.path.exists(yol), "klasor": os.path.isdir(yol), "yol": yol}
        boyut = os.path.getsize(yol)
        try:
            with open(yol, "rb") as f:
                bas = f.read(65536)
        except OSError as e:
            return {"var": True, "yol": yol, "hata": self._hata(e)}
        uz = yol.rsplit(".", 1)[-1].lower() if "." in os.path.basename(yol) else ""
        zengin = uz in ZENGIN_UZANTI or bas.lstrip().startswith(b"{\\rtf")
        buyuk = boyut > BUYUK_BAYT
        if not buyuk and boyut > 1024 * 1024:
            with open(yol, "rb") as f:
                buyuk = max((len(s) for s in f), default=0) > UZUN_SATIR
        ilk = bas.split(b"\n", 1)[0][:200].decode("utf-8", "replace")
        return {"var": True, "yol": yol, "ad": os.path.basename(yol), "boyut": boyut, "zengin": zengin,
                "buyuk": buyuk, "ikili": not zengin and ikili_mi(bas), "dil": "duz" if zengin else vurgu.dil_bul(yol, ilk),
                "yazilabilir": os.access(yol, os.W_OK) or (not os.path.exists(yol) and os.access(os.path.dirname(yol), os.W_OK)),
                "mtime": os.path.getmtime(yol)}

    @staticmethod
    def _hata(e):
        if isinstance(e, PermissionError):
            return "Bu dosyayı açma ya da değiştirme izniniz yok."
        if isinstance(e, FileNotFoundError):
            return "Dosya bulunamadı; taşınmış ya da silinmiş olabilir."
        if isinstance(e, IsADirectoryError):
            return "Bu bir klasör."
        if getattr(e, "errno", 0) == 28:
            return "Diskte yer kalmadı."
        if getattr(e, "errno", 0) == 30:
            return "Bu disk yalnız okunabilir."
        return "Dosyaya erişilemedi."

    @Slot(QObject, str, str, bool, result="QVariantMap")
    def yukle(self, belge, yol, kod, zengin):
        """Dosyayı belgeye yükler. zengin: RTF/HTML biçimli açılır (TextEdit önce RichText'e alınmış olmalı)."""
        yol = _yol(yol)
        try:
            with open(yol, "rb") as f:
                veri = f.read()
        except OSError as e:
            return {"tamam": False, "hata": self._hata(e)}
        d = self._d(belge)
        metin, kod = kod_coz(veri, kod)
        ss = satir_sonu(veri)
        metin = metin.replace("\r\n", "\n").replace("\r", "\n")
        if zengin:
            if metin.lstrip().startswith("{\\rtf"):
                d.setHtml(rtf.rtf_html(metin))
            elif re.search(r"<(html|body|p|div|br|h[1-6])\b", metin[:5000], re.I):
                d.setHtml(metin)
            else:
                d.setHtml(_html_duz(metin))
            rtf.notr_renkleri_temizle(d)
        else:
            d.setPlainText(metin)
        d.clearUndoRedoStacks()
        d.setModified(False)
        self._son_ekle(yol)
        self._izle(yol)
        return {"tamam": True, "kodlama": kod, "satirSonu": ss, "mtime": os.path.getmtime(yol),
                "boyut": len(veri)}

    @Slot(str, str, result=QObject)
    def buyukModel(self, yol, kod):
        yol = _yol(yol)
        try:
            with open(yol, "rb") as f:
                veri = f.read()
        except OSError:
            return None
        if not kod:
            try:
                veri[:1_000_000].decode("utf-8")
                kod = "utf-8"
            except UnicodeDecodeError as e:
                kod = "utf-8" if e.start > 999_990 else "cp1254"
        m = BuyukModel(veri, kod, self)
        m._ss = satir_sonu(veri[:1_000_000])
        self._modeller.append(m)
        self._son_ekle(yol)
        return m

    @Slot(QObject)
    def modelBirak(self, m):
        if m in self._modeller:
            self._modeller.remove(m)
            m.deleteLater()

    # ── Kaydetme ────────────────────────────────────────────────
    @Slot(QObject, str, str, str, bool, result=str)
    def kaydet(self, belge, yol, kod, ss, zengin):
        """Belgeyi yazar; "" başarı, değilse kullanıcıya gösterilecek açıklama."""
        yol = _yol(yol)
        d = self._d(belge)
        uz = yol.rsplit(".", 1)[-1].lower() if "." in os.path.basename(yol) else ""
        if zengin and uz == "rtf":
            veri = rtf.belge_rtf(d).encode("ascii", "replace")
        elif zengin and uz in ("html", "htm", "xhtml"):
            veri = d.toHtml().encode("utf-8")
        else:
            metin = _duz_metin(d)
            if ss == "CRLF":
                metin = metin.replace("\n", "\r\n")
            elif ss == "CR":
                metin = metin.replace("\n", "\r")
            try:
                veri = metin.encode(kod or "utf-8")
            except UnicodeEncodeError:
                return "Belgedeki bazı karakterler “%s” kodlamasıyla kaydedilemiyor. Alt çubuktan UTF-8'i seçip yeniden deneyin." % KOD_ADI.get(kod, kod)
            except LookupError:
                veri = metin.encode("utf-8")
        hata = self._yaz(yol, veri)
        if hata:
            return hata
        d.setModified(False)
        self._son_ekle(yol)
        self._izle(yol)
        return ""

    def _yaz(self, yol, veri):
        dizin = os.path.dirname(yol) or "."
        try:
            kip = os.stat(yol).st_mode & 0o7777 if os.path.exists(yol) else None
            if os.path.islink(yol) or not os.access(dizin, os.W_OK):
                with open(yol, "wb") as f:         # bağlantı / yazılamayan klasör: yerinde yaz
                    f.write(veri)
            else:
                fd, gecici = tempfile.mkstemp(prefix=".~" + os.path.basename(yol)[:40], dir=dizin)
                try:
                    with os.fdopen(fd, "wb") as f:
                        f.write(veri)
                        f.flush()
                        os.fsync(f.fileno())
                    if kip is not None:
                        os.chmod(gecici, kip)
                    os.replace(gecici, yol)
                except BaseException:
                    try:
                        os.unlink(gecici)
                    except OSError:
                        pass
                    raise
            st = os.stat(yol)
            self._kendi[yol] = (st.st_mtime, st.st_size)
        except OSError as e:
            return self._hata(e)
        return ""

    @Slot(str, result=float)
    def mtime(self, yol):
        try:
            return os.path.getmtime(_yol(yol))
        except OSError:
            return 0.0

    # ── Dış değişiklik izleme ───────────────────────────────────
    def _izle(self, yol):
        if yol and os.path.exists(yol) and yol not in self._izci.files():
            self._izci.addPath(yol)

    @Slot(str)
    def izle(self, yol):
        self._izle(_yol(yol))

    @Slot(str)
    def birak(self, yol):
        yol = _yol(yol)
        if yol in self._izci.files():
            self._izci.removePath(yol)

    def _izlenen_degisti(self, yol):
        def denetle():
            var = os.path.exists(yol)
            if var:
                if yol not in self._izci.files():
                    self._izci.addPath(yol)       # atomik değiştirmede (yeni inode) izleme düşer
                st = os.stat(yol)
                if self._kendi.get(yol) == (st.st_mtime, st.st_size):
                    return
            self.dosyaDegisti.emit(yol, var)
        QTimer.singleShot(250, denetle)           # yazma sürerken iki kez haber gelmesin

    # ── Taslaklar (kurtarma) ────────────────────────────────────
    @Slot(str, "QVariantMap", QObject, bool)
    def taslakKaydet(self, kimlik, bilgi, belge, zengin):
        d = self._d(belge)
        veri = dict(bilgi)
        veri["zengin"] = zengin
        veri["metin"] = d.toHtml() if zengin else _duz_metin(d)
        veri["zaman"] = time.time()
        yol = os.path.join(TASLAK, kimlik + ".json")
        try:
            with open(yol + ".yeni", "w", encoding="utf-8") as f:
                json.dump(veri, f, ensure_ascii=False)
            os.replace(yol + ".yeni", yol)
        except OSError:
            pass

    @Slot(str)
    def taslakSil(self, kimlik):
        try:
            os.unlink(os.path.join(TASLAK, kimlik + ".json"))
        except OSError:
            pass

    @Slot(result="QVariantList")
    def taslaklar(self):
        sonuc = []
        try:
            adlar = sorted(os.listdir(TASLAK))
        except OSError:
            return []
        for ad in adlar:
            if not ad.endswith(".json"):
                continue
            try:
                with open(os.path.join(TASLAK, ad), encoding="utf-8") as f:
                    v = json.load(f)
            except (OSError, ValueError):
                continue
            v.pop("metin", None)
            v["kimlik"] = ad[:-5]
            sonuc.append(v)
        sonuc.sort(key=lambda v: v.get("sira", 0))
        return sonuc

    @Slot(QObject, str, result=bool)
    def taslakYukle(self, belge, kimlik):
        try:
            with open(os.path.join(TASLAK, kimlik + ".json"), encoding="utf-8") as f:
                v = json.load(f)
        except (OSError, ValueError):
            return False
        d = self._d(belge)
        if v.get("zengin"):
            d.setHtml(v.get("metin", ""))
        else:
            d.setPlainText(v.get("metin", ""))
        d.clearUndoRedoStacks()
        d.setModified(True)
        return True

    # ── Son açılanlar ───────────────────────────────────────────
    def _son_oku(self):
        try:
            with open(SON, encoding="utf-8") as f:
                return [y for y in json.load(f) if isinstance(y, str)]
        except (OSError, ValueError):
            return []

    def _son_ekle(self, yol):
        liste = [y for y in self._son_oku() if y != yol]
        liste.insert(0, yol)
        try:
            os.makedirs(VERI, exist_ok=True)
            with open(SON, "w", encoding="utf-8") as f:
                json.dump(liste[:15], f, ensure_ascii=False)
        except OSError:
            return
        self.sonDegisti.emit()

    @Slot(result="QVariantList")
    def sonAcilanlar(self):
        return [{"yol": y, "ad": os.path.basename(y), "klasor": self.klasorAdi(y)} for y in self._son_oku() if os.path.isfile(y)][:10]

    @Slot()
    def sonTemizle(self):
        try:
            os.unlink(SON)
        except OSError:
            pass
        self.sonDegisti.emit()

    # ── Renklendirme ve yazım ───────────────────────────────────
    @Slot("QVariantMap")
    def paletAyarla(self, p):
        """Koyu/açık tema ya da yüksek karşıtlık değişti: bütün açık belgeler yeni paletle aynı anda boyanır."""
        self._palet = dict(p)
        for v in list(self._vurgu.values()):
            v.palet(self._palet)
            v.rehighlight()

    @Slot(QObject, str, bool, bool)
    def vurgula(self, belge, dil, yazim, zengin):
        d = self._d(belge)
        boyut = d.characterCount()
        v = self._vurgulayici(belge)
        if v.ayarla(dil=dil, yazim=yazim and boyut < YAZIM_SINIRI, zengin=zengin, etkin=boyut < RENK_SINIRI):
            v.rehighlight()

    @Slot(QObject, result=bool)
    def renkAcik(self, belge):
        return self._d(belge).characterCount() < RENK_SINIRI

    @Slot(QObject)
    def belgeBirak(self, belge):
        d = self._d(belge)
        v = self._vurgu.pop(_kimlik(d), None)
        if v is not None:
            v.setDocument(None)
            v.deleteLater()
        self._belgeler.pop(_kimlik(d), None)
        self._arama.pop(_kimlik(d), None)

    @Slot(QObject, int, result="QVariantMap")
    def sozcukAt(self, belge, konum):
        """Sağ tık: imleçteki sözcük ve yazım durumu."""
        d = self._d(belge)
        b = d.findBlock(konum)
        if not b.isValid():
            return {}
        t, k = b.text(), konum - b.position()
        for m in vurgu._SOZCUK.finditer(t):
            if m.start() <= k <= m.end():
                kel = m.group()
                yanlis = self._denetci.hazir and len(kel) > 1 and not self._denetci.dogru(kel)
                return {"s": b.position() + m.start(), "e": b.position() + m.end(), "kelime": kel, "yanlis": yanlis}
        return {}

    @Slot(str, result="QStringList")
    def oneriler(self, kelime):
        return self._denetci.oneriler(kelime)

    @Slot(str)
    def sozlugeEkle(self, kelime):
        self._denetci.ekle(kelime)
        self._yeniden_yazim()

    @Slot(str)
    def yoksay(self, kelime):
        self._denetci.yoksay(kelime)
        self._yeniden_yazim()

    def _yeniden_yazim(self):
        for v in self._vurgu.values():
            if v._yazim_acik:
                v.rehighlight()

    # ── Arama ───────────────────────────────────────────────────
    def _eslesmeler(self, d, sorgu, bk, tam):
        if not sorgu:
            return []
        rx = tr_desen(sorgu, bk, tam)
        metin = d.toPlainText()
        sonuc = []
        for m in rx.finditer(metin):
            if m.end() > m.start():
                sonuc.append((m.start(), m.end()))
                if len(sonuc) >= ARAMA_SINIRI:
                    break
        return sonuc

    @Slot(QObject, str, bool, bool, int, result="QVariantMap")
    def ara(self, belge, sorgu, bk, tam, konum):
        """Bütün eşleşmeleri bulur, vurgular; imleçten sonraki ilkini etkin yapar."""
        d = self._d(belge)
        liste = self._eslesmeler(d, sorgu, bk, tam)
        etkin = -1
        if liste:
            etkin = 0
            for i, (s, e) in enumerate(liste):
                if s >= konum:
                    etkin = i
                    break
        self._arama[_kimlik(d)] = {"liste": liste, "etkin": etkin}
        self._vurgulayici(belge).eslesmeler(liste, etkin)
        return self._arama_durum(d)

    def _arama_durum(self, d):
        a = self._arama.get(_kimlik(d)) or {"liste": [], "etkin": -1}
        i = a["etkin"]
        s, e = a["liste"][i] if 0 <= i < len(a["liste"]) else (-1, -1)
        return {"sayi": len(a["liste"]), "etkin": i, "s": s, "e": e, "tasti": len(a["liste"]) >= ARAMA_SINIRI}

    @Slot(QObject, int, result="QVariantMap")
    def aramaAdim(self, belge, yon):
        d = self._d(belge)
        a = self._arama.get(_kimlik(d))
        if not a or not a["liste"]:
            return self._arama_durum(d)
        a["etkin"] = (a["etkin"] + yon) % len(a["liste"])
        self._vurgulayici(belge).etkinDegistir(a["etkin"])
        return self._arama_durum(d)

    @Slot(QObject)
    def aramaTemizle(self, belge):
        d = self._d(belge)
        if _kimlik(d) in self._arama:
            self._arama.pop(_kimlik(d), None)
            v = self._vurgu.get(_kimlik(d))
            if v is not None:
                v.eslesmeler([], -1)

    @Slot(QObject, str, str, bool, bool, result=int)
    def tumunuDegistir(self, belge, sorgu, yeni, bk, tam):
        d = self._d(belge)
        liste = self._eslesmeler(d, sorgu, bk, tam)
        if not liste:
            return 0
        c = QTextCursor(d)
        c.beginEditBlock()                    # tek "geri al" adımı
        for s, e in reversed(liste):
            c.setPosition(s)
            c.setPosition(e, QTextCursor.MoveMode.KeepAnchor)
            c.insertText(yeni)
        c.endEditBlock()
        return len(liste)

    @Slot(QObject, int, int, str)
    def degistir(self, belge, s, e, yeni):
        c = QTextCursor(self._d(belge))
        c.setPosition(s)
        c.setPosition(e, QTextCursor.MoveMode.KeepAnchor)
        c.insertText(yeni)

    # ── Satırlar, sayılar ───────────────────────────────────────
    @Slot(QObject, float, float, result="QVariantList")
    def gorunurSatirlar(self, belge, ust, alt):
        """Ekranda görünen satırlar: [[satır no, y, yükseklik], …] (belge koordinatında)."""
        d = self._d(belge)
        lay = d.documentLayout()
        if lay is None:
            return []
        konum = lay.hitTest(QPointF(2, max(0.0, ust)), Qt.HitTestAccuracy.FuzzyHit)
        b = d.findBlock(max(0, konum))
        if not b.isValid():
            b = d.begin()
        while b.isValid() and b.previous().isValid() and lay.blockBoundingRect(b).top() > ust:
            b = b.previous()
        sonuc = []
        while b.isValid() and len(sonuc) < 600:
            r = lay.blockBoundingRect(b)
            if r.top() > alt:
                break
            if b.isVisible():
                ilk = b.layout().lineAt(0) if b.layout() and b.layout().lineCount() else None
                h = ilk.height() if ilk is not None else r.height()
                sonuc.append([b.blockNumber() + 1, r.top() + (ilk.y() if ilk is not None else 0), h])
            b = b.next()
        return sonuc

    @Slot(QObject, result=int)
    def satirSayisi(self, belge):
        return self._d(belge).blockCount()

    @Slot(QObject, int, result="QVariantList")
    def satirSutun(self, belge, konum):
        b = self._d(belge).findBlock(konum)
        return [b.blockNumber() + 1, konum - b.position() + 1] if b.isValid() else [1, 1]

    @Slot(QObject, int, result=int)
    def satirBasi(self, belge, n):
        d = self._d(belge)
        b = d.findBlockByNumber(max(0, min(n - 1, d.blockCount() - 1)))
        return b.position()

    @Slot(QObject, result="QVariantMap")
    def istatistik(self, belge):
        t = self._d(belge).toPlainText()
        return {"sozcuk": len(re.findall(r"[^\W_]+(?:['’.-][^\W_]+)*", t)), "karakter": len(t)}

    # ── Düzenleme yardımcıları ──────────────────────────────────
    @Slot(QObject, int, str, int, result=str)
    def yeniSatir(self, belge, konum, dil, sekme):
        """Enter: önceki satırın girintisini sürdürür; kod satırı ":" "{" "(" "[" ile bitiyorsa bir düzey artırır.
        sekme > 0: boşluklu girinti genişliği, 0: sekme karakteri."""
        b = self._d(belge).findBlock(konum)
        t = b.text()[:konum - b.position()]
        girinti = re.match(r"[ \t]*", t).group()
        sag = t.rstrip()
        if dil not in ("duz", "markdown") and sag and (sag[-1] in "{[(" or (dil == "python" and sag.endswith(":"))):
            girinti += " " * sekme if sekme > 0 else "\t"
        if dil == "markdown":
            m = re.match(r"(\s*)([-*+]|\d+[.)])(\s+)(.*)", t)
            if m:
                if not m.group(4).strip():
                    return "\x00"            # boş madde: madde işaretini kaldır (QML yapar)
                isaret = m.group(2)
                if isaret[0].isdigit():
                    isaret = str(int(isaret[:-1]) + 1) + isaret[-1]
                return "\n" + m.group(1) + isaret + m.group(3)
        return "\n" + girinti

    @Slot(QObject, int, int, int, int, result="QVariantList")
    def girintiKaydir(self, belge, s, e, yon, sekme):
        """Seçili satırları bir düzey içeri (yon=1) ya da dışarı (yon=-1) alır; yeni seçimi döndürür."""
        d = self._d(belge)
        birim = " " * sekme if sekme > 0 else "\t"
        b1, b2 = d.findBlock(s), d.findBlock(max(s, e - 1) if e > s else e)
        c = QTextCursor(d)
        c.beginEditBlock()
        b = b1
        while b.isValid():
            c.setPosition(b.position())
            if yon > 0:
                if b.length() > 1 or b1 == b2:
                    c.insertText(birim)
            else:
                m = re.match(r"\t| {1,%d}" % max(1, sekme or 4), b.text())
                if m:
                    c.setPosition(b.position() + m.end(), QTextCursor.MoveMode.KeepAnchor)
                    c.removeSelectedText()
            if b == b2:
                break
            b = b.next()
        c.endEditBlock()
        b1, b2 = d.findBlockByNumber(b1.blockNumber()), d.findBlockByNumber(b2.blockNumber())
        return [b1.position(), b2.position() + b2.length() - 1]

    @Slot(QObject, int, int, str, result="QVariantList")
    def yorumDegistir(self, belge, s, e, dil):
        """Ctrl+/: seçili satırları yorum yapar ya da yorumdan çıkarır."""
        on, son = vurgu.YORUM.get(dil, ("", ""))
        if not on:
            return [s, e]
        d = self._d(belge)
        b1, b2 = d.findBlock(s), d.findBlock(max(s, e - 1) if e > s else e)
        bloklar, b = [], b1
        while b.isValid():
            bloklar.append(b)
            if b == b2:
                break
            b = b.next()
        dolu = [x for x in bloklar if x.text().strip()]
        kaldir = bool(dolu) and all(x.text().lstrip().startswith(on.strip()) for x in dolu)
        en_az = min((len(x.text()) - len(x.text().lstrip()) for x in dolu), default=0)
        c = QTextCursor(d)
        c.beginEditBlock()
        for x in bloklar:
            t = x.text()
            if not t.strip():
                continue
            if kaldir:
                i = len(t) - len(t.lstrip())
                o = on if t[i:].startswith(on) else on.strip()
                c.setPosition(x.position() + i)
                c.setPosition(x.position() + i + len(o), QTextCursor.MoveMode.KeepAnchor)
                c.removeSelectedText()
                if son:
                    t2 = d.findBlockByNumber(x.blockNumber()).text()
                    so = son if t2.rstrip().endswith(son) else son.strip()
                    if t2.rstrip().endswith(so):
                        bb = d.findBlockByNumber(x.blockNumber())
                        j = len(t2.rstrip())
                        c.setPosition(bb.position() + j - len(so))
                        c.setPosition(bb.position() + j, QTextCursor.MoveMode.KeepAnchor)
                        c.removeSelectedText()
            else:
                c.setPosition(x.position() + en_az)
                c.insertText(on)
                if son:
                    bb = d.findBlockByNumber(x.blockNumber())
                    c.setPosition(bb.position() + bb.length() - 1)
                    c.insertText(son)
        c.endEditBlock()
        b1, b2 = d.findBlockByNumber(b1.blockNumber()), d.findBlockByNumber(b2.blockNumber())
        return [b1.position(), b2.position() + b2.length() - 1]

    @Slot(QObject, int, int, result=str)
    def metinAl(self, belge, s, e):
        c = QTextCursor(self._d(belge))
        c.setPosition(s)
        c.setPosition(e, QTextCursor.MoveMode.KeepAnchor)
        return c.selectedText().replace(chr(0x2029), "\n").replace(chr(0x2028), "\n")

    @Slot(QObject, result=str)
    def duzMetin(self, belge):
        return _duz_metin(self._d(belge))

    @Slot(QObject, bool)
    def degistiIsaretle(self, belge, deger):
        self._d(belge).setModified(deger)

    @Slot(QObject, str)
    def duzYukle(self, belge, metin):
        d = self._d(belge)
        d.setPlainText(metin)
        d.setModified(True)

    @Slot(QObject, str, bool)
    def zenginYukle(self, belge, metin, html):
        """Düz metinden zengin metne: HTML kaynağıysa biçimiyle, değilse paragraflar korunarak."""
        d = self._d(belge)
        d.setHtml(metin if html else _html_duz(metin))
        if html:
            rtf.notr_renkleri_temizle(d)
            d.clearUndoRedoStacks()
        d.setModified(True)

    # ── Zengin metin biçimi ─────────────────────────────────────
    @Slot(QObject, int, int, result="QVariantMap")
    def durum(self, belge, s, e):
        d = self._d(belge)
        c = QTextCursor(d)
        if s == e:
            c.setPosition(s)
        else:
            c.setPosition(s)
            c.setPosition(e, QTextCursor.MoveMode.KeepAnchor)
        cf = c.charFormat()
        bf = c.blockFormat()
        h = bf.alignment()
        hiza = "orta" if h & Qt.AlignmentFlag.AlignHCenter else "sag" if h & Qt.AlignmentFlag.AlignRight \
            else "yasla" if h & Qt.AlignmentFlag.AlignJustify else "sol"
        liste = ""
        if c.currentList() is not None:
            liste = "numara" if c.currentList().format().style().value <= -4 else "madde"
        pt = cf.fontPointSize()
        return {"kalin": cf.fontWeight() >= QFont.Weight.DemiBold.value, "italik": cf.fontItalic(),
                "alti": cf.fontUnderline(), "ustu": cf.fontStrikeOut(), "hiza": hiza, "liste": liste,
                "boyut": round(pt) if pt > 0 else 0}

    @Slot(QObject, int, int, str)
    def bicim(self, belge, s, e, islem):
        """Seçime biçim: kalin italik alti ustu | sol orta sag yasla | madde numara | buyut kucult."""
        d = self._d(belge)
        c = QTextCursor(d)
        c.setPosition(s)
        c.setPosition(e, QTextCursor.MoveMode.KeepAnchor)
        dur = self.durum(belge, s, e)
        c.beginEditBlock()
        if islem.startswith("aile:"):
            f = QTextCharFormat()
            f.setFontFamilies([islem[5:]])
            c.mergeCharFormat(f)
        elif islem in ("kalin", "italik", "alti", "ustu", "buyut", "kucult"):
            f = QTextCharFormat()
            if islem == "kalin":
                f.setFontWeight(QFont.Weight.Normal if dur["kalin"] else QFont.Weight.Bold)
            elif islem == "italik":
                f.setFontItalic(not dur["italik"])
            elif islem == "alti":
                f.setFontUnderline(not dur["alti"])
            elif islem == "ustu":
                f.setFontStrikeOut(not dur["ustu"])
            else:
                simdiki = dur["boyut"] or 12
                f.setFontPointSize(max(6, min(96, simdiki + (2 if islem == "buyut" else -2))))
            c.mergeCharFormat(f)
        elif islem in ("sol", "orta", "sag", "yasla"):
            bf = QTextBlockFormat()
            bf.setAlignment({"sol": Qt.AlignmentFlag.AlignLeft, "orta": Qt.AlignmentFlag.AlignHCenter,
                             "sag": Qt.AlignmentFlag.AlignRight, "yasla": Qt.AlignmentFlag.AlignJustify}[islem])
            c.mergeBlockFormat(bf)
        elif islem in ("madde", "numara"):
            stil = QTextListFormat.Style.ListDisc if islem == "madde" else QTextListFormat.Style.ListDecimal
            liste = c.currentList()
            if liste is not None and dur["liste"] == islem:
                b1, b2 = d.findBlock(s), d.findBlock(e)
                b = b1
                while b.isValid():
                    if b.textList() is not None:
                        b.textList().remove(b)
                        bf = b.blockFormat()
                        bf.setIndent(0)
                        cc = QTextCursor(b)
                        cc.setBlockFormat(bf)
                    if b == b2:
                        break
                    b = b.next()
            elif liste is not None:
                lf = liste.format()
                lf.setStyle(stil)
                liste.setFormat(lf)
            else:
                lf = QTextListFormat()
                lf.setStyle(stil)
                lf.setIndent(1)
                c.createList(lf)
        c.endEditBlock()

    # ── Dışa aktarma ve yazdırma ────────────────────────────────
    def _baski_belgesi(self, belge, zengin, aile, punto):
        d = self._d(belge).clone()
        if not zengin:
            f = QFont(aile or "JetBrains Mono")
            f.setPointSizeF(max(7.0, min(14.0, punto * 0.75 if punto else 10.0)))
            d.setDefaultFont(f)
        else:
            f = QFont("Inter")
            f.setPointSizeF(11)
            d.setDefaultFont(f)
        return d

    def _pdf(self, belge, yol, zengin, aile, punto, baslik):
        d = self._baski_belgesi(belge, zengin, aile, punto)
        w = QPdfWriter(yol)
        w.setPageSize(QPageSize(QPageSize.PageSizeId.A4))
        w.setPageMargins(QMarginsF(18, 18, 18, 18), QPageLayout.Unit.Millimeter)
        w.setTitle(baslik)
        w.setCreator("AngoraOS Metin Düzenleyici")
        w.setResolution(300)
        d.print_(w)
        del w

    @Slot(QObject, str, bool, str, int, str, result=str)
    def pdfAktar(self, belge, yol, zengin, aile, punto, baslik):
        yol = _yol(yol)
        if not yol.lower().endswith(".pdf"):
            yol += ".pdf"
        try:
            self._pdf(belge, yol, zengin, aile, punto, baslik)
        except Exception:  # noqa: BLE001
            return "PDF oluşturulamadı."
        return "" if os.path.isfile(yol) and os.path.getsize(yol) > 0 else "PDF oluşturulamadı; klasöre yazma izniniz olmayabilir."

    @Slot(result="QVariantList")
    def yazicilar(self):
        if not shutil.which("lpstat"):
            return []
        try:
            adlar = subprocess.run(["lpstat", "-e"], capture_output=True, text=True, timeout=5).stdout.split()
            v = subprocess.run(["lpstat", "-d"], capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.SubprocessError):
            return []
        varsayilan = v.split(":", 1)[1].strip() if ":" in v else ""
        return [{"ad": a, "gorunen": a.replace("_", " "), "varsayilan": a == varsayilan} for a in adlar]

    @Slot(QObject, str, int, bool, str, int, str, result=str)
    def yazdir(self, belge, yazici, kopya, zengin, aile, punto, baslik):
        if not shutil.which("lp"):
            return "Yazdırma hizmeti kurulu değil."
        fd, yol = tempfile.mkstemp(prefix="angora-metin-", suffix=".pdf")
        os.close(fd)
        try:
            self._pdf(belge, yol, zengin, aile, punto, baslik)
            r = subprocess.run(["lp", "-d", yazici, "-n", str(max(1, kopya)), "-t", baslik or "Belge", yol],
                               capture_output=True, text=True, timeout=30)
            if r.returncode != 0:
                return "Yazıcıya gönderilemedi. Yazıcının açık ve bağlı olduğundan emin olun."
        except (OSError, subprocess.SubprocessError):
            return "Yazıcıya gönderilemedi."
        finally:
            QTimer.singleShot(60000, lambda: os.path.exists(yol) and os.unlink(yol))
        return ""

    @Slot(str, "QVariantMap", result=str)
    def markdownHtml(self, md, renk):
        """Markdown ön izlemesi: Qt'nin Markdown okuyucusu bağlantıyı sabit maviye, tabloyu siyah çizgiye boyar;
        burada bağlantı, kod bloğu zemini, alıntı ve tablo çizgisi temanın renklerine çevrilir (koyu/açık)."""
        from PySide6.QtGui import QTextFormat, QColor, QBrush
        d = QTextDocument()
        d.setMarkdown(md)
        baglanti, kod, cizgi, soluk = (QColor(renk.get(k, "#888888")) for k in ("baglanti", "kodZemin", "cizgi", "soluk"))
        c = QTextCursor(d)
        b = d.begin()
        while b.isValid():
            bf = b.blockFormat()
            if bf.hasProperty(QTextFormat.Property.BlockCodeFence.value) or bf.nonBreakableLines():
                bf.setBackground(kod)
                c.setPosition(b.position())
                c.setBlockFormat(bf)
            elif bf.hasProperty(QTextFormat.Property.BlockQuoteLevel.value) and bf.intProperty(QTextFormat.Property.BlockQuoteLevel.value) > 0:
                cf = QTextCharFormat()
                cf.setForeground(soluk)
                cf.setFontItalic(True)
                c.setPosition(b.position())
                c.setPosition(b.position() + b.length() - 1, QTextCursor.MoveMode.KeepAnchor)
                c.mergeCharFormat(cf)
            it = b.begin()
            while not it.atEnd():
                f = it.fragment()
                if f.isValid():
                    cf = f.charFormat()
                    if cf.isAnchor() and cf.anchorHref():
                        y = QTextCharFormat()
                        y.setForeground(baglanti)
                        y.setUnderlineColor(baglanti)
                        c.setPosition(f.position())
                        c.setPosition(f.position() + f.length(), QTextCursor.MoveMode.KeepAnchor)
                        c.mergeCharFormat(y)
                    elif cf.fontFixedPitch() and not bf.hasProperty(QTextFormat.Property.BlockCodeFence.value):
                        y = QTextCharFormat()
                        y.setBackground(kod)
                        c.setPosition(f.position())
                        c.setPosition(f.position() + f.length(), QTextCursor.MoveMode.KeepAnchor)
                        c.mergeCharFormat(y)
                it += 1
            b = b.next()
        # Tablolar: ince tema çizgisi, iç boşluk
        for cerceve in d.rootFrame().childFrames():
            tf = cerceve.frameFormat()
            if tf.isTableFormat():
                t = tf.toTableFormat()
                t.setBorderBrush(QBrush(cizgi))
                t.setBorder(1)
                t.setCellPadding(6)
                t.setCellSpacing(0)
                t.setBorderCollapse(True)
                cerceve.setFrameFormat(t)
        return d.toHtml()

    @Slot(result="QVariantList")
    def yaziTipleri(self):
        """[{ad, es}] — es: eş aralıklı (kod için). Gizli/sembol aileleri ayıklanır, Türkçe sıralı."""
        from PySide6.QtGui import QFontDatabase
        tablo = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")
        aileler = set(QFontDatabase.families())
        agirlik = re.compile(r"\s+(Thin|ExtraLight|UltraLight|Light|Medium|SemiBold|DemiBold|ExtraBold|UltraBold|Black|Heavy|Book|Condensed|SemiCondensed|Extra Condensed|Semi Condensed)$", re.I)
        sonuc = []
        for a in QFontDatabase.families():
            k = agirlik.sub("", a)
            if k != a and (k in aileler or agirlik.sub("", k) in aileler):
                continue                        # "X Light" gibi ağırlık aileleri ana ailenin içinde zaten var
            if a.startswith(".") or QFontDatabase.isPrivateFamily(a) or "Material Design" in a or "emoji" in a.lower():
                continue
            sonuc.append({"ad": a, "es": QFontDatabase.isFixedPitch(a)})
        sonuc.sort(key=lambda x: x["ad"].translate(tablo).lower())
        return sonuc

    @Slot(str)
    def panoya(self, metin):
        QGuiApplication.clipboard().setText(metin)
