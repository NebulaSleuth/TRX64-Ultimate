#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Talk to the TRX64 core application's REST service on the board.

The board's address comes from the environment variable C64U_HOST (a name or an address, e.g. 192.0.2.10).
The token is read from the file named by C64U_TOKEN_FILE, by default dist/c64u-token.json (the reply of
POST /v1/ui/grant); it is sent only to the board and never printed."""
import json, os, sys, urllib.request, urllib.parse, urllib.error
from pathlib import Path
HOST = os.environ.get("C64U_HOST", "").strip()
if not HOST:
    sys.exit("set C64U_HOST to the board's name or address")
_TOKEN_FILE = Path(os.environ.get("C64U_TOKEN_FILE") or Path(__file__).resolve().parent.parent / "dist" / "c64u-token.json")
TOKEN = json.loads(_TOKEN_FILE.read_text(encoding="ascii", errors="ignore").strip().lstrip("﻿"))["token"]

def call(method, path, params=None, body=None, timeout=20):
    url = f"http://{HOST}{path}"
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, data=body, method=method, headers={"X-Trx-Token": TOKEN})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()

if __name__ == "__main__":
    m, p = sys.argv[1], sys.argv[2]
    params = dict(a.split("=", 1) for a in sys.argv[3:])
    st, data = call(m, p, params or None)
    print(st, data[:int(4000)].decode("utf-8", "replace"))
