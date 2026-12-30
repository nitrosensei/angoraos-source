#!/usr/bin/env bash
# Başka kaynaklı uygulamaların (GTK 3/4, libadwaita, Qt, Flatpak, Chrome) AngoraOS penceresiyle görünmesi için sistem
# parçaları. Masaüstü (desktop/kur.sh) ve mobil (distro/mobil/kabuk-kur.sh) aynı betiği çağırır.
# Kullanıcı tarafı (renkler, gsettings, kdeglobals, Flatpak izinleri) oturum açılınca ve Ayarlar → Görünüm
# değişince bin/angora-uygulama-uyum'dan uygulanır.
#
# Kullanım: uyum-kur.sh <desktop_dizini> <kök_dizin> [qt-dekor.so]
#   qt-dekor.so: önceden derlenmiş Qt Wayland çerçevesi (desktop/qt-dekor). Verilmezse ve kökte derleme araçları
#   varsa chroot içinde derlenir; ikisi de yoksa atlanır (Qt uygulamaları Qt'nın adwaita çerçevesiyle açılır).
set -euo pipefail
D="${1:?desktop dizini}"; R="${2:?kök dizin}"; SO="${3:-}"
log() { echo "uyum-kur: $*" >&2; }

# ── GTK 3 teması: adw-gtk3 (libadwaita görünümü, adlı renkleri bizim gtk.css'imizle Angora renklerine döner) ──
# Debian trixie'de paket yok, Droidian'daki eski (4.8): sürümü sabit kopya depoda (desktop/tema, GPL-3.0/LGPL-2.1)
rm -rf "$R/usr/share/themes/adw-gtk3" "$R/usr/share/themes/adw-gtk3-dark"
mkdir -p "$R/usr/share/themes"
tar -xJf "$D/tema/adw-gtk3v6.5.tar.xz" -C "$R/usr/share/themes"
[ -d "$R/usr/share/themes/adw-gtk3" ] || log "UYARI: adw-gtk3 açılamadı"

# ── xdg-desktop-portal Settings arka ucu (koyu/açık + vurgu rengi + karşıtlık, angora-uygulama-uyum portal) ──
mkdir -p "$R/usr/share/xdg-desktop-portal/portals" "$R/usr/share/dbus-1/services"
cat > "$R/usr/share/xdg-desktop-portal/portals/angora.portal" <<'EOF'
[portal]
DBusName=org.freedesktop.impl.portal.desktop.angora
Interfaces=org.freedesktop.impl.portal.Settings
UseIn=Angora
EOF
cat > "$R/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.angora.service" <<'EOF'
[D-BUS Service]
Name=org.freedesktop.impl.portal.desktop.angora
Exec=/usr/lib/angora/angora-uygulama-uyum portal
EOF
# XDG_CURRENT_DESKTOP=Angora:GNOME → angora-portals.conf. Masaüstünde kur.sh yazar (ekran görüntüsü vb. kde);
# yoksa (mobil) burada. Ayarlar her iki durumda bizim arka uçtan, sonra gtk'dan (düğme düzeni, yazı tipi…).
CONF="$R/usr/share/xdg-desktop-portal/angora-portals.conf"
if [ -f "$CONF" ]; then
  if grep -q '^org.freedesktop.impl.portal.Settings=' "$CONF"; then
    sed -i 's/^org.freedesktop.impl.portal.Settings=.*/org.freedesktop.impl.portal.Settings=angora;gtk/' "$CONF"
  else
    echo 'org.freedesktop.impl.portal.Settings=angora;gtk' >> "$CONF"
  fi
else
  printf '[preferred]\ndefault=gtk\norg.freedesktop.impl.portal.Settings=angora;gtk\n' > "$CONF"
fi

# ── GTK varsayılanları: adw-gtk3, Inter; düğmeler solda (tablet kipinde calistir.py boşaltır) ──
for v in 3.0 4.0; do
  f="$R/etc/gtk-$v/settings.ini"
  [ -f "$f" ] || { mkdir -p "$(dirname "$f")"; printf '[Settings]\n' > "$f"; }
  for kv in "gtk-font-name=Inter 10" "gtk-decoration-layout=close,minimize,maximize:"; do
    k="${kv%%=*}"; grep -q "^$k=" "$f" || sed -i "/^\[Settings\]/a $kv" "$f"
  done
  if [ "$v" = 3.0 ]; then
    if grep -q "^gtk-theme-name=" "$f"; then sed -i "s/^gtk-theme-name=.*/gtk-theme-name=adw-gtk3-dark/" "$f"; else sed -i '/^\[Settings\]/a gtk-theme-name=adw-gtk3-dark' "$f"; fi
  fi
done
mkdir -p "$R/etc/dconf/db/local.d"
cat > "$R/etc/dconf/db/local.d/10-angora-uyum" <<'EOF'
# angora-uygulama-uyum: başka kaynaklı uygulamalar Angora görünümüyle (kullanıcı ayarı Ayarlar → Görünüm'den yazılır)
[org/gnome/desktop/interface]
gtk-theme='adw-gtk3-dark'
font-name='Inter 10'
accent-color='blue'

[org/gnome/desktop/wm/preferences]
titlebar-font='Inter Semi-Bold 10'
EOF
# İskelet: eski /usr/share/angora/gtk.css bağlantıları yeni kullanıcıya geçmesin (dosyayı oturumda uyum yazar)
for v in 3.0 4.0; do
  [ -L "$R/etc/skel/.config/gtk-$v/gtk.css" ] && rm -f "$R/etc/skel/.config/gtk-$v/gtk.css"
done

# ── Qt Wayland çerçevesi (yalnız sunucu tarafı çerçeve olmayan yerde kullanılır: mobil phoc) ──
QTD=$(ls -d "$R"/usr/lib/*/qt6/plugins 2>/dev/null | head -1 || true)
if [ -n "$QTD" ]; then
  if [ -n "$SO" ] && [ -f "$SO" ]; then
    install -Dm644 "$SO" "$QTD/wayland-decoration-client/libangora.so"
  elif [ -d "$D/qt-dekor" ] && [ -x "$R/usr/bin/cmake" ] && [ -x "$R/usr/bin/g++" ] && [ -d "$R/usr/include/$(basename "$(dirname "$(dirname "$QTD")")")/qt6/QtWaylandClient" ]; then
    rm -rf "$R/tmp/angora-qt-dekor"; cp -r "$D/qt-dekor" "$R/tmp/angora-qt-dekor"
    if chroot "$R" sh -c 'cmake -S /tmp/angora-qt-dekor -B /tmp/angora-qt-dekor/b -DCMAKE_BUILD_TYPE=Release && make -C /tmp/angora-qt-dekor/b' >"$R/tmp/angora-qt-dekor.log" 2>&1; then
      install -Dm644 "$R/tmp/angora-qt-dekor/b/libangora.so" "$QTD/wayland-decoration-client/libangora.so"
    else
      log "UYARI: Qt çerçevesi derlenemedi (/tmp/angora-qt-dekor.log)"
    fi
    rm -rf "$R/tmp/angora-qt-dekor"
  fi
fi
[ -d "$R/etc/dconf/db/local.d" ] && chroot "$R" dconf update >/dev/null 2>&1 || true
log "tamam"
