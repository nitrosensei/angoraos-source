#!/usr/bin/env bash
# Angora'ya ait parçaları .deb paketlerine dönüştürür (derleme kapsayıcısında yayinla.sh çağırır).
#
#   angora-archive-keyring  depo imza anahtarı + /etc/apt/sources.list.d/angora.sources (yoksa oluşturur; akış: markN)
#   angora-surum            sürüm kimliği (os-release, lsb-release; yükseltmede değişir)
#   angora-memoji           Memoji 3B karakter varlıkları ve yüz izleme modelleri (büyük, seyrek değişir)
#   angora-sistem           işletim sistemi ayarları (distro/sistem), açılış ekranı (Plymouth), logo
#   angora-masaustu         masaüstü kabuğu, uygulamalar, simgeler, sesler + hazır derlenmiş KWin eklentileri
#   angora-nitrodrop        NitroDrop hizmeti (angora-drop): paylaşım + telefon bağlantısı (varsa /root/nitrodrop/angora-drop)
#   angora-oyun             oyun paketi üst paketi: Steam, umu (Proton), Lutris, GameMode, MangoHud, Gamescope, 32 bit
#                           sürücüler (liste desktop/bin/angora-oyun-paketi'de). Masaüstü sürümünde angora'ya bağlı;
#                           Vaşak sürümü ANGORA_OYUN=0 ile derlenir: angora bu pakete bağlanmaz (isteğe bağlı kalır).
#                           umu-launcher Debian'da olmadığından resmi Debian 13 paketleri (SHA-256 doğrulanmış) depoya konur.
#   angora-posta            Posta (e-posta uygulaması): isteğe bağlı, yalnız Mağaza'dan kurulur, üst pakete bağlanmaz
#   angora-isik             Işıklar (MSI Mystic Light): isteğe bağlı, yalnız Mağaza'dan kurulur, üst pakete bağlanmaz
#   angora-grafik           Ekran Kartı (AMD/NVIDIA ayarları): isteğe bağlı, yalnız Mağaza'dan kurulur, üst pakete bağlanmaz
#   angora-torrent          Torrent istemcisi: bağımsız program (/usr/lib/angora-torrent), yalnız Mağaza'dan kurulur, üst pakete bağlanmaz
#   angora                  üst paket: hepsini çeker (ileride eklenen paketler buraya bağımlılık olarak yazılır)
#
# Paketler dosyaları doğrudan sistemdeki yerlerine KOYMAZ: kaynak ağacı /usr/share/angora/kaynak altına gelir ve
# angora-masaustu'nun postinst'i ISO derlemesindeki desktop/kur.sh'ı aynen "kur.sh /" olarak çalıştırır. Böylece
# ISO ile güncelleme tek yoldan geçer, iki yol ayrışmaz. Kaynak ağacındaki her değişiklik (hangi paketten gelirse
# gelsin) dpkg dosya tetikleyicisiyle kur.sh'ı bir kez yeniden çalıştırır.
#
# Kullanım: paketle.sh <sürüm> <çıktı_dizini>       (ör. paketle.sh 0.5.3 /root/iso/paketler/son)
#   İçeriği bir önceki derlemeyle aynı olan paket yeniden üretilmez, eski sürümüyle kalır (63 MB'lık Memoji her
#   güncellemede yeniden indirilmesin). stdout: kullanılan .deb dosyalarının yolları (her satıra bir).
# Sürüm kimliği (angora-surum, depo akışı): ortamdan ANGORA_SURUM (0.8), ANGORA_MARK (8), ANGORA_AKIS (mark8),
#   ANGORA_DEBIAN (trixie). Verilmezse /root/iso/SURUM'dan (sürüm <sürüm>'ün ilk iki parçasıyla aynıysa) okunur.
set -euo pipefail
V="${1:?sürüm gerekli (ör. 0.5.3)}"
OUT="${2:?çıktı dizini gerekli}"
if [ -z "${ANGORA_SURUM:-}" ]; then
  ANGORA_SURUM=$(echo "$V" | cut -d. -f1-2)
  if [ -z "${ANGORA_MARK:-}" ] && [ -f /root/iso/SURUM ] && [ "$(. /root/iso/SURUM; echo "$SURUM")" = "$ANGORA_SURUM" ]; then
    ANGORA_MARK=$(. /root/iso/SURUM; echo "$MARK")
  fi
