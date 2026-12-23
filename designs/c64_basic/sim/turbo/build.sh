#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Build c64_core (cores/icepi + c64_core.v/c64_mem.v) into a Verilator model
# for tb_turbo.cpp (T29, docs/specs/T29-turbo.md §8.1). HOLD = TURBO_HOLD, the
# PHI2 cycles at normal speed after a reset (default 2^22; 5000 here so that a
# test does not wait for it; TURBO_HOLD=4194304 in the environment for the real one). Needs ghdl (the 6502n and 1541 VIA are VHDL: ghdl synth
# turns them into Verilog) and verilator on PATH, e.g. from the OSS CAD Suite.
# JOBS = verilator's -j (default 1).
#   build.sh [--trace] [--6526] [--vicx]   -> build/tb_turbo[_trace][_6526][_vicx], run directory build/run
# --6526: c64_core with 6526 CIAs (C64_FLAGS bit 0 clear) for the old-CIA tests
# (Disk3.d64); the default is the 8521 the board uses (Disk3new.d64).
# --vicx: with VIC-X (TRX_VICX; cores/vicx through ghdl synth), its VRAM 16 KB of block RAM inside the block, so
# without the DMA engine and the XRAM windows: for run.py's vicx and vicxmode tests (TB=tb_turbo_vicx). What needs the DMA
# engine (the hold of a DMA_CMD write, the CPU stopped while a transfer is in the C64's RAM) is not in this bench: the
# conformance tests on the board cover it (docs/vicx/trx64u-port.md).
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../../.." && pwd)
C=$root/cores/icepi
K=$C/vicii-kawari/hdl
D=$root/designs/c64_basic
out=$here/build
trace= vicx= suffix= gflags=-GTURBO_HOLD=${TURBO_HOLD:-5000}
for a in "$@"; do
  case $a in
    --trace) trace=1; suffix=${suffix}_trace ;;
    --vicx) vicx=1; gflags="$gflags -GVICX_VRAM_BITS=14 -GVICX_FEAT2=${VX_FEAT2:-160} -GVICX_SHARED=${VX_SHARED:-1} -GVICX_SPR=128"; suffix=${suffix}_vicx ;;
    --6526) gflags="$gflags -GC64_FLAGS=16\'b0001000100111110"; suffix=${suffix}_6526 ;;
    *) echo "unknown option $a"; exit 1 ;;
  esac
done
mkdir -p "$out/gen" "$out/run/mem"

n=$C/6502n
ghdl synth --std=08 -fsynopsys --out=verilog $n/pkg_6502_defs.vhd $n/pkg_6502_opcodes.vhd \
  $n/pkg_6502_decode.vhd $n/alu.vhd $n/bit_cpx_cpy.vhd $n/data_oper.vhd $n/implied.vhd \
  $n/shifter.vhd $n/proc_control.vhd $n/proc_interrupt.vhd $n/proc_registers.vhd $n/proc_core.vhd \
  -e proc_core > "$out/gen/proc_core.v" 2> "$out/gen/proc_core.log"
ghdl synth --std=08 -fsynopsys --out=verilog $C/c64_c1541/iecdrv_via6522.vhd \
  -e iecdrv_via6522 > "$out/gen/iecdrv_via6522.v" 2> "$out/gen/iecdrv_via6522.log"
if [ -n "$vicx" ]; then
  # generics as c64_top sets them below 128 KB; the Verilog instance passes parameters, so the module gets (unused) ones
  # (ghdl into a file, then sed: in a pipe the script would go on after a ghdl that failed)
  # (the release's VIC-X: CAP_FEAT2 160 and the shared layer engine, as vicx.env has them; VX_FEAT2 and VX_SHARED choose others)
  ghdl synth --std=08 -frelaxed -gVRAM_BITS=14 -gEXT=0 -gFEAT=7 -gBLIT=0 -gFEAT2=${VX_FEAT2:-160} -gLSHARED=${VX_SHARED:-1} \
    -gSPR=128 -gSPRLINE=16 --out=verilog $root/cores/vicx/vicx_layer.vhd $root/cores/vicx/vicx_layers.vhd \
    $root/cores/vicx/vicx_sprites.vhd $root/cores/vicx/vicx.vhd $root/cores/vicx/vicx_c64.vhd \
    -e vicx_c64 > "$out/gen/vicx_c64.ghdl.v" 2> "$out/gen/vicx_c64.log"
  sed 's/^module vicx_c64$/module vicx_c64 #(parameter VRAM_BITS = 14, EXT = 0, FEAT = 7, BLIT = 0, FEAT2 = 0, LSHARED = 0, SPR = 128, SPRLINE = 16)/' \
    "$out/gen/vicx_c64.ghdl.v" > "$out/gen/vicx_c64.v"
