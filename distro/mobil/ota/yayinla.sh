#!/usr/bin/env bash
# AngoraOS Mobile kablosuz güncelleme (OTA) yayını — derleme kapsayıcısında çalışır. Sunucuya GÖNDERMEZ; yalnız yerel ağacı hazırlar.
#
#   yayinla.sh <aygıt> <kanal> <paket.angora> [--not "Kısa Türkçe yenilikler"] [--kok DİZİN]
#   yayinla.sh --dogrula <aygıt> <kanal> [--kok DİZİN]          yerel ağaçtaki bildirimi tabletin yaptığı gibi doğrula
#
# Ağaç (öntanımlı kök /root/ota/agac; yayında https://angora.org.tr/depo/mobil/ altına aynen kopyalanır):
#   <aygıt>/paketler/<paket>.angora        kurtarmanın kurduğu paket (Ed25519 imzalı bilgi.txt, paket-hazirla.sh)
#   <aygıt>/<kanal>/son.json               bildirim: sürüm, boyut, sha256, notlar, paketin göreli yolu
#   <aygıt>/<kanal>/son.json.asc           bildirimin ayrık imzası — DEPO anahtarıyla (/root/iso/imza/gnupg)
# Tablet (angora/mobil_guncelleme.py) bildirimi depo anahtarının yalnız AÇIK yarısıyla (sqv) doğrular, paketi indirip
# sha256'sını bildirimle, bilgi.txt imzasını kurtarma anahtarıyla denetler; kurtarma kurmadan önce hepsini yeniden yapar.
#
# Anahtar kuralları: depo anahtarı yalnız depo üst verisini (Release, surumler.json, son.json) imzalar; gizli yarısı bu
# LXC'den çıkmaz, dışarı aktarılmaz. Secure Boot anahtarları burada hiç kullanılmaz.
# Kanallar: kararli (herkes), deneme (Ayarlar'da açan). Bildirimin "olusturma" zamanı hep ileri gider: tablet,
# elindekinden eski bir bildirimi kabul etmez (eski bir bildirim yeniden yayımlanarak güncelleme gizlenemez).
set -euo pipefail
export LC_ALL=C.UTF-8
IMZA=/root/iso/imza
export GNUPGHOME=$IMZA/gnupg
KOK=/root/ota/agac
log() { echo "ota: $*" >&2; }

DOGRULA=0; NOT=""; ARG=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dogrula) DOGRULA=1 ;;
    --not) NOT="${2:?--not metni}"; shift ;;
    --kok) KOK="${2:?--kok dizini}"; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) ARG+=("$1") ;;
  esac
  shift
done
AYGIT="${ARG[0]:?aygıt (ör. x606f)}"; KANAL="${ARG[1]:?kanal (kararli|deneme)}"
[[ "$AYGIT" =~ ^[a-z0-9_-]+$ && "$KANAL" =~ ^[a-z0-9-]+$ ]] || { log "geçersiz aygıt/kanal adı"; exit 1; }
PARMAK=$(cat "$IMZA/PARMAK_IZI")
ACIK="$IMZA/angora-archive-keyring.asc"
D="$KOK/$AYGIT/$KANAL"

dogrula() {
  sqv --keyring "$ACIK" "$D/son.json.asc" "$D/son.json" >/dev/null || { log "İMZA TUTMUYOR: $D/son.json"; return 1; }
  python3 - "$D/son.json" "$AYGIT" "$KANAL" <<'EOF'
import json, os, sys, hashlib
m = json.load(open(sys.argv[1]))
assert m["bicim"] == 1 and m["aygit"] == sys.argv[2] and m["kanal"] == sys.argv[3], "alanlar tutmuyor"
p = os.path.normpath(os.path.join(os.path.dirname(sys.argv[1]), m["dosya"]))
assert os.path.getsize(p) == m["boyut"], "boyut tutmuyor"
h = hashlib.sha256()
with open(p, "rb") as f:
    for b in iter(lambda: f.read(1 << 20), b""):
        h.update(b)
assert h.hexdigest() == m["sha256"], "sha256 tutmuyor"
print("doğru: AngoraOS Mobile %s (Mark%s) · %s · %d MB" % (m["surum"], m["mark"], m["aygit"], m["boyut"] >> 20))
EOF
}

