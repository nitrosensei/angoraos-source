"""Anahtar Zinciri arka ucu (QML'de 'AnahtarZinciri'; 'Anahtar' adı Angora modülündeki açma/kapama anahtarı
türüyle çakışır — QML'de tür adları bağlam özelliklerinden önce çözülür):parolalar, doğrulama kodları, Wi‑Fi şifreleri, güvenli notlar.

Çekirdek (kasa, şifreleme, birleştirme, CSV, TOTP, üretici) anahtar_kasa.py'de; Firefox'tan okuma anahtar_ice.py'de.
Kilit: uygulama kilitli açılır; parmak izi (Parmak) ya da hesap şifresi (PAM) ile açılır. 5 dakika hiçbir şeye
dokunulmazsa kasa bellekten atılır ve yeniden kilitlenir. Kopyalanan parola 90 saniye sonra panodan silinir ve
pano geçmişi tutan uygulamalara "gizli" diye işaretlenir.
Eşitleme: İnternet Hesapları'ndaki bir bulut hesabına (rclone) uçtan uca şifreli dosya; bkz. anahtar_kasa.
Sızıntı denetimi (Have I Been Pwned): yalnız kullanıcı açarsa; parolanın SHA-1 özetinin ilk 5 hanesi gönderilir."""
import base64
import getpass
import json
import os
import shutil
import socket
import subprocess
import sys
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QEvent, QMimeData, QUrl
from PySide6.QtGui import QGuiApplication, QImage

from . import anahtar_kasa as K
from . import anahtar_kod_ice as KI
from . import gizli
from .araclar import AYAR_DIZINI, calistir
from .servis import arka

AYAR = os.path.join(AYAR_DIZINI, "anahtar-zinciri.json")
KILIT_SURESI = 5 * 60
PANO_SURESI = 90
UZAK_YOL = "Angora/Anahtar Zinciri.akz"
RENKLER = ["#0A84FF", "#30B0C7", "#34C759", "#FF9F0A", "#FF453A", "#BF5AF2", "#5E5CE6", "#FF375F", "#A2845E", "#64D2FF"]


