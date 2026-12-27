#!/usr/bin/env bash
# AngoraOS Mobile açılış ramdisk'i (initramfs): Droidian'ın genel Halium initramfs'i + küçük Angora yaması.
#
# Kullanım: initramfs.sh <aygıt> [iş_dizini]
#   Girdi : <iş_dizini>/rootfs/usr/lib/aarch64-linux-gnu/halium-generic-initramfs/initrd.img-halium-generic
#           (linux-initramfs-halium-generic paketi; apt imzasıyla doğrulanmış olarak rootfs'e kurulu)
#   Çıktı : <iş_dizini>/cikti/initrd-angora.img
#
# Özgün arşiv AÇILMAZ: Linux, art arda eklenmiş birden çok (ayrı sıkıştırılmış) cpio arşivini sırayla açar ve
# sonraki arşivdeki dosya öncekinin üstüne yazılır. Bu yüzden yalnız değişen iki dosya ikinci bir arşive konur.
# Yamalar:
#   1. scripts/halium → identify_file_layout: önce /userdata/<IMAJ_YOLU> (angora/rootfs.img) aranır. Ubuntu Touch'ın
#      ubuntu.img'i yerinde kalır; iki sistem yan yana durur.
#   2. scripts/halium → Android verisi /userdata/android-data yerine /userdata/angora/android-data: Ubuntu Touch'ın
#      Android kabı (Halium 9) ile bizimki (Android 10 GSI) aynı /data'yı paylaşıp birbirini bozmasın.
#   3. init → Lenovo önyükleyicisi komut satırının SONUNA "init=/bin/false" ekliyor; initramfs bunu kök dosya
#      sisteminin init'i sanıp /bin/false'u çalıştırır ve çekirdek panikler. /bin/false görülürse /sbin/init.
#      (Ubuntu Touch 24.04 X606 portundaki "Lenovo sentinel" düzeltmesinin aynısı.)
#   6. scripts/halium → başarısız açılış sayacı: her normal açılışta /userdata/angora/acilis-sayaci bir artar; sistem
#      açılıp ekran 30 sn ayakta kalınca angora-acilis-tamam.service siler (ozellestir.sh). Sayaç ACILIS_DENEME'ye
#      (aygit.conf) ulaşmışsa, yani sistem o kadar kez art arda açılamadıysa, aygıt Angora Kurtarma'yla açılır.
#      Yalnız Angora Kurtarma kuruluysa (/userdata/angora/kurtarma/kurulu; kurtarma her açılışta yazar) çalışır:
#      stok recovery'ye düşüp kullanıcıyı şaşırtmaz. Yeniden başlatma, nedeni ("recovery") çekirdeğe bildiren
#      küçük durağan sbin/angora-yeniden ile yapılır (kurtarma/yeniden.c; busybox reboot neden alamaz).
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
AYGIT="${1:?aygıt adı gerekli}"
. "$BU/aygit/$AYGIT/aygit.conf"
IS="${2:-/root/mobil/is/$AYGIT_KOD-api$API}"
C="$IS/cikti"; mkdir -p "$C"
KAYNAK="${INITRD_KAYNAK:-$IS/rootfs/usr/lib/aarch64-linux-gnu/halium-generic-initramfs/initrd.img-halium-generic}"
[ -f "$KAYNAK" ] || { echo "initramfs bulunamadı: $KAYNAK"; exit 1; }
log() { echo "initramfs: $*" >&2; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

mkdir -p "$T/ozgun" "$T/ek"
(cd "$T/ozgun" && gzip -dc "$KAYNAK" | cpio -id --quiet init scripts/halium)
mkdir -p "$T/ek/scripts"
cp "$T/ozgun/init" "$T/ek/init"; cp "$T/ozgun/scripts/halium" "$T/ek/scripts/halium"
# 4. Hata ayıklama ağı: MTK çekirdeğinde eski android_usb'nin rndis0 arayüzü de var, ama configfs aygıtı usb0'a
#    bağlı. Özgün betik önce rndis0'a adres verdiği için PC'ye hiç paket gitmiyordu; usb0 önce denenir.
(cd "$T/ozgun" && gzip -dc "$KAYNAK" | cpio -id --quiet scripts/panic/telnet)
mkdir -p "$T/ek/scripts/panic"
awk '/^\/sbin\/ifconfig rndis0 \$LOCAL_IP/ { print "/sbin/ifconfig usb0 $LOCAL_IP && USB_IFACE=usb0"; next }
     /^\t\/sbin\/ifconfig usb0 \$LOCAL_IP/ { print "\t/sbin/ifconfig rndis0 $LOCAL_IP && USB_IFACE=rndis0"; next }
     # 5. Seri uçbirim: aynı USB aygıtına ACM (bilgisayarda COM portu) eklenir; ağ çalışmasa da kabuk açılır
     /echo "\$\(ls \/sys\/class\/udc/ && !acm {
       print "    mkdir $GADGET_DIR/g1/functions/acm.gs0 && ln -s $GADGET_DIR/g1/functions/acm.gs0 $GADGET_DIR/g1/configs/c.1"
       acm = 1 }
     /^inject_loop\(\) \{/ && !seri {
       print "seri_kabuk() {"
       print "\twhile :; do [ -c /dev/ttyGS0 ] && /bin/sh -i </dev/ttyGS0 >/dev/ttyGS0 2>&1; sleep 1; done"
       print "}"
       print ""
       seri = 1 }
     /^usb_setup "halium-initrd/ { print; print "seri_kabuk &"; next }
     { print }' "$T/ozgun/scripts/panic/telnet" > "$T/ek/scripts/panic/telnet"
chmod 755 "$T/ek/scripts/panic/telnet"
grep -q '^/sbin/ifconfig usb0' "$T/ek/scripts/panic/telnet" && grep -q acm.gs0 "$T/ek/scripts/panic/telnet" && grep -q "^seri_kabuk &" "$T/ek/scripts/panic/telnet" || { log "HATA: hata ayıklama yaması tutmadı"; exit 1; }

# 1. kök görüntüsünün yeri
YAMA1="	# AngoraOS Mobile: kendi kök görüntümüz (Ubuntu Touch'ın ubuntu.img'i yerinde kalır)\\
	if [ -e /tmpmnt/$IMAJ_YOLU ]; then\\
		imagefile=/tmpmnt/$IMAJ_YOLU\\
		file_layout=\"legacy\"\\
		return\\
	fi\\
"
sed -i "/^identify_file_layout() {/a\\
$YAMA1" "$T/ek/scripts/halium"
# 2. Android verisi ayrı dizinde (yalnız normal açılış yolu; şarj kipi /tmpmnt/android-data'ya dokunmaz)
sed -i 's|${rootmnt}/userdata/android-data|${rootmnt}/userdata/angora/android-data|g' "$T/ek/scripts/halium"
# 3. Lenovo "init=/bin/false" eki
sed -i '/^if ! validate_init /i\
# AngoraOS Mobile: Lenovo LK komut satırına init=/bin/false ekliyor (bkz. distro/mobil/initramfs.sh)\
[ "${init}" = /bin/false ] \&\& init=/sbin/init
' "$T/ek/init"

# 6. başarısız açılış sayacı
YENIDEN="$C/angora-yeniden"; KKOK="${KURTARMA_KOK:-/root/mobil/kurtarma/kok}"
if [ -x "$KKOK/usr/bin/gcc" ]; then
  mkdir -p "$KKOK/tmp/yeniden"; cp "$BU/kurtarma/yeniden.c" "$KKOK/tmp/yeniden/"
  chroot "$KKOK" sh -c "cd /tmp/yeniden && gcc -Os -static -o angora-yeniden yeniden.c && strip angora-yeniden"
  install -m755 "$KKOK/tmp/yeniden/angora-yeniden" "$YENIDEN"
  rm -f "$KKOK/tmp/yeniden/angora-yeniden" "$KKOK/tmp/yeniden/yeniden.c"; rmdir "$KKOK/tmp/yeniden"
fi
if [ -x "$YENIDEN" ] && [ -n "${ACILIS_DENEME:-}" ]; then
  mkdir -p "$T/ek/sbin"; install -m755 "$YENIDEN" "$T/ek/sbin/angora-yeniden"
  cat > "$T/yama6" <<EOF
		# AngoraOS Mobile: başarısız açılış sayacı (bkz. distro/mobil/initramfs.sh, yama 6)
		if [ -e /tmpmnt/angora/kurtarma/kurulu ] && [ -x /sbin/angora-yeniden ]; then
			_angora_n=\$(cat /tmpmnt/angora/acilis-sayaci 2>/dev/null)
			case "\$_angora_n" in ''|*[!0-9]*) _angora_n=0 ;; esac
			if [ "\$_angora_n" -ge $ACILIS_DENEME ]; then
				tell_kmsg "AngoraOS: \$_angora_n acilis basarisiz, Angora Kurtarma aciliyor"
				rm -f /tmpmnt/angora/acilis-sayaci
				echo "\$_angora_n" > /tmpmnt/angora/kurtarma/neden
				sync
				/sbin/angora-yeniden recovery
			fi
			echo \$((_angora_n + 1)) > /tmpmnt/angora/acilis-sayaci
			sync
		fi
