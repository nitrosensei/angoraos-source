"""Dikte ve Canlı Altyazı: cihaz üzerinde konuşmayı yazıya döker (whisper.cpp). Qt'ye bağımlı değildir;
kabuk (servis.py, Meta+D) ve erişilebilirlik hizmeti (bin/angora-erisim, Canlı Altyazı) kullanır.

Dosyalar (distro/modeller/kur.sh kurar):
  /usr/lib/angora/dikte/whisper-cli, whisper-server, lib*.so   (CPU arka uçları + Vulkan; çalışırken seçilir)
  /usr/lib/angora/dikte/ggml-silero-v6.2.0.bin                  ses etkinliği algılama (VAD)
  modeller: /usr/lib/angora/dikte/modeller/   (kurulu sistem: angora-kur ya da angora-dikte-model paketi)
            /run/live/medium/live/modeller/   (canlı oturum: ISO'da squashfs dışında durur)
    ggml-large-v3.bin             dikte, en yüksek doğruluk (≥ 8 GB bellek)
    ggml-large-v3-turbo-q8_0.bin  canlı altyazı; zayıf donanımda ve canlı oturumda dikte
  /usr/lib/angora/dikte/ggml-small-q5_1.bin                     Kuzgun Asistan'ın uyandırma sözcüğünü doğrular (angora-dikte paketi)

Model seçimi kullanıcıya sorulmaz: bellek, canlı oturum ve ölçülen hıza göre sistem seçer. Büyük model bir kez
yavaş kalırsa (işlem süresi konuşma süresinin YAVAS_ORAN katını aşarsa) bu bilgisayarda hızlı modele geçilir."""
import array
import json
import os
import re
import socket
import subprocess
import time
import uuid
import urllib.request
import wave

DIZIN = "/usr/lib/angora/dikte"
MOTOR = DIZIN + "/whisper-cli"
SUNUCU = DIZIN + "/whisper-server"
VAD = DIZIN + "/ggml-silero-v6.2.0.bin"
MODEL_DIZINLERI = (DIZIN + "/modeller", "/run/live/medium/live/modeller", DIZIN)
DOGRU = "ggml-large-v3.bin"
HIZLI = "ggml-large-v3-turbo-q8_0.bin"
KUCUK = "ggml-small-q5_1.bin"           # yalnız uyandırma sözcüğü doğrulaması
ESKI = "model.bin"                      # önceki düzen: tek model
DOGRU_EN_AZ_BELLEK = 7.0                # GiB; 8 GB'lık makinede MemTotal ≈ 7,6
YAVAS_ORAN = 0.75                       # işlem süresi / konuşma süresi
OLCUM = os.path.expanduser("~/.cache/angora/dikte.json")
# Noktalama ve büyük harf için örnek: whisper önceki metnin biçimini sürdürür
ISTEM = {"tr": "Merhaba, nasılsınız? Bugün toplantıyı saat üçte yapalım. Teşekkürler.",
         "en": "Hello, how are you? Let's meet at three o'clock today. Thanks.",
         "de": "Hallo, wie geht es Ihnen? Treffen wir uns heute um drei Uhr. Danke."}
# Sessizlikte / müzikte whisper'ın uydurduğu, eğitim verisindeki altyazı imzaları
KISA_SN = 15                     # bu süreye kadar kayıt "kısa" yoldan yazıya dökülür (cevir)
UYDURMA = re.compile(r"^\W*(alt ?yaz[ıi]\W*(m\.?\s?k\.?)?|altyaz[ıi]lar?\b.*|izledi[gğ]iniz i[cç]in te[sş]ekk[uü]r(ler| ?ederim)\W*|"
                     r"abone olmay[ıi] unutmay[ıi]n\W*|thanks for watching\W*|untertitel.*|"
                     r"\[[^\]]*\]|\([^)]*\)|♪+)\W*$", re.I)


def _bul(ad):
    for d in MODEL_DIZINLERI:
        p = os.path.join(d, ad)
        if os.path.isfile(p) and os.path.getsize(p) > 1_000_000:
            return p
    return None


