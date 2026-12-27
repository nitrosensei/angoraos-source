"""Menü çubuğundaki USB göstergesi: takılı taşınabilir diskler, Dosyalar'da açma, güvenle çıkarma.

Değişiklikler `udisksctl monitor` ile anında yakalanır (aygıt takılınca/çıkınca liste kısa bir beklemeden sonra
yeniden okunur); udisksctl yoksa liste 5 saniyede bir yenilenir. Güvenle çıkarma: diskin bağlı bütün bölümleri
ayrılır (udisksctl unmount), sonra aygıtın gücü kesilir (udisksctl power-off). Önbellekteki veri yazılmadan
güç kesilmez; bölüm kullanımdaysa (açık dosya, terminal o klasörde) çıkarma yapılmaz ve nedeni söylenir.
"""
import json
import shutil

from PySide6.QtCore import QObject, QProcess, QTimer, Property, Signal, Slot

from .servis import arka, calistir

# Canlı oturumun kendi ortamı ve sistem diski gösterilmez
_GIZLI_BAGLAMA = ("/", "/boot", "/boot/efi", "/home", "/var", "/usr")


def tasinabilir_diskler():
    """[{aygit, ad, boyut, bolumler: [{aygit, bagli, fs}], bagli}] — USB ya da çıkarılabilir (rm/hotplug) diskler."""
    _k, c = calistir(["lsblk", "-J", "-o", "NAME,PATH,TYPE,TRAN,RM,HOTPLUG,LABEL,SIZE,MOUNTPOINT,FSTYPE,MODEL,VENDOR"], zaman=10)
    try:
        j = json.loads(c)
    except ValueError:
        return []
    l = []
    for d in j.get("blockdevices", []):
        if d.get("type") != "disk" or not (d.get("tran") == "usb" or d.get("rm") or d.get("hotplug")):
            continue
        bolumler, sistem = [], False

        def gez(x):
            nonlocal sistem
            mp = x.get("mountpoint") or ""
            if mp in _GIZLI_BAGLAMA or mp.startswith(("/run/live", "/usr/lib/live")):
                sistem = True
            if x.get("fstype") and x.get("fstype") not in ("swap", "squashfs", "crypto_LUKS"):
                bolumler.append({"aygit": x["path"], "bagli": mp, "fs": x.get("fstype") or "", "ad": x.get("label") or ""})
            for c_ in x.get("children") or []:
                gez(c_)
        gez(d)
        if sistem or not bolumler:      # AngoraOS'un açıldığı bellek ya da boş/biçimlendirilmemiş disk
            continue
        etiket = next((b["ad"] for b in bolumler if b["ad"]), "")
        model = " ".join(x for x in ((d.get("vendor") or "").strip(), (d.get("model") or "").strip()) if x)
        l.append({"aygit": d["path"], "ad": etiket or model or "USB Bellek", "boyut": d.get("size") or "",
                  "bolumler": bolumler, "bagli": any(b["bagli"] for b in bolumler)})
    return l


def _cikar(disk, bolumler):
    """Bağlı bölümleri ayırır, sonra diskin gücünü keser. (başarı, ileti)"""
    for b in bolumler:
        if not b.get("bagli"):
            continue
        k, c = calistir(["udisksctl", "unmount", "-b", b["aygit"]], zaman=60)
        if k != 0:
            if "busy" in c.lower() or "meşgul" in c.lower():
                return False, "Aygıt kullanımda. Ondaki dosyaları açan uygulamaları ve o klasördeki terminalleri kapatıp yeniden deneyin."
            return False, "Bölüm ayrılamadı: " + (c.strip().splitlines() or [""])[-1]
    k, c = calistir(["udisksctl", "power-off", "-b", disk], zaman=60)
    if k != 0:
        # Bazı kart okuyucular gücü kesmeyi desteklemez: bölümler ayrıldığı için yine güvenle çıkarılabilir
        return True, "Bölümler ayrıldı; aygıtı çıkarabilirsiniz."
    return True, ""


class UsbArka(QObject):
    degisti = Signal()

    def __init__(self, sistem=None):
        super().__init__()
        self._sistem = sistem
        self._l = []
        self._ugrasilan = set()          # çıkarılmakta olan diskler (menüde "Çıkarılıyor…")
        self._bekle = QTimer(self)
        self._bekle.setSingleShot(True)
        self._bekle.setInterval(800)
        self._bekle.timeout.connect(self.yenile)
        self._izle = None
        if shutil.which("udisksctl"):
            self._izleyici_baslat()
        else:
            t = QTimer(self)
            t.setInterval(5000)
            t.timeout.connect(self.yenile)
            t.start()
        self.yenile()

    def _izleyici_baslat(self):
        s = QProcess(self)
        s.setProcessChannelMode(QProcess.MergedChannels)

        def oku():
            try:
                s.readAll()
                self._bekle.start()
            except RuntimeError:        # oturum kapanıyor: süreç nesnesi çoktan silindi
                pass
        s.readyRead.connect(oku)
        # udisks yeniden başlarsa izleyici de yeniden kurulur
        s.finished.connect(lambda *_: QTimer.singleShot(5000, self._izleyici_baslat))
        s.start("udisksctl", ["monitor"])
        self._izle = s

    @Slot()
    def yenile(self):
        arka(tasinabilir_diskler, self._geldi)

    def _geldi(self, l):
        l = l or []
        for d in l:
            d["cikariliyor"] = d["aygit"] in self._ugrasilan
        if l != self._l:
            self._l = l
            self.degisti.emit()

    aygitlar = Property("QVariantList", lambda s: s._l, notify=degisti)

    @Slot(str)
    def ac(self, disk):
        """İlk bölümü (bağlı değilse bağlayıp) Dosyalar'da açar."""
        d = next((x for x in self._l if x["aygit"] == disk), None)
        if not d:
            return
        b = next((x for x in d["bolumler"] if x["bagli"]), None) or d["bolumler"][0]

        def is_():
            if b["bagli"]:
                return b["bagli"]
            k, c = calistir(["udisksctl", "mount", "-b", b["aygit"]], zaman=30)
            if k != 0:
                return ""
            _k, mp = calistir(["lsblk", "-no", "MOUNTPOINT", b["aygit"]], zaman=10)
            return mp.strip().splitlines()[0] if mp.strip() else ""

        def geldi(mp):
            if mp and self._sistem:
                self._sistem.ac(mp)
            elif self._sistem:
                self._sistem.bildir("Açılamadı", "“" + d["ad"] + "” bağlanamadı.")
            self.yenile()
        arka(is_, geldi)

    @Slot(str)
    def cikar(self, disk):
        d = next((x for x in self._l if x["aygit"] == disk), None)
        if not d or disk in self._ugrasilan:
            return
        self._ugrasilan.add(disk)
        self._geldi([dict(x) for x in self._l])

        def geldi(r):
            self._ugrasilan.discard(disk)
            basari, ileti = r or (False, "Çıkarılamadı.")
            if self._sistem:
                if basari:
                    self._sistem.bildir("Güvenle çıkarabilirsiniz", ileti or "“" + d["ad"] + "” artık bilgisayardan çıkarılabilir.")
                else:
                    self._sistem.bildir("“" + d["ad"] + "” çıkarılamadı", ileti)
            self.yenile()
        arka(lambda: _cikar(disk, d["bolumler"]), geldi)
