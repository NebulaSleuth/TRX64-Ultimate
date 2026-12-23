// ---------------------------------------------------------------------------
// Copyright 2026 Mateusz Nalewajski
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see <https://www.gnu.org/licenses/>.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// ---------------------------------------------------------------------------

// (vendor) `default_nettype none
`timescale 1 ns / 1 ps
module c64_top #(
  parameter SDRAM_BANK = 2'b11,
  parameter C1541_EXTERNAL_ROM = 1,
  parameter C1541 = 1,                  // 0: no drive inside; IEC and parallel lines released
  parameter [22:0] TURBO_HOLD = 23'h400000,   // T29: PHI2 cycles at normal speed after a reset (sims shorten it)
  parameter VICX_VRAM_BITS = 17,        // VIC-X: log2 of the VRAM bytes; below 17 block RAM inside the block, at 17 the DDR2 (vxm_*)
  parameter VICX_FEAT = 31,             // VIC-X: CAP_FEAT (1 tiles, 2 bitmaps, 4 sprites, 8 DMA engine, 16 XRAM windows)
  parameter VICX_BLIT = 223,
  parameter VICX_FEAT2 = 0,             // VIC-X: CAP_FEAT2, the v2 features
  parameter VICX_SHARED = 0,            // VIC-X: 1 = both layers from the shared engine
  parameter VICX_SPR = 64,              // VIC-X: sprite table entries (64 or 128) and sprites a line (16 or 32)
  parameter VICX_SPRLINE = 16,
  parameter VICX_INFLIGHT = 2,          // VIC-X: DDR2 reads in flight at most (vicx_mem.v)             // VIC-X: CAP_BLIT, the blitter's optional operations
  parameter SYS_CLK_FREQUENCY = 31_527_777,
  parameter TMDS_CLK_FREQUENCY = 27_588_750
) (
  input wire clk,
  input wire rst,
  input wire vic_reset_req,
  input wire cpu_reset_req,
  // TRX64 (T40) System Mode: 0 PAL, 1 NTSC, 2 PAL-60, 3 NTSC-50 (quasi-static);
  // vic_trst restarts the VIC's timing with it (kawari reset_req) while
  // vic_trst_mask keeps kawari's reset away from the CPU and the chips
  input wire [1:0] vmode,
  input wire vic_trst,
  input wire vic_trst_mask,
  input wire cpu_pause_req,

  // T29 turbo (c64_turbo.v, docs/specs/T29-turbo.md §12). gate_ce: c64_core's
  // enable for the next gclk edge (ungated clock); turbo_inhibit: something
  // stops the machine or needs it exact, the engine falls back to normal
  // speed; the app's setting (quasi-static, the toggle after the bytes);
  // port B of c64_mem for the turbo CPU (clk2x falling edge) and its status
  input wire        gate_ce,
  input wire        turbo_inhibit,
  input wire  [7:0] tcfg_en,
  input wire  [7:0] tcfg_prefer,
  input wire        tcfg_upd_tgl,
  output wire [15:0] tb_addr,
  output wire [14:0] tb_raddr,
  output wire        tb_we,
  output wire  [7:0] tb_wdata,
  input  wire  [7:0] tb_ram_lo, tb_ram_hi, tb_rom_lo, tb_rom_hi,
  input  wire        tb_took,
  output wire [31:0] turbo_stat,
  output wire [31:0] turbo_w1,
  output wire [31:0] turbo_w2,
  output wire [31:0] turbo_pack,        // the state bus word
  input  wire        turbo_ld,          // a restore loads the word below at the next opening edge
  input  wire [31:0] turbo_ld_pack,
  input  wire        turbo_ran_clr,
  output wire        turbo_on,          // the engine drives the CPU

  // C64 SDRAM port (p0_* interface)
  output  reg [23:0] mem_cmd_addr,
  output  reg        mem_cmd_we,
  output  reg        mem_cmd_valid,
  input  wire        mem_cmd_ready,
  output  reg [15:0] mem_wdata,
  output  reg  [1:0] mem_wdata_we,
  input  wire        mem_wdata_ready,
  input  wire [15:0] mem_rdata,
  input  wire        mem_rdata_valid,

  // REU SDRAM port (p1_* interface)
  output  reg [23:0] reu_mem_cmd_addr,
  output  reg        reu_mem_cmd_we,
  output  reg        reu_mem_cmd_valid,
  input  wire        reu_mem_cmd_ready,
  output  reg [15:0] reu_mem_wdata,
  output  reg  [1:0] reu_mem_wdata_we,
  input  wire        reu_mem_wdata_ready,
  input  wire [15:0] reu_mem_rdata,
  input  wire        reu_mem_rdata_valid,

  // LEDs
  output wire [4:0] leds,

  // TMDS
  input  wire       tmds_clk,
  input  wire       tmds_rst,
  output wire [9:0] tmds_0,
  output wire [9:0] tmds_1,
  output wire [9:0] tmds_2,

  // USB port
  input  wire usb_clk,
  input  wire usb_rst,
  inout  wire usb_dp_0,
  inout  wire usb_dn_0,
  output wire usb_pullup_dp_0,
  output wire usb_pullup_dn_0,
  inout  wire usb_dp_1,
  inout  wire usb_dn_1,
  output wire usb_pullup_dp_1,
  output wire usb_pullup_dn_1,

  // Flags
  input  wire [15:0] flags,
  input  wire  [2:0] reu_size,          // Gideon's REU size 0 = 128K ... 7 = 16M (c64_reu)

  // IEC serial bus
  output wire iec_data_out,
  output wire iec_clk_out,
  output wire iec_atn_out,
  input  wire iec_data_in,
  input  wire iec_clk_in,
  input  wire iec_atn_in,

  // 1541 drive ROM
  output reg         drive_rom_en,
  output reg  [12:0] drive_rom_addr,
  input  wire [31:0] drive_rom_dout,

  // 1541 drive shared memory
  output wire        drive_shmem_en,
  output wire [10:0] drive_shmem_addr,
  output wire [31:0] drive_shmem_din,
  input  wire [31:0] drive_shmem_dout,
  output reg   [3:0] drive_shmem_we,

  // Block device
  output wire [31:0] block_lba,
  output wire  [5:0] block_cnt,
  output wire        block_rd,
  output wire        block_wr,
  input  wire        block_ack,

  // Floppy disk image
  input  wire [15:0] img_id,
  input  wire        img_readonly,
  input  wire        img_present,
  input  wire        img_mounted,

  // Video overlay
  input  wire [23:0] overlay_pixel,
  output wire [10:0] overlay_pixel_x,
  output wire  [9:0] overlay_pixel_y,
  input  wire        overlay_pixel_valid,

  // HID key report
  output wire       hid_key_report_out,
  output wire [7:0] hid_key_modifiers_out,
  output wire [7:0] hid_key_0_out,

  // Tape
  input  wire       tape_play_toggle,
  output wire       tape_cass_sense_n,
  output wire       tape_cass_motor_n,
  input  wire [7:0] tap_fifo_rd_data,
  input  wire       tap_fifo_rd_valid,
  output wire       tap_fifo_rd_en,

  // PS2 emulation
  output wire       ps2_fifo_rd_en,
  input  wire [7:0] ps2_fifo_rd_data,
  input  wire       ps2_fifo_rd_valid,

  // Cartridge
  input  wire [15:0] cart_flags,

  // Cartridge flash
  input  wire        flash_enable,
  input  wire [15:0] flash_magic1,
  input  wire [15:0] flash_magic2,
  input  wire [15:0] flash_mask,
  input  wire  [7:0] flash_id_mfr,
  input  wire  [7:0] flash_id_dev,
  input  wire  [7:0] flash_id_ofs,
  output wire [31:0] flash_evt_0,
  output wire        flash_evt_pulse,
  input  wire        flash_ack,
  output wire        eeprom_written,

  // Other
  output wire       kbd_overlay_pulse,
  output wire       kbd_reset_pulse,
  output wire       kbd_tape_play_pulse,

  // Native VIC pixel stream (clk): colour index, raster x, raster line
  output wire [3:0] vic_pix_color,
  output wire [9:0] vic_pix_x,
  output wire [8:0] vic_pix_y,
  // VIC-X: the picture after VIC-X, one clock after the VIC's stream, with the raster position that goes with it
  output wire [23:0] vx_pix_rgb,
  output reg  [9:0]  vx_pix_x,
  output reg  [8:0]  vx_pix_y,
  // VIC-X's memory (cores/vicx/vicx_mem.v) towards the DDR2 (designs/c64_basic/vicx_ddr.v, ui_clk): a toggle each way
  output wire [1:0]   vxm_req_tgl,
  output wire         vxm_we,
  output wire [22:0]  vxm_unit0, vxm_unit1,
  output wire [1:0]   vxm_half,
  output wire [2:0]   vxm_widx,
  output wire [15:0]  vxm_wdata,
  output wire [1:0]   vxm_be,
  input  wire [1:0]   vxm_done_tgl,
  input  wire [63:0]  vxm_rdata0, vxm_rdata1,
  // ... and towards the C64's RAM (designs/c64_basic/vicx_c64ram.v, the second port of c64_mem), for the DMA engine
  output wire         vxc_req_tgl,
  output wire         vxc_we,
  output wire [15:0]  vxc_addr,
  output wire [15:0]  vxc_wdata,
  output wire [1:0]   vxc_be,
  input  wire         vxc_done_tgl,
  input  wire [63:0]  vxc_rdata,

  // Board keyboard and joysticks (clk domain, 1 = pressed)
  input  wire [63:0] ext_keys,          // bit col*8 + row of the C64 matrix
  input  wire  [4:0] ext_joy1,          // up, down, left, right, fire
  input  wire  [4:0] ext_joy2,
  input  wire        ext_restore,
  // U26: the USB pad as a Protopad or a joystick (c64_protopad.v; trx_io page 0 0x054-0x058, the app's clock):
  // {POT off port 2, port 1, Protopad port 2, port 1, buttons port 2 [23:12], port 1 [11:0]}
  input  wire [27:0] ext_pad_cfg,

  // U29: the joystick ports' POT lines (docs/specs/U29-pot-lines-1351.md, cores/trx_sid/rtl/pot_port.v). pot_cmp: the
  // comparators X1 Y1 X2 Y2 (PADDLE_CMP, 1 = the line is above the threshold), synchronised to clk; pot_dis: the
  // SID's discharge phase (the board drives PADDLE_DIS from it, pot_pins in top.v); pot_mode (POT_MODE b0) with
  // pot_x1 / pot_y1: port 1 from the generator (the USB mouse as a 1351), any clock, quasi-static
  input  wire  [3:0] pot_cmp,
  output wire        pot_dis,
  input  wire        pot_mode,
  input  wire  [7:0] pot_x1,
  input  wire  [7:0] pot_y1,

  // SID audio for an external HDMI encoder (tmds_clk domain): sample enable
  // in, the two sample words out
  input  wire        ext_audio_sample_en,
  output wire signed [23:0] audio_word_0,
  output wire signed [23:0] audio_word_1,

  // T25.1 SID engine (cores/trx_sid; not used with SID_REDIP): its clock
  // (2 x clk, same MMCM), the app's UltiSID registers (quasi-static, any
  // clock), the filter curve RAM's write port and the envelope levels
  input  wire        clk2x,
  input  wire [15:0] sid_cfg_base,
  input  wire [15:0] sid_cfg_mask,
  input  wire  [2:0] sid_cfg_split,
  input  wire  [1:0] sid_cfg_8580,
  input  wire  [1:0] sid_cfg_res,
  input  wire  [3:0] sid_cfg_digi,
  input  wire [49:0] sid_cfg_rs8,
  input  wire        sid_cv_clk,
  input  wire        sid_cv_we,
  input  wire [11:0] sid_cv_addr,
  input  wire  [7:0] sid_cv_wdata,
  input  wire  [4:0] sid_lv_addr,
  output wire  [7:0] sid_lv_data,
  input  wire [31:0] sid_mix_gains,       // the app's U64_AUDIO_MIXER bytes 0-3
  input  wire [31:0] sid_mix_gains2,      // bytes 8-11: sampler L / R (T25.6)
  input  wire signed [22:0] smp_l,        // trx_sampler's sums (clk2x)
  input  wire signed [22:0] smp_r,

  // Cartridge IO2 ($DF00-$DFFF) writes while a cartridge serves IO2 (clk):
  // one pulse per write, with the low address byte and the data
  output wire        ext_io2_wr,
  output wire  [7:0] ext_io_addr,
  output wire  [7:0] ext_io_data,

  // DMA for the Ultimate app (clk): one C64 bus cycle per request, through the
  // PLA map of that moment, taken while the CPU is paused and BA is high.
  // done pulses once the cycle is over, rdata holds what was on the bus.
  input  wire        ext_dma_req,
  input  wire [15:0] ext_dma_addr,
  input  wire        ext_dma_we,
  input  wire  [7:0] ext_dma_wdata,
  output reg         ext_dma_done,
  output reg   [7:0] ext_dma_rdata,
  // GAME low, EXROM high whatever the cartridge does: the freezer's Ultimax map
  input  wire        ext_ultimax,
  // the DMA read's select forced, whatever the PLA maps (the app's lens unit,
  // T21 §3.4.1): 1 ROML, 2 ROMH, 3 I/O, 0 as the PLA says; read with the request
  input  wire  [1:0] ext_dma_force,
  // our own $DE00-$DFFF responder (the UCI, c64_core.v), clk: ext_io_sel
  // when the bus master's access of this half is in that range with I/O
  // mapped and really happens (not a CPU held by a pause or the cartridge's
  // wait), ext_io_we its direction; a read takes ext_io_dout while ext_io_oe;
  // ext_io_irq is one more IRQ source
  output wire        ext_io_sel,
  output wire        ext_io_we,
  // T62 G17: the CPU writes $D7FF with I/O mapped (not a REU or app DMA cycle)
  output wire        ext_dbg_we,
  input  wire        ext_io_oe,
  input  wire  [7:0] ext_io_dout,
  input  wire        ext_io_irq,

  // External cartridge (clk): with ext_cart_en it replaces c64_cartridge. It
  // sees the cartridge port's bus and strobes and answers with EXROM/GAME,
  // the read data, NMI/IRQ; ext_cart_wait holds the CPU (RDY) in a read cycle.
  input  wire        ext_cart_en,
  output wire [15:0] ext_cart_addr,
  output wire  [7:0] ext_cart_din,
  output wire        ext_cart_we,
  output wire        ext_cart_roml,
  output wire        ext_cart_romh,
  output wire        ext_cart_io1_cen,
  output wire        ext_cart_io2_cen,
  output wire        ext_cart_phi2_p,
  output wire        ext_cart_phi2_h,
  output wire        ext_cart_phi2_n,
  output wire        ext_cart_reset,
  // for the real expansion port (T16): the VIC drives the address bus, its
  // 12-bit address as the character ROM sees it (valid from RAS on;
  // ext_cart_addr is the DRAM latch, complete only after CAS), and BA
  output wire        ext_cart_vic,
  output wire [11:0] ext_cart_vaddr,
  output wire        ext_cart_ba,
  input  wire        ext_cart_exrom,
  input  wire        ext_cart_game,
  input  wire  [7:0] ext_cart_dout,
  input  wire        ext_cart_nmi,
  input  wire        ext_cart_irq,
  input  wire        ext_cart_io2_we_valid,
  input  wire        ext_cart_wait,
  // T37 SID sockets (clk, already synchronized): the app's enables, A11..A4 bases and masks
  // ({socket 2, socket 1}); ext_cart_sock[n] = this bus cycle is an access of socket n+1
  input  wire  [1:0] sock_en,
  input  wire [15:0] sock_base,
  input  wire [15:0] sock_mask,
  output wire  [1:0] ext_cart_sock,
  output wire        ext_cart_sock_we,      // this socket cycle writes (apart from ext_cart_we)

  // For a pause of the whole machine outside (clk): an app DMA cycle is
  // requested and does not end with this clock
  output wire        ext_dma_busy,

  // State for the state bus outside (c64_core.v; ARCH-lean-state-access §5),
  // straight from the chips' registers, so reading it has no side effect:
  // VIC $D000-$D02F as a read returns them ($D000 in bits 7:0); CIA registers
  // 0-15 as a read returns them (register 0 in bits 127:120) and their ports
  // {DDRB, DDRA, PB out, PA out} as they drive the pins; the 6510's A, X, Y,
  // S, P, PC, opcode-fetch cycle and port {$01 as read, $01 latch, $00}; the
  // cartridge's own lines {present, EXROM, GAME} (before ext_ultimax)
  output wire [383:0] sb_vic,
  output wire [127:0] sb_cia1,
  output wire [127:0] sb_cia2,
  output wire  [31:0] sb_cia1_port,
  output wire  [31:0] sb_cia2_port,
  output wire  [39:0] sb_cpu_regs,      // {P, S, Y, X, A}
  output wire  [39:0] sb_cpu_next,      // the same after the CPU's next update (cpu6510 st_nx)
  output wire  [15:0] sb_cpu_pc,
  output wire         sb_cpu_sync,
  output wire         sb_cpu_intg,      // an interrupt is decided at this fetch
  output wire         sb_cpu_rdy,       // the CPU's RDY (a read cycle completes)
  output wire         sb_cpu_bus,       // the CPU is the bus master (no REU, no app DMA)
  // the frame snap condition's parts (c64_core.v): the VIC's (borders set,
  // no sprite pixel on its way), the CPU's cycle that is ending accessed the
  // VIC, the REU moves data
  // every flip-flop of the CPU (cpu6510.v) and of both CIAs (c64_redip_cia.v)
  // as vectors, and their loads at the next clock (c64_core.v)
  input  wire         sb_ld_cpu,
  input  wire [208:0] sb_stg_cpu,
  output wire [208:0] sb_cur_cpu,
  input  wire         sb_ld_cia1,
  input  wire [362:0] sb_stg_cia1,
  output wire [362:0] sb_cur_cia1,
  input  wire         sb_ld_cia2,
  input  wire [362:0] sb_stg_cia2,
  output wire [362:0] sb_cur_cia2,
  output wire         sb_vic_snap_ok,
  output wire         sb_vic_access,
  output wire         sb_reu_busy,
  output wire  [23:0] sb_cpu_port,      // {$01 read, $01 latch, $00}
  output wire   [2:0] sb_cart,
  // U13: the monitor's look at an I/O address (c64_core, dma_win): the device the arbiter's io_decode() picks for a
  // read of lk_addr with I/O mapped (its codes), the socket select, our own responder's range ($DE00-$DFFF without a
  // socket), the open bus, and the byte of the devices in here: turbo registers, VIC, SID, CIAs, REU, the colour RAM's
  // open high nibble (c64_core and dma_win add the cartridge, the responder, the sockets and the nibble). lk_open: bits
  // of lk_data are the open bus; lk_na: no read view here (the SID of the two-SID reDIP build)
  input  wire  [15:0] lk_addr,
  output wire   [3:0] lk_dev,
  output wire   [1:0] lk_sock,
  output wire         lk_xsel,
  output wire   [7:0] lk_last,
  output reg    [7:0] lk_data,
  output reg          lk_open,
  output reg          lk_na,

  // Colour RAM second port (cram_clk, which keeps running while clk is
  // stopped by a machine pause): low nibble, read data one clock later
  input  wire         cram_clk,
  input  wire   [9:0] cram_addr,
  input  wire         cram_we,
  input  wire   [3:0] cram_wdata,
  output reg    [3:0] cram_rdata,
  // the CPU's (port A) colour RAM writes for the write log (trx_engine.v):
  // cram_tap_we high in the clock before the edge that writes, cram_tap_old
  // the nibble that edge overwrote (read-first), valid after it
  output wire         cram_tap_we,
  output wire   [9:0] cram_tap_addr,
  output wire   [3:0] cram_tap_din,
  output wire   [3:0] cram_tap_old
);

// ---------------------------------------------------------------------------
// vicii_kawari_0
// ---------------------------------------------------------------------------

// T40: 65 x 263 in NTSC and PAL-60; the dot4x rate of the mode (mode_ctl.v)
wire        mode_v60 = (vmode == 2'd1) || (vmode == 2'd2);
reg  [24:0] clk_hz;
always @(posedge clk)
  case (vmode)
    2'd1:    clk_hz <= 25'd32725694;
    2'd2:    clk_hz <= 25'd32765152;
    2'd3:    clk_hz <= 25'd31584821;
    default: clk_hz <= 25'd31527778;
  endcase

wire        vic_cpu_reset;
wire        vic_stall;
wire        vic_clk_phi;
wire        vic_phi2_l;
wire        vic_phi2_p;
wire        vic_phi2_h;
wire        vic_phi2_n;
wire        vic_hsync;
wire        vic_vsync;
wire  [5:0] vic_adi;
wire [11:0] vic_ado;
wire  [7:0] vic_dbi;
wire  [7:0] vic_dbo;
wire  [3:0] vic_dbh;
wire        vic_cen;
wire        vic_we;
wire        fw_we;                  // T29: the turbo CPU's posted VIC register write
wire  [5:0] fw_a;
wire  [7:0] fw_d;
wire        vic_irq;
wire        vic_irq_ii;
wire        vic_pix_border, vic_pix_bg, vic_pix_ce;
wire        vx_nobadl, vx_hidegfx;      // VIC-X v2 (X8): no badlines on this line, the VIC-II's graphics as background
wire        vic_aec;
wire        vic_ba;
wire        vic_ras;
wire        vic_cas;
wire        vic_cas_glitch;
wire        vic_write_db;
wire        vic_write_ab;
wire        vic_clk_usb;
wire        vic_rst_dvi;
wire [10:0] vic_h_count_dvi;
wire  [9:0] vic_v_count_dvi;
wire        vic_overlay_pixel_valid;
wire        vic_audio_sample_en;

wire signed [23:0] sid_audio_sample_word_0;
wire signed [23:0] sid_audio_sample_word_1;

vicii_kawari #(
  .VIDEO_CLK_FREQUENCY(TMDS_CLK_FREQUENCY),
  .AUDIO_RATE(48_000)
) video_kawari_0 (
  .clk_dot4x           (clk),
  .rst_dot4x           (rst),
  .standard_sw         (!mode_v60),
  .reset               (vic_cpu_reset),
  .reset_req           (vic_reset_req || vic_trst),
  .stall               (vic_stall),
  .clk_phi             (vic_clk_phi),
  .phi2_l              (vic_phi2_l),
  .phi2_p              (vic_phi2_p),
  .phi2_h              (vic_phi2_h),
  .phi2_n              (vic_phi2_n),
  .clk_dot_ext         (),
  .hsync               (vic_hsync),
  .vsync               (vic_vsync),
  .adi                 (vic_adi),
  .fw_we               (fw_we),
  .fw_a                (fw_a),
  .fw_d                (fw_d),
  .ado                 (vic_ado),
  .dbi                 (vic_dbi),
  .dbo                 (vic_dbo),
  .dbh                 (vic_dbh),
  .cen                 (vic_cen),
  .we                  (vic_we),
  .irq                 (vic_irq_ii),
  .lp                  (1'b1),
  .aec                 (vic_aec),
  .ba                  (vic_ba),
  .ras                 (vic_ras),
  .cas                 (vic_cas),
  .cas_glitch          (vic_cas_glitch),
  .cas_glitch_disable  (1'b1),
  .vic_write_db        (vic_write_db),
  .vic_write_ab        (vic_write_ab),
  .clk_dvi             (tmds_clk),
  .rst_dvi             (tmds_rst),
  .tmds_0              (tmds_0),
  .tmds_1              (tmds_1),
  .tmds_2              (tmds_2),
  .h_count_dvi         (vic_h_count_dvi),
  .v_count_dvi         (vic_v_count_dvi),
  .overlay_pixel       (overlay_pixel),
  .overlay_pixel_valid (vic_overlay_pixel_valid),
  .audio_sample_word_0 (sid_audio_sample_word_0),
  .audio_sample_word_1 (sid_audio_sample_word_1),
  .audio_sample_en     (vic_audio_sample_en),
  .pix_color           (vic_pix_color),
  .pix_x               (vic_pix_x),
  .pix_y               (vic_pix_y),
  .pix_border          (vic_pix_border),
  .pix_bg              (vic_pix_bg),
  .vx_nobadl           (vx_nobadl),
  .vx_hidegfx          (vx_hidegfx),
  .pix_ce              (vic_pix_ce),
  .sb_regs             (sb_vic),
  .snap_ok             (sb_vic_snap_ok)
);

assign overlay_pixel_x = vic_h_count_dvi;
assign audio_word_0 = sid_audio_sample_word_0;
assign audio_word_1 = sid_audio_sample_word_1;
assign overlay_pixel_y = vic_v_count_dvi;

assign vic_overlay_pixel_valid = overlay_pixel_valid && flags[6];

// ---------------------------------------------------------------------------
// cpu6510_0
// ---------------------------------------------------------------------------

wire        reu_dma_active;

wire        cpu_reset;
wire [15:0] cpu_addr;
wire  [7:0] cpu_din;
wire  [7:0] cpu_dout;
wire  [5:0] cpu_pin;
wire  [5:0] cpu_pout;
wire  [2:0] cpu_pout3_q;
wire        cpu_we;
wire [15:0] cpu_pc;
wire        cpu_irq;
wire        cpu_nmi;
wire        cpu_nmi_ack;
// dont_touch: the net stays, build.tcl times the paths through it as the two clk2x edges they have
(* dont_touch = "true" *) wire cpu_rdy;

reg         cpu_paused;

// the Ultimate app's DMA cycle (see below)
reg         ext_dma_pend = 1'b0;
reg         ext_dma_cyc  = 1'b0;
reg  [15:0] ext_dma_a;
reg   [1:0] ext_dma_f;
reg         ext_dma_w;
reg   [7:0] ext_dma_d;

wire [7:0] st_a, st_x, st_y, st_s, st_p, st_pdir, st_pout, st_pread;
assign sb_cpu_regs = {st_p, st_s, st_y, st_x, st_a};
assign sb_cpu_pc   = cpu_pc;
assign sb_cpu_port = {st_pread, st_pout, st_pdir};

// T29: the core and the CPU port on clk2x; turbo wires from c64_turbo (below)
wire        run2, g_edge, t_mode, t_ce, t_sel, skip_pl;
wire  [7:0] t_din, din_r_o, dout_early;
wire        dout_late;
wire        tr_oe;
wire  [7:0] tr_dout;
// T16 Q8: an app DMA write to $0000/$0001 (CPU held) goes into the CPU port as well as the RAM below
// it; the port comes back to the program's when the hold ends (the edge that clears cpu_paused).
wire dp_port_we = ext_dma_cyc && ext_dma_w && ext_dma_a[15:1] == 15'd0 && vic_phi2_n && !vic_stall;
wire dp_port_restore = cpu_paused && !cpu_pause_req && vic_phi2_n && !cpu_we;

cpu6510 #(
  .CPU_MODEL(1)
) cpu6510_0 (
  .clk     (clk),
  .clk2x   (clk2x),
  .g_edge  (g_edge),
  .run2    (run2),
  .skip_pl (skip_pl),
  .t_mode  (t_mode),
  .t_ce    (t_ce),
  .t_sel   (t_sel),
  .t_din   (t_din),
  .din_r_o (din_r_o),
  .dout_early(dout_early), .dout_late(dout_late),
  .reset   (cpu_reset),
  .clk_phi (vic_clk_phi),
  .phi2_l  (vic_phi2_l),
  .phi2_n  (vic_phi2_n && !vic_stall),
  .rdy     (cpu_rdy),
  .irq     (cpu_irq),
  .nmi     (cpu_nmi),
  .nmi_ack (cpu_nmi_ack),
  .din     (cpu_din),
  .dout    (cpu_dout),
  .addr    (cpu_addr),
  .we      (cpu_we),
  .pin     (cpu_pin),
  .pout    (cpu_pout),
  .pout3_q (cpu_pout3_q),
  .pc      (cpu_pc),
  .st_a    (st_a), .st_x(st_x), .st_y(st_y), .st_s(st_s), .st_p(st_p),
  .st_sync (sb_cpu_sync), .st_intg(sb_cpu_intg),
  .st_pdir (st_pdir), .st_pout(st_pout), .st_pread(st_pread), .st_nx(sb_cpu_next),
  .sb_ld   (sb_ld_cpu), .sb_stg(sb_stg_cpu), .sb_cur(sb_cur_cpu),
  .dp_we   (dp_port_we), .dp_hi(ext_dma_a[0]), .dp_data(ext_dma_d), .dp_restore(dp_port_restore)
);

// the arbiter sees the CPU through a stage on gclk (c64_turbo.v): it follows
// the CPU every clock at normal speed; in turbo it is parked (a RAM read of
// $0000) unless a slow access holds it
wire        st_ld, st_park;
reg  [15:0] addr_a = 16'd0;
reg         we_a   = 1'b0;
reg   [7:0] dout_a = 8'd0;
reg   [5:0] pout_a = 6'd0;
always @(posedge clk) begin
  pout_a <= cpu_pout;
  if (!t_mode) begin
    addr_a <= cpu_addr; we_a <= cpu_we; dout_a <= cpu_dout;
  end else if (st_ld) begin
    addr_a <= cpu_addr; we_a <= cpu_we; dout_a <= cpu_dout;
  end else if (st_park) begin
    addr_a <= 16'd0; we_a <= 1'b0;
  end
end

wire vx_win_wait;    // VIC-X: a windowed read waits for its byte (below)
wire vx_halt;        // VIC-X: a DMA transfer touches C64 RAM (the CPU stops at its next read cycle, as for BA)
// vicx_mem acknowledges a write into the C64's RAM when it passes it on (vxc_req_tgl), and VIC-X drops its halt two clocks after
// the last one, some clocks before vicx_c64ram has stored it. The CPU stays held until that write is done too: at 1 MHz its next
// access was always later than that, the turbo CPU's is not.
reg  [1:0] vxc_done_s = 2'b00;
always @(posedge clk) vxc_done_s <= {vxc_done_s[0], vxc_done_tgl};
wire vx_hold = vx_halt || vxc_req_tgl != vxc_done_s[1];
reg  vx_pwait = 1'b0;   // VIC-X: a read of a data port waits for its byte (below, "A read of a data port")
// RDY but for vx_pwait: what the strobe of VIC-X's registers goes by (vx_pwait holds the CPU on a read that was not strobed, and
// the strobe that ends the wait comes while it is still set)
wire cpu_rdy_b = vic_ba && !cpu_paused && !reu_dma_active && !(ext_cart_en && ext_cart_wait) && !vx_hold && !vx_win_wait;
assign cpu_rdy = cpu_rdy_b && !vx_pwait;
assign sb_cpu_rdy = cpu_rdy;
assign sb_cpu_bus = !reu_dma_active && !ext_dma_cyc;


// ---------------------------------------------------------------------------
// VIC-X (cores/vicx): its registers sit in the VIC-II's range ($D040-$D06F once unlocked); the VIC-II keeps its own.
// An access is strobed four clocks into PHI2 high (the address and a write's data stand since the falling edge before; a read's
// data is out three clocks after the strobe, nine before the CPU takes it). A read of a CPU held by RDY is not an access (it would
// step a data port twice); a write, the REU's cycle and the app's DMA cycle always are.
// With the turbo engine driving the CPU, an access to $D040-$D06F is one of the engine's bus cycles (c64_turbo.v VICX): the stage
// holds it from before PHI2 rises until a falling edge with RDY, which can be several PHI2 cycles later (BA, or the DMA transfer
// the write itself started). It is strobed once, in the first of those cycles that has RDY at the strobe (vx_tdone); a read's byte
// stays on VIC-X's output until the engine takes it. A parked stage is a read of $0000, never VIC-X's.
// The cycle does not end before its strobe point has passed with RDY (vx_tneed): RDY low at the strobe and back at the falling
// edge of the same cycle (a DMA transfer ending in between) would end it unstrobed.
// Mode hand-over (T29 12.3): the engine runs the CPU's pending cycle again on the other side. Into turbo, a cycle strobed at
// normal speed is not strobed again (vx_last, vx_pre); out of turbo, a read held after its strobe is not strobed by the
// normal-speed cycle that completes it (vx_carry). A write is never handed out of turbo (vx_twr, c64_turbo.v ext_keep).
// A write to DMA_CMD ($D05A) is held for three PHI2 cycles more (vx_tw): the DMA engine loads its descriptor before it knows that
// the transfer touches the C64's RAM and holds the CPU (vx_halt). At 1 MHz the CPU's next read of a register is at least four
// cycles after the write, so it never sees "busy" for such a transfer; the turbo CPU would be back within one.
wire        vx_cs, vx_bwe, vx_claim, vx_irq;
wire        vx_win_hit;         // VIC-X's window decode (used by the XRAM windows below)
wire [24:0] vx_win_addr;
wire  [9:0] vx_addr;
wire  [7:0] vx_wdata, vx_dout;
reg   [2:0] vx_ph = 3'd0;
reg         vx_wr = 1'b0, vx_rd = 1'b0;
wire        st_vx;              // c64_turbo: with st_ld, the stage's access is to $D040-$D06F
reg         vx_tdone = 1'b0;    // turbo: the access in the stage has had its strobe
reg         vx_tneed = 1'b0;    // turbo: the stage's access is VIC-X's and its strobe point has not passed with RDY yet
reg         vx_twr = 1'b0;      // turbo: the stage's access is a write to VIC-X (the engine stays in turbo until it has ended)
reg   [1:0] vx_tw = 2'd0;       // turbo: PHI2 falls a write to DMA_CMD is still held for
reg         vx_last = 1'b0;     // normal speed: the CPU's cycle to $D040-$D06F has had its strobe ...
reg         vx_last_q = 1'b0;   // ... and so had the cycle that ended at the last falling edge
reg         vx_pre = 1'b0;      // turbo was entered with that cycle pending: the stage's first access is it
reg         vx_carry = 1'b0;    // turbo was left with a strobed access held: the cycle that completes it gets no strobe
reg         vx_tq = 1'b0;       // t_mode a clock ago
wire        vx_dma = reu_dma_active || ext_dma_cyc;
wire        vx_xr  = vx_addr[9:6] == 4'b0001 && vx_addr[5:4] != 2'b11;     // $D040-$D06F
// A read of a data port ($D04F, $D053) whose byte VIC-X does not hold yet gets $FF (vicx.vhd vx_miss): the port's address has
// moved into another 8-byte block of VRAM and that block is still on its way from the DDR2, behind the display's fetches and the
// queued writes. At 1 MHz it is always there, the CPU's next access being cycles away; the turbo CPU reads again in the next PHI2
// cycle (VIC-X tests/hw/list_stress.s on the board: about one read in 1,500 after a step of 32 got $FF at $D031 = $8F).
// So such a read waits, as a windowed read does: at its strobe point it is not strobed (vx_pw_hold) and from there the CPU is
// held by RDY (vx_pwait) and repeats the read, or in turbo the engine's bus cycle goes on (vx_tneed stays), until the strobe
// point of a cycle that finds the byte (VIC-X's port_rdy). The decode is a register a clock behind the address, which stands
// long before the strobe point. An access that has had its strobe is not held: the port has moved on and its bit is about the
// next byte. Not the REU's or the application's DMA cycle: RDY does not hold those. A read that has waited 255 cycles is made
// as it is (a memory that never answers must not stop the CPU for good); the count starts again at the first strobe point that
// is not such a read's.
wire  [1:0] vx_port_rdy;
reg         vx_pw_m = 1'b0;     // the access is a read of a data port whose byte is not there
reg   [7:0] vx_pw_n = 8'd0;     // cycles this read has waited
wire        vx_pw_hold = vx_pw_m && !vx_dma && !(t_mode ? vx_tdone : vx_carry) && vx_pw_n != 8'hFF;
wire        vx_cpu = (t_mode ? cpu_rdy_b && !vx_tdone : (cpu_rdy_b || vx_bwe) && !vx_carry) && !vx_pw_hold;
wire        vx_acc = vx_cs && (vx_dma || vx_cpu);
wire        vx_pre_now = vx_tq ? vx_pre : vx_last_q;    // the stage may load in the first clock of turbo
always @(posedge clk) begin
  vx_wr <= 1'b0;
  vx_rd <= 1'b0;
  vx_tq <= t_mode;
  if (vic_phi2_p && !vic_stall) vx_ph <= 3'd1;
  else if (vx_ph != 3'd0) vx_ph <= vx_ph + 3'd1;
  vx_pw_m <= vx_cs && vx_claim && !vx_bwe && (vx_addr[7:0] == 8'h4F || vx_addr[7:0] == 8'h53) && !vx_port_rdy[vx_addr[4]];
  if (vx_ph == 3'd3) begin
    vx_wr <= vx_acc && vx_bwe;
    vx_rd <= vx_acc && !vx_bwe;
    vx_ph <= 3'd0;
    vx_pwait <= vx_pw_hold;
    if (!vx_pw_m) vx_pw_n <= 8'd0;
    else if (vx_pw_hold) vx_pw_n <= vx_pw_n + 8'd1;
    if (!vx_dma) begin
      if (t_mode) begin
        if (cpu_rdy_b && !vx_pw_hold) vx_tneed <= 1'b0;
        if (vx_acc) begin
          vx_tdone <= 1'b1;
          if (vx_bwe && vx_claim && vx_addr[7:0] == 8'h5A) vx_tw <= 2'd3;
        end
      end else if (vx_acc && vx_xr) vx_last <= 1'b1;
    end
  end else if (vic_phi2_n && !vic_stall) begin
    if (vx_tw != 2'd0) vx_tw <= vx_tw - 2'd1;
    vx_last_q <= vx_last || vx_carry;
    vx_last   <= 1'b0;
    if (!t_mode && (cpu_rdy || vx_bwe)) vx_carry <= 1'b0;   // the CPU goes on from the cycle that was carried over
  end
  if (!t_mode) begin
    if (vx_tq && vx_tdone) vx_carry <= 1'b1;
    vx_tdone <= 1'b0; vx_tneed <= 1'b0; vx_twr <= 1'b0; vx_tw <= 2'd0; vx_pre <= 1'b0;
  end else begin
    if (!vx_tq) vx_pre <= vx_last_q;
    if (st_ld) begin                   // the stage's next access
      vx_tdone <= vx_pre_now; vx_tneed <= st_vx && !vx_pre_now; vx_twr <= st_vx && cpu_we; vx_pre <= 1'b0;
    end else if (st_park) begin        // none
      vx_tdone <= 1'b0; vx_tneed <= 1'b0; vx_twr <= 1'b0;
    end
  end
  if (cpu_reset) begin vx_last <= 1'b0; vx_last_q <= 1'b0; vx_pre <= 1'b0; vx_carry <= 1'b0; vx_pwait <= 1'b0; vx_pw_n <= 8'd0; end
end
wire        turbo_rdy = cpu_rdy && vx_tw == 2'd0 && !vx_tneed;      // the engine's view of RDY: what ends its bus cycle
// line and frame strobes from the raster line; the 320 x 200 window as the pixel stream has it (first pixel at raster x 136, the
// scaler's x_text calibration; lines 51-250), taken in the pixel's first clock
reg   [8:0] vx_y_d = 9'd0;
reg         vx_line = 1'b0, vx_frame = 1'b0;
always @(posedge clk) begin
  vx_y_d   <= vic_pix_y;
  vx_line  <= vic_pix_y != vx_y_d;
  vx_frame <= vic_pix_y != vx_y_d && vic_pix_y == 9'd0;
  vx_pix_x <= vic_pix_x;
  vx_pix_y <= vic_pix_y;
end
wire vx_win = vic_pix_x >= 10'd136 && vic_pix_x < 10'd456 && vic_pix_y >= 9'd51 && vic_pix_y <= 9'd250;
// the C64's colours VIC-X starts from: Colodore, as pal_ram.v's reset contents (an app palette write does not reach VIC-X yet)
localparam [383:0] VX_STOCK = {24'hB2B2B2, 24'h706DEB, 24'hA9FF9F, 24'h7B7B7B, 24'h4A4A4A, 24'hC46C71, 24'h553800, 24'h8E5029,
                               24'hEDF171, 24'h2E2C9B, 24'h56AC4D, 24'h8E3C97, 24'h75CEC8, 24'h813338, 24'hFFFFFF, 24'h000000};
wire        vxp_req, vxp_we, vxp_ack, vxp_rvalid;
wire [24:0] vxp_addr;
wire [15:0] vxp_din;
wire  [1:0] vxp_be;
wire [63:0] vxp_rdata;
// TRX_VICX (set by designs/c64_basic/build.tcl) puts VIC-X in. Without it the two blocks are left out and their outputs idle:
// the machine is the stock one, and the benches that compile this file with Verilator (VIC-X is VHDL-2008) build as before.
`ifdef TRX_VICX
vicx_mem #(.INFLIGHT(VICX_INFLIGHT)) vicx_mem_0 (
  .clk(clk), .rst(cpu_reset),
  .vx_req(vxp_req), .vx_we(vxp_we), .vx_addr(vxp_addr), .vx_din(vxp_din), .vx_be(vxp_be),
  .vx_ack(vxp_ack), .vx_rdata(vxp_rdata), .vx_rvalid(vxp_rvalid),
  .m_req_tgl(vxm_req_tgl), .m_we(vxm_we), .m_unit0(vxm_unit0), .m_unit1(vxm_unit1), .m_half(vxm_half),
  .m_widx(vxm_widx), .m_wdata(vxm_wdata), .m_be(vxm_be),
  .m_done_tgl(vxm_done_tgl), .m_rdata0(vxm_rdata0), .m_rdata1(vxm_rdata1),
  .c_req_tgl(vxc_req_tgl), .c_we(vxc_we), .c_addr(vxc_addr), .c_wdata(vxc_wdata), .c_be(vxc_be),
  .c_done_tgl(vxc_done_tgl), .c_rdata(vxc_rdata)
);
`else
assign {vxm_req_tgl, vxm_we, vxm_unit0, vxm_unit1, vxm_half, vxm_widx, vxm_wdata, vxm_be} = 0;
assign {vxc_req_tgl, vxc_we, vxc_addr, vxc_wdata, vxc_be} = 0;
`endif
// XRAM is the REU's memory: its size in MB when the REU is there and has 1 MB or more (reu_size 3 = 1 MB ... 7 = 16 MB)
wire  [7:0] vx_xram_mb = (reu_present && reu_size >= 3'd3) ? (8'd1 << (reu_size - 3'd3)) : 8'd0;
`ifdef TRX_VICX
vicx_c64 #(.VRAM_BITS(VICX_VRAM_BITS), .EXT(VICX_VRAM_BITS >= 17 ? 1 : 0), .FEAT(VICX_VRAM_BITS >= 17 ? VICX_FEAT : (VICX_FEAT & 7)),
           .BLIT(VICX_VRAM_BITS >= 17 ? VICX_BLIT : 0), .FEAT2(VICX_FEAT2), .LSHARED(VICX_SHARED), .SPR(VICX_SPR), .SPRLINE(VICX_SPRLINE)) vicx_0 (
  .clk(clk), .reset(cpu_reset),
  .vic_cs(vx_cs), .cpu_addr(vx_addr), .cpu_din(vx_wdata), .cpu_wr(vx_wr), .cpu_rd(vx_rd),
  .claim(vx_claim), .cpu_dout(vx_dout), .irq(vx_irq),
  .xram_mb(vx_xram_mb), .cpu_halt(vx_halt),
  .stock_rgb(VX_STOCK),
  .frame_start(vx_frame), .line_start(vx_line), .vic_idx(vic_pix_color), .pix_ce(vic_pix_ce), .raster_y(vic_pix_y),
  .vic_bg(vic_pix_bg), .vic_win(vx_win), .vic_border(vic_pix_border),
  .rgb_out(vx_pix_rgb), .lay_late(), .vic_nobadl(vx_nobadl), .vic_hidegfx(vx_hidegfx),
  .vx_req(vxp_req), .vx_we(vxp_we), .vx_addr(vxp_addr), .vx_din(vxp_din), .vx_be(vxp_be),
  .vx_ack(vxp_ack), .vx_rdata(vxp_rdata), .vx_rvalid(vxp_rvalid), .vx_miss(), .port_rdy(vx_port_rdy),
  .bus_addr(cpu_addr), .win_hit(vx_win_hit), .win_addr(vx_win_addr)
);
`else
assign {vx_claim, vx_dout, vx_irq, vx_halt, vx_win_hit, vx_win_addr} = 0;
assign {vx_nobadl, vx_hidegfx} = 2'b00;
assign vx_port_rdy = 2'b11;
assign vx_pix_rgb = 24'h000000;
`endif
assign vic_irq = vic_irq_ii | vx_irq;

// ---------------------------------------------------------------------------
// VIC-X's XRAM windows (CAP_FEAT bit 4). VIC-X compares the CPU's address with its two windows (vicx.vhd win_dec) and says where in
// XRAM the access goes; XRAM is the REU's memory, so the access is made on the REU's memory port (the DDR2), which the REU itself
// only uses while its DMA holds the CPU. Only the CPU's own accesses: not the REU's C64 side, not the application's DMA cycle, not
// the turbo engine's: in turbo the CPU reads and writes RAM on c64_mem's port B without a bus cycle, and a window decode in front
// of that is the engine's half-cycle path (c64_turbo.v tb_we). A program turns turbo off ($D031) around its window accesses.
// A READ waits: the CPU is held by RDY (as BA holds it: it repeats the read cycle) until the byte is here, then takes it from the
// bus. The VIC-II is never stalled, the raster keeps its time; a windowed read costs the CPU one cycle more, sometimes two.
// A WRITE is posted at the end of its cycle (the DDR2 takes it well inside the next one).
// The decode is registered (vx_wcpu is a register and nothing else): it goes into the arbiter's memory map, the longest path of
// the machine. It follows the CPU's address one clock behind, exactly as the arbiter's own view of the CPU does (addr_a).
// The CPU core steps at phi2_l, about 280 ns AFTER phi2_n took the bus (cpu6510.v): between the two the address is still the
// finished cycle's. vxw_blk covers that span (and two clocks more, until the registered decode is the new address's): no fetch
// starts in it. Without it a second windowed read in a row got the first one's byte (code running from a window).
reg         vx_wcpu = 1'b0, vxw_blk = 1'b0;
reg   [1:0] vxw_pl = 2'b00;
always @(posedge clk) begin
  vx_wcpu <= vx_win_hit && !reu_dma_active && !ext_dma_cyc && !t_mode;
  vxw_pl  <= {vxw_pl[0], vic_phi2_l};
  if (vic_phi2_n && !vic_stall) vxw_blk <= 1'b1;
  else if (vxw_pl[1])           vxw_blk <= 1'b0;
end
reg         vxw_have = 1'b0;            // the byte of the read at this address is in vxw_data
reg         vxw_req = 1'b0, vxw_we = 1'b0, vxw_rwait = 1'b0;
reg  [23:0] vxw_a;
reg   [7:0] vxw_d, vxw_data;
assign      vx_win_wait = vx_wcpu && !cpu_we && !vxw_have;      // declared with cpu_rdy above
always @(posedge clk) begin
  if (vxw_req && reu_mem_cmd_ready) begin
    vxw_req <= 1'b0;
    if (!vxw_we) vxw_rwait <= 1'b1;
  end
  if (vxw_rwait && reu_mem_rdata_valid) begin
    vxw_rwait <= 1'b0;
    vxw_data  <= vxw_a[0] ? reu_mem_rdata[15:8] : reu_mem_rdata[7:0];
    vxw_have  <= 1'b1;
  end
  // a read: one fetch per held access
  if (vx_win_wait && !vxw_blk && !(vic_phi2_n && !vic_stall) && !vxw_req && !vxw_rwait) begin
    vxw_req <= 1'b1; vxw_we <= 1'b0; vxw_a <= vx_win_addr[23:0];
  end
  // the cycle ends with the CPU going on: its byte is used up; so it is when the address left the window
  if ((vic_phi2_n && !vic_stall && cpu_rdy) || !vx_wcpu) vxw_have <= 1'b0;
  // a write: at the end of its cycle
  if (vx_wcpu && cpu_we && vic_phi2_n && !vic_stall) begin
    vxw_req <= 1'b1; vxw_we <= 1'b1; vxw_a <= vx_win_addr[23:0]; vxw_d <= cpu_dout;
  end
  if (cpu_reset) begin
    vxw_have <= 1'b0;                   // an open request still completes (the REU's port must see it through)
  end
end

// a read of a CPU held by RDY (pause, cartridge wait) does not happen on the
// bus for ext_io; one held by BA does (the arbiter maps no I/O for it)
wire io_ext_sel, io_dbg_sel;
assign ext_dbg_we = io_dbg_sel && ext_io_we && cpu_rdy && !reu_dma_active && !ext_dma_cyc;
assign ext_io_sel = io_ext_sel && (cpu_rdy || ext_io_we || reu_dma_active || ext_dma_cyc);

// a VIC register access in the CPU half that ends at the next phi2 falling edge
reg vic_half = 1'b0, vic_acc = 1'b0;
always @(posedge clk) begin
  if (vic_phi2_p) begin
    vic_half <= 1'b1;
    vic_acc  <= 1'b0;
  end else if (vic_phi2_n)
    vic_half <= 1'b0;
  if (vic_half && !vic_cen)
    vic_acc <= 1'b1;
end
assign sb_vic_access = vic_acc || (vic_half && !vic_cen);
assign sb_reu_busy   = reu_dma_active;

// ---------------------------------------------------------------------------
// SID: the T25.1 engine (8 UltiSIDs, cores/trx_sid), or reDIP with SID_REDIP
// ---------------------------------------------------------------------------

wire [9:0] sid_addr;
wire [7:0] sid_din;
wire [7:0] sid_dout;
wire       sid_cen;
wire       sid_we;
wire       sid_hit;
wire       sid_model     = flags[1];
wire       sid_dual      = flags[2];
wire       sid_pan       = flags[3];
wire       sid_auto_mono = flags[4];
wire       sid_pot_x;
wire       sid_pot_y;
wire       sid_pot_dis;                 // U29: the SID's POT discharge phase
// T29: the turbo CPU's fast SID path (c64_turbo.v, trx_sid.v)
wire       sid_ps_v;
wire [9:0] sid_ps_a;
wire [7:0] sid_ps_d;
wire       sid_fhit, sid_f_full, sid_f_empty, sid_f_quiet;
wire [7:0] sid_frd;

`ifdef SID_REDIP
// T37 (spec Q7, build trial: proposal): the internal SID answers only inside the UltiSIDs' ranges, so
// that a socket (or nothing) can answer elsewhere in $D400-$D7FF; the compare of trx_sid.v
(* ASYNC_REG = "TRUE" *) reg [31:0] redip_cfg_1, redip_cfg;
always @(posedge clk) begin
  redip_cfg_1 <= {sid_cfg_mask, sid_cfg_base};
  redip_cfg   <= redip_cfg_1;
end
wire [7:0] redip_a11_4 = {2'b01, sid_addr[9:4]};
assign sid_hit = ((redip_a11_4 & redip_cfg[23:16]) == redip_cfg[7:0]) ||
                 ((redip_a11_4 & redip_cfg[31:24]) == redip_cfg[15:8]);
assign sid_fhit = 1'b0;      // the two-SID reDIP has no op FIFO: every SID access of the turbo CPU is a bus cycle
assign sid_frd = 8'd0;
assign sid_f_full = 1'b0;
assign sid_f_empty = 1'b1;
assign sid_f_quiet = 1'b1;
assign sid_lv_data = 8'd0;
wire       lk_sid_na  = 1'b1;           // U13: no read view without a bus cycle
wire       lk_sid_hit = 1'b0;
wire [7:0] lk_sid_d   = 8'hFF;
c64_redip_sid c64_redip_sid_0 (
  .clk                 (clk),
  .reset               (cpu_reset),
  .clk_phi             (vic_clk_phi),
  .phi2_n              (vic_phi2_n && !vic_stall),
  .clk_sample          (tmds_clk),
  .reset_sample        (tmds_rst),
  .cen                 (sid_cen),
  .we                  (sid_we),
  .addr                (sid_addr[8:0]),
  .din                 (sid_din),
  .dout                (sid_dout),
  .audio_sample_en     (ext_audio_sample_en),
  .audio_sample_word_0 (sid_audio_sample_word_0),
  .audio_sample_word_1 (sid_audio_sample_word_1),
  .sid_model           (sid_model),
  .sid_dual            (sid_dual),
  .sid_pan             (sid_pan),
  .sid_auto_mono       (sid_auto_mono),
  .pot_x               (sid_pot_x),
  .pot_y               (sid_pot_y),
  .pot_dis             (sid_pot_dis)
);
`else
wire       lk_sid_na = 1'b0;
wire       lk_sid_hit;
wire [7:0] lk_sid_d;
c64_trx_sid c64_trx_sid_0 (
  .clk                 (clk),
  .reset               (cpu_reset),
  .clk2x               (clk2x),
  .vmode               (vmode),
  .phi2_n              (vic_phi2_n && !vic_stall),
  .clk_sample          (tmds_clk),
  .reset_sample        (tmds_rst),
  .cen                 (sid_cen),
  .we                  (sid_we),
  .addr                (sid_addr),
  .din                 (sid_din),
  .dout                (sid_dout),
  .hit                 (sid_hit),
  .ps_v                (sid_ps_v),
  .ps_a                (sid_ps_a),
  .ps_d                (sid_ps_d),
  .ra                  (cpu_addr[9:0]),
  .fhit                (sid_fhit),
  .frd                 (sid_frd),
  .la                  (lk_addr[9:0]),
  .lhit                (lk_sid_hit),
  .lrd                 (lk_sid_d),
  .f_full              (sid_f_full),
  .f_empty             (sid_f_empty),
  .f_quiet             (sid_f_quiet),
  .audio_sample_en     (ext_audio_sample_en),
  .audio_sample_word_0 (sid_audio_sample_word_0),
  .audio_sample_word_1 (sid_audio_sample_word_1),
  .pot_x               (sid_pot_x),
  .pot_y               (sid_pot_y),
  .pot_dis             (sid_pot_dis),
  .cfg_base            (sid_cfg_base),
  .cfg_mask            (sid_cfg_mask),
  .cfg_split           (sid_cfg_split),
  .cfg_8580            (sid_cfg_8580),
  .cfg_res_high        (sid_cfg_res),
  .cfg_digi            (sid_cfg_digi),
  .cfg_rs8             (sid_cfg_rs8),
  .cv_clk              (sid_cv_clk),
  .cv_we               (sid_cv_we),
  .cv_addr             (sid_cv_addr),
  .cv_wdata            (sid_cv_wdata),
  .lv_addr             (sid_lv_addr),
  .lv_data             (sid_lv_data),
  .mix_gains           (sid_mix_gains),
  .smp_l               (smp_l),
  .smp_r               (smp_r),
  .mix_gains2          (sid_mix_gains2)
);
`endif

// ---------------------------------------------------------------------------
// T29: a CIA access the turbo CPU has posted (c64_turbo.v) does not go through the
// arbiter's decode: while pk_g is set the CIA's inputs are the stage's, whatever the
// VIC does with the bus (BA low, AEC low) and whatever the PLA says by then. pk_g is set
// with the stage load and cleared at the PHI2 fall that completes the access.
// ---------------------------------------------------------------------------
wire [3:0] cia1_addr_a, cia2_addr_a;
wire [7:0] cia1_din_a, cia2_din_a;
wire       cia1_cen_a, cia2_cen_a, cia1_we_a, cia2_we_a;
wire       st_post;
wire       pk_ok = !reu_dma_active && !ext_dma_cyc;
reg        pk_g = 1'b0;
always @(posedge clk) begin
  if (cpu_reset || !t_mode) pk_g <= 1'b0;
  else if (st_ld && st_post) pk_g <= 1'b1;
  else if (vic_phi2_n && !vic_stall && pk_ok) pk_g <= 1'b0;
end
wire pk_c2 = addr_a[8];
assign cia1_cen  = pk_g ? pk_c2 : cia1_cen_a;
assign cia2_cen  = pk_g ? !pk_c2 : cia2_cen_a;
assign cia1_we   = pk_g ? we_a : cia1_we_a;
assign cia2_we   = pk_g ? we_a : cia2_we_a;
assign cia1_addr = pk_g ? addr_a[3:0] : cia1_addr_a;
assign cia2_addr = pk_g ? addr_a[3:0] : cia2_addr_a;
assign cia1_din  = pk_g ? dout_a : cia1_din_a;
assign cia2_din  = pk_g ? dout_a : cia2_din_a;

// ---------------------------------------------------------------------------
// c64_redip_cia_0  (CIA1, GENERATE_TOD=1)
// ---------------------------------------------------------------------------

wire [3:0] cia1_addr;
wire [7:0] cia1_din;
wire [7:0] cia1_dout;
wire       cia1_cen;
wire       cia1_we;
wire [7:0] cia1_pa_in;
wire [7:0] kbd_pa_in;
wire [7:0] kbd_pb_in;
wire [7:0] cia1_pa_out;
wire [7:0] cia1_ddra;
wire [7:0] cia1_pb_in;
wire [7:0] cia1_pb_out;
wire [7:0] cia1_ddrb;
wire       cia1_tod_out;
wire       cia1_flag_n;
wire       cia1_irq;
wire       cia1_model = flags[0];

c64_redip_cia #(
  .GENERATE_TOD(1),
  .CLK_FREQUENCY(SYS_CLK_FREQUENCY)
) c64_redip_cia_0 (
  .clk       (clk),
  .reset     (cpu_reset),
  .clk_phi   (vic_clk_phi),
  .phi2_p    (vic_phi2_p && !vic_stall),
  .phi2_n    (vic_phi2_n && !vic_stall),
  .cen       (cia1_cen),
  .we        (cia1_we),
  .addr      (cia1_addr),
  .din       (cia1_din),
  .dout      (cia1_dout),
  .pa_in     (cia1_pa_in),
  .pa_out    (cia1_pa_out),
  .ddra      (cia1_ddra),
  .pb_in     (cia1_pb_in),
  .pb_out    (cia1_pb_out),
  .ddrb      (cia1_ddrb),
  .sp_in     (1'b1),
  .sp_out    (),
  .cnt_in    (1'b1),
  .cnt_out   (),
  .flag_n    (cia1_flag_n),
  .pc_n      (),
  .irq       (cia1_irq),
  .tod_out   (cia1_tod_out),
  .tod_in    (1'b0),
  .cia_model (cia1_model),
  .clk_freq  (clk_hz),
  .tod60     (mode_v60),
  .sb_regs   (sb_cia1),
  .sb_ld     (sb_ld_cia1), .sb_stg(sb_stg_cia1), .sb_cur(sb_cur_cia1)
);
assign sb_cia1_port = {cia1_ddrb, cia1_ddra, cia1_pb_out, cia1_pa_out};

// ---------------------------------------------------------------------------
// c64_redip_cia_1  (CIA2, GENERATE_TOD=0)
// ---------------------------------------------------------------------------

wire [3:0] cia2_addr;
wire [7:0] cia2_din;
wire [7:0] cia2_dout;
wire       cia2_cen;
wire       cia2_we;
wire [7:0] cia2_pa_in;
wire [7:0] cia2_pa_out;
wire [7:0] cia2_ddra;
wire [7:0] cia2_pb_in;
wire [7:0] cia2_pb_out;
wire [7:0] cia2_ddrb;
wire       cia2_flag_n;
wire       cia2_pc_n;
wire       cia2_irq;
wire       cia2_model = flags[0];

c64_redip_cia #(
  .GENERATE_TOD(0),
  .CLK_FREQUENCY(SYS_CLK_FREQUENCY)
) c64_redip_cia_1 (
  .clk       (clk),
  .reset     (cpu_reset),
  .clk_phi   (vic_clk_phi),
  .phi2_p    (vic_phi2_p && !vic_stall),
  .phi2_n    (vic_phi2_n && !vic_stall),
  .cen       (cia2_cen),
  .we        (cia2_we),
  .addr      (cia2_addr),
  .din       (cia2_din),
  .dout      (cia2_dout),
  .pa_in     (cia2_pa_in),
  .pa_out    (cia2_pa_out),
  .ddra      (cia2_ddra),
  .pb_in     (cia2_pb_in),
  .pb_out    (cia2_pb_out),
  .ddrb      (cia2_ddrb),
  .sp_in     (1'b1),
  .sp_out    (),
  .cnt_in    (1'b1),
  .cnt_out   (),
  .flag_n    (cia2_flag_n),
  .pc_n      (cia2_pc_n),
  .irq       (cia2_irq),
  .tod_out   (),
  .tod_in    (cia1_tod_out),
  .cia_model (cia2_model),
  .clk_freq  (clk_hz),
  .tod60     (mode_v60),
  .sb_regs   (sb_cia2),
  .sb_ld     (sb_ld_cia2), .sb_stg(sb_stg_cia2), .sb_cur(sb_cur_cia2)
);
assign sb_cia2_port = {cia2_ddrb, cia2_ddra, cia2_pb_out, cia2_pa_out};

// ---------------------------------------------------------------------------
// c64_keyboard_0
// ---------------------------------------------------------------------------

wire       kbd_restore_toggle;
wire       kbd_freeze_pulse;
wire       joy_pot_x;
wire       joy_pot_y;
wire [9:0] joy_a;
wire [9:0] joy_b;
wire       hid_key_report;
wire [7:0] hid_key_modifiers;
wire       hid_key_alt;
wire [7:0] hid_key_0;
wire [7:0] hid_key_1;
wire [7:0] hid_key_2;
wire [7:0] hid_key_3;
wire [7:0] hid_key_4;
wire [7:0] hid_key_5;

// U26: port 1 sees the CIA's port B, port 2 its port A (c64_keyboard.v pa_in / pb_in), each as the CIA drives it (~DDR | PORT)
wire [7:0] cia1_pa_drive = ~cia1_ddra | cia1_pa_out;
wire [7:0] cia1_pb_drive = ~cia1_ddrb | cia1_pb_out;
wire [4:0] pad1_lines, pad2_lines;
wire [1:0] pad1_pots, pad2_pots;

c64_protopad c64_protopad_1 (
  .clk     (clk),
  .rst     (rst || vic_reset_req),
  .word    (ext_pad_cfg[11:0]),
  .proto   (ext_pad_cfg[24]),
  .pot_off (ext_pad_cfg[26]),
  .drive   (cia1_pb_drive[4:0]),
  .lines   (pad1_lines),
  .pots    (pad1_pots)
);

c64_protopad c64_protopad_2 (
  .clk     (clk),
  .rst     (rst || vic_reset_req),
  .word    (ext_pad_cfg[23:12]),
  .proto   (ext_pad_cfg[25]),
  .pot_off (ext_pad_cfg[27]),
  .drive   (cia1_pa_drive[4:0]),
  .lines   (pad2_lines),
  .pots    (pad2_pots)
);

c64_keyboard #(
  .CLK_FREQUENCY(SYS_CLK_FREQUENCY)
) c64_keyboard_0 (
  .clk                  (clk),
  .reset                (rst || vic_reset_req),
  .clk_freq             (clk_hz),
  .enable               (!flags[6] && !hid_key_alt),
  .pa_out               (cia1_pa_out),
  .pa_in                (kbd_pa_in),
  .ddra                 (cia1_ddra),
  .pb_out               (cia1_pb_out),
  .pb_in                (kbd_pb_in),
  .ddrb                 (cia1_ddrb),
  .restore_toggle       (kbd_restore_toggle),
  .restore_toggle_ack   (cpu_nmi_ack),
  .tape_play_pulse      (kbd_tape_play_pulse),
  .overlay_pulse        (kbd_overlay_pulse),
  .reset_pulse          (kbd_reset_pulse),
  .freeze_pulse         (kbd_freeze_pulse),
  .pot_x                (joy_pot_x),
  .pot_y                (joy_pot_y),
  .joy_emulation        (flags[10:9]),
  .joy_invert           (flags[7]),
  .joy_button_space     (flags[8]),
  .joy_a                (joy_a | {5'b0, ext_joy1 | pad1_lines}),
  .joy_b                (joy_b | {5'b0, ext_joy2 | pad2_lines}),
  .pot_a                (pad1_pots),
  .pot_b                (pad2_pots),
  .hid_key_report       (hid_key_report),
  .hid_key_modifiers    (hid_key_modifiers),
  .hid_key_0            (hid_key_0),
  .hid_key_1            (hid_key_1),
  .hid_key_2            (hid_key_2),
  .hid_key_3            (hid_key_3),
  .hid_key_4            (hid_key_4),
  .hid_key_5            (hid_key_5),
  .ps2_fifo_rd_en       (ps2_fifo_rd_en),
  .ps2_fifo_rd_data     (ps2_fifo_rd_data),
  .ps2_fifo_rd_valid    (ps2_fifo_rd_valid)
);

// U29: the SID's POT inputs (cores/trx_sid/rtl/pot_port.v). The port CIA 1 port A selects (PA6 port 1, PA7 port 2; a line that is an
// input counts as selected, as the keyboard's POT lines do) gives its comparators; the USB pad's buttons (joy_pot_x / joy_pot_y,
// already selected by port) pull the line as before; while POT_MODE b0 is set, port 1's two inputs come from the generator
// (POT_X1 / POT_Y1), timed on the SID's own strobe and discharge phase. U26's Protopad pots (c64_protopad.v) reach btn through c64_keyboard's pot_x / pot_y.
wire pot_sel1 = cia1_pa_out[6] || !cia1_ddra[6];
wire pot_sel2 = cia1_pa_out[7] || !cia1_ddra[7];
pot_port #(.VC20(0)) pot_port_0 (
  .clk(clk), .cyc(vic_phi2_n && !vic_stall), .dis_i(sid_pot_dis),
  .sel1(pot_sel1), .sel2(pot_sel2), .cmp(pot_cmp), .btn({joy_pot_y, joy_pot_x}),
  .mode(pot_mode), .x1(pot_x1), .y1(pot_y1),
  .charged({sid_pot_y, sid_pot_x}), .dis(pot_dis), .potx(), .poty()
);

// ---------------------------------------------------------------------------
// c64_tape_0
// ---------------------------------------------------------------------------

wire tape_act;

c64_tape c64_tape_0 (
  .clk               (clk),
  .reset             (cpu_reset),
  .phi2_l            (vic_phi2_l),
  .tap_fifo_rd_data  (tap_fifo_rd_data),
  .tap_fifo_rd_valid (tap_fifo_rd_valid),
  .tap_fifo_rd_en    (tap_fifo_rd_en),
  .tape_play_toggle  (tape_play_toggle),
  .cass_sense_n      (tape_cass_sense_n),
  .cass_read         (cia1_flag_n),
  .cass_motor_n      (tape_cass_motor_n),
  .act               (tape_act)
);

// ---------------------------------------------------------------------------
// c64_c1541_0
// ---------------------------------------------------------------------------

wire c1541_led;
wire c1541_busy;
wire c1541_mtr;

wire [2:0] cia2_iec_lines;
wire c1541_iec_atn_out;
wire c1541_iec_data_out;
wire c1541_iec_clk_out;
wire c1541_iec_data_in;
wire c1541_iec_clk_in;

wire  [7:0] c1541_par_data_in;
wire        c1541_par_stb_in;
wire  [7:0] c1541_par_data_out;
wire        c1541_par_stb_out;
reg         c1541_ext_en;

wire        c1541_rom_en;
wire [14:0] c1541_rom_addr;
reg   [7:0] c1541_rom_dout;

wire [12:0] buff_addr;
reg   [7:0] buff_dout;
wire  [7:0] buff_din;
wire        buff_we;
wire        buff_en;

generate if (C1541) begin : g_c1541
c64_c1541 #(
  .EXTERNAL_ROM(C1541_EXTERNAL_ROM)
) c64_c1541_0 (
  .clk          (clk),
  .reset        (cpu_reset),
  .stall        (vic_stall),
  .img_id       (img_id),
  .img_readonly (img_readonly),
  .img_present  (img_present),
  .img_mounted  (img_mounted),
  .led          (c1541_led),
  .busy         (c1541_busy),
  .mtr          (c1541_mtr),
  .iec_atn_i    (c1541_iec_atn_out),
  .iec_data_i   (c1541_iec_data_out),
  .iec_clk_i    (c1541_iec_clk_out),
  .iec_data_o   (c1541_iec_data_in),
  .iec_clk_o    (c1541_iec_clk_in),
  .par_data_i   (c1541_par_data_out),
  .par_stb_i    (c1541_par_stb_out),
  .par_data_o   (c1541_par_data_in),
  .par_stb_o    (c1541_par_stb_in),
  .ext_en       (c1541_ext_en),
  .block_lba    (block_lba),
  .block_cnt    (block_cnt),
  .block_rd     (block_rd),
  .block_wr     (block_wr),
  .block_ack    (block_ack),
  .buff_addr    (buff_addr),
  .buff_dout    (buff_dout),
  .buff_din     (buff_din),
  .buff_we      (buff_we),
  .buff_en      (buff_en),
  .ext_rom_en   (c1541_rom_en),
  .ext_rom_addr (c1541_rom_addr),
  .ext_rom_dout (c1541_rom_dout)
);
end else begin : g_no_c1541
assign c1541_led          = 1'b0;
assign c1541_busy         = 1'b0;
assign c1541_mtr          = 1'b0;
assign c1541_iec_data_in  = 1'b1;
assign c1541_iec_clk_in   = 1'b1;
assign c1541_par_data_in  = 8'hff;
assign c1541_par_stb_in   = 1'b1;
assign c1541_rom_en       = 1'b0;
assign c1541_rom_addr     = 15'd0;
assign block_lba          = 32'd0;
assign block_cnt          = 6'd0;
assign block_rd           = 1'b0;
assign block_wr           = 1'b0;
assign buff_addr          = 13'd0;
assign buff_din           = 8'd0;
assign buff_we            = 1'b0;
assign buff_en            = 1'b0;
end endgenerate

always @(posedge clk) begin
  if (c1541_ext_en)
    // adjust 32KiB ROM address to 24KiB SRAM address
    drive_rom_addr <= (c1541_rom_addr[14:2] - 13'h800);
  else
    drive_rom_addr <= {1'b0, c1541_rom_addr[13:2]};

  drive_rom_en <= c1541_rom_en;
end

always @(*) begin
  if (c1541_ext_en && c1541_rom_addr < 15'h2000)
    // first 8192 bytes for DolphinDOS are set to 0xFF
    c1541_rom_dout = 8'hff;

  else begin
    case (c1541_rom_addr[1:0])
      2'b00: begin
        c1541_rom_dout = drive_rom_dout[7:0];
      end
      2'b01: begin
        c1541_rom_dout = drive_rom_dout[15:8];
      end
      2'b10: begin
        c1541_rom_dout = drive_rom_dout[23:16];
      end
      2'b11: begin
        c1541_rom_dout = drive_rom_dout[31:24];
      end
    endcase
  end
end

assign drive_shmem_en   = buff_en;
assign drive_shmem_addr = buff_addr[12:2];
assign drive_shmem_din  = {buff_din, buff_din, buff_din, buff_din};

always @(*) begin
  drive_shmem_we = 4'b0000;

  case (buff_addr[1:0])
    2'b00: begin
      buff_dout = drive_shmem_dout[7:0];
      drive_shmem_we[0] = buff_we;
    end
    2'b01: begin
      buff_dout = drive_shmem_dout[15:8];
      drive_shmem_we[1] = buff_we;
    end
    2'b10: begin
      buff_dout = drive_shmem_dout[23:16];
      drive_shmem_we[2] = buff_we;
    end
    2'b11: begin
      buff_dout = drive_shmem_dout[31:24];
      drive_shmem_we[3] = buff_we;
    end
  endcase
end

// ---------------------------------------------------------------------------
// usb_hid_host_dual_0
// ---------------------------------------------------------------------------

wire [1:0] usb_dm_i_bus;
wire [1:0] usb_dp_i_bus;
wire [1:0] usb_dm_o_bus;
wire [1:0] usb_dp_o_bus;
wire [1:0] usb_oe_bus;

wire [1:0] usb_connected;

wire [5:0] hid_key_mask;

assign usb_pullup_dp_0 = 1'b0;
assign usb_pullup_dn_0 = 1'b0;
assign usb_pullup_dp_1 = 1'b0;
assign usb_pullup_dn_1 = 1'b0;

assign usb_dm_i_bus = {usb_dn_1, usb_dn_0};
assign usb_dp_i_bus = {usb_dp_1, usb_dp_0};

assign usb_dn_0 = usb_oe_bus[0] ? usb_dm_o_bus[0] : 1'bz;
assign usb_dp_0 = usb_oe_bus[0] ? usb_dp_o_bus[0] : 1'bz;
assign usb_dn_1 = usb_oe_bus[1] ? usb_dm_o_bus[1] : 1'bz;
assign usb_dp_1 = usb_oe_bus[1] ? usb_dp_o_bus[1] : 1'bz;

usb_hid_host_dual usb_hid_host_dual_0 (
  .clk           (clk),
  .reset         (rst || vic_reset_req),
  .usb_clk       (usb_clk),
  .usb_rst       (usb_rst),
  .usb_dm_i      (usb_dm_i_bus),
  .usb_dp_i      (usb_dp_i_bus),
  .usb_dm_o      (usb_dm_o_bus),
  .usb_dp_o      (usb_dp_o_bus),
  .usb_oe        (usb_oe_bus),
  .connerr_0     (),
  .connerr_1     (),
  .connected_0   (usb_connected[0]),
  .connected_1   (usb_connected[1]),
  .game_u_0      (joy_a[0]),
  .game_d_0      (joy_a[1]),
  .game_l_0      (joy_a[2]),
  .game_r_0      (joy_a[3]),
  .game_a_0      (joy_a[4]),
  .game_b_0      (joy_a[5]),
  .game_x_0      (joy_a[6]),
  .game_y_0      (joy_a[7]),
  .game_sel_0    (joy_a[8]),
  .game_sta_0    (joy_a[9]),
  .game_u_1      (joy_b[0]),
  .game_d_1      (joy_b[1]),
  .game_l_1      (joy_b[2]),
  .game_r_1      (joy_b[3]),
  .game_a_1      (joy_b[4]),
  .game_b_1      (joy_b[5]),
  .game_x_1      (joy_b[6]),
  .game_y_1      (joy_b[7]),
  .game_sel_1    (joy_b[8]),
  .game_sta_1    (joy_b[9]),
  .key_report    (hid_key_report),
  .key_modifiers (hid_key_modifiers),
  .key_0         (hid_key_0),
  .key_1         (hid_key_1),
  .key_2         (hid_key_2),
  .key_3         (hid_key_3),
  .key_4         (hid_key_4),
  .key_5         (hid_key_5),
  .mouse_report  (),
  .mouse_btn     (),
  .mouse_dx      (),
  .mouse_dy      ()
);

assign hid_key_mask = {hid_key_0 != 0, hid_key_1 != 0, hid_key_2 != 0, hid_key_3 != 0, hid_key_4 != 0, hid_key_5 != 0};

assign hid_key_report_out = hid_key_report && (flags[6] || hid_key_alt) && ((hid_key_mask & (hid_key_mask - {5'b0, 1'b1})) == 0);

assign hid_key_modifiers_out = hid_key_modifiers;
assign hid_key_alt           = |(hid_key_modifiers & 8'h44);
assign hid_key_0_out         = hid_key_0 | hid_key_1 | hid_key_2 | hid_key_3 | hid_key_4 | hid_key_5;

// ---------------------------------------------------------------------------
// c64_reu_0
// ---------------------------------------------------------------------------

wire [3:0] reu_addr;
wire [7:0] reu_din;
wire [7:0] reu_dout;
wire       reu_we;
wire       reu_cen;
wire       reu_irq;

wire [15:0] reu_dma_addr;
wire        reu_dma_we;

reg  [23:0] reu_mem_addr;
reg   [7:0] reu_mem_din;
reg   [7:0] reu_mem_dout;

wire        reu_mem_we;
reg         reu_mem_valid;
reg         reu_mem_ready;
reg         reu_mem_rvalid;

wire [7:0] pk_reu_dout;                 // U13: the REU's register at lk_addr for the look
// A transfer must not be started twice by one write. The REU takes a register write on every clock of PHI2 high that shows it,
// and when a transfer ends it clears the execute bit as PHI2 rises. At normal speed the CPU's write cycle is long over by then.
// The turbo engine's bus cycle ends only at a PHI2 fall with RDY: a write to $DF01 in the cycle in which BA goes low (a badline)
// starts the transfer at that fall and stays in the stage through the badline and the transfer, so the REU saw it again in the
// PHI2 high after the end, set execute again and moved one byte more (its registers stand at "one byte, at the next addresses"
// after a transfer without autoload): the byte after a fetch's buffer got the REU's next byte. VIC-X tests/hw/reu_turbo.s on the
// C64U at $D031 = $8F: 77 and 96 of 60,000 fetches with the screen on, none with it off, none with autoload, none at 1 MHz.
// So an access that is in the stage when a transfer starts is not shown to the REU again (reu_wheld): from the start until the
// stage has let go of it (st_park) or loaded another (st_ld). The stage is parked when a transfer starts in the usual way.
reg        reu_dma_q = 1'b0, reu_wheld = 1'b0;
always @(posedge clk) begin
  reu_dma_q <= reu_dma_active;
  if (reu_dma_active && !reu_dma_q && t_mode && !st_park) reu_wheld <= 1'b1;
  if (st_ld || st_park || !t_mode || cpu_reset) reu_wheld <= 1'b0;
end
c64_reu c64_reu_0 (
  .clk              (clk),
  .rst              (cpu_reset),
  .phi2_p           (vic_phi2_p && !vic_stall),
  .phi2_h           (vic_phi2_h),
  .phi2_n           (vic_phi2_n && !vic_stall),
  .phi2_l           (vic_phi2_l),
  .vic_ba           (vic_ba),
  .reu_addr         (reu_addr),
  .reu_din          (reu_din),
  .reu_dout         (reu_dout),
  .reu_we           (reu_we),
  .reu_cen          (reu_cen || reu_wheld),
  .pk_addr          (lk_addr[3:0]),     // U13: the look (T12 §11 Q2: without clearing the status)
  .pk_dout          (pk_reu_dout),
  .reu_dma_addr     (reu_dma_addr),
  .reu_dma_we       (reu_dma_we),
  .reu_dma_active   (reu_dma_active),
  .reu_mem_addr     (reu_mem_addr),
  .reu_mem_din      (reu_mem_din),
  .reu_mem_dout     (reu_mem_dout),
  .reu_mem_we       (reu_mem_we),
  .reu_mem_valid    (reu_mem_valid),
  .reu_mem_ready    (reu_mem_ready),
  .reu_mem_rvalid   (reu_mem_rvalid),
  .ff00_trigger     (addr_a == 16'hff00),
  .reu_size         (reu_size),
  .irq              (reu_irq)
);

always @(*) begin
  reu_mem_cmd_addr  = {1'b0, reu_mem_addr[23:1]};     // 16-bit word address of the 16 MB
  reu_mem_cmd_we    = reu_mem_we;
  reu_mem_cmd_valid = reu_mem_valid;

  reu_mem_wdata     = {reu_mem_din, reu_mem_din};
  reu_mem_wdata_we  = reu_mem_addr[0] ? 2'b10 : 2'b01;
  reu_mem_rvalid    = reu_mem_rdata_valid;

  reu_mem_dout      = reu_mem_addr[0] ? reu_mem_rdata[15:8] : reu_mem_rdata[7:0];
  reu_mem_ready     = reu_mem_cmd_ready;
  if (vxw_req || vxw_rwait) begin                     // VIC-X's window has the port (the REU's DMA is not running then)
    reu_mem_cmd_addr  = {1'b0, vxw_a[23:1]};
    reu_mem_cmd_we    = vxw_we;
    reu_mem_cmd_valid = vxw_req;
    reu_mem_wdata     = {vxw_d, vxw_d};
    reu_mem_wdata_we  = vxw_a[0] ? 2'b10 : 2'b01;
    reu_mem_rvalid    = 1'b0;
    reu_mem_ready     = 1'b0;
  end
end

// ---------------------------------------------------------------------------
// c64_cartridge_0
// ---------------------------------------------------------------------------

wire [21:0] rom_cart_addr;
wire        rom_cart_enable;
reg         rom_cart_ready;
reg  [7:0]  rom_cart_dout;
wire        rom_cart_select;

wire [14:0] ram_cart_addr;
wire  [7:0] ram_cart_wdata;
wire        ram_cart_wdata_own;
wire        ram_cart_enable;
reg         ram_cart_we;
reg         ram_cart_ready;
reg  [7:0]  ram_cart_dout;
wire        ram_cart_select;

wire        cart_nmi;
wire        cart_irq;
wire        cart_freeze;
wire        cart_io2_we_valid;

wire        sdram_pending;

wire        int_cart_exrom, int_cart_game, int_cart_nmi, int_cart_irq, int_cart_io2_we_valid;
wire  [7:0] int_cart_dout;

c64_cartridge c64_cartridge_0 (
  .clk           (clk),
  .reset         (cpu_reset),
  .phi2_p        (vic_phi2_p && !vic_stall),
  .phi2_h        (vic_phi2_h),
  .phi2_n        (vic_phi2_n && !vic_stall),
  .sdram_pending (sdram_pending),
  .desc          (344'd0),       // icepi's own cartridge: no descriptor (the TRX64 board uses the external one)
  .flash_enable    (flash_enable),
  .flash_magic1    (flash_magic1),
  .flash_magic2    (flash_magic2),
  .flash_mask      (flash_mask),
  .flash_id_mfr    (flash_id_mfr),
  .flash_id_dev    (flash_id_dev),
  .flash_id_ofs    (flash_id_ofs),
  .flash_evt_0     (flash_evt_0),
  .flash_evt_pulse (flash_evt_pulse),
  .flash_ack       (flash_ack),
  .eeprom_written  (eeprom_written),
  .addr          (cart_addr),
  .din           (cart_din),
  .dout          (int_cart_dout),
  .we            (cart_we),
  .ba            (cart_ba),
  .exrom         (int_cart_exrom),
  .game          (int_cart_game),
  .freeze        (cart_freeze),
  .roml          (cart_roml),
  .romh          (cart_romh),
  .io1_cen       (cart_io1_cen),
  .io2_cen       (cart_io2_cen),
  .io2_we_valid  (int_cart_io2_we_valid),
  .nmi           (int_cart_nmi),
  .irq           (int_cart_irq),
  .rom_addr      (rom_cart_addr),
  .rom_enable    (rom_cart_enable),
  .rom_ready     (rom_cart_ready),
  .rom_dout      (rom_cart_dout),
  .rom_select    (rom_cart_select),
  .ram_addr      (ram_cart_addr),
  .ram_enable    (ram_cart_enable),
  .ram_we        (ram_cart_we),
  .ram_wdata     (ram_cart_wdata),
  .ram_wdata_own (ram_cart_wdata_own),
  .ram_ready     (ram_cart_ready),
  .ram_dout      (ram_cart_dout),
  .ram_select    (ram_cart_select)
);

// ---------------------------------------------------------------------------
// c64_bus_arbiter_0
// ---------------------------------------------------------------------------

wire [9:0]  ram_color_addr;
wire [3:0]  ram_color_din;
wire [3:0]  ram_color_dout;
wire        ram_color_select;
wire        ram_color_we;

wire [15:0] ram_addr;
reg  [7:0]  ram_dout;
wire [7:0]  ram_din;
wire        ram_we;
wire        ram_enable;
reg         ram_ready;
wire        ram_select;

wire [12:0] rom_basic_addr;
wire        rom_basic_enable;
reg         rom_basic_ready;
reg  [7:0]  rom_basic_dout;
wire        rom_basic_select;

wire [12:0] rom_kernal_addr;
wire        rom_kernal_enable;
reg         rom_kernal_ready;
reg  [7:0]  rom_kernal_dout;
wire        rom_kernal_select;

wire [11:0] rom_char_addr;
wire        rom_char_enable;
reg         rom_char_ready;
reg  [7:0]  rom_char_dout;
wire        rom_char_select;

wire        cart_game;
wire        cart_exrom;
wire        cart_io1_cen;
wire        cart_io2_cen;
wire        cart_roml;
wire        cart_romh;
wire  [7:0] cart_dout;
wire  [7:0] cart_din;
wire        cart_ba;
wire        cart_we;
wire [15:0] cart_addr;
reg         cart_present;

assign cart_exrom        = ext_cart_en ? ext_cart_exrom        : int_cart_exrom;
assign cart_game         = ext_cart_en ? ext_cart_game         : int_cart_game;
assign cart_dout         = ext_cart_en ? ext_cart_dout         : int_cart_dout;
assign cart_nmi          = ext_cart_en ? ext_cart_nmi          : int_cart_nmi;
assign cart_irq          = ext_cart_en ? ext_cart_irq          : int_cart_irq;
assign cart_io2_we_valid = ext_cart_en ? ext_cart_io2_we_valid : int_cart_io2_we_valid;

assign ext_cart_addr    = cart_addr;
assign ext_cart_din     = cart_din;
assign ext_cart_we      = cart_we;
assign ext_cart_roml    = cart_roml;
assign ext_cart_romh    = cart_romh;
assign ext_cart_io1_cen = cart_io1_cen;
assign ext_cart_io2_cen = cart_io2_cen;
assign ext_cart_phi2_p  = vic_phi2_p && !vic_stall;
assign ext_cart_phi2_h  = vic_phi2_h;
assign ext_cart_phi2_n  = vic_phi2_n && !vic_stall;
assign ext_cart_reset   = cpu_reset;
assign ext_cart_vic     = vic_write_ab;
assign ext_cart_vaddr   = rom_char_addr;
assign ext_cart_ba      = vic_ba;

reg         reu_present;

wire        roml_select;
wire        romh_select;

wire        vic_game;
wire        vic_exrom;
wire        vic_loram;
wire        vic_hiram;
wire        vic_charen;

c64_bus_arbiter c64_bus_arbiter_0 (
  .vic_clk_dot4x  (clk),
  .vic_reset      (vic_reset_req || rst),
  .vic_phi2_n     (vic_phi2_n && !vic_stall),
  .vic_ado        (vic_ado),
  .vic_ras        (vic_ras),
  .vic_cas        (vic_cas),
  .vic_cas_glitch (vic_cas_glitch),
  .vic_write_db   (vic_write_db),
  .vic_write_ab   (vic_write_ab),
  .vic_aec        (vic_aec),
  .vic_ba         (vic_ba),
  .vic_we         (vic_we),
  .vic_adi        (vic_adi),
  .vic_dbi        (vic_dbi),
  .vic_dbo        (vic_dbo),
  .vic_dbh        (vic_dbh),
  .vic_cen        (vic_cen),
  .vx_cs          (vx_cs),
  .vx_addr        (vx_addr),
  .vx_we          (vx_bwe),
  .vx_wdata       (vx_wdata),
  .vx_claim       (vx_claim),
  .vx_dout        (vx_dout),
  .vx_win         (vx_wcpu),
  .vx_win_data    (vxw_data),

  .cpu_reset (cpu_reset),
  .cpu_addr  (addr_a),
  .cpu_din   (cpu_din),
  .cpu_dout  (ext_dma_cyc ? ext_dma_d : dout_a),
  .cpu_pout  (pout_a),
  .cpu_pin   (cpu_pin),
  .cpu_we    (we_a),
  .cpu_port_wr (we_a && addr_a[15:1] == 15'd0 && !ext_dma_cyc),
  .cpu_pc    (cpu_pc),
  .cpu_irq   (cpu_irq),
  .cpu_nmi   (cpu_nmi),

  .ram_color_addr   (ram_color_addr),
  .ram_color_din    (ram_color_din),
  .ram_color_dout   (ram_color_dout),
  .ram_color_select (ram_color_select),
  .ram_color_we     (ram_color_we),

  .ram_addr   (ram_addr),
  .ram_dout   (ram_dout),
  .ram_din    (ram_din),
  .ram_we     (ram_we),
  .ram_enable (ram_enable),
  .ram_ready  (ram_ready),
  .ram_select (ram_select),

  .rom_basic_addr   (rom_basic_addr),
  .rom_basic_enable (rom_basic_enable),
  .rom_basic_ready  (rom_basic_ready),
  .rom_basic_dout   (rom_basic_dout),
  .rom_basic_select (rom_basic_select),

  .rom_kernal_addr   (rom_kernal_addr),
  .rom_kernal_enable (rom_kernal_enable),
  .rom_kernal_ready  (rom_kernal_ready),
  .rom_kernal_dout   (rom_kernal_dout),
  .rom_kernal_select (rom_kernal_select),

  .rom_char_addr   (rom_char_addr),
  .rom_char_enable (rom_char_enable),
  .rom_char_ready  (rom_char_ready),
  .rom_char_dout   (rom_char_dout),
  .rom_char_select (rom_char_select),

  .sid_addr (sid_addr),
  .sid_dout (sid_dout),
  .sid_din  (sid_din),
  .sid_cen  (sid_cen),
  .sid_we   (sid_we),
  .sid_hit  (sid_hit),

  .cia1_addr (cia1_addr_a),
  .cia1_dout (cia1_dout),
  .cia1_din  (cia1_din_a),
  .cia1_cen  (cia1_cen_a),
  .cia1_we   (cia1_we_a),

  .cia2_addr   (cia2_addr_a),
  .cia2_dout   (cia2_dout),
  .cia2_din    (cia2_din_a),
  .cia2_cen    (cia2_cen_a),
  .cia2_we     (cia2_we_a),
  .cia2_pa_in  (cia2_pa_in),
  .cia2_pa_out (cia2_pa_out),
  .cia2_ddra   (cia2_ddra),
  .cia2_pb_in  (cia2_pb_in),
  .cia2_pb_out (cia2_pb_out),
  .cia2_ddrb   (cia2_ddrb),
  .cia2_flag_n (cia2_flag_n),
  .cia2_pc_n   (cia2_pc_n),

  .reu_addr (reu_addr),
  .reu_din  (reu_din),
  .reu_dout (ext_dma_cyc && ext_dma_w ? ext_dma_d : reu_dout),
  .reu_we   (reu_we),
  .reu_cen  (reu_cen),

  .reu_dma_addr   (ext_dma_cyc ? ext_dma_a : reu_dma_addr),
  .reu_dma_we     (ext_dma_cyc ? ext_dma_w : reu_dma_we),
  .reu_dma_active (reu_dma_active || ext_dma_cyc),

  .reu_present (reu_present),

  .cart_present      (cart_present || ext_ultimax),
  .cart_game         (cart_game && !ext_ultimax),
  .cart_exrom        (cart_exrom || ext_ultimax),
  .cart_io_present   (cart_present),
  .cart_io_game      (cart_game),
  .cart_io_exrom     (cart_exrom),
  .cart_io1_cen      (cart_io1_cen),
  .cart_io2_cen      (cart_io2_cen),
  .sock_en           (sock_en),
  .sock_base         (sock_base),
  .sock_mask         (sock_mask),
  .sock_sel          (ext_cart_sock),
  .sock_we           (ext_cart_sock_we),
  .cart_io2_we_valid (cart_io2_we_valid),
  .cart_roml         (cart_roml),
  .cart_romh         (cart_romh),
  .cart_dout         (cart_dout),
  .cart_din          (cart_din),
  .cart_ba           (cart_ba),
  .cart_we           (cart_we),
  .cart_addr         (cart_addr),

  .roml_select (roml_select),
  .romh_select (romh_select),
  .force_sel   (ext_dma_cyc && !ext_dma_w ? ext_dma_f : 2'b00),

  .io_ext_sel  (io_ext_sel),
  .io_ext_we   (ext_io_we),
  .io_dbg_sel  (io_dbg_sel),
  .io_ext_oe   (ext_io_oe),
  .io_ext_dout (ext_io_dout),
  .tr_oe       (tr_oe),
  .tr_dout     (tr_dout),
  .lk_addr     (lk_addr),
  .lk_dev      (lk_dev),
  .lk_sock     (lk_sock),
  .lk_xsel     (lk_xsel),
  .lk_last     (lk_last),

  .cass_sense_n (tape_cass_sense_n),
  .cass_motor_n (tape_cass_motor_n),

  .game   (vic_game),
  .exrom  (vic_exrom),
  .loram  (vic_loram),
  .hiram  (vic_hiram),
  .charen (vic_charen),

  .sdram_pending (sdram_pending),

  .iec_data_out (iec_data_out),
  .iec_clk_out  (iec_clk_out),
  .iec_atn_out  (iec_atn_out),
  .cia2_iec_lines (cia2_iec_lines),
  .iec_data_in  (iec_data_in),
  .iec_clk_in   (iec_clk_in),
  .iec_atn_in   (iec_atn_in),

  .c1541_iec_atn_out  (c1541_iec_atn_out),
  .c1541_iec_data_out (c1541_iec_data_out),
  .c1541_iec_clk_out  (c1541_iec_clk_out),
  .c1541_iec_data_in  (c1541_iec_data_in),
  .c1541_iec_clk_in   (c1541_iec_clk_in),

  .c1541_par_data_in  (c1541_par_data_in),
  .c1541_par_stb_in   (c1541_par_stb_in),
  .c1541_par_data_out (c1541_par_data_out),
  .c1541_par_stb_out  (c1541_par_stb_out),

  .va_delay              (flags[5]),
  .iec_master_disconnect (flags[14])
);

assign sb_cart = {cart_present, cart_exrom, cart_game};

// ---------------------------------------------------------------------------
// the turbo engine (T29)
// ---------------------------------------------------------------------------

wire       lk_tr_hit;                   // U13: the turbo registers' read view for the look
wire [7:0] lk_tr_d;
`ifdef TRX_VICX
localparam VX_TURBO = 1;
`else
localparam VX_TURBO = 0;
`endif
c64_turbo #(.HOLD(TURBO_HOLD), .VICX(VX_TURBO)) turbo (
  .clk(clk), .clk2x(clk2x), .rst(rst),
  .gate_ce(gate_ce), .run2(run2), .g_edge(g_edge),
  .phi2_l(vic_phi2_l), .phi2_n(vic_phi2_n && !vic_stall),
  .vic_ba(vic_ba), .cpu_rdy(turbo_rdy), .reu_dma_active(reu_dma_active || ext_dma_cyc), .ext_halt(vx_hold), .ext_keep(vx_twr),
  .cpu_reset(cpu_reset), .inhibit(turbo_inhibit || cpu_pause_req || cpu_paused),
  .game(vic_game), .exrom(vic_exrom), .pout3(cpu_pout3_q),
  .vic_d011(sb_vic[17*8 +: 8]), .vic_d012(sb_vic[18*8 +: 8]),
  .vic_regs(sb_vic[383:0]), .cia1_regs(sb_cia1), .cia2_regs(sb_cia2),
  .cpu_addr(cpu_addr), .cpu_we(cpu_we), .cpu_dout(cpu_dout), .cpu_dout_early(dout_early), .cpu_dout_late(dout_late),
  .t_mode(t_mode), .t_ce(t_ce), .t_sel(t_sel), .t_din(t_din), .din_r(din_r_o), .skip_pl(skip_pl),
  .st_ld(st_ld), .st_park(st_park), .st_post(st_post), .st_vx(st_vx), .pk_ok(pk_ok),
  .ps_v(sid_ps_v), .ps_a(sid_ps_a), .ps_d(sid_ps_d), .sid_fhit(sid_fhit), .sid_frd(sid_frd), .sid_full(sid_f_full), .sid_empty(sid_f_empty), .sid_quiet(sid_f_quiet),
  .cq_tgl(cq_tgl), .cq_we(cq_we), .cq_a(cq_a), .cq_d(cq_d), .cq_ack(cq_done), .cq_q(color_q_a),
  .addr_a(addr_a), .we_a(we_a), .dout_a(dout_a),
  .nw_sel(!vic_cen && vic_we && !reu_dma_active && !ext_dma_cyc),
  .tr_oe(tr_oe), .tr_dout(tr_dout), .lk_a(lk_addr), .lk_hit(lk_tr_hit), .lk_dout(lk_tr_d),
  .tb_addr(tb_addr), .tb_raddr(tb_raddr), .tb_we(tb_we), .tb_wdata(tb_wdata),
  .tb_ram_lo(tb_ram_lo), .tb_ram_hi(tb_ram_hi), .tb_rom_lo(tb_rom_lo), .tb_rom_hi(tb_rom_hi), .tb_took(tb_took),
  .fw_we(fw_we), .fw_a(fw_a), .fw_d(fw_d),
  .cfg_en(tcfg_en), .cfg_prefer(tcfg_prefer), .cfg_upd_tgl(tcfg_upd_tgl),
  .stat(turbo_stat), .st_w1(turbo_w1), .st_w2(turbo_w2), .st_pack(turbo_pack),
  .ld_en(turbo_ld), .ld_pack(turbo_ld_pack),
  .ran_clr(turbo_ran_clr),
  .iec_lines(cia2_iec_lines)
);
assign turbo_on = t_mode;

// ---------------------------------------------------------------------------
// U13: the monitor's look. The byte a CPU read of lk_addr with I/O mapped returns now, from the devices in here, in
// the arbiter's priority (c64_bus_arbiter.v: the colour RAM before the I/O mux, then turbo registers, VIC, socket, SID,
// CIA 1, CIA 2, REU, cartridge; the socket, the cartridge and our own responder are c64_core's). The device codes are
// io_decode()'s. No strobe, no bus cycle: each read view is the device's own (sb_regs, pk_dout, the look ports).
// ---------------------------------------------------------------------------
always @(*) begin
  lk_data = lk_last;                    // the open bus
  lk_open = 1'b1;
  lk_na   = 1'b0;
  case (lk_dev)
  4'd1: begin                           // VIC: the turbo registers first, then the read case's bytes ($2F-$3F $FF)
    lk_open = 1'b0;
    lk_data = lk_tr_hit ? lk_tr_d : lk_addr[5:0] < 6'd48 ? sb_vic[lk_addr[5:0] * 8 +: 8] : 8'hFF;
  end
  4'd2: begin                           // SID: an UltiSID that answers, else the open bus
    lk_na = lk_sid_na;
    if (lk_sid_hit) begin
      lk_open = 1'b0;
      lk_data = lk_sid_d;
    end
  end
  4'd3: lk_data = {lk_last[7:4], 4'h0}; // colour RAM: the high nibble is the open bus, dma_win reads the low one
  4'd4: begin lk_open = 1'b0; lk_data = sb_cia1[(4'd15 - lk_addr[3:0]) * 8 +: 8]; end
  4'd5: begin lk_open = 1'b0; lk_data = sb_cia2[(4'd15 - lk_addr[3:0]) * 8 +: 8]; end
  4'd8: begin lk_open = 1'b0; lk_data = pk_reu_dout; end   // the REU's registers without clearing the status
  default: ;                            // nothing here, or the cartridge (c64_core)
  endcase
end

always @(posedge clk) begin
  if (cpu_reset) begin
    cart_present <= flags[11];
    c1541_ext_en <= flags[13];
  end
end

// REU enable (the app's REU_ENABLE, flags[12]): live as on Gideon's core, held while the REU moves data
always @(posedge clk) begin
  if (cpu_reset || !reu_dma_active)
    reu_present <= flags[12];
end

// ---------------------------------------------------------------------------
// c64_ram_color_0
// ---------------------------------------------------------------------------

// c64_ram's behaviour on port A (enable, read-or-write), plus a second
// port on cram_clk for the state bus and the freeze responder (one block RAM)
// Port A is read-first (its output register also takes the old nibble of a
// write, for the write log); ram_color_dout keeps the last read as before.
(* ram_style = "block" *) reg [3:0] color_mem [0:1023];
reg [3:0] color_q_a;
reg [3:0] color_hold = 4'd0;
reg       color_rd_a = 1'b1;
// T29: the turbo CPU's colour RAM access (c64_turbo.v, cq_*) uses this port in every clock the bus and the VIC
// leave free (they take it at sdram_pending, twice per PHI2 cycle); one request at a time, a toggle each way. A turbo
// access leaves color_rd_a low, so ram_color_dout stays what the VIC read (color_hold follows it every clock);
// the turbo read takes color_q_a itself.
wire        cq_tgl, cq_we;
wire  [9:0] cq_a;
wire  [3:0] cq_d;
reg         cq_done = 1'b0;
wire        col_bus = ram_color_select && sdram_pending;
wire        col_t   = (cq_tgl != cq_done) && !col_bus;
wire  [9:0] col_a   = col_bus ? ram_color_addr : cq_a;
wire        col_w   = col_bus ? ram_color_we : cq_we;
wire  [3:0] col_d   = col_bus ? ram_color_din : cq_d;
always @(posedge clk)
  if (col_bus || col_t) begin  // not needed but saves power
    if (col_w)
      color_mem[col_a] <= col_d;
    color_q_a  <= color_mem[col_a];
    color_rd_a <= col_bus ? !ram_color_we : 1'b0;
    if (!col_bus) cq_done <= cq_tgl;
  end
always @(posedge clk) color_hold <= ram_color_dout;
assign ram_color_dout = color_rd_a ? color_q_a : color_hold;
assign cram_tap_we    = ram_color_select && sdram_pending && ram_color_we;
assign cram_tap_addr  = ram_color_addr;
assign cram_tap_din   = ram_color_din;
assign cram_tap_old   = color_q_a;

always @(posedge cram_clk) begin
  if (cram_we)
    color_mem[cram_addr] <= cram_wdata;
  cram_rdata <= color_mem[cram_addr];
end

// ---------------------------------------------------------------------------
// Reset logic
// ---------------------------------------------------------------------------

reg cpu_reset_i = 1'b1;
reg cpu_reset_pending = 1'b1;

always @(posedge clk) begin
  if (rst)
    cpu_reset_pending <= 1'b1;
  else if (cpu_reset_req)
    cpu_reset_pending <= 1'b1;
  else if (vic_phi2_n)
    cpu_reset_pending <= 1'b0;
end

always @(posedge clk) begin
  if (rst)
    cpu_reset_i <= 1'b1;
  else if (vic_phi2_n)
    cpu_reset_i <= cpu_reset_pending;
end

assign cpu_reset = cpu_reset_i || (vic_cpu_reset && !vic_trst_mask) || rst;

// ---------------------------------------------------------------------------
// IRQ / NMI logic
// ---------------------------------------------------------------------------

assign cpu_irq = cia1_irq | vic_irq | (reu_irq && reu_present) | (cart_irq && cart_present) | ext_io_irq;
assign cpu_nmi = cia2_irq | kbd_restore_toggle | (cart_nmi && cart_present) | ext_restore;

// Board keyboard matrix: a key at (col, row) connects PA[col] and PB[row], so a
// line driven low on one side pulls the other side low through it.
wire [7:0] cia1_pa_low = cia1_ddra & ~cia1_pa_out;
wire [7:0] cia1_pb_low = cia1_ddrb & ~cia1_pb_out;
reg  [7:0] ext_pa_pull, ext_pb_pull;
integer ek_c, ek_r;
always @(*) begin
  ext_pa_pull = 8'h00;
  ext_pb_pull = 8'h00;
  for (ek_c = 0; ek_c < 8; ek_c = ek_c + 1)
    for (ek_r = 0; ek_r < 8; ek_r = ek_r + 1)
      if (ext_keys[ek_c*8 + ek_r]) begin
        if (cia1_pa_low[ek_c]) ext_pb_pull[ek_r] = 1'b1;
        if (cia1_pb_low[ek_r]) ext_pa_pull[ek_c] = 1'b1;
      end
end
assign cia1_pa_in = kbd_pa_in & ~ext_pa_pull;
assign cia1_pb_in = kbd_pb_in & ~ext_pb_pull;

// ---------------------------------------------------------------------------
// Action Replay freeze
// ---------------------------------------------------------------------------

assign cart_freeze = kbd_freeze_pulse;

assign ext_io2_wr  = !cart_io2_cen && cart_we && vic_phi2_h;
assign ext_io_addr = cart_addr[7:0];
assign ext_io_data = cart_din;

// ---------------------------------------------------------------------------
// RAM / ROM to SDRAM mapping
// ---------------------------------------------------------------------------

reg [21:0] mem_addr;
reg        mem_raddr_lsb;

always @(*) begin
  ram_ready        = 0;
  rom_char_ready   = 0;
  rom_kernal_ready = 0;
  rom_basic_ready  = 0;
  rom_cart_ready     = 0;
  ram_cart_ready     = 0;

  mem_addr = 0;

  mem_cmd_valid = 0;
  mem_cmd_we    = 0;

  mem_wdata     = {ram_din, ram_din};
  mem_wdata_we  = ram_addr[0] ? 2'b10 : 2'b01;

  if (ram_select) begin
    mem_cmd_valid = ram_enable;
    mem_cmd_we    = ram_we;
    mem_addr      = {6'b000000, ram_addr};
    ram_ready     = mem_cmd_ready;

  end else if (rom_char_select) begin
    mem_cmd_valid  = rom_char_enable;
    mem_addr       = {6'b000001, 3'b000, 1'b0, rom_char_addr};
    rom_char_ready = mem_cmd_ready;

  end else if (rom_kernal_select) begin
    mem_cmd_valid    = rom_kernal_enable;
    mem_addr         = {6'b000001, 3'b001, rom_kernal_addr};
    rom_kernal_ready = mem_cmd_ready;

  end else if (rom_basic_select) begin
    mem_cmd_valid   = rom_basic_enable;
    mem_addr        = {6'b000001, 3'b010, rom_basic_addr};
    rom_basic_ready = mem_cmd_ready;

  end else if (rom_cart_select) begin
    mem_cmd_valid  = rom_cart_enable;
    mem_addr       = {1'b1, rom_cart_addr[20:0]};
    rom_cart_ready = mem_cmd_ready;

  end else if (ram_cart_select) begin
    mem_cmd_valid  = ram_cart_enable;
    mem_cmd_we     = ram_cart_we;
    mem_addr       = {6'b000001, 1'b1, ram_cart_addr};
    ram_cart_ready = mem_cmd_ready;
    mem_wdata_we   = ram_cart_addr[0] ? 2'b10 : 2'b01;
    // GMod2 EEPROM writes are not the CPU's store; everything else keeps
    // ram_din, which leaves the data bus (and the SDRAM read data) out
    if (ram_cart_wdata_own)
      mem_wdata    = {ram_cart_wdata, ram_cart_wdata};
  end

  mem_cmd_addr = {SDRAM_BANK, 1'b0, mem_addr[21:1]};

  ram_dout        = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
  rom_char_dout   = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
  rom_kernal_dout = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
  rom_basic_dout  = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
  rom_cart_dout   = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
  ram_cart_dout   = mem_raddr_lsb ? mem_rdata[15:8] : mem_rdata[7:0];
end

wire mem_rdata_valid_combined;

reg mem_rdata_valid_r = 1'b1;

always @(posedge clk) begin
  if (cpu_reset)
    mem_rdata_valid_r <= 1'b1;
  else if (mem_rdata_valid)
    mem_rdata_valid_r <= 1'b1;
  else if (mem_cmd_valid && mem_cmd_ready && !mem_cmd_we) begin
    mem_rdata_valid_r <= 0;
    mem_raddr_lsb     <= mem_addr[0];
  end
end

assign mem_rdata_valid_combined = mem_rdata_valid || mem_rdata_valid_r;

assign vic_stall = !mem_rdata_valid_combined && (vic_phi2_n || vic_phi2_p);

// ---------------------------------------------------------------------------
// Other
// ---------------------------------------------------------------------------

reg [2:0] led_dim_counter;
reg [4:0] leds_r;

always @(posedge clk) begin
  if (rst) begin
    led_dim_counter <= 0;
    leds_r          <= 5'b0;

  end else if (vic_phi2_p) begin
    led_dim_counter <= led_dim_counter + 1;
    leds_r          <= 5'b0;

    if (led_dim_counter == 0) begin
      leds_r <= {usb_connected[0] || usb_connected[1], tape_act, c1541_led,
        cpu_paused || reu_dma_active, !cpu_reset && !vic_reset_req};
    end
  end
end

always @(posedge clk) begin
  if (rst)
    cpu_paused <= 1'b0;
  else if (vic_phi2_n && !we_a)
    cpu_paused <= cpu_pause_req;
end

assign leds = leds_r;

// ---------------------------------------------------------------------------
// DMA for the Ultimate app: the REU's way onto the bus (address at phi2_p with
// BA high, data at phi2_n), for one byte, while the CPU is paused
// ---------------------------------------------------------------------------

always @(posedge clk) begin
  ext_dma_done <= 1'b0;
  if (ext_dma_req) begin
    ext_dma_pend <= 1'b1;
    ext_dma_a    <= ext_dma_addr;
    ext_dma_f    <= ext_dma_force;
    ext_dma_w    <= ext_dma_we;
    ext_dma_d    <= ext_dma_wdata;
  end
  // G06: only in a CPU read cycle (RDY holds those): a CPU write goes on in its own phi2 and
  // must not lose the bus to the DMA byte; cpu_paused alone is latched a cycle before RDY acts
  if (ext_dma_pend && !ext_dma_cyc && cpu_paused && !cpu_we && !reu_dma_active && vic_ba &&
      vic_phi2_p && !vic_stall)
    ext_dma_cyc <= 1'b1;
  if (ext_dma_cyc && vic_phi2_n && !vic_stall) begin
    ext_dma_cyc   <= 1'b0;
    ext_dma_pend  <= 1'b0;
    ext_dma_rdata <= cpu_din;
    ext_dma_done  <= 1'b1;
  end
  if (rst) begin
    ext_dma_pend <= 1'b0;
    ext_dma_cyc  <= 1'b0;
  end
end

assign ext_dma_busy = ext_dma_pend && !(ext_dma_cyc && vic_phi2_n && !vic_stall);

endmodule
`default_nettype wire
// vim:ts=2 sw=2 tw=120 et
