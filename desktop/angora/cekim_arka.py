"""Kamera uygulaması arka ucu (QML'de 'Cekim' ve Angora.Kamera → KameraGoruntu).

Aygıt: Android kamera katmanı, GStreamer droidcamsrc (gst-droid). Tek boru hattı açık kalır:
    droidcamsrc.vfsrc (NV21) → tee → appsink (önizleme)              [her zaman]
                                    → x264enc → mp4mux → dosya       [yalnız video kaydı sürerken, sonradan eklenir]
    droidcamsrc.imgsrc (JPEG, en yüksek çözünürlük) → appsink        [fotoğraf: "start-capture" sinyaliyle]
Android'in donanım video kodlayıcısı (vidsrc) yalnız önizleme kareleri işlemciye verilmezken çalışıyor ("Cannot
record video in raw mode"); önizlemeyi kendimiz çizdiğimiz için video yazılımla (x264, ultrafast) kodlanır: 1280×720
~24 kare/sn, işlemcinin ~%25'i. Ses: PulseAudio mikrofonu → droidaenc (AAC, donanım).

Önizleme: NV21 → RGBX (OpenCV, NEON) → QImage → KameraGoruntu'nun doku düğümü. Döndürme ve ön kamerada ayna
görüntüsü QML'de (GPU) yapılır; kare hiçbir zaman işlemcide döndürülmez.

Yön: X606F'nin iki kamerası da ekran "270" dönüşündeyken (yatay, ivmeölçer "right-up") dik görüntü verir; başka aygıtta
bu açı profilden gelir (aygit.py kamera_dik_donus, DIK). Ekranın
dönüşü (wlr-randr) T ise önizleme saat yönünde (T − DIK) derece döndürülür; ön kamerada önce yatay ayna.
Kaydedilen fotoğraf kullanıcıya göre diktir; ön kamera fotoğrafı ayna değildir (iPadOS gibi).

Kayıt yerleri: fotoğraflar xdg Resimler/Kamera (IMG_YYYYAAGG_SSDDSS.jpg; Fotoğraflar bu adı tarih olarak okur),
videolar xdg Videolar (VID_….mp4). Son çekimin küçük resmi ~/.cache/angora/kamera/.
"""
import glob
import json
import os
import re
import shutil
import subprocess
import threading
import time

import shiboken6
from PySide6.QtCore import QObject, Qt, QTimer, Signal, Slot, Property, QRectF
from PySide6.QtGui import QImage
from PySide6.QtQml import QmlElement
from PySide6.QtQuick import QQuickItem, QSGSimpleTextureNode, QSGNode, QSGTexture

from . import aygit

QML_IMPORT_NAME = "Angora.Kamera"
QML_IMPORT_MAJOR_VERSION = 1

ON, ARKA = 1, 0
# camera-device → (foto önizleme, fotoğraf) — 4:3; video önizlemesi ve kaydı iki kamerada da 1280×720
FOTO_BOYUT = aygit.kamera_boyutlari({ARKA: ((1280, 960), (3264, 2448)), ON: ((1600, 1200), (2560, 1920))})
# Kameranın dik görüntü verdiği ekran dönüşü (X606F: 270; başka aygıtta profil KAMERA_DIK_DONUS)
DIK = aygit.kamera_dik_donus()
VIDEO_BOYUT = (1280, 720)
AYAR = os.path.expanduser("~/.config/angora/kamera.json")
OLC = os.environ.get("ANGORA_KAMERA_OLC") == "1"     # geliştirici: kare hızını standart çıktıya yaz
ONBELLEK = os.path.expanduser("~/.cache/angora/kamera")


def _xdg(tur, yedek):
    try:
        y = subprocess.run(["xdg-user-dir", tur], capture_output=True, text=True, timeout=3).stdout.strip()
        if y and y != os.path.expanduser("~"):
            return y
    except (OSError, subprocess.SubprocessError):
        pass
    return os.path.expanduser(yedek)


def destekleniyor():
    import importlib.util
    if importlib.util.find_spec("gi") is None or importlib.util.find_spec("cv2") is None:
        return False
    return any(os.path.exists(os.path.join(d, "libgstdroid.so"))
               for d in ("/usr/lib/aarch64-linux-gnu/gstreamer-1.0", "/usr/lib/gstreamer-1.0"))


