#!/usr/bin/env bash
# Angora Kurtarma (AngoraOS Mobile) görüntüsünü derler: kendi çekirdeğimiz + küçük kurtarma initramfs'i →
# recovery bölümüne yazılacak boot görüntüsü. Hiçbir aygıta bir şey YAZMAZ (derleme kapsayıcısı, root).
#
#   derle.sh <aygıt>
#
# Ortam:
#   CEKIRDEK        Image.gz-dtb (öntanımlı: /root/mobil/cekirdek2/temiz/out/arch/arm64/boot/Image.gz-dtb)
#   KURTARMA_OZGUN  aygıtın özgün recovery.img'i: başlık alanları (adresler, sayfa boyu) ve recovery_dtbo ondan alınır
#                   (öntanımlı: /root/mobil/kurtarma/yedek/stok-recovery.img)
#   KOK             arm64 derleme kökü (öntanımlı /root/mobil/kurtarma/kok; yoksa mmdebstrap ile kurulur)
#   MDI             Material Design Icons yazı tipi (öntanımlı: SISTEM_KOK içindeki; yoksa kabuk-kur.sh ile aynı adresten indirilir)
#   SISTEM_KOK      AngoraOS Mobile kök dosya sistemi
#   AVBTOOL         avbtool.py (öntanımlı: /root/mobil/cekirdek/is/downloads/avb/avbtool.py), AVB_ANAHTAR imza anahtarı
# Çıktı (/root/mobil/is/<aygıt>-api<API>/cikti/, + .sha256):
#   angora-kurtarma-dene.img  RAM'den deneme için: fastboot boot angora-kurtarma-dene.img (hiçbir bölüme yazmaz)
#   angora-kurtarma.img       recovery bölümü için: aynı görüntü + AVB dipnotu, bölüm boyuna doldurulmuş
#                             (aygit.conf KURTARMA_AVB=1; dipnotsuz görüntü bölüme yazılırsa aygıt döngüye girer)
#
# İçerik (initramfs, ~10 MB): busybox (init, sh, araçlar), angora-kurtarma (ekran + tarayıcı sunucusu, durağan),
# islem.sh (işlemler), e2fsck, openssl (imza denetimi), dropbear + sftp-server (SSH), Inter + DejaVu Sans Mono +
# Material Design Icons yazı tipleri, logo ve küre görselleri, AngoraOS kurtarma genel anahtarı.
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
MOBIL="$(cd "$BU/.." && pwd)"
DEPO="$(cd "$MOBIL/../.." && pwd)"
AYGIT="${1:?aygıt adı gerekli (ör. x606f)}"
. "$MOBIL/aygit/$AYGIT/aygit.conf"
IS="${IS:-/root/mobil/is/$AYGIT_KOD-api$API}"
C="$IS/cikti"; mkdir -p "$C"
# Çekirdek ve stok recovery: ortamdan, yoksa aygıt profilinden (KURTARMA_CEKIRDEK, KURTARMA_STOK)
CEKIRDEK="${CEKIRDEK:-${KURTARMA_CEKIRDEK:-}}"
KURTARMA_OZGUN="${KURTARMA_OZGUN:-${KURTARMA_STOK:-}}"
KOK="${KOK:-/root/mobil/kurtarma/kok}"
SISTEM_KOK="${SISTEM_KOK:-$IS/rootfs}"
log() { echo "kurtarma: $*" >&2; }
if [ -z "$CEKIRDEK" ] || [ -z "$KURTARMA_OZGUN" ]; then
  log "bu aygıt profili ($AYGIT) Angora Kurtarma için çekirdek/stok recovery tanımlamıyor (KURTARMA_DESTEK=${KURTARMA_DESTEK:-?})."
  log "CEKIRDEK=<Image.gz-dtb> KURTARMA_OZGUN=<stok recovery.img> ile verin; önce docs/mobil-port.md 'Kurtarma ve AVB'."
  exit 1
fi
for f in "$CEKIRDEK" "$KURTARMA_OZGUN"; do [ -f "$f" ] || { log "bulunamadı: $f"; exit 1; }; done

# ── 1. arm64 derleme kökü ──
PAKETLER="build-essential,pkg-config,libfreetype-dev,libpng-dev,zlib1g-dev,libbrotli-dev,libbz2-dev,busybox-static,e2fsprogs,dropbear-bin,openssh-sftp-server,openssl,fonts-inter,fonts-dejavu-core"
if [ ! -x "$KOK/usr/bin/gcc" ]; then
  log "derleme kökü kuruluyor: $KOK"
  mmdebstrap --architectures=arm64 --variant=apt --include="$PAKETLER" trixie "$KOK" http://deb.debian.org/debian
