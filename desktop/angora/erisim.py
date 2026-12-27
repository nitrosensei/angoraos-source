"""Erişilebilirlik: ayarların sisteme gerçekten uygulanması.

Qt'ye bağımlı değildir: kabuk / Ayarlar (servis.py UYGULAYICILAR), kurulum, Kurulum Yardımcısı ve oturum hizmeti
(bin/angora-erisim) aynı işlevleri kullanır. Ayarlar ~/.config/angora/ayarlar.json'dadır (araclar.ayar_oku);
kurulumda seçilenler /etc/angora/erisim.json'a yazılır, yeni hesaplar ve giriş ekranı onlarla başlar.

Görme
  sesli_anlatim   bool   Sesli Anlatım (Orca ekran okuyucu + speech-dispatcher/espeak-ng, Türkçe)
  sesli_hiz       int    0-100 konuşma hızı
  yazarken_konus  int    0 kapalı, 1 harfler, 2 sözcükler, 3 harfler ve sözcükler (Sesli Anlatım açıkken)
  secili_oku      bool   Alt+Esc: seçili metni sesli oku
  buyutec         bool   Büyüteç (KWin yakınlaştırma): açılınca ekran buyutec_duzey kadar büyür
  buyutec_duzey   float  1.5-8
  buyutec_izle    int    0 imleçle birlikte, 1 imleç ortada, 2 imleç kenara gelince
  yuksek_karsitlik, saydamlik_azalt, odak_vurgu   bool  (Tema.qml okur)
  renk_filtresi   int    0 kapalı, 1 kırmızı körlüğü, 2 yeşil körlüğü, 3 mavi körlüğü, 4 gri tonlama
  renk_yogunluk   float  0-1
  renk_ters       bool   Renkleri ters çevir (KWin invert)
  imlec_renk      int    0 siyah, 1 beyaz
İşitme
  gorsel_uyari    bool   uyarı/bildirim sesinde ekran yanıp söner (kabuk: ErisimKatmani)
  bildirim_ziplat bool   bildirim gelince Dock'taki uygulama simgesi zıplar
  mono_ses        bool   stereo sesi tek kanalda birleştir (PipeWire, remap-sink)
  ses_denge       float  -1 (sol) .. 1 (sağ)
  altyazi_boyut, altyazi_renk, altyazi_zemin      video oynatıcı altyazı stili (mpv / Celluloid)
  canli_altyazi   bool, canli_altyazi_kaynak "sistem"|"mikrofon"   (cihaz üzerinde whisper; model kuruluysa)
Hareket
  yapiskan_tuslar, yavas_tuslar, sicrama_tuslari, fare_tuslari  bool  (KWin, kaccessrc)
"""
import base64
import configparser
import json
import os
import shutil
import subprocess

from . import dikte          # whisper.cpp (Canlı Altyazı); model seçimi orada

SISTEM_AYAR = "/etc/angora/erisim.json"
GIRIS_DIZINI = "/var/lib/angora/giris"

VARSAYILAN = {
    "sesli_anlatim": False, "sesli_hiz": 50, "yazarken_konus": 1, "secili_oku": True,
    "buyutec": False, "buyutec_duzey": 2.0, "buyutec_izle": 0,
    "yuksek_karsitlik": False, "saydamlik_azalt": False, "odak_vurgu": False,
    "renk_filtresi": 0, "renk_yogunluk": 1.0, "renk_ters": False, "imlec_renk": 0,
    "gorsel_uyari": False, "bildirim_ziplat": False, "mono_ses": False, "ses_denge": 0.0,
    "altyazi_boyut": 1, "altyazi_renk": 0, "altyazi_zemin": 1,
    "canli_altyazi": False, "canli_altyazi_kaynak": "sistem",
    "yapiskan_tuslar": False, "yavas_tuslar": False, "sicrama_tuslari": False, "fare_tuslari": False,
}
# Kurulumdan kurulu sisteme / Yardımcı'dan yeni hesaba taşınan anahtarlar (servis.py'deki mevcut olanlar dahil)
TASINAN = list(VARSAYILAN) + ["hareket_azalt", "yazi_boyutu", "imlec"]