if [ "$DOGRULA" = 1 ]; then dogrula; exit; fi

P="${ARG[2]:?paket.angora}"
[ -f "$P" ] || { log "paket yok: $P"; exit 1; }
AD=$(basename "$P")
[[ "$AD" =~ ^[A-Za-z0-9._+-]+\.angora$ ]] || { log "paket adı uygun değil: $AD"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
tar -xf "$P" -C "$T" bilgi.txt bilgi.txt.sig
# Paketin kendi imzası (kurtarma anahtarı) yayından önce de denetlenir: tablete bozuk paket hiç gitmesin
openssl pkeyutl -verify -pubin -inkey "$(dirname "$0")/../../kurtarma/kurtarma-genel.pem" -rawin \
  -in "$T/bilgi.txt" -sigfile "$T/bilgi.txt.sig" >/dev/null || { log "paketin kurtarma imzası tutmuyor"; exit 1; }
al() { sed -n "s/^$1=//p" "$T/bilgi.txt" | head -1; }
[ "$(al tur)" = angora-mobil-sistem ] && [ "$(al aygit)" = "$AYGIT" ] || { log "paket bu aygıt için değil ($(al aygit))"; exit 1; }
mkdir -p "$KOK/$AYGIT/paketler" "$D"
[ "$(readlink -f "$P")" = "$(readlink -f "$KOK/$AYGIT/paketler/$AD")" ] || cp --reflink=auto "$P" "$KOK/$AYGIT/paketler/$AD.yeni"
[ -f "$KOK/$AYGIT/paketler/$AD.yeni" ] && mv "$KOK/$AYGIT/paketler/$AD.yeni" "$KOK/$AYGIT/paketler/$AD"
BOYUT=$(stat -c %s "$KOK/$AYGIT/paketler/$AD")
OZET=$(sha256sum "$KOK/$AYGIT/paketler/$AD" | cut -d' ' -f1)
# olusturma: şimdiki zaman, ama önceki bildirimden her zaman ileri (saat geri gitse bile)
ONCEKI=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("olusturma",""))' "$D/son.json" 2>/dev/null || true)
SIMDI=$(date -u +%Y-%m-%dT%H:%M:%SZ)
[[ -n "$ONCEKI" && ! "$SIMDI" > "$ONCEKI" ]] && { log "saat önceki bildirimden geride ($ONCEKI); yayın durdu"; exit 1; }
O_SIMDI="$SIMDI" O_AYGIT="$AYGIT" O_KANAL="$KANAL" O_SURUM="$(al surum)" O_MARK="$(al mark)" \
O_DERLEME="$(al derleme)" O_AD="$AD" O_BOYUT="$BOYUT" O_OZET="$OZET" O_ACIK="$(al acik_boyut)" \
O_CEKIRDEK="$(al boot_sha256)" O_NOT="$NOT" python3 - "$D/son.json.yeni" <<'EOF'
import json, os, sys
e = os.environ
m = {"bicim": 1, "olusturma": e["O_SIMDI"], "aygit": e["O_AYGIT"], "kanal": e["O_KANAL"],
     "surum": e["O_SURUM"], "mark": int(e["O_MARK"] or 0), "derleme": e["O_DERLEME"],
     "dosya": "../paketler/" + e["O_AD"], "boyut": int(e["O_BOYUT"]), "sha256": e["O_OZET"],
     "acik_boyut": int(e["O_ACIK"]), "cekirdek": bool(e["O_CEKIRDEK"]), "notlar": e["O_NOT"].strip()}
json.dump(m, open(sys.argv[1], "w"), ensure_ascii=False, indent=1)
EOF
gpg --batch --yes --local-user "$PARMAK" --armor --detach-sign -o "$D/son.json.asc.yeni" "$D/son.json.yeni"
mv "$D/son.json.yeni" "$D/son.json"; mv "$D/son.json.asc.yeni" "$D/son.json.asc"
dogrula
log "hazır: $D (paket $AD). Sunucuya göndermek ayrı ve elle: docs/mobil.md §12 'Yayına alma'."
