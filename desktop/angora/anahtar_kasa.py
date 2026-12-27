"""Anahtar Zinciri'nin Qt'siz çekirdeği: şifreli kasa, öğeler, birleştirme, doğrulama kodları, parola üretici,
parola gücü ve CSV içe/dışa aktarma. Birim olarak sınanabilir (anahtar_arka.py bunun üstünde QML köprüsüdür).

Kasa (bu bilgisayar): ~/.local/share/angora/anahtar-zinciri/kasa.akz
  {"bicim": "angora-anahtar-zinciri", "surum": 1, "n": nonce, "v": AES-256-GCM(öğeler JSON)}
  Kasa anahtarı (32 bayt, rastgele) Secret Service'te durur; oturum açılınca gnome-keyring onu açar.
Eşitleme dosyası (kullanıcının bulut hesabında "Angora/Anahtar Zinciri.akz"):
  {"bicim": "angora-anahtar-zinciri-esitleme", "kdf": {scrypt, tuz}, "sarili": Kd'nin şifreli hâli, "n", "v": AES-GCM(Kd, öğeler)}
  Kd rastgele "eşitleme anahtarı"dır; kullanıcının eşitleme parolasından scrypt ile türeyen anahtarla sarılır.
  Bulut sağlayıcısı yalnız şifreli bayt görür (uçtan uca). Yeni aygıtta parola bir kez girilir, Kd anahtarlığa yazılır.
Öğe: {id, tur: parola|kod|not, baslik, site, kullanici, parola, totp (otpauth URI), not, olusturma, degisme,
      parolaDegisme, silindi (0 ya da zaman)}; kalıcı silinen öğe {id, degisme, yok: true} olarak iz bırakır ki
      başka aygıttaki eski kopya geri gelmesin."""
import base64
import csv
import hashlib
import io
import json
import math
import os
import secrets
import string
import time
import urllib.parse
import uuid

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.scrypt import Scrypt

VERI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "anahtar-zinciri")
KASA = os.path.join(VERI, "kasa.akz")
EK = b"angora-anahtar-zinciri-1"
SILINENLER_GUN = 30
IZ_GUN = 400            # kalıcı silme izi bu kadar tutulur (uzun süre çevrimdışı kalan aygıtlar için)
SCRYPT = {"n": 2 ** 16, "r": 8, "p": 1}


class KasaHata(Exception):
    pass


def _b64(b):
    return base64.b64encode(b).decode()


def _b64c(s):
    return base64.b64decode(s)


# ── Şifreleme ───────────────────────────────────────────────────
def yeni_anahtar():
    return AESGCM.generate_key(bit_length=256)


def sifrele(anahtar, veri, ek=EK):
    n = os.urandom(12)
    return {"n": _b64(n), "v": _b64(AESGCM(anahtar).encrypt(n, veri, ek))}


def coz(anahtar, kutu, ek=EK):
    try:
        return AESGCM(anahtar).decrypt(_b64c(kutu["n"]), _b64c(kutu["v"]), ek)
    except Exception as e:
        raise KasaHata("Kasa açılamadı: anahtar uyuşmuyor ya da dosya bozulmuş.") from e


def turet(parola, tuz, n=SCRYPT["n"], r=SCRYPT["r"], p=SCRYPT["p"]):
    return Scrypt(salt=tuz, length=32, n=n, r=r, p=p).derive(parola.encode("utf-8"))


# ── Yerel kasa ──────────────────────────────────────────────────
def kasa_oku(anahtar, yol=KASA):
    """Öğe listesi; kasa yoksa []."""
    try:
        with open(yol, encoding="utf-8") as f:
            j = json.load(f)
    except FileNotFoundError:
        return []
    except (OSError, ValueError) as e:
        raise KasaHata("Kasa dosyası okunamadı.") from e
    if j.get("bicim") != "angora-anahtar-zinciri":
        raise KasaHata("Bu dosya bir Anahtar Zinciri kasası değil.")
    return json.loads(coz(anahtar, j).decode("utf-8")).get("ogeler", [])


def kasa_yaz(anahtar, ogeler, yol=KASA):
    os.makedirs(os.path.dirname(yol), mode=0o700, exist_ok=True)
    kutu = sifrele(anahtar, json.dumps({"ogeler": ogeler}, ensure_ascii=False).encode("utf-8"))
    g = yol + ".yeni"
    with open(g, "w", encoding="utf-8") as f:
        json.dump(dict({"bicim": "angora-anahtar-zinciri", "surum": 1}, **kutu), f)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(g, 0o600)
    os.replace(g, yol)


