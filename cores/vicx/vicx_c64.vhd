-- SPDX-License-Identifier: GPL-3.0-or-later
-- VIC-X in the TRX64 C64 (cores/icepi/c64_top.v): the block of github.com/NebulaSleuth/VIC-X (hdl/, branch main, v1) behind ports a
-- Verilog module can connect (no array port, integer generics). This file only renames; the glue (bus strobes, line and frame
-- strobes, the window flag) is in c64_top.v.
-- EXT = 0: VRAM is block RAM inside the block (2^VRAM_BITS bytes). EXT = 1: VRAM is reached through the vx_* port (vicx_mem.v, the DDR2),
-- 128 KB with VRAM_BITS 17; with FEAT bit 3 the DMA engine and the blitter's operations (BLIT) are in, and the port also reaches
-- C64 RAM and XRAM (the REU's memory, xram_mb MB). With FEAT bit 4 the XRAM windows: bus_addr is the CPU's address, win_hit says a
-- window takes it and win_addr where in XRAM (c64_top.v makes the access).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.vicx_pkg.all;

entity vicx_c64 is
    generic (
        VRAM_BITS : integer := 17;
        EXT       : integer := 1;
        SPR       : integer := 64;
        SPRLINE   : integer := 16;
        FEAT      : integer := 7;             -- CAP_FEAT: tile layers, bitmap layers, sprites (+8: DMA engine, +16: XRAM windows)
        BLIT      : integer := 0;             -- CAP_BLIT: the blitter's optional operations
        FEAT2     : integer := 0;             -- CAP_FEAT2: the v2 features (X1-X8)
        LSHARED   : integer := 0              -- 1: both layers from the shared engine (vicx_layers.vhd)
    );
    port (
        clk         : in  std_logic;
        reset       : in  std_logic;
        vic_cs      : in  std_logic;
        cpu_addr    : in  std_logic_vector(9 downto 0);
        cpu_din     : in  std_logic_vector(7 downto 0);
        cpu_wr      : in  std_logic;
        cpu_rd      : in  std_logic;
        claim       : out std_logic;
        cpu_dout    : out std_logic_vector(7 downto 0);
        irq         : out std_logic;
        xram_mb     : in  std_logic_vector(7 downto 0);
        cpu_halt    : out std_logic;
        stock_rgb   : in  std_logic_vector(383 downto 0);    -- entry n in bits 24n+23..24n
        frame_start : in  std_logic;
        line_start  : in  std_logic;
        vic_idx     : in  std_logic_vector(3 downto 0);
        pix_ce      : in  std_logic;
        raster_y    : in  std_logic_vector(8 downto 0);
        vic_bg      : in  std_logic;
        vic_win     : in  std_logic;
        vic_border  : in  std_logic;
        rgb_out     : out std_logic_vector(23 downto 0);
        lay_late    : out std_logic;
        vic_nobadl  : out std_logic;                         -- v2 (X8): no badlines on this line
        vic_hidegfx : out std_logic;                         -- ... and the VIC-II's graphics drawn as background
        vx_req      : out std_logic;
        vx_we       : out std_logic;
        vx_addr     : out std_logic_vector(24 downto 0);
        vx_din      : out std_logic_vector(15 downto 0);
        vx_be       : out std_logic_vector(1 downto 0);
        vx_ack      : in  std_logic;
        vx_rdata    : in  std_logic_vector(63 downto 0);
        vx_rvalid   : in  std_logic;
        vx_miss     : out std_logic;
        port_rdy    : out std_logic_vector(1 downto 0);     -- a read of P0_DATA (bit 0) / P1_DATA (bit 1) finds its byte
        bus_addr    : in  std_logic_vector(15 downto 0);
        win_hit     : out std_logic;
        win_addr    : out std_logic_vector(24 downto 0)
    );
end entity;

architecture rtl of vicx_c64 is
    signal stock : rgb_array;
    signal vic_rgb : std_logic_vector(23 downto 0);
begin
    g : for i in 0 to 15 generate
        stock(i) <= stock_rgb(24 * i + 23 downto 24 * i);
    end generate;
    vic_rgb <= stock(to_integer(unsigned(vic_idx)));

    u_vicx : entity work.vicx
        generic map (VRAM_BITS => VRAM_BITS, CAP_SPR => SPR, CAP_SPRLINE => SPRLINE,
                     CAP_FEAT => std_logic_vector(to_unsigned(FEAT, 8)), CAP_BLIT => std_logic_vector(to_unsigned(BLIT, 8)),
                     CAP_FEAT2 => std_logic_vector(to_unsigned(FEAT2, 8)), EXT_VRAM => EXT /= 0, LAYER_SHARED => LSHARED /= 0)
        port map (clk => clk, reset => reset,
                  vic_cs => vic_cs, cpu_addr => cpu_addr, cpu_din => cpu_din, cpu_wr => cpu_wr, cpu_rd => cpu_rd,
                  claim => claim, cpu_dout => cpu_dout, irq => irq,
                  xram_mb => xram_mb, stock_rgb => stock,
                  frame_start => frame_start, line_start => line_start, vic_idx => vic_idx, vic_rgb => vic_rgb, pix_ce => pix_ce,
                  raster_y => raster_y, vic_bg => vic_bg, vic_win => vic_win, vic_border => vic_border,
                  rgb_out => rgb_out, lay_late => lay_late,
                  vic_nobadl => vic_nobadl, vic_hidegfx => vic_hidegfx,
                  kw_unlocked => open, kw_irq_flag => open, kw_irq_en => open, vic_bank => "00", dma_pend => open,
                  vx_req => vx_req, vx_we => vx_we, vx_addr => vx_addr, vx_din => vx_din, vx_be => vx_be,
                  vx_ack => vx_ack, vx_rdata => vx_rdata, vx_rvalid => vx_rvalid, vx_miss => vx_miss, port_rdy => port_rdy, cpu_halt => cpu_halt,
                  bus_addr => bus_addr, win_hit => win_hit, win_addr => win_addr);
end architecture;
