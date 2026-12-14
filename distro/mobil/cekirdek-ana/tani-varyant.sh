#!/usr/bin/env bash
# Mark10-ana tanı boot.img varyantları (FLAŞLANMAZ; deneme: fastboot boot <img>). Önce derle.sh çalışmış olmalı.
#
#   tani-varyant.sh <ozgun_boot.img>   →  $IS/cikti/tani-{1,2,3}-*.img
#
# Hepsinde: bootopt=64S3,32N2,64N2 (LK'nın 64 bit kararı), tanı initramfs'i, renk bantları (mtk_lkfb.isaret=1),
# LK bekçisi kapalı (mtk_lkfb.wdt_kapat=1: kilitlenince sıfırlanmaz, ekran kalır), panic=0 (panikte bekler),
# earlycon UART0 (test noktası varsa), ramoops (satıcıyla aynı yer).
#
#   1 tam      : bizim tam dts                     → hedeflenen yapı
#   2 satici   : özgün boot.img'in dtb'si AYNEN    → LK bizim dtb'yi mi reddediyor / dtb düzeni mi sorun?
#   3 asgari   : yalnız SoC çekirdeği dts'i         → çevre birimi sürücüsü (PMIC, eMMC, USB, I2C) mi öldürüyor?
#   4 kucuk    : 1 + küçültülmüş çekirdek (KUCUK=1)  → LK'nın gzip/çekirdek boyut sınırı mı?
#   5 avb      : 1 + stokla aynı kap (32 MiB + AVB)  → LK kısa/dipnotsuz görüntüde mi takılıyor?
#   6 sifirla  : 1 + setup_arch'ta SoC sıfırlaması   → çekirdeğin C kodu hiç çalışıyor mu? (hemen yeniden başlarsa evet)
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
DEPO="$(cd "$BU/../../.." && pwd)"
VER="$(cat "$DEPO/distro/kernel/VERSION")"
IS="${IS:-/root/mobil/cekirdek-ana}"
SRC="$IS/linux-$VER"; OUT="$IS/build"; C="$IS/cikti"
OZGUN="${1:?özgün boot.img gerekli (ör. /root/mobil/yedek/boot.img)}"
PY="python3 $DEPO/distro/mobil/bootimg.py"
log() { echo "tani-varyant: $*" >&2; }

for f in Image.gz mt8768-lenovo-achilles6-row-wifi.dtb dt.img tani-initramfs.cpio.gz; do
  [ -f "$C/$f" ] || { log "eksik: $C/$f (önce derle.sh)"; exit 1; }
done

# Asgari dts'i derle
H="$SRC/arch/arm64/boot/dts/mediatek"
cp "$BU/dts/tani/mt8768-lenovo-achilles6-asgari.dts" "$H/"
grep -q mt8768-lenovo-achilles6-asgari.dtb "$H/Makefile" || \
  echo 'dtb-$(CONFIG_ARCH_MEDIATEK) += mt8768-lenovo-achilles6-asgari.dtb' >>"$H/Makefile"
make -C "$SRC" O="$OUT" ARCH=arm64 LLVM=1 LOCALVERSION= -s mediatek/mt8768-lenovo-achilles6-asgari.dtb
cp "$OUT/arch/arm64/boot/dts/mediatek/mt8768-lenovo-achilles6-asgari.dtb" "$C/"

# Varyant 4 için küçük çekirdek (KUCUK=1): ayrı build-kucuk/ dizininde, aynı kaynak ve yamalar
if [ "${KUCUK:-0}" = 1 ]; then
  K="$IS/build-kucuk"; mkdir -p "$K"
  KM=(make -C "$SRC" O="$K" ARCH=arm64 LLVM=1 LOCALVERSION= -j"$(nproc)")
  "${KM[@]}" defconfig >/dev/null
  (cd "$K" && "$SRC/scripts/kconfig/merge_config.sh" -m -O "$K" .config \
      "$BU/angora-mark10-mobil-ana.config" "$BU/dts/tani/kucuk.config" >/dev/null)
  "${KM[@]}" olddefconfig >/dev/null
  log "küçük çekirdek derleniyor"
  "${KM[@]}" Image.gz >/dev/null
  log "küçük Image: $(stat -c %s "$K/arch/arm64/boot/Image") bayt, gz $(stat -c %s "$K/arch/arm64/boot/Image.gz") bayt"
fi

