// // design.sv  (FIXED)
// SPI master for an MCP3008-style 10-bit ADC, SPI mode 0,0, 100 MHz system clock.
//
// Frame (counted in SCLK rising edges after CS falls):
//   clk 1      : start bit (MOSI = 1)
//   clk 2      : SGL/DIFF
//   clk 3..5   : D2, D1, D0 (channel)
//   clk 6      : sample period (MISO high-Z)
//   clk 7      : NULL bit (MISO = 0)        <-- must be skipped
//   clk 8..17  : B9..B0, MSB first
// Master launches MOSI on falling edges and samples MISO on rising edges (mode 0,0).
`timescale 1ns/1ps
module spi_mcp3008 #(
  parameter int SCLK_DIV    = 32, // sys clocks per SCLK period: 100 MHz / 32 = 3.125 MHz (< 3.6 MHz)
  parameter int CS_HIGH_CYC = 30  // CS high between frames: 30 x 10 ns = 300 ns (> 270 ns tCSH)
)(
  input  logic       clk,
  input  logic       rst,
  input  logic       start,
  input  logic       sgl,     // 1 = single-ended
  input  logic [2:0] ch,
  output logic       busy,
  output logic       done,    // 1-cycle pulse when data is valid
  output logic [9:0] data,
  output logic       cs_n,
  output logic       sclk,
  output logic       mosi,
  input  logic       miso
);
  localparam int HALF           = SCLK_DIV / 2;
  localparam int FIRST_DATA_CLK = 8;   // clock 7 is the null bit
  localparam int LAST_CLK       = 17;  // B0

  typedef enum logic [1:0] {IDLE, XFER, CS_HOLD} state_t;
  state_t      state;
  int unsigned cnt;
  logic [4:0]  cmd;       // {start, sgl, d2, d1, d0}
  logic [4:0]  clk_idx;   // SCLK rising edges completed

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= IDLE; cs_n <= 1'b1; sclk <= 1'b0; mosi <= 1'b0;
      busy <= 1'b0; done <= 1'b0; data <= '0; cnt <= 0; clk_idx <= '0; cmd <= '0;
    end else begin
      done <= 1'b0;
      case (state)
        IDLE: if (start) begin
          cmd     <= {1'b1, sgl, ch};
          cs_n    <= 1'b0;
          mosi    <= 1'b1;          // start bit, set up half a period before clk 1
          sclk    <= 1'b0;
          busy    <= 1'b1;
          cnt     <= 0;
          clk_idx <= '0;
          state   <= XFER;
        end

        XFER: begin
          if (cnt == HALF - 1) begin
            cnt <= 0;
            if (!sclk) begin                       // rising edge: sample MISO
              sclk    <= 1'b1;
              clk_idx <= clk_idx + 1'b1;
              if (clk_idx + 1 >= FIRST_DATA_CLK)
                data <= {data[8:0], miso};
            end else begin                         // falling edge: launch MOSI
              sclk <= 1'b0;
              if (clk_idx == LAST_CLK) begin
                cs_n  <= 1'b1;
                mosi  <= 1'b0;
                state <= CS_HOLD;
              end else if (clk_idx < 5) begin
                mosi <= cmd[4 - clk_idx];
              end else begin
                mosi <= 1'b0;
              end
            end
          end else begin
            cnt <= cnt + 1;
          end
        end

        CS_HOLD: begin                             // keep CS high >= tCSH before next frame
          if (cnt == CS_HIGH_CYC - 1) begin
            cnt   <= 0;
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= IDLE;
          end else begin
            cnt <= cnt + 1;
          end
        end

        default: state <= IDLE;
      endcase
    end
  end
endmodule 