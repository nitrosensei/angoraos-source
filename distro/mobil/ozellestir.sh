#!/usr/bin/env bash
# rootfs.sh'ın mmdebstrap kancası: paketler kurulduktan sonra AngoraOS Mobile ayarları.
# Kullanım: ozellestir.sh <aygıt> <kök_dizin>   (elle de çalıştırılabilir; her adım yeniden çalıştırılabilir)
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
DEPO="$(cd "$BU/../.." && pwd)"
AYGIT="$1"; R="$2"
. "$BU/aygit/$AYGIT/aygit.conf"
case "${AYGIT_ANAHTAR:-}" in ""|/*) ;; *) AYGIT_ANAHTAR="$BU/aygit/$AYGIT/$AYGIT_ANAHTAR" ;; esac
log() { echo "ozellestir: $*" >&2; }
ic() { chroot "$R" env DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 "$@"; }

# ── Android katmanı (Droidian setup-gsi.sh ile aynı) ─────────────
# Halium'un aygıt yazılımı yükleyicisi ueventd ile çakışır
rm -f "$R/usr/lib/udev/rules.d/50-firmware.rules" "$R/lib/udev/rules.d/50-firmware.rules"
ic systemctl disable mobian-usb-gadget.service umtp-responder.service 2>/dev/null || true
ic systemctl enable lxc@android.service

# ── Kimlik: makine adı, dil, saat dilimi ─────────────────────────
echo "angora-$AYGIT_KOD" > "$R/etc/hostname"
grep -q "angora-$AYGIT_KOD" "$R/etc/hosts" 2>/dev/null || echo "127.0.1.1 angora-$AYGIT_KOD" >> "$R/etc/hosts"
echo 'LANG=tr_TR.UTF-8' > "$R/etc/default/locale"
ln -sf /usr/share/zoneinfo/Europe/Istanbul "$R/etc/localtime"; echo Europe/Istanbul > "$R/etc/timezone"
# Klavye (fiziksel klavye takılırsa) Türkçe Q
printf 'XKBMODEL="pc105"\nXKBLAYOUT="tr"\nXKBVARIANT=""\nXKBOPTIONS=""\n' > "$R/etc/default/keyboard"

# ── Kullanıcı ────────────────────────────────────────────────────
# Tek kullanıcı "angora" (uid 32011). İlk sürüm parolası 1234
# (Droidian'daki gibi); Kurulum Yardımcısı mobilde açılana dek elle değiştirilir: passwd
if ! ic id angora >/dev/null 2>&1; then
  # uid 1000 burada Android'in "system" kullanıcısıdır (AID_SYSTEM), dokunulmaz. Ubuntu Touch'taki phablet
  # gibi kullanıcı 32011'dir. chpasswd bu tabanda yok: parola özeti dışarıda üretilir.
  ic useradd -m -u 32011 -U -s /bin/bash -c "Angora" angora
  ic usermod -p "$(openssl passwd -6 1234)" angora
fi
# android_input: Android ueventd giriş aygıtlarını bu gruba verir; kabuk güç ve ses tuşlarını buradan okur
# android_inet/android_inet_raw: çekirdekte ANDROID_PARANOID_NETWORK açık; bu gruplar olmadan kullanıcı internet soketi açamaz
# (DNS çözülmez, Mağaza "internet yok" der)
for g in sudo video render audio bluetooth plugdev input android_input android_inet android_inet_raw dialout netdev; do
  ic getent group "$g" >/dev/null && ic usermod -aG "$g" angora || true
done
for g in android_input android_inet; do
  ic id -nG angora | tr ' ' '\n' | grep -qx "$g" || log "UYARI: angora $g grubunda değil (tuşlar/internet çalışmaz)"
done
# apt indirmeyi _apt kullanıcısıyla, ek grupları atarak yapar: birincil grubu android_inet olmazsa paket indiremez
ic getent group android_inet >/dev/null && ic usermod -g android_inet _apt
ic sudo -u angora xdg-user-dirs-update 2>/dev/null || true

# ── Angora Kabuk (kod, QML, simgeler, sesler) ────────────────────
bash "$BU/kabuk-kur.sh" "$DEPO/desktop" "$R"

# ── Oturum: phoc + kabuk ─────────────────────────────────────────
install -Dm644 "$BU/oturum/angora-mobil.service" "$R/etc/systemd/system/angora-mobil.service"
install -Dm644 "$BU/oturum/hwcomposer-angora.conf" "$R/etc/systemd/system/android-service@hwcomposer.service.d/20-angora.conf"
install -Dm755 "$BU/oturum/mobil-oturum" "$R/usr/lib/angora/mobil-oturum"
install -Dm755 "$BU/oturum/mobil-ici" "$R/usr/lib/angora/mobil-ici"
# Kesintisiz açılış: Plymouth logosu → açılış perdesi (aynı logo, swaybg) → kilit ekranı (bkz. angora-mobil.service)
install -Dm755 "$BU/oturum/acilis-perde" "$R/usr/lib/angora/acilis-perde"
install -Dm644 "$BU/oturum/plymouth-quit-angora.conf" "$R/etc/systemd/system/plymouth-quit.service.d/20-angora.conf"
# Bluetooth: bluebinder_post.sh adres bulamayınca servis düşüyordu (MediaTek'te adres NVRAM'de, fabrikada boş)
install -Dm755 "$BU/oturum/droid-get-bt-address.sh" "$R/usr/bin/droid/droid-get-bt-address.sh"
# Bluetooth eşleştirme: eşleştirme ajanı kabukta (desktop/angora/bt_arka.py, kod kartı kabuk/BtEsleme.qml). Daha önce
# eşleşmiş ama kendini sıfırlamış cihaz yeniden eşleşmek isterse BlueZ sessizce reddediyordu ("never"): artık sorulur.
[ -f "$R/etc/bluetooth/main.conf" ] && sed -i 's/^#\?JustWorksRepairing *=.*/JustWorksRepairing = confirm/' "$R/etc/bluetooth/main.conf"
# bluetooth.service ConfigurationDirectoryMode=0555 bekliyor; Droidian'ın 0755'i her açılışta uyarı yazdırıyordu
[ -d "$R/etc/bluetooth" ] && chmod 555 "$R/etc/bluetooth"
# SSH: Wi-Fi'dan parola yok (yalnız anahtar); parola yalnız USB tanılama portundan. Droidian'ın sshd_config'i
# sshd_config.d'yi okumuyordu: Include eklenir.
install -Dm644 "$BU/oturum/10-angora-ssh.conf" "$R/etc/ssh/sshd_config.d/10-angora-ssh.conf"
# Bluetooth: eşli cihazlar kendiliğinden yeniden bağlansın (bluebinder denetleyicisinde connectable kapalı kalıyordu)
install -Dm644 "$BU/oturum/bluetooth-angora.conf" "$R/etc/systemd/system/bluetooth.service.d/20-angora.conf"
# Günlük sınırı: kök dosya sistemini doldurmasın
install -Dm644 "$BU/oturum/journald-angora.conf" "$R/etc/systemd/journald.conf.d/20-angora.conf"
# Kök dosya sistemi tüm depolamaya yayılır (seyrek rootfs.img; her açılışta denetlenir, yalnız büyütür)
install -Dm755 "$BU/oturum/kok-buyut" "$R/usr/lib/angora/kok-buyut"
install -Dm644 "$BU/oturum/angora-kok-buyut.service" "$R/etc/systemd/system/angora-kok-buyut.service"
ln -sf /etc/systemd/system/angora-kok-buyut.service "$R/etc/systemd/system/multi-user.target.wants/angora-kok-buyut.service"
grep -q '^Include /etc/ssh/sshd_config.d/' "$R/etc/ssh/sshd_config" || sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' "$R/etc/ssh/sshd_config"
# Başarısız açılış sayacı: ekran 30 sn ayakta kalınca sıfırlanır (bkz. initramfs.sh yama 6)
install -Dm644 "$BU/oturum/angora-acilis-tamam.service" "$R/etc/systemd/system/angora-acilis-tamam.service"
# Donanım Testi → "Kurtarmada Test Et" (polkit kuralıyla parolasız)
install -Dm644 "$BU/oturum/angora-kurtarmaya-gec@.service" "$R/etc/systemd/system/angora-kurtarmaya-gec@.service"
# Kablosuz güncelleme (OTA, docs/mobil.md §12): güven anahtarları (yalnız açık), birimler, polkit kuralı, ayar
bash "$BU/ota/istemci-kur.sh" "$R" "$DEPO"
# Yetkiler: Wi-Fi/Bluetooth/güç parolasız (polkitd rootfs.sh paket listesinde)
install -Dm644 "$BU/oturum/50-angora-mobil.rules" "$R/etc/polkit-1/rules.d/50-angora-mobil.rules"
mkdir -p "$R/etc/angora"
# USB kipi: Yalnızca şarj / Tanılama portu (USB ağı, ssh angora@10.15.19.82). Kabuktaki "USB bağlandı" kartı,
# Ayarlar > Hakkında ve Kurtarma değiştirir (usb-modu, docs/mobil.md "USB ve şarj"). Geliştirme görüntüleri
# tanılama açık gelir (tek bağlantımız); son kullanıcı görüntüsü: USB_MODU=sarj ./derle.sh …
install -Dm755 "$BU/oturum/usb-modu" "$R/usr/lib/angora/usb-modu"
install -Dm644 "$BU/oturum/angora-usb-modu.service" "$R/etc/systemd/system/angora-usb-modu.service"
echo "${USB_MODU:-tani}" > "$R/etc/angora/usb-modu"
echo '%sudo ALL=(root) NOPASSWD: /usr/lib/angora/usb-modu sarj, /usr/lib/angora/usb-modu tani' > "$R/etc/sudoers.d/angora-usb-modu"
chmod 440 "$R/etc/sudoers.d/angora-usb-modu"
ic systemctl enable angora-usb-modu.service
# EKRAN_OLCEK=auto: buraya yer tutucu 2 yazılır; mobil-oturum açılışta panel boyundan hesaplayıp oturuma özel kopyada değiştirir
cat > "$R/etc/angora/phoc.ini" <<EOF
# AngoraOS Mobile ekran ayarı ($AYGIT_AD). Kaynak: distro/mobil/aygit/$AYGIT/aygit.conf
[core]
xwayland=false

