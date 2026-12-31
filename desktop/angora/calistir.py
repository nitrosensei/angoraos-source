"""Angora QML uygulamalarını başlatır.
Kullanım: python3 -m angora.calistir <kabuk|ayarlar|dosyalar|magaza|kurulum|yardimci|kilit|emoji> [argümanlar]"""
import os
import signal
import sys

os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
os.environ.setdefault("QT_QPA_PLATFORM", "wayland;xcb")
# Sesli Anlatım (Orca, AT-SPI) kabuğu ve uygulamaları her zaman okuyabilsin: sonradan açılsa da yeniden başlatma gerekmez
os.environ.setdefault("QT_LINUX_ACCESSIBILITY_ALWAYS_ON", "1")
# AngoraOS Mobile (libhybris + PowerVR sürücüsü): Qt'nin derlenmiş gölgelendirici disk önbelleği bu sürücüde bozuk
# geri yükleniyor: dokulu/yuvarlak her şey sarı-yeşil-kırmızı-siyah desene dönüyor, simge ve yazılar kayboluyordu.
# Önbellek temiz başlasa da aynı oturumda yeniden bozulabildi (2026-11-15 iki kez denendi), kapalıyken her seferinde
# doğru. Bedeli: her açılışta gölgelendiriciler yeniden derlenir. Derinlik tamponu kapatma ilk teşhisten kalma, zararsız.
if os.environ.get("ANGORA_MOBIL") == "1":
    os.environ.setdefault("QT_DISABLE_SHADER_DISK_CACHE", "1")
    os.environ.setdefault("QSG_RHI_DISABLE_DISK_CACHE", "1")
    os.environ.setdefault("QSG_NO_DEPTH_BUFFER", "1")

from PySide6.QtCore import QObject, Signal, Slot, Property, ClassInfo, Qt, QUrl, QTimer
from PySide6.QtGui import QGuiApplication, QIcon, QFont
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtDBus import QDBusConnection, QDBusInterface, QDBusMessage

from . import araclar
from .servis import Sistem, SimgeSaglayici
from .dosya import Dosya

KOK = os.environ.get("ANGORA_KOK", "/usr/share/angora")
ADLAR = {"kabuk": "Angora Kabuk", "ayarlar": "Sistem Ayarları", "dosyalar": "Dosyalar", "magaza": "Mağaza",
         "kurulum": "AngoraOS Kurulum", "yardimci": "Kurulum Yardımcısı", "kilit": "Kilit",
         "emoji": "Emoji ve Simgeler", "memoji": "Memoji Stüdyosu", "gorev": "Görev Yöneticisi",
         "yedek": "Yedekleme", "ekran": "Ekran Alıntısı",
         "muzik": "Müzik", "ev": "Ev", "uzak": "Uzak Masaüstü",
         "kisiler": "Kişiler", "mesajlar": "Mesajlar", "anahtar": "Anahtar Zinciri",
         "takvim": "Takvim", "hatirlatici": "Hatırlatıcılar", "notlar": "Notlar",
         "whatsapp": "WhatsApp", "metin": "Metin Düzenleyici", "sorun": "Sorun Raporu", "geri": "Uygulamaları Geri Yükle",
         "performans": "Performans", "saat": "Saat", "hesap": "Hesap Makinesi", "kamera": "Kamera",
         "fotograflar": "Fotoğraflar", "kalem": "Angora Kalem", "webuyg": "Web Uygulaması",
         "windows": "Windows Programı", "appimage": "AppImage",
         "tasi": "Windows'tan Taşı", "gorusme": "Görüşme", "telefon-kurtarma": "Telefon Kurtarma"}
# Dosya başına ayrı pencere açan uygulamalar: tek kopya kuralı yok (iki .exe'ye çift tıklanınca iki pencere)
COKLU = {"windows", "appimage"}
# Mağaza'dan ayrı paketle kurulan Angora uygulamaları (ör. angora-posta): <EKLER>/<ad>/{ek.json, Ana.qml, Python paketi}
EKLER = os.environ.get("ANGORA_EKLER", "/usr/share/angora-ekler")


