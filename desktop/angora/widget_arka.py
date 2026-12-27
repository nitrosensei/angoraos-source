"""Widget arka ucu: kabuktaki widget'ların verisi (hava, döviz, sistem, müzik, fotoğraflar…) ve widget kataloğu.

QML'e `Sistem.widget` olarak açılır. Kullanım (WidgetKutu.veri() bunu sarar):
    anahtar = Sistem.widget.iste("hava", {enlem: k.enlem, boylam: k.boylam})   # bayatsa arka planda yeniler
    Sistem.widget.surum                                                       # her yeni veride artar (bağlama için)
    Sistem.widget.al(anahtar)                                                 # son veri ({} = henüz yok)

İlkeler: ağ isteği yalnızca widget görünürken yapılır (QML yalnızca görünürken `iste` çağırır); her kaynağın bir
tazelik süresi vardır; ağdan gelen sonuçlar ~/.cache/angora/widget altında saklanır, açılışta ve çevrimdışıyken
son veri hemen gösterilir. Tüm işler arka iş parçacığında çalışır, kabuk hiç beklemez.

Katalog: yerleşik widget'lar <kabuk>/widget/<id>/{manifest.json, Widget.qml}; kullanıcı / üçüncü taraf widget'ları
~/.local/share/angora/widget/<id>/ aynı biçimde (bkz. docs/widget.md)."""
import datetime
import glob
import hashlib
import json
import math
import os
import random
import re
import shutil
import struct
import subprocess
import threading
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

from PySide6.QtCore import QObject, Qt, Signal, Slot, Property, QFileSystemWatcher, QTimer, QUrl

from .araclar import medya_kapagi, zamanlayici

_BURASI = os.path.dirname(os.path.abspath(__file__))
_KOK = os.environ.get("ANGORA_KOK", "/usr/share/angora")


def _yerel_ya_da(yerel, kurulu):
    yerel = os.path.normpath(os.path.join(_BURASI, *yerel))
    return (yerel if os.path.isdir(yerel) else kurulu).replace("\\", "/")


# Geliştirme ağacında desktop/kabuk/widget ve desktop/simgeler/widget; kurulu sistemde /usr/share/angora altı.
YERLESIK = _yerel_ya_da(("..", "kabuk", "widget"), os.path.join(_KOK, "kabuk", "widget"))
SIMGELER = _yerel_ya_da(("..", "simgeler", "widget"), os.path.join(_KOK, "simgeler", "widget"))
KULLANICI = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "angora", "widget")
ONBELLEK = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "angora", "widget")
UA = "AngoraOS/1.0 (+https://angora.org.tr) widget"
RESIM_UZANTI = (".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif", ".avif", ".bmp", ".gif", ".tif", ".tiff")


# ── Yardımcılar ──────────────────────────────────────────────────
def _getir(url, zaman=12, ua=UA):
    istek = urllib.request.Request(url, headers={"User-Agent": ua, "Accept": "*/*"})
    with urllib.request.urlopen(istek, timeout=zaman) as y:
        return y.read()


def _json(url, **k):
    return json.loads(_getir(url, **k).decode("utf-8"))


def _sayi(s):
    """'6.561,93' / '50,1870' / '%0,10' / '$4.069,22' → float"""
    if s is None:
        return None
    if isinstance(s, (int, float)):
        return float(s)
    s = str(s).strip().replace("%", "").replace("$", "").replace(" ", "")
    if "," in s:
        s = s.replace(".", "").replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def _seyrelt(l, n=48):
    """Çizgi grafiği için en fazla n nokta (sayı olmayanlar atılır)."""
    l = [float(x) for x in (l or []) if isinstance(x, (int, float))]
    if len(l) <= n:
        return l
    adim = (len(l) - 1) / (n - 1)
    return [l[round(i * adim)] for i in range(n)]


def resim_dizini():
    """XDG resimler klasörü (~/Resimler); yoksa ~/Pictures."""
    ev = os.path.expanduser("~")
    try:
        with open(os.path.join(os.environ.get("XDG_CONFIG_HOME") or ev + "/.config", "user-dirs.dirs"), encoding="utf-8") as f:
            for s in f:
                m = re.match(r'\s*XDG_PICTURES_DIR="(.+)"', s)
                if m:
                    y = m.group(1).replace("$HOME", ev)
                    if os.path.isdir(y):
                        return y
    except OSError:
        pass
    for ad in ("Resimler", "Pictures"):
        if os.path.isdir(os.path.join(ev, ad)):
            return os.path.join(ev, ad)
    return os.path.join(ev, "Resimler")


# ── Hava durumu: WMO kodları → Türkçe ad ve simge ────────────────
WMO = {
    0: ("Açık", "gunes"), 1: ("Çoğunlukla Açık", "parcali-gunes"), 2: ("Parçalı Bulutlu", "parcali-gunes"),
    3: ("Bulutlu", "bulut"), 45: ("Sisli", "sis"), 48: ("Kırağılı Sis", "sis"),
    51: ("Hafif Çisenti", "cisenti"), 53: ("Çisenti", "cisenti"), 55: ("Yoğun Çisenti", "cisenti"),
    56: ("Dondurucu Çisenti", "karla-karisik"), 57: ("Dondurucu Çisenti", "karla-karisik"),
    61: ("Hafif Yağmur", "yagmur"), 63: ("Yağmurlu", "yagmur"), 65: ("Şiddetli Yağmur", "saganak"),
    66: ("Dondurucu Yağmur", "karla-karisik"), 67: ("Dondurucu Yağmur", "karla-karisik"),
    71: ("Hafif Kar", "kar"), 73: ("Karlı", "kar"), 75: ("Yoğun Kar", "kar"), 77: ("Kar Taneleri", "kar"),
    80: ("Hafif Sağanak", "yagmur"), 81: ("Sağanak", "saganak"), 82: ("Şiddetli Sağanak", "saganak"),
    85: ("Kar Sağanağı", "kar"), 86: ("Yoğun Kar Sağanağı", "kar"),
    95: ("Gök Gürültülü Fırtına", "firtina"), 96: ("Dolulu Fırtına", "dolu"), 99: ("Şiddetli Dolulu Fırtına", "dolu"),
}
GUNLER = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]


def hava_durumu(kod, gunduz=True):
    ad, simge = WMO.get(int(kod or 0), ("Bilinmiyor", "bulut"))
    if not gunduz:
        simge = {"gunes": "ay", "parcali-gunes": "parcali-ay"}.get(simge, simge)
        if kod == 0:
            ad = "Açık"
    elif kod == 0:
        ad = "Güneşli"
    return ad, simge


