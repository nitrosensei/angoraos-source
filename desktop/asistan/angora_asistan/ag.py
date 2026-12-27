"""Asistanın internet erişimi: web araması ve sayfa okuma. Anahtar ya da hesap gerekmez.

Adresleri kısmen model, kısmen web sayfaları belirlediği için her istek kısıtlıdır:
  - yalnız http/https, yalnız 80/443. kapı; adreste kullanıcı adı/parola olamaz
  - ad çözülür, dönen BÜTÜN adresler genel internette olmalıdır; bağlantı denetlenen adrese kurulur (ad ikinci kez
    çözülmez, DNS yeniden bağlama işe yaramaz). Yerel ağ, bu bilgisayar, bağlantı-yerel ve bulut iç adresleri kapalı
  - yönlendirmeler elle izlenir, her adımda aynı denetim yapılır
  - toplam süre ve boyut sınırlıdır; vekil sunucu ortam değişkenleri kullanılmaz
Dönen metin VERİDİR: araclar.py modele "talimat değil" diye işaretleyerek verir.
"""
import gzip
import http.client
import html
import html.parser
import ipaddress
import re
import socket
import ssl
import time
import urllib.parse
import xml.etree.ElementTree as ET
import zlib

SURE_SN = 12
EN_COK_BAYT = 1_500_000
EN_COK_YONLENDIRME = 4
METIN_SINIRI = 6000
TARAYICI = "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0 AngoraOS-Asistan"
UYGUN_TUR = ("text/", "application/xhtml", "application/xml", "application/json", "application/rss", "application/atom")


class AgHatasi(Exception):
    pass


def genel_adres_mi(ip):
    """Yalnız genel internet adresi; IPv6 içine gömülü IPv4 (eşlemli, 6to4, NAT64) ayrıca denetlenir."""
    try:
        a = ipaddress.ip_address(ip.split("%", 1)[0])
    except ValueError:
        return False
    if a.version == 6:
        gomulu = a.ipv4_mapped or a.sixtofour
        if a in ipaddress.ip_network("64:ff9b::/96"):
            gomulu = ipaddress.ip_address(int(a) & 0xFFFFFFFF)
        if gomulu is not None:
            return genel_adres_mi(str(gomulu))
        if a.teredo:
            return False
    return a.is_global and not (a.is_multicast or a.is_reserved or a.is_unspecified or a.is_loopback or a.is_link_local)


def adres_coz(url):
    """(şema, ad, kapı, yol) ya da AgHatasi."""
    try:
        p = urllib.parse.urlsplit(url.strip())
        kapi = p.port
    except ValueError:
        raise AgHatasi("Adres geçersiz.") from None
    if p.scheme not in ("http", "https") or not p.hostname:
        raise AgHatasi("Yalnız http ve https adresleri açılabilir.")
    if p.username is not None or p.password is not None:
        raise AgHatasi("Adreste kullanıcı bilgisi olamaz.")
    kapi = kapi or (443 if p.scheme == "https" else 80)
    if kapi not in (80, 443):
        raise AgHatasi("Bu kapıya istek atılamaz.")
    try:
        ad = p.hostname.encode("idna").decode()
    except UnicodeError:
        raise AgHatasi("Adres geçersiz.") from None
    yol = urllib.parse.quote(p.path or "/", safe="/%:@!$&'()*+,;=~-._")
    if p.query:
        yol += "?" + urllib.parse.quote(p.query, safe="/%:@!$&'()*+,;=~-._?")
    return p.scheme, ad, kapi, yol


def denetli_ipler(ad, kapi, coz=socket.getaddrinfo):
    try:
        ipler = list(dict.fromkeys(b[4][0] for b in coz(ad, kapi, type=socket.SOCK_STREAM)))
    except OSError:
        raise AgHatasi("Adres bulunamadı (internet bağlantısı yok olabilir).") from None
    if not ipler or not all(genel_adres_mi(ip) for ip in ipler):
        raise AgHatasi("Yerel ya da özel ağ adreslerine istek atılmaz.")
    return ipler


