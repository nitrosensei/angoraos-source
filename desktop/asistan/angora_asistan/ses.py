"""Ses: mikrofon kaydı (dalga biçimi için seviye), konuşmayı yazıya dökme ve sesli yanıt.

Yazıya dökme için ikinci bir STT getirilmez: Angora Dikte'nin whisper.cpp motoru (angora/dikte.py) kullanılır,
gerçek zamanlı amaçlı hızlı model ("altyazi": large-v3-turbo q8) seçilir.

Sesli yanıt: angora-ses (Supertonic 3, model OpenRAIL-M, kod MIT). Modeli kurulu değilse Piper (angora-piper hizmeti),
yalnız sesin lisansı dağıtıma uygunsa; o da yoksa espeak-ng (GPL-3.0).
Resmi Piper deposundaki tek Türkçe ses (tr_TR-dfki-medium) CC BY-NC-SA 4.0 (ticari kullanım yok) veri setiyle
eğitilmiştir: asistan onu KULLANMAZ. Yeni bir ses için /usr/share/angora/piper/<ses>.lisans dosyasına SPDX kimliği
yazılır (ör. CC0-1.0); listede olmayan ya da lisansı bilinmeyen ses kullanılmaz.
"""
import array
import collections
import importlib.util
import math
import os
import shutil
import subprocess
import tempfile
import threading
import time
import wave

DOGAL = "/usr/lib/angora/angora-ses"
DOGAL_MODEL = "/usr/share/angora/ses/onnx/vector_estimator.onnx"
PIPER = "/usr/lib/angora/angora-piper"
PIPER_SESLER = "/usr/share/angora/piper"
UYGUN_LISANSLAR = {"CC0-1.0", "CC-BY-4.0", "CC-BY-SA-4.0", "MIT", "APACHE-2.0", "BSD-3-CLAUSE", "PUBLIC-DOMAIN"}
BILINEN_LISANS = {"tr_TR-dfki-medium": "CC-BY-NC-SA-4.0"}     # MODEL_CARD: dfki-ot-data, 2026-12-12 doğrulandı

ORNEK = 16000


def ses_lisansi(ad, dizin=PIPER_SESLER):
    try:
        with open(os.path.join(dizin, ad + ".lisans"), encoding="utf-8") as f:
            return f.read().strip().upper()
    except OSError:
        return BILINEN_LISANS.get(ad, "").upper()


def uygun_piper_sesi(dizin=PIPER_SESLER):
    """Lisansı dağıtıma uygun ilk Piper sesi; yoksa None (espeak-ng kullanılır)."""
    try:
        adlar = sorted(f[:-5] for f in os.listdir(dizin) if f.endswith(".onnx"))
    except OSError:
        return None
    for ad in adlar:
        if ses_lisansi(ad, dizin) in UYGUN_LISANSLAR:
            return ad
    return None


