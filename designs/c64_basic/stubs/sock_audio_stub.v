// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): sock_audio left out to make room. The header of sock_audio.v, every output idle. Made by tools/vicx_stub.py.
module sock_audio #(
    parameter RX_PH = 3,
    parameter SOCK_SWAP = 0
) (
    input  wire               mclk,
    input  wire         [7:0] cnt,          // i2s_out's frame counter
    input  wire               sdo,          // AUDIO_SDO (codec ADC data)
    input  wire        [31:0] gains,        // {S2 L, S2 R, S1 L, S1 R} (async, static)
    input  wire         [1:0] en,           // the sockets' enables (async, static)
    output reg  signed [23:0] out_l = 24'sd0,
    output reg  signed [23:0] out_r = 24'sd0
);
    always @(*) begin
        out_l = 1'b0;
        out_r = 1'b0;
    end
endmodule
