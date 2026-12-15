"""Mağaza arka ucu. QML'de 'Magaza'.

- Flathub: çevrimiçi arama + Flatpak kurulumu.
- Sistem uygulamaları: bilgisayarda kurulu (.deb / apt) uygulamalar da "Yüklü" sayfasında görünür ve AngoraOS'un
  parçası olmayanlar buradan kaldırılabilir.
- Harici .deb: Dosyalar'da çift tıklanan ya da pencereye sürüklenen paket, bağımlılıklarıyla kurulur.
Kök yetkisi gereken iki iş (paket-kur, paket-kaldir) angora-yonetici üzerinden, parola sorularak yapılır.
- Ebeveyn denetimi (malcontent): hesabın uygulama süzgeci kullanıcı kurulumuna izin vermiyorsa Flathub uygulaması
  `flatpak --user` ile KURULMAZ; `pkexec angora-yonetici flatpak-kur` ile yönetici (ebeveyn) parolası sorularak sisteme
  kurulur. Terminalden `flatpak install --user` denemesini flatpak'in kendisi aynı süzgeçle reddeder.
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess

from .araclar import calistir
from .servis import arka, cocuk_ortami

YONETICI = "/usr/lib/angora/angora-yonetici"
# Kaldırılamayanlar: AngoraOS'un kendi paketleri ve sistemin çalışması için gerekenler (asıl denetim angora-yonetici'de)
_KORUMALI = re.compile(r"^(angora(-.*)?|linux-image-.*|systemd.*|network-manager|kwin-wayland|firefox-esr|base-files)$")


def sistem_uygulamalari():
    """Kurulu sistem uygulamaları (Flatpak dışı): [{id, ad, ozet, paket, surum, korumali}].

    .desktop dosyasının sahibi olan paket tek bir dpkg -S çağrısıyla bulunur; paketi olmayan (elle kopyalanmış)
    girdiler listelenir ama kaldırılamaz.
    """
    from . import araclar
    uyglar = [u for u in araclar.uygulamalar()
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
    l = []
    for u in uyglar:
        paket = sahip.get(u["yol"], "")
        l.append({"id": u["id"], "ad": u["ad"], "ozet": u["aciklama"], "paket": paket,
                  "surum": surumler.get(paket, ""), "korumali": not paket or bool(_KORUMALI.match(paket))})
    return l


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
            'exec flatpak install --user -y --noninteractive flathub "$1"', "sh", kimlik]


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
    _k, kurulu = calistir(["dpkg-query", "-W", "-f=${db:Status-Status} ${Version}", a.get("Package", "")], zaman=10)
    kurulu = kurulu.split()
    try:
        boyut = int(a.get("Installed-Size", "0")) * 1024
    except ValueError:
        boyut = 0
    return {"yol": yol, "paket": a.get("Package", ""), "surum": a.get("Version", ""), "mimari": a.get("Architecture", ""),
            "yapimci": re.sub(r"\s*<[^>]*>", "", a.get("Maintainer", "")), "ozet": a.get("Description", ""),
            "boyut": boyut, "kurulu_surum": kurulu[1] if len(kurulu) == 2 and kurulu[0] == "installed" else ""}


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
    return {"yukle": "Uygulama yüklenemedi.", "kaldir": "Uygulama kaldırılamadı."}.get(islem, "Güncellemeler yüklenemedi.")


def _ozet(h):
    return {"id": h.get("app_id") or h.get("id") or "", "ad": h.get("name") or "", "ozet": h.get("summary") or "",
            "simge": h.get("icon") or "", "indirme": h.get("installs_last_month") or 0,
            "gelistirici": h.get("developer_name") or "", "dogrulanmis": bool(h.get("verification_verified")),
            "kategori": (h.get("main_categories") or [""])[0] if isinstance(h.get("main_categories"), list) else (h.get("main_categories") or "")}


class MagazaArka(QObject):
    sonuclar = Signal(str, "QVariantList")          # istek türü, liste
    kesfetKaynak = Signal(str)                      # cevrimici | yerel (önbellekteki katalog) | yok
    ulasilamadi = Signal(str)                       # istek türü (kat:<id>): Flathub'a ulaşılamadı
    ayrinti = Signal("QVariantMap")
    ilerleme = Signal(str, int, str)                # uygulama, yüzde, durum metni
    bitti = Signal(str, str, bool, str)             # uygulama, işlem, başarı, ileti
    yukluDegisti = Signal()
    sistemDegisti = Signal()
    debHazir = Signal("QVariantMap")                # .deb künyesi (onay penceresi için)

    def __init__(self):
        super().__init__()
        self._yuklu = {}
        self._sistem = []
        self._kuyruk = []
        self._surec = None
        self._yukluyu_oku()
        self._sistemi_oku()

    # ── Sistem uygulamaları ve harici .deb ─────────────────────
    def _sistemi_oku(self):
        arka(sistem_uygulamalari, self._sistem_geldi)

    def _sistem_geldi(self, l):
        self._sistem = l or []
        self.sistemDegisti.emit()

    sistemUygulamalari = Property("QVariantList", lambda s: s._sistem, notify=sistemDegisti)

    @Slot(result=str)
    def acilisDosyasi(self):
        """Mağaza bir .deb ile açıldıysa (Dosyalar'da çift tık) o dosyanın yolu."""
        for a in sys.argv[1:]:
            a = urllib.parse.unquote(a[7:]) if a.startswith("file://") else a
            if a.lower().endswith(".deb") and os.path.isfile(a):
                return os.path.abspath(a)
        return ""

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
        return kimlik in self._yuklu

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
        arka(is_, lambda l: self.sonuclar.emit("ara:" + sorgu, l or []))

    @Slot(str)
    def kategori(self, kat):
        def is_():
            try:
                return [_ozet(h) for h in _istek(f"/collection/category/{urllib.parse.quote(kat)}?page=1&per_page=40").get("hits", [])]
            except Exception as e:
                print("magaza: kategori alınamadı", e)
                return None
        arka(is_, lambda l: self.sonuclar.emit("kat:" + kat, l) if l is not None else self.ulasilamadi.emit("kat:" + kat))

    @Slot(result="QVariantList")
    def kategoriler(self):
        return [{"ad": a, "id": i} for a, i in KATEGORILER]

    @Slot(str)
    def ayrintiAl(self, kimlik):
        def is_():
            try:
                j = _istek("/appstream/" + urllib.parse.quote(kimlik))
            except Exception as e:
                print("magaza: ayrıntı alınamadı", e)
                return {"id": kimlik, "hata": True}
            gor = []
            for g in (j.get("screenshots") or [])[:6]:
                boyutlar = g.get("sizes") or {}
                if isinstance(boyutlar, dict) and boyutlar:
                    anahtar = sorted(boyutlar.keys(), key=lambda s: abs(int(s.split("x")[0]) - 1248) if "x" in s else 9999)[0]
                    gor.append(boyutlar[anahtar])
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
        self._kuyruga_ekle(kimlik, "yukle")

    @Slot(str)
    def kaldir(self, kimlik):
        self._kuyruga_ekle(kimlik, "kaldir")

    @Slot()
    def tumunuGuncelle(self):
        self._kuyruga_ekle("*", "guncelle")

    def _kuyruga_ekle(self, kimlik, islem):
        self._kuyruk.append((kimlik, islem))
        self.ilerleme.emit(kimlik, 0, "Sırada")
        if self._surec is None:
            self._sonraki()

    def _sonraki(self):
        if not self._kuyruk:
            self._surec = None
            return
        kimlik, islem = self._kuyruk.pop(0)
        yer = "--system" if self._yuklu.get(kimlik, {}).get("yer") == "system" else "--user"
        if islem == "yukle":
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
            komut = ["flatpak", "uninstall", yer, "-y", "--noninteractive", kimlik]
        elif islem == "deb-kur":
            komut = ["pkexec", YONETICI, "paket-kur", kimlik]
        elif islem == "paket-kaldir":
            komut = ["pkexec", YONETICI, "paket-kaldir", kimlik]
        else:
            komut = ["flatpak", "update", "--user", "-y", "--noninteractive"]
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.MergedChannels)
        from PySide6.QtCore import QProcessEnvironment
        ortam = QProcessEnvironment()
        for k, v in cocuk_ortami().items():
            ortam.insert(k, v)
        s.setProcessEnvironment(ortam)
        cikti = []

        def oku():
            metin = bytes(s.readAll()).decode(errors="replace")
            cikti.append(metin)
            yuzdeler = re.findall(r"(\d{1,3})%", metin)
            if yuzdeler:
                self.ilerleme.emit(kimlik, min(99, int(yuzdeler[-1])), {"yukle": "İndiriliyor…", "kaldir": "Kaldırılıyor…", "deb-kur": "Kuruluyor…",
                                                                         "paket-kaldir": "Kaldırılıyor…"}.get(islem, "Güncelleniyor…"))

        def son(kod, _durum):
            metin = "".join(cikti)
            basari = kod == 0 or (islem == "yukle" and "already installed" in metin)
            self.ilerleme.emit(kimlik, 100 if basari else 0, "")
            self.bitti.emit(kimlik, islem, basari, "" if basari else _hata_yazi(metin, islem))
            if basari and islem in ("yukle", "guncelle", "deb-kur"):
                from . import sesler
                sesler.cal("tamam")          # macOS App Store gibi: yükleme bitti sesi
            self._yukluyu_oku()
            if islem in ("deb-kur", "paket-kaldir"):
                self._sistemi_oku()
            self._surec = None
            self._sonraki()
        s.readyRead.connect(oku)
        s.finished.connect(son)
        self._surec = s
        bekleme = "Hazırlanıyor…"
        if komut[0] == "pkexec":
            bekleme = "Yönetici onayı bekleniyor…" if "flatpak-kur" in komut else "Parolanız bekleniyor…"
        self.ilerleme.emit(kimlik, 1, bekleme)
        s.start(komut[0], komut[1:])

    @Slot()
    def guncellemeleriDenetle(self):
        def is_():
            k, c = calistir(["flatpak", "remote-ls", "--user", "--updates", "--columns=application,name,version"], zaman=60)
            return [{"id": p[0], "ad": p[1], "surum": p[2] if len(p) > 2 else ""} for p in (s.split("\t") for s in c.splitlines()) if len(p) >= 2]
        arka(is_, lambda l: self.sonuclar.emit("guncelleme", l or []))

    @Slot(str)
    def ac(self, kimlik):
        from .servis import baslat_arka
        baslat_arka(["flatpak", "run", kimlik])
