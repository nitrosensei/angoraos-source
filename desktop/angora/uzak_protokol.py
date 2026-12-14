"""Uzak Masaüstü: protokoller, istemci komutları, adres çözümleme, .rdp dosyaları ve hata iletileri.
Saf Python (Qt yok); uzak_arka.py kullanır. Parolalar hiçbir zaman komut satırına yazılmaz:
  RDP   → FreeRDP 3 "/args-from:stdin": tüm argümanlar (parola dahil) satır satır stdin'den okunur
  VNC   → remote-viewer: 0600 .vv dosyası (delete-this-file=1, okununca silinir) · TigerVNC: VNC_PASSWORD ortamı
  SPICE → remote-viewer .vv dosyası
  SSH   → terminalde ssh; kayıtlı parola SSH_ASKPASS yardımcısıyla anahtarlıktan okunur
  X2Go  → pyhoca-cli (python3-x2go); parola varsa "--from-stdin" satırıyla stdin'den verilir"""
import os
import re
import shutil
import tempfile
import time
from urllib.parse import unquote

# kimlik, ad, açıklama, varsayılan port, renk, Debian paketi, istemci adayları (öncelik sırasıyla)
PROTOKOLLER = [
    {"kimlik": "rdp", "dostAd": "Uzak Masaüstü", "ad": "RDP", "uzunAd": "Uzak Masaüstü (RDP)", "aciklama": "Windows ve RDP sunucusu olan bilgisayarlar",
     "port": 3389, "renk": "#0A84FF", "paket": "freerdp3-sdl"},
    {"kimlik": "vnc", "dostAd": "Ekran Paylaşımı", "ad": "VNC", "uzunAd": "VNC", "aciklama": "macOS Ekran Paylaşma, Raspberry Pi, Linux VNC sunucuları",
     "port": 5900, "renk": "#FF9F0A", "paket": "virt-viewer"},
    {"kimlik": "ssh", "dostAd": "Terminal", "ad": "SSH", "uzunAd": "SSH (Güvenli Kabuk)", "aciklama": "Sunuculara terminalden bağlanın",
     "port": 22, "renk": "#30D158", "paket": "openssh-client"},
    {"kimlik": "spice", "dostAd": "Sanal Makine", "ad": "SPICE", "uzunAd": "SPICE", "aciklama": "Sanal makineler (Proxmox, virt-manager, QEMU)",
     "port": 5900, "renk": "#BF5AF2", "paket": "virt-viewer"},
    {"kimlik": "x2go", "dostAd": "Linux Oturumu", "ad": "X2Go", "uzunAd": "X2Go", "aciklama": "Linux sunucularda ayrı uzak masaüstü oturumu (SSH üzerinden NX)",
     "port": 22, "renk": "#8E8E93", "paket": "pyhoca-cli"},
]
PROTOKOL = {p["kimlik"]: p for p in PROTOKOLLER}

# Karşı bilgisayarın türü (keşiften gelir: mDNS _device-info/_workstation/_adb, tarama ipuçları). Bilinirse kartta
# protokol simgesi yerine bu simge gösterilir; Mac'e VNC ile ekran paylaşımı "Mac" diye etiketlenir.
ISLETIMLER = {"angora": "AngoraOS", "mac": "Mac", "windows": "Windows", "linux": "Linux", "android": "Android"}


def simge_adi(protokol, isletim=""):
    """Paketlenmiş SVG adı (simgeler/uzak/<ad>.svg). Bilinen işletim sistemi önce, yoksa protokol simgesi."""
    return isletim if isletim in ISLETIMLER else (protokol if protokol in PROTOKOL else "rdp")


def dost_ad(protokol, isletim=""):
    """Kartta görünen sade etiket: "Mac", "AngoraOS", "Uzak Masaüstü", "Terminal"…"""
    if isletim == "mac" and protokol == "vnc":
        return "Mac"
    if isletim == "angora" and protokol == "rdp":
        return "AngoraOS"
    return PROTOKOL.get(protokol, PROTOKOL["rdp"])["dostAd"]

# RDP istemcileri: SDL istemcisi Wayland'de doğal çalışır, sertifika/kimlik iletişim kutuları kendinde.
# xfreerdp3 (XWayland) en çok özelliği destekleyen yedek; wlfreerdp3 FreeRDP 3'te bakımı azalmış en son seçenek.
RDP_ISTEMCILERI = [("sdl", ["sdl-freerdp3", "sdl-freerdp"]), ("x11", ["xfreerdp3", "xfreerdp"]),
                   ("wayland", ["wlfreerdp3", "wlfreerdp"])]
X2GO_ISTEMCILERI = [("pyhoca", ["pyhoca-cli"])]
VNC_ISTEMCILERI = [("remote-viewer", ["remote-viewer"]), ("tigervnc", ["xtigervncviewer", "vncviewer"])]
TERMINALLER = [["kgx", "--"], ["gnome-console", "--"], ["konsole", "-e"], ["foot"], ["x-terminal-emulator", "-e"], ["xterm", "-e"]]

