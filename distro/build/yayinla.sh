#!/usr/bin/env bash
# AngoraOS güncelleme yayını — Windows (Git Bash) tek komut. LXC'nin sunucuya anahtarı yok; yayın bu makineden geçer.
#   1) kaynakları derleme kapsayıcısına gönder (/root/iso/repo; dene.sh, yenile.sh, yayinla.sh /root/iso/ altına da)
#   2) LXC'de paketle + imzalı depoya ekle (/root/iso/yayinla.sh --yuklemeden …)
#   3) depoyu https://angora.org.tr/depo/ altına yükle (yalnız eksik dosyalar; dizinler en son, neredeyse atomik)
#   4) yayındaki depoyu temiz bir apt ile doğrula (imza + paket listesi)
#
# Kullanım (depo kökünde):  bash distro/build/yayinla.sh [seçenekler]
#   --kanal deneme|kararli   (varsayılan deneme) kararli: kurulu tüm sistemlere gider
#   --terfi                  derlemeden, deneme'deki paketleri şimdiki sürümün akışına (markN) taşı ve yayınla
#   Sürüm akışları (docs/surum-politikasi.md) — bu seçenekler LXC'deki yayinla.sh'ya aynen geçer:
#   --surum X.Y [--kaynak DİZİN] [--derlemeden] [--tum-desteklenen] [--zorla]   eski sürüme yayın
#   --kopru X.Y              eski sürüme köprü güncellemesi (Yükselt kartı + sürüm kimliği)
#   --surum-ac [X.Y] [--not METİN] [--debian AD] [--ara-adim]   sürümü yayımla (önceki sürüme son destek günü)
#   --eol X.Y [TARİH]        son destek gününü ilan et
#   --gecis                  bir kerelik: kararli → markN düzenine geçiş (yayından önce bir kez)
#   --ek DEB...              LXC'deki ek .deb yolları (ör. /root/k/linux-image-…deb)
#   --iso [ISO]              ISO'yu da /indir/iso/ altına yükle (varsayılan /root/iso/out/angoraos-son.iso);
#                            sonunda web/src/indir/aynalar.json için alanları yazar. Sunucuda en yeni 2 ISO kalır.
#   --yalniz-gonder          derleme yok: LXC'deki hazır depoyu (ve --iso ile ISO klasörünü) gönder
#   --esitleme-yok           kaynakları LXC'ye göndermeden derle
set -euo pipefail
# Sunucu adresleri depoda durmaz: distro/build/yerel.conf (örnek: yerel.conf.ornek) ya da aynı adlı ortam değişkenleri.
YEREL_AYAR="$(dirname "$0")/yerel.conf"; [ -f "$YEREL_AYAR" ] && . "$YEREL_AYAR"
for d in DERLEME_SUNUCUSU DERLEME_KAPSAYICISI YAYIN_SUNUCUSU YAYIN_HESABI YAYIN_KOKU; do
  [ -n "${!d:-}" ] || { echo "Yerel ayar eksik: $d. distro/build/yerel.conf.ornek dosyasını yerel.conf adıyla kopyalayıp doldurun (ya da $d ortam değişkenini verin)." >&2; exit 1; }
done
PVE=$DERLEME_SUNUCUSU; CT=$DERLEME_KAPSAYICISI
SUNUCU=$YAYIN_SUNUCUSU; HEDEF=$YAYIN_KOKU
KOK="$(cd "$(dirname "$0")/../.." && pwd)"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=30)
lxc() { "${SSH[@]}" "$PVE" "pct exec $CT -- $*"; }
lxcq() { "${SSH[@]}" "$PVE" "pct exec $CT -- $(printf "%q " "$@")"; }   # boşluklu bağımsız değişkenler (--not "…") bozulmadan
sunucu() { "${SSH[@]}" "$SUNUCU" "$@" 2>/dev/null; }   # sunucunun "post-quantum" uyarısı gizlenir
log() { printf '\n== %s\n' "$*"; }
export LC_ALL=C

