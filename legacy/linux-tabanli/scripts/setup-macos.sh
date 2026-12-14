#!/bin/bash
# AngoraOS — macOS Kurulum Betiği
# macOS VM içinde çalıştırın. Homebrew, Docker ve gerekli araçları kurar.
# Kullanım: bash setup-macos.sh

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

info()  { echo -e "${GREEN}[+]${NC} $1"; }
warn()  { echo -e "${YELLOW}[!]${NC} $1"; }
fail()  { echo -e "${RED}[-]${NC} $1"; exit 1; }
step()  { echo -e "\n${BLUE}══════ $1 ══════${NC}\n"; }

# ── Root kontrol ──────────────────────────────────────────────
if [ "$(id -u)" -eq 0 ]; then
  fail "Bu betiği root olarak çalıştırma. Normal kullanıcı olarak çalıştırın."
fi

# ── macOS kontrol ─────────────────────────────────────────────
if [ "$(uname)" != "Darwin" ]; then
  fail "Bu betik sadece macOS'te çalışır."
fi

info "macOS $(sw_vers -productVersion) tespit edildi"
info "Mimari: $(uname -m)"

# ══════════════════════════════════════════════════════════════
step "Adım 1/5 — Xcode Komut Satırı Araçları"
# ══════════════════════════════════════════════════════════════

if xcode-select -p &>/dev/null; then
  info "Xcode CLI araçları zaten kurulu"
else
  info "Xcode CLI araçları kuruluyor (sorabilir, 'Yükle' deyin)..."
  xcode-select --install
  echo "Kurulum tamamlanana kadar bekleyin, sonra tekrar bu betiği çalıştırın."
  exit 0
fi

# ══════════════════════════════════════════════════════════════
step "Adım 2/5 — Homebrew Kurulumu"
# ══════════════════════════════════════════════════════════════

if command -v brew &>/dev/null; then
  info "Homebrew zaten kurulu: $(brew --version)"
else
  info "Homebrew kuruluyor..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  
  # PATH'i ayarla
  if [ -f /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zshrc
  elif [ -f /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
    echo 'eval "$(/usr/local/bin/brew shellenv)"' >> ~/.zshrc
  fi
  info "Homebrew kuruldu"
fi

# ══════════════════════════════════════════════════════════════
step "Adım 3/5 — Docker Desktop Kurulumu"
# ══════════════════════════════════════════════════════════════

if [ -d "/Applications/Docker.app" ]; then
  info "Docker Desktop zaten kurulu"
else
  info "Docker Desktop indiriliyor..."
  BREW_PREFIX="$(brew --prefix)"
  brew install --cask docker
  info "Docker Desktop kuruldu. İlk açılışta izin verin."
  info "Docker'ı açın: open /Applications/Docker.app"
  echo ""
  warn "Docker Desktop'ı açıp 'Accept' deyin, sonra devam edin."
  read -rp "Devam etmek için ENTER'a basın..."
fi

# Docker çalışıyor mu?
if docker info &>/dev/null; then
  info "Docker çalışıyor: $(docker --version)"
else
  warn "Docker henüz çalışmıyor olabilir."
  warn "Docker Desktop'ı açın veIcon'un yeşil olmasını bekleyin."
  read -rp "Docker hazır olduğunda ENTER'a basın..."
fi

# ══════════════════════════════════════════════════════════════
step "Adım 4/5 — Geliştirme Araçları"
# ══════════════════════════════════════════════════════════════

info "Gerekli araçlar kuruluyor..."
brew install git make gcc python3 qemu coreutils rsync

# ══════════════════════════════════════════════════════════════
step "Adım 5/5 — AngoraOS Deposunu Klonla"
# ══════════════════════════════════════════════════════════════

DESKTOP_DIR="$HOME/AngoraOS"

if [ -d "$DESKTOP_DIR" ]; then
  info "AngoraOS deposu zaten var: $DESKTOP_DIR"
else
  info "AngoraOS klonlanıyor..."
  # Buraya gerçek repo URL'si gelecek
  # git clone <repo-url> "$DESKTOP_DIR"
  info "Depo henüz uzak sunucuda değil — mevcut dosyaları kopyalayın."
  info "Windows'tan: \\Users\\Emre\\source\\repos\\AngoraOS"
  info "macOS'e:     $DESKTOP_DIR"
fi

# ── Özet ──────────────────────────────────────────────────────
step "Kurulum Tamamlandı!"

echo ""
echo "  AngoraOS macOS Build Ortamı Hazır"
echo "  ────────────────────────────────────"
echo ""
echo "  Kullanılabilir araçlar:"
command -v git     && echo "    git:     $(git --version)"
command -v brew    && echo "    brew:    $(brew --version | head -1)"
command -v docker  && echo "    docker:  $(docker --version)"
command -v qemu-system-x86_64 && echo "    qemu:    $(qemu-system-x86_64 --version | head -1)"
command -v python3 && echo "    python3: $(python3 --version)"
echo ""
echo "  Sonraki adımlar:"
echo "    1. AngoraOS deposuna gidin"
echo "    2. Docker çalışıyorsa:  docker build -t angoraos-builder ."
echo "    3. Veya doğrudan:       make build"
echo ""
echo "  macOS notları:"
echo "    - debootstrap için: brew install debootstrap"
echo "    - QEMU test için:   make run-desktop"
echo ""
