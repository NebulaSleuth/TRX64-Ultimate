# Start fractions for the scaled copy (CAP_BLIT bit 6)

VIC-X's scaled copy (DMA operation 6) can start part of the way into its first source row and byte. This core takes
the change as an unmodified copy of VIC-X `hdl/vicx.vhd` of `main` at 0582de4 (the change is 940f3f3; the spec change
is VIC-X `hdl/scaled-start-fraction.md`).

## What changes for software

| Where | What |
|-------|------|
| descriptor +28 | Y start fraction, 0-255 (256ths of a source row) |
| descriptor +29 | X start fraction, 0-255 (256ths of a source byte) |
| CAP_BLIT bit 6 | the build has them (`VICX_BLIT_FRACTION` = `$40`); this core reads `$5F` |

Destination row r reads source row (Y fraction + r * Y step) >> 8, byte x reads source byte
(X fraction + x * X step) >> 8; r and x count before mirror and backwards. With both bytes 0 the copy is as before.
Only operation 6 uses them. CAP_BLIT bit 5 stays 0: VIC-X's `v2` uses it for the pixel blitter.

A list entry in VRAM is still 32 bytes; with bit 6 the engine reads bytes 0-29 of it (0-27 before). Software that
builds scaled entries in VRAM must write the two bytes (0 for the old behaviour).

## What changes in this repository

- `cores/vicx/vicx.vhd`: VIC-X `main` 0582de4. `vicx_layer.vhd` did not change since 23d1dde; `vicx_sprites.vhd`
  changed later for another fix (the collision list when the sprite window ends the frame, VIC-X `main` f563f40).
- The CAP_BLIT default is 95 ($5F) instead of 31 in `designs/c64_basic/build.tcl` (`vx_blit`, `TRX_VICX_BLIT`),
  `designs/c64_basic/c64_core.v` and `cores/icepi/c64_top.v` (`VICX_BLIT`). `TRX_VICX_BLIT=31` builds the core
  without the fractions.
- `vicx.env` `VICX_COMMIT` and `PROVENANCE.md` named VIC-X `main` 0582de4 for this change; since release 0.1.2 they name
  f563f40 (this change, the turbo fix and the sprite fix together).

## Checks

- Simulation: VIC-X's GHDL testbenches (`hdl/run_sim.sh` of 940f3f3, with its must-fail runs) pass on this
  repository's three files. `tb_vicx_dma` checks each fraction, both, with mirror, backwards, shrinking, in a VRAM
  list and on a plain copy, and once on a build without bit 6.
- Conformance: `t36_fraction` (VIC-X `tests/`) checks the fractions and passes as skipped on a build without bit 6;
  `t04_id_caps` of 940f3f3 accepts bit 6.
- On the MiSTer build (Vivado, XC7A50T, out of context) the change costs about 80 LUTs and 18 flip-flops; VIC-X's note
  has the table.
- This core, eth variant (2026-12-02, Vivado 2026.2, the release's cut list), built with the turbo fix of
  `vicx-turbo` merged in: 29,490 LUTs, 71 block RAM tiles, worst setup slack +0.025 ns. The eth release 1.0.0 without
  either change: 29,441 LUTs, 71 tiles, +0.011 ns (`docs/vicx/builds/eth`).
- On the C64U (2026-12-02, that bundle as `c64vicx.cor`): CAP_BLIT reads $5F; `t04_id_caps` (940f3f3), `t34_scaled`,
  `t35_list` and `t36_fraction` pass. Dume (VIC-X `claude/doom-engine-demo-94e60d`) finds bit 6 (`fracmask` $FF)
  and draws its benchmark path at 2,605.6 ms a frame at 1 MHz (2,596 ms before, without fractions).
  On the screen (the board cannot be screenshotted) the user saw Dume's near walls straight, without the zig-zag
  between columns that the build without fractions draws.
