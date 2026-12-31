// The firmware through the SPI, a user that changes disks, and a program that reads, writes and formats at random
#include "Vsd_tb.h"
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <random>
typedef std::vector<unsigned char> V;
int main(int argc, char **argv) {
    std::mt19937 g(atoi(argv[1])); long N = atol(argv[2]) * 1000000L;
    auto R = [&](int n) { return (int)(g() % n); };
    const int sizes[] = {655360, 655360, 655360, 409600, 819200, 327680, 1000};
    Vsd_tb t; bool valid[2] = {}, umounted = false; long gen[2] = {}, n = 0; V img[2];
    long raw = 0, none = 0, range = 0, cross = 0, other = 0, data = 0, moved = 0, dropped = 0, w[2] = {}, rd = 0, swaps = 0, cmds[3] = {}, good[3] = {}, notready = 0, resets = 0, stuck = 0;
    // ---- the program
    struct Cmd { int kind = -1, unit = 0, side = 0, cyl = 0, first = 1, tag = 0; long gen = -1; } c, last; // kind 0 read, 1 write, 2 format
    std::vector<int> bytes; size_t bi = 0; int step = 0, count = 0, limit = 0, cylnow[2] = {0, 0}, res0 = -1; long quiet = 0, rest = 0; int bus = 0, tagn = 1; long rdylow = 0, freshigh = 0, rstn = 0;
    bool pend = false; unsigned plba = 0; int pmask = 0;
    enum { IDLE, SEND, RUN };
    int geo[2] = {8, 8}, base[2] = {1, 1}, sides[2] = {2, 2};
    auto cpu = [&] {
        t.rd = t.wr = 0;
        if (rdylow && !--rdylow) t.rdy = 1;
        if (freshigh && !--freshigh) t.fres = 0;
        if (rstn && !--rstn) t.reset = 0;
        if (t.tc && !R(4)) t.tc = 0;
        if (n > 1000 && !R(400000)) { t.reset = 1; rstn = 3 + R(40); resets++; step = IDLE; rest = R(3000); return; }
        if (n > 1000 && !R(500000)) { t.fres = 1; freshigh = 10; step = IDLE; rest = 200; return; }
        if (!R(600000)) { t.rdy = 0; rdylow = 500; }
        if (!R(300000)) t.sel = 1 + R(3); // it chooses another drive in the middle
        if (rest) { rest--; return; }
        if (++bus < 6) return;
        bus = 0; int s = t.status; quiet++;
        if (step == IDLE) {
            if ((s & 0xd0) == 0xd0) { t.rd = 1; return; } // an old result
            if ((s & 0xf0) != 0x80) { if (quiet > 60000) { stuck++; t.fres = 1; freshigh = 10; quiet = 0; } return; }
            quiet = 0; c = Cmd(); c.unit = R(2); c.side = R(2); c.kind = R(5) < 2 ? 1 : R(2) ? 2 : 0; c.tag = tagn; tagn = tagn % 250 + 1;
            t.sel = 1 << c.unit; t.rdy = 1; rdylow = 0; c.cyl = cylnow[c.unit]; int b = base[c.unit], sp = geo[c.unit];
            bytes.clear(); bi = 0; count = 0;
            if (!R(3)) { c.kind = 3; int to = R(5); cylnow[c.unit] = to; bytes = {0x0f, c.side << 2, to}; }
            else if (c.kind == 2) { bytes = {0x4d, c.side << 2, 2, sp, 0x42, c.tag}; limit = sp * 4; }
            else { int first = R(sp); c.first = first; int k = 1 + R(3); if (first + k > sp) k = sp - first; bytes = {c.kind ? 0x45 : 0x46, c.side << 2, c.cyl, c.side, first + b, 2, sp - 1 + b, 0x2a, 255}; limit = k * 512 - (R(4) ? 0 : R(300)); }
            step = SEND; return;
        }
        if (step == SEND) {
            if ((s & 0xc0) != 0x80) { if (quiet > 60000) { step = IDLE; } return; }
            t.din = bytes[bi++]; t.wr = 1; quiet = 0;
            if (bi == bytes.size()) { c.gen = gen[c.unit]; if (c.kind < 3) { cmds[c.kind]++; last = c; } step = RUN; res0 = -1; }
            return;
        }
        if (c.kind == 3) { if (!t.int_n) { bytes = {8}; bi = 0; c.kind = 4; } else if (quiet > 100000) step = IDLE; if (c.kind == 4) { t.din = 8; t.wr = 1; step = IDLE; rest = 20; } return; }
        if (t.int_n) { if (quiet > 150000) { t.rdy = 0; rdylow = 60; quiet = 0; if (R(3) == 0) step = IDLE; } return; }
        quiet = 0;
        if (!(s & 0x20)) { // result
            if (s & 0x40) { if (res0 < 0) { res0 = t.dout; if ((res0 & 0xc0) == 0) good[c.kind]++; if (res0 & 8) notready++; } t.rd = 1; } else step = IDLE;
            if (!(s & 0x10)) step = IDLE;
            return;
        }
        if (c.kind == 0) t.rd = 1;
        else if (c.kind == 1) { t.din = c.tag; t.wr = 1; }
        else { int i = count & 3, sp = geo[c.unit]; t.din = i == 0 ? c.cyl : i == 1 ? c.side : i == 2 ? count / 4 % sp + base[c.unit] : 2; t.wr = 1; }
        if (++count == limit && c.kind != 2) t.tc = 1;
        if (!R(200000)) step = IDLE;
    };
    auto clk = [&] {
        t.clk = 0; t.eval(); cpu(); t.eval(); t.clk = 1; t.eval(); n++;
        // a request does not move or go away before its answer
        int m = t.rq_rd | t.rq_wr << 2;
        if (pend && !t.ack) { if (!m) dropped++; else if (m != pmask || t.lba != plba) moved++; }
        pend = m && !t.ack; plba = t.lba; pmask = m;
    };
    auto run = [&](int k) { while (k--) clk(); };
    auto sel = [&](int v) { t.ss = !v; run(3); };
    auto spi = [&](int b) { int r = 0; for (int i = 7; i >= 0; i--) { t.mosi = b >> i & 1; run(1); r = r << 1 | t.miso; t.sck = 1; t.eval(); run(1); t.sck = 0; t.eval(); } run(2); return r; };
    t.ss = 1; t.sck = 0; t.sel = 0; t.rdy = 1; t.fast = 1; t.reset = 1; rstn = 100; run(300);
    long next = 2000;
    while (n < N) {
        run(R(900));
        if (n > next) {
            next = n + 500 + R(R(3) ? 300000 : 20000); int d = R(2); gen[d]++; swaps++; t.fast = R(6) != 0; t.wprot = R(8) ? 0 : R(4);
            if (!R(5)) { valid[d] = false; if (!d) umounted = true; img[d].clear(); } else { valid[d] = true; img[d].assign(sizes[R(7)], 0); }
            if (!R(3)) umounted = false; // as if the image 0 had never been used
            size_t s = valid[d] ? img[d].size() : 0; geo[d] = s == 409600 || s == 819200 ? 10 : 8; base[d] = geo[d] == 8;
            sel(1); spi(0x1d); for (int i = 0; i < 8; i++) spi((uint64_t)s >> (8 * i) & 255); sel(0);
            sel(1); spi(0x1c); spi(d); sel(0);
        }
        sel(1); spi(0x16); int k = spi(0), d = spi(0) & 15; uint32_t lba = 0; for (int i = 0; i < 4; i++) lba = lba << 8 | spi(0); sel(0);
        if (d > 1) continue;
        if ((k & 3) == 2) {
            sel(1); spi(0x23); spi(d); sel(0); w[d]++;
            if (!valid[d]) { none++; if (!d && !umounted) raw++; } else if ((size_t)lba * 512 >= img[d].size()) range++;
            if (valid[d] && last.gen != gen[last.unit] && d == last.unit) cross++;
            if (d != last.unit) other++;
            sel(1); spi(0x18); int bad = 0, end = 0; for (int i = 0; i < 512; i++) { int b = spi(0); if (b == 0 && last.kind == 1) end = 1; else if (b != last.tag || end) bad = 1; } data += bad; sel(0);
        } else if ((k & 3) == 1) {
            sel(1); spi(0x23); spi(d); sel(0); rd++;
            sel(1); spi(0x17); for (int i = 0; i < 512; i++) spi(251 + R(5)); sel(0);
        }
    }
    long bad = raw + none + range + cross + other + data + moved + dropped;
    printf("seed %s: %ld/%ld/%ld commands to read/write/format, %ld/%ld/%ld good, %ld not ready, %ld resets, %ld disk changes, %ld reads, %ld+%ld writes, %ld stuck\n"
        "   WRONG: to the card %ld, without a file %ld, out of it %ld, in the next disk %ld, in the other drive %ld, other data %ld, requests that move %ld, that go away %ld\n",
        argv[1], cmds[0], cmds[1], cmds[2], good[0], good[1], good[2], notready, resets, swaps, rd, w[0], w[1], stuck, raw, none, range, cross, other, data, moved, dropped);
    return bad != 0;
}
