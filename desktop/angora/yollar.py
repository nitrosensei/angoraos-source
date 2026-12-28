"""Angora kaynak dosyalarının (logo, simge, yazı tipi) yolu.

Kurulu sistemde her şey /usr/share/angora altındadır (kur.sh / iso.sh kopyalar). Geliştirme ağacında
(Windows ön izlemesi dahil) aynı dosyalar depodan okunur: desktop/simgeler, desktop/branding, branding/logo.
QML'de: Sistem.kaynak("logo-beyaz.svg") → file:///… adresi, Sistem.kaynakYolu(ad) → düz dosya yolu.
"""
import os

SISTEM_KOKU = "/usr/share/angora"
_MASAUSTU = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))   # depo: desktop/
_DEPO = os.path.dirname(_MASAUSTU)

# Kurulu adı depodaki adından farklı olanlar
_ESLEME = {
    "logo-beyaz.svg": [os.path.join(_DEPO, "branding", "logo", "angoraos-logo-beyaz.svg")],
    "logo-siyah.svg": [os.path.join(_DEPO, "branding", "logo", "angoraos-logo-siyah.svg")],
    "angora-simge.svg": [os.path.join(_MASAUSTU, "branding", "angora-simge.svg")],
}

# Hiçbir simge bulunamadığında kullanılan, depoyla gelen genel simgeler (simgeler/genel → /usr/share/angora/genel)
GENEL_UYGULAMA = "genel/uygulama.svg"
GENEL_UYGULAMA_KOYU = "koyu/uygulama.svg"
GENEL_DOSYA = "genel/dosya.svg"
GENEL_KLASOR = "genel/klasor.svg"


def _adaylar(ad):
    if ad.startswith("/usr/share/backgrounds/angora/"):   # duvar kâğıtları: depoda küçük ön izleme kopyaları
        return [os.path.join(_DEPO, "branding", "wallpapers", "onizleme", os.path.basename(ad)), ad]
    ad = ad.lstrip("/").replace("\\", "/")
    return (_ESLEME.get(ad, []) + [os.path.join(_MASAUSTU, "simgeler", ad), os.path.join(_MASAUSTU, "branding", ad)]
            + [os.path.join(SISTEM_KOKU, ad)])


def yol(ad):
    """İlk bulunan dosyanın yolu; hiçbiri yoksa kurulu sistemdeki beklenen yol."""
    for a in _adaylar(ad):
        if os.path.isfile(a):
            return a.replace("\\", "/")
    if ad.startswith("/"):
        return ad
    return os.path.join(SISTEM_KOKU, ad.lstrip("/")).replace("\\", "/")


def adres(ad):
    """file:/// adresi; dosya hiçbir yerde yoksa "" (Image/FontLoader boş kaynakla uyarı basmaz)."""
    from PySide6.QtCore import QUrl
    y = yol(ad)
    return QUrl.fromLocalFile(y).toString() if os.path.isfile(y) else ""


def koyu_simge(ad):
    """Bir Angora simgesinin koyu sürümünün dosyası (simgeler/koyu → /usr/share/angora/koyu); yoksa "".
    Yalnız kendi simgelerimizin koyusu vardır: üçüncü taraf adları ve dosya yolları hep "" döner."""
    if not ad.startswith("angora-") or "/" in ad or "\\" in ad:
        return ""
    y = yol(f"koyu/{ad}.svg")
    return y if os.path.isfile(y) else ""


def simge_dizinleri():
    """QIcon yedek arama yollarına eklenecek depo dizini: simgeler/scalable/apps (angora-* uygulama simgeleri;
    kurulu sistemde bunlar hicolor temasındadır)."""
    d = os.path.join(_MASAUSTU, "simgeler", "scalable", "apps")
    return [d] if os.path.isdir(d) else []


# Simge teması önbelleği oturum boyunca eski kalır: yeni kurulan paketin simgesi QIcon.fromTheme ile ancak yeniden
# girişte bulunur. Bulunamayan ad bir de paketlerin simge koyduğu yerlerde aranır (büyükten küçüğe).
SIMGE_KOKLERI = [os.path.expanduser("~/.local/share"), os.path.expanduser("~/.local/share/flatpak/exports/share"),
                 "/var/lib/flatpak/exports/share", "/usr/local/share", "/usr/share"]
_BOYLAR = ("512x512", "256x256@2", "256x256", "scalable", "192x192", "128x128@2", "128x128", "96x96", "64x64", "48x48", "32x32")


def yeni_simge(ad, kokler=None):
    """Uygulama simgesinin dosya yolu ya da boş metin."""
    if not ad or "/" in ad or ad.startswith("."):
        return ""
    for kok in kokler or SIMGE_KOKLERI:
        aday = [os.path.join(kok, "icons", "hicolor", b, "apps", ad + (".svg" if b == "scalable" else ".png")) for b in _BOYLAR]
        for y in aday + [os.path.join(kok, "pixmaps", ad + u) for u in (".png", ".svg")]:
            if os.path.isfile(y):
                return y
    return ""
