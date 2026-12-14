"""Memoji için kamera: canlı yüz izleme (ARKit 52 ifade + baş dönüşü) ve ten/saç rengi tahmini.
QML'de 'Kamera'. Yüz izleme yuz_izleyici.py'de (MediaPipe Face Landmarker modelleri, ONNX,
python3-onnxruntime + python3-opencv). Görüntü yalnızca bellekte işlenir; diske yazılmaz, ağa gönderilmez.

Sinyaller:
  ifade(QVariantMap)  — yüz görülen her karede:
      {"ifadeler": {"eyeBlinkLeft": 0..1, "jawOpen": 0..1, ... 52 ARKit adı},
       "bas": {"yaw": derece, "pitch": derece, "roll": derece, "quat": [w, x, y, z]}}
      Kare yatay çevrilerek işlenir: avatar kullanıcıyı ayna gibi taklit eder (iOS Memoji gibi).
      Kullanıcının sol gözü → ekranın solundaki göz = avatarın sağ gözü → "eyeBlinkRight".
      QML: Node.rotation = Qt.quaternion(q[0], q[1], q[2], q[3]); MorphTarget.weight = ifadeler[ad]
  tahmin(QVariantMap) — kamera açıldıktan sonraki ilk yüzde bir kez: {ten: "#RRGGBB", sac: "#RRGGBB"}
Özellikler: durum (kapali|aciliyor|acik|yok|hata), ileti, yuzVar (bool), fps (işlenen kare/sn).

AngoraOS Mobile: kamera /dev/video değil, Android kamera katmanıdır (GStreamer droidcamsrc, ön kamera). Kare,
Yüz Tanıma'nın kamera sınıfıyla (yuz_tanima.Kamera) alınır; kamerayı aynı anda tek süreç tutabilir, Memoji kapanınca
ya da "Kamerayı Kapat" denince bırakılır. Tablet dik/yatay tutulabildiği için yüz bulunana dek kare dört yöne
döndürülerek denenir; bulunan yön akılda kalır."""
import glob
import os
import threading
import time

from PySide6.QtCore import QObject, Qt, Signal, Slot, Property

try:
    import cv2
except ImportError:          # OpenCV yoksa kamera özelliği kapalı, elle ayar
    cv2 = None


