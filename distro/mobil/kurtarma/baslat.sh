#!/bin/sh
# Angora Kurtarma açılışı: busybox init'in "sysinit" adımı (/etc/inittab). Bittikten sonra init ekranı
# (angora-kurtarma), tarayıcı sunucusunu, SSH ve telnet'i başlatır ve kapanırsa yeniden açar.
# /dev, /proc, /sys ve önyükleme komutunun (BCB) silinmesi daha önce /init'te yapıldı.
#
# Kural: bu betik ekranın açılmasını EN FAZLA ~20 sn geciktirebilir. Takılabilecek her şey (USB ağı, veri bölümünü
# bağlamak, SSH anahtarları) arka planda çalışır; ekran onları beklemez.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
bagli() { grep -q " $1 " /proc/mounts 2>/dev/null; }
bagli /proc || mount -t proc proc /proc
bagli /sys || mount -t sysfs sysfs /sys
bagli /dev || mount -t devtmpfs devtmpfs /dev
mkdir -p /dev/pts /dev/block/by-name /run /tmp /root
mount -t devpts devpts /dev/pts
mount -t tmpfs -o mode=755 tmpfs /run
mount -t tmpfs tmpfs /tmp
mount -t pstore pstore /sys/fs/pstore 2>/dev/null
mount -t configfs configfs /sys/kernel/config 2>/dev/null
mkdir -p /run/kurtarma
exec >> /run/kurtarma/baslat.log 2>&1
. /etc/kurtarma.conf
# Önemli satırlar çekirdek günlüğüne de: kurtarma takılırsa sonraki açılışta pstore'dan okunur
k() { echo "$*"; echo "angora-kurtarma: $*" > /dev/kmsg 2>/dev/null; }
k "Angora Kurtarma $SURUM · $AYGIT_AD · $(uname -r) · $(date '+%F %T')"
[ -f /dev/.bcb-temizlendi ] && k "önyükleme komutu silindi: '$(cat /dev/.bcb-temizlendi)'"
hostname angora-kurtarma
ifconfig lo 127.0.0.1 up

# Bölüm adları (init yaptı; init eski bir sürümse burada tamamlanır)
for u in /sys/class/block/*/uevent; do
	ad=$(sed -n 's/^PARTNAME=//p' "$u")
	[ -n "$ad" ] && [ ! -e "/dev/block/by-name/$ad" ] && ln -sf "/dev/$(basename "${u%/uevent}")" "/dev/block/by-name/$ad"
done

# Ekran açık kalsın (arka ışığı ekran programı ayarlar)
[ -f /sys/class/graphics/fb0/blank ] && echo 0 > /sys/class/graphics/fb0/blank

# ── USB ağı (tanılama portu): kurtarmada HER ZAMAN açık — acil durum aracıdır. Bilgisayar tableti sistemdeki
#    tanılama portuyla aynı aygıt (aynı kimlik, aynı adres) olarak görür. ──
usb_ag() {
	G=/sys/kernel/config/usb_gadget/g1
	[ -d /sys/kernel/config/usb_gadget ] || { k "USB: configfs yok"; return; }
	udc=""; i=0
	while [ -z "$udc" ] && [ $i -lt 20 ]; do   # denetleyici sürücüsü geç gelebilir
		udc=$(ls /sys/class/udc 2>/dev/null | grep -v dummy | head -1)
		[ -n "$udc" ] || sleep 0.5; i=$((i + 1))
	done
	[ -n "$udc" ] || { k "USB: denetleyici yok"; return; }
	[ -f "/sys/class/udc/$udc/device/../mode" ] && echo peripheral > "/sys/class/udc/$udc/device/../mode"
	seri=$(sed -n 's/.*androidboot.serialno=\([^ ]*\).*/\1/p' /proc/cmdline)
	mkdir -p "$G" "$G/strings/0x409" "$G/functions/rndis.usb0" "$G/configs/c.1/strings/0x409"
	echo "0x$USB_VID" > "$G/idVendor"
	echo "0x$USB_PID" > "$G/idProduct"
	echo "${seri:-angora}" > "$G/strings/0x409/serialnumber"
	echo "AngoraOS" > "$G/strings/0x409/manufacturer"
	echo "Angora Kurtarma" > "$G/strings/0x409/product"
	echo "rndis" > "$G/configs/c.1/strings/0x409/configuration"
	[ -e "$G/configs/c.1/rndis.usb0" ] || ln -s "$G/functions/rndis.usb0" "$G/configs/c.1/"
	echo "$udc" > "$G/UDC" || k "USB: UDC bağlanamadı ($udc)"
	i=0; arayuz=""
	while [ $i -lt 20 ] && [ -z "$arayuz" ]; do
		for a in rndis0 usb0; do [ -d "/sys/class/net/$a" ] && arayuz=$a && break; done
		[ -z "$arayuz" ] && sleep 0.5; i=$((i + 1))
	done
	[ -n "$arayuz" ] || { k "USB: ağ arayüzü çıkmadı"; return; }
	ifconfig "$arayuz" "$USB_IP" netmask 255.255.255.0 up
	k "USB ağı: $arayuz $USB_IP ($udc)"
	cat > /run/kurtarma/udhcpd.conf <<EOF
