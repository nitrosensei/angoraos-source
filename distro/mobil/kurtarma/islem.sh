#!/bin/sh
# Angora Kurtarma işlemleri (busybox sh). Ekran (angora-kurtarma) ve tarayıcı sayfası bu betiği çağırır.
#
# Ekranla konuşma (stdout, satır satır):
#   D:<durum>   kullanıcıya gösterilen şu anki adım       Y:<0-100>  ilerleme yüzdesi
#   A:<satır>   adım listesine eklenir                     S:<0|1> <metin>  sonuç (0 = başarılı)
#   B:          sonuç ekranında "Sistemi Başlat" düğmesi de gösterilsin
# Teknik ayrıntılar stderr'e (/run/kurtarma/islem.log) yazılır; veri bölümü açıksa angora/kurtarma/islem.log'a da eklenir.
#
# Dizinler (userdata = /veri):
#   /veri/angora/rootfs.img           AngoraOS sistemi (kişisel dosyalar da içinde: /home)
#   /veri/angora/rootfs.img.onceki    güncellemeden önceki sistem (Önceki sürüme dön)
#   /veri/angora/android-data         Android katmanının verisi (Android uygulamaları)
#   /veri/angora/guncelleme/*.angora  yüklenecek güncelleme paketleri
#   /veri/angora/yedekler/*.tar.gz    yedekler
#   /veri/angora/kurtarma/            kurtarmanın kendi kayıtları (kurulu, islem.log, SSH anahtarları)
#   /veri/angora/acilis-sayaci        başarısız açılış sayacı (sistem initramfs'i artırır, sistem açılınca silinir)

. "${KURTARMA_AYAR:-/etc/kurtarma.conf}"
VERI="${VERI:-/veri}"
A="$VERI/angora"
IMAJ="$VERI/${IMAJ_YOLU:-angora/rootfs.img}"
SISTEM=/sistem
KD="$A/kurtarma"
GUN="$A/guncelleme"
YED="$A/yedekler"
KUL="${KULLANICI:-angora}"
KUL_UID="${KULLANICI_UID:-32011}"
ANAHTAR=/etc/angora-kurtarma.pem
RUN=/run/kurtarma
mkdir -p "$RUN"

d() { echo "D:$*"; echo "[$(date '+%F %T')] $*" >&2; }
adim() { echo "A:$*"; echo "[$(date '+%F %T')] · $*" >&2; }
basarili() { echo "S:0 $*"; echo "[$(date '+%F %T')] BAŞARILI: $*" >&2; kaydet "BAŞARILI: $*"; exit 0; }
hata() {
	echo "S:1 $*"; echo "[$(date '+%F %T')] HATA: $*" >&2; kaydet "HATA: $*"
	[ -n "${KAL_HATADA:-}" ] && echo "K:"          # kendiliğinden yeniden başlatma: ekranda kal
	[ -n "${SONUC_SURUM:-}" ] && sonuc_yaz hata "$SONUC_SURUM" "$*"
	exit 1
}
kaydet() { veri_acik && mkdir -p "$KD" && echo "[$(date '+%F %T')] $ISLEM_AD: $*" >> "$KD/islem.log" 2>/dev/null; }

veri_acik() { grep -q " $VERI " /proc/mounts; }
veri_rw() { grep " $VERI " /proc/mounts | grep -q " rw[ ,]"; }

veri_bagla() {
	veri_acik && { veri_rw || mount -o remount,rw "$VERI"; return; }
	mkdir -p "$VERI"
	mount -t ext4 -o rw,noatime "$VERI_AYGIT" "$VERI" 2>&2 || return 1
}

# Sistem görüntüsünü bağlar. sistem_bagla ro|rw. Zaten bağlıysa ve istenen rw ise yeniden bağlar.
sistem_bagla() {
	[ -f "$IMAJ" ] || return 1
	if grep -q " $SISTEM " /proc/mounts; then
		[ "$1" = rw ] || return 0
		grep " $SISTEM " /proc/mounts | grep -q " rw[ ,]" && return 0
		mount -o remount,rw "$SISTEM" && return 0
		sistem_birak
	fi
	mkdir -p "$SISTEM"
	if [ "$1" = rw ]; then mount -t ext4 -o loop,rw,noatime "$IMAJ" "$SISTEM"
	else mount -t ext4 -o loop,ro,noload "$IMAJ" "$SISTEM"; fi
}
sistem_birak() {
	for m in $(grep " $SISTEM/" /proc/mounts | cut -d' ' -f2 | sort -r); do umount "$m" 2>/dev/null; done
	grep -q " $SISTEM " /proc/mounts && { umount "$SISTEM" 2>/dev/null || umount -l "$SISTEM"; }
	# boşta kalan loop aygıtlarını bırak
	for l in /sys/block/loop*; do
		[ -f "$l/loop/backing_file" ] || continue
		grep -q "rootfs.img" "$l/loop/backing_file" 2>/dev/null && losetup -d "/dev/$(basename "$l")" 2>/dev/null
	done
	return 0
}

# Kişisel dosya ve ayarların sistem içindeki yerleri (yedek, taşıma ve fabrika ayarlarında ortak liste)
KISISEL="home etc/NetworkManager/system-connections var/lib/bluetooth var/lib/angora"

boyut() { # bayt → "1,2 GB"
	awk -v b="$1" 'BEGIN { split("bayt KB MB GB TB", u, " "); i = 1; while (b >= 1000 && i < 5) { b /= 1000; i++ }
		s = (i == 1) ? sprintf("%d %s", b, u[i]) : sprintf("%.1f %s", b, u[i]); gsub(/\./, ",", s); print s }'
}
tarih() { date -d "@$(stat -c %Y "$1")" '+%d.%m.%Y %H:%M' 2>/dev/null; }
bos_yer() { df -kP "$1" 2>/dev/null | awk 'NR == 2 { print $4 * 1024 }'; }

