// testbench.sv  (STARTING)
// Behavioural MCP3008 model + a single read. No checking: just prints the value.
`timescale 1ns/1ps

module mcp3008_model #(
  parameter real TDO_NS = 125.0     // data-out valid after SCLK falling edge (5 V)
)(
  input  logic cs_n, sclk, mosi,
  output logic miso
);
  logic [9:0] chan_val [0:7];
  logic [4:0] cmd_bits;
  logic [9:0] cur;
  int         rise_cnt, c;

  initial miso = 1'bz;

  always @(negedge cs_n) begin rise_cnt = 0; cmd_bits = '0; end
  always @(posedge cs_n) miso <= #(TDO_NS) 1'bz;

  always @(posedge sclk) if (!cs_n) begin
    rise_cnt = rise_cnt + 1;
    if (rise_cnt <= 5) cmd_bits = {cmd_bits[3:0], mosi};
    if (rise_cnt == 5) cur = chan_val[cmd_bits[2:0]];
  end

  always @(negedge sclk) if (!cs_n) begin
    c = rise_cnt + 1;                                  // clock this bit is for
    if (c == 7)                miso <= #(TDO_NS) 1'b0; // null bit
    else if (c >= 8 && c <= 17) miso <= #(TDO_NS) cur[17 - c];
    else                       miso <= #(TDO_NS) 1'bz;
  end
endmodule

module tb;
  logic clk = 0, rst = 1, start = 0;
  logic sgl = 1;
  logic [2:0] ch = 3'd0;
  logic busy, done, cs_n, sclk, mosi, miso;
  logic [9:0] data;

  always #5 clk = ~clk;   // 100 MHz

  spi_mcp3008   dut (.*);
  mcp3008_model adc (.cs_n(cs_n), .sclk(sclk), .mosi(mosi), .miso(miso));

  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, tb);
    adc.chan_val[0] = 10'd600;

    repeat (5) @(posedge clk);
    rst = 0;
    @(posedge clk) start <= 1;
    @(posedge clk) start <= 0;
    wait (done);
    $display("CH0 read = %0d (bits %b), expected 600", data, data);
    #1000 $finish;
  end
endmodule