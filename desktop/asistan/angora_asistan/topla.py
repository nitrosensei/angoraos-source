"""Klasör toplama becerisi: "masaüstümü topla", "indirilenleri topla".

Kurallar sabittir (uzantı ve ad deseni): dosya içeriği okunmaz, model kullanılmaz, dosya adı bilgisayardan çıkmaz.
plan_yap() yalnız bakar; taşımayı kullanıcı onaylayınca Plan.uygula() günlüklü ve geri alınabilir yapar (angora/islem.py).
Yalnız klasörün kendi içindeki dosyalar, yine o klasörün altındaki birkaç sade klasöre taşınır. Hiçbir şey silinmez.
"""
import os
import re
import stat
import time
import unicodedata

YERLER = {"masaustu": ("Masaüstü", "XDG_DESKTOP_DIR", ("Masaüstü", "Desktop")),
          "indirilenler": ("İndirilenler", "XDG_DOWNLOAD_DIR", ("İndirilenler", "Downloads"))}
YENI_SN = 120            # bu kadar yeni değişen dosya yazılıyor sayılır
EN_COK = 5000

# (klasör, Tema.i simgesi, uzantılar). Tanınmayan uzantı yerinde kalır: "Diğer" klasörü dosya kaybettirir.
_GORUNTU = ("Ekran Görüntüleri", "ekranGoruntusu")
_KLASORLER = [
    ("Resimler", "resim", "png jpg jpeg jpe jfif gif webp bmp svg heic heif avif jxl tif tiff ico psd xcf kra ai eps raw "
                          "cr2 cr3 nef arw dng orf rw2 raf"),
    ("Belgeler", "belge", "pdf doc docx docm dot dotx odt ott rtf txt md xls xlsx xlsm xlsb ods csv tsv ppt pptx pps ppsx odp "
                          "odg epub mobi azw3 djvu xps oxps tex udf eyp pages numbers"),
    ("Videolar", "video", "mp4 m4v mkv avi mov webm mpg mpeg wmv flv 3gp ogv m2ts vob srt"),
    ("Müzik", "muzik", "mp3 m4a flac wav ogg oga opus aac wma aif aiff amr mid midi mka"),
    ("Arşivler", "zip", "zip rar 7z tar gz tgz bz2 tbz tbz2 xz txz zst tzst lz4 lzma cab"),
    ("Kurulum Dosyaları", "indir", "deb rpm appimage flatpak flatpakref flatpakrepo snap run exe msi msix iso img dmg pkg apk "
                                   "apks xapk"),
]
_UZANTI = {u: ad for ad, _, us in _KLASORLER for u in us.split()}
_SIRA = [_GORUNTU] + [(ad, simge) for ad, simge, _ in _KLASORLER]

_YARIM = {"part", "partial", "crdownload", "download", "opdownload", "filepart", "aria2", "tmp", "temp", "ytdl", "!ut", "bc!"}
_KISAYOL = {"desktop", "lnk", "url", "webloc", "directory"}
_GIZLI_UZANTI = {"kdbx", "kdb", "key", "pem", "p12", "pfx", "ppk", "gpg", "pgp", "asc", "jks", "keystore", "keychain",
                 "agilekeychain", "opvault", "1pux", "1pif", "ovpn", "env", "psafe3", "crt", "cer", "der", "mobileconfig"}
_GIZLI_AD = re.compile(
    r"\b(parola|sifre|passw|passphrase|passcode|credential|kimlik bilgi|secret|token|recovery|backup code|kurtarma|"
    r"yedek kod|seed|mnemonic|wallet|cuzdan|private ?key|ozel anahtar|gizli anahtar|api ?key|api anahtar|anahtar zincir|"
    r"keychain|keepass|bitwarden|lastpass|1password|dashlane|authenticator|2fa|totp|id (rsa|dsa|ecdsa|ed25519)\b|"
    r"mali muhur|e ?imza)")
_ANAHTAR_LISTE = re.compile(r"\b(anahtar|key)(lar|ler|s)?\b.* (csv|json|txt|xml)$")
_EKRAN = re.compile(r"^(ekran (goruntu|resm|alinti|foto)|screenshot|screen shot|screen capture|schermafbeelding)")

# neden kodu → karttaki yazı (sıra karttaki sıradır)
KALAN = [("hassas", "Parola ya da anahtar içerebilir"), ("acik", "Açık ya da hâlâ yazılıyor"), ("klasor", "Klasör"),
         ("kisayol", "Kısayol"), ("bag", "Bağlantı"), ("bilinmeyen", "Türü tanınmadı"),
         ("hedef", "Hedef klasör kullanılamıyor"), ("yabanci", "Başka kullanıcıya ait"), ("sinir", "Bir seferlik sınırı aşıyor"),
         ("gizli", "Gizli dosya")]


