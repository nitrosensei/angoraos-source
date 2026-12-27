"""Işıklar uygulamasının QML arka ucu ('Isik')."""
from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot

from angora.servis import arka

from . import aygit, protokol, ram


class IsikArka(QObject):
    degisti = Signal()
    ayarDegisti = Signal()

    def __init__(self):
        super().__init__()
        self._aygit = aygit.bul()
        self._ayar = aygit.ayar_oku()
        self._ilk = self._ayar is None                   # hiç ayar yoksa arayüz kartın şimdiki hâliyle başlar
        self._ayar = self._ayar or protokol.ayar_duzelt({})
        self._surum, self._hata, self._mesgul, self._bekleyen = "", "", False, False
        self._zaman = QTimer(self)                       # art arda değişiklikler (renk seçici, kaydırıcı) tek yazmada
        self._zaman.setSingleShot(True)
        self._zaman.setInterval(120)
        self._zaman.timeout.connect(self._gonder)
        self._ram, self._ram_son = {"var": False}, None
        if self._aygit:
            arka(ram.oku, self._ram_okundu)
            if self._aygit.erisim():
                arka(self._oku, self._okundu)
            else:
                self._hata = "Işık denetleyicisine erişim izni yok. Oturumu kapatıp yeniden açın."

    def _oku(self):
        try:
            return self._aygit.durum(), ""
        except aygit.Hata as e:
            return None, str(e)

    def _ram_okundu(self, s):
        self._ram = s or {"var": False}
        self.degisti.emit()

    def _okundu(self, s):
        durum, self._hata = s or (None, "Kart okunamadı.")
        if durum:
            self._surum = durum[0]
            if self._ilk and durum[1]:
                self._ayar = durum[1]
                self.ayarDegisti.emit()
        self.degisti.emit()

    @Property("QVariantMap", notify=degisti)
    def durum(self):
        msi, ad = aygit.anakart()
        a = self._aygit
        return {"var": bool(a), "msi": msi, "anakart": ad, "kart": a.kart.ad if a else "", "surum": self._surum, "hata": self._hata,
                "denendi": bool(a and a.denendi), "bilinen": bool(a and a.kart.bilinen), "izinli": bool(a and a.izinli(self._ayar)),
                "ramVar": bool(self._ram["var"]), "ramIzinli": "RAM" in self._ayar["izin"]}

    @Property("QVariantList", notify=degisti)
    def bolgeler(self):
        if not self._aygit:
            return []
        ram_ = ["RAM"] if self._ram["var"] and "RAM" in self._ayar["izin"] else []
        return [{"ad": protokol.BOLGE_ADI[b], "deger": b} for b in self._aygit.kart.bolgeler + ram_]

    @Property("QVariantList", constant=True)
    def etkiler(self):
        if not self._aygit:
            return []
        return [{"ad": protokol.ETKILER[k][0], "deger": k, "renk": bool(protokol.ETKILER[k][1]), "gokkusagi": bool(protokol.ETKILER[k][2])}
                for k in protokol.etkiler(self._aygit.kart.aile)]

    @Property("QVariantMap", notify=ayarDegisti)
    def ayar(self):
        return self._ayar

    @Slot("QVariantMap")
    def degistir(self, d):
        """Değişen alanlar. Kaydedilir ve (onay varsa) kısa bir beklemeyle karta gönderilir."""
        self._ayar = protokol.ayar_duzelt({**self._ayar, **d})
        self.ayarDegisti.emit()
        self._zaman.start()

    @Slot(str, "QVariantMap")
    def gorunumVer(self, bolge, d):
        """bolge "*": bütün bölgeler birlikte; yoksa yalnız o bölge (eşitleme kapanır, öbürleri şimdiki hâlinde kalır)."""
        a = self._ayar
        if bolge == "*":
            self.degistir({"esitle": True, "genel": {**a["genel"], **d}})
            return
        b = {k["deger"]: protokol.gorunum(a, k["deger"]) for k in self.bolgeler}
        b[bolge] = {**b[bolge], **d}
        self.degistir({"esitle": False, "bolgeler": b})

    @Slot()
    def onayla(self):
        self.degistir({"izin": self._ayar["izin"] + [self._aygit.kart.kimlik]})
        self.degisti.emit()

    @Slot()
    def ramOnayla(self):
        self.degistir({"izin": self._ayar["izin"] + ["RAM"]})
        self.degisti.emit()

    def _gonder(self):
        try:
            aygit.ayar_yaz(self._ayar)
        except OSError as e:
            self._hata = "Ayar kaydedilemedi: " + (e.strerror or "")
            self.degisti.emit()
        kart = bool(self._aygit and self._aygit.izinli(self._ayar))
        ram_ = bool(self._ram["var"] and "RAM" in self._ayar["izin"])
        if not kart and not ram_:
            return
        if self._mesgul:
            self._bekleyen = True
            return
        self._mesgul, ayar = True, self._ayar

        def is_():
            hata = ""
            try:
                if kart:
                    self._aygit.uygula(ayar)
            except aygit.Hata as e:
                hata = str(e)
            i = ram.istek(ayar)
            if ram_ and i != self._ram_son:              # bellek yavaş hattadır: değişmediyse yeniden yazılmaz
                r = ram.uygula(ayar)
                self._ram_son = None if r else i
                hata = hata or r
            return hata
        arka(is_, self._gonderildi)

    def _gonderildi(self, hata):
        self._mesgul = False
        self._hata = "Karta yazılamadı." if hata is None else hata
        self.degisti.emit()
        if self._bekleyen:
            self._bekleyen = False
            self._gonder()
