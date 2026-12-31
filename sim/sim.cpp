// sim SAGE2.ROM a.dsk|- b.dsk|- seconds ["?text~keys" ...]
//   "?text~keys": when the text is in the last three written lines of the screen, it types the keys and looks for the next one. \r is Enter,
//   ^a Control-A, \e Escape, \u \d \l \R the arrows. With no keys the simulation ends 0.3 s later. "@t:keys" types them at that time.
//   "?text~!b=file~keys" puts that disk in the drive before
// env: SHOTS=t1,t2,.. SHOT=prefix TV=1, FAST=1 (disk), TURBO=1, RAM=0..3, KIND=0..2 (terminal), DIP=hex, WP=n, SPANISH=1, SAVEA= SAVEB= (images), SDLAT=clocks,
//      IO=1 (accesses to FFC000, but the serial status), IOFROM=t, BERR=1 (bus errors), SWAPAT=t:b=file (another disk at that time; SAVEOLD= the one before), ALL=t1,t2 (every access), WATCH=hex (writes to those 16 bytes), UART=0..2, SER=file (what the pin sends, 9600 or BAUD=), RX="t:text",
//      TEXTS=t1,.. (the screen at those times), STATUS=1, ECHO=1 (what goes to the terminal)
#include "Vtb.h"
#include "Vtb__Dpi.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
#include <unistd.h>
typedef std::vector<unsigned char> V;
static V rd(const char *n) { V d; if (!strcmp(n, "-")) return d; FILE *f = fopen(n, "rb"); if (!f) { perror(n); exit(1); } fseek(f, 0, SEEK_END); d.resize(ftell(f)); rewind(f); if (fread(d.data(), 1, d.size(), f) != d.size()) exit(1); fclose(f); return d; }
static const char *env(const char *n, const char *d) { const char *e = getenv(n); return e ? e : d; }
struct K { double t; int code; bool down; };
static std::map<char, int> ps2() {
    std::map<char, int> m; const char *l = "abcdefghijklmnopqrstuvwxyz";
    int c[] = {0x1c,0x32,0x21,0x23,0x24,0x2b,0x34,0x33,0x43,0x3b,0x42,0x4b,0x3a,0x31,0x44,0x4d,0x15,0x2d,0x1b,0x2c,0x3c,0x2a,0x1d,0x22,0x35,0x1a};
    for (int i = 0; i < 26; i++) { m[l[i]] = c[i]; m[l[i] - 32] = c[i] | 0x1000; }
    const char *d = "0123456789", *s = ")!@#$%^&*("; int e[] = {0x45,0x16,0x1e,0x26,0x25,0x2e,0x36,0x3d,0x3e,0x46};
    for (int i = 0; i < 10; i++) { m[d[i]] = e[i]; m[s[i]] = e[i] | 0x1000; }
    m[' '] = 0x29; m['\r'] = 0x5a; m['.'] = 0x49; m[','] = 0x41; m['/'] = 0x4a; m['?'] = 0x104a; m[':'] = 0x104c; m[';'] = 0x4c; m['='] = 0x55;
    m['+'] = 0x1055; m['-'] = 0x4e; m['_'] = 0x104e; m['"'] = 0x1052; m['\''] = 0x52; m['<'] = 0x1041; m['>'] = 0x1049; m['\\'] = 0x5d; m['['] = 0x54; m[']'] = 0x5b; m[27] = 0x76;
    m[1] = 0x175; m[2] = 0x172; m[3] = 0x16b; m[4] = 0x174;
    return m;
}
static std::vector<double> list(const char *n) { std::vector<double> v; if (getenv(n)) for (char *p = strtok(strdup(getenv(n)), ","); p; p = strtok(0, ",")) v.push_back(atof(p)); return v; }
static std::string line(int y) { std::string s; for (int x = 0; x < 80; x++) { int c = cell_at(y * 80 + x) & 127; s += c < 32 ? '#' : (char)c; } while (s.size() && s.back() == ' ') s.pop_back(); return s; }
static void text() { for (int y = 0; y < 25; y++) printf("|%s\n", line(y).c_str()); printf("cursor %d,%d\n", look(2), look(3)); }

