#!/usr/bin/env bash
# AngoraOS — Boot imajı oluşturma betiği.
# Kök dosya sistemini ve initramfs'i bir disk imajına paketler.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build-output}"
ROOTFS_DIR="${BUILD_DIR}/rootfs"
ROOTFS_SERVER_DIR="${BUILD_DIR}/rootfs-server"
KERNEL_BUILD="${BUILD_DIR}/kernel-build"
IMAGE_DIR="${BUILD_DIR}/images"

ANGORA_VERSION="${ANGORA_VERSION:-0.1}"
DISK_SIZE_MB="${DISK_SIZE_MB:-4096}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Kontroller ────────────────────────────────────────────────
KERNEL_IMAGE="${KERNEL_BUILD}/arch/x86/boot/bzImage"
[ -f "${KERNEL_IMAGE}" ] || fail "Kernel imajı bulunamadı: ${KERNEL_IMAGE}"

command -v qemu-img >/dev/null 2>&1 || fail "qemu-img kurulu değil"
command -v mkfs.ext4 >/dev/null 2>&1 || fail "mkfs.ext4 kurulu değil"

mkdir -p "${IMAGE_DIR}"

# ── Disk imajı oluştur ───────────────────────────────────────
create_image() {
  local src_rootfs="$1"
  local profile="$2"
  local img_name="angoraos-${profile}-${ANGORA_VERSION}.img"
  local img_path="${IMAGE_DIR}/${img_name}"
  local mount_point="/tmp/angoraos-build-${profile}"

  if [ -f "${img_path}" ]; then
    info "İmaj zaten var, atlanıyor: ${img_path}"
    return 0
  fi

  info "Disk imajı oluşturuluyor: ${img_name} (${DISK_SIZE_MB}MB)"

  # Boş disk imajı oluştur
  qemu-img create -f raw "${img_path}" "${DISK_SIZE_MB}M"

  # Partition tablosu oluştur
  parted -s "${img_path}" mklabel msdos
  parted -s "${img_path}" mkpart primary ext4 1MiB 100%

  # Loop device bağla
  local loop_dev
  loop_dev=$(sudo losetup --find --show --partscan "${img_path}")

  # EXT4 formatla
  sudo mkfs.ext4 -F -L "ANGORAOS" "${loop_dev}p1"

  # Bağla
  sudo mkdir -p "${mount_point}"
  sudo mount "${loop_dev}p1" "${mount_point}"

  # Kök dosya sistemini kopyala
  info "Kök dosya sistemi kopyalanıyor..."
  sudo rsync -a "${src_rootfs}/" "${mount_point}/"

  # Kernel ve initrd'yi boot dizinine kopyala
  sudo mkdir -p "${mount_point}/boot"
  sudo cp "${KERNEL_IMAGE}" "${mount_point}/boot/vmlinuz-angoraos"
  if [ -f "${KERNEL_BUILD}/arch/x86/boot/initrd" ]; then
    sudo cp "${KERNEL_BUILD}/arch/x86/boot/initrd" "${mount_point}/boot/initrd-angoraos"
  fi

  # GRUB kur (opsiyonel — eğer GRUB kurulu ise)
  if command -v grub-install >/dev/null 2>&1; then
    info "GRUB kuruluyor..."
    sudo grub-install --target=i386-pc --boot-directory="${mount_point}/boot" "${loop_dev}" || warn "GRUB kurulumu atlandı"
  fi

  # fstab güncelle (LABEL ile)
  sudo tee "${mount_point}/etc/fstab" > /dev/null <<'FSTAB'
# <file system>  <mount point>  <type>  <options>       <dump>  <pass>
LABEL=ANGORAOS  /              ext4    defaults,noatime 0       1
proc            /proc          proc    defaults         0       0
sysfs           /sys           sysfs  defaults         0       0
tmpfs           /tmp           tmpfs  defaults,noatime 0       0
FSTAB

  # Temizle
  sudo umount "${mount_point}"
  sudo losetup -d "${loop_dev}"
  sudo rmdir "${mount_point}" 2>/dev/null || true

  info "İmaj hazır: ${img_path}"
  ls -lh "${img_path}"
}

