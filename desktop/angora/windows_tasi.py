"""Windows'tan Taşı: aynı bilgisayardaki (ya da takılı diskteki) Windows'tan dosyaları, yer imlerini ve duvar
kâğıdını AngoraOS'a getirir; kurulu Windows programlarına Linux karşılıkları önerir.

Qt'ye bağımlı değildir (birim sınamaları Windows'ta da çalışır); arayüz angora/tasi_arka.py + uygulamalar/tasi.

Güvenlik ilkesi: Windows bölümüne hiçbir zaman yazılmaz. Bölüm salt okunur bağlanır (udisksctl mount -o ro);
zaten bağlıysa yalnız okunur. Her kopyalamada hedefin Windows bölümünün dışında olduğu ayrıca denetlenir.

Durumlar
  • BitLocker ile şifreli bölüm: açılmaz, atlanır (kurtarma anahtarıyla açmak bu sürümde yok; kullanıcıya
    Windows'ta "BitLocker'ı kapat" ya da dosyaları harici diske kopyalama yolu anlatılır).
  • Hızlı başlatma / hazırda bekletme (hiberfil.sys "HIBR"): Windows tam kapanmamıştır. Salt okunur bağlamak
    güvenlidir ama son değişiklikler diske yazılmamış olabilir; kullanıcıya söylenir.
  • Wi-Fi parolaları: Windows onları DPAPI ile (sistem anahtarıyla) şifreler; çözmek için kayıt defteri ve LSA
    gizlerini çözmek gerekir. Bu sürüm Wi-Fi ağlarını taşımaz (dürüstçe söylenir)."""
import datetime
import html
import json
import os
import re
import shutil
import sqlite3
import time

# ── Bölümler ─────────────────────────────────────────────────────
LSBLK = ["lsblk", "-J", "-b", "-o", "NAME,PATH,FSTYPE,LABEL,SIZE,MOUNTPOINTS,PARTTYPE,TYPE"]
# Windows kurtarma ve EFI bölümleri (GPT türleri, küçük harf)
ATLANAN_TURLER = {"de94bba4-06d1-4d40-a16a-bfd50179d6ac",      # Windows Recovery Environment
                  "c12a7328-f81f-11d2-ba4b-00a0c93ec93b",      # EFI sistem bölümü
                  "e3c9e316-0b5c-4db8-817d-f92df00215ae"}      # Microsoft ayrılmış
EN_AZ_BOYUT = 2 * 1024 ** 3      # Windows yüklü bölüm 2 GB'tan küçük olmaz (kurtarma bölümleri ~1 GB)


def bolumleri_ayikla(lsblk):
    """lsblk -J çıktısından (sözlük) Windows adayı NTFS ve BitLocker bölümleri:
    [{aygit, etiket, boyut, kilitli, bagli}] (bagli: ilk bağlama noktası ya da "")."""
    sonuc = []

    def gez(ogeler):
        for o in ogeler or []:
            fs = (o.get("fstype") or "").lower()
            tur = (o.get("parttype") or "").lower()
            try:
                boyut = int(o.get("size") or 0)
            except (TypeError, ValueError):
                boyut = 0
            if fs in ("ntfs", "bitlocker") and tur not in ATLANAN_TURLER and boyut >= EN_AZ_BOYUT:
                noktalar = [n for n in (o.get("mountpoints") or [o.get("mountpoint")]) if n]
                sonuc.append({"aygit": o.get("path") or "/dev/" + (o.get("name") or ""),
                              "etiket": o.get("label") or "", "boyut": boyut, "kilitli": fs == "bitlocker",
                              "bagli": noktalar[0] if noktalar else ""})
            gez(o.get("children"))
    gez(lsblk.get("blockdevices") if isinstance(lsblk, dict) else None)
    return sonuc


def baglama_ciktisi(cikti):
    """udisksctl mount çıktısından bağlama noktası: "Mounted /dev/sda3 at /media/emre/Windows" → yol."""
    m = re.search(r"\bat (/.+?)\.?\s*$", cikti.strip())
    return m.group(1) if m else ""


def baglama_hatasi(cikti):
    """udisksctl / ntfs-3g hatasını kullanıcıya anlatılacak sade cümleye çevirir."""
    c = cikti.lower()
    if "hibernat" in c or "hiberfil" in c or "fast restart" in c or "unsafe state" in c:
        return ("Windows hızlı başlatma ya da hazırda bekletme kipinde kapatılmış. Windows'u açıp Başlat → Güç → "
                "Yeniden başlat ile kapatın (ya da hızlı başlatmayı kapatın), sonra yeniden deneyin.")
    if "not authorized" in c or "dismissed" in c or "not permitted" in c:
        return "Diski açmak için yönetici izni verilmedi."
    if "bitlocker" in c:
        return "Bu bölüm BitLocker ile şifreli."
    if "dirty" in c or "inconsistent" in c:
        return ("Windows diski düzgün kapatılmamış. Windows'u açıp normal biçimde kapatın ya da Windows'ta "
                "\"chkdsk /f\" çalıştırın.")
    return cikti.strip().splitlines()[-1] if cikti.strip() else "Disk açılamadı."


def _bul(dizin, ad):
    """dizin içindeki "ad" (büyük/küçük harf duyarsız); yoksa None. NTFS adları korur ama Linux'ta duyarlı arar."""
    yol = os.path.join(dizin, ad)
    if os.path.lexists(yol):
        return yol
    try:
        kucuk = ad.lower()
        for o in os.listdir(dizin):
            if o.lower() == kucuk:
                return os.path.join(dizin, o)
    except OSError:
        pass
    return None


def _yol(kok, *parcalar):
    """Büyük/küçük harf duyarsız alt yol; bir parça yoksa None."""
    y = kok
    for p in parcalar:
        y = _bul(y, p) if y else None
        if not y:
            return None
    return y