# ── Eşitleme dosyası ────────────────────────────────────────────
def sar(kd, parola, kdf):
    """Eşitleme anahtarını parolanın türettiği anahtarla sarar (dosyadaki 'sarili' alanı)."""
    sarma = turet(parola, _b64c(kdf["tuz"]), kdf.get("n", SCRYPT["n"]), kdf.get("r", 8), kdf.get("p", 1))
    return sifrele(sarma, kd, b"angora-esitleme-anahtari")


def esitleme_paketi(kd, kdf, sarili, ogeler, aygit=""):
    """kd: eşitleme anahtarı; kdf: {tuz, n, r, p}; sarili: sar() çıktısı (parola değişmedikçe aynı kalır)."""
    return json.dumps(dict({"bicim": "angora-anahtar-zinciri-esitleme", "surum": 1, "kdf": kdf,
                            "sarili": sarili, "aygit": aygit, "zaman": time.time()},
                           **sifrele(kd, json.dumps({"ogeler": ogeler}, ensure_ascii=False).encode("utf-8"))))


def esitleme_ac(metin, parola=None, kd=None):
    """(kd, öğeler, kdf, sarili). parola verilirse kd ondan açılır; kd verilirse doğrudan."""
    try:
        j = json.loads(metin)
    except ValueError as e:
        raise KasaHata("Buluttaki Anahtar Zinciri dosyası bozulmuş.") from e
    if j.get("bicim") != "angora-anahtar-zinciri-esitleme":
        raise KasaHata("Buluttaki dosya bir Anahtar Zinciri eşitleme dosyası değil.")
    kdf = j["kdf"]
    if kd is None:
        sarma = turet(parola, _b64c(kdf["tuz"]), kdf.get("n", SCRYPT["n"]), kdf.get("r", 8), kdf.get("p", 1))
        try:
            kd = coz(sarma, j["sarili"], b"angora-esitleme-anahtari")
        except KasaHata:
            raise KasaHata("Eşitleme parolası yanlış.")
    try:
        ogeler = json.loads(coz(kd, j).decode("utf-8")).get("ogeler", [])
    except KasaHata:
        raise KasaHata("Eşitleme parolası başka bir aygıtta değiştirilmiş. Yeni parolayı girin.")
    return kd, ogeler, kdf, j["sarili"]


def yeni_kdf():
    return dict(SCRYPT, tuz=_b64(os.urandom(16)), ad="scrypt")


# ── Öğeler ──────────────────────────────────────────────────────
def yeni_oge(**alanlar):
    s = time.time()
    o = {"id": uuid.uuid4().hex, "tur": "parola", "baslik": "", "site": "", "kullanici": "", "parola": "", "totp": "",
         "not": "", "olusturma": s, "degisme": s, "parolaDegisme": s, "silindi": 0}
    o.update({k: v for k, v in alanlar.items() if v is not None})
    return o


def birlestir(yerel, uzak):
    """Öğe kimliğine göre birleştirir; daha yeni 'degisme' kazanır. Silme izleri korunur. (sonuç, değişti_mi_yerel, değişti_mi_uzak)"""
    harita = {o["id"]: o for o in yerel}
    yerel_degisti = False
    for o in uzak:
        b = harita.get(o["id"])
        if b is None or o.get("degisme", 0) > b.get("degisme", 0):
            harita[o["id"]] = o
            yerel_degisti = True
    uzak_harita = {o["id"]: o for o in uzak}
    uzak_degisti = any(o["id"] not in uzak_harita or o.get("degisme", 0) > uzak_harita[o["id"]].get("degisme", 0)
                       for o in harita.values())
    return list(harita.values()), yerel_degisti, uzak_degisti


def temizle(ogeler, simdi=None):
    """30 günü dolan silinenleri kalıcı silme izine çevirir; çok eski izleri atar."""
    simdi = simdi or time.time()
    sonuc, degisti = [], False
    for o in ogeler:
        if o.get("yok"):
            if simdi - o.get("degisme", 0) > IZ_GUN * 86400:
                degisti = True
                continue
        elif o.get("silindi") and simdi - o["silindi"] > SILINENLER_GUN * 86400:
            o = iz(o, simdi)
            degisti = True
        sonuc.append(o)
    return sonuc, degisti


def iz(o, simdi=None):
    return {"id": o["id"], "degisme": simdi or time.time(), "yok": True}


def alan_adi(site):
    """https://www.ornek.com/giris → ornek.com (eşleştirme ve gösterim için)."""
    s = (site or "").strip()
    if not s:
        return ""
    if "://" not in s:
        s = "https://" + s
    h = (urllib.parse.urlsplit(s).hostname or "").lower()
    return h[4:] if h.startswith("www.") else h


# ── Doğrulama kodları (RFC 6238) ────────────────────────────────
def totp_coz(metin, ad="", veren=""):
    """otpauth://, otpauth-migration:// (Google Authenticator dışa aktarımı) ya da düz Base32 gizli anahtar →
    [{uri, ad, veren, hane, periyot}]. Anlaşılamazsa []."""
    import pyotp
    m = (metin or "").strip()
    if not m:
        return []
    if m.startswith("otpauth-migration://"):
        return [_totp_bilgi(u) for u in _goc_coz(m)]
    if m.startswith("otpauth://"):
        try:
            o = pyotp.parse_uri(m)
        except Exception:
            return []
        if not isinstance(o, pyotp.TOTP):
            return []           # sayaç tabanlı (HOTP) kodlar desteklenmiyor: listelemiyoruz
        return [_totp_bilgi(m)]
    gizli_ = m.replace(" ", "").replace("-", "").upper()
    try:
        base64.b32decode(gizli_ + "=" * (-len(gizli_) % 8))
    except Exception:
        return []
    if len(gizli_) < 16:
        return []
    return [_totp_bilgi(pyotp.TOTP(gizli_).provisioning_uri(name=ad or "Doğrulama kodu", issuer_name=veren or None))]


def _totp_bilgi(uri):
    import pyotp
    o = pyotp.parse_uri(uri)
    hane = 5 if isinstance(o, pyotp.contrib.Steam) else o.digits      # pyotp Steam nesnesi 10 der, kod 5 karakterdir
    return {"uri": uri, "ad": getattr(o, "name", "") or "", "veren": getattr(o, "issuer", "") or "",
            "hane": hane, "periyot": getattr(o, "interval", 30)}


def totp_kod(uri, simdi=None):
    """{kod, kalan, periyot} — kod 3+3 (ya da 4+4) diye boşluklu gösterilir."""
    import pyotp
    o = pyotp.parse_uri(uri)
    simdi = simdi or time.time()
    periyot = getattr(o, "interval", 30)
    return {"kod": o.at(int(simdi)), "kalan": periyot - (simdi % periyot), "periyot": periyot}


def _varint(b, i):
    s = d = 0
    while True:
        c = b[i]
        i += 1
        s |= (c & 0x7F) << d
        d += 7
        if not c & 0x80:
            return s, i


def _protobuf(b):
    """En basit protobuf okuyucu: {alan: [değer, …]} (varint ve uzunluklu alanlar)."""
    i, alanlar = 0, {}
    while i < len(b):
        anahtar, i = _varint(b, i)
        no, tur = anahtar >> 3, anahtar & 7
        if tur == 0:
            v, i = _varint(b, i)
        elif tur == 2:
            n, i = _varint(b, i)
            v, i = b[i:i + n], i + n
        elif tur == 1:
            v, i = b[i:i + 8], i + 8
        elif tur == 5:
            v, i = b[i:i + 4], i + 4
        else:
            raise ValueError("protobuf")
        alanlar.setdefault(no, []).append(v)
    return alanlar


def _goc_coz(uri):
    """Google Authenticator 'Hesapları aktar' QR'ı: otpauth-migration://offline?data=… → otpauth:// URI'leri."""
    q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(uri).query))
    try:
        veri = base64.b64decode(q.get("data", "") + "==")
        kok = _protobuf(veri)
    except Exception:
        return []
    sonuc = []
    algo = {1: "SHA1", 2: "SHA256", 3: "SHA512"}
    for ham in kok.get(1, []):
        try:
            p = _protobuf(ham)
        except Exception:
            continue
        if (p.get(6, [2])[0]) != 2:          # 1 = HOTP: desteklenmiyor
            continue
        gizli_ = base64.b32encode(p.get(1, [b""])[0]).decode().rstrip("=")
        ad = p.get(2, [b""])[0].decode("utf-8", "replace")
        veren = p.get(3, [b""])[0].decode("utf-8", "replace")
        hane = 8 if p.get(5, [1])[0] == 2 else 6
        etiket = urllib.parse.quote(f"{veren}:{ad}" if veren and not ad.startswith(veren + ":") else ad)
        par = {"secret": gizli_, "digits": hane, "algorithm": algo.get(p.get(4, [1])[0], "SHA1"), "period": 30}
        if veren:
            par["issuer"] = veren
        sonuc.append(f"otpauth://totp/{etiket}?" + urllib.parse.urlencode(par))
    return sonuc


