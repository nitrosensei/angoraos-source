#!/usr/bin/env bash
# Angora çekirdeği (Mark10) derlemesi → .deb paketleri (linux-image-<sürüm>-angora-mark10) + angora-cekirdek üst paketi.
# Taban yapılandırma: Debian'ın dağıtım kernelinin ayarı (geniş donanım desteği),
# üstüne angora-markN.config (dizindeki tek ayar parçası; ad Mark ile değişir). BTF açık (sched_ext için), DWARF ayrı -dbg paketine gider.
# Kullanım (derleme makinesi, root): build.sh [çalışma_dizini]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="$(cat "$HERE/VERSION")"
# Debian paket revizyonu: aynı kernel sürümü yeniden derlenince artır (7.3.4-1 → 7.3.4-2). İmzalı paket bir fazlasını alır.
REV="${ANGORA_KREV:-1}"
WORK="${1:-/root/angoraos-build/kernel}"
SRC="$WORK/linux-$VER"

export DEBIAN_FRONTEND=noninteractive
apt-get install -y -qq --no-install-recommends build-essential bc bison flex libssl-dev libelf-dev \
  dwarves rsync cpio kmod debhelper-compat python3 zstd xz-utils libdw-dev >/dev/null

# Kaynak ağacı zaten varsa hiçbir şey indirme
[ -d "$SRC" ] || bash "$HERE/fetch.sh" "$WORK"

# Debian kernel ayarını al
if [ ! -f "$WORK/debian.config" ]; then
  cd "$WORK"
  PKG=$(apt-cache depends linux-image-amd64 | awk '/Depends: linux-image-/{print $2; exit}')
  apt-get download -qq "$PKG"
  dpkg-deb -x "$PKG"_*.deb deb-x
  cp deb-x/boot/config-* "$WORK/debian.config"
  rm -rf deb-x "$PKG"_*.deb
fi

cd "$SRC"
# Kendi yamalarımız (yamalar/*.patch, ad sırasıyla). Kaynak ağacı yeniden kullanıldığı için zaten uygulanmış
# yama atlanır; uygulanamayan yama derlemeyi durdurur. Panik ekranının resim verisi yamadan önce kopyalanır.
cp "$HERE/panik/drm_panic_angora.h" drivers/gpu/drm/drm_panic_angora.h
for y in "$HERE"/yamalar/*.patch; do
  [ -f "$y" ] || continue
  if patch -p1 -R -s -f --dry-run <"$y" >/dev/null 2>&1; then
    echo "yama zaten uygulanmış: $(basename "$y")"
  else
    patch -p1 -N -s <"$y" && echo "yama uygulandı: $(basename "$y")"
  fi
done
cp "$WORK/debian.config" .config
PARCA="$(ls "$HERE"/angora-mark*.config | sort -V | tail -1)"
./scripts/kconfig/merge_config.sh -m .config "$PARCA" > "$WORK/birlestir.log" 2>&1
# BTF (çekirdeğin tip bilgisi) sched_ext/scx için şart; bu yüzden DWARF hata ayıklama bilgisi açık derlenir.
# Çekirdeğin kendisine yalnızca BTF girer (birkaç MB); DWARF ayrı linux-image-*-dbg paketine gider, ISO'ya konmaz.
./scripts/config --set-str SYSTEM_TRUSTED_KEYS "" --set-str SYSTEM_REVOCATION_KEYS "" \
  --disable DEBUG_INFO_NONE --enable DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT --disable DEBUG_INFO_REDUCED \
  --enable DEBUG_INFO_BTF --enable DEBUG_INFO_BTF_MODULES --enable PAHOLE_HAS_SPLIT_BTF
make olddefconfig >>"$WORK/birlestir.log" 2>&1
# Ayar parçasındaki her değer son .config'te olduğu gibi duruyor mu? (merge_config -m bu denetimi yapmaz; bir bağımlılık
# eksikse Kconfig değeri sessizce düşürür.) Düşenler ayar-eksik.txt'ye yazılır ve ekrana basılır; derleme durmaz.
: > "$WORK/ayar-eksik.txt"
grep -E '^(CONFIG_|# CONFIG_)' "$PARCA" | while IFS= read -r l; do
  grep -qxF "$l" .config && continue
  ad=$(echo "$l" | sed -E 's/^# //; s/[= ].*//')
  echo "istenen: $l | son: $(grep -E "^(# )?$ad[= ]" .config || echo 'yok (bu sürümde seçenek yok)')" >> "$WORK/ayar-eksik.txt"
done
if [ -s "$WORK/ayar-eksik.txt" ]; then
  echo "UYARI: ayar parçasındaki şu değerler son .config'e girmedi (bağımlılık eksik):" >&2; cat "$WORK/ayar-eksik.txt" >&2
else
  echo "ayar parçası: tüm değerler son .config'te"
fi

export KBUILD_BUILD_USER=angora KBUILD_BUILD_HOST=angoraos.org KDEB_PKGVERSION="$VER-$REV"
DURUM=0
time make -j"$(nproc)" bindeb-pkg LOCALVERSION= > "$WORK/derleme.log" 2>&1 || DURUM=$?
grep -E "^dpkg-deb|: error:|Error [0-9]" "$WORK/derleme.log" || true
[ "$DURUM" = 0 ] || { echo "HATA: çekirdek derlenemedi (çıkış $DURUM), ayrıntı: $WORK/derleme.log" >&2; exit 1; }
ls -la "$WORK"/*_"$VER-$REV"_*.deb
# Secure Boot: çekirdek AngoraOS anahtarıyla imzalanır (Secure Boot açık bilgisayarlarda açılsın; kapatmak gerekmez).
# İmzalı paket bir sonraki revizyonla aynı dizine yazılır; yayına o konur.
GA="$(cd "$HERE/../build/lxc" && pwd)/guvenli-acilis.sh"
if [ -f /root/iso/anahtar/guvenli-acilis/angora-sb.key ] && [ -f "$GA" ]; then
  for d in "$WORK"/linux-image-*_"$VER-$REV"_*.deb; do
    [ -f "$d" ] && case "$d" in *-dbg_*) ;; *) bash "$GA" cekirdek "$d" ;; esac
  done
else
  echo "UYARI: Güvenli Önyükleme anahtarı yok; çekirdek imzasız (Secure Boot açık bilgisayarlarda açılmaz)" >&2
fi
# Üst paket: kurulu sistemler çekirdek adı değişse de (mark6 → mark10, 7.3.4 → 7.3.8) apt ile yenisine geçsin
bash "$HERE/ust-paket.sh" "$WORK" "$REV"
