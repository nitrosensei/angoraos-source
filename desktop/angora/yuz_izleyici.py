"""Yüz izleme: MediaPipe Face Landmarker hattının numpy + onnxruntime + OpenCV ile yeniden yazımı.

Hat (MediaPipe ile aynı):
  1. BlazeFace kısa menzil algılayıcı (128×128) → yüz kutusu + 6 nokta (yalnızca iz kaybolunca çalışır)
  2. Göz noktalarından dönüklük → döndürülmüş kare bölge (1.5×) → 256×256 kırpma
  3. Yüz noktaları modeli → 478 nokta (468 yüz + 10 iris) + yüz var skoru
  4. 146 seçili noktanın piksel x,y'si → blendshape modeli → ARKit ifade değerleri
  5. Bir sonraki karenin bölgesi bu karenin noktalarından çıkar (izleme; algılayıcı atlanır)
  6. Baş dönüşü: MediaPipe'ın kanonik yüz modelinin 33 ağırlıklı noktasına ağırlıklı Kabsch (SVD)
  7. Yumuşatma: tek-avro (one-euro) süzgeci, ifadelere ve açılara ayrı ayrı

Modeller: face_detector.onnx, face_landmarks_detector.onnx, face_blendshapes.onnx
(MediaPipe face_landmarker.task, Apache-2.0; bkz. desktop/yuz/LISANS).

Sağ/sol kuralı:
  `isle()` kareyi olduğu gibi yorumlar: ifade adlarındaki Left/Right, karedeki kişinin KENDİ sol/sağıdır
  (ARKit kuralı) ve baş dönüşü, avatarın karedeki yüzle aynı görünmesi için gereken dönüştür.
  Kamera karesi önce yatay çevrilirse (KameraArka böyle yapar) avatar kullanıcıyı AYNA gibi taklit eder,
  iOS Memoji'deki gibi: kullanıcı SOL gözünü kırparsa ekranın SOLUNDAKİ göz kapanır; bu avatarın kendi
  SAĞ gözüdür ve `eyeBlinkRight` olarak gelir. Avatar modeli ARKit adlarını kendi anatomisine göre
  taşıdığı için QML tarafında hiçbir yer değiştirme gerekmez.

Baş dönüşü (Qt Quick 3D eksenleri: +X sağ, +Y yukarı, +Z izleyiciye doğru, sağ el kuralı):
  quat = [w, x, y, z]  → QML: Node.rotation = Qt.quaternion(w, x, y, z)
  yaw/pitch/roll (derece) → Node.eulerRotation = Qt.vector3d(pitch, yaw, roll)
  yaw  > 0: yüz ekranın sağına döner;  pitch > 0: yüz aşağı bakar;  roll > 0: baş saat yönünün tersine yatar.

Görüntü yalnızca bellekte işlenir; hiçbir yere yazılmaz ya da gönderilmez.
"""
import contextlib
import math
import os
import sys
import time

import numpy as np

try:
    import cv2
except ImportError:          # OpenCV yoksa izleyici kurulamaz
    cv2 = None
try:
    import onnxruntime as ort
except ImportError:          # Debian: python3-onnxruntime
    ort = None

MODEL_DIZINLERI = [
    os.environ.get("ANGORA_YUZ_MODELLERI", ""),
    "/usr/share/angora/yuz",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "yuz"),   # geliştirme: desktop/yuz
]

# MediaPipe blendshape modelinin çıktı sırası; 0. sıradaki "_neutral" atılır.
_MP_ADLARI = [
    "_neutral", "browDownLeft", "browDownRight", "browInnerUp", "browOuterUpLeft", "browOuterUpRight",
    "cheekPuff", "cheekSquintLeft", "cheekSquintRight", "eyeBlinkLeft", "eyeBlinkRight",
    "eyeLookDownLeft", "eyeLookDownRight", "eyeLookInLeft", "eyeLookInRight", "eyeLookOutLeft",
    "eyeLookOutRight", "eyeLookUpLeft", "eyeLookUpRight", "eyeSquintLeft", "eyeSquintRight",
    "eyeWideLeft", "eyeWideRight", "jawForward", "jawLeft", "jawOpen", "jawRight", "mouthClose",
    "mouthDimpleLeft", "mouthDimpleRight", "mouthFrownLeft", "mouthFrownRight", "mouthFunnel",
    "mouthLeft", "mouthLowerDownLeft", "mouthLowerDownRight", "mouthPressLeft", "mouthPressRight",
    "mouthPucker", "mouthRight", "mouthRollLower", "mouthRollUpper", "mouthShrugLower",
    "mouthShrugUpper", "mouthSmileLeft", "mouthSmileRight", "mouthStretchLeft", "mouthStretchRight",
    "mouthUpperUpLeft", "mouthUpperUpRight", "noseSneerLeft", "noseSneerRight",
]
# ARKit'in 52 adı: MediaPipe'ın 51'i (aynı sırayla) + tongueOut (MediaPipe vermiyor, hep 0).
IFADE_ADLARI = _MP_ADLARI[1:] + ["tongueOut"]

