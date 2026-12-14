"""Yüz Tanıma yardımcı süreci (AngoraOS Mobile): ön kamera → yüz bulma (YuNet) → yüz izi (SFace, 128 sayı).

Kabuk ve Ayarlar bu modülü ayrı süreç olarak çalıştırır (python3 -m angora.yuz_tanima): kamera sürücüsü (Android
kamera katmanı, gst-droid) ya da OpenCV çökerse kabuk etkilenmez. Komutlar standart girdiden satır satır gelir,
olaylar standart çıktıya JSON satırı olarak yazılır.

Komutlar:
  kaydet <yatay 0|1>          yüz kaydı: farklı açılardan 15 örnek toplar, yüz izlerini kaydeder
  dogrula <saniye> <yatay>    kayıtlı yüzle karşılaştır (en çok <saniye> sn)
  foto <yol> <yatay>          canlı önizleme; "cek" gelince kareyi kare biçimde <yol>'a kaydeder (hesap resmi)
  cek                         foto kipinde deklanşör
  dur                         süren işi bırak, kamerayı kapat
  cik                         süreçten çık

Olaylar: {"olay": "durum", "durum": "aciliyor|bakiyor|yuz|tamam|yok|hata", "ileti": "...", "ilerleme": 0..1}
         {"olay": "kare", "yol": "<önizleme jpeg>"}          (kaydet ve foto kiplerinde, saniyede ~8)
         {"olay": "sonuc", "is": "kaydet|dogrula|foto", "ok": true|false, "ileti": "..."}

Gizlilik: görüntü yalnız bellekte işlenir; diske yalnız yüz izleri (sayı dizisi) yazılır: ~/.config/angora/yuz/yuz.json
(klasör 0700, dosya 0600). Önizleme kareleri kullanıcının çalışma dizinindedir (/run/user/<uid>, bellekte) ve iş
bitince silinir. Bu yöntem canlılık denetimi yapmaz: yüzün iyi bir fotoğrafı da tanınabilir (Ayarlar bunu söyler).
"""
import json
import os
import re
import sys
import threading
import time

MODEL_DIZIN = os.environ.get("ANGORA_YUZ_MODELLER", "/usr/share/angora/modeller/yuz")
YUNET = os.path.join(MODEL_DIZIN, "yunet.onnx")
SFACE = os.path.join(MODEL_DIZIN, "sface.onnx")
VERI_DIZIN = os.path.expanduser("~/.config/angora/yuz")
VERI = os.path.join(VERI_DIZIN, "yuz.json")
CALISMA = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "angora-yuz")

KAMERA = 1                 # droidcamsrc camera-device: 0 arka, 1 ön kamera
GEN, YUK = 640, 480        # vizör çözünürlüğü (yüz için yeterli, işlemciyi yormaz)
ORNEK = 15                 # kayıtta toplanan yüz izi sayısı
ESIK = 0.42                # SFace kosinüs benzerliği (OpenCV önerisi 0.363; biraz daha sıkı)
ARDISIK = 2                # eşleşme için üst üste tutması gereken kare


def destekleniyor():
    """Model dosyaları, OpenCV (yüz modülleriyle) ve gst-droid kamera eklentisi var mı (kamerayı açmadan)."""
    import importlib.util
    if not (os.path.exists(YUNET) and os.path.exists(SFACE)):
        return False
    if importlib.util.find_spec("cv2") is None or importlib.util.find_spec("gi") is None:
        return False
    return any(os.path.exists(os.path.join(d, "libgstdroid.so"))
               for d in ("/usr/lib/aarch64-linux-gnu/gstreamer-1.0", "/usr/lib/gstreamer-1.0"))


def kayitli():
    try:
        with open(VERI, encoding="utf-8") as f:
            return len(json.load(f).get("izler", [])) > 0
    except (OSError, ValueError):
        return False


def sil():
    try:
        os.remove(VERI)
    except FileNotFoundError:
        pass
    return not os.path.exists(VERI)


def _yaz(**olay):
    sys.stdout.write(json.dumps(olay, ensure_ascii=False) + "\n")
    sys.stdout.flush()


