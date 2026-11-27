// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X's DMA engine in the C64's RAM (the RAM itself, under ROM and I/O), through c64_mem's second port: one byte an access, as
// the other users of that port (the application's window, the text layer). The C64-clock half is cores/vicx/vicx_mem.v; a toggle
// per request and one back. A read is the 8 bytes of the block holding c_addr (byte n in bits 8n+7..8n), a write the 16-bit word
// holding c_addr with its byte enables. An access asked for in one clock (req, granted when no other user wants the port) is
// served on the falling edge of clk2x in the next, and its byte is on port_rdata at the edge after that.
// The CPU is held while a transfer touches C64 RAM (VIC-X's cpu_halt, c64_top.v), so nothing else writes what is read here.
module vicx_c64ram (
    input  wire         clk,                // sys_clk (c64_mem's dbg_clk)
    input  wire         c_req_tgl,
    input  wire         c_we,
    input  wire [15:0]  c_addr,
    input  wire [15:0]  c_wdata,
    input  wire [1:0]   c_be,
    output reg          c_done_tgl = 1'b0,
    output reg  [63:0]  c_rdata,

    output wire         req,                // this clock: the port is wanted
    input  wire         gnt,                // ... and given
    output wire [15:0]  addr,
    output wire         we,
    output wire [7:0]   wdata,
    input  wire [7:0]   port_rdata
);
    reg [1:0] req_s = 2'b00;
    reg       seen = 1'b0, busy = 1'b0;
    reg [3:0] n = 4'd0;                     // the byte asked for next (a read: 0-7, 8 = all asked; a write: 0-1, 2 = done)
    reg       cap = 1'b0;                   // a read byte was granted in the clock before
    reg [2:0] cap_i;
    reg       last = 1'b0;                  // ... and it was the block's last
    wire      wr_this = n[0] ? c_be[1] : c_be[0];
    assign req   = busy && (c_we ? (n < 4'd2 && wr_this) : n < 4'd8);
    assign addr  = c_we ? {c_addr[15:1], n[0]} : {c_addr[15:3], n[2:0]};
    assign we    = c_we;
    assign wdata = n[0] ? c_wdata[15:8] : c_wdata[7:0];
    always @(posedge clk) begin
        req_s <= {req_s[0], c_req_tgl};
        cap   <= 1'b0;
        last  <= 1'b0;
        // the byte of the access granted two edges ago
        if (cap) c_rdata[{cap_i, 3'b000} +: 8] <= port_rdata;
        if (last) begin busy <= 1'b0; c_done_tgl <= seen; end
        if (!busy && req_s[1] != seen && c_done_tgl == seen) begin
            seen <= req_s[1]; busy <= 1'b1; n <= 4'd0;
        end else if (busy && !last) begin
            if (c_we) begin
                if (n >= 4'd2) begin busy <= 1'b0; c_done_tgl <= seen; end
                else if (!wr_this || gnt) n <= n + 4'd1;
            end else if (gnt) begin
                cap <= 1'b1; cap_i <= n[2:0]; n <= n + 4'd1;
            end else if (n == 4'd8 && cap) begin
                last <= 1'b1;               // the last byte is taken at this edge: done at the next
            end
        end
    end
endmodule
