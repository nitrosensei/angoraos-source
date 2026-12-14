"""Ayarlar → Gizlilik ve Güvenlik → Analiz ve İyileştirmeler arka ucu (QML'de 'Tani').

Durum /etc/angora/tani.json'dan, raporlar /var/lib/angora-tani/{kuyruk,gonderilen}/ altından okunur (herkesçe
okunur; içlerinde kişisel veri yoktur). Değiştirmek kök yetkisi ister: /usr/lib/angora/angora-gizlilik
(polkit: oturumdaki kullanıcıya parola sorulmaz)."""
import glob
import json
import os

from PySide6.QtCore import QObject, Signal, Slot, Property, QFileSystemWatcher, QTimer

from .araclar import calistir
from .servis import arka, yetkili
from . import tani

YARDIMCI = "/usr/lib/angora/angora-gizlilik"            # kapatma ve temizleme: parola sorulmaz
YARDIMCI_AC = "/usr/lib/angora/angora-gizlilik-ac"      # açma: yönetici parolası (polkit auth_admin_keep)
NEDENLER = {"cokme": "çöktü", "eksik_kutuphane": "eksik kitaplık yüzünden açılamadı",
            "acilis_hatasi": "açılamadı", "surum_uyumsuz": "bu sistemin kitaplık sürümüyle uyumsuz",
            "islemci": "bu işlemciyi desteklemiyor"}
KAPSAMLAR = {"angora": "AngoraOS uygulaması", "kabuk": "Masaüstü", "sistem": "Sistem hizmeti", "cekirdek": "Sistem çekirdeği"}


def _baslik(r):
    t = r.get("tur")
    if t == "cokme":
        return f"{r.get('uygulama', '')} beklenmedik biçimde kapandı"
    if t == "uyumsuzluk":
        return f"{r.get('uygulama', '')} {NEDENLER.get(r.get('neden'), 'sorun yaşadı')}"
    if t == "donanim":
        return f"Donanım uyumluluk özeti ({len(r.get('aygitlar', []))} aygıt)"
    return "Rapor"


def _alt(r):
    t = r.get("tur")
    if t == "cokme":
        return KAPSAMLAR.get(r.get("kapsam"), "") + (f" · {r['adet']} kez" if int(r.get("adet", 1)) > 1 else "")
    if t == "uyumsuzluk":
        k = {"flatpak": "Flatpak", "wine": "Wine", "deb": "Paket", "appimage": "AppImage"}.get(r.get("kaynak"), "")
        return " · ".join(x for x in (k, r.get("paket_surum", ""), f"{r['adet']} kez" if int(r.get("adet", 1)) > 1 else "") if x)
    if t == "donanim":
        sorunlu = sum(1 for a in r.get("aygitlar", []) if a.get("calisiyor") is False)
        return f"{sorunlu} aygıt çalışmıyor" if sorunlu else "Bütün aygıtlar çalışıyor"
    return ""


