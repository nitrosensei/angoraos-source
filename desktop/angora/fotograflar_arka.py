"""Fotoğraflar arka ucu (QML'de 'Fotograflar'): kitaplık, albümler, Son Silinenler, düzenleme.

Kitaplık: xdg Resimler (alt klasörleriyle; Ekran Görüntüleri ve Kamera dahil), xdg Videolar, ~/DCIM ve İndirilenler'deki
(yalnız üst düzey) fotoğraf ve videolar. Klasörler QFileSystemWatcher ile izlenir (yoklama yok): yeni bir fotoğraf
çekilince ya da ekran görüntüsü alınınca kitaplık kendiliğinden güncellenir.

Tarih: EXIF DateTimeOriginal → dosya adındaki tarih (Ekran Resmi 2026-11-15 21.28.04, IMG_20261115_212804) → mtime.
Meta veriler ~/.cache/angora/fotograflar/dizin.json'da tutulur (dosya değişmedikçe yeniden okunmaz).

Küçük resimler: ~/.cache/angora/fotograflar/k/<anahtar>.jpg (kısa kenar 512 px). Arka planda düşük öncelikli iki iş
parçacığı hepsini önceden üretir; ızgara "image://foto/k/<anahtar>" ile ister, önbellekte yoksa sağlayıcı o an üretir.
Izgarada hiçbir zaman tam çözünürlüklü resim açılmaz.

Albümler ve Favoriler: ~/.local/share/angora/fotograflar/albumler.json. Son Silinenler: dosya uygulamanın çöp
klasörüne taşınır (…/fotograflar/silinenler), 30 gün sonra kalıcı olarak silinir; "Kurtar" eski yerine geri koyar.

Düzenleme yıkıcı değildir: orijinal dosyaya dokunulmaz. Ayarlar …/fotograflar/duzenlemeler/<h>/ayar.json'a, işlenmiş
kopya aynı klasöre yazılır; kitaplık o kopyayı gösterir. "Orijinale Dön" ikisini de siler."""
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import threading
import time
from collections import OrderedDict

from PySide6.QtCore import (QObject, Signal, Slot, Property, QAbstractListModel, QModelIndex, Qt, QByteArray,
                            QFileSystemWatcher, QTimer, QUrl, QStandardPaths, QSize)
from PySide6.QtGui import QImage, QImageReader, QGuiApplication
from PySide6.QtQuick import QQuickImageProvider

try:
    from PIL import Image, ImageOps
    Image.MAX_IMAGE_PIXELS = 200_000_000
except ImportError:            # python3-pil yoksa: küçük resimler QImageReader ile, düzenleme kapalı
    Image = ImageOps = None
try:
    import numpy as np
except ImportError:
    np = None

RESIM_UZ = {".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp", ".tif", ".tiff", ".avif", ".heic", ".heif"}
VIDEO_UZ = {".mp4", ".mov", ".m4v", ".webm", ".mkv", ".avi", ".3gp", ".ogv"}
AYLAR = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
GUNLER = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
EKRAN_KLASORLERI = ("ekran görüntüleri", "ekran resimleri", "screenshots", "ekran görüntüsü")
SILME_SURESI = 30 * 86400
KUCUK_KISA = 512

VERI = os.path.expanduser("~/.local/share/angora/fotograflar")
ONBELLEK = os.path.expanduser("~/.cache/angora/fotograflar")
COP = os.path.join(VERI, "silinenler")
DUZEN = os.path.join(VERI, "duzenlemeler")
ALBUM_DOSYASI = os.path.join(VERI, "albumler.json")
COP_DOSYASI = os.path.join(VERI, "silinenler.json")
DIZIN_DOSYASI = os.path.join(ONBELLEK, "dizin.json")
KUCUK_DIZIN = os.path.join(ONBELLEK, "k")

# Düzenleme: ışık/renk kaydırıcıları (−1…1) ve filtreler (kaydırıcılara eklenen ön ayarlar)
AYAR_ADLARI = ("pozlama", "parlaklik", "kontrast", "golgeler", "doygunluk", "sicaklik")
FILTRELER = OrderedDict([
    ("", {"ad": "Orijinal"}),
    ("canli", {"ad": "Canlı", "doygunluk": 0.30, "kontrast": 0.10}),
    ("sicak", {"ad": "Sıcak", "sicaklik": 0.45, "doygunluk": 0.08}),
    ("serin", {"ad": "Serin", "sicaklik": -0.45, "doygunluk": 0.05}),
    ("dramatik", {"ad": "Dramatik", "kontrast": 0.38, "pozlama": -0.12, "doygunluk": -0.12, "golgeler": -0.15}),
    ("mono", {"ad": "Mono", "mono": True}),
    ("gumus", {"ad": "Gümüş", "mono": True, "kontrast": 0.25, "parlaklik": 0.10}),
    ("nostalji", {"ad": "Nostalji", "doygunluk": -0.35, "sicaklik": 0.32, "kontrast": -0.12, "solgun": True}),
])


def _yaz_json(yol, veri):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False)
    os.replace(gecici, yol)


