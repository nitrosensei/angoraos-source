"""AngoraOS Mobile — Yazılım Güncelleme arka ucu (kablosuz güncelleme, OTA).

/usr/lib/angora/angora-guncelleme mobilde (/etc/angora-mobil varsa) komutları buraya devreder; Ayarlar → Genel →
Yazılım Güncelleme (uygulamalar/ayarlar/bolmeler/GuncellemeMobil.qml) aynı dosyaları okur. Tasarım: docs/mobil.md §12.

Sistem güncellemesi = imzalı tam sistem paketi (.angora: rootfs.img.gz, isteğe bağlı boot.img). Akış:
  denetle  bildirim (<sunucu>/<aygıt>/<kanal>/son.json + .asc) indirilir, depo anahtarının AÇIK yarısıyla (sqv)
           doğrulanır; bildirim elimizdekinden eskiyse yok sayılır (eski bildirimle güncelleme gizlenemez).
  yukle    paket /userdata/angora/guncelleme/'ye indirilir (kaldığı yerden sürer), sha256 bildirimle, bilgi.txt
           imzası kurtarma anahtarıyla, aygıt ve sürüm bildirimle karşılaştırılır. Tutmazsa dosya silinir.
  kur      pil ≥ %50, kurtarma kurulu, yer yeterli → kur.istek yazılır, tablet Angora Kurtarma'yla açılır. Kurtarma
           her şeyi yeniden doğrular, kurar, eski sistemi (ve çekirdeği) saklar; yeni sistem art arda açılamazsa
           kendiliğinden eskisine döner (distro/mobil/kurtarma/islem.sh: otomatik-guncelle, otomatik-geri).
Komutlar (kök): denetle | yukle | baslat | kur [--sinama] | gece 0|1 | zamanli | ayar denetle|indir|gece 0|1 |
                sunucu URL | kanal AD.   Kullanıcı oturumu: bildir.
"""
import fcntl
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

KIMLIK = "/etc/angora-mobil"
DURUM_DIZIN = "/var/lib/angora/guncelleme"
DURUM = DURUM_DIZIN + "/durum.json"
SON_BILDIRIM = DURUM_DIZIN + "/son-bildirim.json"     # son kabul edilen (imzası doğru) bildirim
INDIRILEN = DURUM_DIZIN + "/indirilen.json"           # doğrulanmış paketin kaydı (ad, sha256, boyut, mtime)
GECE_ISTEK = DURUM_DIZIN + "/gece-kur"                # "Bu Gece Yükle" (bir kerelik)
CALISMA = "/run/angora-guncelleme"
ILERLEME = CALISMA + "/ilerleme.json"
AYAR = "/etc/angora/guncelleme.conf"
GUNLUK = "/var/log/angora-guncelleme.log"
VERI = "/userdata/angora"
GUN = VERI + "/guncelleme"                            # kurtarmada /veri/angora/guncelleme
KD = VERI + "/kurtarma"
GUVEN = "/usr/share/angora/guncelleme"
DEPO_ANAHTARI = GUVEN + "/angora-archive-keyring.asc"  # yalnız açık anahtar
KURTARMA_ANAHTARI = GUVEN + "/kurtarma-genel.pem"     # yalnız açık anahtar
PIL_SINIR = 50
GECE = (2, 5)                                         # gece kurulum saatleri [2, 5)
VARSAYILAN = {"DENETLE": "1", "INDIR": "1", "GECE": "0",
              "MOBIL_SUNUCU": "https://angora.org.tr/depo/mobil", "MOBIL_KANAL": "kararli"}
AJAN = "AngoraOS-Guncelleme/1"


