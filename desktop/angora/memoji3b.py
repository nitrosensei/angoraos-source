"""Memoji 3B ağları (QML: import Angora.Memoji3B → MemojiAg).

Qt Quick 3D 6.8'de bir Model'e en çok 8 morph özniteliği bağlanabiliyor (konum+normal ile 4 ifade),
oysa Memoji kafasında 58 şekil anahtarı var. Bu yüzden karıştırma işlemcide (numpy) yapılır:
    konum = taban + Σ ağırlık·Δkonum,  normal = normalize(taban + Σ ağırlık·Δnormal)
Seyrek farklar yalnızca etkin (≠0) anahtarlar için toplanır; kafa (7 bin köşe) için ~1 ms.

Veri: desktop/memoji3b/memoji3b.npz (uret.py üretir). Her ağ için:
    <ad>/v (N,3) f32, <ad>/n (N,3) f32, <ad>/c (N,4) u8, <ad>/i (M,) u32, <ad>/k anahtar adları,
    <ad>/d<j>i köşe sırası, <ad>/d<j>p Δkonum (f16), <ad>/d<j>n Δnormal (f16)
    isteğe bağlı: <ad>/u (N,2) doku koordinatı (UV1), <ad>/b (N,) boyun ağırlığı (UV0.y; baş dönerken boyun
    gövdeyi izler, Memoji3B.qml boyunDuzelt). Rain tabanlı varlıklar (desktop/memoji3b/rain_uret.py) bunları kullanır.
"""
import os

import numpy as np
from PySide6.QtCore import Property, QByteArray, QObject, QUrl, Signal, Slot
from PySide6.QtGui import QVector3D
from PySide6.QtQml import QmlElement
from PySide6.QtQuick3D import QQuick3DGeometry

QML_IMPORT_NAME = "Angora.Memoji3B"
QML_IMPORT_MAJOR_VERSION = 1

_PAKET = {}
_AGLAR = {}


def _paket(yol):
    if yol not in _PAKET:
        _PAKET[yol] = np.load(yol) if os.path.exists(yol) else None
    return _PAKET[yol]


class _Ag:
    def __init__(self, z, ad):
        self.v = z[ad + "/v"].astype(np.float32)
        self.n = z[ad + "/n"].astype(np.float32)
        self.c = z[ad + "/c"].astype(np.float32) / 255.0
        self.i = z[ad + "/i"].astype(np.uint32)
        self.adlar = [str(a) for a in z[ad + "/k"]] if (ad + "/k") in z.files else []
        self.fark = {}
        for j, a in enumerate(self.adlar):
            self.fark[a] = (z["%s/d%di" % (ad, j)].astype(np.int64),
                            z["%s/d%dp" % (ad, j)].astype(np.float32),
                            z["%s/d%dn" % (ad, j)].astype(np.float32))
        self.alt = self.v.min(0)
        self.ust = self.v.max(0)
        # tampon: konum(3) normal(3) renk(4) uv0(2) uv1(2)
        self.tampon = np.zeros((len(self.v), 14), np.float32)
        self.tampon[:, 6:9] = self.c[:, :3]
        self.tampon[:, 9] = 1.0
        self.tampon[:, 10] = 1.0 - self.c[:, 3]     # UV0.x: çil (renk alfa kanalından)
        if (ad + "/b") in z.files:
            self.tampon[:, 11] = z[ad + "/b"].astype(np.float32)
        if (ad + "/u") in z.files:
            self.tampon[:, 12:14] = z[ad + "/u"].astype(np.float32)

    def hesapla(self, agirlik):
        """Artımlı karıştırma: yalnız ağırlığı değişen anahtarlar eklenir/çıkarılır ve yalnız onların dokunduğu
        köşelerin normali yeniden birimlenir. Canlı ifadede (kamera, göz kırpma) kare başına 2–6 anahtar değişir;
        yüz şekli/yaş/kaş gibi sabit 20+ anahtar her karede yeniden toplanmaz. Kayan nokta birikimi 500 güncellemede
        bir tam hesapla sıfırlanır."""
        eski = getattr(self, "_w", None)
        self._say = getattr(self, "_say", 0) + 1
        if eski is None or self._say % 500 == 0:
            p = self.v.copy()
            n = self.n.copy()
            for a, w in agirlik.items():
                f = self.fark.get(a)
                if f is None or not w:
                    continue
                idx, dp, dn = f
                p[idx] += dp * w
                n[idx] += dn * w
            self._p, self._n, self._w = p, n, dict(agirlik)
            self.tampon[:, 0:3] = p
            self.tampon[:, 3:6] = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)
            return self.tampon
        p, n = self._p, self._n
        dokunulan = []
        for a in set(eski) | set(agirlik):
            dw = agirlik.get(a, 0.0) - eski.get(a, 0.0)
            f = self.fark.get(a)
            if f is None or abs(dw) < 1e-7:
                continue
            idx, dp, dn = f
            p[idx] += dp * dw
            n[idx] += dn * dw
            dokunulan.append(idx)
        self._w = dict(agirlik)
        if dokunulan:
            idx = np.unique(np.concatenate(dokunulan)) if len(dokunulan) > 1 else dokunulan[0]
            self.tampon[idx, 0:3] = p[idx]
            nn = n[idx]
            self.tampon[idx, 3:6] = nn / np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-6)
        return self.tampon


