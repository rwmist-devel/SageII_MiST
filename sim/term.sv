// The terminal alone, with its memory
module term(input clk, input reset, input [1:0] kind, input stb, input [7:0] data, input key_stb, input [7:0] key, input tx_take,
    output [7:0] tx_data, output tx_ready, output [4:0] cur_row, output [6:0] cur_col, output [1:0] cur_shape, output busy, output bell);
    wire we; wire [10:0] a; wire [11:0] d, q;
    sage_term t(.ram_we(we), .ram_a(a), .ram_d(d), .ram_q(q), .cur_blink(), .reverse_screen(), .*);
    sage_screen s(.clk_a(clk), .we(we), .a(a), .d(d), .q(q), .clk_b(clk), .b(11'd0), .q_b());
    assign busy = t.busy | t.put_pending | t.after_wrap | t.tabbing | t.back_tab;
    export "DPI-C" function cell_at;
    function int cell_at(input int n); cell_at = {20'd0, s.mem[n[10:0]]}; endfunction
endmodule
