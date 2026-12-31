#!/bin/bash
# The floppy controller and user_io_sd with a model of the firmware, at random: programs that write and format,
# resets, and disks that change at any moment. No write can go to the card, to an image without a file or to
# another disk, and no request can move or go away before its answer.
#   sim/sd.sh /tmp/sd [seeds]            FDC=file USER_IO=file MODULE=name: with other versions of them
cd "$(dirname "$0")/.."
OUT="${1:-$(mktemp -d)}"; mkdir -p "$OUT"; P="$PWD"
sed "s/1'b[zZ]/1'b1/" "${USER_IO:-rtl/user_io_sd.v}" > "$OUT/user_io.v"
verilator --cc --exe --build -j 2 -O3 --x-assign unique --x-initial unique -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-BLKANDNBLK -Wno-COMBDLY \
    -DUSER_IO="${MODULE:-user_io_sd}" --top-module sd_tb --Mdir "$OUT/obj" -CFLAGS "-O3 -march=native" "$P/sim/sd_tb.sv" "$OUT/user_io.v" "${FDC:-rtl/sage_fdc.sv}" "$P/sim/sd_tb.cpp" > "$OUT/log" 2>&1 \
    || { grep -E 'rror' "$OUT/log" | head; exit 1; }
F=0; for s in $(seq ${2:-3}); do "$OUT/obj/Vsd_tb" $s ${CLOCKS:-40} || F=1; done; exit $F
