"""Hatırlatıcılar arka ucu (QML'de 'Hatirlatici'): CalDAV VTODO listeleri + bu bilgisayardaki listeler.

Akıllı listeler: Bugün (bugün ya da gecikmiş), Planlanmış (tarihli), Tümü, İşaretli, Tamamlanan.
Öncelik RFC 5545'teki gibi (1 yüksek, 5 orta, 9 düşük). İşaret standartta yok: X-ANGORA-FLAGGED ile tutulur,
öteki istemciler dokunmadan korur. Tekrarlayan anımsatıcı tamamlanınca bir sonraki tarihe geçer (RRULE)."""
import datetime as dt
import os
import uuid

import icalendar
from PySide6.QtCore import Slot, Property, QTimer, Signal

from . import caldav_depo as depo
from .takvim_arka import DepoArka, _ana_bilesen, _tarih_mi, _rrule_kodu, TEKRARLAR

AKILLI = ["bugun", "planli", "tumu", "isaretli", "tamamlanan"]


def _oncelik(p):
    p = int(p or 0)
    return 0 if p == 0 else 3 if p <= 4 else 2 if p == 5 else 1


def _ical_oncelik(o):
    return {0: 0, 1: 9, 2: 5, 3: 1}.get(int(o), 0)


def gorunum(v, dosya, b):
    due = b.get("due")
    tarih = due.dt if due is not None else None
    if tarih is None and b.get("dtstart") is not None and b.get("rrule") is not None:
        tarih = b.get("dtstart").dt
    tamam = str(b.get("status") or "").upper() == "COMPLETED" or b.get("completed") is not None
    bitis = b.get("completed")
    z = depo.yerel_dilim()
    bugun = dt.datetime.now(z).date()
    gun = (tarih if _tarih_mi(tarih) else (tarih.astimezone(z).date() if tarih.tzinfo else tarih.date())) if tarih else None
    gecikmis = False
    if tarih and not tamam:
        gecikmis = gun < bugun if _tarih_mi(tarih) else depo.ms(tarih) < dt.datetime.now(z).timestamp() * 1000
    olus = b.get("created") or b.get("dtstamp")
    return {"kimlik": f"{v['kimlik']}|{dosya}", "liste": v["kimlik"], "dosya": dosya, "listeAd": v.get("ad", ""),
            "renk": v.get("renk", "#0A84FF"), "baslik": str(b.get("summary") or ""), "not": str(b.get("description") or ""),
            "tamam": tamam, "tamamlanma": depo.ms(bitis.dt) if bitis is not None else 0,
            "tarih": depo.ms(tarih) if tarih else 0, "saatVar": bool(tarih) and not _tarih_mi(tarih),
            "bugun": bool(gun) and gun <= bugun and not tamam, "gecikmis": gecikmis,
            "oncelik": _oncelik(b.get("priority")), "bayrak": str(b.get("x-angora-flagged") or "") == "1",
            "tekrar": _rrule_kodu(b.get("rrule")), "olusturma": depo.ms(olus.dt) if olus is not None else 0,
            "saltOkunur": bool(v.get("salt_okunur")), "url": str(b.get("url") or "")}


def tum():
    sonuc = []
    for v in depo.takvimler("VTODO"):
        for dosya, cal in depo.nesneler(v["kimlik"]):
            b = _ana_bilesen(cal, "VTODO")
            if b is not None:
                sonuc.append(gorunum(v, dosya, b))
    return sonuc


def uyarilar(once, simdi):
    """Zamanı (once, simdi] aralığına düşen açık anımsatıcılar: saatli bitiş tarihi (DUE) ve VALARM uyarıları."""
    sonuc = []
    for v in depo.takvimler("VTODO"):
        for dosya, cal in depo.nesneler(v["kimlik"]):
            b = _ana_bilesen(cal, "VTODO")
            if b is None:
                continue
            m = gorunum(v, dosya, b)
            if m["tamam"]:
                continue
            anlar = set()
            if m["saatVar"] and m["tarih"]:
                anlar.add(m["tarih"] / 1000)
            for al in b.walk("VALARM"):
                t = al.get("trigger")
                if t is None:
                    continue
                if isinstance(t.dt, dt.timedelta):
                    ref = b.get("dtstart") if str(t.params.get("RELATED", "")).upper() != "END" and b.get("dtstart") is not None else b.get("due")
                    if ref is None:
                        continue
                    anlar.add(depo.ms(ref.dt) / 1000 + t.dt.total_seconds())
                else:
                    anlar.add(depo.ms(t.dt) / 1000)
            for an in sorted(anlar):
                if once < an <= simdi:
                    ilk_not = m["not"].splitlines()[0] if m["not"].strip() else ""
                    sonuc.append({"anahtar": f"hatirlatici|{m['kimlik']}|{int(an)}", "tur": "hatirlatici", "an": an,
                                  "baslik": m["baslik"] or "Anımsatıcı",
                                  "govde": m["listeAd"] + (" · " + ilk_not if ilk_not else ""),
                                  "liste": m["liste"], "dosya": dosya})
    return sonuc


