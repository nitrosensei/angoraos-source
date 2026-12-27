"""İsteğe bağlı uyandırma sözcüğü ("Kuzgun"). VARSAYILAN KAPALI (Ayarlar → Kuzgun Asistan).

Üç kademe, bilgisayarı yormamak için:
  1. Ses kapısı (ses.SesKapisi): 50 ms'lik parçaların yalnız düzeyi hesaplanır; fan uğultusu ses.konusma_seviyesi ile
     ayrılır. Sessizlikte yapılan iş budur (ölçüm: README → Ölçümler).
  2. Konuşma bitince o söz (800 ms öncesiyle) frekansça dengelenip Vosk'a verilir. Tanıyıcı yalnız "kuzgun" ile ona
     benzeyen birkaç sözcüğü bilir (tam sözlük yok, hafif); benzerler yanlış tetiklemeyi azaltır.
  3. Vosk emin değilse sözün ilk saniyeleri küçük whisper modeline sorulur (Dogrulayici; model bellekte hazır bekler,
     yalnız soru gelince çalışır). Art arda çalışması sınırlıdır: açık televizyon bilgisayarı yormasın.
Neden ikisi: küçük Vosk modeli yakın mikrofon kayıtlarıyla eğitilmiş, dizüstünün kendi mikrofonundan gelen "kuzgun"u
çoğu kez kaçırıyor (dengelemesiz hiç, dengelemeyle üçte bir); whisper-small aynı kayıtları tanıyor ama daha yavaş.
Tek solukta "Kuzgun, hava nasıl?" denirse o sözün sesi de tetiğe verilir; kullanıcı ikinci kez söylemez.

Vosk ve Türkçe küçük model (ikisi de Apache-2.0) angora-dikte paketiyle hazır gelir (vosk_kitaplik.py). Sorunun
kendisini Dikte'nin büyük whisper modeli yazıya döker; o sürekli dinleme için fazla ağırdır.
"""
import collections
import io
import os
import re
import subprocess
import threading
import time
import wave

from . import ses, vosk_kitaplik

VOSK_MODEL_ADAYLARI = ("/usr/share/angora/asistan/vosk-tr", os.path.expanduser("~/.local/share/angora/asistan/vosk-tr"))
SOZCUK = "kuzgun"
BENZERLER = ("kızgın", "kuzu", "kuzey", "uzun", "uygun", "yorgun", "olgun", "düzgün", "bugün", "üzgün", "kurgu", "kuzen",
             "gün", "gezgin", "azgın", "suzan", "kuzum")
EN_AZ_GUVEN = 0.8        # altında kalanı whisper doğrular (whisper yoksa ESIK_YALNIZ)
ESIK_YALNIZ = 0.65
DEVAM_SN = 0.45          # uyandırma sözcüğünden sonra bu kadar konuşma varsa soru aynı solukta söylenmiştir
EN_UZUN_SN = 12
BAKILAN_SN = 4           # ad sözün başında geçer: uzun konuşmada yalnız ilk saniyelere bakılır (işlemci yükü sınırı)
# Temiz Türkçe konuşmanın uzun süreli ortalama tayfı (0-8 kHz, eşit aralıklı 17 nokta, en büyüğe göre)
HEDEF_TAYF = (0.44, 0.52, 0.166, 0.062, 0.05, 0.058, 0.057, 0.05, 0.043, 0.07, 0.073, 0.077, 0.075, 0.075, 0.071, 0.068, 0.095)


def vosk_model():
    for d in VOSK_MODEL_ADAYLARI:
        if os.path.isdir(os.path.join(d, "am")) or os.path.isfile(os.path.join(d, "final.mdl")):
            return d
    return None


def kullanilabilir():
    return vosk_kitaplik.kitaplik_yolu() is not None and vosk_model() is not None and ses.kayit_argv() is not None


def tanici_kur(model):
    return vosk_kitaplik.Tanici(model, ses.ORNEK, (SOZCUK,) + BENZERLER)


