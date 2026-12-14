"""İnternet Hesapları: bulut ve depolama hesapları (rclone uzak uçları). QML'de 'Hesaplar'.
Sistem Ayarları → İnternet Hesapları ile Yedekleme uygulaması aynı katmanı kullanır:
  ~/.config/rclone/rclone.conf     → hesabın kendisi (rclone biçimi; başka araçlar da görür)
  ~/.config/angora/hesaplar.json   → Angora üst verisi: sağlayıcı, e-posta, açık özellikler (Dosyalar, Yedekleme)
İki uygulama ayrı süreçtir; dosyalar izlendiği için birinde eklenen hesap ötekinde de hemen görünür."""
import json
import os
import re
import shutil
import subprocess
import time
import urllib.request

from PySide6.QtCore import QObject, Signal, Slot, Property, QProcess, QProcessEnvironment, QFileSystemWatcher, QTimer

from .araclar import calistir, AYAR_DIZINI
from .servis import arka, cocuk_ortami

UST_VERI = os.path.join(AYAR_DIZINI, "hesaplar.json")
YEDEK_ISLER = os.path.join(AYAR_DIZINI, "yedek", "isler.json")
SYSTEMD = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "systemd", "user")
BULUT = os.path.expanduser("~/Bulut")
SIFRELI_ONEK = "angora-sifreli-"     # Yedekleme'nin şifreleme sarmalayıcıları: hesap olarak gösterilmez
AD_DESENI = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$")


def _alan(ad, etiket, tur="metin", **ek):
    d = {"ad": ad, "etiket": etiket, "tur": tur, "zorunlu": False, "ipucu": "", "varsayilan": ""}
    d.update(ek)
    return d


_S3_ANAHTAR = [_alan("access_key_id", "Erişim anahtarı", zorunlu=True),
               _alan("secret_access_key", "Gizli anahtar", "gizli", zorunlu=True)]

