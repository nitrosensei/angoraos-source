"""Başka doğrulama uygulamalarının dışa aktarım dosyalarından iki aşamalı doğrulama kodlarını okur (Qt'siz çekirdek).

Biçim dosya adından değil içerikten tanınır:
  Proton Authenticator JSON (düz ve parola korumalı), Aegis JSON (düz), 2FAS (düz), Bitwarden JSON (düz),
  otpauth:// / steam:// / otpauth-migration:// (Google Authenticator) satırları içeren metin.
Proton'un biçimi: github.com/protonpass/proton-pass-common, proton-authenticator/src/entry/{exporter,password_exporter}.rs
  düz:     {"version": 1, "entries": [{"id", "content": {"uri", "entry_type": "Totp"|"Steam", "name"}, "note"}]}
  parolalı: {"version": 1, "salt", "content"}; AES-256-GCM(nonce(12) + veri), anahtar Argon2id(m=19 MiB, t=2, p=1).

oku() her kaydı döndürür: eklenebilenler "kodlar"da, eklenemeyenler nedeniyle "desteklenmeyen"de; hiçbiri sessizce atlanmaz.
Hata iletilerine ve "desteklenmeyen" kayıtlara gizli anahtar yazılmaz."""
import base64
import ctypes
import ctypes.util
import json
import os
import re
import stat
import urllib.parse

from . import anahtar_kasa as K

EN_BUYUK = 5 * 1024 * 1024
EN_COK = 5000
ALGO = {"SHA1": "SHA1", "SHA256": "SHA256", "SHA512": "SHA512"}


class ParolaGerek(K.KasaHata):
    """Dosya parola korumalı: parola verilmedi ya da yanlış."""


class _Olmaz(Exception):
    """Tek kaydın eklenememe nedeni (kullanıcıya gösterilir)."""


# ── Tek kayıt ───────────────────────────────────────────────────
def _gizli_coz(metin, b64=False):
    s = re.sub(r"[\s-]", "", str(metin or "")).rstrip("=")
    if not s:
        raise _Olmaz("kurulum anahtarı yok")
    try:
        if b64 and s != s.upper() and s != s.lower():       # büyük küçük harf karışıksa Base32 olamaz
            raise ValueError
        ham = base64.b32decode(s.upper() + "=" * (-len(s) % 8))
    except ValueError:
        if not b64:
            raise _Olmaz("kurulum anahtarı bozuk") from None
        try:        # Steam anahtarı bazı uygulamalarda Base64 yazılır
            s = re.sub(r"\s", "", str(metin)).rstrip("=")
            ham = base64.b64decode(s + "=" * (-len(s) % 4), validate=True)
        except ValueError:
            raise _Olmaz("kurulum anahtarı bozuk") from None
    if not ham:
        raise _Olmaz("kurulum anahtarı bozuk")
    return ham


def _duz(s):
    """Tek satırlık görünen metin."""
    s = str(s or "").replace("<", "‹").replace(">", "›")       # arayüzde biçimli metin sanılmasın
    return " ".join("".join(c if c.isprintable() else " " for c in s).split())[:200]


def _etiket(s):
    # pyotp adresi önce bütünüyle çözüp sonra ayırır: bu karakterler etikette kalırsa adres yanlış bölünür
    return " ".join(re.sub(r"[?#&%:;+=/\\]", " ", s).split())


def _sayi(v, varsayilan):
    if v is None or v == "":
        return varsayilan
    try:
        return int(v)
    except (TypeError, ValueError):
        raise _Olmaz("ayarları okunamadı") from None


