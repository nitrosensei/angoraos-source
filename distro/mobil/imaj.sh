#!/usr/bin/env bash
# Kök dosya sisteminden tablete gidecek ext4 görüntüsünü üretir (mount/loop gerekmez: mke2fs -d).
#
# Kullanım: imaj.sh <aygıt> [iş_dizini]
#   Çıktı: <iş_dizini>/cikti/rootfs.img        → tablette /userdata/angora/rootfs.img
#          <iş_dizini>/cikti/rootfs.img.gz     → aktarım için (USB'den daha az veri), sha256 dosyalarıyla
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
AYGIT="${1:?aygıt adı gerekli}"
. "$BU/aygit/$AYGIT/aygit.conf"
IS="${2:-/root/mobil/is/$AYGIT_KOD-api$API}"
R="$IS/rootfs"; C="$IS/cikti"
[ -d "$R/usr" ] || { echo "önce rootfs.sh $AYGIT"; exit 1; }
mkdir -p "$C"
log() { echo "imaj: $*" >&2; }

# Boy: "auto" = içerik + %15 + 2 GiB, en az 16 GiB. Görüntü seyrek dosyadır (userdata'da yalnız dolu kısım yer
# tutar); 6 GiB'lık eski boyda kök %100 doldu (2026-11-16), apt ve günlükler yazamaz hâle geldi.
KULLANILAN_MB=$(du -sm --apparent-size "$R" | cut -f1)
if [ "${IMAJ_BOYU:-auto}" = auto ] || [ "${IMAJ_BOYU}" = "" ]; then
  BOY_MB=$(( KULLANILAN_MB * 115 / 100 + 2048 ))
  [ "$BOY_MB" -lt 16384 ] && BOY_MB=16384
  BOY="${BOY_MB}M"
else
  BOY="$IMAJ_BOYU"
fi
log "içerik ${KULLANILAN_MB} MB → görüntü $BOY"
rm -f "$C/rootfs.img"
# Droidian'ın genimage.sh'ındaki özellik seçimi: 4.9 çekirdeği ve initramfs'teki e2fsck için metadata_csum,
# 64bit ve orphan_file kapalı (orphan_file çekirdek 5.15 ister).
mke2fs -q -t ext4 -O ^metadata_csum,^64bit,^orphan_file -L angora-kok -m 1 \
  -E root_owner=0:0 -d "$R" "$C/rootfs.img" "$BOY"
e2fsck -fn "$C/rootfs.img" >/dev/null
log "dosya sistemi denetimi temiz"
# Kök dizindeki .writable_image (droidian-quirks-writable-image) yoksa kök salt okunur bağlanır
debugfs -R "stat /.writable_image" "$C/rootfs.img" >/dev/null 2>&1 || log "UYARI: /.writable_image yok"
debugfs -R "stat /var/lib/lxc/android/android-rootfs.img" "$C/rootfs.img" 2>/dev/null | grep -q Size \
  || log "UYARI: Android system görüntüsü (android-rootfs.img) yok"
gzip -1 -c "$C/rootfs.img" > "$C/rootfs.img.gz"
(cd "$C" && sha256sum rootfs.img > rootfs.img.sha256 && sha256sum rootfs.img.gz > rootfs.img.gz.sha256)
log "hazır: $(ls -sh "$C/rootfs.img" | cut -d' ' -f1) kullanılan / $(du -h --apparent-size "$C/rootfs.img" | cut -f1) görüntü, sıkıştırılmış $(du -h "$C/rootfs.img.gz" | cut -f1)"