# Güncelleme paketinden alan oku: paket_alan <paket> <alan>   (bilgi.txt, imza denetlenmeden: yalnız gösterim için)
paket_bilgi() { tar -xOf "$1" bilgi.txt 2>/dev/null; }
alan_al() { sed -n "s/^$1=//p" | head -1; }

# İmza: bilgi.txt'nin Ed25519 imzası (distro/kurtarma/kurtarma-genel.pem ile aynı anahtar)
imza_dogrula() { # imza_dogrula <bilgi> <imza>
	openssl pkeyutl -verify -pubin -inkey "$ANAHTAR" -rawin -in "$1" -sigfile "$2" >/dev/null 2>&1
}

# ── Kablosuz güncelleme (OTA, docs/mobil.md §12) ──
# Sonuç kaydı: sistem (Ayarlar → Yazılım Güncelleme, bildirim) açılınca okur. durum: basarili | hata | geri-alindi
sonuc_yaz() { # sonuc_yaz <durum> <sürüm> <ileti>
	veri_rw || return 0
	mkdir -p "$GUN"
	printf 'durum=%s\nsurum=%s\nileti=%s\nzaman=%s\n' "$1" "$2" "$3" "$(date +%s)" > "$GUN/son-kurulum.yeni" &&
		mv "$GUN/son-kurulum.yeni" "$GUN/son-kurulum"
	sync
}

# Çekirdek (boot bölümü). Yazmadan önce bölümün tamamı saklanır; yazılan geri okunup sha256 ile karşılaştırılır.
# DİKKAT (X606F): normal açılıştaki sistemden boot bölümü yazılamıyor (LK eMMC yazma koruması). Kurtarmada
# yazılabildiği henüz SINANMADI; yazılamazsa eskisi yerinde kalır ve hiçbir şey değişmeden durulur.
BOOT="/dev/block/by-name/${BOOT_BOLUM:-boot}"
boot_ozet() { # boot_ozet <bayt> — bölümün başındaki <bayt>'ın sha256'sı (önbellek değil, aygıttan)
	sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
	head -c "$1" "$BOOT" | sha256sum | cut -d' ' -f1
}
boot_yaz() { # boot_yaz <görüntü> <sha256> → 0: yazıldı ve geri okununca tuttu
	[ -b "$BOOT" ] || return 1
	blockdev --setrw "$BOOT" 2>/dev/null
	dd if="$1" of="$BOOT" bs=1048576 conv=fsync 2>&2 || return 1
	[ "$(boot_ozet "$(stat -c %s "$1")")" = "$2" ]
}
boot_sakla() { # boot_sakla <dosya> — şu anki boot bölümünün tamamını dosyaya kopyalar (boyu denetlenir)
	b=$(blockdev --getsize64 "$BOOT" 2>/dev/null)
	[ -n "$b" ] && dd if="$BOOT" of="$1" bs=1048576 2>&2 && [ "$(stat -c %s "$1")" = "$b" ]
}
# boot_degistir <yeni_görüntü> <yeni_sha> <eskinin_saklanacağı_dosya>: saklar, yazar, tutmazsa eskisini geri yazar.
# Dönüş: 0 yazıldı · 1 yazılamadı ama eski çekirdek yerinde (hiçbir şey değişmedi) · 2 eski çekirdek de geri yazılamadı
boot_degistir() {
	boot_sakla "$3.yeni" || { rm -f "$3.yeni"; return 1; }
	eski=$(sha256sum < "$3.yeni" | cut -d' ' -f1)
	if boot_yaz "$1" "$2"; then mv "$3.yeni" "$3"; return 0; fi
	# Yazma hiç tutmadıysa (yazma koruması: tek bayt değişmez) bölüm zaten eski hâlinde; yeniden yazmaya gerek yok
	[ "$(boot_ozet "$(stat -c %s "$3.yeni")")" = "$eski" ] && { rm -f "$3.yeni"; return 1; }
	adim "Çekirdek yazılamadı; eskisi geri yazılıyor"
	if boot_yaz "$3.yeni" "$eski"; then rm -f "$3.yeni"; return 1; fi
	mv "$3.yeni" "$3"
	return 2
}
CEKIRDEK_KURTARMA="Tableti kapatmayın ve bilgisayara bağlayın: Güncelleme Yükle'den yeniden deneyin ya da bilgisayardan fastboot ile boot bölümünü yazın (docs/mobil.md §12)."

# Kişisel verileri bir sistem görüntüsünden ötekine taşır: veri_tasi <kaynak_kök> <hedef_kök>
veri_tasi() {
	K="$1"; H="$2"
	for y in $KISISEL; do
		[ -e "$K/$y" ] || continue
		adim "Taşınıyor: /$y"
		mkdir -p "$H/$y"
		rm -rf "$H/$y"
		mkdir -p "$(dirname "$H/$y")"
		cp -a "$K/$y" "$H/$y" || return 1
	done
	# Kullanıcının parolası ve makine kimliği de taşınır
	if [ -f "$K/etc/shadow" ] && [ -f "$H/etc/shadow" ]; then
		satir=$(grep "^$KUL:" "$K/etc/shadow")
		[ -n "$satir" ] && grep -q "^$KUL:" "$H/etc/shadow" && {
			awk -v k="$KUL" -v s="$satir" -F: 'BEGIN { OFS = ":" } $1 == k { print s; next } { print }' "$H/etc/shadow" > "$H/etc/shadow.yeni" &&
				chmod 640 "$H/etc/shadow.yeni"; chown 0:42 "$H/etc/shadow.yeni" 2>/dev/null
			mv "$H/etc/shadow.yeni" "$H/etc/shadow"
		}
	fi
	[ -f "$K/etc/machine-id" ] && cp -a "$K/etc/machine-id" "$H/etc/machine-id"
	return 0
}

