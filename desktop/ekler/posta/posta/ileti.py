"""E-posta iletisi çözme, güvenli HTML'e çevirme ve yeni ileti oluşturma. Qt'ye ve ağa bağımlı değildir."""
import base64
import email
import email.policy
import email.utils
import html
import mimetypes
import os
import re
import time
import urllib.parse
from email.header import decode_header
from email.message import EmailMessage
from html.parser import HTMLParser


# ── Çözme ───────────────────────────────────────────────────────
def baslik(ham):
    """RFC 2047 başlığı → düz yazı; bozuk kodlamada bile patlamaz, satır sonu ve denetim karakteri bırakmaz."""
    if ham is None:
        return ""
    parcalar = []
    try:
        for p, k in decode_header(str(ham)):
            if isinstance(p, bytes):
                try:
                    p = p.decode(k or "utf-8")
                except (LookupError, UnicodeDecodeError):
                    p = p.decode("cp1254", "replace")
            parcalar.append(p)
    except Exception:  # noqa: BLE001 — bozuk başlık iletiyi açılmaz yapmamalı
        parcalar = [str(ham)]
    return re.sub(r"[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]+", " ", "".join(parcalar)).strip()


def adresler(*hamlar):
    """Başlık(lar) → [(ad, adres)]. Önce ayrıştırılır sonra çözülür: kodlu addaki virgül adresi bölmesin."""
    l = []
    for ad, a in email.utils.getaddresses([str(h) for h in hamlar if h]):
        a = a.strip()
        if "@" in a:
            l.append((baslik(ad), a))
    return l


def zaman(msj):
    try:
        return email.utils.parsedate_to_datetime(str(msj.get("Date"))).timestamp()
    except (TypeError, ValueError, OverflowError, IndexError):
        return 0


def mesaj_kimlikleri(ham):
    return re.findall(r"<[^<>\s]+>", str(ham or ""))


def _metin(p):
    ham = p.get_payload(decode=True) or b""
    for k in (p.get_content_charset(), "utf-8", "cp1254"):
        if k:
            try:
                return ham.decode(k)
            except (LookupError, UnicodeDecodeError):
                continue
    return ham.decode("utf-8", "replace")


def guvenli_ad(ad, varsayilan="ek"):
    """Ek dosya adı: yol parçası, denetim karakteri, baştaki nokta yok; makul uzunluk."""
    ad = os.path.basename(baslik(ad).replace("\\", "/"))
    ad = re.sub(r'[<>:"/|?*]', "_", ad).strip(" .")
    kok, uz = os.path.splitext(ad)
    return (kok[:120] + uz[:20]) or varsayilan


def coz(ham):
    """bayt → {html, duz, ekler: [{sira, ad, tur, boyut, cid, ici}], …}. Ek içeriği ek_verisi(ham, sira) ile alınır."""
    msj = email.message_from_bytes(ham, policy=email.policy.compat32)
    d = {"html": "", "duz": "", "ekler": [], "kimden": adresler(msj.get("From")), "kime": adresler(*msj.get_all("To", [])),
         "cc": adresler(*msj.get_all("Cc", [])), "yanit": adresler(msj.get("Reply-To")), "konu": baslik(msj.get("Subject")),
         "tarih": zaman(msj), "mid": (mesaj_kimlikleri(msj.get("Message-ID")) or [""])[0],
         "referanslar": mesaj_kimlikleri(msj.get("References")) or mesaj_kimlikleri(msj.get("In-Reply-To")),
         "bcc": adresler(*msj.get_all("Bcc", [])), "yanitlanan": (mesaj_kimlikleri(msj.get("In-Reply-To")) or [""])[0],
         "abonelik": _abonelik(msj)}
    for i, p in enumerate(_yapraklar(msj)):
        tur = p.get_content_type()
        ad = p.get_filename()
        ek_mi = p.get_content_disposition() == "attachment" or (ad and not tur.startswith("text/"))
        if tur == "text/html" and not ek_mi:
            d["html"] += _metin(p)
        elif tur == "text/plain" and not ek_mi and not ad:
            d["duz"] += _metin(p)
        else:
            if tur == "message/rfc822":
                ad = ad or "ileti.eml"
            govde = _bayt(p)
            cid = (p.get("Content-ID") or "").strip("<> \t\r\n")
            d["ekler"].append({"sira": i, "ad": guvenli_ad(ad, "ek" + (mimetypes.guess_extension(tur) or "")), "tur": tur,
                               "boyut": len(govde), "cid": cid, "ici": False})
    for e in d["ekler"]:       # gövdede gösterilen resimler ek listesinde yinelenmez
        e["ici"] = bool(e["cid"] and e["tur"].startswith("image/") and "cid:" + e["cid"] in urllib.parse.unquote(d["html"]))
    return d