def _oku_json(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return varsayilan


def _xdg(tur, yedek):
    d = QStandardPaths.writableLocation(tur)
    if not d or os.path.realpath(d) == os.path.realpath(os.path.expanduser("~")):
        d = os.path.expanduser("~/" + yedek)
    return d


def kaynak_dizinler():
    """(dizin, alt klasörlere de bakılsın mı)"""
    l = [(_xdg(QStandardPaths.PicturesLocation, "Pictures"), True),
         (_xdg(QStandardPaths.MoviesLocation, "Videos"), True),
         (os.path.expanduser("~/DCIM"), True),
         (_xdg(QStandardPaths.DownloadLocation, "Downloads"), False)]
    goruldu, sonuc = set(), []
    for d, alt in l:
        g = os.path.realpath(d)
        if g in goruldu or not os.path.isdir(d):
            continue
        goruldu.add(g)
        sonuc.append((d, alt))
    return sonuc


def _anahtar(yol, m):
    return hashlib.sha1(f"{yol}|{m}".encode("utf-8", "surrogateescape")).hexdigest()[:24]


def _duzen_dizini(yol):
    return os.path.join(DUZEN, hashlib.sha1(yol.encode("utf-8", "surrogateescape")).hexdigest()[:20])


_TARIH_ADI = [re.compile(r"(20\d\d|19\d\d)[-_.]?(\d\d)[-_.]?(\d\d)[ _T-]+(\d\d)[-_.:]?(\d\d)[-_.:]?(\d\d)"),
              re.compile(r"(20\d\d|19\d\d)[-_.](\d\d)[-_.](\d\d)")]


def _addan_tarih(ad):
    for d in _TARIH_ADI:
        m = d.search(ad)
        if m:
            g = [int(x) for x in m.groups()] + [0, 0, 0]
            try:
                if 1 <= g[1] <= 12 and 1 <= g[2] <= 31:
                    return time.mktime((g[0], g[1], g[2], g[3], g[4], g[5], 0, 0, -1))
            except (OverflowError, ValueError):
                pass
    return 0


def _exif_tarih(s):
    try:
        s = str(s).strip().replace("\x00", "")
        return time.mktime(time.strptime(s[:19], "%Y:%m:%d %H:%M:%S"))
    except (ValueError, OverflowError):
        return 0


def _oran(v):
    try:
        if isinstance(v, tuple):
            return float(v[0]) / float(v[1]) if v[1] else 0.0
        return float(v)
    except (TypeError, ValueError, ZeroDivisionError):
        return 0.0


def _gps(g):
    """EXIF GPS IFD → (enlem, boylam) ya da None"""
    try:
        def ondalik(d, yon):
            v = _oran(d[0]) + _oran(d[1]) / 60 + _oran(d[2]) / 3600
            return -v if str(yon).upper().startswith(("S", "W")) else v
        if 2 in g and 4 in g:
            en, boy = ondalik(g[2], g.get(1, "N")), ondalik(g[4], g.get(3, "E"))
            if abs(en) > 0.0001 or abs(boy) > 0.0001:
                return [round(en, 6), round(boy, 6)]
    except (TypeError, ValueError, IndexError, KeyError):
        pass
    return None


def _temiz(s):
    return str(s or "").replace("\x00", "").strip()


def resim_meta(yol):
    """Tarama için hızlı meta: boyut, tarih, kamera, selfie, GPS. Pillow resmi açmaz, yalnız başlığı okur."""
    o = {"w": 0, "h": 0, "tarih": 0, "kamera": "", "selfie": False, "gps": None, "exif": False}
    if Image is None:
        r = QImageReader(yol)
        s = r.size()
        o["w"], o["h"] = s.width(), s.height()
        return o
    try:
        with Image.open(yol) as im:
            o["w"], o["h"] = im.size
            ex = im.getexif()
            if ex:
                ifd = ex.get_ifd(0x8769)
                o["exif"] = bool(ifd) or 0x010F in ex
                o["tarih"] = _exif_tarih(ifd.get(0x9003) or ifd.get(0x9004) or ex.get(0x0132) or "")
                if ex.get(0x0112, 1) in (5, 6, 7, 8):
                    o["w"], o["h"] = o["h"], o["w"]
                mk, md = _temiz(ex.get(0x010F)), _temiz(ex.get(0x0110))
                o["kamera"] = md if mk and md.lower().startswith(mk.lower().split()[0]) else (mk + " " + md).strip()
                lens = _temiz(ifd.get(0xA434)).lower()
                o["selfie"] = "front" in lens or "ön kamera" in lens or "selfie" in lens
                o["gps"] = _gps(ex.get_ifd(0x8825))
    except Exception:  # noqa: BLE001 — bozuk/okunamayan dosya kitaplığı durdurmasın
        r = QImageReader(yol)
        s = r.size()
        o["w"], o["h"] = s.width(), s.height()
    return o


def exif_ayrinti(yol):
    """Bilgi paneli: kamera, objektif, diyafram, enstantane, ISO, odak uzaklığı, GPS"""
    s = {}
    if Image is None:
        return s
    try:
        with Image.open(yol) as im:
            s["bicim"] = im.format or ""
            ex = im.getexif()
            ifd = ex.get_ifd(0x8769) if ex else {}
            if ex:
                s["marka"] = _temiz(ex.get(0x010F))
                s["model"] = _temiz(ex.get(0x0110))
                s["yazilim"] = _temiz(ex.get(0x0131))
                s["objektif"] = _temiz(ifd.get(0xA434))
                f = _oran(ifd.get(0x829D, 0))
                if f:
                    s["diyafram"] = "ƒ/" + (f"{f:.1f}".rstrip("0").rstrip(".").replace(".", ",") if f < 10 else f"{f:.0f}")
                t = _oran(ifd.get(0x829A, 0))
                if t:
                    s["enstantane"] = f"1/{round(1 / t)} sn" if t < 1 else f"{t:g} sn"
                iso = ifd.get(0x8827)
                if isinstance(iso, (tuple, list)):
                    iso = iso[0] if iso else None
                if iso:
                    s["iso"] = f"ISO {int(iso)}"
                fl = _oran(ifd.get(0x920A, 0))
                if fl:
                    s["odak"] = f"{fl:.1f}".rstrip("0").rstrip(".").replace(".", ",") + " mm"
                fl35 = ifd.get(0xA405)
                if fl35:
                    s["odak35"] = f"{int(fl35)} mm"
                fl = ifd.get(0x9209)
                if isinstance(fl, int):
                    s["flas"] = "Flaş patladı" if fl & 1 else "Flaş yok"
                g = _gps(ex.get_ifd(0x8825))
                if g:
                    s["gps"] = g
    except Exception:  # noqa: BLE001
        pass
    return s


def video_sure(yol):
    """GStreamer Discoverer ile süre (sn). GStreamer yoksa 0."""
    try:
        import gi
        gi.require_version("Gst", "1.0")
        gi.require_version("GstPbutils", "1.0")
        from gi.repository import Gst, GstPbutils
        if not Gst.is_initialized():
            Gst.init(None)
        d = GstPbutils.Discoverer.new(4 * Gst.SECOND)
        b = d.discover_uri(QUrl.fromLocalFile(yol).toString())
        sure = b.get_duration() / Gst.SECOND
        w = h = 0
        for v in b.get_video_streams():
            w, h = v.get_width(), v.get_height()
            break
        return max(0.0, sure), w, h
    except Exception:  # noqa: BLE001
        return 0.0, 0, 0


def sure_yazi(s):
    s = int(round(s or 0))
    return f"{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d}" if s >= 3600 else f"{s // 60}:{s % 60:02d}"


def tarih_yazi(t, saat=True):
    z = time.localtime(t)
    y = f"{z.tm_mday} {AYLAR[z.tm_mon - 1]} {z.tm_year}"
    return y + (f" {z.tm_hour:02d}:{z.tm_min:02d}" if saat else "")


def _ekran_mi(yol):
    ad = os.path.basename(yol).lower()
    ust = os.path.basename(os.path.dirname(yol)).lower()
    return ust in EKRAN_KLASORLERI or ad.startswith(("ekran resmi", "ekran görüntüsü", "screenshot", "ekran alıntısı"))


# ── Küçük resim üretimi (iş parçacıklarında) ───────────────────
_uretim_kilit = threading.Lock()
_uretiliyor = {}


def _kucuk_uret(kaynak, video, hedef):
    os.makedirs(os.path.dirname(hedef), exist_ok=True)
    gecici = hedef + f".{threading.get_ident()}.tmp.jpg"
    if video:
        if not shutil.which("ffmpegthumbnailer"):
            return False
        try:
            subprocess.run(["ffmpegthumbnailer", "-s", "720", "-q", "8", "-t", "10%", "-i", kaynak, "-o", gecici],
                           capture_output=True, timeout=30)
        except (OSError, subprocess.TimeoutExpired):
            return False
        if not os.path.exists(gecici):
            return False
        if Image is not None:
            try:
                with Image.open(gecici) as im:
                    im = im.convert("RGB")
                    im.thumbnail(_kucuk_olcu(im.size), Image.BILINEAR)
                    im.save(gecici, "JPEG", quality=84)
            except Exception:  # noqa: BLE001
                pass
        os.replace(gecici, hedef)
        return True
    if Image is not None:
        try:
            with Image.open(kaynak) as im:
                im.draft("RGB", _kucuk_olcu(im.size))       # JPEG: DCT ölçekli çözme (tam resim açılmaz)
                im = ImageOps.exif_transpose(im)
                if im.mode not in ("RGB", "L"):
                    zemin = Image.new("RGB", im.size, (255, 255, 255)) if im.mode in ("RGBA", "LA", "P") else None
                    im = im.convert("RGBA")
                    if zemin is not None:
                        zemin.paste(im, mask=im.split()[3])
                        im = zemin
                    else:
                        im = im.convert("RGB")
                im.thumbnail(_kucuk_olcu(im.size), Image.BICUBIC, reducing_gap=2.0)
                im.convert("RGB").save(gecici, "JPEG", quality=84, optimize=False)
            os.replace(gecici, hedef)
            return True
        except Exception:  # noqa: BLE001 — Pillow açamadıysa Qt dener
            pass
    r = QImageReader(kaynak)
    r.setAutoTransform(True)
    s = r.size()
    if s.isValid():
        o = _kucuk_olcu((s.width(), s.height()))
        r.setScaledSize(QSize(*o) if o[0] < s.width() else s)
    img = r.read()
    if img.isNull():
        return False
    if img.hasAlphaChannel():
        z = QImage(img.size(), QImage.Format_RGB32)
        z.fill(Qt.white)
        from PySide6.QtGui import QPainter
        p = QPainter(z)
        p.drawImage(0, 0, img)
        p.end()
        img = z
    if img.save(gecici, "JPG", 84):
        os.replace(gecici, hedef)
        return True
    return False


def _kucuk_olcu(boyut):
    w, h = boyut
    if w <= 0 or h <= 0:
        return (KUCUK_KISA, KUCUK_KISA)
    k = min(w, h)
    if k <= KUCUK_KISA:
        return (w, h)
    s = KUCUK_KISA / k
    return (max(1, round(w * s)), max(1, round(h * s)))


def kucuk_hazirla(kaynak, video, anahtar):
    """Önbellekteki küçük resmin yolu; yoksa üretir (aynı resmi iki iş parçacığı aynı anda üretmez)."""
    hedef = os.path.join(KUCUK_DIZIN, anahtar[:2], anahtar + ".jpg")
    if os.path.exists(hedef):
        return hedef
    with _uretim_kilit:
        olay = _uretiliyor.get(anahtar)
        sahip = olay is None
        if sahip:
            olay = _uretiliyor[anahtar] = threading.Event()
    if not sahip:
        olay.wait(40)
        return hedef if os.path.exists(hedef) else ""
    try:
        if not os.path.exists(hedef):
            _kucuk_uret(kaynak, video, hedef)
    finally:
        with _uretim_kilit:
            _uretiliyor.pop(anahtar, None)
        olay.set()
    return hedef if os.path.exists(hedef) else ""


# ── Düzenleme işleme hattı (Pillow + numpy) ────────────────────
def _toplam_ayar(a):
    """Kaydırıcı değerleri + filtrenin katkısı"""
    f = FILTRELER.get(a.get("filtre") or "", {})
    t = {k: float(a.get(k, 0) or 0) + float(f.get(k, 0) or 0) for k in AYAR_ADLARI}
    t["mono"] = bool(f.get("mono"))
    t["solgun"] = bool(f.get("solgun"))
    return t


def geometri(im, a, kirp=True):
    im = ImageOps.exif_transpose(im)
    if im.mode != "RGB":
        if im.mode in ("RGBA", "LA", "P"):
            im = im.convert("RGBA")
            z = Image.new("RGB", im.size, (255, 255, 255))
            z.paste(im, mask=im.split()[3])
            im = z
        else:
            im = im.convert("RGB")
    if a.get("ayna"):
        im = ImageOps.mirror(im)
    aci = int(a.get("aci", 0) or 0) % 360
    if aci:
        im = im.transpose({90: Image.ROTATE_270, 180: Image.ROTATE_180, 270: Image.ROTATE_90}[aci])
    d = float(a.get("duz", 0) or 0)
    if abs(d) > 0.05:
        w, h = im.size
        t = math.radians(abs(d))
        s = max((w * math.cos(t) + h * math.sin(t)) / w, (w * math.sin(t) + h * math.cos(t)) / h)
        im = im.rotate(-d, resample=Image.BICUBIC, expand=False)
        cw, ch = w / s, h / s
        im = im.crop((round((w - cw) / 2), round((h - ch) / 2), round((w + cw) / 2), round((h + ch) / 2)))
    k = a.get("kirp")
    if kirp and k and len(k) == 4 and (k[2] < 0.999 or k[3] < 0.999):
        w, h = im.size
        x0, y0 = max(0, round(k[0] * w)), max(0, round(k[1] * h))
        x1, y1 = min(w, round((k[0] + k[2]) * w)), min(h, round((k[1] + k[3]) * h))
        if x1 - x0 > 4 and y1 - y0 > 4:
            im = im.crop((x0, y0, x1, y1))
    return im


def renk(im, a):
    t = _toplam_ayar(a)
    if np is None:
        return im
    if all(abs(t[k]) < 1e-3 for k in AYAR_ADLARI) and not t["mono"] and not t["solgun"]:
        return im
    x = np.asarray(im, dtype=np.float32) * (1.0 / 255.0)
    katsayi = np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    if abs(t["sicaklik"]) > 1e-3:
        w = t["sicaklik"] * 0.13
        x = x * np.array([1 + w, 1 + w * 0.15, 1 - w], dtype=np.float32)
    if abs(t["pozlama"]) > 1e-3:
        x = x * (2.0 ** (t["pozlama"] * 1.4))
    if abs(t["parlaklik"]) > 1e-3:           # orta tonlar (gama): parlak ışığı korur, karanlığı açar
        x = np.clip(x, 0, 1) ** (2.0 ** (-t["parlaklik"] * 0.9))
    if abs(t["golgeler"]) > 1e-3:            # yalnız koyu bölgeler
        lum = np.clip(x @ katsayi, 0, 1)[..., None]
        maske = (1 - lum) ** 2.2
        x = x + t["golgeler"] * 0.45 * maske * (0.25 + x)
    if abs(t["kontrast"]) > 1e-3:
        c = 1 + t["kontrast"] * (0.8 if t["kontrast"] > 0 else 0.6)
        x = (x - 0.46) * c + 0.46
    if t["mono"]:
        lum = x @ katsayi
        x = np.repeat(lum[..., None], 3, axis=2)
    elif abs(t["doygunluk"]) > 1e-3:
        lum = (x @ katsayi)[..., None]
        x = lum + (x - lum) * max(0.0, 1 + t["doygunluk"])
    if t["solgun"]:
        x = x * 0.9 + 0.06
    x = np.clip(x, 0, 1)
    return Image.fromarray((x * 255 + 0.5).astype(np.uint8), "RGB")


def renk_parcali(im, a, bant=384):
    """Tam çözünürlük: bellek dar (tablet 3,7 GB) — renk işlemleri piksel başınadır, şerit şerit yapılır"""
    w, h = im.size
    if w * h <= 2_500_000:
        return renk(im, a)
    cikti = Image.new("RGB", (w, h))
    for y in range(0, h, bant):
        cikti.paste(renk(im.crop((0, y, w, min(h, y + bant))), a), (0, y))
    return cikti


def otomatik_ayar(im):
    """Otomatik iyileştir: histogramdan pozlama, orta ton, kontrast ve hafif doygunluk"""
    if np is None:
        return {}
    k = im.copy()
    k.thumbnail((256, 256))
    x = np.asarray(k.convert("RGB"), dtype=np.float32) / 255.0
    lum = x @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    p2, p50, p98 = (float(v) for v in np.percentile(lum, [2, 50, 98]))
    a = {}
    if p50 > 0.01:
        a["pozlama"] = round(max(-0.5, min(0.5, math.log2(0.45 / p50) / 1.4 * 0.55)), 2)
    a["parlaklik"] = round(0.18 if p50 < 0.3 else 0.08, 2)
    a["golgeler"] = round(0.2 if p2 < 0.04 else 0.08, 2)
    a["kontrast"] = round(max(-0.15, min(0.3, (0.88 - (p98 - p2)) * 0.5)), 2)
    a["doygunluk"] = 0.12
    return a


def pil_qimage(im):
    im = im.convert("RGB")
    w, h = im.size
    veri = im.tobytes("raw", "RGB")
    return QImage(veri, w, h, 3 * w, QImage.Format_RGB888).copy()


# ── Liste modeli ───────────────────────────────────────────────
class FotoModel(QAbstractListModel):
    sayiDegisti = Signal()
    ROLLER = ("yol", "adres", "kucuk", "video", "sure", "favori", "tarih", "gun", "duzenli", "kalan", "ekran", "oran")

    def __init__(self, arka):
        super().__init__()
        self._a = arka
        self._l = []
        self._sira = {}

    def roleNames(self):
        return {Qt.UserRole + i: QByteArray(r.encode()) for i, r in enumerate(self.ROLLER)}

    def rowCount(self, ust=QModelIndex()):
        return 0 if ust.isValid() else len(self._l)

    def data(self, ix, rol=Qt.DisplayRole):
        if not ix.isValid() or ix.row() >= len(self._l):
            return None
        o = self._l[ix.row()]
        r = rol - Qt.UserRole
        if r < 0 or r >= len(self.ROLLER):
            return None
        ad = self.ROLLER[r]
        if ad == "favori":
            return o["yol"] in self._a._favoriler
        if ad == "kalan":
            return o.get("kalan", 0)
        if ad == "oran":
            return (o["w"] / o["h"]) if o.get("w") and o.get("h") else 1.0
        return o.get(ad, "")

    def _sira_kur(self):
        self._sira = {o["yol"]: i for i, o in enumerate(self._l)}

    def ayarla(self, yeni):
        """Kaydırma yeri korunsun diye sıfırlamak yerine yalnız eklenen/çıkan satırlar bildirilir."""
        eski_k = {o["yol"] for o in self._l}
        yeni_k = {o["yol"] for o in yeni}
        cikan = len(eski_k - yeni_k)
        giren = len(yeni_k - eski_k)
        if not self._l or cikan + giren > 200:
            self.beginResetModel()
            self._l = list(yeni)
            self._sira_kur()
            self.endResetModel()
            self.sayiDegisti.emit()
            return
        for i in range(len(self._l) - 1, -1, -1):
            if self._l[i]["yol"] not in yeni_k:
                self.beginRemoveRows(QModelIndex(), i, i)
                del self._l[i]
                self.endRemoveRows()
        for j, o in enumerate(yeni):
            if o["yol"] not in eski_k:
                self.beginInsertRows(QModelIndex(), j, j)
                self._l.insert(j, o)
                self.endInsertRows()
            elif j >= len(self._l) or self._l[j]["yol"] != o["yol"]:
                self.beginResetModel()             # sıralama değişti (tarih düzeltildi): tam yenile
                self._l = list(yeni)
                self.endResetModel()
                break
            elif self._l[j] is not o:
                self._l[j] = o
                ix = self.index(j)
                self.dataChanged.emit(ix, ix)
        self._sira_kur()
        if cikan or giren:
            self.sayiDegisti.emit()

    def yol_degisti(self, yollar):
        for y in yollar:
            i = self._sira.get(y)
            if i is not None:
                ix = self.index(i)
                self.dataChanged.emit(ix, ix)

    def hepsi_degisti(self):
        if self._l:
            self.dataChanged.emit(self.index(0), self.index(len(self._l) - 1))

    sayi = Property(int, lambda s: len(s._l), notify=sayiDegisti)

    @Slot(int, result="QVariantMap")
    def oge(self, i):
        if i < 0 or i >= len(self._l):
            return {}
        o = self._l[i]
        d = {k: o.get(k, "") for k in self.ROLLER if k not in ("favori", "oran")}
        d["favori"] = o["yol"] in self._a._favoriler
        d["oran"] = (o["w"] / o["h"]) if o.get("w") and o.get("h") else 1.0
        d["w"], d["h"] = o.get("w", 0), o.get("h", 0)
        d["tarihYazi"] = tarih_yazi(o["t"])
        z = time.localtime(o["t"])
        d["gunYazi"] = f"{z.tm_mday} {AYLAR[z.tm_mon - 1]} {z.tm_year}"
        d["saatYazi"] = f"{GUNLER[z.tm_wday]} {z.tm_hour:02d}:{z.tm_min:02d}"
        d["ad"] = os.path.basename(o["yol"])
        d["silindi"] = bool(o.get("cop"))
        return d

    @Slot(str, result=int)
    def indeks(self, yol):
        return self._sira.get(yol, -1)

    @Slot(float, result=int)
    def tariheGore(self, t_ms):
        """Verilen tarihe (ms) eşit ya da sonraki ilk öğe"""
        t = t_ms / 1000.0
        lo, hi = 0, len(self._l)
        while lo < hi:
            m = (lo + hi) // 2
            if self._l[m]["t"] < t:
                lo = m + 1
            else:
                hi = m
        return min(lo, len(self._l) - 1)

    @Slot(int, int, result="QStringList")
    def aralik(self, a, b):
        if a > b:
            a, b = b, a
        return [o["yol"] for o in self._l[max(0, a):b + 1]]

    @Slot(result="QStringList")
    def tumYollar(self):
        return [o["yol"] for o in self._l]


class _Saglayici(QQuickImageProvider):
    """image://foto/k/<anahtar>  → küçük resim (önbellek; yoksa üretilir)
       image://foto/d/<sıra>     → düzenleyicinin son ön izlemesi
       image://foto/f/<filtre>/<sıra> → filtre şeridindeki küçük ön izleme"""
    def __init__(self, arka):
        try:
            super().__init__(QQuickImageProvider.ImageType.Image, QQuickImageProvider.Flag.ForceAsynchronousImageLoading)
        except (AttributeError, TypeError):
            super().__init__(QQuickImageProvider.Image)
        self._a = arka

    def requestImage(self, kimlik, boyut, istenen):
        img = QImage()
        try:
            if kimlik.startswith("k/"):
                anahtar = kimlik[2:].split("?")[0]
                o = self._a._anahtarlar.get(anahtar)
                if o is not None:
                    y = kucuk_hazirla(o[0], o[1], anahtar)
                    if y:
                        img = QImage(y)
                        # Sık ızgarada küçük kareler için küçültülür: GPU belleği (PowerVR, paylaşımlı RAM) az harcansın
                        if (istenen.width() > 0 and istenen.height() > 0 and not img.isNull()
                                and istenen.width() * 1.3 < img.width() and istenen.height() * 1.3 < img.height()):
                            img = img.scaled(istenen, Qt.KeepAspectRatioByExpanding, Qt.SmoothTransformation)
            elif kimlik.startswith("d/"):
                img = self._a._onizleme_resmi or QImage()
            elif kimlik.startswith("f/"):
                img = self._a._filtre_resmi(kimlik.split("/")[1])
        except Exception as e:  # noqa: BLE001
            print("fotograflar: resim sağlanamadı:", kimlik, repr(e))
        if img.isNull():
            img = QImage(2, 2, QImage.Format_RGB32)
            img.fill(0xFF3A3A3D)
        try:
            boyut.setWidth(img.width())
            boyut.setHeight(img.height())
        except AttributeError:
            pass
        return img


class FotograflarArka(QObject):
    yukleniyorDegisti = Signal()
    ozetDegisti = Signal()
    albumlerDegisti = Signal()
    favorilerDegisti = Signal()
    silinenDegisti = Signal()
    secimBasligiDegisti = Signal()
    duzenDegisti = Signal()
    onizlemeHazir = Signal(int)
    kaydedildi = Signal(str)
    bildirim = Signal(str, str)
    _sonuc = Signal(object, object)
    _tara_sonuc = Signal(object)

    def __init__(self, motor=None):
        super().__init__()
        self._sonuc.connect(lambda geri, deger: geri(deger))
        self._tara_sonuc.connect(self._tarandi)
        os.makedirs(VERI, exist_ok=True)
        os.makedirs(KUCUK_DIZIN, exist_ok=True)
        self._kitaplik = FotoModel(self)
        self._secim = FotoModel(self)
        self._ogeler = []                  # sıralı (tarih) kitaplık
        self._yollar = {}
        self._anahtarlar = {}              # küçük resim anahtarı → (kaynak, video)
        self._yukleniyor = True
        self._ozet = {"yillar": [], "aylar": [], "gunler": []}
        self._albumler_veri = _oku_json(ALBUM_DOSYASI, {"favoriler": [], "albumler": []})
        self._favoriler = set(self._albumler_veri.get("favoriler", []))
        self._cop = _oku_json(COP_DOSYASI, [])
        self._secim_kimlik = ""
        self._secim_baslik = ""
        self._dizin = _oku_json(DIZIN_DOSYASI, {})
        self._tarama_kilit = threading.Lock()
        self._tekrar_tara = False
        self._taraniyor = False
        # Önceden küçük resim üretimi: LIFO yığın (en son eklenen, yani en yeni fotoğraf önce)
        self._yigin = []
        self._yigin_kosul = threading.Condition()
        for _ in range(2):
            threading.Thread(target=self._uretici, daemon=True).start()
        # Düzenleme
        self._duzen_yol = ""
        self._duzen_kaynak = None          # PIL, ön izleme boyutunda (EXIF döndürmesi uygulanmamış)
        self._duzen_ayar = {}
        self._onizleme_resmi = None
        self._onizleme_sira = 0
        self._onizleme_istek = None
        self._onizleme_kosul = threading.Condition()
        self._filtre_kaynak = None
        threading.Thread(target=self._onizleyici, daemon=True).start()

        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(lambda *_: self._tara_zaman.start())
        self._tara_zaman = QTimer(self)
        self._tara_zaman.setSingleShot(True)
        self._tara_zaman.setInterval(700)
        self._tara_zaman.timeout.connect(self.tara)
        self._temizle_zaman = QTimer(self)
        self._temizle_zaman.setInterval(6 * 3600 * 1000)
        self._temizle_zaman.timeout.connect(self._copu_temizle)
        self._temizle_zaman.start()
        if motor is not None:
            motor.addImageProvider("foto", _Saglayici(self))
        self._copu_temizle(tara=False)
        self.tara()

    # ── Tarama ─────────────────────────────────────────────────
    @Slot()
    def tara(self):
        if self._taraniyor:
            self._tekrar_tara = True
            return
        self._taraniyor = True
        threading.Thread(target=self._tara_is, daemon=True).start()

    def _tara_is(self):
        try:
            sonuc = self._tara_calis()
        except Exception as e:  # noqa: BLE001
            print("fotograflar: tarama hatası:", repr(e))
            sonuc = None
        self._tara_sonuc.emit(sonuc)

    def _tara_calis(self):
        bulunan, dizinler = [], []
        haric = {os.path.realpath(VERI), os.path.realpath(ONBELLEK)}
        for kok, alt in kaynak_dizinler():
            if alt:
                for d, altlar, dosyalar in os.walk(kok):
                    altlar[:] = [a for a in altlar if not a.startswith(".")
                                 and os.path.realpath(os.path.join(d, a)) not in haric]
                    dizinler.append(d)
                    bulunan += [os.path.join(d, f) for f in dosyalar if not f.startswith(".")]
            else:
                dizinler.append(kok)
                try:
                    bulunan += [os.path.join(kok, f) for f in os.listdir(kok) if not f.startswith(".")]
                except OSError:
                    pass
        yeni_dizin, ogeler = {}, []
        degisti = False
        for y in bulunan:
            uz = os.path.splitext(y)[1].lower()
            video = uz in VIDEO_UZ
            if not video and uz not in RESIM_UZ:
                continue
            try:
                st = os.stat(y)
            except OSError:
                continue
            if st.st_size == 0:
                continue
            k = self._dizin.get(y)
            if not k or k.get("m") != st.st_mtime or k.get("b") != st.st_size:
                degisti = True
                k = {"m": st.st_mtime, "b": st.st_size, "video": video}
                if video:
                    sure, w, h = video_sure(y)
                    k.update({"sure": sure, "w": w, "h": h, "tarih": _addan_tarih(os.path.basename(y))})
                else:
                    meta = resim_meta(y)
                    if meta["tarih"] == 0:
                        meta["tarih"] = _addan_tarih(os.path.basename(y))
                    k.update(meta)
                k["e"] = getattr(st, "st_birthtime", 0) or st.st_ctime
            yeni_dizin[y] = k
            ogeler.append(self._oge_kur(y, k))
        if degisti or len(yeni_dizin) != len(self._dizin):
            try:
                _yaz_json(DIZIN_DOSYASI, yeni_dizin)
            except OSError:
                pass
        ogeler.sort(key=lambda o: (o["t"], o["yol"]))
        return {"ogeler": ogeler, "dizin": yeni_dizin, "dizinler": dizinler}

    def _oge_kur(self, y, k, cop=None):
        gorunen = y
        duzenli = False
        dd = _duzen_dizini(cop["asil"] if cop else y)
        ayar = _oku_json(os.path.join(dd, "ayar.json"), None) if os.path.isdir(dd) else None
        if ayar and ayar.get("cikti") and os.path.exists(ayar["cikti"]):
            gorunen, duzenli = ayar["cikti"], True
        try:
            gm = os.stat(gorunen).st_mtime if duzenli else k["m"]
        except OSError:
            gm = k["m"]
        anahtar = _anahtar(gorunen, gm)
        self._anahtarlar[anahtar] = (gorunen, bool(k.get("video")))
        t = k.get("tarih") or k["m"]
        z = time.localtime(t)
        ad = os.path.basename(cop["asil"] if cop else y)
        o = {"yol": y, "gorunen": gorunen, "adres": QUrl.fromLocalFile(gorunen).toString(),
             "kucuk": "image://foto/k/" + anahtar, "anahtar": anahtar,
             "video": bool(k.get("video")), "sure": sure_yazi(k.get("sure", 0)) if k.get("video") else "",
             "t": t, "tarih": t * 1000.0, "gun": f"{z.tm_year:04d}-{z.tm_mon:02d}-{z.tm_mday:02d}",
             "w": k.get("w", 0), "h": k.get("h", 0), "kamera": k.get("kamera", ""), "selfie": bool(k.get("selfie")),
             "gps": k.get("gps"), "exif": bool(k.get("exif")), "e": k.get("e", k["m"]), "b": k.get("b", 0),
             "duzenli": duzenli, "ekran": _ekran_mi(cop["asil"] if cop else y), "ad": ad.lower()}
        return o

    def _tarandi(self, sonuc):
        self._taraniyor = False
        if sonuc is not None:
            self._dizin = sonuc["dizin"]
            self._ogeler = sonuc["ogeler"]
            self._yollar = {o["yol"]: o for o in self._ogeler}
            self._kitaplik.ayarla(self._ogeler)
            self._ozet_hesapla()
            self._albumleri_kur()
            if self._secim_kimlik:
                self._secimi_yenile()
            eski = set(self._izci.directories())
            yeni = set(sonuc["dizinler"])
            if eski - yeni:
                self._izci.removePaths(list(eski - yeni))
            if yeni - eski:
                self._izci.addPaths(list(yeni - eski))
            with self._yigin_kosul:
                self._yigin = [(o["gorunen"], o["video"], o["anahtar"]) for o in self._ogeler]
                self._yigin_kosul.notify_all()
        if self._yukleniyor:
            self._yukleniyor = False
            self.yukleniyorDegisti.emit()
        if self._tekrar_tara:
            self._tekrar_tara = False
            self.tara()

    def _uretici(self):
        try:
            os.nice(10)                  # Linux: yalnız bu iş parçacığı; arayüz akıcı kalsın
        except (OSError, AttributeError):
            pass
        while True:
            with self._yigin_kosul:
                while not self._yigin:
                    self._yigin_kosul.wait()
                kaynak, video, anahtar = self._yigin.pop()
            try:
                kucuk_hazirla(kaynak, video, anahtar)
            except Exception as e:  # noqa: BLE001
                print("fotograflar: küçük resim üretilemedi:", kaynak, repr(e))

    yukleniyor = Property(bool, lambda s: s._yukleniyor, notify=yukleniyorDegisti)
    kitaplik = Property(QObject, lambda s: s._kitaplik, constant=True)
    secim = Property(QObject, lambda s: s._secim, constant=True)

    # ── Yıllar / Aylar / Günler özeti ──────────────────────────
    def _kapak(self, l):
        """Bir dönemin kapak fotoğrafı: favori > kameradan fotoğraf > ekran görüntüsü olmayan > ortadaki"""
        for kosul in (lambda o: o["yol"] in self._favoriler and not o["video"],
                      lambda o: o["exif"] and not o["video"],
                      lambda o: not o["ekran"] and not o["video"],
                      lambda o: not o["video"]):
            aday = [o for o in l if kosul(o)]
            if aday:
                return aday[len(aday) // 2]
        return l[len(l) // 2]

    def _ozet_hesapla(self):
        yillar, aylar, gunler = OrderedDict(), OrderedDict(), OrderedDict()
        for i, o in enumerate(self._ogeler):
            z = time.localtime(o["t"])
            yillar.setdefault(z.tm_year, []).append((i, o))
            aylar.setdefault((z.tm_year, z.tm_mon), []).append((i, o))
            gunler.setdefault(o["gun"], []).append((i, o))

        def kart(l):
            k = self._kapak([o for _, o in l])
            return {"ilk": l[0][0], "sayi": len(l), "kapak": k["adres"], "kapakKucuk": k["kucuk"],
                    "kapakVideo": k["video"], "kapakYol": k["yol"],
                    "fotograf": sum(1 for _, o in l if not o["video"]), "video": sum(1 for _, o in l if o["video"])}

        bu_yil = time.localtime().tm_year
        y_l = []
        for y, l in yillar.items():
            d = kart(l)
            d.update({"baslik": str(y), "yil": y})
            y_l.append(d)
        a_l = []
        for (y, m), l in aylar.items():
            d = kart(l)
            d.update({"baslik": AYLAR[m - 1] + ("" if y == bu_yil else f" {y}"), "ay": AYLAR[m - 1], "yil": y,
                      "tarih": time.mktime((y, m, 1, 0, 0, 0, 0, 0, -1)) * 1000.0})
            # Ayın kapağının yanında küçük kare şerit: o aydan en çok 4 başka fotoğraf
            digerleri = [o for _, o in l if o["yol"] != d["kapakYol"]]
            adim = max(1, len(digerleri) // 4)
            d["seridi"] = [o["kucuk"] for o in digerleri[::adim][:4]]
            a_l.append(d)
        bugun = time.strftime("%Y-%m-%d")
        dun = time.strftime("%Y-%m-%d", time.localtime(time.time() - 86400))
        g_l = []
        for g, l in gunler.items():
            z = time.localtime(l[0][1]["t"])
            baslik = "Bugün" if g == bugun else "Dün" if g == dun else f"{z.tm_mday} {AYLAR[z.tm_mon - 1]}" + (
                "" if z.tm_year == bu_yil else f" {z.tm_year}")
            d = {"anahtar": g, "baslik": baslik, "alt": GUNLER[z.tm_wday], "ilk": l[0][0], "sayi": len(l),
                 "ogeler": [{"kucuk": o["kucuk"], "video": o["video"], "sure": o["sure"], "indeks": i, "yol": o["yol"]}
                            for i, o in l[:9]]}
            g_l.append(d)
        self._ozet = {"yillar": y_l, "aylar": a_l, "gunler": g_l}
        self.ozetDegisti.emit()

    ozet = Property("QVariantMap", lambda s: s._ozet, notify=ozetDegisti)

    # ── Albümler ───────────────────────────────────────────────
    def _otomatik(self):
        """(kimlik, ad, simge kodu, süzgeç) — yalnız dolu olanlar listelenir (Panoramalar, Selfie gerçekse görünür)"""
        simdi = time.time()
        return [
            ("favoriler", "Favoriler", 0xF02D1, lambda o: o["yol"] in self._favoriler),
            ("son", "Son Eklenenler", 0xF02DA, lambda o: o["e"] >= simdi - 30 * 86400),
            ("videolar", "Videolar", 0xF0567, lambda o: o["video"]),
            ("selfie", "Selfie", 0xF0004, lambda o: o["selfie"]),
            ("panorama", "Panoramalar", 0xF0F63,
             lambda o: not o["video"] and o["exif"] and o["h"] > 0 and (o["w"] / o["h"] >= 2.4 or o["h"] / o["w"] >= 2.4)),
            ("ekran", "Ekran Görüntüleri", 0xF0100, lambda o: o["ekran"] and not o["video"]),
            ("ekranKayit", "Ekran Kayıtları", 0xF0A1C, lambda o: o["ekran"] and o["video"]),
        ]

    def _albumleri_kur(self):
        l = []
        for kimlik, ad, simge, suz in self._otomatik():
            ogeler = [o for o in self._ogeler if suz(o)]
            if not ogeler and kimlik != "favoriler":
                continue
            son = ogeler[-1] if ogeler else None
            l.append({"kimlik": kimlik, "ad": ad, "simge": simge, "sayi": len(ogeler), "otomatik": True,
                      "kucuk": son["kucuk"] if son else ""})
        for a in self._albumler_veri.get("albumler", []):
            ogeler = [self._yollar[y] for y in a.get("ogeler", []) if y in self._yollar]
            kapak = ogeler[-1] if ogeler else None
            l.append({"kimlik": "a:" + a["kimlik"], "ad": a["ad"], "simge": 0xF024B, "sayi": len(ogeler),
                      "otomatik": False, "kucuk": kapak["kucuk"] if kapak else ""})
        self._albumler = l
        self._anilar_kur()
        self.albumlerDegisti.emit()
        self.silinenDegisti.emit()

    def _anilar_kur(self):
        """Anılar: yalnız gerçek tarihlerden. "N yıl önce bugün" (±3 gün) ve geçen yılın bu ayı."""
        simdi = time.localtime()
        bugun_gun = simdi.tm_yday
        anilar = []
        yillara = OrderedDict()
        for o in self._ogeler:
            z = time.localtime(o["t"])
            if z.tm_year >= simdi.tm_year or o["ekran"]:
                continue
            if abs(z.tm_yday - bugun_gun) <= 3:
                yillara.setdefault(z.tm_year, []).append(o)
        for y in sorted(yillara, reverse=True):
            l = yillara[y]
            fark = simdi.tm_year - y
            k = self._kapak(l)
            anilar.append({"kimlik": f"ani:{y}", "ad": f"{fark} Yıl Önce Bugün", "alt": tarih_yazi(k["t"], False),
                           "sayi": len(l), "kapak": k["adres"], "kapakKucuk": k["kucuk"]})
        self._anilar = anilar

    def _albumler_property(self):
        return getattr(self, "_albumler", [])

    albumler = Property("QVariantList", _albumler_property, notify=albumlerDegisti)
    anilar = Property("QVariantList", lambda s: getattr(s, "_anilar", []), notify=albumlerDegisti)
    silinenSayi = Property(int, lambda s: len(s._cop), notify=silinenDegisti)

    @Slot(result="QVariantList")
    def kullaniciAlbumleri(self):
        return [{"kimlik": "a:" + a["kimlik"], "ad": a["ad"]} for a in self._albumler_veri.get("albumler", [])]

    def _albumleri_yaz(self):
        self._albumler_veri["favoriler"] = sorted(self._favoriler)
        try:
            _yaz_json(ALBUM_DOSYASI, self._albumler_veri)
        except OSError as e:
            self.bildirim.emit("Albümler kaydedilemedi", str(e))

    @Slot(str, result=str)
    def albumOlustur(self, ad):
        ad = ad.strip() or "Yeni Albüm"
        kimlik = hashlib.sha1(f"{ad}{time.time()}".encode()).hexdigest()[:10]
        self._albumler_veri.setdefault("albumler", []).append({"kimlik": kimlik, "ad": ad, "ogeler": [],
                                                               "olusma": time.time()})
        self._albumleri_yaz()
        self._albumleri_kur()
        return "a:" + kimlik

    def _album(self, kimlik):
        k = kimlik[2:] if kimlik.startswith("a:") else kimlik
        for a in self._albumler_veri.get("albumler", []):
            if a["kimlik"] == k:
                return a
        return None

    @Slot(str, str)
    def albumAdi(self, kimlik, ad):
        a = self._album(kimlik)
        if a and ad.strip():
            a["ad"] = ad.strip()
            self._albumleri_yaz()
            self._albumleri_kur()
            if self._secim_kimlik == kimlik:
                self._secim_baslik = a["ad"]
                self.secimBasligiDegisti.emit()

    @Slot(str)
    def albumSil(self, kimlik):
        a = self._album(kimlik)
        if a:
            self._albumler_veri["albumler"].remove(a)
            self._albumleri_yaz()
            self._albumleri_kur()

    @Slot(str, "QStringList", result=int)
    def albumeEkle(self, kimlik, yollar):
        a = self._album(kimlik)
        if not a:
            return 0
        var = set(a["ogeler"])
        yeni = [y for y in yollar if y not in var]
        a["ogeler"] += yeni
        self._albumleri_yaz()
        self._albumleri_kur()
        if self._secim_kimlik == kimlik:
            self._secimi_yenile()
        return len(yeni)

    @Slot(str, "QStringList")
    def albumdenCikar(self, kimlik, yollar):
        a = self._album(kimlik)
        if not a:
            return
        s = set(yollar)
        a["ogeler"] = [y for y in a["ogeler"] if y not in s]
        self._albumleri_yaz()
        self._albumleri_kur()
        if self._secim_kimlik == kimlik:
            self._secimi_yenile()

    @Slot(str, result="QStringList")
    def bulundugu(self, yol):
        return [a["ad"] for a in self._albumler_veri.get("albumler", []) if yol in a.get("ogeler", [])]

    # ── Favoriler ──────────────────────────────────────────────
    @Slot("QStringList", bool)
    def favori(self, yollar, acik):
        for y in yollar:
            if acik:
                self._favoriler.add(y)
            else:
                self._favoriler.discard(y)
        self._albumleri_yaz()
        self.favorilerDegisti.emit()
        self._kitaplik.yol_degisti(yollar)
        self._secim.yol_degisti(yollar)
        self._albumleri_kur()
        if self._secim_kimlik == "favoriler" and not acik:
            self._secimi_yenile()

    @Slot(str, result=bool)
    def favoriMi(self, yol):
        return yol in self._favoriler

    favoriler = Property("QStringList", lambda s: sorted(s._favoriler), notify=favorilerDegisti)

    # ── Seçili görünüm (albüm, arama, anı, Son Silinenler) ─────
    @Slot(str)
    def goster(self, kimlik):
        self._secim_kimlik = kimlik
        self._secimi_yenile()

    def _secimi_yenile(self):
        k = self._secim_kimlik
        baslik, l = "", []
        if k == "silinenler":
            baslik = "Son Silinenler"
            l = self._cop_ogeleri()
        elif k.startswith("ara:"):
            baslik = "“" + k[4:] + "”"
            l = self._ara(k[4:])
        elif k.startswith("dosya:"):
            # Kitaplık klasörleri dışındaki tek bir dosya (ör. başka yere kaydedilmiş ekran görüntüsü)
            y = k[6:]
            baslik = os.path.basename(y)
            uz = os.path.splitext(y)[1].lower()
            if os.path.isfile(y) and (uz in RESIM_UZ or uz in VIDEO_UZ):
                st = os.stat(y)
                meta = {"m": st.st_mtime, "b": st.st_size, "video": uz in VIDEO_UZ}
                if not meta["video"]:
                    meta.update(resim_meta(y))
                l = [self._oge_kur(y, meta)]
        elif k.startswith("ani:"):
            y = int(k[4:])
            simdi = time.localtime()
            l = [o for o in self._ogeler if time.localtime(o["t"]).tm_year == y and not o["ekran"]
                 and abs(time.localtime(o["t"]).tm_yday - simdi.tm_yday) <= 3]
            baslik = f"{simdi.tm_year - y} Yıl Önce Bugün"
        elif k.startswith("a:"):
            a = self._album(k)
            if a:
                baslik = a["ad"]
                s = set(a.get("ogeler", []))
                l = [o for o in self._ogeler if o["yol"] in s]
        else:
            for kimlik, ad, _, suz in self._otomatik():
                if kimlik == k:
                    baslik = ad
                    l = [o for o in self._ogeler if suz(o)]
                    if k == "son":
                        l.sort(key=lambda o: (o["e"], o["yol"]))
        self._secim.ayarla(l)
        if baslik != self._secim_baslik:
            self._secim_baslik = baslik
            self.secimBasligiDegisti.emit()

    secimBasligi = Property(str, lambda s: s._secim_baslik, notify=secimBasligiDegisti)

    # ── Arama ──────────────────────────────────────────────────
    def _ara(self, metin):
        m = metin.strip().lower().replace("İ", "i").replace("I", "ı")
        if not m:
            return []
        terimler = m.split()
        aylar = [a.lower() for a in AYLAR]
        simdi = time.time()

        def uyar(o, t):
            z = time.localtime(o["t"])
            if t in ("video", "videolar", "videom", "film"):
                return o["video"]
            if t in ("fotoğraf", "fotoğraflar", "foto", "resim"):
                return not o["video"]
            if t.startswith("ekran"):
                return o["ekran"]
            if t in ("resmi", "görüntüsü", "görüntüleri", "resimleri", "kaydı", "kayıtları"):
                return o["ekran"] if any(x.startswith("ekran") for x in terimler) else t in o["ad"]
            if t in ("favori", "favoriler", "sevdiklerim"):
                return o["yol"] in self._favoriler
            if t == "selfie":
                return o["selfie"]
            if t in ("panorama", "panoramalar"):
                return o["exif"] and o["h"] > 0 and o["w"] / o["h"] >= 2.4
            if t == "bugün":
                return o["gun"] == time.strftime("%Y-%m-%d")
            if t == "dün":
                return o["gun"] == time.strftime("%Y-%m-%d", time.localtime(simdi - 86400))
            if t in ("düzenlenen", "düzenlenmiş", "düzenlendi"):
                return o["duzenli"]
            if t.isdigit() and len(t) == 4:
                return z.tm_year == int(t)
            if t.isdigit() and len(t) <= 2:
                return z.tm_mday == int(t)
            for i, a in enumerate(aylar):
                if len(t) >= 3 and a.startswith(t):
                    return z.tm_mon == i + 1
            if t in GUNLER_K:
                return z.tm_wday == GUNLER_K.index(t)
            if t in o["ad"] or (o["kamera"] and t in o["kamera"].lower()):
                return True
            for a in self._albumler_veri.get("albumler", []):
                if t in a["ad"].lower() and o["yol"] in a.get("ogeler", []):
                    return True
            return False

        return [o for o in self._ogeler if all(uyar(o, t) for t in terimler)]

    @Slot(str, result="QVariantList")
    def oneriler(self, metin):
        """Arama önerileri: eşleşen aylar, yıllar, albümler ve türler (sonuç sayısıyla)"""
        m = metin.strip().lower()
        if not m:
            return []
        l = []
        for t in [f"{a} {y}" for y in sorted({time.localtime(o["t"]).tm_year for o in self._ogeler}, reverse=True)
                  for a in AYLAR] + [a["ad"] for a in self._albumler_veri.get("albumler", [])] + \
                 ["Ekran Görüntüleri", "Videolar", "Favoriler", "Selfie", "Düzenlenen"]:
            if t.lower().startswith(m) or any(p.startswith(m) for p in t.lower().split()):
                s = len(self._ara(t))
                if s:
                    l.append({"metin": t, "sayi": s})
            if len(l) >= 6:
                break
        return l

    # ── Son Silinenler ─────────────────────────────────────────
    def _cop_ogeleri(self):
        l = []
        simdi = time.time()
        for c in self._cop:
            y = os.path.join(COP, c["dosya"])
            if not os.path.exists(y):
                continue
            uz = os.path.splitext(y)[1].lower()
            k = dict(c.get("meta") or {})
            k.setdefault("m", c["zaman"])
            k["video"] = uz in VIDEO_UZ
            o = self._oge_kur(y, k, cop=c)
            o["cop"] = True
            o["kalan"] = max(0, math.ceil((c["zaman"] + SILME_SURESI - simdi) / 86400))
            l.append(o)
        l.sort(key=lambda o: (o["t"], o["yol"]))
        return l

    def _cop_yaz(self):
        try:
            _yaz_json(COP_DOSYASI, self._cop)
        except OSError as e:
            self.bildirim.emit("Son Silinenler kaydedilemedi", str(e))

    @Slot("QStringList", result=int)
    def sil(self, yollar):
        """Son Silinenler'e taşı (30 gün)"""
        os.makedirs(COP, exist_ok=True)
        n, hata = 0, ""
        for y in yollar:
            if not os.path.exists(y):
                continue
            ad = f"{int(time.time() * 1000)}-{n}-{os.path.basename(y)}"
            try:
                shutil.move(y, os.path.join(COP, ad))
            except OSError as e:
                hata = str(e)
                continue
            self._cop.append({"dosya": ad, "asil": y, "zaman": time.time(), "meta": self._dizin.get(y)})
            n += 1
        self._cop_yaz()
        if hata:
            self.bildirim.emit("Bazı öğeler silinemedi", hata)
        self._tarandi_sonrasi_yenile()
        return n

    def _tarandi_sonrasi_yenile(self):
        self.silinenDegisti.emit()
        self.tara()
        if self._secim_kimlik == "silinenler":
            self._secimi_yenile()

    def _cop_kaydi(self, yol):
        ad = os.path.basename(yol)
        for c in self._cop:
            if c["dosya"] == ad:
                return c
        return None

    @Slot("QStringList", result=int)
    def kurtar(self, yollar):
        n = 0
        for y in yollar:
            c = self._cop_kaydi(y)
            if not c:
                continue
            hedef = c["asil"]
            os.makedirs(os.path.dirname(hedef), exist_ok=True)
            if os.path.exists(hedef):
                kok, uz = os.path.splitext(hedef)
                i = 2
                while os.path.exists(f"{kok} ({i}){uz}"):
                    i += 1
                hedef = f"{kok} ({i}){uz}"
            try:
                shutil.move(y, hedef)
            except OSError as e:
                self.bildirim.emit("Kurtarılamadı", str(e))
                continue
            self._cop.remove(c)
            n += 1
        self._cop_yaz()
        self._tarandi_sonrasi_yenile()
        return n

    @Slot("QStringList")
    def kaliciSil(self, yollar):
        for y in yollar:
            c = self._cop_kaydi(y)
            if not c:
                continue
            self._cop_kalici(c)
        self._cop_yaz()
        self._tarandi_sonrasi_yenile()

    def _cop_kalici(self, c):
        try:
            os.remove(os.path.join(COP, c["dosya"]))
        except OSError:
            pass
        shutil.rmtree(_duzen_dizini(c["asil"]), ignore_errors=True)
        self._favoriler.discard(c["asil"])
        if c in self._cop:
            self._cop.remove(c)

    def _copu_temizle(self, tara=True):
        simdi = time.time()
        eski = [c for c in self._cop if c["zaman"] + SILME_SURESI <= simdi]
        for c in eski:
            self._cop_kalici(c)
        # Kaydı kaybolmuş dosyalar (uygulama silme sırasında kapandıysa) 30 gün kuralına mtime ile girer
        if os.path.isdir(COP):
            bilinen = {c["dosya"] for c in self._cop}
            for f in os.listdir(COP):
                y = os.path.join(COP, f)
                try:
                    if f not in bilinen and os.stat(y).st_mtime + SILME_SURESI <= simdi:
                        os.remove(y)
                except OSError:
                    pass
        if eski:
            self._cop_yaz()
            self._albumleri_yaz()
            if tara:
                self._tarandi_sonrasi_yenile()

    # ── Bilgi ──────────────────────────────────────────────────
    @Slot(str, result="QVariantMap")
    def bilgi(self, yol):
        o = self._yollar.get(yol)
        cop = None
        if o is None:
            for x in self._secim._l:
                if x["yol"] == yol:
                    o = x
            cop = self._cop_kaydi(yol)
        if o is None:
            return {}
        d = {"ad": os.path.basename(cop["asil"] if cop else yol), "tarih": tarih_yazi(o["t"]),
             "gun": GUNLER[time.localtime(o["t"]).tm_wday], "boyut": o.get("b", 0), "w": o["w"], "h": o["h"],
             "video": o["video"], "sure": o["sure"], "duzenli": o["duzenli"], "ekran": o["ekran"],
             "klasor": os.path.dirname(cop["asil"] if cop else yol), "albumler": self.bulundugu(yol),
             "mp": round(o["w"] * o["h"] / 1e6, 1) if o["w"] and o["h"] else 0}
        if not o["video"]:
            d.update(exif_ayrinti(yol))
        return d

    # ── Düzenleme ──────────────────────────────────────────────
    @Slot(result=bool)
    def duzenlemeVar(self):
        return Image is not None and np is not None

    @Slot(str, result="QVariantMap")
    def duzenBaslat(self, yol):
        """Ön izleme için resmi küçültülmüş açar; kayıtlı ayarları döner."""
        self._duzen_yol = yol
        self._duzen_kaynak = None
        self._filtre_kaynak = None
        ayar = _oku_json(os.path.join(_duzen_dizini(yol), "ayar.json"), {}).get("ayar", {})
        self._duzen_ayar = dict(ayar)
        try:
            with Image.open(yol) as im:
                im.draft("RGB", (1600, 1600))
                k = geometri(im, {}, kirp=False)        # EXIF yönü uygulanmış, RGB
            k.thumbnail((1400, 1400), Image.BICUBIC)
            self._duzen_kaynak = k
            f = self._duzen_kaynak.copy()
            f.thumbnail((180, 180), Image.BILINEAR)
            self._filtre_kaynak = f
        except Exception as e:  # noqa: BLE001
            self.bildirim.emit("Fotoğraf düzenlemek için açılamadı", str(e))
            return {}
        return {"ayar": ayar, "otomatik": otomatik_ayar(self._duzen_kaynak),
                "filtreler": [{"kimlik": k, "ad": v["ad"]} for k, v in FILTRELER.items()]}

    @Slot("QVariantMap", bool)
    def onizle(self, ayar, kirpma):
        """Son istek kazanır: kaydırıcı sürüklenirken yalnız en güncel değer işlenir."""
        with self._onizleme_kosul:
            self._onizleme_istek = (dict(ayar), bool(kirpma))
            self._onizleme_kosul.notify()

    def _onizleyici(self):
        while True:
            with self._onizleme_kosul:
                while self._onizleme_istek is None:
                    self._onizleme_kosul.wait()
                ayar, kirpma = self._onizleme_istek
                self._onizleme_istek = None
            k = self._duzen_kaynak
            if k is None:
                continue
            try:
                # ön izleme kaynağı EXIF yönü uygulanmış: exif_transpose bir şey yapmaz
                im = geometri(k, ayar, kirp=not kirpma)
                im = renk(im, ayar)
                img = pil_qimage(im)
            except Exception as e:  # noqa: BLE001
                print("fotograflar: ön izleme hatası:", repr(e))
                continue
            self._onizleme_resmi = img
            self._onizleme_sira += 1
            sira = self._onizleme_sira
            try:
                self._sonuc.emit(lambda s: self.onizlemeHazir.emit(s), sira)
            except RuntimeError:
                return

    def _filtre_resmi(self, filtre):
        k = self._filtre_kaynak
        if k is None:
            return QImage()
        a = dict(self._duzen_ayar)
        a["filtre"] = filtre
        for n in AYAR_ADLARI:
            a[n] = 0
        a["kirp"] = None
        return pil_qimage(renk(geometri(k, a, kirp=False), a))

    @Slot("QVariantMap")
    def filtreTemeli(self, ayar):
        """Filtre şeridi ön izlemeleri hangi döndürme/kırpmayla çizilsin"""
        self._duzen_ayar = dict(ayar)

    @Slot("QVariantMap")
    def kaydet(self, ayar):
        yol = self._duzen_yol
        if not yol:
            return
        ayar = dict(ayar)

        def is_():
            dd = _duzen_dizini(yol)
            os.makedirs(dd, exist_ok=True)
            with Image.open(yol) as im:
                exif = im.getexif()
                bicim = im.format
                im = renk_parcali(geometri(im, ayar), ayar)
            kok = os.path.splitext(os.path.basename(yol))[0]
            png = bicim == "PNG"
            cikti = os.path.join(dd, kok + (".png" if png else ".jpg"))
            for f in os.listdir(dd):             # eski işlenmiş kopya
                if f != "ayar.json":
                    try:
                        os.remove(os.path.join(dd, f))
                    except OSError:
                        pass
            gecici = cikti + ".yeni"
            if png:
                im.save(gecici, "PNG")
            else:
                try:
                    exif[0x0112] = 1
                    im.save(gecici, "JPEG", quality=93, exif=exif.tobytes(), subsampling=0)
                except Exception:  # noqa: BLE001
                    im.save(gecici, "JPEG", quality=93, subsampling=0)
            os.replace(gecici, cikti)
            _yaz_json(os.path.join(dd, "ayar.json"), {"yol": yol, "ayar": ayar, "cikti": cikti, "zaman": time.time()})
            return cikti

        def bitti(cikti):
            if not cikti:
                self.bildirim.emit("Düzenleme kaydedilemedi", "Fotoğraf işlenirken bir sorun oluştu.")
                return
            self._tek_yenile(yol)
            self.kaydedildi.emit(yol)
        self._arkada(is_, bitti)

    @Slot(str)
    def orijinaleDon(self, yol):
        shutil.rmtree(_duzen_dizini(yol), ignore_errors=True)
        self._tek_yenile(yol)
        self.kaydedildi.emit(yol)

    @Slot(str, result=bool)
    def duzenliMi(self, yol):
        o = self._yollar.get(yol)
        return bool(o and o["duzenli"])

    def _tek_yenile(self, yol):
        """Düzenlemeden sonra bir öğeyi (görünen dosya, küçük resim) hemen güncelle"""
        k = self._dizin.get(yol)
        if not k:
            return
        o = self._oge_kur(yol, k)
        for i, x in enumerate(self._ogeler):
            if x["yol"] == yol:
                self._ogeler[i] = o
        self._yollar[yol] = o
        self._kitaplik.ayarla(self._ogeler)
        if self._secim_kimlik:
            self._secimi_yenile()
        self._ozet_hesapla()
        self._albumleri_kur()

    def _arkada(self, is_, geri):
        def calis():
            try:
                v = is_()
            except Exception as e:  # noqa: BLE001
                print("fotograflar: arka plan hatası:", repr(e))
                v = None
            try:
                self._sonuc.emit(geri, v)
            except RuntimeError:
                pass
        threading.Thread(target=calis, daemon=True).start()

    # ── Paylaşma ve diğer ──────────────────────────────────────
    @Slot("QStringList", result="QStringList")
    def gorunenler(self, yollar):
        """Paylaşılacak dosyalar: düzenlenmişse işlenmiş kopya"""
        return [(self._yollar[y]["gorunen"] if y in self._yollar else y) for y in yollar]

    @Slot(str)
    def resmiKopyala(self, yol):
        o = self._yollar.get(yol)
        img = QImage(o["gorunen"] if o else yol)
        if not img.isNull():
            QGuiApplication.clipboard().setImage(img)

    @Slot(str, result=str)
    def adres(self, yol):
        return QUrl.fromLocalFile(yol).toString()


GUNLER_K = [g.lower() for g in GUNLER]
