"""Uzak Masaüstü: ağdaki bilgisayarları bulma.
  mDNS/Bonjour (avahi-browse, avahi-utils): _rfb (VNC, macOS Ekran Paylaşma), _rdp, _ssh, _sftp-ssh
  Hızlı tarama (kullanıcı başlatır): yerel /24 ağında 3389, 5900, 22 numaralı bağlantı noktaları; iptal edilebilir."""
import concurrent.futures as cf
import ipaddress
import re
import shutil
import socket
import subprocess
import threading

MDNS_TURLERI = {"_rdp._tcp": "rdp", "_rfb._tcp": "vnc", "_ssh._tcp": "ssh", "_sftp-ssh._tcp": "ssh", "_spice._tcp": "spice"}
# Yalnızca bilgisayarın türünü anlamak için bakılan mDNS hizmetleri (bağlantı türü değiller):
#   _device-info: macOS "model=MacBookPro18,1" yayınlar; AngoraOS "model=AngoraOS" (kur.sh: avahi hizmet dosyası)
#   _workstation: Linux'ta avahi-daemon varsayılan olarak yayınlar · _adb-tls-connect: Android kablosuz hata ayıklama
#   _smb: dosya paylaşımı; TXT'siz olduğundan yalnızca model bilgisiyle birlikte kullanılır
IPUCU_TURLERI = ["_device-info._tcp", "_workstation._tcp", "_adb-tls-connect._tcp", "_smb._tcp"]
TARAMA_PORTLARI = {3389: "rdp", 5900: "vnc", 22: "ssh"}
# Taramada yalnızca türü anlamak için denenen noktalar: 135 (Windows RPC), 88 (macOS Kerberos, Ekran Paylaşma açıkken)
IPUCU_PORTLARI = (135, 88)


def _txt(ham):
    """avahi-browse -p TXT alanı: '"model=MacBookPro18,1" "osxvers=21"' → {"model": "MacBookPro18,1", ...}"""
    d = {}
    for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', ham or ""):
        k, _, v = _mdns_ad(m.group(1)).partition("=")
        d[k.strip().lower()] = v.strip()
    return d


def model_isletim(model):
    m = (model or "").lower()
    if not m:
        return ""
    if "angora" in m:
        return "angora"
    if m.startswith(("mac", "imac", "xserve", "rackmac")) or "macbook" in m:
        return "mac"
    if "windows" in m:
        return "windows"
    if "android" in m:
        return "android"
    if "linux" in m:
        return "linux"
    return ""


def isletim_tahmin(acik):
    """Açık bağlantı noktalarından (küme) tür tahmini; emin olunamazsa boş."""
    if 135 in acik or (3389 in acik and 22 not in acik):
        return "windows"
    if 88 in acik and 5900 in acik:
        return "mac"
    if 22 in acik and 3389 not in acik:
        return "linux"
    return ""


def avahi_var():
    return bool(shutil.which("avahi-browse"))


def _mdns_ad(ham):
    """avahi-browse -p kaçışlarını çözer: "Ali\\'nin\\032Mac" → "Ali'nin Mac"."""
    return re.sub(r"\\(\d{3})", lambda m: chr(int(m.group(1))), ham).replace("\\.", ".").replace("\\\\", "\\")


