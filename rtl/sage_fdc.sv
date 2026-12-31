// uPD765 and the two drives of the Sage II. The computer uses it without DMA: it waits for each byte.
// It is the one of Dimension68K_MiST, with the control lines of the Sage: they come from a 8255, and the unit bits of the
// commands are always 0.
//
// The images are the sectors of 512 bytes one after another, by cylinder, side and number, in double density:
//
//   size      cylinders x sides x sectors
//   163840    40 x 1 x 8     from 1
//   184320    40 x 1 x 9     from 1
//   204800    40 x 1 x 10    from 0
//   327680    40 x 2 x 8     from 1
//   368640    40 x 2 x 9     from 1
//   409600    40 x 2 x 10    from 0
//   655360    80 x 2 x 8     from 1, the one of the Sage
//   737280    80 x 2 x 9     from 1
//   819200    80 x 2 x 10    from 0
//
// The disk turns at 300 rpm, with the sectors in their order (0 5 1 6 2 7 3 8 4 9), and a byte takes 32 us.
// With "fast" it does not wait for the disk, only for the CPU. A byte that the CPU does not take in time is not lost
// at once: the disk waits for it.
//
// A disk of 40 cylinders can be in a drive of 40 or in one of 80, that takes two steps for each cylinder: the cylinder
// that the command asks for says which one it is.
//
// The user can change the image at any moment. A command that is going on ends then as not ready, and nothing of it goes to
// the new disk. The drive and the block are fixed while the SD card is asked, and a request is never taken away before its
// answer, not even in a reset.
//
// The READY line does not come from the drives, the programs move it: without a disk a command never ends, until they
// take READY away.
//
// FORMAT writes the sectors that the image has a place for. SCAN and READ A TRACK are not here.
//
// Shaeon (Carlos Palmero) for rwmist-devel. GPL v3 or later.

