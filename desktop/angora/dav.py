"""CardDAV (RFC 6352) ve CalDAV (RFC 4791) istemcisi: keşif, koleksiyonlar, eşitleme, yazma.

iCloud, Google, Nextcloud, Fastmail, Radicale, Baïkal… hepsi aynı standardı konuşur; mobil sürüm de aynı
sunucularla aynı biçimde eşitler (iCloud mantığı: veri kullanıcının kendi hesabında durur).
Ağ işlemleri engelleyicidir: arka planda (servis.arka) çağrılır."""
import time
import urllib.parse
import xml.etree.ElementTree as ET

import requests

NS = {"d": "DAV:", "card": "urn:ietf:params:xml:ns:carddav", "cal": "urn:ietf:params:xml:ns:caldav",
      "cs": "http://calendarserver.org/ns/", "ic": "http://apple.com/ns/ical/"}
for _k, _v in NS.items():
    ET.register_namespace(_k, _v)
AJAN = "AngoraOS/1.0 (Kisiler, Takvim)"   # HTTP başlığı: yalnız ASCII
ZAMAN = 30


class DavHata(Exception):
    def __init__(self, ileti, kod=0):
        super().__init__(ileti)
        self.kod = kod


class Oturum:
    """Kimlik doğrulama: kullanıcı+parola (Basic/Digest) ya da OAuth erişim belirteci (belirtec_fn() → str)."""

    def __init__(self, kullanici="", parola="", belirtec_fn=None):
        self.s = requests.Session()
        self.s.headers["User-Agent"] = AJAN
        self.belirtec_fn = belirtec_fn
        if not belirtec_fn and kullanici:
            self.s.auth = (kullanici, parola)

    def istek(self, yontem, url, govde=None, basliklar=None, derinlik=None, yonlendir=6):
        b = dict(basliklar or {})
        if derinlik is not None:
            b["Depth"] = str(derinlik)
        if govde is not None and "Content-Type" not in b:
            b["Content-Type"] = "application/xml; charset=utf-8"
        if self.belirtec_fn:
            b["Authorization"] = "Bearer " + self.belirtec_fn()
        for _ in range(yonlendir):
            try:
                r = self.s.request(yontem, url, data=govde.encode("utf-8") if isinstance(govde, str) else govde,
                                   headers=b, timeout=ZAMAN, allow_redirects=False)
            except requests.exceptions.SSLError as e:
                raise DavHata("Sunucunun güvenlik sertifikası doğrulanamadı.") from e
            except requests.exceptions.ConnectionError as e:
                raise DavHata("Sunucuya bağlanılamadı. İnternet bağlantınızı ve adresi denetleyin.") from e
            except requests.exceptions.Timeout as e:
                raise DavHata("Sunucu yanıt vermedi.") from e
            except (requests.exceptions.RequestException, ValueError) as e:    # InvalidURL, MissingSchema…
                raise DavHata("Sunucu adresi geçersiz.") from e
            # PROPFIND/REPORT yönlendirmede yöntemi korumalı (requests GET'e çevirir); bu yüzden elle izlenir
            if r.status_code in (301, 302, 303, 307, 308) and "Location" in r.headers:
                url = urllib.parse.urljoin(url, r.headers["Location"])
                continue
            r.son_url = url
            return r
        raise DavHata("Sunucu çok fazla yönlendirme yaptı.")


def _denetle(r, beklenen=(200, 207)):
    if r.status_code in beklenen:
        return r
    if r.status_code == 401:
        raise DavHata("Kullanıcı adı ya da parola kabul edilmedi.", 401)
    if r.status_code == 403:
        raise DavHata("Bu işlem için izin yok.", 403)
    if r.status_code == 404:
        raise DavHata("Sunucuda bulunamadı.", 404)
    if r.status_code == 412:
        raise DavHata("Kayıt başka bir aygıtta değiştirilmiş.", 412)
    raise DavHata(f"Sunucu hatası ({r.status_code}).", r.status_code)


def _propfind(o, url, ozellikler, derinlik=0):
    govde = ('<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:" xmlns:card="urn:ietf:params:xml:ns:carddav" '
             'xmlns:cal="urn:ietf:params:xml:ns:caldav" xmlns:cs="http://calendarserver.org/ns/" '
             'xmlns:ic="http://apple.com/ns/ical/"><d:prop>' + "".join(f"<{p}/>" for p in ozellikler) + "</d:prop></d:propfind>")
    r = _denetle(o.istek("PROPFIND", url, govde, derinlik=derinlik))
    return r.son_url, _yanitlar(r.content)