def kayit(gizli, tur="totp", ad="", veren="", algo=None, hane=None, periyot=None, baslik="", notu="", b64=False):
    """Ortak kayıt: {baslik, kullanici, not, uri, tur, algo, hane, periyot, sir}. Eklenemiyorsa _Olmaz."""
    tur = str(tur or "totp").strip().lower()
    ad, veren, baslik = _duz(ad), _duz(veren), _duz(baslik)
    if tur == "hotp":
        raise _Olmaz("sayaç tabanlı kod (HOTP) desteklenmiyor")
    if tur not in ("totp", "steam"):
        raise _Olmaz("bu kod türü desteklenmiyor")
    ham = _gizli_coz(gizli, b64 or tur == "steam") if not isinstance(gizli, bytes) else gizli
    if not ham:
        raise _Olmaz("kurulum anahtarı yok")
    algo = re.sub(r"[^A-Z0-9]", "", str(algo or "SHA1").upper()).replace("HMAC", "")
    hane, periyot = _sayi(hane, 6), _sayi(periyot, 30)
    if tur == "steam":
        veren, algo, hane, periyot = veren or "Steam", "SHA1", 5, 30
    if algo not in ALGO:
        raise _Olmaz("şifreleme yöntemi desteklenmiyor")
    if tur == "totp" and hane not in (6, 7, 8):
        raise _Olmaz(f"{hane} haneli kod desteklenmiyor")
    if not 1 <= periyot <= 3600:
        raise _Olmaz("yenilenme süresi geçersiz")
    e_ad, e_veren = _etiket(ad), _etiket(veren)
    par = {"secret": base64.b32encode(ham).decode().rstrip("=")}
    if e_veren:
        par["issuer"] = e_veren
    if tur == "steam":
        par["encoder"] = "steam"
    else:
        par.update(algorithm=algo, digits=hane, period=periyot)
    etiket = f"{e_veren}:{e_ad}" if e_veren else (e_ad or "Doğrulama kodu")
    uri = "otpauth://totp/" + urllib.parse.quote(etiket) + "?" + urllib.parse.urlencode(par, quote_via=urllib.parse.quote)
    try:
        K.totp_kod(uri)         # kasaya yalnız gerçekten kod üretebilen kayıt girer
    except Exception:
        raise _Olmaz("kod üretilemedi") from None
    b = baslik or veren or ad or "Doğrulama kodu"
    return {"baslik": b, "kullanici": ad if ad != b else "", "not": str(notu or ""), "uri": uri, "tur": tur,
            "algo": algo, "hane": hane, "periyot": periyot, "sir": ham}


def _uri_kayit(uri, ad="", baslik="", notu="", tur=None):
    """otpauth:// ya da steam:// adresi → kayıt. ad: adreste ad yoksa kullanılacak ad."""
    uri = str(uri or "").strip()
    if uri.lower().startswith("steam://"):
        return kayit(urllib.parse.unquote(uri[8:]).strip("/"), "steam", ad=ad if ad != "Steam" else "", baslik=baslik, notu=notu)
    try:
        u = urllib.parse.urlsplit(uri)
        q = {k.lower(): v for k, v in urllib.parse.parse_qsl(u.query)}
    except ValueError:
        raise _Olmaz("bağlantısı bozuk") from None
    if u.scheme.lower() != "otpauth":
        raise _Olmaz("bağlantısı bozuk")
    etiket = urllib.parse.unquote(u.path.lstrip("/")).strip()
    onek, ayrac, kalan = etiket.partition(":")
    veren = q.get("issuer", "")
    if ayrac and (not veren or onek.strip().casefold() == veren.strip().casefold()):
        veren, etiket = veren or onek.strip(), kalan.strip()
    t = str(tur or u.netloc).lower()
    if t == "totp" and (q.get("encoder", "").lower() == "steam" or (veren.lower() == "steam" and q.get("digits") == "5")):
        t = "steam"
    return kayit(q.get("secret"), t, ad=etiket or (ad if ad != veren else ""), veren=veren, algo=q.get("algorithm"),
                 hane=q.get("digits"), periyot=q.get("period"), baslik=baslik, notu=notu)


# ── Biçimler: her biri (ad, işlev) çiftleri üretir; işlev kaydı kurar ya da _Olmaz fırlatır ──
def _d(v):
    return v if isinstance(v, dict) else {}


def _proton(j):
    for e in j["entries"]:
        c = _d(_d(e).get("content"))
        ad = _duz(c.get("name"))
        tur = str(c.get("entry_type") or "").lower()
        if tur not in ("totp", "steam"):
            yield ad, lambda: kayit(b"x", tur or "bilinmeyen")
            continue
        yield ad, lambda: _uri_kayit(c.get("uri"), ad=ad, notu=_d(e).get("note"), tur="steam" if tur == "steam" else None)


def _aegis(j):
    for e in j["db"]["entries"]:
        e, i = _d(e), _d(_d(e).get("info"))
        veren, ad = _duz(e.get("issuer")), _duz(e.get("name"))
        yield veren or ad, lambda: kayit(i.get("secret"), e.get("type"), ad=ad, veren=veren, algo=i.get("algo"),
                                         hane=i.get("digits"), periyot=i.get("period"), notu=e.get("note"))


def _ikifas(j):
    for e in j["services"]:
        e, o = _d(e), _d(_d(e).get("otp"))
        veren, ad = _duz(o.get("issuer") or e.get("name")), _duz(o.get("account") or o.get("label"))
        yield _duz(e.get("name")) or veren, lambda: kayit(
            e.get("secret"), o.get("tokenType"), ad=ad, veren=veren, algo=o.get("algorithm"), hane=o.get("digits"),
            periyot=o.get("period"), baslik=e.get("name"))