# ── Initramfs oluştur ─────────────────────────────────────────
create_initramfs() {
  local src_rootfs="$1"
  local profile="$2"
  local initrd_name="initramfs-${profile}-${ANGORA_VERSION}.cpio.gz"
  local initrd_path="${IMAGE_DIR}/${initrd_name}"

  if [ -f "${initrd_path}" ]; then
    info "Initramfs zaten var, atlanıyor: ${initrd_path}"
    return 0
  fi

  info "Initramfs oluşturuluyor: ${initrd_name}"

  local initrd_dir
  initrd_dir=$(mktemp -d)

  # Temel dizin yapısı
  mkdir -p "${initrd_dir}"/{bin,sbin,etc,proc,sys,dev,tmp,usr/bin,usr/sbin,usr/lib}

  # BusyBox varsa kopyala, yoksa minimal init oluştur
  if [ -f "${src_rootfs}/bin/busybox" ]; then
    sudo cp "${src_rootfs}/bin/busybox" "${initrd_dir}/bin/busybox"
    sudo chroot "${initrd_dir}" /bin/busybox --list | while read cmd; do
      sudo ln -sf /bin/busybox "${initrd_dir}/bin/${cmd}" 2>/dev/null || true
    done
  fi

  # Minimal init script
  cat > "${initrd_dir}/init" <<'INIT'
#!/bin/sh
# AngoraOS minimal init

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /tmp

echo ""
echo "  =========================================="
echo "    AngoraOS 0.1 (Zemin)"
echo "    Linux için hazırlanmış hafif işletim sistemi"
echo "  =========================================="
echo ""

# Root disk'ı bul ve bağla
ROOT_DEV=""
for dev in /dev/sda1 /dev/sdb1 /dev/nvme0n1p1; do
  if [ -b "$dev" ]; then
    ROOT_DEV="$dev"
    break
  fi
done

if [ -z "$ROOT_DEV" ]; then
  echo "[!] Root disk bulunamadı, init shell açılıyor..."
  exec /bin/sh
fi

echo "[+] Root disk: ${ROOT_DEV}"
mount -t ext4 "${ROOT_DEV}" /mnt 2>/dev/null || true

if [ -d /mnt/bin ]; then
  echo "[+] Kök dosya sistemi bağlandı, pivot_root ile geçiş yapılıyor..."
  pivot_root /mnt /mnt/old_root 2>/dev/null || true
  exec /bin/sh
else
  echo "[!] Kök dosya sistemi bağlanamadı, init shell açılıyor..."
  exec /bin/sh
fi
INIT
  chmod +x "${initrd_dir}/init"

  # CPIO arşivi oluştur
  cd "${initrd_dir}"
  find . -print0 | sudo cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "${initrd_path}"
  cd "${REPO_ROOT}"

  rm -rf "${initrd_dir}"

  info "Initramfs hazır: ${initrd_path}"
  ls -lh "${initrd_path}"
}

# ── Ana akış ──────────────────────────────────────────────────
main() {
  echo ""
  echo "=========================================="
  echo "  AngoraOS Boot İmajı Oluşturma"
  echo "  Sürüm: ${ANGORA_VERSION}"
  echo "=========================================="
  echo ""

  # Desktop
  if [ -d "${ROOTFS_DIR}" ]; then
    info "Desktop imajı oluşturuluyor..."
    create_initramfs "${ROOTFS_DIR}" "desktop"
    create_image "${ROOTFS_DIR}" "desktop"
  else
    warn "Desktop rootfs bulunamadı: ${ROOTFS_DIR}"
  fi

  # Server
  if [ -d "${ROOTFS_SERVER_DIR}" ]; then
    info "Server imajı oluşturuluyor..."
    create_initramfs "${ROOTFS_SERVER_DIR}" "server"
    create_image "${ROOTFS_SERVER_DIR}" "server"
  else
    warn "Server rootfs bulunamadı: ${ROOTFS_SERVER_DIR}"
  fi

  echo ""
  info "Tüm imajlar hazır: ${IMAGE_DIR}"
  ls -lh "${IMAGE_DIR}/"
}

main "$@"