def mdns_ara(zaman=6):
    """[{ad, adres, port, protokol, makine, kaynak, isletim}] — aynı makine/protokol birleştirilir; IPv4 önce.
    isletim: angora | mac | windows | linux | android | "" (bilinmiyor)."""
    if not avahi_var():
        return []
    sonuclar = {}
    ipucu = {}                                # makine → {"model": .., "turler": set()}
    kilit = threading.Lock()

    def tara(tur):
        try:
            r = subprocess.run(["avahi-browse", "-rpt", tur], capture_output=True, text=True, timeout=zaman)
            cikti = r.stdout
        except (OSError, subprocess.TimeoutExpired) as e:
            cikti = getattr(e, "stdout", "") or ""
            if isinstance(cikti, bytes):
                cikti = cikti.decode("utf-8", "replace")
        for s in cikti.splitlines():
            p = s.split(";")
            if len(p) < 9 or p[0] != "=":
                continue
            aile, ad, makine, adres, port = p[2], _mdns_ad(p[3]), p[6], p[7], p[8]
            txt = _txt(";".join(p[9:]))
            with kilit:
                i = ipucu.setdefault(makine.lower(), {"model": "", "turler": set(), "os": ""})
                i["turler"].add(tur)
                i["model"] = i["model"] or txt.get("model", "")
                i["os"] = i["os"] or txt.get("os", "")
            if tur not in MDNS_TURLERI:
                continue
            if adres.startswith("fe80:") and aile == "IPv6":
                continue                      # bağlantı-yerel IPv6 arabirim kimliği ister; IPv4'ü tercih et
            protokol = MDNS_TURLERI[tur]
            anahtar = (makine.lower(), protokol)
            with kilit:
                eski = sonuclar.get(anahtar)
                if eski and eski["aile"] == "IPv4":
                    continue
                sonuclar[anahtar] = {"ad": ad, "adres": adres, "port": int(port or 0), "protokol": protokol,
                                     "makine": makine, "kaynak": "mdns", "aile": aile}

    is_parcaciklari = [threading.Thread(target=tara, args=(t,), daemon=True) for t in list(MDNS_TURLERI) + IPUCU_TURLERI]
    for t in is_parcaciklari:
        t.start()
    for t in is_parcaciklari:
        t.join(zaman + 1)
    for s in sonuclar.values():
        i = ipucu.get(s["makine"].lower()) or {"model": "", "turler": set(), "os": ""}
        tur = model_isletim(i["os"]) or model_isletim(i["model"])
        if not tur:
            if "_adb-tls-connect._tcp" in i["turler"]:
                tur = "android"
            elif "_workstation._tcp" in i["turler"]:
                tur = "linux"
            elif "_rdp._tcp" in i["turler"]:
                tur = "windows"           # Linux RDP sunucuları avahi ile _workstation da yayınlar
        s["isletim"] = tur
        s["model"] = i["model"]
    return sorted(sonuclar.values(), key=lambda s: (s["ad"].lower(), s["protokol"]))


def yerel_aglar():
    """[(kendi_adresim, ipaddress.IPv4Network)] — yalnızca özel ağlar, en çok /24 (büyük ağların tamamı taranmaz)."""
    sonuc = []
    try:
        r = subprocess.run(["ip", "-4", "-o", "addr", "show", "scope", "global"], capture_output=True, text=True, timeout=3)
        for m in re.finditer(r"inet (\d+\.\d+\.\d+\.\d+)/(\d+)", r.stdout):
            sonuc.append((m.group(1), int(m.group(2))))
    except (OSError, subprocess.TimeoutExpired):
        pass
    if not sonuc:
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.connect(("192.0.2.1", 9))          # paket gönderilmez; yalnızca çıkış arabirimi seçilir
            sonuc.append((s.getsockname()[0], 24))
            s.close()
        except OSError:
            pass
    aglar = []
    for adres, onek in sonuc:
        ip = ipaddress.IPv4Address(adres)
        if not ip.is_private or ip.is_loopback:
            continue
        ag = ipaddress.IPv4Network("%s/%d" % (adres, max(onek, 24)), strict=False)
        if all(ag != a for _, a in aglar):
            aglar.append((adres, ag))
    return aglar


def yerel_adresler():
    return [a for a, _ in yerel_aglar()]


