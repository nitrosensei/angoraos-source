#!/bin/bash
# eta-touchdrv — FATİH projesi etkileşimli tahtalarının HID olmayan kameralı dokunmatik algılayıcıları için sürücü
# (Pardus: https://github.com/pardus/eta-touchdrv). AngoraOS deposu için derleme kapsayıcısında derlenir.
#
# Ne kurar: iki çekirdek modülü DKMS ile (OpticalDrv: IRTOUCH 6615:0084-0088,0c20; OtdDrv: OTD 2621:2201,4501),
# bunlarla konuşan üretici hizmetleri (OpticalService, OtdTouchServer) ve udev kuralları. udev kuralı yalnız bu USB
# kimliklerinden biri takılınca eta-touchdrv@optical|otd.service'i başlatır, çıkarılınca durdurur: tahtası
# olmayan bilgisayarda hiçbir şey çalışmaz. Kimlikler angora/okul.py ETA_KIMLIKLERI ile aynıdır (Ayarlar → Okul).
#
# Paket adı bilerek değiştirilmez (eta-touchdrv): udev kuralları ve systemd birim adı paket adına bağlı; yeniden
# adlandırmak Pardus'un sınanmış düzenini bozar. Sürüm +angora eki alır.
#
# LİSANS UYARISI: çekirdek modülleri GPL (MODULE_LICENSE "GPL"), debian/copyright tüm dosyalar için GPL-3.0+ der;
# ama OpticalService / OtdTouchServer / kalibrasyon araçları kaynağı olmayan ikili dosyalardır (Vestel/OTD).
# Dağıtım hakları netleşene kadar bu paket "angora" üst paketine bağımlılık olarak YAZILMAZ ve ISO'ya girmez;
# yalnız depoya konur, gereken okul kendisi kurar (apt install eta-touchdrv).
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
DEPO=https://github.com/pardus/eta-touchdrv.git
ISLEM=ebb65da6c425b4e9cd4f3ed296a91e7f2914f4d3      # etiket debian/0.5.1 (2026-06-08)
SURUM=0.5.1
D=/root/iso/eta-touchdrv
rm -rf "$D"; mkdir -p "$D"; cd "$D"
git init -q kaynak
git -C kaynak fetch -q --depth 1 "$DEPO" "$ISLEM"
git -C kaynak checkout -q FETCH_HEAD
[ "$(git -C kaynak rev-parse HEAD)" = "$ISLEM" ] || { echo "eta-touchdrv: beklenen işleme ($ISLEM) gelmedi" >&2; exit 1; }
cd kaynak
# Yalnız beklenen USB kimlikleri: kurallar değişmişse (yeni kimlik, başka bir RUN) derleme durur, gözden geçirilir
KIMLIK=$(grep -rhoE 'ATTRS?\{idProduct\}=="[0-9a-fA-F]{4}"' debian/ 2>/dev/null | grep -oE '[0-9a-fA-F]{4}"' | tr -d '"' | tr 'A-F' 'a-f' | sort -u | tr '\n' ' ')
[ "$KIMLIK" = "0084 0085 0086 0087 0088 0c20 2201 4501 " ] || { echo "eta-touchdrv: udev kimlikleri değişmiş: $KIMLIK" >&2; exit 1; }
cat > /tmp/eta-cl <<EOF
eta-touchdrv ($SURUM+angora1) trixie; urgency=medium

  * AngoraOS deposu için yeniden derlendi (kaynak: pardus/eta-touchdrv $ISLEM).

 -- AngoraOS <paket@angora.org.tr>  $(date -R)

EOF
cat debian/changelog >> /tmp/eta-cl; mv /tmp/eta-cl debian/changelog
apt-get update -qq
apt-get install -y -qq devscripts equivs >/dev/null
mk-build-deps -i -r -t "apt-get -y -qq --no-install-recommends" debian/control >/dev/null
dpkg-buildpackage -b -uc -us > ../derleme.log 2>&1 || { tail -40 ../derleme.log; exit 1; }
ls -la ../*.deb