def dengele(pcm):
    """Sözün tayfını temiz konuşmanınkine yaklaştırır (oda, mikrofon ve hoparlör rengini siler), düzeyini ayarlar."""
    import numpy as np
    n = 512
    x = np.frombuffer(pcm[:len(pcm) // 2 * 2], dtype=np.int16).astype(np.float64)
    if len(x) < n * 4:
        return pcm
    c = x[:len(x) // n * n].reshape(-1, n) * np.hanning(n)
    guc = (c ** 2).sum(1)
    c = c[guc > guc.max() * 0.02]
    tayf = np.sqrt((np.abs(np.fft.rfft(c)) ** 2).mean(0))
    tayf = np.convolve(np.pad(tayf, 4, "edge"), np.ones(9) / 9, "valid")
    if tayf.max() <= 0:
        return pcm
    hedef = np.interp(np.linspace(0, 16, n // 2 + 1), range(17), HEDEF_TAYF)
    kazanc = np.clip(hedef / max(HEDEF_TAYF) / (tayf / tayf.max() + 1e-4), 0.05, 12)
    y = np.convolve(x, np.fft.fftshift(np.fft.irfft(kazanc)) * np.hanning(n), "same")
    return (y / (np.abs(y).max() + 1e-9) * 12000).astype(np.int16).tobytes()


# whisper "Kuzgun"u bazen yakın yazar; "kızgın", "kuzum", "uzun" bilerek yok. Ek almış ad
# ("Kuzgun'un…") seslenme değildir: örnek metin yüzünden whisper'ın benzer sözcüklere yakıştırdığı biçim çoğunlukla budur
AD = re.compile(r"^\W*(?:(?:hey|ey|hay|merhaba|selam)\W+)?(kuzgun|kuzgum|kuzgün|kuzkun|kuskun|kuzugun)\b(?!['’]\w)\W*(.*)$", re.I | re.S)
# Örnek metinsiz yazımda adın alabildiği biçimler (ölçüldü: Koskant, Kozgun, Kuskun, Kuskut…). Örnek metin modeli gürültüde
# bile "Hey Kuzgun!" yazmaya itiyor (12 gürültü parçasında 10); ikinci, örneksiz yazım bunları eler (0)
BENZER_YAZIM = re.compile(r"^\W*(?:(?:hey|ey|hay|merhaba|selam)\W+)?k[uoüö][szş]", re.I)
ISTEM = "Kuzgun, hava nasıl? Hey Kuzgun!"


def adla_mi_basliyor(metin):
    """Metin "Kuzgun" / "Hey Kuzgun" ile başlıyorsa kalanı, değilse None."""
    m = AD.match((metin or "").replace("I", "ı").replace("İ", "i"))
    return m.group(2).strip() if m else None


def _wav(pcm):
    b = io.BytesIO()
    with wave.open(b, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(ses.ORNEK)
        w.writeframes(pcm)
    return b.getvalue()


def _guclendir(pcm):
    import numpy as np
    x = np.frombuffer(pcm[:len(pcm) // 2 * 2], dtype=np.int16).astype(np.float64)
    return (x / (np.abs(x).max() + 1e-9) * 14000).astype(np.int16).tobytes() if len(x) else pcm


class Dogrulayici:
    """Küçük whisper modeli (yalnız 127.0.0.1'deki whisper-server; ses diske yazılmaz). Çalışma payı: art arda en çok
    HAK söz, sonra ARALIK_SN'de bir."""

    HAK, ARALIK_SN = 15, 3.0

    def __init__(self, sunucu=None, saat=time.monotonic):
        self._s, self._saat = sunucu, saat
        self._hak, self._son = float(self.HAK), saat()
        self._bekle = 0.0

    @staticmethod
    def var():
        try:
            from angora import dikte
        except ImportError:
            return False
        return os.access(dikte.SUNUCU, os.X_OK) and dikte._bul(dikte.KUCUK) is not None

    def baslat(self):
        if self._s is None:
            from angora import dikte
            self._s = dikte.Sunucu("tr", dikte._bul(dikte.KUCUK), ISTEM, ("-nf", "-ac", "320"))
            self._s.zaman_asimi = 8
        if self._s.p and self._s.p.poll() is None:
            return True
        if self._saat() < self._bekle:
            return False
        if not self._s.baslat():
            self._bekle = self._saat() + 120         # açılamıyor (ör. bellek yetmiyor): her sözde yeniden deneme
            return False
        self._s.cevir(_wav(b"\0\0" * ses.ORNEK))      # ekran kartı ilk çağrıda ısınır (6 sn sürebiliyor)
        return True

    def durdur(self):
        if self._s is not None:
            self._s.durdur()

    def _hak_al(self):
        simdi = self._saat()
        self._hak = min(self.HAK, self._hak + (simdi - self._son) / self.ARALIK_SN)
        self._son = simdi
        if self._hak < 1:
            return False
        self._hak -= 1
        return True

    def sor(self, pcm):
        """Sözün yazısı; çalışma payı bittiyse, sunucu yoksa ya da ad örneksiz yazımla doğrulanmadıysa None."""
        if not self._hak_al() or not self.baslat():
            return None
        wav = _wav(_guclendir(pcm))
        metin = self._s.cevir(wav)
        if adla_mi_basliyor(metin) is not None and not BENZER_YAZIM.match(self._s.cevir(wav, " ") or ""):
            return None
        return metin


def duyuldu_mu(sonuc, esik=EN_AZ_GUVEN):
    """Vosk sonucu → sözcüğün bittiği an (sn, verilen sesin başından) ya da None (yok / güven düşük)."""
    for s in sonuc.get("result") or []:
        if s.get("word") == SOZCUK and s.get("conf", 0) >= esik:
            return float(s.get("end", 0))
    return None


class Ayikla:
    """Ses parçalarını işler; uyandırma sözcüğü geçen söz bitince tetik(pcm | None) çağırır.
    pcm: sözcükle aynı solukta söylenen sorunun sesi (16 kHz, tek kanal, 16 bit); yalnız ad söylendiyse None.
    son: tanılama için son sözde duyulan ({"soz", "guven", "zaman", "duyuldu"}). dogrulayici: Dogrulayici ya da None."""

    PARCA_SN = 0.05

    def __init__(self, tanici_uret, tetik, dogrulayici=None):
        self._uret, self.tetik, self.dogrulayici = tanici_uret, tetik, dogrulayici
        self.kapi = ses.SesKapisi(sessizlik_sn=0.6, en_az_konusma_sn=0.15)
        self.son = {}
        self.sifirla()

    def sifirla(self):
        self._pcm = None
        self._once = collections.deque(maxlen=16)             # 800 ms ön kayıt
        self.kapi.bitir()

    def _tani(self, pcm):
        t, sozler = self._uret(), []
        for i in range(0, len(pcm), 6400):
            if t.besle(pcm[i:i + 6400]):
                sozler += t.sonuc().get("result") or []
        return sozler + (t.son().get("result") or [])

    def _ara(self, pcm):
        bas = pcm[:int(BAKILAN_SN * ses.ORNEK) * 2]
        en_iyi = None
        esik = EN_AZ_GUVEN if self.dogrulayici else ESIK_YALNIZ
        for aday in ((dengele(bas),) if self.dogrulayici else (dengele(bas), bas)):
            sozler = self._tani(aday)
            for s in sozler:
                if en_iyi is None or (s["word"] == SOZCUK, s.get("conf", 0)) > (en_iyi["word"] == SOZCUK, en_iyi.get("conf", 0)):
                    en_iyi = s
            bitis = duyuldu_mu({"result": sozler}, esik)
            if bitis is not None:
                break
        self.son = {"soz": en_iyi["word"] if en_iyi else "", "guven": round(en_iyi.get("conf", 0), 2) if en_iyi else 0,
                    "zaman": time.time(), "duyuldu": bitis is not None}
        if bitis is not None or not self.dogrulayici:
            return bitis, None
        metin = self.dogrulayici.sor(bas)
        if metin is None:
            return None, None
        kalan = adla_mi_basliyor(metin)
        # Yazı günlüğe geçmez: yalnız "ad duyuldu / duyulmadı" bilgisi tutulur (özel konuşma)
        self.son.update({"soz": SOZCUK if kalan is not None else "", "guven": 1.0 if kalan is not None else 0,
                         "duyuldu": kalan is not None})
        return (0.0, bool(kalan)) if kalan is not None else (None, None)

    def besle(self, v):
        olay = self.kapi.besle_ses(v, self.PARCA_SN)
        if self._pcm is None:
            self._once.append(v)
            if olay == "basladi":
                self._pcm = list(self._once)
            return
        self._pcm.append(v)
        if olay == "bitti" or len(self._pcm) * self.PARCA_SN >= EN_UZUN_SN:
            sure = len(self._pcm) * self.PARCA_SN - (self.kapi.sessizlik_sn if olay == "bitti" else 0)
            pcm = b"".join(self._pcm)
            self.sifirla()
            bitis, devam = self._ara(pcm)
            if bitis is not None:
                self.tetik(pcm if (sure - bitis >= DEVAM_SN if devam is None else devam) else None)


class Uyandirma:
    def __init__(self, tetik, duzey=None):
        self.tetik, self.duzey = tetik, duzey      # duzey: ses.DuzeyOlcer (tanılama ve kazanç koruması)
        self._p = None
        self._is = None
        self._dur = threading.Event()
        self._duraklat = threading.Event()   # asistan kendisi dinlerken / konuşurken mikrofon sesi atılır
        self.ayikla = None

    def baslat(self):
        if not kullanilabilir() or (self._is and self._is.is_alive()):
            return False
        self._dur = threading.Event()
        self._is = threading.Thread(target=self._dongu, args=(self._dur,), daemon=True, name="asistan-uyandirma")
        self._is.start()
        return True

    def durdur(self):
        self._dur.set()
        p, self._p = self._p, None
        if p and p.poll() is None:
            p.terminate()

    def tani(self):
        """Tanılama (Ayarlar): mikrofon düzeyi ve son duyulan aday. Konuşulan başka hiçbir şey tutulmaz."""
        a = self.ayikla
        return {"calisiyor": bool(self._p and self._p.poll() is None), "son": dict(a.son) if a else {},
                "dogrulama": bool(a and a.dogrulayici), "duzey": dict(self.duzey.durum) if self.duzey else {},
                "yorum": self.duzey.yorum() if self.duzey else "yok"}

    def duraklat(self, evet):
        (self._duraklat.set if evet else self._duraklat.clear)()

    def _dongu(self, dur):
        try:
            model = vosk_kitaplik.Model(vosk_model())
        except vosk_kitaplik.VoskHatasi as e:
            print("angora-asistan: uyandırma:", e, flush=True)
            return
        dogrula = Dogrulayici() if Dogrulayici.var() else None
        if dogrula:
            dogrula.baslat()
        ayikla = self.ayikla = Ayikla(lambda: tanici_kur(model), self.tetik, dogrula)
        try:
            self._dinle(dur, ayikla)
        finally:
            if dogrula:
                dogrula.durdur()

    def _dinle(self, dur, ayikla):
        parca = int(ses.ORNEK * Ayikla.PARCA_SN) * 2
        while not dur.is_set():
            try:
                p = self._p = subprocess.Popen(ses.kayit_argv(), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                               stdin=subprocess.DEVNULL)
            except OSError:
                return
            while not dur.is_set():
                v = p.stdout.read(parca)
                if not v:
                    break
                if self._duraklat.is_set():
                    ayikla.sifirla()
                    continue
                if self.duzey:
                    self.duzey.besle(v)
                ayikla.besle(v)
            if p.poll() is None:
                p.terminate()
            p.wait()
            dur.wait(3)       # ses hizmeti yeniden başladı ya da mikrofon çıkarıldı: kısa bekleyip yeniden dene