class TaniArka(QObject):
    degisti = Signal()
    sonuc = Signal(str, bool, str)       # tür ("ayar", "kimlik", "sil", "gonderilen"), başarı, ileti

    def __init__(self):
        super().__init__()
        self._durum = {}
        self._raporlar = []
        self._mesgul = False
        self._izci = QFileSystemWatcher(self)
        self._izci.fileChanged.connect(lambda _y: QTimer.singleShot(200, self.yenile))
        self._izci.directoryChanged.connect(lambda _y: QTimer.singleShot(300, self.yenile))
        self.yenile()

    def _izle(self):
        for y in (tani.AYAR, os.path.dirname(tani.AYAR), tani.KUYRUK, tani.GONDERILEN):
            if os.path.exists(y) and y not in self._izci.files() + self._izci.directories():
                self._izci.addPath(y)

    @Slot()
    def yenile(self):
        a = tani.ayar_oku()
        self._durum = {"acik": a.get("acik") is True, "kimlik": a.get("kimlik", "") if isinstance(a.get("kimlik"), str) else "",
                       "hizmetVar": os.path.exists("/etc/systemd/system/angora-tani.service"),
                       # raporlar yalnız yönetici hesaplarına okunur (diğer kullanıcılara liste yerine bilgi gösterilir)
                       "okunamaz": os.path.isdir(tani.DIZIN) and not os.access(tani.DIZIN, os.R_OK | os.X_OK)}
        l = []
        for klasor, bekliyor in ((tani.KUYRUK, True), (tani.GONDERILEN, False)):
            for y in glob.glob(os.path.join(klasor, "*.json")):
                try:
                    with open(y, encoding="utf-8") as f:
                        r = json.load(f)
                except (OSError, ValueError):
                    continue
                if not isinstance(r, dict):
                    continue
                icerik = {k: v for k, v in r.items() if not k.startswith("_")}
                l.append({"dosya": os.path.basename(y), "bekliyor": bekliyor, "tur": r.get("tur", ""),
                          "baslik": _baslik(r), "alt": _alt(r),
                          "zaman": r.get("_gonderildi" if not bekliyor else "_eklendi") or r.get("zaman", ""),
                          "icerik": json.dumps(icerik, ensure_ascii=False, indent=2)})
        l.sort(key=lambda x: x["zaman"], reverse=True)
        l.sort(key=lambda x: not x["bekliyor"])        # önce gönderilmeyi bekleyenler
        self._raporlar = l
        self._izle()
        self.degisti.emit()

    durum = Property("QVariantMap", lambda s: s._durum, notify=degisti)
    raporlar = Property("QVariantList", lambda s: s._raporlar, notify=degisti)
    mesgul = Property(bool, lambda s: s._mesgul, notify=degisti)

    @Slot(result="QVariantMap")
    def gonderimOrnegi(self):
        """Her gönderimde raporların başına eklenen ortak bilgiler (Ayarlar'da gösterilir)."""
        s, m = tani.sistem_surumu()
        return {"kimlik": self._durum.get("kimlik", ""), "mark": m, "surum": s, "dil": tani.sistem_dili()}

    def _yardimci(self, tur, arglar, ileti_ok="", ac=False):
        if self._mesgul:
            return
        self._mesgul = True
        self.degisti.emit()

        def bitti(r):
            self._mesgul = False
            ok = r is not None and r[0] == 0
            self.yenile()
            self.sonuc.emit(tur, ok, ileti_ok if ok else ((r[1].strip() if r else "") or "Ayar değiştirilemedi."))
        arka(lambda: calistir(yetkili([YARDIMCI_AC if ac else YARDIMCI] + arglar), zaman=120), bitti)

    @Slot(bool)
    def ayarla(self, ac):
        self._yardimci("ayar", ["tani", "ac" if ac else "kapat"], ac=ac)

    @Slot()
    def kimlikSifirla(self):
        self._yardimci("kimlik", ["tani", "kimlik-sifirla"], "Yeni anonim kimlik oluşturuldu.")

    @Slot()
    def gonderilenleriSil(self):
        self._yardimci("gonderilen", ["tani", "gonderilenleri-sil"], "Gönderilen raporların listesi temizlendi.")

    @Slot()
    def sorunKaydi(self):
        """Ayarlar → Analiz → "Sorun kaydı oluştur": geliştiriciye gönderilmek üzere masaüstüne bir metin dosyası
        yazar (Terminal gerekmez). Hiçbir yere gönderilmez; kullanıcı dosyayı kendisi paylaşır. Kök yetkisi istemez:
        okunamayan sistem günlükleri dosyada "okunamadı" diye geçer."""
        if self._mesgul:
            return
        self._mesgul = True
        self.degisti.emit()

        def topla():
            import datetime
            import subprocess
            masa = subprocess.run(["xdg-user-dir", "DESKTOP"], capture_output=True, text=True).stdout.strip()                 or os.path.expanduser("~/Masaüstü")
            os.makedirs(masa, exist_ok=True)
            yol = os.path.join(masa, "AngoraOS sorun kaydı " + datetime.datetime.now().strftime("%Y-%m-%d %H.%M") + ".txt")
            bolumler = [
                ("Sistem", ["sh", "-c", "cat /etc/os-release; uname -r; dpkg-query -W 'angora*' 'linux-image-*angora*' 2>/dev/null"]),
                ("USB aygıtları (parmak izi okuyucu dahil)", ["lsusb"]),
                ("Bluetooth", ["sh", "-c", "bluetoothctl show; bluetoothctl devices"]),
                ("NitroDrop", ["journalctl", "--user", "-b", "--no-pager", "-n", "600", "-u", "angora-drop"]),
                ("Parmak izi ve Bluetooth hizmetleri", ["journalctl", "-b", "--no-pager", "-n", "300", "-u", "fprintd",
                                                       "-u", "bluetooth"]),
                ("Masaüstü (kabuk)", ["tail", "-n", "400", os.path.expanduser("~/.cache/angora-kabuk.log")]),
                ("Oturum", ["tail", "-n", "200", os.path.expanduser("~/.cache/angora-oturum.log")]),
            ]
            with open(yol, "w", encoding="utf-8") as f:
                f.write("AngoraOS sorun kaydı — " + datetime.datetime.now().isoformat(timespec="seconds") + "\n")
                for ad, komut in bolumler:
                    f.write("\n===== " + ad + " =====\n")
                    try:
                        r = subprocess.run(komut, capture_output=True, text=True, timeout=20)
                        f.write((r.stdout or "") + (r.stderr or "") or "(boş)\n")
                    except (OSError, subprocess.TimeoutExpired) as e:
                        f.write("(okunamadı: " + str(e) + ")\n")
            return yol

        def bitti(yol):
            self._mesgul = False
            self.degisti.emit()
            self.sonuc.emit("kayit", bool(yol), ("Masaüstüne kaydedildi: " + os.path.basename(yol)) if yol
                            else "Sorun kaydı oluşturulamadı.")
        arka(topla, bitti)

    @Slot()
    def sunucudanSil(self):
        if self._mesgul:
            return
        kimlik = self._durum.get("kimlik", "")
        self._mesgul = True
        self.degisti.emit()

        def bitti(r):
            self._mesgul = False
            self.degisti.emit()
            self.sonuc.emit("sil", bool(r and r[0]), (r[1] if r else "") or "İstek gönderilemedi.")
        arka(lambda: tani.sunucudan_sil(kimlik), bitti)