def hava_coz(j):
    """Open-Meteo forecast yanıtı → widget verisi."""
    c = j.get("current", {})
    durum, simge = hava_durumu(c.get("weather_code"), c.get("is_day", 1) == 1)
    s = {"sicaklik": c.get("temperature_2m"), "hissedilen": c.get("apparent_temperature"), "kod": c.get("weather_code"),
         "gunduz": c.get("is_day", 1) == 1, "ruzgar": c.get("wind_speed_10m"), "nem": c.get("relative_humidity_2m"),
         "durum": durum, "simge": simge, "zaman": c.get("time", "")}
    h = j.get("hourly", {})
    simdi = (c.get("time") or "")[:13]
    saatlik = []
    for i, t in enumerate(h.get("time", [])):
        if t[:13] < simdi:
            continue
        d, sm = hava_durumu(h["weather_code"][i], h.get("is_day", [1] * len(h["time"]))[i] == 1)
        saatlik.append({"saat": "Şimdi" if not saatlik else t[11:13], "sicaklik": h["temperature_2m"][i], "simge": sm,
                        "yagis": (h.get("precipitation_probability") or [None] * len(h["time"]))[i]})
        if len(saatlik) >= 24:
            break
    g = j.get("daily", {})
    gunluk = []
    for i, t in enumerate(g.get("time", [])):
        d, sm = hava_durumu(g["weather_code"][i], True)
        gun = datetime.date.fromisoformat(t)
        gunluk.append({"tarih": t, "gun": "Bugün" if i == 0 else GUNLER[gun.weekday()], "durum": d, "simge": sm,
                       "enYuksek": g["temperature_2m_max"][i], "enDusuk": g["temperature_2m_min"][i],
                       "yagis": (g.get("precipitation_probability_max") or [None] * 99)[i],
                       "dogus": (g.get("sunrise") or [""] * 99)[i][11:16], "batis": (g.get("sunset") or [""] * 99)[i][11:16],
                       "uv": (g.get("uv_index_max") or [None] * 99)[i],
                       "gunSuresi": (g.get("daylight_duration") or [0] * 99)[i]})
    if gunluk:
        s["enYuksek"], s["enDusuk"] = gunluk[0]["enYuksek"], gunluk[0]["enDusuk"]
    return {"simdi": s, "saatlik": saatlik, "gunluk": gunluk, "tz": j.get("timezone", ""),
            "utcFark": j.get("utc_offset_seconds", 0)}


def _koordinat(o, basamak=3):
    """Konum zorunlu: uydurma varsayılan yok (widget "Konum seç" boş durumunu gösterir)."""
    if o.get("enlem") is None or o.get("boylam") is None:
        raise ValueError("konum yok")
    return round(float(o["enlem"]), basamak), round(float(o["boylam"]), basamak)


# Sistem saat diliminden şehir (otomatik tahmin; arayüzde "saat diliminden" diye etiketlenir)
TR_SEHIR = {"Istanbul": "İstanbul", "London": "Londra", "Berlin": "Berlin", "Paris": "Paris", "Moscow": "Moskova",
            "New_York": "New York", "Athens": "Atina", "Vienna": "Viyana", "Rome": "Roma", "Amsterdam": "Amsterdam",
            "Brussels": "Brüksel", "Nicosia": "Lefkoşa", "Famagusta": "Gazimağusa", "Baku": "Bakü", "Tbilisi": "Tiflis"}


def sistem_tz():
    try:
        with open("/etc/timezone", encoding="utf-8") as f:
            tz = f.read().strip()
        if tz:
            return tz
    except OSError:
        pass
    try:
        hedef = os.path.realpath("/etc/localtime")
        if "zoneinfo/" in hedef:
            return hedef.split("zoneinfo/", 1)[1]
    except OSError:
        pass
    return ""


def _iso6709(k):
    """+4101+02858 → (41.0167, 28.9667)"""
    m = re.match(r"([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$", k)
    if not m:
        return None
    a, b, c, d, e, f, g, h = m.groups()
    en = (int(b) + int(c) / 60 + int(d or 0) / 3600) * (1 if a == "+" else -1)
    bo = (int(f) + int(g) / 60 + int(h or 0) / 3600) * (1 if e == "+" else -1)
    return round(en, 4), round(bo, 4)


def sistem_konumu():
    tz = sistem_tz()
    if not tz:
        return {}
    for tab in ("/usr/share/zoneinfo/zone1970.tab", "/usr/share/zoneinfo/zone.tab"):
        try:
            with open(tab, encoding="utf-8") as f:
                for satir in f:
                    p = satir.rstrip("\n").split("\t")
                    if len(p) >= 3 and not satir.startswith("#") and p[2] == tz:
                        k = _iso6709(p[1])
                        if k:
                            ham = tz.rsplit("/", 1)[-1]
                            return {"ad": TR_SEHIR.get(ham, ham.replace("_", " ")), "alt": "Saat diliminden",
                                    "enlem": k[0], "boylam": k[1], "tz": tz, "kaynak": "sistem"}
        except OSError:
            continue
    return {}


def _hava(o):
    enlem, boylam = _koordinat(o)
    q = urllib.parse.urlencode({
        "latitude": enlem, "longitude": boylam,
        "current": "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m",
        "hourly": "temperature_2m,weather_code,is_day,precipitation_probability",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,"
                 "precipitation_probability_max,daylight_duration",
        "timezone": "auto", "forecast_days": 10, "forecast_hours": 30})
    return hava_coz(_json("https://api.open-meteo.com/v1/forecast?" + q))


AQI = [(20, "Çok İyi", "#30D158"), (40, "İyi", "#A4D65E"), (60, "Orta", "#FFD60A"), (80, "Kötü", "#FF9F0A"),
       (100, "Çok Kötü", "#FF453A"), (10 ** 9, "Aşırı Kötü", "#BF5AF2")]


def _hava_kalitesi(o):
    enlem, boylam = _koordinat(o)
    q = urllib.parse.urlencode({"latitude": enlem, "longitude": boylam,
                                "current": "european_aqi,pm2_5,pm10,ozone,nitrogen_dioxide", "timezone": "auto"})
    c = _json("https://air-quality-api.open-meteo.com/v1/air-quality?" + q).get("current", {})
    deger = c.get("european_aqi")
    ad, renk = "Bilinmiyor", "#8E8E93"
    if deger is not None:
        for sinir, a, r in AQI:
            if deger <= sinir:
                ad, renk = a, r
                break
    return {"aqi": deger, "durum": ad, "renk": renk, "pm25": c.get("pm2_5"), "pm10": c.get("pm10"),
            "o3": c.get("ozone"), "no2": c.get("nitrogen_dioxide")}


