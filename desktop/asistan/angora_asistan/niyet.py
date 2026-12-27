"""Yerel komut eşleme: modelsiz, anında, hiçbir veri dışarı gitmeden Türkçe isteği bir araç çağrısına çevirir.

Model kapalıyken asistanın tek beyni budur; model açıkken de önce buna bakılır: basit komutlar (Wi‑Fi'yi kapat,
sesi yüzde 40 yap, 5 dakikalık zamanlayıcı) modeli hiç uyandırmaz, bilgisayar yorulmaz.

coz(metin, simdi=None) → Niyet ya da None (anlaşılmadı: model varsa modele gider).
"""
import datetime as dt
import re
from dataclasses import dataclass, field

SAYILAR = {"sıfır": 0, "bir": 1, "iki": 2, "üç": 3, "dört": 4, "beş": 5, "altı": 6, "yedi": 7, "sekiz": 8,
           "dokuz": 9, "on": 10, "on beş": 15, "yirmi": 20, "otuz": 30, "kırk": 40, "kırk beş": 45, "elli": 50,
           "altmış": 60, "yetmiş": 70, "seksen": 80, "doksan": 90, "yüz": 100}
_SAYI_DESEN = "|".join(sorted((re.escape(k) for k in SAYILAR), key=len, reverse=True))
BIRIM_SN = {"saniye": 1, "sn": 1, "dakika": 60, "dk": 60, "saat": 3600}


@dataclass
class Niyet:
    arac: str
    arg: dict = field(default_factory=dict)
    model_gerekir: bool = False      # metin işi (özet/çeviri): araç veriyi getirir, yorumu model yapar


def kucult(s):
    """Türkçe küçük harf (I → ı, İ → i), fazla boşluk ve sondaki noktalama atılır."""
    s = s.replace("I", "ı").replace("İ", "i").lower()
    s = s.replace("’", "'").replace("‘", "'")
    s = re.sub(r"[?!.,;:]+$", "", s.strip())
    s = re.sub(r"\s+", " ", s)
    return s


def sayi(s):
    """'40', 'yüzde kırk', 'on beş' → int; bulunamazsa None."""
    s = s.strip()
    m = re.search(r"\d+", s)
    if m:
        return int(m.group())
    m = re.search(rf"\b({_SAYI_DESEN})\b", s)
    return SAYILAR[m.group(1)] if m else None


# ── Süre ve zaman ───────────────────────────────────────────────
_SURE = re.compile(rf"(\d+(?:[.,]\d+)?|{_SAYI_DESEN}|yarım)(\s+buçuk)?\s*(saniye|sn|dakika|dk|saat)(?:lık|lik|luk|lük)?\b")


def sure_sn(metin):
    """'5 dakika', 'bir buçuk saat', 'yarım saat', '1 saat 20 dakika' → saniye; yoksa None."""
    toplam, bulundu = 0.0, False
    for m in _SURE.finditer(metin):
        ham, bucuk, birim = m.group(1), m.group(2), m.group(3)
        if ham == "yarım":
            deger = 0.5
        elif ham[0].isdigit():
            deger = float(ham.replace(",", "."))
        else:
            deger = float(SAYILAR[ham])
        if bucuk or re.match(r"\s*buçuk", metin[m.end():]):
            deger += 0.5
        toplam += deger * BIRIM_SN[birim]
        bulundu = True
    return int(toplam) if bulundu and toplam > 0 else None


_SAAT = re.compile(r"\bsaat\s*(\d{1,2})(?:[:.](\d{2}))?|\b(\d{1,2})[:.](\d{2})\b|\b(\d{1,2})\s*'?(?:de|da|te|ta)\b")


