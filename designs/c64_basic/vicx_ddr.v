// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X's memory in the DDR2, the ui_clk half (the C64-clock half is cores/vicx/vicx_mem.v, which says why there are two slots):
// two request slots, each a toggle and one back, served STRICTLY IN TURN (slot 0, 1, 0, ...: the other side fills them in turn, so
// the order of the requests is the order of the commands, and the DDR2's read data comes back in command order). A request becomes
// one command on mig_arb's engine client (e_*; the Timewarp engine that owned it is not in a VIC-X build, TRX_CUT engine); the next
// slot's command goes out as soon as the arbiter has taken this one, without waiting for read data: two reads are in flight.
// A read gives the slot the 8 bytes of its half of the unit; a write is one 16-bit word of the unit with byte enables (the other
// bytes masked) and is done once the arbiter took it.
// m_unit is the DDR2's 16-byte unit (vicx_mem.v places VRAM at byte 0x7000000, inside the range the engine's frame ring had,
// 0x5C00000-0x7FFFFFF, above the application's 64 MB; and XRAM on the REU's memory). Byte n of a unit is bits 8n+7..8n.
module vicx_ddr (
    input  wire         ui_clk,
    input  wire         ui_rst,
    input  wire [1:0]   m_req_tgl,
    input  wire         m_we,
    input  wire [22:0]  m_unit0, m_unit1,
    input  wire [1:0]   m_half,
    input  wire [2:0]   m_widx,
    input  wire [15:0]  m_wdata,
    input  wire [1:0]   m_be,
    output reg  [1:0]   m_done_tgl = 2'b00,
    output reg  [63:0]  m_rdata0, m_rdata1,

    output reg  [26:0]  e_addr,
    output reg  [2:0]   e_cmd,
    output reg          e_en = 1'b0,
    input  wire         e_rdy,
    output reg  [127:0] e_wdf_data,
    output reg  [15:0]  e_wdf_mask,
    output reg          e_wdf_wren = 1'b0,
    input  wire [127:0] e_rd_data,
    input  wire         e_rd_data_valid
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] req_a = 2'b00, req_b = 2'b00;
    reg [1:0] seen = 2'b00;             // per slot: the request level this side has taken
    reg       turn = 1'b0;              // the slot whose request goes next
    reg       cmd_slot = 1'b0;          // the slot of the command on offer
    // the reads on their way, oldest first: slot and half
    reg [1:0] rq_n = 2'd0;
    reg       rq_s0, rq_h0, rq_s1, rq_h1;
    wire      pend = req_b[turn] != seen[turn];
    wire      rd_back = e_rd_data_valid && rq_n != 2'd0;
    wire      issue = pend && !e_en && m_done_tgl[turn] == seen[turn];
    // the other slot waits and this one does not: the two sides are out of step (they start in step and stay so; this is
    // for a reset of one side only), follow the other side
    wire      resync = !pend && req_b[~turn] != seen[~turn] && !e_en && rq_n == 2'd0;
    wire      issue_rd = issue && !m_we;
    always @(posedge ui_clk) begin
        req_a <= m_req_tgl;
        req_b <= req_a;
        if (e_en && e_rdy) begin
            e_en <= 1'b0; e_wdf_wren <= 1'b0;
            if (e_cmd == 3'b000) m_done_tgl[cmd_slot] <= seen[cmd_slot];    // a write is done once the arbiter took it
        end
        // read data comes back in command order
        if (rd_back) begin
            if (rq_s0) m_rdata1 <= rq_h0 ? e_rd_data[127:64] : e_rd_data[63:0];
            else       m_rdata0 <= rq_h0 ? e_rd_data[127:64] : e_rd_data[63:0];
            m_done_tgl[rq_s0] <= seen[rq_s0];
            rq_s0 <= rq_s1; rq_h0 <= rq_h1;
        end
        if (issue) begin
            seen[turn] <= req_b[turn];
            cmd_slot   <= turn;
            turn       <= ~turn;
            e_addr     <= {turn ? m_unit1 : m_unit0, 3'b000};
            e_cmd      <= m_we ? 3'b000 : 3'b001;
            e_wdf_data <= {8{m_wdata}};
            e_wdf_mask <= ~({14'd0, m_be} << {m_widx, 1'b0});
            e_wdf_wren <= m_we;
            e_en       <= 1'b1;
            if (!m_we) begin
                // into the queue's free place (after a read that comes back in this clock, the place it leaves)
                if (rq_n - (rd_back ? 2'd1 : 2'd0) == 2'd0) begin rq_s0 <= turn; rq_h0 <= m_half[turn]; end
                else begin rq_s1 <= turn; rq_h1 <= m_half[turn]; end
            end
        end
        if (resync) turn <= ~turn;
        rq_n <= rq_n + (issue_rd ? 2'd1 : 2'd0) - (rd_back ? 2'd1 : 2'd0);
        if (ui_rst) begin
            e_en <= 1'b0; e_wdf_wren <= 1'b0; rq_n <= 2'd0; turn <= 1'b0;
            seen <= req_b; m_done_tgl <= req_b;         // open requests are answered (with whatever the data registers hold)
        end
    end
endmodule