def _konum(o):
    ad = (o.get("ad") or "").strip()
    if len(ad) < 2:
        return {"sonuclar": []}
    q = urllib.parse.urlencode({"name": ad, "count": 8, "language": "tr", "format": "json"})
    l = []
    for r in _json("https://geocoding-api.open-meteo.com/v1/search?" + q).get("results", []) or []:
        ulke = "" if r.get("country_code") == "TR" else r.get("country")
        alt = ", ".join(x for x in (r.get("admin1") if r.get("admin1") != r.get("name") else "", ulke) if x) or r.get("country", "")
        l.append({"ad": r.get("name"), "alt": alt, "enlem": r.get("latitude"), "boylam": r.get("longitude"),
                  "tz": r.get("timezone", ""), "ulke": r.get("country_code", "")})
    return {"sonuclar": l}


# ── Döviz / altın: TCMB (resmî kur) + Truncgil (altın, günlük değişim) ──
DOVIZ_ADLARI = {"USD": "ABD Doları", "EUR": "Euro", "GBP": "İngiliz Sterlini", "CHF": "İsviçre Frangı",
                "JPY": "Japon Yeni", "SAR": "Suudi Riyali", "AUD": "Avustralya Doları", "CAD": "Kanada Doları",
                "RUB": "Rus Rublesi", "CNY": "Çin Yuanı", "AED": "BAE Dirhemi", "AZN": "Azerbaycan Manatı"}
ALTINLAR = {"gram-altin": "Gram Altın", "ceyrek-altin": "Çeyrek Altın", "yarim-altin": "Yarım Altın",
            "tam-altin": "Tam Altın", "cumhuriyet-altini": "Cumhuriyet Altını", "ons": "Ons Altın",
            "gumus": "Gram Gümüş", "22-ayar-bilezik": "22 Ayar Bilezik"}


def tcmb_coz(xml_bayt):
    kok = ET.fromstring(xml_bayt)
    kurlar = {}
    for c in kok.findall("Currency"):
        kod = c.get("Kod") or c.get("CurrencyCode")
        try:
            birim = float(c.findtext("Unit") or 1)
            satis = float(c.findtext("ForexSelling") or c.findtext("BanknoteSelling") or "nan")
            alis = float(c.findtext("ForexBuying") or c.findtext("BanknoteBuying") or "nan")
        except ValueError:
            continue
        if math.isnan(satis):
            continue
        kurlar[kod] = {"satis": satis / birim, "alis": alis / birim, "isim": (c.findtext("Isim") or "").strip()}
    return {"tarih": kok.get("Tarih", ""), "kurlar": kurlar}


def _doviz(o):
    tcmb, trunc = {}, {}
    try:
        tcmb = tcmb_coz(_getir("https://www.tcmb.gov.tr/kurlar/today.xml"))
    except Exception as e:
        print("widget: TCMB alınamadı:", repr(e))
    try:
        trunc = _json("https://finans.truncgil.com/today.json")
    except Exception as e:
        print("widget: altın fiyatları alınamadı:", repr(e))
    l = []
    for kod in DOVIZ_ADLARI:
        t = tcmb.get("kurlar", {}).get(kod)
        r = trunc.get(kod) or {}
        deger = t["satis"] if t else _sayi(r.get("Satış"))
        if deger is None:
            continue
        l.append({"kod": kod, "ad": DOVIZ_ADLARI[kod], "deger": deger, "degisim": _sayi(r.get("Değişim")),
                  "tur": "doviz", "kaynak": "TCMB" if t else "Piyasa"})
    altin = 0
    for kod, ad in ALTINLAR.items():
        r = trunc.get(kod)
        if r and _sayi(r.get("Satış")) is not None:
            altin += 1
            l.append({"kod": kod, "ad": ad, "deger": _sayi(r.get("Satış")), "degisim": _sayi(r.get("Değişim")),
                      "tur": "altin", "birim": "$" if kod == "ons" else "₺", "kaynak": "Piyasa"})
    if not altin:      # yedek: PAX Gold (1 ons altın) fiyatından gram altın
        try:
            p = _json("https://api.coingecko.com/api/v3/simple/price?ids=pax-gold&vs_currencies=try&include_24hr_change=true")["pax-gold"]
            l.append({"kod": "gram-altin", "ad": "Gram Altın", "deger": p["try"] / 31.1034768,
                      "degisim": p.get("try_24h_change"), "tur": "altin", "birim": "₺", "kaynak": "PAXG"})
        except Exception as e:
            print("widget: yedek altın fiyatı alınamadı:", repr(e))
    if not l:
        raise OSError("kur verisi yok")
    return {"kurlar": l, "tarih": tcmb.get("tarih") or (trunc.get("Update_Date") or "")[:10]}


def _kripto(o):
    paralar = o.get("paralar") or ["bitcoin", "ethereum", "solana"]
    birim = (o.get("birim") or "try").lower()
    q = urllib.parse.urlencode({"vs_currency": birim, "ids": ",".join(paralar), "sparkline": "true",
                                "price_change_percentage": "24h"})
    l = {}
    for c in _json("https://api.coingecko.com/api/v3/coins/markets?" + q):
        l[c["id"]] = {"id": c["id"], "sembol": (c.get("symbol") or "").upper(), "ad": c.get("name"),
                      "fiyat": c.get("current_price"), "degisim": c.get("price_change_percentage_24h"),
                      "cizgi": _seyrelt((c.get("sparkline_in_7d") or {}).get("price"), 56), "resim": c.get("image", "")}
    return {"paralar": [l[p] for p in paralar if p in l], "birim": birim}


def _borsa(o):
    semboller = o.get("semboller") or ["XU100.IS"]
    l = []
    for s in semboller[:6]:
        s = s.strip().upper()
        if not s:
            continue
        if "." not in s and not s.startswith("^"):
            s += ".IS"
        try:
            j = _json("https://query1.finance.yahoo.com/v8/finance/chart/" + urllib.parse.quote(s) + "?range=1d&interval=5m",
                      ua="Mozilla/5.0 (X11; Linux x86_64)")
            r = j["chart"]["result"][0]
            m = r["meta"]
            onceki = m.get("chartPreviousClose") or m.get("previousClose")
            fiyat = m.get("regularMarketPrice")
            l.append({"sembol": s.replace(".IS", ""), "ad": m.get("shortName") or m.get("longName") or s, "fiyat": fiyat,
                      "degisim": ((fiyat - onceki) / onceki * 100) if fiyat and onceki else None, "onceki": onceki,
                      "cizgi": _seyrelt(r.get("indicators", {}).get("quote", [{}])[0].get("close"), 56),
                      "para": m.get("currency", "TRY")})
        except Exception as e:
            print("widget: borsa verisi alınamadı", s, repr(e))
    if not l:
        raise OSError("borsa verisi yok")
    return {"hisseler": l}


HICRI_AYLAR = ["Muharrem", "Safer", "Rebiülevvel", "Rebiülahir", "Cemaziyelevvel", "Cemaziyelahir", "Recep", "Şaban",
               "Ramazan", "Şevval", "Zilkade", "Zilhicce"]


