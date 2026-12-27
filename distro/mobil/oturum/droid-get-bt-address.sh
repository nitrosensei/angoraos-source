#!/bin/sh
# bluebinder_post.sh bu betiği çağırır: /var/lib/bluetooth/board-address yoksa yazar.
# Sıra (aygıttan bağımsız):
#   1. Android özelliği ro.bt.bdaddr_path'in gösterdiği dosya (çoğu Qualcomm/Halium aygıtı) ya da
#      persist.vendor.service.bdroid.bdaddr / ro.boot.btmacaddr özelliği
#   2. MediaTek NVRAM'deki BT_Addr (ikili, 6 bayt; fabrikada boş: 00:00:46:00:00:01)
#   3. Hiçbiri yoksa makine kimliğinden kalıcı, yerel yönetimli bir adres
set -u
H=/var/lib/bluetooth/board-address
[ -s "$H" ] && exit 0
mkdir -p /var/lib/bluetooth
adres=""
gecerli() {
  case "$1" in ""|00:00:46:00:00:01|00:00:00:00:00:00|ff:ff:ff:ff:ff:ff|FF:FF:FF:FF:FF:FF) return 1 ;; esac
  echo "$1" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'
}
if command -v getprop >/dev/null 2>&1; then
  p=$(getprop ro.bt.bdaddr_path 2>/dev/null)
  if [ -n "$p" ] && [ -r "$p" ]; then
    a=$(head -c 17 "$p" 2>/dev/null)
    gecerli "$a" && adres=$a
  fi
  for o in persist.vendor.service.bdroid.bdaddr persist.service.bdroid.bdaddr ro.boot.btmacaddr; do
    [ -z "$adres" ] || break
    a=$(getprop "$o" 2>/dev/null)
    gecerli "$a" && adres=$a
  done
fi
if [ -z "$adres" ]; then
  for f in /mnt/vendor/nvdata/APCFG/APRDEB/BT_Addr /vendor/nvdata/APCFG/APRDEB/BT_Addr; do
    [ -r "$f" ] || continue
    a=$(od -An -tx1 -N6 "$f" | tr -s ' ' | sed 's/^ //; s/ $//; s/ /:/g')
    gecerli "$a" && { adres=$a; break; }
  done
fi
if [ -z "$adres" ]; then
  k=$(cat /etc/machine-id 2>/dev/null || cat /proc/sys/kernel/random/boot_id)
  o=$(printf '%s-angora-bt' "$k" | sha256sum | cut -c1-10 | sed 's/../&:/g; s/:$//')
  adres="02:$o"    # 02: yerel yönetimli, tekil yayın
fi
echo "$adres" | tr a-f A-F > "$H"
chmod 644 "$H"
