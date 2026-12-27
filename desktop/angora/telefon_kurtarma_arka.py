"""Telefon Kurtarma uygulamasının arka ucu (QML'de 'Telefon'). İş mantığı angora/telefon_kurtarma.py'de (Qt'siz, sınanır).

Aygıt listesi 1,5 sn'de bir sysfs'ten okunur (telefona komut gitmez); `adb devices` yalnız hata ayıklaması açık bir
Android takılıyken çalışır. iPhone'ların güven/kilit durumunu angora-telefon servisi yönetir (aygitlar.json).
Aynı anda tek iş yürür. Günlüğe seri numarası, UDID ya da parola yazılmaz."""
import json
import os
import subprocess
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QUrl, QCoreApplication

from . import telefon_kurtarma as tk
from .servis import arka, baslat_arka
from .telefon_arka import DURUM, SIMGE, simge_yolu

AYAR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "AngoraOS", "telefon-kurtarma.json")


class TelefonKurtarmaArka(QObject):
    aygitlarDegisti = Signal()
    bilgilerDegisti = Signal()
    isDegisti = Signal()
    yedeklerDegisti = Signal()
    klasorDegisti = Signal()
    islemBitti = Signal(str, str, str, str)       # tür, durum (tamam|iptal|hata), başlık, ileti
    _ilerleme = Signal(object, object)            # iş parçacığından (sıralı): hangi iş, değişen alanlar

    def __init__(self):
        super().__init__()
        self._aygitlar = []
        self._bilgi = {}              # kimlik → teşhis (telefon çıkınca silinir)
        self._okunan = set()          # teşhisi süren kimlikler
        self._tarama = {}             # kimlik → tara sonucu (dosya listesi QML'e gitmez)
        self._is = {}
        self._iptal = threading.Event()
        self._yedekler = []
        self._cikis = None
        self._taraniyor = False
        self._engel = None
        self._isci_bitti = threading.Event()
        self._ilerleme.connect(self._ilerledi)
        self._secilen = self._ayar_oku()
        self._kok = tk.yedek_koku(self._secilen)
        self._zaman = QTimer(self)
        self._zaman.setInterval(1500)
        self._zaman.timeout.connect(self._yokla)
        self._zaman.start()
        self._yokla()
        self.yedekleriOku()
        QCoreApplication.instance().aboutToQuit.connect(self._kapan)

    # ── Ayar: yedek klasörü ─────────────────────────────────────
    @staticmethod
    def _ayar_oku():
        try:
            with open(AYAR, encoding="utf-8") as f:
                y = json.load(f).get("klasor", "")
            if os.path.isabs(y):
                return y
        except (OSError, ValueError, AttributeError, TypeError):
            pass
        return os.path.expanduser("~")

    klasor = Property(str, lambda s: s._kok, notify=klasorDegisti)
    bosYer = Property(float, lambda s: float(tk.bos_yer(s._kok)), notify=klasorDegisti)
    # Harici disk çıkarılmışsa yedek yanlışlıkla boş bağlama noktasına (sistem diskine) yazılmasın
    klasorVar = Property(bool, lambda s: os.path.isdir(s._secilen), notify=klasorDegisti)

    @Slot(str)
    def klasorSec(self, adres):
        y = QUrl(adres).toLocalFile() if adres.startswith("file:") else adres
        if not os.path.isdir(y) or self._is:
            return
        self._secilen, self._kok = y, tk.yedek_koku(y)
        os.makedirs(os.path.dirname(AYAR), exist_ok=True)
        tk.json_yaz(AYAR, {"klasor": y})
        self.klasorDegisti.emit()
        self.yedekleriOku()

    @Slot(str)
    def klasorAc(self, yol):
        if os.path.isdir(yol):
            baslat_arka(["angora-dosyalar", yol])

    # ── Aygıtlar ────────────────────────────────────────────────
    aygitlar = Property("QVariantList", lambda s: s._aygitlar, notify=aygitlarDegisti)
    bilgiler = Property("QVariantMap", lambda s: s._bilgi, notify=bilgilerDegisti)
    simgeDizini = Property(str, lambda s: SIMGE, constant=True)

    def _yokla(self):
        if self._taraniyor:
            return
        self._taraniyor = True

        def is_():
            usb = tk.usb_tara()
            adb = {}
            if any(tk.usb_kip(u) == ("android", "adb") for u in usb) and tk.var_mi("adb"):
                adb = tk.adb_aygitlari(tk.kos(["adb", "devices", "-l"], 15)[1])
            try:
                with open(DURUM, encoding="utf-8") as f:
                    servis = json.load(f).get("aygitlar", [])
            except (OSError, ValueError):
                servis = []
            l = tk.birlestir(usb, adb, servis)
            for a in l:
                a["simge"] = simge_yolu(a)
                a["yedekAnahtar"] = a["kimlik"] if a["tur"] == "iphone" else \
                    ("android-" + tk.seri_ozeti(a["seri"]) if a["seri"] else "")
            return l
        arka(is_, self._geldi)

    def _geldi(self, l):
        self._taraniyor = False
        if l is None:
            return
        if self._cikis:
            s = self._cikis.gor(l, time.time())
            if s:
                self._cikis_bitti(s)
        if l == self._aygitlar:
            return
        eski = {a["kimlik"]: a["kip"] for a in self._aygitlar}
        self._aygitlar = l
        simdiki = {a["kimlik"] for a in l}
        for k in [k for k in self._bilgi if k not in simdiki]:
            del self._bilgi[k]
            self._tarama.pop(k, None)
        self.aygitlarDegisti.emit()
        self.bilgilerDegisti.emit()
        for a in l:
            if eski.get(a["kimlik"]) != a["kip"]:
                self.yenile(a["kimlik"])

    def _aygit(self, kimlik):
        return next((a for a in self._aygitlar if a["kimlik"] == kimlik), None)

    @Slot(str)
    def yenile(self, kimlik):
        """Teşhis: yalnız okuma komutları. Kurtarma ve fastboot'ta da model adı okunur."""
        a = self._aygit(kimlik)
        if not a or kimlik in self._okunan or a["kip"] not in ("hazir", "kurtarma", "fastboot"):
            return
        self._okunan.add(kimlik)
        tur, kip, seri = a["tur"], a["kip"], a["seri"]

        def is_():
            if kip == "kurtarma":
                e = tk.ecid(seri)
                return tk.kurtarma_bilgi(tk.kos(["irecovery"] + (["-i", e] if e else []) + ["-q"], 15)[1])
            if kip == "fastboot":
                c = [tk.kos(["fastboot", "-s", seri, "getvar", v], 6) for v in ("product", "unlocked")]
                return tk.fastboot_bilgi("".join(x[1] + x[2] for x in c))
            return tk.iphone_oku(seri) if tur == "iphone" else tk.android_oku(seri)

        def geldi(b):
            self._okunan.discard(kimlik)
            simdi = self._aygit(kimlik)
            if simdi and simdi["kip"] == kip:
                self._bilgi[kimlik] = dict(b or {}, okundu=True, kip=kip)
                self.bilgilerDegisti.emit()
        arka(is_, geldi)

    @Slot(str, result="QVariantList")
    def oneriler(self, kimlik):
        a, b = self._aygit(kimlik), self._bilgi.get(kimlik)
        if not a or not b or a["kip"] != "hazir":
            return []
        y = self._son_yedek(a)
        return tk.oneriler(a["tur"], b, y["zaman"] if y else None)

    def _son_yedek(self, a):
        return next((y for y in self._yedekler if y["anahtar"] == a["yedekAnahtar"] and y["tam"]), None)

    @Slot(str)
    def fotoAktar(self, kimlik):
        a = self._aygit(kimlik)
        if a and a["servisKimlik"]:
            baslat_arka(["angora-dosyalar", "--ice-aktar", a["servisKimlik"]])

    # ── Yedek listesi ───────────────────────────────────────────
    yedekler = Property("QVariantList", lambda s: s._yedekler, notify=yedeklerDegisti)

    @Slot()
    def yedekleriOku(self):
        kok = self._kok

        def is_():
            l = tk.yedekleri_bul(kok)
            for y in l:
                y["boyut"] = float(tk.klasor_boyutu(y["yol"]))
                y["simge"] = SIMGE + ("iphone.svg" if y["tur"] == "iphone" else "android.svg")
            return l

        def geldi(l):
            if kok == self._kok:
                self._yedekler = l or []
                self.yedeklerDegisti.emit()
                self.klasorDegisti.emit()          # boş yer
        arka(is_, geldi)

    # ── İşler (aynı anda bir tane) ──────────────────────────────
    isDurumu = Property("QVariantMap", lambda s: s._is, notify=isDegisti)

    def _is_baslat(self, **d):
        self._iptal = threading.Event()
        self._is = dict({"asama": "hazirlik", "oran": 0.0, "yazi": "", "durduruluyor": False}, **d)
        self.isDegisti.emit()
        try:            # yedek sürerken bilgisayar uyumasın; süreç bizimle birlikte biter (stdin kapanır)
            self._engel = subprocess.Popen(["systemd-inhibit", "--what=sleep:idle", "--who=Telefon Kurtarma",
                                            "--why=Telefon yedekleniyor", "cat"], stdin=subprocess.PIPE,
                                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            self._engel = None

    def _is_bitir(self, tur, r, baslik, ileti=""):
        self._is = {}
        if self._engel:
            self._engel.stdin.close()
            self._engel = None
        self.isDegisti.emit()
        durum = (r or {}).get("durum", "hata")
        self.islemBitti.emit(tur, durum, baslik, ileti or (r or {}).get("ileti", ""))
        self.yedekleriOku()

    def _ilerle(self, **d):
        self._ilerleme.emit(self._is, d)

    def _ilerledi(self, is_, d):
        if self._is and is_ is self._is:
            self._is.update(d)
            self.isDegisti.emit()

    def _calis(self, is_, son):
        self._isci_bitti.clear()

        def sarili():
            try:
                return is_()
            finally:
                self._isci_bitti.set()
        arka(sarili, son)

    @Slot()
    def durdur(self):
        if self._is:
            self._is["durduruluyor"] = True
            self.isDegisti.emit()
            self._iptal.set()

    def _hazirla(self, *alt):
        """Yedek klasörü (0700). Dönüş: hata iletisi ya da ""."""
        if not self.klasorVar:
            return "Yedek klasörü bulunamadı. Harici diskteyse diski takın ya da başka bir klasör seçin."
        try:
            tk.gizli_dizin(os.path.join(self._kok, *alt), self._kok)
        except OSError:
            return "Yedek klasörüne yazılamıyor. Başka bir klasör seçin."
        return ""

    @Slot(result=bool)
    def klasorGizli(self):
        """Seçilen disk dosya izinlerini destekliyor mu (exFAT/FAT desteklemez: yedeği diski takan herkes okur)."""
        try:
            return tk.gizli_dizin(self._kok) if self.klasorVar else True
        except OSError:
            return True

    @Slot(str, result="QVariantMap")
    def iphoneYer(self, kimlik):
        """Yedekten önce: {karar: var|supheli|yok, gereken}. İlk yedekte üst sınır telefondaki veridir."""
        a, b = self._aygit(kimlik), self._bilgi.get(kimlik, {})
        eski = next((y["boyut"] for y in self._yedekler if a and y["anahtar"] == a["yedekAnahtar"]), 0)
        gereken = max(0, b.get("veri", 0) - eski)
        return {"karar": tk.yer_karari(tk.bos_yer(self._kok), gereken), "gereken": float(gereken)}

    @Slot(str)
    def iphoneYedekle(self, kimlik):
        a = self._aygit(kimlik)
        if self._is or not a or a["kip"] != "hazir" or a["tur"] != "iphone":
            return
        h = self._hazirla("iPhone")
        if h or tk.bos_yer(self._kok) < tk.EN_AZ_BOS:
            self.islemBitti.emit("yedek", "hata", "Yedek başlatılamadı", h or "Yedek klasörünün diskinde en az 2 GB boş yer olmalı.")
            return
        self._is_baslat(tur="iphone", kimlik=kimlik, ad=a["ad"])
        kok, iptal, c = self._kok, self._iptal, tk.Cozucu()

        def degisti():
            self._ilerle(asama=c.asama, oran=c.oran)

        def is_():
            return tk.pty_kos(tk.yedek_komutu(a["seri"], os.path.join(kok, "iPhone")), c, degisti, iptal,
                              lambda: tk.YER_BITTI if tk.bos_yer(kok) < tk.DUR_BOS else "")

        def son(r):
            d = (r or {}).get("durum")
            self._is_bitir("yedek", r, "Yedek tamamlandı" if d == "tamam" else "Yedek durduruldu" if d == "iptal" else "Yedek alınamadı",
                           f"{a['ad']} bu bilgisayara yedeklendi." if d == "tamam" else
                           "Yarım kalan yedek kullanılamaz; yeniden başlattığınızda alınan dosyalardan devam eder." if d == "iptal" else "")
        self._calis(is_, son)

    @Slot(str, bool, str)
    def sifrele(self, kimlik, ac, parola):
        a = self._aygit(kimlik)
        if self._is or not a or a["kip"] != "hazir" or a["tur"] != "iphone" or not parola:
            return
        self._is_baslat(tur="sifre", kimlik=kimlik, ad=a["ad"], ac=ac)
        komut, ortam = tk.sifre_komutu(a["seri"], ac, parola)
        c, iptal = tk.Cozucu(), self._iptal

        def son(r):
            d = (r or {}).get("durum")
            if d == "tamam" and kimlik in self._bilgi:
                self._bilgi[kimlik]["sifreli"] = ac
                self.bilgilerDegisti.emit()
            self._is_bitir("sifre", r, ("Yedek şifrelemesi açıldı" if ac else "Yedek şifrelemesi kapatıldı") if d == "tamam" else
                           "Şifreleme değiştirilmedi", "Bundan sonraki yedekler bu parolayla şifrelenir. Parolayı unutursanız "
                           "yedekler açılamaz." if d == "tamam" and ac else "")
        self._calis(lambda: tk.pty_kos(komut, c, lambda: self._ilerle(asama=c.asama), iptal, ortam=ortam), son)

    # ── Android ─────────────────────────────────────────────────
    def _android_dizini(self, a):
        return tk.android_dizini(self._kok, self._bilgi.get(a["kimlik"], {}).get("ad") or a["ad"], a["seri"])

    @Slot(str)
    def androidTara(self, kimlik):
        """Telefondaki dosyaları ve uygulamaları listeler; daha önce yedeklenenleri ayırır."""
        a = self._aygit(kimlik)
        if self._is or not a or a["kip"] != "hazir" or a["tur"] != "android" or kimlik in self._okunan:
            return
        dizin, seri = self._android_dizini(a), a["seri"]
        self._okunan.add(kimlik)

        def is_():
            erisim, liste = tk.tarama_coz(tk.kos(tk.adb(seri, "shell", tk.tara_komutu()), 300)[1])
            uyg = tk.uygulamalari_oku(seri)
            yeni = tk.yeniler(liste, tk.kayit_oku(dizin), dizin)
            for u in uyg:
                u["yedekte"] = os.path.isdir(os.path.join(dizin, "Uygulamalar", u["paket"], u["surum"]))
            ozet = []
            for k, ad, _ in tk.KATEGORILER:
                hepsi, y = [o for o in liste if o["kategori"] == k], [o for o in yeni if o["kategori"] == k]
                if hepsi:
                    ozet.append({"anahtar": k, "ad": ad, "sayi": len(hepsi), "boyut": float(sum(o["boyut"] for o in hepsi)),
                                 "yeni": len(y), "yeniBoyut": float(sum(o["boyut"] for o in y))})
            return {"erisim": erisim, "kategoriler": ozet, "uygulamalar": uyg}, yeni

        def geldi(r):
            self._okunan.discard(kimlik)
            if kimlik not in self._bilgi:
                return
            ozet, yeni = r or ({"erisim": False, "kategoriler": [], "uygulamalar": []}, [])
            self._tarama[kimlik] = yeni
            self._bilgi[kimlik]["tarama"] = ozet
            self.bilgilerDegisti.emit()
        arka(is_, geldi)

    @Slot(str, "QVariantList", bool)
    def androidYedekle(self, kimlik, kategoriler, apk):
        a = self._aygit(kimlik)
        if self._is or not a or a["kip"] != "hazir" or a["tur"] != "android" or kimlik not in self._tarama:
            return
        secilen = {str(k) for k in kategoriler}
        liste = [o for o in self._tarama[kimlik] if o["kategori"] in secilen]
        uyg = [dict(u) for u in self._bilgi[kimlik]["tarama"]["uygulamalar"]]
        dizin, bilgi = self._android_dizini(a), dict(self._bilgi[kimlik])
        gereken = sum(o["boyut"] for o in liste)
        h = self._hazirla("Android", os.path.basename(dizin))
        if not h and tk.yer_karari(tk.bos_yer(self._kok), gereken) != "var":
            h = f"Yeterli boş yer yok: {tk.boyut_yazi(gereken)} kopyalanacak, {tk.boyut_yazi(tk.bos_yer(self._kok))} boş."
        if h:
            self.islemBitti.emit("yedek", "hata", "Yedek başlatılamadı", h)
            return
        self._is_baslat(tur="android", kimlik=kimlik, ad=bilgi.get("ad") or a["ad"])
        iptal = self._iptal

        def is_():
            r = tk.dosya_kopyala(a["seri"], liste, dizin, lambda b, t, n, s, ad: self._ilerle(
                asama="kopya", oran=b / t if t else 0.0, yazi=f"{n} / {s} dosya, {tk.boyut_yazi(b)} / {tk.boyut_yazi(t)}", dosya=ad), iptal)
            r["apk"] = 0
            if apk and r["durum"] == "tamam":
                u = tk.apk_kopyala(a["seri"], uyg, dizin, lambda i, n, ad: self._ilerle(
                    asama="apk", oran=i / n if n else 0.0, yazi=f"{i} / {n} uygulama", dosya=ad), iptal)
                r.update(durum=u["durum"], ileti=u["ileti"], hatali=r["hatali"] + u["hatali"], apk=u["biten"])
            tk.android_kaydet(dizin, bilgi, a["seri"], uyg, r["durum"] == "tamam" and not r["hatali"])
            return r

        def son(r):
            d = (r or {}).get("durum")
            ileti = ""
            if d == "tamam":
                ileti = f"{r['biten']} yeni dosya" + (f" ve {r['apk']} uygulama" if apk else "") + " kopyalandı." + \
                    (f" {r['hatali']} öğe okunamadı; yeniden başlatınca onlar bir daha denenir." if r["hatali"] else "")
            elif d == "iptal":
                ileti = "Kopyalananlar duruyor; yeniden başlattığınızda kalan yerden sürer."
            self._is_bitir("yedek", r, "Yedek tamamlandı" if d == "tamam" else "Yedek durduruldu" if d == "iptal" else
                           "Yedek yarıda kaldı", ileti)
            self.androidTara(kimlik)
        self._calis(is_, son)

    # ── Normal açılış (kurtarma / fastboot) ─────────────────────
    @Slot(str)
    def normalAc(self, kimlik):
        """Onaydan sonra. iPhone: irecovery -n (auto-boot=true, yeniden başlat). Android: fastboot reboot. Veri silinmez."""
        a = self._aygit(kimlik)
        if self._is or self._cikis or not a or a["kip"] not in ("kurtarma", "fastboot"):
            return
        if a["kip"] == "kurtarma":
            e = tk.ecid(a["seri"])
            arac, komut = "irecovery", ["irecovery"] + (["-i", e] if e else []) + ["-n"]
        else:
            arac, komut = "fastboot", ["fastboot", "-s", a["seri"], "reboot"]
        if not tk.var_mi(arac):
            self.islemBitti.emit("normal", "hata", "Yeniden başlatılamadı", f"Gerekli araç ({arac}) kurulu değil. Sistemi güncelleyip yeniden deneyin.")
            return
        self._cikis = tk.CikisTakibi(a, self._aygitlar, time.time())
        self._is = {"tur": "normal", "kimlik": kimlik, "ad": a["ad"], "asama": "normal", "oran": 0.0, "yazi": "", "durduruluyor": False}
        self.isDegisti.emit()
        arka(lambda: tk.kos(komut, 30), lambda r: None)        # sonuç USB'den izlenir (CikisTakibi)

    def _cikis_bitti(self, s):
        kip, self._cikis, self._is = self._cikis.kip, None, {}
        self.isDegisti.emit()
        if s == "acildi":
            self.islemBitti.emit("normal", "tamam", "Telefon yeniden başladı", "Açılması birkaç dakika sürebilir. Açılınca hemen bir yedek alın.")
        elif s == "geri-dondu":
            self.islemBitti.emit("normal", "hata", "Telefon aynı ekrana geri döndü",
                                 "Yazılımı açılamıyor olabilir. Bu sürüm telefona yazılım yüklemez. " +
                                 ("Verileri koruyan güncellemeyi Mac'te Finder'da ya da Windows'ta Apple Aygıtları uygulamasında "
                                  "“Güncelle” ile deneyebilirsiniz; “Geri Yükle” verileri siler." if kip == "kurtarma" else
                                  "Verileriniz için fabrika ayarlarına dönmeden önce yetkili servise danışın."))
        else:
            self.islemBitti.emit("normal", "hata", "Telefon yanıt vermedi", "Kabloyu çıkarıp takın, başka bir USB yuvası deneyin ve yeniden başlatın.")

    def _kapan(self):
        """Uygulama kapanırken süren yedek düzgün dursun."""
        if self._is and self._is.get("tur") != "normal":
            self._iptal.set()
            self._isci_bitti.wait(8)
