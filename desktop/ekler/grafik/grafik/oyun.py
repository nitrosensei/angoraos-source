"""Oyunlara uygulanan ayarlar (kullanıcı düzeyi): FPS sınırı ve gösterge (MangoHud), keskinleştirme (vkBasalt).

Vulkan oyunlarında ve Proton ile çalışan Windows oyunlarında geçerlidir. Kullanıcının kendi MangoHud / vkBasalt ayar
dosyalarına dokunulmaz: ayrı dosya yazılır, yeri ortam değişkeniyle bildirilir. Değişkenleri uygulamaları açan masaüstü okur
(angora/servis.py: oyun_ortami); oturumu yeniden açmak gerekmez."""
import json
import os
import shutil

KATMANLAR = "/usr/share/vulkan/implicit_layer.d"
VARSAYILAN = {"gosterge": False, "ayrinti": 1, "konum": "top-left", "fps": 0, "keskin": 0}
KONUMLAR = ("top-left", "top-right", "bottom-left", "bottom-right")
AYRINTILAR = (("fps", "frametime=0"), ("fps", "frametime=0", "gpu_stats", "gpu_temp", "cpu_stats", "vram"),
              ("fps", "frame_timing", "gpu_stats", "gpu_temp", "gpu_core_clock", "gpu_power", "cpu_stats", "cpu_temp", "vram", "ram"))


def _kok():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")


def yollar():
    k = _kok()
    return {"ayar": k + "/angora/grafik-oyun.json", "mangohud": k + "/angora/mangohud.conf", "vkbasalt": k + "/angora/vkbasalt.conf",
            "ortam": k + "/angora/oyun-ortami.conf"}


def var():
    return {"mangohud": bool(shutil.which("mangohud")), "vkbasalt": os.path.exists(KATMANLAR + "/vkBasalt.json")}


def duzelt(a):
    a, s = a if isinstance(a, dict) else {}, dict(VARSAYILAN)
    if isinstance(a.get("gosterge"), bool):
        s["gosterge"] = a["gosterge"]
    if a.get("konum") in KONUMLAR:
        s["konum"] = a["konum"]
    for k, en in (("ayrinti", 2), ("fps", 360), ("keskin", 100)):
        if isinstance(a.get(k), int) and not isinstance(a[k], bool):
            s[k] = max(0, min(en, a[k]))
    if 0 < s["fps"] < 20:
        s["fps"] = 20
    return s


def oku():
    try:
        with open(yollar()["ayar"], encoding="utf-8") as f:
            return duzelt(json.load(f))
    except (OSError, ValueError):
        return dict(VARSAYILAN)


def metinler(a):
    """(mangohud.conf, vkbasalt.conf)"""
    m = ["# Ekran Kartı uygulaması yazar; elle değiştirmeyin", "fps_limit=%d" % a["fps"]]
    if a["gosterge"]:
        m += ["legacy_layout=0", "position=" + a["konum"], "round_corners=8", "background_alpha=0.4", "font_size=20", *AYRINTILAR[a["ayrinti"]]]
    else:
        m += ["no_display"]
    v = ["effects = cas", "casSharpness = %.2f" % (a["keskin"] / 100), "enableOnLaunch = True", "toggleKey = Home"]
    return "\n".join(m) + "\n", "\n".join(v) + "\n"


def ortam(a, v):
    y, s = yollar(), []
    if v["mangohud"] and (a["gosterge"] or a["fps"]):
        s += ["MANGOHUD=1", "MANGOHUD_CONFIGFILE=" + y["mangohud"]]
    if v["vkbasalt"] and a["keskin"]:
        s += ["ENABLE_VKBASALT=1", "VKBASALT_CONFIG_FILE=" + y["vkbasalt"]]
    return s


def _yaz(yol, metin):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol + ".yeni", "w", encoding="utf-8") as f:
        f.write(metin)
    os.replace(yol + ".yeni", yol)


def yaz(a):
    a, y = duzelt(a), yollar()
    m, v = metinler(a)
    _yaz(y["mangohud"], m)
    _yaz(y["vkbasalt"], v)
    _yaz(y["ayar"], json.dumps(a, indent=1))
    o = ortam(a, var())
    if o:
        _yaz(y["ortam"], "# Ekran Kartı uygulaması (Oyun bölümü)\n" + "\n".join(o) + "\n")
    elif os.path.exists(y["ortam"]):
        os.unlink(y["ortam"])
    return a

