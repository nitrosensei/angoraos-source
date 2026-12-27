"""Ortak yardımcılar: komut çalıştırma, ayar dosyası, .desktop okuma."""
import configparser
import glob
import json
import locale
import os
import shlex
import subprocess
import urllib.parse

AYAR_DIZINI = os.path.expanduser("~/.config/angora")
AYAR_DOSYASI = os.path.join(AYAR_DIZINI, "ayarlar.json")

VARSAYILAN = {
    "koyu": True,
    "vurgu": "#0A84FF",
    "duvar": "/usr/share/backgrounds/angora/kapadokya.jpg",
    "dock": ["angora-dosyalar", "firefox-esr", "angora-whatsapp", "org.gnome.Console", "angora-magaza",
             "angora-metin", "onlyoffice-desktopeditors", "angora-ayarlar"],
    "dock_boyut": 56,
    "buyutme": True,
    "rahatsiz_etme": False,
    "saat_saniye": False,
    "saat_24": True,
}


GIRIS_DIZINI = "/var/lib/angora/giris"


def giris_esitle(duvar=None):
    """Giriş ekranı (SDDM) ev klasörünü okuyamaz: duvar kâğıdı ve hesap resmi ortak klasöre kopyalanır.
    /var/lib/angora/giris/<kullanıcı>/{duvar.jpg,yuz.png} — macOS'taki gibi girişte kendi duvar kâğıdın görünür."""
    import pwd
    import shutil
    try:
        ad = pwd.getpwuid(os.getuid()).pw_name
        hedef = os.path.join(GIRIS_DIZINI, ad)
        if not os.path.isdir(GIRIS_DIZINI):
            return
        os.makedirs(hedef, mode=0o755, exist_ok=True)
        if os.stat(hedef).st_uid != os.getuid():
            return
        duvar = duvar or ayar_oku().get("duvar")
        if duvar and os.path.isfile(duvar):
            gecici = os.path.join(hedef, ".duvar.jpg")
            try:
                from PySide6.QtGui import QImage
                from PySide6.QtCore import Qt
                r = QImage(duvar)
                if r.isNull():
                    raise OSError
                if r.width() > 2560:
                    r = r.scaledToWidth(2560, Qt.SmoothTransformation)
                r.save(gecici, "JPG", 90)
            except (ImportError, OSError):
                shutil.copyfile(duvar, gecici)
            os.chmod(gecici, 0o644)
            os.replace(gecici, os.path.join(hedef, "duvar.jpg"))
        yuz = os.path.expanduser("~/.face")
        if os.path.isfile(yuz):
            shutil.copyfile(yuz, os.path.join(hedef, "yuz.png"))
            os.chmod(os.path.join(hedef, "yuz.png"), 0o644)
    except OSError:
        pass


def calistir(komut, girdi=None, zaman=10):
    """Komutu çalıştırır; (kod, çıktı) döner. Hata durumunda kod != 0."""
    try:
        r = subprocess.run(komut if isinstance(komut, list) else shlex.split(komut),
                           input=girdi, capture_output=True, text=True, timeout=zaman)
        return r.returncode, (r.stdout or "") + (r.stderr if r.returncode else "")
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, str(e)


SISTEM_ERISIM = "/etc/angora/erisim.json"   # kurulumda seçilen erişilebilirlik ayarları (angora-kur, angora-ilk-bitir)


def ayar_oku():
    a = dict(VARSAYILAN)
    # Kurulumda açılan Sesli Anlatım, Büyüteç vb. yeni hesapların ve Kurulum Yardımcısı'nın başlangıç ayarıdır;
    # kullanıcı kendi ayarını değiştirdiyse onunki geçerlidir.
    try:
        with open(SISTEM_ERISIM, encoding="utf-8") as f:
            a.update(json.load(f))
    except (OSError, ValueError):
        pass
    try:
        with open(AYAR_DOSYASI, encoding="utf-8") as f:
            a.update(json.load(f))
    except (OSError, ValueError):
        pass
    # Eski metin düzenleyici (gnome-text-editor) sistemden kaldırıldı; Dock'taki yeri yenisine geçer.
    if isinstance(a.get("dock"), list) and "org.gnome.TextEditor" in a["dock"]:
        a["dock"] = ["angora-metin" if k == "org.gnome.TextEditor" else k for k in a["dock"]]
        if a["dock"].count("angora-metin") > 1:
            a["dock"] = [k for i, k in enumerate(a["dock"]) if k != "angora-metin" or a["dock"].index(k) == i]
    return a


def ayar_yaz(a):
    os.makedirs(AYAR_DIZINI, exist_ok=True)
    gecici = AYAR_DOSYASI + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(a, f, ensure_ascii=False, indent=2)
    os.replace(gecici, AYAR_DOSYASI)


