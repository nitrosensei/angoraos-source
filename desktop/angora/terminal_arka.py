"""Sistem Ayarları → Uygulamalar → Terminal: renk düzeni, saydamlık, yazı. Terminal (GNOME Console) bunların çoğunu
destekler ama kendi penceresinde göstermez. Ayarlar onun gsettings anahtarlarına yazılır; açık pencereler anında değişir.
Renk düzeni ve saydamlık tek bir özel düzen (custom-liveries) olarak durur; kullanıcının başka düzenlerine dokunulmaz."""
import re

from PySide6.QtCore import QObject, Property, Signal, Slot

from .araclar import calistir
from .servis import arka

SEMA = "org.gnome.Console"
# AngoraOS'un düzeni. İki kimlik dönüşümlü yazılır: Terminal, seçili kimlik değişmedikçe düzenin yeni içeriğini okumaz.
KIMLIKLER = ("a4e60c1e-05a0-4d7e-9c41-616e676f7261", "a4e60c1e-05a0-4d7e-9c41-616e676f7262")
EN_COK = 0.9                                         # daha saydamında yazı okunmaz

# kimlik, ad, yazı, zemin, 16 renk (siyah kırmızı yeşil sarı mavi mor camgöbeği beyaz + parlakları)
_ANGORA = "241f31 ff5f57 30d158 ffd60a 0a84ff bf5af2 40c8e0 d1d1d6 6e6e73 ff8a84 6ee787 ffe566 64b5ff da8fff 7fe3f5 ffffff"
TEMALAR = [
    ("angora", "Angora Koyu", "f5f5f7", "1c1c1e", _ANGORA),
    ("siyah", "Siyah", "ffffff", "000000", _ANGORA),
    ("gece", "Gece Mavisi", "dce4f5", "0f1730", "1a2340 ff6b7d 5fd7a0 ffd479 6ea8ff c792ea 5fd3e8 c5d0e6 55638a ff8fa0 86e8bb ffe29e 96c0ff dab0f5 8ee4f2 ffffff"),
    ("orman", "Orman", "e3efe4", "10231a", "1b3327 f2777a 6fd08c e6c767 6fb3d9 c49ae0 66cfc0 c9d8cb 56705f ff9a9c 93e6ab f5dc8c 95cbea d9b8ef 8fe6d9 ffffff"),
    ("erguvan", "Erguvan", "f7e6f1", "2a1026", "3d1d38 ff6b8b 7ddf9a ffc66b 8fa8ff f08be0 74d3e6 e2cadb 80607a ff93ab a1efb7 ffd998 b2c3ff f9b0ee 9de6f4 ffffff"),
    ("kehribar", "Kehribar", "ffb84d", "1a1206", "2b1f0c ff7043 c0ca33 ffca28 ffa040 ff8a65 ffd180 ffcc80 7a5a26 ff8a65 d4e157 ffe082 ffb74d ffab91 ffe0b2 fff3e0"),
    ("kagit", "Kâğıt", "2b2b2e", "fbfaf6", "2b2b2e c0392b 1e8449 9a6a00 1f5fbf 8e44ad 0e7c86 b9b6ad 6e6e73 d64541 27a35b b98200 3b7ddd a55bc4 1498a4 8a8780"),
]


def _uc(h):
    return "(%s)" % ", ".join("%.4f" % (int(h[i:i + 2], 16) / 255) for i in (0, 2, 4))


def tema_bul(kimlik):
    return next((t for t in TEMALAR if t[0] == kimlik), TEMALAR[0])


def duzen(kimlik, saydamlik, uuid=KIMLIKLER[0]):
    """Terminal'in beklediği düzen (GVariant metni). Renkler 0..1 arası üçlü, saydamlık 0 = tam dolu."""
    t = tema_bul(kimlik)
    p = "{'foreground': <%s>, 'background': <%s>, 'transparency': <%.2f>, 'colours': <[%s]>}" % (
        _uc(t[2]), _uc(t[3]), min(EN_COK, max(0.0, float(saydamlik))), ", ".join(_uc(r) for r in t[4].split()))
    return "{'uuid': <'%s'>, 'name': <'%s'>, 'night': <%s>, 'day': <%s>}" % (uuid, t[0], p, p)


