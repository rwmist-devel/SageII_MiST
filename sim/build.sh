#!/bin/bash
# sim/build.sh <folder>: builds the simulation of the machine. It needs verilator
set -e
P="$(cd "$(dirname "$0")/.." && pwd)"; mkdir -p "$1/fx"; cd "$1"
cp $P/fx68k/*.mem .
# packed structs, so that Verilator can break the false loops (sim/fx68k.vlt)
for f in fx68k fx68kAlu uaddrPla; do sed "s/typedef struct {/typedef struct packed {/" $P/fx68k/$f.sv > fx/$f.sv; done
verilator --cc --exe --build -j 2 -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wno-MULTIDRIVEN -Wno-LATCH -Wno-UNOPTFLAT \
    --x-initial fast --x-assign fast --no-assert -MAKEFLAGS "OPT_FAST=-O3 OPT_SLOW=-O1 OPT_GLOBAL=-O3" --top-module tb --Mdir obj \
    -CFLAGS "-O3 -march=native" $P/sim/fx68k.vlt fx/{fx68k,fx68kAlu,uaddrPla}.sv \
    $P/rtl/{sage2,sage_chips,sage_term,sage_kbd,sage_fdc,sage_video,sage_screen,sage_font,sdram_sage}.sv \
    $P/sim/{tb,sdram_chip}.sv $P/sim/sim.cpp -o sim > verilator.log 2>&1 || { grep -E '%Error|error:' verilator.log | head -20; exit 1; }
