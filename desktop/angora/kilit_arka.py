"""Kilit ekranı arka ucu: oturum sahibinin parolasını PAM ile doğrular (libpam, ctypes). QML'de 'Kilit'."""
import ctypes
import ctypes.util
import getpass
import glob
import json
import os
import pwd
import re
import subprocess
import threading

from PySide6.QtCore import QObject, Signal, Slot, Property

PAM_SERVIS = "angora-kilit" if os.path.exists("/etc/pam.d/angora-kilit") else "login"
PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_ON = 1, 2


class _Mesaj(ctypes.Structure):
    _fields_ = [("msg_style", ctypes.c_int), ("msg", ctypes.c_char_p)]


class _Yanit(ctypes.Structure):
    _fields_ = [("resp", ctypes.c_char_p), ("resp_retcode", ctypes.c_int)]


_KONUSMA = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(_Mesaj)),
                            ctypes.POINTER(ctypes.POINTER(_Yanit)), ctypes.c_void_p)


class _Konusma(ctypes.Structure):
    _fields_ = [("conv", _KONUSMA), ("appdata_ptr", ctypes.c_void_p)]


def pam_dogrula(kullanici, parola):
    libpam = ctypes.CDLL(ctypes.util.find_library("pam") or "libpam.so.0")
    libc = ctypes.CDLL(ctypes.util.find_library("c"))
    libc.calloc.restype = ctypes.c_void_p
    libc.strdup.restype = ctypes.c_void_p
    libc.strdup.argtypes = [ctypes.c_char_p]
    sifre = parola.encode()

    @_KONUSMA
    def konus(n, mesajlar, yanit_ptr, _veri):
        adres = libc.calloc(n, ctypes.sizeof(_Yanit))
        yanitlar = ctypes.cast(adres, ctypes.POINTER(_Yanit))
        for i in range(n):
            if mesajlar[i].contents.msg_style in (PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_ON):
                yanitlar[i].resp = ctypes.cast(libc.strdup(sifre), ctypes.c_char_p)
                yanitlar[i].resp_retcode = 0
        yanit_ptr[0] = yanitlar
        return 0

    tutamac = ctypes.c_void_p()
    libpam.pam_start.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(_Konusma), ctypes.POINTER(ctypes.c_void_p)]
    libpam.pam_authenticate.argtypes = [ctypes.c_void_p, ctypes.c_int]
    libpam.pam_acct_mgmt.argtypes = [ctypes.c_void_p, ctypes.c_int]
    libpam.pam_setcred.argtypes = [ctypes.c_void_p, ctypes.c_int]
    libpam.pam_end.argtypes = [ctypes.c_void_p, ctypes.c_int]
    konusma = _Konusma(konus, None)
    kod = libpam.pam_start(PAM_SERVIS.encode(), kullanici.encode(), ctypes.byref(konusma), ctypes.byref(tutamac))
    if kod != 0:
        return False
    kod = libpam.pam_authenticate(tutamac, 0)
    if kod == 0:
        libpam.pam_setcred(tutamac, 0x0008)  # PAM_REFRESH_CRED
    libpam.pam_end(tutamac, kod)
    return kod == 0


def memoji_resmi():
    """Hesap resmi yoksa kullanılacak Memoji: kayıtlı ilk Memoji'nin gülümseyen çıkartması (Memoji Stüdyosu üretir)."""
    try:
        with open(os.path.expanduser("~/.config/angora/memoji.json"), encoding="utf-8") as f:
            liste = [m for m in json.load(f) if isinstance(m, dict)]
    except (OSError, ValueError):
        return ""
    onbellek = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "angora", "memoji")
    for m in liste:
        kimlik = "".join(c for c in str(m.get("kimlik") or "memoji") if c.isalnum() or c in "-_") or "memoji"
        for ifade in ("gulumse", "normal"):
            yol = os.path.join(onbellek, kimlik, ifade + ".png")
            # birkaç KB'tan küçük çıkartma boştur (tablette 3B çekim boş/şerit veriyordu)
            if os.path.isfile(yol) and os.path.getsize(yol) > 4096:
                return yol
    # Tablet: 3B çıkartma çizilmez; Memoji'nin hazır yüzünün önceden çizilmiş resmi (memoji3b/hazir_uret.py)
    if liste:
        yol = os.path.join(HAZIR_DIZIN, en_yakin_hazir(liste[0]), "gulumse.png")
        if os.path.isfile(yol):
            return yol
    return ""


HAZIR_DIZIN = "/usr/share/angora/memoji3b/hazir"


def en_yakin_hazir(m):
    """Memoji'nin hazır yüzü: seçildiği hazır yüz ("hazir"), yoksa parçaları en çok tutan (Memoji Stüdyosu ile aynı kural)."""
    try:
        with open(os.path.join(HAZIR_DIZIN, "hazir.json"), encoding="utf-8") as f:
            hazirlar = json.load(f)
    except (OSError, ValueError):
        return "varsayilan"
    kodlar = [h.get("kod") for h in hazirlar]
    if m.get("hazir") in kodlar:
        return m["hazir"]
    en, en_puan = "varsayilan", 0
    for h in hazirlar:
        puan = sum((2 if k in ("sac", "ten", "sakal") else 1) for k, v in (h.get("a") or {}).items()
                   if k != "ince" and m.get(k) == v)
        if puan > en_puan:
            en, en_puan = h.get("kod"), puan
    return en


