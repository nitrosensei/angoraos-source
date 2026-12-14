#!/bin/bash
# AngoraOS Server kurulum ISO'su (Server + Hypervisor tek ISO'da; ürün kurulumda seçilir). derleme kapsayıcısı, kök:
#   bash /root/sunucu/repo/distro/sunucu/derle.sh
# Çalışma dizini /root/sunucu (SUNUCU=... ile değişir). Masaüstü hattına (/root/iso, /root/k, /root/scx) YAZMAZ:
#   - Mark çekirdeği /root/k'dan salt okunur alınır (en yeni imzalı linux-image, -dbg hariç)
#   - Secure Boot anahtarı /root/iso/anahtar'dan salt okunur kullanılır (guvenli-acilis.sh)
#   - Sürüm, masaüstünün son derlemesinden okunur (/root/iso/SURUM); sunucunun kendi derleme sayacı /root/sunucu/SAYAC
# Adımlar: kök dosya sistemi (mmdebstrap) → Mark çekirdeği + Angora paketleri → canlı ortam → squashfs → ISO (BIOS + UEFI/SB)
set -euo pipefail
SUNUCU=${SUNUCU:-/root/sunucu}
DEPO="$(cd "$(dirname "$0")/../.." && pwd)"
S="$DEPO/distro/sunucu"
R=$SUNUCU/rootfs
W=$SUNUCU/out/iso-work
SUITE=trixie
AYNA=${AYNA:-http://deb.debian.org/debian}
export LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive
log() { echo "sunucu-derle: $*" >&2; }

# ── Yer denetimi: masaüstü derlemesi aynı diski kullanıyor; dolarsa ikisi birden bozulur ──
BOS=$(df -BG --output=avail "$SUNUCU" 2>/dev/null | tail -1 | tr -dc 0-9 || echo 0)
GEREK=${GEREK_GB:-8}
[ "${BOS:-0}" -ge "$GEREK" ] || { log "diskte ${BOS} GB boş; en az $GEREK GB gerekli (masaüstü derlemesi etkilenmesin diye durdu)"; exit 1; }

# ── Sürüm ──
SURUM=0.1; MARK=1
if [ -f /root/iso/SURUM ]; then . /root/iso/SURUM; elif [ -f "$DEPO/distro/SURUM" ]; then . "$DEPO/distro/SURUM"; fi
N=$(( $(cat "$SUNUCU/SAYAC" 2>/dev/null || echo 0) + 1 )); echo "$N" > "$SUNUCU/SAYAC"
PAKET_SURUM="$SURUM.$N"
ISO=${ISO:-$SUNUCU/out/angoraos-sunucu-$SURUM-mark$MARK-d$N.iso}
log "AngoraOS Server $SURUM (Mark$MARK), derleme $N → $ISO"

command -v mmdebstrap >/dev/null || apt-get install -y -qq mmdebstrap >/dev/null

# ── 1) Kök dosya sistemi ──
paketler() { sed 's/#.*//; s/[[:space:]]\+$//; /^[[:space:]]*$/d' "$@" | tr -d ' ' | paste -sd, -; }
# Bağlamaları çöz. "-f" KULLANILMAZ: LXC'de bağlama noktasında "umount -f" başarısız olup hiçbir şeyi çözmüyordu
# (2026-11-15 ilk derleme: /dev bağlı kaldı, mksquashfs LXC'nin /dev/.lxc'sini okudu).
coz() { for d in run dev/pts dev sys proc; do mountpoint -q "$R/$d" 2>/dev/null && umount -R -l "$R/$d" 2>/dev/null; done; true; }
# Kök dosya sisteminin altında bağlı bir şey kaldıysa DUR: bağlıyken silmek/sıkıştırmak LXC'nin kendi /dev'ini bozar
bagli_degil() {
  if findmnt -rn -o TARGET | grep -q "^$R/"; then log "$R altında hâlâ bağlı dizin var; güvenlik için durdu"; exit 1; fi
}
trap coz EXIT
coz; bagli_degil
rm -rf "$R"; mkdir -p "$SUNUCU/out"
mmdebstrap --variant=minbase --components=main,contrib,non-free,non-free-firmware \
  --include="$(paketler "$S"/paketler/{sunucu,web,hipervizor,canli}.liste)" \
  --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  --dpkgopt='path-exclude=/usr/share/locale/*' --dpkgopt='path-include=/usr/share/locale/tr/*' \
  --dpkgopt='path-include=/usr/share/locale/en/*' --dpkgopt='path-include=/usr/share/locale/locale.alias' \
  "$SUITE" "$R" "deb $AYNA $SUITE main contrib non-free non-free-firmware" \
  "deb $AYNA $SUITE-updates main contrib non-free non-free-firmware" \
  "deb http://deb.debian.org/debian-security $SUITE-security main contrib non-free non-free-firmware"
for d in proc sys; do mount --bind /$d "$R/$d"; done
mount --rbind /dev "$R/dev"; mount --make-rslave "$R/dev"     # LXC: /dev/null ayrı bağlama, --rbind şart
# systemd-resolved kurulu: /etc/resolv.conf chroot'ta çalışmayan bir bağlantı. Derleme süresince LXC'ninki kullanılır
# (5. adımda yeniden resolved'a bağlanır).
rm -f "$R/etc/resolv.conf"; cp -L /etc/resolv.conf "$R/etc/resolv.conf"
ch() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }

