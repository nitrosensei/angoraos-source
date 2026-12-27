"""Posta uygulamasının QML arka ucu ('Posta')."""
import datetime
import getpass
import html
import json
import os
import re
import shutil
import time
import uuid

from PySide6.QtCore import Property, QAbstractListModel, QByteArray, QModelIndex, QObject, QStandardPaths, Qt, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QDesktopServices, QGuiApplication

from angora import rozet
from angora.servis import arka, baslat_arka

from . import depo as depo_, ileti, kimlik, saglayici, sunucu, yazim
from .esitle import Esitleyici

RENKLER = ["#0A84FF", "#30A46C", "#E5484D", "#F76B15", "#8E4EC6", "#12A594", "#D6409F", "#AD7F58"]
KISI_RENK = ["#5E5CE6", "#30A46C", "#E5484D", "#F76B15", "#8E4EC6", "#12A594", "#D6409F", "#AD7F58"]
AYLAR = "Ocak Şubat Mart Nisan Mayıs Haziran Temmuz Ağustos Eylül Ekim Kasım Aralık".split()
GUNLER = "Pazartesi Salı Çarşamba Perşembe Cuma Cumartesi Pazar".split()
KISA_GUN = "Pzt Sal Çar Per Cum Cmt Paz".split()
# Çift tıklayınca çalışabilen ek türleri: posta içinden doğrudan açılmaz, yalnız kaydedilir
TEHLIKELI = {".exe", ".msi", ".bat", ".cmd", ".com", ".scr", ".ps1", ".vbs", ".js", ".jse", ".wsf", ".lnk", ".jar", ".sh", ".bash", ".run", ".py", ".pl",
             ".desktop", ".appimage", ".deb", ".rpm", ".flatpakref", ".hta", ".reg", ".iso", ".img", ".html", ".htm", ".svg", ".xhtml", ".mhtml"}
ALANLAR = ["kimlik", "kimden", "adres", "konu", "ozet", "tarih", "okundu", "yildiz", "ek", "yanitlandi", "bolum", "harf", "renk", "hesapRenk", "yer"]
VARSAYILAN = {"bildirim": True, "geriAlSure": 8, "okunduSay": True, "uzakHep": False}


def renk_sec(s):
    return KISI_RENK[sum((s or "?").lower().encode()) % len(KISI_RENK)]


def bolum(t, bugun=None):
    bugun = bugun or datetime.date.today()
    if not t:
        return "Tarihsiz"
    g = datetime.date.fromtimestamp(t)
    fark = (bugun - g).days
    if fark <= 0:
        return "Bugün"
    if fark == 1:
        return "Dün"
    hafta = bugun - datetime.timedelta(days=bugun.weekday())
    if g >= hafta:
        return "Bu Hafta"
    if g >= hafta - datetime.timedelta(days=7):
        return "Geçen Hafta"
    return AYLAR[g.month - 1] + ("" if g.year == bugun.year else " %d" % g.year)


def kisa_tarih(t, simdi=None):
    if not t:
        return ""
    simdi = simdi or datetime.datetime.now()
    d = datetime.datetime.fromtimestamp(t)
    if d.date() >= simdi.date():
        return d.strftime("%H:%M")
    if (simdi.date() - d.date()).days < 7:
        return KISA_GUN[d.weekday()]
    return "%d %s" % (d.day, AYLAR[d.month - 1][:3]) if d.year == simdi.year else d.strftime("%d.%m.%Y")


def uzun_tarih(t):
    d = datetime.datetime.fromtimestamp(t) if t else None
    return "%d %s %d %s, %s" % (d.day, AYLAR[d.month - 1], d.year, GUNLER[d.weekday()], d.strftime("%H:%M")) if d else ""


class Liste(QAbstractListModel):
    """İleti listesi. Yenilenince yalnız değişen satırlar bildirilir: kaydırma yeri ve seçim yerinde kalır."""
    sayiDegisti = Signal()

    def __init__(self, ust):
        super().__init__(ust)
        self.l = []

    def rowCount(self, _u=QModelIndex()):
        return len(self.l)

    def roleNames(self):
        return {Qt.ItemDataRole.UserRole + i: QByteArray(a.encode()) for i, a in enumerate(ALANLAR)}

    def data(self, ix, rol):
        i = rol - Qt.ItemDataRole.UserRole
        return self.l[ix.row()][ALANLAR[i]] if ix.isValid() and ix.row() < len(self.l) and 0 <= i < len(ALANLAR) else None

    def yaz(self, yeni):
        yk = [x["kimlik"] for x in yeni]
        ortak = set(yk)
        for i in range(len(self.l) - 1, -1, -1):
            if self.l[i]["kimlik"] not in ortak:
                self.beginRemoveRows(QModelIndex(), i, i)
                del self.l[i]
                self.endRemoveRows()
        eski = [x["kimlik"] for x in self.l]
        kume = set(eski)
        if eski != [k for k in yk if k in kume] or len(yeni) - len(eski) > 100:
            self.beginResetModel()
            self.l = list(yeni)
            self.endResetModel()
        else:
            for i, x in enumerate(yeni):
                if i >= len(self.l) or self.l[i]["kimlik"] != x["kimlik"]:
                    self.beginInsertRows(QModelIndex(), i, i)
                    self.l.insert(i, x)
                    self.endInsertRows()
                elif self.l[i] != x:
                    self.l[i] = x
                    self.dataChanged.emit(self.index(i), self.index(i))
        self.sayiDegisti.emit()

    sayi = Property(int, lambda s: len(s.l), notify=sayiDegisti)

    @Slot(int, result=int)
    def kimlikte(self, satir):
        return self.l[satir]["kimlik"] if 0 <= satir < len(self.l) else 0

    @Slot(int, result=int)
    def satir(self, k):
        return next((i for i, x in enumerate(self.l) if x["kimlik"] == k), -1)


