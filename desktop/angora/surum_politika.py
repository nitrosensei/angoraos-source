"""AngoraOS sürüm politikası (istemci): bu bilgisayar hangi sürüm akışında, yeni sürüm var mı, destek ne zaman bitiyor?

Kaynaklar:
  /etc/apt/sources.list.d/angora.sources   hangi akıştan güncelleme alındığı (Suites: markN | kararli | deneme)
  /usr/share/angora/surum                  angora-surum paketinin yazdığı kimlik (SURUM, MARK, KOD, DEBIAN)
  /etc/os-release                          kimlik yoksa yedek (VERSION_ID, VERSION_CODENAME, DEBIAN_CODENAME)
  https://angora.org.tr/depo/surumler.json sürüm listesi (imzalı: surumler.json.asc, depo anahtarıyla)

Yalnız standart kitaplık kullanır (kök hizmeti angora-guncelleme de, Ayarlar da içe aktarır). Politika ve dosya
biçimi: docs/surum-politikasi.md.
"""
import datetime
import json
import os
import re
import shutil
import subprocess
import tempfile
import urllib.request

DEPO_URL = "https://angora.org.tr/depo"
SURUMLER_URL = DEPO_URL + "/surumler.json"
ANAHTAR = "/usr/share/keyrings/angora-archive-keyring.gpg"
KAYNAK = "/etc/apt/sources.list.d/angora.sources"
KIMLIK = "/usr/share/angora/surum"
EOL_UYARI_GUN = 30          # destek bitmeden bu kadar gün önce uyarı başlar
BICIM = 1                   # surumler.json biçim numarası (bilinmeyen büyük biçim reddedilir)


# ── Okuma ───────────────────────────────────────────────────────
def _anahtar_deger(yol):
    d = {}
    try:
        with open(yol, encoding="utf-8") as f:
            for s in f:
                k, esit, v = s.strip().partition("=")
                if esit and k and not k.startswith("#"):
                    d[k.strip()] = v.strip().strip('"')
    except OSError:
        pass
    return d


def surum_anahtari(ad):
    """"0.10" > "0.9": sürüm adını sayı dizisine çevirir. Okunamayan parça 0 sayılır."""
    return tuple(int(p) if p.isdigit() else 0 for p in re.split(r"[.\-+~]", str(ad or "0")))


def kanal_oku(yol=KAYNAK):
    """angora.sources'taki ilk Suites değeri ("mark6", "kararli", "deneme") ya da ""."""
    try:
        with open(yol, encoding="utf-8") as f:
            m = re.search(r"^Suites:\s*(\S+)", f.read(), re.M)
        return m.group(1) if m else ""
    except OSError:
        return ""


def sistem_kimligi(kimlik=KIMLIK, os_release=("/etc/os-release", "/usr/lib/os-release")):
    """{surum: "0.6", mark: 6, kod: "mark6", debian: "trixie"} — angora-surum paketi, yoksa os-release."""
    k = _anahtar_deger(kimlik)
    if k.get("SURUM"):
        mark = int(k["MARK"]) if k.get("MARK", "").isdigit() else 0
        return {"surum": k["SURUM"], "mark": mark, "kod": k.get("KOD") or ("mark%d" % mark if mark else ""),
                "debian": k.get("DEBIAN", "")}
    for yol in os_release:
        o = _anahtar_deger(yol)
        if o:
            kod = o.get("VERSION_CODENAME", "")
            m = re.fullmatch(r"mark(\d+)", kod)
            return {"surum": o.get("VERSION_ID", ""), "mark": int(m.group(1)) if m else 0,
                    "kod": kod if m else "", "debian": o.get("DEBIAN_CODENAME", "")}
    return {"surum": "", "mark": 0, "kod": "", "debian": ""}


# ── surumler.json ───────────────────────────────────────────────
def dogrula_liste(v):
    """Biçim denetimi; bozuk ya da tanınmayan biçimde ValueError."""
    if not isinstance(v, dict) or not isinstance(v.get("surumler"), list):
        raise ValueError("surumler listesi yok")
    if int(v.get("bicim", 0)) > BICIM:
        raise ValueError("bilinmeyen biçim %r" % v.get("bicim"))
    for s in v["surumler"]:
        if not isinstance(s, dict) or not s.get("ad") or not s.get("kod"):
            raise ValueError("eksik sürüm kaydı: %r" % (s,))
        if s.get("durum") not in ("destekleniyor", "eol"):
            raise ValueError("bilinmeyen durum: %r" % s.get("durum"))
        for alan in ("eol_tarihi", "yayin_tarihi"):
            if s.get(alan):
                datetime.date.fromisoformat(s[alan])
    return v


def imza_dogrula(veri_yol, imza_yol, anahtar=ANAHTAR):
    """Ayrık imzayı depo anahtarıyla doğrular (Debian 13: sqv; yoksa gpgv). Doğrulanamazsa False."""
    for komut in (["sqv", "--keyring", anahtar, "--signature-file", imza_yol, veri_yol],
                  ["gpgv", "--keyring", anahtar, imza_yol, veri_yol]):
        if not shutil.which(komut[0]):
            continue
        try:
            r = subprocess.run(komut, capture_output=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired):
            continue
        return r.returncode == 0
    return False


def liste_indir(url=SURUMLER_URL, anahtar=ANAHTAR, zaman=30):
    """surumler.json + .asc indirir, imzayı doğrular; doğru değilse ValueError, ağ yoksa OSError."""
    with tempfile.TemporaryDirectory() as t:
        yollar = []
        for u, ad in ((url, "surumler.json"), (url + ".asc", "surumler.json.asc")):
            istek = urllib.request.Request(u, headers={"User-Agent": "AngoraOS-Guncelleme", "Cache-Control": "no-cache"})
            with urllib.request.urlopen(istek, timeout=zaman) as y:
                veri = y.read(1 << 20)
            p = os.path.join(t, ad)
            with open(p, "wb") as f:
                f.write(veri)
            yollar.append(p)
        if not imza_dogrula(yollar[0], yollar[1], anahtar):
            raise ValueError("imza doğrulanamadı")
        with open(yollar[0], encoding="utf-8") as f:
            return dogrula_liste(json.load(f))


