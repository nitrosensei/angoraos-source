"""Yedekleme arka ucu: rclone üstünde bulut hesapları, yedekleme işleri, geri yükleme. QML'de 'Yedek'.
İşleri asıl çalıştıran /usr/lib/angora/angora-yedek-calistir'dır (systemd kullanıcı servisi olarak);
burası işleri kaydeder, zamanlar, başlatır ve durum dosyalarından canlı ilerlemeyi okur."""
import json
import os
import re
import secrets
import shutil
import signal
import socket
import subprocess
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess, QTimer, QUrl

from .araclar import calistir, AYAR_DIZINI
from .servis import arka, cocuk_ortami
from .hesaplar_arka import HesaplarArka, SIFRELI_ONEK, YEREL_LOGO, GENEL_LOGO

YEDEK_AYAR = os.path.join(AYAR_DIZINI, "yedek")
ISLER = os.path.join(YEDEK_AYAR, "isler.json")
TERCIH = os.path.join(YEDEK_AYAR, "tercihler.json")
DURUM = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "angora", "yedek")
GUNLUK = os.path.join(DURUM, "gunluk")
GECMIS = os.path.join(DURUM, "gecmis.jsonl")
SYSTEMD = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "systemd", "user")
DEGISTIRILEN = os.path.expanduser("~/.local/share/angora/yedek/degistirilen")
ORTAK = ["--use-json-log", "--stats", "1s", "--stats-log-level", "NOTICE", "-v",
         "--ask-password=false", "--stats-file-name-length", "0", "--skip-links"]
VARSAYILAN_HARIC = ["node_modules/**", ".cache/**", "*.tmp"]
GUNLER = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
AYLAR = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

YEREL_META = {"ad": "Disk", "renk": "#8E8E93", "simge": 0xF02CA, "harf": "", "logo": YEREL_LOGO}


# ── Ortak yardımcılar (angora-yedek-calistir ile aynı mantık) ────
def birlestir(a, b):
    if not b:
        return a
    return a + b if a.endswith((":", "/")) else a + "/" + b


def ham_hedef(is_):
    if is_.get("hedefTur") == "yerel":
        return is_.get("yerelYol", "").rstrip("/") or "/"
    return is_.get("hesap", "") + ":" + is_.get("uzakKlasor", "").strip("/")


def hedef_kok(is_):
    if is_.get("sifrele"):
        return SIFRELI_ONEK + is_["id"] + ":"
    return ham_hedef(is_)


def kaynak_adlari(kaynaklar):
    adlar, sonuc = {}, []
    for k in kaynaklar:
        ad = os.path.basename(k.rstrip("/")) or "Kök"
        if ad in adlar:
            ad = (os.path.basename(os.path.dirname(k.rstrip("/"))) or "Kök") + " - " + ad
        while ad in adlar:
            ad += "_"
        adlar[ad] = k
        sonuc.append((k, ad))
    return sonuc


def _oku_json(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return varsayilan


def _yaz(yol, metin, kip=0o644):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        f.write(metin)
    os.chmod(gecici, kip)
    os.replace(gecici, yol)


def _canli(pid):
    if not pid:
        return False
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError):
        return False


def _durdurulmus(pid):
    try:
        with open(f"/proc/{int(pid)}/stat") as f:
            return f.read().rsplit(")", 1)[1].split()[0] == "T"
    except (OSError, ValueError, IndexError):
        return False


def _tarih_yazi(t):
    lt = time.localtime(t)
    return f"{lt.tm_mday} {AYLAR[lt.tm_mon - 1]} {lt.tm_year}, {lt.tm_hour:02d}:{lt.tm_min:02d}"


def _modtime(s):
    """rclone ModTime (RFC3339, nanosaniyeli) → yerel saatle okunur metin."""
    m = re.match(r"(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)", s or "")
    if not m:
        return ""
    y, a, g, sa, dk = (int(x) for x in m.groups())
    return f"{g} {AYLAR[a - 1][:3]} {y} {sa:02d}:{dk:02d}"


def _eski_ad(ad):
    m = re.match(r"(\d{4})-(\d\d)-(\d\d)_(\d\d)-(\d\d)", ad)
    if not m:
        return ad
    y, a, g, sa, dk = (int(x) for x in m.groups())
    return f"{g} {AYLAR[a - 1]} {y}, {sa:02d}:{dk:02d}"


