"""Yüz Tanıma (AngoraOS Mobile): QML'de 'Yuz'. Kamera ve tanıma ayrı süreçte çalışır (yuz_tanima.py); bu nesne o
süreci başlatır, komut yollar ve olaylarını QML'e özellik/sinyal olarak verir. Kabukta kilit ekranı (doğrulama),
Ayarlar'da Hesap → Yüz Tanıma (kayıt) ve Hoş Geldiniz yardımcısı (kayıt, hesap resmi çekme) kullanır.

Özellikler: destekleniyor (model + OpenCV + ön kamera eklentisi var), kayitli, calisiyor, durum, ileti, ilerleme,
            onizleme (son önizleme karesinin file:// adresi; her karede değişir)
Sinyal: sonuc(is, ok, ileti) — is: kaydet | dogrula | foto
"""
import json
import os
import sys

from PySide6.QtCore import QObject, QProcess, QProcessEnvironment, Signal, Slot, Property

from . import yuz_tanima


class YuzArka(QObject):
    degisti = Signal()
    sonuc = Signal(str, bool, str)

    def __init__(self):
        super().__init__()
        self._surec = None
        self._durum = ""
        self._ileti = ""
        self._ilerleme = 0.0
        self._onizleme = ""
        self._calisiyor = ""          # süren iş: kaydet | dogrula | foto | ""
        self._destek = yuz_tanima.destekleniyor()
        self._kayitli = yuz_tanima.kayitli()
        self._tampon = b""

    destekleniyor = Property(bool, lambda s: s._destek, constant=True)
    kayitli = Property(bool, lambda s: s._kayitli, notify=degisti)
    calisiyor = Property(str, lambda s: s._calisiyor, notify=degisti)
    durum = Property(str, lambda s: s._durum, notify=degisti)
    ileti = Property(str, lambda s: s._ileti, notify=degisti)
    ilerleme = Property(float, lambda s: s._ilerleme, notify=degisti)
    onizleme = Property(str, lambda s: s._onizleme, notify=degisti)

    # Kullanım yerleri (Ayarlar → Yüz Tanıma, iPadOS gibi): kilidi açma ve Parolalar (Anahtar Zinciri).
    # Ayrı dosyada durur; yüz verisine (~/.config/angora/yuz/) dokunulmaz. Varsayılan: ikisi de açık.
    _KULLANIM = os.path.expanduser("~/.config/angora/yuz-kullanim.json")

    def _kullanim(self):
        try:
            with open(self._KULLANIM, encoding="utf-8") as f:
                d = json.load(f)
            return d if isinstance(d, dict) else {}
        except (OSError, ValueError):
            return {}

    kilitIcin = Property(bool, lambda s: s._kullanim().get("kilit", True) is not False, notify=degisti)
    parolalarIcin = Property(bool, lambda s: s._kullanim().get("parolalar", True) is not False, notify=degisti)

    @Slot(str, bool)
    def kullanimAyarla(self, ne, acik):
        """ne: kilit | parolalar"""
        if ne not in ("kilit", "parolalar"):
            return
        d = self._kullanim()
        d[ne] = bool(acik)
        try:
            os.makedirs(os.path.dirname(self._KULLANIM), exist_ok=True)
            with open(self._KULLANIM + ".yeni", "w", encoding="utf-8") as f:
                json.dump(d, f)
            os.replace(self._KULLANIM + ".yeni", self._KULLANIM)
        except OSError:
            pass
        self.degisti.emit()

    @Slot()
    def yenile(self):
        """Başka bir süreç (ör. Ayarlar) kaydı ya da kullanım yerlerini değiştirmiş olabilir."""
        self._kayitli = yuz_tanima.kayitli()
        self.degisti.emit()

    @Slot(result=bool)
    def kodVar(self):
        """Kilit ekranı kodu ayarlı mı (Yüz Tanıma yalnız kodla birlikte kullanılır; kod her zaman yedektir)."""
        return os.path.exists(os.path.expanduser("~/.config/angora/kilit-kodu"))

    # ── Yardımcı süreç ─────────────────────────────────────────
    def _gonder(self, komut):
        if not self._destek:
            return False
        if self._surec is None or self._surec.state() == QProcess.NotRunning:
            s = QProcess(self)
            ortam = QProcessEnvironment.systemEnvironment()
            ortam.insert("PYTHONUNBUFFERED", "1")
            s.setProcessEnvironment(ortam)
            s.setProcessChannelMode(QProcess.SeparateChannels)
            s.readyReadStandardOutput.connect(self._oku)
            s.readyReadStandardError.connect(lambda: self._hata_oku(s))
            s.finished.connect(self._bitti)
            s.start(sys.executable, ["-m", "angora.yuz_tanima"])
            self._surec = s
        self._surec.write((komut + "\n").encode())
        return True

    def _hata_oku(self, s):
        for satir in bytes(s.readAllStandardError()).decode(errors="replace").splitlines():
            if satir.startswith("yuz_tanima:"):
                print("angora:", satir, file=sys.stderr)

    def _bitti(self, *_):
        if self._calisiyor:
            is_ = self._calisiyor
            self._ayarla(calisiyor="", durum="hata", ileti="")
            self.sonuc.emit(is_, False, "Yüz Tanıma beklenmedik biçimde durdu.")
        self._surec = None

    def _oku(self):
        self._tampon += bytes(self._surec.readAllStandardOutput())
        *satirlar, self._tampon = self._tampon.split(b"\n")
        for s in satirlar:
            try:
                o = json.loads(s.decode())
            except ValueError:
                continue
            tur = o.get("olay")
            if tur == "durum":
                self._ayarla(durum=o.get("durum", ""), ileti=o.get("ileti", ""), ilerleme=float(o.get("ilerleme", 0)))
            elif tur == "kare":
                self._n = getattr(self, "_n", 0) + 1
                self._ayarla(onizleme="file://" + o["yol"] + "?" + str(self._n))
            elif tur == "sonuc":
                is_ = o.get("is", "")
                if is_ == "kaydet":
                    self._kayitli = yuz_tanima.kayitli()
                self._ayarla(calisiyor="", onizleme="", durum="tamam" if o.get("ok") else "hata", ileti=o.get("ileti", ""))
                self.sonuc.emit(is_, bool(o.get("ok")), o.get("ileti", ""))

    def _ayarla(self, **d):
        for k, v in d.items():
            setattr(self, "_" + k, v)
        self.degisti.emit()

    # ── QML ────────────────────────────────────────────────────
    @Slot(bool)
    def kaydet(self, yatay):
        if self._gonder(f"kaydet {int(bool(yatay))}"):
            self._ayarla(calisiyor="kaydet", durum="aciliyor", ileti="Kamera açılıyor…", ilerleme=0.0, onizleme="")

    @Slot(int, bool)
    def dogrula(self, sure, yatay):
        """Kayıtlı yüz yoksa süreç hiç başlatılmaz (kamera açılmaz)."""
        self.yenile()
        if not self._kayitli or self._calisiyor == "kaydet":
            return
        if self._gonder(f"dogrula {max(2, sure)} {int(bool(yatay))}"):
            self._ayarla(calisiyor="dogrula", durum="aciliyor", ileti="", ilerleme=0.0)

    @Slot(str, bool)
    def foto(self, yol, yatay):
        if yol.startswith("file://"):
            yol = yol[7:]
        if self._gonder(f"foto {yol} {int(bool(yatay))}"):
            self._ayarla(calisiyor="foto", durum="aciliyor", ileti="Kamera açılıyor…", ilerleme=0.0, onizleme="")

    @Slot()
    def cek(self):
        if self._calisiyor == "foto":
            self._gonder("cek")

    @Slot()
    def durdur(self):
        if self._calisiyor and self._surec is not None:
            self._surec.write(b"dur\n")
        self._ayarla(calisiyor="", onizleme="")

    @Slot(result=bool)
    def sil(self):
        ok = yuz_tanima.sil()
        self._kayitli = yuz_tanima.kayitli()
        self.degisti.emit()
        return ok

    @Slot()
    def kapat(self):
        """Süreci tümüyle kapatır (bellek geri verilir)."""
        if self._surec is not None:
            self._surec.write(b"cik\n")
            self._surec.waitForFinished(3000)
            if self._surec is not None and self._surec.state() != QProcess.NotRunning:
                self._surec.kill()
        self._surec = None
        self._ayarla(calisiyor="", onizleme="")
