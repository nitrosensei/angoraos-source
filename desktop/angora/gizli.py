"""Sırların saklandığı yer: Secret Service (gnome-keyring; oturum açılınca kilidi kendiliğinden açılır).

Kişiler/Takvim/Mesajlar hesaplarının parolaları ve belirteçleri, Anahtar Zinciri'nin kasa anahtarı buradadır;
diskteki JSON dosyalarında hiçbir sır durmaz. Her kayıt {"angora": tur, "kimlik": ...} öznitelikleriyle bulunur.
Secret Service yoksa (oturum dışı, anahtarlık kurulu değil) GizliHata yükselir; çağıran dürüstçe söyler.

Giriş anahtarlığı ("login"):
• Kurulu sistemde giriş ekranı (pam_gnome_keyring) onu hesap şifresiyle oluşturur ve açar. Otomatik girişte ya da
  ekran kilidinde açılmamışsa, hesap şifresini doğrulayan uygulama (Anahtar Zinciri) hazirla(parola) ile
  gnome-keyring'in kendi penceresini (İngilizce, teknik) göstermeden açar; anahtarlık hiç yoksa aynı şifreyle kurar.
• Canlı (kurmadan dene) oturumda hesabın şifresi bilinmez: anahtarlık boş şifreyle kurulur ve hep açık durur
  (her şey bellekte; bilgisayar kapanınca silinir). Oturum başında "python3 -m angora.gizli canli" bunu yapar.
• Mobilde (ANGORA_MOBIL=1) giriş ekranı yok, hesap şifresi kullanılmaz: anahtarlığın şifresi kilit ekranı kodudur.
  Kabuk (mobil_arka) doğru kod girilince mobil_ac(kod) ile açar (yoksa kurar); kod değişince mobil_kod_degistir
  şifreyi de değiştirir. Kod yoksa anahtarlık boş şifrelidir ve kabuk açılınca açılır (koruma yalnız kodla gelir).
  Mobilde gnome-keyring'in kendi (masaüstü) penceresi hiç açılmaz; kilitliyse KilitliHata "kilit kodunuzu girin" der."""
import json
import os
import subprocess
import sys
import threading
import time

UYGULAMA = "AngoraOS"
CANLI = os.path.isdir("/run/live/medium")
MOBIL = os.environ.get("ANGORA_MOBIL") == "1"
_SIFRE = "Kilit kodunuzu" if MOBIL else "Hesap şifrenizi"
_kilit = threading.Lock()
_baglanti = None
_OZEL = "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"


class GizliHata(Exception):
    pass


class KilitliHata(GizliHata):
    """Anahtarlık var ama kilitli; açmak için hesap şifresi gerekiyor."""


def _ss():
    try:
        import secretstorage
        return secretstorage
    except ImportError as e:
        raise GizliHata("Parolaları saklamak için gereken sistem bileşeni eksik.") from e


def _bag():
    global _baglanti
    ss = _ss()
    if _baglanti is None:
        _baglanti = ss.dbus_init()
    return _baglanti


def _varsayilan(b):
    """Varsayılan anahtarlık; yoksa None (oluşturmaz, pencere açmaz)."""
    ss = _ss()
    from secretstorage.collection import Collection
    try:
        return Collection(b)
    except ss.exceptions.ItemNotFoundException:
        return None


def _sir(b, parola):
    from secretstorage.util import format_secret, open_session
    return format_secret(open_session(b), (parola or "").encode("utf-8"), "text/plain")


def _ozel(b):
    from secretstorage.util import DBusAddressWrapper
    return DBusAddressWrapper("/org/freedesktop/secrets", _OZEL, b)


