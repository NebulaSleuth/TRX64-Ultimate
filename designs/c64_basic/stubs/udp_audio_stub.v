// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): udp_audio left out to make room. The ports of udp_audio.v, every output idle.
module udp_audio (
    input  wire        snd_clk,
    input  wire        snd_en,          // one frame (snd_clk)
    input  wire signed [23:0] in_l, in_r,

    input  wire        cpu_clk,
    input  wire        tpl_we,
    input  wire [5:0]  tpl_addr,
    input  wire [7:0]  tpl_wdata,

    input  wire        eth_clk,
    input  wire        eth_rst,
    input  wire        enable,          // U64_ETHSTREAM_ENA bit 1 (any clock)
    output reg         tx_req,
    input  wire        tx_grant,
    output reg  [7:0]  tx_data,
    output reg         tx_valid,
    output reg         tx_eof,
    input  wire        tx_ready,
    output reg  [15:0] pkts_sent
);
    always @(*) begin
        tx_req = 1'b0;
        tx_data = 1'b0;
        tx_valid = 1'b0;
        tx_eof = 1'b0;
        pkts_sent = 1'b0;
    end
endmodule