[output:${EKRAN_CIKIS:-HWCOMPOSER-1}]
scale = $( [ "${EKRAN_OLCEK:-auto}" = auto ] && echo 2 || echo "$EKRAN_OLCEK" )
rotate = ${EKRAN_DONME:-normal}
EOF
# Aygıt profili (çalışırken): kabuk (desktop/angora/aygit.py) ve kök betikleri (/usr/lib/angora/aygit-yol) donanım
# yollarını buradan alır; boş değer = sysfs'ten algıla. Yeni aygıt: docs/mobil-port.md.
cat > "$R/etc/angora/aygit" <<EOF
# AngoraOS Mobile aygıt profili — distro/mobil/aygit/$AYGIT/aygit.conf'tan üretildi. Boş değer: çalışırken algılanır.
AYGIT_KOD=$AYGIT_KOD
AYGIT_AD="$AYGIT_AD"
AYGIT_TUR=${AYGIT_TUR:-tablet}
EKRAN_CIKIS=${EKRAN_CIKIS:-HWCOMPOSER-1}
EKRAN_OLCEK=${EKRAN_OLCEK:-auto}
EKRAN_DONME=${EKRAN_DONME:-normal}
ARKA_ISIK=${ARKA_ISIK:-}
TITRESIM=${TITRESIM:-}
PIL=${PIL:-}
KAMERA_DIK_DONUS=${KAMERA_DIK_DONUS:-}
KAMERA_ARKA=${KAMERA_ARKA:-}
KAMERA_ON=${KAMERA_ON:-}
EOF
# Ekran ışığı ve titreşim: açılışta son parlaklık, kapanışta kayıt, kabuk için video grubu izni (her aygıtta)
install -Dm755 "$BU/oturum/aygit-yol" "$R/usr/lib/angora/aygit-yol"
install -Dm755 "$BU/oturum/arka-isik" "$R/usr/lib/angora/arka-isik"
install -Dm644 "$BU/oturum/angora-arkaisik.service" "$R/etc/systemd/system/angora-arkaisik.service"
ic systemctl enable angora-arkaisik.service
# Güç düğmesi: kısa basışı kabuk işler (ekranı kapat/kilitle); logind sistemi kapatmasın
install -Dm644 "$BU/oturum/90-angora-guc-dugmesi.conf" "$R/etc/systemd/logind.conf.d/90-angora-guc-dugmesi.conf"
# Açılış ekranı: Droidian/Debian logosu yerine AngoraOS (bozulma efektli logo), ekran yönüne göre döndürülmüş
P=/usr/share/plymouth/themes/angora-mobil
rm -rf "$R$P"; mkdir -p "$R$P"
install -m644 "$DEPO/distro/plymouth/angora-mobil/"*.png "$DEPO/distro/plymouth/angora-mobil/angora-mobil.plymouth" "$R$P/"
sed "s/^global.donme = 0;/global.donme = ${EKRAN_DONME/normal/0};/" "$DEPO/distro/plymouth/angora-mobil/angora-mobil.script" > "$R$P/angora-mobil.script"
printf '[Daemon]\nTheme=angora-mobil\nShowDelay=0\n' > "$R/etc/plymouth/plymouthd.conf"
ic update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth "$P/angora-mobil.plymouth" 200 >/dev/null
ic update-alternatives --set default.plymouth "$P/angora-mobil.plymouth"
ic systemctl enable angora-mobil.service angora-acilis-tamam.service
ic systemctl set-default graphical.target
# Ekran klavyesi yazı alanına dokununca kendiliğinden açılsın; kabuk kendi temasını kullanır
mkdir -p "$R/etc/dconf/profile" "$R/etc/dconf/db/local.d"
printf 'user-db:user\nsystem-db:local\n' > "$R/etc/dconf/profile/user"
cat > "$R/etc/dconf/db/local.d/00-angora-mobil" <<'EOF'
[org/gnome/desktop/a11y/applications]
screen-keyboard-enabled=true

