#!/usr/bin/env bash
# Angora Kabuk'u ve Angora uygulamalarını mobil kök dosya sistemine kurar (masaüstündeki desktop/kur.sh'ın
# yalnız mimariden bağımsız, KWin'e bağlı olmayan kısmı). Masaüstü kur.sh'ı burada ÇALIŞTIRILMAZ: GRUB, SDDM,
# KWin eklentisi derleme ve x86_64 yolları içerir.
#
# Kullanım: kabuk-kur.sh <desktop_dizini> <kök_dizin>
#
# Uzun vadede (docs/mobil.md, "Paket paylaşımı"): angora-masaustu paketi "angora-kabuk-ortak" (Architecture: all,
# Python + QML + simgeler) ve "angora-masaustu-kwin" (amd64, KWin eklentileri) olarak bölünür; mobil görüntü o
# zaman bu betik yerine apt ile ortak paketi kurar.
set -euo pipefail
D="${1:?desktop dizini}"; R="${2:?kök dizin}"
PY="$R/usr/lib/python3/dist-packages/angora"
log() { echo "kabuk-kur: $*" >&2; }

# ── Kod ve QML (kur.sh "Kod ve QML" bölümüyle aynı yerler) ───────
rm -rf "$PY" "$R/usr/share/angora/kabuk" "$R/usr/share/angora/qml" "$R/usr/share/angora/uygulamalar"
mkdir -p "$PY" "$R/usr/share/angora/qml" "$R/usr/share/angora/uygulamalar" "$R/usr/lib/angora"
cp "$D"/angora/*.py "$PY/"
cp -r "$D"/qml/* "$R/usr/share/angora/qml/"
cp -r "$D/kabuk" "$R/usr/share/angora/kabuk"
for u in "$D"/uygulamalar/*/; do [ -d "$u" ] && cp -r "$u" "$R/usr/share/angora/uygulamalar/"; done
find "$D/bin" -maxdepth 1 -type f -exec install -m755 -t "$R/usr/lib/angora/" {} +
find "$R/usr/share/angora" "$PY" -name __pycache__ -prune -exec rm -rf {} +
# Bildirim sunucusu (org.freedesktop.Notifications → kabuk): ilk bildirimde D-Bus kendisi başlatır. Bu dosya olmadan
# mobilde hiçbir uygulamanın bildirimi kabuğa ulaşmıyordu (masaüstü kur.sh'taki kayıtla aynı).
mkdir -p "$R/usr/share/dbus-1/services"
printf '[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/usr/lib/angora/angora-bildirim\n' \
  > "$R/usr/share/dbus-1/services/org.angoraos.Bildirim.service"

# ── Başlatıcılar: angora-<uygulama> → python3 -m angora.calistir <uygulama> ──
for a in kabuk ayarlar dosyalar magaza kilit emoji memoji gorev yedek ekran muzik ev uzak kisiler mesajlar anahtar takvim \
         hatirlatici notlar metin saat hesap kamera fotograflar; do
  printf '#!/bin/sh\nexec /usr/bin/python3 -m angora.calistir %s "$@"\n' "$a" > "$R/usr/bin/angora-$a"
  chmod 755 "$R/usr/bin/angora-$a"
done

# ── Başka kaynaklı uygulamalar AngoraOS penceresiyle (GTK 3/4, libadwaita, Qt, Flatpak, ayar portalı) ──
# Qt Wayland çerçevesi (phoc çerçeve çizmez) önceden çapraz derlenmiş halde gelir (desktop/qt-dekor/capraz-derle.sh)
bash "$D/uyum-kur.sh" "$D" "$R" "$D/qt-dekor/arm64/libangora.so" || log "UYARI: uyum-kur.sh tamamlanamadı"

