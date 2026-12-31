"""Mağaza arka ucu. QML'de 'Magaza'.

- Flathub: çevrimiçi arama + Flatpak kurulumu.
- Sistem uygulamaları: bilgisayarda kurulu (.deb / apt) uygulamalar da "Yüklü" sayfasında görünür ve AngoraOS'un
  parçası olmayanlar buradan kaldırılabilir.
- Harici .deb: Dosyalar'da çift tıklanan ya da pencereye sürüklenen paket, bağımlılıklarıyla kurulur.
Kök yetkisi gereken iki iş (paket-kur, paket-kaldir) angora-yonetici üzerinden, parola sorularak yapılır.
- Ebeveyn denetimi (malcontent): hesabın uygulama süzgeci kullanıcı kurulumuna izin vermiyorsa Flathub uygulaması
  `flatpak --user` ile KURULMAZ; `pkexec angora-yonetici flatpak-kur` ile yönetici (ebeveyn) parolası sorularak sisteme
  kurulur. Terminalden `flatpak install --user` denemesini flatpak'in kendisi aynı süzgeçle reddeder.
- Yapımcısının kendi deposundan kurulanlar (Claude): resmi.py, `angora-yonetici resmi-kur`.
- Oyun ve Windows Merkezi (oyun.py, proton.py), Web Uygulamaları (webuyg.py), AppImage'lar (appimage.py).
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess

from . import appimage, oyun, proton, resmi, vitrin, webuyg
from .araclar import calistir
from .servis import arka, baslat_arka, cocuk_ortami, yetkili

YONETICI = "/usr/lib/angora/angora-yonetici"
# Kaldırılamayanlar: AngoraOS'un kendi paketleri ve sistemin çalışması için gerekenler (asıl denetim angora-yonetici'de)
_KORUMALI = re.compile(r"^(angora(-(?!(posta|isik|grafik)$).*)?|linux-image-.*|systemd.*|network-manager|kwin-wayland|firefox-esr|base-files)$")


def sistem_uygulamalari():
    """Kurulu sistem uygulamaları (Flatpak dışı): [{id, ad, ozet, paket, surum, korumali, yol, gizli}].
    gizli: listede gösterilmez (NoDisplay ya da aynı paketin aynı adlı ikinci kaydı, ör. Microsoft Edge); yalnız eşleştirmede kullanılır.

    .desktop dosyasının sahibi olan paket tek bir dpkg -S çağrısıyla bulunur; paketi olmayan (elle kopyalanmış)
    girdiler listelenir ama kaldırılamaz.
    """
    from . import araclar
    uyglar = [u for u in araclar.uygulamalar(gizlileri_de=True)
              if "/flatpak/" not in u["yol"] and not u["yol"].startswith(os.path.expanduser("~"))]
    sahip = {}
    yollar = [u["yol"] for u in uyglar]
    for i in range(0, len(yollar), 200):
        _k, c = calistir(["dpkg", "-S", *yollar[i:i + 200]], zaman=30)
        for s in c.splitlines():
            if ": " in s:
                paketler, yol = s.split(": ", 1)
                sahip[yol.strip()] = paketler.split(",")[0].split(":")[0].strip()
    surumler = {}
    paketler = sorted(set(sahip.values()))
    if paketler:
        _k, c = calistir(["dpkg-query", "-W", "-f=${Package}\t${Version}\n", *paketler], zaman=30)
        for s in c.splitlines():
            p = s.split("\t")
            if len(p) == 2:
                surumler[p[0]] = p[1]
    l, gorulen = [], set()
    for u in uyglar:
        paket = sahip.get(u["yol"], "")
        gizli = u["gizli"] or bool(paket and (paket, u["ad"]) in gorulen)
        if not gizli:
            gorulen.add((paket, u["ad"]))
        l.append({"id": u["id"], "ad": u["ad"], "ozet": u["aciklama"], "paket": paket,
                  "surum": surumler.get(paket, ""), "korumali": not paket or bool(_KORUMALI.match(paket)),
                  "yol": u["yol"], "gizli": gizli})
    return l


# Flathub'daki kimliği .deb paketininkinden farklı olan yaygın uygulamalar (AppStream kaydı da taşımayabilirler)
_AYNI_UYGULAMA = {
    "com.anydesk.Anydesk": ("anydesk",), "com.bitwarden.desktop": ("bitwarden",), "com.brave.Browser": ("brave-browser",),
    "com.discordapp.Discord": ("discord",), "com.google.Chrome": ("google-chrome-stable",),
    "com.heroicgameslauncher.hgl": ("heroic",), "com.microsoft.Edge": ("microsoft-edge-stable",),
    "com.mojang.Minecraft": ("minecraft-launcher",), "com.obsproject.Studio": ("obs-studio",),
    "com.opera.Opera": ("opera-stable",), "com.rustdesk.RustDesk": ("rustdesk",), "com.slack.Slack": ("slack-desktop",),
    "com.spotify.Client": ("spotify-client",), "com.valvesoftware.Steam": ("steam-launcher", "steam-installer"),
    "com.visualstudio.code": ("code",), "com.vivaldi.Vivaldi": ("vivaldi-stable",), "com.vscodium.codium": ("codium",),
    "md.obsidian.Obsidian": ("obsidian",), "org.atheme.audacious": ("audacious",), "org.bleachbit.BleachBit": ("bleachbit",),
    "org.chromium.Chromium": ("chromium",), "org.gimp.GIMP": ("gimp",), "org.libreoffice.LibreOffice": ("libreoffice-common",),
    "org.onlyoffice.desktopeditors": ("onlyoffice-desktopeditors",), "org.signal.Signal": ("signal-desktop",),
    "org.telegram.desktop": ("telegram-desktop",), "org.videolan.VLC": ("vlc",), "us.zoom.Zoom": ("zoom",),
}


def appstream_kayitlari(dizin="/usr/share/metainfo"):
    """Kurulu paketlerin AppStream kayıtları: {uygulama kimliği (küçük harf): [.desktop kimliği]}."""
    s = {}
    try:
        adlar = os.listdir(dizin)
    except OSError:
        return s
    for ad in adlar:
        if not ad.endswith(".xml"):
            continue
        try:
            with open(os.path.join(dizin, ad), encoding="utf-8", errors="replace") as f:
                x = f.read()
        except OSError:
            continue
        kimlik = re.search(r"<id>\s*([^<\s]+)\s*</id>", x)
        acilan = re.findall(r"<launchable\s+type=[\"']desktop-id[\"']\s*>\s*([^<\s]+?)(?:\.desktop)?\s*</launchable>", x)
        if kimlik and acilan:
            s.setdefault(re.sub(r"\.desktop$", "", kimlik.group(1)).lower(), []).extend(acilan)
    return s


def sistemde_bul(kimlik, sistem, appstream):
    """Flathub kimliğinin bu bilgisayarda .deb ile kurulu karşılığı (sistem_uygulamalari satırı) ya da None.
    Yalnız kesin eşleşme: aynı .desktop kimliği, paketin AppStream kaydı ya da bilinen paket adı; ada bakılmaz."""
    k = kimlik.lower()
    adaylar = [u for u in sistem if u["id"].lower() == k]
    if not adaylar:
        acilan = {a.lower() for a in appstream.get(k, ())}
        adaylar = [u for u in sistem if u["id"].lower() in acilan]
    if not adaylar:
        adaylar = [u for u in sistem if u["paket"] and u["paket"] in _AYNI_UYGULAMA.get(kimlik, ())]
    return min(adaylar, key=lambda u: u["gizli"]) if adaylar else None


# Flatpak uygulama kimliği (ör. org.mozilla.firefox): komuta girmeden önce denetlenir
_FLATPAK_KIMLIK = re.compile(r"^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z0-9_-]+){2,}$")
_MCT_ARAYUZ = "com.endlessm.ParentalControls.AppFilter"


def ebeveyn_denetimi(uid=None):
    """Hesabın malcontent uygulama süzgeci (AccountsService üzerinden): {"kullanici_kurulum", "sistem_kurulum"}.

    malcontent kurulu değilse ya da hesap için süzgeç tanımsızsa None (denetim yok). Okunamayan durumda da None döner;
    asıl engel flatpak'in kendisindedir (süzgeç kullanıcı kurulumunu kapatmışsa `flatpak install --user` reddedilir).
    """
    uid = os.getuid() if uid is None else uid
    try:
        import dbus
        bus = dbus.SystemBus()
        hesaplar = dbus.Interface(bus.get_object("org.freedesktop.Accounts", "/org/freedesktop/Accounts"),
                                  "org.freedesktop.Accounts")
        yol = hesaplar.FindUserById(dbus.Int64(uid))
        ozellik = dbus.Interface(bus.get_object("org.freedesktop.Accounts", yol), "org.freedesktop.DBus.Properties")
        o = ozellik.GetAll(_MCT_ARAYUZ)
    except Exception:
        return None
    if not o:
        return None
    return {"kullanici_kurulum": bool(o.get("AllowUserInstallation", True)),
            "sistem_kurulum": bool(o.get("AllowSystemInstallation", False))}


def kurulum_komutu(kimlik, denetim):
    """Flathub'dan kurulum komutu. Ebeveyn denetimi kullanıcı kurulumunu kapatmışsa yönetici onaylı sistem kurulumu."""
    if not _FLATPAK_KIMLIK.fullmatch(kimlik or ""):
        raise ValueError("geçersiz uygulama kimliği: %r" % kimlik)
    if denetim is not None and not denetim.get("kullanici_kurulum", True):
        return ["pkexec", YONETICI, "flatpak-kur", kimlik]
    return ["sh", "-c", "flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo && "
            'exec flatpak install --user -y flathub "$1"', "sh", kimlik]