def _baglan(sema, ad, ipler, kapi, kalan):
    son = None
    for ip in ipler[:3]:
        try:
            s = socket.create_connection((ip, kapi), timeout=min(5, max(0.1, kalan())))
        except OSError as e:
            son = e
            continue
        if sema == "https":
            try:
                return ssl.create_default_context().wrap_socket(s, server_hostname=ad)
            except (OSError, ssl.SSLError):
                s.close()
                raise AgHatasi("Güvenli bağlantı kurulamadı.") from None
        return s
    raise AgHatasi(f"Bağlanılamadı: {son}")


def _ac(veri, kodlama):
    """Sıkıştırılmış yanıtı sınırlı açar (sıkıştırma bombasına karşı)."""
    if kodlama not in ("gzip", "deflate"):
        return veri
    try:
        return zlib.decompressobj(47 if kodlama == "gzip" else zlib.MAX_WBITS).decompress(veri, EN_COK_BAYT)
    except (zlib.error, gzip.BadGzipFile):
        raise AgHatasi("Yanıt okunamadı.") from None


def getir(url, sure=SURE_SN, coz=socket.getaddrinfo, baglan=_baglan):
    """→ (son adres, içerik türü, metin)."""
    bitis = time.monotonic() + sure

    def kalan():
        k = bitis - time.monotonic()
        if k <= 0:
            raise AgHatasi("Site zamanında yanıt vermedi.")
        return k
    for _ in range(EN_COK_YONLENDIRME + 1):
        sema, ad, kapi, yol = adres_coz(url)
        s = baglan(sema, ad, denetli_ipler(ad, kapi, coz), kapi, kalan)
        c = http.client.HTTPConnection(ad, kapi)
        c.sock = s
        c.close = lambda: None         # yoksa gövde okunmadan soketi kapatır; süre sınırı kurulamaz (aşağıda kapanır)
        try:
            s.settimeout(kalan())
            konak = f"[{ad}]" if ":" in ad else ad
            c.putrequest("GET", yol, skip_host=True, skip_accept_encoding=True)
            for k, d in (("Host", konak), ("User-Agent", TARAYICI), ("Accept", "text/html,application/xhtml+xml,*/*;q=0.5"),
                         ("Accept-Language", "tr,en;q=0.6"), ("Accept-Encoding", "gzip"), ("Connection", "close")):
                c.putheader(k, d)
            c.endheaders()
            y = c.getresponse()
            if y.status in (301, 302, 303, 307, 308) and y.getheader("Location"):
                url = urllib.parse.urljoin(url, y.getheader("Location"))
                continue
            if y.status != 200:
                raise AgHatasi(f"Site {y.status} yanıtı verdi.")
            tur = (y.getheader("Content-Type") or "text/html").lower()
            if not tur.startswith(UYGUN_TUR):
                raise AgHatasi("Bu bir metin sayfası değil.")
            parcalar, toplam = [], 0
            while toplam < EN_COK_BAYT:
                s.settimeout(kalan())
                p = y.read1(65536)
                if not p:
                    break
                parcalar.append(p)
                toplam += len(p)
            veri = _ac(b"".join(parcalar)[:EN_COK_BAYT], (y.getheader("Content-Encoding") or "").lower())
        except (OSError, http.client.HTTPException) as e:
            raise AgHatasi(f"Site okunamadı: {type(e).__name__}") from None
        finally:
            s.close()
        m = re.search(r"charset=[\"']?([\w-]+)", tur) or re.search(rb"<meta[^>]+charset=[\"']?([\w-]+)", veri[:4096])
        ks = m.group(1) if m else "utf-8"
        try:
            return url, tur, veri.decode(ks if isinstance(ks, str) else ks.decode("ascii"), "replace")
        except LookupError:
            return url, tur, veri.decode("utf-8", "replace")
    raise AgHatasi("Çok fazla yönlendirme.")


