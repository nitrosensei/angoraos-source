#!/bin/bash
# AngoraOS Server / Hypervisor sistem ayarları. İki yoldan aynen çalışır (masaüstündeki kur.sh ilkesi: tek yol):
#   ISO derlemesi:   kur-sunucu.sh <rootfs> <sunucu|hipervizor>
#   paket kurulumu:  angora-sunucu / angora-hipervizor postinst → kur-sunucu.sh / <profil>
# Yalnız AngoraOS'un kendi dosyalarını yazar; kullanıcının değiştirdiği ağ ve SSH ayarlarına dokunmaz.
set -euo pipefail
R="${1:?kök dizin gerekli (/ ya da rootfs)}"
PROFIL="${2:?profil gerekli: sunucu | hipervizor}"
case "$PROFIL" in sunucu|hipervizor) ;; *) echo "kur-sunucu: profil sunucu ya da hipervizor olmalı" >&2; exit 2 ;; esac
R="${R%/}"
KAYNAK="$(cd "$(dirname "$0")/.." && pwd)"   # distro/sunucu (depoda) ya da /usr/share/angora/sunucu (pakette)

# Ürün kimliği (konsol ekranı ve yönetim adresi buna bakar). Hypervisor, Server'ın üstüne kurulur.
mkdir -p "$R/etc/angora"
if [ "$PROFIL" = hipervizor ] || [ "$(cat "$R/etc/angora/urun" 2>/dev/null)" != hipervizor ]; then
  echo "$PROFIL" > "$R/etc/angora/urun"
fi

# os-release: VARIANT alanları (standart; masaüstü sürüm adı ve numarası korunur)
OS="$R/usr/lib/os-release"
if [ -f "$OS" ]; then
  if [ "$(cat "$R/etc/angora/urun")" = hipervizor ]; then V="Hypervisor"; VI=hypervisor; else V="Server"; VI=server; fi
  sed -i '/^VARIANT=/d; /^VARIANT_ID=/d' "$OS"
  printf 'VARIANT="%s"\nVARIANT_ID=%s\n' "$V" "$VI" >> "$OS"
  sed -i -E "s/^PRETTY_NAME=\"AngoraOS( Server| Hypervisor)? /PRETTY_NAME=\"AngoraOS $V /" "$OS"
fi

# Konsol ekranı ve kurucu
install -Dm755 "$KAYNAK/dcui/angora-dcui" "$R/usr/lib/angora/angora-dcui"
install -Dm644 "$KAYNAK/dcui/angora-dcui.service" "$R/usr/lib/systemd/system/angora-dcui.service"
if [ -f "$KAYNAK/kur/angora-sunucu-kur" ]; then
  install -Dm755 "$KAYNAK/kur/angora-sunucu-kur" "$R/usr/lib/angora/angora-sunucu-kur"
  install -Dm644 "$KAYNAK/kur/angora-sunucu-kur.service" "$R/usr/lib/systemd/system/angora-sunucu-kur.service"
fi
ln -sf ../lib/angora/angora-dcui "$R/usr/sbin/angora-dcui"

# Konsol yazı tipi: Türkçe harfler (ğ, ş, ı, İ) metin konsolunda da görünsün
if [ -f "$R/etc/default/console-setup" ]; then
  sed -i 's/^CODESET=.*/CODESET="Lat15"/; s/^FONTFACE=.*/FONTFACE="Terminus"/; s/^FONTSIZE=.*/FONTSIZE="8x16"/' \
    "$R/etc/default/console-setup"
fi

# SSH: kök girişi kapalı, parola girişi açık (anahtar önerilir). Kullanıcı kendi dosyasını yazarsa (sonraki ad) o geçer.
mkdir -p "$R/etc/ssh/sshd_config.d"
cat > "$R/etc/ssh/sshd_config.d/10-angora.conf" <<'EOF'
# AngoraOS Server öntanımlıları. Değiştirmek için 20-*.conf adıyla kendi dosyanızı yazın (bu dosya güncellemede yenilenir).
PermitRootLogin no
PasswordAuthentication yes
KbdInteractiveAuthentication no
X11Forwarding no
MaxAuthTries 4
LoginGraceTime 30
EOF

# Güvenlik güncellemeleri kendiliğinden; sunucu kendiliğinden YENİDEN BAŞLATILMAZ (yönetici karar verir).
# Angora deposunun (Origin: Angora) kararlı kanalı da otomatik: çekirdek ve konsol ekranı düzeltmeleri.
cat > "$R/etc/apt/apt.conf.d/52angora-unattended" <<'EOF'
// AngoraOS Server: güvenlik güncellemeleri kendiliğinden yüklenir, sunucu kendiliğinden yeniden başlatılmaz.
// Yeniden başlatma gerekiyorsa konsol ekranı ve giriş mesajı söyler (/var/run/reboot-required).
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
Unattended-Upgrade::Remove-Unused-Dependencies "false";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::SyslogEnable "true";
// os-release'deki kod adı AngoraOS'un (markN); Debian'ın ${distro_codename} kalıpları eşleşmez, depo adı açık yazılır.
Unattended-Upgrade::Origins-Pattern {
        "origin=Debian,codename=trixie-security,label=Debian-Security";
        "origin=Debian,codename=trixie,label=Debian-Security";
        "origin=Angora,suite=kararli";
};
EOF
cat > "$R/etc/apt/apt.conf.d/20angora-otomatik" <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

