// Two 8251 face to face
module uart(input clk, input reset, input tick, input [1:0] wr, input [1:0] rd, input a, input [7:0] din, output [7:0] q0, output [7:0] q1, output line);
    wire l0, l1; assign line = l0;
    sage_8251 u0(.clk(clk), .reset(reset), .tick(tick), .rd(rd[0]), .wr(wr[0]), .a(a), .din(din), .dout(q0), .rxd(l1), .txd(l0), .cts_n(1'b0), .dsr_n(1'b0), .put(1'b0), .put_data(8'd0));
    sage_8251 u1(.clk(clk), .reset(reset), .tick(tick), .rd(rd[1]), .wr(wr[1]), .a(a), .din(din), .dout(q1), .rxd(l0), .txd(l1), .cts_n(1'b0), .dsr_n(1'b0), .put(1'b0), .put_data(8'd0));
endmodule
