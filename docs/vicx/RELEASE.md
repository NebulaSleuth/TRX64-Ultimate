# Building and releasing the VIC-X core

The core is "C64 with VIC-X" (id `c64vicx`, tile `VICX`): TRX64 Ultimate's `c64_basic` with VIC-X v2.0 (0.1.x: v1), as a large
MultiCore bundle (`.cor`) for the Commodore 64 Ultimate (XC7A50T). This file is the recipe; what was measured is in
`trx64u-50t-trial.md` and in `builds/<variant>/`.

## Branches

| Branch | Holds |
|---|---|
| `main` | upstream TRX64 Ultimate, the commit the fork started from |
| `c64vicx` | the core: everything of the port, the recipe, this file, `vicx.env` and the build reports |
| `eth`, `wifi` | the two variants of 0.1.x, which end at 0.1.4 |

Up to 0.1.4 only one network fitted next to VIC-X on this FPGA, and `eth` and `wifi` were `c64vicx` with two
other lines in `vicx.env`. Since 0.2.0 one build has both (`VICX_VARIANT=both`): VIC-X draws its two layers with
one fetch and decode engine (`VICX_SHARED=1`, VIC-X's `hdl/README.md`), which freed the room. `vicx.env` also
says which VIC-X the build is: `VICX_FEAT2=160` is VIC-X v2.0 (the maths unit and the no-badlines bit) with
`VICX_SPR=128` sprites in the table and `VICX_SPRLINE=16` on a line.

## One command

On `c64vicx`, from Git Bash:

    VIVADO='<Vivado installation>\bin\vivado.bat' tools/vicx_release.sh --reports

It builds the bitstream (Vivado, 20 minutes to two hours), the application and the bundle, and writes
`dist/c64vicx-<variant>.cor`, the file that goes into `/SD/cores/` on the card. `--reports` copies the build's figures
to `docs/vicx/builds/<variant>/` (commit them with the release). For a bitstream that is already built:

    tools/vicx_release.sh --bit designs/c64_basic/<build dir>/c64_basic.bit --bit-commit <8 hex> --reports

Needs: Vivado (2026.2 was used; `run_vivado.sh` says how it is found), docker, python. Nothing of a released
`trx64u.cor` is used.

What the bundle records (print it with `python tools/vicx_stamp.py <file.cor>`): `id`, `name`, `short`, `version`
(`<VICX_VERSION>-<variant>`), `bit_commit` (the commit the bitstream was built from), `vicx_source` (the commit the
application and the bundle were made from), `vicx_commit` (VIC-X `main`), `vicx_cut` (the cut list), `vicx_variant`,
and the size and SHA-256 of every part.

## What the steps are

1. **Bitstream**: `designs/c64_basic/run_vivado.sh <dir> TRX_SID=... TRX_CUT="..."` with the values of `vicx.env` and a
   cache folder per variant (`.cache/<variant>`; two builds into one cache at the same time lose both). `build.tcl` runs
   one placement and, if timing misses, goes on with the next directive of `VICX_PASSES` from the same checkpoint,
   and keeps the best. The release stops if the worst setup slack is negative or the build's cut list is not `vicx.env`'s.
   When all three miss, `designs/c64_basic/more_passes.tcl` goes on from the build's `opt.dcp` with other placement
   directives (its head says how to start it; several runs can draw at the same time, each with its own list). Give
   its bitstream to `tools/vicx_release.sh --bit`: the script reads the cut list from the log of the build the run
   went on from.
2. **Application**: `software/trx64u`, this repository's copy of the trx64u application part, against the SDK pinned in
   `software/trx64u/sdk.pin` (fetched from the public builds repository and checked against the pinned SHA-256 by
   `fetch_sdk.sh --release`), compiled and linked in the build image the upstream CI uses (pinned by digest in
   `tools/vicx_release.sh`). The container sees `software/`, `tools/`, `ci/` and `designs/c64_basic/mem` only.
3. **Bundle**: `software/trx64u/pack_cor.sh` with `COR_ID`, `COR_NAME`, `COR_SHORT` from `vicx.env`, then
   `tools/vicx_stamp.py` adds the `vicx_*` keys and the SDK's `cor_pack.py check` reads the result back.

## Where the name comes from

The host shows the manifest's `name` and `short`. The application starts the machine only when the manifest's name
is the name in the core's descriptor (`coreapp/src/start.cc`, `bundle_names`; the id decides instead only when the
descriptor has a `core_id`, which this one has not). In the application this tree builds, the descriptor is data:
`software/trx64u/base/desc.toml`, compiled into the bundle's record 6. `pack_cor.sh` writes `COR_NAME` into a copy of
that file, so the manifest and the descriptor always agree. The gateware's own ID (`TRX2`) is unchanged: it is the same
machine to the application's drivers.

