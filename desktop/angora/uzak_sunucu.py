"""“Bu bilgisayara uzaktan bağlanılmasına izin ver”: KDE'nin KRDP sunucusu (Debian trixie: krdp 6.3, KWin 6.3 ile aynı sürüm).
krdpserver çalışan Wayland oturumunu RDP ile paylaşır (Windows'taki Uzak Masaüstü'nden farkı: ekran kilitlenmez,
bağlanan kişi sizinle aynı masaüstünü görür). --plasma ile KWin'in kendi ekran yakalama protokolünü kullanır;
KWin bu izni /usr/share/applications/org.kde.krdp.desktop içindeki X-KDE-Wayland-Interfaces satırıyla verir.
  ~/.config/krdpserverrc                          → port ve izin verilen kullanıcı (KRDP'nin kendi ayar dosyası)
  anahtarlık (QtKeychain: server=KRDP, user=ad)   → parola (uzak_anahtar.krdp_kaydet)
  ~/.config/systemd/user/angora-uzak-sunucu.service → hizmet; "oturum açılınca başlat" = default.target'a bağlı"""
import configparser
import os
import shutil
import socket
import subprocess

from . import uzak_anahtar, uzak_kesif

KONFIG = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
KRDP_AYAR = os.path.join(KONFIG, "krdpserverrc")
BIRIM_ADI = "angora-uzak-sunucu.service"
BIRIM = os.path.join(KONFIG, "systemd", "user", BIRIM_ADI)

BIRIM_METNI = """[Unit]
Description=AngoraOS Uzak Masaüstü sunucusu (KRDP)
# Oturum açılırken Wayland ortamı henüz aktarılmamış olabilir: hazır olana kadar yeniden dene
StartLimitIntervalSec=0

[Service]
Type=exec
Environment=QT_QPA_PLATFORM=wayland
ExecStartPre=/bin/sh -c 'test -n "$$WAYLAND_DISPLAY"'
ExecStart={krdp} --plasma --port {port}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
"""


def _systemctl(*arg, zaman=15):
    try:
        r = subprocess.run(["systemctl", "--user"] + list(arg), capture_output=True, text=True, timeout=zaman)
        return r.returncode, (r.stdout + r.stderr).strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 1, str(e)


def _ayar_oku():
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(KRDP_AYAR, encoding="utf-8")
    except (configparser.Error, UnicodeDecodeError):
        pass
    if "General" not in c:
        c["General"] = {}
    return c


def _ayar_yaz(kullanici, port):
    c = _ayar_oku()
    c["General"]["ListenPort"] = str(port)
    c["General"]["Users"] = kullanici
    os.makedirs(os.path.dirname(KRDP_AYAR), exist_ok=True)
    with open(KRDP_AYAR, "w", encoding="utf-8") as f:
        c.write(f, space_around_delimiters=False)


def makine_adi():
    ad = socket.gethostname()
    return ad + ".local" if uzak_kesif.avahi_var() and "." not in ad else ad


def durum():
    krdp = shutil.which("krdpserver")
    c = _ayar_oku()["General"]
    kullanicilar = [k for k in (c.get("Users", "") or "").split(",") if k]
    try:
        port = int(c.get("ListenPort", "3389"))
    except ValueError:
        port = 3389
    d = {"kurulu": bool(krdp), "calisiyor": False, "otomatik": False, "baslatiliyor": False,
         "kullanici": kullanicilar[0] if kullanicilar else "", "port": port, "makine": makine_adi(),
         "adresler": uzak_kesif.yerel_adresler(), "systemd": bool(shutil.which("systemctl")),
         "anahtarlik": uzak_anahtar.var()}
    if krdp and d["systemd"]:
        etkin = _systemctl("is-active", BIRIM_ADI)[1]
        d["calisiyor"] = etkin == "active"
        d["baslatiliyor"] = etkin in ("activating", "reloading")
        d["otomatik"] = _systemctl("is-enabled", BIRIM_ADI)[1] == "enabled"
    return d


def ac(kullanici, parola, port=3389, otomatik=False):
    """(başarı, ileti). parola boşsa anahtarlıktaki mevcut parola kullanılır."""
    krdp = shutil.which("krdpserver")
    if not krdp:
        return False, "KRDP kurulu değil."
    if not kullanici or not uzak_anahtar.var():
        return False, "Parolayı saklamak için anahtarlık bulunamadı (libsecret-tools ve gnome-keyring gerekli)."
    if parola:
        if not uzak_anahtar.krdp_kaydet(kullanici, parola):
            return False, "Parola anahtarlığa kaydedilemedi. Anahtarlık kilitli olabilir."
    elif not uzak_anahtar.krdp_var_mi(kullanici):
        return False, "Bağlanacak kişilerin kullanacağı bir parola belirleyin."
    _ayar_yaz(kullanici, port)
    os.makedirs(os.path.dirname(BIRIM), exist_ok=True)
    with open(BIRIM, "w", encoding="utf-8") as f:
        f.write(BIRIM_METNI.format(krdp=krdp, port=int(port)))
    _systemctl("daemon-reload")
    if otomatik:
        _systemctl("enable", BIRIM_ADI)
    else:
        _systemctl("disable", BIRIM_ADI)
    k, c = _systemctl("restart", BIRIM_ADI)
    if k != 0:
        return False, "Sunucu başlatılamadı: " + c
    return True, ""


def kapat():
    _systemctl("disable", "--now", BIRIM_ADI)
    return True, ""


def otomatik_ayarla(acik):
    if not os.path.isfile(BIRIM):
        return False, "Önce uzaktan bağlanmaya izin verin."
    k, c = _systemctl("enable" if acik else "disable", BIRIM_ADI)
    return k == 0, c if k else ""