# ── Yardımcılar ──────────────────────────────────────────────────
def gunluk(*ileti):
    try:
        with open(GUNLUK, "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + "mobil: " + " ".join(str(i) for i in ileti) + "\n")
    except OSError:
        pass


def calistir(komut, zaman=120):
    try:
        r = subprocess.run(komut, capture_output=True, text=True, timeout=zaman,
                           env=dict(os.environ, LC_ALL="C.UTF-8"))
        return r.returncode, r.stdout, r.stderr
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, "", str(e)


def json_oku(yol, varsayilan=None):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {} if varsayilan is None else varsayilan


def json_yaz(yol, veri, kip=0o644):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    with open(yol + ".yeni", "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=1)
    os.chmod(yol + ".yeni", kip)
    os.replace(yol + ".yeni", yol)


def kok_gerek():
    if os.geteuid() != 0:
        sys.exit("kök yetkisi gerekiyor")


def ayarlar():
    a = dict(VARSAYILAN)
    try:
        for s in open(AYAR, encoding="utf-8"):
            m = re.match(r"^\s*([A-Z_]+)\s*=\s*(\S*)", s)
            if m:
                a[m.group(1)] = m.group(2)
    except OSError:
        pass
    return a


def ayar_kaydet(degisen):
    a = ayarlar()
    a.update(degisen)
    os.makedirs(os.path.dirname(AYAR), exist_ok=True)
    with open(AYAR + ".yeni", "w", encoding="utf-8") as f:
        f.write("# Ayarlar → Yazılım Güncelleme (AngoraOS Mobile)\n" + "".join("%s=%s\n" % kv for kv in a.items()))
    os.chmod(AYAR + ".yeni", 0o644)
    os.replace(AYAR + ".yeni", AYAR)


def ilerleme(**alanlar):
    v = json_oku(ILERLEME)
    v.update(alanlar, zaman=int(time.time()))
    json_yaz(ILERLEME, v)


def kimlik():
    """Kurulu sistem: /etc/angora-mobil (AYGIT, AYGIT_AD, ANGORA_SURUM, DERLEME) + os-release'teki Mark."""
    k = {"aygit": "", "ad": "", "surum": "", "derleme": "", "mark": 0}
    try:
        for s in open(KIMLIK, encoding="utf-8"):
            m = re.match(r'^(\w+)=["\']?(.*?)["\']?\s*$', s)
            if m:
                k[{"AYGIT": "aygit", "AYGIT_AD": "ad", "ANGORA_SURUM": "surum", "DERLEME": "derleme"}.get(m.group(1), "_")] = m.group(2)
    except OSError:
        pass
    k.pop("_", None)
    try:
        m = re.search(r"Mark(\d+)", open("/etc/os-release", encoding="utf-8").read())
        k["mark"] = int(m.group(1)) if m else 0
    except OSError:
        pass
    return k


def surum_anahtari(s):
    return tuple(int(p) for p in re.findall(r"\d+", s or "")) or (0,)


def daha_yeni(m, k):
    """Bildirimdeki sistem kurulu olandan yeni mi? Önce sürüm (0.8 > 0.7), eşitse derleme zamanı."""
    return (surum_anahtari(m.get("surum")), m.get("derleme") or "") > (surum_anahtari(k.get("surum")), k.get("derleme") or "")


def pil():
    """{yuzde, sarj, adaptor}: yüzde None ise pil okunamadı."""
    y = "/sys/class/power_supply"
    d = {"yuzde": None, "sarj": False, "adaptor": False}

    def oku(a, b):
        try:
            return open(os.path.join(y, a, b)).read().strip()
        except OSError:
            return ""
    try:
        adlar = os.listdir(y)
    except OSError:
        adlar = []
    for a in adlar:
        tur = oku(a, "type")
        if tur == "Battery" and oku(a, "scope") != "Device" and d["yuzde"] is None:
            try:
                d["yuzde"] = int(oku(a, "capacity"))
            except ValueError:
                pass
            d["sarj"] = d["sarj"] or oku(a, "status") in ("Charging", "Full")
        elif tur == "Mains" and oku(a, "online") == "1":
            d["adaptor"] = d["sarj"] = True
    return d


def wifi_uygun():
    """Wi-Fi'ye bağlı ve bağlantı kotalı değil (NetworkManager Metered: 1 evet, 3 tahminen evet)."""
    nm = ["busctl", "get-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
          "org.freedesktop.NetworkManager"]
    k, c, _ = calistir(nm + ["PrimaryConnectionType"], 10)
    if k != 0 or "802-11-wireless" not in c:
        return False
    k, c, _ = calistir(nm + ["Metered"], 10)
    return not (k == 0 and c.split()[-1:] in (["1"], ["3"]))


def bos_yer(yol):
    try:
        s = os.statvfs(yol)
        return s.f_bavail * s.f_frsize
    except OSError:
        return 0


def kurtarma_bilgisi():
    oz = ""
    try:
        oz = open(KD + "/ozellikler").read()
    except OSError:
        pass
    return {"kurulu": os.path.exists(KD + "/kurulu"), "otomatik": "otomatik-guncelle" in oz.split()}


def son_kurulum():
    """Kurtarmanın yazdığı son kurulum sonucu (islem.sh → guncelleme/son-kurulum): durum, surum, ileti, zaman."""
    d = {}
    try:
        for s in open(GUN + "/son-kurulum", encoding="utf-8"):
            if "=" in s:
                a, v = s.rstrip("\n").split("=", 1)
                d[a] = v
        d["zaman"] = int(d.get("zaman") or os.stat(GUN + "/son-kurulum").st_mtime)
    except (OSError, ValueError):
        return None
    return d if d.get("durum") else None


# ── Bildirim (manifest) ──────────────────────────────────────────
def bildirim_url(a=None):
    a = a or ayarlar()
    return "%s/%s/%s/son.json" % (a["MOBIL_SUNUCU"].rstrip("/"), kimlik()["aygit"], a["MOBIL_KANAL"])


class Yok(Exception):
    """Bu aygıt/kanal için yayımlanmış güncelleme yok (sunucu 404)."""


def indir_bellek(url, sinir=1 << 20):
    istek = urllib.request.Request(url, headers={"User-Agent": AJAN, "Cache-Control": "no-cache"})
    with urllib.request.urlopen(istek, timeout=30) as y:
        veri = y.read(sinir + 1)
    if len(veri) > sinir:
        raise ValueError("çok büyük: " + url)
    return veri


def bildirim_al():
    """İmzası doğrulanmış bildirim. Hatalar: Yok (404), OSError (ağ), ValueError (imza/alan)."""
    url = bildirim_url()
    try:
        govde = indir_bellek(url)
        imza = indir_bellek(url + ".asc", 64 << 10)
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise Yok() from e
        raise OSError("HTTP %d" % e.code) from e
    with tempfile.TemporaryDirectory() as t:
        open(os.path.join(t, "son.json"), "wb").write(govde)
        open(os.path.join(t, "son.json.asc"), "wb").write(imza)
        # --not-after: sqv öntanımlı olarak "şimdi"den sonra atılmış imzayı reddeder; saati birkaç saniye/dakika geri
        # kalan tablet yeni yayımlanan bildirimi "imza tutmuyor" sanmasın (2 gün pay; tazelik "olusturma" ile denetlenir)
        sonra = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 2 * 86400))
        k, _, h = calistir(["sqv", "--not-after", sonra, "--keyring", DEPO_ANAHTARI, os.path.join(t, "son.json.asc"),
                            os.path.join(t, "son.json")], 30)
        if k != 0:
            raise ValueError("bildirim imzası tutmuyor: " + h.strip()[:200])
    m = json.loads(govde.decode("utf-8"))
    ki = kimlik()
    if m.get("bicim") != 1 or m.get("aygit") != ki["aygit"] or m.get("kanal") != ayarlar()["MOBIL_KANAL"] or not re.fullmatch(r"[\w.+-]+\.angora", os.path.basename(m.get("dosya", ""))):
        raise ValueError("bildirim bu aygıt için değil ya da bozuk")
    for a in ("boyut", "acik_boyut"):
        if not isinstance(m.get(a), int) or m[a] <= 0:
            raise ValueError("bildirim bozuk: " + a)
    if not re.fullmatch(r"[0-9a-f]{64}", m.get("sha256", "")):
        raise ValueError("bildirim bozuk: sha256")
    eski = json_oku(SON_BILDIRIM)
    if eski.get("aygit") == m["aygit"] and eski.get("kanal") == m.get("kanal") and m.get("olusturma", "") < eski.get("olusturma", ""):
        gunluk("sunucudaki bildirim elimizdekinden eski (%s < %s), eldeki kullanılıyor" % (m.get("olusturma"), eski.get("olusturma")))
        return eski
    m["url"] = urllib.parse.urljoin(url, m["dosya"])
    json_yaz(SON_BILDIRIM, m)
    return m