def deb_bilgi(yol):
    """.deb dosyasının künyesi; okunamıyorsa {"hata": ...}."""
    if not (yol and os.path.isfile(yol) and yol.lower().endswith(".deb")):
        return {"yol": yol, "hata": "Bu dosya bir .deb paketi değil."}
    k, c = calistir(["dpkg-deb", "-f", yol, "Package", "Version", "Architecture", "Maintainer", "Installed-Size",
                     "Description"], zaman=20)
    if k != 0:
        return {"yol": yol, "hata": "Paket okunamadı; dosya bozuk olabilir."}
    a = {}
    for s in c.splitlines():
        if s[:1] not in (" ", "\t") and ": " in s:
            ad, deger = s.split(": ", 1)
            a.setdefault(ad, deger.strip())
    paket, surum = a.get("Package", ""), a.get("Version", "")
    _k, kurulu = calistir(["dpkg-query", "-W", "-f=${db:Status-Status} ${Version}", paket], zaman=10)
    kurulu = kurulu.split()
    kurulu = kurulu[1] if len(kurulu) == 2 and kurulu[0] == "installed" else ""
    # Kurulu sürüme göre dosyadaki: "ayni", "yeni" ya da "eski" (kurulu değilse "")
    durum = ""
    if kurulu:
        durum = "ayni" if kurulu == surum else \
            "yeni" if calistir(["dpkg", "--compare-versions", surum, "gt", kurulu], zaman=10)[0] == 0 else "eski"
    try:
        boyut = int(a.get("Installed-Size", "0")) * 1024
    except ValueError:
        boyut = 0
    return {"yol": yol, "paket": paket, "surum": surum, "mimari": a.get("Architecture", ""),
            "yapimci": re.sub(r"\s*<[^>]*>", "", a.get("Maintainer", "")), "ozet": a.get("Description", ""),
            "boyut": boyut, "kurulu_surum": kurulu, "durum": durum, "korumali": bool(_KORUMALI.match(paket))}


