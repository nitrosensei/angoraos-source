"""Nextcloud notları: Nextcloud Notlar uygulamasının API'si (/index.php/apps/notes/api/v1), o uygulama kurulu
değilse doğrudan WebDAV ile "Notes/" klasöründeki Markdown dosyaları. İki yolda da notlar Markdown'dır; kategori
(alt klasör) = Angora klasörü. Resimler Nextcloud Notlar'ın kuralıyla notun yanındaki ".attachments.<id>/"
klasöründe durur (Nextcloud'un web ve mobil Notlar uygulamaları da aynı yeri okur).
Ağ işlemleri engelleyicidir: arka planda çağrılır."""
import os
import re
import time
import urllib.parse

import requests

from . import notlar_depo as depo

AJAN = "AngoraOS/1.0 (Notlar)"
KOK_KATEGORI = "/"          # kategorisiz notlar (Nextcloud'da kök)


class NcHata(Exception):
    pass


class Istemci:
    def __init__(self, sunucu, kullanici, parola):
        self.taban = sunucu.rstrip("/")
        self.s = requests.Session()
        self.s.auth = (kullanici, parola)
        self.s.headers.update({"User-Agent": AJAN, "OCS-APIRequest": "true", "Accept": "application/json"})
        self.api = self.taban + "/index.php/apps/notes/api/v1"
        self.kullanici_kimligi = kullanici
        self.not_yolu = "Notes"
        self.uzanti = ".md"

    def istek(self, yontem, url, **ek):
        try:
            r = self.s.request(yontem, url, timeout=40, **ek)
        except requests.RequestException as e:
            raise NcHata("Nextcloud'a bağlanılamadı.") from e
        if r.status_code == 401:
            raise NcHata("Nextcloud parolası kabul edilmedi. Hesabı yeniden ekleyin.")
        return r

    def hazirla(self):
        """API var mı? Notların klasörü ve WebDAV kullanıcı kimliği."""
        r = self.istek("PROPFIND", self.taban + "/remote.php/dav/", headers={"Depth": "0", "Content-Type": "application/xml"},
                       data='<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>')
        m = re.search(r"principals/users/([^/<]+)/", r.text)
        if m:
            self.kullanici_kimligi = urllib.parse.unquote(m.group(1))
        r = self.istek("GET", self.api + "/settings")
        if r.status_code == 200:
            j = r.json()
            self.not_yolu = (j.get("notesPath") or "Notes").strip("/")
            self.uzanti = j.get("fileSuffix") or ".md"
            return True
        return False

    def dav(self, *parcalar):
        yol = "/".join(urllib.parse.quote(p.strip("/")) for p in (self.not_yolu,) + parcalar if p and p.strip("/"))
        return f"{self.taban}/remote.php/dav/files/{urllib.parse.quote(self.kullanici_kimligi)}/{yol}"

    # ── Notlar API'si ──
    def notlar(self):
        r = self.istek("GET", self.api + "/notes")
        if r.status_code != 200:
            raise NcHata(f"Notlar alınamadı ({r.status_code}).")
        return r.json()

    def olustur(self, baslik, icerik, kategori, sabit):
        r = self.istek("POST", self.api + "/notes", json={"title": baslik, "content": icerik, "category": kategori,
                                                          "favorite": sabit})
        if r.status_code not in (200, 201):
            raise NcHata(f"Not oluşturulamadı ({r.status_code}).")
        return r.json()

    def guncelle(self, nid, etag, baslik, icerik, kategori, sabit):
        r = self.istek("PUT", f"{self.api}/notes/{nid}", headers={"If-Match": '"' + etag + '"'} if etag else {},
                       json={"title": baslik, "content": icerik, "category": kategori, "favorite": sabit})
        if r.status_code == 412:
            return None
        if r.status_code == 404:
            return False
        if r.status_code != 200:
            raise NcHata(f"Not güncellenemedi ({r.status_code}).")
        return r.json()

    def sil(self, nid):
        r = self.istek("DELETE", f"{self.api}/notes/{nid}")
        if r.status_code not in (200, 204, 404):
            raise NcHata(f"Not silinemedi ({r.status_code}).")

    # ── Ekler (WebDAV) ──
    def ek_indir(self, kategori, goreli, hedef):
        r = self.istek("GET", self.dav(kategori, goreli))
        if r.status_code == 200:
            os.makedirs(os.path.dirname(hedef), exist_ok=True)
            with open(hedef, "wb") as f:
                f.write(r.content)
            return True
        return False

    def ek_yukle(self, kategori, nid, yerel):
        dizin = f".attachments.{nid}"
        self.istek("MKCOL", self.dav(kategori, dizin))
        with open(yerel, "rb") as f:
            r = self.istek("PUT", self.dav(kategori, dizin, os.path.basename(yerel)), data=f.read())
        if r.status_code not in (200, 201, 204):
            raise NcHata("Resim yüklenemedi.")
        return dizin + "/" + os.path.basename(yerel)

    # ── Yalnız WebDAV (Notlar uygulaması kurulu değil) ──
    def dav_liste(self):
        """{göreli yol: (etag, kategori)} — Notes/ ve bir alt düzey klasörlerdeki .md/.txt dosyaları."""
        sonuc = {}

        def propfind(url):
            r = self.istek("PROPFIND", url, headers={"Depth": "1", "Content-Type": "application/xml"},
                           data='<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:resourcetype/></d:prop></d:propfind>')
            if r.status_code == 404:
                self.istek("MKCOL", url)
                return []
            if r.status_code != 207:
                raise NcHata(f"Notlar klasörü okunamadı ({r.status_code}).")
            l = []
            for y in re.findall(r"<d:response>(.*?)</d:response>", r.text, re.S):
                href = urllib.parse.unquote(re.search(r"<d:href>(.*?)</d:href>", y).group(1))
                et = re.search(r"<d:getetag>(.*?)</d:getetag>", y)
                l.append((href, "<d:collection" in y, (et.group(1) if et else "").replace("&quot;", "").strip('"')))
            return l
        kok = self.dav()
        kok_yol = urllib.parse.unquote(urllib.parse.urlsplit(kok).path).rstrip("/") + "/"
        for href, klasor, et in propfind(kok):
            goreli = href[len(kok_yol):] if href.startswith(kok_yol) else ""
            if not goreli or goreli.startswith("."):
                continue
            if klasor:
                for h2, k2, e2 in propfind(self.dav(goreli)):
                    g2 = h2[len(kok_yol):] if h2.startswith(kok_yol) else ""
                    if not k2 and g2.lower().endswith((".md", ".txt")) and "/." not in g2:
                        sonuc[g2] = (e2, goreli.strip("/"))
            elif goreli.lower().endswith((".md", ".txt")):
                sonuc[goreli] = (et, "")
        return sonuc

    def dav_al(self, goreli):
        r = self.istek("GET", self.dav(goreli))
        if r.status_code != 200:
            raise NcHata("Not indirilemedi.")
        return r.content.decode("utf-8", "replace"), r.headers.get("ETag", "").strip('"')

    def dav_koy(self, goreli, icerik, etag=None):
        b = {"Content-Type": "text/markdown; charset=utf-8"}
        if etag:
            b["If-Match"] = '"' + etag + '"'
        r = self.istek("PUT", self.dav(goreli), data=icerik.encode("utf-8"), headers=b)
        if r.status_code == 412:
            return None
        if r.status_code not in (200, 201, 204):
            raise NcHata("Not yazılamadı.")
        return r.headers.get("ETag", "").strip('"') or "?"

    def dav_sil(self, goreli):
        self.istek("DELETE", self.dav(goreli))