# Kısayollar (kwin/betik/erisim.qml ile aynı; Ayarlar'da gösterilir)
KISAYOL_SESLI = "Süper + Alt + S"
KISAYOL_SESLI_2 = "Ctrl + Alt + Z"
KISAYOL_MENU = "Süper + Alt + F5"
KISAYOL_OKU = "Alt + Esc"
KISAYOL_YAKIN = "Süper + = / Süper + -"

_PNG = base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")


# ── yardımcılar ──────────────────────────────────────────────────
def calis(komut, zaman=6, girdi=None):
    try:
        r = subprocess.run(komut, capture_output=True, text=True, timeout=zaman, input=girdi)
        return r.returncode, (r.stdout or "")
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, str(e)


def arka_baslat(komut, **ek):
    try:
        return subprocess.Popen(komut, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, start_new_session=True, **ek)
    except OSError:
        return None


def ayarlar():
    from .araclar import ayar_oku
    a = dict(VARSAYILAN)
    a.update(ayar_oku())
    return a


def _ini_yaz(dosya, bolum, degerler):
    yol = os.path.expanduser("~/.config/" + dosya)
    c = configparser.RawConfigParser(strict=False, interpolation=None)
    c.optionxform = str
    try:
        c.read(yol, encoding="utf-8")
    except configparser.Error:
        pass
    if not c.has_section(bolum):
        c.add_section(bolum)
    for k, v in degerler.items():
        c.set(bolum, k, str(v))
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol, "w", encoding="utf-8") as f:
        c.write(f, space_around_delimiters=False)


def _kde_yaz(dosya, bolum, degerler):
    """KDE ayarı yazar ve dinleyenlere (KWin eklentileri KConfigWatcher ile izler) haber verir."""
    if shutil.which("kwriteconfig6"):
        for k, v in degerler.items():
            calis(["kwriteconfig6", "--file", dosya, "--group", bolum, "--key", k, "--notify", str(v)])
    else:
        _ini_yaz(dosya, bolum, degerler)


def _bool(v):
    return "true" if v else "false"


def _dbus(hedef, yol, arayuz_yontem, *arg, zaman=4):
    return calis(["dbus-send", "--session", "--print-reply", "--dest=" + hedef, yol, arayuz_yontem] + list(arg), zaman=zaman)


def kwin_yenile():
    calis(["dbus-send", "--session", "--dest=org.kde.KWin", "--type=method_call", "/KWin", "org.kde.KWin.reconfigure"])


def kwin_efekt(ad, islem):
    """islem: loadEffect | unloadEffect | reconfigureEffect"""
    return _dbus("org.kde.KWin", "/Effects", "org.kde.kwin.Effects." + islem, "string:" + ad)


def kwin_kisayol(ad):
    """KWin'in kendi kısayolunu tetikler (ör. view_zoom_in, Invert)."""
    return _dbus("org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component.invokeShortcut", "string:" + ad)


def kabuga(ne):
    """Kabuğa ileti (kabuk yoksa sessizce geçer)."""
    calis(["dbus-send", "--session", "--type=method_call", "--dest=org.angoraos.Kabuk", "/Kabuk",
           "org.angoraos.Kabuk.Ac", "string:" + ne], zaman=2)


def hizmeti_uyandir():
    """Oturum hizmeti (bin/angora-erisim; D-Bus ile kendiliğinden başlar) ayarları yeniden okusun."""
    calis(["dbus-send", "--session", "--type=method_call", "--dest=org.angoraos.Erisim", "/Erisim",
           "org.angoraos.Erisim.Yenile"], zaman=3)


def canli_altyazi_var():
    return dikte.var("altyazi")


def dogal_ses_var():
    """Doğal Türkçe ses (Piper; speech-dispatcher "angora-piper" modülü) kurulu mu."""
    try:
        return (os.path.exists("/etc/speech-dispatcher/modules/angora-piper.conf")
                and any(f.endswith(".onnx") for f in os.listdir("/usr/share/angora/piper")))
    except OSError:
        return False


def ekran_okuyucu_var():
    return bool(shutil.which("orca"))