def parcala(metin):
    """a{sv} metnini {anahtar: '<değer>'} yapar: tırnak ve parantez derinliği sayılır."""
    s = (metin or "").strip()
    s = re.sub(r"^@a\{sv\}\s*", "", s)
    if not (s.startswith("{") and s.endswith("}")):
        return {}
    parcalar, derin, tirnak, bas, i = [], 0, "", 1, 1
    son = len(s) - 1
    while i < son:
        c = s[i]
        if tirnak:
            if c == "\\":
                i += 1
            elif c == tirnak:
                tirnak = ""
        elif c in "'\"":
            tirnak = c
        elif c in "{[(<":
            derin += 1
        elif c in "}])>":
            derin -= 1
        elif c == "," and derin == 0:
            parcalar.append(s[bas:i])
            bas = i + 1
        i += 1
    parcalar.append(s[bas:son])
    d = {}
    for p in parcalar:
        m = re.match(r"\s*'([^']+)'\s*:\s*(<.*>)\s*$", p, re.S)
        if m:
            d[m.group(1)] = m.group(2)
    return d


def birlestir(eski, yeni, uuid=KIMLIKLER[0]):
    """Kullanıcının kendi düzenleri korunur; yalnız AngoraOS'unki yazılır (yeni boşsa kaldırılır)."""
    d = parcala(eski)
    for k in KIMLIKLER:
        d.pop(k, None)
    if yeni:
        d[uuid] = "<%s>" % yeni
    return "{%s}" % ", ".join("'%s': %s" % x for x in d.items()) if d else "@a{sv} {}"


def coz(secili, duzenler):
    """(tema kimliği, saydamlık). Seçili düzen bizimki değilse tema boş döner (Terminal'in kendi renkleri)."""
    secili = (secili or "").strip().strip("'")
    ham = parcala(duzenler).get(secili, "") if secili in KIMLIKLER else ""
    ad = re.search(r"'name': <'([a-z]+)'>", ham)
    s = re.search(r"'transparency': <([0-9.]+)>", ham)
    return (ad.group(1) if ad else ""), (float(s.group(1)) if s else 0.0)


def _al(anahtar):
    k, c = calistir(["gsettings", "get", SEMA, anahtar], zaman=5)
    return c.strip() if k == 0 else ""


def _yaz(anahtar, deger):
    return calistir(["gsettings", "set", SEMA, anahtar, deger], zaman=5)[0] == 0


class TerminalArka(QObject):
    degisti = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._d = {"var": False, "tema": "", "saydamlik": 0.0, "sistemYazi": True, "yazi": "", "boyut": 1.0, "zil": True}

    @Slot()
    def yenile(self):
        def is_():
            if not _al("livery"):
                return {"var": False}
            tema, s = coz(_al("livery"), _al("custom-liveries"))
            return {"var": True, "tema": tema, "saydamlik": s if _al("transparency") == "true" else 0.0,
                    "boyut": float(re.sub(r"[^0-9.]", "", _al("font-scale")) or 1), "zil": _al("audible-bell") != "false"}

        def geldi(d):
            self._d.update(d or {})
            self.degisti.emit()
        arka(is_, geldi)

    @Property("QVariantMap", notify=degisti)
    def durum(self):
        return self._d

    @Property("QVariantList", constant=True)
    def temalar(self):
        return [{"id": t[0], "ad": t[1], "yazi": "#" + t[2], "zemin": "#" + t[3], "renkler": ["#" + r for r in t[4].split()]} for t in TEMALAR]

    @Slot(str, float)
    def gorunum(self, tema, saydamlik):
        """Boş tema + 0 saydamlık: Terminal'in kendi renklerine dön."""
        s = min(EN_COK, max(0.0, saydamlik))
        if tema or s > 0:
            tema = tema_bul(tema)[0]
        self._d.update(tema=tema, saydamlik=s)
        self.degisti.emit()

        def is_():
            if not tema:
                calistir(["gsettings", "reset", SEMA, "livery"], zaman=5)
                calistir(["gsettings", "reset", SEMA, "transparency"], zaman=5)
                return _yaz("custom-liveries", birlestir(_al("custom-liveries"), ""))
            u = KIMLIKLER[_al("livery").strip("'") == KIMLIKLER[0]]
            return (_yaz("custom-liveries", birlestir(_al("custom-liveries"), duzen(tema, s, u), u))
                    and _yaz("livery", "'%s'" % u) and _yaz("transparency", "true" if s > 0 else "false"))
        arka(is_, lambda r: None if r else self.yenile())

    @Slot(float)
    def boyut(self, oran):
        oran = round(min(2.5, max(0.6, oran)), 2)
        self._d.update(boyut=oran)
        self.degisti.emit()
        arka(lambda: _yaz("font-scale", str(oran)), lambda r: None if r else self.yenile())

    @Slot(bool)
    def zil(self, acik):
        self._d.update(zil=acik)
        self.degisti.emit()
        arka(lambda: _yaz("audible-bell", "true" if acik else "false"), lambda r: None if r else self.yenile())
