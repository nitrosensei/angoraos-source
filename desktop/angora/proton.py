"""Proton ile Windows programları: AngoraOS'ta .exe/.msi dosyaları Steam'e gerek kalmadan Proton ile çalışır.

  • Çalıştırıcı: umu-launcher (umu-run; Heroic ve Lutris'in de kullandığı "Steam dışında Proton"). umu, Proton'un
    istediği Steam Linux Runtime'ı ilk çalıştırmada ~/.local/share/umu altına indirir.
  • Proton sürümü: GE-Proton (GloriousEggroll). Sürüm yöneticisi GitHub yayınından indirir, yayındaki .sha512sum ile
    doğrular, ~/.local/share/angora/proton/<sürüm> altına açar ve Steam'in compatibilitytools.d dizinine bağlar
    (Steam, Heroic, Lutris de görür). Sistem geneli kopya varsa /usr/share/angora/proton/<sürüm> (yönetici koyar).
    Hiç GE-Proton yoksa umu kendi varsayılanını (UMU-Proton, Valve Proton'u) indirir: her durumda çalışır.
  • Önek (WINEPREFIX): her program kendi önekinde, ~/.local/share/angora/proton-onekler/<ad>. Kurulum programı
    bittikten sonra önekteki Başlat menüsü kısayolları (.lnk) okunur, her biri için Launchpad'e .desktop yazılır.
  • Steam: "Steam Play'i diğer tüm oyunlar için etkinleştir" varsayılan olarak açık (config.vdf CompatToolMapping 0).

Komut satırı (bin/angora-proton): calistir <önek> <dosya> [arg…] | hazirla | liste | kur [sürüm|son] | kaldir <sürüm>
Bu modülde Qt yok; birim testleri GUI'siz çalışır. eval/exec yok: VDF ve LNK düz ayrıştırıcıyla okunur."""
import configparser
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import unicodedata
import urllib.request

GE_DEPO = "GloriousEggroll/proton-ge-custom"
GE_API = f"https://api.github.com/repos/{GE_DEPO}/releases?per_page=10"
UA = {"User-Agent": "AngoraOS-Proton/1.0", "Accept": "application/vnd.github+json"}
SISTEM_PROTON = "/usr/share/angora/proton"
DESKTOP_ONEK = "angora-win-"
STEAM_VARSAYILAN_ARAC = "proton_experimental"


def _veri():
    return os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")


def proton_dizini():
    return os.path.join(_veri(), "angora", "proton")


def onek_kok():
    return os.path.join(_veri(), "angora", "proton-onekler")


def steam_kok():
    """Yerli (Debian steam-installer) Steam'in veri dizini."""
    return os.path.join(_veri(), "Steam")


def steam_arac_dizini():
    return os.path.join(steam_kok(), "compatibilitytools.d")


def uygulama_dizini():
    return os.path.join(_veri(), "applications")


# ── Sürümler ─────────────────────────────────────────────────────
def surum_anahtari(ad):
    """"GE-Proton11-19" → (11, 19); "GE-Proton9-27-LoL" → (9, 27); tanınmayan → (0,)."""
    m = re.match(r"^GE-Proton(\d+)-(\d+)", ad or "")
    return (int(m.group(1)), int(m.group(2))) if m else (0,)


def _proton_dizini_mi(yol):
    return os.path.isfile(os.path.join(yol, "proton")) and os.path.isfile(os.path.join(yol, "compatibilitytool.vdf"))


def kurulu_surumler():
    """[{ad, yol, sistem}] yeniden eskiye. Kullanıcınınki sistemdekini aynı adda gölgeler."""
    gorulen, l = set(), []
    for kok, sistem in ((proton_dizini(), False), (SISTEM_PROTON, True)):
        try:
            adlar = os.listdir(kok)
        except OSError:
            continue
        for a in adlar:
            y = os.path.join(kok, a)
            if a in gorulen or a.startswith(".") or not _proton_dizini_mi(y):
                continue
            gorulen.add(a)
            l.append({"ad": a, "yol": y, "sistem": sistem})
    l.sort(key=lambda s: surum_anahtari(s["ad"]), reverse=True)
    return l