def bellek_gib():
    try:
        with open("/proc/meminfo") as f:
            for s in f:
                if s.startswith("MemTotal:"):
                    return int(s.split()[1]) / 1048576
    except (OSError, ValueError, IndexError):
        pass
    return 0.0


def _olcum():
    try:
        with open(OLCUM, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _olcum_yaz(model, ses_sn, islem_sn):
    if ses_sn < 3:            # çok kısa kayıtta model yükleme süresi baskın: ölçü sayılmaz
        return
    o = _olcum()
    ad = os.path.basename(model)
    oran = islem_sn / ses_sn
    eski = o.get(ad)
    o[ad] = round(oran if eski is None else 0.5 * eski + 0.5 * oran, 3)
    try:
        os.makedirs(os.path.dirname(OLCUM), exist_ok=True)
        with open(OLCUM, "w", encoding="utf-8") as f:
            json.dump(o, f)
    except OSError:
        pass


_GUC = None


def guc():
    """Donanım düzeyi: 2 = AVX2'li işlemci ya da ekran kartı (Vulkan), 1 = yalnız AVX, 0 = daha eski işlemci.
    AVX'siz işlemcide (ör. 2010 öncesi Xeon) 16 sn'lik konuşma large-v3-turbo ile ~5 dakika sürüyor (ölçüldü):
    özellik orada hiç görünmez, yarım çalışan bir düğme bırakılmaz."""
    global _GUC
    if _GUC is not None:
        return _GUC
    if os.environ.get("ANGORA_DIKTE_GUC", "").isdigit():      # geliştirici testi (ekran görüntüsü)
        _GUC = int(os.environ["ANGORA_DIKTE_GUC"])
        return _GUC
    bayrak = set()
    try:
        with open("/proc/cpuinfo") as f:
            for s in f:
                if s.startswith("flags"):
                    bayrak = set(s.split(":", 1)[1].split())
                    break
    except OSError:
        pass
    gpu = False
    try:
        for d in os.listdir("/sys/class/drm"):
            if d.startswith("renderD"):
                surucu = os.path.basename(os.path.realpath(f"/sys/class/drm/{d}/device/driver"))
                if surucu in ("i915", "xe", "amdgpu", "radeon", "nouveau", "nvidia"):
                    gpu = True
    except OSError:
        pass
    _GUC = 2 if ("avx2" in bayrak and "fma" in bayrak) or gpu else 1 if "avx" in bayrak else 0
    return _GUC


def model(amac="dikte"):
    """amac: "dikte" (doğruluk öncelikli) ya da "altyazi" (gerçek zamanlı). Uygun model yoksa None."""
    hizli, dogru = _bul(HIZLI), _bul(DOGRU)
    eski = _bul(ESKI)
    if amac == "altyazi":
        return hizli or eski or dogru
    if dogru:
        canli = dogru.startswith("/run/live/")      # USB'den 3 GB okumak dakikalar sürer
        yavas = _olcum().get(DOGRU, 0) > YAVAS_ORAN
        if (not hizli) or (guc() >= 2 and bellek_gib() >= DOGRU_EN_AZ_BELLEK and not canli and not yavas):
            return dogru
    return hizli or eski or dogru


def var(amac="dikte"):
    """Özellik bu bilgisayarda kullanılabilir mi (motor + model + yeterli donanım). Canlı Altyazı gerçek zamanlı
    olmalı: AVX2 ya da ekran kartı ister; dikte AVX ile de (hızlı modelle) çalışır."""
    return os.access(MOTOR, os.X_OK) and model(amac) is not None and guc() >= (2 if amac == "altyazi" else 1)


def neden():
    """Dikte neden yok: kullanıcıya gösterilecek kısa açıklama."""
    if not os.access(MOTOR, os.X_OK) or model("dikte") is None:
        return "Dikte bu sistemde kurulu değil."
    if guc() < 1:
        return "Bu bilgisayarın işlemcisi konuşmayı yazıya dökmek için yeterince hızlı değil."
    return ""


def is_parcacigi():
    n = os.cpu_count() or 4
    return max(1, min(8, n))


def wav_suresi(yol):
    """16 kHz tek kanal 16 bit WAV (pw-record) → saniye."""
    try:
        return max(0.0, (os.path.getsize(yol) - 44) / 32000)
    except OSError:
        return 0.0


def ses_ozeti(yol):
    """WAV → {"sure", "tepe", "kirpik"}: tepe 0..1, kirpik = en üst düzeye dayanan örneklerin oranı."""
    try:
        with wave.open(yol, "rb") as w:
            a = array.array("h")
            veri = w.readframes(w.getnframes())
            a.frombytes(veri[:len(veri) // 2 * 2])
            hiz = w.getframerate() * w.getnchannels()
    except (OSError, EOFError, wave.Error):
        return {"sure": 0.0, "tepe": 0.0, "kirpik": 0.0}
    if not a:
        return {"sure": 0.0, "tepe": 0.0, "kirpik": 0.0}
    a = a[int(hiz * 0.1):] or a                       # açılış tıkırtısı sayılmaz
    return {"sure": len(a) / hiz, "tepe": max(max(a), -min(a)) / 32768,
            "kirpik": sum(1 for x in a if x >= 32700 or x <= -32700) / len(a)}


def giris_kis(carpan):
    """Varsayılan mikrofonun düzeyini kısar; yeni düzeyi (0..1) ya da None döner. Yalnız düşürür ve donanımın kazançsız
    düzeyinin (PulseAudio "Base Volume") altına inmez: dahili dijital mikrofonlarda %100, +20 dB yazılımsal kazançtır ve
    konuşmayı kırpar; ek kazancı olmayan mikrofona (Base Volume %100) hiç dokunulmaz. WirePlumber düzeyi kalıcı saklar."""
    ortam = dict(os.environ, LC_ALL="C")
    try:
        ad = subprocess.run(["pactl", "get-default-source"], capture_output=True, text=True, timeout=3, env=ortam).stdout.strip()
        liste = subprocess.run(["pactl", "list", "sources"], capture_output=True, text=True, timeout=3, env=ortam).stdout
        blok = next(b for b in liste.split("\nSource #") if f"Name: {ad}\n" in b)
        temel = int(re.search(r"Base Volume:.*?(\d+)%", blok).group(1))
        simdi = max(int(x) for x in re.findall(r"(\d+)%", re.search(r"\n\s*Volume:(.*)", blok).group(1)))
        if simdi <= temel:
            return None
        yeni = max(temel, int(simdi * carpan))
        subprocess.run(["pactl", "set-source-volume", ad, f"{yeni}%"], timeout=3, env=ortam)
        return yeni / 100
    except (OSError, ValueError, AttributeError, StopIteration, subprocess.TimeoutExpired):
        return None


def bos_nedeni(ozet):
    """Yazıya dökülemeyen kayıt için kullanıcıya gösterilecek açıklama."""
    if ozet["sure"] < 0.4:
        return "Kayıt çok kısa. Kısayola basıp konuş, bitince yeniden bas."
    if ozet["tepe"] < 0.001:
        return "Mikrofondan hiç ses gelmedi. Ayarlar → Ses → Giriş'ten doğru mikrofonun seçili ve açık olduğunu denetle."
    if ozet["tepe"] < 0.01:
        return "Ses çok kısık geldi. Mikrofona yaklaş ya da Ayarlar → Ses'ten giriş düzeyini yükselt."
    if ozet["kirpik"] > 0.01:
        return "Ses çok yüksek geldiği için bozuldu. Ayarlar → Ses'ten giriş düzeyini düşür."
    return "Konuşma anlaşılamadı. Biraz daha yakından ve net konuşmayı dene."


def temizle(metin):
    satirlar = []
    for s in metin.splitlines():
        s = re.sub(r"\s+", " ", s).strip()
        if s and not UYDURMA.match(s):
            satirlar.append(s)
    return tekrari_at(" ".join(satirlar).strip())


def tekrari_at(metin):
    """Metnin tamamı aynı cümlenin art arda yinelenmesiyse tek kopyasını döner (whisper kısa kayıtta cümleyi baştan
    yazabiliyor: "Karanlık temayı aç. Karanlık temayı aç."). Tek sözcüklük yinelemeler ("evet, evet") değişmez."""
    c = re.findall(r"[^.!?…]+[.!?…]*", metin)
    c = [x.strip() for x in c if x.strip()]
    sade = [re.sub(r"[^\w ]", "", x).strip().lower() for x in c]
    if len(c) > 1 and len(set(sade)) == 1 and len(sade[0].split()) > 1:
        return c[0]
    return metin


def konusma_var(yol):
    """Bitmiş kayıtta konuşma var mı? Gürültü tayfının üstüne en az yarım saniye çıkılmış mı diye bakılır; ortam gürültüsü
    önce kaydın tamamından öğrenilir (konuşma hemen başlamış olabilir). Canlı kapıdan gevşektir, çünkü kaydın tümü elde.
    Ölçüm (fan 2600-7700 devir): 10 konuşmanın 10'u geçti, 40 sn sessizlik geçmedi. Bakılamıyorsa False."""
    try:
        from angora_asistan import ses as asistan_ses
        with wave.open(yol, "rb") as w:
            if (w.getframerate(), w.getnchannels(), w.getsampwidth()) != (16000, 1, 2):
                return False
            b = w.readframes(w.getnframes())
        parca = [b[i:i + 1600] for i in range(0, len(b) - 1599, 1600)]
        T = asistan_ses.TayfDuzeyi
        if not parca or not T.var():
            return False
        eski, T._ortak = T._ortak, None
        try:
            for _ in range(2):
                t = T()
                puan = [t.olc(v) for v in parca]
        finally:
            T._ortak = eski
        return max(puan) >= T.BASLA and sum(x >= T.DEVAM for x in puan) >= 10
    except (ImportError, OSError, EOFError, wave.Error, ValueError):
        return False


def _ortak(dil, m, istem=None, vad=True):
    a = ["-m", m, "-l", dil or "tr", "-t", str(is_parcacigi()), "-sns"]
    if vad and os.path.isfile(VAD):
        # Konuşma olmayan bölümler atılır, uzun kayıt konuşma aralarından bölütlenir (uydurmayı da önler)
        a += ["--vad", "-vm", VAD, "-vt", "0.5", "-vspd", "250", "-vsd", "700", "-vp", "200",
              "-vmsd", "25"]          # 30 sn'lik whisper penceresine sığsın: uzun konuşma kendiliğinden bölünür
    istem = istem or ISTEM.get(dil or "tr")
    if istem:
        a += ["--prompt", istem]
    return a


def cevir(wav, dil="tr", amac="dikte", istem=None, konusma=None):
    """WAV dosyasını yazıya döker; boş metin = anlaşılamadı. Süre ölçülür, büyük model yavaşsa bir dahakine hızlıya
    geçilir. istem: whisper'a örnek metin (ör. asistan "Kuzgun" adını öğretir). konusma: True = çağıran konuşma olduğunu
    zaten biliyor (asistanın kaydı konuşmayla başlayıp biter), None = burada bakılır."""
    m = model(amac)
    if not m or not os.access(MOTOR, os.X_OK):
        return ""
    ses = wav_suresi(wav)
    # Kısa kayıt (komut, soru, tek cümle): whisper penceresi 30 sn yerine kaydın boyunca işlenir ve VAD kullanılmaz.
    # Fan gürültüsünde VAD cümlenin başını, bazen tamamını atıyordu; dizüstü mikrofonunda 10 cümle: 6,9 → 2,8 sn,
    # metin benzerliği (büyük-turbo) 0,62 → 0,86. Konuşma algılanmazsa eski yol: VAD boş kaydı boş bırakır.
    kisa = ses <= KISA_SN and (konusma_var(wav) if konusma is None else konusma)
    if kisa:
        m = _bul(HIZLI) or m
    komut = [MOTOR] + _ortak(dil, m, istem, vad=not kisa) + ["-nt", "-np", "-bs", "5", "-f", wav]
    if kisa:
        komut += ["-ac", str(min(1500, max(600, int(ses * 50) + 200)))]
    bas = time.monotonic()
    try:
        r = subprocess.run(komut, capture_output=True, text=True, timeout=max(120, ses * 8))
    except (OSError, subprocess.TimeoutExpired):
        if m.endswith(DOGRU) and not kisa:
            _olcum_yaz(m, max(ses, 3), 99 * max(ses, 3))   # zaman aşımı: bu makinede büyük model kullanılmaz
        return ""
    if not kisa:                 # kısa yolun hızı, büyük modelin seçimini etkileyen ölçüyü yanıltır
        _olcum_yaz(m, ses, time.monotonic() - bas)
    # Bazı ekran kartı sürücülerinde motor, yazıyı döktükten SONRA kapanırken (Vulkan kaynaklarını bırakırken) düşer
    # (0.9 raporu 93c14699: exit → libggml-vulkan → vkDestroyFence → abort). Metin o sırada çoktan yazılmıştır;
    # sinyalle bitmiş olsa da çıktı kullanılır. Gerçek hata (model açılamadı vb.) pozitif çıkış koduyla gelir.
    if r.returncode == 0 or (r.returncode < 0 and r.stdout.strip()):
        return temizle(r.stdout)
    return ""


# ── Canlı Altyazı: model bir kez yüklenir (whisper-server, yalnız 127.0.0.1) ───────────
class Sunucu:
    def __init__(self, dil="tr", model_yolu=None, istem=None, ek=()):
        self.dil, self.model_yolu, self.istem, self.ek = dil, model_yolu, istem, list(ek)
        self.p = None
        self.port = 0
        self.son_sure = 0.0
        self.zaman_asimi = 60       # sn; bundan uzun süren parça canlı altyazı için zaten işe yaramaz

    def baslat(self):
        m = self.model_yolu or model("altyazi")
        if not m or not os.access(SUNUCU, os.X_OK):
            return False
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        a = [SUNUCU, "--host", "127.0.0.1", "--port", str(self.port)] + \
            _ortak(self.dil, m, self.istem, vad=not self.model_yolu) + ["-nt", "-bs", "1"] + self.ek
        try:
            self.p = subprocess.Popen(a, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            return False
        # Model yüklenene kadar bekle (USB'deki canlı oturumda uzun sürebilir)
        bitis = time.monotonic() + 300
        while time.monotonic() < bitis and self.p.poll() is None:
            try:
                with socket.create_connection(("127.0.0.1", self.port), timeout=1):
                    return True
            except OSError:
                time.sleep(0.5)
        self.durdur()
        return False

    def cevir(self, wav, istem=None):
        """istem: bu istek için başka örnek metin (" " = hiç yok)."""
        if not self.p or self.p.poll() is not None:
            return ""
        sinir = uuid.uuid4().hex
        if isinstance(wav, bytes):          # bellekteki WAV: diske yazılmaz
            veri = wav
        else:
            with open(wav, "rb") as f:
                veri = f.read()
        ek = f"\r\n--{sinir}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{istem}" if istem else ""
        govde = b"".join([
            f"--{sinir}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\n"
            f"Content-Type: audio/wav\r\n\r\n".encode(), veri,
            f"\r\n--{sinir}\r\nContent-Disposition: form-data; name=\"response_format\"\r\n\r\ntext"
            f"\r\n--{sinir}\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\n{self.dil}"
            f"{ek}\r\n--{sinir}--\r\n".encode()])
        ist = urllib.request.Request(f"http://127.0.0.1:{self.port}/inference", data=govde, method="POST",
                                     headers={"Content-Type": f"multipart/form-data; boundary={sinir}"})
        bas = time.monotonic()
        try:
            with urllib.request.urlopen(ist, timeout=self.zaman_asimi) as y:
                metin = y.read().decode("utf-8", "replace")
        except OSError:
            return ""
        finally:
            self.son_sure = time.monotonic() - bas
        return temizle(metin)

    def durdur(self):
        if self.p and self.p.poll() is None:
            self.p.terminate()
            try:
                self.p.wait(3)
            except subprocess.TimeoutExpired:
                self.p.kill()
        self.p = None
