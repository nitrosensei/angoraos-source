"""RTF ↔ zengin metin (temel biçim): kalın, italik, altı çizili, üstü çizili, yazı boyutu, renk, hizalama,
madde işaretli/numaralı satırlar. Qt RTF okuyup yazamadığı için küçük bir okuyucu (RTF → HTML, QTextDocument.setHtml)
ve yazıcı (QTextDocument → RTF) burada. TextEdit (macOS), WordPad, LibreOffice ve Word'ün dosyalarını açar."""
import html
import re

from PySide6.QtGui import QTextCursor, QTextCharFormat, QTextBlockFormat, QFont
from PySide6.QtCore import Qt

_ATLA = {"fonttbl", "colortbl", "stylesheet", "info", "pict", "header", "footer", "headerl", "headerr", "footerl",
         "footerr", "themedata", "colorschememapping", "latentstyles", "datastore", "xmlnstbl", "listtable",
         "listoverridetable", "rsidtbl", "generator", "fldinst", "object", "objdata", "filetbl", "revtbl",
         "mmathpr", "pgdsctbl", "xe", "tc", "bkmkstart", "bkmkend", "operator", "author", "title", "nonshppict",
         "wgrffmtfilter", "pnseclvl", "listtext", "expandedcolortbl", "shp", "shpinst", "sp", "sn", "sv"}
_JETON = re.compile(r"\\([a-zA-Z]+)(-?\d+)? ?|\\'([0-9a-fA-F]{2})|\\(.)|([{}])|([^\\{}\r\n]+)|[\r\n]+", re.S)


