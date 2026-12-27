#!/usr/bin/env bash
# AngoraOS Server ailesinin paketleri (distro/paket/paketle.sh ile aynı kurallar: aynı depo, aynı imza, aynı kanal).
#
#   angora-sunucu       Server: konsol ekranı (angora-dcui), sistem ayarları + paketler/sunucu.liste bağımlılıkları
#   angora-sunucu-web   isteğe bağlı web yönetimi (Cockpit, paketler/web.liste)
#   angora-hipervizor   Hypervisor: angora-sunucu + angora-sunucu-web + KVM/QEMU/libvirt (paketler/hipervizor.liste)
#   angora-sunucu-kur   metin kipinde kurucu (yalnız kurulum ISO'sunun canlı ortamında)
#
# Dosyalar /usr/share/angora/sunucu altına gelir; postinst sistem/kur-sunucu.sh'ı "kur-sunucu.sh / <profil>" olarak
# çalıştırır. ISO derlemesi (derle.sh) aynı paketleri kurar: ISO ile güncelleme tek yoldan geçer.
#
# Kullanım: paketle.sh <sürüm> <çıktı_dizini>     stdout: üretilen .deb yolları (her satıra bir)
# Yayın: üretilen .deb'ler distro/build/lxc/yayinla.sh --ek ile aynı imzalı depoya (deneme → kararli) girer.
set -euo pipefail
V="${1:?sürüm gerekli (ör. 0.8.0)}"
OUT="${2:?çıktı dizini gerekli}"
DEPO="$(cd "$(dirname "$0")/../.." && pwd)"
S="$DEPO/distro/sunucu"
K=usr/share/angora/sunucu
BAKIM="Angora GNU/Linux <merhaba@angora.org.tr>"
IS="$(mktemp -d)"
trap 'rm -rf "$IS"' EXIT
mkdir -p "$OUT"
export LC_ALL=C.UTF-8
log() { echo "paketle-sunucu: $*" >&2; }

# liste DOSYA → "a, b, c" (yorumlar ve boş satırlar atılır)
liste() { sed 's/#.*//; s/[[:space:]]\+$//; /^[[:space:]]*$/d' "$1" | tr -d ' ' | paste -sd, - | sed 's/,/, /g'; }

# paket AD MİMARİ "Depends" "Kısa" "Uzun"   (kök: $IS/AD) — distro/paket/paketle.sh'taki paket() ile aynı biçim
paket() {
  local ad="$1" mimari="$2" bag="$3" kisa="$4" uzun="$5" kok="$IS/$1"
  mkdir -p "$kok/DEBIAN" "$kok/usr/share/doc/$ad"
  install -m644 "$DEPO/LICENSE" "$kok/usr/share/doc/$ad/copyright"
  find "$kok" -name __pycache__ -prune -exec rm -rf {} +
  chmod -R u+rwX,go+rX,go-w "$kok"
  find "$kok" -path "$kok/DEBIAN" -prune -o -type d -exec chmod 755 {} +
  {
    echo "Package: $ad"
    echo "Version: $V"
    echo "Architecture: $mimari"
    echo "Maintainer: $BAKIM"
    echo "Installed-Size: $(du -sk --exclude=DEBIAN "$kok" | cut -f1)"
    [ -n "$bag" ] && echo "Depends: $bag"
    echo "Section: admin"
    echo "Priority: optional"
    echo "Homepage: https://angora.org.tr"
    echo "Description: $kisa"
    printf '%s\n' "$uzun" | fold -s -w 78 | sed 's/^/ /; s/^ $/ ./'
  } > "$kok/DEBIAN/control"
  rm -f "$OUT/${ad}_"*.deb
  dpkg-deb --root-owner-group -Zxz --build "$kok" "$OUT/${ad}_${V}_$mimari.deb" >/dev/null
  log "$ad $V hazır ($(du -h "$OUT/${ad}_${V}_$mimari.deb" | cut -f1))"
  echo "$OUT/${ad}_${V}_$mimari.deb"
}

postinst() {  # postinst PAKET PROFİL
  cat > "$IS/$1/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = configure ]; then
  bash /$K/sistem/kur-sunucu.sh / $2
  systemctl daemon-reload >/dev/null 2>&1 || true
fi
exit 0
EOF
  chmod 755 "$IS/$1/DEBIAN/postinst"
}

# ── angora-sunucu ─────────────────────────────────────────────────
A="$IS/angora-sunucu/$K"
mkdir -p "$A/sistem" "$A/dcui" "$IS/angora-sunucu/DEBIAN"
install -m755 "$S/sistem/kur-sunucu.sh" "$A/sistem/"
install -m755 "$S/dcui/angora-dcui" "$A/dcui/"
install -m644 "$S/dcui/angora-dcui.service" "$A/dcui/"
postinst angora-sunucu sunucu
paket angora-sunucu all "angora-archive-keyring, $(liste "$S/paketler/sunucu.liste")" \
  "AngoraOS Server" \
  "Ekransız sunucu: konsol ekranı (makine adı, IP, yönetim adresi; ağ, parola, yeniden başlatma), SSH, kendiliğinden güvenlik güncellemeleri, bulut kalıpları için cloud-init. Ubuntu Server benzeri, Angora GNU/Linux tabanlı."

# ── angora-sunucu-web ─────────────────────────────────────────────
mkdir -p "$IS/angora-sunucu-web"
paket angora-sunucu-web all "angora-sunucu (>= $V), $(liste "$S/paketler/web.liste")" \
  "AngoraOS Server web yönetimi" \
  "Sunucuyu web tarayıcısından yönetmek için Cockpit (Server'da https://<ip>:9090, Hypervisor'da :8006)."

# ── angora-hipervizor ─────────────────────────────────────────────
mkdir -p "$IS/angora-hipervizor/DEBIAN"
postinst angora-hipervizor hipervizor
paket angora-hipervizor all "angora-sunucu (>= $V), angora-sunucu-web (>= $V), $(liste "$S/paketler/hipervizor.liste")" \
  "AngoraOS Hypervisor" \
  "Sanallaştırma sunucusu: KVM/QEMU sanal makineler (UEFI, sanal TPM), köprü ağ, LVM-thin depolama ve https://<ip>:8006 web yönetimi. Konsol ekranı yönetim adresini gösterir."

# ── angora-sunucu-kur ─────────────────────────────────────────────
mkdir -p "$IS/angora-sunucu-kur/$K/kur"
install -m755 "$S/kur/angora-sunucu-kur" "$IS/angora-sunucu-kur/$K/kur/"
install -m644 "$S/kur/angora-sunucu-kur.service" "$IS/angora-sunucu-kur/$K/kur/"
mkdir -p "$IS/angora-sunucu-kur/DEBIAN"
postinst angora-sunucu-kur sunucu
paket angora-sunucu-kur all "angora-sunucu (>= $V), $(liste "$S/paketler/canli.liste")" \
  "AngoraOS Server kurucusu (canlı ortam)" \
  "Kurulum ISO'sunda tty1'de açılan metin kipindeki kurucu. Kurulan sistemde bulunmaz."