def _yapraklar(msj):
    if msj.is_multipart() and msj.get_content_type() != "message/rfc822":
        for p in msj.get_payload():
            yield from _yapraklar(p)
    else:
        yield msj


def _bayt(p):
    if p.get_content_type() == "message/rfc822" and p.is_multipart():
        return p.get_payload(0).as_bytes()
    return p.get_payload(decode=True) or b""


def ek_verisi(ham, sira):
    for i, p in enumerate(_yapraklar(email.message_from_bytes(ham, policy=email.policy.compat32))):
        if i == sira:
            return _bayt(p)
    return b""


def _abonelik(msj):
    """List-Unsubscribe → açılacak adres (https ya da mailto)."""
    l = re.findall(r"<((?:https|mailto):[^<>\s]+)>", str(msj.get("List-Unsubscribe") or ""))
    return next((x for x in l if x.startswith("https:")), l[0] if l else "")


class _Duz(HTMLParser):
    BLOK = {"p", "div", "br", "tr", "li", "h1", "h2", "h3", "h4", "table", "blockquote", "hr"}
    ATLA = {"style", "script", "head", "title"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.cikti, self.atla = [], 0

    def handle_starttag(self, t, a):
        if t in self.ATLA:
            self.atla += 1
        elif t in self.BLOK:
            self.cikti.append("\n")

    def handle_endtag(self, t):
        if t in self.ATLA:
            self.atla = max(0, self.atla - 1)

    def handle_data(self, d):
        if not self.atla:
            self.cikti.append(re.sub(r"\s+", " ", d))


def html_duz(h):
    a = _Duz()
    try:
        a.feed(re.sub(r"(?is)<(style|script|head)\b.*?</\1\s*>", " ", h))
        a.close()
    except Exception:  # noqa: BLE001
        return re.sub(r"<[^>]+>", " ", h)
    m = re.sub(r"[ \t\xa0\u200b-\u200f\u034f\ufeff\xad]+", " ", "".join(a.cikti))
    return re.sub(r" ?\n ?(\n ?)+", "\n\n", m).strip()


def duz_metin(d):
    return d["duz"].strip() if d["duz"].strip() else html_duz(d["html"])


def ozet(d, n=160):
    """Liste için ilk satırlar: alıntılar ve çizgiler atlanır."""
    satirlar = [s for s in duz_metin(d).splitlines() if s.strip() and not s.lstrip().startswith(">") and not re.match(r"^[\s_\-=*#]+$", s)]
    return re.sub(r"\s+", " ", " ".join(satirlar[:12])).strip()[:n]


def sade(m):
    """Aramada büyük/küçük harf ve Türkçe ı/i farkı gözetilmez."""
    return (m or "").replace("İ", "i").replace("I", "i").lower().replace("ı", "i")


# ── Güvenli HTML ────────────────────────────────────────────────
_SIL_ICERIKLE = {"script", "iframe", "object", "applet", "noscript", "template", "title", "svg", "math", "video", "audio",
                 "select", "textarea", "button", "frameset"}
_SIL = {"embed", "form", "input", "meta", "link", "base", "frame", "param", "source", "html", "head", "body", "option"}
_BOS = {"br", "hr", "img", "col", "area", "wbr"}
_ADRESLI = {"href", "src", "background", "cite"}
_ALAN = re.compile(r"(?:https?://)?(?:www\.)?([a-z0-9-]+(?:\.[a-z0-9-]+)+)", re.I)


class _Temizleyici(HTMLParser):
    """Etkin içeriği atar, cid: resimlerini gömer, uzak kaynakları sayar, adresi yazısıyla uyuşmayan bağlantıları işaretler.
    Asıl kilit gösterimdedir: JavaScript kapalı, CSP 'none' ve ağ süzgeci (web.py). Bu sınıf ilk katmandır."""

    def __init__(self, resimler):
        super().__init__(convert_charrefs=False)
        self.resimler, self.cikti = resimler, []
        self.atla, self.atlanan, self.uzak = 0, "", 0
        self.bag, self.bag_yazi, self.supheli = "", "", []
        self.stil, self.govde_stil = False, ""

    def _css(self, s):
        self.uzak += len(re.findall(r"url\(\s*['\"]?\s*(?:https?:)?//", s, re.I))
        return re.sub(r"(?i)@import[^;]*;?|expression\s*\(|-moz-binding|behavior\s*:", "", s)

    def handle_starttag(self, t, oz):
        if self.atla:
            self.atla += t == self.atlanan
            return
        if t in _SIL_ICERIKLE:
            self.atla, self.atlanan = 1, t
            return
        if t == "body":        # zemin rengi korunur
            for k, v in oz:
                if k == "bgcolor" and v and re.match(r"^#?\w+$", v):
                    self.govde_stil += "background:%s;" % v
                elif k == "style" and v:
                    self.govde_stil += self._css(v)
        if t in _SIL:
            return
        self.stil = t == "style"
        cikan = []
        for k, v in oz:
            v = v or ""
            if not re.match(r"^[a-z][a-z0-9_:-]*$", k) or k.startswith("on") or k in ("srcset", "ping", "action", "formaction", "target", "srcdoc"):
                continue
            if k in _ADRESLI:
                a = re.sub(r"[\x00-\x20]+", "", v) if k != "href" else v.strip()
                sema = re.sub(r"[\x00-\x20]+", "", a).lower()
                if k in ("src", "background"):
                    if sema.startswith("cid:"):
                        v = self.resimler.get(urllib.parse.unquote(a[4:]), "")
                    elif sema.startswith(("http://", "https://", "//")):
                        self.uzak += 1
                        v = "https:" + a if sema.startswith("//") else a
                    elif not re.match(r"^data:image/(png|jpe?g|gif|webp|bmp);", sema):
                        continue
                elif not sema.startswith(("http://", "https://", "mailto:", "tel:", "#")):
                    continue
                else:
                    v = a
            elif k == "style":
                v = self._css(v)
            cikan.append(' %s="%s"' % (k, html.escape(v, quote=True)))
            if t == "a" and k == "href":
                self.bag, self.bag_yazi = v, ""
        self.cikti.append("<" + t + "".join(cikan) + ">")

    def handle_startendtag(self, t, oz):
        self.handle_starttag(t, oz)
        if t not in _BOS:
            self.handle_endtag(t)

    def handle_endtag(self, t):
        if self.atla:
            if t == self.atlanan:
                self.atla -= 1
            return
        if t in _SIL or t in _SIL_ICERIKLE or t in _BOS:
            return
        if t == "style":
            self.stil = False
        if t == "a" and self.bag:
            if baglanti_supheli(self.bag, self.bag_yazi):
                self.supheli.append(self.bag)
            self.bag = ""
        self.cikti.append("</" + t + ">")

    def handle_data(self, d):
        if self.atla:
            return
        if self.stil:
            self.cikti.append(self._css(d).replace("<", ""))
            return
        if self.bag:
            self.bag_yazi += d
        self.cikti.append(d.replace("<", "&lt;"))

    def handle_entityref(self, n):
        if not self.atla:
            self.cikti.append("&" + n + ";")

    def handle_charref(self, n):
        if not self.atla:
            self.cikti.append("&#" + n + ";")


def _kok_alan(a):
    p = a.lower().rstrip(".").split(".")
    return ".".join(p[-3:] if len(p) > 2 and len(p[-1]) == 2 and p[-2] in ("com", "org", "net", "gov", "edu", "co", "gen", "bel", "k12", "av", "dr") else p[-2:])


def baglanti_supheli(adres, yazi):
    """Yazısı bir site adresi olan ama başka siteye götüren bağlantı (oltalama işareti)."""
    m = _ALAN.fullmatch(re.split(r"[/?#]", yazi.strip().split("://")[-1])[0]) if yazi.strip() and " " not in yazi.strip() else None
    if not m or not adres.lower().startswith("http"):
        return False
    son = m.group(1).rsplit(".", 1)[-1].lower()
    if son in ("pdf", "docx", "xlsx", "zip", "jpg", "png", "txt"):
        return False
    try:
        gercek = urllib.parse.urlsplit(adres).hostname or ""
    except ValueError:
        return True
    return _kok_alan(gercek) != _kok_alan(m.group(1))


def _duz_html(m):
    """Düz metin iletisi: bağlantılar tıklanır, alıntı satırları soluk."""
    satirlar = []
    for s in m.replace("\r\n", "\n").split("\n"):
        k = html.escape(s, quote=False)
        k = re.sub(r"(https?://[^\s<>\"]+[^\s<>\".,;:!?)\]'])", lambda x: '<a href="%s">%s</a>' % (x.group(1).replace('"', "%22"), x.group(1)), k)
        satirlar.append('<span class="alinti">%s</span>' % k if s.startswith(">") else k)
    return '<div class="duz">' + "\n".join(satirlar) + "</div>"


def goster(ham, uzak_izin=False, koyu=False, vurgu="#0A84FF"):
    """Okuma alanında gösterilecek belge → {html, uzak (engellenen uzak kaynak sayısı), supheli: [adres]}."""
    d = coz(ham)
    if d["html"].strip():
        resimler = {}
        for e in d["ekler"]:
            if e["cid"] and e["tur"].startswith("image/") and e["tur"] != "image/svg+xml":
                resimler[e["cid"]] = "data:%s;base64,%s" % (e["tur"], base64.b64encode(ek_verisi(ham, e["sira"])).decode())
        t = _Temizleyici(resimler)
        t.feed(d["html"])
        t.close()
        govde, uzak, supheli, stil, duz = "".join(t.cikti), t.uzak, t.supheli, t.govde_stil, False
        # Biçimsiz HTML (kişisel yazışma): renk ya da düzen dayatmıyor, düz metin gibi sistem temasını izler
        duz = not re.search(r"(?i)color|background|<(style|table|img|font)\b", stil + re.sub(r"(?i)https?://\S+", "", govde))
    else:
        govde, uzak, supheli, stil, duz = _duz_html(d["duz"]), 0, [], "", True
    # HTML iletiler beyaz kâğıtta durur (gönderen öyle tasarladı); düz metin ve biçimsiz HTML sistem temasını izler
    zemin, yazi, soluk = ("#1E1E20", "#F5F5F7", "#A1A1A6") if koyu and duz else ("#FFFFFF", "#1D1D1F", "#6E6E73")
    csp = "default-src 'none'; style-src 'unsafe-inline'; img-src data:%s; form-action 'none'" % (" https: http:" if uzak_izin else "")
    return {"uzak": uzak, "supheli": supheli, "duz": duz, "html":
            '<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="%s">'
            '<meta name="referrer" content="no-referrer"><style>html{background:%s;color-scheme:%s}::-webkit-scrollbar{width:10px;height:10px}::-webkit-scrollbar-thumb{background:#8888;border-radius:5px;border:2px solid transparent;background-clip:content-box}'
            'body{margin:0;padding:20px 24px 40px;font:14px/1.55 Inter,"Noto Sans",sans-serif;color:%s;background:%s;overflow-wrap:anywhere}'
            'img{max-width:100%%;height:auto}a{color:%s}pre{white-space:pre-wrap}.duz{white-space:pre-wrap;max-width:760px}.alinti{color:%s}'
            'blockquote{margin:8px 0;padding-left:12px;border-left:2px solid #C7C7CC}</style></head><body style="%s">%s</body></html>'
            % (csp, zemin, "dark" if koyu and duz else "light", yazi, zemin, vurgu if duz else "#0A66D0", soluk, html.escape(stil, quote=True), govde)}


# ── Yazma ───────────────────────────────────────────────────────
def alinti_basligi(d):
    ad, a = d["kimden"][0] if d["kimden"] else ("", "")
    t = time.localtime(d["tarih"] or time.time())
    return "%02d.%02d.%d %02d:%02d tarihinde %s yazdı:" % (t.tm_mday, t.tm_mon, t.tm_year, t.tm_hour, t.tm_min, ("%s <%s>" % (ad, a)) if ad else a)


def alinti(d):
    """Yanıt/iletme için sade alıntı (düz metinden; gönderenin biçimi ve izleme resimleri taşınmaz)."""
    return "<br>".join(html.escape(s, quote=False) for s in duz_metin(d).splitlines())


def konu_on(konu, on):
    """'Re: Ynt: Fwd: X' yığılmaz."""
    s = re.sub(r"(?i)^((re|ynt|yan|fwd|fw|ilt|aw|wg)\s*(\[\d+\])?\s*:\s*)+", "", konu or "")
    return on + ": " + s


def adres_yaz(ad, a):
    return email.utils.formataddr((ad, a)) if ad else a


def adres_yaz_gorunur(ad, a):
    """Yazma alanında gösterilen biçim (kodlanmamış): Ayşe Yılmaz <a@b>; adında virgül varsa tırnaklı."""
    if not ad:
        return a
    ad = ad.replace(chr(34), "")
    return ("%s <%s>" if not re.search(r"[,;<>@]", ad) else chr(34) + "%s" + chr(34) + " <%s>") % (ad, a)


def olustur(kimden, kime, konu, govde_html, cc=(), bcc=(), ekler=(), yanitlanan="", referanslar=(), alinti_html="", taslak=False):
    """Gönderime hazır bayt. kimden/kime: (ad, adres). ekler: [{yol, ad}]. Bcc yalnız taslakta başlığa yazılır."""
    m = EmailMessage(policy=email.policy.SMTP)

    def tek(s):       # başlığa satır sonu sokulamaz
        return re.sub(r"[\r\n]+", " ", s or "").strip()
    alan = kimden[1].rsplit("@", 1)[-1]
    m["From"] = adres_yaz(tek(kimden[0]), tek(kimden[1]))
    for b, l in (("To", kime), ("Cc", cc)) + ((("Bcc", bcc),) if taslak else ()):
        if l:
            m[b] = ", ".join(adres_yaz(tek(x), tek(y)) for x, y in l)
    m["Subject"] = tek(konu)
    m["Date"] = email.utils.formatdate(localtime=True)
    m["Message-ID"] = email.utils.make_msgid(domain=alan if re.fullmatch(r"[A-Za-z0-9.-]+", alan) else "angoraos.local")
    if yanitlanan:
        m["In-Reply-To"] = tek(yanitlanan)
        m["References"] = " ".join(tek(x) for x in ([*referanslar][-20:] + ([yanitlanan] if yanitlanan not in referanslar else [])))
    m["User-Agent"] = "AngoraOS Posta"
    tam = govde_html + alinti_html
    m.set_content(html_duz(tam) + "\n", cte="quoted-printable")
    m.add_alternative('<!doctype html><html><head><meta charset="utf-8"></head><body style="font-family:Inter,Arial,sans-serif;font-size:14px;'
                      'line-height:1.5">' + tam + "</body></html>\n", subtype="html", cte="quoted-printable")
    for e in ekler:
        with open(e["yol"], "rb") as f:
            veri = f.read()
        ana, alt = (mimetypes.guess_type(e["ad"])[0] or "application/octet-stream").split("/", 1)
        if ana in ("message", "multipart"):
            ana, alt = "application", "octet-stream"
        m.add_attachment(veri, maintype=ana, subtype=alt, filename=e["ad"])
    return m.as_bytes()
