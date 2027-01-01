"""IP süzgeci dosyaları: eMule .dat ("1.2.3.4 - 1.2.3.9 , 000 , ad"), PeerGuardian .p2p ("ad:1.2.3.4-1.2.3.9"), düz IP ve CIDR."""
import gzip
import ipaddress
import re

ARALIK = re.compile(r"(\d{1,3}(?:\.\d{1,3}){3})\s*-\s*(\d{1,3}(?:\.\d{1,3}){3})(?:\s*,\s*(\d+))?")
EN_COK = 200_000_000          # açılmış boyut sınırı: sıkıştırma bombası belleği doldurmasın


def _ip4(s):
    # Eski listelerde baştaki sıfırlar olur (001.002.003.004); ipaddress bunları reddeder
    p = [int(x) for x in s.split(".")]
    return None if any(x > 255 for x in p) else ".".join(map(str, p))


def satir(s):
    """(ilk, son) ya da None. .dat dosyasında 127'den büyük erişim düzeyi "izinli" demektir."""
    s = s.strip()
    if not s or s[0] in "#;" or s.startswith("//"):
        return None
    m = ARALIK.search(s)
    if m:
        a, b = _ip4(m.group(1)), _ip4(m.group(2))
        if not a or not b or (m.group(3) and int(m.group(3)) > 127) or ipaddress.ip_address(a) > ipaddress.ip_address(b):
            return None
        return a, b
    try:
        n = ipaddress.ip_network(s.split()[0], strict=False)
        return str(n[0]), str(n[-1])
    except ValueError:
        return None


def oku(yol):
    ac = gzip.open if yol.endswith(".gz") else open
    with ac(yol, "rb") as f:
        veri = f.read(EN_COK + 1)
    if len(veri) > EN_COK:
        raise ValueError("Süzgeç dosyası çok büyük")
    return [a for a in map(satir, veri.decode("utf-8", "replace").splitlines()) if a]
