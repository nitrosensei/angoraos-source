#!/usr/bin/env bash
# AngoraOS — QEMU test betiği (macOS + Linux uyumlu).
# Kullanım: bash run-qemu.sh [desktop|server] [bios|efi]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build-output}"
KERNEL_BUILD="${BUILD_DIR}/kernel-build"
IMAGE_DIR="${BUILD_DIR}/images"

PROFILE="${1:-desktop}"
BOOT_MODE="${2:-bios}"
MEMORY="${MEMORY:-2048}"
CPUS="${CPUS:-2}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Platform tespiti ──────────────────────────────────────────
OS="$(uname -s)"

# QEMU binary'sini bul
QEMU_BIN=""
if command -v qemu-system-x86_64 &>/dev/null; then
  QEMU_BIN="qemu-system-x86_64"
elif [ -f /opt/homebrew/bin/qemu-system-x86_64 ]; then
  QEMU_BIN="/opt/homebrew/bin/qemu-system-x86_64"
elif [ -f /usr/local/bin/qemu-system-x86_64 ]; then
  QEMU_BIN="/usr/local/bin/qemu-system-x86_64"
fi

[ -n "$QEMU_BIN" ] || fail "QEMU kurulu değil. macOS: brew install qemu | Linux: apt install qemu-system-x86"

# ── Kontroller ────────────────────────────────────────────────
KERNEL_IMAGE="${KERNEL_BUILD}/arch/x86/boot/bzImage"
if [ ! -f "${KERNEL_IMAGE}" ]; then
  warn "Kernel imajı bulunamadı: ${KERNEL_IMAGE}"
  warn "Sadece initramfs ile başlatılacak."
fi

# ── İmaj seçimi ──────────────────────────────────────────────
DISK_IMG="${IMAGE_DIR}/angoraos-${PROFILE}-0.1.img"
INITRD="${IMAGE_DIR}/initramfs-${PROFILE}-0.1.cpio.gz"

QEMU_ARGS=(
  -m "${MEMORY}"
  -smp "${CPUS}"
  -append "console=ttyS0 root=/dev/sda1 rw rootwait panic=1"
  -nographic
  -serial mon:stdio
)

# Kernel varsa ekle
if [ -f "${KERNEL_IMAGE}" ]; then
  QEMU_ARGS+=(-kernel "${KERNEL_IMAGE}")
fi

# Boot modu
case "$BOOT_MODE" in
  bios)
    info "BIOS modunda başlatılıyor..."
    ;;
  efi)
    # macOS'te OVMF firmware'ı Homebrew ile kurulur
    OVMF_PATHS=(
      "/opt/homebrew/share/qemu/edk2-x86_64-code.fd"
      "/usr/local/share/qemu/edk2-x86_64-code.fd"
      "/opt/homebrew/share/edk2-ovmf/x64/OVMF_CODE.fd"
      "/usr/share/OVMF/OVMF_CODE.fd"
    )
    OVMF_FW=""
    for p in "${OVMF_PATHS[@]}"; do
      if [ -f "$p" ]; then OVMF_FW="$p"; break; fi
    done
    
    if [ -n "$OVMF_FW" ]; then
      QEMU_ARGS+=(-drive "if=pflash,format=raw,readonly=on,file=${OVMF_FW}")
      info "EFI modunda başlatılıyor (OVMF)..."
    else
      warn "OVMF firmware bulunamadı, BIOS moduna geçiliyor."
    fi
    ;;
  *)
    fail "Geçersiz boot modu: $BOOT_MODE (bios veya efi olmalı)"
    ;;
esac

# Disk imajı varsa ekle
if [ -f "${DISK_IMG}" ]; then
  QEMU_ARGS+=(-drive "file=${DISK_IMG},format=raw,if=ide")
  info "Disk imajı: ${DISK_IMG}"
else
  warn "Disk imajı bulunamadı."
fi

# Initramfs varsa ekle
if [ -f "${INITRD}" ]; then
  QEMU_ARGS+=(-initrd "${INITRD}")
  info "Initramfs: ${INITRD}"
fi

echo ""
echo "=========================================="
echo "  AngoraOS QEMU Test"
echo "  Profil: ${PROFILE}"
echo "  Mod: ${BOOT_MODE}"
echo "  RAM: ${MEMORY}MB"
echo "  CPU: ${CPUS}"
echo "=========================================="
echo ""
echo "  macOS:    Ctrl+A sonra X"
echo "  Linux:    Ctrl+A sonra X"
echo ""

# QEMU başlat
"$QEMU_BIN" "${QEMU_ARGS[@]}"
