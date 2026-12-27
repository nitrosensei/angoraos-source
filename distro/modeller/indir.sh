#!/usr/bin/env bash
# Dikte / Canlı Altyazı (whisper.cpp) ve doğal Türkçe ses (piper) dosyalarını resmi kaynaklardan indirir ve
# liste.txt'teki özetlere karşı doğrular. Yarım kalan indirme kaldığı yerden sürer; doğrulanmış dosya yeniden
# indirilmez. Modeller git deposuna girmez.
#
#   indir.sh [HEDEF]          (varsayılan /root/iso/modeller)
#   indir.sh --dogrula [HEDEF] yalnız doğrula, indirme yapma
set -euo pipefail
DOGRULA_YALNIZ=0
[ "${1:-}" = "--dogrula" ] && { DOGRULA_YALNIZ=1; shift; }
HEDEF="${1:-/root/iso/modeller}"
LISTE="$(cd "$(dirname "$0")" && pwd)/liste.txt"
log() { echo "indir: $*" >&2; }

dogrula() {  # dogrula DOSYA DOĞRULAMA → 0 uyar
  local f="$1" d="$2" tur="${2%%:*}" deger="${2#*:}" h
  [ -f "$f" ] || return 1
  case "$tur" in
    sha256) [ "$deger" = SABITLENECEK ] && return 0
            h=$(sha256sum "$f" | cut -d' ' -f1) ;;
    gitsha1) h=$( { printf 'blob %s\0' "$(stat -c %s "$f")"; cat "$f"; } | sha1sum | cut -d' ' -f1) ;;
    *) log "bilinmeyen doğrulama türü: $d"; return 1 ;;
  esac
  [ "$h" = "$deger" ]
}

HATA=0
while read -r dosya ozet boy adres; do
  case "$dosya" in ''|'#'*) continue ;; esac
  yol="$HEDEF/$dosya"
  mkdir -p "$(dirname "$yol")"
  if dogrula "$yol" "$ozet" && [ "$boy" = 0 -o "$(stat -c %s "$yol" 2>/dev/null)" = "$boy" ]; then
    [ "${ozet#sha256:}" = SABITLENECEK ] && log "$dosya: özet henüz sabitlenmedi → sha256 $(sha256sum "$yol" | cut -d' ' -f1)"
    log "$dosya tamam"; continue
  fi
  if [ "$DOGRULA_YALNIZ" = 1 ]; then log "$dosya YOK ya da BOZUK"; HATA=1; continue; fi
  log "$dosya indiriliyor ($((boy / 1048576)) MB)"
  # -C - : yarım kalan dosyayı sürdür; doğrulama tutmazsa bir kez sıfırdan dene
  for deneme in 1 2; do
    curl -fL --retry 5 --retry-delay 5 -C - -o "$yol.part" "$adres" || curl -fL --retry 5 -o "$yol.part" "$adres"
    if dogrula "$yol.part" "$ozet"; then mv -f "$yol.part" "$yol"; break; fi
    log "$dosya özet tutmadı (deneme $deneme)"; rm -f "$yol.part"
  done
  if [ -f "$yol" ] && dogrula "$yol" "$ozet"; then log "$dosya doğrulandı"; else log "$dosya DOĞRULANAMADI"; HATA=1; fi
done < "$LISTE"
exit $HATA