def windows_mu(kok):
    return bool(_yol(kok, "Windows", "System32") or _yol(kok, "Users"))


def hizli_baslatma_mi(kok):
    """hiberfil.sys başında "hibr"/"HIBR": Windows hazırda bekletmede ya da hızlı başlatmayla kapatılmış."""
    y = _yol(kok, "hiberfil.sys")
    if not y:
        return False
    try:
        with open(y, "rb") as f:
            return f.read(4).lower() == b"hibr"
    except OSError:
        return False


# ── Kullanıcı profilleri ve klasörler ────────────────────────────
SISTEM_PROFILLERI = {"public", "default", "default user", "all users", "defaultapppool", "wdagutilityaccount"}
# anahtar, Türkçe ad, Windows klasörü, xdg-user-dirs anahtarı, OneDrive'daki olası adlar
KLASORLER = [
    ("masaustu", "Masaüstü", "Desktop", "XDG_DESKTOP_DIR", ["Desktop", "Masaüstü"]),
    ("belgeler", "Belgeler", "Documents", "XDG_DOCUMENTS_DIR", ["Documents", "Belgeler"]),
    ("resimler", "Resimler", "Pictures", "XDG_PICTURES_DIR", ["Pictures", "Resimler"]),
    ("muzik", "Müzik", "Music", "XDG_MUSIC_DIR", []),
    ("videolar", "Videolar", "Videos", "XDG_VIDEOS_DIR", []),
    ("indirilenler", "İndirilenler", "Downloads", "XDG_DOWNLOAD_DIR", []),
]
# Kopyalanmayanlar: Windows'a özgü ya da Linux'ta işe yaramayan dosyalar (kısayollar, küçük resim önbelleği…)
ATLANAN_DOSYALAR = {"desktop.ini", "thumbs.db", "ehthumbs.db", "ntuser.dat", "iconcache.db"}
ATLANAN_UZANTILAR = {".lnk", ".url", ".tmp"}


def atlanir_mi(ad):
    k = ad.lower()
    return k in ATLANAN_DOSYALAR or os.path.splitext(k)[1] in ATLANAN_UZANTILAR or k.startswith("~$")


def profiller(kok):
    """[{ad, yol, klasorler: [{anahtar, ad, kaynaklar}]}] — yalnız en az bir kişisel klasörü olan hesaplar."""
    users = _yol(kok, "Users")
    if not users:
        return []
    sonuc = []
    try:
        adlar = sorted(os.listdir(users), key=str.lower)
    except OSError:
        return []
    for ad in adlar:
        yol = os.path.join(users, ad)
        if ad.lower() in SISTEM_PROFILLERI or os.path.islink(yol) or not os.path.isdir(yol):
            continue
        onedrive = [os.path.join(yol, o) for o in _listele(yol) if o.lower().startswith("onedrive")
                    and os.path.isdir(os.path.join(yol, o)) and not os.path.islink(os.path.join(yol, o))]
        klasorler = []
        for anahtar, tr_ad, win_ad, _xdg, od_adlari in KLASORLER:
            kaynaklar = []
            k = _bul(yol, win_ad)
            if k and os.path.isdir(k) and not os.path.islink(k):
                kaynaklar.append(k)
            for od in onedrive:                     # OneDrive "klasör yedekleme": Masaüstü/Belgeler/Resimler orada
                for oa in od_adlari:
                    k = _bul(od, oa)
                    if k and os.path.isdir(k) and not os.path.islink(k) and k not in kaynaklar:
                        kaynaklar.append(k)
            if kaynaklar:
                klasorler.append({"anahtar": anahtar, "ad": tr_ad, "kaynaklar": kaynaklar})
        if klasorler:
            sonuc.append({"ad": ad, "yol": yol, "klasorler": klasorler, "onedrive": bool(onedrive)})
    return sonuc


def _listele(d):
    try:
        return os.listdir(d)
    except OSError:
        return []


def dosyalari_gez(kaynak):
    """(göreli yol, boyut, mtime) — sembolik bağ ve bağlantı noktaları (Windows "Belgelerim/Müziğim" eski
    bağlantıları) izlenmez, atlanan dosyalar gelmez. Okunamayan dizinler sessizce geçilir."""
    yigin = [""]
    while yigin:
        goreli = yigin.pop()
        tam = os.path.join(kaynak, goreli) if goreli else kaynak
        try:
            ogeler = list(os.scandir(tam))
        except OSError:
            continue
        for o in ogeler:
            if o.is_symlink():
                continue
            g = os.path.join(goreli, o.name) if goreli else o.name
            try:
                if o.is_dir(follow_symlinks=False):
                    yigin.append(g)
                elif o.is_file(follow_symlinks=False) and not atlanir_mi(o.name):
                    st = o.stat(follow_symlinks=False)
                    yield g, st.st_size, st.st_mtime
            except OSError:
                continue


def boyut_hesapla(kaynaklar, iptal=lambda: False):
    """(bayt, dosya sayısı)."""
    bayt = sayi = 0
    for k in kaynaklar:
        for _g, b, _m in dosyalari_gez(k):
            bayt += b
            sayi += 1
            if sayi % 2000 == 0 and iptal():
                return bayt, sayi
    return bayt, sayi


# ── Hedef klasörler (xdg-user-dirs) ──────────────────────────────
VARSAYILAN_HEDEF = {"XDG_DESKTOP_DIR": "Masaüstü", "XDG_DOCUMENTS_DIR": "Belgeler", "XDG_PICTURES_DIR": "Resimler",
                    "XDG_MUSIC_DIR": "Müzik", "XDG_VIDEOS_DIR": "Videolar", "XDG_DOWNLOAD_DIR": "İndirilenler"}


