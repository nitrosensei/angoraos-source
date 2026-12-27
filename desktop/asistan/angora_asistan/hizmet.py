"""Kuzgun Asistan hizmeti (oturum veriyolunda org.angoraos.Asistan) ve katman arayüzü.

Hizmet hiç çağrılmadıysa ÇALIŞMAZ: ilk kısayolda (Meta+K) ya da menü çubuğu simgesinde D-Bus onu systemd kullanıcı
birimi olarak başlatır (angora-asistan.service, angora-asistan.slice). Katman kapalı, model boşaltılmış ve uyandırma
kapalıyken hizmet_bosta_sn (varsayılan 10 dk) sonra kendini kapatır; bellek tamamen geri verilir.

D-Bus (org.angoraos.Asistan, /Asistan):
  Goster() Gizle() Degistir()   katmanı aç / kapat / aç-kapa
  Dinle()                       katmanı açıp hemen dinlemeye başla (uyandırma sözcüğü ve basılı tutma için)
  Sor(metin)                    katmanı açıp metni gönder
  Durum() → JSON                bellek, model durumu, arka uç (ölçüm ve Ayarlar için)
"""
import asyncio
import json
import os
import subprocess
import sys
import threading
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QUrl, ClassInfo, QFileSystemWatcher
from PySide6.QtGui import QGuiApplication, QFont, QIcon, QDesktopServices
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtDBus import QDBusConnection

from . import ayar as ayarlar
from . import gecmis, kaynak, ses, uyandirma
from .araclar import Yurutucu
from .niyet import bitirme_mi, plan_yaniti
from .cekirdek import Beyin, KUZGUN
from .model import YerelModel, MODEL, model_hazir, sunucu_yolu

DBUS_AD = "org.angoraos.Asistan"
DBUS_YOL = "/Asistan"
_BURASI = os.path.dirname(os.path.abspath(__file__))


def qml_dizini():
    for d in (os.path.join(os.path.dirname(_BURASI), "qml"), "/usr/share/angora/asistan"):
        if os.path.isfile(os.path.join(d, "AsistanKatman.qml")):
            return d
    return "/usr/share/angora/asistan"


def angora_qml_dizini():
    depo = os.path.normpath(os.path.join(_BURASI, "..", "..", "qml"))
    return depo if os.path.isdir(os.path.join(depo, "Angora")) else os.path.join(
        os.environ.get("ANGORA_KOK", "/usr/share/angora"), "qml")


# ── Tema için hafif "Sistem" (kabuğun Sistem'i yoklama yapar; burada yalnız ayarlar ve kaynak yolu) ──
def sistem_ana_ekrani():
    """Sistemin ana ekranının adı (kscreen önceliği 1). Wayland'da Qt'nin primaryScreen'i buna uymaz."""
    try:
        c = subprocess.run(["kscreen-doctor", "-j"], capture_output=True, text=True, timeout=8).stdout
        for e in json.loads(c).get("outputs", []):
            if e.get("connected") and e.get("enabled", True) and (e.get("priority") == 1 or e.get("primary")):
                return str(e.get("name", ""))
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    return ""


class HafifSistem(QObject):
    ayarlarDegisti = Signal()
    anaEkranDegisti = Signal()
    _ekranOkundu = Signal(str)

    def __init__(self):
        super().__init__()
        self._a = self._oku()
        self._ana = ""
        self._ekranOkundu.connect(self._ekran_yaz)

    def ekran_oku(self, *_):
        """Ana ekranı arka planda okur (açılışta ve ekran takılıp çıkarılınca)."""
        threading.Thread(target=lambda: self._ekranOkundu.emit(sistem_ana_ekrani()), daemon=True).start()

    @Slot(str)
    def _ekran_yaz(self, ad):
        if ad != self._ana:
            self._ana = ad
            self.anaEkranDegisti.emit()

    anaEkran = Property(str, lambda s: s._ana, notify=anaEkranDegisti)

    @staticmethod
    def _oku():
        try:
            from angora import araclar
            return araclar.ayar_oku()
        except ImportError:
            return {}

    def yenile(self):
        yeni = self._oku()
        if yeni != self._a:
            self._a = yeni
            self.ayarlarDegisti.emit()

    ayarlar = Property("QVariantMap", lambda s: s._a, notify=ayarlarDegisti)
    durum = Property("QVariantMap", lambda s: {"mobil": os.environ.get("ANGORA_MOBIL") == "1"}, constant=True)

    @Slot(str, result=str)
    def kaynak(self, ad):
        try:
            from angora import yollar
            return yollar.adres(ad)
        except ImportError:
            return ""