# ── Parola üretici ──────────────────────────────────────────────
_UNSUZ = "bcdfghjkmnprstvyz"
_UNLU = "aeiou"
SIMGELER = "!#$%&*+-=?@_"


def uret(uzunluk=20, rakam=True, simge=True, okunabilir=True):
    """okunabilir: Apple tarzı "hupkoz-1Rebyk-tizvag" (3×6, bir büyük harf, bir rakam; söylenebilir heceler)."""
    if okunabilir:
        gruplar = []
        for _ in range(3):
            g = "".join(secrets.choice(_UNSUZ) if i % 2 == 0 else secrets.choice(_UNLU) for i in range(6))
            gruplar.append(g)
        duz = list("".join(gruplar))
        i = secrets.randbelow(len(duz))
        duz[i] = duz[i].upper()
        j = secrets.choice([k for k in range(len(duz)) if k != i])
        duz[j] = secrets.choice("23456789")
        s = "".join(duz)
        return s[:6] + "-" + s[6:12] + "-" + s[12:]
    uzunluk = max(8, min(128, int(uzunluk)))
    havuz = string.ascii_letters + (string.digits if rakam else "") + (SIMGELER if simge else "")
    while True:
        p = "".join(secrets.choice(havuz) for _ in range(uzunluk))
        if (any(c.islower() for c in p) and any(c.isupper() for c in p) and (not rakam or any(c.isdigit() for c in p))
                and (not simge or any(c in SIMGELER for c in p))):
            return p


# ── Parola gücü ─────────────────────────────────────────────────
_SIRALAR = ("abcdefghijklmnopqrstuvwxyz", "0123456789", "qwertyuiop", "asdfghjkl", "zxcvbnm", "qwertzuiop", "1qaz2wsx")


def guc(p):
    """{"zayif": bool, "neden": str, "bit": tahmini entropi}. Kural tabanlı: uzunluk, karakter çeşitliliği,
    tekrar ve klavye/alfabe dizileri (kısa ya da tahmin edilebilir parolaları yakalar)."""
    if not p:
        return {"zayif": False, "neden": "", "bit": 0}
    havuz = 0
    havuz += 26 if any(c.islower() for c in p) else 0
    havuz += 26 if any(c.isupper() for c in p) else 0
    havuz += 10 if any(c.isdigit() for c in p) else 0
    havuz += 33 if any(not c.isalnum() for c in p) else 0
    bit = len(p) * math.log2(max(havuz, 2))
    k = p.lower()
    # Diziler ve tekrarlar bilgi taşımaz: bunları çıkarıp kalanın entropisini say
    for s in _SIRALAR:
        for ters in (s, s[::-1]):
            for n in range(len(ters), 3, -1):
                for i in range(len(ters) - n + 1):
                    if ters[i:i + n] in k:
                        k = k.replace(ters[i:i + n], ters[i])
    tekrarsiz = []
    for c in k:
        if len(tekrarsiz) < 2 or not (c == tekrarsiz[-1] == tekrarsiz[-2]):
            tekrarsiz.append(c)
    etkin = len(set(k)) if len(set(k)) < 4 else len(tekrarsiz)
    bit = min(bit, etkin * math.log2(max(havuz, 2)))
    if len(p) < 8:
        return {"zayif": True, "neden": "Çok kısa", "bit": bit}
    if len(set(p)) <= 3:
        return {"zayif": True, "neden": "Aynı karakterler tekrarlanıyor", "bit": bit}
    if p.isdigit() and len(p) < 12:
        return {"zayif": True, "neden": "Yalnız rakamlardan oluşuyor", "bit": bit}
    if bit < 40:
        return {"zayif": True, "neden": "Tahmin edilmesi kolay", "bit": bit}
    return {"zayif": False, "neden": "", "bit": bit}


