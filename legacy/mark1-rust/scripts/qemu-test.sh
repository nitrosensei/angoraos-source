#!/usr/bin/env bash
# Başsız QEMU testi: ISO'yu UEFI ve BIOS ile açar, seri log ve ekran görüntüsü alır.
# Kullanım: qemu-test.sh <iso> <çıktı_dizini> "<uefi qemu bayrakları>"
set -euo pipefail

ISO="$1"; OUT="$2"; UEFI_FLAGS="$3"
WAIT="${WAIT:-6}"

run_one() {
  local mode="$1"; shift
  local sock="$OUT/qmp-$mode.sock"
  rm -f "$sock" "$OUT/serial-$mode.log" "$OUT/screen-$mode.png"
  qemu-system-x86_64 -M q35 -m 2G -smp 2 -no-reboot -display none \
    -serial "file:$OUT/serial-$mode.log" \
    -monitor "unix:$sock,server,nowait" \
    -cdrom "$ISO" "$@" &
  local pid=$!
  sleep "$WAIT"
  echo "screendump $OUT/screen-$mode.png -f png" | socat - "UNIX-CONNECT:$sock" >/dev/null
  sleep 1
  echo "quit" | socat - "UNIX-CONNECT:$sock" >/dev/null || true
  wait "$pid" 2>/dev/null || true
  echo "──── $mode seri log ────"
  cat "$OUT/serial-$mode.log"
  echo
}

run_one uefi $UEFI_FLAGS
run_one bios