start ${USB_IP%.*}.100
end ${USB_IP%.*}.254
interface $arayuz
option subnet 255.255.255.0
lease_file /run/kurtarma/udhcpd.leases
max_leases 16
auto_time 5
EOF
	touch /run/kurtarma/udhcpd.leases
	while :; do udhcpd -f /run/kurtarma/udhcpd.conf; sleep 2; done
}
usb_ag &

# ── Veri bölümü (userdata) ve SSH anahtarları: arka planda; bitince /run/kurtarma/veri-hazir ──
KD="$VERI/angora/kurtarma"
veri_hazirla() {
	mkdir -p "$VERI"
	if mount -t ext4 -o rw,noatime "$VERI_AYGIT" "$VERI"; then
		mkdir -p "$KD"
		# Sistemin initramfs'i yalnız bu dosya varken art arda başarısız açılışlarda kurtarmayı açar
		echo "$SURUM" > "$KD/kurulu"
		# Sistemden "kurtarmada şu ekranla aç" istendiyse (ör. Donanım Testi), bir kerelik
		[ -f "$KD/acilis-kipi" ] && mv "$KD/acilis-kipi" /run/kurtarma/acilis-kipi
		# Sistem art arda açılamadığı için açıldıysa (sistem initramfs'i yazar): ana ekranda gösterilir, bir kerelik
		[ -f "$KD/neden" ] && mv "$KD/neden" /run/kurtarma/neden
		# Kablosuz güncelleme (docs/mobil.md §12). Sistem "Şimdi Yükle"den önce bu kurtarmanın neler yapabildiğine bakar.
		echo "otomatik-guncelle otomatik-geri cekirdek" > "$KD/ozellikler"
		# Yeni yüklenen sürüm art arda açılamadıysa (sayaç + "deneme" işareti): kendiliğinden önceki sürüme dön
		if [ -f /run/kurtarma/neden ] && [ -f "$KD/deneme" ] && [ -f "$VERI/$IMAJ_YOLU.onceki" ]; then
			echo geri > /run/kurtarma/acilis-kipi
			k "yeni sürüm açılamadı ($(cat /run/kurtarma/neden) deneme): önceki sürüme dönülecek"
		fi
		[ -f /run/kurtarma/acilis-kipi ] && k "açılış kipi: $(cat /run/kurtarma/acilis-kipi)"
		k "veri bölümü bağlandı: $VERI_AYGIT"
	else
		k "UYARI: veri bölümü bağlanamadı ($VERI_AYGIT)"
	fi
	# SSH (dropbear): yalnız anahtarla; anahtarlar sistemdeki kullanıcının authorized_keys'inden
	mkdir -p /root/.ssh; chmod 700 /root /root/.ssh
	: > /root/.ssh/authorized_keys.yeni
	if [ -f "$VERI/${IMAJ_YOLU}" ]; then
		mkdir -p /sistem
		if mount -t ext4 -o loop,ro,noload "$VERI/$IMAJ_YOLU" /sistem; then
			cat "/sistem/home/$KULLANICI/.ssh/authorized_keys" >> /root/.ssh/authorized_keys.yeni 2>/dev/null
			umount /sistem
			for l in /sys/block/loop*; do grep -q rootfs.img "$l/loop/backing_file" 2>/dev/null && losetup -d "/dev/$(basename "$l")"; done
		fi
	fi
	[ -f "$KD/authorized_keys" ] && cat "$KD/authorized_keys" >> /root/.ssh/authorized_keys.yeni
	chmod 600 /root/.ssh/authorized_keys.yeni
	mv /root/.ssh/authorized_keys.yeni /root/.ssh/authorized_keys
	k "SSH anahtarı: $(grep -c . /root/.ssh/authorized_keys) adet"
	# Sunucu anahtarı kalıcı (bilgisayar her açılışta "anahtar değişti" demesin)
	if [ -s "$KD/dropbear_ed25519_host_key" ]; then cp "$KD/dropbear_ed25519_host_key" /run/kurtarma/
	else
		dropbearkey -t ed25519 -f /run/kurtarma/dropbear_ed25519_host_key >/dev/null 2>&1
		[ -d "$KD" ] && cp /run/kurtarma/dropbear_ed25519_host_key "$KD/"
	fi
	sync
	touch /run/kurtarma/veri-hazir
	# Başlangıç kaydı veri bölümüne de (kurtarma sonradan takılsa bile sistemden okunabilsin)
	[ -d "$KD" ] && cp /run/kurtarma/baslat.log "$KD/son-baslat.log" 2>/dev/null && sync
}
veri_hazirla &

# Ekran, açılış nedenini (neden, acilis-kipi) veri bölümünden okur: en çok 15 sn beklenir, sonra ekran yine açılır
i=0
while [ ! -e /run/kurtarma/veri-hazir ] && [ $i -lt 30 ]; do sleep 0.5; i=$((i + 1)); done
[ -e /run/kurtarma/veri-hazir ] || k "UYARI: veri bölümü 15 sn içinde hazır olmadı; ekran beklemeden açılıyor"
k "başlangıç bitti: $(date '+%T')"