[org/gnome/desktop/input-sources]
sources=[('xkb', 'tr')]

[org/gnome/desktop/interface]
color-scheme='prefer-dark'

# phoc: uygulama pencereleri ekranı kaplasın (telefon/tablet), ekrandan büyük pencereler sığdırılsın
[sm/puri/phoc]
auto-maximize=true
scale-to-fit=true
EOF
ic dconf update 2>/dev/null || log "UYARI: dconf update çalışmadı"

# ── Aygıt katmanı ────────────────────────────────────────────────
if [ -d "$BU/aygit/$AYGIT/kok" ]; then
  cp -a "$BU/aygit/$AYGIT/kok/." "$R/"
  for s in "$BU/aygit/$AYGIT/kok/etc/systemd/system/"*.service; do
    [ -e "$s" ] && ic systemctl enable "$(basename "$s")"
  done
fi
# Aygıta özgü oturum ortamı (isteğe bağlı): mobil-ici kabuktan önce okur (ör. başka GPU için Qt ayarları)
[ -f "$BU/aygit/$AYGIT/ortam" ] && install -Dm644 "$BU/aygit/$AYGIT/ortam" "$R/etc/angora/aygit-ortam"

# ── Sürüm bilgisi ────────────────────────────────────────────────
SURUM=0; MARK=0
[ -f "$DEPO/distro/SURUM" ] && . "$DEPO/distro/SURUM"      # SURUM=0.7 MARK=7 TARIH=…
# Kimlik: "Droidian" yerine AngoraOS. Droidian araçları için ID_LIKE'ta droidian kalır.
rm -f "$R/etc/os-release"
cat > "$R/etc/os-release" <<EOF
NAME="Angora GNU/Linux"
PRETTY_NAME="AngoraOS Mobile $SURUM"
VERSION="$SURUM (Mark$MARK)"
VERSION_ID="$SURUM"
VERSION_CODENAME=mark$MARK
ID=angora
ID_LIKE="droidian debian"
VARIANT="Mobile"
VARIANT_ID=mobile
HOME_URL="https://angora.org.tr"
SUPPORT_URL="https://angora.org.tr"
BUG_REPORT_URL="https://angora.org.tr"
LOGO=angoraos
ANSI_COLOR="1;37"
DEBIAN_CODENAME=trixie
EOF
# Droidian'ın droidian-release paketi bunları /usr/share/droidian-release/'e mutlak bağ yapıyor: dışarıdan yazılınca
# bağ derleme makinesindeki yola çözülür ("No such file or directory"). Önce bağ silinir, düz dosya yazılır.
rm -f "$R/etc/issue" "$R/etc/issue.net"
printf 'AngoraOS Mobile %s \\n \\l\n\n' "$SURUM" > "$R/etc/issue"
printf 'AngoraOS Mobile %s\n' "$SURUM" > "$R/etc/issue.net"
cat > "$R/etc/angora-mobil" <<EOF
AYGIT=$AYGIT_KOD
PROFIL=$AYGIT
AYGIT_AD="$AYGIT_AD"
API=$API
ANGORA_SURUM=$SURUM
DERLEME=$(date -u +%Y-%m-%dT%H:%MZ)
EOF

