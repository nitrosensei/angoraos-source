"""Müzik aygıtları: Android/MTP telefonlar, USB bellek/müzik çalarlar ve NitroDrop üzerinden AngoraOS mobil cihazlar.

Akış (iTunes gibi tek yönlü kopya; AngoraOS cihazlarda çift yönlü sayaç/liste birleştirme):
  aygitlari_bul()  → aygıt listesi (arka iş parçacığında çağrılır)
  muzik_istatistigi(aygit) → aygıttaki müzik sayısı/boyutu
  plan_kur(...)    → eklenecek / silinecek dosyalar, gereken alan
  Esitleyici.calis() → kopyala / dönüştür (ffmpeg) / sil, ilerleme ve iptal

Aygıtta yönetilen dosyalar <Müzik klasörü>/.angora-muzik.json kaydında tutulur: kullanıcının telefona kendi koyduğu
müziklere hiç dokunulmaz; "kitaplıkta olmayanları sil" yalnız bizim koyduğumuz dosyaları siler.
AngoraOS mobil protokolü: docs/muzik-senkron.md."""
import json
import os
import re
import shutil
import socket
import subprocess
import tempfile
import threading
import time
import urllib.parse

from .araclar import calistir
from .muzik_kitaplik import UZANTILAR, KAYIPSIZ, kucuk

KAYIT = ".angora-muzik.json"
MUZIK_ADLARI = ("Music", "MUSIC", "music", "Müzik", "Muzik")
DONUSUM = {
    "aac256": {"ad": "AAC 256 kbit/sn", "uz": ".m4a", "kbps": 256,
               "arg": ["-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart"]},
    "aac128": {"ad": "AAC 128 kbit/sn", "uz": ".m4a", "kbps": 128,
               "arg": ["-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart"]},
    "mp3": {"ad": "MP3 256 kbit/sn", "uz": ".mp3", "kbps": 256,
            "arg": ["-c:a", "libmp3lame", "-b:a", "256k", "-id3v2_version", "3"]},
}
# NitroDrop: keşif, eşleştirme, TLS pini ve istek imzası angora-drop servisinde; Müzik yalnız D-Bus üzerinden konuşur.
DROP_AD = "org.angoraos.NitroDrop"
DROP_YOL = "/org/angoraos/NitroDrop"


# ── Aygıt bulma ──────────────────────────────────────────────────
def _gio_bilgi(uri):
    k, c = calistir(["gio", "info", "-f", "-a", "filesystem::size,filesystem::free", uri], zaman=8)
    d = {}
    for s in c.splitlines():
        m = re.match(r"\s*filesystem::(size|free):\s*(\d+)", s)
        if m:
            d[m.group(1)] = int(m.group(2))
    return d.get("size", 0), d.get("free", 0)