dt_tablosu() {
  python3 - "$1" "$2" <<'PY'
import struct, sys
dtb = open(sys.argv[1], "rb").read()
off = 64
open(sys.argv[2], "wb").write(struct.pack(">8I", 0xd7b7ab1e, off + len(dtb), 32, 32, 1, 32, 2048, 0)
                              + struct.pack(">8I", len(dtb), off, 0, 0, 0, 0, 0, 0) + dtb)
PY
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
$PY ac "$OZGUN" "$T/oz" >/dev/null
BOOTOPT=$(python3 -c 'import json,sys; b=json.load(open(sys.argv[1])); print(" ".join(p for p in (b["cmdline"]+" "+b.get("extra_cmdline","")).split() if p.startswith("bootopt=")))' "$T/oz/baslik.json")
[ -n "$BOOTOPT" ] || BOOTOPT="bootopt=64S3,32N2,64N2"
# Özgün çekirdeğe eklenmiş dtb (gzip sonrası kuyruk) — varyant 2 için
python3 - "$T/oz/kernel" "$T/satici.dtb" <<'PY'
import sys, zlib
d = open(sys.argv[1], "rb").read()
z = zlib.decompressobj(31); z.decompress(d)
open(sys.argv[2], "wb").write(z.unused_data)
PY
CMD="$BOOTOPT console=tty0 earlycon=uart8250,mmio32,0x11002000 keep_bootcon ignore_loglevel clk_ignore_unused pd_ignore_unused regulator_ignore_unused mtk_lkfb.isaret=1 mtk_lkfb.wdt_kapat=1 panic=0"

paket() {  # ad, eklenmiş_dtb, dt_alanı, [Image.gz], [komut satırı eki]
  local ad="$1" ek="$2" alan="$3" gz="${4:-$C/Image.gz}" cek="${5:-}" d="$T/$1"
  cp -r "$T/oz" "$d"
  cat "$gz" "$ek" >"$d/k"
  cp "$alan" "$d/dtb"
  $PY paketle "$d" "$C/tani-$ad.img" --kernel "$d/k" --ramdisk "$C/tani-initramfs.cpio.gz" \
      --cmdline "$CMD${cek:+ $cek}" --sinir 33554432 >/dev/null
  log "$C/tani-$ad.img ($(stat -c %s "$C/tani-$ad.img") bayt)"
}

# Stok görüntüyle aynı kap: 32 MiB'a doldur + stoğun vbmeta'sı ve AVB dipnotu (karma tutmaz; kilidi açık LK
# yalnız uyarır). "LK dipnotsuz/kısa görüntüde takılıyor" varsayımını sınar.
avb_kap() {
  python3 - "$1" "$OZGUN" <<'PY'
import struct, sys
yol, oz = sys.argv[1], sys.argv[2]
s = open(oz, "rb").read(); f = s[-64:]
assert f[:4] == b"AVBf"
_, vo, vs = struct.unpack(">QQQ", f[12:36])
vb = s[vo:vo + vs]
d = open(yol, "rb").read()
d += b"\0" * (-len(d) % 4096)
orig = len(d)
d += vb
d += b"\0" * (len(s) - 64 - len(d))
d += b"AVBf" + struct.pack(">IIQQQ", 1, 0, orig, orig, vs) + b"\0" * 28
assert len(d) == len(s)
open(yol, "wb").write(d)
PY
}

dt_tablosu "$C/mt8768-lenovo-achilles6-asgari.dtb" "$T/asgari-dt.img"
TAM="$C/mt8768-lenovo-achilles6-row-wifi.dtb"
paket 1-tam    "$TAM"           "$C/dt.img"
paket 2-satici "$T/satici.dtb"  "$T/oz/dtb"
paket 3-asgari "$C/mt8768-lenovo-achilles6-asgari.dtb" "$T/asgari-dt.img"
if [ -f "$IS/build-kucuk/arch/arm64/boot/Image.gz" ]; then
  paket 4-kucuk "$TAM" "$C/dt.img" "$IS/build-kucuk/arch/arm64/boot/Image.gz"
else
  log "4-kucuk atlandı: önce KUCUK=1 ile küçük çekirdeği derle (aşağıya bak)"
fi
paket 5-avb    "$TAM" "$C/dt.img"; avb_kap "$C/tani-5-avb.img"; log "tani-5-avb.img stok kabına (32 MiB + AVB) getirildi"
paket 6-sifirla "$TAM" "$C/dt.img" "$C/Image.gz" "mtk_lkfb.sifirla=0"
(cd "$C" && sha256sum tani-[1-6]-*.img >tani-SHA256SUMS)
$PY goster "$C/tani-1-tam.img" | grep -E 'cmdline|kernel  |dtb  ' >&2
log "komut satırı: $CMD"
