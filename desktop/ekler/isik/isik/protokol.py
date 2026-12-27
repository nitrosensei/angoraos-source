"""Mystic Light paketleri. Yalnız bayt hesabı: aygıta dokunmaz, donanımsız sınanır.

Protokol bilgisi OpenRGB'den (GPL-2.0-or-later): MSIMotherboard112/162/185/761Controller.

Paketin son baytı "kalıcı belleğe yaz" bayrağıdır. Bu uygulama onu HİÇBİR ZAMAN 1 yapmaz: MS-7C56'da kaydetme
sonrası ışıkları tamamen kaybolan kart bildirildi (OpenRGB #3536). Ayar bilgisayarda saklanır, oturum açılınca
yeniden gönderilir."""
import re

from .kartlar import KART_162, KART_185, KART_761, TANINAN

AILELER = (185, 162, 112)               # 0x52 raporunun boyu
KURULUM_BOY = 290                       # en yeni aile: 0x50 raporu

YER = {
    185: {"JRGB1": 1, "JPIPE1": 11, "JPIPE2": 21, "JRAINBOW1": 31, "JRAINBOW2": 42, "JCORSAIR": 53, "JRAINBOW3": 53,
          "ONBOARD": 74, "JRGB2": 174},
    162: {"JRGB1": 1, "JRAINBOW1": 11, "JCORSAIR": 21, "ONBOARD": 41, "JRAINBOW2": 141, "JRGB2": 151},
    112: {"JRGB1": 1, "JRAINBOW1": 11, "JCORSAIR": 21, "ONBOARD": 41},
}
LEDLER = {185: [84 + 10 * i for i in range(9)], 162: [51 + 10 * i for i in range(10)], 112: [51 + 10 * i for i in range(6)]}
SIRA_761 = ["JARGB1", "JARGB2", "JARGB3", "JAF", "JPIPE1", "JPIPE2", "JPIPE3", "JPIPE4", "JPIPE5", "JRGB1", "JRGB2"]
SATIR_761 = 18

BOLGE_ADI = {"JRGB1": "RGB başlığı 1", "JRGB2": "RGB başlığı 2", "JRAINBOW1": "ARGB başlığı 1", "JRAINBOW2": "ARGB başlığı 2",
             "JRAINBOW3": "ARGB başlığı 3", "JCORSAIR": "Corsair başlığı", "JPIPE1": "Kapak ışığı 1", "JPIPE2": "Kapak ışığı 2",
             "JPIPE3": "M.2 kapağı", "ONBOARD": "Anakart ışıkları", "JAF": "Fan başlığı (JAF)", "JARGB1": "ARGB başlığı 1",
             "JARGB2": "ARGB başlığı 2", "JARGB3": "ARGB başlığı 3", "RAM": "Bellek (RAM)"}

