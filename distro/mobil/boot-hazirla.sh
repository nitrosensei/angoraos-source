#!/usr/bin/env bash
# AngoraOS Mobile boot.img: tabletteki ÇALIŞAN boot.img'in çekirdeği + Angora initramfs'i + yeni komut satırı.
#
# Kullanım: boot-hazirla.sh <aygıt> <ozgun_boot.img> [iş_dizini]
#   ozgun_boot.img: tabletten okunan yedek (docs/mobil.md, "Yarın tablette deneme", adım 2). Çekirdek ve başlık
#   alanları (adresler, sayfa boyu, Lenovo'nun beklediği second_addr…) olduğu gibi korunur.
#   Çıktı: <iş_dizini>/cikti/angora-boot.img (+ .sha256) ve ne yapıldığının özeti.
#
# Hiçbir şey YAZMAZ/FLAŞLAMAZ: yalnız dosya üretir.
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
AYGIT="${1:?aygıt adı gerekli}"; OZGUN="${2:?özgün boot.img yolu gerekli}"
. "$BU/aygit/$AYGIT/aygit.conf"
IS="${3:-/root/mobil/is/$AYGIT_KOD-api$API}"
C="$IS/cikti"; mkdir -p "$C"
INITRD="$C/initrd-angora.img"
[ -f "$INITRD" ] || bash "$BU/initramfs.sh" "$AYGIT" "$IS"
PY="python3 $BU/bootimg.py"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
log() { echo "boot-hazirla: $*" >&2; }

log "özgün görüntü:"; $PY goster "$OZGUN" >&2
$PY dogrula "$OZGUN" >&2 || { log "HATA: araç bu görüntüyü bayt bayt yeniden üretemiyor; elle incelenmeli"; exit 1; }
$PY ac "$OZGUN" "$T/bol" >/dev/null
# CEKIRDEK verilirse (ör. 4.9.302-angora-mark6-mobil Image.gz-dtb) özgün çekirdeğin yerine o konur
KARG=(); [ -n "${CEKIRDEK:-}" ] && KARG=(--kernel "$CEKIRDEK")
$PY paketle "$T/bol" "$T/ara.img" --ramdisk "$INITRD" "${KARG[@]}" --sinir "$BOOT_BOLUM_BOYU" >/dev/null
SIL=(); for s in $CMDLINE_SIL; do SIL+=(--sil "$s"); done
$PY cmdline "$T/ara.img" "$C/angora-boot.img" "${SIL[@]}" --ekle "$CMDLINE_EKLE" >&2
boy=$(stat -c %s "$C/angora-boot.img")
[ "$boy" -le "$BOOT_BOLUM_BOYU" ] || { log "HATA: $boy bayt > bölüm $BOOT_BOLUM_BOYU bayt"; exit 1; }
(cd "$C" && sha256sum angora-boot.img > angora-boot.img.sha256)
cp "$OZGUN" "$C/ozgun-boot.img"; (cd "$C" && sha256sum ozgun-boot.img > ozgun-boot.img.sha256)
log "yeni görüntü:"; $PY goster "$C/angora-boot.img" >&2
log "hazır: $C/angora-boot.img ($boy / $BOOT_BOLUM_BOYU bayt). Geri dönüş görüntüsü: $C/ozgun-boot.img"
