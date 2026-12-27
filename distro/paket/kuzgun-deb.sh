#!/usr/bin/env bash
# Kuzgun CLI'yi AngoraOS için .deb paketine çevirir (derleme kapsayıcısında, trixie kök dosya sisteminde çalışır).
#   kuzgun-deb.sh <kuzgun-X.Y.Z-py3-none-any.whl> <ÇIKTI_DİZİNİ> [<KÖK_DOSYA_SİSTEMİ>]
# Paket: kuzgun (amd64) → /opt/kuzgun (kendi venv'i; bağımlılıklar PyPI'den, derleme anında sürümleri sabitlenir),
#   /usr/bin/kuzgun (sarmalayıcı), lisans: distro/paket/kuzgun/LISANS (ücretsiz kullanım; GPL değil).
# İstemci dışı modüller pakete girmez: Meydan sunucusu, geçit, üretim/ses/STT sunucuları, kişisel Kali MCP'si.
# venv, KÖK'ün Python'uyla kurulur (varsayılan /: derleme kapsayıcısının kendisi, Debian trixie; ABI kurulu sistemle
# aynı olmalı). KÖK / değilse chroot içinde kurulur (o kökte python3-venv ve ağ çözümlemesi gerekir).
set -euo pipefail
WHL="${1:?tekerlek (.whl) gerekli}"; OUT="${2:?çıktı dizini gerekli}"; R="${3:-/}"
kokte() { if [ "$R" = / ]; then /bin/sh -ec "$1"; else chroot "$R" /bin/sh -ec "$1"; fi; }
D="$(cd "$(dirname "$0")" && pwd)/kuzgun"
[ -f "$WHL" ] && [ -x "$R/usr/bin/python3" ] || { echo "kuzgun-deb: $WHL ya da $R/usr/bin/python3 yok" >&2; exit 2; }
V=$(basename "$WHL" | sed -n 's/^kuzgun-\([0-9][^-]*\)-.*/\1/p'); [ -n "$V" ] || { echo "kuzgun-deb: sürüm okunamadı" >&2; exit 2; }
PYV=$(kokte "python3 -c 'import sys; print(\"%d.%d\" % sys.version_info[:2])'")
[ -n "$PYV" ] || { echo "kuzgun-deb: Python sürümü okunamadı" >&2; exit 2; }
IS="$(mktemp -d)"; trap 'umount "$R/mnt/kuzgun-is" 2>/dev/null || true; rm -rf "$IS"' EXIT
mkdir -p "$OUT" "$IS/whl"
# 1) Tekerleği ayıkla: istemci dışı modüller çıkarılır, tekerlek yeniden paketlenir
( cd "$IS/whl" && python3 -m zipfile -e "$WHL" . )
rm -rf "$IS/whl/kuzgun/meydan" "$IS/whl/kuzgun/web/statik/meydan" 2>/dev/null || true
for m in gecit uretim_servis ses_sunucu stt_sunucu kali_mcp; do rm -f "$IS/whl/kuzgun/$m.py"; done
KAYIT=$(ls -d "$IS"/whl/kuzgun-*.dist-info)/RECORD
grep -v -E '^kuzgun/(meydan/|gecit\.py|uretim_servis\.py|ses_sunucu\.py|stt_sunucu\.py|kali_mcp\.py)' "$KAYIT" > "$KAYIT.yeni" && mv "$KAYIT.yeni" "$KAYIT"
find "$IS/whl" -name __pycache__ -prune -exec rm -rf {} +
mkdir -p "$IS/tekerlek"; ( cd "$IS/whl" && python3 -m zipfile -c "$IS/tekerlek/$(basename "$WHL")" . )
# 2) venv kök dosya sisteminde, /opt/kuzgun'da (paket içeriği oradan alınır, sonra kökten silinir)
mkdir -p "$R/mnt/kuzgun-is"; mount --bind "$IS/tekerlek" "$R/mnt/kuzgun-is"
rm -rf "$R/opt/kuzgun"
kokte "
  python3 -m venv /opt/kuzgun
  /opt/kuzgun/bin/pip install -q --no-cache-dir --disable-pip-version-check /mnt/kuzgun-is/$(basename "$WHL")
  /opt/kuzgun/bin/python -c 'import kuzgun.cli, kuzgun.llm, mcp, rich, prompt_toolkit'
  /opt/kuzgun/bin/pip freeze --disable-pip-version-check > /opt/kuzgun/SURUMLER.txt
  /opt/kuzgun/bin/pip uninstall -q -y pip
"
umount "$R/mnt/kuzgun-is"; rmdir "$R/mnt/kuzgun-is"
P="$IS/paket"; mkdir -p "$P/opt" "$P/usr/bin" "$P/usr/share/doc/kuzgun" "$P/DEBIAN"
mv "$R/opt/kuzgun" "$P/opt/kuzgun"
find "$P/opt/kuzgun" -name __pycache__ -prune -exec rm -rf {} +
install -m755 "$D/kuzgun" "$P/usr/bin/kuzgun"; sed -i 's/\r$//' "$P/usr/bin/kuzgun"
install -m644 "$D/LISANS" "$P/usr/share/doc/kuzgun/copyright"
cat > "$P/DEBIAN/control" <<KONTROL
Package: kuzgun
Version: $V
Architecture: amd64
Maintainer: Angora GNU/Linux <merhaba@angora.org.tr>
Installed-Size: $(du -sk "$P" | cut -f1)
Depends: python3 (>= $PYV), python3 (<< ${PYV%.*}.$(( ${PYV#*.} + 1 ))), python3-venv
Section: devel
Priority: optional
Homepage: https://kuzgun.nitrobyte.com.tr
Description: Kuzgun: Türkçe yapay zekâ ajanı (komut satırı)
 NitroByte'ın Türkçe konuşan yapay zekâ ajanı. Ücretsiz Kuzgun hesabıyla ya da
 kendi model sunucunuzla çalışır. Ücretsiz kullanım lisansı (GPL değil).
KONTROL
# py derlemesi kurulumda yapılır (paket boyutu ve yeniden üretilebilirlik)
cat > "$P/DEBIAN/postinst" <<'POST'
#!/bin/sh
set -e
/opt/kuzgun/bin/python -m compileall -q /opt/kuzgun/lib >/dev/null 2>&1 || true
POST
cat > "$P/DEBIAN/prerm" <<'PRE'
#!/bin/sh
set -e
find /opt/kuzgun -name __pycache__ -prune -exec rm -rf {} + 2>/dev/null || true
PRE
chmod 755 "$P/DEBIAN/postinst" "$P/DEBIAN/prerm"
dpkg-deb --root-owner-group -Zxz --build "$P" "$OUT/kuzgun_${V}_amd64.deb" >/dev/null
echo "$OUT/kuzgun_${V}_amd64.deb"
