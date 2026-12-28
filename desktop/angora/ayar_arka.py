"""Sistem Ayarları uygulamasının arka ucu (QML'de 'Ayar')."""
import configparser
import glob
import grp
import json
import os
import pwd
import re
import shutil

from PySide6.QtCore import QObject, Signal, Slot, Property

from . import araclar
from .araclar import calistir
from .servis import arka, yetkili

YONETICI = "/usr/lib/angora/angora-yonetici"


GUNCELLEME = "/usr/lib/angora/angora-guncelleme"
GUNCELLEME_DURUM = "/var/lib/angora/guncelleme/durum.json"
GUNCELLEME_ILERLEME = "/run/angora-guncelleme/ilerleme.json"
GUNCELLEME_AYAR = "/etc/angora/guncelleme.conf"
# Açılışa özgü işaretler (/run: yeniden başlayınca silinir); angora-guncelleme yeniden_gerekli() ile aynı
GUNCELLEME_YENIDEN = ("/run/angora-guncelleme/yeniden-baslat", "/run/reboot-required")


def _oku(yol, varsayilan=""):
    """Küçük sysfs dosyası; okunamazsa varsayılan."""
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return varsayilan


def _json_oku(yol):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _guncelleme_ayarlari():
    a = {"DENETLE": "1", "GUVENLIK": "1", "OTOMATIK": "0"}
    try:
        for s in open(GUNCELLEME_AYAR, encoding="utf-8"):
            m = re.match(r"^\s*([A-Z_]+)\s*=\s*(\S*)", s)
            if m:
                a[m.group(1)] = m.group(2)
    except OSError:
        pass
    return {"denetle": a["DENETLE"] == "1", "guvenlik": a["GUVENLIK"] == "1", "otomatik": a["OTOMATIK"] == "1",
            # AngoraOS Mobile (angora/mobil_guncelleme.py): Wi-Fi + şarjda kendiliğinden indir, gece kur
            "indir": a.get("INDIR", "1") == "1", "gece": a.get("GECE", "0") == "1"}


def _flatpak_guncellemeleri(yerler=("--user", "--system")):
    """Flathub uygulamalarının bekleyen güncellemeleri (kullanıcı + sistem kurulumu): [{ad, yeni, eski}]."""
    if not shutil.which("flatpak"):
        return []
    l, gorulen = [], set()
    for yer in yerler:
        k, c = calistir(["flatpak", "remote-ls", yer, "--updates", "--app", "--columns=application,name,version"], zaman=120)
        if k != 0:
            continue
        for s in c.splitlines():
            p = s.split("\t")
            if len(p) >= 2 and p[0] not in gorulen:
                gorulen.add(p[0])
                l.append({"ad": p[1] or p[0], "yeni": p[2] if len(p) > 2 else "", "eski": "", "magaza": True})
    return l


def _otomatik_giris_kullanicisi():
    """SDDM [Autologin] User= (sddm.conf.d dosyaları ada göre sırayla okunur, sonuncusu geçerli)."""
    kul = ""
    for y in ["/etc/sddm.conf"] + sorted(glob.glob("/etc/sddm.conf.d/*.conf")):
        c = configparser.ConfigParser(strict=False, interpolation=None)
        try:
            c.read(y, encoding="utf-8")
        except (configparser.Error, OSError):
            continue
        if c.has_option("Autologin", "User"):
            kul = c.get("Autologin", "User").strip()
    return kul
VARSAYILAN_TURLER = [
    ("web", "İnternet tarayıcısı", ["x-scheme-handler/http", "x-scheme-handler/https", "text/html"], "WebBrowser"),
    ("eposta", "E‑posta", ["x-scheme-handler/mailto"], "Email"),
    ("metin", "Metin düzenleyici", ["text/plain"], "TextEditor"),
    ("resim", "Fotoğraf görüntüleyici", ["image/png", "image/jpeg", "image/webp", "image/gif"], "Viewer"),
    ("video", "Video oynatıcı", ["video/mp4", "video/x-matroska", "video/webm"], "Video"),
    ("muzik", "Müzik çalar", ["audio/mpeg", "audio/flac", "audio/ogg"], "Audio"),
    ("pdf", "PDF görüntüleyici", ["application/pdf"], "Viewer"),
    ("klasor", "Dosya yöneticisi", ["inode/directory"], "FileManager"),
]


def _kwinrc_yaz(bolum, degerler):
    yol = os.path.expanduser("~/.config/kwinrc")
    c = configparser.RawConfigParser(strict=False)
    c.optionxform = str
    c.read(yol)
    if not c.has_section(bolum):
        c.add_section(bolum)
    for k, v in degerler.items():
        c.set(bolum, k, str(v))
    with open(yol, "w") as f:
        c.write(f, space_around_delimiters=False)
    calistir(["dbus-send", "--session", "--type=signal", "/KWin", "org.kde.KWin.reloadConfig"])


def _kwinrc_oku(bolum, anahtar, varsayilan=""):
    c = configparser.RawConfigParser(strict=False)
    c.optionxform = str
    for yol in ("/etc/xdg/kwinrc", os.path.expanduser("~/.config/kwinrc")):
        c.read(yol)
    return c.get(bolum, anahtar, fallback=varsayilan)


