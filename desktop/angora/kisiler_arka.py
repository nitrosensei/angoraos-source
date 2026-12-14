"""Kişiler uygulamasının arka ucu (QML'de 'Kisiler'): adres defterleri, kişi kartları, CardDAV eşitleme, vCard içe/dışa aktarma.

Depo biçimi ve ortak arama kisi_veri.py'dedir. Hesaplar Sistem Ayarları → İnternet Hesapları'ndan gelir (pim_hesap.py).
Eşitleme: açılışta, 15 dakikada bir ve elle. Önce yerel değişiklikler sunucuya yazılır (If-Match ile; başka aygıtta
değişmişse sunucudaki sürüm kazanır), sonra sunucudaki değişiklikler çekilir (sync-token, yoksa etag karşılaştırması)."""
import glob
import hashlib
import os
import time
import urllib.parse

from PySide6.QtCore import QObject, Signal, Slot, Property, QTimer, QFileSystemWatcher, QBuffer, QByteArray, QIODevice, Qt
from PySide6.QtGui import QImage

from . import kisi_veri as kv
from . import pim_hesap
from .servis import arka, baslat_arka

ESITLEME_ARALIGI = 15 * 60 * 1000
MEMOJI = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "angora", "memoji")


def _yaz(yol, metin):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    g = yol + ".yeni"
    with open(g, "w", encoding="utf-8", newline="") as f:
        f.write(metin)
    os.replace(g, yol)


def _defter_dizin_adi(hesap, url):
    return hesap + "-" + hashlib.sha1(url.encode()).hexdigest()[:10]


def _dosya_adi(href):
    ad = urllib.parse.unquote(href.rstrip("/").rsplit("/", 1)[-1])
    if not ad.lower().endswith(".vcf"):
        ad += ".vcf"
    return kv.guvenli_dosya_adi(ad[:-4])


def _kirli_isaretle(dizin, dosya, ne):
    m = kv.defter_meta(dizin)
    if not m.get("url"):
        return
    k = m.setdefault("kirli", {})
    if ne == "sil":
        nes = (m.get("nesneler") or {}).pop(dosya, None)
        k.pop(dosya, None)
        if nes and nes.get("href"):
            m.setdefault("silinen", []).append(nes)
    else:
        k[dosya] = "yeni" if (ne == "yeni" and dosya not in (m.get("nesneler") or {})) else "degisti"
    kv.defter_meta_yaz(dizin, m)


# ── Eşitleme (arka planda) ──────────────────────────────────────
def hesap_esitle(h):
    """Bir hesabın bütün adres defterlerini eşitler; (değişiklik sayısı, hata iletisi) döner."""
    from . import dav
    o = pim_hesap.dav_oturumu(h)
    ev = h.get("carddav")
    if not ev:
        return 0, ""
    defterler = dav.koleksiyonlar(ev, "carddav", o)
    gorulen, toplam = set(), 0
    for d in defterler:
        ad = _defter_dizin_adi(h["kimlik"], d["url"])
        gorulen.add(ad)
        dizin = os.path.join(kv.VERI, ad)
        m = kv.defter_meta(dizin)
        m.update(url=d["url"], ad=d["ad"] or "Kişiler", hesap=h["kimlik"], salt_okunur=d["salt_okunur"])
        m.setdefault("nesneler", {})
        kv.defter_meta_yaz(dizin, m)
        toplam += _defter_esitle(dizin, d, o)
    # Sunucuda silinen adres defterleri
    for dizin in glob.glob(os.path.join(kv.VERI, h["kimlik"] + "-*")):
        if os.path.basename(dizin) not in gorulen:
            _dizin_sil(dizin)
            toplam += 1
    return toplam, ""


def _dizin_sil(dizin):
    for y in glob.glob(os.path.join(dizin, "*")) + glob.glob(os.path.join(dizin, ".*")):
        try:
            os.remove(y)
        except OSError:
            pass
    try:
        os.rmdir(dizin)
    except OSError:
        pass


