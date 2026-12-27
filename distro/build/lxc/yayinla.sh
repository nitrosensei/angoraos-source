#!/bin/bash
# AngoraOS güncelleme yayını (derleme kapsayıcısı: /root/iso/yayinla.sh; kaynağı depoda distro/build/lxc/).
#   paketleri derle (distro/paket/paketle.sh) → imzalı depoya ekle (reprepro, /root/iso/depo) → sunucuya gönder
#
# Sürüm akışları (docs/surum-politikasi.md): her AngoraOS sürümünün depoda kendi akışı vardır: mark6, mark8, …
#   Kurulu sistem kendi akışından güncellenir; yeni sürüme geçiş isteğe bağlıdır (Ayarlar → Yükselt).
#   kararli  eski ad: 0.6 ve öncesi kurulumlar buna bakar; "kararli_takma_ad" sürümünün (0.6) akışının birebir
#            kopyasıdır ve yalnız o sürümün paketlerini alır (eski kurulumlara yeni sürüm zorla gitmez).
#   deneme   en yeni, sınanmamış paketler (her derleme önce buraya).
#   surumler.json (+ .asc imza) depo kökünde: sürümler, destek durumu, son destek günü, yükseltme hedefi.
#
# Kullanım: yayinla.sh [seçenekler]
#   --kanal deneme|kararli   derlenen paketlerin gideceği yer (varsayılan deneme). kararli: sürümün kendi akışı
#                            (markN; sürüm kararli_takma_ad ise kararli da) + deneme.
#   --terfi                  derlemeden: deneme'deki Angora paketlerini şimdiki sürümün akışına taşı
#   --rootfs DİZİN           paketleri bu kök dosya sistemine de kur (dene.sh ISO derlemesinde kullanır)
#   --ek DEB...              ek .deb'leri de depoya koy (ör. /root/k/linux-image-…deb; dizi sonuna kadar)
#   --iso [ISO]              ISO yayın klasörünü hazırla (/root/iso/yayin/iso: ISO, .sha256, SHA256SUMS(.gpg),
#                            aynalar-surum.json). Varsayılan ISO: /root/iso/out/angoraos-son.iso
#   --yuklemeden             sunucuya gönderme (Windows'tan distro/build/yayinla.sh gönderir)
#   --dogrula                yalnız yayındaki depoyu apt ile doğrula (imza + paket listesi + surumler.json imzası)
#  Eski sürümlere yayın:
#   --surum X.Y              paketler X.Y'nin akışına gider (varsayılan: şimdiki ISO sürümü). Eski bir sürüm için
#                            derleme --kaynak ister; desteği bitmiş sürüme --zorla olmadan yayın yapılmaz.
#   --kaynak DİZİN           derlenecek kaynak ağacı (eski sürüm: git worktree; varsayılan /root/iso/repo)
#   --derlemeden             derleme yok; yalnız --ek .deb'leri ekle (ör. çekirdek güvenlik düzeltmesi)
#   --tum-desteklenen        --ek .deb'leri desteği süren TÜM sürümlerin akışına ekle (+ deneme)
#   --kopru X.Y              köprü güncellemesi: X.Y akışına yeni güncelleme istemcisini (Yükselt kartı, sürüm
#                            bildirimi) ve sürüm kimliğini (angora-surum, akış geçişi) getiren X.Y.(n+1) paketleri
#  Sürüm listesi (surumler.json):
#   --surum-ac [X.Y]         sürümü yayımlanmış say (varsayılan şimdiki): önceki sürümlere son destek günü
#                            (bugün + 90 gün) ve yükseltme hedefi yazılır. --not "METİN" (kısa, Türkçe yenilikler),
#                            --debian AD (taban; varsayılan trixie), --ara-adim (taban değişir, atlanamaz)
#   --eol X.Y [YYYY-AA-GG]   son destek gününü ilan et (varsayılan bugün). İlan edilmiş tarihi öne çekmek --zorla ister.
#   --surumler               listeyi göster
#   --tazele                 derlemeden yalnız depo dizinlerini, imzalı surumler.json'ı ve izleri yenile
#   --gecis                  bir kerelik geçiş: markN akışlarını kur, kararli'yı yayındaki 0.6 paketlerine geri
#                            getir (yerel kararli'daki yeni sürüm paketleri kendi akışına taşınır), listeyi başlat
#
# Sürüm: <SURUM>.<YAMA> (ör. 0.8.3). SURUM ISO sayacından (/root/iso/SURUM) gelir; YAMA her yayında +1, yeni ISO
# sürümünde 0'dan başlar (ISO'daki paketler X.Y.0). Eski sürümün YAMA'sı o akıştaki en büyük X.Y.n'den devam eder.
# İçeriği değişmeyen paket eski sürümünde kalır.
# İmza anahtarı: /root/iso/imza (yalnız bu LXC'de; parolasız otomasyon anahtarı, ASLA kopyalamayın).
# Deneme için yollar ortamdan değiştirilebilir: ANGORA_REPO, ANGORA_DEPO, ANGORA_PAKETLER, ANGORA_SURUMLER,
#   SURUM_DOSYASI, ANGORA_URL (ör. /root/surum-deneme altında; gerçek depoya dokunmadan).
set -euo pipefail
KOK=/root/iso
REPO=${ANGORA_REPO:-$KOK/repo}
DEPO=${ANGORA_DEPO:-$KOK/depo}
PAKETLER=${ANGORA_PAKETLER:-$KOK/paketler}
LISTE=${ANGORA_SURUMLER:-$KOK/surumler.json}
SURUM_DOSYASI=${SURUM_DOSYASI:-$KOK/SURUM}
IMZA=$KOK/imza
# Yayın sunucusu depoda durmaz: yerel.conf (bu betiğin yanında ya da $REPO/distro/build/; örnek: yerel.conf.ornek)
# ya da YAYIN_SUNUCUSU / YAYIN_HESABI / YAYIN_KOKU ortam değişkenleri. Yalnız sunucuya gönderirken gerekir.
for YEREL_AYAR in "$(dirname "$0")/yerel.conf" "$REPO/distro/build/yerel.conf"; do
  [ -f "$YEREL_AYAR" ] && { . "$YEREL_AYAR"; break; }