def namaz_coz(j):
    t = j["data"]["timings"]
    v = {k: t[a][:5] for k, a in (("imsak", "Imsak"), ("gunes", "Sunrise"), ("ogle", "Dhuhr"), ("ikindi", "Asr"),
                                  ("aksam", "Maghrib"), ("yatsi", "Isha"))}
    h = j["data"]["date"].get("hijri", {})
    try:
        hicri = f'{int(h["day"])} {HICRI_AYLAR[int(h["month"]["number"]) - 1]} {h["year"]}'
    except (KeyError, ValueError, IndexError):
        hicri = ""
    return v, hicri


def _namaz(o):
    bugun = datetime.date.today()
    enlem, boylam = _koordinat(o, 4)
    q = urllib.parse.urlencode({"latitude": enlem, "longitude": boylam, "method": 13})
    sonuc = {"tarih": bugun.isoformat()}
    for ad, g in (("bugun", bugun), ("yarin", bugun + datetime.timedelta(days=1))):
        v, hicri = namaz_coz(_json(f"https://api.aladhan.com/v1/timings/{g.strftime('%d-%m-%Y')}?" + q))
        sonuc[ad] = v
        if ad == "bugun":
            sonuc["hicri"] = hicri
    return sonuc


SABIT_TATILLER = [("01-01", "Yılbaşı"), ("04-23", "Ulusal Egemenlik ve Çocuk Bayramı"), ("05-01", "Emek ve Dayanışma Günü"),
                  ("05-19", "Atatürk'ü Anma, Gençlik ve Spor Bayramı"), ("07-15", "Demokrasi ve Millî Birlik Günü"),
                  ("08-30", "Zafer Bayramı"), ("10-29", "Cumhuriyet Bayramı")]


def _tatiller(o):
    yil = int(o.get("yil") or datetime.date.today().year)
    l = [{"tarih": f"{yil}-{g}", "ad": a} for g, a in SABIT_TATILLER]
    for hy in (yil - 580, yil - 579, yil - 578):
        for gun_ay, ad, uzun in (("01-10", "Ramazan Bayramı", 3), ("10-12", "Kurban Bayramı", 4)):
            try:
                g = _json(f"https://api.aladhan.com/v1/hToG/{gun_ay}-{hy}?calendarMethod=DIYANET")["data"]["gregorian"]["date"]
                bas = datetime.datetime.strptime(g, "%d-%m-%Y").date()
            except Exception:
                continue
            arife = bas - datetime.timedelta(days=1)
            if arife.year == yil:
                l.append({"tarih": arife.isoformat(), "ad": ad + " Arifesi"})
            for i in range(uzun):
                d = bas + datetime.timedelta(days=i)
                if d.year == yil:
                    l.append({"tarih": d.isoformat(), "ad": f"{ad} {i + 1}. Gün"})
    l.sort(key=lambda x: x["tarih"])
    return {"yil": yil, "tatiller": l}


def _saatler(o):
    from zoneinfo import ZoneInfo
    simdi = datetime.datetime.now(datetime.timezone.utc)
    yerel = datetime.datetime.now().astimezone().utcoffset().total_seconds() / 60
    farklar = {}
    for tz in o.get("tzler") or []:
        try:
            farklar[tz] = simdi.astimezone(ZoneInfo(tz)).utcoffset().total_seconds() / 60
        except Exception:
            pass
    return {"farklar": farklar, "yerel": yerel}


# ── Yerel kaynaklar ──────────────────────────────────────────────
def _muzik(o):
    if not shutil.which("playerctl"):
        return {"var": False, "neden": "playerctl yok"}
    bicim = "{{playerName}}\t{{status}}\t{{xesam:title}}\t{{xesam:artist}}\t{{xesam:album}}\t{{mpris:artUrl}}\t{{mpris:length}}\t{{position}}"
    try:
        r = subprocess.run(["playerctl", "-a", "metadata", "--format", bicim], capture_output=True, text=True, timeout=3)
    except (OSError, subprocess.TimeoutExpired):
        return {"var": False}
    oyuncular = []
    for s in r.stdout.splitlines():
        p = (s.split("\t") + [""] * 8)[:8]
        if not p[0]:
            continue
        oyuncular.append({"oyuncu": p[0], "durum": p[1], "baslik": p[2], "sanatci": p[3], "albüm": p[4], "kapak": medya_kapagi(p[5]),
                          "sure": int(p[6]) / 1e6 if p[6].isdigit() else 0, "konum": int(p[7]) / 1e6 if p[7].isdigit() else 0})
    if not oyuncular:
        return {"var": False}
    # Önce çalan, sonra duraklatılmış oyuncu
    oyuncular.sort(key=lambda x: {"Playing": 0, "Paused": 1}.get(x["durum"], 2))
    c = oyuncular[0]
    c.update({"var": True, "oynuyor": c["durum"] == "Playing", "zaman": time.time()})
    return c