# ── .desktop dosyaları ───────────────────────────────────────────
# Debian paketlerinin getirdiği teknik/yardımcı girdiler Launchpad'de ve aramada görünmez (programlar sistemde
# kalır, "Birlikte Aç" ve varsayılan uygulama seçimi bunları görmeye devam eder). Liste paket dosyasına değil
# koda bağlı: apt güncellemesi .desktop'ı yeniden yazsa da, ileride kurulan bir paket bu girdileri getirse de
# gizli kalır. Kullanıcı ~/.local/share/applications'a kendi kopyasını koyarsa ona dokunulmaz.
GIZLI_UYGULAMALAR = {
    # Terminal içi araçlar ve eski X terminalleri (Terminal zaten var)
    "debian-xterm", "debian-uxterm", "xterm", "uxterm", "vim", "gvim", "nvim", "nano", "htop", "btop", "info",
    "lstopo", "reportbug", "display-im6.q16", "display-im7.q16", "mpv",
    # Ağ keşfi, kamera test araçları, giriş yöntemi ve masaüstü teknik ayarları
    "avahi-discover", "bssh", "bvnc", "qv4l2", "qvidcap", "ibus-setup", "im-config", "nm-connection-editor",
    "ca.desrt.dconf-editor", "dconf-editor",
    # pavucontrol burada DEĞİL: kalıpla gelmez, yalnız kullanıcı kendi kurarsa vardır; kurduğu uygulamayı
    # Launchpad'de ve aramada bulamıyordu (0.9 geri bildirimi). Sistemle gelmeyen araç gizlenmez.
    "blueman-manager", "blueman-adapters", "org.kde.kscreen", "kde-mimeapps", "org.kde.kinfocenter",
    "systemsettings", "kdesystemsettings", "org.kde.systemsettings", "org.gnome.Evince-previewer",
    # Görev Yöneticisi'nin kopyaları
    "org.gnome.SystemMonitor", "gnome-system-monitor", "org.kde.plasma-systemmonitor", "org.kde.ksysguard",
    # Uzak Masaüstü uygulamasının arkada kullandığı istemciler
    "remote-viewer", "xtigervncviewer", "vncviewer", "sdl-freerdp3", "xfreerdp3", "wlfreerdp3",
    "sdl-freerdp", "xfreerdp", "wlfreerdp",
    # Geliştirici araçları (Qt, Electron, Android)
    "designer", "assistant", "linguist", "qdbusviewer", "org.qt.designer", "org.qt.assistant",
    "org.qt.linguist", "org.qt.qdbusviewer", "designer-qt6", "assistant-qt6", "linguist-qt6",
    "qdbusviewer-qt6", "org.qt.designer6", "org.qt.assistant6", "org.qt.linguist6", "org.qt.qdbusviewer6",
    "electron", "android-studio",
    # Sistemle ya da oyun paketiyle gelen teknik araçlar (Lutris'in önerdiği MIDI denetçisi ve winetricks, terminalde
    # çalışan GPU izleyici): komut olarak dururlar; GPU Görev Yöneticisi'nde ve Performans'ta zaten var
    "nvtop", "org.rncbc.qsynth", "winetricks",
}
GIZLI_ONEKLER = ("python3.", "org.freedesktop.IBus.", "ibus-", "openjdk-", "electron")

# Yalnız ilgili donanım varken görünen girdiler: NVIDIA ayarları NVIDIA sürücüsü çalışmıyorsa (ör. sanal makine) anlamsız.
# "AngoraOS'u Yükle" yalnız kurulum belleğinde görünür: kurucu kaydı siliyordu ama ilk güncellemede kur.sh geri getiriyordu.
NVIDIA_UYGULAMALARI = {"nvidia-settings", "com.nvidia.nvidia-settings"}
_nvidia_var = None


def nvidia_calisiyor():
    """NVIDIA sürücüsü çalışıyor mu (kart varken sürücü yüklenmemişse NVIDIA ayarları boş pencere açar). Bir kez okunur."""
    global _nvidia_var
    if _nvidia_var is None:
        _nvidia_var = os.path.exists("/proc/driver/nvidia/version")
    return _nvidia_var


def canli_ortam():
    """Kurulum belleğinden (ISO) mi çalışılıyor."""
    return os.path.isdir("/run/live/medium")

# Türkçe adı olmayan ya da yanlış çevrilmiş girdilerin Launchpad'deki adı (eski ad aramada bulunmaya devam eder)
TR_ADLAR = {
    "firefox-esr": "Firefox",
    "io.github.celluloid_player.Celluloid": "Video Oynatıcı",
    "onlyoffice-desktopeditors": "ONLYOFFICE",
    "org.gnome.FileRoller": "Arşiv Yöneticisi",
    "org.gnome.Console": "Terminal",
    "steam": "Steam",                       # paketin adı "Install Steam"
    "com.usebottles.bottles": "Bottles",    # çevirisi "şişeler"
}


# Başka projelerin sistem uygulamalarında Angora takımının simgesi (Dock, Launchpad, arama, pencere değiştirici).
# Paketin .desktop dosyasına dokunulmaz: güncellemede geri gelmez, uygulamanın kendi simgesi GTK içinde aynı kalır.
SIMGELER = {
    "org.gnome.Console": "angora-terminal",
}


def uygulama_dizinleri():
    veri = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
    ev = os.path.expanduser("~/.local/share")
    ekler = [ev, ev + "/flatpak/exports/share", "/var/lib/flatpak/exports/share"]
    dizinler = []
    for d in ekler + veri:
        p = os.path.join(d, "applications")
        if os.path.isdir(p) and p not in dizinler:
            dizinler.append(p)
    return dizinler