# Günlük: diski doldurmasın
mkdir -p "$R/etc/systemd/journald.conf.d"
printf '[Journal]\nSystemMaxUse=1G\nMaxRetentionSec=3month\n' > "$R/etc/systemd/journald.conf.d/10-angora.conf"

# cloud-init: AngoraOS kimliği ve öntanımlı kullanıcı (bulut kalıplarında; ISO kurulumunda kurucu kapatır)
if [ -d "$R/etc/cloud/cloud.cfg.d" ]; then
  cat > "$R/etc/cloud/cloud.cfg.d/90-angora.cfg" <<'EOF'
# AngoraOS Server bulut kalıbı öntanımlıları
system_info:
  default_user:
    name: angora
    gecos: AngoraOS
    groups: [adm, sudo, systemd-journal]
    sudo: ["ALL=(ALL) NOPASSWD:ALL"]
    lock_passwd: true
    shell: /bin/bash
ssh_pwauth: false
disable_root: true
preserve_hostname: false
locale: tr_TR.UTF-8
timezone: Europe/Istanbul
datasource_list: [NoCloud, ConfigDrive, OpenStack, Ec2, GCE, Azure, Hetzner, None]
EOF
fi

# Giriş mesajı: yönetim adresi ve durum (konsol ekranının düz yazı çıktısı)
mkdir -p "$R/etc/update-motd.d"
cat > "$R/etc/update-motd.d/50-angora" <<'EOF'
#!/bin/sh
[ -x /usr/lib/angora/angora-dcui ] && /usr/lib/angora/angora-dcui --durum 2>/dev/null | sed 's/^/  /'
[ -f /var/run/reboot-required ] && printf '\n  Güncellemeler için yeniden başlatma gerekiyor (sudo systemctl reboot).\n'
exit 0
EOF
chmod 755 "$R/etc/update-motd.d/50-angora"
rm -f "$R/etc/update-motd.d/10-uname"

# Web yönetimi (Cockpit): Hypervisor'da 8006 kapısında; Server'da 9090 (öntanımlı) ve kurulumda sorulur
if [ "$(cat "$R/etc/angora/urun")" = hipervizor ]; then
  mkdir -p "$R/etc/systemd/system/cockpit.socket.d"
  printf '# AngoraOS Hypervisor: web yönetimi https://<ip>:8006\n[Socket]\nListenStream=\nListenStream=8006\n' \
    > "$R/etc/systemd/system/cockpit.socket.d/10-angora.conf"
  # Sanal makine trafiği köprüden geçerken güvenlik duvarı kurallarına takılmasın (köprü = anahtar gibi davranır)
  mkdir -p "$R/etc/sysctl.d"
  printf 'net.bridge.bridge-nf-call-iptables=0\nnet.bridge.bridge-nf-call-ip6tables=0\nnet.bridge.bridge-nf-call-arptables=0\n' \
    > "$R/etc/sysctl.d/60-angora-hipervizor.conf"
  mkdir -p "$R/etc/modules-load.d"
  printf 'vhost_net\n' > "$R/etc/modules-load.d/angora-hipervizor.conf"
else
  # Server (ya da Hypervisor'dan Server'a dönüş: tek ISO'dan Server kurulumu): Hypervisor ayarları kalmaz
  rm -f "$R/etc/systemd/system/cockpit.socket.d/10-angora.conf" "$R/etc/sysctl.d/60-angora-hipervizor.conf" \
        "$R/etc/modules-load.d/angora-hipervizor.conf"
fi
if [ -f "$R/etc/cockpit/disallowed-users" ] || [ -d "$R/etc/cockpit" ]; then
  mkdir -p "$R/etc/cockpit"
  printf '[WebService]\nLoginTitle=AngoraOS\n\n[Session]\nIdleTimeout=30\n' > "$R/etc/cockpit/cockpit.conf"
fi

# Hizmetler (chroot'ta systemctl yalnız bağlantı kurar; çalışan sistemde de güvenli)
ch() { if [ "$R" = "" ] || [ "$R" = / ]; then "$@"; else chroot "$R" "$@"; fi; }
for s in angora-dcui.service systemd-networkd.service systemd-resolved.service ssh.service; do
  ch systemctl enable "$s" >/dev/null 2>&1 || true
done
ch systemctl set-default multi-user.target >/dev/null 2>&1 || true
exit 0
