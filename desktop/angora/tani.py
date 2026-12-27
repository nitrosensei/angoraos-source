"""Analiz ve İyileştirmeler (tanılama): çökme, uyumsuzluk ve donanım raporlarını toplar ve gönderir.

Yalnız kullanıcı izin verdiyse çalışır (ilk açılış yardımcısı ya da Ayarlar → Gizlilik ve Güvenlik):
  /etc/angora/tani.json  {"acik": true, "kimlik": "<rastgele UUID>"}  — angora-gizlilik (kök) yazar.
İzin yoksa angora-tani.service hiç başlamaz (ExecCondition), hiçbir şey toplanmaz, hiçbir yere bağlanılmaz.

Kaynaklar (hepsi yerel sistem günlüğünden; hizmet systemd-journal grubundaki 'angora-tani' hesabıyla çalışır):
  - systemd-coredump kayıtları: AngoraOS uygulamaları, kabuk (KWin, Xwayland) ve sistem hizmetleri çökünce
    yalnız SEMBOLİZE YIĞIN İZİ alınır. Çekirdek dökümü (bellek içeriği), komut satırı ve ortam değişkenleri ALINMAZ.
    Üçüncü taraf uygulama çökerse yalnız adı, paketi ve sürümü (uyumsuzluk olarak) gönderilir.
  - 'angora-py': Angora'nın Python uygulamalarında yakalanmamış hata (tani_yakala.py yazar).
  - 'angora-uyum': Dock/Launchpad'den açılan uygulamanın ilk hata satırları (bin/angora-tani-calistir):
    eksik kitaplık, sistem kitaplığı sürümü uymuyor, işlemci desteklemiyor, Flatpak/Wine açılış hatası.
  - 'angora-cekirdek': önceki açılıştaki çekirdek paniğinin özeti (bin/angora-panik, pstore kaydından): panik
    nedeni, sorunlu sürücünün adı, çekirdek sürümü ve çağrı yığınındaki işlev adları. Günlüğün geri kalanı ALINMAZ.
  - Donanım özeti (sürüm değişince ve ayda bir): ekran kartı, Wi‑Fi, ses, Bluetooth, kablolu ağ yongasının adı,
    PCI/USB kimliği, sürücüsü ve çalışıp çalışmadığı; yüklenemeyen aygıt yazılımı dosyalarının adları.

Gönderilmeden önce her rapor en az BEKLEME saniye kuyrukta bekler; kullanıcı Ayarlar'da içeriğini görür.
Ağ yoksa ya da sunucu "sonra dene" derse (429/5xx) beklenir; günlük üst sınır GUNLUK_SINIR rapordur.

Kullanım: python3 -m angora.tani servis | kosul | donanim (yalnız ekrana yazar)"""
import datetime
import glob
import hashlib
import json
import os
import pwd
import re
import select
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

AYAR = "/etc/angora/tani.json"
DIZIN = os.environ.get("ANGORA_TANI_DIZIN", "/var/lib/angora-tani")
KUYRUK = os.path.join(DIZIN, "kuyruk")
GONDERILEN = os.path.join(DIZIN, "gonderilen")
DURUM = os.path.join(DIZIN, "durum.json")
SUNUCU = os.environ.get("ANGORA_TANI_SUNUCU", "https://angora.org.tr/api/tani.php")
SIL_SUNUCU = os.environ.get("ANGORA_TANI_SIL", "https://angora.org.tr/api/tani-sil.php")

BEKLEME = int(os.environ.get("ANGORA_TANI_BEKLEME", "600"))     # kuyrukta en az bekleme (sn)
GUNLUK_SINIR = 40                                                 # günde en çok gönderilen rapor
AYNI_IMZA_ARALIK = 6 * 3600                                       # aynı çökme bu sürede bir kez yazılır (sayı artar)
GONDERILEN_EN_COK = 200
DONANIM_ARALIK = 30 * 86400
COREDUMP_MESAJ = "fc2e22bc6ee647b6b90729ab34a250b1"

# Masaüstü kabuğunun parçaları (çökerse "kabuk"), sistem hizmetleri ("sistem")
KABUK = {"kwin_wayland", "kwin_wayland_w", "kwin_wayland_wrapper", "Xwayland", "sddm-greeter", "sddm-greeter-qt6",
         "layer-shell-qt"}