def _mtp_aygitlari():
    """gvfs ile bağlanmış MTP aygıtları. Bağlanmamış MTP birimleri otomatik bağlanır (telefon kilitliyse olmaz)."""
    if not shutil.which("gio"):
        return []
    k, c = calistir(["gio", "mount", "-li"], zaman=8)
    baglilar, birimler, birim = {}, [], None
    for s in c.splitlines():
        m = re.match(r"\s*Mount\(\d+\):\s*(.+?)\s*->\s*(mtp://\S+)", s)
        if m:
            baglilar[m.group(2).rstrip("/") + "/"] = m.group(1)
            continue
        m = re.match(r"\s*Volume\(\d+\):\s*(.+)", s)
        if m:
            birim = m.group(1).strip()
            continue
        m = re.match(r"\s*activation_root=(mtp://\S+)", s)
        if m and birim:
            birimler.append((birim, m.group(1).rstrip("/") + "/"))
    for ad, uri in birimler:
        if uri not in baglilar:
            if calistir(["gio", "mount", uri], zaman=20)[0] == 0:
                baglilar[uri] = ad
    uid = os.getuid() if hasattr(os, "getuid") else 1000
    sonuc = []
    for uri, ad in baglilar.items():
        konak = uri[len("mtp://"):].rstrip("/")
        kok = f"/run/user/{uid}/gvfs/mtp:host={konak}"
        depolar = []
        try:
            depolar = sorted(d for d in os.listdir(kok) if os.path.isdir(os.path.join(kok, d)))
        except OSError:
            pass
        if not depolar:
            sonuc.append({"kimlik": "mtp:" + konak, "ad": ad, "tur": "mtp", "model": "Telefon", "uri": uri, "kok": "",
                          "toplam": 0, "bos": 0, "durum": "kilitli",
                          "ileti": "Telefonun kilidini açın ve USB tercihlerinden “Dosya aktarımı”nı seçin."})
            continue
        # Birincil depo: dahili depolama (SD kart ikinci sırada)
        depolar.sort(key=lambda d: (0 if re.search(r"internal|dahili|telefon|phone", d, re.I) else 1, d))
        depo = depolar[0]
        toplam, bos = _gio_bilgi(uri + urllib.parse.quote(depo) + "/")
        if not toplam:
            try:
                st = os.statvfs(os.path.join(kok, depo))
                toplam, bos = st.f_blocks * st.f_frsize, st.f_bavail * st.f_frsize
            except OSError:
                pass
        model = re.sub(r"_[0-9A-F]{8,}$", "", konak).replace("_", " ")
        sonuc.append({"kimlik": "mtp:" + konak, "ad": ad, "tur": "mtp", "model": model, "uri": uri,
                      "kok": os.path.join(kok, depo), "depo": depo, "toplam": toplam, "bos": bos, "durum": "hazir", "ileti": ""})
    return sonuc


def _usb_aygitlari():
    """Takılabilir (hotplug/rm) ve bağlanmış USB bellekler, kart okuyucular, müzik çalarlar."""
    if not shutil.which("lsblk"):
        return []
    k, c = calistir(["lsblk", "-J", "-b", "-o", "PATH,LABEL,SIZE,FSSIZE,FSAVAIL,MOUNTPOINT,RM,HOTPLUG,TRAN,MODEL,VENDOR,FSTYPE,TYPE"], zaman=8)
    try:
        agac = json.loads(c).get("blockdevices", [])
    except ValueError:
        return []
    sonuc = []

    def gez(d, ust):
        tasinir = bool(d.get("hotplug") or d.get("rm") or (ust or {}).get("hotplug") or (ust or {}).get("rm")) \
            or (d.get("tran") or (ust or {}).get("tran")) == "usb"
        nokta = d.get("mountpoint") or ""
        if tasinir and d.get("fstype") and d.get("type") in ("part", "disk") and nokta not in ("/", "/boot", "/boot/efi", "[SWAP]"):
            model = " ".join(x for x in [(ust or d).get("vendor") or "", (ust or d).get("model") or ""] if x).strip()
            ad = d.get("label") or model or os.path.basename(d.get("path", ""))
            girdi = {"kimlik": "usb:" + d.get("path", ""), "ad": ad, "tur": "usb", "model": model or "USB depolama",
                     "aygit": d.get("path", ""), "ustAygit": (ust or {}).get("path", ""), "kok": nokta,
                     "toplam": int(d.get("fssize") or d.get("size") or 0), "bos": int(d.get("fsavail") or 0),
                     "durum": "hazir" if nokta else "bagli_degil", "ileti": "" if nokta else "Aygıt bağlanmamış."}
            if nokta:
                try:
                    u = shutil.disk_usage(nokta)
                    girdi["toplam"], girdi["bos"] = u.total, u.free
                except OSError:
                    pass
            sonuc.append(girdi)
        for c_ in d.get("children") or []:
            gez(c_, d)

    for d in agac:
        gez(d, None)
    return sonuc