VARSAYILAN_AYAR = {
    "rdp": {"ekran": "pencere", "cozunurluk": "otomatik", "dinamik": True, "cokluMonitor": False, "olcek": 100, "renk": 32,
            "pano": True, "ses": "yerel", "mikrofon": False, "surucu": "yok", "yazici": False, "hiz": "otomatik",
            "avc444": False, "arkaPlan": True, "yaziYumusatma": True, "animasyon": True, "gecit": "", "gecitKullanici": "",
            "gecitAyni": True, "nla": False, "yonetici": False, "istemci": "otomatik", "yenidenBaglan": True, "ekArg": ""},
    "vnc": {"istemci": "otomatik", "tamEkran": False, "saltOkunur": False, "paylasimli": True, "ekArg": ""},
    "ssh": {"anahtar": "", "x11": False, "sikistir": False, "atlama": "", "komut": "", "ekArg": ""},
    "spice": {"tamEkran": False, "usb": True, "ekArg": ""},
    "x2go": {"masaustu": "XFCE", "tamEkran": False, "cozunurluk": "1600x900", "ses": True, "pano": True, "hiz": "adsl",
             "anahtar": "", "ekArg": ""},
}
# X2Go sunucusunda başlatılabilen masaüstleri (python3-x2go _X2GO_DESKTOPSESSIONS adları)
X2GO_MASAUSTLERI = ["XFCE", "MATE", "LXDE", "KDE", "GNOME", "CINNAMON", "TERMINAL"]


def istemci_bul(adaylar, tercih="otomatik"):
    """[(tür, [ikili adları])] listesinden kurulu olan ilkini döner: (tür, tam yol) ya da ("", "")."""
    sirali = sorted(adaylar, key=lambda a: a[0] != tercih) if tercih and tercih != "otomatik" else adaylar
    for tur, adlar in sirali:
        for ad in adlar:
            y = shutil.which(ad)
            if y:
                return tur, y
    return "", ""


def terminal_bul():
    for t in TERMINALLER:
        if shutil.which(t[0]):
            return t
    return None


# ── Adres çözümleme (hızlı bağlan, URL'ler) ─────────────────────
def _host_port(metin):
    """"host", "host:port", "[v6]:port", "v6" → (host, port|0)."""
    metin = metin.strip().strip("/")
    m = re.match(r"^\[([^\]]+)\](?::(\d+))?$", metin)
    if m:
        return m.group(1), int(m.group(2) or 0)
    if metin.count(":") == 1:
        h, p = metin.split(":")
        if p.isdigit():
            return h, int(p)
        return h, 0
    return metin, 0


def adres_coz(metin, varsayilan="rdp"):
    """Hızlı bağlan metni → {protokol, adres, port, kullanici, alan}. Desteklenen biçimler:
    rdp://kullanici@host:3389 · vnc://host:5901 · ssh://kullanici@host:2222 · spice://host:5930
    rdp://full%20address=s:host:3389&username=s:ali (Microsoft URI) · host:5900 (port protokolü seçer) · host:1 (VNC ekranı)"""
    metin = (metin or "").strip()
    sonuc = {"protokol": varsayilan, "adres": "", "port": 0, "kullanici": "", "alan": ""}
    if not metin:
        return sonuc
    m = re.match(r"^([a-zA-Z][a-zA-Z0-9+.-]*)://(.*)$", metin)
    if m:
        sema, govde = m.group(1).lower(), m.group(2)
        if sema in ("rdp", "ms-rd"):
            sonuc["protokol"] = "rdp"
            if "=s:" in govde or "=i:" in govde:
                ayar = {}
                for parca in govde.split("&"):
                    parca = unquote(parca)
                    if "=" in parca:
                        a, d = parca.split("=", 1)
                        ayar[a.strip().lower()] = d.split(":", 1)[1] if ":" in d else d
                h, p = _host_port(ayar.get("full address", ""))
                sonuc.update(adres=h, port=p, kullanici=ayar.get("username", ""), alan=ayar.get("domain", ""))
                if "\\" in sonuc["kullanici"]:
                    sonuc["alan"], sonuc["kullanici"] = sonuc["kullanici"].split("\\", 1)
                return sonuc
        elif sema in ("vnc", "rfb"):
            sonuc["protokol"] = "vnc"
        elif sema in ("ssh", "sftp"):
            sonuc["protokol"] = "ssh"
        elif sema in ("spice", "spice+tls"):
            sonuc["protokol"] = "spice"
        elif sema == "x2go":
            sonuc["protokol"] = "x2go"
        govde = govde.split("?")[0].split("/")[0]
        metin = unquote(govde)
        acik_sema = True
    else:
        acik_sema = False
    if "@" in metin:
        k, metin = metin.rsplit("@", 1)
        sonuc["kullanici"] = k.split(":")[0]           # parola URL'de olsa bile alınmaz
        if "\\" in sonuc["kullanici"]:
            sonuc["alan"], sonuc["kullanici"] = sonuc["kullanici"].split("\\", 1)
    h, p = _host_port(metin)
    sonuc["adres"], sonuc["port"] = h, p
    if not acik_sema and p:
        if p == 22:
            sonuc["protokol"] = "ssh"
        elif p == 3389:
            sonuc["protokol"] = "rdp"
        elif 5900 <= p <= 5999 and varsayilan not in ("vnc", "spice"):
            sonuc["protokol"] = "vnc"
        elif 0 < p < 100 and varsayilan in ("rdp", "vnc"):
            sonuc["protokol"], sonuc["port"] = "vnc", 5900 + p       # host:1 → VNC ekran 1
    if sonuc["protokol"] == "vnc" and 0 < sonuc["port"] < 100:
        sonuc["port"] += 5900
    sonuc["kesin"] = acik_sema or bool(sonuc["port"])      # protokol önekten ya da porttan kesin belli mi
    return sonuc