SISTEM = {"pipewire", "pipewire-pulse", "wireplumber", "NetworkManager", "bluetoothd", "systemd", "dbus-daemon",
          "dbus-broker", "polkitd", "upowerd", "udisksd", "fprintd", "ModemManager", "geoclue", "sddm", "sddm-helper",
          "xdg-desktop-portal", "xdg-desktop-portal-kde", "xdg-desktop-portal-gtk", "wpa_supplicant", "cupsd",
          "power-profiles-daemon", "iio-sensor-proxy", "switcheroo-control", "thermald", "fwupd", "avahi-daemon",
          "polkit-kde-authentication-agent-1", "angora-drop", "gnome-keyring-daemon"}


# ── Ortak ─────────────────────────────────────────────────────────────────
def ayar_oku():
    try:
        with open(AYAR, encoding="utf-8") as f:
            a = json.load(f)
        return a if isinstance(a, dict) else {}
    except (OSError, ValueError):
        return {}


def acik_mi():
    a = ayar_oku()
    return a.get("acik") is True and _kimlik_gecerli(a.get("kimlik"))


def _kimlik_gecerli(k):
    try:
        return isinstance(k, str) and uuid.UUID(k).version == 4 and str(uuid.UUID(k)) == k
    except ValueError:
        return False


def sistem_surumu():
    """(sürüm, Mark) — /etc/os-release: VERSION_ID="0.5", VERSION_CODENAME=mark5"""
    s, m = "", ""
    for yol in ("/etc/os-release", "/usr/lib/os-release"):
        try:
            for satir in open(yol, encoding="utf-8"):
                k, _, v = satir.strip().partition("=")
                v = v.strip('"')
                if k == "VERSION_ID":
                    s = v
                elif k == "VERSION_CODENAME" and re.fullmatch(r"mark\d+", v):
                    m = "Mark" + v[4:]
            break
        except OSError:
            continue
    return s, m


def sistem_dili():
    try:
        m = re.search(r'^LANG="?([a-z]{2,3}(?:_[A-Z]{2})?)', open("/etc/default/locale", encoding="utf-8").read(), re.M)
        return m.group(1) if m else ""
    except OSError:
        return ""


def _kullanici_adlari():
    try:
        return sorted({p.pw_name for p in pwd.getpwall() if p.pw_uid >= 1000 and p.pw_name != "nobody" and len(p.pw_name) >= 3},
                      key=len, reverse=True)
    except Exception:  # noqa: BLE001
        return []


_ADLAR = None


