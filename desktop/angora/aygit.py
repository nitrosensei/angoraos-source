"""AngoraOS Mobile: aygıta özgü donanım yolları ve ayarları — tek yerden.

Kaynak sırası (ilk bulunan kazanır):
  1. ortam değişkeni (ANGORA_CIKIS gibi; geliştirici denemesi için)
  2. /etc/angora/aygit  — derlemede aygıt profilinden yazılır (distro/mobil/aygit/<kod>/aygit.conf, ozellestir.sh)
  3. çalışırken algılama (sysfs: /sys/class/leds, /sys/class/backlight, /sys/class/timed_output, power_supply)
  4. güvenli öntanımlı (yoksa özellik kapalı kalır, hata vermez)

Masaüstünde (ANGORA_MOBIL yok ve /etc/angora/aygit yok) algılama /sys/class/backlight'a bakmaz: masaüstü ekran
ışığını brightnessctl ile yönetir, davranış değişmez.
"""
import glob
import os

AYAR = "/etc/angora/aygit"
_onbellek = None


def _oku():
    global _onbellek
    if _onbellek is None:
        d = {}
        try:
            with open(AYAR, encoding="utf-8") as f:
                for satir in f:
                    satir = satir.strip()
                    if not satir or satir.startswith("#") or "=" not in satir:
                        continue
                    k, v = satir.split("=", 1)
                    d[k.strip()] = v.strip().strip('"').strip("'")
        except OSError:
            pass
        _onbellek = d
    return _onbellek


def deger(anahtar, ontanimli=""):
    """Profil değeri (boşsa öntanımlı)."""
    v = _oku().get(anahtar, "")
    return v if v else ontanimli


def mobil():
    return os.environ.get("ANGORA_MOBIL") == "1" or os.path.exists(AYAR)


def arka_isik():
    """Ekran ışığı dizini (içinde brightness + max_brightness) ya da None.
    Android LED sınıfı (lcd-backlight) önce; Halium aygıtlarının çoğunda /sys/class/backlight/<panel> de olur."""
    p = deger("ARKA_ISIK")
    if p and os.path.exists(p + "/brightness"):
        return p
    if os.path.exists("/sys/class/leds/lcd-backlight/brightness"):
        return "/sys/class/leds/lcd-backlight"
    if mobil():
        for y in sorted(glob.glob("/sys/class/backlight/*")):
            if os.path.exists(y + "/brightness"):
                return y
    return None


def pil():
    """Aygıtın kendi pili (power_supply dizini) ya da None. Halium'da çoğu zaman "battery"; değilse type=Battery olan
    ilk kaynak (kulaklık/kalem gibi "scope=Device" piller sayılmaz)."""
    for p in (deger("PIL"), "/sys/class/power_supply/battery"):
        if p and os.path.exists(p + "/capacity"):
            return p
    for p in sorted(glob.glob("/sys/class/power_supply/*")):
        try:
            if open(p + "/type").read().strip() != "Battery":
                continue
            if os.path.exists(p + "/scope") and open(p + "/scope").read().strip() == "Device":
                continue
        except OSError:
            continue
        if os.path.exists(p + "/capacity"):
            return p
    return None


def titresim():
    """Titreşim motoru dizini ya da None. İki arayüz: LED sınıfı (duration + activate) ve eski timed_output (enable)."""
    adaylar = [deger("TITRESIM"), "/sys/class/leds/vibrator", "/sys/class/timed_output/vibrator"]
    for p in adaylar:
        if p and (os.path.exists(p + "/activate") or os.path.exists(p + "/enable")):
            return p
    return None


def titret(yol, ms):
    """yol: titresim()'in döndürdüğü dizin. Yazılamazsa OSError yükseltir (çağıran bir daha denemez)."""
    ms = str(max(5, min(int(ms), 200)))
    if os.path.exists(yol + "/activate"):
        with open(yol + "/duration", "w") as f:
            f.write(ms)
        with open(yol + "/activate", "w") as f:
            f.write("1")
    else:
        with open(yol + "/enable", "w") as f:
            f.write(ms)


def ekran_cikisi():
    """phoc çıkış adı (wlr-randr --output). Droidian hwcomposer arka ucunda her aygıtta HWCOMPOSER-1."""
    return os.environ.get("ANGORA_CIKIS") or deger("EKRAN_CIKIS", "HWCOMPOSER-1")


def kamera_dik_donus():
    """Kamera görüntüsünün dik geldiği ekran dönüşü (wlr-randr Transform, derece). X606F: 270.
    Android'deki kamera sensör yönüne (CameraInfo.orientation) karşılık gelir; profil KAMERA_DIK_DONUS ile verir."""
    try:
        return int(deger("KAMERA_DIK_DONUS", "270")) % 360
    except ValueError:
        return 270


def kamera_boyutlari(ontanimli):
    """{kamera_no: ((önizleme_g, önizleme_y), (foto_g, foto_y))}. Profil: KAMERA_ARKA=1280x960,3264x2448
    KAMERA_ON=1600x1200,2560x1920 (önizleme,fotoğraf). Tanımsız olan kamera öntanımlıyı kullanır."""
    s = dict(ontanimli)
    for no, anahtar in ((0, "KAMERA_ARKA"), (1, "KAMERA_ON")):
        v = deger(anahtar)
        if not v:
            continue
        try:
            o, f = v.split(",")
            s[no] = (tuple(int(x) for x in o.lower().split("x")), tuple(int(x) for x in f.lower().split("x")))
        except ValueError:
            pass
    return s