def sade(s):
    """Karşılaştırma için: küçük harf, Türkçe harfler ve ayraçlar sadeleşir ('Şifrelerim_2.txt' → 'sifrelerim 2 txt')."""
    s = unicodedata.normalize("NFC", s).replace("I", "ı").replace("İ", "i").lower()
    s = s.translate(str.maketrans("çğıöşüâîû", "cgiosuaiu"))
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def gorunen(ad):
    """Ekranda gösterilecek ad: denetim ve yön değiştiren karakterler (sahte uzantı hilesi) atılır, bozuk bayt '?' olur."""
    ad = ad.encode("utf-8", "replace").decode("utf-8")
    return "".join("?" if unicodedata.category(c) in ("Cc", "Cf", "Zl", "Zp") else c for c in ad)


def tur(ad):
    """Ad → klasör adı, ya da KALAN kodu olarak ('', kod)."""
    s, uz = sade(ad), os.path.splitext(ad)[1][1:].lower()
    if ad.startswith("."):
        return "", "gizli"
    if uz in _KISAYOL:
        return "", "kisayol"
    if uz in _YARIM or ad.startswith("~$") or ad.endswith("~"):
        return "", "acik"
    if uz in _GIZLI_UZANTI or _GIZLI_AD.search(s) or _ANAHTAR_LISTE.search(s):
        return "", "hassas"
    k = _UZANTI.get(uz, "")
    if k == "Resimler" and _EKRAN.match(s):
        k = _GORUNTU[0]
    return (k, "") if k else ("", "bilinmeyen")


class PlanHatasi(Exception):
    pass


def yer_yolu(ev, yer):
    """Kullanıcının Masaüstü / İndirilenler klasörü (user-dirs.dirs), gerçek yolu."""
    ad, anahtar, adaylar = YERLER[yer]
    yol = ""
    try:
        with open(os.path.join(ev, ".config", "user-dirs.dirs"), encoding="utf-8") as f:
            m = re.search(rf'^\s*{anahtar}="([^"]+)"', f.read(), re.M)
        yol = m.group(1).replace("$HOME", ev, 1) if m else ""
    except (OSError, ValueError):
        pass
    if not yol:
        yol = next((y for y in (os.path.join(ev, a) for a in adaylar) if os.path.isdir(y)), "")
    if not yol or not os.path.isdir(yol):
        raise PlanHatasi(f"{ad} klasörünü bulamadım.")
    yol, ev = os.path.realpath(yol), os.path.realpath(ev)
    if (ev + os.sep).startswith(yol.rstrip(os.sep) + os.sep):
        raise PlanHatasi(f"{ad} klasörün ev klasörünün kendisi olarak ayarlı; onu toplamıyorum.")
    if os.stat(yol).st_uid != os.getuid():
        raise PlanHatasi(f"{ad} klasörü sana ait değil; dokunmuyorum.")
    if os.path.lexists(os.path.join(yol, ".git")):
        raise PlanHatasi(f"{ad} klasörün bir git deposu; içindekilere dokunmuyorum.")
    return yol


def _hedef_klasorleri(kok, kst):
    """Klasör adı → (kullanılacak ad, var mı, kullanılabilir mi). 'resimler' varsa ikinci bir 'Resimler' açılmaz."""
    var = {}
    for e in os.scandir(kok):
        var.setdefault(sade(e.name), []).append(e.name)
    sonuc = {}
    for ad, _ in _SIRA:
        adlar = var.get(sade(ad), [])
        if not adlar:
            sonuc[ad] = (ad, False, True)
            continue
        gercek = ad if ad in adlar else sorted(adlar)[0]
        yol = os.path.join(kok, gercek)
        st = os.lstat(yol)
        uygun = stat.S_ISDIR(st.st_mode) and st.st_dev == kst.st_dev and os.access(yol, os.W_OK | os.X_OK) \
            and not os.path.lexists(os.path.join(yol, ".git"))
        sonuc[ad] = (gercek, True, uygun)
    return sonuc


def plan_yap(ev, yer, simdi=None, acik=None):
    """Klasöre bakar, hiçbir şeyi değiştirmez → Plan."""
    from angora import islem
    kok = yer_yolu(ev, yer)
    simdi = time.time() if simdi is None else simdi
    acik = islem.acik_dosyalar() if acik is None else acik
    kst = os.stat(kok)
    try:
        girdiler = sorted(os.scandir(kok), key=lambda e: sade(e.name))
        hedefler = _hedef_klasorleri(kok, kst)
    except OSError as e:
        raise PlanHatasi(f"{YERLER[yer][0]} klasörü okunamadı.") from e
    adlar = {e.name for e in girdiler}
    satirlar, kalan = [], {}

    def birak(neden, ad):
        kalan.setdefault(neden, []).append(ad)

    for e in girdiler:
        ad = e.name
        try:
            st = os.lstat(e.path)
        except OSError:
            continue
        if stat.S_ISLNK(st.st_mode):
            birak("bag", ad)
        elif stat.S_ISDIR(st.st_mode):
            birak("gizli" if ad.startswith(".") else "klasor", ad)
        elif not stat.S_ISREG(st.st_mode):
            birak("bilinmeyen", ad)
        else:
            klasor, neden = tur(ad)
            if neden in ("gizli", "kisayol", "hassas"):
                birak(neden, ad)
            elif st.st_uid != kst.st_uid:
                birak("yabanci", ad)
            elif neden == "acik" or abs(simdi - st.st_mtime) < YENI_SN or (st.st_dev, st.st_ino) in acik \
                    or any(ad + s in adlar for s in (".part", ".crdownload", ".aria2")) or f".~lock.{ad}#" in adlar:
                birak("acik", ad)
            elif neden:
                birak(neden, ad)
            elif not hedefler[klasor][2]:
                birak("hedef", ad)
            elif len(satirlar) >= EN_COK:
                birak("sinir", ad)
            else:
                satirlar.append({"no": len(satirlar), "ad": ad, "klasor": klasor, "boyut": st.st_size,
                                 "kimlik": islem.kimlik(st)})
    return Plan(yer, kok, kst.st_ino, satirlar, kalan, hedefler)