class KameraArka(QObject):
    durumDegisti = Signal()
    yuzDegisti = Signal()
    ifade = Signal("QVariantMap")          # {ifadeler: {52 ARKit adı: 0..1}, bas: {yaw, pitch, roll, quat}}
    tahmin = Signal("QVariantMap")         # {ten: rgb, sac: rgb}
    _durumIc = Signal(str, str)            # iş parçacığından ana iş parçacığına
    _yuzIc = Signal(bool, float)

    def __init__(self):
        super().__init__()
        self._durum = "kapali"             # kapali | aciliyor | acik | yok | hata
        self._ileti = ""
        self._yuz = False
        self._fps = 0.0
        self._dur = threading.Event()
        self._tahmin_iste = threading.Event()
        self._is = None
        self._izleyici = None              # YuzIzleyici; ilk açılışta bir kez yüklenir
        self._durumIc.connect(self._ayarla, Qt.QueuedConnection)
        self._yuzIc.connect(self._yuzAyarla, Qt.QueuedConnection)

    @Slot(str, str)
    def _ayarla(self, durum, ileti=""):
        if (durum, ileti) != (self._durum, self._ileti):
            self._durum, self._ileti = durum, ileti
            self.durumDegisti.emit()

    @Slot(bool, float)
    def _yuzAyarla(self, var, fps):
        if var != self._yuz or abs(fps - self._fps) >= 1:
            self._yuz, self._fps = var, fps
            self.yuzDegisti.emit()

    durum = Property(str, lambda s: s._durum, notify=durumDegisti)
    ileti = Property(str, lambda s: s._ileti, notify=durumDegisti)
    yuzVar = Property(bool, lambda s: s._yuz, notify=yuzDegisti)
    fps = Property(float, lambda s: s._fps, notify=yuzDegisti)

    @staticmethod
    def _droid():
        """Android kamera katmanı (gst-droid) var mı: tablet/telefon."""
        return any(os.path.exists(os.path.join(d, "libgstdroid.so"))
                   for d in ("/usr/lib/aarch64-linux-gnu/gstreamer-1.0", "/usr/lib/gstreamer-1.0"))

    @Slot(result=bool)
    def varMi(self):
        return cv2 is not None and (bool(glob.glob("/dev/video*")) or self._droid())

    @Slot()
    def baslat(self):
        if self._is and self._is.is_alive():
            return
        if cv2 is None:
            self._ayarla("yok", "Yüz izleme bileşeni (OpenCV) kurulu değil. Memoji'nizi elle ayarlayın.")
            return
        if not glob.glob("/dev/video*") and not self._droid():
            self._ayarla("yok", "Kamera bulunamadı. Memoji'nizi aşağıdaki seçeneklerle elle ayarlayın.")
            return
        self._dur.clear()
        self._tahmin_iste.set()
        self._ayarla("aciliyor")
        self._is = threading.Thread(target=self._dongu, daemon=True)
        self._is.start()

    @Slot()
    def durdur(self):
        self._dur.set()
        if self._durum in ("acik", "aciliyor"):
            self._ayarla("kapali")
        self._yuzAyarla(False, 0.0)

    @Slot()
    def yenidenTahmin(self):
        """Bir sonraki yüz karesinde ten/saç rengini yeniden tahmin et."""
        self._tahmin_iste.set()
        if not (self._is and self._is.is_alive()):
            self.baslat()

    # ── İşleme döngüsü (ayrı iş parçacığı) ──
    def _dongu(self):
        kam = None
        try:
            if self._izleyici is None:
                try:
                    from .yuz_izleyici import YuzIzleyici
                    self._izleyici = YuzIzleyici()
                except Exception as e:  # noqa: BLE001 — onnxruntime ya da modeller eksik
                    self._durumIc.emit("yok", f"Yüz izleme başlatılamadı ({e}). Memoji'nizi elle ayarlayın.")
                    return
            iz = self._izleyici
            iz.sifirla()
            if self._droid():
                self._droid_dongu(iz)
                return
            for ayg in sorted(glob.glob("/dev/video*")):
                kam = cv2.VideoCapture(ayg, cv2.CAP_V4L2)
                if kam.isOpened() and kam.read()[0]:
                    break
                kam.release()
                kam = None
            if kam is None:
                self._durumIc.emit("yok", "Kamera açılamadı (başka bir uygulama kullanıyor olabilir). Memoji'nizi elle ayarlayın.")
                return
            kam.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
            kam.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
            kam.set(cv2.CAP_PROP_BUFFERSIZE, 1)          # eski kareler birikmesin, gecikme düşük kalsın
            self._durumIc.emit("acik", "")
            yuz_onceki, son_bildirim, sayac, t_say = None, 0.0, 0, time.monotonic()
            while not self._dur.is_set():
                ok, kare = kam.read()
                if not ok:
                    time.sleep(0.05)
                    continue
                kare = cv2.flip(kare, 1)                 # ayna: kullanıcı kendini aynada görür gibi
                sonuc = iz.isle(kare, time.monotonic())
                sayac += 1
                simdi = time.monotonic()
                fps = sayac / max(simdi - t_say, 1e-3)
                if simdi - t_say > 2:
                    sayac, t_say = 0, simdi
                if (sonuc is not None) != yuz_onceki or simdi - son_bildirim > 1:
                    yuz_onceki, son_bildirim = sonuc is not None, simdi
                    self._yuzIc.emit(sonuc is not None, fps)
                if sonuc is None:
                    continue
                self.ifade.emit(sonuc)
                if self._tahmin_iste.is_set() and iz.son_noktalar is not None:
                    self._tahmin_iste.clear()
                    n = iz.son_noktalar
                    x0, y0 = int(max(0, n[:, 0].min())), int(max(0, n[:, 1].min()))
                    x1, y1 = int(n[:, 0].max()), int(n[:, 1].max())
                    self.tahmin.emit(self._renkler(kare, x0, y0, max(1, x1 - x0), max(1, y1 - y0)))
                del kare
        except Exception as e:  # noqa: BLE001
            self._durumIc.emit("hata", f"Kamera hatası: {e}")
        finally:
            if kam is not None:
                kam.release()
            self._yuzIc.emit(False, 0.0)

    def _droid_dongu(self, iz):
        """Tablet: ön kamera droidcamsrc ile (Yüz Tanıma'yla aynı yol)."""
        from .yuz_tanima import Kamera
        kam = None
        try:
            try:
                kam = Kamera()
                ilk = kam.kare(bekle=4.0)
            except Exception:  # noqa: BLE001
                ilk = None
            if ilk is None:
                self._durumIc.emit("yok", "Kamera şu an açılamadı. Kamera ya da Yüz Tanıma açıksa kapatıp "
                                          "yeniden deneyin; Memoji'nizi aşağıdan elle de ayarlayabilirsiniz.")
                return
            self._durumIc.emit("acik", "")
            yonler = [None, cv2.ROTATE_90_CLOCKWISE, cv2.ROTATE_90_COUNTERCLOCKWISE, cv2.ROTATE_180]
            yon, deneme = None, 0
            yuz_onceki, son_bildirim, sayac, t_say = None, 0.0, 0, time.monotonic()
            while not self._dur.is_set():
                ham = kam.kare(bekle=1.0)
                if ham is None:
                    continue
                kare = ham if yon is None else cv2.rotate(ham, yon)
                kare = cv2.flip(kare, 1)                 # ayna
                sonuc = iz.isle(kare, time.monotonic())
                if sonuc is None:
                    # yüz yok: bir sonraki karede başka bir yön dene (tablet dik/yatay ya da ters tutulabilir)
                    deneme += 1
                    yon = yonler[deneme % 4]
                    iz.sifirla()
                sayac += 1
                simdi = time.monotonic()
                fps = sayac / max(simdi - t_say, 1e-3)
                if simdi - t_say > 2:
                    sayac, t_say = 0, simdi
                if (sonuc is not None) != yuz_onceki or simdi - son_bildirim > 1:
                    yuz_onceki, son_bildirim = sonuc is not None, simdi
                    self._yuzIc.emit(sonuc is not None, fps)
                if sonuc is None:
                    continue
                self.ifade.emit(sonuc)
                if self._tahmin_iste.is_set() and iz.son_noktalar is not None:
                    self._tahmin_iste.clear()
                    n = iz.son_noktalar
                    x0, y0 = int(max(0, n[:, 0].min())), int(max(0, n[:, 1].min()))
                    x1, y1 = int(n[:, 0].max()), int(n[:, 1].max())
                    self.tahmin.emit(self._renkler(kare, x0, y0, max(1, x1 - x0), max(1, y1 - y0)))
        finally:
            if kam is not None:
                kam.kapat()

    @staticmethod
    def _renkler(kare, x, y, w, h):
        """Yüz kutusundan (alından çeneye) ten ve saç rengi tahmini."""
        import numpy as np

        def ortanca(bolge):
            if bolge.size == 0:
                return None
            b, g, r = [int(np.median(bolge[:, :, i])) for i in range(3)]
            return "#%02X%02X%02X" % (r, g, b)
        # Ten: yanaklar (gözlerin altı, burnun iki yanı)
        yanak = np.concatenate([kare[y + int(h * .50):y + int(h * .65), x + int(w * .15):x + int(w * .32)],
                                kare[y + int(h * .50):y + int(h * .65), x + int(w * .68):x + int(w * .85)]], axis=1)
        # Saç: alnın üstü
        sac = kare[max(0, y - int(h * .18)):max(1, y - int(h * .04)), x + int(w * .3):x + int(w * .7)]
        return {"ten": ortanca(yanak) or "", "sac": ortanca(sac) or ""}
