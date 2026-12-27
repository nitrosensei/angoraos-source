"""Okul ve Eğitim: MEB sertifikası, etkileşimli tahta (ETA) algılama ve Sınıf kipi için saf mantık.

Kök yardımcısı (bin/angora-okul) ve Ayarlar arka ucu (okul_arka.py) bunu kullanır; Qt'ye bağlı değildir, testler
(desktop/testler/test_okul.py) Windows'ta da çalışır. Komut çalıştıran işlevler çalıştırıcıyı parametre olarak alır.

MEB sertifikası: okul ağlarındaki içerik süzgeci HTTPS bağlantılarını kendi kök sertifikasıyla (fatihca) yeniden
imzalar; sertifika kurulu değilse okulda HTTPS siteleri "bağlantı güvenli değil" hatası verir. Kaynak:
https://sertifika.meb.gov.tr/MEB_SERTIFIKASI.cer (Pardus'ta eba-certs paketi). Dosya depoda
(desktop/okul/meb-fatihca.crt) ve SHA-256 parmak iziyle sabitlenmiştir: değişmiş bir dosya asla kurulmaz.
  Sistem: /usr/local/share/ca-certificates + update-ca-certificates (curl, Python, GTK/Qt uygulamaları…)
  Firefox: dağıtım politikası Certificates.Install (her profilin NSS veritabanına aktarır)
  Chromium/Chrome ve Firefox profilleri: kullanıcının NSS veritabanları (certutil; her oturum açılışında eşitlenir,
  kapatılınca aynı yoldan silinir)."""
import base64
import glob
import hashlib
import json
import os
import re

# ── MEB kök sertifikası ─────────────────────────────────────────
SERTIFIKA_KAYNAK = "/usr/share/angora/okul/meb-fatihca.crt"
SERTIFIKA_HEDEF = "/usr/local/share/ca-certificates/angora-meb-fatihca.crt"
# DC=tr, DC=gov, DC=mebca, CN=fatihca — geçerlilik 2016-03-09 → 2036-03-09 (DER dosyasının SHA-256'sı)
SERTIFIKA_SHA256 = "c4f804d093ba785debc69b5917f299fe6ea9e8aa2e6683e83f4dc9cd51c08e75"
SERTIFIKA_ADI = "MEB fatihca (AngoraOS)"       # NSS takma adı
SERTIFIKA_BITIS = "2036-03-09"
# Firefox ESR (Debian): /usr/lib/firefox-esr/distribution → /usr/share/firefox-esr/distribution. /etc/firefox/policies
# yalnız zaten varsa düzenlenir (oluşturulursa dağıtım politikalarının tamamını gölgeler).
POLITIKA_DAGITIM = ["/usr/share/firefox-esr/distribution/policies.json", "/usr/lib/firefox/distribution/policies.json"]
POLITIKA_ETC = "/etc/firefox/policies/policies.json"
NSS_ISARET = "~/.local/state/angora/meb-nss"   # bu kullanıcının NSS veritabanlarına bir kez kurduk


def pem_der(metin):
    """PEM (ya da düz DER) → DER baytları. Geçersizse b""."""
    if isinstance(metin, (bytes, bytearray)):
        if not metin.lstrip().startswith(b"-----BEGIN"):
            return bytes(metin)
        metin = metin.decode("ascii", "replace")
    m = re.search(r"-----BEGIN CERTIFICATE-----(.+?)-----END CERTIFICATE-----", metin, re.S)
    if not m:
        return b""
    try:
        return base64.b64decode("".join(m.group(1).split()), validate=True)
    except ValueError:
        return b""


def parmak_izi(der):
    return hashlib.sha256(der).hexdigest() if der else ""


def parmak_izi_goster(hex_):
    return ":".join(hex_[i:i + 2] for i in range(0, len(hex_), 2)).upper()


def sertifika_dogru(yol=SERTIFIKA_KAYNAK):
    try:
        with open(yol, "rb") as f:
            return parmak_izi(pem_der(f.read())) == SERTIFIKA_SHA256
    except OSError:
        return False


def sertifika_kurulu(hedef=SERTIFIKA_HEDEF):
    return sertifika_dogru(hedef)


def politika_ekle(veri, yol=SERTIFIKA_HEDEF):
    """policies.json içeriğine (dict) sertifika yolunu ekler; başka politikalara dokunmaz."""
    veri = dict(veri or {})
    p = dict(veri.get("policies") or {})
    s = dict(p.get("Certificates") or {})
    kur = list(s.get("Install") or [])
    if yol not in kur:
        kur.append(yol)
    s["Install"] = kur
    p["Certificates"] = s
    veri["policies"] = p
    return veri


