#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Start one test PRG from /SD/vicx-tests on the board and print its verdict. run_one.py <name>"""
import base64, json, sys, time
sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 1)[0])
import c64u
st, d = c64u.call("PUT", "/v1/runners:run_prg", {"file": f"/SD/vicx-tests/{sys.argv[1]}.prg"})
if st != 200:
    sys.exit(f"run_prg {st} {d[:120]}")
time.sleep(7)
st, d = c64u.call("GET", "/v1/machine:readmem", {"address": "1024", "length": "8"})
s = base64.b64decode(json.loads(d)["result"]["data"])
print(sys.argv[1], "PASS" if s[:4] == bytes([16, 1, 19, 19]) else "FAIL" if s[:4] == bytes([6, 1, 9, 12]) else "no verdict yet")
