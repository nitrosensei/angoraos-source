"""AngoraOS Mobile ekran klavyesi (squeekboard) denetimi. Kabukta MobilArka içinde yaşar: QML'de `Mobil.klavye`.

- Görünürlük: squeekboard'un D-Bus arayüzü (sm.puri.OSK0: Visible özelliği, SetVisible). Kabuk ana ekrana dönünce,
  uygulama değiştirici / kilit açılınca klavyeyi kapatır; uygulamaya dönünce geri açar. "Klavyeyi gizle" tutamağı.
  squeekboard'un SetVisible(false/true) zorlaması, yazı alanı etkinliği değişince (odak çıkışı/girişi) kendiliğinden
  sıfırlanır; bu yüzden zorla gösterilen klavye alan kapanınca yine kapanır.
- Fiziksel klavye (USB/Bluetooth, MobilArka.hariciler'de "klavye") bağlıyken ekran klavyesi kendiliğinden açılmaz
  (gsettings screen-keyboard-enabled), çıkarılınca geri gelir; istenirse elle açılır (goster(true)).
- Ayarlar (~/.config/angora/ayarlar.json, Ayarlar > Klavye > Ekran Klavyesi):
    klavye_duzenler   ["tr", "tr+f", "us"] alt kümesi; ilki varsayılan (fiziksel klavyenin de düzeni). 🌐 tuşu geçiş
    klavye_tema       "sistem" | "acik" | "koyu"
    klavye_tus        "klasik" | "duz" | "cerceve"     (tuş biçimi)
    klavye_boyut      "kucuk" | "normal" | "buyuk"
    klavye_bolunmus   yatay ekranda tuşlar iki yana ayrılır (başparmakla yazmak için)
    klavye_ses        tuş sesi;  klavye_titresim  dokunsal geri bildirim (titreşim motoru)
    klavye_fiziksel   fiziksel klavye bağlıyken ekran klavyesini gizle (varsayılan açık)
  Tema ve tuş biçimi GTK kullanıcı CSS'iyle (~/.config/gtk-3.0/gtk.css, yalnız sq_* seçicileri) uygulanır; GTK bu
  dosyayı açılışta okuduğu için squeekboard yeniden başlatılır (~0,5 sn). Boyut ve düzenler canlı uygulanır.
- Tuş sesi/titreşim: squeekboard her tuşta libfeedback ile org.sigxcpu.Feedback'e "button-pressed" olayı yollar.
  feedbackd bu aygıtın titreşim motorunu (LED sınıfı "vibrator") sürmediği için o adı kabuk üstlenir: kısa bir tık
  sesi (PulseAudio, açık tutulan düşük gecikmeli akış) ve/veya kısa titreşim.
"""
import ctypes
import math
import os
import random
import struct
import sys
import subprocess
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, ClassInfo
from PySide6.QtDBus import QDBusConnection, QDBusMessage

from . import aygit

OSK =("sm.puri.OSK0", "/sm/puri/OSK0", "sm.puri.OSK0")
SQ_DIZIN = os.path.expanduser("~/.local/share/squeekboard/keyboards")
GTK_CSS = os.path.expanduser("~/.config/gtk-3.0/gtk.css")
CSS_BAS = "/* angora-klavye: başlangıç (Ayarlar > Klavye, elle düzenlemeyin) */"
CSS_SON = "/* angora-klavye: bitiş */"
DUZENLER = ("tr", "tr+f", "us")
BOYUTLAR = {"kucuk": 0.85, "normal": 1.0, "buyuk": 1.2}
TITRESIM = aygit.titresim()          # titreşim motoru (profil ya da sysfs algılama); yoksa None


def osk_goster(acik):
    """Ekran klavyesini aç/kapat (yanıt beklenmez). Uygulamalar Sistem.klavyeGoster ile de çağırır."""
    b = QDBusConnection.sessionBus()
    if not b.isConnected():
        return
    m = QDBusMessage.createMethodCall(OSK[0], OSK[1], OSK[2], "SetVisible")
    m.setArguments([bool(acik)])
    b.send(m)