def _calistirici():
    for y in ("/usr/lib/angora/angora-yedek-calistir",
              os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bin", "angora-yedek-calistir")):
        if os.path.isfile(y):
            return y
    return "/usr/lib/angora/angora-yedek-calistir"


def _xdg(anahtar, yedekler):
    """xdg-user-dir'in yaptığını süreç açmadan yapar: ~/.config/user-dirs.dirs okunur."""
    ev = os.path.expanduser("~")
    try:
        with open(os.path.join(os.environ.get("XDG_CONFIG_HOME") or ev + "/.config", "user-dirs.dirs"), encoding="utf-8") as f:
            for s in f:
                m = re.match(r'\s*XDG_' + anahtar + r'_DIR="(.*)"', s)
                if m:
                    yol = m.group(1).replace("$HOME", ev)
                    if yol.rstrip("/") != ev and os.path.isdir(yol):
                        return yol
    except OSError:
        pass
    for ad in yedekler:
        y = os.path.expanduser("~/" + ad)
        if os.path.isdir(y):
            return y
    return ""


def _altinda(yol, ust):
    yol, ust = os.path.realpath(yol), os.path.realpath(ust)
    return yol == ust or yol.startswith(ust.rstrip("/") + "/")


def _sonraki(zaman, simdi=None):
    """Zamanlamaya göre bir sonraki çalışma (epoch); elle ise 0."""
    tur = zaman.get("tur", "elle")
    if tur == "elle":
        return 0
    simdi = simdi or time.time()
    lt = time.localtime(simdi)
    if tur == "saatlik":
        return time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday, lt.tm_hour + 1, 0, 0, 0, 0, -1))
    sa, dk = (int(x) for x in zaman.get("saat", "20:00").split(":"))
    for gun in range(0, 8):
        t = time.mktime((lt.tm_year, lt.tm_mon, lt.tm_mday + gun, sa, dk, 0, 0, 0, -1))
        if t <= simdi:
            continue
        if tur == "haftalik" and time.localtime(t).tm_wday + 1 != int(zaman.get("gun", 1)):
            continue
        return t
    return 0


