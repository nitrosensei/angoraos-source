#!/bin/bash
# ISO çalışma dizininden (W) açılabilir ISO yazar: BIOS + UEFI (Secure Boot açık bilgisayarlar dahil).
#   iso-yaz.sh W ISO       (yenile.sh tam derlemede; yama ISO'sunda da yama katmanı W/live'a konduktan sonra)
set -e
W="${1:?çalışma dizini}"; ISO="${2:?çıktı ISO}"
# ── Güvenli Önyükleme (Secure Boot açık bilgisayarlar; kapatmak gerekmez) ──
# UEFI açılışı: shim (Microsoft imzalı) → Debian imzalı GRUB → AngoraOS anahtarıyla imzalı çekirdek.
# Anahtar bu bilgisayarda kayıtlı değilse GRUB çekirdeği yükleyemez; menü girdisi anahtar kayıt ekranını açar.
GA=/root/iso/repo/distro/build/lxc/guvenli-acilis.sh
EFI_IMG=""
if [ -f /root/iso/anahtar/guvenli-acilis/angora-sb.key ]; then
  bash "$GA" vmlinuz "$W/live/vmlinuz"
  bash "$GA" efi "$W" /root/iso/out/efi-sb.img
  EFI_IMG=/root/iso/out/efi-sb.img
  BASLIK=$(sed -n 's/^menuentry "\(AngoraOS [0-9.]* (Mark[0-9]*)\)".*/\1/p' "$W/boot/grub/grub.cfg" | head -1)
  BASLIK=${BASLIK:-AngoraOS}
  PARAM="boot=live components quiet splash loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 fbcon=nodefer locales=tr_TR.UTF-8 keyboard-layouts=tr"
  mkdir -p "$W/boot/grub/themes/angora" "$W/boot/grub/fonts"
  TEMA=/root/iso/repo/distro/sistem/grub
  cp -r $TEMA/icons $TEMA/*.png $TEMA/*.pf2 $TEMA/theme.txt "$W/boot/grub/themes/angora/"
  cp /usr/share/grub/unicode.pf2 "$W/boot/grub/fonts/unicode.pf2"
  cat > "$W/boot/grub/grub.cfg" <<EOF
set timeout_style=hidden
set timeout=1
set default=0
insmod all_video
set gfxpayload=keep
# Açılırken Esc'ye basınca görünen menü (kurulu sistemdekiyle aynı tema). Grafik açılamazsa düz yazı menüsü kalır.
set gfxmode=auto
set gfxterm_font=unicode
if loadfont (\$root)/boot/grub/fonts/unicode.pf2; then
  insmod gfxterm
  insmod gfxmenu
  insmod png
  if terminal_output gfxterm; then
    for y in regular-15 regular-20 semibold-20; do loadfont (\$root)/boot/grub/themes/angora/inter-\$y.pf2; done
    set theme=(\$root)/boot/grub/themes/angora/theme.txt
  fi
fi
# Güvenli Önyükleme açık ve AngoraOS anahtarı bu bilgisayarda kayıtlı değilse çekirdeğin imzası tanınmaz: anahtar
# kayıt ekranı (MokManager) açılır. Bir kez yapılır; Secure Boot, BitLocker ve Windows'a dokunulmaz.
function guvenli_acilis_anahtari {
  # Türkçe harfler yalnız grafik terminalde (yazı tipi yüklenince) görünür; açılamazsa düz harflerle yazılır,
  # böylece metin hiçbir bilgisayarda harf eksik çıkmaz.
  set gfxmode=auto
  set tr=0
  # GRUB betik dilinde || ve && yok: kullanılırsa fonksiyonun tamamı tanımsız kalır ("can't find command")
  set yazi=0
  if loadfont \$prefix/fonts/unicode.pf2; then set yazi=1
  elif loadfont (\$root)/boot/grub/fonts/unicode.pf2; then set yazi=1
  elif loadfont unicode; then set yazi=1; fi
  if [ "\$yazi" = 1 ]; then
    insmod gfxterm
    if terminal_output gfxterm; then set tr=1; fi
  fi
  clear
  if [ "\$tr" = 1 ]; then
    echo "Bu bilgisayarda Güvenli Önyükleme (Secure Boot) açık."
    echo "AngoraOS'u başlatmak için imza anahtarını bu bilgisayara bir kez kaydetmeniz gerekiyor."
    echo "Secure Boot, BitLocker ve Windows olduğu gibi kalır."
    echo ""
    echo "Birazdan mavi bir ekran açılır (İngilizce). 10 saniye içinde herhangi bir tuşa basın, sonra:"
    echo "  1. \"Enroll key from disk\" satırını seçip Enter'a basın."
    echo "  2. ANGORA_EFI diskini, sonra EFI, angora ve angora-guvenli-acilis.der dosyasını seçin."
    echo "  3. \"Continue\", sonra \"Yes\", sonra \"Reboot\" seçin."
    echo ""
    echo "Bilgisayar yeniden başlayınca AngoraOS açılır."
    echo "Süreyi kaçırırsanız menüden \"Güvenli Önyükleme anahtarını kaydet\" seçin."
    echo ""
    echo "Hazır olunca Esc tuşuna basın."
  else
    echo "Bu bilgisayarda Guvenli Onyukleme (Secure Boot) acik."
    echo "AngoraOS'u baslatmak icin imza anahtarini bu bilgisayara bir kez kaydetmeniz gerekiyor."
    echo "Secure Boot, BitLocker ve Windows oldugu gibi kalir."
    echo ""
    echo "Birazdan mavi bir ekran acilir (Ingilizce). 10 saniye icinde herhangi bir tusa basin, sonra:"
    echo "  1. \"Enroll key from disk\" satirini secip Enter'a basin."
    echo "  2. ANGORA_EFI diskini, sonra EFI, angora ve angora-guvenli-acilis.der dosyasini secin."
    echo "  3. \"Continue\", sonra \"Yes\", sonra \"Reboot\" secin."
    echo ""
    echo "Bilgisayar yeniden baslayinca AngoraOS acilir."
    echo "Sureyi kacirirsaniz menuden \"Guvenli Onyukleme anahtarini kaydet\" secin."
    echo ""
    echo "Hazir olunca Esc tusuna basin."
  fi
  sleep --interruptible 120
  search --no-floppy --file --set=esp /EFI/BOOT/ANGORA
  chainloader (\$esp)/EFI/BOOT/mmx64.efi
  boot
}
menuentry "$BASLIK" --class angoraos {
  if linux /live/vmlinuz $PARAM; then
    initrd /live/initrd.img
  else
    guvenli_acilis_anahtari
  fi
}
menuentry "$BASLIK (ayrıntılı açılış)" --class advanced {
  if linux /live/vmlinuz boot=live components; then
    initrd /live/initrd.img
  else
    guvenli_acilis_anahtari
  fi
}
menuentry "Güvenli Önyükleme anahtarını kaydet" --class efi {
  guvenli_acilis_anahtari
}
EOF
fi
cp "/root/iso/repo/distro/build/windows/AngoraOS için yer aç.cmd" "$W/" 2>/dev/null || true   # BitLocker'lı Windows: yer Windows'ta açılır
if [ -n "$EFI_IMG" ]; then
  ANGORA_EFI_IMG=$EFI_IMG grub-mkrescue --xorriso=/root/iso/repo/distro/build/lxc/xorriso-sb.sh -o $ISO $W -- -volid ANGORAOS 2>&1 | grep -iE "error|fail|hata|xorriso-sb" >&2 || true
else
  grub-mkrescue -o $ISO $W -- -volid ANGORAOS 2>&1 | grep -iE "error|fail|hata" >&2 || true
fi
