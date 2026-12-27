"""Metni konuşma sesine hazırlar: işaretleme ve adresler atılır; sayı, saat, yüzde, derece ve birimler Türkçe okunur.

Kullanan: bin/angora-ses. Ses modeli rakamları güvenilir okumadığı için sayılar burada yazıya çevrilir."""
import re

BIR = ["", "bir", "iki", "üç", "dört", "beş", "altı", "yedi", "sekiz", "dokuz"]
ON = ["", "on", "yirmi", "otuz", "kırk", "elli", "altmış", "yetmiş", "seksen", "doksan"]
BASAMAK = ["", "bin", "milyon", "milyar", "trilyon"]
BIRIM = {"km/sa": "kilometre", "km/s": "kilometre", "km": "kilometre", "cm": "santimetre", "mm": "milimetre",
         "kg": "kilogram", "gr": "gram", "GB": "gigabayt", "MB": "megabayt", "TB": "terabayt", "KB": "kilobayt",
         "TL": "lira", "₺": "lira", "$": "dolar", "€": "avro", "GHz": "gigahertz", "MHz": "megahertz", "Hz": "hertz",
         "dk": "dakika", "sn": "saniye", "W": "vat", "°C": "derece", "°": "derece", "m": "metre"}
KISALTMA = {"vb.": "ve benzeri", "vs.": "vesaire", "örn.": "örneğin", "Örn.": "Örneğin", "Dr.": "Doktor",
            "Prof.": "Profesör", "Wi-Fi": "vayfay", "AngoraOS": "Angora o es"}


def sayi(n):
    """Tam sayı → yazı (0 … 999 trilyon); daha büyüğü rakam rakam."""
    n = int(n)
    if n == 0:
        return "sıfır"
    if n < 0:
        return "eksi " + sayi(-n)
    if n >= 10 ** 15:
        return " ".join(sayi(int(r)) for r in str(n))
    sonuc, i = [], 0
    while n:
        n, u = divmod(n, 1000)
        if u:
            y, k = divmod(u, 100)
            p = ([BIR[y]] if y > 1 else []) + (["yüz"] if y else []) + [ON[k // 10], BIR[k % 10]]
            p = [x for x in p if x]
            if i == 1 and u == 1:       # "bir bin" değil "bin"
                p = []
            sonuc.insert(0, " ".join(p + ([BASAMAK[i]] if i else [])))
        i += 1
    return " ".join(sonuc)


def _sayi_metni(s):
    """"1.234,50", "3,5", "0532", "42" → yazı."""
    s = re.sub(r"\.(?=\d{3}(?:\D|$))", "", s)
    tam, _, ondalik = s.replace(".", ",").partition(",")
    if len(tam) > 1 and tam[0] == "0":                       # telefon, kod: rakam rakam
        yazi = " ".join(sayi(int(r)) for r in tam)
    else:
        yazi = sayi(int(tam or 0))
    if ondalik.strip("0"):
        sifir = len(ondalik) - len(ondalik.lstrip("0"))
        yazi += " virgül " + "sıfır " * sifir + sayi(int(ondalik))
    return yazi


def _saat(m):
    s, d = int(m[1]), int(m[2])
    return sayi(s) + (" sıfır " + sayi(d) if 0 < d < 10 else " " + sayi(d) if d else "")


SAYI = r"\d+(?:\.\d{3})*(?:[.,]\d+)?"


def okunus(metin):
    m = metin or ""
    m = re.sub(r"```.*?(```|$)", " ", m, flags=re.S)                    # kod blokları okunmaz
    m = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", m)                    # [ad](adres) → ad
    m = re.sub(r"https?://\S+|www\.\S+", " ", m)
    m = re.sub(r"^\s*(?:[-*•]|#+|>)\s+", "", m, flags=re.M)
    m = re.sub(r"[*_`~|]+", "", m)
    for k, v in KISALTMA.items():
        m = re.sub(r"(?<!\w)" + re.escape(k) + r"(?!\w)", v, m)
    m = re.sub(r"\b([01]?\d|2[0-3])[:.]([0-5]\d)(?=\s|$|['’,;?!)]|\.(?!\d))(?!\s*(?:TL|₺|\$|€|km|kg))",
               lambda x: _saat(x) if ":" in x[0] else x[0], m)
    m = re.sub(r"%\s?(" + SAYI + ")", lambda x: "yüzde " + _sayi_metni(x[1]), m)
    m = re.sub(r"(" + SAYI + r")\s?%", lambda x: "yüzde " + _sayi_metni(x[1]), m)
    m = re.sub(r"([$€₺])\s?(" + SAYI + ")", lambda x: _sayi_metni(x[2]) + " " + BIRIM[x[1]], m)
    birim = "|".join(re.escape(b) for b in sorted(BIRIM, key=len, reverse=True))
    m = re.sub(r"(" + SAYI + r")\s?(" + birim + r")(?!\w)", lambda x: _sayi_metni(x[1]) + " " + BIRIM[x[2]], m)
    m = re.sub(r"(?<![\w.,])-(?=\d)", "eksi ", m)
    m = re.sub(r"(\d)\s?[-–]\s?(?=\d)", r"\1 ", m)                      # 10-15 → on on beş
    m = re.sub(SAYI, lambda x: _sayi_metni(x[0]), m)
    m = "".join(c for c in m if ord(c) < 0x2190)                        # ok, simge ve emoji okunmaz
    m = re.sub(r"[ \t]+", " ", m)
    return re.sub(r"\s*\n\s*", "\n", m).strip()


def parcala(metin, en_az=25, en_cok=220):
    """Cümle cümle böler (ses beklemeden akar); çok kısa cümleler komşusuyla birleşir, çok uzunlar virgülden bölünür."""
    sonuc = []
    for c in re.split(r"(?<=[.!?…:])\s+|\n+", metin):
        c = c.strip()
        while len(c) > en_cok:
            i = max(c.rfind(", ", 40, en_cok), c.rfind("; ", 40, en_cok))
            i = i + 1 if i > 0 else c.rfind(" ", 40, en_cok)
            if i <= 0:
                i = en_cok
            sonuc.append(c[:i].strip())
            c = c[i:].strip()
        if not re.search(r"\w", c):
            continue
        if sonuc and len(sonuc[-1]) < en_az and len(sonuc[-1]) + len(c) < en_cok:
            sonuc[-1] += (" " if sonuc[-1][-1] in ".!?…:,;" else ". ") + c
        else:
            sonuc.append(c)
    return sonuc