def daha_yeni_mi(yeni, eski):
    """İmzalı ama eski bir listeyle (geri sarma) uyarıların gizlenmesin: olusturma zamanı geriye gidemez."""
    return str((yeni or {}).get("olusturma", "")) >= str((eski or {}).get("olusturma", ""))


# ── Karar ───────────────────────────────────────────────────────
def _bul(liste, **kosul):
    for s in liste.get("surumler", []):
        if all(s.get(k) == v for k, v in kosul.items()):
            return s
    return None


def _bitti_mi(s, bugun):
    return s.get("durum") == "eol" or (bool(s.get("eol_tarihi")) and
                                       datetime.date.fromisoformat(s["eol_tarihi"]) <= bugun)


def _hedef(liste, s, bugun):
    """Yükseltme hedefi: yukseltme_hedefi zinciri, desteği süren ilk sürümde durur (en çok 10 adım)."""
    h, gorulen = s, set()
    for _ in range(10):
        ad = h.get("yukseltme_hedefi")
        if not ad or ad in gorulen:
            return None
        gorulen.add(ad)
        h = _bul(liste, ad=ad)
        if not h:
            return None
        if not _bitti_mi(h, bugun):
            return h
    return None


def _en_yeni_desteklenen(liste, bugun):
    l = [s for s in liste.get("surumler", []) if not _bitti_mi(s, bugun)]
    return max(l, key=lambda s: surum_anahtari(s["ad"])) if l else None


def _ozet(s):
    if not s:
        return None
    return {"ad": s["ad"], "mark": s.get("mark", 0), "kod": s["kod"], "debian": s.get("debian", ""),
            "notlar": s.get("notlar", ""), "eol_tarihi": s.get("eol_tarihi") or "",
            "ara_adim": bool(s.get("ara_adim"))}


def karar(liste, kanal, kimlik, bugun=None):
    """Ne gösterilecek?
    durum: guncel | yukseltme | eol-yakin | eol | deneme | bilinmiyor
      guncel      en yeni sürümdesiniz, destek sürüyor
      yukseltme   yeni sürüm var (isteğe bağlı); bu sürümün desteği de sürüyor
      eol-yakin   destek EOL_UYARI_GUN gün içinde bitiyor (yükseltme önerilir)
      eol         destek bitti: güvenlik güncellemesi gelmiyor (yükseltme gerekir)
      deneme      deneme kanalı: her zaman en yeni paketler, sürüm önerisi yok
      bilinmiyor  liste yok ya da bu sürüm listede değil ve daha yenisi de yok
    """
    bugun = bugun or datetime.date.today()
    sonuc = {"durum": "bilinmiyor", "kanal": kanal, "mevcut": None, "hedef": None, "eol_tarihi": "",
             "kalan_gun": None, "kimlik": kimlik}
    if kanal == "deneme":
        sonuc["durum"] = "deneme"
        return sonuc
    if not liste:
        return sonuc
    # Hangi akıştayız: kanal (markN) asıl ölçüdür; "kararli" eski kurulumların takma adı (kararli_takma_ad sürümü)
    s = None
    if re.fullmatch(r"mark\d+", kanal or ""):
        s = _bul(liste, kod=kanal)
    elif kanal == "kararli" and liste.get("kararli_takma_ad"):
        s = _bul(liste, ad=liste["kararli_takma_ad"])
    if not s and kimlik.get("kod"):
        s = _bul(liste, kod=kimlik["kod"])
    if not s:
        # Listede olmayan (ör. yayımlanmamış deneme ISO'su) sürüm: daha yeni yayımlanmış sürüm varsa onu öner
        en = _en_yeni_desteklenen(liste, bugun)
        if en and surum_anahtari(en["ad"]) > surum_anahtari(kimlik.get("surum")):
            sonuc.update(durum="yukseltme", hedef=_ozet(en))
        return sonuc
    sonuc["mevcut"] = _ozet(s)
    hedef = _hedef(liste, s, bugun)
    sonuc["hedef"] = _ozet(hedef)
    if s.get("eol_tarihi"):
        bitis = datetime.date.fromisoformat(s["eol_tarihi"])
        sonuc["eol_tarihi"] = s["eol_tarihi"]
        sonuc["kalan_gun"] = (bitis - bugun).days
    if _bitti_mi(s, bugun):
        sonuc["durum"] = "eol"
    elif sonuc["kalan_gun"] is not None and sonuc["kalan_gun"] <= EOL_UYARI_GUN:
        sonuc["durum"] = "eol-yakin"
    elif hedef:
        sonuc["durum"] = "yukseltme"
    else:
        sonuc["durum"] = "guncel"
    return sonuc


def tarih_yazi(iso):
    """"2027-02-15" → "15 Şubat 2027"."""
    aylar = ("Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim",
             "Kasım", "Aralık")
    try:
        t = datetime.date.fromisoformat(iso)
    except (TypeError, ValueError):
        return ""
    return "%d %s %d" % (t.day, aylar[t.month - 1], t.year)


def surum_adi(s):
    """{"ad": "0.8", "mark": 8} → "AngoraOS 0.8 (Mark8)"."""
    if not s:
        return "AngoraOS"
    return "AngoraOS %s%s" % (s.get("ad") or s.get("surum", ""), " (Mark%d)" % s["mark"] if s.get("mark") else "")