def _bitwarden(j):
    for e in j["items"]:
        e, g = _d(e), _d(_d(e).get("login"))
        t = str(g.get("totp") or "").strip()
        if not t:
            continue            # kodu olmayan parola, kart, not: bu dosyada aranan şey değil
        ad, kul = _duz(e.get("name")), _duz(g.get("username"))
        if "://" in t:
            yield ad, lambda: _uri_kayit(t, ad=kul, baslik=ad)
        else:
            yield ad, lambda: kayit(t, ad=kul, veren=ad)


def _goc(uri):
    """Google Authenticator "Hesapları aktar" bağlantısı (protobuf)."""
    q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(uri).query.replace("+", "%2B")))
    try:
        veri = q.get("data", "")
        kok = K._protobuf(base64.b64decode(veri + "=" * (-len(veri) % 4)))
        hepsi = [K._protobuf(h) for h in kok.get(1, [])]
    except Exception:
        hepsi = []
    if not hepsi:
        def bozuk():
            raise _Olmaz("aktarma bağlantısı bozuk")
        yield "Google Authenticator", bozuk
        return
    for p in hepsi:
        def yazi(n):
            v = p.get(n, [b""])[0]
            return _duz(v.decode("utf-8", "replace")) if isinstance(v, bytes) else ""
        ad, veren = yazi(2), yazi(3)
        if veren and ad.startswith(veren + ":"):
            ad = ad[len(veren) + 1:].strip()
        gizli = p.get(1, [b""])[0]
        yield veren or ad, lambda: kayit(
            gizli if isinstance(gizli, bytes) else b"", {0: "totp", 1: "hotp", 2: "totp"}.get(p.get(6, [2])[0], "?"), ad=ad, veren=veren,
            algo={0: "SHA1", 1: "SHA1", 2: "SHA256", 3: "SHA512"}.get(p.get(4, [1])[0], "MD5"),
            hane=8 if p.get(5, [1])[0] == 2 else 6)


def _metin(satirlar):
    for s in satirlar:
        k = s.lower()
        if k.startswith("otpauth-migration://"):
            yield from _goc(s)
        elif k.startswith(("otpauth://", "steam://")):
            yield "", lambda: _uri_kayit(s)
        else:
            def taninmadi():
                raise _Olmaz("satır tanınmadı")
            yield "", taninmadi


# ── Parola korumalı Proton dışa aktarımı ────────────────────────
class _Param(ctypes.Structure):         # OSSL_PARAM
    _fields_ = [("key", ctypes.c_char_p), ("data_type", ctypes.c_uint), ("data", ctypes.c_void_p),
                ("data_size", ctypes.c_size_t), ("return_size", ctypes.c_size_t)]


def argon2id(parola, tuz, bellek, tur, serit=1, uzunluk=32):
    """OpenSSL 3.2+ (Debian 13: 3.5) içindeki Argon2id; ek paket gerekmez. Yoksa KasaHata."""
    yok = K.KasaHata("Bu bilgisayarda parola korumalı dosya açılamıyor. Dosyayı parolasız dışa aktarıp yeniden deneyin.")
    try:
        s = ctypes.CDLL(ctypes.util.find_library("crypto") or "libcrypto.so.3")
        s.EVP_KDF_fetch.restype = s.EVP_KDF_CTX_new.restype = ctypes.c_void_p
        s.EVP_KDF_fetch.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
        s.EVP_KDF_CTX_new.argtypes = s.EVP_KDF_free.argtypes = s.EVP_KDF_CTX_free.argtypes = [ctypes.c_void_p]
        s.EVP_KDF_free.restype = s.EVP_KDF_CTX_free.restype = None
        s.EVP_KDF_derive.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_void_p]
        s.EVP_KDF_derive.restype = ctypes.c_int
    except (OSError, AttributeError):
        raise yok from None
    kdf = s.EVP_KDF_fetch(None, b"ARGON2ID", None)
    if not kdf:
        raise yok
    baglam = s.EVP_KDF_CTX_new(kdf)
    try:
        tut, alanlar = [], []
        for ad, v in ((b"pass", parola), (b"salt", tuz), (b"iter", tur), (b"memcost", bellek), (b"lanes", serit)):
            if isinstance(v, bytes):
                t = ctypes.create_string_buffer(v, max(1, len(v)))
                alanlar.append(_Param(ad, 5, ctypes.cast(t, ctypes.c_void_p), len(v), 0))      # OCTET_STRING
            else:
                t = ctypes.c_uint32(v)
                alanlar.append(_Param(ad, 2, ctypes.cast(ctypes.pointer(t), ctypes.c_void_p), 4, 0))   # UNSIGNED_INTEGER
            tut.append(t)
        dizi = (_Param * (len(alanlar) + 1))(*alanlar, _Param(None, 0, None, 0, 0))
        cikti = ctypes.create_string_buffer(uzunluk)
        if s.EVP_KDF_derive(baglam, cikti, uzunluk, ctypes.byref(dizi)) != 1:
            raise yok
        return cikti.raw
    finally:
        s.EVP_KDF_CTX_free(baglam)
        s.EVP_KDF_free(kdf)


