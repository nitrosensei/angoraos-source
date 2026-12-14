#!/usr/bin/env bash
# AngoraOS — Ana build betiği.
# Tüm imajları (Desktop + Server) sırasıyla derler.
# Tek başına veya Docker içinde çalıştırılabilir.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# ── Değişkenler ──────────────────────────────────────────────
export ANGORA_VERSION="0.1"
export ANGORA_CODENAME="zemin"
export BUILD_DIR="${REPO_ROOT}/build-output"
export ROOTFS_DIR="${BUILD_DIR}/rootfs"
export ROOTFS_SERVER_DIR="${BUILD_DIR}/rootfs-server"
export KERNEL_SRC="${BUILD_DIR}/linux-source"
export KERNEL_BUILD="${BUILD_DIR}/kernel-build"
export IMAGE_DIR="${BUILD_DIR}/images"

# ── Renk kodları ──────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

step()   { echo -e "\n${BLUE}==== $1 ====${NC}\n"; }
info()   { echo -e "${GREEN}[+]${NC} $1"; }
warn()   { echo -e "${YELLOW}[!]${NC} $1"; }
fail()   { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Hazırlık ──────────────────────────────────────────────────
mkdir -p "${BUILD_DIR}" "${IMAGE_DIR}"

# ── Adım 1: Kök dosya sistemi (Desktop) ──────────────────────
step "Adım 1/6 — Desktop Kök Dosya Sistemi"
if [ -d "${ROOTFS_DIR}" ]; then
  info "Kök dosya sistemi zaten var, atlanıyor: ${ROOTFS_DIR}"
else
  bash "${REPO_ROOT}/scripts/build-rootfs.sh" desktop "${ROOTFS_DIR}"
fi

# ── Adım 2: Kök dosya sistemi (Server) ───────────────────────
step "Adım 2/6 — Server Kök Dosya Sistemi"
if [ -d "${ROOTFS_SERVER_DIR}" ]; then
  info "Server kök dosya sistemi zaten var, atlanıyor: ${ROOTFS_SERVER_DIR}"
else
  bash "${REPO_ROOT}/scripts/build-rootfs.sh" server "${ROOTFS_SERVER_DIR}"
fi

# ── Adım 3: Kernel kaynağı çek ───────────────────────────────
step "Adım 3/6 — Linux Kernel Kaynağı"
if [ -d "${KERNEL_SRC}/.git" ]; then
  info "Kernel kaynağı zaten var, atlanıyor: ${KERNEL_SRC}"
else
  bash "${REPO_ROOT}/scripts/fetch-kernel.sh"
fi

# ── Adım 4: Kernel derle ─────────────────────────────────────
step "Adım 4/6 — Kernel Derleme"
bash "${REPO_ROOT}/scripts/build-kernel.sh"

# ── Adım 5: Boot imajı oluştur ───────────────────────────────
step "Adım 5/6 — Boot İmajı Oluşturma"
bash "${REPO_ROOT}/scripts/create-boot-image.sh"

# ── Adım 6: Son ──────────────────────────────────────────────
step "Derleme Tamamlandı!"
echo ""
echo "  Desktop rootfs:  ${ROOTFS_DIR}"
echo "  Server rootfs:   ${ROOTFS_SERVER_DIR}"
echo "  Kernel:          ${KERNEL_BUILD}/arch/x86/boot/bzImage"
echo "  Disk imajları:   ${IMAGE_DIR}/"
echo ""
echo "  Test etmek için:"
echo "    bash scripts/run-qemu.sh desktop"
echo "    bash scripts/run-qemu.sh server"
echo ""
