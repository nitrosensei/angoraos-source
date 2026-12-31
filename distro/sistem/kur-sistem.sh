#!/usr/bin/env bash
# AngoraOS işletim sistemi ayarları: paket kaynakları, açılış/kapanış, güç, bellek, ağ, güncelleme, güvenlik,
# yazı tipi ve açılış yükleyicisi teması. Masaüstünden bağımsızdır; desktop/kur.sh sonunda çağırır.
# Kullanım: kur-sistem.sh <rootfs>     Tekrar tekrar çalıştırılabilir (her dosyayı baştan yazar).
set -euo pipefail
R="$1"
D="$(cd "$(dirname "$0")" && pwd)"
ch() { chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }
var() { [ -x "$R/usr/bin/$1" ] || [ -x "$R/usr/sbin/$1" ]; }
servis_kapat() { for s in "$@"; do ch systemctl disable "$s" >/dev/null 2>&1 || true; done; }
servis_ac() { for s in "$@"; do ch systemctl enable "$s" >/dev/null 2>&1 || true; done; }

# ── Paket kaynakları: güvenlik ve kararlı güncellemeler ──────────
# mmdebstrap yalnız "trixie" ekliyordu: güvenlik yamaları hiç gelmiyordu.
# trixie-backports: yalnız orada olan paketler (gamescope) için; öncelik 100 olduğundan başka hiçbir paket kendiliğinden
# backports sürümüne geçmez. angora-oyun-paketi ISO derlemesinin başında ayrı dosya yazmış olabilir: burada birleşir.
rm -f "$R/etc/apt/sources.list.d/debian.list" "$R/etc/apt/sources.list.d/angora-backports.sources"
[ -s "$R/etc/apt/sources.list" ] && : > "$R/etc/apt/sources.list"
cat > "$R/etc/apt/sources.list.d/debian.sources" <<'EOF'
# AngoraOS: Debian 13 (trixie) paket tabanı
Types: deb
URIs: http://deb.debian.org/debian
Suites: trixie trixie-updates trixie-backports
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://deb.debian.org/debian-security
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

# ── Kapanış hızı ve günlükler ────────────────────────────────────
mkdir -p "$R/etc/systemd/system.conf.d" "$R/etc/systemd/user.conf.d" "$R/etc/systemd/journald.conf.d"
for f in system user; do
  printf '# AngoraOS: yanıt vermeyen bir hizmet kapanışı 90 saniye bekletmesin\n[Manager]\nDefaultTimeoutStopSec=10s\nDefaultTimeoutAbortSec=10s\n' \
    > "$R/etc/systemd/$f.conf.d/10-angora.conf"
done
cat > "$R/etc/systemd/journald.conf.d/10-angora.conf" <<'EOF'
# AngoraOS: sistem günlüğü diski doldurmasın
[Journal]
SystemMaxUse=256M
SystemMaxFileSize=32M
RuntimeMaxUse=64M
MaxRetentionSec=1month
EOF

# ── Güç: güç düğmesi, pil ────────────────────────────────────────
# Güç düğmesine kısa basış bilgisayarı kapatmaz, uyutur (macOS gibi); uzun basış kapatır.
# Kapak ayarı desktop/kur.sh'de (angora-kapak.conf).
mkdir -p "$R/etc/systemd/logind.conf.d"
cat > "$R/etc/systemd/logind.conf.d/angora-guc.conf" <<'EOF'
[Login]
HandlePowerKey=suspend
HandlePowerKeyLongPress=poweroff
HandleSuspendKey=suspend
HandleHibernateKey=suspend
EOF
# Pil: %10'da uyarı, %5 kritik, %3'te hazırda bekletme (disk takası yoksa güvenli kapanış; UPower kendisi seçer)
if [ -f "$R/etc/UPower/UPower.conf" ]; then
  sed -i -E 's/^PercentageLow=.*/PercentageLow=10.0/; s/^PercentageCritical=.*/PercentageCritical=5.0/;
             s/^PercentageAction=.*/PercentageAction=3.0/; s/^CriticalPowerAction=.*/CriticalPowerAction=HybridSleep/' \
    "$R/etc/UPower/UPower.conf"
fi

# ── Bellek: zram (sıkıştırılmış RAM takası) ──────────────────────
# Disk takası kurulumda (angora-kur) hazırda bekletme için ayrıca açılır; zram her zaman önce kullanılır.
# Boyut: 4 GB'a kadar RAM kadar, 4-8 GB arası 4 GB, üstünde RAM'in yarısı (en çok 8 GB). zram-generator ifadeleri
# karşılaştırma desteklemez; min/max ile: 2 GB → 2 GB, 4 GB → 4 GB, 6 GB → 4 GB, 16 GB → 8 GB, 32 GB → 8 GB.
# Sıkışma oranı ~3:1 olduğundan düşük bellekte büyük zram, diske takastan çok daha hızlı "ek bellek" demektir.
# Hafif kip (Ayarlar → Pil/Güç) zram-generator.conf.d/90-angora-hafif.conf ile RAM kadar (en çok 8 GB) yapar.
cat > "$R/etc/systemd/zram-generator.conf" <<'EOF'
# AngoraOS: düşük bellekte RAM kadar, çok bellekte yarısı (en çok 8 GB) sıkıştırılmış takas
[zram0]
zram-size = min(max(ram / 2, min(ram, 4096)), 8192)
compression-algorithm = zstd
swap-priority = 100
EOF
mkdir -p "$R/etc/sysctl.d"
cat > "$R/etc/sysctl.d/90-angora.conf" <<'EOF'
# AngoraOS: zram ile önerilen bellek ayarları (sıkıştırılmış takas diskten çok hızlıdır)
vm.swappiness = 180
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF

