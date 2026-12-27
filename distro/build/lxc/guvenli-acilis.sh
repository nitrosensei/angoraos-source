#!/bin/bash
# AngoraOS Güvenli Önyükleme (Secure Boot) — derleme kapsayıcısı. Secure Boot ve BitLocker açık kalır, hiçbir şey kapatılmaz.
#
# Zincir: bilgisayar (Microsoft anahtarı) → shim (Debian, Microsoft imzalı) → GRUB (Debian imzalı)
#         → Mark6 çekirdeği (AngoraOS anahtarıyla imzalı) → modüller (çekirdeğin kendi anahtarı / NVIDIA: AngoraOS)
# AngoraOS anahtarı bilgisayara bir kez kaydedilir (MOK): kurulum belleğinin ilk açılışında GRUB, imza tanınmazsa
# anahtar kayıt ekranını (MokManager) açar. Kayıt bilgisayarın kendi belleğinde durur; Windows etkilenmez.
#
#   guvenli-acilis.sh anahtar          anahtar yoksa üretir (gizli anahtar: /root/iso/anahtar/guvenli-acilis; YEDEKLE)
#   guvenli-acilis.sh cekirdek DEB     çekirdek paketindeki vmlinuz'u imzalar → revizyonu bir artmış .deb (aynı dizin)
#   guvenli-acilis.sh moduller KÖK     KÖK/lib/modules/*/updates altındaki ağaç dışı modülleri (NVIDIA) imzalar
#   guvenli-acilis.sh imza-ekleri KÖK ÇIKTI   aynı modüllerin yalnız imza eki (ÇIKTI/<imzasız içeriğin sha256'sı>.imza);
#                                      kurulu sistemlere paketle gider (angora-donanim nvidia-imza). KÖK değişmez
#   guvenli-acilis.sh vmlinuz DOSYA    tek bir çekirdek dosyasını yerinde imzalar (zaten imzalıysa dokunmaz)
#   guvenli-acilis.sh windows ÇIKTI    angora-windows.efi'yi derler ve imzalar (distro/sistem/efi/angora-windows.c)
#   guvenli-acilis.sh efi W [IMG]      USB açılış bölümü (IMG, öntanımlı /root/iso/out/efi-sb.img) + W/.disk/info
set -euo pipefail
A=/root/iso/anahtar/guvenli-acilis
KEY=$A/angora-sb.key; CRT=$A/angora-sb.crt; DER=$A/angora-sb.der
DEPO="$(cd "$(dirname "$0")/../../.." && pwd)"
SHIM=/usr/lib/shim
GRUBS=/usr/lib/grub/x86_64-efi-signed
log() { echo "guvenli-acilis: $*" >&2; }

gerekli() {
  [ -f "$KEY" ] && [ -f "$CRT" ] && [ -f "$DER" ] || { log "anahtar yok: önce '$0 anahtar'"; exit 1; }
  command -v sbsign >/dev/null || apt-get install -y -qq sbsigntool >/dev/null
}

anahtar() {
  if [ -f "$KEY" ]; then log "anahtar zaten var: $CRT"; openssl x509 -in "$CRT" -noout -subject -enddate; return; fi
  install -d -m700 "$A"
  openssl req -new -x509 -newkey rsa:2048 -sha256 -nodes -days 36500 -keyout "$KEY" -out "$CRT" \
    -subj "/O=AngoraOS/CN=AngoraOS Guvenli Onyukleme 2026/" 2>/dev/null
  # Kısıtlama eklenmez (Debian DKMS anahtarlarıyla aynı biçim): anahtar kullanımı yalnız "dijital imza" olan
  # sertifikayı shim kendi kendini imzalamış kök olarak kabul etmedi ("bad shim signature", 2026-11-13 denemesi).
  openssl x509 -in "$CRT" -outform DER -out "$DER"
  chmod 600 "$KEY"
  log "yeni anahtar: $CRT (gizli anahtarı yedekleyin: $KEY)"
  openssl x509 -in "$DER" -inform DER -noout -fingerprint -sha256
}