def _giris_anahtarligi(b, parola):
    """Varsayılan anahtarlık yokken: varsa 'login'i varsayılan yapar, yoksa bu şifreyle kurar (pencere açmadan).
    pam_gnome_keyring sonraki girişlerde login.keyring dosyasını hesap şifresiyle açar.
    None: kurulamadı (şifre yok). _YenidenBaslat: login var ama gnome-keyring onu D-Bus'ta göstermiyor."""
    ss = _ss()
    from secretstorage.collection import Collection
    from secretstorage.util import DBusAddressWrapper
    hizmet = DBusAddressWrapper("/org/freedesktop/secrets", "org.freedesktop.Secret.Service", b)

    def bul():
        kayip = False
        for yol in hizmet.get_property("Collections"):
            if yol.rsplit("/", 1)[-1].lower() == "login":
                try:
                    return Collection(b, yol), False
                except ss.exceptions.ItemNotFoundException:
                    kayip = True
        return None, kayip

    giris, kayip = bul()
    if giris is None and kayip:
        # gnome-keyring 48: çalışırken pam_gnome_keyring'in (giriş ekranı, ekran kilidi) kurduğu login anahtarlığı
        # listede görünür ama nesnesi D-Bus'a çıkmaz (hizmet yeniden başlayana dek). İkinci bir "login_1" kurmak
        # yerine hizmet yeniden başlatılır; anahtarlık diskten yüklenir ve aynı şifreyle açılır.
        raise _YenidenBaslat()
    if giris is None:
        if parola is None:
            return None
        yol, = _ozel(b).call("CreateWithMasterPassword", "a{sv}(oayays)",
                             {"org.freedesktop.Secret.Collection.Label": ("s", "login")}, _sir(b, parola))
        giris = Collection(b, yol)
        try:
            giris.set_label("Login")
        except Exception:
            pass
    hizmet.call("SetAlias", "so", "default", giris.collection_path)
    return Collection(b)


class _YenidenBaslat(Exception):
    pass


def _hizmeti_yeniden_baslat():
    global _baglanti
    _baglanti = None
    subprocess.run(["systemctl", "--user", "restart", "gnome-keyring-daemon.service"], capture_output=True, timeout=20)
    for _ in range(30):
        try:
            if _ss().check_service_availability(_bag()):
                return
        except Exception:
            _baglanti = None
        time.sleep(0.2)


def _parolayla_ac(b, k, parola):
    try:
        _ozel(b).call("UnlockWithMasterPassword", "o(oayays)", k.collection_path, _sir(b, parola))
    except Exception:
        return False         # şifre anahtarlığınkiyle uyuşmuyor (ör. hesap şifresi root olarak değiştirilmiş)
    return not k.is_locked()


def _koleksiyon(parola=None, sor=True):
    """Açık varsayılan anahtarlık. parola: doğrulanmış hesap şifresi (canlı oturumda "").
    sor=False: gnome-keyring'in kendi penceresi asla açılmaz; gerekiyorsa KilitliHata."""
    global _baglanti
    if parola is None and CANLI:
        parola = ""
    if MOBIL:
        sor = False         # mobilde gnome-keyring'in masaüstü penceresi gösterilmez; kilidi kilit kodu açar
    try:
        b = _bag()
        k = _varsayilan(b)
        if k is None:
            try:
                k = _giris_anahtarligi(b, parola)
            except _YenidenBaslat:
                if parola is None and not sor:     # yeniden başlayınca anahtarlık kilitli gelir; açmak için şifre gerekir
                    raise KilitliHata("Anahtarlık kilitli. " + _SIFRE + " girin.")
                _hizmeti_yeniden_baslat()
                b = _bag()
                k = _varsayilan(b) or _giris_anahtarligi(b, parola)
        if k is None:
            if not sor:
                raise KilitliHata("Anahtarlık henüz oluşturulmamış. " + _SIFRE + " girin.")
            k = _ss().get_default_collection(b)     # gnome-keyring yeni anahtarlık için şifre sorar
        if k.is_locked() and parola is not None:
            _parolayla_ac(b, k, parola)
        if k.is_locked():
            if not sor:
                raise KilitliHata("Anahtarlık kilitli. " + _SIFRE + " girin.")
            k.unlock()          # gnome-keyring kendi parola penceresini açar
            if k.is_locked():
                raise KilitliHata("Anahtarlık kilitli. Kilidi açmadan devam edilemez.")
        return k
    except GizliHata:
        raise
    except Exception as e:      # D-Bus yok, servis yanıt vermiyor…
        _baglanti = None
        raise GizliHata("Parolalarınızın saklandığı güvenli bölüme ulaşılamadı. Biraz sonra yeniden deneyin; "
                        "düzelmezse oturumu kapatıp yeniden açın.") from e