# ── Görme ────────────────────────────────────────────────────────
def buyutec_uygula(_=None):
    a = ayarlar()
    duzey = max(1.25, min(8.0, float(a.get("buyutec_duzey") or 2)))
    _ini_yaz("kwinrc", "Plugins", {"zoomEnabled": "true"})
    _kde_yaz("kwinrc", "Effect-zoom", {"ZoomFactor": f"{duzey:.2f}", "MouseTracking": int(a.get("buyutec_izle") or 0) % 3,
                                       "MousePointer": 0, "EnableFocusTracking": "true", "EnableTextCaretTracking": "true"})
    kwin_efekt("zoom", "loadEffect")
    kwin_efekt("zoom", "reconfigureEffect")
    kwin_kisayol("view_actual_size")
    if a.get("buyutec") is True:
        kwin_kisayol("view_zoom_in")     # bir adım = ZoomFactor (seçilen büyütme)


RENK_KIPLERI = {1: 0, 2: 1, 3: 2, 4: 3}     # Angora seçimi → KWin colorblindnesscorrection Mode


def renk_filtresi_uygula(_=None):
    a = ayarlar()
    f = int(a.get("renk_filtresi") or 0)
    acik = f in RENK_KIPLERI
    _ini_yaz("kwinrc", "Plugins", {"colorblindnesscorrectionEnabled": _bool(acik)})
    if acik:
        _kde_yaz("kwinrc", "Effect-colorblindnesscorrection",
                 {"Mode": RENK_KIPLERI[f], "Intensity": f"{max(0.1, min(1.0, float(a.get('renk_yogunluk') or 1))):.2f}"})
        kwin_efekt("colorblindnesscorrection", "unloadEffect")
        kwin_efekt("colorblindnesscorrection", "loadEffect")
    else:
        kwin_efekt("colorblindnesscorrection", "unloadEffect")


def renk_ters_uygula(acik=None):
    if acik is None:
        acik = ayarlar().get("renk_ters") is True
    # Efekt kapatılınca ters çevirme kesin biter; açarken temiz başlayıp bir kez tetiklenir (çift tetikleme olmaz)
    kwin_efekt("invert", "unloadEffect")
    _ini_yaz("kwinrc", "Plugins", {"invertEnabled": _bool(acik)})
    if acik:
        kwin_efekt("invert", "loadEffect")
        kwin_kisayol("Invert")


IMLEC_TEMALARI = ["Adwaita", "Breeze_Light"]


def imlec_renk_uygula(i=None):
    if i is None:
        i = ayarlar().get("imlec_renk") or 0
    tema = IMLEC_TEMALARI[int(i or 0) % len(IMLEC_TEMALARI)]
    if not os.path.isdir("/usr/share/icons/" + tema):
        tema = "Adwaita"
    _kde_yaz("kcminputrc", "Mouse", {"cursorTheme": tema})
    calis(["gsettings", "set", "org.gnome.desktop.interface", "cursor-theme", tema])
    calis(["dbus-send", "--session", "--type=signal", "/KGlobalSettings", "org.kde.KGlobalSettings.notifyChange",
           "int32:5", "int32:0"])
    kwin_yenile()


# ── Hareket / motor (KWin: kaccessrc) ────────────────────────────
def klavye_uygula(_=None):
    a = ayarlar()
    _kde_yaz("kaccessrc", "Keyboard", {
        "StickyKeys": _bool(a.get("yapiskan_tuslar") is True), "StickyKeysLatch": "true", "StickyKeysAutoOff": "false",
        "SlowKeys": _bool(a.get("yavas_tuslar") is True), "SlowKeysDelay": 500,
        "BounceKeys": _bool(a.get("sicrama_tuslari") is True), "BounceKeysDelay": 500,
    })
    _kde_yaz("kaccessrc", "Mouse", {"MouseKeys": _bool(a.get("fare_tuslari") is True),
                                    "MKDelay": 160, "MKInterval": 20, "MKTimeToMax": 3000, "MKMaxSpeed": 1000, "MKCurve": 0})
    kwin_yenile()


# ── İşitme: ses (PipeWire / pipewire-pulse) ──────────────────────
MONO_ADI = "angora_mono"


def _pactl(*arg):
    return calis(["pactl"] + list(arg), zaman=4)


def varsayilan_cikis():
    k, c = _pactl("get-default-sink")
    return c.strip() if k == 0 else ""