# kimlik: Angora'daki sağlayıcı; tip: rclone arka ucu (birden çok sağlayıcı aynı arka ucu paylaşabilir, örn. S3)
# yontem: oauth (tarayıcıda oturum) | form (bilgileri doğrudan yaz) | etkilesimli (form + rclone'un soruları, örn. 2FA)
# Alan türleri: parola → rclone obscure ile saklanır; gizli → düz saklanır (rclone öyle bekler) ama arayüzde maskelenir
# simge: MDI 7.4 kod noktası (0 ise harf rozeti); yedekleme: yedekleme hedefi olabilir mi
SAGLAYICILAR = [
    {"kimlik": "drive", "tip": "drive", "ad": "Google Drive", "aciklama": "Google hesabıyla giriş", "renk": "#1A73E8",
     "simge": 0xF02B6, "harf": "", "yontem": "oauth", "sabit": {"scope": "drive"}, "alanlar": [], "yedekleme": True, "grup": "Popüler"},
    {"kimlik": "gphotos", "tip": "google photos", "ad": "Google Fotoğraflar", "aciklama": "Fotoğraflarınızı görüntüleyin, indirin",
     "renk": "#EA4335", "simge": 0xF02F9, "harf": "", "yontem": "oauth", "sabit": {"read_only": "true"}, "alanlar": [],
     "yedekleme": False, "grup": "Popüler"},
    {"kimlik": "onedrive", "tip": "onedrive", "ad": "OneDrive", "aciklama": "Microsoft hesabıyla giriş", "renk": "#0078D4",
     "simge": 0xF03CA, "harf": "", "yontem": "oauth", "sabit": {}, "alanlar": [], "yedekleme": True, "grup": "Popüler"},
    {"kimlik": "dropbox", "tip": "dropbox", "ad": "Dropbox", "aciklama": "Dropbox hesabıyla giriş", "renk": "#0061FE",
     "simge": 0xF01E3, "harf": "", "yontem": "oauth", "sabit": {}, "alanlar": [], "yedekleme": True, "grup": "Popüler"},
    {"kimlik": "icloud", "tip": "iclouddrive", "ad": "iCloud Drive", "aciklama": "Apple hesabıyla giriş", "renk": "#3693F3",
     "simge": 0xF0038, "harf": "", "yontem": "etkilesimli", "sabit": {}, "yedekleme": True, "grup": "Popüler", "alanlar": [
         _alan("apple_id", "Apple Kimliği (e-posta)", zorunlu=True), _alan("password", "Parola", "parola", zorunlu=True)]},
    {"kimlik": "proton", "tip": "protondrive", "ad": "Proton Drive", "aciklama": "Uçtan uca şifreli depolama", "renk": "#6D4AFF",
     "simge": 0xF099D, "harf": "", "yontem": "etkilesimli", "sabit": {}, "yedekleme": True, "grup": "Popüler", "alanlar": [
         _alan("username", "Kullanıcı adı ya da e-posta", zorunlu=True), _alan("password", "Parola", "parola", zorunlu=True)]},
    {"kimlik": "yandex", "tip": "yandex", "ad": "Yandex Disk", "aciklama": "Yandex hesabıyla giriş", "renk": "#FC3F1D",
     "simge": 0, "harf": "Y", "yontem": "oauth", "sabit": {}, "alanlar": [], "yedekleme": True, "grup": "Diğer hizmetler"},
    {"kimlik": "pcloud", "tip": "pcloud", "ad": "pCloud", "aciklama": "pCloud hesabıyla giriş", "renk": "#17BED0",
     "simge": 0, "harf": "p", "yontem": "oauth", "sabit": {}, "alanlar": [], "yedekleme": True, "grup": "Diğer hizmetler"},
    {"kimlik": "box", "tip": "box", "ad": "Box", "aciklama": "Box hesabıyla giriş", "renk": "#0061D5",
     "simge": 0, "harf": "box", "yontem": "oauth", "sabit": {}, "alanlar": [], "yedekleme": True, "grup": "Diğer hizmetler"},
    {"kimlik": "mega", "tip": "mega", "ad": "MEGA", "aciklama": "E-posta ve parolayla", "renk": "#D9272E",
     "simge": 0, "harf": "M", "yontem": "form", "sabit": {}, "yedekleme": True, "grup": "Diğer hizmetler", "alanlar": [
         _alan("user", "E-posta", zorunlu=True), _alan("pass", "Parola", "parola", zorunlu=True)]},
    {"kimlik": "nextcloud", "tip": "webdav", "ad": "Nextcloud / ownCloud", "aciklama": "Kendi bulut sunucunuz", "renk": "#0082C9",
     "simge": 0, "harf": "N", "yontem": "form", "sabit": {}, "yedekleme": True, "grup": "Kendi sunucunuz", "alanlar": [
         _alan("url", "Sunucu adresi", zorunlu=True, ipucu="https://bulut.ornek.com/remote.php/dav/files/kullanici"),
         _alan("vendor", "Sunucu türü", "secim", varsayilan="nextcloud",
               secenekler=[{"ad": "Nextcloud", "deger": "nextcloud"}, {"ad": "ownCloud", "deger": "owncloud"}]),
         _alan("user", "Kullanıcı adı", zorunlu=True),
         _alan("pass", "Parola ya da uygulama parolası", "parola", zorunlu=True)]},
    {"kimlik": "webdav", "tip": "webdav", "ad": "WebDAV", "aciklama": "Herhangi bir WebDAV sunucusu", "renk": "#5AC8FA",
     "simge": 0xF059F, "harf": "", "yontem": "form", "sabit": {"vendor": "other"}, "yedekleme": True, "grup": "Kendi sunucunuz",
     "alanlar": [_alan("url", "Sunucu adresi", zorunlu=True, ipucu="https://sunucu.ornek.com/dav"),
                 _alan("user", "Kullanıcı adı"), _alan("pass", "Parola", "parola")]},
    {"kimlik": "smb", "tip": "smb", "ad": "Ağ diski (SMB / NAS)", "aciklama": "Windows paylaşımı, Synology, QNAP…", "renk": "#30A46C",
     "simge": 0xF08F3, "harf": "", "yontem": "form", "sabit": {}, "yedekleme": True, "grup": "Kendi sunucunuz", "alanlar": [
         _alan("host", "Sunucu", zorunlu=True, ipucu="nas.local ya da 192.168.1.10"),
         _alan("user", "Kullanıcı adı", zorunlu=True), _alan("pass", "Parola", "parola"),
         _alan("domain", "Etki alanı", ipucu="Çoğu ev ağında boş bırakın")]},
    {"kimlik": "sftp", "tip": "sftp", "ad": "SFTP sunucusu", "aciklama": "SSH ile erişilen bilgisayar", "renk": "#5E5CE6",
     "simge": 0xF048B, "harf": "", "yontem": "form", "sabit": {}, "yedekleme": True, "grup": "Kendi sunucunuz", "alanlar": [
         _alan("host", "Sunucu", zorunlu=True, ipucu="sunucu.ornek.com"), _alan("port", "Bağlantı noktası", "sayi", varsayilan="22"),
         _alan("user", "Kullanıcı adı", zorunlu=True),
         _alan("pass", "Parola", "parola", ipucu="Boş bırakırsanız SSH anahtarınız kullanılır")]},
    {"kimlik": "aws", "tip": "s3", "ad": "Amazon S3", "aciklama": "AWS depolama kovası", "renk": "#FF9900",
     "simge": 0xF0E0F, "harf": "", "yontem": "form", "sabit": {"provider": "AWS", "env_auth": "false"}, "yedekleme": True,
     "grup": "Nesne depolama", "alanlar": _S3_ANAHTAR + [_alan("region", "Bölge", ipucu="örn. eu-central-1")]},
    {"kimlik": "b2", "tip": "b2", "ad": "Backblaze B2", "aciklama": "Uygun fiyatlı yedek deposu", "renk": "#E21E29",
     "simge": 0, "harf": "B2", "yontem": "form", "sabit": {}, "yedekleme": True, "grup": "Nesne depolama", "alanlar": [
         _alan("account", "Anahtar kimliği (keyID)", zorunlu=True), _alan("key", "Uygulama anahtarı", "gizli", zorunlu=True)]},
    {"kimlik": "wasabi", "tip": "s3", "ad": "Wasabi", "aciklama": "S3 uyumlu sıcak depolama", "renk": "#01CD3E",
     "simge": 0, "harf": "W", "yontem": "form", "sabit": {"provider": "Wasabi", "env_auth": "false"}, "yedekleme": True,
     "grup": "Nesne depolama", "alanlar": _S3_ANAHTAR + [
         _alan("endpoint", "Uç nokta", varsayilan="s3.wasabisys.com", ipucu="örn. s3.eu-central-1.wasabisys.com")]},
    {"kimlik": "r2", "tip": "s3", "ad": "Cloudflare R2", "aciklama": "S3 uyumlu, çıkış ücretsiz", "renk": "#F38020",
     "simge": 0, "harf": "R2", "yontem": "form", "sabit": {"provider": "Cloudflare", "env_auth": "false", "region": "auto"},
     "yedekleme": True, "grup": "Nesne depolama", "alanlar": _S3_ANAHTAR + [
         _alan("endpoint", "Uç nokta", zorunlu=True, ipucu="https://<hesap-kimliği>.r2.cloudflarestorage.com")]},
    {"kimlik": "s3", "tip": "s3", "ad": "Diğer S3 uyumlu", "aciklama": "MinIO, Ceph ve diğerleri", "renk": "#8E8E93",
     "simge": 0xF1415, "harf": "", "yontem": "form", "sabit": {"provider": "Other", "env_auth": "false"}, "yedekleme": True,
     "grup": "Nesne depolama", "alanlar": _S3_ANAHTAR + [
         _alan("endpoint", "Uç nokta", zorunlu=True, ipucu="https://minio.ornek.com"), _alan("region", "Bölge")]},
]
# Renkli logolar: sistemin Papirus simge temasından (image://simge "ad1|ad2|yedek" zinciri, UygSimge ile);
# Papirus'ta olmayan markalar için /usr/share/angora/servis/ altındaki sade SVG'ler (depoda simgeler/servis/).
# Her zincir genel bir simgeyle biter, böylece hiçbir hizmet simgesiz kalmaz.
# Logolar uygulamayla birlikte gelir (simge temasına bağlı kalmaz; Windows'ta geliştirirken de görünür):
# geliştirme ağacında desktop/simgeler/servis, kurulu sistemde /usr/share/angora/servis.
_YEREL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "simgeler", "servis"))
SERVIS = (_YEREL if os.path.isdir(_YEREL) else "/usr/share/angora/servis").replace("\\", "/") + "/"


