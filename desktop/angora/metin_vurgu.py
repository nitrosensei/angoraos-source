"""Metin Düzenleyici sözdizimi renklendirmesi, yazım denetimi altı çizgisi ve arama eşleşme vurgusu.

Tek bir QSyntaxHighlighter üç işi birlikte yapar (bir belgeye yalnız bir vurgulayıcı bağlanabilir):
  1. Dil kuralları (Python, JavaScript/QML, JSON, Markdown, kabuk betiği, HTML/XML, CSS, C/C++, Java, Rust, Go,
     INI/ayar, YAML) — düzenli ifadelerle, çok satırlı yorum/dizeler blok durumuyla.
  2. Yazım denetimi (düz metin, Markdown, zengin metin): yanlış sözcüklerin altı kırmızı çizilir.
  3. Bul çubuğundaki eşleşmeler: hepsi soluk, etkin olan belirgin zeminle.
Renkler QML'den (uygulamalar/metin/Renkler.qml) gelir: koyu ve açık mod için ayrı paletler; tema değişince
paletAyarla() ile bütün belgeler aynı karede yeniden boyanır."""
import bisect
import os
import re

from PySide6.QtCore import Qt
from PySide6.QtGui import QSyntaxHighlighter, QTextCharFormat, QColor, QFont

# ── Diller ──────────────────────────────────────────────────────
DILLER = [  # (kimlik, görünen ad)
    ("duz", "Düz Metin"), ("python", "Python"), ("js", "JavaScript"), ("qml", "QML"), ("json", "JSON"),
    ("markdown", "Markdown"), ("kabuk", "Kabuk Betiği"), ("html", "HTML / XML"), ("css", "CSS"),
    ("c", "C / C++"), ("java", "Java / Kotlin"), ("rust", "Rust"), ("go", "Go"), ("ini", "Ayar Dosyası"),
    ("yaml", "YAML"),
]
DIL_ADLARI = dict(DILLER)

_UZANTI = {
    "py": "python", "pyw": "python", "pyi": "python",
    "js": "js", "mjs": "js", "cjs": "js", "jsx": "js", "ts": "js", "tsx": "js",
    "qml": "qml", "json": "json", "jsonc": "json", "geojson": "json", "webmanifest": "json",
    "md": "markdown", "markdown": "markdown", "mdown": "markdown",
    "sh": "kabuk", "bash": "kabuk", "zsh": "kabuk", "ksh": "kabuk",
    "html": "html", "htm": "html", "xhtml": "html", "xml": "html", "svg": "html", "ui": "html", "qrc": "html",
    "xsl": "html", "plist": "html", "glade": "html",
    "css": "css", "scss": "css", "less": "css", "qss": "css",
    "c": "c", "h": "c", "cpp": "c", "cc": "c", "cxx": "c", "hpp": "c", "hh": "c", "hxx": "c", "ino": "c",
    "java": "java", "kt": "java", "kts": "java", "cs": "java", "rs": "rust", "go": "go",
    "ini": "ini", "conf": "ini", "cfg": "ini", "desktop": "ini", "toml": "ini", "service": "ini",
    "properties": "ini", "env": "ini", "timer": "ini", "socket": "ini", "rules": "ini",
    "yml": "yaml", "yaml": "yaml",
}
_AD = {"makefile": "kabuk", "pkgbuild": "kabuk", ".bashrc": "kabuk", ".profile": "kabuk", ".zshrc": "kabuk",
       ".bash_profile": "kabuk", ".bash_aliases": "kabuk", "dockerfile": "kabuk", ".gitconfig": "ini",
       ".editorconfig": "ini", "cmakelists.txt": "kabuk"}
# Satır yorumu (Ctrl+/) ve blok yorumu olan diller
YORUM = {"python": ("#", ""), "kabuk": ("#", ""), "ini": ("#", ""), "yaml": ("#", ""), "js": ("// ", ""),
         "qml": ("// ", ""), "c": ("// ", ""), "java": ("// ", ""), "rust": ("// ", ""), "go": ("// ", ""),
         "css": ("/* ", " */"), "html": ("<!-- ", " -->"), "markdown": ("<!-- ", " -->"), "json": ("", "")}