class Kamera:
    """droidcamsrc vizöründen en son kareyi (BGR) verir. Açılış ~1,5 sn sürer."""
    def __init__(self):
        import gi
        gi.require_version("Gst", "1.0")
        from gi.repository import Gst
        Gst.init(None)
        self.Gst = Gst
        self.boru = Gst.parse_launch(
            f"droidcamsrc camera-device={KAMERA} name=k k.vfsrc ! video/x-raw,format=NV21,width={GEN},height={YUK} "
            "! appsink name=a max-buffers=1 drop=true sync=false")
        self.alici = self.boru.get_by_name("a")
        if self.boru.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
            self.boru.set_state(Gst.State.NULL)
            raise RuntimeError("Kamera açılamadı")

    def kare(self, bekle=2.0):
        import numpy as np
        import cv2
        o = self.alici.emit("try-pull-sample", int(bekle * self.Gst.SECOND))
        if o is None:
            return None
        cs = o.get_caps().to_string()
        g = int(re.search(r"width=\(int\)(\d+)", cs)[1])
        y = int(re.search(r"height=\(int\)(\d+)", cs)[1])
        tampon = o.get_buffer()
        ok, m = tampon.map(self.Gst.MapFlags.READ)
        if not ok:
            return None
        try:
            yuv = np.frombuffer(m.data, np.uint8)[: g * y * 3 // 2].reshape(y * 3 // 2, g).copy()
        finally:
            tampon.unmap(m)
        return cv2.cvtColor(yuv, cv2.COLOR_YUV2BGR_NV21)

    def kapat(self):
        try:
            self.boru.set_state(self.Gst.State.NULL)
        except Exception:  # noqa: BLE001
            pass


class Yuz:
    def __init__(self):
        import cv2
        self.cv2 = cv2
        self.bulucu = cv2.FaceDetectorYN.create(YUNET, "", (320, 240), 0.85, 0.3, 20)
        self.tanici = cv2.FaceRecognizerSF.create(SFACE, "")
        self.donus = None      # karede yüzün dik durduğu döndürme (None, 0, 1, 2 → cv2.ROTATE_*)

    def dondur(self, kare, d):
        return kare if d is None else self.cv2.rotate(kare, d)

    def bul(self, kare):
        """En büyük yüz: (döndürülmüş kare, yüz satırı) ya da (döndürülmüş kare, None)."""
        cv2 = self.cv2
        olcek = 320.0 / kare.shape[1]
        kucuk = cv2.resize(kare, (320, int(round(kare.shape[0] * olcek))))
        self.bulucu.setInputSize((kucuk.shape[1], kucuk.shape[0]))
        _, yuzler = self.bulucu.detect(kucuk)
        if yuzler is None or not len(yuzler):
            return None
        y = max(yuzler, key=lambda r: r[2] * r[3]).copy()
        y[:14] /= olcek
        return y

    def bul_donerek(self, kare, yatay):
        """Ekran dik tutulunca ön kamera görüntüsü yan gelir: yüz bulunana dek dört yön denenir, bulunan yön akılda kalır."""
        cv2 = self.cv2
        sira = [self.donus] if self.donus is not None or yatay else []
        for d in [None, cv2.ROTATE_90_CLOCKWISE, cv2.ROTATE_90_COUNTERCLOCKWISE, cv2.ROTATE_180] if yatay else \
                [cv2.ROTATE_90_CLOCKWISE, cv2.ROTATE_90_COUNTERCLOCKWISE, None, cv2.ROTATE_180]:
            if d not in sira:
                sira.append(d)
        for d in sira:
            k = self.dondur(kare, d)
            y = self.bul(k)
            if y is not None:
                self.donus = d
                return k, y
        return self.dondur(kare, self.donus if self.donus is not None else (None if yatay else cv2.ROTATE_90_CLOCKWISE)), None

    def iz(self, kare, yuz):
        import numpy as np
        hizali = self.tanici.alignCrop(kare, yuz)
        v = self.tanici.feature(hizali).flatten().astype(np.float32)
        return v / (np.linalg.norm(v) + 1e-9)


def _onizleme(kare, yuz, sayac):
    """Ayna görüntüsü (ön kamera), kare biçimde 360 px; yüz varsa yüz ortada."""
    import cv2
    h, w = kare.shape[:2]
    kenar = min(h, w)
    if yuz is not None:
        cx, cy = yuz[0] + yuz[2] / 2, yuz[1] + yuz[3] / 2
    else:
        cx, cy = w / 2, h / 2
    x0 = int(max(0, min(w - kenar, cx - kenar / 2)))
    y0 = int(max(0, min(h - kenar, cy - kenar / 2)))
    k = cv2.flip(cv2.resize(kare[y0:y0 + kenar, x0:x0 + kenar], (360, 360)), 1)
    os.makedirs(CALISMA, mode=0o700, exist_ok=True)
    yol = os.path.join(CALISMA, f"onizleme-{sayac % 2}.jpg")
    cv2.imwrite(yol + ".yeni.jpg", k, [cv2.IMWRITE_JPEG_QUALITY, 80])
    os.replace(yol + ".yeni.jpg", yol)
    return yol


class Is(threading.Thread):
    def __init__(self, tur, arg, yuz):
        super().__init__(daemon=True)
        self.tur, self.arg, self.yuz = tur, arg, yuz
        self.dur = threading.Event()
        self.cek = threading.Event()

    def run(self):
        kamera = None
        if self.tur == "dogrula" and not kayitli():
            _yaz(olay="sonuc", **{"is": "dogrula"}, ok=False, ileti="Kayıtlı yüz yok")
            return
        try:
            _yaz(olay="durum", durum="aciliyor", ileti="Kamera açılıyor…", ilerleme=0)
            try:
                kamera = Kamera()
            except Exception as e:  # noqa: BLE001
                _yaz(olay="sonuc", **{"is": self.tur}, ok=False,
                     ileti="Ön kamera açılamadı. Kamerayı kullanan başka bir uygulama varsa kapatıp yeniden deneyin.")
                print("yuz_tanima: kamera:", e, file=sys.stderr)
                return
            getattr(self, "_" + self.tur)(kamera)
        except Exception as e:  # noqa: BLE001
            print("yuz_tanima: hata:", repr(e), file=sys.stderr)
            _yaz(olay="sonuc", **{"is": self.tur}, ok=False, ileti="Beklenmeyen bir hata oluştu.")
        finally:
            if kamera:
                kamera.kapat()
            for i in (0, 1):
                try:
                    os.remove(os.path.join(CALISMA, f"onizleme-{i}.jpg"))
                except OSError:
                    pass

    def _kareler(self, kamera, sure):
        bas = time.time()
        bos = 0
        while not self.dur.is_set() and time.time() - bas < sure:
            k = kamera.kare()
            if k is None:
                bos += 1
                if bos >= 3:
                    raise RuntimeError("kameradan görüntü gelmiyor")
                continue
            yield k

    # ── Kayıt: yüzün farklı açılarından ORNEK iz ─────────────────
    def _kaydet(self, kamera):
        import numpy as np
        yatay = self.arg == "1"
        izler, son, n, son_kare = [], 0.0, 0, 0.0
        _yaz(olay="durum", durum="bakiyor", ileti="Yüzünüzü çerçeveye yerleştirin.", ilerleme=0)
        for kare in self._kareler(kamera, 90):
            k, y = self.yuz.bul_donerek(kare, yatay)
            simdi = time.time()
            if simdi - son_kare > 0.12:
                n += 1
                _yaz(olay="kare", yol=_onizleme(k, y, n))
                son_kare = simdi
            if y is None:
                _yaz(olay="durum", durum="bakiyor", ileti="Yüzünüzü çerçeveye yerleştirin.", ilerleme=len(izler) / ORNEK)
                continue
            if y[2] < k.shape[1] * 0.18:
                _yaz(olay="durum", durum="bakiyor", ileti="Biraz daha yaklaşın.", ilerleme=len(izler) / ORNEK)
                continue
            if simdi - son < 0.35:
                continue
            v = self.yuz.iz(k, y)
            # Birbirinin aynısı örnekler alınmaz: baş biraz oynadıkça yeni açılar toplanır
            if izler and max(float(np.dot(v, e)) for e in izler) > 0.93:
                _yaz(olay="durum", durum="yuz", ileti="Başınızı yavaşça çevirerek bir daire çizin.", ilerleme=len(izler) / ORNEK)
                continue
            izler.append(v)
            son = simdi
            _yaz(olay="durum", durum="yuz", ileti="Başınızı yavaşça çevirerek bir daire çizin.", ilerleme=len(izler) / ORNEK)
            if len(izler) >= ORNEK:
                break
        if len(izler) < ORNEK:
            if not self.dur.is_set():
                _yaz(olay="sonuc", **{"is": "kaydet"}, ok=False, ileti="Yüz yeterince net görülemedi. Işığı olan bir yerde yeniden deneyin.")
            return
        os.makedirs(VERI_DIZIN, mode=0o700, exist_ok=True)
        os.chmod(VERI_DIZIN, 0o700)
        gecici = VERI + ".yeni"
        fd = os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump({"surum": 1, "model": "sface-2021dec", "esik": ESIK, "tarih": int(time.time()),
                       "izler": [[round(float(x), 5) for x in v] for v in izler]}, f)
        os.replace(gecici, VERI)
        _yaz(olay="durum", durum="tamam", ileti="Yüz Tanıma ayarlandı.", ilerleme=1)
        _yaz(olay="sonuc", **{"is": "kaydet"}, ok=True, ileti="")

    # ── Doğrulama ────────────────────────────────────────────────
    def _dogrula(self, kamera):
        import numpy as np
        p = (self.arg or "").split()
        sure = float(p[0]) if p else 6
        yatay = len(p) < 2 or p[1] == "1"
        try:
            with open(VERI, encoding="utf-8") as f:
                d = json.load(f)
            kayit = np.array(d["izler"], dtype=np.float32)
        except (OSError, ValueError, KeyError):
            _yaz(olay="sonuc", **{"is": "dogrula"}, ok=False, ileti="Kayıtlı yüz yok")
            return
        esik = float(d.get("esik", ESIK))
        _yaz(olay="durum", durum="bakiyor", ileti="", ilerleme=0)
        tutan, gordu = 0, False
        for kare in self._kareler(kamera, sure):
            k, y = self.yuz.bul_donerek(kare, yatay)
            if y is None or y[2] < k.shape[1] * 0.12:
                tutan = 0
                continue
            if not gordu:
                gordu = True
                _yaz(olay="durum", durum="yuz", ileti="", ilerleme=0)
            benzerlik = float(np.max(kayit @ self.yuz.iz(k, y)))
            tutan = tutan + 1 if benzerlik >= esik else 0
            if tutan >= ARDISIK:
                _yaz(olay="sonuc", **{"is": "dogrula"}, ok=True, ileti="")
                return
        if not self.dur.is_set():
            _yaz(olay="sonuc", **{"is": "dogrula"}, ok=False, ileti="Yüz tanınmadı" if gordu else "Yüz görülmedi")

    # ── Hesap resmi: önizleme + deklanşör ────────────────────────
    def _foto(self, kamera):
        import cv2
        p = (self.arg or "").rsplit(" ", 1)
        hedef, yatay = p[0], (len(p) < 2 or p[1] == "1")
        n, son_y = 0, None
        _yaz(olay="durum", durum="bakiyor", ileti="", ilerleme=0)
        for kare in self._kareler(kamera, 120):
            k, y = self.yuz.bul_donerek(kare, yatay)
            son_y = y if y is not None else son_y
            n += 1
            yol = _onizleme(k, son_y, n)
            _yaz(olay="kare", yol=yol)
            if self.cek.is_set():
                # Önizlemede görünen kare (yüz ortada, ayna) 512 px olarak kaydedilir
                h, w = k.shape[:2]
                kenar = min(h, w)
                cx, cy = (son_y[0] + son_y[2] / 2, son_y[1] + son_y[3] / 2) if son_y is not None else (w / 2, h / 2)
                x0 = int(max(0, min(w - kenar, cx - kenar / 2)))
                y0 = int(max(0, min(h - kenar, cy - kenar / 2)))
                resim = cv2.flip(cv2.resize(k[y0:y0 + kenar, x0:x0 + kenar], (512, 512)), 1)
                os.makedirs(os.path.dirname(hedef) or ".", exist_ok=True)
                ok = cv2.imwrite(hedef, resim, [cv2.IMWRITE_JPEG_QUALITY, 90])
                _yaz(olay="sonuc", **{"is": "foto"}, ok=bool(ok), ileti="" if ok else "Fotoğraf kaydedilemedi.")
                return
            time.sleep(0.05)


def main():
    if not destekleniyor():
        _yaz(olay="sonuc", **{"is": "baslat"}, ok=False, ileti="Yüz Tanıma bu aygıtta kullanılamıyor.")
        return 1
    yuz = Yuz()
    _yaz(olay="hazir")
    is_ = None
    for satir in sys.stdin:
        komut, _, arg = satir.strip().partition(" ")
        if komut in ("kaydet", "dogrula", "foto"):
            if is_ and is_.is_alive():
                is_.dur.set()
                is_.join(5)
            is_ = Is(komut, arg, yuz)
            is_.start()
        elif komut == "cek" and is_:
            is_.cek.set()
        elif komut == "dur" and is_:
            is_.dur.set()
        elif komut == "cik":
            break
    if is_ and is_.is_alive():
        is_.dur.set()
        is_.join(5)
    return 0


if __name__ == "__main__":
    sys.exit(main())