def paket_yolu(m):
    return os.path.join(GUN, os.path.basename(m["dosya"]))


def indirildi_mi(m):
    if not m:
        return False
    i, y = json_oku(INDIRILEN), paket_yolu(m)
    try:
        st = os.stat(y)
    except OSError:
        return False
    return i.get("sha256") == m["sha256"] and i.get("ad") == os.path.basename(y) and st.st_size == m["boyut"] \
        and int(st.st_mtime) == i.get("mtime")


def bilgi_dogrula(yol, m):
    """Paketin başındaki bilgi.txt'yi kurtarma anahtarıyla doğrular, alanları bildirimle karşılaştırır."""
    b = s = None
    with tarfile.open(yol, "r:") as tf:
        for ti in tf:
            if ti.name == "bilgi.txt":
                b = tf.extractfile(ti).read(64 << 10)
            elif ti.name == "bilgi.txt.sig":
                s = tf.extractfile(ti).read(1024)
            if b is not None and s is not None:
                break
    if b is None or s is None:
        raise ValueError("paket bilgisi yok")
    with tempfile.TemporaryDirectory() as t:
        open(os.path.join(t, "b"), "wb").write(b)
        open(os.path.join(t, "s"), "wb").write(s)
        k, _, h = calistir(["openssl", "pkeyutl", "-verify", "-pubin", "-inkey", KURTARMA_ANAHTARI, "-rawin",
                            "-in", os.path.join(t, "b"), "-sigfile", os.path.join(t, "s")], 30)
        if k != 0:
            raise ValueError("paket imzası tutmuyor: " + h.strip()[:200])
    alan = dict(s.split("=", 1) for s in b.decode("utf-8").splitlines() if "=" in s)
    if alan.get("tur") != "angora-mobil-sistem" or alan.get("aygit") != m["aygit"] or alan.get("surum") != m["surum"] \
            or int(alan.get("acik_boyut") or 0) != m["acik_boyut"]:
        raise ValueError("paket bildirimle uyuşmuyor")
    return alan