vmlinuz_imzala() {  # yerinde; zaten bu anahtarla imzalıysa dokunmaz
  local v="$1"
  if sbverify --cert "$CRT" "$v" >/dev/null 2>&1; then log "$(basename "$v") zaten imzalı"; return; fi
  # Başka (eski) bir anahtarın imzası varsa önce atılır
  if sbverify --list "$v" 2>/dev/null | grep -q "signature 1"; then sbattach --remove "$v" >/dev/null; fi
  sbsign --key "$KEY" --cert "$CRT" --output "$v.imzali" "$v" >/dev/null
  sbverify --cert "$CRT" "$v.imzali" >/dev/null
  chmod --reference="$v" "$v.imzali"; mv -f "$v.imzali" "$v"
  log "$(basename "$v") imzalandı"
}

cekirdek() {
  local deb="$1" d; d=$(mktemp -d)
  dpkg-deb -R "$deb" "$d/p"
  local v; v=$(ls "$d"/p/boot/vmlinuz-* | head -1)
  vmlinuz_imzala "$v"
  local eski yeni ad
  eski=$(dpkg-deb -f "$deb" Version); yeni="${eski%-*}-$(( ${eski##*-} + 1 ))"
  ad=$(dpkg-deb -f "$deb" Package)
  sed -i "s/^Version: .*/Version: $yeni/" "$d/p/DEBIAN/control"
  (cd "$d/p" && find . -path ./DEBIAN -prune -o -type f -print | sed 's|^\./||' | LC_ALL=C sort | xargs -d '\n' md5sum > DEBIAN/md5sums)
  local cikti; cikti="$(dirname "$deb")/${ad}_${yeni}_amd64.deb"
  dpkg-deb --root-owner-group -Zzstd --build "$d/p" "$cikti" >/dev/null
  rm -rf "$d"
  log "imzalı çekirdek paketi: $cikti"
  echo "$cikti"
}

imzasiz() {  # modülün sonundaki imzayı (varsa) yerinde atar
  python3 - "$1" <<'PY'
import struct, sys
p = sys.argv[1]; M = b"~Module signature appended~\n"
d = open(p, "rb").read()
if d.endswith(M):
    ln = struct.unpack(">I", d[-len(M) - 4:-len(M)])[0]
    d = d[:-len(M) - 12 - ln]
    open(p, "wb").write(d)
PY
}

