// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X build (TRX_CUT): trx_dbg left out to make room. The header of trx_dbg.v, every output idle. Made by tools/vicx_stub.py.
module trx_dbg (
    input  wire        clk,
    input  wire        rst,
    // the gate and the bus (c64_core.v): edge = this clk's gclk edge is a
    // phi2 falling edge the gate lets through
    input  wire        ce,
    input  wire        phi2n,
    input  wire        halted,
    input  wire        held,
    input  wire [15:0] addr,
    input  wire  [7:0] data,
    input  wire        we,
    input  wire        sync,
    input  wire        intg,
    input  wire        rdy,
    input  wire        cpu_bus,             // the CPU is the bus master (not REU, not DMA)
    input  wire [39:0] regs,                // {P, S, Y, X, A}
    input  wire [15:0] pos,                 // {raster line 9, cycle in the line 7}
    input  wire        fw_stop,             // the app's C64_STOP
    output wire        armed,               // a stop source that needs the exact machine is armed (T29)
    input  wire        drv_stop,            // pulse: the drive comparator stopped the drive
    input  wire        drv_done,            // pulse: a drive step ended
    // to the gate
    output reg         hold = 1'b0,         // the debugger holds the machine
    output wire        stop,                // a debugger stop is in force (hold, gate shut, no step)
    output reg         rel = 1'b0,          // RUN or a step is requested, taken in the next clock
    output wire        brk,                 // close the gate on this edge
    output wire        keep,                // a step keeps the gate open on this edge
    output wire        go,                  // open the gate for a step
    output reg         own = 1'b0,
    output reg         ev = 1'b0,           // a stop (record or not)
    output reg  [15:0] ipc = 16'd0,
    output reg   [7:0] op = 8'd0,           // the opcode at IPC
    output reg         at_ib = 1'b0,
    // the trace former's feed (trx_engine.v, T21 §4.11.1): an IB one clock later
    // (ipc and op are then the fetch's), and the bus data of the two CPU cycles
    // after the fetch (they hold the last instruction's until the next one's)
    output reg         tr_ib = 1'b0,
    output reg   [7:0] tr_b1 = 8'd0,
    output reg   [7:0] tr_b2 = 8'd0,
    // log action: a record for the engine's stream 1 (this clk)
    output wire        log_put,
    output wire [63:0] log_rec,
    // registers
    input  wire        r_we,
    input  wire        r_re,
    input  wire [10:0] r_addr,              // {page 3, word}
    input  wire [31:0] r_wdata,
    output reg  [31:0] r_rdata
);
    assign armed = 1'b0;
    assign stop = 1'b0;
    assign brk = 1'b0;
    assign keep = 1'b0;
    assign go = 1'b0;
    assign log_put = 1'b0;
    assign log_rec = 1'b0;
    always @(*) begin
        hold = 1'b0;
        rel = 1'b0;
        own = 1'b0;
        ev = 1'b0;
        ipc = 1'b0;
        op = 1'b0;
        at_ib = 1'b0;
        tr_ib = 1'b0;
        tr_b1 = 1'b0;
        tr_b2 = 1'b0;
        r_rdata = 1'b0;
    end
endmodule