# ── Durum ────────────────────────────────────────────────────────
def durum_yaz(m=None, hata="", zaman=None):
    ki = kimlik()
    a = ayarlar()
    g = None
    if m and daha_yeni(m, ki):
        g = {k: m.get(k) for k in ("surum", "mark", "derleme", "boyut", "acik_boyut", "notlar", "cekirdek", "olusturma")}
    kismi = 0
    if g and not indirildi_mi(m):
        try:
            kismi = os.path.getsize(paket_yolu(m) + ".indiriliyor")
        except OSError:
            pass
    d = {"mobil": True, "zaman": int(zaman if zaman is not None else time.time()), "hata": hata,
         "kimlik": ki, "kanal": a["MOBIL_KANAL"], "guncelleme": g,
         "indirildi": bool(g) and indirildi_mi(m), "kismi": kismi,
         "gece": os.path.exists(GECE_ISTEK), "son_kurulum": son_kurulum(), "kurtarma": kurtarma_bilgisi()}
    json_yaz(DURUM, d)
    return d


def denetle():
    kok_gerek()
    m, hata = None, ""
    try:
        m = bildirim_al()
    except Yok:
        gunluk("denetim: bu aygıt/kanal için yayımlanmış güncelleme yok", bildirim_url())
    except ValueError as e:
        gunluk("denetim: doğrulanamadı:", e)
        hata = "imza"
    except (OSError, urllib.error.URLError) as e:
        gunluk("denetim: bağlantı:", e)
        hata = "baglanti"
        m = json_oku(SON_BILDIRIM) or None      # çevrimdışıyken son doğrulanmış bildirim
    d = durum_yaz(m, hata)
    gunluk("denetim:", (d["guncelleme"] or {}).get("surum") or "güncel", "indirildi" if d["indirildi"] else "", hata)
    return d


