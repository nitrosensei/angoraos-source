"""Web uygulamaları: bir web sitesini kendi penceresi, simgesi ve ayrı (yalıtılmış) profiliyle masaüstü uygulamasına
çevirir. Mağaza → "Web Uygulamaları" oluşturur ve kaldırır; uygulama angora-webuyg <kimlik> ile açılır
(uygulamalar/webuyg/Ana.qml + webuyg_arka.py).

Her uygulama:  ~/.local/share/angora/webuyg/<kimlik>/
                 uygulama.json   ad, adres, izinli alanlar, izin kararları
                 simge.png|svg   site simgesi (manifest > apple-touch-icon > favicon)
                 profil/         çerezler, yerel depolama, önbellek (yalnız bu uygulamanın)
               ~/.local/share/applications/angora-web-<kimlik>.desktop   (Launchpad, Dock)
Bu modülde Qt yok: ağ ve dosya işleri düz Python; birim testleri GUI'siz çalışır."""
import html.parser
import json
import os
import re
import shutil
import unicodedata
import urllib.parse
import urllib.request

ONEK = "angora-web-"
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
EN_FAZLA_SAYFA = 2 * 1024 * 1024
EN_FAZLA_SIMGE = 1024 * 1024

# Oturum açma sağlayıcıları: "Google ile giriş" gibi açılır pencereler uygulamanın içinde kalabilsin
GIRIS_ALANLARI = ["accounts.google.com", "login.microsoftonline.com", "login.live.com", "login.microsoft.com",
                  "appleid.apple.com", "github.com", "www.facebook.com", "giris.turkiye.gov.tr"]

