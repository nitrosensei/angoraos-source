#!/usr/bin/env bash
# Gizlilik altyapısı: Analiz ve İyileştirmeler (angora-tani) ve Konum Servisleri (GeoClue + kabuk izin ajanı).
# desktop/kur.sh sonunda çağrılır. Kullanım: gizlilik/kur.sh <rootfs>
# İkisi de VARSAYILAN KAPALI gelir: tanılama hizmeti etkin değildir (izin dosyası da yoktur), GeoClue maskelidir.
# Kullanıcı ilk açılış yardımcısında ya da Ayarlar → Gizlilik ve Güvenlik'te açar (/usr/lib/angora/angora-gizlilik).
set -euo pipefail
R="$1"

# ── Analiz ve İyileştirmeler ─────────────────────────────────────
# Kendi sistem hesabıyla çalışır; sistem günlüğünü (çökme kayıtları) okuyabilmesi için systemd-journal grubunda.
mkdir -p "$R/usr/lib/sysusers.d"
cat > "$R/usr/lib/sysusers.d/angora-tani.conf" <<'EOF'
# AngoraOS Analiz ve İyileştirmeler (yalnız kullanıcı izin verdiyse çalışır)
u angora-tani - "AngoraOS tanılama" /var/lib/angora-tani /usr/sbin/nologin
m angora-tani systemd-journal
EOF
command -v systemd-sysusers >/dev/null && systemd-sysusers --root="$R" 2>/dev/null || true   # olmazsa açılışta systemd-sysusers.service oluşturur

cat > "$R/etc/systemd/system/angora-tani.service" <<'EOF'
[Unit]
Description=AngoraOS Analiz ve İyileştirmeler (yalnız kullanıcı izin verdiyse)
Documentation=file:///usr/lib/python3/dist-packages/angora/tani.py
After=network-online.target systemd-journald.service
Wants=network-online.target
ConditionPathExists=/etc/angora/tani.json

[Service]
Type=simple
User=angora-tani
Group=angora-tani
SupplementaryGroups=systemd-journal
# İzin dosyasında "acik": true yoksa hizmet hiç başlamaz
ExecCondition=/usr/bin/python3 -m angora.tani kosul
ExecStart=/usr/bin/python3 -m angora.tani servis
StateDirectory=angora-tani
StateDirectoryMode=0750
UMask=0027
Restart=on-failure
RestartSec=120
Nice=10
IOSchedulingClass=idle
MemoryMax=160M
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
ProtectClock=yes
ProtectHostname=yes
NoNewPrivileges=yes
CapabilityBoundingSet=
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
RestrictNamespaces=yes
RestrictRealtime=yes
LockPersonality=yes
SystemCallArchitectures=native

[Install]
WantedBy=multi-user.target
EOF
# Etkin değil: angora-gizlilik "tani ac" açar
# Güncellemede dokunulmaz: kullanıcı açtıysa açık kalır
[ "${ANGORA_GUNCELLEME:-0}" = 1 ] || rm -f "$R/etc/systemd/system/multi-user.target.wants/angora-tani.service"

# Rapor kuyruğu ve gönderilen raporlar: hizmet hesabı (angora-tani) yazar, dosyalar 0640, klasörler 0750.
# Ayarlar'daki listeyi gösterebilmek için yalnız yönetici hesapları (sudo grubu) ACL ile okuyabilir — oturumu
# kapatıp açmaya ya da parolaya gerek kalmadan. Diğer (standart) kullanıcılar okuyamaz.
mkdir -p "$R/usr/lib/tmpfiles.d"
cat > "$R/usr/lib/tmpfiles.d/angora-tani.conf" <<'EOF'
# AngoraOS Analiz ve İyileştirmeler: raporlar yalnız hizmete ve yöneticilere (sudo) okunur
d  /var/lib/angora-tani            0750 angora-tani angora-tani -
d  /var/lib/angora-tani/kuyruk     0750 angora-tani angora-tani -
d  /var/lib/angora-tani/gonderilen 0750 angora-tani angora-tani -
a+ /var/lib/angora-tani - - - - group:sudo:r-x,default:user::rwx,default:group::r-x,default:group:sudo:r-x,default:other::---,default:mask::r-x
a+ /var/lib/angora-tani/kuyruk - - - - group:sudo:r-x,default:user::rwx,default:group::r-x,default:group:sudo:r-x,default:other::---,default:mask::r-x
a+ /var/lib/angora-tani/gonderilen - - - - group:sudo:r-x,default:user::rwx,default:group::r-x,default:group:sudo:r-x,default:other::---,default:mask::r-x
EOF