def _drop():
    """angora-drop servisinin D-Bus arayüzü (oturum veriyolunda, yoksa sistem veriyolunda). Servis yoksa None."""
    try:
        import dbus
    except ImportError:
        return None
    for veriyolu in (dbus.SessionBus, dbus.SystemBus):
        try:
            vy = veriyolu()
            if vy.name_has_owner(DROP_AD):
                return dbus.Interface(vy.get_object(DROP_AD, DROP_YOL), DROP_AD)
        except Exception:
            continue
    return None


def _angora_esler():
    """NitroDrop eşlerinden müzik yeteneği olanlar: Peers() → aa{sv} (docs/muzik-senkron.md §1)."""
    d = _drop()
    if d is None:
        return []
    sonuc = []
    for e in d.Peers(timeout=5):
        e = {str(k): v for k, v in e.items()}
        if "muzik" not in [str(x) for x in e.get("caps", [])]:
            continue
        eslesmis, acik = bool(e.get("paired", False)), bool(e.get("online", True))
        sonuc.append({"kimlik": "angora:" + str(e.get("id", "")), "esKimlik": str(e.get("id", "")), "ad": str(e.get("name", "")),
                      "tur": "angora", "model": str(e.get("model", "") or "AngoraOS mobil"), "kok": "",
                      "toplam": int(e.get("storageTotal", 0)), "bos": int(e.get("storageFree", 0)), "eslesmis": eslesmis,
                      "durum": "hazir" if eslesmis and acik else ("eslesmemis" if not eslesmis else "cevrimdisi"),
                      "ileti": "" if eslesmis and acik else
                      ("Önce Ayarlar → NitroDrop'tan bu aygıtla eşleştirin." if not eslesmis else "Aygıta şu an ulaşılamıyor.")})
    return sonuc


LOGOLAR = {"mtp": "telefon", "usb": "usb-bellek", "angora": "angora-cihaz"}


def aygitlari_bul():
    from .muzik_servisler import simge_url
    l = []
    for f in (_mtp_aygitlari, _usb_aygitlari, _angora_esler):
        try:
            l += f()
        except Exception as e:
            print("muzik: aygıt taraması", f.__name__, e)
    for a in l:
        a["logo"] = simge_url(LOGOLAR.get(a["tur"], "usb-bellek"))
    return l


def muzik_dizini(aygit, olustur=False):
    kok = aygit.get("kok") or ""
    if not kok:
        return ""
    for ad in MUZIK_ADLARI:
        if os.path.isdir(os.path.join(kok, ad)):
            return os.path.join(kok, ad)
    yol = os.path.join(kok, "Music")
    if olustur:
        try:
            os.makedirs(yol, exist_ok=True)
        except OSError:
            return ""
    return yol


def muzik_istatistigi(aygit, sinir=30000):
    """Aygıttaki müzik: dosya sayısı, toplam boyut, yönettiğimiz dosya sayısı."""
    d = muzik_dizini(aygit)
    sayi = boyut = 0
    if d and os.path.isdir(d):
        for dizin, altlar, dosyalar in os.walk(d):
            altlar[:] = [a for a in altlar if not a.startswith(".")]
            for ad in dosyalar:
                if os.path.splitext(ad)[1].lower() in UZANTILAR:
                    sayi += 1
                    try:
                        boyut += os.path.getsize(os.path.join(dizin, ad))
                    except OSError:
                        pass
                    if sayi >= sinir:
                        break
    return {"sayi": sayi, "boyut": boyut, "yonetilen": len(kayit_oku(d).get("dosyalar", {})) if d else 0}


def cikar(aygit):
    if aygit["tur"] == "mtp":
        return calistir(["gio", "mount", "-u", aygit["uri"]], zaman=15)[0] == 0
    if aygit["tur"] == "usb":
        if aygit.get("kok") and calistir(["udisksctl", "unmount", "--no-user-interaction", "-b", aygit["aygit"]], zaman=20)[0] != 0:
            return False
        if aygit.get("ustAygit"):
            calistir(["udisksctl", "power-off", "--no-user-interaction", "-b", aygit["ustAygit"]], zaman=20)
        return True
    return False


