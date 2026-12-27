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

from PySide6.QtCore import Signal, Slot, Property, QUrl

from .web_temel import WebArkaTemel, chromium_hazirla, veri_kok  # noqa: F401  (calistir.py chromium_hazirla'yı buradan alır)

KIMLIK = "angora-whatsapp"
VERI = os.path.join(veri_kok(), "whatsapp")
OTOBASLAT = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "autostart",
                         KIMLIK + ".desktop")
WEB = "https://web.whatsapp.com/"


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


class WhatsAppArka(WebArkaTemel):
    """QML'de 'WhatsApp' adıyla görünür. Profil, bildirim, rozet ve indirmeler ortak temelde (web_temel.py)."""
    girisDegisti = Signal()

    def __init__(self, parent=None):
        super().__init__(KIMLIK, "WhatsApp", VERI, "whatsapp", "/org/angoraos/WhatsApp", "angora-whatsapp", parent)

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
