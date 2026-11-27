#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Start demos on the board (REU image, then PRG) and print the text each has on the C64's screen. run_demo.py name [name ...]
The screen memory is read where the VIC-II's bank and matrix registers cannot be (I/O is not readable from here): every bank's
default matrix address is tried and the one with text shown."""
import base64, json, sys, time
sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 1)[0])
import c64u

def sc(c):
    c &= 0x7F
    return chr(c + 64) if 0 < c < 27 else chr(c) if 32 <= c < 64 else "."

def screen():
    """the lines of the default screen ($0400) that hold words"""
    import re
    b = b""
    for off in range(0, 1000, 200):             # the service gives 256 bytes a call at most
        st, d = c64u.call("GET", "/v1/machine:readmem", {"address": str(0x0400 + off), "length": "200"})
        b += base64.b64decode(json.loads(d)["result"]["data"])
    lines = ["".join(sc(c) for c in b[i:i + 40]) for i in range(0, 1000, 40)]
    return [l.strip() for l in lines if re.search(r"[A-Z]{4}", l) and l.count(" ") >= 4]

for n in sys.argv[1:]:
    st, d = c64u.call("POST", "/v1/ops/reu.load", {"path": f"/SD/vicx-demos/{n}.reu"}, timeout=300)
    ok = json.loads(d).get("code") == 0
    st, d = c64u.call("PUT", "/v1/runners:run_prg", {"file": f"/SD/vicx-demos/{n}.prg"})
    time.sleep(14)
    a = screen(); time.sleep(3); b = screen()
    st, d = c64u.call("GET", "/v1/state")
    ms = [s["value"] for s in json.loads(d)["state"] if s["name"] == "machine.state"]
    print(f"{n:10s} reu {'ok' if ok else 'FAILED'}  machine {ms[0] if ms else '?'}  text {'changes' if a != b else 'still'}: {b[:2]}", flush=True)