ADRES_DESENI = re.compile(r"^[A-Za-z0-9_.:%\[\]-]{1,253}$")


def adres_gecerli(h):
    """Ana makine adı / IPv4 / IPv6. '-' ile başlayamaz (ssh/istemci seçeneği gibi yorumlanmasın)."""
    return bool(h) and not h.startswith("-") and bool(ADRES_DESENI.match(h))


def alan_gecerli(m):
    """Kullanıcı adı, etki alanı gibi alanlar: satır sonu içeremez (FreeRDP argümanları satır satır okunur), '-' ile başlayamaz."""
    return not m or ("\n" not in m and "\r" not in m and not m.startswith("-"))


def gosterim_adresi(b):
    """Kartlarda görünen kısa adres: kullanici@host:port (varsayılan port gizlenir)."""
    p = PROTOKOL.get(b.get("protokol"), {})
    adres = b.get("adres", "")
    if ":" in adres:
        adres = "[" + adres + "]"
    port = int(b.get("port") or 0)
    if port and port != p.get("port"):
        adres += ":" + str(port)
    k = b.get("kullanici") or ""
    if b.get("alan") and k:
        k = b["alan"] + "\\" + k
    return (k + "@" if k else "") + adres


def port_al(b):
    return int(b.get("port") or 0) or PROTOKOL.get(b.get("protokol"), {}).get("port", 0)


def _ayar(b):
    a = dict(VARSAYILAN_AYAR.get(b.get("protokol"), {}))
    a.update(b.get("ayar") or {})
    return a


def _ek_argumanlar(metin):
    import shlex
    try:
        return shlex.split(metin or "")
    except ValueError:
        return []


# ── RDP (FreeRDP 3) ─────────────────────────────────────────────
def rdp_argumanlari(b, parola="", gecit_parola="", istemci="sdl", ev=None):
    """FreeRDP 3 argümanları (her biri ayrı satır olarak /args-from:stdin ile verilir)."""
    a = _ayar(b)
    ev = ev or os.path.expanduser("~")
    host = b.get("adres", "")
    l = ["/v:" + ("[" + host + "]" if ":" in host else host), "/port:%d" % port_al(b), "/cert:tofu", "/log-level:WARN",
         "/title:" + (b.get("ad") or host)]
    if b.get("kullanici"):
        l.append("/u:" + b["kullanici"])
    if b.get("alan"):
        l.append("/d:" + b["alan"])
    if parola:
        l.append("/p:" + parola)
    # Ekran
    if a["ekran"] == "tamEkran":
        l.append("/f")
        if a["cokluMonitor"]:
            l.append("/multimon")
    else:
        cz = a["cozunurluk"]
        if re.match(r"^\d+x\d+$", str(cz)):
            l.append("/size:" + cz)
        elif cz == "otomatik":
            l.append("/size:90%")
    if a["dinamik"]:
        l.append("/dynamic-resolution")
    if int(a["olcek"] or 100) != 100:
        l.append("/scale-desktop:%d" % int(a["olcek"]))
    if int(a["renk"] or 32) in (8, 15, 16, 24, 32):
        l.append("/bpp:%d" % int(a["renk"]))
    # Yerel kaynaklar
    l.append("+clipboard" if a["pano"] else "-clipboard")
    if a["ses"] == "yerel":
        l.append("/sound")
    elif a["ses"] == "uzak":
        l.append("/audio-mode:1")
    else:
        l.append("/audio-mode:2")
    if a["mikrofon"]:
        l.append("/microphone")
    if a["surucu"] == "ev":
        l.append("/drive:Ev," + ev)
    elif a["surucu"] == "tum":
        l.append("/drives")
    if a["yazici"]:
        l.append("/printer")
    # Deneyim
    hiz = {"otomatik": "auto", "lan": "lan", "genis": "broadband-high", "orta": "broadband-low", "modem": "modem"}.get(a["hiz"], "auto")
    l.append("/network:" + hiz)
    l.append("/gfx:AVC444" if a["avc444"] else "/gfx")
    if hiz != "auto":
        l.append("+wallpaper" if a["arkaPlan"] else "-wallpaper")
        l.append("+fonts" if a["yaziYumusatma"] else "-fonts")
        l.append("+menu-anims" if a["animasyon"] else "-menu-anims")
    # Gelişmiş
    if a["gecit"]:
        g = "/gateway:g:" + a["gecit"]
        if a["gecitAyni"]:
            if b.get("kullanici"):
                g += ",u:" + b["kullanici"]
            if b.get("alan"):
                g += ",d:" + b["alan"]
            if parola:
                g += ",p:" + parola
        else:
            if a["gecitKullanici"]:
                g += ",u:" + a["gecitKullanici"]
            if gecit_parola:
                g += ",p:" + gecit_parola
        l.append(g + ",usage-method:detect")
    if a["nla"]:
        l.append("/sec:nla")
    if a["yonetici"]:
        l.append("/admin")
    if a["yenidenBaglan"]:
        l += ["/auto-reconnect", "/auto-reconnect-max-retries:5"]
    l += _ek_argumanlar(a["ekArg"])
    return l