def zaman_coz(metin, simdi=None):
    """Hatırlatıcı zamanı: 'X dakika sonra', 'yarın saat 9'da', 'saat 15:30'da', 'akşam 8'de' → datetime; yoksa None."""
    simdi = simdi or dt.datetime.now()
    if re.search(r"\bsonra\b", metin):
        s = sure_sn(metin)
        if s:
            return simdi + dt.timedelta(seconds=s)
    m = _SAAT.search(metin)
    if not m:
        if "yarın" in metin:
            return (simdi + dt.timedelta(days=1)).replace(hour=9, minute=0, second=0, microsecond=0)
        return None
    if m.group(1):
        sa, dk = int(m.group(1)), int(m.group(2) or 0)
    elif m.group(3):
        sa, dk = int(m.group(3)), int(m.group(4))
    else:
        sa, dk = int(m.group(5)), 0
    if re.search(r"\b(akşam|öğleden sonra|gece)\b", metin) and sa < 12:
        sa += 12
    if sa > 23 or dk > 59:
        return None
    hedef = simdi.replace(hour=sa, minute=dk, second=0, microsecond=0)
    if "yarın" in metin:
        hedef += dt.timedelta(days=1)
    elif hedef <= simdi:
        # "saat 9'da" dendi ve saat geçtiyse: 12 saatlik okumayla bugün akşam, o da geçtiyse yarın
        if sa < 12 and hedef + dt.timedelta(hours=12) > simdi and not re.search(r"\bsabah\b", metin):
            hedef += dt.timedelta(hours=12)
        else:
            hedef += dt.timedelta(days=1)
    return hedef


# ── Ayarlar ─────────────────────────────────────────────────────
_AC = r"(aç|açar mısın|açsana|aktif et|etkinleştir|başlat|devreye al)"
_KAPAT = r"(kapat|kapa|kapatır mısın|kapatsana|devre dışı bırak|pasif et|durdur)"
AYAR_ADLARI = {
    "wifi": r"\b(wi-?fi|wifi|vay ?fay|kablosuz( ağ)?)",
    "bluetooth": r"\b(bluetooth|blutut|blutuf|bluetut)",
    "karanlik_kip": r"\b(karanlık|koyu|gece) ?(kip|mod|modu|kipi|tema|temayı|görünüm)",
    "rahatsiz_etme": r"\brahatsız etme",
}


def _ac_kapat(m):
    if re.search(_KAPAT, m):
        return "kapat"
    if re.search(_AC, m):
        return "ac"
    return None


def _ayar(m):
    for ad, desen in AYAR_ADLARI.items():
        if re.search(desen, m):
            yon = _ac_kapat(m)
            if ad == "karanlik_kip" and yon is None and re.search(r"\b(geç|getir|yap|olsun)\b", m):
                yon = "ac"
            if yon:
                return Niyet("ayar_degistir", {"ayar": ad, "deger": yon})
    if re.search(r"\b(aydınlık|açık renk|beyaz) ?(kip|mod|modu|kipi|tema|temaya|görünüm)", m) and \
            re.search(r"\b(geç|getir|yap|olsun|aç)\b", m):
        return Niyet("ayar_degistir", {"ayar": "karanlik_kip", "deger": "kapat"})
    if re.search(r"\b(sessize al|sesi kapat|sesi kes|sustur)", m):
        return Niyet("ayar_degistir", {"ayar": "ses", "deger": "kapat"})
    # Parlaklık ve ses: sayı ya da yön
    for ad, desen in (("parlaklik", r"\b(parlaklı[gğk]\w*|ekran ışığı\w*)"), ("ses", r"\bses(i|in|ini|e)?\b")):
        if not re.search(desen, m):
            continue
        if ad == "ses" and re.search(r"\b(sessize al|sesi kapat|sesi kes|sustur)\b", m):
            return Niyet("ayar_degistir", {"ayar": "ses", "deger": "kapat"})
        if ad == "ses" and re.search(r"\bsesi aç\b", m) and sayi(m) is None:
            return Niyet("ayar_degistir", {"ayar": "ses", "deger": "ac"})
        n = sayi(m)
        if n is not None and re.search(r"(yüzde|%|\byap\b|\bayarla\b|\bgetir\b|\bçek\b|\bolsun\b|\d)", m):
            return Niyet("ayar_degistir", {"ayar": ad, "deger": max(0, min(100, n))})
        if re.search(r"\b(art[ıt]?ır|arttır|yükselt|aç|fazla|açar mısın)", m):
            return Niyet("ayar_degistir", {"ayar": ad, "deger": "arttir"})
        if re.search(r"\b(azalt|düşür|kıs|az\b|alçalt)", m):
            return Niyet("ayar_degistir", {"ayar": ad, "deger": "azalt"})
    return None


