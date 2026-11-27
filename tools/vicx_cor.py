#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Make a large .cor for a locally built c64_basic bitstream out of a released trx64u.cor: the bitstream (record 5) is replaced, the
manifest's bit_size / bit_sha256 / id / name / version / bit_commit follow, everything else (the application, icon, menu, files) stays
byte for byte. --id has to stay trx64u and --name TRX64U (the C64 descriptor has no core id, so the name is compared): the application starts a core only when the bundle id is the one of the core in the FPGA (coreapp start.cc). The result is read back with TRX64U-MultiCore's own checker (tools/cor_pack.py, --multicore names that checkout).

  tools/vicx_cor.py --cor trx64u.cor --bit build/c64_basic.bit --id trx64u --name TRX64U --version 0.3.1-vicx1 -o trx64vx.cor \
                    --multicore ../TRX64U-MultiCore-vicx
"""
import argparse, hashlib, json, struct, sys

MAGIC = b"TRXCOR01"
T_MANIFEST, T_BIT = 1, 5

ap = argparse.ArgumentParser()
ap.add_argument("--cor", required=True)
ap.add_argument("--bit", required=True)
ap.add_argument("--id", required=True)
ap.add_argument("--name", required=True)
ap.add_argument("--version", required=True)
ap.add_argument("--bit-commit", default="local")
ap.add_argument("--short", default="", help="the menu tile's short name, 1 to 4 of A-Z a-z 0-9 + / . (the manifest's \"short\"); the name itself has to stay TRX64U")
ap.add_argument("--multicore", required=True)
ap.add_argument("-o", "--out", required=True)
a = ap.parse_args()

blob = open(a.cor, "rb").read()
if blob[:8] != MAGIC:
    sys.exit("not a .cor")
recs, pos = [], 12
while pos < len(blob):
    t, n = struct.unpack("<II", blob[pos:pos + 8])
    recs.append([t, blob[pos + 8:pos + 8 + n]])
    pos += 8 + n
if recs[0][0] != T_MANIFEST or [r[0] for r in recs].count(T_BIT) != 1:
    sys.exit("expected a manifest first and one bitstream record (a large .cor)")
bit = open(a.bit, "rb").read()
m = json.loads(recs[0][1])
m.update(id=a.id, name=a.name, version=a.version, bit_commit=a.bit_commit, bit_size=len(bit), bit_sha256=hashlib.sha256(bit).hexdigest())
if a.short:
    m["short"] = a.short
for r in recs:
    if r[0] == T_BIT:
        r[1] = bit
recs[0][1] = json.dumps(m, sort_keys=True, separators=(",", ":")).encode()
body = b"".join(struct.pack("<II", t, len(v)) + v for t, v in recs)
out = MAGIC + struct.pack("<I", len(body)) + body
sys.path.insert(0, a.multicore + "/tools")
import cor_pack
cor_pack.parse(out)                      # the host's checks: IDCODE, hashes, map
open(a.out, "wb").write(out)
print(a.out, len(out), "bytes; bit", m["bit_sha256"][:16])
