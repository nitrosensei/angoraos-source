"""Kişiler deposu (vCard) ve ortak arama: Kişiler uygulaması yazar, Mesajlar/Takvim yalnız okur.

  ~/.local/share/angora/kisiler/yerel/<uid>.vcf                  Bu Bilgisayarda (hesapsız)
  ~/.local/share/angora/kisiler/<hesap>-<özet>/<ad>.vcf + .defter.json   CardDAV adres defterinin yerel kopyası
  ~/.local/share/angora/telefon/<adres>/*.vcf + .telefon.json  NitroDrop'un telefondan aldığı kişiler (salt okunur;
                                                                 Ayarlar → NitroDrop → Telefon → Kişileri Al)

Başka uygulamalar için:  kisi_bul("+90 532 …" ya da "ad@ornek.com") → {"ad", "foto"} | None,  tum_kisiler()."""
import base64
import glob
import hashlib
import json
import os
import re
import threading
import unicodedata
import uuid

VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "kisiler")
TELEFON = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "telefon")
FOTO = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "angora", "kisiler-foto")
YEREL = "yerel"
META = ".defter.json"

TR_SIRA = "AaBbCcÇçDdEeFfGgĞğHhIıİiJjKkLlMmNnOoÖöPpQqRrSsŞşTtUuÜüVvWwXxYyZz"
_SIRA = {ch: i for i, ch in enumerate(TR_SIRA)}


