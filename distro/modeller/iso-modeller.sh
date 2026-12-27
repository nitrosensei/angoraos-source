#!/usr/bin/env bash
# Büyük whisper modellerini ISO çalışma klasörüne, squashfs'in DIŞINA koyar: <ISO-WORK>/live/modeller/
# (squashfs ISO9660'ta tek dosya ve 4 GiB'ı geçemez). Canlı oturumda /run/live/medium/live/modeller/ altından
# okunur (angora/dikte.py); kurulumda angora-kur hedef diske /usr/lib/angora/dikte/modeller/ altına kopyalar.
# yenile.sh grub-mkrescue'dan hemen önce çağırır. Model yoksa sessizce çıkar (ISO modelsiz derlenir).
#
#   iso-modeller.sh <ISO-WORK> [MODELLER]
#   Varsayılan yalnız hızlı model (turbo): ISO ~6 GB kalsın. En büyük modeli de koymak için:
#   ISO_MODELLER="ggml-large-v3.bin ggml-large-v3-turbo-q8_0.bin" iso-modeller.sh …
set -euo pipefail
W="${1:?ISO çalışma klasörü gerekli}"
M="${2:-/root/iso/modeller}"
LISTE="${ISO_MODELLER:-ggml-large-v3-turbo-q8_0.bin}"
H="$W/live/modeller"
L="$(cd "$(dirname "$0")" && pwd)/liste.txt"
rm -rf "$H"
VAR=0
for ad in $LISTE; do [ -f "$M/whisper/$ad" ] && VAR=1; done
[ "$VAR" = 1 ] || exit 0
mkdir -p "$H"
for ad in $LISTE; do
  k="$M/whisper/$ad"
  [ -f "$k" ] || { echo "iso-modeller: $ad yok, atlandı" >&2; continue; }
  ln -f "$k" "$H/$ad" 2>/dev/null || cp "$k" "$H/$ad"     # aynı disk: kopya yerine sabit bağlantı
done
# Kurulumda kopya doğrulansın diye özetler (liste.txt'teki resmi değerler)
( cd "$H" && for f in *.bin; do
    o=$(awk -v d="whisper/$f" '$1 == d { sub(/^sha256:/, "", $2); print $2 }' "$L")
    [ -n "$o" ] && echo "$o  $f"
  done > SHA256SUMS )
echo "iso-modeller: $(du -shL "$H" | cut -f1) → $H" >&2