# Hazır liste: tek tıkla eklenir. WhatsApp (kendi uygulaması var) ve YouTube Music (Müzik uygulamasında) yok;
# DRM isteyen siteler (Netflix, Spotify Web, Disney+) QtWebEngine'de Widevine olmadığından oynatamaz, listede yok.
HAZIR = [
    {"kimlik": "e-devlet", "ad": "e-Devlet", "adres": "https://www.turkiye.gov.tr/",
     "ozet": "Kamu hizmetleri, belgeler ve başvurular", "renk": "#C8102E",
     "alanlar": ["giris.turkiye.gov.tr", "turkiye.gov.tr"]},
    {"kimlik": "e-nabiz", "ad": "e-Nabız", "adres": "https://enabiz.gov.tr/",
     "ozet": "Sağlık kayıtlarınız, tahliller, randevular", "renk": "#0E7C86", "alanlar": ["giris.turkiye.gov.tr"]},
    {"kimlik": "eba", "ad": "EBA", "adres": "https://www.eba.gov.tr/",
     "ozet": "Eğitim Bilişim Ağı: dersler ve canlı sınıf", "renk": "#1E88E5", "alanlar": ["giris.eba.gov.tr"]},
    {"kimlik": "e-okul", "ad": "e-Okul Veli", "adres": "https://e-okul.meb.gov.tr/",
     "ozet": "Not, devamsızlık ve okul bilgileri", "renk": "#2E7D32", "alanlar": []},
    {"kimlik": "gmail", "ad": "Gmail", "adres": "https://mail.google.com/",
     "ozet": "Google e-postası", "renk": "#EA4335", "alanlar": ["accounts.google.com"]},
    {"kimlik": "google-drive", "ad": "Google Drive", "adres": "https://drive.google.com/",
     "ozet": "Dosyalar, Dokümanlar, E-Tablolar", "renk": "#1FA463", "alanlar": ["accounts.google.com", "docs.google.com"]},
    {"kimlik": "outlook", "ad": "Outlook", "adres": "https://outlook.live.com/mail/",
     "ozet": "Microsoft e-postası ve takvimi", "renk": "#0078D4",
     "alanlar": ["login.live.com", "login.microsoftonline.com", "outlook.office.com"]},
    {"kimlik": "microsoft-365", "ad": "Microsoft 365", "adres": "https://www.office.com/",
     "ozet": "Word, Excel, PowerPoint web sürümleri", "renk": "#D83B01",
     "alanlar": ["login.live.com", "login.microsoftonline.com", "microsoft365.com", "cloud.microsoft", "officeapps.live.com"]},
    {"kimlik": "teams", "ad": "Microsoft Teams", "adres": "https://teams.microsoft.com/",
     "ozet": "Toplantı, sohbet ve sınıf", "renk": "#5B5FC7",
     "alanlar": ["login.microsoftonline.com", "login.live.com", "teams.live.com", "cloud.microsoft"]},
    {"kimlik": "canva", "ad": "Canva", "adres": "https://www.canva.com/",
     "ozet": "Sunum, sosyal medya ve tasarım", "renk": "#7D2AE8", "alanlar": []},
    {"kimlik": "notion", "ad": "Notion", "adres": "https://www.notion.so/",
     "ozet": "Notlar, belgeler ve proje takibi", "renk": "#37352F", "alanlar": []},
    {"kimlik": "figma", "ad": "Figma", "adres": "https://www.figma.com/",
     "ozet": "Arayüz tasarımı ve prototipleme", "renk": "#A259FF", "alanlar": []},
    {"kimlik": "telegram", "ad": "Telegram", "adres": "https://web.telegram.org/",
     "ozet": "Mesajlaşma", "renk": "#2AABEE", "alanlar": []},
    {"kimlik": "discord", "ad": "Discord", "adres": "https://discord.com/app",
     "ozet": "Sesli sohbet ve topluluklar", "renk": "#5865F2", "alanlar": []},
    {"kimlik": "gemini", "ad": "Gemini", "adres": "https://gemini.google.com/app", "gelistirici": "Google",
     "ozet": "Google'ın yapay zekâ asistanı", "renk": "#4285F4", "alanlar": ["accounts.google.com"], "yapayzeka": True},
    {"kimlik": "copilot", "ad": "Microsoft Copilot", "adres": "https://copilot.microsoft.com/", "gelistirici": "Microsoft",
     "ozet": "Microsoft'un yapay zekâ asistanı", "renk": "#0F6CBD",
     "alanlar": ["login.live.com", "login.microsoftonline.com"], "yapayzeka": True},
    {"kimlik": "perplexity", "ad": "Perplexity", "adres": "https://www.perplexity.ai/", "gelistirici": "Perplexity",
     "ozet": "Kaynak göstererek yanıtlayan yapay zekâ araması", "renk": "#20808D", "alanlar": ["accounts.google.com"], "yapayzeka": True},
    {"kimlik": "grok", "ad": "Grok", "adres": "https://grok.com/", "gelistirici": "xAI",
     "ozet": "xAI'nin yapay zekâ asistanı", "renk": "#1C1C1E", "alanlar": ["accounts.x.ai", "x.com", "accounts.google.com"], "yapayzeka": True},
    {"kimlik": "deepseek", "ad": "DeepSeek", "adres": "https://chat.deepseek.com/", "gelistirici": "DeepSeek",
     "ozet": "DeepSeek'in yapay zekâ sohbeti", "renk": "#4D6BFE", "alanlar": ["accounts.google.com"], "yapayzeka": True},
    {"kimlik": "le-chat", "ad": "Le Chat", "adres": "https://chat.mistral.ai/chat", "gelistirici": "Mistral AI",
     "ozet": "Mistral AI'nin yapay zekâ asistanı", "renk": "#FA520F", "alanlar": ["auth.mistral.ai", "accounts.google.com"], "yapayzeka": True},
]

# Çok parçalı ülke uzantıları: "site" iki değil üç etiketten oluşur (turkiye.gov.tr, bbc.co.uk)
_IKINCI_DUZEY = {"com", "net", "org", "gov", "edu", "k12", "bel", "pol", "tsk", "av", "dr", "gen", "web", "info",
                 "biz", "name", "tv", "co", "ac", "or", "ne", "go", "mil", "nic"}


def veri_dizini():
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "webuyg")


def uygulama_dizini():
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "applications")


# ── Adresler ─────────────────────────────────────────────────────
def adres_duzelt(metin):
    """Kullanıcının yazdığını https adresine çevirir; geçersizse "". "eba.gov.tr" → "https://eba.gov.tr/"."""
    m = (metin or "").strip()
    if not m or any(c.isspace() for c in m):
        return ""
    if "://" not in m:
        m = "https://" + m
    u = urllib.parse.urlsplit(m)
    if u.scheme not in ("http", "https") or not u.hostname or "." not in u.hostname.strip("."):
        return ""
    if u.username or u.password:
        return ""
    yol = u.path or "/"
    return urllib.parse.urlunsplit((u.scheme, u.netloc.lower(), yol, u.query, ""))