# MediaPipe face_blendshapes_graph.cc: kLandmarksSubsetIdxs (146 nokta)
_BLENDSHAPE_NOKTALARI = np.array([
    0, 1, 4, 5, 6, 7, 8, 10, 13, 14, 17, 21, 33, 37, 39, 40, 46, 52, 53, 54, 55, 58, 61, 63, 65, 66,
    67, 70, 78, 80, 81, 82, 84, 87, 88, 91, 93, 95, 103, 105, 107, 109, 127, 132, 133, 136, 144, 145,
    146, 148, 149, 150, 152, 153, 154, 155, 157, 158, 159, 160, 161, 162, 163, 168, 172, 173, 176, 178,
    181, 185, 191, 195, 197, 234, 246, 249, 251, 263, 267, 269, 270, 276, 282, 283, 284, 285, 288, 291,
    293, 295, 296, 297, 300, 308, 310, 311, 312, 314, 317, 318, 321, 323, 324, 332, 334, 336, 338, 356,
    361, 362, 365, 373, 374, 375, 377, 378, 379, 380, 381, 382, 384, 385, 386, 387, 388, 389, 390, 397,
    398, 400, 402, 405, 409, 415, 454, 466, 468, 469, 470, 471, 472, 473, 474, 475, 476, 477,
], dtype=np.int64)

# MediaPipe kanonik yüz modeli (geometry_pipeline_metadata_landmarks): procrustes noktaları.
# (nokta no, ağırlık, x, y, z) — x izleyicinin sağı, y yukarı, z izleyiciye doğru, birim ~cm.
_KANONIK = np.array([
    (4, 0.07091, 0.0, -0.4632, 7.5866), (6, 0.03210, 0.0, 2.4733, 5.7886), (10, 0.00845, 0.0, 8.2618, 4.4815),
    (33, 0.05872, -4.4459, 2.664, 3.1734), (54, 0.00767, -6.2793, 6.6154, 1.4259),
    (67, 0.00908, -3.524, 8.006, 3.7292), (117, 0.00979, -5.2587, 0.9458, 2.9743),
    (119, 0.01457, -3.3007, 0.8616, 3.8728), (121, 0.01859, -1.8207, 1.468, 4.2241),
    (127, 0.00520, -7.7431, 2.365, -2.0052), (129, 0.12063, -1.7858, -0.9783, 4.8505),
    (132, 0.00556, -7.2709, -2.8909, -2.2525), (133, 0.05329, -1.8564, 2.5852, 3.7579),
    (136, 0.06689, -5.0853, -7.1786, 0.7147), (143, 0.01482, -6.4076, 2.236, 1.5608),
    (147, 0.01426, -6.2349, -1.9444, 1.6635), (198, 0.02546, -1.2468, 0.2303, 5.681),
    (205, 0.04725, -3.8329, -1.5373, 4.1377), (263, 0.05872, 4.4459, 2.664, 3.1734),
    (284, 0.00767, 6.2793, 6.6154, 1.4259), (297, 0.00908, 3.524, 8.006, 3.7292),
    (346, 0.00979, 5.2587, 0.9458, 2.9743), (348, 0.01457, 3.3007, 0.8616, 3.8728),
    (350, 0.01859, 1.8207, 1.468, 4.2241), (356, 0.00520, 7.7431, 2.365, -2.0052),
    (358, 0.12063, 1.7858, -0.9783, 4.8505), (361, 0.00556, 7.2709, -2.8909, -2.2525),
    (362, 0.05329, 1.8564, 2.5852, 3.7579), (365, 0.06689, 5.0853, -7.1786, 0.7147),
    (372, 0.01482, 6.4076, 2.236, 1.5608), (376, 0.01426, 6.2349, -1.9444, 1.6635),
    (420, 0.02546, 1.2468, 0.2303, 5.681), (425, 0.04725, 3.8329, -1.5373, 4.1377),
])
_K_NO = _KANONIK[:, 0].astype(np.int64)
_K_AGIRLIK = _KANONIK[:, 1] / _KANONIK[:, 1].sum()
_K_NOKTA = _KANONIK[:, 2:5]
_K_MERKEZ = (_K_AGIRLIK[:, None] * _K_NOKTA).sum(0)