fi
[ -n "${ANGORA_MARK:-}" ] || { echo "paketle: ANGORA_MARK bilinmiyor ($ANGORA_SURUM)" >&2; exit 2; }
ANGORA_AKIS="${ANGORA_AKIS:-mark$ANGORA_MARK}"
ANGORA_DEBIAN="${ANGORA_DEBIAN:-trixie}"
DEPO="$(cd "$(dirname "$0")/../.." && pwd)"
bash "$(dirname "${BASH_SOURCE[0]}")/../build/acilis-denetim.sh" >&2   # menü kuralı bozuksa derleme durur
PD="$DEPO/distro/paket"
K=usr/share/angora/kaynak
BAKIM="Angora GNU/Linux <merhaba@angora.org.tr>"
ANA_SAYFA="https://angora.org.tr"
IS="$(mktemp -d)"
trap 'rm -rf "$IS"' EXIT
mkdir -p "$OUT"
export LC_ALL=C.UTF-8 SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(date +%s)}"
log() { echo "paketle: $*" >&2; }

declare -A SURUMU   # paket adı → bu derlemede geçerli sürüm (değişmeyen paket eski sürümünde kalır)

# paket AD MİMARİ "Depends" "Kısa açıklama" "Uzun açıklama" ["Recommends"]   (kök: $IS/AD)
paket() {
  local ad="$1" mimari="$2" bag="$3" kisa="$4" uzun="$5" oner="${6:-}" kok="$IS/$1"
  mkdir -p "$kok/DEBIAN" "$kok/usr/share/doc/$ad"
  install -m644 "$DEPO/LICENSE" "$kok/usr/share/doc/$ad/copyright"
  find "$kok" -name __pycache__ -prune -exec rm -rf {} +
  chmod -R u+rwX,go+rX,go-w "$kok"
  # İçerik özeti: dosyalar (ad, kip, içerik) + bağımlılıklar + bakım betikleri; sürüm hariç
  local ozet
  ozet=$( { (cd "$kok" && tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --exclude=./DEBIAN/control -cf - .);
            printf '%s\n%s\n%s\n%s\n%s\n' "$mimari" "$bag" "$kisa" "$uzun" "$oner"; } | sha256sum | cut -d' ' -f1)
  local eski; eski=$(ls "$OUT/${ad}_"*"_$mimari.deb" 2>/dev/null | sort -V | tail -1 || true)
  if [ -n "$eski" ] && [ "$(cat "$OUT/$ad.ozet" 2>/dev/null)" = "$ozet" ]; then
    SURUMU[$ad]=$(dpkg-deb -f "$eski" Version)
    log "$ad değişmedi (${SURUMU[$ad]})"
    echo "$eski"; return
  fi
  local boy; boy=$(du -sk --exclude=DEBIAN "$kok" | cut -f1)
  {
    echo "Package: $ad"
    echo "Version: $V"
    echo "Architecture: $mimari"
    echo "Maintainer: $BAKIM"
    echo "Installed-Size: $boy"
    [ -n "$bag" ] && echo "Depends: $bag"
    [ -n "$oner" ] && echo "Recommends: $oner"
    echo "Section: misc"
    echo "Priority: optional"
    echo "Homepage: $ANA_SAYFA"
    echo "Description: $kisa"
    printf '%s\n' "$uzun" | fold -s -w 78 | sed 's/^/ /; s/^ $/ ./'
  } > "$kok/DEBIAN/control"
  find "$kok" -path "$kok/DEBIAN" -prune -o -type d -exec chmod 755 {} +
  rm -f "$OUT/${ad}_"*.deb
  dpkg-deb --root-owner-group -Zxz --build "$kok" "$OUT/${ad}_${V}_$mimari.deb" >/dev/null
  echo "$ozet" > "$OUT/$ad.ozet"
  SURUMU[$ad]=$V
  log "$ad $V hazır ($(du -h "$OUT/${ad}_${V}_$mimari.deb" | cut -f1))"
  echo "$OUT/${ad}_${V}_$mimari.deb"
}

betik() {  # betik PAKET DOSYA... → DEBIAN/ altına (kip 755)
  local ad="$1"; shift
  mkdir -p "$IS/$ad/DEBIAN"
  for f in "$@"; do install -m755 "$PD/betikler/$ad.$f" "$IS/$ad/DEBIAN/$f"; done
}

