#!/usr/bin/env bash
# AngoraOS Mobile güncelleme paketi (.angora) hazırlar: Angora Kurtarma → "Güncelleme Yükle" bunu kurar.
#
#   paket-hazirla.sh <aygıt> <rootfs.img.gz> <gizli_anahtar.pem> [çıktı_dizini]
#
# Paket düz bir tar arşividir (sırası önemli: önce bilgi, sonra büyük dosya):
#   bilgi.txt       tur=angora-mobil-sistem, aygit, surum, mark, dosya, boyut, sha256 (sıkıştırılmış dosyanın),
#                   acik_boyut (açılmış görüntünün bayt boyu), tarih
#   bilgi.txt.sig   bilgi.txt'nin Ed25519 imzası (64 bayt, ham) — İnternet Kurtarma ile AYNI anahtar çifti:
#                   genel anahtar distro/kurtarma/kurtarma-genel.pem (kurtarma görüntüsüne gömülü)
#   rootfs.img.gz   AngoraOS Mobile kök dosya sistemi (imaj.sh çıktısı)
#   boot.img        (isteğe bağlı, BOOT_IMG=…) yeni çekirdek + initramfs: AVB dipnotlu, bölüm boyunda görüntü.
#                   Yalnız çekirdek değiştiyse konur; kurtarma önce eski boot'u saklar, yazar, geri okuyup denetler.
# Kurtarma önce imzayı, sonra aygıt adını, en son sha256'yı denetler; biri tutmazsa hiçbir şeye dokunmaz.
#
# Ortam: PAKET_SURUM / PAKET_MARK (öntanımlı distro/SURUM), DERLEME (öntanımlı: görüntünün /etc/angora-mobil'i;
#        rootfs.img.gz'nin yanında açık rootfs.img varsa debugfs ile okunur), BOOT_IMG (yukarıda), PAKET_AD.
# Kablosuz güncelleme (OTA) için paket ayrıca imzalı bir bildirimle yayımlanır: distro/mobil/ota/yayinla.sh.
#
# Gizli anahtar depoya GİRMEZ (desktop: /root/iso/anahtar/kurtarma-gizli.pem). Secure Boot anahtarı burada
# KULLANILMAZ; bu ayrı, yalnız kurtarma/güncelleme bilgisini imzalayan anahtardır.
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
MOBIL="$(cd "$BU/.." && pwd)"
DEPO="$(cd "$MOBIL/../.." && pwd)"
AYGIT="${1:?aygıt}"; GZ="${2:?rootfs.img.gz}"; GIZLI="${3:?gizli anahtar}"
. "$MOBIL/aygit/$AYGIT/aygit.conf"
OUT="${4:-$(dirname "$GZ")}"
GENEL="${GENEL_ANAHTAR:-$DEPO/distro/kurtarma/kurtarma-genel.pem}"
[ -f "$GZ" ] && [ -f "$GIZLI" ] || { echo "dosya yok" >&2; exit 1; }
# Gizli anahtar, kurtarmaya gömülü genel anahtarla eşleşmeli (yoksa tabletler paketi reddeder)
cmp -s <(openssl pkey -in "$GIZLI" -pubout) "$GENEL" || { echo "Gizli anahtar $GENEL ile eşleşmiyor" >&2; exit 1; }
SURUM=0; MARK=0; [ -f "$DEPO/distro/SURUM" ] && . "$DEPO/distro/SURUM"
SURUM="${PAKET_SURUM:-$SURUM}"; MARK="${PAKET_MARK:-$MARK}"
if [ -z "${DERLEME:-}" ] && [ -f "${GZ%.gz}" ] && command -v debugfs >/dev/null; then
  DERLEME=$(debugfs -R "cat /etc/angora-mobil" "${GZ%.gz}" 2>/dev/null | sed -n 's/^DERLEME=//p' | head -1)
fi
BOOT_IMG="${BOOT_IMG:-}"
if [ -n "$BOOT_IMG" ]; then
  [ -f "$BOOT_IMG" ] || { echo "boot.img yok: $BOOT_IMG" >&2; exit 1; }
  [ "$(stat -c %s "$BOOT_IMG")" -le "${BOOT_BOLUM_BOYU:?aygit.conf: BOOT_BOLUM_BOYU}" ] || { echo "boot.img bölümden büyük" >&2; exit 1; }
  # AVB dipnotu ("AVBf", görüntünün son 64 baytı) olmadan boot bölümüne yazılan görüntü önyükleyiciyi durdurabilir
  # (docs/mobil.md §10 "AVB kuralı"): dipnotsuz görüntü pakete girmez.
  [ "$(tail -c 64 "$BOOT_IMG" | head -c 4)" = AVBf ] || { echo "boot.img'de AVB dipnotu yok (avbtool add_hash_footer)" >&2; exit 1; }
fi
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
# Açılmış boy (gzip -l 4 GiB üstünü yanlış verir; açarak ölçülür)
acik=$(gzip -dc "$GZ" | wc -c)
cat > "$T/bilgi.txt" <<EOF
tur=angora-mobil-sistem
aygit=$AYGIT_KOD
surum=$SURUM
mark=$MARK
dosya=rootfs.img.gz
boyut=$(stat -c %s "$GZ")
sha256=$(sha256sum "$GZ" | cut -d' ' -f1)
acik_boyut=$acik
tarih=$(date -u +%Y-%m-%dT%H:%MZ)
derleme=${DERLEME:-}
EOF
if [ -n "$BOOT_IMG" ]; then
  printf 'boot_dosya=boot.img\nboot_boyut=%s\nboot_sha256=%s\n' "$(stat -c %s "$BOOT_IMG")" \
    "$(sha256sum "$BOOT_IMG" | cut -d' ' -f1)" >> "$T/bilgi.txt"
fi
openssl pkeyutl -sign -inkey "$GIZLI" -rawin -in "$T/bilgi.txt" -out "$T/bilgi.txt.sig"
openssl pkeyutl -verify -pubin -inkey "$GENEL" -rawin -in "$T/bilgi.txt" -sigfile "$T/bilgi.txt.sig" >/dev/null
ln -s "$(readlink -f "$GZ")" "$T/rootfs.img.gz"
EK=(); [ -n "$BOOT_IMG" ] && { ln -s "$(readlink -f "$BOOT_IMG")" "$T/boot.img"; EK=(boot.img); }
AD="${PAKET_AD:-angoraos-mobil-$AYGIT_KOD-$SURUM-mark$MARK.angora}"
# Sıra: önce bilgi (yalnız başı okunup imza denetlenir), çekirdek büyük görüntüden önce
tar -C "$T" -chf "$OUT/$AD" bilgi.txt bilgi.txt.sig "${EK[@]}" rootfs.img.gz
(cd "$OUT" && sha256sum "$AD" > "$AD.sha256")
cat "$T/bilgi.txt" >&2
echo "hazır: $OUT/$AD" >&2