def _yanitlar(icerik):
    """multistatus → [(href, {prop-elemanı: Element}, durum)] — yalnız 200 durumlu özellikler."""
    try:
        kok = ET.fromstring(icerik)
    except ET.ParseError as e:
        raise DavHata("Sunucunun yanıtı anlaşılamadı.") from e
    sonuc = []
    for y in kok.findall("d:response", NS):
        href = urllib.parse.unquote(y.findtext("d:href", "", NS).strip())
        ozellik = {}
        for ps in y.findall("d:propstat", NS):
            if " 200" not in (ps.findtext("d:status", "", NS) or ""):
                continue
            for p in (ps.find("d:prop", NS) if ps.find("d:prop", NS) is not None else []):
                ozellik[p.tag] = p
        sonuc.append((href, ozellik, y.findtext("d:status", "", NS) or ""))
    return sonuc


def _t(ns, ad):
    return "{%s}%s" % (NS[ns], ad)


def _href(el):
    if el is None:
        return ""
    h = el.find("d:href", NS)
    return urllib.parse.unquote(h.text.strip()) if h is not None and h.text else ""


def _tam(taban, href):
    return urllib.parse.urljoin(taban, urllib.parse.quote(href, safe="/:@%+~"))


# ── Keşif ────────────────────────────────────────────────────────
def kesfet(sunucu, tur, o):
    """tur: 'carddav' | 'caldav'. Ev koleksiyonunun (addressbook-home-set / calendar-home-set) tam adresi."""
    sunucu = sunucu.strip()
    if not sunucu.startswith(("http://", "https://")):
        sunucu = "https://" + sunucu
    p = urllib.parse.urlsplit(sunucu)
    adaylar = []
    if p.path not in ("", "/"):
        adaylar.append(sunucu)
    adaylar += [f"{p.scheme}://{p.netloc}/.well-known/{tur}", f"{p.scheme}://{p.netloc}/remote.php/dav/",
                f"{p.scheme}://{p.netloc}/"]
    ev_ozellik = "card:addressbook-home-set" if tur == "carddav" else "cal:calendar-home-set"
    son_hata = None
    for aday in adaylar:
        try:
            url, y = _propfind(o, aday, ["d:current-user-principal", ev_ozellik])
        except DavHata as e:
            if e.kod == 401:
                raise
            son_hata = e
            continue
        ozel = y[0][1] if y else {}
        ev = _href(ozel.get(_t("card" if tur == "carddav" else "cal", ev_ozellik.split(":")[1])))
        if ev:
            return _tam(url, ev)
        ilke = _href(ozel.get(_t("d", "current-user-principal")))
        if not ilke:
            continue
        ilke_url = _tam(url, ilke)
        try:
            url2, y2 = _propfind(o, ilke_url, [ev_ozellik])
        except DavHata as e:
            son_hata = e
            continue
        ev = _href((y2[0][1] if y2 else {}).get(_t("card" if tur == "carddav" else "cal", ev_ozellik.split(":")[1])))
        if ev:
            return _tam(url2, ev)
    if son_hata:
        raise son_hata
    raise DavHata("Bu sunucuda " + ("kişi" if tur == "carddav" else "takvim") + " hizmeti bulunamadı.")


def koleksiyonlar(ev, tur, o):
    """[{url, ad, ctag, token, renk, bilesenler, salt_okunur}] — adres defterleri ya da takvimler."""
    url, y = _propfind(o, ev, ["d:resourcetype", "d:displayname", "cs:getctag", "d:sync-token", "ic:calendar-color",
                               "cal:supported-calendar-component-set", "d:current-user-privilege-set"], derinlik=1)
    sonuc = []
    for href, oz, _ in y:
        rt = oz.get(_t("d", "resourcetype"))
        if rt is None:
            continue
        if tur == "carddav" and rt.find("card:addressbook", NS) is None:
            continue
        if tur == "caldav" and rt.find("cal:calendar", NS) is None:
            continue
        bilesen = [c.get("name") for c in (oz.get(_t("cal", "supported-calendar-component-set")) if oz.get(_t("cal", "supported-calendar-component-set")) is not None else [])]
        yetki = oz.get(_t("d", "current-user-privilege-set"))
        salt = yetki is not None and not any(p.find(f"d:{a}", NS) is not None
                                             for p in yetki.findall("d:privilege", NS) for a in ("write", "write-content", "all"))
        renk = (oz.get(_t("ic", "calendar-color")).text or "").strip() if oz.get(_t("ic", "calendar-color")) is not None else ""
        ad_el = oz.get(_t("d", "displayname"))
        sonuc.append({"url": _tam(url, href), "ad": (ad_el.text or "").strip() if ad_el is not None else "",
                      "ctag": (oz[_t("cs", "getctag")].text or "") if _t("cs", "getctag") in oz else "",
                      "token": (oz[_t("d", "sync-token")].text or "") if _t("d", "sync-token") in oz else "",
                      "renk": renk[:7] if renk.startswith("#") else "", "bilesenler": bilesen or ["VEVENT", "VTODO"],
                      "salt_okunur": salt})
    return sonuc