def bagla(aygit):
    if aygit["tur"] == "usb" and not aygit.get("kok"):
        return calistir(["udisksctl", "mount", "--no-user-interaction", "-b", aygit["aygit"]], zaman=20)[0] == 0
    return False


# ── Aygıttaki kayıt ──────────────────────────────────────────────
def kayit_oku(muzik_d):
    try:
        with open(os.path.join(muzik_d, KAYIT), encoding="utf-8") as f:
            j = json.load(f)
            return j if isinstance(j, dict) else {}
    except (OSError, ValueError):
        return {}


def kayit_yaz(muzik_d, kayit):
    yol = os.path.join(muzik_d, KAYIT)
    with open(yol, "w", encoding="utf-8") as f:            # MTP'de rename güvenilir değil: doğrudan yazılır
        json.dump(kayit, f, ensure_ascii=False)


# ── Plan ─────────────────────────────────────────────────────────
_YASAK = re.compile(r'[<>:"/\\|?*\x00-\x1f]')


def temiz(ad, sinir=80):
    """FAT/exFAT ve MTP uyumlu dosya adı."""
    ad = _YASAK.sub("_", (ad or "").strip()).rstrip(". ")
    return (ad[:sinir].rstrip(". ") or "_")


def hedef_uzanti(s, donusum):
    uz = os.path.splitext(s["yol"])[1].lower()
    if not donusum or donusum not in DONUSUM:
        return uz, False
    d = DONUSUM[donusum]
    if uz in KAYIPSIZ or (s.get("bit_hizi") or 0) > d["kbps"] + 40 or uz in (".wma", ".ape", ".wv", ".mpc"):
        return d["uz"], True
    return uz, False


def hedef_yol(s, uz):
    sanatci = temiz(s.get("album_sanatci") or s.get("sanatci") or "Bilinmeyen Sanatçı")
    album = temiz(s.get("album") or "Bilinmeyen Albüm")
    on = (f"{s['disk']}-" if (s.get("disk") or 0) > 1 else "") + (f"{s['parca']:02d} " if s.get("parca") else "")
    return f"{sanatci}/{album}/{temiz(on + (s.get('baslik') or 'Adsız'), 120)}{uz}"


def plan_kur(sarkilar, aygit, secenek):
    """secenek: {sil: bool, donusum: "" | "aac256" | "aac128" | "mp3"}
    Dönüş: {ekle:[{id, kaynak, hedef, donustur, boyut}], sil:[göreli yol], gereken, kazanilan, bos, sigar, toplam}"""
    d = muzik_dizini(aygit)
    kayit = kayit_oku(d).get("dosyalar", {}) if d else {}
    donusum = secenek.get("donusum") or ""
    ekle, istenen, gereken = [], set(), 0
    for s in sarkilar:
        uz, donustur = hedef_uzanti(s, donusum)
        h = hedef_yol(s, uz)
        if h in istenen:
            continue
        istenen.add(h)
        mevcut = kayit.get(h)
        if mevcut and mevcut.get("ozet") == s.get("ozet") and os.path.exists(os.path.join(d, h)):
            continue
        boyut = int((s.get("sure") or 0) * DONUSUM[donusum]["kbps"] * 125) if donustur else int(s.get("boyut") or 0)
        ekle.append({"id": s["id"], "kaynak": s["yol"], "hedef": h, "donustur": donustur, "boyut": boyut, "ozet": s.get("ozet", ""),
                     "baslik": s.get("baslik", "")})
        gereken += boyut
    sil = sorted(h for h in kayit if h not in istenen) if secenek.get("sil") else []
    kazanilan = sum(int(kayit[h].get("boyut", 0)) for h in sil)
    bos = int(aygit.get("bos") or 0)
    return {"ekle": ekle, "sil": sil, "gereken": gereken, "kazanilan": kazanilan, "bos": bos,
            "sigar": gereken - kazanilan < bos - 50 * 1024 * 1024 or not bos, "toplam": len(istenen)}


