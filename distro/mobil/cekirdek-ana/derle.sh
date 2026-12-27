#!/usr/bin/env bash
# AngoraOS Mark10-ana: TB-X606F için ANA HAT (Linux 7.3.4) deneme çekirdeği — tek komutla derleme.
# Üretim tablet çekirdeği değildir (o: distro/mobil/cekirdek/, 4.9.302 + halium). Hiçbir aygıta yazmaz/flaşlamaz.
#
#   derle.sh [ozgun_boot.img]
#
#   1. kaynak    : $IS/linux-<sürüm> yoksa /root/k/linux-<sürüm>.tar.xz'ten, o da yoksa distro/kernel/fetch.sh ile
#   2. yamalar   : yamalar/*.patch (ad sırasıyla; zaten uygulanmış olan atlanır)
#   3. dts       : dts/*.dts → arch/arm64/boot/dts/mediatek/
#   4. ayar      : arm64 defconfig + angora-mark10-mobil-ana.config (merge_config.sh), eksik kalan seçenekler raporlanır
#   5. derleme   : clang/lld (LLVM=1), Image.gz + dtb  (MODULLER=1 ise modüller de)
#   6. çıktı     : Image.gz-dtb (LK'nın beklediği eklenmiş dtb), dt.img (Android DT tablosu, boot.img v2 dtb alanı)
#   7. tanı      : tani/init + arm64 busybox → tani-initramfs.cpio.gz (USB ağı + telnet + ekranda günlük)
#   8. boot.img  : (yalnız özgün boot.img verilirse) başlık/adresler korunarak angora-ana-boot.img
#
#   Ortam: IS=/root/mobil/cekirdek-ana  J=<iş parçacığı>  MODULLER=1  ADIMLAR="kaynak yama ayar derle cikti tani boot"
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
DEPO="$(cd "$BU/../../.." && pwd)"
VER="$(cat "$DEPO/distro/kernel/VERSION")"
IS="${IS:-/root/mobil/cekirdek-ana}"
SRC="$IS/linux-$VER"
OUT="$IS/build"
C="$IS/cikti"
J="${J:-$(nproc)}"
OZGUN="${1:-}"
DTB_AD="mt8768-lenovo-achilles6-row-wifi"
CMDLINE="console=tty0 clk_ignore_unused pd_ignore_unused regulator_ignore_unused loglevel=7 panic=5"
ADIMLAR="${ADIMLAR:-kaynak yama ayar derle cikti tani boot}"
# LOCALVERSION= (boş) : git ağacında sürüme "+" eklenmesin
MK=(make -C "$SRC" O="$OUT" ARCH=arm64 LLVM=1 LOCALVERSION= -j"$J")
log() { echo "derle-ana: $*" >&2; }
mkdir -p "$IS" "$C"

adim_kaynak() {
  [ -d "$SRC" ] && { log "kaynak hazır: $SRC"; return; }
  if [ -f "/root/k/linux-$VER.tar.xz" ]; then
    log "kaynak /root/k/linux-$VER.tar.xz'ten açılıyor"; tar xf "/root/k/linux-$VER.tar.xz" -C "$IS"
  else
    bash "$DEPO/distro/kernel/fetch.sh" "$IS"
  fi
}

