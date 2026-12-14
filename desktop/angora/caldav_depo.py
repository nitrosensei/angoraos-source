"""Takvim ve Hatırlatıcılar'ın ortak deposu: yerel .ics dosyaları + CalDAV (RFC 4791) eşitlemesi.

  ~/.local/share/angora/takvim/takvimler.json     takvim/liste bilgileri ve eşitleme durumu (sır yok)
  ~/.local/share/angora/takvim/<kimlik>/<ad>.ics   her etkinlik / anımsatıcı ayrı dosya (CalDAV nesnesiyle bire bir)

Bir "takvim" ya VEVENT (Takvim uygulaması) ya VTODO (Hatırlatıcılar) taşır; CalDAV koleksiyonu ikisini de
destekliyorsa iki uygulamada da görünür. Yerel değişiklik 'kirli' işaretlenir, eşitlemede If-Match ile yazılır;
çakışmada sunucudaki sürüm kazanır (başka aygıttaki değişiklik kaybolmaz). İki uygulama ayrı süreçtir:
dosyaya yazmadan önce yeniden okunur, yazım atomiktir; uygulamalar dosyayı izler."""
import datetime as dt
import hashlib
import json
import os
import threading
import time
import uuid

import icalendar

KOK = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "takvim")
META = os.path.join(KOK, "takvimler.json")
URETICI = "-//AngoraOS//Takvim 1.0//TR"
RENKLER = ["#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#0A84FF", "#BF5AF2", "#A2845E", "#64D2FF", "#FF375F"]
_kilit = threading.RLock()


# ── Saat dilimi ──────────────────────────────────────────────────
def yerel_dilim():
    try:
        import tzlocal
        return tzlocal.get_localzone()
    except Exception:
        try:
            yol = os.path.realpath("/etc/localtime")
            from zoneinfo import ZoneInfo
            return ZoneInfo(yol.split("zoneinfo/", 1)[1])
        except Exception:
            return dt.timezone.utc


def dilim_adi(z):
    return getattr(z, "key", None) or str(z)


def _gecisler(z, yil):
    """Yıl içindeki UTC ofset değişimleri: [(yerel_an, eski_ofset, yeni_ofset)]"""
    sonuc = []
    a = dt.datetime(yil, 1, 1, tzinfo=dt.timezone.utc)
    onceki = a.astimezone(z).utcoffset()
    for s in range(1, 366 * 24 + 1):
        b = a + dt.timedelta(hours=s)
        of = b.astimezone(z).utcoffset()
        if of != onceki:
            sonuc.append(((b + onceki).replace(tzinfo=None), onceki, of))   # eski saatle yerel geçiş anı
            onceki = of
    return sonuc


