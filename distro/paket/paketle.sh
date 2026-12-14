#!/usr/bin/env bash
# Angora'ya ait parçaları .deb paketlerine dönüştürür (derleme kapsayıcısında yayinla.sh çağırır).
#
#   angora-archive-keyring  depo imza anahtarı + /etc/apt/sources.list.d/angora.sources (yoksa oluşturur; akış: markN)
#   angora-surum            sürüm kimliği (os-release, lsb-release; yükseltmede değişir)
#   angora-memoji           Memoji 3B karakter varlıkları ve yüz izleme modelleri (büyük, seyrek değişir)
#   angora-sistem           işletim sistemi ayarları (distro/sistem), açılış ekranı (Plymouth), logo
#   angora-masaustu         masaüstü kabuğu, uygulamalar, simgeler, sesler + hazır derlenmiş KWin eklentileri
#   angora-nitrodrop        NitroDrop hizmeti (angora-drop): paylaşım + telefon bağlantısı (varsa /root/nitrodrop/angora-drop)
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

# paket AD MİMARİ "Depends" "Kısa açıklama" "Uzun açıklama"   (kök: $IS/AD)
paket() {
  local ad="$1" mimari="$2" bag="$3" kisa="$4" uzun="$5" kok="$IS/$1"
  mkdir -p "$kok/DEBIAN" "$kok/usr/share/doc/$ad"
  install -m644 "$DEPO/LICENSE" "$kok/usr/share/doc/$ad/copyright"
  find "$kok" -name __pycache__ -prune -exec rm -rf {} +
  chmod -R u+rwX,go+rX,go-w "$kok"
  # İçerik özeti: dosyalar (ad, kip, içerik) + bağımlılıklar + bakım betikleri; sürüm hariç
  local ozet
  ozet=$( { (cd "$kok" && tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --exclude=./DEBIAN/control -cf - .);
            printf '%s\n%s\n%s\n%s\n' "$mimari" "$bag" "$kisa" "$uzun"; } | sha256sum | cut -d' ' -f1)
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
cp -r "$DEPO/distro/plymouth/angora" "$S/distro/plymouth/angora"
install -m755 "$DEPO/distro/plymouth/zz-angora-plymouth" "$S/distro/plymouth/zz-angora-plymouth"
[ -f "$DEPO/branding/logo/angoraos-logo-beyaz.svg" ] && cp "$DEPO/branding/logo/angoraos-logo-beyaz.svg" "$S/branding/logo/"
paket angora-sistem all "systemd-timesyncd, apparmor" \
  "AngoraOS işletim sistemi ayarları" \
  "Güncelleme, güç, bellek (zram), ağ gizliliği, güvenlik duvarı ve açılış ekranı ayarları. Değişiklikler angora-masaustu tarafından uygulanır."

# ── angora-masaustu ───────────────────────────────────────────────
D="$IS/angora-masaustu/$K/desktop"
mkdir -p "$D/kwin" "$D/memoji3b" "$D/yuz"
for d in angora qml kabuk uygulamalar bin simgeler branding sesler sddm; do cp -r "$DEPO/desktop/$d" "$D/$d"; done
mkdir -p "$D/veri" && cp "$DEPO/desktop/veri/emoji.json" "$D/veri/"
cp -r "$DEPO/desktop/kwin/betik" "$D/kwin/betik"
install -m755 "$DEPO/desktop/kur.sh" "$D/kur.sh"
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
else log "UYARI: bulanıklık eklentisi derlenemedi"; fi
mkdir -p "$IS/angora-masaustu/DEBIAN"
install -m644 "$PD/betikler/angora-masaustu.triggers" "$IS/angora-masaustu/DEBIAN/triggers"
betik angora-masaustu postinst
paket angora-masaustu amd64 \
  "angora-sistem (>= ${SURUMU[angora-sistem]}), angora-memoji (>= ${SURUMU[angora-memoji]}), angora-archive-keyring (>= ${SURUMU[angora-archive-keyring]}), python3, kwin-wayland" \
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
    "Konuşmayı bu bilgisayarda yazıya döken whisper.cpp motoru (işlemciye göre kendiliğinden seçilen CPU arka uçları ve Vulkan ile ekran kartı desteği), ses etkinliği algılama modeli ve Piper ile doğal Türkçe konuşma sesi. Dikte modelleri kurulum diskinden ya da angora-dikte-model paketinden gelir."
  DIKTE_BAG=", angora-dikte (>= ${SURUMU[angora-dikte]})"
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

# ── angora (üst paket) ────────────────────────────────────────────
mkdir -p "$IS/angora"
paket angora all \
  "angora-masaustu (>= ${SURUMU[angora-masaustu]}), angora-sistem (>= ${SURUMU[angora-sistem]}), angora-memoji (>= ${SURUMU[angora-memoji]}), angora-archive-keyring (>= ${SURUMU[angora-archive-keyring]}), angora-surum (>= ${SURUMU[angora-surum]})${DIKTE_BAG}${NITRODROP_BAG}, fwupd, orca, speech-dispatcher, speech-dispatcher-espeak-ng, espeak-ng, at-spi2-core, gir1.2-atspi-2.0, python3-speechd, qml6-module-qttexttospeech, qt6-speech-speechd-plugin, kwin-common, libkf6config-bin" \
  "AngoraOS (tüm Angora bileşenleri)" \
  "AngoraOS'un kendi bileşenlerini bir arada tutar. Yeni bir Angora bileşeni eklendiğinde bu paketin bağımlılığına yazılır ve güncellemeyle kendiliğinden kurulur."