class Plan:
    """Onay bekleyen toplama. cikan: kullanıcının listeden çıkardığı satır numaraları."""

    def __init__(self, yer, kok, kok_ino, satirlar, kalan, hedefler):
        self.yer, self.kok, self.kok_ino = yer, kok, kok_ino
        self.satirlar, self.kalan, self.hedefler = satirlar, kalan, hedefler
        self.cikan = set()

    @property
    def ad(self):
        return YERLER[self.yer][0]

    def sec(self, nolar, dahil):
        for n in nolar:
            if 0 <= int(n) < len(self.satirlar):
                (self.cikan.discard if dahil else self.cikan.add)(int(n))

    def _kalan_yazi(self):
        return ", ".join(f"{len(self.kalan[k])} {ad.lower()}" for k, ad in
                         (("klasor", "klasör"), ("kisayol", "kısayol"), ("acik", "açık dosya"), ("hassas", "hassas dosya"))
                         if k in self.kalan)

    def metin(self):
        """Yazıda dosya adı GEÇMEZ: bu metin geçmişe yazılır ve model açıksa modele gider."""
        if not self.satirlar:
            kalan = self._kalan_yazi()
            return f"{self.ad} klasöründe toplanacak bir şey yok." + (f" Yerinde duranlar: {kalan}." if kalan else "")
        grup = len({s["klasor"] for s in self.satirlar})
        return (f"{self.ad} için planım hazır: {len(self.satirlar)} dosya, {grup} klasör. "
                "Hiçbir dosya silinmez, sonra geri alabilirsin. Uygulayayım mı?")

    def kart(self):
        gruplar = []
        for ad, simge in _SIRA:
            dosyalar = [{"no": s["no"], "ad": gorunen(s["ad"]), "boyut": s["boyut"]} for s in self.satirlar if s["klasor"] == ad]
            if dosyalar:
                gruplar.append({"ad": self.hedefler[ad][0], "simge": simge, "yeni": not self.hedefler[ad][1],
                                "dosyalar": dosyalar})
        kalan = [{"kod": k, "neden": yazi, "sayi": len(self.kalan[k]), "adlar": [gorunen(a) for a in self.kalan[k][:3]]}
                 for k, yazi in KALAN if k in self.kalan]
        return {"tur": "plan", "baslik": f"{self.ad} toplama planı", "yer": self.ad, "toplam": len(self.satirlar),
                "gruplar": gruplar, "kalan": kalan}

    def uygula(self, dizin):
        """→ (metin, kart). Taşımadan önce günlüğe yazılır."""
        from angora import islem
        adimlar = [{"kaynak": s["ad"], "hedef": self.hedefler[s["klasor"]][0] + "/" + s["ad"], "kimlik": s["kimlik"]}
                   for s in self.satirlar if s["no"] not in self.cikan]
        if not adimlar:
            return "Listede dosya kalmadı; hiçbir şeyi taşımadım.", {}
        r = islem.uygula(dizin, f"{self.ad} toplama", "topla", self.kok, adimlar, kok_ino=self.kok_ino)
        sayi = {}
        for _, hedef in r["tasinan"]:
            k = hedef.split("/")[0]
            sayi[k] = sayi.get(k, 0) + 1
        n, m = len(r["tasinan"]), len(r["atlanan"])
        if not n:
            metin = "Hiçbir dosyayı taşıyamadım."
        else:
            metin = f"{n} dosya {len(sayi)} klasöre taşındı." + (f" {m} dosyaya dokunmadım." if m else "")
        simge = {self.hedefler[ad][0]: s for ad, s in _SIRA}
        return metin, {"tur": "islem", "id": r["id"], "baslik": f"{self.ad} toplandı" if n else f"{self.ad} toplanamadı",
                       "gruplar": [{"ad": k, "sayi": v, "simge": simge.get(k, "klasor")} for k, v in sayi.items()],
                       "atlanan": atlanan_kart(r["atlanan"]), "atlananSayi": m, "geriAlinabilir": bool(n)}


def atlanan_kart(atlanan, en_cok=6):
    return [{"ad": gorunen(a), "neden": n} for a, n in atlanan[:en_cok]]
