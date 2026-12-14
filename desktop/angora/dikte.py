"""Dikte ve Canlı Altyazı: cihaz üzerinde konuşmayı yazıya döker (whisper.cpp). Qt'ye bağımlı değildir;
kabuk (servis.py, Meta+D) ve erişilebilirlik hizmeti (bin/angora-erisim, Canlı Altyazı) kullanır.

Dosyalar (distro/modeller/kur.sh kurar):
  /usr/lib/angora/dikte/whisper-cli, whisper-server, lib*.so   (CPU arka uçları + Vulkan; çalışırken seçilir)
  /usr/lib/angora/dikte/ggml-silero-v6.2.0.bin                  ses etkinliği algılama (VAD)
  modeller: /usr/lib/angora/dikte/modeller/   (kurulu sistem: angora-kur ya da angora-dikte-model paketi)
            /run/live/medium/live/modeller/   (canlı oturum: ISO'da squashfs dışında durur)
    ggml-large-v3.bin             dikte, en yüksek doğruluk (≥ 8 GB bellek)
    ggml-large-v3-turbo-q8_0.bin  canlı altyazı; zayıf donanımda ve canlı oturumda dikte

Model seçimi kullanıcıya sorulmaz: bellek, canlı oturum ve ölçülen hıza göre sistem seçer. Büyük model bir kez
yavaş kalırsa (işlem süresi konuşma süresinin YAVAS_ORAN katını aşarsa) bu bilgisayarda hızlı modele geçilir."""
import json
import os
import re
import socket
import subprocess
import time
import uuid
import urllib.request

DIZIN = "/usr/lib/angora/dikte"
MOTOR = DIZIN + "/whisper-cli"
SUNUCU = DIZIN + "/whisper-server"
VAD = DIZIN + "/ggml-silero-v6.2.0.bin"
MODEL_DIZINLERI = (DIZIN + "/modeller", "/run/live/medium/live/modeller", DIZIN)
DOGRU = "ggml-large-v3.bin"
HIZLI = "ggml-large-v3-turbo-q8_0.bin"
ESKI = "model.bin"                      # önceki düzen: tek model
DOGRU_EN_AZ_BELLEK = 7.0                # GiB; 8 GB'lık makinede MemTotal ≈ 7,6
YAVAS_ORAN = 0.75                       # işlem süresi / konuşma süresi
OLCUM = os.path.expanduser("~/.cache/angora/dikte.json")
# Noktalama ve büyük harf için örnek: whisper önceki metnin biçimini sürdürür
ISTEM = {"tr": "Merhaba, nasılsınız? Bugün toplantıyı saat üçte yapalım. Teşekkürler.",
         "en": "Hello, how are you? Let's meet at three o'clock today. Thanks.",
         "de": "Hallo, wie geht es Ihnen? Treffen wir uns heute um drei Uhr. Danke."}
# Sessizlikte / müzikte whisper'ın uydurduğu, eğitim verisindeki altyazı imzaları
UYDURMA = re.compile(r"^\W*(alt ?yaz[ıi]\W*(m\.?\s?k\.?)?|altyaz[ıi]lar?\b.*|izledi[gğ]iniz i[cç]in te[sş]ekk[uü]r(ler|ederim)\W*|"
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


def temizle(metin):
    satirlar = []
    for s in metin.splitlines():
        s = re.sub(r"\s+", " ", s).strip()
        if s and not UYDURMA.match(s):
            satirlar.append(s)
    return " ".join(satirlar).strip()


def _ortak(dil, m):
    a = ["-m", m, "-l", dil or "tr", "-t", str(is_parcacigi()), "-sns"]
    if os.path.isfile(VAD):
        # Konuşma olmayan bölümler atılır, uzun kayıt konuşma aralarından bölütlenir (uydurmayı da önler)
        a += ["--vad", "-vm", VAD, "-vt", "0.5", "-vspd", "250", "-vsd", "700", "-vp", "200",
              "-vmsd", "25"]          # 30 sn'lik whisper penceresine sığsın: uzun konuşma kendiliğinden bölünür
    istem = ISTEM.get(dil or "tr")
    if istem:
        a += ["--prompt", istem]
    return a


def cevir(wav, dil="tr", amac="dikte"):
    """WAV dosyasını yazıya döker; boş metin = anlaşılamadı. Süre ölçülür, büyük model yavaşsa bir dahakine hızlıya
    geçilir."""
    m = model(amac)
    if not m or not os.access(MOTOR, os.X_OK):
        return ""
    ses = wav_suresi(wav)
    komut = [MOTOR] + _ortak(dil, m) + ["-nt", "-np", "-bs", "5", "-f", wav]
    bas = time.monotonic()
    try:
        r = subprocess.run(komut, capture_output=True, text=True, timeout=max(120, ses * 8))
    except (OSError, subprocess.TimeoutExpired):
        if m.endswith(DOGRU):
            _olcum_yaz(m, max(ses, 3), 99 * max(ses, 3))   # zaman aşımı: bu makinede büyük model kullanılmaz
        return ""
    _olcum_yaz(m, ses, time.monotonic() - bas)
    # Bazı ekran kartı sürücülerinde motor, yazıyı döktükten SONRA kapanırken (Vulkan kaynaklarını bırakırken) düşer
    # (0.9 raporu 93c14699: exit → libggml-vulkan → vkDestroyFence → abort). Metin o sırada çoktan yazılmıştır;
    # sinyalle bitmiş olsa da çıktı kullanılır. Gerçek hata (model açılamadı vb.) pozitif çıkış koduyla gelir.
    if r.returncode == 0 or (r.returncode < 0 and r.stdout.strip()):
        return temizle(r.stdout)
    return ""


# ── Canlı Altyazı: model bir kez yüklenir (whisper-server, yalnız 127.0.0.1) ───────────
class Sunucu:
    def __init__(self, dil="tr"):
        self.dil = dil
        self.p = None
        self.port = 0
        self.son_sure = 0.0
        self.zaman_asimi = 60       # sn; bundan uzun süren parça canlı altyazı için zaten işe yaramaz

    def baslat(self):
        m = model("altyazi")
        if not m or not os.access(SUNUCU, os.X_OK):
            return False
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        a = [SUNUCU, "--host", "127.0.0.1", "--port", str(self.port)] + _ortak(self.dil, m) + ["-nt", "-bs", "1"]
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

    def cevir(self, wav):
        if not self.p or self.p.poll() is not None:
            return ""
        sinir = uuid.uuid4().hex
        with open(wav, "rb") as f:
            veri = f.read()
        govde = b"".join([
            f"--{sinir}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\n"
            f"Content-Type: audio/wav\r\n\r\n".encode(), veri,
            f"\r\n--{sinir}\r\nContent-Disposition: form-data; name=\"response_format\"\r\n\r\ntext"
            f"\r\n--{sinir}\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\n{self.dil}"
            f"\r\n--{sinir}--\r\n".encode()])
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