def kok_alan(host):
    """Alan adının "site" kökü (eTLD+1 yaklaşımı): mail.google.com → google.com, www.turkiye.gov.tr → turkiye.gov.tr."""
    h = (host or "").lower().strip(".")
    if re.fullmatch(r"[\d.]+", h) or ":" in h:
        return h                      # IP adresi
    p = h.split(".")
    if len(p) >= 3 and len(p[-1]) == 2 and p[-2] in _IKINCI_DUZEY:
        return ".".join(p[-3:])
    return ".".join(p[-2:])


def alan_uyar(host, desen):
    """host, desen alanı ya da onun bir alt alanı mı."""
    host, desen = (host or "").lower().strip("."), (desen or "").lower().strip(".")
    return bool(desen) and (host == desen or host.endswith("." + desen))


def izinli_mi(adres, kok_adres, ekler=()):
    """Gezinme uygulamanın içinde kalsın mı: aynı site (eTLD+1), uygulamanın izinli alanları ya da oturum açma
    sağlayıcıları. Diğer her şey varsayılan tarayıcıda açılır. http/https dışı her şey (mailto, tel…) dışarıda."""
    u = urllib.parse.urlsplit(adres or "")
    if u.scheme not in ("http", "https") or not u.hostname:
        return False
    h = u.hostname
    if alan_uyar(h, kok_alan(urllib.parse.urlsplit(kok_adres or "").hostname)):
        return True
    return any(alan_uyar(h, a) for a in list(ekler) + GIRIS_ALANLARI)