def _defter_esitle(dizin, d, o):
    from . import dav
    m = kv.defter_meta(dizin)
    nesneler = m.setdefault("nesneler", {})
    degisiklik = 0
    yeniden_cek = set()
    # 1) Yerel değişiklikleri gönder
    for nes in list(m.get("silinen") or []):
        try:
            dav.sil(dav._tam(d["url"], nes["href"]), o, nes.get("etag"))
        except dav.DavHata as e:
            if e.kod not in (412, 403):
                raise
        m["silinen"].remove(nes)
        kv.defter_meta_yaz(dizin, m)
    for dosya, ne in list((m.get("kirli") or {}).items()):
        yol = os.path.join(dizin, dosya)
        try:
            with open(yol, encoding="utf-8") as f:
                veri = f.read()
        except OSError:
            m["kirli"].pop(dosya, None)
            continue
        nes = nesneler.get(dosya)
        try:
            if nes:
                etag = dav.koy(dav._tam(d["url"], nes["href"]), veri, "text/vcard", o, etag=nes.get("etag"))
                nes["etag"] = etag
                if not etag:
                    yeniden_cek.add(nes["href"])
            else:
                href = urllib.parse.unquote(urllib.parse.urlsplit(d["url"]).path).rstrip("/") + "/" + dosya
                etag = dav.koy(dav._tam(d["url"], href), veri, "text/vcard", o, yeni=True)
                nesneler[dosya] = {"href": href, "etag": etag}
                if not etag:
                    yeniden_cek.add(href)
        except dav.DavHata as e:
            if e.kod != 412:
                raise
            if nes:       # başka aygıtta değişmiş: sunucudaki sürüm kazanır
                yeniden_cek.add(nes["href"])
        m["kirli"].pop(dosya, None)
        degisiklik += 1
        kv.defter_meta_yaz(dizin, m)
    # 2) Sunucudaki değişiklikleri al
    href_dosya = {v["href"]: k for k, v in nesneler.items()}
    sonuc = dav.degisenler(d["url"], m.get("token"), o) if (d.get("token") or m.get("token")) else None
    if sonuc is not None:
        degisen, silinen, token = sonuc
        bilinen = {v["href"]: v.get("etag", "") for v in nesneler.values()}
        degisen = {h: e for h, e in degisen.items() if not (e and bilinen.get(h) == e)}   # kendi yazdıklarımız
    else:
        sunucu = dav.etiketler(d["url"], o)
        yerel = {v["href"]: v.get("etag", "") for v in nesneler.values()}
        degisen = {h: e for h, e in sunucu.items() if yerel.get(h) != e or not e}
        silinen = [h for h in yerel if h not in sunucu]
        token = d.get("token", "")
    for h in yeniden_cek:
        degisen.setdefault(h, "")
    for h in silinen:
        dosya = href_dosya.get(h)
        if dosya:
            try:
                os.remove(os.path.join(dizin, dosya))
            except OSError:
                pass
            nesneler.pop(dosya, None)
            degisiklik += 1
    if degisen:
        alinan = dav.coklu_al(d["url"], list(degisen), "carddav", o)
        for h, (etag, veri) in alinan.items():
            dosya = href_dosya.get(h) or _dosya_adi(h)
            # aynı adla farklı nesne varsa çakışmayı önle
            if dosya in nesneler and nesneler[dosya]["href"] != h:
                dosya = dosya[:-4] + "-" + hashlib.sha1(h.encode()).hexdigest()[:6] + ".vcf"
            _yaz(os.path.join(dizin, dosya), veri)
            nesneler[dosya] = {"href": h, "etag": etag or degisen.get(h, "")}
            degisiklik += 1
    m["token"] = token
    m["son"] = time.time()
    kv.defter_meta_yaz(dizin, m)
    return degisiklik


