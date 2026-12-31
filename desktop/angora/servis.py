"""Sistem arka ucu: QML'e 'Sistem' adıyla açılır. Kabuk ve tüm Angora uygulamaları kullanır."""
import glob
import json
import os
import platform
import pwd
import re
import shutil
import socket
import tempfile
import threading
import time
import uuid

from PySide6.QtCore import (Qt, QObject, Signal, Slot, Property, QTimer, QFileSystemWatcher,
                            QRect, QRectF, QPointF, QSize, ClassInfo)
from PySide6.QtGui import (QIcon, QImage, QRegion, QImageReader, QPainter, QPainterPath, QColor,
                           QLinearGradient, QPen)
from PySide6.QtQuick import QQuickImageProvider
from PySide6.QtDBus import QDBusConnection, QDBusInterface, QDBusMessage

from . import araclar
from . import arka_isik                  # ekran ve klavye ışığı (logind)
from . import kilit_isigi                # Büyük Harf Kilidi göstergesi
from . import yollar
from .araclar import calistir
from . import sesler
from . import dikte as dikte_motoru      # whisper.cpp; model seçimi ve çeviri (angora/dikte.py)
from . import hafif                      # Hafif kip (Ayarlar → Pil/Güç): KWin efektleri, animasyonlar

DBUS_ADI = "org.angoraos.Kabuk"
# AngoraOS Mobile (phoc): KWin yok; ses PulseAudio, ekran ışığı LED sınıfı (angora/mobil_arka.py)
MOBIL = os.environ.get("ANGORA_MOBIL") == "1"


def _mime_simgesi(yol):
    from PySide6.QtCore import QMimeDatabase
    m = QMimeDatabase().mimeTypeForFile(yol)
    return [m.iconName(), m.genericIconName(), "text-x-generic"]


# ── İş parçacığından ana iş parçacığına sonuç taşıma ─────────────
def wifi_kayitlari():
    """Kayıtlı Wi-Fi ağları: [(ağ adı, uuid)], son kullanılan önce. Kayıt adı ağ adından farklı olabilir ("Ev 1")."""
    _k, c = calistir(["nmcli", "-t", "-f", "TIMESTAMP,UUID,TYPE", "connection", "show"], zaman=5)
    l = [s.split(":") for s in c.splitlines() if s.endswith("wireless")]
    l.sort(key=lambda p: -int(p[0] or 0))
    sonuc = []
    for p in l:
        k, ad = calistir(["nmcli", "-e", "no", "-g", "802-11-wireless.ssid", "connection", "show", "uuid", p[1]], zaman=5)
        if k == 0 and ad.strip("\n"):
            sonuc.append((ad.strip("\n"), p[1]))
    return sonuc


def wifi_baglan(ad, parola):
    """Ağa bağlanır: (kod, ileti). Parola verilmediyse kayıtlı ağ açılır. Parola verildiyse eski kayıtlar ancak yeni
    bağlantı kurulunca silinir: `nmcli device wifi connect` eksik bir kaydı kullanıp "key-mgmt: property is missing" diyordu."""
    eski = [u for a, u in wifi_kayitlari() if a == ad]
    if not parola:
        if eski:
            return calistir(["nmcli", "--wait", "40", "connection", "up", "uuid", eski[0]], zaman=45)
        return calistir(["nmcli", "device", "wifi", "connect", ad], zaman=45)
    _k, c = calistir(["nmcli", "-t", "-f", "SECURITY,SSID", "device", "wifi", "list", "--rescan", "no"], zaman=10)
    guv = [g for g, s in (x.partition(":")[::2] for x in c.splitlines()) if s.replace("\\:", ":").replace("\\\\", "\\") == ad]
    yalniz_wpa3 = bool(guv) and all("WPA3" in g and "WPA2" not in g for g in guv)
    yeni = str(uuid.uuid4())
    k, c = calistir(["nmcli", "connection", "add", "type", "wifi", "ifname", "*", "con-name", ad, "ssid", ad,
                     "connection.uuid", yeni, "wifi-sec.key-mgmt", "sae" if yalniz_wpa3 else "wpa-psk", "wifi-sec.psk", parola], zaman=15)
    if k == 0:
        k, c = calistir(["nmcli", "--wait", "40", "connection", "up", "uuid", yeni], zaman=45)
        # Bağlanamayan (yanlış parolalı) yeni kayıt ya da artık gereksiz eski kayıtlar kalmasın
        sil = eski if k == 0 else [yeni]
        if sil:
            calistir(["nmcli", "connection", "delete", "uuid", *sil], zaman=10)
    if k != 0:
        m = c.lower()
        if "secrets were required" in m or "psk: property is invalid" in m or "802-1x" in m:
            c = "Parola yanlış. Kontrol edip yeniden deneyin."
        elif "no suitable device" in m or "not be found" in m or "no network with ssid" in m:
            c = "Ağ bulunamadı. Modeme yaklaşıp yeniden deneyin."
    return k, c


class _Kopru(QObject):
    sinyal = Signal(object, object)

    def __init__(self):
        super().__init__()
        self.sinyal.connect(lambda geri, deger: geri(deger))


_kopru = None


def arka(is_, geri=None):
    """is_() arka planda çalışır; sonucu geri(sonuc) ile ana iş parçacığında döner."""
    def calis():
        try:
            v = is_()
        except Exception as e:  # arka plan işi kabuğu düşürmemeli
            print("angora: arka plan hatası:", repr(e))
            v = None
        if geri:
            try:   # uygulama kapanırken köprü silinmiş olabilir ("_Kopru already deleted"): sonuç sessizce atlanır
                _kopru.sinyal.emit(geri, v)
            except RuntimeError:
                pass
    threading.Thread(target=calis, daemon=True).start()


ELECTRON_MODUL = "angora-electron"


def cocuk_ortami():
    env = dict(os.environ)
    for k in ("QT_WAYLAND_SHELL_INTEGRATION", "QML_XHR_ALLOW_FILE_READ", "QT_QUICK_CONTROLS_STYLE",
              "QML2_IMPORT_PATH", "QML_IMPORT_PATH"):
        env.pop(k, None)
    # Başka kaynaklı Qt uygulamaları AngoraOS penceresiyle açılsın (angora-uygulama-uyum): renk şeması ve Breeze
    # stili KDE platform temasından (kdeglobals); mobilde (phoc çerçeve çizmez) başlık çubuğu bizim Qt Wayland
    # çerçevemiz (trafik ışıkları; tablet kipinde ekranı kaplayan pencerede gizli). Kendi uygulamalarımız
    # (calistir.py) kendi çerçevelerini çizer ve bu değişkenleri kendileri için geri alır.
    env.pop("QT_WAYLAND_DISABLE_WINDOWDECORATION", None)
    if env.get("ANGORA_MOBIL") == "1":
        # GTK 4: GPU çizicisi bu sürücülerde boş pencere çiziyor (mobil-ici de verir; eski oturumlar için burada da)
        env.setdefault("GSK_RENDERER", "cairo")
        if glob.glob("/usr/lib/*/qt6/plugins/platformthemes/KDEPlasmaPlatformTheme6.so"):
            env.setdefault("QT_QPA_PLATFORMTHEME", "kde")
        if glob.glob("/usr/lib/*/qt6/plugins/wayland-decoration-client/libangora.so"):
            env["QT_WAYLAND_DECORATION"] = "angora"
    # Electron pencere düğmeleri (desktop/electron): oturum betiği de verir; güncellemeden sonra oturum yeniden
    # açılmadan da geçerli olsun diye burada eksikse eklenir
    moduller = [m for m in env.get("GTK_MODULES", "").split(":") if m]
    if ELECTRON_MODUL not in moduller and glob.glob(f"/usr/lib/*/gtk-3.0/modules/lib{ELECTRON_MODUL}.so"):
        env["GTK_MODULES"] = ":".join(moduller + [ELECTRON_MODUL])
    env.update(oyun_ortami())
    return env


OYUN_ORTAMI = {"MANGOHUD", "MANGOHUD_CONFIGFILE", "ENABLE_VKBASALT", "VKBASALT_CONFIG_FILE"}


def oyun_ortami(yol=None):
    """Ekran Kartı uygulamasının (angora-grafik) oyun ayarları: FPS sınırı, gösterge, keskinleştirme. Her açılışta
    yeniden okunur; yalnız bilinen değişkenler alınır."""
    yol = yol or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "angora", "oyun-ortami.conf")
    try:
        with open(yol, encoding="utf-8") as f:
            ciftler = [s.strip().split("=", 1) for s in f if "=" in s]
    except (OSError, UnicodeDecodeError):
        return {}
    return {k: v for k, v in ciftler if k in OYUN_ORTAMI}


def _pactl_mi():
    """Ses PulseAudio'da (Droidian): wpctl yok, pactl var."""
    return shutil.which("wpctl") is None and shutil.which("pactl") is not None


# Chromium ailesi tarayıcılar (masaüstü kimliğinden): pencere görünümü angora-uygulama-uyum ile uydurulur
TARAYICI = re.compile(r"chrome|chromium|microsoft.?edge|brave|vivaldi|opera", re.I)
UYUM = "/usr/lib/angora/angora-uygulama-uyum"