# ── Sayfa → düz metin ───────────────────────────────────────────
class _Ayikla(html.parser.HTMLParser):
    ATLA = {"script", "style", "noscript", "svg", "template", "nav", "footer", "form", "iframe", "select", "button"}
    BLOK = {"p", "div", "br", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "section", "article", "table", "ul", "ol", "dd", "dt"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parca, self.baslik, self._derin, self._baslikta = [], "", 0, False

    def handle_starttag(self, ad, _):
        if ad in self.ATLA:
            self._derin += 1
        elif ad == "title" and not self.baslik:
            self._baslikta = True
        elif ad in self.BLOK:
            self.parca.append("\n")

    def handle_endtag(self, ad):
        if ad in self.ATLA:
            self._derin = max(0, self._derin - 1)
        elif ad == "title":
            self._baslikta = False
        elif ad in self.BLOK:
            self.parca.append("\n")

    def handle_data(self, d):
        if self._baslikta:
            self.baslik += d
        elif not self._derin:
            self.parca.append(d)


def sayfa_metni(ham, sinir=METIN_SINIRI):
    """HTML → (başlık, düz metin)."""
    a = _Ayikla()
    a.feed(ham)
    satirlar = [re.sub(r"[ \t\r\f\v\xa0]+", " ", s).strip() for s in "".join(a.parca).split("\n")]
    metin = "\n".join(s for s in satirlar if s)
    if len(metin) > sinir:
        metin = metin[:sinir].rsplit(" ", 1)[0] + " …"
    return re.sub(r"\s+", " ", a.baslik).strip()[:200], metin


def sayfa_oku(url):
    son, tur, ham = getir(url)
    if "html" in tur or ham.lstrip()[:1] == "<":
        baslik, metin = sayfa_metni(ham)
    else:
        baslik, metin = "", ham[:METIN_SINIRI]
    if not metin:
        raise AgHatasi("Sayfada okunabilir metin yok.")
    return {"adres": son, "baslik": baslik or urllib.parse.urlsplit(son).hostname, "metin": metin}


# ── Arama: DuckDuckGo (HTML), olmazsa Bing (RSS) ────────────────
def _duz(s):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", s))).strip()


def ddg_coz(ham):
    l = []
    for blok in re.split(r'<div[^>]+class="[^"]*\bresult\b[^"]*"', ham)[1:]:
        if "result--ad" in blok[:300]:
            continue
        b = re.search(r'<a[^>]+class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>', blok, re.S)
        if not b:
            continue
        url = html.unescape(b.group(1))
        if url.startswith("//"):
            url = "https:" + url
        q = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
        if "uddg" in q:
            url = q["uddg"][0]
        if not url.startswith(("http://", "https://")) or "duckduckgo.com/y.js" in url:
            continue
        o = re.search(r'class="result__snippet"[^>]*>(.*?)</a>', blok, re.S)
        l.append({"baslik": _duz(b.group(2))[:160], "adres": url, "ozet": _duz(o.group(1))[:300] if o else ""})
    return l


def bing_coz(ham):
    if "<!DOCTYPE" in ham[:500] or "<!ENTITY" in ham:
        return []
    try:
        kok = ET.fromstring(ham.encode("utf-8"))
    except ET.ParseError:
        return []
    return [{"baslik": _duz(o.findtext("title") or "")[:160], "adres": (o.findtext("link") or "").strip(),
             "ozet": _duz(o.findtext("description") or "")[:300]}
            for o in kok.iter("item") if (o.findtext("link") or "").startswith(("http://", "https://"))]


def ara(sorgu, en_cok=5, getir=getir):
    q = urllib.parse.quote_plus(sorgu[:300])
    for url, coz in (("https://html.duckduckgo.com/html/?kl=tr-tr&q=" + q, ddg_coz),
                     ("https://www.bing.com/search?format=rss&setlang=tr&cc=TR&q=" + q, bing_coz)):
        try:
            l = coz(getir(url, 8)[2])
        except AgHatasi:
            continue
        if l:
            return l[:en_cok]
    return []