def tercih_dosyasi():
    return os.path.join(proton_dizini(), ".varsayilan")


def varsayilan_surum():
    """Kullanıcının seçtiği sürüm (hâlâ kuruluysa), yoksa en yenisi; hiç yoksa None (umu kendi Proton'unu indirir)."""
    l = kurulu_surumler()
    try:
        with open(tercih_dosyasi(), encoding="utf-8") as f:
            secim = f.read().strip()
    except OSError:
        secim = ""
    for s in l:
        if s["ad"] == secim:
            return s
    return l[0] if l else None


def varsayilan_ayarla(ad):
    os.makedirs(proton_dizini(), exist_ok=True)
    with open(tercih_dosyasi(), "w", encoding="utf-8") as f:
        f.write(ad + "\n")


def yayinlari_coz(veri):
    """GitHub yayın listesi (JSON) → [{etiket, tarih, arsiv, arsiv_url, boyut, sha_url}] (taslak/ön sürüm hariç)."""
    try:
        j = json.loads(veri) if isinstance(veri, (str, bytes)) else veri
    except ValueError:
        return []
    l = []
    for y in j if isinstance(j, list) else []:
        if not isinstance(y, dict) or y.get("draft") or y.get("prerelease"):
            continue
        etiket = str(y.get("tag_name") or "")
        if not etiket.startswith("GE-Proton"):
            continue
        v = varlik_sec(y.get("assets") or [], etiket)
        if v:
            v.update({"etiket": etiket, "tarih": str(y.get("published_at") or "")[:10]})
            l.append(v)
    return l


def varlik_sec(varliklar, etiket):
    """x86_64 arşivi ve sağlama dosyası. Yeni adlandırma "<etiket>-x86_64.tar.gz", eskisi "<etiket>.tar.gz"."""
    adlar = {v.get("name"): v for v in varliklar if isinstance(v, dict)}
    for arsiv, sha in ((f"{etiket}-x86_64.tar.gz", f"{etiket}-x86_64.sha512sum"), (f"{etiket}.tar.gz", f"{etiket}.sha512sum")):
        if arsiv in adlar and sha in adlar:
            return {"arsiv": arsiv, "arsiv_url": adlar[arsiv].get("browser_download_url", ""), "boyut": int(adlar[arsiv].get("size") or 0),
                    "sha_url": adlar[sha].get("browser_download_url", "")}
    return None


def sha512_coz(metin, arsiv):
    """"<hex>  <dosya>" satırlarından arşivinkini döner (tek satırlı dosyada adı denetlemeden)."""
    satirlar = [s.split() for s in (metin or "").splitlines() if s.strip()]
    for p in satirlar:
        if len(p) >= 2 and os.path.basename(p[-1].lstrip("*")) == arsiv and re.fullmatch(r"[0-9a-fA-F]{128}", p[0]):
            return p[0].lower()
    if len(satirlar) == 1 and re.fullmatch(r"[0-9a-fA-F]{128}", satirlar[0][0]):
        return satirlar[0][0].lower()
    return ""


def _getir(url, zaman=20):
    r = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(r, timeout=zaman) as y:
        return y.read(4 * 1024 * 1024)


def yayinlari_al(getir=_getir):
    return yayinlari_coz(getir(GE_API))


class IndirmeHatasi(Exception):
    pass