def temizle(metin):
    """Kişisel iz bırakabilecek her şeyi metinden çıkarır: ev klasörü (ve altındaki dosya adı), kullanıcı ve
    makine adı, e-posta, IP, MAC adresi. Gönderilen her metin buradan geçer."""
    global _ADLAR
    if _ADLAR is None:
        _ADLAR = _kullanici_adlari()
    s = str(metin)
    # Ev klasöründeki yol: yalnız uzantı kalır (~/Belgeler/vergi.pdf → ~/….pdf)
    s = re.sub(r"(?:/home/[^/\s'\"]+|/root(?![\w-])|~)(/[^\s'\":,)]*)?",
               lambda m: "~" + ("/…" + (os.path.splitext(m.group(1))[1][:8] if m.group(1) else "") if m.group(1) else ""), s)
    s = re.sub(r"/(?:var/)?run/user/\d+", "/run/user/<uid>", s)
    s = re.sub(r"/media/[^/\s]+", "/media/<kullanici>", s)
    s = re.sub(r"[\w.%+-]+@[\w.-]+\.[A-Za-z]{2,}", "<eposta>", s)
    s = re.sub(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", "<ip>", s)
    s = re.sub(r"\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b", "<mac>", s)
    s = re.sub(r"\b[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{0,4}){4,7}\b", "<ip>", s)
    try:
        makine = socket.gethostname()
        if len(makine) >= 3:
            s = re.sub(re.escape(makine), "<makine>", s, flags=re.I)
    except OSError:
        pass
    for ad in _ADLAR:
        s = re.sub(r"(?<![\w-])" + re.escape(ad) + r"(?![\w-])", "<kullanici>", s)
    return s


def _simdi():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _json_oku(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return varsayilan


def _json_yaz(yol, veri, kip=0o640):
    # Raporlar yalnız hizmete ve yönetici hesaplarına (sudo grubu, gizlilik/kur.sh'deki ACL) okunur; diğer kullanıcılar okuyamaz
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=1)
    os.chmod(gecici, kip)
    os.replace(gecici, yol)


def paket_bul(yol):
    """Dosyanın Debian paketi ve sürümü; bulunamazsa ("", "")."""
    if not yol or not yol.startswith("/"):
        return "", ""
    try:
        r = subprocess.run(["dpkg-query", "-S", yol], capture_output=True, text=True, timeout=10)
        if r.returncode != 0:
            gercek = os.path.realpath(yol)
            if gercek == yol:
                return "", ""
            r = subprocess.run(["dpkg-query", "-S", gercek], capture_output=True, text=True, timeout=10)
            if r.returncode != 0:
                return "", ""
        paket = r.stdout.split(":", 1)[0].split(",")[0].strip()
        s = subprocess.run(["dpkg-query", "-W", "-f=${Version}", paket], capture_output=True, text=True, timeout=10)
        return paket, s.stdout.strip() if s.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return "", ""


def flatpak_surumu(kimlik):
    """Sistem geneline kurulu Flatpak uygulamasının sürümü (kullanıcıya kurulanlar okunamaz → "")."""
    if not re.fullmatch(r"[A-Za-z0-9_.\-]{3,255}", kimlik or ""):
        return ""
    try:
        r = subprocess.run(["flatpak", "info", "--system", kimlik], capture_output=True, text=True, timeout=15,
                           env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"})
        m = re.search(r"^\s*Version:\s*(\S+)", r.stdout, re.M)
        return m.group(1) if m else ""
    except (OSError, subprocess.SubprocessError):
        return ""


# ── Kuyruk ────────────────────────────────────────────────────────────────
def _dizinler():
    for d in (DIZIN, KUYRUK, GONDERILEN):
        os.makedirs(d, exist_ok=True)
        try:
            os.chmod(d, 0o750)
        except OSError:
            pass


def kuyruga_ekle(rapor, durum):
    """Raporu kuyruğa yazar. Aynı imzalı çökme/uyumsuzluk kısa sürede yeniden gelirse yeni dosya yerine
    kuyruktaki raporun 'adet'i artar (ya da sayılır ve atlanır)."""
    anahtar = rapor.get("imza") or hashlib.sha1(json.dumps([rapor.get("tur"), rapor.get("uygulama"), rapor.get("neden"),
                                                            rapor.get("ayrinti")], ensure_ascii=False).encode()).hexdigest()[:16]
    simdi = time.time()
    son = durum.setdefault("son_gorulme", {})
    for yol in glob.glob(os.path.join(KUYRUK, "*.json")):
        r = _json_oku(yol, None)
        if r and rapor.get("tur") == "donanim" and r.get("tur") == "donanim":
            os.remove(yol)          # donanım özetinin yalnız en yenisi bekler
            continue
        if r and r.get("_anahtar") == anahtar:
            r["adet"] = int(r.get("adet", 1)) + 1
            _json_yaz(yol, r)
            son[anahtar] = simdi
            return
    if rapor.get("tur") != "donanim" and simdi - son.get(anahtar, 0) < AYNI_IMZA_ARALIK:
        return
    son[anahtar] = simdi
    # eski kayıtlar budanır (en çok 500 anahtar)
    if len(son) > 500:
        for k, _ in sorted(son.items(), key=lambda x: x[1])[:len(son) - 500]:
            son.pop(k, None)
    rapor = dict(rapor, _anahtar=anahtar, _eklendi=_simdi(), adet=1)
    rapor.setdefault("zaman", _simdi())
    ad = time.strftime("%Y%m%d-%H%M%S", time.gmtime()) + "-" + uuid.uuid4().hex[:8] + ".json"
    _json_yaz(os.path.join(KUYRUK, ad), rapor)


def _gonderilebilir(rapor):
    """Sunucuya giden biçim: iç alanlar (_ ile başlayan) çıkarılır."""
    return {k: v for k, v in rapor.items() if not k.startswith("_")}


def _post(adres, govde, zaman=20):
    istek = urllib.request.Request(adres, data=json.dumps(govde, ensure_ascii=False).encode("utf-8"), method="POST",
                                   headers={"Content-Type": "application/json", "User-Agent": "AngoraOS-tani/1"})
    try:
        with urllib.request.urlopen(istek, timeout=zaman) as y:
            return y.status, json.loads(y.read(65536) or b"{}"), 0
    except urllib.error.HTTPError as e:
        try:
            bekle = int(e.headers.get("Retry-After") or 0)
        except ValueError:
            bekle = 0
        return e.code, {}, bekle
    except (urllib.error.URLError, OSError, ValueError):
        return 0, {}, 0


def gonder(durum, zorla=False):
    """Kuyruktaki, yeterince beklemiş raporları gönderir. Döner: gönderilen sayısı."""
    a = ayar_oku()
    if a.get("acik") is not True or not _kimlik_gecerli(a.get("kimlik")):
        return 0
    simdi = time.time()
    if not zorla and simdi < durum.get("bekle_kadar", 0):
        return 0
    gun = time.strftime("%Y-%m-%d", time.gmtime())
    if durum.get("gun") != gun:
        durum["gun"], durum["gunluk"] = gun, 0
    kalan = GUNLUK_SINIR - durum.get("gunluk", 0)
    if kalan <= 0:
        return 0
    dosyalar = []
    for yol in sorted(glob.glob(os.path.join(KUYRUK, "*.json"))):
        try:
            if zorla or simdi - os.path.getmtime(yol) >= BEKLEME:
                dosyalar.append(yol)
        except OSError:
            pass
    dosyalar = dosyalar[:min(kalan, 20)]
    if not dosyalar:
        return 0
    raporlar = [(y, _json_oku(y, None)) for y in dosyalar]
    raporlar = [(y, r) for y, r in raporlar if isinstance(r, dict)]
    if not raporlar:
        return 0
    s, m = sistem_surumu()
    govde = {"surum": 1, "kimlik": a["kimlik"], "mark": m, "sistem_surum": s, "dil": sistem_dili(),
             "raporlar": [_gonderilebilir(r) for _, r in raporlar]}
    kod, yanit, bekle = _post(SUNUCU, govde)
    if kod == 200 and yanit.get("ok"):
        for y, r in raporlar:
            r["_gonderildi"] = _simdi()
            try:
                _json_yaz(os.path.join(GONDERILEN, os.path.basename(y)), r)
                os.remove(y)
            except OSError:
                pass
        durum["gunluk"] = durum.get("gunluk", 0) + len(raporlar)
        durum["hata_sayisi"] = 0
        durum["son_gonderim"] = _simdi()
        _gonderilenleri_buda()
        return len(raporlar)
    if kod in (400, 413, 415, 422):
        # Sunucu bu raporları kabul etmiyor: yeniden denemenin anlamı yok, bırakılır
        for y, _ in raporlar:
            try:
                os.remove(y)
            except OSError:
                pass
        print(f"angora-tani: sunucu raporları reddetti ({kod}); {len(raporlar)} rapor bırakıldı", flush=True)
        return 0
    # Ağ yok (0), hız sınırı (429) ya da sunucu sorunu (5xx): bekle, sonra yeniden dene
    n = durum.get("hata_sayisi", 0) + 1
    durum["hata_sayisi"] = n
    durum["bekle_kadar"] = simdi + max(bekle, min(6 * 3600, 300 * 2 ** min(n, 6)))
    return 0


def _gonderilenleri_buda():
    l = sorted(glob.glob(os.path.join(GONDERILEN, "*.json")))
    sinir = time.time() - 90 * 86400
    for i, y in enumerate(l):
        try:
            if i < len(l) - GONDERILEN_EN_COK or os.path.getmtime(y) < sinir:
                os.remove(y)
        except OSError:
            pass


def sunucudan_sil(kimlik):
    """Bu kimlikle gönderilmiş bütün kayıtların silinmesini ister. Döner: (başarılı, ileti)."""
    if not _kimlik_gecerli(kimlik):
        return False, "Anonim kimlik bulunamadı."
    kod, yanit, _ = _post(SIL_SUNUCU, {"surum": 1, "kimlik": kimlik})
    if kod == 200 and yanit.get("ok"):
        n = int(yanit.get("silinen", 0))
        return True, ("Sunucudaki kayıtlarınız silindi." if n else "Sunucuda bu bilgisayara ait kayıt yoktu.")
    if kod == 0:
        return False, "Sunucuya ulaşılamadı. İnternet bağlantınızı denetleyip yeniden deneyin."
    if kod == 429:
        return False, "Kısa sürede çok fazla istek gönderildi. Bir saat sonra yeniden deneyin."
    return False, "Sunucu isteği şu an alamıyor. Daha sonra yeniden deneyin."


# ── Çökme (systemd-coredump) ──────────────────────────────────────────────
def _yigin_coz(mesaj):
    """coredump iletisinden çöken iş parçacığının çerçeveleri: ["işlev (modül + 0xofs)", …] (adresler atılır)."""
    cerceve, basladi = [], False
    for satir in (mesaj or "").splitlines():
        t = satir.strip()
        if t.startswith("Stack trace of thread"):
            if basladi:
                break
            basladi = True
            continue
        if not basladi:
            continue
        if not t:
            if cerceve:
                break
            continue
        m = re.match(r"#\d+\s+0x[0-9a-f]+\s+(.*)$", t)
        if m:
            cerceve.append(temizle(m.group(1))[:200])
        if len(cerceve) >= 40:
            break
    return cerceve


def _imza(ad, cerceveler):
    anlamli = []
    for c in cerceveler:
        islev = c.split(" (", 1)[0]
        modul = re.search(r"\(([^ )]+)", c)
        if islev in ("n/a", "__pthread_kill_implementation", "__pthread_kill_internal", "raise", "abort", "__GI_raise",
                     "__GI_abort", "__restore_rt", "__libc_message", "__fortify_fail"):
            continue
        anlamli.append(islev + "@" + (modul.group(1) if modul else ""))
        if len(anlamli) >= 6:
            break
    return hashlib.sha1((ad + "|" + "|".join(anlamli)).encode()).hexdigest()[:16]


def _angora_uygulamasi(cmdline):
    m = re.search(r"angora\.calistir\s+([a-z0-9]+)", cmdline or "")
    if m:
        return m.group(1)
    m = re.search(r"/usr/lib/angora/(angora-[a-z0-9-]+)", cmdline or "")
    return m.group(1) if m else ""


def cokme_raporu(k):
    """Bir coredump günlük kaydından rapor üretir (ya da None)."""
    exe = k.get("COREDUMP_EXE", "")
    comm = k.get("COREDUMP_COMM", "") or os.path.basename(exe)
    cmd = k.get("COREDUMP_CMDLINE", "")          # yalnız burada sınıflandırma için okunur, GÖNDERİLMEZ
    sinyal = k.get("COREDUMP_SIGNAL_NAME", "")
    sinyal = sinyal if re.fullmatch(r"SIG[A-Z0-9]+", sinyal or "") else ""
    paket = k.get("COREDUMP_PACKAGE_NAME", "")
    surum = k.get("COREDUMP_PACKAGE_VERSION", "")
    if not paket:
        paket, surum = paket_bul(exe)
    # Kullanıcının kendi klasöründeki paketsiz program (kendi yazdığı araç, derlediği sunucu…) AngoraOS'u ilgilendirmez;
    # adı da kişiseldir. AppImage /tmp/.mount_* altından çalışır, buraya takılmaz.
    if not paket and re.match(r"(/var)?/home/|/root/", exe) and "/flatpak/" not in exe:
        return None
    angora = _angora_uygulamasi(cmd) if (comm.startswith("python") or exe.startswith("/usr/lib/angora/")) else ""
    if angora or paket.startswith("angora") or exe.startswith("/usr/lib/angora/"):
        ad = angora if angora.startswith("angora-") else "angora-" + (angora or comm)
        kapsam = "kabuk" if ad == "angora-kabuk" else "angora"
        if not surum:
            surum = sistem_surumu()[0]
    elif comm in KABUK or os.path.basename(exe) in KABUK:
        ad, kapsam = os.path.basename(exe) or comm, "kabuk"
    elif comm in SISTEM or os.path.basename(exe) in SISTEM or (k.get("COREDUMP_UNIT") and not k.get("COREDUMP_UNIT", "").startswith("user@")):
        ad, kapsam = os.path.basename(exe) or comm, "sistem"
    else:
        # Üçüncü taraf uygulama: yığın izi gönderilmez, yalnız adı/paketi/sürümü (uyumsuzluk)
        kaynak = "flatpak" if exe.startswith("/app/") or "/flatpak/" in exe else \
                 "wine" if re.search(r"wine|proton|\.exe$", exe + " " + comm, re.I) else \
                 "appimage" if "/tmp/.mount_" in exe else ("deb" if paket else "diger")
        ad = temizle(os.path.basename(exe) or comm)[:120]
        if kaynak == "diger" and ad.startswith("~"):
            return None
        return {"tur": "uyumsuzluk", "uygulama": ad, "paket": paket, "paket_surum": surum, "kaynak": kaynak,
                "neden": "cokme", "ayrinti": sinyal}
    cerceve = _yigin_coz(k.get("MESSAGE", ""))
    return {"tur": "cokme", "kapsam": kapsam, "uygulama": ad, "paket": paket, "paket_surum": surum, "sinyal": sinyal,
            "imza": _imza(ad, cerceve), "yigin": cerceve}


def cekirdek_raporu(k):
    """bin/angora-panik: önceki açılıştaki çekirdek paniği (pstore özeti)."""
    surum = k.get("ANGORA_CEKIRDEK", "")
    surum = surum if re.fullmatch(r"\d+\.\d+[\w.+-]*", surum or "") else ""
    modul = k.get("ANGORA_MODUL", "")
    modul = modul if re.fullmatch(r"[\w-]{1,60}", modul or "") else ""
    neden = temizle(k.get("ANGORA_NEDEN", ""))[:240]
    try:
        cerceve = [temizle(c)[:160] for c in json.loads(k.get("ANGORA_YIGIN", "[]"))][:30]
    except ValueError:
        cerceve = []
    tur = k.get("ANGORA_TUR", "") if re.fullmatch(r"[a-z_]{1,20}", k.get("ANGORA_TUR", "")) else "genel"
    imza = hashlib.sha1(("linux|" + tur + "|" + modul + "|" + "|".join(cerceve[:6])).encode()).hexdigest()[:16]
    return {"tur": "cokme", "kapsam": "cekirdek", "uygulama": "linux" + (f" ({modul})" if modul else ""),
            "paket": f"linux-image-{surum}" if surum else "", "paket_surum": surum, "sinyal": "",
            "imza": imza, "yigin": cerceve + ([neden] if neden else [])}


def python_raporu(k):
    ad = k.get("ANGORA_UYG", "")
    if not re.fullmatch(r"[a-z0-9-]{1,40}", ad):
        return None
    try:
        cerceve = [temizle(c)[:200] for c in json.loads(k.get("ANGORA_YIGIN", "[]"))][:40]
    except ValueError:
        cerceve = []
    istisna = temizle(k.get("ANGORA_ISTISNA", ""))[:240]
    tur = istisna.split(":", 1)[0]
    imza = hashlib.sha1((ad + "|" + tur + "|" + "|".join(c.split(" ", 1)[-1] + "@" + c.split(":", 1)[0] for c in cerceve[-6:])).encode()).hexdigest()[:16]
    return {"tur": "cokme", "kapsam": "kabuk" if ad == "kabuk" else "angora", "uygulama": "angora-" + ad,
            "paket": "", "paket_surum": sistem_surumu()[0], "sinyal": "", "imza": imza, "yigin": cerceve + [istisna]}


UYUM_DESENLERI = [
    (r"error while loading shared libraries: ([^:\s]+)", "eksik_kutuphane"),
    (r"([\w.+-]+\.so[\w.]*): cannot open shared object file", "eksik_kutuphane"),
    (r"version [`']((?:GLIBC|GLIBCXX|CXXABI|GCC|OPENSSL|Qt)_[\w.]+)' not found", "surum_uyumsuz"),
    (r"CPU ISA level is lower than required|Illegal instruction|(?:requires|needs) (?:AVX|SSE)[\w.]*", "islemci"),
    (r"^(?:error: (?:app|runtime)/.*|bwrap: .*|wine: .*|err:module:.*)|Failed to execute child process.*|"
     r"\S+ is not installed.*|Unable to find a matching runtime.*", "acilis_hatasi"),
]


def uyum_raporu(mesaj):
    """angora-tani-calistir satırı: 'uygulama=Ad|flatpak=kimlik|calistirilan=ikili<TAB>hata satırı'"""
    bas, _, satir = (mesaj or "").partition("\t")
    alan = dict(p.split("=", 1) for p in bas.split("|") if "=" in p)
    ad = temizle(alan.get("uygulama", ""))[:120]
    if not ad:
        return None
    for desen, neden in UYUM_DESENLERI:
        m = re.search(desen, satir, re.I | re.M)
        if not m:
            continue
        ayrinti = m.group(1) if m.groups() else m.group(0)
        flatpak = alan.get("flatpak", "")
        ikili = alan.get("calistirilan", "")
        if flatpak:
            kaynak, paket, surum = "flatpak", flatpak, flatpak_surumu(flatpak)
        elif re.search(r"wine|proton|\.exe$", ikili + " " + satir, re.I):
            kaynak, paket, surum = "wine", "", ""
        elif ikili.lower().endswith(".appimage"):
            kaynak, paket, surum = "appimage", "", ""
        else:
            paket, surum = paket_bul(ikili if ikili.startswith("/") else (_which(ikili) or ""))
            kaynak = "deb" if paket else "diger"
        return {"tur": "uyumsuzluk", "uygulama": ad, "paket": paket[:120], "paket_surum": surum, "kaynak": kaynak,
                "neden": neden, "ayrinti": temizle(ayrinti.strip())[:300]}
    return None


def _which(ad):
    if not ad or "/" in ad:
        return ad
    for d in ("/usr/bin", "/bin", "/usr/games", "/usr/local/bin"):
        y = os.path.join(d, ad)
        if os.path.isfile(y):
            return y
    return ""


# ── Donanım özeti ─────────────────────────────────────────────────────────
def _oku(yol):
    try:
        with open(yol, encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def _pci_adlari():
    """lspci -vmm -nn: yuva → (ad, sürücü)"""
    adlar = {}
    try:
        r = subprocess.run(["lspci", "-vmm", "-nn", "-k"], capture_output=True, text=True, timeout=15, env={"LC_ALL": "C", "PATH": "/usr/bin:/bin"})
    except (OSError, subprocess.SubprocessError):
        return adlar
    for blok in r.stdout.split("\n\n"):
        d = dict(re.findall(r"^(\w+):\s*(.*)$", blok, re.M))
        if "Slot" not in d:
            continue
        sat = re.sub(r"\s*\[[0-9a-f]{4}\]$", "", d.get("Vendor", ""))
        cihaz = re.sub(r"\s*\[[0-9a-f]{4}\]$", "", d.get("Device", ""))
        adlar[d["Slot"]] = (f"{sat} {cihaz}".strip(), d.get("Driver", ""))
    return adlar


def _usb_adi(yol):
    sat, urun = _oku(os.path.join(yol, "manufacturer")), _oku(os.path.join(yol, "product"))
    return f"{sat} {urun}".strip()


def donanim_ozeti():
    aygitlar, gorulen = [], set()
    adlar = _pci_adlari()
    siniflar = {"0x0300": "gpu", "0x0302": "gpu", "0x0380": "gpu", "0x0280": "wifi", "0x0200": "ethernet",
                "0x0403": "ses", "0x0401": "ses", "0x0d11": "bluetooth"}
    for d in sorted(glob.glob("/sys/bus/pci/devices/*")):
        sinif = siniflar.get(_oku(d + "/class")[:6])
        if not sinif:
            continue
        yuva = os.path.basename(d)
        kimlik = _oku(d + "/vendor")[2:] + ":" + _oku(d + "/device")[2:]
        surucu = os.path.basename(os.path.realpath(d + "/driver")) if os.path.exists(d + "/driver") else ""
        if sinif == "gpu":
            calisiyor = bool(surucu) and surucu not in ("vfio-pci", "pci-stub") and bool(glob.glob(d + "/drm/card*"))
        elif sinif in ("wifi", "ethernet"):
            calisiyor = bool(surucu) and bool(glob.glob(d + "/net/*"))
        elif sinif == "ses":
            # SOF sürücüsünde (yeni Intel dizüstüler) kart, alttaki makine aygıtındadır: …/skl_hda_dsp_generic/sound/card0
            calisiyor = bool(surucu) and bool(glob.glob(d + "/sound/card*") or glob.glob(d + "/*/sound/card*"))
        else:
            calisiyor = bool(surucu)
        ad = adlar.get(yuva[5:] if yuva.startswith("0000:") else yuva, ("", ""))[0] or adlar.get(yuva, ("", ""))[0]
        aygitlar.append({"sinif": sinif, "ad": ad[:160], "kimlik": kimlik, "surucu": surucu, "calisiyor": calisiyor})
        gorulen.add(os.path.realpath(d))
    # USB Wi‑Fi, kablolu ağ ve Bluetooth (PCI'da olmayanlar)
    for net in glob.glob("/sys/class/net/*"):
        ad = os.path.basename(net)
        if ad == "lo" or not os.path.exists(net + "/device"):
            continue
        aygit = os.path.realpath(net + "/device")
        if aygit in gorulen or "/usb" not in aygit:
            continue
        usb = os.path.dirname(aygit) if not os.path.exists(aygit + "/idVendor") else aygit
        sinif = "wifi" if os.path.exists(net + "/wireless") or os.path.exists(net + "/phy80211") else "ethernet"
        surucu = os.path.basename(os.path.realpath(net + "/device/driver")) if os.path.exists(net + "/device/driver") else ""
        aygitlar.append({"sinif": sinif, "ad": _usb_adi(usb)[:160], "kimlik": _oku(usb + "/idVendor") + ":" + _oku(usb + "/idProduct"),
                         "surucu": surucu, "calisiyor": bool(surucu)})
        gorulen.add(aygit)
    for hci in glob.glob("/sys/class/bluetooth/hci*"):
        aygit = os.path.realpath(hci + "/device")
        if aygit in gorulen:
            continue
        usb = os.path.dirname(aygit) if not os.path.exists(aygit + "/idVendor") else aygit
        surucu = os.path.basename(os.path.realpath(hci + "/device/driver")) if os.path.exists(hci + "/device/driver") else ""
        kimlik = (_oku(usb + "/idVendor") + ":" + _oku(usb + "/idProduct")) if os.path.exists(usb + "/idVendor") else ""
        aygitlar.append({"sinif": "bluetooth", "ad": _usb_adi(usb)[:160], "kimlik": kimlik if kimlik != ":" else "",
                         "surucu": surucu, "calisiyor": True})
        gorulen.add(aygit)
    # Ses: aygıt var ama hiç ses kartı yoksa (ör. SOF aygıt yazılımı eksik) "çalışmıyor" zaten yukarıda görünür
    eksik = set()
    try:
        r = subprocess.run(["journalctl", "-k", "-b", "-o", "cat", "--no-pager", "-q"], capture_output=True, text=True, timeout=30)
        for m in re.finditer(r"(?:Direct firmware load for|failed to load firmware|firmware: failed to load) ([\w./+-]+)", r.stdout):
            eksik.add(m.group(1).rstrip(".,"))
    except (OSError, subprocess.SubprocessError):
        pass
    return {"tur": "donanim", "aygitlar": aygitlar[:40], "eksik_yazilim": sorted(eksik)[:30]}


# ── Hizmet ────────────────────────────────────────────────────────────────
def _gunluk_okuyucu(durum):
    komut = ["journalctl", "-f", "-o", "json", "--no-pager", "-q"]
    imlec = durum.get("imlec")
    komut += ["--after-cursor=" + imlec] if imlec else ["--since=-10min"]
    komut += ["MESSAGE_ID=" + COREDUMP_MESAJ, "+", "SYSLOG_IDENTIFIER=angora-uyum", "SYSLOG_IDENTIFIER=angora-py",
              "SYSLOG_IDENTIFIER=angora-cekirdek"]
    return subprocess.Popen(komut, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)


def _isle(k, durum):
    if k.get("MESSAGE_ID") == COREDUMP_MESAJ:
        r = cokme_raporu(k)
    elif k.get("SYSLOG_IDENTIFIER") == "angora-py":
        r = python_raporu(k)
    elif k.get("SYSLOG_IDENTIFIER") == "angora-uyum":
        r = uyum_raporu(k.get("MESSAGE", "") if isinstance(k.get("MESSAGE"), str) else "")
    elif k.get("SYSLOG_IDENTIFIER") == "angora-cekirdek":
        r = cekirdek_raporu(k)
    else:
        r = None
    if r:
        kuyruga_ekle(r, durum)


def donanim_gerekli_mi(durum):
    _, mark = sistem_surumu()
    return durum.get("donanim_mark") != mark or time.time() - durum.get("donanim_zaman", 0) > DONANIM_ARALIK


def servis():
    if not acik_mi():
        print("angora-tani: Analiz ve İyileştirmeler kapalı; çıkılıyor", flush=True)
        return 0
    _dizinler()
    durum = _json_oku(DURUM, {})
    okuyucu = _gunluk_okuyucu(durum)
    tampon = b""
    son_is, son_ayar = 0.0, 0.0
    while True:
        hazir, _, _ = select.select([okuyucu.stdout], [], [], 60)
        if hazir:
            parca = os.read(okuyucu.stdout.fileno(), 65536)
            if not parca:
                okuyucu.wait()
                time.sleep(5)
                tampon = b""
                okuyucu = _gunluk_okuyucu(durum)
                continue
            tampon += parca
            *satirlar, tampon = tampon.split(b"\n")
            if len(tampon) > 4 * 1024 * 1024:      # olağan dışı büyük kayıt: atla
                tampon = b""
            for satir in satirlar:
                try:
                    k = json.loads(satir.decode("utf-8", "replace"))
                    _isle(k, durum)
                    durum["imlec"] = k.get("__CURSOR", durum.get("imlec"))
                except (ValueError, OSError) as e:
                    print("angora-tani: kayıt işlenemedi:", e, flush=True)
            if satirlar:
                _json_yaz(DURUM, durum)
        simdi = time.time()
        if simdi - son_ayar > 30:
            son_ayar = simdi
            if not acik_mi():      # kullanıcı kapattı (angora-gizlilik hizmeti de durdurur)
                okuyucu.terminate()
                return 0
        if simdi - son_is > 300:
            son_is = simdi
            if donanim_gerekli_mi(durum):
                try:
                    kuyruga_ekle(donanim_ozeti(), {"son_gorulme": {}})
                    durum["donanim_mark"] = sistem_surumu()[1]
                    durum["donanim_zaman"] = simdi
                except Exception as e:  # noqa: BLE001
                    print("angora-tani: donanım özeti alınamadı:", e, flush=True)
            if gonder(durum):
                print("angora-tani: raporlar gönderildi", flush=True)
            _json_yaz(DURUM, durum)


def main():
    islem = sys.argv[1] if len(sys.argv) > 1 else ""
    if islem == "servis":
        return servis()
    if islem == "kosul":            # systemd ExecCondition: izin yoksa hizmet başlamaz
        return 0 if acik_mi() else 1
    if islem == "donanim":
        print(json.dumps(donanim_ozeti(), ensure_ascii=False, indent=1))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
