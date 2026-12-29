"""Dosya işlemleri: Masaüstü ve Dosyalar uygulaması ortak kullanır (QML'de 'Dosya')."""
import errno
import json
import os
import shutil
import stat
import time
import zipfile
from urllib.parse import unquote, quote

from PySide6.QtCore import QObject, Signal, Slot, Property, QFileSystemWatcher, QMimeDatabase, QTimer, QUrl, QMimeData
from PySide6.QtGui import QGuiApplication

from . import araclar
from .araclar import calistir
from .servis import arka, baslat_arka

_mime = QMimeDatabase()
PANO = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-pano.json")
RESIM = ("image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp", "image/svg+xml")


def yol_al(y):
    if hasattr(y, "toLocalFile"):
        return y.toLocalFile()
    y = str(y)
    return unquote(y[7:]) if y.startswith("file://") else y


def benzersiz(dizin, ad):
    kok, uzanti = os.path.splitext(ad)
    if os.path.isdir(os.path.join(dizin, ad)):
        kok, uzanti = ad, ""
    aday, i = ad, 2
    while os.path.lexists(os.path.join(dizin, aday)):
        aday = f"{kok} {i}{uzanti}"
        i += 1
    return os.path.join(dizin, aday)


def boyut_yazi(b):
    for birim in ("bayt", "KB", "MB", "GB", "TB"):
        if b < 1000 or birim == "TB":
            return f"{b:.0f} {birim}" if birim == "bayt" else f"{b:.1f} {birim}".replace(".", ",")
        b /= 1000


# shared-mime-info'da Türkçe açıklaması olmayan yaygın türler ("Plain text document" gibi İngilizce kalmasın)
_TUR_ADLARI = {
    "text/plain": "Düz metin belgesi", "text/markdown": "Markdown belgesi", "text/csv": "CSV tablosu",
    "text/html": "Web sayfası", "application/json": "JSON belgesi", "application/xml": "XML belgesi",
    "application/pdf": "PDF belgesi", "application/zip": "Zip arşivi", "application/x-7z-compressed": "7-Zip arşivi",
    "application/x-compressed-tar": "Tar arşivi (gzip)", "application/x-tar": "Tar arşivi", "application/vnd.rar": "RAR arşivi",
    "application/x-xz-compressed-tar": "Tar arşivi (xz)", "application/gzip": "Gzip arşivi",
    "application/x-desktop": "Uygulama başlatıcısı", "application/x-shellscript": "Kabuk betiği", "text/x-python3": "Python betiği",
    "text/x-python": "Python betiği", "application/x-executable": "Program", "application/x-sharedlib": "Paylaşılan kitaplık",
    "application/vnd.debian.binary-package": "Debian paketi", "application/vnd.flatpak.ref": "Flatpak uygulama bağlantısı",
    "application/x-iso9660-image": "Disk görüntüsü (ISO)", "application/x-raw-disk-image": "Disk görüntüsü",
    "image/png": "PNG resmi", "image/jpeg": "JPEG resmi", "image/gif": "GIF resmi", "image/webp": "WebP resmi",
    "image/svg+xml": "SVG resmi", "image/heif": "HEIF resmi", "image/heic": "HEIC resmi", "image/bmp": "BMP resmi",
    "video/mp4": "MP4 videosu", "video/x-matroska": "MKV videosu", "video/webm": "WebM videosu", "video/quicktime": "QuickTime videosu",
    "audio/mpeg": "MP3 sesi", "audio/flac": "FLAC sesi", "audio/x-wav": "WAV sesi", "audio/ogg": "Ogg sesi", "audio/mp4": "AAC sesi",
    "application/vnd.oasis.opendocument.text": "LibreOffice yazı belgesi", "application/vnd.oasis.opendocument.spreadsheet": "LibreOffice tablosu",
    "application/vnd.oasis.opendocument.presentation": "LibreOffice sunusu",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "Word belgesi",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "Excel tablosu",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation": "PowerPoint sunusu",
    "application/octet-stream": "Belge", "inode/symlink": "Bağlantı",
}
_TR_VAR = None


def _tur_yazi(m):
    """MIME açıklaması: Türkçe çevirisi varsa o, yoksa sözlükten ya da genel türden Türkçe ad."""
    global _TR_VAR
    ad = m.name()
    if ad in _TUR_ADLARI:
        return _TUR_ADLARI[ad]
    if _TR_VAR is None:
        import re
        _TR_VAR = set()
        try:
            with open("/usr/share/mime/packages/freedesktop.org.xml", encoding="utf-8") as f:
                for blok in re.finditer(r'<mime-type type="([^"]+)"(.*?)</mime-type>', f.read(), re.S):
                    if 'xml:lang="tr"' in blok.group(2):
                        _TR_VAR.add(blok.group(1))
        except OSError:
            pass
    if ad in _TR_VAR or not _TR_VAR:
        return m.comment()
    ust = ad.split("/")[0]
    return {"image": "Resim", "video": "Video", "audio": "Ses dosyası", "text": "Metin belgesi", "font": "Yazı tipi"}.get(ust, m.comment())


