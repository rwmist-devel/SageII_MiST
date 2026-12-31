#!/bin/bash
# sim/build_top.sh <folder>: the complete top of the Poseidon, with the OSD, the ROM sent by SPI and the VGA pins
set -e
P="$(cd "$(dirname "$0")/.." && pwd)"; mkdir -p "$1/fx"; cd "$1"
M=$P/mist-modules
cp $P/fx68k/*.mem .
for f in fx68k fx68kAlu uaddrPla; do sed "s/typedef struct {/typedef struct packed {/" $P/fx68k/$f.sv > fx/$f.sv; done
# nor registers with high impedance: nobody reads SPI_DO here
sed "s/1.b[zZ]/1'b0/g" $P/rtl/user_io_sd.v > user_io_sd.v
for f in data_io; do sed "s/1'b[zZ]/1'b0/g" $M/$f.v > $f.v; done
# Verilator puts this counter to 0 in each clock, and the OSD would be narrow at 15 kHz
sed 's/reg \[15:0\] cnt = 0;/reg [15:0] cnt;/' $M/osd.v > osd.v
echo '`define BUILD_DATE "simula"' > build_id.v
# Verilator does not take a bit select of this module, that here has the same width on both sides
sed 's/, d\[IN_DEPTH-1 -:n\]//' $M/scandoubler/scandoubler_scaledepth.v > scandoubler_scaledepth.v
verilator --cc --exe --build -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN -Wno-LATCH -Wno-UNOPTFLAT -Wno-MODDUP \
    -DPOSEIDON=1 -DI2S_AUDIO=1 -DBIG_OSD=1 --x-initial fast --x-assign fast --no-assert --top-module tb_top --Mdir obj -I. -CFLAGS "-O3 -march=native" \
    $P/sim/fx68k.vlt fx/{fx68k,fx68kAlu,uaddrPla}.sv $P/rtl/{sage2,sage_chips,sage_term,sage_kbd,sage_fdc,sage_video,sage_screen,sage_font,sdram_sage}.sv \
    user_io_sd.v data_io.v osd.v $M/{mist_video,rgb2ypbpr,i2s,video_cleaner}.v $M/cofi.sv $(ls $M/scandoubler/*.v | grep -v scaledepth) scandoubler_scaledepth.v \
    $P/rtl/sage2_mist_top.sv $P/sim/{top,sdram_chip}.sv $P/sim/top.cpp -o top > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log | head -20; exit 1; }