ISLEM_AD="$1"
case "$1" in

# ─────────────────────────── Genel ───────────────────────────
birak)  # yeniden başlatmadan önce diskleri bırak
	sync
	# Bu oturumun kayıtları veri bölümüne (sistemden de okunabilsin: /userdata/angora/kurtarma/son-oturum/)
	if veri_rw && [ -d "$KD" ]; then
		mkdir -p "$KD/son-oturum" && cp "$RUN"/*.log "$RUN"/test-sonucu.txt "$KD/son-oturum/" 2>/dev/null
		dmesg > "$KD/son-oturum/cekirdek.txt" 2>/dev/null
	fi
	sync
	sistem_birak
	veri_acik && { umount "$VERI" 2>/dev/null || mount -o remount,ro "$VERI"; }
	sync
	exit 0
	;;

sayac-sifirla)
	veri_bagla && rm -f "$A/acilis-sayaci" && sync
	;;

sistem-usb)  # sistemin açılınca uygulayacağı USB kipi: tani | sarj | yok (sistem yok). Kayıt: oturum/usb-modu
	sistem_bagla ro 2>/dev/null || { echo yok; exit 0; }
	m=$(tr -d ' \n' < "$SISTEM/etc/angora/usb-modu" 2>/dev/null)
	[ "$m" = sarj ] && echo sarj || echo tani
	;;

sistem-usb-yaz)  # sistem-usb-yaz tani|sarj — yalnız kayıt dosyası; sistem sonraki açılışta uygular
	case "$2" in tani|sarj) ;; *) echo "kullanım: $0 sistem-usb-yaz tani|sarj" >&2; exit 2 ;; esac
	sistem_bagla rw || exit 1
	mkdir -p "$SISTEM/etc/angora" && echo "$2" > "$SISTEM/etc/angora/usb-modu.yeni" &&
		mv -f "$SISTEM/etc/angora/usb-modu.yeni" "$SISTEM/etc/angora/usb-modu" || exit 1
	sync; sistem_birak
	kaydet "sistem USB kipi: $2"
	echo "$2"
	;;

bilgisayar-ip)
	[ -f "$RUN/udhcpd.leases" ] && dumpleases -f "$RUN/udhcpd.leases" 2>/dev/null | awk 'NR > 1 && $2 ~ /^[0-9.]+$/ { print $2; exit }'
	;;

durum-json)
	PIL_YUZDE=$(cat "$PIL/capacity" 2>/dev/null); [ "$(cat "$PIL/status" 2>/dev/null)" = Charging ] && PIL_SARJ=true
	sistem_surum=""
	if sistem_bagla ro 2>/dev/null; then
		sistem_surum=$(sed -n 's/^ANGORA_SURUM=\(SURUM=\)\{0,1\}//p' "$SISTEM/etc/angora-mobil" 2>/dev/null)
	fi
	printf '{"aygit":"%s","aygit_ad":"%s","kurtarma_surum":"%s","sistem_surum":"%s","pil":%s,"sarj":%s,"bos":%s,' \
		"$AYGIT" "$AYGIT_AD" "$SURUM" "$sistem_surum" "${PIL_YUZDE:--1}" "${PIL_SARJ:-false}" "$(bos_yer "$VERI" || echo 0)"
	printf '"guncellemeler":['
	i=0
	for f in "$GUN"/*.angora; do
		[ -f "$f" ] || continue
		[ $i -gt 0 ] && printf ','
		printf '{"ad":"%s","boyut":%s,"tarih":"%s"}' "$(basename "$f")" "$(stat -c %s "$f")" "$(tarih "$f")"
		i=$((i + 1))
	done
	printf '],"yedekler":['
	i=0
	for f in $(ls -t "$YED"/*.tar.gz 2>/dev/null); do
		[ $i -gt 0 ] && printf ','
		printf '{"ad":"%s","boyut":%s,"tarih":"%s"}' "$(basename "$f")" "$(stat -c %s "$f")" "$(tarih "$f")"
		i=$((i + 1))
	done
	printf '],"gunlukler":['
	"$0" gunluk-liste 2>/dev/null | awk -F'|' '{ printf "%s{\"kimlik\":\"%s\",\"ad\":\"%s\"}", (NR > 1 ? "," : ""), $1, $2 }'
	printf ']}\n'
	;;

# ─────────────────────────── Güncelleme ───────────────────────────
guncelleme-liste)
	for f in "$GUN"/*.angora; do
		[ -f "$f" ] || continue
		b=$(paket_bilgi "$f")
		s=$(echo "$b" | alan_al surum); ay=$(echo "$b" | alan_al aygit)
		if [ -n "$s" ]; then ac="AngoraOS Mobile $s${ay:+ · $ay} · $(tarih "$f")"; else ac="Paket okunamadı · $(tarih "$f")"; fi
		echo "paket|$f|$(basename "$f")|$ac|$(boyut "$(stat -c %s "$f")")"
	done
	if [ -f "$IMAJ.onceki" ]; then
		s=$(cat "$KD/onceki-surum" 2>/dev/null)
		echo "onceki|$IMAJ.onceki|Önceki sürüme dön|${s:-Güncellemeden önceki sistem} · $(tarih "$IMAJ.onceki")|"
	fi
	;;

dogrula|guncelle)
	P="$2"
	[ -f "$P" ] || hata "Paket bulunamadı."
	T="$RUN/paket"; rm -rf "$T"; mkdir -p "$T"
	d "AngoraOS imzası denetleniyor…"
	tar -xf "$P" -C "$T" bilgi.txt bilgi.txt.sig 2>&2 || hata "Bu dosya bir AngoraOS güncelleme paketi değil."
	imza_dogrula "$T/bilgi.txt" "$T/bilgi.txt.sig" || hata "Paketin AngoraOS imzası tutmuyor. Güvenliğiniz için yüklenmedi."
	adim "İmza doğru"
	tur=$(alan_al tur < "$T/bilgi.txt"); ay=$(alan_al aygit < "$T/bilgi.txt"); s=$(alan_al surum < "$T/bilgi.txt")
	dosya=$(alan_al dosya < "$T/bilgi.txt"); ozet=$(alan_al sha256 < "$T/bilgi.txt")
	acik=$(alan_al acik_boyut < "$T/bilgi.txt"); pboy=$(alan_al boyut < "$T/bilgi.txt")
	[ "$tur" = "angora-mobil-sistem" ] || hata "Bu paket AngoraOS Mobile sistemi içermiyor."
	[ "$ay" = "$AYGIT" ] || hata "Bu paket başka bir aygıt ($ay) için hazırlanmış; bu tablet $AYGIT."
	case "$dosya" in */*|"") hata "Paket bozuk.";; esac
	[ -n "$ozet" ] && [ -n "$acik" ] || hata "Paket bozuk."
	# İsteğe bağlı yeni çekirdek (paket-hazirla.sh BOOT_IMG): boot.img, bölümden büyük olamaz
	bdosya=$(alan_al boot_dosya < "$T/bilgi.txt"); bozet=$(alan_al boot_sha256 < "$T/bilgi.txt")
	bboy=$(alan_al boot_boyut < "$T/bilgi.txt")
	if [ -n "$bozet" ]; then
		[ "$bdosya" = boot.img ] && [ -n "$bboy" ] || hata "Paket bozuk."
		[ -b "$BOOT" ] || hata "Bu tablette çekirdek bölümü ($BOOT) bulunamadı; paket yüklenemez."
		[ "$bboy" -le "$(blockdev --getsize64 "$BOOT" 2>/dev/null || echo 0)" ] || hata "Paketteki çekirdek bölüme sığmıyor."
	fi
	adim "Aygıt uyumlu: $AYGIT_AD"
	gerek=$((acik + 512 * 1024 * 1024))
	[ -f "$IMAJ.onceki" ] && gerek=$((gerek - $(stat -c %s "$IMAJ.onceki")))
	[ "$(bos_yer "$VERI")" -gt "$gerek" ] 2>/dev/null || hata "Tablette yeterli boş yer yok: en az $(boyut $gerek) gerekiyor."
	if [ "$1" = dogrula ]; then
		d "Paketin bütünlüğü denetleniyor (bir iki dakika sürebilir)…"
		o=$(tar -xOf "$P" "$dosya" | sha256sum | cut -d' ' -f1)
		[ "$o" = "$ozet" ] || hata "Paket bozulmuş (indirme ya da kopyalama sırasında). Yeniden göndermeyi deneyin."
		if [ -n "$bozet" ]; then
			[ "$(tar -xOf "$P" "$bdosya" | sha256sum | cut -d' ' -f1)" = "$bozet" ] || hata "Paketteki çekirdek bozuk."
			adim "Yeni çekirdek doğru"
		fi
		su=""; [ -f "$IMAJ" ] && sistem_bagla ro && su=$(sed -n 's/^ANGORA_SURUM=//p' "$SISTEM/etc/angora-mobil" 2>/dev/null)
		sistem_birak
		basarili "AngoraOS Mobile $s · $AYGIT_AD${su:+ (şu an yüklü: $su)}. İmza ve bütünlük doğru."
	fi
	# ── kur ──
	veri_bagla || hata "Dahili bellek açılamadı."
	sistem_birak
	Y="$IMAJ.yeni"; rm -f "$Y"
	d "Yeni sistem açılıyor…"
	mkfifo "$RUN/ozet.fifo" 2>/dev/null
	sha256sum < "$RUN/ozet.fifo" | cut -d' ' -f1 > "$RUN/ozet" &
	OP=$!
	( while sleep 1; do [ -f "$Y" ] || continue; b=$(stat -c %s "$Y"); echo "Y:$((b / (acik / 100 + 1)))"; done ) &
	IP=$!
	case "$dosya" in
		*.gz) tar -xOf "$P" "$dosya" | tee "$RUN/ozet.fifo" | gzip -dc > "$Y" ;;
		*.xz) tar -xOf "$P" "$dosya" | tee "$RUN/ozet.fifo" | xz -dc > "$Y" ;;
		*) tar -xOf "$P" "$dosya" | tee "$RUN/ozet.fifo" > "$Y" ;;
	esac
	r=$?
	kill $IP 2>/dev/null; wait $OP; rm -f "$RUN/ozet.fifo"
	[ $r -eq 0 ] || { rm -f "$Y"; hata "Yeni sistem açılamadı (yer bitmiş ya da paket bozuk olabilir)."; }
	[ "$(cat "$RUN/ozet")" = "$ozet" ] || { rm -f "$Y"; hata "Paket bozulmuş; yükleme yapılmadı, şu anki sistem yerinde."; }
	echo "Y:100"
	adim "Yeni sistem hazır"
	if [ -f "$IMAJ" ]; then
		d "Kişisel dosyalarınız ve ayarlarınız yeni sürüme taşınıyor…"
		mkdir -p /yeni
		mount -t ext4 -o loop,rw "$Y" /yeni || { rm -f "$Y"; hata "Yeni sistem bağlanamadı."; }
		if sistem_bagla ro && veri_tasi "$SISTEM" /yeni; then
			eski=$(sed -n 's/^ANGORA_SURUM=//p' "$SISTEM/etc/angora-mobil" 2>/dev/null)
			eski_t=$(sed -n 's/^DERLEME=//p' "$SISTEM/etc/angora-mobil" 2>/dev/null)
		else
			umount /yeni; sistem_birak; rm -f "$Y"; hata "Kişisel dosyalar taşınamadı; yükleme yapılmadı, şu anki sistem yerinde."
		fi
		sync; umount /yeni; sistem_birak
	fi
	# Çekirdek: sistem değiştirilmeden HEMEN önce. Yazılamazsa yeni sistem atılır, hiçbir şey değişmez.
	if [ -n "$bozet" ]; then
		d "Yeni çekirdek yazılıyor…"
		tar -xOf "$P" "$bdosya" > "$RUN/boot.img" && [ "$(sha256sum < "$RUN/boot.img" | cut -d' ' -f1)" = "$bozet" ] ||
			{ rm -f "$Y" "$RUN/boot.img"; hata "Paketteki çekirdek okunamadı; hiçbir şey değişmedi."; }
		boot_degistir "$RUN/boot.img" "$bozet" "$A/boot.img.onceki"
		r=$?; rm -f "$RUN/boot.img"
		[ $r -eq 1 ] && { rm -f "$Y"; hata "Yeni çekirdek yazılamadı (bölüm yazmaya kapalı olabilir). Hiçbir şey değişmedi; tablet şu anki sürümle açılır."; }
		[ $r -eq 2 ] && { rm -f "$Y"; KAL_HATADA=1; hata "Çekirdek bölümü yazılamadı ve eskisi de geri yazılamadı. $CEKIRDEK_KURTARMA"; }
		adim "Yeni çekirdek yazıldı ve doğrulandı"
	else
		rm -f "$A/boot.img.onceki"     # önceki sistemin çekirdeği şu ankiyle aynı: saklanacak ayrı çekirdek yok
	fi
	if [ -f "$IMAJ" ]; then
		d "Sistem değiştiriliyor…"
		rm -f "$IMAJ.onceki"
		mv "$IMAJ" "$IMAJ.onceki"
		mkdir -p "$KD"; echo "AngoraOS Mobile ${eski:-?}${eski_t:+ ($eski_t)}" > "$KD/onceki-surum"
	fi
	mv "$Y" "$IMAJ"
	sync
	rm -f "$A/acilis-sayaci"
	# Yeni sürüm deneniyor: art arda açılamazsa (initramfs sayacı) kurtarma kendiliğinden önceki sürüme döner
	# (baslat.sh → otomatik-geri). Sistem açılıp kabuk 30 sn ayakta kalınca angora-acilis-tamam.service siler.
	[ -f "$IMAJ.onceki" ] && { mkdir -p "$KD"; printf 'surum=%s\nzaman=%s\n' "$s" "$(date +%s)" > "$KD/deneme"; }
	sonuc_yaz basarili "$s" ""
	sync
	echo "B:"
	basarili "AngoraOS Mobile $s yüklendi. Sorun çıkarsa Güncelleme Yükle ekranından önceki sürüme dönebilirsiniz."
	;;

