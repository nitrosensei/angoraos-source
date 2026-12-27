"""Kurulum Yardımcısı arka ucu (kurulumdan sonraki ilk açılış). QML'de 'Yardimci'."""
import json
import pwd

from PySide6.QtCore import QObject, Signal, Slot, QProcess

BITIRICI = "/usr/lib/angora/angora-ilk-bitir"


class YardimciArka(QObject):
    bitti = Signal(bool, str)

    def __init__(self):
        super().__init__()
        self._surec = None

    @Slot(result="QVariantMap")
    def sistemDili(self):
        """Kurulum ekranında seçilen dil ve klavye (/etc/default/locale, /etc/default/keyboard)."""
        import re
        dil, klavye = "tr_TR.UTF-8", "tr"
        try:
            m = re.search(r'^LANG="?([^"\n]+)', open("/etc/default/locale").read(), re.M)
            dil = m.group(1) if m else dil
        except OSError:
            pass
        try:
            k = open("/etc/default/keyboard").read()
            d = re.search(r'^XKBLAYOUT="?([^"\n,]*)', k, re.M)
            c = re.search(r'^XKBVARIANT="?([^"\n,]*)', k, re.M)
            if d and d.group(1):
                klavye = d.group(1) + (f"({c.group(1)})" if c and c.group(1) else "")
        except OSError:
            pass
        return {"dil": dil, "klavye": klavye}

    @Slot(str, result=bool)
    def hesapVar(self, ad):
        try:
            pwd.getpwnam(ad)
            return True
        except KeyError:
            return False

    @Slot(result="QVariantMap")
    def secenekler(self):
        """Son adımdaki öneriler: az bellek (hafif kip) ve bu bilgisayarda Windows diski (Windows'tan Taşı)."""
        from . import hafif, windows_tasi
        from .araclar import calistir
        mb = hafif.ram_mb()
        k, c = calistir(windows_tasi.LSBLK, zaman=10)
        try:
            windows = bool(windows_tasi.bolumleri_ayikla(json.loads(c))) if k == 0 else False
        except ValueError:
            windows = False
        return {"ram": mb, "hafif": hafif.onerilir(mb), "windows": windows}

    @Slot("QVariantMap")
    def bitir(self, ayar):
        if self._surec:
            return
        s = QProcess(self)
        self._surec = s

        def son(kod, _d):
            cikti = bytes(s.readAllStandardOutput()).decode(errors="replace")
            hata = next((x[5:] for x in cikti.splitlines() if x.startswith("HATA ")), "")
            if not hata and kod != 0:
                hata = bytes(s.readAllStandardError()).decode(errors="replace").strip().splitlines()[-1:] or ["Bilinmeyen hata"]
                hata = hata[0]
            self._surec = None
            self.bitti.emit(kod == 0 and "BITTI" in cikti, hata)
        s.finished.connect(son)
        s.start("sudo", ["-n", BITIRICI])
        s.write(json.dumps(dict(ayar)).encode())
        s.closeWriteChannel()

    @Slot(str)
    def klavyeUygula(self, duzen):
        """Klavye düzenini bu oturumda hemen uygular (parola yazarken doğru düzen olsun); kalıcı ayar bitirirken yazılır."""
        import os
        import subprocess
        yol = os.path.expanduser("~/.config/kxkbrc")
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        with open(yol, "w") as f:
            f.write(f"[Layout]\nLayoutList={duzen}\nUse=true\n")
        subprocess.Popen(["dbus-send", "--session", "--type=signal", "/Layouts", "org.kde.keyboard.reloadConfig"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