# ── angora-surum ──────────────────────────────────────────────────
# Sürüm kimliği: os-release, lsb-release, angora_version, issue, motd (postinst). Yeni sürüme yükseltmede bu paket
# değişir; Ayarlar'ın sürüm akışı mantığı (angora/surum_politika.py) kimliği /usr/share/angora/surum'dan okur.
SK="$IS/angora-surum/usr/share/angora"
mkdir -p "$SK" "$IS/angora-surum/DEBIAN"
printf 'SURUM=%s\nMARK=%s\nKOD=%s\nDEBIAN=%s\n' "$ANGORA_SURUM" "$ANGORA_MARK" "$ANGORA_AKIS" "$ANGORA_DEBIAN" > "$SK/surum"
sed -e "s/^PRETTY_NAME=.*/PRETTY_NAME=\"AngoraOS $ANGORA_SURUM\"/" \
    -e "s/^VERSION=.*/VERSION=\"$ANGORA_SURUM (Mark$ANGORA_MARK)\"/" \
    -e "s/^VERSION_ID=.*/VERSION_ID=\"$ANGORA_SURUM\"/" \
    -e "s/^VERSION_CODENAME=.*/VERSION_CODENAME=mark$ANGORA_MARK/" \
    -e "s/^DEBIAN_CODENAME=.*/DEBIAN_CODENAME=$ANGORA_DEBIAN/" \
    -e '/^BUILD_ID=/d' "$DEPO/distro/branding/os-release" > "$SK/os-release"
grep -q '^DEBIAN_CODENAME=' "$SK/os-release" || echo "DEBIAN_CODENAME=$ANGORA_DEBIAN" >> "$SK/os-release"
install -m644 "$PD/betikler/angora-surum.triggers" "$IS/angora-surum/DEBIAN/triggers"
betik angora-surum postinst
paket angora-surum all "" \
  "AngoraOS $ANGORA_SURUM (Mark$ANGORA_MARK) sürüm kimliği" \
  "Bu bilgisayarın AngoraOS sürümünü (os-release, lsb-release) ve güncelleme akışını ($ANGORA_AKIS) belirler. Yeni AngoraOS sürümüne yükseltmede bu paket de yenilenir."

# ── angora-archive-keyring ────────────────────────────────────────
mkdir -p "$IS/angora-archive-keyring/usr/share/keyrings"
gpg --dearmor < "$PD/angora-archive-keyring.asc" > "$IS/angora-archive-keyring/usr/share/keyrings/angora-archive-keyring.gpg"
chmod 644 "$IS/angora-archive-keyring/usr/share/keyrings/angora-archive-keyring.gpg"
betik angora-archive-keyring postinst postrm
sed -i "s|@AKIS@|$ANGORA_AKIS|" "$IS/angora-archive-keyring/DEBIAN/postinst"   # bu sürümün akışı
# angora-surum'a bağlı: köprü güncellemesiyle (yalnız bu iki paket) eski sürümlere de kimlik gelir
paket angora-archive-keyring all "angora-surum (>= ${SURUMU[angora-surum]})" \
  "AngoraOS güncelleme deposu imza anahtarı" \
  "AngoraOS güncellemelerinin (https://angora.org.tr/depo) imzasını doğrulayan açık anahtar. Depo kaydı /etc/apt/sources.list.d/angora.sources yoksa oluşturulur ve bu sürümün akışına ($ANGORA_AKIS) bağlanır; deneme kanalını seçen kullanıcının seçimi korunur."

# Yalnız kimlik (köprü güncellemesi, yayinla.sh --kopru): eski sürüme yalnız bu iki küçük paket yeniden üretilir
[ "${ANGORA_YALNIZ_KIMLIK:-0}" = 1 ] && exit 0

