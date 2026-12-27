"""Bir hesabın eşitleyicisi: tek IMAP bağlantısı, öncelikli iş sırası, yeni postayı anında duyan ikinci bağlantı (IDLE).

Kural: arayüz hep yerel depodan okur. Kullanıcının işi (okundu, taşı, sil) önce depoya, sonra `isler` tablosuna yazılır;
bağlantı gelince sunucuya sırayla uygulanır. Her klasör eşitlemesinden önce bekleyen işler boşaltılır, böylece sunucunun
eski hali yerel değişikliği geri almaz."""
import email
import email.policy
import imaplib
import json
import os
import queue
import threading
import time

from . import ileti, sunucu
from .sunucu import BAGLANTI_HATALARI, PostaHata, tamam

ILK, ONBELLEK, ONBELLEK_BOYUT = 200, 80, 400_000
BASLIKLAR = "BODY.PEEK[HEADER.FIELDS (FROM TO CC SUBJECT DATE MESSAGE-ID CONTENT-TYPE)]"


class Esitleyici:
    def __init__(self, hesap, depo, sir, bildir):
        """sir(): bağlanma sırrı. bildir(tür, veri): iş parçacığından çağrılır (durum|klasorler|liste|govde|hata)."""
        self.h, self.depo, self.sir, self.bildir = hesap, depo, sir, bildir
        self.kimlik = hesap["kimlik"]
        self.m, self.secili, self.kapali = None, None, False
        self._s, self._no, self._kilit = queue.PriorityQueue(), 0, threading.Lock()
        self._bekleyen, self._yinele = set(), 0
        self.durum = "baglaniyor"
        self._t = [threading.Thread(target=self._dongu, daemon=True), threading.Thread(target=self._izle, daemon=True)]

    def basla(self):
        self.iste("klasorler")
        for t in self._t:
            t.start()

    def kapat(self):
        self.kapali = True
        self._s.put((-1, 0, "dur", ()))

    def iste(self, tur, *a, oncelik=None):
        """Aynı iş sırada varken yinelenmez."""
        o = oncelik if oncelik is not None else {"govde": 0, "islet": 1, "klasor": 2, "eski": 2, "ara": 2, "klasorler": 3, "sayilar": 6, "onbellek": 9}[tur]
        with self._kilit:
            if (tur, a) in self._bekleyen:
                return
            self._bekleyen.add((tur, a))
            self._no += 1
            self._s.put((o, self._no, tur, a))

    # ── İş parçacığı ───────────────────────────────────────────
    def _durum(self, d, metin=""):
        if d != self.durum or metin:
            self.durum = d
            self.bildir("durum", {"hesap": self.kimlik, "durum": d, "metin": metin})

    def _dongu(self):
        while not self.kapali:
            try:
                _o, _n, tur, a = self._s.get(timeout=240)
            except queue.Empty:
                tur, a = "nabiz", ()
            with self._kilit:
                self._bekleyen.discard((tur, a))
            if tur == "dur":
                break
            for deneme in (0, 1):
                try:
                    self._baglan()
                    getattr(self, "_" + tur)(*a)
                    self._yinele = 0
                    self._durum("cevrimici")
                    break
                except BAGLANTI_HATALARI as e:
                    self._birak()
                    if deneme:        # yeni bağlantı da olmadı: çevrimdışı, artan aralıkla yeniden
                        self._durum("cevrimdisi", sunucu.hata_yazisi(e, self.h["imap"]["sunucu"]))
                        if tur == "govde":
                            self.bildir("govde", {"id": a[0], "hata": "Bu ileti henüz indirilmemiş ve şu an sunucuya ulaşılamıyor."})
                        elif tur != "nabiz":
                            self.iste(tur, *a)
                        self._yinele = min(300, max(10, self._yinele * 2))
                        self._uyu(self._yinele)
                except PostaHata as e:
                    if e.giris:
                        self._birak()
                        self._durum("giris", str(e))
                        self._uyu(300)
                    elif tur == "govde":
                        self.bildir("govde", {"id": a[0], "hata": str(e)})
                    else:
                        self.bildir("hata", {"hesap": self.kimlik, "metin": str(e)})
                    break
                except imaplib.IMAP4.error as e:
                    self._birak()
                    self.bildir("hata", {"hesap": self.kimlik, "metin": sunucu.hata_yazisi(e)})
                    break
                except Exception as e:  # noqa: BLE001 — tek bozuk ileti eşitlemeyi durdurmasın
                    print("posta: eşitleme hatası", tur, repr(e))
                    if tur == "govde":
                        self.bildir("govde", {"id": a[0], "hata": "İleti açılamadı."})
                    break
        self._birak(nazik=True)

    def _uyu(self, s):
        self._uyandir = threading.Event()
        son = time.time() + s
        while not self.kapali and time.time() < son and not self._uyandir.wait(0.5):
            pass

    def uyandir(self):
        """Ağ geri geldi ya da kullanıcı yenile dedi: bekleme biter."""
        e = getattr(self, "_uyandir", None)
        if e:
            e.set()

    def _baglan(self):
        if self.m is None:
            self.m, self.secili = sunucu.imap_baglan(self.h, self.sir()), None

    def _birak(self, nazik=False):
        m, self.m, self.secili = self.m, None, None
        if m:
            try:
                m.logout() if nazik else m.shutdown()
            except Exception:  # noqa: BLE001
                pass

    def _nabiz(self):
        self.m.noop()
        gelen = self.depo.klasor_turu(self.kimlik, "gelen")
        if gelen:
            self.iste("klasor", gelen["id"])

    def _sec(self, yol, yaz=False):
        """Kutuyu açar → ileti sayısı."""
        d = tamam(self.m.select(sunucu.q(yol), readonly=not yaz), "klasör açma")
        self.secili = yol
        return int(d[0] or 0)

    # ── İşler ──────────────────────────────────────────────────
    def _klasorler(self):
        l = sunucu.klasorler_coz(tamam(self.m.list('""', "*"), "klasör listesi"))
        self.depo.klasorleri_yaz(self.kimlik, l)
        self.bildir("klasorler", self.kimlik)
        for t in ("gelen", "taslak", "gonderilen"):
            k = self.depo.klasor_turu(self.kimlik, t)
            if k:
                self.iste("klasor", k["id"], oncelik=2 if t == "gelen" else 4)
        self.iste("sayilar")

    def _sayilar(self):
        for k in self.depo.sor("SELECT * FROM klasor WHERE hesap=? AND tur NOT IN ('gelen','tumu') LIMIT 60", self.kimlik):
            if k["yol"] == self.secili:
                continue
            r = self.m.status(sunucu.q(k["yol"]), "(UNSEEN MESSAGES)")
            if r[0] == "OK" and r[1] and r[1][0]:
                b = r[1][0] if isinstance(r[1][0], bytes) else b" ".join(r[1][0])
                self.depo.yap("UPDATE klasor SET okunmamis=?, toplam=? WHERE id=?", sunucu.sayi(b, "UNSEEN"), sunucu.sayi(b, "MESSAGES"), k["id"])
        self.bildir("klasorler", self.kimlik)

    def _klasor(self, kid, eski=False):
        self._islet()
        k = self.depo.klasor(kid)
        if not k:
            return
        self._sec(k["yol"])
        uv = self.m.response("UIDVALIDITY")[1]
        uv = int(uv[0]) if uv and uv[0] else 0
        if k["uidvalidity"] != uv:       # sunucu kutuyu yeniden numaraladı: yerel numaralar geçersiz
            if k["uidvalidity"]:
                self.depo.klasor_bosalt(kid)
            self.depo.yap("UPDATE klasor SET uidvalidity=? WHERE id=?", uv, kid)
        uzak = [int(x) for x in b" ".join(x for x in tamam(self.m.uid("SEARCH", "UNDELETED"), "arama") if x).split()]
        uzak.sort()
        yerel = {r["uid"]: r for r in self.depo.sor("SELECT id,uid,okundu,yildiz,yanitlandi FROM ileti WHERE klasor=?", kid)}
        kume_ = set(uzak)
        for u, r in yerel.items():
            if u not in kume_:
                self.depo.ileti_sil(r["id"])
        kalan = [u for u in yerel if u in kume_]
        if not kalan:
            yeni = uzak[-ILK:]
        else:
            alt = min(kalan)
            yeni = [u for u in uzak if u > alt and u not in yerel]
            if eski:
                yeni += [u for u in uzak if u < alt][-ILK:]
        islemde = self._islemde(k["yol"])        # eşitleme sürerken kullanıcının dokunduğu iletiler: sunucu hali ezmesin
        yeni = sorted((u for u in yeni if u not in islemde), reverse=True)
        for i in range(0, len(yeni), 100):
            self._basliklar(kid, k["tur"], yeni[i:i + 100])
            if len(yeni) > 100:
                self.bildir("liste", kid)
        if kalan:
            islemde = self._islemde(k["yol"])
            bak = sorted(kalan)[-600:]
            for ust, _g in sunucu.yanitlar(tamam(self.m.uid("FETCH", sunucu.kume(bak), "(UID FLAGS)"), "bayraklar")):
                r, b = yerel.get(sunucu.sayi(ust, "UID")), sunucu.bayraklar(ust)
                durum = (int("\\seen" in b), int("\\flagged" in b), int("\\answered" in b))
                if r and r["uid"] not in islemde and durum != (r["okundu"], r["yildiz"], r["yanitlandi"]):
                    self.depo.yap("UPDATE ileti SET okundu=?, yildiz=?, yanitlandi=? WHERE id=?", *durum, r["id"])
        gorulmemis = tamam(self.m.uid("SEARCH", "UNSEEN", "UNDELETED"), "arama")
        en_alt = (self.depo.bir("SELECT MIN(uid) u FROM ileti WHERE klasor=?", kid) or {}).get("u")
        self.depo.yap("UPDATE klasor SET okunmamis=?, toplam=?, bitti=?, esitlendi=? WHERE id=?", len(b" ".join(x for x in gorulmemis if x).split()),
                      len(uzak), int(not uzak or en_alt == uzak[0]), time.time(), kid)
        self.bildir("liste", kid)
        self.bildir("klasorler", self.kimlik)
        self.iste("onbellek", kid)

    def _islemde(self, yol):
        l = [json.loads(j["veri"]) for j in self.depo.sor("SELECT veri FROM isler WHERE hesap=?", self.kimlik)]
        return {u for v in l if v.get("yol") == yol for u in v.get("uidler", [])}

    def _eski(self, kid):
        self._klasor(kid, eski=True)

    def _basliklar(self, kid, tur, uidler):
        r = sunucu.yanitlar(tamam(self.m.uid("FETCH", sunucu.kume(uidler), "(UID FLAGS RFC822.SIZE %s)" % BASLIKLAR), "başlıklar"))

        def is_():
            for ust, g in r:
                uid = sunucu.sayi(ust, "UID")
                if not uid:
                    continue
                msj, b = email.message_from_bytes(g or b"", policy=email.policy.compat32), sunucu.bayraklar(ust)
                k = (ileti.adresler(msj.get("From")) or [(ileti.baslik(msj.get("From")), "")])[0]
                kime = ileti.adresler(*msj.get_all("To", []), *msj.get_all("Cc", []))
                konu, kime_yazi = ileti.baslik(msj.get("Subject")), ", ".join(a or e for a, e in kime)[:500]
                self.depo.yap("INSERT OR IGNORE INTO ileti(klasor,uid,mid,kimden_ad,kimden,kime,konu,tarih,okundu,yildiz,yanitlandi,ek,boyut,ara) "
                              "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)", kid, uid, (ileti.mesaj_kimlikleri(msj.get("Message-ID")) or [""])[0], k[0], k[1], kime_yazi,
                              konu, ileti.zaman(msj), int("\\seen" in b), int("\\flagged" in b), int("\\answered" in b),
                              int("multipart/mixed" in str(msj.get("Content-Type") or "").lower()), sunucu.sayi(ust, "RFC822.SIZE"),
                              ileti.sade(" ".join((konu, k[0], k[1], kime_yazi))))
                if tur == "gonderilen":
                    for a, e in kime[:10]:
                        self.depo.adres_ekle(a, e, 5)
                elif tur == "gelen" and k[1] and not any(x in k[1].lower() for x in ("noreply", "no-reply", "donotreply", "bounce", "notification")):
                    self.depo.adres_ekle(k[0], k[1])
        self.depo.toplu(is_)

    def _govde(self, iid):
        i = self.depo.ileti(iid)
        if not i:
            return
        if self.depo.ham(i) is None:
            self._indir(i["klasor"], [i])
            if self.depo.ham(i) is None:
                raise PostaHata("Bu ileti artık sunucuda yok.")
        self.bildir("govde", {"id": iid, "hata": ""})

    def _indir(self, kid, iletiler):
        k = self.depo.klasor(kid)
        if self.secili != k["yol"]:
            self._sec(k["yol"])
        uv = self.m.response("UIDVALIDITY")[1]
        if uv and uv[0] and int(uv[0]) != k["uidvalidity"]:
            self.iste("klasor", kid)
            raise PostaHata("Klasör yenileniyor, birazdan yeniden deneyin.")
        harita = {i["uid"]: i for i in iletiler}
        for ust, g in sunucu.yanitlar(tamam(self.m.uid("FETCH", sunucu.kume(harita), "(UID BODY.PEEK[])"), "ileti")):
            i = harita.get(sunucu.sayi(ust, "UID"))
            if i and g:
                try:
                    self.depo.ham_yaz(i, g)
                except (ValueError, LookupError, RecursionError) as e:
                    print("posta: ileti çözülemedi", repr(e))

    def _onbellek(self, kid):
        """Son iletiler arka planda iner: çevrimdışı okunur, aranır, listede özetleri görünür."""
        l = [i for i in self.depo.sor("SELECT * FROM ileti WHERE klasor=? ORDER BY tarih DESC LIMIT ?", kid, ONBELLEK) if not i["indi"] and i["boyut"] < ONBELLEK_BOYUT]
        if not l:
            return
        self._indir(kid, l[:8])
        self.bildir("liste", kid)
        kalan = {i["id"] for i in self.depo.sor("SELECT id FROM ileti WHERE klasor=? AND indi=0", kid)}
        if l[8:] and l[0]["id"] not in kalan:       # ilerleme yoksa döngüye girme
            self.iste("onbellek", kid)

    def _ara(self, kid, metin):
        """Bilgisayara inmemiş iletilerde sunucu araması."""
        k = self.depo.klasor(kid)
        if not k:
            return
        self._sec(k["yol"])
        self.m.literal = metin.encode("utf-8")
        r = tamam(self.m.uid("SEARCH", "CHARSET", "UTF-8", "TEXT"), "arama")
        uidler = sorted((int(x) for x in b" ".join(x for x in r if x).split()), reverse=True)[:100]
        var_ = {x["uid"] for x in self.depo.sor("SELECT uid FROM ileti WHERE klasor=?", kid)}
        if uidler:
            self._basliklar(kid, k["tur"], [u for u in uidler if u not in var_] or uidler[:1])
            self._indir(kid, [i for i in self.depo.sor("SELECT * FROM ileti WHERE klasor=? AND indi=0", kid) if i["uid"] in uidler and i["boyut"] < 5_000_000][:40])
        self.bildir("arama", {"klasor": kid, "sayi": len(uidler)})
        self.bildir("liste", kid)

    def _islet(self):
        """Bekleyen işler, veriliş sırasıyla. Bağlantı koparsa iş tabloda kalır; sunucu reddederse kullanıcıya söylenir."""
        for j in self.depo.sor("SELECT * FROM isler WHERE hesap=? ORDER BY id", self.kimlik):
            v = json.loads(j["veri"])
            try:
                self._uygula(j["tur"], v)
            except (PostaHata, imaplib.IMAP4.error) as e:
                if isinstance(e, imaplib.IMAP4.abort):
                    raise
                self.bildir("hata", {"hesap": self.kimlik, "metin": sunucu.hata_yazisi(e)})
                if j["tur"] == "ekle":        # taslak/gönderilmiş kopyası: dosya silinmez, birkaç kez denenir
                    self.depo.yap("UPDATE isler SET deneme=deneme+1 WHERE id=?", j["id"])
                    if j["deneme"] < 5:
                        continue
                k = self.depo.bir("SELECT id FROM klasor WHERE hesap=? AND yol=?", self.kimlik, v.get("yol", ""))
                if k:
                    self.iste("klasor", k["id"])       # sunucunun gerçek hali geri gelsin
            self.depo.yap("DELETE FROM isler WHERE id=?", j["id"])

    def _uygula(self, tur, v):
        if tur == "ekle":
            if not os.path.isfile(v["dosya"]):
                return
            k = self.depo.klasor_turu(self.kimlik, v["klasor"])
            if not k:
                ad = {"taslak": "Drafts", "gonderilen": "Sent"}[v["klasor"]]
                tamam(self.m.create(sunucu.q(ad)), "klasör oluşturma")
                self.depo.klasorleri_yaz(self.kimlik, sunucu.klasorler_coz(tamam(self.m.list('""', "*"))))
                k = self.depo.klasor_turu(self.kimlik, v["klasor"])
            with open(v["dosya"], "rb") as f:
                ham = f.read()
            bayrak = "(\\Seen \\Draft)" if v["klasor"] == "taslak" else "(\\Seen)"
            tamam(self.m.append(sunucu.q(k["yol"]), bayrak, imaplib.Time2Internaldate(time.time()), ham), "kaydetme")
            os.remove(v["dosya"])
            self.iste("klasor", k["id"])
            return
        self._sec(v["yol"], yaz=True)
        uv = self.m.response("UIDVALIDITY")[1]
        if uv and uv[0] and int(uv[0]) != v["uidvalidity"]:
            return        # numaralar artık başka iletileri gösteriyor: dokunma
        if tur == "bayrak":
            tamam(self.m.uid("STORE", sunucu.kume(v["uidler"]), ("+" if v["acik"] else "-") + "FLAGS.SILENT", "(" + v["bayrak"] + ")"), "işaretleme")
        elif tur == "tasi":
            sunucu.tasi(self.m, v["uidler"], v["hedef"])
            k = self.depo.bir("SELECT id FROM klasor WHERE hesap=? AND yol=?", self.kimlik, v["hedef"])
            if k:
                self.iste("klasor", k["id"], oncelik=4)
        elif tur == "sil":
            sunucu.sil(self.m, v["uidler"])

    # ── Yeni posta ─────────────────────────────────────────────
    def _izle(self):
        """Gelen Kutusu'nu ayrı bağlantıda dinler (IDLE)."""
        bekleme = 5
        while not self.kapali:
            m = None
            try:
                k = self.depo.klasor_turu(self.kimlik, "gelen")
                if k and self.durum == "cevrimici":
                    m = sunucu.imap_baglan(self.h, self.sir())
                    tamam(m.select(sunucu.q(k["yol"]), readonly=True))
                    self.iste("klasor", k["id"])
                    while not self.kapali:
                        if sunucu.bekle(m, dur=lambda: self.kapali):
                            self.iste("klasor", k["id"])
                            self.uyandir()
                        bekleme = 5
            except Exception:  # noqa: BLE001 — asıl bağlantı durumu zaten bildiriyor; burada yalnız yeniden denenir
                bekleme = min(300, bekleme * 2)
            finally:
                if m:
                    try:
                        m.shutdown()
                    except Exception:  # noqa: BLE001
                        pass
            for _ in range(bekleme):
                if self.kapali:
                    return
                time.sleep(1)
