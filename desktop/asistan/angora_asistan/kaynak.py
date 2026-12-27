"""Kaynak sınırları: asistan ve yerel model bilgisayarı kasmasın.

systemd kullanıcı birimi angora-asistan.service, angora-asistan.slice içinde düşük öncelikle (Nice=10, IO boşta
sınıfı, CPUWeight=20) çalışır. Dilimdeki sabit sınırlar her makineye uymaz: hizmet açılışta bu makinenin çekirdek
sayısına ve belleğine göre dilimi --runtime ile ayarlar (kalıcı dosyaya yazılmaz, oturum bitince sıfırlanır).

  CPUQuota   = çekirdek sayısının yarısı (en az 1 çekirdek): model hesaplarken bile yarı işlemci kullanıcıda kalır
  MemoryHigh = belleğin %45'i (en çok 5 GiB): aşılınca çekirdek asistanı yavaşlatır, başkasını değil
  MemoryMax  = belleğin %60'ı (en çok 7 GiB): kaçak bir durumda yalnız asistan kapanır
"""
import os
import subprocess

DILIM = "angora-asistan.slice"
GIB = 1024 ** 3


def bellek_bayt():
    try:
        with open("/proc/meminfo") as f:
            for s in f:
                if s.startswith("MemTotal:"):
                    return int(s.split()[1]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    return 8 * GIB


def dilim_ayarlari(cekirdek=None, bellek=None):
    cekirdek = cekirdek or os.cpu_count() or 2
    bellek = bellek or bellek_bayt()
    kota = max(100, cekirdek * 50)
    yuksek = min(int(bellek * 0.45), 5 * GIB)
    en_cok = min(int(bellek * 0.60), 7 * GIB)
    return {"CPUQuota": f"{kota}%", "CPUWeight": "20", "IOWeight": "20",
            "MemoryHigh": str(yuksek), "MemoryMax": str(max(en_cok, yuksek + 256 * 1024 ** 2))}


def dilimi_ayarla(calistir=None):
    """systemctl --user set-property --runtime angora-asistan.slice …; başarıda True."""
    calistir = calistir or (lambda a: subprocess.run(a, capture_output=True, timeout=5).returncode)
    a = dilim_ayarlari()
    try:
        return calistir(["systemctl", "--user", "set-property", "--runtime", DILIM] +
                        [f"{k}={v}" for k, v in a.items()]) == 0
    except (OSError, subprocess.TimeoutExpired):
        return False


def oncelik_dusur():
    """systemd dışından (elle) çalıştırılınca da düşük öncelik: nice 10 ve IO boşta sınıfı."""
    try:
        if os.nice(0) < 10:
            os.nice(10 - os.nice(0))
    except (OSError, AttributeError):
        pass
    try:
        subprocess.run(["ionice", "-c", "3", "-p", str(os.getpid())], capture_output=True, timeout=3)
    except (OSError, subprocess.TimeoutExpired):
        pass


def rss_mib(pid=None):
    """Sürecin yerleşik belleği (MiB); ölçüm ve Ayarlar'daki durum satırı için."""
    try:
        with open(f"/proc/{pid or os.getpid()}/status") as f:
            for s in f:
                if s.startswith("VmRSS:"):
                    return int(s.split()[1]) / 1024
    except (OSError, ValueError):
        pass
    return 0.0
