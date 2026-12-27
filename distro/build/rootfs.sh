#!/usr/bin/env bash
# AngoraOS kök dosya sistemi (Debian paket tabanı, kernel'siz).
# Kullanım (derleme makinesi, root): rootfs.sh [çıktı_dizini]
#   ANGORA_OYUN=0  oyun paketini (Steam, Proton/umu, Heroic, Lutris, 32 bit sürücüler) kalıba koyma (Vaşak sürümü)
set -euo pipefail
OUT="${1:-/root/angoraos-build/rootfs}"
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SUITE=trixie
MIRROR=http://deb.debian.org/debian

PKGS=(
  systemd-sysv libpam-systemd polkitd dbus-user-session udev kmod sudo locales console-setup keyboard-configuration
  live-boot initramfs-tools plymouth plymouth-label
  network-manager iproute2 ca-certificates curl less nano
  # Masaüstü motoru (görünmez) + kabuk çalışma ortamı
  kwin-wayland xwayland qt6-wayland mesa-utils libgl1-mesa-dri libegl1 libgles2
  qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-controls
  qml6-module-qtquick-layouts qml6-module-qtquick-effects qml6-module-qtqml-workerscript
  qml6-module-qt-labs-folderlistmodel qml6-module-qtquick-templates qml6-module-qtquick-shapes
  qml-qt6 qt6-declarative-dev-tools libqt6svg6 qt6-svg-plugins
  fonts-inter fonts-jetbrains-mono fonts-noto-color-emoji
  xdg-utils firefox-esr firefox-esr-l10n-tr
  # Ön izleme 0.2 eklemeleri
python3-pyside6.qtcore python3-pyside6.qtgui python3-pyside6.qtqml python3-pyside6.qtquick python3-pyside6.qtdbus python3-pyside6.qtnetwork qml6-module-org-kde-layershell layer-shell-qt qml6-module-qtcore qml6-module-qtquick-dialogs qml6-module-qtquick-particles papirus-icon-theme adwaita-icon-theme kwin-style-breeze libkscreen-bin pipewire pipewire-pulse pipewire-alsa wireplumber alsa-utils bluez wpasupplicant iw rfkill flatpak malcontent xdg-desktop-portal xdg-desktop-portal-gtk xdg-user-dirs dconf-gsettings-backend dconf-service libglib2.0-bin udisks2 gnome-console libhunspell-1.7-0 loupe evince gnome-calculator celluloid file-roller sddm grub-efi-amd64-bin grub-pc-bin grub2-common efibootmgr parted gdisk fdisk dosfstools memtest86+ mokutil iputils-ping iputils-tracepath btrfs-progs cryptsetup cryptsetup-initramfs squashfs-tools rsync zstd firmware-linux-free firmware-misc-nonfree firmware-iwlwifi firmware-realtek firmware-atheros firmware-brcm80211 firmware-sof-signed firmware-amd-graphics intel-microcode amd64-microcode brightnessctl gnome-disk-utility ntfs-3g exfatprogs hfsprogs xfsprogs f2fs-tools gvfs-backends unzip zip p7zip-full unrar-free ffmpegthumbnailer gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-plugins-ugly gstreamer1.0-libav cups system-config-printer printer-driver-all python3-evdev wl-clipboard power-profiles-daemon upower polkit-kde-agent-1 xdg-desktop-portal-kde fonts-inter fonts-noto-color-emoji dconf-cli swayidle fonts-noto-core fonts-noto-cjk fonts-dancingscript fonts-kaushanscript fonts-lobster fonts-kristi fonts-ebgaramond fonts-comfortaa fonts-quicksand fonts-oldstandard fonts-hosny-amiri fonts-yusei-magic fonts-jetbrains-mono fastfetch screenfetch e2fsprogs python3-opencv opencv-data librsvg2-common plasma-integration pkexec libnotify-bin rclone fuse3 mesa-vulkan-drivers mesa-va-drivers intel-media-va-driver-non-free i965-va-driver firmware-intel-graphics firmware-nvidia-graphics firmware-mediatek firmware-libertas firmware-ti-connectivity firmware-cirrus firmware-intel-sound pciutils usbutils python3-psutil vainfo vulkan-tools thermald iio-sensor-proxy fprintd libpam-fprintd switcheroo-control firefox-esr-l10n-all qt6-translations-l10n hunspell-tr hunspell-en-us hunspell-de-de hunspell-fr hunspell-es hunspell-it hunspell-ru hunspell-pl hunspell-nl hunspell-ar hunspell-pt-br fonts-noto-ui-core fonts-noto-extra qml6-module-qtquick3d qml6-module-qtquick3d-assetutils python3-pyside6.qtquick3d python3-onnxruntime gstreamer1.0-pipewire gir1.2-gstreamer-1.0 python3-gst-1.0 python3-dbus qml6-module-qtquick-shapes qml6-module-qtqml-models usbmuxd libimobiledevice-utils ifuse ideviceinstaller gvfs-fuse mtp-tools adb fastboot irecovery android-sdk-platform-tools-common modemmanager usb-modeswitch qml6-module-qtwebengine qml6-module-qtwebengine-controlsdelegates python3-pyside6.qtwebenginequick python3-pyside6.qtwebenginecore python3-pyside6.qtwebchannel python3-mutagen python3-spotipy jmtpfs libmtp-runtime playerctl python3-pyside6.qtwebsockets python3-secretstorage python3-zeroconf avahi-utils python3-gi gir1.2-glib-2.0 freerdp3-sdl freerdp3-x11 virt-viewer tigervnc-viewer openssh-client pyhoca-cli krdp gnome-keyring libpam-gnome-keyring libsecret-tools libnss-mdns open-vm-tools open-vm-tools-desktop spice-vdagent qemu-guest-agent alsa-ucm-conf pulseaudio-utils swh-plugins mesa-vdpau-drivers libvdpau-va-gl1 vdpauinfo intel-gpu-tools nvtop radeontop python3-matrix-nio python3-caldav python3-vobject python3-pyotp python3-zxing-cpp firmware-linux firmware-linux-nonfree firmware-intel-misc bluez-firmware firmware-ath9k-htc firmware-carl9170 firmware-zd1211 alsa-firmware-loaders wireless-regdb mesa-opencl-icd libmfx-gen1.2 rocm-smi va-driver-all vdpau-driver-all fwupd fwupd-amd64-signed bolt libcamera-ipa libcamera-tools gstreamer1.0-libcamera pipewire-libcamera libspa-0.2-libcamera sane-utils sane-airscan ipp-usb hplip printer-driver-gutenprint nvme-cli smartmontools lm-sensors i2c-tools ddcutil hdparm hwdata steam-devices bluez-obexd rtkit earlyoom mobile-broadband-provider-info dmidecode os-prober systemd-zram-generator unattended-upgrades ufw systemd-timesyncd shim-signed grub-efi-amd64-signed network-manager-config-connectivity-debian geoclue-2.0 systemd-coredump
  # Erişilebilirlik: Sesli Anlatım (Orca + speech-dispatcher + espeak-ng, Türkçe), AT-SPI, giriş ekranı konuşması (Qt TextToSpeech),
  # KWin efektleri ve eklentileri (Büyüteç, renk filtreleri, ters renk, yapışkan/yavaş tuşlar, fare tuşları; kwin-common), kwriteconfig6
  orca speech-dispatcher speech-dispatcher-espeak-ng espeak-ng espeak-ng-data at-spi2-core gir1.2-atspi-2.0 python3-pyatspi python3-speechd libatk-adaptor qml6-module-qttexttospeech qt6-speech-speechd-plugin kwin-common libkf6config-bin breeze-cursor-theme
  # Dikte / Canlı Altyazı (whisper.cpp: OpenMP, Vulkan) ve doğal Türkçe ses (Piper: onnxruntime) çalışma bağımlılıkları;
  # ikililer ve sesler distro/modeller/kur.sh ile, büyük modeller ISO'da squashfs dışında (/live/modeller)
  libgomp1 libvulkan1 mesa-vulkan-drivers pipewire-bin pulseaudio-utils python3-numpy python3-onnxruntime
  # Fotoğraflar: EXIF, küçük resim ve düzenleme (Pillow), video oynatma (Qt Multimedia, FFmpeg)
  python3-pil qml6-module-qtmultimedia
  # Okul ve Eğitim: MEB sertifikasını Chromium/Firefox NSS veritabanlarına kurma (certutil)
  libnss3-tools
  # AppImage çalıştırma (FUSE 2; Dosyalar'da çift tık: angora/appimage.py), Windows programı simgeleri (icoutils)
  libfuse2t64 icoutils
)