# ── angora-memoji ─────────────────────────────────────────────────
M="$IS/angora-memoji/$K/desktop"
mkdir -p "$M/memoji3b/doku" "$M/yuz"
cp "$DEPO/desktop/memoji3b/memoji3b.npz" "$DEPO/desktop/memoji3b/veri.js" "$DEPO/desktop/memoji3b/LISANS-RAIN.txt" "$M/memoji3b/"
cp "$DEPO"/desktop/memoji3b/doku/*.png "$M/memoji3b/doku/"
cp "$DEPO"/desktop/yuz/*.onnx "$DEPO/desktop/yuz/LISANS" "$M/yuz/"
paket angora-memoji all "" \
  "AngoraOS Memoji 3B karakteri ve yüz izleme modelleri" \
  "Memoji Stüdyosu'nun 3B karakter varlıkları (Rain, CC BY 4.0) ve kamerayla yüz izleme modelleri (MediaPipe, Apache-2.0)."

# ── angora-sistem ─────────────────────────────────────────────────
S="$IS/angora-sistem/$K"
mkdir -p "$S/distro/plymouth" "$S/branding/logo"
cp -r "$DEPO/distro/sistem" "$S/distro/sistem"
cp -r "$DEPO/distro/kurtarma" "$S/distro/kurtarma"   # internetten kurtarma (kur-sistem.sh kurar)
cp -r "$DEPO/distro/plymouth/angora" "$DEPO/distro/plymouth/angora-kurtarma" "$S/distro/plymouth/"
install -m755 "$DEPO/distro/plymouth/zz-angora-plymouth" "$S/distro/plymouth/zz-angora-plymouth"
[ -f "$DEPO/branding/logo/angoraos-logo-beyaz.svg" ] && cp "$DEPO/branding/logo/angoraos-logo-beyaz.svg" "$S/branding/logo/"
# NVIDIA modüllerinin Güvenli Önyükleme imza ekleri (yalnız imza; modül de gizli anahtar da pakette yok). Yayımlanmış
# ISO'dan kurulan sistemlerdeki imzasız modülleri kurulu sistemde tamamlar (bin/angora-donanim nvidia-imza)
NV_KOK="${ANGORA_ROOTFS:-/root/iso/rootfs}"
if [ -f /root/iso/anahtar/guvenli-acilis/angora-sb.key ] && ls "$NV_KOK"/lib/modules/*/updates/dkms/nvidia*.ko.xz >/dev/null 2>&1; then
  bash "$DEPO/distro/build/lxc/guvenli-acilis.sh" imza-ekleri "$NV_KOK" "$S/distro/nvidia-imza" >&2 || { log "NVIDIA imza ekleri üretilemedi"; exit 1; }
else log "UYARI: NVIDIA imza ekleri atlandı (anahtar ya da $NV_KOK yok)"; fi
paket angora-sistem all "systemd-timesyncd, apparmor, earlyoom" \
  "AngoraOS işletim sistemi ayarları" \
  "Güncelleme, güç, bellek (zram), ağ gizliliği, güvenlik duvarı ve açılış ekranı ayarları. Değişiklikler angora-masaustu tarafından uygulanır."

# ── angora-masaustu ───────────────────────────────────────────────
D="$IS/angora-masaustu/$K/desktop"
mkdir -p "$D/kwin" "$D/memoji3b" "$D/yuz"
for d in angora qml kabuk uygulamalar bin simgeler branding sesler sddm asistan okul electron gizlilik tema; do cp -r "$DEPO/desktop/$d" "$D/$d"; done
mkdir -p "$D/veri" && cp "$DEPO/desktop/veri/emoji.json" "$D/veri/"
cp -r "$DEPO/desktop/kwin/betik" "$D/kwin/betik"
install -m755 "$DEPO/desktop/kur.sh" "$D/kur.sh"
install -m755 "$DEPO/desktop/uyum-kur.sh" "$D/uyum-kur.sh"
# kur.sh'ın çağırdığı parçalar pakette yoksa güncelleme o adımı sessizce atlıyordu (0.10.35'e kadar): yayın dursun
for f in "$D/gizlilik/kur.sh" "$D/uyum-kur.sh" "$D/tema/adw-gtk3v6.5.tar.xz" "$S/distro/plymouth/angora-kurtarma/angora-kurtarma.plymouth" \
         "$S/distro/kurtarma/kur.sh" "$S/distro/sistem/kur-sistem.sh" "$S/distro/sistem/grub/theme.txt"; do
  [ -s "$f" ] || { log "HATA: pakette eksik dosya: ${f#"$IS"/}"; exit 1; }