def _gsettings(*arg):
    try:
        subprocess.run(["gsettings", "set"] + list(arg), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
    except (OSError, subprocess.TimeoutExpired):
        pass


# ── Görünüm: GTK kullanıcı CSS'i (yalnız squeekboard seçicileri) ──
def _renkler(koyu, vurgu):
    if koyu:
        return {"zemin": "#1C1C1E", "tus": "#545458", "tus_bas": "#7A7A80", "ozel": "#333336", "ozel_bas": "#545458",
                "yazi": "#FFFFFF", "golge": "rgba(0,0,0,0.55)", "cerceve": "rgba(255,255,255,0.28)", "vurgu": vurgu}
    return {"zemin": "#D2D4DA", "tus": "#FFFFFF", "tus_bas": "#B4B8C0", "ozel": "#ACB1BB", "ozel_bas": "#FFFFFF",
            "yazi": "#000000", "golge": "rgba(0,0,0,0.30)", "cerceve": "rgba(0,0,0,0.30)", "vurgu": vurgu}


def klavye_css(koyu, tus, vurgu):
    r = _renkler(koyu, vurgu or "#0A84FF")
    ozel = ("sq_button.special, sq_button.special-2, sq_button.special-3, sq_button.change-view, sq_button.change-view-2, "
            "sq_button.change-view-3, sq_button.altline, sq_button.wide, sq_button.emoji-group, sq_button.character-group")
    harf = "sq_button, sq_button.subtle-highlight, sq_button.subtle-highlight-2, sq_button.fill, sq_button.large"
    if tus == "duz":           # düz: gölgesiz, az yuvarlak
        kenar, golge, tus_zemin, ozel_zemin, sinir = "5px", "none", r["tus"], r["ozel"], "none"
    elif tus == "cerceve":     # çerçeveli: saydam tuş, ince kenar çizgisi
        kenar, golge, tus_zemin, ozel_zemin = "8px", "none", "transparent", "alpha(%s, 0.35)" % r["ozel"]
        sinir = "1px solid %s" % r["cerceve"]
    else:                      # klasik (iPad): yuvarlak köşe, alt gölge
        kenar, golge, tus_zemin, ozel_zemin, sinir = "7px", "0 1px 0 0 %s" % r["golge"], r["tus"], r["ozel"], "none"
    return "\n".join([
        CSS_BAS,
        "sq_view { background-color: %s; background-image: none; box-shadow: none; color: %s; }" % (r["zemin"], r["yazi"]),
        "%s { color: %s; background: %s; background-image: none; border-radius: %s; box-shadow: %s; border: %s; }"
        % (harf, r["yazi"], tus_zemin, kenar, golge, sinir),
        "%s { color: %s; background: %s; background-image: none; border-radius: %s; box-shadow: %s; border: %s; }"
        % (ozel, r["yazi"], ozel_zemin, kenar, golge, sinir),
        "sq_button:active { background: %s; }" % r["tus_bas"],
        "sq_button.special:active, sq_button.special-2:active, sq_button.change-view:active, sq_button.change-view-2:active, "
        "sq_button.wide:active, sq_button.emoji-group:active { background: %s; }" % r["ozel_bas"],
        "sq_button.latched { background: %s; color: %s; }" % (r["tus"] if tus != "cerceve" else r["yazi"],
                                                            r["yazi"] if tus != "cerceve" else r["zemin"]),
        "sq_button.locked { background: %s; color: #FFFFFF; }" % r["vurgu"],
        "#Return { background: %s; color: #FFFFFF; border: none; }" % r["vurgu"],
        "#Return:active { background: mix(%s, black, 0.25); }" % r["vurgu"],
        # Satır sonu dolgusu ve bölünmüş klavyenin ortası: tuş değil, boşluk
        "sq_button.placeholder, sq_button.placeholder-2, sq_button.placeholder:active, sq_button.bosluk, sq_button.bosluk:active "
        "{ background: transparent; box-shadow: none; border: none; }",
        CSS_SON, ""])


def css_yaz(icerik):
    """gtk.css'teki yalnız kendi bölümümüzü değiştirir (başka içerik korunur). Değiştiyse True."""
    try:
        eski = open(GTK_CSS, encoding="utf-8").read()
    except OSError:
        eski = ""
    bas, son = eski.find(CSS_BAS), eski.find(CSS_SON)
    disi = (eski[:bas] + eski[son + len(CSS_SON):].lstrip("\n")) if bas >= 0 and son > bas else eski
    yeni = (disi.rstrip("\n") + "\n\n" if disi.strip() else "") + icerik
    if yeni == eski:
        return False
    os.makedirs(os.path.dirname(GTK_CSS), exist_ok=True)
    gecici = GTK_CSS + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        f.write(yeni)
    os.replace(gecici, GTK_CSS)
    return True


# ── Bölünmüş klavye (yatay ekran, "_wide" düzenleri) ──
# Her satır (sol, sağ): ortaya saydam boşluk girer. Türkçe düzenlerde Çğ (aksanlı harfler) görünümü de vardır.
_HARF = {
    "tr": ([("q w e r t y", "u ı o p ğ ü"), ("a s d f g h", "j k l ş i"), ("show_upper z x c v b", "n m ö ç BackSpace")],
           [("Q W E R T Y", "U I O P Ğ Ü"), ("A S D F G H", "J K L Ş İ"), ("show_upper Z X C V B", "N M Ö Ç BackSpace")]),
    "tr+f": ([("f g ğ ı o d", "r n h p q w"), ("u i e a ü t", "k m l y ş x"), ("show_upper j ö v c ç", "z s b BackSpace")],
             [("F G Ğ I O D", "R N H P Q W"), ("U İ E A Ü T", "K M L Y Ş X"), ("show_upper J Ö V C Ç", "Z S B BackSpace")]),
    "us": ([("q w e r t", "y u i o p"), ("a s d f g", "h j k l"), ("show_upper z x c v", "b n m BackSpace")],
           [("Q W E R T", "Y U I O P"), ("A S D F G", "H J K L"), ("show_upper Z X C V", "B N M BackSpace")]),
}
_RAKAM = [("1 2 3 4 5", "6 7 8 9 0"), ("@ # ₺ % &", "- _ + ( )"), ("show_symbols ; \" '", ": = ? ! BackSpace")]
_SEMBOL = [("~ ` € | ·", "√ µ ÷ × ¶"), ("© ® £ $ ¥", "^ ° * { }"), ("show_numbers \\ / §", "< > [ ] BackSpace")]
_AKSAN = [("ä æ é ö ü", "Ä Æ É Ö Ü"), ("à â ê î ô", "À Â Ê Î Ô"), ("show_numbers ğ ç ş", "Ğ Ç Ş ß BackSpace")]


def _q(s):
    import json
    return json.dumps(s, ensure_ascii=False)


def bolunmus_yaml(duzen):
    tr = duzen != "us"
    harf, buyuk = _HARF[duzen]
    alt = lambda gecis: ("%s %spreferences space" % (gecis, "show_eschars " if tr else ""), "space2 , . Return")
    gorunumler = {"base": harf + [alt("show_numbers")], "upper": buyuk + [alt("show_numbers")],
                  "numbers": _RAKAM + [alt("show_letters")], "symbols": _SEMBOL + [alt("show_letters")]}
    if tr:
        gorunumler["eschars"] = _AKSAN + [alt("show_letters")]
    s = ["# AngoraOS bölünmüş ekran klavyesi (%s) — Ayarlar > Klavye > Bölünmüş klavye; otomatik üretilir" % duzen, "---",
         "outlines:",
         "    default:     { width: 44.8, height: 42 }",
         "    change-view: { width: 67.2, height: 42 }",
         "    special:     { width: 44.8, height: 42 }",
         "    special-2:   { width: 67.2, height: 42 }",
         "    spaceline:   { width: 112, height: 42 }",
         "    bosluk:      { width: 150, height: 42 }",
         "", "views:"]
    for ad, satirlar in gorunumler.items():
        s.append("    %s:" % ad)
        for sol, sag in satirlar:
            s.append("        - " + _q(sol + " bosluk " + sag))
    s += ["", "buttons:",
          "    show_upper:", "        action:", "            locking:", '                lock_view: "upper"',
          '                unlock_view: "base"', '        outline: "change-view"', '        icon: "key-shift"',
          "    BackSpace:", '        outline: "special-2"', '        icon: "edit-clear-symbolic"', '        action: "erase"',
          "    preferences:", '        action: "show_prefs"', '        outline: "special"', '        icon: "keyboard-mode-symbolic"',
          "    show_numbers:", "        action:", '            set_view: "numbers"', '        outline: "change-view"', '        label: "123"',
          "    show_letters:", "        action:", '            set_view: "base"', '        outline: "change-view"', '        label: "ABC"',
          "    show_symbols:", "        action:", '            set_view: "symbols"', '        outline: "change-view"', '        label: "*/="',
          "    show_eschars:", "        action:", "            locking:", '                lock_view: "eschars"',
          '                unlock_view: "base"', '        outline: "change-view"', '        label: "Çğ"',
          "    space:", '        outline: "spaceline"', '        text: " "',
          "    space2:", '        outline: "spaceline"', '        text: " "',
          "    bosluk:", '        outline: "bosluk"', '        text: ""',
          "    Return:", '        outline: "special-2"', '        icon: "key-enter"', '        keysym: "Return"', ""]
    return "\n".join(s)


def bolunmus_kur(acik):
    """Açıkken her düzenin _wide dosyası kullanıcı dizinine yazılır (squeekboard önce oraya bakar); kapalıyken silinir."""
    for d in DUZENLER:
        yol = os.path.join(SQ_DIZIN, d + "_wide.yaml")
        try:
            if acik:
                os.makedirs(SQ_DIZIN, exist_ok=True)
                icerik = bolunmus_yaml(d)
                try:
                    if open(yol, encoding="utf-8").read() == icerik:
                        continue
                except OSError:
                    pass
                with open(yol, "w", encoding="utf-8") as f:
                    f.write(icerik)
            elif os.path.exists(yol) and open(yol, encoding="utf-8").readline().startswith("# AngoraOS"):
                os.remove(yol)
        except OSError:
            pass


# ── Tuş sesi: PulseAudio pa_simple, düşük gecikmeli akış (ilk tuşta açılır, 8 sn boşta kapanır) ──
class _PaBufAttr(ctypes.Structure):
    _fields_ = [("maxlength", ctypes.c_uint32), ("tlength", ctypes.c_uint32), ("prebuf", ctypes.c_uint32),
                ("minreq", ctypes.c_uint32), ("fragsize", ctypes.c_uint32)]


class _PaSpec(ctypes.Structure):
    _fields_ = [("format", ctypes.c_int), ("rate", ctypes.c_uint32), ("channels", ctypes.c_uint8)]


def _tik_sesi(hiz=48000):
    """iPad klavyesine benzer kısa, yumuşak tık (≈14 ms): tiz bir çınlama + hızla sönen kısa gürültü."""
    rnd = random.Random(7)
    n = int(hiz * 0.014)
    ornek = []
    for i in range(n):
        t = i / hiz
        v = 0.30 * math.sin(2 * math.pi * 2100 * t) * math.exp(-t / 0.0022) \
            + 0.22 * (rnd.random() * 2 - 1) * math.exp(-t / 0.0009)
        ornek.append(int(max(-1, min(1, v)) * 32767 * 0.8))
    return struct.pack("<%dh" % n, *ornek)


class _TikCalar:
    def __init__(self):
        self._lib = None
        self._akis = None
        self._ses = _tik_sesi()
        self._olay = threading.Event()
        self._is = None
        self._son = 0.0
        try:
            self._lib = ctypes.CDLL("libpulse-simple.so.0")
            self._lib.pa_simple_new.restype = ctypes.c_void_p
            self._lib.pa_simple_write.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_int)]
            self._lib.pa_simple_free.argtypes = [ctypes.c_void_p]
        except OSError:
            self._lib = None

    def cal(self):
        if not self._lib:
            return
        self._olay.set()
        if self._is is None or not self._is.is_alive():
            self._is = threading.Thread(target=self._dongu, daemon=True)
            self._is.start()

    def _aygit(self):
        """Droid ses kartında varsayılan çıkış "deep_buffer" (müzik için büyük tampon, ~yüzlerce ms gecikme): tık sesi
        aynı kartın düşük gecikmeli "primary_output" çıkışına gider."""
        try:
            bilgi = subprocess.run(["pactl", "info"], capture_output=True, text=True, timeout=3,
                                   env=dict(os.environ, LC_ALL="C")).stdout
            v = next((s.split(":", 1)[1].strip() for s in bilgi.splitlines() if s.startswith("Default Sink:")), "")
        except (OSError, subprocess.TimeoutExpired):
            return None
        return b"sink.primary_output" if v == "sink.deep_buffer" else None

    def _ac(self):
        spec = _PaSpec(3, 48000, 1)                              # PA_SAMPLE_S16LE, 48 kHz, tek kanal
        ust = ctypes.c_uint32(-1).value
        attr = _PaBufAttr(ust, 48000 * 2 * 40 // 1000, 48000 * 2 * 8 // 1000, ust, ust)   # 40 ms hedef, 8 ms ön tampon
        hata = ctypes.c_int(0)
        self._akis = self._lib.pa_simple_new(None, b"AngoraOS", 1, self._aygit(), b"Klavye", ctypes.byref(spec), None,
                                             ctypes.byref(attr), ctypes.byref(hata))

    def _dongu(self):
        while True:
            if not self._olay.wait(8):
                break                                            # 8 sn tuşa basılmadı: ses aygıtı serbest kalsın
            self._olay.clear()
            if not self._akis:
                self._ac()
                if not self._akis:
                    return
            hata = ctypes.c_int(0)
            if self._lib.pa_simple_write(self._akis, self._ses, len(self._ses), ctypes.byref(hata)) < 0:
                self._lib.pa_simple_free(self._akis)
                self._akis = None
        if self._akis:
            self._lib.pa_simple_free(self._akis)
            self._akis = None


@ClassInfo({"D-Bus Interface": "org.sigxcpu.Feedback"})
class _GeriBildirim(QObject):
    """feedbackd yerine: squeekboard'un (libfeedback) olaylarını karşılar."""
    olay = Signal(str)

    def __init__(self):
        super().__init__()
        self._sayac = 0

    @Slot(str, str, "QVariantMap", int, result="uint")
    def TriggerFeedback(self, uygulama, olay, ipuclari, sure):
        self.olay.emit(olay)
        self._sayac += 1
        return self._sayac

    @Slot("uint")
    def EndFeedback(self, kimlik):
        pass


class KlavyeArka(QObject):
    degisti = Signal()

    def __init__(self, mobil=None, sistem=None):
        super().__init__()
        self._mobil = mobil
        self._sistem = sistem
        self._acik = False
        self._fiziksel = False
        self._son = {}                    # son uygulanan ayarlar (yalnız değişen uygulanır)
        self._yeniden = False             # squeekboard bilerek yeniden başlatılıyor
        self._tik = _TikCalar()
        self._titresim_yok = False
        b = QDBusConnection.sessionBus()
        if b.isConnected():
            b.connect(OSK[0], OSK[1], "org.freedesktop.DBus.Properties", "PropertiesChanged", self,
                      "1ozellikDegisti(QDBusMessage)")
            b.connect("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged", self,
                      "1sahipDegisti(QDBusMessage)")
            self._gb = _GeriBildirim()
            self._gb.olay.connect(self._geri_bildirim)
            if b.registerService("org.sigxcpu.Feedback"):
                b.registerObject("/org/sigxcpu/Feedback", self._gb, QDBusConnection.ExportAllSlots)
            QTimer.singleShot(0, self._gorunurluk_oku)
        if mobil is not None:
            mobil.hariciDegisti.connect(self._fiziksel_guncelle)
        if sistem is not None:
            sistem.ayarlarDegisti.connect(self._ayarlar_degisti)
        QTimer.singleShot(300, self._fiziksel_guncelle)
        QTimer.singleShot(350, self._ayarlar_degisti)

    # ── Görünürlük ──
    acik = Property(bool, lambda s: s._acik, notify=degisti)
    fiziksel = Property(bool, lambda s: s._fiziksel, notify=degisti)     # fiziksel klavye bağlı

    @Slot(bool)
    def goster(self, acik):
        osk_goster(acik)

    @Slot(str)
    def tusGonder(self, tus):
        """Odaktaki uygulamaya kısayol gönderir (wtype, sanal klavye protokolü). Ör. "alt+Left" (Geri düğmesi)."""
        *degis, ad = tus.split("+")
        komut = ["wtype"]
        for d in degis:
            komut += ["-M", d]
        komut += ["-k", ad]
        for d in reversed(degis):
            komut += ["-m", d]
        try:
            subprocess.Popen(komut, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    def _gorunurluk_oku(self):
        m = QDBusMessage.createMethodCall(OSK[0], OSK[1], "org.freedesktop.DBus.Properties", "Get")
        m.setArguments([OSK[2], "Visible"])
        try:
            y = QDBusConnection.sessionBus().call(m)
            a = y.arguments()
            v = a[0] if a else False
            v = v.variant() if hasattr(v, "variant") else v
            self._ayarla_acik(bool(v))
        except Exception:
            pass

    def _ayarla_acik(self, v):
        if v != self._acik:
            self._acik = v
            self.degisti.emit()
            # Tanı: klavye kendiliğinden açılıyorsa hangi pencerenin açtırdığı kabuk günlüğünde görünsün
            try:
                etkin = next((p.get("uygulama") or p.get("baslik") for p in self._mobil.pencereler if p.get("etkin")), "")
            except Exception:  # noqa: BLE001
                etkin = ""
            print("angora: ekran klavyesi %s (%s, etkin pencere: %s)" % ("açıldı" if v else "kapandı",
                  time.strftime("%H:%M:%S"), etkin or "kabuk"), file=sys.stderr)

    @Slot(QDBusMessage)
    def ozellikDegisti(self, m):
        # a{sv} PySide6'da QDBusArgument olarak gelir (çözülemiyor): değer ayrıca okunur
        a = m.arguments()
        if a and a[0] == OSK[2]:
            self._gorunurluk_oku()

    @Slot(QDBusMessage)
    def sahipDegisti(self, m):
        a = m.arguments()
        if len(a) < 3 or a[0] != OSK[0]:
            return
        if not a[2]:                                  # squeekboard kapandı
            self._ayarla_acik(False)
            if not self._yeniden:
                QTimer.singleShot(1500, self._sq_baslat)   # çöktüyse yeniden açılır
        else:
            self._yeniden = False
            QTimer.singleShot(200, self._gorunurluk_oku)

    def _sq_calisiyor(self):
        return subprocess.run(["pgrep", "-x", "squeekboard"], stdout=subprocess.DEVNULL).returncode == 0

    def _sq_baslat(self):
        from .servis import cocuk_ortami
        if self._sq_calisiyor():
            return
        try:
            gunluk = open(os.path.expanduser("~/.cache/angora-klavye.log"), "ab")
            subprocess.Popen(["squeekboard"], stdin=subprocess.DEVNULL, stdout=gunluk, stderr=gunluk,
                             start_new_session=True, env=cocuk_ortami())
        except OSError:
            pass

    def _sq_yeniden_baslat(self):
        self._yeniden = True
        subprocess.run(["pkill", "-x", "squeekboard"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        QTimer.singleShot(500, self._sq_baslat)

    # ── Fiziksel klavye ──
    def _fiziksel_guncelle(self):
        f = self._mobil is not None and "klavye" in list(self._mobil.hariciler)
        if f != self._fiziksel:
            self._fiziksel = f
            self.degisti.emit()
        self._ekran_klavyesi_etkin()

    def _ekran_klavyesi_etkin(self):
        a = self._sistem._ayarlar if self._sistem is not None else {}
        etkin = not (self._fiziksel and a.get("klavye_fiziksel", True) is not False)
        if self._son.get("_etkin") == etkin:
            return
        self._son["_etkin"] = etkin
        # Eşzamanlı (sıra karışmasın: arka planda iki yazım yarışırsa eski değer kalabiliyordu)
        _gsettings("org.gnome.desktop.a11y.applications", "screen-keyboard-enabled", "true" if etkin else "false")
        print("angora: ekran klavyesi", "kendiliğinden açılır" if etkin else "kapalı (fiziksel klavye bağlı)", file=sys.stderr)
        if not etkin:
            osk_goster(False)

    # ── Ayarlar ──
    def _ayarlar_degisti(self):
        a = self._sistem._ayarlar if self._sistem is not None else {}
        from .servis import arka
        duzenler = [d for d in (a.get("klavye_duzenler") or ["tr"]) if d in DUZENLER] or ["tr"]
        if self._son.get("duzenler") != duzenler:
            self._son["duzenler"] = duzenler
            kaynak = "[" + ", ".join("('xkb', '%s')" % d for d in duzenler) + "]"
            arka(lambda: _gsettings("org.gnome.desktop.input-sources", "sources", kaynak))
        boyut = BOYUTLAR.get(a.get("klavye_boyut", "normal"), 1.0)
        if self._son.get("boyut") != boyut:
            self._son["boyut"] = boyut
            arka(lambda: (_gsettings("sm.puri.Squeekboard", "scale-in-horizontal-screen-orientation", str(boyut)),
                          _gsettings("sm.puri.Squeekboard", "scale-in-vertical-screen-orientation", str(boyut))))
        bol = a.get("klavye_bolunmus") is True
        tema = a.get("klavye_tema", "sistem")
        koyu = (a.get("koyu", True) is not False) if tema == "sistem" else tema == "koyu"
        css = klavye_css(koyu, a.get("klavye_tus", "klasik"), a.get("vurgu") or "#0A84FF")
        if self._son.get("bol") != bol or self._son.get("css") != css:
            ilk = "css" not in self._son
            self._son["bol"], self._son["css"] = bol, css

            def uygula():
                bolunmus_kur(bol)
                return css_yaz(css)
            # İlk açılışta CSS zaten aynıysa squeekboard yeniden başlatılmaz
            arka(uygula, lambda degisti: self._sq_yeniden_baslat() if (degisti or not ilk) else None)
        self._ekran_klavyesi_etkin()

    # ── Tuş sesi / titreşim ──
    def _geri_bildirim(self, olay):
        if olay != "button-pressed":
            return
        a = self._sistem._ayarlar if self._sistem is not None else {}
        if a.get("klavye_ses", True) is not False:
            self._tik.cal()
        if a.get("klavye_titresim") is True and not self._titresim_yok and TITRESIM:
            try:
                aygit.titret(TITRESIM, 12)
            except OSError:
                self._titresim_yok = True