# ── İndirme ──────────────────────────────────────────────────────
def kilitle():
    os.makedirs(CALISMA, exist_ok=True)
    f = open(CALISMA + "/kilit", "w")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return None
    return f


def yukle():
    """Bekleyen sistem güncellemesini indir ve doğrula (kurmaz; kurulum yeniden başlatma ister: kur)."""
    kok_gerek()
    kilit = kilitle()
    if not kilit:
        sys.exit("Güncelleme zaten sürüyor")
    bas = time.time()
    ilerleme(calisiyor=True, bitti=False, basarili=None, hata="", yuzde=0, metin="Hazırlanıyor…",
             alinan=0, toplam=0, kalan_sn=None, baslangic=int(bas), asama="indir")

    def durdur(*_):     # kapanış ya da systemctl stop: yarım dosya kalır, sonraki indirme oradan sürer
        ilerleme(calisiyor=False, bitti=True, basarili=False, hata="durduruldu", yuzde=0, metin="", kalan_sn=None)
        gunluk("indirme durduruldu (kaldığı yerden sürer)")
        os._exit(1)
    signal.signal(signal.SIGTERM, durdur)

    def bitir(hata):
        d = durum_yaz(json_oku(SON_BILDIRIM) or None, zaman=json_oku(DURUM).get("zaman"))
        ilerleme(calisiyor=False, bitti=True, basarili=not hata, hata=hata, yuzde=100 if not hata else 0,
                 metin="", kalan_sn=None)
        gunluk("indirme bitti:", hata or "başarılı", (d.get("guncelleme") or {}).get("surum", ""))
        return 0 if not hata else 1

    try:
        m = bildirim_al()
    except Yok:
        return bitir("yok")
    except ValueError as e:
        gunluk("indirme: bildirim doğrulanamadı:", e)
        return bitir("imza")
    except (OSError, urllib.error.URLError) as e:
        gunluk("indirme: bildirim alınamadı:", e)
        return bitir("baglanti")
    if not daha_yeni(m, kimlik()):
        return bitir("yok")
    if indirildi_mi(m):
        return bitir("")
    hedef = paket_yolu(m)
    yarim = hedef + ".indiriliyor"
    os.makedirs(GUN, exist_ok=True)
    gerek = m["boyut"] + m["acik_boyut"] + (512 << 20)
    try:
        gerek -= os.path.getsize(yarim)
    except OSError:
        pass
    if bos_yer(GUN) < gerek:
        return bitir("disk")
    # Önceki indirmeler (başka sürümün paketi) temizlenir; kullanıcının elle koyduğu paketlere dokunulmaz
    eski = json_oku(INDIRILEN)
    if eski.get("ad") and eski["ad"] != os.path.basename(hedef):
        for y in (os.path.join(GUN, eski["ad"]), os.path.join(GUN, eski["ad"]) + ".indiriliyor"):
            try:
                os.remove(y)
            except OSError:
                pass
        os.remove(INDIRILEN)
    yarim_kayit = yarim + ".json"
    if json_oku(yarim_kayit).get("sha256") != m["sha256"]:     # yarım dosya başka bir paketinse baştan
        for y in (yarim, yarim_kayit):
            try:
                os.remove(y)
            except OSError:
                pass
    json_yaz(yarim_kayit, {"sha256": m["sha256"], "url": m["url"]}, 0o600)
    ozet = hashlib.sha256()
    alinan = 0
    if os.path.exists(yarim):
        with open(yarim, "rb") as f:
            for b in iter(lambda: f.read(1 << 20), b""):
                ozet.update(b)
                alinan += len(b)
    toplam = m["boyut"]
    surum = "AngoraOS Mobile %s" % m["surum"]
    try:
        deneme = 0
        while alinan < toplam:
            istek = urllib.request.Request(m["url"], headers={"User-Agent": AJAN})
            if alinan:
                istek.add_header("Range", "bytes=%d-" % alinan)
            try:
                y = urllib.request.urlopen(istek, timeout=60)
            except (OSError, urllib.error.URLError) as e:
                deneme += 1
                gunluk("indirme bağlantısı:", e, "deneme", deneme)
                if deneme >= 5:
                    return bitir("baglanti")
                ilerleme(metin="Bağlantı bekleniyor…")
                time.sleep(min(60, 5 * deneme))
                continue
            with y:
                if alinan and y.status != 206:          # sunucu kaldığı yerden vermiyor: baştan
                    alinan, ozet = 0, hashlib.sha256()
                kip = "ab" if alinan else "wb"
                son = 0.0
                hiz_bas, hiz_alinan = time.time(), alinan
                with open(yarim, kip) as f:
                    while True:
                        b = y.read(1 << 18)
                        if not b:
                            break
                        if alinan + len(b) > toplam:
                            gunluk("indirme: sunucu bildirimdekinden büyük dosya gönderiyor")
                            raise ValueError("boyut")
                        f.write(b)
                        ozet.update(b)
                        alinan += len(b)
                        t = time.time()
                        if t - son >= 0.7:
                            son = t
                            hiz = (alinan - hiz_alinan) / max(0.5, t - hiz_bas)
                            ilerleme(yuzde=int(alinan * 95 / toplam), alinan=alinan, toplam=toplam,
                                     kalan_sn=int((toplam - alinan) / hiz) if hiz > 0 else None,
                                     metin="%s indiriliyor…" % surum)
                    f.flush()
                    os.fsync(f.fileno())
            if alinan < toplam:
                deneme += 1
                if deneme >= 5:
                    return bitir("baglanti")
        ilerleme(yuzde=96, alinan=alinan, toplam=toplam, kalan_sn=None, metin="Güncelleme doğrulanıyor…", asama="dogrula")
        if ozet.hexdigest() != m["sha256"]:
            gunluk("indirme: sha256 tutmuyor, silindi")
            os.remove(yarim); os.remove(yarim_kayit)
            return bitir("bozuk")
        try:
            bilgi_dogrula(yarim, m)
        except (ValueError, OSError, tarfile.TarError) as e:
            gunluk("indirme: paket doğrulanamadı, silindi:", e)
            os.remove(yarim); os.remove(yarim_kayit)
            return bitir("imza")
        os.replace(yarim, hedef)
        os.remove(yarim_kayit)
        json_yaz(INDIRILEN, {"ad": os.path.basename(hedef), "sha256": m["sha256"], "boyut": toplam,
                             "surum": m["surum"], "mtime": int(os.stat(hedef).st_mtime), "zaman": int(time.time())})
        return bitir("")
    except ValueError:
        try:
            os.remove(yarim)
        except OSError:
            pass
        return bitir("bozuk")
    except OSError as e:
        gunluk("indirme hatası:", repr(e))
        return bitir("disk" if getattr(e, "errno", 0) == 28 else "baglanti")


