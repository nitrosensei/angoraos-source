"""Takvim arka ucu (QML'de 'Takvim'): etkinlikler, takvimler, CalDAV eşitlemesi, .ics içe/dışa aktarma, uyarılar.

Veri: caldav_depo (yerel .ics + CalDAV). Tekrarlayan etkinlikler recurring_ical_events ile açılır (RRULE, RDATE,
EXDATE, RECURRENCE-ID istisnaları). Zamanlar QML'e yerel saatle milisaniye olarak gider.
Hatırlatıcılar da DepoArka'yı kullanır (aynı eşitleme, izleme ve zamanlayıcı)."""
import datetime as dt
import os
import uuid

import icalendar
from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QFileSystemWatcher

from . import caldav_depo as depo
from . import pim_hesap
from .servis import arka

ESITLEME_ARALIGI = 15 * 60 * 1000
TEKRARLAR = {"": "Yok", "DAILY": "Her gün", "WEEKLY": "Her hafta", "BIWEEKLY": "2 haftada bir", "MONTHLY": "Her ay",
             "YEARLY": "Her yıl"}


def _rrule_kodu(r):
    if not r:
        return ""
    frek = (r.get("FREQ") or [""])[0]
    aralik = int((r.get("INTERVAL") or [1])[0])
    ek = set(r.keys()) - {"FREQ", "INTERVAL", "WKST"}
    if ek:
        return "OZEL"
    if frek == "WEEKLY" and aralik == 2:
        return "BIWEEKLY"
    if aralik == 1 and frek in TEKRARLAR:
        return frek
    return "OZEL"


def _rrule_yazi(r):
    """Özel kuralı kullanıcıya düz cümleyle anlatır (bozmadan korunur)."""
    frek = (r.get("FREQ") or [""])[0]
    aralik = int((r.get("INTERVAL") or [1])[0])
    birim = {"DAILY": "gün", "WEEKLY": "hafta", "MONTHLY": "ay", "YEARLY": "yıl"}.get(frek, "")
    metin = (f"{aralik} {birim}da bir" if aralik > 1 else {"DAILY": "Her gün", "WEEKLY": "Her hafta", "MONTHLY": "Her ay",
                                                            "YEARLY": "Her yıl"}.get(frek, "Özel"))
    gunler = {"MO": "Pzt", "TU": "Sal", "WE": "Çar", "TH": "Per", "FR": "Cum", "SA": "Cmt", "SU": "Paz"}
    if r.get("BYDAY"):
        metin += " (" + ", ".join(gunler.get(str(g)[-2:], str(g)) for g in r["BYDAY"]) + ")"
    if r.get("COUNT"):
        metin += f", {r['COUNT'][0]} kez"
    if r.get("UNTIL"):
        u = r["UNTIL"][0]
        metin += f", {u.day:02d}.{u.month:02d}.{u.year} tarihine kadar"
    return metin


def _tarih_mi(d):
    return isinstance(d, dt.date) and not isinstance(d, dt.datetime)


def _ana_bilesen(cal, tur):
    for b in cal.subcomponents:
        if b.name == tur and b.get("recurrence-id") is None:
            return b
    for b in cal.subcomponents:
        if b.name == tur:
            return b
    return None


def _dilim_ekle(cal, z):
    ad = depo.dilim_adi(z)
    if not any(str(b.get("tzid")) == ad for b in cal.walk("VTIMEZONE")):
        try:
            cal.subcomponents.insert(0, depo.vtimezone(z))
        except Exception as e:
            print("angora: saat dilimi yazılamadı:", e)


