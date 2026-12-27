#!/usr/bin/env bash
# AngoraOS Mobile kök dosya sistemi (arm64, Debian 13 trixie + Droidian 101 donanım katmanı).
#
# Kullanım (derleme kapsayıcısı, root):  rootfs.sh <aygıt> [iş_dizini]       ör. rootfs.sh x606f
#   Çıktı: <iş_dizini>/rootfs  (öntanımlı iş dizini /root/mobil/is/<aygıt>-api<API>)
#
# Katmanlar (docs/mobil.md, "Mimari"):
#   1. Debian trixie + Droidian 101 anlık görüntüsü (tek depo: releases.droidian.org/snapshots/<sürüm>, imzalı)
#   2. Android donanım katmanı: adaptation-hybris-api<API> (libhybris, lxc-android, ses/ağ köprüleri) +
#      android-system-gsi-<API> (Android 9/10 "system" görüntüsü; donanım hizmetlerini kap içinde çalıştırır)
#   3. Ekran: phoc (wlroots 0.17 + hwcomposer arka ucu, Droidian) + squeekboard (ekran klavyesi)
#   4. Angora Kabuk (PySide6 + QML, layer-shell) → kabuk-kur.sh
#   5. Aygıt katmanı: aygit/<aygıt>/kok (udev kuralları, Wi-Fi açma, güç düğmesi…)
#
# Gerekenler: mmdebstrap, arm64 için qemu (binfmt_misc kaydı ana makinede, "F" bayraklı; bkz. docs/mobil.md).
set -euo pipefail
BU="$(cd "$(dirname "$0")" && pwd)"
DEPO="$(cd "$BU/../.." && pwd)"
AYGIT="${1:?aygıt adı gerekli (ör. x606f)}"
[ -f "$BU/aygit/$AYGIT/aygit.conf" ] || { echo "aygıt yok: $BU/aygit/$AYGIT/aygit.conf"; exit 1; }
. "$BU/aygit/$AYGIT/aygit.conf"
IS="${2:-/root/mobil/is/$AYGIT_KOD-api$API}"
R="$IS/rootfs"
# Droidian anlık görüntüsü sabitlenir: aynı komut aynı paketleri verir. Yeni sürüm: DROIDIAN_SURUM=… ile.
DROIDIAN_SURUM="${DROIDIAN_SURUM:-101.20261023}"
DEPO_URL="http://releases.droidian.org/snapshots/$DROIDIAN_SURUM"
export DEPO_URL   # ozellestir.sh cihazın apt kaynağına aynı anlık görüntüyü yazar
log() { echo "rootfs: $*" >&2; }

# arm64 ikilileri çalışabiliyor mu (binfmt_misc + qemu)? Çalışmıyorsa paket betikleri yürümez.
command -v mmdebstrap >/dev/null || { log "mmdebstrap yok: apt-get install mmdebstrap"; exit 1; }
if ! arch-test arm64 >/dev/null 2>&1; then
  log "arm64 ikilileri çalıştırılamıyor. Ana makinede bir kez, kalıcı olmayan kayıt:"
  log "  bkz. docs/mobil.md → 'Derleme ortamı' (qemu-aarch64 binfmt, F bayrağı)"
  exit 1
fi

