"""Arayüzü hangi ekran kartı çizecek? Qt'ye bağımlı değildir.

Harici kart varsa kabuk onda, yoksa işlemcinin içindeki dahili grafikte çizilir. Ekran zaten harici karta bağlıysa
(masaüstü bilgisayar) yapılacak bir şey yoktur. Elle seçim: ~/.config/angora/ekran-karti ("harici" ya da "dahili").

Ortam değişkenleri yalnız kabuk içindir: ilk kare çizilince geri alınır ki kabuktan açılan uygulamalar harici karta
taşınmasın. Kabuk harici kartta ilk karesini çizemeden kapanırsa sonraki açılışta dahili grafiğe dönülür."""
import glob
import os
import time

SYS = "/sys/class/drm"
AYAR = "~/.config/angora/ekran-karti"
IZ = "~/.cache/angora-ekran-karti"         # içinde "deneniyor" kaldıysa son açılış ilk kareye ulaşamadı
NVIDIA_EGL = "/usr/share/glvnd/egl_vendor.d/10_nvidia.json"
MESA_EGL = "/usr/share/glvnd/egl_vendor.d/50_mesa.json"
BEKLE = 24 * 3600                          # başarısızlıktan sonra bir gün dahili grafik


def _oku(yol):
    try:
        with open(os.path.expanduser(yol), encoding="ascii", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def _yaz(yol, metin):
    try:
        with open(os.path.expanduser(yol), "w", encoding="ascii") as f:
            f.write(metin)
    except OSError:
        pass


def kartlar():
    liste = []
    for k in sorted(glob.glob(SYS + "/card[0-9]*")):
        if "-" in os.path.basename(k):
            continue
        liste.append({"ad": os.path.basename(k), "surucu": os.path.basename(os.path.realpath(k + "/device/driver")),
                      "pci": os.path.basename(os.path.realpath(k + "/device")),
                      "ilk": _oku(k + "/device/boot_vga") == "1",
                      "ekranli": any(_oku(b) == "connected" for b in glob.glob(k + "-*/status"))})
    return liste


def harici_ortam(liste=None):
    """Kabuğu harici kartta çizdiren ortam değişkenleri; gerekmiyorsa boş."""
    liste = kartlar() if liste is None else liste
    if len(liste) < 2 or not any(k["ekranli"] and k["ilk"] for k in liste):
        return {}
    for k in liste:
        if k["ilk"]:
            continue
        if k["surucu"] == "nvidia" and os.path.exists(NVIDIA_EGL):
            return {"__NV_PRIME_RENDER_OFFLOAD": "1", "__EGL_VENDOR_LIBRARY_FILENAMES": NVIDIA_EGL}
        if k["surucu"] == "amdgpu":
            return {"DRI_PRIME": "pci-" + k["pci"].replace(":", "_").replace(".", "_")}
    return {}


def mesa_ortam(liste=None):
    """NVIDIA sürücüsü kurulu ama kart yoksa GLVND yine de NVIDIA kitaplıklarını yükler (süreç başına 10-15 MB).
    Bütün kartların sürücüsü biliniyor ve hiçbiri NVIDIA değilse kabuk yalnız Mesa'yı yükler. Oturumun tamamına
    verilmez: Flatpak uygulamaları değişkeni devralır, dosya onların içinde bu yolda yoktur."""
    liste = kartlar() if liste is None else liste
    if (not liste or any(k["surucu"] in ("", "nvidia", "nouveau") for k in liste) or not os.path.exists(MESA_EGL)):
        return {}
    return {"__EGL_VENDOR_LIBRARY_FILENAMES": MESA_EGL}


def hazirla(simdi=None):
    """QGuiApplication kurulmadan önce çağrılır. Uygulanan değişkenleri döndürür (ilk_kare'ye verilir)."""
    simdi = time.time() if simdi is None else simdi
    secim = _oku(AYAR)
    if secim == "dahili" or os.environ.get("ANGORA_MOBIL") == "1":
        return {}
    iz = _oku(IZ).split()
    if iz and iz[0] == "deneniyor":
        iz = ["olmadi", str(int(simdi))]
        _yaz(IZ, " ".join(iz))
        print("angora: arayüz harici ekran kartında açılamadı, dahili grafik kullanılıyor", flush=True)
    if len(iz) == 2 and iz[0] == "olmadi" and iz[1].isdigit() and simdi - int(iz[1]) < BEKLE:
        return {}
    ortam = {a: d for a, d in harici_ortam().items() if a not in os.environ}
    if ortam:
        os.environ.update(ortam)
        _yaz(IZ, "deneniyor")
    return ortam


def ilk_kare(ortam):
    for a in ortam:
        os.environ.pop(a, None)
    if ortam:
        _yaz(IZ, "calisti")