def rdp_ortami(istemci):
    """SDL istemcisini doğrudan Wayland'de açar (yoksa XWayland)."""
    return {"SDL_VIDEODRIVER": "wayland,x11"} if istemci == "sdl" else {}


# FreeRDP hata kodları → sade Türkçe. (anahtar, başlık, açıklama, tür) — tür: kimlik | normal | sertifika | hata
RDP_HATALARI = [
    (("ERRCONNECT_LOGON_FAILURE", "STATUS_LOGON_FAILURE", "ERRCONNECT_WRONG_PASSWORD", "ERRCONNECT_AUTHENTICATION_FAILED",
      "SEC_E_LOGON_DENIED"),
     "Kullanıcı adı veya parola yanlış", "Bilgilerinizi denetleyip yeniden deneyin. Etki alanı hesabıysa “ETKİALANI\\kullanıcı” biçimini kullanın.", "kimlik"),
    (("ERRCONNECT_NO_OR_MISSING_CREDENTIALS",), "Kimlik bilgileri gerekli", "Bu bilgisayar bağlanmak için kullanıcı adı ve parola istiyor.", "kimlik"),
    (("ERRCONNECT_ACCOUNT_LOCKED_OUT",), "Hesap kilitlendi", "Çok sayıda hatalı deneme yapıldı. Bir süre bekleyin ya da yöneticinize başvurun.", "hata"),
    (("ERRCONNECT_ACCOUNT_DISABLED",), "Hesap devre dışı", "Bu kullanıcı hesabı uzak bilgisayarda devre dışı bırakılmış.", "hata"),
    (("ERRCONNECT_ACCOUNT_EXPIRED",), "Hesabın süresi dolmuş", "Bu kullanıcı hesabının süresi dolmuş. Yöneticinize başvurun.", "hata"),
    (("ERRCONNECT_PASSWORD_EXPIRED", "ERRCONNECT_PASSWORD_MUST_CHANGE", "ERRCONNECT_PASSWORD_CERTAINLY_EXPIRED"),
     "Parolanızı değiştirmeniz gerekiyor", "Parolanın süresi dolmuş. Uzak bilgisayarda (ya da etki alanında) parolanızı değiştirip yeniden deneyin.", "hata"),
    (("ERRCONNECT_DNS_NAME_NOT_FOUND", "ERRCONNECT_DNS_ERROR", "getaddrinfo", "Name or service not known"),
     "Bilgisayar bulunamadı", "Bu adda bir bilgisayar bulunamadı. Adı ya da IP adresini denetleyin.", "hata"),
    (("ERRCONNECT_INSUFFICIENT_PRIVILEGES", "ERRCONNECT_ACCESS_DENIED", "ERRCONNECT_LOGON_TYPE_NOT_GRANTED",
      "ERRINFO_SERVER_INSUFFICIENT_PRIVILEGES", "ERRCONNECT_ACCOUNT_RESTRICTION"),
     "Uzaktan oturum açma izni yok", "Bu kullanıcının uzak bilgisayarda “Uzak Masaüstü Kullanıcıları” grubunda olması gerekiyor.", "hata"),
    (("ERRCONNECT_SECURITY_NEGO_CONNECT_FAILED",),
     "Güvenlik anlaşması yapılamadı", "Uzak bilgisayar istenen güvenlik düzeyini kabul etmedi. Bağlantı ayarlarında “Ağ Düzeyinde Kimlik Doğrulama gerektir” seçeneğini değiştirip deneyin.", "hata"),
    (("ERRCONNECT_TLS_CONNECT_FAILED",), "Güvenli bağlantı kurulamadı", "Uzak bilgisayarla şifreli bağlantı kurulamadı.", "hata"),
    (("ERRCONNECT_KDC_UNREACHABLE",), "Etki alanı denetleyicisine ulaşılamıyor", "Kerberos sunucusuna ulaşılamadı. Etki alanı ağına bağlı olduğunuzdan emin olun.", "hata"),
    (("ERRINFO_DISCONNECTED_BY_OTHERCONNECTION", "ERRINFO_DISCONNECTED_BY_OTHER_CONNECTION"),
     "Bağlantınız kesildi", "Başka biri bu hesapla uzak bilgisayara bağlandı.", "hata"),
    (("ERRINFO_IDLE_TIMEOUT",), "Bağlantı zaman aşımına uğradı", "Uzun süre işlem yapılmadığı için uzak bilgisayar bağlantıyı kapattı.", "hata"),
    (("ERRINFO_LOGON_TIMEOUT",), "Oturum açma zaman aşımı", "Oturum açma süresi doldu.", "hata"),
    (("ERRINFO_SERVER_DENIED_CONNECTION", "ERRCONNECT_CLIENT_REVOKED"), "Bağlantı reddedildi", "Uzak bilgisayar bağlantıyı reddetti.", "hata"),
    (("ERRCONNECT_CONNECT_TRANSPORT_FAILED", "ERRCONNECT_CONNECT_FAILED", "Connection refused", "No route to host",
      "ERRCONNECT_CONNECT_UNDEFINED", "Network is unreachable", "timed out", "ETIMEDOUT"),
     "Uzak bilgisayara ulaşılamıyor", "Bilgisayarın açık ve ağa bağlı olduğundan, Uzak Masaüstü'nün etkin olduğundan ve güvenlik duvarının 3389 numaralı bağlantı noktasına izin verdiğinden emin olun.", "hata"),
    (("ERRINFO_LOGOFF_BY_USER", "ERRINFO_RPC_INITIATED_DISCONNECT", "ERRCONNECT_CONNECT_CANCELLED", "ERRINFO_RPC_INITIATED_LOGOFF"),
     "Oturum kapatıldı", "", "normal"),
]

