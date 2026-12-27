#!/bin/bash
# AngoraOS Mobile çekirdeği — Lenovo TB-X606F (achilles6_row_wifi, MT6765, arm64)
#
# Tek birleşik çekirdek: Lenovo 4.9.117 kaynağı + upstream stable 4.9.302 (Dawnace01)
# + Halium/Ubuntu Touch 24.04 yamaları (ykms halium-9.0) + AngoraOS ayar eki.
# Sonuç: uname -r = 4.9.302-angora-mark6-mobil
#
# Kullanım:
#   ./derle.sh                 # her şey: araçlar, kaynak, yamalar, ayar, derleme
#   ./derle.sh hazirla         # yalnızca kaynak + yamalar (derleme yok)
#   ./derle.sh derle           # var olan kaynak ağacında yalnızca ayar + derleme
#
# Ortam değişkenleri:
#   IS=<dizin>          çalışma dizini (varsayılan: ./is)
#   ARAC_DIZINI=<dizin> hazır araç zinciri dizini (linux-x86/clang-4691093,
#                       aarch64-linux-android-4.9, arm-linux-androideabi-4.9 içerir);
#                       verilmezse halium-generic-adaptation-build-tools ile aynı
#                       kaynaklardan (pie-gsi) indirilir
#   KAYNAK=<dizin>      çekirdek kaynak ağacı (varsayılan: $IS/kaynak)
#   IS_SAYISI=<n>       paralel iş sayısı (varsayılan: nproc)
#
# Gerekli paketler (Debian/Ubuntu): git bc bison flex libssl-dev cpio python3 xz-utils
#   curl make gcc perl kmod
set -euo pipefail

BURASI=$(cd "$(dirname "$0")" && pwd)
ASAMA=${1:-hepsi}
IS=${IS:-$PWD/is}
KAYNAK=${KAYNAK:-$IS/kaynak}
OUT=${OUT:-$IS/out}
MODUL=${MODUL:-$IS/moduller}
IS_SAYISI=${IS_SAYISI:-$(nproc --all)}

# --- Sabitlenmiş kaynaklar -------------------------------------------------------
# Taban: Lenovo TB-X606F 4.9.117 + upstream stable 4.9.302 ("Linux 4.9.302" işlemesi)
TABAN_URL=https://github.com/Dawnace01/Lenovo_TB-X606F_kernel.git
TABAN_COMMIT=c9ee1431fb9d03d0b34002f9b538228db4b17fe8
# Halium yamalarının alındığı yer (bilgi için; yamalar yamalar/ altında hazır durur)
#   https://gitlab.com/ykms/kernel-lenovo-x606  master=81ba9d05980c3e21b379a545cdb8beaf40b370b4
#                                               halium-9.0=66283b094b154fccbc37f0a36f40c191a5c6d95e
DEFCONFIG=achilles6_row_wifi_defconfig
EK=$BURASI/angora-mobil.config

# Araç zinciri (halium-generic-adaptation-build-tools, Halium 9 / pie-gsi)
GCC64_URL=https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/aarch64/aarch64-linux-android-4.9
GCC64_COMMIT=961622e926a1b21382dba4dd9fe0e5fb3ee5ab7c
GCC32_URL=https://android.googlesource.com/platform/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9
GCC32_COMMIT=09518d29069cf5993d0ef25c96a09bc851819b54
CLANG_URL=https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86
CLANG_DAL=pie-gsi
CLANG_SURUM=clang-4691093
# clang-4691093 libtinfo.so.5 ister; yeni dağıtımlarda yok → Debian bookworm paketinden yerel kopya
TINFO5_URL=http://deb.debian.org/debian/pool/main/n/ncurses/libtinfo5_6.4-4_amd64.deb
TINFO5_SHA256=dd347f794e651039e7b4c391f86c674fed7f415b3dca6b0937beb0d470f09c1a
# MTK DrvGen için python2.7 (Debian bullseye; "dosya sha256")
PY2_URL=http://deb.debian.org/debian/pool/main/p/python2.7
PY2_PAKETLER=(
    "libpython2.7-minimal_2.7.18-8+deb11u1_amd64.deb 85833c92314011b89bbead6f9a5a7a360b5ee4f9b95e001225afead4ebf9f7d3"
    "libpython2.7-stdlib_2.7.18-8+deb11u1_amd64.deb 3e627d6d8992b853e000b8a4c09dda613fb767cdb711a2eac20ebc9f867b593c"
    "python2.7-minimal_2.7.18-8+deb11u1_amd64.deb 44f0cdc1a343303d31c55fcb3a6402cfe326adf749ec30e375e6e0c0c5f7c1f7"
)