def _ag(yol, ad):
    k = (yol, ad)
    if k not in _AGLAR:
        z = _paket(yol)
        _AGLAR[k] = _Ag(z, ad) if z is not None and (ad + "/v") in z.files else None
    return _AGLAR[k]


@QmlElement
class MemojiAg(QQuick3DGeometry):
    """dosya: .npz yolu (ya da file:// adresi), ad: ağ adı, agirlik: {anahtar: 0..1}."""
    degisti = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._dosya = ""
        self._ad = ""
        self._agirlik = {}
        self._ag = None
        self._son = None

    def _yukle(self):
        yol = self._dosya
        if yol.startswith("file:") or yol.startswith("qrc:"):
            yol = QUrl(yol).toLocalFile()
        ag = _ag(yol, self._ad) if yol and self._ad else None
        self._ag = ag
        self._son = None
        self.clear()
        if ag is None:
            self.update()
            return
        self.setStride(56)
        self.setPrimitiveType(QQuick3DGeometry.PrimitiveType.Triangles)
        self.addAttribute(QQuick3DGeometry.Attribute.PositionSemantic, 0, QQuick3DGeometry.Attribute.F32Type)
        self.addAttribute(QQuick3DGeometry.Attribute.NormalSemantic, 12, QQuick3DGeometry.Attribute.F32Type)
        self.addAttribute(QQuick3DGeometry.Attribute.ColorSemantic, 24, QQuick3DGeometry.Attribute.F32Type)
        self.addAttribute(QQuick3DGeometry.Attribute.TexCoord0Semantic, 40, QQuick3DGeometry.Attribute.F32Type)
        self.addAttribute(QQuick3DGeometry.Attribute.TexCoord1Semantic, 48, QQuick3DGeometry.Attribute.F32Type)
        self.addAttribute(QQuick3DGeometry.Attribute.IndexSemantic, 0, QQuick3DGeometry.Attribute.U32Type)
        self.setIndexData(QByteArray(ag.i.tobytes()))
        a, u = ag.alt - 0.2, ag.ust + 0.2       # ifadelerle büyüyebilir
        self.setBounds(QVector3D(*map(float, a)), QVector3D(*map(float, u)))
        self._guncelle()

    def _guncelle(self):
        ag = self._ag
        if ag is None:
            return
        w = {a: float(x) for a, x in self._agirlik.items() if a in ag.fark and x}
        anahtar = tuple(sorted((a, round(x, 4)) for a, x in w.items()))
        if anahtar == self._son:
            return
        self._son = anahtar
        self.setVertexData(QByteArray(ag.hesapla(w).tobytes()))
        self.update()

    def _dosya_al(self):
        return self._dosya

    def _dosya_ver(self, d):
        if d != self._dosya:
            self._dosya = d
            self._yukle()
            self.degisti.emit()

    def _ad_al(self):
        return self._ad

    def _ad_ver(self, a):
        if a != self._ad:
            self._ad = a
            self._yukle()
            self.degisti.emit()

    def _agirlik_al(self):
        return self._agirlik

    def _agirlik_ver(self, w):
        if hasattr(w, "toVariant"):
            w = w.toVariant()
        self._agirlik = dict(w or {})
        self._guncelle()
        self.degisti.emit()

    dosya = Property(str, _dosya_al, _dosya_ver, notify=degisti)
    ad = Property(str, _ad_al, _ad_ver, notify=degisti)
    agirlik = Property("QVariantMap", _agirlik_al, _agirlik_ver, notify=degisti)


