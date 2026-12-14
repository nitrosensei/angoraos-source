"""AngoraOS Mobile — USB bağlantı kipi (Yalnızca şarj / Tanılama portu): kabuk (mobil_arka.py) ve Ayarlar
(ayar_arka.py) ortak kullanır.

Asıl iş /usr/lib/angora/usb-modu betiğindedir (kök yetkisi; distro/mobil/oturum/usb-modu). Okuma yetkisiz yapılır
(sysfs + /etc/angora/usb-modu), değiştirme sudo -n ile (sudoers kuralı ozellestir.sh'ta), olmazsa pkexec.
Betik ya da USB gadget yoksa (masaüstü, başka aygıt) destek False döner; arayüz bu bölümü hiç göstermez.
"""
import glob
import os
import subprocess

YARDIMCI = "/usr/lib/angora/usb-modu"
AYAR = "/etc/angora/usb-modu"
GADGET = "/sys/kernel/config/usb_gadget/g1"


def _oku(yol, varsayilan=""):
    try:
        with open(yol) as f:
            return f.read().strip()
    except OSError:
        return varsayilan


def destek():
    return os.access(YARDIMCI, os.X_OK) and (os.path.isdir(GADGET) or bool(
        [u for u in glob.glob("/sys/class/udc/*") if "dummy" not in u]))


def kablo():
    """"adaptor" (şarj adaptörü), "bilgisayar" (veri taşıyan bilgisayar portu) ya da "" (takılı değil)."""
    sonuc = ""
    for p in sorted(glob.glob("/sys/class/power_supply/*")):
        if _oku(p + "/online") != "1":
            continue
        tur = _oku(p + "/type")
        if tur == "Mains":
            return "adaptor"
        if tur.startswith("USB"):
            ut = _oku(p + "/usb_type")
            if any(x in ut for x in ("[DCP]", "[PD]", "[PD_PPS]", "[C]", "[ACA]", "[Apple")):
                return "adaptor"
            sonuc = "bilgisayar"
    return sonuc


def akim_ma():
    """Kablonun izin verdiği en yüksek akım (mA; şarj yongasının seçtiği). Bilinmiyorsa 0."""
    for p in sorted(glob.glob("/sys/class/power_supply/*")):
        if _oku(p + "/type").startswith("USB") and _oku(p + "/online") == "1":
            try:
                return int(_oku(p + "/current_max", "0")) // 1000
            except ValueError:
                return 0
    return 0


def bilgi():
    """{destek, modu: "sarj"|"tani", kayitli, kablo, akim} — yetkisiz okunur."""
    if not destek():
        return {"destek": False}
    kayitli = _oku(AYAR)
    if kayitli not in ("sarj", "tani"):
        kayitli = "tani"                       # betikteki VARSAYILAN ile aynı
    modu = "tani" if _oku(GADGET + "/UDC") else "sarj"
    return {"destek": True, "modu": modu, "kayitli": kayitli, "kablo": kablo(), "akim": akim_ma()}


def ayarla(kip):
    """Kipi uygular ve kaydeder. (başarı, ileti). Uzun sürebilir: arka planda çağrılmalı."""
    if kip not in ("sarj", "tani"):
        return False, "Geçersiz seçim."
    def calis(onek):
        try:
            return subprocess.run(onek + [YARDIMCI, kip], capture_output=True, text=True, timeout=40)
        except (OSError, subprocess.TimeoutExpired):
            return None
    r = calis(["sudo", "-n"])
    if r is not None and r.returncode == 0:
        return True, ""
    # sudo kuralı yoksa (parola isterse) pkexec: kullanıcıdan yönetici izni istenir
    if r is None or r.returncode == 1 and "usb-modu:" not in (r.stderr or ""):
        p = calis(["pkexec"])
        if p is not None and p.returncode == 0:
            return True, ""
        return False, "Yönetici izni verilmedi."
    return False, "USB ayarı değiştirilemedi."
