"""Uzak Masaüstü arka ucu: kayıtlı bağlantılar, istemci süreçleri, keşif ve KRDP sunucusu. QML'de 'Uzak'.
  ~/.config/angora/uzak/baglantilar.json (0600) → bağlantılar (parola YOK; parolalar anahtarlıkta, uzak_anahtar.py)
Bağlantılar dış istemcilerle açılır (FreeRDP 3, remote-viewer/TigerVNC, ssh); her oturum bir QProcess'tir ve
çıkış kodu + çıktısından sade Türkçe hata iletisi üretilir (uzak_protokol.py)."""
import json
import os
import secrets
import shutil
import time

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess, QProcessEnvironment, QTimer, QUrl

from .araclar import AYAR_DIZINI
from .servis import arka, cocuk_ortami
from . import uzak_protokol as P
from . import uzak_anahtar as A
from . import uzak_kesif as K
from . import uzak_sunucu as S

DIZIN = os.path.join(AYAR_DIZINI, "uzak")
DOSYA = os.path.join(DIZIN, "baglantilar.json")
_BURASI = os.path.dirname(os.path.abspath(__file__))
# Simgeler ve yardımcılar uygulamayla gelir (simge temasına bağlı kalmaz; Windows'ta geliştirirken de görünür):
# geliştirme ağacında desktop/simgeler/uzak ve desktop/bin, kurulu sistemde /usr/share/angora/uzak ve /usr/lib/angora.
_YEREL_SIMGE = os.path.normpath(os.path.join(_BURASI, "..", "simgeler", "uzak"))
SIMGE_DIZINI = _YEREL_SIMGE if os.path.isdir(_YEREL_SIMGE) else "/usr/share/angora/uzak"
_YEREL_ASKPASS = os.path.normpath(os.path.join(_BURASI, "..", "bin", "angora-uzak-askpass"))
ASKPASS = "/usr/lib/angora/angora-uzak-askpass" if os.path.isfile("/usr/lib/angora/angora-uzak-askpass") else _YEREL_ASKPASS
BAGLI_SAYILMA = 4000          # ms: istemci bu kadar süre açık kaldıysa "bağlı" say
GUNLUK_SINIRI = 24000         # karakter: oturum başına saklanan istemci çıktısı (parola içermez; argümanlar stdin'den gider)


def simge_url(ad):
    return QUrl.fromLocalFile(os.path.join(SIMGE_DIZINI, ad + ".svg")).toString()


