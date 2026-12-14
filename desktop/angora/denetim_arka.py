"""AngoraOS Mobile Kontrol Merkezi ek denetimleri: QML'de 'Denetim' (yalnız mobil kabukta).

- Ekran Kaydı: wf-recorder (wlr-screencopy; phoc destekliyor). Görüntü ekranın dönüşüne göre düzeltilir,
  H.264 MP4 olarak Videolar klasörüne yazılır. Ses kaydedilmez.
- Gece Işığı burada değil: phoc'un hwcomposer çıkışı renk tablosunu (wlr-gamma-control) desteklemiyor ("gamma control
  of output failed"); sıcak renk kabukta dokunuşu geçiren yarı saydam bir katmanla verilir (GeceIsigi.qml).
"""
import json
import os
import shutil
import signal
import subprocess
import time

from PySide6.QtCore import QObject, QProcess, Signal, Slot, Property, QTimer


def _videolar():
    try:
        r = subprocess.run(["xdg-user-dir", "VIDEOS"], capture_output=True, text=True, timeout=3)
        d = r.stdout.strip()
        if r.returncode == 0 and d and d != os.path.expanduser("~"):
            return d
    except (OSError, subprocess.TimeoutExpired):
        pass
    return os.path.expanduser("~/Videolar")


def _donus_suzgeci():
    """Çıkışın dönüşü (wlr-randr) → ham kareyi ekranda görüldüğü gibi çeviren ffmpeg süzgeci."""
    try:
        r = subprocess.run(["wlr-randr", "--json"], capture_output=True, text=True, timeout=3)
        cikis = (json.loads(r.stdout) or [{}])[0]
        d = str(cikis.get("transform", "normal"))
    except (OSError, ValueError, subprocess.TimeoutExpired, IndexError):
        d = "normal"
    return {"90": "transpose=1", "180": "hflip,vflip", "270": "transpose=2",
            "flipped": "hflip", "flipped-90": "transpose=3", "flipped-180": "vflip", "flipped-270": "transpose=0"}.get(d, "")


def _bildir(baslik, govde):
    """Bildirim Merkezi'ne (kabuğun bildirim sunucusu) düşer."""
    try:
        subprocess.Popen(["notify-send", "-a", "Ekran Kaydı", "-i", "media-record", baslik, govde],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass


class DenetimArka(QObject):
    degisti = Signal()
    kayitBitti = Signal(bool, str)         # başarılı mı, dosya yolu ya da hata iletisi

    def __init__(self):
        super().__init__()
        self._surec = None
        self._yol = ""
        self._baslangic = 0.0

    kayitVar = Property(bool, lambda s: bool(shutil.which("wf-recorder")), constant=True)
    kayitta = Property(bool, lambda s: s._surec is not None, notify=degisti)
    kayitBaslangic = Property(float, lambda s: s._baslangic * 1000, notify=degisti)

    @Slot()
    def kayitBasla(self):
        if self._surec is not None or not shutil.which("wf-recorder"):
            return
        dizin = _videolar()
        os.makedirs(dizin, exist_ok=True)
        self._yol = os.path.join(dizin, time.strftime("Ekran Kaydı %Y-%m-%d %H.%M.%S.mp4"))
        arg = ["-f", self._yol, "-c", "libx264", "-p", "preset=ultrafast", "-p", "crf=26", "-x", "yuv420p"]
        suzgec = _donus_suzgeci()
        if suzgec:
            arg += ["-F", suzgec]
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.MergedChannels)
        s.finished.connect(self._bitti)
        s.start("wf-recorder", arg)
        if not s.waitForStarted(3000):
            self.kayitBitti.emit(False, "Ekran kaydı başlatılamadı.")
            return
        self._surec = s
        self._baslangic = time.time()
        self.degisti.emit()

    @Slot()
    def kayitDur(self):
        if self._surec is None:
            return
        # wf-recorder SIGINT ile dosyayı düzgün kapatır (MP4 dizini yazılır)
        os.kill(int(self._surec.processId()), signal.SIGINT)
        QTimer.singleShot(8000, lambda s=self._surec: s.kill() if s.state() != QProcess.NotRunning else None)

    def _bitti(self, *_):
        cikti = bytes(self._surec.readAll()).decode(errors="replace") if self._surec else ""
        self._surec = None
        self.degisti.emit()
        if os.path.exists(self._yol) and os.path.getsize(self._yol) > 1024:
            self.kayitBitti.emit(True, self._yol)
            sure = int(time.time() - self._baslangic)
            _bildir("Ekran kaydı kaydedildi", "%s (%d:%02d) Videolar klasöründe." % (os.path.basename(self._yol), sure // 60, sure % 60))
        else:
            try:
                os.remove(self._yol)
            except OSError:
                pass
            print("angora: ekran kaydı:", cikti[-400:])
            self.kayitBitti.emit(False, "Kayıt kaydedilemedi.")
            _bildir("Ekran kaydı kaydedilemedi", "Kayıt dosyası oluşmadı.")
        self._baslangic = 0.0
