"""emoji.json üretir: Unicode emoji-test.txt (tam nitelikli emojiler, gruplar) + CLDR Türkçe adlar ve anahtar sözcükler.
Derleme kabında çalıştırılır (unicode-data, unicode-cldr-core paketleri gerekir):
    python3 emoji_uret.py > emoji.json
Ten rengi çeşitlemeleri ayrı listelenmez; ana emojinin "tonlar" alanına konur."""
import json
import re
import xml.etree.ElementTree as ET

TEST = "/usr/share/unicode/emoji/emoji-test.txt"
CLDR = ["/usr/share/unicode/cldr/common/annotations/tr.xml", "/usr/share/unicode/cldr/common/annotationsDerived/tr.xml"]
GRUPLAR = {"Smileys & Emotion": "Yüzler", "People & Body": "İnsanlar", "Animals & Nature": "Hayvanlar ve Doğa",
           "Food & Drink": "Yiyecek ve İçecek", "Travel & Places": "Seyahat ve Yerler", "Activities": "Etkinlikler",
           "Objects": "Nesneler", "Symbols": "Semboller", "Flags": "Bayraklar"}
TONLAR = "\U0001F3FB\U0001F3FC\U0001F3FD\U0001F3FE\U0001F3FF"

ad, anahtar = {}, {}
for yol in CLDR:
    for a in ET.parse(yol).getroot().iter("annotation"):
        cp = a.get("cp")
        metin = (a.text or "").strip()
        if a.get("type") == "tts":
            ad.setdefault(cp, metin)
        else:
            anahtar.setdefault(cp, metin.replace(" | ", " "))


def bul(e, tablo):
    return tablo.get(e) or tablo.get(e.replace("️", ""))


liste, sira, grup = [], {}, ""
for satir in open(TEST, encoding="utf-8"):
    if satir.startswith("# group:"):
        grup = GRUPLAR.get(satir.split(":", 1)[1].strip(), "")
        continue
    m = re.match(r"^[0-9A-F ]+;\s*fully-qualified\s*#\s*(\S+)\s+E[\d.]+\s+(.*)$", satir)
    if not m or grup == "" or satir.split(";")[0].strip() in ("1F3FB", "1F3FC", "1F3FD", "1F3FE", "1F3FF"):
        continue
    e, ingilizce = m.group(1), m.group(2)
    if any(t in e for t in TONLAR):
        taban = "".join(c for c in e if c not in TONLAR)
        if taban in sira and e.count("‍") == 0:
            liste[sira[taban]].setdefault("t", []).append(e)
        continue
    sira[e] = len(liste)
    liste.append({"e": e, "g": grup, "a": bul(e, ad) or ingilizce, "k": (bul(e, anahtar) or "") + " " + ingilizce})
print(json.dumps(liste, ensure_ascii=False, separators=(",", ":")))
