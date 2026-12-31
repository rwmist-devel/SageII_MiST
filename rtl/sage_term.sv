// The terminal of the core: the Sage II has no video, it was used from a serial terminal. 80 x 24, and one line more for
// the status of the TeleVideo and the line 25 of the H19.
//
//   kind 0  TeleVideo 925 / 950 (and so ADM-3A, SOROC IQ-120, TeleVideo 912 and 920)
//   kind 1  Heath/Zenith H19 and DEC VT52
//   kind 2  ANSI: the VT100, with the insert and delete of the VT102
//
// A character comes with "stb". The longest order, to move the whole screen, takes 90 us, and a character at 19200 baud 520.
// The screen is a memory of cells of 12 bits, {blink, half, underline, reverse, 0 or graphics, 7 bits}, by row and column.
//
// The attributes of the TeleVideo take the place of a character, as in the original, but here they do not go on to the
// characters that were already there.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module sage_term(
    input clk, // 84 MHz
    input reset,
    input [1:0] kind,

    input stb,
    input [7:0] data,

    // keyboard, and what goes back to the computer
    input key_stb,
    input [7:0] key,
    output [7:0] tx_data,
    output tx_ready,
    input tx_take,

    // to the memory of the screen: {row, column} goes as row * 80 + column
    output reg ram_we,
    output reg [10:0] ram_a,
    output reg [11:0] ram_d,
    input [11:0] ram_q, // two clocks after the address

    output reg [4:0] cur_row,
    output reg [6:0] cur_col,
    output reg [1:0] cur_shape, // 0: none, 1: line, 2: block
    output reg cur_blink,
    output reg reverse_screen,
    output reg bell
);
    localparam [1:0] TVI = 2'd0, H19 = 2'd1, ANSI = 2'd2;
    localparam [4:0] LAST = 5'd23, STATUS = 5'd24;

    function [10:0] place(input [4:0] row, input [6:0] col);
        place = {row, 6'd0} + {2'd0, row, 4'd0} + {4'd0, col};
    endfunction

    /////////////////  STATE  /////////////////

    reg open_first; // with the insert mode
    reg put_pending, after_wrap, tabbing, back_tab, restart;
    reg [7:0] wait_char;
    reg [2:0] sgr;
    reg [1:0] old_kind;

    reg [4:0] row;
    reg [6:0] col;
    reg [4:0] top, bottom; // of the part that scrolls
    reg pending; // the last column is written, the next character goes to the next line
    reg [3:0] attr; // blink, half, underline, reverse
    reg hidden; // invisible characters
    reg graphics;
    reg insert;
    reg origin;
    reg wrap;
    reg [1:0] sets; // ANSI: G1 and G0 are the special graphics
    reg shift_out;
    reg [79:0] tabs;
    reg [4:0] s_row;
    reg [6:0] s_col;
    reg [3:0] s_attr;
    reg [1:0] s_sets;
    reg s_out, s_origin;
    reg newline; // LF does also a CR

    localparam [3:0] TEXT = 4'd0, ESC = 4'd1, ROW = 4'd2, COL = 4'd3, ATTR = 4'd4, SHAPE = 4'd5, SKIP = 4'd6, SET = 4'd7,
        RESET_MODE = 4'd8, CSI = 4'd9, CHARSET = 4'd10, UNTIL_Y = 4'd11, USER_LINE = 4'd12, HASH = 4'd13;
    reg [3:0] state;
    reg [2:0] skip;
    reg set_1;
    reg [6:0] user_col;

    reg [7:0] par[4];
    reg [1:0] np;
    reg question;

    wire [6:0] ch = data[6:0];
    wire [6:0] less = ch - 7'h20;
    wire [11:0] blank = {4'd0, 8'h20};
    wire [7:0] p0 = par[0], p1 = par[1];
    wire [7:0] one = p0 == 8'd0 ? 8'd1 : p0; // the parameter, that is 1 when it is not there
    // no more than what there is to move
    wire [7:0] few = one > 8'd24 & (ch == "L" | ch == "M" | ch == "S" | ch == "T") ? 8'd24 : one > 8'd80 ? 8'd80 : one;

    // the graphics of the H19, in the ones of the VT100
    function [7:0] h19_graphic(input [6:0] c);
        case (c)
            "^": h19_graphic = "~" - 7'h5f;
            "`": h19_graphic = "x" - 7'h5f;
            "a": h19_graphic = "q" - 7'h5f;
            "b": h19_graphic = "n" - 7'h5f;
            "c": h19_graphic = "k" - 7'h5f;
            "d": h19_graphic = "j" - 7'h5f;
            "e": h19_graphic = "m" - 7'h5f;
            "f": h19_graphic = "l" - 7'h5f;
            "g": h19_graphic = "g" - 7'h5f;
            "i", "p", "q": h19_graphic = "a" - 7'h5f;
            "s": h19_graphic = "w" - 7'h5f;
            "t": h19_graphic = "u" - 7'h5f;
            "u": h19_graphic = "v" - 7'h5f;
            "v": h19_graphic = "t" - 7'h5f;
            "z": h19_graphic = "o" - 7'h5f;
            "{": h19_graphic = "s" - 7'h5f;
            "|", "}": h19_graphic = "x" - 7'h5f;
            default: h19_graphic = {1'b0, c};
        endcase
    endfunction

    wire vt_graphic = shift_out ? sets[1] : sets[0];
    wire [7:0] shown = hidden ? 8'h20 :
        kind == ANSI & vt_graphic & ch >= 7'h5f ? {1'b0, ch} - 8'h5f :
        kind == H19 & graphics & ch >= 7'h5e ? h19_graphic(ch) : {1'b0, ch};

    /////////////////  MOVES OF THE MEMORY  /////////////////

    // First it moves cells, one each 4 clocks... and then it fills some
    reg moving, filling, down;
    reg [10:0] from, to, count;
    reg [1:0] beat;
    reg [10:0] fill_from, fill_to;
    reg [7:0] again; // lines or characters
    reg [2:0] again_what;
    localparam [2:0] NOTHING = 3'd0, INSERT_LINE = 3'd1, DELETE_LINE = 3'd2, INSERT_CHAR = 3'd3, DELETE_CHAR = 3'd4,
        SCROLL_UP = 3'd5, SCROLL_DOWN = 3'd6;
    reg put_now;
    reg [11:0] new_cell;

    wire busy = moving | filling | put_now | again_what != NOTHING;

    wire [10:0] here = place(row, col);
    wire [10:0] row_start = place(row, 7'd0);
    wire [10:0] row_end = place(row, 7'd79);
    wire [4:0] row_bottom = row <= bottom ? bottom : LAST;

    // To insert or to delete is to move a zone by some cells, all at once
    wire opening = again_what == INSERT_LINE | again_what == INSERT_CHAR | again_what == SCROLL_DOWN;
    wire of_chars = again_what == INSERT_CHAR | again_what == DELETE_CHAR;
    wire of_region = again_what == SCROLL_UP | again_what == SCROLL_DOWN;
    reg [10:0] zone_start, zone_end, zone_size, amount;
    always @(posedge clk) begin
        zone_start <= of_chars ? here : of_region ? place(top, 7'd0) : row_start;
        zone_end <= of_chars ? row_end : place(of_region ? bottom : row_bottom, 7'd79);
        zone_size <= of_chars ? 11'd80 - {4'd0, col} : place((of_region ? bottom - top : row_bottom - row) + 5'd1, 7'd0);
        amount <= of_chars ? {3'd0, again} : place(again[4:0], 7'd0);
        ready_zone <= {ready_zone[0], again_what != NOTHING};
    end
    reg [1:0] ready_zone;

    /////////////////  TO THE COMPUTER  /////////////////

    reg [7:0] fifo[16];
    reg [3:0] f_in, f_out;
    assign tx_ready = f_in != f_out;
    assign tx_data = fifo[f_out];

    // what is left to send: up to five bytes, the first one above
    reg [39:0] out;
    reg [2:0] out_n;
    reg [1:0] report; // 1: position in the TeleVideo, 2: in ANSI
    reg [2:0] rep_step;
    wire [7:0] rep_n = rep_step[2] ? {1'b0, col} + 8'd1 : {3'd0, row} + 8'd1;
    wire [3:0] rep_tens = rep_n >= 8'd80 ? 4'd8 : rep_n >= 8'd70 ? 4'd7 : rep_n >= 8'd60 ? 4'd6 : rep_n >= 8'd50 ? 4'd5 :
        rep_n >= 8'd40 ? 4'd4 : rep_n >= 8'd30 ? 4'd3 : rep_n >= 8'd20 ? 4'd2 : rep_n >= 8'd10 ? 4'd1 : 4'd0;
    wire [7:0] rep_units = rep_n - {1'b0, rep_tens, 3'd0} - {3'd0, rep_tens, 1'b0};

    task line_feed;
        begin
            pending <= 1'b0;
            if (row == bottom)
                {again_what, again} <= {SCROLL_UP, 8'd1};
            else if (row < LAST)
                row <= row + 5'd1;
        end
    endtask

    task clear(input [10:0] a, input [10:0] b);
        begin
            filling <= 1'b1;
            fill_from <= a;
            fill_to <= b;
        end
    endtask

    task repeats(input [2:0] what, input [7:0] times);
        {again_what, again} <= {what, times};
    endtask

    integer i;
    always @(posedge clk) begin
        ram_we <= 1'b0;
        bell <= 1'b0;

        if (tx_take & tx_ready)
            f_out <= f_out + 4'd1;

        /////////////////  the memory

        if (put_now & ~moving) begin
            put_now <= 1'b0;
            ram_we <= 1'b1;
            ram_a <= to;
            ram_d <= new_cell;
        end else if (moving) begin
            beat <= beat + 2'd1;
            case (beat)
                2'd0: ram_a <= from;
                2'd3: begin
                    ram_we <= 1'b1;
                    ram_a <= to;
                    ram_d <= ram_q;
                    from <= down ? from - 11'd1 : from + 11'd1;
                    to <= down ? to - 11'd1 : to + 11'd1;
                    count <= count - 11'd1;
                    if (count == 11'd1)
                        moving <= 1'b0;
                end
                default: ;
            endcase
        end else if (filling) begin
            ram_we <= 1'b1;
            ram_a <= fill_from;
            ram_d <= blank;
            fill_from <= fill_from + 11'd1;
            if (fill_from == fill_to)
                filling <= 1'b0;
        end else if (again_what != NOTHING) begin
          if (ready_zone[1]) begin
            again_what <= NOTHING;
            beat <= 2'd0;
            down <= opening;
            from <= opening ? zone_end - amount : zone_start + amount;
            to <= opening ? zone_end : zone_start;
            count <= zone_size - amount;
            moving <= zone_size > amount;
            if (zone_size <= amount)
                clear(zone_start, zone_end);
            else if (opening)
                clear(zone_start, zone_start + amount - 11'd1);
            else
                clear(zone_end - amount + 11'd1, zone_end);
          end
        end

        /////////////////  a character

        if (put_pending & open_first & ~busy) begin
            open_first <= 1'b0;
            repeats(INSERT_CHAR, 8'd1);
        end else if (put_pending & ~busy) begin
            // after the wrap or the insertion
            put_pending <= 1'b0;
            put_now <= 1'b1;
            to <= here;
            new_cell <= {attr, wait_char};
            if (col == 7'd79) begin
                if (wrap) begin
                    if (kind == TVI) begin
                        col <= 7'd0;
                        after_wrap <= 1'b1;
                    end else begin
                        pending <= 1'b1;
                    end
                end
            end else begin
                col <= col + 7'd1;
            end
        end else if (after_wrap & ~busy) begin
            // the TeleVideo goes to the next line at once
            after_wrap <= 1'b0;
            if (row != STATUS)
                line_feed;
        end

        if (stb) begin
            if (state == USER_LINE) begin
                if (ch == 7'h0d) begin
                    state <= TEXT;
                end else if (user_col < 7'd80) begin
                    put_now <= 1'b1;
                    to <= place(STATUS, user_col);
                    new_cell <= {4'b0001, 1'b0, ch};
                    user_col <= user_col + 7'd1;
                end
            end else if (state == UNTIL_Y) begin
                if (ch == 7'h19)
                    state <= TEXT;
            end else if (ch < 7'h20 & (state == TEXT | kind == ANSI)) begin
                // ------------------------------------ control characters
                case (ch)
                    7'h07: bell <= 1'b1;
                    7'h08: begin
                        pending <= 1'b0;
                        if (col != 7'd0) begin
                            col <= col - 7'd1;
                        end else if (kind == TVI & row != 5'd0) begin
                            col <= 7'd79;
                            row <= row - 5'd1;
                        end
                    end
                    7'h09: tabbing <= 1'b1;
                    7'h0a: begin
                        line_feed;
                        if (newline) col <= 7'd0;
                    end
                    7'h0b:
                        if (kind == TVI) begin
                            if (row != 5'd0) row <= row - 5'd1;
                        end else if (kind == ANSI) begin
                            line_feed;
                        end
                    7'h0c:
                        if (kind == TVI) begin
                            if (col != 7'd79) begin
                                col <= col + 7'd1;
                            end else begin
                                col <= 7'd0;
                                if (row < LAST) row <= row + 5'd1;
                            end
                        end else if (kind == ANSI) begin
                            line_feed;
                        end
                    7'h0d: {pending, col} <= 8'd0;
                    7'h0e: shift_out <= 1'b1;
                    7'h0f: shift_out <= 1'b0;
                    7'h16: if (kind == TVI & row < LAST) row <= row + 5'd1;
                    7'h1a:
                        if (kind == TVI) begin
                            {row, col} <= 12'd0;
                            clear(11'd0, 11'd1919);
                        end
                    7'h1e: if (kind == TVI) {row, col} <= 12'd0;
                    7'h1f:
                        if (kind == TVI) begin
                            col <= 7'd0;
                            line_feed;
                        end
                    7'h18: state <= TEXT;
                    7'h1b: begin
                        state <= ESC;
                    end
                    default: ;
                endcase
            end else begin
                case (state)
                    TEXT:
                        if (ch != 7'h7f) begin
                            wait_char <= shown;
                            put_pending <= 1'b1;
                            if (pending) begin
                                col <= 7'd0;
                                line_feed;
                            end
                            open_first <= insert;
                        end

                    ESC: begin
                        state <= TEXT;
                        if (kind != TVI | ch == "=") pending <= 1'b0;
                        case (kind)
                            TVI:
                                case (ch)
                                    "=": state <= ROW;
                                    "T", "t": clear(here, row_end);
                                    "Y", "y": clear(here, 11'd1919);
                                    "*", "+", ":", ";", ",": begin
                                        {row, col} <= 12'd0;
                                        clear(11'd0, 11'd1919);
                                    end
                                    "E": begin
                                        col <= 7'd0;
                                        repeats(INSERT_LINE, 8'd1);
                                    end
                                    "R": begin
                                        col <= 7'd0;
                                        repeats(DELETE_LINE, 8'd1);
                                    end
                                    "Q": repeats(INSERT_CHAR, 8'd1);
                                    "W": repeats(DELETE_CHAR, 8'd1);
                                    "q": insert <= 1'b1;
                                    "r": insert <= 1'b0;
                                    "j":
                                        if (row != 5'd0) row <= row - 5'd1;
                                        else repeats(SCROLL_DOWN, 8'd1);
                                    ")": attr[2] <= 1'b1;
                                    "(": attr[2] <= 1'b0;
                                    "G": state <= ATTR;
                                    ".": state <= SHAPE;
                                    "?": report <= 2'd1;
                                    "I": back_tab <= 1'b1;
                                    "1": tabs[col] <= 1'b1;
                                    "2": tabs[col] <= 1'b0;
                                    "3": tabs <= 80'd0;
                                    "b": reverse_screen <= 1'b1;
                                    "d": reverse_screen <= 1'b0;
                                    "f": begin
                                        state <= USER_LINE;
                                        user_col <= 7'd0;
                                    end
                                    "|": state <= UNTIL_Y;
                                    "Z", "_", "`": {state, skip} <= {SKIP, 3'd1};
                                    "x": {state, skip} <= {SKIP, 3'd3};
                                    "{", "}": {state, skip} <= {SKIP, 3'd4};
                                    default: ;
                                endcase
                            H19:
                                case (ch)
                                    "A": if (row != 5'd0) row <= row - 5'd1;
                                    "B": if (row < LAST) row <= row + 5'd1;
                                    "C": if (col != 7'd79) col <= col + 7'd1;
                                    "D": if (col != 7'd0) col <= col - 7'd1;
                                    "E": begin
                                        {row, col} <= 12'd0;
                                        clear(11'd0, 11'd1919);
                                    end
                                    "F": graphics <= 1'b1;
                                    "G": graphics <= 1'b0;
                                    "H": {row, col} <= 12'd0;
                                    "I":
                                        if (row != 5'd0) row <= row - 5'd1;
                                        else repeats(SCROLL_DOWN, 8'd1);
                                    "J": clear(here, 11'd1919);
                                    "K": clear(here, row_end);
                                    "L": begin
                                        col <= 7'd0;
                                        repeats(INSERT_LINE, 8'd1);
                                    end
                                    "M": begin
                                        col <= 7'd0;
                                        repeats(DELETE_LINE, 8'd1);
                                    end
                                    "N": repeats(DELETE_CHAR, 8'd1);
                                    "@": insert <= 1'b1;
                                    "O": insert <= 1'b0;
                                    "Y": state <= ROW;
                                    "Z": {out, out_n} <= {8'h1b, "/K", 16'd0, 3'd3};
                                    "b": clear(11'd0, here);
                                    "j": {s_row, s_col} <= {row, col};
                                    "k": {row, col} <= {s_row, s_col};
                                    "l": clear(row_start, row_end);
                                    "o": clear(row_start, here);
                                    "n": report <= 2'd1;
                                    "p": attr[0] <= 1'b1;
                                    "q": attr[0] <= 1'b0;
                                    "v": wrap <= 1'b1;
                                    "w": wrap <= 1'b0;
                                    "x": {state, set_1} <= {SET, 1'b1};
                                    "y": {state, set_1} <= {SET, 1'b0};
                                    "z": begin
                                        clear(11'd0, 11'd1999);
                                        {row, col, attr, insert, graphics, wrap} <= {12'd0, 4'd0, 3'b001};
                                    end
                                    default: ;
                                endcase
                            default:
                                case (ch)
                                    "[": begin
                                        state <= CSI;
                                        {np, question} <= 3'd0;
                                        for (i = 0; i < 4; i = i + 1)
                                            par[i] <= 8'd0;
                                    end
                                    "7": {s_row, s_col, s_attr, s_sets, s_out, s_origin} <= {row, col, attr, sets, shift_out, origin};
                                    "8": {row, col, attr, sets, shift_out, origin} <= {s_row, s_col, s_attr, s_sets, s_out, s_origin};
                                    "D": line_feed;
                                    "E": begin
                                        col <= 7'd0;
                                        line_feed;
                                    end
                                    "M":
                                        if (row == top) repeats(SCROLL_DOWN, 8'd1);
                                        else if (row != 5'd0) row <= row - 5'd1;
                                    "H": tabs[col] <= 1'b1;
                                    "Z": {out, out_n} <= {8'h1b, "[?6c", 3'd5};
                                    "c": restart <= 1'b1;
                                    "(", ")": {state, set_1} <= {CHARSET, ch[0]};
                                    "#": state <= HASH;
                                    default: ;
                                endcase
                        endcase
                    end

                    HASH: state <= TEXT;

                    ROW: begin
                        state <= COL;
                        if (less <= {2'd0, STATUS} & (kind != TVI | less <= {2'd0, LAST}))
                            row <= less[4:0];
                    end
                    COL: begin
                        state <= TEXT;
                        col <= less > 7'd79 ? 7'd79 : less;
                    end

                    // it takes the place of a character
                    ATTR: begin
                        state <= TEXT;
                        attr[3] <= ch[1];
                        attr[1:0] <= {ch[3], ch[2]};
                        hidden <= ch[0];
                        wait_char <= 8'h20;
                        put_pending <= 1'b1;
                    end

                    SHAPE: begin
                        state <= TEXT;
                        cur_shape <= ch[2:0] == 3'd0 ? 2'd0 : ch[2:0] <= 3'd2 ? 2'd2 : 2'd1;
                        cur_blink <= ch[0];
                    end

                    SKIP: begin
                        skip <= skip - 3'd1;
                        if (skip == 3'd1)
                            state <= TEXT;
                    end

                    SET: begin
                        state <= TEXT;
                        case (ch)
                            "1": if (~set_1) clear(11'd1920, 11'd1999);
                            "4": cur_shape <= set_1 ? 2'd2 : 2'd1;
                            "5": cur_shape <= set_1 ? 2'd0 : 2'd2;
                            "8": newline <= set_1;
                            default: ;
                        endcase
                    end

                    CHARSET: begin
                        state <= TEXT;
                        sets[set_1] <= ch == "0";
                    end

                    CSI:
                        if (ch >= "0" & ch <= "9") begin
                            if (par[np] < 8'd25)
                                par[np] <= {par[np][4:0], 3'd0} + {par[np][6:0], 1'b0} + {4'd0, ch[3:0]};
                            else
                                par[np] <= 8'd255;
                        end else if (ch == ";") begin
                            if (np != 2'd3) np <= np + 2'd1;
                        end else if (ch == "?") begin
                            question <= 1'b1;
                        end else if (ch >= 7'h40) begin
                            state <= TEXT;
                            pending <= 1'b0;
                            case (ch)
                                "A": row <= {3'd0, row - (row >= top ? top : 5'd0)} > one ? row - one[4:0] : row >= top ? top : 5'd0;
                                "B", "e": row <= {3'd0, (row <= bottom ? bottom : LAST) - row} > one ? row + one[4:0] : row <= bottom ? bottom : LAST;
                                "C", "a": col <= {1'b0, 7'd79 - col} > one ? col + one[6:0] : 7'd79;
                                "D": col <= {1'b0, col} > one ? col - one[6:0] : 7'd0;
                                "G", "`": col <= one > 8'd80 ? 7'd79 : one[6:0] - 7'd1;
                                "d": row <= one > 8'd24 ? LAST : one[4:0] - 5'd1;
                                "H", "f": begin
                                    if (origin)
                                        row <= {3'd0, top} + one > {3'd0, bottom} ? bottom : top + one[4:0] - 5'd1;
                                    else
                                        row <= one > 8'd24 ? LAST : one[4:0] - 5'd1;
                                    col <= p1 > 8'd80 ? 7'd79 : p1 == 8'd0 ? 7'd0 : p1[6:0] - 7'd1;
                                end
                                "J": if (p0 == 8'd0) clear(here, 11'd1919); else if (p0 == 8'd1) clear(11'd0, here); else clear(11'd0, 11'd1919);
                                "K": if (p0 == 8'd0) clear(here, row_end); else if (p0 == 8'd1) clear(row_start, here); else clear(row_start, row_end);
                                "L": if (row >= top & row <= bottom) {again_what, again, col} <= {INSERT_LINE, few, 7'd0};
                                "M": if (row >= top & row <= bottom) {again_what, again, col} <= {DELETE_LINE, few, 7'd0};
                                "@": repeats(INSERT_CHAR, few);
                                "P": repeats(DELETE_CHAR, few);
                                "X": clear(here, {1'b0, 7'd79 - col} < one ? row_end : here + {3'd0, one} - 11'd1);
                                "S": repeats(SCROLL_UP, few);
                                "T": repeats(SCROLL_DOWN, few);
                                "r": begin
                                    top <= one > 8'd23 ? 5'd0 : one[4:0] - 5'd1;
                                    bottom <= p1 == 8'd0 | p1 > 8'd24 | p1 <= one ? LAST : p1[4:0] - 5'd1;
                                    row <= origin & one <= 8'd23 ? one[4:0] - 5'd1 : 5'd0;
                                    col <= 7'd0;
                                end
                                "s": {s_row, s_col} <= {row, col};
                                "u": {row, col} <= {s_row, s_col};
                                "g": if (p0 == 8'd3) tabs <= 80'd0; else tabs[col] <= 1'b0;
                                "c": {out, out_n} <= {8'h1b, "[?6c", 3'd5};
                                "n": if (p0 == 8'd6) report <= 2'd2; else {out, out_n} <= {8'h1b, "[0n", 8'd0, 3'd4};
                                "h", "l":
                                    if (question)
                                        case (p0)
                                            8'd5: reverse_screen <= ch == "h";
                                            8'd6: begin
                                                origin <= ch == "h";
                                                row <= ch == "h" ? top : 5'd0;
                                                col <= 7'd0;
                                            end
                                            8'd7: wrap <= ch == "h";
                                            8'd25: cur_shape <= ch == "h" ? 2'd2 : 2'd0;
                                            default: ;
                                        endcase
                                    else if (p0 == 8'd4)
                                        insert <= ch == "h";
                                    else if (p0 == 8'd20)
                                        newline <= ch == "h";
                                "m": sgr <= {1'b1, 2'd0};
                                default: ;
                            endcase
                        end

                    default: state <= TEXT;
                endcase
            end
        end

        // the attributes of ESC [ ... m, one each clock
        if (sgr[2]) begin
            case (par[sgr[1:0]])
                8'd0: attr <= 4'd0;
                8'd2: attr[2] <= 1'b1;
                8'd4: attr[1] <= 1'b1;
                8'd5: attr[3] <= 1'b1;
                8'd7: attr[0] <= 1'b1;
                8'd22: attr[2] <= 1'b0;
                8'd24: attr[1] <= 1'b0;
                8'd25: attr[3] <= 1'b0;
                8'd27: attr[0] <= 1'b0;
                default: ;
            endcase
            sgr[1:0] <= sgr[1:0] + 2'd1;
            if (sgr[1:0] == np)
                sgr[2] <= 1'b0;
        end

        // the next stop is looked for column by column
        if (tabbing) begin
            pending <= 1'b0;
            if (col == 7'd79) begin
                tabbing <= 1'b0;
            end else begin
                col <= col + 7'd1;
                if (tabs[col + 7'd1])
                    tabbing <= 1'b0;
            end
        end
        if (back_tab) begin
            if (col == 7'd0) begin
                back_tab <= 1'b0;
            end else begin
                col <= col - 7'd1;
                if (tabs[col - 7'd1])
                    back_tab <= 1'b0;
            end
        end

        /////////////////  keyboard and reports

        if (key_stb) begin
            if (~key[7]) begin
                {out, out_n} <= {key, 32'd0, 3'd1};
            end else begin
                case (kind)
                    TVI:
                        case (key)
                            8'h80: {out, out_n} <= {8'h0b, 32'd0, 3'd1};
                            8'h81: {out, out_n} <= {8'h16, 32'd0, 3'd1};
                            8'h82: {out, out_n} <= {8'h0c, 32'd0, 3'd1};
                            8'h83: {out, out_n} <= {8'h08, 32'd0, 3'd1};
                            8'h84: {out, out_n} <= {8'h1e, 32'd0, 3'd1};
                            8'h85: {out, out_n} <= {8'h1b, "Q", 24'd0, 3'd2};
                            8'h86: {out, out_n} <= {8'h1b, "W", 24'd0, 3'd2};
                            8'h87: {out, out_n} <= {8'h1b, "I", 24'd0, 3'd2};
                            default: {out, out_n} <= {8'h01, (key[6] ? 8'h60 : 8'h40) + {4'd0, key[3:0]} - 8'd1, 8'h0d, 16'd0, 3'd3};
                        endcase
                    H19:
                        case (key)
                            8'h80: {out, out_n} <= {8'h1b, "A", 24'd0, 3'd2};
                            8'h81: {out, out_n} <= {8'h1b, "B", 24'd0, 3'd2};
                            8'h82: {out, out_n} <= {8'h1b, "C", 24'd0, 3'd2};
                            8'h83: {out, out_n} <= {8'h1b, "D", 24'd0, 3'd2};
                            8'h84: {out, out_n} <= {8'h1b, "H", 24'd0, 3'd2};
                            8'h85: {out, out_n} <= {8'h1b, "@", 24'd0, 3'd2};
                            8'h86: {out, out_n} <= {8'h1b, "N", 24'd0, 3'd2};
                            8'h87: {out, out_n} <= {8'h09, 32'd0, 3'd1};
                            8'h96: {out, out_n} <= {8'h1b, "P", 24'd0, 3'd2};
                            8'h97: {out, out_n} <= {8'h1b, "Q", 24'd0, 3'd2};
                            8'h98: {out, out_n} <= {8'h1b, "R", 24'd0, 3'd2};
                            default: {out, out_n} <= {8'h1b, 8'h52 + {4'd0, key[3:0]}, 24'd0, 3'd2};
                        endcase
                    default:
                        case (key)
                            8'h80: {out, out_n} <= {8'h1b, "[A", 16'd0, 3'd3};
                            8'h81: {out, out_n} <= {8'h1b, "[B", 16'd0, 3'd3};
                            8'h82: {out, out_n} <= {8'h1b, "[C", 16'd0, 3'd3};
                            8'h83: {out, out_n} <= {8'h1b, "[D", 16'd0, 3'd3};
                            8'h84: {out, out_n} <= {8'h1b, "[H", 16'd0, 3'd3};
                            8'h85: {out, out_n} <= {8'h1b, "[2~", 8'd0, 3'd4};
                            8'h86: {out, out_n} <= {8'h1b, "[3~", 8'd0, 3'd4};
                            8'h87: {out, out_n} <= {8'h1b, "[Z", 16'd0, 3'd3};
                            default: {out, out_n} <= {8'h1b, "O", 8'h4f + {4'd0, key[3:0]}, 16'd0, 3'd3};
                        endcase
                endcase
            end
        end else if (out_n != 3'd0) begin
            // with the queue full the rest is lost
            if (f_in + 4'd1 != f_out) begin
                fifo[f_in] <= out[39:32];
                f_in <= f_in + 4'd1;
            end
            out <= {out[31:0], 8'd0};
            out_n <= out_n - 3'd1;
        end else if (report == 2'd1) begin
            report <= 2'd0;
            if (kind == H19)
                {out, out_n} <= {8'h1b, "Y", {3'd0, row} + 8'h20, {1'b0, col} + 8'h20, 8'd0, 3'd4};
            else
                {out, out_n} <= {{3'd0, row} + 8'h20, {1'b0, col} + 8'h20, 8'h0d, 16'd0, 3'd3};
        end else if (report == 2'd2) begin
            rep_step <= rep_step + 3'd1;
            case (rep_step)
                3'd0: {out, out_n} <= {8'h1b, "[", 24'd0, 3'd2};
                3'd1: if (rep_tens != 4'd0) {out, out_n} <= {4'h3, rep_tens, 32'd0, 3'd1};
                3'd2: {out, out_n} <= {8'h30 + rep_units, ";", 24'd0, 3'd2};
                3'd4: if (rep_tens != 4'd0) {out, out_n} <= {4'h3, rep_tens, 32'd0, 3'd1};
                3'd5: {out, out_n} <= {8'h30 + rep_units, "R", 24'd0, 3'd2};
                3'd6: {report, rep_step} <= 5'd0;
                default: ;
            endcase
        end

        cur_row <= row;
        cur_col <= col;

        // another kind of terminal starts from the beginning, but it does not clear the screen
        old_kind <= kind;
        if (reset | restart | old_kind != kind) begin
            {pending, attr, hidden, graphics, insert, origin, sets, shift_out, newline} <= 0;
            {top, bottom, wrap} <= {5'd0, LAST, 1'b1};
            {state, sgr, tabbing, back_tab, report, rep_step, restart, reverse_screen, after_wrap, put_pending, open_first} <= 0;
            {s_row, s_col, s_attr, s_sets, s_out, s_origin} <= 0;
            {cur_shape, cur_blink} <= {2'd2, 1'b1};
            for (i = 0; i < 80; i = i + 1)
                tabs[i] <= i[2:0] == 3'd0;
        end
        if (reset | restart) begin
            {row, col} <= 12'd0;
            {moving, again_what, put_now} <= 0;
            clear(11'd0, 11'd1999);
        end
        if (reset)
            {f_in, f_out, out_n} <= 0;
    end

    initial begin
        {old_kind, ram_we, bell, beat, new_cell} = 0;
        {row, col, top, pending, attr, hidden, graphics, insert, origin, sets, shift_out, newline} = 0;
        {bottom, wrap} = {LAST, 1'b1};
        {state, sgr, tabbing, back_tab, report, rep_step, restart, reverse_screen, after_wrap, put_pending, open_first} = 0;
        {moving, filling, again_what, put_now, f_in, f_out, out_n} = 0;
        {cur_shape, cur_blink} = 3'b101;
        tabs = {10{8'h01}};
    end
endmodule
