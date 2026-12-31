// The complete top of the Poseidon, with the PLL and the pins of Quartus replaced, to see what gets to the monitor
module pll(input inclk0, output c0, output c1, output c2, output locked);
    // 84 MHz and 25.2 MHz: three each ten
    reg [3:0] n = 0;
    reg slow = 0;
    reg [5:0] start = 0;
    always @(posedge inclk0) begin
        n <= n == 9 ? 0 : n + 1;
        slow <= n == 0 | n == 1 | n == 4 | n == 7;
        if (~&start) start <= start + 1;
    end
    assign {c0, c1, c2, locked} = {inclk0, ~inclk0, slow, &start};
endmodule

module altddio_out #(parameter extend_oe_disable = "", invert_output = "", lpm_hint = "", lpm_type = "", oe_reg = "", power_up_high = "",
    intended_device_family = "", width = 1) (input [width-1:0] datain_h, datain_l, input outclock, output [width-1:0] dataout,
    input aclr, aset, oe, outclocken, sclr, sset);
    reg [width-1:0] h, l;
    always @(posedge outclock) {h, l} <= {datain_h, datain_l};
    assign dataout = outclock ? h : l;
endmodule

module tb_top(input clk, input sck, input ss2, input ss3, input conf, input di, output hs, output vs, output [5:0] r, output [5:0] g, output [5:0] b,
    output pixel, output led, output resetting);
    wire [15:0] dq, cq;
    wire [12:0] sa;
    wire [1:0] ba;
    wire dqmh, dqml, ncs, nwe, nras, ncas;
    assign dq = top.sage2.sdram.dq_oe[0] ? 16'hzzzz : cq;
    sdram_chip #(.ROWS(13), .COLS(9)) chip(.clk(~clk), .ncs(ncs), .nras(nras), .ncas(ncas), .nwe(nwe), .ba(ba), .a(sa), .dqm({dqmh, dqml}),
        .d(top.sage2.sdram.dq_out), .q(cq));
    sage2_mist_top top(.CLOCK_50(clk), .LED(led), .VGA_R(r), .VGA_G(g), .VGA_B(b), .VGA_HS(hs), .VGA_VS(vs), .SPI_SCK(sck), .SPI_DO(), .SPI_DI(di),
        .SPI_SS2(ss2), .SPI_SS3(ss3), .CONF_DATA0(conf), .I2S_BCK(), .I2S_LRCK(), .I2S_DATA(), .UART_RX(1'b1), .UART_TX(), .SDRAM_A(sa), .SDRAM_DQ(dq),
        .SDRAM_DQML(dqml), .SDRAM_DQMH(dqmh), .SDRAM_nWE(nwe), .SDRAM_nCAS(ncas), .SDRAM_nRAS(nras), .SDRAM_nCS(ncs), .SDRAM_BA(ba), .SDRAM_CLK(), .SDRAM_CKE());
    assign pixel = top.clk_pixel;
    assign resetting = top.reset;
endmodule
