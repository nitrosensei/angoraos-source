"""E-posta adresinden sunucu ayarları: bilinen hizmetler, Mozilla'nın açık ayar kataloğu, alan adının kendi kaydı, deneme.

Kataloğa ve alan adına yalnız adresin alan adı gönderilir; kullanıcı adı ve parola hiçbir zaman gitmez."""
import re
import socket
import ssl
import urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor

AJAN = "AngoraOS-Posta/1.0"


def _s(ad, imap, smtp, smtp_port=465, **ek):
    d = {"ad": ad, "imap": {"sunucu": imap, "port": 993, "guvenlik": "ssl"},
         "smtp": {"sunucu": smtp, "port": smtp_port, "guvenlik": "ssl" if smtp_port == 465 else "starttls"},
         "not": "", "baglanti": "", "gonderilen_kendisi": False, "renk": "#5E5CE6"}
    d.update(ek)
    return d


GOOGLE = _s("Gmail", "imap.gmail.com", "smtp.gmail.com", renk="#EA4335", gonderilen_kendisi=True,
            baglanti="https://myaccount.google.com/apppasswords",
            **{"not": "Google, posta uygulamaları için normal parolanızı kabul etmez. İki adımlı doğrulama açıkken 16 harflik bir "
                      "uygulama parolası oluşturup buraya yapıştırın."})
ICLOUD = _s("iCloud", "imap.mail.me.com", "smtp.mail.me.com", 587, renk="#3693F3", baglanti="https://account.apple.com/account/manage",
            **{"not": "Apple, uygulamaya özel parola ister: Oturum Açma ve Güvenlik → Uygulamaya Özel Parolalar."})
YANDEX = _s("Yandex", "imap.yandex.com", "smtp.yandex.com", renk="#FC3F1D", baglanti="https://id.yandex.com/security/app-passwords",
            **{"not": "Yandex Posta ayarlarında IMAP'i açın ve “Posta” için bir uygulama parolası oluşturun."})
YAHOO = _s("Yahoo", "imap.mail.yahoo.com", "smtp.mail.yahoo.com", renk="#6001D2", baglanti="https://login.yahoo.com/account/security",
           **{"not": "Yahoo, hesap güvenliği sayfasından oluşturulan bir uygulama parolası ister."})
FASTMAIL = _s("Fastmail", "imap.fastmail.com", "smtp.fastmail.com", renk="#0067B9", baglanti="https://app.fastmail.com/settings/security/apps",
              **{"not": "Fastmail ayarlarından “Posta (IMAP/SMTP)” için bir uygulama parolası oluşturun."})
MICROSOFT = _s("Outlook", "outlook.office365.com", "smtp.office365.com", 587, renk="#0078D4", gonderilen_kendisi=True, microsoft=True)

ALANLAR = {}
for _k, _l in ((GOOGLE, "gmail.com googlemail.com"), (ICLOUD, "icloud.com me.com mac.com"),
               (YANDEX, "yandex.com yandex.com.tr yandex.ru ya.ru"), (YAHOO, "yahoo.com yahoo.com.tr ymail.com"),
               (FASTMAIL, "fastmail.com fastmail.fm"),
               (MICROSOFT, "outlook.com outlook.com.tr hotmail.com hotmail.com.tr live.com msn.com windowslive.com")):
    for _a in _l.split():
        ALANLAR[_a] = _k
_ADRES = re.compile(r"^[^@\s<>\"',;]+@[A-Za-z0-9ığüşöçİĞÜŞÖÇ-]+(\.[A-Za-z0-9ığüşöçİĞÜŞÖÇ-]+)+$")


def adres_gecerli(a):
    return bool(_ADRES.match(a or ""))


def alan_adi(eposta):
    a = eposta.rsplit("@", 1)[-1].strip().lower()
    try:
        return a.encode("idna").decode()
    except UnicodeError:
        return a


