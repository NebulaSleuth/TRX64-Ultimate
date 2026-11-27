// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): trx_sampler left out to make room. The ports of trx_sampler.v, every output idle.
module trx_sampler (
    input  wire        clk,                 // C64 clock (sys_clk): the slot side
    input  wire        clk2x,               // 2 x clk, same MMCM
    input  wire        rst,                 // clk
    input  wire  [1:0] vmode,               // System Mode (clk, quasi static)
    input  wire        c64_en,              // C64_SAMPLER_ENABLE (any clock, quasi static)

    // the C64 bus (clk), as the UCI sees it (c64_core.v)
    input  wire [15:0] bus_addr,
    input  wire        io_ev,               // one pulse per executed C64 cycle
    input  wire [15:0] io_ev_addr,
    input  wire  [7:0] io_ev_data,
    input  wire        io_ev_we,
    input  wire        io_ev_io,            // a real access to $DE00-$DFFF with I/O mapped
    output reg         oe = 1'b0,
    output reg   [7:0] dout = 8'd0,
    output reg         irq = 1'b0,
    // U13: the monitor's look: what a read of la would return now ({oe, dout} one clock late on the bus, at once here)
    input  wire [15:0] la,
    output wire        l_oe,
    output wire  [7:0] l_dout,

    // the app (trx_io.v page 8): toggle handshake, address and data held until the answer toggles back
    input  wire        a_tgl,
    input  wire        a_we,
    input  wire  [7:0] a_addr,
    input  wire  [7:0] a_wdata,
    output reg         a_rs_tgl = 1'b0,
    output reg   [7:0] a_rdata = 8'd0,

    // DDR2 read (top.v, REU's port): addr = byte address, data = the 32 bit word at addr & ~3
    output reg         f_req_tgl = 1'b0,
    output reg  [26:0] f_addr = 27'd0,
    input  wire        f_done_tgl,
    input  wire [31:0] f_data,

    // mixer inputs (clk2x), signed 23 bit, held for a frame
    output reg  signed [22:0] smp_l = 23'sd0,       // 8 voices x 2^19 at most; the mixer saturates
    output reg  signed [22:0] smp_r = 23'sd0
);
    assign l_oe = 1'b0;
    assign l_dout = 1'b0;
    // the app's register access is a toggle handshake: answer it (reads 0)
    always @(posedge clk) a_rs_tgl <= a_tgl;
endmodule