done
SUNUCU=${YAYIN_SUNUCUSU:-}
HEDEF=${YAYIN_KOKU:-}
URL=${ANGORA_URL:-https://angora.org.tr}
KARARLI_VARSAYILAN=0.6        # --gecis: "kararli" adının bağlı olduğu sürüm (bugünkü kurulumlar)
export GNUPGHOME=$IMZA/gnupg LC_ALL=C.UTF-8

KANAL=deneme; TERFI=0; ROOTFS=""; YUKLE=1; ISO=""; ISO_HAZIRLA=0; DOGRULA=0; EK=()
HEDEF_SURUM=""; KAYNAK=""; DERLEMEDEN=0; TUM=0; KOPRU=""; AC=""; AC_VAR=0; NOT=""; NOT_VAR=0; DEBIAN_AD=""; ARA=0
EOL_SURUM=""; EOL_TARIH=""; GOSTER=0; GECIS=0; ZORLA=0; TAZELE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --kanal) KANAL="$2"; shift ;;
    --terfi) TERFI=1 ;;
    --rootfs) ROOTFS="$2"; shift ;;
    --yuklemeden) YUKLE=0 ;;
    --iso) ISO_HAZIRLA=1; if [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; then ISO="$2"; shift; fi ;;
    --dogrula) DOGRULA=1 ;;
    --ek) shift; while [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; do EK+=("$1"); shift; done; continue ;;
    --surum) HEDEF_SURUM="$2"; shift ;;
    --kaynak) KAYNAK="$2"; shift ;;
    --derlemeden) DERLEMEDEN=1 ;;
    --tum-desteklenen) TUM=1 ;;
    --kopru) KOPRU="$2"; shift ;;
    --surum-ac) AC_VAR=1; if [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; then AC="$2"; shift; fi ;;
    --not) NOT="$2"; NOT_VAR=1; shift ;;
    --debian) DEBIAN_AD="$2"; shift ;;
    --ara-adim) ARA=1 ;;
    --eol) EOL_SURUM="$2"; shift; if [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; then EOL_TARIH="$2"; shift; fi ;;
    --surumler) GOSTER=1 ;;
    --gecis) GECIS=1 ;;
    --zorla) ZORLA=1 ;;
    --tazele) TAZELE=1 ;;
    *) echo "yayinla: bilinmeyen seçenek: $1" >&2; exit 2 ;;
  esac
  shift
done
case "$KANAL" in deneme|kararli) ;; *) echo "yayinla: kanal deneme ya da kararli olmalı" >&2; exit 2 ;; esac
log() { echo "yayinla: $*" >&2; }
liste() { python3 "$REPO/distro/build/lxc/surumler.py" --dosya "$LISTE" "$@"; }

