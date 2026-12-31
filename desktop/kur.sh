#!/usr/bin/env bash
# Angora masaüstünü bir kök dosya sistemine kurar: kabuk, uygulamalar, oturum, tema ayarları.
# Kullanım: kur.sh <rootfs>     (iso.sh çağırır; tek başına hızlı güncelleme için de kullanılır)
set -euo pipefail
R="$1"
D="$(cd "$(dirname "$0")" && pwd)"
PY="$R/usr/lib/python3/dist-packages/angora"

# ── Kod ve QML ───────────────────────────────────────────────────
rm -rf "$PY" "$R/usr/share/angora/kabuk" "$R/usr/share/angora/qml" "$R/usr/share/angora/uygulamalar"
mkdir -p "$PY" "$R/usr/share/angora/qml" "$R/usr/share/angora/uygulamalar" "$R/usr/lib/angora"
cp "$D"/angora/*.py "$PY/"
cp -r "$D"/qml/* "$R/usr/share/angora/qml/"
cp -r "$D/kabuk" "$R/usr/share/angora/kabuk"
mkdir -p "$R/usr/share/angora/kwin"; cp "$D"/kwin/betik/*.qml "$R/usr/share/angora/kwin/"
# Erişilebilirlik (angora/erisim.py, bin/angora-erisim): KWin kısayol betiği her KWin açılışında kendiliğinden yüklenir
# (kurulum ekranı, Kurulum Yardımcısı, masaüstü); kısayollar D-Bus hizmetine gider, hizmet gerekirse kendiliğinden başlar.
EK="$R/usr/share/kwin/scripts/angora-erisim"; rm -rf "$EK"; mkdir -p "$EK/contents/ui"
cp "$D/kwin/betik/erisim.qml" "$EK/contents/ui/main.qml"
cat > "$EK/metadata.json" <<'EOF'
{
  "KPlugin": { "Id": "angora-erisim", "Name": "Angora Erişilebilirlik", "Description": "Sesli Anlatım ve erişilebilirlik kısayolları",
               "EnabledByDefault": true, "License": "GPL-3.0", "Version": "1.0", "Authors": [{ "Name": "AngoraOS" }] },
  "KPackageStructure": "KWin/Script",
  "X-Plasma-API": "declarativescript",
  "X-Plasma-MainScript": "ui/main.qml"
}
EOF
mkdir -p "$R/usr/share/dbus-1/services"
cat > "$R/usr/share/dbus-1/services/org.angoraos.Erisim.service" <<'EOF'
[D-BUS Service]
Name=org.angoraos.Erisim
Exec=/usr/lib/angora/angora-erisim hizmet
EOF
# Doğal konuşma sesi hizmeti (bin/angora-ses; modeli angora-ses-modeli paketi getirir). İstek gelince açılır, boşta kapanır.
mkdir -p "$R/usr/lib/systemd/user"
cat > "$R/usr/lib/systemd/user/angora-ses.service" <<'EOF'
[Unit]
Description=Angora doğal konuşma sesi
ConditionPathExists=/usr/share/angora/ses/onnx/vector_estimator.onnx

[Service]
ExecStart=/usr/lib/angora/angora-ses hizmet
StandardError=null
MemoryMax=2G
NoNewPrivileges=yes
EOF
# Konuşma sesi: speech-dispatcher, varsayılan dil Türkçe, çıkış PipeWire (pulse). Doğal Türkçe ses (Piper,
# distro/modeller/kur.sh kurar) varsa varsayılan odur (seçili metni okuma, giriş ekranı, uygulamalar); Sesli Anlatım
# (Orca) ve yazarken seslendirme anında tepki için espeak-ng kullanır (angora/erisim.py). Piper yoksa her şey espeak-ng.
SPD="$R/etc/speech-dispatcher/speechd.conf"
if [ -f "$SPD" ]; then
  MOD=espeak-ng
  if [ -f "$R/etc/speech-dispatcher/modules/angora-piper.conf" ] && ls "$R"/usr/share/angora/piper/*.onnx >/dev/null 2>&1; then
    MOD=angora-piper
    # AddModule yazılınca speech-dispatcher modülleri kendiliğinden aramaz: espeak-ng de açıkça eklenir
    grep -q '^AddModule "espeak-ng"' "$SPD" || echo 'AddModule "espeak-ng" "sd_espeak-ng" "espeak-ng.conf"' >> "$SPD"
    grep -q '^AddModule "angora-piper"' "$SPD" || echo 'AddModule "angora-piper" "sd_generic" "angora-piper.conf"' >> "$SPD"
  fi
  sed -i -E "s/^#?[[:space:]]*DefaultModule[[:space:]].*/DefaultModule $MOD/; s/^#?[[:space:]]*DefaultLanguage[[:space:]].*/DefaultLanguage \"tr\"/; s/^#?[[:space:]]*AudioOutputMethod[[:space:]].*/AudioOutputMethod \"pulse\"/" "$SPD"
  grep -q '^DefaultModule' "$SPD" || echo "DefaultModule $MOD" >> "$SPD"
  grep -q '^DefaultLanguage' "$SPD" || echo 'DefaultLanguage "tr"' >> "$SPD"
