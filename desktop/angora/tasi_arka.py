"""Windows'tan Taşı uygulamasının arka ucu (QML'de 'Tasi'). İş mantığı angora/windows_tasi.py'de (Qt'siz, sınanır)."""
import json
import os
import shutil
import threading

from PySide6.QtCore import QObject, Signal, Slot, Property

from . import windows_tasi as wt
from .araclar import calistir
from .servis import arka, baslat_arka


class TasiArka(QObject):
    bolumlerHazir = Signal("QVariantList")
    acildi = Signal("QVariantMap")
    boyutHazir = Signal(str, str, float, int)          # profil, klasör anahtarı, bayt, dosya sayısı
    taramaHazir = Signal("QVariantMap")                # yer imleri, duvar kâğıdı, programlar
    ilerleme = Signal(float, float, str)
    bitti = Signal("QVariantMap")
    calisiyorDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._kok = ""                 # Windows bölümünün bağlama noktası
        self._aygit = ""
        self._biz_bagladik = False
        self._profiller = []
        self._boyutlar = {}            # (profil, anahtar) → bayt
        self._yerimleri = {}           # kimlik → (klasör adı, tür, yol)
        self._iptal = False
        self._calisiyor = False

    calisiyor = Property(bool, lambda s: s._calisiyor, notify=calisiyorDegisti)

    def _durum(self, c):
        self._calisiyor = c
        self.calisiyorDegisti.emit()

    # ── 1) Bölümler ────────────────────────────────────────────
    @Slot()
    def bolumleriBul(self):
        def is_():
            k, c = calistir(wt.LSBLK, zaman=15)
            try:
                l = wt.bolumleri_ayikla(json.loads(c)) if k == 0 else []
            except ValueError:
                l = []
            for b in l:
                b["boyutYazi"] = wt.boyut_yazi(b["boyut"])
            return l
        arka(is_, lambda l: self.bolumlerHazir.emit(l or []))

    # ── 2) Bölümü salt okunur aç ve incele ─────────────────────
    @Slot(str, str)
    def bolumAc(self, aygit, bagli):
        def is_():
            kok, biz = bagli, False
            if not kok:
                k, c = calistir(["udisksctl", "mount", "-b", aygit, "-o", "ro"], zaman=120)
                if k != 0:
                    return {"aygit": aygit, "hata": wt.baglama_hatasi(c)}
                kok, biz = wt.baglama_ciktisi(c), True
                if not kok:
                    return {"aygit": aygit, "hata": "Disk açıldı ama nereye bağlandığı okunamadı."}
            if not wt.windows_mu(kok):
                return {"aygit": aygit, "kok": kok, "biz": biz, "hata": "Bu bölümde Windows kurulu değil (Users klasörü yok)."}
            profiller = wt.profiller(kok)
            return {"aygit": aygit, "kok": kok, "biz": biz, "hizliBaslatma": wt.hizli_baslatma_mi(kok),
                    "profiller": [{"ad": p["ad"], "onedrive": p["onedrive"],
                                   "klasorler": [{"anahtar": x["anahtar"], "ad": x["ad"], "kaynaklar": x["kaynaklar"]}
                                                 for x in p["klasorler"]]} for p in profiller]}

        def geldi(d):
            d = d or {"aygit": aygit, "hata": "Disk incelenemedi."}
            if d.get("kok"):
                self._kok, self._aygit, self._biz_bagladik = d["kok"], aygit, d.get("biz", False)
            self._profiller = d.get("profiller") or []
            self._boyutlar = {}
            self.acildi.emit(d)
        arka(is_, geldi)

    def _profil(self, ad):
        return next((p for p in self._profiller if p["ad"] == ad), None)

    @Slot(str)
    def profilIncele(self, ad):
        """Klasör boyutları (sırayla, arka planda), yer imleri, duvar kâğıdı ve program önerileri."""
        p = self._profil(ad)
        if not p:
            return
        yol = os.path.join(wt._yol(self._kok, "Users") or "", ad)

        def boyutlar():
            for k in p["klasorler"]:
                bayt, sayi = wt.boyut_hesapla(k["kaynaklar"])
                self._boyutlar[(ad, k["anahtar"])] = bayt
                self.boyutHazir.emit(ad, k["anahtar"], float(bayt), sayi)
        threading.Thread(target=boyutlar, daemon=True).start()

        def tara():
            yerimleri = []
            self._yerimleri = {}
            for tarayici, profil_adi, dosya in wt.chromium_profilleri(yol):
                try:
                    with open(dosya, encoding="utf-8") as f:
                        sayi = wt.say(wt.chromium_agaci(json.load(f)))
                except (OSError, ValueError):
                    continue
                if sayi:
                    kimlik = "c%d" % len(self._yerimleri)
                    ad_ = tarayici + (" (" + profil_adi + ")" if profil_adi else "")
                    self._yerimleri[kimlik] = (ad_, "chromium", dosya)
                    yerimleri.append({"id": kimlik, "ad": ad_, "sayi": sayi})
            for profil_adi, places in wt.firefox_windows_profilleri(yol):
                try:
                    a = wt.firefox_agaci(places)
                except Exception:  # noqa: BLE001  (bozuk/kilitli veritabanı: o tarayıcı atlanır)
                    continue
                sayi = sum(wt.say(v) for v in a.values())
                if sayi:
                    kimlik = "f%d" % len(self._yerimleri)
                    self._yerimleri[kimlik] = ("Firefox", "firefox", places)
                    yerimleri.append({"id": kimlik, "ad": "Firefox", "sayi": sayi})
            programlar = wt.program_onerileri(wt.program_dizinleri(self._kok, [yol]))
            k, c = calistir(["flatpak", "list", "--app", "--columns=application"], zaman=20)
            kurulu = set(c.split()) if k == 0 else set()
            for pr in programlar:
                pr["oneriler"] = [dict(o, kurulu=o.get("flathub") in kurulu) for o in pr["oneriler"]]
            return {"profil": ad, "yerimleri": yerimleri, "duvar": wt.duvar_kagidi(yol) is not None,
                    "programlar": programlar}
        arka(tara, lambda d: self.taramaHazir.emit(d or {"profil": ad, "yerimleri": [], "duvar": False, "programlar": []}))

    @Slot(result=float)
    def bosYer(self):
        try:
            return float(shutil.disk_usage(os.path.expanduser("~")).free)
        except OSError:
            return 0.0

    @Slot(float, result=bool)
    def yerYeterli(self, gereken):
        return wt.yer_yeterli_mi(int(gereken), int(self.bosYer()))

    @Slot(float, result=str)
    def boyutYazi(self, b):
        return wt.boyut_yazi(max(0, b))

    # ── 3) Taşı ────────────────────────────────────────────────
    @Slot("QVariantMap")
    def tasi(self, secim):
        """secim: {profil, klasorler: [anahtar], yerimleri: [kimlik], duvar: bool}"""
        if self._calisiyor:
            return
        if hasattr(secim, "toVariant"):
            secim = secim.toVariant()
        p = self._profil(secim.get("profil", ""))
        if not p or not self._kok:
            return
        ev = os.path.expanduser("~")
        hedefler = wt.hedef_dizinler(ev)
        isler, toplam = [], 0
        for k in p["klasorler"]:
            if k["anahtar"] in (secim.get("klasorler") or []):
                isler += [(kaynak, hedefler[k["anahtar"]]) for kaynak in k["kaynaklar"]]
                toplam += self._boyutlar.get((p["ad"], k["anahtar"]), 0)
        if isler and not wt.yer_yeterli_mi(toplam, int(self.bosYer())):
            self.bitti.emit({"hata": "Bu bilgisayarda yeterli boş yer yok: " + wt.boyut_yazi(toplam) + " gerekiyor, "
                             + wt.boyut_yazi(self.bosYer()) + " boş (en az 1 GB boş kalmalı)."})
            return
        self._iptal = False
        self._durum(True)
        profil_yolu = os.path.join(wt._yol(self._kok, "Users") or "", p["ad"])
        kok = self._kok

        def is_():
            sonuc = {"kopyalanan": 0, "atlanan": 0, "hatalar": [], "iptal": False}
            if isler:
                sonuc = wt.Kopyalayici(isler, toplam, [kok],
                                       ilerleme=lambda b, t, a: self.ilerleme.emit(float(b), float(t), a),
                                       iptal=lambda: self._iptal).calistir()
            if not sonuc["iptal"] and secim.get("yerimleri"):
                sonuc["yerimi"] = self._yerimleri_tasi(secim["yerimleri"], hedefler["belgeler"])
            if not sonuc["iptal"] and secim.get("duvar"):
                sonuc["duvar"] = self._duvar_tasi(profil_yolu, hedefler["resimler"], kok)
            sonuc["hatalar"] = [f"{os.path.basename(y)}: {m}" for y, m in sonuc["hatalar"][:50]] + \
                ([f"… ve {len(sonuc['hatalar']) - 50} dosya daha"] if len(sonuc["hatalar"]) > 50 else [])
            return sonuc

        def son(s):
            self._durum(False)
            self.bitti.emit(s or {"hata": "Taşıma tamamlanamadı."})
        arka(is_, son)

    @Slot()
    def iptal(self):
        self._iptal = True

    def _yerimleri_tasi(self, kimlikler, belgeler):
        """Seçilen tarayıcıların yer imleri: Belgeler'e HTML dosyası + (kapalıysa) Firefox'a içe aktarma."""
        kaynaklar = []
        for kimlik in kimlikler:
            if kimlik not in self._yerimleri:
                continue
            ad, tur, yol = self._yerimleri[kimlik]
            try:
                if tur == "chromium":
                    with open(yol, encoding="utf-8") as f:
                        kaynaklar.append((ad, wt.chromium_agaci(json.load(f))))
                else:
                    a = wt.firefox_agaci(yol)
                    kaynaklar.append((ad, [{"ad": "Araç çubuğu", "cocuklar": a["arac"]},
                                           {"ad": "Yer imleri menüsü", "cocuklar": a["menu"]},
                                           {"ad": "Diğer yer imleri", "cocuklar": a["diger"]}]))
            except Exception as e:  # noqa: BLE001
                print("windows-tasi: yer imleri okunamadı", ad, e)
        if not kaynaklar:
            return "Yer imleri okunamadı."
        os.makedirs(belgeler, exist_ok=True)
        dosya = wt.cakisma_adi(os.path.join(belgeler, "Windows Yer İmleri.html"))
        with open(dosya, "w", encoding="utf-8") as f:
            f.write(wt.html_uret(kaynaklar))
        profil = wt.firefox_profili(os.path.expanduser("~"))
        if not profil:
            return ("Yer imleri “" + os.path.basename(dosya) + "” olarak Belgeler'e kaydedildi. Firefox'u bir kez açıp "
                    "Yer imleri → Yer imlerini yönet → İçe aktar ve yedekle → HTML'den içe aktar ile ekleyebilirsiniz.")
        if wt.firefox_calisiyor(profil):
            return ("Firefox açık olduğu için yer imleri şimdi eklenemedi; “" + os.path.basename(dosya) + "” Belgeler'de. "
                    "Firefox'u kapatıp taşımayı yalnız yer imleriyle yeniden başlatın ya da dosyayı Firefox'ta içe aktarın.")
        try:
            places = os.path.join(profil, "places.sqlite")
            mevcut = wt.firefox_agaci(places, immutable=False) if os.path.exists(places) else None
            wt.firefox_ice_aktarmayi_hazirla(profil, wt.html_uret(kaynaklar, mevcut))
        except Exception as e:  # noqa: BLE001
            return "Yer imleri Belgeler'e kaydedildi; Firefox'a eklenemedi (" + str(e) + ")."
        return "Yer imleri Firefox'u bir sonraki açışınızda “Windows'tan” klasöründe olacak (mevcut yer imleriniz korunur)."

    def _duvar_tasi(self, profil_yolu, resimler, kok):
        d = wt.duvar_kagidi(profil_yolu)
        if not d or not wt.guvenli_hedef_mi(resimler, [kok]):
            return ""
        os.makedirs(resimler, exist_ok=True)
        hedef = wt.cakisma_adi(os.path.join(resimler, "Windows duvar kâğıdı" + d[1]))
        try:
            shutil.copyfile(d[0], hedef)
        except OSError:
            return ""
        return hedef

    # ── 4) Diğer ───────────────────────────────────────────────
    @Slot(str)
    def magazadaAc(self, kimlik):
        if kimlik and all(c.isalnum() or c in "._-" for c in kimlik):
            baslat_arka(["angora-magaza", "--uygulama", kimlik])

    @Slot(str)
    def klasorAc(self, anahtar):
        h = wt.hedef_dizinler(os.path.expanduser("~")).get(anahtar)
        if h:
            baslat_arka(["angora-dosyalar", h])

    @Slot()
    def ayir(self):
        """Biz bağladıysak Windows bölümünü ayır (uygulama kapanırken)."""
        if self._biz_bagladik and self._aygit and not self._calisiyor:
            calistir(["udisksctl", "unmount", "--no-user-interaction", "-b", self._aygit], zaman=20)
            self._biz_bagladik = False