def _yerel(bolum, anahtar):
    dil = (os.environ.get("LANG") or "tr_TR").split(".")[0]
    for k in (f"{anahtar}[{dil}]", f"{anahtar}[{dil.split('_')[0]}]", anahtar):
        if k in bolum:
            return bolum[k]
    return ""


def masaustu_oku(yol):
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(yol, encoding="utf-8")
    except (configparser.Error, UnicodeDecodeError):
        return None
    if "Desktop Entry" not in c:
        return None
    b = c["Desktop Entry"]
    if b.get("Type") != "Application":
        return None
    gizli = b.get("NoDisplay", "false") == "true" or b.get("Hidden", "false") == "true"
    only = [x for x in b.get("OnlyShowIn", "").split(";") if x]
    notin = [x for x in b.get("NotShowIn", "").split(";") if x]
    if (only and "Angora" not in only and "GNOME" not in only) or "Angora" in notin:
        gizli = True
    kimlik = os.path.basename(yol)[:-8]
    ad = _yerel(b, "Name") or kimlik
    anahtar = _yerel(b, "Keywords")
    simge = b.get("Icon", "application-x-executable")
    if not yol.startswith(os.path.expanduser("~/.local/share/applications")):
        if kimlik in GIZLI_UYGULAMALAR or kimlik.startswith(GIZLI_ONEKLER):
            gizli = True
        if kimlik in NVIDIA_UYGULAMALARI and not nvidia_calisiyor():
            gizli = True
        if kimlik == "angora-kurulum" and not canli_ortam():
            gizli = True
        simge = SIMGELER.get(kimlik, simge)
        if kimlik in TR_ADLAR and (os.environ.get("LANG") or "tr_TR").startswith("tr"):
            anahtar = ";".join(x for x in (anahtar.rstrip(";"), b.get("Name", ""), ad) if x) + ";"
            ad = TR_ADLAR[kimlik]
    return {
        "id": kimlik,
        "ad": ad,
        "aciklama": _yerel(b, "Comment") or _yerel(b, "GenericName"),
        "simge": simge,
        "exec": b.get("Exec", ""),
        "terminal": b.get("Terminal", "false") == "true",
        "kategori": b.get("Categories", ""),
        "wmclass": b.get("StartupWMClass", ""),
        "mime": [m for m in b.get("MimeType", "").split(";") if m],
        "anahtar": anahtar,
        "gizli": gizli,
        "yol": yol,
    }


def uygulamalar(gizlileri_de=False):
    sonuc = {}
    sabit = set(ayar_oku().get("dock") or [])     # Dock'a sabitlenen uygulama hiçbir zaman gizlenmez (Dock'tan düşerdi)
    for d in uygulama_dizinleri():
        for yol in glob.glob(os.path.join(d, "*.desktop")):
            k = os.path.basename(yol)[:-8]
            if k in sonuc:
                continue
            u = masaustu_oku(yol)
            if u:
                if k in sabit:
                    u["gizli"] = False
                sonuc[k] = u
    liste = [u for u in sonuc.values() if gizlileri_de or not u["gizli"]]
    try:
        locale.setlocale(locale.LC_COLLATE, "tr_TR.UTF-8")
        liste.sort(key=lambda u: locale.strxfrm(u["ad"].lower()))
    except locale.Error:
        liste.sort(key=lambda u: u["ad"].lower())
    return liste


def exec_ayikla(exec_satiri, dosyalar=()):
    parcalar = []
    for p in shlex.split(exec_satiri):
        if p in ("%f", "%u"):
            parcalar += list(dosyalar[:1])
        elif p in ("%F", "%U"):
            parcalar += list(dosyalar)
        elif p in ("%i", "%c", "%k") or (len(p) == 2 and p[0] == "%"):
            continue
        else:
            parcalar.append(p.replace("%%", "%"))
    return parcalar


def zamanlayici(ebeveyn, aralik, tek=False):
    from PySide6.QtCore import QTimer
    z = QTimer(ebeveyn)
    z.setInterval(aralik)
    z.setSingleShot(tek)
    return z


def medya_kapagi(adres):
    """Oynatıcının bildirdiği kapak adresi (mpris:artUrl), masaüstünün okuyabileceği biçimde.
    Flatpak uygulamaları (Chrome…) kapağı kendi yalıtılmış /tmp'sine yazar; orası dışarıdan
    $XDG_RUNTIME_DIR/.flatpak/<uygulama>/tmp altındadır."""
    if not adres.startswith("file:///tmp/"):
        return adres
    yol = os.path.normpath(urllib.parse.unquote(adres[7:]))
    if os.path.exists(yol) or not yol.startswith("/tmp/"):
        return adres
    kok = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", ".flatpak")
    for tmp in glob.glob(os.path.join(glob.escape(kok), "*", "tmp")):
        aday = os.path.join(tmp, yol[5:])
        if os.path.isfile(aday):
            return "file://" + urllib.parse.quote(aday)
    return ""
