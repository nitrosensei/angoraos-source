#!/usr/bin/env bash
# Memoji 3B varlıklarını üretir (derleme makinesinde; ISO'ya yalnız çıktılar girer).
#   Rain tabanlı (varsayılan, Mark 3): rain/rain_varlik.npz + rain/doku/ varsa rain_uret.py çalışır.
#     Bu girdiler bir kez rain_al.py ile Blender Studio "Rain" dosyasından çıkarılır (CC BY 4.0, LISANS-RAIN.txt):
#       blender -b rain_rig.blend --python rain_al.py -- rain/      (autoexec gerekmez)
#   Yoksa eski prosedürel üreteç uret.py çalışır.
# Çıktı: memoji3b.npz (angora/memoji3b.py'nin okuduğu paket), veri.js (QML parça listesi), sayilar.json, doku/*.png
# Gerekenler: blender (Python'unda numpy var)
# Kullanım: derle.sh [--aosuz]   (--aosuz: ortam kapanması pişirmeden hızlı deneme)
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
G="$(mktemp -d)"
trap 'rm -rf "$G"' EXIT
if [ -f "$D/rain/rain_varlik.npz" ]; then
    blender -b --python "$D/rain_uret.py" -- "$G" --rain "$D/rain/rain_varlik.npz" "$@" 2>&1 | grep -E "TAMAM|Error|Hata|Traceback|pişirilemedi|^  File|Exception" || true
else
    blender -b --python "$D/uret.py" -- "$G" "$@" 2>&1 | grep -E "TAMAM|Error|Hata|Traceback|pişirilemedi|^  File|Exception" || true
fi
[ -f "$G/memoji3b.npz" ] || { echo "HATA: paket üretilemedi"; exit 1; }
cp "$G/memoji3b.npz" "$G/veri.js" "$G/sayilar.json" "$D/"
if [ -d "$G/doku" ]; then rm -rf "$D/doku"; cp -r "$G/doku" "$D/doku"; fi
echo "Memoji 3B: npz $(du -h "$D/memoji3b.npz" | cut -f1), doku $(du -sh "$D/doku" 2>/dev/null | cut -f1)"