def rtf_html(veri):
    """RTF metni → HTML (gövde)."""
    kod = "cp1252"
    m = re.search(r"\\ansicpg(\d+)", veri[:2000])
    if m:
        kod = "cp" + m.group(1)
    renkler = [None]
    m = re.search(r"\{\\colortbl\s*;?(.*?)\}", veri, re.S)
    if m:
        renkler = [None]
        for parca in m.group(1).split(";")[:-1] if m.group(1).strip() else []:
            r = re.search(r"\\red(\d+)", parca)
            g = re.search(r"\\green(\d+)", parca)
            b = re.search(r"\\blue(\d+)", parca)
            renkler.append("#%02X%02X%02X" % (int(r.group(1)), int(g.group(1)), int(b.group(1))) if r and g and b else None)

    yigin = []
    d = {"b": False, "i": False, "u": False, "s": False, "fs": 0, "cf": 0, "atla": False, "uc": 1}
    paragraf = {"hiza": "", "sol": 0}
    parcalar, satirlar = [], []
    bayt = bytearray()
    atlanacak = 0          # \uN sonrasındaki yedek karakterler
    yildiz = False

    def bayt_bosalt():
        if bayt:
            metin_ekle(bytes(bayt).decode(kod, "replace"))
            bayt.clear()

    def metin_ekle(t):
        if not t or d["atla"]:
            return
        stil = []
        if d["fs"] and d["fs"] != 24:
            stil.append("font-size:%gpt" % (d["fs"] / 2))
        if d["cf"] and d["cf"] < len(renkler) and renkler[d["cf"]]:
            stil.append("color:" + renkler[d["cf"]])
        s = html.escape(t).replace("\t", "&#9;")
        for bayrak, etiket in (("b", "b"), ("i", "i"), ("u", "u"), ("s", "s")):
            if d[bayrak]:
                s = f"<{etiket}>{s}</{etiket}>"
        if stil:
            s = f'<span style="{";".join(stil)}">{s}</span>'
        parcalar.append(s)

    def paragraf_bitir():
        bayt_bosalt()
        hiza = paragraf["hiza"]
        stil = f' align="{hiza}"' if hiza else ""
        girinti = f' style="margin-left:{paragraf["sol"] // 20}px"' if paragraf["sol"] > 0 else ""
        satirlar.append(f"<p{stil}{girinti}>{''.join(parcalar) or '<br>'}</p>")
        parcalar.clear()

    for m in _JETON.finditer(veri):
        kelime, sayi, hexb, sembol, grup, duz = m.groups()
        if atlanacak and (duz is not None or hexb is not None):
            if duz is not None:
                kes = min(atlanacak, len(duz))
                atlanacak -= kes
                duz = duz[kes:]
                if not duz:
                    continue
            else:
                atlanacak -= 1
                continue
        if grup == "{":
            bayt_bosalt()
            yigin.append(dict(d))
            yildiz = False
            continue
        if grup == "}":
            bayt_bosalt()
            if yigin:
                d = yigin.pop()
            continue
        if hexb is not None:
            if not d["atla"]:
                bayt.append(int(hexb, 16))
            continue
        if duz is not None:
            bayt_bosalt()
            if yildiz:
                d["atla"] = True
            metin_ekle(duz)
            continue
        if sembol is not None:
            bayt_bosalt()
            if sembol == "*":
                d["atla"] = True
                yildiz = True
            elif sembol in "\\{}":
                metin_ekle(sembol)
            elif sembol == "~":
                metin_ekle("\u00a0")
            elif sembol in "\n\r":
                paragraf_bitir()
            continue
        if kelime is None:
            continue
        bayt_bosalt()
        n = int(sayi) if sayi is not None else None
        if kelime in _ATLA:
            d["atla"] = True
        elif kelime == "par":
            if not d["atla"]:
                paragraf_bitir()
        elif kelime == "line":
            if not d["atla"]:
                parcalar.append("<br>")
        elif kelime == "tab":
            metin_ekle("\t")
        elif kelime == "u" and n is not None:
            metin_ekle(chr(n + 65536 if n < 0 else n))
            atlanacak = d["uc"]
        elif kelime == "uc":
            d["uc"] = n or 0
        elif kelime == "b":
            d["b"] = n != 0
        elif kelime == "i":
            d["i"] = n != 0
        elif kelime in ("ul", "uld", "uldb", "ulw", "ulth"):
            d["u"] = n != 0
        elif kelime == "ulnone":
            d["u"] = False
        elif kelime in ("strike", "striked"):
            d["s"] = n != 0
        elif kelime == "fs" and n is not None:
            d["fs"] = n
        elif kelime == "cf" and n is not None:
            d["cf"] = n
        elif kelime == "plain":
            d.update(b=False, i=False, u=False, s=False, fs=0, cf=0)
        elif kelime == "pard":
            paragraf.update(hiza="", sol=0)
        elif kelime in ("ql", "qc", "qr", "qj"):
            paragraf["hiza"] = {"ql": "", "qc": "center", "qr": "right", "qj": "justify"}[kelime]
        elif kelime == "li" and n is not None:
            paragraf["sol"] = n
        elif kelime in ("emdash", "endash", "bullet", "lquote", "rquote", "ldblquote", "rdblquote"):
            metin_ekle({"emdash": "—", "endash": "–", "bullet": "•", "lquote": "‘", "rquote": "’",
                        "ldblquote": "“", "rdblquote": "”"}[kelime])
    bayt_bosalt()
    if parcalar:
        paragraf_bitir()
    return "<html><body>" + "\n".join(satirlar) + "</body></html>"


def _kac(t):
    o = []
    for c in t:
        k = ord(c)
        if c == "\\":
            o.append("\\\\")
        elif c == "{":
            o.append("\\{")
        elif c == "}":
            o.append("\\}")
        elif c == "\t":
            o.append("\\tab ")
        elif c in "\u2028\n":
            o.append("\\line ")
        elif c == "\u00a0":
            o.append("\\~")
        elif k < 128:
            o.append(c)
        elif k < 65536:
            o.append("\\u%d?" % (k if k < 32768 else k - 65536))
        else:   # BMP dışı: UTF-16 vekil çifti
            k -= 0x10000
            for v in (0xD800 + (k >> 10), 0xDC00 + (k & 0x3FF)):
                o.append("\\u%d?" % (v - 65536))
    return "".join(o)


