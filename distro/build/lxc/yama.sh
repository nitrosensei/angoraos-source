#!/bin/bash
# Yayımlanmış bir ISO'yu baştan derlemeden güncellemek için yama katmanı üretir (derleme kapsayıcısı).
#   rootfs (güncel) ile ISO'daki eski filesystem.squashfs arasındaki fark → yama-<AD>.squashfs
#
# Kullanım: yama.sh <AD> [eski.squashfs]          (ör. yama.sh 0.6.4)
# Çıktı:   /root/iso/yama/<AD>/yama-<AD>.squashfs  (+ degisen.txt, silinen.txt)
#
# Katmanın içinde:
#   - eklenen/değişen dosyalar (sahiplik, kip, xattr korunur)
#   - silinen yollar için overlayfs "silindi" işaretleri (0/0 karakter aygıtı): canlı oturumda live-boot katmanı
#     ana kalıbın ÜSTÜNE bindirir (/live/*.squashfs ad sırasıyla; "yama-" > "filesystem"), silinen dosyalar görünmez
#   - /usr/share/angora/yama/silinen.txt: kurulum programı (angora-kur) katmanı hedefe açarken bu yolları siler
# ISO'ya eklemek: iso-yama.sh. Yeni tam derlemede (yenile.sh) yama-*.squashfs ISO'ya girmez.
set -euo pipefail
AD="${1:?katman adı gerekli (ör. 0.6.4)}"
R=/root/iso/rootfs
S="${2:-/root/iso/out/iso-work/live/filesystem.squashfs}"
O=/root/iso/yama/$AD
K=$O/kat
mkdir -p "$O"
for d in proc sys dev run; do
  if mountpoint -q "$R/$d"; then echo "yama: $R/$d bağlı; önce çözün" >&2; exit 1; fi
done
python3 "$(dirname "$0")/yama_fark.py" "$R" "$S" "$O"
rm -rf "$K"; mkdir -p "$K"
# Silinen yolların üst dizinleri de (kip/sahip doğru olsun diye) listeye girer
{ cat "$O/degisen.txt"; sed 's|^/||' "$O/silinen.txt" | while IFS= read -r p; do d=$(dirname "$p"); [ "$d" != . ] && echo "$d"; done; } |
  sort -u > "$O/aktar.txt"
rsync -aHAX --no-r --files-from="$O/aktar.txt" "$R/" "$K/"
while IFS= read -r p; do
  [ -n "$p" ] || continue
  mkdir -p "$K$(dirname "$p")"
  rm -rf "$K$p"; mknod "$K$p" c 0 0
done < "$O/silinen.txt"
install -d -m755 "$K/usr/share/angora/yama"
{ echo "# AngoraOS yama $AD: eski kalıpta olup bu güncellemeyle kaldırılan yollar (angora-kur siler)"; cat "$O/silinen.txt"; } \
  > "$K/usr/share/angora/yama/silinen.txt"
chmod 644 "$K/usr/share/angora/yama/silinen.txt"
echo "$AD" > "$K/usr/share/angora/yama/SURUM"; chmod 644 "$K/usr/share/angora/yama/SURUM"
# Ana kalıpla aynı sıkıştırma (zstd 6, 128K blok)
mksquashfs "$K" "$O/yama-$AD.squashfs" -comp zstd -Xcompression-level 6 -noappend -quiet >/dev/null
rm -rf "$K"
ls -la "$O/yama-$AD.squashfs"
echo "yama: $(wc -l < "$O/degisen.txt") değişen, $(wc -l < "$O/silinen.txt") silinen" >&2