def _proton_ac(j, parola):
    from cryptography.exceptions import InvalidTag
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    if not parola:
        raise ParolaGerek("Bu dosya parolayla korunuyor. Proton Authenticator'dan dışa aktarırken belirlediğiniz parolayı girin.")
    try:
        tuz, veri = base64.b64decode(j["salt"], validate=True), base64.b64decode(j["content"], validate=True)
        if len(tuz) != 16 or len(veri) < 28:
            raise ValueError
    except (ValueError, TypeError):
        raise K.KasaHata("Dosya bozulmuş ya da eksik.") from None
    anahtar = argon2id(parola.encode("utf-8"), tuz, 19 * 1024, 2)
    try:
        return json.loads(AESGCM(anahtar).decrypt(veri[:12], veri[12:], b"proton.authenticator.export.v1").decode("utf-8"))
    except InvalidTag:
        raise ParolaGerek("Parola yanlış.") from None
    except ValueError:
        raise K.KasaHata("Dosya bozulmuş ya da eksik.") from None


# ── Dosya ───────────────────────────────────────────────────────
def _tani(metin, parola):
    """(biçim adı, kayıt üreteci, dosyada kodlar açık mı duruyor)"""
    if metin[:1] not in "{[":
        satirlar = [s.strip() for s in metin.splitlines() if s.strip() and not s.strip().startswith("#")]
        if not any(re.match(r"(?i)(otpauth(-migration)?|steam)://", s) for s in satirlar):
            raise K.KasaHata("Bu dosyada doğrulama kodu bulunamadı.")
        goc = all(s.lower().startswith("otpauth-migration://") for s in satirlar)
        return "Google Authenticator" if goc else "Doğrulama bağlantıları", _metin(satirlar), True
    try:
        j = json.loads(metin)
    except (ValueError, RecursionError):
        raise K.KasaHata("Dosya bozulmuş ya da eksik.") from None
    j = _d(j)
    sifreli = "Bu {} yedeği şifreli. Uygulamadan şifresiz dışa aktarıp yeniden deneyin."
    if "schemaVersion" in j and (j.get("servicesEncrypted") or isinstance(j.get("services"), list)):
        if j.get("servicesEncrypted"):
            raise K.KasaHata(sifreli.format("2FAS"))
        return "2FAS", _ikifas(j), True
    if "db" in j and "header" in j:
        if isinstance(j["db"], str):
            raise K.KasaHata(sifreli.format("Aegis"))
        if isinstance(_d(j["db"]).get("entries"), list):
            return "Aegis", _aegis(j), True
    if "encrypted" in j and (j["encrypted"] or isinstance(j.get("items"), list)):
        if j["encrypted"]:
            raise K.KasaHata(sifreli.format("Bitwarden"))
        return "Bitwarden", _bitwarden(j), True
    korumali = isinstance(j.get("salt"), str) and isinstance(j.get("content"), str)
    if "version" in j and (korumali or isinstance(j.get("entries"), list)):
        if j["version"] != 1:
            raise K.KasaHata("Bu dosya Proton Authenticator'ın daha yeni bir sürümünden; henüz okunamıyor.")
        if korumali:
            j = _d(_proton_ac(j, parola))
            if j.get("version") != 1 or not isinstance(j.get("entries"), list):
                raise K.KasaHata("Dosya bozulmuş ya da eksik.")
        return "Proton Authenticator", _proton(j), not korumali
    raise K.KasaHata("Bu dosya tanınmadı. Proton Authenticator, Aegis, 2FAS, Bitwarden ya da Google Authenticator'dan "
                     "dışa aktarılmış bir dosya seçin.")