def mono_uygula(acik=None):
    """Tek kanal: varsayılan çıkışın önüne sol ve sağı birleştiren bir ara çıkış konur ve varsayılan yapılır."""
    if not shutil.which("pactl"):
        return
    if acik is None:
        acik = ayarlar().get("mono_ses") is True
    k, c = _pactl("list", "short", "modules")
    mevcut = [s.split("\t")[0] for s in c.splitlines() if "module-remap-sink" in s and MONO_ADI in s]
    if not acik:
        for m in mevcut:
            _pactl("unload-module", m)
        return
    ana = varsayilan_cikis()
    if ana == MONO_ADI:
        return
    for m in mevcut:
        _pactl("unload-module", m)
    if not ana:
        return
    k, _ = _pactl("load-module", "module-remap-sink", f"sink_name={MONO_ADI}", f"master={ana}", "channels=1",
                  "channel_map=mono", "remix=yes", "sink_properties=device.description='Tek kanal (mono)'")
    if k == 0:
        _pactl("set-default-sink", MONO_ADI)


def _gercek_cikis():
    ana = varsayilan_cikis()
    if ana != MONO_ADI:
        return ana
    k, c = _pactl("list", "short", "modules")
    for s in c.splitlines():
        if "module-remap-sink" in s and MONO_ADI in s:
            for p in s.split():
                if p.startswith("master="):
                    return p[7:]
    return ana


def denge_uygula(deger=None):
    """Sol/sağ denge: iki kanalın düzeyi oranlanır (en yüksek kanal mevcut ses düzeyinde kalır)."""
    if not shutil.which("pactl"):
        return
    if deger is None:
        deger = ayarlar().get("ses_denge") or 0
    deger = max(-1.0, min(1.0, float(deger or 0)))
    cikis = _gercek_cikis()
    if not cikis:
        return
    k, c = _pactl("get-sink-volume", cikis)
    import re
    yuzdeler = [int(x) for x in re.findall(r"(\d+)%", c)]
    if len(yuzdeler) < 2:
        return
    tepe = max(yuzdeler)
    sol = round(tepe * (1 - max(0.0, deger)))
    sag = round(tepe * (1 + min(0.0, deger)))
    if abs(yuzdeler[0] - sol) > 1 or abs(yuzdeler[1] - sag) > 1:
        _pactl("set-sink-volume", cikis, f"{sol}%", f"{sag}%")


# ── İşitme: altyazı stili (mpv / Celluloid) ─────────────────────
ALTYAZI_BOYUT = [40, 55, 70, 90]
ALTYAZI_RENK = [("#FFFFFF", "Beyaz"), ("#FFE34D", "Sarı"), ("#7CF2FF", "Camgöbeği"), ("#9CFF8A", "Yeşil")]
ALTYAZI_ZEMIN = ["Yok", "Yarı saydam", "Siyah"]


def altyazi_uygula(_=None):
    a = ayarlar()
    boyut = ALTYAZI_BOYUT[int(a.get("altyazi_boyut") or 0) % 4]
    renk = ALTYAZI_RENK[int(a.get("altyazi_renk") or 0) % len(ALTYAZI_RENK)][0]
    zemin = int(a.get("altyazi_zemin") or 0) % 3
    satirlar = ["# AngoraOS: Ayarlar → Erişilebilirlik → Altyazılar (otomatik yazılır)",
                f"sub-font-size={boyut}", f"sub-color='{renk}'", "sub-font='Inter'", "sub-bold=yes",
                "sub-ass-override=force"]
    if zemin == 0:
        satirlar += ["sub-border-style=outline-and-shadow", "sub-border-size=3", "sub-shadow-offset=1"]
    else:
        satirlar += ["sub-border-style=background-box" if zemin else "", "sub-back-color='" + ("#B3000000" if zemin == 1 else "#FF000000") + "'",
                     "sub-border-size=0", "sub-shadow-offset=0"]
    metin = "\n".join(s for s in satirlar if s) + "\n"
    dizin = os.path.expanduser("~/.config/mpv")
    os.makedirs(dizin, exist_ok=True)
    # Kullanıcının kendi mpv.conf'una dokunulmaz: ayrı dosya, mpv.conf'tan include ile
    with open(os.path.join(dizin, "angora-altyazi.conf"), "w", encoding="utf-8") as f:
        f.write(metin)
    ana = os.path.join(dizin, "mpv.conf")
    try:
        icerik = open(ana, encoding="utf-8").read()
    except OSError:
        icerik = ""
    if "angora-altyazi.conf" not in icerik:
        with open(ana, "a", encoding="utf-8") as f:
            f.write("\ninclude=\"~~/angora-altyazi.conf\"\n")
    # Celluloid mpv ayar dosyasını okusun
    calis(["gsettings", "set", "io.github.celluloid-player.Celluloid", "mpv-config-enable", "true"])
    calis(["gsettings", "set", "io.github.celluloid-player.Celluloid", "mpv-config-file", "file://" + ana])
    # Kendi uygulamalarımız ve diğer araçlar için sade JSON
    with open(os.path.join(os.path.expanduser("~/.config/angora"), "altyazi.json"), "w", encoding="utf-8") as f:
        json.dump({"boyut": boyut, "renk": renk, "zemin": ALTYAZI_ZEMIN[zemin]}, f, ensure_ascii=False)


