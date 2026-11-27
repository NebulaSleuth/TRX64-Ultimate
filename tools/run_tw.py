#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Load a program's REU image and start it on the board. run_tw.py [name]   (default timewarrior; files in /SD/vicx-demos/)"""
import sys
sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 1)[0])
import c64u
n = sys.argv[1] if len(sys.argv) > 1 else "timewarrior"
st, d = c64u.call("POST", "/v1/ops/reu.load", {"path": f"/SD/vicx-demos/{n}.reu"}, timeout=300)
print("reu.load", st, d[:120].decode("utf-8", "replace"))
st, d = c64u.call("PUT", "/v1/runners:run_prg", {"file": f"/SD/vicx-demos/{n}.prg"})
print("run_prg", st, d[:80].decode("utf-8", "replace"))