def _logo(*dosyalar, tema=""):
    """Paketlenmiş SVG'ler önce, sonra simge temasındaki adlar; zincir her zaman genel bir simgeyle biter."""
    zincir = [SERVIS + d + ".svg" for d in dosyalar] + [t for t in tema.split("|") if t]
    return "|".join(zincir + [SERVIS + "folder-cloud.svg", "folder-cloud"])


LOGOLAR = {
    "drive": _logo("google-drive", tema="google-drive"),
    "gphotos": _logo("google-photos", tema="google-photos"),
    "onedrive": _logo("onedrive", tema="onedrive|microsoft-onedrive"),
    "dropbox": _logo("dropbox", tema="dropbox"),
    "icloud": _logo("icloud", tema="icloud"),
    "proton": _logo("protondrive", tema="protondrive"),
    "yandex": _logo("yandex-disk", tema="yandex-disk"),
    "pcloud": _logo("pcloud", tema="pcloud"),
    "box": _logo("box", tema="box"),
    "mega": _logo("mega", tema="mega|megasync"),
    "nextcloud": _logo("nextcloud", tema="nextcloud|owncloud"),
    "webdav": _logo("folder-cloud", tema="folder-cloud"),
    "smb": _logo("network-workgroup", tema="network-workgroup"),
    "sftp": _logo("network-server", tema="network-server"),
    "aws": _logo("amazon-s3", "s3"),
    "b2": _logo("backblaze"),
    "wasabi": _logo("wasabi"),
    "r2": _logo("cloudflare"),
    "s3": _logo("s3"),
}
YEREL_LOGO = SERVIS + "drive-removable-media.svg|" + SERVIS + "drive-harddisk.svg|drive-removable-media|folder"
GENEL_LOGO = SERVIS + "folder-cloud.svg|folder-cloud|network-workgroup"
for _s in SAGLAYICILAR:
    _s["logo"] = LOGOLAR.get(_s["kimlik"], GENEL_LOGO)
SAGLAYICI = {s["kimlik"]: s for s in SAGLAYICILAR}
# rclone.conf'tan gelen (Angora dışında eklenmiş) hesapların sağlayıcısını tahmin etmek için
TIPTEN = {"drive": "drive", "google photos": "gphotos", "onedrive": "onedrive", "dropbox": "dropbox", "iclouddrive": "icloud",
          "protondrive": "proton", "yandex": "yandex", "pcloud": "pcloud", "box": "box", "mega": "mega", "smb": "smb",
          "sftp": "sftp", "b2": "b2", "webdav": "webdav", "s3": "s3"}
TEMEL_AD = {"drive": "GoogleDrive", "gphotos": "GoogleFotograflar", "onedrive": "OneDrive", "dropbox": "Dropbox",
            "icloud": "iCloud", "proton": "ProtonDrive", "yandex": "YandexDisk", "pcloud": "pCloud", "box": "Box", "mega": "MEGA",
            "nextcloud": "Nextcloud", "webdav": "WebDAV", "smb": "NAS", "sftp": "SFTP", "aws": "AmazonS3", "b2": "Backblaze",
            "wasabi": "Wasabi", "r2": "CloudflareR2", "s3": "S3"}
BILINMEYEN = {"kimlik": "", "ad": "", "aciklama": "", "renk": "#8E8E93", "simge": 0xF015F, "harf": "", "logo": GENEL_LOGO, "yontem": "form",
              "sabit": {}, "alanlar": [], "yedekleme": True, "grup": ""}


