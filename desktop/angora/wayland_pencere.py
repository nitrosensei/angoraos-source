"""Açık uygulama pencereleri (mobil kabuk, phoc): wlr-foreign-toplevel-management protokolü.

KWin'de pencere listesi KWin betiğinden gelir; phoc'ta standart `zwlr_foreign_toplevel_manager_v1` vardır. pywayland
paketi gerekmesin diye Wayland'ın tel biçimi (wire format) burada doğrudan yazılır: yalnız sayı, metin ve dizi
argümanları kullanılır, dosya tanıtıcısı taşınmaz. Kabuğun kendi layer-shell yüzeyleri listeye girmez (yalnız
xdg_toplevel'ler).

Kullanım (Qt ana iş parçacığında): t = PencereIzci(); t.degisti.connect(...); t.liste → [{id, baslik, uygulama, etkin}]
"""
import os
import socket
import struct
import sys

from PySide6.QtCore import QObject, QSocketNotifier, Signal

YONETICI = "zwlr_foreign_toplevel_manager_v1"
# handle durum değerleri (protokol): maximized 0, minimized 1, activated 2, fullscreen 3
DURUM_BUYUK, DURUM_KUCUK, DURUM_ETKIN, DURUM_TAM = 0, 1, 2, 3


def _metin(s):
    b = s.encode("utf-8") + b"\0"
    return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)


