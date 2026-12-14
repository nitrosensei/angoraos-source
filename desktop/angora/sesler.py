"""Sistem sesleri: tek yerden çalınır.

Ses dosyaları /usr/share/sounds/angora/stereo/<ad>.oga (freedesktop ses teması "angora"). Aynı tema
GTK/KDE/Firefox gibi diğer uygulamalara da tanıtılır (kur.sh), böylece onların bildirim sesi de bizimki olur.
Ayarlar (~/.config/angora/ayarlar.json):
  arayuzSesleri   bool  ekran resmi, çöp boşaltma, aygıt takma vb. (varsayılan açık)
  sesGeriBildirim bool  ses tuşuna basınca "pop" (macOS: "Ses değiştirildiğinde geri bildirim çal")
  bildirimSesi    bool  bildirim gelince ses
  acilisSesi      bool  oturum açılınca karşılama sesi
  uyariSesi       str   uyarı sesi adı (uyari, cam, damla, ...)
  sistemSesDuzeyi int   0-100, sistem seslerinin müzikten bağımsız düzeyi
"""
import os
import shutil
import subprocess
import time

from .araclar import ayar_oku

DIZIN = "/usr/share/sounds/angora/stereo"

# Olay → (ses dosyası, hangi ayar açıksa çalar)
OLAYLAR = {
    "acilis":        ("acilis",         "acilisSesi"),
    "bildirim":      ("bildirim",       "bildirimSesi"),
    "mesaj":         ("mesaj",          "bildirimSesi"),
    "mesaj-gitti":   ("mesaj-gitti",    "arayuzSesleri"),
    "ses":           ("ses-degisti",    "sesGeriBildirim"),
    "ekran-resmi":   ("ekran-resmi",    "arayuzSesleri"),
    "cop":           ("cop-bosalt",     "arayuzSesleri"),
    "takildi":       ("aygit-takildi",  "arayuzSesleri"),
    "cikarildi":     ("aygit-cikti",    "arayuzSesleri"),
    "sarj":          ("sarj-basladi",   "arayuzSesleri"),
    "pil-az":        ("pil-az",         "arayuzSesleri"),
    "uyari":         (None,             "arayuzSesleri"),   # dosya: uyariSesi ayarı
    "tamam":         ("tamamlandi",     "arayuzSesleri"),
    "dosya-geldi":   ("dosya-geldi",    "arayuzSesleri"),
    "kilit-acildi":  ("kilit-acildi",   "arayuzSesleri"),
    "hata":          ("hata",           "arayuzSesleri"),
    "arama":         ("arama",          "bildirimSesi"),    # gelen arama zili (döngü: zil_cal)
    "arama-bitti":   ("arama-bitti",    "bildirimSesi"),
    "zorla-cik":     ("zorla-cik",      "arayuzSesleri"),   # Zorla Çık
    "cope-tasi":     ("cope-tasi",      "arayuzSesleri"),   # dosya çöpe atıldı (Dock / Masaüstü)
}
# Kendi dosyası henüz yoksa çalınacak yakın ses (olay hiç sessiz kalmasın)
YEDEK = {"zorla-cik": "hata", "cope-tasi": "cop-bosalt", "dosya-geldi": "tamamlandi", "kilit-acildi": "tamamlandi"}
VARSAYILAN = {"arayuzSesleri": True, "sesGeriBildirim": True, "bildirimSesi": True, "acilisSesi": True,
              "uyariSesi": "uyari", "sistemSesDuzeyi": 70}
# Ayarlar → Ses → Uyarı sesi listesi: (dosya adı, görünen ad). Yalnız dosyası kurulu olanlar gösterilir.
UYARI_SESLERI = [("uyari", "Angora"), ("cam", "Cam"), ("damla", "Damla"), ("zil", "Zil"), ("tik", "Tık"),
                 ("kabarcik", "Kabarcık"), ("yanki", "Yankı")]

_son = {}

# Erişilebilirlik → Görsel uyarılar: bu olaylarda ekran yanıp söner (kabuk, ErisimKatmani). Ses kapalı olsa da
# (işitme engelli kullanıcı sesleri kapatmış olabilir) flaş çıkar; Rahatsız Etme'de bildirim flaşı çıkmaz.
GORSEL_OLAYLAR = {"bildirim", "mesaj", "uyari", "hata", "pil-az", "dosya-geldi", "arama", "takildi", "zorla-cik"}