# ── Markdown içindeki resimler ──────────────────────────────────
_RESIM = re.compile(r"!\[([^\]]*)\]\(<?([^)>\s]+)>?\)")


def _resimleri_indir(ist, kategori, md, ek_dizini):
    def degistir(m):
        hedef = m.group(2)
        if re.match(r"^[a-z]+:", hedef):
            return m.group(0)
        yerel = os.path.join(ek_dizini, depo.guvenli_ad(os.path.basename(urllib.parse.unquote(hedef))))
        if os.path.isfile(yerel) or ist.ek_indir(kategori, urllib.parse.unquote(hedef), yerel):
            return f"![{m.group(1)}](file://{yerel.replace(os.sep, '/')})"
        return m.group(0)
    return _RESIM.sub(degistir, md)


def _resimleri_yukle(ist, kategori, nid, md):
    def degistir(m):
        hedef = m.group(2)
        if not hedef.startswith("file://"):
            return m.group(0)
        yerel = urllib.parse.unquote(hedef[7:])
        if not os.path.isfile(yerel):
            return m.group(0)
        return f"![{m.group(1)}]({urllib.parse.quote(ist.ek_yukle(kategori, nid, yerel))})"
    return _RESIM.sub(degistir, md)


# ── Eşitleme ────────────────────────────────────────────────────
def esitle(h, sir, coz_ozet, html_md, md_html):
    """coz_ozet(html) → özet; html_md(html) → Markdown; md_html(md) → HTML."""
    hesap = h["kimlik"]
    sunucu = h.get("sunucu") or ""
    if not sunucu:
        raise NcHata("Nextcloud sunucu adresi bilinmiyor.")
    ist = Istemci(sunucu, sir.get("kullanici", ""), sir.get("parola", ""))
    sayac = {"alinan": 0, "gonderilen": 0}
    api = ist.hazirla()
    if not depo.klasor_bul(hesap, KOK_KATEGORI):
        depo.klasor_ekle("Notlar", hesap, KOK_KATEGORI)
    # Yerelde açılan klasörler: kategori = ad
    k = depo.klasorler()
    for kimlik, v in k.items():
        if v.get("hesap") == hesap and not v.get("uzak"):
            v["uzak"] = v["ad"]
    depo.klasorleri_yaz(k)
    if api:
        _api_esitle(ist, hesap, coz_ozet, html_md, md_html, sayac)
    else:
        _dav_esitle(ist, hesap, coz_ozet, html_md, md_html, sayac)
    return sayac


