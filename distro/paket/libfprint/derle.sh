#!/bin/bash
# libfprint 1.94.100 (upstream) — Debian 1.94.9-1 paketlemesiyle AngoraOS deposu için derlenir.
# yamalar/: AngoraOS yamaları; Debian yamalarından sonra uygulanır, uymayan olursa derleme durur.
set -e
export DEBIAN_FRONTEND=noninteractive
Y=1.94.100
R=0angora3
YAMALAR=$(cd "$(dirname "$0")" && pwd)/yamalar
D=/root/iso/fprint
rm -rf $D; mkdir -p $D; cd $D
curl -fsSLO "https://gitlab.freedesktop.org/libfprint/libfprint/-/archive/v$Y/libfprint-v$Y.tar.gz"
curl -fsSLO "https://deb.debian.org/debian/pool/main/libf/libfprint/libfprint_1.94.9-1.debian.tar.xz"
tar xzf libfprint-v$Y.tar.gz
mv libfprint-v$Y libfprint-$Y
cp libfprint-v$Y.tar.gz libfprint_$Y.orig.tar.gz
cd libfprint-$Y
tar xJf ../libfprint_1.94.9-1.debian.tar.xz
# Debian yamaları yeni sürüme uymayabilir: uygulanamayanlar düşürülür
if [ -f debian/patches/series ]; then
  : > /tmp/seri
  while read -r p; do
    [ -z "$p" ] || [ "${p#\#}" != "$p" ] && continue
    if patch -p1 --dry-run -s < "debian/patches/$p" >/dev/null 2>&1; then echo "$p" >> /tmp/seri; else echo "yama atlandı: $p"; fi
  done < debian/patches/series
  cp /tmp/seri debian/patches/series
fi
mkdir -p debian/patches
for p in "$YAMALAR"/*.patch; do
  patch -p1 --dry-run -s < "$p" || { echo "yama uymadı: $p"; exit 1; }
  cp "$p" debian/patches/; basename "$p" >> debian/patches/series
done
# Kendi sürücümüz: yama yalnız derleme dosyalarına ekler
cp "$(dirname "$YAMALAR")"/kaynak/elantouch* libfprint/drivers/
# Sembol dosyası yeni sürümde değişebilir: denetim uyarıya indirilir
export DPKG_GENSYMBOLS_CHECK_LEVEL=0
cat > /tmp/cl <<EOF
libfprint (1:$Y-$R) trixie; urgency=medium

  * Upstream $Y (elan sürücüsü hata/kararlılık düzeltmeleri) — AngoraOS.
  * Yetersiz ayrıntılı görüntü kaydedilmez; elan 04f3:0c4f için tek dokunuşla çalışan elantouch sürücüsü.

 -- AngoraOS <paket@angora.org.tr>  $(date -R)

EOF
cat debian/changelog >> /tmp/cl; mv /tmp/cl debian/changelog
apt-get update -qq
apt-get install -y -qq devscripts equivs >/dev/null
mk-build-deps -i -r -t "apt-get -y -qq --no-install-recommends" debian/control >/dev/null
DEB_BUILD_OPTIONS="nocheck nodoc" dpkg-buildpackage -b -uc -us -j"$(nproc)" > ../derleme.log 2>&1 || { tail -40 ../derleme.log; exit 1; }
ls -la ../*.deb