bilgi() { echo ">>> $*"; }

# --- Araç zinciri -------------------------------------------------------------
araclari_hazirla() {
    if [ -n "${ARAC_DIZINI:-}" ]; then
        ARAC=$ARAC_DIZINI
    else
        ARAC=$IS/araclar
        mkdir -p "$ARAC"
        if [ ! -d "$ARAC/aarch64-linux-android-4.9" ]; then
            git init -q "$ARAC/aarch64-linux-android-4.9"
            git -C "$ARAC/aarch64-linux-android-4.9" fetch -q --depth 1 "$GCC64_URL" "$GCC64_COMMIT"
            git -C "$ARAC/aarch64-linux-android-4.9" checkout -q FETCH_HEAD
        fi
        if [ ! -d "$ARAC/arm-linux-androideabi-4.9" ]; then
            git init -q "$ARAC/arm-linux-androideabi-4.9"
            git -C "$ARAC/arm-linux-androideabi-4.9" fetch -q --depth 1 "$GCC32_URL" "$GCC32_COMMIT"
            git -C "$ARAC/arm-linux-androideabi-4.9" checkout -q FETCH_HEAD
        fi
        if [ ! -d "$ARAC/linux-x86/$CLANG_SURUM" ]; then
            git clone -q --depth 1 -b "$CLANG_DAL" "$CLANG_URL" "$ARAC/linux-x86"
            ( cd "$ARAC/linux-x86" && find . -mindepth 1 -maxdepth 1 ! -name "$CLANG_SURUM" -exec rm -rf {} + )
        fi
        # halium betikleri gibi python sarmalayıcılarını kaldır (python2 gerektirir)
        local s
        for s in "$ARAC/linux-x86/$CLANG_SURUM/bin/clang" \
                 "$ARAC/aarch64-linux-android-4.9/bin/aarch64-linux-android-gcc" \
                 "$ARAC/arm-linux-androideabi-4.9/bin/arm-linux-androideabi-gcc"; do
            if [ -e "$s.real" ] && file "$s" | grep -qi python; then mv -f "$s.real" "$s"; fi
        done
        s="$ARAC/arm-linux-androideabi-4.9/arm-linux-androideabi/bin/as"
        if head -1 "$s" | grep -q 'python$'; then sed -i "1 s:.*:#!/usr/bin/env python3:" "$s"; fi
    fi
    CLANG_BIN=$ARAC/linux-x86/$CLANG_SURUM/bin
    # libtinfo.so.5
    if ! LD_LIBRARY_PATH="${TINFO_DIZINI:-}" "$CLANG_BIN/clang" --version >/dev/null 2>&1; then
        local t=$IS/tinfo5
        if [ ! -e "$t/lib/x86_64-linux-gnu/libtinfo.so.5" ]; then
            mkdir -p "$t"
            curl -fsSL -o "$t/libtinfo5.deb" "$TINFO5_URL"
            echo "$TINFO5_SHA256  $t/libtinfo5.deb" | sha256sum -c -
            dpkg-deb -x "$t/libtinfo5.deb" "$t"
        fi
        TINFO_DIZINI=$t/lib/x86_64-linux-gnu
    fi
    export LD_LIBRARY_PATH="${TINFO_DIZINI:-}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    "$CLANG_BIN/clang" --version | head -1

    # MTK DrvGen (tools/dct, cust.dtsi üretir) python2 ister; yeni dağıtımlarda python2 yok →
    # Debian bullseye python2.7 paketlerinden yerel, sisteme kurulmayan kopya
    PY2=$IS/py2/python2
    if [ ! -x "$PY2" ]; then
        local k=$IS/py2 p
        mkdir -p "$k/deb"
        for p in "${PY2_PAKETLER[@]}"; do
            curl -fsSL -o "$k/deb/${p%% *}" "$PY2_URL/${p%% *}"
            echo "${p##* }  $k/deb/${p%% *}" | sha256sum -c -
            dpkg-deb -x "$k/deb/${p%% *}" "$k/kok"
        done
        printf '#!/bin/sh\nPYTHONHOME="%s/kok/usr" exec "%s/kok/usr/bin/python2.7" "$@"\n' "$k" "$k" > "$PY2"
        chmod +x "$PY2"
    fi
    "$PY2" -c 'import sys; print("python " + sys.version.split()[0])'
}