def _ofset(t):
    dk = int(t.total_seconds() // 60)
    isaret = "+" if dk >= 0 else "-"
    dk = abs(dk)
    return f"{isaret}{dk // 60:02d}{dk % 60:02d}"


def vtimezone(z):
    """Sistem saat dilimi için VTIMEZONE (RFC 5545 bunu ister; iCloud ve Google da bekler)."""
    ad = dilim_adi(z)
    yil = dt.date.today().year
    gecis = _gecisler(z, yil)
    tz = icalendar.Timezone()
    tz.add("tzid", ad)
    if not gecis:
        of = dt.datetime.now(z).utcoffset() or dt.timedelta(0)
        s = icalendar.TimezoneStandard()
        s.add("dtstart", dt.datetime(1970, 1, 1))
        s.add("tzoffsetfrom", of)
        s.add("tzoffsetto", of)
        s.add("tzname", dt.datetime.now(z).tzname() or ad)
        tz.add_component(s)
        return tz
    for an, eski, yeni in gecis[:2]:
        bilesen = icalendar.TimezoneDaylight() if yeni > eski else icalendar.TimezoneStandard()
        bilesen.add("dtstart", dt.datetime(1970, an.month, an.day, an.hour, an.minute))
        bilesen.add("tzoffsetfrom", eski)
        bilesen.add("tzoffsetto", yeni)
        # Kural: ayın son ya da n. haftanın aynı günü (Avrupa/ABD kuralları böyle)
        gun = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"][an.weekday()]
        sonraki_ay = (an.replace(day=28) + dt.timedelta(days=4)).replace(day=1)
        son_mu = (sonraki_ay - an.replace(hour=0, minute=0)).days <= 7
        sira = -1 if son_mu else (an.day - 1) // 7 + 1
        bilesen.add("rrule", {"freq": "yearly", "bymonth": an.month, "byday": f"{sira}{gun}"})
        try:
            bilesen.add("tzname", (dt.datetime(yil, an.month, an.day, 12, tzinfo=dt.timezone.utc).astimezone(z)).tzname())
        except Exception:
            pass
        tz.add_component(bilesen)
    return tz


# ── Meta ─────────────────────────────────────────────────────────
def _oku():
    try:
        with open(META, encoding="utf-8") as f:
            return json.load(f).get("takvimler", {})
    except (OSError, ValueError):
        return {}


def _yaz(t):
    os.makedirs(KOK, exist_ok=True)
    g = META + f".{os.getpid()}.yeni"
    with open(g, "w", encoding="utf-8") as f:
        json.dump({"surum": 1, "takvimler": t}, f, ensure_ascii=False, indent=1)
    os.replace(g, META)


def guncelle(fn):
    """Meta'yı kilit altında oku → fn(takvimler) → yaz. fn'in dönüşü döner."""
    with _kilit:
        t = _oku()
        r = fn(t)
        _yaz(t)
        return r


def takvimler(bilesen=None):
    t = _oku()
    l = [v for v in t.values() if bilesen is None or bilesen in v.get("bilesenler", [])]
    l.sort(key=lambda v: (v.get("hesap") != "", v.get("hesapAd", ""), v.get("sira", 0), v.get("ad", "").lower()))
    return l


def takvim(kimlik):
    return _oku().get(kimlik)


def dizin(kimlik):
    return os.path.join(KOK, kimlik)


def yerel_ekle(ad, bilesen, renk=None):
    kimlik = "yerel-" + uuid.uuid4().hex[:8]

    def fn(t):
        sira = len([v for v in t.values() if bilesen in v.get("bilesenler", [])])
        t[kimlik] = {"kimlik": kimlik, "ad": ad, "renk": renk or RENKLER[sira % len(RENKLER)], "hesap": "", "hesapAd": "",
                     "url": "", "bilesenler": [bilesen], "salt_okunur": False, "gorunur": True, "nesneler": {}, "sira": sira}
    guncelle(fn)
    os.makedirs(dizin(kimlik), exist_ok=True)
    return kimlik


def varsayilan_yerel(bilesen, ad):
    """Bu bilgisayardaki ilk takvim/liste yoksa boş bir tane açar (kullanıcı hesap eklemeden de kullanabilsin)."""
    for v in takvimler(bilesen):
        if not v.get("hesap"):
            return v["kimlik"]
    return yerel_ekle(ad, bilesen)


def takvim_sil(kimlik):
    """Yalnız yerel takvim silinir (hesaptakiler hesabın kendi uygulamasından silinir)."""
    def fn(t):
        v = t.get(kimlik)
        if v and not v.get("hesap"):
            t.pop(kimlik, None)
            return True
        return False
    if guncelle(fn):
        import shutil
        shutil.rmtree(dizin(kimlik), ignore_errors=True)


def takvim_ayarla(kimlik, **alan):
    def fn(t):
        if kimlik in t:
            t[kimlik].update(alan)
    guncelle(fn)


# ── Nesneler ─────────────────────────────────────────────────────
_onbellek = {}      # yol → (mtime, Calendar)


def oku_nesne(yol):
    try:
        m = os.stat(yol).st_mtime_ns
    except OSError:
        return None
    c = _onbellek.get(yol)
    if c and c[0] == m:
        return c[1]
    try:
        with open(yol, "rb") as f:
            cal = icalendar.Calendar.from_ical(f.read())
    except (OSError, ValueError):
        return None
    _onbellek[yol] = (m, cal)
    return cal


def nesneler(kimlik):
    """[(dosya, Calendar)] — silinmek üzere işaretlenenler hariç."""
    v = takvim(kimlik) or {}
    silinen = {d for d, n in (v.get("nesneler") or {}).items() if n.get("silindi")}
    d = dizin(kimlik)
    sonuc = []
    try:
        adlar = sorted(os.listdir(d))
    except OSError:
        return []
    for ad in adlar:
        if not ad.endswith(".ics") or ad in silinen:
            continue
        cal = oku_nesne(os.path.join(d, ad))
        if cal is not None:
            sonuc.append((ad, cal))
    return sonuc


def _atomik(yol, veri):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    g = yol + f".{os.getpid()}.yeni"
    with open(g, "wb") as f:
        f.write(veri)
    os.replace(g, yol)


def yeni_takvim_nesnesi():
    c = icalendar.Calendar()
    c.add("prodid", URETICI)
    c.add("version", "2.0")
    return c


def kaydet(kimlik, cal, dosya=None):
    """Nesneyi yazar; hesaptaki takvimse eşitleme için kirli işaretler. Dosya adını döner."""
    if not dosya:
        uid = None
        for b in cal.walk():
            if b.name in ("VEVENT", "VTODO") and b.get("uid"):
                uid = str(b.get("uid"))
                break
        dosya = _guvenli(uid or uuid.uuid4().hex) + ".ics"
    _atomik(os.path.join(dizin(kimlik), dosya), cal.to_ical())

    def fn(t):
        v = t.get(kimlik)
        if v is not None and v.get("hesap"):
            n = v.setdefault("nesneler", {}).setdefault(dosya, {"href": "", "etag": ""})
            n["kirli"] = True
            n.pop("silindi", None)
    guncelle(fn)
    return dosya


def sil(kimlik, dosya):
    v = takvim(kimlik) or {}
    yol = os.path.join(dizin(kimlik), dosya)
    if v.get("hesap") and (v.get("nesneler") or {}).get(dosya, {}).get("href"):
        def fn(t):
            t[kimlik]["nesneler"][dosya]["silindi"] = True
        guncelle(fn)          # sunucudan silinene kadar dosya durur, arayüz göstermez
    else:
        try:
            os.remove(yol)
        except OSError:
            pass

        def fn(t):
            if kimlik in t:
                (t[kimlik].get("nesneler") or {}).pop(dosya, None)
        guncelle(fn)


def tasi(kaynak, dosya, hedef):
    cal = oku_nesne(os.path.join(dizin(kaynak), dosya))
    if cal is None:
        return None
    yeni = kaydet(hedef, cal, dosya)
    sil(kaynak, dosya)
    return yeni


def _guvenli(ad):
    ad = "".join(c if c.isalnum() or c in "-_.@" else "-" for c in ad)[:120]
    return ad or uuid.uuid4().hex


def ics_bol(veri):
    """Bir .ics dosyasındaki her etkinliği/anımsatıcıyı (UID'ye göre, tekrar istisnalarıyla) ayrı takvim nesnesine böler."""
    cal = icalendar.Calendar.from_ical(veri)
    dilimler = [b for b in cal.walk("VTIMEZONE")]
    gruplar = {}
    for b in cal.subcomponents:
        if b.name in ("VEVENT", "VTODO", "VJOURNAL"):
            uid = str(b.get("uid") or uuid.uuid4().hex)
            if not b.get("uid"):
                b.add("uid", uid)
            gruplar.setdefault(uid, []).append(b)
    sonuc = []
    for uid, bilesenler in gruplar.items():
        c = yeni_takvim_nesnesi()
        kullanilan = set()
        for b in bilesenler:
            for alan in ("dtstart", "dtend", "due"):
                p = b.get(alan)
                if p is not None and getattr(p, "params", None) and p.params.get("TZID"):
                    kullanilan.add(str(p.params["TZID"]))
        for z in dilimler:
            if str(z.get("tzid")) in kullanilan:
                c.add_component(z)
        for b in bilesenler:
            c.add_component(b)
        sonuc.append((uid, bilesenler[0].name, c))
    return sonuc


# ── CalDAV eşitleme ──────────────────────────────────────────────
def _hesap_kimligi(h, url):
    return h["kimlik"] + "-" + hashlib.sha1(url.encode()).hexdigest()[:8]


def esitle(ilerleme=None):
    """Hesaplardaki bütün takvim ve anımsatıcı listelerini eşitler. Engelleyicidir (arka planda çağır).
    Dönüş: {"hata": [ileti…], "degisti": bool}"""
    from . import dav, pim_hesap
    hatalar, degisti = [], False
    hesaplar = {h["kimlik"]: h for h in pim_hesap.oku() if h.get("caldav")}
    istenen = {}
    for h in hesaplar.values():
        hz = h.get("hizmetler") or {}
        bil = (["VEVENT"] if hz.get("takvim") else []) + (["VTODO"] if hz.get("hatirlatici") else [])
        if bil:
            istenen[h["kimlik"]] = bil
    # Kaldırılmış hesapların ya da kapatılmış hizmetlerin yerel kopyalarını sil
    import shutil

    def temizle(t):
        sil_ = [k for k, v in t.items() if v.get("hesap") and (v["hesap"] not in istenen or
                                                                not set(v.get("bilesenler", [])) & set(istenen[v["hesap"]]))]
        for k in sil_:
            t.pop(k, None)
        return sil_
    for k in guncelle(temizle):
        shutil.rmtree(dizin(k), ignore_errors=True)
        degisti = True

    for hk, bilesenler in istenen.items():
        h = hesaplar[hk]
        ad = h.get("kullanici", "")
        try:
            o = pim_hesap.dav_oturumu(h)
            kols = dav.koleksiyonlar(h["caldav"], "caldav", o)
        except Exception as e:
            hatalar.append(f"{ad}: {e}")
            continue
        s_ad = (pim_hesap._saglayici(h.get("saglayici")) or {}).get("ad", "")
        gorulen = set()
        for i, kol in enumerate(kols):
            if not set(kol["bilesenler"]) & set(bilesenler):
                continue
            k = _hesap_kimligi(h, kol["url"])
            gorulen.add(k)

            def kur(t, k=k, kol=kol, i=i):
                v = t.setdefault(k, {"kimlik": k, "gorunur": True, "nesneler": {}, "token": "", "ctag": ""})
                renk = kol["renk"] or v.get("renk") or RENKLER[i % len(RENKLER)]
                v.update({"ad": kol["ad"] or v.get("ad") or "Takvim", "renk": renk, "hesap": hk, "hesapAd": f"{s_ad} — {ad}" if s_ad else ad,
                          "url": kol["url"], "bilesenler": [b for b in kol["bilesenler"] if b in ("VEVENT", "VTODO")],
                          "salt_okunur": kol["salt_okunur"], "sira": i})
                return dict(v)
            v = guncelle(kur)
            os.makedirs(dizin(k), exist_ok=True)
            try:
                if _koleksiyon_esitle(k, v, kol, o):
                    degisti = True
            except Exception as e:
                hatalar.append(f"{v['ad']}: {e}")
            if ilerleme:
                ilerleme()

        def kaybolan(t, hk=hk, gorulen=gorulen):
            l = [k for k, v in t.items() if v.get("hesap") == hk and k not in gorulen]
            for k in l:
                t.pop(k, None)
            return l
        for k in guncelle(kaybolan):
            shutil.rmtree(dizin(k), ignore_errors=True)
            degisti = True
    return {"hata": hatalar, "degisti": degisti}


def _koleksiyon_esitle(k, v, kol, o):
    from . import dav
    import urllib.parse
    degisti = False
    url = kol["url"] if kol["url"].endswith("/") else kol["url"] + "/"
    d = dizin(k)
    # 1) Yerel değişiklikleri gönder
    for dosya, n in list((v.get("nesneler") or {}).items()):
        if not (n.get("kirli") or n.get("silindi")):
            continue
        hedef = urllib.parse.urljoin(url, urllib.parse.quote(n["href"].rsplit("/", 1)[-1] if n.get("href") else dosya))
        try:
            if n.get("silindi"):
                dav.sil(hedef, o, n.get("etag") or None)
                try:
                    os.remove(os.path.join(d, dosya))
                except OSError:
                    pass

                def fn(t, dosya=dosya):
                    t[k]["nesneler"].pop(dosya, None)
                guncelle(fn)
            else:
                with open(os.path.join(d, dosya), "rb") as f:
                    veri = f.read()
                etag = dav.koy(hedef, veri, "text/calendar", o, etag=n.get("etag") or None, yeni=not n.get("href"))
                href = urllib.parse.unquote(urllib.parse.urlsplit(hedef).path)

                def fn(t, dosya=dosya, etag=etag, href=href):
                    t[k]["nesneler"][dosya] = {"href": href, "etag": etag}
                guncelle(fn)
            degisti = True
        except dav.DavHata as e:
            if e.kod == 412:        # başka aygıtta değişmiş: sunucudaki kazanır, aşağıda yeniden çekilir
                def fn(t, dosya=dosya):
                    t[k]["nesneler"][dosya] = {"href": t[k]["nesneler"][dosya].get("href", ""), "etag": ""}
                guncelle(fn)
            elif e.kod == 403 and v.get("salt_okunur"):
                def fn(t, dosya=dosya):
                    t[k]["nesneler"][dosya].pop("kirli", None)
                guncelle(fn)
            else:
                raise
    # 2) Sunucudaki değişiklikleri al
    v = takvim(k)
    yerel = {n["href"]: (dosya, n.get("etag", "")) for dosya, n in (v.get("nesneler") or {}).items() if n.get("href")}
    sonuc = None
    if v.get("token"):
        try:
            sonuc = dav.degisenler(kol["url"], v["token"], o)
        except dav.DavHata:
            sonuc = None
    if sonuc is not None:
        degisen, silinen, token = sonuc
    else:
        if kol.get("ctag") and kol["ctag"] == v.get("ctag") and v.get("tam"):
            return degisti
        sunucu = dav.etiketler(kol["url"], o)
        degisen = {h: e for h, e in sunucu.items() if yerel.get(h, ("", None))[1] != e}
        silinen = [h for h in yerel if h not in sunucu]
        token = kol.get("token", "")
    # Sunucunun yolu ile bizim yolumuz aynı biçimde karşılaştırılsın
    getir = [h for h in degisen if not h.endswith("/") and yerel.get(h, ("", None))[1] != degisen[h]]
    gelen = dav.coklu_al(kol["url"], getir, "caldav", o) if getir else {}
    for href, (etag, veri) in gelen.items():
        dosya = yerel.get(href, (None,))[0] or _guvenli(urllib.parse.unquote(href.rstrip("/").rsplit("/", 1)[-1]).rsplit(".ics", 1)[0]) + ".ics"
        kirli = ((takvim(k) or {}).get("nesneler") or {}).get(dosya, {}).get("kirli")
        if kirli:
            continue
        try:
            icalendar.Calendar.from_ical(veri)
        except ValueError:
            continue
        _atomik(os.path.join(d, dosya), veri.encode("utf-8") if isinstance(veri, str) else veri)

        def fn(t, dosya=dosya, href=href, etag=etag):
            t[k]["nesneler"][dosya] = {"href": href, "etag": etag}
        guncelle(fn)
        degisti = True
    for href in silinen:
        if href in yerel:
            dosya = yerel[href][0]
            try:
                os.remove(os.path.join(d, dosya))
            except OSError:
                pass

            def fn(t, dosya=dosya):
                t[k]["nesneler"].pop(dosya, None)
            guncelle(fn)
            degisti = True

    def son(t):
        t[k]["token"] = token or ""
        t[k]["ctag"] = kol.get("ctag", "")
        t[k]["tam"] = True
    guncelle(son)
    return degisti


# ── Ortak yardımcılar ────────────────────────────────────────────
def ms(an):
    """date/datetime → ms (yerel saatle; tarih → yerel gece yarısı)."""
    if isinstance(an, dt.datetime):
        if an.tzinfo is None:
            an = an.replace(tzinfo=yerel_dilim())
        return int(an.timestamp() * 1000)
    if isinstance(an, dt.date):
        return int(dt.datetime(an.year, an.month, an.day, tzinfo=yerel_dilim()).timestamp() * 1000)
    return 0


def andan(ms_):
    return dt.datetime.fromtimestamp(ms_ / 1000, yerel_dilim())


def bildir(baslik, govde, uygulama, simge):
    """org.freedesktop.Notifications ile bildirim (Angora bildirim servisi ya da başka bir sunucu). Arka planda gönderir."""
    def gonder():
        try:
            import dbus
            n = dbus.Interface(dbus.SessionBus().get_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications"),
                               "org.freedesktop.Notifications")
            n.Notify(uygulama, dbus.UInt32(0), simge, baslik, govde, dbus.Array([], signature="s"),
                     dbus.Dictionary({"desktop-entry": simge}, signature="sv"), dbus.Int32(-1))
        except Exception as e:
            print("angora: bildirim gönderilemedi:", e)
    threading.Thread(target=gonder, daemon=True).start()


def simdi():
    return time.time()


# ── Ortak bildirim kaydı ─────────────────────────────────────────
# Takvim, Hatırlatıcılar ve angora-hatirlat (systemd kullanıcı zamanlayıcısı, uygulama kapalıyken) aynı kaydı
# kullanır: bir uyarı kim önce "üstlenirse" o gösterir, kimse ikinci kez göstermez.
#   son        son denetimin zamanı (saniye)
#   gosterilen {anahtar: zaman}  — 3 günden eskiler atılır
#   ertelenen  {anahtar: {an, baslik, govde, tur, liste, dosya}} — "Ertele"ye basılanlar
HATIRLAT = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "angora", "hatirlat.json")


