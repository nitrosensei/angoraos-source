"""YouTube Music kitaplığını okuyan küçük istemci (Qt'siz).

music.youtube.com web oynatıcısının kendi kullandığı iç uçlar (youtubei/v1) çağrılır; ytmusicapi (MIT) projesinin
belgelediği yöntemle aynıdır ama kod buraya ayrıca yazıldı, kütüphane gömülmedi. Kimlik doğrulama, kullanıcının
uygulama içindeki web görünümünde yaptığı normal girişin çerezleriyle olur: SAPISIDHASH başlığı
SHA1("<zaman> <SAPISID> https://music.youtube.com") ile üretilir. Çerezler bu modülde saklanmaz; MuzikArka web
profilinin çerez deposundan her istekte verir.

Yanıtlar derin iç içe JSON'dur ve YouTube biçimi zaman zaman değiştirir; bu yüzden ayrıştırma belirli yollara değil,
"musicTwoRowItemRenderer" gibi oluşturucu adlarını ağaç içinde aramaya dayanır."""
import hashlib
import json
import re
import time
import urllib.error
import urllib.request

KOK = "https://music.youtube.com"
UC = KOK + "/youtubei/v1/"
TARAYICI = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) "
            "Chrome/126.0.0.0 Safari/537.36")


def _sapisid(cerezler):
    return cerezler.get("SAPISID") or cerezler.get("__Secure-3PAPISID") or ""


def oturum_var(cerezler):
    return bool(_sapisid(cerezler))


def _istek(yol, govde, cerezler, zaman=20):
    from .muzik_servisler import ServisHatasi
    sapisid = _sapisid(cerezler)
    if not sapisid:
        raise ServisHatasi("Giriş yapılmamış", 401)
    t = str(int(time.time()))
    ozet = hashlib.sha1(f"{t} {sapisid} {KOK}".encode()).hexdigest()
    veri = {"context": {"client": {"clientName": "WEB_REMIX",
                                   "clientVersion": "1." + time.strftime("%Y%m%d", time.gmtime()) + ".01.00",
                                   "hl": "tr", "gl": "TR"}, "user": {}}}
    veri.update(govde)
    b = {"Content-Type": "application/json", "User-Agent": TARAYICI, "Origin": KOK, "X-Origin": KOK,
         "Referer": KOK + "/", "X-Goog-AuthUser": "0", "Authorization": f"SAPISIDHASH {t}_{ozet}",
         "Cookie": "; ".join(f"{k}={v}" for k, v in cerezler.items())}
    r = urllib.request.Request(UC + yol + "?prettyPrint=false", data=json.dumps(veri).encode(), headers=b, method="POST")
    try:
        with urllib.request.urlopen(r, timeout=zaman) as y:
            return json.loads(y.read().decode() or "{}")
    except urllib.error.HTTPError as e:
        raise ServisHatasi("YouTube Music yanıt vermedi", e.code)
    except (urllib.error.URLError, OSError, ValueError) as e:
        raise ServisHatasi("Sunucuya ulaşılamadı", 0) from e


# ── Ağaç içinde arama ────────────────────────────────────────────
def _hepsi(o, anahtar):
    if isinstance(o, dict):
        for k, v in o.items():
            if k == anahtar:
                yield v
            yield from _hepsi(v, anahtar)
    elif isinstance(o, list):
        for x in o:
            yield from _hepsi(x, anahtar)


def _ilk(o, anahtar, varsayilan=None):
    return next(_hepsi(o, anahtar), varsayilan)


def _yazi(o):
    if not isinstance(o, dict):
        return ""
    if "simpleText" in o:
        return o["simpleText"]
    return "".join(r.get("text", "") for r in o.get("runs", []))


def _resim(o):
    t = _ilk(o, "thumbnails") or []
    return t[-1].get("url", "") if t else ""


def _sayi(metin):
    """"1.234 şarkı", "1,234 songs", "12 parça" → 1234. Sayı yoksa -1."""
    m = re.search(r"(\d[\d.,  ]*)\s*(şarkı|parça|song|track|video)", metin or "", re.I)
    if not m:
        return -1
    return int(re.sub(r"\D", "", m.group(1)) or 0)


