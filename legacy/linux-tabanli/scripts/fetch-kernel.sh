#!/usr/bin/env bash
# AngoraOS — Linux kernel kaynağı çekme betiği.
# Kararlı bir Linux sürümünü shallow clone ile çeker.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build-output}"
KERNEL_SRC="${BUILD_DIR}/linux-source"

# ── Versiyon seçimi ──────────────────────────────────────────
# Kararlılık önceliği: uzun vadeli destek (LTS) sürümü
KERNEL_VERSION="${KERNEL_VERSION:-6.12}"
KERNEL_MAJOR="${KERNEL_VERSION%%.*}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Kontroller ────────────────────────────────────────────────
command -v git >/dev/null 2>&1 || fail "Git kurulu değil"

mkdir -p "${BUILD_DIR}"

if [ -d "${KERNEL_SRC}/.git" ]; then
  info "Kernel kaynağı zaten mevcut: ${KERNEL_SRC}"
  cd "${KERNEL_SRC}"
  info "Mevcut dal: $(git branch --show-current 2>/dev/null || echo 'bilinmiyor')"
  info "Son commit: $(git log --oneline -1)"
  exit 0
fi

# ── Kernel çek ────────────────────────────────────────────────
info "Linux ${KERNEL_VERSION}.x kernel kaynağı çekiliyor..."
info "Hedef: ${KERNEL_SRC}"
info "Bu işlem birkaç dakika sürebilir..."

cd "${BUILD_DIR}"
git clone --depth 1 --branch "v${KERNEL_VERSION}" \
  https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git \
  linux-source

info "Kernel kaynağı hazır: ${KERNEL_SRC}"
cd "${KERNEL_SRC}"
info "Dal: $(git branch --show-current)"
info "Son commit: $(git log --oneline -1)"