def _klasor(hesap, kategori):
    uzak = kategori or KOK_KATEGORI
    return depo.klasor_bul(hesap, uzak) or depo.klasor_ekle(kategori.split("/")[-1] if kategori else "Notlar", hesap, uzak)


def _kategori(kl):
    u = depo.klasorler().get(kl, {}).get("uzak", "")
    return "" if u == KOK_KATEGORI else u


def _yerel_tum(hesap):
    kl_ler = {k for k, v in depo.klasorler().items() if v.get("hesap") == hesap}
    return {kimlik: (kl, m) for kl, kimlik, m in depo.notlar() if kl in kl_ler}


def _api_esitle(ist, hesap, coz_ozet, html_md, md_html, sayac):
    uzak = {str(n["id"]): n for n in ist.notlar()}
    yerel = _yerel_tum(hesap)
    nid_yerel = {(m.get("uzak") or {}).get("id"): (kimlik, kl, m) for kimlik, (kl, m) in yerel.items() if (m.get("uzak") or {}).get("id")}
    for kl in [k for k, v in depo.klasorler().items() if v.get("hesap") == hesap]:
        for iz in depo.silinecekler(kl, temizle=True):
            if iz.get("id"):
                ist.sil(iz["id"])
                uzak.pop(str(iz["id"]), None)
    # 1) Sunucudan
    for nid, n in uzak.items():
        es = nid_yerel.get(nid)
        if es and es[2].get("uzak", {}).get("etag") == n.get("etag"):
            kimlik, kl, m = es
            if _kategori(kl) != (n.get("category") or ""):           # başka aygıtta taşındı
                hedef = _klasor(hesap, n.get("category") or "")
                depo.tasi(kl, kimlik, hedef)
                depo.silinecekler(kl, temizle=True)
                m = depo.meta(hedef, kimlik)
                m["uzak"], m["kirli"] = {"id": nid, "etag": n.get("etag")}, False
                depo.meta_yaz(hedef, kimlik, m)
            continue
        kl = _klasor(hesap, n.get("category") or "")
        if es:
            kimlik, eski_kl, m = es
            if m.get("kirli") and not m.get("silinme"):           # çakışma: yereli kopya olarak sakla
                depo.cakisan_kopya(eski_kl, kimlik, coz_ozet)
            if eski_kl != kl:
                depo.tasi(eski_kl, kimlik, kl)
                depo.silinecekler(eski_kl, temizle=True)
        else:
            kimlik = depo.yeni_kimlik()
        md = _resimleri_indir(ist, n.get("category") or "", n.get("content") or "", depo.ek_dizini(kl, kimlik))
        html = md_html(md)
        depo.kaydet(kl, kimlik, html, coz_ozet(html), kirli=False, degisme=n.get("modified") or time.time(),
                    ek_meta={"sabit": bool(n.get("favorite")), "silinme": None, "salt": bool(n.get("readonly")),
                             "uzak": {"id": nid, "etag": n.get("etag")}})
        sayac["alinan"] += 1
    # 2) Sunucuda silinenler
    for nid, (kimlik, kl, m) in nid_yerel.items():
        if nid not in uzak:
            m = depo.meta(kl, kimlik) or m
            if m.get("kirli") and not m.get("silinme"):
                m["uzak"] = {}
            else:
                m["uzak"], m["kirli"] = {}, False
                m["silinme"] = m.get("silinme") or time.time()
            depo.meta_yaz(kl, kimlik, m)
    # 3) Yerel değişiklikler
    for kimlik, (kl, _) in _yerel_tum(hesap).items():
        m = depo.meta(kl, kimlik)
        if not m or not m.get("kirli"):
            continue
        u = m.get("uzak") or {}
        if m.get("silinme"):
            if u.get("id"):
                ist.sil(u["id"])
            m["uzak"], m["kirli"] = {}, False
            depo.meta_yaz(kl, kimlik, m)
            continue
        kategori = _kategori(kl)
        baslik = m.get("baslik") or "Yeni Not"
        md = html_md(depo.icerik(kl, kimlik))
        sonuc = None
        if u.get("id"):
            md2 = _resimleri_yukle(ist, kategori, u["id"], md)
            sonuc = ist.guncelle(u["id"], u.get("etag"), baslik, md2, kategori, bool(m.get("sabit")))
            if sonuc is None:          # 412: sunucuda değişmiş; bir sonraki eşitlemede kopya olarak çözülür
                m["uzak"]["etag"] = ""
                depo.meta_yaz(kl, kimlik, m)
                continue
        if not sonuc:
            yeni = ist.olustur(baslik, re.sub(r"!\[[^\]]*\]\(file://[^)]+\)", "", md), kategori, bool(m.get("sabit")))
            sonuc = yeni
            if "file://" in md:
                md2 = _resimleri_yukle(ist, kategori, yeni["id"], md)
                sonuc = ist.guncelle(yeni["id"], yeni.get("etag"), baslik, md2, kategori, bool(m.get("sabit"))) or yeni
        m = depo.meta(kl, kimlik)
        m["uzak"], m["kirli"] = {"id": str(sonuc["id"]), "etag": sonuc.get("etag")}, False
        depo.meta_yaz(kl, kimlik, m)
        sayac["gonderilen"] += 1


