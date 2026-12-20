// // testbench.sv  (FIXED / SELF-CHECKING)
// MCP3008 model with datasheet timing checks + all 8 channels read back-to-back.
`timescale 1ns/1ps

module mcp3008_model #(
  parameter real TDO_NS       = 125.0,  // data-out valid after SCLK falling edge (5 V)
  parameter real MIN_SCLK_NS  = 277.8,  // 1 / 3.6 MHz
  parameter real MIN_CSH_NS   = 270.0,  // min CS high time between conversions
  parameter real MIN_SU_NS    = 50.0    // DIN setup before SCLK rising
)(
  input  logic cs_n, sclk, mosi,
  output logic miso
);
  logic [9:0] chan_val [0:7];
  logic [4:0] cmd_bits;
  logic [9:0] cur;
  int         rise_cnt, c, errors = 0;
  realtime    t_rise = -1, t_cs_rise = -1, t_mosi = 0;

  initial miso = 1'bz;

  always @(mosi) t_mosi = $realtime;

  always @(negedge cs_n) begin
    if (t_cs_rise >= 0 && ($realtime - t_cs_rise) < MIN_CSH_NS) begin
      $display("[%0t] ADC ERROR: CS high only %0.1f ns (min %0.1f)", $time, $realtime - t_cs_rise, MIN_CSH_NS);
      errors++;
    end
    rise_cnt = 0; cmd_bits = '0; t_rise = -1;
  end

  always @(posedge cs_n) begin
    if (rise_cnt > 0) t_cs_rise = $realtime;   // only after a real frame (ignore reset X->1)
    miso <= #(TDO_NS) 1'bz;
  end

  always @(posedge sclk) if (!cs_n) begin
    if (t_rise >= 0 && ($realtime - t_rise) < MIN_SCLK_NS) begin
      $display("[%0t] ADC ERROR: SCLK period %0.1f ns (min %0.1f = 3.6 MHz)", $time, $realtime - t_rise, MIN_SCLK_NS);
      errors++;
    end
    if (rise_cnt < 5 && ($realtime - t_mosi) < MIN_SU_NS) begin
      $display("[%0t] ADC ERROR: DIN setup %0.1f ns (min %0.1f)", $time, $realtime - t_mosi, MIN_SU_NS);
      errors++;
    end
    t_rise   = $realtime;
    rise_cnt = rise_cnt + 1;
    if (rise_cnt <= 5) cmd_bits = {cmd_bits[3:0], mosi};
    if (rise_cnt == 1 && mosi !== 1'b1) begin
      $display("[%0t] ADC ERROR: missing start bit", $time); errors++;
    end
    if (rise_cnt == 5) cur = chan_val[cmd_bits[2:0]];
  end

  always @(negedge sclk) if (!cs_n) begin
    c = rise_cnt + 1;
    if (c == 7)                 miso <= #(TDO_NS) 1'b0;          // null bit
    else if (c >= 8 && c <= 17) miso <= #(TDO_NS) cur[17 - c];   // B9..B0
    else                        miso <= #(TDO_NS) 1'bz;
  end
endmodule

module tb;
  logic clk = 0, rst = 1, start = 0;
  logic sgl = 1;
  logic [2:0] ch = 3'd0;
  logic busy, done, cs_n, sclk, mosi, miso;
  logic [9:0] data;
  int errors = 0;

  // Corner-case test values: all zeros, all ones, mid-scale, alternating bits, LSB/MSB only
  logic [9:0] vals [0:7];
  initial begin
    vals[0] = 10'd0;   vals[1] = 10'd1023; vals[2] = 10'd512; vals[3] = 10'd511;
    vals[4] = 10'h2AA; vals[5] = 10'h155;  vals[6] = 10'd1;   vals[7] = 10'h3FE;
  end

  always #5 clk = ~clk;   // 100 MHz

  spi_mcp3008   dut (.*);
  mcp3008_model adc (.cs_n(cs_n), .sclk(sclk), .mosi(mosi), .miso(miso));

  // Watchdog: 8 frames at ~3 MHz take ~50 us
  initial begin
    #200_000;
    $display("TIMEOUT: done never arrived");
    $finish;
  end

  initial begin
    $dumpfile("dump.vcd");
    $dumpvars(0, tb);
    #0;
    for (int i = 0; i < 8; i++) adc.chan_val[i] = vals[i];

    repeat (5) @(posedge clk);
    rst = 0;

    for (int i = 0; i < 8; i++) begin
      @(posedge clk);
      ch    <= i[2:0];
      start <= 1;
      @(posedge clk) start <= 0;
      @(posedge done);                // next start issued immediately = back-to-back
      if (data === vals[i])
        $display("PASS ch%0d: read %4d (0x%03h)", i, data, data);
      else begin
        $display("FAIL ch%0d: read %4d (0x%03h), expected %4d (0x%03h)", i, data, data, vals[i], vals[i]);
        errors++;
      end
    end

    errors += adc.errors;
    if (errors == 0) $display("ALL TESTS PASSED");
    else             $display("TEST FAILED: %0d error(s)", errors);
    $finish;
  end 
endmodule