# --- Kaynak + yamalar -----------------------------------------------------------
kaynagi_hazirla() {
    if [ -d "$KAYNAK/.git" ]; then
        bilgi "Kaynak ağacı zaten var: $KAYNAK (yeniden indirilmez)"
        return
    fi
    bilgi "Taban indiriliyor: $TABAN_URL @ $TABAN_COMMIT"
    git init -q "$KAYNAK"
    git -C "$KAYNAK" fetch -q --depth 1 "$TABAN_URL" "$TABAN_COMMIT"
    git -C "$KAYNAK" checkout -q -b angora-mobil FETCH_HEAD
    git -C "$KAYNAK" config user.name  "AngoraOS"
    git -C "$KAYNAK" config user.email "derleme@angoraos.local"
    # Sıra önemli: 1-taban (tabanda kaybolan satıcı kodu) → 2-halium → 3-uyum (4.9.302 uyumu)
    local d p
    for d in 1-taban 2-halium 3-uyum; do
        [ -d "$BURASI/yamalar/$d" ] || continue
        for p in "$BURASI/yamalar/$d"/*.patch; do
            [ -e "$p" ] || continue
            bilgi "yama: $d/$(basename "$p")"
            git -C "$KAYNAK" am -q --committer-date-is-author-date "$p"
        done
    done
}

# --- Ayar + derleme ---------------------------------------------------------------
derle() {
    cd "$KAYNAK"
    export ARCH=arm64
    export CLANG_TRIPLE=aarch64-linux-gnu-
    export CROSS_COMPILE=aarch64-linux-android-
    export CROSS_COMPILE_ARM32=arm-linux-androideabi-
    # Boş ama tanımlı LOCALVERSION: setlocalversion git ağacı yüzünden sürüme "+" eklemesin
    export LOCALVERSION=
    export PATH="$CLANG_BIN:$ARAC/aarch64-linux-android-4.9/bin:$ARAC/arm-linux-androideabi-4.9/bin:$PATH"
    # halium build-kernel.sh ile aynı (CC=clang); ek olarak DrvGen için python2 yolu
    local MAKEOPTS="CC=clang python=$PY2"

    # AngoraOS eki defconfig'in sonuna (son değer kazanır); kaynak ağacında işlenmemiş değişiklik olarak
    local DC=arch/arm64/configs/$DEFCONFIG
    git checkout -q -- "$DC"
    { echo; echo "# ---- AngoraOS Mobile eki (distro/mobil/cekirdek/angora-mobil.config) ----"; cat "$EK"; } >> "$DC"

    mkdir -p "$OUT"
    make O="$OUT" $MAKEOPTS "$DEFCONFIG"
    make O="$OUT" $MAKEOPTS olddefconfig

    # Ekteki her değer son .config'e geçti mi?
    bilgi "Ek doğrulanıyor"
    local hata=0 satir ad
    while IFS= read -r satir; do
        case "$satir" in
            CONFIG_*=*) ad=${satir%%=*}
                        grep -qxF -- "$satir" "$OUT/.config" || { echo "  DÜŞTÜ: $satir  (.config: $(grep -E "^$ad=|^# $ad is not set" "$OUT/.config" || echo yok))"; hata=1; } ;;
            "# CONFIG_"*" is not set") ad=${satir#\# }; ad=${ad%% *}
                        grep -qE "^$ad=[ym]" "$OUT/.config" && { echo "  DÜŞTÜ: $satir"; hata=1; } ;;
        esac
    done < "$EK"
    [ $hata = 0 ] || { echo "Ek değerlerinden bazıları .config'e geçmedi"; exit 1; }
    bilgi "Ekteki tüm değerler .config'de"

    make O="$OUT" $MAKEOPTS -j"$IS_SAYISI"
    rm -rf "$MODUL"
    make O="$OUT" $MAKEOPTS INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH="$MODUL" modules_install
    ls -la "$OUT/arch/arm64/boot/"*Image*
    strings "$OUT/arch/arm64/boot/Image" | grep -m1 "Linux version"
}

case "$ASAMA" in
    hepsi)   araclari_hazirla; kaynagi_hazirla; derle ;;
    hazirla) kaynagi_hazirla ;;
    derle)   araclari_hazirla; derle ;;
    *) echo "Kullanım: $0 [hepsi|hazirla|derle]"; exit 2 ;;
esac
