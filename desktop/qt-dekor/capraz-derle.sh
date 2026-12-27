#!/bin/sh
# arm64 (mobil) için çapraz derleme: x86_64 derleme makinesinde (derleme kapsayıcısı), tablette derleme YAPILMAZ.
# Gerekenler: g++-aarch64-linux-gnu, qt6-base-dev-tools (moc, Qt sürümü hedefle aynı: 6.8.2), Droidian apt kaydı.
# Çıktı: arm64/libangora.so (Qt'nın özel arayüzüne bağlı: Droidian Qt'yı güncelleyince yeniden derlenmeli).
# Kullanım: capraz-derle.sh <apt_gecici_dizini (etc/sources.list, lists, cache)> [çalışma_dizini]
set -e
A="${1:?apt dizini}"; W="${2:-/tmp/qt-dekor-capraz}"; BU="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$W/deb" "$W/kok"
APT="-o APT::Architecture=arm64 -o APT::Architectures=arm64 -o Dir::Etc::sourcelist=$A/etc/sources.list
 -o Dir::Etc::sourceparts=/dev/null -o Dir::State::Lists=$A/lists -o Dir::Cache=$A/cache -o Debug::NoLocking=1"
(cd "$W/deb" && apt-get $APT download qt6-base-dev qt6-base-private-dev qt6-wayland-dev qt6-wayland-private-dev \
  libwayland-dev libxkbcommon-dev libqt6dbus6 libqt6core6t64 libqt6gui6-gles libqt6waylandclient6 libwayland-client0 \
  libwayland-cursor0 libgles-dev libegl-dev libgl-dev libvulkan-dev)
for d in "$W"/deb/*.deb; do dpkg-deb -x "$d" "$W/kok"; done
K="$W/kok"; I="$K/usr/include/aarch64-linux-gnu/qt6"; L="$K/usr/lib/aarch64-linux-gnu"
V=$(ls "$I/QtCore" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | head -1)
INC="-I$I"
for m in QtCore QtGui QtDBus QtWaylandClient QtWaylandGlobal; do INC="$INC -I$I/$m -I$I/$m/$V -I$I/$m/$V/$m"; done
cd "$BU"
/usr/lib/qt6/libexec/moc $INC -DQT_PLUGIN dekor.cpp -o "$W/dekor.moc"
mkdir -p arm64
aarch64-linux-gnu-g++ -O2 -fPIC -shared -std=c++17 -DQT_NO_DEBUG -DQT_PLUGIN $INC -I"$K/usr/include" -I"$W" dekor.cpp \
  -o arm64/libangora.so -L"$L" -Wl,-rpath-link,"$L" -l:libQt6WaylandClient.so.6 -l:libQt6Gui.so.6 -l:libQt6DBus.so.6 \
  -l:libQt6Core.so.6 -l:libwayland-client.so.0 -Wl,-z,defs -s
echo "hazır: $BU/arm64/libangora.so (Qt $V)"