def _ekran_donusu():
    """Ekranın dönüşü (0/90/180/270; wlr-randr "Transform"). Okunamazsa None."""
    try:
        c = subprocess.run(["wlr-randr"], capture_output=True, text=True, timeout=3).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    m = re.search(r"Transform:\s*(\S+)", c)
    if not m:
        return None
    return {"normal": 0, "90": 90, "180": 180, "270": 270}.get(m.group(1).replace("flipped-", ""), 0)


def _dondur(kare, derece):
    """Saat yönünde derece (0/90/180/270)."""
    import cv2
    if derece == 90:
        return cv2.rotate(kare, cv2.ROTATE_90_CLOCKWISE)
    if derece == 180:
        return cv2.rotate(kare, cv2.ROTATE_180)
    if derece == 270:
        return cv2.rotate(kare, cv2.ROTATE_90_COUNTERCLOCKWISE)
    return kare


_BOYUTLAR = {}


def _boyut(caps):
    """Kare boyutu. GStreamer 1.26'nın Python sarmalayıcısında akış iş parçacığındaki yapı alanlarına erişilemiyor;
    caps yazısından okunur (aynı caps için önbellekte)."""
    y = caps.to_string()
    b = _BOYUTLAR.get(y)
    if b is None:
        b = (int(re.search(r"width=\(int\)(\d+)", y)[1]), int(re.search(r"height=\(int\)(\d+)", y)[1]))
        _BOYUTLAR[y] = b
    return b