def sirala_anahtari(m):
    """Türkçe alfabe sırası (Ç, Ğ, İ, Ö, Ş, Ü yerinde); bilinmeyen harfler sona."""
    return [(_SIRA.get(ch, 1000 + ord(ch) if ch.isalpha() else 2000 + ord(ch))) // 2 for ch in m]


def kucuk(m):
    return m.replace("I", "ı").replace("İ", "i").lower()


def buyuk_harf(ch):
    return {"i": "İ", "ı": "I"}.get(ch, ch.upper())


def sade(m):
    """Arama için: küçük harf, aksansız (ş→s, ı→i…)."""
    m = kucuk(m).replace("ı", "i")
    return "".join(c for c in unicodedata.normalize("NFKD", m) if not unicodedata.combining(c))


def rakamlar(m):
    return re.sub(r"\D", "", m or "")


# ── Defterler ───────────────────────────────────────────────────
def defter_meta(dizin):
    try:
        with open(os.path.join(dizin, META), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def defter_meta_yaz(dizin, meta):
    os.makedirs(dizin, exist_ok=True)
    g = os.path.join(dizin, META + ".yeni")
    with open(g, "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=1)
    os.replace(g, os.path.join(dizin, META))


def telefon_adi(dizin):
    """NitroDrop'un yazdığı .telefon.json'dan telefonun adı ({ad, adres, zaman})."""
    try:
        with open(os.path.join(dizin, ".telefon.json"), encoding="utf-8") as f:
            return json.load(f).get("ad") or "Telefon"
    except (OSError, ValueError, AttributeError):
        return "Telefon"


def defterler():
    """[{kimlik, dizin, ad, hesap, salt, tur}] — tur: yerel | hesap | telefon. Yerel her zaman vardır."""
    l = [{"kimlik": YEREL, "dizin": os.path.join(VERI, YEREL), "ad": "Bu Bilgisayarda", "hesap": "", "salt": False, "tur": "yerel"}]
    for d in sorted(glob.glob(os.path.join(VERI, "*", ""))):
        d = d.rstrip("/\\")
        k = os.path.basename(d)
        if k == YEREL:
            continue
        m = defter_meta(d)
        if not m.get("url"):
            continue
        l.append({"kimlik": k, "dizin": d, "ad": m.get("ad") or "Kişiler", "hesap": m.get("hesap", ""),
                  "salt": bool(m.get("salt_okunur")), "tur": "hesap"})
    for d in sorted(glob.glob(os.path.join(TELEFON, "*", ""))):
        d = d.rstrip("/\\")
        aygit = os.path.basename(d)
        if aygit.endswith((".yeni", ".eski")):     # NitroDrop yazarken kullandığı geçici dizin
            continue
        l.append({"kimlik": "telefon:" + aygit, "dizin": d, "ad": telefon_adi(d), "hesap": "", "salt": True, "tur": "telefon"})
    return l


def defter_dizini(kimlik):
    return next((d["dizin"] for d in defterler() if d["kimlik"] == kimlik), None)


# ── vCard ↔ sözlük ──────────────────────────────────────────────
TUR_TR = {"cell": "cep", "mobile": "cep", "work": "iş", "home": "ev", "main": "ana", "iphone": "iPhone", "fax": "faks",
          "pager": "çağrı", "other": "diğer", "internet": "", "pref": "", "voice": "", "x-mobile": "cep"}
TUR_EN = {"cep": "CELL", "iş": "WORK", "ev": "HOME", "ana": "MAIN", "iPhone": "IPHONE", "faks": "FAX", "diğer": "OTHER"}


def _tur(p):
    turler = []
    for t in getattr(p, "singletonparams", None) or []:     # vCard 2.1: TEL;CELL:…
        turler.append(str(t).strip().lower())
    for t in (p.params.get("TYPE") or []):
        turler += [x.strip().lower() for x in t.split(",")]
    for t in turler:
        if TUR_TR.get(t):
            return TUR_TR[t]
    lab = p.params.get("X-ABLABEL")
    if lab:
        return re.sub(r"^_\$!<(.*)>!\$_$", r"\1", lab[0]).lower()
    return ""


def _metin(v):
    if isinstance(v, (list, tuple)):
        return " ".join(str(x) for x in v if x)
    return str(v or "")


def oku_kart(veri):
    """vCard metni → vobject bileşenleri listesi."""
    import vobject
    try:
        return list(vobject.readComponents(veri, ignoreUnreadable=True))
    except Exception:
        # Bozuk satırlar: kartları tek tek dene
        sonuc = []
        for parca in re.findall(r"BEGIN:VCARD.*?END:VCARD", veri, re.S | re.I):
            try:
                sonuc += list(vobject.readComponents(parca, ignoreUnreadable=True))
            except Exception:
                continue
        return sonuc


def _foto(kart):
    """PHOTO alanı → önbellekteki dosya yolu (gömülü veri) ya da http adresi."""
    p = getattr(kart, "photo", None)
    if p is None:
        return ""
    v = p.value
    if isinstance(v, bytes) and v:
        veri = v
    elif isinstance(v, str) and v.startswith("data:"):
        try:
            veri = base64.b64decode(v.split(",", 1)[1])
        except (ValueError, IndexError):
            return ""
    elif isinstance(v, str) and len(v) > 200:
        try:
            veri = base64.b64decode(v)
        except ValueError:
            return ""
    else:
        return ""
    ozet = hashlib.sha1(veri).hexdigest()[:20]
    yol = os.path.join(FOTO, ozet + ".png")
    if not os.path.exists(yol):
        os.makedirs(FOTO, exist_ok=True)
        if not _yuvarlak_kaydet(veri, yol):
            return ""
    return yol


def _yuvarlak_kaydet(veri, yol, boyut=256):
    """Fotoğrafı ortadan kare kırpıp yuvarlak (saydam köşeli) PNG olarak önbelleğe yazar. Gölgelendirici gerektirmez:
    yazılım çiziciyle çalışan sistemlerde ve Mesajlar gibi başka uygulamalarda da aynı yuvarlak resim kullanılır."""
    try:
        from PySide6.QtCore import Qt, QRectF
        from PySide6.QtGui import QImage, QPainter, QPainterPath
    except ImportError:
        return False
    g = QImage.fromData(veri)
    if g.isNull():
        return False
    k = min(g.width(), g.height())
    g = g.copy((g.width() - k) // 2, (g.height() - k) // 2, k, k).scaled(boyut, boyut, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
    s = QImage(boyut, boyut, QImage.Format_ARGB32_Premultiplied)
    s.fill(0)
    p = QPainter(s)
    p.setRenderHint(QPainter.Antialiasing)
    p.setRenderHint(QPainter.SmoothPixmapTransform)
    yolu = QPainterPath()
    yolu.addEllipse(QRectF(0, 0, boyut, boyut))
    p.setClipPath(yolu)
    p.drawImage(0, 0, g)
    p.end()
    g = yol + ".yeni.png"
    if not s.save(g, "PNG"):
        return False
    os.replace(g, yol)
    return True


def kart_sozluk(kart, defter="", dosya=""):
    ad = getattr(kart, "n", None)
    n = ad.value if ad is not None else None
    soyad = _metin(n.family) if n else ""
    adi = _metin(n.given) if n else ""
    ikinci = _metin(n.additional) if n else ""
    onek = _metin(n.prefix) if n else ""
    sonek = _metin(n.suffix) if n else ""
    fn = _metin(kart.fn.value) if hasattr(kart, "fn") else ""
    org = getattr(kart, "org", None)
    sirket = _metin(org.value[0] if isinstance(org.value, list) and org.value else org.value) if org is not None else ""
    bolum = _metin(org.value[1]) if org is not None and isinstance(org.value, list) and len(org.value) > 1 else ""
    unvan = _metin(kart.title.value) if hasattr(kart, "title") else ""
    takma = _metin(kart.nickname.value) if hasattr(kart, "nickname") else ""
    telefonlar = [{"tur": _tur(p), "deger": _metin(p.value)} for p in kart.contents.get("tel", []) if _metin(p.value).strip()]
    epostalar = [{"tur": _tur(p), "deger": _metin(p.value)} for p in kart.contents.get("email", []) if _metin(p.value).strip()]
    adresler = []
    for p in kart.contents.get("adr", []):
        a = p.value
        adresler.append({"tur": _tur(p), "sokak": _metin(a.street), "sehir": _metin(a.city), "bolge": _metin(a.region),
                         "posta": _metin(a.code), "ulke": _metin(a.country)})
    webler = [_metin(p.value) for p in kart.contents.get("url", []) if _metin(p.value).strip()]
    dogum = ""
    if hasattr(kart, "bday"):
        b = _metin(kart.bday.value).strip()
        m = re.match(r"^(\d{4}|--)-?(\d{2})-?(\d{2})", b)
        if m:
            dogum = ("" if m.group(1) == "--" else m.group(1)) + "-" + m.group(2) + "-" + m.group(3)
    not_ = _metin(kart.note.value) if hasattr(kart, "note") else ""
    gorunen = (" ".join(x for x in (onek, adi, ikinci, soyad, sonek) if x).strip() or fn.strip() or sirket
               or (epostalar[0]["deger"] if epostalar else "") or (telefonlar[0]["deger"] if telefonlar else ""))
    sirket_mi = False
    if hasattr(kart, "x_abshowas"):
        sirket_mi = _metin(kart.x_abshowas.value).upper() == "COMPANY"
    if sirket_mi and sirket:
        gorunen = sirket
    sira = (adi or soyad or gorunen) if not sirket_mi else sirket   # Türkçede alışılan: ada göre
    ilk = sira.strip()[:1]
    harf = buyuk_harf(ilk) if ilk.isalpha() else "#"
    bas = "".join(buyuk_harf(x[0]) for x in (adi, soyad) if x)[:2] or "".join(buyuk_harf(w[0]) for w in gorunen.split()[:2] if w)
    return {"kimlik": defter + "/" + dosya if defter else dosya, "defter": defter, "dosya": dosya,
            "uid": _metin(kart.uid.value) if hasattr(kart, "uid") else "", "ad": gorunen or "Adsız", "adi": adi, "soyad": soyad,
            "ikinci": ikinci, "onek": onek, "sonek": sonek, "takma": takma, "sirket": sirket, "bolum": bolum, "unvan": unvan,
            "sirketMi": sirket_mi, "telefonlar": telefonlar, "epostalar": epostalar, "adresler": adresler, "webler": webler,
            "dogum": dogum, "not": not_, "foto": _foto(kart), "harf": harf, "basHarf": bas, "sira": sira}


def _kartlar_dizinde(dizin):
    for y in sorted(glob.glob(os.path.join(dizin, "*.vcf"))):
        try:
            with open(y, encoding="utf-8", errors="replace") as f:
                metin = f.read()
        except OSError:
            continue
        for i, k in enumerate(oku_kart(metin)):
            yield os.path.basename(y) + (f"#{i}" if i else ""), k


def defter_kisileri(defter):
    d = next((x for x in defterler() if x["kimlik"] == defter), None)
    if not d:
        return []
    l = []
    for dosya, k in _kartlar_dizinde(d["dizin"]):
        try:
            s = kart_sozluk(k, defter, dosya)
        except Exception:
            continue
        s["salt"] = d["salt"]
        l.append(s)
    return l


def tum_kisiler():
    l = []
    for d in defterler():
        l += defter_kisileri(d["kimlik"])
    return l


def kart_dosyasi(kimlik):
    """kimlik 'defter/dosya[#i]' → (defter, dosya yolu, sıra)"""
    defter, _, dosya = kimlik.partition("/")
    dosya, _, sira = dosya.partition("#")
    dizin = defter_dizini(defter)
    if not dizin or not dosya or "/" in dosya or "\\" in dosya or dosya.startswith("."):
        return None, None, 0
    return defter, os.path.join(dizin, dosya), int(sira or 0)


def kart_oku(kimlik):
    _d, yol, sira = kart_dosyasi(kimlik)
    if not yol:
        return None
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            kartlar = oku_kart(f.read())
    except OSError:
        return None
    return kartlar[sira] if sira < len(kartlar) else None


# ── Sözlük → vCard 3.0 ──────────────────────────────────────────
YONETILEN = ("n", "fn", "org", "title", "nickname", "tel", "email", "adr", "url", "bday", "note", "photo", "x-abshowas",
             "version", "prodid", "rev")


def sozluk_kart(v, eski=None, foto_baytlari=None, foto_kaldir=False):
    """Düzenlenen alanları yazar; bilinmeyen alanları (X-…, IMPP, RELATED…) eski karttan korur."""
    import vobject
    import datetime
    k = vobject.vCard()
    if eski is not None:
        for ad, liste in eski.contents.items():
            if ad.lower() in YONETILEN:
                continue
            for p in liste:
                k.add(p)
    k.add("version").value = "3.0"
    k.add("prodid").value = "-//AngoraOS//Kişiler//TR"
    if not hasattr(k, "uid"):
        k.add("uid").value = str(uuid.uuid4()).upper()
    k.add("n").value = vobject.vcard.Name(family=v.get("soyad", ""), given=v.get("adi", ""), additional=v.get("ikinci", ""),
                                         prefix=v.get("onek", ""), suffix=v.get("sonek", ""))
    fn = " ".join(x for x in (v.get("onek"), v.get("adi"), v.get("ikinci"), v.get("soyad"), v.get("sonek")) if x).strip()
    k.add("fn").value = fn or v.get("sirket", "") or ""
    if v.get("sirket") or v.get("bolum"):
        k.add("org").value = [v.get("sirket", "")] + ([v["bolum"]] if v.get("bolum") else [])
    if v.get("sirketMi"):
        k.add("x-abshowas").value = "COMPANY"
    for alan, ad in (("unvan", "title"), ("takma", "nickname"), ("not", "note")):
        if v.get(alan):
            k.add(ad).value = v[alan]
    for t in v.get("telefonlar") or []:
        if str(t.get("deger", "")).strip():
            p = k.add("tel")
            p.value = t["deger"].strip()
            p.type_param = TUR_EN.get(t.get("tur"), "VOICE")
    for e in v.get("epostalar") or []:
        if str(e.get("deger", "")).strip():
            p = k.add("email")
            p.value = e["deger"].strip()
            p.type_param = "INTERNET" if not TUR_EN.get(e.get("tur")) else TUR_EN[e["tur"]]
    for a in v.get("adresler") or []:
        if any(str(a.get(x, "")).strip() for x in ("sokak", "sehir", "bolge", "posta", "ulke")):
            p = k.add("adr")
            p.value = vobject.vcard.Address(street=a.get("sokak", ""), city=a.get("sehir", ""), region=a.get("bolge", ""),
                                            code=a.get("posta", ""), country=a.get("ulke", ""))
            p.type_param = TUR_EN.get(a.get("tur"), "HOME")
    for w in v.get("webler") or []:
        if str(w).strip():
            k.add("url").value = str(w).strip()
    if v.get("dogum"):
        k.add("bday").value = v["dogum"] if not v["dogum"].startswith("-") else "-" + v["dogum"]
    if foto_baytlari:
        p = k.add("photo")
        p.value = foto_baytlari
        p.encoding_param = "b"
        p.type_param = "JPEG"
    elif eski is not None and not foto_kaldir and hasattr(eski, "photo"):
        k.add(eski.photo)
    k.add("rev").value = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return k


def guvenli_dosya_adi(uid):
    ad = re.sub(r"[^A-Za-z0-9._-]", "_", uid or "")[:80].strip("._")
    return (ad or uuid.uuid4().hex) + ".vcf"


# ── Hızlı arama (Mesajlar, Takvim) ──────────────────────────────
_dizin = {"imza": None, "tel": {}, "eposta": {}}
_kilit = threading.Lock()


def _imza():
    yollar = [d["dizin"] for d in defterler()]
    im = []
    for y in yollar:
        try:
            im.append((y, os.stat(y).st_mtime_ns))
        except OSError:
            pass
    return tuple(im)


def _dizin_kur():
    im = _imza()
    if _dizin["imza"] == im:
        return
    tel, ep = {}, {}
    for k in tum_kisiler():
        bilgi = {"ad": k["ad"], "foto": k["foto"], "kimlik": k["kimlik"]}
        for t in k["telefonlar"]:
            r = rakamlar(t["deger"])
            if len(r) >= 7:
                tel.setdefault(r[-10:], bilgi)
        for e in k["epostalar"]:
            ep.setdefault(e["deger"].strip().lower(), bilgi)
    _dizin.update(imza=im, tel=tel, eposta=ep)


def kisi_bul(numara_ya_da_adres):
    """Telefon numarası (son 10 rakam eşleşir: +90 532… = 0532…) ya da e-posta → {"ad", "foto", "kimlik"} | None."""
    m = (numara_ya_da_adres or "").strip()
    if not m:
        return None
    with _kilit:
        _dizin_kur()
        if "@" in m and not m.startswith("@"):
            return _dizin["eposta"].get(m.lower())
        r = rakamlar(m)
        return _dizin["tel"].get(r[-10:]) if len(r) >= 7 else None


ad_bul = kisi_bul