module sage_fdc #(
    parameter CLK_MHZ = 84
) (
    input clk,
    input reset,

    input rd, // of the data, one clock
    input wr,
    input [1:0] sel, // drives 1 and 0
    input rdy,
    input tc_line,
    input fres, // reset of the chip
    input [7:0] din,
    output [7:0] status,
    output [7:0] dout,
    output int_n,

    input fast,
    input [1:0] wprot,
    input [1:0] img_mounted,
    input [31:0] img_size,

    output reg [31:0] sd_lba,
    output reg [1:0] sd_rd,
    output reg [1:0] sd_wr,
    input sd_ack,
    input [8:0] sd_buff_addr,
    input [7:0] sd_buff_dout,
    output reg [7:0] sd_buff_din,
    input sd_buff_wr,
    output reg led
);

    /////////////////  DISKS  /////////////////

    reg [1:0] present;
    reg [1:0] two_sides, tracks_80, from_1;
    reg [3:0] per_track[2];

    integer k;
    always @(posedge clk) begin
        for (k = 0; k < 2; k = k + 1) begin
            if (img_mounted[k]) begin
                present[k] <= 1'b1;
                case (img_size)
                    32'd163840: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b001, 4'd8};
                    32'd184320: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b001, 4'd9};
                    32'd204800: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b000, 4'd10};
                    32'd327680: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b011, 4'd8};
                    32'd368640: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b011, 4'd9};
                    32'd409600: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b010, 4'd10};
                    32'd655360: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b111, 4'd8};
                    32'd737280: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b111, 4'd9};
                    32'd819200: {tracks_80[k], two_sides[k], from_1[k], per_track[k]} <= {3'b110, 4'd10};
                    default: present[k] <= 1'b0;
                endcase
            end
        end
    end

    localparam [1:0] COMMAND = 2'd0, EXECUTE = 2'd1, RESULT = 2'd2;
    reg [1:0] phase;

    localparam [4:0]
        IDLE = 5'd0, DECODE = 5'd1, SEARCH = 5'd2, LOAD = 5'd3, TURN = 5'd4, SEND = 5'd5, TAKE = 5'd6, FILL = 5'd7,
        SAVE = 5'd8, WAIT_TC = 5'd9, FORMAT = 5'd10, READ_ID = 5'd11, LOST = 5'd12, FINISH = 5'd13, FILL_END = 5'd14, CLOSE = 5'd15;
    localparam [4:0] NO_DISK = 5'd16;
    reg [4:0] state;
    wire busy = state == LOAD | state == SAVE | state == FILL | state == FILL_END;

    wire connected = |sel;
    reg cmd_unit; // the one of the command that is going on
    wire unit = phase == EXECUTE & state != DECODE ? cmd_unit : ~sel[0];
    wire there = connected & present[unit];
    reg old_tc;
    wire tc = tc_line & ~old_tc;

    reg [6:0] cyl[2]; // where the heads are
    wire [6:0] here = cyl[unit];
    wire [3:0] sectors = per_track[unit];
    wire base = from_1[unit];

    /////////////////  TIME  /////////////////

    reg [6:0] us_div;
    reg us;
    always @(posedge clk) begin
        us <= 1'b0;
        us_div <= us_div + 7'd1;
        if (us_div == CLK_MHZ - 1) begin
            us_div <= 7'd0;
            us <= 1'b1;
        end
    end

    // the place of the disk under the heads, and the sector that is there
    reg [14:0] turn_us;
    reg [3:0] place;
    wire [14:0] place_us = sectors == 4'd8 ? 15'd25000 : sectors == 4'd9 ? 15'd22222 : 15'd20000;
    wire place_end = us & turn_us >= place_us - 15'd1;
    reg passes; // a sector starts
    reg index;
    wire [3:0] under = sectors == 4'd10 ? {1'b0, place[3:1]} + (place[0] ? 4'd5 : 4'd0) : place;
    always @(posedge clk) begin
        passes <= 1'b0;
        index <= 1'b0;
        if (us)
            turn_us <= turn_us + 15'd1;
        if (place_end) begin
            turn_us <= 15'd0;
            place <= place + 4'd1;
            passes <= 1'b1;
            if (place >= sectors - 4'd1) begin
                place <= 4'd0;
                index <= 1'b1;
            end
        end
    end

    /////////////////  BUFFER  /////////////////

    (* ramstyle = "M9K" *) reg [7:0] buffer[512];
    reg [8:0] b_addr;
    reg b_we;
    reg [7:0] b_din;
    reg [7:0] b_q;
    reg loading;
    always @(posedge clk) begin
        if (sd_buff_wr & sd_ack & loading)
            buffer[sd_buff_addr] <= sd_buff_dout;
        sd_buff_din <= buffer[sd_buff_addr];
    end
    always @(posedge clk) begin
        if (b_we)
            buffer[b_addr] <= b_din;
        b_q <= buffer[b_addr];
    end

    /////////////////  COMMANDS  /////////////////

    reg [3:0] n; // byte of the command or of the result
    reg [7:0] cmd[9];
    reg [7:0] res[7];
    reg [3:0] res_last;

    wire [4:0] code = n == 4'd0 ? din[4:0] : cmd[0][4:0];
    reg [3:0] cmd_last;
    always @(*) begin
        case (code)
            5'h03, 5'h0f: cmd_last = 4'd2;
            5'h04, 5'h07, 5'h0a: cmd_last = 4'd1;
            5'h05, 5'h06, 5'h09, 5'h0c, 5'h02: cmd_last = 4'd8;
            5'h0d: cmd_last = 4'd5;
            default: cmd_last = 4'd0;
        endcase
    end
    reg [3:0] n_last; // the same, for the command that is going on


    reg drq;
    reg ended; // the end of the transfer has come
    reg res_int;
    reg [9:0] left; // bytes
    reg [6:0] wait_us;
    reg [9:0] gap_us;
    reg [1:0] turns;
    reg [1:0] fid; // byte of the ID that FORMAT asks for
    reg [7:0] fr; // its sector
    reg f_ok;
    reg [7:0] fcount;
    reg asked; // to the SD card
    reg swapped; // the disk has changed since the command began
    wire changes = swapped | img_mounted[unit];
    reg stop; // a reset that waits for the SD card
    reg [7:0] st0, st1, st2;
    reg [7:0] c, h, r;
    reg [9:0] silence; // ms without the CPU
    reg [9:0] silence_us;

    wire [1:0] us_n = cmd[1][1:0];
    wire side = cmd[1][2];
    wire is_write = cmd[0][4:0] == 5'h05 | cmd[0][4:0] == 5'h09;
    wire is_format = cmd[0][4:0] == 5'h0d;
    wire to_cpu = ~is_write & ~is_format;
    wire mfm = cmd[0][6];

    // the cylinder of the disk
    reg [7:0] fc; // the one of the ID of FORMAT
    reg [3:0] next_id;
    reg [1:0] twice; // two steps for each one, the last time that it was known
    wire [7:0] wanted = is_format ? fc : c;
    wire one_step = wanted == {1'b0, here};
    wire two_steps = ~tracks_80[unit] & wanted == {2'b00, here[6:1]} & ~here[0];
    wire [6:0] id_cyl = ~tracks_80[unit] & (twice[unit] | here >= 7'd40) ? {1'b0, here[6:1]} : here;

    // sectors before this track, and the one in it
    wire [7:0] head_track = two_sides[unit] ? {wanted[6:0], side} : {1'b0, wanted[6:0]};
    wire [7:0] number = (is_format ? fr : r) - {7'd0, base};
    wire [10:0] place_lba = sectors == 4'd8 ? {head_track, 3'd0} : sectors == 4'd9 ? {head_track, 3'd0} + {3'd0, head_track} :
        {head_track, 3'd0} + {2'd0, head_track, 1'b0};
    wire on_disk = id_cyl < (tracks_80[unit] ? 7'd80 : 7'd40) & (two_sides[unit] | ~side);
    wire there_is = (one_step | two_steps) & wanted < (tracks_80[unit] ? 8'd80 : 8'd40) & (two_sides[unit] | ~side) & number < {4'd0, sectors};
    // the ID that the command wants
    wire found = there_is & mfm & h == {7'd0, side} & cmd[5] == 8'd2;

    /////////////////  SEEK  /////////////////

    reg seeking;
    reg [1:0] seek_us;
    reg seek_unit;
    reg seek_head;
    reg seek_ok; // there is a drive
    reg [6:0] seek_to;
    reg [3:0] step_rate;
    reg [14:0] step_us;
    reg seek_int;
    reg [7:0] seek_st0;

    assign status = {phase == COMMAND | phase == RESULT | drq, phase == RESULT | phase == EXECUTE & to_cpu, phase == EXECUTE,
        phase != COMMAND | n != 4'd0, 2'b00, seeking & seek_us == 2'd1, seeking & seek_us == 2'd0};
    assign dout = phase == RESULT ? res[n[2:0]] : b_q;
    assign int_n = ~(drq | res_int | seek_int);

    wire [7:0] us_bits = {5'd0, side, us_n};

    always @(posedge clk) begin
        b_we <= 1'b0;
        led <= phase == EXECUTE | seeking;

        old_tc <= tc_line;

        // ------------------------------------------ the CPU
        if (wr & phase == COMMAND) begin
            cmd[n] <= din;
            n <= n + 4'd1;
            if (n == cmd_last) begin
                n <= 4'd0;
                phase <= EXECUTE;
                state <= DECODE;
                ended <= 1'b0;
                swapped <= 1'b0;
                {st0, st1, st2} <= 24'd0;
            end
        end
        if (rd & phase == RESULT) begin
            res_int <= 1'b0;
            n <= n + 4'd1;
            if (n == res_last) begin
                n <= 4'd0;
                phase <= COMMAND;
            end
        end

        // the CPU has gone away
        if (~drq | phase != EXECUTE) begin
            silence <= 10'd0;
            silence_us <= 10'd0;
        end else if (us) begin
            silence_us <= silence_us + 10'd1;
            if (silence_us == 10'd999) begin
                silence_us <= 10'd0;
                silence <= silence + 10'd1;
            end
        end

        // ------------------------------------------ execution
        if (us & wait_us != 7'd0)
            wait_us <= wait_us - 7'd1;
        if (us & gap_us != 10'd0)
            gap_us <= gap_us - 10'd1;

        // The CPU gives the end when the last byte is ready, before it takes it or writes it
        if (tc & phase == EXECUTE) begin
            ended <= 1'b1;
            wait_us <= 7'd40;
        end

        case (state)
            IDLE: ;

            DECODE: begin
                cmd_unit <= unit;
                state <= IDLE;
                phase <= COMMAND;
                {c, h, r} <= {cmd[2], cmd[3], cmd[4]};
                turns <= 2'd0;
                fcount <= 8'd0;
                case (cmd[0][4:0])
                    5'h03: step_rate <= cmd[1][7:4];
                    5'h04: begin
                        res[0] <= {1'b0, wprot[unit] & connected, rdy, connected & here == 7'd0, there & two_sides[unit], side, us_n};
                        {res_last, phase} <= {4'd0, RESULT};
                    end
                    5'h07, 5'h0f: begin
                        seeking <= 1'b1;
                        seek_int <= 1'b0;
                        seek_us <= us_n;
                        seek_unit <= unit;
                        seek_ok <= connected;
                        seek_head <= side & cmd[0][3];
                        seek_to <= cmd[0][3] ? (cmd[2] > 8'd83 ? 7'd83 : cmd[2][6:0]) : 7'd0;
                        step_us <= 15'd100;
                    end
                    5'h08: begin
                        res[0] <= seek_int ? seek_st0 : 8'h80;
                        res[1] <= seek_pcn;
                        {res_last, phase} <= {seek_int ? 4'd1 : 4'd0, RESULT};
                        seek_int <= 1'b0;
                    end
                    5'h02, 5'h05, 5'h06, 5'h09, 5'h0a, 5'h0c, 5'h0d: begin
                        phase <= EXECUTE;
                        state <= SEARCH;
                    end
                    default: begin
                        res[0] <= 8'h80;
                        {res_last, phase} <= {4'd0, RESULT};
                    end
                endcase
            end

            SEARCH: begin
                left <= 10'd512;
                b_addr <= 9'd0;
                fid <= 2'd0;
                wait_us <= 7'd20;
                asked <= 1'b0;
                if (found & ~is_format & one_step != two_steps)
                    twice[unit] <= two_steps;
                if (~rdy) begin
                    st0 <= 8'h48;
                    state <= FINISH;
                end else if (~there) begin
                    state <= NO_DISK;
                end else if ((is_write | is_format) & wprot[unit]) begin
                    {st0, st1} <= 16'h4002;
                    state <= FINISH;
                end else if (is_format) begin
                    if (fast | index)
                        state <= FORMAT;
                end else if (cmd[0][4:0] == 5'h0a) begin
                    state <= mfm & on_disk ? READ_ID : LOST;
                end else if (~found) begin
                    state <= LOST;
                end else begin
                    state <= is_write ? TURN : LOAD;
                end
            end

            // the ID does not appear in two turns of the disk
            LOST: begin
                if (index)
                    turns <= turns + 2'd1;
                if (turns == 2'd2 | fast) begin
                    st0 <= 8'h40;
                    st1 <= ~mfm | ~on_disk ? 8'h01 : 8'h04;
                    if (mfm & on_disk & ~one_step & ~two_steps & cmd[0][4:0] != 5'h0a)
                        st2 <= 8'h10;
                    state <= FINISH;
                end
                if (ended) begin
                    st0 <= 8'h40;
                    st1 <= 8'h04;
                    state <= FINISH;
                end
            end

            // the programs count the sectors of a track with this: each time it has to be another one
            READ_ID:
                if (fast | passes) begin
                    {c, h, r} <= {1'b0, id_cyl, 7'd0, side, 4'd0, (fast ? next_id : under) + {3'd0, base}};
                    next_id <= next_id >= sectors - 4'd1 ? 4'd0 : next_id + 4'd1;
                    state <= FINISH;
                end

            NO_DISK: if (ended) begin
                {st0, st1} <= 16'h4001;
                state <= FINISH;
            end

            LOAD: begin
                loading <= 1'b1;
                if (~asked & changes) begin
                    {st0, st1} <= 16'h4800;
                    loading <= 1'b0;
                    state <= FINISH;
                end else if (~asked & ~sd_ack) begin
                    sd_lba <= {21'd0, place_lba} + {24'd0, number};
                    sd_rd[unit] <= 1'b1;
                    asked <= 1'b1;
                end else if (asked & sd_ack) begin
                    sd_rd <= 2'd0;
                end else if (asked & sd_rd == 2'd0 & ~sd_ack) begin
                    loading <= 1'b0;
                    state <= TURN;
                end
            end

            TURN:
                if (fast | passes & under == number[3:0]) begin
                    state <= to_cpu ? SEND : TAKE;
                    wait_us <= 7'd2;
                end

            // a byte for the CPU each 32 us
            SEND:
                if (ended | silence == 10'd200) begin
                    drq <= 1'b0;
                    state <= CLOSE;
                    wait_us <= 7'd60;
                    if (~ended)
                        {st0, st1} <= 16'h4010;
                end else if (drq) begin
                    if (rd) begin
                        drq <= 1'b0;
                        b_addr <= b_addr + 9'd1;
                        left <= left - 10'd1;
                    end
                end else if (left == 10'd0) begin
                    state <= WAIT_TC;
                    gap_us <= 10'd600;
                end else if (wait_us == 7'd0) begin
                    drq <= 1'b1;
                    wait_us <= fast ? 7'd1 : 7'd32;
                end

            // and from it
            TAKE:
                if (silence == 10'd200) begin
                    drq <= 1'b0;
                    state <= FINISH;
                    {st0, st1} <= 16'h4010;
                end else if (drq) begin
                    if (wr) begin
                        drq <= 1'b0;
                        b_we <= 1'b1;
                        b_din <= din;
                        left <= left - 10'd1;
                    end else if (ended & wait_us == 7'd0) begin
                        // the rest of the sector is zeros
                        drq <= 1'b0;
                        state <= FILL;
                    end
                end else begin
                    if (b_we)
                        b_addr <= b_addr + 9'd1;
                    if (~b_we) begin
                        if (left == 10'd0)
                            state <= SAVE;
                        else if (ended)
                            state <= FILL;
                        else if (wait_us == 7'd0) begin
                            drq <= 1'b1;
                            wait_us <= fast ? 7'd1 : 7'd32;
                        end
                    end
                end

            FILL: begin
                b_we <= 1'b1;
                b_din <= is_format ? cmd[5] : 8'h00;
                left <= left - 10'd1;
                if (b_we)
                    b_addr <= b_addr + 9'd1;
                if (left == 10'd1)
                    state <= FILL_END;
            end

            FILL_END: state <= SAVE;

            SAVE: begin
                if (~asked & (changes | ~there | wprot[unit])) begin
                    {st0, st1} <= ~changes & there ? 16'h4002 : 16'h4800;
                    state <= FINISH;
                end else if (~asked & ~sd_ack) begin
                    if (~is_format | f_ok) begin
                        sd_lba <= {21'd0, place_lba} + {24'd0, number};
                        sd_wr[unit] <= 1'b1;
                        asked <= 1'b1;
                    end else begin
                        state <= FORMAT;
                    end
                end else if (asked & sd_ack) begin
                    sd_wr <= 2'd0;
                end else if (asked & sd_wr == 2'd0 & ~sd_ack) begin
                    state <= is_format ? FORMAT : WAIT_TC;
                    gap_us <= 10'd600;
                    asked <= 1'b0;
                    {b_addr, left} <= {9'd0, 10'd512};
                end
            end

            // the CPU ends the transfer after the last byte that it wants. If not, the next sector
            WAIT_TC:
                if (ended) begin
                    state <= CLOSE;
                    wait_us <= 7'd60;
                end else if (gap_us == 10'd0) begin
                    if (r == cmd[6]) begin
                        {st0, st1} <= 16'h4080;
                        state <= FINISH;
                    end else begin
                        r <= r + 8'd1;
                        turns <= 2'd0;
                        state <= SEARCH;
                    end
                end

            // The result comes some time after the end, when the CRC has gone by. The ROM counts on it: it reads the
            // data register once more, and that is not the first byte of the result
            CLOSE:
                if (wait_us == 7'd0)
                    state <= FINISH;

            // Four bytes, the ID, for each sector. The ROM waits for the interrupt to go away and to come back, so there is some
            // time between them, as in the real chip
            FORMAT:
                if (silence == 10'd200) begin
                    drq <= 1'b0;
                    {st0, st1} <= 16'h4010;
                    state <= FINISH;
                end else if (drq) begin
                    if (wr) begin
                        drq <= 1'b0;
                        wait_us <= 7'd20;
                        fid <= fid + 2'd1;
                        case (fid)
                            2'd0: {fc, f_ok} <= {din, mfm};
                            2'd1: f_ok <= f_ok & din == {7'd0, side};
                            2'd2: fr <= din;
                            2'd3: begin
                                f_ok <= f_ok & din == 8'd2 & there_is;
                                if (one_step != two_steps)
                                    twice[unit] <= two_steps;
                                fcount <= fcount + 8'd1;
                                {b_addr, left} <= {9'd0, 10'd512};
                                asked <= 1'b0;
                                state <= FILL;
                            end
                        endcase
                    end
                end else if (fid == 2'd0 & fcount == cmd[3]) begin
                    state <= FINISH;
                end else if (wait_us == 7'd0 & (fid != 2'd0 | fast | passes | fcount == 8'd0)) begin
                    drq <= 1'b1;
                end

            FINISH: begin
                res[0] <= st0 | us_bits;
                res[1] <= st1;
                res[2] <= st2;
                res[3] <= c;
                res[4] <= h;
                res[5] <= r;
                res[6] <= cmd[0][4:0] == 5'h0a ? 8'd2 : is_format ? cmd[2] : cmd[5];
                if (~is_format & cmd[0][4:0] != 5'h0a & st0[7:6] == 2'd0) begin
                    res[5] <= r + 8'd1;
                    if (r == cmd[6]) begin
                        res[3] <= c + 8'd1;
                        res[5] <= 8'd1;
                    end
                end
                n <= 4'd0;
                res_last <= 4'd6;
                res_int <= 1'b1;
                phase <= RESULT;
                state <= IDLE;
            end

            default: state <= IDLE;
        endcase

        if (img_mounted[unit] & phase == EXECUTE)
            swapped <= 1'b1;

        // without READY, or with another disk, the command ends, but not in the middle of a block of the SD card
        if ((~rdy | swapped & state != NO_DISK) & (state == LOST | state == READ_ID | state == NO_DISK | state == TURN | state == SEND | state == TAKE |
            state == WAIT_TC | state == FORMAT | state == SEARCH)) begin
            drq <= 1'b0;
            {st0, st1} <= 16'h4800;
            state <= FINISH;
        end

        // ------------------------------------------ the heads
        if (seeking & us) begin
            step_us <= step_us - 15'd1;
            if (step_us == 15'd0) begin
                // 2 ms for each unit of the rate, with the clock of the 5.25" drives
                step_us <= fast ? 15'd50 : {4'd0, 5'd16 - {1'b0, step_rate}, 6'd0} * 15'd31;
                if (~seek_ok | cyl[seek_unit] == seek_to) begin
                    seeking <= 1'b0;
                    seek_int <= 1'b1;
                    seek_st0 <= {seek_ok ? 4'h2 : 4'h7, seek_ok ? 1'b0 : 1'b1, seek_head, seek_us};
                    seek_pcn <= {1'b0, seek_to};
                end else if (cyl[seek_unit] < seek_to) begin
                    cyl[seek_unit] <= cyl[seek_unit] + 7'd1;
                end else begin
                    cyl[seek_unit] <= cyl[seek_unit] - 7'd1;
                end
            end
        end

        // the resets, the one of the computer and the one of the chip, leave alone a block that is on its way to the SD card
        stop <= reset | fres | stop & busy;
        if (stop & ~busy) begin
            phase <= COMMAND;
            state <= IDLE;
            {n, drq, res_int, seek_int, seeking, ended, asked, sd_rd, sd_wr, loading} <= 0;
        end
    end

    reg [7:0] seek_pcn;

    initial begin
        {present, two_sides, tracks_80, from_1} = 0;
        per_track[0] = 4'd8;
        per_track[1] = 4'd8;
        cyl[0] = 7'd0;
        cyl[1] = 7'd0;
        twice = 2'b00;
        {old_tc, stop, swapped, cmd_unit, next_id} = 0;
        {us_div, us, turn_us, place, passes, index} = 0;
        {phase, state, n, drq, res_int, seek_int, seeking, ended, asked, sd_rd, sd_wr, loading, step_rate} = 0;
    end

endmodule
