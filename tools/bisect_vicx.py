#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Find the test after which VRAM access is dead: run each test, then t05_ports as a probe (its round trip in VRAM needs the memory
path). Stops at the first test after which the probe fails. bisect_vicx.py [first test name substring]"""
import base64, json, sys, time
sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 1)[0])
import c64u
TESTS = """t07_palette t08_remap t10_bitmap t11_split t12_front t13_stride t14_transparent t15_tiles8 t16_tiles4 t17_scroll t18_bitmap4
t19_order t20_scroll_double t21_sprites t22_sprite_order t23_sprite_limits t24_collisions t25_wide t26_wide_split t28_dma""".split()
def run(t, wait=25):
    c64u.call("PUT", "/v1/runners:run_prg", {"file": f"/SD/vicx-tests/{t}.prg"})
    time.sleep(3)
    t0 = time.time()
    while time.time() - t0 < wait:
        time.sleep(1)
        st, d = c64u.call("GET", "/v1/machine:readmem", {"address": "1024", "length": "8"})
        s = base64.b64decode(json.loads(d)["result"]["data"])
        if s[:4] == bytes([16, 1, 19, 19]): return "PASS"
        if s[:4] == bytes([6, 1, 9, 12]): return "FAIL %c%c" % tuple((c + 64 if c < 27 else c) for c in s[5:7])
    return "no verdict"
print("probe at start:", run("t05_ports"), flush=True)
for t in TESTS:
    r = run(t, 12)
    p = run("t05_ports")
    print(f"{t:22s} {r:11s} probe {p}", flush=True)
    if p != "PASS":
        break