# ── Hava durumu ─────────────────────────────────────────────────
_GUN_AD = ["pazartesi", "salı", "çarşamba", "perşembe", "cuma", "cumartesi", "pazar"]
_YER_DEGIL = {"bugün", "yarın", "şimdi", "şu", "an", "dışarı", "bura", "hafta", "sonu", "bana", "söyle", "ne", "nasıl",
              "acaba", "akşam", "sabah", "gece", "öğlen", "günü", "peki", "orada", "ora", "evde", "ve", "için"} | set(_GUN_AD)


def _hava(m, simdi=None):
    if not (re.search(r"\bhava(lar)? (durumu|nasıl|kaç derece|soğuk mu|sıcak mı|raporu|yarın|bugün)", m)
            or re.search(r"\b(yağmur|kar) (yağacak|yağıyor|var) ?m[ıi]", m) or re.search(r"\bkaç derece$", m)):
        return None
    gun = 1 if re.search(r"\byarın", m) else 0
    for i, ad in enumerate(_GUN_AD):
        if re.search(rf"\b{ad}\b", m):
            gun = (i - (simdi or dt.datetime.now()).weekday()) % 7
    yer = ""
    y = re.search(r"\b([a-zçğıöşüâ]{2,})'?(?:da|de|ta|te)\b", m) or \
        re.search(r"^(?:(?:bugün|yarın)\s+)?([a-zçğıöşüâ]{2,})(?:'?(?:nın|nin|nun|nün|ın|in|un|ün))? hava\b", m)
    if y and y.group(1) not in _YER_DEGIL:
        yer = y.group(1)[0].replace("i", "İ").replace("ı", "I").upper() + y.group(1)[1:]
    return Niyet("hava", {"yer": yer, "gun": gun})


# Sesli sohbeti bitiren sözler (yalnız tek başına söylenince: "müziği kapat" bir komuttur)
_BITIR = re.compile(r"^(çok )?(teşekkür(ler| ederim)?|sağ ?ol(un)?|eyvallah|kapat|kapan|tamam(dır)?|yeter(li)?|bu kadar|"
                    r"görüşürüz|hoşça ?kal|güle güle|yok|hayır|boş ?ver|iptal|vazgeç(tim)?)"
                    r"( (çok )?(teşekkür(ler| ederim)?|sağ ?ol|kuzgun|bu kadar|yeter(li)?|kapat|kapan|görüşürüz))*$")


def bitirme_mi(metin):
    return bool(_BITIR.match(re.sub(r"[.,!?;:]+", "", kucult(metin or "")).strip()))


# ── Klasör toplama ve geri alma ─────────────────────────────────
# Cümlenin TAMAMI kalıba uymalı: "masaüstü bilgisayar topla", "masaüstü resmini düzenle", "masaüstümü toplama" uymaz.
_SADE = str.maketrans("çğıöşüâîû", "cgiosuaiu")
_ON = r"(?:(?:hadi|haydi|simdi|hemen|bana|benim|bi|bir|bir zahmet|su|artik|lutfen|sen|tum|butun) )*"
_YER = (r"(?:(?P<masa>masa ?ustu(?:mu|nu|muzu|m|nuzu)?(?: klasoru(?:mu|nu))?|masa ?ustu(?:m|n|muz)?de?ki)"
        r"|(?P<ind>indirilenler(?:i|imi|in)?(?: klasoru(?:mu|nu))?|indirdiklerimi|indirilenlerdeki"
        r"|indirilenler klasorundeki|indirilen(?=(?: her)? (?:dosya|sey))|indirme(?:ler)? klasoru(?:mu|nu)))")
