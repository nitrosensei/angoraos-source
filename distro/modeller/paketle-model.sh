#!/usr/bin/env bash
# angora-dikte-model paketi: Dikte ve Canlı Altyazı'nın whisper modelleri (~4 GB) → /usr/lib/angora/dikte/modeller/
# ISO'dan kurulan sistemler modelleri kurulum diskinden alır (angora-kur); bu paket ISO'suz kurulumlar
# (yalnız apt ile Angora'ya geçenler) ve ileride model güncellemeleri içindir. distro/paket/paketle.sh ile aynı
# düzen (Maintainer, Homepage, lisans, sürüm), ama her derlemede değil, model değişince elle üretilir; depoya
#   bash /root/iso/repo/distro/build/lxc/yayinla.sh --kanal deneme --ek <deb>
# ile eklenir (--ek, paketi rootfs'e KURMAZ; squashfs 4 GiB sınırı). Paket ISO'ya girmez.
#
#   paketle-model.sh <sürüm> <çıktı_dizini> [MODELLER]     (ör. paketle-model.sh 1.0 /root/iso/paketler/model)
set -euo pipefail
V="${1:?sürüm gerekli (ör. 1.0)}"
OUT="${2:?çıktı dizini gerekli}"
M="${3:-/root/iso/modeller}"
DEPO="$(cd "$(dirname "$0")/../.." && pwd)"
AD=angora-dikte-model
MODELLER="ggml-large-v3.bin ggml-large-v3-turbo-q8_0.bin"
log() { echo "paketle-model: $*" >&2; }
bash "$DEPO/distro/modeller/indir.sh" --dogrula "$M" >&2
IS="$(mktemp -d -p "$(dirname "$M")")"     # modellerle aynı disk: sabit bağlantı, kopya yok
trap 'rm -rf "$IS"' EXIT
K="$IS/$AD"
mkdir -p "$K/DEBIAN" "$K/usr/lib/angora/dikte/modeller" "$K/usr/share/doc/$AD" "$OUT"
for m in $MODELLER; do
  ln "$M/whisper/$m" "$K/usr/lib/angora/dikte/modeller/$m" 2>/dev/null || cp "$M/whisper/$m" "$K/usr/lib/angora/dikte/modeller/$m"
done
install -m644 "$DEPO/LICENSE" "$K/usr/share/doc/$AD/copyright"
cat >> "$K/usr/share/doc/$AD/copyright" <<'EOF'

Whisper modelleri (large-v3, large-v3-turbo): OpenAI, MIT lisansı; ggml biçimi: https://huggingface.co/ggerganov/whisper.cpp
EOF
chmod -R u+rwX,go+rX,go-w "$K"
{
  echo "Package: $AD"
  echo "Version: $V"
  echo "Architecture: all"
  echo "Maintainer: Angora GNU/Linux <merhaba@angora.org.tr>"
  echo "Installed-Size: $(du -sk --exclude=DEBIAN "$K" | cut -f1)"
  echo "Depends: angora-dikte"
  echo "Section: misc"
  echo "Priority: optional"
  echo "Homepage: https://angora.org.tr"
  echo "Description: AngoraOS Dikte ve Canlı Altyazı modelleri"
  printf '%s\n' "Konuşmayı bu bilgisayarda yazıya döken whisper modelleri: large-v3 (dikte, en yüksek doğruluk) ve large-v3-turbo (Canlı Altyazı; zayıf donanımda dikte). Hangisinin kullanılacağını sistem bellek ve hıza göre kendisi seçer." \
    | fold -s -w 78 | sed 's/^/ /'
} > "$K/DEBIAN/control"
rm -f "$OUT/${AD}_"*.deb
# Modeller sıkışmaz: sıkıştırmasız (xz 4 GB'ta dakikalar sürer, kazanç yok)
dpkg-deb --root-owner-group -Znone --build "$K" "$OUT/${AD}_${V}_all.deb" >/dev/null
log "$(du -h "$OUT/${AD}_${V}_all.deb" | cut -f1) hazır"
echo "$OUT/${AD}_${V}_all.deb"