# ── Çekirdek paniği sonrası (bin/angora-panik) ───────────────────
# Panik ekranının dilini sistem diline ayarlar; systemd-pstore'un arşivlediği panik kaydını sade özete çevirir
# (/var/lib/angora-panik/son.json, oturum açılınca "Bilgisayarınız bir sorun nedeniyle yeniden başlatıldı"
# penceresi). Tanılama kuyruğuna yalnız Analiz ve İyileştirmeler açıksa girer (angora-tani üzerinden).
cat > "$R/etc/systemd/system/angora-panik.service" <<'EOF'
[Unit]
Description=AngoraOS çekirdek paniği sonrası rapor ve panik ekranı dili
After=systemd-pstore.service systemd-journald.service local-fs.target systemd-modules-load.service
Wants=systemd-pstore.service

[Service]
Type=oneshot
ExecStart=/usr/lib/angora/angora-panik sistem
StateDirectory=angora-panik
StateDirectoryMode=0755
Nice=10

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sfn ../angora-panik.service "$R/etc/systemd/system/multi-user.target.wants/angora-panik.service"
# drm modülü hizmetten sonra yüklenirse (ör. ekran kartı sürücüsü geç gelirse) dil yine ayarlansın
mkdir -p "$R/usr/lib/udev/rules.d"
cat > "$R/usr/lib/udev/rules.d/90-angora-panik.rules" <<'EOF'
ACTION=="add", SUBSYSTEM=="module", KERNEL=="drm", RUN+="/usr/lib/angora/angora-panik dil"
EOF

# ── Konum Servisleri ─────────────────────────────────────────────
# Varsayılan kapalı: GeoClue maskeli (D-Bus ile bile başlatılamaz), hiçbir uygulama konum alamaz.
mkdir -p "$R/etc/angora" "$R/etc/geoclue/conf.d" "$R/etc/dconf/db/local.d"
[ -f "$R/etc/angora/konum.json" ] || printf '{\n "acik": false,\n "wifi": true,\n "gps": true,\n "ip": true\n}\n' > "$R/etc/angora/konum.json"
chmod 644 "$R/etc/angora/konum.json"
if grep -q '"acik": true' "$R/etc/angora/konum.json"; then AC=true; else AC=false; fi
cat > "$R/etc/geoclue/conf.d/90-angora.conf" <<EOF
# AngoraOS: Ayarlar → Gizlilik ve Güvenlik → Konum Servisleri (angora-gizlilik yazar; elle değiştirmeyin)
[agent]
whitelist=geoclue-demo-agent;gnome-shell;io.elementary.desktop.agent-geoclue2;sm.puri.Phosh;lipstick;angora-kabuk

[wifi]
enable=$AC
url=https://api.beacondb.net/v1/geolocate
submit-data=false

[modem-gps]
enable=$AC

[3g]
enable=$AC

[cdma]
enable=$AC

[network-nmea]
enable=false

[static-source]
enable=false

[compass]
enable=true

[angora-widget]
allowed=true
system=false
users=
EOF
printf "[org/gnome/system/location]\nenabled=%s\nmax-accuracy-level='exact'\n" "$AC" > "$R/etc/dconf/db/local.d/60-angora-konum"
command -v chroot >/dev/null && chroot "$R" dconf update 2>/dev/null || true
if [ "$AC" = false ]; then
  ln -sfn /dev/null "$R/etc/systemd/system/geoclue.service"
fi

# ── Yetki (macOS gibi): KAPATMAK parolasız, AÇMAK yönetici parolası ister (5 dk hatırlanır) ──
# Kapatma/temizleme: angora-gizlilik (açma isteğini pkexec'ten gelirse reddeder). Açma: angora-gizlilik-ac.
# İlk açılış yardımcısının onayı angora-ilk-bitir içinde zaten kök olarak uygulanır; orada ayrıca parola sorulmaz.
mkdir -p "$R/usr/share/polkit-1/actions"
cat > "$R/usr/share/polkit-1/actions/org.angoraos.gizlilik.policy" <<'POL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>AngoraOS</vendor>
  <vendor_url>https://angora.org.tr</vendor_url>
  <action id="org.angoraos.gizlilik.kapat">
    <description>Turn off AngoraOS privacy features</description>
    <description xml:lang="tr">AngoraOS'ta paylaşımı ya da konumu kapat</description>
    <message>Authentication is required to change privacy settings</message>
    <message xml:lang="tr">Gizlilik ayarlarını değiştirmek için parolanızı girin</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>yes</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-gizlilik</annotate>
  </action>
  <action id="org.angoraos.gizlilik.ac">
    <description>Turn on analytics sharing or Location Services</description>
    <description xml:lang="tr">Analiz paylaşımını ya da Konum Servisleri'ni aç</description>
    <message>Administrator authentication is required to turn this on</message>
    <message xml:lang="tr">Bunu açmak için yönetici parolasını girin</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-gizlilik-ac</annotate>
  </action>
</policyconfig>
POL
echo "Gizlilik altyapısı kuruldu (tanılama ve konum varsayılan kapalı)"
