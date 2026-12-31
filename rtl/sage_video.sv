// Picture of the terminal, from the memory of cells: 25.2 MHz.
//   31 kHz: 640x480 at 60 Hz, the standard one (800 x 525). 25 lines of 18, with letters of 8x16
//   15 kHz: 640x240 at 60.1 Hz (800 x 262, two clocks each dot). 25 lines of 9, with letters of 8x8
//
// The counters never stop, not even in a reset: without synchronism there would be no OSD either.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module sage_video(
    input clk,
    input tv, // 15 kHz

    output [10:0] ram_a,
    input [11:0] ram_q, // two clocks after the address

    // of the other clock, they change slowly
    input [4:0] cur_row,
    input [6:0] cur_col,
    input [1:0] cur_shape,
    input cur_blink,
    input reverse_screen,
    input [2:0] monitor, // 0 green, 1 amber, 2 white, 3 cyan

    output reg [5:0] r,
    output reg [5:0] g,
    output reg [5:0] b,
    output reg hs,
    output reg vs,
    output reg hb,
    output reg vb
);
    reg [4:0] c_row[2];
    reg [6:0] c_col[2];
    reg [3:0] c_how[2];
    reg [1:0] tv_s;
    always @(posedge clk) begin
        c_row[0] <= cur_row;
        c_row[1] <= c_row[0];
        c_col[0] <= cur_col;
        c_col[1] <= c_col[0];
        c_how[0] <= {cur_shape, cur_blink, reverse_screen};
        c_how[1] <= c_how[0];
        tv_s <= {tv_s[0], tv};
    end

    /////////////////  COUNTERS  /////////////////

    reg half; // at 15 kHz each dot has two clocks
    reg [9:0] x;
    reg [9:0] y;
    reg [5:0] frames;
    wire ce = ~tv_s[1] | half;
    wire line_end = x == 10'd799;
    // the picture starts at 8 dots after 0, that is what the pipeline takes
    localparam [9:0] X0 = 10'd8;

    reg [4:0] row;
    reg [4:0] line; // of the letter
    wire [4:0] line_last = tv_s[1] ? 5'd8 : 5'd17;
    wire [9:0] y_last = tv_s[1] ? 10'd261 : 10'd524;
    wire [9:0] y_shown = tv_s[1] ? 10'd240 : 10'd480;
    wire [9:0] y_text = tv_s[1] ? 10'd7 : 10'd15;
    reg text_v;

    always @(posedge clk) begin
        half <= ~half;
        if (ce) begin
            x <= x + 10'd1;
            if (line_end) begin
                x <= 10'd0;
                y <= y + 10'd1;
                if (y >= y_last) begin
                    y <= 10'd0;
                    frames <= frames + 6'd1;
                end
                if (y + 10'd1 == y_text) begin
                    {text_v, row, line} <= {1'b1, 10'd0};
                end else if (text_v) begin
                    line <= line + 5'd1;
                    if (line == line_last) begin
                        line <= 5'd0;
                        row <= row + 5'd1;
                        if (row == 5'd24)
                            text_v <= 1'b0;
                    end
                end
            end
        end
    end

    /////////////////  LETTERS  /////////////////

    // for the dots X0 + 8n: the cell is asked for at 8n, the letter comes at 8n+7
    wire [6:0] col = x[9:3];
    reg [10:0] row_a;
    always @(posedge clk)
        row_a <= {row, 6'd0} + {2'd0, row, 4'd0};
    reg [10:0] a;
    assign ram_a = a;

    // 31 kHz: a line of space, 16 of letter and another one. The graphics go on in the spaces
    wire [3:0] line_16 = line == 5'd0 ? 4'd0 : line == 5'd17 ? 4'd15 : line[3:0] - 4'd1;
    wire [2:0] line_8 = line[3] ? 3'd7 : line[2:0];
    wire space = tv_s[1] ? line == 5'd8 : line == 5'd0 | line == 5'd17;
    wire under = tv_s[1] ? line == 5'd8 : line == 5'd16;
    wire is_graphic = ram_q[6:5] == 2'd0;

    wire [7:0] q16, q8;
    sage_font16 font16(.clk(clk), .a({ram_q[6:0], line_16}), .q(q16));
    sage_font8 font8(.clk(clk), .a({ram_q[6:0], line_8}), .q(q8));

    wire cursor_here = row == c_row[1] & col == c_col[1] & c_how[1][3:2] != 2'd0 & (~c_how[1][1] | frames[4]);
    wire cursor_line = c_how[1][3] | (tv_s[1] ? line >= 5'd7 : line >= 5'd15);

    reg [7:0] bits;
    reg dim, inverse;
    wire [7:0] letter = space & ~is_graphic ? 8'h00 : tv_s[1] ? q8 : q16;
    always @(posedge clk) begin
        if (x[2:0] == 3'd0)
            a <= row_a + {4'd0, col};
        if (ce) begin
            if (x[2:0] == 3'd7) begin
                bits <= text_v & col < 7'd80 ? ((ram_q[11] & frames[5] ? 8'h00 : letter) | {8{ram_q[9] & under}}) ^
                    {8{ram_q[8] ^ (cursor_here & cursor_line)}} : 8'h00;
                dim <= ram_q[10];
                inverse <= c_how[1][0] & text_v & col < 7'd80;
            end else begin
                bits <= {bits[6:0], 1'b0};
            end
        end
    end

    /////////////////  OUTPUT  /////////////////

    wire dot = bits[7] ^ inverse;
    // 640x480: 16 dots, 96 of synchronism and 48. 15 kHz: 32, 60 and 68
    wire [9:0] hs_on = X0 + 10'd640 + (tv_s[1] ? 10'd32 : 10'd16);
    wire [9:0] hs_off = hs_on + (tv_s[1] ? 10'd60 : 10'd96);
    wire [9:0] vs_on = tv_s[1] ? 10'd243 : 10'd490;
    wire [9:0] vs_off = tv_s[1] ? 10'd246 : 10'd492;
    wire [2:0] tone = {monitor == 3'd1 | monitor == 3'd2, 1'b1, monitor == 3'd2 | monitor == 3'd3};
    wire [5:0] full = dot ? (dim ? 6'd34 : 6'd63) : 6'd0;

    always @(posedge clk) begin
        if (ce) begin
            r <= tone[2] ? full : 6'd0;
            g <= monitor == 3'd1 ? (dot ? (dim ? 6'd23 : 6'd43) : 6'd0) : full;
            b <= tone[0] ? full : 6'd0;
            hb <= ~(x >= X0 & x < X0 + 10'd640);
            if (x == hs_on) begin
                hs <= 1'b0;
                vs <= ~(y >= vs_on & y < vs_off);
            end
            if (x == hs_off)
                hs <= 1'b1;
            if (x == X0 + 10'd640)
                vb <= y + 10'd1 >= y_shown & y != y_last;
        end
    end

    initial begin
        {half, x, y, frames, row, line, text_v, bits, dim, inverse, r, g, b, a} = 0;
        {hs, vs, hb, vb} = 4'b1111;
    end
endmodule