def kimlik_uret(ad, adres="", mevcut=()):
    """Dosya ve D-Bus adına uygun kısa kimlik: harf, rakam, tire. "Türkiye Gazetesi" → "turkiye-gazetesi"."""
    kaynak = ad or (urllib.parse.urlsplit(adres).hostname or "web")
    t = kaynak.translate(str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU"))
    t = unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode().lower()
    t = re.sub(r"[^a-z0-9]+", "-", t).strip("-")[:40].strip("-") or "web"
    if t[0].isdigit():
        t = "w-" + t
    aday, i = t, 2
    while aday in mevcut:
        aday = f"{t}-{i}"
        i += 1
    return aday


def dbus_parcasi(kimlik):
    """D-Bus ad öğesi: yalnız [A-Za-z0-9_], rakamla başlamaz."""
    s = re.sub(r"[^A-Za-z0-9_]", "_", kimlik or "")
    return ("w" + s) if not s or s[0].isdigit() else s


# ── Sayfadan bilgi ───────────────────────────────────────────────
class _SayfaOkuyucu(html.parser.HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.baslik, self._baslikta = "", False
        self.manifest, self.simgeler, self.uygulama_adi, self.site_adi = "", [], "", ""

    def handle_starttag(self, etiket, nitelik):
        a = {k.lower(): (v or "") for k, v in nitelik}
        if etiket == "title":
            self._baslikta = True
        elif etiket == "link":
            rel = a.get("rel", "").lower().split()
            if "manifest" in rel and not self.manifest:
                self.manifest = a.get("href", "")
            elif "icon" in rel or "apple-touch-icon" in rel or "apple-touch-icon-precomposed" in rel:
                self.simgeler.append({"src": a.get("href", ""), "sizes": a.get("sizes", ""), "type": a.get("type", ""),
                                      "apple": "apple-touch-icon" in " ".join(rel)})
        elif etiket == "meta":
            ad = (a.get("name") or a.get("property") or "").lower()
            if ad == "application-name" and not self.uygulama_adi:
                self.uygulama_adi = a.get("content", "").strip()
            elif ad == "og:site_name" and not self.site_adi:
                self.site_adi = a.get("content", "").strip()

    def handle_endtag(self, etiket):
        if etiket == "title":
            self._baslikta = False

    def handle_data(self, veri):
        if self._baslikta and len(self.baslik) < 300:
            self.baslik += veri


def sayfa_coz(html_metni, taban):
    """HTML → {ad, manifest (mutlak adres), simgeler [{src mutlak, boyut, tur}]}."""
    o = _SayfaOkuyucu()
    try:
        o.feed(html_metni or "")
    except Exception:  # noqa: BLE001  (bozuk HTML: o ana kadar okunanla devam)
        pass
    baslik = re.sub(r"\s+", " ", o.baslik).strip()
    ad = o.uygulama_adi or o.site_adi or baslik_kisalt(baslik)
    simgeler = []
    for s in o.simgeler:
        if s["src"]:
            simgeler.append({"src": urllib.parse.urljoin(taban, s["src"]), "boyut": boyut_oku(s["sizes"]) or (180 if s["apple"] else 0),
                             "tur": s["type"]})
    return {"ad": ad, "baslik": baslik, "manifest": urllib.parse.urljoin(taban, o.manifest) if o.manifest else "",
            "simgeler": simgeler}


def baslik_kisalt(baslik):
    """"Gmail - Google'ın e-posta hizmeti" → "Gmail"; ayırıcıdan önceki kısa ad."""
    for ayirici in (" | ", " - ", " — ", " – ", " · ", ": "):
        if ayirici in baslik:
            ilk = baslik.split(ayirici)[0].strip()
            if 1 < len(ilk) <= 40:
                return ilk
    return baslik[:60].strip()


def boyut_oku(sizes):
    """"192x192 512x512" → 512; "any" (vektör) → 1024; yoksa 0."""
    en = 0
    for p in (sizes or "").lower().split():
        if p == "any":
            return 1024
        m = re.fullmatch(r"(\d+)x(\d+)", p)
        if m:
            en = max(en, min(int(m.group(1)), int(m.group(2))))
    return en


def manifest_coz(veri, taban):
    """Web App Manifest → {ad, simgeler, baslangic, kapsam}."""
    try:
        j = json.loads(veri) if isinstance(veri, (str, bytes)) else veri
    except ValueError:
        return {}
    if not isinstance(j, dict):
        return {}
    simgeler = []
    for s in j.get("icons") or []:
        if not isinstance(s, dict) or not s.get("src"):
            continue
        amac = str(s.get("purpose") or "any").split()
        # yalnız maskable: kenarları kırpılmak için tasarlanmış; başka simge yoksa yine kullanılır
        yalniz_maskable = "any" not in amac and "maskable" in amac
        simgeler.append({"src": urllib.parse.urljoin(taban, s["src"]), "boyut": boyut_oku(str(s.get("sizes") or "")),
                         "tur": str(s.get("type") or ""), "maskable": yalniz_maskable})
    return {"ad": str(j.get("short_name") or j.get("name") or "").strip(),
            "tam_ad": str(j.get("name") or "").strip(),
            "simgeler": simgeler,
            "baslangic": urllib.parse.urljoin(taban, j["start_url"]) if isinstance(j.get("start_url"), str) else "",
            "kapsam": urllib.parse.urljoin(taban, j["scope"]) if isinstance(j.get("scope"), str) else ""}


def simge_sec(adaylar):
    """En iyi simge: 128 piksel ve üstünde en küçük PNG/SVG (büyük olanlar gereksiz indirme), yoksa en büyüğü.
    Yalnız-maskable simgeler ve .ico sona kalır."""
    def tur(s):
        t = (s.get("tur") or "").lower()
        yol = urllib.parse.urlsplit(s["src"]).path.lower()
        if "svg" in t or yol.endswith(".svg"):
            return "svg"
        if "png" in t or yol.endswith(".png"):
            return "png"
        if "icon" in t or yol.endswith(".ico"):
            return "ico"
        return "diger"

    def puan(s):
        b = s.get("boyut") or 0
        t = tur(s)
        return (s.get("maskable", False), t in ("ico", "diger"),
                0 if (t == "svg" or b >= 128) else 1,
                (b if b >= 128 else -b) if t != "svg" else 0)
    l = [s for s in adaylar if s.get("src", "").startswith(("http://", "https://"))]
    return sorted(l, key=puan)[0] if l else None


def _getir(adres, sinir, zaman=12):
    r = urllib.request.Request(adres, headers={"User-Agent": UA, "Accept-Language": "tr-TR,tr;q=0.9,en;q=0.7"})
    with urllib.request.urlopen(r, timeout=zaman) as y:
        son = y.geturl()
        veri = y.read(sinir + 1)
        if len(veri) > sinir:
            raise ValueError("çok büyük")
        tur = y.headers.get_content_type() if y.headers else ""
        kod = y.headers.get_content_charset() if y.headers else None
        return son, veri, tur, kod


def bilgi_al(adres, getir=_getir):
    """Siteyi okur: ad, son adres (yönlendirmeden sonra), simge adresi. Ağ yoksa kullanılabilir varsayılanlar."""
    sonuc = {"adres": adres, "ad": "", "simge": "", "hata": ""}
    try:
        son, veri, _tur, kod = getir(adres, EN_FAZLA_SAYFA)
    except Exception as e:  # noqa: BLE001
        sonuc["hata"] = "Siteye ulaşılamadı: " + (getattr(e, "reason", None) and str(e.reason) or str(e))
        sonuc["ad"] = baslik_kisalt(urllib.parse.urlsplit(adres).hostname or "")
        return sonuc
    sonuc["adres"] = son if izinli_mi(son, adres) else adres
    metin = veri.decode(kod or "utf-8", errors="replace")
    s = sayfa_coz(metin, son)
    adaylar = list(s["simgeler"])
    ad = s["ad"]
    if s["manifest"]:
        try:
            _m, mveri, _t, mkod = getir(s["manifest"], 512 * 1024)
            m = manifest_coz(mveri.decode(mkod or "utf-8", errors="replace"), s["manifest"])
            adaylar = m.get("simgeler", []) + adaylar
            ad = m.get("ad") or ad
        except Exception as e:  # noqa: BLE001
            print("webuyg: manifest okunamadı", e)
    if not adaylar:
        adaylar = [{"src": urllib.parse.urljoin(son, "/favicon.ico"), "boyut": 0, "tur": "image/x-icon"}]
    sec = simge_sec(adaylar)
    sonuc["ad"] = ad or baslik_kisalt(urllib.parse.urlsplit(son).hostname or "")
    sonuc["simge"] = sec["src"] if sec else ""
    return sonuc


def simge_indir(adres, getir=_getir):
    """(veri, uzantı) ya da (None, ""). Biçim içerikten anlaşılır (sunucunun söylediği türe güvenilmez)."""
    try:
        _s, veri, _t, _k = getir(adres, EN_FAZLA_SIMGE)
    except Exception:  # noqa: BLE001
        return None, ""
    return veri, resim_turu(veri)


def resim_turu(veri):
    if not veri:
        return ""
    if veri.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if veri[:4] == b"\x00\x00\x01\x00":
        return "ico"
    if veri[:3] == b"\xff\xd8\xff":
        return "jpg"
    if veri[:4] == b"RIFF" and veri[8:12] == b"WEBP":
        return "webp"
    bas = veri[:512].lstrip().lower()
    if bas.startswith(b"<svg") or (bas.startswith(b"<?xml") and b"<svg" in veri[:2048].lower()):
        return "svg"
    if veri[:6] in (b"GIF87a", b"GIF89a"):
        return "gif"
    return ""


# ── Kayıt: .desktop + uygulama.json ──────────────────────────────
def desktop_kacis(deger):
    """.desktop dize değeri: satır sonu ve ters bölü kaçışı (Name, Comment…)."""
    return (deger or "").replace("\\", "\\\\").replace("\n", " ").replace("\r", " ").replace("\t", " ")


def yapilandirma_oku(kimlik):
    try:
        with open(os.path.join(veri_dizini(), kimlik, "uygulama.json"), encoding="utf-8") as f:
            j = json.load(f)
        return j if isinstance(j, dict) else {}
    except (OSError, ValueError):
        return {}


def yapilandirma_yaz(kimlik, veri):
    d = os.path.join(veri_dizini(), kimlik)
    os.makedirs(d, mode=0o700, exist_ok=True)
    gecici = os.path.join(d, "uygulama.json.yeni")
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=2)
    os.replace(gecici, os.path.join(d, "uygulama.json"))


def kimlik_gecerli(kimlik):
    return bool(re.fullmatch(r"[a-z0-9][a-z0-9-]{0,47}", kimlik or ""))


def olustur(ad, adres, simge_veri=None, simge_uzanti="", alanlar=(), kimlik=""):
    """Web uygulamasını kaydeder; kimliği döner. simge_veri PNG/SVG baytları (başka biçimi çağıran dönüştürür)."""
    adres = adres_duzelt(adres)
    if not adres:
        raise ValueError("Geçerli bir web adresi girin.")
    ad = (ad or "").strip()[:60] or baslik_kisalt(urllib.parse.urlsplit(adres).hostname or "Web")
    mevcut = {u["kimlik"] for u in liste()}
    if not kimlik_gecerli(kimlik) or kimlik in mevcut:
        kimlik = kimlik_uret(ad, adres, mevcut)
    d = os.path.join(veri_dizini(), kimlik)
    os.makedirs(os.path.join(d, "profil"), mode=0o700, exist_ok=True)
    simge = "applications-internet"
    if simge_veri and simge_uzanti in ("png", "svg"):
        yol = os.path.join(d, "simge." + simge_uzanti)
        with open(yol, "wb") as f:
            f.write(simge_veri)
        simge = yol
    yapilandirma_yaz(kimlik, {"ad": ad, "adres": adres, "alanlar": [a for a in alanlar if isinstance(a, str)],
                              "simge": simge, "izinler": {}})
    desktop_yaz(kimlik, ad, adres, simge)
    return kimlik


def desktop_yaz(kimlik, ad, adres, simge):
    os.makedirs(uygulama_dizini(), exist_ok=True)
    host = urllib.parse.urlsplit(adres).hostname or ""
    yol = os.path.join(uygulama_dizini(), ONEK + kimlik + ".desktop")
    with open(yol + ".yeni", "w", encoding="utf-8") as f:
        f.write("[Desktop Entry]\nType=Application\n"
                f"Name={desktop_kacis(ad)}\n"
                f"Comment={desktop_kacis(host)} (web uygulaması)\n"
                f"Icon={desktop_kacis(simge)}\n"
                f"Exec=angora-webuyg {kimlik}\n"
                f"StartupWMClass={ONEK}{kimlik}\n"
                "Categories=Network;WebApps;\n"
                f"Keywords={desktop_kacis(host)};web;\n"
                f"X-Angora-WebUyg={kimlik}\n")
    os.replace(yol + ".yeni", yol)
    return yol


def liste():
    """Kayıtlı web uygulamaları: [{kimlik, ad, adres, simge}]."""
    kok = veri_dizini()
    l = []
    try:
        adlar = sorted(os.listdir(kok))
    except OSError:
        return l
    for k in adlar:
        if not kimlik_gecerli(k):
            continue
        j = yapilandirma_oku(k)
        if j.get("adres"):
            l.append({"kimlik": k, "ad": j.get("ad") or k, "adres": j["adres"], "simge": j.get("simge") or "applications-internet",
                      "kayitli": os.path.isfile(os.path.join(uygulama_dizini(), ONEK + k + ".desktop"))})
    return l


def kaldir(kimlik):
    """Kaydı, simgeyi ve profili (çerezler, oturum) siler."""
    if not kimlik_gecerli(kimlik):
        return False
    try:
        os.remove(os.path.join(uygulama_dizini(), ONEK + kimlik + ".desktop"))
    except OSError:
        pass
    d = os.path.join(veri_dizini(), kimlik)
    if os.path.isdir(d) and os.path.realpath(d).startswith(os.path.realpath(veri_dizini()) + os.sep):
        shutil.rmtree(d, ignore_errors=True)
    return True


def hazir_liste():
    """Hazır liste; eklenmiş olanlarda kurulu_kimlik (aynı kimlik ya da aynı adres)."""
    l = liste()
    adresler = {u["adres"]: u["kimlik"] for u in l}
    kimlikler = {u["kimlik"] for u in l}
    sonuc = []
    for h in HAZIR:
        k = h["kimlik"] if h["kimlik"] in kimlikler else adresler.get(adres_duzelt(h["adres"]), "")
        sonuc.append(dict(h, kurulu=bool(k), kurulu_kimlik=k))
    return sonuc