SERTIFIKA_DESENI = re.compile(r"(REMOTE HOST IDENTIFICATION HAS CHANGED|certificate .*has changed|CERTIFICATE NAME MISMATCH|"
                              r"New Certificate details|The above X\.509 certificate does not match)", re.I)


def rdp_hata_coz(cikti, kod, sure):
    """İstemci çıktısı ve çıkış kodundan {tur, baslik, metin, parmakIzi}. tur: normal | kimlik | sertifika | hata"""
    if SERTIFIKA_DESENI.search(cikti or ""):
        izler = re.findall(r"Thumbprint:\s*([0-9A-Fa-f:]{20,})", cikti)
        return {"tur": "sertifika", "baslik": "Uzak bilgisayarın kimliği değişti",
                "metin": "Bu bilgisayarın güvenlik sertifikası daha önce bağlandığınızdakinden farklı. Bilgisayar yeniden kurulmuş ya da sertifikası yenilenmiş olabilir; "
                         "ama biri bağlantınızı dinlemeye de çalışıyor olabilir.",
                "parmakIzi": izler[0] if izler else ""}
    for anahtarlar, baslik, metin, tur in RDP_HATALARI:
        if any(k in (cikti or "") for k in anahtarlar):
            return {"tur": tur, "baslik": baslik, "metin": metin, "parmakIzi": ""}
    if kod in (0, 1, 2, 11, 12) or (sure > 15 and kod not in (128, 131, 132, 134, 140, 141, 147, 154)):
        return {"tur": "normal", "baslik": "Bağlantı kapandı", "metin": "", "parmakIzi": ""}
    if kod == 128:
        return {"tur": "hata", "baslik": "Bağlantı ayarları geçersiz",
                "metin": "FreeRDP verilen seçeneklerden birini tanımadı. “Gelişmiş → Ek argümanlar” alanını denetleyin.", "parmakIzi": ""}
    return {"tur": "hata", "baslik": "Bağlantı kurulamadı",
            "metin": "Uzak bilgisayarla bağlantı beklenmedik biçimde kesildi (kod %d)." % kod, "parmakIzi": ""}


def freerdp_sertifika_dizinleri():
    taban = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "freerdp")
    return [os.path.join(taban, "server"), taban]


def freerdp_sertifikayi_unut(host, port):
    """Değişen sertifikayı kabul etmek için FreeRDP'nin bildiği eski kaydı siler (bir sonraki bağlantıda /cert:tofu yenisini kaydeder)."""
    silinen = 0
    sunucu, taban = freerdp_sertifika_dizinleri()
    hedef = ("%s_%d.pem" % (host, port)).lower()
    if os.path.isdir(sunucu):
        for ad in os.listdir(sunucu):
            if ad.lower() == hedef:
                try:
                    os.remove(os.path.join(sunucu, ad))
                    silinen += 1
                except OSError:
                    pass
    eski = os.path.join(taban, "known_hosts2")
    if os.path.isfile(eski):
        try:
            with open(eski, encoding="utf-8", errors="replace") as f:
                satirlar = f.readlines()
            kalan = [s for s in satirlar if not (s.split(" ")[0].lower() == host.lower() and
                                                (len(s.split(" ")) < 2 or s.split(" ")[1] == str(port)))]
            if len(kalan) != len(satirlar):
                with open(eski, "w", encoding="utf-8") as f:
                    f.writelines(kalan)
                silinen += len(satirlar) - len(kalan)
        except OSError:
            pass
    return silinen


