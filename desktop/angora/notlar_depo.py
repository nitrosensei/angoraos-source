"""Notlar deposu (Qt'siz): klasörler, notlar, ekler, Son Silinenler.

  ~/.local/share/angora/notlar/klasorler.json          {kimlik: {ad, hesap, uzak, sira, olusturma}}
  ~/.local/share/angora/notlar/<klasör>/<uuid>.html     notun kendisi (Qt zengin metin HTML'i)
  ~/.local/share/angora/notlar/<klasör>/<uuid>.json     üst veri: baslik, onizleme, duz (arama), olusturma, degisme,
                                                         sabit, silinme, resim (ilk resim), kirli, uzak {…}
  ~/.local/share/angora/notlar/<klasör>/ekler/<uuid>/   notun resimleri

hesap "" = Bu Bilgisayarda; aksi hâlde pim_hesap kimliği (iCloud/Fastmail → IMAP, Nextcloud → Notlar API'si / WebDAV).
Silinen not klasöründe kalır, silinme zamanı yazılır; 30 gün sonra kalıcı silinir (Apple Notlar gibi)."""
import json
import os
import re
import shutil
import threading
import time
import uuid

KOK = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "notlar")
KLASORLER = os.path.join(KOK, "klasorler.json")
YEREL = "yerel"
SILINEN_GUN = 30
kilit = threading.RLock()


def _yaz(yol, metin, kip=0o600):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    g = yol + ".yeni"
    with open(g, "w", encoding="utf-8") as f:
        f.write(metin)
    os.chmod(g, kip)
    os.replace(g, yol)


