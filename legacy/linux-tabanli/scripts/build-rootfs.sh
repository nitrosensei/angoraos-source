#!/usr/bin/env bash
# AngoraOS — Kök dosya sistemi oluşturma betiği (macOS + Linux uyumlu).
# Kullanım: bash build-rootfs.sh [desktop|server] <hedef_dizin>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

PROFILE="${1:-desktop}"
TARGET_DIR="${2:-${REPO_ROOT}/build-output/rootfs}"

ANGORA_VERSION="${ANGORA_VERSION:-0.1}"
ANGORA_CODENAME="${ANGORA_CODENAME:-zemin}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }

# ── Platform tespiti ──────────────────────────────────────────
OS="$(uname -s)"
IS_MACOS=false
if [ "$OS" = "Darwin" ]; then
  IS_MACOS=true
fi

# ── Paket listeleri ──────────────────────────────────────────
DESKTOP_PKGS="systemd,systemd-sysv,dbus,apt,locales,tzdata,kmod,iproute2,iputils-ping,net-tools,iputils-tracepath,curl,wget,ca-certificates,openssh-server"
SERVER_PKGS="systemd,systemd-sysv,dbus,apt,locales,tzdata,kmod,iproute2,iputils-ping,net-tools,curl,wget,ca-certificates,openssh-server"

case "$PROFILE" in
  desktop) PACKAGES="$DESKTOP_PKGS" ;;
  server)  PACKAGES="$SERVER_PKGS" ;;
  *)       fail "Geçersiz profil: $PROFILE (desktop veya server olmalı)" ;;
esac

# ── Kök dosya sistemi oluştur ─────────────────────────────────
info "Profil: ${PROFILE}"
info "Hedef: ${TARGET_DIR}"

if [ -d "${TARGET_DIR}" ]; then
  warn "Hedef dizin zaten var, siliniyor: ${TARGET_DIR}"
  rm -rf "${TARGET_DIR}"
fi

if [ "$IS_MACOS" = true ]; then
  # macOS'te Docker kullanarak debootstrap çalıştır
  info "macOS tespit edildi — Docker ile debootstrap çalıştırılacak..."
  
  command -v docker >/dev/null 2>&1 || fail "Docker kurulu değil. Docker Desktop'ı kurun."
  docker info >/dev/null 2>&1 || fail "Docker çalışmıyor. Docker Desktop'ı açın."
  
  mkdir -p "${TARGET_DIR}"
  
  # Docker ile minimal Debian rootfs oluştur
  docker run --rm \
    -v "${TARGET_DIR}:/output" \
    debian:bookworm-slim \
    bash -c "
      apt-get update && \
      apt-get install -y --no-install-recommends ${PACKAGES} && \
      rm -rf /var/lib/apt/lists/* && \
      cp -a /. /output 2>/dev/null || true
    "
  
  info "Docker ile rootfs oluşturuldu"
else
  # Linux'ta doğrudan debootstrap
  command -v debootstrap >/dev/null 2>&1 || fail "debootstrap kurulu değil"
  sudo debootstrap stable "${TARGET_DIR}" http://deb.debian.org/debian/ \
    --variant=minbase \
    --include="${PACKAGES}" \
    --arch=amd64
fi

# ── Branding uygula ──────────────────────────────────────────
info "AngoraOS branding uygulanıyor..."

mkdir -p "${TARGET_DIR}/etc" 2>/dev/null || sudo mkdir -p "${TARGET_DIR}/etc"

# os-release
cat > "${TARGET_DIR}/etc/os-release" <<EOF
NAME="AngoraOS"
VERSION="${ANGORA_VERSION} (${ANGORA_CODENAME})"
ID=angoraos
ID_LIKE=debian
PRETTY_NAME="AngoraOS ${ANGORA_VERSION}"
VERSION_ID="${ANGORA_VERSION}"
HOME_URL="https://angoraos.com.tr/"
SUPPORT_URL="https://nitrobyte.com.tr/"
BUG_REPORT_URL="https://nitrobyte.com.tr/"
EOF

# issue
cat > "${TARGET_DIR}/etc/issue" <<EOF
AngoraOS ${ANGORA_VERSION} \\n \\l
EOF

# hostname
echo "angoraos" > "${TARGET_DIR}/etc/hostname"

# hosts
cat > "${TARGET_DIR}/etc/hosts" <<EOF
127.0.0.1   localhost
127.0.1.1   angoraos
::1         localhost ip6-localhost ip6-loopback
EOF

# Locale
echo "en_US.UTF-8 UTF-8" > "${TARGET_DIR}/etc/locale.gen"

# Timezone
if [ "$IS_MACOS" = true ]; then
  ln -sf /usr/share/zoneinfo/Europe/Istanbul "${TARGET_DIR}/etc/localtime" 2>/dev/null || true
else
  sudo chroot "${TARGET_DIR}" ln -sf /usr/share/zoneinfo/Europe/Istanbul /etc/localtime || true
fi

# APT kaynakları
cat > "${TARGET_DIR}/etc/apt/sources.list" <<EOF
deb http://deb.debian.org/debian stable main contrib non-free non-free-firmware
deb http://deb.debian.org/debian stable-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security stable-security main contrib non-free non-free-firmware
EOF

# DNS
cat > "${TARGET_DIR}/etc/resolv.conf" <<EOF
nameserver 1.1.1.1
nameserver 8.8.8.8
EOF

# Boot dizini
mkdir -p "${TARGET_DIR}/boot"

# fstab
cat > "${TARGET_DIR}/etc/fstab" <<'EOF'
# <file system>  <mount point>  <type>  <options>       <dump>  <pass>
/dev/sda1        /              ext4    defaults,noatime 0       1
proc             /proc          proc    defaults         0       0
sysfs            /sys           sysfs  defaults         0       0
tmpfs            /tmp           tmpfs  defaults,noatime 0       0
EOF

info "Kök dosya sistemi oluşturuldu: ${TARGET_DIR}"
info "Profil: ${PROFILE} | Sürüm: ${ANGORA_VERSION}"
