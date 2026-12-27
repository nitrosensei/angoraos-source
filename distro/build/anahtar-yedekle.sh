#!/bin/bash
# AngoraOS imza anahtarlarını (güncelleme deposu + ağdan kurtarma) parolayla şifreli yedekler.
# Parolayı yalnız kullanıcı girer; hiçbir yere kaydedilmez. Unutulursa yedek açılamaz.
# Çıktı: D:\AngoraOS Anahtar\  ve takılı her USB belleğin kökündeki "AngoraOS Anahtar" klasörü.
set -e
# Derleme makinesinin adresi depoda durmaz: distro/build/yerel.conf (örnek: yerel.conf.ornek) ya da ortam değişkenleri.
YEREL_AYAR="$(dirname "$0")/yerel.conf"; [ -f "$YEREL_AYAR" ] && . "$YEREL_AYAR"
if [ -z "${DERLEME_SUNUCUSU:-}" ] || [ -z "${DERLEME_KAPSAYICISI:-}" ]; then
  echo "  Yerel ayar eksik: DERLEME_SUNUCUSU / DERLEME_KAPSAYICISI. distro/build/yerel.conf.ornek dosyasını"
  echo "  yerel.conf adıyla kopyalayıp doldurun."
  read -rp "  Kapatmak için Enter..."; exit 1
fi
TARIH=$(date +%Y-%m-%d)
AD="angora-anahtarlar-$TARIH.tar.gpg"
GECICI=$(mktemp -d)
trap 'rm -rf "$GECICI"' EXIT

echo
echo "  AngoraOS anahtar yedeği"
echo "  ───────────────────────"
echo "  Güncellemeleri ve kurtarma dosyalarını imzalayan anahtarlar derleme makinesinden alınıyor..."
ssh -o BatchMode=yes "$DERLEME_SUNUCUSU" "pct exec $DERLEME_KAPSAYICISI -- tar -C /root/iso -cf - imza anahtar" > "$GECICI/a.tar"
[ -s "$GECICI/a.tar" ] || { echo "  Anahtarlar alınamadı. Derleme makinesi açık mı?"; read -rp "  Kapatmak için Enter..."; exit 1; }

echo
echo "  Şimdi yedek için bir parola belirleyin (iki kez sorulacak)."
echo "  Bu parolayı bir yere yazın: unutulursa yedek AÇILAMAZ."
echo
gpg --batch --yes --pinentry-mode loopback --symmetric --cipher-algo AES256 \
    --passphrase-fd 3 -o "$GECICI/$AD" "$GECICI/a.tar" 3< <(
  while :; do
    read -rsp "  Parola: " p1 </dev/tty; echo >/dev/tty
    read -rsp "  Parola (tekrar): " p2 </dev/tty; echo >/dev/tty
    if [ ${#p1} -lt 10 ]; then echo "  En az 10 karakter olsun." >/dev/tty; continue; fi
    [ "$p1" = "$p2" ] && { printf '%s\n' "$p1"; break; }
    echo "  Parolalar aynı değil, tekrar deneyin." >/dev/tty
  done)

kaydet() { mkdir -p "$1" && cp "$GECICI/$AD" "$1/" && cp "$(dirname "$0")/anahtar-yedekle-OKU.txt" "$1/OKU.txt" 2>/dev/null; echo "  ✓ $1\\$AD"; }
echo
kaydet "/d/AngoraOS Anahtar"
# Takılı USB bellekler (çıkarılabilir sürücüler)
for h in $(powershell.exe -NoProfile -Command "(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=2').DeviceID" 2>/dev/null | tr -d '\r:'); do
  kaydet "/$(echo "$h" | tr 'A-Z' 'a-z')/AngoraOS Anahtar"
done
echo
echo "  Bitti. Takılı USB bellek yoksa yalnız D: diskine kaydedildi; bir USB takıp bu dosyayı yeniden çalıştırabilirsiniz."
read -rp "  Kapatmak için Enter..."
