#!/usr/bin/env python3
"""Writes rtl/sage_font.sv: the letters of the terminal, 8x16 for 31 kHz and 8x8 for 15 kHz.
Usage: mkfont.py <spleen-8x16.bdf> <font8x8_basic.h> > rtl/sage_font.sv
8x16: Spleen (Frederic Cambus, BSD 2-Clause). 8x8: font8x8 (Daniel Hepper, public domain). The 32 characters from 00 are
the special graphics of the VT100, 5F to 7E; the lines are drawn here."""
import re, sys
big = {}
code = None
for l in open(sys.argv[1]):
    w = l.split()
    if not w: continue
    if w[0] == 'ENCODING': code = int(w[1])
    elif w[0] == 'BITMAP': big[code] = []; on = True
    elif w[0] == 'ENDCHAR': code = None
    elif code in big and re.fullmatch('[0-9A-Fa-f]{2}', w[0]): big[code].append(int(w[0], 16))
small = {}
for l in open(sys.argv[2]):
    m = re.search(r'\{(.*?)\}.*U\+([0-9A-F]{4})', l)
    if m: small[int(m[2], 16)] = [int('{:08b}'.format(int(x, 16))[::-1], 2) for x in m[1].split(',')]
f16 = [[0] * 16 for _ in range(128)]
f8 = [[0] * 8 for _ in range(128)]
for c in range(32, 127):
    f16[c] = big[c]; f8[c] = small[c]
def line(parts, h):
    """l r u d: halves of the lines, that cross in the middle"""
    mid = h // 2 - 1 + (h == 16); t = 1 + (h == 8) * 0
    o = [0] * h
    for y in range(h):
        if ('u' in parts and y <= mid) or ('d' in parts and y >= mid): o[y] |= 0x18
    if 'l' in parts: o[mid] |= 0xf8
    if 'r' in parts: o[mid] |= 0x1f
    return o
def scan(y, h): return [0xff if i == y else 0 for i in range(h)]
def half(rows): return [rows[2 * i] | rows[2 * i + 1] for i in range(8)]
G = {0x6a: 'lu', 0x6b: 'ld', 0x6c: 'rd', 0x6d: 'ru', 0x6e: 'lrud', 0x71: 'lr', 0x74: 'rud', 0x75: 'lud', 0x76: 'lru', 0x77: 'lrd', 0x78: 'ud'}
for c, p in G.items():
    f16[c - 0x5f] = line(p, 16); f8[c - 0x5f] = line(p, 8)
for c, y in ((0x6f, 0), (0x70, 4), (0x72, 12), (0x73, 15)):
    f16[c - 0x5f] = scan(y, 16); f8[c - 0x5f] = scan(y // 2, 8)
f16[1] = [0, 0, 0, 0x10, 0x38, 0x7c, 0xfe, 0x7c, 0x38, 0x10] + [0] * 6; f8[1] = [0, 0x10, 0x38, 0x7c, 0x38, 0x10, 0, 0]
f16[2] = [0x55, 0xaa] * 8; f8[2] = [0x55, 0xaa] * 4
for c, u in ((0x66, 0xb0), (0x67, 0xb1), (0x79, 0x2264), (0x7a, 0x2265), (0x7b, 0x3c0), (0x7c, 0x2260), (0x7d, 0xa3), (0x7e, 0xb7)):
    if u in big: f16[c - 0x5f] = big[u]; f8[c - 0x5f] = half(big[u])
    else: print('no', hex(u), file=sys.stderr)
print("""// Letters of the terminal: written by tools/mkfont.py, do not edit.
// 8x16 (31 kHz): Spleen, Copyright (c) 2018-2026, Frederic Cambus, BSD 2-Clause (LICENSE.spleen).
// 8x8 (15 kHz): font8x8 by Daniel Hepper, public domain. 00-1F: special graphics of the VT100.""")
for name, f, bits in (('sage_font16', f16, 4), ('sage_font8', f8, 3)):
    n = 7 + bits
    print(f"""
module {name}(
    input clk,
    input [{n-1}:0] a, // character and line
    output reg [7:0] q
);
    (* romstyle = "M9K" *) reg [7:0] rom[{1 << n}];
    always @(posedge clk)
        q <= rom[a];

    integer i;
    initial begin
        for (i = 0; i < {1 << n}; i = i + 1)
            rom[i] = 8'h00;""")
    for c in range(128):
        o = [f"rom[{(c << bits) + y}] = 8'h{v:02x};" for y, v in enumerate(f[c]) if v]
        for i in range(0, len(o), 6): print('        ' + ' '.join(o[i:i+6]))
    print("    end\nendmodule")
