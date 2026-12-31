// top SAGE2.ROM|- seconds picture.ppm [switches, 10 for 15 kHz and 50 without composite sync, and the options of the OSD]: sends the ROM as the firmware does, or not, opens the OSD and takes what the VGA pins give
#include "Vtb_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
static Vtb_top t; static long n = 0; static const int W = 1700, H = 700; static std::vector<unsigned char> fb(W * H * 3);
static int x = 0, y = 0, wide = 0; static bool ph = 1, pv = 1, pp = 0; static long hsn = 0, vsn = 0, hper = 0, hlast = 0, vlast = 0, vper = 0; static long hlow = 0, vlow = 0, hw = 0, vw = 0;
static long hmin = 1 << 30, hmax = 0; static int h = 0;
static void clk() {
    t.clk = 0; t.eval(); t.clk = 1; t.eval(); n++;
    // widths of the syncs, and where the first light is after them
    if (!t.hs) hlow++; else if (hlow) { hw = hlow; hlow = 0; }
    if (!t.vs) vlow++; else if (vlow) { vw = vlow; vlow = 0; }
    if (t.hs != ph) { if (!t.hs) { hsn++; hper = n - hlast; if (hper < hmin) hmin = hper; if (hper > hmax) hmax = hper; hlast = n; x = 0; y++; } ph = t.hs; }
    if (t.vs != pv) { if (!t.vs) { vsn++; vper = n - vlast; vlast = n; h = y; y = 0; } pv = t.vs; }
    if (t.pixel && !pp) { if (x < W && y < H) { int i = (y * W + x) * 3; fb[i] = t.r * 4; fb[i + 1] = t.g * 4; fb[i + 2] = t.b * 4; } x++; }
    pp = t.pixel;
}
static void byte(int b) { for (int i = 7; i >= 0; i--) { t.sck = 0; t.di = b >> i & 1; for (int k = 0; k < 4; k++) clk(); t.sck = 1; for (int k = 0; k < 4; k++) clk(); } t.sck = 0; clk(); }
static void sel(int which, bool on) { for (int i = 0; i < 20; i++) clk(); (which == 2 ? t.ss2 : t.ss3) = !on; for (int i = 0; i < 20; i++) clk(); }
int main(int c, char **v) {
    double s = atof(v[2]); t.ss2 = t.ss3 = 1; t.conf = 1; t.sck = 0; for (int i = 0; i < 3000; i++) clk();
    if (c > 4) { t.conf = 0; for (int i = 0; i < 20; i++) clk(); byte(0x01); byte(strtol(v[4], 0, 16)); for (int i = 0; i < 20; i++) clk(); t.conf = 1; for (int i = 0; i < 20; i++) clk(); }
    if (c > 5) { unsigned o = strtoul(v[5], 0, 16); t.conf = 0; for (int i = 0; i < 20; i++) clk(); byte(0x1e); for (int i = 0; i < 4; i++) byte(o >> (8 * i) & 255); for (int i = 0; i < 20; i++) clk(); t.conf = 1; for (int i = 0; i < 20; i++) clk(); }
    if (strcmp(v[1], "-")) {
        FILE *f = fopen(v[1], "rb"); int b;
        sel(2, 1); byte(0x55); byte(0); sel(2, 0); sel(2, 1); byte(0x53); byte(0xff); sel(2, 0);
        sel(2, 1); byte(0x54); while ((b = fgetc(f)) >= 0) byte(b); sel(2, 0); sel(2, 1); byte(0x53); byte(0); sel(2, 0); fclose(f);
    }
    sel(3, 1); byte(0x41); sel(3, 0);
    for (int l = 0; l < 16; l++) { sel(3, 1); byte(0x20 | l); for (int i = 0; i < 256; i++) byte(i & 16 ? 0x7e : 0x18); sel(3, 0); }
    // the lines and the frames of the last 0.1 s
    while (n < (s - .1) * 84000000) clk();
    hmin = 1 << 30; hmax = 0; long v0 = vsn; while (n < s * 84000000) clk();
    printf("line from %ld to %ld clocks, %ld frames in 0.1 s\n", hmin, hmax, vsn - v0);
    printf("horizontal %.2f kHz, vertical %.2f Hz, %d lines, %ld and %ld syncs, reset %d, led %d\n", hper ? 84000. / hper : 0, vper ? 84000000. / vper : 0, h, hsn, vsn, t.resetting, t.led);
    printf("horizontal sync %.2f us, vertical sync %.1f us\n", hw / 84., vw / 84.);
    FILE *f = fopen(v[3], "wb"); fprintf(f, "P6 %d %d 255\n", W, H); fwrite(fb.data(), 1, fb.size(), f); fclose(f); fflush(0); _Exit(0);
}
