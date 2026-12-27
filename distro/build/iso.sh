#!/usr/bin/env bash
# rootfs'i AngoraOS'a dönüştürür ve canlı ISO üretir.
# Kullanım (derleme makinesi, root): iso.sh <rootfs> <çıktı.iso> [cekirdek_deb_dizini]
#   cekirdek_deb_dizini verilirse Angora çekirdeği kurulur; yoksa geçici olarak Debian kerneli.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
R="$1"; ISO="$2"; KDEB="${3:-}"
WP="${WP:-/mnt/e/AngoraOS/wallpapers}"
WORK="$(dirname "$ISO")/iso-work"
export LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive

mnt() { for d in proc sys dev dev/pts run; do mountpoint -q "$R/$d" || mount --rbind "/$d" "$R/$d"; done; }
umnt() { for d in run dev/pts dev sys proc; do umount -Rlf "$R/$d" 2>/dev/null || true; done; }
trap umnt EXIT
ch() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }
mnt
ch apt-get update -qq

# ── Marka ────────────────────────────────────────────────────────
install -m644 "$REPO/distro/branding/os-release" "$R/usr/lib/os-release"
ln -sf ../usr/lib/os-release "$R/etc/os-release"
install -m644 "$REPO/distro/branding/lsb-release" "$R/etc/lsb-release"
install -m644 "$REPO/distro/branding/issue" "$R/etc/issue"
echo "AngoraOS 0.2" > "$R/etc/issue.net"
echo "0.2" > "$R/etc/angora_version"
printf '\nAngoraOS 0.2 (Mark1) — Angora GNU/Linux\nAçık kaynak ve ücretsiz. https://angora.org.tr\n\n' > "$R/etc/motd"
rm -f "$R/etc/update-motd.d/10-uname"
ch apt-get install -y -qq --no-install-recommends libpam-systemd polkitd >/dev/null
echo angora > "$R/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 angora\n' > "$R/etc/hosts"
rm -f "$R/etc/resolv.conf"; printf 'nameserver 1.1.1.1\nnameserver 9.9.9.9\n' > "$R/etc/resolv.conf"

# ── Yerel ayarlar: Türkçe, TR klavye, İstanbul ───────────────────
sed -i 's/^# *tr_TR.UTF-8/tr_TR.UTF-8/; s/^# *en_US.UTF-8/en_US.UTF-8/' "$R/etc/locale.gen"
ch locale-gen >/dev/null
echo 'LANG=tr_TR.UTF-8' > "$R/etc/default/locale"
printf 'XKBMODEL="pc105"\nXKBLAYOUT="tr"\nXKBVARIANT=""\nXKBOPTIONS=""\n' > "$R/etc/default/keyboard"
ln -sf /usr/share/zoneinfo/Europe/Istanbul "$R/etc/localtime"

# ── Kernel ───────────────────────────────────────────────────────
if [ -n "$KDEB" ]; then
  ch bash -c 'dpkg -l "linux-image-*" 2>/dev/null | awk "/^ii/ && !/angora/{print \$2}" | xargs -r apt-get purge -y -qq' >/dev/null || true
  cp "$KDEB"/linux-image-*angora-mark[0-9]*.deb "$R/tmp/"
  ch bash -c 'dpkg -i /tmp/linux-image-*.deb && rm /tmp/linux-image-*.deb'
  # Başlıklar: NVIDIA gibi DKMS sürücüleri Mark6'ya göre derlenebilsin (çekirdek güncellenince de)
  if ls "$KDEB"/linux-headers-*angora-mark[0-9]*.deb >/dev/null 2>&1; then
    cp "$KDEB"/linux-headers-*angora-mark[0-9]*.deb "$R/tmp/"
    ch bash -c 'dpkg -i /tmp/linux-headers-*.deb && rm /tmp/linux-headers-*.deb'
  fi
else
  ch apt-get install -y -qq --no-install-recommends linux-image-amd64 >/dev/null
fi

# ── NVIDIA sürücüsü (resmi depo, 620 açık çekirdek modülü; Turing / RTX 20 ve sonrası) ──
# Debian'ın 550 sürücüsü Mark6 (7.x) ile derlenmiyor; NVIDIA'nın debian13 deposundaki sürüm derleniyor.
# Anahtar parmak izi doğrulanır; uymazsa derleme durur. Eski (Turing öncesi) kartlar nouveau ile çalışır,
# hangisinin yükleneceğine açılışta angora-donanim karar verir.
NV_PARMAK=02182E60104FCDC26EAE1B8597A5D4CB8793F200
curl -fsSL -o "$R/tmp/cuda-keyring.deb" https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64/cuda-keyring_1.1-1_all.deb
ch dpkg -i /tmp/cuda-keyring.deb >/dev/null && rm -f "$R/tmp/cuda-keyring.deb"
gpg --show-keys --with-colons "$R/usr/share/keyrings/cuda-archive-keyring.gpg" | grep -q "$NV_PARMAK" || { echo "NVIDIA anahtarı doğrulanamadı"; exit 1; }
ch apt-get update -qq
ch apt-get install -y -qq nvidia-open >/dev/null
# Oyun paketi kuruluysa (rootfs.sh, i386 açık): Steam ve 32 bit oyunlar NVIDIA kartta 32 bit sürücü kitaplıkları ister
if ch dpkg --print-foreign-architectures | grep -qx i386; then
  ch apt-get install -y -qq nvidia-driver-libs:i386 nvidia-vulkan-icd:i386 >/dev/null || echo "UYARI: 32 bit NVIDIA kitaplıkları kurulamadı"
