#!/usr/bin/env bash
# AngoraOS boşta bellek ölçümü: yayımlanacak "boşta RAM" sayısı tekrarlanabilir biçimde buradan alınır.
#
# Kullanım (masaüstü oturumu açıkken, oturumdaki kullanıcıyla ya da sudo ile):
#   olc-bellek.sh [--bekle SN] [--tekrar N] [--aralik SN] [--onbellek-bosalt] [--ilk N] [--json DOSYA]
#     --bekle SN          oturum açıldıktan sonra beklenecek süre (açılış işleri bitsin; varsayılan 120)
#     --tekrar N          kaç ölçüm alınıp ortalanacak (varsayılan 5)
#     --aralik SN         ölçümler arası süre (varsayılan 10)
#     --onbellek-bosalt   ölçümden önce sayfa önbelleğini boşalt (kök gerekir: sync; drop_caches=3)
#     --ilk N             PSS'e göre en büyük N işlem (varsayılan 25)
#     --json DOSYA        özet ayrıca JSON olarak yazılır
#
# Ölçülenler (hepsi /proc'tan; ek paket gerekmez):
#   • "kullanılan" = MemTotal − MemAvailable (free -m "used" sütunundan farklıdır: önbellek ve geri alınabilir
#     slab hariç, gerçekten bellek isteyen her şey dahil; yayımlanacak sayı budur)
#   • free -m çıktısı olduğu gibi (karşılaştırma için)
#   • zram: sıkıştırılmamış / sıkıştırılmış / gerçekte tutulan bellek (mm_stat)
#   • işlem başına PSS (Proportional Set Size: paylaşılan kütüphaneler paylaşanlar arasında bölünür, toplamı
#     gerçek kullanıma denk gelir; smem'in yaptığı) — /proc/PID/smaps_rollup. Başka kullanıcıların işlemlerini
#     (sistem hizmetleri) görmek için kök gerekir; kök değilse yalnız kendi işlemleriniz listelenir.
#   • Python işlemleri "python3 -m angora.calistir kabuk" gibi komut satırından adlandırılır (hepsi python3 görünür).
#
# Sanal makinede dürüst ölçüm için: aynı VM ayarı (RAM, ekran kartı, çözünürlük), temiz kurulum, otomatik giriş,
# hiçbir uygulama açmadan; --bekle 120 --tekrar 5. Sonuç ölçüm koşullarıyla birlikte yayımlanır.
set -euo pipefail
export LC_ALL=C

BEKLE=120; TEKRAR=5; ARALIK=10; BOSALT=0; ILK=25; JSON=""
while [ $# -gt 0 ]; do
  case "$1" in
    --bekle) BEKLE="$2"; shift 2 ;;
    --tekrar) TEKRAR="$2"; shift 2 ;;
    --aralik) ARALIK="$2"; shift 2 ;;
    --onbellek-bosalt) BOSALT=1; shift ;;
    --ilk) ILK="$2"; shift 2 ;;
    --json) JSON="$2"; shift 2 ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "bilinmeyen seçenek: $1" >&2; exit 2 ;;
  esac
done
for s in "$BEKLE" "$TEKRAR" "$ARALIK" "$ILK"; do
  [[ "$s" =~ ^[0-9]+$ ]] || { echo "sayı bekleniyordu: $s" >&2; exit 2; }
done
[ "$TEKRAR" -ge 1 ] || TEKRAR=1

meminfo() { awk -v a="$1" '$1 == a":" {print $2; exit}' /proc/meminfo; }
[ -n "$(meminfo MemAvailable)" ] || { echo "/proc/meminfo'da MemAvailable yok: bu betik Linux'ta çalışır" >&2; exit 1; }
command -v pgrep >/dev/null || { echo "pgrep bulunamadı (procps)" >&2; exit 1; }

# Oturum ne zamandır açık: kabuğun yaşı (yoksa sistemin açık kalma süresi)
kabuk_pid=$(pgrep -f 'angora\.calistir kabuk' | head -1 || true)
if [ -n "$kabuk_pid" ]; then
  yas=$(ps -o etimes= -p "$kabuk_pid" | tr -d ' ')
else
  yas=$(cut -d. -f1 /proc/uptime)
  echo "uyarı: Angora kabuğu çalışmıyor; ölçüm masaüstü oturumu olmadan alınıyor" >&2
fi
if [ "$yas" -lt "$BEKLE" ]; then
  echo "Oturum $yas sn önce açıldı; açılış işleri bitsin diye $((BEKLE - yas)) sn bekleniyor…" >&2
  sleep $((BEKLE - yas))
fi

if [ "$BOSALT" = 1 ]; then
  if [ "$(id -u)" = 0 ]; then
    sync; echo 3 > /proc/sys/vm/drop_caches; sleep 2
  else
    echo "uyarı: --onbellek-bosalt kök ister; atlandı" >&2
  fi
fi

toplam_kb=$(meminfo MemTotal)
kullanilan_toplam=0
declare -a ornekler=()
for ((i = 1; i <= TEKRAR; i++)); do
  k=$(( toplam_kb - $(meminfo MemAvailable) ))
  ornekler+=("$k")
  kullanilan_toplam=$((kullanilan_toplam + k))
  [ "$i" -lt "$TEKRAR" ] && sleep "$ARALIK"