def _kimlik(o):
    uc = _ilk(o, "browseEndpoint") or {}
    return uc.get("browseId", "")


def _iki_satirli(yanit):
    """Izgara öğeleri (çalma listeleri, albümler)."""
    l = []
    for x in _hepsi(yanit, "musicTwoRowItemRenderer"):
        k = _kimlik(x.get("title", {})) or _kimlik(x.get("navigationEndpoint", {}))
        if not k:                                    # "Yeni çalma listesi" gibi düğmeler
            continue
        alt = _yazi(x.get("subtitle", {}))
        l.append({"ad": _yazi(x.get("title", {})), "altyazi": alt, "sayi": _sayi(alt), "resim": _resim(x.get("thumbnailRenderer", {})),
                  "kimlik": k, "uri": "", "url": KOK + ("/playlist?list=" + k[2:] if k.startswith("VL") else "/browse/" + k)})
    return l


def _liste_satirlari(yanit):
    """Liste öğeleri (sanatçılar)."""
    l = []
    for x in _hepsi(yanit, "musicResponsiveListItemRenderer"):
        sutun = [_yazi(_ilk(c, "text") or {}) for c in x.get("flexColumns", [])]
        k = _kimlik(x.get("navigationEndpoint", {}))
        if not sutun or not sutun[0]:
            continue
        l.append({"ad": sutun[0], "altyazi": " · ".join(sutun[1:]), "resim": _resim(x.get("thumbnail", {})), "kimlik": k,
                  "uri": "", "url": KOK + "/channel/" + k if k else ""})
    return l


def _gozat(kimlik, cerezler):
    return _istek("browse", {"browseId": kimlik}, cerezler)


def kitaplik_ozeti(cerezler):
    """Hesap, beğenilen müzik sayısı, çalma listeleri, albümler ve sanatçılar (servis sayfasının sözlüğü)."""
    from .muzik_servisler import ServisHatasi
    hesap = {}
    try:
        h = _ilk(_istek("account/account_menu", {}, cerezler), "activeAccountHeaderRenderer") or {}
        hesap = {"ad": _yazi(h.get("accountName", {})), "resim": _resim(h.get("accountPhoto", {})),
                 "ayrinti": _yazi(h.get("channelHandle", {})) or "Google hesabı"}
    except ServisHatasi as e:
        if e.kod in (401, 403):
            raise
    listeler = [x for x in _iki_satirli(_gozat("FEmusic_liked_playlists", cerezler)) if x["kimlik"] != "VLLM"]
    albumler = _iki_satirli(_gozat("FEmusic_liked_albums", cerezler))
    for a in albumler:
        a["sanatci"] = a["altyazi"].split(" • ")[-1] if " • " in a["altyazi"] else a["altyazi"]
    sanatcilar = _liste_satirlari(_gozat("FEmusic_library_corpus_track_artists", cerezler))
    begeni = -1
    try:
        lm = _gozat("VLLM", cerezler)
        for anahtar in ("musicResponsiveHeaderRenderer", "musicDetailHeaderRenderer", "musicEditablePlaylistDetailHeaderRenderer"):
            bas = _ilk(lm, anahtar)
            if bas:
                begeni = max(_sayi(_yazi(bas.get("secondSubtitle", {}))), _sayi(_yazi(bas.get("subtitle", {}))))
                if begeni >= 0:
                    break
    except ServisHatasi:
        pass
    sayilar = [{"ad": "Çalma Listeleri", "deger": len(listeler)}, {"ad": "Albümler", "deger": len(albumler)},
               {"ad": "Sanatçılar", "deger": len(sanatcilar)}]
    ozel = {}
    if begeni >= 0:
        sayilar.insert(0, {"ad": "Beğenilen Müzikler", "deger": begeni})
        ozel = {"ad": "Beğenilen Müzikler", "sayi": begeni, "uri": "", "url": KOK + "/playlist?list=LM"}
    return {"hesap": hesap, "sayilar": sayilar, "ozelListe": ozel, "listeler": listeler, "albumler": albumler,
            "sanatcilar": sanatcilar}
