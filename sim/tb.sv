// The machine with a model of the SDRAM, for Verilator
module tb(
    input clk, input clk_v, input locked, input reset_in,
    input [1:0] opt_ram, input opt_turbo, input [7:0] switches_a, input [7:0] switches_b, input [1:0] opt_kind, input [1:0] opt_uart,
    input opt_fast_disk, input [1:0] opt_wprot, input opt_spanish,
    input rom_wr, input [13:0] rom_addr, input [7:0] rom_din,
    input key_strobe, input key_pressed, input key_extended, input [7:0] key_code,
    input [1:0] img_mounted, input [31:0] img_size, output [31:0] sd_lba, output [1:0] sd_rd, output [1:0] sd_wr, input sd_ack,
    input [8:0] sd_buff_addr, input [7:0] sd_buff_dout, output [7:0] sd_buff_din, input sd_buff_wr,
    input rxd, output txd, input tv, input [2:0] monitor, output [5:0] r, output [5:0] g, output [5:0] b, output hs, output vs, output hb, output vb,
    output bell, output disk_led, output cpu_led,
    output [23:0] dbg_addr, output dbg_rd, output dbg_wr, output [15:0] dbg_data, output [1:0] dbg_ds, output dbg_berr, output dbg_char, output [7:0] dbg_char_data,
    output as, output ce_p, output reg [31:0] cycles, output reg [31:0] waits
);
    wire [15:0] dq, cq;
    wire [12:0] sa;
    wire [1:0] ba;
    wire dqmh, dqml, ncs, nwe, nras, ncas;
    assign dq = core.sdram.dq_oe[0] ? 16'hzzzz : cq;
    sdram_chip #(.ROWS(13), .COLS(9)) chip(.clk(~clk), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe), .ba(ba), .a(sa), .dqm({dqmh, dqml}),
        .d(core.sdram.dq_out), .q(cq));
    wire scr_we; wire [10:0] scr_a, v_a; wire [11:0] scr_d, scr_q, v_q;
    wire [4:0] cur_row; wire [6:0] cur_col; wire [1:0] cur_shape; wire cur_blink, reverse_screen;
    sage2 core(.clk_cap(~clk), .pll_locked(locked), .SDRAM_DQ(dq), .SDRAM_A(sa), .SDRAM_DQMH(dqmh), .SDRAM_DQML(dqml), .SDRAM_BA(ba),
        .SDRAM_nCS(ncs), .SDRAM_nWE(nwe), .SDRAM_nRAS(nras), .SDRAM_nCAS(ncas), .release_all(1'b0), .*);
    sage_screen screen(.clk_a(clk), .we(scr_we), .a(scr_a), .d(scr_d), .q(scr_q), .clk_b(clk_v), .b(v_a), .q_b(v_q));
    sage_video video(.clk(clk_v), .ram_a(v_a), .ram_q(v_q), .*);
    // cycles of the bus with the memory, and the ones that waited (more than four clocks of the CPU)
    assign as = core.cpu_as; assign ce_p = core.ce_p;
    reg [3:0] n = 0; reg old_as = 0;
    always @(posedge clk) begin
        old_as <= as;
        if (as & core.a_ram & core.ce_n) n <= n + 1;
        if (old_as & ~as) begin if (n != 0) cycles <= cycles + 1; if (n > 3) waits <= waits + 1; n <= 0; end
    end
    export "DPI-C" function peek;
    function int peek(input int word_address); peek = {16'd0, chip.mem[word_address[23:0]]}; endfunction
    export "DPI-C" function cell_at;
    function int cell_at(input int n); cell_at = {20'd0, screen.mem[n[10:0]]}; endfunction
    export "DPI-C" function look;
    function int look(input int n); case (n) 0: look = chip.errors; 1: look = chip.max_ref; 2: look = {27'd0, cur_row}; 3: look = {25'd0, cur_col}; default: look = 0; endcase endfunction
endmodule
