#!/bin/bash
# grub-mkrescue --xorriso=bu-dosya: grub-mkrescue'nun ürettiği imzasız EFI açılış görüntüsü (efi.img) yerine
# Secure Boot açılış bölümü konur (ANGORA_EFI_IMG; bkz. guvenli-acilis.sh efi). BIOS açılışı aynen kalır.
for a in "$@"; do
  case "$a" in -help|--help|-version|--version) exec xorriso "$@" ;; esac
done
if [ -n "${ANGORA_EFI_IMG:-}" ]; then
  [ -f "$ANGORA_EFI_IMG" ] || { echo "xorriso-sb: $ANGORA_EFI_IMG yok" >&2; exit 1; }
  bulundu=0
  for a in "$@"; do
    case "$a" in
      */grub.*) if [ -d "$a" ] && [ -f "$a/efi.img" ]; then cp "$ANGORA_EFI_IMG" "$a/efi.img"; bulundu=1; fi ;;
    esac
  done
  [ "$bulundu" = 1 ] || { echo "xorriso-sb: grub-mkrescue'nun efi.img'i bulunamadı" >&2; exit 1; }
fi
exec xorriso "$@"
