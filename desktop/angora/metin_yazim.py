"""Yazım denetimi: hunspell (libhunspell-1.7) ile Türkçe + İngilizce. Kişisel sözlük:
~/.local/share/angora/metin/sozluk.txt (sağ tık → "Sözlüğe Ekle"). Sözlükler arka planda yüklenir (tr_TR büyük);
yüklenince hazir=True olur ve hazirOldu() çağrılır. Kitaplık ya da sözlük yoksa denetim sessizce kapalı kalır."""
import ctypes
import ctypes.util
import os
import threading

SOZLUK_DIZINLERI = ["/usr/share/hunspell", "/usr/share/myspell", "/usr/share/myspell/dicts"]
DILLER = ["tr_TR", "en_US"]


def _kisisel_yol():
    kok = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(kok, "angora", "metin", "sozluk.txt")


class _Hunspell:
    def __init__(self, lib, aff, dic):
        self.lib = lib
        self.kod = "utf-8"
        try:
            with open(aff, "rb") as f:
                for satir in f.read(4000).splitlines():
                    if satir.startswith(b"SET "):
                        self.kod = satir[4:].strip().decode("ascii", "replace").lower()
                        break
        except OSError:
            pass
        self.h = lib.Hunspell_create(aff.encode(), dic.encode())

    def _b(self, k):
        try:
            return k.encode(self.kod)
        except (UnicodeEncodeError, LookupError):
            return None

    def dogru(self, k):
        b = self._b(k)
        return b is not None and self.lib.Hunspell_spell(self.h, b) != 0

    def oneriler(self, k):
        b = self._b(k)
        if b is None:
            return []
        liste = ctypes.POINTER(ctypes.c_char_p)()
        n = self.lib.Hunspell_suggest(self.h, ctypes.byref(liste), b)
        sonuc = []
        for i in range(n):
            try:
                sonuc.append(liste[i].decode(self.kod, "replace"))
            except Exception:  # noqa: BLE001
                pass
        if n:
            self.lib.Hunspell_free_list(self.h, ctypes.byref(liste), n)
        return sonuc

    def ekle(self, k):
        b = self._b(k)
        if b is not None:
            self.lib.Hunspell_add(self.h, b)


class Denetci:
    def __init__(self, hazirOldu=None):
        self.hazir = False
        self._sozlukler = []
        self._kisisel = set()
        self._yoksay = set()
        self._onbellek = {}
        self._kilit = threading.Lock()
        self._geri = hazirOldu
        threading.Thread(target=self._yukle, daemon=True).start()

    def _yukle(self):
        ad = ctypes.util.find_library("hunspell-1.7") or "libhunspell-1.7.so.0"
        try:
            lib = ctypes.CDLL(ad)
        except OSError:
            return
        lib.Hunspell_create.restype = ctypes.c_void_p
        lib.Hunspell_create.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
        lib.Hunspell_spell.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        lib.Hunspell_spell.restype = ctypes.c_int
        lib.Hunspell_suggest.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.POINTER(ctypes.c_char_p)), ctypes.c_char_p]
        lib.Hunspell_suggest.restype = ctypes.c_int
        lib.Hunspell_free_list.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.POINTER(ctypes.c_char_p)), ctypes.c_int]
        lib.Hunspell_add.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        sozlukler = []
        for dil in DILLER:
            for d in SOZLUK_DIZINLERI:
                aff, dic = os.path.join(d, dil + ".aff"), os.path.join(d, dil + ".dic")
                if os.path.isfile(aff) and os.path.isfile(dic):
                    sozlukler.append(_Hunspell(lib, aff, dic))
                    break
        if not sozlukler:
            return
        try:
            with open(_kisisel_yol(), encoding="utf-8") as f:
                self._kisisel = {s.strip() for s in f if s.strip()}
        except OSError:
            pass
        with self._kilit:
            self._sozlukler = sozlukler
            self.hazir = True
        if self._geri:
            self._geri()

    def dogru(self, k):
        if not self.hazir:
            return True
        v = self._onbellek.get(k)
        if v is None:
            v = k in self._kisisel or k in self._yoksay or any(s.dogru(k) for s in self._sozlukler)
            if len(self._onbellek) > 200000:
                self._onbellek.clear()
            self._onbellek[k] = v
        return v

    def oneriler(self, k, en_cok=6):
        if not self.hazir:
            return []
        sonuc = []
        for s in self._sozlukler:
            for o in s.oneriler(k):
                if o not in sonuc:
                    sonuc.append(o)
        return sonuc[:en_cok]

    def ekle(self, k):
        self._kisisel.add(k)
        self._onbellek[k] = True
        yol = _kisisel_yol()
        try:
            os.makedirs(os.path.dirname(yol), exist_ok=True)
            with open(yol, "a", encoding="utf-8") as f:
                f.write(k + "\n")
        except OSError:
            pass

    def yoksay(self, k):
        self._yoksay.add(k)
        self._onbellek[k] = True