ALGILAMA_ESIGI = 0.5        # MediaPipe min_face_detection_confidence
IZLEME_ESIGI = 0.5          # MediaPipe min_tracking_confidence / yüz var skoru
NMS_ESIGI = 0.3
BOLGE_OLCEK = 1.5           # yüz kutusu → kırpma bölgesi


def _capalar():
    """BlazeFace kısa menzil SSD çapaları (896 adet): adımlar 8,16,16,16; konum başına 2/6 çapa."""
    adimlar = [8, 16, 16, 16]
    capa = []
    i = 0
    while i < len(adimlar):
        j = i
        while j < len(adimlar) and adimlar[j] == adimlar[i]:
            j += 1
        adet = 2 * (j - i)                 # her katman: en-boy 1.0 + ara ölçek
        n = math.ceil(128 / adimlar[i])
        for y in range(n):
            for x in range(n):
                capa += [((x + 0.5) / n, (y + 0.5) / n)] * adet
        i = j
    return np.array(capa, dtype=np.float32)


@contextlib.contextmanager
def _sessiz_stderr():
    """C düzeyindeki stderr çıktısını (fd 2) geçici olarak /dev/null'a yönlendirir."""
    try:
        sys.stderr.flush()
        eski = os.dup(2)
        bos = os.open(os.devnull, os.O_WRONLY)
    except OSError:
        yield
        return
    try:
        os.dup2(bos, 2)
        yield
    finally:
        os.dup2(eski, 2)
        os.close(eski)
        os.close(bos)


def _aci_duzelt(a):
    return a - 2 * math.pi * math.floor((a + math.pi) / (2 * math.pi))


class _TekAvro:
    """One-euro süzgeci (vektör). Yavaş harekette titremeyi keser, hızlı harekette gecikmez."""

    def __init__(self, min_kesim, beta, d_kesim=1.0):
        self.min_kesim, self.beta, self.d_kesim = min_kesim, beta, d_kesim
        self.x = self.dx = self.t = None

    @staticmethod
    def _alfa(dt, kesim):
        tau = 1.0 / (2 * math.pi * kesim)
        return 1.0 / (1.0 + tau / dt)

    def __call__(self, x, t):
        if self.x is None:
            self.x, self.dx, self.t = x.copy(), np.zeros_like(x), t
            return x
        dt = max(t - self.t, 1e-3)
        self.t = t
        self.dx += self._alfa(dt, self.d_kesim) * ((x - self.x) / dt - self.dx)
        kesim = self.min_kesim + self.beta * np.abs(self.dx)
        a = 1.0 / (1.0 + 1.0 / (2 * math.pi * kesim * dt))
        self.x += a * (x - self.x)
        return self.x.copy()

    def sifirla(self):
        self.x = self.dx = self.t = None


def _quat_carp(a, b):
    w1, x1, y1, z1 = a
    w2, x2, y2, z2 = b
    return [w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2, w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2,
            w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2, w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2]


def euler_quat(pitch, yaw, roll):
    """Qt'nin eulerRotation sırası (R = Ry·Rx·Rz), derece → [w, x, y, z]."""
    p, y, r = (math.radians(v) / 2 for v in (pitch, yaw, roll))
    q = _quat_carp(_quat_carp([math.cos(y), 0, math.sin(y), 0], [math.cos(p), math.sin(p), 0, 0]),
                   [math.cos(r), 0, 0, math.sin(r)])
    if q[0] < 0:
        q = [-v for v in q]
    return [float(v) for v in q]


