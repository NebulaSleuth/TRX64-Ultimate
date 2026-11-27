// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): c64_flash_amd left out to make room. The header of c64_flash_amd.v, every output idle. Made by tools/vicx_stub.py.
module c64_flash_amd (
  input wire clk,
  input wire reset,  // C64 reset: aborts command sequences, keeps a pending operation
  input wire enable,

  // chip model configuration (firmware)
  input wire [15:0] cfg_magic1,  // first unlock address  (e.g. 16'h0555)
  input wire [15:0] cfg_magic2,  // second unlock address (e.g. 16'h02aa)
  input wire [15:0] cfg_mask,    // address bits compared against magic1/magic2
  input wire  [7:0] cfg_id_mfr,
  input wire  [7:0] cfg_id_dev,
  input wire  [7:0] cfg_id_ofs,  // autoselect address of the device ID

  // bus access, one strobe per CPU cycle
  input wire        strobe,
  input wire        cs,
  input wire        chip,  // which chip this access selects (0 = ROML, 1 = ROMH)
  input wire        we,
  input wire [22:0] addr,  // chip-relative address, up to 8 MiB
  input wire  [7:0] din,

  output wire       override,  // dout replaces the array data
  output reg  [7:0] dout,

  // firmware handshake
  output reg  [1:0] evt_cmd,  // 0 = none, 1 = program, 2 = sector erase, 3 = chip erase
  output reg        evt_chip,
  output reg [22:0] evt_addr,
  output reg  [7:0] evt_data,
  output reg        evt_pulse,
  input  wire       ack
);
    assign override = 1'b0;
    always @(*) begin
        dout = 1'b0;
        evt_cmd = 1'b0;
        evt_chip = 1'b0;
        evt_addr = 1'b0;
        evt_data = 1'b0;
        evt_pulse = 1'b0;
    end
endmodule
