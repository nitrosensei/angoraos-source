#!/usr/bin/env bash
# Kuzgun Asistan'ın yerel model sunucusu: llama.cpp llama-server'ı Debian trixie için derler (whisper.cpp ile aynı
# yaklaşım, distro/modeller/derle-whisper.sh): GGML_BACKEND_DL + tüm CPU varyantları + Vulkan; çalışırken uyan seçilir.
# Çıktı: <MODELLER>/llama-ikili/ (llama-server + lib*.so, RPATH=$ORIGIN → /usr/lib/angora/llama/, asistan/kur.sh kurar)
#
#   derle-llama.sh SÜRÜM SHA256 [MODELLER]     ör. derle-llama.sh b7300 <sha256> /root/iso/modeller
# SÜRÜM resmi depodaki (ggml-org/llama.cpp) sürüm etiketidir. GitHub arşivi için yayınlanmış özet olmadığından ilk
# indirmede hesaplanan SHA256 distro/modeller/liste.txt'ye sabitlenir (whisper.cpp ile aynı); sonraki derlemeler
# yalnız o özetle eşleşen kaynağı kabul eder. Model ISO'ya girmez (Ayarlar'dan indirilir).
set -euo pipefail
SURUM="${1:?sürüm etiketi gerekli (ör. b7300)}"
OZET="${2:?kaynak arşivinin sha256 özeti gerekli}"
M="${3:-/root/iso/modeller}"
TAR="$M/kaynak/llama.cpp-$SURUM.tar.gz"
mkdir -p "$M/kaynak"
[ -f "$TAR" ] || curl -fL --retry 3 -o "$TAR" "https://github.com/ggml-org/llama.cpp/archive/refs/tags/$SURUM.tar.gz"
echo "$OZET  $TAR" | sha256sum -c - || { echo "derle-llama: özet tutmadı, arşiv silindi" >&2; rm -f "$TAR"; exit 1; }
EKSIK=""
for p in build-essential cmake libvulkan-dev glslc spirv-headers; do dpkg -s "$p" >/dev/null 2>&1 || EKSIK="$EKSIK $p"; done
[ -n "$EKSIK" ] && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $EKSIK
IS="$M/derle-llama"
rm -rf "$IS" && mkdir -p "$IS"
tar -xzf "$TAR" -C "$IS"
K="$(find "$IS" -maxdepth 1 -mindepth 1 -type d | head -1)"
cmake -S "$K" -B "$IS/b" -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON \
  -DGGML_VULKAN=ON -DGGML_OPENMP=ON -DLLAMA_CURL=OFF -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=ON -DCMAKE_INSTALL_RPATH='$ORIGIN' -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
cmake --build "$IS/b" -j"$(nproc)" --target llama-server
C="$M/llama-ikili"
rm -rf "$C" && mkdir -p "$C"
install -m755 "$IS/b/bin/llama-server" "$C/"
find "$IS/b" -name 'lib*.so*' \( -type f -o -type l \) -exec cp -a {} "$C/" \;
strip --strip-unneeded "$C"/llama-server "$C"/*.so* 2>/dev/null || true
install -m644 "$K/LICENSE" "$C/LICENSE-llama.cpp"
ls -la "$C"