# ── Eşitleme ─────────────────────────────────────────────────────
def etiketler(koleksiyon, o):
    """{href: etag} — koleksiyondaki bütün nesneler (sync-collection desteklemeyen sunucular için)."""
    url, y = _propfind(o, koleksiyon, ["d:getetag", "d:resourcetype"], derinlik=1)
    temel = urllib.parse.urlsplit(url).path.rstrip("/")
    sonuc = {}
    for href, oz, _ in y:
        if urllib.parse.urlsplit(href).path.rstrip("/") == urllib.parse.unquote(temel):
            continue
        rt = oz.get(_t("d", "resourcetype"))
        if rt is not None and rt.find("d:collection", NS) is not None:
            continue
        et = oz.get(_t("d", "getetag"))
        sonuc[href] = (et.text or "").strip() if et is not None else ""
    return sonuc


def degisenler(koleksiyon, token, o):
    """RFC 6578 sync-collection: ({href: etag} değişen/yeni, [href] silinen, yeni_token). Desteklenmezse None."""
    govde = ('<?xml version="1.0" encoding="utf-8"?><d:sync-collection xmlns:d="DAV:">'
             f'<d:sync-token>{_kacir(token or "")}</d:sync-token><d:sync-level>1</d:sync-level>'
             '<d:prop><d:getetag/></d:prop></d:sync-collection>')
    r = o.istek("REPORT", koleksiyon, govde, derinlik=0 if token else 1)
    if r.status_code in (400, 403, 409, 415, 501) or (r.status_code == 207 and b"sync-token" not in r.content):
        return None
    _denetle(r)
    kok = ET.fromstring(r.content)
    degisen, silinen = {}, []
    for y in kok.findall("d:response", NS):
        href = urllib.parse.unquote(y.findtext("d:href", "", NS).strip())
        if " 404" in (y.findtext("d:status", "", NS) or ""):
            silinen.append(href)
            continue
        et = y.find(".//d:getetag", NS)
        if et is not None:
            degisen[href] = (et.text or "").strip()
    return degisen, silinen, (kok.findtext("d:sync-token", "", NS) or "").strip()


def coklu_al(koleksiyon, hrefler, tur, o, parca=80):
    """{href: (etag, veri)} — addressbook-multiget / calendar-multiget."""
    sonuc = {}
    hrefler = list(hrefler)
    on, veri = ("card", "card:address-data") if tur == "carddav" else ("cal", "cal:calendar-data")
    kok_ad = "card:addressbook-multiget" if tur == "carddav" else "cal:calendar-multiget"
    for i in range(0, len(hrefler), parca):
        govde = (f'<?xml version="1.0" encoding="utf-8"?><{kok_ad} xmlns:d="DAV:" xmlns:card="{NS["card"]}" xmlns:cal="{NS["cal"]}">'
                 f'<d:prop><d:getetag/><{veri}/></d:prop>'
                 + "".join(f"<d:href>{_kacir(urllib.parse.quote(h, safe='/:@%+~'))}</d:href>" for h in hrefler[i:i + parca])
                 + f"</{kok_ad}>")
        r = _denetle(o.istek("REPORT", koleksiyon, govde, derinlik=1))
        for href, oz, _ in _yanitlar(r.content):
            v = oz.get(_t(on, veri.split(":")[1]))
            if v is not None and v.text:
                et = oz.get(_t("d", "getetag"))
                sonuc[href] = ((et.text or "").strip() if et is not None else "", v.text)
    return sonuc


def koy(url, veri, icerik_turu, o, etag=None, yeni=False):
    """Nesneyi yazar; yeni etag'i (sunucu vermezse boş) döner. etag verildiyse çakışmada DavHata(412)."""
    b = {"Content-Type": icerik_turu + "; charset=utf-8"}
    if yeni:
        b["If-None-Match"] = "*"
    elif etag:
        b["If-Match"] = etag
    r = _denetle(o.istek("PUT", url, veri, basliklar=b), (200, 201, 204))
    return r.headers.get("ETag", "")


def sil(url, o, etag=None):
    r = o.istek("DELETE", url, basliklar={"If-Match": etag} if etag else {})
    if r.status_code == 404:
        return
    _denetle(r, (200, 204))


def _kacir(m):
    return m.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def simdi():
    return time.time()
