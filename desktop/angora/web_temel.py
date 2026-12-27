"""Web sitesini masaüstü uygulaması olarak açan pencerelerin ortak arka ucu (QtWebEngine Quick).

WhatsApp (whatsapp_arka.py) ve Mağaza'dan oluşturulan web uygulamaları (webuyg_arka.py) bunu kullanır:
  • Kalıcı ve uygulamaya özel web profili (çerezler, yerel depolama, önbellek ayrı dizinde; uygulamalar birbirini görmez).
  • Kullanıcı ajanı: motorun gerçek Chromium sürümüyle sade bir Chrome imzası ("QtWebEngine" belirteci olmadan).
  • Web bildirimleri → org.freedesktop.Notifications; bildirime tıklayınca pencere öne gelir, sayfanın onclick'i çalışır.
  • Dock rozeti: com.canonical.Unity.LauncherEntry.
  • İndirmeler kullanıcının indirme klasörüne (XDG, ör. ~/İndirilenler); bitince bildirim.
  • Yazım denetimi: /usr/share/hunspell-bdic'teki Türkçe (ve İngilizce) sözlük varsa.
D-Bus işleri Gio ile yapılır (Qt'nin olay döngüsü GLib tabanlıdır; tür imzaları tam tutturulur)."""
import os
import re
import sys
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QStandardPaths, QUrl, QTimer
from PySide6.QtGui import QDesktopServices, QGuiApplication

SOZLUK_DIZINLERI = ["/usr/share/hunspell-bdic", "/usr/share/qt6/qtwebengine_dictionaries"]


def veri_kok():
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora")


def chromium_hazirla():
    """QtWebEngine başlatılmadan önce (calistir.py): sözlük yolu ve Wayland ekran paylaşımı (PipeWire portalı)."""
    if not os.environ.get("QTWEBENGINE_DICTIONARIES_PATH"):
        for d in SOZLUK_DIZINLERI:
            if os.path.isdir(d):
                os.environ["QTWEBENGINE_DICTIONARIES_PATH"] = d
                break
    bayrak = os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS", "")
    if "WebRTCPipeWireCapturer" not in bayrak:
        bayrak += " --enable-features=WebRTCPipeWireCapturer"
    # Sayfaların prefers-color-scheme'i: Blink 0 = koyu, 1 = açık. Motor açılışında bir kez okunur.
    if "preferredColorScheme" not in bayrak:
        try:
            from . import araclar
            koyu = araclar.ayar_oku().get("koyu", True) is not False
        except Exception:  # noqa: BLE001
            koyu = True
        bayrak += " --blink-settings=preferredColorScheme=%d" % (0 if koyu else 1)
    os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = bayrak.strip()


def tarayici_imzasi(varsayilan="", surum=""):
    """Gerçek Chromium sürümü korunur, yalnız 'QtWebEngine/x' belirteci çıkarılır."""
    if not surum:
        try:
            from PySide6.QtWebEngineCore import qWebEngineChromiumVersion
            surum = qWebEngineChromiumVersion().split(".")[0]
        except Exception:  # noqa: BLE001
            m = re.search(r"Chrome/(\d+)", varsayilan or "")
            surum = m.group(1) if m else ""
    surum = surum or "122"
    return ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
            f"Chrome/{surum}.0.0.0 Safari/537.36")


def benzersiz_ad(klasor, ad, varsayilan="Dosya"):
    """İndirilen dosya için klasörde olmayan bir ad: "a.pdf" → "a (2).pdf"."""
    ad = os.path.basename(ad or "") or varsayilan
    kok, uz = os.path.splitext(ad)
    aday, i = ad, 2
    while os.path.exists(os.path.join(klasor, aday)):
        aday = f"{kok} ({i}){uz}"
        i += 1
    return aday


class _Gio:
    """Oturum veri yolu (Gio). Yoksa (önizleme, Windows) her şey sessizce boşa düşer."""
    def __init__(self, etiket):
        self.bag = None
        try:
            import gi
            gi.require_version("Gio", "2.0")
            from gi.repository import Gio, GLib
            self.Gio, self.GLib = Gio, GLib
            self.bag = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        except Exception as e:  # noqa: BLE001
            print(etiket + ": oturum veri yolu yok:", e, file=sys.stderr)


