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
# Büyük, kendi içinde kapalı klasörler (Flatpak: Heroic + çalışma ortamları; 32 bit kitaplıklar: Steam/Proton;
# ONLYOFFICE) ayrı katmana girer: ISO9660 tek dosya sınırı 4 GiB ve ana kalıp 0.10.3'te bunlarla 5,7 GB oluyordu
# (yalnız Flatpak ve i386 çıkınca 4088 MB, sınırın 7 MB altı: pay için ONLYOFFICE de katmanda). Katman yama-ek.squashfs adını
# taşır: canlı oturumda live-boot onu ana kalıbın üstüne bindirir ("yama-" > "filesystem"), kurulum programı
# (angora-kur, yamalari_uygula) hedefe açar. Kurulan sistem tek kalıpla aynıdır.
EK_KAT=(); for d in var/lib/flatpak usr/lib/i386-linux-gnu opt/onlyoffice; do [ -d "$R/$d" ] && EK_KAT+=("$d"); done
mksquashfs $R $W/live/filesystem.squashfs -comp zstd -Xcompression-level 19 -b 1M -noappend -quiet -wildcards \
  -e "proc/*" "sys/*" "dev/*" "run/*" "tmp/*" "var/cache/apt/archives/*.deb" "var/cache/apt/*.bin" \
  ${EK_KAT[@]+"${EK_KAT[@]}"} >/dev/null
if [ ${#EK_KAT[@]} -gt 0 ]; then
  K=$(mktemp -d /root/iso/out/ek-kat.XXXX)
  for d in "${EK_KAT[@]}"; do mkdir -p "$K/$(dirname "$d")"; cp -a --reflink=auto "$R/$d" "$K/$(dirname "$d")/"; done
  # Katmanın kökü ve ara klasörleri (var, var/lib, usr, usr/lib, opt) kalıptakilerle AYNI izin/sahip/zamanı taşımalı:
  # kurulum katmanı unsquashfs -f ile hedefe açar ve bu klasörlerin özniteliklerini hedefe yazar. mktemp -d'nin 0700'ü
  # kurulan sistemin kökünü 0700 yapmıştı (0.10.3 VM sınaması: dbus, sddm, earlyoom açılmadı, ekran siyah kaldı).
  for y in . $(cd "$K" && for d in "${EK_KAT[@]}"; do p=$(dirname "$d"); while [ "$p" != . ]; do echo "$p"; p=$(dirname "$p"); done; done | sort -u); do
    chmod --reference="$R/$y" "$K/$y"; chown --reference="$R/$y" "$K/$y"; touch -r "$R/$y" "$K/$y"
  done
  mksquashfs "$K" $W/live/yama-ek.squashfs -comp zstd -Xcompression-level 19 -b 1M -noappend -quiet >/dev/null
  rm -rf "$K"
fi
# ISO9660 tek dosya sınırı 4 GiB; aşılırsa grub-mkrescue sessizce düşüyordu.
for f in $W/live/*.squashfs; do
  BOY=$(stat -c %s "$f")
  if [ "$BOY" -ge 4294967295 ]; then echo "yenile: ${f##*/} $((BOY/1048576)) MB, 4 GiB sınırını aşıyor" >&2; exit 1; fi
  echo "yenile: ${f##*/} $((BOY/1048576)) MB" >&2
done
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
# Dikte modelleri (whisper) squashfs'e girmez: ISO'da /live/modeller/ altında ayrı dosyalar (4 GiB sınırı)
bash /root/iso/repo/distro/modeller/iso-modeller.sh "$W"
bash /root/iso/repo/distro/build/lxc/iso-yaz.sh "$W" "$ISO"
ls -la $ISO
