// Sage II (Sage Computer Technology, 1982): the computer and its terminal, without the things of the board.
//
//   000000  RAM: 128, 256 or 512 KB, or 1 MB
//   FE0000  ROM, 8 or 16 KB. After a reset it is at 000000 too, until it is read here
//   FFC000  8253 U75: 0 clock for U74, 1 speed of the terminal port, 2 speed of the modem port
//   FFC010  TMS9914 (IEEE-488), that is not here: it reads zeros
//   FFC020  8255 U22: A and B switches, C floppy disks
//   FFC030  8251 U58: modem port
//   FFC040  8259 U73
//   FFC050  uPD765 U21
//   FFC060  8255 U39: A printer, B states, C controls
//   FFC070  8251 U57: terminal port
//   FFC080  8253 U74: 0 seconds, 1 and 2 clock of the system
//
// All the registers are in the odd bytes. Nothing answers in the rest of the addresses, and the cycle ends with a bus error: the
// ROM and the systems measure the memory with it, and look for the boards of the Sage IV.
//
// Interrupts: 7 parity of the memory (never here), 6 floppy disks, 5 a character of the terminal, 4 IEEE-488, 1 the 8259.
// 8259: 0 clock of the system, 1 modem receives, 2 terminal has sent, 3 modem has sent, 4 carrier, 5 printer, 6 seconds,
// 7 by program.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module sage2 #(
    parameter SDRAM_ROWS = 13,
    parameter SDRAM_COLS = 9
) (
    input clk, // 84 MHz
    input clk_cap, // the same, 7.5 ns later
    input pll_locked,
    input reset_in,

    inout [15:0] SDRAM_DQ,
    output [12:0] SDRAM_A,
    output SDRAM_DQMH,
    output SDRAM_DQML,
    output [1:0] SDRAM_BA,
    output SDRAM_nCS,
    output SDRAM_nWE,
    output SDRAM_nRAS,
    output SDRAM_nCAS,

    input [1:0] opt_ram, // 0: 512 KB, 1: 256 KB, 2: 128 KB, 3: 1 MB
    input opt_turbo, // 14 MHz
    input [7:0] switches_a,
    input [7:0] switches_b,
    input [1:0] opt_kind, // terminal
    input [1:0] opt_uart, // 0: modem, 1: terminal too, 2: printer
    input opt_fast_disk,
    input [1:0] opt_wprot,
    input opt_spanish,

    input rom_wr,
    input [13:0] rom_addr,
    input [7:0] rom_din,

    input key_strobe,
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    input release_all,

    input [1:0] img_mounted,
    input [31:0] img_size,
    output [31:0] sd_lba,
    output [1:0] sd_rd,
    output [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output [7:0] sd_buff_din,
    input sd_buff_wr,

    input rxd,
    output reg txd,

    // the terminal writes the memories of the screen, that are with the video
    output scr_we,
    output [10:0] scr_a,
    output [11:0] scr_d,
    input [11:0] scr_q,
    output [4:0] cur_row,
    output [6:0] cur_col,
    output [1:0] cur_shape,
    output cur_blink,
    output reverse_screen,
    output bell,

    output disk_led,
    output cpu_led,

    // for the simulation
    output [23:0] dbg_addr,
    output dbg_rd,
    output dbg_wr,
    output [15:0] dbg_data,
    output [1:0] dbg_ds,
    output dbg_berr,
    output dbg_char,
    output [7:0] dbg_char_data
);

    localparam AW = SDRAM_ROWS + SDRAM_COLS + 2;

    /////////////////  CLOCKS  /////////////////

    // Exactly 8 MHz: two cycles of the CPU each 21 clocks. Or 14 MHz, each 6
    reg [4:0] div;
    reg [2:0] div_t;
    reg ce_p, ce_n, ce_8;
    reg turbo;
    always @(posedge clk) begin
        div <= div == 5'd20 ? 5'd0 : div + 5'd1;
        div_t <= div_t == 3'd5 ? 3'd0 : div_t + 3'd1;
        ce_8 <= div == 5'd0 | div == 5'd10;
        // it changes after a ce_p of both, so that the next one is a ce_n
        if (div == 5'd3 & div_t == 3'd0)
            turbo <= opt_turbo;
        if (turbo)
            {ce_p, ce_n} <= {div_t == 3'd5, div_t == 3'd2};
        else
            {ce_p, ce_n} <= {div == 5'd0 | div == 5'd10, div == 5'd5 | div == 5'd16};
    end

    // 615.4 kHz for the serial ports (8 MHz / 13) and 64 kHz for the clocks (8 MHz / 125)
    reg [3:0] div_13;
    reg [6:0] div_125;
    reg tick_615, tick_64;
    always @(posedge clk) begin
        {tick_615, tick_64} <= 2'b00;
        if (ce_8) begin
            div_13 <= div_13 == 4'd12 ? 4'd0 : div_13 + 4'd1;
            div_125 <= div_125 == 7'd124 ? 7'd0 : div_125 + 7'd1;
            tick_615 <= div_13 == 4'd0;
            tick_64 <= div_125 == 7'd0;
        end
    end

    reg [9:0] refresh_div;
    wire refresh = refresh_div == 10'd630; // 7.5 us
    always @(posedge clk)
        refresh_div <= refresh ? 10'd0 : refresh_div + 10'd1;

    wire sdram_ready;
    reg reset;
    always @(posedge clk)
        reset <= reset_in | ~pll_locked | ~sdram_ready;

    /////////////////  CPU  /////////////////

    wire [15:0] cpu_dout;
    reg [15:0] cpu_din;
    wire [23:1] cpu_a;
    wire cpu_as_n, cpu_uds_n, cpu_lds_n, cpu_rw;
    wire [2:0] cpu_fc;
    wire cpu_as = ~cpu_as_n;
    wire iack = &cpu_fc;
    reg cpu_dtack, cpu_berr;
    wire cpu_reset_n;

    wire int_1, int_5, int_6;
    reg [2:0] ipl;
    always @(posedge clk)
        if (ce_n)
            ipl <= int_6 ? 3'd6 : int_5 ? 3'd5 : int_1 ? 3'd1 : 3'd0;

    fx68k cpu(
        .clk(clk),
        .HALTn(1'b1),
        .extReset(reset),
        .pwrUp(reset),
        .enPhi1(ce_p),
        .enPhi2(ce_n),
        .eRWn(cpu_rw),
        .ASn(cpu_as_n),
        .UDSn(cpu_uds_n),
        .LDSn(cpu_lds_n),
        .E(),
        .VMAn(),
        .FC0(cpu_fc[0]),
        .FC1(cpu_fc[1]),
        .FC2(cpu_fc[2]),
        .BGn(),
        .oRESETn(cpu_reset_n),
        .oHALTEDn(),
        .DTACKn(~cpu_dtack),
        .VPAn(~(iack & cpu_as)),
        .BERRn(~cpu_berr),
        .BRn(1'b1),
        .BGACKn(1'b1),
        .IPL0n(~ipl[0]),
        .IPL1n(~ipl[1]),
        .IPL2n(~ipl[2]),
        .iEdb(cpu_din),
        .oEdb(cpu_dout),
        .eab(cpu_a)
    );

    // the RESET instruction goes to all the chips
    reg io_reset;
    always @(posedge clk)
        io_reset <= reset | ~cpu_reset_n;

    // Address and data are good before these registers, that are the only ones that see the control lines at once
    reg act_rd, act_wr, act_was, act_d, act_r2;
    reg [1:0] act_ds;
    always @(posedge clk) begin
        act_rd <= cpu_as & cpu_rw & (~cpu_uds_n | ~cpu_lds_n) & ~iack;
        act_wr <= cpu_as & ~cpu_rw & (~cpu_uds_n | ~cpu_lds_n);
        act_was <= cpu_as & ~cpu_rw;
        act_ds <= {~cpu_uds_n, ~cpu_lds_n};
        act_d <= act_rd | act_wr;
        act_r2 <= act_rd | act_was;
    end
    wire stb = (act_rd | act_wr) & ~act_d;
    wire rd_stb = stb & act_rd;
    wire wr_stb = stb & act_wr;
    wire [23:0] a = {cpu_a, 1'b0};

    /////////////////  MAP  /////////////////

    reg boot;
    wire a_rom_high = a[23:14] == 10'b1111_1110_00; // FE0000-FE3FFF
    wire a_rom = a_rom_high | boot & a[23:14] == 10'd0;
    reg below_top; // of the memory
    always @(*) begin
        case (opt_ram)
            2'd0: below_top = a[23:19] == 5'd0;
            2'd1: below_top = a[23:18] == 6'd0;
            2'd2: below_top = a[23:17] == 7'd0;
            default: below_top = a[23:20] == 4'd0;
        endcase
    end
    wire a_ram = below_top & ~a_rom;
    wire a_io = a[23:8] == 16'hffc0;
    wire a_none = ~(a_rom | a_ram | a_io);

    always @(posedge clk) begin
        if (reset)
            boot <= 1'b1;
        else if (stb & a_rom_high)
            boot <= 1'b0;
    end

    // 16 us without an answer
    reg [10:0] silence;
    always @(posedge clk) begin
        if (~cpu_as | iack) begin
            silence <= 11'd0;
            cpu_berr <= 1'b0;
        end else if (a_none) begin
            silence <= silence + 11'd1;
            if (silence == 11'd1344)
                cpu_berr <= 1'b1;
        end
    end

    // the registers, in the odd bytes
    wire [7:0] low = cpu_dout[7:0];
    wire io_rd = rd_stb & a_io & act_ds[0];
    wire io_wr = wr_stb & a_io & act_ds[0];
    wire io_u75 = a[7:4] == 4'h0;
    wire io_u22 = a[7:4] == 4'h2;
    wire io_modem = a[7:4] == 4'h3;
    wire io_pic = a[7:4] == 4'h4;
    wire io_fdc = a[7:4] == 4'h5;
    wire io_u39 = a[7:4] == 4'h6;
    wire io_term = a[7:4] == 4'h7;
    wire io_u74 = a[7];

    /////////////////  ROM  /////////////////

    (* ramstyle = "M9K" *) reg [7:0] rom_h[8192];
    (* ramstyle = "M9K" *) reg [7:0] rom_l[8192];
    reg [15:0] rom_q;
    always @(posedge clk) begin
        if (rom_wr & ~rom_addr[0])
            rom_h[rom_addr[13:1]] <= rom_din;
        rom_q[15:8] <= rom_h[a[13:1]];
    end
    always @(posedge clk) begin
        if (rom_wr & rom_addr[0])
            rom_l[rom_addr[13:1]] <= rom_din;
        rom_q[7:0] <= rom_l[a[13:1]];
    end

    /////////////////  TIMERS  /////////////////

    wire [7:0] u75_q, u74_q;
    wire [2:0] u75_out, u74_out;
    reg old_u75, old_u74;
    reg [1:0] old_baud;
    always @(posedge clk) begin
        old_u75 <= u75_out[0];
        old_u74 <= u74_out[1];
        old_baud <= u75_out[2:1];
    end

    sage_8253 u75(
        .clk(clk),
        .tick({tick_615, tick_615, tick_64}),
        .rd(io_rd & io_u75),
        .wr(io_wr & io_u75),
        .a(a[2:1]),
        .din(low),
        .dout(u75_q),
        .out(u75_out)
    );
    sage_8253 u74(
        .clk(clk),
        .tick({old_u74 & ~u74_out[1], tick_64, old_u75 & ~u75_out[0]}),
        .rd(io_rd & io_u74),
        .wr(io_wr & io_u74),
        .a(a[2:1]),
        .din(low),
        .dout(u74_q),
        .out(u74_out)
    );

    /////////////////  SERIAL PORTS  /////////////////

    wire [1:0] baud = old_baud & ~u75_out[2:1];
    wire [7:0] term_q, modem_q;
    wire term_rxrdy, term_txrdy, modem_rxrdy, modem_txrdy;
    wire term_txd, modem_txd;
    wire sent, accepts;
    wire [7:0] sent_data;
    wire put;
    wire [7:0] put_data;

    sage_8251 terminal_port(
        .clk(clk),
        .reset(io_reset),
        .tick(baud[0]),
        .rd(io_rd & io_term),
        .wr(io_wr & io_term),
        .a(a[1]),
        .din(low),
        .dout(term_q),
        .rxd(rxd | opt_uart != 2'd1),
        .txd(term_txd),
        .cts_n(1'b0),
        .dsr_n(1'b0),
        .dtr_n(),
        .rts_n(),
        .rxrdy(term_rxrdy),
        .txrdy(term_txrdy),
        .sent(sent),
        .sent_data(sent_data),
        .put(put),
        .put_data(put_data),
        .accepts(accepts)
    );
    sage_8251 modem_port(
        .clk(clk),
        .reset(io_reset),
        .tick(baud[1]),
        .rd(io_rd & io_modem),
        .wr(io_wr & io_modem),
        .a(a[1]),
        .din(low),
        .dout(modem_q),
        .rxd(rxd | opt_uart != 2'd0),
        .txd(modem_txd),
        .cts_n(1'b0),
        .dsr_n(1'b0),
        .dtr_n(),
        .rts_n(),
        .rxrdy(modem_rxrdy),
        .txrdy(modem_txrdy),
        .sent(),
        .sent_data(),
        .put(1'b0),
        .put_data(8'h00),
        .accepts()
    );
    assign int_5 = term_rxrdy;

    wire printer_txd;
    always @(posedge clk)
        txd <= opt_uart == 2'd0 ? modem_txd : opt_uart == 2'd1 ? term_txd : printer_txd;

    /////////////////  TERMINAL  /////////////////

    wire kbd_stb;
    wire [7:0] kbd_data;
    wire tx_ready;
    // The keys do not come faster than on a line of 9600, and each one waits until the last one has been read
    reg [16:0] pace;
    assign put = tx_ready & accepts & pace == 17'd0;
    always @(posedge clk) begin
        if (put)
            pace <= 17'd87_500;
        else if (pace != 17'd0)
            pace <= pace - 17'd1;
        if (reset)
            pace <= 17'd0;
    end

    sage_kbd kbd(
        .clk(clk),
        .reset(reset),
        .key_strobe(key_strobe),
        .key_pressed(key_pressed),
        .key_extended(key_extended),
        .key_code(key_code),
        .release_all(release_all),
        .spanish(opt_spanish),
        .data(kbd_data),
        .stb(kbd_stb)
    );

    sage_term terminal(
        .clk(clk),
        .reset(reset),
        .kind(opt_kind),
        .stb(sent),
        .data(sent_data),
        .key_stb(kbd_stb),
        .key(kbd_data),
        .tx_data(put_data),
        .tx_ready(tx_ready),
        .tx_take(put),
        .ram_we(scr_we),
        .ram_a(scr_a),
        .ram_d(scr_d),
        .ram_q(scr_q),
        .cur_row(cur_row),
        .cur_col(cur_col),
        .cur_shape(cur_shape),
        .cur_blink(cur_blink),
        .reverse_screen(reverse_screen),
        .bell(bell)
    );

    /////////////////  PARALLEL PORTS  /////////////////

    // U22, port C: 0 TC, 1 RDY, 2 FDIE, 3 and 4 drives (0 is on), 5 motor (0 is on), 6 precompensation, 7 reset of the 765
    wire [7:0] u22_q, u22_pc;
    wire [1:0] u22_pc_out;
    sage_8255 u22(
        .clk(clk),
        .reset(io_reset),
        .rd(io_rd & io_u22),
        .wr(io_wr & io_u22),
        .a(a[2:1]),
        .din(low),
        .dout(u22_q),
        .pa_i(switches_a),
        .pb_i(switches_b),
        .pa(),
        .pb(),
        .pc(u22_pc),
        .pc_out(u22_pc_out)
    );
    // an input half has pull-ups
    wire [7:0] fd = u22_pc | {{4{~u22_pc_out[1]}}, {4{~u22_pc_out[0]}}};

    // U39, port B: 0 interrupt of the disk, 1 protected, 2 ring (0), 3 carrier (0), 4 busy, 5 no paper, 6 selected, 7 fault (0)
    // port C: 0 clears the parity error, 2 interrupt 7, 3 LED, 4 strobe (0), 5 init, 6 and 7 clear the interrupts 5 and 4
    wire [7:0] u39_q, u39_pa, u39_pc;
    wire [1:0] u39_pc_out;
    wire fdc_int_n;
    wire disk_wp;
    wire printer_busy;
    sage_8255 u39(
        .clk(clk),
        .reset(io_reset),
        .rd(io_rd & io_u39),
        .wr(io_wr & io_u39),
        .a(a[2:1]),
        .din(low),
        .dout(u39_q),
        .pa_i(8'hff),
        .pb_i({3'b110, printer_busy, 2'b01, disk_wp, ~fdc_int_n}),
        .pa(u39_pa),
        .pb(),
        .pc(u39_pc),
        .pc_out(u39_pc_out)
    );
    wire [7:0] ctl = u39_pc | {{4{~u39_pc_out[1]}}, {4{~u39_pc_out[0]}}};
    assign cpu_led = ctl[3];

    // The printer is a serial one at 9600 in the pins of the board, or it is not there and takes everything
    sage_printer printer(
        .clk(clk),
        .reset(io_reset),
        .on(opt_uart == 2'd2),
        .strobe_n(ctl[4]),
        .data(u39_pa),
        .busy(printer_busy),
        .txd(printer_txd)
    );
    reg cni, old_busy;
    always @(posedge clk) begin
        old_busy <= printer_busy;
        if (old_busy & ~printer_busy)
            cni <= 1'b1;
        if (~ctl[6] | io_reset)
            cni <= 1'b0;
    end

    /////////////////  INTERRUPTS  /////////////////

    wire [7:0] pic_q;
    sage_8259 u73(
        .clk(clk),
        .reset(io_reset),
        .rd(io_rd & io_pic),
        .wr(io_wr & io_pic),
        .a(a[1]),
        .din(low),
        .dout(pic_q),
        .ir({ctl[2], u74_out[0], cni, 1'b0, modem_txrdy, term_txrdy, modem_rxrdy, u74_out[2]}),
        .int_o(int_1)
    );

    /////////////////  FLOPPY DISKS  /////////////////

    wire [7:0] fdc_status, fdc_q;
    wire [1:0] sel = ~fd[4:3];
    assign disk_wp = sel[0] ? opt_wprot[0] : sel[1] ? opt_wprot[1] : 1'b1;
    assign int_6 = ~fdc_int_n & fd[2];

    sage_fdc fdc(
        .clk(clk),
        .reset(reset),
        .rd(io_rd & io_fdc & a[1]),
        .wr(io_wr & io_fdc & a[1]),
        .sel(sel),
        .rdy(fd[1]),
        .tc_line(fd[0]),
        .fres(fd[7]),
        .din(low),
        .status(fdc_status),
        .dout(fdc_q),
        .int_n(fdc_int_n),
        .fast(opt_fast_disk),
        .wprot(opt_wprot),
        .img_mounted(img_mounted),
        .img_size(img_size),
        .sd_lba(sd_lba),
        .sd_rd(sd_rd),
        .sd_wr(sd_wr),
        .sd_ack(sd_ack),
        .sd_buff_addr(sd_buff_addr),
        .sd_buff_dout(sd_buff_dout),
        .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr),
        .led(disk_led)
    );

    /////////////////  MEMORY  /////////////////

    wire [15:0] sd_q;
    wire sd_dtack;

    sdram_sage #(
        .ROWS(SDRAM_ROWS),
        .COLS(SDRAM_COLS)
    ) sdram(
        .SDRAM_DQ(SDRAM_DQ),
        .SDRAM_A(SDRAM_A),
        .SDRAM_DQMH(SDRAM_DQMH),
        .SDRAM_DQML(SDRAM_DQML),
        .SDRAM_BA(SDRAM_BA),
        .SDRAM_nCS(SDRAM_nCS),
        .SDRAM_nWE(SDRAM_nWE),
        .SDRAM_nRAS(SDRAM_nRAS),
        .SDRAM_nCAS(SDRAM_nCAS),
        .init(~pll_locked),
        .clk(clk),
        .clk_cap(clk_cap),
        .refresh(refresh),
        .ready(sdram_ready),
        .cpu_a({{(AW - 19){1'b0}}, a[19:1]}),
        .cpu_d(cpu_dout),
        .cpu_rd(act_rd & a_ram),
        .cpu_wr(act_was & a_ram),
        .cpu_ds(act_ds & {2{act_wr}}),
        .cpu_q(sd_q),
        .cpu_dtack(sd_dtack)
    );

    /////////////////  DATA FOR THE CPU  /////////////////

    // the registers change when they are read, so what they had is kept
    reg [15:0] io_q;
    always @(posedge clk) begin
        if (stb) begin
            io_q <= 16'hff00;
            if (io_u75) io_q[7:0] <= u75_q;
            if (io_u22) io_q[7:0] <= u22_q;
            if (io_modem) io_q[7:0] <= modem_q;
            if (io_pic) io_q[7:0] <= pic_q;
            if (io_fdc) io_q[7:0] <= a[1] ? fdc_q : fdc_status;
            if (io_u39) io_q[7:0] <= u39_q;
            if (io_term) io_q[7:0] <= term_q;
            if (io_u74) io_q[7:0] <= u74_q;
        end
        cpu_din <= a_ram ? sd_q : a_rom ? rom_q : a_io ? io_q : 16'hffff;
        cpu_dtack <= cpu_as & ~a_none & (a_ram ? sd_dtack : act_r2 & (act_was | act_d));
    end

    assign dbg_addr = {a[23:1], act_ds == 2'b01};
    assign dbg_rd = rd_stb;
    assign dbg_wr = wr_stb;
    assign dbg_data = act_wr ? cpu_dout : cpu_din;
    assign dbg_ds = act_ds;
    assign dbg_berr = cpu_berr;
    assign dbg_char = sent;
    assign dbg_char_data = sent_data;

    initial begin
        {div, div_t, ce_p, ce_n, ce_8, turbo, div_13, div_125, tick_615, tick_64, refresh_div, ipl} = 0;
        {act_rd, act_wr, act_was, act_d, act_r2, act_ds, cpu_dtack, cpu_berr, silence} = 0;
        {old_u75, old_u74, old_baud, pace, cni, old_busy} = 0;
        {boot, reset, io_reset, txd} = 4'b1111;
    end

endmodule

// The Centronics port as a serial line: 9600 baud, 8 bits, no parity
module sage_printer(
    input clk,
    input reset,
    input on,
    input strobe_n,
    input [7:0] data,
    output reg busy,
    output reg txd
);
    reg old_strobe;
    reg [13:0] wait_bit;
    reg [3:0] left;
    reg [8:0] sr;
    always @(posedge clk) begin
        old_strobe <= strobe_n;
        wait_bit <= wait_bit - 14'd1;
        if (~busy) begin
            txd <= 1'b1;
            if (old_strobe & ~strobe_n) begin
                busy <= 1'b1;
                sr <= {1'b1, data};
                left <= on ? 4'd10 : 4'd0;
                wait_bit <= on ? 14'd8749 : 14'd800;
                txd <= ~on;
            end
        end else if (wait_bit == 14'd0) begin
            wait_bit <= 14'd8749;
            left <= left - 4'd1;
            txd <= sr[0];
            sr <= {1'b1, sr[8:1]};
            if (left <= 4'd1) begin
                busy <= 1'b0;
                txd <= 1'b1;
            end
        end
        if (reset)
            {busy, txd} <= 2'b01;
    end
    initial {old_strobe, busy, txd} = 3'b101;
endmodule