class _DnnOturum:
    """onnxruntime.InferenceSession'ın burada kullanılan kısmı, cv2.dnn ile (girdi tek, NHWC olduğu gibi verilir)."""
    class _Ad:
        def __init__(self, ad):
            self.name = ad

    def __init__(self, yol):
        self._ag = cv2.dnn.readNetFromONNX(yol)
        self._ciktilar = list(self._ag.getUnconnectedOutLayersNames())

    def get_inputs(self):
        return [self._Ad("girdi")]

    def get_outputs(self):
        return [self._Ad(a) for a in self._ciktilar]

    def run(self, adlar, girdiler):
        self._ag.setInput(next(iter(girdiler.values())))
        tumu = dict(zip(self._ciktilar, self._ag.forward(self._ciktilar)))   # dnn 5 hepsini birden ister
        return [tumu[a] for a in (adlar or self._ciktilar)]


class YuzIzleyici:
    """Kullanım:
        iz = YuzIzleyici()
        sonuc = iz.isle(bgr_kare)     # yüz yoksa None
        sonuc["ifadeler"]["jawOpen"], sonuc["bas"]["quat"]
    """

    def __init__(self, model_dizini=None, is_parcacigi=2, yumusat=True, noktalar=False):
        if cv2 is None:
            raise RuntimeError("OpenCV (python3-opencv) kurulu değil")
        if ort is None and not hasattr(cv2, "dnn"):
            raise RuntimeError("onnxruntime (python3-onnxruntime) kurulu değil")
        dizin = model_dizini or next((d for d in MODEL_DIZINLERI
                                      if d and os.path.isfile(os.path.join(d, "face_landmarks_detector.onnx"))), None)
        if dizin is None:
            raise RuntimeError("Yüz modelleri bulunamadı (/usr/share/angora/yuz)")
        if ort is not None:
            sec = ort.SessionOptions()
            sec.intra_op_num_threads = is_parcacigi
            sec.inter_op_num_threads = 1
            sec.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
            sec.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
            sec.log_severity_level = 3

            def oturum(ad):
                return ort.InferenceSession(os.path.join(dizin, ad), sess_options=sec,
                                            providers=["CPUExecutionProvider"])
        else:
            # onnxruntime yoksa (AngoraOS Mobile: kök imajda ~80 MB yer tutuyor) aynı modeller OpenCV'nin dnn
            # modülüyle çalışır; tablette (Helio P22, 4 iş parçacığı) kare başına ~45 ms.
            cv2.setNumThreads(max(is_parcacigi, 4))

            def oturum(ad):
                return _DnnOturum(os.path.join(dizin, ad))
        # Debian onnxruntime 1.21, ilk oturumda ONNX şemalarını sistem libonnx'iyle çift kaydeder ve
        # stderr'e ~570 satır zararsız "Schema error" basar. Yalnızca oturum kurulurken susturulur;
        # gerçek hatalar Python istisnası olarak gelir.
        with _sessiz_stderr():
            self._algilayici = oturum("face_detector.onnx")
            self._noktaci = oturum("face_landmarks_detector.onnx")
            self._ifadeci = oturum("face_blendshapes.onnx")
        self._a_girdi = self._algilayici.get_inputs()[0].name
        self._n_girdi = self._noktaci.get_inputs()[0].name
        self._n_cikti = [o.name for o in self._noktaci.get_outputs()][:2]    # noktalar, yüz var skoru
        self._i_girdi = self._ifadeci.get_inputs()[0].name
        self._capa = _capalar()
        self._bolge = None               # (cx, cy, w, h, dönüş) piksel; None → algılayıcı çalışır
        self._yumusat = yumusat
        self._noktalar_ver = noktalar
        self._ifade_suzgec = _TekAvro(min_kesim=3.0, beta=8.0)
        self._aci_suzgec = _TekAvro(min_kesim=1.5, beta=0.02)
        self.son_noktalar = None         # (478, 3) piksel; ten/saç tahmini gibi işler için
        self.sure = {}                   # son karenin aşama süreleri (ms)

    # ── 1. Algılama ──
    def _algila(self, kare):
        H, W = kare.shape[:2]
        o = 128.0 / max(W, H)
        w2, h2 = max(1, round(W * o)), max(1, round(H * o))
        tuval = np.zeros((128, 128, 3), np.uint8)
        x0, y0 = (128 - w2) // 2, (128 - h2) // 2
        tuval[y0:y0 + h2, x0:x0 + w2] = cv2.resize(kare, (w2, h2), interpolation=cv2.INTER_AREA)
        girdi = cv2.cvtColor(tuval, cv2.COLOR_BGR2RGB).astype(np.float32) * (2 / 255.0) - 1.0
        reg, sinif = self._algilayici.run(None, {self._a_girdi: girdi[None]})
        reg, puan = reg[0], 1.0 / (1.0 + np.exp(-np.clip(sinif[0, :, 0].astype(np.float64), -100, 100)))
        en = int(np.argmax(puan))
        if puan[en] < ALGILAMA_ESIGI:
            return None
        # Kutular (128'lik tuvalde normalize): cx, cy, w, h
        kutu = np.empty((len(reg), 4), np.float32)
        kutu[:, 0:2] = reg[:, 0:2] / 128.0 + self._capa
        kutu[:, 2:4] = reg[:, 2:4] / 128.0
        # Ağırlıklı NMS: en iyi kutuyla örtüşenlerin skor ağırlıklı ortalaması (tek yüz yeterli)
        def koseler(k):
            return np.stack([k[..., 0] - k[..., 2] / 2, k[..., 1] - k[..., 3] / 2,
                             k[..., 0] + k[..., 2] / 2, k[..., 1] + k[..., 3] / 2], -1)
        aday = np.where(puan >= ALGILAMA_ESIGI)[0]
        kb, ka = koseler(kutu[en]), koseler(kutu[aday])
        ix = np.clip(np.minimum(kb[2], ka[:, 2]) - np.maximum(kb[0], ka[:, 0]), 0, None)
        iy = np.clip(np.minimum(kb[3], ka[:, 3]) - np.maximum(kb[1], ka[:, 1]), 0, None)
        kesisim = ix * iy
        iou = kesisim / (kutu[en, 2] * kutu[en, 3] + kutu[aday, 2] * kutu[aday, 3] - kesisim + 1e-9)
        grup = aday[iou > NMS_ESIGI]
        ag = puan[grup][:, None]
        k = (kutu[grup] * ag).sum(0) / ag.sum()
        gn = (reg[grup, 4:8] * ag).sum(0) / ag.sum()           # 0: göz, 1: diğer göz (x,y)
        gozler = gn.reshape(2, 2) / 128.0 + (self._capa[grup] * ag).sum(0) / ag.sum()
        # Tuvalden görüntü piksellerine
        def piksel(x, y):
            return (x * 128 - x0) / o, (y * 128 - y0) / o
        cx, cy = piksel(k[0], k[1])
        bw, bh = k[2] * 128 / o, k[3] * 128 / o
        (ax, ay), (bx, by) = piksel(*gozler[0]), piksel(*gozler[1])
        donus = _aci_duzelt(-math.atan2(-(by - ay), bx - ax))
        return self._bolge_yap(cx, cy, bw, bh, donus), float(puan[en])

    @staticmethod
    def _bolge_yap(cx, cy, w, h, donus):
        kenar = max(w, h) * BOLGE_OLCEK
        return (cx, cy, kenar, kenar, donus)

    def _noktalardan_bolge(self, n):
        x0, y0 = n[:, 0].min(), n[:, 1].min()
        x1, y1 = n[:, 0].max(), n[:, 1].max()
        donus = _aci_duzelt(-math.atan2(-(n[263, 1] - n[33, 1]), n[263, 0] - n[33, 0]))
        return self._bolge_yap((x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0, donus)

    # ── 2-3. Kırpma + noktalar ──
    def _noktala(self, kare, bolge):
        cx, cy, w, h, r = bolge
        c, s = math.cos(r), math.sin(r)
        # Kırpma pikseli (u,v) → görüntü: merkez + R·((u/256-0.5)w, (v/256-0.5)h)
        A = np.array([[c * w / 256, -s * h / 256], [s * w / 256, c * h / 256]], np.float64)
        t = np.array([cx, cy]) - A @ np.array([128.0, 128.0])
        M = np.hstack([A, t[:, None]])
        kirp = cv2.warpAffine(kare, M, (256, 256), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP,
                              borderMode=cv2.BORDER_REPLICATE)
        girdi = cv2.cvtColor(kirp, cv2.COLOR_BGR2RGB).astype(np.float32) * (1 / 255.0)
        ham, var = self._noktaci.run(self._n_cikti, {self._n_girdi: girdi[None]})
        skor = 1.0 / (1.0 + math.exp(-float(np.clip(var.ravel()[0], -100, 100))))
        n = ham.reshape(-1, 3).astype(np.float64)
        p = n[:, :2] @ A.T + t
        z = n[:, 2] * (w / 256.0)
        return np.column_stack([p, z]), skor, girdi

    # ── 6. Baş dönüşü ──
    @staticmethod
    def _bas_donusu(n):
        # Gözlem: x sağ, y yukarı, z izleyiciye (MediaPipe z: kameraya yaklaştıkça küçülür)
        g = np.column_stack([n[_K_NO, 0], -n[_K_NO, 1], -n[_K_NO, 2]])
        gm = (_K_AGIRLIK[:, None] * g).sum(0)
        H = (_K_AGIRLIK[:, None] * (_K_NOKTA - _K_MERKEZ)).T @ (g - gm)
        U, _, Vt = np.linalg.svd(H)
        d = np.sign(np.linalg.det(Vt.T @ U.T)) or 1.0
        R = Vt.T @ np.diag([1.0, 1.0, d]) @ U.T          # kanonik → gözlem
        # R = Ry(yaw)·Rx(pitch)·Rz(roll)
        pitch = math.degrees(math.asin(max(-1.0, min(1.0, -R[1, 2]))))
        yaw = math.degrees(math.atan2(R[0, 2], R[2, 2]))
        roll = math.degrees(math.atan2(R[1, 0], R[1, 1]))
        return np.array([yaw, pitch, roll])

    # ── Ana çağrı ──
    def isle(self, bgr_kare, zaman=None):
        """Bir BGR karesini işler. Yüz yoksa None; varsa
        {"ifadeler": {ARKit adı: 0..1} (52 ad), "bas": {"yaw", "pitch", "roll" (derece), "quat": [w,x,y,z]},
         "noktalar": [[x, y, z], ...] (478, x/y kareye göre 0..1; yalnızca noktalar=True ise)}"""
        t0 = time.perf_counter()
        zaman = time.monotonic() if zaman is None else zaman
        self.sure = {}
        n = None
        for _ in range(2):
            yeni = self._bolge is None
            if yeni:
                a = self._algila(bgr_kare)
                self.sure["algilama"] = (time.perf_counter() - t0) * 1000
                if a is None:
                    self._sifirla()
                    return None
                self._bolge = a[0]
            t1 = time.perf_counter()
            n, skor, _ = self._noktala(bgr_kare, self._bolge)
            self.sure["noktalar"] = (time.perf_counter() - t1) * 1000
            if skor >= IZLEME_ESIGI:
                break
            n, self._bolge = None, None   # iz kayboldu → aynı karede bir kez algılayıcıyla dene
            if yeni:
                break
        if n is None:
            self._sifirla()
            return None
        self._bolge = self._noktalardan_bolge(n)
        self.son_noktalar = n
        t2 = time.perf_counter()
        bs = self._ifadeci.run(None, {self._i_girdi: n[_BLENDSHAPE_NOKTALARI, :2].astype(np.float32)[None]})[0]
        ifade = np.clip(np.asarray(bs, np.float64).ravel()[1:], 0.0, 1.0)
        acilar = self._bas_donusu(n)
        self.sure["ifade"] = (time.perf_counter() - t2) * 1000
        if self._yumusat:
            ifade = np.clip(self._ifade_suzgec(ifade, zaman), 0.0, 1.0)
            acilar = self._aci_suzgec(acilar, zaman)
        yaw, pitch, roll = (float(v) for v in acilar)
        sonuc = {
            "ifadeler": {**{ad: float(v) for ad, v in zip(IFADE_ADLARI, ifade)}, "tongueOut": 0.0},
            "bas": {"yaw": yaw, "pitch": pitch, "roll": roll, "quat": euler_quat(pitch, yaw, roll)},
        }
        if self._noktalar_ver:
            H, W = bgr_kare.shape[:2]
            sonuc["noktalar"] = (n / np.array([W, H, W])).round(5).tolist()
        self.sure["toplam"] = (time.perf_counter() - t0) * 1000
        return sonuc

    def _sifirla(self):
        self._bolge = None
        self.son_noktalar = None
        self._ifade_suzgec.sifirla()
        self._aci_suzgec.sifirla()

    def sifirla(self):
        """İzlemeyi bırak (ör. kamera değişince); bir sonraki kare algılayıcıyla başlar."""
        self._sifirla()