class CekimArka(QObject):
    degisti = Signal()            # durum, kip, kamera, kayıt…
    kareHazir = Signal()          # yeni önizleme karesi (KameraGoruntu yeniden çizer)
    cekildi = Signal(str, str)    # tür (foto|video), dosya yolu
    hata = Signal(str)
    _icDurum = Signal(str, str)
    _icCekildi = Signal(str, str, str)    # tür, yol, küçük resim
    _icKare = Signal()
    _icDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._destek = destekleniyor()
        self._durum = "kapali"          # kapali | aciliyor | acik | hata
        self._ileti = ""
        self._kip = "foto"
        self._kamera = ARKA
        self._donus_ekran = DIK
        self._boru = None
        self._k = None                  # droidcamsrc
        self._kilit = threading.Lock()
        self._kare = None               # (QImage, numpy dizisi) — QImage dizinin belleğini kullanır
        self._ham = None                # son NV21 karesi (küçük resim için)
        self._boyut = (0, 0)
        self._kayit = None              # süren video kaydı: {"bin", "tee_pad", "yol", "bas"}
        self._kayit_bas = 0.0
        self._cekiyor = False
        self._zoom = 1.0
        self._maks_zoom = 1.0
        self._son = ""                  # son çekimin dosyası
        self._son_kucuk = ""            # küçük resmi (file://)
        self._fps = 0.0
        self._sayac = [0, time.monotonic()]
        self._acilis = 0
        a = self._ayar_oku()
        self._izgara = bool(a.get("izgara", False))
        self._kamera = ON if a.get("kamera") == "on" else ARKA
        self._kip = "video" if a.get("kip") == "video" else "foto"
        self._icDurum.connect(self._durumAyarla, Qt.QueuedConnection)
        self._icCekildi.connect(self._cekimBitti, Qt.QueuedConnection)
        self._icKare.connect(self.kareHazir, Qt.QueuedConnection)
        self._icDegisti.connect(self.degisti, Qt.QueuedConnection)
        self._bus_zaman = QTimer(self)
        self._bus_zaman.setInterval(100)
        self._bus_zaman.timeout.connect(self._bus_oku)
        self._yon_zaman = QTimer(self)
        self._yon_zaman.setInterval(1200)
        self._yon_zaman.timeout.connect(self._yon_yokla)
        self._Gst = None
        threading.Thread(target=self._son_bul, daemon=True).start()
        d = _ekran_donusu()
        if d is not None:
            self._donus_ekran = d

    # ── Özellikler ───────────────────────────────────────────
    destek = Property(bool, lambda s: s._destek, constant=True)
    durum = Property(str, lambda s: s._durum, notify=degisti)
    ileti = Property(str, lambda s: s._ileti, notify=degisti)
    kip = Property(str, lambda s: s._kip, notify=degisti)
    onKamera = Property(bool, lambda s: s._kamera == ON, notify=degisti)
    kayitta = Property(bool, lambda s: s._kayit is not None, notify=degisti)
    kayitBaslangic = Property(float, lambda s: s._kayit_bas * 1000, notify=degisti)
    cekiyor = Property(bool, lambda s: s._cekiyor, notify=degisti)
    zoom = Property(float, lambda s: s._zoom, notify=degisti)
    maksZoom = Property(float, lambda s: s._maks_zoom, notify=degisti)
    sonDosya = Property(str, lambda s: s._son, notify=degisti)
    sonKucuk = Property(str, lambda s: s._son_kucuk, notify=degisti)
    izgara = Property(bool, lambda s: s._izgara, notify=degisti)
    kareGenislik = Property(int, lambda s: s._boyut[0], notify=degisti)
    kareYukseklik = Property(int, lambda s: s._boyut[1], notify=degisti)
    fps = Property(float, lambda s: s._fps, notify=degisti)
    # Önizlemenin saat yönünde döndürülmesi (derece) ve ayna (ön kamera)
    donus = Property(int, lambda s: (s._donus_ekran - DIK) % 360, notify=degisti)
    ayna = Property(bool, lambda s: s._kamera == ON, notify=degisti)

    def _ayar_oku(self):
        try:
            with open(AYAR, encoding="utf-8") as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def _ayar_yaz(self):
        try:
            os.makedirs(os.path.dirname(AYAR), exist_ok=True)
            with open(AYAR + ".yeni", "w", encoding="utf-8") as f:
                json.dump({"izgara": self._izgara, "kamera": "on" if self._kamera == ON else "arka", "kip": self._kip}, f)
            os.replace(AYAR + ".yeni", AYAR)
        except OSError:
            pass

    @Slot(str, str)
    def _durumAyarla(self, durum, ileti):
        self._durum, self._ileti = durum, ileti
        self.degisti.emit()

    # ── Önizleme karesi (GStreamer akış iş parçacığı) ───────────
    def _yeni_ornek(self, alici):
        import numpy as np
        import cv2
        o = alici.emit("pull-sample")
        if o is None:
            return self._Gst.FlowReturn.OK
        g, y = _boyut(o.get_caps())
        tampon = o.get_buffer()
        ok, m = tampon.map(self._Gst.MapFlags.READ)
        if not ok:
            return self._Gst.FlowReturn.OK
        try:
            nv = np.frombuffer(m.data, np.uint8, count=g * y * 3 // 2).reshape(y * 3 // 2, g)
            rgb = cv2.cvtColor(nv, cv2.COLOR_YUV2RGBA_NV21)
            ham = nv.copy() if self._cekiyor or self._kucuk_iste else None
        finally:
            tampon.unmap(m)
        resim = QImage(rgb.data, g, y, g * 4, QImage.Format_RGBX8888)
        with self._kilit:
            self._kare = (resim, rgb)
            if ham is not None:
                self._ham = (ham, g, y)
            vk, self._video_kucuk_bekle = self._video_kucuk_bekle, None
        if vk is not None and ham is not None:
            # Video kaydı başladı: ilk kareden küçük resim (son çekim düğmesi için)
            threading.Thread(target=lambda: setattr(self, "_video_kucuk_yol", self._kucuk_yaz(*vk)), daemon=True).start()
        yeni_boyut = (g, y) != self._boyut
        self._boyut = (g, y)
        n = self._sayac
        n[0] += 1
        simdi = time.monotonic()
        if simdi - n[1] >= 2:
            self._fps = n[0] / (simdi - n[1])
            n[0], n[1] = 0, simdi
            if OLC:
                print(f"kamera: gelen {self._fps:.1f} kare/sn, çizilen {KameraGoruntu.cizilen / 2:.1f} kare/sn", flush=True)
                KameraGoruntu.cizilen = 0
        if self._durum != "acik" or yeni_boyut:
            self._icDurum.emit("acik", "")
        self._icKare.emit()
        return self._Gst.FlowReturn.OK

    def kare(self):
        with self._kilit:
            return self._kare[0] if self._kare else None

    _kucuk_iste = False
    _video_kucuk_bekle = None
    _video_kucuk_yol = ""
    _zoom_basamak = 1.0

    # ── Boru hattı ───────────────────────────────────────────
    def _gst(self):
        if self._Gst is None:
            import gi
            gi.require_version("Gst", "1.0")
            from gi.repository import Gst
            Gst.init(None)
            self._Gst = Gst
            # OpenCV öntanımlı olarak 8 iş parçacığı açıyor: kare başına 5 ms'lik renk dönüşümünde eşgüdüm yükü işin
            # kendisinden büyük (önizlemede işlemci %45 → %15)
            import cv2
            cv2.setNumThreads(2)
        return self._Gst

    _kapat_bekliyor = False

    @Slot()
    def ac(self):
        self._kapat_bekliyor = False
        if not self._destek or self._boru is not None:
            return
        Gst = self._gst()
        self._acilis += 1
        if self._kip == "video":
            (vg, vy), foto = VIDEO_BOYUT, None
        else:
            (vg, vy), foto = FOTO_BOYUT[self._kamera]
        tanim = (f"droidcamsrc camera-device={self._kamera} mode=1 name=k "
                 f"k.vfsrc ! video/x-raw,format=NV21,width={vg},height={vy} ! tee name=t allow-not-linked=true "
                 "t. ! queue leaky=downstream max-size-buffers=1 max-size-time=0 max-size-bytes=0 "
                 "! appsink name=a emit-signals=true max-buffers=1 drop=true sync=false async=false ")
        if foto:
            tanim += f"k.imgsrc ! image/jpeg,width={foto[0]},height={foto[1]} ! appsink name=img emit-signals=true sync=false async=false "
        try:
            boru = Gst.parse_launch(tanim)
        except Exception as e:  # noqa: BLE001
            print("angora: kamera:", e)
            self._durumAyarla("hata", "Kamera açılamadı.")
            return
        boru.set_property("message-forward", True)
        self._boru = boru
        self._k = boru.get_by_name("k")
        boru.get_by_name("a").connect("new-sample", self._yeni_ornek)
        img = boru.get_by_name("img")
        if img is not None:
            img.connect("new-sample", self._foto_geldi)
        self._boyut = (0, 0)
        self._zoom = 1.0
        self._durumAyarla("aciliyor", "")
        acilis = self._acilis

        def baslat():
            r = boru.set_state(Gst.State.PLAYING)
            if r == Gst.StateChangeReturn.FAILURE:
                boru.set_state(Gst.State.NULL)
                if acilis == self._acilis:
                    self._icDurum.emit("hata", "Kamera açılamadı. Kamerayı kullanan başka bir uygulama varsa kapatıp yeniden deneyin.")
                return
            try:
                # droidcamsrc "zoom" bir oran değil, Android'in yakınlaştırma basamağı (1..max-zoom). X606F'de
                # max-zoom 100 ve basamaklar 1×..4× arasında doğrusal (ölçüldü: 30 ≈ 2×, 100 ≈ 4×)
                self._zoom_basamak = float(self._k.get_property("max-zoom"))
                self._maks_zoom = 4.0 if self._zoom_basamak >= 10 else max(1.0, self._zoom_basamak)
            except Exception:  # noqa: BLE001
                self._maks_zoom = 1.0
            if acilis == self._acilis:
                self._icDegisti.emit()     # maksZoom QML'e duyurulsun
        threading.Thread(target=baslat, daemon=True).start()
        self._bus_zaman.start()
        self._yon_zaman.start()

    @Slot()
    def kapat(self):
        if self._kayit is not None:
            # Video önce düzgün kapatılır (mp4 dizini dosya sonuna yazılır); kamera kayıt bitince kapanır
            self._kapat_bekliyor = True
            self.kayitBitir()
            return
        self._kapat_bekliyor = False
        boru, self._boru, self._k = self._boru, None, None
        self._bus_zaman.stop()
        self._yon_zaman.stop()
        self._cekiyor = False
        if boru is not None:
            Gst = self._Gst
            # Kapatma kamera katmanında ~0,5 sn sürebilir: arayüzü bekletmez
            threading.Thread(target=lambda: boru.set_state(Gst.State.NULL), daemon=True).start()
        with self._kilit:
            self._kare = None
        if self._durum != "kapali":
            self._durumAyarla("kapali", "")

    def _yeniden_ac(self):
        self.kapat()
        # Aynı kamera hemen yeniden açılırsa kapanış bitmemiş olabilir: HAL kısa bir bekleme ister
        QTimer.singleShot(350, self.ac)

    @Slot(str)
    def kipAyarla(self, kip):
        if kip not in ("foto", "video") or kip == self._kip or self._kayit is not None:
            return
        self._kip = kip
        self._ayar_yaz()
        self.degisti.emit()
        if self._boru is not None:
            self._yeniden_ac()

    @Slot()
    def kameraDegistir(self):
        if self._kayit is not None:
            return
        self._kamera = ON if self._kamera == ARKA else ARKA
        self._ayar_yaz()
        self.degisti.emit()
        if self._boru is not None:
            self._yeniden_ac()

    @Slot(bool)
    def izgaraAyarla(self, acik):
        self._izgara = bool(acik)
        self._ayar_yaz()
        self.degisti.emit()

    @Slot(float)
    def zoomAyarla(self, z):
        z = max(1.0, min(self._maks_zoom, float(z)))
        if abs(z - self._zoom) < 0.01:
            return
        self._zoom = z
        self.degisti.emit()
        if self._k is not None:
            try:
                b = self._zoom_basamak
                self._k.set_property("zoom", 1 + (z - 1) / (self._maks_zoom - 1) * (b - 1) if b >= 10 else z)
            except Exception:  # noqa: BLE001
                pass

    def _yon_yokla(self):
        def is_():
            d = _ekran_donusu()
            if d is not None and d != self._donus_ekran:
                self._donus_ekran = d
                self._icDurum.emit(self._durum, self._ileti)
        threading.Thread(target=is_, daemon=True).start()

    def _bus_oku(self):
        if self._boru is None:
            return
        Gst = self._Gst
        bus = self._boru.get_bus()
        while True:
            m = bus.pop()
            if m is None:
                break
            if m.type == Gst.MessageType.ERROR:
                hata, ayrinti = m.parse_error()
                print("angora: kamera hatası:", hata.message, ayrinti)
                if self._kayit is not None and m.src is not None and self._kayit["bin"].get_by_name(m.src.get_name()) is not None:
                    self._kayit_temizle(basarili=False)
                    self.hata.emit("Video kaydedilemedi.")
                else:
                    self.kapat()
                    self._durumAyarla("hata", "Kamera beklenmedik biçimde durdu.")
                return
            if m.type == Gst.MessageType.ELEMENT:
                st = m.get_structure()
                ic = m
                while st is not None and st.get_name() == "GstBinForwarded":   # iç içe bin: birden çok sarılı
                    ic = st["message"] if not hasattr(st, "get_value") else st.get_value("message")
                    st = ic.get_structure() if ic.type == Gst.MessageType.ELEMENT else None
                if ic.type == Gst.MessageType.EOS and self._kayit is not None and ic.src.get_name() == "dosya":
                    self._kayit_temizle(basarili=True)

    # ── Fotoğraf ─────────────────────────────────────────────
    @Slot()
    def cek(self):
        if OLC:
            print("kamera: cek", self._k is not None, self._kip, self._cekiyor, self._durum, flush=True)
        if self._k is None or self._kip != "foto" or self._cekiyor or self._durum != "acik":
            return
        self._cekiyor = True
        self._cek_donus = (self._donus_ekran - DIK) % 360
        self._cek_kamera = self._kamera
        self._cek_zaman = time.localtime()
        self._kucuk_iste = True
        self.degisti.emit()
        self._k.emit("start-capture")
        # Kamera katmanı yanıt vermezse deklanşör kilitli kalmasın
        QTimer.singleShot(6000, self._cek_zaman_asimi)

    def _cek_zaman_asimi(self):
        if self._cekiyor:
            self._cekiyor = False
            self._kucuk_iste = False
            self.degisti.emit()
            self.hata.emit("Fotoğraf çekilemedi.")

    def _foto_geldi(self, alici):
        if OLC:
            print("kamera: foto geldi", flush=True)
        o = alici.emit("pull-sample")
        if o is None:
            return self._Gst.FlowReturn.OK
        tampon = o.get_buffer()
        ok, m = tampon.map(self._Gst.MapFlags.READ)
        if not ok:
            return self._Gst.FlowReturn.OK
        try:
            veri = bytes(m.data)
        finally:
            tampon.unmap(m)
        threading.Thread(target=self._foto_kaydet, args=(veri,), daemon=True).start()
        return self._Gst.FlowReturn.OK

    def _foto_kaydet(self, veri):
        import numpy as np
        import cv2
        try:
            dizin = os.path.join(_xdg("PICTURES", "~/Pictures"), "Kamera")
            os.makedirs(dizin, exist_ok=True)
            ad = time.strftime("IMG_%Y%m%d_%H%M%S", self._cek_zaman)
            yol = os.path.join(dizin, ad + ".jpg")
            i = 1
            while os.path.exists(yol):
                i += 1
                yol = os.path.join(dizin, f"{ad}_{i}.jpg")
            # Ön kamera fotoğrafı ayna değildir: önizleme R·M ise kayıt R⁻¹ (bkz. modül açıklaması)
            d = self._cek_donus if self._cek_kamera == ARKA else (-self._cek_donus) % 360
            if d == 0:
                # Kamera katmanının EXIF tarihi UTC: yerel saatle değiştirilir (Fotoğraflar tarihi EXIF'ten okur)
                yerel = time.strftime("%Y:%m:%d %H:%M:%S", self._cek_zaman).encode()
                bas = veri[:65536]
                bas = re.sub(rb"\d{4}:\d\d:\d\d \d\d:\d\d:\d\d", yerel, bas)
                with open(yol + ".yeni", "wb") as f:
                    f.write(bas + veri[65536:])
            else:
                resim = cv2.imdecode(np.frombuffer(veri, np.uint8), cv2.IMREAD_COLOR)
                resim = _dondur(resim, d)
                ok, kod = cv2.imencode(".jpg", resim, [cv2.IMWRITE_JPEG_QUALITY, 93])
                if not ok:
                    raise OSError("jpeg kodlanamadı")
                with open(yol + ".yeni", "wb") as f:
                    f.write(kod.tobytes())
            os.replace(yol + ".yeni", yol)
            kucuk = self._kucuk_yaz(os.path.basename(yol), self._cek_donus, self._cek_kamera == ON)
            self._icCekildi.emit("foto", yol, kucuk)
        except Exception as e:  # noqa: BLE001
            print("angora: fotoğraf kaydedilemedi:", repr(e))
            self._icCekildi.emit("foto", "", "")

    def _kucuk_yaz(self, ad, donus, on):
        """Son önizleme karesinden küçük resim (ekranda göründüğü gibi döndürülmüş; ön kamerada ayna değil)."""
        import cv2
        with self._kilit:
            ham = self._ham
            self._ham = None
        self._kucuk_iste = False
        if ham is None:
            return ""
        nv, g, y = ham
        bgr = cv2.cvtColor(nv, cv2.COLOR_YUV2BGR_NV21)
        k = min(g, y)
        bgr = bgr[(y - k) // 2:(y - k) // 2 + k, (g - k) // 2:(g - k) // 2 + k]
        bgr = cv2.resize(bgr, (192, 192), interpolation=cv2.INTER_AREA)
        bgr = _dondur(bgr, donus if not on else (-donus) % 360)
        os.makedirs(ONBELLEK, exist_ok=True)
        for eski in glob.glob(os.path.join(ONBELLEK, "*.jpg")):
            try:
                os.remove(eski)
            except OSError:
                pass
        yol = os.path.join(ONBELLEK, os.path.splitext(ad)[0] + ".jpg")
        cv2.imwrite(yol, bgr, [cv2.IMWRITE_JPEG_QUALITY, 85])
        return "file://" + yol

    @Slot(str, str, str)
    def _cekimBitti(self, tur, yol, kucuk):
        if tur == "foto":
            self._cekiyor = False
        if yol:
            self._son = yol
            self._son_kucuk = kucuk or ("file://" + yol if tur == "foto" else "")
            self.degisti.emit()
            if tur != "bul":
                self.cekildi.emit(tur, yol)
        else:
            self.degisti.emit()
            self.hata.emit("Fotoğraf kaydedilemedi." if tur == "foto" else "Video kaydedilemedi.")

    # ── Video ────────────────────────────────────────────────
    @Slot()
    def kayitBasla(self):
        if self._boru is None or self._kip != "video" or self._kayit is not None or self._durum != "acik":
            return
        Gst = self._Gst
        if Gst.ElementFactory.find("x264enc") is None:
            self.hata.emit("Video kodlayıcı (gstreamer1.0-plugins-ugly) kurulu değil.")
            return
        dizin = _xdg("VIDEOS", "~/Videos")
        os.makedirs(dizin, exist_ok=True)
        zaman = time.localtime()
        yol = os.path.join(dizin, time.strftime("VID_%Y%m%d_%H%M%S.mp4", zaman))
        donus = (self._donus_ekran - DIK) % 360
        on = self._kamera == ON
        # Video dosyası kullanıcıya göre dik olsun: kare kodlanmadan önce döndürülür (yalnız dikey tutuşta; yatayda 0)
        # Ön kamerada önizleme aynadır, kayıt değildir (iPadOS gibi): R⁻¹ uygulanır
        d = donus if not on else (-donus) % 360
        yon = {0: "", 90: "videoflip method=clockwise ! ", 180: "videoflip method=rotate-180 ! ",
               270: "videoflip method=counterclockwise ! "}[d]
        tanim = ("queue name=vq leaky=downstream max-size-buffers=6 max-size-time=0 max-size-bytes=0 ! "
                 f"{yon}videoconvert ! video/x-raw,format=I420 ! "
                 "x264enc speed-preset=ultrafast tune=zerolatency threads=4 bitrate=8000 key-int-max=60 ! "
                 "video/x-h264,profile=baseline ! queue ! mp4mux name=mux faststart=true ! "
                 f"filesink name=dosya location=\"{yol}\" async=false "
                 "pulsesrc name=mik ! audioconvert ! audioresample ! audio/x-raw,format=S16LE,rate=48000,channels=2 ! "
                 "droidaenc ! aacparse ! queue ! mux.")
        try:
            kb = Gst.parse_bin_from_description(tanim, False)
        except Exception as e:  # noqa: BLE001
            print("angora: kayıt hattı:", e)
            self.hata.emit("Video kaydı başlatılamadı.")
            return
        vq = kb.get_by_name("vq")
        kb.add_pad(Gst.GhostPad.new("sink", vq.get_static_pad("sink")))
        # Zaman damgaları kayıt başına göre sıfırlansın (boru hattı çoktandır çalışıyor)
        saat = self._boru.get_clock()
        simdi = (saat.get_time() - self._boru.get_base_time()) if saat else 0
        kb.get_static_pad("sink").set_offset(-simdi)
        kb.get_by_name("mik").get_static_pad("src").set_offset(-simdi)
        kb.set_property("message-forward", True)     # dosyanın EOS'u bus'a ulaşsın (kayıt bitti)
        tee = self._boru.get_by_name("t")
        self._boru.add(kb)
        kb.sync_state_with_parent()
        tp = tee.request_pad_simple("src_%u")
        tp.link(kb.get_static_pad("sink"))
        self._kayit = {"bin": kb, "tee_pad": tp, "yol": yol, "bitiyor": False}
        self._kayit_bas = time.time()
        self._video_kucuk_yol = ""
        self._kucuk_iste = True
        with self._kilit:
            self._video_kucuk_bekle = (os.path.basename(yol), donus, on)
        self.degisti.emit()

    @Slot()
    def kayitBitir(self):
        k = self._kayit
        if k is None or k["bitiyor"]:
            return
        k["bitiyor"] = True
        Gst = self._Gst
        # Tee'den ayır, kodlayıcıya ve mikrofona akış sonu gönder; dosya kapanınca (EOS) bin kaldırılır
        tp, kb, tee = k["tee_pad"], k["bin"], self._boru.get_by_name("t")

        def ayir(pad, _bilgi):
            # Tee'nin bu ucu boştayken (kare geçmiyorken) ayrılır
            try:
                pad.unlink(kb.get_static_pad("sink"))
                tee.release_request_pad(pad)
                kb.get_static_pad("sink").send_event(Gst.Event.new_eos())
                kb.get_by_name("mik").send_event(Gst.Event.new_eos())
            except Exception as e:  # noqa: BLE001
                print("angora: kayıt bitirilemedi:", e)
            return Gst.PadProbeReturn.REMOVE
        tp.add_probe(Gst.PadProbeType.IDLE, ayir)
        QTimer.singleShot(8000, lambda: self._kayit is k and self._kayit_temizle(basarili=os.path.getsize(k["yol"]) > 0
                                                                                 if os.path.exists(k["yol"]) else False))
        self.degisti.emit()

    def _kayit_temizle(self, basarili):
        k, self._kayit = self._kayit, None
        if k is None:
            return
        Gst = self._Gst
        kb = k["bin"]
        if not k["bitiyor"]:
            try:
                k["tee_pad"].unlink(kb.get_static_pad("sink"))
                self._boru.get_by_name("t").release_request_pad(k["tee_pad"])
            except Exception:  # noqa: BLE001
                pass
        kb.set_locked_state(True)

        def kaldir(boru=self._boru):
            kb.set_state(Gst.State.NULL)
            if boru is not None:
                boru.remove(kb)
        threading.Thread(target=kaldir, daemon=True).start()
        self._kayit_bas = 0.0
        kucuk = getattr(self, "_video_kucuk_yol", "")
        self._video_kucuk_yol = ""
        if basarili and os.path.exists(k["yol"]) and os.path.getsize(k["yol"]) > 0:
            self._icCekildi.emit("video", k["yol"], kucuk)
        else:
            try:
                os.remove(k["yol"])
            except OSError:
                pass
            self.degisti.emit()
        if self._kapat_bekliyor:
            self.kapat()

    # ── Son çekim ────────────────────────────────────────────
    def _son_bul(self):
        """Uygulama açılınca son fotoğraf/videoyu bul (küçük resim düğmesi boş kalmasın)."""
        adaylar = glob.glob(os.path.join(_xdg("PICTURES", "~/Pictures"), "Kamera", "IMG_*.jpg"))
        adaylar += glob.glob(os.path.join(_xdg("VIDEOS", "~/Videos"), "VID_*.mp4"))
        if not adaylar:
            return
        son = max(adaylar, key=lambda y: os.path.getmtime(y))
        kucuk = ""
        if son.endswith(".jpg"):
            kucuk = "file://" + son
        else:
            k = os.path.join(ONBELLEK, os.path.splitext(os.path.basename(son))[0] + ".jpg")
            kucuk = "file://" + k if os.path.exists(k) else ""
        self._icCekildi.emit("bul", son, kucuk)

    @Slot()
    def sonuAc(self):
        """Son çekimi açar: Fotoğraflar → dosyanın öntanımlı uygulaması → Dosyalar'da klasörü (hiçbiri boşa düşmez)."""
        yol = self._son
        if not yol or not os.path.exists(yol):
            return

        def is_():
            if shutil.which("angora-fotograflar"):
                subprocess.Popen(["angora-fotograflar", yol], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 start_new_session=True)
                return
            try:
                if subprocess.run(["gio", "open", yol], capture_output=True, timeout=10).returncode == 0:
                    return
            except (OSError, subprocess.SubprocessError):
                pass
            subprocess.Popen(["angora-dosyalar", os.path.dirname(yol)], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        threading.Thread(target=is_, daemon=True).start()


@QmlElement
class KameraGoruntu(QQuickItem):
    """Kameranın son karesini doku olarak çizer (kendi boyutunu doldurur; oran, döndürme ve ayna QML'de)."""
    cizilen = 0

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setFlag(QQuickItem.ItemHasContents, True)
        self._cekim = None
        self._doku = None

    def _cekim_al(self):
        return self._cekim

    def _cekim_ayarla(self, c):
        if c is self._cekim:
            return
        if self._cekim is not None:
            try:
                self._cekim.kareHazir.disconnect(self.update)
            except (RuntimeError, TypeError):
                pass
        self._cekim = c
        if c is not None:
            c.kareHazir.connect(self.update)
        self.update()

    cekim = Property(QObject, _cekim_al, _cekim_ayarla)

    aynaDegisti = Signal()

    def _ayna_ayarla(self, a):
        if a != getattr(self, "_ayna", False):
            self._ayna = a
            self.aynaDegisti.emit()
            self.update()

    # Ham kare yatay aynalanır (ön kamera); döndürme QML'deki rotation ile, aynadan sonra
    ayna = Property(bool, lambda s: getattr(s, "_ayna", False), _ayna_ayarla, notify=aynaDegisti)

    def updatePaintNode(self, dugum, _veri):
        resim = self._cekim.kare() if self._cekim is not None else None
        if resim is None or self.width() <= 0 or self.height() <= 0:
            if self._doku is not None:
                shiboken6.delete(self._doku)
                self._doku = None
            return None
        if dugum is None:
            dugum = QSGSimpleTextureNode()
            dugum.setFiltering(QSGTexture.Filtering.Linear)
            dugum.setOwnsTexture(False)
        KameraGoruntu.cizilen += 1
        doku = self.window().createTextureFromImage(resim)
        dugum.setTexture(doku)
        eski, self._doku = self._doku, doku
        if eski is not None:        # önceki karenin dokusu hemen silinir (çizim iş parçacığındayız)
            shiboken6.delete(eski)
        dugum.setTextureCoordinatesTransform(QSGSimpleTextureNode.TextureCoordinatesTransformFlag.MirrorHorizontally
                                             if getattr(self, "_ayna", False)
                                             else QSGSimpleTextureNode.TextureCoordinatesTransformFlag.NoTransform)
        dugum.setRect(QRectF(0, 0, self.width(), self.height()))
        dugum.markDirty(QSGNode.DirtyMaterial)
        return dugum