# ── 2) Kimlik ──
install -m644 "$DEPO/distro/branding/os-release" "$R/usr/lib/os-release"; ln -sf ../usr/lib/os-release "$R/etc/os-release"
AD="AngoraOS Server $SURUM"
sed -i -e "s/^PRETTY_NAME=.*/PRETTY_NAME=\"$AD\"/" -e "s/^VERSION=.*/VERSION=\"$SURUM (Mark$MARK)\"/" \
       -e "s/^VERSION_ID=.*/VERSION_ID=\"$SURUM\"/" -e "s/^VERSION_CODENAME=.*/VERSION_CODENAME=mark$MARK/" "$R/usr/lib/os-release"
echo "BUILD_ID=$(TZ=Europe/Istanbul date +%Y-%m-%d)" >> "$R/usr/lib/os-release"
printf 'DISTRIB_ID=Angora\nDISTRIB_RELEASE=%s\nDISTRIB_CODENAME=mark%s\nDISTRIB_DESCRIPTION="%s"\n' "$SURUM" "$MARK" "$AD" > "$R/etc/lsb-release"
printf '%s \\n \\l\n\n' "$AD" > "$R/etc/issue"; printf '%s\n' "$AD" > "$R/etc/issue.net"
printf '%s\n' "$SURUM" > "$R/etc/angora_version"
printf '\n%s (Mark%s) — Angora GNU/Linux\nAçık kaynak ve ücretsiz. https://angora.org.tr\n\n' "$AD" "$MARK" > "$R/etc/motd"
echo angora-sunucu > "$R/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 angora-sunucu\n::1 localhost ip6-localhost ip6-loopback\n' > "$R/etc/hosts"

# Türkçe, TR klavye, İstanbul
sed -i 's/^# *tr_TR.UTF-8/tr_TR.UTF-8/; s/^# *en_US.UTF-8/en_US.UTF-8/' "$R/etc/locale.gen"
ch locale-gen >/dev/null
echo 'LANG=tr_TR.UTF-8' > "$R/etc/default/locale"
printf 'XKBMODEL="pc105"\nXKBLAYOUT="tr"\nXKBVARIANT=""\nXKBOPTIONS=""\nBACKSPACE="guess"\n' > "$R/etc/default/keyboard"
ln -sf /usr/share/zoneinfo/Europe/Istanbul "$R/etc/localtime"

# ── 3) Mark çekirdeği (salt okunur kaynak) + Angora depo anahtarı ──
son() { ls -t $1 2>/dev/null | grep -v -- '-dbg_' | head -1; }
KDEB=$(son '/root/k/linux-image-*-angora-mark*_*_amd64.deb')
[ -n "$KDEB" ] || { log "Mark çekirdek paketi /root/k'da yok"; exit 1; }
mkdir -p "$R/tmp/ozel"; cp "$KDEB" "$R/tmp/ozel/"
ANAHTAR=$(ls -t /root/iso/depo/pool/main/a/angora-archive-keyring/angora-archive-keyring_*_all.deb 2>/dev/null | head -1 || true)
[ -n "$ANAHTAR" ] && cp "$ANAHTAR" "$R/tmp/ozel/" || log "UYARI: angora-archive-keyring paketi bulunamadı; Angora deposu eklenmedi"
log "çekirdek: $(basename "$KDEB")"