rm -rf "$OUT"
mmdebstrap --variant=minbase --components=main,contrib,non-free,non-free-firmware \
  --include="$(IFS=,; echo "${PKGS[*]}" | sed 's/#[^,]*//g')" \
  --dpkgopt='path-exclude=/usr/share/doc/*' --dpkgopt='path-include=/usr/share/doc/*/copyright' \
  "$SUITE" "$OUT" "deb $MIRROR $SUITE main contrib non-free non-free-firmware" \
  "deb $MIRROR $SUITE-updates main contrib non-free non-free-firmware" \
  "deb http://deb.debian.org/debian-security $SUITE-security main contrib non-free non-free-firmware"
# Not: güvenlik ve güncelleme depoları kurulu sistemde de kalır (kur-sistem.sh deb822 biçiminde yeniden yazar)
# ONLYOFFICE Masaüstü Düzenleyicileri (varsayılan ofis paketi; Debian'da yok, resmi depo)
# Anahtar parmak izi doğrulanır; uymazsa derleme durur.
OO_PARMAK=E09CA29F6E178040EF22B4098320CA65CB2DE8E5
curl -fsSL https://download.onlyoffice.com/GPG-KEY-ONLYOFFICE | gpg --dearmor > "$OUT/usr/share/keyrings/onlyoffice.gpg"
gpg --show-keys --with-colons "$OUT/usr/share/keyrings/onlyoffice.gpg" | grep -q "$OO_PARMAK"   || { echo "ONLYOFFICE anahtarı doğrulanamadı"; exit 1; }
echo "deb [signed-by=/usr/share/keyrings/onlyoffice.gpg] https://download.onlyoffice.com/repo/debian squeeze main"   > "$OUT/etc/apt/sources.list.d/onlyoffice.list"
for d in proc sys; do mount --bind /$d "$OUT/$d"; done; mount --rbind /dev "$OUT/dev"; mount --make-rslave "$OUT/dev"   # LXC: /dev/null ayrı bağlama, --rbind şart
chroot "$OUT" apt-get update -qq
chroot "$OUT" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq onlyoffice-desktopeditors
# Spotify (resmi depo; özgür değil, kullanıcı isteğiyle). Spotify anahtarını yılda bir yeniler:
# derleme "doğrulanamadı" derse yeni anahtar kimliğini depo imzasından (Release.gpg) alıp burayı güncelle.
SP_ANAHTAR=5384CE82BA52C83A; SP_PARMAK=E1096BCBFF6D418796DE78515384CE82BA52C83A
curl -fsSL "https://download.spotify.com/debian/pubkey_$SP_ANAHTAR.gpg" | gpg --dearmor > "$OUT/usr/share/keyrings/spotify.gpg"
gpg --show-keys --with-colons "$OUT/usr/share/keyrings/spotify.gpg" | grep -q "$SP_PARMAK" || { echo "Spotify anahtarı doğrulanamadı"; exit 1; }
echo "deb [signed-by=/usr/share/keyrings/spotify.gpg] https://repository.spotify.com stable non-free" > "$OUT/etc/apt/sources.list.d/spotify.list"
chroot "$OUT" apt-get update -qq
chroot "$OUT" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq spotify-client
# ── Oyun paketi (masaüstü kalıbında hazır; Vaşak: ANGORA_OYUN=0) ──
# Steam (Debian steam-installer, yerli: sistemin Mesa/NVIDIA sürücüleri ve 32 bit kitaplıkları), umu-launcher (Proton),
# Lutris, GameMode, MangoHud, Gamescope (trixie-backports), 32 bit Vulkan/OpenGL. Liste: desktop/bin/angora-oyun-paketi.
# Heroic Debian'da yok: Flathub'dan sistem geneli (Mağaza ve angora-flatpak-guncelle günceller).
if [ "${ANGORA_OYUN:-1}" = 1 ]; then
  bash "$REPO/desktop/bin/angora-oyun-paketi" kur "$OUT"
  chroot "$OUT" flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  chroot "$OUT" flatpak install --system -y --noninteractive flathub com.heroicgameslauncher.hgl
fi
umount -R -l "$OUT/dev"; for d in sys proc; do umount -l "$OUT/$d"; done
echo "rootfs hazır: $OUT ($(du -sh "$OUT" | cut -f1))"
