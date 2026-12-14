"""Firefox'ta kayıtlı parolaları doğrudan okur (logins.json + key4.db, Firefox'un kendi NSS kitaplığıyla).

NSS süreç başına bir kez başlatılabildiği ve çökme ihtimali uygulamayı düşürmemesi gerektiği için ayrı süreçte çalışır:
  python3 -m angora.anahtar_ice firefox <profil-yolu>     (standart girdinin ilk satırı: birincil parola, yoksa boş)
Çıktı tek satır JSON: {"durum": "tamam"|"birincil"|"hata", "ogeler": [...], "ileti": "..."}
"birincil": profilde birincil parola (eski adıyla ana parola) var ve verilen parola boş ya da yanlış."""
import base64
import configparser
import ctypes
import ctypes.util
import json
import os
import sys

KOKLER = ("~/.mozilla/firefox", "~/.config/mozilla/firefox", "~/.var/app/org.mozilla.firefox/.mozilla/firefox",
          "~/.var/app/org.mozilla.firefox/config/mozilla/firefox", "~/snap/firefox/common/.mozilla/firefox")


def profiller():
    """[{ad, yol, varsayilan, sayi}] — yalnız kayıtlı parolası olan profiller."""
    sonuc, gorulen = [], set()
    for kok in KOKLER:
        kok = os.path.expanduser(kok)
        ini = os.path.join(kok, "profiles.ini")
        if not os.path.isfile(ini):
            continue
        c = configparser.RawConfigParser()
        try:
            c.read(ini, encoding="utf-8")
        except (configparser.Error, OSError):
            continue
        kurulum_varsayilan = {c.get(b, "Default", fallback="") for b in c.sections() if b.startswith("Install")}
        for b in c.sections():
            if not b.startswith("Profile"):
                continue
            yol = c.get(b, "Path", fallback="")
            if not yol:
                continue
            tam = os.path.join(kok, yol) if c.get(b, "IsRelative", fallback="1") == "1" else yol
            tam = os.path.realpath(tam)
            if tam in gorulen:
                continue
            gorulen.add(tam)
            try:
                with open(os.path.join(tam, "logins.json"), encoding="utf-8") as f:
                    sayi = sum(1 for g in json.load(f).get("logins", []) if g.get("encryptedPassword"))
            except (OSError, ValueError):
                continue
            if sayi == 0:
                continue
            sonuc.append({"ad": c.get(b, "Name", fallback=yol), "yol": tam, "sayi": sayi,
                          "varsayilan": yol in kurulum_varsayilan or c.get(b, "Default", fallback="0") == "1"})
    sonuc.sort(key=lambda p: (not p["varsayilan"], p["ad"].lower()))
    return sonuc


class _SECItem(ctypes.Structure):
    _fields_ = [("type", ctypes.c_uint), ("data", ctypes.c_void_p), ("len", ctypes.c_uint)]


def _nss():
    adlar = [ctypes.util.find_library("nss3"), "libnss3.so", "/usr/lib/x86_64-linux-gnu/libnss3.so",
             "/usr/lib/firefox-esr/libnss3.so", "/usr/lib/firefox/libnss3.so"]
    for ad in adlar:
        if not ad:
            continue
        try:
            n = ctypes.CDLL(ad)
        except OSError:
            continue
        n.NSS_Init.argtypes = [ctypes.c_char_p]
        n.NSS_Init.restype = ctypes.c_int
        n.PK11_GetInternalKeySlot.restype = ctypes.c_void_p
        n.PK11_NeedLogin.argtypes = [ctypes.c_void_p]
        n.PK11_CheckUserPassword.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        n.PK11_CheckUserPassword.restype = ctypes.c_int
        n.PK11_FreeSlot.argtypes = [ctypes.c_void_p]
        n.PK11SDR_Decrypt.argtypes = [ctypes.POINTER(_SECItem), ctypes.POINTER(_SECItem), ctypes.c_void_p]
        n.PK11SDR_Decrypt.restype = ctypes.c_int
        n.SECITEM_ZfreeItem.argtypes = [ctypes.POINTER(_SECItem), ctypes.c_int]
        return n
    return None


def firefox_oku(profil, birincil=""):
    nss = _nss()
    if nss is None:
        return {"durum": "hata", "ileti": "Firefox'un şifreleme kitaplığı (libnss3) bulunamadı.", "ogeler": []}
    try:
        with open(os.path.join(profil, "logins.json"), encoding="utf-8") as f:
            girisler = json.load(f).get("logins", [])
    except (OSError, ValueError):
        return {"durum": "hata", "ileti": "Firefox'un parola dosyası okunamadı.", "ogeler": []}
    if nss.NSS_Init(b"sql:" + profil.encode()) != 0:
        return {"durum": "hata", "ileti": "Firefox profili açılamadı.", "ogeler": []}
    yuva = nss.PK11_GetInternalKeySlot()
    try:
        if nss.PK11_NeedLogin(yuva) and nss.PK11_CheckUserPassword(yuva, birincil.encode("utf-8")) != 0:
            return {"durum": "birincil", "ileti": "Bu Firefox profili birincil parolayla korunuyor." if not birincil
                    else "Birincil parola yanlış.", "ogeler": []}

        def coz(b64):
            ham = base64.b64decode(b64)
            tampon = ctypes.create_string_buffer(ham, len(ham))
            giris = _SECItem(0, ctypes.cast(tampon, ctypes.c_void_p), len(ham))
            cikis = _SECItem(0, None, 0)
            if nss.PK11SDR_Decrypt(ctypes.byref(giris), ctypes.byref(cikis), None) != 0:
                raise ValueError("çözülemedi")
            try:
                return ctypes.string_at(cikis.data, cikis.len).decode("utf-8", "replace")
            finally:
                nss.SECITEM_ZfreeItem(ctypes.byref(cikis), 0)
        ogeler, hatali = [], 0
        for g in girisler:
            try:
                ogeler.append({"site": g.get("hostname", ""), "kullanici": coz(g["encryptedUsername"]) if g.get("encryptedUsername") else "",
                               "parola": coz(g["encryptedPassword"]),
                               "olusturma": (g.get("timeCreated") or 0) / 1000 or None,
                               "parolaDegisme": (g.get("timePasswordChanged") or 0) / 1000 or None})
            except (ValueError, KeyError):
                hatali += 1
        return {"durum": "tamam", "ogeler": ogeler, "ileti": f"{hatali} kayıt çözülemedi." if hatali else ""}
    finally:
        nss.PK11_FreeSlot(yuva)
        nss.NSS_Shutdown()


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "firefox":
        parola = sys.stdin.readline().rstrip("\n") if not sys.stdin.isatty() else ""
        print(json.dumps(firefox_oku(sys.argv[2], parola), ensure_ascii=False))
    elif len(sys.argv) >= 2 and sys.argv[1] == "profiller":
        print(json.dumps(profiller(), ensure_ascii=False))
    else:
        print(__doc__)
        sys.exit(2)
