"""Yazma alanı (QTextDocument) biçimleri ve sade HTML çıktısı."""
import html

from shiboken6 import getCppPointer

from PySide6.QtGui import QColor, QFont, QTextBlockFormat, QTextCharFormat, QTextCursor, QTextListFormat

L = QTextListFormat.Style


def imlec(belge, bas, son):
    c = QTextCursor(belge)
    c.setPosition(bas)
    c.setPosition(son, QTextCursor.MoveMode.KeepAnchor)
    return c


def _ornek(c):
    """Seçimin ilk harfinin biçimi (Qt imlecin solundakini verir)."""
    k = QTextCursor(c)
    if c.hasSelection():
        k.setPosition(c.selectionStart() + 1)
    return k.charFormat()


def durum(belge, bas, son):
    c = imlec(belge, bas, son)
    f, l = _ornek(c), c.currentList()
    return {"kalin": f.fontWeight() >= QFont.Weight.Bold, "italik": f.fontItalic(), "alti": f.fontUnderline() and not f.isAnchor(),
            "liste": "" if not l else "sirali" if l.format().style() == L.ListDecimal else "madde",
            "bosSatir": not c.hasSelection() and c.block().text() == "", "baglanti": f.anchorHref() if f.isAnchor() else ""}


class Bekleyen:
    """Seçim yokken basılan K/İ/A: biçim, o noktadan sonra yazılan ilk harflere uygulanır (sonrakiler soldakinden devralır)."""
    def __init__(self):
        self.belge, self.yer, self.turler = 0, -1, []

    def degistir(self, belge, yer, tur):
        belge = getCppPointer(belge)[0]          # aynı nesnenin Python sarmalayıcısı çağrıdan çağrıya değişebilir
        if self.belge != belge or self.yer != yer:
            self.belge, self.yer, self.turler = belge, yer, []
        self.turler = [t for t in self.turler if t != tur] if tur in self.turler else self.turler + [tur]

    def durum(self, belge, yer, d):
        if self.belge == getCppPointer(belge)[0] and self.yer == yer:
            for t in self.turler:
                d[t] = not d[t]
        return d

    def yazildi(self, belge, imlec_yeri):
        """Metin değişti: bekleyen biçim varsa yeni yazılana uygular."""
        if self.belge != getCppPointer(belge)[0] or not self.turler or imlec_yeri == self.yer:
            return
        turler, yer = self.turler, self.yer
        self.belge, self.turler = 0, []
        if imlec_yeri > yer:
            for t in turler:
                bicim(belge.textDocument(), yer, imlec_yeri, t)


def bicim(belge, bas, son, tur):
    c = imlec(belge, bas, son)
    d, y = durum(belge, bas, son), QTextCharFormat()
    if tur == "kalin":
        y.setFontWeight(QFont.Weight.Normal if d["kalin"] else QFont.Weight.Bold)
    elif tur == "italik":
        y.setFontItalic(not d["italik"])
    elif tur == "alti":
        y.setFontUnderline(not d["alti"])
    c.mergeCharFormat(y)


def liste(belge, bas, son, tur):
    c = imlec(belge, bas, son)
    c.beginEditBlock()
    if durum(belge, bas, son)["liste"] == tur:
        b, bitis = belge.findBlock(c.selectionStart()), c.selectionEnd()
        while b.isValid() and b.position() <= bitis:
            if b.textList():
                b.textList().remove(b)
                QTextCursor(b).setBlockFormat(QTextBlockFormat())
            b = b.next()
    else:
        c.createList(L.ListDecimal if tur == "sirali" else L.ListDisc)
    c.endEditBlock()


def baglanti(belge, bas, son, url, renk):
    url = url.strip()
    if url and "://" not in url and not url.startswith("mailto:"):
        url = "mailto:" + url if "@" in url else "https://" + url
    f = QTextCharFormat()
    f.setAnchor(bool(url))
    f.setAnchorHref(url)
    f.setFontUnderline(bool(url))
    c = imlec(belge, bas, son)
    if url:
        f.setForeground(QColor(renk))
    if c.hasSelection():
        if url:
            c.mergeCharFormat(f)
        else:
            c.setCharFormat(QTextCharFormat())
    elif url:
        c.insertText(url.replace("mailto:", ""), f)
        c.insertText(" ", QTextCharFormat())


def _satir(b):
    p, it = [], b.begin()
    while not it.atEnd():
        par = it.fragment()
        if par.isValid():
            f, m = par.charFormat(), html.escape(par.text(), quote=False).replace("\u2028", "<br>").replace("\ufffc", "")
            m = m.replace("  ", " &nbsp;")
            if f.fontWeight() >= QFont.Weight.Bold:
                m = "<b>" + m + "</b>"
            if f.fontItalic():
                m = "<i>" + m + "</i>"
            if f.isAnchor() and f.anchorHref().startswith(("https://", "http://", "mailto:")):
                m = '<a href="%s">%s</a>' % (html.escape(f.anchorHref(), quote=True), m)
            elif f.fontUnderline():
                m = "<u>" + m + "</u>"
            p.append(m)
        it += 1
    return "".join(p)


def html_yaz(belge):
    """Belge → sade HTML (Qt'nin şişkin toHtml çıktısı yerine): paragraf, kalın/italik/altı çizili, bağlantı, liste."""
    cikti, acik, b = [], "", belge.begin()
    while b.isValid():
        l = b.textList()
        tur = "" if not l else "ol" if l.format().style() == L.ListDecimal else "ul"
        if tur != acik:
            if acik:
                cikti.append("</%s>" % acik)
            if tur:
                cikti.append("<%s>" % tur)
            acik = tur
        m = _satir(b)
        cikti.append("<li>%s</li>" % m if tur else "<div>%s</div>" % (m or "<br>"))
        b = b.next()
    if acik:
        cikti.append("</%s>" % acik)
    return "".join(cikti)