# ── 4) Angora sunucu paketleri (aynı imzalı depoya da bu .deb'ler girer: yayinla.sh --ek) ──
bash "$S/paketle.sh" "$PAKET_SURUM" "$SUNUCU/paketler" > "$SUNUCU/paketler.liste"
cp $(cat "$SUNUCU/paketler.liste") "$R/tmp/ozel/"
# angora-archive-keyring yoksa angora-sunucu'nun bağımlılığı karşılanmaz: yerel yer tutucu üretilmez, derleme durur
[ -n "$ANAHTAR" ] || { log "angora-archive-keyring gerekli (masaüstü deposunda: /root/iso/depo)"; exit 1; }
ch apt-get update -qq
ch bash -c 'apt-get install -y -qq --no-install-recommends /tmp/ozel/*.deb' >/dev/null
rm -rf "$R/tmp/ozel"
# Sanallaştırma ve web paketleri "kendiliğinden kurulmuş" sayılır: kurucu Server seçilince üst paketi kaldırır,
# apt bağımlılıkları da götürür (tek ISO, iki ürün)
ch apt-mark auto $(paketler "$S"/paketler/{web,hipervizor}.liste | tr , ' ') >/dev/null
# ISO kurulumunda cloud-init gerekmez (bulut kalıbında açılır); canlı ortamın açılışını da yavaşlatmasın
mkdir -p "$R/etc/cloud"; : > "$R/etc/cloud/cloud-init.disabled"
# Debian'ın kendi çekirdeği (mmdebstrap bağımlılıkla çekmiş olabilir) kalmasın: tek çekirdek Mark
ch bash -c 'dpkg -l "linux-image-*" 2>/dev/null | awk "/^ii/ && !/angora/{print \$2}" | xargs -r apt-get purge -y -qq' >/dev/null || true

# ── 5) Canlı ortam: tty1'de kurucu; Alt+F2 → angora/angora ──
ch id angora >/dev/null 2>&1 || ch useradd -m -s /bin/bash -G sudo -c "Angora" angora
echo 'angora:angora' | ch chpasswd
echo 'angora ALL=(ALL) NOPASSWD:ALL' > "$R/etc/sudoers.d/angora"; chmod 440 "$R/etc/sudoers.d/angora"
ch systemctl enable angora-sunucu-kur.service >/dev/null 2>&1 || true
mkdir -p "$R/etc/systemd/network"
printf '# Canlı ortam: kablolu kartlar DHCP ile adres alır\n[Match]\nName=en* eth*\nType=ether\n\n[Network]\nDHCP=yes\n\n[Link]\nRequiredForOnline=no\n' \
  > "$R/etc/systemd/network/90-angora-kablolu.network"
ch systemctl mask systemd-networkd-wait-online.service >/dev/null 2>&1 || true
# Canlı ortamda web yönetimi ve sanal makine hizmetleri açılmaz (kurulumdan sonra kurucu açar)
for s in cockpit.socket libvirtd.service libvirtd.socket; do ch systemctl disable "$s" >/dev/null 2>&1 || true; done
rm -f "$R/etc/resolv.conf"; ln -s /run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"

# ── 6) initramfs, temizlik ──
printf 'virtio_blk\nvirtio_scsi\nvirtio_net\nnvme\nahci\n' >> "$R/etc/initramfs-tools/modules"
ch update-initramfs -u -k all >/dev/null
ch apt-get clean
rm -rf "$R"/var/lib/apt/lists/* "$R"/var/cache/apt/*.bin "$R"/var/log/*.log "$R"/root/.bash_history
: > "$R/etc/machine-id"
coz; trap - EXIT; bagli_degil
log "kök dosya sistemi: $(du -sh "$R" | cut -f1)"

# ── 7) squashfs + ISO ──
rm -rf "$W"; mkdir -p "$W/live" "$W/boot/grub"
mksquashfs "$R" "$W/live/filesystem.squashfs" -comp zstd -Xcompression-level 15 -noappend -quiet -wildcards \
  -e "proc/*" "sys/*" "dev/*" "run/*" "tmp/*" >/dev/null
K=$(ls "$R"/boot/vmlinuz-* | sort -V | tail -1); KS=${K##*/vmlinuz-}
cp "$K" "$W/live/vmlinuz"; cp "$R/boot/initrd.img-$KS" "$W/live/initrd.img"
BASLIK="AngoraOS Server $SURUM (Mark$MARK)" bash "$S/iso-yaz.sh" "$W" "$ISO"
ln -sfn "$(basename "$ISO")" "$SUNUCU/out/angoraos-sunucu-son.iso"
log "hazır: $ISO ($(du -h "$ISO" | cut -f1)); squashfs $(du -h "$W/live/filesystem.squashfs" | cut -f1); çekirdek $KS"