def deb_argumani(argumanlar):
    """Komut satırındaki ilk .deb dosyasının tam yolu (file:// adresi de olabilir); yoksa ""."""
    for a in argumanlar:
        a = urllib.parse.unquote(a[7:]) if a.startswith("file://") else a
        if a.lower().endswith(".deb") and os.path.isfile(a):
            return os.path.abspath(a)
    return ""


API = "https://flathub.org/api/v2"
UA = {"User-Agent": "AngoraOS-Magaza/0.2", "Content-Type": "application/json"}

KATEGORILER = [("Ofis", "Office"), ("Grafik", "Graphics"), ("Video", "AudioVideo"), ("Oyun", "Game"),
               ("Geliştirme", "Development"), ("İletişim", "Network"), ("Eğitim", "Education"), ("Araçlar", "Utility")]


def _istek(yol, veri=None, zaman=12):
    r = urllib.request.Request(API + yol, data=json.dumps(veri).encode() if veri is not None else None,
                               headers=UA, method="POST" if veri is not None else "GET")
    with urllib.request.urlopen(r, timeout=zaman) as y:
        return json.loads(y.read().decode())


# Flathub appstream önbelleği (flatpak her güncellemede indirir): çevrimdışı katalog simgeleri buradadır
_APPSTREAM = [os.path.expanduser("~/.local/share/flatpak/appstream/flathub"), "/var/lib/flatpak/appstream/flathub"]


def _yerel_simge(kimlik):
    for kok in _APPSTREAM:
        for boyut in ("128x128", "64x64"):
            for yol in (os.path.join(kok, a, "active", "icons", boyut, kimlik + ".png") for a in ("x86_64", "aarch64")):
                if os.path.isfile(yol):
                    return "file://" + yol
    return ""


def _yerel_katalog():
    """Flathub uzak deposu tanımlıysa önbellekteki uygulama listesi (ağ gerekmez)."""
    k, c = calistir(["flatpak", "remotes", "--columns=name"], zaman=10)
    if k != 0 or "flathub" not in c.split():
        return []
    k, c = calistir(["flatpak", "remote-ls", "--cached", "--app", "--columns=application,name,description", "flathub"], zaman=30)
    l, gorulen = [], set()
    for s in c.splitlines():
        p = s.split("\t")
        if len(p) >= 2 and "." in p[0] and p[0] not in gorulen:
            gorulen.add(p[0])
            l.append({"id": p[0], "ad": p[1], "ozet": p[2] if len(p) > 2 else "", "simge": _yerel_simge(p[0]),
                      "indirme": 0, "gelistirici": "", "dogrulanmis": False, "kategori": ""})
    l.sort(key=lambda u: (not u["simge"], u["ad"].lower()))
    return l[:60]


def _hata_yazi(metin, islem):
    """flatpak'in İngilizce çıktısını sade Türkçe iletiye çevirir."""
    m = metin.lower()
    if any(x in m for x in ("could not resolve", "couldn't resolve", "unable to connect", "network", "timeout", "timed out", "while fetching")):
        return "Flathub'a ulaşılamadı. İnternet bağlantınızı kontrol edip yeniden deneyin."
    if "no space" in m or "not enough" in m:
        return "Diskte yeterli boş alan yok."
    if "not installed" in m:
        return "Bu uygulama zaten yüklü değil."
    if "nothing matches" in m or "no remote refs" in m or "not found" in m:
        return "Uygulama Flathub'da bulunamadı."
    if "korumali:" in m:
        return metin[m.index("korumali:") + 9:].strip().split("\n")[0].capitalize() + "."
    if islem in ("deb-kur", "paket-kaldir"):
        if "not authorized" in m or "request dismissed" in m or "authentication" in m:
            return "Parola girilmedi; hiçbir şey değişmedi."
        if "unmet dependencies" in m or "depends:" in m or "unable to correct problems" in m:
            return "Paketin gerek duyduğu başka paketler bu sistemde kurulamıyor."
        if "wrong architecture" in m or "architecture" in m and "does not match" in m:
            return "Bu paket başka bir işlemci mimarisi için hazırlanmış."
        if "could not get lock" in m or "is locked" in m:
            return "Şu an başka bir kurulum sürüyor. Bitince yeniden deneyin."
        if "could not resolve" in m or "failed to fetch" in m or "temporary failure" in m:
            return "Gerekli paketler indirilemedi. İnternet bağlantınızı denetleyip yeniden deneyin."
        return "Paket kurulamadı." if islem == "deb-kur" else "Uygulama kaldırılamadı."
    if "policy set by your administrator" in m or "parental" in m:
        return "Ebeveyn denetimi bu uygulamaya izin vermiyor."
    if "not allowed" in m or "authoriz" in m or "permission" in m:
        return "Bu işlem için yönetici izni verilmedi."
    return {"yukle": "Uygulama yüklenemedi.", "kaldir": "Uygulama kaldırılamadı.",
            "oyun": "Oyun paketi kurulamadı."}.get(islem, "Güncellemeler yüklenemedi.")


def _ozet(h):
    return {"id": h.get("app_id") or h.get("id") or "", "ad": h.get("name") or "", "ozet": h.get("summary") or "",
            "simge": h.get("icon") or "", "indirme": h.get("installs_last_month") or 0,
            "gelistirici": h.get("developer_name") or "", "dogrulanmis": bool(h.get("verification_verified")),
            "kategori": (h.get("main_categories") or [""])[0] if isinstance(h.get("main_categories"), list) else (h.get("main_categories") or "")}


def _gorseller(j):
    """Flathub ekran görüntüleri, 1248 piksele en yakın boyda. sizes bugün [{width, src}], eskiden {"1248x702": adres}."""
    l = []
    for g in (j.get("screenshots") or [])[:8]:
        b = g.get("sizes") or []
        if isinstance(b, dict):
            b = [{"width": k.split("x")[0], "src": v} for k, v in b.items()]
        b = [(int(x["width"]), x["src"]) for x in b
             if isinstance(x, dict) and str(x.get("width", "")).isdigit() and str(x.get("src", "")).startswith("https://")]
        if b:
            l.append(min(b, key=lambda x: abs(x[0] - 1248))[1])
    return l


