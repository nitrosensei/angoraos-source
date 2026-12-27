#!/bin/bash
# scx (sched_ext zamanlayıcıları, github.com/sched-ext/scx) — AngoraOS deposu için "angora-scx" paketi.
# Çekirdek tarafı: distro/kernel/angora-mark10.config (SCHED_CLASS_EXT + BTF). Hizmet ve uygulama anahtarı:
# angora-scx.service (desktop/kur.sh) ve Performans uygulaması. Paket yalnızca zamanlayıcı programlarını taşır.
# Kullanım (derleme kapsayıcısı, root): bash derle.sh   → /root/scx/angora-scx_<sürüm>_amd64.deb
set -e
export DEBIAN_FRONTEND=noninteractive
Y=${SCX_SURUM:-1.1.4}
REV=0angora1
# Masaüstü ve oyun için iyi sonuç verenler: lavd (oyun/etkileşim), bpfland (genel masaüstü), flash (düşük gecikme)
ZAMANLAYICILAR="scx_lavd scx_bpfland scx_flash"
D=/root/scx
mkdir -p $D; cd $D

apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential clang llvm lld libelf-dev zlib1g-dev libbpf-dev \
  bpftool pkg-config libseccomp-dev protobuf-compiler curl ca-certificates git >/dev/null
# Rust: Debian trixie'deki sürüm scx için eski kalabiliyor; rustup ile kararlı sürüm (yalnızca derleme makinesinde)
if [ ! -x /root/.cargo/bin/cargo ]; then
  curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable >/dev/null
fi
export PATH=/root/.cargo/bin:$PATH

[ -d scx-$Y ] || git clone -q --depth 1 --branch v$Y https://github.com/sched-ext/scx.git scx-$Y
cd scx-$Y
P=""; for z in $ZAMANLAYICILAR; do P="$P -p $z"; done
cargo build --release --locked $P > ../derleme.log 2>&1 || cargo build --release $P >> ../derleme.log 2>&1 || { tail -40 ../derleme.log; exit 1; }

K=$D/kok; rm -rf $K; mkdir -p $K/DEBIAN $K/usr/bin $K/usr/share/doc/angora-scx
for z in $ZAMANLAYICILAR; do install -m755 target/release/$z $K/usr/bin/; strip $K/usr/bin/$z; done
cp LICENSE $K/usr/share/doc/angora-scx/copyright 2>/dev/null || true
cat > $K/DEBIAN/control <<EOF
Package: angora-scx
Version: $Y-$REV
Architecture: amd64
Maintainer: AngoraOS <paket@angora.org.tr>
Depends: libc6, libelf1t64 | libelf1, zlib1g, libseccomp2
Section: admin
Priority: optional
Homepage: https://github.com/sched-ext/scx
Description: sched_ext zamanlayıcıları (oyun hızlandırıcı)
 scx_lavd, scx_bpfland ve scx_flash. AngoraOS Performans uygulamasındaki "Oyun hızlandırıcı"
 bunları angora-scx.service ile çalıştırır. sched_ext destekli çekirdek ister.
EOF
dpkg-deb --root-owner-group -Zxz -b $K $D/angora-scx_$Y-${REV}_amd64.deb >/dev/null
ls -la $D/angora-scx_$Y-${REV}_amd64.deb
for z in $ZAMANLAYICILAR; do $K/usr/bin/$z --version 2>/dev/null | head -1 || true; done