def katalog_coz(xml, eposta):
    """Mozilla autoconfig XML → {imap, smtp, kullanici} ya da None. Şifresiz (plain) sunucular alınmaz."""
    try:
        kok = ET.fromstring(xml)
    except ET.ParseError:
        return None
    yerel = eposta.split("@")[0]

    def al(yol, tur):
        for s in kok.iter(yol):
            soket = (s.findtext("socketType") or "").upper()
            if s.get("type") != tur or soket not in ("SSL", "STARTTLS") or not s.findtext("hostname"):
                continue
            try:
                port = int(s.findtext("port"))
            except (TypeError, ValueError):
                continue
            ad = (s.findtext("username") or "%EMAILADDRESS%")
            sunucu = s.findtext("hostname").replace("%EMAILDOMAIN%", alan_adi(eposta))
            return ({"sunucu": sunucu, "port": port, "guvenlik": soket.lower()},
                    ad.replace("%EMAILADDRESS%", eposta).replace("%EMAILLOCALPART%", yerel))
        return None
    i, s = al("incomingServer", "imap"), al("outgoingServer", "smtp")
    if not i or not s:
        return None
    return {"imap": i[0], "smtp": s[0], "kullanici": i[1]}


def _indir(url):
    r = urllib.request.Request(url, headers={"User-Agent": AJAN})
    with urllib.request.urlopen(r, timeout=6) as y:
        if not y.geturl().startswith("https://"):       # şifresize yönlendirme: ayar değiştirilmiş olabilir
            return b""
        return y.read(200_000)


def _acik(sunucu, port, guvenlik):
    """Sunucu bu bağlantı noktasında, sertifikası geçerli bir TLS ile yanıt veriyor mu?"""
    try:
        with socket.create_connection((sunucu, port), timeout=5) as s:
            if guvenlik == "starttls":
                return s.recv(200)[:3] == b"220"
            with ssl.create_default_context().wrap_socket(s, server_hostname=sunucu):
                return True
    except (OSError, ValueError):
        return False


def _dene(alan):
    """Ayar yayımlamayan alan adları (çoğu cPanel/Plesk): sık kullanılan sunucu adları."""
    imap = [(h, 993, "ssl") for h in ("mail." + alan, "imap." + alan, alan)]
    smtp = [(h, p, g) for h in ("mail." + alan, "smtp." + alan, alan) for p, g in ((465, "ssl"), (587, "starttls"))]
    with ThreadPoolExecutor(9) as h:
        sonuc = list(h.map(lambda x: _acik(*x), imap + smtp))
    i = next((x for x, v in zip(imap, sonuc) if v), None)
    s = next((x for x, v in zip(smtp, sonuc[len(imap):]) if v), None)
    if not i or not s:
        return None
    return {"imap": dict(zip(("sunucu", "port", "guvenlik"), i)), "smtp": dict(zip(("sunucu", "port", "guvenlik"), s))}


def bul(eposta):
    """{ad, imap, smtp, kullanici, not, baglanti, …}; bulunamazsa {"bulunamadi": True} (elle girilir). Engelleyicidir."""
    alan = alan_adi(eposta)
    if alan in ALANLAR:
        return dict(ALANLAR[alan], kullanici=eposta)
    temel = _s(alan, "", "")
    for url in ("https://autoconfig.%s/mail/config-v1.1.xml" % alan, "https://%s/.well-known/autoconfig/mail/config-v1.1.xml" % alan,
                "https://autoconfig.thunderbird.net/v1.1/" + alan):
        try:
            k = katalog_coz(_indir(url), eposta)
        except (OSError, ValueError):
            k = None
        if k:
            for b in (GOOGLE, MICROSOFT, YANDEX, FASTMAIL):       # kendi alan adıyla Google Workspace, Microsoft 365…
                if k["imap"]["sunucu"] == b["imap"]["sunucu"]:
                    return dict(b, kullanici=eposta)
            return dict(temel, **k)
    d = _dene(alan)
    if d:
        return dict(temel, kullanici=eposta, **d)
    return dict(temel, kullanici=eposta, bulunamadi=True)
