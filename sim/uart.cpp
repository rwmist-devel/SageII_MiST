// Every format of the 8251: what goes out of one gets to the other
#include "Vuart.h"
#include <cstdio>
int main() {
    Vuart t; long n = 0; int bad = 0, sent = 0;
    auto step = [&] { t.clk = 0; t.eval(); t.tick = n++ % 6 == 0; t.clk = 1; t.eval(); t.wr = t.rd = 0; };
    auto wr = [&](int who, int a, int d) { t.wr = who; t.a = a; t.din = d; step(); step(); step(); };
    auto st = [&](int who) { t.a = 1; step(); return who ? t.q1 : t.q0; };
    t.reset = 1; step(); t.reset = 0;
    for (int m = 0; m < 256; m++) {
        if ((m & 3) != 2 && (m & 3) != 3) continue; if (!(m & 0xc0)) continue;
        for (int i = 0; i < 3; i++) wr(3, 1, 0); wr(3, 1, 0x40); wr(3, 1, m); wr(3, 1, 0x37);
        int mask = 0xff >> (3 - (m >> 2 & 3));
        for (int k = 0; k < 6; k++) {
            int d = (k * 73 + m * 5 + 1) & 255; wr(1, 0, d); sent++; long limit = n + 20000; while (!(st(1) & 2) && n < limit);
            int s = st(1); t.a = 0; t.eval(); int got = t.q1; t.rd = 2; step(); if (got != (d & mask) || (s & 0x38)) { if (bad++ < 5) printf("mode %02X %02X -> %02X, status %02X\n", m, d, got, s); }
        }
        while (!(st(0) & 4)); for (int i = 0; i < 2000; i++) step();
    }
    printf("%d characters, %d bad\n", sent, bad);
}