class AyarArka(QObject):
    depolamaHazir = Signal("QVariantMap")
    kalintiHazir = Signal("QVariantMap")       # {paketler, cekirdekler, paketBoyut, onbellek, ayarKalan, toplam}
    temizlikBitti = Signal(bool, str)          # (başarılı, iletisi)
    guncellemeDurumu = Signal(str, "QVariantList")    # durum: denetleniyor/hazir/guncel/yukleniyor/bitti/hata
    guncellemeBilgisi = Signal("QVariantMap")          # guncellemeBilgi() ile aynı yapı; işlem bitince gelir
    kullanicilarHazir = Signal("QVariantList")
    sonuc = Signal(str, bool, str)

    # NitroDrop (Ayarlar → NitroDrop): angora-drop hizmetinin istemcisi, ilk erişimde oluşur
    def _drop(self):
        from . import drop_arka
        return drop_arka.ortak(self)

    drop = Property(QObject, _drop, constant=True)

    # ── Varsayılan uygulamalar (Windows'taki gibi) ─────────────
    @Slot(result="QVariantList")
    def varsayilanlar(self):
        uyglar = araclar.uygulamalar(gizlileri_de=True)
        liste = []
        for kimlik, ad, mimeler, kategori in VARSAYILAN_TURLER:
            k, c = calistir(["xdg-mime", "query", "default", mimeler[0]])
            secili = c.strip().removesuffix(".desktop")
            adaylar = [{"id": u["id"], "ad": u["ad"], "simge": u["simge"]} for u in uyglar
                       if (set(mimeler) & set(u.get("mime", []))) and not (u["gizli"] and u["id"] != secili)]
            liste.append({"tur": kimlik, "ad": ad, "secili": secili, "adaylar": adaylar})
        return liste

    @Slot(str, str)
    def varsayilanYap(self, tur, uygulama):
        for kimlik, _, mimeler, _ in VARSAYILAN_TURLER:
            if kimlik == tur:
                calistir(["xdg-mime", "default", uygulama + ".desktop", *mimeler])
                if tur == "web":
                    calistir(["xdg-settings", "set", "default-web-browser", uygulama + ".desktop"])

    # ── Başlangıç uygulamaları (Windows: Başlangıç, macOS: Giriş Öğeleri) ──
    @Slot(result="QVariantList")
    def baslangicOgeleri(self):
        d = os.path.expanduser("~/.config/autostart")
        liste = []
        for yol in sorted(glob.glob(os.path.join(d, "*.desktop"))):
            u = araclar.masaustu_oku(yol)
            if not u:
                continue
            c = configparser.RawConfigParser(strict=False, interpolation=None)
            c.optionxform = str
            c.read(yol)
            acik = c.get("Desktop Entry", "Hidden", fallback="false") != "true" and \
                c.get("Desktop Entry", "X-GNOME-Autostart-enabled", fallback="true") != "false"
            liste.append({"id": u["id"], "ad": u["ad"], "simge": u["simge"], "acik": acik, "yol": yol})
        return liste

    @Slot(str)
    def baslangicaEkle(self, kimlik):
        for u in araclar.uygulamalar(gizlileri_de=True):
            if u["id"] == kimlik:
                d = os.path.expanduser("~/.config/autostart")
                os.makedirs(d, exist_ok=True)
                shutil.copy(u["yol"], os.path.join(d, kimlik + ".desktop"))

    @Slot(str, bool)
    def baslangicAyarla(self, yol, acik):
        with open(yol, encoding="utf-8") as f:
            satirlar = [s for s in f if not s.startswith("Hidden=")]
        with open(yol, "w", encoding="utf-8") as f:
            for s in satirlar:
                f.write(s)
                if s.strip() == "[Desktop Entry]":
                    f.write(f"Hidden={'false' if acik else 'true'}\n")

    @Slot(str)
    def baslangictanKaldir(self, yol):
        if yol.startswith(os.path.expanduser("~/.config/autostart/")):
            os.remove(yol)

    # ── Depolama ───────────────────────────────────────────────
    @Slot()
    def depolamaHesapla(self):
        def is_():
            t = shutil.disk_usage("/")
            ev = os.path.expanduser("~")
            bolumler = []
            for ad, alt, renk in (("Belgeler", "Belgeler", "#0A84FF"), ("İndirilenler", "İndirilenler", "#30D158"),
                                  ("Resimler", "Resimler", "#FF9F0A"), ("Müzik", "Müzik", "#FF375F"),
                                  ("Videolar", "Videolar", "#BF5AF2"), ("Masaüstü", "Masaüstü", "#64D2FF")):
                k, c = calistir(["du", "-sb", os.path.join(ev, alt)], zaman=60)
                b = int(c.split()[0]) if k == 0 and c.strip() else 0
                bolumler.append({"ad": ad, "boyut": b, "renk": renk})
            k, c = calistir(["du", "-sb", os.path.expanduser("~/.local/share/flatpak"), "/var/lib/flatpak"], zaman=60)
            uyg = sum(int(s.split()[0]) for s in c.splitlines() if s.split() and s.split()[0].isdigit())
            k, c = calistir(["du", "-sb", "/usr"], zaman=90)
            sistem = int(c.split()[0]) if c.strip() and c.split()[0].isdigit() else 0
            bolumler.append({"ad": "Uygulamalar", "boyut": uyg, "renk": "#FFD60A"})
            bolumler.append({"ad": "Sistem", "boyut": sistem, "renk": "#8E8E93"})
            k, c = calistir(["du", "-sb", os.path.expanduser("~/.local/share/Trash")], zaman=30)
            cop = int(c.split()[0]) if k == 0 and c.strip() else 0
            return {"toplam": t.total, "kullanilan": t.used, "bos": t.free, "bolumler": bolumler, "cop": cop}
        arka(is_, lambda d: self.depolamaHazir.emit(d or {}))

    # ── Depolama → Sistem kalıntıları (forum #48) ──────────────
    @Slot()
    def kalintiHesapla(self):
        """Kök yetkisi gerekmeden ölçülür: apt -s autoremove (benzetim), indirilmiş paket önbelleği ve kaldırılıp
        ayar dosyası kalmış paketler. Silme işi kalintiTemizle'de, parola sorularak angora-yonetici temizle ile."""
        arka(kalinti_olc, lambda d: self.kalintiHazir.emit(d or {}))

    @Slot()
    def kalintiTemizle(self):
        def is_():
            k, c = calistir(yetkili([YONETICI, "temizle"]), zaman=1800)
            return k, c
        def bitti(r):
            k, c = r if r else (1, "")
            if k == 0:
                self.temizlikBitti.emit(True, "Sistem kalıntıları temizlendi.")
            elif k in (126, 127):
                self.temizlikBitti.emit(False, "")          # parola penceresi kapatıldı
            else:
                son = [x for x in (c or "").splitlines() if x.strip()]
                self.temizlikBitti.emit(False, son[-1] if son else "Temizlik tamamlanamadı.")
            self.kalintiHesapla()
        arka(is_, bitti)

    # ── Hakkında: donanım listesi (angora-donanim rapor) ───────
    donanimHazir = Signal("QVariantList")

    @Slot()
    def donanimOku(self):
        """[{etiket, deger}]: "Ekran kartı" → "NVIDIA GeForce RTX 4050 Laptop GPU, 6 GB". Okunamayan satır gelmez."""
        def is_():
            k, c = calistir(["/usr/lib/angora/angora-donanim", "rapor"], zaman=30)
            try:
                return json.loads(c) if k == 0 else []
            except ValueError:
                return []
        arka(is_, lambda l: self.donanimHazir.emit(l or []))

    # ── Güç ────────────────────────────────────────────────────
    @Slot(result=str)
    def gucModu(self):
        k, c = calistir(["powerprofilesctl", "get"])
        return c.strip() if k == 0 else ""

    @Slot(str)
    def gucModuAyarla(self, mod):
        arka(lambda: calistir(["powerprofilesctl", "set", mod]))

    @Slot(result="QVariantList")
    def gucModlari(self):
        """Bu bilgisayarda kullanılabilen güç modları (power-profiles-daemon); hizmet yoksa boş."""
        k, c = calistir(["powerprofilesctl", "list"], zaman=5)
        if k != 0:
            return []
        return [m for m in ("power-saver", "balanced", "performance") if re.search(r"^\s*\*?\s*" + m + r":", c, re.M)]

    # ── Pil sağlığı (Ayarlar → Pil) ────────────────────────────
    @staticmethod
    def _pil_yolu():
        """Bilgisayarın kendi pili (fare/kulaklık gibi "Device" kapsamlı piller hariç); yoksa ""."""
        for yol in sorted(glob.glob("/sys/class/power_supply/*")):
            if _oku(yol + "/type") == "Battery" and _oku(yol + "/scope") != "Device" and _oku(yol + "/present", "1") == "1":
                return yol
        return ""

    @Slot(result="QVariantMap")
    def pilBilgi(self):
        """Gerçek sysfs / upower verisi; okunamayan alan sözlüğe hiç girmez (arayüz o satırı göstermez).
        saglik: tam şarj kapasitesinin tasarım kapasitesine oranı (%), dongu: şarj döngüsü, uretici, model, kimya,
        sinir: şarjın durduğu yüzde (yalnız donanım destekliyorsa), gecmis: son 24 saatin [[zaman, yüzde], …]."""
        yol = self._pil_yolu()
        if not yol:
            return {}
        b = {}
        for tam, tasarim in (("energy_full", "energy_full_design"), ("charge_full", "charge_full_design")):
            try:
                t, d = int(_oku(yol + "/" + tam)), int(_oku(yol + "/" + tasarim))
            except ValueError:
                continue
            if t > 0 and d > 0:
                b["saglik"] = min(100, round(t * 100 / d))
                if tam == "energy_full":       # µWh → Wh
                    b["kapasite"], b["tasarim"] = round(t / 1e6, 1), round(d / 1e6, 1)
                break
        try:
            dongu = int(_oku(yol + "/cycle_count"))
            if dongu > 0:                       # 0: sürücü döngüyü bildirmiyor
                b["dongu"] = dongu
        except ValueError:
            pass
        for anahtar, dosya in (("uretici", "manufacturer"), ("model", "model_name")):
            v = _oku(yol + "/" + dosya)
            if v and v.lower() not in ("unknown", "none"):
                b[anahtar] = v
        kimya = {"Li-ion": "Lityum iyon", "Li-poly": "Lityum polimer", "LiFe": "Lityum demir fosfat",
                 "NiMH": "Nikel metal hidrür", "NiCd": "Nikel kadmiyum"}.get(_oku(yol + "/technology"))
        if kimya:
            b["kimya"] = kimya
        sinir = yol + "/charge_control_end_threshold"
        if os.path.exists(sinir):
            try:
                b["sinir"] = int(_oku(sinir))
            except ValueError:
                pass
        b["gecmis"] = self._pil_gecmisi()
        return b

    @staticmethod
    def _pil_gecmisi():
        """upower'ın kaydettiği şarj geçmişi (/var/lib/upower/history-charge-*.dat): son 24 saat."""
        import time
        dosyalar = [d for d in glob.glob("/var/lib/upower/history-charge-*.dat") if "generic_id" not in d]
        if not dosyalar:
            return []
        son = max(dosyalar, key=lambda d: os.path.getmtime(d))
        sinir = time.time() - 86400
        l = []
        try:
            with open(son, encoding="utf-8", errors="replace") as f:
                for s in f:
                    p = s.split("\t")
                    if len(p) >= 2:
                        try:
                            z, y = int(p[0]), float(p[1])
                        except ValueError:
                            continue
                        if z >= sinir and 0 <= y <= 100:
                            l.append([z, round(y)])
        except OSError:
            return []
        return l if len(l) >= 2 else []

    @Slot(bool)
    def sarjSiniriAyarla(self, ac):
        """Şarjı %80'de durdur (pil ömrünü uzatır); kalıcıdır (udev kuralı), yönetici izni ister."""
        arka(lambda: calistir(yetkili([YONETICI, "sarj-siniri", "80" if ac else "100"]), zaman=60),
             lambda r: self.sonuc.emit("sarj", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Yönetici izni verilmedi.")))

    # ── USB kipi (AngoraOS Mobile): Yalnızca şarj / Tanılama portu (usb_modu.py) ──
    @Slot(result="QVariantMap")
    def usbBilgi(self):
        from . import usb_modu
        return usb_modu.bilgi()

    @Slot(str)
    def usbModuAyarla(self, kip):
        """Sonuç sonuc("usb", başarı, ileti) ile gelir."""
        from . import usb_modu
        arka(lambda: usb_modu.ayarla(kip),
             lambda r: self.sonuc.emit("usb", bool(r and r[0]), (r[1] if r else "") or ("" if r and r[0] else "Değiştirilemedi.")))

    # ── Güç düğmesi (systemd-logind HandlePowerKey) ────────────
    @Slot(result=str)
    def gucDugmesi(self):
        k, c = calistir(["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1",
                         "org.freedesktop.login1.Manager", "HandlePowerKey"], zaman=5)
        m = re.search(r'"([\w-]+)"', c) if k == 0 else None
        return m.group(1) if m else ""

    @Slot(str)
    def gucDugmesiAyarla(self, eylem):
        arka(lambda: calistir(yetkili([YONETICI, "guc-dugmesi", eylem]), zaman=60),
             lambda r: self.sonuc.emit("gucdugmesi", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Yönetici izni verilmedi.")))

    # ── Kapak (systemd-logind HandleLidSwitch; yalnız kapağı olan bilgisayarlarda) ──
    @Slot(result=str)
    def kapak(self):
        """Kapak kapanınca yapılacak iş ("suspend", "lock", "ignore"…); kapak yoksa (masaüstü bilgisayar) ""."""
        if not (glob.glob("/proc/acpi/button/lid/*") or glob.glob("/sys/bus/acpi/devices/PNP0C0D*")):
            return ""
        k, c = calistir(["busctl", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1",
                         "org.freedesktop.login1.Manager", "HandleLidSwitch"], zaman=5)
        m = re.search(r'"([\w-]+)"', c) if k == 0 else None
        return m.group(1) if m else ""

    @Slot(str)
    def kapakAyarla(self, eylem):
        arka(lambda: calistir(yetkili([YONETICI, "kapak", eylem]), zaman=60),
             lambda r: self.sonuc.emit("kapak", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Yönetici izni verilmedi.")))

    # ── Hafif kip (angora/hafif.py): kullanıcı parçası Sistem.ayarla("hafif_kip"), sistem parçası burada ──
    @Slot(result="QVariantMap")
    def hafifBilgi(self):
        """ram: MiB, onerilir: ≤ 4 GB, sistem: zram/hizmet parçası açık mı (/etc/angora/hafif-kip)."""
        from . import hafif
        mb = hafif.ram_mb()
        return {"ram": mb, "onerilir": hafif.onerilir(mb), "sistem": hafif.sistem_acik_mi()}

    @Slot(bool)
    def hafifKipAyarla(self, ac):
        """zram boyutu, Flatpak güncelleme sıklığı, cups-browsed; yönetici izni ister. Sonuç sonuc("hafif", …)."""
        from . import hafif
        if hafif.sistem_acik_mi() == bool(ac):
            self.sonuc.emit("hafif", True, "")
            return
        arka(lambda: calistir(yetkili([YONETICI, "hafif-kip", "1" if ac else "0"]), zaman=120),
             lambda r: self.sonuc.emit("hafif", bool(r) and r[0] == 0,
                                       "" if r and r[0] == 0 else ((r[1].strip() if r else "") or "Yönetici izni verilmedi.")))

    # ── Wake-on-LAN (kablolu ağ kartı destekliyorsa) ───────────
    @Slot(result="QVariantList")
    def agdanUyandirma(self):
        """[{arabirim, baglanti, acik}]: bilgisayarı uyandırabilen (power/wakeup) ve bir NetworkManager bağlantısı
        olan kablolu kartlar. Ayar o bağlantının 802-3-ethernet.wake-on-lan özelliğindedir."""
        k, c = calistir(["nmcli", "-t", "-f", "DEVICE,TYPE,CONNECTION", "device"], zaman=5)
        l = []
        for s in c.splitlines() if k == 0 else []:
            p = re.split(r"(?<!\\):", s)
            if len(p) < 3 or p[1] != "ethernet" or not p[2]:
                continue
            if not os.path.exists(f"/sys/class/net/{p[0]}/device/power/wakeup"):
                continue
            baglanti = p[2].replace("\\:", ":")
            k2, c2 = calistir(["nmcli", "-g", "802-3-ethernet.wake-on-lan", "connection", "show", baglanti], zaman=5)
            if k2 != 0:
                continue
            l.append({"arabirim": p[0], "baglanti": baglanti, "acik": "magic" in c2})
        return l

    @Slot(str, bool)
    def agdanUyandirmaAyarla(self, baglanti, ac):
        def is_():
            r = calistir(["nmcli", "connection", "modify", baglanti, "802-3-ethernet.wake-on-lan",
                          "magic" if ac else "ignore"], zaman=30)
            return r
        arka(is_, lambda r: self.sonuc.emit("wol", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Değiştirilemedi.")))

    @Slot(result=int)
    def ekranKapanma(self):
        return int(_kwinrc_oku("Angora", "EkranKapanma", "600"))

    @Slot(int)
    def ekranKapanmaAyarla(self, saniye):
        _kwinrc_yaz("Angora", {"EkranKapanma": saniye})
        araclar_ayar = araclar.ayar_oku()
        araclar_ayar["ekran_kapanma"] = saniye
        araclar.ayar_yaz(araclar_ayar)

    # ── Gece ışığı (KWin) ──────────────────────────────────────
    @Slot(result="QVariantMap")
    def geceIsigi(self):
        return {"acik": _kwinrc_oku("NightColor", "Active", "false") == "true",
                "sicaklik": int(_kwinrc_oku("NightColor", "NightTemperature", "4200")),
                "mod": _kwinrc_oku("NightColor", "Mode", "Automatic")}

    @Slot(bool, int)
    def geceIsigiAyarla(self, acik, sicaklik):
        _kwinrc_yaz("NightColor", {"Active": "true" if acik else "false", "NightTemperature": sicaklik,
                                   "Mode": "Constant" if acik else "Automatic"})

    # ── Fare / dokunmatik yüzey (KWin InputDevice D-Bus) ───────
    def _aygitlar(self):
        k, c = calistir(["busctl", "--user", "get-property", "org.kde.KWin", "/org/kde/KWin/InputDevice",
                         "org.kde.KWin.InputDeviceManager", "devicesSysNames"])
        return re.findall(r'"(event\d+)"', c)

    @Slot(str, "QVariant")
    def girdiAyarla(self, ozellik, deger):
        """ozellik: pointerAcceleration (-1..1), naturalScroll, tapToClick, leftHanded"""
        if hasattr(deger, "toVariant"):
            deger = deger.toVariant()
        tur = "b" if isinstance(deger, bool) else "d"
        d = ("true" if deger else "false") if tur == "b" else str(float(deger))

        def is_():
            for a in self._aygitlar():
                calistir(["busctl", "--user", "set-property", "org.kde.KWin", f"/org/kde/KWin/InputDevice/{a}",
                          "org.kde.KWin.InputDevice", ozellik, tur, d])
        arka(is_)
        a = araclar.ayar_oku()
        a["girdi_" + ozellik] = deger
        araclar.ayar_yaz(a)

    @Slot(result=bool)
    def dokunmatikVar(self):
        return any(calistir(["busctl", "--user", "get-property", "org.kde.KWin", f"/org/kde/KWin/InputDevice/{a}",
                             "org.kde.KWin.InputDevice", "touchpad"])[1].strip() == "b true" for a in self._aygitlar())

    # ── Kullanıcılar ───────────────────────────────────────────
    @Slot()
    def kullanicilariOku(self):
        def is_():
            yoneticiler = set(grp.getgrnam("sudo").gr_mem) if "sudo" in [g.gr_name for g in grp.getgrall()] else set()
            return [{"ad": p.pw_name, "tamAd": p.pw_gecos.split(",")[0] or p.pw_name, "yonetici": p.pw_name in yoneticiler,
                     "ben": p.pw_uid == os.getuid(), "ev": p.pw_dir}
                    for p in pwd.getpwall() if 1000 <= p.pw_uid < 60000 and p.pw_shell not in ("/usr/sbin/nologin", "/bin/false")]
        arka(is_, lambda l: self.kullanicilarHazir.emit(l or []))

    @Slot(str, str, str, bool)
    def kullaniciEkle(self, ad, tamAd, parola, yonetici):
        arka(lambda: calistir(yetkili([YONETICI, "kullanici-ekle", ad, tamAd, "1" if yonetici else "0"]),
                              girdi=parola + "\n", zaman=120),
             lambda r: (self.sonuc.emit("kullanici", r[0] == 0, r[1].strip()), self.kullanicilariOku()))

    # Ayarlar araması: bölme dosyalarındaki satır başlıkları (baslik: "…") — elle tutulan liste eskimesin diye
    @Slot(str, result="QVariantMap")
    def aramaMetinleri(self, dizin):
        if dizin.startswith("file://"):
            from urllib.parse import unquote
            dizin = unquote(dizin[7:])
        sonuc = {}
        for y in glob.glob(os.path.join(dizin, "*.qml")):
            try:
                with open(y, encoding="utf-8") as f:
                    metin = f.read()
            except OSError:
                continue
            adlar = []
            for m in re.finditer(r'\b(?:baslik|yazi):\s*"([^"\\]{3,60})"', metin):
                s = m.group(1).strip()
                if s and s not in adlar and "%" not in s:
                    adlar.append(s)
            sonuc[os.path.splitext(os.path.basename(y))[0]] = adlar
        return sonuc

    # Otomatik giriş (SDDM): yalnız kendi hesabı için açılıp kapatılır
    @Slot(result=bool)
    def otomatikGiris(self):
        return _otomatik_giris_kullanicisi() == pwd.getpwuid(os.getuid()).pw_name

    @Slot(bool)
    def otomatikGirisAyarla(self, ac):
        ad = pwd.getpwuid(os.getuid()).pw_name
        arka(lambda: calistir(yetkili([YONETICI, "otomatik-giris", ad, "1" if ac else "0"]), zaman=120),
             lambda r: self.sonuc.emit("otomatik", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Yönetici izni verilmedi.")))

    # Güvenlik duvarı (ufw): -1 kurulu değil, 0 kapalı, 1 açık. Durum herkesçe okunur.
    @Slot(result=int)
    def guvenlikDuvari(self):
        if not shutil.which("ufw") and not os.path.exists("/usr/sbin/ufw"):
            return -1
        try:
            with open("/etc/ufw/ufw.conf", encoding="utf-8") as f:
                for s in f:
                    if s.strip().startswith("ENABLED="):
                        return 1 if s.split("=", 1)[1].strip().strip("\"'").lower() == "yes" else 0
        except OSError:
            return -1
        return 0

    @Slot(bool)
    def guvenlikDuvariAyarla(self, ac):
        arka(lambda: calistir(yetkili([YONETICI, "guvenlik-duvari", "1" if ac else "0"]), zaman=60),
             lambda r: self.sonuc.emit("duvar", r[0] == 0, "" if r[0] == 0 else (r[1].strip() or "Yönetici izni verilmedi.")))

    @Slot(str)
    def kullaniciSil(self, ad):
        arka(lambda: calistir(yetkili([YONETICI, "kullanici-sil", ad]), zaman=120),
             lambda r: (self.sonuc.emit("kullanicisil", r[0] == 0, r[1].strip()), self.kullanicilariOku()))

    @Slot(result=str)
    def avatar(self):
        for y in (os.path.expanduser("~/.face"), f"/var/lib/AccountsService/icons/{pwd.getpwuid(os.getuid()).pw_name}"):
            if os.path.exists(y):
                return y
        return ""

    @Slot(result=str)
    def memoji(self):
        """Hesap resmi yoksa gösterilecek Memoji (kilit ekranıyla aynı kural)."""
        from .kilit_arka import memoji_resmi
        return memoji_resmi()

    @Slot(str)
    def avatarAyarla(self, yol):
        if yol.startswith("file://"):
            yol = yol[7:]
        shutil.copy(yol, os.path.expanduser("~/.face"))
        araclar.giris_esitle()

    @Slot(str)
    def tamAdAyarla(self, ad):
        arka(lambda: calistir(["chfn", "-f", ad], zaman=30))

    # ── Yazılım güncelleme ─────────────────────────────────────
    # Arka uç /usr/lib/angora/angora-guncelleme (kök). Denetim sonucu ve yükleme ilerlemesi herkesçe okunabilen
    # dosyalardadır; bölme açılınca anında okunur. Yükleme systemd hizmetinde sürer (Ayarlar kapansa da yarıda kalmaz).
    _kullanici_magaza = ()      # kullanıcının Mağaza'dan (--user) kurduğu uygulamaların bekleyen güncellemeleri

    @Slot(result="QVariantMap")
    def guncellemeBilgi(self):
        """{canli, destek, durum, ilerleme, ayarlar, kullaniciMagaza} (alanlar: desktop/bin/angora-guncelleme)."""
        b = {"canli": os.path.isdir("/run/live/medium"), "destek": os.path.exists(GUNCELLEME),
             "durum": _json_oku(GUNCELLEME_DURUM), "ilerleme": _json_oku(GUNCELLEME_ILERLEME),
             "ayarlar": _guncelleme_ayarlari(), "kullaniciMagaza": list(self._kullanici_magaza)}
        if os.path.exists("/etc/angora-mobil"):     # mobil: kurulum için pil koşulu (≥ %50) ekranda gösterilir
            from angora import mobil_guncelleme
            b["pil"] = mobil_guncelleme.pil()
            b["pilSinir"] = mobil_guncelleme.PIL_SINIR
        # durum.json kalıcıdır: içindeki "yeniden" önceki açılıştan kalmış olabilir, yeniden başlattıktan sonra da
        # "Yeniden başlatma gerekiyor" görünürdü. Geçerli bilgi yalnız /run'daki işaretlerdir.
        b["durum"] = dict(b["durum"] or {}, yeniden=any(os.path.exists(y) for y in GUNCELLEME_YENIDEN))
        return b

    def _bilgi_gonder(self, r):
        self.guncellemeBilgisi.emit(r or self.guncellemeBilgi())

    @Slot()
    def guncellemeDenetle(self):
        def is_():
            # Parolasız (polkit kuralı: 50-angora-guncelleme.rules); kural yoksa yönetici onayıyla
            k, _ = calistir(["systemctl", "start", "angora-guncelleme-denetle.service"], zaman=900)
            if k != 0:
                calistir(yetkili([GUNCELLEME, "denetle"]), zaman=900)
            self._kullanici_magaza = tuple(_flatpak_guncellemeleri(("--user",)))
            return self.guncellemeBilgi()
        arka(is_, self._bilgi_gonder)

    @Slot()
    def guncellemeYukle(self):
        def is_():
            import time
            d = _json_oku(GUNCELLEME_DURUM)
            sistemde = (d.get("angora", {}).get("sayi", 0) + d.get("sistem", {}).get("sayi", 0)
                        + len(d.get("magaza", [])) + len(d.get("aygit", [])))
            if sistemde or not self._kullanici_magaza:
                k, _ = calistir(yetkili([GUNCELLEME, "baslat"]), zaman=300)
                if k != 0:          # parola penceresi kapatıldı
                    return dict(self.guncellemeBilgi(), iptal=True)
                bas = time.time()
                while True:
                    time.sleep(2)
                    if not _json_oku(GUNCELLEME_ILERLEME).get("calisiyor"):
                        break
                    if time.time() - bas > 20 and calistir(["systemctl", "is-active", "angora-guncelleme-yukle.service"])[1].strip() \
                            not in ("active", "activating"):
                        break
            if self._kullanici_magaza and shutil.which("flatpak"):
                calistir(["flatpak", "update", "--user", "-y", "--noninteractive"], zaman=3600)
                self._kullanici_magaza = tuple(_flatpak_guncellemeleri(("--user",)))
            return dict(self.guncellemeBilgi(), kullaniciBitti=True)
        arka(is_, self._bilgi_gonder)

    @Slot(str)
    def guncellemeYukselt(self, hedef):
        """Yeni sürüme yükselt (ör. "0.8"). Pil/disk engeli ya da hata ilerleme dosyasındaki "hata"da gelir."""
        def is_():
            import time
            k, _ = calistir(yetkili([GUNCELLEME, "baslat", "--yukselt", hedef]), zaman=300)
            if k != 0:          # parola penceresi kapatıldı
                return dict(self.guncellemeBilgi(), iptal=True)
            bas = time.time()
            while True:
                time.sleep(2)
                if not _json_oku(GUNCELLEME_ILERLEME).get("calisiyor"):
                    break
                if time.time() - bas > 20 and calistir(["systemctl", "is-active", "angora-guncelleme-yukle.service"])[1].strip() \
                        not in ("active", "activating"):
                    break
            return self.guncellemeBilgi()
        arka(is_, self._bilgi_gonder)

    @Slot(str, bool)
    def guncellemeAyarla(self, anahtar, acik):
        """anahtar: denetle | guvenlik | otomatik (yönetici parolası ister)."""
        arka(lambda: (calistir(yetkili([GUNCELLEME, "ayar", anahtar, "1" if acik else "0"]), zaman=120),
                      self.guncellemeBilgi())[1], self._bilgi_gonder)

    @Slot()
    def guncellemeKur(self):
        """AngoraOS Mobile: indirilmiş güncellemeyi kurmak için tablet Angora Kurtarma'yla yeniden başlar.
        Engel (pil, kurtarma, disk) varsa hiçbir şey değişmez; neden ilerleme dosyasındaki "hata"da gelir."""
        arka(lambda: (calistir(yetkili([GUNCELLEME, "kur"]), zaman=120), self.guncellemeBilgi())[1], self._bilgi_gonder)

    @Slot(bool)
    def guncellemeGece(self, acik):
        """AngoraOS Mobile: "Bu Gece Yükle" (bir kerelik; gece 02.00–05.00, şarjda ve pil ≥ %50)."""
        arka(lambda: (calistir(yetkili([GUNCELLEME, "gece", "1" if acik else "0"]), zaman=60), self.guncellemeBilgi())[1],
             self._bilgi_gonder)

    # ── Dil, bölge ─────────────────────────────────────────────
    @Slot(result=str)
    def dil(self):
        """Oturumun dili; ortamda yoksa sistemin yerel ayarı. Okunamazsa "" (arayüz "Bilinmiyor" gösterir)."""
        if os.environ.get("LANG"):
            return os.environ["LANG"]
        for yol in ("/etc/locale.conf", "/etc/default/locale"):
            try:
                m = re.search(r'^LANG="?([^"\n]+)', open(yol).read(), re.M)
                if m:
                    return m.group(1).strip()
            except OSError:
                pass
        return ""

    # ── Kök disk: ad (model/etiket) ve şifreleme (LUKS) ────────
    @Slot(result="QVariantMap")
    def kokDisk(self):
        """/ dosya sisteminin bulunduğu disk: lsblk -s ile ataları (bölüm → crypt → disk) gezilir.
        bilinen=False ise okunamadı; arayüz uydurma ad yerine "—" gösterir."""
        k, kaynak = calistir(["findmnt", "-n", "-o", "SOURCE", "/"], zaman=5)
        kaynak = kaynak.strip().split("[")[0]
        if k != 0 or not kaynak.startswith("/dev/"):
            return {"bilinen": False, "ad": "", "sifreli": False}
        k, c = calistir(["lsblk", "-J", "-s", "-o", "NAME,TYPE,MODEL,LABEL,VENDOR,SIZE", kaynak], zaman=5)
        try:
            agac = json.loads(c)["blockdevices"]
        except (ValueError, KeyError, TypeError):
            return {"bilinen": False, "ad": "", "sifreli": False}
        aygitlar = []

        def gez(l):
            for a in l or []:
                aygitlar.append(a)
                gez(a.get("children"))
        gez(agac)
        sifreli = any((a.get("type") or "") == "crypt" for a in aygitlar)
        disk = next((a for a in aygitlar if a.get("type") == "disk"), {})
        model = (disk.get("model") or "").strip()
        uretici = (disk.get("vendor") or "").strip()
        if uretici.upper() in ("ATA", "") or model.lower().startswith(uretici.lower()):
            uretici = ""
        ad = (uretici + " " + model).strip()
        etiket = next((a.get("label") for a in aygitlar if a.get("label")), "")
        return {"bilinen": True, "ad": ad or etiket or "", "sifreli": sifreli}

    @Slot(str)
    def dilAyarla(self, dil):
        if not re.match(r"^[a-z]{2,3}_[A-Z]{2}\.UTF-8$", dil or ""):
            return
        # Şifreli diskte açılış parolası ekranı da yeni dilde olsun: initramfs yenilenir
        betik = (f"localectl set-locale LANG={dil} && "
                 "if grep -q '^[^#[:space:]]' /etc/crypttab 2>/dev/null; then update-initramfs -u -k all >/dev/null; fi")
        arka(lambda: calistir(yetkili(["sh", "-c", betik]), zaman=300),
             lambda r: self.sonuc.emit("dil", r[0] == 0, r[1].strip()))

    # ── Kablolu ağ (Ethernet) ayrıntıları ──────────────────────
    ethernetHazir = Signal("QVariantList")

    @Slot()
    def ethernetOku(self):
        """Her kablolu aygıt için: aygıt, bağlantı, durum, MAC, hız, IPv4 yöntemi, adres, ağ geçidi, DNS, IPv6."""
        def is_():
            liste = []
            _, c = calistir(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device"], zaman=4)
            for satir in c.splitlines():
                p_ = re.split(r"(?<!\\):", satir)
                if len(p_) < 4 or p_[1] != "ethernet":
                    continue
                ayg, durum, bag = p_[0], p_[2], p_[3].replace("\\:", ":")
                d = {"aygit": ayg, "baglanti": bag, "bagli": durum.startswith("connected") or durum.startswith("bağlı"),
                     "durum": durum, "mac": "", "hiz": "", "yontem": "auto", "adres": "", "onek": "24",
                     "gecit": "", "dns": "", "ipv6": "", "elleDns": ""}
                _, ac = calistir(["nmcli", "-t", "-f", "GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS",
                                  "device", "show", ayg], zaman=4)
                dnsler, v6 = [], []
                for x in ac.splitlines():
                    k, _, v = x.partition(":")
                    v = v.replace("\\:", ":")
                    if k == "GENERAL.HWADDR":
                        d["mac"] = v
                    elif k.startswith("IP4.ADDRESS") and not d["adres"]:
                        d["adres"], _, d["onek"] = v.partition("/")
                    elif k == "IP4.GATEWAY":
                        d["gecit"] = v
                    elif k.startswith("IP4.DNS"):
                        dnsler.append(v)
                    elif k.startswith("IP6.ADDRESS") and not v.startswith("fe80"):
                        v6.append(v)
                d["dns"] = ", ".join(dnsler)
                d["ipv6"] = ", ".join(v6)
                try:
                    with open(f"/sys/class/net/{ayg}/speed") as f:
                        h = int(f.read().strip())
                    d["hiz"] = (f"{h // 1000} Gb/sn" if h >= 1000 else f"{h} Mb/sn") if h > 0 else ""
                except (OSError, ValueError):
                    pass
                if bag and bag != "--":
                    _, bc = calistir(["nmcli", "-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns",
                                      "connection", "show", bag], zaman=4)
                    for x in bc.splitlines():
                        k, _, v = x.partition(":")
                        if k == "ipv4.method":
                            d["yontem"] = v
                        elif k == "ipv4.addresses" and v and d["yontem"] == "manual":
                            d["adres"], _, d["onek"] = v.split(",")[0].strip().partition("/")
                        elif k == "ipv4.gateway" and v and v != "--" and d["yontem"] == "manual":
                            d["gecit"] = v
                        elif k == "ipv4.dns" and v and v != "--":
                            d["elleDns"] = v.replace(",", ", ")
                liste.append(d)
            return liste
        arka(is_, lambda l: self.ethernetHazir.emit(l or []))

    @Slot("QVariantMap")
    def ethernetAyarla(self, a):
        """a: {baglanti, aygit, yontem: auto|manual, adres, onek, gecit, dns}"""
        if hasattr(a, "toVariant"):
            a = a.toVariant()
        a = dict(a)

        def is_():
            ip = re.compile(r"^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$")

            def gecerli(x):
                m = ip.match(x or "")
                return bool(m) and all(int(g) <= 255 for g in m.groups())
            bag = a.get("baglanti") or ""
            if not bag or bag == "--":
                # Aygıtın kayıtlı bağlantısı yoksa oluştur
                bag = "Kablolu " + a.get("aygit", "")
                k, c = calistir(["nmcli", "connection", "add", "type", "ethernet", "ifname", a.get("aygit", ""),
                                 "con-name", bag], zaman=15)
                if k != 0:
                    return False, c.strip()
            dns = [x.strip() for x in re.split(r"[,\s]+", a.get("dns") or "") if x.strip()]
            if any(not gecerli(x) for x in dns):
                return False, "DNS sunucusu adresi geçersiz."
            komut = ["nmcli", "connection", "modify", bag]
            if a.get("yontem") == "manual":
                onek = str(a.get("onek") or "24")
                if not gecerli(a.get("adres")) or not onek.isdigit() or not 1 <= int(onek) <= 32:
                    return False, "IP adresi ya da alt ağ geçersiz."
                if a.get("gecit") and not gecerli(a.get("gecit")):
                    return False, "Ağ geçidi adresi geçersiz."
                komut += ["ipv4.method", "manual", "ipv4.addresses", f"{a['adres']}/{onek}",
                          "ipv4.gateway", a.get("gecit") or ""]
            else:
                komut += ["ipv4.method", "auto", "ipv4.addresses", "", "ipv4.gateway", ""]
            komut += ["ipv4.dns", ",".join(dns), "ipv4.ignore-auto-dns", "yes" if dns else "no"]
            k, c = calistir(komut, zaman=15)
            if k != 0:
                return False, c.strip()
            k, c = calistir(["nmcli", "connection", "up", bag], zaman=30)
            return k == 0, c.strip()
        arka(is_, lambda r: (self.sonuc.emit("ethernet", bool(r and r[0]), (r or (False, ""))[1]), self.ethernetOku()))

    @Slot(str, bool)
    def ethernetBagla(self, aygit, bagla):
        arka(lambda: calistir(["nmcli", "device", "connect" if bagla else "disconnect", aygit], zaman=30),
             lambda r: (self.sonuc.emit("ethernet", r[0] == 0, r[1].strip()), self.ethernetOku()))

    # ── Sıfırlama ──────────────────────────────────────────────
    @Slot()
    def gorunumuSifirla(self):
        a = dict(araclar.VARSAYILAN)
        araclar.ayar_yaz(a)


def _dpkg_boyutlari(paketler):
    """Kurulu paketlerin Installed-Size toplamı (bayt)."""
    if not paketler:
        return 0
    k, c = calistir(["dpkg-query", "-W", "-f", "${Installed-Size}\\n", *paketler], zaman=30)
    return sum(int(x) for x in c.split() if x.isdigit()) * 1024


def kalinti_ayristir(benzetim):
    """`apt-get -s autoremove [--purge]` çıktısındaki "Remv/Purg paket [sürüm]" satırlarından paket adları (tekrarsız)."""
    return list(dict.fromkeys(m.group(1) for m in re.finditer(r"^(?:Remv|Purg) (\S+)", benzetim or "", re.M)))


def kalinti_olc():
    k, c = calistir(["apt-get", "-s", "-o", "Debug::NoLocking=1", "autoremove", "--purge"], zaman=120)
    paketler = kalinti_ayristir(c) if k == 0 else []
    cekirdekler = [p for p in paketler if re.match(r"linux-(image|headers|modules)-\d", p)]
    paketBoyut = _dpkg_boyutlari(paketler)
    onbellek = 0
    # Yalnız indirilmiş .deb'ler: /var/cache/apt/*.bin apt'nin her çağrıda yeniden kurduğu dizin, silinse de geri gelir
    for yol in glob.glob("/var/cache/apt/archives/*.deb") + glob.glob("/var/cache/apt/archives/partial/*"):
        try:
            onbellek += os.path.getsize(yol)
        except OSError:
            pass
    k, c = calistir(["dpkg-query", "-W", "-f", "${db:Status-Abbrev} ${Package}\\n"], zaman=30)
    ayarKalan = [x.split()[1] for x in c.splitlines() if x.startswith("rc ") and len(x.split()) > 1]
    return {"paketler": paketler, "cekirdekler": cekirdekler, "paketBoyut": paketBoyut,
            "onbellek": onbellek, "ayarKalan": len(ayarKalan), "toplam": paketBoyut + onbellek}