def damga(b, yeni=False):
    simdi = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
    for alan in ("dtstamp", "last-modified"):
        b.pop(alan, None)
        b.add(alan, simdi)
    sira = int(b.get("sequence") or 0)
    b.pop("sequence", None)
    b.add("sequence", sira if yeni else sira + 1)


def tamamla_nesne(liste, dosya, tamam=True):
    """Anımsatıcıyı tamamlar (ya da yeniden açar) ve kaydeder; tekrarlayan anımsatıcı bir sonraki tarihe geçer.
    Qt'siz: Hatırlatıcılar uygulaması da bildirimdeki "Tamamlandı" (angora-hatirlat) da bunu kullanır."""
    cal = depo.oku_nesne(os.path.join(depo.dizin(liste), dosya))
    b = _ana_bilesen(cal, "VTODO") if cal is not None else None
    if b is None or (depo.takvim(liste) or {}).get("salt_okunur"):
        return False
    for alan in ("status", "completed", "percent-complete"):
        b.pop(alan, None)
    if tamam and b.get("rrule") is not None and (b.get("due") is not None or b.get("dtstart") is not None):
        # Tekrarlayan: bir sonraki tarihe geç, açık kalsın
        from dateutil.rrule import rrulestr
        alan = "due" if b.get("due") is not None else "dtstart"
        ilk = b.get(alan).dt
        kural = rrulestr(b.get("rrule").to_ical().decode(), dtstart=ilk if not _tarih_mi(ilk) else dt.datetime(ilk.year, ilk.month, ilk.day))
        simdi = dt.datetime.now(ilk.tzinfo) if not _tarih_mi(ilk) and ilk.tzinfo else dt.datetime.now()
        sonraki = kural.after(max(simdi, ilk if not _tarih_mi(ilk) else dt.datetime(ilk.year, ilk.month, ilk.day)))
        if sonraki is not None:
            b.pop(alan, None)
            b.add(alan, sonraki.date() if _tarih_mi(ilk) else sonraki)
            b.add("status", "NEEDS-ACTION")
            damga(b)
            depo.kaydet(liste, cal, dosya)
            return True
    if tamam:
        b.add("status", "COMPLETED")
        b.add("completed", dt.datetime.now(dt.timezone.utc).replace(microsecond=0))
        b.add("percent-complete", 100)
    else:
        b.add("status", "NEEDS-ACTION")
    damga(b)
    depo.kaydet(liste, cal, dosya)
    return True


