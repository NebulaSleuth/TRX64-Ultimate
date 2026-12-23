#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Bench of VIC-X with its memory adapter (tb_vicx_mem.v) in Vivado's simulator (VHDL-2008 and Verilog together).
#   sh designs/c64_basic/sim/run_vicx_mem.sh [work dir]     prints the bench's lines; exit 0 only on "VERDICT PASS"
set -e
R="$(cd "$(dirname "$0")/../../.." && pwd -W 2>/dev/null || pwd)"
W="${1:-$R/.cache/sim_vicx_mem}"
X=${XBIN:-'C:\AMDDesignTools\2026.2\Vivado\bin'}
mkdir -p "$W"; cd "$W"
cmd //c "$X\xvhdl.bat -2008 $R/cores/vicx/vicx_layer.vhd $R/cores/vicx/vicx_layers.vhd $R/cores/vicx/vicx_sprites.vhd $R/cores/vicx/vicx.vhd $R/cores/vicx/vicx_c64.vhd" > xvhdl.out 2>&1 || { grep ERROR xvhdl.out; exit 1; }
cmd //c "$X\xvlog.bat -sv $R/cores/vicx/vicx_mem.v $R/designs/c64_basic/vicx_ddr.v $R/designs/c64_basic/vicx_c64ram.v $R/designs/c64_basic/sim/tb_vicx_mem.v" > xvlog.out 2>&1 || { grep ERROR xvlog.out; exit 1; }
cmd //c "$X\xelab.bat tb_vicx_mem -s tb_vicx_mem -timescale 1ns/1ps" > xelab.out 2>&1 || { grep ERROR xelab.out | head; exit 1; }
cmd //c "$X\xsim.bat tb_vicx_mem -runall" > xsim.out 2>&1 || true
grep -E "^(ok|FAIL|VERDICT)" xsim.out
grep -q "^VERDICT PASS" xsim.out
