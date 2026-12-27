#!/usr/bin/env bash
# whisper.cpp'yi (indir.sh'ın indirip doğruladığı resmi kaynak) Debian trixie için derler.
#   CPU: GGML_NATIVE=OFF + GGML_BACKEND_DL + GGML_CPU_ALL_VARIANTS → AVX'siz eski işlemcilerden AVX-512'ye kadar
#        her CPU için ayrı arka uç; whisper çalışırken işlemciye uyanı kendisi seçer.
#   GPU: Vulkan arka ucu (Mesa sürücüleri); GPU ya da sürücü yoksa sessizce CPU'ya düşer.
# Çıktı: <MODELLER>/dikte-ikili/  (whisper-cli, whisper-server, lib*.so; RPATH=$ORIGIN → /usr/lib/angora/dikte/)
#
#   derle-whisper.sh [MODELLER]      (varsayılan /root/iso/modeller)
set -euo pipefail
M="${1:-/root/iso/modeller}"
SURUM=1.9.5
TAR="$M/kaynak/whisper.cpp-$SURUM.tar.gz"
[ -f "$TAR" ] || { echo "derle-whisper: $TAR yok (önce indir.sh)" >&2; exit 1; }
# Derleme bağımlılıkları (LXC'ye; rootfs'e değil)
EKSIK=""
for p in build-essential cmake libvulkan-dev glslc spirv-headers; do
  dpkg -s "$p" >/dev/null 2>&1 || EKSIK="$EKSIK $p"
done
[ -n "$EKSIK" ] && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $EKSIK
IS="$M/derle"
rm -rf "$IS" && mkdir -p "$IS"
tar -xzf "$TAR" -C "$IS"
K="$IS/whisper.cpp-$SURUM"
# Kapanış çökmesi (0.9 raporu 93c14699): süreç biterken libggml-vulkan'ın statik yıkıcıları, aygıt çoktan bırakılmışken
# vkDestroyFence çağırıp abort ediyordu. İş bittikten sonra olduğu için sonuç doğruydu ama çıkış kodu bozuluyor ve
# her dikte bir çökme kaydı bırakıyordu. Komut satırı aracı işini bitirince çıktıyı boşaltıp yıkıcıları çalıştırmadan
# çıkar (bellek zaten işletim sistemine döner). Yama tutmazsa derleme durur: sessizce yamasız ikili çıkmasın.
python3 - "$K/examples/cli/cli.cpp" <<'PYEOF'
import sys
yol = sys.argv[1]
s = open(yol, encoding="utf-8").read()
if "angora: temiz cikis" not in s:
    i = s.rfind("    return 0;\n}")
    if i < 0 or "whisper_free(ctx);" not in s[max(0, i - 400):i]:
        sys.exit("derle-whisper: cli.cpp'de beklenen bitiş (whisper_free + return 0) bulunamadı; yama güncellenmeli")
    s = s[:i] + "    /* angora: temiz cikis */ fflush(stdout); fflush(stderr); _exit(0);\n}" + s[i + len("    return 0;\n}"):]
    s = "#include <unistd.h>\n#include <cstdio>\n" + s
    open(yol, "w", encoding="utf-8").write(s)
PYEOF
grep -q 'angora: temiz cikis' "$K/examples/cli/cli.cpp"
cmake -S "$K" -B "$IS/b" -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON \
  -DGGML_VULKAN=ON -DGGML_OPENMP=ON \
  -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF \
  -DCMAKE_INSTALL_RPATH='$ORIGIN' -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
cmake --build "$IS/b" -j"$(nproc)" --target whisper-cli whisper-server
C="$M/dikte-ikili"
rm -rf "$C" && mkdir -p "$C"
install -m755 "$IS/b/bin/whisper-cli" "$IS/b/bin/whisper-server" "$C/"
# Paylaşılan kitaplıklar ve dinamik yüklenen arka uçlar (libggml-cpu-*.so, libggml-vulkan.so) aynı klasöre
find "$IS/b" -name 'lib*.so*' \( -type f -o -type l \) -exec cp -a {} "$C/" \;
strip --strip-unneeded "$C"/whisper-* "$C"/*.so* 2>/dev/null || true
install -m644 "$K/LICENSE" "$C/LICENSE-whisper.cpp"
ls -la "$C"