def dil_bul(yol, ilk_satir=""):
    ad = os.path.basename(yol or "").lower()
    if ad in _AD:
        return _AD[ad]
    uz = ad.rsplit(".", 1)[-1] if "." in ad else ""
    if uz in _UZANTI:
        return _UZANTI[uz]
    s = (ilk_satir or "").strip()
    if s.startswith("#!"):
        if "python" in s:
            return "python"
        if re.search(r"\b(ba|z|k|da)?sh\b", s):
            return "kabuk"
        if "node" in s:
            return "js"
    if s.startswith("<?xml") or s.lower().startswith("<!doctype html"):
        return "html"
    return "duz"


def _kelimeler(*ler):
    return r"\b(?:" + "|".join(sorted(set(" ".join(ler).split()), key=len, reverse=True)) + r")\b"


_SAYI = r"\b(?:0[xX][0-9A-Fa-f_]+|0[bB][01_]+|0[oO][0-7_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?[jJlLuUfF]*)\b"
_DIZE2 = r'"(?:[^"\\]|\\.)*"?'
_DIZE1 = r"'(?:[^'\\]|\\.)*'?"
_FONK = r"\b[A-Za-z_][\w]*(?=\s*\()"

_C_ANAHTAR = """if else for while do switch case default break continue return goto sizeof typedef struct union enum
    static extern const volatile inline register auto namespace using class public private protected virtual override
    template typename new delete this throw try catch operator friend explicit constexpr noexcept nullptr
    static_cast dynamic_cast reinterpret_cast const_cast decltype mutable final"""
_C_TUR = """void int char short long float double signed unsigned bool size_t ssize_t uint8_t uint16_t uint32_t
    uint64_t int8_t int16_t int32_t int64_t wchar_t auto std string vector map"""
_JS_ANAHTAR = """var let const function return if else for while do switch case default break continue new delete
    typeof instanceof in of class extends super import export from as default try catch finally throw async await
    yield this static get set void with debugger interface type enum implements declare readonly"""
_QML_ANAHTAR = _JS_ANAHTAR + " property readonly signal alias required pragma component on default"