# ── Depolar ──
# Droidian'ın droidian-snapshot.sources kaydı ("droidian+http://") bu apt sürümünde ayrıştırılamıyor
# ("Hatalı girdi satır 1 … (URI)") ve apt tamamen çalışmıyordu. Derlemedeki sabit anlık görüntü düz http ile yazılır.
: > "$R/etc/apt/sources.list"
rm -f "$R/etc/apt/sources.list.d/droidian-snapshot.sources" "$R/etc/apt/apt.conf.d/90-droidian-snapshot"
echo "deb [signed-by=/etc/apt/trusted.gpg.d/droidian.gpg] ${DEPO_URL:?rootfs.sh DEPO_URL vermeli} rolling main contrib non-free" > "$R/etc/apt/sources.list.d/angora-droidian.list"
# Aygıtın uyarlama deposu (aygit.conf AYGIT_DEPO): aygıt da güncellemelerini oradan alsın
if [ -n "${AYGIT_DEPO:-}" ]; then
  if [ -n "${AYGIT_ANAHTAR:-}" ] && [ -f "$AYGIT_ANAHTAR" ]; then
    install -Dm644 "$AYGIT_ANAHTAR" "$R/etc/apt/trusted.gpg.d/angora-aygit-$AYGIT_KOD.gpg"
    echo "$AYGIT_DEPO" | sed "s|^deb |deb [signed-by=/etc/apt/trusted.gpg.d/angora-aygit-$AYGIT_KOD.gpg] |" \
      > "$R/etc/apt/sources.list.d/angora-aygit.list"
  else
    echo "$AYGIT_DEPO" > "$R/etc/apt/sources.list.d/angora-aygit.list"
  fi
fi
ic apt-get clean
rm -rf "$R/var/lib/apt/lists/"*
log "tamam"