fi
ch dkms status | grep -q "nvidia.*angora-mark[0-9]*.*installed" || { echo "UYARI: NVIDIA modülü Angora çekirdeği için derlenemedi"; }

# ── Açılış ekranı (Plymouth) ─────────────────────────────────────
mkdir -p "$R/usr/share/plymouth/themes/angora"
cp "$REPO"/distro/plymouth/angora/* "$R/usr/share/plymouth/themes/angora/"
install -m755 "$REPO"/distro/plymouth/zz-angora-plymouth "$R/etc/initramfs-tools/hooks/zz-angora-plymouth"
ch plymouth-set-default-theme angora
printf 'FRAMEBUFFER=y\n' > "$R/etc/initramfs-tools/conf.d/splash"
printf 'virtio_gpu\nbochs\nsimpledrm\n' >> "$R/etc/initramfs-tools/modules"

# ── Masaüstü: Angora Kabuk (desktop/kur.sh) ──────────────────────
mkdir -p "$R/usr/share/angora/fonts" "$R/usr/share/backgrounds/angora"
cp "$REPO"/branding/logo/angoraos-logo-beyaz.svg "$R/usr/share/angora/logo-beyaz.svg"
cp "$REPO"/branding/logo/angoraos-logo-siyah.svg "$R/usr/share/angora/logo-siyah.svg"
# Simge yazı tipi: MDI 7.4 (Apache 2.0). Debian'daki 1.6 sürümü aynı adı taşıdığı için kurulmaz.
[ -s "$R/usr/share/angora/fonts/materialdesignicons-webfont.ttf" ] || curl -fsSL   -o "$R/usr/share/angora/fonts/materialdesignicons-webfont.ttf"   https://cdn.jsdelivr.net/npm/@mdi/font@7.4.47/fonts/materialdesignicons-webfont.ttf
for w in kapadokya bogaz tiftik gece acik; do
  cp "$WP/$w/angoraos-$w-2560x1440.jpg" "$R/usr/share/backgrounds/angora/$w.jpg"
done
ch apt-get purge -y -qq foot >/dev/null 2>&1 || true
rm -rf "$R/usr/share/angora/shell" "$R/usr/bin/angora-shell" "$R/usr/bin/angora-run" "$R/usr/share/applications/angora-run.desktop"
bash "$REPO/desktop/kur.sh" "$R"
# Canlı sistemde giriş ekranı yok (otomatik oturum); kurulu sistemde kurucu SDDM'i açar
ch systemctl disable sddm >/dev/null 2>&1 || true
rm -f "$R/etc/systemd/system/display-manager.service"

# ── Canlı kullanıcı + otomatik oturum ────────────────────────────
ch id angora >/dev/null 2>&1 || ch useradd -m -s /bin/bash -G sudo,video,audio,input,render -c "Angora" angora
echo 'angora:angora' | ch chpasswd
echo 'angora ALL=(ALL) NOPASSWD:ALL' > "$R/etc/sudoers.d/angora"; chmod 440 "$R/etc/sudoers.d/angora"
for d in Masaüstü Belgeler İndirilenler Resimler Müzik Videolar Genel Şablonlar; do mkdir -p "$R/home/angora/$d"; done
cp -r "$R/etc/skel/Şablonlar/." "$R/home/angora/Şablonlar/" 2>/dev/null || true
ln -sfn /usr/share/backgrounds/angora "$R/home/angora/Resimler/Duvar Kağıtları"
cp "$REPO/README.md" "$R/home/angora/Belgeler/AngoraOS-BENIOKU.md"
cp -rT "$R/etc/skel/.config" "$R/home/angora/.config"
cat > "$R/home/angora/.bash_profile" <<'EOF'
[ "$(tty)" = /dev/tty1 ] && [ -z "$WAYLAND_DISPLAY" ] && exec /usr/bin/angora-session
EOF
ch chown -R angora:angora /home/angora
mkdir -p "$R/etc/systemd/system/getty@tty1.service.d"
cat > "$R/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin angora --noclear --noissue --skip-login %I $TERM
EOF
ch systemctl enable NetworkManager >/dev/null 2>&1 || true
ch systemctl mask systemd-networkd-wait-online.service >/dev/null 2>&1 || true

# ── initramfs + ISO ──────────────────────────────────────────────
ch update-initramfs -u -k all >/dev/null
ch apt-get clean
umnt; trap - EXIT
rm -rf "$WORK"; mkdir -p "$WORK/live" "$WORK/boot/grub"
cp "$R"/boot/vmlinuz-* "$WORK/live/vmlinuz"
cp "$R"/boot/initrd.img-* "$WORK/live/initrd.img"
mksquashfs "$R" "$WORK/live/filesystem.squashfs" -comp zstd -Xcompression-level 6 -noappend -quiet -wildcards -e 'proc/*' 'sys/*' 'dev/*' 'run/*' 'tmp/*'
cat > "$WORK/boot/grub/grub.cfg" <<'EOF'
set timeout_style=hidden
set timeout=1
set default=0
insmod all_video
set gfxpayload=keep
menuentry "AngoraOS 0.2" {
  linux /live/vmlinuz boot=live components quiet splash loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 locales=tr_TR.UTF-8 keyboard-layouts=tr
  initrd /live/initrd.img
}
menuentry "AngoraOS 0.2 (ayrıntılı açılış)" {
  linux /live/vmlinuz boot=live components
  initrd /live/initrd.img
}
EOF
grub-mkrescue -o "$ISO" "$WORK" -- -volid ANGORAOS 2>/dev/null
echo "ISO hazır: $ISO ($(du -h "$ISO" | cut -f1)) kernel: $(ls "$R"/boot/vmlinuz-* | xargs -n1 basename)"