# ── 8 GB ve altı: büyük bellek sayfaları (THP) yalnız isteyen programa ──
# Çekirdeğin varsayılanı (always) boş kalan yeri de 2 MB'lık sayfalarla doldurur: boşta 60-70 MB fazla bellek (VM'de
# ölçüldü, 27 Ara 2026). Çok bellekli bilgisayarda varsayılan kalır; oyunlar büyük sayfadan hız kazanır.
cat > "$R/usr/lib/systemd/system/angora-bellek.service" <<'EOF'
[Unit]
Description=AngoraOS az bellek ayarı (büyük sayfalar isteğe bağlı)
DefaultDependencies=no
After=sysinit.target
Before=basic.target
ConditionMemory=<=8800M
ConditionPathIsReadWrite=/sys/kernel/mm/transparent_hugepage/enabled

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'echo madvise > /sys/kernel/mm/transparent_hugepage/enabled'
ExecStop=/bin/sh -c 'echo always > /sys/kernel/mm/transparent_hugepage/enabled'

[Install]
WantedBy=basic.target
EOF
servis_ac angora-bellek.service

# ── Bellek bitince masaüstü donmasın: earlyoom ───────────────────
# Çekirdeğin kendi OOM öldürücüsü ancak bellek ve takas tamamen bitince, çoğu zaman uzun bir donmadan sonra devreye
# girer. earlyoom kullanılabilir bellek %8'in ve boş takas %10'un altına inince en çok bellek tutan işlemi kapatır
# (önce SIGTERM, yarı eşikte SIGKILL). Tarayıcı sekmeleri önce gider; pencere yöneticisi, ses ve giriş ekranı korunur.
# Debian birimi zaten Nice=-20, OOMScoreAdjust=-100 ve DynamicUser ile sıkılaştırılmış çalışır (bu yüzden -N ile
# oturuma bildirim gönderilemez: kapatılan uygulama yalnız sistem günlüğüne yazılır).
# EARLYOOM_ARGS systemd tarafından boşluktan bölünür, tırnak işlenmez: düzenli ifadelerde boşluk yerine "." var.
if var earlyoom; then
  cat > "$R/etc/default/earlyoom" <<'EOF'
# AngoraOS: bellek tükenince donma yerine en çok bellek tutan uygulama kapanır (distro/sistem/kur-sistem.sh)
EARLYOOM_ARGS="-m 8 -s 10 -r 3600 --prefer ^(Web.Content|Isolated.Web.Co|WebExtensions|chrome|chromium|electron)$ --avoid ^(kwin_wayland|Xwayland|sddm|sddm-helper|systemd|systemd-.*|pipewire|pipewire-pulse|wireplumber|dbus-daemon|dbus-broker)$"
EOF
  servis_ac earlyoom.service
fi

# ── Açılış hızı: masaüstünde gereksiz bekleyen hizmetler ─────────
# Ağ bağlanana kadar açılışı bekletme; NVMe-oF (sunucu diskleri) yok; yazıcı hizmeti ilk yazdırmada başlar.
servis_kapat NetworkManager-wait-online.service nvmefc-boot-connections.service nvmf-autoconnect.service
if [ -f "$R/usr/lib/systemd/system/cups.socket" ]; then
  servis_kapat cups.service; servis_ac cups.socket cups.path
fi
servis_ac fstrim.timer
# Canlı sistemde (USB) güncelleme ve bakım işleri çalışmasın
for s in apt-daily apt-daily-upgrade fwupd-refresh angora-flatpak-guncelle; do
  mkdir -p "$R/etc/systemd/system/$s.service.d"
  printf '[Unit]\nConditionPathExists=!/run/live/medium\n' > "$R/etc/systemd/system/$s.service.d/angora-canli.conf"
done

# ── Açılıştan giriş ekranına titreşimsiz geçiş ───────────────────
# Plymouth logosu, giriş ekranı (SDDM + KWin) ekranı devralana kadar ekranda kalır; arada siyah ekran ya da
# terminal yazısı görünmez. (GDM'nin yöntemi; SDDM paketinde yorum satırı olarak önerilir.)
mkdir -p "$R/etc/systemd/system/sddm.service.d"
cat > "$R/etc/systemd/system/sddm.service.d/angora-plymouth.conf" <<'EOF'
[Unit]
Conflicts=plymouth-quit.service
After=plymouth-quit.service plymouth-start.service systemd-user-sessions.service
OnFailure=plymouth-quit.service

[Service]
ExecStartPost=-/usr/bin/plymouth quit --retain-splash
EOF
# Konsolda oturum açılınca "son giriş"/motd yazısı basılmasın (canlı sistem tty1'den açılır)
: > "$R/etc/skel/.hushlogin"
[ -d "$R/home/angora" ] && : > "$R/home/angora/.hushlogin" && ch chown angora:angora /home/angora/.hushlogin 2>/dev/null || true

