#!/bin/bash
# AngoraOS Server ISO'su: BIOS + UEFI (Secure Boot açık sunucular dahil). Masaüstündeki distro/build/lxc/iso-yaz.sh'ın
# sunucu sürümü: menü metin kipinde, seri konsol (IPMI/SOL) açık, açılış ekranı (Plymouth) yok.
# Secure Boot zinciri ve anahtar masaüstüyle AYNI (guvenli-acilis.sh; anahtar /root/iso/anahtar, salt okunur):
# bir bilgisayara bir kez kaydedilen AngoraOS anahtarı hem masaüstünü hem sunucuyu açar.
#   BASLIK="AngoraOS Server 0.8 (Mark8)" iso-yaz.sh W ISO
set -euo pipefail
W="${1:?çalışma dizini}"; ISO="${2:?çıktı ISO}"
DEPO="$(cd "$(dirname "$0")/../.." && pwd)"
bash "$(dirname "${BASH_SOURCE[0]}")/../build/acilis-denetim.sh" >&2   # menü kuralı bozuksa derleme durur
GA="$DEPO/distro/build/lxc/guvenli-acilis.sh"
BASLIK=${BASLIK:-AngoraOS Server}
EFI_IMG="$(dirname "$ISO")/efi-sb.img"
KONSOL="console=tty0 console=ttyS0,115200n8"
PARAM="boot=live components quiet loglevel=3 locales=tr_TR.UTF-8 keyboard-layouts=tr"
SB=0
if [ -f /root/iso/anahtar/guvenli-acilis/angora-sb.key ]; then
  bash "$GA" vmlinuz "$W/live/vmlinuz"
  bash "$GA" efi "$W" "$EFI_IMG"
  echo "$BASLIK amd64" > "$W/.disk/info"
  SB=1
fi
# Seri konsol varsa menü oraya da yazılır; yoksa yalnız ekran
cat > "$W/boot/grub/grub.cfg" <<EOF
# Menü gizli (Esc açar); bkz. distro/build/acilis-denetim.sh
set timeout_style=hidden
set timeout=2
set default=0
insmod all_video
if serial --unit=0 --speed=115200; then
  terminal_input console serial
  terminal_output console serial
fi
function guvenli_acilis_anahtari {
  clear
  echo "Bu sunucuda Guvenli Onyukleme (Secure Boot) acik."
  echo "AngoraOS'u baslatmak icin imza anahtarini bir kez kaydetmeniz gerekiyor."
  echo ""
  echo "Birazdan mavi bir ekran acilir (Ingilizce). 10 saniye icinde bir tusa basin, sonra:"
  echo "  1. \"Enroll key from disk\" satirini secip Enter'a basin."
  echo "  2. ANGORA_EFI diskini, sonra EFI, angora ve angora-guvenli-acilis.der dosyasini secin."
  echo "  3. \"Continue\", sonra \"Yes\", sonra \"Reboot\" secin."
  echo ""
  echo "Hazir olunca Esc tusuna basin."
  sleep --interruptible 120
  search --no-floppy --file --set=esp /EFI/BOOT/ANGORA
  chainloader (\$esp)/EFI/BOOT/mmx64.efi
  boot
}
menuentry "$BASLIK kur" {
  if linux /live/vmlinuz $PARAM $KONSOL; then
    initrd /live/initrd.img
  else
    guvenli_acilis_anahtari
  fi
}
menuentry "$BASLIK kur (ayrintili acilis)" {
  if linux /live/vmlinuz boot=live components $KONSOL; then
    initrd /live/initrd.img
  else
    guvenli_acilis_anahtari
  fi
}
menuentry "Guvenli Onyukleme anahtarini kaydet" {
  guvenli_acilis_anahtari
}
EOF
# Menü metni düz harflerle: sunucu konsolları ve seri hatlar Türkçe yazı tipi yükleyemeyebilir.
sed -i 's/ı/i/g; s/İ/I/g; s/ş/s/g; s/Ş/S/g; s/ğ/g/g; s/Ğ/G/g; s/ü/u/g; s/Ü/U/g; s/ö/o/g; s/Ö/O/g; s/ç/c/g; s/Ç/C/g' \
  "$W/boot/grub/grub.cfg"
if [ "$SB" = 1 ]; then
  ANGORA_EFI_IMG=$EFI_IMG grub-mkrescue --xorriso="$DEPO/distro/build/lxc/xorriso-sb.sh" -o "$ISO" "$W" -- -volid ANGORA_SUNUCU 2>&1 \
    | grep -iE "error|fail|hata|xorriso-sb" >&2 || true
else
  grub-mkrescue -o "$ISO" "$W" -- -volid ANGORA_SUNUCU 2>&1 | grep -iE "error|fail|hata" >&2 || true
fi
[ -s "$ISO" ] || { echo "iso-yaz: ISO üretilemedi" >&2; exit 1; }
