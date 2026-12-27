"""AppImage desteği: çift tıklanan .AppImage dosyasının adını ve simgesini okur, "Uygulamalara Ekle" ile
~/.local/share/angora/appimage altına kopyalayıp Launchpad'e kaydeder, Mağaza → Yüklü'den kaldırır.

Ad ve simge AppImage'ı ÇALIŞTIRMADAN okunur: tür 2 AppImage = ELF çalıştırıcı + hemen arkasında squashfs. ELF
başlığından çalıştırıcının boyu (squashfs başlangıcı) hesaplanır, unsquashfs -o <konum> yalnız kökteki .desktop ve
simge dosyalarını geçici dizine çıkarır (--appimage-extract dosyanın kendi kodunu çalıştırırdı). Tür 1 (ISO 9660)
AppImage'larda ad dosya adından gelir. Çalıştırmak için FUSE 2 gerekir (libfuse2t64, rootfs.sh)."""
import configparser
import os
import re
import shutil
import struct
import subprocess
import tempfile
import unicodedata

ONEK = "angora-appimage-"


def veri_dizini():
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "appimage")


def uygulama_dizini():
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "applications")


def tur(yol):
    """1, 2 ya da 0 (AppImage değil). Sihirli baytlar ELF başlığının 8. konumunda: 'AI' + tür."""
    try:
        with open(yol, "rb") as f:
            bas = f.read(16)
    except OSError:
        return 0
    if bas[:4] != b"\x7fELF":
        return 0
    if bas[8:10] == b"AI" and bas[10] in (1, 2):
        return bas[10]
    return 0


def elf_boyu(yol):
    """ELF dosyasının (çalıştırıcının) bittiği konum = bölüm başlıkları tablosunun sonu. squashfs burada başlar."""
    with open(yol, "rb") as f:
        b = f.read(64)
    if len(b) < 52 or b[:4] != b"\x7fELF":
        raise ValueError("ELF değil")
    sinif, son = b[4], b[5]
    s = "<" if son == 1 else ">"
    if sinif == 2:      # 64 bit
        e_shoff = struct.unpack_from(s + "Q", b, 0x28)[0]
        e_shentsize, e_shnum = struct.unpack_from(s + "HH", b, 0x3A)
    elif sinif == 1:    # 32 bit
        e_shoff = struct.unpack_from(s + "I", b, 0x20)[0]
        e_shentsize, e_shnum = struct.unpack_from(s + "HH", b, 0x2E)
    else:
        raise ValueError("bilinmeyen ELF sınıfı")
    return e_shoff + e_shentsize * e_shnum


def squashfs_konumu(yol):
    """squashfs başlangıcı; 'hsqs' imzası doğrulanır (yanlış konumda unsquashfs'e hiç gidilmez)."""
    k = elf_boyu(yol)
    with open(yol, "rb") as f:
        f.seek(k)
        if f.read(4) != b"hsqs":
            raise ValueError("squashfs bulunamadı")
    return k


def masaustu_coz(metin):
    """AppImage içindeki .desktop → {ad, aciklama, simge, wmclass, kategori}."""
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read_string(metin)
    except configparser.Error:
        return {}
    if "Desktop Entry" not in c:
        return {}
    b = c["Desktop Entry"]

    def yerel(anahtar):
        return b.get(anahtar + "[tr]") or b.get(anahtar + "[tr_TR]") or b.get(anahtar) or ""
    return {"ad": yerel("Name").strip(), "aciklama": yerel("Comment").strip(), "simge": b.get("Icon", "").strip(),
            "wmclass": b.get("StartupWMClass", "").strip(), "kategori": b.get("Categories", "").strip(),
            "mime": b.get("MimeType", "").strip()}


def dosyadan_ad(yol):
    """"Krita-5.2.6-x86_64.AppImage" → "Krita"."""
    ad = os.path.basename(yol)
    ad = re.sub(r"\.appimage$", "", ad, flags=re.I)
    ad = re.split(r"[-_ ](?:v?\d[\w.]*|x86[-_]64|amd64|aarch64|linux)", ad, maxsplit=1, flags=re.I)[0]
    return ad.replace("_", " ").replace(".", " ").strip() or "Uygulama"


