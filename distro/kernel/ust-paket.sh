#!/usr/bin/env bash
# angora-cekirdek: güncel Angora çekirdeğini (linux-image + linux-headers) çeken üst paket.
# Çekirdek paketinin adı sürümle değişir (linux-image-7.3.8-angora-mark10); kurulu sistemler yeni ada ancak bu paket
# üzerinden geçer: her çekirdek derlemesinde sürümü yükselir, bağımlılığı yeni çekirdeği gösterir, apt yenisini kurar.
# Eski çekirdek kurulu kalır (açılış menüsünde yedek); GRUB en yeni sürümle açar.
# Kullanım: ust-paket.sh <çıktı_dizini> [revizyon]   (build.sh derlemenin sonunda çağırır)
# paketle.sh kurallarıyla aynı: bakımcı, ana sayfa, copyright, xz, kök sahipliği.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:?çıktı dizini gerekli}"
REV="${2:-1}"
VER="$(cat "$HERE/VERSION")"
YEREL=$(sed -nE 's/^CONFIG_LOCALVERSION="(.*)"/\1/p' "$(ls "$HERE"/angora-mark*.config | sort -V | tail -1)")
KAD="$VER$YEREL"                               # 7.3.8-angora-mark10
MARK=$(echo "$YEREL" | sed -nE 's/.*mark([0-9]+).*/\1/p')
AD=angora-cekirdek
SURUM="$VER-$REV"
IS="$(mktemp -d)"; trap 'rm -rf "$IS"' EXIT
K="$IS/$AD"
mkdir -p "$K/DEBIAN" "$K/usr/share/doc/$AD"
if [ -f "$HERE/../../LICENSE" ]; then
  install -m644 "$HERE/../../LICENSE" "$K/usr/share/doc/$AD/copyright"
else
  printf 'AngoraOS üst paketi; yalnızca bağımlılık içerir. Linux çekirdeği GPL-2.0 lisanslıdır.\n' > "$K/usr/share/doc/$AD/copyright"
fi
cat > "$K/DEBIAN/control" <<KONTROL
Package: $AD
Version: $SURUM
Architecture: amd64
Maintainer: Angora GNU/Linux <merhaba@angora.org.tr>
Installed-Size: 4
Depends: linux-image-$KAD, linux-headers-$KAD
Section: kernel
Priority: optional
Homepage: https://angora.org.tr
Description: AngoraOS çekirdeği (Mark$MARK, Linux $VER)
 Güncel Angora çekirdeğini ve sürücü derlemek için başlık dosyalarını
 (NVIDIA gibi DKMS sürücüleri) kurar. Yeni çekirdek çıktığında bu paket
 güncellenir ve yeni çekirdeği kendiliğinden getirir; eski çekirdek yedek
 olarak kalır.
KONTROL
find "$K" -type d -exec chmod 755 {} +
rm -f "$OUT/${AD}_"*"_amd64.deb"
dpkg-deb --root-owner-group -Zxz --build "$K" "$OUT/${AD}_${SURUM}_amd64.deb" >/dev/null
echo "üst paket: $OUT/${AD}_${SURUM}_amd64.deb (Depends: linux-image-$KAD, linux-headers-$KAD)"
