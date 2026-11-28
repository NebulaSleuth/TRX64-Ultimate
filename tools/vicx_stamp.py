#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Write what a VIC-X bundle was built from into its manifest (record 1 of a large .cor), or print a bundle's manifest.

  vicx_stamp.py <file.cor> key=value [key=value ...]     add or replace manifest keys (the keys this tool may set start with vicx_)
  vicx_stamp.py <file.cor>                               print the manifest and the records' types and sizes

The manifest is JSON and is not covered by a hash (the records it names are, each by its <part>_sha256), and the host reads the keys it
knows by name, so keys of our own ride along. Nothing else of the file changes.
"""
import json, struct, sys

MAGIC = b"TRXCOR01"

def records(blob):
    if blob[:8] != MAGIC:
        sys.exit("not a .cor")
    recs, pos = [], 12
    while pos < len(blob):
        t, n = struct.unpack("<II", blob[pos:pos + 8])
        recs.append([t, blob[pos + 8:pos + 8 + n]])
        pos += 8 + n
    if not recs or recs[0][0] != 1:
        sys.exit("the first record is not the manifest")
    return recs

path, sets = sys.argv[1], sys.argv[2:]
recs = records(open(path, "rb").read())
m = json.loads(recs[0][1])
if not sets:
    print(json.dumps(m, indent=1, sort_keys=True))
    print("records:", ", ".join("%d (%d bytes)" % (t, len(v)) for t, v in recs))
    sys.exit(0)
for kv in sets:
    k, _, v = kv.partition("=")
    if not k.startswith("vicx_"):
        sys.exit("only vicx_* keys are set here: " + k)
    m[k] = v
recs[0][1] = json.dumps(m, sort_keys=True, separators=(",", ":")).encode()
body = b"".join(struct.pack("<II", t, len(v)) + v for t, v in recs)
open(path, "wb").write(MAGIC + struct.pack("<I", len(body)) + body)
print(path, "stamped:", " ".join(sets))
