#!/usr/bin/env bash
# Angora çekirdeğinin kaynağını kernel.org'dan indirir ve doğrular.
# Sürüm: distro/kernel/VERSION (en güncel kararlı sürüm; yeni yama çıkınca güncellenir).
# Kullanım: fetch.sh <hedef_dizin>
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="$(cat "$HERE/VERSION")"
MAJOR="${VER%%.*}"
DEST="${1:-$HOME/angoraos-build/kernel}"
URL="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x"
mkdir -p "$DEST" && cd "$DEST"
[ -f "linux-$VER.tar.xz" ] || curl -fLO "$URL/linux-$VER.tar.xz"
curl -fsSL "$URL/sha256sums.asc" -o sha256sums.asc
grep " linux-$VER.tar.xz\$" sha256sums.asc | sha256sum -c -
[ -d "linux-$VER" ] || tar xf "linux-$VER.tar.xz"
echo "Çekirdek kaynağı hazır: $DEST/linux-$VER"