_NESNE = (r"(?: (?:dosya(?:lar)?(?:i|imi|ini)?|her ?seyi|seyleri|simgeleri|ikonlari|daginikligi|karisikligi|kalabaligi))?"
          r"(?: (?:cok |iyice |yine )?(?:daginik|karisik|karman corman|darmadagin(?:ik)?|doldu)(?: olmus| oldu)?)?"
          r"(?: (?:bir|bi|biraz|guzelce|hemen|simdi|lutfen|benim icin|(?:tur(?:un|lerin)e|cesidine) gore|klasorlere))*")
_EMIR_A = r"(?:r m[iu]s[iu]n(?:[iu]z)?|sana|yiver(?:sene)?|yabilir m[iu]s[iu]n(?:[iu]z)?|yalim|yin|mani istiyorum|mak istiyorum)?"
_EMIR_E = r"(?:r misin(?:iz)?|sene|yiver(?:sene)?|yebilir misin(?:iz)?|yelim|yin|meni istiyorum|mek istiyorum)?"
_FIIL = (rf"(?:derle )?(?:(?:topla|toparla){_EMIR_A}|(?:duzenle|temizle|tertiple|derle){_EMIR_E}"
         r"|(?:duzene (?:sok|koy)|ayir|siniflandir)(?:ar misin|ir misin|sana|sene)?|organize (?:et(?:sene)?|eder misin)"
         r"|(?:duzenli|derli toplu|toplu) (?:hale getir|yap)(?:ir misin|ar misin|sana|sene)?)")
_TOPLA = re.compile(rf"{_ON}{_YER}{_NESNE} {_FIIL}")
_GERI_AL = re.compile(
    rf"{_ON}(?:(?:son )?(?:yaptigin(?:i)?|yaptiklarini|islemi|toplamayi|duzenlemeyi|degisikligi|degisiklikleri|bunu|onu|hepsini) )?"
    r"geri al(?:ir misin|sana|iver)?"
    r"|(?:masa ?ustu(?:mu|nu)|indirilenleri(?:mi)?|(?:her ?seyi|dosyalari(?:mi)?)) eski (?:haline|yerine) "
    r"(?:getir|dondur|koy)(?:ir misin|ur musun|ar misin|sene|sana)?")
_ISLEMLER = re.compile(
    rf"{_ON}(?:(?:son|geri alinabilir) (?:yaptigin )?islemler(?:i|in)?(?: listesi(?:ni)?)?(?: (?:goster|listele|neler|ac))?"
    r"|islem (?:gecmisi|listesi)(?:ni)?(?: (?:goster|ac))?|neleri? geri alabilir(?:im|sin)|ne geri alabilirim)")


def _sade(m):
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9 ]", " ", m.replace("'", "").translate(_SADE))).strip()


def _topla(m):
    s = re.sub(r" lutfen$", "", _sade(m))
    t = _TOPLA.fullmatch(s)
    if t:
        return Niyet("klasor_topla", {"yer": "masaustu" if t.group("masa") else "indirilenler"})
    if _GERI_AL.fullmatch(s):
        return Niyet("geri_al", {})
    return Niyet("son_islemler", {}) if _ISLEMLER.fullmatch(s) else None


_EVET = {"evet", "uygula", "onayla", "onayliyorum", "uygulayabilirsin", "uygulayin"}
_HAYIR = {"hayir", "vazgec", "vazgectim", "iptal", "istemiyorum", "istemem", "uygulama", "bosver", "yapma", "dur", "kalsin"}
_BELIRSIZ = {"tamam", "olur", "peki", "yap", "tabii", "tabi", "ok", "aynen"}
_SUS = {"kuzgun", "lutfen", "hadi", "plani", "et", "bos", "ver", "yok"}