def baslat():
    kok_gerek()
    os.makedirs(CALISMA, exist_ok=True)
    ilerleme(calisiyor=True, bitti=False, basarili=None, hata="", yuzde=0, metin="Hazırlanıyor…",
             alinan=0, toplam=0, kalan_sn=None, baslangic=int(time.time()), asama="indir")
    k, _, h = calistir(["systemctl", "start", "--no-block", "angora-guncelleme-yukle.service"], 60)
    if k != 0:
        ilerleme(calisiyor=False, bitti=True, basarili=False, hata="baslatilamadi", yuzde=0)
        sys.exit(h.strip() or "başlatılamadı")
    return 0


# ── Kurulum (Angora Kurtarma'da) ─────────────────────────────────
def kur_engeli(m, d=None):
    """Kurmaya engel: "" | indirilmedi | pil | kurtarma | disk."""
    if not m or not indirildi_mi(m):
        return "indirilmedi"
    p = pil()
    if p["yuzde"] is not None and p["yuzde"] < PIL_SINIR:
        return "pil"
    if not kurtarma_bilgisi()["kurulu"]:
        return "kurtarma"
    gerek = m["acik_boyut"] + (512 << 20)
    try:
        gerek -= os.path.getsize(VERI + "/rootfs.img.onceki")     # kurtarma eski "önceki"yi siler
    except OSError:
        pass
    if bos_yer(GUN) < gerek:
        return "disk"
    return ""