def hedef_dizinler(ev, user_dirs=None):
    """{anahtar: mutlak yol}. user_dirs: ~/.config/user-dirs.dirs içeriği (verilmezse okunur)."""
    if user_dirs is None:
        try:
            with open(os.path.join(ev, ".config", "user-dirs.dirs"), encoding="utf-8") as f:
                user_dirs = f.read()
        except OSError:
            user_dirs = ""
    xdg = {}
    for m in re.finditer(r'^(XDG_[A-Z]+_DIR)="([^"]*)"', user_dirs, re.M):
        deger = m.group(2).replace("$HOME", ev)
        if deger.rstrip("/") != ev.rstrip("/"):        # "$HOME" = devre dışı bırakılmış klasör
            xdg[m.group(1)] = deger
    return {anahtar: xdg.get(x) or os.path.join(ev, VARSAYILAN_HEDEF[x]) for anahtar, _a, _w, x, _o in KLASORLER}


def yer_yeterli_mi(gereken, bos):
    """Kopyadan sonra en az 1 GB (ya da gerekenin %5'i) boş kalmalı."""
    return bos - gereken >= max(1024 ** 3, gereken // 20)


def guvenli_hedef_mi(hedef, kaynak_kokleri):
    """Hedef hiçbir Windows bağlama noktasının içinde değil (Windows'a yazılmaz)."""
    h = os.path.realpath(hedef)
    for k in kaynak_kokleri:
        k = os.path.realpath(k)
        if h == k or h.startswith(k.rstrip(os.sep) + os.sep):
            return False
    return True


def _adaylar(hedef):
    yield hedef
    kok, uz = os.path.splitext(hedef)
    for i in range(1, 1000):
        yield f"{kok} (Windows{'' if i == 1 else ' ' + str(i)}){uz}"


def cakisma_adi(hedef, varmi=os.path.exists):
    """hedef varsa "ad (Windows).uzantı", "ad (Windows 2).uzantı"…"""
    for aday in _adaylar(hedef):
        if not varmi(aday):
            return aday
    raise OSError("Çakışan dosya adı çözülemedi: " + hedef)


def hedef_sec(hedef, boyut, mtime):
    """Yazılacak yol; aynı dosya (asıl adla ya da önceki taşımadan "(Windows)" adıyla) zaten varsa None."""
    for aday in _adaylar(hedef):
        if not os.path.exists(aday):
            return aday
        if ayni_dosya_mi(aday, boyut, mtime):
            return None
    raise OSError("Çakışan dosya adı çözülemedi: " + hedef)


def ayni_dosya_mi(hedef, boyut, mtime):
    try:
        st = os.stat(hedef)
    except OSError:
        return False
    return st.st_size == boyut and abs(st.st_mtime - mtime) <= 2   # NTFS ↔ ext4 zaman çözünürlüğü


class Kopyalayici:
    """isler: [(kaynak_dizin, hedef_dizin)]. ilerleme(bitti_bayt, toplam_bayt, dosya_adi) ara sıra çağrılır;
    iptal() True dönerse durur. Sonuç: {kopyalanan, atlanan, hatalar: [(yol, ileti)], iptal}."""
    PARCA = 1024 * 1024

    def __init__(self, isler, toplam, kaynak_kokleri, ilerleme=None, iptal=None):
        self.isler = isler
        self.toplam = max(1, toplam)
        self.kokler = kaynak_kokleri
        self.ilerleme = ilerleme or (lambda *a: None)
        self.iptal = iptal or (lambda: False)
        self.bitti = 0
        self._son = 0.0

    def _bildir(self, ad, zorla=False):
        simdi = time.monotonic()
        if zorla or simdi - self._son >= 0.25:
            self._son = simdi
            self.ilerleme(self.bitti, self.toplam, ad)

    def calistir(self):
        sonuc = {"kopyalanan": 0, "atlanan": 0, "hatalar": [], "iptal": False}
        for kaynak, hedef_dizin in self.isler:
            if not guvenli_hedef_mi(hedef_dizin, self.kokler):
                sonuc["hatalar"].append((hedef_dizin, "Hedef Windows bölümünün içinde; atlandı."))
                continue
            for goreli, boyut, mtime in dosyalari_gez(kaynak):
                if self.iptal():
                    sonuc["iptal"] = True
                    self._bildir("", True)
                    return sonuc
                k = os.path.join(kaynak, goreli)
                h = os.path.join(hedef_dizin, goreli)
                try:
                    h = hedef_sec(h, boyut, mtime)
                    if h is None:                        # yeniden çalıştırmada aynı dosya ikinci kez gelmez
                        sonuc["atlanan"] += 1
                        self.bitti += boyut
                        self._bildir(goreli)
                        continue
                    os.makedirs(os.path.dirname(h), exist_ok=True)
                    self._kopyala(k, h, goreli)
                    os.utime(h, (mtime, mtime))
                    sonuc["kopyalanan"] += 1
                except InterruptedError:
                    sonuc["iptal"] = True
                    self._bildir("", True)
                    return sonuc
                except OSError as e:
                    sonuc["hatalar"].append((k, e.strerror or str(e)))
                    try:
                        if os.path.exists(h + ".angora-tasi"):
                            os.remove(h + ".angora-tasi")
                    except OSError:
                        pass
        self._bildir("", True)
        return sonuc

    def _kopyala(self, k, h, ad):
        gecici = h + ".angora-tasi"          # yarıda kalan kopya gerçek adla kalmasın
        with open(k, "rb") as fk, open(gecici, "wb") as fh:
            while True:
                parca = fk.read(self.PARCA)
                if not parca:
                    break
                fh.write(parca)
                self.bitti += len(parca)
                self._bildir(ad)
                if self.iptal():
                    break
        if self.iptal():
            os.remove(gecici)
            raise InterruptedError("iptal")
        os.replace(gecici, h)


# ── Yer imleri ───────────────────────────────────────────────────
# Düğüm: {"ad": str, "url": str}  ya da  {"ad": str, "cocuklar": [düğüm]}
CHROMIUM_TARAYICILAR = [
    ("Google Chrome", ["AppData", "Local", "Google", "Chrome", "User Data"]),
    ("Microsoft Edge", ["AppData", "Local", "Microsoft", "Edge", "User Data"]),
    ("Brave", ["AppData", "Local", "BraveSoftware", "Brave-Browser", "User Data"]),
    ("Opera", ["AppData", "Roaming", "Opera Software", "Opera Stable"]),
    ("Vivaldi", ["AppData", "Local", "Vivaldi", "User Data"]),
]
GUVENLI_SEMA = ("http://", "https://", "ftp://", "file://")


def _url_uygun(url):
    return isinstance(url, str) and url.lower().startswith(GUVENLI_SEMA)


def chromium_agaci(veri):
    """Chrome/Edge "Bookmarks" JSON'u (sözlük) → [düğüm] (Yer imleri çubuğu, Diğer, Mobil klasörleri)."""
    def cevir(d):
        if d.get("type") == "url":
            return {"ad": d.get("name") or d.get("url", ""), "url": d.get("url", "")} if _url_uygun(d.get("url")) else None
        cocuk = [x for x in (cevir(c) for c in d.get("children") or []) if x]
        return {"ad": d.get("name") or "Klasör", "cocuklar": cocuk}
    koklar = (veri or {}).get("roots") or {}
    adlar = {"bookmark_bar": "Yer imleri çubuğu", "other": "Diğer yer imleri", "synced": "Mobil yer imleri"}
    sonuc = []
    for anahtar, ad in adlar.items():
        if isinstance(koklar.get(anahtar), dict):
            d = cevir(koklar[anahtar])
            if d and d["cocuklar"]:
                d["ad"] = ad
                sonuc.append(d)
    return sonuc


def chromium_profilleri(profil_yolu):
    """[(tarayıcı adı, profil adı, Bookmarks dosyası)] — Windows kullanıcı klasöründen."""
    sonuc = []
    for tarayici, parcalar in CHROMIUM_TARAYICILAR:
        ud = _yol(profil_yolu, *parcalar)
        if not ud:
            continue
        adaylar = [ud] + [os.path.join(ud, o) for o in sorted(_listele(ud))
                          if o == "Default" or o.startswith("Profile ")]
        for d in adaylar:
            b = _bul(d, "Bookmarks")
            if b and os.path.isfile(b):
                ad = os.path.basename(d) if d != ud else ""
                sonuc.append((tarayici, "" if ad in ("Default", "") else ad, b))
    return sonuc


def _sqlite_ro(yol):
    """Salt okunur bağlantı. Windows bölümünde (salt okunur bağlı) immutable: kilit/WAL dosyası açılmaz."""
    from urllib.parse import quote
    return sqlite3.connect(f"file:{quote(yol)}?mode=ro&immutable=1", uri=True)


def firefox_agaci(places, immutable=True):
    """places.sqlite → {"arac": [düğüm], "menu": [düğüm], "diger": [düğüm]} (Firefox kök klasörleri)."""
    from urllib.parse import quote
    baglanti = _sqlite_ro(places) if immutable else sqlite3.connect(f"file:{quote(places)}?mode=ro", uri=True)
    try:
        satirlar = baglanti.execute(
            "SELECT b.id, b.type, b.parent, b.position, COALESCE(b.title, ''), p.url, b.guid "
            "FROM moz_bookmarks b LEFT JOIN moz_places p ON b.fk = p.id").fetchall()
    finally:
        baglanti.close()
    cocuklar, guid_id = {}, {}
    for kimlik, tur, ust, sira, ad, url, guid in satirlar:
        cocuklar.setdefault(ust, []).append((sira, kimlik, tur, ad, url))
        guid_id[guid] = kimlik

    def kur(kimlik, derinlik=0):
        l = []
        if derinlik > 40:
            return l
        for _s, k, tur, ad, url in sorted(cocuklar.get(kimlik, [])):
            if tur == 1 and _url_uygun(url) and not (url or "").startswith("place:"):
                l.append({"ad": ad or url, "url": url})
            elif tur == 2:
                l.append({"ad": ad or "Klasör", "cocuklar": kur(k, derinlik + 1)})
        return l
    return {anahtar: kur(guid_id[guid]) if guid in guid_id else []
            for anahtar, guid in (("arac", "toolbar_____"), ("menu", "menu________"), ("diger", "unfiled_____"))}


def firefox_windows_profilleri(profil_yolu):
    """Windows'taki Firefox profillerinin places.sqlite dosyaları."""
    d = _yol(profil_yolu, "AppData", "Roaming", "Mozilla", "Firefox", "Profiles")
    if not d:
        return []
    return [(o, p) for o in sorted(_listele(d)) for p in [_bul(os.path.join(d, o), "places.sqlite")] if p]


def say(dugumler):
    return sum(say(d["cocuklar"]) if "cocuklar" in d else 1 for d in dugumler)


def _html_dugumler(dugumler, girinti):
    s = []
    for d in dugumler:
        if "cocuklar" in d:
            s.append(f'{girinti}<DT><H3>{html.escape(d["ad"])}</H3>')
            s.append(f"{girinti}<DL><p>")
            s += _html_dugumler(d["cocuklar"], girinti + "    ")
            s.append(f"{girinti}</DL><p>")
        else:
            s.append(f'{girinti}<DT><A HREF="{html.escape(d["url"], quote=True)}">{html.escape(d["ad"])}</A>')
    return s


def html_uret(ice_aktarilan, mevcut=None):
    """Netscape yer imi dosyası (Firefox, Chrome, Edge içe aktarır).
    ice_aktarilan: [(klasör adı, [düğüm])] → her biri "Windows'tan" altında ayrı klasör.
    mevcut: firefox_agaci() sonucu verilirse Firefox'un kendi yer imleri de (araç çubuğu dahil) korunur; Firefox
    bu dosyayı "yerine koy" kipinde içe aktardığı için birleşik dosya şarttır."""
    s = ["<!DOCTYPE NETSCAPE-Bookmark-file-1>",
         "<!-- AngoraOS Windows'tan Taşı ile oluşturuldu -->",
         '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">',
         "<TITLE>Bookmarks</TITLE>", "<H1>Bookmarks Menu</H1>", "<DL><p>"]
    if mevcut:
        s += _html_dugumler(mevcut.get("menu") or [], "    ")
        s.append('    <DT><H3 PERSONAL_TOOLBAR_FOLDER="true">Bookmarks Toolbar</H3>')
        s.append("    <DL><p>")
        s += _html_dugumler(mevcut.get("arac") or [], "        ")
        s.append("    </DL><p>")
        if mevcut.get("diger"):
            s.append('    <DT><H3 UNFILED_BOOKMARKS_FOLDER="true">Other Bookmarks</H3>')
            s.append("    <DL><p>")
            s += _html_dugumler(mevcut["diger"], "        ")
            s.append("    </DL><p>")
    klasorler = [{"ad": ad, "cocuklar": d} for ad, d in ice_aktarilan if say(d)]
    if klasorler:
        s += _html_dugumler([{"ad": "Windows'tan", "cocuklar": klasorler}], "    ")
    s.append("</DL><p>")
    return "\n".join(s) + "\n"


def firefox_profili(ev):
    """Linux'taki varsayılan Firefox (ESR) profil dizini; yoksa ""."""
    for kok in (os.path.join(ev, ".mozilla", "firefox"), os.path.join(ev, ".config", "mozilla", "firefox")):
        ini = os.path.join(kok, "profiles.ini")
        try:
            with open(ini, encoding="utf-8") as f:
                metin = f.read()
        except OSError:
            continue
        bolumler, ad = {}, None
        for satir in metin.splitlines():
            satir = satir.strip()
            if satir.startswith("[") and satir.endswith("]"):
                ad = satir[1:-1]
                bolumler[ad] = {}
            elif ad and "=" in satir:
                k, v = satir.split("=", 1)
                bolumler[ad][k.strip()] = v.strip()
        aday = ""
        for b, d in bolumler.items():           # Firefox 67+: kurulum başına varsayılan
            if b.startswith("Install") and d.get("Default"):
                aday = d["Default"]
                break
        if not aday:
            for b, d in bolumler.items():
                if b.startswith("Profile") and d.get("Default") == "1" and d.get("Path"):
                    aday = d["Path"]
                    break
        if not aday:
            for b, d in bolumler.items():
                if b.startswith("Profile") and d.get("Path"):
                    aday = d["Path"]
                    break
        if aday:
            yol = aday if os.path.isabs(aday) else os.path.join(kok, aday)
            if os.path.isdir(yol):
                return yol
    return ""


def firefox_calisiyor(profil):
    """Firefox açıkken profil dizininde "lock" bağı vardır (Linux)."""
    return os.path.lexists(os.path.join(profil, "lock"))


def firefox_ice_aktarmayi_hazirla(profil, html_metni):
    """Firefox kapalıyken: profil/bookmarks.html yazılır (eskisi yedeklenir), places.sqlite yedeklenir ve
    prefs.js'e browser.places.importBookmarksHTML=true eklenir. Firefox bir sonraki açılışta dosyayı içe aktarır
    ve ayarı kendisi false yapar. Dönüş: yedek places dosyası yolu ("" yedek yoksa)."""
    if firefox_calisiyor(profil):
        raise RuntimeError("Firefox açık")
    damga = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    yedek = ""
    places = os.path.join(profil, "places.sqlite")
    if os.path.exists(places):
        yedek = places + ".angora-yedek-" + damga
        shutil.copy2(places, yedek)
    bm = os.path.join(profil, "bookmarks.html")
    if os.path.exists(bm):
        shutil.copy2(bm, bm + ".angora-yedek-" + damga)
    with open(bm + ".angora", "w", encoding="utf-8") as f:
        f.write(html_metni)
    os.replace(bm + ".angora", bm)
    prefs = os.path.join(profil, "prefs.js")
    try:
        with open(prefs, encoding="utf-8") as f:
            satirlar = [s for s in f.read().splitlines()
                        if '"browser.places.importBookmarksHTML"' not in s and '"browser.bookmarks.file"' not in s]
    except OSError:
        satirlar = []
    satirlar.append('user_pref("browser.places.importBookmarksHTML", true);')
    with open(prefs + ".angora", "w", encoding="utf-8") as f:
        f.write("\n".join(satirlar) + "\n")
    os.replace(prefs + ".angora", prefs)
    return yedek


# ── Duvar kâğıdı ─────────────────────────────────────────────────
def duvar_kagidi(profil_yolu):
    """Windows'un o anki duvar kâğıdı (TranscodedWallpaper; uzantısız JPEG/PNG/BMP) → (yol, uzantı) ya da None."""
    tema = _yol(profil_yolu, "AppData", "Roaming", "Microsoft", "Windows", "Themes")
    if not tema:
        return None
    adaylar = []
    t = _bul(tema, "TranscodedWallpaper")
    if t:
        adaylar.append(t)
    cf = _bul(tema, "CachedFiles")
    if cf:
        adaylar += [os.path.join(cf, o) for o in sorted(_listele(cf))]
    for y in adaylar:
        uz = resim_uzantisi(y)
        if uz:
            return y, uz
    return None


def resim_uzantisi(yol):
    try:
        with open(yol, "rb") as f:
            bas = f.read(12)
    except OSError:
        return ""
    if bas[:3] == b"\xff\xd8\xff":
        return ".jpg"
    if bas[:8] == b"\x89PNG\r\n\x1a\n":
        return ".png"
    if bas[:2] == b"BM":
        return ".bmp"
    if bas[:4] == b"RIFF" and bas[8:12] == b"WEBP":
        return ".webp"
    return ""


# ── Program önerileri ────────────────────────────────────────────
# desenler: Program Files / AppData klasör adlarında aranır (küçük harf, parça eşleşmesi).
# Her öneri: flathub (Mağaza'da açılır), yerlesik (AngoraOS'ta hazır gelen; ad), not (dürüst açıklama).
# Flathub kimlikleri flathub.org/api/v2/appstream ile doğrulandı (2026-12-15). Microsoft Edge her Windows'ta kurulu
# geldiği için önerilmez (yer imleri yine taşınır; isteyen Mağaza'dan com.microsoft.Edge kurar).
PROGRAMLAR = [
    {"ad": "Microsoft Office", "desenler": ["microsoft office", "office16", "office15"],
     "oneriler": [{"yerlesik": "ONLYOFFICE", "not": "Word, Excel ve PowerPoint dosyalarını açar ve kaydeder"},
                  {"ad": "LibreOffice", "flathub": "org.libreoffice.LibreOffice"}]},
    {"ad": "Adobe Photoshop", "desenler": ["photoshop"],
     "oneriler": [{"ad": "GIMP", "flathub": "org.gimp.GIMP"}, {"ad": "Krita", "flathub": "org.kde.krita"}]},
    {"ad": "Adobe Lightroom", "desenler": ["lightroom"], "oneriler": [{"ad": "darktable", "flathub": "org.darktable.Darktable"}]},
    {"ad": "Adobe Illustrator / CorelDRAW", "desenler": ["illustrator", "coreldraw", "corel"],
     "oneriler": [{"ad": "Inkscape", "flathub": "org.inkscape.Inkscape"}]},
    {"ad": "Adobe Premiere / Vegas / CapCut", "desenler": ["premiere", "vegas pro", "capcut", "filmora"],
     "oneriler": [{"ad": "Kdenlive", "flathub": "org.kde.kdenlive"}, {"ad": "Shotcut", "flathub": "org.shotcut.Shotcut"}]},
    {"ad": "Adobe Acrobat / Foxit Reader", "desenler": ["acrobat", "foxit"],
     "oneriler": [{"yerlesik": "Belge Görüntüleyici", "not": "PDF okur, yazdırır"}]},
    {"ad": "Steam", "desenler": ["steam"], "oneriler": [{"ad": "Steam", "flathub": "com.valvesoftware.Steam",
                                                        "not": "Windows oyunlarının çoğu Proton ile çalışır"}]},
    {"ad": "Epic Games / GOG Galaxy", "desenler": ["epic games", "gog galaxy"],
     "oneriler": [{"ad": "Heroic Games Launcher", "flathub": "com.heroicgameslauncher.hgl"}]},
    {"ad": "Battle.net / EA app / Ubisoft Connect", "desenler": ["battle.net", "electronic arts", "ea desktop", "ubisoft"],
     "oneriler": [{"ad": "Lutris", "flathub": "net.lutris.Lutris"}]},
    {"ad": "Riot Games (Valorant, League of Legends)", "desenler": ["riot games", "riot vanguard"],
     "oneriler": [{"not": "Hile önleyicisi (Vanguard) Linux'ta çalışmadığı için bu oyunlar AngoraOS'ta oynanamaz"}]},
    {"ad": "Minecraft", "desenler": ["minecraft"], "oneriler": [{"ad": "Prism Launcher", "flathub": "org.prismlauncher.PrismLauncher"}]},
    {"ad": "Roblox", "desenler": ["roblox"], "oneriler": [{"ad": "Sober", "flathub": "org.vinegarhq.Sober",
                                                          "not": "Roblox'un resmî uygulaması değildir"}]},
    {"ad": "Spotify", "desenler": ["spotify"], "oneriler": [{"yerlesik": "Spotify", "not": "AngoraOS'ta kurulu gelir"}]},
    {"ad": "iTunes / Winamp / AIMP / foobar2000", "desenler": ["itunes", "winamp", "aimp", "foobar2000"],
     "oneriler": [{"yerlesik": "Müzik"}]},
    {"ad": "Discord", "desenler": ["discord"], "oneriler": [{"ad": "Discord", "flathub": "com.discordapp.Discord"}]},
    {"ad": "WhatsApp", "desenler": ["whatsapp"], "oneriler": [{"yerlesik": "WhatsApp"}]},
    {"ad": "Telegram", "desenler": ["telegram"], "oneriler": [{"ad": "Telegram", "flathub": "org.telegram.desktop"}]},
    {"ad": "Signal", "desenler": ["signal"], "oneriler": [{"ad": "Signal", "flathub": "org.signal.Signal"}]},
    {"ad": "Viber", "desenler": ["viber"], "oneriler": [{"ad": "Viber", "flathub": "com.viber.Viber"}]},
    {"ad": "Zoom", "desenler": ["zoom"], "oneriler": [{"ad": "Zoom", "flathub": "us.zoom.Zoom"}]},
    {"ad": "Microsoft Teams", "desenler": ["teams"],
     "oneriler": [{"ad": "Teams for Linux", "flathub": "com.github.IsmaelMartinez.teams_for_linux",
                   "not": "Microsoft'un değil, topluluğun uygulamasıdır; Teams'i tarayıcıda da kullanabilirsiniz"}]},
    {"ad": "Slack", "desenler": ["slack"], "oneriler": [{"ad": "Slack", "flathub": "com.slack.Slack"}]},
    {"ad": "Google Chrome", "desenler": ["google\\chrome", "chrome"], "oneriler": [{"ad": "Google Chrome", "flathub": "com.google.Chrome"}]},
    {"ad": "Brave", "desenler": ["brave", "bravesoftware"], "oneriler": [{"ad": "Brave", "flathub": "com.brave.Browser"}]},
    {"ad": "Opera", "desenler": ["opera"], "oneriler": [{"ad": "Opera", "flathub": "com.opera.Opera"}]},
    {"ad": "Vivaldi", "desenler": ["vivaldi"], "oneriler": [{"ad": "Vivaldi", "flathub": "com.vivaldi.Vivaldi"}]},
    {"ad": "Mozilla Firefox", "desenler": ["mozilla firefox"], "oneriler": [{"yerlesik": "Firefox", "not": "Kurulu gelir"}]},
    {"ad": "Mozilla Thunderbird / Outlook", "desenler": ["thunderbird", "outlook"],
     "oneriler": [{"ad": "Thunderbird", "flathub": "org.mozilla.Thunderbird"}]},
    {"ad": "VLC / PotPlayer / KMPlayer / MPC-HC", "desenler": ["videolan", "potplayer", "kmplayer", "mpc-hc", "k-lite"],
     "oneriler": [{"yerlesik": "Celluloid", "not": "Video oynatıcı kurulu gelir"}, {"ad": "VLC", "flathub": "org.videolan.VLC"}]},
    {"ad": "WinRAR / 7-Zip / WinZip", "desenler": ["winrar", "7-zip", "winzip"],
     "oneriler": [{"yerlesik": "Arşiv Yöneticisi", "not": "RAR, ZIP ve 7z dosyalarını açar; Dosyalar'da sağ tık"}]},
    {"ad": "Notepad++ / Sublime Text", "desenler": ["notepad++", "sublime text"], "oneriler": [{"yerlesik": "Metin Düzenleyici"}]},
    {"ad": "Visual Studio / Visual Studio Code", "desenler": ["microsoft vs code", "visual studio"],
     "oneriler": [{"ad": "Visual Studio Code", "flathub": "com.visualstudio.code"}]},
    {"ad": "JetBrains (IntelliJ, PyCharm)", "desenler": ["jetbrains"],
     "oneriler": [{"ad": "IntelliJ IDEA Community", "flathub": "com.jetbrains.IntelliJ-IDEA-Community"},
                  {"ad": "PyCharm Community", "flathub": "com.jetbrains.PyCharm-Community"}]},
    {"ad": "Android Studio", "desenler": ["android studio"], "oneriler": [{"ad": "Android Studio", "flathub": "com.google.AndroidStudio"}]},
    {"ad": "Unity", "desenler": ["unity hub", "unity\\"], "oneriler": [{"ad": "Unity Hub", "flathub": "com.unity.UnityHub"}]},
    {"ad": "Blender", "desenler": ["blender"], "oneriler": [{"ad": "Blender", "flathub": "org.blender.Blender"}]},
    {"ad": "OBS Studio", "desenler": ["obs-studio", "obs studio"], "oneriler": [{"ad": "OBS Studio", "flathub": "com.obsproject.Studio"}]},
    {"ad": "Audacity", "desenler": ["audacity"], "oneriler": [{"ad": "Audacity", "flathub": "org.audacityteam.Audacity"}]},
    {"ad": "HandBrake", "desenler": ["handbrake"], "oneriler": [{"ad": "HandBrake", "flathub": "fr.handbrake.ghb"}]},
    {"ad": "Kodi", "desenler": ["kodi"], "oneriler": [{"ad": "Kodi", "flathub": "tv.kodi.Kodi"}]},
    {"ad": "Paint.NET", "desenler": ["paint.net"], "oneriler": [{"ad": "Pinta", "flathub": "com.github.PintaProject.Pinta"}]},
    {"ad": "GIMP / Krita / Inkscape (Windows)", "desenler": ["gimp", "krita", "inkscape"],
     "oneriler": [{"ad": "GIMP", "flathub": "org.gimp.GIMP"}, {"ad": "Krita", "flathub": "org.kde.krita"},
                  {"ad": "Inkscape", "flathub": "org.inkscape.Inkscape"}]},
    {"ad": "FreeCAD / KiCad / Cura", "desenler": ["freecad", "kicad", "ultimaker cura"],
     "oneriler": [{"ad": "FreeCAD", "flathub": "org.freecad.FreeCAD"}, {"ad": "KiCad", "flathub": "org.kicad.KiCad"},
                  {"ad": "UltiMaker Cura", "flathub": "com.ultimaker.cura"}]},
    {"ad": "qBittorrent / uTorrent / BitTorrent", "desenler": ["qbittorrent", "utorrent", "bittorrent"],
     "oneriler": [{"ad": "qBittorrent", "flathub": "org.qbittorrent.qBittorrent"}]},
    {"ad": "KeePass / Bitwarden", "desenler": ["keepass", "bitwarden"],
     "oneriler": [{"ad": "KeePassXC", "flathub": "org.keepassxc.KeePassXC"}, {"ad": "Bitwarden", "flathub": "com.bitwarden.desktop"},
                  {"yerlesik": "Anahtar Zinciri", "not": "AngoraOS'un kendi parola yöneticisi"}]},
    {"ad": "FileZilla / WinSCP", "desenler": ["filezilla", "winscp"], "oneriler": [{"ad": "FileZilla", "flathub": "org.filezillaproject.Filezilla"}]},
    {"ad": "PuTTY / mRemoteNG", "desenler": ["putty", "mremoteng"], "oneriler": [{"yerlesik": "Uzak Masaüstü", "not": "SSH, RDP ve VNC"}]},
    {"ad": "TeamViewer / AnyDesk", "desenler": ["teamviewer", "anydesk"],
     "oneriler": [{"ad": "AnyDesk", "flathub": "com.anydesk.Anydesk"}, {"ad": "RustDesk", "flathub": "com.rustdesk.RustDesk"},
                  {"yerlesik": "Uzak Masaüstü", "not": "RDP ve VNC ile bağlanır"}]},
    {"ad": "Dropbox", "desenler": ["dropbox"], "oneriler": [{"ad": "Dropbox", "flathub": "com.dropbox.Client"}]},
    {"ad": "Postman", "desenler": ["postman"], "oneriler": [{"ad": "Postman", "flathub": "com.getpostman.Postman"}]},
    {"ad": "Calibre", "desenler": ["calibre"], "oneriler": [{"ad": "Calibre", "flathub": "com.calibre_ebook.calibre"}]},
    {"ad": "Anki", "desenler": ["anki"], "oneriler": [{"ad": "Anki", "flathub": "net.ankiweb.Anki"}]},
    {"ad": "Obsidian", "desenler": ["obsidian"], "oneriler": [{"ad": "Obsidian", "flathub": "md.obsidian.Obsidian"}]},
    {"ad": "Zotero", "desenler": ["zotero"], "oneriler": [{"ad": "Zotero", "flathub": "org.zotero.Zotero"}]},
    {"ad": "GitHub Desktop", "desenler": ["githubdesktop", "github desktop"],
     "oneriler": [{"ad": "GitHub Desktop", "flathub": "io.github.shiftey.Desktop"}]},
    {"ad": "VirtualBox / VMware Workstation", "desenler": ["virtualbox", "vmware workstation", "vmware player"],
     "oneriler": [{"ad": "GNOME Kutular", "flathub": "org.gnome.Boxes"}]},
    {"ad": "Rufus / balenaEtcher", "desenler": ["rufus", "balenaetcher", "balena-etcher"],
     "oneriler": [{"ad": "Impression", "flathub": "io.gitlab.adhami3310.Impression"}]},
    {"ad": "ShareX / Lightshot / Greenshot", "desenler": ["sharex", "lightshot", "greenshot"],
     "oneriler": [{"yerlesik": "Ekran Alıntısı"}]},
    {"ad": "CPU-Z / HWMonitor / MSI Afterburner", "desenler": ["cpuid", "hwmonitor", "msi afterburner", "hwinfo"],
     "oneriler": [{"yerlesik": "Performans", "not": "Sıcaklık, fan, güç modu; Görev Yöneticisi'nde işlemci ve bellek"}]},
    {"ad": "Antivirüs (Avast, Kaspersky, Norton, ESET, McAfee)", "desenler": ["avast", "kaspersky", "norton", "eset", "mcafee", "avg", "bitdefender", "malwarebytes"],
     "oneriler": [{"not": "Gerekmez: AngoraOS'ta güvenlik duvarı ve AppArmor açık gelir, güvenlik güncellemeleri kendiliğinden yüklenir"}]},
    {"ad": "CCleaner", "desenler": ["ccleaner"], "oneriler": [{"not": "Gerekmez: Ayarlar → Genel → Depolama'dan yer açabilirsiniz"}]},
]


def program_dizinleri(kok, profil_yollari=()):
    """Taranacak klasörlerin alt dizin adları (küçük harf, "üst\\alt" biçimi de eklenir)."""
    adlar = set()
    dizinler = [_yol(kok, "Program Files"), _yol(kok, "Program Files (x86)")]
    for p in profil_yollari:
        dizinler += [_yol(p, "AppData", "Local", "Programs"), _yol(p, "AppData", "Local"), _yol(p, "AppData", "Roaming")]
    for d in dizinler:
        if not d:
            continue
        for o in _listele(d):
            adlar.add(o.lower())
            alt = os.path.join(d, o)
            if os.path.isdir(alt) and not os.path.islink(alt):
                for a in _listele(alt)[:200]:
                    adlar.add(o.lower() + "\\" + a.lower())
    return adlar


def program_onerileri(adlar):
    """Bulunan programlar ve önerileri: [{ad, oneriler}]; her program bir kez."""
    sonuc = []
    for p in PROGRAMLAR:
        for desen in p["desenler"]:
            if any(_eslesir(desen, a) for a in adlar):
                sonuc.append({"ad": p["ad"], "oneriler": p["oneriler"]})
                break
    return sonuc


def _eslesir(desen, ad):
    if "\\" in desen:                       # "google\\chrome": üst\alt dizin biçimi
        return ad.startswith(desen.rstrip("\\")) if desen.endswith("\\") else ad == desen or ad.startswith(desen + "\\")
    if len(desen) <= 5:                     # kısa desenler (zoom, edge, anki, kodi…) tam ad parçası olarak
        return re.search(r"(^|[\s\\_.-])" + re.escape(desen) + r"($|[\s\\_.-])", ad) is not None
    return desen in ad


# ── Özet ─────────────────────────────────────────────────────────
def boyut_yazi(b):
    for birim in ("bayt", "KB", "MB", "GB", "TB"):
        if b < 1000 or birim == "TB":
            return (f"{b:.0f} {birim}" if birim == "bayt" else f"{b:.1f} {birim}").replace(".", ",")
        b /= 1000
    return ""


def json_kaydet(yol, veri):
    with open(yol + ".angora", "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=2)
    os.replace(yol + ".angora", yol)