@ClassInfo({"D-Bus Interface": DBUS_AD})
class AsistanDbus(QObject):
    def __init__(self, arka):
        super().__init__()
        self.a = arka

    @Slot()
    def Goster(self):
        self.a.goster()

    @Slot()
    def Gizle(self):
        self.a.kapat()

    @Slot()
    def Degistir(self):
        self.a.degistir()

    @Slot()
    def Dinle(self):
        self.a.goster()
        self.a.dinle()

    @Slot(str)
    def Sor(self, metin):
        self.a.goster()
        self.a.gonder(metin)

    @Slot(result=str)
    def Durum(self):
        return json.dumps(self.a.durum_bilgisi(), ensure_ascii=False)


class AsistanArka(QObject):
    degisti = Signal()
    konusmaDegisti = Signal()
    seviyeDegisti = Signal()
    yanitGeldi = Signal(str)
    gosterildi = Signal()
    _olay = Signal(str, object)            # asyncio iş parçacığından ana iş parçacığına
    _sonuc = Signal(object)
    _metinGeldi = Signal(int, str, str)    # dinleme numarası, yazı, boşsa nedeni
    _kayitBitti = Signal(int)              # konuşma bitti, yazıya dökülüyor (dinleme numarası)
    _konustu = Signal(int)                 # yanıtın okunması bitti (tur numarası)

    def __init__(self, ortam=None):
        super().__init__()
        self.d = ayarlar.oku()
        self.yerel = YerelModel(bosta_sn=int(self.d["model_bosta_sn"]))
        self.y = Yurutucu(ortam)
        self.beyin = Beyin(self.y, self.yerel)
        self.konusan = ses.Konusma()
        self._gorunur = False
        self._durum = "bos"
        self._seviye = 0.0
        self._konusma = []
        self._sorular = []
        self._soru_imleci = 0
        self._son_etkinlik = time.monotonic()
        self._kayit = None
        self._dinleme = 0            # her dinlemede artar: iptal edilen dinlemenin geç gelen yazısı atılır
        self._tur = 0                # sesli sohbet turu: pencere kapanınca / yeni soruda eskisi geçersizleşir
        self._sesle = False          # son soru sesle soruldu: yanıt okunur, ardından yeniden dinlenir
        self._devam_dinlemesi = False
        self._uyandirma = None
        self._gorev = None
        self._plan = ""               # ekranda duran planın jetonu: "evet" yalnız bu doluyken onay sayılır
        self._dikte_var = ses.dikte_var()
        self.disarida_kapan = os.environ.get("ANGORA_GORUNTU") is None

        self._dongu = asyncio.new_event_loop()
        threading.Thread(target=self._dongu.run_forever, daemon=True, name="asistan-beyin").start()
        self._olay.connect(self._olay_isle)
        self._sonuc.connect(self._sonuc_isle)
        self._metinGeldi.connect(self._dikte_bitti)
        self._kayitBitti.connect(self._kayit_bitti)
        self._konustu.connect(self._konusma_bitti)

        self._izci = QFileSystemWatcher(self)
        if os.path.isdir(os.path.expanduser("~/.config/angora")):
            self._izci.addPath(os.path.expanduser("~/.config/angora"))
        self._izci.directoryChanged.connect(self._ayar_degisti)
        self._bosta = QTimer(self)
        self._bosta.setInterval(30_000)
        self._bosta.timeout.connect(self._bosta_denetle)
        self._bosta.start()
        self._uyandirma_ayarla()
        threading.Thread(target=lambda: self._olay.emit("yarim_islem", self.y.islemleri_toparla()), daemon=True,
                         name="asistan-gunluk").start()

    # ── Özellikler ─────────────────────────────────────────────
    gorunur = Property(bool, lambda s: s._gorunur, notify=degisti)
    durum = Property(str, lambda s: s._durum, notify=degisti)
    seviye = Property(float, lambda s: s._seviye, notify=seviyeDegisti)
    konusma = Property("QVariantList", lambda s: s._konusma, notify=konusmaDegisti)
    ilkKurulum = Property(bool, lambda s: s.d["arka_uc"] == "", notify=degisti)
    dikteVar = Property(bool, lambda s: s._dikte_var, notify=degisti)
    sesliYanit = Property(bool, lambda s: bool(s.d["sesli_yanit"]), notify=degisti)
    disaridaKapan = Property(bool, lambda s: s.disarida_kapan, notify=degisti)

    def _arka_uc_yazi(self):
        a = ayarlar.etkin_arka_uc(self.d)
        if a == "yerel":
            return "Yerel model" + (" (bellekte)" if self.yerel.yuklu() else "")
        if a == "kuzgun":
            return "Kuzgun hesabı" + ("" if ayarlar.kuzgun_hesabi() else " · giriş yapılmamış")
        if a == "ag":
            return "Ağ: " + (self.d.get("ag_adres") or "adres yok").replace("http://", "").replace("https://", "")
        return "Yalnız komutlar · veri bu bilgisayarda"

    arkaUcYazi = Property(str, _arka_uc_yazi, notify=degisti)
    yerelAciklama = Property(str, lambda s: (
        f"{MODEL['ad']}, {MODEL['boyut'] / 1e9:.1f} GB bir kez indirilir; ilk soruda belleğe yüklenir, "
        f"{int(s.d['model_bosta_sn']) // 60} dk kullanılmayınca bellekten atılır.").replace(".", ",", 1), notify=degisti)

    # ── Görünürlük ─────────────────────────────────────────────
    def _durum_ayarla(self, d):
        if d != self._durum:
            self._durum = d
            self.degisti.emit()

    @Slot()
    def goster(self):
        self._son_etkinlik = time.monotonic()
        if not self._gorunur:
            self._gorunur = True
            self.degisti.emit()
        self.gosterildi.emit()

    @Slot()
    def kapat(self):
        self._son_etkinlik = time.monotonic()
        self._sesli_bitir()
        self._plan = ""
        if self._gorunur:
            self._gorunur = False
            self.degisti.emit()

    def _sesli_bitir(self):
        """Dinlemeyi ve okumayı bırakır; süren kayıt atılır (pencere kapandıysa söylenenler gönderilmez)."""
        self._tur += 1
        self._sesle = False
        self.konusan.sustur()
        if self._kayit or self._durum in ("dinliyor", "yaziya_dokuyor"):
            self._dinleme += 1
            if self._kayit:
                self._kayit.iptal()
                self._kayit = None
            self._seviye = 0.0
            self.seviyeDegisti.emit()
            self._durum_ayarla("bos")
        elif self._durum == "konusuyor":
            self._durum_ayarla("bos")
        self._uyandirma_duraklat(False)

    @Slot()
    def degistir(self):
        self.kapat() if self._gorunur else self.goster()

    # ── Konuşma ────────────────────────────────────────────────
    def _ekle(self, rol, metin, kartlar=None, hata=False):
        self._konusma = (self._konusma + [{"rol": rol, "metin": metin, "kartlar": kartlar or [], "hata": hata}])[-30:]
        self.konusmaDegisti.emit()

    def _son_asistan(self, **degisim):
        if self._konusma and self._konusma[-1]["rol"] == "asistan":
            yeni = dict(self._konusma[-1])
            yeni.update(degisim)
            self._konusma = self._konusma[:-1] + [yeni]
            self.konusmaDegisti.emit()

    @Slot(str)
    def gonder(self, metin):
        self._gonder(metin, False)

    def _gonder(self, metin, sesle):
        metin = (metin or "").strip()
        if not metin or self._durum in ("dusunuyor", "model_yukleniyor"):
            return
        self._son_etkinlik = time.monotonic()
        if self._plan and self._plan_yaniti(metin, sesle):
            return
        self._plan = ""
        self._sesli_bitir()
        self._sesle = sesle
        self._sorular = (self._sorular + [metin])[-20:]
        self._soru_imleci = len(self._sorular)
        self._ekle("kullanici", metin)
        self._ekle("asistan", "")
        self._durum_ayarla("dusunuyor")

        def olay(tur, veri):
            self._olay.emit(tur, veri)

        async def is_():
            try:
                return await self.beyin.isle(metin, olay)
            except Exception as e:  # noqa: BLE001
                return {"metin": f"Bir hata oldu: {e}", "kartlar": [], "kaynak": "hata", "hata": True}
        f = asyncio.run_coroutine_threadsafe(is_(), self._dongu)
        self._gorev = f
        f.add_done_callback(lambda f: self._sonuc.emit((metin, f.result() if not f.cancelled() else None)))

    def _plan_yaniti(self, metin, sesle):
        """Plan ekrandayken söylenen/yazılan 'uygula', 'vazgeç'. Başka bir sözse False: olağan soru gibi işlenir."""
        y = plan_yaniti(metin)
        if y is None:
            return False
        jeton = self._plan
        self._sesli_bitir()
        self._ekle("kullanici", metin)
        if y == "evet":
            self._onayla(jeton, sesle)
        elif y == "hayir":
            self.reddet(jeton)
        else:
            self._ekle("asistan", "Planı uygulamam için “uygula” ya da “evet” de. Vazgeçmek için “vazgeç”.")
        return True

    def _olay_isle(self, tur, veri):
        if tur == "onay_sonuc":
            self._onay_sonuc(*veri)
        elif tur == "yarim_islem":
            if veri is not None:
                self._ekle("asistan", veri.metin, [veri.kart])
        elif tur == "uyan":
            self._uyan(veri)
        elif tur == "durum":
            self._durum_ayarla(veri)
        elif tur == "parca":
            if self._konusma and self._konusma[-1]["rol"] == "asistan":
                self._son_asistan(metin=self._konusma[-1]["metin"] + veri)
        elif tur == "kart":
            if self._konusma and self._konusma[-1]["rol"] == "asistan":
                self._son_asistan(kartlar=self._konusma[-1]["kartlar"] + [veri])

    def _sonuc_isle(self, paket):
        soru, s = paket
        self._gorev = None
        self._son_etkinlik = time.monotonic()
        if s is None:
            self._durum_ayarla("bos")
            self._uyandirma_duraklat(False)
            return
        self._son_asistan(metin=s["metin"], kartlar=s.get("kartlar") or [], hata=bool(s.get("hata")))
        kartlar = s.get("kartlar") or []
        plan = next((k["jeton"] for k in kartlar if k.get("tur") == "plan"), "")
        self._plan = plan if self._gorunur and not self.ilkKurulum else ""    # görülmeyen plan sözle onaylanamaz
        self._geri_isaretle(kartlar)
        self._durum_ayarla("bos")
        self.degisti.emit()                         # arka uç yazısı ("bellekte") güncellensin
        self.yanitGeldi.emit(s["metin"])
        if self.d["gecmis"]:
            try:
                gecmis.ekle(soru, s["metin"], s.get("kaynak", ""))
            except OSError:
                pass
        # Onay kartı bekliyorsa ya da hata olduysa sohbet kendiliğinden sürmez: karar ekranda, elle verilir
        if s.get("hata") or any(k.get("tur") == "onay" for k in s.get("kartlar") or []):
            surer = False
        else:
            surer = self._sesle and self._gorunur and bool(self.d.get("eller_serbest", True))
        if s["metin"] and self._gorunur and (self.d["sesli_yanit"] or self._sesle):
            self._seslendir(s["metin"], surer)
        else:
            self._sesle = False
            self._uyandirma_duraklat(False)

    # ── Sesli sohbet: soru → okunan yanıt → yeniden dinleme ────
    KONUSMA_ARDI_SN = 0.4        # hoparlörden çıkan son sesin sönmesi: asistan kendi sesini soru sanmasın

    def _seslendir(self, metin, surer):
        self._tur += 1
        tur = self._tur
        self._sesle = surer
        self._uyandirma_duraklat(True)
        self._durum_ayarla("konusuyor")

        def is_():
            self.konusan.soyle(metin)
            while self.konusan.konusuyor() and self._tur == tur:
                time.sleep(0.05)
            time.sleep(self.KONUSMA_ARDI_SN)
            self._konustu.emit(tur)
        threading.Thread(target=is_, daemon=True, name="asistan-konusma").start()

    def _konusma_bitti(self, tur):
        if tur != self._tur:
            return
        if self._durum == "konusuyor":
            self._durum_ayarla("bos")
        if self._sesle and self._gorunur:
            self._dinle(devam=True)
        else:
            self._sesle = False
            self._uyandirma_duraklat(False)

    def _uyan(self, pcm):
        """Uyandırma sözcüğü duyuldu. pcm: aynı solukta söylenen sorunun sesi ya da None (yalnız ad söylendi)."""
        if self._durum not in ("bos", "konusuyor"):
            return
        self.goster()
        if not self._dikte_var:
            return
        if pcm is None:
            self._dinle()
            return
        self._sesli_bitir()
        self._uyandirma_duraklat(True)
        self.konusan.hazirla()
        self._devam_dinlemesi = True
        self._dinleme += 1
        no = self._dinleme
        self._durum_ayarla("yaziya_dokuyor")

        def is_():
            metin, neden = ses.yaziya_dok(ses.wav_yaz(pcm))
            # Büyük model adı doğrulamazsa söylenen hiçbir yere gönderilmez; yalnız dinlemeye geçilir (yanlış tetikleme)
            if uyandirma.adla_mi_basliyor(metin) is None:
                metin = "Kuzgun"
            self._metinGeldi.emit(no, metin, neden)
        threading.Thread(target=is_, daemon=True, name="asistan-yazi").start()

    @Slot(result=str)
    def oncekiSoru(self):
        if not self._sorular:
            return ""
        self._soru_imleci = max(0, self._soru_imleci - 1)
        return self._sorular[self._soru_imleci]

    @Slot()
    def yeniKonusma(self):
        self._konusma = []
        self._plan = ""
        self.beyin.yeni_konusma()
        self.konusmaDegisti.emit()

    # ── Onay ───────────────────────────────────────────────────
    def _onay_isaretle(self, jeton):
        yeni = []
        for m in self._konusma:
            kartlar = [dict(k, yanitlandi=True) if k.get("jeton") == jeton else k for k in m["kartlar"]]
            yeni.append(dict(m, kartlar=kartlar))
        self._konusma = yeni
        self.konusmaDegisti.emit()

    @Slot(str)
    def onayla(self, jeton):
        self._onayla(jeton, False)

    def _onayla(self, jeton, sesle):
        if self._durum in ("dusunuyor", "model_yukleniyor"):
            return
        self._sesli_bitir()                         # açık mikrofon aynı planı ikinci kez onaylamasın
        self._plan = ""
        self._onay_isaretle(jeton)
        self._arkada(self.y.onayla, jeton, sesle)

    def _arkada(self, is_, arg, sesle=False):
        """Dosya işini ana iş parçacığını dondurmadan yapar; sonucu yanıt olarak eklenir."""
        self._durum_ayarla("dusunuyor")
        f = asyncio.run_coroutine_threadsafe(asyncio.to_thread(is_, arg), self._dongu)
        self._gorev = f                             # sürerken hizmet boşta sayılıp kapanmasın
        f.add_done_callback(lambda f: self._olay.emit("onay_sonuc", (f.result(), sesle)))

    @Slot(str)
    def reddet(self, jeton):
        self._sesli_bitir()
        self._plan = ""
        self._onay_isaretle(jeton)
        r = self.y.reddet(jeton)
        self._ekle("asistan", r.metin)
        self.yanitGeldi.emit(r.metin)

    def _onay_sonuc(self, r, sesle=False):
        self._gorev = None
        self._son_etkinlik = time.monotonic()
        self._geri_isaretle([r.kart])
        self._durum_ayarla("bos")
        self._ekle("asistan", r.metin, [r.kart] if r.kart else [], r.hata)
        self.yanitGeldi.emit(r.metin)
        if sesle and self._gorunur:
            self._seslendir(r.metin, False)

    # ── Plan ve geri alma ──────────────────────────────────────
    @Slot(str, "QVariantList", bool)
    def planSec(self, jeton, nolar, dahil):
        self.y.plan_sec(jeton, nolar, dahil)

    @Slot(str, result="QVariantList")
    def planCikan(self, jeton):
        return self.y.plan_cikan(jeton)

    @Slot(str)
    def geriAl(self, kimlik):
        if self._durum in ("dusunuyor", "model_yukleniyor"):
            return
        self._sesli_bitir()
        self._plan = ""
        self._arkada(lambda k: self.y.calistir("geri_al", {"id": k}), kimlik)

    def _geri_isaretle(self, kartlar):
        """Geri alınan işlemin ekrandaki eski kartlarında düğme kalkar (kısmen alındıysa yeniden denenebilir)."""
        for g in (k for k in kartlar if k.get("tur") == "geri"):
            durum = "kismen" if g["atlananSayi"] else "geri_alindi"

            def yeni(k):
                if k.get("tur") == "islem" and k.get("id") == g["id"]:
                    return dict(k, durum=durum)
                if k.get("tur") == "islemler":
                    return dict(k, liste=[dict(i, durum=durum) if i["id"] == g["id"] else i for i in k["liste"]])
                return k
            self._konusma = [dict(m, kartlar=[yeni(k) for k in m["kartlar"]]) for m in self._konusma]
            self.konusmaDegisti.emit()

    # ── Kart üzerinden doğrudan ayar (anahtar / kaydırıcı) ─────
    @Slot(str, str)
    def ayarDegistir(self, ad, deger):
        arg = {"ayar": ad, "deger": int(deger) if deger.isdigit() else deger}
        threading.Thread(target=self.y.calistir, args=("ayar_degistir", arg), daemon=True).start()

    @Slot(str)
    def baglantiAc(self, adres):
        if adres.startswith(("https://", "http://")):
            QDesktopServices.openUrl(QUrl(adres))

    @Slot(str)
    def ac(self, yol):
        QDesktopServices.openUrl(QUrl.fromLocalFile(yol))

    # ── İlk açılış ve ayarlar ──────────────────────────────────
    @Slot(str)
    def ilkSecim(self, arka_uc):
        if arka_uc not in ayarlar.ARKA_UCLAR:
            return
        self.d = ayarlar.yaz({"arka_uc": arka_uc})
        self.degisti.emit()
        if arka_uc == "yerel" and not (model_hazir() and sunucu_yolu()):
            self._ekle("asistan", "Yerel model henüz indirilmedi. İndirmeyi Ayarlar → Kuzgun Asistan'dan başlatabilirsin; "
                                  "o sırada basit komutlar çalışır.")
            self._ayarlari_ac()
        elif arka_uc == "kuzgun" and not ayarlar.kuzgun_hesabi():
            self._ekle("asistan", "Kuzgun hesabına giriş için Ayarlar → Kuzgun Asistan → Giriş yap. Hesap ücretsizdir; "
                                  "o sırada basit komutlar çalışır.")
            self._ayarlari_ac()
        elif arka_uc == "ag" and not self.d.get("ag_adres"):
            self._ekle("asistan", "Sunucu adresini Ayarlar → Kuzgun Asistan'dan girebilirsin.")
            self._ayarlari_ac()
        else:
            self._ekle("asistan", "Hazırım. Ne yapayım?")

    def _ayarlari_ac(self):
        import subprocess
        try:
            subprocess.Popen(["angora-ayarlar", "asistan"], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass

    @Slot(bool)
    def sesliYanitDegistir(self, acik):
        self.d = ayarlar.yaz({"sesli_yanit": bool(acik)})
        if not acik and self._durum == "konusuyor":
            self._sesli_bitir()
        self.degisti.emit()

    def _ayar_degisti(self, *_):
        eski = self.d
        self.d = ayarlar.oku()
        self.yerel.bosta_sn = int(self.d["model_bosta_sn"])
        if ayarlar.etkin_arka_uc(eski) == "yerel" and ayarlar.etkin_arka_uc(self.d) != "yerel":
            self.yerel.durdur()
        if eski.get("uyandirma") != self.d.get("uyandirma"):
            self._uyandirma_ayarla()
        self.degisti.emit()

    # ── Ses ────────────────────────────────────────────────────
    @Slot()
    def dinle(self):
        self._dinle()

    def _dinle(self, devam=False):
        """devam: yanıttan sonra kendiliğinden dinleme; ses gelmezse sessizce biter."""
        if not self._dikte_var or self._kayit or self._durum not in ("bos", "konusuyor"):
            return
        self._sesli_bitir()
        self._uyandirma_duraklat(True)
        self.konusan.hazirla()
        self._devam_dinlemesi = devam
        self._dinleme += 1
        no = self._dinleme
        self._durum_ayarla("dinliyor")

        def seviye(s):
            self._seviye = s
            self.seviyeDegisti.emit()

        def bitti(wav):
            self._kayitBitti.emit(no)
            metin, neden = ses.yaziya_dok(wav) if wav else ("", kayit.neden)
            self._metinGeldi.emit(no, metin, neden)
        kayit = self._kayit = ses.Kayit(seviye=seviye, bitti=bitti, ilk_sessizlik_sn=5 if devam else 6)
        if not self._kayit.baslat():
            self._kayit = None
            self._durum_ayarla("bos")
            self._uyandirma_duraklat(False)

    @Slot()
    def dinlemeyiBitir(self):
        if self._kayit:
            self._kayit.durdur()

    def _kayit_bitti(self, no):
        if no == self._dinleme and self._durum == "dinliyor":
            self._durum_ayarla("yaziya_dokuyor")

    def _dikte_bitti(self, no, metin, neden):
        if no != self._dinleme:
            return                                   # iptal edildi (pencere kapandı ya da yazıyla soruldu)
        self._kayit = None
        self._seviye = 0.0
        self.seviyeDegisti.emit()
        self._durum_ayarla("bos")
        kalan = uyandirma.adla_mi_basliyor(metin)
        soru = metin if kalan is None else kalan
        if metin and not soru:                       # yalnız "Kuzgun" dendi: soruyu bekle
            self._dinle()
            return
        if soru and bitirme_mi(soru) and not (self._plan and plan_yaniti(soru)):
            self.kapat()
            return
        if soru:
            self._gonder(soru, True)
            return
        self._sesle = False
        self._uyandirma_duraklat(False)
        if self._gorunur and not self._devam_dinlemesi:
            self._ekle("asistan", neden or "Seni duyamadım.")

    def _uyandirma_duraklat(self, evet):
        if self._uyandirma:
            self._uyandirma.duraklat(evet)

    def _uyandirma_ayarla(self):
        if self.d.get("uyandirma") and uyandirma.kullanilabilir():
            if not self._uyandirma:
                self._uyandirma = uyandirma.Uyandirma(lambda pcm: self._olay.emit("uyan", pcm),
                                                      ses.DuzeyOlcer(ses.giris_kis))
                self._uyandirma.baslat()
        elif self._uyandirma:
            self._uyandirma.durdur()
            self._uyandirma = None

    # ── Boşta kapanma ──────────────────────────────────────────
    def _bosta_denetle(self):
        if self._gorunur or self._gorev or self._kayit or self._uyandirma or self.yerel.yuklu() \
                or self.y.bekleyen_var():
            return
        if time.monotonic() - self._son_etkinlik >= int(self.d["hizmet_bosta_sn"]):
            QGuiApplication.quit()

    def durum_bilgisi(self):
        return {"rss_mib": round(kaynak.rss_mib(), 1), "model_yuklu": self.yerel.yuklu(),
                "model_rss_mib": round(kaynak.rss_mib(self.yerel._p.pid), 1) if self.yerel.yuklu() else 0,
                "model_yukleme_sn": round(self.yerel.yukleme_suresi, 2),
                "arka_uc": ayarlar.etkin_arka_uc(self.d), "kuzgun_cekirdegi": KUZGUN,
                "gorunur": self._gorunur, "durum": self._durum, "uyandirma": bool(self._uyandirma),
                "uyandirma_tani": self._uyandirma.tani() if self._uyandirma else {}}

    def kapanis(self):
        self.yerel.durdur()
        if self._uyandirma:
            self._uyandirma.durdur()
        self._dongu.call_soon_threadsafe(self._dongu.stop)


def hizmet(onizleme=False):
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    os.environ.setdefault("QT_LINUX_ACCESSIBILITY_ALWAYS_ON", "1")
    if not onizleme:
        kaynak.oncelik_dusur()
    uyg = QGuiApplication(sys.argv)
    QGuiApplication.setApplicationName("Kuzgun Asistan")
    QGuiApplication.setOrganizationName("AngoraOS")
    QGuiApplication.setDesktopFileName("angora-asistan")
    uyg.setQuitOnLastWindowClosed(False)
    uyg.setFont(QFont("Inter", 10))

    oturum = QDBusConnection.sessionBus()
    if oturum.isConnected() and not onizleme:
        if not oturum.registerService(DBUS_AD):
            return 0                                   # zaten çalışıyor
    if sys.platform.startswith("linux") and not onizleme:
        kaynak.dilimi_ayarla()

    sistem = HafifSistem()
    arka = AsistanArka()
    dbus = AsistanDbus(arka)
    if oturum.isConnected() and not onizleme:
        oturum.registerObject(DBUS_YOL, dbus, QDBusConnection.ExportAllSlots)
    arka._izci.directoryChanged.connect(lambda *_: sistem.yenile())
    if not onizleme:
        uyg.screenAdded.connect(sistem.ekran_oku)
        uyg.screenRemoved.connect(sistem.ekran_oku)
        sistem.ekran_oku()

    motor = QQmlApplicationEngine()
    try:
        from angora.servis import SimgeSaglayici
        motor.addImageProvider("simge", SimgeSaglayici())
    except Exception:  # noqa: BLE001  (simge sağlayıcı yoksa uygulama simgesi boş kalır)
        pass
    motor.addImportPath(angora_qml_dizini())
    motor.rootContext().setContextProperty("Sistem", sistem)
    motor.rootContext().setContextProperty("Asistan", arka)
    d = qml_dizini()
    adaylar = ["AsistanPencereDuz.qml"] if onizleme or os.environ.get("WAYLAND_DISPLAY") is None \
        else ["AsistanPencere.qml", "AsistanPencereDuz.qml"]
    for ad in adaylar:
        motor.load(QUrl.fromLocalFile(os.path.join(d, ad)))
        if motor.rootObjects():
            break
    if not motor.rootObjects():
        print("angora-asistan: QML yüklenemedi", file=sys.stderr)
        return 1
    if onizleme:
        arka.goster()
    goruntu = os.environ.get("ANGORA_GORUNTU")
    if goruntu:
        def kaydet():
            from PySide6.QtQuick import QQuickWindow
            for o in uyg.topLevelWindows():
                if isinstance(o, QQuickWindow) and o.isVisible():
                    o.grabWindow().save(goruntu)
                    break
            uyg.quit()
        QTimer.singleShot(int(os.environ.get("ANGORA_BEKLE", "2500")), kaydet)
    kod = uyg.exec()
    arka.kapanis()
    del motor
    return kod
