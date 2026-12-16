// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build, TRX_CUT avout: av_out.v (U23, the analogue picture on the A/V port) left out. The same ports; the DAC's words are 0,
// the sync is released (high), the SCART switch is off, and the raster given to pix_layer stands, so its copy of the layer for the
// A/V port is idle (pix_layer's tv_fg / tv_on / tv_ga are not used here and synthesis removes what only feeds them).
// av_out shows the VIC's own picture (the colour index), without VIC-X's layers and sprites: the HDMI picture is the only one with them.
module av_out (
    input  wire        clk,
    input  wire [3:0]  pix,
    input  wire [9:0]  px,
    input  wire [8:0]  py,
    input  wire [1:0]  vmode,
    input  wire [7:0]  fmt,
    input  wire        blank,
    input  wire        pal_clk,
    input  wire        pal_we,
    input  wire [5:0]  pal_addr,
    input  wire [7:0]  pal_wdata,
    output wire [11:0] hc,
    output wire [8:0]  tl,
    output wire        v60_o,
    output wire        il_o,
    output wire        fo_o,
    input  wire [15:0] ly_fg,
    input  wire        ly_on,
    input  wire [8:0]  ly_ga,
    output wire [7:0]  r_o,
    output wire [7:0]  g_o,
    output wire [7:0]  b_o,
    output wire        syn_n,
    output wire        fb
);
    assign hc    = 12'd0;
    assign tl    = 9'd0;
    assign v60_o = 1'b0;
    assign il_o  = 1'b0;
    assign fo_o  = 1'b0;
    assign r_o   = 8'd0;
    assign g_o   = 8'd0;
    assign b_o   = 8'd0;
    assign syn_n = 1'b1;
    assign fb    = 1'b0;
endmodule