fi
ic() { chroot "$KOK" env LC_ALL=C.UTF-8 PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }

# ── 2. ekran programı ──
SURUM_DOSYA="$DEPO/distro/SURUM"; SURUM=0; [ -f "$SURUM_DOSYA" ] && . "$SURUM_DOSYA"
KSURUM="$SURUM-$(date -u +%Y%m%d)"
D="$KOK/tmp/kurtarma-derle"; rm -rf "$D"; mkdir -p "$D"
cp "$BU/kurtarma.c" "$D/"
# Tarayıcı sayfası: logo gömülür, C dizgesine çevrilir
LOGO64=$(base64 -w0 "$DEPO/distro/plymouth/angora-mobil/logo.png")
sed "s|@@LOGO@@|$LOGO64|" "$BU/sayfa.html" |
  { echo "static const char SAYFA_HTML[] ="; sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/^/"/' -e 's/$/\\n"/'; echo ";"; } > "$D/sayfa.h"
ic sh -c 'cd /tmp/kurtarma-derle && gcc -O2 -Wall -Wno-misleading-indentation -Wno-format-truncation -static -o angora-kurtarma kurtarma.c \
  $(pkg-config --cflags freetype2 libpng) $(pkg-config --static --libs freetype2 libpng) -lm && strip angora-kurtarma'
log "angora-kurtarma: $(du -h "$D/angora-kurtarma" | cut -f1)"

# ── 3. initramfs ağacı ──
R="$(mktemp -d)"; trap 'rm -rf "$R" "$D"' EXIT
mkdir -p "$R"/{bin,sbin,etc,proc,sys,dev,run,tmp,root,veri,sistem,yeni,usr/bin,usr/sbin,usr/lib/kurtarma,usr/share/kurtarma}
cp "$KOK/bin/busybox" "$R/bin/busybox"
for a in $(ic busybox --list); do [ -e "$R/bin/$a" ] || ln -s busybox "$R/bin/$a"; done
ln -s ../bin/busybox "$R/sbin/init"
# /init: BCB'yi silip busybox init'e geçen kısa betik (bkz. kurtarma/init)
install -m755 "$BU/init" "$R/init"
install -m755 "$D/angora-kurtarma" "$R/usr/bin/angora-kurtarma"
install -m755 "$BU/islem.sh" "$R/usr/lib/kurtarma/islem.sh"
install -m755 "$BU/baslat.sh" "$R/usr/lib/kurtarma/baslat.sh"
install -m644 "$BU/inittab" "$R/etc/inittab"
install -m644 "$DEPO/distro/kurtarma/kurtarma-genel.pem" "$R/etc/angora-kurtarma.pem"

# Dinamik araçlar ve kitaplıkları (derleme kökünden; ldd qemu ile çalışır)
kopyala() {
  local f="$1" hedef="${2:-$1}"
  install -D -m755 "$KOK$f" "$R$hedef"
  ic ldd "$f" | awk '/=>/ { print $3 } /^\t\/lib/ { print $1 }' | while read -r k; do
    if [ -n "$k" ] && [ ! -e "$R$k" ]; then install -D -m755 "$(readlink -f "$KOK$k")" "$R$k"; fi
  done
}
kopyala /usr/sbin/e2fsck
kopyala /usr/bin/openssl
kopyala /usr/sbin/dropbear
kopyala /usr/bin/dropbearkey
kopyala /usr/lib/openssh/sftp-server /usr/lib/sftp-server
mkdir -p "$R/usr/lib/ssl"; cp "$KOK/usr/lib/ssl/openssl.cnf" "$R/usr/lib/ssl/" 2>/dev/null || true

# Yazı tipleri ve görseller
install -m644 "$KOK/usr/share/fonts/opentype/inter/Inter-Regular.otf" "$R/usr/share/kurtarma/yazi.otf"
install -m644 "$KOK/usr/share/fonts/opentype/inter/Inter-SemiBold.otf" "$R/usr/share/kurtarma/yazi-kalin.otf"
install -m644 "$KOK/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf" "$R/usr/share/kurtarma/mono.ttf"
MDI="${MDI:-$SISTEM_KOK/usr/share/angora/fonts/materialdesignicons-webfont.ttf}"
if [ -s "$MDI" ]; then install -m644 "$MDI" "$R/usr/share/kurtarma/simge.ttf"
else curl -fsSL -o "$R/usr/share/kurtarma/simge.ttf" \
  "https://cdn.jsdelivr.net/npm/@mdi/font@7.4.47/fonts/materialdesignicons-webfont.ttf"; fi
install -m644 "$DEPO/distro/plymouth/angora-mobil/logo.png" "$R/usr/share/kurtarma/logo.png"
for f in "$DEPO"/distro/plymouth/angora-kurtarma/kure-*.png; do install -m644 "$f" "$R/usr/share/kurtarma/"; done

# Ayarlar: aygıta özgü değerler aygit.conf'tan
cat > "$R/etc/kurtarma.conf" <<EOF
# Angora Kurtarma — $AYGIT_AD (distro/mobil/aygit/$AYGIT/aygit.conf'tan üretildi)
AYGIT=$AYGIT_KOD
AYGIT_AD="$AYGIT_AD"
SURUM=$KSURUM
EKRAN_DONME=${EKRAN_DONME/normal/0}
VERI=/veri
VERI_AYGIT=/dev/block/by-name/${VERI_BOLUM:-userdata}
IMAJ_YOLU=$IMAJ_YOLU
BCB_BOLUM=${BCB_BOLUM:-}
BOOT_BOLUM=${BOOT_BOLUM:-boot}
PIL=${PIL:-/sys/class/power_supply/battery}
TITRESIM=${TITRESIM:-/sys/class/leds/vibrator}
ARKA_ISIK=${ARKA_ISIK:-/sys/class/leds/lcd-backlight}
KULLANICI=angora
KULLANICI_UID=32011
USB_VID=${USB_VID:-0FCE}
USB_PID=${USB_PID:-7169}
USB_IP=${USB_IP:-10.15.19.82}
EOF
printf 'root:x:0:0:root:/root:/bin/sh\n' > "$R/etc/passwd"
printf 'root:*:0:0:99999:7:::\n' > "$R/etc/shadow"; chmod 600 "$R/etc/shadow"
printf 'root:x:0:\nshadow:x:42:\n' > "$R/etc/group"
printf '/bin/sh\n' > "$R/etc/shells"
printf 'export PATH=/usr/sbin:/usr/bin:/sbin:/bin\nexport PS1="kurtarma:\\w# "\n' > "$R/etc/profile"
echo "$KSURUM" > "$R/etc/kurtarma-surum"
# Söz dizimi: aygıttaki kabukla (durağan busybox, binfmt/qemu ile çalışır)
for f in init usr/lib/kurtarma/islem.sh usr/lib/kurtarma/baslat.sh; do
  "$R/bin/busybox" sh -n "$R/$f" || { log "HATA: söz dizimi: $f"; exit 1; }
done
# Açılış için şart olanlar yerinde mi (eksikse çekirdek "No working init" ile paniğe düşer)
for f in init bin/busybox bin/sh sbin/init etc/inittab etc/kurtarma.conf usr/bin/angora-kurtarma usr/lib/kurtarma/baslat.sh; do
  [ -e "$R/$f" ] || { log "HATA: initramfs'te $f yok"; exit 1; }
done
head -c 2 "$R/init" | grep -q '#!' || { log "HATA: /init betik değil"; exit 1; }
! grep -q $'\r' "$R/init" "$R/etc/inittab" "$R/usr/lib/kurtarma/"*.sh || { log "HATA: CRLF satır sonu var"; exit 1; }

(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9n) > "$C/initrd-kurtarma.img"
log "initramfs: $(du -h "$C/initrd-kurtarma.img" | cut -f1)"

# ── 4. boot görüntüsü (özgün recovery'nin başlığı + recovery_dtbo, bizim çekirdek + initramfs) ──
PY="python3 $MOBIL/bootimg.py"
T="$(mktemp -d)"; trap 'rm -rf "$R" "$D" "$T"' EXIT
$PY ac "$KURTARMA_OZGUN" "$T/bol" >/dev/null
$PY paketle "$T/bol" "$T/ara.img" --ramdisk "$C/initrd-kurtarma.img" --kernel "$CEKIRDEK" --sinir "$KURTARMA_BOLUM_BOYU" >/dev/null
rm -f "$C/angora-kurtarma.img" "$C/angora-kurtarma.img.sha256" "$C/angora-kurtarma-dene.img" "$C/angora-kurtarma-dene.img.sha256"
# angora-kurtarma-dene.img: yalnız RAM'den deneme için (fastboot boot; bölüme YAZILMAZ)
$PY cmdline "$T/ara.img" "$C/angora-kurtarma-dene.img" --ekle "angora.kurtarma=1" >&2
boy=$(stat -c %s "$C/angora-kurtarma-dene.img")
[ "$boy" -le "$KURTARMA_BOLUM_BOYU" ] || { log "HATA: $boy bayt > bölüm $KURTARMA_BOLUM_BOYU"; exit 1; }

# ── 5. AVB dipnotu: bölüme yazılacak görüntü (angora-kurtarma.img) ──
# Önyükleyici (MTK LK) her açılışta — NORMAL açılışta da — recovery bölümünü vbmeta'daki zincir tanımıyla denetler.
# Bölümün sonunda geçerli bir AVB dipnotu + vbmeta yoksa libavb "invalid vbmeta header" der, bu ölümcül sayılır
# (kilit açık olsa bile), LK hiçbir görüntüyü yüklemez, "ASSERT g_boot_info.img_loaded" ile durur ve 10 sn sonra
# bekçi köpeği aygıtı yeniden başlatır: sonsuz döngü (2026-11-15 olayı, docs/mobil.md bölüm 10).
# Dipnot, Android'in "test" anahtarıyla imzalanır: anahtar Lenovo'nunkiyle tutmaz → "PUBLIC_KEY_REJECTED", hash
# farklı → "VERIFICATION": ikisi de kilidi açık aygıtta izin verilen hatalardır (turuncu durum), TWRP/OrangeFox da
# böyle yapar. Görüntü bölüm boyuna (dipnot sonda) doldurulur: eski dipnot artığı kalmaz.
if [ "${KURTARMA_AVB:-1}" = 1 ]; then
  AVBTOOL="${AVBTOOL:-/root/mobil/cekirdek/is/downloads/avb/avbtool.py}"
  AVB_ANAHTAR="${AVB_ANAHTAR:-$(dirname "$AVBTOOL")/test/data/testkey_rsa2048.pem}"
  for f in "$AVBTOOL" "$AVB_ANAHTAR"; do [ -f "$f" ] || { log "HATA: AVB için gerekli: $f (AVBTOOL/AVB_ANAHTAR)"; exit 1; }; done
  cp "$C/angora-kurtarma-dene.img" "$T/recovery.img"
  python3 "$AVBTOOL" add_hash_footer --image "$T/recovery.img" --partition_name recovery \
    --partition_size "$KURTARMA_BOLUM_BOYU" --algorithm SHA256_RSA2048 --key "$AVB_ANAHTAR" --rollback_index 0
  # Denetim: dipnot sonda, vbmeta okunuyor, hash tanımı tüm görüntüyü kapsıyor, imza kendi anahtarıyla geçerli
  python3 "$AVBTOOL" verify_image --image "$T/recovery.img" --key "$AVB_ANAHTAR" >&2 || { log "HATA: AVB doğrulanamadı"; exit 1; }
  python3 - "$T/recovery.img" "$boy" "$KURTARMA_BOLUM_BOYU" <<'EOF' || { log "HATA: AVB dipnotu denetimi"; exit 1; }
import struct, sys
yol, boy, bolum = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
v = open(yol, "rb").read()
assert len(v) == bolum, f"boyut {len(v)} != bölüm {bolum}"
f = v[-64:]
assert f[:4] == b"AVBf", "dipnot yok"
asil, vb_ofs, vb_boy = struct.unpack(">QQQ", f[12:36])
assert asil == boy, f"dipnottaki görüntü boyu {asil} != {boy}"
assert v[vb_ofs:vb_ofs + 4] == b"AVB0", "vbmeta sihri yok"
assert v[:8] == b"ANDROID!", "boot başlığı bozuldu"
print(f"AVB: dipnot tamam, vbmeta {vb_ofs} (+{vb_boy}), görüntü {asil} bayt", file=sys.stderr)
EOF
  mv "$T/recovery.img" "$C/angora-kurtarma.img"
else
  log "UYARI: KURTARMA_AVB=0 — AVB dipnotu yok. Recovery bölümü vbmeta'da zincirliyse bu görüntü bölüme YAZILMAMALI."
  cp "$C/angora-kurtarma-dene.img" "$C/angora-kurtarma.img"
fi
(cd "$C" && sha256sum angora-kurtarma.img > angora-kurtarma.img.sha256 && sha256sum angora-kurtarma-dene.img > angora-kurtarma-dene.img.sha256)
$PY goster "$C/angora-kurtarma.img" >&2
log "hazır: $C/angora-kurtarma-dene.img ($boy bayt; RAM'den deneme: fastboot boot)"
log "hazır: $C/angora-kurtarma.img ($(stat -c %s "$C/angora-kurtarma.img") bayt, AVB dipnotlu; recovery bölümü için), sürüm $KSURUM"