PAKETLER=(
  # Droidian tabanı: ağ, ses, Bluetooth, güç, sistem ayarları (Droidian'ın kendi telefon görüntülerindeki taban)
  droidian-base droidian-apt-config droidian-archive-keyring mobian-droidian-archive-keyring
  # Android donanım katmanı (API düzeyine göre) ve Android system görüntüsü
  "adaptation-hybris-api$API" "android-system-gsi-$API" linux-initramfs-halium-generic
  # Geliştirme: USB üstünden ağ (10.15.19.82) + SSH. İlk denemelerde hata ayıklamak için şart
  droidian-devtools adaptation-hybris-devtools
  # Ekran: wlroots/hwcomposer bileşik pencere yöneticisi + ekran klavyesi (+ swaybg: açılış perdesi, mobil-ici)
  phoc squeekboard wlr-randr swaybg
  # Gezinti çubuğunun Geri düğmesi odaktaki uygulamaya Alt+← gönderir (sanal klavye protokolü)
  wtype
  e2fsprogs
  # Flatpak/GTK uygulamaları (Chrome dahil) koyu/açık görünümü ve dosya seçiciyi sistemden alsın
  xdg-desktop-portal xdg-desktop-portal-gtk
  # Başka kaynaklı Qt uygulamaları: KDE platform teması + Breeze stili, renkler Angora şemasından (angora-uygulama-uyum)
  plasma-integration kde-style-breeze
  # Qt 6 (OpenGL ES derlemesi: Android GPU sürücüsü masaüstü OpenGL vermez) + Wayland + metin girişi
  libqt6gui6-gles qt6-wayland qt6-text-input-v3
  # Angora Kabuk çalışma ortamı (masaüstündekiyle aynı paketler; distro/build/rootfs.sh)
  python3-pyside6.qtcore python3-pyside6.qtgui python3-pyside6.qtqml python3-pyside6.qtquick
  python3-pyside6.qtdbus python3-pyside6.qtnetwork python3-pyside6.qtwebsockets
  # Ayarlar (İnternet Hesapları) ve diğer uygulamaların HTTP istemcisi; uygulama değiştirici kartları (ekran görüntüsü)
  python3-requests python3-cryptography grim qml6-module-qtwebsockets polkitd playerctl
  qml6-module-org-kde-layershell layer-shell-qt
  qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-controls qml6-module-qtquick-layouts
  qml6-module-qtquick-effects qml6-module-qtqml-workerscript qml6-module-qt-labs-folderlistmodel
  qml6-module-qtquick-templates qml6-module-qtquick-shapes qml6-module-qtcore qml6-module-qtquick-dialogs
  qml6-module-qtqml-models libqt6svg6 qt6-svg-plugins
  python3-dbus python3-gi python3-psutil python3-evdev
  # Hatırlatıcılar ve Takvim (CalDAV, .ics): icalendar yoksa ikisi de hiç açılmıyordu
  python3-icalendar
  # Parolalar (Anahtar Zinciri, hesaplar, tarayıcılar): Secret Service. Anahtarlığın şifresi kilit kodudur (gizli.py)
  gnome-keyring libpam-gnome-keyring python3-secretstorage
  fonts-inter fonts-noto-color-emoji fonts-noto-core adwaita-icon-theme papirus-icon-theme
  wl-clipboard swayidle dconf-cli libglib2.0-bin xdg-user-dirs locales
  # Yüz Tanıma: ön kamera (droidcamsrc → GStreamer → Python) + numpy; OpenCV (YuNet/SFace) pip ile (kabuk-kur.sh).
  # Debian'ın python3-opencv'si vtk/gdal çekip kök imajı dolduruyordu.
  gir1.2-gstreamer-1.0 gir1.2-gst-plugins-base-1.0 python3-gst-1.0 gstreamer1.0-plugins-base
  gstreamer1.0-plugins-good gstreamer1.0-tools python3-numpy python3-pip
  # Kamera uygulamasında video: x264enc. Android'in donanım kodlayıcısı önizleme kareleri işlemciye alınırken
  # çalışmıyor (gst-droid "raw mode"), video yazılımla kodlanıyor (720p ~24 kare/sn)
  gstreamer1.0-plugins-ugly
  # Kontrol Merkezi → Ekran Kaydı (wlr-screencopy)
  wf-recorder
  # Fotoğraflar: EXIF, küçük resim ve düzenleme (Pillow + numpy), video oynatma (Qt Multimedia, FFmpeg) ve video küçük resmi
  python3-pil qml6-module-qtmultimedia ffmpegthumbnailer
  # Memoji Stüdyosu (3B önizleme, çıkartmalar, hesap resmi): Qt Quick 3D (~12 MB)
  qml6-module-qtquick3d python3-pyside6.qtquick3d
  # Hoş Geldiniz ekranındaki el yazısı "Merhaba"lar
  fonts-dancingscript fonts-kaushanscript fonts-lobstertwo fonts-kristi fonts-comfortaa fonts-ebgaramond
  fonts-hosny-amiri fonts-quicksand
  $AYGIT_PAKETLER
)

# Aygıtın kendi uyarlama deposu (genel Halium profili ve Droidian'ın desteklediği her aygıt): AYGIT_DEPO bir apt
# satırı ("deb URL dağıtım bileşenler"), AYGIT_ANAHTAR o deponun imza anahtarı (.gpg, aygıt dizinine göre).
KAYNAKLAR=("deb $DEPO_URL rolling main contrib non-free")
ANAHTARLAR=(--keyring="$BU/anahtar/droidian-bootstrap.gpg")
if [ -n "${AYGIT_DEPO:-}" ]; then
  KAYNAKLAR+=("$AYGIT_DEPO")
  if [ -n "${AYGIT_ANAHTAR:-}" ]; then
    case "$AYGIT_ANAHTAR" in /*) ;; *) AYGIT_ANAHTAR="$BU/aygit/$AYGIT/$AYGIT_ANAHTAR" ;; esac
    [ -f "$AYGIT_ANAHTAR" ] || { log "AYGIT_ANAHTAR yok: $AYGIT_ANAHTAR"; exit 1; }
    ANAHTARLAR+=(--keyring="$AYGIT_ANAHTAR")
  fi
  export AYGIT_DEPO AYGIT_ANAHTAR   # ozellestir.sh cihazın apt kaynağına da yazar
  log "aygıt deposu: $AYGIT_DEPO"
fi

mkdir -p "$IS"
rm -rf "$R"
log "Droidian $DROIDIAN_SURUM + Debian trixie, API $API, aygıt $AYGIT → $R"
# Kancalar mmdebstrap'in kendi chroot ortamında çalışır ($1 = kök dizin)
mmdebstrap --architectures=arm64 --variant=minbase --components=main,contrib,non-free \
  "${ANAHTARLAR[@]}" \
  --include="$(IFS=,; echo "${PAKETLER[*]}")" \
  --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  --dpkgopt='path-exclude=/usr/share/man/*' \
  --aptopt='APT::Install-Recommends "false"' \
  --customize-hook="bash '$BU/ozellestir.sh' '$AYGIT' \"\$1\"" \
  rolling "$R" "${KAYNAKLAR[@]}"
echo "$DROIDIAN_SURUM" > "$IS/droidian-surum"
log "hazır: $R ($(du -sh "$R" | cut -f1))"