done
rmdir "$D/memoji3b" "$D/yuz"   # angora-memoji'den gelir
# KWin eklentileri: kur.sh'daki derleme adımlarıyla aynı (kurulu sistemde derleyici yok; postinst hazırını kullanır)
H="$IS/angora-masaustu/$K/derlenmis"
mkdir -p "$H/bulanik"
B="$IS/derle"
derle() {  # derle KAYNAK_ALT_DİZİN
  rm -rf "$B/$1"
  cmake -S "$DEPO/desktop/kwin/$1" -B "$B/$1" -DCMAKE_BUILD_TYPE=Release >"$B.$1.log" 2>&1 && make -C "$B/$1" >>"$B.$1.log" 2>&1
}
mkdir -p "$B"
if derle dekor; then install -m644 "$B/dekor/org.angoraos.decoration.so" "$H/"; else log "UYARI: pencere çerçevesi derlenemedi"; tail -5 "$B.dekor.log" >&2; fi
if derle ayna; then install -m755 "$B/ayna/angora-ekran-ayna" "$H/"; else log "UYARI: ekran yansıtma derlenemedi"; fi
if derle bulanik; then
  install -m644 "$B"/bulanik/org/angoraos/bulanik/qmldir "$B"/bulanik/org/angoraos/bulanik/*.qmltypes \
                "$B/bulanik/org/angoraos/bulanik/libangorabulanik.so" "$H/bulanik/"
else log "UYARI: bulanıklık eklentisi derlenemedi"; tail -5 "$B.bulanik.log" >&2; fi
gcc -O2 $(python3-config --includes) "$DEPO/desktop/kwin/baslatici/angora-kabuk.c" -o "$H/angora-kabuk" $(python3-config --ldflags --embed) \
  || log "UYARI: kabuk başlatıcısı derlenemedi"
gcc -shared -fPIC -O2 "$DEPO/desktop/electron/angora-electron.c" -o "$H/libangora-electron.so" || log "UYARI: Electron modülü derlenemedi"
mkdir -p "$IS/angora-masaustu/DEBIAN"
install -m644 "$PD/betikler/angora-masaustu.triggers" "$IS/angora-masaustu/DEBIAN/triggers"
betik angora-masaustu postinst
paket angora-masaustu amd64 \
  "angora-sistem (>= ${SURUMU[angora-sistem]}), angora-memoji (>= ${SURUMU[angora-memoji]}), angora-archive-keyring (>= ${SURUMU[angora-archive-keyring]}), python3, libpython3.13, libkwaylandclient6, kwin-wayland, ca-certificates, libnss3-tools, swh-plugins, pulseaudio-utils, pipewire-bin, usbmuxd, libimobiledevice-utils, adb, fastboot, android-sdk-platform-tools-common, irecovery" \
  "AngoraOS masaüstü" \
  "Angora Kabuk, Sistem Ayarları, Dosyalar, Mağaza ve diğer Angora uygulamaları; simgeler, sesler, giriş ekranı teması ve KWin pencere çerçevesi. Kurulum ISO derlemesindeki desktop/kur.sh ile aynı adımlarla uygulanır."

# ── angora-dikte ──────────────────────────────────────────────────
# Dikte / Canlı Altyazı motoru (whisper.cpp, CPU + Vulkan) ve doğal Türkçe ses (Piper). Derlenmiş dosyalar
# /root/iso/modeller'dedir (distro/modeller/indir.sh + derle-whisper.sh); yoksa paket atlanır. Büyük whisper
# modelleri bu pakette DEĞİL: ISO'da /live/modeller (kurulumda kopyalanır) ya da angora-dikte-model paketi.
DIKTE_BAG=""
if [ -x "${MODELLER:-/root/iso/modeller}/dikte-ikili/whisper-cli" ]; then
  bash "$DEPO/distro/modeller/kur.sh" --paket "$IS/angora-dikte" "${MODELLER:-/root/iso/modeller}" >/dev/null
  betik angora-dikte postinst postrm
  paket angora-dikte amd64 "python3, python3-onnxruntime, libgomp1, libvulkan1, pipewire-bin, pulseaudio-utils, speech-dispatcher, espeak-ng" \
    "AngoraOS Dikte, Canlı Altyazı ve doğal Türkçe ses" \
    "Konuşmayı bu bilgisayarda yazıya döken whisper.cpp motoru (işlemciye göre kendiliğinden seçilen CPU arka uçları ve Vulkan ile ekran kartı desteği), ses etkinliği algılama modeli, Kuzgun Asistan'ın uyandırma sözcüğü algılayıcısı (Vosk ve küçük whisper modeli) ve Piper ile doğal Türkçe konuşma sesi. Dikte modelleri kurulum diskinden ya da angora-dikte-model paketinden gelir."
  DIKTE_BAG=", angora-dikte (>= ${SURUMU[angora-dikte]})"
fi

# ── angora-ses-modeli ─────────────────────────────────────────────
# Doğal konuşma sesi (Supertonic 3, ~400 MB). Ayrı paket: ses motorunun kodu (angora-masaustu) güncellenince yeniden inmesin.
SES_BAG=""
if [ -f "${MODELLER:-/root/iso/modeller}/ses/onnx/vector_estimator.onnx" ]; then
  bash "$DEPO/distro/modeller/kur-ses.sh" "$IS/angora-ses-modeli" "${MODELLER:-/root/iso/modeller}"
  paket angora-ses-modeli all "python3-onnxruntime, python3-numpy, pipewire-bin" \
    "AngoraOS doğal Türkçe konuşma sesi" \
    "Kuzgun Asistan'ın yanıtlarını bu bilgisayarda, internetsiz seslendiren Supertonic 3 modeli ve on ses (OpenRAIL-M)."
  SES_BAG=", angora-ses-modeli (>= ${SURUMU[angora-ses-modeli]})"
fi

# ── angora-nitrodrop ──────────────────────────────────────────────
# NitroDrop: yakındaki aygıtlarla dosya/bağlantı/pano paylaşımı (AirDrop uyumlu), iPhone bağlantısı (Wi-Fi kartı
# destekliyorsa) ve telefon sürekliliği (bildirim, mesaj, arama, kişiler; KDE Connect'in yerine). Derlenmiş tek dosya
# /root/nitrodrop/angora-drop'tadır (ecosystem/nitrodrop/app/NitroDrop.Linux, dotnet publish -r linux-x64); yoksa atlanır.
NITRODROP_BAG=""
if [ -x "${NITRODROP:-/root/nitrodrop/angora-drop}" ]; then
  PAKET=1 bash "$DEPO/ecosystem/nitrodrop/packaging/linux/kur-angora.sh" "${NITRODROP:-/root/nitrodrop/angora-drop}" "$IS/angora-nitrodrop" >/dev/null
  betik angora-nitrodrop postinst postrm
  paket angora-nitrodrop amd64 "iw, iproute2, bluez, bluez-obexd, wl-clipboard, libicu76, polkitd, systemd"     "NitroDrop: yakındaki aygıtlarla paylaşım ve telefon bağlantısı"     "iPhone, iPad, Mac (AirDrop uyumlu), Windows'taki NitroDrop ve AngoraOS aygıtlarıyla dosya, bağlantı ve pano paylaşımı; iPhone'un bildirimleri, mesajları, aramaları, kişileri ve çalan müziği. iPhone ile doğrudan bağlantı Wi-Fi kartı destekliyorsa açılır (angora-drop doktor)."
  NITRODROP_BAG=", angora-nitrodrop (>= ${SURUMU[angora-nitrodrop]})"
fi

# ── Kuzgun (ayrı lisanslı, ücretsiz; distro/paket/kuzgun-deb.sh üretir, yayinla.sh --ek ile depoya girer) ──
# Paket hazırsa (KUZGUN_DEB_DIZINI, varsayılan /root/iso/kuzgun) üst paket ona bağlanır: güncellemeyle herkese gelir.
KUZGUN_BAG=""
if ls "${KUZGUN_DEB_DIZINI:-/root/iso/kuzgun}"/kuzgun_*_amd64.deb >/dev/null 2>&1; then KUZGUN_BAG=", kuzgun"; fi
# ── angora-oyun ───────────────────────────────────────────────────
# Boş üst paket: bağımlılıkları oyun paketini oluşturur. i386 paketleri Recommends: 32 bit mimarisi açık olmayan
# eski kurulumlarda apt bunları atlar, güncelleme bozulmaz (Mağaza → Oyun ve Windows "Eksikleri Kur" mimariyi açar).
OY="$DEPO/desktop/bin/angora-oyun-paketi"
virgul() { echo "$*" | tr -s ' ' '\n' | sed '/^$/d' | paste -sd, | sed 's/,/, /g'; }
mkdir -p "$IS/angora-oyun"
paket angora-oyun amd64 "$(virgul "$(bash "$OY" --liste zorunlu)")" \
  "AngoraOS oyun paketi" \
  "Steam, Windows programları için Proton çalıştırıcısı (umu-launcher), Lutris, GameMode, MangoHud ve Gamescope. Windows oyunları ve programları Proton ile çalışır; GE-Proton sürümleri Mağaza → Oyun ve Windows'tan yönetilir." \
  "$(virgul "$(bash "$OY" --liste i386) $(bash "$OY" --liste istege)")"
# umu-launcher: resmi yayının Debian 13 paketleri, doğrulanıp depoya (stdout'taki listeye) eklenir
while read -r url sha; do
  [ -n "$url" ] || continue
  f="$OUT/$(basename "$url")"
  if [ ! -f "$f" ] || ! echo "$sha  $f" | sha256sum -c --quiet 2>/dev/null; then
    curl -fsSL --retry 3 -o "$f.indir" "$url"
    echo "$sha  $f.indir" | sha256sum -c --quiet || { log "umu-launcher paketi doğrulanamadı: $url"; rm -f "$f.indir"; exit 1; }
    mv "$f.indir" "$f"
  fi
  echo "$f"
done < <(bash "$OY" --liste umu)
OYUN_BAG=""
[ "${ANGORA_OYUN:-1}" = 1 ] && OYUN_BAG=", angora-oyun (>= ${SURUMU[angora-oyun]})"

# ── angora-posta (isteğe bağlı: Mağaza'dan kurulur, üst pakete BAĞLANMAZ, ISO'da yoktur) ──
# Ek uygulama kalıbı: /usr/share/angora-ekler/<ad>/ek.json (calistir.py ek_oku). kur.sh /usr/share/angora'yı her
# güncellemede yeniden kurduğundan ekler ayrı köktedir.
P="$IS/angora-posta"
mkdir -p "$P/usr/share/angora-ekler" "$P/usr/bin" "$P/usr/share/applications" "$P/usr/lib/systemd/user"
cp -r "$DEPO/desktop/ekler/posta" "$P/usr/share/angora-ekler/posta"
rm -rf "$P/usr/share/angora-ekler/posta/paket"
install -m755 "$DEPO/desktop/ekler/posta/paket/angora-posta" "$P/usr/bin/"
install -m644 "$DEPO/desktop/ekler/posta/paket/angora-posta.desktop" "$P/usr/share/applications/"
install -m644 "$DEPO/desktop/ekler/posta/paket/angora-posta-bekci.service" "$P/usr/lib/systemd/user/"
betik angora-posta postinst prerm
paket angora-posta all "angora-masaustu (>= 0.10.22), python3, ca-certificates, libnotify-bin, xdg-utils" \
  "Posta: AngoraOS e-posta uygulaması" \
  "Gmail, iCloud, Yandex, Yahoo, Fastmail ve IMAP destekleyen bütün hesaplar tek gelen kutusunda. Uygulama kapalıyken de yeni posta bildirimi verir. Mağaza'dan kurulur."

# ── angora-isik (isteğe bağlı: Mağaza'dan kurulur, üst pakete BAĞLANMAZ, ISO'da yoktur) ──
P="$IS/angora-isik"
mkdir -p "$P/usr/share/angora-ekler" "$P/usr/bin" "$P/usr/share/applications" "$P/usr/lib/systemd/user" "$P/usr/lib/udev/rules.d"
cp -r "$DEPO/desktop/ekler/isik" "$P/usr/share/angora-ekler/isik"
rm -rf "$P/usr/share/angora-ekler/isik/paket"
find "$P" -name __pycache__ -type d -prune -exec rm -rf {} +
install -m755 "$DEPO/desktop/ekler/isik/paket/angora-isik" "$P/usr/bin/"
install -m644 "$DEPO/desktop/ekler/isik/paket/angora-isik.desktop" "$P/usr/share/applications/"
install -m644 "$DEPO/desktop/ekler/isik/paket/angora-isik.service" "$P/usr/lib/systemd/user/"
install -m644 "$DEPO/desktop/ekler/isik/paket/70-angora-isik.rules" "$P/usr/lib/udev/rules.d/"
install -Dm755 "$DEPO/desktop/ekler/isik/paket/ram-yardimci" "$P/usr/lib/angora-isik/ram-yardimci"
install -Dm644 "$DEPO/desktop/ekler/isik/paket/org.angoraos.isik.policy" "$P/usr/share/polkit-1/actions/org.angoraos.isik.policy"
# Simge paketin içinde de durur: simgesiz (daha eski) bir angora-masaustu kuruluyken de görünsün
mkdir -p "$P/usr/share/icons/hicolor/scalable/apps" "$P/usr/share/angora/koyu"
install -m644 "$DEPO/desktop/simgeler/scalable/apps/angora-isik.svg" "$P/usr/share/icons/hicolor/scalable/apps/"
install -m644 "$DEPO/desktop/simgeler/koyu/angora-isik.svg" "$P/usr/share/angora/koyu/"
betik angora-isik postinst prerm
paket angora-isik all "angora-masaustu (>= 0.10.22), python3, pkexec, polkitd, udev" \
  "Işıklar: MSI Mystic Light anakart aydınlatması" \
  "MSI anakartların Mystic Light ışıklarını (kart üstü, RGB ve ARGB başlıkları) ayarlar. Mağaza'dan kurulur. Protokol bilgisi OpenRGB projesindendir (GPL-2.0-or-later)."

# ── angora-grafik (isteğe bağlı: Mağaza'dan kurulur, üst pakete BAĞLANMAZ, ISO'da yoktur) ──
P="$IS/angora-grafik"
mkdir -p "$P/usr/share/angora-ekler" "$P/usr/bin" "$P/usr/share/applications" "$P/usr/lib/systemd/system" "$P/usr/lib/angora-grafik" \
  "$P/usr/share/polkit-1/actions" "$P/usr/share/icons/hicolor/scalable/apps" "$P/usr/share/angora/koyu"
cp -r "$DEPO/desktop/ekler/grafik" "$P/usr/share/angora-ekler/grafik"
rm -rf "$P/usr/share/angora-ekler/grafik/paket"
find "$P" -name __pycache__ -type d -prune -exec rm -rf {} +
install -m755 "$DEPO/desktop/ekler/grafik/paket/angora-grafik" "$P/usr/bin/"
install -m755 "$DEPO/desktop/ekler/grafik/paket/grafik-yardimci" "$DEPO/desktop/ekler/grafik/paket/grafik-hizasirtma" "$P/usr/lib/angora-grafik/"
install -m644 "$DEPO/desktop/ekler/grafik/paket/angora-grafik.desktop" "$P/usr/share/applications/"
install -m644 "$DEPO/desktop/ekler/grafik/paket/angora-grafik.service" "$P/usr/lib/systemd/system/"
install -m644 "$DEPO/desktop/ekler/grafik/paket/org.angoraos.grafik.policy" "$P/usr/share/polkit-1/actions/"
install -m644 "$DEPO/desktop/simgeler/scalable/apps/angora-grafik.svg" "$P/usr/share/icons/hicolor/scalable/apps/"
install -m644 "$DEPO/desktop/simgeler/koyu/angora-grafik.svg" "$P/usr/share/angora/koyu/"
betik angora-grafik postinst prerm postrm
paket angora-grafik all "angora-masaustu (>= 0.10.22), python3, pkexec, polkitd, libdrm-common" \
  "Ekran Kartı: AMD ve NVIDIA ekran kartı ayarları" \
  "Ekran kartını izler ve ayarlar: güç sınırı, saat hızı, voltaj, fan eğrisi, oyunlarda FPS sınırı ve gösterge. Mağaza'dan kurulur."

# ── angora-torrent (bağımsız program: eklenti çatısını kullanmaz; isteğe bağlı, Mağaza'dan kurulur, üst pakete BAĞLANMAZ) ──
P="$IS/angora-torrent"; K="$DEPO/desktop/programlar/torrent"
mkdir -p "$P/usr/lib/angora-torrent" "$P/usr/bin" "$P/usr/share/applications" "$P/usr/share/icons/hicolor/scalable/apps" "$P/usr/share/angora/koyu"
cp -r "$K/angora_torrent" "$K/arayuz" "$P/usr/lib/angora-torrent/"
find "$P" -name __pycache__ -type d -prune -exec rm -rf {} +
install -m755 "$K/paket/angora-torrent" "$P/usr/bin/"
install -m644 "$K/paket/angora-torrent.desktop" "$P/usr/share/applications/"
install -m644 "$DEPO/desktop/simgeler/scalable/apps/angora-torrent.svg" "$P/usr/share/icons/hicolor/scalable/apps/"
install -m644 "$DEPO/desktop/simgeler/koyu/angora-torrent.svg" "$P/usr/share/angora/koyu/"
betik angora-torrent prerm
paket angora-torrent all "angora-masaustu (>= 0.10.45), python3, python3-libtorrent (>= 2.0), ca-certificates, libnotify-bin, xdg-utils" \
  "Torrent: AngoraOS torrent istemcisi" \
  "Torrent ve magnet bağlantılarını indirir, paylaşır, torrent oluşturur. Parça haritası, eşler, izleyiciler, hız grafiği, sınırlar ve kuyruk. Aktarımı libtorrent yapar. Mağaza'dan kurulur."

# ── angora (üst paket) ────────────────────────────────────────────
mkdir -p "$IS/angora"
paket angora all \
  "angora-masaustu (>= ${SURUMU[angora-masaustu]}), angora-sistem (>= ${SURUMU[angora-sistem]}), angora-memoji (>= ${SURUMU[angora-memoji]}), angora-archive-keyring (>= ${SURUMU[angora-archive-keyring]}), angora-surum (>= ${SURUMU[angora-surum]})${DIKTE_BAG}${SES_BAG}${NITRODROP_BAG}${KUZGUN_BAG}${OYUN_BAG}, libfuse2t64, libspa-0.2-bluetooth, fwupd, orca, speech-dispatcher, speech-dispatcher-espeak-ng, espeak-ng, at-spi2-core, gir1.2-atspi-2.0, python3-speechd, qml6-module-qttexttospeech, qt6-speech-speechd-plugin, kwin-common, libkf6config-bin" \
  "AngoraOS (tüm Angora bileşenleri)" \
  "AngoraOS'un kendi bileşenlerini bir arada tutar. Yeni bir Angora bileşeni eklendiğinde bu paketin bağımlılığına yazılır ve güncellemeyle kendiliğinden kurulur."