ARGS=(); EKLER=(); ISO=0; ISO_YOL=""; YALNIZ=0; ESITLE=1
while [ $# -gt 0 ]; do
  case "$1" in
    --kanal) ARGS+=(--kanal "$2"); shift ;;
    --terfi) ARGS+=(--terfi) ;;
    --surum|--kaynak|--kopru|--not|--debian) ARGS+=("$1" "$2"); shift ;;
    --derlemeden|--tum-desteklenen|--zorla|--ara-adim|--gecis) ARGS+=("$1") ;;
    --surum-ac|--eol) ARGS+=("$1"); while [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; do ARGS+=("$2"); shift; done ;;
    --ek) while [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; do EKLER+=("$2"); shift; done ;;
    --iso) ISO=1; if [ -n "${2:-}" ] && [ "${2#--}" = "$2" ]; then ISO_YOL="$2"; shift; fi ;;
    --yalniz-gonder) YALNIZ=1 ;;
    --esitleme-yok) ESITLE=0 ;;
    *) echo "bilinmeyen seçenek: $1" >&2; exit 2 ;;
  esac
  shift
done
[ "$ISO" = 1 ] && ARGS+=(--iso ${ISO_YOL:+"$ISO_YOL"})
[ ${#EKLER[@]} -gt 0 ] && ARGS+=(--ek "${EKLER[@]}")

# ── 1) Kaynaklar → LXC ────────────────────────────────────────────
if [ "$YALNIZ" = 0 ] && [ "$ESITLE" = 1 ]; then
  log "Kaynaklar LXC $CT'ye gönderiliyor"
  ( cd "$KOK" && tar --exclude=__pycache__ --exclude=node_modules -cf - LICENSE desktop distro branding/logo ) |
    "${SSH[@]}" "$PVE" "pct exec $CT -- tar --no-same-owner -C /root/iso/repo -xf -"
  lxc cp /root/iso/repo/distro/build/lxc/dene.sh /root/iso/repo/distro/build/lxc/yenile.sh \
         /root/iso/repo/distro/build/lxc/yayinla.sh /root/iso/repo/distro/build/lxc/surumler.py /root/iso/
fi

# ── 2) LXC'de paketle / imzala ────────────────────────────────────
if [ "$YALNIZ" = 0 ]; then
  log "Paketler hazırlanıyor (LXC)"
  lxcq bash /root/iso/yayinla.sh --yuklemeden "${ARGS[@]}"
elif [ "$ISO" = 1 ]; then
  lxc bash /root/iso/yayinla.sh --yuklemeden --tazele >/dev/null 2>&1 || true   # depo dosyalarını tazele (derleme/terfi yok)
  lxc bash /root/iso/yayinla.sh --yuklemeden --iso ${ISO_YOL:+"$ISO_YOL"} 2>&1 | tail -3 || true
fi

# ── 3) Depo → angora.org.tr/depo/ ─────────────────────────────────
log "Depo sunucuya yükleniyor"
sunucu "mkdir -p $HEDEF/depo"
YEREL=$(lxc "find /root/iso/depo/pool -type f -printf '%P %s\n'" | sort)
UZAK=$(sunucu "cd $HEDEF/depo && find pool -type f -printf '%P %s\n' 2>/dev/null" | sort || true)
EKSIK=$(comm -23 <(printf '%s\n' "$YEREL") <(printf '%s\n' "$UZAK") | cut -d' ' -f1 | sed '/^$/d')
if [ -n "$EKSIK" ]; then
  echo "$(printf '%s\n' "$EKSIK" | wc -l) yeni dosya gönderiliyor"
  printf '%s\n' "$EKSIK" | sed 's|^|pool/|' |
    "${SSH[@]}" "$PVE" "pct exec $CT -- tar -C /root/iso/depo -cf - -T -" |
    "${SSH[@]}" "$SUNUCU" "tar -C $HEDEF/depo -xf -" 2>/dev/null
fi
# Dizinler (InRelease, Packages) yeni dosyalar yerindeyken ve tek hamlede değişir
"${SSH[@]}" "$PVE" "pct exec $CT -- tar -C /root/iso/depo -cf - dists izler angora-archive-keyring.asc angora-archive-keyring.gpg .htaccess surumler.json surumler.json.asc" |
  "${SSH[@]}" "$SUNUCU" "set -e; cd $HEDEF/depo; rm -rf .yeni .eski; mkdir .yeni; tar -C .yeni -xf -;
    [ -d dists ] && mv dists .eski || true; mv .yeni/dists dists; cp -a .yeni/. ./; rm -rf .yeni .eski" 2>/dev/null
# Artık başvurulmayan eski dosyalar
SIL=$(comm -13 <(printf '%s\n' "$YEREL" | cut -d' ' -f1 | sort) <(printf '%s\n' "$UZAK" | cut -d' ' -f1 | sort) | sed '/^$/d')
if [ -n "$SIL" ]; then
  echo "$(printf '%s\n' "$SIL" | wc -l) eski dosya siliniyor"
  printf '%s\n' "$SIL" | sunucu "cd $HEDEF/depo/pool && xargs -r rm -f -- && find . -mindepth 1 -type d -empty -delete"
fi
sunucu "chown -R $YAYIN_HESABI:$YAYIN_HESABI $HEDEF/depo && find $HEDEF/depo -type d -exec chmod 755 {} + && find $HEDEF/depo -type f -exec chmod 644 {} +"

# ── ISO → angora.org.tr/indir/iso/ ────────────────────────────────
if [ "$ISO" = 1 ]; then
  log "ISO sunucuya yükleniyor (birkaç GB; ağ hızına göre uzun sürebilir)"
  "${SSH[@]}" "$PVE" "pct exec $CT -- tar -C /root/iso/yayin/iso -cf - ." |
    "${SSH[@]}" "$SUNUCU" "set -e; D=$HEDEF/indir/iso; mkdir -p \$D/.yeni; tar -C \$D/.yeni -xf -;
      for f in \$D/.yeni/*.iso; do mv -f \"\$f\" \$D/; done; mv -f \$D/.yeni/* \$D/; rm -rf \$D/.yeni
      cd \$D; ls angoraos-*.iso | sort -V | head -n -2 | while read -r e; do rm -f \"\$e\" \"\$e.sha256\"; done
      printf 'Options +Indexes\nIndexOptions FancyIndexing NameWidth=* Charset=UTF-8\n' > .htaccess
      chown -R $YAYIN_HESABI:$YAYIN_HESABI \$D; chmod 755 \$D; find \$D -type f -exec chmod 644 {} +" 2>/dev/null
fi

# ── 4) Doğrulama ──────────────────────────────────────────────────
log "Doğrulama"
curl -fsS -o /dev/null -w "InRelease (kararli): HTTP %{http_code}, %{size_download} bayt\n" https://angora.org.tr/depo/dists/kararli/InRelease
curl -fsS -o /dev/null -w "InRelease (deneme):  HTTP %{http_code}, %{size_download} bayt\n" https://angora.org.tr/depo/dists/deneme/InRelease
curl -fsS -o /dev/null -w "surumler.json:       HTTP %{http_code}, %{size_download} bayt\n" https://angora.org.tr/depo/surumler.json || echo "surumler.json: yayında yok (geçişten önce normal)"
lxc bash /root/iso/yayinla.sh --dogrula
if [ "$ISO" = 1 ]; then
  curl -fsSI "https://angora.org.tr/indir/iso/SHA256SUMS" | head -1
  log "web/src/indir/aynalar.json için alanlar (surum + kaynak; site yayınında güncelleyin)"
  lxc cat /root/iso/yayin/iso/aynalar-surum.json
fi
log "Yayın tamam: https://angora.org.tr/depo/"