class Tarayici:
    """Yerel ağda bağlantı noktası taraması. ilerleme(oran, bulunan_sayisi) ve bitti(liste) iş parçacığından çağrılır."""

    def __init__(self, ilerleme, bitti, zaman_asimi=0.4):
        self._iptal = threading.Event()
        self._ilerleme, self._bitti, self._zaman = ilerleme, bitti, zaman_asimi

    def iptal(self):
        self._iptal.set()

    def _dene(self, ip, port):
        if self._iptal.is_set():
            return None
        try:
            with socket.create_connection((ip, port), timeout=self._zaman):
                return (ip, port)
        except OSError:
            return None

    def baslat(self):
        threading.Thread(target=self._calis, daemon=True).start()

    def _calis(self):
        hedefler = []
        for _, ag in yerel_aglar():
            for ip in ag.hosts():
                for port in list(TARAMA_PORTLARI) + list(IPUCU_PORTLARI):
                    hedefler.append((str(ip), port))
        acik = []
        toplam = max(1, len(hedefler))
        with cf.ThreadPoolExecutor(max_workers=96) as havuz:
            isler = [havuz.submit(self._dene, ip, port) for ip, port in hedefler]
            for i, f in enumerate(cf.as_completed(isler)):
                if self._iptal.is_set():
                    for x in isler:
                        x.cancel()
                    break
                r = f.result()
                if r:
                    acik.append(r)
                if i % 24 == 0 or r:
                    self._ilerleme((i + 1) / toplam, len({a for a, p in acik if p in TARAMA_PORTLARI}))
        # Adlar: ters DNS (çoğu ev ağında yönlendirici + mDNS ile .local adı verir); 2 sn'den uzun beklenmez
        portlar = {}
        for ip, port in acik:
            portlar.setdefault(ip, set()).add(port)
        acik = [(ip, port) for ip, port in acik if port in TARAMA_PORTLARI]
        ipler = sorted({a for a, _ in acik}, key=lambda a: tuple(int(x) for x in a.split(".")))
        adlar = {}
        if ipler and not self._iptal.is_set():
            havuz = cf.ThreadPoolExecutor(max_workers=32)
            gelecek = {havuz.submit(_ters_dns, ip): ip for ip in ipler}
            bitenler, _ = cf.wait(gelecek, timeout=2.0)
            for f in bitenler:
                adlar[gelecek[f]] = f.result()
            havuz.shutdown(wait=False, cancel_futures=True)
        sonuc = []
        for ip, port in sorted(acik, key=lambda x: (tuple(int(p) for p in x[0].split(".")), x[1])):
            sonuc.append({"ad": adlar.get(ip) or ip, "adres": ip, "port": port, "protokol": TARAMA_PORTLARI[port],
                          "makine": adlar.get(ip) or "", "kaynak": "tarama", "aile": "IPv4",
                          "isletim": isletim_tahmin(portlar.get(ip, set())), "model": ""})
        self._bitti(sonuc, self._iptal.is_set())


def yokla(host, varsayilan="rdp", zaman_asimi=0.8):
    """Kullanıcı yalnızca bilgisayar adını yazdığında bağlantı türünü (ve bilgisayarın türünü) bulur: 3389, 5900, 22
    (+ 135, 88 ipuçları) aynı anda denenir; öncelik RDP → VNC → SSH. Yanıt yoksa varsayılan (RDP).
    → {"protokol": .., "isletim": ..}"""
    acik = {}

    def dene(port):
        try:
            with socket.create_connection((host, port), timeout=zaman_asimi):
                acik[port] = True
        except OSError:
            pass
    isler = [threading.Thread(target=dene, args=(pt,), daemon=True) for pt in (3389, 5900, 22) + IPUCU_PORTLARI]
    for t in isler:
        t.start()
    for t in isler:
        t.join(zaman_asimi + 0.5)
    protokol = next((TARAMA_PORTLARI[p] for p in (3389, 5900, 22) if acik.get(p)), varsayilan)
    return {"protokol": protokol, "isletim": isletim_tahmin(set(acik)) if acik else ""}


def protokol_tahmin(host, varsayilan="rdp", zaman_asimi=0.8):
    return yokla(host, varsayilan, zaman_asimi)["protokol"]


def _ters_dns(ip):
    try:
        ad = socket.gethostbyaddr(ip)[0]
        return ad if ad and ad != ip else ""
    except OSError:
        return ""
