#!/usr/bin/env bash
# İnternetten kurtarma için sunucuya konacak dosyaları üretir (derleme kabında, ISO derlendikten sonra).
# Kullanım: sunucu-hazirla.sh [iso] [çıktı klasörü]
#   Varsayılan: /root/iso/out/angoraos-son.iso → /root/iso/out/kurtarma/v1/
# Çıktı (sunucuda https://angora.org.tr/kurtarma/v1/ altına olduğu gibi konur):
#   bilgi.txt        surum, mark, dosya, boyut, sha256 (en son sürüm) + "surum.<no>=…" (bir önceki sürüm)
#   bilgi.txt.sig    bilgi.txt'nin Ed25519 imzası (64 bayt, ham)
#   <dosya>          kurulum görüntüsü (ISO)
# Gizli anahtar: /root/iso/anahtar/kurtarma-gizli.pem (depoya GİRMEZ). Genel anahtar: distro/kurtarma/kurtarma-genel.pem
set -euo pipefail
ISO="$(readlink -f "${1:-/root/iso/out/angoraos-son.iso}")"
OUT="${2:-/root/iso/out/kurtarma/v1}"
GIZLI=/root/iso/anahtar/kurtarma-gizli.pem
D="$(cd "$(dirname "$0")" && pwd)"
[ -f "$ISO" ] || { echo "ISO yok: $ISO" >&2; exit 1; }
[ -f "$GIZLI" ] || { echo "Gizli anahtar yok: $GIZLI" >&2; exit 1; }
# Gizli anahtar depodaki genel anahtarla eşleşmeli (yoksa kurulu sistemler imzayı reddeder)
if ! cmp -s <(openssl pkey -in "$GIZLI" -pubout) "$D/kurtarma-genel.pem"; then
  echo "Gizli anahtar distro/kurtarma/kurtarma-genel.pem ile eşleşmiyor" >&2; exit 1
fi
AD="$(basename "$ISO")"
SURUM=$(echo "$AD" | sed -n 's/^angoraos-\([0-9.]*\)-mark[0-9]*\.iso$/\1/p')
MARK=$(echo "$AD" | sed -n 's/^angoraos-[0-9.]*-mark\([0-9]*\)\.iso$/\1/p')
mkdir -p "$OUT"
# Bir önceki sürüm de sunulur ("Bir önceki sürüm" seçeneği): eski bilgi.txt'nin en üstteki sürümü
# "surum.<no>=mark=… dosya=… boyut=… sha256=…" satırı olur. Sunucu son iki ISO'yu tuttuğu için en fazla bir eski sürüm.
ESKI=""
if [ -f "$OUT/bilgi.txt" ]; then
  e_s=$(sed -n 's/^surum=//p' "$OUT/bilgi.txt" | head -1); e_d=$(sed -n 's/^dosya=//p' "$OUT/bilgi.txt" | head -1)
  if [ -n "$e_d" ] && [ "$e_d" != "$AD" ] && [ -f "$OUT/$e_d" ]; then
    ESKI="surum.$e_s=mark=$(sed -n 's/^mark=//p' "$OUT/bilgi.txt" | head -1) dosya=$e_d boyut=$(sed -n 's/^boyut=//p' "$OUT/bilgi.txt" | head -1) sha256=$(sed -n 's/^sha256=//p' "$OUT/bilgi.txt" | head -1)"
  elif [ "$e_d" = "$AD" ]; then
    ESKI=$(grep '^surum\.' "$OUT/bilgi.txt" | head -1 || true)
  fi
fi
KALAN="$AD"; [ -n "$ESKI" ] && KALAN="$KALAN $(echo "$ESKI" | sed -n 's/.* dosya=\([^ ]*\).*/\1/p')"
for f in "$OUT"/angoraos-*.iso; do
  [ -e "$f" ] || continue
  case " $KALAN " in *" $(basename "$f") "*) ;; *) rm -f "$f" ;; esac
done
ln -f "$ISO" "$OUT/$AD" 2>/dev/null || cp -f "$ISO" "$OUT/$AD"
{
  echo "surum=${SURUM:-?}"
  echo "mark=${MARK:-?}"
  echo "dosya=$AD"
  echo "boyut=$(stat -c %s "$ISO")"
  echo "sha256=$(sha256sum "$ISO" | cut -d' ' -f1)"
  if [ -n "$ESKI" ]; then echo "$ESKI"; fi
} > "$OUT/bilgi.txt.yeni"
openssl pkeyutl -sign -inkey "$GIZLI" -rawin -in "$OUT/bilgi.txt.yeni" -out "$OUT/bilgi.txt.sig.yeni"
openssl pkeyutl -verify -pubin -inkey "$D/kurtarma-genel.pem" -rawin -in "$OUT/bilgi.txt.yeni" -sigfile "$OUT/bilgi.txt.sig.yeni" 2>/dev/null \
  | grep -qx "Signature Verified Successfully" || { echo "İmza doğrulanamadı" >&2; exit 1; }
mv -f "$OUT/bilgi.txt.yeni" "$OUT/bilgi.txt"
mv -f "$OUT/bilgi.txt.sig.yeni" "$OUT/bilgi.txt.sig"
echo "Hazır: $OUT"
cat "$OUT/bilgi.txt"
