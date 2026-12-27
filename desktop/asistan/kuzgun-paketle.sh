#!/usr/bin/env bash
# Kuzgun'u iki Debian paketine böler (Kuzgun deposuna dokunmaz, yalnız okur):
#   python3-kuzgun  çekirdek kitaplık (/usr/lib/python3/dist-packages/kuzgun), bağımlılık: python3-httpx
#                   Kuzgun Asistan bunu "Recommends" eder; yoksa yerleşik istemciyle çalışır.
#   kuzgun          CLI (/usr/bin/kuzgun); python3-kuzgun'a ve CLI bağımlılıklarına bağlı. Asistandan AYRI ürün.
# Tek kopya: iki ürün aynı çekirdeği paylaşır, sürüm ayrışması olmaz.
#
#   KUZGUN_LISANS=<SPDX> [KUZGUN_LISANS_DOSYASI=<yol>] kuzgun-paketle.sh <KUZGUN_DEPOSU> <ÇIKTI_DİZİNİ>
# Kuzgun'un lisansı henüz seçilmedi: KUZGUN_LISANS verilmeden paket ÜRETİLMEZ (dağıtılamaz).
set -euo pipefail
KZ="${1:?Kuzgun deposu gerekli}"; OUT="${2:?çıktı dizini gerekli}"
LIS="${KUZGUN_LISANS:-}"
if [ -z "$LIS" ]; then
  echo "kuzgun-paketle: Kuzgun'un lisansı seçilmedi (KUZGUN_LISANS boş); paket üretilmedi." >&2
  exit 2
fi
[ -f "$KZ/pyproject.toml" ] && [ -d "$KZ/kuzgun" ] || { echo "kuzgun-paketle: $KZ bir Kuzgun deposu değil" >&2; exit 1; }
V=$(sed -n 's/^version *= *"\(.*\)"/\1/p' "$KZ/pyproject.toml" | head -1)
BAKIM="${BAKIM:-AngoraOS <paket@angoraos.org>}"
IS="$(mktemp -d)"; trap 'rm -rf "$IS"' EXIT
mkdir -p "$OUT"

deb() {  # deb AD BAĞIMLILIK KISA UZUN
  local ad="$1" kok="$IS/$1"
  mkdir -p "$kok/DEBIAN" "$kok/usr/share/doc/$ad"
  if [ -n "${KUZGUN_LISANS_DOSYASI:-}" ]; then install -m644 "$KUZGUN_LISANS_DOSYASI" "$kok/usr/share/doc/$ad/copyright"
  else printf 'Kuzgun\nLisans: %s\n' "$LIS" > "$kok/usr/share/doc/$ad/copyright"; fi
  find "$kok" -name __pycache__ -prune -exec rm -rf {} +
  chmod -R u+rwX,go+rX,go-w "$kok"
  {
    echo "Package: $ad"; echo "Version: $V"; echo "Architecture: all"; echo "Maintainer: $BAKIM"
    echo "Installed-Size: $(du -sk --exclude=DEBIAN "$kok" | cut -f1)"
    echo "Depends: $2"; echo "Section: python"; echo "Priority: optional"
    echo "Description: $3"; echo " $4"
  } > "$kok/DEBIAN/control"
  dpkg-deb --root-owner-group -Zxz --build "$kok" "$OUT/${ad}_${V}_all.deb" >/dev/null
  echo "$OUT/${ad}_${V}_all.deb"
}

# python3-kuzgun: yalnız kitaplık (CLI girişi yok)
mkdir -p "$IS/python3-kuzgun/usr/lib/python3/dist-packages"
cp -r "$KZ/kuzgun" "$IS/python3-kuzgun/usr/lib/python3/dist-packages/kuzgun"
deb python3-kuzgun "python3 (>= 3.11), python3-httpx" \
  "Kuzgun yapay zekâ ajanının çekirdek kitaplığı" \
  "OpenAI uyumlu sunucularla akışlı, araç çağırmalı sohbet. Kuzgun CLI ve Kuzgun Asistan tarafından kullanılır."

# kuzgun: CLI
mkdir -p "$IS/kuzgun/usr/bin"
cat > "$IS/kuzgun/usr/bin/kuzgun" <<'EOF'
#!/usr/bin/python3
import sys
from kuzgun.cli import main
sys.exit(main())
EOF
chmod 755 "$IS/kuzgun/usr/bin/kuzgun"
deb kuzgun "python3-kuzgun (= $V), python3-rich, python3-prompt-toolkit, python3-html2text, python3-starlette, python3-uvicorn, python3-websockets, python3-mcp" \
  "Türkçe konuşan yapay zekâ yazılım ajanı (komut satırı)" \
  "Yerelde ya da ağdaki bir model sunucusuyla çalışan Kuzgun komut satırı ajanı."
