"""Yerel model: isteğe bağlı indirme (sha256 doğrulamalı), ilk istekte yükleme, boşta kalınca bellekten atma.

Model ISO'ya gömülmez. Ayarlar → Kuzgun Asistan'dan "Yerel model" seçilince kullanıcının kendi klasörüne indirilir
(~/.local/share/angora/asistan/modeller), boyutu ve sha256'sı aşağıdaki sabit değerle doğrulanmadan kullanılmaz.

Sunucu: llama.cpp'nin llama-server'ı (/usr/lib/angora/llama/, distro/modeller/derle-llama.sh; Vulkan + tüm CPU
varyantları, çalışırken uyanı seçilir). Yalnız 127.0.0.1'de, rastgele bir kapıda dinler. Asistan hizmetinin alt
sürecidir: hizmetin systemd dilimindeki (angora-asistan.slice) CPU ve bellek sınırları ona da uygulanır.
"""
import hashlib
import os
import shutil
import socket
import subprocess
import threading
import time
import urllib.request

# Qwen3-4B, resmi Qwen deposu (Apache-2.0). 4B Q4_K_M: ~2,5 GB disk, ~3 GB bellek (4K bağlamla), araç çağrısı iyi,
# Türkçe yeterli. Değer Hugging Face LFS oid'i (2026-12-12'de API'den okundu).
MODEL = {
    "ad": "Qwen3 4B (Q4_K_M)",
    "dosya": "Qwen3-4B-Q4_K_M.gguf",
    "boyut": 2497280256,
    "sha256": "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5",
    "adres": "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf",
    "lisans": "Apache-2.0",
    "en_az_bellek_gib": 6.0,
}
MODEL_DIZIN = os.path.expanduser("~/.local/share/angora/asistan/modeller")
SUNUCU_ADAYLARI = ("/usr/lib/angora/llama/llama-server",)
BAGLAM = 4096


def model_yolu():
    return os.path.join(MODEL_DIZIN, MODEL["dosya"])


def sunucu_yolu():
    for y in SUNUCU_ADAYLARI:
        if os.access(y, os.X_OK):
            return y
    return shutil.which("llama-server")


def bellek_gib():
    try:
        with open("/proc/meminfo") as f:
            for s in f:
                if s.startswith("MemTotal:"):
                    return int(s.split()[1]) / 1048576
    except (OSError, ValueError, IndexError):
        pass
    return 0.0


def model_hazir():
    y = model_yolu()
    return os.path.isfile(y) and os.path.getsize(y) == MODEL["boyut"]


def gpu_var():
    try:
        for d in os.listdir("/sys/class/drm"):
            if d.startswith("renderD"):
                surucu = os.path.basename(os.path.realpath(f"/sys/class/drm/{d}/device/driver"))
                if surucu in ("i915", "xe", "amdgpu", "radeon", "nvidia", "nouveau"):
                    return True
    except OSError:
        pass
    return False


# ── İndirme ─────────────────────────────────────────────────────
class IndirmeHatasi(Exception):
    pass


def indir(ilerleme=None, iptal=None, model=None, hedef=None, parca=1 << 20):
    """Modeli indirir, boyut ve sha256 doğrular; yarım kalmış indirmeye kaldığı yerden devam eder.
    ilerleme(inen, toplam) çağrılır; iptal() True dönerse durur. Başarıda hedef yolu döner."""
    model = model or MODEL
    hedef = hedef or os.path.join(MODEL_DIZIN, model["dosya"])
    os.makedirs(os.path.dirname(hedef), exist_ok=True)
    yarim = hedef + ".part"
    h = hashlib.sha256()
    inen = 0
    if os.path.exists(yarim):
        with open(yarim, "rb") as f:                 # yarım dosyanın özeti baştan hesaplanır
            while True:
                b = f.read(parca)
                if not b:
                    break
                h.update(b)
                inen += len(b)
        if inen > model["boyut"]:
            os.unlink(yarim)
            h, inen = hashlib.sha256(), 0
    if inen < model["boyut"]:
        ist = urllib.request.Request(model["adres"], headers={"User-Agent": "AngoraOS-Asistan"})
        if inen:
            ist.add_header("Range", f"bytes={inen}-")
        try:
            with urllib.request.urlopen(ist, timeout=30) as y:
                if inen and y.status != 206:             # sunucu devamı desteklemiyor: baştan
                    h, inen = hashlib.sha256(), 0
                    kip = "wb"
                else:
                    kip = "ab" if inen else "wb"
                with open(yarim, kip) as f:
                    while True:
                        if iptal and iptal():
                            raise IndirmeHatasi("iptal edildi")
                        b = y.read(parca)
                        if not b:
                            break
                        f.write(b)
                        h.update(b)
                        inen += len(b)
                        if ilerleme:
                            ilerleme(inen, model["boyut"])
        except OSError as e:
            raise IndirmeHatasi(f"indirilemedi: {e}") from e
    if inen != model["boyut"]:
        raise IndirmeHatasi(f"boyut tutmadı ({inen} / {model['boyut']} bayt)")
    if h.hexdigest() != model["sha256"]:
        os.unlink(yarim)
        raise IndirmeHatasi("sha256 doğrulanamadı: dosya bozuk ya da değiştirilmiş, silindi")
    os.replace(yarim, hedef)
    return hedef