def belge_rtf(belge):
    """QTextDocument → RTF metni."""
    renkler = []

    def renk_no(renk):
        a = renk.name().upper()
        if a not in renkler:
            renkler.append(a)
        return renkler.index(a) + 1

    govde = []
    b = belge.begin()
    while b.isValid():
        bf = b.blockFormat()
        hiza = bf.alignment()
        h = "\\qc" if hiza & Qt.AlignmentFlag.AlignHCenter else "\\qr" if hiza & Qt.AlignmentFlag.AlignRight \
            else "\\qj" if hiza & Qt.AlignmentFlag.AlignJustify else "\\ql"
        satir = ["\\pard" + h]
        liste = b.textList()
        if liste is not None:
            lf = liste.format()
            girinti = lf.indent()
            satir.append("\\li%d\\fi-360 " % (360 * girinti))
            if lf.style().value <= -4:   # ListDecimal ve sonrası: numaralı
                satir.append("%d.\\tab " % (liste.itemNumber(b) + 1))
            else:
                satir.append("\\u8226?\\tab ")
        else:
            satir.append(" ")
        it = b.begin()
        while not it.atEnd():
            f = it.fragment()
            if f.isValid():
                cf = f.charFormat()
                ac, kapa = [], []
                if cf.fontWeight() >= QFont.Weight.DemiBold.value:
                    ac.append("\\b"); kapa.append("\\b0")
                if cf.fontItalic():
                    ac.append("\\i"); kapa.append("\\i0")
                if cf.fontUnderline():
                    ac.append("\\ul"); kapa.append("\\ulnone")
                if cf.fontStrikeOut():
                    ac.append("\\strike"); kapa.append("\\strike0")
                pt = cf.fontPointSize()
                if pt <= 0 and cf.hasProperty(QTextCharFormat.Property.FontPixelSize.value):
                    pt = cf.intProperty(QTextCharFormat.Property.FontPixelSize.value) * 0.75
                if pt > 0 and abs(pt - 12) > 0.4:
                    ac.append("\\fs%d" % round(pt * 2)); kapa.append("\\fs24")
                if cf.fontFixedPitch() or (cf.fontFamilies() and any("mono" in str(x).lower() for x in cf.fontFamilies())):
                    ac.append("\\f1"); kapa.append("\\f0")
                if cf.hasProperty(QTextCharFormat.Property.ForegroundBrush.value) and cf.foreground().style() != Qt.BrushStyle.NoBrush:
                    ac.append("\\cf%d" % renk_no(cf.foreground().color())); kapa.append("\\cf0")
                metin = _kac(f.text().replace("\ufffc", ""))
                if ac:
                    satir.append("{" + "".join(ac) + " " + metin + "}")
                else:
                    satir.append(metin)
            it += 1
        satir.append("\\par\n")
        govde.append("".join(satir))
        b = b.next()
    renk_tablo = "{\\colortbl;" + "".join(
        "\\red%d\\green%d\\blue%d;" % (int(r[1:3], 16), int(r[3:5], 16), int(r[5:7], 16)) for r in renkler) + "}"
    return ("{\\rtf1\\ansi\\ansicpg1254\\deff0\\uc1{\\fonttbl{\\f0\\fswiss\\fcharset162 Inter;}{\\f1\\fmodern\\fcharset162 JetBrains Mono;}}\n"
            + renk_tablo + "\n\\viewkind4\\f0\\fs24\n" + "".join(govde) + "}\n")


def notr_renkleri_temizle(belge):
    """Siyaha/beyaza çok yakın sabit yazı rengini ve beyaz zemini kaldırır: metin koyu/açık temada okunaklı kalsın
    (siyah yazı koyu zeminde kaybolmasın). Gerçek renkler (kırmızı başlık vb.) korunur."""
    c = QTextCursor(belge)
    b = belge.begin()
    c.beginEditBlock()
    while b.isValid():
        it = b.begin()
        while not it.atEnd():
            f = it.fragment()
            if f.isValid():
                cf = f.charFormat()
                yeni = QTextCharFormat(cf)
                deg = False
                if cf.hasProperty(QTextCharFormat.Property.ForegroundBrush.value):
                    r = cf.foreground().color()
                    if r.saturation() < 40 and (r.lightness() < 70 or r.lightness() > 215):
                        yeni.clearForeground(); deg = True
                if cf.hasProperty(QTextCharFormat.Property.BackgroundBrush.value):
                    r = cf.background().color()
                    if r.saturation() < 30 and r.lightness() > 225:
                        yeni.clearBackground(); deg = True
                if deg:
                    c.setPosition(f.position())
                    c.setPosition(f.position() + f.length(), QTextCursor.MoveMode.KeepAnchor)
                    c.setCharFormat(yeni)
            it += 1
        bf = b.blockFormat()
        if bf.hasProperty(QTextBlockFormat.Property.BackgroundBrush.value):
            r = bf.background().color()
            if r.saturation() < 30 and r.lightness() > 225:
                bf.clearBackground()
                c.setPosition(b.position())
                c.setBlockFormat(bf)
        b = b.next()
    c.endEditBlock()