class PencereIzci(QObject):
    degisti = Signal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self._s = None
        self._tampon = b""
        self._sonraki = 2              # 1 = wl_display
        self._nesne = {1: "wl_display"}
        self._yonetici = 0
        self._koltuk = 0
        self._surum = 0
        self._pen = {}                 # handle id → {baslik, uygulama, durum, hazir}
        self._sira = []                # açılış sırası (en yeni sonda); etkinleşen sona alınır
        self.liste = []
        self.bagli = False
        try:
            yer = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
            if not yer.startswith("/"):
                yer = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()), yer)
            self._s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            self._s.connect(yer)
            self._s.setblocking(False)
        except OSError as e:
            print("angora: Wayland pencere listesi açılamadı:", e, file=sys.stderr)
            self._s = None
            return
        self._bildirici = QSocketNotifier(self._s.fileno(), QSocketNotifier.Read, self)
        self._bildirici.activated.connect(self._oku)
        self._kayit = self._yeni("wl_registry")
        self._gonder(1, 1, struct.pack("<I", self._kayit))          # wl_display.get_registry

    # ── Tel biçimi ─────────────────────────────────────────────
    def _yeni(self, arayuz):
        i = self._sonraki
        self._sonraki += 1
        self._nesne[i] = arayuz
        return i

    def _gonder(self, nesne, islem, govde=b""):
        if not self._s:
            return
        try:
            self._s.sendall(struct.pack("<II", nesne, ((8 + len(govde)) << 16) | islem) + govde)
        except OSError as e:
            print("angora: Wayland yazılamadı:", e, file=sys.stderr)

    def _oku(self, *_):
        try:
            veri = self._s.recv(65536)
        except BlockingIOError:
            return
        except OSError:
            veri = b""
        if not veri:
            print("angora: Wayland bağlantısı kapandı (pencere listesi)", file=sys.stderr)
            self._bildirici.setEnabled(False)
            self._s.close()
            self._s = None
            self.bagli = False
            return
        self._tampon += veri
        degisti = False
        while len(self._tampon) >= 8:
            nesne, bb = struct.unpack_from("<II", self._tampon)
            boy, islem = bb >> 16, bb & 0xFFFF
            if boy < 8 or len(self._tampon) < boy:
                break
            govde = self._tampon[8:boy]
            self._tampon = self._tampon[boy:]
            try:
                degisti |= self._olay(nesne, islem, govde)
            except (struct.error, UnicodeDecodeError) as e:
                print("angora: Wayland olayı çözülemedi:", e, file=sys.stderr)
        if degisti:
            self._liste_kur()

    @staticmethod
    def _str(govde, yer):
        n = struct.unpack_from("<I", govde, yer)[0]
        s = govde[yer + 4:yer + 4 + max(0, n - 1)].decode("utf-8", "replace")
        return s, yer + 4 + n + (-n % 4)

    def _olay(self, nesne, islem, govde):
        arayuz = self._nesne.get(nesne)
        if arayuz == "wl_display":
            if islem == 0:                                              # error
                print("angora: Wayland hatası:", govde[8:].split(b"\0")[0].decode("utf-8", "replace"), file=sys.stderr)
            elif islem == 1:                                            # delete_id
                self._nesne.pop(struct.unpack_from("<I", govde)[0], None)
            return False
        if arayuz == "wl_registry":
            if islem == 0:                                              # global(name, interface, version)
                ad = struct.unpack_from("<I", govde)[0]
                ar, yer = self._str(govde, 4)
                surum = struct.unpack_from("<I", govde, yer)[0]
                if ar == YONETICI and not self._yonetici:
                    self._surum = min(surum, 3)
                    self._yonetici = self._bagla(ad, ar, self._surum)
                    self.bagli = True
                elif ar == "wl_seat" and not self._koltuk:
                    self._koltuk = self._bagla(ad, ar, 1)
            return False
        if arayuz == YONETICI:
            if islem == 0:                                              # toplevel(new_id)
                h = struct.unpack_from("<I", govde)[0]
                self._nesne[h] = "handle"
                self._pen[h] = {"baslik": "", "uygulama": "", "durum": [], "hazir": False}
            elif islem == 1:                                            # finished
                self._yonetici = 0
                self.bagli = False
            return False
        if arayuz == "handle":
            p = self._pen.get(nesne)
            if p is None:
                return False
            if islem == 0:
                p["baslik"] = self._str(govde, 0)[0]
            elif islem == 1:
                p["uygulama"] = self._str(govde, 0)[0]
            elif islem == 4:                                            # state(array<uint32>)
                n = struct.unpack_from("<I", govde)[0]
                p["durum"] = list(struct.unpack_from("<%dI" % (n // 4), govde, 4))
            elif islem == 5:                                            # done
                ilk = not p["hazir"]
                p["hazir"] = True
                if ilk or DURUM_ETKIN in p["durum"]:
                    if nesne in self._sira:
                        self._sira.remove(nesne)
                    self._sira.append(nesne)
                return True
            elif islem == 6:                                            # closed
                self._pen.pop(nesne, None)
                if nesne in self._sira:
                    self._sira.remove(nesne)
                self._gonder(nesne, 7)                                  # destroy
                return True
            return False
        return False

    def _bagla(self, ad, arayuz, surum):
        i = self._yeni(arayuz)
        self._gonder(self._kayit, 0, struct.pack("<I", ad) + _metin(arayuz) + struct.pack("<II", surum, i))
        return i

    def _liste_kur(self):
        l = []
        for h in reversed(self._sira):                                  # en son kullanılan önce
            p = self._pen.get(h)
            if p and p["hazir"]:
                l.append({"id": str(h), "baslik": p["baslik"], "uygulama": p["uygulama"],
                          "etkin": DURUM_ETKIN in p["durum"], "kucuk": DURUM_KUCUK in p["durum"],
                          "tam": DURUM_TAM in p["durum"], "buyuk": DURUM_BUYUK in p["durum"]})
        if l != self.liste:
            self.liste = l
            self.degisti.emit()

    # ── İstekler ───────────────────────────────────────────────
    def etkinlestir(self, kimlik):
        h = int(kimlik)
        if h in self._pen and self._koltuk:
            if DURUM_KUCUK in self._pen[h]["durum"]:
                self._gonder(h, 3)                                      # unset_minimized
            self._gonder(h, 4, struct.pack("<I", self._koltuk))         # activate(seat)

    def kapat(self, kimlik):
        h = int(kimlik)
        if h in self._pen:
            self._gonder(h, 5)                                          # close

    # Masaüstü Modu (tablette masaüstü kabuğu): Dock ve pencere menüsü bu istekleri kullanır.
    # Protokolde konum/boyut yoktur: pencereyi taşımak/boyutlandırmak kullanıcının (ve uygulamanın) işidir.
    def kucult(self, kimlik, acik=True):
        h = int(kimlik)
        if h in self._pen:
            self._gonder(h, 2 if acik else 3)                           # set_minimized / unset_minimized

    def buyut(self, kimlik, acik=None):
        """acik None: durumu tersine çevirir."""
        h = int(kimlik)
        if h in self._pen:
            if acik is None:
                acik = DURUM_BUYUK not in self._pen[h]["durum"]
            self._gonder(h, 0 if acik else 1)                           # set_maximized / unset_maximized

    def tamEkran(self, kimlik, acik=None):
        h = int(kimlik)
        if h in self._pen and self._surum >= 2:
            if acik is None:
                acik = DURUM_TAM not in self._pen[h]["durum"]
            self._gonder(h, 8, struct.pack("<I", 0)) if acik else self._gonder(h, 9)   # set_fullscreen(null) / unset

    def buyutmeleriKaldir(self):
        """Tüm pencerelerin büyütülmüş hâli kaldırılır (Masaüstü Moduna geçiş: pencereler serbest kalır)."""
        for h, p in self._pen.items():
            if DURUM_BUYUK in p["durum"]:
                self._gonder(h, 1)


if __name__ == "__main__":       # Tablette deneme: python3 -m angora.wayland_pencere
    from PySide6.QtCore import QCoreApplication, QTimer
    u = QCoreApplication(sys.argv)
    t = PencereIzci()
    t.degisti.connect(lambda: print(t.liste, flush=True))
    QTimer.singleShot(int(sys.argv[1]) if len(sys.argv) > 1 else 2000, u.quit)
    u.exec()
    print("bağlı:", t.bagli, "liste:", t.liste)
