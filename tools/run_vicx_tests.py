#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Run the VIC-X conformance tests (built with -D HW_RESULT) on the board: start the PRG (run_prg resets first) from the USB stick, read the verdict the
test writes to the top screen line (PASS, FAIL xx, or SKIP when the build lacks the CAP_FEAT2 feature the test is for).
The tests are VIC-X v2.0's (its t36 to t46); t06 and t09 need VICE's monitor. run_vicx_tests.py [name-substring ...]"""
import base64, json, sys, time
sys.path.insert(0, __file__.rsplit("\\", 1)[0].rsplit("/", 1)[0])
import c64u
DIR = "/SD/vicx-tests"
TESTS = """t01_locked t02_stock_unlock t03_unlock t04_id_caps t05_ports t07_palette t08_remap t10_bitmap t11_split t12_front t13_stride
t14_transparent t15_tiles8 t16_tiles4 t17_scroll t18_bitmap4 t19_order t20_scroll_double t21_sprites t22_sprite_order t23_sprite_limits
t24_collisions t25_wide t26_wide_split t27_windows t28_dma t29_palette_split t30_layer_low_colours t31_expand t32_remap t33_direction
t34_scaled t35_list t36_caps2 t37_port_offset t38_maths t39_opaque0 t40_hires t41_bitmap2 t42_text t43_pixblit t44_nobadlines
t45_fraction t46_dma_fault""".split()

def mem(addr, n):
    st, d = c64u.call("GET", "/v1/machine:readmem", {"address": str(addr), "length": str(n)})
    return base64.b64decode(json.loads(d)["result"]["data"])

def op(method, path, params=None):
    st, d = c64u.call(method, path, params)
    return st, d[:160].decode("utf-8", "replace")

HEX = {48 + i: "%d" % i for i in range(10)}
HEX.update({1 + i: "ABCDEF"[i] for i in range(6)})
want = sys.argv[1:]
for t in TESTS:
    if want and not any(w in t for w in want):
        continue
    # run_prg resets the machine itself (machine:reset asks for a confirmation on the board, so it is not used)
    st, r = op("PUT", "/v1/runners:run_prg", {"file": f"{DIR}/{t}.prg"})
    if st != 200:
        print(t, "run_prg:", st, r); break
    verdict = "no verdict after 25 s"
    time.sleep(3)                       # the reset clears the previous verdict off the screen
    t0 = time.time()
    while time.time() - t0 < 25:
        time.sleep(1)
        s = mem(1024, 8)
        if s[:4] == bytes([16, 1, 19, 19]):
            verdict = "PASS"; break
        if s[:4] == bytes([19, 11, 9, 16]):
            verdict = "SKIP"; break
        if s[:4] == bytes([6, 1, 9, 12]):
            verdict = "FAIL " + HEX.get(s[5], "?") + HEX.get(s[6], "?"); break
    print(f"{t:26s} {verdict}", flush=True)
