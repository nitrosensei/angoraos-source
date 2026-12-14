#!/usr/bin/env bash
# AngoraOS Desktop — kök dosya sistemi oluşturma betiği.
#
# Faz 1 kapsamı: debootstrap ile Debian stable temel kök dosya sistemi,
# branding uygulaması ve minimal test imajı oluşturma.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DESKTOP_DIR="${REPO_ROOT}/desktop"

ANGORA_CODENAME="zemin"
ANGORA_VERSION="0.1"
TARGET_DIR="${REPO_ROOT}/build-output/rootfs"
BRANDING_DIR="${DESKTOP_DIR}/branding"
KERNEL_DIR="${DESKTOP_DIR}/kernel"

# ── Renk kodları ──────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Ön kontrol ────────────────────────────────────────────────
preflight() {
  local deps=(debootstrap tar rsync)
  for cmd in "${deps[@]}"; do
    command -v "$cmd" >/dev/null 2>&1 || fail "Gerekli araç bulunamadı: $cmd — scripts/setup-toolchain.sh ile kurun"
  done
}

# ── Kök dosya sistemi oluşturma ──────────────────────────────
build_rootfs() {
  if [ -d "${TARGET_DIR}" ]; then
    warn "Hedef dizin zaten var: ${TARGET_DIR}"
    read -rp "Üzerine yazmak ister misiniz? [e/H] " confirm
    if [[ ! "$confirm" =~ ^[eE]$ ]]; then
      info "İptal edildi."
      exit 0
    fi
    sudo rm -rf "${TARGET_DIR}"
  fi

  info "Debian stable kök dosya sistemi oluşturuluyor..."
  sudo debootstrap stable "${TARGET_DIR}" http://deb.debian.org/debian/ \
    --variant=minbase \
    --include=apt,systemd,systemd-sysv,dbus,iproute2,iputils-ping,locales,tzdata

  info "Kök dosya sistemi oluşturuldu: ${TARGET_DIR}"
}

# ── Branding uygulama ────────────────────────────────────────
apply_branding() {
  info "AngoraOS branding uygulanıyor..."

  # os-release
  sudo cp "${BRANDING_DIR}/os-release.template" "${TARGET_DIR}/etc/os-release"

  # issue
  sudo cp "${BRANDING_DIR}/issue.template" "${TARGET_DIR}/etc/issue"

  # locale ayarı
  sudo chroot "${TARGET_DIR}" /bin/bash -c "echo 'en_US.UTF-8 UTF-8' > /etc/locale.gen && locale-gen" || true

  info "Branding uygulandı."
}

# ── Temel yapılandırma ────────────────────────────────────────
configure_rootfs() {
  info "Temel yapılandırma uygulanıyor..."

  # hostname
  echo "angoraos" | sudo tee "${TARGET_DIR}/etc/hostname" > /dev/null

  # hosts
  sudo tee "${TARGET_DIR}/etc/hosts" > /dev/null <<'EOF'
127.0.0.1   localhost
127.0.1.1   angoraos
::1         localhost ip6-localhost ip6-loopback
EOF

  # time zone
  sudo chroot "${TARGET_DIR}" /bin/bash -c "ln -sf /usr/share/zoneinfo/Europe/Istanbul /etc/localtime" || true

  # apt kaynakları (Debian stable)
  sudo tee "${TARGET_DIR}/etc/apt/sources.list" > /dev/null <<'EOF'
deb http://deb.debian.org/debian stable main contrib non-free non-free-firmware
deb http://deb.debian.org/debian stable-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security stable-security main contrib non-free non-free-firmware
EOF

  # DNS
  echo "nameserver 1.1.1.1" | sudo tee "${TARGET_DIR}/etc/resolv.conf" > /dev/null

  info "Temel yapılandırma tamamlandı."
}

# ── Özet ──────────────────────────────────────────────────────
summary() {
  local size
  size=$(du -sh "${TARGET_DIR}" 2>/dev/null | cut -f1)
  echo ""
  echo "=========================================="
  echo "  AngoraOS Desktop — Kök Dosya Sistemi"
  echo "  Sürüm: ${ANGORA_VERSION} (${ANGORA_CODENAME})"
  echo "  Konum: ${TARGET_DIR}"
  echo "  Boyut: ${size}"
  echo "=========================================="
  echo ""
  echo "Sonraki adımlar:"
  echo "  1. Kernel derlemesi için: cd ${KERNEL_DIR}/config"
  echo "  2. Sanal makinede test:   qemu-system-x86_64 -kernel <bzImage> -initrd <initrd> -append 'root=/dev/sda1'"
}

# ── Ana akış ──────────────────────────────────────────────────
main() {
  echo ""
  echo "=========================================="
  echo "  AngoraOS Desktop Build"
  echo "  Sürüm: ${ANGORA_VERSION}"
  echo "=========================================="
  echo ""

  preflight
  build_rootfs
  apply_branding
  configure_rootfs
  summary
}

main "$@"
