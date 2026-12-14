#!/bin/bash
# rootfs → squashfs → ISO. (derleme kapsayıcısı: /root/iso/yenile.sh; kaynağı depoda distro/build/lxc/)
set -e
R=/root/iso/rootfs; W=/root/iso/out/iso-work; ISO=${ISO:-/root/iso/out/angoraos-son.iso}
# Önce bağlı kalmış proc/sys/dev/run'ı çöz; bağlıyken içini silmek LXC'nin kendi /dev aygıtlarını siler.
for d in dev/pts dev sys proc run; do
  if mountpoint -q "$R/$d"; then umount -l "$R/$d"; fi
done
for d in proc sys dev run; do
  if mountpoint -q "$R/$d" || [ -n "$(findmnt -rn -o TARGET | grep -F "$R/$d/")" ]; then
    echo "yenile: $R/$d hâlâ bağlı, temizlik atlandı" >&2; continue
  fi
  find "$R/$d" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
done
# Eski ISO'ya sonradan eklenen güncelleme katmanları (yama-*.squashfs, bkz. distro/build/lxc/yama.sh) tam derlemede
# ISO'ya girmez: rootfs zaten günceldir, katman kalırsa eski dosyaları yeni kalıbın üstüne bindirirdi.
rm -f "$W"/live/yama-*.squashfs "$W"/live/filesystem.module
# apt önbelleği (indirilmiş .deb'ler) ISO'ya girmez: Mark4'te 1,9 GB şişirip 4 GB sınırını aşmıştı.
mksquashfs $R $W/live/filesystem.squashfs -comp zstd -Xcompression-level 6 -noappend -quiet -wildcards \
  -e "proc/*" "sys/*" "dev/*" "run/*" "tmp/*" "var/cache/apt/archives/*.deb" "var/cache/apt/*.bin" >/dev/null
# ISO9660 tek dosya sınırı 4 GiB; aşılırsa grub-mkrescue sessizce düşüyordu.
BOY=$(stat -c %s $W/live/filesystem.squashfs)
if [ "$BOY" -ge 4294967295 ]; then echo "yenile: filesystem.squashfs $((BOY/1048576)) MB, 4 GiB sınırını aşıyor" >&2; exit 1; fi
# Canlı açılış çekirdeği ve initrd her derlemede rootfs'ten alınır. Mark4'te bu adım yoktu: ISO 8 Kasım'ın eski
# çekirdeğiyle açılıyor, squashfs'teki modüller ise yeni çekirdeğe aitti (btrfs/ext4/vfat ikisinde de yoktu) →
# kurulum "Dosya sistemleri oluşturuluyor" adımında mount hatası verdi.
K=$(ls "$R"/boot/vmlinuz-* 2>/dev/null | sort -V | tail -1)
[ -n "$K" ] || { echo "yenile: $R/boot içinde çekirdek yok" >&2; exit 1; }
KS=${K##*/vmlinuz-}
[ -f "$R/boot/initrd.img-$KS" ] || { echo "yenile: initrd.img-$KS yok" >&2; exit 1; }
[ -d "$R/lib/modules/$KS" ] || { echo "yenile: $R/lib/modules/$KS yok (çekirdek ile modüller uyuşmuyor)" >&2; exit 1; }
[ "$R/boot/initrd.img-$KS" -nt "$K" ] || echo "yenile: UYARI initrd.img-$KS çekirdekten eski; update-initramfs çalıştırın" >&2
cp "$K" "$W/live/vmlinuz"
cp "$R/boot/initrd.img-$KS" "$W/live/initrd.img"
# Dikte modelleri (whisper, ~4 GB) squashfs'e girmez: ISO'da /live/modeller/ altında ayrı dosyalar (4 GiB sınırı)
bash /root/iso/repo/distro/modeller/iso-modeller.sh "$W"
bash /root/iso/repo/distro/build/lxc/iso-yaz.sh "$W" "$ISO"
ls -la $ISO