class Konusma:
    def __init__(self):
        self._p = None
        self._kilit = threading.Lock()

    def motor(self):
        if os.access(DOGAL, os.X_OK) and os.path.exists(DOGAL_MODEL):
            return "dogal"
        if os.access(PIPER, os.X_OK) and uygun_piper_sesi():
            return "piper"
        return "espeak-ng" if shutil.which("espeak-ng") else ""

    def soyle(self, metin):
        metin = (metin or "").strip()
        if not metin:
            return
        self.sustur()
        m = self.motor()
        if m == "dogal":
            argv = [DOGAL, "soyle"]
        elif m == "piper":
            argv = [PIPER, "soyle", "--ses", uygun_piper_sesi()]
        elif m == "espeak-ng":
            argv = ["espeak-ng", "-v", "tr", "-s", "165", "--stdin"]
        else:
            return
        with self._kilit:
            try:
                self._p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                                           stderr=subprocess.DEVNULL)
                self._p.stdin.write(metin.encode("utf-8"))
                self._p.stdin.close()
            except OSError:
                self._p = None

    def konusuyor(self):
        with self._kilit:
            return self._p is not None and self._p.poll() is None

    def hazirla(self):
        """Ses modelini önceden yükletir: sesle başlayan soruda yanıt beklemeden okunsun."""
        if self.motor() == "dogal":
            try:
                subprocess.Popen([DOGAL, "hazirla"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL)
            except OSError:
                pass

    def sustur(self):
        with self._kilit:
            if self._p and self._p.poll() is None:
                self._p.terminate()
            self._p = None


def secili_ses():
    """angora-ses'in kullandığı ses (F1-F5 kadın, M1-M5 erkek)."""
    from . import ayar
    return ayar._ham_oku().get("konusma_sesi") or "F1"


def sesi_sec(ad):
    from angora import araclar
    if ad in {c + str(i) for c in "FM" for i in range(1, 6)}:
        a = araclar.ayar_oku()
        a["konusma_sesi"] = ad
        araclar.ayar_yaz(a)


# ── Mikrofon ────────────────────────────────────────────────────
def rms(veri):
    """16 bit işaretli PCM → 0..1 seviye."""
    a = array.array("h")
    a.frombytes(veri[: len(veri) - len(veri) % 2])
    if not a:
        return 0.0
    return math.sqrt(sum(x * x for x in a) / len(a)) / 32768.0


def konusma_seviyesi(veri):
    """rms gibi, ama alçak sesleri (fan uğultusu, masa titreşimi: < 700 Hz) zayıflatır: konuşma kapısı için."""
    a = array.array("h")
    a.frombytes(veri[: len(veri) - len(veri) % 2])
    if len(a) < 2:
        return 0.0
    return math.sqrt(sum((y - 0.95 * x) ** 2 for x, y in zip(a, a[1:])) / (len(a) - 1)) / 32768.0


class DuzeyOlcer:
    """Mikrofon düzeyi tanılaması (Ayarlar → Kuzgun Asistan) ve kazanç koruması.

    Dahili dijital mikrofonlarda sürücünün %100'ü +20 dB yazılımsal kazançtır: fan gürültüsü bile -15 dBFS'e çıkar,
    konuşma kırpılır ve hiçbir tanıyıcı anlamaz. Kırpılma ya da çok yüksek taban ÖLÇÜLÜRSE giriş düzeyi bir basamak
    kısılır (makineye özgü sabit yok). Yalnız kısar, asla açmaz; donanımın kazançsız düzeyinin altına inmez
    (angora/dikte.py: giris_kis)."""

    PENCERE_SN = 3.0
    TABAN_YUKSEK = 0.056          # -25 dBFS: ortam gürültüsü bunun üstündeyse kazanç fazla
    KIRPIK_ORAN = 0.002
    ADIM = 0.75

    def __init__(self, kis=None):
        self.kis = kis            # callable(çarpan): giriş düzeyini kısar
        self._l, self._kirpik, self._n = [], 0, 0
        self._bekle = 0
        self.durum = {}

    def besle(self, veri, sure=0.05):
        a = array.array("h")
        a.frombytes(veri[: len(veri) - len(veri) % 2])
        if not a:
            return
        self._l.append(rms(veri))
        self._kirpik += sum(1 for x in a if x >= 32700 or x <= -32700)
        self._n += len(a)
        if len(self._l) * sure < self.PENCERE_SN:
            return
        s = sorted(self._l)
        self.durum = {"taban": s[len(s) // 10], "tepe": s[-1], "kirpik": self._kirpik / self._n, "zaman": time.time()}
        self._l, self._kirpik, self._n = [], 0, 0
        self._bekle = max(0, self._bekle - 1)
        if self.kis and not self._bekle and (self.durum["kirpik"] >= self.KIRPIK_ORAN or
                                              self.durum["taban"] >= self.TABAN_YUKSEK):
            self._bekle = 1       # yeni düzeyle bir tam pencere ölçülmeden yeniden kısma
            self.kis(self.ADIM)

    def yorum(self):
        """'yok' | 'sessiz' | 'yuksek' | 'kisik' | 'iyi' | 'ortam' (yalnız ortam sesi)"""
        return duzey_yorumu(self.durum)


def duzey_yorumu(d):
    if not d:
        return "yok"
    if d["tepe"] < 0.00005:
        return "sessiz"                          # tam sessizlik: mikrofon kapalı ya da yanlış giriş seçili
    if d["kirpik"] >= DuzeyOlcer.KIRPIK_ORAN or d["taban"] >= DuzeyOlcer.TABAN_YUKSEK:
        return "yuksek"
    if d["tepe"] < d["taban"] * 2.5:
        return "ortam"
    return "iyi" if d["tepe"] >= 0.012 else "kisik"


def giris_kis(carpan):
    try:
        from angora import dikte
        dikte.giris_kis(carpan)
    except ImportError:
        pass


class TayfDuzeyi:
    """Bir parçanın ortam gürültüsünü ne kadar aştığı (24 bant, 160-4000 Hz, ortalama logaritmik fazlalık).
    Son 200 ms ortalanır: tek parçalık sıçramalar (tıklama, değişen fan devri) konuşma sanılmasın.
    Dizüstü mikrofonunda ölçüldü (fan 2600-7700 devir): sessizlik ortanca 0,3, en çok 0,8; konuşma 1,4-3,3."""

    BASLA, DEVAM = 1.0, 0.7
    _ortak = None                 # öğrenilen gürültü dinlemeler arasında taşınır: kayıt başlar başlamaz konuşulabilir

    def __init__(self):
        self._l = collections.deque(maxlen=120)        # son 6 sn
        self._son = collections.deque(maxlen=4)

    @staticmethod
    def var():
        return importlib.util.find_spec("numpy") is not None

    def olc(self, veri):
        import numpy as np
        x = np.frombuffer(veri[:len(veri) // 2 * 2], dtype=np.int16)
        if len(x) != 800:
            return None
        p = np.add.reduceat(np.abs(np.fft.rfft(x * np.hanning(800))[8:200]) ** 2, range(0, 192, 8)) + 1e4
        self._l.append(p)
        if len(self._l) >= 20:
            # Sessiz beşte bir dilim ortalamanın altındadır; 1,3 ile ortalamaya getirilir
            TayfDuzeyi._ortak = np.partition(np.array(self._l), len(self._l) // 5, axis=0)[len(self._l) // 5] * 1.3
        if TayfDuzeyi._ortak is None:
            return 0.0
        self._son.append(float(np.log(np.maximum(p / TayfDuzeyi._ortak, 1)).mean()))
        return sum(self._son) / len(self._son)


class SesKapisi:
    """Konuşma başı/sonu algılama (enerji eşiği, gürültüye uyarlanır). Uyandırma ve kayıt bitişi kullanır.

    Ortam gürültüsü son 3 saniyenin en sessiz onda biridir: fan ya da müzik sürekli eşiğin üstünde kalsa bile eşik
    kendini yükseltir, "konuşma bitti" yine anlaşılır (yalnız eşik altında öğrenen kapı orada takılı kalıyordu)."""

    def __init__(self, sessizlik_sn=1.1, en_az_konusma_sn=0.25):
        self.gurultu = 0.002
        self._son = collections.deque(maxlen=60)
        self._tayf = TayfDuzeyi() if TayfDuzeyi.var() else None
        self.sessizlik_sn = sessizlik_sn
        self.en_az = en_az_konusma_sn
        self.bitir()

    def bitir(self):
        """Konuşma durumunu sıfırlar; öğrenilen gürültü düzeyi kalır."""
        self.konusma = False
        self.konusma_sn = 0.0
        self.sessiz_sn = 0.0

    def esik(self):
        return max(0.003, self.gurultu * 2.5)

    def besle_ses(self, veri, sure):
        """Ham ses parçası işler: düzey, ortam gürültüsünün tayfına göre ölçülür (fan uğultusu altından kısık konuşma
        seçilir). numpy yoksa yalın enerji düzeyine düşer."""
        s = self._tayf.olc(veri) if self._tayf else None
        if s is None:
            return self.besle(konusma_seviyesi(veri), sure)
        return self._ilerle(s >= (TayfDuzeyi.DEVAM if self.konusma else TayfDuzeyi.BASLA), sure)

    def besle(self, seviye, sure):
        """Bir parça işler; 'basladi' | 'bitti' | None döner."""
        self._son.append(seviye)
        if len(self._son) >= 10:
            self.gurultu = sorted(self._son)[len(self._son) // 10]
        return self._ilerle(seviye >= self.esik(), sure)

    def _ilerle(self, sesli, sure):
        if sesli:
            self.konusma_sn += sure
            self.sessiz_sn = 0.0
            if not self.konusma and self.konusma_sn >= self.en_az - 1e-9:
                self.konusma = True
                return "basladi"
        else:
            self.sessiz_sn += sure
            if not self.konusma:
                self.konusma_sn = max(0.0, self.konusma_sn - sure)
            elif self.sessiz_sn >= self.sessizlik_sn:
                self.bitir()
                return "bitti"
        return None


def kayit_argv():
    if shutil.which("pw-record"):
        return ["pw-record", "--rate", str(ORNEK), "--channels", "1", "--format", "s16", "--raw", "-"]
    if shutil.which("parec"):
        return ["parec", "--rate", str(ORNEK), "--channels", "1", "--format", "s16le", "--raw"]
    return None


class Kayit:
    """Mikrofonu dinler: seviye(s) her ~50 ms çağrılır; konuşma bitince, en_cok_sn dolunca ya da durdur() ile
    biter ve bitti(wav_yolu | None) çağrılır."""

    def __init__(self, seviye=None, bitti=None, en_cok_sn=15, ilk_sessizlik_sn=6):
        self.seviye, self.bitti = seviye, bitti
        self.en_cok_sn, self.ilk_sessizlik_sn = en_cok_sn, ilk_sessizlik_sn
        self._p = None
        self._dur = threading.Event()
        self._iptal = False
        self.neden = ""              # kayıt boşsa kullanıcıya gösterilecek açıklama

    def baslat(self):
        argv = kayit_argv()
        if not argv:
            return False
        try:
            self._p = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        except OSError:
            return False
        threading.Thread(target=self._dongu, daemon=True, name="asistan-kayit").start()
        return True

    def durdur(self):
        self._dur.set()

    def iptal(self):
        """Kaydı atar: ses yazıya dökülmez, bitti(None) çağrılır."""
        self._iptal = True
        self._dur.set()

    def _dongu(self):
        olcer = DuzeyOlcer(giris_kis)
        kapi, parca = SesKapisi(), int(ORNEK * 0.05) * 2
        fd, yol = tempfile.mkstemp(prefix="asistan-", suffix=".wav")
        os.close(fd)
        w = wave.open(yol, "wb")
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(ORNEK)
        bas, konustu = time.monotonic(), False
        try:
            while not self._dur.is_set():
                v = self._p.stdout.read(parca)
                if not v:
                    break
                w.writeframes(v)
                olcer.besle(v)
                s = rms(v)
                if self.seviye:
                    self.seviye(min(1.0, s * 8))
                olay = kapi.besle_ses(v, 0.05)
                konustu |= olay == "basladi"
                gecen = time.monotonic() - bas
                if olay == "bitti" or gecen > self.en_cok_sn or (not konustu and gecen > self.ilk_sessizlik_sn):
                    break
        finally:
            w.close()
            if self._p.poll() is None:
                self._p.terminate()
        if self._iptal or (not konustu and not self._dur.is_set()):
            if not self._iptal:
                self.neden = _bos_nedeni(yol)
            os.unlink(yol)
            yol = None
        if self.bitti:
            self.bitti(yol)


# whisper'a örnek: asistanın adı ve sık istekler doğru yazılsın ("Kuzgun" → "Kızgın" olmasın)
ISTEM = "Kuzgun, hava nasıl? Hey Kuzgun, beş dakikalık zamanlayıcı kur. Kuzgun, sesi yüzde kırk yap. Teşekkürler."


def wav_yaz(pcm):
    """16 kHz tek kanal 16 bit ses → geçici WAV dosyası (yaziya_dok siler)."""
    fd, yol = tempfile.mkstemp(prefix="asistan-", suffix=".wav")
    os.close(fd)
    with wave.open(yol, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(ORNEK)
        w.writeframes(pcm)
    return yol


def _bos_nedeni(yol):
    try:
        from angora import dikte
        return dikte.bos_nedeni(dikte.ses_ozeti(yol))
    except ImportError:
        return ""


def yaziya_dok(wav):
    """Angora Dikte motoruyla (whisper.cpp) yazıya döker → (metin, boşsa nedeni). Ses dosyası silinir."""
    try:
        from angora import dikte
        if not dikte.var("dikte"):
            return "", dikte.neden()
        metin = dikte.cevir(wav, "tr", "altyazi", ISTEM, konusma=True)
        return metin, "" if metin else _bos_nedeni(wav)
    except ImportError:
        return "", ""
    finally:
        try:
            os.unlink(wav)
        except OSError:
            pass


def dikte_var():
    try:
        from angora import dikte
        return dikte.var("dikte") and kayit_argv() is not None
    except ImportError:
        return False