def _oku_json(yol, varsayilan):
    try:
        with open(yol, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return varsayilan


def _yaz(yol, metin, kip=0o644):
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    gecici = yol + ".yeni"
    with open(gecici, "w", encoding="utf-8") as f:
        f.write(metin)
    os.chmod(gecici, kip)
    os.replace(gecici, yol)


def _http_json(url, belirtec, veri=None):
    r = urllib.request.Request(url, data=veri, method="POST" if veri is not None else "GET",
                               headers={"Authorization": "Bearer " + belirtec, "User-Agent": "AngoraOS-Hesaplar/1.0",
                                        **({"Content-Type": "application/json"} if veri is not None else {})})
    with urllib.request.urlopen(r, timeout=15) as y:
        return json.loads(y.read().decode())


class HesaplarArka(QObject):
    hesaplarDegisti = Signal()
    durumDegisti = Signal()
    oturumDurumu = Signal(str, str, str)       # bekliyor|basarili|hatali|iptal, bağlantı, ileti (başarıda hesap adı)
    soruGeldi = Signal("QVariantMap")          # rclone'un ek sorusu (örn. iki aşamalı doğrulama kodu)
    islemBitti = Signal(str, bool, str)        # tür (hesap|bagla|baglantiyiKes|hesapSil|ozellik), başarı, ileti

    def __init__(self):
        super().__init__()
        self.rclone = shutil.which("rclone") or ""
        self._surum = ""
        self._destek = set()          # kurulu rclone'un tanıdığı arka uçlar
        self.konfig = os.path.expanduser("~/.config/rclone/rclone.conf")
        self._hesaplar = []           # [{ad, tip}]
        self._kota = {}
        self._ust = _oku_json(UST_VERI, {}).get("hesaplar", {})
        self._oturum = None
        self._oturum_iptal = False
        self._soru = None             # {ad, durum (rclone state)}
        self._izleyici = QFileSystemWatcher(self)
        self._izleyici.fileChanged.connect(self._dosya_degisti)
        self._izleyici.directoryChanged.connect(self._dosya_degisti)
        self._gecikme = QTimer(self)
        self._gecikme.setSingleShot(True)
        self._gecikme.setInterval(400)
        self._gecikme.timeout.connect(self._disaridan_yenile)
        if self.rclone:
            arka(lambda: (calistir([self.rclone, "version"], zaman=10), calistir([self.rclone, "config", "file"], zaman=10),
                          calistir([self.rclone, "help", "backends"], zaman=10)), self._bilgi_geldi)
        self.yenile()

    # ── Kurulum bilgisi ────────────────────────────────────────
    def _bilgi_geldi(self, r):
        if not r:
            return
        surum, dosya, arkalar = r
        m = re.search(r"rclone v?([\d.]+)", surum[1])
        self._surum = m.group(1) if m else ""
        satirlar = [s.strip() for s in dosya[1].splitlines() if s.strip()]
        if dosya[0] == 0 and satirlar and satirlar[-1].startswith("/"):
            self.konfig = satirlar[-1]
        if arkalar[0] == 0:
            # "  drive        Google Drive" ; "google photos" boşluk içerir, bu yüzden açıklamadan önceki çoklu boşluğa göre ayır
            for s in arkalar[1].splitlines():
                if s.startswith("  ") and s.strip():
                    self._destek.add(re.split(r"\s{2,}", s.strip())[0])
        self._izle()
        self.durumDegisti.emit()

    def _izle(self):
        for y in (self.konfig, UST_VERI):
            d = os.path.dirname(y)
            if os.path.isdir(d) and d not in self._izleyici.directories():
                self._izleyici.addPath(d)
            if os.path.exists(y) and y not in self._izleyici.files():
                self._izleyici.addPath(y)

    def _dosya_degisti(self, _yol):
        self._gecikme.start()

    def _disaridan_yenile(self):
        self._ust = _oku_json(UST_VERI, {}).get("hesaplar", {})
        self._izle()
        self.yenile()

    def konfig_sifreli(self):
        try:
            with open(self.konfig, encoding="utf-8", errors="replace") as f:
                bas = f.read(200)
        except OSError:
            return False
        return "RCLONE_ENCRYPT_V0" in bas or "Encrypted rclone configuration" in bas

    def _destekli(self, s):
        return not self._destek or s["tip"] in self._destek

    rcloneVar = Property(bool, lambda s: bool(s.rclone), notify=durumDegisti)
    rcloneSurum = Property(str, lambda s: s._surum, notify=durumDegisti)
    konfigSifreli = Property(bool, lambda s: s.konfig_sifreli(), notify=durumDegisti)
    saglayicilar = Property("QVariantList", lambda s: [x for x in SAGLAYICILAR if s._destekli(x)], notify=durumDegisti)

    # ── Hesap listesi ──────────────────────────────────────────
    @Slot()
    def yenile(self):
        self.rclone = shutil.which("rclone") or ""
        self.durumDegisti.emit()
        if not self.rclone:
            self._hesaplar = []
            self.hesaplarDegisti.emit()
            return
        arka(self._listele, self.hesaplar_geldi)

    def _listele(self):
        return calistir([self.rclone, "listremotes", "--long", "--ask-password=false"], zaman=20)

    def hesaplar_geldi(self, r):
        liste = []
        if r and r[0] == 0:
            for s in r[1].splitlines():
                if ":" not in s:
                    continue
                ad, tip = s.split(":", 1)
                ad, tip = ad.strip(), tip.strip()
                if ad and not ad.startswith(SIFRELI_ONEK):
                    liste.append({"ad": ad, "tip": tip})
        self._hesaplar = liste
        self.hesaplarDegisti.emit()
        for h in liste:
            if h["ad"] not in self._kota:
                self.kotaAl(h["ad"])

    def saglayici_bul(self, ad):
        """Hesabın sağlayıcı kaydı (üst veriden, yoksa rclone türünden)."""
        kimlik = (self._ust.get(ad) or {}).get("saglayici")
        if kimlik in SAGLAYICI:
            return SAGLAYICI[kimlik]
        h = next((h for h in self._hesaplar if h["ad"] == ad), None)
        tip = h["tip"] if h else ""
        if tip == "webdav":
            return SAGLAYICI["webdav"]
        if tip in TIPTEN:
            return SAGLAYICI[TIPTEN[tip]]
        return dict(BILINMEYEN, ad=tip.upper() if len(tip) <= 4 else tip.capitalize())

    def hesap(self, ad):
        h = next((h for h in self._hesaplar if h["ad"] == ad), None)
        if not h:
            return None
        s = self.saglayici_bul(ad)
        u = self._ust.get(ad) or {}
        oz = u.get("ozellikler") or {}
        bagli = os.path.ismount(os.path.join(BULUT, ad))
        return {"ad": ad, "tip": h["tip"], "saglayici": s["kimlik"], "tipAd": s["ad"], "renk": s["renk"], "simge": s["simge"],
                "harf": s["harf"], "logo": s["logo"], "eposta": u.get("eposta", ""), "kota": self._kota.get(ad, {"durum": "yukleniyor"}),
                "bagli": bagli, "yol": os.path.join(BULUT, ad),
                "dosyalar": bagli or os.path.exists(self._baglama_birimi(ad)),
                "yedekleme": bool(oz.get("yedekleme", True)) and s["yedekleme"], "yedeklemeUygun": s["yedekleme"],
                "kullananlar": self.kullanan_isler(ad)}

    hesaplar = Property("QVariantList", lambda s: [s.hesap(h["ad"]) for h in s._hesaplar], notify=hesaplarDegisti)

    def hesap_adlari(self):
        return {h["ad"] for h in self._hesaplar}

    @staticmethod
    def kullanan_isler(ad):
        isler = _oku_json(YEDEK_ISLER, {}).get("isler", [])
        return [i.get("ad", "") for i in isler if i.get("hesap") == ad and i.get("hedefTur") != "yerel"]

    @Slot(str, result="QVariantMap")
    def saglayici(self, kimlik):
        return dict(SAGLAYICI.get(kimlik, BILINMEYEN))

    @Slot(str, result=str)
    def adOner(self, kimlik):
        temel = TEMEL_AD.get(kimlik, "Bulut")
        mevcut = {a.lower() for a in self.hesap_adlari()}
        ad, n = temel, 2
        while ad.lower() in mevcut:
            ad, n = f"{temel}{n}", n + 1
        return ad

    def _ust_yaz(self):
        _yaz(UST_VERI, json.dumps({"surum": 1, "hesaplar": self._ust}, ensure_ascii=False, indent=2), 0o600)

    def _ust_guncelle(self, ad, **alanlar):
        u = self._ust.setdefault(ad, {"ozellikler": {"dosyalar": False, "yedekleme": True}})
        for k, v in alanlar.items():
            if k == "ozellikler":
                u.setdefault("ozellikler", {}).update(v)
            else:
                u[k] = v
        self._ust_yaz()

    # ── Alan bilgisi ve e-posta ────────────────────────────────
    @Slot(str)
    def kotaAl(self, ad):
        self._kota[ad] = {"durum": "yukleniyor"}
        self.hesaplarDegisti.emit()

        def is_():
            k, c = calistir([self.rclone, "about", ad + ":", "--json", "--ask-password=false"], zaman=45)
            if k != 0:
                desteksiz = "doesn't support about" in c or "not supported" in c.lower()
                return {"durum": "yok" if desteksiz else "hata", "ileti": (c.strip().splitlines() or [""])[-1][:200]}
            try:
                j = json.loads(c)
            except ValueError:
                return {"durum": "hata"}
            toplam, kullanilan = j.get("total") or 0, j.get("used") or 0
            bos = j.get("free") if j.get("free") is not None else (toplam - kullanilan if toplam else 0)
            return {"durum": "var" if toplam else "sinirsiz", "toplam": toplam, "kullanilan": kullanilan, "bos": bos}

        def son(v):
            self._kota[ad] = v or {"durum": "hata"}
            self.hesaplarDegisti.emit()
            if v and v.get("durum") in ("var", "sinirsiz", "yok") and not (self._ust.get(ad) or {}).get("eposta"):
                arka(lambda: self._eposta_bul(ad), lambda e: e and (self._ust_guncelle(ad, eposta=e), self.hesaplarDegisti.emit()))
        arka(is_, son)

    def _eposta_bul(self, ad):
        """En iyi çaba: rclone'un userinfo'su, yoksa hizmetin kendi 'ben kimim' ucu (rclone'un belirteciyle)."""
        k, c = calistir([self.rclone, "config", "userinfo", ad + ":", "--json", "--ask-password=false"], zaman=20)
        if k == 0:
            try:
                j = json.loads(c)
                for anahtar in ("Email", "email", "Login", "Username", "Name"):
                    if j.get(anahtar):
                        return str(j[anahtar])
            except ValueError:
                pass
        k, c = calistir([self.rclone, "config", "dump", "--ask-password=false"], zaman=20)
        if k != 0:
            return ""
        try:
            bolum = json.loads(c).get(ad) or {}
            belirtec = json.loads(bolum.get("token") or "{}").get("access_token", "")
        except ValueError:
            return ""
        tip = bolum.get("type", "")
        if bolum.get("user") and tip in ("mega",):
            return bolum["user"]
        if not belirtec:
            return ""
        try:
            if tip == "drive":
                return _http_json("https://www.googleapis.com/drive/v3/about?fields=user(emailAddress)", belirtec)["user"]["emailAddress"]
            if tip == "onedrive":
                j = _http_json("https://graph.microsoft.com/v1.0/me", belirtec)
                return j.get("mail") or j.get("userPrincipalName") or ""
            if tip == "dropbox":
                return _http_json("https://api.dropboxapi.com/2/users/get_current_account", belirtec, b"null")["email"]
        except Exception:   # ağ, yetki kapsamı, süresi dolmuş belirteç… e-posta olmadan da çalışırız
            return ""
        return ""

    # ── Hesap ekleme ───────────────────────────────────────────
    def obscure(self, metin):
        """Parolayı komut satırına koymadan rclone'un gizleme biçimine çevirir (stdin'den okur)."""
        try:
            r = subprocess.run([self.rclone, "obscure", "-"], input=metin + "\n", capture_output=True, text=True, timeout=15)
        except (OSError, subprocess.TimeoutExpired):
            return None
        return r.stdout.strip() if r.returncode == 0 and r.stdout.strip() else None

    def bolum_ekle(self, ad, alanlar):
        """rclone.conf'a doğrudan bölüm ekler: gizli değerler hiçbir zaman süreç listesinde görünmez."""
        try:
            with open(self.konfig, encoding="utf-8") as f:
                metin = f.read()
        except FileNotFoundError:
            metin = ""
        if re.search(r"^\[" + re.escape(ad) + r"\]\s*$", metin, re.M):
            raise ValueError("Bu adla bir hesap zaten var.")
        bolum = f"[{ad}]\n" + "".join(f"{k} = {v}\n" for k, v in alanlar.items() if v != "")
        if metin and not metin.endswith("\n"):
            metin += "\n"
        _yaz(self.konfig, metin + ("\n" if metin else "") + bolum, 0o600)

    def konfig_sil(self, ad):
        return calistir([self.rclone, "config", "delete", ad], zaman=20)

    def _ortak_denetim(self, s, ad):
        if not self.rclone:
            return "rclone kurulu değil."
        if self.konfig_sifreli():
            return "rclone yapılandırma dosyanız parolayla şifrelenmiş; bu durumda hesap eklenemez."
        if not s or not self._destekli(s):
            return "Bu hizmet kurulu rclone sürümünde desteklenmiyor."
        if self._oturum is not None or self._soru is not None:
            return "Başka bir hesap ekleme işlemi sürüyor."
        if not AD_DESENI.match(ad):
            return "Ad harf ya da rakamla başlamalı; yalnız harf, rakam, - ve _ içerebilir (en çok 32)."
        if ad.lower() in {a.lower() for a in self.hesap_adlari()} or ad.startswith(SIFRELI_ONEK):
            return "Bu adla bir hesap zaten var."
        return ""

    def _alanlari_oku(self, s, degerler):
        """(alanlar, hata). Parola alanları gizlenmiş olarak döner."""
        alanlar = {}
        alanlar.update(s["sabit"])
        for a in s["alanlar"]:
            v = str(degerler.get(a["ad"], a.get("varsayilan", "")) or "").strip()
            if "\n" in v or "\r" in v:
                return None, f"{a['etiket']} geçersiz."
            if a.get("zorunlu") and not v:
                return None, f"{a['etiket']} gerekli."
            if a["tur"] == "sayi" and v and not v.isdigit():
                return None, f"{a['etiket']} bir sayı olmalı."
            if a["ad"] == "url" and v and not re.match(r"^https?://", v):
                return None, "Sunucu adresi http:// ya da https:// ile başlamalı."
            if a["tur"] == "parola" and v:
                v = self.obscure(v)
                if not v:
                    return None, "Parola işlenemedi."
            alanlar[a["ad"]] = v
        return alanlar, ""

    @Slot(str, str, "QVariantMap", result=str)
    def hesapEkle(self, kimlik, ad, degerler):
        """Hata iletisi döner; boşsa işlem başladı. Sonuç: OAuth'ta oturumDurumu, diğerlerinde islemBitti('hesap')."""
        s = SAGLAYICI.get(kimlik)
        ad = (ad or "").strip()
        hata = self._ortak_denetim(s, ad)
        if hata:
            return hata
        if s["yontem"] == "oauth":
            return self._oturum_baslat(s, ad)
        alanlar, hata = self._alanlari_oku(s, degerler)
        if hata:
            return hata
        if s["yontem"] == "etkilesimli":
            return self._etkilesimli_baslat(s, ad, alanlar, degerler)
        try:
            self.bolum_ekle(ad, dict({"type": s["tip"]}, **alanlar))
        except (OSError, ValueError) as e:
            return str(e)
        self._dene_ve_bitir(s, ad, degerler)
        return ""

    def _dene_ve_bitir(self, s, ad, degerler, oturum=False):
        """Bağlantıyı dener; olursa üst veriyi yazar, olmazsa kaydı geri alır."""
        def dene():
            r = calistir([self.rclone, "lsf", ad + ":", "--max-depth", "1", "--dirs-only", "--ask-password=false"], zaman=40)
            if r[0] != 0:
                self.konfig_sil(ad)
            return r, self._listele()

        def son(sonuc):
            r, liste = sonuc or ((1, ""), None)
            if r[0] == 0:
                kimlik_bilgisi = degerler.get("user") or degerler.get("apple_id") or degerler.get("username") or ""
                sunucu = degerler.get("host") or ""
                self._ust_guncelle(ad, saglayici=s["kimlik"], eklenme=time.time(),
                                   eposta=(kimlik_bilgisi + ("@" + sunucu if sunucu and "@" not in kimlik_bilgisi else "")) if kimlik_bilgisi else "",
                                   ozellikler={"dosyalar": False, "yedekleme": s["yedekleme"]})
                self.hesaplar_geldi(liste)
                if oturum:
                    self.oturumDurumu.emit("basarili", "", ad)
                else:
                    self.islemBitti.emit("hesap", True, ad)
            else:
                self.hesaplar_geldi(liste)
                ileti = "Bağlanılamadı. Bilgileri denetleyin.\n" + (r[1].strip().splitlines() or [""])[-1][-240:]
                if oturum:
                    self.oturumDurumu.emit("hatali", "", ileti)
                else:
                    self.islemBitti.emit("hesap", False, ileti)
        arka(dene, son)

    def _oturum_baslat(self, s, ad):
        p = QProcess(self)
        p.setProcessChannelMode(QProcess.MergedChannels)
        ortam = QProcessEnvironment()
        for k, v in cocuk_ortami().items():
            ortam.insert(k, v)
        p.setProcessEnvironment(ortam)
        cikti = []
        self._oturum, self._oturum_iptal = p, False

        def oku():
            cikti.append(bytes(p.readAll()).decode(errors="replace"))
            m = re.search(r"(http://127\.0\.0\.1:53682/auth\S*)", "".join(cikti))
            self.oturumDurumu.emit("bekliyor", m.group(1) if m else "", "")

        def son(kod, _durum):
            self._oturum = None
            p.deleteLater()
            tum = "".join(cikti)
            iptal = self._oturum_iptal

            def denetle():
                r = self._listele()
                var = any(x.split(":", 1)[0].strip() == ad for x in r[1].splitlines())
                if var and (iptal or kod != 0):      # yarım kalan kaydı temizle
                    self.konfig_sil(ad)
                    r = self._listele()
                return var, r

            def bitti(sonuc):
                var, r = sonuc or (False, None)
                if iptal:
                    self.hesaplar_geldi(r)
                    self.oturumDurumu.emit("iptal", "", "")
                elif kod == 0 and var:
                    self._ust_guncelle(ad, saglayici=s["kimlik"], eklenme=time.time(),
                                       ozellikler={"dosyalar": False, "yedekleme": s["yedekleme"]})
                    self.hesaplar_geldi(r)
                    self.oturumDurumu.emit("basarili", "", ad)
                elif "address already in use" in tum:
                    self.hesaplar_geldi(r)
                    self.oturumDurumu.emit("hatali", "", "Başka bir uygulama oturum açma bağlantı noktasını (53682) "
                                                         "kullanıyor. Onu kapatıp yeniden deneyin.")
                else:
                    self.hesaplar_geldi(r)
                    satirlar = [x for x in tum.strip().splitlines() if x.strip()]
                    self.oturumDurumu.emit("hatali", "", "Oturum açılamadı." + ("\n" + satirlar[-1][-240:] if satirlar else ""))
            arka(denetle, bitti)
        p.readyRead.connect(oku)
        p.finished.connect(son)
        # Soru sorulmadan varsayılanlar alınır; OAuth için rclone tarayıcıyı açıp 127.0.0.1:53682'de bekler
        p.start(self.rclone, ["config", "create", ad, s["tip"]] + [f"{k}={v}" for k, v in s["sabit"].items()]
                + ["--ask-password=false"])
        self.oturumDurumu.emit("bekliyor", "", "")
        return ""

    @Slot()
    def oturumIptal(self):
        if self._oturum is not None:
            self._oturum_iptal = True
            self._oturum.kill()
        elif self._soru is not None:
            ad = self._soru["ad"]
            self._soru = None
            arka(lambda: (self.konfig_sil(ad), self._listele())[1], self.hesaplar_geldi)
            self.oturumDurumu.emit("iptal", "", "")

    # rclone'un durum makinesi: --non-interactive ile her soru JSON olarak döner, yanıt --continue ile verilir
    def _etkilesimli_baslat(self, s, ad, alanlar, degerler):
        # Bilgiler (gizlenmiş parola dahil) önce doğrudan dosyaya yazılır; sonra 'config update' arka ucun oturum
        # adımlarını (Apple/Proton iki aşamalı doğrulama gibi) çalıştırır. Böylece parola süreç listesine hiç düşmez.
        try:
            self.bolum_ekle(ad, dict({"type": s["tip"]}, **alanlar))
        except (OSError, ValueError) as e:
            return str(e)
        acik = next(((a["ad"], alanlar[a["ad"]]) for a in s["alanlar"] if a["tur"] == "metin" and alanlar.get(a["ad"])), None)
        komut = [self.rclone, "config", "update", ad] + ([f"{acik[0]}={acik[1]}"] if acik else []) + \
                ["--non-interactive", "--ask-password=false"]
        self._soru = {"ad": ad, "durum": "", "s": s,
                      "degerler": {k: v for k, v in degerler.items() if k in ("apple_id", "username")}}
        self.oturumDurumu.emit("bekliyor", "", "")
        arka(lambda: calistir(komut, zaman=120), self._etkilesimli_yanit)
        return ""

    def _etkilesimli_yanit(self, r):
        if self._soru is None:          # iptal edildi
            return
        ad, s = self._soru["ad"], self._soru["s"]
        try:
            j = json.loads(r[1]) if r and r[0] == 0 and r[1].strip().startswith("{") else None
        except ValueError:
            j = None
        if j is None:
            self._soru = None
            arka(lambda: (self.konfig_sil(ad), self._listele())[1], self.hesaplar_geldi)
            self.oturumDurumu.emit("hatali", "", "Hesap eklenemedi.\n" + ((r[1].strip().splitlines() or [""])[-1][-240:] if r else ""))
            return
        hata = j.get("Error") or ""
        durum = j.get("State") or ""
        if not durum:
            degerler = self._soru["degerler"]
            self._soru = None
            self._dene_ve_bitir(s, ad, degerler, oturum=True)
            return
        o = j.get("Option") or {}
        self._soru["durum"] = durum
        self.soruGeldi.emit({"ad": ad, "baslik": o.get("Help", "").split("\n")[0] or "Doğrulama gerekiyor",
                             "aciklama": "\n".join(o.get("Help", "").split("\n")[1:]).strip(), "parola": bool(o.get("IsPassword")),
                             "varsayilan": str(o.get("Default") or ""), "hata": hata,
                             "secenekler": [{"ad": x.get("Help") or x.get("Value"), "deger": x.get("Value")} for x in (o.get("Examples") or [])]})

    @Slot(str)
    def soruYanitla(self, yanit):
        if self._soru is None:
            return
        komut = [self.rclone, "config", "update", self._soru["ad"], "--continue", "--state", self._soru["durum"],
                 "--result", yanit, "--non-interactive", "--ask-password=false"]
        arka(lambda: calistir(komut, zaman=120), self._etkilesimli_yanit)

    # ── Kaldırma ve özellikler ─────────────────────────────────
    @Slot(str, result=str)
    def hesapSil(self, ad):
        kullanan = self.kullanan_isler(ad)
        if kullanan:
            return "Bu hesap şu yedekleme işlerinde kullanılıyor: " + ", ".join(kullanan) + ". Önce o işleri Yedekleme'den silin."

        def is_():
            self._baglanti_kes(ad)
            return self.konfig_sil(ad), self._listele()

        def son(r):
            self._kota.pop(ad, None)
            self._ust.pop(ad, None)
            try:
                self._ust_yaz()
            except OSError:
                pass
            sil, liste = r or ((1, ""), None)
            self.islemBitti.emit("hesapSil", sil[0] == 0, ad)
            self.hesaplar_geldi(liste)
        arka(is_, son)
        return ""

    @Slot(str, str, bool)
    def ozellikAyarla(self, ad, ozellik, acik):
        """ozellik: 'dosyalar' (bulutu ~/Bulut/<ad> klasörü olarak bağla) ya da 'yedekleme' (Yedekleme'de hedef olarak sun)."""
        if ozellik == "dosyalar":
            self._ust_guncelle(ad, ozellikler={"dosyalar": acik})
            self.bagla(ad) if acik else self.baglantiyiKes(ad)
        elif ozellik == "yedekleme":
            self._ust_guncelle(ad, ozellikler={"yedekleme": acik})
            self.hesaplarDegisti.emit()

    def _baglama_birimi(self, ad):
        return os.path.join(SYSTEMD, f"angora-bulut-{ad}.service")

    @Slot(str)
    def bagla(self, ad):
        if not re.match(r"^[A-Za-z0-9_.-]+$", ad):
            self.islemBitti.emit("bagla", False, "Bu hesap adı klasör olarak bağlanamaz (yalnız harf, rakam, . - _).")
            return
        fuser = shutil.which("fusermount3") or shutil.which("fusermount")
        if not fuser:
            self.islemBitti.emit("bagla", False, "FUSE kurulu değil (fuse3 paketi gerekli).")
            return
        hedef = os.path.join(BULUT, ad)
        birim = f"""[Unit]
Description=Angora Bulut klasörü: {ad}

[Service]
Type=notify
ExecStartPre=/usr/bin/mkdir -p "%h/Bulut/{ad}"
ExecStart={self.rclone} mount "{ad}:" "%h/Bulut/{ad}" --vfs-cache-mode writes --dir-cache-time 5m --ask-password=false
ExecStop={fuser} -uz "%h/Bulut/{ad}"
Restart=on-failure
RestartSec=20

[Install]
WantedBy=default.target
"""

        def is_():
            os.makedirs(hedef, exist_ok=True)
            if os.listdir(hedef) and not os.path.ismount(hedef):
                return (1, f"{hedef} klasörü boş değil; bağlamak için boş olmalı.")
            _yaz(self._baglama_birimi(ad), birim)
            calistir(["systemctl", "--user", "daemon-reload"], zaman=20)
            k, c = calistir(["systemctl", "--user", "enable", "--now", f"angora-bulut-{ad}.service"], zaman=60)
            for _ in range(20):
                if os.path.ismount(hedef):
                    return (0, hedef)
                time.sleep(0.5)
            if k == 0:
                return (1, "Bağlantı kurulamadı. İnternet bağlantınızı denetleyin.")
            return (k, c.strip()[-240:])
        arka(is_, lambda r: (self.islemBitti.emit("bagla", bool(r) and r[0] == 0, r[1] if r else ""), self.hesaplarDegisti.emit()))

    def _baglanti_kes(self, ad):
        if os.path.exists(self._baglama_birimi(ad)):
            calistir(["systemctl", "--user", "disable", "--now", f"angora-bulut-{ad}.service"], zaman=60)
            try:
                os.remove(self._baglama_birimi(ad))
            except OSError:
                pass
            calistir(["systemctl", "--user", "daemon-reload"], zaman=20)
        hedef = os.path.join(BULUT, ad)
        if os.path.ismount(hedef):
            calistir([shutil.which("fusermount3") or "fusermount", "-uz", hedef], zaman=20)
        try:
            os.rmdir(hedef)
        except OSError:
            pass

    @Slot(str)
    def baglantiyiKes(self, ad):
        arka(lambda: self._baglanti_kes(ad),
             lambda _r: (self.islemBitti.emit("baglantiyiKes", True, ad), self.hesaplarDegisti.emit()))