fi
for u in "$D"/uygulamalar/*/; do [ -d "$u" ] && cp -r "$u" "$R/usr/share/angora/uygulamalar/"; done
find "$D/bin" -maxdepth 1 -type f -exec install -m755 -t "$R/usr/lib/angora/" {} +
# Pencere uyumu (bin/angora-uygulama-uyum): sonradan kurulan Chrome/Edge/Brave/ONLYOFFICE… başlatıcıları her apt/dpkg
# işleminden sonra sarılır; kalıptaki uygulamalar şimdi sarılır.
mkdir -p "$R/etc/apt/apt.conf.d"
cat > "$R/etc/apt/apt.conf.d/80angora-uygulama-uyum" <<'EOF'
DPkg::Post-Invoke { "if [ -x /usr/lib/angora/angora-uygulama-uyum ]; then /usr/lib/angora/angora-uygulama-uyum kur || true; fi"; };
EOF
if [ -x "$R/usr/bin/dpkg-divert" ]; then chroot "$R" /usr/lib/angora/angora-uygulama-uyum kur || true; fi
# Memoji 3B: memoji3b/rain_uret.py (Blender) çıktısı; QML qml/Angora/Memoji3B.qml → ../../memoji3b/ yolundan okur
# Rain karakteri varlıkları (CC BY 4.0): atıf Ayarlar → Hakkında'da, lisans metni /usr/share/doc/angora/
rm -rf "$R/usr/share/angora/memoji3b"; mkdir -p "$R/usr/share/angora/memoji3b/doku"
cp "$D/memoji3b/memoji3b.npz" "$D/memoji3b/veri.js" "$R/usr/share/angora/memoji3b/"
cp "$D"/memoji3b/doku/*.png "$R/usr/share/angora/memoji3b/doku/"
# Önceden çizilmiş Memoji resimleri (hazır yüzler, çıkartma şablonları, parça küçük resimleri; memoji3b/hazir_uret.py).
# Tablette 3B çekim yapılamadığı için Memoji Stüdyosu, Emoji ve hesap resmi bunları kullanır.
for d in hazir secenek; do if [ -d "$D/memoji3b/$d" ]; then cp -r "$D/memoji3b/$d" "$R/usr/share/angora/memoji3b/"; fi; done
mkdir -p "$R/usr/share/doc/angora"; install -m644 "$D/memoji3b/LISANS-RAIN.txt" "$R/usr/share/doc/angora/LISANS-RAIN.txt"
# Yüz izleme modelleri (Memoji kamera takibi; MediaPipe Face Landmarker → ONNX, Apache-2.0)
rm -rf "$R/usr/share/angora/yuz"; mkdir -p "$R/usr/share/angora/yuz"
cp "$D"/yuz/*.onnx "$D/yuz/LISANS" "$R/usr/share/angora/yuz/"
# Bildirim servisi (org.freedesktop.Notifications): ilk bildirimde D-Bus kendiliğinden başlatır
# Açılışta donanım değiştiyse yeniden ayarla (yeni ekran kartı, parmak izi okuyucu…)
cat > "$R/etc/systemd/system/angora-donanim.service" <<'EOF'
[Unit]
Description=AngoraOS donanım tanıma
After=local-fs.target systemd-udev-settle.service
ConditionPathExists=!/run/live/medium

[Service]
Type=oneshot
ExecStart=/usr/lib/angora/angora-donanim uygula

[Install]
WantedBy=multi-user.target
EOF
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sf ../angora-donanim.service "$R/etc/systemd/system/multi-user.target.wants/angora-donanim.service"
# Yeniden yüklemede taşınmayan .deb uygulamalar eski sistemde aranır (pencere: angora-uygulama-geri bildir)
cat > "$R/etc/systemd/system/angora-uygulama-geri.service" <<'EOF'
[Unit]
Description=AngoraOS yeniden yüklemeden sonra eksik uygulamalar
After=local-fs.target
ConditionPathExists=!/run/live/medium
ConditionVirtualization=!container

[Service]
Type=oneshot
ExecStart=/usr/lib/angora/angora-uygulama-geri tara
Nice=15
IOSchedulingClass=idle

[Install]
WantedBy=multi-user.target
EOF
ln -sf ../angora-uygulama-geri.service "$R/etc/systemd/system/multi-user.target.wants/angora-uygulama-geri.service"
mkdir -p "$R/usr/share/dbus-1/services"
printf '[D-BUS Service]
Name=org.freedesktop.Notifications
Exec=/usr/lib/angora/angora-bildirim
'   > "$R/usr/share/dbus-1/services/org.angoraos.Bildirim.service"
# Takvim ve Hatırlatıcılar uyarıları: uygulamalar kapalıyken de her dakika denetlenir (bin/angora-hatirlat)
mkdir -p "$R/usr/lib/systemd/user/default.target.wants"
cat > "$R/usr/lib/systemd/user/angora-hatirlat.service" <<'EOF2'
[Unit]
Description=Takvim ve anımsatıcı uyarıları

[Service]
Type=oneshot
ExecStart=/usr/lib/angora/angora-hatirlat
TimeoutStartSec=120
Nice=5
EOF2
cat > "$R/usr/lib/systemd/user/angora-hatirlat.timer" <<'EOF2'
[Unit]
Description=Takvim ve anımsatıcı uyarılarını her dakika denetle

[Timer]
OnCalendar=*-*-* *:*:00
AccuracySec=5s

[Install]
WantedBy=default.target
EOF2
ln -sf ../angora-hatirlat.timer "$R/usr/lib/systemd/user/default.target.wants/angora-hatirlat.timer"
# Telefon gelen arama (NitroDrop telefon bağlantısı): zil ve Yanıtla/Reddet bildirimi (bin/angora-arama); Mesajlar kapalıyken de çalışır
mkdir -p "$R/usr/lib/systemd/user/graphical-session.target.wants"
cat > "$R/usr/lib/systemd/user/angora-arama.service" <<'EOF2'
[Unit]
Description=AngoraOS gelen arama (NitroDrop telefon bağlantısı: zil ve bildirim)
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=/usr/lib/angora/angora-arama
Restart=on-failure
RestartSec=3

[Install]
WantedBy=graphical-session.target
EOF2
ln -sf ../angora-arama.service "$R/usr/lib/systemd/user/graphical-session.target.wants/angora-arama.service"
# Dahili hoparlör gürlüğü (bin/angora-ses-gur): Windows'ta üreticinin ses yazılımının yaptığı iş; swh-plugins kullanır
cat > "$R/usr/lib/systemd/user/angora-ses-gur.service" <<'EOF2'
[Unit]
Description=AngoraOS hoparlör iyileştirme (dahili hoparlörde gürlük ve netlik)
After=pipewire.service wireplumber.service pipewire-pulse.service
PartOf=graphical-session.target
ConditionPathExists=/usr/lib/ladspa/fast_lookahead_limiter_1913.so

[Service]
ExecStart=/usr/lib/angora/angora-ses-gur
Restart=on-failure
RestartSec=5
Slice=session.slice

[Install]
WantedBy=graphical-session.target
EOF2
ln -sf ../angora-ses-gur.service "$R/usr/lib/systemd/user/graphical-session.target.wants/angora-ses-gur.service"
for a in kabuk ayarlar dosyalar magaza kurulum yardimci kilit emoji memoji gorev performans yedek ekran muzik ev uzak kisiler mesajlar anahtar takvim hatirlatici notlar metin whatsapp saat hesap kamera fotograflar kalem webuyg windows appimage tasi gorusme telefon-kurtarma geri; do
  printf '#!/bin/sh\nexec /usr/bin/python3 -m angora.calistir %s "$@"\n' "$a" > "$R/usr/bin/angora-$a"
  chmod 755 "$R/usr/bin/angora-$a"
done
# Kabuk kendi çalıştırılabilir dosyasıyla açılır (kwin/baslatici): KWin, pencere yönetimi iznini (küçültme efektinin
# Dock'taki hedefi) yalnız ona verir. Dosya yoksa ya da bu Python sürümüyle açılmıyorsa python3 kullanılır.
cat > "$R/usr/bin/angora-kabuk" <<'EOF'
#!/bin/sh
K=/usr/lib/angora/angora-kabuk
[ -x "$K" ] && "$K" -c 'import PySide6.QtCore' 2>/dev/null && exec "$K" -m angora.calistir kabuk "$@"
exec /usr/bin/python3 -m angora.calistir kabuk "$@"
EOF
cat > "$R/usr/share/applications/org.angoraos.kabuk.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Angora Kabuk
Exec=/usr/lib/angora/angora-kabuk
NoDisplay=true
X-KDE-Wayland-Interfaces=org_kde_plasma_window_management
EOF
# KDE'nin uygulama dizini (ksycoca) yalnız bir menü dosyasında geçen .desktop'ları içerir; Plasma kurulu olmadığı için bu
# dosya yoktu, dizin boştu ve KWin yukarıdaki izni (krdp'ninkini de) göremiyordu.
if [ ! -e "$R/etc/xdg/menus/applications.menu" ]; then
  mkdir -p "$R/etc/xdg/menus"
  cat > "$R/etc/xdg/menus/applications.menu" <<'EOF'
<!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN" "http://www.freedesktop.org/standards/menu-spec/1.0/menu.dtd">
<Menu>
  <Name>Applications</Name>
  <DefaultAppDirs/>
  <DefaultDirectoryDirs/>
  <Include><All/></Include>
</Menu>
EOF
  chmod 644 "$R/etc/xdg/menus/applications.menu"
fi
mkdir -p "$R/usr/share/icons/hicolor/scalable/apps"; cp "$D"/simgeler/scalable/apps/*.svg "$R/usr/share/icons/hicolor/scalable/apps/"
# Koyu sürümler: image://simge "koyu" seçeneğiyle buradan okur (Ayarlar → Görünüm → Simge görünümü)
mkdir -p "$R/usr/share/angora/koyu"; cp "$D"/simgeler/koyu/*.svg "$R/usr/share/angora/koyu/"
command -v chroot >/dev/null && chroot "$R" gtk-update-icon-cache -qf /usr/share/icons/hicolor 2>/dev/null || true
# Uygulama simgesi: siyah yuvarlak kare üstünde beyaz Angora logosu
LOGO="$D/../branding/logo/angoraos-logo-beyaz.svg"
if [ -f "$LOGO" ]; then
  { echo '<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 1774 1774">'
    echo '<defs><linearGradient id="a" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2A2A2E"/><stop offset="1" stop-color="#000"/></linearGradient></defs>'
    echo '<rect x="60" y="60" width="1654" height="1654" rx="380" fill="url(#a)"/><g transform="translate(523,320) scale(0.64)">'
    awk 'f && /<\/svg>/{exit} f{print} /preserveAspectRatio/{f=1}' "$LOGO"
    echo '</g></svg>'; } > "$R/usr/share/angora/angora-simge.svg"
  cp "$R/usr/share/angora/angora-simge.svg" "$R/usr/share/icons/hicolor/scalable/apps/angora.svg"
else   # depo kökü yoksa önceden üretilmiş kopya (desktop/branding/angora-simge.svg)
  cp "$D/branding/angora-simge.svg" "$R/usr/share/angora/angora-simge.svg"
  cp "$D/branding/angora-simge.svg" "$R/usr/share/icons/hicolor/scalable/apps/angora.svg"
fi

# ── Uygulama kayıtları (.desktop) ────────────────────────────────
uyg() {  # kimlik ad açıklama simge exec [ekler]
  cat > "$R/usr/share/applications/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Comment=$3
Icon=$4
Exec=$5
Categories=$6
StartupWMClass=$1
EOF
}
uyg angora-dosyalar "Dosyalar" "Dosya ve klasörlere göz atın" "angora-dosyalar" "angora-dosyalar %U" "System;FileManager;"
echo "MimeType=inode/directory;" >> "$R/usr/share/applications/angora-dosyalar.desktop"
uyg angora-ayarlar "Sistem Ayarları" "Bilgisayarınızı kişiselleştirin" "angora-ayarlar" "angora-ayarlar" "Settings;System;"
echo "Keywords=ayar;tercih;wifi;bluetooth;ses;ekran;duvar;klavye;" >> "$R/usr/share/applications/angora-ayarlar.desktop"
uyg angora-magaza "Mağaza" "Uygulama bulun ve yükleyin" "angora-magaza" "angora-magaza %f" "System;PackageManager;"
echo "Keywords=uygulama;yükle;indir;app;store;flatpak;oyun;steam;proton;windows;exe;web uygulaması;appimage;deb;paket;" >> "$R/usr/share/applications/angora-magaza.desktop"
# Harici .deb paketleri Mağaza ile açılır (onay penceresi + bağımlılıklarıyla kurulum)
echo "MimeType=application/vnd.debian.binary-package;application/x-deb;application/x-debian-package;" >> "$R/usr/share/applications/angora-magaza.desktop"
echo "Actions=oyun;web;" >> "$R/usr/share/applications/angora-magaza.desktop"
printf '\n[Desktop Action oyun]\nName=Oyun ve Windows\nExec=angora-magaza --oyun\n\n[Desktop Action web]\nName=Web Uygulamaları\nExec=angora-magaza --web\n' >> "$R/usr/share/applications/angora-magaza.desktop"
# Oyun ve Windows Merkezi: Launchpad'de ayrı giriş (Mağaza'nın sayfası; Dock'ta Mağaza penceresiyle birleşir)
uyg angora-oyun-merkezi "Oyun ve Windows" "Steam, Proton, Heroic, Lutris; Windows programları ve oyun ayarları" "applications-games" "angora-magaza --oyun" "Game;"
echo "Keywords=oyun;steam;proton;heroic;lutris;epic;gog;windows;exe;wine;mangohud;gamemode;gaming;" >> "$R/usr/share/applications/angora-oyun-merkezi.desktop"
sed -i 's/^StartupWMClass=angora-oyun-merkezi$/StartupWMClass=angora-magaza/' "$R/usr/share/applications/angora-oyun-merkezi.desktop"
# Windows programları (.exe/.msi) Dosyalar'da çift tıklanınca Proton ile (bin/angora-proton, angora/windows_arka.py);
# AppImage'lar ad/simge gösterilip Launchpad'e eklenir (angora/appimage_arka.py). Web uygulamaları: angora-webuyg <kimlik>.
uyg angora-windows "Windows Programı" "Windows programlarını Proton ile çalıştırın" "wine" "angora-windows %f" "System;Emulator;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-windows.desktop"
echo "MimeType=application/x-ms-dos-executable;application/x-msdownload;application/x-ms-ne-executable;application/x-msi;application/x-ms-installer;application/x-bat;" >> "$R/usr/share/applications/angora-windows.desktop"
uyg angora-appimage "AppImage" "AppImage uygulamalarını açın ve Uygulamalar'a ekleyin" "application-x-executable" "angora-appimage %f" "System;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-appimage.desktop"
echo "MimeType=application/vnd.appimage;application/x-iso9660-appimage;" >> "$R/usr/share/applications/angora-appimage.desktop"
uyg angora-webuyg "Web Uygulaması" "Mağaza'dan eklenen web uygulamaları" "applications-internet" "angora-webuyg" "Network;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-webuyg.desktop"
uyg angora-kurulum "AngoraOS'u Yükle" "AngoraOS'u bu bilgisayara kurun" "angora-kurulum" "angora-kurulum" "System;"
rm -f "$R/usr/share/applications/angora-hosgeldin.desktop" "$R/usr/bin/angora-hosgeldin"
uyg angora-yardimci "Kurulum Yardımcısı" "AngoraOS ilk açılış" "angora-yardimci" "angora-yardimci" "System;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-yardimci.desktop"
uyg angora-memoji "Memoji Stüdyosu" "Kendi Memoji'nizi oluşturun; çıkartma ve profil resmi olarak kullanın" "angora-memoji" "angora-memoji" "Graphics;Utility;"
# Bağlı telefondaki arama (bildirimden açılır; Launchpad'de görünmez)
uyg angora-gorusme "Görüşme" "Telefon görüşmesi" "call-start" "angora-gorusme" "Network;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-gorusme.desktop"
# Uygulamaları Geri Yükle: yeniden yüklemeden sonra kendiliğinden açılır (bin/angora-uygulama-geri)
uyg angora-geri "Uygulamaları Geri Yükle" "Yeniden yüklemeden önceki uygulamaları geri getirir" "angora-magaza" "angora-geri" "System;"
echo "NoDisplay=true" >> "$R/usr/share/applications/angora-geri.desktop"
uyg angora-gorev "Görev Yöneticisi" "İşlemleri, performansı, başlangıç uygulamalarını ve hizmetleri yönetin" "angora-gorev" "angora-gorev" "System;Monitor;"
echo "Keywords=görev;işlem;süreç;performans;cpu;bellek;disk;hizmet;task;manager;process;" >> "$R/usr/share/applications/angora-gorev.desktop"
uyg angora-performans "Performans" "Sıcaklık, fanlar, güç modu ve oyun hızlandırıcı" "angora-performans" "angora-performans" "System;Monitor;Settings;"
echo "Keywords=performans;oyun;fan;sıcaklık;güç modu;turbo;sessiz;pil;şarj sınırı;hızlandırıcı;gaming;" >> "$R/usr/share/applications/angora-performans.desktop"
uyg angora-ev "Ev" "Evinizdeki Home Assistant ile ışıkları, iklimi, kilitleri ve kameraları yönetin" "angora-ev" "angora-ev" "Utility;HomeAutomation;"
echo "Keywords=ev;akıllı ev;home assistant;ışık;lamba;termostat;kilit;kamera;sahne;priz;perde;" >> "$R/usr/share/applications/angora-ev.desktop"
mkdir -p "$R/usr/share/angora/simgeler/widget" && cp -r "$D"/simgeler/widget/. "$R/usr/share/angora/simgeler/widget/"
mkdir -p "$R/etc/NetworkManager/conf.d"
cat > "$R/etc/NetworkManager/conf.d/90-angora-telefon.conf" <<'NMEOF'
# Telefondan internet (USB): iPhone (ipheth), Android (rndis/ncm/eem) her zaman yönetilir ve kendiliğinden bağlanır
[device-angora-telefon]
match-device=driver:ipheth,driver:rndis_host,driver:cdc_ncm,driver:cdc_eem
managed=1
# Telefon interneti Wi-Fi'dan sonra gelsin (mobil veri boşa gitmesin)
[connection-angora-telefon]
match-device=driver:ipheth,driver:rndis_host
ipv4.route-metric=700
ipv6.route-metric=700
NMEOF
uyg angora-uzak "Uzak Masaüstü" "Başka bilgisayarlara bağlanın" "angora-uzak" "angora-uzak %U" "Network;RemoteAccess;"
echo "Keywords=rdp;vnc;ssh;spice;x2go;uzak;masaüstü;mstsc;remote;" >> "$R/usr/share/applications/angora-uzak.desktop"
echo "MimeType=application/x-rdp;x-scheme-handler/rdp;x-scheme-handler/vnc;" >> "$R/usr/share/applications/angora-uzak.desktop"
mkdir -p "$R/usr/share/angora/uzak" && cp "$D"/simgeler/uzak/*.svg "$R/usr/share/angora/uzak/"
install -Dm755 "$D/bin/angora-uzak-askpass" "$R/usr/lib/angora/angora-uzak-askpass"
# Gizli terminal komutları: Linus Torvalds, Terry A. Davis ve Mark sürümlerinin ilham kaynağına selam
install -Dm755 "$D/bin/angora-saygi" "$R/usr/lib/angora/angora-saygi"
for a in torvalds linus terry templeos holyc jarvis; do
  [ -e "$R/usr/bin/$a" ] && [ ! -L "$R/usr/bin/$a" ] && continue   # aynı adlı gerçek bir programı ezme
  ln -sfn /usr/lib/angora/angora-saygi "$R/usr/bin/$a"
done
# AngoraOS cihazları ağda kendini duyursun (Uzak Masaüstü / NitroDrop keşfi)
mkdir -p "$R/etc/avahi/services"
cat > "$R/etc/avahi/services/angora-cihaz.service" <<'AVEOF'
<?xml version="1.0" standalone='no'?><!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<service-group><name replace-wildcards="yes">%h</name>
<service><type>_device-info._tcp</type><port>0</port><txt-record>model=AngoraOS</txt-record></service></service-group>
AVEOF
mkdir -p "$R/usr/share/angora/ev" && cp "$D"/simgeler/ev/* "$R/usr/share/angora/ev/"
uyg angora-donanim-testi "Donanım Testi" "Ekranı, dokunmatiği, tuşları, sesi, algılayıcıları ve pili deneyin" "/usr/share/angora/uygulamalar/donanim-testi/simge.svg" "python3 /usr/share/angora/uygulamalar/donanim-testi/calistir.py" "System;Monitor;"
echo "Keywords=donanım;test;tanı;ekran;dokunmatik;ölü piksel;hoparlör;mikrofon;titreşim;algılayıcı;sensör;pil;hardware;" >> "$R/usr/share/applications/angora-donanim-testi.desktop"
# Masaüstünde Launchpad'de görünmez (Emre, 2026-12-22); program yerinde durur. Tablette görünür: Angora Kurtarma'daki
# "Kurtarmada Test Et" bu uygulamadan açılır (mobil kabuk-kur.sh ">>" sonrası boşluksuz bu satırı almaz).
echo "NoDisplay=true" >>"$R/usr/share/applications/angora-donanim-testi.desktop"
uyg angora-yedek "Yedekleme" "Dosyalarınızı buluta, NAS'a veya harici diske yedekleyin" "angora-yedek" "angora-yedek" "Utility;Archiving;"
echo "Keywords=yedek;yedekleme;bulut;google drive;onedrive;dropbox;rclone;backup;sync;" >> "$R/usr/share/applications/angora-yedek.desktop"
uyg angora-tasi "Windows'tan Taşı" "Windows'taki dosyalarınızı, yer imlerinizi ve duvar kâğıdınızı getirin" "angora-tasi" "angora-tasi" "Utility;"
echo "Keywords=windows;taşı;aktar;geçiş;belgeler;yer imleri;chrome;edge;migrate;import;" >> "$R/usr/share/applications/angora-tasi.desktop"
# Telefon Kurtarma: iPhone/Android durumu ve yedeği
uyg angora-telefon-kurtarma "Telefon Kurtarma" "iPhone ve Android telefonunuzun durumuna bakın, bilgisayara yedekleyin" "angora-telefon-kurtarma" "angora-telefon-kurtarma" "Utility;System;"
echo "Keywords=telefon;iphone;android;yedek;kurtarma;fastboot;recovery;pil sağlığı;usb;adb;samsung;xiaomi;phone;backup;" >> "$R/usr/share/applications/angora-telefon-kurtarma.desktop"
# Papirus'ta olmayan servis logoları (İnternet Hesapları ve Yedekleme)
mkdir -p "$R/usr/share/angora/servis" && cp "$D"/simgeler/servis/*.svg "$R/usr/share/angora/servis/"
# Aygıt simgeleri (disk, telefon) ve hiçbir simge bulunamadığında kullanılan genel simgeler (uygulama/dosya/klasör)
mkdir -p "$R/usr/share/angora/aygit" "$R/usr/share/angora/genel"
cp "$D"/simgeler/aygit/*.svg "$R/usr/share/angora/aygit/"; cp "$D"/simgeler/genel/*.svg "$R/usr/share/angora/genel/"
# AngoraOS Kurtarma araç simgeleri (Zamanda Geri Dön, Disk İzlencesi, Donanım Testi…)
mkdir -p "$R/usr/share/angora/kurtarma" && cp "$D"/simgeler/kurtarma/*.svg "$R/usr/share/angora/kurtarma/"
uyg angora-ekran "Ekran Alıntısı" "Ekran görüntüsü ve ekran kaydı (Meta+Shift+S)" "angora-ekran" "angora-ekran" "Utility;Graphics;"
echo "Keywords=ekran;görüntü;alıntı;screenshot;kayıt;video;snipping;" >> "$R/usr/share/applications/angora-ekran.desktop"
# Okul: Angora Kalem (ekranın üstüne çizim; Meta+Shift+P gizler/gösterir) ve EBA bağlantısı (Ayarlar → Okul ve Eğitim)
uyg angora-kalem "Angora Kalem" "Ekranın üstüne çizin, beyaz ya da kara tahta açın (Meta+Shift+P)" "angora-kalem" "angora-kalem" "Education;Graphics;"
echo "Keywords=kalem;fatih kalem;çizim;tahta;akıllı tahta;etkileşimli tahta;beyaz tahta;kara tahta;işaretle;sunum;ders;öğretmen;annotate;pen;whiteboard;" >> "$R/usr/share/applications/angora-kalem.desktop"
uyg angora-eba "EBA" "Eğitim Bilişim Ağı (www.eba.gov.tr)" "applications-education" "xdg-open https://www.eba.gov.tr" "Education;Network;"
echo "Keywords=eba;eğitim bilişim ağı;meb;ders;okul;canlı ders;öğrenci;öğretmen;" >> "$R/usr/share/applications/angora-eba.desktop"
uyg angora-muzik "Müzik" "Müziğinizi dinleyin, düzenleyin ve aygıtlarınızla eşzamanlayın" "angora-muzik" "angora-muzik %U" "AudioVideo;Audio;Player;Music;"
echo "Keywords=müzik;şarkı;albüm;çalma listesi;itunes;spotify;youtube music;mp3;flac;telefon;eşzamanla;" >> "$R/usr/share/applications/angora-muzik.desktop"
echo "MimeType=audio/mpeg;audio/mp4;audio/x-m4a;audio/flac;audio/x-flac;audio/ogg;audio/x-vorbis+ogg;audio/opus;audio/x-wav;audio/wav;audio/aac;audio/x-aiff;audio/x-ms-wma;audio/x-mpegurl;audio/mpegurl;audio/x-scpls;" >> "$R/usr/share/applications/angora-muzik.desktop"
mkdir -p "$R/usr/share/angora/muzik"; cp "$D"/simgeler/muzik/*.svg "$R/usr/share/angora/muzik/"
uyg angora-emoji "Emoji ve Simgeler" "Emoji arayın ve ekleyin (Ctrl+Meta+Boşluk)" "angora-emoji" "angora-emoji" "Utility;"
uyg angora-kisiler "Kişiler" "Kişilerinizi düzenleyin ve iCloud, Google, Nextcloud hesaplarınızla eşitleyin" "angora-kisiler" "angora-kisiler %F" "Office;ContactManagement;"
echo "Keywords=kişi;rehber;adres defteri;telefon;e-posta;vcard;contacts;carddav;" >> "$R/usr/share/applications/angora-kisiler.desktop"
echo "MimeType=text/vcard;text/x-vcard;" >> "$R/usr/share/applications/angora-kisiler.desktop"
uyg angora-mesajlar "Mesajlar" "Uçtan uca şifreli mesajlaşma ve telefonunuzdan SMS" "angora-mesajlar" "angora-mesajlar %U" "Network;InstantMessaging;Chat;"
echo "Keywords=mesaj;sohbet;imessage;sms;matrix;element;chat;" >> "$R/usr/share/applications/angora-mesajlar.desktop"
echo "MimeType=x-scheme-handler/matrix;x-scheme-handler/sms;x-scheme-handler/smsto;" >> "$R/usr/share/applications/angora-mesajlar.desktop"
uyg angora-anahtar "Anahtar Zinciri" "Parolalarınız, doğrulama kodlarınız ve Wi-Fi şifreleriniz" "angora-anahtar" "angora-anahtar" "Utility;Security;"
echo "Keywords=parola;şifre;anahtar;keychain;password;2fa;doğrulama kodu;totp;wifi;" >> "$R/usr/share/applications/angora-anahtar.desktop"
uyg angora-takvim "Takvim" "Etkinliklerinizi planlayın ve iCloud, Google, Nextcloud takvimlerinizle eşitleyin" "angora-takvim" "angora-takvim %U" "Office;Calendar;"
echo "Keywords=takvim;etkinlik;toplantı;randevu;ajanda;calendar;caldav;ics;" >> "$R/usr/share/applications/angora-takvim.desktop"
echo "MimeType=text/calendar;" >> "$R/usr/share/applications/angora-takvim.desktop"
uyg angora-hatirlatici "Hatırlatıcılar" "Yapılacakları listeleyin; zamanı gelince hatırlatılsın" "angora-hatirlatici" "angora-hatirlatici" "Office;ProjectManagement;"
echo "Keywords=hatırlatıcı;anımsatıcı;yapılacak;görev listesi;todo;reminders;" >> "$R/usr/share/applications/angora-hatirlatici.desktop"
uyg angora-notlar "Notlar" "Notlar alın; iCloud, Fastmail ya da Nextcloud ile eşitleyin" "angora-notlar" "angora-notlar" "Office;TextEditor;"
echo "Keywords=not;notlar;defter;yapılacak;liste;notes;memo;" >> "$R/usr/share/applications/angora-notlar.desktop"
uyg angora-saat "Saat" "Kronometre ve zamanlayıcı; zamanlayıcı uygulama kapalıyken de çalar" "angora-saat" "angora-saat" "Utility;Clock;"
echo "Keywords=saat;kronometre;zamanlayıcı;sayaç;geri sayım;timer;stopwatch;clock;" >> "$R/usr/share/applications/angora-saat.desktop"
uyg angora-hesap "Hesap Makinesi" "Dört işlem, yüzde ve işaret değiştirme" "angora-hesap" "angora-hesap" "Utility;Calculator;"
echo "Keywords=hesap;hesap makinesi;hesapla;toplama;çarpma;yüzde;calculator;" >> "$R/usr/share/applications/angora-hesap.desktop"
uyg angora-kamera "Kamera" "Fotoğraf çekin ve video kaydedin" "angora-kamera" "angora-kamera" "AudioVideo;Video;Photography;"
echo "Keywords=kamera;fotoğraf;foto;video;çek;kayıt;selfie;özçekim;camera;photo;" >> "$R/usr/share/applications/angora-kamera.desktop"
# Kamera şimdilik yalnız Android kamera katmanıyla (gst-droid) çalışır: masaüstünde listede görünmez (mobil kabuk-kur.sh
# yalnız "uyg"/"echo" satırlarını aldığı için bu satır tabletlere geçmez). USB/dahili web kamerası (v4l2) desteği gelince kalkar.
echo "NoDisplay=true" >>"$R/usr/share/applications/angora-kamera.desktop"
uyg angora-fotograflar "Fotoğraflar" "Fotoğraflarınıza ve videolarınıza göz atın, düzenleyin ve albümlerde toplayın" "angora-fotograflar" "angora-fotograflar %f" "Graphics;Photography;Viewer;"
echo "Keywords=fotoğraf;fotoğraflar;foto;resim;galeri;albüm;video;ekran görüntüsü;anılar;photos;gallery;" >> "$R/usr/share/applications/angora-fotograflar.desktop"
uyg angora-metin "Metin Düzenleyici" "Düz metin, kod ve biçimli belgeler yazın ve düzenleyin" "angora-metin" "angora-metin %U" "Utility;TextEditor;Development;"
echo "Keywords=metin;düzenleyici;not defteri;kod;yazı;txt;markdown;notepad;textedit;editor;" >> "$R/usr/share/applications/angora-metin.desktop"
echo "MimeType=text/plain;text/markdown;text/x-markdown;text/x-python;text/x-python3;application/x-python;application/json;application/x-shellscript;text/x-shellscript;text/x-csrc;text/x-chdr;text/x-c++src;text/x-c++hdr;text/x-java;text/x-rust;text/x-go;text/javascript;application/javascript;text/x-qml;text/css;text/html;application/xml;text/xml;application/x-yaml;text/x-yaml;application/toml;text/x-log;text/x-ini;application/x-desktop;text/rtf;application/rtf;text/csv;text/x-tex;text/x-makefile;text/x-cmake;application/x-subrip;text/x-patch;text/x-diff;" >> "$R/usr/share/applications/angora-metin.desktop"
echo "Actions=yeni;" >> "$R/usr/share/applications/angora-metin.desktop"
printf '\n[Desktop Action yeni]\nName=Yeni Belge\nExec=angora-metin\n' >> "$R/usr/share/applications/angora-metin.desktop"
# WhatsApp: resmi WhatsApp Web gömülü (QtWebEngine); simge Papirus'taki "whatsapp"
uyg angora-whatsapp "WhatsApp" "WhatsApp ile mesajlaşın, sesli ve görüntülü arama yapın" "whatsapp" "angora-whatsapp %U" "Network;InstantMessaging;"
echo "Keywords=whatsapp;mesaj;sohbet;" >> "$R/usr/share/applications/angora-whatsapp.desktop"
echo "MimeType=x-scheme-handler/whatsapp;" >> "$R/usr/share/applications/angora-whatsapp.desktop"
# Spotify paketi .desktop dosyasını uygulama menüsüne koymuyor
[ -f "$R/usr/share/spotify/spotify.desktop" ] && cp "$R/usr/share/spotify/spotify.desktop" "$R/usr/share/applications/spotify.desktop"
# Teknik/yardımcı girdileri menüden gizle. Asıl liste angora/araclar.py GIZLI_UYGULAMALAR'dadır (paket
# güncellemesinde ve sonradan kurulan paketlerde de geçerli); buradaki NoDisplay başka menüler/KDE diyalogları için.
for gizle in debian-xterm debian-uxterm display-im6.q16 vim nm-connection-editor \
             org.gnome.Evince-previewer python3.13 htop org.kde.kscreen kde-mimeapps \
             remote-viewer xtigervncviewer \
             sdl-freerdp3 xfreerdp3 avahi-discover bssh bvnc qv4l2 qvidcap ibus-setup im-config \
             ca.desrt.dconf-editor designer assistant linguist qdbusviewer; do
  f="$R/usr/share/applications/$gizle.desktop"
  [ -f "$f" ] && ! grep -q '^NoDisplay=true' "$f" && echo "NoDisplay=true" >> "$f"
done
cat > "$R/usr/share/applications/mimeapps.list" <<'EOF'
[Default Applications]
application/vnd.debian.binary-package=angora-magaza.desktop
application/x-deb=angora-magaza.desktop
application/x-debian-package=angora-magaza.desktop
inode/directory=angora-dosyalar.desktop
text/plain=angora-metin.desktop
text/markdown=angora-metin.desktop
text/x-markdown=angora-metin.desktop
text/x-python=angora-metin.desktop
text/x-python3=angora-metin.desktop
application/x-python=angora-metin.desktop
application/json=angora-metin.desktop
application/x-shellscript=angora-metin.desktop
text/x-shellscript=angora-metin.desktop
text/x-csrc=angora-metin.desktop
text/x-chdr=angora-metin.desktop
text/x-c++src=angora-metin.desktop
text/x-c++hdr=angora-metin.desktop
text/x-java=angora-metin.desktop
text/x-rust=angora-metin.desktop
text/x-go=angora-metin.desktop
text/javascript=angora-metin.desktop
application/javascript=angora-metin.desktop
text/x-qml=angora-metin.desktop
text/css=angora-metin.desktop
application/xml=angora-metin.desktop
text/xml=angora-metin.desktop
application/x-yaml=angora-metin.desktop
text/x-yaml=angora-metin.desktop
application/toml=angora-metin.desktop
text/x-log=angora-metin.desktop
text/x-ini=angora-metin.desktop
application/x-desktop=angora-metin.desktop
text/x-tex=angora-metin.desktop
text/x-makefile=angora-metin.desktop
text/x-cmake=angora-metin.desktop
application/x-subrip=angora-metin.desktop
text/x-patch=angora-metin.desktop
text/x-diff=angora-metin.desktop
application/pdf=org.gnome.Evince.desktop
image/png=org.gnome.Loupe.desktop
image/jpeg=org.gnome.Loupe.desktop
image/webp=org.gnome.Loupe.desktop
image/gif=org.gnome.Loupe.desktop
video/mp4=io.github.celluloid_player.Celluloid.desktop
video/x-matroska=io.github.celluloid_player.Celluloid.desktop
audio/mpeg=angora-muzik.desktop
audio/mp4=angora-muzik.desktop
audio/x-m4a=angora-muzik.desktop
audio/flac=angora-muzik.desktop
audio/x-flac=angora-muzik.desktop
audio/ogg=angora-muzik.desktop
audio/x-vorbis+ogg=angora-muzik.desktop
audio/opus=angora-muzik.desktop
audio/x-wav=angora-muzik.desktop
audio/wav=angora-muzik.desktop
audio/aac=angora-muzik.desktop
application/zip=org.gnome.FileRoller.desktop
application/vnd.openxmlformats-officedocument.wordprocessingml.document=onlyoffice-desktopeditors.desktop
application/msword=onlyoffice-desktopeditors.desktop
application/vnd.oasis.opendocument.text=onlyoffice-desktopeditors.desktop
application/rtf=onlyoffice-desktopeditors.desktop
application/vnd.openxmlformats-officedocument.spreadsheetml.sheet=onlyoffice-desktopeditors.desktop
application/vnd.ms-excel=onlyoffice-desktopeditors.desktop
application/vnd.oasis.opendocument.spreadsheet=onlyoffice-desktopeditors.desktop
text/csv=onlyoffice-desktopeditors.desktop
application/vnd.openxmlformats-officedocument.presentationml.presentation=onlyoffice-desktopeditors.desktop
application/vnd.ms-powerpoint=onlyoffice-desktopeditors.desktop
application/vnd.oasis.opendocument.presentation=onlyoffice-desktopeditors.desktop
x-scheme-handler/http=firefox-esr.desktop
application/x-rdp=angora-uzak.desktop
x-scheme-handler/rdp=angora-uzak.desktop
x-scheme-handler/vnc=angora-uzak.desktop
text/vcard=angora-kisiler.desktop
text/x-vcard=angora-kisiler.desktop
x-scheme-handler/matrix=angora-mesajlar.desktop
x-scheme-handler/sms=angora-mesajlar.desktop
x-scheme-handler/smsto=angora-mesajlar.desktop
x-scheme-handler/whatsapp=angora-whatsapp.desktop
application/x-ms-dos-executable=angora-windows.desktop
application/x-msdownload=angora-windows.desktop
application/x-ms-ne-executable=angora-windows.desktop
application/x-msi=angora-windows.desktop
application/x-ms-installer=angora-windows.desktop
application/x-bat=angora-windows.desktop
application/vnd.appimage=angora-appimage.desktop
application/x-iso9660-appimage=angora-appimage.desktop
text/calendar=angora-takvim.desktop
x-scheme-handler/https=firefox-esr.desktop
text/html=firefox-esr.desktop
EOF
mkdir -p "$R/etc/xdg" && cp "$R/usr/share/applications/mimeapps.list" "$R/etc/xdg/mimeapps.list"
rm -f "$R/usr/share/applications/angora-run.desktop" "$R/usr/bin/angora-run" "$R/usr/bin/angora-shell"

# ── Oturum ───────────────────────────────────────────────────────
cat > "$R/usr/bin/angora-session" <<'EOF'
#!/bin/sh
# Angora oturumu: KWin (görünmez pencere motoru) + Angora Kabuk.
# "angora-session ilk": kurulumdan sonraki ilk açılışta Kurulum Yardımcısı oturumu.
export XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=Angora:GNOME XDG_SESSION_DESKTOP=angora
export XCURSOR_THEME=Adwaita XCURSOR_SIZE=24 QT_QPA_PLATFORM="wayland;xcb" QT_QPA_PLATFORMTHEME=kde MOZ_ENABLE_WAYLAND=1
# Erişilebilirlik: Qt uygulamaları Sesli Anlatım (Orca, AT-SPI) tarafından her zaman okunabilsin
export QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1 QT_ACCESSIBILITY=1
# Electron uygulamalarının (Claude vb.) pencere düğmeleri trafik ışığı: GTK 3 modülü, başka süreçte etkisiz
[ -f /usr/lib/x86_64-linux-gnu/gtk-3.0/modules/libangora-electron.so ] && export GTK_MODULES="${GTK_MODULES:+$GTK_MODULES:}angora-electron"
[ -n "$LANG" ] || export LANG=tr_TR.UTF-8
ICI=/usr/lib/angora/oturum-ici
[ "$1" = ilk ] && ICI=/usr/lib/angora/ilk-ici
mkdir -p "$HOME/.cache"
# Ekran Alıntısı KWin ScreenShot2'yi kullanır; Python uygulamaları .desktop izniyle eşleşmediği için gerekli
export KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1
if [ -z "$DBUS_SESSION_BUS_ADDRESS" ]; then set -- dbus-run-session; else set --; fi
"$@" kwin_wayland --xwayland --no-lockscreen --exit-with-session=$ICI >"$HOME/.cache/angora-oturum.log" 2>&1
kod=$?
# KWin çöktüyse (sinyalle bitti) oturum kapanmış olur: sonraki girişte sade bir açıklama gösterilir (angora-panik)
[ $kod -ge 128 ] && date +%s > "$HOME/.cache/angora-oturum-coktu"
exit $kod
EOF
cat > "$R/usr/lib/angora/oturum-ici" <<'EOF'
#!/bin/sh
# KWin açıldıktan sonra: yardımcı servisler, (canlı sistemde) kurulum ortamı, kabuk
dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XCURSOR_THEME QT_QPA_PLATFORMTHEME ${GTK_MODULES:+GTK_MODULES} 2>/dev/null
# Ayar/ekran paylaşımı portalı girişte, bu ortam yazılmadan önce D-Bus'tan uyanıyor (wireplumber çağırıyor) ve
# XDG_CURRENT_DESKTOP'u boş gördüğü için angora-portals.conf'u okumuyordu: ekran paylaşımı ve ekran görüntüsü arayüzleri
# hiç yoktu (Chrome günlüğünde "Properties.Get InvalidArgs"). Ortam yokken başlaması koşulla engellenir
# (xdg-desktop-portal*.service.d/angora.conf); burada doğru ortamla başlatılır.
# NVIDIA kartı olmayan bilgisayarda GLVND yine de NVIDIA kitaplıklarını yükler. Hep açık duran iki pencere hizmeti
# (yönetici şifresi, ekran paylaşımı) yalnız Mesa'yı kullanır. Oturumun tamamına verilmez: Flatpak uygulamaları bozulur.
EGL=""; M=/usr/share/glvnd/egl_vendor.d/50_mesa.json
[ -f "$M" ] && ! grep -qsx 0x10de /sys/bus/pci/devices/*/vendor && EGL="__EGL_VENDOR_LIBRARY_FILENAMES=$M"
[ -n "$XDG_RUNTIME_DIR" ] && printf '%s\n' "$EGL" > "$XDG_RUNTIME_DIR/angora-egl.env"
systemctl --user --no-block restart xdg-desktop-portal.service 2>/dev/null
for a in /usr/lib/x86_64-linux-gnu/libexec/polkit-kde-authentication-agent-1; do [ -x "$a" ] && env $EGL "$a" & done
xdg-user-dirs-update 2>/dev/null
# Ekranın piksel yoğunluğuna göre ölçek (yalnız ilk girişte; sonra Ayarlar → Ekranlar)
/usr/lib/angora/angora-donanim olcek 2>/dev/null &
# Sanal makinede pencere boyutlanınca ekran çözünürlüğü ona uyar (gerçek bilgisayarda hemen çıkar)
/usr/lib/angora/angora-vm-ekran 2>/dev/null &
# Erişilebilirlik hizmeti: kayıtlı ayarları uygular (Sesli Anlatım, Büyüteç, tek kanal ses…), kısayolları karşılar
/usr/lib/angora/angora-erisim hizmet >>"$HOME/.cache/angora-erisim.log" 2>&1 &
# Canlı oturum: parola anahtarlığı (gnome-keyring) şifresiz hazırlanır; uygulamalar "anahtarlık şifresi seçin" sormaz
[ -d /run/live/medium ] && python3 -m angora.gizli canli 2>/dev/null &
# NitroDrop (AirDrop benzeri paylaşım) oturum hizmeti
systemctl --user start angora-drop.service 2>/dev/null &
# graphical-session.target bu oturumda etkinleşmez (oturumu systemd açmıyor); ona bağlı kendi hizmetlerimiz burada başlar:
# gelen arama zili (telefon çalınca) ve dahili hoparlör iyileştirme
systemctl --user --no-block start angora-arama.service angora-ses-gur.service 2>/dev/null
# MEB sertifikası açıldı/kapandıysa bu hesabın tarayıcı (NSS) veritabanları eşitlenir (angora/okul.py)
python3 -m angora.okul esitle >>"$HOME/.cache/angora-okul.log" 2>&1 &
# Telefon izleyici (iPhone/Android takılınca bildirim, Dosyalar'da Aygıtlar, telefondan internet)
/usr/lib/angora/angora-telefon >>"$HOME/.cache/angora-telefon.log" 2>&1 &
# Önceki açılışta çekirdek paniği ya da önceki oturumda KWin çökmesi olduysa, masaüstü açılınca bir kez sade pencere
/usr/lib/angora/angora-panik bildir >>"$HOME/.cache/angora-panik.log" 2>&1 &
# Yeniden yüklemeden sonra: önceki sistemde olup yenisinde olmayan uygulamalar için bir kez geri yükleme penceresi
/usr/lib/angora/angora-uygulama-geri bildir >>"$HOME/.cache/angora-uygulama-geri.log" 2>&1 &
# Kendi çerçevesini çizen uygulamalar (Chrome ailesi, Flatpak dahil) AngoraOS pencere tasarımına uydurulur
/usr/lib/angora/angora-uygulama-uyum oturum >>"$HOME/.cache/angora-uyum.log" 2>&1 &
# Oyun: Steam Play (Proton) tüm oyunlar için açık (bir kez, Steam kapalıyken) ve GE-Proton sürümleri Steam'e bağlı
/usr/lib/angora/angora-proton hazirla >>"$HOME/.cache/angora-proton.log" 2>&1 &
# KWin giriş aygıtlarını (fare/klavye) hazırlamadan açılan istemci girdi alamıyor: kısa bekleme
sleep 2
# Kurulum ortamı (ISO): masaüstü yerine doğrudan kurulum açılır; "Kurmadan Dene" (çıkış kodu 3) masaüstüne geçer
if [ -d /run/live/medium ] && [ ! -e "${XDG_RUNTIME_DIR:-/tmp}/angora-dene" ]; then
  while true; do
    /usr/bin/angora-kurulum >>"$HOME/.cache/angora-kurulum.log" 2>&1
    [ $? -eq 3 ] && { touch "${XDG_RUNTIME_DIR:-/tmp}/angora-dene"; break; }
    sleep 1
  done