def kur(sinama=False):
    kok_gerek()
    m = json_oku(SON_BILDIRIM) or None
    engel = kur_engeli(m)
    if engel:
        ilerleme(calisiyor=False, bitti=True, basarili=False, hata=engel, yuzde=0, metin="", asama="kur")
        gunluk("kurulum başlamadı:", engel)
        print(engel)
        return 1
    ad = os.path.basename(paket_yolu(m))
    istek = "paket=%s\nsha256=%s\nsurum=%s\nmark=%s\nzaman=%d\n" % (ad, m["sha256"], m["surum"], m.get("mark", ""), time.time())
    if sinama:
        print("kurulabilir:", ad, "→ kurtarma", "kendiliğinden kurar" if kurtarma_bilgisi()["otomatik"] else
              "menüsünde 'Güncelleme Yükle' gerekir")
        print(istek, end="")
        return 0
    with open(GUN + "/kur.istek.yeni", "w") as f:
        f.write(istek)
    os.replace(GUN + "/kur.istek.yeni", GUN + "/kur.istek")
    with open(KD + "/acilis-kipi", "w") as f:
        f.write("guncelle\n")
    try:
        os.remove(GECE_ISTEK)
    except OSError:
        pass
    ilerleme(calisiyor=True, bitti=False, basarili=None, hata="", yuzde=100, metin="Yeniden başlatılıyor…", asama="kur")
    gunluk("kurulum: kurtarmayla yeniden başlatılıyor,", ad)
    os.sync()
    calistir(["systemctl", "reboot", "--reboot-argument=recovery"], 60)
    return 0


def gece(acik):
    kok_gerek()
    if acik:
        open(GECE_ISTEK, "w").close()
    elif os.path.exists(GECE_ISTEK):
        os.remove(GECE_ISTEK)
    durum_yaz(json_oku(SON_BILDIRIM) or None, json_oku(DURUM).get("hata", ""), json_oku(DURUM).get("zaman"))
    return 0


def zamanli():
    """Saatlik: 6 saatte bir denetle; Wi-Fi + şarjda indir; gece 02-05 arası şarjda ve pil ≥ %50 iken kur."""
    kok_gerek()
    a = ayarlar()
    d = json_oku(DURUM)
    if (a["DENETLE"] == "1" or a["INDIR"] == "1" or a["GECE"] == "1") and time.time() - d.get("zaman", 0) > 6 * 3600:
        d = denetle()
    m = json_oku(SON_BILDIRIM) or None
    if not d.get("guncelleme") or not m:
        return 0
    p = pil()
    if not d.get("indirildi") and a["INDIR"] == "1":
        if p["sarj"] and wifi_uygun():
            gunluk("otomatik indirme başlıyor (Wi-Fi + şarj)")
            yukle()
            d = json_oku(DURUM)
        else:
            gunluk("otomatik indirme ertelendi: Wi-Fi ya da şarj yok")
    saat = time.localtime().tm_hour
    if d.get("indirildi") and (a["GECE"] == "1" or os.path.exists(GECE_ISTEK)) and GECE[0] <= saat < GECE[1]:
        if p["sarj"] and (p["yuzde"] or 0) >= PIL_SINIR:
            return kur()
        gunluk("gece kurulumu ertelendi: şarjda değil ya da pil < %50")
    return 0