class HatirlaticiArka(DepoArka):
    BILESEN = "VTODO"
    HIZMET = "hatirlatici"
    # PySide6: alt sınıfta üst sınıfın sinyaline bağlı Property QML'de çöküyor; kendi sinyali
    sayilarDegisti = Signal()

    def __init__(self):
        super().__init__()
        self.degisti.connect(self.sayilarDegisti)
        # Dock rozeti (bugün + geciken) değişiklikten hemen sonra; uygulama kapalıyken angora-hatirlat tazeler
        self._rozet_zaman = QTimer(self)
        self._rozet_zaman.setSingleShot(True)
        self._rozet_zaman.setInterval(400)
        self._rozet_zaman.timeout.connect(self._rozet_yayinla)
        self.degisti.connect(self._rozet_zaman.start)
        QTimer.singleShot(1500, self._rozet_yayinla)
        if not depo.takvimler("VTODO"):
            depo.yerel_ekle("Anımsatıcılar", "VTODO", "#0A84FF")
        self._son_denetim = depo.simdi() - 60
        self._uyari = QTimer(self)  # interval= anahtarı PySide6 6.8'de hata veriyor
        self._uyari.setInterval(20000)
        self._uyari.timeout.connect(self._vakti_gelenler)
        self._uyari.start()
        QTimer.singleShot(3000, self._vakti_gelenler)

    def _rozet_yayinla(self):
        from . import rozet
        rozet.yayinla("angora-hatirlatici", sum(1 for m in self._tum() if m["bugun"]), kalici=True)

    # ── Okuma ──────────────────────────────────────────────────
    def _tum(self):
        return tum()

    def _gorunum(self, v, dosya, b):
        return gorunum(v, dosya, b)

    @staticmethod
    def _sirala(l, tamamlanan=False):
        if tamamlanan:
            return sorted(l, key=lambda m: -m["tamamlanma"])
        return sorted(l, key=lambda m: (m["tamam"], m["tarih"] == 0, m["tarih"] or 0, -m["oncelik"], m["olusturma"]))

    @Slot(str, bool, result="QVariantList")
    def maddeler(self, liste, tamamlananlar):
        l = self._tum()
        if liste == "bugun":
            l = [m for m in l if m["bugun"]]
        elif liste == "planli":
            l = [m for m in l if m["tarih"] and (tamamlananlar or not m["tamam"])]
        elif liste == "tumu":
            l = [m for m in l if tamamlananlar or not m["tamam"]]
        elif liste == "isaretli":
            l = [m for m in l if m["bayrak"] and (tamamlananlar or not m["tamam"])]
        elif liste == "tamamlanan":
            return self._sirala([m for m in l if m["tamam"]], True)
        else:
            l = [m for m in l if m["liste"] == liste and (tamamlananlar or not m["tamam"])]
        return self._sirala(l)

    @Slot(str, result="QVariantList")
    def bul(self, sorgu):
        q = (sorgu or "").strip().lower()
        if not q:
            return []
        return self._sirala([m for m in self._tum() if q in (m["baslik"] + " " + m["not"]).lower()])

    @Property("QVariantMap", notify=sayilarDegisti)
    def sayilar(self):
        l = self._tum()
        acik = [m for m in l if not m["tamam"]]
        s = {"bugun": len([m for m in acik if m["bugun"]]), "planli": len([m for m in acik if m["tarih"]]),
             "tumu": len(acik), "isaretli": len([m for m in acik if m["bayrak"]]), "tamamlanan": len(l) - len(acik)}
        for m in acik:
            s[m["liste"]] = s.get(m["liste"], 0) + 1
        return s

    # ── Yazma ──────────────────────────────────────────────────
    def _ac(self, kimlik):
        liste, dosya = kimlik.split("|", 1)
        cal = depo.oku_nesne(os.path.join(depo.dizin(liste), dosya))
        return liste, dosya, cal, (_ana_bilesen(cal, "VTODO") if cal is not None else None)

    def _damga(self, b, yeni=False):
        simdi = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
        for alan in ("dtstamp", "last-modified"):
            b.pop(alan, None)
            b.add(alan, simdi)
        sira = int(b.get("sequence") or 0)
        b.pop("sequence", None)
        b.add("sequence", sira if yeni else sira + 1)

    def _yaz(self, liste, cal, dosya=None):
        v = depo.takvim(liste) or {}
        d = depo.kaydet(liste, cal, dosya)
        self._tazele()
        if v.get("hesap"):
            QTimer.singleShot(1500, self.esitle)
        return d

    @Slot(str, str, "QVariantMap", result=str)
    def ekle(self, liste, baslik, ek):
        """Akıllı listeden eklenirse varsayılan listeye; 'Bugün'den eklenen bugüne, 'İşaretli'den eklenen işaretli olur."""
        akilli = liste if liste in AKILLI else ""
        if akilli or not depo.takvim(liste):
            liste = self.varsayilanTakvim() or depo.varsayilan_yerel("VTODO", "Anımsatıcılar")
        v = depo.takvim(liste) or {}
        if v.get("salt_okunur"):
            return ""
        baslik = " ".join((baslik or "").split())
        if not baslik:
            return ""
        cal = depo.yeni_takvim_nesnesi()
        b = icalendar.Todo()
        b.add("uid", uuid.uuid4().hex.upper() + "@angoraos")
        simdi = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
        b.add("created", simdi)
        b.add("summary", baslik)
        b.add("status", "NEEDS-ACTION")
        if akilli in ("bugun", "planli"):
            b.add("due", dt.date.today())
        if akilli == "isaretli":
            b.add("x-angora-flagged", "1")
        self._damga(b, True)
        cal.add_component(b)
        return liste + "|" + self._yaz(liste, cal)

    @Slot(str, bool)
    def tamamla(self, kimlik, tamam):
        liste, dosya = kimlik.split("|", 1)
        if tamamla_nesne(liste, dosya, tamam):
            self._tazele()
            if (depo.takvim(liste) or {}).get("hesap"):
                QTimer.singleShot(1500, self.esitle)

    @Slot(str, "QVariantMap", result=str)
    def guncelle(self, kimlik, d):
        """d (isteğe bağlı alanlar): baslik, not, tarih (ms; 0 = yok), saatVar, oncelik (0-3), bayrak, tekrar, liste."""
        liste, dosya, cal, b = self._ac(kimlik)
        if b is None:
            return "Anımsatıcı bulunamadı."
        if (depo.takvim(liste) or {}).get("salt_okunur"):
            return "Bu liste salt okunur."
        if "baslik" in d:
            b.pop("summary", None)
            b.add("summary", " ".join(str(d["baslik"]).split()) or "Yeni Anımsatıcı")
        if "not" in d:
            b.pop("description", None)
            if str(d["not"]).strip():
                b.add("description", str(d["not"]).strip())
        if "tarih" in d:
            b.pop("due", None)
            if b.get("dtstart") is not None:
                b.pop("dtstart", None)
            ms = float(d["tarih"] or 0)
            if ms:
                an = depo.andan(ms)
                if d.get("saatVar"):
                    b.add("due", an.replace(second=0, microsecond=0))
                    from .takvim_arka import _dilim_ekle
                    _dilim_ekle(cal, depo.yerel_dilim())
                else:
                    b.add("due", an.date())
                b.subcomponents = [x for x in b.subcomponents if x.name != "VALARM"]
                if d.get("saatVar"):
                    a = icalendar.Alarm()
                    a.add("action", "DISPLAY")
                    a.add("description", str(b.get("summary")))
                    a.add("trigger", dt.timedelta(0))
                    b.add_component(a)
            else:
                b.pop("rrule", None)
                b.subcomponents = [x for x in b.subcomponents if x.name != "VALARM"]
        if "tekrar" in d and d["tekrar"] != "OZEL":
            b.pop("rrule", None)
            if d["tekrar"] and b.get("due") is not None:
                b.add("rrule", {"freq": "weekly", "interval": 2} if d["tekrar"] == "BIWEEKLY" else {"freq": d["tekrar"].lower()})
        if "oncelik" in d:
            b.pop("priority", None)
            p = _ical_oncelik(d["oncelik"])
            if p:
                b.add("priority", p)
        if "bayrak" in d:
            b.pop("x-angora-flagged", None)
            if d["bayrak"]:
                b.add("x-angora-flagged", "1")
        self._damga(b)
        hedef = d.get("liste") or liste
        if hedef != liste and depo.takvim(hedef) and not depo.takvim(hedef).get("salt_okunur"):
            depo.sil(liste, dosya)
            self._yaz(hedef, cal)
            self.esitle() if (depo.takvim(liste) or {}).get("hesap") else None
            return ""
        self._yaz(liste, cal, dosya)
        return ""

    @Slot(str)
    def sil(self, kimlik):
        liste, dosya = kimlik.split("|", 1)
        v = depo.takvim(liste) or {}
        if v.get("salt_okunur"):
            return
        depo.sil(liste, dosya)
        self._tazele()
        if v.get("hesap"):
            QTimer.singleShot(1500, self.esitle)

    @Slot(str)
    def tamamlananlariSil(self, liste):
        for m in self._tum():
            if m["tamam"] and (liste in ("tamamlanan", "tumu") or m["liste"] == liste) and not m["saltOkunur"]:
                depo.sil(m["liste"], m["dosya"])
        self._tazele()
        QTimer.singleShot(1500, self.esitle)

    tekrarlar = Property("QVariantList", lambda s: [{"ad": v, "deger": k} for k, v in TEKRARLAR.items()], constant=True)

    # ── Vakti gelenler ─────────────────────────────────────────
    def _vakti_gelenler(self):
        # Bildirimi angora-hatirlat gösterir (uygulama kapalıyken de systemd zamanlayıcısıyla çalışır); ortak kayıt
        # (caldav_depo.HATIRLAT) sayesinde aynı uyarı iki kez gelmez, "Tamamlandı"/"Ertele" her durumda çalışır.
        simdi = depo.simdi()
        once, self._son_denetim = self._son_denetim, simdi
        if simdi - once > 3600:
            once = simdi - 60
        try:
            if depo.hatirlat_gerekli([u["anahtar"] for u in uyarilar(once, simdi)]):
                depo.hatirlat_calistir()
        except Exception as e:
            print("angora: anımsatıcı uyarıları denetlenemedi:", e)
