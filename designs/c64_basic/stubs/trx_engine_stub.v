// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): trx_engine left out to make room. The ports of trx_engine.v, every output idle.
module trx_engine (
    input  wire         clk,                // C64 clock (sys_clk)
    // page 2 (trx_sys.v): a word access, pulses
    input  wire         r_we,
    input  wire         r_re,
    input  wire   [9:0] r_addr,             // word in the page
    input  wire  [31:0] r_wdata,
    output reg   [31:0] r_rdata,            // combinational from r_addr
    // c64_core
    output wire         log_on,
    output wire         seq_busy,           // c64_core's cap_block
    input  wire         mk,
    input  wire         mk_snap,
    input  wire         mk_cap,
    input  wire         mk_skip,
    input  wire         mk_intg,
    input  wire         reu_busy,
    input  wire   [9:0] mk_x,
    input  wire   [8:0] mk_line,
    input  wire         phi2_tick,
    // the debug block's log action (trx_dbg.v): a stream 1 record, one clock
    input  wire         dbg_put,
    input  wire  [63:0] dbg_rec,
    input  wire  [15:0] cap_gen,
    // the trace former's feed (trx_dbg.v, c64_core.v): tr_ib one clock after an IB,
    // pc and opcode of that fetch, the bus data of the two cycles after it, and the
    // registers with the previous write-back done (state bus chip 1 w4/w5)
    input  wire         tr_ib,
    input  wire  [15:0] tr_pc,
    input  wire   [7:0] tr_op,
    input  wire   [7:0] tr_b1,
    input  wire   [7:0] tr_b2,
    input  wire  [39:0] tr_regs,
    // state bus master (after trx_sys's SB_DATA reads)
    output reg          sb_req = 1'b0,
    output reg   [11:0] sb_addr = 12'd0,
    input  wire         sb_gnt,
    input  wire  [31:0] sb_rdata,
    // write-log taps: *_we in the clock whose edge writes, *_old valid from the
    // next clock (read-first block RAM); b = C64 RAM second port (outside),
    // d = colour RAM second port (outside: the app's colour RAM aperture)
    input  wire         wa_we,
    input  wire  [15:0] wa_addr,
    input  wire   [7:0] wa_new,
    input  wire   [7:0] wa_old,
    input  wire         wb_we,
    input  wire  [15:0] wb_addr,
    input  wire   [7:0] wb_new,
    input  wire   [7:0] wb_old,
    input  wire         wc_we,
    input  wire   [9:0] wc_addr,
    input  wire   [3:0] wc_new,
    input  wire   [3:0] wc_old,
    input  wire         wd_we,
    input  wire   [9:0] wd_addr,
    input  wire   [3:0] wd_new,
    input  wire   [3:0] wd_old,
    input  wire         wk_we,
    input  wire  [14:0] wk_addr,
    input  wire   [7:0] wk_new,
    output wire         cart_rbw,           // cart_fill: read the old byte first
    // APPLY: a byte for the RAM's second port, taken in the clock ap_gnt is high
    output wire         ap_req,
    output wire  [15:0] ap_addr,
    output wire   [7:0] ap_wdata,
    input  wire         ap_gnt,
    // events for trx_io's interrupt causes (toggles)
    output wire         eng_tgl,            // a mover or APPLY job is done
    output reg          gap_tgl = 1'b0,     // records were lost

    // ui_clk half: mig_arb's engine client; reads answer on rd_data
    input  wire         ui_clk,
    input  wire         ui_rst,
    output reg   [26:0] e_addr,
    output reg    [2:0] e_cmd,
    output reg          e_en = 1'b0,
    input  wire         e_rdy,
    output reg  [127:0] e_wdf_data,
    output reg   [15:0] e_wdf_mask,
    output reg          e_wdf_wren = 1'b0,
    input  wire [127:0] e_rd_data,
    input  wire         e_rd_data_valid,
    // cart_fill's old bytes of cartridge RAM writes, in write order
    input  wire         ob_v,
    input  wire  [14:0] ob_addr,
    input  wire   [7:0] ob_old
);
    assign log_on = 1'b0;
    assign seq_busy = 1'b0;
    assign cart_rbw = 1'b0;
    assign ap_req = 1'b0;
    assign ap_addr = 1'b0;
    assign ap_wdata = 1'b0;
    assign eng_tgl = 1'b0;
endmodule