def ayar(anahtar, deger):
    kok_gerek()
    harita = {"denetle": "DENETLE", "indir": "INDIR", "gece": "GECE"}
    if anahtar not in harita or deger not in ("0", "1"):
        sys.exit("kullanım: angora-guncelleme ayar denetle|indir|gece 0|1")
    ayar_kaydet({harita[anahtar]: deger})
    return 0


# ── Bildirim (kullanıcı oturumu) ─────────────────────────────────
def bildir():
    d = json_oku(DURUM)
    il = json_oku(ILERLEME)
    if il.get("calisiyor"):
        return 0
    yol = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "angora", "guncelleme-bildirim.json")
    once = json_oku(yol)
    g, sk = d.get("guncelleme"), d.get("son_kurulum")
    if sk and sk.get("zaman", 0) > once.get("kurulum", 0) and time.time() - sk["zaman"] < 3 * 86400:
        if sk.get("durum") == "basarili":
            b = ("AngoraOS Mobile %s yüklendi" % sk.get("surum", ""), "Tabletiniz güncel.")
        elif sk.get("durum") == "geri-alindi":
            b = ("Önceki sürüme dönüldü", "AngoraOS Mobile %s açılamadı; tabletiniz önceki sürümle açıldı. "
                 "Dosyalarınız yerinde." % sk.get("surum", ""))
        else:
            b = ("Güncelleme yüklenemedi", (sk.get("ileti") or "") + " Tabletiniz önceki hâliyle açıldı.")
        once["kurulum"] = sk["zaman"]
    elif g and once.get("surum") != "%s/%s" % (g.get("surum"), g.get("derleme")):
        once["surum"] = "%s/%s" % (g.get("surum"), g.get("derleme"))
        b = ("AngoraOS Mobile %s hazır" % g["surum"], "Ayarlar → Genel → Yazılım Güncelleme" if not d.get("indirildi")
             else "İndirildi; Ayarlar → Genel → Yazılım Güncelleme'den yükleyebilirsiniz.")
    else:
        return 0
    json_yaz(yol, once)
    betik = ('a=$(notify-send -a "Yazılım Güncelleme" -i system-software-update -A default=Aç --wait "$0" "$1" 2>/dev/null); '
             'case "$a" in default) exec angora-ayarlar guncelleme ;; esac')
    subprocess.Popen(["sh", "-c", betik, b[0], b[1]], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return 0


def main(a):
    komut = a[0] if a else ""
    if komut == "denetle":
        return 1 if denetle().get("hata") == "imza" else 0
    if komut == "yukle":
        return yukle()
    if komut == "baslat":
        return baslat()
    if komut == "kur":
        return kur(sinama="--sinama" in a)
    if komut == "gece" and len(a) == 2 and a[1] in ("0", "1"):
        return gece(a[1] == "1")
    if komut == "zamanli":
        return zamanli()
    if komut == "ayar" and len(a) == 3:
        return ayar(a[1], a[2])
    if komut == "sunucu" and len(a) == 2 and re.fullmatch(r"https?://[\w.:/-]+", a[1]):
        kok_gerek()
        ayar_kaydet({"MOBIL_SUNUCU": a[1].rstrip("/")})
        return 0
    if komut == "kanal" and len(a) == 2 and re.fullmatch(r"[a-z0-9-]+", a[1]):
        kok_gerek()
        ayar_kaydet({"MOBIL_KANAL": a[1]})
        return 0
    if komut == "bildir":
        return bildir()
    print(__doc__, file=sys.stderr)
    return 2