class _Olcer:
    """CPU / bellek / ağ / GPU örnekleri; yalnızca istendikçe (widget görünürken) örnek alınır."""

    def __init__(self):
        self.onceki_cpu = None
        self.onceki_ag = None
        self.gecmis = {"cpu": [], "ram": [], "gpu": [], "indir": [], "yukle": []}

    def _cpu(self):
        try:
            with open("/proc/stat") as f:
                p = [int(x) for x in f.readline().split()[1:]]
        except OSError:
            try:
                import psutil
                return psutil.cpu_percent(interval=None)
            except ImportError:
                return 0
        bos, toplam = p[3] + p[4], sum(p[:8])
        o, self.onceki_cpu = self.onceki_cpu, (bos, toplam)
        if not o or toplam == o[1]:
            return 0
        return max(0.0, min(100.0, 100.0 * (1 - (bos - o[0]) / (toplam - o[1]))))

    @staticmethod
    def _ram():
        try:
            m = {}
            with open("/proc/meminfo") as f:
                for s in f:
                    a, d = s.split(":", 1)
                    m[a] = int(d.split()[0]) * 1024
            toplam, kul = m["MemTotal"], m["MemTotal"] - m.get("MemAvailable", m.get("MemFree", 0))
        except (OSError, KeyError, ValueError):
            try:
                import psutil
                v = psutil.virtual_memory()
                toplam, kul = v.total, v.total - v.available
            except ImportError:
                return 0, 0, 0
        return 100.0 * kul / max(1, toplam), kul, toplam

    def _ag(self):
        alinan = gonderilen = 0
        try:
            with open("/proc/net/dev") as f:
                for s in f.readlines()[2:]:
                    ad, d = s.split(":", 1)
                    if ad.strip() == "lo" or ad.strip().startswith(("veth", "docker", "br-", "virbr")):
                        continue
                    p = d.split()
                    alinan += int(p[0])
                    gonderilen += int(p[8])
        except (OSError, ValueError, IndexError):
            try:
                import psutil
                n = psutil.net_io_counters()
                alinan, gonderilen = n.bytes_recv, n.bytes_sent
            except ImportError:
                return 0, 0
        t = time.monotonic()
        o, self.onceki_ag = self.onceki_ag, (t, alinan, gonderilen)
        if not o or t <= o[0]:
            return 0, 0
        return max(0, (alinan - o[1]) / (t - o[0])), max(0, (gonderilen - o[2]) / (t - o[0]))

    @staticmethod
    def _gpu():
        for y in glob.glob("/sys/class/drm/card[0-9]*/device/gpu_busy_percent"):
            try:
                return float(open(y).read().strip())
            except (OSError, ValueError):
                pass
        if shutil.which("nvidia-smi"):
            try:
                r = subprocess.run(["nvidia-smi", "--query-gpu=utilization.gpu", "--format=csv,noheader,nounits"],
                                   capture_output=True, text=True, timeout=2)
                return float(r.stdout.split()[0])
            except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
                pass
        return None

    @staticmethod
    def _sicaklik():
        try:
            import psutil
            enc = None
            for ad, l in (psutil.sensors_temperatures() or {}).items():
                if ad in ("coretemp", "k10temp", "zenpower", "cpu_thermal", "acpitz") and l:
                    d = max(x.current for x in l)
                    enc = d if enc is None else max(enc, d)
            return enc
        except (ImportError, AttributeError, OSError):
            return None

    def olc(self):
        cpu = self._cpu()
        ram, kul, toplam = self._ram()
        indir, yukle = self._ag()
        gpu = self._gpu()
        for a, d in (("cpu", cpu), ("ram", ram), ("gpu", gpu or 0), ("indir", indir), ("yukle", yukle)):
            self.gecmis[a] = (self.gecmis[a] + [round(d, 1)])[-40:]
        return {"cpu": round(cpu), "ram": round(ram), "ramKullanilan": kul, "ramToplam": toplam,
                "gpu": None if gpu is None else round(gpu), "sicaklik": self._sicaklik(), "indir": indir, "yukle": yukle,
                "cekirdek": os.cpu_count() or 1, "gecmis": {k: list(v) for k, v in self.gecmis.items()}}


def _disk(o):
    l, gorulen = [], set()
    adaylar = ["/", os.path.expanduser("~")]
    try:
        with open("/proc/mounts") as f:
            for s in f:
                p = s.split()
                if len(p) > 2 and (p[1].startswith(("/media/", "/run/media/", "/mnt/"))) and p[0].startswith("/dev/"):
                    adaylar.append(p[1].replace("\\040", " "))
    except OSError:
        pass
    for y in adaylar:
        try:
            st = os.stat(y)
            if st.st_dev in gorulen:
                continue
            gorulen.add(st.st_dev)
            u = shutil.disk_usage(y)
        except OSError:
            continue
        ad = "Sistem" if y in ("/", "C:\\") or len(l) == 0 else ("Ev" if y == os.path.expanduser("~") else os.path.basename(y))
        l.append({"ad": ad, "yol": y, "toplam": u.total, "bos": u.free, "kullanilan": u.used})
    return {"diskler": l}


def _son_dosyalar(o):
    yol = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "recently-used.xbel")
    try:
        kok = ET.parse(yol).getroot()
    except (OSError, ET.ParseError):
        return {"dosyalar": []}
    from PySide6.QtCore import QMimeDatabase
    vt = QMimeDatabase()
    l = []
    for b in kok.findall("bookmark"):
        href = b.get("href", "")
        if not href.startswith("file://"):
            continue
        y = urllib.parse.unquote(href[7:])
        if not os.path.isfile(y):
            continue
        z = b.get("modified") or b.get("visited") or ""
        try:
            t = datetime.datetime.fromisoformat(z.replace("Z", "+00:00")).timestamp()
        except ValueError:
            t = os.path.getmtime(y)
        m = vt.mimeTypeForFile(y)
        l.append({"yol": y, "ad": os.path.basename(y), "zaman": t * 1000, "mime": m.name(),
                  "simge": "|".join([m.iconName(), m.genericIconName(), "text-x-generic"]),
                  "resim": m.name().startswith("image/")})
    l.sort(key=lambda x: -x["zaman"])
    return {"dosyalar": l[:int(o.get("adet") or 12)]}


def _yedek(o):
    """Yedekleme uygulamasının (yedek_arka / angora-yedek-calistir) yazdığı durum dosyalarından gerçek durum."""
    try:
        from .yedek_arka import ISLER, DURUM, GECMIS
    except Exception:            # yedekleme bileşeni kurulu değilse aynı yollar
        from .araclar import AYAR_DIZINI
        ISLER = os.path.join(AYAR_DIZINI, "yedek", "isler.json")
        DURUM = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "angora", "yedek")
        GECMIS = os.path.join(DURUM, "gecmis.jsonl")
    try:
        with open(ISLER, encoding="utf-8") as f:
            isler = json.load(f)
    except (OSError, ValueError):
        isler = []
    isler = isler if isinstance(isler, list) else []
    calisan = None
    for i in isler:
        try:
            with open(os.path.join(DURUM, i["id"] + ".json"), encoding="utf-8") as f:
                d = json.load(f)
            if d.get("durum") == "calisiyor":
                calisan = {"ad": i.get("ad", ""), "oran": d.get("oran", 0), "hiz": d.get("hiz", 0), "eta": d.get("eta", -1)}
        except (OSError, ValueError, KeyError, TypeError):
            pass
    son = None
    try:
        with open(GECMIS, encoding="utf-8") as f:
            satirlar = f.readlines()[-20:]
        for s in reversed(satirlar):
            try:
                son = json.loads(s)
                break
            except ValueError:
                continue
    except OSError:
        pass
    return {"isSayisi": len(isler), "calisan": calisan,
            "son": {"ad": son.get("ad", ""), "durum": son.get("durum", ""), "bitis": son.get("bitis", 0) * 1000,
                    "bayt": son.get("bayt", 0), "aktarilan": son.get("aktarilan", 0), "ileti": son.get("ileti", "")} if son else None}

