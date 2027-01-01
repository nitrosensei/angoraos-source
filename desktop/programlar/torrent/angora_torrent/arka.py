"""QML arka ucu ('T'): motoru saatle çalıştırır, listeleri ve ayrıntıları hazırlar, bildirim ve uyku engelini yönetir."""
import html
import os
import shutil
import subprocess
import threading
import time
from urllib.parse import unquote, urlsplit

from PySide6.QtCore import Property, QObject, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QGuiApplication

from angora.servis import arka, baslat_arka

from . import SURUM, ayar as ayar_, motor as motor_
from .liste import Agac, Liste
from .motor import Hata, Motor, sn

# İndirilmiş dosya çift tıklanınca çalışabilecek türler doğrudan açılmaz, klasöründe gösterilir
TEHLIKELI = {".exe", ".msi", ".bat", ".cmd", ".com", ".scr", ".ps1", ".vbs", ".js", ".jse", ".wsf", ".lnk", ".jar", ".sh", ".bash", ".run", ".py", ".pl", ".desktop",
             ".appimage", ".deb", ".rpm", ".flatpakref", ".hta", ".reg", ".html", ".htm", ".svg", ".xhtml", ".mhtml"}
SUZGECLER = ("hepsi", "iniyor", "paylasim", "bitti", "durdu", "hata")
OTOMATIK = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "autostart", "angora-torrent.desktop")


def yerel(adres):
    """file:// adresi ya da yol → yol."""
    return QUrl(adres).toLocalFile() if adres.startswith("file:") else adres


def bos_alan(yol):
    while yol and not os.path.isdir(yol):
        yeni = os.path.dirname(yol)
        if yeni == yol:
            break
        yol = yeni
    try:
        return float(shutil.disk_usage(yol or "/").free)
    except OSError:
        return -1.0


def suzulur(kod, durum, bitti):
    return {"hepsi": True, "iniyor": not bitti and durum in ("iniyor", "sirada", "denetim"), "paylasim": bitti and durum in ("paylasim", "sirada"),
            "bitti": bitti, "durdu": durum == "durdu", "hata": durum == "hata"}.get(kod, True)