# ── Eşitleyici ───────────────────────────────────────────────────
class Esitleyici:
    """plan_kur çıktısını uygular. ilerleme(yapilan, toplam, metin) arka iş parçacığından çağrılır."""

    def __init__(self, aygit, plan, secenek, listeler=(), ilerleme=None):
        self.aygit, self.plan, self.secenek, self.listeler = aygit, plan, secenek, listeler
        self.ilerleme = ilerleme or (lambda *a: None)
        self.iptal = threading.Event()
        self.hatalar = []

    def calis(self):
        d = muzik_dizini(self.aygit, olustur=True)
        if not d:
            return False, "Aygıtta Müzik klasörü oluşturulamadı."
        kayit = kayit_oku(d)
        dosyalar = kayit.setdefault("dosyalar", {})
        toplam = len(self.plan["ekle"]) + len(self.plan["sil"])
        yapilan = 0
        for h in self.plan["sil"]:
            if self.iptal.is_set():
                break
            self.ilerleme(yapilan, toplam, "Siliniyor: " + os.path.basename(h))
            try:
                os.remove(os.path.join(d, h))
            except FileNotFoundError:
                pass
            except OSError as e:
                self.hatalar.append(f"{h}: {e}")
                yapilan += 1
                continue
            dosyalar.pop(h, None)
            self._bos_klasorleri_sil(d, os.path.dirname(h))
            yapilan += 1
        son_kayit = time.time()
        for i, e in enumerate(self.plan["ekle"]):
            if self.iptal.is_set():
                break
            self.ilerleme(yapilan, toplam, ("Dönüştürülüyor: " if e["donustur"] else "Kopyalanıyor: ") + e["baslik"])
            hedef = os.path.join(d, e["hedef"])
            try:
                os.makedirs(os.path.dirname(hedef), exist_ok=True)
                kaynak = self._donustur(e["kaynak"]) if e["donustur"] else e["kaynak"]
                if kaynak is None:
                    raise OSError("dönüştürülemedi (ffmpeg)")
                try:
                    shutil.copyfile(kaynak, hedef)
                finally:
                    if kaynak != e["kaynak"]:
                        os.remove(kaynak)
                dosyalar[e["hedef"]] = {"ozet": e["ozet"], "boyut": os.path.getsize(hedef), "zaman": time.time()}
            except OSError as x:
                self.hatalar.append(f"{e['baslik']}: {x}")
                try:
                    os.remove(hedef)
                except OSError:
                    pass
            yapilan += 1
            if time.time() - son_kayit > 10:          # bağlantı koparsa kopyalananlar boşa gitmesin
                kayit_yaz(d, kayit)
                son_kayit = time.time()
        if self.listeler and not self.iptal.is_set():
            self._listeleri_yaz(d, dosyalar)
        kayit["surum"] = 1
        kayit["esitleme"] = time.time()
        try:
            kayit_yaz(d, kayit)
        except OSError as x:
            self.hatalar.append(str(x))
        self.ilerleme(toplam, toplam, "")
        if self.iptal.is_set():
            return False, "Eşzamanlama durduruldu."
        if self.hatalar:
            return False, f"{len(self.hatalar)} öğe aktarılamadı. İlki: {self.hatalar[0]}"
        return True, ""

    def _donustur(self, kaynak):
        if not shutil.which("ffmpeg"):
            return None
        bicim = DONUSUM[self.secenek["donusum"]]
        fd, gecici = tempfile.mkstemp(suffix=bicim["uz"], prefix="angora-muzik-")
        os.close(fd)
        komut = ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", kaynak, "-map", "0:a:0", "-map", "0:v?", "-c:v", "copy",
                 "-disposition:v", "attached_pic", "-map_metadata", "0"] + bicim["arg"] + [gecici]
        try:
            r = subprocess.run(komut, capture_output=True, timeout=600)
            if r.returncode != 0:          # kapak kopyalanamazsa (ör. PNG → mp4) kapaksız dene
                r = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", kaynak, "-map", "0:a:0", "-map_metadata", "0"]
                                   + bicim["arg"] + [gecici], capture_output=True, timeout=600)
            if r.returncode == 0:
                return gecici
        except (OSError, subprocess.TimeoutExpired):
            pass
        try:
            os.remove(gecici)
        except OSError:
            pass
        return None

    def _bos_klasorleri_sil(self, kok, goreli):
        while goreli:
            yol = os.path.join(kok, goreli)
            try:
                if os.listdir(yol):
                    return
                os.rmdir(yol)
            except OSError:
                return
            goreli = os.path.dirname(goreli)

    def _listeleri_yaz(self, d, dosyalar):
        """Çalma listeleri Music/Playlists/*.m3u8 olarak (Android oynatıcılar ve çoğu müzik çalar okur)."""
        ld = os.path.join(d, "Playlists")
        try:
            os.makedirs(ld, exist_ok=True)
        except OSError:
            return
        for l in self.listeler:
            satirlar = ["#EXTM3U"]
            for h in l["hedefler"]:
                if h in dosyalar:
                    satirlar.append("../" + h)
            try:
                with open(os.path.join(ld, temiz(l["ad"]) + ".m3u8"), "w", encoding="utf-8") as f:
                    f.write("\n".join(satirlar) + "\n")
            except OSError as x:
                self.hatalar.append(f"{l['ad']}: {x}")