Not changed on purpose: the descriptor's `folder` (`c64`: where the ROMs are looked for), its `hooks` library name,
and no `core_id` (with one, the application would keep its start settings under another folder in flash).
Settings are kept per bundle file name (`/SD/cores/<file name>/`), so a bundle under a new file name starts with
default settings.

The released `trx64u.cor` this core was packed from before (`tools/vicx_cor.py`, still here for comparison) holds an
older application with the descriptor compiled in; there the name could not be changed without rebuilding it.

## Keeping in step with upstream

- Merge `upstream/main` into `c64vicx`.
- The fork's changes to upstream files are few: `cores/icepi/c64_top.v`, `c64_turbo.v`, `c64_bus_arbiter.v`, three Kawari files,
  `designs/c64_basic/top.v`, `c64_core.v`, `vic_scaler.v`, `build.tcl` (the cut list), and for the identity
  `software/trx64u/pack_cor.sh` (about ten lines: the three names from the environment, the descriptor's copy).
  `desc.toml` is not edited.
- A block upstream adds has to fit: the device is full. Read `utilization_synth.rpt` of the first build after a merge
  (about 31,400 LUTs at synthesis is what has placed and met timing so far) and give a new block a token in
  `build.tcl`'s `TRX_CUT` with a stub in `designs/c64_basic/stubs/` if it does not. Upstream 0.4.2's `av_out.v` (the
  analogue picture on the A/V port, with `pix_layer`'s copy of the menu layer for it) is cut this way (`avout`): with it
  the design is 32,355 LUTs at synthesis and no placement pass places it, and it shows the VIC's picture without
  VIC-X's layers and sprites. The Protopad, the POT lines and the board's buttons of 0.4.2 are in.
- `desc.toml` names the register description by a path from its own folder (`toml_a`); `pack_cor.sh` writes the path
  from the root into the descriptor's copy and stops if the line no longer looks like that.
- When upstream moves `sdk.pin`, the application follows by itself; if the build image changes, take the new digest
  from `.github/workflows/matrix.yml` into `tools/vicx_release.sh`.
- If upstream renames its core (`name = "TRX64U"` or `title = "TRX64 C64"` in `desc.toml`), `pack_cor.sh` stops with
  "no [core] name line to replace": adjust its two `sed` patterns.
- `cores/vicx/vicx.vhd`, `vicx_layer.vhd`, `vicx_sprites.vhd` are copies of VIC-X `main` `hdl/`; after refreshing
  them change the commit in `PROVENANCE.md` and `VICX_COMMIT` in `vicx.env`.

## On the board

Copy the bundle to `/SD/cores/`. The host starts only entries of its boot menu: add the file once in the host's file
browser (F3, the file, A). After that a new build under the same file name starts from the same entry.
`tools/core_restart.py --cor <file> [--upload dist/<file>]` returns to the host and starts that entry over the
network; `tools/run_vicx_tests.py` and `tools/run_demo.py` run the conformance tests and demos.
