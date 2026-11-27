#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make designs/c64_basic/stubs/trx_dbg_slim.v out of designs/c64_basic/trx_dbg.v: the same module with the stop sources that need
comparators and block RAM taken out (the exec bitmap, the two watch units, CYC_CMP, the log records), so that a VIC-X build keeps
what the application's menu and the monitor's run control stand on: PAUSE (at a cycle or an instruction boundary), RUN, the steps,
the stop record, the cycle and instruction counters, IPC. Run it again when trx_dbg.v changes.  tools/vicx_dbg_slim.py"""
import os, re

HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(HERE, "..", "designs", "c64_basic")
s = open(os.path.join(D, "trx_dbg.v"), encoding="utf-8").read()

def cut(s, a, b, new):
    i, j = s.index(a), s.index(b)
    assert i < j and s.count(a) == 1 and s.count(b) == 1, (a, b)
    return s[:i] + new + s[j:]

def rep(s, a, b):
    assert s.count(a) == 1, (a, s.count(a))
    return s.replace(a, b)

s = rep(s, "    wire        cmp_hit = edge_ && cmp_en && cycles[31:0] == cyc_cmp;\n",
        "    wire        cmp_hit = 1'b0;             // slim: no CYC_CMP\n")
s = cut(s, "    // ---- the exec bitmap", "    // ---- watch units",
        "    // slim: no exec bitmap (its registers hold nothing, BMP_DATA reads 0)\n"
        "    wire [31:0] bmp_rq = 32'd0;\n    reg  [10:0] bmp_idx = 11'd0;\n    reg         bmp_en = 1'b0;\n"
        "    wire        bmp_wr = 1'b0;\n    wire        bmp_hit = 1'b0;\n\n")
s = cut(s, "    // ---- watch units", "    assign log_put = ulog != 2'd0;",
        "    // slim: no watch units (their registers hold nothing, HITS reads 0)\n"
        "    wire  [1:0] en = 2'b00, src = 2'b00, ustop = 2'b00, ulog = 2'b00;\n    wire [15:0] hits0 = 16'd0, hits1 = 16'd0;\n")
s = cut(s, "    assign log_rec = ", "\n    // ---- run control", "    assign log_rec = 64'd0;\n")
s = rep(s, "        if (wr && r_addr == 11'h04C) begin cyc_cmp <= r_wdata; cmp_en <= 1'b1; end\n", "")
s = rep(s, "        if (wr && r_addr == 11'h04D) cmp_en <= r_wdata[31];\n", "")
s = rep(s, "        if (wr && r_addr == 11'h412) bmp_en <= r_wdata[0];\n", "")
s = rep(s, "// SPDX-License-Identifier: GPL-3.0-or-later\n",
        "// SPDX-License-Identifier: GPL-3.0-or-later\n"
        "// VIC-X build (TRX_CUT dbgslim): trx_dbg.v with the exec bitmap, the watch units, CYC_CMP and the log records taken out to make\n"
        "// room (made by tools/vicx_dbg_slim.py; do not edit). PAUSE, RUN, the steps, the stop record, the counters and IPC are the\n"
        "// original's. A breakpoint or watch the application sets is accepted and never hits; STATUS shows them off.\n")
out = os.path.join(D, "stubs", "trx_dbg_slim.v")
open(out, "w", encoding="utf-8", newline="\n").write(s)
print(out, len(s.splitlines()), "lines")