# ── Ağ: gizlilik, bağlantı denetimi, giriş sayfası (captive portal) ─
mkdir -p "$R/etc/NetworkManager/conf.d" "$R/etc/NetworkManager/dispatcher.d"
cat > "$R/etc/NetworkManager/conf.d/20-angora-gizlilik.conf" <<'EOF'
# AngoraOS: Wi-Fi ağlarında özel donanım adresi (her ağa ayrı ama sabit; macOS "Özel Wi-Fi adresi" gibi),
# ağ ararken rastgele adres, IPv6'da geçici adresler. Kablolu bağlantıda gerçek adres kullanılır.
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=stable-ssid
ipv6.ip6-privacy=2
EOF
# Bağlantı denetimi network-manager-config-connectivity-debian paketinden gelir. Ağ giriş sayfası isterse
# (otel, kafe, havalimanı) oturumdaki kullanıcıya bildirim gider ve sayfa tarayıcıda açılır.
cat > "$R/etc/NetworkManager/dispatcher.d/90-angora-giris-sayfasi" <<'EOF'
#!/bin/sh
# AngoraOS: internete çıkmadan önce giriş isteyen ağlarda giriş sayfasını aç (10 dakikada bir en çok)
[ "$2" = connectivity-change ] && [ "$CONNECTIVITY_STATE" = PORTAL ] || exit 0
IS=/run/angora-giris-sayfasi; simdi=$(date +%s)
[ -f "$IS" ] && [ $((simdi - $(cat "$IS" 2>/dev/null || echo 0))) -lt 600 ] && exit 0
echo "$simdi" > "$IS"
ADRES=$(sed -n 's/^uri=//p' /usr/lib/NetworkManager/conf.d/*connectivity* /etc/NetworkManager/conf.d/*.conf 2>/dev/null | tail -1)
[ -n "$ADRES" ] || ADRES=http://network-test.debian.org/nm
for s in $(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}'); do
  [ "$(loginctl show-session "$s" -P Active)" = yes ] || continue
  case "$(loginctl show-session "$s" -P Type)" in wayland|x11) ;; *) continue ;; esac
  [ "$(loginctl show-session "$s" -P Class)" = user ] || continue
  ad=$(loginctl show-session "$s" -P Name)
  systemd-run --user --machine="$ad@" --quiet --collect -- sh -c '
    notify-send -a "Ağ" -i network-wireless "Bu ağa giriş yapın" "İnternete çıkmak için ağın giriş sayfası tarayıcıda açıldı." 2>/dev/null
    exec xdg-open "$0"' "$ADRES" >/dev/null 2>&1 &
done
exit 0
EOF
chmod 755 "$R/etc/NetworkManager/dispatcher.d/90-angora-giris-sayfasi"
servis_ac NetworkManager-dispatcher.service

# ── Güncellemeler: güvenlik yamaları ve uygulamalar arka planda ──
mkdir -p "$R/etc/apt/apt.conf.d"
cat > "$R/etc/apt/apt.conf.d/20auto-upgrades" <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
# Paket güncellemesi bizim yazdığımız dosyanın yanına ".ucf-dist" / ".dpkg-dist" kopyası bırakır; apt her komutta
# "geçersiz dosya uzantısı, yok sayılıyor" diye uyarır. Asıl ayar bizim dosyamız: kopyalar silinir.
rm -f "$R"/etc/apt/apt.conf.d/*.ucf-dist "$R"/etc/apt/apt.conf.d/*.ucf-old "$R"/etc/apt/apt.conf.d/*.dpkg-dist \
      "$R"/etc/apt/apt.conf.d/*.dpkg-old
cat > "$R/etc/apt/apt.conf.d/52angora-unattended" <<'EOF'
// AngoraOS: güvenlik güncellemeleri kendiliğinden yüklenir; bilgisayar kendiliğinden yeniden başlatılmaz.
// Diğer güncellemeler Ayarlar → Yazılım Güncelleme'den.
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::OnlyOnACPower "true";
Unattended-Upgrade::Skip-Updates-On-Metered-Connections "true";
Unattended-Upgrade::Remove-Unused-Dependencies "false";
Unattended-Upgrade::MinimalSteps "true";
// os-release'deki kod adı AngoraOS'un (markN); Debian'ın ${distro_codename} kalıpları eşleşmez, depo adı açık yazılır.
Unattended-Upgrade::Origins-Pattern {
        "origin=Debian,codename=trixie-security,label=Debian-Security";
        "origin=Debian,codename=trixie,label=Debian-Security";
};
EOF
# Üçüncü taraf kurulum betikleri Debian sürümünü buradan okur (Linux Mint DE / Ubuntu türevleri gibi)
grep -q '^DEBIAN_CODENAME=' "$R/usr/lib/os-release" 2>/dev/null || echo 'DEBIAN_CODENAME=trixie' >> "$R/usr/lib/os-release"
# Flatpak uygulamaları: sistem geneli (kök) ve kullanıcı (Mağaza --user kurar) günde bir, prizdeyken
cat > "$R/etc/systemd/system/angora-flatpak-guncelle.service" <<'EOF'
[Unit]
Description=Flatpak uygulamalarını güncelle (sistem)
ConditionACPower=true
After=network-online.target

[Service]
Type=oneshot
Nice=19
IOSchedulingClass=idle
ExecStart=/usr/bin/flatpak update --system -y --noninteractive
EOF
cat > "$R/etc/systemd/system/angora-flatpak-guncelle.timer" <<'EOF'
[Unit]
Description=Flatpak uygulamalarını günde bir güncelle

[Timer]
OnBootSec=20min
OnUnitActiveSec=1d
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
mkdir -p "$R/usr/lib/systemd/user" "$R/etc/systemd/user/timers.target.wants"
cat > "$R/usr/lib/systemd/user/angora-flatpak-guncelle.service" <<'EOF'
[Unit]
Description=Flatpak uygulamalarını güncelle (kullanıcı)
ConditionACPower=true
ConditionPathExists=!/run/live/medium

[Service]
Type=oneshot
Nice=19
ExecStart=/usr/bin/flatpak update --user -y --noninteractive
EOF
cat > "$R/usr/lib/systemd/user/angora-flatpak-guncelle.timer" <<'EOF'
[Unit]
Description=Flatpak uygulamalarını günde bir güncelle

[Timer]
OnStartupSec=25min
OnUnitActiveSec=1d
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
ln -sf /usr/lib/systemd/user/angora-flatpak-guncelle.timer "$R/etc/systemd/user/timers.target.wants/angora-flatpak-guncelle.timer"
servis_ac angora-flatpak-guncelle.timer

# ── Yazılım Güncelleme: AngoraOS + Debian + aygıt yazılımı (fwupd/LVFS) ──
# Arka uç /usr/lib/angora/angora-guncelleme (desktop/bin). Günlük zamanlayıcı güncellemeleri denetler (ayarda
# açıksa prizdeyken kurar), sonucu /var/lib/angora/guncelleme/durum.json'a yazar; oturumdaki kullanıcıya bildirim
# gider. Ayarlar → Genel → Yazılım Güncelleme aynı dosyaları okur. Ayarlar /etc/angora/guncelleme.conf'ta durur ve
# burada yalnız yoksa oluşturulur (kullanıcının seçimi ezilmez).
mkdir -p "$R/etc/angora" "$R/var/lib/angora/guncelleme"
[ -f "$R/etc/angora/guncelleme.conf" ] || printf '# Ayarlar → Yazılım Güncelleme\nDENETLE=1\nGUVENLIK=1\nOTOMATIK=0\n' > "$R/etc/angora/guncelleme.conf"
cat > "$R/etc/systemd/system/angora-guncelleme-denetle.service" <<'EOF'
[Unit]
Description=AngoraOS güncellemelerini denetle
ConditionPathExists=!/run/live/medium
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=15min
ExecStart=/usr/lib/angora/angora-guncelleme denetle
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-yukle.service" <<'EOF'
[Unit]
Description=AngoraOS güncellemelerini yükle
ConditionPathExists=!/run/live/medium
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
TimeoutStartSec=6h
# Kapanırken yükleme yarıda kesilmesin (AngoraOS varsayılanı 10 sn)
TimeoutStopSec=30min
KillMode=mixed
ExecStart=/usr/lib/angora/angora-guncelleme yukle
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-zamanli.service" <<'EOF'
[Unit]
Description=AngoraOS günlük güncelleme denetimi
ConditionPathExists=!/run/live/medium
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=6h
TimeoutStopSec=30min
KillMode=mixed
ExecStart=/usr/lib/angora/angora-guncelleme zamanli
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-zamanli.timer" <<'EOF'
[Unit]
Description=AngoraOS güncellemelerini günde bir denetle

[Timer]
OnBootSec=15min
OnUnitActiveSec=1d
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF
servis_ac angora-guncelleme-zamanli.timer fwupd-refresh.timer
# Oturumdaki bildirim: denetim sonucu değişince ve oturum açıldıktan birkaç dakika sonra
cat > "$R/usr/lib/systemd/user/angora-guncelleme-bildir.service" <<'EOF'
[Unit]
Description=Güncelleme bildirimi
ConditionPathExists=!/run/live/medium

[Service]
Type=oneshot
# Bildirime tıklanınca Ayarlar'ı açan bekleyici hizmet bitince öldürülmesin
KillMode=process
ExecStart=/usr/lib/angora/angora-guncelleme bildir
EOF
cat > "$R/usr/lib/systemd/user/angora-guncelleme-bildir.path" <<'EOF'
[Unit]
Description=Güncelleme durumunu izle

[Path]
PathChanged=/var/lib/angora/guncelleme/durum.json

[Install]
WantedBy=default.target
EOF
cat > "$R/usr/lib/systemd/user/angora-guncelleme-bildir.timer" <<'EOF'
[Unit]
Description=Oturum açılınca bekleyen güncellemeleri hatırlat

[Timer]
OnStartupSec=3min
OnUnitActiveSec=12h

[Install]
WantedBy=timers.target
EOF
mkdir -p "$R/etc/systemd/user/default.target.wants"
ln -sf /usr/lib/systemd/user/angora-guncelleme-bildir.path "$R/etc/systemd/user/default.target.wants/angora-guncelleme-bildir.path"
ln -sf /usr/lib/systemd/user/angora-guncelleme-bildir.timer "$R/etc/systemd/user/timers.target.wants/angora-guncelleme-bildir.timer"
# Yetki: denetlemek parola istemez (yalnız listeyi yeniler); yüklemek ve ayarları değiştirmek yönetici parolası ister
mkdir -p "$R/usr/share/polkit-1/actions" "$R/usr/share/polkit-1/rules.d"
cat > "$R/usr/share/polkit-1/actions/org.angoraos.guncelleme.policy" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>AngoraOS</vendor>
  <vendor_url>https://angora.org.tr</vendor_url>
  <action id="org.angoraos.guncelleme">
    <description>Install AngoraOS updates</description>
    <description xml:lang="tr">AngoraOS güncellemelerini yükle</description>
    <message>Authentication is required to install updates</message>
    <message xml:lang="tr">Güncellemeleri yüklemek ya da güncelleme ayarlarını değiştirmek için parolanızı girin</message>
    <icon_name>system-software-update</icon_name>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-guncelleme</annotate>
  </action>
</policyconfig>
EOF
cat > "$R/usr/share/polkit-1/rules.d/50-angora-guncelleme.rules" <<'EOF'
// AngoraOS: oturumdaki kullanıcı güncellemeleri parolasız denetleyebilir (hiçbir şey kurmaz, yalnız listeyi yeniler)
polkit.addRule(function (action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "angora-guncelleme-denetle.service" &&
        action.lookup("verb") == "start" && subject.local && subject.active) {
        return polkit.Result.YES;
    }
});
EOF

# ── Güvenlik ─────────────────────────────────────────────────────
# Güvenlik duvarı: dışarıdan gelen bağlantılar kapalı; AngoraOS'un kendi hizmetleri açık (aygıt keşfi,
# NitroDrop, Uzak Masaüstü). Telefon bağlantısı NitroDrop'ta Bluetooth'tan gider, ağ kapısı gerekmez. Kapatmak/açmak: angora-yonetici guvenlik-duvari 0/1.
if var ufw; then
  mkdir -p "$R/etc/ufw/applications.d"
  # Eski sürümlerin KDE Connect kuralı (1714-1764): profil silinmeden önce kural kaldırılır
  if grep -qs 'Angora-Telefon' "$R/etc/ufw/user.rules" "$R/etc/ufw/user6.rules"; then
    ch ufw --force delete allow Angora-Telefon >/dev/null 2>&1 || true
    sed -i '/Angora-Telefon/d; /1714:1764/d' "$R/etc/ufw/user.rules" "$R/etc/ufw/user6.rules" 2>/dev/null || true
  fi
  cat > "$R/etc/ufw/applications.d/angora" <<'EOF'
[Angora-Kesif]
title=Aygıt keşfi (mDNS)
description=Yazıcı, telefon ve AngoraOS aygıtlarının ağda bulunması
ports=5353/udp

[Angora-NitroDrop]
title=NitroDrop
description=Yakındaki aygıtlarla dosya paylaşımı
ports=8770:8772/tcp|53530/udp|53530/tcp

[Angora-Uzak]
title=Uzak Masaüstü
description=Bu bilgisayara başka bir bilgisayardan bağlanma (yalnız Ayarlar'dan açıldığında dinler)
ports=3389/tcp
EOF
  if [ ! -f "$R/etc/ufw/.angora" ]; then
    sed -i 's/^IPV6=.*/IPV6=yes/' "$R/etc/ufw/ufw.conf" "$R/etc/default/ufw" 2>/dev/null || true
    ch ufw --force default deny incoming >/dev/null 2>&1 || true
    ch ufw --force default allow outgoing >/dev/null 2>&1 || true
    for a in Angora-Kesif Angora-NitroDrop Angora-Uzak; do ch ufw allow "$a" >/dev/null 2>&1 || true; done
    touch "$R/etc/ufw/.angora"
  fi
  # NitroDrop ↔ iPhone/Mac (AWDL): awdl0 yalnız NitroDrop'un açtığı, bilgisayarla yakındaki Apple aygıtı arasındaki
  # doğrudan bağlantıdır; üstündeki AirDrop sunucusu her açılışta rastgele kapıdan dinler. Bu arayüzden gelen her şeye
  # izin verilir (yoksa iPhone'dan gönderim duvara takılıyordu; bilgisayardan iPhone'a gönderim çalışıyordu).
  # Güncellemelerde de uygulanır (ufw aynı kuralı ikinci kez eklemez).
  if ! grep -qs 'awdl0' "$R/etc/ufw/user6.rules"; then
    ch ufw allow in on awdl0 comment 'NitroDrop Apple' >/dev/null 2>&1 || true
  fi
  # Güncellemeyle yeniden uygulanırken (angora-masaustu postinst: ANGORA_GUNCELLEME=1) kullanıcının Ayarlar'dan
  # kapattığı güvenlik duvarı yeniden açılmaz
  [ "${ANGORA_GUNCELLEME:-0}" = 1 ] || sed -i 's/^ENABLED=.*/ENABLED=yes/' "$R/etc/ufw/ufw.conf"
  servis_ac ufw.service
fi
# sudo parola sorarken yazılan her karakter için * göster (yeni kullanıcı "klavye çalışmıyor" sanmasın)
printf 'Defaults pwfeedback\n' > "$R/etc/sudoers.d/angora-ayar"; chmod 440 "$R/etc/sudoers.d/angora-ayar"
# AppArmor hizmeti açık (çekirdek LSM listesinde etkin)
servis_ac apparmor.service
# İlk kalıplarda evince'in yerel AppArmor eki yanlışlıkla tek bir dosya yolu içeriyordu (izin harfi yok): profil
# okunamıyor, apparmor.service her açılışta başarısız oluyor, belge görüntüleyici korumasız kalıyordu
AE="$R/etc/apparmor.d/local/usr.bin.evince"
if [ -f "$AE" ] && [ "$(cat "$AE")" = /usr/bin/gtk-update-icon-cache ]; then : > "$AE"; fi

# ── Yazı tipi işleme (GTK/libadwaita ayarları; fontconfig zaten gri tonlu yumuşatma + hafif ipucu) ──
mkdir -p "$R/etc/dconf/db/local.d"
cat > "$R/etc/dconf/db/local.d/10-angora-sistem" <<'EOF'
[org/gnome/desktop/interface]
font-antialiasing='grayscale'
font-hinting='slight'
clock-format='24h'

[org/gnome/desktop/privacy]
report-technical-problems=false
send-software-usage-stats=false
EOF
ch dconf update >/dev/null 2>&1 || true

# ── Açılış yükleyicisi (GRUB) teması: logo, simgeli liste, geri sayım çubuğu (BIOS ve UEFI) ──
# Görseller ve yazı tipleri hazır gelir (grub/uret.py). Kurucu (angora-kur) /boot/grub/themes/angora'ya kopyalar
# (şifreli diskte kök bölümü GRUB okuyamaz); kurulu sistemde güncelleme bu betiğin sonunda kopyalar.
GT="$R/usr/share/grub/themes/angora"
rm -rf "$GT"; mkdir -p "$GT"
cp -r "$D"/grub/icons "$D"/grub/*.png "$D"/grub/*.pf2 "$D"/grub/theme*.txt "$GT/"
mkdir -p "$R/etc/default/grub.d"
cat > "$R/etc/default/grub.d/angora-menu.cfg" <<'EOF'
# AngoraOS: menü yalnız başka bir işletim sistemi varsa görünür (30_os-prober bulunca açar); tek sistemde gizlidir,
# açılırken Esc'ye basınca gelir. Kurucunun yazdığı süreler dışında elle verilen ayara ve elle eklenen girdilere dokunulmaz.
case "${GRUB_TIMEOUT_STYLE:-}/${GRUB_TIMEOUT:-}" in
  menu/5|hidden/1)
    if [ "${GRUB_DISABLE_OS_PROBER:-false}" != true ] && grep -q 'AngoraOS: çift sistem' /etc/grub.d/30_os-prober 2>/dev/null &&
       ! grep -qs '^[[:space:]]*\(menuentry\|submenu\)' /etc/grub.d/40_custom /boot/grub/custom.cfg; then
      GRUB_TIMEOUT_STYLE=hidden; GRUB_TIMEOUT=1
    fi ;;
esac
# Menü düz yazıdır (BIOS ve UEFI): grafik menü (tema, yazı tipleri, simgeler) kurtarma girdileriyle birlikte GRUB'u
# menüden çıkarken kilitliyor; siyah ekran, hangi girdi (Windows dahil) seçilirse seçilsin. BIOS'ta sanal makinede
# oluşturuldu, UEFI'de gerçek bilgisayarda görüldü (forum 65, 0.10.38-0.10.43). Ekran kipi çekirdeğe geçerken seçilir.
GRUB_TERMINAL_OUTPUT=console; GRUB_GFXPAYLOAD_LINUX=auto
EOF

# ── Sürüm dosyası os-release ile aynı olsun ──────────────────────
V=$(sed -n 's/^VERSION_ID="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' "$R/usr/lib/os-release" 2>/dev/null | head -1)
[ -n "$V" ] && echo "$V" > "$R/etc/angora_version"

# ── Sanal makine konuk araçları (VMware, VirtualBox VMSVGA, QEMU/Proxmox) ──
# Wayland'de VMware penceresine sığdırma, sistem vmtoolsd'nin resolutionKMS eklentisiyle olur: önerilen çözünürlüğü
# vmwgfx'e o yazar, oturumdaki angora-vm-ekran uygular. (X11'e özgü vmware-user/resolutionSet Wayland'de çalışmaz.)
# Hizmetler yalnız kendi sanal makinelerinde çalışır (ConditionVirtualization / udev); gerçek bilgisayarda boşta kalır.
if [ -d "$R/etc/vmware-tools" ]; then
  T="$R/etc/vmware-tools/tools.conf"
  touch "$T"
  if ! grep -q '^\[resolutionKMS\]' "$T"; then
    printf '\n# AngoraOS: Wayland oturumunda pencereye sığdırma\n[resolutionKMS]\nenable=true\n' >> "$T"
  fi
fi
servis_ac open-vm-tools.service spice-vdagentd.socket qemu-guest-agent.service

# ── Açılış menüsü: diğer sistemler sade adlarla ──────────────────
# os-prober "Windows Boot Manager (/dev/nvme0n1p1 üzerinde)" yazar; menüde yalnız "Windows" görünsün.
OP="$R/etc/grub.d/30_os-prober"
if [ -f "$OP" ] && ! grep -q 'AngoraOS: sade ad' "$OP"; then
  sed -i 's|onstr="$(gettext_printf "(on %s)" "${DEVICE}")"|onstr=""|' "$OP"
  sed -i '/gettext_printf "Found %s on %s\\n" "${LONGNAME}" "${DEVICE}" >&2/a\
  # AngoraOS: sade ad\
  case "${LONGNAME}" in "Windows Boot Manager"|Windows*) LONGNAME="Windows" ;; esac' "$OP"
  sed -i 's|"${LONGNAME} $onstr"|"${LONGNAME}"|g' "$OP"
fi
# Başka sistem bulununca menü 5 saniye görünsün (tek sistemde gizli: grub.d/angora-menu.cfg)
if [ -f "$OP" ] && ! grep -q 'AngoraOS: çift sistem' "$OP"; then
  sed -i 's/^  if \[ "$quick_boot" = 1 \] && \[ "x${found_other_os}" != "x" \]; then$/  if [ "x${found_other_os}" != "x" ]; then  # AngoraOS: çift sistem/
s/^if \[ "\\${timeout}" = 0 \]; then$/if [ "\\${timeout}" -lt 5 ]; then/; s/^  set timeout=10$/  set timeout=5/' "$OP"
fi
# Windows'u GRUB içinden zincirleme açmak BitLocker'a "açılış değişti" dedirtir (kurtarma anahtarı ister).
# Aynı EFI bölümündeki Windows, angora-windows.efi ile bilgisayarın kendi açılışından başlatılır (bkz. efi/).
if [ -f "$D/efi/angora-windows.efi" ]; then
  install -Dm644 "$D/efi/angora-windows.efi" "$R/usr/lib/angora/efi/angora-windows.efi"
  install -Dm755 "$D/efi/angora-windows-girdi" "$R/usr/lib/angora/angora-windows-girdi"
  if [ -f "$OP" ] && ! grep -q 'angora-windows-girdi' "$OP"; then
    sed -i 's|^\tchainloader ${EFIPATH}$|$(/usr/lib/angora/angora-windows-girdi "${DEVICE}" "${EFIPATH}" 2>/dev/null)\n\tchainloader ${EFIPATH}|' "$OP"
  fi
fi
# AngoraOS'un kendi girdileri: "AngoraOS GNU/Linux" yerine "AngoraOS"; GRUB'un Türkçe çevirisinde olmayan
# "Advanced options for…", "…, with Linux …" ve "UEFI Firmware Settings" sistem diline göre yazılır.
L10="$R/etc/grub.d/10_linux"
if [ -f "$L10" ] && ! grep -q 'AngoraOS: menü dili' "$L10"; then
  sed -i 's/^    Ubuntu|Kubuntu|\*GNU\/Linux)$/    Ubuntu|Kubuntu|AngoraOS|*GNU\/Linux)/' "$L10"
  sed -i '0,/^set -e$/s//set -e\
# AngoraOS: menü dili\
case "${LANG:-}" in\
  tr*) A_ILERI="%s için gelişmiş seçenekler"; A_SURUM="%s (Linux %s)" ;;\
  *) A_ILERI="Advanced options for %s"; A_SURUM="%s, with Linux %s" ;;\
esac/' "$L10"
  sed -i 's|gettext_printf "Advanced options for %s" "${OS}"|printf "$A_ILERI" "${OS}"|; s|title="$(gettext_printf "%s, with Linux %s" "${os}" "${version}")"|title="$(printf "$A_SURUM" "${os}" "${version}")"|' "$L10"
fi
# Düz yazı menüsünde ş, ğ, ı harfleri olmayabilir: başlık bu harfler olmadan yazılır
if [ -f "$L10" ] && ! grep -q 'AngoraOS: düz yazı' "$L10"; then
  sed -i '/^  \*) A_ILERI=/{n;s/^esac$/esac\
case "${LANG:-}" in tr*) A_ILERI="%s icin gelismis secenekler" ;; esac  # AngoraOS: düz yazı/}' "$L10"
fi
[ -f "$L10" ] && sed -i 's/tr\*) \[ -d \/sys\/firmware\/efi \] || A_ILERI=/tr*) A_ILERI=/' "$L10"   # 0.10.42-0.10.43: yalnız BIOS'taydı
# Dil, güncelleme aracının ortamından değil sistem ayarından okunur (paket kurulurken LANG=C olabiliyor)
for f in "$L10" "$R/etc/grub.d/30_uefi-firmware"; do
  [ -f "$f" ] && sed -i 's|^case "${LANG:-}" in|case "$(. /etc/default/locale 2>/dev/null; echo "${LANG:-tr_TR.UTF-8}")" in|' "$f"
done
# "Linux … yükleniyor" satırları açılışta ekrana iri harflerle basılmasın; alt menü ve UEFI girdisi simgeli olsun
if [ -f "$L10" ]; then
  sed -i 's/^quiet_boot="0"$/quiet_boot="1"/' "$L10"
  # GRUB'un kendi yazdığı "`AngoraOS' önyükleniyor" satırı da çekirdek yüklenirken ekranda kalmasın
  grep -q 'AngoraOS: ekranı temizle' "$L10" ||
    sed -i "/^      echo \"menuentry '.*gnulinux-simple-/a\\      echo '	clear' | sed \"s/^/\$submenu_indentation/\"  # AngoraOS: ekranı temizle" "$L10"
  sed -i "/^    echo \"submenu '/{/--class/! s/ \\\\\$menuentry_id_option 'gnulinux-advanced/ --class advanced&/}" "$L10"
fi
UF="$R/etc/grub.d/30_uefi-firmware"
if [ -f "$UF" ] && ! grep -q 'AngoraOS: menü dili' "$UF"; then
  sed -i 's|^LABEL="UEFI Firmware Settings"$|# AngoraOS: menü dili\
case "$(. /etc/default/locale 2>/dev/null; echo "${LANG:-tr_TR.UTF-8}")" in tr*) LABEL="UEFI ayarlari" ;; *) LABEL="UEFI Firmware Settings" ;; esac|' "$UF"
fi

[ -f "$UF" ] && sed -i 's/LABEL="UEFI ayarları"/LABEL="UEFI ayarlari"/' "$UF"
[ -f "$UF" ] && sed -i "s/menuentry '\$LABEL' \\\\\$menuentry_id_option/menuentry '\$LABEL' --class efi \\\\\$menuentry_id_option/" "$UF"

# ── İnternetten kurtarma (açılış menüsünde "AngoraOS Kurtarma (İnternet)") ──
[ -f "$D/../kurtarma/kur.sh" ] && bash "$D/../kurtarma/kur.sh" "$R"

# ── Saat: internetten otomatik eşitleme (systemd-timesyncd) ──────
# 0.6.2'ye kadar eşitleme hizmeti kurulu değildi: saat yalnız donanım saatine güveniyordu (Windows'la ikili
# kurulumda ya da pil bitince saat kayıyordu). Bir kez açılır; sonra Ayarlar → Tarih ve Saat'teki seçim korunur.
if [ -f "$R/usr/lib/systemd/system/systemd-timesyncd.service" ] || [ -f "$R/lib/systemd/system/systemd-timesyncd.service" ]; then
  mkdir -p "$R/etc/systemd/timesyncd.conf.d" "$R/var/lib/angora"
  cat > "$R/etc/systemd/timesyncd.conf.d/10-angora.conf" <<'EOF'
# AngoraOS: Türkiye'ye yakın ve genel saat sunucuları
[Time]
NTP=0.tr.pool.ntp.org 1.tr.pool.ntp.org time.cloudflare.com
FallbackNTP=0.debian.pool.ntp.org 1.debian.pool.ntp.org 2.debian.pool.ntp.org
EOF
  if [ ! -e "$R/var/lib/angora/saat-esitleme.acildi" ]; then
    servis_ac systemd-timesyncd.service
    # Çalışan sistemde (güncelleme) hemen başlat; ISO derlemesinde (chroot) açılışta etkin olur
    if [ "$R" = / ] && [ -d /run/systemd/system ]; then
      timedatectl set-ntp true >/dev/null 2>&1 || systemctl start systemd-timesyncd >/dev/null 2>&1 || true
    fi
    : > "$R/var/lib/angora/saat-esitleme.acildi"
  fi
fi

# ── Bluetooth ────────────────────────────────────────────────────
# Eşleştirme ajanı kabukta (desktop/angora/bt_arka.py). Daha önce eşleşmiş ama kendini sıfırlamış cihaz yeniden
# eşleşmek isterse BlueZ sessizce reddediyordu (JustWorksRepairing=never): artık eşleştirme kartıyla sorulur.
[ -f "$R/etc/bluetooth/main.conf" ] && sed -i 's/^#\?JustWorksRepairing *=.*/JustWorksRepairing = confirm/' "$R/etc/bluetooth/main.conf"

echo "AngoraOS sistem ayarları uygulandı: $R"

# ── Açılış menüsü: güncellemede yeni tema ve girdiler hemen uygulansın (yalnız değiştiyse) ──
# Kurulum sırasındaki güncellemede de çalışır (hedefin /boot'u hazırdır); canlı oturumda /boot/grub/grub.cfg yoktur.
if [ "$R" = / ] && [ -f /boot/grub/grub.cfg ] && [ -f /boot/grub/themes/angora/theme.txt ] && command -v update-grub >/dev/null; then
  IZ=$(find "$GT" /etc/default/grub.d/angora-menu.cfg "$L10" "$UF" "$OP" /etc/grub.d/42_angora_kurtarma -type f 2>/dev/null | LC_ALL=C sort | xargs -r sha256sum | sha256sum | cut -d' ' -f1 || true)
  if [ "$(cat /var/lib/angora/grub-tema.iz 2>/dev/null)" != "$IZ" ]; then
    # Önce yanına kopyala, sonra yer değiştir: yarıda kalırsa menü temasız kalmasın
    rm -rf /boot/grub/themes/angora.yeni
    if cp -r "$GT" /boot/grub/themes/angora.yeni && rm -rf /boot/grub/themes/angora &&
       mv /boot/grub/themes/angora.yeni /boot/grub/themes/angora && update-grub >/dev/null 2>&1; then
      mkdir -p /var/lib/angora; echo "$IZ" > /var/lib/angora/grub-tema.iz
    else echo "UYARI: açılış menüsü yenilenemedi"; fi
  fi
fi