fi
# Kurulum Yardımcısı'nda "Windows'tan Taşı'yı aç" seçildiyse ilk girişte bir kez (kabuk açıldıktan sonra)
if [ -e "$HOME/.config/angora/windows-tasi-ac" ]; then
  rm -f "$HOME/.config/angora/windows-tasi-ac"
  (sleep 8; exec /usr/bin/angora-tasi) >>"$HOME/.cache/angora-tasi.log" 2>&1 &
fi
# Kabuk çökerse sessizce yeniden başlat (oturum kapanmasın). İki dakikada üç kez çökerse kullanıcıya bir kez
# sade uyarı (angora-panik kabuk) çıkar ve yeniden başlatmalar arası bekleme uzar (döngü işlemciyi yormasın).
sayi=0; ilk=0; uyarildi=0
while true; do
  # Çöken kabuğun boşta-kalma izleyicisi (swayidle) artakalmasın: yenisi ayarları yeniden kurar
  pkill -u "$(id -u)" -x swayidle 2>/dev/null
  /usr/bin/angora-kabuk >>"$HOME/.cache/angora-kabuk.log" 2>&1 && break
  simdi=$(date +%s)
  [ $((simdi - ilk)) -gt 120 ] && { ilk=$simdi; sayi=0; }
  sayi=$((sayi + 1))
  if [ $sayi -ge 3 ]; then
    [ $uyarildi -eq 0 ] && { uyarildi=1; /usr/lib/angora/angora-panik kabuk >/dev/null 2>&1 & }
    sleep 5
  else
    sleep 1
  fi