done
ort_kb=$((kullanilan_toplam / TEKRAR))
en_az=$(printf '%s\n' "${ornekler[@]}" | sort -n | head -1)
en_cok=$(printf '%s\n' "${ornekler[@]}" | sort -n | tail -1)

mib() { awk -v k="$1" 'BEGIN { printf "%.0f", k / 1024 }'; }

echo "════ AngoraOS boşta bellek ════"
echo "Tarih            : $(date -Iseconds)"
echo "Sürüm            : $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-?}")"
echo "Çekirdek         : $(uname -r)"
echo "Sanal makine     : $(systemd-detect-virt 2>/dev/null || echo bilinmiyor)"
echo "Toplam bellek    : $(mib "$toplam_kb") MiB"
echo "Oturum yaşı      : ${yas} sn (en az $BEKLE sn beklendi)"
echo "Önbellek boşaltma: $([ "$BOSALT" = 1 ] && [ "$(id -u)" = 0 ] && echo evet || echo hayır)"
echo
echo "Kullanılan (MemTotal − MemAvailable), $TEKRAR ölçüm:"
echo "  ortalama $(mib "$ort_kb") MiB   (en az $(mib "$en_az"), en çok $(mib "$en_cok"))"
echo
echo "free -m:"
free -m | sed 's/^/  /'
echo

# zram
for z in /sys/block/zram*; do
  [ -r "$z/mm_stat" ] || continue
  read -r orij sikis tutulan _ < "$z/mm_stat"
  echo "$(basename "$z"): disksize $(mib $(( $(cat "$z/disksize") / 1024 ))) MiB, veri $(mib $((orij / 1024))) MiB → sıkışık $(mib $((sikis / 1024))) MiB, tutulan $(mib $((tutulan / 1024))) MiB, algoritma $(sed 's/.*\[\(.*\)\].*/\1/' "$z/comp_algorithm")"
done
echo

# İşlem başına PSS (kB) ve ad; Python işlemleri komut satırından adlandırılır
pss_listesi() {
  for d in /proc/[0-9]*; do
    p=${d#/proc/}
    [ -r "$d/smaps_rollup" ] || continue
    pss=$(awk '$1 == "Pss:" {print $2; exit}' "$d/smaps_rollup" 2>/dev/null) || continue
    [ -n "$pss" ] && [ "$pss" -gt 0 ] || continue
    ad=$(cat "$d/comm" 2>/dev/null) || continue
    case "$ad" in
      python3*|python)
        cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null | sed -E 's#^/usr/bin/python3(\.[0-9]+)? ##; s#^-m ##; s# +$##')
        ad="py:${cmd:0:48}" ;;
    esac
    kul=$(stat -c %U "$d" 2>/dev/null || echo ?)
    printf '%s\t%s\t%s\t%s\n' "$pss" "$p" "$kul" "$ad"
  done
}
LISTE=$(pss_listesi | sort -rn)
pss_toplam=$(printf '%s\n' "$LISTE" | awk -F'\t' '{s += $1} END {print s + 0}')
echo "İşlemlerin PSS toplamı: $(mib "$pss_toplam") MiB ($(printf '%s\n' "$LISTE" | grep -c . || true) işlem$([ "$(id -u)" = 0 ] || echo ', yalnız bu kullanıcının'))"
echo "  (çekirdek, sayfa tabloları, tmpfs, GPU sürücü tamponları ve zram PSS'e girmez; kullanılan ile farkı odur)"
echo
echo "En çok bellek tutan $ILK işlem (PSS):"
printf '  %8s  %7s  %-10s %s\n' "MiB" "PID" "kullanıcı" "işlem"
printf '%s\n' "$LISTE" | head -n "$ILK" | awk -F'\t' '{printf "  %8.1f  %7s  %-10s %s\n", $1 / 1024, $2, $3, $4}'
echo
echo "Ada göre toplam (aynı adlı işlemler birleşik):"
printf '%s\n' "$LISTE" | awk -F'\t' '{a = $4; sub(/^py:/, "py:", a); t[a] += $1; n[a]++}
  END {for (k in t) printf "%d\t%d\t%s\n", t[k], n[k], k}' | sort -rn | head -n "$ILK" |
  awk -F'\t' '{printf "  %8.1f MiB  ×%-3s %s\n", $1 / 1024, $2, $3}'

if [ -n "$JSON" ]; then
  {
    printf '{"tarih":"%s","toplam_mib":%s,"kullanilan_ort_mib":%s,"kullanilan_en_az_mib":%s,"kullanilan_en_cok_mib":%s,' \
      "$(date -Iseconds)" "$(mib "$toplam_kb")" "$(mib "$ort_kb")" "$(mib "$en_az")" "$(mib "$en_cok")"
    printf '"pss_toplam_mib":%s,"kok":%s,"islemler":[' "$(mib "$pss_toplam")" "$([ "$(id -u)" = 0 ] && echo true || echo false)"
    printf '%s\n' "$LISTE" | head -n "$ILK" |
      awk -F'\t' 'BEGIN {ilk = 1} {gsub(/\\/, "\\\\", $4); gsub(/"/, "\\\"", $4)
        printf "%s{\"pss_kb\":%d,\"pid\":%d,\"kullanici\":\"%s\",\"ad\":\"%s\"}", (ilk ? "" : ","), $1, $2, $3, $4; ilk = 0}'
    printf ']}\n'
  } > "$JSON"
  echo; echo "JSON: $JSON"
fi
