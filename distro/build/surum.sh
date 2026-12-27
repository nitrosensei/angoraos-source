#!/bin/bash
# Her ISO derlemesinde sürümü ve Mark'ı birer artırır ve kök dosya sistemine işler.
# Kullanım: surum.sh <rootfs> [iso-work]   →   stdout: "SURUM MARK" (ör. "0.3 3")
# Sayaç kalıcıdır: $SURUM_DOSYASI (varsayılan /root/iso/SURUM). Yoksa depodaki distro/SURUM'dan başlar.
# Sürüm 0.N → 0.(N+1); 0.99'dan sonra 1.0'a geçer. Mark her derlemede +1.
# Not: Mark işletim sistemi kuşağıdır; kernel adı (7.x-angora-mark10) kernel yeniden derlenince değişir.
set -e
R=${1:?rootfs gerekli}; W=${2:-}
DOSYA=${SURUM_DOSYASI:-/root/iso/SURUM}
DEPO=$(cd "$(dirname "$0")/../.." && pwd)
[ -f "$DOSYA" ] || cp "$DEPO/distro/SURUM" "$DOSYA" 2>/dev/null || printf 'SURUM=0.1\nMARK=1\n' > "$DOSYA"
# shellcheck disable=SC1090
. "$DOSYA"
ANA=${SURUM%%.*}; ALT=${SURUM#*.}
ALT=$((10#$ALT + 1)); [ "$ALT" -gt 99 ] && { ANA=$((ANA + 1)); ALT=0; }
SURUM="$ANA.$ALT"; MARK=$((MARK + 1))
TARIH=$(TZ=Europe/Istanbul date +%Y-%m-%d)
printf 'SURUM=%s\nMARK=%s\nTARIH=%s\n' "$SURUM" "$MARK" "$TARIH" > "$DOSYA"
cp "$DOSYA" "$DEPO/distro/SURUM" 2>/dev/null || true

AD="AngoraOS $SURUM"
OS="$R/usr/lib/os-release"
if [ -f "$OS" ]; then
  sed -i -e "s/^PRETTY_NAME=.*/PRETTY_NAME=\"$AD\"/" \
         -e "s/^VERSION=.*/VERSION=\"$SURUM (Mark$MARK)\"/" \
         -e "s/^VERSION_ID=.*/VERSION_ID=\"$SURUM\"/" \
         -e "s/^VERSION_CODENAME=.*/VERSION_CODENAME=mark$MARK/" "$OS"
  grep -q '^BUILD_ID=' "$OS" && sed -i "s/^BUILD_ID=.*/BUILD_ID=$TARIH/" "$OS" || echo "BUILD_ID=$TARIH" >> "$OS"
fi
printf '%s \\n \\l\n\n' "$AD" > "$R/etc/issue"
printf '%s\n' "$AD" > "$R/etc/issue.net"
printf '%s\n' "$SURUM" > "$R/etc/angora_version"
printf 'DISTRIB_ID=Angora\nDISTRIB_RELEASE=%s\nDISTRIB_CODENAME=mark%s\nDISTRIB_DESCRIPTION="%s"\n' "$SURUM" "$MARK" "$AD" > "$R/etc/lsb-release"
printf '\n%s (Mark%s) — Angora GNU/Linux\nAçık kaynak ve ücretsiz. https://angora.org.tr\n\n' "$AD" "$MARK" > "$R/etc/motd"
# Canlı ISO açılış menüsü
if [ -n "$W" ] && [ -f "$W/boot/grub/grub.cfg" ]; then
  sed -i -E "s/AngoraOS [0-9]+\.[0-9]+( \(Mark[0-9]+\))?/AngoraOS $SURUM (Mark$MARK)/g" "$W/boot/grub/grub.cfg"
fi
echo "$SURUM $MARK"