def _guvenli_yaz(yol, veri):
    os.makedirs(os.path.dirname(yol), mode=0o700, exist_ok=True)
    gecici = yol + ".yeni"
    fd = os.open(gecici, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(veri, f, ensure_ascii=False, indent=1)
    try:
        os.chmod(gecici, 0o600)
    except OSError:
        pass
    os.replace(gecici, yol)


class UzakArka(QObject):
    degisti = Signal()
    etkinDegisti = Signal()
    kesifDegisti = Signal()
    sunucuDegisti = Signal()
    istemcilerDegisti = Signal()
    bildirim = Signal(str, str, str)                  # tür (bilgi|basari|hata), başlık, metin
    kimlikGerekli = Signal(str, str)                  # bağlantı kimliği, hata iletisi ("" ilk sorma)
    sertifikaSorusu = Signal(str, str, str, str)      # kimlik, başlık, metin, parmak izi
    hataOlustu = Signal(str, str, str)                # kimlik, başlık, metin
    _taramaIlerledi = Signal(float, int)
    _taramaBitti = Signal("QVariantList", bool)

    def __init__(self):
        super().__init__()
        self._liste = []
        self._etkin = {}           # kimlik → {"durum": "baglaniyor"|"bagli", "surec": QProcess, "baslangic": t, "cikti": str}
        self._gunluk = {}          # kimlik → son oturumun çıktısı
        self._bulunan_mdns, self._bulunan_tarama = [], []
        self._mdns_araniyor = False
        self._tarayici = None
        self._tarama_orani = 0.0
        self._sunucu = {"kurulu": False, "calisiyor": False, "otomatik": False, "kullanici": "", "port": 3389,
                        "makine": "", "adresler": [], "systemd": False, "anahtarlik": False, "yukleniyor": True}
        self._istemciler = {}
        self._taramaIlerledi.connect(self._tarama_ilerleme)
        self._taramaBitti.connect(self._tarama_bitti)
        self._yukle()
        self._istemcileri_bul()
        QTimer.singleShot(300, self.sunucuYenile)
        QTimer.singleShot(600, self.kesfet)

    # ── Kayıt ───────────────────────────────────────────────────
    def _yukle(self):
        try:
            with open(DOSYA, encoding="utf-8") as f:
                self._liste = [b for b in json.load(f).get("baglantilar", []) if isinstance(b, dict) and b.get("id")]
        except (OSError, ValueError, AttributeError):
            self._liste = []

    def _kaydet(self):
        try:
            _guvenli_yaz(DOSYA, {"surum": 1, "baglantilar": self._liste})
        except OSError as e:
            self.bildirim.emit("hata", "Bağlantılar kaydedilemedi", str(e))
        self.degisti.emit()

    def _bul(self, kimlik):
        for b in self._liste:
            if b["id"] == kimlik:
                return b
        return None

    def _zenginlestir(self, b):
        p = P.PROTOKOL.get(b.get("protokol"), P.PROTOKOL["rdp"])
        d = dict(b)
        d["ayar"] = P._ayar(b)
        isletim = b.get("isletim") or ""
        d.update(adresYazi=P.gosterim_adresi(b), logo=simge_url(P.simge_adi(p["kimlik"], isletim)), renk=p["renk"], protokolAd=p["ad"],
                 dostAd=P.dost_ad(p["kimlik"], isletim), isletim=isletim, isletimAd=P.ISLETIMLER.get(isletim, ""),
                 portYazi=str(P.port_al(b)), sik=bool(b.get("sik")), hizli=bool(b.get("hizli")), son=int(b.get("son") or 0),
                 grup=b.get("grup") or "", parolaKayitli=bool(b.get("parolaKayitli")))
        return d

    def _baglantilar(self):
        l = [self._zenginlestir(b) for b in self._liste]
        l.sort(key=lambda b: (b["ad"] or b["adres"]).lower())
        return l

    def _gruplar(self):
        say = {}
        for b in self._liste:
            if b.get("grup") and not b.get("hizli"):
                say[b["grup"]] = say.get(b["grup"], 0) + 1
        return [{"ad": g, "sayi": n} for g, n in sorted(say.items(), key=lambda x: x[0].lower())]

    baglantilar = Property("QVariantList", _baglantilar, notify=degisti)
    gruplar = Property("QVariantList", _gruplar, notify=degisti)

    # ── İstemciler ─────────────────────────────────────────────
    def _istemcileri_bul(self):
        rdp = P.istemci_bul(P.RDP_ISTEMCILERI)
        vnc = P.istemci_bul(P.VNC_ISTEMCILERI)
        spice = ("remote-viewer", shutil.which("remote-viewer") or "")
        ssh = ("ssh", shutil.which("ssh") or "") if P.terminal_bul() else ("", "")
        self._istemciler = {"rdp": rdp, "vnc": vnc, "spice": spice, "ssh": ssh, "x2go": P.istemci_bul(P.X2GO_ISTEMCILERI)}
        self.istemcilerDegisti.emit()

    def _protokoller(self):
        l = []
        for p in P.PROTOKOLLER:
            tur, yol = self._istemciler.get(p["kimlik"], ("", ""))
            d = dict(p)
            d.update(logo=simge_url(p["kimlik"]), kurulu=bool(yol), istemci=os.path.basename(yol) if yol else "",
                     kurulum="sudo apt install " + {"rdp": "freerdp3-sdl", "vnc": "virt-viewer tigervnc-viewer",
                                                    "spice": "virt-viewer", "ssh": "openssh-client",
                                                    "x2go": "pyhoca-cli"}[p["kimlik"]])
            l.append(d)
        return l

    protokoller = Property("QVariantList", _protokoller, notify=istemcilerDegisti)
    anahtarlikVar = Property(bool, lambda s: A.var(), constant=True)
    mdnsVar = Property(bool, lambda s: K.avahi_var(), constant=True)
    sshAnahtarlari = Property("QVariantList", lambda s: P.ssh_anahtarlari(), notify=istemcilerDegisti)

    @Slot()
    def istemcileriYenile(self):
        self._istemcileri_bul()

    # ── Düzenleme ──────────────────────────────────────────────
    @Slot(str, result="QVariantMap")
    def baglanti(self, kimlik):
        b = self._bul(kimlik)
        return self._zenginlestir(b) if b else {}

    @Slot(str, result="QVariantMap")
    def varsayilanAyar(self, protokol):
        return dict(P.VARSAYILAN_AYAR.get(protokol, {}))

    @Slot(str, str, result="QVariantMap")
    def adresCoz(self, metin, varsayilan):
        return P.adres_coz(metin, varsayilan or "rdp")

    @Slot("QVariantMap", result=str)
    def dogrula(self, b):
        """Kaydetmeden önce denetim: boş dize = geçerli, değilse kullanıcıya gösterilecek ileti."""
        if not P.adres_gecerli((b.get("adres") or "").strip()):
            return "Geçerli bir bilgisayar adı ya da IP adresi yazın."
        for alan in ("kullanici", "alan", "ad", "grup"):
            if not P.alan_gecerli(b.get(alan) or ""):
                return "Alanlar satır sonu içeremez ve “-” ile başlayamaz."
        try:
            port = int(b.get("port") or 0)
        except (TypeError, ValueError):
            return "Bağlantı noktası bir sayı olmalı."
        if not 0 <= port <= 65535:
            return "Bağlantı noktası 1 ile 65535 arasında olmalı."
        return ""

    @Slot("QVariantMap", str, bool, str, result=str)
    def kaydet(self, veri, parola, parolaKaydet, gecitParola):
        """Bağlantıyı ekler/günceller; kimliğini döner. parola boş ve parolaKaydet açıksa mevcut kayıtlı parola korunur."""
        if self.dogrula(veri):
            return ""
        kimlik = veri.get("id") or ""
        b = self._bul(kimlik) if kimlik else None
        if b is None:
            kimlik = secrets.token_hex(6)
            b = {"id": kimlik, "olusturma": P.simdi(), "son": 0}
            self._liste.append(b)
        protokol = veri.get("protokol")
        if protokol not in P.PROTOKOL:      # "otomatik": bilgisayarın kabul ettiği türü yokla (en çok ~1 sn)
            y = K.yokla((veri.get("adres") or "").strip())
            protokol = y["protokol"]
            if y["isletim"] and not b.get("isletim"):
                b["isletim"] = y["isletim"]
        if veri.get("isletim") in P.ISLETIMLER:
            b["isletim"] = veri["isletim"]
        varsayilan = P.VARSAYILAN_AYAR.get(protokol, {})
        ayar = {k: (veri.get("ayar") or {}).get(k, v) for k, v in varsayilan.items()}
        b.update(protokol=protokol, adres=(veri.get("adres") or "").strip(), port=int(veri.get("port") or 0),
                 kullanici=(veri.get("kullanici") or "").strip(), alan=(veri.get("alan") or "").strip(),
                 ad=(veri.get("ad") or "").strip() or (veri.get("adres") or "").strip(), grup=(veri.get("grup") or "").strip(),
                 sik=bool(veri.get("sik")), notlar=veri.get("notlar") or "", ayar=ayar, hizli=False)
        if not parolaKaydet:
            if b.get("parolaKayitli"):
                arka(lambda: A.sil(kimlik))
            b["parolaKayitli"] = False
        elif parola or gecitParola:
            etiket = "Uzak Masaüstü: " + (b["ad"] or b["adres"])
            b["parolaKayitli"] = True

            def sakla(p=parola, g=gecitParola):
                ok = True
                if p:
                    ok = A.kaydet(kimlik, "parola", p, etiket) and ok
                if g:
                    ok = A.kaydet(kimlik, "gecit", g, etiket + " (ağ geçidi)") and ok
                return ok
            arka(sakla, lambda ok: ok or self._anahtarlik_hatasi(kimlik))
        self._kaydet()
        return kimlik

    def _anahtarlik_hatasi(self, kimlik):
        b = self._bul(kimlik)
        if b:
            b["parolaKayitli"] = False
            self._kaydet()
        self.bildirim.emit("hata", "Parola kaydedilemedi",
                           "Anahtarlık kullanılamıyor ya da kilitli. Parola bu kez kullanılacak ama saklanmayacak.")

    @Slot(str)
    def sil(self, kimlik):
        b = self._bul(kimlik)
        if not b:
            return
        self._liste.remove(b)
        if b.get("parolaKayitli"):
            arka(lambda: A.sil(kimlik))
        self._kaydet()

    @Slot(str, result=str)
    def cogalt(self, kimlik):
        b = self._bul(kimlik)
        if not b:
            return ""
        y = json.loads(json.dumps(b))
        y.update(id=secrets.token_hex(6), ad=(b.get("ad") or b["adres"]) + " kopyası", son=0, parolaKayitli=False,
                 olusturma=P.simdi(), hizli=False)
        self._liste.append(y)
        self._kaydet()
        return y["id"]

    @Slot(str)
    def sikDegistir(self, kimlik):
        b = self._bul(kimlik)
        if b:
            b["sik"] = not b.get("sik")
            if b["sik"]:
                b["hizli"] = False
            self._kaydet()

    @Slot(str)
    def parolayiUnut(self, kimlik):
        b = self._bul(kimlik)
        if b:
            b["parolaKayitli"] = False
            arka(lambda: A.sil(kimlik))
            self._kaydet()
            self.bildirim.emit("bilgi", "Kayıtlı parola silindi", b.get("ad") or b["adres"])

    @Slot(str)
    def gecmistenKaldir(self, kimlik):
        b = self._bul(kimlik)
        if not b:
            return
        if b.get("hizli"):
            self.sil(kimlik)
        else:
            b["son"] = 0
            self._kaydet()

    # ── Bağlanma ───────────────────────────────────────────────
    @Slot(str, str, result=str)
    def hizliBaglan(self, metin, protokol):
        """protokol "otomatik" (ya da boş) ve adreste önek/port yoksa: önce kayıtlı bağlantılara bakılır, yoksa
        bilgisayarın hangi uzak bağlantı türünü kabul ettiği arka planda yoklanır (RDP → VNC → SSH)."""
        otomatik = protokol in ("", "otomatik")
        c = P.adres_coz(metin, "rdp" if otomatik else protokol)
        if not P.adres_gecerli(c["adres"]) or not P.alan_gecerli(c["kullanici"]) or not P.alan_gecerli(c["alan"]):
            self.bildirim.emit("hata", "Adres anlaşılamadı", "Bilgisayar adını ya da IP adresini denetleyin (örn. 192.168.1.20).")
            return ""
        if otomatik and not c["kesin"]:
            for b in sorted(self._liste, key=lambda x: -(x.get("son") or 0)):
                if b["adres"].lower() == c["adres"].lower() and (not c["kullanici"] or (b.get("kullanici") or "").lower() == c["kullanici"].lower()):
                    self.baglan(b["id"])
                    return b["id"]
            self.bildirim.emit("bilgi", c["adres"] + " aranıyor…", "")
            arka(lambda: K.yokla(c["adres"]),
                 lambda y: self._hizli_olustur(dict(c, protokol=(y or {}).get("protokol") or "rdp", isletim=(y or {}).get("isletim") or "")))
            return "aranıyor"
        anahtar = (c["protokol"], c["adres"].lower(), P.port_al(c), c["kullanici"].lower())
        for b in self._liste:
            if (b["protokol"], b["adres"].lower(), P.port_al(b), (b.get("kullanici") or "").lower()) == anahtar or \
               (not c["kullanici"] and (b["protokol"], b["adres"].lower(), P.port_al(b)) == anahtar[:3]):
                self.baglan(b["id"])
                return b["id"]
        return self._hizli_olustur(c)

    def _hizli_olustur(self, c):
        if not c.get("isletim"):        # ağda bulunanlardan biriyse türünü oradan al
            for s in self._bulunan_mdns + self._bulunan_tarama:
                if s.get("isletim") and c["adres"].lower() in (s["adres"].lower(), (s.get("makine") or "").lower().rstrip(".")):
                    c = dict(c, isletim=s["isletim"])
                    break
        kimlik = secrets.token_hex(6)
        self._liste.append({"id": kimlik, "protokol": c["protokol"], "adres": c["adres"], "port": c["port"],
                            "kullanici": c["kullanici"], "alan": c["alan"], "ad": c["adres"], "grup": "", "sik": False,
                            "hizli": True, "son": 0, "olusturma": P.simdi(), "ayar": dict(P.VARSAYILAN_AYAR[c["protokol"]]),
                            "isletim": c.get("isletim") or ""})
        self._kaydet()
        self.baglan(kimlik)
        return kimlik

    @Slot(str)
    def baglan(self, kimlik):
        b = self._bul(kimlik)
        if not b:
            return
        if kimlik in self._etkin:
            self.bildirim.emit("bilgi", (b.get("ad") or b["adres"]) + " zaten açık", "Oturum penceresi görev çubuğunda.")
            return
        p = P.PROTOKOL.get(b["protokol"])
        if not p:
            return
        if not self._istemciler.get(b["protokol"], ("", ""))[1]:
            self._istemcileri_bul()
        if not self._istemciler.get(b["protokol"], ("", ""))[1]:
            pr = {x["kimlik"]: x for x in self._protokoller()}[b["protokol"]]
            self.hataOlustu.emit(kimlik, p["uzunAd"] + " istemcisi kurulu değil",
                                 "Bağlanmak için gerekli program bulunamadı. Mağaza'dan ya da terminalde şu komutla kurun:\n" + pr["kurulum"])
            return
        if b.get("parolaKayitli") and b["protokol"] != "ssh":
            def oku():
                return A.oku(kimlik, "parola") or "", A.oku(kimlik, "gecit") or ""
            arka(oku, lambda s: self._parolayla_baglan(kimlik, *(s or ("", ""))))
        else:
            self._parolayla_baglan(kimlik, "", "")

    def _parolayla_baglan(self, kimlik, parola, gecit):
        b = self._bul(kimlik)
        if not b:
            return
        if b["protokol"] in ("rdp", "x2go") and not parola and not (b["protokol"] == "x2go" and P._ayar(b).get("anahtar")):
            self.kimlikGerekli.emit(kimlik, "")           # mstsc gibi: önce kimlik bilgilerini sor
            return
        self._baslat(b, parola, gecit)

    @Slot(str, str, str, str, bool)
    def kimlikleBaglan(self, kimlik, kullanici, alan, parola, kaydet):
        b = self._bul(kimlik)
        if not b or not P.alan_gecerli(kullanici) or not P.alan_gecerli(alan) or "\n" in parola:
            return
        if "\\" in kullanici and not alan:
            alan, kullanici = kullanici.split("\\", 1)
        b["kullanici"], b["alan"] = kullanici.strip(), alan.strip()
        if kaydet and parola:
            b["parolaKayitli"] = True
            if b.get("hizli"):
                b["hizli"] = False                        # parolası saklanan bağlantı kalıcı olur
            etiket = "Uzak Masaüstü: " + (b.get("ad") or b["adres"])
            arka(lambda: A.kaydet(kimlik, "parola", parola, etiket), lambda ok: ok or self._anahtarlik_hatasi(kimlik))
        elif not kaydet and b.get("parolaKayitli"):
            b["parolaKayitli"] = False
            arka(lambda: A.sil(kimlik, "parola"))
        self._kaydet()
        a = P._ayar(b)
        if a.get("gecit") and not a.get("gecitAyni") and b.get("parolaKayitli"):
            arka(lambda: A.oku(kimlik, "gecit") or "", lambda g: self._baslat(b, parola, g or ""))
        else:
            self._baslat(b, parola, "")

    def _ortam(self, ek=None):
        o = QProcessEnvironment()
        for k, v in cocuk_ortami().items():
            o.insert(k, v)
        for k, v in (ek or {}).items():
            o.insert(k, v)
        return o

    def _baslat(self, b, parola, gecit):
        kimlik = b["id"]
        tur, yol = self._istemciler.get(b["protokol"], ("", ""))
        a = P._ayar(b)
        b["son"] = P.simdi()
        self._kaydet()
        if b["protokol"] == "ssh":
            self._ssh_ac(b)
            return
        surec = QProcess(self)
        surec.setProcessChannelMode(QProcess.MergedChannels)
        girdi = None
        ek = {}
        if b["protokol"] == "rdp":
            tur, yol = P.istemci_bul(P.RDP_ISTEMCILERI, a.get("istemci", "otomatik"))
            argumanlar = ["/args-from:stdin"]
            girdi = "\n".join(P.rdp_argumanlari(b, parola, gecit, tur)) + "\n"
            ek = P.rdp_ortami(tur)
        elif b["protokol"] == "vnc":
            tur, yol = P.istemci_bul(P.VNC_ISTEMCILERI, a.get("istemci", "otomatik"))
            if tur == "remote-viewer":
                argumanlar = [P.vv_dosyasi(b, parola, "vnc")]
            else:
                argumanlar = P.tigervnc_argumanlari(b)
                if parola:
                    ek["VNC_PASSWORD"] = parola        # TigerVNC kimlik bilgisini ortamdan okur (argv'de görünmez)
                if b.get("kullanici"):
                    ek["VNC_USERNAME"] = b["kullanici"]
        elif b["protokol"] == "x2go":
            argumanlar, girdi = P.x2go_komutu(b, parola)
        else:   # spice
            argumanlar = [P.vv_dosyasi(b, parola, "spice")]
        if not yol:
            self.hataOlustu.emit(kimlik, "İstemci bulunamadı", "Seçilen istemci programı kurulu değil.")
            return
        surec.setProcessEnvironment(self._ortam(ek))
        surec.setProgram(yol)
        surec.setArguments(argumanlar)
        kayit = {"durum": "baglaniyor", "surec": surec, "baslangic": time.time(), "cikti": "", "protokol": b["protokol"],
                 "istemci": os.path.basename(yol), "vv": argumanlar[0] if argumanlar and argumanlar[0].endswith(".vv") else ""}
        self._etkin[kimlik] = kayit
        surec.readyReadStandardOutput.connect(lambda k=kimlik: self._cikti_oku(k))
        surec.finished.connect(lambda kod, durum, k=kimlik: self._bitti(k, kod))
        surec.errorOccurred.connect(lambda hata, k=kimlik: self._surec_hatasi(k, hata))
        surec.start()
        if girdi is not None:
            surec.write(girdi.encode("utf-8"))
        surec.closeWriteChannel()                          # FreeRDP stdin sonunu görünce argümanları işler
        QTimer.singleShot(BAGLI_SAYILMA, lambda k=kimlik, s=surec: self._bagli_say(k, s))
        self.etkinDegisti.emit()

    def _ssh_ac(self, b):
        t = P.terminal_bul()
        if not t:
            self.hataOlustu.emit(b["id"], "Terminal bulunamadı", "SSH bağlantısı için bir terminal uygulaması (Konsol) gerekli.")
            return
        ssh = P.ssh_argumanlari(b)
        # Terminal (kgx) tek örnekli olabilir: ortam değişkenleri komutun içinde "env" ile verilir. Parola argümanda değil:
        # askpass yardımcısı yalnızca bağlantı kimliğini alır ve parolayı anahtarlıktan kendisi okur.
        if b.get("parolaKayitli") and os.path.isfile(ASKPASS):
            ssh = ["env", "SSH_ASKPASS=" + ASKPASS, "SSH_ASKPASS_REQUIRE=force", "ANGORA_UZAK_KIMLIK=" + b["id"]] + ssh
        ok = QProcess.startDetached(t[0], t[1:] + ssh)
        ok = ok[0] if isinstance(ok, tuple) else ok
        if ok:
            self.bildirim.emit("basari", "Terminalde açılıyor", P.gosterim_adresi(b))
        else:
            self.hataOlustu.emit(b["id"], "Terminal açılamadı", t[0] + " başlatılamadı.")

    def _bagli_say(self, kimlik, surec):
        e = self._etkin.get(kimlik)
        if e and e["surec"] is surec and surec.state() == QProcess.Running:
            e["durum"] = "bagli"
            self.etkinDegisti.emit()

    def _cikti_oku(self, kimlik):
        e = self._etkin.get(kimlik)
        if not e:
            return
        e["cikti"] = (e["cikti"] + bytes(e["surec"].readAllStandardOutput()).decode("utf-8", "replace"))[-GUNLUK_SINIRI:]

    def _surec_hatasi(self, kimlik, hata):
        if hata == QProcess.FailedToStart:
            e = self._etkin.pop(kimlik, None)
            if e:
                self._vv_temizle(e)
                e["surec"].deleteLater()
            self.hataOlustu.emit(kimlik, "İstemci başlatılamadı", "Bağlantı programı çalıştırılamadı.")
            self.etkinDegisti.emit()

    def _vv_temizle(self, e):
        if e.get("vv"):
            try:
                os.remove(e["vv"])        # remote-viewer okuyunca kendisi siler; okuyamadan kapandıysa biz sileriz
            except OSError:
                pass

    def _bitti(self, kimlik, kod):
        e = self._etkin.pop(kimlik, None)
        if not e:
            return
        self._cikti_oku_son(e)
        self._vv_temizle(e)
        sure = time.time() - e["baslangic"]
        self._gunluk[kimlik] = e["cikti"]
        e["surec"].deleteLater()
        self.etkinDegisti.emit()
        b = self._bul(kimlik)
        ad = (b.get("ad") or b["adres"]) if b else ""
        if e.get("kesildi"):
            return
        coz = {"rdp": P.rdp_hata_coz, "x2go": P.x2go_hata_coz}.get(e["protokol"], P.vnc_hata_coz)
        sonuc = coz(e["cikti"], kod, sure)
        if sonuc["tur"] == "normal":
            if sure > 2:
                self.bildirim.emit("bilgi", ad + " ile bağlantı kapandı", sonuc["baslik"] if sonuc["baslik"] != "Bağlantı kapandı" else "")
        elif sonuc["tur"] == "kimlik" and e["protokol"] in ("rdp", "x2go"):
            self.kimlikGerekli.emit(kimlik, sonuc["baslik"] + ". " + sonuc["metin"])
        elif sonuc["tur"] == "sertifika":
            self.sertifikaSorusu.emit(kimlik, sonuc["baslik"], sonuc["metin"], sonuc["parmakIzi"])
        else:
            self.hataOlustu.emit(kimlik, sonuc["baslik"], sonuc["metin"])

    def _cikti_oku_son(self, e):
        try:
            kalan = bytes(e["surec"].readAllStandardOutput()).decode("utf-8", "replace")
            e["cikti"] = (e["cikti"] + kalan)[-GUNLUK_SINIRI:]
        except RuntimeError:
            pass

    @Slot(str)
    def baglantiyiKes(self, kimlik):
        e = self._etkin.get(kimlik)
        if e:
            e["kesildi"] = True
            e["surec"].terminate()
            QTimer.singleShot(3000, lambda s=e["surec"]: self._zorla_kapat(s))

    def _zorla_kapat(self, surec):
        try:
            if surec.state() != QProcess.NotRunning:
                surec.kill()
        except RuntimeError:          # süreç zaten bitti ve silindi
            pass

    @Slot(str)
    def sertifikayiKabulEt(self, kimlik):
        b = self._bul(kimlik)
        if b:
            P.freerdp_sertifikayi_unut(b["adres"], P.port_al(b))
            self.baglan(kimlik)

    @Slot(str, result=str)
    def gunluk(self, kimlik):
        return self._gunluk.get(kimlik, "")

    def _etkinler(self):
        return {k: e["durum"] for k, e in self._etkin.items()}

    etkinler = Property("QVariantMap", _etkinler, notify=etkinDegisti)
    etkinSayisi = Property(int, lambda s: len(s._etkin), notify=etkinDegisti)

    @Slot()
    def hepsiniKapat(self):
        for k in list(self._etkin):
            self.baglantiyiKes(k)

    # ── .rdp dosyaları ve komut satırı ─────────────────────────
    @Slot(str, result=str)
    def iceAktar(self, yol):
        yol = QUrl(yol).toLocalFile() if yol.startswith("file:") else yol
        try:
            veri = P.rdp_dosyasi_coz(yol)
        except (OSError, ValueError) as e:
            self.bildirim.emit("hata", ".rdp dosyası okunamadı", str(e))
            return ""
        if self.dogrula(veri):
            self.bildirim.emit("hata", ".rdp dosyası okunamadı", "Dosyada geçerli bir bilgisayar adresi yok.")
            return ""
        for b in self._liste:     # aynı dosya ikinci kez açıldıysa mevcut kaydı kullan
            if b["protokol"] == "rdp" and b["adres"].lower() == veri["adres"].lower() and P.port_al(b) == P.port_al(veri) \
               and (b.get("kullanici") or "") == veri["kullanici"]:
                return b["id"]
        return self.kaydet(veri, "", False, "")

    @Slot(str, str, result=bool)
    def disaAktar(self, kimlik, yol):
        b = self._bul(kimlik)
        yol = QUrl(yol).toLocalFile() if yol.startswith("file:") else yol
        if not b or b["protokol"] != "rdp":
            return False
        if not yol.lower().endswith(".rdp"):
            yol += ".rdp"
        try:
            P.rdp_dosyasi_yaz(b, yol)
        except OSError as e:
            self.bildirim.emit("hata", "Dışa aktarılamadı", str(e))
            return False
        self.bildirim.emit("basari", "Dışa aktarıldı", os.path.basename(yol) + " (parola dosyaya yazılmaz)")
        return True

    @Slot("QStringList", result=str)
    def argumanlariIsle(self, argumanlar):
        """.rdp dosyası (çift tıklama) → içe aktar ve bağlan; rdp:// vnc:// ssh:// spice:// adresi → hızlı bağlan."""
        son = ""
        for a in argumanlar:
            if not a or a.startswith("--"):
                continue
            yerel = QUrl(a).toLocalFile() if a.startswith("file:") else a
            if yerel.lower().endswith(".rdp") and os.path.isfile(yerel):
                son = self.iceAktar(yerel)
                if son:
                    self.baglan(son)
            elif "://" in a:
                son = self.hizliBaglan(a, "rdp")
        return son

    # ── Keşif ──────────────────────────────────────────────────
    def _bulunanlar(self):
        kayitli = {(b["protokol"], b["adres"].lower(), P.port_al(b)) for b in self._liste if not b.get("hizli")}
        mdns_tur = {s["adres"]: s.get("isletim") for s in self._bulunan_mdns if s.get("isletim")}
        gorulen, l = set(), []
        for s in self._bulunan_mdns + self._bulunan_tarama:
            anahtar = (s["protokol"], s["adres"].lower(), s["port"])
            if anahtar in gorulen:
                continue
            gorulen.add(anahtar)
            d = dict(s)
            isletim = mdns_tur.get(s["adres"]) or s.get("isletim") or ""    # mDNS bilgisi tarama tahmininden güvenilir
            d.update(isletim=isletim, isletimAd=P.ISLETIMLER.get(isletim, ""), logo=simge_url(P.simge_adi(s["protokol"], isletim)),
                     protokolAd=P.PROTOKOL[s["protokol"]]["ad"], dostAd=P.dost_ad(s["protokol"], isletim),
                     renk=P.PROTOKOL[s["protokol"]]["renk"], kayitli=anahtar in kayitli,
                     adresYazi=P.gosterim_adresi({"protokol": s["protokol"], "adres": s["adres"], "port": s["port"]}))
            l.append(d)
        return l

    bulunanlar = Property("QVariantList", _bulunanlar, notify=kesifDegisti)
    mdnsAraniyor = Property(bool, lambda s: s._mdns_araniyor, notify=kesifDegisti)
    taraniyor = Property(bool, lambda s: s._tarayici is not None, notify=kesifDegisti)
    taramaOrani = Property(float, lambda s: s._tarama_orani, notify=kesifDegisti)

    @Slot()
    def kesfet(self):
        if self._mdns_araniyor or not K.avahi_var():
            return
        self._mdns_araniyor = True
        self.kesifDegisti.emit()

        def bitti(l):
            self._bulunan_mdns = l or []
            self._mdns_araniyor = False
            self._isletimleri_isle(self._bulunan_mdns)
            self.kesifDegisti.emit()
        arka(K.mdns_ara, bitti)

    def _isletimleri_isle(self, bulunanlar):
        """Keşifte türü anlaşılan bilgisayarları kayıtlı bağlantılarla eşleştirir (adres ya da .local adı)."""
        tur = {}
        for s in bulunanlar:
            if s.get("isletim"):
                for a in (s["adres"], (s.get("makine") or "").rstrip(".")):
                    if a:
                        tur[a.lower()] = s["isletim"]
        degisti = False
        for b in self._liste:
            t = tur.get((b.get("adres") or "").lower().rstrip("."))
            if t and b.get("isletim") != t:
                b["isletim"] = t
                degisti = True
        if degisti:
            self._kaydet()

    @Slot()
    def aglariTara(self):
        if self._tarayici:
            return
        self._tarama_orani = 0.0
        self._tarayici = K.Tarayici(lambda o, n: self._taramaIlerledi.emit(o, n),
                                    lambda l, iptal: self._taramaBitti.emit(l, iptal))
        self._tarayici.baslat()
        self.kesifDegisti.emit()

    @Slot()
    def taramayiDurdur(self):
        if self._tarayici:
            self._tarayici.iptal()

    @Slot(float, int)
    def _tarama_ilerleme(self, oran, sayi):
        self._tarama_orani = oran
        self.kesifDegisti.emit()

    @Slot("QVariantList", bool)
    def _tarama_bitti(self, liste, iptal):
        self._tarayici = None
        self._bulunan_tarama = list(liste)
        self._isletimleri_isle([x for x in liste if not any(x["adres"] == m["adres"] for m in self._bulunan_mdns)])
        self._tarama_orani = 1.0
        self.kesifDegisti.emit()
        n = len({s["adres"] for s in liste})
        self.bildirim.emit("bilgi", "Tarama durduruldu" if iptal else "Tarama tamamlandı",
                           ("%d bilgisayar bulundu" % n) if n else "Uzak bağlantı kabul eden bilgisayar bulunamadı")

    def _bulunani_al(self, sira):
        l = self._bulunanlar()
        return l[sira] if 0 <= sira < len(l) else None

    @Slot(int, result=str)
    def bulunaniKaydet(self, sira):
        s = self._bulunani_al(sira)
        if not s:
            return ""
        p = P.PROTOKOL[s["protokol"]]
        ad = s["ad"] if s["kaynak"] == "mdns" else (s["makine"].split(".")[0] if s["makine"] else s["adres"])
        k = self.kaydet({"protokol": s["protokol"], "adres": s["makine"].rstrip(".") if s["kaynak"] == "mdns" and s["makine"] else s["adres"],
                         "port": 0 if s["port"] == p["port"] else s["port"], "ad": ad, "kullanici": "", "alan": "", "grup": "",
                         "isletim": s.get("isletim") or ""},
                        "", False, "")
        self.kesifDegisti.emit()
        return k

    # ── Bu bilgisayar (KRDP sunucusu) ──────────────────────────
    sunucu = Property("QVariantMap", lambda s: s._sunucu, notify=sunucuDegisti)

    @Slot()
    def sunucuYenile(self):
        def bitti(d):
            if d:
                self._sunucu = dict(d, yukleniyor=False)
                self.sunucuDegisti.emit()
        arka(S.durum, bitti)

    def _sunucu_islem(self, is_, basari_baslik):
        self._sunucu = dict(self._sunucu, yukleniyor=True)
        self.sunucuDegisti.emit()

        def bitti(s):
            ok, ileti = s or (False, "Beklenmeyen hata")
            if not ok:
                self.bildirim.emit("hata", "Uzak bağlantı ayarlanamadı", ileti)
            elif basari_baslik:
                self.bildirim.emit("basari", basari_baslik, "")
            self.sunucuYenile()
        arka(is_, bitti)

    @Slot(str, str, int, bool)
    def sunucuAc(self, kullanici, parola, port, otomatik):
        if not P.alan_gecerli(kullanici) or not kullanici.strip() or " " in kullanici.strip():
            self.bildirim.emit("hata", "Geçersiz kullanıcı adı", "Boşluk içermeyen bir kullanıcı adı yazın.")
            return
        self._sunucu_islem(lambda: S.ac(kullanici.strip(), parola, port or 3389, otomatik), "Uzaktan bağlanmaya izin verildi")

    @Slot()
    def sunucuKapat(self):
        self._sunucu_islem(S.kapat, "")

    @Slot(bool)
    def sunucuOtomatik(self, acik):
        self._sunucu_islem(lambda: S.otomatik_ayarla(acik), "")
