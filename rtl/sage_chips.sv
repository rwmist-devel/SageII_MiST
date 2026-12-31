// The Intel chips of the Sage II: 8253 (timers), 8259 (interrupts), 8251 (serial ports) and 8255 (parallel ports).
// Only what they do in this computer: the gates of the timers are always open, INTA of the 8259 is not connected.
//
// Each access takes one clock ("rd" or "wr"), and "dout" is what the register had before it.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

/////////////////////////////////  8253  /////////////////////////////////

// One counter. It counts in binary: BCD is not here
module sage_counter(
    input clk,
    input tick, // the falling edge of its clock
    input mode_wr, // control word, but not a latch
    input latch,
    input wr,
    input rd,
    input [7:0] din,
    output [7:0] dout,
    output reg out
);
    reg [2:0] mode;
    reg [1:0] rw;
    reg second_wr, second_rd;
    reg [15:0] count, value, held;
    reg latched;
    reg load; // the value goes to the counter with the next tick
    reg running;
    reg odd;

    wire [15:0] seen = latched ? held : count;
    assign dout = rw == 2'd2 | rw == 2'd3 & second_rd ? seen[15:8] : seen[7:0];
    wire last_wr = rw != 2'd3 | second_wr;
    wire [2:0] m = mode[1] ? {1'b0, mode[1:0]} : mode; // 6 and 7 are 2 and 3

    always @(posedge clk) begin
        if (tick) begin
            if (load) begin
                load <= 1'b0;
                running <= 1'b1;
                odd <= value[0];
                count <= m == 3'd3 ? {value[15:1], 1'b0} : value;
            end else if (running) begin
                case (m)
                    3'd2: begin
                        count <= count == 16'd1 ? value : count - 16'd1;
                        out <= count != 16'd2;
                    end
                    3'd3: begin
                        // the high half has one more tick with an odd number
                        if (count == 16'd2 | count == 16'd0 & odd & out) begin
                            if (odd & out & count == 16'd2) begin
                                count <= 16'd0;
                            end else begin
                                count <= {value[15:1], 1'b0};
                                odd <= value[0];
                                out <= ~out;
                            end
                        end else begin
                            count <= count - 16'd2;
                        end
                    end
                    3'd4, 3'd5: begin
                        count <= count - 16'd1;
                        out <= count != 16'd1;
                    end
                    default: begin
                        count <= count - 16'd1;
                        if (count == 16'd1)
                            out <= 1'b1;
                    end
                endcase
            end
        end

        if (rd) begin
            second_rd <= ~second_rd;
            if (rw != 2'd3 | second_rd)
                latched <= 1'b0;
        end
        if (latch & ~latched) begin
            latched <= 1'b1;
            held <= count;
        end
        if (wr) begin
            second_wr <= ~second_wr;
            case (rw)
                2'd1: value <= {8'h00, din};
                2'd2: value <= {din, 8'h00};
                default: if (second_wr) value[15:8] <= din; else value[7:0] <= din;
            endcase
            if (m == 3'd0) begin
                running <= 1'b0;
                out <= 1'b0;
            end
            // the modes 2 and 3 take a new value at the end of the period
            if (last_wr & ~((m == 3'd2 | m == 3'd3) & running))
                load <= 1'b1;
        end
        if (mode_wr) begin
            rw <= din[5:4];
            mode <= din[3:1];
            out <= din[3:1] != 3'd0;
            {second_wr, second_rd, latched, load, running} <= 5'd0;
        end
    end

    initial begin
        {mode, rw, second_wr, second_rd, count, value, held, latched, load, running, odd} = 0;
        out = 1'b0;
    end
endmodule

module sage_8253(
    input clk,
    input [2:0] tick,
    input rd,
    input wr,
    input [1:0] a,
    input [7:0] din,
    output [7:0] dout,
    output [2:0] out
);
    wire [7:0] q[3];
    assign dout = a == 2'd3 ? 8'hff : q[a];
    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : counters
            wire control = wr & a == 2'd3 & din[7:6] == i;
            sage_counter counter(
                .clk(clk),
                .tick(tick[i]),
                .mode_wr(control & din[5:4] != 2'd0),
                .latch(control & din[5:4] == 2'd0),
                .wr(wr & a == i),
                .rd(rd & a == i),
                .din(din),
                .dout(q[i]),
                .out(out[i])
            );
        end
    endgenerate
endmodule

/////////////////////////////////  8259  /////////////////////////////////

// Without INTA the programs ask for the number with the poll command
module sage_8259(
    input clk,
    input reset,
    input rd,
    input wr,
    input a,
    input [7:0] din,
    output [7:0] dout,
    input [7:0] ir,
    output reg int_o
);
    reg [7:0] imr, isr, edges, old_ir;
    reg [2:0] top; // the level of the lowest priority
    reg level, single, want_4, aeoi, read_isr, poll, special, rotate_auto;
    reg [1:0] state; // 0: ready, 1: ICW2, 2: ICW3, 3: ICW4

    wire [7:0] irr = level ? ir : edges & ir;

    // the levels turned so that the bit 0 has the most priority
    function [7:0] turn(input [7:0] x, input [2:0] n);
        reg [15:0] t;
        begin
            t = {x, x} >> n;
            turn = t[7:0];
        end
    endfunction
    function [3:0] first(input [7:0] x); // 8 if there is none
        casez (x)
            8'b???????1: first = 4'd0;
            8'b??????10: first = 4'd1;
            8'b?????100: first = 4'd2;
            8'b????1000: first = 4'd3;
            8'b???10000: first = 4'd4;
            8'b??100000: first = 4'd5;
            8'b?1000000: first = 4'd6;
            8'b10000000: first = 4'd7;
            default: first = 4'd8;
        endcase
    endfunction

    wire [2:0] start = top + 3'd1;
    wire [3:0] asks = first(turn(irr & ~imr, start));
    wire [3:0] serves = first(turn(special ? isr & ~imr : isr, start));
    wire some = asks < serves;
    wire [2:0] number = asks[2:0] + start;
    wire [3:0] in_service = first(turn(isr, start));
    wire [2:0] ending = in_service[2:0] + start;

    assign dout = poll ? {some, 4'd0, some ? number : 3'd7} : a ? imr : read_isr ? isr : irr;

    always @(posedge clk) begin
        old_ir <= ir;
        edges <= (edges | ir & ~old_ir) & ir;
        int_o <= some & state == 2'd0;

        if (rd) begin
            poll <= 1'b0;
            if (poll & some) begin
                edges[number] <= 1'b0;
                if (aeoi) begin
                    if (rotate_auto) top <= number;
                end else begin
                    isr[number] <= 1'b1;
                end
            end
        end

        if (wr & ~a) begin
            if (din[4]) begin
                level <= din[3];
                single <= din[1];
                want_4 <= din[0];
                state <= 2'd1;
                {imr, isr, edges, top} <= {24'd0, 3'd7};
                {aeoi, read_isr, poll, special, rotate_auto} <= 5'd0;
            end else if (din[3]) begin
                if (din[6]) special <= din[5];
                if (din[2]) poll <= 1'b1;
                else if (din[1]) read_isr <= din[0];
            end else begin
                case (din[7:5])
                    3'd1, 3'd5: if (in_service != 4'd8) begin
                        isr[ending] <= 1'b0;
                        if (din[7]) top <= ending;
                    end
                    3'd3: isr[din[2:0]] <= 1'b0;
                    3'd7: begin
                        isr[din[2:0]] <= 1'b0;
                        top <= din[2:0];
                    end
                    3'd6: top <= din[2:0];
                    3'd4: rotate_auto <= 1'b1;
                    3'd0: rotate_auto <= 1'b0;
                    default: ;
                endcase
            end
        end
        if (wr & a) begin
            case (state)
                2'd1: state <= ~single ? 2'd2 : want_4 ? 2'd3 : 2'd0;
                2'd2: state <= want_4 ? 2'd3 : 2'd0;
                2'd3: begin
                    aeoi <= din[1];
                    state <= 2'd0;
                end
                default: imr <= din;
            endcase
        end

        if (reset) begin
            {imr, isr, edges, top, state} <= {8'hff, 16'd0, 3'd7, 2'd0};
            {level, single, want_4, aeoi, read_isr, poll, special, rotate_auto, int_o} <= 9'd0;
        end
    end

    initial old_ir = 8'd0;
endmodule

/////////////////////////////////  8251  /////////////////////////////////

// The serial line and, at the same time, the whole bytes for the terminal of the core: "sent" when one has gone out,
// "put" to receive one. So the terminal does not care about speed or parity.
module sage_8251(
    input clk,
    input reset,
    input tick, // the clock of the baud rate: 16 times the speed, or 1 or 64
    input rd,
    input wr,
    input a, // 1: control and status
    input [7:0] din,
    output [7:0] dout,
    input rxd,
    output reg txd,
    input cts_n,
    input dsr_n,
    output dtr_n,
    output rts_n,
    output rxrdy,
    output txrdy,

    output reg sent,
    output reg [7:0] sent_data,
    input put,
    input [7:0] put_data,
    output accepts // the receiver is on and empty
);
    reg [7:0] mode, cmd;
    reg [1:0] step; // 0: mode, 1 and 2: synchronism characters, 3: commands
    reg one_sync;

    wire tx_en = cmd[0];
    wire rx_en = cmd[2];
    assign dtr_n = ~cmd[1];
    assign rts_n = ~cmd[5];

    wire [3:0] bits = 4'd5 + {2'd0, mode[3:2]};
    wire [5:0] period = mode[1:0] == 2'd3 ? 6'd63 : mode[1:0] == 2'd2 ? 6'd15 : 6'd0;
    wire [7:0] mask = 8'hff >> (4'd8 - bits);

    reg tx_full;
    reg [7:0] tx_buf;
    reg tx_on;
    reg [7:0] tx_sr;
    reg [3:0] tx_n;
    reg [5:0] tx_div;
    reg tx_par;

    reg rx_full;
    reg [7:0] rx_buf;
    reg pe, oe, fe;
    reg [1:0] rx_sync;
    reg rx_on;
    reg [3:0] rx_n;
    reg [5:0] rx_div;
    reg [7:0] rx_sr;
    reg rx_par;
    reg rx_bad;

    wire empty = ~tx_on & ~tx_full;
    assign dout = a ? {~dsr_n, 1'b0, fe, oe, pe, empty, rx_full, ~tx_full} : rx_buf;
    assign rxrdy = rx_full & rx_en;
    assign txrdy = ~tx_full & tx_en & ~cts_n;
    assign accepts = rx_en & ~rx_full & step == 2'd3;

    always @(posedge clk) begin
        rx_sync <= {rx_sync[0], rxd};
        sent <= 1'b0;

        // -------------------------------- transmitter
        if (~tx_on) begin
            txd <= ~cmd[3];
            if (tx_full & tx_en & ~cts_n & tick) begin
                tx_on <= 1'b1;
                tx_full <= 1'b0;
                tx_sr <= tx_buf & mask;
                tx_par <= ~mode[5];
                tx_n <= 4'd0;
                tx_div <= period;
                txd <= 1'b0;
                sent_data <= tx_buf & mask;
            end
        end else if (tick) begin
            tx_div <= tx_div - 6'd1;
            if (tx_div == 6'd0) begin
                tx_div <= period;
                tx_n <= tx_n + 4'd1;
                if (tx_n < bits) begin
                    txd <= tx_sr[0];
                    tx_par <= tx_par ^ tx_sr[0];
                    tx_sr <= {1'b0, tx_sr[7:1]};
                end else if (tx_n == bits & mode[4]) begin
                    txd <= tx_par;
                end else begin
                    txd <= 1'b1;
                end
                // the end of the stop bits: one, or two if there are more
                if (tx_n == bits + {3'd0, mode[4]} + {3'd0, mode[7]} + 4'd1) begin
                    tx_on <= 1'b0;
                    sent <= 1'b1;
                end
            end
        end

        // -------------------------------- receiver
        if (~rx_on) begin
            if (rx_en & tick & ~rx_sync[1]) begin
                rx_on <= 1'b1;
                rx_n <= 4'd0;
                rx_div <= {1'b0, period[5:1]};
                rx_par <= ~mode[5];
                rx_bad <= 1'b0;
                rx_sr <= 8'h00;
            end
        end else if (tick) begin
            rx_div <= rx_div - 6'd1;
            if (rx_div == 6'd0) begin
                rx_div <= period;
                rx_n <= rx_n + 4'd1;
                if (rx_n == 4'd0) begin
                    if (rx_sync[1])
                        rx_on <= 1'b0; // it was noise
                end else if (rx_n <= bits) begin
                    rx_sr[rx_n - 4'd1] <= rx_sync[1];
                    rx_par <= rx_par ^ rx_sync[1];
                end else if (rx_n == bits + 4'd1 & mode[4]) begin
                    rx_bad <= rx_sync[1] != rx_par;
                end else begin
                    rx_on <= 1'b0;
                    rx_full <= 1'b1;
                    rx_buf <= rx_sr;
                    if (rx_full & ~(rd & ~a)) oe <= 1'b1;
                    if (~rx_sync[1]) fe <= 1'b1;
                    if (rx_bad) pe <= 1'b1;
                end
            end
        end
        if (rd & ~a)
            rx_full <= 1'b0;
        if (put & rx_en) begin
            rx_full <= 1'b1;
            rx_buf <= put_data & mask;
        end

        // -------------------------------- the CPU
        if (wr & ~a) begin
            tx_full <= 1'b1;
            tx_buf <= din;
        end
        if (wr & a) begin
            case (step)
                2'd0: begin
                    mode <= din;
                    one_sync <= din[7];
                    step <= din[1:0] == 2'd0 ? 2'd1 : 2'd3;
                end
                2'd1: step <= one_sync ? 2'd3 : 2'd2;
                2'd2: step <= 2'd3;
                default: begin
                    cmd <= din;
                    if (din[4]) {pe, oe, fe} <= 3'd0;
                    if (din[6]) begin
                        step <= 2'd0;
                        cmd <= 8'd0;
                        {tx_full, tx_on, rx_full, rx_on, pe, oe, fe} <= 7'd0;
                    end
                end
            endcase
        end
        if (reset) begin
            {step, mode, cmd} <= 18'd0;
            {tx_full, tx_on, rx_full, rx_on, pe, oe, fe} <= 7'd0;
            txd <= 1'b1;
        end
    end

    initial begin
        rx_sync = 2'b11;
        txd = 1'b1;
        {sent, sent_data} = 0;
    end
endmodule

/////////////////////////////////  8255  /////////////////////////////////

// Mode 0. A port that is an output reads back what was written
module sage_8255(
    input clk,
    input reset,
    input rd,
    input wr,
    input [1:0] a,
    input [7:0] din,
    output reg [7:0] dout,
    input [7:0] pa_i,
    input [7:0] pb_i,
    output reg [7:0] pa,
    output reg [7:0] pb,
    output reg [7:0] pc,
    output reg [1:0] pc_out // the halves of the port C that are outputs: high, low
);
    reg pa_in, pb_in;
    always @(*) begin
        case (a)
            2'd0: dout = pa_in ? pa_i : pa;
            2'd1: dout = pb_in ? pb_i : pb;
            2'd2: dout = pc | {{4{~pc_out[1]}}, {4{~pc_out[0]}}};
            default: dout = 8'hff;
        endcase
    end
    always @(posedge clk) begin
        if (wr) begin
            case (a)
                2'd0: pa <= din;
                2'd1: pb <= din;
                2'd2: pc <= din;
                default:
                    if (din[7]) begin
                        {pa_in, pb_in} <= {din[4], din[1]};
                        pc_out <= {~din[3], ~din[0]};
                        {pa, pb, pc} <= 24'd0;
                    end else begin
                        pc[din[3:1]] <= din[0];
                    end
            endcase
        end
        if (reset) begin
            {pa_in, pb_in, pc_out} <= 4'b1100;
            {pa, pb, pc} <= 24'd0;
        end
    end
endmodule