def _giris_kullanicilari():
    """Giriş ekranında görünen insan hesapları (uid 1000–59999, oturum açabilen kabuk)."""
    try:
        kabuklar = {s.strip() for s in open("/etc/shells") if s.strip() and not s.startswith("#")}
    except OSError:
        kabuklar = set()
    return [k.pw_name for k in pwd.getpwall()
            if 1000 <= k.pw_uid < 60000 and k.pw_name != "angora-ilk"
            and (k.pw_shell in kabuklar if kabuklar else not k.pw_shell.endswith(("nologin", "false")))]


class KilitArka(QObject):
    sonuc = Signal(bool)

    def __init__(self):
        super().__init__()
        self._kullanici = getpass.getuser()
        try:
            self._tam = pwd.getpwnam(self._kullanici).pw_gecos.split(",")[0] or self._kullanici
        except KeyError:
            self._tam = self._kullanici
        from PySide6.QtGui import QGuiApplication
        uyg = QGuiApplication.instance()
        if uyg:
            uyg.primaryScreenChanged.connect(lambda _e: self.birincilDegisti.emit())

    kullanici = Property(str, lambda s: s._kullanici, constant=True)
    tamAd = Property(str, lambda s: s._tam, constant=True)
    avatar = Property(str, lambda s: next((y for y in (os.path.expanduser("~/.face"), f"/var/lib/AccountsService/icons/{s._kullanici}")
                                           if os.path.isfile(y)), ""), constant=True)
    # Hesap resmi yoksa Memoji; başka hesap varsa "Kullanıcı Değiştir"
    memoji = Property(str, lambda s: memoji_resmi(), constant=True)
    digerKullanici = Property(bool, lambda s: any(k != s._kullanici for k in _giris_kullanicilari()), constant=True)

    birincilDegisti = Signal()

    def _birincil(self):
        from PySide6.QtGui import QGuiApplication
        e = QGuiApplication.primaryScreen()
        return e.name() if e else ""
    # Şifre alanı yalnız birincil ekranda; diğer ekranlarda duvar kâğıdı + saat
    birincilEkran = Property(str, _birincil, notify=birincilDegisti)

    @Slot()
    def kullaniciDegistir(self):
        """Oturum kilitli kalır, giriş ekranı açılır (SDDM hızlı kullanıcı değiştirme)."""
        koltuk = os.environ.get("XDG_SEAT_PATH") or "/org/freedesktop/DisplayManager/Seat0"
        try:
            subprocess.run(["dbus-send", "--system", "--type=method_call", "--dest=org.freedesktop.DisplayManager",
                           koltuk, "org.freedesktop.DisplayManager.Seat.SwitchToGreeter"], timeout=5)
        except (OSError, subprocess.SubprocessError):
            pass

    @Slot(result=int)
    def capsLock(self):
        """Caps Lock ışığı (çekirdek klavye LED'i; KWin günceller): 1 açık, 0 kapalı, -1 LED yok (arayüz tuşlardan tahmin eder)."""
        durum = -1
        for y in glob.glob("/sys/class/leds/*::capslock/brightness"):
            try:
                if int(open(y).read().strip() or 0) > 0:
                    return 1
                durum = 0
            except (OSError, ValueError):
                pass
        return durum

    @staticmethod
    def _klavye(yontem):
        r = subprocess.run(["dbus-send", "--session", "--print-reply", "--dest=org.kde.keyboard", "/Layouts",
                            "org.kde.KeyboardLayouts." + yontem], capture_output=True, text=True, timeout=1)
        return r.stdout if r.returncode == 0 else ""

    @Slot(result="QVariantMap")
    def klavyeDuzeni(self):
        """Etkin klavye düzeni: {kisa: "TR", sayi: düzen sayısı}. KWin'e sorulur; yanıt yoksa boş."""
        try:
            liste = re.findall(r'string "([^"]*)"', self._klavye("getLayoutsList"))[0::3]
            no = re.search(r"uint32 (\d+)", self._klavye("getLayout"))
        except (OSError, subprocess.SubprocessError):
            return {"kisa": "", "sayi": 0}
        i = int(no.group(1)) if no else -1
        return {"kisa": liste[i].upper() if 0 <= i < len(liste) else "", "sayi": len(liste)}

    @Slot()
    def klavyeDegistir(self):
        try:
            self._klavye("switchToNextLayout")
        except (OSError, subprocess.SubprocessError):
            pass

    @Slot(str)
    def dogrula(self, parola):
        # PAM birkaç saniye bekletebilir (yanlış parolada gecikme); arayüzü dondurmamak için iş parçacığında
        from .servis import arka
        arka(lambda: pam_dogrula(self._kullanici, parola), lambda ok: self.sonuc.emit(bool(ok)))

    @Slot(str, result=float)
    def parlaklik(self, yol):
        """Duvar kâğıdının ortalama parlaklığı (0–1). Açık renkli duvar kâğıdında yazılar okunsun diye arayüz
        zemini buna göre biraz daha koyulaştırır."""
        from PySide6.QtGui import QImageReader
        from PySide6.QtCore import QSize
        okuyucu = QImageReader(yol)
        okuyucu.setScaledSize(QSize(24, 24))   # tam boy açmadan küçük oku
        r = okuyucu.read()
        if r.isNull():
            return 0.0
        toplam = 0.0
        for y in range(r.height()):
            for x in range(r.width()):
                c = r.pixelColor(x, y)
                toplam += 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF()
        return toplam / (r.width() * r.height())