# kimlik: (ad, renk seçilebilir, gökkuşağı seçilebilir, {aile: mod numarası})
ETKILER = {
    "sabit": ("Sabit", 1, 0, {185: 1, 162: 1, 112: 1, 761: 2}),
    "nefes": ("Nefes", 1, 0, {185: 2, 162: 2, 112: 2, 761: 4}),
    "yanson": ("Yanıp sönme", 1, 1, {185: 3, 162: 3, 112: 3}),
    "cift": ("Çift yanıp sönme", 1, 1, {185: 4, 162: 4, 112: 4}),
    "simsek": ("Şimşek", 1, 0, {185: 5, 162: 5, 112: 5, 761: 6}),
    "dalga": ("Gökkuşağı dalgası", 0, 1, {185: 26, 162: 26, 112: 26, 761: 1}),
    "halka": ("Renk halkası", 0, 1, {185: 15, 162: 15, 112: 15, 761: 5}),
    "gecis": ("Renk geçişi", 0, 1, {185: 22, 162: 22, 112: 22}),
    "meteor": ("Meteor", 1, 1, {185: 7, 162: 7, 112: 7, 761: 8}),
    "ciftmeteor": ("Çift meteor", 0, 1, {185: 17, 162: 17, 112: 17}),
    "renkdalga": ("Renk dalgası", 1, 1, {185: 23, 162: 23, 112: 23}),
    "nabiz": ("Renk nabzı", 1, 1, {185: 21, 162: 21, 112: 21}),
    "kayan": ("Kayan ışık", 1, 0, {185: 24, 162: 24, 112: 24}),
    "vizor": ("Vizör", 1, 1, {185: 27, 162: 27, 112: 27}),
    "yigin": ("Yığılma", 1, 1, {185: 36, 162: 8, 112: 8}),
    "gezegen": ("Gezegen", 0, 1, {185: 16, 162: 16, 112: 16}),
    "enerji": ("Enerji", 0, 1, {185: 18, 162: 18, 112: 18}),
    "saat": ("Saat", 0, 1, {185: 20, 162: 20, 112: 20}),
    "ates": ("Ateş", 0, 1, {185: 38, 761: 3}),
}
GORUNUM = {"etki": "sabit", "hiz": 1, "parlaklik": 10, "gokkusagi": False, "renk": "#0A84FF"}
# esitle: bütün bölgeler "genel" görünümü kullanır; kapalıysa bölgenin kendi görünümü (yoksa yine genel) geçerlidir
VARSAYILAN = {"acik": True, "esitle": True, "genel": GORUNUM, "bolgeler": {}, "oturumda": True, "izin": []}


class Kart:
    """Tanınan bir denetleyici. durum: "bilinen" | "bilinmeyen" (kullanıcı izin vermeden yazılmaz)."""

    def __init__(self, aile, pid, ad, bolgeler, led=0, en_az=0, bilinen=True):
        self.aile, self.pid, self.ad, self.bolgeler = aile, pid, ad, list(bolgeler)
        self.led, self.en_az, self.bilinen = led, en_az, bilinen

    @property
    def kimlik(self):
        return f"{self.pid:04X}" if self.pid != 0x0076 else self.ad


def rapor_boylari(tanim):
    """HID rapor tanımından özellik (feature) raporlarının boyu: {rapor no: bayt, numara dahil}. Aygıta yazmadan tanıma."""
    boylar, i, kimlik, bit, adet = {}, 0, 0, 0, 0
    while i < len(tanim):
        on = tanim[i]
        if on == 0xFE:                                   # uzun öge
            i += 3 + (tanim[i + 1] if i + 1 < len(tanim) else 0)
            continue
        n = (0, 1, 2, 4)[on & 3]
        deger = int.from_bytes(tanim[i + 1:i + 1 + n], "little")
        etiket = on & 0xFC
        if etiket == 0x84:
            kimlik = deger
        elif etiket == 0x74:
            bit = deger
        elif etiket == 0x94:
            adet = deger
        elif etiket == 0xB0:
            boylar[kimlik] = boylar.get(kimlik, 0) + bit * adet
        i += 1 + n
    return {k: (b + 7) // 8 + 1 for k, b in boylar.items()}


def aile_bul(boylar):
    """Rapor boylarından aile; bilinmeyen boyda None (o aygıta hiç yazılmaz)."""
    if 0x52 in boylar:
        return boylar[0x52] if boylar[0x52] in AILELER else None
    return 761 if boylar.get(0x50) == KURULUM_BOY else None


def kart_bul(aile, vid, pid, seri, anakart):
    """anakart: BIOS'un verdiği kart adı ("MPG B550 GAMING PLUS (MS-7C56)")."""
    if (vid, pid) == (0x0DB0, 0x0076) and aile != 761 and re.match(r"[0-9A-Fa-f]{4}", seri or ""):
        pid = int(seri[:4], 16)                          # ortak numaralı kartlarda asıl numara seri numarasının başındadır
    if aile == 761:
        b = KART_761.get(anakart)
        return Kart(761, pid, anakart, (b or "JAF JARGB1 JARGB2 JARGB3").split(), bilinen=b is not None)
    if aile == 185:
        k = KART_185.get(pid)
        if k:
            return Kart(185, pid, k[4], k[1].split(), k[0], k[3])
        return Kart(185, pid, anakart, "JRGB1 JRAINBOW1 JRAINBOW2 ONBOARD".split(), 6, bilinen=False)
    if aile == 162:
        k = KART_162.get(pid)
        if k:
            return Kart(162, pid, k[2], k[1].split(), k[0])
        return Kart(162, pid, anakart, "JRGB1 JRAINBOW1 ONBOARD".split(), 6, bilinen=False)
    if aile == 112:
        return Kart(112, pid, anakart, "JRGB1 JRAINBOW1 JCORSAIR ONBOARD".split(), 6, bilinen=pid in TANINAN)
    return None


def etkiler(aile):
    return [k for k, e in ETKILER.items() if aile in e[3]]


def rgb(s):
    return tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)) if re.fullmatch(r"#[0-9A-Fa-f]{6}", s or "") else (255, 255, 255)