def _dav_esitle(ist, hesap, coz_ozet, html_md, md_html, sayac):
    uzak = ist.dav_liste()
    yerel = _yerel_tum(hesap)
    yol_yerel = {(m.get("uzak") or {}).get("yol"): (kimlik, kl, m) for kimlik, (kl, m) in yerel.items() if (m.get("uzak") or {}).get("yol")}
    for kl in [k for k, v in depo.klasorler().items() if v.get("hesap") == hesap]:
        for iz in depo.silinecekler(kl, temizle=True):
            if iz.get("yol"):
                ist.dav_sil(iz["yol"])
                uzak.pop(iz["yol"], None)
    for yol, (etag, kategori) in uzak.items():
        es = yol_yerel.get(yol)
        if es and (es[2].get("uzak") or {}).get("etag") == etag:
            continue
        kl = _klasor(hesap, kategori)
        if es:
            kimlik = es[0]
            if es[2].get("kirli") and not es[2].get("silinme"):
                depo.cakisan_kopya(es[1], kimlik, coz_ozet)
        else:
            kimlik = depo.yeni_kimlik()
        md, _ = ist.dav_al(yol)
        md = _resimleri_indir(ist, kategori, md, depo.ek_dizini(kl, kimlik))
        baslik = os.path.splitext(os.path.basename(yol))[0]
        if not md.lstrip().startswith("#") and not md.lstrip().lower().startswith(baslik.lower()):
            md = "# " + baslik + "\n\n" + md
        html = md_html(md)
        depo.kaydet(kl, kimlik, html, coz_ozet(html), kirli=False, ek_meta={"silinme": None, "uzak": {"yol": yol, "etag": etag}})
        sayac["alinan"] += 1
    for yol, (kimlik, kl, m) in yol_yerel.items():
        if yol not in uzak:
            m = depo.meta(kl, kimlik) or m
            if m.get("kirli") and not m.get("silinme"):
                m["uzak"] = {}
            else:
                m["uzak"], m["kirli"] = {}, False
                m["silinme"] = m.get("silinme") or time.time()
            depo.meta_yaz(kl, kimlik, m)
    for kimlik, (kl, _) in _yerel_tum(hesap).items():
        m = depo.meta(kl, kimlik)
        if not m or not m.get("kirli"):
            continue
        u = m.get("uzak") or {}
        if m.get("silinme"):
            if u.get("yol"):
                ist.dav_sil(u["yol"])
            m["uzak"], m["kirli"] = {}, False
            depo.meta_yaz(kl, kimlik, m)
            continue
        kategori = _kategori(kl)
        yol = u.get("yol") or "/".join(x for x in (kategori, depo.guvenli_ad(m.get("baslik") or "Not") + ist.uzanti) if x)
        md = html_md(depo.icerik(kl, kimlik))
        md = _resimleri_yukle(ist, kategori, kimlik.lower(), md)
        etag = ist.dav_koy(yol, md, u.get("etag"))
        if etag is None:
            continue
        m = depo.meta(kl, kimlik)
        m["uzak"], m["kirli"] = {"yol": yol, "etag": etag}, False
        depo.meta_yaz(kl, kimlik, m)
        sayac["gonderilen"] += 1