# ── QML nesnesi ─────────────────────────────────────────────────
class KisilerArka(QObject):
    defterlerDegisti = Signal()
    kisilerDegisti = Signal()
    esitlemeDegisti = Signal()
    bildirim = Signal(str, str)          # başlık, ileti (hata ya da bilgi)

    def __init__(self):
        super().__init__()
        self._kisiler = []
        self._defterler = []
        self._hesaplar = []
        self._esitleniyor = False
        self._hatalar = {}
        self._son = 0
        self._izleyici = QFileSystemWatcher(self)
        self._izleyici.directoryChanged.connect(
            lambda y: (self._hesap_gecikme if os.path.normpath(y) == os.path.normpath(pim_hesap.AYAR_DIZINI) else self._gecikme).start())
        self._izleyici.fileChanged.connect(lambda _y: self._hesap_gecikme.start())
        # interval=/singleShot= anahtarları PySide6 6.8'de "not a Qt property" hatası veriyor → ayrı ayarla
        self._gecikme = QTimer(self)
        self._gecikme.setSingleShot(True)
        self._gecikme.setInterval(500)
        self._gecikme.timeout.connect(self.yukle)
        self._hesap_gecikme = QTimer(self)
        self._hesap_gecikme.setSingleShot(True)
        self._hesap_gecikme.setInterval(400)
        self._hesap_gecikme.timeout.connect(self._hesaplar_degisti)
        self._zamanlayici = QTimer(self)
        self._zamanlayici.setInterval(ESITLEME_ARALIGI)
        self._zamanlayici.timeout.connect(self.esitle)
        self._zamanlayici.start()
        os.makedirs(os.path.join(kv.VERI, kv.YEREL), exist_ok=True)
        self._hesaplari_oku()
        self.yukle()
        QTimer.singleShot(800, self.esitle)

    # ── Hesaplar ───────────────────────────────────────────────
    def _hesaplari_oku(self):
        self._hesaplar = pim_hesap.hizmet_hesaplari("kisiler")
        for y in (pim_hesap.DOSYA,):
            if os.path.exists(y) and y not in self._izleyici.files():
                self._izleyici.addPath(y)
        if os.path.isdir(pim_hesap.AYAR_DIZINI) and pim_hesap.AYAR_DIZINI not in self._izleyici.directories():
            self._izleyici.addPath(pim_hesap.AYAR_DIZINI)     # dosya ilk kez oluşturulduğunda

    def _hesaplar_degisti(self):
        eski = {h["kimlik"] for h in self._hesaplar}
        self._hesaplari_oku()
        yeni = {h["kimlik"] for h in self._hesaplar}
        # Kaldırılan ya da Kişiler'i kapatılan hesapların yerel kopyası silinir (veri hesabında durur)
        for k in eski - yeni:
            for dizin in glob.glob(os.path.join(kv.VERI, k + "-*")):
                _dizin_sil(dizin)
        self.yukle()
        if yeni - eski:
            self.esitle()

    hesapVar = Property(bool, lambda s: bool(s._hesaplar), notify=defterlerDegisti)

    # ── Yükleme ────────────────────────────────────────────────
    @Slot()
    def yukle(self):
        def is_():
            dl = kv.defterler()
            kl = []
            for d in dl:
                kl += kv.defter_kisileri(d["kimlik"])
            return dl, kl
        arka(is_, self._yuklendi)

    def _yuklendi(self, r):
        if not r:
            return
        dl, kl = r
        hesap_adi = {}
        for h in self._hesaplar:
            s = pim_hesap._saglayici(h.get("saglayici")) or {}
            hesap_adi[h["kimlik"]] = {"ad": s.get("ad", ""), "kullanici": h.get("kullanici", ""),
                                      "logo": pim_hesap._yerel_logo(s.get("logo", "dav"))}
        sayac = {}
        for k in kl:
            sayac[k["defter"]] = sayac.get(k["defter"], 0) + 1
        gorunen = []
        for d in dl:
            if d["tur"] == "hesap" and d["hesap"] not in hesap_adi:
                continue      # hesap kaldırılmış, kopya temizlenecek
            ha = hesap_adi.get(d["hesap"], {})
            gorunen.append({"kimlik": d["kimlik"], "ad": d["ad"], "tur": d["tur"], "salt": d["salt"], "sayi": sayac.get(d["kimlik"], 0),
                            "grup": (ha.get("ad", "") + (" · " + ha["kullanici"] if ha.get("kullanici") else "")) if d["tur"] == "hesap"
                            else ("Telefon" if d["tur"] == "telefon" else "Bu Bilgisayarda"),
                            "logo": ha.get("logo", ""), "hesap": d["hesap"]})
        gizli_defter = {d["kimlik"] for d in dl} - {d["kimlik"] for d in gorunen}
        self._defterler = gorunen
        self._kisiler = [k for k in kl if k["defter"] not in gizli_defter]
        self._kisiler.sort(key=lambda k: (k["harf"] == "#", kv.sirala_anahtari(k["sira"] or k["ad"]), kv.sirala_anahtari(k["ad"])))
        for d in dl + [{"dizin": kv.TELEFON}]:
            if os.path.isdir(d["dizin"]) and d["dizin"] not in self._izleyici.directories():
                self._izleyici.addPath(d["dizin"])
        if os.path.isdir(kv.VERI) and kv.VERI not in self._izleyici.directories():
            self._izleyici.addPath(kv.VERI)
        self.defterlerDegisti.emit()
        self.kisilerDegisti.emit()

    defterler = Property("QVariantList", lambda s: s._defterler, notify=defterlerDegisti)
    toplam = Property(int, lambda s: len(s._kisiler), notify=kisilerDegisti)

    @Slot(str, str, result="QVariantList")
    def liste(self, defter, sorgu):
        """Kenar çubuğunda seçili defter ('' = tümü) ve arama metnine göre özet liste (harf başlıklı)."""
        q = kv.sade(sorgu.strip())
        r = kv.rakamlar(sorgu) if len(kv.rakamlar(sorgu)) >= 3 else ""
        sonuc = []
        for k in self._kisiler:
            if defter and k["defter"] != defter:
                continue
            if q:
                metin = kv.sade(" ".join([k["ad"], k["sirket"], k["takma"], k["unvan"]] + [e["deger"] for e in k["epostalar"]]))
                if q not in metin and not (r and any(r in kv.rakamlar(t["deger"]) for t in k["telefonlar"])):
                    continue
            sonuc.append({"kimlik": k["kimlik"], "ad": k["ad"], "harf": k["harf"], "foto": k["foto"], "basHarf": k["basHarf"],
                          "sirket": k["sirket"] if not k["sirketMi"] else "", "sirketMi": k["sirketMi"], "soyad": k["soyad"],
                          "adi": k["adi"]})
        return sonuc

    @Slot(str, result="QVariantMap")
    def kisi(self, kimlik):
        k = next((x for x in self._kisiler if x["kimlik"] == kimlik), None)
        if not k:
            return {}
        d = next((x for x in self._defterler if x["kimlik"] == k["defter"]), {})
        return dict(k, defterAd=d.get("ad", ""), defterGrup=d.get("grup", ""), salt=bool(d.get("salt")))

    @Slot(result=str)
    def varsayilanDefter(self):
        """Yeni kişinin gideceği yer: ilk yazılabilir hesap defteri, yoksa Bu Bilgisayarda."""
        d = next((x for x in self._defterler if x["tur"] == "hesap" and not x["salt"]), None)
        return d["kimlik"] if d else kv.YEREL

    # ── Kaydetme ───────────────────────────────────────────────
    def _foto_baytlari(self, yol):
        yol = yol[7:] if yol.startswith("file://") else yol
        g = QImage(yol)
        if g.isNull():
            return None
        k = min(g.width(), g.height())
        g = g.copy((g.width() - k) // 2, (g.height() - k) // 2, k, k).scaled(
            512, 512, Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
        if g.hasAlphaChannel():       # Memoji (saydam PNG): açık zemin üstüne
            z = QImage(g.size(), QImage.Format_RGB32)
            z.fill(0xE8E8ED)
            from PySide6.QtGui import QPainter
            p = QPainter(z)
            p.drawImage(0, 0, g)
            p.end()
            g = z
        b = QByteArray()
        t = QBuffer(b)
        t.open(QIODevice.WriteOnly)
        g.save(t, "JPEG", 88)
        return bytes(b.data())

    @Slot(str, str, "QVariantMap", result=str)
    def kaydet(self, defter, kimlik, veri):
        """kimlik boşsa yeni kişi. veri: kart alanları + fotoYolu ('' değişmedi, '-' kaldır, yol). Yeni kimliği döner."""
        veri = dict(veri)
        foto = veri.pop("fotoYolu", "") or ""
        eski = kv.kart_oku(kimlik) if kimlik else None
        if kimlik:
            defter, yol, sira = kv.kart_dosyasi(kimlik)
            if not yol or sira:
                self.bildirim.emit("Kaydedilemedi", "Bu kart birden çok kişi içeren bir dosyada; önce ayrı kişi olarak içe aktarın.")
                return ""
        dz = next((d for d in kv.defterler() if d["kimlik"] == defter), None)
        if not dz or dz["salt"]:
            self.bildirim.emit("Kaydedilemedi", "Bu adres defteri yalnızca okunabilir.")
            return ""
        foto_b = self._foto_baytlari(foto) if foto and foto != "-" else None
        if foto and foto != "-" and foto_b is None:
            self.bildirim.emit("Resim açılamadı", "Seçtiğiniz dosya bir resim olarak okunamadı.")
        kart = kv.sozluk_kart(veri, eski, foto_b, foto_kaldir=(foto == "-"))
        if not kimlik:
            dosya = kv.guvenli_dosya_adi(kart.uid.value)
            yol = os.path.join(dz["dizin"], dosya)
            ne = "yeni"
        else:
            dosya = os.path.basename(yol)
            ne = "degisti"
        try:
            _yaz(yol, kart.serialize())
        except OSError as e:
            self.bildirim.emit("Kaydedilemedi", str(e))
            return ""
        _kirli_isaretle(dz["dizin"], dosya, ne)
        self.yukle()
        self._gonder_sonra()
        return dz["kimlik"] + "/" + dosya

    @Slot(str)
    def sil(self, kimlik):
        defter, yol, sira = kv.kart_dosyasi(kimlik)
        dz = next((d for d in kv.defterler() if d["kimlik"] == defter), None)
        if not yol or not dz or dz["salt"] or sira:
            self.bildirim.emit("Silinemedi", "Bu kişi yalnızca okunabilir bir adres defterinde.")
            return
        try:
            os.remove(yol)
        except OSError:
            pass
        _kirli_isaretle(dz["dizin"], os.path.basename(yol), "sil")
        self.yukle()
        self._gonder_sonra()

    def _gonder_sonra(self):
        if self._hesaplar:
            QTimer.singleShot(1500, self.esitle)

    # ── Eşitleme ───────────────────────────────────────────────
    esitleniyor = Property(bool, lambda s: s._esitleniyor, notify=esitlemeDegisti)
    sonEsitleme = Property(float, lambda s: s._son * 1000, notify=esitlemeDegisti)
    hatalar = Property("QVariantList", lambda s: [{"hesap": k, "ileti": v} for k, v in s._hatalar.items()], notify=esitlemeDegisti)

    @Slot()
    def esitle(self):
        if self._esitleniyor or not self._hesaplar:
            return
        self._esitleniyor = True
        self.esitlemeDegisti.emit()
        hesaplar = list(self._hesaplar)

        def is_():
            hatalar = {}
            for h in hesaplar:
                try:
                    hesap_esitle(h)
                except Exception as e:
                    s = pim_hesap._saglayici(h.get("saglayici")) or {}
                    hatalar[s.get("ad", "") + (" (" + h.get("kullanici", "") + ")" if h.get("kullanici") else "")] = str(e) or "Eşitlenemedi."
            return hatalar

        def bitti(hatalar):
            self._esitleniyor = False
            self._hatalar = hatalar or {}
            self._son = time.time()
            self.esitlemeDegisti.emit()
            self.yukle()
        arka(is_, bitti)

    # ── İçe / dışa aktarma ─────────────────────────────────────
    @Slot(str, result=int)
    def kartSayisi(self, yol):
        yol = yol[7:] if yol.startswith("file://") else yol
        try:
            with open(yol, encoding="utf-8", errors="replace") as f:
                return len(kv.oku_kart(f.read()))
        except OSError:
            return -1

    @Slot(str, str, result=int)
    def iceAktar(self, yol, defter):
        """Her kart ayrı dosyaya yazılır; aynı UID'li kişi varsa üzerine yazılır. Aktarılan sayıyı döner."""
        yol = urllib.parse.unquote(yol[7:]) if yol.startswith("file://") else yol
        dz = next((d for d in kv.defterler() if d["kimlik"] == defter and not d["salt"]), None)
        if not dz:
            return 0
        try:
            with open(yol, encoding="utf-8", errors="replace") as f:
                kartlar = kv.oku_kart(f.read())
        except OSError:
            self.bildirim.emit("İçe aktarılamadı", "Dosya okunamadı.")
            return 0
        import uuid as _u
        n = 0
        for k in kartlar:
            if not hasattr(k, "uid") or not str(k.uid.value).strip():
                k.add("uid").value = str(_u.uuid4()).upper()
            try:
                s = kv.kart_sozluk(k)
                yeni = kv.sozluk_kart(s, k)     # 3.0'a çevir, bilinmeyen alanları koru
                if hasattr(k, "photo") and not hasattr(yeni, "photo"):
                    yeni.add(k.photo)
                dosya = kv.guvenli_dosya_adi(str(k.uid.value))
                _yaz(os.path.join(dz["dizin"], dosya), yeni.serialize())
                _kirli_isaretle(dz["dizin"], dosya, "yeni")
                n += 1
            except Exception as e:
                print("angora-kisiler: kart atlandı:", repr(e))
        self.yukle()
        self._gonder_sonra()
        return n

    @Slot("QStringList", str, result=bool)
    def disaAktar(self, kimlikler, yol):
        yol = urllib.parse.unquote(yol[7:]) if yol.startswith("file://") else yol
        parcalar = []
        for k in kimlikler:
            kart = kv.kart_oku(k)
            if kart is not None:
                try:
                    parcalar.append(kart.serialize())
                except Exception:
                    continue
        if not parcalar:
            return False
        try:
            _yaz(yol, "".join(parcalar))
        except OSError:
            self.bildirim.emit("Dışa aktarılamadı", "Dosya yazılamadı.")
            return False
        return True

    @Slot(str, result=str)
    def disaAktarAdi(self, kimlik):
        k = self.kisi(kimlik)
        ad = (k.get("ad") or "Kişi") if k else "Kişiler"
        return "".join("-" if c in '/\\:*?"<>|' else c for c in ad) + ".vcf"

    # ── Profil resmi kaynakları ────────────────────────────────
    @Slot(str, result=str)
    def fotoOnizleme(self, yol):
        """Seçilen (henüz kaydedilmemiş) resmin yuvarlak önizlemesi."""
        b = self._foto_baytlari(yol)
        if not b:
            return ""
        hedef = os.path.join(kv.FOTO, "onizleme-" + hashlib.sha1(b).hexdigest()[:16] + ".png")
        os.makedirs(kv.FOTO, exist_ok=True)
        return hedef if os.path.exists(hedef) or kv._yuvarlak_kaydet(b, hedef) else ""

    @Slot(result="QVariantList")
    def memojiler(self):
        """Memoji Stüdyosu'nun ürettiği ifadeler (her Memoji'nin ilk birkaç ifadesi)."""
        l = []
        for d in sorted(glob.glob(os.path.join(MEMOJI, "*", ""))):
            pngler = sorted(x for x in glob.glob(os.path.join(d, "*.png")) if os.path.getsize(x) > 4096)   # boşlar hariç
            onc = [p for p in pngler if os.path.basename(p).startswith(("gulumse", "mutlu", "varsayilan", "normal"))]
            for p in (onc + [p for p in pngler if p not in onc])[:6]:
                l.append(p.replace("\\", "/"))
        return l[:36]

    # ── Eylemler ───────────────────────────────────────────────
    @Slot(str)
    def mesajGonder(self, numara):
        baslat_arka(["angora-mesajlar", "sms:" + "".join(c for c in numara if c.isdigit() or c == "+")])

    @Slot(str)
    def epostaGonder(self, adres):
        baslat_arka(["xdg-open", "mailto:" + adres])

    @Slot(str)
    def haritadaAc(self, adres):
        baslat_arka(["xdg-open", "https://www.openstreetmap.org/search?query=" + urllib.parse.quote(adres)])

    @Slot(str)
    def webAc(self, adres):
        baslat_arka(["xdg-open", adres if "://" in adres else "https://" + adres])
