#!/usr/bin/env python3
"""Eski sistem kalıbı (squashfs) ile güncel rootfs arasındaki farkı çıkarır (yama.sh kullanır).

Kullanım: yama_fark.py <rootfs> <eski.squashfs> <çalışma_dizini>
Çıktı (çalışma dizininde):
  degisen.txt  katmana girecek yollar (rootfs'e göre, "./" önsüz; dizinler yalnız kendisi)
  silinen.txt  eski kalıpta olup rootfs'te olmayan yollar ("/" önlü; yalnız en üstteki silinen)
Değişiklik: yeni yol, tür/kip/sahip farkı, bağlantı hedefi farkı ya da içerik farkı. İçeriği aynı kalan (yalnız
yeniden yazılmış) dosyalar katmana girmez: adaylar eski kalıptan açılıp bayt bayt karşılaştırılır."""
import filecmp
import os
import re
import shutil
import stat
import subprocess
import sys

R, S, W = sys.argv[1].rstrip("/"), sys.argv[2], sys.argv[3]
# Deneme izleri ve çalışma anı verileri katmana girmez (Mark6 derlemesinde de dışarıdaydılar ya da önemsizler)
DISARI = ("proc", "sys", "dev", "run", "tmp", "var/tmp", "var/cache/apt", "var/log", "var/lib/apt/lists",
          "root/.cache", "var/cache/man", "var/cache/fontconfig/.tmp")


def disarida(yol):
    return any(yol == d or yol.startswith(d + "/") for d in DISARI)


TUR = {"d": stat.S_IFDIR, "-": stat.S_IFREG, "l": stat.S_IFLNK, "c": stat.S_IFCHR, "b": stat.S_IFBLK,
       "p": stat.S_IFIFO, "s": stat.S_IFSOCK}


def kip_coz(k):
    """'drwxr-sr-x' → st_mode."""
    m = TUR[k[0]]
    bitler = [(stat.S_IRUSR, "r"), (stat.S_IWUSR, "w"), (stat.S_IXUSR, "x"), (stat.S_IRGRP, "r"), (stat.S_IWGRP, "w"),
              (stat.S_IXGRP, "x"), (stat.S_IROTH, "r"), (stat.S_IWOTH, "w"), (stat.S_IXOTH, "x")]
    for i, (b, h) in enumerate(bitler):
        c = k[1 + i]
        if c in (h, "s", "t"):
            m |= b
    if k[3] in "sS":
        m |= stat.S_ISUID
    if k[6] in "sS":
        m |= stat.S_ISGID
    if k[9] in "tT":
        m |= stat.S_ISVTX
    return m


# ── Eski kalıbın listesi ──────────────────────────────────────────
lst = subprocess.run(["unsquashfs", "-lln", "-n", "-d", "", S], capture_output=True, text=True, errors="surrogateescape")
desen = re.compile(r"^(\S{10}) (\d+)/(\d+)\s+(\S+) \d{4}-\d\d-\d\d \d\d:\d\d (/.*)$")
eski = {}
for s in lst.stdout.splitlines():
    m = desen.match(s)
    if not m:
        continue
    kip, uid, gid, boy, yol = m.groups()
    hedef = None
    if kip[0] == "l":
        yol, _, hedef = yol.partition(" -> ")
    eski[yol.lstrip("/")] = (kip_coz(kip), int(uid), int(gid), boy, hedef)
if len(eski) < 1000:
    sys.exit("yama_fark: eski kalıp listesi okunamadı")

# ── rootfs'i gez ──────────────────────────────────────────────────
degisen, karsilastir = [], []
gorulen = set()
for kok, dizinler, dosyalar in os.walk(R):
    goreli_kok = os.path.relpath(kok, R)
    goreli_kok = "" if goreli_kok == "." else goreli_kok
    dizinler[:] = [d for d in dizinler if not disarida(os.path.join(goreli_kok, d))]
    for ad in dizinler + [f for f in dosyalar if not disarida(os.path.join(goreli_kok, f))]:
        g = os.path.join(goreli_kok, ad)
        gorulen.add(g)
        st = os.lstat(os.path.join(R, g))
        e = eski.get(g)
        if e is None:
            degisen.append(g)
            continue
        e_kip, e_uid, e_gid, e_boy, e_hedef = e
        if stat.S_IFMT(st.st_mode) != stat.S_IFMT(e_kip) or (st.st_uid, st.st_gid) != (e_uid, e_gid):
            degisen.append(g)
            continue
        if not stat.S_ISLNK(st.st_mode) and stat.S_IMODE(st.st_mode) != stat.S_IMODE(e_kip):
            degisen.append(g)
            continue
        if stat.S_ISLNK(st.st_mode):
            if os.readlink(os.path.join(R, g)) != e_hedef:
                degisen.append(g)
        elif stat.S_ISREG(st.st_mode):
            if str(st.st_size) != e_boy:
                degisen.append(g)
            else:
                karsilastir.append(g)
        elif stat.S_ISCHR(st.st_mode) or stat.S_ISBLK(st.st_mode):
            if f"{os.major(st.st_rdev)},{os.minor(st.st_rdev)}" != e_boy.replace(" ", ""):
                degisen.append(g)

# ── Aynı boyuttaki dosyalar: içerik karşılaştırması ───────────────
# Yalnız eski kalıbın oluşturulmasından sonra dokunulmuş (ctime) olanlar açılır; ötekiler değişmemiştir.
zaman = subprocess.run(["unsquashfs", "-s", S], capture_output=True, text=True).stdout
m = re.search(r"Creation or last append time (.+)", zaman)
olusma = float(subprocess.run(["date", "-d", m.group(1).strip(), "+%s"], capture_output=True, text=True).stdout)
adaylar = [g for g in karsilastir if os.lstat(os.path.join(R, g)).st_ctime >= olusma - 120]
A = os.path.join(W, "eski-adaylar")
shutil.rmtree(A, ignore_errors=True)
if adaylar:
    with open(os.path.join(W, "adaylar.txt"), "w", encoding="utf-8", errors="surrogateescape") as f:
        f.write("".join("/" + g + "\n" for g in adaylar))
    subprocess.run(["unsquashfs", "-n", "-q", "-d", A, "-ef", os.path.join(W, "adaylar.txt"), S],
                   stdout=subprocess.DEVNULL, check=True)
ayni = 0
for g in adaylar:
    if filecmp.cmp(os.path.join(R, g), os.path.join(A, g), shallow=False):
        ayni += 1
    else:
        degisen.append(g)
shutil.rmtree(A, ignore_errors=True)

# ── Silinenler (yalnız en üstteki) ────────────────────────────────
silinen = sorted(g for g in eski if g and not disarida(g) and g not in gorulen)
silinen_set = set(silinen)
ust = [g for g in silinen if os.path.dirname(g) not in silinen_set]

with open(os.path.join(W, "degisen.txt"), "w", encoding="utf-8", errors="surrogateescape") as f:
    f.write("".join(g + "\n" for g in sorted(set(degisen))))
with open(os.path.join(W, "silinen.txt"), "w", encoding="utf-8", errors="surrogateescape") as f:
    f.write("".join("/" + g + "\n" for g in ust))
print(f"yama_fark: {len(set(degisen))} değişen/yeni, {len(ust)} silinen (toplam {len(silinen)} yol), "
      f"{ayni} dosya yeniden yazılmış ama içeriği aynı (katmana girmedi)", file=sys.stderr)