def ogeyi_oku(yol, ad=None):
    ad = ad or os.path.basename(yol)
    try:
        st = os.stat(yol)
    except OSError:
        st = os.lstat(yol)
    klasor = stat.S_ISDIR(st.st_mode)
    m = _mime.mimeTypeForFile(yol)
    simge = "folder" if klasor else f"{m.iconName()}|{m.genericIconName()}|text-x-generic"
    gorunen = ad
    if not klasor and ad.endswith(".desktop"):
        u = araclar.masaustu_oku(yol)
        if u:
            simge, gorunen = u["simge"], u["ad"]
    ozel = {os.path.expanduser("~/" + k): s for k, s in (
        ("Masaüstü", "user-desktop"), ("Belgeler", "folder-documents"), ("İndirilenler", "folder-download"),
        ("Resimler", "folder-pictures"), ("Müzik", "folder-music"), ("Videolar", "folder-videos"),
        ("Şablonlar", "folder-templates"), ("Genel", "folder-publicshare"))}
    if yol in ozel:
        simge = ozel[yol]
    return {"ad": gorunen, "dosyaAdi": ad, "yol": yol, "klasor": klasor, "boyut": 0 if klasor else st.st_size,
            "boyutYazi": "—" if klasor else boyut_yazi(st.st_size), "tarih": st.st_mtime,
            "tarihYazi": time.strftime("%d.%m.%Y %H:%M", time.localtime(st.st_mtime)),
            "mime": m.name(), "tur": "Klasör" if klasor else _tur_yazi(m), "simge": simge,
            "resim": m.name() in RESIM and st.st_size < 40_000_000, "gizli": ad.startswith("."),
            "etiketler": _etiket_oku(yol)}


def _ses(olay):
    from . import sesler
    sesler.cal(olay)


class _Iptal(Exception):
    pass


def _boyut(y):
    if os.path.islink(y) or not os.path.isdir(y):
        try:
            return os.lstat(y).st_size
        except OSError:
            return 0
    t = 0
    for kok, _, ds in os.walk(y):
        for d in ds:
            try:
                t += os.lstat(os.path.join(kok, d)).st_size
            except OSError:
                pass
    return t


def _izinleri_kopyala(k, h):
    try:                         # FAT bellek, ağ konumu: izin/tarih taşınamayabilir, kopya yine geçerli
        shutil.copystat(k, h)
    except OSError:
        pass


def _dosya_kopyala(k, h, ilerle):
    with open(k, "rb") as fk, open(h, "wb") as fh:
        while True:
            parca = fk.read(1 << 20)
            if not parca:
                break
            fh.write(parca)
            ilerle(len(parca))
    _izinleri_kopyala(k, h)


def _kopyala(k, h, ilerle):
    """Klasör ya da dosyayı ilerleme bildirerek kopyalar (bağlantılar bağlantı olarak)."""
    if os.path.islink(k):
        try:
            os.symlink(os.readlink(k), h)
        except OSError as e:          # bağlantı desteklemeyen disk (FAT): hedefin kendisi kopyalanır
            if e.errno not in (errno.EPERM, errno.ENOTSUP, errno.EOPNOTSUPP) or not os.path.exists(k):
                raise
            _kopyala(os.path.realpath(k), h, ilerle)
    elif os.path.isdir(k):
        os.makedirs(h)
        for g in os.scandir(k):
            _kopyala(g.path, os.path.join(h, g.name), ilerle)
        _izinleri_kopyala(k, h)
    elif stat.S_ISREG(os.stat(k).st_mode):     # soket/FIFO gibi özel dosyalar atlanır
        _dosya_kopyala(k, h, ilerle)


def _sessiz_sil(y):
    try:
        if os.path.isdir(y) and not os.path.islink(y):
            shutil.rmtree(y, ignore_errors=True)
        elif os.path.lexists(y):
            os.remove(y)
    except OSError:
        pass


def _hata_yazi(e):
    ad = f"“{os.path.basename(e.filename)}”: " if getattr(e, "filename", None) else ""
    return ad + {errno.EACCES: "Bu konuma erişim izniniz yok.", errno.EPERM: "Bu işlem için izniniz yok.",
                 errno.ENOSPC: "Hedef diskte yeterli boş alan yok.", errno.EROFS: "Disk yalnızca okunabilir.",
                 errno.ENOENT: "Öğe artık yok.", errno.EEXIST: "Aynı adda bir öğe zaten var.",
                 errno.EFBIG: "Dosya bu disk için çok büyük (FAT32 en çok 4 GB alır).",
                 errno.ENAMETOOLONG: "Ad bu disk için çok uzun.", errno.EIO: "Disk okunurken ya da yazılırken hata oluştu.",
                 errno.EBUSY: "Öğe şu anda kullanımda."}.get(e.errno, e.strerror or "İşlem tamamlanamadı.")


def _sure_yazi(sn):
    sn = int(sn)
    if sn < 5:
        return "neredeyse bitti"
    if sn < 60:
        return f"yaklaşık {sn} sn kaldı"
    if sn < 3600:
        return f"yaklaşık {round(sn / 60)} dk kaldı"
    return f"yaklaşık {sn // 3600} sa {sn % 3600 // 60} dk kaldı"


