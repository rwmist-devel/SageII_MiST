// term <kind>: reads bytes from the standard input, and writes the screen (25 lines of characters and 25 of attributes), the cursor,
// what the terminal answers, and the most clocks that a character has taken
#include "Vterm.h"
#include "Vterm__Dpi.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <string>
int main(int c, char **v) {
    Vterm t; svSetScope(svGetScopeFromName("TOP.term")); int most = 0, bells = 0; std::string back;
    auto step = [&] { t.clk = 0; t.eval(); t.tx_take = t.tx_ready; if (t.tx_ready) { char b[8]; snprintf(b, 8, "%02x", t.tx_data); back += b; } t.clk = 1; t.eval(); t.stb = 0; t.key_stb = 0; bells += t.bell; };
    t.kind = atoi(v[1]); t.reset = 1; step(); step(); t.reset = 0; for (int i = 0; i < 3000; i++) step();
    int ch; bool key = false; while ((ch = getchar()) != EOF) { if (ch == 255) { key = true; continue; } if (key) { key = false; t.key = ch; t.key_stb = 1; } else { t.data = ch; t.stb = 1; } int n = 0; do { step(); n++; } while (t.busy || n < 12); if (n > most) most = n; }
    for (int i = 0; i < 8; i++) step(); // the last cell is still on its way
    for (int k = 0; k < 2; k++) for (int y = 0; y < 25; y++) { for (int x = 0; x < 80; x++) { int d = cell_at(y * 80 + x); putchar(k ? "0123456789abcdef"[d >> 8 & 15] : (d & 255) < 32 ? (d & 255) + 0xc0 : d & 255); } putchar('\n'); }
    printf("%d %d %d\n%s\n%d %d\n", t.cur_row, t.cur_col, t.cur_shape, back.c_str(), most, bells);
}
