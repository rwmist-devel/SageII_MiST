// Keyboard of the terminal: the PS/2 codes become ASCII, or a code from 80 for the keys that each terminal sends in its own
// way (rtl/sage_term.sv): 80 up, 81 down, 82 right, 83 left, 84 home, 85 insert, 86 delete character, 87 back tab,
// 91 to 9A F1 to F10, and 40h more with Shift.
// It is the one of Xerox820_MiST with the codes of a terminal.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module sage_kbd #(
    parameter CLK_KHZ = 84_000
) (
    input clk,
    input reset,

    input key_strobe, // one clock
    input key_pressed,
    input key_extended,
    input [7:0] key_code,
    input release_all,
    input spanish,

    output reg [7:0] data,
    output reg stb // one clock
);

    reg lshift, rshift, lctrl, rctrl, altgr, caps;
    wire shift = lshift | rshift;
    wire ctrl = lctrl | rctrl;

    /////////////////  CODES  /////////////////

    reg [7:0] plain; // the key alone
    reg [7:0] typed; // with shift or AltGr
    reg letter;
    reg main; // the numbers above the letters
    reg [8:0] key; // the one that is down

    always @(*) begin
        letter = 1'b0;
        main = 1'b0;
        plain = 8'h00;
        typed = 8'h00;
        case (key)
            9'h01c: {letter, plain} = {1'b1, "a"};
            9'h032: {letter, plain} = {1'b1, "b"};
            9'h021: {letter, plain} = {1'b1, "c"};
            9'h023: {letter, plain} = {1'b1, "d"};
            9'h024: {letter, plain} = {1'b1, "e"};
            9'h02b: {letter, plain} = {1'b1, "f"};
            9'h034: {letter, plain} = {1'b1, "g"};
            9'h033: {letter, plain} = {1'b1, "h"};
            9'h043: {letter, plain} = {1'b1, "i"};
            9'h03b: {letter, plain} = {1'b1, "j"};
            9'h042: {letter, plain} = {1'b1, "k"};
            9'h04b: {letter, plain} = {1'b1, "l"};
            9'h03a: {letter, plain} = {1'b1, "m"};
            9'h031: {letter, plain} = {1'b1, "n"};
            9'h044: {letter, plain} = {1'b1, "o"};
            9'h04d: {letter, plain} = {1'b1, "p"};
            9'h015: {letter, plain} = {1'b1, "q"};
            9'h02d: {letter, plain} = {1'b1, "r"};
            9'h01b: {letter, plain} = {1'b1, "s"};
            9'h02c: {letter, plain} = {1'b1, "t"};
            9'h03c: {letter, plain} = {1'b1, "u"};
            9'h02a: {letter, plain} = {1'b1, "v"};
            9'h01d: {letter, plain} = {1'b1, "w"};
            9'h022: {letter, plain} = {1'b1, "x"};
            9'h035: {letter, plain} = {1'b1, "y"};
            9'h01a: {letter, plain} = {1'b1, "z"};

            9'h016: {main, plain, typed} = {1'b1, "1", spanish & altgr ? "|" : "!"};
            9'h01e: {main, plain, typed} = {1'b1, "2", spanish & ~altgr ? 8'h22 : "@"};
            9'h026: {main, plain, typed} = {1'b1, "3", "#"};
            9'h025: {main, plain, typed} = {1'b1, "4", spanish & altgr ? "~" : "$"};
            9'h02e: {main, plain, typed} = {1'b1, "5", "%"};
            9'h036: {main, plain, typed} = {1'b1, "6", spanish ? "&" : "^"};
            9'h03d: {main, plain, typed} = {1'b1, "7", spanish ? "/" : "&"};
            9'h03e: {main, plain, typed} = {1'b1, "8", spanish ? "(" : "*"};
            9'h046: {main, plain, typed} = {1'b1, "9", spanish ? ")" : "("};
            9'h045: {main, plain, typed} = {1'b1, "0", spanish ? "=" : ")"};

            // the punctuation
            9'h04e: {plain, typed} = spanish ? {8'h27, "?"} : {"-", "_"};
            9'h055: {plain, typed} = spanish ? {8'h00, 8'h00} : {"=", "+"};
            9'h054: {plain, typed} = spanish ? {8'h60, altgr ? "[" : "^"} : {"[", "{"};
            9'h05b: {plain, typed} = spanish ? {"+", altgr ? "]" : "*"} : {"]", "}"};
            9'h04c: {plain, typed} = {";", ":"};
            9'h052: {plain, typed} = spanish ? {8'h27, altgr ? "{" : 8'h22} : {8'h27, 8'h22};
            9'h05d: {plain, typed} = spanish ? {"}", "}"} : {8'h5c, "|"};
            9'h00e: {plain, typed} = spanish ? {8'h5c, 8'h5c} : {8'h60, "~"};
            9'h041: {plain, typed} = spanish ? {",", ";"} : {",", "<"};
            9'h049: {plain, typed} = spanish ? {".", ":"} : {".", ">"};
            9'h04a: {plain, typed} = spanish ? {"-", "_"} : {"/", "?"};
            9'h061: {plain, typed} = spanish ? {"<", ">"} : {8'h5c, "|"};

            9'h029: {plain, typed} = {8'h20, 8'h20};
            9'h05a, 9'h15a: {plain, typed} = {8'h0d, 8'h0d};
            9'h066: {plain, typed} = {8'h08, 8'h08};
            9'h00d: {plain, typed} = {8'h09, 8'h87};
            9'h076: {plain, typed} = {8'h1b, 8'h1b};
            9'h171: {plain, typed} = {8'h7f, 8'h86};
            9'h169: {plain, typed} = {8'h0a, 8'h0a};
            9'h005: {plain, typed} = {8'h91, 8'hd1};
            9'h006: {plain, typed} = {8'h92, 8'hd2};
            9'h004: {plain, typed} = {8'h93, 8'hd3};
            9'h00c: {plain, typed} = {8'h94, 8'hd4};
            9'h003: {plain, typed} = {8'h95, 8'hd5};
            9'h00b: {plain, typed} = {8'h96, 8'hd6};
            9'h083: {plain, typed} = {8'h97, 8'hd7};
            9'h00a: {plain, typed} = {8'h98, 8'hd8};
            9'h001: {plain, typed} = {8'h99, 8'hd9};
            9'h009: {plain, typed} = {8'h9a, 8'hda};
            9'h175: {plain, typed} = {8'h80, 8'h80};
            9'h172: {plain, typed} = {8'h81, 8'h81};
            9'h174: {plain, typed} = {8'h82, 8'h82};
            9'h16b: {plain, typed} = {8'h83, 8'h83};
            9'h16c: {plain, typed} = {8'h84, 8'h84};
            9'h170: {plain, typed} = {8'h85, 8'h85};

            9'h070: {plain, typed} = {"0", "0"};
            9'h069: {plain, typed} = {"1", "1"};
            9'h072: {plain, typed} = {"2", "2"};
            9'h07a: {plain, typed} = {"3", "3"};
            9'h06b: {plain, typed} = {"4", "4"};
            9'h073: {plain, typed} = {"5", "5"};
            9'h074: {plain, typed} = {"6", "6"};
            9'h06c: {plain, typed} = {"7", "7"};
            9'h075: {plain, typed} = {"8", "8"};
            9'h07d: {plain, typed} = {"9", "9"};
            9'h071: {plain, typed} = {".", "."};
            9'h079: {plain, typed} = {"+", "+"};
            9'h07b: {plain, typed} = {"-", "-"};
            9'h07c: {plain, typed} = {"*", "*"};
            9'h14a: {plain, typed} = {"/", "/"};
            default: ;
        endcase
    end

    wire [7:0] char = letter ? (shift ^ caps ? plain - 8'h20 : plain) : shift | altgr ? typed : plain;
    reg [7:0] code;
    always @(*) begin
        code = char;
        if (ctrl) begin
            if (letter)
                code = {3'd0, plain[4:0]};
            else if (altgr & char == "[" | plain == "[")
                code = 8'h1b;
            else if (altgr & char == "]" | plain == "]")
                code = 8'h1d;
            else if (plain == 8'h5c)
                code = 8'h1c;
            else if (plain == "-" | plain == "_")
                code = 8'h1f;
            else if (main & plain == "2" | plain == 8'h20)
                code = 8'h00;
            else if (main & plain == "6")
                code = 8'h1e;
        end
    end
    wire valid = plain != 8'h00;

    /////////////////  KEYS  /////////////////

    // the first repetition after half a second, and then 15 each second
    localparam FIRST = 10'd500;
    localparam NEXT = 10'd66;

    reg [16:0] ms;
    reg tick;
    reg [9:0] wait_ms;
    reg down;
    reg send;
    wire [8:0] now = {key_extended, key_code};

    always @(posedge clk) begin
        tick <= 1'b0;
        ms <= ms + 17'd1;
        if (ms == CLK_KHZ - 1) begin
            ms <= 17'd0;
            tick <= 1'b1;
        end
        send <= 1'b0;

        if (key_strobe) begin
            case (now)
                9'h012: lshift <= key_pressed;
                9'h059: rshift <= key_pressed;
                9'h014: lctrl <= key_pressed;
                9'h114: rctrl <= key_pressed;
                9'h111: altgr <= key_pressed;
                9'h058: if (key_pressed) caps <= ~caps;
                default: begin
                    if (key_pressed) begin
                        if (~down | key != now) begin
                            key <= now;
                            down <= 1'b1;
                            wait_ms <= FIRST;
                            send <= 1'b1;
                        end
                    end else if (key == now) begin
                        down <= 1'b0;
                    end
                end
            endcase
        end else if (down & tick) begin
            wait_ms <= wait_ms - 10'd1;
            if (wait_ms == 10'd1) begin
                wait_ms <= NEXT;
                send <= 1'b1;
            end
        end

        stb <= send & valid;
        data <= code;

        if (release_all)
            {lshift, rshift, lctrl, rctrl, altgr, down} <= 6'd0;
        if (reset) begin
            {lshift, rshift, lctrl, rctrl, altgr, down, send} <= 7'd0;
            stb <= 1'b0;
        end
    end

    initial {caps, down, stb, ms, tick, lshift, rshift, lctrl, rctrl, altgr, send, key} = 0;

endmodule
