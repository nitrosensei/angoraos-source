"""Hoş Geldiniz yardımcısı (AngoraOS Mobile ilk açılış): QML'de 'Karsilama'.

Kurulumdan sonraki ilk açılışta bir kez çalışır: durum dosyası ~/.config/angora/hosgeldiniz yoksa kabuk yardımcıyı
gösterir, "Başlayalım" deyince dosya yazılır ve bir daha açılmaz. Ayarlar → Genel → "Hoş Geldiniz Ekranı" yeniden açar.
Wi‑Fi, görünüm ve duvar kâğıdı Sistem (servis.py) üzerinden; kilit kodu kabuğun KodAyari ekranıyla; Yüz Tanıma Yuz ile.
"""
import glob
import os
import pwd
import re
import shutil
import subprocess
import time

from PySide6.QtCore import QObject, Signal, Slot, Property

from .servis import arka

DURUM = os.path.expanduser("~/.config/angora/hosgeldiniz")
AD_YARDIMCI = "/usr/lib/angora/angora-tam-ad"
ANGORA_AVATAR = "/usr/share/angora/angora-avatar.png"


def _calistir(komut, zaman=30):
    try:
        r = subprocess.run(komut, capture_output=True, text=True, timeout=zaman)
        return r.returncode, (r.stdout + r.stderr).strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return 127, str(e)


class KarsilamaArka(QObject):
    degisti = Signal()
    sonuc = Signal(str, bool, str)       # tür (dil | saat | ad), başarılı mı, ileti

    def __init__(self):
        super().__init__()

    gerekli = Property(bool, lambda s: not os.path.exists(DURUM), notify=degisti)

    @Slot()
    def bitir(self):
        os.makedirs(os.path.dirname(DURUM), exist_ok=True)
        with open(DURUM, "w", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S\n"))
        self.degisti.emit()

    # ── Dil ve bölge (polkit kuralı: 50-angora-mobil.rules, parola sormaz) ──
    @Slot(result=str)
    def dil(self):
        k, c = _calistir(["localectl", "status"], 5)
        for s in c.splitlines():
            if "LANG=" in s:
                return s.split("LANG=", 1)[1].split()[0]
        return os.environ.get("LANG", "")

    @Slot(str)
    def dilAyarla(self, dil):
        import re
        if not re.match(r"^[a-z]{2,3}_[A-Z]{2}\.UTF-8$", dil or ""):
            return
        arka(lambda: _calistir(["localectl", "set-locale", "LANG=" + dil]),
             lambda r: self.sonuc.emit("dil", r[0] == 0, r[1]))

    @Slot(str)
    def saatDilimiAyarla(self, dilim):
        arka(lambda: _calistir(["timedatectl", "set-timezone", dilim]),
             lambda r: self.sonuc.emit("saat", r[0] == 0, r[1]))

    # ── Ad ve hesap resmi ────────────────────────────────────────
    @Slot(result=str)
    def tamAd(self):
        return pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0]

    @Slot(str)
    def tamAdAyarla(self, ad):
        """GECOS tam adı. chfn kendi hesabı için de parola sorar; yardımcı (sudoers kuralıyla) yalnız çağıranın
        adını değiştirir."""
        ad = " ".join(ad.replace(",", " ").replace(":", " ").split())[:64]
        if not ad or ad == self.tamAd():
            return
        arka(lambda: _calistir(["sudo", "-n", AD_YARDIMCI, ad]),
             lambda r: self.sonuc.emit("ad", r[0] == 0, r[1]))

    @Slot(result=str)
    def avatar(self):
        """Hesap resmi. Kurulumun koyduğu Angora avatarının kopyasıysa Angora avatarının kendi yolu döner
        (seçeneklerde aynı resim iki kez görünmesin)."""
        y = os.path.expanduser("~/.face")
        if not os.path.exists(y):
            return ""
        try:
            import filecmp
            if filecmp.cmp(y, ANGORA_AVATAR, shallow=False):
                return "file://" + ANGORA_AVATAR
        except OSError:
            pass
        return "file://" + y

    @Slot(str, result=bool)
    def avatarAyarla(self, yol):
        if yol.startswith("file://"):
            yol = yol[7:]
        try:
            hedef = os.path.expanduser("~/.face")
            shutil.copyfile(yol, hedef + ".yeni")
            os.chmod(hedef + ".yeni", 0o644)
            os.replace(hedef + ".yeni", hedef)
            return True
        except OSError:
            return False

    @Slot(result="QVariantList")
    def resimler(self):
        """Hesap resmi seçmek için: Resimler klasöründeki fotoğraflar (en yeniler önce, en çok 24)."""
        dizinler = set()
        k, c = _calistir(["xdg-user-dir", "PICTURES"], 5)
        if k == 0 and c and c != os.path.expanduser("~"):
            dizinler.add(c)
        dizinler.update(os.path.expanduser(d) for d in ("~/Resimler", "~/Pictures"))
        l = []
        for d in dizinler:
            for uz in ("jpg", "jpeg", "png", "JPG", "JPEG", "PNG"):
                l += glob.glob(os.path.join(d, "**", "*." + uz), recursive=True)
        # Ekran görüntüleri hesap resmi adayı değildir
        l = [y for y in set(l) if not re.search(r"ekran.g[öo]r[üu]nt|screenshot", y, re.I)]
        l = sorted(l, key=lambda y: os.path.getmtime(y), reverse=True)[:24]
        return ["file://" + y for y in l]

    @Slot(result=str)
    def cekimYolu(self):
        """Ön kamerayla çekilen hesap resminin kaydedileceği yer."""
        return os.path.expanduser("~/.cache/angora/hesap-resmi-%d.jpg" % int(time.time()))

    @Slot(result="QVariantList")
    def duvarKagitlari(self):
        """Fotoğraf duvar kâğıtları (küçük önizleme + tam boy), sonra Angora'nın kendi duvar kâğıtları."""
        k = "/usr/share/backgrounds/angora"
        l = []
        for kucuk in sorted(glob.glob(os.path.join(k, "foto", "*.k.jpg"))):
            tam = kucuk[:-6] + ".jpg"
            if os.path.exists(tam):
                l.append({"kucuk": "file://" + kucuk, "yol": tam})
        for ad in ("kapadokya", "bogaz", "tiftik", "gece", "acik"):
            y = os.path.join(k, ad + ".jpg")
            if os.path.exists(y):
                l.append({"kucuk": "file://" + y, "yol": y})
        return l