def hatirlat_kayit(fn):
    """Kaydı dosya kilidiyle açar, fn(kayit) çağırır, değiştiyse yazar; fn'in dönüşünü döner."""
    import fcntl
    os.makedirs(os.path.dirname(HATIRLAT), exist_ok=True)
    with open(HATIRLAT + ".kilit", "a") as k:
        fcntl.flock(k, fcntl.LOCK_EX)
        try:
            with open(HATIRLAT, encoding="utf-8") as f:
                kayit = json.load(f)
            if not isinstance(kayit, dict):
                kayit = {}
        except (OSError, ValueError):
            kayit = {}
        kayit.setdefault("gosterilen", {})
        kayit.setdefault("ertelenen", {})
        once = json.dumps(kayit, sort_keys=True)
        sonuc = fn(kayit)
        esik = time.time() - 3 * 86400
        kayit["gosterilen"] = {a: z for a, z in kayit["gosterilen"].items() if z >= esik}
        if json.dumps(kayit, sort_keys=True) != once:
            _atomik(HATIRLAT, json.dumps(kayit, ensure_ascii=False, indent=1).encode())
        return sonuc


def hatirlat_ustlen(anahtarlar):
    """Henüz gösterilmemiş anahtarları gösterildi işaretler ve onları döner (gösterme hakkı bu çağırana geçer)."""
    def f(kayit):
        simdi_ = time.time()
        yeni = [a for a in anahtarlar if a not in kayit["gosterilen"]]
        for a in yeni:
            kayit["gosterilen"][a] = simdi_
        return yeni
    return hatirlat_kayit(f)