fi
# T65 is not used (CPU_MODEL 1) and has a signal called "break": an empty shell
cat > "$out/gen/T65.v" <<'EOF'
module T65(input [1:0] Mode, input Res_n, Enable, Clk, Rdy, Abort_n, IRQ_n, NMI_n, SO_n,
           output R_W_n, output [15:0] A, input [7:0] DI, output [7:0] DO, output NMI_ack);
endmodule
EOF

{
  echo $C/c64_redip_cia/reDIP-CIA/gateware/CIA/cia_pkg.sv
  ls $C/c64_redip_cia/reDIP-CIA/gateware/CIA/*.sv | grep -v cia_pkg
  echo $C/c64_redip_cia/cia_core.sv
  echo $C/c64_redip_cia/reDIP-CIA/gateware/VIA/via_pkg.sv
  ls $C/c64_redip_cia/reDIP-CIA/gateware/VIA/*.sv | grep -v via_pkg
  echo $C/c64_redip_cia/via_core.sv
  echo $C/c64_redip_sid/reDIP-SID/gateware/sid_pkg.sv
  ls $C/c64_redip_sid/reDIP-SID/gateware/*.sv | grep -v sid_pkg
  echo $C/c64_redip_sid/sid_api.sv $C/c64_redip_sid/muladd.sv
  ls $C/hdmi/*.sv $C/*.v $C/cdc/*.v $C/c64_c1541/*.v $C/usb_hid_host/rtl/*.v
  echo $C/hdmi/hdmi.v $C/c64_action_replay/c64_action_replay_pla.v $C/c64_redip_sid/dc_blocker.v
  ls $C/../trx_sid/rtl/*.v
  for f in videoram serration lumareg equalization divide colorreg sprites registers_scaled raster \
           pixel_sequencer matrix lightpen hires_dvi_sync_scaled hires_pixel_sequencer hires_matrix \
           hires_addressgen cycles comp_sync bus_access border addressgen_spartan vicii; do
    echo $K/$f.v
  done
  if [ -n "$vicx" ]; then echo $out/gen/vicx_c64.v $root/cores/vicx/vicx_mem.v; fi
  echo $D/c64_core.v $D/trx_dbg.v $D/c64_mem.v $D/cart_slot.v $D/slot_port.v $out/gen/proc_core.v $out/gen/iecdrv_via6522.v $out/gen/T65.v
} > "$out/gen/files.f"

# init files the sources read by bare name, relative to the run directory
for f in $C/c64_redip_sid/reDIP-SID/gateware/*.mem $C/../trx_sid/mem/*.mem $K/*.bin $K/*.hex $C/usb_hid_host/rom/*.mem; do
  if [ -f "$f" ]; then ln -sf "$f" "$out/run/"; fi
done
for f in $C/c64_c1541/mem/*.mem $D/mem/*.mem; do ln -sf "$f" "$out/run/mem/"; done
# the stock ROMs from roms/, preloaded into c64_mem's ROM block (sim only,
# TRX_SIM_ROMS; on the board the app writes them)
python3 "$root/tools/rom2mem.py" "$out/run/mem"

verilator -DTRX_SIM_ROMS ${vicx:+-DTRX_VICX} --cc --exe --build -j ${JOBS:-1} -O3 --x-assign fast --x-initial fast --savable \
  ${trace:+--trace --public-flat-rw -CFLAGS -DTRACE} \
  -Wno-fatal -Wno-lint -Wno-style -Wno-WIDTH -Wno-PROCASSWIRE \
  $gflags --top-module c64_core -I$C -I$K -I$C/c64_redip_sid/reDIP-SID/gateware \
  --Mdir "$out/obj$suffix" -o tb_turbo \
  $C/vicii_kawari.vh $K/common.vh -f "$out/gen/files.f" "$here/tb_turbo.cpp" > "$out/verilator.log" 2>&1 \
  || { tail -30 "$out/verilator.log"; exit 1; }
rm -f "$out/tb_turbo$suffix"   # a new file: running copies keep theirs
cp "$out/obj$suffix/tb_turbo" "$out/tb_turbo$suffix"
echo "built $out/tb_turbo$suffix"