def politika_cikar(veri, yol=SERTIFIKA_HEDEF):
    """Yalnız bizim eklediğimiz yolu çıkarır; boşalan anahtarlar silinir. Hiç politika kalmazsa {} döner."""
    veri = dict(veri or {})
    p = dict(veri.get("policies") or {})
    s = dict(p.get("Certificates") or {})
    kur = [k for k in (s.get("Install") or []) if k != yol]
    if kur:
        s["Install"] = kur
    else:
        s.pop("Install", None)
    if s:
        p["Certificates"] = s
    else:
        p.pop("Certificates", None)
    if p:
        veri["policies"] = p
    else:
        veri.pop("policies", None)
    return veri


def json_oku(yol):
    try:
        with open(yol, encoding="utf-8") as f:
            v = json.load(f)
        return v if isinstance(v, dict) else {}
    except (OSError, ValueError):
        return {}


# ── Kullanıcının NSS veritabanları (Chromium/Chrome, Firefox profilleri) ──
def nss_dizinleri(ev):
    """Var olan NSS veritabanları (cert9.db içeren dizinler). ~/.pki/nssdb yoksa Chromium ilk açılışta açar;
    kurulumda o da oluşturulur (nss_esitle)."""
    kaliplar = [".pki/nssdb", ".mozilla/firefox/*", ".mozilla/firefox-esr/*", ".var/app/*/.pki/nssdb",
                ".var/app/*/.mozilla/firefox/*", "snap/*/common/.mozilla/firefox/*"]
    l = []
    for k in kaliplar:
        for d in sorted(glob.glob(os.path.join(ev, *k.split("/")))):
            d = os.path.normpath(d)
            if os.path.isfile(os.path.join(d, "cert9.db")) and d not in l:
                l.append(d)
    return l


def nss_takma_adlari(cikti):
    """`certutil -L` çıktısından takma adlar (son sütun güven bayrakları, ör. "C,,")."""
    adlar = []
    for satir in cikti.splitlines():
        m = re.match(r"^(.*\S)\s+([A-Za-z]*,[A-Za-z]*,[A-Za-z]*)\s*$", satir)
        if m and not satir.startswith("Certificate Nickname"):
            adlar.append(m.group(1))
    return adlar


def nss_esitle(ev, kurulu, calistir, sertifika=SERTIFIKA_HEDEF):
    """Kullanıcının NSS veritabanlarını sistem durumuna uydurur. calistir(komut) → (kod, çıktı: bytes).
    kurulu: sertifikayı ekle (yoksa); değilse bizim adımızla ya da parmak iziyle eşleşen kaydı sil
    (yalnız daha önce bu kullanıcıya kurduysak: işaret dosyası). Döner: yapılan işlerin listesi."""
    isaret = NSS_ISARET.replace("~", ev, 1)
    yapilan = []
    if kurulu:
        pki = os.path.normpath(os.path.join(ev, ".pki", "nssdb"))
        if not os.path.isfile(os.path.join(pki, "cert9.db")):
            os.makedirs(pki, mode=0o700, exist_ok=True)
            if calistir(["certutil", "-N", "-d", "sql:" + pki, "--empty-password"])[0] == 0:
                yapilan.append(("olustur", pki))
        for d in nss_dizinleri(ev):
            if calistir(["certutil", "-L", "-d", "sql:" + d, "-n", SERTIFIKA_ADI])[0] == 0:
                continue
            if calistir(["certutil", "-A", "-d", "sql:" + d, "-n", SERTIFIKA_ADI, "-t", "C,,", "-i", sertifika])[0] == 0:
                yapilan.append(("ekle", d))
        os.makedirs(os.path.dirname(isaret), exist_ok=True)
        with open(isaret, "w", encoding="utf-8") as f:
            f.write(SERTIFIKA_SHA256 + "\n")
        return yapilan
    if not os.path.exists(isaret):
        return yapilan
    for d in nss_dizinleri(ev):
        kod, cikti = calistir(["certutil", "-L", "-d", "sql:" + d])
        if kod != 0:
            continue
        for ad in nss_takma_adlari(cikti.decode("utf-8", "replace") if isinstance(cikti, bytes) else cikti):
            if ad != SERTIFIKA_ADI:
                k2, der = calistir(["certutil", "-L", "-d", "sql:" + d, "-n", ad, "-r"])
                if k2 != 0 or parmak_izi(der if isinstance(der, bytes) else der.encode("latin-1")) != SERTIFIKA_SHA256:
                    continue
            if calistir(["certutil", "-D", "-d", "sql:" + d, "-n", ad])[0] == 0:
                yapilan.append(("sil", d, ad))
    try:
        os.remove(isaret)
    except OSError:
        pass
    return yapilan


