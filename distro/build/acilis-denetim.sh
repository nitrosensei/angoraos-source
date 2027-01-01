#!/usr/bin/env bash
# Açılış menüsü kuralı (Emre, 30 Ara 2026 ve 1 Oca 2027): GRUB menüsü hiçbir AngoraOS ürününde kendiliğinden görünmez.
# İstisna: yanında başka işletim sistemi varsa ya da bir önceki açılış yarım kaldıysa. Esc her zaman açar.
# Logolu menü (gfxterm/tema) yasak: gerçek bilgisayarlarda GRUB'u çökertti (forum 65).
# ISO ve paket betikleri derlemeden önce çağırır; kural bozulursa derleme durur.
set -uo pipefail
K="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$K"; H=0
hata() { echo "HATA (açılış menüsü): $*" >&2; H=1; }
for f in distro/build/iso.sh distro/build/lxc/iso-yaz.sh distro/sunucu/iso-yaz.sh distro/vasak/iso/derle.sh distro/lite/iso/iso.cfg distro/lite/iso/kurulu.cfg; do
  [ -f "$f" ] || continue
  # Güvenli Önyükleme anlatım ekranı (işlev içinde) Türkçe harf için grafik yazı açabilir; menü açamaz
  g="$(grep -vE '^\s*#' "$f" | sed '/^function /,/^}/d')"
  grep -qE 'set timeout_style=hidden' <<<"$g" || hata "$f: menü gizli değil (timeout_style=hidden yok)"
  grep -qE 'terminal_output gfxterm|insmod (gfxterm|gfxmenu)|set theme=' <<<"$g" && hata "$f: logolu menü"
done
f=distro/sunucu/kur/angora-sunucu-kur; [ -f "$f" ] && grep -q 'GRUB_TIMEOUT_STYLE=menu' "$f" && hata "$f: menü gizli değil"
f=distro/sistem/kur-sistem.sh; grep -q 'GRUB_TIMEOUT_STYLE=hidden; GRUB_TIMEOUT=1' "$f" || hata "$f: kurulu sistemde menüyü gizleyen kural kayıp"
grep -q '^GRUB_TERMINAL_OUTPUT=console' "$f" || hata "$f: menü düz yazı değil"
[ $H = 0 ] && echo "açılış menüsü denetimi geçti"; exit $H