# ── Fotoğraflar ──────────────────────────────────────────────────
def exif_tarihi(yol):
    """JPEG EXIF DateTimeOriginal → zaman damgası (ek paket gerektirmez); yoksa None."""
    try:
        with open(yol, "rb") as f:
            if f.read(2) != b"\xff\xd8":
                return None
            while True:
                b = f.read(4)
                if len(b) < 4 or b[0] != 0xFF:
                    return None
                isaret, uzunluk = b[1], struct.unpack(">H", b[2:])[0]
                if isaret == 0xE1:
                    veri = f.read(uzunluk - 2)
                    break
                if isaret in (0xDA, 0xD9):
                    return None
                f.seek(uzunluk - 2, 1)
        if not veri.startswith(b"Exif\0\0"):
            return None
        t = veri[6:]
        sira = "<" if t[:2] == b"II" else ">"

        def ifd(konum):
            n = struct.unpack(sira + "H", t[konum:konum + 2])[0]
            for i in range(n):
                g = konum + 2 + i * 12
                etiket, tur, sayi, deger = struct.unpack(sira + "HHI4s", t[g:g + 12])
                yield etiket, tur, sayi, deger

        def metin(sayi, deger):
            k = struct.unpack(sira + "I", deger)[0]
            return t[k:k + sayi].rstrip(b"\0").decode("ascii", "ignore")

        ilk = struct.unpack(sira + "I", t[4:8])[0]
        tarih, exif = None, None
        for etiket, tur, sayi, deger in ifd(ilk):
            if etiket == 0x8769:
                exif = struct.unpack(sira + "I", deger)[0]
            elif etiket == 0x0132:
                tarih = metin(sayi, deger)
        if exif:
            for etiket, tur, sayi, deger in ifd(exif):
                if etiket in (0x9003, 0x9004):
                    tarih = metin(sayi, deger)
                    break
        if tarih:
            return datetime.datetime.strptime(tarih[:19], "%Y:%m:%d %H:%M:%S").timestamp()
    except (OSError, struct.error, ValueError, IndexError):
        return None
    return None


class _FotoDizini:
    """Resim taraması + EXIF tarih önbelleği (yol|mtime → tarih)."""

    def __init__(self):
        self.yol = os.path.join(ONBELLEK, "exif.json")
        self.kilit = threading.Lock()
        try:
            with open(self.yol, encoding="utf-8") as f:
                self.tarihler = json.load(f)
        except (OSError, ValueError):
            self.tarihler = {}
        self.degisti = False

    def tarih(self, yol, mtime):
        k = f"{yol}|{int(mtime)}"
        with self.kilit:
            if k in self.tarihler:
                return self.tarihler[k]
        t = exif_tarihi(yol) if yol.lower().endswith((".jpg", ".jpeg")) else None
        with self.kilit:
            self.tarihler[k] = t or mtime
            self.degisti = True
        return t or mtime

    def kaydet(self):
        with self.kilit:
            if not self.degisti:
                return
            self.degisti = False
            veri = dict(self.tarihler)
        try:
            os.makedirs(ONBELLEK, exist_ok=True)
            with open(self.yol + ".yeni", "w", encoding="utf-8") as f:
                json.dump(veri, f)
            os.replace(self.yol + ".yeni", self.yol)
        except OSError:
            pass

    def tara(self, kok, derinlik=4, sinir=3000):
        l = []
        kok = os.path.abspath(kok)
        taban = kok.rstrip(os.sep).count(os.sep)
        atla = ("ekran görüntüleri", "screenshots", ".thumbnails", ".cache", "@eadir")
        for d, alt, dosyalar in os.walk(kok):
            alt[:] = [a for a in alt if not a.startswith(".") and a.lower() not in atla]
            if d.count(os.sep) - taban >= derinlik:
                alt[:] = []
            for ad in dosyalar:
                if ad.lower().endswith(RESIM_UZANTI) and not ad.startswith("."):
                    y = os.path.join(d, ad)
                    try:
                        st = os.stat(y)
                    except OSError:
                        continue
                    if st.st_size < 30_000:          # simge / küçük resim
                        continue
                    l.append((y, st.st_mtime))
                    if len(l) >= sinir:
                        return l
        return l


def _fotolar(o, dizin):
    mod = o.get("mod") or "one-cikanlar"
    if mod == "secilen":
        dosyalar = [(y, os.path.getmtime(y)) for y in (o.get("dosyalar") or []) if os.path.isfile(y)]
    else:
        kok = o.get("klasor") if mod == "klasor" and o.get("klasor") else resim_dizini()
        dosyalar = dizin.tara(kok, derinlik=1 if mod == "klasor" else 4)
    l = [{"yol": y.replace("\\", "/"), "tarih": dizin.tarih(y, m) * 1000} for y, m in dosyalar]
    dizin.kaydet()
    bugun = datetime.date.today()
    anilar = []
    if mod in ("anilar", "one-cikanlar"):
        for f in l:
            g = datetime.date.fromtimestamp(f["tarih"] / 1000)
            if g.year < bugun.year:
                try:
                    fark = abs((g.replace(year=bugun.year) - bugun).days)
                except ValueError:            # 29 Şubat
                    fark = 99
                if fark <= 3:
                    anilar.append(dict(f, yil=bugun.year - g.year))
    if mod == "anilar":
        l = anilar
    if mod != "secilen":
        random.Random(bugun.toordinal() + len(l)).shuffle(l)     # gün boyunca aynı sıra
    if mod == "one-cikanlar" and anilar:
        yollar = {a["yol"] for a in anilar}
        l = anilar + [f for f in l if f["yol"] not in yollar]
    return {"fotolar": l[:400], "toplam": len(l), "mod": mod}


def _klasorler(o):
    kok = resim_dizini()
    l = []
    ev = os.path.expanduser("~")
    adaylar = [kok] + sorted(glob.glob(os.path.join(kok, "*")) + glob.glob(os.path.join(kok, "*", "*")))
    for ad in ("Masaüstü", "İndirilenler", "Desktop", "Downloads"):
        adaylar.append(os.path.join(ev, ad))
    for d in adaylar:
        if not os.path.isdir(d) or os.path.basename(d).startswith("."):
            continue
        try:
            resimler = sorted(a for a in os.listdir(d) if a.lower().endswith(RESIM_UZANTI))
        except OSError:
            continue
        if not resimler:
            continue
        l.append({"yol": d.replace("\\", "/"), "ad": "Tüm Resimler" if d == kok else os.path.basename(d),
                  "sayi": len(resimler), "kapak": os.path.join(d, resimler[0]).replace("\\", "/")})
        if len(l) >= 40:
            break
    return {"klasorler": l, "kok": kok.replace("\\", "/")}