class PostaArka(QObject):
    hesaplarDegisti = Signal()
    klasorlerDegisti = Signal()
    ayarlarDegisti = Signal()
    gidenDegisti = Signal()
    listeYenilendi = Signal()
    iletiHazir = Signal(int, str)              # kimlik, hata
    bulundu = Signal("QVariantMap")            # sunucu ayarları (hesap ekleme)
    hesapSonucu = Signal(bool, str)
    bilgi = Signal(str)                        # kısa ileti (alt çubuk)
    geriAlinabilir = Signal(str, str)          # metin, işlem numarası
    aramaBitti = Signal(int)
    cikabilir = Signal()
    _is = Signal(str, object)                  # eşitleyici iş parçacığı → ana iş parçacığı

    def __init__(self):
        super().__init__()
        os.umask(0o077)
        self.d = depo_.Depo()
        self._ayar = depo_.ayar_oku()
        self._es, self._gizli, self._ertelenen = {}, set(), {}
        self._bak = {"klasor": "gelen:*", "suzgec": "", "arama": "", "sinir": 200}
        self._gonderen, self._cikiyor, self._geri = False, 0, None
        self._bekleyen = yazim.Bekleyen()
        self._liste = Liste(self)
        self._okuma = None
        try:
            from .web import Okuma
            self._okuma = Okuma(self)
        except ImportError as e:
            print("posta: web görünümü yok:", e)
        self._is.connect(self._olay)
        self._yenile_z = QTimer(self)
        self._yenile_z.setSingleShot(True)
        self._yenile_z.setInterval(120)
        self._yenile_z.timeout.connect(self._listele)
        self._klasor_z = QTimer(self)
        self._klasor_z.setSingleShot(True)
        self._klasor_z.setInterval(120)
        self._klasor_z.timeout.connect(self._klasor_bildir)
        self._saat = QTimer(self)
        self._saat.setInterval(500)
        self._saat.timeout.connect(self._tik)
        self._saat.start()
        for h in self._hesaplar():
            self._baslat(h)
        if self._hesaplar():
            self._bekci("start")
        self._yenile_z.start()

    # ── Hesaplar ───────────────────────────────────────────────
    def _hesaplar(self):
        return self._ayar.get("hesaplar", [])

    def _hesap(self, k):
        return next((h for h in self._hesaplar() if h["kimlik"] == k), None)

    def _baslat(self, h):
        e = Esitleyici(h, self.d, lambda: kimlik.oku(h), self._is.emit)
        self._es[h["kimlik"]] = e
        e.basla()

    def _bekci(self, is_="restart"):
        baslat_arka(["sh", "-c", "systemctl --user daemon-reload; systemctl --user " + is_ + " angora-posta-bekci.service"])

    def _ayar_yaz(self):
        depo_.ayar_yaz(self._ayar)

    def _hesap_gorunum(self):
        l = []
        for h in self._hesaplar():
            e = self._es.get(h["kimlik"])
            l.append({"kimlik": h["kimlik"], "ad": h["ad"], "eposta": h["eposta"], "etiket": h.get("etiket") or h["eposta"], "renk": h["renk"],
                      "imza": h.get("imza", ""), "durum": e.durum if e else "", "metin": getattr(e, "metin", ""), "microsoft": bool(h.get("microsoft"))})
        return l
    hesaplar = Property("QVariantList", _hesap_gorunum, notify=hesaplarDegisti)

    @Slot(result=str)
    def kullaniciAdi(self):
        try:
            import pwd
            return pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0]
        except (ImportError, KeyError):
            return getpass.getuser()

    @Slot(str, result=bool)
    def adresGecerli(self, a):
        return saglayici.adres_gecerli(a.strip())

    @Slot(str)
    def sunucuBul(self, eposta):
        eposta = eposta.strip()

        def is_():
            s = saglayici.bul(eposta)
            s["microsoftVar"] = bool(s.get("microsoft") and kimlik.microsoft_istemci())
            return dict(s, eposta=eposta)
        arka(is_, lambda s: self.bulundu.emit(s or {"eposta": eposta, "bulunamadi": True}))

    @Slot("QVariantMap")
    def hesapEkle(self, v):
        """v: {ad, eposta, parola, kullanici, imap{}, smtp{}, microsoft?, gonderilen_kendisi, kimlik?}. Önce ikisi de denenir, sonra kaydedilir."""
        v = json.loads(json.dumps(v))
        eposta = v["eposta"].strip()
        eski = self._hesap(v.get("kimlik")) or next((h for h in self._hesaplar() if h["eposta"].lower() == eposta.lower()), None)
        h = dict(eski or {"kimlik": uuid.uuid4().hex[:10], "renk": RENKLER[len(self._hesaplar()) % len(RENKLER)], "imza": ""})
        h.update(ad=v.get("ad", "").strip(), eposta=eposta, kullanici=(v.get("kullanici") or eposta).strip(), gonderilen_kendisi=bool(v.get("gonderilen_kendisi")),
                 microsoft=bool(v.get("microsoft")))
        for t in ("imap", "smtp"):
            h[t] = {"sunucu": str(v[t]["sunucu"]).strip(), "port": int(v[t]["port"]), "guvenlik": "ssl" if v[t]["guvenlik"] == "ssl" else "starttls"}

        def is_():
            try:
                if h["microsoft"]:
                    from angora.pim_hesap import _GeriDonus, tarayicida_ac
                    self._geri = _GeriDonus()
                    sir = kimlik.microsoft_giris(self._geri, tarayicida_ac, eposta)
                else:
                    p = v.get("parola", "")
                    # Google/Apple uygulama parolasını boşluklu gösterir: "abcd efgh ijkl mnop"
                    sir = {"parola": re.sub(r"\s+", "", p) if re.fullmatch(r"\s*[a-z]{4}(\s[a-z]{4}){3}\s*", p) else p}
                s = h["imap"]["sunucu"]
                m = sunucu.imap_baglan(h, sir, 20)
                m.logout()
                s = h["smtp"]["sunucu"]
                m = sunucu.smtp_baglan(h, sir, 20)
                m.quit()
                kimlik.yaz(h, sir)
                return ""
            except Exception as e:  # noqa: BLE001 — kullanıcıya düz cümle
                return sunucu.hata_yazisi(e, locals().get("s", ""))

        def bitti(hata):
            self._geri = None
            if hata is None:
                hata = "Hesap eklenemedi."
            if hata:
                self.hesapSonucu.emit(False, hata)
                return
            self._ayar["hesaplar"] = [x for x in self._hesaplar() if x["kimlik"] != h["kimlik"]] + [h]
            self._ayar_yaz()
            if h["kimlik"] in self._es:
                self._es.pop(h["kimlik"]).kapat()
            self._baslat(h)
            self._bekci()
            self.hesaplarDegisti.emit()
            self.hesapSonucu.emit(True, "")
        arka(is_, bitti)

    @Slot()
    def girisIptal(self):
        if self._geri:
            self._geri.iptal = True

    @Slot(str, "QVariantMap")
    def hesapGuncelle(self, k, alanlar):
        h = self._hesap(k)
        if h:
            h.update({a: str(b) for a, b in dict(alanlar).items() if a in ("ad", "imza", "etiket", "renk")})
            self._ayar_yaz()
            self.hesaplarDegisti.emit()

    @Slot(str)
    def hesapSil(self, k):
        """Yalnız bu bilgisayardan kalkar; sunucudaki iletilere dokunulmaz."""
        e = self._es.pop(k, None)
        if e:
            e.kapat()
        self._ayar["hesaplar"] = [h for h in self._hesaplar() if h["kimlik"] != k]
        self._ayar_yaz()
        self.d.hesap_sil(k)
        arka(lambda: kimlik.sil(k))
        self._bak["klasor"] = "gelen:*"
        self.hesaplarDegisti.emit()
        self._klasor_bildir()
        self._listele()

    def _ayarlar(self):
        return {a: self._ayar.get(a, v) for a, v in VARSAYILAN.items()}
    ayarlar = Property("QVariantMap", _ayarlar, notify=ayarlarDegisti)

    @Slot(str, "QVariant")
    def ayarla(self, ad, deger):
        if ad in VARSAYILAN:
            self._ayar[ad] = type(VARSAYILAN[ad])(deger)
            self._ayar_yaz()
            self.ayarlarDegisti.emit()

    @Slot()
    def varsayilanYap(self):
        baslat_arka(["xdg-mime", "default", "angora-posta.desktop", "x-scheme-handler/mailto"])
        self.bilgi.emit("E-posta bağlantıları artık Posta ile açılır")

    # ── Eşitleyiciden gelenler ─────────────────────────────────
    def _olay(self, tur, v):
        if tur == "liste":
            self._yenile_z.start()
        elif tur == "klasorler":
            self._klasor_z.start()
        elif tur == "govde":
            self.iletiHazir.emit(v["id"], v["hata"])
        elif tur == "durum":
            e = self._es.get(v["hesap"])
            if e:
                e.metin = v["metin"]
            self.hesaplarDegisti.emit()
        elif tur == "hata":
            self.bilgi.emit(v["metin"])
        elif tur == "arama":
            self.aramaBitti.emit(v["sayi"])

    def _klasor_bildir(self):
        self.klasorlerDegisti.emit()
        n = sum(k["okunmamis"] for k in self.d.sor("SELECT okunmamis FROM klasor WHERE tur='gelen'"))
        rozet.yayinla("angora-posta", n)

    def _klasorler(self):
        sira = {"gelen": 0, "taslak": 1, "gonderilen": 2, "arsiv": 3, "istenmeyen": 4, "cop": 5, "": 6, "tumu": 7}
        l = self.d.sor("SELECT id,hesap,ad,tur,okunmamis,toplam,bitti FROM klasor")
        l.sort(key=lambda k: (sira.get(k["tur"], 6), ileti.sade(k["ad"])))
        return [dict(k, id=str(k["id"])) for k in l]
    klasorler = Property("QVariantList", _klasorler, notify=klasorlerDegisti)
    model = Property(QObject, lambda s: s._liste, constant=True)
    profil = Property(QObject, lambda s: s._okuma.profil if s._okuma else None, constant=True)

    # ── Liste ──────────────────────────────────────────────────
    def _klasor_idleri(self, k):
        if k == "gelen:*":
            return [x["id"] for x in self.d.sor("SELECT id FROM klasor WHERE tur='gelen'")]
        if k == "yildiz:*":
            return [x["id"] for x in self.d.sor("SELECT id FROM klasor WHERE tur NOT IN ('cop','istenmeyen','tumu')")]
        return [int(k)] if k.isdigit() else []

    @Slot(str, str, str)
    def listele(self, klasor, suzgec, arama):
        yeni = klasor != self._bak["klasor"]
        self._bak = {"klasor": klasor, "suzgec": suzgec, "arama": arama, "sinir": 200}
        self._listele()
        if yeni:
            self.esitle(klasor)

    @Slot(str)
    def esitle(self, klasor=""):
        for i in self._klasor_idleri(klasor or self._bak["klasor"]):
            k = self.d.klasor(i)
            if k and k["hesap"] in self._es:
                self._es[k["hesap"]].iste("klasor", i)

    @Slot()
    def hepsiniEsitle(self):
        for e in self._es.values():
            e.uyandir()
            e.iste("klasorler")
        self.esitle()

    def _satirlar(self):
        b = self._bak
        return self.d.liste(self._klasor_idleri(b["klasor"]), "yildiz" if b["klasor"] == "yildiz:*" else b["suzgec"], b["arama"], b["sinir"] + len(self._gizli))

    def _listele(self):
        renk, coklu, cikan = {h["kimlik"]: h["renk"] for h in self._hesaplar()}, len(self._hesaplar()) > 1, []
        for i in self._satirlar():
            if i["id"] in self._gizli:
                continue
            giden = i["klasor_tur"] in ("gonderilen", "taslak")
            ad = (i["kime"] or "Alıcı yok") if giden else (i["kimden_ad"] or i["kimden"] or "Bilinmeyen gönderen")
            harf = next((c for c in ad if c.isalnum()), "?")
            cikan.append({"kimlik": i["id"], "kimden": ad, "adres": i["kimden"], "konu": i["konu"] or "(konu yok)", "ozet": i["ozet"], "tarih": kisa_tarih(i["tarih"]),
                          "okundu": bool(i["okundu"]), "yildiz": bool(i["yildiz"]), "ek": bool(i["ek"]), "yanitlandi": bool(i["yanitlandi"]),
                          "bolum": bolum(i["tarih"]), "harf": "İ" if harf == "i" else harf.upper(), "renk": renk_sec(ad if giden else i["kimden"]),
                          "hesapRenk": renk.get(i["hesap"], "") if coklu and ":" in self._bak["klasor"] else "", "yer": i["klasor_ad"] if self._bak["klasor"] == "yildiz:*" else ""})
        self._liste.yaz(cikan)
        self.listeYenilendi.emit()

    @Slot()
    def dahaFazla(self):
        """Listenin sonuna gelindi: önce yereldekiler, bitince sunucudan daha eskiler."""
        if len(self._liste.l) >= self._bak["sinir"]:
            self._bak["sinir"] += 200
            self._listele()
        elif not self._bak["arama"] and not self._bak["suzgec"]:
            for i in self._klasor_idleri(self._bak["klasor"]):
                k = self.d.klasor(i)
                if k and not k["bitti"] and k["hesap"] in self._es:
                    self._bak["sinir"] += 200
                    self._es[k["hesap"]].iste("eski", i)

    @Slot(str)
    def sunucudaAra(self, metin):
        for i in self._klasor_idleri(self._bak["klasor"]):
            k = self.d.klasor(i)
            if k and k["hesap"] in self._es:
                self._es[k["hesap"]].iste("ara", i, metin)

    @Slot(str, int, result=int)
    def uidBul(self, hesap, uid):
        """Bildirimden gelen ileti (henüz eşitlenmediyse 0)."""
        i = self.d.bir("SELECT i.id FROM ileti i JOIN klasor k ON k.id=i.klasor WHERE k.hesap=? AND k.tur='gelen' AND i.uid=?", hesap, uid)
        return i["id"] if i else 0

    # ── Okuma ──────────────────────────────────────────────────
    @Slot(int, bool, bool, str, result="QVariantMap")
    def ac(self, iid, uzak, koyu, vurgu):
        """İletinin gösterimi. Gövde inmemişse {"bekle": true} döner, iletiHazir gelince yeniden çağrılır."""
        i = self.d.ileti(iid)
        if not i:
            return {}
        k = self.d.klasor(i["klasor"])
        d = {"kimlik": iid, "konu": i["konu"] or "(konu yok)", "kimden": i["kimden_ad"] or i["kimden"], "adres": i["kimden"], "tarih": uzun_tarih(i["tarih"]), "yildiz": bool(i["yildiz"]),
             "okundu": bool(i["okundu"]), "harf": ((i["kimden_ad"] or i["kimden"] or "?")[0]).upper(), "renk": renk_sec(i["kimden"]), "tur": k["tur"], "hesap": k["hesap"],
             "bekle": True, "kime": i["kime"], "ekler": [], "cc": ""}
        ham = self.d.ham(i)
        if ham is None:
            if k["hesap"] in self._es:
                self._es[k["hesap"]].iste("govde", iid)
            return d
        guvenilen = i["kimden"].lower() in self._ayar.get("resimGoster", [])
        uzak = uzak or (k["tur"] != "istenmeyen" and (guvenilen or self._ayarlar()["uzakHep"]))
        try:
            c = ileti.coz(ham)
            g = ileti.goster(ham, uzak, koyu, vurgu)
        except Exception as e:  # noqa: BLE001 — bozuk ileti: en azından düz metni
            print("posta: ileti gösterilemedi", repr(e))
            c = {"ekler": [], "kime": [], "cc": [], "abonelik": ""}
            g = {"html": "<pre>" + html.escape(ham[:200000].decode("utf-8", "replace")) + "</pre>", "uzak": 0, "supheli": [], "duz": True}
        d.update(bekle=False, url=self._okuma.goster(g["html"], uzak) if self._okuma else "", uzak=0 if uzak else g["uzak"], supheli=g["supheli"], duz=g["duz"],
                 abonelik=c["abonelik"], kime=", ".join(a or e for a, e in c["kime"]), cc=", ".join(a or e for a, e in c["cc"]),
                 ekler=[dict(e, boyutYazi=_boyut(e["boyut"]), tehlikeli=os.path.splitext(e["ad"])[1].lower() in TEHLIKELI) for e in c["ekler"] if not e["ici"]])
        return d

    @Slot(str)
    def resimGuven(self, adres):
        l = self._ayar.setdefault("resimGoster", [])
        if adres.lower() not in l:
            l.append(adres.lower())
            self._ayar_yaz()

    @Slot(str)
    def baglantiAc(self, url):
        if url.startswith(("https://", "http://", "tel:")):
            QDesktopServices.openUrl(QUrl(url))

    def _ek(self, iid, sira):
        i = self.d.ileti(iid)
        ham = self.d.ham(i) if i else None
        e = next((e for e in ileti.coz(ham)["ekler"] if e["sira"] == sira), None) if ham else None
        return (e["ad"], ileti.ek_verisi(ham, sira)) if e else None

    def _ek_dizini(self):
        d = os.path.join(QStandardPaths.writableLocation(QStandardPaths.StandardLocation.GenericCacheLocation), "angora-posta", uuid.uuid4().hex[:12])
        os.makedirs(d, exist_ok=True)
        return d

    @Slot(int, int)
    def ekAc(self, iid, sira):
        e = self._ek(iid, sira)
        if not e or os.path.splitext(e[0])[1].lower() in TEHLIKELI:
            return
        yol = os.path.join(self._ek_dizini(), e[0])
        with open(yol, "wb") as f:
            f.write(e[1])
        os.chmod(yol, 0o400)          # açılan kopyaya yazılan değişiklik kaybolmasın: uygulama "farklı kaydet" ister
        baslat_arka(["xdg-open", yol])

    @Slot(int, int)
    def ekKaydet(self, iid, sira):
        """sira < 0: hepsi. İndirilenler klasörüne, var olan dosyanın üstüne yazmadan."""
        from angora.web_temel import benzersiz_ad
        i = self.d.ileti(iid)
        ham = self.d.ham(i) if i else None
        if not ham:
            return
        hedef = QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DownloadLocation) or os.path.expanduser("~")
        l = [e for e in ileti.coz(ham)["ekler"] if (not e["ici"] if sira < 0 else e["sira"] == sira)]
        try:
            os.makedirs(hedef, exist_ok=True)
            for e in l:
                ad = benzersiz_ad(hedef, e["ad"])
                yol = os.path.join(hedef, ad)
                with open(yol, "xb") as f:
                    f.write(ileti.ek_verisi(ham, e["sira"]))
                os.chmod(yol, 0o644)
            self.bilgi.emit("“%s” İndirilenler'e kaydedildi" % ad if len(l) == 1 else "%d ek İndirilenler'e kaydedildi" % len(l))
        except OSError as e:
            self.bilgi.emit("Ek kaydedilemedi: " + (e.strerror or str(e)))

    # ── İşaretle, taşı, sil ────────────────────────────────────
    def _grupla(self, idler):
        g = {}
        for iid in idler:
            i = self.d.ileti(int(iid))
            if i:
                g.setdefault(i["klasor"], []).append(i)
        return [(self.d.klasor(k), l) for k, l in g.items()]

    def _is_ekle(self, hesap, tur, veri):
        self.d.yap("INSERT INTO isler(hesap,tur,veri) VALUES(?,?,?)", hesap, tur, json.dumps(veri))
        if hesap in self._es:
            self._es[hesap].iste("islet")

    def _bayrak(self, idler, sutun, bayrak, acik):
        for k, l in self._grupla(idler):
            l = [i for i in l if bool(i[sutun]) != acik]
            if not l:
                continue
            for i in l:
                self.d.yap("UPDATE ileti SET %s=? WHERE id=?" % sutun, int(acik), i["id"])
            if sutun == "okundu":
                self.d.yap("UPDATE klasor SET okunmamis=MAX(0,okunmamis+?) WHERE id=?", -len(l) if acik else len(l), k["id"])
            self._is_ekle(k["hesap"], "bayrak", {"yol": k["yol"], "uidvalidity": k["uidvalidity"], "uidler": [i["uid"] for i in l], "bayrak": bayrak, "acik": acik})
        self._listele()
        self._klasor_z.start()

    @Slot("QVariantList", bool)
    def okundu(self, idler, acik):
        self._bayrak(idler, "okundu", "\\Seen", acik)

    @Slot("QVariantList", bool)
    def yildizla(self, idler, acik):
        self._bayrak(idler, "yildiz", "\\Flagged", acik)

    @Slot("QVariantList", str)
    def tasi(self, idler, hedef):
        """hedef: klasör türü (arsiv, cop, istenmeyen, gelen) ya da klasör kimliği. 6 sn geri alınabilir, sonra sunucuya gider."""
        n, isler = 0, []
        for k, l in self._grupla(idler):
            h = self.d.klasor(int(hedef)) if hedef.isdigit() else self.d.klasor_turu(k["hesap"], hedef)
            if h and h["hesap"] != k["hesap"]:
                self.bilgi.emit("İletiler başka bir hesaba taşınamaz")
                continue
            if not h:
                self.bilgi.emit("%s klasörü bu hesapta yok" % sunucu.GORUNEN.get(hedef, "Hedef"))
                continue
            if h["id"] == k["id"]:
                continue
            isler.append((k, l, h))
            n += len(l)
        if not n:
            return
        no = uuid.uuid4().hex[:8]
        self._gizli.update(i["id"] for _k, l, _h in isler for i in l)
        self._ertelenen[no] = (time.time() + 6, isler)
        self._listele()
        ad = isler[0][2]
        ne = "silindi" if ad["tur"] == "cop" else "arşivlendi" if ad["tur"] == "arsiv" else "“%s” klasörüne taşındı" % ad["ad"]
        self.geriAlinabilir.emit(("İleti " if n == 1 else "%d ileti " % n) + ne, no)

    def _ertelenen_uygula(self, no):
        _z, isler = self._ertelenen.pop(no)
        for k, l, h in isler:
            self.d.yap("UPDATE klasor SET okunmamis=MAX(0,okunmamis-?) WHERE id=?", sum(not i["okundu"] for i in l), k["id"])
            self._is_ekle(k["hesap"], "tasi", {"yol": k["yol"], "uidvalidity": k["uidvalidity"], "uidler": [i["uid"] for i in l], "hedef": h["yol"]})
            for i in l:
                self.d.ileti_sil(i["id"])
                self._gizli.discard(i["id"])
        self._klasor_z.start()

    @Slot(str)
    def geriAl(self, no):
        if no in self._ertelenen:
            for _k, l, _h in self._ertelenen.pop(no)[1]:
                self._gizli.difference_update(i["id"] for i in l)
            self._listele()

    @Slot("QVariantList", result=bool)
    def sil(self, idler):
        """Çöp Kutusu'na taşır. Zaten oradaysa (ya da çöp kutusu yoksa) False: kalıcı silme için onay gerekir."""
        l = [self.d.klasor(self.d.ileti(int(i))["klasor"]) for i in idler if self.d.ileti(int(i))]
        if any(k["tur"] == "cop" or not self.d.klasor_turu(k["hesap"], "cop") for k in l):
            return False
        self.tasi(idler, "cop")
        return True

    @Slot("QVariantList")
    def kaliciSil(self, idler):
        for k, l in self._grupla(idler):
            self._is_ekle(k["hesap"], "sil", {"yol": k["yol"], "uidvalidity": k["uidvalidity"], "uidler": [i["uid"] for i in l]})
            for i in l:
                self.d.ileti_sil(i["id"])
        self._listele()

    # ── Yazma ──────────────────────────────────────────────────
    @Slot(str, result="QVariantList")
    def adresAra(self, s):
        return [{"ad": x["ad"], "eposta": x["eposta"]} for x in self.d.adres_ara(s.strip())]

    def _imza(self, h):
        i = (h or {}).get("imza", "").strip()
        return "<br><br>" + "<br>".join(html.escape(s) for s in i.splitlines()) if i else ""

    def _bos_yazi(self, hesap=""):
        h = self._hesap(hesap) or (self._hesaplar() or [None])[0]
        return {"no": uuid.uuid4().hex[:12], "hesap": h["kimlik"] if h else "", "kime": "", "cc": "", "bcc": "", "konu": "", "govde": self._imza(h), "alinti": "", "ekler": [],
                "yanitlanan": "", "referanslar": [], "taslak": 0, "yanit": 0}

    @Slot(str, int, result="QVariantMap")
    def yaz(self, tur, iid):
        """tur: yeni | yanitla | hepsi | ilet | taslak → yazma penceresinin ilk içeriği."""
        i = self.d.ileti(iid) if iid else None
        ham = self.d.ham(i) if i else None
        if not ham:
            return self._bos_yazi()
        k, c = self.d.klasor(i["klasor"]), ileti.coz(ham)
        y = self._bos_yazi(k["hesap"])
        benim = {h["eposta"].lower() for h in self._hesaplar()}

        def metin(l):
            return ", ".join(ileti.adres_yaz_gorunur(a, e) for a, e in l)
        if tur == "taslak":
            y.update(kime=metin(c["kime"]), cc=metin(c["cc"]), bcc=metin(c["bcc"]), konu=c["konu"], govde=self._duzenlenebilir(c), taslak=iid,
                     yanitlanan=c["yanitlanan"], referanslar=c["referanslar"], ekler=self._ekleri_cikar(ham, c, True))
            return y
        y["yanit"] = iid
        if tur == "ilet":
            y["konu"] = ileti.konu_on(c["konu"], "İlt")
            t = ileti._Temizleyici({})
            t.feed(c["html"] or ileti._duz_html(c["duz"]))
            t.close()
            bas = "".join("<div><b>%s:</b> %s</div>" % (a, html.escape(b)) for a, b in (("Kimden", metin(c["kimden"])), ("Tarih", uzun_tarih(c["tarih"])),
                                                                                        ("Konu", c["konu"]), ("Kime", metin(c["kime"]))) if b)
            y["alinti"] = "<br><div>---------- İletilen ileti ----------</div>" + bas + "<br>" + "".join(t.cikti)
            y["ekler"] = self._ekleri_cikar(ham, c, True)
            return y
        kendi = c["kimden"] and c["kimden"][0][1].lower() in benim         # kendi gönderdiğine yanıt: aynı alıcılara
        kime = c["kime"] if kendi else (c["yanit"] or c["kimden"])
        y["kime"] = metin(kime)
        if tur == "hepsi":
            var_ = benim | {e.lower() for _a, e in kime}
            cc = []
            for a, e in ([] if kendi else c["kime"]) + c["cc"]:
                if e.lower() not in var_:
                    var_.add(e.lower())
                    cc.append((a, e))
            y["cc"] = metin(cc)
        y.update(konu=ileti.konu_on(c["konu"], "Ynt"), yanitlanan=c["mid"], referanslar=c["referanslar"],
                 alinti="<br><div>%s</div><blockquote style=\"margin:4px 0 0;padding-left:12px;border-left:2px solid\">%s</blockquote>"
                 % (html.escape(ileti.alinti_basligi(c)), ileti.alinti(c)))
        return y

    @staticmethod
    def _duzenlenebilir(c):
        if not c["html"]:
            return html.escape(c["duz"].rstrip("\n")).replace("\n", "<br>")
        t = ileti._Temizleyici({})
        t.feed(re.sub(r"(?is)<style\b.*?</style\s*>", "", c["html"]))
        t.close()
        return "".join(t.cikti).strip()

    def _ekleri_cikar(self, ham, c, ici):
        l, d = [], self._ek_dizini() if c["ekler"] else ""
        for n, e in enumerate(c["ekler"]):
            if e["ici"] and not ici:
                continue
            yol = os.path.join(d, "%d-%s" % (n, e["ad"]))
            with open(yol, "wb") as f:
                f.write(ileti.ek_verisi(ham, e["sira"]))
            l.append({"yol": yol, "ad": e["ad"], "boyut": e["boyut"], "boyutYazi": _boyut(e["boyut"])})
        return l

    @Slot(str, result="QVariantMap")
    def mailto(self, url):
        """mailto:a@b?subject=…&body=… (ek parametresi bilerek yok sayılır: bağlantı bilgisayardan dosya ekleyemez).
        GIO adresi "mailto:///a@b" biçiminde verebiliyor: baştaki eğik çizgiler atılır."""
        import urllib.parse
        y, u = self._bos_yazi(), urllib.parse.urlsplit(url)
        s = {k.lower(): v for k, v in urllib.parse.parse_qsl(u.query.replace("+", "%2B"))}
        y.update(kime=", ".join(x for x in (urllib.parse.unquote(u.path).lstrip("/"), s.get("to", "")) if x), cc=s.get("cc", ""), bcc=s.get("bcc", ""), konu=s.get("subject", ""),
                 govde=html.escape(s.get("body", "")).replace("\r\n", "\n").replace("\n", "<br>") + y["govde"])
        return y

    @Slot("QVariantList", result="QVariantList")
    def ekHazirla(self, urller):
        l = []
        for u in urller:
            yol = QUrl(u).toLocalFile() if not isinstance(u, QUrl) else u.toLocalFile()
            if os.path.isfile(yol):
                b = os.path.getsize(yol)
                l.append({"yol": yol, "ad": os.path.basename(yol), "boyut": b, "boyutYazi": _boyut(b)})
        return l

    @staticmethod
    def _alici(s):
        """"Ad <a@b>, c@d; e@f" → ([(ad, adres)], [geçersiz parçalar])"""
        l, yanlis = [], []
        for p in re.findall(r'(?:"[^"]*"|[^,;"])+', s or ""):
            p = p.strip()
            if not p:
                continue
            m = re.fullmatch(r'(?:"?([^"<]*?)"?\s*)<([^<>]+)>', p)
            ad, a = (m.group(1).strip(), m.group(2).strip()) if m else ("", p)
            (l.append((ad, a)) if saglayici.adres_gecerli(a) else yanlis.append(p))
        return l, yanlis

    def _ileti_yap(self, y, belge, taslak):
        h = self._hesap(y["hesap"])
        if not h:
            raise ValueError("Gönderen hesap bulunamadı.")
        kume = {}
        for a in ("kime", "cc", "bcc"):
            kume[a], yanlis = self._alici(y.get(a))
            if yanlis and not taslak:
                raise ValueError("Bu adres geçerli değil: " + yanlis[0])
        alicilar = list(dict.fromkeys(e for a in kume.values() for _ad, e in a))
        if not taslak and not alicilar:
            raise ValueError("En az bir alıcı yazın.")
        for e in y.get("ekler") or []:
            if not os.path.isfile(e["yol"]):
                raise ValueError("Ek bulunamadı: " + e["ad"])
        ham = ileti.olustur((h["ad"], h["eposta"]), kume["kime"], y.get("konu", ""), yazim.html_yaz(belge.textDocument()) if belge else y.get("govde", ""), kume["cc"],
                            kume["bcc"], y.get("ekler") or [], y.get("yanitlanan", ""), y.get("referanslar") or [], y.get("alinti", ""), taslak)
        return h, alicilar, ham

    def _dosya(self, alt, ham):
        d = os.path.join(self.d.dizin, alt)
        os.makedirs(d, exist_ok=True)
        yol = os.path.join(d, uuid.uuid4().hex + ".eml")
        with open(yol, "wb") as f:
            f.write(ham)
            f.flush()
            os.fsync(f.fileno())
        return yol

    def _yer(self, iid):
        i = self.d.ileti(int(iid or 0))
        k = self.d.klasor(i["klasor"]) if i else None
        return {"yol": k["yol"], "uidvalidity": k["uidvalidity"], "uid": i["uid"], "hesap": k["hesap"], "id": i["id"]} if k else None

    @Slot("QVariantMap", QObject, result=str)
    def gonder(self, y, belge):
        """Boş dönerse gönderim sırasına girdi (geri alma süresi başladı); doluysa hata yazısı."""
        y = json.loads(json.dumps(y))
        try:
            h, alicilar, ham = self._ileti_yap(y, belge, False)
            yol = self._dosya("giden", ham)
        except (ValueError, OSError) as e:
            return str(e)
        sure = max(0, int(self._ayarlar()["geriAlSure"]))
        no = self.d.yap("INSERT INTO giden(hesap,yol,kimden,alicilar,konu,zaman,ek) VALUES(?,?,?,?,?,?,?)", h["kimlik"], yol, h["eposta"], json.dumps(alicilar), y.get("konu", ""),
                        time.time() + sure, json.dumps({"yanit": self._yer(y.get("yanit")) if y.get("yanitlanan") else None, "taslak": self._yer(y.get("taslak"))}))
        self.yazilanSil(y["no"])
        self.gidenDegisti.emit()
        if sure:
            self.geriAlinabilir.emit("İleti gönderiliyor…", "giden:%d" % no)
        return ""

    def _giden(self):
        return [{"no": g["id"], "konu": g["konu"] or "(konu yok)", "alici": ", ".join(json.loads(g["alicilar"])), "durum": g["durum"], "hata": g["hata"]}
                for g in self.d.sor("SELECT * FROM giden ORDER BY id")]
    giden = Property("QVariantList", _giden, notify=gidenDegisti)

    @Slot(int)
    def yenidenGonder(self, no):
        self.d.yap("UPDATE giden SET durum='bekliyor', hata='', zaman=0 WHERE id=?", no)
        self.gidenDegisti.emit()

    @Slot(int, result="QVariantMap")
    def gidenDuzenle(self, no):
        """Henüz gitmemiş iletiyi gönderim sırasından alır, yazma penceresine geri verir."""
        g = self.d.bir("SELECT * FROM giden WHERE id=? AND durum!='gonderiliyor'", no)
        if not g:
            return {}
        try:
            with open(g["yol"], "rb") as f:
                ham = f.read()
        except OSError:
            ham = b""
        c, y, ek = ileti.coz(ham), self._bos_yazi(g["hesap"]), json.loads(g["ek"])

        def metin(l):
            return ", ".join(ileti.adres_yaz_gorunur(a, e) for a, e in l)
        acik = {e.lower() for _a, e in c["kime"] + c["cc"]}
        y.update(kime=metin(c["kime"]), cc=metin(c["cc"]), bcc=", ".join(a for a in json.loads(g["alicilar"]) if a.lower() not in acik), konu=c["konu"], govde=self._duzenlenebilir(c),
                 yanitlanan=c["yanitlanan"], referanslar=c["referanslar"], ekler=self._ekleri_cikar(ham, c, True), taslak=(ek.get("taslak") or {}).get("id", 0),
                 yanit=(ek.get("yanit") or {}).get("id", 0))
        self.yazilanKaydet(y, None)      # sıradan çıkarmadan önce diske: arada kapanırsa kaybolmaz
        self.d.yap("DELETE FROM giden WHERE id=?", no)
        self._sil_dosya(g["yol"])
        self.gidenDegisti.emit()
        return y

    @staticmethod
    def _sil_dosya(y):
        try:
            os.remove(y)
        except OSError:
            pass

    def _tik(self):
        simdi = time.time()
        for no in [n for n, (z, _i) in self._ertelenen.items() if z <= simdi or self._cikiyor]:
            self._ertelenen_uygula(no)
        if not self._gonderen:
            g = self.d.bir("SELECT * FROM giden WHERE durum='bekliyor' AND zaman<=? ORDER BY id LIMIT 1", simdi)
            if g:
                self._gonder_simdi(g)
        if self._cikiyor:
            kalan = self.d.bir("SELECT (SELECT COUNT(*) FROM isler)+(SELECT COUNT(*) FROM giden WHERE durum!='hata') n")["n"]
            if not kalan or simdi > self._cikiyor and not self._gonderen:
                self._cikiyor = 0
                self._saat.stop()
                if self.d.bir("SELECT 1 FROM giden"):
                    baslat_arka(["notify-send", "-a", "Posta", "-i", "angora-posta", "Gönderilmeyi bekleyen e-posta var", "Posta yeniden açılınca gönderilecek."])
                self.cikabilir.emit()

    def _gonder_simdi(self, g):
        self._gonderen = True
        self.d.yap("UPDATE giden SET durum='gonderiliyor', hata='' WHERE id=?", g["id"])
        self.gidenDegisti.emit()
        h = self._hesap(g["hesap"])

        def is_():
            try:
                with open(g["yol"], "rb") as f:
                    ham = f.read()
                m = sunucu.smtp_baglan(h, kimlik.oku(h))
            except sunucu.BAGLANTI_HATALARI as e:         # iletiden hiçbir şey gitmedi: güvenle yinelenir
                return ("bekliyor" if not isinstance(e, FileNotFoundError) else "hata", sunucu.hata_yazisi(e, h["smtp"]["sunucu"]))
            except Exception as e:  # noqa: BLE001
                return ("hata", sunucu.hata_yazisi(e))
            try:
                red = sunucu.gonder(m, g["kimden"], json.loads(g["alicilar"]), ham)
            except sunucu.PostaHata as e:
                return ("hata", str(e))
            except Exception:  # noqa: BLE001 — bağlantı veri sırasında koptu: sunucu almış olabilir, kendiliğinden yinelenmez
                return ("hata", "Bağlantı gönderim sırasında koptu. Gitmiş olabilir; yeniden göndermeden önce Gönderilmiş klasörüne bakın.")
            try:
                m.quit()
            except Exception:  # noqa: BLE001
                pass
            return ("gitti", "Bazı alıcılar kabul edilmedi: " + ", ".join(red) if red else "")

        def bitti(r):
            self._gonderen = False
            durum, metin = r or ("hata", "Gönderilemedi.")
            if durum == "gitti":
                self._gitti(g, h)
                self.bilgi.emit(metin or "İleti gönderildi")
            else:
                self.d.yap("UPDATE giden SET durum=?, hata=?, zaman=? WHERE id=?", durum, metin, time.time() + 45, g["id"])
            self.gidenDegisti.emit()
        arka(is_, bitti)

    def _gitti(self, g, h):
        ek = json.loads(g["ek"])
        self.d.yap("DELETE FROM giden WHERE id=?", g["id"])
        for a in json.loads(g["alicilar"]):
            self.d.adres_ekle("", a, 10)
        if h.get("gonderilen_kendisi"):          # Gmail/Outlook kopyayı kendisi koyar: ikinci kopya oluşmasın
            self._sil_dosya(g["yol"])
            k = self.d.klasor_turu(h["kimlik"], "gonderilen")
            if k and h["kimlik"] in self._es:
                self._es[h["kimlik"]].iste("klasor", k["id"])
        else:
            self._is_ekle(h["kimlik"], "ekle", {"klasor": "gonderilen", "dosya": g["yol"]})
        t = ek.get("taslak")
        if t:
            self._taslak_kaldir(t)
        r = ek.get("yanit")
        if r:
            self.d.yap("UPDATE ileti SET yanitlandi=1 WHERE id=?", r["id"])
            self._is_ekle(r["hesap"], "bayrak", {"yol": r["yol"], "uidvalidity": r["uidvalidity"], "uidler": [r["uid"]], "bayrak": "\\Answered", "acik": True})
        self._yenile_z.start()

    def _taslak_kaldir(self, t):
        self._is_ekle(t["hesap"], "sil", {"yol": t["yol"], "uidvalidity": t["uidvalidity"], "uidler": [t["uid"]]})
        self.d.ileti_sil(t["id"])

    @Slot("QVariantMap", QObject, result=str)
    def taslakKaydet(self, y, belge):
        y = json.loads(json.dumps(y))
        try:
            h, _a, ham = self._ileti_yap(y, belge, True)
            yol = self._dosya("taslak", ham)
        except (ValueError, OSError) as e:
            return str(e)
        self._is_ekle(h["kimlik"], "ekle", {"klasor": "taslak", "dosya": yol})
        t = self._yer(y.get("taslak"))
        if t:
            self._taslak_kaldir(t)
        self.yazilanSil(y["no"])
        self._yenile_z.start()
        self.bilgi.emit("Taslaklara kaydedildi")
        return ""

    # Yazılırken birkaç saniyede bir diske: elektrik gitse de yazı kaybolmaz
    def _yazilan(self, no):
        return os.path.join(self.d.dizin, "yazilan", re.sub(r"\W", "", no) + ".json")

    @Slot("QVariantMap", QObject)
    def yazilanKaydet(self, y, belge):
        y = json.loads(json.dumps(y))
        if belge:
            y["govde"] = yazim.html_yaz(belge.textDocument())
        yol = self._yazilan(y["no"])
        os.makedirs(os.path.dirname(yol), exist_ok=True)
        with open(yol + ".yeni", "w", encoding="utf-8") as f:
            json.dump(y, f, ensure_ascii=False)
        os.replace(yol + ".yeni", yol)

    @Slot(str)
    def yazilanSil(self, no):
        self._sil_dosya(self._yazilan(no))

    @Slot(result="QVariantList")
    def yazilanlar(self):
        l, d = [], os.path.join(self.d.dizin, "yazilan")
        for a in sorted(os.listdir(d)) if os.path.isdir(d) else []:
            if a.endswith(".json"):
                try:
                    with open(os.path.join(d, a), encoding="utf-8") as f:
                        l.append(dict(self._bos_yazi(), **json.load(f)))
                except (OSError, ValueError):
                    pass
        return l

    @Slot(QObject, int, int, result="QVariantMap")
    def bicimDurumu(self, belge, bas, son):
        d = yazim.durum(belge.textDocument(), bas, son)
        return self._bekleyen.durum(belge, bas, d) if bas == son else d

    @Slot(QObject, int)
    def yazildi(self, belge, yer):
        self._bekleyen.yazildi(belge, yer)

    @Slot(QObject, int, int, str)
    def bicim(self, belge, bas, son, tur):
        if bas == son:
            self._bekleyen.degistir(belge, bas, tur)
        else:
            yazim.bicim(belge.textDocument(), bas, son, tur)

    @Slot(QObject, int, int, str)
    def listeYap(self, belge, bas, son, tur):
        yazim.liste(belge.textDocument(), bas, son, tur)

    @Slot(QObject, int, int, str, str)
    def baglanti(self, belge, bas, son, url, renk):
        yazim.baglanti(belge.textDocument(), bas, son, url, renk)

    @Slot(bool)
    def onde(self, acik):
        """Pencere öndeyken bekçi aynı iletiyi bir de bildirimle duyurmaz (dosyada sürecin numarası)."""
        yol = depo_.onde_dosyasi()
        try:
            if acik:
                with open(yol, "w", encoding="ascii") as f:
                    f.write(str(os.getpid()))
            else:
                os.remove(yol)
        except OSError:
            pass

    # ── Kapanış ────────────────────────────────────────────────
    @Slot(result=bool)
    def kapan(self):
        """Pencere kapanırken: bekleyen gönderim ve taşımalar bitene kadar süreç arka planda yaşar. True: beklemek gerek."""
        self.d.yap("UPDATE giden SET zaman=0 WHERE durum='bekliyor'")
        for no in list(self._ertelenen):
            self._ertelenen_uygula(no)
        n = self.d.bir("SELECT (SELECT COUNT(*) FROM isler)+(SELECT COUNT(*) FROM giden WHERE durum!='hata') n")["n"]
        if n:
            self._cikiyor = time.time() + 20
            QGuiApplication.setQuitOnLastWindowClosed(False)
        shutil.rmtree(os.path.join(QStandardPaths.writableLocation(QStandardPaths.StandardLocation.GenericCacheLocation), "angora-posta"), ignore_errors=True)
        return bool(n)

    @Slot()
    def kapanmaktanVazgec(self):
        self._cikiyor = 0
        QGuiApplication.setQuitOnLastWindowClosed(True)
        self._saat.start()


def _boyut(b):
    for ad in ("bayt", "KB", "MB", "GB"):
        if b < 1000 or ad == "GB":
            return ("%d %s" % (b, ad) if ad == "bayt" else ("%.1f %s" % (b, ad)).replace(".", ","))
        b /= 1000
