"""Ekran Alıntısı arka ucu (QML'e 'Ekran' adıyla açılır): Windows'taki Ekran Alıntısı Aracı (Win+Shift+S) gibi.

Akış: kısayol → tüm ekranların görüntüsü hemen alınır (KWin org.kde.KWin.ScreenShot2, "dondurulmuş" kare)
→ seçim katmanı bu kareyi gösterir → seçilen alan aynı kareden piksel piksel kesilir → panoya (image/png)
kopyalanır, ~/Resimler/Ekran Görüntüleri'ne kaydedilir, bildirim (Düzenle / Klasörü Aç) gösterilir.
Video: seçilen alan ekran_kayit.py alt süreciyle (xdg-desktop-portal ScreenCast → PipeWire → GStreamer) kaydedilir.

KWin bu arayüzü yalnız yetkili istemcilere açar; Angora oturumu kwin_wayland'ı
KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 ile başlatır (angora-session)."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time

from PySide6.QtCore import (Qt, QObject, Signal, Slot, Property, QTimer, QRect, QRectF, QPointF, QProcess,
                            QMimeData, QUrl, ClassInfo, QByteArray, QSize)
from PySide6.QtGui import (QImage, QPainter, QPainterPath, QColor, QPen, QPolygonF, QGuiApplication, QFont,
                           QBrush, QFontMetricsF)
from PySide6.QtQuick import QQuickImageProvider
from PySide6.QtDBus import QDBusConnection, QDBusInterface

from .araclar import calistir, AYAR_DIZINI

AYAR = os.path.join(AYAR_DIZINI, "ekran.json")
KWIN_SS = ("org.kde.KWin.ScreenShot2", "/org/kde/KWin/ScreenShot2", "org.kde.KWin.ScreenShot2")
DEKLANSOR = "/usr/share/angora/sesler/ekran-resmi.oga"
TEST_RESMI = os.environ.get("ANGORA_EKRAN_TEST", "")      # geliştirici: KWin yerine bu PNG "ekran" olur
BOSTA_SURE = 60_000                                       # boşta kalınca kapanma (ms); --arka ile kalıcı

PENCERE_BETIGI = r"""
var l = [], s = workspace.stackingOrder, gecerli = workspace.currentDesktop;
for (var i = 0; i < s.length; i++) {
  var w = s[i];
  if (!w || w.deleted || w.minimized || w.hidden || w.pid === %d) continue;
  if (!(w.normalWindow || w.dialog || w.utility)) continue;
  var burada = w.onAllDesktops;
  for (var j = 0; !burada && j < w.desktops.length; j++) burada = w.desktops[j].id === gecerli.id;
  if (!burada) continue;
  var g = w.frameGeometry;
  l.push({ id: w.internalId.toString(), ad: String(w.caption || ""), sinif: String(w.resourceClass || ""),
           x: g.x, y: g.y, en: g.width, boy: g.height });
}
callDBus("org.angoraos.Uygulama.ekran", "/Ekran", "org.angoraos.Ekran", "Pencereler", JSON.stringify(l));
"""


def kullanici_dizini(tur, yedek, alt):
    """xdg-user-dir PICTURES → ~/Resimler/<alt> (yoksa oluşturur)."""
    dizin = ""
    if shutil.which("xdg-user-dir"):
        dizin = calistir(["xdg-user-dir", tur], zaman=3)[1].strip()
    if not dizin or os.path.realpath(dizin) == os.path.realpath(os.path.expanduser("~")):
        dizin = os.path.expanduser("~/" + yedek)
    yol = os.path.join(dizin, alt)
    os.makedirs(yol, exist_ok=True)
    return yol


def yeni_ad(dizin, onek, uzanti):
    ad = time.strftime(onek + " %Y-%m-%d %H.%M.%S")
    yol, i = os.path.join(dizin, ad + uzanti), 2
    while os.path.exists(yol):
        yol, i = os.path.join(dizin, f"{ad} ({i}){uzanti}"), i + 1
    return yol


def kwin_yakala(yontem, *bas, secenek=None):
    """KWin ScreenShot2 çağrısı: sonuç pipe'a ham resim (QImage::Format) olarak yazılır → QImage.
    İmzalar (KWin 6.3 org.kde.KWin.ScreenShot2.xml, sürüm 4):
      CaptureWorkspace(a{sv} options, h pipe) → a{sv}
      CaptureActiveWindow(a{sv} options, h pipe) → a{sv}
      CaptureWindow(s handle, a{sv} options, h pipe) → a{sv}
    Sonuç: type="raw", width/height/stride/format (u), scale (d)."""
    if TEST_RESMI:
        r = QImage(TEST_RESMI)
        return r.convertToFormat(QImage.Format_ARGB32_Premultiplied), 1.0
    import dbus
    bag = dbus.SessionBus()
    nesne = bag.get_object(KWIN_SS[0], KWIN_SS[1], introspect=False)
    oku, yaz = os.pipe()
    ufd = dbus.types.UnixFd(yaz)          # kopyalar; kendi ucumuzu hemen kapatırız
    os.close(yaz)
    try:
        sec = dbus.Dictionary({k: dbus.Boolean(v) for k, v in (secenek or {}).items()}, signature="sv")
        sonuc = getattr(nesne, yontem)(*bas, sec, ufd, dbus_interface=KWIN_SS[2], timeout=15)
    except Exception:
        os.close(oku)
        raise
    finally:
        try:
            os.close(ufd.take())          # yazma ucunun son kopyası kapanmazsa EOF gelmez
        except (ValueError, OSError):
            pass
    with os.fdopen(oku, "rb") as f:
        veri = f.read()
    en, boy, satir = int(sonuc["width"]), int(sonuc["height"]), int(sonuc["stride"])
    bicim = QImage.Format(int(sonuc["format"]))
    if len(veri) < satir * boy:
        raise OSError(f"eksik resim verisi ({len(veri)} / {satir * boy})")
    r = QImage(veri, en, boy, satir, bicim).copy()
    return r, float(sonuc.get("scale", 1.0) or 1.0)


class _Saglayici(QQuickImageProvider):
    """image://ekran/<sıra> → dondurulmuş kare; image://ekran/dosya/<sıra> → düzenlenen dosya."""
    def __init__(self, arka):
        super().__init__(QQuickImageProvider.Image)
        self._a = arka

    def requestImage(self, kimlik, boyut, istenen):
        r = self._a._duzen_resmi if kimlik.startswith("dosya/") else self._a._kare
        if r is None or r.isNull():
            r = QImage(1, 1, QImage.Format_ARGB32_Premultiplied)
            r.fill(0)
        if istenen.width() > 0 and istenen.height() > 0 and (istenen.width() < r.width()):
            r = r.scaled(istenen, Qt.KeepAspectRatio, Qt.SmoothTransformation)
        try:
            boyut.setWidth(r.width())
            boyut.setHeight(r.height())
        except AttributeError:
            pass
        return r


