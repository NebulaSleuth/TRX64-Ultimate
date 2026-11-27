#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make a stand-in for a Verilog module: the same header (parameters and ports), every output idle (0). For the blocks a VIC-X build
leaves out (designs/c64_basic/build.tcl TRX_CUT).  vicx_stub.py <source.v> <module> <stub.v>"""
import re, sys

src, mod, out = sys.argv[1:4]
s = open(src, encoding="utf-8").read()
i = re.search(r"^module\s+" + mod + r"\b", s, re.M).start()
depth, j, seen = 0, i, False
while True:
    c = s[j]
    if c == "(":
        depth += 1; seen = True
    elif c == ")":
        depth -= 1
    elif c == ";" and depth == 0 and seen:
        break
    j += 1
hdr = s[i:j + 1]
body = re.sub(r"//[^\n]*", "", hdr)
# the port list is the last top-level parenthesis group
k, depth, start = len(body) - 1, 0, None
while k >= 0:
    if body[k] == ")":
        depth += 1
    elif body[k] == "(":
        depth -= 1
        if depth == 0:
            start = k; break
    k -= 1
ports = body[start + 1:body.rindex(")")]
wires, regs, cur, isreg = [], [], None, False
for part in ports.split(","):
    p = part.strip()
    m = re.match(r"(input|output|inout)\b(.*)", p, re.S)
    if m:
        cur, rest = m.group(1), m.group(2)
        isreg = "reg" in re.sub(r"\[[^\]]*\]", " ", rest).split()
    else:
        rest = p
    rest = re.sub(r"=.*", "", rest, flags=re.S)
    toks = re.sub(r"\[[^\]]*\]", " ", rest).split()
    if cur == "output" and toks:
        (regs if isreg else wires).append(toks[-1])
txt = ("// SPDX-License-Identifier: GPL-3.0-or-later\n// VIC-X build (TRX_CUT): " + mod + " left out to make room. The header of "
       + src.replace("\\", "/").split("/")[-1] + ", every output idle. Made by tools/vicx_stub.py.\n" + hdr + "\n")
for n in wires:
    txt += "    assign %s = 1'b0;\n" % n
if regs:
    txt += "    always @(*) begin\n" + "".join("        %s = 1'b0;\n" % n for n in regs) + "    end\n"
if not wires and not regs:
    sys.exit("no outputs found")
txt += "endmodule\n"
open(out, "w", encoding="utf-8", newline="\n").write(txt)
print(mod, "wires:", wires, "regs:", regs)