# ── Sesli Anlatım (Orca) ─────────────────────────────────────────
def orca_ayarlari_yaz():
    """Orca'nın kullanıcı ayarları: konuşma hızı, yazarken geri bildirim, speech-dispatcher. Var olan dosyada
    yalnız bu anahtarlar değişir (kullanıcının Orca tercihleri korunur)."""
    a = ayarlar()
    yol = os.path.expanduser("~/.local/share/orca/user-settings.conf")
    try:
        veri = json.load(open(yol, encoding="utf-8"))
    except (OSError, ValueError):
        veri = {}
    # Yazarken geri bildirimi Orca değil angora-erisim yapar: Wayland'de Orca tuş olaylarını alamıyor; ileride
    # alırsa da çift okuma olmasın diye Orca'nınki kapalı tutulur.
    ozel = {
        "speechServerFactory": "speechdispatcherfactory",
        # Ekran okuyucu her tuşta/odakta konuşur: anında tepki veren espeak-ng. Doğal ses (Piper, varsayılan modül)
        # ilk sesi ~0,2-0,6 sn'de verir; seçili metni okuma, giriş ekranı ve uygulamalar onu kullanır.
        "speechServerInfo": ["espeak-ng", "espeak-ng"],
        "enableSpeech": True,
        "enableKeyEcho": False, "enableEchoByCharacter": False, "enableEchoByWord": False,
        "voices": {"default": {"rate": max(5, min(99, int(a.get("sesli_hiz") or 50)))}},
    }
    genel = veri.setdefault("general", {})
    genel.update(ozel)
    profil = veri.setdefault("profiles", {}).setdefault("default", {"profile": ["Default", "default"]})
    profil.update(ozel)
    veri.setdefault("keybindings", {})
    veri.setdefault("pronunciations", {})
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=2)


def orca_calisiyor():
    k, c = calis(["pgrep", "-u", str(os.getuid()), "-f", "/usr/bin/orca"])
    return k == 0 and bool(c.strip())


def orca_baslat():
    if not ekran_okuyucu_var() or orca_calisiyor():
        return
    orca_ayarlari_yaz()
    calis(["gsettings", "set", "org.gnome.desktop.a11y.applications", "screen-reader-enabled", "true"])
    calis(["gsettings", "set", "org.gnome.desktop.interface", "toolkit-accessibility", "true"])
    arka_baslat(["orca", "--replace"])


def orca_durdur():
    calis(["gsettings", "set", "org.gnome.desktop.a11y.applications", "screen-reader-enabled", "false"])
    if orca_calisiyor():
        calis(["orca", "--quit"], zaman=4)
        calis(["pkill", "-u", str(os.getuid()), "-f", "/usr/bin/orca"])


# ── Giriş ekranı (SDDM) ──────────────────────────────────────────
def giris_esitle(a=None):
    """Giriş ekranı ev klasörünü okuyamaz: Sesli Anlatım / büyük metin / yüksek karşıtlık işaretleri ortak klasöre
    (/var/lib/angora/giris/<hesap>/) küçük resim dosyaları olarak yazılır; tema var olup olmadığına bakar."""
    import pwd
    try:
        ad = pwd.getpwuid(os.getuid()).pw_name
    except KeyError:
        return
    hedef = os.path.join(GIRIS_DIZINI, ad)
    if not os.path.isdir(GIRIS_DIZINI):
        return
    try:
        os.makedirs(hedef, mode=0o755, exist_ok=True)
        if os.stat(hedef).st_uid != os.getuid():
            return
    except OSError:
        return
    isaret_yaz(hedef, a or ayarlar())