# ── Etkileşimli tahta (FATİH projesi, Vestel ETA) ────────────────
# HID olmayan kameralı dokunmatik algılayıcılar: Pardus eta-touchdrv'nin udev kuralları ve çekirdek modüllerinin
# id_table'ı (https://github.com/pardus/eta-touchdrv, 0.5.1). Çekirdek 6.12'de bu kimliklerin hiçbiri yok. HID
# dokunmatikli tahtalar (hid-multitouch) sürücüsüz çalışır; onlar için yalnız ekran eşleme gerekir.
ETA_KIMLIKLERI = {
    ("6615", "0084"): "optical", ("6615", "0085"): "optical", ("6615", "0086"): "optical",
    ("6615", "0087"): "optical", ("6615", "0088"): "optical", ("6615", "0c20"): "optical",
    ("2621", "2201"): "otd", ("2621", "4501"): "otd",
}
ETA_AD = {"optical": "IRTOUCH optik (2 kameralı)", "otd": "OTD optik (4 kameralı)"}
ETA_SURUCU = ["/usr/bin/OpticalService", "/usr/bin/touchdrv_launcher"]


def _oku(yol):
    try:
        with open(yol, encoding="ascii", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def eta_tahtalari(kok="/sys/bus/usb/devices"):
    """Takılı ETA dokunmatik algılayıcıları: [{"kimlik": "6615:0085", "tur": "optical", "ad": …}]."""
    l = []
    for d in sorted(glob.glob(os.path.join(kok, "*"))):
        v, p = _oku(os.path.join(d, "idVendor")).lower(), _oku(os.path.join(d, "idProduct")).lower()
        tur = ETA_KIMLIKLERI.get((v, p))
        if tur:
            l.append({"kimlik": f"{v}:{p}", "tur": tur, "ad": ETA_AD[tur], "urun": _oku(os.path.join(d, "product"))})
    return l


def eta_surucu_kurulu(kok="/"):
    return all(os.path.exists(os.path.join(kok, y.lstrip("/"))) for y in ETA_SURUCU)


# ── Sınıf kipi: her girişte sıfırlanan öğrenci hesabı ───────────
OGRENCI = "ogrenci"
OGRENCI_AD = "Öğrenci"
OGRENCI_EV = "/home/ogrenci"
SINIF_DIZIN = "/var/lib/angora/sinif"
SINIF_ISKELET = SINIF_DIZIN + "/iskelet"
SINIF_ISARET = SINIF_DIZIN + "/hesap"          # hesabı biz açtık (kapatınca yalnız o zaman silinir)
SINIF_LOGIND = "/etc/systemd/logind.conf.d/zz-angora-sinif.conf"
PAM_SATIR = "session\toptional\tpam_exec.so quiet /usr/lib/angora/angora-okul oturum"
PAM_ISARET = "# AngoraOS Sınıf kipi (angora-okul)"
PAM_DOSYALAR = ["/etc/pam.d/sddm", "/etc/pam.d/sddm-autologin"]
PAM_PAROLASIZ = "auth\tsufficient\tpam_succeed_if.so user ingroup nopasswdlogin"
LOGIND_METIN = ("# AngoraOS Sınıf kipi: öğrenci oturumu kapanınca hesabın bütün süreçleri sonlanır (ev dizini\n"
                "# bir sonraki girişte temiz kopyadan kurulur). Diğer kullanıcılar etkilenmez.\n"
                "[Login]\nKillUserProcesses=yes\nKillOnlyUsers=" + OGRENCI + "\n")


def pam_ekle(metin):
    """sddm PAM dosyasına (1) parolasız giriş (nopasswdlogin grubu; Debian'ın sddm dosyasında genelde vardır)
    ve (2) oturum açılırken ev dizinini sıfırlayan pam_exec satırını ekler. Tekrar çağrılırsa değiştirmez."""
    satirlar = metin.splitlines()
    if PAM_ISARET in satirlar:
        return metin
    parolasiz = any("pam_succeed_if.so" in s and "nopasswdlogin" in s and not s.lstrip().startswith("#")
                    for s in satirlar)
    cikti, auth_kondu, oturum_kondu = [], parolasiz, False
    for s in satirlar:
        t = s.strip()
        if not auth_kondu and (t.startswith("auth") or t.startswith("@include common-auth")):
            cikti += [PAM_ISARET, PAM_PAROLASIZ]
            auth_kondu = True
        if not oturum_kondu and (t.startswith("session") or t.startswith("@include common-session")):
            cikti += [PAM_ISARET, PAM_SATIR]
            oturum_kondu = True
        cikti.append(s)
    if not auth_kondu:
        cikti += [PAM_ISARET, PAM_PAROLASIZ]
    if not oturum_kondu:
        cikti += [PAM_ISARET, PAM_SATIR]
    return "\n".join(cikti) + "\n"


def pam_cikar(metin):
    """pam_ekle'nin eklediklerini (işaret satırı + hemen altındaki satır) geri alır."""
    satirlar, cikti, atla = metin.splitlines(), [], False
    for s in satirlar:
        if atla:
            atla = False
            continue
        if s == PAM_ISARET:
            atla = True
            continue
        cikti.append(s)
    return "\n".join(cikti) + ("\n" if cikti else "")


def tmpfs_boyutu_mb(toplam_mb):
    """Öğrenci ev dizini bellekte: belleğin dörtte biri, 512 MB ile 4 GB arası."""
    return int(max(512, min(4096, toplam_mb // 4)))


def toplam_bellek_mb(meminfo="/proc/meminfo"):
    try:
        with open(meminfo, encoding="ascii") as f:
            for s in f:
                if s.startswith("MemTotal:"):
                    return int(s.split()[1]) // 1024
    except (OSError, ValueError, IndexError):
        pass
    return 4096


# ── Dokunmatik ekranı bir ekrana eşleme (KWin Wayland) ───────────
# KWin her girdi aygıtını /org/kde/KWin/InputDevice/<eventN> nesnesiyle açar (org.kde.KWin.InputDevice).
# "outputName" yazılınca KWin dokunuşları o ekrana eşler ve seçimi kendisi kcminputrc'ye yazar
# ([Libinput][üretici][ürün][ad] OutputName=…; kimlikler onluk). Kaynak: kwin Plasma/6.3 src/backends/libinput/device.cpp
def busctl_deger(cikti):
    """busctl get-property çıktısı → Python değeri ('s "HDMI-A-1"' → "HDMI-A-1", 'b true' → True)."""
    t = cikti.strip()
    if t.startswith("b "):
        return t[2:].strip() == "true"
    if t.startswith("s "):
        m = re.match(r'^s "(.*)"$', t, re.S)
        return m.group(1).replace('\\"', '"') if m else ""
    if t[:2] in ("u ", "i ", "d "):
        try:
            return float(t[2:]) if t[0] == "d" else int(t[2:])
        except ValueError:
            return None
    if t.startswith("as "):
        return re.findall(r'"((?:[^"\\]|\\.)*)"', t)
    return None


def _kwin(calistir, *arg):
    return calistir(["busctl", "--user"] + list(arg))


def dokunmatik_ekranlar(calistir):
    """[{"sys": "event5", "ad": "IRTOUCH …", "cikis": "HDMI-A-1"}] — yalnız dokunmatik ekranlar (touch)."""
    k, c = _kwin(calistir, "get-property", "org.kde.KWin", "/org/kde/KWin/InputDevice",
                 "org.kde.KWin.InputDeviceManager", "devicesSysNames")
    if k != 0:
        return []
    l = []
    for a in re.findall(r'"(event\d+)"', c if isinstance(c, str) else c.decode()):
        yol = "/org/kde/KWin/InputDevice/" + a

        def oku(o):
            k2, c2 = _kwin(calistir, "get-property", "org.kde.KWin", yol, "org.kde.KWin.InputDevice", o)
            return busctl_deger(c2 if isinstance(c2, str) else c2.decode()) if k2 == 0 else None
        if oku("touch") is True:
            l.append({"sys": a, "ad": oku("name") or a, "cikis": oku("outputName") or ""})
    return l


def dokunmatik_esle(calistir, sys_adi, cikis):
    if not re.fullmatch(r"event\d+", sys_adi or "") or not re.fullmatch(r"[A-Za-z0-9._-]{0,64}", cikis or ""):
        return False
    return _kwin(calistir, "set-property", "org.kde.KWin", "/org/kde/KWin/InputDevice/" + sys_adi,
                 "org.kde.KWin.InputDevice", "outputName", "s", cikis)[0] == 0


def _calistir_ikili(komut):
    import subprocess
    try:
        r = subprocess.run(komut, capture_output=True, timeout=30)
        return r.returncode, r.stdout
    except (OSError, subprocess.TimeoutExpired):
        return 127, b""


def esitle():
    """Oturum açılışında (oturum-ici) ve Ayarlar'dan: bu kullanıcının NSS veritabanlarını sistemdeki MEB
    sertifikası durumuna uydurur. certutil (libnss3-tools) yoksa sessizce çıkar."""
    import shutil
    if not shutil.which("certutil"):
        return []
    return nss_esitle(os.path.expanduser("~"), sertifika_kurulu(), _calistir_ikili)


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["esitle"]:
        for y in esitle():
            print(*y)
    else:
        print("kullanım: python3 -m angora.okul esitle", file=sys.stderr)
        sys.exit(2)