# ── AngoraOS mobil: NitroDrop üzerinden müzik senkronu ───────────
class NitroMuzik:
    """Bir AngoraOS mobil eşiyle müzik senkronu. İstekler angora-drop'un Call() yöntemiyle gider; servis imzalar,
    sertifika pinini denetler ve yanıtı döndürür: Call(s es, s yontem, s yol, ay govde, s tur) → (i durum, ay govde)."""

    def __init__(self, aygit):
        self.aygit = aygit
        self.d = _drop()

    def eslesmis(self):
        return self.d is not None and bool(self.aygit.get("eslesmis"))

    def _istek(self, yontem, yol, govde=b"", tur="application/json", zaman=30):
        if self.d is None:
            raise OSError("NitroDrop servisi (angora-drop) çalışmıyor.")
        import dbus
        try:
            durum, veri = self.d.Call(self.aygit["esKimlik"], yontem, yol, dbus.ByteArray(govde), tur, timeout=zaman)
        except dbus.DBusException as e:
            raise OSError(e.get_dbus_message() or str(e))
        veri = bytes(veri)
        if int(durum) >= 400:
            raise OSError(f"Aygıt yanıtı {int(durum)}")
        return json.loads(veri.decode() or "{}") if veri else {}

    def manifest(self):
        return self._istek("GET", "/muzik/manifest")

    def parca_gonder(self, ozet, yol, meta, ilerleme=None):
        """Dosyayı 4 MiB parçalarla gönderir (kaldığı yerden devam). Bkz. docs/muzik-senkron.md §4."""
        boyut = os.path.getsize(yol)
        durum = self._istek("GET", f"/muzik/parca/{ozet}")
        bas = int(durum.get("alinan", 0))
        with open(yol, "rb") as f:
            f.seek(bas)
            while bas < boyut:
                blok = f.read(4 * 1024 * 1024)
                self._istek("PUT", f"/muzik/parca/{ozet}?bas={bas}&toplam={boyut}", blok, "application/octet-stream", zaman=120)
                bas += len(blok)
                if ilerleme:
                    ilerleme(bas, boyut)
        return self._istek("POST", f"/muzik/parca/{ozet}/bitir", json.dumps(meta, ensure_ascii=False).encode())

    def uygula(self, degisiklik):
        return self._istek("POST", "/muzik/uygula", json.dumps(degisiklik, ensure_ascii=False).encode())