def hazirla(parola=None, sor=False):
    """Anahtarlığı (gerekirse kurup) açar. True: açık. Hata: GizliHata / KilitliHata."""
    with _kilit:
        _koleksiyon(parola, sor)
    return True


# ── Mobil: anahtarlığın şifresi kilit ekranı kodudur ──────────
# gnome-keyring açık bir anahtarlığı yanlış şifreyle "açmayı" da kabul eder; şifreyi yalnız değiştirme sınar.
# Bu yüzden doğrulama, şifreyi kendisiyle değiştirmektir (kod → kod; anahtarlık aynı şifreyle yeniden yazılır).
_mobil_eslendi = False


def _degistir(b, k, eski, yeni):
    try:
        _ozel(b).call("ChangeWithMasterPassword", "o(oayays)(oayays)", k.collection_path, _sir(b, eski), _sir(b, yeni))
        return True
    except Exception:
        return False         # eski şifre anahtarlığınkiyle uyuşmuyor


def _mobil_koleksiyon(parola):
    """Varsayılan anahtarlık; yoksa 'login'i varsayılan yapar ya da bu şifreyle kurar (pencere açmadan)."""
    b = _bag()
    k = _varsayilan(b)
    if k is None:
        try:
            k = _giris_anahtarligi(b, parola)
        except _YenidenBaslat:
            _hizmeti_yeniden_baslat()
            b = _bag()
            k = _varsayilan(b) or _giris_anahtarligi(b, parola)
    return b, k


def mobil_ac(kod):
    """Kabuk: kilit ekranında DOĞRULANMIŞ kodla (kod yoksa "") anahtarlığı açar; yoksa o kodla kurar. Kod sonradan
    ayarlandıysa ve anahtarlık hâlâ boş şifreliyse şifresi koda çevrilir. Hata yükseltmez.
    True: açık ve şifresi bu kod. False: anahtarlık başka (eski) bir kodla korunuyor — kabuk eski kodu sorar
    (mobil_kod_degistir(eski, kod)); asla sessizce kilitli bırakılmaz. None: ulaşılamıyor/kurulamadı."""
    global _baglanti, _mobil_eslendi
    try:
        with _kilit:
            b, k = _mobil_koleksiyon(kod)
            if k is None:
                return None
            if k.is_locked():
                # Boş şifreli anahtarlık diskte şifresiz durur ve HER şifreyle açılır; açan şifre artık onun
                # şifresidir. Kodla açılınca aynı kodla yeniden yazılır: böylece diskte de kodla şifrelenir.
                if _parolayla_ac(b, k, kod):
                    if kod:
                        _degistir(b, k, kod, kod)
                elif kod and _parolayla_ac(b, k, ""):
                    _degistir(b, k, "", kod)
                _mobil_eslendi = not k.is_locked()
                return _mobil_eslendi
            if kod and not _mobil_eslendi:
                # Açık geldi (kabuk yeniden başladı, anahtarlık oturumda açık kaldı): şifresi kod mu, boş mu?
                if not (_degistir(b, k, kod, kod) or _degistir(b, k, "", kod)):
                    return False        # başka (eski) bir kodla korunuyor: yeniden açılışta kilitli kalırdı
                _mobil_eslendi = True
            return True
    except Exception:
        _baglanti = None
        return None


