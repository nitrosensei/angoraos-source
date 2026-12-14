"""Emoji ve Simgeler arka ucu. QML'de 'Emoji'."""
import json
import os
import subprocess

from PySide6.QtCore import QObject, Slot, QTimer

from . import araclar

VERI = os.path.join(os.environ.get("ANGORA_KOK", "/usr/share/angora"), "emoji.json")


class EmojiArka(QObject):
    def __init__(self):
        super().__init__()
        try:
            with open(VERI, encoding="utf-8") as f:
                self._liste = json.load(f)
        except (OSError, ValueError):
            self._liste = []

    @Slot(result="QVariantList")
    def liste(self):
        return self._liste

    # Son kullanılanlar ayrı dosyada: kabuk ayarlar.json'u kendi belleğinden yeniden yazdığı için orada kaybolurdu
    SON = os.path.join(araclar.AYAR_DIZINI, "emoji-son.json")

    def _sonlar(self):
        try:
            with open(self.SON, encoding="utf-8") as f:
                return [e for e in json.load(f) if isinstance(e, str)]
        except (OSError, ValueError):
            return []

    @Slot(result="QStringList")
    def sonlar(self):
        return self._sonlar()[:16]

    @Slot(str)
    def sec(self, emoji):
        """Son kullanılanlara ekle, panoya koy, pencere kapanınca önceki uygulamaya yapıştır."""
        sonlar = [emoji] + [e for e in self._sonlar() if e != emoji]
        try:
            os.makedirs(araclar.AYAR_DIZINI, exist_ok=True)
            with open(self.SON, "w", encoding="utf-8") as f:
                json.dump(sonlar[:32], f, ensure_ascii=False)
        except OSError:
            pass
        subprocess.run(["wl-copy", "--", emoji], timeout=5)
        from PySide6.QtGui import QGuiApplication
        for p in QGuiApplication.topLevelWindows():
            p.hide()
        # Klavye odağı önceki pencereye dönsün, sonra Ctrl+V
        QTimer.singleShot(180, lambda: (subprocess.Popen(["/usr/lib/angora/angora-yapistir"]), QTimer.singleShot(400, QGuiApplication.quit)))

    # ── Memoji ──────────────────────────────────────────────────
    MEMOJI = os.path.join(araclar.AYAR_DIZINI, "memoji.json")

    @Slot(result="QVariantList")
    def memojiler(self):
        try:
            with open(self.MEMOJI, encoding="utf-8") as f:
                return [m for m in json.load(f) if isinstance(m, dict)]
        except (OSError, ValueError):
            return []

    @Slot("QVariantList")
    def memojiKaydet(self, liste):
        if hasattr(liste, "toVariant"):
            liste = liste.toVariant()
        os.makedirs(araclar.AYAR_DIZINI, exist_ok=True)
        gecici = self.MEMOJI + ".tmp"
        with open(gecici, "w", encoding="utf-8") as f:
            json.dump(list(liste), f, ensure_ascii=False)
        os.replace(gecici, self.MEMOJI)

    # Çıkartmalar (Mark 2, 3B): Memoji Stüdyosu kaydederken her ifadeyi şeffaf PNG olarak önbelleğe yazar;
    # emoji seçici bunları gösterir, yoksa kendisi üretir. ~/.cache/angora/memoji/<kimlik>/<ifade>.png
    ONBELLEK = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "angora", "memoji")

    # Model değişince (güncelleme) eski çıkartmalar geçersiz: klasördeki ".model" damgası tutmazsa silinir
    MODEL_ADAYLARI = ("/usr/share/angora/memoji3b/memoji3b.npz",
                      os.path.join(os.path.dirname(__file__), "..", "memoji3b", "memoji3b.npz"))

    @classmethod
    def _model_damgasi(cls):
        for y in cls.MODEL_ADAYLARI:
            try:
                s = os.stat(y)
                return f"{s.st_size}-{int(s.st_mtime)}"
            except OSError:
                continue
        return ""

    @Slot(str, str, result=str)
    def cikartmaYolu(self, kimlik, ifade):
        kimlik = "".join(c for c in str(kimlik) if c.isalnum() or c in "-_") or "memoji"
        d = os.path.join(self.ONBELLEK, kimlik)
        os.makedirs(d, exist_ok=True)
        damga, dosya = self._model_damgasi(), os.path.join(d, ".model")
        if damga:
            try:
                with open(dosya, encoding="utf-8") as f:
                    eski = f.read().strip()
            except OSError:
                eski = None
            if eski != damga:
                for ad in os.listdir(d):
                    if ad.endswith(".png"):
                        try:
                            os.remove(os.path.join(d, ad))
                        except OSError:
                            pass
                with open(dosya, "w", encoding="utf-8") as f:
                    f.write(damga)
        return os.path.join(d, ifade + ".png")

    @Slot(str, result=str)
    def adres(self, yol):
        """Yerel yol → QML'nin yükleyebileceği file:// adresi (Windows sürücü harfleri dahil)."""
        from PySide6.QtCore import QUrl
        return QUrl.fromLocalFile(yol).toString()

    @Slot(str, result=bool)
    def dosyaVar(self, yol):
        return os.path.isfile(yol)

    @Slot(str)
    def cikartmalariSil(self, kimlik):
        import shutil
        kimlik = "".join(c for c in str(kimlik) if c.isalnum() or c in "-_")
        if kimlik:
            shutil.rmtree(os.path.join(self.ONBELLEK, kimlik), ignore_errors=True)

    @Slot(result=str)
    def gecici(self):
        """Çıkartma görüntüsü için geçici PNG yolu."""
        d = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "angora-memoji")
        os.makedirs(d, exist_ok=True)
        return os.path.join(d, "cikartma.png")

    @Slot(str)
    def cikartmaSec(self, yol):
        """Memoji çıkartmasını resim olarak panoya koy ve önceki uygulamaya yapıştır."""
        try:
            with open(yol, "rb") as f:
                subprocess.run(["wl-copy", "--type", "image/png"], stdin=f, timeout=5)
        except (OSError, subprocess.SubprocessError):
            return
        from PySide6.QtGui import QGuiApplication
        for p in QGuiApplication.topLevelWindows():
            p.hide()
        QTimer.singleShot(180, lambda: (subprocess.Popen(["/usr/lib/angora/angora-yapistir"]), QTimer.singleShot(400, QGuiApplication.quit)))

    @Slot(str, result=bool)
    def profilResmiYap(self, yol):
        """Memoji'yi hesap resmi yap: ~/.face (SDDM ve kabuk bunu okur)."""
        import shutil
        try:
            shutil.copyfile(yol, os.path.expanduser("~/.face"))
            os.chmod(os.path.expanduser("~/.face"), 0o644)
            from . import araclar
            araclar.giris_esitle()
            return True
        except OSError:
            return False
