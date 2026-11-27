// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): c64_eeprom_93c86 left out to make room. The header of c64_eeprom_93c86.v, every output idle. Made by tools/vicx_stub.py.
module c64_eeprom_93c86 (
  input wire clk,
  input wire reset,
  input wire enable,

  // microwire lines, as latched from the cartridge register
  input  wire sel,
  input  wire sclk,
  input  wire din,
  output reg  dout,

  // byte access to the array
  output reg         mem_req,
  output reg         mem_we,
  output reg  [10:0] mem_addr,
  output reg   [7:0] mem_wdata,
  input  wire        mem_ack,    // the access requested by mem_req is done
  input  wire  [7:0] mem_rdata,  // valid with mem_ack for a read

  output reg written              // pulse: the array was changed
);
    always @(*) begin
        dout = 1'b0;
        mem_req = 1'b0;
        mem_we = 1'b0;
        mem_addr = 1'b0;
        mem_wdata = 1'b0;
        written = 1'b0;
    end
endmodule