@ClassInfo({"D-Bus Interface": "org.angoraos.Ekran"})
class _EkranDbus(QObject):
    """KWin betiği pencere listesini buraya yollar."""
    geldi = Signal(str)

    @Slot(str)
    def Pencereler(self, veri):
        self.geldi.emit(veri)


class EkranArka(QObject):
    hazir = Signal(str)                    # dondurulmuş kare hazır: kip ("foto"/"video")
    hata = Signal(str)
    kaydedildi = Signal(str)               # ekran görüntüsü dosyası
    duzenleIstendi = Signal(str)
    pencerelerDegisti = Signal()
    ekranDegisti = Signal()
    ayarDegisti = Signal()
    kayitDegisti = Signal()
    kareDegisti = Signal()
    _sonuc = Signal(object, object)

    def __init__(self, motor=None, kalici=False):
        super().__init__()
        self._sonuc.connect(lambda geri, deger: geri(deger))
        self._kare = None                  # QImage, tüm masaüstü (fiziksel piksel)
        self._sira = 0
        self._olcek = 1.0
        self._kok = QRect(0, 0, 1, 1)      # tüm ekranların birleşimi (mantıksal)
        self._pencereler = []
        self._duzen_resmi = None
        self._duzen_sira = 0
        self._kalici = kalici
        self._arayuz = False
        self._bildirim_sayisi = 0
        self._pano_bizde = False
        self._ayar = {"mik": False, "sistem": True}
        try:
            with open(AYAR, encoding="utf-8") as f:
                self._ayar.update(json.load(f))
        except (OSError, ValueError):
            pass
        # Video kaydı
        self._kayit = None                 # QProcess
        self._kayit_durum = ""             # "", hazirlaniyor, izin, hazir, kayit, duraklatildi, bitiyor
        self._kayit_bilgi = {}
        self._kayit_sure = 0.0
        self._kayit_bas = 0.0
        self._kayit_yol = ""
        self._kayit_kucuk = ""
        self._kayit_iptal = False

        # Düzenleyici kapanınca uygulama kendiliğinden kapanmasın: bildirim/pano/kayıt bitene kadar boşta sayacı karar verir
        QGuiApplication.setQuitOnLastWindowClosed(False)
        self._bosta = QTimer(self)
        self._bosta.setSingleShot(True)
        self._bosta.setInterval(BOSTA_SURE)
        self._bosta.timeout.connect(self._bosta_kapan)

        if motor is not None:
            motor.addImageProvider("ekran", _Saglayici(self))
        self._dbus = _EkranDbus()
        self._dbus.geldi.connect(self._pencereler_geldi)
        bag = QDBusConnection.sessionBus()
        if bag.isConnected():
            bag.registerObject("/Ekran", self._dbus, QDBusConnection.ExportAllSlots)
        QGuiApplication.clipboard().dataChanged.connect(self._pano_degisti)
        self._ekranlari_oku()
        uyg = QGuiApplication.instance()
        if uyg:
            uyg.screenAdded.connect(lambda *_: self._ekranlari_oku())
            uyg.screenRemoved.connect(lambda *_: self._ekranlari_oku())
        self._bosta_denetle()

    # ── Yardımcılar ───────────────────────────────────────────
    def _arka(self, is_, geri=None, hata=None):
        def calis():
            try:
                v = is_()
            except Exception as e:  # noqa: BLE001
                print("angora-ekran:", repr(e), file=sys.stderr)
                if hata:
                    self._sonuc.emit(hata, str(e))
                return
            if geri:
                self._sonuc.emit(geri, v)
        threading.Thread(target=calis, daemon=True).start()

    def _ekranlari_oku(self):
        k = QRect()
        for e in QGuiApplication.screens():
            k = k.united(e.geometry())
        self._kok = k if not k.isEmpty() else QRect(0, 0, 1920, 1080)
        self.ekranDegisti.emit()

    def _ayar_yaz(self):
        try:
            os.makedirs(AYAR_DIZINI, exist_ok=True)
            with open(AYAR, "w", encoding="utf-8") as f:
                json.dump(self._ayar, f, ensure_ascii=False)
        except OSError:
            pass

    # ── Özellikler ────────────────────────────────────────────
    sira = Property(int, lambda s: s._sira, notify=kareDegisti)
    olcek = Property(float, lambda s: s._olcek, notify=kareDegisti)
    kokX = Property(int, lambda s: s._kok.x(), notify=ekranDegisti)
    kokY = Property(int, lambda s: s._kok.y(), notify=ekranDegisti)
    kokEn = Property(int, lambda s: s._kok.width(), notify=ekranDegisti)
    kokBoy = Property(int, lambda s: s._kok.height(), notify=ekranDegisti)
    pencereler = Property("QVariantList", lambda s: s._pencereler, notify=pencerelerDegisti)
    ayar = Property("QVariantMap", lambda s: s._ayar, notify=ayarDegisti)
    kayitDurum = Property(str, lambda s: s._kayit_durum, notify=kayitDegisti)
    kayitBilgi = Property("QVariantMap", lambda s: s._kayit_bilgi, notify=kayitDegisti)

    def _kayit_suresi(self):
        if self._kayit_durum == "kayit":
            return self._kayit_sure + (time.monotonic() - self._kayit_bas)
        return self._kayit_sure

    @Slot(result=float)
    def kayitSuresi(self):
        return self._kayit_suresi()

    @Slot(str, "QVariant")
    def ayarla(self, anahtar, deger):
        self._ayar[anahtar] = deger
        self._ayar_yaz()
        self.ayarDegisti.emit()

    def _arayuz_ayarla(self, acik):
        self._arayuz = bool(acik)
        self._bosta_denetle()

    arayuzAcik = Property(bool, lambda s: s._arayuz, _arayuz_ayarla)

    # ── Boşta kapanma ─────────────────────────────────────────
    def _mesgul(self):
        return (self._arayuz or self._kayit is not None or self._bildirim_sayisi > 0 or self._pano_bizde)

    def _bosta_denetle(self):
        if self._kalici or self._mesgul():
            self._bosta.stop()
        elif not self._bosta.isActive():
            self._bosta.start()

    def _bosta_kapan(self):
        if not self._kalici and not self._mesgul():
            QGuiApplication.quit()

    @Slot()
    def kalici(self):
        self._kalici = True
        self._bosta_denetle()

    # ── Yakalama ──────────────────────────────────────────────
    @Slot(str)
    def yakala(self, kip):
        """Dondurulmuş kareyi al (tüm ekranlar) ve pencere listesini iste; bitince hazir(kip)."""
        self._bosta.stop()
        self._pencereleri_iste()

        def bitti(sonuc):
            r, _ = sonuc
            self._ekranlari_oku()
            self._kare = r
            self._olcek = r.width() / max(1, self._kok.width())
            self._sira += 1
            self.kareDegisti.emit()
            self.hazir.emit(kip)
        self._arka(lambda: kwin_yakala("CaptureWorkspace", secenek={"native-resolution": True, "include-cursor": False}),
                   bitti, self._yakalama_hatasi)

    def _yakalama_hatasi(self, ileti):
        if "NoAuthorized" in ileti:
            ileti = "KWin ekran görüntüsü iznini vermedi (KWIN_SCREENSHOT_NO_PERMISSION_CHECKS)."
        elif "ServiceUnknown" in ileti or "UnknownObject" in ileti:
            ileti = "KWin ekran görüntüsü hizmeti bulunamadı."
        self.hata.emit(ileti)
        self._bildir_basit("Ekran görüntüsü alınamadı", ileti, "dialog-warning")
        self._bosta_denetle()

    def _pencereleri_iste(self):
        if TEST_RESMI:
            yol = os.environ.get("ANGORA_EKRAN_PENCERELER", "")
            if yol and os.path.exists(yol):
                with open(yol, encoding="utf-8") as f:
                    self._pencereler_geldi(f.read())
            return
        dizin = os.path.join(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()), "angora")
        os.makedirs(dizin, exist_ok=True)
        ad = "angora-ekran-pencereler"
        yol = os.path.join(dizin, ad + ".js")
        with open(yol, "w", encoding="utf-8") as f:
            f.write(PENCERE_BETIGI % os.getpid())
        k = QDBusInterface("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", QDBusConnection.sessionBus())
        k.call("unloadScript", ad)
        k.call("loadScript", yol, ad)
        k.call("start")
        QTimer.singleShot(1500, lambda: QDBusInterface("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting",
                                                       QDBusConnection.sessionBus()).call("unloadScript", ad))

    def _pencereler_geldi(self, veri):
        try:
            self._pencereler = [p for p in json.loads(veri) if p.get("en", 0) > 8 and p.get("boy", 0) > 8]
        except ValueError:
            return
        self.pencerelerDegisti.emit()

    def _piksel(self, x, y, en, boy):
        """Mantıksal genel koordinat → dondurulmuş karede piksel dikdörtgeni."""
        s = self._olcek
        r = QRect(round((x - self._kok.x()) * s), round((y - self._kok.y()) * s), round(en * s), round(boy * s))
        return r.intersected(QRect(0, 0, self._kare.width(), self._kare.height())) if self._kare else QRect()

    @Slot(float, float, float, float)
    def alanKaydet(self, x, y, en, boy):
        if self._kare is None:
            return
        r = self._piksel(x, y, en, boy)
        if r.width() < 2 or r.height() < 2:
            return
        self._bitir(self._kare.copy(r))

    @Slot("QVariantList")
    def serbestKaydet(self, noktalar):
        """Serbest biçim (kement): noktalar [x0, y0, x1, y1, …] mantıksal; dışı saydam."""
        if self._kare is None or len(noktalar) < 6:
            return
        s, kx, ky = self._olcek, self._kok.x(), self._kok.y()
        cokgen = QPolygonF([QPointF((noktalar[i] - kx) * s, (noktalar[i + 1] - ky) * s)
                            for i in range(0, len(noktalar) - 1, 2)])
        sinir = cokgen.boundingRect().toAlignedRect().intersected(QRect(0, 0, self._kare.width(), self._kare.height()))
        if sinir.width() < 2 or sinir.height() < 2:
            return
        cikti = QImage(sinir.size(), QImage.Format_ARGB32_Premultiplied)
        cikti.fill(0)
        yol = QPainterPath()
        yol.addPolygon(cokgen.translated(-sinir.x(), -sinir.y()))
        yol.closeSubpath()
        p = QPainter(cikti)
        p.setRenderHint(QPainter.Antialiasing)
        p.setClipPath(yol)
        p.drawImage(0, 0, self._kare, sinir.x(), sinir.y(), sinir.width(), sinir.height())
        p.end()
        self._bitir(cikti)

    @Slot(str, float, float, float, float)
    def pencereKaydet(self, kimlik, x, y, en, boy):
        """Pencere kipi: KWin'den pencerenin kendisi (köşeler saydam, gölgesiz); olmazsa kareden kesilir."""
        yedek = self._kare.copy(self._piksel(x, y, en, boy)) if self._kare is not None else None
        if TEST_RESMI or not kimlik:
            if yedek is not None:
                self._bitir(yedek)
            return

        def bitti(sonuc):
            self._bitir(sonuc[0])

        def olmadi(_):
            if yedek is not None:
                self._bitir(yedek)
        self._arka(lambda: kwin_yakala("CaptureWindow", kimlik, secenek={"include-decoration": True, "include-shadow": False,
                                                                            "native-resolution": True}), bitti, olmadi)

    @Slot()
    def tamEkran(self):
        """Print: seçim yok, tüm ekranlar doğrudan panoya ve klasöre."""
        self._bosta.stop()
        self._arka(lambda: kwin_yakala("CaptureWorkspace", secenek={"native-resolution": True}),
                   lambda s: self._bitir(s[0]), self._yakalama_hatasi)

    @Slot()
    def etkinPencere(self):
        """Meta+Print: etkin pencere (çerçeveli, gölgesiz)."""
        self._bosta.stop()
        self._arka(lambda: kwin_yakala("CaptureActiveWindow", secenek={"include-decoration": True, "include-shadow": False,
                                                                          "native-resolution": True}),
                   lambda s: self._bitir(s[0]), self._yakalama_hatasi)

    # ── Kaydet + pano + bildirim ──────────────────────────────
    def _bitir(self, resim):
        self._bildirim_sayisi += 1           # kayıt bitene kadar kapanma
        self._bosta.stop()

        def is_():
            dizin = kullanici_dizini("PICTURES", "Resimler", "Ekran Görüntüleri")
            yol = yeni_ad(dizin, "Ekran Görüntüsü", ".png")
            if not resim.save(yol, "PNG"):
                raise OSError("kaydedilemedi: " + yol)
            return yol

        def bitti(yol):
            self._bildirim_sayisi -= 1
            self._panoya_resim(yol, resim)
            self._deklansor()
            self.kaydedildi.emit(yol)
            self._bildir(yol)

        def olmadi(ileti):
            self._bildirim_sayisi -= 1
            self._bildir_basit("Ekran görüntüsü kaydedilemedi", ileti, "dialog-warning")
            self._bosta_denetle()
        self._arka(is_, bitti, olmadi)

    def _panoya_resim(self, yol, resim=None):
        if shutil.which("wl-copy") and os.environ.get("WAYLAND_DISPLAY"):
            try:
                with open(yol, "rb") as f:     # wl-copy arka plana geçip panoyu kendisi tutar
                    subprocess.Popen(["wl-copy", "--type", "image/png"], stdin=f, stdout=subprocess.DEVNULL,
                                     stderr=subprocess.DEVNULL, start_new_session=True)
                return
            except OSError:
                pass
        QGuiApplication.clipboard().setImage(resim if resim is not None else QImage(yol))
        self._pano_bizde = True

    def _panoya_dosya(self, yol):
        """Video: dosya olarak panoya (Dosyalar'a / sohbet uygulamalarına yapıştırılır)."""
        url = QUrl.fromLocalFile(yol).toString(QUrl.FullyEncoded)
        if shutil.which("wl-copy") and os.environ.get("WAYLAND_DISPLAY"):
            try:   # data-control ile odak gerekmeden; tek tür
                subprocess.run(["wl-copy", "--type", "text/uri-list"], input=(url + "\r\n").encode(), timeout=5,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except (OSError, subprocess.TimeoutExpired):
                pass

        def zengin():   # odağımız varsa (Durdur'a tıklandı) zengin içerik: uri-list + GNOME + düz metin
            m = QMimeData()
            m.setUrls([QUrl.fromLocalFile(yol)])
            m.setData("x-special/gnome-copied-files", QByteArray(("copy\n" + url).encode()))
            m.setData("application/x-kde-cutselection", QByteArray(b"0"))
            m.setText(yol)
            QGuiApplication.clipboard().setMimeData(m)
            self._pano_bizde = True
        QTimer.singleShot(150, zengin)

    def _pano_degisti(self):
        if self._pano_bizde and not QGuiApplication.clipboard().ownsClipboard():
            self._pano_bizde = False
            self._bosta_denetle()

    def _deklansor(self):
        from . import sesler
        sesler.cal("ekran-resmi")

    def _bildirim(self, baslik, govde, simge, eylemler, geri):
        """notify-send --wait: Angora bildirim kartı (angora-bildirim → Kabuk); tıklanan eylem stdout'a yazılır."""
        if not shutil.which("notify-send"):
            self._bosta_denetle()
            return
        komut = ["notify-send", "-a", "Ekran Alıntısı", "-i", simge, "--wait"]
        for anahtar, ad in eylemler:
            komut.append(f"--action={anahtar}={ad}")
        komut += [baslik, govde]
        self._bildirim_sayisi += 1
        self._bosta.stop()

        def is_():
            try:
                r = subprocess.run(komut, capture_output=True, text=True, timeout=120)
                return (r.stdout or "").strip().splitlines()[-1:] or [""]
            except (OSError, subprocess.TimeoutExpired):
                return [""]

        def bitti(s):
            self._bildirim_sayisi -= 1
            if s and s[0] and geri:
                geri(s[0])
            self._bosta_denetle()
        self._arka(is_, bitti)

    def _bildir_basit(self, baslik, govde, simge):
        self._bildirim(baslik, govde, simge, [], None)

    def _bildir(self, yol):
        def eylem(a):
            if a in ("default", "duzenle"):
                self.duzenle(yol)
            elif a == "klasor":
                self.klasoruAc(yol)
        self._bildirim("Ekran görüntüsü kopyalandı", "Panoya kopyalandı ve Ekran Görüntüleri klasörüne kaydedildi. "
                       "Düzenlemek için tıklayın.", yol,
                       [("default", "Düzenle"), ("duzenle", "Düzenle"), ("klasor", "Klasörü Aç")], eylem)

    @Slot(str)
    def klasoruAc(self, yol):
        dizin = yol if os.path.isdir(yol) else os.path.dirname(yol)
        komut = ["angora-dosyalar", dizin] if shutil.which("angora-dosyalar") else ["gio", "open", dizin]
        try:
            subprocess.Popen(komut, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    @Slot(str)
    def ac(self, yol):
        try:
            subprocess.Popen(["gio", "open", yol], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    # ── Düzenleyici ───────────────────────────────────────────
    @Slot(str)
    def duzenle(self, yol):
        r = QImage(yol)
        if r.isNull():
            return
        self._duzen_resmi = r
        self._duzen_sira += 1
        self.duzenleIstendi.emit(yol)

    @Slot(result="QVariantMap")
    def duzenBilgi(self):
        r = self._duzen_resmi
        return {"en": r.width() if r else 0, "boy": r.height() if r else 0, "sira": self._duzen_sira}

    def _ciz(self, sekiller, kirp):
        """Düzenleyici çizimlerini (resim pikseli koordinatları) asıl resme işler; QML Canvas ile aynı kurallar."""
        r = self._duzen_resmi.convertToFormat(QImage.Format_ARGB32_Premultiplied)
        p = QPainter(r)
        p.setRenderHint(QPainter.Antialiasing)
        p.setRenderHint(QPainter.TextAntialiasing)
        for s in sekiller:
            tur, renk, k = s.get("tur"), QColor(s.get("renk", "#FF3B30")), float(s.get("kalinlik", 4))
            n = [float(v) for v in s.get("noktalar", [])]
            if tur in ("kalem", "fosforlu") and len(n) >= 2:
                yol = QPainterPath(QPointF(n[0], n[1]))
                if len(n) == 2:
                    yol.lineTo(n[0] + 0.01, n[1])
                for i in range(2, len(n) - 2, 2):
                    yol.quadTo(QPointF(n[i], n[i + 1]), QPointF((n[i] + n[i + 2]) / 2, (n[i + 1] + n[i + 3]) / 2))
                if len(n) >= 4:
                    yol.lineTo(n[-2], n[-1])
                if tur == "fosforlu":
                    renk.setAlphaF(0.38)
                    kalem = QPen(renk, k, Qt.SolidLine, Qt.SquareCap, Qt.RoundJoin)
                else:
                    kalem = QPen(renk, k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin)
                p.setPen(kalem)
                p.setBrush(Qt.NoBrush)
                p.drawPath(yol)
            elif tur == "ok" and len(n) >= 4:
                import math
                x1, y1, x2, y2 = n[:4]
                aci = math.atan2(y2 - y1, x2 - x1)
                bas = k * 3.2 + 8
                ux, uy = x2 - math.cos(aci) * bas * 0.8, y2 - math.sin(aci) * bas * 0.8
                p.setPen(QPen(renk, k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
                p.drawLine(QPointF(x1, y1), QPointF(ux, uy))
                p.setPen(QPen(renk, max(1.0, k * 0.5), Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
                p.setBrush(renk)
                p.drawPolygon(QPolygonF([QPointF(x2, y2),
                                         QPointF(x2 - bas * math.cos(aci - 0.45), y2 - bas * math.sin(aci - 0.45)),
                                         QPointF(x2 - bas * math.cos(aci + 0.45), y2 - bas * math.sin(aci + 0.45))]))
            elif tur == "dikdortgen" and len(n) >= 4:
                x, y = min(n[0], n[2]), min(n[1], n[3])
                p.setPen(QPen(renk, k, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
                p.setBrush(Qt.NoBrush)
                p.drawRoundedRect(QRectF(x, y, abs(n[2] - n[0]), abs(n[3] - n[1])), k, k)
            elif tur == "metin" and len(n) >= 2 and s.get("metin"):
                f = QFont("Inter")
                f.setPixelSize(max(6, int(s.get("boyut", 24))))
                f.setWeight(QFont.DemiBold)
                p.setFont(f)
                p.setPen(renk)
                p.drawText(QRectF(n[0], n[1], 100000, 100000), int(Qt.AlignLeft | Qt.AlignTop), s["metin"])
        p.end()
        if kirp and kirp.get("en", 0) >= 2 and kirp.get("boy", 0) >= 2:
            r = r.copy(QRect(round(kirp["x"]), round(kirp["y"]), round(kirp["en"]), round(kirp["boy"])))
        return r

    @Slot(str, str, "QVariant", bool, result=bool)
    def duzenKaydet(self, hedef, sekiller_json, kirp, panoya):
        """hedef "" → yalnız panoya. sekiller_json: JSON dizi; kirp: {x, y, en, boy} | null."""
        if self._duzen_resmi is None:
            return False
        try:
            sekiller = json.loads(sekiller_json or "[]")
        except ValueError:
            sekiller = []
        kirp = kirp if isinstance(kirp, dict) else None
        r = self._ciz(sekiller, kirp)
        if hedef:
            if not r.save(hedef, "PNG"):
                return False
        if panoya:
            gecici = hedef
            if not gecici:
                gecici = os.path.join(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()), "angora-ekran-pano.png")
                r.save(gecici, "PNG")
            self._panoya_resim(gecici, r)
        return True

    # ── Video kaydı ───────────────────────────────────────────
    def _kayit_ayarla(self, durum, **ek):
        self._kayit_durum = durum
        self._kayit_bilgi = dict(self._kayit_bilgi, durum=durum, **ek)
        self.kayitDegisti.emit()
        self._bosta_denetle()

    @Slot(float, float, float, float, bool, bool)
    def kayitHazirla(self, x, y, en, boy, mik, sistem):
        """Portal izni + boru hattı hazırlanır; "hazir" gelince QML geri sayar ve kayitKomut("basla") der."""
        if self._kayit is not None:
            return
        en, boy = max(16, round(en)), max(16, round(boy))
        dizin = kullanici_dizini("VIDEOS", "Videolar", "Ekran Kayıtları")
        self._kayit_yol = yeni_ad(dizin, "Ekran Kaydı", ".mp4")
        self._kayit_sure, self._kayit_iptal = 0.0, False
        # Bildirim küçük resmi: başlangıçtaki dondurulmuş kareden
        self._kayit_kucuk = ""
        if self._kare is not None:
            r = self._kare.copy(self._piksel(x, y, en, boy))
            if not r.isNull():
                self._kayit_kucuk = os.path.join(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()),
                                                 f"angora-ekran-kayit-{os.getpid()}.png")
                r.scaled(512, 512, Qt.KeepAspectRatio, Qt.SmoothTransformation).save(self._kayit_kucuk, "PNG")
        istek = {"x": round(x), "y": round(y), "en": en, "boy": boy, "mik": bool(mik), "sistem": bool(sistem),
                 "cikti": self._kayit_yol}
        self._kayit_bilgi = {"x": x, "y": y, "en": en, "boy": boy, "mik": bool(mik), "sistem": bool(sistem),
                             "mikVar": True, "sistemVar": True, "yol": self._kayit_yol}
        p = QProcess(self)
        p.setProcessChannelMode(QProcess.SeparateChannels)
        p.readyReadStandardOutput.connect(self._kayit_oku)
        p.readyReadStandardError.connect(lambda: sys.stderr.write(bytes(p.readAllStandardError()).decode("utf-8", "replace")))
        p.finished.connect(self._kayit_bitti)
        self._kayit = p
        self._kayit_ayarla("hazirlaniyor")
        p.start(sys.executable, ["-m", "angora.ekran_kayit", json.dumps(istek, ensure_ascii=False)])

    @Slot(str)
    def kayitKomut(self, komut):
        """basla | duraklat | devam | dur | iptal | mik 0/1 | sistem 0/1"""
        if self._kayit is None:
            return
        if komut == "iptal":
            self._kayit_iptal = True
        if komut.startswith("mik ") or komut.startswith("sistem "):
            ad, d = komut.split(" ", 1)
            self._kayit_bilgi = dict(self._kayit_bilgi, **{ad: d == "1"})
            self.kayitDegisti.emit()
        if komut in ("dur", "iptal") and self._kayit_durum in ("hazirlaniyor", "izin", "hazir"):
            komut = "iptal"
            self._kayit_iptal = True
        self._kayit.write((komut + "\n").encode())

    def _kayit_oku(self):
        while self._kayit is not None and self._kayit.canReadLine():
            satir = bytes(self._kayit.readLine()).decode("utf-8", "replace").strip()
            try:
                m = json.loads(satir)
            except ValueError:
                continue
            d = m.get("durum", "")
            if d == "izin":
                self._kayit_ayarla("izin")
            elif d == "hazir":
                self._kayit_ayarla("hazir", kodlayici=m.get("kodlayici", ""))
            elif d == "basladi":
                self._kayit_bas = time.monotonic()
                self._kayit_ayarla("kayit")
            elif d == "duraklatildi":
                self._kayit_sure += time.monotonic() - self._kayit_bas
                self._kayit_ayarla("duraklatildi")
            elif d == "devam":
                self._kayit_bas = time.monotonic()
                self._kayit_ayarla("kayit")
            elif d == "bitiyor":
                if self._kayit_durum == "kayit":
                    self._kayit_sure += time.monotonic() - self._kayit_bas
                self._kayit_ayarla("bitiyor")
            elif d == "sessiz":       # bir ses kaynağı açılamadı: onsuz devam
                ad = m.get("kaynak", "")
                if ad in ("mik", "sistem"):
                    self._kayit_bilgi = dict(self._kayit_bilgi, **{ad + "Var": False, ad: False})
                    self.kayitDegisti.emit()
            elif d == "hata":
                self._kayit_bilgi = dict(self._kayit_bilgi, hata=m.get("ileti", ""))
            elif d == "bitti":
                self._kayit_bilgi = dict(self._kayit_bilgi, bittiYol=m.get("yol", ""))

    def _kayit_bitti(self, *_):
        bilgi, yol = self._kayit_bilgi, self._kayit_bilgi.get("bittiYol", "")
        self._kayit = None
        self._kayit_ayarla("")
        if yol and os.path.exists(yol) and os.path.getsize(yol) > 0 and not self._kayit_iptal:
            self._panoya_dosya(yol)
            sure = int(self._kayit_sure)

            def eylem(a):
                if a in ("default", "oynat"):
                    self.ac(yol)
                elif a == "klasor":
                    self.klasoruAc(yol)
            self._bildirim("Ekran kaydı kaydedildi", f"{sure // 60}:{sure % 60:02d} · panoya kopyalandı ve Ekran Kayıtları "
                           "klasörüne kaydedildi.", self._kayit_kucuk or "video-x-generic",
                           [("default", "Oynat"), ("oynat", "Oynat"), ("klasor", "Klasörü Aç")], eylem)
        elif not self._kayit_iptal and bilgi.get("hata"):
            from . import sesler
            sesler.cal("hata")
            self._bildir_basit("Ekran kaydı yapılamadı", bilgi["hata"], "dialog-warning")
        if self._kayit_iptal:
            for y in (yol, self._kayit_yol):
                try:
                    if y:
                        os.remove(y)
                except OSError:
                    pass