def sayac_birlestir(yerel, uzak, taban):
    """İki yönlü çalma sayısı birleştirme (iTunes'un iPod sayaçları gibi, ama iki yönlü).
    yerel/uzak: {ozet: (calma, son_calma)}; taban: {ozet: (yerel_taban, uzak_taban)} son senkrondaki değerler.
    Dönüş: (yerel_ekle {ozet: n}, uzak_ekle {ozet: n}, yeni_taban, son_calma {ozet: t})"""
    yerel_ekle, uzak_ekle, yeni_taban, son = {}, {}, {}, {}
    for o in set(yerel) & set(uzak):
        yc, yt = yerel[o]
        uc, ut = uzak[o]
        if o not in taban:                       # ilk senkron: yalnız tabanı kur, sayıları toplama (çift sayımı önler)
            yeni_taban[o] = (yc, uc)
            son[o] = max(yt, ut)
            continue
        tb_y, tb_u = taban[o]
        dy, du = max(0, yc - tb_y), max(0, uc - tb_u)
        if du:
            yerel_ekle[o] = du
        if dy:
            uzak_ekle[o] = dy
        yeni_taban[o] = (yc + du, uc + dy)
        son[o] = max(yt, ut)
    return yerel_ekle, uzak_ekle, yeni_taban, son


def liste_birlestir(yerel, uzak, silinenler_y, silinenler_u):
    """Çalma listeleri: kimlik (uuid) üzerinden son değiştiren kazanır; silmeler mezar taşıyla yayılır.
    yerel/uzak: {kimlik: {ad, degisme, ozetler}}; silinenler_*: {kimlik: zaman}. Dönüş: (yerele_yaz, uzaga_yaz, sil_yerel, sil_uzak)"""
    yerele, uzaga, sil_y, sil_u = {}, {}, [], []
    for k in set(yerel) | set(uzak):
        y, u = yerel.get(k), uzak.get(k)
        if y and k in silinenler_u and silinenler_u[k] >= y["degisme"]:
            sil_y.append(k)
            continue
        if u and k in silinenler_y and silinenler_y[k] >= u["degisme"]:
            sil_u.append(k)
            continue
        if y and not u:
            uzaga[k] = y
        elif u and not y:
            yerele[k] = u
        elif y["degisme"] > u["degisme"] and (y["ad"] != u["ad"] or y["ozetler"] != u["ozetler"]):
            uzaga[k] = y
        elif u["degisme"] > y["degisme"] and (y["ad"] != u["ad"] or y["ozetler"] != u["ozetler"]):
            yerele[k] = u
    return yerele, uzaga, sil_y, sil_u


def manifest_kur(sarkilar, listeler, cihaz_kimligi, cihaz_adi=""):
    """Bu bilgisayarın manifesti (docs/muzik-senkron.md §3)."""
    return {"surum": 1, "cihaz": cihaz_kimligi, "ad": cihaz_adi or socket.gethostname(), "zaman": int(time.time()),
            "sarkilar": [{"ozet": s["ozet"], "boyut": s.get("boyut", 0), "baslik": s.get("baslik", ""), "sanatci": s.get("sanatci", ""),
                          "album": s.get("album", ""), "album_sanatci": s.get("album_sanatci", ""), "parca": s.get("parca", 0),
                          "disk": s.get("disk", 0), "yil": s.get("yil", 0), "tur": s.get("tur", ""), "sure": round(s.get("sure", 0), 2),
                          "calma": s.get("calma", 0), "son_calma": int(s.get("son_calma") or 0), "begeni": s.get("begeni", 0)}
                         for s in sarkilar if s.get("ozet")],
            "listeler": listeler}


def delta(yerel_manifest, uzak_manifest, secilen_ozetler):
    """Uzakta olmayan seçili şarkılar (gönderilecek) ve uzaktan kaldırılacaklar (bizim gönderdiğimiz ama artık seçili olmayan)."""
    uzak = {s["ozet"]: s for s in uzak_manifest.get("sarkilar", [])}
    gonder = [o for o in secilen_ozetler if o not in uzak]
    bizden = {s["ozet"] for s in uzak_manifest.get("sarkilar", []) if s.get("kaynak") == yerel_manifest.get("cihaz")}
    kaldir = sorted(bizden - set(secilen_ozetler))
    return gonder, kaldir