def _kabuga(ne):
    try:
        subprocess.Popen(["dbus-send", "--session", "--type=method_call", "--dest=org.angoraos.Kabuk", "/Kabuk",
                          "org.angoraos.Kabuk.Ac", "string:" + ne],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass


def _gorsel_uyari(olay, a):
    if olay not in GORSEL_OLAYLAR or a.get("gorsel_uyari") is not True:
        return
    if a.get("rahatsiz_etme") is True and olay in ("bildirim", "mesaj"):
        return
    _kabuga("flas:" + olay)


def yol(ad):
    return os.path.join(DIZIN, ad + ".oga")


def uyari_sesleri():
    return [{"ad": a, "baslik": b} for a, b in UYARI_SESLERI if os.path.exists(yol(a))]


def cal(olay, zorla=False, dosya=None):
    """Olayın sesini arka planda çalar. Ayar kapalıysa, dosya yoksa ya da aynı ses 120 ms içinde
    yeniden istendiyse (tuşa basılı tutma) sessiz geçer. zorla: ayarlardan önizleme."""
    ad, anahtar = OLAYLAR.get(olay, (olay, "arayuzSesleri"))
    a = {**VARSAYILAN, **ayar_oku()}
    if not zorla:
        _gorsel_uyari(olay, a)
    if not zorla and not a.get(anahtar, True):
        return False
    if dosya is None:
        dosya = ad or a.get("uyariSesi") or "uyari"
    y = yol(dosya)
    if not os.path.exists(y) and olay in YEDEK:
        y = yol(YEDEK[olay])
    if not os.path.exists(y):
        return False
    simdi = time.monotonic()
    if simdi - _son.get(dosya, 0) < 0.12:
        return False
    _son[dosya] = simdi
    duzey = max(0, min(100, int(a.get("sistemSesDuzeyi", 70)))) / 100
    try:
        # media.role=Notification: PipeWire'da müzikten ayrı akış; "Rahatsız Etme"de bastırılabilir
        komut = _calici(duzey, y)
        if not komut:
            return False
        subprocess.Popen(komut,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True
    except OSError:
        return False


_zil = None


def _calici(duzey, yol_):
    """Ses çalma komutu. Mobilde ses sunucusu PulseAudio'dır (Android ses sürücüsü module-droid ile ona bağlı);
    oradaki boş PipeWire'a giden pw-play hiç bitmeden asılı kalıyordu. Masaüstünde PipeWire (pw-play)."""
    if os.environ.get("ANGORA_MOBIL") == "1":
        # X606F'de ilk ses çekirdeği düşürüyordu (ALSA hw_params, ioremap edilmiş ses SRAM'ine memset): çekirdek
        # yaması 3-uyum/0006 ile düzeldi. Eski çekirdekte (#2 ve öncesi) çalmak cihazı yeniden başlatır.
        if shutil.which("paplay"):
            return ["paplay", f"--volume={int(duzey * 65536)}", "--property=media.role=event", yol_]
        return None
    if shutil.which("pw-play"):
        return ["pw-play", "--volume", f"{duzey:.2f}", "-P", "{ media.role = Notification }", yol_]
    return None


def zil_cal(ac=True):
    """Gelen arama zili: susturulana kadar döngüde çalar (NitroDrop telefon bağlantısı: angora-arama)."""
    global _zil
    if _zil and _zil.poll() is None:
        try:
            # Döngü kabuğu ve o an çalan pw-play aynı süreç grubunda: zil hemen susar
            os.killpg(_zil.pid, 15)
        except OSError:
            _zil.terminate()
    _zil = None
    a = {**VARSAYILAN, **ayar_oku()}
    # Görsel uyarı: zil çaldıkça ekran yanıp söner (susturulunca durur)
    if ac and a.get("gorsel_uyari") is True:
        _kabuga("flas-dongu:ac")
    elif not ac:
        _kabuga("flas-dongu:kapat")
    if not ac or not a.get("bildirimSesi", True) or not os.path.exists(yol("arama")):
        return False
    duzey = max(0, min(100, int(a.get("sistemSesDuzeyi", 70)))) / 100
    komut = _calici(duzey, yol("arama"))
    if not komut:
        return False
    betik = 'while :; do "$@" || exit; sleep 0.6; done'
    try:
        _zil = subprocess.Popen(["sh", "-c", betik, "zil", *komut],
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        return True
    except OSError:
        return False
