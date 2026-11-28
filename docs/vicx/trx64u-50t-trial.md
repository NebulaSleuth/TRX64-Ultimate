# VIC-X on the XC7A50T: area trial in a stripped C64

Date: 2026-11-26. Kept in the VIC-X repository until 2026-11-27, then moved here. Follows `trx64u-port.md` (2026-11-23), which was arithmetic only and concluded "realistically not on
the 50T with full VIC-X". This note replaces that conclusion with measured builds.

Context: [discussion 113](https://github.com/Jondalar/TRX64U-MultiCore/discussions/113) and
[issue 149](https://github.com/Jondalar/TRX64U-MultiCore/issues/149) ("a fork of trx64, reduced to the max to see which
version of VIC-X reaches a successful placement"; spec T263, not in the repository yet).

## 1. Result

Placed and routed on `xc7a50tfgg484-1`, Vivado 2026.2, all constraints of their flat build, no bitstream written:

| Build | LUT (of 32,600) | Slices | Block RAM (of 75) | DSP | WNS | Routed |
|---|---|---|---|---|---|---|
| Stripped C64 + VIC-X layers + sprites 64/16, no DMA | 28,782 (88.3 %) | 99.8 % | 61 | 37 | +0.271 ns | yes, 0 errors |
| Stripped C64 without drive and A/V encoder + **full VIC-X** | 29,003 (89.0 %) | 100 % | 67 | 34 | +0.042 ns | yes, 0 errors |
| Stripped C64 + full VIC-X, nothing else cut | 32,957 after opt (101.1 %) | | 67.5 | 42 | | no: placer refuses (UTLZ-1) |
| Stripped C64 without A/V encoder and tone presets (drive kept) + full VIC-X | 32,369 after opt (99.3 %) | | 67.5 | 32 | | no: placement fails, 6,705 slices needed, 6,329 free (Place 30-487) |
| Same, sprites 64/16 (drive kept) | 31,479 after opt (96.6 %) | | 61.5 | 32 | | no: placement fails, 6,425 slices needed, 6,317 free |
| **Package A**: same, sprites 64/16, C64 RAM as plain block RAM (drive kept) | 29,221 (89.6 %) | 99.99 % | 53 | 32 | +0.068 ns | yes, 0 errors |
| **v1 (`main`)** full VIC-X 128/32, drive kept, A/V and tone cut, C64 RAM as plain block RAM | 29,493 (90.5 %) | 100 % | 59 | 31 | +0.003 ns | yes, 0 errors; the first placement missed timing by 0.120 ns, the second pass met it |
| **v1 (`main`) sprites 64/16**, drive kept, A/V and tone cut, C64 RAM as plain block RAM | 28,583 (87.7 %) | 99.99 % | 53 | 31 | +0.141 ns | yes, 0 errors, first pass |
| Same, C64 RAM left in the DDR2 mirror | 29,637 (90.9 %) | 100 % | 61.5 | 31 | +0.042 ns | yes, 0 errors, first pass |

Synthesis only (before optimisation; a routed build comes out 6-7 % lower):

| Build | LUT | Block RAM | VIC-X block alone |
|---|---|---|---|
| Stripped C64, no VIC-X | 22,867 (70.1 %) | 52.5 | |
| + layers only | 29,172 (89.5 %) | 57 | 6,221 |
| + layers + sprites 64/16, no DMA | 30,728 (94.3 %) | 61 | 7,777 |
| + everything, sprites 64/16 | 32,787 (100.6 %) | 61.5 | 9,838 |
| + everything (128/32) | 33,656 (103.2 %) | 67.5 | 10,722 |

So:

- **VIC-X without DMA fits a stripped C64 that still has its drive.** This is the safe target.
- **Full VIC-X fits only if about 2,500 LUT more go**, and then with no room left (every slice used, 0.04 ns slack).
  In the trial that was the internal drive (2,116) and the S-Video/composite encoder (374).
- All three routed builds are above the 85-87 % their own notes give as the routing ceiling. They routed here, but **the
  trial does not include the glue a real port needs** (§3), so none has real margin yet. §4 lists what else can go.

**VIC-X v1.** The `main` branch's block is 10,234 LUT in this design after synthesis. Full v1 with nothing else cut
is 33,185 LUT after synthesis (101.8 %), so it needs cuts.

**Chosen target for the 50T (2026-11-26): v1 with sprites 64/16.** With package A's cuts it
routes at 28,583 LUT (87.7 %), 22 block RAM tiles free, +0.141 ns on the first pass: the lowest of all the full-featured
builds and the first near their 85-87 % ceiling, but the slices are still all in use, so the glue of §3 is not paid
for yet. Without the RAM change it also routes, at 90.9 % and with 13.5 tiles free.

## 2. What was built

A second clone, `TRX64U-MultiCore-vicx` (branch `vicx-trial`, upstream `d67fdf9`), with one new folder,
`cores/c64vicx/trial/`. Nothing of theirs is edited. It follows their own method for the SuperCPU core
(`cores/c64scpu/trial`, T182 step 1): read the flat build script as text, patch it, source it.

**Base: MultiCore's flat C64, not trx64.** `cores/c64scpu/mono` with `C64SCPU_CPU6510` is the only ready-made flat
plain C64 in MultiCore. trx64 itself is built in TRX64-Ultimate (`designs/c64_basic`) and has almost no switches.
The base as built:

- In: 6510, VIC-II (kawari), two CIAs, one reDIP SID (1,723 LUT), cartridge logic and the real expansion port,
  Gideon's drive (1541/1581), the RISC-V with USB and the WiFi UART, HDMI, the pixel layer for the menu.
- Off by their switches: REU, second SID, sockets' audio, cassette, Ethernet (`NO_NET`), JTAG debug master, the menu
  overlay (stubbed, as their C128 and SuperCPU cores do).
- Never in this base: Timewarp, monitor, Freeze, turbo, sampler, UDP streams, UCI, the 8-SID path.
- Differs from trx64: C64 RAM is in DDR2 behind a block-RAM mirror (`c64scpu_ramd`: 1,037 LUT, 24.5 tiles; trx64's
  plain block RAM is 16 tiles and about 150 LUT), and there is an analogue video encoder trx64 does not have.

**VIC-X**: `hdl/` of the VIC-X repository, a development tree newer than `main`, `EXT_VRAM => true`, the four builds of
`hdl/vivado_xc7.sh`. `vicx_trial.vhd` instantiates it inside layer 2 on the C64's clock. Every input is a register fed
from an LFSR (pixel enable, line, frame and PHI2 strobes at their real periods), every output is folded into 32
flip-flops that must stay. The stub costs 84 LUT.

Run it (Git Bash, about 10 minutes a routed build with 12 threads):

    sh cores/c64vicx/trial/run_trial.sh <name> <none|full|full64|nodma64|layers> <synth|place|route>
    CUT="drive avout" sh cores/c64vicx/trial/run_trial.sh full_cut_r full route     # CUT takes drive, avout, tone, ramd

Reports of every run are in `cores/c64vicx/trial/reports/`.

## 3. What the trial does not show

1. **VIC-X is not connected.** Still to come, and to pay for:
   - VIC-II flags from kawari (background, window, border) and the bus glue: small, a few hundred LUT.
   - The `vx_*` adapter to DDR2. VRAM (128 KB = 32 tiles) cannot be block RAM on the 50T, so the layer and sprite
     fetch needs 16-byte words or several reads in flight (`trx64u-port.md` §2.5, §3). This is VIC-X work.
   - Video out: the scaler's line ring is 4 bits wide (4 tiles). A 9-bit index is about +4 tiles, RGB565 +8 to +10.
     The full build has 8 tiles free, the no-DMA build 14.
   - My estimate for all of it: 800-1,500 LUT. Not measured.
2. **A routed trial is not a working core.** Timing of the real connections (VIC-II flags into the compositor, the DDR2
   adapter) is not in it.
3. **Vivado 2026.2 here, 2024.1 in their CI.** Their SuperCPU step 1 (same base plus REU, sockets' audio and Ethernet)
   routed at 21,958 LUT in 2024.1; this base synthesises to 22,867 in 2026.2 with less in it, because the host has
   grown since. A run in their container would settle the difference.
4. **VIC-X in context is larger than VIC-X's README says**: 10,389 LUT routed here against 9,550 alone on 2026-11-20. Development
   since then accounts for some of it; I did not split it.

## 4. Where more room can come from

Measured in the base's hierarchy report (`reports/base/utilization_hier_synth.rpt`) unless marked.

| Cut | LUT | Tiles | Cost to the user |
|---|---|---|---|
| Internal drive (`drva`) | 2,116 | 0.5 | no D64 mounting; a real drive on the IEC port still works. Measured in a routed build |
| Analogue video encoder (`avout`) | 374 | 0 | none against trx64, which has none. Measured in a routed build |
| C64 RAM as plain block RAM instead of the DDR2 mirror | 1,171 (synthesis), about 1,000 routed | 8.5 | none; source work in the core. Measured with an unsimulated stand-in (`ramd_bram.v`) |
| Tone presets (`mtone`) | 256 | 0 | no bass/treble preset (a +6 dB shelf at 200 Hz or 4 kHz on the final audio); sound stays Flat. Measured in a placed build |
| WiFi UART (`i_wifi`) | 483 | 1 | no network at all (Ethernet is already off) |
| USB host (`i_usb`) | 687 | 1.5 | no USB sticks or keyboards |
| EEPROM/flash cartridge models (`cart/model`) | 747 | 0 | no GMod2/EasyFlash write-back |
| SID: none inside, real SIDs in the sockets only | 1,723 | 6.5 | silent without a SID chip fitted |
| VIC-X sprites 64/16 instead of 128/32 | about 880 | 6 | a capability bit; software sees it in `CAP_SPR` |
| VIC-X without DMA and blitter | about 2,060 more | 0.5 | no blits, no XRAM windows |

Three packages worth proposing:

- **A. Full VIC-X with sprites 64/16, drive kept**: A/V off, tone off, C64 RAM as plain block RAM. **Built and
  routed: 29,221 LUT (89.6 %), 53 tiles, +0.068 ns**, one slice free. Without the RAM change it does not place (108
  slices short). The same with sprites 128/32 and without the RAM change is 376 slices short; with it, not built,
  and about 880 LUT above this build, which has no room.
- **B. Full VIC-X 128/32, no drive**: the routed 29,003 build, plus RAM to block RAM (about -1,000 LUT, 8.5 tiles freed) to pay for the
  glue. About 28,900 with glue.
- **C. No DMA, everything else kept**: the routed 28,782 build; with RAM to block RAM and A/V off about 27,500 (84 %)
  before glue. The only one with real margin.

## 5. For the 100T

Nothing here changes `trx64u-port.md` §6. The same trial on `xc7a100tfgg484-1` is a part-number change in the build
script; the base plus full VIC-X is about 52 % of that part, and VRAM can then be block RAM.

## 6. Left in place

- `TRX64U-MultiCore-vicx`: the trial folder is untracked and nothing is committed. `host/` holds the build
  folders (`build_vicx_*`, about 700 MB with the routed checkpoints) and the `.mem` copies their script puts there.
- `TRX64U-MultiCore` and `TRX64-Ultimate`: untouched, both at their upstream heads.

## 7. First wired build on the real trx64 (2026-11-26)

The trials above sit on MultiCore's flat C64, which cannot boot as built (its 6510 option is a simulation reference and its
application wants a SuperCPU ROM). The real wiring is on TRX64-Ultimate `designs/c64_basic` (the design `trx64u.cor`
carries), in `TRX64-Ultimate-vicx`, branch `vicx`, nothing committed. VIC-X is `main` (`98b9eeb`) copied to
`cores/vicx/`.

What is wired:

- `pixel_sequencer.v`, `vicii.v`, `vicii_kawari.v`: `pix_border`, `pix_bg` (drawn from `$D021`, no sprite, not border) and
  `pix_ce` (first clock of a pixel), aligned with `pix_color`.
- `c64_bus_arbiter.v`: `vx_cs` (the VIC range with I/O mapped, before the claim), the claim mutes the VIC-II and puts
  VIC-X's byte on the bus.
- `c64_top.v`: one strobe per access four clocks into PHI2 high (not for a read of a CPU held by RDY, not with the turbo
  engine driving), line and frame strobes from the raster line, the window as raster x 136-455 and lines 51-250 (their
  scaler's `x_text` calibration; not simulated), IRQ ORed into the VIC's, the stock palette as Colodore constants.
- `vic_scaler.v` (`VICX = 1`): the ring holds VIC-X's RGB as R3 G4 B3 (10 tiles for 4).
- `cores/vicx/vicx_c64.vhd`: wrapper with flat ports. First light is layers + sprites 64/16, no DMA, VRAM 16 KB in
  block RAM (`TRX_VICX_VRAM=14`).

Builds (Vivado 2026.2, `sh designs/c64_basic/run_vivado.sh <dir> VAR=value ...`):

| Build | LUT | Block RAM | WNS | Outcome |
|---|---|---|---|---|
| `build_vx1`: wired, 2 SIDs, VRAM 32 KB, 12-bit ring, nothing cut | 33,077 synth, 32,617 after opt | 86.5 | | placer refuses (LUT and block RAM) |
| `build_vx2`: `TRX_SID=redip2 TRX_CUT="engine streams sampler overlay"`, VRAM 16 KB, 10-bit ring | **28,517 (87.5 %)**, slices 99.9 % | 71.5 | +0.110 ns | routed, bitstream written |

VIC-X in place in `build_vx1`: 6,614 LUT, 16.5 tiles (8 of them VRAM). The cuts are stand-ins in
`designs/c64_basic/stubs/` (same ports, outputs idle): the Timewarp engine (1,532 LUT, 4 tiles), the UDP video and audio
streams, the sampler (answers its register handshake, reads 0), the menu overlay (MultiCore's stub; 3.5 tiles). Still in:
monitor registers, breakpoints and observers (`trx_dbg`), Freeze, turbo, REU, UCI, cartridges, drive, network.

Packed as `dist/trx64vx.cor` ("TRX64 VIC-X") by `tools/vicx_cor.py`: the released `trx64u.cor` (MultiCore v0.2.1) with
record 5 replaced; application, menu and files unchanged. **Not loaded on a board yet.** Not verified: any behaviour;
whether the application minds the stand-ins; the window's x position against VIC-II graphics.

Next: VRAM through DDR2 (then DMA, the blitter and 128 KB), a palette index to the scaler instead of RGB (full colour
depth for 4 tiles less), the app's palette writes into VIC-X.

### On the board (2026-11-26, C64 Ultimate, MultiCore 0.2.1 host)

`build_vx2` boots to READY as `trx64vx.cor`. The application starts a core only when the bundle's name is the descriptor's
(`TRX64U`; the C64 descriptor has no core id), so the bundle keeps id `trx64u` and name `TRX64U` and differs by file name.

The v1 conformance tests built with `-D HW_RESULT`, started over REST (`tools/run_vicx_tests.py` in the TRX64 working
copy: `c64.run_prg` from `/USB0/vicx-tests/`, verdict read from the top screen line with `machine.read_mem`): **22 of 26
pass** (t01, t03, t07, t08, t10-t22, t24-t26, t29, t30).

| Test | Result | Why |
|---|---|---|
| t02_stock_unlock | FAIL 02 | the test is for VIC-X switched off (`+vicx`); this build has no switch |
| t04_id_caps | FAIL 05 | `CAP_VRAM` reads 2 (16 KB), the test wants $10 |
| t23_sprite_limits | FAIL 03 | written for 32 sprites a line; this build has 16, so the line still overflows |
| t05_ports | FAIL 11 | the code on screen is hexadecimal: check 17, the data round trip at $1FFF0, the top of a 128 KB VRAM; this build's VRAM ends at $03FFF. A diagnostic on the board (`d05.prg`) shows the port address stepping right at $3FFFF, $03FFF, $04000, $1FFFF and in the register space |

Not checked: the pictures. The tests' `PIXEL:` lines are judged from VICE screenshots; on the board only the register
checks run, and nobody has compared a layer or sprite picture with the reference yet. Not run: t06, t09 (monitor),
t27, t28, t31-t35 (windows, DMA, blitter).

### VRAM in the DDR2 (2026-11-26)

`build_vx3` (same cuts, `TRX_VICX_VRAM=17`, the default now): 28,858 LUT (88.5 %), 67.5 tiles, +0.065 ns, routed first pass.
VIC-X runs with `EXT_VRAM`, 128 KB at DDR2 byte 0x7000000 (inside the Timewarp ring's old range, above the application's
64 MB), still no DMA.

- `cores/vicx/vicx_mem.v` (C64 clock): serves `vx_*`, keeps the last 16-byte DDR2 word so the second 8-byte block of it is
  answered at once; writes update the kept word; one request open at a time (a read is acknowledged when its data is here).
- `designs/c64_basic/vicx_ddr.v` (`ui_clk`): a toggle each way, one command per request on `mig_arb`'s engine client (`e_*`),
  free because the engine is cut. No arbiter change.

Not simulated. On the board **23 of 26 pass**: t05 now passes (the round trip at $1FFF0 goes through the DDR2), every layer
and sprite test still passes. Left: t02 (wants VIC-X off), t04 FAIL 07 (`CAP_SPR` 64, the test wants 128), t23 FAIL 03
(written for 32 sprites a line). Not measured: `lay_late` / `vx_miss` under a worst-case line (two 8-bit layers and 16 wide
sprites); the pictures are still not compared with a reference.

### DMA engine and blitter (2026-11-26)

`build_vx5`: `TRX_SID=redip2 TRX_CUT="engine streams sampler overlay cartmodels dbg wifi"`, `CAP_FEAT` $0F, `CAP_BLIT` $1F.
**29,325 LUT (90.0 %), slices 8,149 of 8,150, 65 tiles, +0.237 ns** (second placement pass, `AltSpreadLogic_high`; the first
missed by 0.435 ns). Without the `wifi` cut (`build_vx4`, 31,243 LUT after synthesis) the placer gives up. VIC-X in place:
8,359 LUT, 9 tiles; the DMA engine and blitter are 1,745 of it.

- `vicx_mem.v` decodes three spaces: C64 RAM (`vicx_c64ram.v` in `top.v`: a byte an access on `c64_mem`'s second port,
  after every other user of it), VRAM, and XRAM = the REU's memory at its own DDR2 address (byte 0x1000000). XRAM reads are
  never answered from the kept 16 bytes (the REU and the application write there too).
- `cpu_halt` goes into `cpu_rdy`; `xram_mb` comes from the REU's size when the REU is on.
- New cuts: `cartmodels` (the cartridge model's 93C86 and AMD flash: no GMod2 save, no EasyFlash write), `dbg` (`trx_dbg`:
  breakpoints, observers, single step), `wifi` (the ESP32's UART; a stand-in that answers its registers).
- No XRAM windows (`CAP_FEAT` bit 4): the CPU's bus has no path into the DDR2.

On the board, REU 16 MB: **29 of 32 pass**, among them t28_dma (copy and fill between C64 RAM, VRAM, the register space and
XRAM, chains, IRQ) and t31-t35 (expand, remap, direction, scaled copy, lists). Left: t02 (wants VIC-X off), t04 FAIL 06
(`CAP_XRAM` reads 16 with the REU on; the test runs without one), t23 (32 sprites a line). Not run: t27 (windows), t06, t09.
Still not checked: the pictures against a reference, DMA throughput against the MiSTer, the adapter in simulation.

### Menu button, 16-bit colour (2026-11-26, `build_vx10`)

`TRX_SID=redip2 TRX_CUT="engine streams sampler overlay cartmodels wifi dbgslim sockaud drvdbg"`: **29,466 LUT (90.4 %), 71 tiles,
+0.052 ns** (second pass). Bundle version 0.3.1-vicx6, tile `VICX`. On the board: the menu opens, 29 of 32 tests pass (the same
three left as before), the application's log has no transmit errors.

What three builds without a menu taught:

- **On the C64 Ultimate the menu and freeze buttons come from the ESP32**, as bytes 0x82 / 0x81 on the WiFi module's UART
  (`ultimate_sys.vhd`, `wifi_event`). A build without that UART's receive side has no menu button. `stubs/uart_dma_stub.vhd`
  now keeps Gideon's `rx`, his SLIP decoder and `rx_dma`'s event rule; the transmitter and both DMA engines are out (no WiFi).
  The ESP32 sends button packets without being spoken to.
- A stand-in for a block the application drives has to keep its register behaviour: one that only acknowledged the bus read
  "transmitter not ready" for ever, and the application's WiFi task ran out of buffers (`NO BUFFER TO TRANSMIT ANYTHING`,
  start-up 15 s). `stubs/ethernet_stub.vhd` (TRX_CUT `eth`, for a WiFi build) was still of that kind;
  redone on 2026-11-28: the capability bit `CAPAB_ETH_RMII` goes with the MAC, so the application makes no Ethernet interface at
  all (the file's header says what was read).
- `dbg` (all of `trx_dbg` out) was never shown to break anything, but its run control is what PAUSE and the steps use;
  `dbgslim` (`tools/vicx_dbg_slim.py`: the original without the exec bitmap, watch units and `CYC_CMP`, about 240 LUT of 690)
  is the cut to use.
- How it was found: `GET /v1/report` (the application's log) and `POST /v1/ops/machine.pause_toggle` (the freeze works, so
  only the key was missing). Look there before rebuilding.

Other changes: the scaler ring is R5 G6 B5 (16 tiles); `sockaud` (the SID sockets' audio; the board has none) and `drvdbg`
(the drive's comparator) are cut, 195 LUT. `run_prg` does nothing while the menu is open (the machine is paused).

### Two reads in flight; what a reset must not do (2026-11-26/27)

The parallax demo flashed 8-pixel blocks on the right of the picture now and then: a line fetch that fell behind. VIC-X keeps two
line-fetch reads in flight when the memory acknowledges a read before its data comes; the first adapter acknowledged with the
data, so only one. `vicx_mem.v` / `vicx_ddr.v` now have two request slots towards the DDR2, used strictly in turn (the order of
the requests is the order of the commands and of the data), each returning its own 8 bytes; the 16 bytes kept by the first
version are gone (a block cannot be answered out of turn, and tiles are not in a row). `TRX_VICX_INFLIGHT=1` builds it with one.

The first build of it (`build_vx11`) lost VRAM on the board for good after the first tile-layer test, across C64 resets. Cause,
from `vicx.vhd`'s reset branch ("a fetch in flight is thrown away when it lands; queued writes still go out"): **VIC-X's reset
does not forget its reads in flight, it waits for their data.** The adapter dropped them on reset, VIC-X waited for ever. The old
adapter did the same wrong thing harmlessly (a read it had not acknowledged yet was simply asked again). The adapter now has no
reset at all.

How it was found, and what to keep:

- `designs/c64_basic/sim/tb_vicx_mem.v`, `run_vicx_mem.sh`: the real VIC-X with `vicx_mem`, `vicx_ddr`, `vicx_c64ram` against a
  model of `mig_arb`'s engine client and of `c64_mem`'s second port, in Vivado's simulator (VHDL-2008 with Verilog). Port access,
  DMA in VRAM / C64 RAM / XRAM, a chain, bitmap and tile layers (two reads in flight), resets in the middle of a DMA and of a
  fetch. The reset-in-a-fetch case is its control: it times out with the adapter that drops reads, and passes with the fix.
- The request fields cross to `ui_clk` with at most 2.3 ns of net delay in the routed design (`get_net_delays`), against 26 ns
  before they are used: the crossing was not the cause.
- `tools/bisect_vicx.py`: each test followed by `t05_ports` as a probe names the test after which VRAM is dead (`t15_tiles8`).
  The layer tests cannot say it themselves: on the board they check registers, not pixels.
- `tools/core_restart.py`: "Return to host menu" through the core application's UI service (`POST /v1/ui/intent`), then the
  host's `POST /v1/boot`: a new bitstream can be loaded with nobody at the machine. Power off / power cycle from the menu do not
  work in this build (they are commands to the ESP32, and its transmit side is cut).

`build_vx13` (the two-slot adapter without a reset, same cuts): 29,360 LUT (90.1 %), 71 tiles, +0.093 ns on the first pass.
On the board after a remote restart: 29 of 32 as before (t27 fails as it must, this build has no windows), `t05_ports` and
`t28_dma` still pass after the whole run, and after another `t15_tiles8`. Demos started from their REU images
(`tools/run_demo.py`): parallax (score counts), wide, bullets built with `-D SPR64` (63 bullets and the ship; the hit counter
climbs), sixteen and gallery (no text to read). Whether the parallax flashes are gone needs eyes on the screen.

### XRAM windows (vx14 to vx16)

The window decode (vicx.vhd `win_dec`) compares the CPU's address; c64_top.v makes the access on the REU's memory port. A windowed
read holds the CPU by RDY until the byte is there; a write is posted at phi2_n. The arbiter deselects RAM and ROM and puts the
window's byte on the bus.

- vx14 (decode straight into the arbiter): 29,418 LUT, 71 tiles, timing fails by 2.65 ns (CPU address -> compare -> memory map ->
  VIC-X / the debug read). On the board 10 of t27's 14 checks pass (reads, writes, page switch, the REU sees the same memory,
  over the KERNAL); code running from a window hangs.
- vx15 (decode registered, one clock masked after phi2_n): still -1.16 ns (turbo t_mode -> window -> memory map -> cartridge model
  -> I/O decode), and the same hang.
- The hang was logic, not timing: the CPU core steps at phi2_l, about 280 ns after phi2_n took the bus (cpu6510.v). Between the two
  the address is still the finished cycle's, so a new fetch started for the OLD address, and a second windowed read in a row got
  the first one's byte ($4001 read as $A9, then $42 = JAM as an opcode). Single windowed reads between RAM accesses never showed it.
  Fix: no fetch starts between phi2_n and two clocks after phi2_l (`vxw_blk`).
- For timing, vx16: `vx_wcpu` is a register and nothing else; the window no longer touches the I/O decode (no slot covers
  $C000-$DFFF) nor the cartridge's selects. Consequence: a WRITE in a window laid over a cartridge's ROML/ROMH also reaches the
  cartridge (reads get the window's byte).
- On the interim vx15 bigworld and blitter start and show their status lines, desktop starts (no text to read back).
- vx16 (`build_vx16`, version 0.3.1-vicx12, `dist/trx64vx-vx16-windows.cor`, on the card as `/SD/cores/trx64vx.cor` until vx17, below): 29,438 LUT
  (90.3 %), 71 tiles, WNS +0.008 ns on the second placement pass. On the board: 30 of 33 tests pass, t27_windows among them; the
  three left are the expected ones (t02 wants VIC-X off, t04 check 06, t23 written for 32 sprites a line). t05, t28 and t27 pass
  again after all eight demos. bigworld, blitter, desktop, parallax, sixteen, wide, gallery, bullets (64 sprites) start; parallax's
  score and bullets' hits count. desktop shows no text and no changing zero page or stack, so from memory alone it cannot be told
  from a hung machine: it needs a look at the screen. No picture of any demo has been compared with a reference.
- 2026-11-27, seen on the screen (vx16, parallax built from the `fix/demos-bullets-parallax` branch): the line through the
  mountains is gone, and no flashes on the right side. The flashes were last seen on the one-read build (vx10) and not on any
  build with two reads in flight, so they are taken as that build's late line fetches, not a fault of VIC-X v1.
- Blitter demo, direction scene, 2026-11-27. Jitter seen on the C64U and the MiSTer alike was the demo (`pan_step` after a turn:
  each buffer's box was last drawn going the other way, the part drawn before the turn then moves +6/-2 pixels a frame); fixed in
  demos/blitter.s by drawing the whole box for the two frames after a turn. Measured on the C64U while looking: load 12-14 % going
  left, 54-55 % going right (the backwards copy). OPEN, port side: the scene's frame counter went down by 1 for every 2 of VIC-X's
  FRAME in both directions (the scene took about 28 s instead of 15). Suspected, not shown: the frame strobe (c64_top.v, vic_pix_y
  reaching 0) comes before $D011/$D012 roll over, so the demo's `frame` takes the frame as noticed late and waits for the next.
- Desktop demo, 2026-11-27: the USB mouse does not move the pointer on the C64U. Not this build: the TRX64 core has no paddle or
  1351 path at all (POTX/POTY come from c64_keyboard's gamepad buttons only; the maker's board-test log says, translated from
  German, "as a 1351 on the C64, POTX/POTY stay $FF: expected, T47 not built", and T47 is shelved). A probe PRG read $FF on both ports' paddles
  throughout. The demo's joystick-in-port-2 control is the way to use it there.
- "Half-rate pacing" closed, 2026-11-27: not a fault of the port. The suspicion above (frame strobe before the raster registers
  roll over) was wrong: a probe PRG read raster line 0 at every one of 32 FRAME changes. Per scene on the C64U, steps per display
  frame: remap 1.00, scaled copy 1.00, expand 0.53, mirror/backwards 0.50 both ways, lists 0.50. The MiSTer (C64X_20261120, scene
  changes timed from screenshots every 2 s) has the same: expand 28 s, remap 12 s, scaled 16-17 s, mirror 28 s. Those three scenes
  do more than a frame of work a step on both machines; the demo's load readout shows the lines since the frame start modulo one
  frame, so 115 % reads as "CPU 15%". DMA speed, tests/hw/dma_bench.s, raster lines (C64U / MiSTer): A 156/191, B 156/191,
  C 80/127, D 156/191, E 46/57, F 204/253, G 93/164, H 204/253: the C64U's DDR2 path is the faster one.

### Start into a saved NTSC System Mode: picture wrapped (vx17, 2026-11-27)

Seen on the screen with vx16: after a start with NTSC as the saved System Mode the picture was wrapped vertically by about half a
frame (the top of the C64 picture in the middle of the screen, 128-134 lines off). Switching to PAL in the menu put it right, and
switching back to NTSC did not bring it back. The machine itself was fine (screen memory read over REST was a normal READY screen).

Cause, as far as it is known: `vic_scaler.v` starts the HDMI frame once, at a VIC frame toggle on the align line, and then trusts
it, because one output frame lasts exactly one VIC frame. `locked` dropped only on a reset of the pixel side or a change of the
align line. On that start the VIC's frame moved after the align (its timing restarted under a lock that stayed), and nothing
noticed. A mode switch at run time resets the pixel side and aligns again, which is why it repaired itself. **Which event of the
start moves the VIC after the align is not found.** The upstream board test for System Modes (T40-M) switches at run time only.

Fix, in the scaler and not at the unknown source: while locked, every VIC frame toggle must arrive on the output line the align
put it on (`t_cy == yact0`). Three toggles in a row on another line drop the lock and align again at that toggle. A move of less
than one output line is not seen and does not matter (the ring's margins are 3 VIC lines).

- Bench: `sim/tb_scaler.v` has `+shift=L` (the VIC's raster jumps L lines under the lock; the lock must drop within 4 VIC frames
  and be back within 2, then the frames are checked as usual) and `+mut=4` (the miss counter held at 0; must fail).
  `sim/scaler/run.sh` runs three shift cases and the control. iverilog is not on this machine, so the cases were run by hand in
  ModelSim ASE 17.0: 1080p60 Fit shift 100, 1080p50 Fit shift 57 and 480p60 Integer shift 1 pass, the control fails as it must,
  two of the scale-change cases still pass with no align they should not have. **The whole `run.sh` (21 cases) has not been run.**
- `build_vx17` (same cuts as vx16): 29,441 LUT (90.3 %), 71 tiles, WNS +0.011 ns on the first pass. Version 0.3.1-vicx13,
  `dist/trx64vx-vx17-relock.cor`, on the card as `/SD/cores/trx64vx.cor`.
- On the board, loaded with `tools/core_restart.py`: the start into NTSC shows the picture in place (seen on the screen).
- Not checked: a real power cycle into NTSC (the restart went through the host menu); the base TRX64 core without VIC-X, which
  has the same scaler logic; whether anything runs the VIC off its phase for three frames or more on purpose (it would now cost
  an align each time). The VIC-X window in `c64_top.v` (x 136-455, lines 51-250) is still the PAL calibration; its place in NTSC
  has not been looked at.