# ── Simgeler, sesler, emoji verisi ───────────────────────────────
mkdir -p "$R/usr/share/icons/hicolor/scalable/apps"
cp "$D"/simgeler/scalable/apps/*.svg "$R/usr/share/icons/hicolor/scalable/apps/"
cp "$D/branding/angora-simge.svg" "$R/usr/share/angora/angora-simge.svg"
# Varsayılan hesap resmi: Droidian iskeletindeki ~/.face Debian logosuydu (kilit ekranı, Ayarlar). Angora avatarı
# iskelete konur; mevcut kullanıcılarda yalnız Debian'ın resmi değiştirilir (kullanıcının seçtiği resme dokunulmaz).
cp "$D/branding/angora-avatar.png" "$R/usr/share/angora/angora-avatar.png"
DEB_YUZ=""; [ -f "$R/etc/skel/.face" ] && DEB_YUZ="$(md5sum < "$R/etc/skel/.face")"
install -m644 "$D/branding/angora-avatar.png" "$R/etc/skel/.face"
for h in "$R"/home/*; do
  [ -d "$h" ] || continue
  if [ ! -e "$h/.face" ] || { [ -n "$DEB_YUZ" ] && [ "$(md5sum < "$h/.face")" = "$DEB_YUZ" ]; }; then
    install -m644 "$D/branding/angora-avatar.png" "$h/.face"
    chown --reference="$h" "$h/.face" 2>/dev/null || true
  fi
done
cp "$D/branding/angora-simge.svg" "$R/usr/share/icons/hicolor/scalable/apps/angora.svg"
for d in widget uzak ev servis aygit genel koyu kurtarma muzik; do
  [ -d "$D/simgeler/$d" ] || continue
  hedef="$R/usr/share/angora/$d"; [ "$d" = widget ] && hedef="$R/usr/share/angora/simgeler/widget"
  mkdir -p "$hedef" && cp -r "$D/simgeler/$d/." "$hedef/"
done
mkdir -p "$R/usr/share/sounds/angora/stereo"
cp "$D"/sesler/*.oga "$R/usr/share/sounds/angora/stereo/" 2>/dev/null || true
[ -f "$D/veri/emoji.json" ] && cp "$D/veri/emoji.json" "$R/usr/share/angora/emoji.json"
# Memoji 3B (masaüstü kur.sh ile aynı yerler): ağlar + dokular; QML ../../memoji3b/ yolundan okur. Canlı Taklit'in
# yüz izleme modelleri (MediaPipe → ONNX); tablette onnxruntime yerine OpenCV dnn ile çalışır (yuz_izleyici.py).
rm -rf "$R/usr/share/angora/memoji3b"; mkdir -p "$R/usr/share/angora/memoji3b/doku" "$R/usr/share/angora/yuz" "$R/usr/share/doc/angora"
cp "$D/memoji3b/memoji3b.npz" "$D/memoji3b/veri.js" "$R/usr/share/angora/memoji3b/"
cp "$D"/memoji3b/doku/*.png "$R/usr/share/angora/memoji3b/doku/"
# Önceden çizilmiş Memoji resimleri (hazır yüzler, çıkartma şablonları, parça küçük resimleri; memoji3b/hazir_uret.py).
# Tablette 3B çekim yapılamadığı için Memoji Stüdyosu, Emoji ve hesap resmi bunları kullanır.
for d in hazir secenek; do if [ -d "$D/memoji3b/$d" ]; then cp -r "$D/memoji3b/$d" "$R/usr/share/angora/memoji3b/"; fi; done
install -m644 "$D/memoji3b/LISANS-RAIN.txt" "$R/usr/share/doc/angora/LISANS-RAIN.txt"
cp "$D"/yuz/*.onnx "$D/yuz/LISANS" "$R/usr/share/angora/yuz/"

# ── Uygulama kayıtları (.desktop): masaüstü kur.sh'taki "uyg" satırları aynen kullanılır (tek kaynak) ──
mkdir -p "$R/usr/share/applications"
uyg() {  # kimlik ad açıklama simge exec [kategoriler]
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
# Yalnız "uyg …" ve ".desktop dosyasına echo … >>" satırları alınır; masaüstüne özgü kayıtlar (Kurulum, Performans…)
# mobilde gizlenir.
grep -E '^uyg |^echo .*>> "\$R/usr/share/applications/[a-z-]+\.desktop"$' "$D/kur.sh" > "$R/tmp/angora-uyg.sh"
. "$R/tmp/angora-uyg.sh"; rm -f "$R/tmp/angora-uyg.sh"
for gizle in angora-kurulum angora-yardimci angora-performans angora-whatsapp angora-telefon-kurtarma; do
  [ -f "$R/usr/share/applications/$gizle.desktop" ] && echo "NoDisplay=true" >> "$R/usr/share/applications/$gizle.desktop"
done
chroot "$R" gtk-update-icon-cache -qf /usr/share/icons/hicolor 2>/dev/null || true

# ── Mobil kabuğun ihtiyaçları (masaüstünde distro/build/iso.sh yapar) ──
DEPO="$(cd "$D/.." && pwd)"
# Logo, simge yazı tipi (MDI 7.4, Apache 2.0) ve duvar kâğıtları. Simge yazı tipi yoksa kabukta Angora sembolü
# olmayan simgeler (uçak, oynat…) kutu olarak görünür.
cp "$DEPO/branding/logo/angoraos-logo-beyaz.svg" "$R/usr/share/angora/logo-beyaz.svg"
cp "$DEPO/branding/logo/angoraos-logo-siyah.svg" "$R/usr/share/angora/logo-siyah.svg"
mkdir -p "$R/usr/share/angora/fonts" "$R/usr/share/backgrounds/angora"
MDI="${MDI:-}"
if [ -n "$MDI" ] && [ -s "$MDI" ]; then cp "$MDI" "$R/usr/share/angora/fonts/materialdesignicons-webfont.ttf"
elif [ ! -s "$R/usr/share/angora/fonts/materialdesignicons-webfont.ttf" ]; then
  curl -fsSL -o "$R/usr/share/angora/fonts/materialdesignicons-webfont.ttf" \
    https://cdn.jsdelivr.net/npm/@mdi/font@7.4.47/fonts/materialdesignicons-webfont.ttf \
    || log "UYARI: simge yazı tipi indirilemedi (MDI=<dosya> ile verilebilir)"
fi
# Yüz Tanıma modelleri (OpenCV Zoo, Apache 2.0/MIT): YuNet yüz bulma + SFace yüz izi; özetleri doğrulanır.
# OpenCV'nin kendisi pip tekerleğinden (Debian python3-opencv vtk/gdal çekiyor, kök imaja sığmıyor).
YZ="$R/usr/share/angora/modeller/yuz"; mkdir -p "$YZ"
ZOO=https://github.com/opencv/opencv_zoo/raw/main/models
for m in "yunet face_detection_yunet/face_detection_yunet_2023mar.onnx 8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4" \
         "sface face_recognition_sface/face_recognition_sface_2021dec.onnx 0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79"; do
  set -- $m
  if ! echo "$3  $YZ/$1.onnx" | sha256sum -c --status 2>/dev/null; then
    curl -fsSL -o "$YZ/$1.onnx" "$ZOO/$2" && echo "$3  $YZ/$1.onnx" | sha256sum -c --status \
      || { rm -f "$YZ/$1.onnx"; log "UYARI: $1 yüz modeli indirilemedi/doğrulanamadı (Yüz Tanıma gizlenir)"; }
  fi
done
chroot "$R" python3 -c "import cv2" 2>/dev/null \
  || chroot "$R" python3 -m pip install --break-system-packages --no-deps --no-cache-dir "opencv-python-headless==5.0.0.93" \
  || log "UYARI: OpenCV kurulamadı (Yüz Tanıma gizlenir)"
# Duvar kâğıtları: üretilmiş tam boy (branding/wallpapers/generate.py → $WP) varsa 2560x1440, yoksa depodaki 1920x1080
WP="${WP:-/mnt/e/AngoraOS/wallpapers}"
for w in kapadokya bogaz tiftik gece acik; do
  if [ -s "$WP/$w/angoraos-$w-2560x1440.jpg" ]; then cp "$WP/$w/angoraos-$w-2560x1440.jpg" "$R/usr/share/backgrounds/angora/$w.jpg"
  else cp "$DEPO/branding/wallpapers/onizleme/$w.jpg" "$R/usr/share/backgrounds/angora/$w.jpg"; fi
done
# Türkiye fotoğraf duvar kâğıtları (38 fotoğraf + küçük önizlemeler + kunye.json; masaüstü kur.sh ile aynı kaynaklar).
# Ayarlar > Duvar Kâğıdı seçicisi /usr/share/backgrounds/angora/foto/kunye.json'u okur.
for FD in "${ANGORA_FOTO:-}" /root/iso/wp/foto "$WP/foto"; do
  if [ -n "$FD" ] && [ -f "$FD/kunye.json" ]; then
    rm -rf "$R/usr/share/backgrounds/angora/foto"
    cp -r "$FD" "$R/usr/share/backgrounds/angora/foto"; break
  fi
done
[ -f "$R/usr/share/backgrounds/angora/foto/kunye.json" ] || log "UYARI: fotoğraf duvar kâğıtları bulunamadı (ANGORA_FOTO)"
# Buzlu cam (Angora.Bulanik) KWin eklentisidir; phoc'ta yok. Boş modül: "destekleniyor: false" → paneller opak
# zemine döner, günlükte "module org.angoraos.bulanik is not installed" hatası kalmaz. Yalnız mobilde kurulur
# (masaüstünde gerçek eklenti Qt'nin QML dizinindedir; bu yol ondan önce arandığı için onu gölgelerdi).
mkdir -p "$R/usr/share/angora/qml/org/angoraos/bulanik"
printf 'module org.angoraos.bulanik\nBulanik 1.0 Bulanik.qml\n' > "$R/usr/share/angora/qml/org/angoraos/bulanik/qmldir"
cat > "$R/usr/share/angora/qml/org/angoraos/bulanik/Bulanik.qml" <<'QML'
import QtQuick
// Mobil (phoc) yer tutucusu: gerçek arka plan bulanıklığı yok. Kabuk buzlu camı duvar kâğıdından üretir.
QtObject {
    property var pencere: null
    property var bolgeler: []
    property real yaricap: 0
    property bool etkin: false
    readonly property bool destekleniyor: false
}
QML
# Ekran ışığı (Android LED sınıfı): dosya Android'in ueventd'si yüzünden system grubunda kalabilir. Kabuk önce
# doğrudan yazar (angora-arkaisik.service grubu video yapar), olmazsa bu yardımcıyı parolasız sudo ile çağırır.
cat > "$R/usr/lib/angora/angora-parlaklik" <<'SH'
#!/bin/sh
# Kullanım: angora-parlaklik <0..max_brightness>  (yalnız ekran ışığına yazar)
# Yol aygıt profilinden ya da algılamayla (aygit-yol: lcd-backlight LED sınıfı ya da /sys/class/backlight/<panel>)
f=$(/usr/lib/angora/aygit-yol arka-isik 2>/dev/null) || f=/sys/class/leds/lcd-backlight
[ -n "$f" ] || f=/sys/class/leds/lcd-backlight
case "$1" in ''|*[!0-9]*) exit 2;; esac
m=$(cat $f/max_brightness 2>/dev/null || echo 255)
[ "$1" -le "$m" ] || exit 2
echo "$1" > $f/brightness
SH
chmod 755 "$R/usr/lib/angora/angora-parlaklik"
mkdir -p "$R/etc/sudoers.d"
echo '%video ALL=(root) NOPASSWD: /usr/lib/angora/angora-parlaklik' > "$R/etc/sudoers.d/angora-parlaklik"
chmod 440 "$R/etc/sudoers.d/angora-parlaklik"
# Hoş Geldiniz yardımcısı: kendi tam adını parolasız değiştirme (yalnız SUDO_USER, bkz. desktop/bin/angora-tam-ad)
echo '%sudo ALL=(root) NOPASSWD: /usr/lib/angora/angora-tam-ad' > "$R/etc/sudoers.d/angora-tam-ad"
chmod 440 "$R/etc/sudoers.d/angora-tam-ad"
log "Angora Kabuk kuruldu ($(du -sh "$R/usr/share/angora" | cut -f1) paylaşılan veri)"