def gorunum_duzelt(g):
    s = dict(GORUNUM)
    if not isinstance(g, dict):
        return s
    if isinstance(g.get("etki"), str) and g["etki"] in ETKILER:
        s["etki"] = g["etki"]
    for k, en in (("hiz", 2), ("parlaklik", 10)):
        if isinstance(g.get(k), int) and not isinstance(g[k], bool):
            s[k] = min(en, max(0, g[k]))
    if isinstance(g.get("gokkusagi"), bool):
        s["gokkusagi"] = g["gokkusagi"]
    if isinstance(g.get("renk"), str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", g["renk"]):
        s["renk"] = g["renk"].upper()
    return s


def ayar_duzelt(a):
    """Dosyadan gelen ayarı güvenli aralığa getirir; tanınmayan alan atılır."""
    a = a if isinstance(a, dict) else {}
    s = {k: a[k] if isinstance(a.get(k), bool) else VARSAYILAN[k] for k in ("acik", "esitle", "oturumda")}
    s["genel"] = gorunum_duzelt(a.get("genel"))
    b = a.get("bolgeler")
    s["bolgeler"] = {k: gorunum_duzelt(v) for k, v in b.items() if k in BOLGE_ADI} if isinstance(b, dict) else {}
    s["izin"] = [x for x in a["izin"] if isinstance(x, str)][:20] if isinstance(a.get("izin"), list) else []
    return s


def gorunum(ayar, bolge):
    return ayar["genel"] if ayar["esitle"] else ayar["bolgeler"].get(bolge, ayar["genel"])


def coz(kart, ayar, b):
    """Bölgenin görünümü → (mod, hız, parlaklık, gökkuşağı mı, renk). Kapalı: siyah sabit renk (kapatma modu değil)."""
    if not ayar["acik"]:
        return ETKILER["sabit"][3][kart.aile], 0, 0, False, (0, 0, 0)
    g = gorunum(ayar, b)
    e = ETKILER[g["etki"]]
    if kart.aile not in e[3]:
        e = ETKILER["sabit"]
    return e[3][kart.aile], g["hiz"], g["parlaklik"], bool(e[2] and (g["gokkusagi"] or not e[1])), rgb(g["renk"])


def ayar_cikar(kart, p):
    """Karttan okunan paketteki şimdiki görünüm (ilk açılışta arayüz bununla başlar); tanınmayan etkide varsayılan."""
    a = ayar_duzelt({})
    yerler = YER[kart.aile]
    b = "ONBOARD" if "ONBOARD" in kart.bolgeler else kart.bolgeler[0]
    y = yerler[b]
    etki = next((k for k, e in ETKILER.items() if e[3].get(kart.aile) == p[y]), None)
    if etki:
        a["genel"] = {"etki": etki, "hiz": min(2, p[y + 4] & 3), "parlaklik": min(10, p[y + 4] >> 2 & 0x1F),
                      "gokkusagi": not p[y + 8] & 0x80, "renk": "#%02X%02X%02X" % tuple(p[y + 1:y + 4])}
    return a


def _bolge_yaz(p, yer, mod, hiz, parlak, gok, renk):
    p[yer] = mod
    p[yer + 1:yer + 4] = bytes(renk)
    p[yer + 4] = (parlak << 2 & 0x7C) | (hiz & 3)
    p[yer + 5:yer + 8] = bytes(renk)
    p[yer + 8] = p[yer + 8] & 0x7F if gok else p[yer + 8] | 0x80
    p[yer + 9] = 0


def paket(kart, mevcut, ayar):
    """112/162/185 ailesi: karttan okunan paketin üstüne ayarı işler. Dokunulmayan baytlar okunduğu gibi kalır."""
    if len(mevcut) != kart.aile or mevcut[0] != 0x52:
        raise ValueError("beklenmeyen paket")
    p = bytearray(mevcut)
    d = {b: coz(kart, ayar, b) for b in kart.bolgeler}
    yerler, ledler = dict(YER[kart.aile]), list(LEDLER[kart.aile])
    if kart.aile == 185 and kart.pid >= 0x7D03:          # yeni kartlarda iki alan yer değiştirir
        yerler["JRGB2"], ledler[5] = 134, 64
    ana = YER[kart.aile]["ONBOARD"]
    basit = 5 if kart.aile == 185 else 4                 # bu moda kadar her LED kendi alanından yönetilir
    for b in kart.bolgeler:
        y = yerler[b]
        _bolge_yaz(p, y, *d[b])
        if b == "JRAINBOW3":
            p[y + 9] = 4
        if kart.aile != 185:
            if d[b][0] > basit:
                p[y + 4] |= 0x80
                p[y + 8] |= 0x01
            else:
                p[y + 8] &= 0xFE
    if kart.aile == 185:
        duz = [b for b in kart.bolgeler if b.startswith(("JRGB", "JPIPE"))]
        if "ONBOARD" not in kart.bolgeler and duz:       # kart üstü LED yok: o alan RGB/kapak başlıklarını izler
            _bolge_yaz(p, ana, *d[duz[-1]])
        # Hareketli etkilerde 12V RGB ve kapak ışıkları kart üstü alanı izler; yalnız görünüm aynıysa eşitlenir
        kart_ustu = d.get("ONBOARD", d[duz[-1]] if duz else None)

        def esit(on):
            return kart_ustu is not None and kart_ustu[0] > basit and all(d[b] == kart_ustu for b in duz if b.startswith(on))
        p[ana + 8] |= 0x01
        p[ana + 4] = p[ana + 4] & 0x7F | (0x80 if esit("JRGB") else 0)
        p[ana + 8] = p[ana + 8] & 0xCF | (0x10 if esit("JPIPE1") else 0) | (0x20 if esit("JPIPE2") else 0)
    if "ONBOARD" in kart.bolgeler and d["ONBOARD"][0] <= basit:
        dolu = {yerler[b] for b in kart.bolgeler}
        for y in ledler[:kart.led]:
            if y not in dolu:                            # 162'de son LED ile ikinci ARGB başlığı aynı yerdedir
                _bolge_yaz(p, y, *d["ONBOARD"])
    p[-1] = 0                                            # kalıcı belleğe yazma: her zaman kapalı
    return bytes(p)


def kurulum(kart, ayar):
    """En yeni aile (761): 0x50 kurulum paketi. Kullanılmayan satırlar kapalıdır."""
    p = bytearray(KURULUM_BOY)
    p[0] = 0x50
    for i in range(SATIR_761):
        p[16 * i + 16] = 0x78 if i < 4 else 0x1E
    for b in kart.bolgeler:
        y = 16 * SIRA_761.index(b)
        mod, hiz, parlak, gok, renk = coz(kart, ayar, b)
        p[y + 1] = mod
        if mod == 3:                                     # ateş iki renk ister
            p[y + 2:y + 14] = bytes((255, 40, 0, 255, 160, 0) * 2)
            p[y + 14] = 1
        else:
            p[y + 2:y + 14] = bytes(renk) * 4
        p[y + 15] = (0 if gok and mod != 3 else 0x20) | (min(5, (parlak + 1) // 2) << 2) | (hiz & 3)
    p[-1] = 0
    return bytes(p)