class WebArkaTemel(QObject):
    """Alt sınıf __init__'te kimlik (.desktop adı), ad (bildirim başlığı), veri dizini, simge ve D-Bus yolunu verir."""
    goster = Signal()                 # pencereyi öne getir (bildirime tıklandı)
    sozlukDegisti = Signal()
    indirmeDegisti = Signal()

    def __init__(self, kimlik, ad, veri, simge, dbus_yolu, depo_adi, parent=None):
        super().__init__(parent)
        self._kimlik, self._ad, self._veri, self._simge, self._dbus_yolu = kimlik, ad, veri, simge, dbus_yolu
        os.makedirs(veri, mode=0o700, exist_ok=True)
        try:
            os.chmod(veri, 0o700)
        except OSError:
            pass
        self._gio = _Gio(kimlik)
        self._bildirimler = {}        # nid → QWebEngineNotification (sahiplik bizde: referans tutulmalı)
        self._etiketler = {}          # sayfanın bildirim etiketi (tag) → nid (aynı konunun bildirimi yerinde güncellenir)
        self._indirmeler = {}         # nid → dosya yolu (indirme bildirimi)
        self._son_rozet = -1
        self._sozluk = []
        self._etkin_indirme = 0
        try:    # sayfa ayarları görünüm kurulurken okunur: renk şeması QML yüklenmeden önce
            from . import araclar
            self.renkSemasi(araclar.ayar_oku().get("koyu", True) is not False)
        except Exception:  # noqa: BLE001
            pass
        self._profil = self._profil_kur(depo_adi)
        self._sinyaller()

    # ── Web profili ──────────────────────────────────────────────
    def _profil_kur(self, depo_adi):
        try:
            from PySide6.QtWebEngineQuick import QQuickWebEngineProfile
        except ImportError:
            return None
        pr = QQuickWebEngineProfile(self)
        pr.setStorageName(depo_adi)
        pr.setOffTheRecord(False)
        pr.setPersistentStoragePath(self._veri)
        pr.setCachePath(os.path.join(self._veri, "onbellek"))
        pr.setPersistentCookiesPolicy(QQuickWebEngineProfile.PersistentCookiesPolicy.ForcePersistentCookies)
        pr.setHttpUserAgent(tarayici_imzasi(pr.httpUserAgent()))
        pr.setHttpAcceptLanguage("tr-TR,tr;q=0.9,en-US;q=0.8,en;q=0.7")
        pr.setDownloadPath(self.indirmeKlasoru)
        try:    # izin kararları uygulamada saklanır; "İzinleri Sıfırla" gerçekten sıfırlasın
            pr.setPersistentPermissionsPolicy(QQuickWebEngineProfile.PersistentPermissionsPolicy.AskEveryTime)
        except AttributeError:
            pass
        dizin = os.environ.get("QTWEBENGINE_DICTIONARIES_PATH", "")
        diller = [d for d in ("tr_TR", "en_US") if dizin and os.path.isfile(os.path.join(dizin, d + ".bdic"))]
        if diller:
            pr.setSpellCheckLanguages(diller)
            pr.setSpellCheckEnabled(True)
        self._sozluk = diller
        pr.presentNotification.connect(self._bildirim_goster)
        return pr

    @staticmethod
    def _tarayici(varsayilan):
        return tarayici_imzasi(varsayilan)

    profil = Property(QObject, lambda s: s._profil, constant=True)
    webVar = Property(bool, lambda s: s._profil is not None, constant=True)
    sozluk = Property("QStringList", lambda s: s._sozluk, notify=sozlukDegisti)

    @Property(str, constant=True)
    def indirmeKlasoru(self):
        d = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DownloadLocation)
        return d or os.path.expanduser("~/Downloads")

    # ── D-Bus: bildirim sunucusu sinyalleri ─────────────────────
    def _sinyaller(self):
        g = self._gio
        if not g.bag:
            return
        g.bag.signal_subscribe("org.freedesktop.Notifications", "org.freedesktop.Notifications", "ActionInvoked",
                               "/org/freedesktop/Notifications", None, g.Gio.DBusSignalFlags.NONE, self._eylem, None)
        g.bag.signal_subscribe("org.freedesktop.Notifications", "org.freedesktop.Notifications", "NotificationClosed",
                               "/org/freedesktop/Notifications", None, g.Gio.DBusSignalFlags.NONE, self._kapandi, None)

    def _eylem(self, _bag, _gonderen, _yol, _arayuz, _sinyal, param, _veri):
        nid, anahtar = param.unpack()
        if nid in self._bildirimler:
            b = self._bildirimler.pop(nid)
            self.goster.emit()
            try:
                b.click()             # sayfa ilgili içeriği açar
            except RuntimeError:
                pass
        elif nid in self._indirmeler:
            yol = self._indirmeler.pop(nid)
            hedef = os.path.dirname(yol) if anahtar == "klasor" else yol
            QDesktopServices.openUrl(QUrl.fromLocalFile(hedef))

    def _kapandi(self, _bag, _gonderen, _yol, _arayuz, _sinyal, param, _veri):
        nid, neden = param.unpack()
        b = self._bildirimler.pop(nid, None)
        self._indirmeler.pop(nid, None)
        for k, v in list(self._etiketler.items()):
            if v == nid:
                del self._etiketler[k]
        if b is not None and neden == 2:          # kullanıcı kapattı
            try:
                b.close()
            except RuntimeError:
                pass

    def _bildir(self, baslik, govde, simge, eylemler, ipucu, yerine=0, geri=None):
        g = self._gio
        if not g.bag:
            return
        V = g.GLib.Variant
        ip = {"desktop-entry": V("s", self._kimlik)}
        for k, v in ipucu.items():
            ip[k] = V("b", v) if isinstance(v, bool) else V("s", str(v))
        param = V("(susssasa{sv}i)", (self._ad, int(yerine), simge, baslik, govde, eylemler, ip, -1))

        def bitti(bag, sonuc):
            try:
                nid = bag.call_finish(sonuc).unpack()[0]
            except Exception as e:  # noqa: BLE001
                print(self._kimlik + ": bildirim gönderilemedi:", e, file=sys.stderr)
                return
            if geri:
                geri(nid)
        g.bag.call("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
                   "Notify", param, g.GLib.VariantType("(u)"), g.Gio.DBusCallFlags.NONE, 5000, None, bitti)

    def _bildirim_izni(self, _bildirim):
        """Alt sınıf: bildirim gösterilsin mi (izin verilmediyse False)."""
        return True

    def _bildirim_goster(self, bildirim):
        """Sayfanın Notification API çağrısı."""
        if not self._bildirim_izni(bildirim):
            return
        simge = self._simge
        try:
            resim = bildirim.icon()
            if resim is not None and not resim.isNull():
                gecici = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", self._kimlik)
                os.makedirs(gecici, mode=0o700, exist_ok=True)
                yol = os.path.join(gecici, "bildirim-%d.png" % (int(time.time() * 1000) % 100000000))
                if resim.save(yol, "PNG"):
                    simge = yol
                    self._eski_resimleri_sil(gecici)
        except Exception:  # noqa: BLE001
            pass
        etiket = bildirim.tag() or ""
        yerine = self._etiketler.get(etiket, 0) if etiket else 0

        def geldi(nid):
            self._bildirimler[nid] = bildirim
            if etiket:
                self._etiketler[etiket] = nid
            try:
                bildirim.closed.connect(lambda n=nid: self._web_kapatti(n))
            except Exception:  # noqa: BLE001
                pass
        # Sayfa kendi bildirim sesini çalar: kabuk ikinci bir ses çalmasın
        self._bildir(bildirim.title() or self._ad, bildirim.message() or "", simge, ["default", "Aç"],
                     {"suppress-sound": True, "category": "im.received"}, yerine, geldi)
        try:
            bildirim.show()
        except RuntimeError:
            pass

    def _web_kapatti(self, nid):
        """Sayfa bildirimi kendisi kapattı (okundu): sistem bildirimi de kalkar."""
        if self._bildirimler.pop(nid, None) is None or not self._gio.bag:
            return
        g = self._gio
        g.bag.call("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
                   "CloseNotification", g.GLib.Variant("(u)", (nid,)), None, g.Gio.DBusCallFlags.NONE, 5000, None, None)

    @staticmethod
    def _eski_resimleri_sil(dizin):
        try:
            l = sorted((os.path.join(dizin, a) for a in os.listdir(dizin)), key=os.path.getmtime)
            for a in l[:-40]:
                os.remove(a)
        except OSError:
            pass

    # ── Dock rozeti ──────────────────────────────────────────────
    @Slot(int)
    def rozet(self, n):
        n = max(0, int(n))
        if n == self._son_rozet or not self._gio.bag:
            return
        g = self._gio
        V = g.GLib.Variant
        try:
            g.bag.emit_signal(None, self._dbus_yolu, "com.canonical.Unity.LauncherEntry", "Update",
                              V("(sa{sv})", ("application://%s.desktop" % self._kimlik,
                                             {"count": V("x", n), "count-visible": V("b", n > 0)})))
            self._son_rozet = n
        except Exception as e:  # noqa: BLE001
            print(self._kimlik + ": rozet gönderilemedi:", e, file=sys.stderr)

    # ── İndirmeler ───────────────────────────────────────────────
    etkinIndirme = Property(int, lambda s: s._etkin_indirme, notify=indirmeDegisti)

    # Profilin downloadRequested sinyali Python'a doğrudan bağlanamaz: PySide6 QQuickWebEngineDownloadRequest'i çeviremez
    # (TypeError), indirme sessizce düşer. QML sinyali alır, isteği QObject olarak buraya verir (Ana.qml, Connections).
    @Slot(QObject)
    def indir(self, istek):
        klasor = self.indirmeKlasoru
        os.makedirs(klasor, exist_ok=True)
        aday = benzersiz_ad(klasor, istek.downloadFileName(), self._ad + " dosyası")
        istek.setDownloadDirectory(klasor)
        istek.setDownloadFileName(aday)
        yol = os.path.join(klasor, aday)
        self._etkin_indirme += 1
        self.indirmeDegisti.emit()

        def bitti():
            if not istek.isFinished():
                return
            self._etkin_indirme = max(0, self._etkin_indirme - 1)
            self.indirmeDegisti.emit()
            from PySide6.QtWebEngineCore import QWebEngineDownloadRequest as D
            if istek.state() == D.DownloadState.DownloadCompleted:
                self._bildir("İndirme tamamlandı", aday, "folder-download", ["default", "Aç", "klasor", "Klasörde Göster"],
                             {"suppress-sound": True, "category": "transfer.complete"}, 0,
                             lambda nid: self._indirmeler.__setitem__(nid, yol))
            elif istek.state() == D.DownloadState.DownloadInterrupted:
                self._bildir("İndirilemedi", aday, "dialog-warning", [], {"category": "transfer.error"})
        istek.isFinishedChanged.connect(bitti)
        istek.accept()

    @Slot()
    def indirmeleriAc(self):
        QDesktopServices.openUrl(QUrl.fromLocalFile(self.indirmeKlasoru))

    # ── Pencere ve sistem ────────────────────────────────────────
    @Slot(bool)
    def renkSemasi(self, koyu):
        """Sayfaların prefers-color-scheme'i sistem temasıyla aynı (Qt 6.8+)."""
        try:
            from PySide6.QtCore import Qt
            QGuiApplication.styleHints().setColorScheme(Qt.ColorScheme.Dark if koyu else Qt.ColorScheme.Light)
        except (AttributeError, TypeError):
            pass

    @Slot(bool)
    def arkaPlanAyarla(self, acik):
        """Açıkken son pencere kapansa da uygulama sürer (pencere yalnız gizlenir)."""
        QGuiApplication.setQuitOnLastWindowClosed(not acik)

    @Slot(str)
    def disAc(self, adres):
        QDesktopServices.openUrl(QUrl(adres))

    @Slot()
    def cik(self):
        """Uygulamadan gerçekten çık. Arka plan kipinde pencere kapanmayı reddettiği (yalnız gizlendiği) için olay
        döngüsünden doğrudan çıkılır."""
        self.rozet(0)
        QTimer.singleShot(0, lambda: QGuiApplication.exit(0))
