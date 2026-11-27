#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Run build.tcl here with the Windows Vivado (the CI's way is tools/vivado.sh, a container). run_vivado.sh <build dir> [VAR=value ...]
b=$1; shift
cd "$(dirname "$0")"
for kv in "$@"; do export "$kv"; done
export TRX_BUILD=$b TRX_VIVADO_THREADS=${THREADS:-8} TRX_CACHE=${TRX_CACHE:-D:/Repos/TRX64-Ultimate-vicx/.cache}
VIVADO=${VIVADO:-'C:\AMDDesignTools\2026.2\Vivado\bin\vivado.bat'}
cmd //c "$VIVADO -mode batch -nojournal -log $b.log -source build.tcl" > "$b.out" 2>&1 || echo "$b: vivado exit $?"
grep -E '^ERROR|^=== (impl|kept|bitstream)' "$b.out" | head -12
for r in utilization.rpt utilization_synth.rpt; do [ -f "$b/$r" ] && { grep -E '^\| (Slice LUTs|Block RAM Tile) ' "$b/$r"; break; }; done
