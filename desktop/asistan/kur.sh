#!/usr/bin/env bash
# Kuzgun Asistan'ı bir kök dosya sistemine kurar (desktop/kur.sh çağırır; tek başına da çalışır).
#   kur.sh <KÖK>
#
# Kurulanlar:
#   /usr/lib/python3/dist-packages/angora_asistan   asistan (Python)
#   /usr/share/angora/asistan/*.qml                  katman arayüzü
#   /usr/bin/angora-asistan                          komut satırı / hizmet
#   /usr/lib/systemd/user/angora-asistan.{service,slice}, D-Bus etkinleştirme dosyası (oturumla AÇILMAZ)
#   /usr/share/kwin/scripts/angora-asistan           Süper+K kısayolu
#   /usr/share/applications/angora-asistan.desktop   Launchpad girdisi
# İsteğe bağlı (varsa):
#   Kuzgun çekirdeği  $KUZGUN_KAYNAK/kuzgun → /usr/lib/python3/dist-packages/kuzgun  (CLI ile ortak tek kopya;
#                     yalnız KUZGUN_LISANS verilmişse: Kuzgun'un lisansı henüz seçilmedi, seçilmeden dağıtılmaz)
#   llama-server      $LLAMA_IKILI (distro/modeller/derle-llama.sh çıktısı) → /usr/lib/angora/llama/
# Model ISO'ya GİRMEZ: kullanıcı Ayarlar → Kuzgun Asistan'dan isterse indirir (sha256 doğrulamalı).
set -euo pipefail
R="${1:?kök dizin gerekli}"
A="$(cd "$(dirname "$0")" && pwd)"
PY="$R/usr/lib/python3/dist-packages"

rm -rf "$PY/angora_asistan"
rm -f "$R"/usr/share/angora/asistan/*.qml      # klasörün kendisi kalır: vosk-tr modeli angora-dikte paketinindir
mkdir -p "$PY" "$R/usr/share/angora/asistan" "$R/usr/bin"
cp -r "$A/angora_asistan" "$PY/angora_asistan"
find "$PY/angora_asistan" -name __pycache__ -prune -exec rm -rf {} +
cp "$A"/qml/*.qml "$R/usr/share/angora/asistan/"
install -m755 "$A/bin/angora-asistan" "$R/usr/bin/angora-asistan"
sed -i 's/\r$//' "$R/usr/bin/angora-asistan"

# systemd kullanıcı birimi + kaynak dilimi; D-Bus ilk çağrıda başlatır (WantedBy yok: oturumla açılmaz)
mkdir -p "$R/usr/lib/systemd/user" "$R/usr/share/dbus-1/services"
install -m644 "$A/systemd/angora-asistan.service" "$A/systemd/angora-asistan.slice" "$R/usr/lib/systemd/user/"
install -m644 "$A/systemd/org.angoraos.Asistan.service" "$R/usr/share/dbus-1/services/"

# KWin kısayol betiği (Süper+K, Süper+Shift+K)
EK="$R/usr/share/kwin/scripts/angora-asistan"; rm -rf "$EK"; mkdir -p "$EK/contents/ui"
cp "$A/kwin/main.qml" "$EK/contents/ui/main.qml"
cat > "$EK/metadata.json" <<'EOF'
{
  "KPlugin": { "Id": "angora-asistan", "Name": "Kuzgun Asistan", "Description": "Kuzgun Asistan kısayolları",
               "EnabledByDefault": true, "License": "GPL-3.0", "Version": "1.0", "Authors": [{ "Name": "AngoraOS" }] },
  "KPackageStructure": "KWin/Script",
  "X-Plasma-API": "declarativescript",
  "X-Plasma-MainScript": "ui/main.qml"
}
EOF
KR="$R/etc/xdg/kwinrc"
if [ -f "$KR" ] && ! grep -q '^angora-asistanEnabled=' "$KR"; then
  sed -i '/^\[Plugins\]/a angora-asistanEnabled=true' "$KR"
fi

# Launchpad girdisi ve simge
mkdir -p "$R/usr/share/applications" "$R/usr/share/icons/hicolor/scalable/apps"
# Simge Angora takımındandır (desktop/simgeler/uret.py); koyu sürümü image://simge kullanır
install -Dm644 "$A/../simgeler/scalable/apps/angora-asistan.svg" "$R/usr/share/icons/hicolor/scalable/apps/angora-asistan.svg"
install -Dm644 "$A/../simgeler/koyu/angora-asistan.svg" "$R/usr/share/angora/koyu/angora-asistan.svg"
cat > "$R/usr/share/applications/angora-asistan.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Kuzgun Asistan
Comment=Yazarak ya da konuşarak bilgisayarına iş yaptır
Keywords=asistan;siri;kuzgun;sesli;yardımcı;assistant;
Exec=angora-asistan goster
Icon=angora-asistan
Categories=Utility;
StartupNotify=false
EOF

# Kuzgun çekirdeği (isteğe bağlı; lisans seçilmeden dağıtılmaz)
KZ="${KUZGUN_KAYNAK:-/root/iso/kuzgun}"
if [ -d "$KZ/kuzgun" ]; then
  if [ -n "${KUZGUN_LISANS:-}" ]; then
    rm -rf "$PY/kuzgun"; cp -r "$KZ/kuzgun" "$PY/kuzgun"
    find "$PY/kuzgun" -name __pycache__ -prune -exec rm -rf {} +
    echo "asistan/kur.sh: Kuzgun çekirdeği kuruldu ($KUZGUN_LISANS)"
  else
    echo "UYARI: Kuzgun çekirdeği atlandı: lisans seçilmedi (KUZGUN_LISANS). Asistan yerleşik istemciyle çalışır."
  fi
fi

# llama-server (isteğe bağlı; yoksa yerel model seçeneği "kurulu değil" görünür, ağ ve komutlar çalışır)
LI="${LLAMA_IKILI:-/root/iso/modeller/llama-ikili}"
if [ -x "$LI/llama-server" ]; then
  rm -rf "$R/usr/lib/angora/llama"; mkdir -p "$R/usr/lib/angora/llama"
  cp -a "$LI"/. "$R/usr/lib/angora/llama/"
fi

mkdir -p "$R/usr/share/doc/angora-asistan"
install -m644 "$A/LISANSLAR.md" "$R/usr/share/doc/angora-asistan/LISANSLAR.md"
echo "Kuzgun Asistan kuruldu: $R"