def _vitrin():
    """Günün seçkisi. Flathub'a hiç ulaşılamazsa boş liste (vitrin gizlenir); tek uygulama gelmezse o atlanır."""
    def al(s):
        if s[0] in resmi.UYGULAMALAR:
            return vitrin.kart(s, resmi.ozet(s[0])["simge"], resmi.gorseller(s[0]))
        try:
            j = _istek("/appstream/" + urllib.parse.quote(s[0]))
        except Exception as e:
            print("magaza: vitrin alınamadı", s[0], e)
            return None
        return vitrin.kart(s, j.get("icon", ""), _gorseller(j))
    with ThreadPoolExecutor(6) as h:
        l = [k for k in h.map(al, vitrin.gunun()) if k]
    return l if any("." in k["id"] for k in l) else []


class MagazaArka(QObject):
    sonuclar = Signal(str, "QVariantList")          # istek türü, liste
    kesfetKaynak = Signal(str)                      # cevrimici | yerel (önbellekteki katalog) | yok
    ulasilamadi = Signal(str)                       # istek türü (kat:<id>): Flathub'a ulaşılamadı
    ayrinti = Signal("QVariantMap")
    ilerleme = Signal(str, int, str)                # uygulama, yüzde, durum metni
    bitti = Signal(str, str, bool, str)             # uygulama, işlem, başarı, ileti
    yukluDegisti = Signal()
    kurulumDegisti = Signal()                       # sıradaki/süren işler listesi (Kurulumlar sayfası)
    sistemDegisti = Signal()
    debHazir = Signal("QVariantMap")                # .deb künyesi (onay penceresi için)
    # Oyun ve Windows Merkezi
    oyunDurumu = Signal("QVariantList")             # bileşenler [{kimlik, ad, kurulu, …}]
    oyunPaketiBitti = Signal(bool, str)             # başarı, ileti
    protonYayinlari = Signal("QVariantList")        # GitHub'daki GE-Proton sürümleri (boşsa ulaşılamadı)
    protonIlerleme = Signal(str, int, str)          # sürüm, yüzde, metin
    protonBitti = Signal(str, bool, str)            # sürüm, başarı, ileti
    yerelDegisti = Signal()                         # Proton sürümleri / Windows programları / AppImage / web uyg. listesi
    # Web uygulamaları
    webBilgi = Signal("QVariantMap")                # {adres, ad, simge, hata}
    webBitti = Signal(bool, str)                    # başarı, kimlik ya da hata iletisi

    def __init__(self):
        super().__init__()
        self._yuklu = {}
        self._sistem = []                           # gizli kayıtlar dahil (bkz. sistem_uygulamalari)
        self._appstream = {}
        self._resmi = set()                         # kurulu resmî uygulamalar (kimlik)
        self._kuyruk = []
        self._surec = None
        self._etkin = None                          # süren iş: {id, islem, yuzde, metin}
        self._yukluyu_oku()
        self._sistemi_oku()

    # ── Sistem uygulamaları ve harici .deb ─────────────────────
    def _sistemi_oku(self):
        arka(lambda: (sistem_uygulamalari(), resmi.kurulu(calistir), appstream_kayitlari()),
             lambda r: self._sistem_geldi(*(r or ([], set(), {}))))

    def _sistem_geldi(self, l, resmiler, appstream):
        self._sistem, self._resmi, self._appstream = l, resmiler, appstream
        self.sistemDegisti.emit()

    sistemUygulamalari = Property("QVariantList", lambda s: [u for u in s._sistem if not u["gizli"]], notify=sistemDegisti)

    @Slot(str, result="QVariantMap")
    def sistemKarsiligi(self, kimlik):
        """Mağaza'dan değil .deb ile kurulmuşsa sistemdeki kaydı {id, paket, korumali…}; Mağaza'dan yüklüyse ya da yoksa boş."""
        if not kimlik or kimlik in self._yuklu or kimlik in resmi.UYGULAMALAR or kimlik.startswith(resmi.WEB):
            return {}
        return sistemde_bul(kimlik, self._sistem, self._appstream) or {}

    @Slot(result=str)
    def acilisDosyasi(self):
        """Mağaza bir .deb ile açıldıysa (Dosyalar'da çift tık) o dosyanın yolu."""
        return deb_argumani(sys.argv[1:])

    @Slot("QStringList", result=str)
    def istenenDosya(self, argumanlar):
        """Mağaza zaten açıkken Dosyalar'da bir .deb'e çift tıklandıysa o dosyanın yolu."""
        return deb_argumani(argumanlar)

    @Slot(str)
    def debIncele(self, yol):
        yol = urllib.parse.unquote(yol[7:]) if yol.startswith("file://") else yol
        arka(lambda: deb_bilgi(yol), lambda d: self.debHazir.emit(d or {"yol": yol, "hata": "Paket okunamadı."}))

    @Slot(str)
    def debKur(self, yol):
        self._kuyruga_ekle(yol, "deb-kur")

    @Slot(str)
    def paketKaldir(self, paket):
        self._kuyruga_ekle(paket, "paket-kaldir")

    # ── Yüklü uygulamalar ──────────────────────────────────────
    def _yukluyu_oku(self):
        def is_():
            k, c = calistir(["flatpak", "list", "--app", "--columns=application,name,version,installation"], zaman=20)
            d = {}
            for s in c.splitlines():
                p = s.split("\t")
                if len(p) >= 2 and "." in p[0]:
                    d[p[0]] = {"id": p[0], "ad": p[1], "surum": p[2] if len(p) > 2 else "", "yer": p[3] if len(p) > 3 else ""}
            return d
        arka(is_, self._yuklu_geldi)

    def _yuklu_geldi(self, d):
        self._yuklu = d or {}
        self.yukluDegisti.emit()

    yukluler = Property("QVariantList", lambda s: list(s._yuklu.values()), notify=yukluDegisti)

    @Slot(str, result=bool)
    def yukluMu(self, kimlik):
        if kimlik.startswith(resmi.WEB):
            return bool(self._web_kurulu(kimlik))
        return kimlik in self._yuklu or kimlik in self._resmi or bool(self.sistemKarsiligi(kimlik))

    def _web_kurulu(self, kimlik):
        """Mağaza'daki web uygulaması eklendiyse kayıtlı kimliği, değilse ""."""
        return next((h["kurulu_kimlik"] for h in webuyg.hazir_liste() if resmi.WEB + h["kimlik"] == kimlik), "")

    @Slot(result="QVariantList")
    def resmiler(self):
        return resmi.hepsi()

    # ── Keşfet / ara / kategori ────────────────────────────────
    @Slot()
    def kesfet(self):
        """Flathub'ın popüler listesi. İnternet yoksa bu bilgisayarın önbellekteki Flathub kataloğu
        (flatpak remote-ls --cached) gösterilir; o da yoksa çevrimdışı durumu."""
        def is_():
            try:
                j = _istek("/collection/popular?page=1&per_page=30")
                l = [_ozet(h) for h in j.get("hits", [])]
                if l:
                    return ("cevrimici", l)
            except Exception as e:
                print("magaza: popüler alınamadı", e)
            l = _yerel_katalog()
            return ("yerel", l) if l else ("yok", [])
        arka(is_, lambda r: self._kesfet_geldi(*(r or ("yok", []))))
        arka(_vitrin, lambda l: self.sonuclar.emit("vitrin", l or []))

    def _kesfet_geldi(self, kaynak, l):
        self.kesfetKaynak.emit(kaynak)
        self.sonuclar.emit("kesfet", l)

    @Slot()
    def yeniler(self):
        def is_():
            try:
                return [_ozet(h) for h in _istek("/collection/recently-added?page=1&per_page=12").get("hits", [])]
            except Exception:
                return []
        arka(is_, lambda l: self.sonuclar.emit("yeni", l or []))

    @Slot(str)
    def ara(self, sorgu):
        sorgu = sorgu.strip()
        if not sorgu:
            return

        def is_():
            try:
                j = _istek("/search", {"query": sorgu, "filters": []})
                l = [_ozet(h) for h in j.get("hits", [])]
                l.sort(key=lambda u: (-(sorgu.lower() in u["ad"].lower()), -u["indirme"]))
                return l[:40]
            except Exception as e:
                print("magaza: çevrimiçi arama olmadı, yerel arama", e)
            k, c = calistir(["flatpak", "search", "--columns=application,name,description", sorgu], zaman=30)
            l = []
            for s in c.splitlines():
                p = s.split("\t")
                if len(p) >= 3 and "." in p[0]:
                    l.append({"id": p[0], "ad": p[1], "ozet": p[2], "simge": _yerel_simge(p[0]), "indirme": 0, "gelistirici": "", "dogrulanmis": False, "kategori": ""})
            return l[:40]
        arka(is_, lambda l: self.sonuclar.emit("ara:" + sorgu, resmi.one_al(resmi.ara(sorgu), l or [])))

    @Slot(str)
    def kategori(self, kat):
        def is_():
            try:
                return [_ozet(h) for h in _istek(f"/collection/category/{urllib.parse.quote(kat)}?page=1&per_page=40").get("hits", [])]
            except Exception as e:
                print("magaza: kategori alınamadı", e)
                return None
        arka(is_, lambda l: self.sonuclar.emit("kat:" + kat, resmi.one_al(resmi.kategoride(kat), l)) if l is not None else self.ulasilamadi.emit("kat:" + kat))

    @Slot(result="QVariantList")
    def kategoriler(self):
        return [{"ad": a, "id": i} for a, i in KATEGORILER]

    @Slot(str)
    def ayrintiAl(self, kimlik):
        h = resmi.web_bul(kimlik)
        if h or kimlik in resmi.UYGULAMALAR:
            self.ayrinti.emit(resmi.web_ayrinti(h) if h else resmi.ayrinti(kimlik))
            return

        def is_():
            try:
                j = _istek("/appstream/" + urllib.parse.quote(kimlik))
            except Exception as e:
                print("magaza: ayrıntı alınamadı", e)
                return {"id": kimlik, "hata": True}
            gor = _gorseller(j)
            aciklama = re.sub(r"<[^>]+>", "", (j.get("description") or "").replace("</p>", "\n\n").replace("<li>", "• ").replace("</li>", "\n")).strip()
            surum = ""
            if j.get("releases"):
                surum = j["releases"][0].get("version", "")
            return {"id": kimlik, "ad": j.get("name", ""), "ozet": j.get("summary", ""), "aciklama": aciklama[:2500],
                    "simge": j.get("icon", ""), "gelistirici": j.get("developer_name", ""), "gorseller": gor,
                    "lisans": j.get("project_license", ""), "site": (j.get("urls") or {}).get("homepage", ""), "surum": surum}
        arka(is_, lambda d: self.ayrinti.emit(d or {"id": kimlik, "hata": True}))

    # ── Yükle / kaldır / güncelle ──────────────────────────────
    @Slot(str)
    def yukle(self, kimlik):
        h = resmi.web_bul(kimlik)
        if h:
            self.ilerleme.emit(kimlik, 10, "Ekleniyor…")
            self.webHazirEkle(h["kimlik"])
            return
        self._kuyruga_ekle(kimlik, "yukle")

    @Slot(str)
    def kaldir(self, kimlik):
        if kimlik.startswith(resmi.WEB):
            k = self._web_kurulu(kimlik)
            if k:
                self.webKaldir(k)
            return
        self._kuyruga_ekle(kimlik, "kaldir")

    @Slot()
    def tumunuGuncelle(self):
        self._kuyruga_ekle("*", "guncelle")

    def _kuyruga_ekle(self, kimlik, islem):
        # Aynı iş iki kez sıraya girmez (düğmeye üst üste basılınca)
        if (kimlik, islem) in self._kuyruk or (self._etkin and self._etkin["id"] == kimlik and self._etkin["islem"] == islem):
            return
        self._kuyruk.append((kimlik, islem))
        self.ilerleme.emit(kimlik, 0, "Sırada")
        self.kurulumDegisti.emit()
        if self._surec is None:
            self._sonraki()

    def _kurulumlar(self):
        l = [dict(self._etkin, durum="suruyor")] if self._etkin else []
        return l + [{"id": k, "islem": i, "yuzde": 0, "metin": "Sırada", "durum": "sirada"} for k, i in self._kuyruk]

    kurulumlar = Property("QVariantList", _kurulumlar, notify=kurulumDegisti)

    @Slot(str)
    def iptal(self, kimlik):
        """Sıradaki (henüz başlamamış) işi sıradan çıkarır; süren iş yarıda kesilmez (paket yöneticisini bozmamak için)."""
        once = len(self._kuyruk)
        self._kuyruk = [(k, i) for k, i in self._kuyruk if k != kimlik]
        if len(self._kuyruk) != once:
            self.ilerleme.emit(kimlik, 0, "")
            self.kurulumDegisti.emit()

    def _ilerle(self, kimlik, yuzde, metin):
        if self._etkin and self._etkin["id"] == kimlik:
            self._etkin["yuzde"], self._etkin["metin"] = yuzde, metin
            self.kurulumDegisti.emit()
        self.ilerleme.emit(kimlik, yuzde, metin)

    def _sonraki(self):
        if not self._kuyruk:
            self._surec = None
            self._etkin = None
            self.kurulumDegisti.emit()
            return
        kimlik, islem = self._kuyruk.pop(0)
        self._etkin = {"id": kimlik, "islem": islem, "yuzde": 1, "metin": "Hazırlanıyor…"}
        self.kurulumDegisti.emit()
        yer = "--system" if self._yuklu.get(kimlik, {}).get("yer") == "system" else "--user"
        paket = resmi.UYGULAMALAR.get(kimlik, {}).get("paket")
        if islem == "kaldir" and not paket:
            paket = self.sistemKarsiligi(kimlik).get("paket")      # .deb ile kurulmuş: paketi kaldırılır
        if paket and islem in ("yukle", "kaldir"):
            komut = ["pkexec", YONETICI, "resmi-kur" if islem == "yukle" else "paket-kaldir", paket]
        elif islem == "yukle":
            try:
                # Her kurulumda yeniden okunur: ebeveyn süzgeci uygulama açıkken değişmiş olabilir
                komut = kurulum_komutu(kimlik, ebeveyn_denetimi())
            except ValueError as e:
                self.bitti.emit(kimlik, islem, False, "Uygulama kimliği geçersiz.")
                print("magaza:", e)
                self._surec = None
                self._sonraki()
                return
        elif islem == "kaldir":
            komut = ["flatpak", "uninstall", yer, "-y", kimlik]
        elif islem == "deb-kur":
            komut = ["pkexec", YONETICI, "paket-kur", kimlik]
        elif islem == "paket-kaldir":
            komut = ["pkexec", YONETICI, "paket-kaldir", kimlik]
        else:
            komut = ["flatpak", "update", "--user", "-y"]
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.MergedChannels)
        from PySide6.QtCore import QProcessEnvironment
        from shiboken6 import isValid
        ortam = QProcessEnvironment()
        for k, v in cocuk_ortami().items():
            ortam.insert(k, v)
        s.setProcessEnvironment(ortam)
        cikti = []

        def canli():
            """Mağaza işlem sürerken kapanırsa Qt nesneleri silinir, son sinyaller yine de gelebilir."""
            return isValid(self) and isValid(s)

        def oku():
            if not canli():
                return
            metin = bytes(s.readAll()).decode(errors="replace")
            cikti.append(metin)
            # apt (APT::Status-Fd=1): "dlstatus:…:42.5:…" indirme, "pmstatus:…:87.1:…" kurulum; flatpak: "42%"
            apt = re.findall(r"^(dl|pm)status:[^:]*:(\d+(?:\.\d+)?):", metin, re.M)
            if apt:
                tur, oran = apt[-1]
                oran = float(oran)
                # İndirme ilk yarı, kurulum ikinci yarı: çubuk geri gitmez
                self._ilerle(kimlik, max(1, min(99, int(oran / 2 if tur == "dl" else 50 + oran / 2))),
                             "İndiriliyor…" if tur == "dl" else {"paket-kaldir": "Kaldırılıyor…", "kaldir": "Kaldırılıyor…"}.get(islem, "Kuruluyor…"))
                return
            # flatpak (-y, --noninteractive olmadan): "Kuruluyor 2/3…  ███  45%" → genel ilerleme adım ve yüzdeden
            adim = re.findall(r"(\d+)/(\d+)\S*\s[^\n\r%]*?(\d{1,3})%", metin)
            if adim:
                n, top, yz = (int(x) for x in adim[-1])
                if top > 0 and 1 <= n <= top:
                    self._ilerle(kimlik, max(1, min(99, int(((n - 1) + yz / 100) * 100 / top))),
                                 {"yukle": "İndiriliyor…", "kaldir": "Kaldırılıyor…"}.get(islem, "Güncelleniyor…") + (" (%d/%d)" % (n, top) if top > 1 else ""))
                    return
            yuzdeler = re.findall(r"(\d{1,3})%", metin)
            if yuzdeler:
                self._ilerle(kimlik, min(99, int(yuzdeler[-1])), {"yukle": "İndiriliyor…", "kaldir": "Kaldırılıyor…", "deb-kur": "Kuruluyor…",
                                                                         "paket-kaldir": "Kaldırılıyor…"}.get(islem, "Güncelleniyor…"))

        def son(kod, _durum):
            if not canli():
                return
            metin = "".join(cikti)
            basari = kod == 0 or (islem == "yukle" and "already installed" in metin)
            self.ilerleme.emit(kimlik, 100 if basari else 0, "")
            self._etkin = None
            self.bitti.emit(kimlik, islem, basari, "" if basari else _hata_yazi(metin, {"yukle": "deb-kur", "kaldir": "paket-kaldir"}[islem] if paket and islem in ("yukle", "kaldir") else islem))
            if basari and islem in ("yukle", "guncelle", "deb-kur"):
                from . import sesler
                sesler.cal("tamam")          # macOS App Store gibi: yükleme bitti sesi
            self._yukluyu_oku()
            if paket or islem in ("deb-kur", "paket-kaldir"):
                self._sistemi_oku()
            self._surec = None
            self._sonraki()
        s.readyRead.connect(oku)
        s.finished.connect(son)
        self._surec = s
        bekleme = "Hazırlanıyor…"
        if komut[0] == "pkexec":
            bekleme = "Yönetici onayı bekleniyor…" if "flatpak-kur" in komut else "Parolanız bekleniyor…"
        self._ilerle(kimlik, 1, bekleme)
        s.start(komut[0], komut[1:])
        s.closeWriteChannel()      # beklenmedik bir soru (flatpak/apt) girdi beklerse takılmasın: EOF = varsayılan yanıt

    @Slot()
    def guncellemeleriDenetle(self):
        def is_():
            k, c = calistir(["flatpak", "remote-ls", "--user", "--updates", "--columns=application,name,version"], zaman=60)
            return [{"id": p[0], "ad": p[1], "surum": p[2] if len(p) > 2 else ""} for p in (s.split("\t") for s in c.splitlines()) if len(p) >= 2]
        arka(is_, lambda l: self.sonuclar.emit("guncelleme", l or []))

    @Slot(str)
    def ac(self, kimlik):
        if kimlik.startswith(resmi.WEB):
            k = self._web_kurulu(kimlik)
            if k:
                self.webAc(k)
            return
        if kimlik in resmi.UYGULAMALAR and kimlik not in self._yuklu:
            baslat_arka(["gio", "launch", resmi.kisayol(kimlik)])
            return
        s = self.sistemKarsiligi(kimlik)
        baslat_arka(["gio", "launch", s["yol"]] if s else ["flatpak", "run", kimlik])

    @Slot(str)
    def uygulamaAc(self, masaustu):
        """~/.local/share/applications'taki kayıtla aç (Windows programı, AppImage, web uygulaması)."""
        yol = os.path.join(proton.uygulama_dizini(), masaustu + ".desktop")
        if re.fullmatch(r"[A-Za-z0-9._-]+", masaustu or "") and os.path.isfile(yol):
            baslat_arka(["gio", "launch", yol])

    # ── Oyun ve Windows Merkezi ────────────────────────────────
    @Slot()
    def oyunDenetle(self):
        arka(lambda: oyun.durumlar(lambda k: k in self._yuklu), lambda l: self.oyunDurumu.emit(l or []))

    @Slot(result="QVariantList")
    def oyunIpuclari(self):
        return oyun.IPUCLARI

    @Slot(result=str)
    def hileKorumasi(self):
        return oyun.HILE_KORUMASI

    @Slot()
    def oyunPaketiKur(self):
        """Eksik sistem bileşenleri (Steam, 32 bit sürücüler, Lutris, umu…): yönetici onayıyla tek seferde.
        Eksik Flathub bileşenleri (Heroic) Mağaza kuyruğuna eklenir."""
        def is_():
            k, c = calistir(yetkili([YONETICI, "oyun-paketi"]), zaman=3600)
            return k == 0, c
        def geldi(r):
            basari, cikti = r or (False, "")
            ileti = "" if basari else ("Bu işlem için yönetici izni verilmedi." if "not authorized" in (cikti or "").lower()
                                       or "dismissed" in (cikti or "").lower() else _hata_yazi(cikti or "", "oyun"))
            self.oyunPaketiBitti.emit(basari, ileti)
            self.oyunDenetle()
        arka(is_, geldi)
        for b in oyun.BILESENLER:
            if b["tur"] == "flatpak" and b["zorunlu"] and b["paket"] not in self._yuklu:
                self.yukle(b["paket"])

    @Slot(result="QVariantList")
    def protonSurumleri(self):
        v = proton.varsayilan_surum()
        return [dict(s, varsayilan=bool(v and v["ad"] == s["ad"])) for s in proton.kurulu_surumler()]

    @Slot()
    def protonYayinlariAl(self):
        def is_():
            try:
                return proton.yayinlari_al()
            except Exception as e:  # noqa: BLE001
                print("magaza: GE-Proton yayınları alınamadı", e)
                return []
        arka(is_, lambda l: self.protonYayinlari.emit(l or []))

    @Slot("QVariantMap")
    def protonKur(self, yayin):
        y = dict(yayin)
        etiket = y.get("etiket", "")
        self.protonIlerleme.emit(etiket, 1, "Hazırlanıyor…")

        def is_():
            try:
                proton.indir_ve_kur(y, lambda yz, m: self.protonIlerleme.emit(etiket, yz, m))
                return True, ""
            except proton.IndirmeHatasi as e:
                return False, str(e)
            except Exception as e:  # noqa: BLE001
                print("magaza: GE-Proton kurulamadı", e)
                return False, "GE-Proton indirilemedi. İnternet bağlantınızı kontrol edip yeniden deneyin."
        def geldi(r):
            basari, ileti = r or (False, "")
            self.protonIlerleme.emit(etiket, 0, "")
            self.protonBitti.emit(etiket, basari, ileti)
            self.yerelDegisti.emit()
        arka(is_, geldi)

    @Slot(str, result=bool)
    def protonKaldir(self, ad):
        try:
            sonuc = proton.kaldir(ad)
        except OSError:
            sonuc = False
        self.yerelDegisti.emit()
        return sonuc

    @Slot(str)
    def protonVarsayilan(self, ad):
        proton.varsayilan_ayarla(ad)
        self.yerelDegisti.emit()

    @Slot(result="QVariantList")
    def windowsProgramlari(self):
        return proton.windows_uygulamalari()

    @Slot(str, bool, result=bool)
    def windowsKaldir(self, masaustu, onekSil):
        sonuc = proton.windows_kaldir(masaustu, onekSil)
        self.yerelDegisti.emit()
        return sonuc

    @Slot()
    def performansAc(self):
        baslat_arka(["angora-performans"])

    # ── AppImage ───────────────────────────────────────────────
    @Slot(result="QVariantList")
    def appimageler(self):
        return appimage.liste()

    @Slot(str, result=bool)
    def appimageKaldir(self, kimlik):
        sonuc = appimage.kaldir(kimlik)
        self.yerelDegisti.emit()
        return sonuc

    # ── Web uygulamaları ───────────────────────────────────────
    @Slot(result="QVariantList")
    def webUygulamalari(self):
        return webuyg.liste()

    @Slot(result="QVariantList")
    def webHazirlar(self):
        return [dict(h, simge="file://" + y if (y := resmi.web_simge(h["kimlik"])) else "") for h in webuyg.hazir_liste()]

    @Slot(str, result=str)
    def webAdresDuzelt(self, metin):
        return webuyg.adres_duzelt(metin)

    @Slot(str)
    def webBilgiAl(self, metin):
        adres = webuyg.adres_duzelt(metin)
        if not adres:
            self.webBilgi.emit({"adres": "", "hata": "Geçerli bir web adresi girin (ör. eba.gov.tr)."})
            return
        arka(lambda: webuyg.bilgi_al(adres), lambda d: self.webBilgi.emit(d or {"adres": adres, "hata": "Siteye ulaşılamadı."}))

    @Slot(str, str, str, "QStringList", str)
    def webOlustur(self, ad, adres, simge_adresi, alanlar, kimlik):
        def is_():
            veri, uz = (None, "")
            yerel = resmi.web_simge(kimlik)      # hazır listedekilerin logosu paketle gelir
            if yerel:
                with open(yerel, "rb") as f:
                    veri, uz = f.read(), "png"
            elif simge_adresi:
                veri, uz = webuyg.simge_indir(simge_adresi)
                if veri and uz not in ("png", "svg"):
                    veri, uz = _png_yap(veri)
            if not veri:      # ağ yoksa ya da simge yoksa: sitenin baş harfiyle sade bir simge
                veri, uz = _harf_simgesi(ad or adres), "png"
            try:
                return True, webuyg.olustur(ad, adres, veri, uz, list(alanlar), kimlik)
            except (OSError, ValueError) as e:
                return False, str(e)
        def geldi(r):
            basari, deger = r or (False, "Web uygulaması oluşturulamadı.")
            self.webBitti.emit(basari, deger)
            self.ilerleme.emit(resmi.WEB + kimlik, 100, "")
            self.yerelDegisti.emit()
            self.yukluDegisti.emit()
        arka(is_, geldi)

    @Slot(str)
    def webHazirEkle(self, kimlik):
        h = next((x for x in webuyg.HAZIR if x["kimlik"] == kimlik), None)
        if not h:
            return
        def is_():
            return "" if resmi.web_simge(kimlik) else webuyg.bilgi_al(h["adres"]).get("simge", "")
        arka(is_, lambda simge: self.webOlustur(h["ad"], h["adres"], simge or "", h.get("alanlar", []), h["kimlik"]))

    @Slot(str, result=bool)
    def webKaldir(self, kimlik):
        sonuc = webuyg.kaldir(kimlik)
        self.yerelDegisti.emit()
        self.yukluDegisti.emit()
        return sonuc

    @Slot(str)
    def webAc(self, kimlik):
        if webuyg.kimlik_gecerli(kimlik):
            baslat_arka(["angora-webuyg", kimlik])


