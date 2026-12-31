module sd_tb(input clk, input reset, input rd, input wr, input [7:0] din, output [7:0] status, output [7:0] dout, output int_n, input [1:0] sel, input rdy, input tc,
  input fres, input fast, input [1:0] wprot, input ss, input sck, input mosi, output miso, output [1:0] rq_rd, output [1:0] rq_wr, output [31:0] lba, output ack, output [4:0] state);
 wire [7:0] bq, bd; wire [1:0] im; wire [63:0] sz; wire bw; wire [8:0] ba;
 assign state = f.state;
 `USER_IO #(.STRLEN(8), .SD_IMAGES(2)) u(.clk_sys(clk), .clk_sd(clk), .conf_str(64'd0), .SPI_CLK(sck), .SPI_SS_IO(ss), .SPI_MISO(miso), .SPI_MOSI(mosi),
  .sd_lba(lba), .sd_rd(rq_rd), .sd_wr(rq_wr), .sd_ack(ack), .sd_conf(1'b0), .sd_sdhc(1'b1), .sd_dout(bd), .sd_dout_strobe(bw), .sd_din(bq), .sd_buff_addr(ba), .img_mounted(im), .img_size(sz));
 sage_fdc #(.CLK_MHZ(4)) f(.clk(clk), .reset(reset), .rd(rd), .wr(wr), .sel(sel), .rdy(rdy), .tc_line(tc), .fres(fres), .din(din), .status(status), .dout(dout), .int_n(int_n),
  .fast(fast), .wprot(wprot), .img_mounted(im), .img_size(sz[31:0]), .sd_lba(lba), .sd_rd(rq_rd), .sd_wr(rq_wr), .sd_ack(ack), .sd_buff_addr(ba), .sd_buff_dout(bd),
  .sd_buff_din(bq), .sd_buff_wr(bw), .led());
endmodule