adim_yama() {
  cd "$SRC"
  # Uygulanan yamalar ağaçta kayıtlı (.angora-ana-yamalar): sonraki yamalar öncekilerin bağlamını değiştirdiği için
  # "tersini dene" sınaması güvenilir değil. Uygulanamayan yama derlemeyi durdurur.
  local kayit="$SRC/.angora-ana-yamalar"; touch "$kayit"
  for y in "$BU"/yamalar/*.patch; do
    [ -f "$y" ] || continue
    local ad; ad="$(basename "$y")"
    grep -qxF "$ad" "$kayit" && continue
    patch -p1 -N -s --no-backup-if-mismatch <"$y" || { log "HATA: yama uygulanamadı: $ad"; exit 1; }
    echo "$ad" >>"$kayit"; log "uygulandı: $ad"
  done
  local hedef=arch/arm64/boot/dts/mediatek
  for d in "$BU"/dts/*.dts; do
    cp "$d" "$hedef/"
    local ad; ad="$(basename "$d" .dts)"
    grep -q "$ad.dtb" "$hedef/Makefile" || echo "dtb-\$(CONFIG_ARCH_MEDIATEK) += $ad.dtb" >>"$hedef/Makefile"
  done
}

adim_ayar() {
  mkdir -p "$OUT"
  "${MK[@]}" defconfig >/dev/null
  (cd "$OUT" && KCONFIG_CONFIG=.config "$SRC/scripts/kconfig/merge_config.sh" -m -O "$OUT" .config "$BU/angora-mark10-mobil-ana.config" >/dev/null)
  "${MK[@]}" olddefconfig >/dev/null
  # Parçada istenip .config'e girmeyen seçenekler (bağımlılık eksik / adı değişmiş)
  local eksik=0
  while IFS= read -r satir; do
    case "$satir" in CONFIG_*=*) ;; *) continue ;; esac
    grep -qxF "$satir" "$OUT/.config" || { log "UYARI ayar tutmadı: $satir"; eksik=$((eksik+1)); }
  done <"$BU/angora-mark10-mobil-ana.config"
  log "ayar tamam ($eksik seçenek tutmadı) → $OUT/.config"
}

adim_derle() {
  local hedefler=(Image.gz "mediatek/$DTB_AD.dtb")
  [ "${MODULLER:-0}" = 1 ] && hedefler+=(modules)
  log "derleniyor: ${hedefler[*]} (-j$J)"
  "${MK[@]}" "${hedefler[@]}"
}

# Android DT tablosu (mkdtboimg biçimi, tek giriş) — tabletteki boot.img'in dtb alanıyla aynı düzen [UT]
dt_tablosu() {
  python3 - "$1" "$2" <<'PY'
import struct, sys
dtb = open(sys.argv[1], "rb").read()
hs, es = 32, 32
off = hs + es
hdr = struct.pack(">8I", 0xd7b7ab1e, off + len(dtb), hs, es, 1, hs, 2048, 0)
ent = struct.pack(">8I", len(dtb), off, 0, 0, 0, 0, 0, 0)
open(sys.argv[2], "wb").write(hdr + ent + dtb)
PY
}

adim_cikti() {
  local b="$OUT/arch/arm64/boot"
  cp "$b/Image.gz" "$C/Image.gz"
  cp "$b/dts/mediatek/$DTB_AD.dtb" "$C/$DTB_AD.dtb"
  cat "$C/Image.gz" "$C/$DTB_AD.dtb" >"$C/Image.gz-dtb"
  dt_tablosu "$C/$DTB_AD.dtb" "$C/dt.img"
  cp "$OUT/.config" "$C/config-$VER-angora-mark10-ana"
  cp "$OUT/System.map" "$C/System.map"
  "${MK[@]}" -s kernelrelease >"$C/SURUM"
  (cd "$C" && sha256sum Image.gz Image.gz-dtb dt.img "$DTB_AD.dtb" >SHA256SUMS)
  log "çıktılar: $C ($(cat "$C/SURUM"))"
}

# arm64 statik busybox: Debian trixie busybox-static paketi (önbellekli)
busybox_al() {
  local bb="$IS/tani-on/busybox"
  [ -x "$bb" ] && { echo "$bb"; return; }
  mkdir -p "$IS/tani-on" && cd "$IS/tani-on"
  local ayna=https://deb.debian.org/debian
  curl -fsSL "$ayna/dists/trixie/main/binary-arm64/Packages.xz" | xz -d >Packages
  local yol; yol=$(awk '/^Package: busybox-static$/{p=1} p&&/^Filename:/{print $2; exit}' Packages)
  curl -fsSLO "$ayna/$yol"
  dpkg-deb -x "$(basename "$yol")" x
  cp "$(find x -name busybox -type f | head -1)" "$bb" && chmod 755 "$bb"; rm -rf x Packages
  [ -x "$bb" ] || { log "HATA: arm64 busybox alınamadı"; exit 1; }
  echo "$bb"
}

adim_tani() {
  local bb; bb="$(busybox_al)"
  local k; k="$(mktemp -d)"
  mkdir -p "$k"/{bin,sbin,dev,proc,sys,tmp,etc,mnt,run,usr/bin,usr/sbin}
  cp "$bb" "$k/bin/busybox"
  cp "$BU/tani/init" "$k/init"; chmod 755 "$k/init"
  (cd "$k" && find . | cpio -o -H newc --quiet | gzip -9 >"$C/tani-initramfs.cpio.gz")
  rm -rf "$k"
  log "tanı initramfs: $C/tani-initramfs.cpio.gz"
}

adim_boot() {
  [ -n "$OZGUN" ] || { log "boot: özgün boot.img verilmedi, atlandı (ör. derle.sh /root/mobil/yedek/boot.img)"; return; }
  local PY="python3 $DEPO/distro/mobil/bootimg.py"
  local t; t="$(mktemp -d)"
  $PY ac "$OZGUN" "$t/bol" >/dev/null
  cp "$C/dt.img" "$t/bol/dtb"            # boot.img v2 dtb alanı: bizim DT tablomuz
  # ZORUNLU: MTK LK çekirdeğin 64 bit olduğunu boot.img komut satırındaki "bootopt=64S3,32N2,64N2"den anlar.
  # Bu silinirse LK arm64 çekirdeğe AArch32 kipinde atlar → anında çöküş, bekçi sıfırlaması (2026-11-15 ilk deneme).
  local bootopt; bootopt=$(python3 -c 'import json,sys; b=json.load(open(sys.argv[1])); print(" ".join(p for p in (b["cmdline"]+" "+b.get("extra_cmdline","")).split() if p.startswith("bootopt=")))' "$t/bol/baslik.json")
  [ -n "$bootopt" ] || bootopt="bootopt=64S3,32N2,64N2"
  $PY paketle "$t/bol" "$C/angora-ana-boot.img" --kernel "$C/Image.gz-dtb" \
      --ramdisk "$C/tani-initramfs.cpio.gz" --cmdline "$bootopt $CMDLINE${CMDLINE_EK:+ $CMDLINE_EK}" --sinir 33554432 >&2
  $PY goster "$C/angora-ana-boot.img" >&2
  (cd "$C" && sha256sum angora-ana-boot.img >angora-ana-boot.img.sha256)
  rm -rf "$t"
  log "boot.img hazır (FLAŞLANMADI): $C/angora-ana-boot.img — deneme: fastboot boot angora-ana-boot.img"
}

basla=$(date +%s)
for a in $ADIMLAR; do
  log "══ $a ══"
  "adim_$a"
done
log "bitti ($(( $(date +%s) - basla )) sn)"