def _ayar_oku():
    try:
        with open(AYAR, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _ayar_yaz(a):
    os.makedirs(AYAR_DIZINI, exist_ok=True)
    g = AYAR + ".yeni"
    with open(g, "w", encoding="utf-8") as f:
        json.dump(a, f, ensure_ascii=False, indent=2)
    os.replace(g, AYAR)


def _yol(url_ya_da_yol):
    u = QUrl(url_ya_da_yol)
    return u.toLocalFile() if u.isLocalFile() else url_ya_da_yol


class AnahtarArka(QObject):
    durumDegisti = Signal()
    ogelerDegisti = Signal()
    wifiDegisti = Signal()
    esitlemeDegisti = Signal()
    dogrulamaSonucu = Signal(bool, str)       # şifreyle açma: başarı, ileti
    bildirim = Signal(str, str)               # başlık, metin (araç çubuğu altında kısa bilgi)
    wifiSifre = Signal(str, str, str)         # uuid, şifre, hata
    iceAktarmaBitti = Signal(bool, str, int)  # başarı, ileti, eklenen sayısı
    firefoxSonuc = Signal("QVariantMap")      # {durum, ileti, sayi}
    esitlemeSorgu = Signal("QVariantMap")     # {hesap, var, hata}

    def __init__(self, hesaplar=None):
        super().__init__()
        self._hesaplar = hesaplar
        self._durum = "kilitli"               # kilitli | aciliyor | acik | yok (anahtarlık kullanılamıyor)
        self._hata = ""
        self._anahtar = None
        self._ogeler = []
        self._gorunum = None
        self._sizinti = {}                    # sha1 → sızıntı sayısı (yalnız bellekte)
        self._wifi = []
        self._wifi_yukleniyor = False
        self._ayar = _ayar_oku()
        self._esitleme = {"durum": "", "hata": "", "son": self._ayar.get("esitlemeSon", 0)}
        self._esitleniyor = False
        self._pano = ""
        self._kod_dosya = None                # önizlenen doğrulama kodu dosyası: {yol, kimlik, acik, yeni}; kilitlenince silinir
        self._kilit = QTimer(self)
        self._kilit.setSingleShot(True)
        self._kilit.setInterval(KILIT_SURESI * 1000)
        self._kilit.timeout.connect(self.kilitle)
        self._pano_zaman = QTimer(self)
        self._pano_zaman.setSingleShot(True)
        self._pano_zaman.setInterval(PANO_SURESI * 1000)
        self._pano_zaman.timeout.connect(self._panoyu_temizle)
        self._esitle_gecikme = QTimer(self)
        self._esitle_gecikme.setSingleShot(True)
        self._esitle_gecikme.setInterval(4000)
        self._esitle_gecikme.timeout.connect(self.esitle)
        self._esitle_periyot = QTimer(self)
        self._esitle_periyot.setInterval(10 * 60 * 1000)
        self._esitle_periyot.timeout.connect(self.esitle)
        uyg = QGuiApplication.instance()
        if uyg:
            uyg.installEventFilter(self)
            uyg.aboutToQuit.connect(self._cikis)
        arka(gizli.kullanilabilir, self._anahtarlik_geldi)

    def _anahtarlik_geldi(self, var):
        if not var:
            self._durum = "yok"
            self._hata = "Parolalarınızın saklandığı güvenli bölüme şu an ulaşılamıyor. Biraz sonra yeniden deneyin; " \
                         "düzelmezse oturumu kapatıp yeniden açın."
            self.durumDegisti.emit()
            return
        if self._durum == "yok":
            self._durum = "kilitli"
            self._hata = ""
            self.durumDegisti.emit()
        self._anahtarlik_yokla()
        if gizli.CANLI and self._durum == "kilitli":
            self.canliAc()      # canlı oturumda hesap şifresi bilinmez: şifre sorulmadan açılır

    @Slot()
    def yenidenDene(self):
        """Anahtarlığa ulaşılamadığında (durum 'yok') arayüzdeki "Yeniden Dene"."""
        if self._durum == "yok":
            arka(gizli.kullanilabilir, self._anahtarlik_geldi)

    # ── Etkinlik: dokunuldukça kilit süresi uzar ────────────────
    def eventFilter(self, nesne, olay):
        if self._durum == "acik" and olay.type() in (QEvent.MouseButtonPress, QEvent.KeyPress, QEvent.Wheel):
            self._kilit.start()
        elif gizli.MOBIL and self._durum == "kilitli" and olay.type() == QEvent.ApplicationStateChange:
            self.durumDegisti.emit()        # kilit kodu bu arada ayarlandı/kaldırıldıysa kilit ekranı güncellenir
            self._anahtarlik_yokla()
        return False

    # ── Durum ──────────────────────────────────────────────────
    durum = Property(str, lambda s: s._durum, notify=durumDegisti)
    hata = Property(str, lambda s: s._hata, notify=durumDegisti)
    kullanici = Property(str, lambda s: getpass.getuser(), constant=True)
    kilitSuresi = Property(int, lambda s: KILIT_SURESI, constant=True)
    panoSuresi = Property(int, lambda s: PANO_SURESI, constant=True)
    kasaVar = Property(bool, lambda s: os.path.exists(K.KASA), notify=durumDegisti)
    # Canlı (kurmadan dene) oturum: hesabın şifresi yok sayılır, kilit ekranında tek "Aç" düğmesi
    canli = Property(bool, lambda s: gizli.CANLI, constant=True)
    # Mobil (tablet): hesap şifresi yerine kilit ekranı kodu. Anahtarlığın şifresi o koddur (gizli.py); kod yoksa
    # parolalar yalnız kilit kodu ayarlandığında korunur, kilit ekranında bu açıkça söylenir. Kodun kendisi okunmaz:
    # yalnız ayarlı olup olmadığına bakılır, doğruluğunu anahtarlık sınar.
    mobil = Property(bool, lambda s: gizli.MOBIL, constant=True)
    kodVar = Property(bool, lambda s: os.path.exists(os.path.expanduser("~/.config/angora/kilit-kodu")), notify=durumDegisti)

    @Slot(str)
    def kodIleAc(self, kod):
        if not gizli.MOBIL or self._durum != "kilitli" or not kod:
            return
        bekle = int(getattr(self, "_kod_kilit", 0) - time.time())
        if bekle > 0:
            self.dogrulamaSonucu.emit(False, (str(-(-bekle // 60)) + " dakika" if bekle >= 60 else str(bekle) + " saniye")
                                      + " sonra yeniden deneyin.")
            return
        self._durum = "aciliyor"
        self.durumDegisti.emit()

        def bitti(ok):
            if ok:
                self._kod_hata = 0
                self._ac(kod)
                return
            self._durum = "kilitli"
            self.durumDegisti.emit()
            if ok is None:
                self.dogrulamaSonucu.emit(False, "Parolalarınız için önce tabletin kilidini kilit kodunuzla bir kez açın.")
                return
            # Kilit ekranındaki gibi: üst üste yanlışta bekleme süresi artar (5 → 1 dk, 7 → 5 dk, 9+ → 15 dk)
            self._kod_hata = getattr(self, "_kod_hata", 0) + 1
            n = self._kod_hata
            sure = 900 if n >= 9 else 300 if n >= 7 else 60 if n >= 5 else 0
            if sure:
                self._kod_kilit = time.time() + sure
            self.dogrulamaSonucu.emit(False, "Kod yanlış. Tabletin kilidini açtığınız kodu girin.")
        arka(lambda: gizli.mobil_dogrula(kod), bitti)

    # Yüz Tanıma (mobil, iPadOS'taki Face ID gibi): yalnız anahtarlık bu oturumda kilit koduyla zaten açılmışsa
    # yeter. Tablet yeniden başladıktan sonra kod girilmeden anahtarlık kilitlidir: o zaman yine kod sorulur.
    anahtarlikDegisti = Signal()
    anahtarlikAcik = Property(bool, lambda s: getattr(s, "_anahtarlik_acik", False), notify=anahtarlikDegisti)

    def _anahtarlik_yokla(self):
        if not gizli.MOBIL:
            return

        def bitti(kilitli):
            acik = kilitli is False
            if acik != getattr(self, "_anahtarlik_acik", False):
                self._anahtarlik_acik = acik
                self.anahtarlikDegisti.emit()
        arka(gizli.mobil_kilitli, bitti)

    @Slot()
    def yuzIleAc(self):
        """QML: Yuz.sonuc("dogrula", true) geldiğinde çağırır. Anahtarlık kilitliyse açmaz, kod ister."""
        if not gizli.MOBIL or self._durum != "kilitli":
            return
        self._durum = "aciliyor"
        self.durumDegisti.emit()

        def bitti(kilitli):
            if kilitli is False:
                self._ac()
                return
            self._anahtarlik_acik = False
            self.anahtarlikDegisti.emit()
            self._durum = "kilitli"
            self.durumDegisti.emit()
            self.dogrulamaSonucu.emit(False, "Parolalarınız için kilit kodunuzu bir kez girin.")
        arka(gizli.mobil_kilitli, bitti)

    @Slot()
    def kodsuzAc(self):
        """Mobilde kilit kodu ayarlı değilken: anahtarlık boş şifrelidir, şifre sorulmadan açılır."""
        if gizli.MOBIL and self._durum == "kilitli" and not self.kodVar:
            self._durum = "aciliyor"
            self.durumDegisti.emit()
            self._ac("")

    @Slot(str)
    def sifreIleAc(self, parola):
        if self._durum not in ("kilitli",):
            return
        from .kilit_arka import pam_dogrula
        self._durum = "aciliyor"
        self.durumDegisti.emit()

        def bitti(ok):
            if ok:
                self._ac(parola)    # aynı şifre gerekirse sistem anahtarlığını da (sessizce) açar
            else:
                self._durum = "kilitli"
                self.durumDegisti.emit()
                self.dogrulamaSonucu.emit(False, "Şifre yanlış. Bilgisayarı açarken girdiğiniz şifreyi yazın.")
        arka(lambda: pam_dogrula(getpass.getuser(), parola), bitti)

    @Slot()
    def parmakIleAc(self):
        """QML: Parmak.dogrulandi geldiğinde çağırır."""
        if self._durum == "kilitli":
            self._durum = "aciliyor"
            self.durumDegisti.emit()
            self._ac()

    @Slot()
    def canliAc(self):
        """Canlı oturumda şifresiz açma (kurulu sistemde hiçbir şey yapmaz)."""
        if gizli.CANLI and self._durum == "kilitli":
            self._durum = "aciliyor"
            self.durumDegisti.emit()
            self._ac("")

    def _ac(self, parola=None):
        def is_():
            # Sistem anahtarlığı: gnome-keyring'in kendi (İngilizce) penceresi hiç açılmaz. Şifre biliniyorsa
            # anahtarlık onunla açılır (yoksa kurulur); parmak izinde kilitliyse kullanıcıdan bir kez şifre istenir.
            gizli.hazirla(parola)
            ham = gizli.oku("anahtar-zinciri", "kasa", sor=False)
            if ham is None:
                if os.path.exists(K.KASA):
                    raise K.KasaHata("Kasanın anahtarı anahtarlıkta bulunamadı. Bu kasa başka bir hesaptan "
                                     "kopyalanmış olabilir; eşitleme açıksa öğeleriniz buluttan geri gelir.")
                anahtar = K.yeni_anahtar()
                gizli.sakla("anahtar-zinciri", "kasa", base64.b64encode(anahtar).decode(), "AngoraOS: Anahtar Zinciri kasa anahtarı",
                            sor=False)
                return anahtar, []
            anahtar = base64.b64decode(ham)
            return anahtar, K.kasa_oku(anahtar)

        def calis():
            try:
                return ("tamam",) + is_()
            except gizli.KilitliHata:
                if gizli.MOBIL:
                    return ("hata", "Parolalarınız kilitli. Tabletin kilidini kilit kodunuzla bir kez açın.")
                return ("hata", "Bilgisayar açıldığından beri şifre girilmediği için kasa kilitli. "
                                "Bir kez oturum şifrenizi girin; sonra parmak izi yeter.")
            except (K.KasaHata, gizli.GizliHata) as e:
                return ("hata", str(e))

        def bitti(r):
            if not r or r[0] != "tamam":
                self._durum = "kilitli"
                self._hata = r[1] if r else "Kasa açılamadı."
                self.durumDegisti.emit()
                self.dogrulamaSonucu.emit(False, self._hata)
                return
            self._anahtar, self._ogeler = r[1], r[2]
            self._ogeler, degisti = K.temizle(self._ogeler)
            if degisti:
                self._kaydet(esitle=False)
            self._hata = ""
            self._durum = "acik"
            self._gorunum = None
            self._kilit.start()
            self.durumDegisti.emit()
            self.ogelerDegisti.emit()
            self.dogrulamaSonucu.emit(True, "")
            self.wifiYenile()
            self._sizinti_denetle()
            if self.esitlemeHesabi:
                self._esitle_periyot.start()
                self.esitle()
        arka(calis, bitti)

    @Slot()
    def kilitle(self):
        if self._durum != "acik":
            return
        self._anahtar = None
        self._ogeler = []
        self._gorunum = None
        self._sizinti = {}
        self._kod_dosya = None
        self._esitle_periyot.stop()
        self._durum = "kilitli"
        self.durumDegisti.emit()
        self.ogelerDegisti.emit()
        self._anahtarlik_yokla()

    def _acik_mi(self):
        return self._durum == "acik" and self._anahtar is not None

    def _kaydet(self, esitle=True):
        K.kasa_yaz(self._anahtar, self._ogeler)
        self._gorunum = None
        self.ogelerDegisti.emit()
        if esitle and self.esitlemeHesabi:
            self._esitle_gecikme.start()

    def _cikis(self):
        if self._pano and QGuiApplication.clipboard().text() == self._pano:
            QGuiApplication.clipboard().clear()

    # ── Öğeler (QML görünümü: parolalar yok, yalnız işaretler) ──
    def _bul(self, kimlik):
        return next((o for o in self._ogeler if o.get("id") == kimlik and not o.get("yok")), None)

    @Property("QVariantList", notify=ogelerDegisti)
    def ogeler(self):
        if not self._acik_mi():
            return []
        if self._gorunum is None:
            sayac = {}
            for o in self._ogeler:
                if not o.get("yok") and not o.get("silindi") and o.get("parola"):
                    sayac[o["parola"]] = sayac.get(o["parola"], 0) + 1
            l = []
            for o in self._ogeler:
                if o.get("yok"):
                    continue
                g = K.guc(o.get("parola", "")) if o.get("parola") else {"zayif": False, "neden": ""}
                alan = K.alan_adi(o.get("site", ""))
                baslik = o.get("baslik") or alan or o.get("kullanici") or "Adsız"
                sz = self._sizinti.get(K.sha1_onek(o["parola"])[0] + K.sha1_onek(o["parola"])[1]) if o.get("parola") else None
                totp = {}
                if o.get("totp"):
                    try:
                        totp = K._totp_bilgi(o["totp"])
                    except Exception:
                        totp = {}
                l.append({"id": o["id"], "tur": o.get("tur", "parola"), "baslik": baslik, "site": o.get("site", ""), "alan": alan,
                          "kullanici": o.get("kullanici", ""), "parolaVar": bool(o.get("parola")), "parolaUzunluk": len(o.get("parola", "")),
                          "totpVar": bool(o.get("totp")), "hane": totp.get("hane", 6), "periyot": totp.get("periyot", 30),
                          "veren": totp.get("veren", ""), "not": o.get("not", ""),
                          "olusturma": o.get("olusturma", 0), "degisme": o.get("degisme", 0), "parolaDegisme": o.get("parolaDegisme", 0),
                          "silindi": o.get("silindi", 0), "zayif": g["zayif"], "neden": g["neden"],
                          "tekrar": sayac.get(o.get("parola"), 0) if o.get("parola") and not o.get("silindi") else 0,
                          "sizinti": sz or 0, "harf": (baslik[:1] or "?").upper(),
                          "renk": RENKLER[sum(map(ord, alan or baslik)) % len(RENKLER)]})
            l.sort(key=lambda x: x["baslik"].casefold())
            self._gorunum = l
        return self._gorunum

    @Slot(str, result="QVariantMap")
    def oge(self, kimlik):
        return next((x for x in self.ogeler if x["id"] == kimlik), {})

    @Slot(str, result=str)
    def parola(self, kimlik):
        if not self._acik_mi():
            return ""
        o = self._bul(kimlik)
        return o.get("parola", "") if o else ""

    @Slot(str, result=str)
    def totpUri(self, kimlik):
        if not self._acik_mi():
            return ""
        o = self._bul(kimlik)
        return o.get("totp", "") if o else ""

    @Slot("QVariantMap", result=str)
    def kaydet(self, d):
        """Yeni öğe ya da düzenleme. Kimliği döner; hata varsa "!" ile başlayan ileti."""
        if not self._acik_mi():
            return "!Anahtar Zinciri kilitli."
        d = dict(d)
        tur = d.get("tur") or "parola"
        alanlar = {k: str(d.get(k, "") or "").strip() if k != "not" and k != "parola" else str(d.get(k, "") or "")
                   for k in ("baslik", "site", "kullanici", "parola", "not")}
        if tur == "parola" and not alanlar["parola"]:
            return "!Parola boş olamaz."
        if tur == "parola" and not (alanlar["baslik"] or alanlar["site"]):
            return "!Bir web sitesi ya da başlık yazın."
        if tur == "not" and not (alanlar["baslik"] or alanlar["not"].strip()):
            return "!Not boş."
        simdi = time.time()
        o = self._bul(d.get("id", "")) if d.get("id") else None
        if o is None:
            o = K.yeni_oge(tur=tur, **alanlar)
            self._ogeler.append(o)
        else:
            if alanlar["parola"] != o.get("parola", ""):
                o["parolaDegisme"] = simdi
            o.update(alanlar)
            o["degisme"] = simdi
        self._kaydet()
        self._sizinti_denetle()
        return o["id"]

    @Slot(str)
    def sil(self, kimlik):
        o = self._bul(kimlik)
        if o and self._acik_mi():
            o["silindi"] = o["degisme"] = time.time()
            self._kaydet()

    @Slot(str)
    def geriAl(self, kimlik):
        o = self._bul(kimlik)
        if o and self._acik_mi():
            o["silindi"] = 0
            o["degisme"] = time.time()
            self._kaydet()

    @Slot(str)
    def kaliciSil(self, kimlik):
        if not self._acik_mi():
            return
        self._ogeler = [K.iz(o) if o.get("id") == kimlik else o for o in self._ogeler]
        self._kaydet()

    @Slot()
    def silinenleriBosalt(self):
        if not self._acik_mi():
            return
        self._ogeler = [K.iz(o) if o.get("silindi") and not o.get("yok") else o for o in self._ogeler]
        self._kaydet()

    # ── Pano ───────────────────────────────────────────────────
    @Slot(str, str)
    def kopyala(self, kimlik, alan):
        """alan: parola | kullanici | site | kod | not"""
        if not self._acik_mi():
            return
        o = self._bul(kimlik)
        if not o:
            return
        if alan == "kod":
            metin = K.totp_kod(o["totp"])["kod"] if o.get("totp") else ""
        else:
            metin = o.get(alan, "")
        if not metin:
            return
        gizli_mi = alan in ("parola", "kod", "not")
        self.panoya(metin, gizli_mi)
        adlar = {"parola": "Parola", "kullanici": "Kullanıcı adı", "site": "Web sitesi", "kod": "Doğrulama kodu", "not": "Not"}
        self.bildirim.emit(adlar.get(alan, "") + " kopyalandı",
                           f"{PANO_SURESI} saniye sonra panodan silinecek." if gizli_mi else "")

    @Slot(str, bool)
    def panoya(self, metin, gizli_mi=True):
        m = QMimeData()
        m.setText(metin)
        if gizli_mi:      # KDE Klipper ve benzerleri bu işareti görünce geçmişe yazmaz
            m.setData("x-kde-passwordManagerHint", b"secret")
        QGuiApplication.clipboard().setMimeData(m)
        if gizli_mi:
            self._pano = metin
            self._pano_zaman.start()

    def _panoyu_temizle(self):
        if self._pano and QGuiApplication.clipboard().text() == self._pano:
            QGuiApplication.clipboard().clear()
        self._pano = ""

    # ── Doğrulama kodları ──────────────────────────────────────
    @Slot(str, result="QVariantMap")
    def kod(self, kimlik):
        if not self._acik_mi():
            return {}
        o = self._bul(kimlik)
        if not o or not o.get("totp"):
            return {}
        try:
            return K.totp_kod(o["totp"])
        except Exception:
            return {}

    @Slot(str, result="QVariantList")
    def kodCoz(self, metin):
        return K.totp_coz(metin)

    @Slot(str, result="QVariantList")
    def qrOku(self, kaynak):
        """kaynak: 'pano' ya da resim dosyası (file:// adresi). İçindeki doğrulama kodları."""
        resim = QGuiApplication.clipboard().image() if kaynak == "pano" else QImage(_yol(kaynak))
        if resim.isNull():
            return []
        try:
            import numpy as np
            import zxingcpp
        except ImportError:
            return []
        g = resim.convertToFormat(QImage.Format_Grayscale8)
        dizi = np.frombuffer(g.constBits(), dtype=np.uint8, count=g.sizeInBytes()).reshape(g.height(), g.bytesPerLine())[:, :g.width()]
        sonuc = []
        for b in zxingcpp.read_barcodes(np.ascontiguousarray(dizi)):
            sonuc += K.totp_coz(b.text)
        return sonuc

    @Slot(str, str, result=str)
    def kodEkle(self, kimlik, uri):
        """kimlik boşsa yeni 'kod' öğesi; değilse o parolaya eklenir. Öğe kimliğini döner."""
        if not self._acik_mi():
            return ""
        b = K.totp_coz(uri)
        if not b:
            return ""
        b = b[0]
        if kimlik:
            o = self._bul(kimlik)
            if not o:
                return ""
            o["totp"], o["degisme"] = b["uri"], time.time()
        else:
            ad = b["ad"].split(":", 1)[1] if ":" in b["ad"] else b["ad"]
            o = K.yeni_oge(tur="kod", baslik=b["veren"] or ad, kullanici=ad if b["veren"] else "", totp=b["uri"])
            self._ogeler.append(o)
        self._kaydet()
        return o["id"]

    @Slot(str)
    def kodKaldir(self, kimlik):
        o = self._bul(kimlik)
        if o and self._acik_mi():
            o["totp"], o["degisme"] = "", time.time()
            if o.get("tur") == "kod":
                o["silindi"] = time.time()
            self._kaydet()

    # ── Üretici ve güç ─────────────────────────────────────────
    @Slot(int, bool, bool, bool, result=str)
    def uret(self, uzunluk, rakam, simge, okunabilir):
        return K.uret(uzunluk, rakam, simge, okunabilir)

    @Slot(str, result="QVariantMap")
    def guc(self, p):
        return K.guc(p)

    # ── Sızıntı denetimi (Have I Been Pwned, k-anonimlik) ──────
    sizintiDenetimi = Property(bool, lambda s: bool(s._ayar.get("sizinti")), notify=durumDegisti)
    sizintiSoruldu = Property(bool, lambda s: "sizinti" in s._ayar, notify=durumDegisti)

    @Slot(bool)
    def sizintiAyarla(self, acik):
        self._ayar["sizinti"] = bool(acik)
        _ayar_yaz(self._ayar)
        if not acik:
            self._sizinti = {}
            self._gorunum = None
            self.ogelerDegisti.emit()
        self.durumDegisti.emit()
        self._sizinti_denetle()

    def _sizinti_denetle(self):
        if not self._ayar.get("sizinti") or not self._acik_mi():
            return
        bekleyen = {K.sha1_onek(o["parola"]) for o in self._ogeler
                    if o.get("parola") and not o.get("yok") and "".join(K.sha1_onek(o["parola"])) not in self._sizinti}
        if not bekleyen:
            return

        def is_():
            import requests
            sonuc, onekler = {}, {}
            for on, son in bekleyen:
                onekler.setdefault(on, []).append(son)
            for on, sonlar in onekler.items():
                try:
                    r = requests.get("https://api.pwnedpasswords.com/range/" + on, timeout=15,
                                     headers={"Add-Padding": "true", "User-Agent": "AngoraOS-Anahtar-Zinciri"})
                except requests.RequestException:
                    return None
                if r.status_code != 200:
                    return None
                tablo = {}
                for satir in r.text.splitlines():
                    h, _, n = satir.partition(":")
                    tablo[h.strip()] = int(n.strip() or 0)
                for s in sonlar:
                    sonuc[on + s] = tablo.get(s, 0)
            return sonuc

        def bitti(r):
            if r is None:
                self.bildirim.emit("Sızıntı denetimi yapılamadı", "İnternet bağlantınızı denetleyin.")
                return
            if self._acik_mi():
                self._sizinti.update(r)
                self._gorunum = None
                self.ogelerDegisti.emit()
        arka(is_, bitti)

    # ── Wi‑Fi (NetworkManager) ─────────────────────────────────
    wifiAglari = Property("QVariantList", lambda s: s._wifi, notify=wifiDegisti)
    wifiYukleniyor = Property(bool, lambda s: s._wifi_yukleniyor, notify=wifiDegisti)
    nmVar = Property(bool, lambda s: bool(shutil.which("nmcli")), constant=True)

    @Slot()
    def wifiYenile(self):
        if not shutil.which("nmcli"):
            return
        self._wifi_yukleniyor = True
        self.wifiDegisti.emit()

        def is_():
            k, c = calistir(["nmcli", "-t", "-f", "NAME,UUID,TYPE,TIMESTAMP", "connection", "show"], zaman=15)
            if k != 0:
                return []
            l = []
            for satir in c.splitlines():
                p = _nm_bol(satir)
                if len(p) < 4 or p[2] != "802-11-wireless":
                    continue
                k2, c2 = calistir(["nmcli", "-g", "802-11-wireless.ssid,802-11-wireless-security.key-mgmt",
                                   "connection", "show", "uuid", p[1]], zaman=10)
                ayr = _nm_alanlar(c2) if k2 == 0 else []
                ssid = ayr[0] if ayr else p[0]
                guv = ayr[1] if len(ayr) > 1 else ""
                l.append({"ad": p[0], "ssid": ssid or p[0], "uuid": p[1], "son": int(p[3] or 0),
                          "guvenlik": {"wpa-psk": "WPA2 Kişisel", "sae": "WPA3 Kişisel", "none": "WEP", "owe": "Gelişmiş Açık",
                                       "wpa-eap": "WPA Kurumsal", "wpa-eap-suite-b-192": "WPA3 Kurumsal", "": "Açık"}.get(guv, guv),
                          "sifreli": guv not in ("", "owe"), "kurumsal": guv.startswith("wpa-eap")})
            l.sort(key=lambda x: -x["son"])
            return l

        def bitti(l):
            self._wifi = l or []
            self._wifi_yukleniyor = False
            self.wifiDegisti.emit()
        arka(is_, bitti)

    @Slot(str)
    def wifiSifreAl(self, uuid):
        """Kayıtlı Wi‑Fi şifresi. Bilgisayar genelinde saklanan şifreyi NetworkManager yalnız yöneticiye verir:
        önce izinsiz denenir, olmazsa yönetici onayı istenir (canlı oturumda sudo, kurulu sistemde şifre penceresi)."""
        if not self._acik_mi():
            return
        nmcli = shutil.which("nmcli") or "nmcli"
        alan = "802-11-wireless-security.psk,802-11-wireless-security.wep-key0"

        def sifre(c):
            return next((x for x in _nm_alanlar(c) if x), "")

        def is_():
            k, c = calistir([nmcli, "-s", "-g", alan, "connection", "show", "uuid", uuid], zaman=30)
            if k == 0 and sifre(c):
                return sifre(c), ""
            # Şifre nerede? 0: bilgisayarda (yönetici izni gerekir), 1: kullanıcının anahtarlığında, 2: kaydedilmemiş
            k2, c2 = calistir([nmcli, "-g", "802-11-wireless-security.psk-flags,802-11-wireless-security.wep-key-flags",
                               "connection", "show", "uuid", uuid], zaman=15)
            bayrak = [int(x.split()[0]) for x in _nm_alanlar(c2) if x[:1].isdigit()] if k2 == 0 else []
            if bayrak and all(b & 2 for b in bayrak):
                return "", "Bu ağın şifresi kaydedilmemiş; her bağlanışta soruluyor."
            from .servis import yetkili
            k3, c3 = calistir(yetkili([nmcli, "-s", "-g", alan, "connection", "show", "uuid", uuid]), zaman=180)
            if k3 == 0:
                return (sifre(c3), "") if sifre(c3) else ("", "Bu ağın şifresi bilgisayarda kayıtlı değil.")
            if k3 == 126:
                return "", "Şifreyi göstermek için yönetici onayı gerekiyor."
            if k3 == 127:
                return "", "Yönetici şifresi doğrulanamadı."
            return "", "Şifre okunamadı."
        arka(is_, lambda r: self.wifiSifre.emit(uuid, *(r or ("", "Şifre okunamadı."))))

    # ── İçe / dışa aktarma ─────────────────────────────────────
    def _ekle(self, kayitlar):
        """Aynısı zaten olanları atlar. Eklenen sayısı."""
        mevcut = [o for o in self._ogeler if not o.get("yok") and not o.get("silindi")]
        n = 0
        for d in kayitlar:
            if any(K.ayni_mi(d, o) for o in mevcut):
                continue
            o = K.yeni_oge(**{k: v for k, v in d.items() if k in ("tur", "baslik", "site", "kullanici", "parola", "not", "totp",
                                                                   "olusturma", "parolaDegisme")})
            if not o.get("baslik"):
                o["baslik"] = K.alan_adi(o.get("site", "")) or o.get("kullanici", "")
            self._ogeler.append(o)
            mevcut.append(o)
            n += 1
        if n:
            self._kaydet()
            self._sizinti_denetle()
        return n

    @Slot(str, result="QVariantMap")
    def csvOnizle(self, url):
        try:
            with open(_yol(url), encoding="utf-8-sig", errors="replace") as f:
                bicim, kayitlar = K.csv_oku(f.read())
        except (OSError, K.KasaHata) as e:
            return {"hata": str(e) if isinstance(e, K.KasaHata) else "Dosya okunamadı."}
        mevcut = [o for o in self._ogeler if not o.get("yok") and not o.get("silindi")]
        yeni = sum(1 for d in kayitlar if not any(K.ayni_mi(d, o) for o in mevcut))
        return {"bicim": bicim, "sayi": len(kayitlar), "yeni": yeni, "hata": ""}

    @Slot(str, bool)
    def csvIceAktar(self, url, sonra_sil):
        if not self._acik_mi():
            return
        yol = _yol(url)
        try:
            with open(yol, encoding="utf-8-sig", errors="replace") as f:
                bicim, kayitlar = K.csv_oku(f.read())
        except (OSError, K.KasaHata) as e:
            self.iceAktarmaBitti.emit(False, str(e) if isinstance(e, K.KasaHata) else "Dosya okunamadı.", 0)
            return
        n = self._ekle(kayitlar)
        if sonra_sil:      # dışa aktarım dosyası parolaları düz metin tutar
            try:
                os.remove(yol)
            except OSError:
                pass
        self.iceAktarmaBitti.emit(True, f"{bicim} dosyasından {n} öğe eklendi." if n else "Yeni öğe yok; hepsi zaten Anahtar Zinciri'nde.", n)

    # Başka doğrulama uygulamasından kod dosyası (anahtar_kod_ice). Üç adım: önizle → ekle → (istenirse) dosyayı sil.
    # Gizli anahtarlar arayüze verilmez; eklenen kayıtlar önizlemede gösterilenlerdir (dosya yeniden okunmaz).
    @Slot(result=str)
    def kodDosyasiBul(self):
        """Kilit açılınca: İndirilenler'de ya da masaüstünde duran, kasada olmayan kodları içeren dosya (yoksa "")."""
        if not self._acik_mi():
            return ""
        klasorler = []
        for tur in ("DOWNLOAD", "DESKTOP"):
            k, c = calistir(["xdg-user-dir", tur], zaman=3)
            d = c.strip() if k == 0 else ""
            if d and d.rstrip("/") != os.path.expanduser("~"):
                klasorler.append(d)
        return KI.bul(klasorler, self._ogeler, self._ayar.get("atlananDosyalar") or ())

    @Slot(str)
    def kodDosyasiAtla(self, url):
        """Kendiliğinden gösterilen dosya eklenmeden kapatıldı: bir daha sorulmaz (elle yine açılabilir)."""
        z = KI.iz(_yol(url))
        if z:
            self._ayar["atlananDosyalar"] = ((self._ayar.get("atlananDosyalar") or []) + [z])[-20:]
            _ayar_yaz(self._ayar)

    @Slot(str, str, result="QVariantMap")
    def kodDosyaOnizle(self, url, parola):
        """{hata, parolaGerek, bicim, sayi, yeni, var, olmayan, acik, liste: [{baslik, aciklama, durum}]}"""
        self._kod_dosya = None
        if not self._acik_mi():
            return {"hata": "Anahtar Zinciri kilitli."}
        yol = _yol(url)
        try:
            r = KI.oku(yol, parola)
        except KI.ParolaGerek as e:
            return {"hata": str(e) if parola else "", "parolaGerek": True}
        except K.KasaHata as e:
            return {"hata": str(e), "parolaGerek": False}
        yeni, var = KI.ayir(r["kodlar"], self._ogeler)
        self._kod_dosya = {"yol": yol, "kimlik": r["kimlik"], "acik": r["acik"], "yeni": yeni}

        def satir(k, durum):
            ayr = "Steam" if k["tur"] == "steam" else f"{k['hane']} haneli, {k['periyot']} saniyede bir"
            return {"baslik": k["baslik"], "aciklama": (k["kullanici"] + "  ·  " if k["kullanici"] else "") + ayr, "durum": durum}
        liste = [satir(k, "yeni") for k in yeni] + [satir(k, "var") for k in var]
        liste += [{"baslik": o["baslik"], "aciklama": o["neden"][:1].upper() + o["neden"][1:], "durum": "olmaz"} for o in r["desteklenmeyen"]]
        return {"hata": "", "parolaGerek": False, "bicim": r["bicim"], "acik": r["acik"], "sayi": len(liste), "yeni": len(yeni),
                "var": len(var), "olmayan": len(r["desteklenmeyen"]), "liste": liste}

    @Slot(result="QVariantMap")
    def kodDosyaEkle(self):
        """Önizlenen yeni kodları tek seferde ekler. Kasa önce diske yazılır; yazılamazsa hiçbiri eklenmez."""
        d = self._kod_dosya
        if not self._acik_mi() or not d:
            return {"hata": "Anahtar Zinciri kilitli.", "sayi": 0}
        yeni, _ = KI.ayir(d["yeni"], self._ogeler)       # önizlemeden sonra eşitlemeyle gelmiş olabilir
        if yeni:
            tumu = self._ogeler + [KI.ogeye(k) for k in yeni]
            try:
                K.kasa_yaz(self._anahtar, tumu)
            except OSError:
                return {"hata": "Kasa kaydedilemedi; hiçbir kod eklenmedi. Diskte yer olduğundan emin olup yeniden deneyin.", "sayi": 0}
            self._ogeler = tumu
            self._gorunum = None
            self.ogelerDegisti.emit()
            if self.esitlemeHesabi:
                self._esitle_gecikme.start()
        d["yeni"] = []
        return {"hata": "", "sayi": len(yeni)}

    @Slot(result=str)
    def kodDosyaSil(self):
        """İçe aktarılan dosyayı kalıcı siler (yalnız kullanıcı onaylayınca çağrılır). Hata iletisi ya da ""."""
        d, self._kod_dosya = self._kod_dosya, None
        if not d:
            return "Dosya silinemedi."
        try:
            s = os.stat(d["yol"])
            if (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns) != d["kimlik"]:
                return "Dosya bu arada değişmiş; silinmedi."
            os.remove(d["yol"])
        except FileNotFoundError:
            return ""
        except OSError:
            return "Dosya silinemedi. Dosyalar uygulamasından elle silebilirsiniz."
        return ""

    @Slot()
    def kodDosyaBirak(self):
        self._kod_dosya = None

    @Slot(result="QVariantList")
    def firefoxProfilleri(self):
        from .anahtar_ice import profiller
        return profiller()

    @Slot(str, str)
    def firefoxIceAktar(self, profil, birincil):
        if not self._acik_mi():
            return

        def is_():
            try:
                r = subprocess.run([sys.executable, "-m", "angora.anahtar_ice", "firefox", profil], input=birincil + "\n",
                                   capture_output=True, text=True, timeout=120)
                return json.loads(r.stdout.strip().splitlines()[-1])
            except (OSError, subprocess.TimeoutExpired, ValueError, IndexError):
                return {"durum": "hata", "ileti": "Firefox parolaları okunamadı.", "ogeler": []}

        def bitti(r):
            r = r or {"durum": "hata", "ileti": "Firefox parolaları okunamadı.", "ogeler": []}
            if r["durum"] != "tamam":
                self.firefoxSonuc.emit({"durum": r["durum"], "ileti": r.get("ileti", ""), "sayi": 0})
                return
            kayitlar = [dict(x, tur="parola") for x in r["ogeler"]]
            n = self._ekle(kayitlar) if self._acik_mi() else 0
            self.firefoxSonuc.emit({"durum": "tamam", "sayi": n, "ileti": r.get("ileti", "")})
            self.iceAktarmaBitti.emit(True, f"Firefox'tan {n} parola eklendi." if n else "Yeni parola yok; hepsi zaten Anahtar Zinciri'nde.", n)
        arka(is_, bitti)

    @Property(str, constant=True)
    def disaAktarYolu(self):
        """Dışa aktarma penceresinin önerdiği dosya: Belgeler/Parolalar.csv (file:// adresi)."""
        from PySide6.QtCore import QStandardPaths
        d = QStandardPaths.writableLocation(QStandardPaths.DocumentsLocation) or os.path.expanduser("~")
        return QUrl.fromLocalFile(os.path.join(d, "Parolalar.csv")).toString()

    @Slot(str, result=str)
    def disaAktar(self, url):
        if not self._acik_mi():
            return "Anahtar Zinciri kilitli."
        yol = _yol(url)
        try:
            fd = os.open(yol, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
                f.write(K.csv_yaz(self._ogeler))
        except OSError:
            return "Dosya yazılamadı."
        return ""

    # ── Eşitleme ───────────────────────────────────────────────
    @Property(str, notify=esitlemeDegisti)
    def esitlemeHesabi(self):
        return self._ayar.get("esitlemeHesap", "")

    @Property("QVariantMap", notify=esitlemeDegisti)
    def esitleme(self):
        return dict(self._esitleme, hesap=self.esitlemeHesabi, esitleniyor=self._esitleniyor)

    def _rclone(self):
        return (self._hesaplar.rclone if self._hesaplar else "") or shutil.which("rclone") or ""

    def _uzak(self, hesap):
        return f"{hesap}:{UZAK_YOL}"

    def _indir(self, hesap):
        """(var_mi, metin) — dosya yoksa (False, '')."""
        k, c = calistir([self._rclone(), "cat", self._uzak(hesap), "--ask-password=false"], zaman=90)
        if k == 0:
            return True, c
        if "not found" in c.lower() or "doesn't exist" in c.lower() or "no such" in c.lower():
            return False, ""
        raise K.KasaHata("Bulut hesabına ulaşılamadı. İnternet bağlantınızı denetleyin.")

    def _yukle(self, hesap, metin):
        os.makedirs(K.VERI, mode=0o700, exist_ok=True)
        gecici = os.path.join(K.VERI, ".esitleme-gonder.akz")
        with open(gecici, "w", encoding="utf-8") as f:
            f.write(metin)
        try:
            k, c = calistir([self._rclone(), "copyto", gecici, self._uzak(hesap), "--ask-password=false"], zaman=120)
        finally:
            try:
                os.remove(gecici)
            except OSError:
                pass
        if k != 0:
            raise K.KasaHata("Bulut hesabına yazılamadı.")

    @Slot(str)
    def esitlemeYokla(self, hesap):
        """Arayüz: bu hesapta daha önce kurulmuş Anahtar Zinciri var mı? (parola oluştur / parolayı gir)"""
        def is_():
            try:
                return {"hesap": hesap, "var": self._indir(hesap)[0], "hata": ""}
            except K.KasaHata as e:
                return {"hesap": hesap, "var": False, "hata": str(e)}
        arka(is_, lambda r: self.esitlemeSorgu.emit(r or {"hesap": hesap, "var": False, "hata": "Denetlenemedi."}))

    @Slot(str, str)
    def esitlemeKur(self, hesap, parola):
        if not self._acik_mi() or self._esitleniyor:
            return
        if not self._rclone():
            self._esitleme_bitti("hata", "Bulut hesapları için rclone kurulu değil.")
            return
        self._esitleniyor = True
        self._esitleme["durum"], self._esitleme["hata"] = "kuruluyor", ""
        self.esitlemeDegisti.emit()

        def is_():
            var, metin = self._indir(hesap)
            if var:
                kd, uzak, kdf, sarili = K.esitleme_ac(metin, parola=parola)
            else:
                if len(parola) < 8:
                    raise K.KasaHata("Eşitleme parolası en az 8 karakter olmalı.")
                kd, uzak, kdf = K.yeni_anahtar(), [], K.yeni_kdf()
                sarili = K.sar(kd, parola, kdf)
            gizli.sakla("anahtar-zinciri", "esitleme", {"hesap": hesap, "kd": base64.b64encode(kd).decode(), "kdf": kdf,
                                                         "sarili": sarili}, "AngoraOS: Anahtar Zinciri eşitleme anahtarı")
            return var

        def bitti(r):
            self._esitleniyor = False
            if isinstance(r, str):
                self._esitleme_bitti("hata", r)
                return
            self._ayar["esitlemeHesap"] = hesap
            _ayar_yaz(self._ayar)
            self._esitle_periyot.start()
            self.esitlemeDegisti.emit()
            self.esitle()

        def calis():
            try:
                return is_()
            except (K.KasaHata, gizli.GizliHata) as e:
                return str(e)
        arka(calis, bitti)

    @Slot()
    def esitle(self):
        hesap = self.esitlemeHesabi
        if not hesap or not self._acik_mi() or self._esitleniyor:
            return
        self._esitleniyor = True
        self._esitleme["durum"] = "esitleniyor"
        self.esitlemeDegisti.emit()
        yerel = [dict(o) for o in self._ogeler]
        anahtar = self._anahtar

        def is_():
            s = gizli.oku("anahtar-zinciri", "esitleme", json_mu=True)
            if not s or s.get("hesap") != hesap:
                return ("parola", "Eşitleme parolasını yeniden girin.")
            kd = base64.b64decode(s["kd"])
            var, metin = self._indir(hesap)
            uzak, kdf, sarili = [], s["kdf"], s["sarili"]
            if var:
                try:
                    kd, uzak, kdf, sarili = K.esitleme_ac(metin, kd=kd)
                except K.KasaHata as e:
                    return ("parola", str(e))
            birlesik, yerel_d, uzak_d = K.birlestir(yerel, uzak)
            birlesik, temiz_d = K.temizle(birlesik)
            if uzak_d or temiz_d or not var:
                self._yukle(hesap, K.esitleme_paketi(kd, kdf, sarili, birlesik, socket.gethostname()))
            if yerel_d or temiz_d:
                K.kasa_yaz(anahtar, birlesik)
            return ("tamam", birlesik if (yerel_d or temiz_d) else None)

        def calis():
            try:
                return is_()
            except (K.KasaHata, gizli.GizliHata) as e:
                return ("hata", str(e))

        def bitti(r):
            self._esitleniyor = False
            r = r or ("hata", "Eşitlenemedi.")
            if r[0] == "tamam":
                if r[1] is not None and self._acik_mi():
                    # eşitleme sürerken yerelde değişen öğeler kaybolmasın: bir kez daha birleştir
                    self._ogeler = K.birlestir(self._ogeler, r[1])[0]
                    K.kasa_yaz(self._anahtar, self._ogeler)
                    self._gorunum = None
                    self.ogelerDegisti.emit()
                    self._sizinti_denetle()
                self._ayar["esitlemeSon"] = self._esitleme["son"] = time.time()
                _ayar_yaz(self._ayar)
                self._esitleme_bitti("tamam", "")
            else:
                self._esitleme_bitti(r[0], r[1])
        arka(calis, bitti)

    def _esitleme_bitti(self, durum, hata):
        self._esitleniyor = False
        self._esitleme["durum"], self._esitleme["hata"] = durum, hata
        self.esitlemeDegisti.emit()

    @Slot(str)
    def esitlemeParolasi(self, parola):
        """Başka aygıtta parola değişince ya da anahtar kaybolunca: aynı hesaba yeniden bağlan."""
        h = self.esitlemeHesabi
        if h:
            self._ayar.pop("esitlemeHesap", None)
            self.esitlemeKur(h, parola)

    @Slot()
    def esitlemeKapat(self):
        self._ayar.pop("esitlemeHesap", None)
        _ayar_yaz(self._ayar)
        self._esitle_periyot.stop()
        try:
            gizli.sil("anahtar-zinciri", "esitleme")
        except gizli.GizliHata:
            pass
        self._esitleme = {"durum": "", "hata": "", "son": 0}
        self.esitlemeDegisti.emit()


def _nm_alanlar(cikti):
    """nmcli -g a,b connection show …: her alan ayrı satırda, ':' ve '\\' kaçışlı."""
    satirlar = cikti.split("\n")
    if satirlar and satirlar[-1] == "":
        satirlar.pop()
    return [":".join(_nm_bol(s)) for s in satirlar]


def _nm_bol(satir):
    """nmcli -t çıktısı: ':' ayırır, '\\:' kaçışlıdır."""
    p, s, i = [], "", 0
    while i < len(satir):
        c = satir[i]
        if c == "\\" and i + 1 < len(satir):
            s += satir[i + 1]
            i += 2
            continue
        if c == ":":
            p.append(s)
            s = ""
        else:
            s += c
        i += 1
    p.append(s)
    return p