def ek_oku(ad):
    """Ek uygulamanın künyesi (ek.json) ya da None. Ad yalnız küçük harf, rakam ve tire: dizin dışına çıkılamaz."""
    import json
    if ad in ADLAR or not ad or not all(c in "abcdefghijklmnopqrstuvwxyz0123456789-" for c in ad):
        return None
    try:
        with open(os.path.join(EKLER, ad, "ek.json"), encoding="utf-8") as f:
            e = json.load(f)
    except (OSError, ValueError):
        return None
    return dict(e, dizin=os.path.join(EKLER, ad)) if isinstance(e, dict) and e.get("ad") else None


@ClassInfo({"D-Bus Interface": "org.angoraos.Uygulama"})
class Tekil(QObject):
    """Aynı uygulama ikinci kez açılınca ilk kopyayı öne getirir."""
    istendi = Signal("QStringList")
    menuEylemi = Signal(str)

    @Slot("QStringList")
    def Goster(self, argumanlar):
        self.istendi.emit(argumanlar)

    @Slot(str)
    def MenuEylem(self, yol):
        """Kabuk menü çubuğunda tıklanan uygulama menüsü öğesi ("menü sırası/öğe sırası")."""
        self.menuEylemi.emit(yol)


class Uygulama(QObject):
    argumanlarDegisti = Signal()
    istendi = Signal("QStringList")

    def __init__(self, ad, argumanlar):
        super().__init__()
        self._ad = ad
        self._arg = argumanlar

    argumanlar = Property("QStringList", lambda s: s._arg, notify=argumanlarDegisti)
    ad = Property(str, lambda s: s._ad, constant=True)
    menuEylemi = Signal(str)

    @Slot(str)
    def menuBildir(self, veri):
        """Pencere.qml menüleri (JSON) → kabuk menü çubuğu (org.angoraos.Kabuk.Menu). Kabuk yoksa sessizce geçer."""
        msj = QDBusMessage.createMethodCall("org.angoraos.Kabuk", "/Kabuk", "org.angoraos.Kabuk", "Menu")
        msj.setArguments(["angora-" + self._ad, veri])
        QDBusConnection.sessionBus().send(msj)

    @Slot()
    def cik(self):
        QGuiApplication.quit()


# ── Pencere kuralları: tablet ↔ Masaüstü Modu (phoc + GTK/Chromium uygulamaları) ──
# Tablet: her pencere ekranı kaplar (phoc auto-maximize), pencere düğmesi yok (iPad gibi; uygulama değiştiriciden
# kapanır), Chrome dokunmatik araç çubuğuyla açılır. Masaüstü: pencereler serbest, düğmeler solda trafik ışığı düzeninde
# (bizim Pencere.qml ile aynı yer ve sıra), Chrome normal araç çubuğuyla. Chrome bayrakları açılışta okunur: kip
# değişince bir sonraki Chrome açılışında geçerli olur.
DUGME_DUZENI = {True: "close,minimize,maximize:", False: ":"}
CHROME_BAYRAK_DOSYALARI = ["~/.var/app/com.google.Chrome/config/chrome-flags.conf", "~/.config/chrome-flags.conf",
                           "~/.var/app/org.chromium.Chromium/config/chromium-flags.conf", "~/.config/chromium-flags.conf"]
CHROME_ISARET = "# angora-pencere-kipi"


def _chrome_bayraklari(masaustu):
    satirlar = ["--ozone-platform-hint=auto",
                "--top-chrome-touch-ui=" + ("disabled" if masaustu else "enabled")]
    # Koyu görünüm: ayar portalı arka ucumuz (angora-uygulama-uyum portal) kuruluysa Chrome sistemin koyu/açık
    # seçimini ve değişikliğini portaldan canlı alır; --force-dark-mode yalnız portal yokken (sabit, açılışta okunur)
    if (not os.path.exists("/usr/share/xdg-desktop-portal/portals/angora.portal")
            and araclar.ayar_oku().get("koyu", True) is not False):
        satirlar.append("--force-dark-mode")
    for yol in CHROME_BAYRAK_DOSYALARI:
        yol = os.path.expanduser(yol)
        # Yalnız tarayıcı kuruluysa (yapılandırma dizini varsa) yazılır; kullanıcının kendi satırları korunur
        if not os.path.isdir(os.path.dirname(yol)) or (yol.startswith(os.path.expanduser("~/.config/"))
                                                        and not os.path.isdir(os.path.expanduser("~/.config/google-chrome"))
                                                        and not os.path.isdir(os.path.expanduser("~/.config/chromium"))):
            continue
        try:
            with open(yol, encoding="utf-8") as f:
                eski = [s.rstrip("\n") for s in f if not s.rstrip("\n").endswith(CHROME_ISARET)]
        except OSError:
            eski = []
        yeni = eski + [s + "  " + CHROME_ISARET for s in satirlar]
        try:
            with open(yol + ".angora", "w", encoding="utf-8") as f:
                f.write("\n".join(yeni) + "\n")
            os.replace(yol + ".angora", yol)
        except OSError:
            pass


