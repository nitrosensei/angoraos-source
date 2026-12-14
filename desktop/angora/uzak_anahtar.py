"""Uzak Masaüstü parolaları: yalnızca sistem anahtarlığında (Secret Service: gnome-keyring, KWallet…), asla dosyada.
Önce libsecret'in secret-tool aracı (libsecret-tools), yoksa python3-secretstorage. Parola her zaman stdin'den
verilir, komut satırına yazılmaz. Bu işlevler engelleyebilir (anahtarlık kilit açma istemi): arka planda çağırın."""
import shutil
import subprocess

UYGULAMA = "angora-uzak"


def _secretstorage():
    try:
        import secretstorage
        return secretstorage
    except ImportError:
        return None


def var():
    return bool(shutil.which("secret-tool")) or _secretstorage() is not None


def _calistir(komut, girdi=None, zaman=60):
    try:
        r = subprocess.run(komut, input=girdi, capture_output=True, text=True, timeout=zaman)
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def _ss_kaydet(ozellik, etiket, deger):
    ss = _secretstorage()
    if not ss:
        return False
    try:
        baglanti = ss.dbus_init()
        koleksiyon = ss.get_default_collection(baglanti)
        if koleksiyon.is_locked():
            koleksiyon.unlock()
        koleksiyon.create_item(etiket, ozellik, deger.encode("utf-8"), replace=True)
        return True
    except Exception as e:  # secretstorage birçok D-Bus hatası fırlatabilir
        print("uzak: anahtarlık:", e)
        return False


def _ss_bul(ozellik):
    ss = _secretstorage()
    if not ss:
        return None
    try:
        baglanti = ss.dbus_init()
        for oge in ss.search_items(baglanti, ozellik):
            if oge.is_locked():
                oge.unlock()
            return oge.get_secret().decode("utf-8")
    except Exception as e:
        print("uzak: anahtarlık:", e)
    return None


def _ss_sil(ozellik):
    ss = _secretstorage()
    if not ss:
        return
    try:
        baglanti = ss.dbus_init()
        for oge in ss.search_items(baglanti, ozellik):
            oge.delete()
    except Exception as e:
        print("uzak: anahtarlık:", e)


def ozellik_kaydet(ozellik, etiket, deger):
    """ozellik: {anahtar: değer} öznitelikleri. Başarılıysa True."""
    if shutil.which("secret-tool"):
        komut = ["secret-tool", "store", "--label=" + etiket]
        for k, v in ozellik.items():
            komut += [k, v]
        return _calistir(komut, deger)[0] == 0
    return _ss_kaydet(ozellik, etiket, deger)


def ozellik_bul(ozellik):
    if shutil.which("secret-tool"):
        komut = ["secret-tool", "lookup"]
        for k, v in ozellik.items():
            komut += [k, v]
        kod, cikti = _calistir(komut)
        return cikti if kod == 0 and cikti else None
    return _ss_bul(ozellik)


def ozellik_sil(ozellik):
    if shutil.which("secret-tool"):
        komut = ["secret-tool", "clear"]
        for k, v in ozellik.items():
            komut += [k, v]
        _calistir(komut)
        return
    _ss_sil(ozellik)


# ── Bağlantı parolaları ─────────────────────────────────────────
def _oz(kimlik, tur):
    return {"uygulama": UYGULAMA, "baglanti": kimlik, "tur": tur}


def kaydet(kimlik, tur, deger, etiket):
    return ozellik_kaydet(_oz(kimlik, tur), etiket, deger)


def oku(kimlik, tur="parola"):
    return ozellik_bul(_oz(kimlik, tur))


def sil(kimlik, tur=None):
    for t in ([tur] if tur else ["parola", "gecit"]):
        ozellik_sil(_oz(kimlik, t))


# ── KRDP sunucusu ───────────────────────────────────────────────
# krdpserver kullanıcı parolalarını QtKeychain ile okur (hizmet "KRDP", anahtar = kullanıcı adı). Angora oturumunda
# XDG_CURRENT_DESKTOP=Angora:GNOME olduğundan QtKeychain libsecret arka ucunu seçer; öznitelikleri onun şemasıyla aynı yazarız.
def krdp_kaydet(kullanici, parola):
    return ozellik_kaydet({"user": kullanici, "server": "KRDP", "type": "plaintext"}, "KRDP: " + kullanici, parola)


def krdp_var_mi(kullanici):
    return bool(ozellik_bul({"user": kullanici, "server": "KRDP", "type": "plaintext"}))


def krdp_sil(kullanici):
    ozellik_sil({"user": kullanici, "server": "KRDP", "type": "plaintext"})