def mobil_dogrula(kod):
    """Anahtar Zinciri (mobil): kod anahtarlığın şifresi mi? True/False. None: anahtarlık yok, kilitli ya da
    ulaşılamıyor — önce tabletin kilidi kodla açılmalı (kilitli şifresiz anahtarlık her kodu kabul ederdi)."""
    global _baglanti
    try:
        with _kilit:
            b = _bag()
            k = _varsayilan(b)
            return None if k is None or k.is_locked() else _degistir(b, k, kod, kod)
    except Exception:
        _baglanti = None
        return None


def mobil_kod_degistir(eski, yeni):
    """Kilit kodu değişti (yeni "" = kod kaldırıldı): anahtarlığın şifresi de değişir. True: değişti."""
    global _baglanti, _mobil_eslendi
    try:
        with _kilit:
            b, k = _mobil_koleksiyon(yeni)            # hiç kurulmamışsa doğrudan yeni kodla kurulur
            if k is None:
                return False
            ok = (_degistir(b, k, eski, yeni) or (bool(eski) and _degistir(b, k, "", yeni))   # henüz koda çevrilmemişti
                  or _degistir(b, k, yeni, yeni))                                             # yeni kurulan
            _mobil_eslendi = ok            # olmadıysa sonraki mobil_ac uyumsuzluğu bulur (eski kod sorulur)
            if ok:
                if k.is_locked():
                    _parolayla_ac(b, k, yeni)
            return ok
    except Exception:
        _baglanti = None
        return False


def mobil_kilitli():
    """Kabuk açılışında: anahtarlık kilitli ya da hiç kurulmamış mı? None: ulaşılamıyor. Kilit açmaz, pencere açmaz."""
    global _baglanti
    try:
        with _kilit:
            b = _bag()
            if not _ss().check_service_availability(b):
                return None
            k = _varsayilan(b)
            return True if k is None else bool(k.is_locked())
    except Exception:
        _baglanti = None
        return None


def _oznitelik(tur, kimlik):
    return {"angora": tur, "kimlik": kimlik, "application": UYGULAMA}


def sakla(tur, kimlik, deger, etiket, sor=True):
    """deger: str ya da JSON'a çevrilebilir nesne."""
    if not isinstance(deger, str):
        deger = json.dumps(deger, ensure_ascii=False)
    with _kilit:
        k = _koleksiyon(sor=sor)
        k.create_item(etiket, _oznitelik(tur, kimlik), deger.encode("utf-8"), replace=True)


def oku(tur, kimlik, json_mu=False, sor=True):
    """Kayıt yoksa None."""
    with _kilit:
        k = _koleksiyon(sor=sor)
        for o in k.search_items(_oznitelik(tur, kimlik)):
            if o.is_locked():
                if not sor:
                    raise KilitliHata("Anahtarlık kilitli. " + _SIFRE + " girin.")
                o.unlock()
            ham = o.get_secret().decode("utf-8")
            if json_mu:
                try:
                    return json.loads(ham)
                except ValueError:
                    return None
            return ham
    return None


def sil(tur, kimlik):
    with _kilit:
        try:
            k = _koleksiyon()
        except GizliHata:
            return
        for o in list(k.search_items(_oznitelik(tur, kimlik))):
            o.delete()


def kullanilabilir():
    """Secret Service (gnome-keyring) bu oturumda erişilebilir mi? Kilit açmaz, pencere göstermez."""
    global _baglanti
    try:
        with _kilit:
            ss = _ss()
            return bool(ss.check_service_availability(_bag()))
    except Exception:
        _baglanti = None
        return False


if __name__ == "__main__":
    # Oturum başında (canlı sistem): giriş anahtarlığını boş şifreyle hazırla ki hiçbir uygulama
    # gnome-keyring'in "yeni anahtarlık için şifre seçin" penceresini göstermesin.
    if sys.argv[1:] == ["canli"] and CANLI:
        try:
            hazirla("")
        except GizliHata as e:
            print(e, file=sys.stderr)
            sys.exit(1)