# Her dil: kurallar [(tür, desen)] (önce gelen önceliklidir) ve çok satırlılar [(tür, başlangıç, bitiş)]
_KURALLAR = {
    "python": ([
        ("yorum", r"#.*"),
        ("dize", r"(?:[rRbBuUfF]{1,2})?" + _DIZE2), ("dize", r"(?:[rRbBuUfF]{1,2})?" + _DIZE1),
        ("onislemci", r"^\s*@[\w.]+"),
        ("anahtar", _kelimeler("""and as assert async await break class continue def del elif else except finally for
            from global if import in is lambda nonlocal not or pass raise return try while with yield match case""")),
        ("sabit", r"\b(?:True|False|None|self|cls|__\w+__)\b"),
        ("tur", _kelimeler("int float str bytes bool list dict set tuple object type Exception") + r"|\b[A-Z][A-Za-z0-9_]*\b"),
        ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("dize", r"(?:[rRbBuUfF]{1,2})?\"\"\"", r"\"\"\""), ("dize", r"(?:[rRbBuUfF]{1,2})?'''", r"'''")]),
    "js": ([
        ("yorum", r"//.*"), ("dize", _DIZE2), ("dize", _DIZE1),
        ("anahtar", _kelimeler(_JS_ANAHTAR)),
        ("sabit", r"\b(?:true|false|null|undefined|NaN|Infinity)\b"),
        ("tur", r"\b[A-Z][A-Za-z0-9_]*\b"), ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("yorum", r"/\*", r"\*/"), ("dize", r"`", r"(?<!\\)`")]),
    "qml": ([
        ("yorum", r"//.*"), ("dize", _DIZE2), ("dize", _DIZE1),
        ("onislemci", r"^\s*import\b.*"),
        ("anahtar", _kelimeler(_QML_ANAHTAR)),
        ("sabit", r"\b(?:true|false|null|undefined|parent|root)\b"),
        ("tur", r"\b[A-Z][A-Za-z0-9_]*\b"),
        ("ozellik", r"\b[a-z_][\w.]*(?=\s*:(?!:))"),
        ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("yorum", r"/\*", r"\*/"), ("dize", r"`", r"(?<!\\)`")]),
    "json": ([
        ("yorum", r"//.*"),
        ("ozellik", _DIZE2 + r"(?=\s*:)"), ("dize", _DIZE2),
        ("sabit", r"\b(?:true|false|null)\b"), ("sayi", r"-?" + _SAYI),
    ], [("yorum", r"/\*", r"\*/")]),
    "markdown": ([
        ("baslik", r"^#{1,6}\s.*"), ("baslik", r"^(?:=+|-{2,})\s*$"),
        ("alinti", r"^\s*>.*"),
        ("liste", r"^\s*(?:[-*+]|\d+[.)])(?=\s)"), ("liste", r"^\s*(?:\*\s*){3,}$|^\s*(?:-\s*){3,}$"),
        ("kod", r"`[^`]+`"),
        ("kalin", r"\*\*[^*]+\*\*|__[^_]+__"),
        ("italik", r"(?<![\w*])\*[^*\s][^*]*\*(?!\*)|(?<![\w_])_[^_\s][^_]*_(?![\w_])"),
        ("baglanti", r"!?\[[^\]]*\]\([^)]*\)|<https?://[^>]+>|\bhttps?://[^\s)>\]]+"),
    ], [("kod", r"^\s*(?:```|~~~).*$", r"^\s*(?:```|~~~)"), ("yorum", r"<!--", r"-->")]),
    "kabuk": ([
        ("yorum", r"(?<![\w$#{])#.*"),
        ("dize", _DIZE2), ("dize", r"'[^']*'?"),
        ("degisken", r"\$(?:\{[^}]*\}|\w+|[@*#?$!0-9-])"),
        ("anahtar", _kelimeler("""if then else elif fi for while until do done case esac function in return local
            export readonly declare select time break continue exit set unset shift source alias trap eval exec""")),
        ("fonksiyon", r"^\s*[\w-]+(?=\s*\(\)\s*\{?)"),
        ("ozellik", r"\b[A-Za-z_]\w*(?==)"),
        ("sayi", r"\b\d+\b"),
    ], []),
    "html": ([
        ("onislemci", r"<!DOCTYPE[^>]*>|<\?[^?]*\?>|<!\[CDATA\["),
        ("etiket", r"</?[A-Za-z][\w:.-]*|/?>"),
        ("ozellik", r"\b[A-Za-z_:][\w:.-]*(?=\s*=)"),
        ("dize", _DIZE2), ("dize", _DIZE1),
        ("sabit", r"&[#\w]+;"),
    ], [("yorum", r"<!--", r"-->")]),
    "css": ([
        ("onislemci", r"@[\w-]+"),
        ("dize", _DIZE2), ("dize", _DIZE1),
        ("anahtar", r"!important\b"),
        ("ozellik", r"(?<![\w-])[a-zA-Z-]+(?=\s*:[^:{]*;|\s*:\s*[^{;]*$)"),
        ("sayi", r"#[0-9A-Fa-f]{3,8}\b|-?\b\d+(?:\.\d+)?(?:px|em|rem|%|pt|vh|vw|s|ms|deg|fr)?\b"),
        ("tur", r"[.#][A-Za-z_][\w-]*"),
        ("fonksiyon", r"\b[\w-]+(?=\()"),
        ("degisken", r"--[\w-]+|\$[\w-]+"),
    ], [("yorum", r"/\*", r"\*/")]),
    "c": ([
        ("onislemci", r"^\s*#\s*\w+.*"),
        ("yorum", r"//.*"), ("dize", r"(?:L|u8|u|U|R)?" + _DIZE2), ("dize", r"'(?:[^'\\]|\\.)*'"),
        ("anahtar", _kelimeler(_C_ANAHTAR)), ("sabit", r"\b(?:true|false|NULL|nullptr)\b"),
        ("tur", _kelimeler(_C_TUR) + r"|\b[A-Z][A-Za-z0-9_]*\b"), ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("yorum", r"/\*", r"\*/")]),
    "java": ([
        ("onislemci", r"@\w+"),
        ("yorum", r"//.*"), ("dize", _DIZE2), ("dize", r"'(?:[^'\\]|\\.)*'"),
        ("anahtar", _kelimeler("""abstract assert break case catch class continue default do else enum extends final
            finally for if implements import instanceof interface native new package private protected public return
            static strictfp super switch synchronized this throw throws transient try volatile while var val fun
            object when is in out override open data sealed companion lateinit suspend namespace using""")),
        ("sabit", r"\b(?:true|false|null)\b"),
        ("tur", r"\b(?:void|int|long|short|byte|char|boolean|float|double|String)\b|\b[A-Z][A-Za-z0-9_]*\b"),
        ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("yorum", r"/\*", r"\*/"), ("dize", r'"""', r'"""')]),
    "rust": ([
        ("onislemci", r"#!?\[[^\]]*\]"),
        ("yorum", r"//.*"), ("dize", r"b?" + _DIZE2),
        ("anahtar", _kelimeler("""as async await break const continue crate dyn else enum extern fn for if impl in let
            loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while""")),
        ("sabit", r"\b(?:true|false|None|Some|Ok|Err)\b"),
        ("tur", r"\b(?:i8|i16|i32|i64|i128|isize|u8|u16|u32|u64|u128|usize|f32|f64|bool|char|str|String)\b|\b[A-Z][A-Za-z0-9_]*\b"),
        ("fonksiyon", r"\b[a-z_][\w]*!?(?=\s*\()|\b\w+!"), ("sayi", _SAYI),
    ], [("yorum", r"/\*", r"\*/")]),
    "go": ([
        ("yorum", r"//.*"), ("dize", _DIZE2), ("dize", r"'(?:[^'\\]|\\.)*'"),
        ("anahtar", _kelimeler("""break case chan const continue default defer else fallthrough for func go goto if
            import interface map package range return select struct switch type var""")),
        ("sabit", r"\b(?:true|false|nil|iota)\b"),
        ("tur", r"\b(?:bool|byte|complex64|complex128|error|float32|float64|int|int8|int16|int32|int64|rune|string|uint|uint8|uint16|uint32|uint64|uintptr|any)\b|\b[A-Z][A-Za-z0-9_]*\b"),
        ("sayi", _SAYI), ("fonksiyon", _FONK),
    ], [("yorum", r"/\*", r"\*/"), ("dize", r"`", r"`")]),
    "ini": ([
        ("yorum", r"^\s*[#;].*"),
        ("baslik", r"^\s*\[[^\]]*\]"),
        ("ozellik", r"^\s*[\w.\-\[\]@/]+(?=\s*=)"),
        ("dize", _DIZE2), ("dize", _DIZE1),
        ("sabit", r"\b(?:true|false|yes|no|on|off|True|False)\b"), ("sayi", r"(?<![\w.])-?\d+(?:\.\d+)?\b"),
    ], []),
    "yaml": ([
        ("yorum", r"(?:^|\s)#.*"),
        ("onislemci", r"^(?:---|\.\.\.)\s*$|[&*][\w-]+|!![\w]+"),
        ("ozellik", r"^\s*(?:-\s+)?[\w.\-/\"' ]+?(?=\s*:(?:\s|$))"),
        ("dize", _DIZE2), ("dize", _DIZE1),
        ("sabit", r"\b(?:true|false|null|yes|no|on|off|True|False|Null)\b|~"),
        ("liste", r"^\s*-(?=\s)"), ("sayi", r"(?<![\w.])-?\d+(?:\.\d+)?\b"),
    ], []),
}


