// SPDX-License-Identifier: GPL-3.0-or-later
// Bench: VIC-X (cores/vicx, behind vicx_c64.vhd) with its memory adapter (vicx_mem.v, vicx_ddr.v, vicx_c64ram.v) against a model
// of mig_arb's engine client and of c64_mem's second port. The bus plays what the conformance tests do: unlock, port writes and
// reads in VRAM, DMA fills and copies (VRAM, C64 RAM), and checks the bytes. Mixed language: run with Vivado's simulator,
//   sh designs/c64_basic/sim/run_vicx_mem.sh
// Prints PASS / FAIL lines; "VERDICT PASS" at the end only when nothing failed and nothing timed out.
`timescale 1ns/1ps
module tb_vicx_mem;
    reg clk = 0, ui_clk = 0;
    always #15.86 clk = ~clk;               // 31.5 MHz
    always #6.667 ui_clk = ~ui_clk;         // 75 MHz
    reg rst = 1, ui_rst = 1;

    // ---- the CPU bus ------------------------------------------------------------------
    reg         vic_cs = 0, cpu_wr = 0, cpu_rd = 0;
    reg  [9:0]  cpu_addr = 0;
    reg  [7:0]  cpu_din = 0;
    wire [7:0]  cpu_dout;
    wire        claim, irq, cpu_halt;
    // ---- video: a free running raster, no VIC-II picture ------------------------------
    reg  [10:0] xc = 0;
    reg  [8:0]  yc = 0;
    reg         line_start = 0, frame_start = 0, pix_ce = 0;
    always @(posedge clk) begin
        line_start <= 0; frame_start <= 0;
        pix_ce <= xc[1:0] == 2'd3;
        if (xc == 11'd2015) begin
            xc <= 0; line_start <= 1;
            if (yc == 9'd311) begin yc <= 0; frame_start <= 1; end else yc <= yc + 1;
        end else xc <= xc + 1;
    end
    wire vic_win = xc[10:2] >= 9'd136 && xc[10:2] < 9'd456 && yc >= 9'd51 && yc <= 9'd250;

    wire        vx_req, vx_we, vx_ack, vx_rvalid, vx_miss;
    wire [24:0] vx_addr;
    wire [15:0] vx_din;
    wire [1:0]  vx_be;
    wire [63:0] vx_rdata;
    wire [23:0] rgb;
    wire        lay_late;
    integer     lates = 0, misses = 0;
    always @(posedge clk) begin if (lay_late) lates = lates + 1; if (vx_miss) misses = misses + 1; end
    vicx_c64 #(.VRAM_BITS(17), .EXT(1), .FEAT(15), .BLIT(31)) dut (
        .clk(clk), .reset(rst),
        .vic_cs(vic_cs), .cpu_addr(cpu_addr), .cpu_din(cpu_din), .cpu_wr(cpu_wr), .cpu_rd(cpu_rd),
        .claim(claim), .cpu_dout(cpu_dout), .irq(irq),
        .xram_mb(8'd16), .cpu_halt(cpu_halt), .stock_rgb(384'd0),
        .frame_start(frame_start), .line_start(line_start), .vic_idx(4'd6), .pix_ce(pix_ce), .raster_y(yc),
        .vic_bg(1'b1), .vic_win(vic_win), .vic_border(!vic_win),
        .rgb_out(rgb), .lay_late(lay_late),
        .vx_req(vx_req), .vx_we(vx_we), .vx_addr(vx_addr), .vx_din(vx_din), .vx_be(vx_be),
        .vx_ack(vx_ack), .vx_rdata(vx_rdata), .vx_rvalid(vx_rvalid), .vx_miss(vx_miss),
        .bus_addr(16'h0000), .win_hit(), .win_addr()
    );

    wire [1:0]  m_req_tgl, m_done_tgl, m_half, m_be;
    wire        m_we;
    wire [22:0] m_unit0, m_unit1;
    wire [2:0]  m_widx;
    wire [15:0] m_wdata;
    wire [63:0] m_rdata0, m_rdata1;
    wire        c_req_tgl, c_we, c_done_tgl;
    wire [15:0] c_addr, c_wdata;
    wire [1:0]  c_be;
    wire [63:0] c_rdata;
    vicx_mem mem (
        .clk(clk), .rst(rst),
        .vx_req(vx_req), .vx_we(vx_we), .vx_addr(vx_addr), .vx_din(vx_din), .vx_be(vx_be),
        .vx_ack(vx_ack), .vx_rdata(vx_rdata), .vx_rvalid(vx_rvalid),
        .m_req_tgl(m_req_tgl), .m_we(m_we), .m_unit0(m_unit0), .m_unit1(m_unit1), .m_half(m_half),
        .m_widx(m_widx), .m_wdata(m_wdata), .m_be(m_be), .m_done_tgl(m_done_tgl), .m_rdata0(m_rdata0), .m_rdata1(m_rdata1),
        .c_req_tgl(c_req_tgl), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_be(c_be),
        .c_done_tgl(c_done_tgl), .c_rdata(c_rdata)
    );

    // ---- the engine client of mig_arb and the DDR2 behind it --------------------------
    wire [26:0]  e_addr;
    wire [2:0]   e_cmd;
    wire         e_en, e_wdf_wren;
    wire [127:0] e_wdf_data;
    wire [15:0]  e_wdf_mask;
    reg          e_rdy = 0;
    reg  [127:0] e_rd_data;
    reg          e_rd_valid = 0;
    // The crossing is not timed (the clocks are in asynchronous groups), so a request's fields may reach the ui_clk side well after
    // its toggle: here FIELD_NS later (routing on a full device). The ui_clk side has to cope.
    parameter FIELD_NS = 20;
    wire         d_we;
    wire [22:0]  d_unit0, d_unit1;
    wire [1:0]   d_half, d_be;
    wire [2:0]   d_widx;
    wire [15:0]  d_wdata;
    assign #(FIELD_NS) d_we = m_we;
    assign #(FIELD_NS) d_unit0 = m_unit0;
    assign #(FIELD_NS) d_unit1 = m_unit1;
    assign #(FIELD_NS) d_half = m_half;
    assign #(FIELD_NS) d_widx = m_widx;
    assign #(FIELD_NS) d_wdata = m_wdata;
    assign #(FIELD_NS) d_be = m_be;
    vicx_ddr ddr (
        .ui_clk(ui_clk), .ui_rst(ui_rst),
        .m_req_tgl(m_req_tgl), .m_we(d_we), .m_unit0(d_unit0), .m_unit1(d_unit1), .m_half(d_half),
        .m_widx(d_widx), .m_wdata(d_wdata), .m_be(d_be), .m_done_tgl(m_done_tgl), .m_rdata0(m_rdata0), .m_rdata1(m_rdata1),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(e_rdy), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask),
        .e_wdf_wren(e_wdf_wren), .e_rd_data(e_rd_data), .e_rd_data_valid(e_rd_valid)
    );
    // memory: 16-byte units of the VRAM range (0x700000 + 8192 units) and the first units of XRAM (0x100000 on)
    reg [127:0] dmem [0:16383];
    function [13:0] uidx(input [22:0] u); uidx = u[22:20] == 3'b111 ? {1'b0, u[12:0]} : {1'b1, u[12:0]}; endfunction
    integer i;
    initial for (i = 0; i < 16384; i = i + 1) dmem[i] = {16{8'hC3}};
    // the arbiter takes a command when it likes (LAT_RDY in 4), read data comes back LAT clocks after the command, in order
    integer LAT = 8;
    reg [127:0] pipe_d [0:31];
    reg         pipe_v [0:31];
    reg [3:0]   lfsr = 4'hA;
    integer k;
    initial for (k = 0; k < 32; k = k + 1) pipe_v[k] = 0;
    always @(posedge ui_clk) begin
        lfsr  <= {lfsr[2:0], lfsr[3] ^ lfsr[2]};
        e_rdy <= lfsr[0] | lfsr[1];
        e_rd_valid <= pipe_v[LAT-1];
        e_rd_data  <= pipe_d[LAT-1];
        for (k = 31; k > 0; k = k - 1) begin pipe_v[k] <= pipe_v[k-1]; pipe_d[k] <= pipe_d[k-1]; end
        pipe_v[0] <= 0;
        if (e_en && e_rdy) begin
            if (e_cmd == 3'b001) begin pipe_v[0] <= 1; pipe_d[0] <= dmem[uidx(e_addr[25:3])]; end
            else if (e_cmd == 3'b000 && e_wdf_wren) begin
                for (k = 0; k < 16; k = k + 1)
                    if (!e_wdf_mask[k]) dmem[uidx(e_addr[25:3])][8*k +: 8] <= e_wdf_data[8*k +: 8];
            end
        end
    end

    // ---- the C64's RAM behind c64_mem's second port -----------------------------------
    wire        r_req, r_we;
    wire [15:0] r_addr;
    wire [7:0]  r_wdata;
    reg  [7:0]  r_rdata;
    reg  [7:0]  cram [0:65535];
    reg         busy_other = 0;             // another user has the port
    wire        r_gnt = r_req && !busy_other;
    vicx_c64ram cr (
        .clk(clk), .c_req_tgl(c_req_tgl), .c_we(c_we), .c_addr(c_addr), .c_wdata(c_wdata), .c_be(c_be),
        .c_done_tgl(c_done_tgl), .c_rdata(c_rdata),
        .req(r_req), .gnt(r_gnt), .addr(r_addr), .we(r_we), .wdata(r_wdata), .port_rdata(r_rdata)
    );
    reg        g1 = 0, g1_we;
    reg [15:0] g1_a;
    reg [7:0]  g1_d;
    always @(posedge clk) begin
        busy_other <= lfsr[2] & lfsr[0];
        g1 <= r_gnt; g1_we <= r_we; g1_a <= r_addr; g1_d <= r_wdata;    // staged on the edge, served in the next clock
    end
    always @(negedge clk) if (g1) begin
        r_rdata <= cram[g1_a];
        if (g1_we) cram[g1_a] <= g1_d;
    end

    // ---- bus tasks: one access every 32 clocks, the data taken 9 clocks after the strobe ----
    integer fails = 0;
    task wr(input [9:0] a, input [7:0] d);
        begin
            @(posedge clk); vic_cs <= 1; cpu_addr <= a; cpu_din <= d; cpu_wr <= 1;
            @(posedge clk); cpu_wr <= 0;
            repeat (30) @(posedge clk);
            vic_cs <= 0;
        end
    endtask
    task rd(input [9:0] a, output [7:0] d);
        begin
            @(posedge clk); vic_cs <= 1; cpu_addr <= a; cpu_rd <= 1;
            @(posedge clk); cpu_rd <= 0;
            repeat (9) @(posedge clk);
            d = cpu_dout;
            repeat (21) @(posedge clk);
            vic_cs <= 0;
        end
    endtask
    task p0_set(input [17:0] a, input [7:0] step);
        begin wr(10'h04C, a[7:0]); wr(10'h04D, a[15:8]); wr(10'h04E, {step[7:3], 1'b0, a[17:16]}); end
    endtask
    task expect_at(input [17:0] a, input [7:0] want, input [255:0] what);
        reg [7:0] got;
        begin
            p0_set(a, 8'h00);
            repeat (64) @(posedge clk);         // the port's block is fetched ahead
            rd(10'h04F, got);
            if (got !== want) begin fails = fails + 1; $display("FAIL %0s: %05x reads %02x, wanted %02x", what, a, got, want); end
            else $display("ok   %0s: %05x = %02x", what, a, got);
        end
    endtask
    task dma_desc(input integer n, input [7:0] op, input [7:0] flags, input [31:0] src, input [31:0] dst, input [15:0] len,
                  input [7:0] fill, input [7:0] nxt);
        begin
            p0_set(18'h20880 + n * 32, 8'h08);
            wr(10'h04F, op); wr(10'h04F, flags);
            wr(10'h04F, src[7:0]); wr(10'h04F, src[15:8]); wr(10'h04F, src[23:16]); wr(10'h04F, src[31:24]);
            wr(10'h04F, dst[7:0]); wr(10'h04F, dst[15:8]); wr(10'h04F, dst[23:16]); wr(10'h04F, dst[31:24]);
            wr(10'h04F, len[7:0]); wr(10'h04F, len[15:8]);
            wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0);
            wr(10'h04F, fill); wr(10'h04F, 0); wr(10'h04F, nxt);
        end
    endtask
    task dma_run(input integer n, input [255:0] what);
        reg [7:0] s;
        integer t;
        begin
            wr(10'h05A, n);
            t = 0; s = 8'h80;
            while (s[7] && t < 4000) begin rd(10'h05A, s); t = t + 1; end
            if (s[7]) begin fails = fails + 1; $display("FAIL %0s: still busy after %0d polls", what, t); end
            else $display("ok   %0s: done after %0d polls", what, t);
        end
    endtask

    reg [7:0] b;
    integer n;
    initial begin
        for (n = 0; n < 65536; n = n + 1) cram[n] = n[7:0] ^ 8'h3C;
        repeat (20) @(posedge ui_clk); ui_rst = 0;
        repeat (20) @(posedge clk); rst = 0;
        repeat (3000) @(posedge clk);           // the register space sweep
        wr(10'h06F, 8'h56); wr(10'h06F, 8'h58); wr(10'h06F, 8'h21);
        rd(10'h040, b);
        if (b !== 8'h56) begin fails = fails + 1; $display("FAIL unlock: ID0 %02x", b); end else $display("ok   unlocked");

        // port writes and reads in VRAM
        p0_set(18'h00200, 8'h08);
        for (n = 0; n < 24; n = n + 1) wr(10'h04F, 8'h40 + n);
        expect_at(18'h00200, 8'h40, "port write");
        expect_at(18'h00217, 8'h57, "port write");

        // DMA: a fill of VRAM
        dma_desc(0, 8'd1, 8'h04, 0, 32'h00000000, 16'd16, 8'h5A, 8'hFF);
        dma_run(0, "fill 16");
        expect_at(18'h00000, 8'h5A, "fill 16");
        expect_at(18'h0000F, 8'h5A, "fill 16");
        expect_at(18'h00010, 8'hC3, "fill 16 end");

        // DMA: VRAM to VRAM
        dma_desc(1, 8'd0, 8'h05, 32'h00000200, 32'h00000300, 16'd24, 0, 8'hFF);
        dma_run(1, "copy vram");
        expect_at(18'h00300, 8'h40, "copy vram");
        expect_at(18'h00317, 8'h57, "copy vram");

        // DMA: C64 RAM to VRAM (flags: source C64 = 0)
        dma_desc(2, 8'd0, 8'h04, 32'h00003000, 32'h00001000, 16'd256, 0, 8'hFF);
        dma_run(2, "copy c64");
        expect_at(18'h01000, 8'h3C, "copy c64");
        expect_at(18'h010FF, 8'hC3, "copy c64");

        // a long fill
        dma_desc(0, 8'd1, 8'h04, 0, 32'h00000400, 16'd1000, 8'h33, 8'hFF);
        dma_run(0, "fill 1000");
        expect_at(18'h007E7, 8'h33, "fill 1000");
        expect_at(18'h007E8, 8'hC3, "fill 1000 end");

        // DMA: a chain, VRAM to XRAM and XRAM to C64 RAM (the test t28's step 3)
        dma_desc(2, 8'd0, 8'h09, 32'h00001000, 32'h00123456, 16'd256, 0, 8'd3);
        dma_desc(3, 8'd0, 8'h02, 32'h00123456, 32'h00003200, 16'd256, 0, 8'hFF);
        dma_run(2, "chain xram");
        if (cram[16'h3280] !== 8'hBC || cram[16'h32FF] !== 8'hC3) begin
            fails = fails + 1; $display("FAIL chain xram: C64 $3280 = %02x (bc), $32FF = %02x (c3)", cram[16'h3280], cram[16'h32FF]);
        end else $display("ok   chain xram: C64 RAM has the bytes");

        // DMA: a fill of XRAM (t28's step 7), then the port still works
        dma_desc(0, 8'd1, 8'h08, 0, 32'h00200000, 16'd4000, 8'h33, 8'hFF);
        dma_run(0, "fill xram");
        p0_set(18'h00800, 8'h08);
        for (n = 0; n < 8; n = n + 1) wr(10'h04F, 8'h70 + n);
        expect_at(18'h00807, 8'h77, "port after xram");

        // a reset in the middle of a transfer: everything works afterwards
        dma_desc(0, 8'd1, 8'h08, 0, 32'h00300000, 16'd4000, 8'h44, 8'hFF);
        wr(10'h05A, 0);
        repeat (700) @(posedge clk);
        rst = 1; repeat (10) @(posedge clk); rst = 0;
        repeat (3000) @(posedge clk);
        wr(10'h06F, 8'h56); wr(10'h06F, 8'h58); wr(10'h06F, 8'h21);
        p0_set(18'h00900, 8'h08);
        for (n = 0; n < 8; n = n + 1) wr(10'h04F, 8'h90 + n);
        expect_at(18'h00903, 8'h93, "port after reset");
        dma_desc(1, 8'd1, 8'h04, 0, 32'h00000A00, 16'd16, 8'h66, 8'hFF);
        dma_run(1, "fill after reset");
        expect_at(18'h00A0F, 8'h66, "fill after reset");

        // two 8-bit bitmap layers on for two frames: line fetches, two reads in flight; then everything still works
        p0_set(18'h20800, 8'h08);
        wr(10'h04F, 8'h03); for (n = 0; n < 11; n = n + 1) wr(10'h04F, 0); wr(10'h04F, 8'h40); wr(10'h04F, 8'h01);
        p0_set(18'h20820, 8'h08);
        wr(10'h04F, 8'h03); wr(10'h04F, 0); wr(10'h04F, 8'h00); wr(10'h04F, 8'h80); for (n = 0; n < 8; n = n + 1) wr(10'h04F, 0);
        wr(10'h04F, 8'h40); wr(10'h04F, 8'h01);
        lates = 0;
        wr(10'h048, 8'h03);
        repeat (2 * 312 * 2016) @(posedge clk);
        wr(10'h048, 8'h00);
        $display("%0s layers: %0d late pixels, %0d port misses", lates == 0 ? "ok  " : "note", lates, misses);
        repeat (4000) @(posedge clk);
        p0_set(18'h00B00, 8'h08);
        for (n = 0; n < 8; n = n + 1) wr(10'h04F, 8'hB0 + n);
        expect_at(18'h00B05, 8'hB5, "port after layers");
        dma_desc(1, 8'd1, 8'h04, 0, 32'h00000C00, 16'd16, 8'h99, 8'hFF);
        dma_run(1, "fill after layers");
        expect_at(18'h00C0F, 8'h99, "fill after layers");

        // the test t15's VRAM: tiles 0, 1 and 257 at $1000, a 32 x 32 map of tile 1 at 0 with five special entries
        p0_set(18'h01000, 8'h08);
        for (n = 0; n < 64; n = n + 1) wr(10'h04F, 8'd0);
        for (n = 0; n < 64; n = n + 1) wr(10'h04F, 8'd40);
        p0_set(18'h01000 + 257 * 64, 8'h08);
        for (n = 0; n < 64; n = n + 1) wr(10'h04F, 8'd44);
        p0_set(18'h00000, 8'h08);
        for (n = 0; n < 32 * 32; n = n + 1) begin wr(10'h04F, 8'h01); wr(10'h04F, 8'h00); end
        p0_set(18'h00002, 8'h08); wr(10'h04F, 8'h01); wr(10'h04F, 8'h04);
        p0_set(18'h00004, 8'h08); wr(10'h04F, 8'h01); wr(10'h04F, 8'h08);
        p0_set(18'h00006, 8'h08); wr(10'h04F, 8'h00); wr(10'h04F, 8'h00);
        p0_set(18'h00008, 8'h08); wr(10'h04F, 8'h01); wr(10'h04F, 8'h01);
        p0_set(18'h0000A, 8'h08); wr(10'h04F, 8'h01); wr(10'h04F, 8'hF0);
        // an 8-bit TILE layer for two frames (the test t15's setup: map 32 x 32 at 0, tiles at $1000): the board lost VRAM here
        p0_set(18'h20800, 8'h08);
        wr(10'h04F, 8'h01); wr(10'h04F, 8'h00); wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0);
        wr(10'h04F, 8'h00); wr(10'h04F, 8'h10); wr(10'h04F, 0);
        for (n = 0; n < 7; n = n + 1) wr(10'h04F, 0);
        lates = 0;
        wr(10'h048, 8'h11);
        repeat (2 * 312 * 2016) @(posedge clk);
        wr(10'h048, 8'h00);
        $display("%0s tile layer: %0d late pixels", lates == 0 ? "ok  " : "note", lates);
        repeat (4000) @(posedge clk);
        p0_set(18'h00D00, 8'h08);
        for (n = 0; n < 8; n = n + 1) wr(10'h04F, 8'hD0 + n);
        expect_at(18'h00D05, 8'hD5, "port after tiles");
        dma_desc(1, 8'd1, 8'h04, 0, 32'h00000E00, 16'd16, 8'hAA, 8'hFF);
        dma_run(1, "fill after tiles");
        expect_at(18'h00E0F, 8'hAA, "fill after tiles");

        // a reset while the tile layer fetches (reads in flight): VIC-X still waits for their data after its reset
        wr(10'h048, 8'h11);
        for (n = 0; n < 40; n = n + 1) begin
            @(posedge vx_ack);                      // a read was just taken
            repeat (n % 7) @(posedge clk);
            rst = 1; repeat (6) @(posedge clk); rst = 0;
            repeat (3000) @(posedge clk);
            wr(10'h06F, 8'h56); wr(10'h06F, 8'h58); wr(10'h06F, 8'h21);
            p0_set(18'h20800, 8'h08);
            wr(10'h04F, 8'h01); wr(10'h04F, 8'h00); wr(10'h04F, 0); wr(10'h04F, 0); wr(10'h04F, 0);
            wr(10'h04F, 8'h00); wr(10'h04F, 8'h10); wr(10'h04F, 0);
            wr(10'h048, 8'h11);
            repeat (20000 + 977 * n) @(posedge clk);
        end
        wr(10'h048, 8'h00);
        repeat (4000) @(posedge clk);
        p0_set(18'h00F00, 8'h08);
        for (n = 0; n < 8; n = n + 1) wr(10'h04F, 8'hF0 + n);
        expect_at(18'h00F05, 8'hF5, "port after resets in a fetch");
        dma_desc(1, 8'd1, 8'h04, 0, 32'h00000F80, 16'd16, 8'hBB, 8'hFF);
        dma_run(1, "fill after resets in a fetch");
        expect_at(18'h00F8F, 8'hBB, "fill after resets in a fetch");

        if (fails == 0) $display("VERDICT PASS"); else $display("VERDICT FAIL (%0d)", fails);
        $finish;
    end
    initial begin #1_800_000_000; $display("VERDICT FAIL (timeout)"); $finish; end
endmodule
