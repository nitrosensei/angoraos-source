"""AngoraOS Mobile kabuğunun arka ucu: QML'e 'Mobil' adıyla açılır (yalnız ANGORA_MOBIL=1 iken, kabukta).

- Açık uygulamalar (phoc, wlr-foreign-toplevel): liste, öne getir, kapat (wayland_pencere.py)
- Donanım tuşları (evdev, salt okuma): güç düğmesi → ekranı kapat/aç + kilitle; ses tuşları → ses
- Ekran ışığı: Android LED sınıfı (/sys/class/leds/lcd-backlight) ya da /sys/class/backlight/<panel> (aygit.py seçer)
- Ses: Droidian'da PipeWire yerine PulseAudio (droid kartı) var → pactl
- Uçak modu: nmcli radio all + Bluetooth
- Uygulama değiştirici kartları için ekran görüntüsü (grim)

Modül düzeyindeki led_* / pactl_* işlevleri Sistem (servis.py) tarafından da kullanılır: masaüstü aracı
(brightnessctl, wpctl) olmayan sistemlerde Ayarlar ve kabuk aynı yoldan okur/yazar.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer

from . import aygit
from .araclar import medya_kapagi

# Aygıta özgü yollar aygit.py'den (profil /etc/angora/aygit + sysfs algılama); bulunamazsa X606F'deki yol
LED = aygit.arka_isik() or "/sys/class/leds/lcd-backlight"
PARLAKLIK_YARDIMCI = "/usr/lib/angora/angora-parlaklik"


# ── Ekran ışığı (LED sınıfı ya da /sys/class/backlight/<panel>) ──────
def led_var():
    return os.path.exists(LED + "/brightness") and (aygit.mobil() or not glob.glob("/sys/class/backlight/*"))


def _led_en():
    try:
        return max(1, int(open(LED + "/max_brightness").read().strip()))
    except (OSError, ValueError):
        return 255


def led_ham():
    try:
        return int(open(LED + "/brightness").read().strip())
    except (OSError, ValueError):
        return -1


def led_oku():
    """Yüzde (0–100); okunamazsa -1."""
    h = led_ham()
    return -1 if h < 0 else round(h * 100 / _led_en())


class _LedYazici:
    """Kaydırıcı saniyede onlarca değer gönderir: tek iş parçacığı yalnız en son değeri yazar. Dosyaya yazma izni
    yoksa (aygıt katmanı angora-arkaisik.service grubu video yapar) yardımcı betik sudo ile çağrılır."""
    def __init__(self):
        self._deger = None
        self._olay = threading.Event()
        self._is = None

    def yaz(self, ham):
        self._deger = int(ham)
        self._olay.set()
        if self._is is None or not self._is.is_alive():
            self._is = threading.Thread(target=self._dongu, daemon=True)
            self._is.start()

    def _dongu(self):
        while self._olay.wait(2):
            self._olay.clear()
            d = self._deger
            try:
                with open(LED + "/brightness", "w") as f:
                    f.write(str(d))
            except PermissionError:
                if os.path.exists(PARLAKLIK_YARDIMCI):
                    subprocess.run(["sudo", "-n", PARLAKLIK_YARDIMCI, str(d)], stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, timeout=5)
            except OSError as e:
                print("angora: ekran ışığı yazılamadı:", e, file=sys.stderr)
            time.sleep(0.03)


_led = _LedYazici()


def led_yaz_ham(ham):
    _led.yaz(max(0, min(_led_en(), int(ham))))


def led_yaz(yuzde):
    """Yüzde (1–100). En az 1 ham birim: 0 ekranı tümüyle karartır (o iş ekranKapat'ın)."""
    yuzde = max(1, min(100, int(yuzde)))
    led_yaz_ham(max(1, round(_led_en() * yuzde / 100)))


# ── Ses (PulseAudio, pactl) ──────────────────────────────────────
def _pactl(*arg, zaman=4):
    try:
        r = subprocess.run(["pactl", *arg], capture_output=True, text=True, timeout=zaman,
                           env=dict(os.environ, LC_ALL="C", LANG="C"))
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def pactl_var():
    return shutil.which("pactl") is not None and shutil.which("wpctl") is None


def _cikislar():
    """Gerçek çıkışlar (sahte "null" çıkışlar ve Bluetooth telefon kanalı sayılmaz)."""
    k, c = _pactl("list", "short", "sinks")
    l = []
    for s in c.splitlines():
        p = s.split("\t")
        if len(p) >= 3 and "null-sink" not in p[2] and ".fake" not in p[1]:
            l.append(p[1])
    return l


def pactl_ses_oku():
    """{ses, sessiz, sesVar}: varsayılan çıkışın düzeyi."""
    k, c = _pactl("info")
    m = re.search(r"^Default Sink:\s*(\S+)", c, re.M)
    if k != 0 or not m:
        return {"sesVar": False}
    ad = m.group(1)
    k, c = _pactl("list", "sinks")
    for blok in c.split("\n\n"):
        if re.search(r"^\s*Name:\s*" + re.escape(ad) + r"\s*$", blok, re.M):
            y = re.search(r"^\s*Volume:.*?(\d+)%", blok, re.M)
            s = re.search(r"^\s*Mute:\s*(\w+)", blok, re.M)
            if y:
                return {"ses": int(y.group(1)), "sessiz": bool(s and s.group(1) == "yes"), "sesVar": True}
    return {"sesVar": False}


# Ses adımı: her tuş basışı %5 (20 kademe); gösterge, kaydırıcı ve çıkışın gerçek düzeyi aynı tam yüzdeyi taşır.
SES_ADIM = 5


def ses_kademe(simdi, yon, adim=SES_ADIM):
    """Bir sonraki kademe: ara değerden (ör. kaydırıcıyla %37) yukarı → %40, aşağı → %35; 0–100 arası."""
    simdi = max(0, min(100, int(round(simdi))))
    if yon > 0:
        yeni = (simdi // adim + 1) * adim
    else:
        yeni = (-(-simdi // adim) - 1) * adim
    return max(0, min(100, yeni))


class _SesYazici:
    """Ses düzeyini tek iş parçacığından, yalnız en son istenen değeri yazarak uygular. Kaydırıcı sürüklenirken her
    hareket ayrı bir arka plan işi açınca pactl çağrıları sırasız bitiyor, çıkış son değer yerine eski bir değerde
    kalabiliyordu. %0 sessize alır, üstü sesi açar. Yazım sürerken (ve hemen sonrasında) durum yoklaması eski düzeyi
    okuyup kaydırıcıyı / göstergeyi geri zıplatmasın diye mesgul() True döner."""
    def __init__(self):
        self._olay = threading.Event()
        self._kilit = threading.Lock()
        self._hedef = None
        self._is = None
        self._son = 0.0

    def yaz(self, yuzde):
        with self._kilit:
            self._hedef = max(0, min(100, int(round(yuzde))))
            self._son = time.monotonic()
            if self._is is None or not self._is.is_alive():
                self._is = threading.Thread(target=self._dongu, daemon=True)
                self._is.start()
        self._olay.set()

    def mesgul(self):
        return self._hedef is not None or time.monotonic() - self._son < 1.5

    def _dongu(self):
        cikislar, zaman = [], 0.0
        while True:
            self._olay.wait(5)
            self._olay.clear()
            with self._kilit:
                hedef, self._hedef = self._hedef, None
                if hedef is None:
                    self._is = None           # boşta: iş parçacığı biter, sonraki yazım yenisini açar
                    return
            if time.monotonic() - zaman > 10 or not cikislar:
                cikislar, zaman = _cikislar(), time.monotonic()
            for ad in cikislar:
                _pactl("set-sink-volume", ad, "%d%%" % hedef)
                _pactl("set-sink-mute", ad, "1" if hedef == 0 else "0")
            with self._kilit:
                self._son = time.monotonic()


ses_yazici = _SesYazici()


def pactl_ses_ayarla(yuzde=None, sessiz=None, adim=None):
    """Tüm gerçek çıkışlara uygulanır (Android ses katmanı birden çok çıkış açar: birincil + derin tampon)."""
    for ad in _cikislar():
        if sessiz is not None:
            _pactl("set-sink-mute", ad, "toggle" if sessiz == "degistir" else ("1" if sessiz else "0"))
        if yuzde is not None:
            _pactl("set-sink-volume", ad, "%d%%" % max(0, min(100, int(yuzde))))
    if adim is not None:            # göreli "+%6" yerine kademeye oturan tam yüzde (%100'ü de aşmaz)
        d = pactl_ses_oku()
        if d.get("sesVar"):
            yeni = ses_kademe(0 if d.get("sessiz") else d.get("ses", 0), adim, abs(adim))
            for ad in _cikislar():
                _pactl("set-sink-volume", ad, "%d%%" % yeni)
                _pactl("set-sink-mute", ad, "1" if yeni == 0 else "0")
    return pactl_ses_oku()


# ── Mobil kabuk arka ucu ─────────────────────────────────────────
def _olumde_kapan():
    try:
        import ctypes
        import signal
        ctypes.CDLL("libc.so.6", use_errno=True).prctl(1, signal.SIGTERM)   # PR_SET_PDEATHSIG
    except (OSError, AttributeError):
        pass


class MobilArka(QObject):
    pencerelerDegisti = Signal()
    durumDegisti = Signal()
    tus = Signal(str)                    # "guc", "ses+", "ses-"
    kartHazir = Signal(str, str)         # uygulama kimliği, görüntü yolu (değiştirici kartı)
    _ag_olay = Signal()
    _yon_olay = Signal(str)                  # nmcli monitor iş parçacığından (sıralı bağlantıyla ana iş parçacığına)

    def __init__(self, sistem=None):
        super().__init__()
        self._sistem = sistem
        from .wayland_pencere import PencereIzci
        self._izci = PencereIzci(self)
        self._izci.degisti.connect(self.pencerelerDegisti)
        self._ekran_kapali = False
        self._son_isik = -1
        # Kabuk ekran kapalıyken yeniden açıldıysa (Masaüstü Modundan güç düğmesiyle dönüş) ışık durumu korunur
        if led_var() and led_ham() == 0:
            self._ekran_kapali = True
            try:
                self._son_isik = int(open(self._ISIK_DOSYA).read())
            except (OSError, ValueError):
                pass
        self._ucak = False
        self._kartlar = {}
        self._kart_suruyor = False
        self._son_guc = 0.0
        # Ağ/radyo durumu yoklanmaz: "nmcli monitor" her değişiklikte bir satır yazar → kısa gecikmeyle bir kez okunur
        # (Wi‑Fi, uçak modu ve Denetim Merkezi anında güncellenir; boşta işlemci uyanmaz).
        self._ag_gecikme = QTimer(self)
        self._ag_gecikme.setSingleShot(True)
        self._ag_gecikme.setInterval(300)
        self._ag_gecikme.timeout.connect(self._ag_degisti)
        self._ag_olay.connect(self._ag_gecikme.start)
        QTimer.singleShot(500, self._radyo_oku)
        self._harici_olay.connect(self._harici_geldi)
        self._medya_olay.connect(self._medya_geldi)
        if shutil.which("playerctl"):
            threading.Thread(target=self._medya_izle, daemon=True).start()
        threading.Thread(target=self._tuslari_dinle, daemon=True).start()
        threading.Thread(target=self._ag_izle, daemon=True).start()
        self._usb_hazirla()
        # Ekran yönü: ivmeölçer (iio-sensor-proxy, monitor-sensor) → phoc çıkışı döndürülür (wlr-randr)
        self._yon = ""                    # sensörün son bildirdiği yön
        self._donus = ""                  # uygulanan dönüş
        self._yon_olay.connect(self._yon_degisti)
        if shutil.which("monitor-sensor") and shutil.which("wlr-randr"):
            threading.Thread(target=self._yon_izle, daemon=True).start()
        self._anahtarlik_baslat()
        from .klavye_arka import KlavyeArka          # ekran klavyesi: görünürlük, fiziksel klavye, ayarlar, tuş sesi
        self._klavye = KlavyeArka(self, sistem)

    # ── Pencereler ─────────────────────────────────────────────
    pencereler = Property("QVariantList", lambda s: s._izci.liste, notify=pencerelerDegisti)
    pencereListesiVar = Property(bool, lambda s: s._izci.bagli, notify=pencerelerDegisti)
    klavye = Property(QObject, lambda s: s._klavye, constant=True)          # Mobil.klavye (klavye_arka.py)

    @Slot(str)
    def etkinlestir(self, kimlik):
        self._izci.etkinlestir(kimlik)

    @Slot(str)
    def kapat(self, kimlik):
        self._izci.kapat(kimlik)

    # ── Ekran ──────────────────────────────────────────────────
    ekranKapali = Property(bool, lambda s: s._ekran_kapali, notify=durumDegisti)
    _ISIK_DOSYA = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-son-isik")
    # Masaüstü Modundan "Tablet" düğmesiyle dönüldü: kullanıcı zaten içerideydi, kilit ekranı gösterilmez
    # (mobil-ici yalnız kabuğun kendi çıkış kodu 4 ile bunu ister; açılışta ve çökmede her zaman kilitli)
    acikBasla = Property(bool, lambda s: os.environ.get("ANGORA_KABUK_GECIS") == "tablet-acik", constant=True)
    masaustuModu = Property(bool, lambda s: os.environ.get("ANGORA_KABUK_GECIS") == "masaustu", constant=True)
    # Oturumun ilk kabuğu (mobil-ici ANGORA_ACILIS=1): kilit ekranı açılış logosundan açılır (KilitEkrani.qml)
    acilis = Property(bool, lambda s: os.environ.get("ANGORA_ACILIS") == "1", constant=True)

    @Slot()
    def acilisPerdesiniKaldir(self):
        """mobil-ici'nin açılış perdesini (swaybg, logo resmi) kapatır; kabuk ekranı kapladıktan sonra çağrılır."""
        uid = os.getuid()
        for pid in os.listdir("/proc"):
            if not pid.isdigit():
                continue
            try:
                with open(f"/proc/{pid}/comm") as f:
                    if f.read().strip() != "swaybg":
                        continue
                if os.stat(f"/proc/{pid}").st_uid == uid:
                    os.kill(int(pid), 15)
            except OSError:
                pass
    isikVar = Property(bool, lambda s: led_var(), constant=True)

    @Slot()
    def ekranKapat(self):
        if self._ekran_kapali:
            return
        h = led_ham()
        if h > 0:
            self._son_isik = h
        self._ekran_kapali = True
        self.durumDegisti.emit()
        led_yaz_ham(0)
        try:
            with open(self._ISIK_DOSYA, "w") as f:
                f.write(str(self._son_isik))
        except OSError:
            pass

    @Slot()
    def ekranAc(self):
        if not self._ekran_kapali:
            return
        self._ekran_kapali = False
        self.durumDegisti.emit()
        led_yaz_ham(self._son_isik if self._son_isik > 0 else round(_led_en() * 0.6))

    # ── Dokunsal geri bildirim ─────────────────────────────────
    @Slot(int)
    def titret(self, ms):
        """Titreşim motoru (LED sınıfı "vibrator": duration + activate). Uzun basış, düzenleme kipi, sınır anları."""
        d = aygit.titresim()
        if not d or getattr(self, "_titresim_yok", False):
            return
        try:
            aygit.titret(d, ms)
        except OSError:
            self._titresim_yok = True          # izin yok: bir daha denenmez (angora-arkaisik.service izinleri verir)

    # ── Kilit ekranı kodu ──────────────────────────────────────
    # Kod düz metin saklanmaz: rastgele tuzla scrypt özeti ~/.config/angora/kilit-kodu (yalnız kullanıcı okur).
    # Üst üste yanlış girişte bekleme süresi artar (5 → 1 dk, 7 → 5 dk, 9+ → 15 dk), iPadOS gibi.
    kodDegisti = Signal()
    kodSonucu = Signal(bool, int)        # doğru mu, kalan bekleme (sn)
    _KOD_DOSYA = os.path.expanduser("~/.config/angora/kilit-kodu")

    def _kod_oku(self):
        try:
            import json
            with open(self._KOD_DOSYA, encoding="utf-8") as f:
                d = json.load(f)
            return d if d.get("ozet") and d.get("tuz") else None
        except (OSError, ValueError):
            return None

    kodVar = Property(bool, lambda s: s._kod_oku() is not None, notify=kodDegisti)
    kodUzunluk = Property(int, lambda s: (s._kod_oku() or {}).get("uzunluk", 4), notify=kodDegisti)

    @staticmethod
    def _ozet(kod, tuz):
        import hashlib
        return hashlib.scrypt(kod.encode(), salt=bytes.fromhex(tuz), n=2 ** 14, r=8, p=1, dklen=32).hex()

    def _bekleme(self):
        return max(0, int(getattr(self, "_kod_kilit", 0) - time.time()))

    kodBekleme = Property(int, lambda s: s._bekleme(), notify=kodDegisti)

    @Slot(str)
    def kodDogrula(self, kod):
        if self._bekleme() > 0:
            self.kodSonucu.emit(False, self._bekleme())
            return
        d = self._kod_oku()
        if not d:
            self.kodSonucu.emit(True, 0)
            return
        from .servis import arka
        import hmac

        def bitti(ok):
            if ok:
                self._kod_hata = 0
                self._anahtarligi_ac(kod)
            else:
                self._kod_hata = getattr(self, "_kod_hata", 0) + 1
                n = self._kod_hata
                sure = 900 if n >= 9 else 300 if n >= 7 else 60 if n >= 5 else 0
                if sure:
                    self._kod_kilit = time.time() + sure
            self.kodDegisti.emit()
            self.kodSonucu.emit(bool(ok), self._bekleme())
        arka(lambda: hmac.compare_digest(self._ozet(kod, d["tuz"]), d["ozet"]), bitti)

    @Slot(str, result=bool)
    def kodAyarla(self, kod):
        """Yeni kodu kaydeder (çağıran önce eski kodu doğrulamış olmalı). Boş kod kilidi kaldırır."""
        import json
        import secrets
        eski = (self._son_kod() or "") if self._kod_oku() else ""     # önceki kod yoksa anahtarlık boş şifreliydi
        try:
            if not kod:
                if os.path.exists(self._KOD_DOSYA):
                    os.remove(self._KOD_DOSYA)
            else:
                if not kod.isdigit() or len(kod) not in (4, 6):
                    return False
                tuz = secrets.token_hex(16)
                os.makedirs(os.path.dirname(self._KOD_DOSYA), exist_ok=True)
                gecici = self._KOD_DOSYA + ".yeni"
                fd = os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                with os.fdopen(fd, "w", encoding="utf-8") as f:
                    json.dump({"tuz": tuz, "ozet": self._ozet(kod, tuz), "uzunluk": len(kod), "yontem": "scrypt"}, f)
                os.replace(gecici, self._KOD_DOSYA)
        except OSError:
            return False
        self._kod_hata = 0
        self._dogru_kod = kod
        self._anahtarlik_kilitli = False
        from . import gizli
        from .servis import arka
        # Parolaların anahtarlığı da yeni kodla korunur. Olmazsa (eski kod uyuşmadı) eski kod bir kez sorulur.
        arka(lambda: gizli.mobil_kod_degistir(eski, kod), lambda ok: self._uyumsuz_ayarla(not ok))
        self.kodDegisti.emit()
        return True

    # ── Parolaların anahtarlığı (gnome-keyring) ────────────────
    # Mobilde giriş ekranı yok: anahtarlığın şifresi kilit kodudur (bkz. gizli.py). Doğru kod girilince kod yalnız
    # bellekte anahtarlığa iletilir ve oturum boyunca bellekte kalır (anahtarlık zaten açık): Ayarlar'da kod ne zaman
    # değişirse değişsin anahtarlığın şifresi de eski koddan yeniye geçer.
    # Açılıştan beri kod hiç girilmediyse anahtarlık kilitlidir: Yüz Tanıma kilidi açmaya yetmez, kod bir kez
    # sorulur (iPadOS'ta yeniden başlattıktan sonraki gibi). Kod yoksa anahtarlık boş şifreyle hemen açılır.
    # Anahtarlık başka (eski) bir kodla korunuyorsa sessizce kilitli bırakılmaz: anahtarlikUyumsuz → kabuk
    # "Eski kodunuzu girin" ekranını açar (KodAyari, kip "anahtarlik") → anahtarlikEskiKod.
    anahtarlikDegisti = Signal()
    anahtarlikSonucu = Signal(bool, int)     # eski kod doğru mu, kalan bekleme (sn)

    def _anahtarlik_baslat(self):
        from . import gizli
        from .servis import arka
        self._dogru_kod = None
        self._anahtarlik_kilitli = False
        self._uyumsuz = False
        if self._kod_oku() is None:
            arka(lambda: gizli.mobil_ac(""), self._acildi)
            return

        def bitti(kilitli):
            self._anahtarlik_kilitli = kilitli is True and self._dogru_kod is None
            self.kodDegisti.emit()
        arka(gizli.mobil_kilitli, bitti)

    def _anahtarligi_ac(self, kod):
        from . import gizli
        from .servis import arka
        self._dogru_kod = kod
        self._anahtarlik_kilitli = False
        arka(lambda: gizli.mobil_ac(kod), self._acildi)

    def _acildi(self, sonuc):
        if sonuc is not None:            # None: anahtarlığa ulaşılamadı (uyumsuzluk değil)
            self._uyumsuz_ayarla(sonuc is False)

    def _uyumsuz_ayarla(self, v):
        if self._uyumsuz != v:
            self._uyumsuz = v
            self.anahtarlikDegisti.emit()

    def _son_kod(self):
        return self._dogru_kod

    anahtarlikUyumsuz = Property(bool, lambda s: s._uyumsuz, notify=anahtarlikDegisti)

    @Slot(str)
    def anahtarlikEskiKod(self, eski):
        """Kurtarma: anahtarlık eski bir kodla korunuyor; kullanıcının girdiği eski kodla şifresi güncel koda çevrilir."""
        if self._bekleme() > 0:
            self.anahtarlikSonucu.emit(False, self._bekleme())
            return
        from . import gizli
        from .servis import arka
        hedef = (self._dogru_kod or "") if self._kod_oku() else ""

        def bitti(ok):
            if ok:
                self._kod_hata = 0
                self._uyumsuz_ayarla(False)
            else:
                self._kod_hata = getattr(self, "_kod_hata", 0) + 1
                n = self._kod_hata
                sure = 900 if n >= 9 else 300 if n >= 7 else 60 if n >= 5 else 0
                if sure:
                    self._kod_kilit = time.time() + sure
            self.kodDegisti.emit()
            self.anahtarlikSonucu.emit(bool(ok), self._bekleme())
        arka(lambda: gizli.mobil_kod_degistir(eski, hedef) if eski != hedef else False, bitti)

    # Kod var ve açılıştan beri girilmedi: Yüz Tanıma yetmez, kod bir kez sorulur (KilitEkrani.qml)
    kodGerekli = Property(bool, lambda s: s._anahtarlik_kilitli and s._kod_oku() is not None, notify=kodDegisti)

    # ── Ekran görüntüsü (grim) ─────────────────────────────────
    ekranResmiAlindi = Signal(str)        # kaydedilen dosya yolu ("" = alınamadı)
    ekranResmiVar = Property(bool, lambda s: bool(shutil.which("grim")), constant=True)

    @Slot(int)
    def ekranResmiAl(self, gecikme):
        """Tüm ekranın görüntüsü ~/Resimler/Ekran Görüntüleri altına (Kontrol Merkezi kapandıktan sonra alınır)."""
        def al():
            from .servis import arka
            ev = os.path.expanduser("~")
            klasor = next((os.path.join(ev, k) for k in ("Resimler", "Pictures") if os.path.isdir(os.path.join(ev, k))),
                          os.path.join(ev, "Resimler"))
            klasor = os.path.join(klasor, "Ekran Görüntüleri")
            yol = os.path.join(klasor, time.strftime("Ekran Resmi %Y-%m-%d %H.%M.%S.png"))

            def is_():
                try:
                    os.makedirs(klasor, exist_ok=True)
                    r = subprocess.run(["grim", yol], capture_output=True, timeout=10)
                    return yol if r.returncode == 0 and os.path.exists(yol) else ""
                except (OSError, subprocess.TimeoutExpired):
                    return ""
            arka(is_, lambda y: self.ekranResmiAlindi.emit(y or ""))
        QTimer.singleShot(max(0, int(gecikme)), al)

    # ── Ekran yönü ─────────────────────────────────────────────
    # Sensör adı (aygıtın doğal yönüne göre) → wlr-randr dönüşü. X606F: panel doğal olarak dikey (1200x1920), phoc'ta
    # yatay = 270 (aygit.conf EKRAN_DONME=90). Doğal yönü yatay olan aygıtta da aynı eşleme geçerlidir.
    _DONUS = {"normal": "normal", "right-up": "270", "bottom-up": "180", "left-up": "90"}
    yonVar = Property(bool, lambda s: bool(shutil.which("monitor-sensor") and shutil.which("wlr-randr")), constant=True)
    yonKilitli = Property(bool, lambda s: bool(s._sistem and s._sistem.ayarlar.get("yon_kilidi") is True), notify=durumDegisti)

    def _yon_izle(self):
        while True:
            try:
                p = subprocess.Popen(["monitor-sensor", "--accel"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                     text=True, preexec_fn=_olumde_kapan)
            except OSError:
                try:
                    p = subprocess.Popen(["monitor-sensor"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                         text=True, preexec_fn=_olumde_kapan)
                except OSError:
                    return
            for satir in p.stdout:
                m = re.search(r"orientation(?: changed)?: ([a-z-]+)", satir)
                if m and m.group(1) in self._DONUS:
                    try:
                        self._yon_olay.emit(m.group(1))
                    except RuntimeError:
                        p.kill()
                        return
            p.wait()
            time.sleep(10)

    def _yon_degisti(self, yon):
        self._yon = yon
        self._yon_uygula()

    def _yon_uygula(self):
        if not self._yon or self.yonKilitli:
            return
        d = self._DONUS[self._yon]
        if d == self._donus:
            return
        self._donus = d
        cikis = aygit.ekran_cikisi()
        from .servis import arka
        arka(lambda: subprocess.run(["wlr-randr", "--output", cikis, "--transform", d],
                                    capture_output=True, timeout=5))

    @Slot(bool)
    def yonKilidiAyarla(self, kilitli):
        if self._sistem:
            self._sistem.ayarla("yon_kilidi", kilitli)
        self.durumDegisti.emit()
        if not kilitli:
            self._yon_uygula()

    # ── Uçak modu ──────────────────────────────────────────────
    ucakModu = Property(bool, lambda s: s._ucak, notify=durumDegisti)

    def _ag_izle(self):
        while True:
            try:
                # Kabuk kapanınca (çökme dahil) nmcli de kapansın: ana süreç ölünce çekirdek SIGTERM gönderir
                p = subprocess.Popen(["nmcli", "monitor"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
                                     preexec_fn=_olumde_kapan)
            except OSError:
                return
            for _ in p.stdout:
                try:
                    self._ag_olay.emit()
                except RuntimeError:
                    p.kill()
                    return
            p.wait()
            time.sleep(10)                 # NetworkManager yeniden başladıysa bir süre sonra yeniden bağlan

    def _ag_degisti(self):
        self._radyo_oku()
        if self._sistem:
            self._sistem._durum_yenile_hemen()

    def _radyo_oku(self):
        def is_():
            try:
                r = subprocess.run(["nmcli", "-t", "-f", "WIFI,WWAN", "radio"], capture_output=True, text=True, timeout=3)
            except (OSError, subprocess.TimeoutExpired):
                return None
            return r.stdout.strip().split(":") if r.returncode == 0 else None

        def bitti(p):
            if not p:
                return
            a = self._sistem.ayarlar if self._sistem else {}
            # Uçak modu: kullanıcı açtıysa ve radyolar hâlâ kapalıysa. Wi‑Fi elle açılınca kendiliğinden kapanır.
            ucak = a.get("ucak_modu") is True and p[0] == "disabled"
            if ucak != self._ucak:
                self._ucak = ucak
                self.durumDegisti.emit()
            if a.get("ucak_modu") is True and p[0] == "enabled" and self._sistem:
                self._sistem.ayarla("ucak_modu", False)
        from .servis import arka
        arka(is_, bitti)

    @Slot(bool)
    def ucakModuAyarla(self, acik):
        self._ucak = acik
        self.durumDegisti.emit()
        if self._sistem:
            self._sistem.ayarla("ucak_modu", acik)
            self._sistem._durum_ekle({"wifiAcik": not acik})

        def is_():
            subprocess.run(["nmcli", "radio", "all", "off" if acik else "on"], capture_output=True, timeout=8)
            if shutil.which("bluetoothctl") and acik:
                subprocess.run(["bluetoothctl", "power", "off"], capture_output=True, timeout=5)
        from .servis import arka
        arka(is_, lambda _: (self._sistem._durum_yenile() if self._sistem else None))

    # ── Uygulama değiştirici kartları ──────────────────────────
    @Slot(str)
    def kartYakala(self, uygulama):
        """Ekranda o an görünen uygulamanın küçük görüntüsü (grim). Ekran kapanmadan, parmak ev çubuğuna değer
        değmez çağrılır; görüntü ~1 sn sonra hazır olur (kartHazir)."""
        if not uygulama or not shutil.which("grim") or self._kart_suruyor:
            return
        dizin = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-kartlar")
        os.makedirs(dizin, exist_ok=True)
        guvenli = re.sub(r"[^A-Za-z0-9._-]", "_", uygulama)
        yol = os.path.join(dizin, "%s-%d.ppm" % (guvenli, int(time.time() * 1000)))

        def is_():
            try:
                r = subprocess.run(["grim", "-s", "0.25", "-t", "ppm", yol], capture_output=True, timeout=8)
            except (OSError, subprocess.TimeoutExpired):
                return None
            if r.returncode != 0 or not os.path.exists(yol):
                return None
            for eski in glob.glob(os.path.join(dizin, guvenli + "-*.ppm")):   # aynı uygulamanın eski kartı silinir
                if eski != yol:
                    try:
                        os.remove(eski)
                    except OSError:
                        pass
            return yol

        def bitti(y):
            if y:
                self._kartlar[uygulama] = "file://" + y
                self.kartHazir.emit(uygulama, "file://" + y)
        from .servis import arka
        self._kart_suruyor = True
        arka(is_, lambda y: (setattr(self, "_kart_suruyor", False), bitti(y)))

    @Slot(str, result=str)
    def kart(self, uygulama):
        return self._kartlar.get(uygulama, "")

    # Buzlu cam zemini (BuzluCam.qml): duvar kâğıdının 48 piksellik örneği, ton rengi üstüne işlenmiş tek opak resim.
    # Ekranda büyütülünce bulanık görünür; kabuk tam ekran zeminde resim + saydam ton yerine tek opak katman çizer
    # (GE8320'de her tam ekran saydam katman ~3 ms). Üretim arka planda (JPEG küçültülerek çözülür), diskte önbelleklenir;
    # hazır olunca buzluSurum artar ve QML bağları yeniden sorar (o arada BuzluCam eski yoldan çizer).
    buzluDegisti = Signal()
    buzluSurum = Property(int, lambda s: getattr(s, "_buzlu_surum", 0), notify=buzluDegisti)

    @staticmethod
    def _buzlu_yol(duvar, renk):
        import hashlib
        yol = duvar[7:] if duvar.startswith("file://") else duvar
        try:
            zaman = os.path.getmtime(yol)
        except OSError:
            return yol, ""
        return yol, os.path.join(os.path.expanduser("~/.cache/angora/buzlu"),
                                 hashlib.md5(f"{yol}|{zaman}|{renk}".encode()).hexdigest()[:16] + ".png")

    @staticmethod
    def _buzlu_uret(yol, hedef, renk):
        from PySide6.QtCore import QSize
        from PySide6.QtGui import QColor, QImage, QImageReader, QPainter
        okuyucu = QImageReader(yol)
        okuyucu.setAutoTransform(True)
        boy = okuyucu.size()
        if boy.isValid() and boy.width() > 0:
            okuyucu.setScaledSize(QSize(48, max(1, round(48 * boy.height() / boy.width()))))
        resim = okuyucu.read()
        if resim.isNull():
            return False
        resim = resim.convertToFormat(QImage.Format_RGB32)
        p = QPainter(resim)
        p.fillRect(resim.rect(), QColor(renk))
        p.end()
        os.makedirs(os.path.dirname(hedef), exist_ok=True)
        gecici = hedef + ".yeni.png"
        if not resim.save(gecici):
            return False
        os.replace(gecici, hedef)
        return True

    @Slot(str, str, result=str)
    def buzlu(self, duvar, renk):
        yol, hedef = self._buzlu_yol(duvar, renk)
        if not hedef:
            return ""
        if os.path.exists(hedef):
            return "file://" + hedef
        bekleyen = self.__dict__.setdefault("_buzlu_bekleyen", set())
        if hedef not in bekleyen:
            bekleyen.add(hedef)
            from .servis import arka

            def bitti(ok):
                bekleyen.discard(hedef)
                if ok:
                    self._buzlu_surum = getattr(self, "_buzlu_surum", 0) + 1
                    self.buzluDegisti.emit()
            arka(lambda: self._buzlu_uret(yol, hedef, renk), bitti)
        return ""

    # ── Donanım tuşları (evdev, salt okuma) ────────────────────
    # iPad gibi:
    #   güç kısa          → ekran kapanır ve kilitlenir (ekran kapalıysa basar basmaz açılır)
    #   güç uzun (0,9 sn) → güç menüsü ("guc-uzun")
    #   güç + ses tuşu    → ekran görüntüsü ("ekran-resmi"); ses değişmez
    #   ses tuşu          → ses bir adım (1/16) değişir, basılı tutulunca tekrarlar; göstergeyi kabuk çizer
    # Ses tuşu kısa bir an (0,12 sn) bekletilir: o sırada güç de basılırsa ekran görüntüsü alınır, ses oynamaz.
    _UZUN_GUC = 0.9
    _BIRLESIK = 0.12
    _TEKRAR_ILK = 0.45
    _TEKRAR = 0.11

    def _tuslari_dinle(self):
        try:
            import select
            import evdev
            from evdev import ecodes as e
        except ImportError:
            print("angora: python3-evdev yok, güç/ses tuşları dinlenmiyor", file=sys.stderr)
            return
        istenen = {e.KEY_POWER: "guc", e.KEY_VOLUMEUP: "ses+", e.KEY_VOLUMEDOWN: "ses-"}
        aygitlar = {}
        yollar = set()
        siniflar = {}                # yol → "klavye" | "fare" | "" (harici klavye/fare takılınca Masaüstü Modu önerilir)

        def tara(ilk=False):
            """Tuş aygıtlarını bulur; sonradan takılanlar (ses tuşlu kulaklık, klavye, fare) boşta yeniden taranır."""
            try:
                mevcut = set(evdev.list_devices())
            except OSError:
                return
            for yol in list(siniflar):
                if yol not in mevcut:
                    tur = siniflar.pop(yol)
                    if tur:
                        self._harici_olay.emit("-" + tur)
            for yol in mevcut:
                if yol in siniflar:
                    continue
                try:
                    a = evdev.InputDevice(yol)
                    yetenek = a.capabilities()
                    ozellik = a.input_props()
                except OSError:
                    continue
                tuslar = yetenek.get(e.EV_KEY, [])
                abs_ = dict(yetenek.get(e.EV_ABS, []))
                rel = yetenek.get(e.EV_REL, [])
                tur = ""
                # Önce klavye: çoğu Bluetooth klavye HID tanımında bir de fare bölümü (REL_X + BTN_LEFT) bildirir;
                # önce fareye bakılınca klavye "fare" sayılıyor, ekran klavyesi fiziksel klavye varken de açılıyordu.
                # (Kılıflardaki gerçek dokunmatik yüzey ayrı bir aygıt düğümü olarak gelir, aşağıda "fare" olur.)
                if all(k in tuslar for k in (e.KEY_A, e.KEY_Z, e.KEY_SPACE, e.KEY_ENTER)):
                    tur = "klavye"
                elif e.REL_X in rel and e.BTN_LEFT in tuslar:
                    tur = "fare"
                elif e.BTN_TOOL_FINGER in tuslar and e.ABS_X in abs_ and e.INPUT_PROP_DIRECT not in ozellik:
                    tur = "fare"                    # dokunmatik yüzey (klavye kılıfı)
                siniflar[yol] = tur
                if tur:
                    self._harici_olay.emit(("=" if ilk else "+") + tur)
                # Dokunmatik denetleyicinin "çift dokun-uyan" KEY_POWER'ı alınmaz (yalnız gerçek düğmeler)
                if any(t in tuslar for t in istenen) and e.ABS_MT_POSITION_X not in abs_ and yol not in yollar:
                    aygitlar[a.fd] = a
                    yollar.add(yol)
                else:
                    a.close()
        tara(ilk=True)
        if not aygitlar:
            print("angora: güç/ses tuşu aygıtı bulunamadı (input grubunda mı?)", file=sys.stderr)
        basili = {}                  # ad → basılma anı
        guc = {"uzun": False, "birlesik": False, "uyandirdi": False}
        bekleyen = {}                # ses tuşu → ilk adımın atılacağı an
        tekrar = {}                  # ses tuşu → sonraki tekrar anı

        def gonder(ad):
            self.tus.emit(ad)        # ana iş parçacığına sıralı bağlantıyla geçer

        def ekran_resmi():
            guc["birlesik"] = True
            bekleyen.clear()
            tekrar.clear()
            gonder("ekran-resmi")

        while True:
            simdi = time.monotonic()
            sinirlar = list(bekleyen.values()) + list(tekrar.values())
            if "guc" in basili and not guc["uzun"] and not guc["birlesik"] and not guc["uyandirdi"]:
                sinirlar.append(basili["guc"] + self._UZUN_GUC)
            bekle = max(0.0, min(sinirlar) - simdi) if sinirlar else 3
            hazir, _, _ = select.select(list(aygitlar), [], [], bekle)
            if not hazir and not sinirlar:
                tara()
            try:
                for fd in hazir:
                    try:
                        olaylar = list(aygitlar[fd].read())
                    except OSError:
                        a = aygitlar.pop(fd, None)
                        if a is not None:
                            yollar.discard(a.path)
                        continue
                    for o in olaylar:
                        if o.type != e.EV_KEY or o.code not in istenen or o.value == 2:
                            continue      # çekirdeğin kendi tekrarı yok sayılır (tekrar burada yapılır)
                        ad = istenen[o.code]
                        t = time.monotonic()
                        if o.value == 1:
                            if ad in basili:
                                continue
                            if ad == "guc":
                                # MTK giriş yığını bazen aynı basışı iki kez üretir (docs/mobil.md)
                                if t - self._son_guc < 0.35:
                                    continue
                                self._son_guc = t
                                basili["guc"] = t
                                guc.update(uzun=False, birlesik=False, uyandirdi=False)
                                if any(k in basili for k in ("ses+", "ses-")):
                                    ekran_resmi()
                                elif self._ekran_kapali:
                                    guc["uyandirdi"] = True
                                    gonder("guc")          # kapalı ekran basar basmaz açılır
                            else:
                                basili[ad] = t
                                if "guc" in basili:
                                    ekran_resmi()
                                else:
                                    bekleyen[ad] = t + self._BIRLESIK
                        else:
                            if ad not in basili:
                                continue
                            basili.pop(ad)
                            if ad == "guc":
                                if not (guc["uzun"] or guc["birlesik"] or guc["uyandirdi"]):
                                    gonder("guc")
                            else:
                                if ad in bekleyen:          # çok kısa basış: adım yine atılır
                                    bekleyen.pop(ad)
                                    if "guc" not in basili:
                                        gonder(ad)
                                tekrar.pop(ad, None)
                simdi = time.monotonic()
                for ad, an in list(bekleyen.items()):
                    if simdi >= an:
                        bekleyen.pop(ad)
                        gonder(ad)
                        tekrar[ad] = basili.get(ad, simdi) + self._TEKRAR_ILK
                for ad, an in list(tekrar.items()):
                    if simdi >= an and ad in basili:
                        gonder(ad)
                        tekrar[ad] = simdi + self._TEKRAR
                if ("guc" in basili and not guc["uzun"] and not guc["birlesik"] and not guc["uyandirdi"]
                        and simdi - basili["guc"] >= self._UZUN_GUC):
                    guc["uzun"] = True
                    gonder("guc-uzun")
            except RuntimeError:
                return               # kabuk kapanıyor

    # ── Şimdi Çalıyor (canlı etkinlik): MPRIS, playerctl --follow ──
    # Yoklama yok: playerctl oynatıcı durumu/parça değişince bir satır yazar. Birden çok oynatıcı varsa çalan öne geçer.
    _medya_olay = Signal(str)
    medyaDegisti = Signal()
    _MEDYA_BICIM = ("{{playerName}}\t{{status}}\t{{xesam:title}}\t{{xesam:artist}}\t{{mpris:artUrl}}"
                    "\t{{mpris:length}}\t{{position}}")

    def _medya_izle(self):
        while True:
            try:
                p = subprocess.Popen(["playerctl", "-a", "metadata", "--follow", "--format", self._MEDYA_BICIM],
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, preexec_fn=_olumde_kapan)
            except OSError:
                return
            for satir in p.stdout:
                try:
                    self._medya_olay.emit(satir.rstrip("\n"))
                except RuntimeError:
                    p.kill()
                    return
            p.wait()
            time.sleep(5)

    def _medya_geldi(self, satir):
        oyuncular = getattr(self, "_oyuncular", {})
        p = (satir.split("\t") + [""] * 7)[:7]
        if not p[0]:
            return
        if not p[1] or p[1] == "Stopped" or not p[2]:
            oyuncular.pop(p[0], None)           # oynatıcı kapandı / durdu
        else:
            oyuncular[p[0]] = {"oyuncu": p[0], "durum": p[1], "baslik": p[2], "sanatci": p[3], "kapak": medya_kapagi(p[4]),
                               "sure": int(p[5]) / 1e6 if p[5].isdigit() else 0,
                               "konum": int(p[6]) / 1e6 if p[6].isdigit() else 0,
                               "oynuyor": p[1] == "Playing", "zaman": time.time()}
        self._oyuncular = oyuncular
        self.medyaDegisti.emit()

    def _medya(self):
        l = list(getattr(self, "_oyuncular", {}).values())
        if not l:
            return {"var": False}
        l.sort(key=lambda x: (not x["oynuyor"], -x["zaman"]))
        return dict(l[0], var=True)

    medya = Property("QVariantMap", _medya, notify=medyaDegisti)

    @Slot(str, str)
    def medyaKomut(self, oyuncu, komut):
        if komut in ("play-pause", "next", "previous"):
            subprocess.Popen(["playerctl"] + (["-p", oyuncu] if oyuncu else []) + [komut],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # ── Harici klavye / fare ───────────────────────────────────
    # hariciTakildi("klavye" | "fare"): oturum sırasında takıldı (kabuk Masaüstü Modunu önerir);
    # hariciCikti: çıkarıldı. hariciler: şu an bağlı olanların türleri.
    _harici_olay = Signal(str)
    hariciTakildi = Signal(str)
    hariciCikti = Signal(str)
    hariciDegisti = Signal()

    def _harici_geldi(self, olay):
        isaret, tur = olay[0], olay[1:]
        l = getattr(self, "_hariciler", [])
        if isaret in "+=":
            l = l + [tur]
        elif tur in l:
            l = list(l)
            l.remove(tur)
        self._hariciler = l
        self.hariciDegisti.emit()
        if isaret == "+":
            self.hariciTakildi.emit(tur)
        elif isaret == "-":
            self.hariciCikti.emit(tur)

    hariciler = Property("QStringList", lambda s: getattr(s, "_hariciler", []), notify=hariciDegisti)

    # ── USB kablosu: Yalnızca şarj / Tanılama portu (usb_modu.py, /usr/lib/angora/usb-modu) ──
    # Bilgisayara takılınca usbTakildi → kabuk Android'deki gibi "USB bağlandı — ne yapılsın?" kartını açar.
    # Takma/çıkarma yoklanmaz: "udevadm monitor" power_supply olaylarını bildirir, kısa gecikmeyle bir kez okunur.
    _usb_olay = Signal()
    usbDegisti = Signal()
    usbTakildi = Signal()
    usbSonuc = Signal(bool, str)             # kip değişti mi, hata iletisi

    def _usb_hazirla(self):
        from . import usb_modu
        self._usb = usb_modu.bilgi()
        self._usb_gecikme = QTimer(self)
        self._usb_gecikme.setSingleShot(True)
        self._usb_gecikme.setInterval(400)
        self._usb_gecikme.timeout.connect(self._usb_oku)
        self._usb_olay.connect(self._usb_gecikme.start)
        if self._usb.get("destek") and shutil.which("udevadm"):
            threading.Thread(target=self._usb_izle, daemon=True).start()

    def _usb_izle(self):
        try:
            p = subprocess.Popen(["udevadm", "monitor", "--udev", "--subsystem-match=power_supply"],
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        except OSError:
            return
        for satir in p.stdout:
            if "power_supply" in satir:
                self._usb_olay.emit()

    def _usb_oku(self):
        from . import usb_modu
        eski = self._usb.get("kablo", "")
        self._usb = usb_modu.bilgi()
        self.usbDegisti.emit()
        if self._usb.get("kablo") == "bilgisayar" and eski != "bilgisayar":
            self.usbTakildi.emit()

    usb = Property("QVariantMap", lambda s: s._usb, notify=usbDegisti)

    @Slot(str)
    def usbModuAyarla(self, kip):
        from . import usb_modu
        from .servis import arka

        def bitti(r):
            ok, ileti = r if r else (False, "USB ayarı değiştirilemedi.")
            self._usb = usb_modu.bilgi()
            self.usbDegisti.emit()
            self.usbSonuc.emit(ok, ileti)
        arka(lambda: usb_modu.ayarla(kip), bitti)

    # ── Ses tuşları: anında gösterge, sırayla uygulanan düzey ─────
    # pactl her çağrıda ~50-150 ms sürer; basılı tutarken çağrılar üst üste binmesin diye düzey bellekte (Sistem.durum,
    # kaydırıcıyla aynı kaynak) hesaplanır, gösterge hemen güncellenir ve ses_yazici yalnız en son düzeyi yazar.
    # Her basış %5 (SES_ADIM): gösterge, Denetim Merkezi kaydırıcısı ve çıkışın gerçek düzeyi aynı tam yüzde.
    sesGostergesi = Signal(int, bool)        # düzey (0..100, -1 = çıkış yok), sessiz

    @Slot(int)
    def sesAdim(self, yon):
        """Ses tuşu: ±%5 kademe. Düzey Sistem.durum'dan (Denetim Merkezi kaydırıcısıyla aynı kaynak) alınır."""
        if not pactl_var():
            if self._sistem:
                self._sistem.tus("ses+" if yon > 0 else "ses-")
            return
        d = self._sistem.durum if self._sistem else {}
        if d.get("sesVar") is False:
            self.sesGostergesi.emit(-1, False)
            return
        simdi = 0 if d.get("sessiz") else int(d.get("ses", 50))
        yeni = ses_kademe(simdi, yon)
        ses_yazici.yaz(yeni)
        if self._sistem:
            self._sistem._durum_ekle({"ses": yeni, "sessiz": yeni == 0})
        self.sesGostergesi.emit(yeni, yeni == 0)
        if yeni > 0 and yeni != simdi:
            from . import sesler
            sesler.cal("ses")

    # ── Güç menüsü ─────────────────────────────────────────────
    @Slot(str)
    def guc(self, ne):
        """kapat / yeniden (logind; polkit kuralı cihaz sahibine parola sormaz)."""
        komut = {"kapat": ["systemctl", "poweroff"], "yeniden": ["systemctl", "reboot"]}.get(ne)
        if komut:
            subprocess.Popen(komut, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
