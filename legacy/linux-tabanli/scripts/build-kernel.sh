#!/usr/bin/env bash
# AngoraOS — Kernel derleme betiği.
# AngoraOS'a özel defconfig ile Linux kernel'ini derler.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build-output}"
KERNEL_SRC="${BUILD_DIR}/linux-source"
KERNEL_BUILD="${BUILD_DIR}/kernel-build"

ANGORA_VERSION="${ANGORA_VERSION:-0.1}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Kontroller ────────────────────────────────────────────────
[ -d "${KERNEL_SRC}" ] || fail "Kernel kaynağı bulunamadı: ${KERNEL_SRC} — önce fetch-kernel.sh çalıştırın"

# Gerekli araçlar
for cmd in make gcc bc bison flex; do
  command -v "$cmd" >/dev/null 2>&1 || fail "Gerekli araç bulunamadı: $cmd"
done

# ── Derleme dizinini hazırla ─────────────────────────────────
mkdir -p "${KERNEL_BUILD}"

# ── Defconfig oluştur ─────────────────────────────────────────
info "AngoraOS defconfig oluşturuluyor..."

cd "${KERNEL_SRC}"

# Mevcut x86_64 defconfig'i temel al, AngoraOS özelleştirmelerini ekle
make ARCH=x86_64 O="${KERNEL_BUILD}" defconfig

# AngoraOS özelleştirmeleri: minimal ama çalışır bir sistem
cat >> "${KERNEL_BUILD}/.config" <<'ANGORA_CONFIG'

#
# AngoraOS specific settings
#

# LOCALVERSION
CONFIG_LOCALVERSION="-angoraos"
CONFIG_LOCALVERSION_AUTO=n

# Sistem desteği
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y
CONFIG_AUDIT=y
CONFIG_NO_HZ_FULL=y
CONFIG_HIGH_RES_TIMERS=y
CONFIG_PREEMPT=y
CONFIG_LOG_BUF_SHIFT=18

# Bellek yönetimi
CONFIG_64BIT=y
CONFIG_X86_64=y
CONFIG_SMP=y
CONFIG_NR_CPUS=256
CONFIG_HOTPLUG_CPU=y
CONFIG_NUMA=y
CONFIG_X86_CHECK_BIOS_CORRUPTION=y
CONFIG_X86_MCE=y

# Dosya sistemleri
CONFIG_EXT4_FS=y
CONFIG_EXT4_FS_POSIX_ACL=y
CONFIG_EXT4_FS_SECURITY=y
CONFIG_TMPFS=y
CONFIG_TMPFS_POSIX_ACL=y
CONFIG_TMPFS_XATTR=y
CONFIG_VFAT_FS=y
CONFIG_FAT_DEFAULT_UTF8=y
CONFIG_ISO9660_FS=y
CONFIG_UDF_FS=y
CONFIG_NFS_FS=y
CONFIG_NFS_V4=y
CONFIG_CIFS=y

# Ağ
CONFIG_NET=y
CONFIG_INET=y
CONFIG_IPV6=y
CONFIG_NETFILTER=y
CONFIG_PACKET=y
CONFIG_UNIX=y
CONFIG_TLS=m

# USB
CONFIG_USB_SUPPORT=y
CONFIG_USB=y
CONFIG_USB_XHCI_HCD=y
CONFIG_USB_EHCI_HCD=y
CONFIG_USB_STORAGE=y
CONFIG_USB_HID=y

# Disk kontrolcüleri
CONFIG_ATA=y
CONFIG_ATA_PIIX=y
CONFIG_SATA_AHCI=y
CONFIG_BLK_DEV_SD=y
CONFIG_BLK_DEV_SR=y

# VGA / framebuffer
CONFIG_VGA_CONSOLE=y
CONFIG_DUMMY_CONSOLE=y
CONFIG_FRAMEBUFFER_CONSOLE=y
CONFIG_FB=y
CONFIG_FB_VESA=y

# Güvenlik
CONFIG_SECURITY=y
CONFIG_SECURITY_APPARMOR=y
CONFIG_DEFAULT_SECURITY_APPARMOR=y
CONFIG_CC_STACKPROTECTOR=y
CONFIG_CC_STACKPROTECTOR_STRONG=y

# Kripto
CONFIG_CRYPTO=y
CONFIG_CRYPTO_AES=y
CONFIG_CRYPTO_SHA256=y
CONFIG_CRYPTO_SHA512=y

# Modül desteği
CONFIG_MODULES=y
CONFIG_MODULE_UNLOAD=y
CONFIG_MODULE_FORCE_UNLOAD=y

# Watches / systemd desteği
CONFIG_INOTIFY_USER=y
CONFIG_FANOTIFY=y
CONFIG_FANOTIFY_ACCESS_PERMISSIONS=y

# Control groups (cgroups)
CONFIG_CGROUPS=y
CONFIG_CGROUP_FREEZER=y
CONFIG_CGROUP_DEVICE=y
CONFIG_CPUSETS=y
CONFIG_CGROUP_CPUACCT=y
CONFIG_CGROUP_PERF=y
CONFIG_CGROUP_SCHED=y
CONFIG_MEMCG=y

# Namespaces
CONFIG_NAMESPACES=y
CONFIG_UTS_NS=y
CONFIG_IPC_NS=y
CONFIG_USER_NS=y
CONFIG_PID_NS=y
CONFIG_NET_NS=y

# OverlayFS (konteyner desteği)
CONFIG_OVERLAY_FS=y
ANGORA_CONFIG

# Config'i doğrula ve gerekli Framebuffer ayarlarını düzelt
make ARCH=x86_64 O="${KERNEL_BUILD}" olddefconfig

info "Defconfig hazır."

# ── Kernel derle ──────────────────────────────────────────────
info "Kernel derleniyor... (${JOBS} paralel iş)"
info "Bu işlem 15-45 dakika sürebilir..."

make -j"${JOBS}" \
  ARCH=x86_64 \
  O="${KERNEL_BUILD}" \
  LOCALVERSION=-angoraos \
  bzImage modules

# ── Sonuçları kopyala ────────────────────────────────────────
info "Derleme tamamlandı."

KERNEL_IMAGE="${KERNEL_BUILD}/arch/x86/boot/bzImage"
if [ -f "${KERNEL_IMAGE}" ]; then
  info "Kernel imajı: ${KERNEL_IMAGE}"
  ls -lh "${KERNEL_IMAGE}"
else
  fail "Kernel imajı oluşturulamadı: ${KERNEL_IMAGE}"
fi

# Modülleri bir dizine topla
MODULES_DIR="${BUILD_DIR}/modules"
mkdir -p "${MODULES_DIR}"
make ARCH=x86_64 O="${KERNEL_BUILD}" INSTALL_MOD_PATH="${MODULES_DIR}" modules_install

info "Modüller: ${MODULES_DIR}"
info "Kernel derleme tamamlandı!"