# ── Doğrulama: yayındaki depoyu temiz bir apt ile oku (imza Debian 13 apt'nin sqv denetiminden geçmeli) ──
dogrula() {
  local T; T=$(mktemp -d); chmod 755 "$T"   # apt indirmeyi _apt kullanıcısıyla yapar
  mkdir -p "$T/parts" "$T/lists/partial" "$T/cache/archives/partial"
  gpg --dearmor < "$REPO/distro/paket/angora-archive-keyring.asc" > "$T/anahtar.gpg"
  local s=0 KANALLAR_D
  # Akışlar: kararli, deneme ve listedeki her sürüm (liste yoksa yayındaki surumler.json'dan)
  curl -fsS "$URL/depo/surumler.json" -o "$T/surumler.json" 2>/dev/null &&
    curl -fsS "$URL/depo/surumler.json.asc" -o "$T/surumler.json.asc" 2>/dev/null || true
  KANALLAR_D="kararli deneme"
  if [ -s "$T/surumler.json" ]; then
    if sqv --keyring "$T/anahtar.gpg" --signature-file "$T/surumler.json.asc" "$T/surumler.json" >/dev/null 2>&1; then
      echo "── surumler.json: imza doğru"
    else echo "── surumler.json: İMZA DOĞRULANAMADI"; s=1; fi
    KANALLAR_D="$KANALLAR_D $(python3 -c 'import json,sys; print(" ".join(x["kod"] for x in json.load(open(sys.argv[1]))["surumler"]))' "$T/surumler.json")"
  else
    echo "── surumler.json: yayında yok"
  fi
  for k in $KANALLAR_D; do
    printf 'Types: deb\nURIs: %s/depo\nSuites: %s\nComponents: main\nSigned-By: %s\n\n' "$URL" "$k" "$T/anahtar.gpg"
  done > "$T/parts/angora.sources"
  local A=(-o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts="$T/parts" -o Dir::State::Lists="$T/lists"
           -o Dir::Cache="$T/cache" -o Dir::State::Status=/dev/null -o APT::Architecture=amd64)
  apt-get "${A[@]}" update || s=1
  for k in $KANALLAR_D; do
    echo "── $k:"; grep -h '^Package:\|^Version:' "$T"/lists/*_depo_dists_${k}_main_binary-amd64_Packages 2>/dev/null | paste - - || true
  done
  rm -rf "$T"
  return $s
}
if [ "$DOGRULA" = 1 ]; then dogrula; exit $?; fi

# ── Sürüm listesi ─────────────────────────────────────────────────
# shellcheck disable=SC1090
ISO_SURUM=$(. "$SURUM_DOSYASI"; echo "$SURUM"); ISO_MARK=$(. "$SURUM_DOSYASI"; echo "$MARK")
liste olustur "$KARARLI_VARSAYILAN"
if [ "$GOSTER" = 1 ]; then liste goster; exit 0; fi
KARARLI_SURUM=$(liste kararli)
# Geçiş: kararli adının sürümü (0.6 = Mark6) listede olsun ki akışı (mark6) aşağıda açılsın
[ "$GECIS" = 1 ] && [ -n "$KARARLI_SURUM" ] && liste ekle "$KARARLI_SURUM" "${KARARLI_SURUM#*.}" --debian trixie
surum_mark() {   # X.Y → Mark numarası (liste ya da ISO sayacı)
  local m; m=$(liste mark "$1")
  [ -z "$m" ] && [ "$1" = "$ISO_SURUM" ] && m=$ISO_MARK
  echo "$m"
}
akislar() {      # X.Y → bu sürümün paketlerinin gideceği akışlar (markN [+ kararli])
  local m; m=$(surum_mark "$1")
  [ -n "$m" ] || { log "$1 sürümünün Mark'ı bilinmiyor (listede yok)"; exit 1; }
  echo "mark$m"; [ "$1" = "$KARARLI_SURUM" ] && echo kararli
  return 0
}
LISTE_DEGISTI=0
if [ "$AC_VAR" = 1 ]; then
  AC=${AC:-$ISO_SURUM}; m=$(surum_mark "$AC")
  [ -n "$m" ] || { log "$AC sürümünün Mark'ı bilinmiyor"; exit 1; }
  NOT_ARG=(); [ "$NOT_VAR" = 1 ] && NOT_ARG=(--not "$NOT")
  liste ac "$AC" "$m" ${DEBIAN_AD:+--debian "$DEBIAN_AD"} ${NOT_ARG[@]+"${NOT_ARG[@]}"} $([ "$ARA" = 1 ] && echo --ara-adim)
  log "yayımlandı: AngoraOS $AC (Mark$m)"; LISTE_DEGISTI=1
fi
if [ -n "$EOL_SURUM" ]; then
  liste eol "$EOL_SURUM" ${EOL_TARIH:+"$EOL_TARIH"} $([ "$ZORLA" = 1 ] && echo --zorla)
  log "son destek günü: $EOL_SURUM → ${EOL_TARIH:-bugün}"; LISTE_DEGISTI=1
fi

# ── Depo hazırlığı ────────────────────────────────────────────────
command -v reprepro >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -qq reprepro >/dev/null
PARMAK=$(cat "$IMZA/PARMAK_IZI" 2>/dev/null) || { log "imza anahtarı yok ($IMZA). Kurulum: distro/build/lxc/yayinla.sh başındaki nota bakın"; exit 1; }
gpg --list-secret-keys "$PARMAK" >/dev/null 2>&1 || { log "gizli anahtar $PARMAK bulunamadı"; exit 1; }
mkdir -p "$DEPO/conf" "$PAKETLER/son"
# Akışlar: kararli + deneme (değişmez: kurulu sistemlerin apt'si Suite/Codename değişince güncellemeyi reddeder),
# listedeki her sürüm, şimdiki ISO sürümü ve daha önce açılmış her markN (silinmez)
TUM_MARKLAR=$( { liste kodlar | awk '{print $2}'; echo "$ISO_MARK"
                 sed -n 's/^Codename: mark\([0-9]*\)$/\1/p' "$DEPO/conf/distributions" 2>/dev/null || true; } | sort -n -u)   # ilk kurulumda dosya yok
{
  for k in kararli deneme; do
    [ $k = kararli ] && ac="AngoraOS güncellemeleri (kararlı)" || ac="AngoraOS güncellemeleri (deneme)"
    printf 'Origin: Angora\nLabel: Angora\nSuite: %s\nCodename: %s\nArchitectures: amd64\nComponents: main\nDescription: %s\nSignWith: %s\n\n' \
      "$k" "$k" "$ac" "$PARMAK"
  done
  for m in $TUM_MARKLAR; do
    printf 'Origin: Angora\nLabel: Angora\nSuite: mark%s\nCodename: mark%s\nArchitectures: amd64\nComponents: main\nDescription: AngoraOS Mark%s güncellemeleri\nSignWith: %s\n\n' \
      "$m" "$m" "$m" "$PARMAK"
  done
} > "$DEPO/conf/distributions.yeni"
if ! cmp -s "$DEPO/conf/distributions.yeni" "$DEPO/conf/distributions"; then
  mv "$DEPO/conf/distributions.yeni" "$DEPO/conf/distributions"; DEGISTI=1
else rm -f "$DEPO/conf/distributions.yeni"; DEGISTI=0; fi
printf 'verbose\n' > "$DEPO/conf/options"
RP=(reprepro -b "$DEPO")
TUM_AKISLAR=$(sed -n 's/^Codename: //p' "$DEPO/conf/distributions")

ek_dosyalar() {   # depo kökünde: açık anahtar, sürüm listesi (imzalı), ayna izi, dizin listesi ayarı
  cp "$REPO/distro/paket/angora-archive-keyring.asc" "$DEPO/angora-archive-keyring.asc"
  gpg --dearmor < "$REPO/distro/paket/angora-archive-keyring.asc" > "$DEPO/angora-archive-keyring.gpg"
  liste duzenle
  if ! cmp -s "$LISTE" "$DEPO/surumler.json" || [ ! -f "$DEPO/surumler.json.asc" ]; then
    cp "$LISTE" "$DEPO/surumler.json"
    gpg --batch --yes --local-user "$PARMAK" --armor --detach-sign --output "$DEPO/surumler.json.asc" "$DEPO/surumler.json"
  fi
  mkdir -p "$DEPO/izler"
  { echo "Tarih: $(date -u -R)"; echo "Kaynak: $URL/depo/"; echo "Parmak-izi: $PARMAK"
    for k in $TUM_AKISLAR; do echo "$k: $("${RP[@]}" list "$k" angora-masaustu 2>/dev/null | awk '{print $3}')"; done
  } > "$DEPO/izler/angora.org.tr"
  cat > "$DEPO/.htaccess" <<'EOF'
# AngoraOS güncelleme deposu: aynalar ve meraklılar için klasör listesi açık; depo dizinleri kısa önbellekli
Options +Indexes
IndexOptions FancyIndexing NameWidth=* SuppressDescription Charset=UTF-8
<IfModule mod_headers.c>
  <FilesMatch "^(InRelease|Release|Release\.gpg|Packages.*|surumler\.json.*)$">
    Header set Cache-Control "max-age=300, must-revalidate"
  </FilesMatch>
</IfModule>
<IfModule mod_mime.c>
  AddType application/vnd.debian.binary-package .deb
  AddType application/pgp-keys .asc
  AddType application/octet-stream .gpg
  AddType application/json .json
</IfModule>
EOF
}

ekle() {   # ekle AKIŞ DEB...  (aynı dosya birden çok akışta olabilir; havuzda tek kopya)
  local k="$1"; shift
  [ $# -gt 0 ] || return 0
  "${RP[@]}" includedeb "$k" "$@"
}
destek_kontrol() {  # desteği bitmiş sürüme yayın yapılmaz (--zorla hariç)
  if [ "$(liste durum "$1")" = eol ] && [ "$ZORLA" = 0 ]; then
    log "AngoraOS $1 desteği bitmiş (EOL); yayın yapılmadı. Gerçekten gerekiyorsa --zorla"; exit 1
  fi
}
son_yama() {   # AKIŞ X.Y → bu akıştaki angora* paketlerinin en büyük X.Y.n'deki n (yoksa -1)
  "${RP[@]}" list "$1" 2>/dev/null | awk -v s="$2." '$2 ~ /^angora/ && index($3, s) == 1 { n = substr($3, length(s) + 1); if (n ~ /^[0-9]+$/ && n + 0 > m) m = n + 0 } BEGIN { m = -1 } END { print m }'
}

# ── Bir kerelik geçiş: kararli → markN düzeni ─────────────────────
if [ "$GECIS" = 1 ]; then
  # 1) Yerel kararli'da yayımlanmamış yeni sürüm paketleri varsa onları kendi akışına (ISO sürümü) kopyala
  mapfile -t P < <("${RP[@]}" list kararli | awk '{print $2}' | sort -u)
  # (yalnız ilk kez: o akış boşsa; tekrar çalıştırmada kararli zaten 0.6 paketleridir)
  if [ ${#P[@]} -gt 0 ] && [ "$ISO_SURUM" != "$KARARLI_SURUM" ] && [ -z "$("${RP[@]}" list "mark$ISO_MARK" angora-masaustu)" ]; then
    "${RP[@]}" copy "mark$ISO_MARK" kararli "${P[@]}"
    log "yerel kararli'daki paketler mark$ISO_MARK akışına kopyalandı"
  fi
  # 2) Yayındaki kararli (kurulu sistemlerin gördüğü) paketlerini apt ile imzası/özeti doğrulanarak indir
  T=$(mktemp -d); chmod 755 "$T"; mkdir -p "$T/parts" "$T/lists/partial" "$T/cache/archives/partial" "$T/debler"
  gpg --dearmor < "$REPO/distro/paket/angora-archive-keyring.asc" > "$T/anahtar.gpg"
  printf 'Types: deb\nURIs: %s/depo\nSuites: kararli\nComponents: main\nSigned-By: %s\n' "$URL" "$T/anahtar.gpg" > "$T/parts/a.sources"
  A=(-o Dir::Etc::SourceList=/dev/null -o Dir::Etc::SourceParts="$T/parts" -o Dir::State::Lists="$T/lists"
     -o Dir::Cache="$T/cache" -o Dir::State::Status=/dev/null -o APT::Architecture=amd64 -o Debug::NoLocking=1)
  apt-get "${A[@]}" -q update >&2
  mapfile -t PV < <(grep -h '^Package:\|^Version:' "$T"/lists/*_dists_kararli_main_binary-amd64_Packages | paste - - | awk '{print $2"="$4}')
  [ ${#PV[@]} -gt 0 ] || { log "yayındaki kararli boş ya da okunamadı"; exit 1; }
  ( cd "$T/debler" && chown _apt "$T/debler" 2>/dev/null; apt-get "${A[@]}" -q download "${PV[@]}" >&2 )
  mapfile -t DL < <(ls "$T"/debler/*.deb)
  log "yayındaki kararli: ${#DL[@]} paket indirildi (${PV[*]})"
  # 3) kararli'yı yayındaki hâline döndür ve aynısını 0.6 akışına (mark6) koy
  for p in "${P[@]}"; do "${RP[@]}" remove kararli "$p" >/dev/null; done
  KM=$(surum_mark "$KARARLI_SURUM"); KM=${KM:-${KARARLI_SURUM#*.}}
  ekle kararli "${DL[@]}"; ekle "mark$KM" "${DL[@]}"
  rm -rf "$T"
  # 4) Liste: kararli takma adının sürümü desteklenen olarak kayıtlı olsun
  liste ekle "$KARARLI_SURUM" "$KM" --debian trixie   # (yukarıda eklendi; zararsız tekrar)
  LISTE_DEGISTI=1
  log "geçiş tamam: kararli = mark$KM (AngoraOS $KARARLI_SURUM). Sonraki adımlar: docs/surum-politikasi.md → Geçiş"
fi

# ── Paketleri hazırla ve akışlara ekle ────────────────────────────
HEDEF_SURUM=${HEDEF_SURUM:-$ISO_SURUM}
ESKI=0; [ "$HEDEF_SURUM" != "$ISO_SURUM" ] && ESKI=1
CALISTI=0
if [ -n "$KOPRU" ]; then
  # ── Köprü: eski sürümün akışına güncelleme istemcisi + sürüm kimliği ──
  destek_kontrol "$KOPRU"
  [ "$KOPRU" != "$ISO_SURUM" ] || { log "--kopru eski bir sürüm içindir"; exit 2; }
  KM=$(surum_mark "$KOPRU"); [ -n "$KM" ] || { log "$KOPRU listede yok"; exit 1; }
  mapfile -t AK < <(akislar "$KOPRU")
  N=$(son_yama "mark$KM" "$KOPRU"); V="$KOPRU.$((N + 1))"
  OUT="$PAKETLER/surum-$KOPRU"; mkdir -p "$OUT"
  ESKI_DEB=$("${RP[@]}" --list-format '${$fullfilename}\n' list "mark$KM" angora-masaustu | head -1)
  [ -f "$ESKI_DEB" ] || { log "mark$KM akışında angora-masaustu yok"; exit 1; }
  log "köprü $V: $(basename "$ESKI_DEB") + güncelleme istemcisi"
  T=$(mktemp -d); dpkg-deb -R "$ESKI_DEB" "$T/p"
  KD="$T/p/usr/share/angora/kaynak/desktop"
  # Yeni sürümde değişen yalnız güncelleme istemcisi (arka uç, sürüm mantığı, Ayarlar bölmesi ve onun yuvası)
  for f in bin/angora-guncelleme angora/surum_politika.py angora/ayar_arka.py uygulamalar/ayarlar/bolmeler/Guncelleme.qml; do
    if [ -f "$KD/$f" ]; then
      fark=$(diff "$KD/$f" "$REPO/desktop/$f" | grep -c '^[<>]' || true); log "  $f: $fark satır değişti"
    else log "  $f: yeni"; fi
    install -D -m "$( [ "${f%%/*}" = bin ] && echo 755 || echo 644)" "$REPO/desktop/$f" "$KD/$f"
  done
  sed -i "s/^Version: .*/Version: $V/" "$T/p/DEBIAN/control"
  ( cd "$T/p" && find . -path ./DEBIAN -prune -o -type f -printf '%P\0' | LC_ALL=C sort -z | xargs -0 md5sum > DEBIAN/md5sums )
  dpkg-deb --root-owner-group -Zxz --build "$T/p" "$OUT/angora-masaustu_${V}_amd64.deb" >/dev/null
  rm -rf "$T"
  mapfile -t KIM < <(ANGORA_YALNIZ_KIMLIK=1 ANGORA_SURUM="$KOPRU" ANGORA_MARK="$KM" ANGORA_AKIS="mark$KM" \
                     ANGORA_DEBIAN="$(liste debian "$KOPRU")" bash "$REPO/distro/paket/paketle.sh" "$V" "$OUT")
  for k in "${AK[@]}"; do ekle "$k" "$OUT/angora-masaustu_${V}_amd64.deb" "${KIM[@]}"; done
  log "köprü yayına hazır: ${AK[*]} ← angora-masaustu $V, ${KIM[*]##*/}"
  CALISTI=1
elif [ "$TERFI" = 1 ]; then
  # ── Terfi: deneme → şimdiki sürümün akışı ──
  mapfile -t P < <("${RP[@]}" list deneme | awk '{print $2}' | sort -u)
  [ ${#P[@]} -gt 0 ] || { log "deneme kanalı boş"; exit 1; }
  for k in $(akislar "$ISO_SURUM"); do "${RP[@]}" copy "$k" deneme "${P[@]}"; done
  log "$(akislar "$ISO_SURUM" | tr '\n' ' ')akışına taşındı: ${P[*]}"
  CALISTI=1
elif [ "$DERLEMEDEN" = 1 ]; then
  # ── Yalnız ek paketler (ör. çekirdek düzeltmesi) ──
  [ ${#EK[@]} -gt 0 ] || { log "--derlemeden için --ek gerekli"; exit 2; }
  if [ "$TUM" = 1 ]; then
    HEDEFLER=(deneme); while read -r ad _; do mapfile -t -O "${#HEDEFLER[@]}" HEDEFLER < <(akislar "$ad"); done < <(liste desteklenen)
  else
    destek_kontrol "$HEDEF_SURUM"; mapfile -t HEDEFLER < <(akislar "$HEDEF_SURUM"); [ "$ESKI" = 0 ] && HEDEFLER+=(deneme)
  fi
  for k in $(printf '%s\n' "${HEDEFLER[@]}" | sort -u); do ekle "$k" "${EK[@]}"; done
  log "ek paketler eklendi: $(printf '%s\n' "${HEDEFLER[@]}" | sort -u | tr '\n' ' ')"
  CALISTI=1
elif [ ${#EK[@]} -gt 0 ] || [ -n "$ROOTFS" ] || { [ "$AC_VAR" = 0 ] && [ -z "$EOL_SURUM" ] && [ "$GECIS" = 0 ] && [ "$TAZELE" = 0 ]; }; then
  # ── Derle ──
  destek_kontrol "$HEDEF_SURUM"
  HM=$(surum_mark "$HEDEF_SURUM"); [ -n "$HM" ] || { log "$HEDEF_SURUM listede yok"; exit 1; }
  if [ "$ESKI" = 1 ]; then
    # Eski sürüme düzeltme: o sürümün kaynak ağacından, o akışın sürüm numarasından devam
    [ -n "$KAYNAK" ] && [ -f "$KAYNAK/distro/paket/paketle.sh" ] || {
      log "eski sürüm ($HEDEF_SURUM) için --kaynak gerekli (git worktree add ../angora-$HEDEF_SURUM surum-$HEDEF_SURUM)"; exit 2; }
    [ -z "$ROOTFS" ] || { log "--rootfs yalnız şimdiki sürümle kullanılır"; exit 2; }
    N=$(son_yama "mark$HM" "$HEDEF_SURUM"); YAMA=$((N + 1)); OUT="$PAKETLER/surum-$HEDEF_SURUM"
    mapfile -t KANALLAR < <(akislar "$HEDEF_SURUM")      # eski sürüm deneme'ye girmez (deneme = en yeni)
  else
    KAYNAK=${KAYNAK:-$REPO}
    if [ -f "$PAKETLER/SAYAC" ]; then SURUM=$(. "$PAKETLER/SAYAC"; echo "$SURUM"); YAMA=$(. "$PAKETLER/SAYAC"; echo "$YAMA")
    else SURUM=""; YAMA=0; fi
    if [ "${SURUM:-}" = "$ISO_SURUM" ]; then YAMA=$((YAMA + 1))
    elif [ -n "$ROOTFS" ]; then YAMA=0          # yeni ISO: paketler X.Y.0
    else YAMA=1; fi
    OUT="$PAKETLER/son"
    KANALLAR=(deneme); [ "$KANAL" = kararli ] && mapfile -t -O 1 KANALLAR < <(akislar "$ISO_SURUM")
  fi
  V="$HEDEF_SURUM.$YAMA"
  log "paket sürümü $V → ${KANALLAR[*]}"
  mkdir -p "$OUT"
  mapfile -t DEBLER < <(ANGORA_SURUM="$HEDEF_SURUM" ANGORA_MARK="$HM" ANGORA_AKIS="mark$HM" \
                        ANGORA_DEBIAN="$(liste debian "$HEDEF_SURUM")" bash "$KAYNAK/distro/paket/paketle.sh" "$V" "$OUT")
  # paketle.sh yarıda kalırsa (set -e) çıktı eksik kalır: üst paket (angora_) en son üretilir, yoksa yayın yok
  [ ${#DEBLER[@]} -ge 5 ] && printf '%s\n' "${DEBLER[@]}" | grep -q '/angora_[^/]*_all\.deb$' || { log "paketleme eksik: ${DEBLER[*]}"; exit 1; }
  [ "$ESKI" = 1 ] || printf 'SURUM=%s\nYAMA=%s\n' "$ISO_SURUM" "$YAMA" > "$PAKETLER/SAYAC"
  for k in "${KANALLAR[@]}"; do ekle "$k" "${DEBLER[@]}" ${EK[@]+"${EK[@]}"}; done
  if [ "$TUM" = 1 ] && [ ${#EK[@]} -gt 0 ]; then
    while read -r ad _; do for k in $(akislar "$ad"); do
      printf '%s\n' "${KANALLAR[@]}" | grep -qx "$k" || ekle "$k" "${EK[@]}"; done; done < <(liste desteklenen)
  fi
  CALISTI=1
  # ── İsteğe bağlı: kök dosya sistemine kur (ISO). proc/sys/dev bağlanır ve her durumda çözülür ──
  if [ -n "$ROOTFS" ]; then
    coz() {
      umount -R -l "$ROOTFS/dev" 2>/dev/null || true
      for d in sys proc; do umount -l "$ROOTFS/$d" 2>/dev/null || true; done
      rm -rf "$ROOTFS/tmp/angora-paketler"
    }
    trap coz EXIT
    for d in proc sys; do mountpoint -q "$ROOTFS/$d" || mount --bind /$d "$ROOTFS/$d"; done
    mountpoint -q "$ROOTFS/dev" || { mount --rbind /dev "$ROOTFS/dev"; mount --make-rslave "$ROOTFS/dev"; }
    mkdir -p "$ROOTFS/tmp/angora-paketler"
    cp "${DEBLER[@]}" ${EK[@]+"${EK[@]}"} "$ROOTFS/tmp/angora-paketler/"
    log "kök dosya sistemine kuruluyor: $ROOTFS"
    IC=(); for f in "${DEBLER[@]}" ${EK[@]+"${EK[@]}"}; do IC+=("/tmp/angora-paketler/$(basename "$f")"); done   # yollar chroot içinden
    # apt (dpkg -i değil): paketlere yeni eklenen bağımlılıklar (angora-oyun, kuzgun, earlyoom…) da kalıba girer
    chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8 apt-get install -y -q --allow-downgrades \
      -o Dpkg::Options::=--force-confold "${IC[@]}"
    chroot "$ROOTFS" dpkg-query -W 'angora*'
    coz; trap - EXIT
  fi
fi
[ "$CALISTI" = 1 ] || [ "$LISTE_DEGISTI" = 1 ] || [ "$DEGISTI" = 1 ] || { log "yapılacak iş yok"; }
[ "$DEGISTI" = 1 ] && "${RP[@]}" export
ek_dosyalar
"${RP[@]}" check >/dev/null
log "depo hazır: $DEPO"; for k in $TUM_AKISLAR; do "${RP[@]}" list "$k" | sed "s/^/  /"; done >&2
liste goster >&2

# ── ISO yayın klasörü ─────────────────────────────────────────────
if [ "$ISO_HAZIRLA" = 1 ]; then
  ISO=$(readlink -f "${ISO:-$KOK/out/angoraos-son.iso}")
  [ -f "$ISO" ] || { log "ISO yok: $ISO"; exit 1; }
  Y=$KOK/yayin/iso; rm -rf "$Y"; mkdir -p "$Y"
  AD=$(basename "$ISO")
  ln "$ISO" "$Y/$AD" 2>/dev/null || cp "$ISO" "$Y/$AD"
  ( cd "$Y" && sha256sum "$AD" > "$AD.sha256" && cp "$AD.sha256" SHA256SUMS )
  gpg --batch --yes --local-user "$PARMAK" --armor --detach-sign --output "$Y/SHA256SUMS.gpg" "$Y/SHA256SUMS"
  NO=$(echo "$AD" | sed -E 's/^angoraos-([0-9.]+)-mark([0-9]+)\.iso$/\1/'); MK=$(echo "$AD" | sed -E 's/^angoraos-[0-9.]+-mark([0-9]+)\.iso$/\1/')
  cat > "$Y/aynalar-surum.json" <<EOF
{
  "surum": { "no": "$NO", "mark": "Mark$MK", "dosya": "$AD", "bayt": $(stat -c %s "$ISO"), "sha256": "$(cut -d' ' -f1 "$Y/$AD.sha256")" },
  "kaynak": { "rsync": "", "http": "$URL/indir/iso/" },
  "imza": { "ozetler": "$URL/indir/iso/SHA256SUMS", "imza": "$URL/indir/iso/SHA256SUMS.gpg", "anahtar": "$URL/depo/angora-archive-keyring.asc", "parmak_izi": "$PARMAK" },
  "depo": { "url": "$URL/depo/", "kanallar": ["mark$MK", "kararli", "deneme"], "surumler": "$URL/depo/surumler.json" }
}
EOF
  log "ISO yayın klasörü hazır: $Y"; ls -la "$Y" >&2
  [ "$(liste durum "$NO")" = yok ] && log "HATIRLATMA: ISO yayımlanınca sürümü listeye açın: yayinla.sh --surum-ac $NO --not \"…\""
fi

# ── Sunucuya gönder (bu LXC'nin sunucuya anahtarı varsa; yoksa Windows'tan distro/build/yayinla.sh) ──
if [ "$YUKLE" = 1 ]; then
  if [ -z "$SUNUCU" ] || [ -z "$HEDEF" ] || [ -z "${YAYIN_HESABI:-}" ]; then
    log "yerel ayar eksik (YAYIN_SUNUCUSU, YAYIN_HESABI, YAYIN_KOKU): distro/build/yerel.conf.ornek dosyasını yerel.conf adıyla kopyalayıp doldurun"; exit 1
  elif ssh -o BatchMode=yes -o ConnectTimeout=8 "$SUNUCU" true 2>/dev/null; then
    rsync -a "$DEPO/pool/" "$SUNUCU:$HEDEF/depo/pool/"
    rsync -a --delete --exclude conf --exclude db "$DEPO/" "$SUNUCU:$HEDEF/depo/"
    [ "$ISO_HAZIRLA" = 1 ] && rsync -a "$KOK/yayin/iso/" "$SUNUCU:$HEDEF/indir/iso/"
    ssh "$SUNUCU" "chown -R $YAYIN_HESABI:$YAYIN_HESABI $HEDEF/depo $HEDEF/indir/iso 2>/dev/null; true"
    dogrula
  else
    log "bu LXC'den sunucuya bağlanılamıyor; Windows'tan gönderin: bash distro/build/yayinla.sh --yalniz-gonder"
  fi
fi
