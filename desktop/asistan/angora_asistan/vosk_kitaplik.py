"""libvosk.so için küçük ctypes sarmalayıcısı (Python vosk modülü ve bağımlılıkları gerekmez).

Kitaplık ve model angora-dikte paketiyle gelir (distro/modeller/kur.sh):
  /usr/lib/angora/vosk/libvosk.so          Vosk 0.3.45 (Apache-2.0)
  /usr/share/angora/asistan/vosk-tr        vosk-model-small-tr-0.3 (Apache-2.0)
Yalnız uyandırma sözcüğünün kullandığı işlevler sarılır. Tanici nesnesi tek iş parçacığından kullanılmalıdır.
"""
import ctypes
import json
import os

KITAPLIK_ADAYLARI = ("/usr/lib/angora/vosk/libvosk.so",
                     os.path.expanduser("~/.local/share/angora/asistan/vosk/libvosk.so"))
_k = None


class VoskHatasi(RuntimeError):
    pass


def kitaplik_yolu():
    return next((y for y in KITAPLIK_ADAYLARI if os.path.isfile(y)), None)


def _imzala(k):
    p, c, i, f = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_float
    for ad, donus, arg in (
            ("vosk_set_log_level", None, [i]), ("vosk_model_new", p, [c]), ("vosk_model_free", None, [p]),
            ("vosk_recognizer_new_grm", p, [p, f, c]), ("vosk_recognizer_free", None, [p]),
            ("vosk_recognizer_set_words", None, [p, i]), ("vosk_recognizer_accept_waveform", i, [p, c, i]),
            ("vosk_recognizer_result", c, [p]), ("vosk_recognizer_partial_result", c, [p]),
            ("vosk_recognizer_final_result", c, [p])):
        islev = getattr(k, ad)
        islev.restype, islev.argtypes = donus, arg
    return k


def yukle():
    """Kitaplığı bir kez yükler; yoksa ya da açılamıyorsa VoskHatasi."""
    global _k
    if _k is None:
        yol = kitaplik_yolu()
        if yol is None:
            raise VoskHatasi("libvosk.so kurulu değil (angora-dikte paketi)")
        try:
            _k = _imzala(ctypes.CDLL(yol))
        except (OSError, AttributeError) as e:
            raise VoskHatasi(f"libvosk.so açılamadı: {e}") from e
        _k.vosk_set_log_level(-1)
    return _k


class Model:
    def __init__(self, dizin):
        self._k = yukle()
        self._p = self._k.vosk_model_new(os.fsencode(dizin))
        if not self._p:
            raise VoskHatasi(f"Vosk modeli açılamadı: {dizin}")

    def __del__(self):
        if getattr(self, "_p", None):
            self._k.vosk_model_free(self._p)
            self._p = None


class Tanici:
    """Yalnız verilen sözcükleri tanır; geri kalan her şey "[unk]" olur."""

    def __init__(self, model, ornek, sozcukler):
        self._k, self._model = model._k, model            # model, tanıyıcıdan önce bırakılmasın
        gramer = json.dumps(list(sozcukler) + ["[unk]"], ensure_ascii=False).encode()
        self._p = self._k.vosk_recognizer_new_grm(model._p, float(ornek), gramer)
        if not self._p:
            raise VoskHatasi("Vosk tanıyıcısı oluşturulamadı")
        self._k.vosk_recognizer_set_words(self._p, 1)     # sonuçta sözcük zamanı ve güveni de olsun

    @staticmethod
    def _coz(ham):
        try:
            return json.loads((ham or b"{}").decode("utf-8", "replace"))
        except ValueError:
            return {}

    def besle(self, pcm):
        """16 bit tek kanal PCM; bir söz öbeği bittiyse True (sonuc() okunur)."""
        return self._k.vosk_recognizer_accept_waveform(self._p, pcm, len(pcm)) == 1

    def sonuc(self):
        return self._coz(self._k.vosk_recognizer_result(self._p))

    def ara(self):
        return self._coz(self._k.vosk_recognizer_partial_result(self._p))

    def son(self):
        return self._coz(self._k.vosk_recognizer_final_result(self._p))

    def __del__(self):
        if getattr(self, "_p", None):
            self._k.vosk_recognizer_free(self._p)
            self._p = None
