#!/usr/bin/env bash
# Doğal konuşma sesi modelini (Supertonic 3) bir kök dizine koyar: /usr/share/angora/ses + lisans. Motor: desktop/bin/angora-ses.
#   kur-ses.sh <KÖK> [MODELLER]
set -euo pipefail
R="${1:?kök dizin gerekli}"
M="${2:-/root/iso/modeller}/ses"
[ -f "$M/onnx/vector_estimator.onnx" ] || { echo "kur-ses.sh: $M yok (indir.sh)" >&2; exit 1; }
S="$R/usr/share/angora/ses"
mkdir -p "$S/onnx" "$S/voice_styles" "$R/usr/share/doc/angora"
install -m644 "$M"/onnx/* "$S/onnx/"
install -m644 "$M"/voice_styles/*.json "$S/voice_styles/"
{
  cat <<'L'
AngoraOS doğal konuşma sesi: Supertonic 3
=========================================

Model ve sesler: Supertone Inc., https://huggingface.co/Supertone/supertonic-3 (değiştirilmeden dağıtılır)
Lisans         : OpenRAIL-M (aşağıda tam metin). Modeli kullanan ya da yeniden dağıtan herkes, lisansın Ek A
                 (Attachment A) bölümündeki kullanım kısıtlarına uymak ve bu lisansın bir kopyasını vermek zorundadır.
                 Örneğin modelle yasa dışı işler yapılamaz, başkasına zarar verecek yanlış bilgi üretilemez.
Çıkarım kodu   : desktop/bin/angora-ses, Supertonic'in py/helper.py örneğinden uyarlanmıştır (MIT, en altta).

----------------------------------------------------------------

L
  cat "$M/LICENSE"
  printf '\n----------------------------------------------------------------\n\n'
  cat "$M/LICENSE-kod"
} > "$R/usr/share/doc/angora/LISANS-supertonic.txt"
cp "$R/usr/share/doc/angora/LISANS-supertonic.txt" "$S/LISANS.txt"
chmod 644 "$S/LISANS.txt" "$R/usr/share/doc/angora/LISANS-supertonic.txt"