# ── Kalite kademesi: yazılımsal çizicide (llvmpipe, softpipe, swrast) hafif yol, gerçek GPU'da yüksek ──
_KADEME = None


def kalite_kademesi():
    """'yuksek' ya da 'dusuk'. ANGORA_MEMOJI_KALITE ile zorlanabilir; yoksa GL_RENDERER bir kez okunur."""
    global _KADEME
    if _KADEME is None:
        z = os.environ.get("ANGORA_MEMOJI_KALITE", "").strip().lower()
        if z in ("yuksek", "dusuk"):
            _KADEME = z
        else:
            _KADEME = "yuksek"
            try:
                from PySide6.QtGui import QOffscreenSurface, QOpenGLContext
                ctx = QOpenGLContext(); ctx.create()
                yuz = QOffscreenSurface(); yuz.setFormat(ctx.format()); yuz.create()
                if ctx.makeCurrent(yuz):
                    r = ctx.functions().glGetString(0x1F01) or ""  # GL_RENDERER
                    r = (r.decode(errors="ignore") if isinstance(r, bytes) else str(r)).lower()
                    ctx.doneCurrent()
                    if any(s in r for s in ("llvmpipe", "softpipe", "swrast", "software", "lavapipe")):
                        _KADEME = "dusuk"
            except Exception:
                pass
    return _KADEME


@QmlElement
class MemojiKalite(QObject):
    """QML: MemojiKalite { id: q } → q.yuksek"""
    def __init__(self, parent=None):
        super().__init__(parent)

    def _y(self):
        return kalite_kademesi() == "yuksek"
    yuksek = Property(bool, _y, constant=True)


# ── Çıkartma dosyası denetimi (QML: MemojiCekim { id: cekim } → cekim.bosMu(yol)) ──
# Tablette (PowerVR, OpenGL ES) Qt Quick 3D'nin çekimi boş ya da yalnız kenarda ince bir şerit veriyordu; o sürümün
# yazdığı çıkartmalar "yok" sayılır. Tablette 3B çekim yapılmaz (önceden çizilmiş resimler: memoji3b/hazir_uret.py).
@QmlElement
class MemojiCekim(QObject):
    def __init__(self, parent=None):
        super().__init__(parent)

    @Slot(str, result=bool)
    def bosMu(self, yol):
        """Dosya yok, açılmıyor ya da (neredeyse) tümüyle saydam mı."""
        try:
            from PySide6.QtGui import QImage
            im = QImage(yol)
            if im.isNull():
                return True
            if not im.hasAlphaChannel():
                return False
            im = im.convertToFormat(QImage.Format.Format_RGBA8888)
            a = np.frombuffer(im.constBits(), np.uint8, im.sizeInBytes()).reshape(im.height(), im.bytesPerLine())
            alfa = a[:, :im.width() * 4].reshape(im.height(), im.width(), 4)[..., 3]
            return float((alfa > 32).mean()) < 0.03       # resmin %3'ünden azı dolu: boş
        except Exception:  # noqa: BLE001
            return True
