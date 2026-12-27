#!/bin/bash
# Yayımlanmış son ara sürümü (X.Y.n) taşıyan yeni ISO: kök dosya sistemi YAYINDAKİ depodan yükseltilir, sonra ISO yazılır.
# Paket derlemez, sürüm/Mark sayacını artırmaz: ISO, güncelleyen kullanıcının sistemiyle aynı paketleri taşır.
# Önce yayinla.sh ile güncelleme yayımlanır, sonra:   bash /root/iso/repo/distro/build/lxc/iso-tazele.sh
set -euo pipefail
R=/root/iso/rootfs; L=/root/iso/repo/distro/build/lxc
export LC_ALL=C.UTF-8
. /root/iso/SURUM
coz() { umount -R -l $R/dev 2>/dev/null || true; for d in sys proc; do umount -l $R/$d 2>/dev/null || true; done; rm -f $R/usr/sbin/policy-rc.d; }
trap coz EXIT
for d in proc sys; do mountpoint -q $R/$d || mount --bind /$d $R/$d; done
mountpoint -q $R/dev || { mount --rbind /dev $R/dev; mount --make-rslave $R/dev; }
printf '#!/bin/sh\nexit 101\n' > $R/usr/sbin/policy-rc.d; chmod 755 $R/usr/sbin/policy-rc.d   # kurulum hizmet başlatmasın
ch() { chroot $R /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }
A=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)

echo "== yükseltme"
ch apt-get update
ch apt-get "${A[@]}" dist-upgrade
ch apt-get "${A[@]}" autoremove --purge
ch flatpak update --system -y --noninteractive || echo "UYARI: Flatpak güncellenemedi"
ch flatpak uninstall --system --unused -y --noninteractive || true
ch apt-get clean

echo "== canlı kullanıcı"
cp -rT $R/etc/skel/.config $R/home/angora/.config
ch chown -R angora:angora /home/angora

echo "== çekirdek"
YENI=$(ls $R/boot/vmlinuz-*-angora-* | sort -V | tail -1); YENI=${YENI##*/vmlinuz-}
ESKI=$(ch dpkg-query -W -f='${Package}\n' 'linux-image-*-angora-*' 'linux-headers-*-angora-*' 2>/dev/null | grep -v -- "-$YENI\$" || true)
[ -z "$ESKI" ] || ch apt-get purge -y $ESKI
bash $L/guvenli-acilis.sh moduller $R
for m in $R/lib/modules/*/updates/dkms/nvidia*.ko.xz; do
  [ -e "$m" ] || { echo "HATA: NVIDIA modülü yok"; exit 1; }
  [ -n "$(modinfo -F signer "$m")" ] || { echo "HATA: imzasız modül: $m"; exit 1; }
done
ch depmod "$YENI"
ch update-initramfs -u -k "$YENI"

echo "== denetim"
HATA=0; eksik() { echo "HATA: $*"; HATA=1; }
[ -z "$(ch dpkg --audit)" ] || eksik "yarım kalmış paket var"
[ "$(ch apt-get -s dist-upgrade | grep -c '^Inst')" = 0 ] || eksik "yükseltilmemiş paket kaldı"
# Kullanıcı ilk açılışta internetsiz de konuşabilmeli: ses, uyandırma sözcüğü, dikte ve Kuzgun kalıpta olmalı.
for f in usr/share/angora/ses/onnx/{duration_predictor,text_encoder,vector_estimator,vocoder}.onnx usr/share/angora/ses/voice_styles/F1.json \
         usr/lib/angora/vosk/libvosk.so usr/share/angora/asistan/vosk-tr usr/lib/angora/dikte/whisper-cli usr/lib/angora/dikte/ggml-small-q5_1.bin \
         usr/lib/angora/dikte/ggml-silero-v6.2.0.bin usr/lib/angora/angora-ses usr/bin/kuzgun usr/bin/irecovery \
         usr/lib/angora-drop/angora-drop usr/lib/angora/angora-usbmuxd-bekci; do
  [ -e "$R/$f" ] || [ -L "$R/$f" ] || eksik "$f yok"
done
[ -f /root/iso/modeller/whisper/ggml-large-v3-turbo-q8_0.bin ] || eksik "dikte modeli yok"
[ "$HATA" = 0 ] || exit 1
ch dpkg-query -W angora angora-masaustu angora-ses-modeli angora-dikte angora-nitrodrop gnome-console kuzgun libfprint-2-2 "linux-image-$YENI"

# Bu ISO'ya özgü izler kalmasın
rm -rf $R/var/cache/apt/*.bin $R/root/.cache $R/tmp/* ; : > $R/etc/machine-id
find $R/var/log -type f -exec truncate -s 0 {} +
sed -i "s/^BUILD_ID=.*/BUILD_ID=$(TZ=Europe/Istanbul date +%Y-%m-%d)/" $R/usr/lib/os-release
coz; trap - EXIT

echo "== ISO"
ISO=/root/iso/out/angoraos-$SURUM-mark$MARK.iso
rm -f $ISO.yeni     # eski ISO yenisi hazır olana dek durur (yayın klasörü ona sabit bağlıdır)
ISO=$ISO.yeni bash $L/yenile.sh
[ "$(stat -c %s $ISO.yeni)" -gt 3000000000 ] || { echo "HATA: ISO yazılmadı"; exit 1; }
mv -f $ISO.yeni $ISO; ln -sfn "${ISO##*/}" /root/iso/out/angoraos-son.iso
ls -la $ISO; echo "ISO-TAZELE TAMAM"
