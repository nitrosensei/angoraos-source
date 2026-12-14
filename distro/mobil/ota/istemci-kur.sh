#!/usr/bin/env bash
# AngoraOS Mobile kablosuz güncelleme (OTA) istemcisini bir kök dizine kurar: güven anahtarları (yalnız AÇIK yarılar),
# systemd birimleri, polkit kuralı, ayar dosyası. ozellestir.sh görüntüye kurarken çağırır; geliştirmede tablete de
# aynen uygulanabilir (kök "/": `sudo bash istemci-kur.sh / <depo>`; birimler sonra `systemctl daemon-reload`).
# Arka uç kodu desktop/angora/mobil_guncelleme.py ve desktop/bin/angora-guncelleme (kabuk-kur.sh kopyalar).
#
#   istemci-kur.sh <kök_dizin> [depo_kökü]
set -euo pipefail
R="${1:?kök dizin}"
DEPO="${2:-$(cd "$(dirname "$0")/../../.." && pwd)}"

# ── Güven: depo anahtarı (bildirimi doğrular, sqv) + kurtarma anahtarı (paket bilgisini doğrular, openssl) ──
install -Dm644 "$DEPO/distro/paket/angora-archive-keyring.asc" "$R/usr/share/angora/guncelleme/angora-archive-keyring.asc"
install -Dm644 "$DEPO/distro/kurtarma/kurtarma-genel.pem" "$R/usr/share/angora/guncelleme/kurtarma-genel.pem"
grep -q "PRIVATE KEY" "$R/usr/share/angora/guncelleme/"* && { echo "HATA: gizli anahtar kopyalanmaya çalışıldı" >&2; exit 1; }

mkdir -p "$R/etc/angora" "$R/var/lib/angora/guncelleme" "$R/etc/systemd/system/timers.target.wants" \
  "$R/usr/lib/systemd/user" "$R/etc/systemd/user/default.target.wants" "$R/etc/systemd/user/timers.target.wants" \
  "$R/usr/share/polkit-1/actions" "$R/usr/share/polkit-1/rules.d"
[ -f "$R/etc/angora/guncelleme.conf" ] || printf '# Ayarlar → Yazılım Güncelleme (AngoraOS Mobile)\nDENETLE=1\nINDIR=1\nGECE=0\n' \
  > "$R/etc/angora/guncelleme.conf"

# ── Birimler (kök): denetle, indir (yukle), saatlik zamanlayıcı ──
cat > "$R/etc/systemd/system/angora-guncelleme-denetle.service" <<'EOF'
[Unit]
Description=AngoraOS güncellemelerini denetle
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Nice=10
TimeoutStartSec=5min
ExecStart=/usr/lib/angora/angora-guncelleme denetle
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-yukle.service" <<'EOF'
[Unit]
Description=AngoraOS güncellemesini indir ve doğrula
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=12h
ExecStart=/usr/lib/angora/angora-guncelleme yukle
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-zamanli.service" <<'EOF'
[Unit]
Description=AngoraOS güncelleme zamanlayıcısı (denetle, Wi-Fi + şarjda indir, gece kur)
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
Nice=10
IOSchedulingClass=idle
TimeoutStartSec=12h
ExecStart=/usr/lib/angora/angora-guncelleme zamanli
EOF
cat > "$R/etc/systemd/system/angora-guncelleme-zamanli.timer" <<'EOF'
[Unit]
Description=AngoraOS güncelleme zamanlayıcısı (saatte bir)

[Timer]
OnBootSec=10min
OnCalendar=hourly
RandomizedDelaySec=10min

[Install]
WantedBy=timers.target
EOF
ln -sf /etc/systemd/system/angora-guncelleme-zamanli.timer "$R/etc/systemd/system/timers.target.wants/angora-guncelleme-zamanli.timer"

# ── Oturum: "AngoraOS Mobile 0.8 hazır" / "yüklendi" bildirimi ──
cat > "$R/usr/lib/systemd/user/angora-guncelleme-bildir.service" <<'EOF'
[Unit]
Description=Güncelleme bildirimi

[Service]
Type=oneshot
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
Description=Oturum açılınca güncelleme sonucunu ve bekleyen güncellemeyi bildir

[Timer]
OnStartupSec=2min

[Install]
WantedBy=timers.target
EOF
ln -sf /usr/lib/systemd/user/angora-guncelleme-bildir.path "$R/etc/systemd/user/default.target.wants/angora-guncelleme-bildir.path"
ln -sf /usr/lib/systemd/user/angora-guncelleme-bildir.timer "$R/etc/systemd/user/timers.target.wants/angora-guncelleme-bildir.timer"

# ── Yetki: tabletin sahibi (sudo grubu, etkin oturum) güncellemeyi parola sormadan denetler, indirir, kurar
#    (iPadOS gibi). Kurulan şey her zaman imzası doğrulanmış AngoraOS paketidir; arka uç başka bir şey kurmaz. ──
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
    <message xml:lang="tr">Güncellemeleri yüklemek için parolanızı girin</message>
    <icon_name>system-software-update</icon_name>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-guncelleme</annotate>
  </action>
</policyconfig>
EOF
cat > "$R/usr/share/polkit-1/rules.d/50-angora-guncelleme-mobil.rules" <<'EOF'
// AngoraOS Mobile: tabletin sahibi güncellemeleri parola sormadan denetler, indirir ve kurar (iPadOS gibi).
polkit.addRule(function (action, subject) {
    if (!subject.local || !subject.active || !subject.isInGroup("sudo"))
        return polkit.Result.NOT_HANDLED;
    if (action.id === "org.angoraos.guncelleme")
        return polkit.Result.YES;
    if (action.id === "org.freedesktop.systemd1.manage-units" && action.lookup("verb") === "start" &&
        /^angora-guncelleme-(denetle|yukle)\.service$/.test(action.lookup("unit") || ""))
        return polkit.Result.YES;
    return polkit.Result.NOT_HANDLED;
});
EOF
echo "OTA istemcisi kuruldu: $R" >&2