done
EOF
cat > "$R/usr/lib/angora/ilk-ici" <<'EOF'
#!/bin/sh
# İlk açılış: Kurulum Yardımcısı (Merhaba → dil → bölge → ağ → hesap → görünüm)
dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XCURSOR_THEME QT_QPA_PLATFORMTHEME ${GTK_MODULES:+GTK_MODULES} 2>/dev/null
/usr/lib/angora/angora-donanim olcek 2>/dev/null &
# Sanal makinede pencere boyutlanınca ekran çözünürlüğü ona uyar (gerçek bilgisayarda hemen çıkar)
/usr/lib/angora/angora-vm-ekran 2>/dev/null &
# Erişilebilirlik hizmeti: kayıtlı ayarları uygular (Sesli Anlatım, Büyüteç, tek kanal ses…), kısayolları karşılar
/usr/lib/angora/angora-erisim hizmet >>"$HOME/.cache/angora-erisim.log" 2>&1 &
sleep 2
while true; do
  /usr/bin/angora-yardimci >>"$HOME/.cache/angora-yardimci.log" 2>&1 && break
  sleep 1
done
EOF
chmod 755 "$R/usr/bin/angora-session" "$R/usr/lib/angora/oturum-ici" "$R/usr/lib/angora/ilk-ici"
mkdir -p "$R/usr/share/wayland-sessions"
cat > "$R/usr/share/wayland-sessions/angora-ilk.desktop" <<'EOF'
[Desktop Entry]
Name=AngoraOS Kurulum Yardımcısı
Exec=/usr/bin/angora-session ilk
Type=Application
DesktopNames=Angora
NoDisplay=true
EOF
cat > "$R/usr/share/wayland-sessions/angora.desktop" <<'EOF'
[Desktop Entry]
Name=AngoraOS
Comment=Angora masaüstü
Exec=/usr/bin/angora-session
Type=Application
DesktopNames=Angora
EOF