# ── VNC / SPICE (remote-viewer, TigerVNC) ───────────────────────
def vv_dosyasi(b, parola="", tur="vnc"):
    """remote-viewer bağlantı dosyası: 0600, çalışma dizininde (tmpfs), okununca kendini siler."""
    a = _ayar(b)
    satirlar = ["[virt-viewer]", "type=" + tur, "host=" + b.get("adres", ""), "port=%d" % port_al(b),
                "title=" + (b.get("ad") or b.get("adres", "")) + " - %d", "delete-this-file=1",
                "fullscreen=%d" % (1 if a.get("tamEkran") else 0)]
    if b.get("kullanici"):
        satirlar.append("username=" + b["kullanici"])
    if parola:
        satirlar.append("password=" + parola)
    if tur == "spice":
        satirlar.append("enable-usbredir=%d" % (1 if a.get("usb") else 0))
    dizin = os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir()
    fd, yol = tempfile.mkstemp(prefix="angora-uzak-", suffix=".vv", dir=dizin)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write("\n".join(satirlar) + "\n")
    try:
        os.chmod(yol, 0o600)
    except OSError:
        pass
    return yol


def tigervnc_argumanlari(b):
    a = _ayar(b)
    host = b.get("adres", "")
    l = []
    if a.get("tamEkran"):
        l.append("-FullScreen")
    if a.get("saltOkunur"):
        l.append("-ViewOnly")
    if not a.get("paylasimli", True):
        l.append("-Shared=0")
    l += _ek_argumanlar(a.get("ekArg"))
    l.append(("[" + host + "]" if ":" in host else host) + "::%d" % port_al(b))
    return l


def vnc_hata_coz(cikti, kod, sure):
    c = (cikti or "").lower()
    if any(k in c for k in ("authentication fail", "auth fail", "incorrect password", "password check failed", "authentication rejected")):
        return {"tur": "kimlik", "baslik": "Parola yanlış", "metin": "VNC sunucusu parolayı kabul etmedi.", "parmakIzi": ""}
    if any(k in c for k in ("name or service not known", "unknown host", "could not resolve")):
        return {"tur": "hata", "baslik": "Bilgisayar bulunamadı", "metin": "Bu adda bir bilgisayar bulunamadı. Adı ya da IP adresini denetleyin.", "parmakIzi": ""}
    if any(k in c for k in ("connection refused", "no route to host", "unable to connect", "timed out", "failed to connect")):
        return {"tur": "hata", "baslik": "Uzak bilgisayara ulaşılamıyor",
                "metin": "VNC sunucusunun çalıştığından ve güvenlik duvarının bağlantı noktasına izin verdiğinden emin olun.", "parmakIzi": ""}
    if kod == 0 or sure > 15:
        return {"tur": "normal", "baslik": "Bağlantı kapandı", "metin": "", "parmakIzi": ""}
    return {"tur": "hata", "baslik": "Bağlantı kurulamadı", "metin": "Görüntüleyici beklenmedik biçimde kapandı (kod %d)." % kod, "parmakIzi": ""}


# ── SSH ─────────────────────────────────────────────────────────
def ssh_argumanlari(b):
    a = _ayar(b)
    l = ["ssh"]
    p = port_al(b)
    if p != 22:
        l += ["-p", str(p)]
    if a.get("anahtar"):
        l += ["-i", os.path.expanduser(a["anahtar"])]
    if a.get("atlama"):
        l += ["-J", a["atlama"]]
    if a.get("x11"):
        l.append("-X")
    if a.get("sikistir"):
        l.append("-C")
    l += _ek_argumanlar(a.get("ekArg"))
    if a.get("komut"):
        l.append("-t")                     # uzak komut etkileşimli olabilir (htop, tmux…): terminal ayır
    l.append((b["kullanici"] + "@" if b.get("kullanici") else "") + b.get("adres", ""))
    if a.get("komut"):
        l.append(a["komut"])
    return l


def ssh_anahtarlari():
    """~/.ssh altındaki özel anahtarlar (eşi .pub olanlar ya da id_* adlılar)."""
    d = os.path.expanduser("~/.ssh")
    l = []
    try:
        for ad in sorted(os.listdir(d)):
            y = os.path.join(d, ad)
            if ad.endswith(".pub") or not os.path.isfile(y) or ad in ("known_hosts", "known_hosts.old", "config", "authorized_keys"):
                continue
            if ad.startswith("id_") or os.path.isfile(y + ".pub"):
                l.append("~/.ssh/" + ad)
    except OSError:
        pass
    return l