def pencere_kipi_uygula(masaustu):
    import subprocess
    for komut in (["gsettings", "set", "sm.puri.phoc", "auto-maximize", "false" if masaustu else "true"],
                  ["gsettings", "set", "org.gnome.desktop.wm.preferences", "button-layout", DUGME_DUZENI[bool(masaustu)]]):
        try:
            subprocess.run(komut, timeout=5, capture_output=True)
        except (OSError, subprocess.TimeoutExpired):
            pass
    _chrome_bayraklari(bool(masaustu))


class KabukCikis(QObject):
    """Tablet kabuğu ↔ masaüstü kabuğu geçişi (Masaüstü Modu, DeX gibi; oturum kapanmaz, uygulamalar açık kalır).
    Kabuk bir çıkış koduyla kapanır, mobil-ici onu hemen yeniden açar ve ANGORA_KABUK_GECIS ile hangi kabuğun
    açılacağını bildirir:  3 → masaüstü,  4 → tablet (kilit açık: kullanıcı zaten içerideydi),  5 → tablet, kilitli.
    Oturumun ilk açılışında ya da kabuk çökünce her zaman kilitli tablet kabuğu gelir (masaüstü kabuğunda kilit
    ekranı yok; kilit tablet kabuğundadır)."""
    def __init__(self, mobil=None):
        super().__init__()
        self._mobil = mobil

    @Slot(bool)
    @Slot(bool, bool)
    def masaustuKipi(self, acik, kilitle=False):
        a = araclar.ayar_oku()
        a["masaustu_kipi"] = bool(acik)
        araclar.ayar_yaz(a)
        # phoc: masaüstünde pencereler serbest (taşınır, boyutlanır); tablette her pencere ekranı kaplar.
        # Ayar canlı uygulanır: tablete dönünce açık pencereler yeniden ekranı kaplar.
        pencere_kipi_uygula(bool(acik))
        if kilitle and self._mobil is not None:
            self._mobil.ekranKapat()
        kod = 3 if acik else (5 if kilitle else 4)
        QTimer.singleShot(150, lambda: QGuiApplication.exit(kod))
        # Çıkış takılırsa (arka iş parçacıkları, alt süreçler) eski kabuk açık kalıp yenisiyle üst üste çiziyordu:
        # 4 sn içinde kapanmamışsa süreç zorla biter (mobil-ici kodu görüp sıradaki kabuğu açar)
        import threading
        t = threading.Timer(4.0, os._exit, [kod])
        t.daemon = True
        t.start()


# Ekran Boyutu (Ayarlar → Ekranlar, tablet): iPadOS "Daha Fazla Alan / Varsayılan / Daha Büyük" gibi.
# phoc çıkış ölçeği 2'de kalır (bu panelde kesirli phoc ölçeği ekranı donduruyor); kabuk ve uygulamalarımız Qt'nın
# kendi ölçeğiyle çizilir: Qt yine 2x tampona keskin çizer, yalnız mantıksal boyut değişir. Uygulama açılırken okunur
# (kabuktan açılan diğer Qt uygulamaları da değişkeni devralır).
EKRAN_BOYUTLARI = {"alan": 0.875, "varsayilan": 1.0, "buyuk": 1.125}


def ekran_boyutu_uygula():
    if os.environ.get("ANGORA_MOBIL") != "1" or os.environ.get("ANGORA_OLCEK_DENEME"):
        return
    f = EKRAN_BOYUTLARI.get(str(araclar.ayar_oku().get("ekran_boyutu", "varsayilan")), 1.0)
    if f == 1.0:
        os.environ.pop("QT_SCALE_FACTOR", None)
    else:
        os.environ["QT_SCALE_FACTOR"] = str(f)


def araclar_yol(argumanlar):
    """İlk dosya bağımsız değişkeni (file:// adresi de olabilir)."""
    for a in argumanlar:
        if a.startswith("file://"):
            return QUrl(a).toLocalFile()
        if not a.startswith("-"):
            return a
    return ""