def isaret_yaz(hedef, a):
    for dosya, acik in (("sesli.png", a.get("sesli_anlatim") is True),
                        ("buyuk.png", int(a.get("yazi_boyutu") or 1) >= 2 if str(a.get("yazi_boyutu", 1)).isdigit() else False),
                        ("karsit.png", a.get("yuksek_karsitlik") is True)):
        yol = os.path.join(hedef, dosya)
        try:
            if acik:
                with open(yol, "wb") as f:
                    f.write(_PNG)
                os.chmod(yol, 0o644)
            elif os.path.exists(yol):
                os.remove(yol)
        except OSError:
            pass


def _giris_ve_hizmet(_=None):
    giris_esitle()
    hizmeti_uyandir()


def _ses_uygula(_=None):
    mono_uygula()
    denge_uygula()
    # Oturum hizmeti ses aygıtı değişince ayarı yeniden uygular; boşta kapanmışsa (bin/angora-erisim) uyansın
    hizmeti_uyandir()


# servis.py UYGULAYICILAR'a eklenir: ayar değişince (ve oturum açılınca) çağrılır
UYGULAYICILAR = {
    "buyutec": buyutec_uygula, "buyutec_duzey": buyutec_uygula, "buyutec_izle": buyutec_uygula,
    "renk_filtresi": renk_filtresi_uygula, "renk_yogunluk": renk_filtresi_uygula,
    "renk_ters": renk_ters_uygula, "imlec_renk": imlec_renk_uygula,
    "yapiskan_tuslar": klavye_uygula, "yavas_tuslar": klavye_uygula, "sicrama_tuslari": klavye_uygula,
    "fare_tuslari": klavye_uygula,
    "mono_ses": _ses_uygula, "ses_denge": _ses_uygula,
    "altyazi_boyut": altyazi_uygula, "altyazi_renk": altyazi_uygula, "altyazi_zemin": altyazi_uygula,
    "sesli_anlatim": _giris_ve_hizmet, "sesli_hiz": _giris_ve_hizmet, "yazarken_konus": _giris_ve_hizmet,
    "secili_oku": _giris_ve_hizmet, "canli_altyazi": _giris_ve_hizmet, "canli_altyazi_kaynak": _giris_ve_hizmet,
    "yuksek_karsitlik": giris_esitle,
}


def hareket_azalt_uygula(acik=None):
    """servis.py'deki _hareket_azalt ile aynı (hızlı menü ve kısayol kabuk dışından da açabilsin)."""
    from . import hafif
    a = ayarlar()
    if acik is not None:
        a["hareket_azalt"] = acik is True
    acik = hafif.animasyon_carpani(a) == "0"      # Hafif kip açıkken animasyonlar kapalı kalır
    _ini_yaz("kdeglobals", "KDE", {"AnimationDurationFactor": "0" if acik else "1"})
    calis(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", "false" if acik else "true"])
    kwin_yenile()


# Kabuk dışında (kurulum, Yardımcı, hizmet) gerekenler; servis.py'de zaten karşılığı var
EK_UYGULAYICILAR = {"hareket_azalt": hareket_azalt_uygula}


def hepsini_uygula():
    """Oturum başında (hizmet) bir kez: kalıcı olmayan ayarları yeniden uygula. Varsayılanda kalanlara dokunmaz."""
    a = ayarlar()
    yapilan = set()
    for anahtar, f in UYGULAYICILAR.items():
        if f in yapilan or f in (_giris_ve_hizmet,):
            continue
        if a.get(anahtar) != VARSAYILAN.get(anahtar) or f in (buyutec_uygula,) and a.get("buyutec"):
            try:
                f()
            except Exception as e:  # noqa: BLE001 — bir ayar diğerlerini engellemesin
                print("angora-erisim:", anahtar, repr(e))
            yapilan.add(f)
    if a.get("hareket_azalt") is True:
        hareket_azalt_uygula(True)
    giris_esitle(a)


def sistem_icin(a):
    """Kurulumda / Yardımcı'da seçilen erişilebilirlik ayarları (kurulu sisteme taşınacak alt küme)."""
    return {k: a[k] for k in TASINAN if k in a and a[k] != VARSAYILAN.get(k, None)}
