"""WhatsApp arka ucu: resmi WhatsApp Web'i (web.whatsapp.com) gömülü olarak açan uygulamanın sistem tarafı.

  • Kalıcı web profili (~/.local/share/angora/whatsapp): oturum açık kalır, QR kodu bir kez okutulur.
  • Kullanıcı ajanı: motorun gerçek Chromium sürümüyle sade bir Chrome imzası ("QtWebEngine" belirteci olmadan);
    WhatsApp desteklenmeyen tarayıcı uyarısı vermez.
  • Web bildirimleri → org.freedesktop.Notifications (angora-bildirim → kabuk); bildirime tıklayınca pencere öne
    gelir ve WhatsApp ilgili sohbeti açar (sayfanın kendi onclick'i).
  • Dock rozeti: okunmamış sohbet sayısı com.canonical.Unity.LauncherEntry ile (kabuk Dock'u gösterir).
  • İndirmeler kullanıcının indirme klasörüne (XDG, ör. ~/İndirilenler); bitince bildirim.
  • Yazım denetimi: /usr/share/hunspell-bdic'teki Türkçe (ve İngilizce) sözlük varsa.
  • "Girişte başlat": ~/.config/autostart/angora-whatsapp.desktop (arka planda, penceresiz açılır).
D-Bus işleri Gio ile yapılır (Qt'nin olay döngüsü GLib tabanlıdır; tür imzaları tam tutturulur)."""
import os
import re
import sys
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QStandardPaths, QUrl, QTimer
from PySide6.QtGui import QDesktopServices, QGuiApplication

KIMLIK = "angora-whatsapp"
VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "whatsapp")
OTOBASLAT = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "autostart",
                         KIMLIK + ".desktop")
SOZLUK_DIZINLERI = ["/usr/share/hunspell-bdic", "/usr/share/qt6/qtwebengine_dictionaries"]
WEB = "https://web.whatsapp.com/"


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
    # Sayfaların prefers-color-scheme'i (WhatsApp giriş/QR ekranı buna bakar): Blink 0 = koyu, 1 = açık.
    # Motor açılışında bir kez okunur (açıkken tema değişince WhatsApp'ın kendi teması Ana.qml'den anında değişir).
    # Not: WhatsApp'ın QR giriş paneli koyu temada da açık (bej) çizilir; bu WhatsApp'ın tasarımı.
    if "preferredColorScheme" not in bayrak:
        try:
            from . import araclar
            koyu = araclar.ayar_oku().get("koyu", True) is not False
        except Exception:  # noqa: BLE001
            koyu = True
        bayrak += " --blink-settings=preferredColorScheme=%d" % (0 if koyu else 1)
    os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = bayrak.strip()


def adres_cevir(arg):
    """whatsapp://send?phone=…&text=… ve wa.me bağlantıları → web.whatsapp.com adresi; uygun değilse ""."""
    arg = (arg or "").strip()
    if arg.startswith("whatsapp://"):
        u = QUrl(arg)
        yol = (u.host() or u.path().lstrip("/")) or "send"
        sorgu = u.query()
        if yol == "send":
            return WEB + "send" + ("?" + sorgu if sorgu else "")
        return WEB
    m = re.match(r"^https?://(?:api\.)?wa\.me/(\+?\d+)?/?(?:\?(.*))?$", arg)
    if m:
        parca = []
        if m.group(1):
            parca.append("phone=" + m.group(1).lstrip("+"))
        if m.group(2):
            parca.append(m.group(2))
        return WEB + "send" + ("?" + "&".join(parca) if parca else "")
    if arg.startswith("https://web.whatsapp.com"):
        return arg
    return ""


class _Gio:
    """Oturum veri yolu (Gio). Yoksa (önizleme, Windows) her şey sessizce boşa düşer."""
    def __init__(self):
        self.bag = None
        try:
            import gi
            gi.require_version("Gio", "2.0")
            from gi.repository import Gio, GLib
            self.Gio, self.GLib = Gio, GLib
            self.bag = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        except Exception as e:  # noqa: BLE001
            print("angora-whatsapp: oturum veri yolu yok:", e, file=sys.stderr)


