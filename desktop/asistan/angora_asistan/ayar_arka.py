"""Ayarlar → Kuzgun Asistan bölmesinin arka ucu (QML'de "AsistanAyar"; angora/calistir.py ayarlar uygulamasına ekler).

Model indirme Ayarlar açıkken bu süreçte yapılır (boyut + sha256 doğrulamalı, kaldığı yerden devam eder).
Ayar değişiklikleri ~/.config/angora/ayarlar.json'a yazılır; çalışan asistan hizmeti klasörü izleyip hemen uygular.
"""
import json
import os
import shutil
import subprocess
import threading
import time
import urllib.request

from PySide6.QtCore import QObject, Signal, Slot, Property

from . import ayar as ayarlar
from . import gecmis, model, ses, uyandirma
from .cekirdek import KIMLIK, KUZGUN, _taban


class AsistanAyar(QObject):
    degisti = Signal()
    ilerlemeDegisti = Signal()
    mikDegisti = Signal()
    sonuc = Signal(str, bool, str)        # tür, başarılı mı, ileti

    def __init__(self):
        super().__init__()
        self._d = ayarlar.oku()
        self._indiriliyor = False
        self._iptal = False
        self._ilerleme = 0.0
        self._hata = ""
        self._mik, self._mik_seviye, self._mik_yorum, self._son_aday = None, 0.0, "", ""

    def _bilgi(self):
        m = model.MODEL
        return {"ad": m["ad"], "boyut": m["boyut"], "lisans": m["lisans"], "hazir": model.model_hazir(),
                "sunucu": bool(model.sunucu_yolu()), "bellek_gib": round(model.bellek_gib(), 1),
                "yeterli": model.bellek_gib() == 0 or model.bellek_gib() >= m["en_az_bellek_gib"],
                "en_az": m["en_az_bellek_gib"]}

    ayarlar = Property("QVariantMap", lambda s: s._d, notify=degisti)
    modelBilgi = Property("QVariantMap", _bilgi, notify=degisti)
    indiriliyor = Property(bool, lambda s: s._indiriliyor, notify=degisti)
    ilerleme = Property(float, lambda s: s._ilerleme, notify=ilerlemeDegisti)
    indirmeHata = Property(str, lambda s: s._hata, notify=degisti)
    anahtarVar = Property(bool, lambda s: bool(ayarlar.anahtar_oku()), notify=degisti)
    uyandirmaVar = Property(bool, lambda s: uyandirma.kullanilabilir(), notify=degisti)
    dikteVar = Property(bool, lambda s: ses.dikte_var(), notify=degisti)
    kuzgunCekirdegi = Property(bool, lambda s: KUZGUN, constant=True)
    sesMotoru = Property(str, lambda s: ses.Konusma().motor(), constant=True)

    @Slot(str)
    def sesDene(self, ad):
        """Seçilen konuşma sesini kısa bir cümleyle duyurur."""
        ses.sesi_sec(ad)
        k = self.__dict__.setdefault("_konusma", ses.Konusma())
        k.soyle("Merhaba, ben Kuzgun. Bugün sana nasıl yardımcı olabilirim?")

    @Slot(result=str)
    def konusmaSesi(self):
        return ses.secili_ses()
    gecmisSayisi = Property(int, lambda s: len(gecmis.oku(10_000)), notify=degisti)
    kuzgunGirisli = Property(bool, lambda s: ayarlar.kuzgun_hesabi() is not None, notify=degisti)
    kuzgunCliVar = Property(bool, lambda s: bool(shutil.which("kuzgun")), constant=True)

    # ── Mikrofon denemesi: canlı düzey ve uyandırmanın son duyduğu aday (ses kaydedilmez) ──
    mikDeneniyor = Property(bool, lambda s: s._mik is not None, notify=mikDegisti)
    mikSeviye = Property(float, lambda s: s._mik_seviye, notify=mikDegisti)
    mikYorum = Property(str, lambda s: s._mik_yorum, notify=mikDegisti)
    sonAday = Property(str, lambda s: s._son_aday, notify=mikDegisti)

    @staticmethod
    def _aday_yazisi():
        """Çalışan asistan hizmetinin tanılaması; hizmet çalışmıyorsa başlatılmaz."""
        from PySide6.QtDBus import QDBusConnection, QDBusInterface
        v = QDBusConnection.sessionBus()
        if not v.interface().isServiceRegistered("org.angoraos.Asistan").value():
            return ""
        y = QDBusInterface("org.angoraos.Asistan", "/Asistan", "org.angoraos.Asistan", v).call("Durum").arguments()
        try:
            son = json.loads(y[0])["uyandirma_tani"]["son"]
        except (IndexError, KeyError, TypeError, ValueError):
            return ""
        if not son or time.time() - son.get("zaman", 0) > 60:
            return ""
        return f"“Kuzgun” duyuldu (güven %{round(son['guven'] * 100)})" if son.get("duyuldu") else "Son sözde “Kuzgun” duyulmadı"

    @Slot(bool)
    def mikDene(self, acik):
        if self._mik is not None:
            p, self._mik = self._mik, None
            if p.poll() is None:
                p.terminate()
        self._mik_seviye, self._mik_yorum, self._son_aday = 0.0, "", ""
        argv = ses.kayit_argv() if acik else None
        if argv:
            try:
                p = self._mik = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                                 stderr=subprocess.DEVNULL)
                threading.Thread(target=self._mik_dongu, args=(p,), daemon=True).start()
            except OSError:
                self._mik = None
        self.mikDegisti.emit()

    def _mik_dongu(self, p):
        olcer = ses.DuzeyOlcer(ses.giris_kis)
        olcer.PENCERE_SN = 1.5
        yazi = {"yok": "", "sessiz": "Mikrofondan ses gelmiyor. Ayarlar → Ses → Giriş'i denetle.",
                "ortam": "Yalnız ortam sesi var. Bir şey söyle.", "iyi": "Sesini algılıyorum.",
                "kisik": "Ses çok kısık. Yaklaş ya da giriş düzeyini yükselt.",
                "yuksek": "Ses çok yüksek; düzey düşürülüyor."}
        bitis, n = time.monotonic() + 60, 0          # açık unutulursa bir dakikada kapanır
        while self._mik is p and time.monotonic() < bitis:
            v = p.stdout.read(1600)
            if not v:
                break
            olcer.besle(v)
            n += 1
            if n % 2 == 0:
                self._mik_seviye = min(1.0, ses.rms(v) * 8)
                self._mik_yorum = yazi[olcer.yorum()]
                if n % 20 == 0:
                    self._son_aday = self._aday_yazisi()
                self.mikDegisti.emit()
        if p.poll() is None:
            p.terminate()
        if self._mik is p:
            self._mik, self._mik_seviye = None, 0.0
            self.mikDegisti.emit()

    # ── Kuzgun hesabı (giriş Kuzgun CLI'nin cihaz koduyla; anahtar CLI'nin 0600 dosyasında kalır) ──
    def _kuzgun_terminalde(self, komut):
        if not shutil.which("kuzgun"):
            self.sonuc.emit("kuzgun", False, "Kuzgun bu sistemde kurulu değil (kuzgun paketi).")
            return
        terminal = next((t for t in ("kgx", "gnome-console", "konsole", "x-terminal-emulator") if shutil.which(t)), None)
        if terminal is None:
            self.sonuc.emit("kuzgun", False, "Terminal bulunamadı. Uçbirimde şunu çalıştır: kuzgun " + komut)
            return
        try:
            subprocess.Popen([terminal, "--", "kuzgun", komut], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError as e:
            self.sonuc.emit("kuzgun", False, f"Açılamadı: {e}")
            return
        yol = os.path.join(ayarlar.kuzgun_ev(), "ayarlar.json")
        once = ayarlar.kuzgun_hesabi()

        def bekle():   # giriş tarayıcıda onaylanınca CLI dosyayı yazar; 5 dk boyunca değişikliği bekle
            for _ in range(150):
                time.sleep(2)
                if ayarlar.kuzgun_hesabi() != once:
                    break
            self.degisti.emit()
        threading.Thread(target=bekle, daemon=True).start()

    @Slot()
    def kuzgunGiris(self):
        self._kuzgun_terminalde("giris")

    @Slot()
    def kuzgunCikis(self):
        self._kuzgun_terminalde("cikis")

    @Slot()
    def yenile(self):
        self._d = ayarlar.oku()
        self.degisti.emit()

    @Slot(str, "QVariant")
    def ayarla(self, anahtar, deger):
        if hasattr(deger, "toVariant"):
            deger = deger.toVariant()
        self._d = ayarlar.yaz({anahtar: deger})
        self.degisti.emit()

    @Slot(str)
    def anahtarYaz(self, deger):
        ayarlar.anahtar_yaz(deger)
        self.degisti.emit()

    # ── Model indirme ──────────────────────────────────────────
    @Slot()
    def indir(self):
        if self._indiriliyor:
            return
        self._indiriliyor, self._iptal, self._hata, self._ilerleme = True, False, "", 0.0
        self.degisti.emit()

        def ilerle(inen, toplam):
            self._ilerleme = inen / toplam if toplam else 0.0
            self.ilerlemeDegisti.emit()

        def is_():
            try:
                model.indir(ilerleme=ilerle, iptal=lambda: self._iptal)
                ok, ileti = True, "Model indirildi ve doğrulandı."
            except model.IndirmeHatasi as e:
                ok, ileti = False, str(e)
            self._indiriliyor = False
            self._hata = "" if ok else ileti
            self.degisti.emit()
            self.sonuc.emit("indir", ok, ileti)
        threading.Thread(target=is_, daemon=True).start()

    @Slot()
    def indirmeIptal(self):
        self._iptal = True

    @Slot()
    def modelSil(self):
        for y in (model.model_yolu(), model.model_yolu() + ".part"):
            try:
                os.unlink(y)
            except OSError:
                pass
        self.degisti.emit()

    # ── Ağ sunucusu ────────────────────────────────────────────
    @Slot()
    def agSina(self):
        adres = _taban(self._d.get("ag_adres") or "")
        anahtar = ayarlar.anahtar_oku()

        def is_():
            if not adres.startswith(("http://", "https://")):
                self.sonuc.emit("ag", False, "Adres http:// ya da https:// ile başlamalı.")
                return
            bas = {"User-Agent": KIMLIK}      # varsayılan Python-urllib kimliğine Cloudflare 403 (1010) veriyor
            if anahtar:
                bas["Authorization"] = "Bearer " + anahtar
            ist = urllib.request.Request(adres + "/v1/models", headers=bas)
            try:
                with urllib.request.urlopen(ist, timeout=6) as y:
                    veri = json.loads(y.read())
                adlar = [m.get("id", "") for m in veri.get("data", [])]
                self.sonuc.emit("ag", True, "Bağlandı. Model: " + (", ".join(a for a in adlar if a) or "bilinmiyor"))
            except (OSError, ValueError) as e:
                self.sonuc.emit("ag", False, f"Bağlanılamadı: {e}")
        threading.Thread(target=is_, daemon=True).start()

    @Slot()
    def gecmisSil(self):
        gecmis.sil()
        self.degisti.emit()

    @Slot()
    def asistaniAc(self):
        try:
            subprocess.Popen(["angora-asistan", "goster"], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass
