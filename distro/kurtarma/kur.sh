#!/usr/bin/env bash
# İnternetten kurtarma bileşenlerini kök dosya sistemine kurar (distro/sistem/kur-sistem.sh çağırır).
# Kullanım: kur.sh <rootfs>     Tekrar tekrar çalıştırılabilir.
set -euo pipefail
R="$1"
D="$(cd "$(dirname "$0")" && pwd)"
K="$R/usr/share/angora/kurtarma"

install -Dm755 "$D/angora-kurtarma-hazirla" "$R/usr/lib/angora/angora-kurtarma-hazirla"
# Anlık görüntüler: her paket kurulumu/güncellemesinden önce (Kurtarma → "Önceki bir ana dön")
install -Dm755 "$D/angora-anlik" "$R/usr/lib/angora/angora-anlik"
mkdir -p "$R/etc/apt/apt.conf.d"
echo 'DPkg::Pre-Invoke { "/usr/lib/angora/angora-anlik || true"; };' > "$R/etc/apt/apt.conf.d/80angora-anlik"
rm -rf "$K/initramfs"
install -Dm644 "$D/initramfs/initramfs.conf" "$K/initramfs/initramfs.conf"
install -Dm755 "$D/initramfs/hooks/angora-kurtarma" "$K/initramfs/hooks/angora-kurtarma"
install -Dm755 "$D/initramfs/hooks/zz-angora-kurtarma-ince" "$K/initramfs/hooks/zz-angora-kurtarma-ince"
install -Dm755 "$D/initramfs/scripts/init-premount/angora-kurtarma" "$K/initramfs/scripts/init-premount/angora-kurtarma"
install -Dm644 "$D/kurtarma-genel.pem" "$K/kurtarma-genel.pem"
# İnternet Kurtarma açılış ekranı (dönen küre); kurtarma ortamına angora-kurtarma kancası koyar
rm -rf "$R/usr/share/plymouth/themes/angora-kurtarma"
mkdir -p "$R/usr/share/plymouth/themes/angora-kurtarma"
cp "$D"/../plymouth/angora-kurtarma/* "$R/usr/share/plymouth/themes/angora-kurtarma/"
install -Dm755 "$D/angora-diger-linux" "$R/usr/lib/angora/angora-diger-linux"
install -Dm755 "$D/42_angora_kurtarma" "$R/etc/grub.d/42_angora_kurtarma"
mkdir -p "$R/etc/default/grub.d"
echo "GRUB_DISABLE_MEMTEST=true   # AngoraOS: bellek testi 42_angora_kurtarma ile (Türkçe, tek girdi)" > "$R/etc/default/grub.d/angora-bellek-testi.cfg"
install -Dm755 "$D/zz-angora-kurtarma" "$R/etc/kernel/postinst.d/zz-angora-kurtarma"
install -Dm644 "$D/angora-acilis-tamam.service" "$R/usr/lib/systemd/system/angora-acilis-tamam.service"
mkdir -p "$R/etc/systemd/system/graphical.target.wants"
ln -sf /usr/lib/systemd/system/angora-acilis-tamam.service "$R/etc/systemd/system/graphical.target.wants/angora-acilis-tamam.service"
# Kurulu sistemde güncellemeyle gelince: kurtarma ortamı yoksa hazırlanır ve açılış menüsüne eklenir
if [ "$R" = "/" ] && [ ! -d /run/live ] && [ ! -f /boot/kurtarma/initrd.img ]; then
  if /usr/lib/angora/angora-kurtarma-hazirla && [ -f /boot/kurtarma/initrd.img ]; then
    command -v update-grub >/dev/null && update-grub >/dev/null 2>&1 || true
  fi
fi
echo "AngoraOS internetten kurtarma bileşenleri kuruldu."
