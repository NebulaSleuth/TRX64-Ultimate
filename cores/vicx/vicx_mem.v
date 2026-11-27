// SPDX-License-Identifier: GPL-3.0-or-later
// VIC-X's memory port (vx_*, cores/vicx/vicx.vhd "External VRAM" and "DMA engine"), the C64-clock half. Three spaces by vx_addr
// (the block's VRAM_BASE / XRAM_BASE / C64_BASE generics at their defaults):
//   0x0000000-0x000FFFF  C64 RAM   -> c_*: designs/c64_basic/vicx_c64ram.v, the second port of c64_mem (a byte an access)
//   0x0100000-0x011FFFF  VRAM      -> m_*: designs/c64_basic/vicx_ddr.v, DDR2 byte 0x7000000 + offset
//   0x1000000-0x1FFFFFF  XRAM      -> m_*: DDR2 at the same byte address, which is where the REU's 16 MB are (top.v REU_BASE)
// TWO DDR2 READS IN FLIGHT. VIC-X keeps two line-fetch reads on their way when the memory lets it (a read is acknowledged at once,
// its data comes later; the data of two reads comes in the order they were asked). A round trip into the DDR2 and back is about
// eleven C64 clocks, and a line of two tile layers is some 94 blocks at scattered addresses in 2,016 clocks: with one read at a time
// the fetch fell behind the display now and then (8-pixel blocks drawn transparent on the right, the parallax demo). So there are
// two request slots towards the DDR2, used strictly in turn; the other side serves them strictly in turn too, which keeps the order.
// Each slot has its toggle, its unit and its half, and gets back its own 8 bytes.
// A write (a 16-bit word with byte enables) is acknowledged at once and the next request waits until the DDR2 side has taken it;
// VIC-X sends a write, a DMA read and a port fetch only with no read in flight, so a write never overtakes a read here.
// A C64 RAM access (the DMA engine's) is one at a time, a read acknowledged when its data is here.
// Nothing is kept here: every block read is a DDR2 read (the 16 bytes kept by the first version gave a line fetch its second block
// for nothing, but a block could not be answered out of turn while a read was in flight, and tiles are not in a row anyway).
// NO RESET. VIC-X's reset (the C64's) does not end what is on its way: it still counts its reads in flight and waits for their data
// ("a fetch in flight is thrown away when it lands; queued writes still go out", vicx.vhd), and a request it holds stays held. So
// nothing here may forget a request: a version that dropped the reads in flight on reset left VIC-X waiting for ever, with every
// later access to VRAM dead until the FPGA was loaded again (seen on the board after the first tile-layer test; the bench has it).
// rst is not used.
// Towards the other halves a toggle per request and one back; the request's fields stand while it is open, the read data stands
// from the toggle back until the slot is used again.
module vicx_mem #(
    parameter INFLIGHT = 2              // DDR2 reads in flight at most: 2, or 1 (every read waits for the one before)
) (
    input  wire         clk,
    input  wire         rst,
    input  wire         vx_req,
    input  wire         vx_we,
    input  wire [24:0]  vx_addr,
    input  wire [15:0]  vx_din,
    input  wire [1:0]   vx_be,
    output reg          vx_ack = 1'b0,
    output reg  [63:0]  vx_rdata,
    output reg          vx_rvalid = 1'b0,

    // DDR2 (ui_clk side): slots 0 and 1
    output reg  [1:0]   m_req_tgl = 2'b00,
    output reg          m_we,               // the request is a write (only with no read open: one field for both slots)
    output reg  [22:0]  m_unit0, m_unit1,   // 16-byte unit of the DDR2
    output reg  [1:0]   m_half,             // a read: which 8 bytes of the unit
    output reg  [2:0]   m_widx,             // a write's 16-bit word in the unit
    output reg  [15:0]  m_wdata,
    output reg  [1:0]   m_be,
    input  wire [1:0]   m_done_tgl,
    input  wire [63:0]  m_rdata0, m_rdata1,

    // C64 RAM (sys_clk side)
    output reg          c_req_tgl = 1'b0,
    output reg          c_we,
    output reg  [15:0]  c_addr,             // a read: the 8-byte block holding it; a write: the 16-bit word holding it
    output reg  [15:0]  c_wdata,
    output reg  [1:0]   c_be,
    input  wire         c_done_tgl,
    input  wire [63:0]  c_rdata
);
    localparam [2:0] S_IDLE = 3'd0, S_WRITE = 3'd1, S_CREAD = 3'd2, S_CWRITE = 3'd3;
    reg [2:0]   st = S_IDLE;
    reg         wr = 1'b0;                  // the slot the next DDR2 request takes
    reg         rd = 1'b0;                  // the slot of the oldest read in flight
    reg [1:0]   cnt = 2'd0;                 // reads in flight
    reg         wslot = 1'b0;               // the slot of the write in S_WRITE
    reg         rv = 1'b0, rv_slot = 1'b0, from_c64 = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] done_a = 2'b00, done_b = 2'b00;      // m_done_tgl, two stages
    (* ASYNC_REG = "TRUE" *) reg [1:0] cdone_s = 2'b00;
    wire        is_c64 = vx_addr[24:16] == 9'd0;
    wire [22:0] unit = vx_addr[24] ? {2'b00, vx_addr[24:4]} : {10'b1110000000, vx_addr[16:4]};
    wire        slot_free = done_b[wr] == m_req_tgl[wr];
    wire        both_free = done_b == m_req_tgl;
    wire        rd_done = cnt != 2'd0 && done_b[rd] == m_req_tgl[rd];
    reg         take_rd;                    // this clock a read goes into slot wr
    always @(*) take_rd = st == S_IDLE && vx_req && !vx_ack && !is_c64 && !vx_we && cnt < INFLIGHT[1:0] + 2'd0 && cnt != 2'd2 && slot_free;
    always @(posedge clk) begin
        done_a    <= m_done_tgl;
        done_b    <= done_a;
        cdone_s   <= {cdone_s[0], c_done_tgl};
        vx_ack    <= 1'b0;
        rv        <= 1'b0;
        vx_rvalid <= rv;
        if (rv) vx_rdata <= from_c64 ? c_rdata : rv_slot ? m_rdata1 : m_rdata0;

        // the oldest read's data is back
        if (rd_done) begin
            rv <= 1'b1; rv_slot <= rd; from_c64 <= 1'b0;
            rd <= ~rd;
        end
        cnt <= cnt + (take_rd ? 2'd1 : 2'd0) - (rd_done ? 2'd1 : 2'd0);

        case (st)
        S_IDLE:
            if (vx_req && !vx_ack) begin
                if (is_c64) begin
                    if (cnt == 2'd0) begin
                        c_we <= vx_we; c_addr <= vx_addr[15:0]; c_wdata <= vx_din; c_be <= vx_be;
                        c_req_tgl <= ~c_req_tgl;
                        if (vx_we) begin vx_ack <= 1'b1; st <= S_CWRITE; end
                        else st <= S_CREAD;
                    end
                end else if (vx_we) begin
                    if (cnt == 2'd0 && both_free) begin
                        m_we <= 1'b1; m_widx <= vx_addr[3:1]; m_wdata <= vx_din; m_be <= vx_be;
                        if (wr) m_unit1 <= unit; else m_unit0 <= unit;
                        m_req_tgl[wr] <= ~m_req_tgl[wr];
                        wslot <= wr; wr <= ~wr;
                        vx_ack <= 1'b1;
                        st <= S_WRITE;
                    end
                end else if (take_rd) begin
                    m_we <= 1'b0; m_half[wr] <= vx_addr[3];
                    if (wr) m_unit1 <= unit; else m_unit0 <= unit;
                    m_req_tgl[wr] <= ~m_req_tgl[wr];
                    if (cnt == 2'd0) rd <= wr;      // the first read in flight is the oldest
                    wr <= ~wr;
                    vx_ack <= 1'b1;
                end
            end
        S_WRITE:
            if (done_b[wslot] == m_req_tgl[wslot]) st <= S_IDLE;
        S_CREAD:
            if (cdone_s[1] == c_req_tgl) begin
                vx_ack <= 1'b1; rv <= 1'b1; from_c64 <= 1'b1;
                st <= S_IDLE;
            end
        S_CWRITE:
            if (cdone_s[1] == c_req_tgl) st <= S_IDLE;
        default: st <= S_IDLE;
        endcase
    end
endmodule