# ── X2Go (pyhoca-cli) ───────────────────────────────────────────
def x2go_komutu(b, parola):
    """(argümanlar, stdin metni). Parola varsa pyhoca-cli --from-stdin ile "<kullanıcı> <host:port> <masaüstü> <parola>"
    satırı stdin'den verilir (komut satırında görünmez; bu kipte pyhoca oturumu tam ekran açar). Parolasızsa SSH anahtarı."""
    a = _ayar(b)
    masaustu = a.get("masaustu") if a.get("masaustu") in X2GO_MASAUSTLERI else "XFCE"
    host = b.get("adres", "")
    ortak = ["--add-to-known-hosts", "--non-interactive", "-t", "desktop", "--sound", "pulse" if a.get("ses") else "none",
             "--clipboard-mode", "both" if a.get("pano") else "none",
             "--link", a.get("hiz") if a.get("hiz") in ("modem", "isdn", "adsl", "wan", "lan") else "adsl",
             "--terminate-on-ctrl-c"]
    if a.get("anahtar"):
        ortak += ["--ssh-privkey", os.path.expanduser(a["anahtar"])]
    ortak += _ek_argumanlar(a.get("ekArg"))
    if parola and b.get("kullanici"):
        satir = "%s %s:%d %s %s\n" % (b["kullanici"], host, port_al(b), masaustu, parola)
        return ["--from-stdin", "--force-password"] + ortak, satir
    l = ["--server", host, "--remote-ssh-port", str(port_al(b)), "-c", masaustu,
         "--geometry", "fullscreen" if a.get("tamEkran") else (a.get("cozunurluk") if re.match(r"^\d+x\d+$", str(a.get("cozunurluk"))) else "1600x900")]
    if b.get("kullanici"):
        l += ["--username", b["kullanici"]]
    return l + ortak, None


def x2go_hata_coz(cikti, kod, sure):
    c = (cikti or "").lower()
    if "authentication failed" in c or "authexception" in c or ("login for" in c and "failed" in c):
        return {"tur": "kimlik", "baslik": "Kullanıcı adı veya parola yanlış", "metin": "X2Go sunucusu (SSH) kimlik bilgilerini kabul etmedi.", "parmakIzi": ""}
    if "does not have the x2go server" in c:
        return {"tur": "hata", "baslik": "X2Go sunucusu kurulu değil", "metin": "Uzak bilgisayarda x2goserver paketi kurulu olmalı.", "parmakIzi": ""}
    if "name or service not known" in c or "could not resolve" in c:
        return {"tur": "hata", "baslik": "Bilgisayar bulunamadı", "metin": "Bu adda bir bilgisayar bulunamadı. Adı ya da IP adresini denetleyin.", "parmakIzi": ""}
    if "socket error" in c or "connection refused" in c or "no route to host" in c or "timed out" in c:
        return {"tur": "hata", "baslik": "Uzak bilgisayara ulaşılamıyor", "metin": "SSH sunucusunun çalıştığından ve bağlantı noktasının açık olduğundan emin olun.", "parmakIzi": ""}
    if "display environment variable" in c:
        return {"tur": "hata", "baslik": "X2Go başlatılamadı", "metin": "X2Go görüntüsü için XWayland gerekiyor (DISPLAY tanımlı değil).", "parmakIzi": ""}
    if kod == 0 or sure > 20:
        return {"tur": "normal", "baslik": "Bağlantı kapandı", "metin": "", "parmakIzi": ""}
    return {"tur": "hata", "baslik": "Bağlantı kurulamadı", "metin": "X2Go oturumu başlatılamadı (kod %d)." % kod, "parmakIzi": ""}


# ── .rdp dosyaları ──────────────────────────────────────────────
def _rdp_oku(yol):
    with open(yol, "rb") as f:
        ham = f.read()
    for bom, kod in ((b"\xff\xfe", "utf-16-le"), (b"\xfe\xff", "utf-16-be"), (b"\xef\xbb\xbf", "utf-8")):
        if ham.startswith(bom):
            return ham[len(bom):].decode(kod, errors="replace")
    if len(ham) > 1 and ham[1:2] == b"\x00":
        return ham.decode("utf-16-le", errors="replace")
    return ham.decode("utf-8", errors="replace")