class _Dil:
    def __init__(self, kurallar, coklar):
        parcalar, self.turler = [], []
        for i, (tur, desen) in enumerate(kurallar):
            parcalar.append(f"(?P<k{i}>{desen})")
            self.turler.append(tur)
        self.cok = []
        for j, (tur, bas, son) in enumerate(coklar):
            parcalar.insert(j, f"(?P<m{j}>{bas})")   # çok satırlılar en önce (ör. """ dizesi " dizesinden önce)
            self.cok.append((tur, re.compile(son)))
        self.rx = re.compile("|".join(parcalar)) if parcalar else None


_DERLI = {}


def _dil(kimlik):
    if kimlik not in _KURALLAR:
        return None
    if kimlik not in _DERLI:
        _DERLI[kimlik] = _Dil(*_KURALLAR[kimlik])
    return _DERLI[kimlik]


_SOZCUK = re.compile(r"[^\W\d_]+(?:['’][^\W\d_]+)*")
_URL = re.compile(r"\b(?:https?://|www\.)\S+|\S+@\S+\.\w+")


class Vurgulayici(QSyntaxHighlighter):
    def __init__(self, belge, yazim=None):
        super().__init__(belge)
        self._dil = None
        self._dil_ad = "duz"
        self._yazim = yazim          # metin_yazim.Denetci ya da None
        self._yazim_acik = False
        self._zengin = False
        self._bicim = {}
        self._yazim_bicim = QTextCharFormat()
        self._yazim_zemin = QColor(255, 69, 58, 56)
        self._eslesme = []           # [(baş, son)] artan sırada
        self._baslar = []
        self._etkin = -1
        self._esl_bicim = QTextCharFormat()
        self._etkin_bicim = QTextCharFormat()
        self._etkin_dil = True       # büyük belgede sözdizimi renklendirmesi kapalı

    # ── Ayarlar ─────────────────────────────────────────────────
    def palet(self, p):
        def renk(ad, yedek="#888888"):
            return QColor(p.get(ad) or yedek)
        self._bicim = {}
        for tur in ("anahtar", "tur", "dize", "sayi", "yorum", "fonksiyon", "onislemci", "ozellik", "etiket", "sabit",
                    "baslik", "kalin", "italik", "kod", "baglanti", "liste", "alinti", "degisken"):
            f = QTextCharFormat()
            f.setForeground(renk(tur, p.get("metin")))
            if tur in ("anahtar", "baslik", "kalin"):
                f.setFontWeight(QFont.Weight.DemiBold if tur == "anahtar" else QFont.Weight.Bold)
            if tur in ("italik", "alinti") or (tur == "yorum" and p.get("yorumItalik")):
                f.setFontItalic(True)
            if tur == "baglanti":
                f.setFontUnderline(True)
            self._bicim[tur] = f
        self._yazim_bicim = QTextCharFormat()
        self._yazim_bicim.setUnderlineStyle(QTextCharFormat.UnderlineStyle.SpellCheckUnderline)
        self._yazim_bicim.setUnderlineColor(renk("yazimHata", "#FF453A"))
        z = QColor(renk("yazimHata", "#FF453A"))
        z.setAlphaF(0.22)
        self._yazim_zemin = z
        self._esl_bicim = QTextCharFormat()
        self._esl_bicim.setBackground(renk("eslesme", "#55FFD60A"))
        self._etkin_bicim = QTextCharFormat()
        self._etkin_bicim.setBackground(renk("eslesmeEtkin", "#FFD60A"))
        self._etkin_bicim.setForeground(renk("eslesmeEtkinMetin", "#1D1D1F"))

    def ayarla(self, dil=None, yazim=None, zengin=None, etkin=None):
        degisti = False
        if dil is not None and dil != self._dil_ad:
            self._dil_ad, self._dil = dil, _dil(dil)
            degisti = True
        if yazim is not None and yazim != self._yazim_acik:
            self._yazim_acik = yazim
            degisti = True
        if zengin is not None and zengin != self._zengin:
            self._zengin = zengin
            degisti = True
        if etkin is not None and etkin != self._etkin_dil:
            self._etkin_dil = etkin
            degisti = True
        return degisti

    def eslesmeler(self, liste, etkin):
        """Arama eşleşmelerini değiştirir; yalnız etkilenen bloklar yeniden boyanır."""
        belge = self.document()
        eski = set()
        for s, e in self._eslesme:
            eski.add(belge.findBlock(s).blockNumber())
        yeni_eski_etkin = self._eslesme[self._etkin] if 0 <= self._etkin < len(self._eslesme) else None
        self._eslesme = [tuple(x) for x in liste]
        self._baslar = [s for s, _ in self._eslesme]
        self._etkin = etkin
        bloklar = set(eski)
        for s, e in self._eslesme:
            bloklar.add(belge.findBlock(s).blockNumber())
        if yeni_eski_etkin:
            bloklar.add(belge.findBlock(yeni_eski_etkin[0]).blockNumber())
        if len(bloklar) > 4000:
            self.rehighlight()
            return
        for n in sorted(bloklar):
            b = belge.findBlockByNumber(n)
            if b.isValid():
                self.rehighlightBlock(b)

    def etkinDegistir(self, etkin):
        belge = self.document()
        eski = self._eslesme[self._etkin] if 0 <= self._etkin < len(self._eslesme) else None
        self._etkin = etkin
        for x in (eski, self._eslesme[etkin] if 0 <= etkin < len(self._eslesme) else None):
            if x:
                b = belge.findBlock(x[0])
                if b.isValid():
                    self.rehighlightBlock(b)

    # ── Boyama ──────────────────────────────────────────────────
    def highlightBlock(self, metin):
        n = len(metin)
        self.setCurrentBlockState(0)
        d = self._dil if (self._etkin_dil and not self._zengin) else None
        if d is not None and n < 20000:
            self._dil_boya(d, metin, n)
        if self._yazim_acik and self._yazim is not None and self._yazim.hazir and n < 20000 \
                and (self._zengin or self._dil_ad in ("duz", "markdown")):
            self._yazim_boya(metin)
        if self._eslesme:
            bas = self.currentBlock().position()
            son = bas + n
            i = max(0, bisect.bisect_left(self._baslar, bas) - 1)
            while i < len(self._eslesme):
                s, e = self._eslesme[i]
                if s >= son and not (s == son and e == s):
                    break
                if e > bas:
                    a, b = max(s, bas) - bas, min(e, son) - bas
                    if b > a:
                        if i == self._etkin:
                            self.setFormat(a, b - a, self._etkin_bicim)
                        else:
                            for k in range(a, b):   # renklendirmeyi koruyup yalnız zemini ekle
                                f = QTextCharFormat(self.format(k))
                                f.setBackground(self._esl_bicim.background())
                                self.setFormat(k, 1, f)
                i += 1

    def _dil_boya(self, d, metin, n):
        konum = 0
        onceki = self.previousBlockState()
        if onceki > 0 and onceki <= len(d.cok):
            tur, son_rx = d.cok[onceki - 1]
            m = son_rx.search(metin, 0)
            if m is None:
                self.setFormat(0, n, self._bicim[tur])
                self.setCurrentBlockState(onceki)
                return
            self.setFormat(0, m.end(), self._bicim[tur])
            konum = m.end()
        if d.rx is None:
            return
        while konum < n:
            m = d.rx.search(metin, konum)
            if m is None:
                break
            g = m.lastgroup
            s = m.start()
            if g[0] == "m":
                j = int(g[1:])
                tur, son_rx = d.cok[j]
                ms = son_rx.search(metin, m.end())
                if ms is None:
                    self.setFormat(s, n - s, self._bicim[tur])
                    self.setCurrentBlockState(j + 1)
                    return
                self.setFormat(s, ms.end() - s, self._bicim[tur])
                konum = ms.end()
            else:
                e = m.end()
                if e > s:
                    self.setFormat(s, e - s, self._bicim[d.turler[int(g[1:])]])
                    konum = e
                else:
                    konum = s + 1

    def _yazim_boya(self, metin):
        atla = [(m.start(), m.end()) for m in _URL.finditer(metin)]
        for m in _SOZCUK.finditer(metin):
            s, e = m.start(), m.end()
            if e - s < 2 or any(a <= s < b for a, b in atla):
                continue
            k = m.group()
            if k.isupper() and len(k) <= 5:       # kısaltma (TBMM, PDF)
                continue
            if any(c.isupper() for c in k[1:].split("'")[0]):   # AngoraOS, iPhone gibi özel adlar
                continue
            if not self._yazim.dogru(k):
                for i in range(s, e):
                    f = QTextCharFormat(self.format(i))
                    # Qt Quick dalgalı alt çizgiyi çizmez; düz alt çizgi + hata rengi kullanılır
                    f.setUnderlineStyle(QTextCharFormat.UnderlineStyle.SingleUnderline)
                    f.setUnderlineColor(self._yazim_bicim.underlineColor())
                    if f.background().style() == Qt.BrushStyle.NoBrush:
                        f.setBackground(self._yazim_zemin)   # Qt Quick alt çizgiyi yazı renginde çizer; hatayı zemin rengi belli eder
                    self.setFormat(i, 1, f)
