#!/usr/bin/env bash
# Dikte / Canlı Altyazı motorunu (whisper.cpp) ve doğal Türkçe sesi (Piper) bir kök dosya sistemine kurar.
# Büyük whisper modelleri BURADA KURULMAZ (squashfs 4 GiB sınırı): ISO'da /live/modeller/ altında durur
# (iso-modeller.sh), kurulumda angora-kur hedef diske kopyalar; ISO'suz kurulumlar için angora-dikte-model paketi.
#
#   kur.sh <KÖK> [MODELLER]        (MODELLER varsayılan /root/iso/modeller; önce indir.sh ve derle-whisper.sh)
#   kur.sh --paket <KÖK> [MODELLER] yalnız dosyaları koy, speech-dispatcher ayarına dokunma (paketle.sh için)
set -euo pipefail
PAKET=0
[ "${1:-}" = "--paket" ] && { PAKET=1; shift; }
R="${1:?kök dizin gerekli}"
M="${2:-/root/iso/modeller}"
[ -x "$M/dikte-ikili/whisper-cli" ] || { echo "modeller/kur.sh: $M/dikte-ikili yok (derle-whisper.sh)" >&2; exit 1; }

# ── whisper.cpp ikilileri + VAD modeli ────────────────────────────
D="$R/usr/lib/angora/dikte"
mkdir -p "$D/modeller"
find "$D" -maxdepth 1 \( -name 'lib*.so*' -o -name 'whisper-*' \) -delete
cp -a "$M"/dikte-ikili/. "$D/"
install -m644 "$M/whisper/ggml-silero-v6.2.0.bin" "$D/"
rm -f "$D/model.bin"     # eski tek model düzeni
# Uyandırma sözcüğü doğrulaması (angora/dikte.py: KUCUK)
install -m644 "$M/whisper/ggml-small-q5_1.bin" "$D/"

# ── Piper (piper1-gpl) + Türkçe ses ───────────────────────────────
P="$R/usr/lib/angora/piper"
rm -rf "$P"; mkdir -p "$P"
python3 -I -m zipfile -e "$M"/piper/piper_tts-*.whl "$P/"
# Yalnız İbranice sesler için olan model (21 MB) ve eğitim araçları gerekmez (Türkçe ses espeak-ng sesbirimlerini kullanır)
rm -rf "$P/piper/hebrew" "$P/piper/train"
find "$P" -name '*.so' -exec chmod 755 {} +
chmod -R go+rX "$P"
S="$R/usr/share/angora/piper"
rm -rf "$S"; mkdir -p "$S"
install -m644 "$M"/piper/tr_TR-*.onnx "$M"/piper/tr_TR-*.onnx.json "$S/"
echo tr_TR-dfki-medium > "$S/varsayilan"
# Sesin lisansı ve atfı (CC BY-NC-SA 4.0: atıf, TİCARİ OLMAYAN kullanım, aynı lisansla paylaşım). Lisans metni ve kaynak
# bilgisi sesle birlikte dağıtılır: /usr/share/doc/angora/ (Ayarlar → Hakkında → Yasal buraya gösterir) ve sesin yanında.
BU="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$R/usr/share/doc/angora"
{
  cat <<'LISANS'
AngoraOS doğal Türkçe ses: tr_TR-dfki-medium (Piper ses modeli)
================================================================

Ses modeli : tr_TR-dfki-medium (tek konuşmacı, orta kalite, 22.050 Hz)
Kaynak     : Piper sesleri — https://huggingface.co/rhasspy/piper-voices (tr/tr_TR/dfki/medium)
Eğitim verisi: DFKI (Alman Yapay Zekâ Araştırma Merkezi) / MaryTTS "dfki-ot" Türkçe ses verisi
             https://github.com/marytts/dfki-ot-data/
Lisans     : Creative Commons Atıf-GayriTicari-AynıLisanslaPaylaş 4.0 Uluslararası (CC BY-NC-SA 4.0)
             https://creativecommons.org/licenses/by-nc-sa/4.0/
Değişiklik : Ses dosyası değiştirilmeden dağıtılır.

Bu ses TİCARİ OLMAYAN kullanım içindir. AngoraOS ücretsizdir ve kâr amacı gütmez; sesi ticari bir üründe ya da
hizmette kullanmak isteyenler başka bir ses seçmelidir. Sesi yeniden dağıtan, atfı korumalı ve aynı lisansı
kullanmalıdır.

Dosyalar: /usr/share/angora/piper/tr_TR-dfki-medium.onnx, tr_TR-dfki-medium.onnx.json
Ses motoru Piper (piper1-gpl, GPL-3.0) ayrı lisanslıdır: /usr/lib/angora/piper/piper_tts-*.dist-info/

Lisansın tam metni (İngilizce, resmi):
----------------------------------------------------------------

LISANS
  cat "$BU/lisans/CC-BY-NC-SA-4.0.txt"
} > "$R/usr/share/doc/angora/LISANS-PIPER-SES.txt"
chmod 644 "$R/usr/share/doc/angora/LISANS-PIPER-SES.txt"
install -m644 "$R/usr/share/doc/angora/LISANS-PIPER-SES.txt" "$S/LISANS.txt"
mkdir -p "$R/etc/speech-dispatcher/modules"
cat > "$R/etc/speech-dispatcher/modules/angora-piper.conf" <<'EOF'
# AngoraOS doğal Türkçe ses (Piper). Ses modeli angora-piper hizmetinde bir kez yüklenir; burası yalnız metni iletir.
# Piper çalışmazsa angora-piper espeak-ng ile konuşur.
Debug 0
GenericExecuteSynth "printf %s \'$DATA\' | /usr/lib/angora/angora-piper soyle --hiz $RATE"
GenericCmdDependency "pw-play"
GenericMaxChunkLength 4000
GenericDelimiters ""
GenericRateAdd 100
GenericRateMultiply 100
GenericRateForceInteger 1
GenericLanguage "tr" "tr" "utf-8"
AddVoice "tr" "MALE1" "tr_TR-dfki-medium"
DefaultVoice "tr_TR-dfki-medium"
EOF
install -Dm644 "$M/dikte-ikili/LICENSE-whisper.cpp" "$R/usr/share/doc/angora/LISANS-whisper.cpp.txt"

