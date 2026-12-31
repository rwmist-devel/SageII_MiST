// Memory of the screen, with a clock for the terminal and another one for the picture. Two clocks from the address to the data
module sage_screen(
    input clk_a,
    input we,
    input [10:0] a,
    input [11:0] d,
    output reg [11:0] q,
    input clk_b,
    input [10:0] b,
    output reg [11:0] q_b
);
    (* ramstyle = "M9K, no_rw_check" *) reg [11:0] mem[2048];
    reg [11:0] r, r_b;
    always @(posedge clk_a) begin
        if (we)
            mem[a] <= d;
        r <= mem[a];
        q <= r;
    end
    always @(posedge clk_b) begin
        r_b <= mem[b];
        q_b <= r_b;
    end
    integer i;
    initial begin
        for (i = 0; i < 2048; i = i + 1)
            mem[i] = 12'h020;
    end
endmodule
