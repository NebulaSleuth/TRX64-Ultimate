#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Run build.tcl here with a Vivado installed on Windows, from Git Bash (the CI's way is tools/vivado.sh, a container).
#   run_vivado.sh <build dir> [VAR=value ...]
# Settings from the environment (or as VAR=value arguments):
#   VIVADO       the Vivado start file, e.g. the vivado.bat of the installation's bin folder; default: vivado.bat on PATH
#   TRX_CACHE    where build.tcl keeps the out-of-context checkpoints and the generated IP; default: .cache in this repository.
#                Two builds running at the same time need a folder each (two builds into one cache lost both runs).
#   THREADS      Vivado's threads, default 8
b=$1; shift
cd "$(dirname "$0")"
for kv in "$@"; do export "$kv"; done
root=$(cd ../.. && pwd)
command -v cygpath >/dev/null 2>&1 && root=$(cygpath -m "$root")
export TRX_BUILD=$b TRX_VIVADO_THREADS=${THREADS:-8} TRX_CACHE=${TRX_CACHE:-$root/.cache}
VIVADO=${VIVADO:-vivado.bat}
cmd //c "$VIVADO -mode batch -nojournal -log $b.log -source build.tcl" > "$b.out" 2>&1 || echo "$b: vivado exit $?"
grep -E '^ERROR|^=== (impl|kept|bitstream)' "$b.out" | head -12
for r in utilization.rpt utilization_synth.rpt; do [ -f "$b/$r" ] && { grep -E '^\| (Slice LUTs|Block RAM Tile) ' "$b/$r"; break; }; done