imza_ekleri() {
  local K="$1" O="$2" f n=0
  mkdir -p "$O"
  while IFS= read -r -d '' f; do
    local kver sf t ozet boy
    kver=$(echo "$f" | sed -E 's|.*/lib/modules/([^/]+)/.*|\1|'); sf="$K/usr/src/linux-headers-$kver/scripts/sign-file"
    [ -x "$sf" ] || { log "sign-file yok: $sf"; exit 1; }
    t=$(mktemp); xz -dc "$f" > "$t"; imzasiz "$t"
    ozet=$(sha256sum "$t" | cut -d' ' -f1); boy=$(stat -c %s "$t")
    "$sf" sha256 "$KEY" "$DER" "$t"
    tail -c "+$((boy + 1))" "$t" > "$O/$ozet.imza"; chmod 644 "$O/$ozet.imza"; rm -f "$t"
    n=$((n + 1))
  done < <(find "$K"/lib/modules/*/updates/dkms -name 'nvidia*.ko.xz' -print0 2>/dev/null)
  log "$n modülün imza eki üretildi: $O"
}

moduller() {
  local K="$1" n=0
  while IFS= read -r -d '' f; do
    local kver; kver=$(echo "$f" | sed -E 's|.*/lib/modules/([^/]+)/.*|\1|')
    local sf="$K/usr/src/linux-headers-$kver/scripts/sign-file"
    [ -x "$sf" ] || { log "sign-file yok: $sf"; exit 1; }
    local t; t=$(mktemp)
    case "$f" in
      *.xz) xz -dc "$f" > "$t" ;;
      *.zst) zstd -qdc "$f" > "$t" ;;
      *) cp "$f" "$t" ;;
    esac
    imzasiz "$t"   # varsa eski imza (ör. derlemedeki ortak DKMS anahtarı) atılır
    "$sf" sha256 "$KEY" "$DER" "$t"
    case "$f" in
      *.xz) xz --check=crc32 -c "$t" > "$f.yeni" ;;
      *.zst) zstd -q -c "$t" > "$f.yeni" ;;
      *) cp "$t" "$f.yeni" ;;
    esac
    chmod 644 "$f.yeni"; mv -f "$f.yeni" "$f"; rm -f "$t"
    n=$((n + 1))
  done < <(find "$K"/lib/modules/*/updates -name '*.ko*' -print0 2>/dev/null)
  # Ortak DKMS anahtarı kalıpta durmaz: her bilgisayar kendi anahtarını üretir
  rm -f "$K"/var/lib/dkms/mok.key "$K"/var/lib/dkms/mok.pub
  log "$n modül imzalandı"
}

windows() {
  local O="$1" d; d=$(mktemp -d)
  dpkg -s gnu-efi >/dev/null 2>&1 || apt-get install -y -qq gnu-efi >/dev/null
  local L=/usr/lib
  [ -f $L/crt0-efi-x86_64.o ] || L=/usr/lib/x86_64-linux-gnu
  gcc -I/usr/include/efi -I/usr/include/efi/x86_64 -DGNU_EFI_USE_MS_ABI -fpic -ffreestanding -fno-stack-protector \
      -fno-stack-check -fshort-wchar -mno-red-zone -maccumulate-outgoing-args -O2 -Wall \
      -c "$DEPO/distro/sistem/efi/angora-windows.c" -o "$d/a.o"
  ld -shared -Bsymbolic -nostdlib -znocombreloc -T "$L/elf_x86_64_efi.lds" "$L/crt0-efi-x86_64.o" "$d/a.o" \
     -L"$L" -lgnuefi -lefi -o "$d/a.so"
  objcopy -j .text -j .sdata -j .data -j .rodata -j .dynamic -j .dynsym -j .rel -j .rela -j '.rel.*' -j '.rela.*' \
          -j .reloc --target efi-app-x86_64 --subsystem=10 "$d/a.so" "$d/a.efi"
  mkdir -p "$O"
  sbsign --key "$KEY" --cert "$CRT" --output "$O/angora-windows.efi" "$d/a.efi" >/dev/null
  rm -rf "$d"
  log "angora-windows.efi: $O/angora-windows.efi ($(stat -c %s "$O/angora-windows.efi") bayt)"
}

efi() {
  local W="$1" IMG="${2:-/root/iso/out/efi-sb.img}"
  [ -f $SHIM/shimx64.efi.signed ] && [ -f $GRUBS/gcdx64.efi.signed ] || \
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends shim-signed grub-efi-amd64-signed >/dev/null
  # Debian'ın imzalı GRUB'u (CD sürümü) /.disk/info dosyasını arayıp ISO'yu bulur, /boot/grub/grub.cfg'yi okur
  mkdir -p "$W/.disk" "$W/EFI/angora"
  echo "AngoraOS $(cat /root/iso/SURUM 2>/dev/null | head -1) amd64" > "$W/.disk/info"
  cp "$DER" "$W/EFI/angora/angora-guvenli-acilis.der"
  rm -f "$IMG"
  mkfs.vfat -C -n ANGORA_EFI "$IMG" 16384 >/dev/null
  mmd -i "$IMG" ::/EFI ::/EFI/BOOT ::/EFI/angora
  mcopy -i "$IMG" $SHIM/shimx64.efi.signed ::/EFI/BOOT/BOOTX64.EFI
  mcopy -i "$IMG" $GRUBS/gcdx64.efi.signed ::/EFI/BOOT/grubx64.efi
  mcopy -i "$IMG" $SHIM/mmx64.efi.signed ::/EFI/BOOT/mmx64.efi
  mcopy -i "$IMG" "$DER" ::/EFI/angora/angora-guvenli-acilis.der
  # GRUB anahtar ekranı bu bölümü bu işaretle bulur (ISO'nun kendisinde yoktur)
  echo "AngoraOS USB açılış bölümü" > "$IMG.isaret"; mcopy -i "$IMG" "$IMG.isaret" ::/EFI/BOOT/ANGORA; rm -f "$IMG.isaret"
  log "açılış bölümü: $IMG"
}

case "${1:-}" in
  anahtar) anahtar ;;
  cekirdek) gerekli; cekirdek "${2:?deb}" ;;
  moduller) gerekli; moduller "${2:?kök}" ;;
  imza-ekleri) gerekli; imza_ekleri "${2:?kök}" "${3:?çıktı dizini}" ;;
  vmlinuz) gerekli; vmlinuz_imzala "${2:?dosya}" ;;
  windows) gerekli; windows "${2:?çıktı dizini}" ;;
  efi) gerekli; efi "${2:?iso çalışma dizini}" "${3:-}" ;;
  *) sed -n '2,18p' "$0"; exit 1 ;;
esac