onceki-surum)
	veri_bagla || hata "Dahili bellek açılamadı."
	[ -f "$IMAJ.onceki" ] || hata "Önceki sürüm bulunamadı."
	sistem_birak
	d "Kişisel dosyalarınız ve ayarlarınız önceki sürüme taşınıyor…"
	mkdir -p /yeni
	mount -t ext4 -o loop,rw "$IMAJ.onceki" /yeni || hata "Önceki sürüm bağlanamadı (bozuk olabilir)."
	# Kendiliğinden geri dönüşte (otomatik-geri) taşıma yapılmaz: yeni sürüm hiç 30 sn ayakta kalamadı, kişisel
	# veriler güncellemede önceki sistemden alınmıştı ve orada duruyor; bozuk sistemden kopyalamak risk olur.
	if [ -f "$IMAJ" ] && sistem_bagla ro; then
		if [ -z "${OTOMATIK_GERI:-}" ]; then
			veri_tasi "$SISTEM" /yeni || { umount /yeni; sistem_birak; hata "Kişisel dosyalar taşınamadı; hiçbir şey değişmedi."; }
		fi
		simdiki=$(sed -n 's/^ANGORA_SURUM=//p' "$SISTEM/etc/angora-mobil" 2>/dev/null)
	fi
	geri=$(sed -n 's/^ANGORA_SURUM=//p' /yeni/etc/angora-mobil 2>/dev/null)
	sync; umount /yeni; sistem_birak
	# Güncelleme çekirdeği de değiştirdiyse önceki çekirdek de geri yazılır (şu anki, ileri dönüş için saklanır)
	if [ -f "$A/boot.img.onceki" ]; then
		d "Önceki çekirdek yazılıyor…"
		boot_degistir "$A/boot.img.onceki" "$(sha256sum < "$A/boot.img.onceki" | cut -d' ' -f1)" "$A/boot.img.gecici"
		r=$?
		[ $r -eq 1 ] && hata "Önceki çekirdek yazılamadı (bölüm yazmaya kapalı olabilir). Hiçbir şey değişmedi."
		[ $r -eq 2 ] && { KAL_HATADA=1; hata "Çekirdek bölümü yazılamadı ve eskisi de geri yazılamadı. $CEKIRDEK_KURTARMA"; }
		mv "$A/boot.img.gecici" "$A/boot.img.onceki"
		adim "Önceki çekirdek yazıldı ve doğrulandı"
	fi
	d "Sistem değiştiriliyor…"
	mv "$IMAJ.onceki" "$IMAJ.gecici" && { [ -f "$IMAJ" ] && mv "$IMAJ" "$IMAJ.onceki"; mv "$IMAJ.gecici" "$IMAJ"; }
	echo "AngoraOS Mobile ${simdiki:-?}" > "$KD/onceki-surum"
	rm -f "$KD/deneme"
	sync
	rm -f "$A/acilis-sayaci"
	if [ -n "${OTOMATIK_GERI:-}" ]; then
		sonuc_yaz geri-alindi "${SONUC_SURUM:-$simdiki}" "AngoraOS Mobile ${SONUC_SURUM:-$simdiki} art arda açılamadı; önceki sürüme dönüldü."
		echo "B:"
		basarili "AngoraOS Mobile ${SONUC_SURUM:-$simdiki} art arda açılamadığı için AngoraOS Mobile ${geri:-önceki sürüm} yeniden etkinleştirildi. Dosyalarınız yerinde."
	fi
	echo "B:"
	basarili "AngoraOS Mobile ${geri:-önceki sürüm} yeniden etkin. Vazgeçerseniz aynı ekrandan geri dönebilirsiniz."
	;;