def _uyari_dk(b):
    for a in b.walk("VALARM"):
        t = a.get("trigger")
        if t is None:
            continue
        d = t.dt
        if isinstance(d, dt.timedelta):
            return max(0, int(-d.total_seconds() // 60))
    return -1


def acilim(bas, bit, takvim_filtre=None):
    """[(takvim, dosya, açılmış VEVENT, tekrarlı mı)] — bas..bit aralığındaki bütün tekrarlar (Qt'siz; angora-hatirlat da kullanır)."""
    import recurring_ical_events
    sonuc = []
    for v in depo.takvimler("VEVENT"):
        if takvim_filtre is not None and v["kimlik"] not in takvim_filtre:
            continue
        if takvim_filtre is None and not v.get("gorunur", True):
            continue
        for dosya, cal in depo.nesneler(v["kimlik"]):
            try:
                olaylar = recurring_ical_events.of(cal, components=["VEVENT"]).between(bas, bit)
            except Exception:
                try:
                    olaylar = recurring_ical_events.of(cal).between(bas, bit)
                except Exception:
                    continue
            ana = _ana_bilesen(cal, "VEVENT")
            tekrarli = ana is not None and (ana.get("rrule") is not None or ana.get("rdate") is not None)
            # recurring_ical_events açılmış tekrarlarda RECURRENCE-ID'yi taşımıyor: istisnaları kendimiz eşleştiririz
            # (başlangıç, bitiş, başlık ve sıra numarası aynı olan istisna), yoksa taşınmış bir tekrar yeniden taşınamaz.
            istisnalar = {}
            if tekrarli:
                for x in cal.subcomponents:
                    if x.name == "VEVENT" and x.get("recurrence-id") is not None and x.get("dtstart") is not None:
                        istisnalar[_imza(x)] = x.get("recurrence-id").dt
            for o in olaylar:
                if istisnalar and o.get("recurrence-id") is None and _imza(o) in istisnalar:
                    o.add("recurrence-id", istisnalar[_imza(o)])
                sonuc.append((v, dosya, o, tekrarli))
    return sonuc


def _imza(b):
    son = b.get("dtend")
    return (depo.ms(b.get("dtstart").dt), depo.ms(son.dt) if son is not None else 0, str(b.get("summary") or ""),
            int(b.get("sequence") or 0))


def gorunum(v, dosya, o, tekrarli):
    b = o.get("dtstart").dt
    tum = _tarih_mi(b)
    if o.get("dtend") is not None:
        s = o.get("dtend").dt
    elif o.get("duration") is not None:
        s = b + o.get("duration").dt
    else:
        s = b + dt.timedelta(days=1) if tum else b
    bas, bit = depo.ms(b), depo.ms(s)
    rid = o.get("recurrence-id")
    ozgun = depo.ms(rid.dt) if rid is not None else bas
    durum = str(o.get("status") or "").upper()
    return {"kimlik": f"{v['kimlik']}|{dosya}|{ozgun}", "takvim": v["kimlik"], "dosya": dosya,
            "baslik": str(o.get("summary") or "Yeni Etkinlik"), "konum": str(o.get("location") or ""),
            "not": str(o.get("description") or ""), "tumGun": tum, "bas": bas, "bit": max(bit, bas),
            "ozgunBas": ozgun, "renk": v.get("renk", "#0A84FF"), "takvimAd": v.get("ad", ""), "tekrarli": tekrarli,
            "iptal": durum == "CANCELLED", "saltOkunur": bool(v.get("salt_okunur")), "uyari": _uyari_dk(o)}


def uyarilar(once, simdi):
    """Zamanı (once, simdi] aralığına düşen etkinlik uyarıları (VALARM) — bildirim öğeleri."""
    z = depo.yerel_dilim()
    a = dt.datetime.fromtimestamp(once, z) - dt.timedelta(days=1)
    b = dt.datetime.fromtimestamp(simdi, z) + dt.timedelta(days=8)
    sonuc = []
    for x in acilim(a, b):          # gizlenen takvimlerin uyarıları gelmez (macOS gibi)
        e = gorunum(*x)
        if e["iptal"]:
            continue
        for al in x[2].walk("VALARM"):
            t = al.get("trigger")
            if t is None:
                continue
            if isinstance(t.dt, dt.timedelta):
                an = (e["bit"] if str(t.params.get("RELATED", "START")).upper() == "END" else e["bas"]) / 1000 + t.dt.total_seconds()
            else:
                an = depo.ms(t.dt) / 1000
            if not (once < an <= simdi):
                continue
            sonuc.append({"anahtar": f"takvim|{e['kimlik']}|{int(an)}", "tur": "takvim", "an": an, "baslik": e["baslik"],
                          "govde": uyari_govde(e["bas"], e["bit"], e["tumGun"], e["konum"], an), "liste": e["takvim"],
                          "dosya": e["dosya"], "bas": e["bas"], "bit": e["bit"], "tumGun": e["tumGun"], "konum": e["konum"]})
    return sonuc


def uyari_govde(bas_ms, bit_ms, tum, konum, an):
    """Uyarı metni: "10 dakika sonra · 14:00 – 15:00 · Konum" (erteleme sonrası yeniden hesaplanır)."""
    bas = depo.andan(bas_ms)
    zaman = "Tüm gün" if tum else f"{bas.hour:02d}:{bas.minute:02d} – {depo.andan(bit_ms).strftime('%H:%M')}"
    kalan = int(round((bas_ms / 1000 - an) / 60))
    if not tum and kalan > 0:
        once_yazi = (f"{kalan} dakika sonra" if kalan < 60 else
                     f"{kalan // 60} saat sonra" if kalan < 1440 and kalan % 60 == 0 else
                     f"{kalan // 1440} gün sonra" if kalan % 1440 == 0 else f"{kalan // 60} sa {kalan % 60} dk sonra")
        zaman = once_yazi + " · " + zaman
    elif not tum and kalan <= 0 and bit_ms / 1000 > an:
        zaman = "Şimdi · " + zaman
    elif not tum:
        zaman = "Bitti · " + zaman
    return zaman + (" · " + konum if konum else "")


# ── Kapsamlı değişiklik: yalnız bu tekrar (RECURRENCE-ID istisnası) / bundan sonrakiler (seriyi böl) / bütün seri ──
def _ayni_bicim(ana_bas, an):
    """Bir anı (aware datetime) ana DTSTART'ın biçimine çevirir: tarih, yüzen (dilimsiz) ya da aynı dilimde."""
    if _tarih_mi(ana_bas):
        return an.date()
    if ana_bas.tzinfo is None:
        return an.astimezone(depo.yerel_dilim()).replace(tzinfo=None)
    return an.astimezone(ana_bas.tzinfo)


def istisna(cal, ana, ozgun_ms):
    """Tekrarın RECURRENCE-ID'li kopyasını (varsa var olanı) döner; ana bileşenden türetilir."""
    for x in cal.subcomponents:
        if x.name == "VEVENT" and x.get("recurrence-id") is not None and depo.ms(x.get("recurrence-id").dt) == int(ozgun_ms):
            return x
    ana_bas = ana.get("dtstart").dt
    rid = _ayni_bicim(ana_bas, depo.andan(ozgun_ms))
    o = icalendar.Event()
    for k, deger in ana.property_items(recursive=False):
        if k in ("BEGIN", "END", "RRULE", "RDATE", "EXDATE", "DTSTART", "DTEND", "DURATION", "RECURRENCE-ID", "SEQUENCE"):
            continue
        o.add(k, deger)
    for alt in ana.subcomponents:
        o.add_component(alt)
    sure = None
    if ana.get("dtend") is not None:
        sure = ana.get("dtend").dt - ana_bas
    elif ana.get("duration") is not None:
        sure = ana.get("duration").dt
    o.add("recurrence-id", rid)
    o.add("dtstart", rid)
    if sure is not None:
        o.add("dtend", rid + sure)
    o.add("sequence", int(ana.get("sequence") or 0))
    cal.add_component(o)
    return o


def seriyi_bol(cal, ana, ozgun_ms):
    """Seriyi ozgun_ms tekrarından ikiye böler. Eski seri bir önceki tekrarda biter; yeni seri (yeni UID,
    yeni Calendar) o tekrardan başlar. Bölünecek yer serinin ilk tekrarıysa None (bütün seri değişir)."""
    from dateutil.rrule import rrulestr
    ana_bas = ana.get("dtstart").dt
    if int(ozgun_ms) <= depo.ms(ana_bas):
        return None
    ozgun = depo.andan(ozgun_ms)
    kural = ana.get("rrule")
    kural_ical = kural.to_ical().decode() if kural is not None else ""
    yeni_kural = dict(kural) if kural is not None else None
    if kural is not None:
        bas_dt = dt.datetime(ana_bas.year, ana_bas.month, ana_bas.day) if _tarih_mi(ana_bas) else ana_bas
        sinir = _ayni_bicim(ana_bas, ozgun)
        sinir_dt = dt.datetime(sinir.year, sinir.month, sinir.day) if _tarih_mi(sinir) else sinir
        if kural.get("COUNT"):
            r = rrulestr(kural_ical, dtstart=bas_dt)
            onceki = len([x for x in r if x < sinir_dt])
            kalan = int(kural["COUNT"][0]) - onceki
            ana["rrule"]["COUNT"] = [max(1, onceki)]
            yeni_kural["COUNT"] = [max(1, kalan)]
        else:
            ana["rrule"].pop("COUNT", None)
            if _tarih_mi(ana_bas):
                ana["rrule"]["UNTIL"] = [sinir - dt.timedelta(days=1)]
            elif ana_bas.tzinfo is None:
                ana["rrule"]["UNTIL"] = [sinir - dt.timedelta(seconds=1)]
            else:
                ana["rrule"]["UNTIL"] = [(ozgun - dt.timedelta(seconds=1)).astimezone(dt.timezone.utc)]
    # Bölünme noktasından sonraki istisnalar ve hariç tutulan tarihler eski seriden çıkar (yeni seride zaman kayar)
    cal.subcomponents = [x for x in cal.subcomponents if not (
        x.name == "VEVENT" and x.get("recurrence-id") is not None and depo.ms(x.get("recurrence-id").dt) >= int(ozgun_ms))]
    yeni = depo.yeni_takvim_nesnesi()
    for x in cal.subcomponents:
        if x.name == "VTIMEZONE":
            yeni.add_component(x)
    n = icalendar.Event()
    for k, deger in ana.property_items(recursive=False):
        if k in ("BEGIN", "END", "UID", "RRULE", "EXDATE", "RDATE", "SEQUENCE", "CREATED"):
            continue
        n.add(k, deger)
    for alt in ana.subcomponents:
        n.add_component(alt)
    n.add("uid", uuid.uuid4().hex.upper() + "@angoraos")
    n.add("created", dt.datetime.now(dt.timezone.utc).replace(microsecond=0))
    n.add("sequence", 0)
    if yeni_kural is not None:
        n.add("rrule", yeni_kural)
    sure = (ana.get("dtend").dt - ana_bas) if ana.get("dtend") is not None else None
    for alan in ("dtstart", "dtend", "duration"):
        n.pop(alan, None)
    yb = _ayni_bicim(ana_bas, ozgun)
    n.add("dtstart", yb)
    if sure is not None:
        n.add("dtend", yb + sure)
    elif ana.get("duration") is not None:
        n.add("duration", ana.get("duration").dt)
    yeni.add_component(n)
    return yeni, n


def _istisnalari_kaydir(cal, ana, fark_ms):
    """Bütün seri kayınca istisnaların RECURRENCE-ID'leri ve hariç tutulan tarihler de aynı kadar kayar
    (yoksa eşleşmez: taşınmış/silinmiş tekrarlar yeniden belirir)."""
    if not fark_ms:
        return
    fark = dt.timedelta(milliseconds=fark_ms)
    for x in cal.subcomponents:
        if x.name == "VEVENT" and x is not ana and x.get("recurrence-id") is not None:
            rid = x.get("recurrence-id").dt
            x.pop("recurrence-id", None)
            x.add("recurrence-id", rid + fark if not _tarih_mi(rid) else rid + dt.timedelta(days=round(fark_ms / 86400000)))
    ex = ana.get("exdate")
    if ex is None:
        return
    tarihler = []
    for e in (ex if isinstance(ex, list) else [ex]):
        for t in e.dts:
            tarihler.append(t.dt + fark if not _tarih_mi(t.dt) else t.dt + dt.timedelta(days=round(fark_ms / 86400000)))
    ana.pop("exdate", None)
    for t in tarihler:
        ana.add("exdate", t)


def zaman_ayarla(cal, b, bas, bit, tum):
    for alan in ("dtstart", "dtend", "duration"):
        b.pop(alan, None)
    if tum:
        gb = depo.andan(bas).date()
        gs = depo.andan(bit).date()
        if gs <= gb:
            gs = gb + dt.timedelta(days=1)
        b.add("dtstart", gb)
        b.add("dtend", gs)
    else:
        b.add("dtstart", depo.andan(bas).replace(microsecond=0))
        b.add("dtend", depo.andan(bit).replace(microsecond=0))
        _dilim_ekle(cal, depo.yerel_dilim())


def damga(b, yeni=False):
    simdi = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
    for alan in ("dtstamp", "last-modified"):
        b.pop(alan, None)
        b.add(alan, simdi)
    sira = int(b.get("sequence") or 0)
    b.pop("sequence", None)
    b.add("sequence", sira + (0 if yeni else 1))


class DepoArka(QObject):
    """Takvim ve Hatırlatıcılar'ın ortak tabanı: hesap/dosya izleme, düzenli eşitleme, sürüm sayacı."""
    degisti = Signal()
    durumDegisti = Signal()
    BILESEN = "VEVENT"
    HIZMET = "takvim"

    def __init__(self):
        super().__init__()
        self._surum = 0
        self._esitleniyor = False
        self._hatalar = []
        self._son_esitleme = 0
        self._hesap_var = bool(pim_hesap.hizmet_hesaplari(self.HIZMET))
        os.makedirs(depo.KOK, exist_ok=True)
        self._izleyici = QFileSystemWatcher(self)
        # PySide6 6.8: QTimer(…, interval=…) "not a Qt property" hatası veriyor → ayrı ayarla
        self._gecikme = QTimer(self)
        self._gecikme.setSingleShot(True)
        self._gecikme.setInterval(350)
        self._gecikme.timeout.connect(self._disaridan)
        self._izleyici.directoryChanged.connect(lambda _y: self._gecikme.start())
        self._izleyici.fileChanged.connect(lambda _y: self._gecikme.start())
        self._izle()
        self._zaman = QTimer(self)
        self._zaman.setInterval(ESITLEME_ARALIGI)
        self._zaman.timeout.connect(self.esitle)
        self._zaman.start()
        QTimer.singleShot(400, self.esitle)

    def _izle(self):
        for y in (depo.KOK, os.path.dirname(pim_hesap.DOSYA)):
            if os.path.isdir(y) and y not in self._izleyici.directories():
                self._izleyici.addPath(y)
        for y in (depo.META, pim_hesap.DOSYA):
            if os.path.exists(y) and y not in self._izleyici.files():
                self._izleyici.addPath(y)

    def _disaridan(self):
        self._izle()
        var = bool(pim_hesap.hizmet_hesaplari(self.HIZMET))
        hesaplar = sorted((h["kimlik"], tuple(sorted((h.get("hizmetler") or {}).items()))) for h in pim_hesap.oku())
        if var != self._hesap_var or hesaplar != getattr(self, "_hesap_izi", hesaplar):
            self._hesap_var = var
            QTimer.singleShot(0, self.esitle)       # hesap eklendi/kaldırıldı ya da hizmet açıldı/kapandı
        self._hesap_izi = hesaplar
        self._tazele()

    def _tazele(self):
        self._surum += 1
        self.degisti.emit()
        self.durumDegisti.emit()

    surum = Property(int, lambda s: s._surum, notify=degisti)
    esitleniyor = Property(bool, lambda s: s._esitleniyor, notify=durumDegisti)
    hesapVar = Property(bool, lambda s: s._hesap_var, notify=durumDegisti)
    hatalar = Property("QStringList", lambda s: s._hatalar, notify=durumDegisti)
    sonEsitleme = Property(float, lambda s: s._son_esitleme * 1000.0, notify=durumDegisti)

    @Slot()
    def esitle(self):
        if self._esitleniyor:
            return
        self._hesap_izi = sorted((h["kimlik"], tuple(sorted((h.get("hizmetler") or {}).items()))) for h in pim_hesap.oku())
        self._hesap_var = bool(pim_hesap.hizmet_hesaplari(self.HIZMET))
        self._esitleniyor = True
        self.durumDegisti.emit()

        def bitti(r):
            self._esitleniyor = False
            r = r or {"hata": ["Eşitleme tamamlanamadı."], "degisti": False}
            self._hatalar = r["hata"]
            self._son_esitleme = depo.simdi()
            self._izle()
            self._tazele()
        arka(depo.esitle, bitti)

    @Slot()
    def hesapEkle(self):
        from .servis import baslat_arka
        baslat_arka(["angora-ayarlar", "hesaplar"])

    # ── Takvimler / listeler ───────────────────────────────────
    def _takvim_gorunum(self, v):
        return {"kimlik": v["kimlik"], "ad": v.get("ad", ""), "renk": v.get("renk", "#0A84FF"), "hesap": v.get("hesap", ""),
                "hesapAd": v.get("hesapAd") or "Bu Bilgisayarda", "gorunur": v.get("gorunur", True),
                "saltOkunur": bool(v.get("salt_okunur")), "yerel": not v.get("hesap")}

    @Property("QVariantList", notify=degisti)
    def takvimler(self):
        return [self._takvim_gorunum(v) for v in depo.takvimler(self.BILESEN)]

    @Slot(str, bool)
    def gorunurAyarla(self, kimlik, acik):
        depo.takvim_ayarla(kimlik, gorunur=acik)
        self._tazele()

    @Slot(str, str, result=str)
    def takvimEkle(self, ad, renk):
        ad = " ".join((ad or "").split())[:60]
        if not ad:
            return ""
        k = depo.yerel_ekle(ad, self.BILESEN, renk or None)
        self._tazele()
        return k

    @Slot(str, str)
    def takvimAdlandir(self, kimlik, ad):
        ad = " ".join((ad or "").split())[:60]
        if ad:
            depo.takvim_ayarla(kimlik, ad=ad)
            self._tazele()

    @Slot(str, str)
    def takvimRenk(self, kimlik, renk):
        depo.takvim_ayarla(kimlik, renk=renk)
        self._tazele()

    @Slot(str)
    def takvimSil(self, kimlik):
        depo.takvim_sil(kimlik)
        self._tazele()

    renkler = Property("QStringList", lambda s: depo.RENKLER, constant=True)

    def _yazilabilir(self):
        l = [v for v in depo.takvimler(self.BILESEN) if not v.get("salt_okunur")]
        return l

    @Slot(result=str)
    def varsayilanTakvim(self):
        from .araclar import ayar_oku
        a = ayar_oku().get("varsayilan_" + self.HIZMET, "")
        l = self._yazilabilir()
        if any(v["kimlik"] == a for v in l):
            return a
        return l[0]["kimlik"] if l else ""


class TakvimArka(DepoArka):
    BILESEN = "VEVENT"
    HIZMET = "takvim"

    def __init__(self):
        super().__init__()
        if not depo.takvimler("VEVENT"):          # hesap eklemeden de kullanılabilsin: boş "Takvim"
            depo.yerel_ekle("Takvim", "VEVENT", "#0A84FF")
        self._son_uyari_denetimi = depo.simdi()
        self._uyari = QTimer(self)
        self._uyari.setInterval(20000)
        self._uyari.timeout.connect(self._uyarilari_denetle)
        self._uyari.start()

    # ── Okuma ──────────────────────────────────────────────────
    def _acilim(self, bas, bit, takvim_filtre=None):
        return acilim(bas, bit, takvim_filtre)

    def _gorunum(self, v, dosya, o, tekrarli):
        return gorunum(v, dosya, o, tekrarli)

    @Slot(float, float, result="QVariantList")
    def etkinlikler(self, bas_ms, bit_ms):
        bas, bit = depo.andan(bas_ms), depo.andan(bit_ms)
        l = [self._gorunum(*x) for x in self._acilim(bas, bit)]
        l.sort(key=lambda e: (not e["tumGun"], e["bas"], -(e["bit"] - e["bas"]), e["baslik"].lower()))
        return l

    @Slot(int, result="QVariantMap")
    def yilYogunlugu(self, yil):
        """{"AA-GG": etkinlik sayısı} — Yıl görünümündeki noktalar için."""
        z = depo.yerel_dilim()
        bas = dt.datetime(yil, 1, 1, tzinfo=z)
        bit = dt.datetime(yil + 1, 1, 1, tzinfo=z)
        sayac = {}
        for x in self._acilim(bas, bit):
            e = self._gorunum(*x)
            g = depo.andan(e["bas"])
            son = depo.andan(max(e["bas"], e["bit"] - 1))
            while g.date() <= son.date() and g.year == yil:
                anahtar = f"{g.month:02d}-{g.day:02d}"
                sayac[anahtar] = sayac.get(anahtar, 0) + 1
                g = g + dt.timedelta(days=1)
        return sayac

    @Slot(str, result="QVariantList")
    def ara(self, sorgu):
        """Bütün takvimlerde başlık/konum/not araması; önümüzdeki ve geçen bir yılın tekrarlarıyla."""
        q = (sorgu or "").strip().lower()
        if len(q) < 2:
            return []
        simdi = dt.datetime.now(depo.yerel_dilim())
        l = []
        for x in self._acilim(simdi - dt.timedelta(days=365), simdi + dt.timedelta(days=365)):
            o = x[2]
            metin = " ".join(str(o.get(a) or "") for a in ("summary", "location", "description")).lower()
            if q in metin:
                l.append(self._gorunum(*x))
        l.sort(key=lambda e: (e["bas"] < simdi.timestamp() * 1000, abs(e["bas"] - simdi.timestamp() * 1000)))
        return l[:80]

    @Slot(str, str, result="QVariantMap")
    def etkinlik(self, takvim, dosya):
        """Düzenleme penceresi için serinin (ana bileşenin) bilgileri."""
        cal = depo.oku_nesne(os.path.join(depo.dizin(takvim), dosya))
        b = _ana_bilesen(cal, "VEVENT") if cal is not None else None
        if b is None:
            return {}
        r = b.get("rrule")
        kod = _rrule_kodu(r)
        return {"tekrar": kod, "tekrarYazi": _rrule_yazi(r) if kod == "OZEL" else TEKRARLAR.get(kod, ""),
                "uyari": _uyari_dk(b), "url": str(b.get("url") or ""), "ilkTekrar": depo.ms(b.get("dtstart").dt) if b.get("dtstart") is not None else 0}

    # ── Yazma ──────────────────────────────────────────────────
    @Slot("QVariantMap", result=str)
    def kaydet(self, d):
        """d: takvim, dosya ("" yeni), eskiTakvim, baslik, konum, not, tumGun, bas, bit, ozgunBas, tekrar, uyari, kapsam.
        kapsam (tekrarlanan etkinlikte): "bu" → yalnız bu tekrar (RECURRENCE-ID istisnası); "gelecek" → bu ve sonraki
        tekrarlar (seri bölünür); "seri"/boş → bütün seri (bu tekrardaki kayma seriye uygulanır)."""
        takvim = d.get("takvim") or self.varsayilanTakvim() or depo.varsayilan_yerel("VEVENT", "Takvim")
        v = depo.takvim(takvim)
        if not v:
            return "Takvim bulunamadı."
        if v.get("salt_okunur"):
            return "Bu takvim salt okunur; etkinlik eklenemez ya da değiştirilemez."
        dosya = d.get("dosya") or ""
        eski = d.get("eskiTakvim") or takvim
        cal = depo.oku_nesne(os.path.join(depo.dizin(eski), dosya)) if dosya else None
        if cal is None:
            cal, dosya = depo.yeni_takvim_nesnesi(), ""
        b = _ana_bilesen(cal, "VEVENT")
        yeni = b is None
        if yeni:
            b = icalendar.Event()
            b.add("uid", uuid.uuid4().hex.upper() + "@angoraos")
            b.add("created", dt.datetime.now(dt.timezone.utc))
            cal.add_component(b)
        tum = bool(d.get("tumGun"))
        bas, bit = float(d.get("bas") or 0), float(d.get("bit") or 0)
        if bit < bas:
            return "Bitiş, başlangıçtan önce olamaz."
        tekrarli = not yeni and (b.get("rrule") is not None or b.get("rdate") is not None)
        kapsam = d.get("kapsam") or "seri"
        ozgun = float(d.get("ozgunBas") or 0)
        if tekrarli and ozgun and kapsam == "bu" and eski != takvim:
            return "Tekrarlanan bir etkinliğin yalnız bir tarihi başka takvime taşınamaz."
        if tekrarli and ozgun and kapsam == "bu":
            o = istisna(cal, b, ozgun)
            zaman_ayarla(cal, o, bas, bit, tum)
            self._alanlar(o, d)
            damga(o)
            depo.kaydet(eski, cal, dosya)
            return self._kaydedildi(eski)
        if tekrarli and ozgun and kapsam == "gelecek":
            bol = seriyi_bol(cal, b, ozgun)
            if bol is not None:
                yeni_cal, n = bol
                damga(b)
                zaman_ayarla(yeni_cal, n, bas, bit, tum)
                self._alanlar(n, d)
                self._tekrar(yeni_cal, n, d.get("tekrar", ""))
                damga(n, True)
                depo.kaydet(eski, cal, dosya)
                depo.kaydet(takvim, yeni_cal)
                if eski != takvim:
                    self._kaydedildi(eski)
                return self._kaydedildi(takvim)
            # bölünecek yer ilk tekrar: bütün seri değişir
        # Seri kaydırma: bir tekrar taşındıysa ana başlangıcı aynı kadar kaydır
        eski_bas = b.get("dtstart").dt if not yeni and b.get("dtstart") is not None else None
        if tekrarli and ozgun:
            ana_bas = depo.ms(eski_bas)
            sure = bit - bas
            bas = ana_bas + (bas - ozgun)
            bit = bas + sure
        zaman_ayarla(cal, b, bas, bit, tum)
        if tekrarli and eski_bas is not None and _tarih_mi(eski_bas) == tum:
            _istisnalari_kaydir(cal, b, depo.ms(b.get("dtstart").dt) - depo.ms(eski_bas))
        self._alanlar(b, d)
        self._tekrar(cal, b, d.get("tekrar", ""))
        damga(b, yeni)
        if dosya and eski != takvim:
            depo.sil(eski, dosya)
            dosya = ""
            self._kaydedildi(eski)
        depo.kaydet(takvim, cal, dosya or None)
        return self._kaydedildi(takvim)

    def _alanlar(self, b, d):
        for alan, anahtar in (("summary", "baslik"), ("location", "konum"), ("description", "not")):
            if anahtar not in d:
                continue
            b.pop(alan, None)
            deger = str(d.get(anahtar) or "").strip()
            if deger:
                b.add(alan, deger)
        if not str(b.get("summary") or ""):
            b.add("summary", "Yeni Etkinlik")
        if "uyari" in d:
            uyari = int(d.get("uyari", -1))
            if uyari != _uyari_dk(b):
                b.subcomponents = [x for x in b.subcomponents if x.name != "VALARM"]
                if uyari >= 0:
                    a = icalendar.Alarm()
                    a.add("action", "DISPLAY")
                    a.add("description", str(b.get("summary")))
                    a.add("trigger", dt.timedelta(minutes=-uyari))
                    b.add_component(a)

    @staticmethod
    def _tekrar(cal, b, tekrar):
        if tekrar == "OZEL":
            return
        b.pop("rrule", None)
        if tekrar:
            b.add("rrule", {"freq": "weekly", "interval": 2} if tekrar == "BIWEEKLY" else {"freq": tekrar.lower()})
        else:
            b.pop("exdate", None)
            b.pop("rdate", None)
            cal.subcomponents = [x for x in cal.subcomponents if not (x.name == "VEVENT" and x.get("recurrence-id") is not None)]

    def _kaydedildi(self, takvim):
        self._tazele()
        if (depo.takvim(takvim) or {}).get("hesap"):
            QTimer.singleShot(800, self.esitle)
        return ""

    @Slot(str, str, float, float, float, bool, str, result=str)
    def zamanDegistir(self, takvim, dosya, ozgun_bas, bas, bit, tum_gun, kapsam):
        """Sürükle-bırak: yalnız zamanı değiştirir (başlık, not, uyarı, tekrar kuralı korunur)."""
        cal = depo.oku_nesne(os.path.join(depo.dizin(takvim), dosya))
        b = _ana_bilesen(cal, "VEVENT") if cal is not None else None
        if b is None:
            return "Etkinlik bulunamadı."
        tekrar = _rrule_kodu(b.get("rrule"))
        return self.kaydet({"takvim": takvim, "eskiTakvim": takvim, "dosya": dosya, "tumGun": tum_gun, "bas": bas, "bit": bit,
                            "ozgunBas": ozgun_bas, "kapsam": kapsam, "tekrar": tekrar})

    @Slot(str, str, bool, float, result=str)
    def sil(self, takvim, dosya, yalniz_bu, ozgun_bas):
        v = depo.takvim(takvim) or {}
        if v.get("salt_okunur"):
            return "Bu takvim salt okunur."
        yol = os.path.join(depo.dizin(takvim), dosya)
        cal = depo.oku_nesne(yol)
        if cal is None:
            return ""
        b = _ana_bilesen(cal, "VEVENT")
        if yalniz_bu and b is not None and b.get("rrule") is not None:
            an = depo.andan(ozgun_bas)
            ilk = b.get("dtstart").dt
            if _tarih_mi(ilk):
                b.add("exdate", an.date())
            elif ilk.tzinfo is None:
                b.add("exdate", an.replace(tzinfo=None))
            else:
                b.add("exdate", an.astimezone(ilk.tzinfo))
            cal.subcomponents = [x for x in cal.subcomponents if not (
                x.name == "VEVENT" and x.get("recurrence-id") is not None and depo.ms(x.get("recurrence-id").dt) == int(ozgun_bas))]
            depo.kaydet(takvim, cal, dosya)
        else:
            depo.sil(takvim, dosya)
        self._tazele()
        if v.get("hesap"):
            QTimer.singleShot(800, self.esitle)
        return ""

    # ── İçe / dışa aktarma ─────────────────────────────────────
    @staticmethod
    def _yol(y):
        if y.startswith("file://"):
            from urllib.parse import unquote, urlsplit
            y = unquote(urlsplit(y).path)
        return y

    @Slot(str, result="QVariantMap")
    def iceAktarOnizle(self, yol):
        yol = self._yol(yol)
        try:
            with open(yol, "rb") as f:
                parcalar = depo.ics_bol(f.read())
        except (OSError, ValueError) as e:
            return {"hata": "Dosya okunamadı: bu bir takvim dosyası değil ya da bozuk." if isinstance(e, ValueError) else "Dosya açılamadı."}
        olaylar = [p for p in parcalar if p[1] == "VEVENT"]
        ilk = ""
        for _uid, _tur, c in olaylar[:1]:
            ilk = str(_ana_bilesen(c, "VEVENT").get("summary") or "")
        return {"hata": "" if olaylar else "Dosyada etkinlik yok.", "sayi": len(olaylar), "ilk": ilk,
                "ad": os.path.basename(yol), "yol": yol}

    @Slot(str, str, result=str)
    def iceAktar(self, yol, takvim):
        yol = self._yol(yol)
        v = depo.takvim(takvim)
        if not v or v.get("salt_okunur"):
            return "Bu takvime eklenemez."
        try:
            with open(yol, "rb") as f:
                parcalar = depo.ics_bol(f.read())
        except (OSError, ValueError):
            return "Dosya okunamadı."
        n = 0
        for _uid, tur, c in parcalar:
            if tur == "VEVENT":
                depo.kaydet(takvim, c)
                n += 1
        self._tazele()
        if v.get("hesap"):
            QTimer.singleShot(500, self.esitle)
        return ""

    @Slot(str, str, result=str)
    def disaAktar(self, takvim, yol):
        yol = self._yol(yol)
        c = depo.yeni_takvim_nesnesi()
        v = depo.takvim(takvim) or {}
        c.add("x-wr-calname", v.get("ad", "Takvim"))
        dilimler = set()
        for _dosya, cal in depo.nesneler(takvim):
            for b in cal.subcomponents:
                if b.name == "VTIMEZONE":
                    if str(b.get("tzid")) in dilimler:
                        continue
                    dilimler.add(str(b.get("tzid")))
                c.add_component(b)
        try:
            with open(yol, "wb") as f:
                f.write(c.to_ical())
        except OSError:
            return "Dosya yazılamadı."
        return ""

    # ── Uyarılar ───────────────────────────────────────────────
    def _uyarilari_denetle(self):
        # Bildirimi angora-hatirlat gösterir (uygulama kapalıyken de systemd zamanlayıcısıyla çalışır); ortak kayıt
        # (caldav_depo.HATIRLAT) sayesinde aynı uyarı iki kez gelmez.
        simdi = depo.simdi()
        once = self._son_uyari_denetimi
        self._son_uyari_denetimi = simdi
        if simdi - once > 3600:         # uykudan dönüş: eski uyarıları yağdırma
            once = simdi - 60
        try:
            if depo.hatirlat_gerekli([u["anahtar"] for u in uyarilar(once, simdi)]):
                depo.hatirlat_calistir()
        except Exception as e:
            print("angora: takvim uyarıları denetlenemedi:", e)
