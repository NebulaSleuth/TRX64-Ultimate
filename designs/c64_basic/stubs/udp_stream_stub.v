// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): udp_stream left out to make room. The ports of udp_stream.v, every output idle.
module udp_stream #(
    parameter [9:0] X_S = 10'd104,
    parameter [8:0] Y_S = 9'd15,
    parameter [8:0] LINES = 9'd272,
    parameter [8:0] Y_S_60 = 9'd31,
    parameter [8:0] LINES_60 = 9'd240
) (
    input  wire        vclk,
    input  wire [3:0]  pix,
    input  wire [9:0]  px,
    input  wire [8:0]  py,
    input  wire        v60,             // 65 x 263 VIC (any clock, quasi-static)

    // template RAM, written by the RISC-V (its clock)
    input  wire        cpu_clk,
    input  wire        tpl_we,
    input  wire [5:0]  tpl_addr,
    input  wire [7:0]  tpl_wdata,

    input  wire        eth_clk,
    input  wire        eth_rst,
    input  wire        enable,          // U64_ETHSTREAM_ENA bit 0 (any clock)
    output reg         tx_req,          // a frame is waiting (eth_clk)
    input  wire        tx_grant,        // the transmitter is ours until the eof byte went
    output reg  [7:0]  tx_data,
    output reg         tx_valid,
    output reg         tx_eof,
    input  wire        tx_ready,
    output reg  [15:0] frames_sent      // eth_clk, for the debug port
);
    always @(*) begin
        tx_req = 1'b0;
        tx_data = 1'b0;
        tx_valid = 1'b0;
        tx_eof = 1'b0;
        frames_sent = 1'b0;
    end
endmodule