def _png_yap(veri):
    """ICO/JPEG/WebP/GIF → PNG (Qt resim eklentileri; arka iş parçacığında QImage güvenlidir)."""
    from PySide6.QtCore import QBuffer, QByteArray, QIODevice
    from PySide6.QtGui import QImage
    r = QImage()
    if not r.loadFromData(QByteArray(veri)) or r.isNull():
        return None, ""
    if r.width() > 256:
        from PySide6.QtCore import Qt
        r = r.scaled(256, 256, Qt.KeepAspectRatio, Qt.SmoothTransformation)
    b = QByteArray()
    tampon = QBuffer(b)
    tampon.open(QIODevice.WriteOnly)
    r.save(tampon, "PNG")
    return bytes(b.data()), "png"


def _harf_simgesi(ad):
    """Simgesi alınamayan site için yuvarlak köşeli renkli kare üstünde baş harf (256 px PNG)."""
    from PySide6.QtCore import QBuffer, QByteArray, QIODevice, Qt, QRectF
    from PySide6.QtGui import QImage, QPainter, QColor, QFont
    renkler = ["#0A84FF", "#30B158", "#FF9F0A", "#BF5AF2", "#FF375F", "#64D2FF", "#5E5CE6"]
    harf = (ad or "?").strip()[:1].upper() or "?"
    r = QImage(256, 256, QImage.Format_ARGB32)
    r.fill(Qt.transparent)
    p = QPainter(r)
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(QColor(renkler[sum(map(ord, ad or "?")) % len(renkler)]))
    p.setPen(Qt.NoPen)
    p.drawRoundedRect(QRectF(8, 8, 240, 240), 56, 56)
    p.setPen(QColor("white"))
    f = QFont("Inter")
    f.setPixelSize(140)
    f.setBold(True)
    p.setFont(f)
    p.drawText(QRectF(0, 0, 256, 256), Qt.AlignCenter, harf)
    p.end()
    b = QByteArray()
    tampon = QBuffer(b)
    tampon.open(QIODevice.WriteOnly)
    r.save(tampon, "PNG")
    return bytes(b.data())
