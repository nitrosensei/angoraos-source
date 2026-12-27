"""AppImage penceresinin arka ucu (QML'de 'AppImage'): angora-appimage <dosya> (Dosyalar'da çift tık)."""
import os
import shutil

from PySide6.QtCore import QObject, Signal, Slot, Property

from . import appimage
from .servis import arka, baslat_arka


class AppImageArka(QObject):
    bilgiDegisti = Signal()
    bitti = Signal(bool, str)          # başarı, ileti

    def __init__(self, yol, parent=None):
        super().__init__(parent)
        self._yol = os.path.abspath(yol) if yol else ""
        self._bilgi = {"ad": appimage.dosyadan_ad(self._yol) if self._yol else "", "okunuyor": True}
        if self._yol:
            arka(lambda: appimage.bilgi_oku(self._yol), self._geldi)

    def _geldi(self, b):
        eski = self._bilgi.get("gecici")
        b = b or {}
        b["okunuyor"] = False
        self._bilgi = b
        if eski:
            shutil.rmtree(eski, ignore_errors=True)
        self.bilgiDegisti.emit()

    bilgi = Property("QVariantMap", lambda s: s._bilgi, notify=bilgiDegisti)
    yol = Property(str, lambda s: s._yol, constant=True)
    dosyaVar = Property(bool, lambda s: bool(s._yol) and os.path.isfile(s._yol), constant=True)
    gecerli = Property(bool, lambda s: appimage.tur(s._yol) in (1, 2) if s._yol else False, constant=True)
    fuseVar = Property(bool, lambda s: any(os.path.exists(p) for p in (
        "/usr/lib/x86_64-linux-gnu/libfuse.so.2", "/usr/lib/aarch64-linux-gnu/libfuse.so.2", "/lib/x86_64-linux-gnu/libfuse.so.2")),
        constant=True)

    @Property(str, constant=True)
    def boyutYazi(self):
        try:
            n = os.path.getsize(self._yol)
        except OSError:
            return ""
        return ("%.1f GB" % (n / 1e9) if n >= 1e9 else "%.0f MB" % (n / 1e6) if n >= 1e6 else "%.0f KB" % (n / 1e3)).replace(".", ",")

    @Slot()
    def ekle(self):
        def is_():
            try:
                appimage.ekle(self._yol, self._bilgi)
                baslat_arka(["notify-send", "-a", "AppImage", "-i", "application-x-executable",
                             "Uygulamalar'a eklendi", "“%s” Uygulamalar'da. Kaldırmak için: Mağaza → Yüklü." % (self._bilgi.get("ad") or "")])
                return True, ""
            except OSError as e:
                return False, e.strerror or str(e)
        arka(is_, lambda r: self.bitti.emit(*(r or (False, "Eklenemedi."))))

    @Slot(result=bool)
    def ac(self):
        """Eklemeden yalnız çalıştır: dosyaya çalıştırma izni verilir (yalnız kullanıcının kendi dosyası)."""
        try:
            kip = os.stat(self._yol).st_mode
            if not kip & 0o100:
                os.chmod(self._yol, kip | 0o755)
        except OSError:
            return False
        return baslat_arka([self._yol])

    def __del__(self):
        g = getattr(self, "_bilgi", {}).get("gecici") if isinstance(getattr(self, "_bilgi", None), dict) else None
        if g:
            shutil.rmtree(g, ignore_errors=True)