class TorrentArka(QObject):
    degisti = Signal()
    secimDegisti = Signal()
    ayarDegisti = Signal()
    ekleDegisti = Signal()
    olusturDegisti = Signal()
    bilgi = Signal(str, str)                 # başlık, metin: pencerede gösterilecek ileti
    gosterIstendi = Signal()
    _ilerleme = Signal(float)

    def __init__(self, motor=None):
        super().__init__()
        self.m = motor or Motor()
        self._torrentler, self._esler, self._izleyiciler, self._gunluk = (Liste(self) for _ in range(4))
        self._dosyalar, self._ekleAgac = Agac(self), Agac(self)
        self._suz, self._etiket, self._ara = "hepsi", "", ""
        self._sirala, self._azalan = "eklenme", True
        self._secili, self._sekme = "", 0
        self._ozet, self._detay, self._parca = {}, {}, {}
        self._agac_icin = None
        self._ekle, self._kuyruk = {}, []     # açık ekleme penceresi ve bekleyenler
        self._params = None
        self._olustur, self._iptal = {"calisiyor": False, "oran": 0.0}, threading.Event()
        self._engel, self._son_inis = None, -1e9
        self._gizli = False
        self._kapandi = False
        self._gorunen_gunluk = 0
        self._ilerleme.connect(self._olustur_ilerle)
        self._saat = QTimer(self)
        self._saat.setInterval(250)
        self._saat.timeout.connect(self._adim)
        self._saat.start()
        self._yenile()

    torrentler = Property(QObject, lambda s: s._torrentler, constant=True)
    esler = Property(QObject, lambda s: s._esler, constant=True)
    izleyiciler = Property(QObject, lambda s: s._izleyiciler, constant=True)
    dosyalar = Property(QObject, lambda s: s._dosyalar, constant=True)
    gunluk = Property(QObject, lambda s: s._gunluk, constant=True)
    ekleAgac = Property(QObject, lambda s: s._ekleAgac, constant=True)
    ozet = Property("QVariantMap", lambda s: s._ozet, notify=degisti)
    detay = Property("QVariantMap", lambda s: s._detay, notify=degisti)
    parca = Property("QVariantMap", lambda s: s._parca, notify=degisti)
    secili = Property(str, lambda s: s._secili, notify=secimDegisti)
    ayar = Property("QVariantMap", lambda s: s.m.ayar, notify=ayarDegisti)
    eklenen = Property("QVariantMap", lambda s: s._ekle, notify=ekleDegisti)
    olusturma = Property("QVariantMap", lambda s: s._olustur, notify=olusturDegisti)
    surum = Property(str, lambda s: SURUM, constant=True)
    motorSurumu = Property(str, lambda s: "libtorrent " + motor_.lt.__version__, constant=True)

    # ── Saat ──
    def _adim(self):
        if self._kapandi:
            return
        yeni = self.m.adim()
        olaylar, self.m.olaylar = self.m.olaylar, []
        for tur, k, metin in olaylar:
            if tur == "ustveri":
                if self._ekle.get("kimlik") == k:
                    self._ustveri_geldi(k)
            elif tur == "bitti":
                self._bildir("İndirme tamamlandı", metin, k)
            elif tur == "hata":
                self._bildir(self.m.ad(k) if k else "Torrent", metin, k)
        if yeni:
            self._yenile()

    def _hata(self, islev, *a, **kw):
        """İşlevi çalıştırır; Hata olursa pencerede gösterir. Başarıda True."""
        try:
            islev(*a, **kw)
        except Hata as e:
            self.bilgi.emit("Yapılamadı", str(e))
            return False
        except (KeyError, RuntimeError):       # torrent bu arada silinmiş
            return False
        self._yenile()
        return True

    def _satir(self, k, st):
        kod, metin = self.m.durum(k)
        r = self.m.kayit.get(k, {})
        return {"id": k, "ad": self.m.ad(k), "durum": kod, "durumYazi": metin, "boyut": float(st.total_wanted), "inen": float(st.total_wanted_done),
                "oran": st.progress, "ind": 0 if st.is_finished else st.download_payload_rate, "yuk": st.upload_payload_rate, "tohum": st.num_seeds, "es": st.num_peers - st.num_seeds,
                "tohumTop": st.num_complete, "esTop": st.num_incomplete, "kalan": float(self.m.kalan(st)), "paylasim": self.m.oran(st), "verilen": float(st.all_time_upload),
                "sira": int(st.queue_position), "etiket": r.get("etiket", ""), "eklenme": float(r.get("eklenme", 0)), "bitti": bool(st.is_finished)}

    def _yenile(self):
        m = self.m
        hepsi = [self._satir(k, m.durumlar[k]) for k in m.h if k in m.durumlar]
        sayi = {s: sum(1 for t in hepsi if suzulur(s, t["durum"], t["bitti"])) for s in SUZGECLER}
        etiketler = {}
        for t in hepsi:
            if t["etiket"]:
                etiketler[t["etiket"]] = etiketler.get(t["etiket"], 0) + 1
        ara = self._ara.casefold().split()
        l = [t for t in hepsi if suzulur(self._suz, t["durum"], t["bitti"]) and (not self._etiket or t["etiket"] == self._etiket)
             and all(a in t["ad"].casefold() for a in ara)]
        anahtar = (lambda t: t[self._sirala].casefold()) if self._sirala in ("ad", "durumYazi", "etiket") else (lambda t: t[self._sirala])
        if self._sirala == "sira":              # bitenlerin sırası yoktur (-1): sonda dursunlar
            anahtar = lambda t: t["sira"] if t["sira"] >= 0 else 1 << 30  # noqa: E731
        elif self._sirala == "kalan":
            anahtar = lambda t: t["kalan"] if t["kalan"] >= 0 else 1e18  # noqa: E731
        l.sort(key=lambda t: t["ad"].casefold())
        l.sort(key=anahtar, reverse=self._azalan)
        self._torrentler.guncelle(l)
        s = m.sayac
        ind, yuk = m.gecmis[-1] if m.gecmis else (0, 0)
        self._ozet = {
            "ind": ind, "yuk": yuk, "sayi": sayi, "etiketler": [{"ad": a, "sayi": n} for a, n in sorted(etiketler.items())], "toplam": len(hepsi),
            "etkin": sum(1 for t in hepsi if t["durum"] in ("iniyor", "paylasim", "denetim", "sirada")), "yavas": bool(m._yavas), "takvimde": bool(m._yavas) and not m.ayar["yavasKip"],
            "dht": int(s.get("dht.dht_nodes", 0)), "baglanti": int(s.get("peer.num_peers_connected", 0)), "gelen": int(s.get("net.has_incoming_connections", 0)) > 0,
            "topInd": float(s.get("net.recv_payload_bytes", 0)), "topYuk": float(s.get("net.sent_payload_bytes", 0)),
            "ekInd": float(s.get("net.recv_bytes", 0) - s.get("net.recv_payload_bytes", 0)), "ekYuk": float(s.get("net.sent_bytes", 0) - s.get("net.sent_payload_bytes", 0)),
            "bosa": float(s.get("net.recv_redundant_bytes", 0) + s.get("net.recv_failed_bytes", 0)),
            "diskBekleyen": int(s.get("disk.queued_write_bytes", 0)), "disIp": m.disIp, "port": m.dinleme or str(m.ayar["port"]), "portDurum": m.portDurum,
            "bos": bos_alan(m.ayar["klasor"]), "suz": self._suz, "etiket": self._etiket, "sirala": self._sirala, "azalan": self._azalan,
            "arabirimYok": bool(m.ayar["arabirim"]) and not os.path.exists("/sys/class/net/" + m.ayar["arabirim"])}
        self._detay_yenile()
        self._gunluk_yenile()
        self._uyku(any(t["durum"] == "iniyor" and t["ind"] > 0 for t in hepsi))
        self.degisti.emit()

    def _detay_yenile(self):
        k, m = self._secili, self.m
        if k not in m.h or k not in m.durumlar:
            if self._detay or self._parca:
                self._detay, self._parca, self._agac_icin = {}, {}, None
                for x in (self._esler, self._izleyiciler, self._dosyalar):
                    x.guncelle([])
            return
        if self._gizli:
            return
        h, st, r = m.h[k], m.durumlar[k], m.kayit.get(k, {})
        try:
            ti = h.torrent_file()
            d = self._satir(k, st)
            d.update({
                "anahtar": k, "klasor": st.save_path, "hamInd": float(st.all_time_download), "hamYuk": float(st.all_time_upload), "bozuk": float(st.total_failed_bytes),
                "bosa": float(st.total_redundant_bytes), "toplam": float(st.total), "etkinSure": sn(st.active_duration), "paylasimSure": sn(st.seeding_duration),
                "bitis": float(r.get("bitti", 0)), "kopya": st.distributed_copies, "baglanti": st.num_connections, "sirali": bool(st.sequential_download),
                "indSinir": max(0, h.download_limit()) // 1000, "yukSinir": max(0, h.upload_limit()) // 1000, "oranSinir": r["oran"] if r.get("oran") is not None else -1.0,
                "ustveri": ti is not None, "zorla": not int(st.flags) & int(motor_.F.auto_managed) and not int(st.flags) & int(motor_.F.paused),
                "parcaSayi": ti.num_pieces() if ti else 0, "parcaBoy": float(ti.piece_length()) if ti else 0.0, "parcaVar": st.num_pieces,
                "yorum": ti.comment() if ti else "", "yapan": ti.creator() if ti else "", "ozel": bool(ti and ti.priv()),
                "tarih": float(ti.creation_date() or 0) if ti else 0.0})
            if ti and self._agac_icin != k:
                self._agac_icin = k
                self._dosyalar.kur(motor_.dosya_listesi(ti), h.get_file_priorities())
            s = self._sekme
            if s == 0:
                self._parca = m.parcalar(k)
            elif s == 1 and ti:
                self._dosyalar.oncelik = h.get_file_priorities()
                self._dosyalar.ciz(dict(enumerate(h.file_progress())))
            elif s == 2:
                self._esler.guncelle(sorted(m.esler(k), key=lambda e: (-e["ind"] - e["yuk"], -e["topInd"] - e["topYuk"], e["id"])))
            elif s == 3:
                self._izleyiciler.guncelle(m.izleyiciler(k))
            self._detay = d
        except RuntimeError:
            pass

    def _gunluk_yenile(self):
        if self._gizli:
            return
        k = self._secili if self._sekme == 5 else ""
        l = [dict(g, id="%f%d" % (g["t"], id(g)), saat=time.strftime("%H:%M:%S", time.localtime(g["t"]))) for g in reversed(self.m.gunluk) if not k or g["k"] == k]
        self._gunluk.guncelle(l[:400])

    @Slot(str, int, result="QVariantList")
    def hizlar(self, k, adet):
        """Son `adet` saniyenin hızları: [[indirme…], [yükleme…]]; k boşsa genel."""
        g = list(self.m.hiz.get(k, ()) if k else self.m.gecmis)[-adet:]
        return [[a for a, _ in g], [b for _, b in g]]

    # ── Liste ──
    @Slot(str, str)
    def suz(self, kod, etiket):
        self._suz, self._etiket = kod, etiket
        self._yenile()

    @Slot(str)
    def ara(self, metin):
        self._ara = metin
        self._yenile()

    @Slot(str)
    def sirala(self, alan):
        self._azalan = not self._azalan if alan == self._sirala else alan not in ("ad", "durumYazi", "kalan", "sira", "etiket")
        self._sirala = alan
        self._yenile()

    @Slot(str)
    def sec(self, k):
        if k != self._secili:
            self._secili, self._parca, self._detay = k, {}, {}
            for x in (self._esler, self._izleyiciler):
                x.guncelle([])
            self.secimDegisti.emit()
            self._yenile()

    @Slot(int)
    def sekme(self, i):
        self._sekme = i
        self._yenile()

    @Slot(bool)
    def gizlendi(self, g):
        self._gizli = g
        if not g:
            self._yenile()

    # ── İşlemler (k listesi: çoklu seçim) ──
    @Slot("QVariantList", str)
    def islem(self, kler, ne):
        kler = [k for k in kler if k in self.m.h]
        if ne in ("asagi", "ust"):               # birden çok seçim kendi sırasını korusun
            kler.reverse()
        for k in kler:
            if ne == "baslat":
                self._hata(self.m.baslat, k)
            elif ne == "zorla":
                self._hata(self.m.baslat, k, True)
            elif ne == "durdur":
                self._hata(self.m.durdur, k)
            elif ne == "denetle":
                self._hata(self.m.h[k].force_recheck)
            elif ne == "sor":
                self._hata(self.m.h[k].force_reannounce)
            elif ne in ("ust", "yukari", "asagi", "alt"):
                self._hata(self.m.sira, k, ne)

    @Slot(str)
    def hepsi(self, ne):
        self.islem(list(self.m.h), ne)

    @Slot("QVariantList", bool)
    def sil(self, kler, dosyalar):
        for k in kler:
            self._hata(self.m.sil, k, dosyalar)
        if self._secili in kler:
            self.sec("")

    @Slot("QVariantList", bool)
    def sirali(self, kler, acik):
        for k in kler:
            self._hata(self.m.sirali, k, acik)

    @Slot("QVariantList", str)
    def etiketle(self, kler, etiket):
        for k in kler:
            self._hata(self.m.alan, k, "etiket", etiket.strip()[:40])

    @Slot("QVariantList", int, int, float)
    def sinirla(self, kler, ind, yuk, oran):
        """oran: -1 genel ayar, 0 sınırsız."""
        for k in kler:
            self._hata(self.m.sinirla, k, ind, yuk)
            self._hata(self.m.alan, k, "oran", None if oran < 0 else oran)

    @Slot("QVariantList", str)
    def tasi(self, kler, klasor):
        for k in kler:
            self._hata(self.m.tasi, k, yerel(klasor))

    @Slot(str, int)
    def oncelik(self, satir, oncelik):
        if self._secili in self.m.h:
            self._hata(self.m.oncelik, self._secili, self._dosyalar.siralar(satir), oncelik)

    @Slot(str)
    def klasorAc(self, yol):
        self._dosyalar.ac_kapat(yol)

    @Slot(str, result=int)
    def izleyiciEkle(self, metin):
        n = self.m.izleyici_ekle(self._secili, metin) if self._secili in self.m.h else 0
        self._yenile()
        return n

    @Slot(str)
    def izleyiciSil(self, url):
        self._hata(self.m.izleyici_sil, self._secili, url)

    @Slot(str)
    def esEkle(self, metin):
        self._hata(self.m.es_ekle, self._secili, metin)

    @Slot(str)
    def esEngelle(self, ip):
        self._hata(self.m.es_engelle, ip)

    @Slot(str)
    def kopyala(self, metin):
        QGuiApplication.clipboard().setText(metin)

    @Slot("QVariantList")
    def magnetKopyala(self, kler):
        self.kopyala("\n".join(self.m.magnet(k) for k in kler if k in self.m.h))

    @Slot(str, str)
    def torrentKaydet(self, k, yol):
        try:
            self._hata(self.m.torrent_yaz, k, yerel(yol))
        except OSError as e:
            self.bilgi.emit("Kaydedilemedi", e.strerror or "")

    # ── Dosyaları açma ──
    def _yol(self, k, goreli=""):
        """Torrentin (ya da içindeki dosyanın) diskteki yolu; klasörünün dışına çıkan yol None."""
        st = self.m.durumlar.get(k)
        if not st:
            return None
        kok = os.path.realpath(st.save_path)
        y = os.path.realpath(os.path.join(kok, goreli or st.name))
        return y if y == kok or y.startswith(kok.rstrip("/") + "/") else None

    def _goster(self, yol):
        if not yol:
            return
        baslat_arka(["xdg-open", yol if os.path.isdir(yol) else os.path.dirname(yol)])

    @Slot(str)
    def klasorunuAc(self, k):
        y = self._yol(k)
        if y and not os.path.exists(y):
            y = self.m.durumlar[k].save_path
        self._goster(y)

    @Slot(str, str)
    def dosyaAc(self, k, goreli):
        y = self._yol(k, goreli)
        if not y or not os.path.exists(y):
            self.bilgi.emit("Henüz açılamaz", "Bu dosya daha inmeye başlamadı.")
        elif os.path.isdir(y) or os.path.splitext(y)[1].lower() in TEHLIKELI or os.access(y, os.X_OK):
            self._goster(y)
        else:
            baslat_arka(["xdg-open", y])

    @Slot(str, str)
    def dosyaGoster(self, k, goreli):
        y = self._yol(k, goreli)
        self._goster(y if y and os.path.exists(y) else self._yol(k))

    # ── Ekleme ──
    @Slot("QStringList")
    def ac(self, girdiler):
        """Komut satırı, çift tıklama, sürükleyip bırakma, pano: .torrent yolları ve magnet adresleri."""
        for g in girdiler:
            g = g.strip()
            if g and not g.startswith("--"):
                self._kuyruk.append(g)
        self._siradaki()

    def _siradaki(self):
        while self._kuyruk and not self._ekle:
            g = self._kuyruk.pop(0)
            try:
                if urlsplit(g).scheme in ("http", "https"):
                    raise Hata("Web adresinden torrent eklenmiyor. Dosyayı tarayıcıdan indirip açın.")
                magnet = g.lower().startswith("magnet:") or bool(motor_.OZET.match(g))
                p = motor_.magnet_oku(g) if magnet else motor_.torrent_oku(unquote(urlsplit(g).path) if g.startswith("file:") else g)
                if not self.m.ayar["eklerkenSor"]:
                    self.m.ekle(p)
                    self._yenile()
                    continue
                k = motor_.anahtar(p.info_hashes if magnet else p.ti.info_hashes())
                if k in self.m.h:
                    self.m.ekle(p)              # izleyicileri birleştirir ve "zaten listede" der
                if magnet:
                    self.m.onizle(g)
                self._params = p
                self._ekle = {"kimlik": k, "magnet": magnet, "bekliyor": magnet, "ad": p.name if magnet else p.ti.name(), "klasor": self.m.ayar["klasor"]}
                self._ekle_dosyalar(None if magnet else p.ti)
                self.gosterIstendi.emit()
            except Hata as e:
                self.gosterIstendi.emit()
                self.bilgi.emit("Eklenemedi", str(e))
        self.ekleDegisti.emit()

    def _ekle_dosyalar(self, ti):
        l = motor_.dosya_listesi(ti) if ti else []
        self._ekleAgac.kur(l, [4] * (ti.num_files() if ti else 0))
        self._ekle = dict(self._ekle, boyut=float(sum(d["boyut"] for d in l)), dosya=len(l), yorum=ti.comment() if ti else "")
        self._ekle_boyut()

    def _ekle_boyut(self):
        self._ekle = dict(self._ekle, secilen=float(self._ekleAgac.secilen_boyut()), bos=bos_alan(self._ekle["klasor"]))
        self.ekleDegisti.emit()

    def _ustveri_geldi(self, k):
        p = self.m.onizleme_params(k)
        if p:
            self._params = p
            self._ekle = dict(self._ekle, bekliyor=False, ad=p.ti.name())
            self._ekle_dosyalar(p.ti)

    @Slot(str)
    def ekleKlasor(self, adres):
        self._ekle = dict(self._ekle, klasor=yerel(adres))
        self._ekle_boyut()

    @Slot(str, bool)
    def ekleSec(self, satir, secili):
        self._ekleAgac.ayarla(self._ekleAgac.siralar(satir), 4 if secili else 0)
        self._ekle_boyut()

    @Slot(bool)
    def ekleHepsi(self, secili):
        self._ekleAgac.ayarla([d["i"] for d in self._ekleAgac.dosyalar], 4 if secili else 0)
        self._ekle_boyut()

    @Slot(str)
    def ekleAcKapat(self, yol):
        self._ekleAgac.ac_kapat(yol)

    @Slot("QVariantMap")
    def ekleOnayla(self, s):
        if not self._ekle:
            return
        bekliyor = self._ekle["bekliyor"]
        tamam = self._hata(self.m.ekle, self._params, self._ekle["klasor"], None if bekliyor else list(self._ekleAgac.oncelik),
                           bool(s.get("baslat", True)), bool(s.get("sirali", False)), str(s.get("etiket", "")), bool(s.get("basa", False)))
        if tamam:
            self._ekle = {}
            self._siradaki()

    @Slot()
    def ekleVazgec(self):
        if self._ekle:
            self.m.onizleme_birak(self._ekle["kimlik"])
        self._ekle = {}
        self._siradaki()

    @Slot(result=str)
    def panodakiMagnet(self):
        m = QGuiApplication.clipboard().text().strip()
        return m if len(m) < 20000 and (m.lower().startswith("magnet:?") or motor_.OZET.match(m)) else ""

    # ── Torrent oluşturma ──
    @Slot("QVariantMap")
    def olustur(self, s):
        if self._olustur["calisiyor"]:
            return
        kaynak, hedef = yerel(s["kaynak"]), yerel(s["hedef"])
        if not hedef.endswith(".torrent"):
            hedef += ".torrent"
        self._iptal.clear()
        self._olustur = {"calisiyor": True, "oran": 0.0}
        self.olusturDegisti.emit()
        son = [0.0]

        def bildir(o):
            if time.monotonic() - son[0] > 0.1 or o >= 1:
                son[0] = time.monotonic()
                self._ilerleme.emit(o)
            return not self._iptal.is_set()

        def is_():
            try:
                motor_.olustur(kaynak, hedef, s.get("izleyiciler", ""), s.get("aciklama", ""), s.get("ozel", False), s.get("parca", 0), s.get("web", ""), bildir)
                return None
            except InterruptedError:
                return ""
            except Hata as e:
                return str(e)
            except (OSError, RuntimeError) as e:
                return "Dosyalar okunamadı ya da torrent yazılamadı: %s" % e

        def bitti(hata):
            self._olustur = {"calisiyor": False, "oran": 0.0}
            self.olusturDegisti.emit()
            if hata:
                self.bilgi.emit("Torrent oluşturulamadı", hata)
            elif hata is None:
                if s.get("paylas"):
                    self._hata(self.m.ekle, motor_.torrent_oku(hedef), os.path.dirname(os.path.abspath(kaynak)), tohum=True)
                self.bilgi.emit("Torrent oluşturuldu", hedef)
        arka(is_, bitti)

    def _olustur_ilerle(self, o):
        if self._olustur["calisiyor"]:
            self._olustur = {"calisiyor": True, "oran": o}
            self.olusturDegisti.emit()

    @Slot()
    def olusturIptal(self):
        self._iptal.set()

    # ── Ayarlar ──
    @Slot(str, "QVariant")
    def ayarla(self, ad, deger):
        if hasattr(deger, "toVariant"):
            deger = deger.toVariant()
        if ad in ("klasor", "bitenKlasor", "izlenenKlasor", "ipSuzgec"):
            deger = yerel(deger)
        self._hata(self.m.ayarla, {ad: deger})
        self.ayarDegisti.emit()

    @Slot(result="QVariantList")
    def arabirimler(self):
        try:
            adlar = sorted(a for a in os.listdir("/sys/class/net") if a != "lo")
        except OSError:
            adlar = []
        secili = self.m.ayar["arabirim"]
        if secili and secili not in adlar:
            adlar.append(secili)
        return [{"ad": "Hepsi", "deger": ""}] + [{"ad": a + (" (VPN)" if a.startswith(("tun", "wg", "tap", "ppp", "proton", "nordlynx")) else ""), "deger": a} for a in adlar]

    otomatik = Property(bool, lambda s: os.path.exists(OTOMATIK), notify=ayarDegisti)

    @Slot(bool)
    def otomatikAyarla(self, acik):
        try:
            if acik:
                os.makedirs(os.path.dirname(OTOMATIK), exist_ok=True)
                with open(OTOMATIK, "w", encoding="utf-8") as f:
                    f.write("[Desktop Entry]\nType=Application\nName=Torrent\nExec=angora-torrent --gizli\nIcon=angora-torrent\nTryExec=angora-torrent\n")
            elif os.path.exists(OTOMATIK):
                os.unlink(OTOMATIK)
        except OSError as e:
            self.bilgi.emit("Ayarlanamadı", e.strerror or "")
        self.ayarDegisti.emit()

    # ── Masaüstü ──
    def _bildir(self, baslik, metin, k=""):
        if not self.m.ayar["bildirim"]:
            return

        def is_():
            r = subprocess.run(["notify-send", "-a", "Torrent", "-i", "angora-torrent", "-h", "string:desktop-entry:angora-torrent"]
                               + (["-A", "default=Aç"] if k else []) + ["--", baslik, html.escape(metin)], capture_output=True, text=True)
            return r.stdout.strip() == "default"
        arka(is_, lambda tik: self.klasorunuAc(k) if tik and k in self.m.h else None)

    def _uyku(self, iniyor):
        """İndirme sürerken bilgisayar kendiliğinden uyumaz. Süreç boruya bağlıdır: uygulama çökerse engel de kalkar."""
        if iniyor:
            self._son_inis = time.monotonic()         # hız bir an sıfıra düşünce engel kalkıp yeniden kurulmasın
        istenen = self.m.ayar["uyanik"] and not self._kapandi and time.monotonic() - self._son_inis < 90
        if istenen and self._engel is None:
            try:
                self._engel = subprocess.Popen(["systemd-inhibit", "--what=sleep:idle", "--who=Torrent", "--why=İndirme sürüyor", "--mode=block", "cat"],
                                               stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                self._engel = False
        elif not istenen and self._engel:
            self._engel.stdin.close()
            self._engel.wait(3)
            self._engel = None

    @Slot(result=bool)
    def arkaplandaKal(self):
        """Pencere kapanırken: süren iş varsa ve ayar açıksa True (pencere gizlenir)."""
        if not (self.m.ayar["arkaplan"] and self._ozet.get("etkin")):
            return False
        if not getattr(self, "_soylendi", False):
            self._soylendi = True
            self._bildir("Torrent arka planda sürüyor", "Pencereyi açmak için simgesine tıklayın. Tamamen kapatmak için menüden Çık'ı seçin.")
        return True

    @Slot()
    def cik(self):
        """quit() önce pencereleri kapatmayı dener; pencere arka plana gizlendiği için çıkış iptal olurdu. exit() doğrudan biter."""
        QGuiApplication.exit(0)

    def kapat(self):
        if not self._kapandi:
            self._kapandi = True
            self._saat.stop()
            self._uyku(False)
            for w in QGuiApplication.allWindows():               # kayıt birkaç saniye sürebilir: pencere donuk kalmasın
                w.hide()
            QGuiApplication.processEvents()
            self.m.kapat()
