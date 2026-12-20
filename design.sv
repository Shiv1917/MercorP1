// design.sv  (STARTING / BUGGY)
// SPI master for an MCP3008-style 10-bit ADC, SPI mode 0,0, 100 MHz system clock.
// Compiles cleanly, but readings are wrong.
`timescale 1ns/1ps
module spi_mcp3008 #(
  parameter int SCLK_DIV = 20     // sys clocks per SCLK period: 100 MHz / 20 = 5 MHz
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
  // 5 command bits + 1 sample clock, then 10 data bits
  localparam int FIRST_DATA_CLK = 7;
  localparam int LAST_CLK       = 16;

  typedef enum logic [0:0] {IDLE, XFER} state_t;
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
          mosi    <= 1'b1;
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
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= IDLE;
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

        default: state <= IDLE;
      endcase
    end
  end
endmodule