def plan_yaniti(metin):
    """Ekranda plan varken verilen kısa karşılık: 'evet' | 'hayir' | 'belirsiz' | None (başka bir söz).
    Onay için açık bir sözcük gerekir; tek yabancı sözcük ("evet ama…") onayı bozar."""
    s = _sade(kucult(metin or "")).split()
    k = set(s) - _SUS
    if not s or k - _EVET - _HAYIR - _BELIRSIZ:
        return None
    if k & _HAYIR or "bos ver" in " ".join(s):
        return "hayir"
    return "evet" if k & _EVET else "belirsiz" if k else None


# ── Ana çözümleyici ─────────────────────────────────────────────
def coz(metin, simdi=None):
    m = kucult(metin)
    if not m:
        return None
    m = re.sub(r"^(kuzgun|hey kuzgun|kuzgun,)\s*,?\s*", "", m)
    m = re.sub(r"\s*(lütfen|rica etsem|bakar mısın)$", "", m)

    t = _topla(m)
    if t:
        return t

    # Güç (onay ister; kapatmayı uygulama kapatmaktan ayır: "bilgisayarı/sistemi kapat")
    if re.search(r"\b(bilgisayarı|sistemi|pc'?yi|makineyi)\s+(kapat|kapa)", m) or m in ("kapat bilgisayarı",):
        return Niyet("guc", {"islem": "kapat"})
    if re.search(r"\b(yeniden başlat|restart|reboot)", m) and not re.search(r"\b(uygulama|programı)\b", m):
        return Niyet("guc", {"islem": "yeniden_baslat"})
    if re.search(r"\boturumu? kapat|çıkış yap\b", m):
        return Niyet("guc", {"islem": "oturum_kapat"})
    if re.search(r"\b(uyku moduna|uyut|uykuya al|bilgisayarı uyut)", m):
        return Niyet("guc", {"islem": "uyku"})

    # Zamanlayıcı
    if re.search(r"\b(zamanlayıcı|sayaç|geri sayım|kronometre kur|alarm kur)", m) or \
            (re.search(r"\bsonra\b", m) and re.search(r"\b(haber ver|uyar|çal|söyle)\b", m)
             and not re.search(r"hatırlat", m)):
        s = sure_sn(m)
        if s:
            etiket = ""
            e = re.search(r"\b(\w+) için\b", m)
            if e and e.group(1) not in ("zamanlayıcı", "sayaç"):
                etiket = e.group(1)
            return Niyet("zamanlayici_kur", {"sure_sn": s, "etiket": etiket})
        if re.search(r"\b(iptal|kapat|durdur)\b", m):
            return Niyet("zamanlayici_iptal", {})
        return None

    # Hatırlatıcı
    if re.search(r"hatırlat", m):
        z = zaman_coz(m, simdi)
        icerik = re.sub(r"\b(bana|bunu|lütfen)\b", " ", m)
        icerik = re.sub(r"\b(yarın|bugün|sabah|akşam|öğleden sonra|gece)\b", " ", icerik)
        icerik = _SAAT.sub(" ", icerik)
        icerik = _SURE.sub(" ", icerik)
        icerik = re.sub(r"\b(sonra|saat|için|diye)\b", " ", icerik)
        icerik = re.sub(r"\s*(hatırlatır mısın|hatırlatsana|hatırlat\w*)\s*$", "", icerik.strip())
        icerik = re.sub(r"^\s*('?(de|da|te|ta|ye|ya)\b)?", "", icerik)
        icerik = re.sub(r"\s+", " ", icerik).strip(" '")
        icerik = re.sub(r"(yı|yi|yu|yü|ı|i|u|ü)$", "", icerik) if icerik.endswith(("mayı", "meyi")) else icerik
        if z and icerik:
            return Niyet("hatirlatici_kur", {"metin": icerik, "zaman": z.strftime("%Y-%m-%dT%H:%M")})
        return None

    a = _ayar(m)
    if a:
        return a

    # Ekran görüntüsü
    if re.search(r"ekran (görüntüsü|resmi|fotoğrafı)", m):
        kip = "bolge" if re.search(r"\b(bölge|alan|seç)", m) else "pencere" if "pencere" in m else "tam"
        return Niyet("ekran_goruntusu", {"kip": kip})

    h = _hava(m, simdi)
    if h:
        return h

    # Sistem bilgisi
    if re.search(r"\b(pil|batarya|şarj)\w*", m) and not re.search(r"\b(tasarruf|ayar)", m):
        return Niyet("sistem_bilgisi", {"konu": "pil"})
    if re.search(r"\b(disk|depolama|boş alan|ne kadar yer)", m):
        return Niyet("sistem_bilgisi", {"konu": "disk"})
    if re.search(r"\bgüncelleme", m) and not re.search(r"\b(yükle|kur)\b", m):
        return Niyet("sistem_bilgisi", {"konu": "guncelleme"})
    if re.search(r"\b(bellek|ram)\b", m):
        return Niyet("sistem_bilgisi", {"konu": "bellek"})
    if re.search(r"\bsaat kaç|\bsaati söyle|\bbugün (günlerden ne|ayın kaçı|ne günü)|\btarih ne|\bhangi gündeyiz", m):
        return Niyet("tarih_saat", {})

    # Pano (yorumu model yapar)
    if re.search(r"\bpano(daki|yu|dakini|dakı)?\b|kopyaladığım", m):
        if re.search(r"çevir", m):
            d = re.search(r"\b(ingilizce|türkçe|almanca|fransızca|ispanyolca|rusça|arapça)", m)
            return Niyet("pano_oku", {"islem": "cevir", "dil": d.group(1) if d else "ingilizce"}, model_gerekir=True)
        return Niyet("pano_oku", {"islem": "ozetle"}, model_gerekir=True)

    # Paket kur (onay ister)
    k = re.match(r"^(.+?)\s+(paketini|programını|uygulamasını)?\s*(kur|yükle)(ur musun|ür müsün|sene)?$", m)
    if k and not re.search(r"\b(güncelleme|zamanlayıcı|hatırlatıcı)", m):
        return Niyet("paket_kur", {"paket": _ek_at(k.group(1))})

    # Dosya sil (onay ister; çöpe taşınır)
    s = re.match(r"^(.+?)\s+(dosyasını|klasörünü|belgesini)\s+sil$", m)
    if s:
        return Niyet("dosya_sil", {"yol": s.group(1).strip()})

    # Dosya ara
    d = re.match(r"^(.+?)\s+(dosyasını|dosyalarını|belgesini|belgelerini|klasörünü)\s+(bul|ara|göster)", m) or \
        re.match(r"^(?:dosya|belge) (?:ara|bul)\s*:?\s*(.+)$", m)
    if d:
        return Niyet("dosya_ara", {"sorgu": d.group(1).strip()})

    # Uygulama aç
    u = re.match(r"^(.+?)\s*(uygulamasını|programını)?\s+(aç|başlat|çalıştır)(ar mısın|sana|ır mısın)?$", m)
    if u:
        return Niyet("uygulama_ac", {"ad": _ek_at(u.group(1))})
    return None


def _ek_at(s):
    """'firefox'u' → 'firefox', 'hesap makinesini' → 'hesap makinesi', 'müziği' → 'müzik'."""
    s = s.strip()
    s = re.sub(r"'\w+$", "", s)
    for ek, yerine in (("nesini", "nesi"), ("sini", "si"), ("sını", "sı"), ("sunu", "su"), ("sünü", "sü"),
                       ("ğı", "k"), ("ği", "k"), ("ğu", "k"), ("ğü", "k")):
        if s.endswith(ek) and len(s) > len(ek) + 2:
            return s[: -len(ek)] + yerine
    for ek in ("nı", "ni", "nu", "nü", "yı", "yi", "yu", "yü"):
        if s.endswith(ek) and len(s) > 4:
            return s[: -len(ek)]
    return s