def rdp_dosyasi_coz(yol):
    """mstsc .rdp dosyası → bağlantı sözlüğü (parola alınmaz; mstsc parolayı DPAPI ile şifreler, başka makinede çözülemez)."""
    ayar = {}
    for satir in _rdp_oku(yol).splitlines():
        p = satir.strip().split(":", 2)
        if len(p) == 3:
            ayar[p[0].strip().lower()] = p[2].strip()

    def sayi(k, v=0):
        try:
            return int(ayar.get(k, v))
        except ValueError:
            return v
    host, port = _host_port(ayar.get("full address", "") or ayar.get("alternate full address", ""))
    if sayi("server port"):
        port = sayi("server port")
    kullanici, alan = ayar.get("username", ""), ayar.get("domain", "")
    if "\\" in kullanici:
        alan, kullanici = kullanici.split("\\", 1)
    a = dict(VARSAYILAN_AYAR["rdp"])
    a["ekran"] = "tamEkran" if sayi("screen mode id", 2) == 2 else "pencere"
    w, h = sayi("desktopwidth"), sayi("desktopheight")
    if w and h and a["ekran"] == "pencere":
        a["cozunurluk"] = "%dx%d" % (w, h)
    a["cokluMonitor"] = sayi("use multimon") == 1
    a["dinamik"] = sayi("dynamic resolution", 1) == 1
    if sayi("desktopscalefactor") in (100, 125, 150, 175, 200, 250, 300):
        a["olcek"] = sayi("desktopscalefactor")
    if sayi("session bpp") in (15, 16, 24, 32):
        a["renk"] = sayi("session bpp")
    a["pano"] = sayi("redirectclipboard", 1) == 1
    a["ses"] = {0: "yerel", 1: "uzak", 2: "yok"}.get(sayi("audiomode"), "yerel")
    a["mikrofon"] = sayi("audiocapturemode") == 1
    s = ayar.get("drivestoredirect", "")
    a["surucu"] = "tum" if s.strip() in ("*", "DynamicDrives") else ("ev" if s else "yok")
    a["yazici"] = sayi("redirectprinters") == 1
    a["hiz"] = {1: "modem", 2: "orta", 3: "orta", 4: "genis", 5: "genis", 6: "lan", 7: "otomatik"}.get(sayi("connection type", 7), "otomatik")
    g = ayar.get("gatewayhostname", "")
    if g and sayi("gatewayusagemethod", 1) in (1, 2):
        a["gecit"] = g
        a["gecitAyni"] = sayi("promptcredentialonce", 1) == 1
    a["nla"] = sayi("enablecredsspsupport", 1) == 1 and sayi("authentication level") == 1
    a["yonetici"] = sayi("administrative session") == 1 or sayi("connect to console") == 1
    a["yenidenBaglan"] = sayi("autoreconnection enabled", 1) == 1
    ad = os.path.splitext(os.path.basename(yol))[0]
    return {"ad": ad, "protokol": "rdp", "adres": host, "port": port if port and port != 3389 else 0,
            "kullanici": kullanici, "alan": alan, "grup": "", "ayar": a}


def rdp_dosyasi_yaz(b, yol):
    a = _ayar(b)
    host = b.get("adres", "")
    port = port_al(b)
    w, h = 1920, 1080
    if re.match(r"^\d+x\d+$", str(a["cozunurluk"])):
        w, h = [int(x) for x in a["cozunurluk"].split("x")]
    satirlar = [
        "full address:s:%s%s" % (host, "" if port == 3389 else ":%d" % port),
        "username:s:%s" % ((b["alan"] + "\\" if b.get("alan") else "") + (b.get("kullanici") or "")),
        "screen mode id:i:%d" % (2 if a["ekran"] == "tamEkran" else 1),
        "use multimon:i:%d" % (1 if a["cokluMonitor"] else 0),
        "desktopwidth:i:%d" % w, "desktopheight:i:%d" % h,
        "dynamic resolution:i:%d" % (1 if a["dinamik"] else 0),
        "desktopscalefactor:i:%d" % int(a["olcek"] or 100),
        "session bpp:i:%d" % int(a["renk"] or 32),
        "redirectclipboard:i:%d" % (1 if a["pano"] else 0),
        "audiomode:i:%d" % {"yerel": 0, "uzak": 1, "yok": 2}.get(a["ses"], 0),
        "audiocapturemode:i:%d" % (1 if a["mikrofon"] else 0),
        "drivestoredirect:s:%s" % ("*" if a["surucu"] == "tum" else ""),
        "redirectprinters:i:%d" % (1 if a["yazici"] else 0),
        "connection type:i:%d" % {"modem": 1, "orta": 3, "genis": 4, "lan": 6}.get(a["hiz"], 7),
        "networkautodetect:i:%d" % (1 if a["hiz"] == "otomatik" else 0),
        "autoreconnection enabled:i:%d" % (1 if a["yenidenBaglan"] else 0),
        "authentication level:i:%d" % (1 if a["nla"] else 2),
        "enablecredsspsupport:i:1",
        "administrative session:i:%d" % (1 if a["yonetici"] else 0),
        "prompt for credentials:i:0",
    ]
    if a["gecit"]:
        satirlar += ["gatewayhostname:s:" + a["gecit"], "gatewayusagemethod:i:1", "gatewayprofileusagemethod:i:1",
                     "promptcredentialonce:i:%d" % (1 if a["gecitAyni"] else 0)]
    else:
        satirlar += ["gatewayusagemethod:i:4"]
    metin = "\r\n".join(satirlar) + "\r\n"
    with open(yol, "wb") as f:
        f.write(b"\xff\xfe" + metin.encode("utf-16-le"))


def simdi():
    return int(time.time())