ETIKET_DOSYA = os.path.expanduser("~/.local/share/angora/etiketler.json")


def _etiket_oku(y):
    try:
        return [e for e in os.getxattr(y, "user.xdg.tags").decode("utf-8", "replace").split(",") if e]
    except (OSError, AttributeError):
        return []


def _etiket_dizini():
    try:
        with open(ETIKET_DOSYA, encoding="utf-8") as f:
            d = json.load(f)
            return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _etiket_yaz(d):
    try:
        os.makedirs(os.path.dirname(ETIKET_DOSYA), exist_ok=True)
        with open(ETIKET_DOSYA + ".yeni", "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False)
        os.replace(ETIKET_DOSYA + ".yeni", ETIKET_DOSYA)
    except OSError:
        pass


SON_DOSYA = os.path.expanduser("~/.local/share/recently-used.xbel")


def _son_oku():
    """recently-used.xbel → [(yol, değiştirilme zamanı)] yeniden eskiye."""
    import xml.etree.ElementTree as ET
    try:
        kok = ET.parse(SON_DOSYA).getroot()
    except (OSError, ET.ParseError):
        return []
    l = []
    for b in kok.iter("bookmark"):
        h = b.get("href", "")
        if h.startswith("file://"):
            l.append((unquote(h[7:]), b.get("visited") or b.get("modified") or ""))
    l.sort(key=lambda x: x[1], reverse=True)
    return l


def son_ekle(yol):
    """Dosyalar'dan açılan dosyayı Son Kullanılanlar'a yazar (GTK uygulamalarıyla ortak dosya)."""
    import xml.etree.ElementTree as ET
    href = "file://" + quote(yol)
    simdi = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    try:
        agac = ET.parse(SON_DOSYA)
        kok = agac.getroot()
    except (OSError, ET.ParseError):
        kok = ET.Element("xbel", {"version": "1.0"})
        agac = ET.ElementTree(kok)
    for b in kok.findall("bookmark"):
        if b.get("href") == href:
            b.set("modified", simdi); b.set("visited", simdi)
            break
    else:
        ET.SubElement(kok, "bookmark", {"href": href, "added": simdi, "modified": simdi, "visited": simdi})
    try:
        agac.write(SON_DOSYA + ".yeni", encoding="utf-8", xml_declaration=True)
        os.replace(SON_DOSYA + ".yeni", SON_DOSYA)
    except OSError:
        pass


def _gvfs_ad(a):
    """smb-share:server=nas,share=belgeler → 'belgeler (nas)'"""
    tur, _, ek = a.partition(":")
    alan = dict(x.split("=", 1) for x in ek.split(",") if "=" in x)
    sunucu = unquote(alan.get("server") or alan.get("host") or "")
    pay = unquote(alan.get("share") or alan.get("prefix", "").strip("/") or "")
    if pay and sunucu:
        return f"{pay} ({sunucu})"
    return sunucu or a


def disk_iletisi(m):
    """udisksctl çıktısı → kullanıcıya gösterilecek ileti. Parola penceresini kapatan kişiye hata gösterilmez (boş)."""
    m = (m or "").strip()
    if "NotAuthorized" in m:
        return ""
    if "DeviceBusy" in m or "is busy" in m:
        return "Diskteki bir dosya ya da klasör kullanımda. Kullanan uygulamayı kapatıp yeniden deneyin."
    return m


class Dosya(QObject):
    degisti = Signal(str)                 # dizin
    islemBitti = Signal(str, bool, str)   # tür, başarı, ileti
    panoDegisti = Signal()
    islemIlerleme = Signal(str, "QVariantMap")   # kimlik, {baslik, oran, ayrinti, bitti}: uzun kopyalama/taşıma
    copaTasinamadi = Signal("QVariantList")      # Çöp Sepeti olmayan konum: kalıcı silme sorulur
    onizlemeHazir = Signal(str, str)              # yol, önizleme resmi (file://…png) ya da ""
    sunucuSonucu = Signal(bool, str, str)         # başarı, ileti ("parola" = kimlik bilgisi gerekli), bağlanan yol

    def __init__(self):
        super().__init__()
        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(self._bekle)
        self._bekleyen = set()
        self._iptal = set()
        self._zaman = araclar.zamanlayici(self, 250, True)
        self._zaman.timeout.connect(self._yay)
        os.makedirs(os.path.dirname(PANO), exist_ok=True)
        self._izci.addPath(os.path.dirname(PANO))

    # Telefonlar ve fotoğraf makineleri (Dosyalar → Aygıtlar, Ayarlar → Ağ/Bluetooth): ilk erişimde oluşur
    def _telefon(self):
        if getattr(self, "_tel", None) is None:
            from .telefon_arka import TelefonArka
            self._tel = TelefonArka(self)
        return self._tel

    telefon = Property(QObject, _telefon, constant=True)

    # NitroDrop (Dosyalar → Paylaş → NitroDrop ile Gönder): yakındaki aygıtlar ve gönderim
    def _drop(self):
        from . import drop_arka
        return drop_arka.ortak(self)

    drop = Property(QObject, _drop, constant=True)

    def _bekle(self, d):
        if d == os.path.dirname(PANO):
            self.panoDegisti.emit()
            return
        self._bekleyen.add(d)
        self._zaman.start()

    def _yay(self):
        for d in self._bekleyen:
            self.degisti.emit(d)
        self._bekleyen.clear()

    # ── Okuma ───────────────────────────────────────────────────
    @Slot(str, bool, str, result="QVariantList")
    def liste(self, dizin, gizli, siralama):
        dizin = yol_al(dizin)
        if dizin not in self._izci.directories() and os.path.isdir(dizin):
            self._izci.addPath(dizin)
        sonuc = []
        try:
            with os.scandir(dizin) as it:
                for g in it:
                    if not gizli and g.name.startswith("."):
                        continue
                    try:
                        sonuc.append(ogeyi_oku(g.path, g.name))
                    except OSError:
                        continue
        except OSError:
            return []
        anahtar = {"ad": lambda o: o["ad"].lower(), "tarih": lambda o: -o["tarih"],
                   "boyut": lambda o: -o["boyut"], "tur": lambda o: (o["tur"], o["ad"].lower())}.get(siralama)
        sonuc.sort(key=anahtar or (lambda o: o["ad"].lower()))
        sonuc.sort(key=lambda o: not o["klasor"])
        return sonuc

    @Slot(str, result="QVariantMap")
    def bilgi(self, yol):
        yol = yol_al(yol)
        try:
            o = ogeyi_oku(yol)
        except OSError:
            return {}
        if o["klasor"]:
            toplam, adet = 0, 0
            for kok, _, dosyalar in os.walk(yol):
                for d in dosyalar:
                    try:
                        toplam += os.lstat(os.path.join(kok, d)).st_size
                        adet += 1
                    except OSError:
                        pass
                if adet > 20000:
                    break
            o["boyutYazi"] = f"{boyut_yazi(toplam)} ({adet} öğe)"
        o["konum"] = os.path.dirname(yol)
        return o

    @Slot(str, str, result="QVariantList")
    def ara(self, dizin, sorgu):
        """Klasör ve alt klasörlerinde ada göre arama (en çok 300 sonuç, ~1,5 sn)."""
        dizin, sorgu = yol_al(dizin), sorgu.strip().lower()
        if not sorgu:
            return []
        sonuc, bitis = [], time.time() + 1.5
        for kok, dizinler, dosyalar in os.walk(dizin):
            dizinler[:] = [d for d in dizinler if not d.startswith(".") and d not in ("node_modules", "__pycache__", "proc", "sys")]
            for ad in dizinler + dosyalar:
                if sorgu in ad.lower():
                    try:
                        sonuc.append(ogeyi_oku(os.path.join(kok, ad), ad))
                    except OSError:
                        pass
            if len(sonuc) >= 300 or time.time() > bitis:
                break
        sonuc.sort(key=lambda o: (not o["ad"].lower().startswith(sorgu), not o["klasor"], o["ad"].lower()))
        return sonuc

    @Slot(str, result=str)
    def bosAlan(self, dizin):
        try:
            return boyut_yazi(shutil.disk_usage(yol_al(dizin)).free) + " kullanılabilir"
        except OSError:
            return ""

    @Slot(str, result=str)
    def ev(self, alt):
        return os.path.join(os.path.expanduser("~"), alt) if alt else os.path.expanduser("~")

    @Slot(str, result=bool)
    def varMi(self, yol):
        return os.path.exists(yol_al(yol))

    @Slot(str, result=bool)
    def klasorMu(self, yol):
        return os.path.isdir(yol_al(yol))

    @Slot(str, result="QVariant")
    def jsonOku(self, yol):
        try:
            with open(yol_al(yol), encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return None

    @Slot(str, result=str)
    def ust(self, yol):
        return os.path.dirname(yol_al(yol).rstrip("/")) or "/"

    @Slot(result="QVariantList")
    def suruculer(self):
        """Takılı ve takılabilir sürücüler (Dosyalar kenar çubuğu)."""
        k, c = calistir(["lsblk", "-J", "-o", "NAME,PATH,LABEL,SIZE,MOUNTPOINT,FSTYPE,RM,TYPE,HOTPLUG"])
        try:
            j = json.loads(c)
        except ValueError:
            return []
        liste = []

        def gez(d):
            for c_ in d.get("children", []) or []:
                gez(c_)
            if d.get("type") != "part" or not d.get("fstype") or d.get("fstype") in ("swap", "crypto_LUKS", "squashfs"):
                return
            mp = d.get("mountpoint") or ""
            if mp in ("/", "/boot", "/boot/efi") or mp.startswith(("/run/live", "/usr/lib/live")):
                return
            liste.append({"ad": d.get("label") or f'{d.get("size")} Birim', "aygit": d["path"], "bagli": mp,
                          "tasinabilir": bool(d.get("rm") or d.get("hotplug"))})
        for d in j.get("blockdevices", []):
            gez(d)
        return liste

    @Slot(str)
    def bagla(self, aygit):               # süre uzun: dahili diskte parola penceresi beklenir
        arka(lambda: calistir(["udisksctl", "mount", "-b", aygit], zaman=300),
             lambda r: self.islemBitti.emit("bagla", r[0] == 0, disk_iletisi(r[1])))

    @Slot(str)
    def cikar(self, aygit):
        arka(lambda: calistir(["udisksctl", "unmount", "-b", aygit], zaman=300),
             lambda r: self.islemBitti.emit("cikar", r[0] == 0, disk_iletisi(r[1])))

    # ── Açma ────────────────────────────────────────────────────
    @Slot(str)
    def ac(self, yol):
        yol = yol_al(yol)
        if yol.endswith(".desktop") and os.path.isfile(yol):
            baslat_arka(["gio", "launch", yol])
        else:
            baslat_arka(["gio", "open", yol])
            if os.path.isfile(yol):
                son_ekle(yol)

    @Slot(str, result="QVariantList")
    def birlikteAc(self, yol):
        mime = _mime.mimeTypeForFile(yol_al(yol))
        adaylar = {mime.name(), *mime.parentMimeTypes(), *mime.allAncestors()}
        return [{"id": u["id"], "ad": u["ad"], "simge": u["simge"]}
                for u in araclar.uygulamalar(gizlileri_de=True) if adaylar & set(u.get("mime", []))]

    @Slot(str, str)
    def uygulamaylaAc(self, uygulama, yol):
        for u in araclar.uygulamalar(gizlileri_de=True):
            if u["id"] == uygulama:
                baslat_arka(["gio", "launch", u["yol"], yol_al(yol)])
                return

    @Slot(str)
    def terminaldeAc(self, dizin):
        dizin = yol_al(dizin)
        for t in (["kgx", "--working-directory", dizin], ["gnome-console", "--working-directory", dizin],
                  ["foot", "-D", dizin]):
            if shutil.which(t[0]):
                baslat_arka(t)
                return

    # ── Oluşturma / değiştirme ─────────────────────────────────
    @Slot(str, result=str)
    def yeniKlasor(self, dizin):
        y = benzersiz(yol_al(dizin), "Adsız Klasör")
        try:
            os.makedirs(y)
        except OSError as e:
            self.islemBitti.emit("klasor", False, _hata_yazi(e))
            return ""
        return y

    @Slot(str, str, result=str)
    def yeniBelge(self, dizin, sablon):
        dizin = yol_al(dizin)
        try:
            if sablon and os.path.isfile(sablon):
                y = benzersiz(dizin, os.path.basename(sablon))
                shutil.copy2(sablon, y)
            else:
                y = benzersiz(dizin, "Yeni Metin Belgesi.txt")
                open(y, "w").close()
        except OSError as e:
            self.islemBitti.emit("belge", False, _hata_yazi(e))
            return ""
        return y

    @Slot(result="QVariantList")
    def sablonlar(self):
        d = os.path.expanduser("~/Şablonlar")
        if not os.path.isdir(d):
            return []
        return [{"ad": os.path.splitext(f)[0], "yol": os.path.join(d, f),
                 "simge": ogeyi_oku(os.path.join(d, f))["simge"]} for f in sorted(os.listdir(d)) if not f.startswith(".")]

    @Slot(str, str, result=str)
    def yenidenAdlandir(self, yol, yeni):
        yol = yol_al(yol)
        yeni = yeni.strip().replace("/", "-")
        # Uzantı yazılmadıysa eskisi korunur ("Rapor" → "Rapor.docx"); uzantısız ofis belgesi zip arşivi sanılır
        eski_uz = os.path.splitext(os.path.basename(yol))[1]
        if yeni and eski_uz and not os.path.isdir(yol) and not os.path.splitext(yeni)[1]:
            yeni += eski_uz
        if not yeni or yeni == os.path.basename(yol):
            return yol
        hedef = os.path.join(os.path.dirname(yol), yeni)
        if os.path.lexists(hedef):
            self.islemBitti.emit("ad", False, f"“{yeni}” adı zaten kullanılıyor.")
            return yol
        try:
            os.rename(yol, hedef)
        except OSError as e:
            self.islemBitti.emit("ad", False, e.strerror or str(e))
            return yol
        return hedef

    @Slot("QVariantList")
    def copeTasi(self, yollar):
        yollar = [yol_al(y) for y in yollar]
        def bitti(r):
            if r[0] == 0:
                _ses("cope-tasi")
                self.islemBitti.emit("cop", True, "")
                return
            kalan = [y for y in yollar if os.path.lexists(y)]
            if kalan:      # Çöp Sepeti olmayan disk (FAT bellek, ağ konumu): macOS gibi "hemen silinsin mi?" sorulur
                self.copaTasinamadi.emit(kalan)
            self.islemBitti.emit("cop", False, "Bazı öğeler Çöp Sepeti'ne taşınamadı." if kalan else "")
        arka(lambda: calistir(["gio", "trash", *yollar], zaman=120), bitti)

    @Slot("QVariantList")
    def kaliciSil(self, yollar):
        def is_():
            for y in map(yol_al, yollar):
                try:
                    if os.path.isdir(y) and not os.path.islink(y):
                        shutil.rmtree(y)
                    else:
                        os.remove(y)
                except OSError as e:
                    return _hata_yazi(e)
            return ""
        arka(is_, lambda h: self.islemBitti.emit("sil", h == "", h if h is not None else "Silinemedi."))

    @Slot()
    def copuBosalt(self):
        arka(lambda: calistir(["gio", "trash", "--empty"], zaman=300),
             lambda r: (self.islemBitti.emit("copbosalt", r[0] == 0, ""), r[0] == 0 and _ses("cop")))

    @Slot("QVariantList")
    def copuGeriYukle(self, yollar):
        """Çöpteki öğeyi eski yerine taşır (trashinfo okunur)."""
        cop = os.path.expanduser("~/.local/share/Trash")
        for y in map(yol_al, yollar):
            info = os.path.join(cop, "info", os.path.basename(y) + ".trashinfo")
            try:
                for s in open(info):
                    if s.startswith("Path="):
                        hedef = unquote(s[5:].strip())
                        os.makedirs(os.path.dirname(hedef), exist_ok=True)
                        shutil.move(y, benzersiz(os.path.dirname(hedef), os.path.basename(hedef)))
                        os.remove(info)
            except OSError as e:
                self.islemBitti.emit("geri", False, str(e))

    @Slot(result=bool)
    def copBosMu(self):
        d = os.path.expanduser("~/.local/share/Trash/files")
        return not (os.path.isdir(d) and os.listdir(d))

    # ── Pano: kes / kopyala / yapıştır ─────────────────────────
    @Slot("QVariantList", bool)
    def panoya(self, yollar, kes):
        yollar = [yol_al(y) for y in yollar]
        with open(PANO, "w") as f:
            json.dump({"yollar": yollar, "kes": kes}, f)
        try:
            md = QMimeData()
            md.setUrls([QUrl.fromLocalFile(y) for y in yollar])
            md.setData("x-special/gnome-copied-files",
                       ("cut" if kes else "copy").encode() + b"".join(b"\n" + QUrl.fromLocalFile(y).toEncoded() for y in yollar))
            QGuiApplication.clipboard().setMimeData(md)
        except Exception:
            pass
        self.panoDegisti.emit()

    @Slot(result=bool)
    def panoDolu(self):
        try:
            return bool(json.load(open(PANO)).get("yollar"))
        except (OSError, ValueError):
            return False

    @Slot(str)
    def yapistir(self, dizin):
        try:
            p = json.load(open(PANO))
        except (OSError, ValueError):
            return
        self.tasi(p.get("yollar", []), dizin, not p.get("kes"))
        if p.get("kes"):
            os.remove(PANO)
            self.panoDegisti.emit()

    @Slot("QVariantList", str, bool)
    def tasi(self, yollar, dizin, kopya):
        """Sürükle-bırak ve yapıştır: kopyalar ya da taşır; ad çakışırsa 'ad 2' yapar.
        Uzun süren işlerde islemIlerleme yayılır (Dosyalar'daki ilerleme penceresi) ve iptal edilebilir;
        hatalar Türkçe iletiyle islemBitti'ye gider (sessizce yutulmaz)."""
        dizin = yol_al(dizin)
        yollar = [yol_al(y) for y in yollar]
        kimlik = f"{'kopya' if kopya else 'tasi'}-{time.monotonic_ns()}"
        hedef_ad = os.path.basename(dizin.rstrip("/")) or dizin

        def is_():
            bas = time.monotonic()
            if not os.path.isdir(dizin):
                return "Hedef klasör bulunamadı."
            isler = []
            for y in yollar:
                if not os.path.lexists(y):
                    continue
                if os.path.dirname(y.rstrip("/")) == dizin.rstrip("/") and not kopya:
                    continue
                if (dizin + "/").startswith(y.rstrip("/") + "/"):
                    return "Bir klasör kendi içine taşınamaz."
                hedef = benzersiz(dizin, os.path.basename(y.rstrip("/")))
                if not kopya:
                    try:                       # aynı diskte taşıma anlıktır
                        os.rename(y, hedef)
                        continue
                    except OSError as e:
                        if e.errno != errno.EXDEV:
                            return _hata_yazi(e)
                isler.append((y, hedef))
            if not isler:
                return ""
            toplam = max(1, sum(_boyut(y) for y, _ in isler))
            durum = {"yapilan": 0, "son": 0.0, "goster": False, "yarim": None}
            ilk = os.path.basename(isler[0][0].rstrip("/"))
            baslik = (f"“{ilk}”" if len(isler) == 1 else f"{len(isler)} öğe") + \
                (" kopyalanıyor" if kopya else " taşınıyor") + f" → {hedef_ad}"

            def ilerle(n):
                if kimlik in self._iptal:
                    raise _Iptal()
                durum["yapilan"] += n
                t = time.monotonic()
                if t - durum["son"] > 0.2 and t - bas > 0.6:     # yalnız uzun işlerde pencere açılır
                    durum["son"], durum["goster"] = t, True
                    hiz = durum["yapilan"] / max(0.001, t - bas)
                    kalan = (toplam - durum["yapilan"]) / hiz if hiz > 0 else -1
                    self.islemIlerleme.emit(kimlik, {
                        "baslik": baslik, "oran": min(1.0, durum["yapilan"] / toplam), "bitti": False,
                        "ayrinti": f"{boyut_yazi(durum['yapilan'])} / {boyut_yazi(toplam)}"
                                   + (f" · {_sure_yazi(kalan)}" if kalan >= 0 else "")})
            ileti = ""
            try:
                for y, hedef in isler:
                    durum["yarim"] = hedef
                    _kopyala(y, hedef, ilerle)
                    durum["yarim"] = None
                    if not kopya:
                        if os.path.isdir(y) and not os.path.islink(y):
                            shutil.rmtree(y)
                        else:
                            os.remove(y)
            except _Iptal:
                pass
            except OSError as e:
                ileti = _hata_yazi(e)
            finally:
                if durum["yarim"]:
                    _sessiz_sil(durum["yarim"])        # yarım kalan kopya bırakılmaz
                self._iptal.discard(kimlik)
                if durum["goster"]:
                    self.islemIlerleme.emit(kimlik, {"bitti": True})
            if durum["goster"] and not ileti and durum["yarim"] is None:
                _ses("tamam")          # uzun kopyalama bitti (kısa işlerde ses yok)
            return ileti
        arka(is_, lambda h: self.islemBitti.emit("kopya" if kopya else "tasi", h == "",
                                                 h if h is not None else "Dosyalar kopyalanırken beklenmeyen bir sorun oluştu."))

    @Slot("QVariantList", str)
    def kisayolOlustur(self, yollar, dizin):
        """Masaüstüne Kısayol Ekle: kopya değil, özgün öğeye bağlantı (macOS'taki takma ad)."""
        dizin = yol_al(dizin)
        try:
            os.makedirs(dizin, exist_ok=True)
            for y in map(yol_al, yollar):
                os.symlink(y, benzersiz(dizin, os.path.basename(y.rstrip("/"))))
        except OSError as e:
            self.islemBitti.emit("kisayol", False, _hata_yazi(e))

    @Slot(str)
    def islemIptal(self, kimlik):
        self._iptal.add(kimlik)

    @Slot("QVariantList", str)
    def sikistir(self, yollar, dizin):
        yollar = [yol_al(y) for y in yollar]
        dizin = yol_al(dizin)

        def is_():
            ad = (os.path.basename(yollar[0]) if len(yollar) == 1 else "Arşiv") + ".zip"
            hedef = benzersiz(dizin, ad)
            try:
                with zipfile.ZipFile(hedef, "w", zipfile.ZIP_DEFLATED) as z:
                    for y in yollar:
                        kok = os.path.dirname(y)
                        if os.path.isdir(y):
                            for a, _, ds in os.walk(y):
                                for d in ds:
                                    tam = os.path.join(a, d)
                                    z.write(tam, os.path.relpath(tam, kok))
                        else:
                            z.write(y, os.path.basename(y))
            except OSError as e:
                _sessiz_sil(hedef)
                return False, _hata_yazi(e)
            return True, hedef
        arka(is_, lambda r: self.islemBitti.emit("zip", bool(r and r[0]), (r[1] if r else "Arşiv oluşturulamadı.")))

    # ── Etiketler (Finder renk etiketleri) ─────────────────────
    # Dosyanın kendisinde user.xdg.tags (freedesktop) olarak durur; diğer dosya yöneticileri de okur.
    # Kenar çubuğundan etikete göre listeleme için ~/.local/share/angora/etiketler.json dizini tutulur.
    @Slot("QVariantList", str, bool)
    def etiketle(self, yollar, etiket, ekle):
        dizin = _etiket_dizini()
        for y in map(yol_al, yollar):
            ets = [e for e in _etiket_oku(y) if e != etiket]
            if ekle:
                ets.append(etiket)
            try:
                if ets:
                    os.setxattr(y, "user.xdg.tags", ",".join(ets).encode())
                else:
                    try:
                        os.removexattr(y, "user.xdg.tags")
                    except OSError:
                        pass
            except OSError:
                self.islemBitti.emit("etiket", False, "Bu konumdaki dosyalara etiket eklenemiyor (disk biçimi desteklemiyor).")
                return
            if ets:
                dizin[y] = ets
            else:
                dizin.pop(y, None)
        _etiket_yaz(dizin)
        for d in {os.path.dirname(yol_al(y)) for y in yollar}:
            self.degisti.emit(d)

    @Slot(str, result="QVariantList")
    def etiketliler(self, etiket):
        dizin, sonuc, degisti = _etiket_dizini(), [], False
        for y in list(dizin):
            gercek = _etiket_oku(y) if os.path.lexists(y) else []
            if not gercek:
                dizin.pop(y)
                degisti = True
                continue
            if gercek != dizin[y]:
                dizin[y] = gercek
                degisti = True
            if etiket in gercek:
                try:
                    sonuc.append(ogeyi_oku(y))
                except OSError:
                    pass
        if degisti:
            _etiket_yaz(dizin)
        sonuc.sort(key=lambda o: o["ad"].lower())
        return sonuc

    # ── Son Kullanılanlar (freedesktop recently-used.xbel; GTK/Firefox/LibreOffice de yazar) ──
    @Slot(result="QVariantList")
    def sonKullanilanlar(self):
        sonuc = []
        for y, _ in _son_oku()[:150]:
            if os.path.isfile(y):
                try:
                    sonuc.append(ogeyi_oku(y))
                except OSError:
                    pass
        return sonuc[:80]

    # ── Hızlı Bakış: metin önizlemesi ──────────────────────────
    @Slot(str, result=str)
    def metinOnizleme(self, yol):
        yol = yol_al(yol)
        try:
            with open(yol, "rb") as f:
                ham = f.read(48_000)
        except OSError:
            return ""
        if b"\0" in ham[:4000]:
            return ""
        return ham.decode("utf-8", errors="replace")

    # Hızlı Bakış: PDF'nin ilk sayfası (pdftoppm) ve videonun bir karesi (ffmpegthumbnailer) → önbellekte PNG
    @Slot(str)
    def onizlemeIste(self, yol):
        yol = yol_al(yol)
        import hashlib
        try:
            st = os.stat(yol)
        except OSError:
            self.onizlemeHazir.emit(yol, "")
            return
        dizin = os.path.expanduser("~/.cache/angora/onizleme")
        cikti = os.path.join(dizin, hashlib.sha1(f"{yol}:{st.st_mtime}".encode()).hexdigest() + ".png")
        if os.path.exists(cikti):
            self.onizlemeHazir.emit(yol, QUrl.fromLocalFile(cikti).toString())
            return
        mime = _mime.mimeTypeForFile(yol).name()

        def is_():
            os.makedirs(dizin, exist_ok=True)
            if mime == "application/pdf" and shutil.which("pdftoppm"):
                calistir(["pdftoppm", "-png", "-f", "1", "-l", "1", "-scale-to", "1400", "-singlefile", yol, cikti[:-4]], zaman=20)
            elif mime.startswith("video/") and shutil.which("ffmpegthumbnailer"):
                calistir(["ffmpegthumbnailer", "-s", "1280", "-i", yol, "-o", cikti], zaman=20)
            return QUrl.fromLocalFile(cikti).toString() if os.path.exists(cikti) else ""
        arka(is_, lambda u: self.onizlemeHazir.emit(yol, u or ""))

    # ── Ağ konumları: Sunucuya Bağlan (smb://, sftp://, ftp://, dav://) ─────
    @Slot(result="QVariantList")
    def agKonumlari(self):
        kok = f"/run/user/{os.getuid()}/gvfs"
        try:
            adlar = sorted(os.listdir(kok))
        except OSError:
            return []
        return [{"ad": _gvfs_ad(a), "yol": os.path.join(kok, a)} for a in adlar
                if not a.startswith(("mtp:", "gphoto2:", "afc:"))]   # telefonlar Aygıtlar'da

    @Slot(str, str, str)
    def sunucuyaBaglan(self, adres, kullanici, parola):
        adres = adres.strip()
        if "://" not in adres:
            adres = "smb://" + adres.lstrip("/\\").replace("\\", "/")
        kok = f"/run/user/{os.getuid()}/gvfs"
        once = set(os.listdir(kok)) if os.path.isdir(kok) else set()
        girdi = (f"{kullanici}\n\n{parola}\n" if adres.startswith("smb") else f"{kullanici}\n{parola}\n") if (kullanici or parola) else ""

        def is_():
            import subprocess
            try:
                r = subprocess.run(["gio", "mount", adres], input=girdi, capture_output=True, text=True, timeout=40)
            except (OSError, subprocess.TimeoutExpired):
                return False, "Sunucu yanıt vermedi.", ""
            yeni = sorted((set(os.listdir(kok)) if os.path.isdir(kok) else set()) - once)
            if r.returncode != 0 and not yeni:
                c = (r.stderr or r.stdout).lower()
                if "already mounted" in c:
                    return True, "", ""
                if "password" in c or "parola" in c or "denied" in c or "logon" in c:
                    return False, "parola", ""
                if "resolve" in c or "not found" in c or "no route" in c or "refused" in c:
                    return False, "Sunucu bulunamadı. Adresi ve ağ bağlantınızı kontrol edin.", ""
                return False, "Sunucuya bağlanılamadı.", ""
            return True, "", os.path.join(kok, yeni[0]) if yeni else ""
        arka(is_, lambda r: self.sunucuSonucu.emit(bool(r and r[0]), r[1] if r else "Sunucuya bağlanılamadı.", r[2] if r else ""))

    @Slot(str)
    def agKonumunuAyir(self, yol):
        arka(lambda: calistir(["gio", "mount", "-u", QUrl.fromLocalFile(yol_al(yol)).toString()], zaman=20),
             lambda r: (self.islemBitti.emit("cikar", r[0] == 0, "" if r[0] == 0 else "Ağ konumu ayrılamadı; içindeki bir dosya açık olabilir."),
                        r[0] == 0 and _ses("cikarildi")))

    @Slot(str)
    def arsiviAc(self, yol):
        yol = yol_al(yol)
        baslat_arka(["file-roller", "--extract-here", yol])

    @Slot(str, result=str)
    def adresYazisi(self, yol):
        yol = yol_al(yol)
        ev = os.path.expanduser("~")
        return "Ev" + yol[len(ev):] if yol.startswith(ev) else yol

    @Slot(str, result=str)
    def url(self, yol):
        return "file://" + quote(yol_al(yol))