def sha1_onek(p):
    h = hashlib.sha1(p.encode("utf-8")).hexdigest().upper()
    return h[:5], h[5:]


# ── CSV ─────────────────────────────────────────────────────────
_SUTUN = {
    "baslik": ("title", "name", "account", "başlık", "ad"),
    "site": ("url", "login_uri", "website", "web site", "uri", "site", "adres"),
    "kullanici": ("username", "login_username", "user name", "login", "user", "kullanıcı adı", "kullanici", "e-posta", "email"),
    "parola": ("password", "login_password", "pass", "parola", "şifre"),
    "not": ("notes", "note", "extra", "comments", "notlar", "not"),
    "totp": ("otpauth", "login_totp", "totp", "otp", "one-time password"),
    "tur": ("type",),
}


def csv_bicimi(basliklar):
    b = [x.strip().lower() for x in basliklar]
    if "login_password" in b:
        return "Bitwarden"
    if "httprealm" in b or "formactionorigin" in b:
        return "Firefox"
    if "otpauth" in b and "favorite" in b:
        return "1Password"
    if "otpauth" in b and "title" in b:
        return "Apple Parolalar"
    if "group" in b and "title" in b:
        return "KeePassXC"
    if b[:4] == ["name", "url", "username", "password"]:
        return "Chrome ya da Edge"
    return "CSV"


def csv_oku(metin):
    """(biçim adı, [öğe alanları]). Tanınan sütun yoksa KasaHata."""
    if metin.startswith("﻿"):
        metin = metin[1:]
    try:
        lehce = csv.Sniffer().sniff(metin[:4096], delimiters=",;\t")
    except csv.Error:
        lehce = csv.excel
    okuyucu = csv.reader(io.StringIO(metin), lehce)
    try:
        basliklar = next(okuyucu)
    except StopIteration:
        raise KasaHata("Dosya boş.")
    alt = [h.strip().lower() for h in basliklar]
    yer = {}
    for alan, adlar in _SUTUN.items():
        for ad in adlar:
            if ad in alt:
                yer[alan] = alt.index(ad)
                break
    if "parola" not in yer and "totp" not in yer and "not" not in yer:
        raise KasaHata("Bu dosyada parola sütunu bulunamadı.")
    bicim = csv_bicimi(basliklar)
    sonuc = []
    for satir in okuyucu:
        if not any(x.strip() for x in satir):
            continue
        d = {a: (satir[i].strip() if i < len(satir) else "") for a, i in yer.items()}
        tur = (d.pop("tur", "") or "").lower()
        if bicim == "Bitwarden" and tur and tur not in ("login", "note"):
            continue            # kart ve kimlik kayıtları Anahtar Zinciri'nin konusu değil
        if d.get("totp") and not d["totp"].startswith("otpauth://"):
            t = totp_coz(d["totp"], d.get("kullanici", ""), d.get("baslik", "") or alan_adi(d.get("site", "")))
            d["totp"] = t[0]["uri"] if t else ""
        if not d.get("baslik"):
            d["baslik"] = alan_adi(d.get("site", "")) or d.get("kullanici", "")
        if tur == "note" or (not d.get("parola") and not d.get("totp") and d.get("not")):
            d["tur"] = "not"
        elif not d.get("parola") and d.get("totp"):
            d["tur"] = "kod"
        else:
            d["tur"] = "parola"
        if d["tur"] == "parola" and not d.get("parola"):
            continue
        sonuc.append(d)
    return bicim, sonuc


def csv_yaz(ogeler):
    """Apple Parolalar / Chrome'un okuyabildiği sütunlar."""
    f = io.StringIO()
    w = csv.writer(f)
    w.writerow(["Title", "URL", "Username", "Password", "Notes", "OTPAuth"])
    for o in ogeler:
        if o.get("yok") or o.get("silindi"):
            continue
        w.writerow([o.get("baslik", ""), o.get("site", ""), o.get("kullanici", ""), o.get("parola", ""), o.get("not", ""),
                    o.get("totp", "")])
    return f.getvalue()


def ayni_mi(a, b):
    return (alan_adi(a.get("site", "")) == alan_adi(b.get("site", "")) and a.get("kullanici", "") == b.get("kullanici", "")
            and a.get("parola", "") == b.get("parola", "") and a.get("tur", "parola") == b.get("tur", "parola")
            and (a.get("tur") != "not" or a.get("not", "") == b.get("not", "")))