class WhatsAppArka(QObject):
    """QML'de 'WhatsApp' adıyla görünür."""
    goster = Signal()                 # pencereyi öne getir (bildirime tıklandı)
    girisDegisti = Signal()
    sozlukDegisti = Signal()
    indirmeDegisti = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        os.makedirs(VERI, mode=0o700, exist_ok=True)
        try:
            os.chmod(VERI, 0o700)
        except OSError:
            pass
        self._gio = _Gio()
        self._bildirimler = {}        # nid → QWebEngineNotification (sahiplik bizde: referans tutulmalı)
        self._etiketler = {}          # WhatsApp etiketi (tag) → nid (aynı sohbetin bildirimi yerinde güncellenir)
        self._indirmeler = {}         # nid → dosya yolu (indirme bildirimi)
        self._son_rozet = -1
        self._sozluk = []
        self._etkin_indirme = 0
        try:    # sayfa ayarları görünüm kurulurken okunur: renk şeması QML yüklenmeden önce
            from . import araclar
            self.renkSemasi(araclar.ayar_oku().get("koyu", True) is not False)
        except Exception:  # noqa: BLE001
            pass
        self._profil = self._profil_kur()
        self._sinyaller()

    # ── Web profili ──────────────────────────────────────────────
    def _profil_kur(self):
        try:
            from PySide6.QtWebEngineQuick import QQuickWebEngineProfile
        except ImportError:
            return None
        pr = QQuickWebEngineProfile(self)
        pr.setStorageName("angora-whatsapp")
        pr.setOffTheRecord(False)
        pr.setPersistentStoragePath(VERI)
        pr.setCachePath(os.path.join(VERI, "onbellek"))
        pr.setPersistentCookiesPolicy(QQuickWebEngineProfile.PersistentCookiesPolicy.ForcePersistentCookies)
        pr.setHttpUserAgent(self._tarayici(pr.httpUserAgent()))
        pr.setHttpAcceptLanguage("tr-TR,tr;q=0.9,en-US;q=0.8,en;q=0.7")
        pr.setDownloadPath(self.indirmeKlasoru)
        try:    # mikrofon/kamera kararları uygulamada (Ana.qml) saklanır; "İzinleri Sıfırla" gerçekten sıfırlasın
            pr.setPersistentPermissionsPolicy(QQuickWebEngineProfile.PersistentPermissionsPolicy.AskEveryTime)
        except AttributeError:
            pass
        # Yazım denetimi: Türkçe (+ İngilizce) sözlük bulunursa
        dizin = os.environ.get("QTWEBENGINE_DICTIONARIES_PATH", "")
        diller = [d for d in ("tr_TR", "en_US") if dizin and os.path.isfile(os.path.join(dizin, d + ".bdic"))]
        if diller:
            pr.setSpellCheckLanguages(diller)
            pr.setSpellCheckEnabled(True)
        self._sozluk = diller
        pr.presentNotification.connect(self._bildirim_goster)
        pr.downloadRequested.connect(self._indirme)
        return pr

    @staticmethod
    def _tarayici(varsayilan):
        """Gerçek Chromium sürümü korunur, yalnız 'QtWebEngine/x' belirteci çıkarılır."""
        surum = ""
        try:
            from PySide6.QtWebEngineCore import qWebEngineChromiumVersion
            surum = qWebEngineChromiumVersion().split(".")[0]
        except Exception:  # noqa: BLE001
            m = re.search(r"Chrome/(\d+)", varsayilan or "")
            surum = m.group(1) if m else ""
        surum = surum or "122"
        return ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
                f"Chrome/{surum}.0.0.0 Safari/537.36")

    profil = Property(QObject, lambda s: s._profil, constant=True)
    webVar = Property(bool, lambda s: s._profil is not None, constant=True)
    sozluk = Property("QStringList", lambda s: s._sozluk, notify=sozlukDegisti)

    @Property(str, constant=True)
    def indirmeKlasoru(self):
        d = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DownloadLocation)
        return d or os.path.expanduser("~/Downloads")

    @Slot(str, result=str)
    def adres(self, arg):
        return adres_cevir(arg)

    # ── Tema: WhatsApp Web'in kendi koyu/açık teması sistemle aynı ─
    @Slot(bool, result=str)
    def temaBetigi(self, koyu):
        k = "true" if koyu else "false"
        return ("(function(){try{localStorage.setItem('theme',JSON.stringify('%s'));"
                "localStorage.setItem('system-theme-mode','false');}catch(e){}"
                "var b=function(){if(document.body)document.body.classList.toggle('dark',%s)};"
                "if(document.body)b();else document.addEventListener('DOMContentLoaded',b);})();"
                % ("dark" if koyu else "light", k))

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
                b.click()             # WhatsApp sohbeti açar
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
        ip = {"desktop-entry": V("s", KIMLIK)}
        for k, v in ipucu.items():
            ip[k] = V("b", v) if isinstance(v, bool) else V("s", str(v))
        param = V("(susssasa{sv}i)", ("WhatsApp", int(yerine), simge, baslik, govde, eylemler, ip, -1))

        def bitti(bag, sonuc):
            try:
                nid = bag.call_finish(sonuc).unpack()[0]
            except Exception as e:  # noqa: BLE001
                print("angora-whatsapp: bildirim gönderilemedi:", e, file=sys.stderr)
                return
            if geri:
                geri(nid)
        g.bag.call("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications",
                   "Notify", param, g.GLib.VariantType("(u)"), g.Gio.DBusCallFlags.NONE, 5000, None, bitti)

    def _bildirim_goster(self, bildirim):
        """WhatsApp Web'in Notification API çağrısı."""
        simge = "whatsapp"
        try:
            resim = bildirim.icon()
            if resim is not None and not resim.isNull():
                gecici = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "angora-whatsapp")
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
        # WhatsApp kendi bildirim sesini çalar: kabuk ikinci bir ses çalmasın
        self._bildir(bildirim.title() or "WhatsApp", bildirim.message() or "", simge, ["default", "Aç"],
                     {"suppress-sound": True, "category": "im.received"}, yerine, geldi)
        try:
            bildirim.show()
        except RuntimeError:
            pass

    def _web_kapatti(self, nid):
        """WhatsApp bildirimi kendisi kapattı (sohbet okundu): sistem bildirimi de kalkar."""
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
            g.bag.emit_signal(None, "/org/angoraos/WhatsApp", "com.canonical.Unity.LauncherEntry", "Update",
                              V("(sa{sv})", ("application://%s.desktop" % KIMLIK,
                                             {"count": V("x", n), "count-visible": V("b", n > 0)})))
            self._son_rozet = n
        except Exception as e:  # noqa: BLE001
            print("angora-whatsapp: rozet gönderilemedi:", e, file=sys.stderr)

    # ── İndirmeler ───────────────────────────────────────────────
    etkinIndirme = Property(int, lambda s: s._etkin_indirme, notify=indirmeDegisti)

    def _indirme(self, istek):
        klasor = self.indirmeKlasoru
        os.makedirs(klasor, exist_ok=True)
        ad = os.path.basename(istek.downloadFileName() or "") or "WhatsApp dosyası"
        kok, uz = os.path.splitext(ad)
        aday, i = ad, 2
        while os.path.exists(os.path.join(klasor, aday)):
            aday = f"{kok} ({i}){uz}"
            i += 1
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

    # ── Girişte başlat / arka planda çalışma ─────────────────────
    @Property(bool, notify=girisDegisti)
    def giristeBaslat(self):
        return os.path.isfile(OTOBASLAT)

    @Slot(bool)
    def giristeBaslatAyarla(self, acik):
        try:
            if acik:
                os.makedirs(os.path.dirname(OTOBASLAT), exist_ok=True)
                with open(OTOBASLAT, "w", encoding="utf-8") as f:
                    f.write("[Desktop Entry]\nType=Application\nName=WhatsApp\nComment=Mesaj bildirimleri için arka planda\n"
                            f"Icon=whatsapp\nExec={KIMLIK} --arka\nX-GNOME-Autostart-enabled=true\nNoDisplay=false\n")
            elif os.path.isfile(OTOBASLAT):
                os.remove(OTOBASLAT)
        except OSError as e:
            print("angora-whatsapp: girişte başlat ayarlanamadı:", e, file=sys.stderr)
        self.girisDegisti.emit()

    @Slot(bool)
    def renkSemasi(self, koyu):
        """Sayfaların prefers-color-scheme'i (WhatsApp giriş ekranı buna bakar) sistem temasıyla aynı (Qt 6.8+)."""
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
        """Uygulamadan gerçekten çık. QGuiApplication.quit() önce pencereleri kapatmayı dener; arka plan kipinde
        pencere kapanmayı reddettiği (yalnız gizlendiği) için olay döngüsünden doğrudan çıkılır."""
        self.rozet(0)
        QTimer.singleShot(0, lambda: QGuiApplication.exit(0))