class YedekArka(QObject):
    """Hesaplar ortak İnternet Hesapları katmanından (HesaplarArka) gelir; burada yalnız yedekleme işleri vardır.
    Yedekleme isteğe bağlıdır: kullanıcı bir iş oluşturmadıkça hiçbir şey zamanlanmaz ya da çalışmaz."""
    islerDegisti = Signal()
    canliDegisti = Signal()                    # yalnız ilerleme sayıları değişti (iş listesi aynı)
    gecmisDegisti = Signal()
    islemBitti = Signal(str, bool, str)        # tür (zamanla|baslat|is), başarı, ileti
    hizliHazir = Signal(str)                   # tek tıkla kurulan işin kimliği
    gozatSonuc = Signal(str, str, "QVariantList")   # iş, yol, öğeler
    gozatHata = Signal(str, str, str)
    geriYukleDurumu = Signal("QVariantMap")
    disklerGeldi = Signal("QVariantList")

    def __init__(self, hesaplar=None):
        super().__init__()
        self.h = hesaplar or HesaplarArka()
        self._isler = []
        self._durumlar = {}          # iş → durum dosyası
        self._baslatilan = {}        # iş → zaman (durum dosyası gelene kadar "hazırlanıyor")
        self._gecmis = []
        self._gecmis_mtime = 0
        self._hizli_hesap = ""       # tek tıkla kurulumda oturumu beklenen hesap
        self._geri = None            # geri yükleme durumu
        self._systemd = shutil.which("systemctl") is not None
        self._isleri_oku()
        self._gecmisi_oku()
        self._durumlari_oku()
        self.h.hesaplarDegisti.connect(self.islerDegisti)      # hedef adları/simgeleri hesaplardan gelir
        self.h.oturumDurumu.connect(self._oturum_durumu)
        self._zaman = QTimer(self)
        self._zaman.setInterval(1000)
        self._zaman.timeout.connect(self._tik)
        self._zaman.start()
        self._sayac = 0

    @property
    def _rclone(self):
        return self.h.rclone

    varsayilanHaric = Property("QStringList", lambda s: VARSAYILAN_HARIC, constant=True)
    bilgisayarAdi = Property(str, lambda s: socket.gethostname(), constant=True)

    # İlk açılış tanıtımı: "Şimdi değil" denince bir daha öne çıkarılmaz (yedekleme isteğe bağlıdır)
    tanitimDegisti = Signal()
    tanitimGizli = Property(bool, lambda s: bool(_oku_json(TERCIH, {}).get("tanitimGizli")), notify=tanitimDegisti)

    @Slot()
    def tanitimiGizle(self):
        t = _oku_json(TERCIH, {})
        t["tanitimGizli"] = True
        try:
            _yaz(TERCIH, json.dumps(t, ensure_ascii=False, indent=2))
        except OSError:
            pass
        self.tanitimDegisti.emit()

    @Slot(str, result=str)
    def hizliBaslat(self, kimlik):
        """Tek tıkla: hesap yoksa tarayıcıda oturum aç, varsayılan klasörleri günlük yedekleyen işi kur, ilk yedeklemeyi başlat."""
        mevcut = next((h["ad"] for h in self.h.hesaplar if h["saglayici"] == kimlik and h["yedeklemeUygun"]), "")
        if mevcut:
            self._hizli_is(mevcut)
            return ""
        ad = self.h.adOner(kimlik)
        hata = self.h.hesapEkle(kimlik, ad, {})
        if not hata:
            self._hizli_hesap = ad
        return hata

    def _oturum_durumu(self, durum, _url, ileti):
        if not self._hizli_hesap or durum == "bekliyor":
            return
        ad, self._hizli_hesap = self._hizli_hesap, ""
        if durum == "basarili" and ileti == ad:
            self._hizli_is(ad)

    def _hizli_is(self, hesap):
        h = self.h.hesap(hesap) or {"tipAd": "Bulut"}
        veri = {"ad": h["tipAd"] + " yedeği", "kaynaklar": [k["yol"] for k in self.varsayilanKaynaklar() if k["yol"]],
                "hedefTur": "bulut", "hesap": hesap, "uzakKlasor": "AngoraYedek/" + socket.gethostname(),
                "mod": "yedekle", "zaman": {"tur": "gunluk", "saat": "20:00", "gun": 1},
                "eskiSurum": True, "haric": list(VARSAYILAN_HARIC), "bant": "", "sifrele": False}
        r = self.isKaydet(veri)
        if r.get("hata"):
            self.islemBitti.emit("is", False, r["hata"])
            return
        self.isBaslat(r["id"])
        self.hizliHazir.emit(r["id"])

    # ── Yedekleme işleri ───────────────────────────────────────
    def _isleri_oku(self):
        self._isler = _oku_json(ISLER, {"isler": []}).get("isler", [])

    def _isleri_yaz(self):
        _yaz(ISLER, json.dumps({"surum": 1, "isler": self._isler}, ensure_ascii=False, indent=2), 0o600)

    def _is(self, kimlik):
        return next((i for i in self._isler if i.get("id") == kimlik), None)

    def _degisti(self):
        self.islerDegisti.emit()
        self.canliDegisti.emit()

    @staticmethod
    def _ozet(d):
        d = d or {}
        return (d.get("durum"), d.get("bitis"), d.get("ileti"), d.get("duraklatildi"), d.get("asamaNo"))

    def _durumlari_oku(self):
        """(özet değişti mi, herhangi bir şey değişti mi)"""
        ozet = degisti = False
        for i in self._isler:
            d = _oku_json(os.path.join(DURUM, i["id"] + ".json"), None)
            if d and d.get("durum") == "calisiyor":
                if not _canli(d.get("pid")):
                    d.update({"durum": "hatali", "ileti": "Yedekleme yarıda kesildi."})
                else:
                    d["duraklatildi"] = _durdurulmus(d.get("rclonePid"))
            if d and i["id"] in self._baslatilan and (d.get("baslangic", 0) >= self._baslatilan[i["id"]] - 2
                                                      or time.time() - self._baslatilan[i["id"]] > 20):
                self._baslatilan.pop(i["id"], None)
            if d != self._durumlar.get(i["id"]):
                if self._ozet(d) != self._ozet(self._durumlar.get(i["id"])):
                    ozet = True
                self._durumlar[i["id"]] = d
                degisti = True
        return ozet, degisti

    def _gecmisi_oku(self):
        try:
            mt = os.path.getmtime(GECMIS)
        except OSError:
            mt = 0
        if mt == self._gecmis_mtime:
            return False
        self._gecmis_mtime = mt
        l = []
        try:
            with open(GECMIS, encoding="utf-8") as f:
                satirlar = f.readlines()[-300:]
        except OSError:
            satirlar = []
        for s in reversed(satirlar):
            try:
                j = json.loads(s)
            except ValueError:
                continue
            j["tarihYazi"] = _tarih_yazi(j.get("baslangic", 0))
            j["sure"] = max(0, int(j.get("bitis", 0) - j.get("baslangic", 0)))
            l.append(j)
        self._gecmis = l
        return True

    def _tik(self):
        self._sayac += 1
        calisan = any(d and d.get("durum") == "calisiyor" for d in self._durumlar.values()) or self._baslatilan
        if not calisan and self._sayac % 4:
            return
        bekleyen = set(self._baslatilan)
        ozet, degisti = self._durumlari_oku()
        if ozet or bekleyen != set(self._baslatilan):
            self._degisti()
        elif degisti:
            self.canliDegisti.emit()
        if self._gecmisi_oku():
            self.gecmisDegisti.emit()

    def _durum_gorunum(self, kimlik):
        d = dict(self._durumlar.get(kimlik) or {})
        if kimlik in self._baslatilan and d.get("durum") != "calisiyor":
            d = {"durum": "calisiyor", "asama": "", "oran": 0, "bayt": 0, "toplamBayt": 0, "hiz": 0, "eta": -1,
                 "dosya": "", "hazirlaniyor": True, "son": d}
        return d

    def _is_gorunum(self, i):
        d = self._durum_gorunum(i["id"])
        v = dict(i)
        v.pop("parola", None)
        if i.get("hedefTur") == "yerel":
            m = YEREL_META
            v["hedefYazi"] = i.get("yerelYol", "")
        else:
            h = self.h.hesap(i.get("hesap", ""))
            m = {"ad": h["tipAd"], "renk": h["renk"], "simge": h["simge"], "harf": h["harf"], "logo": h["logo"]} if h else                 {"ad": i.get("hesap", ""), "renk": "#8E8E93", "simge": 0xF015F, "harf": "", "logo": GENEL_LOGO}
            v["hedefYazi"] = m["ad"] + (" · " + i["uzakKlasor"] if i.get("uzakKlasor") else "")
            v["hesapYok"] = h is None and bool(self.h.hesaplar)
        v.update({"renk": m["renk"], "simge": m["simge"], "harf": m["harf"], "logo": m["logo"], "durum": d,
                  "sonraki": _sonraki(i.get("zaman", {})), "kaynakAdlari": [a for _k, a in kaynak_adlari(i.get("kaynaklar", []))]})
        return v

    isler = Property("QVariantList", lambda s: [s._is_gorunum(i) for i in s._isler], notify=islerDegisti)
    gecmis = Property("QVariantList", lambda s: s._gecmis, notify=gecmisDegisti)
    # Canlı ilerleme: iş kimliği → durum. Kartlar ilerlemeyi buradan okur, böylece liste her saniye yeniden kurulmaz.
    canli = Property("QVariantMap", lambda s: {i["id"]: s._durum_gorunum(i["id"]) for i in s._isler}, notify=canliDegisti)

    @Slot(result="QVariantList")
    def varsayilanKaynaklar(self):
        sonuc = []
        for anahtar, ad, simge, yedek in (("DOCUMENTS", "Belgeler", 0xF0219, ("Belgeler", "Documents")),
                                          ("DESKTOP", "Masaüstü", 0xF0379, ("Masaüstü", "Desktop")),
                                          ("PICTURES", "Resimler", 0xF021F, ("Resimler", "Pictures"))):
            yol = _xdg(anahtar, yedek)
            sonuc.append({"ad": os.path.basename(yol) if yol else ad, "yol": yol, "simge": simge})
        return sonuc

    @Slot(result="QVariantList")
    def onerilenKaynaklar(self):
        """Sihirbazda tek tıkla eklenebilecek klasörler."""
        sonuc = self.varsayilanKaynaklar()
        for anahtar, ad, simge, yedek in (("MUSIC", "Müzik", 0xF075A, ("Müzik", "Music")),
                                          ("VIDEOS", "Videolar", 0xF0567, ("Videolar", "Videos")),
                                          ("DOWNLOAD", "İndirilenler", 0xF01DA, ("İndirilenler", "Downloads"))):
            yol = _xdg(anahtar, yedek)
            sonuc.append({"ad": os.path.basename(yol) if yol else ad, "yol": yol, "simge": simge})
        sonuc.append({"ad": "Ev klasörünün tamamı", "yol": os.path.expanduser("~"), "simge": 0xF02DC})
        return [k for k in sonuc if k["yol"]]

    @Slot(str, result=str)
    def yolAl(self, url):
        """FolderDialog adresini (file:///…, %20 kodlu) yerel yola çevirir."""
        return QUrl(url).toLocalFile() if url.startswith("file:") else url

    @Slot()
    def diskleriBul(self):
        def is_():
            k, c = calistir(["lsblk", "-J", "-b", "-o", "LABEL,MOUNTPOINT,FSAVAIL,SIZE,RM,HOTPLUG,TYPE"], zaman=10)
            try:
                j = json.loads(c)
            except ValueError:
                return []
            l = []

            def gez(d):
                for c_ in d.get("children", []) or []:
                    gez(c_)
                mp = d.get("mountpoint") or ""
                if not mp or mp in ("/", "/boot", "/boot/efi", "/home", "[SWAP]") or mp.startswith(("/run/live", "/usr/lib/live", "/snap")):
                    return
                if not os.access(mp, os.W_OK):
                    return
                l.append({"ad": d.get("label") or os.path.basename(mp) or mp, "yol": mp,
                          "bos": int(d.get("fsavail") or 0), "boyut": int(d.get("size") or 0),
                          "tasinabilir": bool(d.get("rm") or d.get("hotplug"))})
            for d in j.get("blockdevices", []):
                gez(d)
            return l
        arka(is_, lambda l: self.disklerGeldi.emit(l or []))

    def _dogrula(self, v, eski):
        ad = str(v.get("ad", "")).strip()
        if not ad or len(ad) > 60:
            return "İşe 1–60 karakterlik bir ad verin."
        kaynaklar = []
        for k in v.get("kaynaklar") or []:
            k = os.path.normpath(os.path.expanduser(str(k)))
            if not os.path.isabs(k) or not os.path.isdir(k):
                return f"Kaynak klasör bulunamadı: {k}"
            if k not in kaynaklar:
                kaynaklar.append(k)
        if not kaynaklar:
            return "En az bir klasör seçin."
        for a in kaynaklar:
            for b in kaynaklar:
                if a != b and _altinda(a, b):
                    return f"“{os.path.basename(a)}” zaten “{os.path.basename(b)}” içinde; ikisini birden seçmeyin."
        v["kaynaklar"] = kaynaklar
        if eski:   # hedef ve şifreleme oluşturulduktan sonra değişmez
            for anahtar in ("hedefTur", "hesap", "uzakKlasor", "yerelYol", "sifrele"):
                v[anahtar] = eski.get(anahtar)
        tur = v.get("hedefTur")
        if tur == "bulut":
            if not eski and not (self.h.hesap(v.get("hesap", "")) or {}).get("yedeklemeUygun"):
                return "Bir bulut hesabı seçin."
            uk = str(v.get("uzakKlasor", "")).strip().strip("/")
            if not uk or ".." in uk.split("/") or "\n" in uk:
                return "Buluttaki klasör adı geçersiz."
            v["uzakKlasor"] = uk
            v["yerelYol"] = ""
        elif tur == "yerel":
            y = os.path.normpath(os.path.expanduser(str(v.get("yerelYol", ""))))
            if not os.path.isabs(y):
                return "Hedef klasörü seçin."
            if not eski and not os.path.isdir(os.path.dirname(y)):
                return "Hedef disk bulunamadı."
            for k in kaynaklar:
                if _altinda(y, k) or _altinda(k, y):
                    return "Hedef, yedeklenen klasörlerin içinde (ya da tersi) olamaz."
            v["yerelYol"], v["hesap"], v["uzakKlasor"] = y, "", ""
        else:
            return "Bir hedef seçin."
        if v.get("mod") not in ("yedekle", "esitle", "cift"):
            return "Bir yedekleme yöntemi seçin."
        z = v.get("zaman") or {}
        if z.get("tur") not in ("elle", "saatlik", "gunluk", "haftalik"):
            return "Zamanlama geçersiz."
        if z.get("tur") in ("gunluk", "haftalik") and not re.match(r"^([01]\d|2[0-3]):[0-5]\d$", str(z.get("saat", ""))):
            return "Saat SS:DD biçiminde olmalı (örn. 20:00)."
        try:
            gun = int(z.get("gun", 1))
        except (TypeError, ValueError):
            gun = 1
        v["zaman"] = {"tur": z["tur"], "saat": str(z.get("saat", "20:00")), "gun": min(7, max(1, gun))}
        haric = []
        for d in v.get("haric") or []:
            d = str(d).strip()
            if d and "\n" not in d and d not in haric:
                haric.append(d)
        v["haric"] = haric
        bant = str(v.get("bant", "") or "").strip().upper().replace(" ", "")
        if bant and not re.match(r"^\d+(\.\d+)?[KMG]?$", bant):
            return "Bant genişliği sınırı örn. 2M (2 MB/sn) ya da 500K biçiminde olmalı."
        v["bant"] = bant
        v["eskiSurum"] = bool(v.get("eskiSurum")) and v["mod"] != "cift"
        v["sifrele"] = bool(v.get("sifrele"))
        if v["sifrele"] and not eski:
            if len(str(v.get("parola", ""))) < 8:
                return "Şifreleme parolası en az 8 karakter olmalı."
            if self.h.konfig_sifreli():
                return "rclone yapılandırma dosyanız parolalı; şifreli iş oluşturulamıyor."
        return ""

    @Slot("QVariantMap", result="QVariantMap")
    def isKaydet(self, veri):
        v = dict(veri)
        eski = self._is(v.get("id", "")) if v.get("id") else None
        hata = self._dogrula(v, eski)
        if hata:
            return {"hata": hata}
        parola = str(v.pop("parola", "") or "")
        if not eski:
            v["id"] = secrets.token_hex(4)
            v["olusturma"] = time.time()
        if v["sifrele"] and not eski:
            gizli = self.h.obscure(parola)
            if not gizli:
                return {"hata": "Parola işlenemedi."}
            try:
                self.h.bolum_ekle(SIFRELI_ONEK + v["id"], {"type": "crypt", "remote": ham_hedef(v), "password": gizli,
                                                          "filename_encryption": "standard", "directory_name_encryption": "true"})
            except (OSError, ValueError) as e:
                return {"hata": f"Şifreleme ayarlanamadı: {e}"}
        alanlar = ("id", "ad", "kaynaklar", "hedefTur", "hesap", "uzakKlasor", "yerelYol", "mod", "zaman", "haric",
                   "bant", "eskiSurum", "sifrele", "olusturma")
        kayit = {k: v.get(k, eski.get(k) if eski else None) for k in alanlar}
        if eski:
            # Çift yönlü eşitlemenin temeli değiştiyse bir sonraki çalıştırma --resync ile başlasın
            if (eski.get("mod"), eski.get("kaynaklar"), eski.get("haric")) != (kayit["mod"], kayit["kaynaklar"], kayit["haric"]):
                try:
                    os.remove(os.path.join(DURUM, kayit["id"] + ".bisync"))
                except OSError:
                    pass
            self._isler = [kayit if i["id"] == kayit["id"] else i for i in self._isler]
        else:
            self._isler.append(kayit)
        try:
            self._isleri_yaz()
        except OSError as e:
            return {"hata": f"Kaydedilemedi: {e.strerror}"}
        arka(lambda: self._birimleri_yaz(kayit), lambda r: r and self.islemBitti.emit("zamanla", False, r))
        self._degisti()
        self.h.hesaplarDegisti.emit()       # hesapların "kullanan işler" bilgisi değişti
        return {"hata": "", "id": kayit["id"]}

    def _birimleri_yaz(self, i):
        """systemd kullanıcı servisi (her iş) ve zamanlayıcısı (zamanlıysa). Hata iletisi ya da None döner."""
        if not self._systemd:
            return None if i["zaman"]["tur"] == "elle" else "systemd bulunamadı; zamanlama kurulamadı."
        kimlik = i["id"]
        servis = os.path.join(SYSTEMD, f"angora-yedek-{kimlik}.service")
        zamanlayici = os.path.join(SYSTEMD, f"angora-yedek-{kimlik}.timer")
        ad = i["ad"].replace("\n", " ").replace("%", "%%")
        _yaz(servis, f"""[Unit]
Description=Angora Yedekleme: {ad}

[Service]
Type=oneshot
ExecStart={_calistirici()} {kimlik}
Nice=10
IOSchedulingClass=idle
""")
        z = i["zaman"]
        if z["tur"] == "elle":
            if os.path.exists(zamanlayici):
                calistir(["systemctl", "--user", "disable", "--now", f"angora-yedek-{kimlik}.timer"], zaman=30)
                os.remove(zamanlayici)
            calistir(["systemctl", "--user", "daemon-reload"], zaman=30)
            return None
        takvim = {"saatlik": "*-*-* *:00:00", "gunluk": f"*-*-* {z['saat']}:00",
                  "haftalik": f"{GUNLER[z['gun'] - 1]} *-*-* {z['saat']}:00"}[z["tur"]]
        _yaz(zamanlayici, f"""[Unit]
Description=Angora Yedekleme zamanlayıcısı: {ad}

[Timer]
OnCalendar={takvim}
Persistent=true
RandomizedDelaySec={"300" if z["tur"] == "saatlik" else "60"}

[Install]
WantedBy=timers.target
""")
        calistir(["systemctl", "--user", "daemon-reload"], zaman=30)
        k, c = calistir(["systemctl", "--user", "enable", "--now", f"angora-yedek-{kimlik}.timer"], zaman=30)
        if k == 0:
            calistir(["systemctl", "--user", "restart", f"angora-yedek-{kimlik}.timer"], zaman=30)
            return None
        return "Zamanlama etkinleştirilemedi: " + c.strip()[-200:]

    @Slot(str)
    def isSil(self, kimlik):
        i = self._is(kimlik)
        if not i:
            return
        self.isIptal(kimlik)
        self._isler = [x for x in self._isler if x["id"] != kimlik]
        self._isleri_yaz()
        self._durumlar.pop(kimlik, None)
        self._degisti()
        self.h.hesaplarDegisti.emit()

        def is_():
            for uzanti in ("timer", "service"):
                b = os.path.join(SYSTEMD, f"angora-yedek-{kimlik}.{uzanti}")
                if os.path.exists(b):
                    if uzanti == "timer":
                        calistir(["systemctl", "--user", "disable", "--now", f"angora-yedek-{kimlik}.timer"], zaman=30)
                    os.remove(b)
            if self._systemd:
                calistir(["systemctl", "--user", "daemon-reload"], zaman=30)
            if i.get("sifrele") and self._rclone:
                calistir([self._rclone, "config", "delete", SIFRELI_ONEK + kimlik], zaman=20)
            for ek in (".json", ".bisync", ".kilit"):
                try:
                    os.remove(os.path.join(DURUM, kimlik + ek))
                except OSError:
                    pass
        arka(is_)

    @Slot(str)
    def isBaslat(self, kimlik):
        self._baslat(kimlik, [])

    @Slot(str)
    def yenidenEsitle(self, kimlik):
        self._baslat(kimlik, ["--resync"])

    def _baslat(self, kimlik, ek):
        i = self._is(kimlik)
        if not i:
            return
        if not self._rclone:
            self.islemBitti.emit("baslat", False, "rclone kurulu değil.")
            return
        d = self._durumlar.get(kimlik) or {}
        if d.get("durum") == "calisiyor":
            return
        self._baslatilan[kimlik] = time.time()
        self._degisti()
        servis = os.path.join(SYSTEMD, f"angora-yedek-{kimlik}.service")

        def is_():
            # Servis olarak başlatılırsa pencere kapansa da yedekleme sürer ve günlüğü journald'a da düşer
            if not ek and self._systemd and os.path.exists(servis):
                k, _c = calistir(["systemctl", "--user", "start", "--no-block", f"angora-yedek-{kimlik}.service"], zaman=20)
                if k == 0:
                    return True
            try:
                subprocess.Popen([_calistirici(), kimlik] + ek, start_new_session=True, env=cocuk_ortami(),
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                return True
            except OSError:
                return False

        def son(tamam):
            if not tamam:
                self._baslatilan.pop(kimlik, None)
                self._degisti()
                self.islemBitti.emit("baslat", False, "Yedekleme başlatılamadı.")
        arka(is_, son)

    def _sinyal(self, kimlik, alan, sinyal):
        d = self._durumlar.get(kimlik) or {}
        pid = d.get(alan)
        if d.get("durum") == "calisiyor" and _canli(pid):
            try:
                os.kill(int(pid), sinyal)
                return True
            except OSError:
                pass
        return False

    @Slot(str)
    def isIptal(self, kimlik):
        self._baslatilan.pop(kimlik, None)
        self._sinyal(kimlik, "rclonePid", signal.SIGCONT)
        self._sinyal(kimlik, "pid", signal.SIGTERM)

    @Slot(str)
    def isDuraklat(self, kimlik):
        if self._sinyal(kimlik, "rclonePid", signal.SIGSTOP):
            self._durumlar[kimlik]["duraklatildi"] = True
            self._degisti()

    @Slot(str)
    def isSurdur(self, kimlik):
        if self._sinyal(kimlik, "rclonePid", signal.SIGCONT):
            self._durumlar[kimlik]["duraklatildi"] = False
            self._degisti()

    @Slot(str, result=str)
    def gunlukOku(self, yol):
        yol = os.path.realpath(yol or "")
        if not yol.startswith(os.path.realpath(GUNLUK) + "/"):
            return ""
        try:
            with open(yol, encoding="utf-8", errors="replace") as f:
                f.seek(0, 2)
                boyut = f.tell()
                f.seek(max(0, boyut - 200_000))
                metin = f.read()
        except OSError:
            return "Günlük bulunamadı."
        return ("…\n" if boyut > 200_000 else "") + metin

    @Slot()
    def gecmisiTemizle(self):
        try:
            os.remove(GECMIS)
        except OSError:
            pass
        self._gecmis_mtime = -1
        self._gecmisi_oku()
        self.gecmisDegisti.emit()

    # ── Geri yükleme ───────────────────────────────────────────
    @Slot(str, str)
    def gozat(self, kimlik, yol):
        i = self._is(kimlik)
        if not i or not self._rclone:
            return
        yol = yol.strip("/")
        if ".." in yol.split("/"):
            return
        hedef = birlestir(hedef_kok(i), yol)

        def is_():
            k, c = calistir([self._rclone, "lsjson", hedef, "--ask-password=false", "--no-mimetype"], zaman=90)
            if k != 0 and "directory not found" in c and not yol:
                return {"liste": []}       # henüz hiç yedeklenmemiş
            if k != 0:
                return {"hata": "Klasör bulunamadı." if "directory not found" in c else
                        ((c.strip().splitlines() or ["Bağlanılamadı."])[-1][-240:])}
            try:
                j = json.loads(c)
            except ValueError:
                return {"hata": "Yanıt okunamadı."}
            l = []
            for o in j:
                ad = o.get("Name", "")
                klasor = bool(o.get("IsDir"))
                tam = birlestir(yol, ad) if yol else ad
                oge = {"ad": ad, "yol": tam, "klasor": klasor, "boyut": int(o.get("Size") or 0) if not klasor else -1,
                       "tarih": _modtime(o.get("ModTime", "")), "gorunen": ad, "eski": False}
                if not yol and ad == ".eski":
                    oge.update({"gorunen": "Eski Sürümler", "eski": True})
                elif yol == ".eski":
                    oge["gorunen"] = _eski_ad(ad)
                l.append(oge)
            if yol == ".eski":
                l.sort(key=lambda o: o["ad"], reverse=True)
            else:
                l.sort(key=lambda o: (o["eski"], not o["klasor"], o["ad"].lower()))
            return {"liste": l}

        def son(r):
            r = r or {"hata": "Bağlanılamadı."}
            if r.get("hata"):
                self.gozatHata.emit(kimlik, yol, r["hata"])
            else:
                self.gozatSonuc.emit(kimlik, yol, r["liste"])
        arka(is_, son)

    @Slot(str, "QVariantList", str, result=str)
    def geriYukle(self, kimlik, ogeler, hedefKlasor):
        """ogeler: [{yol, klasor}] (hedef köküne göre). hedefKlasor boşsa özgün yerine yüklenir."""
        i = self._is(kimlik)
        if not i or not self._rclone:
            return "İş bulunamadı."
        if self._geri is not None:
            return "Bir geri yükleme zaten sürüyor."
        if not ogeler:
            return "Geri yüklenecek öğe seçin."
        hedefKlasor = self.yolAl(hedefKlasor) if hedefKlasor else ""
        if hedefKlasor:
            if not os.path.isabs(hedefKlasor):
                return "Hedef klasör geçersiz."
            try:
                os.makedirs(hedefKlasor, exist_ok=True)
            except OSError as e:
                return f"Hedef klasör oluşturulamadı: {e.strerror}"
        eslesme = {a: k for k, a in kaynak_adlari(i.get("kaynaklar", []))}
        kok = hedef_kok(i)
        damga = time.strftime("%Y-%m-%d_%H-%M-%S")
        yedek_yer = os.path.expanduser("~/Geri Yüklenenler/" + damga)
        kuyruk = []
        for o in ogeler:
            yol = str(o.get("yol", "")).strip("/")
            parcalar = yol.split("/")
            if not yol or ".." in parcalar or yol == ".eski":
                continue
            if parcalar[0] == ".eski":
                parcalar = parcalar[2:]
            if hedefKlasor:
                hedef = os.path.join(hedefKlasor, os.path.basename(yol) if parcalar else _eski_ad(yol.split("/")[-1]))
            elif parcalar and parcalar[0] in eslesme:
                hedef = os.path.join(eslesme[parcalar[0]], *parcalar[1:])
            else:
                hedef = os.path.join(yedek_yer, os.path.basename(yol))
            komut = ["copy" if o.get("klasor") else "copyto", birlestir(kok, yol), hedef] + ORTAK
            if not hedefKlasor and _altinda(hedef, os.path.expanduser("~")):
                komut += ["--backup-dir", os.path.join(DEGISTIRILEN, damga)]
            kuyruk.append(komut)
        if not kuyruk:
            return "Geri yüklenecek öğe seçin."
        self._geri = {"kuyruk": kuyruk, "sira": 0, "toplam": len(kuyruk), "surec": None, "hatalar": [], "iptal": False,
                      "hedef": hedefKlasor or "", "yedek": os.path.join(DEGISTIRILEN, damga)}
        self._geri_sonraki()
        return ""

    def _geri_sonraki(self):
        g = self._geri
        if g is None:
            return
        if g["iptal"] or g["sira"] >= g["toplam"]:
            basari = not g["hatalar"] and not g["iptal"]
            ileti = "İptal edildi." if g["iptal"] else (g["hatalar"][-1] if g["hatalar"] else "")
            self._geri = None
            self.geriYukleDurumu.emit({"calisiyor": False, "basari": basari, "ileti": ileti, "hedef": g["hedef"],
                                       "yedek": g["yedek"] if os.path.isdir(g["yedek"]) else ""})
            return
        komut = g["kuyruk"][g["sira"]]
        g["sira"] += 1
        p = QProcess(self)
        p.setProcessChannelMode(QProcess.SeparateChannels)
        tampon = [""]

        def oku():
            tampon[0] += bytes(p.readAllStandardError()).decode(errors="replace")
            *satirlar, tampon[0] = tampon[0].split("\n")
            for s in satirlar:
                try:
                    j = json.loads(s)
                except ValueError:
                    continue
                st = j.get("stats")
                if isinstance(st, dict):
                    aktar = st.get("transferring") or []
                    toplam = int(st.get("totalBytes") or 0)
                    bayt = int(st.get("bytes") or 0)
                    self.geriYukleDurumu.emit({"calisiyor": True, "sira": g["sira"], "toplam": g["toplam"],
                                               "bayt": bayt, "toplamBayt": toplam, "hiz": float(st.get("speed") or 0),
                                               "oran": (g["sira"] - 1 + (bayt / toplam if toplam else 0)) / g["toplam"],
                                               "dosya": aktar[0].get("name", "") if aktar else ""})
                elif (j.get("level") or "") == "error":
                    g["hatalar"].append(((j.get("object") or "") + ": " + (j.get("msg") or "")).strip(": "))

        def son(kod, _durum):
            g["surec"] = None
            p.deleteLater()
            if kod != 0 and not g["iptal"] and not g["hatalar"]:
                g["hatalar"].append(f"rclone {kod} koduyla bitti.")
            self._geri_sonraki()
        p.readyReadStandardError.connect(oku)
        p.finished.connect(son)
        g["surec"] = p
        self.geriYukleDurumu.emit({"calisiyor": True, "sira": g["sira"], "toplam": g["toplam"], "bayt": 0,
                                   "toplamBayt": 0, "hiz": 0, "oran": (g["sira"] - 1) / g["toplam"], "dosya": ""})
        p.start(self._rclone, komut)

    @Slot()
    def geriYukleIptal(self):
        if self._geri is not None:
            self._geri["iptal"] = True
            if self._geri.get("surec") is not None:
                self._geri["surec"].terminate()