EOF
  awk -v yama="$T/yama6" '{ print } /^\t\ttell_kmsg "Normal boot"$/ { while ((getline s < yama) > 0) print s }' \
    "$T/ek/scripts/halium" > "$T/halium.yeni" && cat "$T/halium.yeni" > "$T/ek/scripts/halium"
  grep -q "/sbin/angora-yeniden recovery" "$T/ek/scripts/halium" || { log "HATA: açılış sayacı yaması tutmadı"; exit 1; }
else
  log "UYARI: angora-yeniden derlenemedi ya da ACILIS_DENEME yok: başarısız açılış sayacı eklenmedi"
fi

# Yamalar tuttu mu? Biri tutmadıysa (Droidian betiği değişmiş olabilir) derleme durur.
grep -q "/tmpmnt/$IMAJ_YOLU" "$T/ek/scripts/halium" || { log "HATA: kök görüntüsü yaması tutmadı"; exit 1; }
[ "$(grep -c 'userdata/angora/android-data' "$T/ek/scripts/halium")" -ge 2 ] || { log "HATA: android-data yaması tutmadı"; exit 1; }
grep -q 'init}" = /bin/false' "$T/ek/init" || { log "HATA: init=/bin/false yaması tutmadı"; exit 1; }
sh -n "$T/ek/scripts/halium" && sh -n "$T/ek/init" || { log "HATA: yamalı betikte sözdizimi hatası"; exit 1; }
(cd "$T" && diff -u ozgun/scripts/halium ek/scripts/halium > "$C/initrd-yama.diff"; diff -u ozgun/init ek/init >> "$C/initrd-yama.diff") || true

(cd "$T/ek" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9n) > "$T/ek.cpio.gz"
cat "$KAYNAK" "$T/ek.cpio.gz" > "$C/initrd-angora.img"
log "hazır: $C/initrd-angora.img ($(du -h "$C/initrd-angora.img" | cut -f1); yama farkı: $C/initrd-yama.diff)"