def _odak(o):
    """Fotoğrafta yüz varsa kırpma odağı (0..1, 0..1); OpenCV yoksa üçte bir kuralı."""
    yol = o.get("yol") or ""
    try:
        import cv2
    except ImportError:
        return {"x": 0.5, "y": 0.4, "yuz": False}
    adaylar = ["/usr/share/opencv4/haarcascades/haarcascade_frontalface_default.xml",
               "/usr/share/opencv/haarcascades/haarcascade_frontalface_default.xml"]
    if getattr(cv2, "data", None):
        adaylar.insert(0, os.path.join(cv2.data.haarcascades, "haarcascade_frontalface_default.xml"))
    model = next((a for a in adaylar if os.path.exists(a)), None)
    import numpy as np
    try:
        ham = np.fromfile(yol, dtype=np.uint8)
        r = cv2.imdecode(ham, cv2.IMREAD_REDUCED_GRAYSCALE_4)
    except (OSError, ValueError):
        r = None
    if r is None or model is None:
        return {"x": 0.5, "y": 0.4, "yuz": False}
    oran = 480 / max(r.shape[:2])
    if oran < 1:
        r = cv2.resize(r, None, fx=oran, fy=oran, interpolation=cv2.INTER_AREA)
    yuzler = cv2.CascadeClassifier(model).detectMultiScale(r, 1.1, 6, minSize=(24, 24))
    if len(yuzler) == 0:
        return {"x": 0.5, "y": 0.4, "yuz": False}
    a = sum(w * h for x, y, w, h in yuzler)
    cx = sum((x + w / 2) * w * h for x, y, w, h in yuzler) / a
    cy = sum((y + h / 2) * w * h for x, y, w, h in yuzler) / a
    return {"x": cx / r.shape[1], "y": cy / r.shape[0], "yuz": True}


class _Pano:
    """Pano geçmişi (wl-paste ile; parola yöneticisi ipucu taşıyan içerik kaydedilmez)."""

    def __init__(self):
        self.yol = os.path.join(ONBELLEK, "pano.json")
        try:
            with open(self.yol, encoding="utf-8") as f:
                self.liste = json.load(f)
        except (OSError, ValueError):
            self.liste = []

    def oku(self, o):
        if shutil.which("wl-paste") and os.environ.get("WAYLAND_DISPLAY"):
            try:
                turler = subprocess.run(["wl-paste", "-l"], capture_output=True, text=True, timeout=2).stdout
                if "x-kde-passwordManagerHint" not in turler and "text/plain" in turler:
                    m = subprocess.run(["wl-paste", "-n", "-t", "text/plain;charset=utf-8"], capture_output=True,
                                       timeout=2).stdout.decode("utf-8", "replace")
                    self.ekle(m)
            except (OSError, subprocess.TimeoutExpired):
                pass
        return {"liste": self.liste[:30], "var": bool(shutil.which("wl-paste"))}

    def ekle(self, m):
        m = (m or "").strip("\n")
        if not m.strip() or len(m) > 5000 or (self.liste and self.liste[0]["metin"] == m):
            return
        self.liste = [{"metin": m, "zaman": time.time() * 1000}] + [x for x in self.liste if x["metin"] != m]
        self.liste = self.liste[:30]
        self.kaydet()

    def temizle(self):
        self.liste = []
        self.kaydet()

    def kaydet(self):
        try:
            os.makedirs(ONBELLEK, exist_ok=True)
            with open(self.yol, "w", encoding="utf-8") as f:
                json.dump(self.liste, f, ensure_ascii=False)
            os.chmod(self.yol, 0o600)
        except OSError:
            pass


# Kaynak → (tazelik süresi sn, diske saklansın mı)
SURELER = {"hava": (1800, True), "havaKalitesi": (3600, True), "konum": (86400, True), "doviz": (3600, True),
           "kripto": (600, True), "borsa": (900, True), "namaz": (21600, True), "tatiller": (30 * 86400, True),
           "saatler": (3600, False), "muzik": (1.5, False), "sistem": (1.5, False), "disk": (60, False),
           "sonDosyalar": (20, False), "yedek": (10, False), "fotolar": (900, False),
           "klasorler": (60, False), "odak": (10 ** 9, True), "pano": (2, False)}