def coz(metin, parola=""):
    """{bicim, acik, kodlar: [kayit], desteklenmeyen: [{baslik, neden}]}"""
    bicim, uretec, acik = _tani(metin.lstrip("\ufeff").strip(), parola)
    kodlar, olmayan = [], []
    try:
        for sira, (ad, kur) in enumerate(uretec, 1):
            if sira > EN_COK:
                raise K.KasaHata(f"Dosyada çok fazla kayıt var (en çok {EN_COK}).")
            try:
                kodlar.append(kur())
            except _Olmaz as e:
                olmayan.append({"baslik": ad or f"{sira}. kayıt", "neden": str(e)})
            except Exception:  # beklenmeyen hatanın iletisinde dosyadan parça olabilir: günlüğe (tani_yakala) çıkmasın
                olmayan.append({"baslik": ad or f"{sira}. kayıt", "neden": "kayıt okunamadı"})
    except K.KasaHata:
        raise
    except Exception:
        raise K.KasaHata("Dosya bozulmuş ya da eksik.") from None
    if not kodlar and not olmayan:
        raise K.KasaHata("Bu dosyada doğrulama kodu yok.")
    return {"bicim": bicim, "acik": acik, "kodlar": kodlar, "desteklenmeyen": olmayan}


def oku(yol, parola=""):
    """Dosyayı okur; coz() sonucuna "kimlik" ekler (silmeden önce aynı dosya mı diye bakmak için)."""
    try:
        with open(os.open(yol, os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0)), "rb") as f:
            d = os.fstat(f.fileno())
            if not stat.S_ISREG(d.st_mode):
                raise K.KasaHata("Bu bir dosya değil.")
            if d.st_size > EN_BUYUK:
                raise K.KasaHata("Dosya çok büyük; doğrulama kodu dosyası gibi görünmüyor.")
            ham = f.read(EN_BUYUK + 1)
    except OSError:
        raise K.KasaHata("Dosya okunamadı.") from None
    if not ham.strip():
        raise K.KasaHata("Dosya boş.")
    try:
        metin = ham.decode("utf-8")
    except UnicodeDecodeError:
        raise K.KasaHata("Bu dosyada doğrulama kodu bulunamadı.") from None
    return dict(coz(metin, parola), kimlik=(d.st_dev, d.st_ino, d.st_size, d.st_mtime_ns))


# Doğrulama uygulamalarının dışa aktarırken verdiği dosya adları (dosyanın içeriği yine oku() ile tanınır)
_ADLAR = re.compile(r"^(proton[ _-]?authenticator.*\.json|aegis[-_].*\.json|2fas[-_].*\.(2fas|json)|.*\.2fas|bitwarden_export.*\.json)", re.I)


def iz(yol):
    """Kullanıcının "şimdi değil" dediği dosyayı tanımak için: yol + değişme zamanı."""
    try:
        return f"{yol}|{os.stat(yol).st_mtime_ns}"
    except OSError:
        return ""


def bul(klasorler, ogeler, atlanan=()):
    """Klasörlerde (alt klasörler hariç) kasada olmayan kod içeren en yeni dışa aktarım dosyası ya da ""."""
    adaylar = []
    for k in klasorler:
        try:
            adaylar += [(e.stat().st_mtime, e.path) for e in os.scandir(k) if _ADLAR.match(e.name) and e.is_file()]
        except OSError:
            continue
    for _, yol in sorted(adaylar, reverse=True)[:10]:
        if iz(yol) in atlanan:
            continue
        try:
            if ayir(oku(yol)["kodlar"], ogeler)[0]:
                return yol
        except ParolaGerek:
            return yol
        except K.KasaHata:
            continue
    return ""


# ── Kasayla karşılaştırma ───────────────────────────────────────
def sirlar(ogeler):
    """Kasadaki (silinmemiş) kodların gizli anahtarları."""
    s = set()
    for o in ogeler:
        if o.get("yok") or o.get("silindi") or not o.get("totp"):
            continue
        try:
            q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(o["totp"]).query))
            s.add(_gizli_coz(q.get("secret")))
        except (_Olmaz, ValueError):
            continue
    return s


def ayir(kodlar, ogeler):
    """(yeni, zaten_var): aynı gizli anahtar kasada ya da dosyada ikinci kez geçiyorsa yeni sayılmaz."""
    gorulen, yeni, var = sirlar(ogeler), [], []
    for k in kodlar:
        (var if k["sir"] in gorulen else yeni).append(k)
        gorulen.add(k["sir"])
    return yeni, var


def ogeye(k):
    return K.yeni_oge(tur="kod", baslik=k["baslik"], kullanici=k["kullanici"], totp=k["uri"], **{"not": k["not"]})
