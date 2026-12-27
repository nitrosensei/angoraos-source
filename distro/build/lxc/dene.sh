set -e
R=/root/iso/rootfs
bash /root/iso/repo/desktop/kur.sh $R
# NitroDrop Linux hizmeti (ikili LXC'de /root/nitrodrop/angora-drop; kaynak ecosystem/nitrodrop)
[ -x /root/nitrodrop/angora-drop ] && bash /root/iso/repo/ecosystem/nitrodrop/packaging/linux/kur-angora.sh /root/nitrodrop/angora-drop $R
cp -rT $R/etc/skel/.config $R/home/angora/.config
mkdir -p $R/home/angora/Şablonlar && cp -r $R/etc/skel/Şablonlar/. $R/home/angora/Şablonlar/
for d in Resimler Müzik Videolar Genel; do mkdir -p "$R/home/angora/$d"; done
chroot $R chown -R angora:angora /home/angora
# Her derlemede sürüm ve Mark +1 (sayaç: /root/iso/SURUM)
read SURUM MARK < <(bash /root/iso/repo/distro/build/surum.sh $R /root/iso/out/iso-work)
echo "SURUM=$SURUM MARK=$MARK"
# Angora paketleri ($SURUM.0): derlenir, yerel güncelleme deposuna (kararlı + deneme) imzalı eklenir ve rootfs'e dpkg
# ile kurulur (postinst aynı kur.sh'ı "kur.sh /" olarak çalıştırır). Kurulan sistem paketleri tanır, sonraki
# güncellemeler apt ile gelir. Sunucuya gönderim ayrı: Windows'ta  bash distro/build/yayinla.sh --yalniz-gonder [--iso]
# Kendi derlediğimiz diğer paketler de depoya (--ek) ve rootfs'e girer:
#   Mark6 çekirdeği (+ angora-cekirdek üst paketi): /root/k içindeki en yeni imzalı linux-image (-dbg hariç) ve en yeni linux-headers (NVIDIA dkms için)
#   scx (oyun hızlandırıcı, distro/paket/scx/derle.sh): /root/scx/angora-scx_*.deb
#   libfprint (distro/paket/libfprint/derle.sh): zaten depoda
son() { ls -t $1 2>/dev/null | grep -v -- '-dbg_' | head -1; }
OZEL=()
for d in "$(son '/root/k/linux-image-*-angora-mark[0-9]*_*_amd64.deb')" "$(son '/root/k/linux-headers-*-angora-mark[0-9]*_*_amd64.deb')" \
         "$(son '/root/scx/angora-scx_*_amd64.deb')" "$(son '/root/k/angora-cekirdek_*_amd64.deb')" \
         "$(son '/root/iso/kuzgun/kuzgun_*_amd64.deb')"; do
  [ -n "$d" ] && OZEL+=("$d")
done
# Oyun paketi (Steam, umu/Proton, Lutris, GameMode, MangoHud, Gamescope, 32 bit sürücüler) + Heroic (Flathub, sistem).
# Vaşak ve oyunsuz kalıp: ANGORA_OYUN=0. Paketle gelen angora-oyun üst paketi aşağıda bu kurulumun üstüne oturur.
if [ "${ANGORA_OYUN:-1}" = 1 ]; then
  for d in proc sys; do mountpoint -q $R/$d || mount --bind /$d $R/$d; done
  mountpoint -q $R/dev || { mount --rbind /dev $R/dev; mount --make-rslave $R/dev; }
  bash /root/iso/repo/desktop/bin/angora-oyun-paketi kur $R
  chroot $R flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  chroot $R flatpak install --system -y --noninteractive flathub com.heroicgameslauncher.hgl
  umount -R -l $R/dev 2>/dev/null || true; for d in sys proc; do umount -l $R/$d 2>/dev/null || true; done
fi
bash /root/iso/repo/distro/build/lxc/yayinla.sh --kanal kararli --rootfs $R --yuklemeden ${OZEL[@]+--ek "${OZEL[@]}"}
# rootfs'e apt ile kurulur (dpkg -i değil): bağımlılıkları da çeker (gir1.2-fprint-2.0 → gir1.2-gusb-1.0 gibi).
# Çekirdek kurulumu initramfs'i ve NVIDIA dkms modülünü yeniden üretir; bunun için proc/sys/dev bağlanır.
FP=$(ls /root/iso/depo/pool/main/libf/libfprint/libfprint-2-2_*.deb /root/iso/depo/pool/main/libf/libfprint/gir1.2-fprint-2.0_*.deb 2>/dev/null || true)
mkdir -p $R/tmp/ozel && cp $FP ${OZEL[@]+"${OZEL[@]}"} $R/tmp/ozel/
coz() { umount -R -l $R/dev 2>/dev/null || true; for d in sys proc; do umount -l $R/$d 2>/dev/null || true; done; rm -rf $R/tmp/ozel; }
trap coz EXIT
for d in proc sys; do mountpoint -q $R/$d || mount --bind /$d $R/$d; done
mountpoint -q $R/dev || { mount --rbind /dev $R/dev; mount --make-rslave $R/dev; }
# Dosya adları dışarıda açılır (chroot içindeki /tmp/ozel, dışarıda $R/tmp/ozel)
IC=(); for f in $R/tmp/ozel/*.deb; do IC+=("/tmp/ozel/${f##*/}"); done
chroot $R env DEBIAN_FRONTEND=noninteractive apt-get install -y --allow-downgrades "${IC[@]}" >/dev/null
# ISO'da yalnız en yeni Angora çekirdeği kalır: eski çekirdekler (ve onlar için derlenen NVIDIA modülleri) squashfs'i
# ISO9660'ın 4 GiB tek dosya sınırına yaklaştırıyor. Kurulu sistemlerde eski çekirdek açılış menüsünde yedek olarak durur.
YENI=$(ls $R/boot/vmlinuz-*-angora-* | sort -V | tail -1); YENI=${YENI##*/vmlinuz-}
ESKI=$(chroot $R dpkg-query -W -f='${Package}\n' 'linux-image-*-angora-*' 'linux-headers-*-angora-*' 2>/dev/null | grep -v -- "-$YENI\$" || true)
if [ -n "$ESKI" ]; then
  echo "eski çekirdekler kalıptan çıkarılıyor: $(echo $ESKI)"
  chroot $R env DEBIAN_FRONTEND=noninteractive apt-get purge -y $ESKI >/dev/null
fi
coz; trap - EXIT
# NVIDIA modülleri: DKMS chroot içinde imzalamaz; imzasız modül Güvenli Önyükleme açık bilgisayarda yüklenmez (0.10 ISO'su
# böyle çıktı, RTX kartlar sürücüsüz kaldı). İmzasız modülle ISO üretilmez.
if [ -f /root/iso/anahtar/guvenli-acilis/angora-sb.key ]; then
  bash /root/iso/repo/distro/build/lxc/guvenli-acilis.sh moduller $R
  for m in $R/lib/modules/*/updates/dkms/nvidia*.ko.xz; do
    [ -e "$m" ] || continue
    [ -n "$(modinfo -F signer "$m")" ] || { echo "HATA: imzasız modül: $m"; exit 1; }
  done
fi
ISO=/root/iso/out/angoraos-$SURUM-mark$MARK.iso bash /root/iso/yenile.sh >/dev/null
ln -sfn angoraos-$SURUM-mark$MARK.iso /root/iso/out/angoraos-son.iso
ls -la /root/iso/out/angoraos-$SURUM-mark$MARK.iso