def _oku_json(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return varsayilan


# ── Klasörler ───────────────────────────────────────────────────
def klasorler():
    with kilit:
        k = _oku_json(KLASORLER, {})
        if YEREL not in k:
            k[YEREL] = {"ad": "Notlar", "hesap": "", "uzak": "", "sira": 0, "olusturma": time.time()}
            klasorleri_yaz(k)
        return k


def klasorleri_yaz(k):
    with kilit:
        _yaz(KLASORLER, json.dumps(k, ensure_ascii=False, indent=1))


def klasor_ekle(ad, hesap="", uzak=""):
    with kilit:
        k = klasorler()
        kimlik = (hesap + "-" if hesap else "") + uuid.uuid4().hex[:10]
        k[kimlik] = {"ad": ad, "hesap": hesap, "uzak": uzak, "sira": len(k), "olusturma": time.time()}
        klasorleri_yaz(k)
        os.makedirs(os.path.join(KOK, kimlik), exist_ok=True)
        return kimlik


def klasor_bul(hesap, uzak):
    for kimlik, v in klasorler().items():
        if v.get("hesap") == hesap and v.get("uzak") == uzak:
            return kimlik
    return None


def klasor_sil_kalici(kimlik):
    with kilit:
        k = klasorler()
        k.pop(kimlik, None)
        klasorleri_yaz(k)
        shutil.rmtree(os.path.join(KOK, kimlik), ignore_errors=True)


# ── Notlar ──────────────────────────────────────────────────────
def _yollar(klasor, kimlik):
    d = os.path.join(KOK, klasor)
    return os.path.join(d, kimlik + ".html"), os.path.join(d, kimlik + ".json")


def ek_dizini(klasor, kimlik):
    return os.path.join(KOK, klasor, "ekler", kimlik)


def notlar(klasor=None):
    """[(klasör, kimlik, üst veri)] — silinenler dahil."""
    sonuc = []
    with kilit:
        for kl in ([klasor] if klasor else list(klasorler())):
            d = os.path.join(KOK, kl)
            try:
                adlar = os.listdir(d)
            except OSError:
                continue
            for a in adlar:
                if a.endswith(".json") and not a.startswith("."):
                    m = _oku_json(os.path.join(d, a), None)
                    if m:
                        sonuc.append((kl, a[:-5], m))
    return sonuc


def meta(klasor, kimlik):
    return _oku_json(_yollar(klasor, kimlik)[1], None)


def meta_yaz(klasor, kimlik, m):
    with kilit:
        _yaz(_yollar(klasor, kimlik)[1], json.dumps(m, ensure_ascii=False))


def icerik(klasor, kimlik):
    try:
        with open(_yollar(klasor, kimlik)[0], encoding="utf-8") as f:
            return f.read()
    except OSError:
        return ""


def kaydet(klasor, kimlik, html, ozet, kirli=True, degisme=None, ek_meta=None):
    """ozet: {baslik, onizleme, duz, resim}. Yeni notsa oluşturur."""
    with kilit:
        h, _ = _yollar(klasor, kimlik)
        m = meta(klasor, kimlik) or {"olusturma": time.time(), "sabit": False, "silinme": None, "uzak": {}}
        m.update(ozet)
        m["degisme"] = degisme or time.time()
        m["kirli"] = kirli
        if ek_meta:
            m.update(ek_meta)
        _yaz(h, html)
        meta_yaz(klasor, kimlik, m)
        return m


def yeni_kimlik():
    return str(uuid.uuid4()).upper()


def tasi(klasor, kimlik, hedef):
    """Notu başka klasöre taşır (ekleriyle). Uzak bağlantı kopar: hedefte yeni not olarak gönderilir."""
    with kilit:
        h, j = _yollar(klasor, kimlik)
        h2, j2 = _yollar(hedef, kimlik)
        os.makedirs(os.path.dirname(h2), exist_ok=True)
        html = icerik(klasor, kimlik)
        e1, e2 = ek_dizini(klasor, kimlik), ek_dizini(hedef, kimlik)
        if os.path.isdir(e1):
            shutil.rmtree(e2, ignore_errors=True)
            shutil.move(e1, e2)
            html = html.replace(_url(e1), _url(e2)).replace(e1, e2)
        m = meta(klasor, kimlik) or {}
        eski_uzak = m.get("uzak") or {}
        m["uzak"] = {}
        m["kirli"] = True
        if m.get("resim"):
            m["resim"] = m["resim"].replace(e1, e2)
        _yaz(h2, html)
        meta_yaz(hedef, kimlik, m)
        os.remove(h)
        os.remove(j)
        # Eski klasör bir hesaba bağlıysa sunucudaki kopya silinsin diye iz bırak
        if eski_uzak:
            iz = _oku_json(os.path.join(KOK, klasor, ".silinecek.json"), [])
            iz.append(eski_uzak)
            _yaz(os.path.join(KOK, klasor, ".silinecek.json"), json.dumps(iz))


def silinecekler(klasor, temizle=False):
    yol = os.path.join(KOK, klasor, ".silinecek.json")
    l = _oku_json(yol, [])
    if temizle:
        try:
            os.remove(yol)
        except OSError:
            pass
    return l


def sil_isaretle(klasor, kimlik, geri=False):
    with kilit:
        m = meta(klasor, kimlik)
        if m is None:
            return
        m["silinme"] = None if geri else time.time()
        m["kirli"] = True
        meta_yaz(klasor, kimlik, m)


def kalici_sil(klasor, kimlik):
    with kilit:
        for y in _yollar(klasor, kimlik):
            try:
                os.remove(y)
            except OSError:
                pass
        shutil.rmtree(ek_dizini(klasor, kimlik), ignore_errors=True)


def eskileri_temizle():
    """30 günü geçen silinenler (uzak kopyası olmayanlar ya da sunucudan zaten silinmiş olanlar)."""
    sinir = time.time() - SILINEN_GUN * 86400
    for kl, k, m in notlar():
        if m.get("silinme") and m["silinme"] < sinir and not m.get("uzak"):
            kalici_sil(kl, k)


def _url(yol):
    return "file://" + yol.replace("\\", "/")


def guvenli_ad(ad):
    ad = re.sub(r'[\\/:*?"<>|\x00-\x1f]', "-", (ad or "").strip()).strip(". ")
    return ad[:80] or "Not"


def cakisan_kopya(klasor, kimlik, coz_ozet):
    """Eşitleme çakışmasında yerel sürümü ekleriyle ayrı bir not olarak saklar; başlığına "(çakışan kopya)" eklenir."""
    with kilit:
        yeni = yeni_kimlik()
        html = icerik(klasor, kimlik)
        e1, e2 = ek_dizini(klasor, kimlik), ek_dizini(klasor, yeni)
        if os.path.isdir(e1):
            shutil.copytree(e1, e2)
            html = html.replace(_url(e1), _url(e2)).replace(e1, e2)
        bas = max(0, html.find("<body"))
        m = re.search(r"</(p|h[1-6]|div|li)>", html[bas:])
        if m:
            i = bas + m.start()
            html = html[:i] + " (çakışan kopya)" + html[i:]
        else:
            html = "<p>Çakışan kopya</p>" + html
        m0 = meta(klasor, kimlik) or {}
        kaydet(klasor, yeni, html, coz_ozet(html), kirli=True, ek_meta={"sabit": bool(m0.get("sabit")), "silinme": None, "uzak": {}})
        return yeni