# ── Yükleme / boşaltma ──────────────────────────────────────────
def _bos_kapi():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _saglik(adres):
    try:
        with urllib.request.urlopen(adres + "/health", timeout=2) as y:
            return y.status == 200
    except OSError:
        return False


class YerelModel:
    """İlk istekte llama-server'ı açar; bosta_sn boyunca istek gelmezse kapatır (bellek tamamen geri verilir).

    baslatici(argv) → Popen benzeri nesne ve saglik(adres) → bool testte değiştirilebilir."""

    def __init__(self, bosta_sn=300, baslatici=None, saglik=None, yol=None, sunucu=None, denetim_sn=10):
        self.bosta_sn = bosta_sn
        self._baslatici = baslatici or (lambda argv: subprocess.Popen(
            argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        self._saglik = saglik or _saglik
        self._yol = yol
        self._sunucu = sunucu
        self._p = None
        self.adres_ = ""
        self._son = 0.0
        self._mesgul = 0
        self._kilit = threading.RLock()
        self._dur = threading.Event()
        self._denetim_sn = denetim_sn
        self._izci = None
        self.yukleme_suresi = 0.0

    def yuklu(self):
        return self._p is not None and self._p.poll() is None

    def argv(self, kapi):
        n = os.cpu_count() or 4
        a = [self._sunucu or sunucu_yolu() or "llama-server", "-m", self._yol or model_yolu(),
             "--host", "127.0.0.1", "--port", str(kapi), "-c", str(BAGLAM), "-t", str(max(2, n // 2)),
             "--jinja", "--reasoning-budget", "0", "--no-webui", "-np", "1"]
        a += ["-ngl", "99"] if gpu_var() else ["-ngl", "0"]
        return a

    def baslat(self, bekle_sn=180):
        """Model yüklü değilse yükler; OpenAI uyumlu adresi döner (yüklenemezse "")."""
        with self._kilit:
            self._son = time.monotonic()
            if self.yuklu():
                return self.adres_
            kapi = _bos_kapi()
            bas = time.monotonic()
            try:
                self._p = self._baslatici(self.argv(kapi))
            except OSError:
                self._p = None
                return ""
            self.adres_ = f"http://127.0.0.1:{kapi}"
            bitis = time.monotonic() + bekle_sn
            while time.monotonic() < bitis and self._p.poll() is None:
                if self._saglik(self.adres_):
                    self.yukleme_suresi = time.monotonic() - bas
                    self._son = time.monotonic()
                    self._izci_baslat()
                    return self.adres_
                time.sleep(0.25)
            self.durdur()
            return ""

    def __enter__(self):
        """with model: ... → istek sürerken boşaltılmaz."""
        with self._kilit:
            self._mesgul += 1
            self._son = time.monotonic()
        return self

    def __exit__(self, *_):
        with self._kilit:
            self._mesgul -= 1
            self._son = time.monotonic()

    def dokun(self):
        self._son = time.monotonic()

    def bosalt_gerekirse(self, simdi=None):
        """Boşta süresi dolduysa modeli kapatır; kapattıysa True."""
        simdi = simdi if simdi is not None else time.monotonic()
        with self._kilit:
            if self.yuklu() and self._mesgul == 0 and simdi - self._son >= self.bosta_sn:
                self.durdur()
                return True
        return False

    def _izci_baslat(self):
        if self._izci and self._izci.is_alive():
            return
        self._dur.clear()

        def dongu():
            while not self._dur.wait(self._denetim_sn):
                if self.bosalt_gerekirse() or not self.yuklu():
                    return
        self._izci = threading.Thread(target=dongu, name="model-bosta", daemon=True)
        self._izci.start()

    def durdur(self):
        with self._kilit:
            p, self._p = self._p, None
            self._dur.set()
            if p is not None and p.poll() is None:
                p.terminate()
                try:
                    p.wait(5)
                except subprocess.TimeoutExpired:
                    p.kill()
