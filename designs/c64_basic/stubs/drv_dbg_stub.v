// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): drv_dbg left out to make room. The header of drv_dbg.v, every output idle. Made by tools/vicx_stub.py.
module drv_dbg (
    input  wire        clk,                 // C64 clock (sys_clk)
    input  wire        r_we,
    input  wire [10:0] r_addr,              // {page 3, word}
    input  wire [31:0] r_wdata,
    output reg  [31:0] r_rdata,             // combinational from r_addr
    output wire        stop_ev,             // clk pulse: the comparator held the drive
    output wire        done_ev,             // clk pulse: a drive step ended
    // the drive (dclk = cpu_clk)
    input  wire        dclk,
    input  wire        trace_valid,
    input  wire [31:0] trace,
    input  wire        c64_halted,          // the machine pause, in dclk
    output wire        drive_halt
);
    assign stop_ev = 1'b0;
    assign done_ev = 1'b0;
    assign drive_halt = 1'b0;
    always @(*) begin
        r_rdata = 1'b0;
    end
endmodule