class WidgetArka(QObject):
    surumDegisti = Signal()
    katalogDegisti = Signal()
    _geldi = Signal(str, object, bool)

    def __init__(self, parent=None):
        super().__init__(parent)
        self._veri = {}            # anahtar → {"v": veri, "t": zaman, "hata": bool}
        self._suren = set()
        self._surum = 0
        self._olcer = _Olcer()
        self._foto = _FotoDizini()
        self._pano = _Pano()
        self._katalog = []
        self._ev = None
        # İş parçacığından gelen sonuç ana iş parçacığında yerleşir (QML bağlamaları orada çalışır)
        self._geldi.connect(self._yerlestir, Qt.QueuedConnection)
        self._izci = QFileSystemWatcher(self)
        self._izci.directoryChanged.connect(lambda _: self._katalog_zaman.start())
        self._katalog_zaman = zamanlayici(self, 600, tek=True)
        self._katalog_zaman.timeout.connect(self._katalog_yukle)
        self._katalog_yukle()

    # ── Katalog ────────────────────────────────────────────────
    def _katalog_yukle(self):
        l, gorulen = [], set()
        for kok, yerlesik in ((YERLESIK, True), (KULLANICI, False)):
            if os.path.isdir(kok) and kok not in self._izci.directories():
                self._izci.addPath(kok)
            for m in sorted(glob.glob(os.path.join(kok, "*", "manifest.json"))):
                d = os.path.dirname(m)
                qml = os.path.join(d, "Widget.qml")
                try:
                    with open(m, encoding="utf-8") as f:
                        j = json.load(f)
                except (OSError, ValueError) as e:
                    print("widget: bildirim dosyası okunamadı", m, e)
                    continue
                kimlik = str(j.get("id") or os.path.basename(d))
                if kimlik in gorulen or not os.path.isfile(qml):
                    continue
                gorulen.add(kimlik)
                j.update({"id": kimlik, "kaynak": QUrl.fromLocalFile(qml).toString(), "yerlesik": yerlesik,
                          "dizin": QUrl.fromLocalFile(d).toString()})
                j.setdefault("ad", kimlik)
                j.setdefault("boyutlar", ["k"])
                j.setdefault("ayarlar", [])
                j.setdefault("kategori", "Diğer")
                j.setdefault("sira", 500)
                l.append(j)
        l.sort(key=lambda x: (x.get("sira", 500), x["ad"]))
        if l != self._katalog:
            self._katalog = l
            self.katalogDegisti.emit()

    katalog = Property("QVariantList", lambda s: s._katalog, notify=katalogDegisti)
    simgeDizini = Property(str, lambda s: QUrl.fromLocalFile(SIMGELER).toString() + "/", constant=True)
    # Kullanıcı konum seçmediyse: sistem saat diliminin şehri ({} = bilinmiyor → widget "Konum seç" der)
    sistemKonumu = Property("QVariantMap", lambda s: sistem_konumu(), constant=True)
    kullaniciDizini = Property(str, lambda s: KULLANICI, constant=True)
    surum = Property(int, lambda s: s._surum, notify=surumDegisti)

    def _ev_al(self):
        """Ev (Home Assistant) arka ucu; yalnızca Ev widget'ı kullanılınca kurulur. Kabuk zaten `Ev` bağlam
        nesnesi veriyorsa widget onu kullanır ve bu hiç çağrılmaz (ikinci bağlantı açılmaz)."""
        if self._ev is None:
            try:
                from .ev_arka import EvArka
                self._ev = EvArka(kabuk=True)
                self._ev.setParent(self)
            except Exception as e:
                print("widget: Ev arka ucu yüklenemedi:", repr(e))
                self._ev = QObject(self)
        return self._ev

    ev = Property(QObject, _ev_al, constant=True)

    # ── Veri ───────────────────────────────────────────────────
    @staticmethod
    def _anahtar(kaynak, secenek):
        return kaynak + "|" + json.dumps(secenek or {}, sort_keys=True, ensure_ascii=False)

    def _disk_yolu(self, anahtar):
        return os.path.join(ONBELLEK, hashlib.sha1(anahtar.encode("utf-8")).hexdigest()[:20] + ".json")

    @Slot(str, "QVariant", result=str)
    def iste(self, kaynak, secenek):
        if hasattr(secenek, "toVariant"):
            secenek = secenek.toVariant()
        secenek = secenek if isinstance(secenek, dict) else {}
        anahtar = self._anahtar(kaynak, secenek)
        sure, diske = SURELER.get(kaynak, (300, False))
        k = self._veri.get(anahtar)
        if k is None and diske:
            try:
                with open(self._disk_yolu(anahtar), encoding="utf-8") as f:
                    k = json.load(f)
                self._veri[anahtar] = k
                self._surum += 1
                QTimer.singleShot(0, self.surumDegisti.emit)
            except (OSError, ValueError):
                k = None
        if anahtar in self._suren:
            return anahtar
        # Hatalı istek kısa sürede tekrar denenir ama her saniye değil
        if k is not None and time.time() - k.get("t", 0) < (min(sure, 120) if k.get("hata") else sure):
            return anahtar
        is_ = self._is(kaynak, secenek)
        if is_ is None:
            return anahtar
        self._suren.add(anahtar)

        def calis():
            try:
                v, hata = is_(), False
            except Exception as e:
                print(f"widget: {kaynak} alınamadı:", repr(e))
                v, hata = None, True
            self._geldi.emit(anahtar, v, hata)
        threading.Thread(target=calis, daemon=True).start()
        return anahtar

    def _is(self, kaynak, o):
        islevler = {"hava": _hava, "havaKalitesi": _hava_kalitesi, "konum": _konum, "doviz": _doviz, "kripto": _kripto,
                    "borsa": _borsa, "namaz": _namaz, "tatiller": _tatiller, "saatler": _saatler, "muzik": _muzik,
                    "disk": _disk, "sonDosyalar": _son_dosyalar, "yedek": _yedek, "klasorler": _klasorler,
                    "odak": _odak}
        if kaynak in islevler:
            return lambda: islevler[kaynak](o)
        if kaynak == "sistem":
            return self._olcer.olc
        if kaynak == "fotolar":
            return lambda: _fotolar(o, self._foto)
        if kaynak == "pano":
            return lambda: self._pano.oku(o)
        return None

    @Slot(str, object, bool)
    def _yerlestir(self, anahtar, v, hata):
        self._suren.discard(anahtar)
        eski = self._veri.get(anahtar)
        if hata or v is None:
            if eski:                       # son iyi veri kalır; yalnızca yeniden deneme zamanı ertelenir
                eski["t"], eski["hata"] = time.time(), True
                return
            self._veri[anahtar] = {"v": {}, "t": time.time(), "hata": True}
        else:
            self._veri[anahtar] = {"v": v, "t": time.time(), "hata": False}
            if SURELER.get(anahtar.split("|", 1)[0], (0, False))[1]:
                try:
                    os.makedirs(ONBELLEK, exist_ok=True)
                    with open(self._disk_yolu(anahtar), "w", encoding="utf-8") as f:
                        json.dump(self._veri[anahtar], f, ensure_ascii=False)
                except (OSError, TypeError):
                    pass
        self._surum += 1
        self.surumDegisti.emit()

    @Slot(str, "QVariant", result=str)
    def anahtar(self, kaynak, secenek):
        """Ağa gitmeden anahtar (gizli widget son veriyi gösterebilsin; disk önbelleği yüklenir)."""
        if hasattr(secenek, "toVariant"):
            secenek = secenek.toVariant()
        secenek = secenek if isinstance(secenek, dict) else {}
        a = self._anahtar(kaynak, secenek)
        if a not in self._veri and SURELER.get(kaynak, (0, False))[1]:
            try:
                with open(self._disk_yolu(a), encoding="utf-8") as f:
                    self._veri[a] = json.load(f)
                self._surum += 1
                QTimer.singleShot(0, self.surumDegisti.emit)
            except (OSError, ValueError):
                pass
        return a

    @Slot(str, result="QVariant")
    def al(self, anahtar):
        k = self._veri.get(anahtar)
        return k["v"] if k else {}

    @Slot(str, result=bool)
    def hatali(self, anahtar):
        k = self._veri.get(anahtar)
        return bool(k and k.get("hata"))

    @Slot(str, result=float)
    def zamani(self, anahtar):
        k = self._veri.get(anahtar)
        return k["t"] * 1000 if k else 0

    @Slot(str)
    def yenile(self, kaynak):
        """Bir kaynağın tüm önbelleğini bayat say (ör. kullanıcı 'Yenile' dedi)."""
        for a, k in self._veri.items():
            if a.startswith(kaynak + "|"):
                k["t"] = 0
        self._surum += 1
        self.surumDegisti.emit()

    # ── Eylemler ───────────────────────────────────────────────
    @Slot(str, str)
    def muzik(self, oyuncu, komut):
        if komut not in ("play-pause", "next", "previous", "play", "pause") or not shutil.which("playerctl"):
            return

        anahtar = self._anahtar("muzik", {})

        def is_():
            try:
                subprocess.run(["playerctl"] + (["-p", oyuncu] if oyuncu else []) + [komut], capture_output=True, timeout=3)
                time.sleep(0.25)
                self._geldi.emit(anahtar, _muzik({}), False)
            except (OSError, subprocess.TimeoutExpired):
                self._geldi.emit(anahtar, None, True)
        self._suren.add(anahtar)
        threading.Thread(target=is_, daemon=True).start()

    @Slot()
    def panoTemizle(self):
        self._pano.temizle()
        self.yenile("pano")

    @Slot(str, result=bool)
    def varMi(self, yol):
        if yol.startswith("file://"):
            yol = QUrl(yol).toLocalFile()
        return os.path.exists(yol)
