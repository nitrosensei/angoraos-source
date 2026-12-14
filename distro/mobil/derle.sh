#!/usr/bin/env bash
# AngoraOS Mobile: tek komutla derleme (derleme kapsayıcısı, root). Hiçbir aygıta bir şey yazmaz.
#
#   derle.sh <aygıt> [ozgun_boot.img]
#     1. rootfs.sh     Debian trixie + Droidian + Angora Kabuk (arm64)
#     2. imaj.sh       ext4 görüntüsü (rootfs.img, rootfs.img.gz)
#     3. initramfs.sh  Droidian initramfs + Angora yaması
#     4. boot-hazirla.sh  (yalnız özgün boot.img verildiyse) angora-boot.img
#     5. kurtarma/derle.sh  (isteğe bağlı; ADIMLAR'a "kurtarma" eklenince) Angora Kurtarma → angora-kurtarma.img
#
#   Ör. hepsi: ADIMLAR="rootfs imaj initramfs boot kurtarma" derle.sh x606f yedek/boot.img
#
#   Ortam: API=28|29 (aygit.conf'taki öntanımlıyı ezer), DROIDIAN_SURUM=101.20261023, ADIMLAR="rootfs imaj initramfs boot"
#   Çıktılar: /root/mobil/is/<aygıt>-api<API>/cikti/
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
AYGIT="${1:?aygıt adı gerekli (ör. x606f)}"; OZGUN="${2:-}"
. "$BU/aygit/$AYGIT/aygit.conf"
[ "$AYGIT" != ornek ] || { echo "aygit/ornek bir şablondur: aygit/<kod>/ olarak kopyalayıp doldurun (docs/mobil-port.md)" >&2; exit 1; }
IS="/root/mobil/is/$AYGIT_KOD-api$API"
ADIMLAR="${ADIMLAR:-rootfs imaj initramfs boot}"
mkdir -p "$IS"
basla=$(date +%s)
for adim in $ADIMLAR; do
  echo "══ $adim ══" >&2
  case "$adim" in
    rootfs)    bash "$BU/rootfs.sh" "$AYGIT" "$IS" ;;
    imaj)      bash "$BU/imaj.sh" "$AYGIT" "$IS" ;;
    initramfs) bash "$BU/initramfs.sh" "$AYGIT" "$IS" ;;
    boot)      if [ -n "$OZGUN" ]; then bash "$BU/boot-hazirla.sh" "$AYGIT" "$OZGUN" "$IS"
               else echo "boot: özgün boot.img verilmedi, atlandı (tabletten yedek alınınca: derle.sh $AYGIT yedek/boot.img)" >&2; fi ;;
    kurtarma)  IS="$IS" bash "$BU/kurtarma/derle.sh" "$AYGIT" ;;
    *) echo "bilinmeyen adım: $adim" >&2; exit 1 ;;
  esac
done
echo "bitti ($(( ($(date +%s) - basla) / 60 )) dk): $IS/cikti" >&2
ls -la "$IS/cikti" >&2 2>/dev/null || true