def baslat_arka(komut):
    import subprocess
    try:
        subprocess.Popen(komut, start_new_session=True, env=cocuk_ortami(),
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True
    except OSError as e:
        print("angora: başlatılamadı", komut, e)
        return False


def yetkili(komut):
    """Kök yetkisiyle çalıştırma öneki: canlı oturumda sudo, kurulu sistemde pkexec (parola sorar)."""
    if calistir(["sudo", "-n", "true"])[0] == 0:
        return ["sudo", "-n"] + komut
    return ["pkexec"] + komut


# ── Simge sağlayıcı: image://simge/<ad veya yol>[?plaka][&koyu] ──
# "koyu" adresin parçasıdır (Tema.simgeAdresi ekler): QML önbelleği açık ve koyu sürümü ayrı tutar, tema değişince
# açık pencereler de simgeyi yeniden ister. Kendi simgelerimizin koyusu çizilidir; öbür uygulamaların plakası koyulaşır.
class SimgeSaglayici(QQuickImageProvider):
    def __init__(self):
        super().__init__(QQuickImageProvider.Image)

    def requestImage(self, kimlik, boyut, istenen):
        en = istenen.width() if istenen.width() > 0 else 128
        boy = istenen.height() if istenen.height() > 0 else en
        from urllib.parse import unquote
        ham = unquote(kimlik)
        ad, _, ek = ham.partition("?")
        secenek = ek.split("&")
        plaka, koyu = "plaka" in secenek, "koyu" in secenek
        adlar = [a for a in ad.split("|") if a] or ["application-x-executable"]
        if plaka and not any(a.startswith(("angora", "/usr/share/angora")) for a in adlar):
            # plaka boyunda iste: kare simge plakayı doldurur, değilse plakaya küçültülür (plakaya_oturt)
            g = self._ham(adlar, int(en * PLAKA_ORAN), int(boy * PLAKA_ORAN), koyu)
            return plakaya_oturt(g, en, koyu)
        return self._ham(adlar, en, boy, koyu)

    def _ham(self, adlar, en, boy, koyu=False):
        simge = QIcon()
        for a in adlar:
            if a.startswith("/") or (len(a) > 2 and a[1] == ":" and a[2] in "/\\"):  # Windows yolu (geliştirme)
                okuyucu = QImageReader(a)
                okuyucu.setAutoTransform(True)
                if okuyucu.canRead():
                    asil = okuyucu.size()
                    if asil.isValid() and asil.width() > 0:
                        okuyucu.setScaledSize(asil.scaled(QSize(en, boy), Qt.KeepAspectRatio))
                    g = okuyucu.read()
                    if not g.isNull():
                        return g
                continue
            dosya = yollar.koyu_simge(a) if koyu else ""
            if dosya:
                okuyucu = QImageReader(dosya)
                okuyucu.setScaledSize(QSize(en, boy))
                g = okuyucu.read()
                if not g.isNull():
                    return g
            simge = QIcon.fromTheme(a)
            if simge.isNull():
                simge = QIcon.fromTheme(a.lower())
            if not simge.isNull():
                break
        if simge.isNull():
            for y in filter(None, map(yollar.yeni_simge, adlar)):    # bu oturumda kurulan uygulama
                okuyucu = QImageReader(y)
                okuyucu.setScaledSize(QSize(en, boy))
                g = okuyucu.read()
                if not g.isNull():
                    return g
            return self._genel(adlar, en, boy, koyu)
        # dpr 1 ile iste: ölçekli ekranda dpr'li görüntü plakada küçük ve köşede kalıyordu
        g = simge.pixmap(QSize(en, boy), 1.0).toImage()
        g.setDevicePixelRatio(1.0)
        return g

    @staticmethod
    def _genel(adlar, en, boy, koyu=False):
        """Hiçbir ad çözülemedi (ör. Windows ön izlemesi, simge teması yok): depoyla gelen genel simge."""
        def tur(a):
            a = a.rsplit("/", 1)[-1].lower()
            if a.startswith(("folder", "user-", "inode-directory", "inode-")):
                return yollar.GENEL_KLASOR
            if a.startswith(("text-", "image-", "audio-", "video-", "x-office", "package-", "font-", "model-")) or \
                    (a.startswith("application-") and a != "application-x-executable"):
                return yollar.GENEL_DOSYA
            return None
        ad = next((t for t in map(tur, adlar) if t), yollar.GENEL_UYGULAMA_KOYU if koyu else yollar.GENEL_UYGULAMA)
        okuyucu = QImageReader(yollar.yol(ad))
        okuyucu.setScaledSize(QSize(en, boy))
        g = okuyucu.read()
        return g if not g.isNull() else QImage(en, boy, QImage.Format_ARGB32_Premultiplied)


def baskin_renk(g):
    """Simgenin opak piksellerinden en doygun ağırlıklı ortalama rengi."""
    kucuk = g.scaled(24, 24, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    r = gr = b = t = 0.0
    for y in range(kucuk.height()):
        for x in range(kucuk.width()):
            c = kucuk.pixelColor(x, y)
            if c.alpha() < 160:
                continue
            w = 0.15 + c.hsvSaturationF() * c.valueF()
            r += c.redF() * w; gr += c.greenF() * w; b += c.blueF() * w; t += w
    if t == 0:
        return QColor("#8E8E93")
    return QColor.fromRgbF(r / t, gr / t, b / t)


PLAKA_ORAN = 824 / 1024     # macOS simge ızgarası: 1024'lük tuvalde 824'lük içerik (angora-* SVG'leriyle aynı)


def squircle(x0, y0, en, n=5.0, adim=96):
    """Sürekli eğrilikli yuvarlak kare (süperelips): simgeler/uret.py'deki biçimin aynısı."""
    import math
    a = en / 2
    cx, cy = x0 + a, y0 + a
    yol = QPainterPath()
    for i in range(adim):
        t = 2 * math.pi * i / adim
        c, s = math.cos(t), math.sin(t)
        x = cx + a * math.copysign(abs(c) ** (2 / n), c)
        y = cy + a * math.copysign(abs(s) ** (2 / n), s)
        if i == 0:
            yol.moveTo(x, y)
        else:
            yol.lineTo(x, y)
    yol.closeSubpath()
    return yol


def _kare_simge(g):
    """Simge kendisi zaten dolu bir kare/yuvarlak kare mi? (opak alanın sınır kutusu kareye yakın ve
    kutunun ≥ %88'i dolu). Öyleyse plakaya küçültülmez, squircle'a kırpılıp plakanın yerine geçer."""
    k = g.scaled(32, 32, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    xs, ys, opak = [], [], 0
    for y in range(32):
        for x in range(32):
            if k.pixelColor(x, y).alpha() > 200:
                xs.append(x); ys.append(y); opak += 1
    if not xs:
        return None
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    w, h = x1 - x0 + 1, y1 - y0 + 1
    if w < 22 or h < 22 or abs(w - h) > 2 or opak / (w * h) < 0.88:
        return None
    o = g.width() / 32
    return QRectF(x0 * o, y0 * o, w * o, h * o)


KOMUR = ("#3B3B41", "#141417")          # simgeler/uret.py'deki koyu zeminin aynısı
KOMUR_ACIK = ("#6A6A72", "#3C3C42")     # rengi koyu olan simgeler kömürde kaybolmasın diye


def _isik(c):
    return 0.299 * c.redF() + 0.587 * c.greenF() + 0.114 * c.blueF()


def _acik_zeminli(g, kutu):
    """Dolu kare simgenin zemini beyaza yakın ve renksiz mi? (kenarın hemen içindeki noktalardan)"""
    acik = toplam = 0
    for i in range(3, 14):
        for u, v in ((i / 16, .08), (i / 16, .92), (.08, i / 16), (.92, i / 16)):
            c = g.pixelColor(min(g.width() - 1, int(kutu.x() + kutu.width() * u)),
                             min(g.height() - 1, int(kutu.y() + kutu.height() * v)))
            if c.alpha() > 200:
                toplam += 1
                acik += c.valueF() > 0.82 and c.hsvSaturationF() < 0.14
    return toplam > 0 and acik / toplam >= 0.6


def _koyuluk(g):
    """Opak piksellerin ne kadarı koyu (kömür zeminde seçilmeyecek kadar) ve ne kadarı renksiz: (0..1, 0..1)"""
    k = g.scaled(24, 24, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    n = koyu = notr = 0
    for y in range(24):
        for x in range(24):
            c = k.pixelColor(x, y)
            if c.alpha() < 140:
                continue
            n += 1
            koyu += _isik(c) < 0.36
            notr += c.hsvSaturationF() < 0.25 or c.valueF() < 0.16
    return (koyu / n, notr / n) if n else (0.0, 0.0)


def _aciklik_cevir(g, taban=0.0):
    """Açıklığı ters çevirir, renk tonuna dokunmaz: beyaz siyaha, siyah beyaza döner; mavi mavi kalır.
    taban: siyahın en az ne kadar açık çizileceği (beyaz zemin kömür tonunda kalsın diye)."""
    g = g.convertToFormat(QImage.Format_RGBA8888)
    v = bytearray(g.constBits())
    en, boy, satir = g.width(), g.height(), g.bytesPerLine()
    alt = int(taban * 255)
    kat = (255 - alt) / 255
    for y in range(boy):
        i = y * satir
        for i in range(i, i + en * 4, 4):
            if v[i + 3]:
                a, b, c = v[i], v[i + 1], v[i + 2]
                fark = 255 - max(a, b, c) - min(a, b, c)
                v[i] = alt + int((a + fark) * kat)
                v[i + 1] = alt + int((b + fark) * kat)
                v[i + 2] = alt + int((c + fark) * kat)
    return QImage(bytes(v), en, boy, satir, QImage.Format_RGBA8888).copy()


def plakaya_oturt(simge, boyut, koyu=False):
    """Angora plakası (macOS'taki gibi): simgesi kare olmayan üçüncü taraf uygulamalar açık gri bir squircle
    zemine oturur; simgesi zaten dolu kare olanlar ise squircle'a kırpılır. İkisi de angora-* simgeleriyle
    aynı ölçü (824/1024), aynı biçim ve aynı yumuşak alt gölgeyle: Dock'ta her simge tek aileden görünür.
    koyu: plaka kömür rengidir; zemini beyaz olan kare simgeler koyulaşır, siyah simgeler açılır."""
    simge.setDevicePixelRatio(1.0)
    tuval = QImage(boyut, boyut, QImage.Format_ARGB32_Premultiplied)
    tuval.fill(Qt.transparent)
    p = QPainter(tuval)
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    ic = boyut * PLAKA_ORAN
    x0 = (boyut - ic) / 2
    yol = squircle(x0, x0, ic)
    # yumuşak alt gölge: aşağı kayan, giderek soluklaşan katmanlar
    for i, a in ((4, 10), (3, 14), (2, 20), (1, 26)):
        p.fillPath(squircle(x0 - i * 0.35, x0 + boyut * 0.008 * i, ic + i * 0.7), QColor(0, 0, 0, a))
    kutu = _kare_simge(simge)
    if kutu is not None:
        if koyu and _acik_zeminli(simge, kutu):
            simge = _aciklik_cevir(simge, 0.12)
        p.save()
        p.setClipPath(yol)
        # kenarlarındaki yuvarlaklık squircle dışında kalsın diye kutu %3 taşırılır
        t = ic * 0.03
        p.drawImage(QRectF(x0 - t, x0 - t, ic + 2 * t, ic + 2 * t), simge, kutu)
        p.restore()
        p.setPen(QPen(QColor(255, 255, 255, 30) if koyu else QColor(0, 0, 0, 22), max(1.0, boyut / 256)))
        p.drawPath(yol)
        p.end()
        return tuval
    deg = QLinearGradient(0, x0, 0, x0 + ic)
    if koyu:
        kara, notr = _koyuluk(simge)
        zemin = KOMUR
        if kara > 0.6 and notr > 0.8:
            simge = _aciklik_cevir(simge)
        elif kara > 0.45:
            zemin = KOMUR_ACIK
        deg.setColorAt(0, QColor(zemin[0]))
        deg.setColorAt(1, QColor(zemin[1]))
    else:
        renk = baskin_renk(simge)
        h, s = max(renk.hsvHueF(), 0), min(renk.hsvSaturationF(), 1)
        deg.setColorAt(0, QColor.fromHsvF(h, s * 0.05, 1.0))     # macOS gibi nötr açık gri; simgenin renginden çok hafif ton
        deg.setColorAt(1, QColor.fromHsvF(h, s * 0.10, 0.90))
    p.fillPath(yol, deg)
    p.setPen(QPen(QColor(255, 255, 255, 34) if koyu else QColor(0, 0, 0, 26), max(1.0, boyut / 256)))
    p.drawPath(yol)
    hedef = boyut * 0.64
    olcek = min(hedef / max(1, simge.width()), hedef / max(1, simge.height()))
    w, h2 = simge.width() * olcek, simge.height() * olcek
    p.drawImage(QRectF((boyut - w) / 2, (boyut - h2) / 2, w, h2), simge)
    p.end()
    return tuval


# ── Ekranlar: kscreen-doctor -j → Ayarlar / kabuk için sade liste ──
_DONDURME = {1: 0, 2: 90, 4: 180, 8: 270}


def _ekran_ayna_durumu():
    """angora-ekran-ayna --durum: { hedef ekran: kaynak ekran } (yardımcı yoksa boş)."""
    if not shutil.which("angora-ekran-ayna"):
        return {}
    k, c = calistir(["angora-ekran-ayna", "--durum"], zaman=8)
    try:
        return json.loads(c) if k == 0 else {}
    except ValueError:
        return {}


def _ekranlari_oku():
    k, c = calistir(["kscreen-doctor", "-j"], zaman=8)
    try:
        j = json.loads(c)
    except ValueError:
        return []
    ayna = _ekran_ayna_durumu()
    liste = []
    for o in j.get("outputs", []):
        if not o.get("connected"):
            continue
        cozunurlukler = {}
        for m in o.get("modes", []):
            s = m.get("size") or {}
            anahtar = f'{s.get("width", 0)}x{s.get("height", 0)}'
            c_ = cozunurlukler.setdefault(anahtar, {"ad": anahtar, "en": s.get("width", 0), "boy": s.get("height", 0),
                                                    "hizlar": []})
            hz = round(float(m.get("refreshRate", 0)), 2)
            # Aynı hızın kopyaları (ör. 59.94 / 60.00 ayrı tutulur, aynı değer bir kez)
            if not any(abs(h["hz"] - hz) < 0.01 for h in c_["hizlar"]):
                c_["hizlar"].append({"id": str(m.get("id")), "hz": hz})
        cl = sorted(cozunurlukler.values(), key=lambda x: -(x["en"] * x["boy"]))
        for c_ in cl:
            c_["hizlar"].sort(key=lambda h: -h["hz"])
        gecerli = next((m for m in o.get("modes", []) if str(m.get("id")) == str(o.get("currentModeId"))), None)
        tercih = next((m for m in o.get("modes", []) if str(m.get("id")) in [str(x) for x in o.get("preferredModes", [])]), None)
        boyut = (gecerli or {}).get("size") or o.get("size") or {}
        olcek = float(o.get("scale", 1) or 1)
        dondurme = _DONDURME.get(o.get("rotation", 1), 0)
        en, boy = boyut.get("width", 0), boyut.get("height", 0)
        if dondurme in (90, 270):
            en, boy = boy, en
        ad = o.get("name", "")
        tur = str(o.get("type", ""))
        dahili = tur in ("Panel", "7") or ad.startswith(("eDP", "LVDS", "DSI"))
        liste.append({
            "id": o.get("id"), "ad": ad, "dahili": dahili,
            "cozunurlukler": cl,
            "gecerli": f'{(gecerli or {}).get("size", {}).get("width", 0)}x{(gecerli or {}).get("size", {}).get("height", 0)}' if gecerli else "",
            "gecerliId": str(o.get("currentModeId", "")),
            "hz": round(float((gecerli or {}).get("refreshRate", 0)), 2),
            "tercih": f'{tercih["size"]["width"]}x{tercih["size"]["height"]}' if tercih else "",
            "olcek": round(olcek, 2), "dondurme": dondurme,
            "etkin": bool(o.get("enabled", True)),
            "birincil": o.get("priority", 0) == 1 or bool(o.get("primary", False)),
            "x": (o.get("pos") or {}).get("x", 0), "y": (o.get("pos") or {}).get("y", 0),
            # mantıksal boyut (ölçek ve döndürme sonrası; yerleşim çizimi için)
            "genislik": round(en / olcek) if olcek else en, "yukseklik": round(boy / olcek) if olcek else boy,
            "mm": [(o.get("sizeMM") or {}).get("width", 0), (o.get("sizeMM") or {}).get("height", 0)],
            "ayna": ayna.get(ad, ""),
        })
    liste.sort(key=lambda e: (not e["birincil"], e["x"], e["y"]))
    return liste


# ── D-Bus: KWin betiği ve kısayollar buraya seslenir ─────────────
@ClassInfo({"D-Bus Interface": "org.kde.osdService"})
class KwinGosterge(QObject):
    """KWin, dokunmatik yüzey tuşuna basılınca yüzeyi kendisi açıp kapatır ve göstergeyi Plasma'dan ister
    (org.kde.plasmashell, /org/kde/osdService). O adı kabuk alır, göstergeyi kendisi çizer."""
    dokunmatik = Signal(bool)

    @Slot(bool)
    def touchpadEnabledChanged(self, acik):
        self.dokunmatik.emit(acik)


@ClassInfo({"D-Bus Interface": DBUS_ADI})
class KabukDbus(QObject):
    pencerelerGeldi = Signal(str)
    istek = Signal(str)

    @Slot(str)
    def Guncelle(self, veri):
        self.pencerelerGeldi.emit(veri)

    @Slot()
    def Launchpad(self):
        self.istek.emit("launchpad")

    @Slot()
    def Spotlight(self):
        self.istek.emit("spotlight")

    @Slot(str)
    def Ac(self, ne):
        self.istek.emit(ne)

    # Angora uygulamaları (Pencere.qml menuler) menülerini bildirir: kimlik = masaüstü kimliği (angora-dosyalar),
    # veri = [{baslik, ogeler: [{yazi, kisayol, devre, tik, ayrac}]}] JSON. Boş liste menüleri kaldırır.
    uygulamaMenusu = Signal(str, str)

    @Slot(str, str)
    def Menu(self, kimlik, veri):
        self.uygulamaMenusu.emit(kimlik, veri)

    # angora-bildirim (org.freedesktop.Notifications) buraya iletir; tüm değerler metin
    disBildirim = Signal("QVariantMap")
    disBildirimKapat = Signal(str)

    @Slot(str, str, str, str, str, str, str)
    def Bildirim(self, nid, uygulama, simge, baslik, govde, eylemler, sure):
        try:
            liste = json.loads(eylemler) if eylemler else []
        except ValueError:
            liste = []
        sessiz = any(e.get("anahtar") == "__sessiz" for e in liste if isinstance(e, dict))
        liste = [e for e in liste if not (isinstance(e, dict) and e.get("anahtar") == "__sessiz")]
        self.disBildirim.emit({"nid": nid, "uygulama": uygulama, "simge": simge, "baslik": baslik, "sessiz": sessiz,
                               "govde": govde, "eylemler": liste, "sure": int(sure) if sure.lstrip("-").isdigit() else -1})

    @Slot(str)
    def BildirimKapat(self, nid):
        self.disBildirimKapat.emit(nid)


KWIN_BETIGI = r"""
function ozet(w) {
  return { id: w.internalId.toString(), sinif: String(w.resourceClass || ""), ad: String(w.caption || ""),
           masaustu: String(w.desktopFileName || ""), pid: w.pid, kucuk: w.minimized,
           etkin: workspace.activeWindow === w, tam: w.fullScreen, ekran: w.output ? String(w.output.name) : "",
           dikkat: !!w.demandsAttention };
}
function kabukAc(ne) { callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", ne); }
// Kısayolun basıldığı ekran (etkin ekran) önce bildirilir: panel / Spotlight / Launchpad orada açılır
function ekranBildir() {
  var o = workspace.activeScreen;
  if (o) callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekran:" + String(o.name));
}
// haric: kapanmakta olan pencere (windowRemoved) — listede kalsa bile Dock'ta "açık" görünmesin.
// Yalnız gerçekten ekranda olan uygulama pencereleri sayılır: görev çubuğunu atlayan, özel, gizlenmiş
// (istemcinin geri çektiği, ör. tepsiye inen) ve silinmiş pencereler dışarıda; küçültülmüş pencereler içeride.
function gonder(haric) {
  var l = [], h = workspace.windowList();
  for (var i = 0; i < h.length; i++) {
    var w = h[i];
    if (w === haric || w.deleted === true) continue;
    if (!w.normalWindow || w.skipTaskbar || w.specialWindow) continue;
    if (w.hidden === true && !w.minimized) continue;
    l.push(ozet(w));
  }
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Guncelle", JSON.stringify(l));
}
function tazele() { gonder(null); }
function bagla(w) {
  w.captionChanged.connect(tazele);
  w.minimizedChanged.connect(tazele);
  w.fullScreenChanged.connect(tazele);
  if (w.skipTaskbarChanged) w.skipTaskbarChanged.connect(tazele);
  if (w.hiddenChanged) w.hiddenChanged.connect(tazele);
  if (w.outputChanged) w.outputChanged.connect(tazele);
  if (w.demandsAttentionChanged) w.demandsAttentionChanged.connect(tazele);   // Dock'ta sıçrama
}
var h0 = workspace.windowList();
for (var i = 0; i < h0.length; i++) bagla(h0[i]);
workspace.windowAdded.connect(function (w) { bagla(w); tazele(); });
workspace.windowRemoved.connect(function (w) { gonder(w); });
workspace.windowActivated.connect(tazele);
registerShortcut("Angora Spotlight", "Angora: Spotlight", "Meta+Space", function () {
  ekranBildir();
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Spotlight");
});
registerShortcut("Angora Launchpad", "Angora: Uygulamalar", "Meta+A", function () {
  ekranBildir();
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Launchpad");
});
registerShortcut("Angora Kilit", "Angora: Ekranı kilitle", "Meta+L", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "kilit");
});
registerShortcut("Angora Dikte", "Angora: Dikte", "Meta+D", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "dikte");
});
registerShortcut("Angora Ekran Goruntusu", "Angora: Ekran görüntüsü", "Print", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekrangoruntusu");
});
registerShortcut("Angora Ekran Resmi Tam", "Angora: Ekran resmi (tam ekran)", "Meta+Shift+3", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekrangoruntusu");
});
registerShortcut("Angora Ekran Resmi Bolge", "Angora: Ekran resmi (bölge seç)", "Meta+Shift+4", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekranbolge");
});
registerShortcut("Angora Ekran Resmi Pencere", "Angora: Ekran resmi araç çubuğu (Cmd+Shift+5)", "Meta+Shift+5", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekranbolge");
});
registerShortcut("Angora Ekran Alintisi", "Angora: Ekran alıntısı (alan seç)", "Meta+Shift+S", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekranbolge");
});
registerShortcut("Angora Ekran Kaydi", "Angora: Ekran kaydı (başlat / durdur)", "Meta+Shift+R", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekranvideo");
});
registerShortcut("Angora Ekran Etkin Pencere", "Angora: Etkin pencerenin görüntüsü", "Meta+Print", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "ekranpencere");
});
registerShortcut("Angora Kalem", "Angora: Kalem (ekranın üstüne çiz; gizle / göster)", "Meta+Shift+P", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "kalem");
});
registerShortcut("Angora Emoji", "Angora: Emoji ve Simgeler", "Ctrl+Meta+Space", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "emoji");
});
registerShortcut("Angora Emoji 2", "Angora: Emoji ve Simgeler (Windows kısayolu)", "Meta+.", function () {
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "emoji");
});
registerShortcut("Angora Denetim", "Angora: Denetim Merkezi", "Meta+C", function () {
  ekranBildir();
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "denetim");
});
registerShortcut("Angora Bildirim Merkezi", "Angora: Bildirim Merkezi ve widget'lar", "Meta+N", function () {
  ekranBildir();
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "merkez");
});
// Meta+W macOS'taki gibi pencereyi kapatır (KWin "Window Close"); Bugün iki parmakla sol kenardan ya da Meta+Shift+W
registerShortcut("Angora Bugun", "Angora: Bugün (soldaki widget'lar)", "Meta+Shift+W", function () {
  ekranBildir();
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "bugun");
});
// macOS karşılıkları (Meta = Cmd)
registerShortcut("Angora Uygulamadan Cik", "Angora: Uygulamadan çık (Cmd+Q)", "Meta+Q", function () {
  var w = workspace.activeWindow;
  if (w && w.normalWindow) kabukAc("cik:" + w.internalId.toString());
});
registerShortcut("Angora Uygulamayi Gizle", "Angora: Uygulamayı gizle (Cmd+H)", "Meta+H", function () {
  var w = workspace.activeWindow;
  if (w && w.normalWindow) kabukAc("gizle:" + w.internalId.toString());
});
registerShortcut("Angora Zorla Cik", "Angora: Uygulamalardan çıkmaya zorla (Cmd+Option+Esc)", "Meta+Alt+Esc", function () {
  ekranBildir(); kabukAc("zorla");
});
registerShortcut("Angora Kilit Mac", "Angora: Ekranı kilitle (Ctrl+Cmd+Q)", "Meta+Ctrl+Q", function () { kabukAc("kilit"); });
registerShortcut("Angora Ayarlar", "Angora: Ayarlar (Cmd+,)", "Meta+,", function () { kabukAc("ayarlar"); });
registerShortcut("Angora Bildirim Durumu", "Angora: Rahatsız Etme aç / kapat", "Meta+Shift+D", function () { kabukAc("odak"); });
// Klavyedeki ses / parlaklık / medya tuşları: kabuk işi yapar ve ekranda gösterge çıkarır
[["Ses Artir", "Volume Up", "ses+"], ["Ses Azalt", "Volume Down", "ses-"], ["Sessiz", "Volume Mute", "sessiz"],
 ["Ses Artir Ince", "Shift+Alt+Volume Up", "ses+i"], ["Ses Azalt Ince", "Shift+Alt+Volume Down", "ses-i"],
 ["Mikrofon", "Microphone Mute", "mik"],
 ["Parlaklik Artir", "Monitor Brightness Up", "parlak+"], ["Parlaklik Azalt", "Monitor Brightness Down", "parlak-"],
 ["Parlaklik Artir Ince", "Shift+Alt+Monitor Brightness Up", "parlak+i"], ["Parlaklik Azalt Ince", "Shift+Alt+Monitor Brightness Down", "parlak-i"],
 ["Klavye Isigi Artir", "Keyboard Brightness Up", "klavye+"], ["Klavye Isigi Azalt", "Keyboard Brightness Down", "klavye-"],
 ["Klavye Isigi", "Keyboard Light On/Off", "klavye="],
 ["Oynat", "Media Play", "oynat"], ["Oynat Duraklat", "Toggle Media Play/Pause", "oynat"],
 ["Sonraki", "Media Next", "sonraki"], ["Onceki", "Media Previous", "onceki"], ["Durdur", "Media Stop", "dur"]
].forEach(function (t) {
  registerShortcut("Angora " + t[0], "Angora: " + t[0], t[1], function () {
    ekranBildir();
    callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "tus:" + t[2]);
  });
});
// Üreticinin performans / uygulama tuşu (NitroSense, Armoury Crate, Omen, MSI Center…): Performans uygulaması.
// Çekirdek KEY_PROG1..4 → "Launch (1..4)", KEY_CONFIG → "Tools". Hangi kodun bu bilgisayarda performans tuşu
// olduğuna kabuk karar verir (angora/performans_donanim.py: tus_bizim_mi); uygulama öndeyse sıradaki mod.
[["Launch (1)", "prog1"], ["Launch (2)", "prog2"], ["Launch (3)", "prog3"], ["Launch (4)", "prog4"], ["Tools", "config"]
].forEach(function (t) {
  registerShortcut("Angora Performans " + t[1], "Angora: Performans tuşu (" + t[1] + ")", t[0], function () {
    var w = workspace.activeWindow;
    var on = w && String(w.desktopFileName || "") === "angora-performans" ? "1" : "0";
    callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac", "performans-tus:" + t[1] + ":" + on);
  });
});
gonder();
"""

# Yeşil düğmeye uzun süre gelinince (Angora pencere çerçevesi Kabuk.Ac("dose-menu") der): imlecin altındaki pencere
# ve ekran içi konumu kabuğa bildirilir, kabuk döşeme menüsünü düğmenin altında açar.
DOSE_BETIGI = r"""
var y = workspace.stackingOrder, c = workspace.cursorPos, b = null;
for (var i = y.length - 1; i >= 0 && !b; i--) {
  var w = y[i], g = w.frameGeometry;
  if (w.normalWindow && !w.minimized && c.x >= g.x && c.x < g.x + g.width && c.y >= g.y && c.y < g.y + g.height) b = w;
}
if (!b) b = workspace.activeWindow;
if (b) {
  var o = b.output, f = b.frameGeometry;
  callDBus("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Ac",
           "dose-menu:" + b.internalId.toString() + ":" + Math.round(f.x - (o ? o.geometry.x : 0)) + ":" +
           Math.round(f.y - (o ? o.geometry.y : 0)) + ":" + (b.fullScreen ? 1 : 0) + ":" + (o ? String(o.name) : ""));
}
"""

PENCERE_ISLEMI = """
var h = workspace.windowList();
for (var i = 0; i < h.length; i++) {
  var w = h[i];
  if (%s) { %s }
}
"""

# Uygulamanın ekrandaki pencereleri kendi aralarındaki sırayı bozmadan öne alınır, en son hedef pencere etkinleşir
ONE_GETIR_BETIGI = """
var acik = %s, hedef = %s, y = workspace.stackingOrder, l = [], h = null;
for (var i = 0; i < y.length; i++) {
  var k = y[i].internalId.toString();
  if (k === hedef) h = y[i];
  else if (acik.indexOf(k) >= 0) l.push(y[i]);
}
for (var j = 0; j < l.length; j++) workspace.raiseWindow(l[j]);
if (h) { h.minimized = false; workspace.activeWindow = h; }
"""


# ── Ayar uygulayıcıları: her biri ayarı sisteme gerçekten yansıtır ──
def _kde_renk(koyu):
    """Qt/KDE uygulamaları ve pencere çerçevesi koyu/açık temaya uysun (kdeglobals renk şeması)."""
    import configparser
    ad = "BreezeDark" if koyu else "BreezeLight"
    kaynak = configparser.RawConfigParser(strict=False, interpolation=None)
    kaynak.optionxform = str
    try:
        kaynak.read(f"/usr/share/color-schemes/{ad}.colors", encoding="utf-8")
    except configparser.Error:
        return
    if not kaynak.sections():
        return
    yol = os.path.expanduser("~/.config/kdeglobals")
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(yol, encoding="utf-8")
    except configparser.Error:
        pass
    for bolum in kaynak.sections():
        if bolum == "General":
            continue
        if not c.has_section(bolum):
            c.add_section(bolum)
        for anahtar, deger in kaynak.items(bolum):
            c.set(bolum, anahtar, deger)
    for bolum, anahtar, deger in (("General", "ColorScheme", ad),
                                  ("Icons", "Theme", "Papirus-Dark" if koyu else "Papirus")):
        if not c.has_section(bolum):
            c.add_section(bolum)
        c.set(bolum, anahtar, deger)
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol, "w", encoding="utf-8") as f:
        c.write(f, space_around_delimiters=False)
    # Açık KDE uygulamaları ve KWin değişikliği hemen alsın
    calistir(["dbus-send", "--session", "--type=signal", "/KGlobalSettings",
              "org.kde.KGlobalSettings.notifyChange", "int32:0", "int32:0"])


def _ini_yaz(dosya, bolum, anahtar, deger):
    import configparser
    yol = os.path.expanduser("~/.config/" + dosya)
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(yol, encoding="utf-8")
    except configparser.Error:
        pass
    if not c.has_section(bolum):
        c.add_section(bolum)
    c.set(bolum, anahtar, str(deger))
    with open(yol, "w", encoding="utf-8") as f:
        c.write(f, space_around_delimiters=False)


def _kwin_yenile():
    calistir(["dbus-send", "--session", "--type=signal", "/KWin", "org.kde.KWin.reloadConfig"])
    calistir(["dbus-send", "--session", "--dest=org.kde.KWin", "--type=method_call", "/KWin", "org.kde.KWin.reconfigure"])


def _mikrofon(acik):
    calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "0" if acik is not False else "1"])


def _imlec(boyut):
    boyut = int(boyut or 24)
    _ini_yaz("kcminputrc", "Mouse", "cursorSize", boyut)
    calistir(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", str(boyut)])
    calistir(["dbus-send", "--session", "--type=signal", "/KGlobalSettings", "org.kde.KGlobalSettings.notifyChange",
              "int32:5", "int32:0"])
    _kwin_yenile()


def _yazi_boyutu(i):
    olcek = [0.9, 1.0, 1.15, 1.3][int(i) if str(i).isdigit() and int(i) < 4 else 1]
    calistir(["gsettings", "set", "org.gnome.desktop.interface", "text-scaling-factor", str(olcek)])


def _cift_tik(i):
    eylem = ["Maximize", "Minimize", "Nothing"][int(i or 0) % 3]
    _ini_yaz("kwinrc", "Windows", "TitlebarDoubleClickCommand", eylem)
    calistir(["gsettings", "set", "org.gnome.desktop.wm.preferences", "action-double-click-titlebar",
              ["toggle-maximize", "minimize", "none"][int(i or 0) % 3]])
    _kwin_yenile()


def _dose(acik):
    _ini_yaz("kwinrc", "Windows", "ElectricBorderMaximize", "true" if acik is not False else "false")
    _ini_yaz("kwinrc", "Windows", "ElectricBorderTiling", "true" if acik is not False else "false")
    _kwin_yenile()


def _kucultme_efekti(i):
    # Hafif kip açıkken küçültme efektleri kapalı kalır; seçim kaydedilir, kip kapanınca geri gelir (angora/hafif.py)
    a = dict(araclar.ayar_oku())
    a["kucultme_efekti"] = i
    for anahtar in ("magiclampEnabled", "squashEnabled", "kwin4_effect_squashEnabled"):
        _ini_yaz("kwinrc", "Plugins", anahtar, hafif.kwin_eklentileri(a)[anahtar])
    _kwin_yenile()


def _hareket_azalt(acik):
    a = dict(araclar.ayar_oku())
    a["hareket_azalt"] = acik
    carpan = hafif.animasyon_carpani(a)           # Hafif kip de animasyonları kapatır
    _ini_yaz("kdeglobals", "KDE", "AnimationDurationFactor", carpan)
    calistir(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", "false" if carpan == "0" else "true"])
    _kwin_yenile()


def _hafif_kip(acik):
    """Hafif kip, kullanıcı parçası (sistem parçası Ayarlar'dan angora-yonetici hafif-kip ile): KWin efektleri ve
    animasyonlar, Baloo. Kabuk ve uygulamalar Tema.hafif ile kendiliğinden uyar."""
    a = dict(araclar.ayar_oku())
    a["hafif_kip"] = acik is True
    for anahtar, deger in hafif.kwin_eklentileri(a).items():
        _ini_yaz("kwinrc", "Plugins", anahtar, deger)
    carpan = hafif.animasyon_carpani(a)
    _ini_yaz("kdeglobals", "KDE", "AnimationDurationFactor", carpan)
    calistir(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", "false" if carpan == "0" else "true"])
    komut, isaret = hafif.baloo_islemi(acik is True, a)
    if komut:
        calistir(komut, zaman=20)
    if isaret != (a.get("hafif_baloo") is True):
        b = araclar.ayar_oku()
        b["hafif_baloo"] = isaret
        araclar.ayar_yaz(b)
    _kwin_yenile()


UYGULAYICILAR = {"mikrofon": _mikrofon, "imlec": _imlec, "yazi_boyutu": _yazi_boyutu, "cift_tik": _cift_tik,
                 "dose": _dose, "kucultme_efekti": _kucultme_efekti, "hareket_azalt": _hareket_azalt,
                 "hafif_kip": _hafif_kip}
# Erişilebilirlik (Büyüteç, renk filtreleri, yapışkan tuşlar, tek kanal ses, altyazı, Sesli Anlatım…): angora/erisim.py
from . import erisim as _erisim  # noqa: E402
UYGULAYICILAR.update({k: f for k, f in _erisim.UYGULAYICILAR.items() if k not in UYGULAYICILAR})


class Sistem(QObject):
    durumDegisti = Signal()
    ayarlarDegisti = Signal()
    uygulamalarDegisti = Signal()
    pencerelerDegisti = Signal()
    istek = Signal(str)
    bildirim = Signal(str, str, str)          # başlık, gövde, simge
    disBildirim = Signal("QVariantMap")       # diğer uygulamalardan (org.freedesktop.Notifications)
    disBildirimKapat = Signal(str)
    wifiListesi = Signal("QVariantList")
    btListesi = Signal("QVariantList")
    ekranListesi = Signal("QVariantList")
    diskListesi = Signal("QVariantList")
    islemBitti = Signal(str, bool, str)       # tür, başarı, ileti
    # tuş göstergesi: tür (ses, parlaklik, klavye, mikrofon, dokunmatik, buyukharf), düzey (-1 = aygıt yok), kapalı
    gosterge = Signal(str, int, bool)
    _buyuk_harf = Signal(bool)

    def __init__(self, kabuk=False):
        super().__init__()
        global _kopru
        if _kopru is None:
            _kopru = _Kopru()
        self._kabuk = kabuk
        self._durum = self._sabit_bilgiler()
        self._ayarlar = araclar.ayar_oku()
        self._uygulamalar = []
        self._pencereler = []
        self._odak_sirasi = []          # pencere kimlikleri, en son kullanılan başta
        self._dbus = None

        self._izci = QFileSystemWatcher(self)
        os.makedirs(araclar.AYAR_DIZINI, exist_ok=True)
        self._izci.addPath(araclar.AYAR_DIZINI)
        self._izci.directoryChanged.connect(self._dizin_degisti)
        for d in araclar.uygulama_dizinleri():
            self._izci.addPath(d)
        self._uyg_zaman = araclar.zamanlayici(self, 800, True)
        self._uyg_zaman.timeout.connect(self._uygulamalari_yukle)
        self._uygulamalari_yukle()

        # Mobilde ağ değişiklikleri olayla gelir (mobil_arka: nmcli monitor), pil yavaş değişir: seyrek yoklama işlemciyi
        # ve arayüzü (her durum değişikliği bağlamaları yeniden hesaplatır) rahat bırakır
        self._sayac = araclar.zamanlayici(self, 10000 if MOBIL else 2500)
        self._sayac.timeout.connect(self._durum_yenile)
        self._sayac.start()
        self._durum_yenile()
        arka(self._gpu_bul, self._durum_ekle)
        # Donanım takılıp çıkarılınca (USB Wi‑Fi/Bluetooth, Ethernet kablosu, pil, fare, ses kartı…) yoklamayı
        # beklemeden hemen tazele: arayüz yalnız var olan donanımı gösterir
        from .donanim_izci import izci
        izci().degisti.connect(self._durum_yenile_hemen)

        if kabuk:
            self._dbus_kur()
            self._bosta = None
            QTimer.singleShot(3000, self._bosta_kur)
            QTimer.singleShot(1500, self._acilista_uygula)
            self._koyu_sayac = araclar.zamanlayici(self, 60000)
            self._koyu_sayac.timeout.connect(self._koyu_otomatik)
            self._koyu_sayac.start()
            QTimer.singleShot(2000, self._koyu_otomatik)
            if not MOBIL:
                QTimer.singleShot(2500, self._hareketleri_kur)
            QTimer.singleShot(4000, lambda: arka(araclar.giris_esitle))
            # Ekran takılıp çıkarılınca ana ekran / yansıtma bilgisi tazelenir
            from PySide6.QtGui import QGuiApplication
            self._ekran_zaman = araclar.zamanlayici(self, 700, True)
            self._ekran_zaman.timeout.connect(self.ekranlariOku)
            uyg = QGuiApplication.instance()
            if uyg is not None:
                uyg.screenAdded.connect(self._ekran_degisti)
                uyg.screenRemoved.connect(self._ekran_degisti)
            QTimer.singleShot(1200, self.ekranlariOku)
            QTimer.singleShot(2000, self._bt_al)      # Bluetooth eşleştirme ajanı (kod soran cihazlar için şart)

    # ── Özellikler ─────────────────────────────────────────────
    def _d(self):
        return self._durum

    durum = Property("QVariantMap", _d, notify=durumDegisti)

    def _widget(self):
        """Widget arka ucu (hava, döviz, sistem, fotoğraflar…); ilk erişimde kurulur."""
        if getattr(self, "_widget_arka", None) is None:
            from .widget_arka import WidgetArka
            self._widget_arka = WidgetArka(self)
        return self._widget_arka

    def _bt_al(self):
        """Bluetooth arka ucu (bt_arka.py): cihazlar, eşleştirme; kabukta eşleştirme ajanı. İlk erişimde kurulur."""
        if getattr(self, "_bt_arka", None) is None:
            from .bt_arka import BtArka
            self._bt_arka = BtArka(kabuk=self._kabuk, parent=self)
            self._bt_arka.islemBitti.connect(lambda _a, ok, m: self.islemBitti.emit("bt", ok, m))
            self._bt_arka.gucDegisti.connect(lambda acik: self._durum_ekle({"btAcik": acik})
                                             if self._durum.get("btAcik") != acik else None)
        return self._bt_arka

    bt = Property(QObject, _bt_al, constant=True)

    widget = Property(QObject, _widget, constant=True)
    ayarlar = Property("QVariantMap", lambda s: s._ayarlar, notify=ayarlarDegisti)
    uygulamalar = Property("QVariantList", lambda s: s._uygulamalar, notify=uygulamalarDegisti)
    pencereler = Property("QVariantList", lambda s: s._pencereler, notify=pencerelerDegisti)

    # ── Ayarların sistemde uygulanması (kabuk) ─────────────────
    def _bosta_kur(self):
        """Ekranı kapat / uyku: swayidle. Uykudan önce ekran kilitlenir."""
        if getattr(self, "_bosta", None):
            self._bosta.terminate()
            self._bosta = None
        if not shutil.which("swayidle"):
            return
        ekran = int(self._ayarlar.get("ekran_kapanma", 600) or 0)
        uyku = int(self._ayarlar.get("uyku", 1800) or 0)
        # Kilit ekranı arka planda açılır: swayidle tek iş parçacıklıdır ve "-w" ile komutun bitmesini bekler. Kilit
        # ekranı kilit açılana dek sürdüğü için eskiden swayidle uykudan sonra orada takılı kalıyor, "resume" (ekranı
        # aç) hiç çalışmıyordu: ekran karardıktan sonra fare/klavye tepkisiz kalıyordu (2026-11-13).
        kilit = ("pgrep -f 'angora.calistir kilit' >/dev/null || "
                 "{ setsid -f angora-kilit >/dev/null 2>&1; sleep 1; }")
        ac = "kscreen-doctor --dpms on >/dev/null 2>&1"
        if MOBIL:
            # Tablet/telefon: ekran ışığı kapanır ve kabuk kilitlenir; dokununca ışık geri gelir. Uyku (suspend) yok:
            # Android donanım katmanında askıya alma güvenilir değil.
            ac = "dbus-send --session --dest=org.angoraos.Kabuk /Kabuk org.angoraos.Kabuk.Ac string:ekran-ac"
            kapa = "dbus-send --session --dest=org.angoraos.Kabuk /Kabuk org.angoraos.Kabuk.Ac string:ekran-kapat"
            calistir(["pkill", "-u", str(os.getuid()), "-x", "swayidle"])   # önceki kabuktan kalan (çökme sonrası)
            komut = ["swayidle", "-w"] + (["timeout", str(ekran), kapa, "resume", ac] if ekran > 0 else [])
            try:
                import subprocess
                self._bosta = subprocess.Popen(komut, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                self._bosta = None
            return
        komut = ["swayidle", "-w"]
        if ekran > 0:
            komut += ["timeout", str(ekran), "kscreen-doctor --dpms off >/dev/null 2>&1", "resume", ac]
        if uyku > 0 and not self._durum.get("canli"):
            komut += ["timeout", str(max(uyku, ekran + 30)), "systemctl suspend"]
        komut += ["before-sleep", kilit, "after-resume", ac, "lock", kilit, "unlock", ac]
        import subprocess
        try:
            self._bosta = subprocess.Popen(komut, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            self._bosta = None

    def _koyu_otomatik(self):
        if self._ayarlar.get("koyu_otomatik") is not True:
            return
        saat = time.localtime().tm_hour
        koyu = not (7 <= saat < 19)
        if self._ayarlar.get("koyu") != koyu:
            self.ayarla("koyu", koyu)

    def _acilista_uygula(self):
        """Oturum açılınca kalıcı olmayan ayarları yeniden uygula (mikrofon, imleç, KWin, metin boyutu)."""
        a = dict(self._ayarlar)
        # Karşılama sesi: oturumda bir kez (kabuk çöküp yeniden başlarsa çalmaz; işaret RAM'deki oturum dizininde)
        isaret = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-acilis-sesi")
        if self._kabuk and not os.path.exists(isaret):
            try:
                open(isaret, "w").close()
                QTimer.singleShot(1200, lambda: sesler.cal("acilis"))
            except OSError:
                pass

        def is_():
            for k, f in UYGULAYICILAR.items():
                if k in a:
                    try:
                        f(a[k])
                    except Exception:  # noqa: BLE001
                        pass
            # Fare / dokunmatik yüzey: KWin aygıt özellikleri kalıcı değil, her oturumda yeniden yazılır
            girdi = {k[6:]: v for k, v in a.items() if k.startswith("girdi_")}
            if girdi:
                _, c = calistir(["busctl", "--user", "get-property", "org.kde.KWin", "/org/kde/KWin/InputDevice",
                                 "org.kde.KWin.InputDeviceManager", "devicesSysNames"])
                for ayg in re.findall(r'"(event\d+)"', c):
                    for oz, d in girdi.items():
                        tur = "b" if isinstance(d, bool) else "d"
                        calistir(["busctl", "--user", "set-property", "org.kde.KWin", f"/org/kde/KWin/InputDevice/{ayg}",
                                  "org.kde.KWin.InputDevice", oz, tur, ("true" if d else "false") if tur == "b" else str(float(d))])
        arka(is_)

    # ── Ses aygıtları ──────────────────────────────────────────
    @Slot(result="QVariantMap")
    def sesAygitlari(self):
        """{cikislar:[{id, ad, varsayilan}], girisler:[…], girisDuzey}: yalnız kullanılabilenler (ses_aygit.py)"""
        from . import ses_aygit
        sonuc = {**ses_aygit.aygitlar(), "girisDuzey": 0}
        k, c = calistir(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], zaman=3)
        m = re.search(r"([\d.]+)", c)
        if m:
            sonuc["girisDuzey"] = round(float(m.group(1)) * 100)
        return sonuc

    @Slot(str)
    def sesAygitiSec(self, kimlik):
        if kimlik.isdigit():
            calistir(["wpctl", "set-default", kimlik], zaman=3)

    @Slot(int)
    def girisAyarla(self, deger):
        deger = max(0, min(100, int(deger)))
        arka(lambda: calistir(["wpctl", "set-volume", "@DEFAULT_AUDIO_SOURCE@", f"{deger}%"]))

    # ── Ayarlar ────────────────────────────────────────────────
    @Slot(str, "QVariant")
    def ayarla(self, anahtar, deger):
        if hasattr(deger, "toVariant"):
            deger = deger.toVariant()
        self._ayarlar[anahtar] = deger
        araclar.ayar_yaz(self._ayarlar)
        self.ayarlarDegisti.emit()
        if anahtar in ("koyu", "vurgu"):
            arka(lambda: self._gtk_tema(self._ayarlar.get("koyu", True) is not False))
        elif anahtar == "duvar":
            arka(lambda: araclar.giris_esitle(deger))
        elif anahtar in UYGULAYICILAR:
            arka(lambda: UYGULAYICILAR[anahtar](deger))

    def _gtk_tema(self, koyu):
        # Tüm araç takımları (GTK 3/4, libadwaita, Qt, Flatpak, gsettings) Angora renkleriyle: angora-uygulama-uyum
        uyum = "/usr/lib/angora/angora-uygulama-uyum"
        if os.path.exists(uyum):
            calistir([uyum, "tema"], zaman=30)
            return
        calistir(["gsettings", "set", "org.gnome.desktop.interface", "color-scheme",
                  "prefer-dark" if koyu else "prefer-light"])
        calistir(["gsettings", "set", "org.gnome.desktop.interface", "gtk-theme",
                  "Adwaita-dark" if koyu else "Adwaita"])
        calistir(["gsettings", "set", "org.gnome.desktop.interface", "icon-theme",
                  "Papirus-Dark" if koyu else "Papirus"])
        _kde_renk(koyu)

    def _dizin_degisti(self, yol):
        if yol == araclar.AYAR_DIZINI:
            yeni = araclar.ayar_oku()
            if yeni != self._ayarlar:
                eski = self._ayarlar
                self._ayarlar = yeni
                self.ayarlarDegisti.emit()
                if self._kabuk and any(eski.get(k) != yeni.get(k) for k in ("ekran_kapanma", "uyku")):
                    self._bosta_kur()
        else:
            self._uyg_zaman.start()

    # ── Uygulamalar ────────────────────────────────────────────
    def _uygulamalari_yukle(self):
        def bitti(liste):
            if liste is not None:
                self._uygulamalar = liste
                self.uygulamalarDegisti.emit()
        arka(araclar.uygulamalar, bitti)

    @Slot(str, result="QVariantMap")
    def uygulama(self, kimlik):
        for u in self._uygulamalar:
            if u["id"] == kimlik:
                return u
        return {}

    @Slot(str, result=bool)
    def baslat(self, kimlik):
        u = self.uygulama(kimlik)
        if not u:
            return False
        if self._kabuk:
            self._son_uygulama_ekle(kimlik)
        komut = ["gio", "launch", u["yol"]] if shutil.which("gio") else araclar.exec_ayikla(u["exec"])
        # Analiz ve İyileştirmeler açıksa açılış hataları (eksik kitaplık vb.) için sarmalayıcıyla (bkz. tani.py)
        from .tani_yakala import _acik as tani_acik
        if tani_acik() and os.path.exists("/usr/lib/angora/angora-tani-calistir"):
            komut = ["/usr/lib/angora/angora-tani-calistir", u["yol"]] + komut
        # Flatpak tarayıcıların sarmalayıcısı yok: açılmadan önce uydurulur (.deb olanları sarmalayıcı uydurur)
        if TARAYICI.search(kimlik) and "flatpak" in str(u.get("exec", "")) and os.path.exists(UYUM):
            calistir([UYUM, "tarayici"])
        return baslat_arka(komut)

    @Slot(str, result=bool)
    def uygulamaAyrintisi(self, kimlik):
        """Mağaza'yı o uygulamanın ayrıntısında açar (Flathub'dan yüklüyse sayfası, paketle kuruluysa Yüklü'deki satırı)."""
        if not re.fullmatch(r"[A-Za-z0-9_.+-]{1,200}", kimlik or ""):
            return False
        return baslat_arka(["angora-magaza", "--ayrinti", kimlik])

    @Slot(str, result=bool)
    def magazaSayfasi(self, sayfa):
        """Mağaza'yı doğrudan bir sayfasında açar: yuklu, kurulumlar, oyun, web."""
        if sayfa not in ("yuklu", "kurulumlar", "oyun", "web"):
            return False
        return baslat_arka(["angora-magaza", "--" + sayfa])

    def _yeni_pencere_eylemi(self, kimlik):
        """.desktop dosyasındaki "yeni pencere" eylemi (Desktop Action new-window / NewWindow …): Exec satırı."""
        u = self.uygulama(kimlik)
        if not u or not u.get("yol"):
            return ""
        import configparser
        c = configparser.RawConfigParser(strict=False, interpolation=None)
        c.optionxform = str
        try:
            c.read(u["yol"], encoding="utf-8")
        except (configparser.Error, UnicodeDecodeError, OSError):
            return ""
        for bolum in c.sections():
            ad = bolum[len("Desktop Action "):].lower().replace("_", "-") if bolum.startswith("Desktop Action ") else ""
            if ad in ("new-window", "newwindow", "new-empty-window", "window-new") and c[bolum].get("Exec"):
                return c[bolum]["Exec"]
        return ""

    @Slot(str, result=bool)
    def yeniPencereVar(self, kimlik):
        return bool(self._yeni_pencere_eylemi(kimlik))

    @Slot(str, result=bool)
    def yeniPencere(self, kimlik):
        """Dock → Yeni Pencere: uygulamanın kendi "yeni pencere" eylemi."""
        komut = self._yeni_pencere_eylemi(kimlik)
        return baslat_arka(araclar.exec_ayikla(komut)) if komut else False

    @Slot(str, result=bool)
    def ac(self, yol):
        """Dosya/klasör/adres öntanımlı uygulamayla açılır."""
        if yol.startswith("file://"):
            yol = yol[7:]
        return baslat_arka(["gio", "open", yol] if shutil.which("gio") else ["xdg-open", yol])

    @Slot("QStringList", result=bool)
    def calistir(self, komut):
        return baslat_arka(list(komut))

    @Slot(str)
    def ayarlariAc(self, bolme):
        baslat_arka(["angora-ayarlar", bolme] if bolme else ["angora-ayarlar"])

    # ── Güç ────────────────────────────────────────────────────
    @Slot(str)
    def guc(self, ne):
        komut = {"uyku": ["systemctl", "suspend"], "yeniden": ["systemctl", "reboot"],
                 "kapat": ["systemctl", "poweroff"]}.get(ne)
        if ne == "oturum":
            os.kill(os.getppid(), 15) if self._kabuk else None
            return
        if komut:
            baslat_arka(komut)

    # ── Durum (ses, parlaklık, ağ, pil, bluetooth) ─────────────
    def _sabit_bilgiler(self):
        d = {"kernel": platform.release(), "makine": socket.gethostname(), "canli": os.path.isdir("/run/live/medium"),
             "kullanici": pwd.getpwuid(os.getuid()).pw_name, "surum": "", "isletim": "",
             "tamSurum": "", "kodAdi": "", "temel": "",
             "gpu": "", "ses": 0, "sessiz": False, "parlaklik": -1, "pil": -1, "sarj": False,
             "wifiVar": False, "wifiAcik": False, "wifiAg": "", "wifiGuc": 0, "ethernet": False, "ethernetVar": False,
             "btVar": False, "btAcik": False, "mikrofonVar": False, "dokunmatikVar": False}
        d["mobil"] = MOBIL
        d["tamAd"] = (pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0] or d["kullanici"])
        try:
            with open("/etc/os-release") as f:
                for s in f:
                    k, _, v = s.strip().partition("=")
                    v = v.strip('"')
                    if k == "VERSION":
                        d["surum"] = v
                    elif k == "NAME":
                        d["isletim"] = v
                    elif k == "PRETTY_NAME":
                        d["tamSurum"] = v
                    elif k == "VERSION_CODENAME":
                        d["kodAdi"] = v
                    elif k == "ID_LIKE":
                        d["temel"] = v
        except OSError:
            pass
        try:
            with open("/proc/cpuinfo") as f:
                m = re.search(r"model name\s*:\s*(.+)", f.read())
                d["islemci"] = re.sub(r"\s+", " ", m.group(1)).strip() if m else platform.machine()
            d["cekirdek"] = os.cpu_count() or 1
        except OSError:
            d["islemci"] = platform.machine()
        try:
            with open("/proc/meminfo") as f:
                kb = int(re.search(r"MemTotal:\s+(\d+)", f.read()).group(1))
            d["bellek"] = round(kb / 1048576)
        except (OSError, AttributeError):
            d["bellek"] = 0
        try:
            t = shutil.disk_usage("/")
            d["diskToplam"] = round(t.total / 1e9)
            d["diskBos"] = round(t.free / 1e9)
        except OSError:
            pass
        return d

    def _gpu_bul(self):
        """Ekran kartı adları PCI kimliğinden (lspci, pci.ids): "Intel Iris Xe Graphics + NVIDIA GeForce RTX 3050".
        glxinfo yalnız birincil kartı ve sürücü adını verir (nouveau'da "NV176"), bu yüzden yedek olarak kalır."""
        kisa = {"Intel Corporation": "Intel", "NVIDIA Corporation": "NVIDIA",
                "Advanced Micro Devices, Inc. [AMD/ATI]": "AMD", "Advanced Micro Devices, Inc. [AMD]": "AMD"}
        adlar = []
        for d in sorted(glob.glob("/sys/bus/pci/devices/*")):
            try:
                with open(d + "/class") as f:
                    if not f.read().startswith("0x03"):
                        continue
            except OSError:
                continue
            k, c = calistir(["lspci", "-mm", "-s", os.path.basename(d)], zaman=5)
            p = re.findall(r'"([^"]*)"', c) if k == 0 else []
            if len(p) < 3:
                continue
            satici = kisa.get(p[1], re.sub(r",? (Inc\.|Corporation|Corp\.|Ltd\.?)$", "", p[1]).strip())
            parca = re.findall(r"\[([^\]]+)\]", p[2])
            model = parca[-1] if parca else p[2]          # "GA107M [GeForce RTX 3050 Mobile]" → köşeli kısım
            ad = model if model.lower().startswith(satici.lower()) else f"{satici} {model}"
            if ad not in adlar:
                adlar.append(ad)
        if adlar:
            return {"gpu": " + ".join(adlar)}
        k, c = calistir(["glxinfo", "-B"], zaman=8)
        m = re.search(r"OpenGL renderer string:\s*(.+)", c)
        return {"gpu": re.sub(r"\s*\((?!R\)|TM\)).*$", "", m.group(1)).replace("Mesa ", "").strip() if m else ""}

    def _durum_ekle(self, ek):
        if ek:
            yeni = dict(self._durum)
            yeni.update(ek)
            if self._kabuk:
                self._durum_sesleri(self._durum, yeni)
            if yeni != self._durum:
                self._durum = yeni
                self.durumDegisti.emit()

    def _durum_sesleri(self, eski, yeni):
        """Şarj kablosu takılınca kısa ses; pil %10'un altına inince bir kez uyarı (yalnız kabukta)."""
        if eski.get("pil", -1) < 0 or yeni.get("pil", -1) < 0:
            return
        if yeni.get("sarj") and not eski.get("sarj"):
            sesler.cal("sarj")
        if not yeni.get("sarj") and eski.get("pil", 100) > 10 >= yeni.get("pil", 100):
            sesler.cal("pil-az")

    @Slot(str)
    def sesCal(self, olay):
        sesler.cal(olay)

    @Slot(str)
    def sesOnizle(self, ad):
        """Ayarlar → Ses: seçilen uyarı sesini dinlet."""
        sesler.cal("uyari", zorla=True, dosya=ad)

    @Slot(result="QVariantList")
    def uyariSesleri(self):
        return sesler.uyari_sesleri()

    def _durum_yenile(self):
        if getattr(self, "_yeniliyor", False):
            return
        self._yeniliyor = True

        def bitti(ek):
            self._yeniliyor = False
            self._durum_ekle(ek)
            if getattr(self, "_yeniden", False):     # okurken donanım değişti: bir kez daha oku
                self._yeniden = False
                self._durum_yenile()
        arka(self._durum_oku, bitti)

    def _durum_yenile_hemen(self):
        self._yeniden = getattr(self, "_yeniliyor", False)
        self._durum_yenile()

    def _durum_oku(self):
        d = {}
        # Mobilde ses sunucusu PulseAudio (aşağıda pactl); oradaki boş PipeWire'a wpctl sorgusu boşa süreç açar
        k, c = (1, "") if MOBIL else calistir(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], zaman=3)
        m = re.search(r"Volume:\s*([\d.]+)", c)
        if k == 0 and m:
            d["ses"] = round(float(m.group(1)) * 100)
            d["sessiz"] = "MUTED" in c
            d["sesVar"] = True
        else:
            d["sesVar"] = False
        # Hiç ses kartı yoksa PipeWire sahte bir çıkış ("Dummy Output", auto_null) açar: bu aygıt sayılmaz
        if d["sesVar"]:
            k, c = calistir(["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"], zaman=3)
            d["sesVar"] = k == 0 and 'node.name = "auto_null"' not in c
        # Mikrofon: varsayılan giriş gerçek bir kaynak mı (giriş yoksa wpctl çıkışın kendisini döndürür)
        k, c = (1, "") if MOBIL else calistir(["wpctl", "inspect", "@DEFAULT_AUDIO_SOURCE@"], zaman=3)
        d["mikrofonVar"] = k == 0 and 'media.class = "Audio/Source' in c
        # Ekran parlaklığı yalnız arka ışığı olan (dizüstü) ekranda; -1 = ayarlanamaz
        d["parlaklik"] = -1
        if MOBIL or not glob.glob("/sys/class/backlight/*"):
            from . import mobil_arka
            if mobil_arka.led_var():
                d["parlaklik"] = mobil_arka.led_oku()
            if mobil_arka.pactl_var():
                s = mobil_arka.pactl_ses_oku()
                if mobil_arka.ses_yazici.mesgul():      # yazım sürüyor: eski düzey kaydırıcıyı geri zıplatmasın
                    s.pop("ses", None)
                    s.pop("sessiz", None)
                d.update(s)
        # Mobilde /sys/class/backlight'ı da mobil_arka okur (aygit.py; brightnessctl kurulu değil)
        if not MOBIL and d["parlaklik"] < 0:
            d["parlaklik"] = arka_isik.ekran.oku()
        # Klavye arka ışığı (varsa Denetim Merkezi'nde kaydırıcı); -1 = yok
        d["klavyeIsigi"] = arka_isik.klavye.oku()
        # Bilgisayarın kendi pili (fare/kulaklık pilleri "Device" kapsamlıdır, cihazlar'da); çıkarılınca -1
        d["pil"], d["sarj"] = -1, False
        for yol in sorted(glob.glob("/sys/class/power_supply/*")):
            try:
                if open(yol + "/type").read().strip() != "Battery":
                    continue
                if os.path.exists(yol + "/scope") and open(yol + "/scope").read().strip() == "Device":
                    continue
                d["pil"] = int(open(yol + "/capacity").read())
                d["sarj"] = open(yol + "/status").read().strip() in ("Charging", "Full")
                break
            except (OSError, ValueError):
                continue
        d["dokunmatikVar"] = self._dokunmatik_var()
        k, c = calistir(["nmcli", "-t", "-f", "TYPE,STATE,CONNECTION", "device"], zaman=3)
        d["ethernet"] = any(s.startswith("ethernet:connected") for s in c.splitlines())
        # Kablolu kart (kablo takılı olmasa da); NetworkManager'ın yönetmediği sanal arabirimler (veth, docker) sayılmaz
        d["ethernetVar"] = any(s.startswith("ethernet:") and not s.startswith("ethernet:unmanaged") for s in c.splitlines())
        d["wifiVar"] = any(s.startswith("wifi:") for s in c.splitlines())
        d["agBagli"] = any(":connected:" in s for s in c.splitlines())
        if d["wifiVar"]:
            d["wifiAcik"] = calistir(["nmcli", "radio", "wifi"], zaman=3)[1].strip() == "enabled"
            k, c = calistir(["nmcli", "-t", "-f", "ACTIVE,SSID,SIGNAL", "device", "wifi", "list", "--rescan", "no"], zaman=4)
            d["wifiAg"], d["wifiGuc"] = "", 0
            for s in c.splitlines():
                p = re.split(r"(?<!\\):", s)
                if len(p) >= 3 and p[0] == "yes":
                    d["wifiAg"], d["wifiGuc"] = p[1].replace("\\:", ":"), int(p[2] or 0)
        k, c = calistir(["bluetoothctl", "show"], zaman=3)
        d["btVar"] = k == 0 and "Controller" in c
        d["btAcik"] = "Powered: yes" in c
        d["ups"] = {}                # kesintisiz güç kaynağı (UPS) bağlıysa: {pil, sarj, dakika}
        d["cihazlar"] = self._cihaz_pilleri(d)
        d["dikteVar"] = dikte_motoru.var("dikte")
        return d

    @staticmethod
    def _dokunmatik_var():
        """Dokunmatik yüzey takılı mı: udev'in giriş aygıtı kayıtları (/run/udev/data/c13:*, ID_INPUT_TOUCHPAD=1)."""
        for yol in glob.glob("/run/udev/data/c13:*"):
            try:
                with open(yol, encoding="utf-8", errors="replace") as f:
                    if "E:ID_INPUT_TOUCHPAD=1" in f.read():
                        return True
            except OSError:
                continue
        return False

    def _cihaz_pilleri(self, durum=None):
        """Bağlı cihazların (kulaklık, fare, klavye, telefon…) pil düzeyleri: upower. UPS ayrı tutulur (durum["ups"])."""
        k, c = calistir(["upower", "--dump"], zaman=4)
        if k != 0:
            return []
        turler = {"headset": "kulaklik", "headphones": "kulaklik", "mouse": "fare", "keyboard": "klavye",
                  "phone": "telefon", "tablet": "tablet", "gaming-input": "oyun", "speakers": "hoparlor",
                  "wearable": "saat", "touchpad": "fare", "pen": "tablet", "other": "diger"}
        liste = []
        for blok in c.split("\n\n"):
            if "/battery_" in blok.split("\n")[0] or "DisplayDevice" in blok or "percentage:" not in blok:
                continue
            ad = re.search(r"^\s*model:\s*(.+)$", blok, re.M)
            yuzde = re.search(r"percentage:\s*([\d.]+)%", blok)
            tur = re.search(r"^\s{2}(\S[\w-]*)\s*$", blok, re.M)
            if not yuzde:
                continue
            if tur and tur.group(1) == "ups":
                if durum is not None:
                    dk = re.search(r"time to empty:\s*([\d.,]+)\s*(minutes|hours)", blok)
                    durum["ups"] = {"pil": round(float(yuzde.group(1))), "sarj": "discharging" not in blok,
                                    "dakika": round(float(dk.group(1).replace(",", ".")) * (60 if dk.group(2) == "hours" else 1)) if dk else -1}
                continue
            liste.append({"ad": ad.group(1).strip() if ad else "Cihaz", "pil": round(float(yuzde.group(1))),
                          "tur": turler.get(tur.group(1) if tur else "", "diger"),
                          "sarj": "state:               charging" in blok})
        return liste

    # ── Ekran görüntüsü, dosya arama, pano, masaüstü ──────────
    @Slot()
    def ekranGoruntusu(self):
        self.ekranResmi("tam")

    @Slot(str)
    def ekranResmi(self, kip):
        """Angora Ekran Alıntısı (angora-ekran): tam → Print, bolge/secim → seçim katmanı,
        pencere → etkin pencere, video → kayıt (başlat/durdur)."""
        bayrak = {"tam": "--tam", "pencere": "--pencere", "video": "--video"}.get(kip, "--alan")
        baslat_arka(["angora-ekran", bayrak])

    @Slot(str, result="QVariantList")
    def dosyaAra(self, sorgu):
        """Ev dizininde ada göre hızlı arama (Spotlight). En çok 6 sonuç, ~0,15 sn sınırı."""
        sorgu = sorgu.strip().lower()
        if len(sorgu) < 2:
            return []
        ev = os.path.expanduser("~")
        sonuc, bitis = [], time.time() + 0.15
        for kok, dizinler, dosyalar in os.walk(ev):
            dizinler[:] = [d for d in dizinler if not d.startswith(".") and d not in ("node_modules", "__pycache__")]
            for ad in dizinler + dosyalar:
                if sorgu in ad.lower():
                    tam = os.path.join(kok, ad)
                    sonuc.append({"ad": ad, "yol": tam, "konum": kok.replace(ev, "~", 1),
                                  "simge": "folder" if os.path.isdir(tam) else "|".join(_mime_simgesi(tam))})
                    if len(sonuc) >= 6:
                        return sonuc
            if time.time() > bitis:
                break
        return sonuc

    @Slot(str)
    def panoyaYaz(self, metin):
        from PySide6.QtGui import QGuiApplication
        QGuiApplication.clipboard().setText(metin)

    @Slot(str)
    def masaustuneEkle(self, kimlik):
        u = self.uygulama(kimlik)
        if u:
            hedef = os.path.join(os.path.expanduser("~/Masaüstü"), os.path.basename(u["yol"]))
            shutil.copy(u["yol"], hedef)
            os.chmod(hedef, 0o755)

    # ── Dikte: konuşmayı yazıya çevirip etkin pencereye yapıştırır (çevrimdışı) ──
    @Slot()
    def dikte(self):
        if self._durum.get("dikteAcik"):
            self._dikte_durdur()
            return
        if not self._durum.get("dikteVar"):
            self.bildirim.emit("Dikte kullanılamıyor", dikte_motoru.neden() or "Dikte bu sistemde kurulu değil.",
                               "audio-input-microphone")
            return
        import subprocess
        self._dikte_wav = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-dikte.wav")
        try:
            self._dikte_kayit = subprocess.Popen(["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16",
                                                  self._dikte_wav], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError as e:
            self.bildirim.emit("Dikte başlatılamadı", str(e), "dialog-warning")
            return
        self._durum_ekle({"dikteAcik": True})
        # Uzun dikte: en çok 3 dakika; whisper konuşma aralarından (VAD) bölütleyerek çevirir
        no = self._dikte_no = getattr(self, "_dikte_no", 0) + 1
        QTimer.singleShot(180000, lambda: self._durum.get("dikteAcik") and self._dikte_no == no and self._dikte_durdur())

    def _dikte_durdur(self):
        self._durum_ekle({"dikteAcik": False})
        kayit = getattr(self, "_dikte_kayit", None)
        if kayit:
            kayit.terminate()
        dil = self._ayarlar.get("dikte_dil", "tr")
        wav = self._dikte_wav

        def is_():
            if kayit:
                kayit.wait(3)
            # Model kullanıcıya sorulmaz: bellek ve ölçülen hıza göre large-v3 ya da large-v3-turbo (angora/dikte.py)
            metin = dikte_motoru.cevir(wav, dil, "dikte")
            ozet = dikte_motoru.ses_ozeti(wav)
            neden = "" if metin else dikte_motoru.bos_nedeni(ozet)
            if ozet["kirpik"] > 0.01 and dikte_motoru.giris_kis(0.6) and neden:
                neden = "Mikrofon düzeyi çok yüksekti ve ses bozuldu; düzeyi düşürdüm. Yeniden dene."
            try:
                os.remove(wav)
            except OSError:
                pass
            return metin, neden

        def bitti(sonuc):
            metin, neden = sonuc or ("", "Konuşma yazıya dökülemedi.")
            if not metin:
                self.bildirim.emit("Dikte", neden, "audio-input-microphone")
                return
            calistir(["wl-copy", "--", metin])
            calistir(["/usr/lib/angora/angora-yapistir"], zaman=5)
        arka(is_, bitti)

    @Slot(int)
    def sesAyarla(self, deger):
        deger = max(0, min(100, int(deger)))
        if _pactl_mi():
            # Tek yazıcı, yalnız son değer: sürüklerken pactl çağrıları sırasız bitip çıkışı eski düzeyde bırakmasın.
            # %0 sessize alır (göstergeler "Kapalı"), üstü sesi açar.
            from . import mobil_arka
            self._durum_ekle({"ses": deger, "sessiz": deger == 0})
            mobil_arka.ses_yazici.yaz(deger)
            return
        self._durum_ekle({"ses": deger, "sessiz": False})
        arka(lambda: (calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "0"]),
                      calistir(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", f"{deger}%"])))

    @Slot()
    def sessizDegistir(self):
        self._durum_ekle({"sessiz": not self._durum.get("sessiz")})
        if _pactl_mi():
            from . import mobil_arka
            arka(lambda: mobil_arka.pactl_ses_ayarla(sessiz="degistir"))
            return
        arka(lambda: calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]))

    @Slot(str)
    def tus(self, ad):
        """Klavyedeki ses / parlaklık / medya tuşları (KWin kısayolundan gelir). İşi yapar, ekranda gösterge çıkarır.
        Adım macOS gibi 1/16; Shift+Alt ile 1/64 (ince ayar)."""
        def ses():
            if _pactl_mi():
                from . import mobil_arka
                s = mobil_arka.pactl_ses_ayarla(sessiz="degistir" if ad == "sessiz" else (False if ad != "sessiz" else None),
                                                adim=None if ad == "sessiz" else (1 if ad.endswith("i") else mobil_arka.SES_ADIM) * (1 if "+" in ad else -1))
                if not s.get("sesVar"):
                    return {"tur": "ses", "d": -1, "kapali": False, "ek": {"sesVar": False}}
                return {"tur": "ses", "d": s["ses"], "kapali": s["sessiz"], "ek": s}
            if ad in ("ses+", "ses-", "ses+i", "ses-i"):
                adim = "1.5625%" if ad.endswith("i") else "6.25%"
                calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "0"])
                calistir(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", adim + ("+" if "+" in ad else "-")])
            elif ad == "sessiz":
                calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
            k, c = calistir(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"], zaman=3)
            m = re.search(r"Volume:\s*([\d.]+)", c)
            if k != 0 or not m:
                return {"tur": "ses", "d": -1, "kapali": False, "ek": {"sesVar": False}}
            d, kapali = round(float(m.group(1)) * 100), "MUTED" in c
            return {"tur": "ses", "d": d, "kapali": kapali, "ek": {"ses": d, "sessiz": kapali, "sesVar": True}}

        def mik():
            calistir(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"])
            k, c = calistir(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], zaman=3)
            m = re.search(r"Volume:\s*([\d.]+)", c)
            if k != 0 or not m:
                return {"tur": "mikrofon", "d": -1, "kapali": True, "ek": {}}
            return {"tur": "mikrofon", "d": round(float(m.group(1)) * 100), "kapali": "MUTED" in c, "ek": {}}

        def parlak():
            from . import mobil_arka
            if mobil_arka.led_var():
                d = max(1, min(100, mobil_arka.led_oku() + (6 if ad.startswith("parlak+") else -6)))
                mobil_arka.led_yaz(d)
                return {"tur": "parlaklik", "d": d, "kapali": False, "ek": {"parlaklik": d}}
            d = arka_isik.ekran.adim(1 if "+" in ad else -1, ad.endswith("i"))
            return {"tur": "parlaklik", "d": d, "kapali": False, "ek": {"parlaklik": d} if d >= 0 else {}}

        def klavye():
            if ad == "klavye=":        # aç / kapat tuşu
                d = 0 if arka_isik.klavye.oku() > 0 else 100
                d = d if arka_isik.klavye.yaz(d, bekle=True) else -1
            else:
                d = arka_isik.klavye.adim(1 if "+" in ad else -1)
            return {"tur": "klavye", "d": d, "kapali": d == 0, "ek": {"klavyeIsigi": d} if d >= 0 else {}}

        if ad in ("oynat", "sonraki", "onceki", "dur"):
            komut = {"oynat": "play-pause", "sonraki": "next", "onceki": "previous", "dur": "stop"}[ad]
            arka(lambda: calistir(["playerctl", komut]))
            return
        is_ = ses if ad.startswith("ses") or ad == "sessiz" else mik if ad == "mik" else parlak if ad.startswith("parlak") \
            else klavye if ad.startswith("klavye") else None
        if is_ is None:
            return

        def bitti(s):
            if not s:
                return
            self._durum_ekle(s["ek"])
            self.gosterge.emit(s["tur"], s["d"], s["kapali"])
            if s["tur"] == "ses" and s["d"] > 0 and not s["kapali"] and ad != "sessiz":
                sesler.cal("ses")   # macOS: ses değişince "pop" (Ayarlar → Ses'ten kapatılabilir)
        arka(is_, bitti)

    @Slot(str)
    def performansTus(self, veri):
        """Üreticinin performans tuşu (KWin betiği: "prog3:1" = tuş kodu : Performans öndeyse 1). Bu bilgisayarın
        tuşuysa Performans açılır; zaten öndeyse sıradaki moda geçer (uygulama kabukta gösterge çıkarır)."""
        tus, _, on = veri.partition(":")
        from . import performans_donanim
        if not performans_donanim.tus_bizim_mi(tus):
            return
        baslat_arka(["angora-performans", "--sonraki"] if on == "1" else ["angora-performans"])

    @Slot(int)
    def parlaklikAyarla(self, deger):
        deger = max(1, min(100, int(deger)))
        self._durum_ekle({"parlaklik": deger})
        from . import mobil_arka
        if mobil_arka.led_var():
            mobil_arka.led_yaz(deger)
            return
        arka_isik.ekran.yaz(deger)

    @Slot(bool)
    def wifiAyarla(self, acik):
        self._durum_ekle({"wifiAcik": acik})
        arka(lambda: calistir(["nmcli", "radio", "wifi", "on" if acik else "off"]))

    @Slot(bool)
    def btAyarla(self, acik):
        self._durum_ekle({"btAcik": acik})
        arka(lambda: (calistir(["rfkill", "unblock", "bluetooth"]) if acik else None,
                      calistir(["bluetoothctl", "power", "on" if acik else "off"])))

    # ── Wi‑Fi ──────────────────────────────────────────────────
    @Slot()
    def wifiTara(self):
        def is_():
            k, c = calistir(["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "device", "wifi", "list",
                             "--rescan", "yes"], zaman=20)
            goruldu, liste = set(), []
            # Kayıtlı (parolası bilinen) ağlar: dokununca parola sorulmadan bağlanır
            kayitli = {ad for ad, _u in wifi_kayitlari()}
            for s in c.splitlines():
                p = [x.replace("\\:", ":") for x in re.split(r"(?<!\\):", s)]
                if len(p) < 4 or not p[1] or p[1] in goruldu:
                    continue
                goruldu.add(p[1])
                liste.append({"ad": p[1], "guc": int(p[2] or 0), "kilitli": bool(p[3] and p[3] != "--"),
                              "bagli": p[0] == "*", "kayitli": p[1] in kayitli})
            liste.sort(key=lambda a: (not a["bagli"], -a["guc"]))
            return liste
        arka(is_, lambda l: self.wifiListesi.emit(l or []))

    @Slot(str, str)
    def wifiBaglan(self, ad, parola):
        def is_():
            return wifi_baglan(ad, parola)
        arka(is_,
             lambda r: (self.islemBitti.emit("wifi", r[0] == 0, ad if r[0] == 0 else r[1].strip()),
                        self._durum_yenile()))

    @Slot(str)
    def wifiUnut(self, ad):
        def is_():
            uuidler = [u for a, u in wifi_kayitlari() if a == ad]
            return calistir(["nmcli", "connection", "delete", "uuid", *uuidler]) if uuidler else (1, "")
        arka(is_,
             lambda r: (self.islemBitti.emit("wifiunut", r[0] == 0, ad), self.wifiTara()))

    # ── Bluetooth ──────────────────────────────────────────────
    # Ayrıntı bt_arka.py'de (Sistem.bt): D-Bus ile eşleştirme + kabuktaki eşleştirme ajanı. Aşağıdakiler Denetim
    # Merkezi / menü çubuğu panelleri için kısa yollar; liste öğeleri: adres, ad, tur, turAd, simge, eslesik, bagli, pil…
    @Slot()
    def btTara(self):
        b = self._bt_al()
        b.yenile_sonra(lambda: self.btListesi.emit(list(b._cihazlar)))

    @Slot()
    def btEslesikler(self):
        """Taramasız hızlı liste: eşleşmiş aygıtlar (menü çubuğu / Denetim Merkezi Bluetooth paneli)."""
        b = self._bt_al()
        b.yenile_sonra(lambda: self.btListesi.emit([c for c in b._cihazlar if c["eslesik"]]))

    @Slot(str, bool)
    def btBaglan(self, adres, baglan):
        b = self._bt_al()
        if baglan:
            b.esle(adres)
        else:
            b.baglantiyiKes(adres)

    # ── Ekranlar (kscreen-doctor; yansıtma: angora-ekran-ayna) ──
    @Slot()
    def ekranlariOku(self):
        arka(_ekranlari_oku, lambda l: (self.ekranListesi.emit(l or []),
                                        self._durum_ekle({"anaEkran": next((e["ad"] for e in (l or []) if e["birincil"]), ""),
                                                          "aynaVar": bool(shutil.which("angora-ekran-ayna"))})))

    @Slot(str, str, str)
    def ekranAyarla(self, cikis, anahtar, deger):
        self.ekranlarAyarla([f"output.{cikis}.{anahtar}.{deger}"])

    @Slot("QVariantList")
    def ekranlarAyarla(self, ayarlar):
        """Birden çok ayar tek seferde (ör. tüm ekranların konumu): kscreen-doctor output.<ad>.<ayar>.<değer> …"""
        ayarlar = [str(a) for a in (ayarlar.toVariant() if hasattr(ayarlar, "toVariant") else ayarlar)
                   if re.fullmatch(r"output\.[\w.-]+\.[\w-]+(\.[\w.,x@+-]+)?", str(a))]
        if not ayarlar:
            return
        arka(lambda: calistir(["kscreen-doctor"] + ayarlar, zaman=12),
             lambda r: (self.islemBitti.emit("ekran", r[0] == 0, r[1].strip()[-300:]), self.ekranlariOku()))

    @Slot(str, str)
    def ekranAyna(self, kaynak, hedef):
        """Yansıtma: hedef ekran kaynağın aynısını gösterir. kaynak boşsa tüm yansıtmalar kapanır (genişlet)."""
        komut = ["angora-ekran-ayna", "--kapat"] if not kaynak else ["angora-ekran-ayna", kaynak, hedef]
        arka(lambda: calistir(komut, zaman=12),
             lambda r: (self.islemBitti.emit("ekran", r[0] == 0, r[1].strip()[-300:]), self.ekranlariOku()))

    def _ekran_degisti(self, *_):
        """Ekran takıldı / çıkarıldı: ana ekran bilgisi tazelenir (kabuk pencereleri QML'de kendiliğinden kurulur)."""
        self._ekran_zaman.start()

    # ── Diskler (Hakkında, Kurulum) ────────────────────────────
    @Slot()
    def diskleriOku(self):
        def is_():
            k, c = calistir(["lsblk", "-J", "-b", "-d", "-o", "NAME,PATH,SIZE,MODEL,TRAN,RM,RO,TYPE"])
            try:
                j = json.loads(c)
            except ValueError:
                return []
            canli_disk = ""
            k2, c2 = calistir(["findmnt", "-no", "SOURCE", "/run/live/medium"])
            if c2.strip():
                canli_disk = re.sub(r"p?\d+$", "", os.path.basename(c2.strip()))
            liste = []
            for d in j.get("blockdevices", []):
                if d.get("type") != "disk" or d.get("ro") or int(d.get("size") or 0) < 8e9:
                    continue
                if d["name"] == canli_disk or d["name"].startswith(("loop", "zram", "sr")):
                    continue
                liste.append({"ad": d["name"], "yol": d["path"], "boyut": int(d["size"]),
                              "model": (d.get("model") or "").strip() or "Disk",
                              "tasinabilir": bool(d.get("rm")) or d.get("tran") == "usb",
                              "tur": d.get("tran") or ""})
            return liste
        arka(is_, lambda l: self.diskListesi.emit(l or []))

    # ── Kaynak dosyalar (logo, simge): depoda desktop/…, kurulu sistemde /usr/share/angora ──
    @Slot(str, result=str)
    def kaynak(self, ad):
        return yollar.adres(ad)

    @Slot(str, result=str)
    def kaynakYolu(self, ad):
        return yollar.yol(ad)

    @Slot(result="QVariantMap")
    def varsayilanTarayici(self):
        """xdg-settings'teki varsayılan tarayıcının adı ve simgesi; bilinmiyorsa boş."""
        k, c = calistir(["xdg-settings", "get", "default-web-browser"], zaman=4)
        dosya = c.strip() if k == 0 else ""
        if not dosya.endswith(".desktop"):
            return {"ad": "", "simge": ""}
        u = self.uygulama(dosya[:-8])
        if u and u.get("ad"):
            return {"ad": u.get("ad", ""), "simge": u.get("simge", "")}
        return {"ad": "", "simge": ""}

    # ── Saat, klavye, parola ───────────────────────────────────
    @Slot(result="QStringList")
    def saatDilimleri(self):
        k, c = calistir(["timedatectl", "list-timezones"])[:2]
        # timedatectl çalışmazsa (ör. systemd yok) hata metni saat dilimi sanılmasın
        return [s for s in c.split() if "/" in s or s == "UTC"] if k == 0 else []

    @Slot(result=str)
    def saatDilimi(self):
        try:
            return os.path.realpath("/etc/localtime").split("zoneinfo/")[1]
        except IndexError:
            pass
        k, c = calistir(["timedatectl", "show", "-p", "Timezone", "--value"], zaman=5)
        return c.strip() if k == 0 else ""     # okunamadı: arayüz "Bilinmiyor" gösterir

    @Slot(str)
    def saatDilimiAyarla(self, dilim):
        arka(lambda: calistir(yetkili(["timedatectl", "set-timezone", dilim]), zaman=60),
             lambda r: self.islemBitti.emit("saat", r[0] == 0, r[1].strip()))

    @Slot(bool)
    def agSaatiAyarla(self, acik):
        arka(lambda: calistir(yetkili(["timedatectl", "set-ntp", "true" if acik else "false"]), zaman=60),
             lambda r: self.islemBitti.emit("ntp", r[0] == 0, r[1].strip()))

    @Slot(result=bool)
    def agSaati(self):
        return "NTP=yes" in calistir(["timedatectl", "show", "-p", "NTP"])[1]

    @Slot(result="QVariantList")
    def saatDilimleriAdli(self):
        """[{deger: "Europe/Istanbul", ad: "İstanbul — Türkiye Saati (GMT+03:00)", ara: küçük harfli arama metni}]
        Şehir adı kimlikten, bölge adı ve fark Qt'nin Türkçe saat dilimi verisinden; farka göre sıralı."""
        from PySide6.QtCore import QTimeZone, QDateTime, QLocale
        tr = QLocale("tr_TR")
        simdi = QDateTime.currentDateTimeUtc()
        sehir_tr = {"Istanbul": "İstanbul", "Izmir": "İzmir", "London": "Londra", "Paris": "Paris", "Berlin": "Berlin",
                    "Moscow": "Moskova", "Athens": "Atina", "Rome": "Roma", "Vienna": "Viyana", "Brussels": "Brüksel",
                    "Amsterdam": "Amsterdam", "Madrid": "Madrid", "Lisbon": "Lizbon", "Warsaw": "Varşova",
                    "Kiev": "Kiev", "Kyiv": "Kiev", "Baku": "Bakü", "Tbilisi": "Tiflis", "Tehran": "Tahran",
                    "Dubai": "Dubai", "Riyadh": "Riyad", "Cairo": "Kahire", "Nicosia": "Lefkoşa", "Famagusta": "Gazimağusa",
                    "Tokyo": "Tokyo", "Seoul": "Seul", "Shanghai": "Şanghay", "Hong_Kong": "Hong Kong",
                    "Singapore": "Singapur", "Kolkata": "Kalküta", "New_York": "New York", "Chicago": "Chicago",
                    "Los_Angeles": "Los Angeles", "Toronto": "Toronto", "Sao_Paulo": "São Paulo", "Sydney": "Sidney",
                    "Copenhagen": "Kopenhag", "Stockholm": "Stokholm", "Oslo": "Oslo", "Helsinki": "Helsinki",
                    "Zurich": "Zürih", "Prague": "Prag", "Budapest": "Budapeşte", "Bucharest": "Bükreş",
                    "Sofia": "Sofya", "Belgrade": "Belgrad", "Tashkent": "Taşkent", "Almaty": "Almatı",
                    "Bishkek": "Bişkek", "Ashgabat": "Aşkabat", "Baghdad": "Bağdat", "Damascus": "Şam",
                    "Beirut": "Beyrut", "Jerusalem": "Kudüs", "Amman": "Amman", "Doha": "Doha", "Kabul": "Kabil"}
        sonuc = []
        kimlikler = self.saatDilimleri() or sorted(bytes(x).decode() for x in QTimeZone.availableTimeZoneIds())
        for kimlik in kimlikler:
            if "/" not in kimlik or kimlik.startswith(("Etc/", "SystemV/", "US/")):
                continue
            z = QTimeZone(kimlik.encode())
            if not z.isValid():
                continue
            ham = kimlik.rsplit("/", 1)[1]
            sehir = sehir_tr.get(ham, ham.replace("_", " "))
            fark = z.offsetFromUtc(simdi)
            isaret = "+" if fark >= 0 else "−"
            gmt = f"GMT{isaret}{abs(fark) // 3600:02d}:{abs(fark) % 3600 // 60:02d}"
            bolge = z.displayName(QTimeZone.TimeType.GenericTime, QTimeZone.NameType.LongName, tr)
            ad = f"{sehir} — {bolge} ({gmt})" if bolge and not bolge.startswith(("GMT", "UTC")) else f"{sehir} ({gmt})"
            sonuc.append({"deger": kimlik, "ad": ad, "fark": fark,
                          "ara": f"{sehir} {ham} {kimlik} {bolge} {gmt}".lower()})
        sonuc.sort(key=lambda s: (s["fark"], s["ad"]))
        return sonuc

    @Slot(result="QVariantMap")
    def saatEsitleme(self):
        """{hizmet: eşitleme hizmeti var mı, esitlendi: saat internetle eşitlendi mi}"""
        k, c = calistir(["timedatectl", "show", "-p", "NTPSynchronized", "-p", "CanNTP"], zaman=5)
        return {"hizmet": "CanNTP=yes" in c, "esitlendi": "NTPSynchronized=yes" in c}

    @Slot(str)
    def saatElleAyarla(self, zaman):
        """zaman: "YYYY-AA-GG SS:DD:00" (yerel saat). Otomatik eşitleme kapalıyken çalışır."""
        import re as _re
        if not _re.fullmatch(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}", zaman or ""):
            self.islemBitti.emit("saatElle", False, "Geçersiz tarih ya da saat")
            return
        arka(lambda: calistir(yetkili(["timedatectl", "set-time", zaman]), zaman=60),
             lambda r: self.islemBitti.emit("saatElle", r[0] == 0, r[1].strip()))

    @Slot(str)
    def klavyeAyarla(self, duzen):
        kxkb = os.path.expanduser("~/.config/kxkbrc")
        with open(kxkb, "w") as f:
            f.write(f"[Layout]\nLayoutList={duzen}\nUse=true\n")
        arka(lambda: (calistir(["dbus-send", "--session", "--type=signal", "/Layouts",
                                "org.kde.keyboard.reloadConfig"]),
                      calistir(yetkili(["localectl", "set-x11-keymap", duzen.split(",")[0]]), zaman=60)),
             lambda r: self.islemBitti.emit("klavye", True, duzen))

    @Slot(result=str)
    def klavye(self):
        try:
            for s in open(os.path.expanduser("~/.config/kxkbrc")):
                if s.startswith("LayoutList="):
                    return s.split("=", 1)[1].strip()
        except OSError:
            pass
        try:   # kişisel ayar yoksa sistem düzeni (kurulumda seçilen)
            k = open("/etc/default/keyboard").read()
            d = re.search(r'^XKBLAYOUT="?([^"\n,]*)', k, re.M)
            c = re.search(r'^XKBVARIANT="?([^"\n,]*)', k, re.M)
            if d and d.group(1):
                return d.group(1) + (f"({c.group(1)})" if c and c.group(1) else "")
        except OSError:
            pass
        return ""      # okunamadı: arayüz "Bilinmiyor" gösterir

    @Slot(bool)
    def klavyeGoster(self, acik):
        """Tablet: ekran klavyesini aç/kapat (Pencere.qml — odaklı yazı alanına yeniden dokununca açılır)."""
        if not MOBIL:
            return
        from .klavye_arka import osk_goster
        if not acik:
            osk_goster(False)
            return

        def etkin():
            # Fiziksel klavye bağlıyken kabuk ekran klavyesini kapatır (screen-keyboard-enabled=false): yazı alanına
            # dokunmak onu zorla açmasın (iPad gibi; istenirse kabuğun klavye tutamağından açılır)
            k, c = calistir(["gsettings", "get", "org.gnome.desktop.a11y.applications", "screen-keyboard-enabled"], zaman=3)
            return k != 0 or c.strip() != "false"
        arka(etkin, lambda e: osk_goster(True) if e else None)

    @Slot(str, str)
    def parolaDegistir(self, eski, yeni):
        arka(lambda: calistir(["passwd"], girdi=f"{eski}\n{yeni}\n{yeni}\n", zaman=20),
             lambda r: self.islemBitti.emit("parola", r[0] == 0,
                                            "Parola değiştirildi." if r[0] == 0 else "Mevcut parola yanlış ya da yeni parola çok zayıf."))

    @Slot(str)
    def kabugaIstek(self, ne):
        """Uygulamadan kabuğa istek (org.angoraos.Kabuk Ac): ör. Ayarlar → "kilit-kodu" (mobil kilit kodu ekranı)."""
        QDBusConnection.sessionBus().send(self._kabuk_mesaj(ne))

    @staticmethod
    def _kabuk_mesaj(ne):
        m = QDBusMessage.createMethodCall(DBUS_ADI, "/Kabuk", DBUS_ADI, "Ac")
        m.setArguments([ne])
        return m

    @Slot(str)
    def makineAdiAyarla(self, ad):
        arka(lambda: calistir(yetkili(["hostnamectl", "set-hostname", ad]), zaman=60),
             lambda r: (self.islemBitti.emit("makine", r[0] == 0, r[1].strip()),
                        self._durum_ekle({"makine": socket.gethostname()})))

    # ── Pencereler (KWin) ──────────────────────────────────────
    def _dbus_kur(self):
        bag = QDBusConnection.sessionBus()
        self._dbus = KabukDbus()
        # Dock: küçültülen pencere görüntüleri, "Çık" izlemesi, etkin uygulama
        self._kucuk_resimler, self._kucuk_bekleyen, self._kucuk_sira, self._kucuk_on = {}, set(), 0, {}
        self._onizleme_bekleyen = set()
        self._cikanlar, self._son_etkin = {}, None
        self._cikis_sayac = araclar.zamanlayici(self, 500)
        self._cikis_sayac.timeout.connect(self._cikis_denetle)
        self.uygulamalarDegisti.connect(self._pencere_eslesme_tazele)
        self._dbus.pencerelerGeldi.connect(self._pencereler_geldi)
        self._dbus.istek.connect(self.istek)
        self._dbus.disBildirim.connect(self.disBildirim)
        self._dbus.disBildirimKapat.connect(self.disBildirimKapat)
        self._dbus.uygulamaMenusu.connect(self._menu_geldi)
        if not bag.registerService(DBUS_ADI):
            print("angora: D-Bus adı alınamadı:", bag.lastError().message())
        bag.registerObject("/Kabuk", self._dbus, QDBusConnection.ExportAllSlots)
        if not MOBIL:
            self._kwin_gosterge = KwinGosterge()
            self._kwin_gosterge.dokunmatik.connect(lambda acik: self.gosterge.emit("dokunmatik", 0, not acik))
            if bag.registerService("org.kde.plasmashell"):
                bag.registerObject("/org/kde/osdService", self._kwin_gosterge, QDBusConnection.ExportAllSlots)
            self._buyuk_harf.connect(lambda acik: self.gosterge.emit("buyukharf", 0, not acik))
            kilit_isigi.Izleyici(self._buyuk_harf.emit).start()
            QTimer.singleShot(300, self._kwin_betigi_yukle)
        elif self._kabuk and self._ayarlar.get("masaustu_kipi") is True:
            self._phoc_kur()
        QTimer.singleShot(1000, self._dbus_sinyalleri)

    # ── Tablette Masaüstü Modu (phoc): pencere listesi ve işlemleri KWin yerine wlr-foreign-toplevel ile ──
    # Dock, menü çubuğu ve Görev Değiştirici aynı Sistem.pencereler biçimini görür. Protokolde konum/boyut yok:
    # pencereler uygulamanın kendi başlık çubuğundan taşınır, kenarından boyutlandırılır (phoc yapar).
    _phoc = None

    def _phoc_kur(self):
        from .wayland_pencere import PencereIzci
        self._phoc = PencereIzci(self)

        def aktar():
            l = [{"id": p["id"], "sinif": p["uygulama"], "masaustu": p["uygulama"], "ad": p["baslik"], "pid": 0,
                  "kucuk": p["kucuk"], "etkin": p["etkin"], "tam": p["tam"], "buyuk": p.get("buyuk", False),
                  "ekran": "", "dikkat": False} for p in self._phoc.liste]
            self._pencereler_geldi(json.dumps(l))
        self._phoc.degisti.connect(aktar)
        # Tablet modunda açılmış (ekranı kaplayan) pencereler serbest bırakılır: masaüstündeki gibi üst üste dururlar
        QTimer.singleShot(1500, self._phoc.buyutmeleriKaldir)

    def _phoc_islem(self, kimlik, ne):
        z = self._phoc
        if ne == "kucult":
            z.kucult(kimlik, True)
        elif ne == "kapat":
            z.kapat(kimlik)
        elif ne == "buyut":
            z.buyut(kimlik)
        elif ne == "tamekran":
            z.tamEkran(kimlik)
        elif ne in ("etkin", "sola", "saga"):
            z.etkinlestir(kimlik)

    def _kwin(self):
        return QDBusInterface("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", QDBusConnection.sessionBus())

    def _betik_calistir(self, metin, ad, kalici=False):
        dizin = os.path.join(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()), "angora")
        os.makedirs(dizin, exist_ok=True)
        yol = os.path.join(dizin, ad + ".js")
        with open(yol, "w") as f:
            f.write(metin)
        k = self._kwin()
        k.call("unloadScript", ad)
        k.call("loadScript", yol, ad)
        k.call("start")
        if not kalici:
            QTimer.singleShot(1500, lambda: self._kwin().call("unloadScript", ad))

    # ── Dokunmatik yüzey hareketleri ───────────────────────────
    def _hareketleri_kur(self):
        """KWin bildirimsel betiği (4 parmak kıstır/aç) + iki parmakla sağ kenar (Bildirim Merkezi)."""
        betik = os.path.join(os.environ.get("ANGORA_KOK", "/usr/share/angora"), "kwin", "hareketler.qml")
        if os.path.exists(betik):
            k = self._kwin()
            k.call("unloadScript", "angora-hareketler")
            k.call("loadDeclarativeScript", betik, "angora-hareketler")
            karo = os.path.join(os.path.dirname(betik), "karo.qml")      # çeyrek karo sona çekilince yarım ekran
            k.call("unloadScript", "angora-karo")
            if os.path.exists(karo):
                k.call("loadDeclarativeScript", karo, "angora-karo")
            k.call("start")
        threading.Thread(target=self._kenar_hareketi, daemon=True).start()

    def _kenar_hareketi(self):
        """İki parmak dokunmatik yüzeyin sağ kenarından sola kaydırılınca Bildirim Merkezi, sol kenarından sağa
        kaydırılınca Bugün açılır; ters yöne kaydırınca kapanır. libinput bunu kaydırma saydığı için ham olaylar okunur
        (yalnızca okuma; aygıt kilitlenmez). Kullanıcının 'input' grubunda olması gerekir."""
        try:
            import select
            import evdev
            from evdev import ecodes as e
        except ImportError:
            return
        aygitlar = {}
        for yol in evdev.list_devices():
            try:
                a = evdev.InputDevice(yol)
                yetenek = a.capabilities()
            except OSError:
                continue
            eksen = dict(yetenek.get(e.EV_ABS, []))
            tuslar = yetenek.get(e.EV_KEY, [])
            if (e.ABS_MT_POSITION_X in eksen and e.BTN_TOOL_DOUBLETAP in tuslar
                    and e.INPUT_PROP_DIRECT not in a.input_props()):          # dokunmatik ekran değil
                bilgi = eksen[e.ABS_MT_POSITION_X]
                aygitlar[a.fd] = {"a": a, "min": bilgi.min, "gen": max(1, bilgi.max - bilgi.min),
                                  "slot": 0, "x": {}, "iki": False, "bas": None, "bitti": False}
            else:
                a.close()
        while aygitlar:
            hazir, _, _ = select.select(list(aygitlar), [], [], 5)
            for fd in hazir:
                d = aygitlar[fd]
                try:
                    olaylar = list(d["a"].read())
                except OSError:
                    aygitlar.pop(fd, None)
                    continue
                for o in olaylar:
                    if o.type == e.EV_ABS:
                        if o.code == e.ABS_MT_SLOT:
                            d["slot"] = o.value
                        elif o.code == e.ABS_MT_TRACKING_ID and o.value < 0:
                            d["x"].pop(d["slot"], None)
                        elif o.code == e.ABS_MT_POSITION_X:
                            d["x"][d["slot"]] = (o.value - d["min"]) / d["gen"]
                    elif o.type == e.EV_KEY and o.code == e.BTN_TOOL_DOUBLETAP:
                        d["iki"], d["bas"], d["bitti"] = bool(o.value), None, False
                    elif o.type == e.EV_SYN and d["iki"] and not d["bitti"] and len(d["x"]) == 2:
                        orta = sum(d["x"].values()) / 2
                        if d["bas"] is None:
                            d["bas"] = orta
                        elif d["bas"] > 0.85 and d["bas"] - orta > 0.12:
                            d["bitti"] = True
                            self.istek.emit("merkez-ac")
                        elif d["bas"] < 0.15 and orta - d["bas"] > 0.12:       # sol kenardan sağa: Bugün
                            d["bitti"] = True
                            self.istek.emit("bugun-ac")
                        elif orta - d["bas"] > 0.22:
                            d["bitti"] = True
                            self.istek.emit("merkez-kapat")
                        elif d["bas"] - orta > 0.22:
                            d["bitti"] = True
                            self.istek.emit("bugun-kapat")

    def _kwin_betigi_yukle(self):
        self._betik_calistir(KWIN_BETIGI, "angora-pencereler", kalici=True)

    def _pencere_eslesme_tazele(self):
        """Uygulama listesi (yeniden) yüklendi: pencere ↔ uygulama eşleşmeleri baştan hesaplanır."""
        if not self._pencereler:
            return
        for p in self._pencereler:
            p["uyg"] = self._uygulama_bul(p)
        self._pencereler = list(self._pencereler)
        self.pencerelerDegisti.emit()

    def _etkin_uygulama_bildir(self):
        """Öne gelen uygulama oturum veri yoluna duyurulur (org.angoraos.Kabuk.UygulamaEtkin): rozet yayınlayan
        hizmetler (ör. cevapsız aramalar) kullanıcı uygulamayı açınca sayıyı sıfırlar."""
        etkin = next((p.get("uyg") for p in self._pencereler if p.get("etkin")), "") or ""
        if etkin == self._son_etkin:
            return
        self._son_etkin = etkin
        if etkin:
            m = QDBusMessage.createSignal("/Kabuk", DBUS_ADI, "UygulamaEtkin")
            m.setArguments([etkin])
            QDBusConnection.sessionBus().send(m)

    def _pencereler_geldi(self, veri):
        try:
            liste = json.loads(veri)
        except ValueError:
            return
        kendi = os.getpid()
        eski = {self.pencereUygulamasi(p) for p in self._pencereler}
        onceki = {p.get("id"): p for p in self._pencereler}
        yeni = []
        for p in liste:
            if not isinstance(p, dict) or p.get("pid") == kendi:
                continue
            p["uyg"] = self._uygulama_bul(p)
            o = onceki.get(p.get("id"))
            if p.get("kucuk"):
                # Küçültülen pencerenin anlık görüntüsü (Dock'un sağında gösterilir); küçültülünce bir kez alınır
                if o and o.get("resim") and o.get("kucuk"):
                    p["resim"] = o["resim"]
                elif not (o and o.get("kucuk")):
                    on = self._kucuk_on.pop(p.get("id"), None)
                    if on and time.monotonic() - on[1] < 5:       # kabuk küçültmeden hemen önce aldı
                        self._kucuk_resimler[p["id"]] = on[0]
                    else:
                        self._kucuk_resim_al(p.get("id"))
                if self._kucuk_resimler.get(p.get("id")):
                    p["resim"] = self._kucuk_resimler[p["id"]]
            elif p.get("id") in self._kucuk_resimler:
                self._kucuk_resim_sil(p["id"])
            yeni.append(p)
        for k in list(self._kucuk_resimler):
            if not any(p.get("id") == k for p in yeni):
                self._kucuk_resim_sil(k)
        for k in set(onceki) - {p.get("id") for p in yeni}:       # kapanan pencerenin Dock önizlemesi kalmasın
            try:
                os.remove(self._onizleme_yolu(k))
            except OSError:
                pass
        if yeni == self._pencereler:      # KWin aynı listeyi arka arkaya gönderebilir
            return
        self._pencereler = yeni
        self._odak_sirala()
        self.pencerelerDegisti.emit()
        self._etkin_uygulama_bildir()
        self._cikis_denetle()
        # Tarayıcı kapandı: Google eşitlemesi çalışırken görünümü değiştirdiyse sonraki açılış yine uyumlu olsun
        if any(TARAYICI.search(k or "") for k in eski - {self.pencereUygulamasi(p) for p in self._pencereler}):
            QTimer.singleShot(4000, lambda: baslat_arka([UYUM, "tarayici"]))
        # Son kullanılanlar: Dock / Launchpad dışından açılan uygulamalar da (yalnız yeni açılan uygulama)
        if eski or self._pencereler:
            for p in self._pencereler:
                k = self.pencereUygulamasi(p)
                if k and k not in eski and p.get("etkin"):
                    self._son_uygulama_ekle(k)

    def _islem(self, kosul, eylem):
        self._betik_calistir(PENCERE_ISLEMI % (kosul, eylem), "angora-islem-" + uuid.uuid4().hex[:8])

    @Slot(str)
    def pencereEtkinlestir(self, kimlik):
        if self._phoc:
            self._phoc.etkinlestir(kimlik)
            return
        self._islem(f'w.internalId.toString() === {json.dumps(kimlik)}',
                    "w.minimized = false; workspace.activeWindow = w;")

    @Slot()
    def kendiniOneGetir(self):
        self._islem(f"w.pid === {os.getpid()}", "w.minimized = false; workspace.activeWindow = w;")

    @Slot(str, str)
    def pencereIslem(self, kimlik, ne):
        if self._phoc:
            self._phoc_islem(kimlik, ne)
            return
        eylem = {"kucult": "w.minimized = true;", "kapat": "w.closeWindow();",
                 "buyut": "workspace.activeWindow = w; workspace.slotWindowMaximize();",
                 "tamekran": "workspace.activeWindow = w; workspace.slotWindowFullScreen();",
                 "sola": "w.minimized = false; workspace.activeWindow = w; workspace.slotWindowQuickTileLeft();",
                 "saga": "w.minimized = false; workspace.activeWindow = w; workspace.slotWindowQuickTileRight();",
                 "etkin": "w.minimized = false; workspace.activeWindow = w;"}.get(ne)
        if not eylem:
            return
        kosul = f'w.internalId.toString() === {json.dumps(kimlik)}'
        if (ne == "kucult" and self._kabuk and hasattr(self, "_kucuk_on")
                and self._ayarlar.get("kucult_simgeye") is not True):
            # Dock'un sağında görünecek anlık görüntü küçültmeden önce alınır (küçülen pencereyi KWin çizmez)
            self._kucuk_resim_al(kimlik, sonra=lambda: self._islem(kosul, eylem))
            return
        self._islem(kosul, eylem)

    def _odak_sirala(self):
        etkin = [p["id"] for p in self._pencereler if p.get("etkin")]
        var_ = {p.get("id") for p in self._pencereler}
        self._odak_sirasi = etkin + [k for k in self._odak_sirasi if k in var_ and k not in etkin]

    @Slot(str, bool)
    def uygulamaOneGetir(self, kimlik, gizleyebilir):
        """Dock tıklaması: uygulamanın ekrandaki pencereleri öne gelir, en son kullanılan etkin olur. Küçültülmüş
        pencereler küçük kalır; hepsi küçültülmüşse yalnız en son kullanılan açılır. Ekrandaki tek pencere zaten
        etkinse küçültülür."""
        p = self.uygulamaPencereleri(kimlik)
        if not p:
            self.baslat(kimlik)
            return
        acik = [x["id"] for x in p if not x.get("kucuk")]
        if gizleyebilir and len(acik) == 1 and any(x.get("etkin") for x in p):
            self.pencereIslem(acik[0], "kucult")
            return
        aday = acik or [x["id"] for x in p]
        hedef = next((k for k in self._odak_sirasi if k in aday), aday[-1])
        if self._phoc:
            for k in [k for k in acik if k != hedef] + [hedef]:
                self._phoc.etkinlestir(k)
            return
        self._betik_calistir(ONE_GETIR_BETIGI % (json.dumps(acik), json.dumps(hedef)),
                             "angora-islem-" + uuid.uuid4().hex[:8])

    @Slot(str)
    def uygulamaGizle(self, kimlik):
        for x in self.uygulamaPencereleri(kimlik):
            self.pencereIslem(x["id"], "kucult")

    # ── Çık (macOS Dock / Cmd+Q) ───────────────────────────────
    # Önce tüm pencereler nazikçe kapatılır (kaydedilmemiş belge varsa uygulama kendisi sorar). Pencereler gidince
    # süreç hâlâ yaşıyorsa (WhatsApp, Telegram, Discord gibi "kapatınca arka planda çalış" uygulamaları) SIGTERM ile
    # gerçekten çıkarılır — başka bir uygulamanın penceresini taşıyan süreç (ör. LibreOffice) hiç öldürülmez.
    # 8 sn sonra pencere hâlâ açık ve uygulama yanıt vermiyorsa kabuk "Çıkmaya Zorla?" diye sorar.
    cikisYanitYok = Signal(str)          # uygulama kimliği

    @Slot(str)
    def uygulamaKapat(self, kimlik):
        pencereler = self.uygulamaPencereleri(kimlik)
        if not pencereler:
            return
        pidler = {int(p.get("pid") or 0) for p in pencereler} - {0, os.getpid()}
        self._cikanlar[kimlik] = {"pidler": pidler, "bas": time.monotonic(), "soruldu": False}
        for x in pencereler:
            self.pencereIslem(x["id"], "kapat")
        self._cikis_sayac.start()

    @Slot(str)
    def uygulamaZorlaKapat(self, kimlik):
        """Dock'ta Alt basılıyken "Çıkmaya Zorla" ya da "Yanıt vermiyor" sorusuna onay."""
        self._cikanlar.pop(kimlik, None)
        self.zorlaCik(kimlik)

    @staticmethod
    def _kendi_surecim(pid):
        try:
            return os.stat(f"/proc/{pid}").st_uid == os.getuid()
        except OSError:
            return False

    def _cikis_denetle(self):
        if not getattr(self, "_cikanlar", None):
            return
        import signal
        simdi = time.monotonic()
        pencereli = {int(p.get("pid") or 0) for p in self._pencereler}
        for kimlik, d in list(self._cikanlar.items()):
            kalan = self.uygulamaPencereleri(kimlik)
            if not kalan:
                # Pencereler kapandı; arka planda kalan süreç (tepsi / "arka planda çalış") gerçekten çıksın
                for pid in d["pidler"]:
                    if pid not in pencereli and self._kendi_surecim(pid):
                        try:
                            os.kill(pid, signal.SIGTERM)
                        except OSError:
                            pass
                self._cikanlar.pop(kimlik, None)
            elif simdi - d["bas"] > 8 and not d["soruldu"]:
                d["soruldu"] = True
                if self.yanitVermiyor(kimlik):
                    self.cikisYanitYok.emit(kimlik)
                    self._cikanlar.pop(kimlik, None)
            elif simdi - d["bas"] > 60:
                self._cikanlar.pop(kimlik, None)        # kullanıcı "Kaydet?" sorusunda vazgeçti: izleme biter
        if not self._cikanlar:
            self._cikis_sayac.stop()

    # ── Küçültülen pencerelerin anlık görüntüsü (Dock'un sağ tarafı) ──
    def _kucuk_dizin(self):
        d = os.path.join(os.environ.get("XDG_RUNTIME_DIR", tempfile.gettempdir()), "angora", "kucuk")
        os.makedirs(d, exist_ok=True)
        return d

    def _kucuk_resim_al(self, pid_, sonra=None):
        """KWin ScreenShot2 CaptureWindow → küçültülüp PNG olarak RAM'deki oturum dizinine yazılır.
        KWin yalnız ekranda çizilen pencerenin karesini verir: kabuk küçültürken (Dock, menü, Cmd+M) kare küçültmeden
        hemen önce alınır (sonra = küçültme işi); başlık çubuğundan küçültülünce küçültme animasyonu sürerken istenir.
        Alınamazsa Dock uygulama simgesini gösterir."""
        on = sonra is not None
        kucult = None
        if on:
            yapildi = []

            def kucult():                     # kare en çok 0,6 sn beklenir; küçültme bir kez yapılır
                if not yapildi:
                    yapildi.append(True)
                    sonra()
            QTimer.singleShot(600, kucult)
        if not pid_ or pid_ in self._kucuk_bekleyen:
            if kucult:
                kucult()
            return
        self._kucuk_bekleyen.add(pid_)
        yol = os.path.join(self._kucuk_dizin(), re.sub(r"[^0-9A-Za-z-]", "", pid_) + ".png")

        def bitti(sonuc):
            self._kucuk_bekleyen.discard(pid_)
            if sonuc:
                self._kucuk_sira += 1
                adres = "file://" + sonuc + "?" + str(self._kucuk_sira)
                if on:
                    self._kucuk_on[pid_] = (adres, time.monotonic())
                else:
                    self._kucuk_resim_koy(pid_, adres)
            if kucult:
                kucult()
        arka(lambda: self._pencere_karesi(pid_, yol), bitti)

    @staticmethod
    def _pencere_karesi(pid_, yol):
        """Pencerenin küçük görüntüsünü yola yazar (arka iş parçacığında); alınamazsa None."""
        from .ekran_arka import kwin_yakala
        r, _ = kwin_yakala("CaptureWindow", pid_, secenek={"include-decoration": True, "include-shadow": False})
        if r.isNull() or r.width() < 8 or r.height() < 8:
            return None
        r = r.scaled(320, 320, Qt.KeepAspectRatio, Qt.SmoothTransformation)
        # Tamamen saydam kare (pencere çizilemedi) → simgeye düş
        if all(QColor.fromRgba(r.pixel(int(r.width() * x), int(r.height() * y))).alpha() == 0
               for x in (0.25, 0.5, 0.75) for y in (0.25, 0.5, 0.75)):
            return None
        return yol if r.save(yol, "PNG") else None

    def _onizleme_yolu(self, k):
        return os.path.join(self._kucuk_dizin(), "onizleme-" + re.sub(r"[^0-9A-Za-z-]", "", k or "") + ".png")

    # Dock önizlemesi: simgenin üstünde beklenince uygulamanın ekrandaki pencereleri (küçültülmüşlerin görüntüsü zaten var)
    dockOnizlemeHazir = Signal(str, str)            # pencere, resim (file://…)

    @Slot(str)
    def dockOnizlemeIste(self, kimlik):
        if self._phoc:
            return
        for x in self.uygulamaPencereleri(kimlik):
            k = x.get("id")
            if x.get("kucuk") or not k or k in self._onizleme_bekleyen:
                continue
            self._onizleme_bekleyen.add(k)
            yol = self._onizleme_yolu(k)

            def bitti(sonuc, k=k):
                self._onizleme_bekleyen.discard(k)
                if sonuc:
                    self._kucuk_sira += 1
                    self.dockOnizlemeHazir.emit(k, "file://" + sonuc + "?" + str(self._kucuk_sira))
            arka(lambda k=k, yol=yol: self._pencere_karesi(k, yol), bitti)

    def _kucuk_resim_koy(self, pid_, adres):
        self._kucuk_resimler[pid_] = adres
        degisti = False
        for p in self._pencereler:
            if p.get("id") == pid_ and p.get("kucuk"):
                p["resim"] = adres
                degisti = True
        if degisti:
            self._pencereler = list(self._pencereler)
            self.pencerelerDegisti.emit()

    def _kucuk_resim_sil(self, pid_):
        adres = self._kucuk_resimler.pop(pid_, "")
        if adres:
            try:
                os.remove(adres[7:].split("?", 1)[0])
            except OSError:
                pass

    @Slot(str, result="QVariantList")
    def uygulamaPencereleri(self, kimlik):
        return [p for p in self._pencereler if self.pencereUygulamasi(p) == kimlik]

    @Slot("QVariantMap", result=str)
    def pencereUygulamasi(self, p):
        """Pencerenin ait olduğu .desktop kimliği (pencere listesi gelince bir kez hesaplanır)."""
        return p.get("uyg") or self._uygulama_bul(p)

    def _uygulama_bul(self, p):
        """Eşleştirme sırası: Wayland app_id / desktopFileName → WM sınıfı → .desktop StartupWMClass →
        kimliğin son parçası ("org.gnome.Console" ↔ "console", "angora-mesajlar" ↔ "mesajlar"). Bulunamazsa
        pencerenin kendi adı kullanılır (Dock'ta geçici simge olarak görünür)."""
        masaustu = re.sub(r"\.desktop$", "", os.path.basename(p.get("masaustu", "") or ""))
        sinif = p.get("sinif", "") or ""
        kimlikler = {u["id"]: u for u in self._uygulamalar}
        for a in (masaustu, sinif, sinif.lower()):
            if a and a in kimlikler:
                return a
        if sinif:
            s = sinif.lower()
            for u in self._uygulamalar:
                if u.get("wmclass") and u["wmclass"].lower() == s:
                    return u["id"]
            # Yalnız tam parça eşleşmesi: "angora-dosyalar" ↔ "dosyalar" evet, "notlar" ↔ "dosyalar" hayır
            for u in self._uygulamalar:
                k = u["id"].lower()
                if k.endswith("." + s) or k.endswith("-" + s):
                    return u["id"]
        return masaustu or sinif or ""

    # ── Giriş bölgesi (layer-shell pencerelerinde tıklanabilir alan) ──
    @Slot(QObject, int, int, int, int)
    def maske(self, pencere, x, y, en, boy):
        pencere.setMask(QRegion(QRect(x, y, en, boy)))

    @Slot(QObject)
    def maskeKaldir(self, pencere):
        pencere.setMask(QRegion())

    def _bildirim_servisi(self, yontem, nid, deger):
        mesaj = QDBusMessage.createMethodCall("org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                                              "org.angoraos.Bildirim", yontem)
        mesaj.setArguments([str(nid), str(deger)])
        QDBusConnection.sessionBus().send(mesaj)     # yanıt beklenmez

    @Slot(str, str)
    def bildirimEylem(self, nid, anahtar):
        """Kart ya da düğmesine tıklandı: uygulamaya ActionInvoked, ardından kapanır."""
        self._bildirim_servisi("Eylem", nid, anahtar)
        self._bildirim_servisi("Kapandi", nid, 2)

    @Slot(str, int)
    def bildirimKapandi(self, nid, neden):
        """neden: 1 süre doldu, 2 kullanıcı kapattı"""
        self._bildirim_servisi("Kapandi", nid, neden)

    @Slot(str, str)
    def bildir(self, baslik, govde):
        self.bildirim.emit(baslik, govde, "")

    @Slot(str, str)
    def bildirimYanit(self, nid, metin):
        """Bildirimdeki "Yanıtla" alanı (KDE inline-reply): metin uygulamaya NotificationReplied ile gider."""
        self._bildirim_servisi("Yanit", nid, metin)

    # ── Kabuk ek işleri: zorla çık, son kullanılanlar, hakkında, girişte aç, medya, klavye ışığı, rozetler ──
    @Slot()
    def doseMenuIste(self):
        self._betik_calistir(DOSE_BETIGI, "angora-dose-" + uuid.uuid4().hex[:8])

    @Slot(str, result=str)
    def pencereUygulamaKimligi(self, pencere):
        for p in self._pencereler:
            if p.get("id") == pencere:
                return self.pencereUygulamasi(p)
        return ""

    @Slot(str, result=bool)
    def zorlaCik(self, kimlik):
        """Uygulamanın tüm süreçleri SIGKILL ile kapatılır (yanıt vermeyen uygulama). Yalnız kullanıcının süreçleri."""
        import signal
        pidler = {int(p.get("pid") or 0) for p in self.uygulamaPencereleri(kimlik)} - {0, os.getpid()}
        oldu = False
        for pid in pidler:
            try:
                if os.stat(f"/proc/{pid}").st_uid != os.getuid():
                    continue
                os.kill(pid, signal.SIGKILL)
                oldu = True
            except OSError:
                pass
        if oldu:
            sesler.cal("zorla-cik")
        return oldu

    @Slot(str, result=bool)
    def yanitVermiyor(self, kimlik):
        """Süreç "D"/"T" durumunda ya da KWin pencereyi yanıt vermiyor saydıysa (başlıkta "(Yanıt Vermiyor)")."""
        for p in self.uygulamaPencereleri(kimlik):
            if "(Yanıt Vermiyor)" in (p.get("ad") or "") or "(Not Responding)" in (p.get("ad") or ""):
                return True
            try:
                with open(f"/proc/{int(p.get('pid') or 0)}/stat") as f:
                    if f.read().rsplit(")", 1)[1].split()[0] in ("T", "Z"):
                        return True
            except (OSError, IndexError, ValueError):
                pass
        return False

    def _son_uygulama_ekle(self, kimlik):
        if not kimlik or kimlik in ("launchpad", "cop", "indirilenler") or not self.uygulama(kimlik):
            return
        son = [k for k in (self._ayarlar.get("son_uygulamalar") or []) if k != kimlik]
        son = [kimlik] + son[:9]
        if son != self._ayarlar.get("son_uygulamalar"):
            self.ayarla("son_uygulamalar", son)

    @Slot(result="QVariantMap")
    def sonKullanilanlar(self):
        """Apple menüsü → Son Kullanılanlar: son açılan uygulamalar (Angora kaydı) ve son belgeler
        (freedesktop recently-used.xbel; tüm GTK/Qt uygulamaları yazar). Var olmayan dosyalar atlanır."""
        uyg = []
        for k in self._ayarlar.get("son_uygulamalar") or []:
            u = self.uygulama(k)
            if u:
                uyg.append({"id": k, "ad": u.get("ad", k), "simge": u.get("simge", "")})
            if len(uyg) >= 8:
                break
        belgeler = []
        try:
            import xml.etree.ElementTree as ET
            from urllib.parse import unquote, urlparse
            kok = ET.parse(os.path.expanduser("~/.local/share/recently-used.xbel")).getroot()
            ogeler = sorted(kok.findall("bookmark"), key=lambda b: b.get("visited") or b.get("modified") or "", reverse=True)
            for b in ogeler:
                adres = b.get("href", "")
                if not adres.startswith("file://"):
                    continue
                yol = unquote(urlparse(adres).path)
                if not os.path.isfile(yol) or any(x["yol"] == yol for x in belgeler):
                    continue
                belgeler.append({"yol": yol, "ad": os.path.basename(yol), "simge": "|".join(_mime_simgesi(yol))})
                if len(belgeler) >= 10:
                    break
        except (OSError, ValueError, SyntaxError):   # ET.ParseError, SyntaxError'ın alt sınıfı
            pass
        return {"uygulamalar": uyg, "belgeler": belgeler}

    @Slot()
    def sonKullanilanlariTemizle(self):
        self.ayarla("son_uygulamalar", [])
        yol = os.path.expanduser("~/.local/share/recently-used.xbel")
        try:
            with open(yol, "w", encoding="utf-8") as f:
                f.write('<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0"\n'
                        '      xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks"\n'
                        '      xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info"\n></xbel>\n')
        except OSError:
            pass

    @Slot(str, result="QVariantMap")
    def uygulamaBilgisi(self, kimlik):
        """"X Hakkında" penceresi: ad, açıklama, sürüm (paket yöneticisinden), paket adı, telif/lisans bilgisi yoksa boş."""
        u = self.uygulama(kimlik)
        if not u:
            return {}
        bilgi = {"ad": u.get("ad", kimlik), "simge": u.get("simge", ""), "aciklama": u.get("aciklama", "") or u.get("yorum", ""),
                 "surum": "", "paket": "", "kaynak": ""}
        yol = u.get("yol", "")
        if "/flatpak/" in yol:
            uid = os.path.basename(yol)[:-8]
            k, c = calistir(["flatpak", "info", uid], zaman=5)
            m = re.search(r"^\s*(?:Version|Sürüm):\s*(\S+)", c, re.M)
            bilgi.update({"surum": m.group(1) if m else "", "paket": uid, "kaynak": "Flatpak"})
        elif yol:
            k, c = calistir(["dpkg-query", "-S", os.path.realpath(yol)], zaman=5)
            if k == 0 and ":" in c:
                paket = c.split(":", 1)[0].strip().split(",")[0]
                k2, c2 = calistir(["dpkg-query", "-W", "-f", "${Version}", paket], zaman=5)
                bilgi.update({"paket": paket, "surum": re.sub(r"^\d+:", "", c2.strip()) if k2 == 0 else "", "kaynak": "Debian paketi"})
            elif os.path.basename(yol).startswith("angora-"):
                bilgi.update({"surum": self._durum.get("surum", ""), "kaynak": "AngoraOS"})
        return bilgi

    def _otobaslat_yolu(self, kimlik):
        return os.path.join(os.path.expanduser("~/.config/autostart"), kimlik + ".desktop")

    @Slot(str, result=bool)
    def giristeAcik(self, kimlik):
        y = self._otobaslat_yolu(kimlik)
        try:
            with open(y, encoding="utf-8") as f:
                icerik = f.read()
            return not re.search(r"^(Hidden=true|X-GNOME-Autostart-enabled=false)", icerik, re.M)
        except OSError:
            return False

    @Slot(str, bool)
    def giristeAc(self, kimlik, ac):
        """Dock → Seçenekler → Girişte Aç: ~/.config/autostart'a .desktop kopyası (Görev Yöneticisi de buradan okur)."""
        u, y = self.uygulama(kimlik), self._otobaslat_yolu(kimlik)
        try:
            if ac and u and u.get("yol"):
                os.makedirs(os.path.dirname(y), exist_ok=True)
                with open(u["yol"], encoding="utf-8") as f:
                    icerik = f.read()
                icerik = re.sub(r"^(Hidden|X-GNOME-Autostart-enabled)=.*\n?", "", icerik, flags=re.M)
                with open(y, "w", encoding="utf-8") as f:
                    f.write(icerik)
            elif not ac and os.path.exists(y):
                os.remove(y)
        except OSError as e:
            self.bildirim.emit("Girişte açma ayarlanamadı", str(e), "dialog-warning")

    # Şimdi Çalıyor (Denetim Merkezi): playerctl / MPRIS, yalnızca panel açıkken okunur
    medyaDegisti = Signal("QVariantMap")

    @Slot()
    def medyaOku(self):
        from .widget_arka import _muzik
        arka(lambda: _muzik({}), lambda m: self.medyaDegisti.emit(m or {"var": False}))

    @Slot(str, str)
    def medyaKomut(self, oyuncu, komut):
        if komut not in ("play-pause", "next", "previous"):
            return

        def is_():
            calistir(["playerctl"] + (["-p", oyuncu] if oyuncu else []) + [komut], zaman=3)
            time.sleep(0.25)
            from .widget_arka import _muzik
            return _muzik({})
        arka(is_, lambda m: self.medyaDegisti.emit(m or {"var": False}))

    @Slot(int)
    def klavyeIsigiAyarla(self, deger):
        deger = max(0, min(100, int(deger)))
        self._durum_ekle({"klavyeIsigi": deger})
        arka_isik.klavye.yaz(deger)

    # Klavye düzeni göstergesi (menü çubuğu): KWin'in org.kde.keyboard arayüzü; değişince sinyalle tazelenir
    klavyeDegisti = Signal()
    klavyeDuzeni = Property("QVariantMap", lambda s: getattr(s, "_klavye", {"liste": [], "etkin": -1}), notify=klavyeDegisti)

    def _klavye_oku(self):
        def is_():
            k, c = calistir(["busctl", "--user", "--json=short", "call", "org.kde.keyboard", "/Layouts",
                             "org.kde.KeyboardLayouts", "getLayoutsList"], zaman=3)
            k2, c2 = calistir(["busctl", "--user", "--json=short", "call", "org.kde.keyboard", "/Layouts",
                               "org.kde.KeyboardLayouts", "getLayout"], zaman=3)
            try:
                liste = [{"kisa": str(x[0]).upper()[:3], "ad": str(x[2] or x[0])} for x in json.loads(c)["data"][0]] if k == 0 else []
                etkin = int(json.loads(c2)["data"][0]) if k2 == 0 else -1
            except (ValueError, KeyError, IndexError, TypeError):
                return None
            return {"liste": liste, "etkin": etkin}

        def bitti(d):
            if d is not None and d != getattr(self, "_klavye", None):
                self._klavye = d
                self.klavyeDegisti.emit()
        arka(is_, bitti)

    @Slot(int)
    def klavyeDuzeniSec(self, i):
        arka(lambda: calistir(["busctl", "--user", "call", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts",
                               "setLayout", "u", str(int(i))], zaman=3), lambda _: self._klavye_oku())

    # ── Uygulama menüleri (menü çubuğunda Dosya / Düzen / Görünüm …) ──
    # Angora QML uygulamaları Pencere.qml "menuler" ile bildirir (calistir.py → D-Bus Menu); tıklanan öğe
    # org.angoraos.Uygulama.<ad> / MenuEylem("i/j") ile uygulamaya geri iletilir.
    uygulamaMenuleriDegisti = Signal()
    uygulamaMenuleri = Property("QVariantMap", lambda s: getattr(s, "_menuler", {}), notify=uygulamaMenuleriDegisti)

    def _menu_geldi(self, kimlik, veri):
        try:
            liste = json.loads(veri) if veri else []
        except ValueError:
            return
        if not isinstance(liste, list) or not re.fullmatch(r"angora-[\w-]+", kimlik or ""):
            return
        m = dict(getattr(self, "_menuler", {}))
        if liste:
            m[kimlik] = liste[:12]
        else:
            m.pop(kimlik, None)
        self._menuler = m
        self.uygulamaMenuleriDegisti.emit()

    @Slot(str, str)
    def menuEylem(self, kimlik, yol):
        if not kimlik.startswith("angora-"):
            return
        msj = QDBusMessage.createMethodCall("org.angoraos.Uygulama." + kimlik[7:], "/", "org.angoraos.Uygulama", "MenuEylem")
        msj.setArguments([yol])
        QDBusConnection.sessionBus().send(msj)

    # Dock rozetleri: com.canonical.Unity.LauncherEntry (Firefox, Thunderbird, Telegram, Discord, Signal, Element…
    # gönderir; Angora'nın kendi uygulamaları da). Desteklenen alanlar: count, count-visible, progress,
    # progress-visible, urgent. Gönderen uygulama veri yolundan ayrılınca (çıkınca) rozeti de kalkar — macOS gibi;
    # zamanlayıcıyla kısa süre çalışıp çıkan Angora hizmetleri "x-angora-kalici" ile rozeti kalıcı bırakır.
    # Ayarlar → Bildirimler'de uygulama bazında "Rozet" kapatılabilir (ayar: rozet_kapali = [kimlik, …]).
    rozetlerDegisti = Signal()

    def _rozetler(self):
        """{ uygulama kimliği: {sayi (0 = rozet yok), ilerleme (-1 = yok, 0..1), acil} }"""
        kapali = set(self._ayarlar.get("rozet_kapali") or [])
        sonuc = {}
        for k, v in getattr(self, "_rozet_ham", {}).items():
            if k in kapali:
                continue
            sayi = int(v.get("count", 0)) if v.get("visible") else 0
            ilerleme = float(v.get("progress", 0)) if v.get("pvisible") else -1
            if sayi > 0 or ilerleme >= 0 or v.get("urgent"):
                sonuc[k] = {"sayi": max(0, sayi), "ilerleme": ilerleme, "acil": bool(v.get("urgent"))}
        return sonuc

    rozetler = Property("QVariantMap", _rozetler, notify=rozetlerDegisti)

    ROZET_GORULEN = os.path.expanduser("~/.local/state/angora/rozet-uygulamalar.json")

    def _rozet_kimligi(self, uri):
        """application://org.telegram.desktop.desktop → org.telegram.desktop; kurulu uygulamanın kimliğine eşlenir
        (firefox → firefox-esr gibi farklı adlandırmalar için pencere eşleştirmesinin aynı kuralları)."""
        k = re.sub(r"\.desktop$", "", re.sub(r"^application://", "", str(uri or "")))
        k = os.path.basename(k)
        if not k or self.uygulama(k):
            return k
        bulunan = self._uygulama_bul({"masaustu": k, "sinif": k})
        if bulunan and self.uygulama(bulunan):
            return bulunan
        # "firefox" ↔ "firefox-esr": tek bir kurulu uygulama bu adla başlıyorsa o
        aday = [u["id"] for u in self._uygulamalar if u["id"].lower().startswith(k.lower() + "-")]
        return aday[0] if len(aday) == 1 else k

    def _rozet_geldi(self, uri, ozellik, gonderen=""):
        kimlik = self._rozet_kimligi(uri)
        if not kimlik:
            return
        ham = getattr(self, "_rozet_ham", {})
        d = dict(ham.get(kimlik, {"count": 0, "visible": False}))
        try:
            if "count" in ozellik:
                d["count"] = max(0, int(ozellik.get("count") or 0))
            if "count-visible" in ozellik:
                d["visible"] = bool(ozellik.get("count-visible"))
            if "progress" in ozellik:
                d["progress"] = max(0.0, min(1.0, float(ozellik.get("progress") or 0)))
            if "progress-visible" in ozellik:
                d["pvisible"] = bool(ozellik.get("progress-visible"))
            if "urgent" in ozellik:
                d["urgent"] = bool(ozellik.get("urgent"))
        except (TypeError, ValueError):
            return
        d["kalici"] = bool(ozellik.get("x-angora-kalici", d.get("kalici", False)))
        if gonderen:
            d["gonderen"] = gonderen
            if not d["kalici"] and getattr(self, "_rozet_izci", None) is not None:
                self._rozet_izci.addWatchedService(gonderen)
        if d != ham.get(kimlik):
            self._rozet_ham = dict(ham, **{kimlik: d})
            self.rozetlerDegisti.emit()
        if d.get("visible") and d.get("count", 0) > 0:
            self._rozet_gorulen_ekle(kimlik)

    def _rozet_gonderen_gitti(self, ad):
        """Rozet yayınlayan uygulama çıktı: geçici rozetleri (sayı, ilerleme, sıçrama) kalkar."""
        ham = getattr(self, "_rozet_ham", {})
        kalan = {k: v for k, v in ham.items() if v.get("kalici") or v.get("gonderen") != ad}
        if getattr(self, "_rozet_izci", None) is not None:
            self._rozet_izci.removeWatchedService(ad)
        if len(kalan) != len(ham):
            self._rozet_ham = kalan
            self.rozetlerDegisti.emit()

    def _rozet_gorulen_ekle(self, kimlik):
        gorulen = getattr(self, "_rozet_gorulen", None)
        if gorulen is None:
            gorulen = self._rozet_gorulen = set(self._rozet_gorulen_oku())
        if kimlik in gorulen:
            return
        gorulen.add(kimlik)
        try:
            os.makedirs(os.path.dirname(self.ROZET_GORULEN), exist_ok=True)
            with open(self.ROZET_GORULEN + ".yeni", "w", encoding="utf-8") as f:
                json.dump(sorted(gorulen), f)
            os.replace(self.ROZET_GORULEN + ".yeni", self.ROZET_GORULEN)
        except OSError:
            pass

    def _rozet_gorulen_oku(self):
        try:
            with open(self.ROZET_GORULEN, encoding="utf-8") as f:
                l = json.load(f)
            return [str(x) for x in l] if isinstance(l, list) else []
        except (OSError, ValueError):
            return []

    # Rozet gösterebilen uygulamalar (Ayarlar → Bildirimler): Angora'nın rozet yayınlayan uygulamaları + bugüne
    # kadar rozet göndermiş kurulu uygulamalar
    KENDI_ROZETLI = ["angora-mesajlar", "angora-hatirlatici", "angora-ayarlar"]

    @Slot(result="QVariantList")
    def rozetUygulamalari(self):
        sonuc, var_ = [], set()
        for k in self.KENDI_ROZETLI + self._rozet_gorulen_oku():
            u = self.uygulama(k)
            if k in var_ or not u:
                continue
            var_.add(k)
            sonuc.append({"id": k, "ad": u.get("ad", k), "simge": u.get("simge", "")})
        return sonuc

    # Yazılım Güncelleme: bekleyen güncelleme sayısı Ayarlar simgesinde (macOS gibi). Sayıyı güncelleme hizmeti
    # (angora-guncelleme denetle) /var/lib/angora/guncelleme/durum.json'a yazar; kabuk yalnız okur.
    GUNCELLEME_DURUM = "/var/lib/angora/guncelleme/durum.json"

    def _guncelleme_rozeti(self, *_):
        try:
            with open(self.GUNCELLEME_DURUM, encoding="utf-8") as f:
                d = json.load(f)
            n = (int((d.get("angora") or {}).get("sayi", 0)) + int((d.get("sistem") or {}).get("sayi", 0))
                 + len(d.get("magaza") or []) + len(d.get("aygit") or []))
            # Yeni sürüm ya da biten destek de bir sayılır (macOS'taki gibi Ayarlar'da bekler)
            n += 1 if (d.get("surum") or {}).get("durum") in ("yukseltme", "eol-yakin", "eol") else 0
        except (OSError, ValueError, TypeError, AttributeError):
            n = 0
        self._rozet_geldi("application://angora-ayarlar.desktop",
                          {"count": n, "count-visible": n > 0, "x-angora-kalici": True})
        dizin = os.path.dirname(self.GUNCELLEME_DURUM)
        if os.path.isdir(dizin) and dizin not in self._guncelleme_izci.directories():
            self._guncelleme_izci.addPath(dizin)
        if os.path.isfile(self.GUNCELLEME_DURUM) and self.GUNCELLEME_DURUM not in self._guncelleme_izci.files():
            self._guncelleme_izci.addPath(self.GUNCELLEME_DURUM)

    def _dbus_sinyalleri(self):
        """Unity rozetleri ve klavye düzeni değişimi: oturum veri yolundaki sinyaller."""
        from PySide6.QtDBus import QDBusServiceWatcher
        bag = QDBusConnection.sessionBus()
        self._alici = _SinyalAlici(self)
        self._rozet_izci = QDBusServiceWatcher(self)
        self._rozet_izci.setConnection(bag)
        self._rozet_izci.setWatchMode(QDBusServiceWatcher.WatchForUnregistration)
        self._rozet_izci.serviceUnregistered.connect(self._rozet_gonderen_gitti)
        # "1" = SLOT() öneki; a{sv} → dict. Son parametre QDBusMessage: gönderenin veri yolu adı (çıkınca rozet kalkar)
        if not bag.connect("", "", "com.canonical.Unity.LauncherEntry", "Update", self._alici,
                           "1rozetMesaj(QString,QVariantMap,QDBusMessage)"):
            bag.connect("", "", "com.canonical.Unity.LauncherEntry", "Update", self._alici, "1rozet(QString,QVariantMap)")
        bag.connect("org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts", "layoutChanged", self._alici, "1klavye(QDBusMessage)")
        bag.connect("org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts", "layoutListChanged", self._alici, "1klavye(QDBusMessage)")
        self.ayarlarDegisti.connect(self.rozetlerDegisti)        # Ayarlar → Bildirimler → Rozet anahtarı
        self._guncelleme_izci = QFileSystemWatcher(self)
        self._guncelleme_izci.directoryChanged.connect(self._guncelleme_rozeti)
        self._guncelleme_izci.fileChanged.connect(self._guncelleme_rozeti)
        self._guncelleme_rozeti()
        self._klavye_oku()


class _SinyalAlici(QObject):
    def __init__(self, sistem):
        super().__init__(sistem)
        self._s = sistem

    @Slot(str, "QVariantMap")
    def rozet(self, uri, ozellik):
        self._s._rozet_geldi(uri, dict(ozellik or {}))

    @Slot(str, "QVariantMap", QDBusMessage)
    def rozetMesaj(self, uri, ozellik, mesaj):
        self._s._rozet_geldi(uri, dict(ozellik or {}), mesaj.service())

    @Slot(QDBusMessage)
    def klavye(self, _m):
        self._s._klavye_oku()