def main():
    ek = ek_oku(sys.argv[1]) if len(sys.argv) > 1 else None
    if len(sys.argv) < 2 or (sys.argv[1] not in ADLAR and not ek):
        print(__doc__)
        return 2
    ad, argumanlar = sys.argv[1], sys.argv[2:]
    if ek:
        sys.path.append(ek["dizin"])
    ekran_boyutu_uygula()
    kabuk = ad == "kabuk"
    # Analiz ve İyileştirmeler: yalnız kullanıcı izin verdiyse yakalanmamış hatalar sistem günlüğüne (tani_yakala.py)
    from . import tani_yakala
    tani_yakala.kur(ad)

    # Web uygulaması: her site ayrı uygulamadır (kendi adı, Dock simgesi, tek kopya kuralı ve profili)
    masaustu_adi, tekil_ad = "angora-" + ad, ad
    if ad == "webuyg":
        from . import webuyg
        wkimlik = argumanlar[0] if argumanlar and webuyg.kimlik_gecerli(argumanlar[0]) else ""
        QGuiApplication.setApplicationName(webuyg.yapilandirma_oku(wkimlik).get("ad") or ADLAR[ad])
        masaustu_adi, tekil_ad = webuyg.ONEK + (wkimlik or "x"), "webuyg_" + webuyg.dbus_parcasi(wkimlik)
    else:
        QGuiApplication.setApplicationName(ek["ad"] if ek else ADLAR[ad])
    QGuiApplication.setOrganizationName("AngoraOS")
    QGuiApplication.setDesktopFileName(masaustu_adi)
    # Kendi uygulamalarımız kendi stilini çizer: KDE tema eklentisi yalnızca diğer Qt uygulamaları için.
    # Değişkeni uygulama açılırken çıkarıp geri koyuyoruz ki buradan başlatılan uygulamalar onu alsın.
    tema = os.environ.pop("QT_QPA_PLATFORMTHEME", None)
    # Mobil (phoc): kendi pencerelerimiz çerçeveyi Pencere.qml ile kendileri çizer; Qt'nın istemci çerçevesi
    # (başka uygulamalar için QT_WAYLAND_DECORATION=angora, servis.cocuk_ortami) bizimkilere eklenmez
    if os.environ.get("ANGORA_MOBIL") == "1":
        os.environ["QT_WAYLAND_DISABLE_WINDOWDECORATION"] = "1"
    web_ek = bool(ek and ek.get("web"))
    if ad in ("whatsapp", "webuyg") or web_ek:   # web görünümü: sözlük yolu ve ekran paylaşımı bayrakları motor başlamadan
        from .web_temel import chromium_hazirla
        chromium_hazirla()
    if ek and ek.get("hazirla"):       # QGuiApplication'dan önce yapılması gerekenler (ör. web şeması kaydı)
        import importlib
        modul, islev = ek["hazirla"].split(":")
        getattr(importlib.import_module(modul), islev)()
    if ad in ("muzik", "whatsapp", "webuyg") or web_ek:   # YouTube Music / WhatsApp web görünümü: QGuiApplication'dan önce başlatılmalı
        try:
            from PySide6.QtWebEngineQuick import QtWebEngineQuick
            QtWebEngineQuick.initialize()
        except ImportError:
            pass
    kart_ortami, mesa_ortami = {}, {}
    if kabuk:
        from . import ekran_karti
        kart_ortami = ekran_karti.hazirla()
        if not kart_ortami and os.environ.get("ANGORA_MOBIL") != "1":
            mesa_ortami = {a: d for a, d in ekran_karti.mesa_ortam().items() if a not in os.environ}
            os.environ.update(mesa_ortami)
    uyg = QGuiApplication(sys.argv)
    if tema is not None:
        os.environ["QT_QPA_PLATFORMTHEME"] = tema
    uyg.setFont(QFont("Inter", 10))
    signal.signal(signal.SIGINT, signal.SIG_DFL)

    oturum = QDBusConnection.sessionBus()
    if not kabuk and ad not in COKLU and oturum.isConnected():
        servis = "org.angoraos.Uygulama." + tekil_ad
        if not oturum.registerService(servis):
            QDBusInterface(servis, "/", "org.angoraos.Uygulama", oturum).call("Goster", argumanlar)
            return 0
    tekil = Tekil()
    if not kabuk and ad not in COKLU and oturum.isConnected():
        oturum.registerObject("/", tekil, QDBusConnection.ExportAllSlots)

    ayar = araclar.ayar_oku()
    if kabuk and os.environ.get("ANGORA_MOBIL") == "1":
        # Masaüstü kabuğu yalnız tablet kabuğundan istenince açılır (mobil-ici → ANGORA_KABUK_GECIS); açılışta ve
        # çökmeden sonra kilit ekranı olan tablet kabuğu gelir.
        istenen = os.environ.get("ANGORA_KABUK_GECIS") == "masaustu"
        if ayar.get("masaustu_kipi", False) is not istenen:
            ayar["masaustu_kipi"] = istenen
            araclar.ayar_yaz(ayar)
        # Pencere kuralları her kabuk açılışında kipe göre yeniden kurulur (yeniden başlatma / çökme sonrası da doğru)
        pencere_kipi_uygula(istenen)
        # Sonradan kurulan Chrome/Chromium ailesi (Flatpak dahil) AngoraOS pencere görünümüne uydurulur (kapalıyken)
        if os.path.exists("/usr/lib/angora/angora-uygulama-uyum"):
            import subprocess
            try:
                subprocess.Popen(["/usr/lib/angora/angora-uygulama-uyum", "oturum"], stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
            except OSError:
                pass
    QIcon.setThemeName("Papirus-Dark" if ayar.get("koyu", True) else "Papirus")
    QIcon.setThemeSearchPaths([os.path.expanduser("~/.local/share/icons"), os.path.expanduser("~/.local/share/flatpak/exports/share/icons"),
                               "/var/lib/flatpak/exports/share/icons", "/usr/local/share/icons", "/usr/share/icons"])
    # Depodan çalışırken (Windows ön izlemesi dahil) angora-* uygulama simgeleri desktop/simgeler'den gelir
    from . import yollar
    QIcon.setFallbackSearchPaths(yollar.simge_dizinleri() + ["/usr/share/pixmaps"])
    QIcon.setFallbackThemeName("hicolor")

    sistem = Sistem(kabuk=kabuk)
    dosya = Dosya()
    bilgi = Uygulama(ad, argumanlar)
    tekil.istendi.connect(lambda a: (setattr(bilgi, "_arg", list(a)), bilgi.argumanlarDegisti.emit(),
                                     bilgi.istendi.emit(a), sistem.kendiniOneGetir()))
    tekil.menuEylemi.connect(bilgi.menuEylemi)

    motor = QQmlApplicationEngine()
    motor.addImageProvider("simge", SimgeSaglayici())
    motor.addImportPath(os.path.join(KOK, "qml"))
    motor.rootContext().setContextProperty("Sistem", sistem)
    motor.rootContext().setContextProperty("Dosya", dosya)
    motor.rootContext().setContextProperty("Uyg", bilgi)
    # Erişilebilirlik (Sesli Anlatım, hızlı menü, kurulumdaki sesli ipucu): her uygulamada
    from .erisim_arka import ErisimArka
    erisim_arka = ErisimArka()
    motor.rootContext().setContextProperty("Erisim", erisim_arka)
    # Ayarlar'da bolmeler/Erisim.qml türü aynı adı gölgeler: o bölme bu adla erişir
    motor.rootContext().setContextProperty("ErisimHizmeti", erisim_arka)
    # Uygulamaya özel arka uçlar
    ekler = []
    if ad == "ayarlar":
        from .ayar_arka import AyarArka
        ekler.append(("Ayar", AyarArka()))
        from .hesaplar_arka import HesaplarArka
        ekler.append(("Hesaplar", HesaplarArka()))
        from .parmak_arka import ParmakArka
        ekler.append(("Parmak", ParmakArka()))
        from .pim_hesap import PimHesaplar
        ekler.append(("PimHesaplar", PimHesaplar()))
        from .tani_arka import TaniArka            # Gizlilik → Analiz ve İyileştirmeler
        ekler.append(("Tani", TaniArka()))
        from .konum_arka import KonumArka          # Gizlilik → Konum Servisleri
        ekler.append(("KonumArka", KonumArka()))   # "Konum" adı bolmeler/Konum.qml tipiyle çakışır
        from .okul_arka import OkulArka            # Okul ve Eğitim (MEB sertifikası, tahta, Sınıf kipi)
        ekler.append(("OkulArka", OkulArka()))   # "Okul" adı bolmeler/Okul.qml tipiyle çakışır
        from .terminal_arka import TerminalArka    # Terminal (renkler, saydamlık)
        ekler.append(("TerminalAyar", TerminalArka()))   # "Terminal" adı bolmeler/Terminal.qml tipiyle çakışır
        from .yuz_arka import YuzArka              # Hesap → Yüz Tanıma (mobil, ön kamera)
        ekler.append(("Yuz", YuzArka()))
        try:                                       # Kuzgun Asistan (desktop/asistan; angora-asistan paketi yoksa bölme bilgi gösterir)
            from angora_asistan.ayar_arka import AsistanAyar
            ekler.append(("AsistanAyar", AsistanAyar()))
        except ImportError:
            pass
    elif ad == "kisiler":
        from .kisiler_arka import KisilerArka
        ekler.append(("Kisiler", KisilerArka()))
    elif ad == "mesajlar":
        from .mesajlar_arka import MesajlarArka
        ekler.append(("Mesajlar", MesajlarArka()))
    elif ad == "takvim":
        from .takvim_arka import TakvimArka
        ekler.append(("Takvim", TakvimArka()))
    elif ad == "hatirlatici":
        from .hatirlatici_arka import HatirlaticiArka
        ekler.append(("Hatirlatici", HatirlaticiArka()))
    elif ad == "saat":
        from .saat_arka import SaatArka           # Kronometre + Zamanlayıcı (systemd-run ile uygulama kapalıyken de çalar)
        ekler.append(("Saat", SaatArka()))
    elif ad == "kamera":
        from .cekim_arka import CekimArka          # droidcamsrc önizleme, fotoğraf, video (+ Angora.Kamera türü)
        ekler.append(("Cekim", CekimArka()))
    elif ad == "notlar":
        from .notlar_arka import NotlarArka
        ekler.append(("Notlar", NotlarArka()))
    elif ad == "metin":
        from .metin_arka import MetinArka
        ekler.append(("Metin", MetinArka()))
    elif ad == "anahtar":
        from .anahtar_arka import AnahtarArka
        from .parmak_arka import ParmakArka
        from .hesaplar_arka import HesaplarArka
        hesaplar = HesaplarArka()
        ekler += [("Hesaplar", hesaplar), ("Parmak", ParmakArka()), ("AnahtarZinciri", AnahtarArka(hesaplar))]
        if os.environ.get("ANGORA_MOBIL") == "1":
            from .yuz_arka import YuzArka          # Mobil: Anahtar Zinciri'ni Yüz Tanıma ile açma (Kilit.qml)
            ekler.append(("Yuz", YuzArka()))
    elif ad == "magaza":
        from .magaza_arka import MagazaArka
        ekler.append(("Magaza", MagazaArka()))
    elif ad == "kilit":
        from .kilit_arka import KilitArka
        ekler.append(("Kilit", KilitArka()))
        from .parmak_arka import ParmakArka
        ekler.append(("Parmak", ParmakArka(denetim=False)))
    elif ad == "kurulum":
        from .kurulum_arka import KurulumArka
        ekler.append(("Kurulum", KurulumArka()))
        from .kurtarma_arka import KurtarmaArka       # AngoraOS Kurtarma araçları (angora.kurtarma ile açılınca)
        ekler.append(("Kurtarma", KurtarmaArka()))
    elif ad == "uzak":
        from .uzak_arka import UzakArka
        ekler.append(("Uzak", UzakArka()))
    elif ad == "ev":
        from .ev_arka import EvArka
        ekler.append(("Ev", EvArka()))
    elif ad in ("emoji", "memoji"):
        from .emoji_arka import EmojiArka
        ekler.append(("Emoji", EmojiArka()))
        try:                    # Memoji 3B ağ türü (Angora.Memoji3B → MemojiAg); numpy + QtQuick3D gerekir
            from . import memoji3b  # noqa: F401
        except ImportError as e:
            print("angora: Memoji 3B yüklenemedi:", e, file=sys.stderr)
        if ad == "memoji":
            from .kamera_arka import KameraArka
            ekler.append(("Kamera", KameraArka()))
    elif ad == "yardimci":
        from .yardimci_arka import YardimciArka
        ekler.append(("Yardimci", YardimciArka()))
        from .parmak_arka import ParmakArka
        ekler.append(("Parmak", ParmakArka(sudo=True)))   # geçici hesap: yeni hesap adına sudo ile
    elif ad == "gorev":
        from .gorev_arka import GorevArka
        ekler.append(("Gorev", GorevArka()))
    elif ad == "performans":
        from .performans_arka import PerformansArka
        ekler.append(("Performans", PerformansArka()))
    elif ad == "kalem":
        from .kalem_arka import KalemArka          # ekranın üstüne çizim, tahta sayfaları (+ image://kalem)
        ekler.append(("Kalem", KalemArka(motor)))
    elif ad == "ekran":
        from .ekran_arka import EkranArka
        ekler.append(("Ekran", EkranArka(motor, kalici="--arka" in argumanlar)))
    elif ad == "whatsapp":
        from .whatsapp_arka import WhatsAppArka
        ekler.append(("WhatsApp", WhatsAppArka()))
    elif ad == "webuyg":
        from .webuyg_arka import WebUygArka            # Mağaza'dan oluşturulan web uygulaması (ayrı profil)
        ekler.append(("WebUyg", WebUygArka(argumanlar[0] if argumanlar else "")))
    elif ad == "windows":
        from .windows_arka import WindowsArka          # .exe/.msi çift tık: Proton (umu-run) ile çalıştır
        ekler.append(("Windows", WindowsArka(araclar_yol(argumanlar))))
    elif ad == "appimage":
        from .appimage_arka import AppImageArka        # .AppImage çift tık: Launchpad'e ekle / yalnızca aç
        ekler.append(("AppImage", AppImageArka(araclar_yol(argumanlar))))
    elif ad == "fotograflar":
        from .fotograflar_arka import FotograflarArka    # kitaplık, albümler, düzenleme (+ image://foto)
        ekler.append(("Fotograflar", FotograflarArka(motor)))
    elif ad == "muzik":
        from .muzik_arka import MuzikArka
        ekler.append(("Muzik", MuzikArka()))
    elif ad == "yedek":
        from .hesaplar_arka import HesaplarArka
        from .yedek_arka import YedekArka
        hesaplar = HesaplarArka()
        ekler += [("Hesaplar", hesaplar), ("Yedek", YedekArka(hesaplar))]
    elif ad == "tasi":
        from .tasi_arka import TasiArka            # Windows'tan Taşı (angora/windows_tasi.py)
        ekler.append(("Tasi", TasiArka()))
    elif ad == "geri":
        from .geri_arka import GeriArka            # yeniden yüklemeden sonra eksik uygulamalar (bin/angora-uygulama-geri)
        ekler.append(("Geri", GeriArka()))
    elif ad == "telefon-kurtarma":
        from .telefon_kurtarma_arka import TelefonKurtarmaArka   # telefon teşhisi ve yedeği (angora/telefon_kurtarma.py)
        ekler.append(("Telefon", TelefonKurtarmaArka()))
    elif ad == "gorusme":
        from .gorusme_arka import GorusmeArka      # bağlı telefondaki arama (NitroDrop)
        ekler.append(("Gorusme", GorusmeArka()))
    if ek:
        import importlib
        ekler.append((ek["nesne"], getattr(importlib.import_module(ek["modul"]), ek["sinif"])()))
    if kabuk:   # Denetim Merkezi ev karosu
        try:
            from .ev_arka import EvArka
            ekler.append(("Ev", EvArka(kabuk=True)))
        except ImportError as e:
            print("angora: Ev yüklenemedi:", e, file=sys.stderr)
        try:            # Konum Servisleri: izin ajanı, menü çubuğu göstergesi, widget'ların mevcut konumu
            from .konum_arka import KonumArka
            ekler.append(("Konum", KonumArka(kabuk=True)))
        except Exception as e:  # noqa: BLE001  (konum hiçbir koşulda kabuğun açılmasını engellemesin)
            print("angora: Konum Servisleri yüklenemedi:", e, file=sys.stderr)
        try:            # Menü çubuğu: takılı USB bellekler, Dosyalar'da açma, güvenle çıkarma
            from .usb_arka import UsbArka
            ekler.append(("Usb", UsbArka(sistem)))
        except Exception as e:  # noqa: BLE001
            print("angora: USB göstergesi yüklenemedi:", e, file=sys.stderr)
    for isim, nesne in ekler:
        motor.rootContext().setContextProperty(isim, nesne)
    # AngoraOS Mobile: dokunmatik kabuk (kabuk/mobil). Ayarlar → "Masaüstü Modu" açıksa masaüstü kabuğu (DeX gibi).
    mobil = kabuk and os.environ.get("ANGORA_MOBIL") == "1" and ayar.get("masaustu_kipi") is not True
    mobil_arka = None
    if kabuk and os.environ.get("ANGORA_MOBIL") == "1":
        # Masaüstü Modunda da: güç/ses tuşları, ekran ışığı, ekran yönü, ekran görüntüsü
        from .mobil_arka import MobilArka
        mobil_arka = MobilArka(sistem)
        motor.rootContext().setContextProperty("Mobil", mobil_arka)
        # Yüz Tanıma (kilit ekranı) ve Hoş Geldiniz yardımcısı; nesne main() bitene dek yerel değişkende yaşar
        from .yuz_arka import YuzArka
        from .karsilama_arka import KarsilamaArka
        yuz_arka, karsilama_arka = YuzArka(), KarsilamaArka()
        motor.rootContext().setContextProperty("Yuz", yuz_arka)
        motor.rootContext().setContextProperty("Karsilama", karsilama_arka)
        # Kontrol Merkezi: Ekran Kaydı (wf-recorder)
        from .denetim_arka import DenetimArka
        denetim_arka = DenetimArka()
        motor.rootContext().setContextProperty("Denetim", denetim_arka)
    if kabuk and os.environ.get("ANGORA_MOBIL") == "1":
        # Nesne Python tarafında tutulur: setContextProperty sahipliği almaz; geçici nesne çöp toplanınca QML'de
        # null kalıyordu ("Cannot call method 'masaustuKipi' of null": Masaüstü Modu düğmesi hiç çalışmamıştı)
        kabuk_cikis = KabukCikis(mobil_arka)
        motor.rootContext().setContextProperty("KabukCikis", kabuk_cikis)
    hedef = (os.path.join(KOK, "kabuk", "mobil", "MobilKabuk.qml") if mobil
             else os.path.join(KOK, "kabuk", "Kabuk.qml") if kabuk else os.path.join(ek["dizin"], "Ana.qml") if ek else os.path.join(KOK, "uygulamalar", ad, "Ana.qml"))
    motor.load(QUrl.fromLocalFile(hedef))
    if not motor.rootObjects():
        print("angora: QML yüklenemedi:", hedef, file=sys.stderr)
        return 1
    if kabuk and not mobil:
        from . import kare_olcum
        kare_olcum.kur(uyg)
        from . import bellek
        bellek.kur()
        if kart_ortami or mesa_ortami:
            cizildi, bagli = [], []      # frameSwapped çizim iş parçacığından gelir: yalnız işaret bırakır

            def ilk_kareyi_bekle():
                """İlk pencere çizilince ekran kartı ayarı ortamdan çıkar: açılan uygulamalar onu almaz."""
                if cizildi:
                    bekleyen.stop()
                    ekran_karti.ilk_kare(kart_ortami)
                    for a in mesa_ortami:
                        os.environ.pop(a, None)
                    return
                for p in uyg.allWindows():
                    if p not in bagli and p.isExposed() and hasattr(p, "frameSwapped"):
                        bagli.append(p)
                        p.frameSwapped.connect(lambda: cizildi or cizildi.append(1), Qt.ConnectionType.DirectConnection)
                        p.requestUpdate()
            bekleyen = QTimer(uyg)
            bekleyen.timeout.connect(ilk_kareyi_bekle)
            bekleyen.start(150)
    # Geliştirici testi: ANGORA_GORUNTU=/yol.png → birkaç saniye sonra pencere görüntüsünü kaydet ve çık
    goruntu = os.environ.get("ANGORA_GORUNTU")
    if goruntu:
        def kaydet():
            from PySide6.QtQuick import QQuickWindow
            pencereler = [o for o in uyg.topLevelWindows() if isinstance(o, QQuickWindow) and o.isVisible()]
            for i, p in enumerate(pencereler):
                p.grabWindow().save(goruntu if i == 0 else goruntu.replace(".png", f"_{i}.png"))
            uyg.quit()
        QTimer.singleShot(int(os.environ.get("ANGORA_BEKLE", "4000")), kaydet)
    kod = uyg.exec()
    # Önce QML motorunu kapat; yoksa Python nesneleri silinirken bağlamalar null hatası basar
    del motor
    return kod


if __name__ == "__main__":
    sys.exit(main())