# ── KWin: dekorasyon (düğmeler solda), Meta = Launchpad, imleç ───
# Angora pencere çerçevesi (KWin KDecoration3 eklentisi, kwin/dekor): kendi başlığını çizmeyen
# tüm uygulamalar (Qt/KDE, Electron, Java, Wine, X11) trafik ışıklarıyla açılır.
# Derleme ortamı kök dosya sistemiyle aynı Debian sürümü olmalı (ABI). Araçlar yoksa kurulur.
DEKOR_DIZIN="$R/usr/lib/x86_64-linux-gnu/qt6/plugins/org.kde.kdecoration3"
GTK3_MODUL="$R/usr/lib/x86_64-linux-gnu/gtk-3.0/modules"
# Paketle güncellemede (angora-masaustu postinst) derleyici yok: aşağıdaki üç parça paketle hazır gelir
# (distro/paket/paketle.sh aynı cmake adımlarıyla derler). Olmayan parça ISO'daki gibi atlanır.
if [ -n "${ANGORA_DERLENMIS:-}" ]; then
  H="$ANGORA_DERLENMIS"
  if [ -f "$H/org.angoraos.decoration.so" ]; then install -Dm644 "$H/org.angoraos.decoration.so" "$DEKOR_DIZIN/org.angoraos.decoration.so"; fi
  if [ -f "$H/angora-ekran-ayna" ]; then install -Dm755 "$H/angora-ekran-ayna" "$R/usr/bin/angora-ekran-ayna"; fi
  if [ -f "$H/angora-kabuk" ]; then install -Dm755 "$H/angora-kabuk" "$R/usr/lib/angora/angora-kabuk"; fi
  if [ -f "$H/libangora-electron.so" ]; then install -Dm644 "$H/libangora-electron.so" "$GTK3_MODUL/libangora-electron.so"; fi
  if [ -f "$H/bulanik/libangorabulanik.so" ]; then
    mkdir -p "$R/usr/share/angora/qml/org/angoraos/bulanik"; install -m644 "$H"/bulanik/* "$R/usr/share/angora/qml/org/angoraos/bulanik/"
  fi
else
if [ ! -f /usr/include/KDecoration3/KDecoration3/Decoration ] || ! command -v cmake >/dev/null; then
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libkdecorations3-dev cmake     extra-cmake-modules g++ make qt6-base-dev libkf6coreaddons-dev >/dev/null 2>&1 || true
fi
rm -rf /tmp/angora-dekor
if cmake -S "$D/kwin/dekor" -B /tmp/angora-dekor -DCMAKE_BUILD_TYPE=Release >/tmp/angora-dekor.log 2>&1    && make -C /tmp/angora-dekor >>/tmp/angora-dekor.log 2>&1; then
  install -Dm644 /tmp/angora-dekor/org.angoraos.decoration.so "$DEKOR_DIZIN/org.angoraos.decoration.so"
else
  echo "UYARI: Angora pencere çerçevesi derlenemedi (/tmp/angora-dekor.log); KWin Breeze kullanacak"
fi
# Ekran yansıtma yardımcısı (Ayarlar → Ekranlar → Yansıt; kscreen-doctor yansıtmayı ayarlayamıyor)
[ -d /usr/include/KF6/KScreen ] || DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libkscreen-dev >/dev/null 2>&1 || true
rm -rf /tmp/angora-ayna
if cmake -S "$D/kwin/ayna" -B /tmp/angora-ayna -DCMAKE_BUILD_TYPE=Release >/tmp/angora-ayna.log 2>&1 && make -C /tmp/angora-ayna >>/tmp/angora-ayna.log 2>&1; then
  install -Dm755 /tmp/angora-ayna/angora-ekran-ayna "$R/usr/bin/angora-ekran-ayna"
else
  echo "UYARI: ekran yansıtma yardımcısı derlenemedi (/tmp/angora-ayna.log); Ekranlar'da Yansıt seçeneği görünmez"
fi
# Buzlu cam: KWin gerçek bulanıklık ipucu için QML eklentisi (kwin/bulanik → import org.angoraos.bulanik).
# Derlenemezse Angora/Bulanik.qml sessizce hiçbir şey yapmaz, paneller opak kalır.
{ [ -f /usr/include/KF6/KWindowSystem/KWindowEffects ] && [ -d /usr/lib/x86_64-linux-gnu/cmake/KWayland ]; } || DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends libkf6windowsystem-dev qt6-declarative-dev kwayland-dev >/dev/null 2>&1 || true
rm -rf /tmp/angora-bulanik
if cmake -S "$D/kwin/bulanik" -B /tmp/angora-bulanik -DCMAKE_BUILD_TYPE=Release >/tmp/angora-bulanik.log 2>&1 && make -C /tmp/angora-bulanik >>/tmp/angora-bulanik.log 2>&1; then
  mkdir -p "$R/usr/share/angora/qml/org/angoraos/bulanik"
  install -m644 /tmp/angora-bulanik/org/angoraos/bulanik/qmldir /tmp/angora-bulanik/org/angoraos/bulanik/*.qmltypes \
                /tmp/angora-bulanik/org/angoraos/bulanik/libangorabulanik.so "$R/usr/share/angora/qml/org/angoraos/bulanik/"
else
  echo "UYARI: bulanıklık eklentisi derlenemedi (/tmp/angora-bulanik.log); paneller bulanıksız"
fi
# Kabuk başlatıcısı (kwin/baslatici)
command -v python3-config >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends python3-dev gcc >/dev/null 2>&1 || true
gcc -O2 $(python3-config --includes) "$D/kwin/baslatici/angora-kabuk.c" -o /tmp/angora-kabuk-ikili $(python3-config --ldflags --embed) 2>/tmp/angora-kabuk.log \
  && install -Dm755 /tmp/angora-kabuk-ikili "$R/usr/lib/angora/angora-kabuk" \
  || echo "UYARI: kabuk başlatıcısı derlenemedi (/tmp/angora-kabuk.log); küçültme efekti Dock simgesini hedeflemez"
# Electron uygulamalarının pencere düğmeleri (electron/angora-electron.c; geliştirme paketi gerekmez)
gcc -shared -fPIC -O2 -o /tmp/libangora-electron.so "$D/electron/angora-electron.c" 2>/tmp/angora-electron.log \
  && install -Dm644 /tmp/libangora-electron.so "$GTK3_MODUL/libangora-electron.so" \
  || echo "UYARI: Electron modülü derlenemedi (/tmp/angora-electron.log); Claude gibi uygulamaların düğmeleri gri kalır"
fi   # ANGORA_DERLENMIS
# Kapak kapanınca: harici ekran takılıysa (ya da yuvadaysa) uyumaz, iş harici ekranda sürer (KWin dahili ekranı kapatır)
mkdir -p "$R/etc/systemd/logind.conf.d"
printf '[Login]\nHandleLidSwitch=suspend\nHandleLidSwitchExternalPower=suspend\nHandleLidSwitchDocked=ignore\n' > "$R/etc/systemd/logind.conf.d/angora-kapak.conf"
# Uykudan fare ya da klavyeyle uyanma (macOS gibi): USB fare/klavyenin uyandırma izni açılır. Dizüstünün kendi
# klavyesi ve güç düğmesi zaten uyandırır.
mkdir -p "$R/etc/udev/rules.d"
cat > "$R/etc/udev/rules.d/90-angora-uyandirma.rules" <<'EOF'
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", ATTR{bInterfaceClass}=="03", ATTR{bInterfaceProtocol}=="01|02", RUN+="/bin/sh -c 'w=/sys$env{DEVPATH}/../power/wakeup; [ -w $$w ] && echo enabled > $$w'"
EOF
# Parmak izi okuyucu uyutulmaz: libfprint okuyucular için USB otomatik uykuyu açar (hwdb: ID_AUTOSUSPEND=1 +
# ID_PERSIST=0, yalnız onun dosyası ikisini birlikte yazar). Dizüstü okuyucuların (Goodix, Elan…) bir kısmı bu
# uykudan düzgün uyanmaz: fprintd "okuyucu çıkarıldı" (verify-disconnected) der, okuma yarıda kalır. Windows
# sürücüsü okuyucuyu uyutmaz; burada da 60-autosuspend.rules'tan sonra güç yönetimi "on" yapılır.
# iPhone kablo hizmeti bekçisi (bin/angora-usbmuxd-bekci): usbmuxd takılan telefonu kaybederse yeniden başlatır; telefon
# takılıyken çalışır, çıkınca biter.
cat > "$R/etc/udev/rules.d/90-angora-usbmuxd.rules" <<'EOF'
ACTION=="add|bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{PRODUCT}=="5ac/12[9a]*", TAG+="systemd", ENV{SYSTEMD_WANTS}+="angora-usbmuxd-bekci.service"
EOF
cat > "$R/etc/systemd/system/angora-usbmuxd-bekci.service" <<'EOF'
[Unit]
Description=iPhone kablo hizmeti bekçisi (usbmuxd)
ConditionPathExists=/usr/sbin/usbmuxd
ConditionPathExists=/usr/bin/idevice_id
CollectMode=inactive-or-failed
StartLimitIntervalSec=0

[Service]
ExecStart=/usr/lib/angora/angora-usbmuxd-bekci
Nice=10
ProtectHome=yes
PrivateTmp=yes
NoNewPrivileges=yes
EOF
cat > "$R/etc/udev/rules.d/90-angora-parmak-izi.rules" <<'EOF'
ACTION=="add|change|bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ENV{ID_AUTOSUSPEND}=="1", ENV{ID_PERSIST}=="0", TEST=="power/control", ATTR{power/control}="on"
EOF
# Eski libfprint'in kaydettiği, hiç tanınamayacak parmak izleri: kayıtları yalnız kök okur, fprintd başlarken taranır ve
# Ayarlar "yeniden kaydedin" der. "+-": fprintd'nin kısıtlarından bağımsız; başarısızlığı hizmeti engellemez.
mkdir -p "$R/etc/systemd/system/fprintd.service.d"
printf '[Service]\nExecStartPre=+-/usr/bin/timeout 5 /usr/lib/angora/angora-parmak tara\n' > "$R/etc/systemd/system/fprintd.service.d/angora.conf"
if [ "$R" = / ] && command -v udevadm >/dev/null; then
  udevadm control --reload 2>/dev/null || true
  udevadm trigger --subsystem-match=usb --action=change 2>/dev/null || true
fi
cat > "$R/etc/xdg/kwinrc" <<'EOF'
[org.kde.kdecoration2]
library=org.angoraos.decoration
theme=Angora
ButtonsOnLeft=XIA
ButtonsOnRight=
BorderSize=None
BorderSizeAuto=false

[Windows]
TitlebarDoubleClickCommand=Maximize
Placement=Centered
BorderlessMaximizedWindows=false
ElectricBorderMaximize=true
ElectricBorderTiling=true

[ModifierOnlyShortcuts]
Meta=org.angoraos.Kabuk,/Kabuk,org.angoraos.Kabuk,Launchpad

[Plugins]
blurEnabled=true
contrastEnabled=true
slideEnabled=true
kwin4_effect_scaleEnabled=true
magiclampEnabled=true
kwin4_effect_squashEnabled=false
squashEnabled=false
# Mission Control (Ctrl+↑, F3) KWin Genel Bakış efektiyle, Uygulama Exposé (Ctrl+↓) Pencere Görünümü efektiyle
overviewEnabled=true
windowviewEnabled=true
desktopchangeosdEnabled=false
# Erişilebilirlik: Büyüteç (Süper+= / Süper+-) ve Angora erişilebilirlik kısayolları (kwin/betik/erisim.qml)
zoomEnabled=true
angora-erisimEnabled=true

[ElectricBorders]
TopLeft=None
TopRight=None
BottomLeft=None
BottomRight=None
Top=None
Bottom=None
Left=None
Right=None

[Effect-overview]
BorderActivate=9
TouchBorderActivate=9

[Effect-windowview]
BorderActivateAll=9

[Effect-magiclamp]
AnimationDuration=300

[Compositing]
LatencyPolicy=Low

[Wayland]
EnablePrimarySelection=true

[TabBox]
LayoutName=thumbnail_grid

# Meta+Tab (macOS Cmd+Tab): uygulama değiştirici, uygulama başına bir simge
[TabBoxAlternative]
LayoutName=big_icons
ApplicationsMode=1
HighlightWindows=false
EOF
cat > "$R/etc/xdg/breezerc" <<'EOF'
[Common]
OutlineCloseButton=false
ShadowSize=ShadowLarge
ShadowStrength=110

[Windows]
DrawBorderOnMaximizedWindows=false
ButtonSize=ButtonSmall
DrawTitleBarSeparator=false
EOF
cat > "$R/etc/xdg/kcminputrc" <<'EOF'
[Mouse]
cursorTheme=Adwaita
cursorSize=24
EOF
cat > "$R/etc/xdg/kdeglobals" <<'EOF'
[Icons]
Theme=Papirus-Dark

[Sounds]
Theme=angora

[General]
font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
fixed=JetBrains Mono,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
TerminalApplication=kgx
ColorScheme=BreezeDark
EOF
# Varsayılan koyu renk şeması: Qt/KDE uygulamaları ve pencere çerçevesi (plasma-integration ile).
# Ayarlar'daki koyu/açık seçimi kullanıcının kdeglobals'ını değiştirir (servis.py: _kde_renk).
if [ -f "$R/usr/share/color-schemes/BreezeDark.colors" ]; then
  { echo; sed '/^\[General\]/,/^$/d' "$R/usr/share/color-schemes/BreezeDark.colors"; } >> "$R/etc/xdg/kdeglobals"
fi
cat > "$R/etc/xdg/kglobalshortcutsrc" <<'EOF'
[kwin]
Window Close=Meta+W\tAlt+F4,Alt+F4,Pencereyi Kapat
Window Fullscreen=Meta+Ctrl+F,none,Tam Ekran
Walk Through Windows=Alt+Tab,Alt+Tab,Pencereler Arasında Geçiş
Walk Through Windows Alternative=Meta+Tab,none,Uygulamalar Arasında Geçiş
Walk Through Windows Alternative (Reverse)=Meta+Shift+Tab,none,Uygulamalar Arasında Geçiş (Geri)
Walk Through Windows of Current Application=Meta+`\tAlt+`,Alt+`,Uygulamanın Pencereleri Arasında Geçiş
Expose=Ctrl+F9,Ctrl+F9,Masaüstündeki Pencereler
ExposeClass=Ctrl+Down,Ctrl+F7,Uygulama Exposé
ExposeAll=Ctrl+F10,Ctrl+F10,Tüm Pencereler
Window Minimize=Meta+M,Meta+PgDown,Pencereyi Küçült
Window Maximize=Meta+Up,Meta+PgUp,Pencereyi Büyüt
Show Desktop=Meta+F3,Meta+D,Masaüstünü Göster
Overview=Ctrl+Up\tF3,Meta+W,Mission Control
Window One Screen to the Right=Meta+Shift+Right,Meta+Shift+Right,Pencereyi Sağdaki Ekrana Taşı
Window to Next Screen=none,none,Pencereyi Sonraki Ekrana Taşı
Window One Screen to the Left=Meta+Shift+Left,Meta+Shift+Left,Pencereyi Soldaki Ekrana Taşı
Window to Previous Screen=none,none,Pencereyi Önceki Ekrana Taşı
EOF
mkdir -p "$R/usr/share/icons/default"
printf '[Icon Theme]\nInherits=Adwaita\n' > "$R/usr/share/icons/default/index.theme"

# ── Sistem sesleri: freedesktop ses teması "angora" (desktop/sesler, FL Studio'da hazırlandı) ──
# Kabuk kendi seslerini angora/sesler.py ile çalar; tema sayesinde Firefox, GTK ve KDE uygulamaları da aynı sesleri kullanır.
mkdir -p "$R/usr/share/sounds/angora/stereo"
cp "$D"/sesler/*.oga "$R/usr/share/sounds/angora/stereo/" 2>/dev/null || true
cat > "$R/usr/share/sounds/angora/index.theme" <<'EOF2'
[Sound Theme]
Name=Angora
Comment=AngoraOS sistem sesleri
Inherits=freedesktop
Directories=stereo

[stereo]
OutputProfile=stereo
EOF2
# freedesktop olay adları → bizim dosyalar (başka uygulamalar bu adlarla ister)
for e in "bildirim message-new-instant message-new-email message" "bildirim dialog-information" \
         "uyari bell bell-window-system dialog-warning dialog-question" \
         "ekran-resmi screen-capture camera-shutter" "cop-bosalt trash-empty" \
         "aygit-takildi device-added" "aygit-cikti device-removed" "sarj-basladi power-plug" \
         "pil-az battery-low battery-caution" "ses-degisti audio-volume-change" \
         "tamamlandi complete" "acilis desktop-login service-login" "mesaj-gitti message-sent-instant" \
         "hata dialog-error" "arama phone-incoming-call" "arama-bitti phone-hangup"; do
  set -- $e; kaynak=$1; shift
  for ad in "$@"; do ln -sf "$kaynak.oga" "$R/usr/share/sounds/angora/stereo/$ad.oga"; done
done

# ── GTK / GNOME uygulamaları ve Firefox: Angora görünümü ─────────
for v in 3.0 4.0; do
  mkdir -p "$R/etc/gtk-$v"
  cat > "$R/etc/gtk-$v/settings.ini" <<'EOF'
[Settings]
gtk-application-prefer-dark-theme=true
gtk-icon-theme-name=Papirus-Dark
gtk-font-name=Inter 10
gtk-cursor-theme-name=Adwaita
gtk-decoration-layout=close,minimize,maximize:
gtk-titlebar-double-click=toggle-maximize
gtk-enable-animations=true
gtk-sound-theme-name=angora
gtk-enable-event-sounds=true
EOF
done
# Electron pencere düğmelerinin renkli yuvarlakları (yalnız angora-electron modülü kullanır; electron/angora-electron.c)
install -Dm644 "$D/electron/index.theme" "$R/usr/share/icons/AngoraElectron/index.theme"
mkdir -p "$R/usr/share/icons/AngoraElectron/simge"
install -m644 "$D"/electron/simge/*.svg "$R/usr/share/icons/AngoraElectron/simge/"
mkdir -p "$R/etc/dconf/profile" "$R/etc/dconf/db/local.d"
printf 'user-db:user\nsystem-db:local\n' > "$R/etc/dconf/profile/user"
cat > "$R/etc/dconf/db/local.d/00-angora" <<'EOF'
[org/gnome/desktop/interface]
color-scheme='prefer-dark'
gtk-theme='Adwaita-dark'
icon-theme='Papirus-Dark'
cursor-theme='Adwaita'
font-name='Inter 10'
document-font-name='Inter 10'
monospace-font-name='JetBrains Mono 10'
enable-hot-corners=false

[org/gnome/desktop/wm/preferences]
button-layout='close,minimize,maximize:'
action-double-click-titlebar='toggle-maximize'

[org/gnome/desktop/sound]
theme-name='angora'
event-sounds=true
input-feedback-sounds=false

[org/gnome/Console]
theme='night'
EOF
chroot "$R" dconf update || echo "UYARI: dconf update çalışmadı"
# Portal: libadwaita/GTK uygulamaları koyu tema ve düğme düzenini buradan okur
mkdir -p "$R/usr/share/xdg-desktop-portal"
cat > "$R/usr/share/xdg-desktop-portal/angora-portals.conf" <<'EOF'
[preferred]
default=gtk
org.freedesktop.impl.portal.Settings=angora;gtk
org.freedesktop.impl.portal.Screenshot=kde
org.freedesktop.impl.portal.ScreenCast=kde
org.freedesktop.impl.portal.RemoteDesktop=kde
org.freedesktop.impl.portal.Secret=gnome-keyring
EOF
# Portal, oturum ortamı (WAYLAND_DISPLAY) yazılmadan D-Bus'tan uyanırsa GTK arka ucu ekransız açılıp düşüyor; D-Bus o
# başarısız başlatmayı bekletirken sonraki istekler 25'er saniye takılıyordu. Ortam gelene kadar hiç başlamaz.
for h in xdg-desktop-portal xdg-desktop-portal-gtk plasma-xdg-desktop-portal-kde; do
  mkdir -p "$R/usr/lib/systemd/user/$h.service.d"
  printf '[Unit]\nConditionEnvironment=|WAYLAND_DISPLAY\nConditionEnvironment=|DISPLAY\n' > "$R/usr/lib/systemd/user/$h.service.d/angora.conf"
done
# KDE arka ucu ekran paylaşımı/görüntüsü arayüzlerini yalnız masaüstü adı "KDE" ise açar; pencerelerinin istediği QML
# parçaları plasma-workspace'tedir (kurulu değil), küçük karşılıkları desktop/qml/portal'da ve yalnız bu hizmet görür.
mkdir -p "$R/usr/lib/systemd/user/plasma-xdg-desktop-portal-kde.service.d"
cat > "$R/usr/lib/systemd/user/plasma-xdg-desktop-portal-kde.service.d/angora.conf" <<'EOF'
[Unit]
ConditionEnvironment=|WAYLAND_DISPLAY
ConditionEnvironment=|DISPLAY
[Service]
Environment=XDG_CURRENT_DESKTOP=KDE QML_IMPORT_PATH=/usr/share/angora/qml/portal
EnvironmentFile=-%t/angora-egl.env
EOF
# Pencere düğmeleri: macOS trafik ışıkları (GTK3, GTK4/libadwaita; Firefox da GTK3 stilini kullanır)
cat > "$R/usr/share/angora/gtk.css" <<'EOF'
/* AngoraOS: pencere düğmeleri soldaki kırmızı/sarı/yeşil yuvarlaklar; simge yalnız üzerine gelince görünür */
windowcontrols { border-spacing: 0; margin: 0 2px; }
windowcontrols > button,
headerbar button.titlebutton, .titlebar button.titlebutton {
  min-width: 14px; min-height: 14px; padding: 0; margin: 0 4px;
  border-radius: 9999px; border: none; box-shadow: none; background: none; outline: none;
}
windowcontrols > button > image,
headerbar button.titlebutton > image, .titlebar button.titlebutton > image {
  min-width: 14px; min-height: 14px; padding: 0; margin: 0; border-radius: 9999px;
  -gtk-icon-size: 10px; color: transparent; background-image: none;
  background-color: #FF5F57; box-shadow: inset 0 0 0 1px rgba(0,0,0,0.14);
}
windowcontrols > button.minimize > image, button.titlebutton.minimize > image { background-color: #FEBC2E; }
windowcontrols > button.maximize > image, button.titlebutton.maximize > image { background-color: #28C840; }
windowcontrols > button:hover > image, button.titlebutton:hover > image { color: rgba(0,0,0,0.6); }
windowcontrols > button:hover, windowcontrols > button:active,
button.titlebutton:hover, button.titlebutton:active { background: none; box-shadow: none; }
window:backdrop windowcontrols > button > image, window:backdrop button.titlebutton > image { background-color: rgba(128,128,128,0.45); }
EOF
# GTK 3 border-spacing ve -gtk-icon-size özelliklerini tanımaz (her uygulama günlüğe uyarı yazıyordu): ona ayrı kopya
sed 's/border-spacing: 0; //; s/-gtk-icon-size: 10px; //' "$R/usr/share/angora/gtk.css" > "$R/usr/share/angora/gtk3.css"
for v in 3 4; do mkdir -p "$R/etc/skel/.config/gtk-$v.0"; rm -f "$R/etc/skel/.config/gtk-$v.0/gtk.css"; done
ln -s /usr/share/angora/gtk3.css "$R/etc/skel/.config/gtk-3.0/gtk.css"; ln -s /usr/share/angora/gtk.css "$R/etc/skel/.config/gtk-4.0/gtk.css"
# Firefox: koyu, sol trafik ışıkları, sekmeler başlık çubuğunda
FFD="$R/usr/lib/firefox-esr"
mkdir -p "$R/etc/firefox-esr" "$FFD/browser/defaults/profile/chrome"
cat > "$R/etc/firefox-esr/angora.js" <<'EOF'
// AngoraOS: Firefox pencere tasarımına uysun
pref("browser.tabs.inTitlebar", 1);
pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
pref("extensions.activeThemeID", "firefox-compact-dark@mozilla.org");
pref("ui.systemUsesDarkTheme", 1);
pref("widget.gtk.overlay-scrollbars.enabled", true);
pref("widget.gtk.rounded-bottom-corners.enabled", true);
pref("intl.locale.requested", "tr");
pref("browser.startup.homepage", "https://duckduckgo.com/?kl=tr-tr");
pref("browser.search.region", "TR");
pref("widget.use-xdg-desktop-portal.file-picker", 1);
pref("browser.aboutwelcome.enabled", false);
pref("browser.shell.checkDefaultBrowser", false);
// Orta tuşa basılı tutup kaydırma (Windows gibi); orta tuşla yapıştırma kapalı
pref("general.autoScroll", true);
pref("middlemouse.paste", false);
pref("middlemouse.contentLoadURL", false);
pref("datareporting.policy.firstRunURL", "");
// Donanım video çözme (VA-API: Intel iHD/i965, AMD radeonsi). Firefox'un kendi kara listesi geçerli kalır
// (desteklenmeyen kartta, ör. nouveau/sanal makine, yazılımla çözer).
pref("media.ffmpeg.vaapi.enabled", true);
pref("media.hardware-video-decoding.enabled", true);
pref("browser.startup.homepage_override.mstone", "ignore");
pref("startup.homepage_welcome_url", "");
pref("startup.homepage_welcome_url.additional", "");
pref("font.name.sans-serif.x-western", "Inter");
EOF
cat > "$FFD/browser/defaults/profile/chrome/userChrome.css" <<'EOF'
/* AngoraOS: trafik ışıkları solda, sekme çubuğu macOS gibi */
.titlebar-buttonbox-container { order: -1 !important; margin-inline: 10px 6px !important; }
.titlebar-buttonbox { gap: 8px !important; }
.titlebar-button { appearance: none !important; padding: 0 !important; background: none !important; }
.titlebar-button > .toolbarbutton-icon {
  appearance: none !important; list-style-image: none !important;
  width: 12px !important; height: 12px !important; min-width: 12px !important; padding: 0 !important;
  border-radius: 50% !important; box-shadow: inset 0 0 0 0.5px rgba(0,0,0,.2) !important;
}
.titlebar-close > .toolbarbutton-icon { background: #FF5F57 !important; }
.titlebar-min > .toolbarbutton-icon { background: #FEBC2E !important; }
.titlebar-max > .toolbarbutton-icon, .titlebar-restore > .toolbarbutton-icon { background: #28C840 !important; }
:root:-moz-window-inactive .titlebar-button > .toolbarbutton-icon { background: rgba(128,128,128,.45) !important; }
.titlebar-spacer[type="pre-tabs"] { display: none !important; }
.tab-background { border-radius: 8px !important; }
EOF

# Firefox yeni profillere defaults/profile/chrome'u kopyalamıyor: stil autoconfig ile
# her profile ve her pencereye sistemden yüklenir (kullanıcı ayarı gerekmez).
mkdir -p "$R/usr/share/angora/firefox"
{ echo '@-moz-document url("chrome://browser/content/browser.xhtml") {'; cat "$FFD/browser/defaults/profile/chrome/userChrome.css"; echo '}'; } > "$R/usr/share/angora/firefox/angora-chrome.css"
cat > "$FFD/defaults/pref/autoconfig.js" <<'EOF'
pref("general.config.filename", "angora.cfg");
pref("general.config.obscure_value", 0);
pref("general.config.sandbox_enabled", false);
EOF
cat > "$FFD/angora.cfg" <<'EOF'
// AngoraOS Firefox yapılandırması (ilk satır yorum olmak zorunda)
try {
  const sss = Cc["@mozilla.org/content/style-sheet-service;1"].getService(Ci.nsIStyleSheetService);
  const uri = Services.io.newURI("file:///usr/share/angora/firefox/angora-chrome.css");
  if (!sss.sheetRegistered(uri, sss.USER_SHEET)) sss.loadAndRegisterSheet(uri, sss.USER_SHEET);
} catch (e) { Cu.reportError(e); }
defaultPref("browser.tabs.inTitlebar", 1);
defaultPref("browser.uidensity", 1);
EOF

# ── Başka kaynaklı uygulamalar AngoraOS penceresiyle (GTK 3/4, libadwaita, Qt, Flatpak; uyum-kur.sh) ──
bash "$D/uyum-kur.sh" "$D" "$R" || echo "UYARI: uyum-kur.sh tamamlanamadı"

# ── Açılış ekranı (Plymouth): tema + dil kancası (repo'da distro/ varsa) ──
if [ -d "$D/../distro/plymouth/angora" ]; then
  mkdir -p "$R/usr/share/plymouth/themes/angora" "$R/etc/initramfs-tools/hooks"
  cp "$D"/../distro/plymouth/angora/* "$R/usr/share/plymouth/themes/angora/"
  install -m755 "$D/../distro/plymouth/zz-angora-plymouth" "$R/etc/initramfs-tools/hooks/zz-angora-plymouth"
fi
# Üretici logosu (Acer, Lenovo…) açılışın ortasında yeniden görünmesin (Acer Nitro, 2026-11-13): çekirdek ekranı
# devralmayı ertelediği için (FRAMEBUFFER_CONSOLE_DEFERRED_TAKEOVER) logo arka planda kalıyor, Plymouth ↔ giriş
# ekranı ↔ masaüstü geçişlerinde ve ekran sürücüsü değişirken bir an görünüyordu.
#  - fbcon=nodefer: çekirdek ekranı hemen devralır (siyah), logo silinir
#  - FRAMEBUFFER=y: dahili ekran kartının sürücüsü initramfs'e girer; Plymouth baştan gerçek sürücüde çizer
mkdir -p "$R/etc/initramfs-tools/conf.d" "$R/etc/default/grub.d"
EKRAN_DEGISTI=0
if [ "$(cat "$R/etc/initramfs-tools/conf.d/angora-splash" 2>/dev/null)" != "FRAMEBUFFER=y" ]; then
  echo "FRAMEBUFFER=y" > "$R/etc/initramfs-tools/conf.d/angora-splash"; EKRAN_DEGISTI=1
fi
FBCON='GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT fbcon=nodefer"'
if [ "$(cat "$R/etc/default/grub.d/angora-ekran.cfg" 2>/dev/null)" != "$FBCON" ]; then
  echo "$FBCON" > "$R/etc/default/grub.d/angora-ekran.cfg"; EKRAN_DEGISTI=1
fi
# Kurulu sistemde (güncelleme) hemen uygulanır; ISO derlemesinde initramfs/grub zaten sonra üretilir
if [ "$R" = "/" ] && [ "$EKRAN_DEGISTI" = 1 ] && [ ! -d /run/live/medium ]; then
  update-initramfs -u -k all >/dev/null 2>&1 || echo "UYARI: update-initramfs çalışmadı"
  command -v update-grub >/dev/null && { update-grub >/dev/null 2>&1 || echo "UYARI: update-grub çalışmadı"; }
fi

# ── Yerel ayarlar: Ayarlar ve Kurulum Yardımcısı'nda seçilebilen diller hazır olsun ──
if [ -f "$R/etc/locale.gen" ]; then
  for l in tr_TR en_US en_GB de_DE fr_FR es_ES it_IT nl_NL pl_PL ru_RU az_AZ ar_SA; do
    grep -q "^$l.UTF-8 UTF-8" "$R/etc/locale.gen" || { sed -i "s/^# *$l.UTF-8 UTF-8/$l.UTF-8 UTF-8/" "$R/etc/locale.gen"; grep -q "^$l.UTF-8 UTF-8" "$R/etc/locale.gen" || echo "$l.UTF-8 UTF-8" >> "$R/etc/locale.gen"; }
  done
  chroot "$R" locale-gen >/dev/null 2>&1 || echo "UYARI: locale-gen çalışmadı"
fi

# ── Emoji: veri + renkli emoji yazı tipi her yazı tipinin yedeği ──────
cp "$D/veri/emoji.json" "$R/usr/share/angora/emoji.json"
mkdir -p "$R/etc/fonts/conf.d"
cat > "$R/etc/fonts/conf.d/60-angora-emoji.conf" <<'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<!-- AngoraOS: emojiler her uygulamada renkli (Noto Color Emoji) görünsün -->
<fontconfig>
  <alias binding="weak"><family>sans-serif</family><prefer><family>Inter</family><family>Noto Sans</family><family>Noto Color Emoji</family></prefer></alias>
  <alias binding="weak"><family>serif</family><prefer><family>Noto Serif</family><family>Noto Color Emoji</family></prefer></alias>
  <alias binding="weak"><family>monospace</family><prefer><family>JetBrains Mono</family><family>Noto Sans Mono</family><family>Noto Color Emoji</family></prefer></alias>
  <alias binding="strong"><family>emoji</family><prefer><family>Noto Color Emoji</family></prefer></alias>
  <alias binding="strong"><family>Apple Color Emoji</family><prefer><family>Noto Color Emoji</family></prefer></alias>
  <alias binding="strong"><family>Segoe UI Emoji</family><prefer><family>Noto Color Emoji</family></prefer></alias>
</fontconfig>
EOF

# ── Terminal sistem bilgisi: fastfetch / neofetch / screenfetch → Angora tavşanı ─────
mkdir -p "$R/usr/share/angora/ascii" "$R/etc/xdg/fastfetch" "$R/usr/local/bin"
cp "$D/branding/ascii/angora.txt" "$D/branding/ascii/angora-screenfetch.sh" "$R/usr/share/angora/ascii/"
cat > "$R/etc/xdg/fastfetch/config.jsonc" <<'EOF'
// AngoraOS fastfetch görünümü (kullanıcı ~/.config/fastfetch/config.jsonc ile değiştirebilir)
{
  "logo": {
    "type": "file",
    "source": "/usr/share/angora/ascii/angora.txt",
    "color": { "1": "white", "2": "blue" },
    "padding": { "top": 1, "left": 1, "right": 3 }
  },
  "display": {
    "separator": "  ",
    "color": { "keys": "blue", "title": "white" },
    "key": { "width": 18 }
  },
  "modules": [
    "title",
    "separator",
    { "type": "os", "key": "İşletim sistemi", "format": "{name} {version} ({arch})" },
    { "type": "kernel", "key": "Çekirdek" },
    { "type": "host", "key": "Bilgisayar" },
    { "type": "uptime", "key": "Açık kalma" },
    { "type": "packages", "key": "Paketler" },
    { "type": "command", "key": "Masaüstü", "text": "if [ \"$XDG_SESSION_DESKTOP\" = angora ]; then echo \"Angora Kabuk (KWin, ${XDG_SESSION_TYPE:-?})\"; else echo \"${XDG_CURRENT_DESKTOP:-—}\"; fi" },
    { "type": "shell", "key": "Kabuk" },
    { "type": "terminal", "key": "Uçbirim" },
    { "type": "display", "key": "Ekran" },
    { "type": "cpu", "key": "İşlemci" },
    { "type": "gpu", "key": "Ekran kartı" },
    { "type": "memory", "key": "Bellek" },
    { "type": "disk", "key": "Disk", "folders": "/" },
    { "type": "battery", "key": "Pil" },
    { "type": "localip", "key": "Yerel IP" },
    { "type": "locale", "key": "Dil" },
    "break",
    "colors"
  ]
}
EOF
# neofetch artık geliştirilmiyor; aynı komutla Angora görünümlü fastfetch açılır
cat > "$R/usr/bin/neofetch" <<'EOF'
#!/bin/sh
# AngoraOS: neofetch → fastfetch (Angora logosu ve Türkçe alanlar)
exec fastfetch "$@"
EOF
cat > "$R/usr/local/bin/screenfetch" <<'EOF'
#!/bin/bash
# AngoraOS: screenfetch Angora tavşanı ve dağıtım adıyla
# Paket/disk algılaması için Debian tabanı kullanılır, ad Angora olarak yazılır. screenfetch kabuğu üst süreçten
# okur (bu betik olurdu) ve Wayland'da ekranı/pencere yöneticisini bulamaz: bu satırlar gerçek bilgiyle yazılır.
. /etc/os-release
KABUK=$(ps -o comm= -p "$PPID" 2>/dev/null); KABUK=${KABUK:-$(basename "${SHELL:-bash}")}
COZ=$(for m in /sys/class/drm/card*-*/modes; do d=${m%/modes}; [ "$(cat "$d/status" 2>/dev/null)" = connected ] && head -n1 "$m"; done 2>/dev/null | paste -sd, - | sed 's/,/, /g')
WM="KWin"; [ "$XDG_SESSION_DESKTOP" = angora ] && WM="Angora Kabuk (KWin, ${XDG_SESSION_TYPE:-wayland})"
/usr/bin/screenfetch -a /usr/share/angora/ascii/angora-screenfetch.sh -D Debian "$@" |
  sed -E "s#Debian( [0-9.]+)?( [a-z]+)?#${NAME:-Angora GNU/Linux} ${VERSION:-$VERSION_ID}#" |
  sed -E "s#(Shell:[^ ]* )[^ ]+#\1${KABUK}#; s#(WM:[^ ]* )Not Found#\1${WM}#; s#(Resolution:[^ ]* )No X Server#\1${COZ:-—}#"
EOF
chmod 755 "$R/usr/bin/neofetch" "$R/usr/local/bin/screenfetch"
# Duvar kâğıtları ev klasöründe de görünsün
mkdir -p "$R/etc/skel/Resimler"
ln -sfn /usr/share/backgrounds/angora "$R/etc/skel/Resimler/Duvar Kağıtları"

# ── Kullanıcı dizinleri, şablonlar, uinput (dikte yapıştırma) ────
mkdir -p "$R/etc/xdg"
cat > "$R/etc/xdg/user-dirs.defaults" <<'EOF'
DESKTOP=Masaüstü
DOWNLOAD=İndirilenler
TEMPLATES=Şablonlar
PUBLICSHARE=Genel
DOCUMENTS=Belgeler
MUSIC=Müzik
PICTURES=Resimler
VIDEOS=Videolar
EOF
mkdir -p "$R/etc/skel/Şablonlar"
: > "$R/etc/skel/Şablonlar/Boş Belge.txt"
printf '# Başlık\n\n' > "$R/etc/skel/Şablonlar/Markdown Belgesi.md"
printf '#!/bin/sh\n\n' > "$R/etc/skel/Şablonlar/Kabuk Betiği.sh"
echo 'KERNEL=="uinput", TAG+="uaccess", OPTIONS+="static_node=uinput"' > "$R/etc/udev/rules.d/70-angora-uinput.rules"
echo uinput > "$R/etc/modules-load.d/angora.conf"

# ── Kilit ekranı (PAM) ve yönetici işlemleri (polkit) ───────────
# pam_gnome_keyring: ekran kilidi ya da Anahtar Zinciri şifreyle açılınca giriş anahtarlığı da açılır (otomatik girişte
# anahtarlık kilitli başlar; yoksa hesap şifresiyle kurulur). "-" modül yoksa sessizce atlanır.
printf '#%%PAM-1.0\n@include common-auth\n-auth optional pam_gnome_keyring.so\n@include common-account\n' > "$R/etc/pam.d/angora-kilit"
# Parmak izi (fprintd + libpam-fprintd). common-auth'a GİRMEZ: PAM konuşması sıralıdır, parola alanı parmak beklerken
# kilitlenirdi. Kilit ekranı angora-parmak ile, giriş ekranı (SDDM) angora-giris-parmak hizmetiyle parmağı parolayla
# aynı anda bekler. Parmak iziyle açılan oturumda anahtarlık kilitli kalır, gerekince şifre bir kez sorulur. Parmak izi yalnız yönetici onayında (sudo, sudo -i, polkit) PAM'den
# sorulur ve yalnız Ayarlar → Parmak İzi ve Şifre'de "Yönetici onayı"nı açan kullanıcıya (liste:
# /etc/angora/parmak-izi-yonetici). Parmak izi tanınmaz, zaman aşımına uğrar, okuyucu/modül yoksa ya da liste
# okunamazsa common-auth (şifre) çalışır: parmak izi hiçbir koşulda girişi engellemez.
mkdir -p "$R/etc/angora"
cat > "$R/etc/pam.d/angora-parmak-izi" <<'PAM'
# AngoraOS: parmak iziyle yönetici onayı (sudo, sudo -i, polkit-1 bunu common-auth'tan önce içerir). kur.sh yazar.
# Listede olmayan kullanıcıya parmak izi sorulmaz (2 satır atlanır). Tanınırsa doğrulama biter; aksi hâlde şifre.
auth	[success=ignore default=2]	pam_listfile.so item=user sense=allow file=/etc/angora/parmak-izi-yonetici onerr=fail
auth	optional	pam_echo.so Parmak izi okuyucuya dokunun ya da 10 saniye bekleyip şifrenizi girin.
auth	[success=done default=ignore]	pam_fprintd.so max-tries=3 timeout=10
PAM
[ -f "$R/etc/pam.d/polkit-1" ] || { [ -f "$R/usr/lib/pam.d/polkit-1" ] && cp "$R/usr/lib/pam.d/polkit-1" "$R/etc/pam.d/polkit-1"; } || true
for f in sudo sudo-i polkit-1; do
  P="$R/etc/pam.d/$f"
  if [ -f "$P" ] && ! grep -q '^@include angora-parmak-izi' "$P"; then
    sed -i '0,/^@include common-auth/s//@include angora-parmak-izi\n@include common-auth/' "$P"
  fi
done
# Giriş ekranı: hizmeti SDDM'nin giriş ekranı oturumu başlatır; tanınan parmağın tek kullanımlık onayını sddm yığını tüketir
cat > "$R/usr/lib/systemd/system/angora-giris-parmak.service" <<'EOF'
[Unit]
Description=AngoraOS giriş ekranında parmak izi

[Service]
ExecStart=/usr/lib/angora/angora-giris-parmak izle
RuntimeDirectory=angora-giris
NoNewPrivileges=yes
ProtectSystem=strict
PrivateTmp=yes
PrivateNetwork=yes
EOF
mkdir -p "$R/etc/sddm.conf.d"
printf '[General]\n# Tema parmak izi durumunu /run/angora-giris/durum.json dosyasindan okur\nGreeterEnvironment=QML_XHR_ALLOW_FILE_READ=1\n' > "$R/etc/sddm.conf.d/20-angora-parmak.conf"
P="$R/etc/pam.d/sddm"
if [ -f "$P" ] && ! grep -q angora-giris-parmak "$P"; then
  sed -i '0,/^@include common-auth/s//auth    [success=done default=ignore] pam_exec.so quiet \/usr\/lib\/angora\/angora-giris-parmak onay\n@include common-auth/' "$P"
fi
P="$R/etc/pam.d/sddm-greeter"
if [ -f "$P" ] && ! grep -q angora-giris-parmak "$P"; then
  printf '\n# AngoraOS: parmak izi giriş ekranı açılınca beklenmeye başlar\nsession optional        pam_exec.so quiet type=open_session /usr/bin/systemctl start --no-block angora-giris-parmak.service\n' >> "$P"
fi
# libpam-fprintd'nin pam-auth-update profili kapalı kalsın (açılırsa giriş ve kilit ekranı parmak izi bekleyip takılır)
if command -v chroot >/dev/null && [ -x "$R/usr/sbin/pam-auth-update" ] && grep -q pam_fprintd "$R/etc/pam.d/common-auth" 2>/dev/null; then
  chroot "$R" pam-auth-update --package --remove fprintd || true
fi
mkdir -p "$R/usr/share/polkit-1/actions"
cat > "$R/usr/share/polkit-1/actions/org.angoraos.yonetici.policy" <<'POL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>AngoraOS</vendor>
  <vendor_url>https://angora.org.tr</vendor_url>
  <action id="org.angoraos.yonetici">
    <description>Run AngoraOS system tasks</description>
    <description xml:lang="tr">AngoraOS sistem işlemleri</description>
    <message>Authentication is required to change system settings</message>
    <message xml:lang="tr">Sistem ayarlarını değiştirmek için parolanızı girin</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-yonetici</annotate>
  </action>
  <action id="org.angoraos.kurulum">
    <description>Install AngoraOS</description>
    <description xml:lang="tr">AngoraOS'u kur</description>
    <message xml:lang="tr">AngoraOS'u kurmak için parolanızı girin</message>
    <message>Authentication is required to install AngoraOS</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-kur</annotate>
  </action>
</policyconfig>
POL

# ── Okul ve Eğitim (bin/angora-okul): MEB sertifikası, Sınıf kipi ──
# Sertifika dosyası SHA-256 ile sabitlenmiştir (angora/okul.py); yardımcı değişmiş dosyayı kurmaz. Varsayılan kapalı.
mkdir -p "$R/usr/share/angora/okul"
install -m644 "$D/okul/meb-fatihca.crt" "$R/usr/share/angora/okul/meb-fatihca.crt"
cat > "$R/usr/share/polkit-1/actions/org.angoraos.okul.policy" <<'POL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>AngoraOS</vendor>
  <vendor_url>https://angora.org.tr</vendor_url>
  <action id="org.angoraos.okul">
    <description>Change school settings (MEB certificate, classroom mode)</description>
    <description xml:lang="tr">Okul ayarlarını değiştir (MEB sertifikası, Sınıf kipi)</description>
    <message>Authentication is required to change school settings</message>
    <message xml:lang="tr">Okul ayarlarını değiştirmek için yönetici parolasını girin</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-okul</annotate>
  </action>
</policyconfig>
POL

# ── Performans (bin/angora-performans): güç modu, fan, şarj sınırı, oyun hızlandırıcı ──
# Bilgisayarın başındaki kullanıcı parola girmeden değiştirir (macOS'ta Pil ayarları gibi); uzak/etkin olmayan
# oturumda yönetici parolası. Seçimler /var/lib/angora/performans.json'da; açılışta ve adaptör takılıp çıkarılınca
# angora-performans.service kayıtlı seçimleri ve otomatik kuralı (oyun bilgisayarında prizde Performans) uygular.
cat > "$R/usr/share/polkit-1/actions/org.angoraos.performans.policy" <<'POL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>AngoraOS</vendor>
  <vendor_url>https://angora.org.tr</vendor_url>
  <action id="org.angoraos.performans">
    <description>Change power mode, fans and battery charge limit</description>
    <description xml:lang="tr">Güç modunu, fanları ve şarj sınırını değiştir</description>
    <message>Authentication is required to change performance settings</message>
    <message xml:lang="tr">Performans ayarlarını değiştirmek için parolanızı girin</message>
    <defaults><allow_any>auth_admin</allow_any><allow_inactive>auth_admin</allow_inactive><allow_active>yes</allow_active></defaults>
    <annotate key="org.freedesktop.policykit.exec.path">/usr/lib/angora/angora-performans</annotate>
  </action>
</policyconfig>
POL
mkdir -p "$R/var/lib/angora" "$R/etc/systemd/system/multi-user.target.wants" "$R/etc/udev/rules.d" "$R/etc/udev/hwdb.d" "$R/etc/default"
cat > "$R/etc/systemd/system/angora-performans.service" <<'EOF'
[Unit]
Description=AngoraOS Performans: kayıtlı güç modu, fan, şarj sınırı ve oyun hızlandırıcı
After=power-profiles-daemon.service systemd-udev-settle.service
Wants=power-profiles-daemon.service

[Service]
Type=oneshot
# Adaptör tak/çıkar olayı art arda gelebilir: güç kaynağı durulsun
ExecStartPre=/bin/sleep 1
ExecStart=/usr/lib/angora/angora-performans oto

[Install]
# graphical.target: power-profiles-daemon multi-user.target'tan SONRA başlıyor; multi-user'a bağlıyken
# (Before=multi-user + After=ppd) açılışta döngü oluşuyor, systemd ikisinden birini atıyordu
WantedBy=graphical.target
EOF
rm -f "$R/etc/systemd/system/multi-user.target.wants/angora-performans.service"
mkdir -p "$R/etc/systemd/system/graphical.target.wants"
ln -sf ../angora-performans.service "$R/etc/systemd/system/graphical.target.wants/angora-performans.service"
cat > "$R/etc/udev/rules.d/90-angora-performans.rules" <<'EOF'
# AngoraOS Performans: adaptör takılınca/çıkarılınca otomatik güç kuralı yeniden uygulanır (elle seçim varsa o kalır)
SUBSYSTEM=="power_supply", ACTION=="change", ATTR{type}=="Mains|USB", RUN+="/usr/bin/systemctl --no-block start angora-performans.service"
EOF
# Oyun hızlandırıcı: sched_ext zamanlayıcısı (scx_lavd, scx_bpfland… ayrı pakette). Varsayılan kapalı; açılışta
# ve adaptör olayında angora-performans başlatır/durdurur. Çekirdek sched_ext desteklemiyorsa birim hiç çalışmaz.
cat > "$R/etc/systemd/system/angora-scx.service" <<'EOF'
[Unit]
Description=AngoraOS oyun hızlandırıcı (sched_ext zamanlayıcısı)
ConditionPathExists=/sys/kernel/sched_ext
After=local-fs.target
StartLimitIntervalSec=60
StartLimitBurst=3

[Service]
Type=simple
EnvironmentFile=-/etc/default/angora-scx
# ZAMANLAYICI yalnız angora-performans'ın tanıdığı adlardan biri olabilir (lavd, bpfland); yoksa lavd. $$: değişkeni systemd değil kabuk açar
ExecStart=/bin/sh -c 'case "$$ZAMANLAYICI" in lavd|bpfland) ;; *) ZAMANLAYICI=lavd ;; esac; exec "/usr/bin/scx_$$ZAMANLAYICI" $$SECENEKLER'
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF
[ -f "$R/etc/default/angora-scx" ] || cat > "$R/etc/default/angora-scx" <<'EOF'
# AngoraOS oyun hızlandırıcı (angora-scx.service). Performans uygulaması ZAMANLAYICI'yı yazar.
# SECENEKLER: zamanlayıcıya verilecek ek seçenekler (ör. scx_lavd için --performance)
SECENEKLER=
ZAMANLAYICI=lavd
EOF
# Performans tuşu: systemd'nin klavye veritabanında eşlenmemiş modeller (kaynak ve tuş kodları:
# angora/performans_donanim.py → tus_bizim_mi). Dosya adı 60-keyboard.hwdb'den sonra sıralanır: aynı tuşta bu geçerli.
cat > "$R/etc/udev/hwdb.d/70-angora-performans.hwdb" <<'EOF'
# AngoraOS: üreticinin performans tuşu → Performans uygulaması (KWin kısayolu "Launch (1)" / "Launch (3)")

# Acer Nitro / Predator: NitroSense / PredatorSense düğmesi klavyede f5 tarama kodu gönderir. systemd yalnız
# AN515-47, ANV15-51 ve PHN16-71'de eşler (hepsinde f5 → prog1); diğer Nitro/Predator modellerinde de aynı kod.
evdev:atkbd:dmi:bvn*:bvr*:bd*:svnAcer*:pnNitro*:pvr*
evdev:atkbd:dmi:bvn*:bvr*:bd*:svnAcer*:pnPredator*:pvr*
 KEYBOARD_KEY_f5=prog1

# Alienware: Fn+F1 performans tuşu (68). systemd KEY_PERFORMANCE'a eşler; o kodun klavye düzeninde (xkb) karşılığı
# olmadığı için masaüstü kısayolu tanımlanamıyor. prog3 olarak gelir, bırakma olayı kendiliğinden üretilir (!).
evdev:atkbd:dmi:bvn*:bvr*:bd*:svnAlienware*:pn*:*
 KEYBOARD_KEY_68=!prog3
EOF
if command -v chroot >/dev/null && [ -x "$R/usr/bin/systemd-hwdb" ]; then chroot "$R" systemd-hwdb update 2>/dev/null || echo "UYARI: systemd-hwdb update çalışmadı"; fi
if [ "$R" = / ] && command -v udevadm >/dev/null; then
  udevadm control --reload 2>/dev/null || true
  udevadm trigger --subsystem-match=input --action=change 2>/dev/null || true
  systemctl daemon-reload 2>/dev/null || true
fi

# ── Giriş ekranı teması (SDDM, Qt6) ──────────────────────────────
mkdir -p "$R/usr/share/sddm/themes"
# Türkiye fotoğraf duvar kâğıtları (fotograflar.py çıktısı; büyük olduğu için depoda değil)
for FD in "${ANGORA_FOTO:-}" /root/iso/wp/foto /mnt/e/AngoraOS/wallpapers/foto; do
  if [ -n "$FD" ] && [ -f "$FD/kunye.json" ]; then
    rm -rf "$R/usr/share/backgrounds/angora/foto"; mkdir -p "$R/usr/share/backgrounds/angora"
    cp -r "$FD" "$R/usr/share/backgrounds/angora/foto"; break
  fi
done
[ -f "$R/usr/share/backgrounds/angora/foto/kunye.json" ] || echo "UYARI: fotoğraf duvar kâğıtları bulunamadı (ANGORA_FOTO)"
rm -rf "$R/usr/share/sddm/themes/angora"
# Kullanıcıların giriş ekranında görünecek duvar kâğıdı/hesap resmi (her kullanıcı kendi alt klasörüne yazar)
mkdir -p "$R/var/lib/angora/giris" && chmod 1777 "$R/var/lib/angora/giris"
cp -r "$D/sddm/angora" "$R/usr/share/sddm/themes/angora"
# İşletim sistemi ayarları (paket kaynakları, güç, zram, ağ, güncelleme, güvenlik duvarı, GRUB teması…)
if [ -f "$D/../distro/sistem/kur-sistem.sh" ]; then bash "$D/../distro/sistem/kur-sistem.sh" "$R" || echo "UYARI: sistem ayarları tam uygulanamadı"; fi
# NVIDIA modüllerinin Güvenli Önyükleme imzası (angora-sistem paketiyle gelir; ISO'da modüller dene.sh'ta imzalanır)
if [ -d "$D/../distro/nvidia-imza" ]; then
  rm -rf "$R/usr/share/angora/nvidia-imza"; cp -r "$D/../distro/nvidia-imza" "$R/usr/share/angora/nvidia-imza"
  python3 "$R/usr/lib/angora/angora-donanim" nvidia-imza --kok "${R%/}/" || echo "UYARI: NVIDIA modülleri imzalanamadı"
fi
# Gizlilik: Analiz ve İyileştirmeler + Konum Servisleri (ikisi de varsayılan kapalı)
bash "$D/gizlilik/kur.sh" "$R" || echo "UYARI: gizlilik altyapısı tam kurulamadı"
# Mikrofon: ALSA UCM tanımındaki sabit giriş adı (bin/angora-ses-duzelt; paket güncellenince tetikleyici yeniden uygular)
sh "$D/bin/angora-ses-duzelt" "${R%/}" || echo "UYARI: mikrofon tanımı düzeltilemedi"
# FluidSynth'in MIDI hizmeti (Lutris bağımlılığı olarak gelir) her oturumda kendiliğinden başlıyor, çalan bir şey yokken
# hoparlörü sürekli açık tutuyordu: PipeWire "snd_pcm_avail after recover" hataları, boşa pil ve bellek. Kendiliğinden
# başlamaz; isteyen "systemctl --user enable --now fluidsynth" der (kullanıcının kendi seçimi burada değişmez).
rm -f "$R/etc/systemd/user/default.target.wants/fluidsynth.service"
# Kalıpta /usr/share/doc dışlanır (mmdebstrap); Angora'nın dağıttığı model ve seslerin lisans metinleri yine de kurulsun
mkdir -p "$R/etc/dpkg/dpkg.cfg.d"
printf 'path-include=/usr/share/doc/angora/*\n' > "$R/etc/dpkg/dpkg.cfg.d/zz-angora"
# Kuzgun Asistan (Süper+K; isteğe bağlı açılan kullanıcı hizmeti, model ISO'ya girmez): desktop/asistan/README.md
bash "$D/asistan/kur.sh" "$R" || echo "UYARI: Kuzgun Asistan kurulamadı"
echo "Angora masaüstü kuruldu: $R"