# Sistemden "Şimdi Yükle" (angora/mobil_guncelleme.py: guncelleme/kur.istek + kurtarma/acilis-kipi=guncelle).
# İstek bir kerelik silinir (yarıda kalsa bile kurtarma her açılışta yeniden denemez), dosyanın tamamı istekteki
# sha256'yla karşılaştırılır (sistemin indirip doğruladığı dosya mı), sonra olağan "guncelle" her şeyi yeniden denetler.
otomatik-guncelle)
	veri_bagla || hata "Dahili bellek açılamadı."
	I="$GUN/kur.istek"
	[ -f "$I" ] || hata "Yüklenecek güncelleme bulunamadı. Tablet şu anki sürümle açılır."
	pa=$(alan_al paket < "$I"); oz=$(alan_al sha256 < "$I"); SONUC_SURUM=$(alan_al surum < "$I")
	export SONUC_SURUM
	rm -f "$I"; sync
	case "$pa" in */*|"") hata "Güncelleme isteği bozuk. Tablet şu anki sürümle açılır." ;; esac
	P="$GUN/$pa"
	[ -f "$P" ] || hata "Güncelleme dosyası bulunamadı. Tablet şu anki sürümle açılır."
	d "İndirilen güncelleme denetleniyor…"
	[ "$(sha256sum < "$P" | cut -d' ' -f1)" = "$oz" ] ||
		hata "İndirilen güncelleme değişmiş ya da bozulmuş, yüklenmedi. Tablet şu anki sürümle açılır."
	adim "İndirilen dosya doğru"
	exec "$0" guncelle "$P"
	;;

# Yeni yüklenen sürüm art arda açılamadı (initramfs sayacı + kurtarma/deneme işareti; baslat.sh karar verir).
# İşaret önce silinir: geri dönüş de olmazsa döngü olmaz, kurtarma ekranda kalır.
otomatik-geri)
	veri_bagla || { KAL_HATADA=1; hata "Dahili bellek açılamadı."; }
	SONUC_SURUM=$(alan_al surum < "$KD/deneme" 2>/dev/null)
	rm -f "$KD/deneme"; sync
	OTOMATIK_GERI=1 KAL_HATADA=1
	export SONUC_SURUM OTOMATIK_GERI KAL_HATADA
	exec "$0" onceki-surum
	;;

# ─────────────────────────── Yedek ───────────────────────────
yedek-liste)
	if [ -f "$IMAJ" ]; then echo "sistem|1"; else echo "sistem|0"; fi
	for f in $(ls -t "$YED"/*.tar.gz 2>/dev/null); do
		echo "yedek|$f|$(basename "$f" .tar.gz)|$(tarih "$f")|$(boyut "$(stat -c %s "$f")")"
	done
	;;

yedek-al|yedek-akis)
	veri_bagla 2>/dev/null
	sistem_bagla ro || { [ "$1" = yedek-al ] && hata "AngoraOS sistemi açılamadı; yedek alınamadı."; exit 1; }
	yerler=""
	for y in $KISISEL; do [ -e "$SISTEM/$y" ] && yerler="$yerler $y"; done
	if [ "$1" = yedek-akis ]; then
		tar -czf - -C "$SISTEM" $yerler
		exit $?
	fi
	mkdir -p "$YED"
	AD="$YED/angora-yedek-$AYGIT-$(date +%Y%m%d-%H%M)${3:+-$3}.tar.gz"
	gerek=$(du -sk -x $(for y in $yerler; do echo "$SISTEM/$y"; done) 2>/dev/null | awk '{ t += $1 } END { print t * 1024 }')
	[ "$(bos_yer "$VERI")" -gt "$gerek" ] 2>/dev/null || hata "Tablette yedek için yeterli boş yer yok."
	d "Kişisel dosyalarınız ve ayarlarınız yedekleniyor…"
	# Yüzde tahmini: sıkıştırılmış boy ≈ içeriğin yarısı (yalnız ilerleme göstergesi; 99'da durur)
	( while sleep 1; do [ -f "$AD.parca" ] && [ "$gerek" -gt 0 ] && { y=$(( $(stat -c %s "$AD.parca") * 100 / (gerek / 2 + 1) )); [ $y -gt 99 ] && y=99; echo "Y:$y"; }; done ) &
	IP=$!
	tar -czf "$AD.parca" -C "$SISTEM" $yerler
	r=$?
	kill $IP 2>/dev/null
	[ $r -eq 0 ] || { rm -f "$AD.parca"; hata "Yedek alınamadı."; }
	mv "$AD.parca" "$AD"; sync
	echo "Y:100"
	sistem_birak
	basarili "Yedek alındı: $(basename "$AD") ($(boyut "$(stat -c %s "$AD")"))."
	;;

yedek-geri)
	F="$2"
	[ -f "$F" ] || hata "Yedek bulunamadı."
	d "Yedek denetleniyor…"
	# Yalnız kişisel dosya yerlerine yazan yedekler kabul edilir (sistem dosyalarının üstüne yazılamaz)
	kotu=$(tar -tzf "$F" 2>/dev/null | awk -v izin="$KISISEL" 'BEGIN { n = split(izin, a, " ") }
		{ p = $0; sub(/^\.\//, "", p); ok = 0; for (i = 1; i <= n; i++) if (p == a[i] || p == a[i] "/" || index(p, a[i] "/") == 1) ok = 1
		  if (p ~ /(^|\/)\.\.(\/|$)/) ok = 0; if (!ok) { print p; exit } }')
	tar -tzf "$F" >/dev/null 2>&1 || hata "Yedek dosyası bozuk."
	[ -z "$kotu" ] || hata "Bu dosya bir AngoraOS yedeği değil (izin verilmeyen içerik: $kotu)."
	adim "Yedek sağlam"
	d "Şu anki durumunuz ayrıca yedekleniyor…"
	"$0" yedek-al "" geri-yukleme-oncesi > /dev/null || hata "Şu anki durum yedeklenemedi; geri yükleme yapılmadı."
	adim "Şu anki durum yedeklendi"
	sistem_bagla rw || hata "AngoraOS sistemi açılamadı."
	d "Yedek geri yükleniyor…"
	tar -xzf "$F" -C "$SISTEM" || { sistem_birak; hata "Geri yükleme yarıda kaldı. Bir önceki durumunuz Yedekler listesinde."; }
	sync; sistem_birak
	echo "B:"
	basarili "Yedek geri yüklendi."
	;;

# ─────────────────────────── Fabrika ayarları ───────────────────────────
fabrika)
	veri_bagla || hata "Dahili bellek açılamadı."
	sistem_bagla rw || hata "AngoraOS sistemi açılamadı. Önce Sistemi Onar → Diski denetle'yi deneyin."
	S="$SISTEM"
	d "Kişisel dosyalar siliniyor…"
	[ -d "$S/etc/skel" ] || hata "Sistem eksik (etc/skel yok)."
	rm -rf "$S/home/$KUL"
	mkdir -p "$S/home/$KUL"
	cp -a "$S/etc/skel/." "$S/home/$KUL/"
	chown -R "$KUL_UID:$KUL_UID" "$S/home/$KUL"
	chmod 700 "$S/home/$KUL"
	adim "Kişisel dosyalar silindi"
	d "Ağlar, Bluetooth ve ayarlar siliniyor…"
	rm -f "$S"/etc/NetworkManager/system-connections/*
	rm -rf "$S"/var/lib/bluetooth/*
	rm -rf "$S"/var/lib/angora/*
	rm -rf "$S"/var/log/journal/*
	adim "Ağlar ve ayarlar silindi"
	d "Kullanıcı parolası sıfırlanıyor…"
	oz=$(openssl passwd -6 1234 2>/dev/null)
	if [ -n "$oz" ] && grep -q "^$KUL:" "$S/etc/shadow"; then
		awk -v k="$KUL" -v o="$oz" -v g="$(( $(date +%s) / 86400 ))" -F: 'BEGIN { OFS = ":" } $1 == k { $2 = o; $3 = g } { print }' "$S/etc/shadow" > "$S/etc/shadow.yeni" &&
			chown 0:42 "$S/etc/shadow.yeni" && chmod 640 "$S/etc/shadow.yeni" && mv "$S/etc/shadow.yeni" "$S/etc/shadow"
		adim "Parola: 1234"
	fi
	sync; sistem_birak
	d "Android uygulama verileri siliniyor…"
	if [ -d "$A/android-data" ]; then
		sahip=$(stat -c '%u:%g' "$A/android-data"); kip=$(stat -c '%a' "$A/android-data")
		rm -rf "$A/android-data"
		mkdir -p "$A/android-data"; chown "$sahip" "$A/android-data"; chmod "$kip" "$A/android-data"
	fi
	adim "Android verileri silindi"
	rm -f "$A/acilis-sayaci"
	sync
	echo "B:"
	basarili "Tablet fabrika ayarlarına döndü. Kullanıcı parolası: 1234."
	;;

# ─────────────────────────── Onarım ───────────────────────────
disk-onar)
	d "Diskler bırakılıyor…"
	sistem_birak
	sync
	if veri_acik; then umount "$VERI" 2>&2 || hata "Dahili bellek şu an kullanımda (bir aktarım sürüyor olabilir). Biraz sonra yeniden deneyin."; fi
	d "Dahili bellek denetleniyor…"
	e2fsck -fy "$VERI_AYGIT" >&2
	r1=$?
	adim "Dahili bellek: $( [ $r1 -eq 0 ] && echo sağlam || { [ $r1 -lt 4 ] && echo 'hatalar düzeltildi' || echo 'düzeltilemeyen hata'; } )"
	veri_bagla || hata "Dahili bellek denetlendi ama açılamadı."
	r2=0
	if [ -f "$IMAJ" ]; then
		d "AngoraOS sistem dosyası denetleniyor…"
		e2fsck -fy "$IMAJ" >&2
		r2=$?
		adim "AngoraOS sistemi: $( [ $r2 -eq 0 ] && echo sağlam || { [ $r2 -lt 4 ] && echo 'hatalar düzeltildi' || echo 'düzeltilemeyen hata'; } )"
	fi
	rm -f "$A/acilis-sayaci"
	sync
	[ $r1 -ge 4 ] || [ $r2 -ge 4 ] && hata "Bazı hatalar düzeltilemedi. Yedek alıp Güncelleme Yükle ile sistemi yeniden kurmanız gerekebilir."
	echo "B:"
	[ $r1 -eq 0 ] && [ $r2 -eq 0 ] && basarili "Disk sağlam, hata bulunmadı."
	basarili "Bulunan hatalar düzeltildi."
	;;

kabuk-sifirla)
	sistem_bagla rw || hata "AngoraOS sistemi açılamadı."
	E="$SISTEM/home/$KUL/.config"
	z=$(date +%Y%m%d-%H%M)
	n=0
	for y in angora AngoraOS; do
		[ -e "$E/$y" ] || continue
		mv "$E/$y" "$E/$y.yedek-$z" && n=$((n + 1))
		adim "~/.config/$y → $y.yedek-$z"
	done
	# Sistemde USB "yalnızca şarj"a alınmışsa tanılama portu yeniden açılır: sistem bozuksa bilgisayardan
	# (ssh angora@10.15.19.82) ulaşılabilsin. Kayıt biçimi: distro/mobil/oturum/usb-modu.
	U="$SISTEM/etc/angora/usb-modu"
	if [ "$(tr -d ' \n' < "$U" 2>/dev/null)" = sarj ]; then
		echo tani > "$U" && n=$((n + 1)) && adim "USB bağlantısı: bilgisayar bağlantısı yeniden açık"
	fi
	sync; sistem_birak
	echo "B:"
	[ $n -gt 0 ] && basarili "Ana ekran ve kabuk ayarları ilk haline döndü. Eski ayarlar .config klasöründe yedeklendi."
	basarili "Sıfırlanacak bir ayar yoktu; ayarlar zaten ilk halinde."
	;;

# ─────────────────────────── Günlükler ───────────────────────────
gunluk-liste)
	ls /sys/fs/pstore/console-ramoops* >/dev/null 2>&1 &&
		echo "pstore|Son açılışın çekirdek kaydı|Kurtarmaya geçmeden önceki açılış (çöktüyse son anları)|$(date -d "@$(stat -c %Y $(ls /sys/fs/pstore/console-ramoops* | head -1))" '+%d.%m %H:%M' 2>/dev/null)"
	if sistem_bagla ro 2>/dev/null; then
		n=$(ls "$SISTEM/var/lib/systemd/pstore" 2>/dev/null | wc -l)
		[ "$n" -gt 0 ] && echo "pstore-arsiv|Sistemin sakladığı çekirdek kayıtları|Önceki açılışlardan, en yenisi başta|$n kayıt"
		[ -d "$SISTEM/var/log/journal" ] && [ -n "$(ls "$SISTEM/var/log/journal" 2>/dev/null)" ] &&
			echo "journal|Son açılışın sistem günlüğü|AngoraOS'un son açılışındaki tüm kayıtlar|"
	fi
	echo "kurtarma|Kurtarma günlüğü|Bu ekranın ve çekirdeğin şu anki kayıtları|"
	[ -f "$KD/islem.log" ] && echo "islemler|Kurtarma işlem geçmişi|Güncelleme, yedek, onarım kayıtları|"
	[ -f "$RUN/test-sonucu.txt" ] && echo "test|Donanım testi sonucu|Son yapılan test|"
	;;

gunluk-yaz)
	C="$3"; [ "$C" = "-" ] && C=/dev/stdout
	case "$2" in
	pstore) for f in /sys/fs/pstore/console-ramoops* /sys/fs/pstore/pmsg-ramoops* /sys/fs/pstore/dmesg-ramoops*; do
			[ -f "$f" ] && { echo "══ $(basename "$f") ══"; cat "$f"; echo; }; done > "$C" ;;
	pstore-arsiv) sistem_bagla ro && for f in $(ls -t "$SISTEM"/var/lib/systemd/pstore/* "$SISTEM"/var/lib/systemd/pstore/*/* 2>/dev/null); do
			[ -f "$f" ] && { echo "══ ${f#$SISTEM} ($(tarih "$f")) ══"; cat "$f"; echo; }; done > "$C" ;;
	journal) sistem_bagla ro && chroot "$SISTEM" journalctl -D /var/log/journal -b -0 --no-pager -o short-monotonic > "$C" 2>&1 ;;
	kurtarma) { echo "══ başlangıç ══"; cat "$RUN/baslat.log" 2>/dev/null; echo "══ ekran ══"; cat "$RUN/arayuz.log" 2>/dev/null
			echo "══ işlemler ══"; cat "$RUN/islem.log" 2>/dev/null; echo "══ çekirdek ══"; dmesg; } > "$C" ;;
	islemler) cat "$KD/islem.log" > "$C" ;;
	test) cat "$RUN/test-sonucu.txt" > "$C" ;;
	*) echo "bilinmeyen günlük" > "$C" ;;
	esac
	;;

*)
	echo "kullanım: $0 <işlem> …" >&2
	exit 2
	;;
esac