def hatirlat_calistir():
    """angora-hatirlat'ı arka planda bir kez çalıştırır (açık uygulamalar 20 sn'de bir çağırır; kayıt ortak olduğundan
    systemd zamanlayıcısıyla çakışsa da aynı uyarı iki kez gösterilmez)."""
    import subprocess
    import sys
    paket = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    for y in ("/usr/lib/angora/angora-hatirlat", os.path.join(paket, "bin", "angora-hatirlat")):
        if os.path.exists(y):
            ortam = dict(os.environ)
            ortam["PYTHONPATH"] = paket + (os.pathsep + ortam["PYTHONPATH"] if ortam.get("PYTHONPATH") else "")
            try:
                subprocess.Popen([sys.executable, y], env=ortam, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
            except OSError as e:
                print("angora: angora-hatirlat çalıştırılamadı:", e)
            return


def hatirlat_gerekli(anahtarlar):
    """Gösterilmemiş bir uyarı ya da vakti gelmiş bir erteleme var mı (varsa angora-hatirlat çalıştırılır)."""
    def f(kayit):
        if any(a not in kayit["gosterilen"] for a in anahtarlar):
            return True
        return any(float(e.get("an", 0)) <= time.time() for e in kayit["ertelenen"].values())
    return hatirlat_kayit(f)