# ── Vosk: Kuzgun Asistan'ın uyandırma sözcüğü (angora_asistan/vosk_kitaplik.py ctypes ile çağırır) ──
GECICI="$(mktemp -d)"; trap 'rm -rf "$GECICI"' EXIT
python3 -I -m zipfile -e "$M"/vosk/vosk-*.whl "$GECICI/kitaplik"
python3 -I -m zipfile -e "$M"/vosk/vosk-model-small-tr-0.3.zip "$GECICI/model"
install -Dm755 "$GECICI/kitaplik/vosk/libvosk.so" "$R/usr/lib/angora/vosk/libvosk.so"
V="$R/usr/share/angora/asistan/vosk-tr"
rm -rf "$V"; mkdir -p "$(dirname "$V")"
cp -r "$GECICI/model/vosk-model-small-tr-0.3" "$V"
chmod -R u=rwX,go=rX "$V"
cat > "$R/usr/share/doc/angora/LISANS-vosk.txt" <<'EOF'
Vosk 0.3.45 (libvosk.so), Alpha Cephei Inc., https://github.com/alphacep/vosk-api
vosk-model-small-tr-0.3 (Türkçe model), Alpha Cephei Inc., https://alphacephei.com/vosk/models
İkisi de Apache Lisansı 2.0 ile, değiştirilmeden dağıtılır. Lisansın tam metni: /usr/share/common-licenses/Apache-2.0
EOF

[ "$PAKET" = 1 ] && exit 0
# ── speech-dispatcher: Piper varsayılan, espeak-ng yedek (desktop/kur.sh ile aynı kural) ──
SPD="$R/etc/speech-dispatcher/speechd.conf"
if [ -f "$SPD" ]; then
  grep -q '^AddModule "espeak-ng"' "$SPD" || echo 'AddModule "espeak-ng" "sd_espeak-ng" "espeak-ng.conf"' >> "$SPD"
  grep -q '^AddModule "angora-piper"' "$SPD" || echo 'AddModule "angora-piper" "sd_generic" "angora-piper.conf"' >> "$SPD"
  sed -i -E 's/^#?[[:space:]]*DefaultModule[[:space:]].*/DefaultModule angora-piper/' "$SPD"
fi
echo "modeller/kur.sh: $(du -sh "$D" | cut -f1) dikte, $(du -sh "$P" | cut -f1) piper, $(du -sh "$S" | cut -f1) ses → $R"