def indir_ve_kur(yayin, ilerleme=None, iptal=None, getir=_getir, ac=urllib.request.urlopen):
    """Arşivi indirir, SHA-512 doğrular, güvenli açar, Steam'e bağlar. ilerleme(yüzde, metin); iptal() True → durur."""
    kok = proton_dizini()
    os.makedirs(kok, exist_ok=True)
    gerekli = max(yayin.get("boyut", 0) * 3, 2 * 1024 ** 3)
    if shutil.disk_usage(kok).free < gerekli:
        raise IndirmeHatasi("Diskte yeterli boş alan yok (en az %.1f GB gerekli)." % (gerekli / 1024 ** 3))
    beklenen = sha512_coz(getir(yayin["sha_url"]).decode(errors="replace"), yayin["arsiv"])
    if not beklenen:
        raise IndirmeHatasi("Sağlama dosyası okunamadı.")
    gecici = tempfile.mkdtemp(prefix=".indiriliyor-", dir=kok)
    try:
        arsiv = os.path.join(gecici, yayin["arsiv"])
        h = hashlib.sha512()
        with ac(urllib.request.Request(yayin["arsiv_url"], headers=UA), timeout=60) as y, open(arsiv, "wb") as f:
            toplam = int(y.headers.get("Content-Length") or yayin.get("boyut") or 0)
            alinan = 0
            while True:
                if iptal and iptal():
                    raise IndirmeHatasi("İptal edildi.")
                parca = y.read(1024 * 1024)
                if not parca:
                    break
                f.write(parca)
                h.update(parca)
                alinan += len(parca)
                if ilerleme and toplam:
                    ilerleme(min(95, alinan * 95 // toplam), "İndiriliyor…")
        if h.hexdigest() != beklenen:
            raise IndirmeHatasi("İndirilen dosya doğrulanamadı (SHA-512 uyuşmuyor). Yeniden deneyin.")
        if ilerleme:
            ilerleme(96, "Açılıyor…")
        acilan = os.path.join(gecici, "ac")
        os.makedirs(acilan)
        guvenli_ac(arsiv, acilan)
        ust = [a for a in os.listdir(acilan) if not a.startswith(".")]
        if len(ust) != 1 or not _proton_dizini_mi(os.path.join(acilan, ust[0])):
            raise IndirmeHatasi("Arşiv beklenen Proton yapısında değil.")
        hedef = os.path.join(kok, yayin["etiket"])
        if os.path.exists(hedef):
            shutil.rmtree(hedef)
        os.replace(os.path.join(acilan, ust[0]), hedef)
    finally:
        shutil.rmtree(gecici, ignore_errors=True)
    steam_bagla()
    if ilerleme:
        ilerleme(100, "")
    return hedef


def guvenli_ac(arsiv, hedef):
    """tarfile 'tar' süzgeci: mutlak yollar ve dizin dışına çıkan üyeler reddedilir (Proton'un önek şablonundaki
    z: → / bağı gibi mutlak bağ HEDEFLERİNE izin verilir; bağ üzerinden dizin dışına yazma realpath ile engellenir)."""
    with tarfile.open(arsiv, "r:*") as t:
        t.extractall(hedef, filter="tar")


def kaldir(ad):
    """Yalnız kullanıcı dizinindeki sürüm silinir; Steam bağı da kalkar."""
    if not re.fullmatch(r"[A-Za-z0-9._-]+", ad or "") or ad.startswith("."):
        return False
    y = os.path.join(proton_dizini(), ad)
    if not os.path.isdir(y):
        return False
    shutil.rmtree(y)
    steam_bagla()
    return True


def steam_bagla():
    """Kurulu GE-Proton sürümlerini Steam'in compatibilitytools.d dizinine bağlar; silinmişlerin bağlarını kaldırır.
    Steam'in kendi koyduğu (bağ olmayan) dizinlere dokunulmaz."""
    d = steam_arac_dizini()
    try:
        os.makedirs(d, exist_ok=True)
    except OSError:
        return
    bizim = (os.path.realpath(proton_dizini()) + os.sep, os.path.realpath(SISTEM_PROTON) + os.sep)
    for a in os.listdir(d):
        y = os.path.join(d, a)
        if os.path.islink(y) and os.readlink(y).startswith(bizim) and not os.path.exists(y):
            os.remove(y)
    for s in kurulu_surumler():
        y = os.path.join(d, s["ad"])
        if not os.path.lexists(y):
            try:
                os.symlink(s["yol"], y)
            except OSError:
                pass


# ── Önekler ve çalıştırma ────────────────────────────────────────
def kimlik_uret(ad):
    t = (ad or "").translate(str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU"))
    t = unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", t).strip("-")[:40].strip("-")


def onek_adi_oner(dosya):
    """"Setup_Notepad++_8.6.exe" → "notepad"; "ChromeSetup.exe" → "chrome". Kurulum sözcükleri ve sürüm atılır."""
    ad = os.path.splitext(os.path.basename(dosya or ""))[0]
    ad = re.sub(r"([a-z])([A-Z][a-z])", r"\1 \2", ad)          # ChromeSetup → Chrome Setup (WinRAR olduğu gibi)
    ad = re.sub(r"[_+]+|(?<=\D)[-.](?=\D)", " ", ad)
    ad = re.sub(r"(?i)\b(setup|installer|install|kurulum|x64|x86|win64|win32|amd64|portable|full|offline|online)\b", " ", ad)
    ad = re.sub(r"[ _.\-]*v?\d+([._]\d+)*\b", " ", ad)
    k = kimlik_uret(ad)
    return k or "program"


def onek_gecerli(ad):
    return bool(re.fullmatch(r"[a-z0-9][a-z0-9-]{0,47}", ad or ""))


def onek_yolu(ad):
    if not onek_gecerli(ad):
        raise ValueError("geçersiz önek adı")
    return os.path.join(onek_kok(), ad)


def onekler():
    """[{ad, yol, kurulu}] — kurulu: Proton öneki oluşmuş (drive_c var)."""
    l = []
    try:
        adlar = sorted(os.listdir(onek_kok()))
    except OSError:
        return l
    for a in adlar:
        y = os.path.join(onek_kok(), a)
        if onek_gecerli(a) and os.path.isdir(y):
            l.append({"ad": a, "yol": y, "kurulu": os.path.isdir(os.path.join(y, "drive_c"))})
    return l


def umu_komutu(onek, dosya, argumanlar=(), proton=None):
    """(ortam eklemeleri, argv). .msi → msiexec /i, .bat/.cmd → cmd /c; diğerleri doğrudan."""
    ortam = {"WINEPREFIX": onek_yolu(onek), "GAMEID": "umu-default", "STORE": "none"}
    if proton:
        ortam["PROTONPATH"] = proton
    uz = os.path.splitext(dosya)[1].lower()
    if uz == ".msi":
        argv = ["umu-run", "msiexec", "/i", dosya]
    elif uz in (".bat", ".cmd"):
        argv = ["umu-run", "cmd", "/c", dosya]
    else:
        argv = ["umu-run", dosya]
    return ortam, argv + list(argumanlar)


def umu_var():
    return shutil.which("umu-run") is not None


# ── Windows kısayolları (.lnk, MS-SHLLINK) ───────────────────────
_HAS_IDLIST, _HAS_LINKINFO, _HAS_NAME, _HAS_RELPATH, _HAS_WORKDIR, _HAS_ARGS, _HAS_ICON, _UNICODE = (
    0x1, 0x2, 0x4, 0x8, 0x10, 0x20, 0x40, 0x80)


def lnk_coz(veri):
    """Kabuk bağlantısı → {hedef, ad, argumanlar, calisma, simge}. Bozuksa {}."""
    if len(veri) < 0x4C or struct.unpack_from("<I", veri, 0)[0] != 0x4C:
        return {}
    bayrak = struct.unpack_from("<I", veri, 0x14)[0]
    k = 0x4C
    try:
        if bayrak & _HAS_IDLIST:
            k += 2 + struct.unpack_from("<H", veri, k)[0]
        hedef = ""
        if bayrak & _HAS_LINKINFO:
            bas = k
            boy, bas_boy, li_bayrak, _vol, yerel, _ag, sonek = struct.unpack_from("<7I", veri, k)
            if li_bayrak & 1:
                if bas_boy >= 0x24:
                    yerel_u = struct.unpack_from("<I", veri, k + 0x1C)[0]
                    if yerel_u:
                        son = bas + yerel_u
                        while son + 1 < len(veri) and veri[son:son + 2] != b"\0\0":
                            son += 2
                        hedef = veri[bas + yerel_u:son].decode("utf-16-le", errors="replace")
                if not hedef:
                    hedef = veri[bas + yerel:veri.index(b"\0", bas + yerel)].decode("cp1252", errors="replace")
                if sonek:
                    ek = veri[bas + sonek:veri.index(b"\0", bas + sonek)].decode("cp1252", errors="replace")
                    hedef += ek
            k = bas + boy
        alanlar = {}
        for ad, bit in (("ad", _HAS_NAME), ("goreli", _HAS_RELPATH), ("calisma", _HAS_WORKDIR),
                        ("argumanlar", _HAS_ARGS), ("simge", _HAS_ICON)):
            if bayrak & bit:
                n = struct.unpack_from("<H", veri, k)[0]
                k += 2
                if bayrak & _UNICODE:
                    alanlar[ad] = veri[k:k + 2 * n].decode("utf-16-le", errors="replace")
                    k += 2 * n
                else:
                    alanlar[ad] = veri[k:k + n].decode("cp1252", errors="replace")
                    k += n
    except (struct.error, ValueError):
        return {}
    return {"hedef": hedef, "ad": alanlar.get("ad", ""), "argumanlar": alanlar.get("argumanlar", ""),
            "calisma": alanlar.get("calisma", ""), "simge": alanlar.get("simge", ""), "goreli": alanlar.get("goreli", "")}


def windows_yolu_cevir(onek_dizini, yol):
    """"C:\\Program Files\\X\\x.exe" → <önek>/drive_c/Program Files/X/x.exe (büyük/küçük harf duyarsız eşleşir).
    Yalnız C: sürücüsü; bulunamazsa ""."""
    m = re.match(r"^([A-Za-z]):[\\/](.*)$", yol or "")
    if not m or m.group(1).lower() != "c":
        return ""
    simdiki = os.path.join(onek_dizini, "drive_c")
    for parca in [p for p in re.split(r"[\\/]+", m.group(2)) if p]:
        if parca in (".", ".."):
            return ""
        try:
            adlar = os.listdir(simdiki)
        except OSError:
            return ""
        eslesen = [parca] if parca in adlar else [a for a in adlar if a.lower() == parca.lower()]
        if not eslesen:
            return ""
        simdiki = os.path.join(simdiki, eslesen[0])
    return simdiki


def kisayol_dizinleri(onek_dizini):
    c = os.path.join(onek_dizini, "drive_c")
    l = [os.path.join(c, "ProgramData", "Microsoft", "Windows", "Start Menu", "Programs"),
         os.path.join(c, "users", "Public", "Desktop")]
    try:
        for k in os.listdir(os.path.join(c, "users")):
            if k.lower() != "public":
                l += [os.path.join(c, "users", k, "AppData", "Roaming", "Microsoft", "Windows", "Start Menu", "Programs"),
                      os.path.join(c, "users", k, "Desktop")]
    except OSError:
        pass
    return l


def kisayollari_tara(onek_dizini):
    """Önekteki tüm .lnk dosyaları (yol → değişme zamanı)."""
    s = {}
    for d in kisayol_dizinleri(onek_dizini):
        for kok, _dz, dosyalar in os.walk(d):
            for f in dosyalar:
                if f.lower().endswith(".lnk"):
                    y = os.path.join(kok, f)
                    try:
                        s[y] = os.path.getmtime(y)
                    except OSError:
                        pass
    return s


_ATLANACAK = re.compile(r"(?i)(uninstall|unins\d*|kaldır|kaldir|readme|beni ?oku|license|lisans|help|yardım|manual|"
                        r"website|web site|homepage|release notes|changelog|documentation|register)")


def kisayol_uygulamasi(onek_dizini, lnk_yolu):
    """Launchpad'e eklenecek bir .lnk mi: hedef önekte gerçek bir .exe; kaldırıcı, belge, web bağlantısı değil."""
    ad = os.path.splitext(os.path.basename(lnk_yolu))[0]
    if _ATLANACAK.search(ad):
        return None
    try:
        with open(lnk_yolu, "rb") as f:
            l = lnk_coz(f.read(256 * 1024))
    except OSError:
        return None
    hedef = windows_yolu_cevir(onek_dizini, l.get("hedef", ""))
    if not hedef or not hedef.lower().endswith(".exe") or not os.path.isfile(hedef) or _ATLANACAK.search(os.path.basename(hedef)):
        return None
    return {"ad": ad, "hedef": hedef, "argumanlar": l.get("argumanlar", ""), "lnk": lnk_yolu}


def yeni_uygulamalar(onek_dizini, once):
    """Kurulumdan sonra eklenen/değişen kısayollardan uygulamalar (aynı hedef bir kez)."""
    sonra = kisayollari_tara(onek_dizini)
    gorulen, l = set(), []
    for y, z in sorted(sonra.items()):
        if y in once and once[y] == z:
            continue
        u = kisayol_uygulamasi(onek_dizini, y)
        if u and u["hedef"] not in gorulen:
            gorulen.add(u["hedef"])
            l.append(u)
    return l


def ico_sec(adlar):
    """icotool -x çıktısından en büyük resim: "x_3_256x256x32.png" → 256."""
    en, sec = -1, ""
    for a in adlar:
        m = re.search(r"_(\d+)x(\d+)x(\d+)\.png$", a)
        if m and (int(m.group(1)), int(m.group(3))) > (en, -1):
            en, sec = int(m.group(1)), a
    return sec


def simge_cikar(exe, hedef_png):
    """exe'deki simge grubunu (wrestool, icoutils) PNG'ye çevirir; başarıda True."""
    if not (shutil.which("wrestool") and shutil.which("icotool")):
        return False
    gecici = tempfile.mkdtemp(prefix="angora-simge-")
    try:
        ico = os.path.join(gecici, "s.ico")
        with open(ico, "wb") as f:
            subprocess.run(["wrestool", "-x", "-t", "14", exe], stdout=f, stderr=subprocess.DEVNULL, timeout=30)
        if os.path.getsize(ico) == 0:
            return False
        subprocess.run(["icotool", "-x", "-o", gecici, ico], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
        sec = ico_sec(os.listdir(gecici))
        if not sec:
            return False
        os.makedirs(os.path.dirname(hedef_png), exist_ok=True)
        shutil.copyfile(os.path.join(gecici, sec), hedef_png)
        return True
    except (OSError, subprocess.TimeoutExpired):
        return False
    finally:
        shutil.rmtree(gecici, ignore_errors=True)


def exec_alinti(arg):
    ic = arg.replace("\\", "\\\\").replace('"', '\\"').replace("`", "\\`").replace("$", "\\$")
    return ('"' + ic + '"').replace("\\", "\\\\")


def _kacis(d):
    return (d or "").replace("\\", "\\\\").replace("\n", " ").replace("\r", " ")


def windows_desktop_yaz(onek, ad, hedef, simge=""):
    """Launchpad kaydı: angora-win-<önek>-<ad>.desktop → angora-proton calistir <önek> <exe>."""
    kimlik = DESKTOP_ONEK + onek + "-" + (kimlik_uret(ad) or "uygulama")
    os.makedirs(uygulama_dizini(), exist_ok=True)
    y = os.path.join(uygulama_dizini(), kimlik + ".desktop")
    satirlar = ["[Desktop Entry]", "Type=Application", "Name=" + _kacis(ad), "Comment=Windows programı (Proton)",
                "Icon=" + _kacis(simge or "wine"),
                "Exec=/usr/lib/angora/angora-proton calistir " + onek + " " + exec_alinti(hedef),
                "Path=" + _kacis(os.path.dirname(hedef)),
                "Categories=Wine;X-Windows;",
                "StartupWMClass=" + _kacis(os.path.basename(hedef).lower()),
                "X-Angora-Proton-Onek=" + onek, "X-Angora-Proton-Hedef=" + _kacis(hedef)]
    with open(y + ".yeni", "w", encoding="utf-8") as f:
        f.write("\n".join(satirlar) + "\n")
    os.replace(y + ".yeni", y)
    return kimlik


def windows_uygulamalari():
    """Launchpad'e eklenmiş Windows programları: [{desktop, ad, simge, onek, hedef}]."""
    l, d = [], uygulama_dizini()
    try:
        adlar = sorted(os.listdir(d))
    except OSError:
        return l
    for a in adlar:
        if not (a.startswith(DESKTOP_ONEK) and a.endswith(".desktop")):
            continue
        c = configparser.RawConfigParser(strict=False, interpolation=None)
        c.optionxform = str
        try:
            c.read(os.path.join(d, a), encoding="utf-8")
            b = c["Desktop Entry"]
        except (configparser.Error, KeyError, UnicodeDecodeError):
            continue
        l.append({"desktop": a[:-8], "ad": b.get("Name", ""), "simge": b.get("Icon", ""),
                  "onek": b.get("X-Angora-Proton-Onek", ""), "hedef": b.get("X-Angora-Proton-Hedef", "").replace("\\\\", "\\")})
    return l


def windows_kaldir(desktop, onegi_sil=False):
    """Kaydı siler; onegi_sil ise programın önekini (kurulu program ve ayarları) ve o önekteki diğer kayıtları da."""
    if not re.fullmatch(re.escape(DESKTOP_ONEK) + r"[a-z0-9-]+", desktop or ""):
        return False
    u = next((x for x in windows_uygulamalari() if x["desktop"] == desktop), None)
    if not u:
        return False
    hedefler = [desktop]
    if onegi_sil and onek_gecerli(u["onek"]):
        hedefler = [x["desktop"] for x in windows_uygulamalari() if x["onek"] == u["onek"]]
        shutil.rmtree(onek_yolu(u["onek"]), ignore_errors=True)
        shutil.rmtree(os.path.join(onek_kok(), ".simgeler", u["onek"]), ignore_errors=True)
    for h in hedefler:
        try:
            os.remove(os.path.join(uygulama_dizini(), h + ".desktop"))
        except OSError:
            pass
    return True


# ── Steam: Steam Play tüm oyunlar için açık (VDF) ────────────────
def vdf_coz(metin):
    """Valve KeyValues metni → iç içe sözlük (sıra korunur). Yorumlar (//) ve koşullu etiketler ([$WIN32]) atlanır."""
    belirtecler = re.findall(r'"((?:[^"\\]|\\.)*)"|([{}])|(//[^\n]*)|(\[[^\]\n]*\])|([^\s{}"]+)', metin or "")
    kok, yigin, anahtar = {}, [], None
    simdiki = kok
    for tirnak, parantez, yorum, kosul, ciplak in belirtecler:
        if yorum or kosul:
            continue
        if parantez == "{":
            yeni = {}
            if anahtar is None:
                raise ValueError("anahtarsız blok")
            simdiki[anahtar] = yeni
            yigin.append(simdiki)
            simdiki, anahtar = yeni, None
        elif parantez == "}":
            if not yigin:
                raise ValueError("fazladan kapanış")
            simdiki, anahtar = yigin.pop(), None
        else:
            s = (tirnak if tirnak or ciplak == "" else ciplak)
            s = s.replace('\\"', '"').replace("\\\\", "\\") if tirnak else s
            if anahtar is None:
                anahtar = s
            else:
                simdiki[anahtar] = s
                anahtar = None
    if yigin:
        raise ValueError("kapanmamış blok")
    return kok


def vdf_yaz(d, girinti=0):
    t, l = "\t" * girinti, []
    for k, v in d.items():
        k2 = str(k).replace("\\", "\\\\").replace('"', '\\"')
        if isinstance(v, dict):
            l.append(f'{t}"{k2}"\n{t}{{\n{vdf_yaz(v, girinti + 1)}{t}}}\n')
        else:
            v2 = str(v).replace("\\", "\\\\").replace('"', '\\"')
            l.append(f'{t}"{k2}"\t\t"{v2}"\n')
    return "".join(l)


def _anahtar_bul(d, ad):
    """Steam anahtarları büyük/küçük harf duyarsızdır."""
    for k in d:
        if k.lower() == ad.lower():
            return k
    return ad


def steam_play_ayarla(yapi, arac=STEAM_VARSAYILAN_ARAC):
    """config.vdf yapısına CompatToolMapping/0 ekler (kullanıcı zaten bir varsayılan seçtiyse dokunmaz). Değişti mi."""
    d = yapi
    for ad in ("InstallConfigStore", "Software", "Valve", "Steam", "CompatToolMapping"):
        k = _anahtar_bul(d, ad)
        if not isinstance(d.get(k), dict):
            d[k] = {}
        d = d[k]
    if isinstance(d.get("0"), dict) and d["0"].get("name"):
        return False
    d["0"] = {"name": arac, "config": "", "priority": "75"}
    return True


def steam_calisiyor():
    try:
        for p in os.listdir("/proc"):
            if p.isdigit():
                try:
                    with open(f"/proc/{p}/comm") as f:
                        if f.read().strip() in ("steam", "steamwebhelper"):
                            return True
                except OSError:
                    continue
    except OSError:
        pass
    return False


def steam_hazirla():
    """Oturum açılışında (oturum-ici): Steam kapalıyken Steam Play varsayılanını bir kez yazar, GE-Proton'u bağlar.
    Kullanıcı sonradan Steam ayarından kapatırsa yeniden açılmaz (işaret dosyası)."""
    steam_bagla()
    isaret = os.path.join(proton_dizini(), ".steam-play-ayarlandi")
    if os.path.exists(isaret) or steam_calisiyor():
        return False
    yol = os.path.join(steam_kok(), "config", "config.vdf")
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            yapi = vdf_coz(f.read())
    except FileNotFoundError:
        yapi = {}
    except (OSError, ValueError):
        return False                   # okunamayan dosyaya yazılmaz
    if steam_play_ayarla(yapi):
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        with open(yol + ".angora", "w", encoding="utf-8") as f:
            f.write(vdf_yaz(yapi))
        os.replace(yol + ".angora", yol)
    os.makedirs(proton_dizini(), exist_ok=True)
    open(isaret, "w").close()
    return True


# ── Komut satırı ─────────────────────────────────────────────────
def calistir(onek, dosya, argumanlar=()):
    """Önekte programı çalıştırır (süreç umu-run'a dönüşür). Launchpad kayıtları bunu kullanır."""
    if not umu_var():
        print("angora-proton: umu-run bulunamadı (umu-launcher paketi kurulu değil)", file=sys.stderr)
        return 127
    s = varsayilan_surum()
    ortam, argv = umu_komutu(onek, dosya, argumanlar, s["yol"] if s else None)
    os.makedirs(ortam["WINEPREFIX"], exist_ok=True)
    env = dict(os.environ)
    env.update(ortam)
    if os.path.isdir(os.path.dirname(dosya)):
        os.chdir(os.path.dirname(dosya))
    os.execvpe(argv[0], argv, env)
    return 0


def main(argv=None):
    a = list(sys.argv[1:] if argv is None else argv)
    if not a:
        print(__doc__)
        return 2
    k = a.pop(0)
    if k == "calistir" and len(a) >= 2:
        return calistir(a[0], a[1], a[2:])
    if k == "hazirla":
        steam_hazirla()
        return 0
    if k == "liste":
        for s in kurulu_surumler():
            print(s["ad"], s["yol"], "sistem" if s["sistem"] else "kullanıcı")
        return 0
    if k == "kur":
        yayinlar = yayinlari_al()
        hedef = a[0] if a and a[0] != "son" else (yayinlar[0]["etiket"] if yayinlar else "")
        y = next((x for x in yayinlar if x["etiket"] == hedef), None)
        if not y:
            print("angora-proton: sürüm bulunamadı:", hedef, file=sys.stderr)
            return 1
        print(indir_ve_kur(y, lambda yz, m: print(f"\r{yz}% {m}", end="", flush=True)))
        return 0
    if k == "kaldir" and a:
        return 0 if kaldir(a[0]) else 1
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