def kimlik_uret(ad, mevcut=()):
    t = (ad or "").translate(str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU"))
    t = unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode().lower()
    t = re.sub(r"[^a-z0-9]+", "-", t).strip("-")[:40].strip("-") or "uygulama"
    aday, i = t, 2
    while aday in mevcut:
        aday = f"{t}-{i}"
        i += 1
    return aday


def bilgi_oku(yol, calistir=subprocess.run):
    """{tur, ad, aciklama, simge (geçici dosya yolu ya da ""), wmclass, gecici (silinecek dizin)}."""
    sonuc = {"tur": tur(yol), "ad": dosyadan_ad(yol), "aciklama": "", "simge": "", "wmclass": "", "kategori": "", "gecici": ""}
    if sonuc["tur"] != 2 or not shutil.which("unsquashfs"):
        return sonuc
    try:
        konum = squashfs_konumu(yol)
    except (OSError, ValueError):
        return sonuc
    gecici = tempfile.mkdtemp(prefix="angora-appimage-")
    sonuc["gecici"] = gecici
    hedef = os.path.join(gecici, "kok")
    try:
        calistir(["unsquashfs", "-q", "-n", "-o", str(konum), "-d", hedef, yol, "*.desktop", ".DirIcon", "*.png", "*.svg"],
                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return sonuc
    try:
        adlar = sorted(os.listdir(hedef))
    except OSError:
        return sonuc
    m = {}
    for a in adlar:
        if a.endswith(".desktop") and os.path.isfile(os.path.join(hedef, a)) and not os.path.islink(os.path.join(hedef, a)):
            try:
                with open(os.path.join(hedef, a), encoding="utf-8", errors="replace") as f:
                    m = masaustu_coz(f.read(256 * 1024))
            except OSError:
                m = {}
            if m:
                break
    sonuc.update({k: v for k, v in m.items() if v and k in ("ad", "aciklama", "wmclass", "kategori")})
    sonuc["simge"] = simge_bul(hedef, m.get("simge", ""))
    return sonuc


def simge_bul(kok, ad):
    """Kökteki <Icon>.png/.svg, yoksa .DirIcon (bağsa ve hedefi kökteyse çözülür). Kök dışına çıkan bağ izlenmez."""
    gercek_kok = os.path.realpath(kok)
    adaylar = [ad + ".svg", ad + ".png", ad] if ad and "/" not in ad else []
    adaylar.append(".DirIcon")
    for a in adaylar:
        y = os.path.join(kok, a)
        r = os.path.realpath(y)
        if r.startswith(gercek_kok + os.sep) and os.path.isfile(r) and os.path.getsize(r) < 4 * 1024 * 1024:
            return r
    return ""


def simge_uzantisi(yol):
    try:
        with open(yol, "rb") as f:
            b = f.read(512)
    except OSError:
        return ""
    if b.startswith(b"\x89PNG"):
        return "png"
    if b"<svg" in b.lower():
        return "svg"
    return ""


def exec_alinti(arg):
    """.desktop Exec bağımsız değişkeni (Desktop Entry Spec): çift tırnak, içinde " ` $ \\ kaçışlı; sonra dize
    değeri olarak ters bölüler ikilenir."""
    ic = arg.replace("\\", "\\\\").replace('"', '\\"').replace("`", "\\`").replace("$", "\\$")
    return ('"' + ic + '"').replace("\\", "\\\\")


def desktop_kacis(deger):
    return (deger or "").replace("\\", "\\\\").replace("\n", " ").replace("\r", " ")


def ekle(kaynak, bilgi):
    """AppImage'ı kendi dizinimize kopyalar, çalıştırılabilir yapar, simge ve .desktop yazar. .desktop yolunu döner."""
    kok = veri_dizini()
    os.makedirs(os.path.join(kok, "simgeler"), exist_ok=True)
    mevcut = {u["kimlik"] for u in liste()}
    kimlik = kimlik_uret(bilgi.get("ad") or dosyadan_ad(kaynak), mevcut)
    hedef = os.path.join(kok, kimlik + ".AppImage")
    gecici = hedef + ".kopyalaniyor"
    shutil.copyfile(kaynak, gecici)
    os.chmod(gecici, 0o755)
    os.replace(gecici, hedef)
    simge = "application-x-executable"
    if bilgi.get("simge") and os.path.isfile(bilgi["simge"]):
        uz = simge_uzantisi(bilgi["simge"])
        if uz:
            simge = os.path.join(kok, "simgeler", kimlik + "." + uz)
            shutil.copyfile(bilgi["simge"], simge)
    os.makedirs(uygulama_dizini(), exist_ok=True)
    dyol = os.path.join(uygulama_dizini(), ONEK + kimlik + ".desktop")
    satirlar = ["[Desktop Entry]", "Type=Application",
                "Name=" + desktop_kacis(bilgi.get("ad") or kimlik),
                "Comment=" + desktop_kacis(bilgi.get("aciklama") or "AppImage uygulaması"),
                "Icon=" + desktop_kacis(simge),
                "Exec=" + exec_alinti(hedef) + " %U",
                "TryExec=" + desktop_kacis(hedef),
                "Categories=" + (bilgi.get("kategori") or "Utility;"),
                "X-Angora-AppImage=" + desktop_kacis(hedef)]
    if bilgi.get("wmclass"):
        satirlar.append("StartupWMClass=" + desktop_kacis(bilgi["wmclass"]))
    with open(dyol + ".yeni", "w", encoding="utf-8") as f:
        f.write("\n".join(satirlar) + "\n")
    os.replace(dyol + ".yeni", dyol)
    return dyol


def liste():
    """Eklenmiş AppImage'lar: [{kimlik, ad, simge, yol, boyut}]."""
    l = []
    d = uygulama_dizini()
    try:
        adlar = sorted(os.listdir(d))
    except OSError:
        return l
    for a in adlar:
        if not (a.startswith(ONEK) and a.endswith(".desktop")):
            continue
        c = configparser.RawConfigParser(strict=False, interpolation=None)
        c.optionxform = str
        try:
            c.read(os.path.join(d, a), encoding="utf-8")
            b = c["Desktop Entry"]
        except (configparser.Error, KeyError, UnicodeDecodeError):
            continue
        yol = b.get("X-Angora-AppImage", "").replace("\\\\", "\\")
        boyut = os.path.getsize(yol) if os.path.isfile(yol) else 0
        l.append({"kimlik": a[len(ONEK):-8], "ad": b.get("Name", ""), "simge": b.get("Icon", ""), "yol": yol, "boyut": boyut,
                  "desktop": a[:-8]})
    return l


def kaldir(kimlik):
    """.desktop, simge ve yalnız bizim dizinimizdeki AppImage kopyası silinir."""
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", kimlik or ""):
        return False
    kok = os.path.realpath(veri_dizini())
    for u in liste():
        if u["kimlik"] != kimlik:
            continue
        for y in (u["yol"], u["simge"]):
            if y and os.path.realpath(y).startswith(kok + os.sep) and os.path.isfile(y):
                os.remove(y)
    try:
        os.remove(os.path.join(uygulama_dizini(), ONEK + kimlik + ".desktop"))
    except OSError:
        return False
    return True