int main(int c, char **v) {
    Verilated::commandArgs(c, v); Vtb t; svSetScope(svGetScopeFromName("TOP.tb"));
    V rom = rd(v[1]), img[2] = {rd(v[2]), rd(v[3])}; double S = atof(v[4]); auto map = ps2();
    std::vector<K> ks; size_t ki = 0; std::vector<std::pair<std::string, std::string>> script; size_t si = 0; double next = 0;
    auto type = [&](double at, const char *q) {
        for (; *q; q++) {
            char ch = *q;
            if (ch == '\\' && q[1]) { q++; ch = *q == 'r' ? '\r' : *q == 'e' ? 27 : *q == 'u' ? 1 : *q == 'd' ? 2 : *q == 'l' ? 3 : *q == 'R' ? 4 : *q; }
            else if (ch == '^' && q[1] >= 'a') { ks.push_back({at, 0x14, true}); ks.push_back({at + .01, map[q[1]], true}); ks.push_back({at + .02, map[q[1]], false}); ks.push_back({at + .03, 0x14, false}); at += .04; q++; continue; }
            int k = map[ch]; if (k & 0x1000) ks.push_back({at, 0x12, true});
            ks.push_back({at + .005, k & 0xfff, true}); ks.push_back({at + .015, k & 0xfff, false}); if (k & 0x1000) ks.push_back({at + .018, 0x12, false}); at += .02;
        }
        return at;
    };
    for (int i = 5; i < c; i++) { if (v[i][0] == '?') { std::string w = v[i] + 1; size_t p = w.find('~'); script.push_back({w.substr(0, p), p == std::string::npos ? "" : w.substr(p + 1)}); } else if (v[i][0] == '@') type(atof(v[i] + 1), strchr(v[i], ':') + 1); }
    auto shots = list("SHOTS"), texts = list("TEXTS"); size_t hi = 0, xi = 0;
    bool io = getenv("IO"), berr = getenv("BERR"), st = getenv("STATUS"), echo = getenv("ECHO"); double iofrom = atof(env("IOFROM", "0"));
    t.tv = getenv("TV") != 0; t.monitor = atoi(env("MONITOR", "0")); t.opt_fast_disk = getenv("FAST") != 0; t.opt_turbo = getenv("TURBO") != 0; t.opt_ram = atoi(env("RAM", "0")); t.opt_kind = atoi(env("KIND", "0"));
    t.switches_a = strtol(env("DIP", "e7"), 0, 16); t.switches_b = 7; t.opt_wprot = atoi(env("WP", "0")); t.opt_spanish = getenv("SPANISH") != 0; t.opt_uart = atoi(env("UART", "0")); t.rxd = 1; t.reset_in = 1; t.locked = 0;
    const double HZ = 84e6; long n = 0, start = 0, nv = 0; size_t rp = 0; int mount = 0; double T0 = 0;
    const long sdlat = atol(env("SDLAT", "20000")); int sdst = 0, unit = 0; long sdcnt = 0; bool sw = false; unsigned lba = 0; long blocks[2] = {0}, wblocks[2] = {0}; int swapped = 0;
    FILE *ser = getenv("SER") ? fopen(getenv("SER"), "wb") : 0; double baud = atof(env("BAUD", "9600")), txt = -1, rxt = 1e9; int txb = 0, txs = 0; std::string rxs;
    if (getenv("RX")) { rxt = atof(getenv("RX")); rxs = strchr(getenv("RX"), ':') + 1; for (size_t i; (i = rxs.find("\\r")) != std::string::npos;) rxs.replace(i, 2, "\r"); }
    const int W = 700, H = 500; std::vector<unsigned char> fb(W * H * 3); int px = 0, py = 0, w = 0, nshot = 0; bool phs = true, pvs = true, want = false, cap = false, rowhas = false;
    long lines = 0, llines = 0, lineclk = 0, lastline = 0, hslow = 0, lasths = 0, bells = 0; int sec = 0; bool pb = false; std::string ec;
    while (true) {
        t.clk = 0; t.clk_v = 0; t.rom_wr = 0; t.sd_buff_wr = 0; t.key_strobe = 0; t.eval();
        if (n == 20) t.locked = 1;
        if (n > 100 && rp < rom.size() && n % 4 == 0) { t.rom_wr = 1; t.rom_addr = rp; t.rom_din = rom[rp++]; }
        if (rp == rom.size() && !mount) { mount = 1; start = n; }
        for (int u = 0; u < 2; u++) if (start && n == start + 10 + 20 * u && img[u].size()) { t.img_mounted = 1 << u; t.img_size = img[u].size(); } else if (start && n == start + 20 + 20 * u) t.img_mounted = 0;
        if (start && n == start + 30000) { t.reset_in = 0; T0 = n / HZ; }
        double tm = n / HZ - T0; bool on = !t.reset_in;
        if (swapped && !--swapped) t.img_mounted = 0;
        static double sat = atof(env("SWAPAT", "1e9")); if (on && tm >= sat) { sat = 1e9; const char *q = strchr(getenv("SWAPAT"), ':') + 1; int u = q[0] - 'a'; if (getenv("SAVEOLD")) { FILE *f = fopen(getenv("SAVEOLD"), "wb"); fwrite(img[u].data(), 1, img[u].size(), f); fclose(f); } img[u] = rd(q + 2); t.img_size = img[u].size(); t.img_mounted = 1 << u; swapped = 2; printf("%.2f: another disk in %d\n", tm, u); }
        if (sdst == 0) { if (t.sd_rd || t.sd_wr) { sw = t.sd_wr; unit = (t.sd_rd | t.sd_wr) & 1 ? 0 : 1; lba = t.sd_lba; sdst = 1; sdcnt = sdlat; blocks[unit]++; wblocks[unit] += sw; } }
        else if (sdst == 1) { if (!--sdcnt) { t.sd_ack = 1; sdst = 2; sdcnt = 0; t.sd_buff_addr = 0; } }
        else { long b = sdcnt >> 4, p = sdcnt & 15; if (b < 512) { if (p == 0) t.sd_buff_addr = b; size_t o = (size_t)lba * 512 + b; if (!sw && p == 4) t.sd_buff_dout = o < img[unit].size() ? img[unit][o] : 0; if (!sw && p == 6) t.sd_buff_wr = 1; if (sw && p == 8 && o < img[unit].size()) img[unit][o] = t.sd_buff_din; sdcnt++; } else { t.sd_ack = 0; sdst = 0; } }
        if (on && ki < ks.size() && tm >= ks[ki].t) { t.key_strobe = 1; t.key_code = ks[ki].code & 255; t.key_extended = ks[ki].code >> 8 & 1; t.key_pressed = ks[ki].down; ki++; }
        if (on && tm >= rxt) { double b = (tm - rxt) * baud; size_t ch = (size_t)(b / 11); double r = b - ch * 11.0; if (ch >= rxs.size()) { t.rxd = 1; rxt = 1e9; } else { int bi = (int)r; t.rxd = bi == 0 ? 0 : bi <= 8 ? (rxs[ch] >> (bi - 1)) & 1 : 1; } }
        t.clk = 1; bool vid = (n + 1) * 3 / 10 != n * 3 / 10 && (want || cap || tm > S - .06 || (hi < shots.size() && tm > shots[hi] - .06)); /* the picture only when somebody looks */ if (vid) t.clk_v = 1; t.eval(); n++;
        if (ser && on) { if (txt < 0) { if (!t.txd) { txt = tm; txb = 0; txs = 0; } } else if ((tm - txt) * baud >= txb + 1.5) { if (txb < 8) { txs |= t.txd << txb; txb++; } else { fputc(txs, ser); fflush(ser); txt = -1; } } }
        if (t.bell) bells++;
        if (echo && t.dbg_char) { int d = t.dbg_char_data; if (d >= 32 && d < 127) putchar(d); else if (d == 10) printf("\n"); else if (d && d != 13) printf("<%02X>", d); fflush(stdout); }
        if (vid) {
            lineclk++; if (!t.hs) hslow++;
            if (!t.hs && phs) { px = 0; if (rowhas) py++; rowhas = false; lines++; lastline = lineclk; lineclk = 0; lasths = hslow; hslow = 0; }
            if (!t.vs && pvs) { llines = lines; lines = 0; if (cap) { char nm[300]; snprintf(nm, 300, "%s%d.ppm", env("SHOT", "shot"), ++nshot); FILE *f = fopen(nm, "wb"); fprintf(f, "P6 %d %d 255\n", w, py); for (int y = 0; y < py; y++) fwrite(&fb[y * W * 3], 1, w * 3, f); fclose(f); cap = false; } py = 0; w = 0; if (want) { want = false; cap = true; } }
            phs = t.hs; pvs = t.vs; static int half = 0; half ^= 1;
            if (!t.hb && !t.vb && py < H && px < W && (!t.tv || half)) { rowhas = true; int i = (py * W + px) * 3; fb[i] = t.r * 4; fb[i + 1] = t.g * 4; fb[i + 2] = t.b * 4; px++; if (px > w) w = px; }
        }
        static int late = 0; static unsigned la; static int lds; static double lt;
        if (late && !--late) printf("%.6f R %06X %04X %d\n", lt, la, t.dbg_data, lds);
        if (io && on && tm >= iofrom && (t.dbg_rd || t.dbg_wr) && t.dbg_addr >= 0xff0000 && t.dbg_addr != 0xffc073 && t.dbg_addr != 0xffc071) { if (t.dbg_wr) printf("%.6f W %06X %04X %d\n", tm, t.dbg_addr, t.dbg_data, t.dbg_ds); else { late = 4; la = t.dbg_addr; lds = t.dbg_ds; lt = tm; } }
        static double af = atof(env("ALL", "1e9")), at = strchr(env("ALL", ""), ',') ? atof(strchr(getenv("ALL"), ',') + 1) : 0; static int al = 0; static unsigned aa;
        if (al && !--al) printf("%.6f r %06X %04X\n", tm, aa, t.dbg_data);
        if (tm >= af && tm <= at && (t.dbg_rd || t.dbg_wr)) { if (t.dbg_wr) printf("%.6f w %06X %04X %d\n", tm, t.dbg_addr, t.dbg_data, t.dbg_ds); else { al = t.dbg_addr >= 0xff0000 ? 4 : 11; aa = t.dbg_addr; } }
        static unsigned w0 = strtoul(env("WATCH", "ffffffff"), 0, 16); static std::vector<std::pair<unsigned, double>> pcs; if (w0 != 0xffffffff) { if (t.dbg_rd) { pcs.push_back({t.dbg_addr, tm}); if (pcs.size() > 4000) pcs.erase(pcs.begin(), pcs.begin() + 3960); } if (t.dbg_wr && t.dbg_addr >= w0 && t.dbg_addr < w0 + 16) { printf("%.6f W %06X %04X %d after", tm, t.dbg_addr, t.dbg_data, t.dbg_ds); for (size_t i = pcs.size() > 14 ? pcs.size() - 14 : 0; i < pcs.size(); i++) printf(" %06X", pcs[i].first); printf("\n"); } }
        if (berr && t.dbg_berr && !pb) { printf("%.6f bus error %06X\n", tm, t.dbg_addr); fflush(stdout); } pb = t.dbg_berr;
        if (st && on && tm >= sec) { fprintf(stderr, "%d s, A %06X, disk %ld/%ld\n", sec, t.dbg_addr, blocks[0], blocks[1]); sec++; }
        if (on && hi < shots.size() && tm >= shots[hi]) { hi++; want = true; }
        if (on && si < script.size() && n % 2000000 == 0 && ki == ks.size() && tm > next) {
            std::string all; int found = 0;
            for (int y = 23; y >= 0 && found < 3; y--) { std::string l = line(y); if (l.size()) { found++; all = l + "\n" + all; } }
            if (all.find(script[si].first) != std::string::npos) { std::string k = script[si].second; printf("%.2f: %s -> %s\n", tm, script[si].first.c_str(), k.c_str()); fflush(stdout);
                if (k[0] == '!') { size_t p = k.find('~'); int u = k[1] - 'a'; img[u] = rd(k.substr(3, p - 3).c_str()); t.img_size = img[u].size(); t.img_mounted = 1 << u; swapped = 10; k = k.substr(p + 1); }
                if (k.empty()) S = tm + .3; ks.clear(); ki = 0; next = type(tm + .05, k.c_str()) + .15; si++; }
        }
        if (on && xi < texts.size() && tm >= texts[xi]) { xi++; printf("---- %.2f\n", tm); text(); fflush(stdout); }
        if (on && tm >= S && !cap && !want) break;
    }
    text();
    printf("A %06X, %ld lines of %ld clocks, hsync %ld; bells %ld; SDRAM errors %d, refresh %d; %u cycles of the memory, %u waited; disk %ld (%ld written), %ld (%ld written)\n",
        t.dbg_addr, llines, lastline, lasths, bells, look(0), look(1), t.cycles, t.waits, blocks[0], wblocks[0], blocks[1], wblocks[1]);
    for (int u = 0; u < 2; u++) { const char *e = getenv(u ? "SAVEB" : "SAVEA"); if (e) { FILE *f = fopen(e, "wb"); fwrite(img[u].data(), 1, img[u].size(), f); fclose(f); } }
    fflush(0); _exit(0);
}
