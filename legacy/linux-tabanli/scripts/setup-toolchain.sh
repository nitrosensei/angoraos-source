#!/usr/bin/env bash
# AngoraOS geliştirme ortamı kurulum ve kontrol betiği.
# Gerekli araçların kurulu olup olmadığını kontrol eder, eksikleri raporlar.
# Opsiyonel olarak eksikleri otomatik kurar (kullanıcı onayıyla).

set -uo pipefail

ANGORA_VERSION="0.1"
MISSING=()
INSTALL_CMDS=()

# ── Renk kodları ──────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[OK]${NC}   $1"; }
warn()  { echo -e "${YELLOW}[EKSİK]${NC} $1"; }
fail()  { echo -e "${RED}[HATA]${NC}  $1"; }

# ── Dagitim tespiti ───────────────────────────────────────────
detect_distro() {
  if [ "$(uname)" = "Darwin" ]; then
    DISTRO_ID="macos"
    DISTRO_LIKE="macos"
  elif [ -f /etc/os-release ]; then
    . /etc/os-release
    DISTRO_ID="${ID:-unknown}"
    DISTRO_LIKE="${ID_LIKE:-$ID}"
  elif command -v lsb_release >/dev/null 2>&1; then
    DISTRO_ID=$(lsb_release -is | tr '[:upper:]' '[:lower:]')
    DISTRO_LIKE="$DISTRO_ID"
  else
    DISTRO_ID="unknown"
    DISTRO_LIKE="unknown"
  fi
}

# ── Paket kurulum komutu ──────────────────────────────────────
pkg_install() {
  local pkg="$1"
  case "$DISTRO_LIKE" in
    macos)
      if command -v brew &>/dev/null; then
        echo "brew install $pkg"
      else
        echo "# Önce Homebrew kurun: /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
      fi
      ;;
    debian|ubuntu|linuxmint|pop)
      echo "sudo apt-get install -y $pkg" ;;
    fedora|rhel|centos|rocky|alma)
      echo "sudo dnf install -y $pkg" ;;
    arch|manjaro|endeavouros)
      echo "sudo pacman -S --noconfirm $pkg" ;;
    opensuse*|suse*)
      echo "sudo zypper install -y $pkg" ;;
    alpine)
      echo "sudo apk add $pkg" ;;
    *)
      echo "# $pkg kurulumu için paket yöneticinizde arayın" ;;
  esac
}

# ── Araç kontrol ──────────────────────────────────────────────
check_tool() {
  local name="$1"
  local pkg="$2"
  local section="$3"

  if command -v "$name" >/dev/null 2>&1; then
    local ver
    ver=$("$name" --version 2>/dev/null | head -1 || echo "bilinmiyor")
    info "$name  ($ver)"
  else
    warn "$name"
    MISSING+=("$name")
    INSTALL_CMDS+=("$(pkg_install "$pkg")")
  fi
}

# ── Betikoko checker ──────────────────────────────────────────
check_script() {
  local name="$1"
  local path="$2"
  if [ -f "$path" ] && [ -x "$path" ]; then
    info "$name  ($path)"
  elif [ -f "$path" ]; then
    warn "$name  — dosya var ama çalıştırma izni yok: $path"
    MISSING+=("$name")
  else
    warn "$name  — $path bulunamadı"
    MISSING+=("$name")
  fi
}

# ── Ana akış ──────────────────────────────────────────────────
main() {
  echo ""
  echo "=========================================="
  echo "  AngoraOS Toolchain Kurulum / Kontrol"
  echo "  Sürüm: ${ANGORA_VERSION}"
  echo "=========================================="
  echo ""

  detect_distro
  echo "Tespit edilen dağıtım: ${DISTRO_ID} (${DISTRO_LIKE})"
  echo ""

  # ── Ortak araçlar ──────────────────────────────────────────
  echo "── Ortak araçlar ──"
  check_tool git     git      "ortak"
  check_tool make    make     "ortak"
  check_tool gcc     gcc      "ortak"
  check_tool python3 python3  "ortak"
  check_tool curl    curl     "ortak"
  check_tool wget    wget     "ortak"
  check_tool tar     tar      "ortak"
  check_tool xz      xz-utils "ortak"
  check_tool rsync   rsync    "ortak"

  # ── Desktop (kernel/rootfs) ────────────────────────────────
  echo ""
  echo "── Desktop (kernel/rootfs) araçları ──"
  check_tool debootstrap      debootstrap     "desktop"
  check_tool qemu-system-x86_64 qemu-system-x86_64 "desktop"
  check_tool live-build       live-build      "desktop"

  echo ""
  echo "── Mobile (AOSP) araçları ──"
  check_tool repo  repo  "mobile"
  check_tool java  default-jdk "mobile"

  # ── Docker (macOS için zorunlu) ──
  echo ""
  echo "── Docker ──"
  check_tool docker  docker  "docker"

  # ── macOS için ek kontroller ──
  if [ "$DISTRO_LIKE" = "macos" ]; then
    echo ""
    echo "── macOS ek kontroller ──"
    if [ -d "/Applications/Docker.app" ]; then
      info "Docker Desktop uygulaması mevcut"
    else
      warn "Docker Desktop uygulaması bulunamadı"
      MISSING+=("docker-desktop")
      INSTALL_CMDS+=("brew install --cask docker")
    fi
  fi

  # ── Sonuç ──────────────────────────────────────────────────
  echo ""
  echo "=========================================="
  if [ "${#MISSING[@]}" -eq 0 ]; then
    echo -e "${GREEN}Tüm araçlar kurulu.${NC}"
    echo "Geliştirme ortamı hazır. Sıradaki adım:"
    if [ "$DISTRO_LIKE" = "macos" ]; then
      echo "  1. make build          — Docker ile tüm imajları derle"
      echo "  2. make run-desktop    — QEMU'da test et"
    else
      echo "  1. make build          — Tüm imajları derle"
      echo "  2. make run-desktop    — QEMU'da test et"
    fi
    echo ""
    echo "  macOS notları:"
    echo "    - Docker Desktop'ı açıp çalıştığından emin olun"
    echo "    - Kernel derlemesi uzun sürer, sabırlı olun"
  else
    echo -e "${YELLOW}${#MISSING[@]} eksik araç bulundu:${NC}"
    for m in "${MISSING[@]}"; do
      echo "    - $m"
    done
    echo ""
    echo "Kurulum komutları:"
    seen=()
    for cmd in "${INSTALL_CMDS[@]}"; do
      if [[ ! " ${seen[*]:-} " =~ " ${cmd} " ]]; then
        echo "  $cmd"
        seen+=("$cmd")
      fi
    done
    echo ""
    read -rp "Eksik araçları otomatik kurmak ister misiniz? [e/H] " confirm
    if [[ "$confirm" =~ ^[eE]$ ]]; then
      echo ""
      for cmd in "${INSTALL_CMDS[@]}"; do
        echo ">>> $cmd"
        eval "$cmd"
      done
      echo ""
      echo "Kurulum tamamlandı. Tekrar kontrol ediliyor..."
      # Tekrar kontrol için başa dön
      MISSING=()
      INSTALL_CMDS=()
      main
    else
      echo ""
      echo "Manuel kurulum için yukarıdaki komutları çalıştırın."
    fi
  fi
  echo "=========================================="
}

main "$@"
