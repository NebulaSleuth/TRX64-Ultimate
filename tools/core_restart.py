#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Start the VIC-X core afresh from its .cor on the board, with nobody at the machine: the core application's own "Return to host
menu" (through its UI service, /v1/ui/intent), then the host's /v1/boot for the entry whose path ends in the bundle's name.
A new bitstream is only in the FPGA after this (copying a .cor to the card changes nothing that runs).

  core_restart.py [--cor trx64vx.cor] [--upload dist/trx64vx.cor]
"""
import argparse, json, subprocess, sys, time, urllib.request, urllib.parse, urllib.error
sys.path.insert(0, __file__.replace("\\", "/").rsplit("/", 1)[0])
import c64u

ap = argparse.ArgumentParser()
ap.add_argument("--cor", default="trx64vx.cor")
ap.add_argument("--upload", default="")
a = ap.parse_args()
BASE = f"http://{c64u.HOST}"

def raw(method, path, data=None, timeout=8):
    req = urllib.request.Request(BASE + path, data=data, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()
    except Exception as e:
        return 0, str(e).encode()

def app():
    """'core', 'host' or '' (nothing answers)"""
    st, b = raw("GET", "/v1/ui/hello", timeout=4)
    if st == 200:
        try:
            return json.loads(b).get("app", "")
        except ValueError:
            return ""
    return ""

def intent(d):
    st, b = c64u.call("POST", "/v1/ui/intent", body=json.dumps(d).encode())
    return json.loads(b) if st == 200 else {"r": f"http {st}"}

def ui_state():
    st, b = c64u.call("GET", "/v1/ui/state")
    return json.loads(b)

if a.upload:
    r = subprocess.run(["curl", "-sS", "--connect-timeout", "8", "-T", a.upload, f"ftp://{c64u.HOST}/SD/cores/{a.cor}"], capture_output=True, text=True)
    if r.returncode:
        sys.exit("upload failed: " + r.stderr.strip())
    print("uploaded", a.upload)

who = app()
if who == "core":
    intent({"do": "open", "menu": True}); time.sleep(1.0)
    intent({"do": "key", "key": "f8"}); time.sleep(1.0)
    it = [i for i in ui_state().get("items", []) if "return_to_host" in i["id"]]
    if not it:
        sys.exit("the menu has no Return to host menu entry")
    try:
        r = intent({"do": "activate", "item": it[0]["id"]})
        print("return to host:", r.get("r"), r.get("why", ""))
        if r.get("r") == "asked":
            time.sleep(0.5)
            print("answer:", intent({"do": "answer", "q": r.get("q", ""), "choice": "yes"}).get("r"))
    except Exception as e:                  # the FPGA reconfigures: the request gets no answer when it works
        print("return to host: no answer (the board is reconfiguring)")
elif who != "host":
    print("nothing answers on", c64u.HOST, "- waiting for the host")

# the host comes up after the FPGA reconfigures
t0 = time.time()
while time.time() - t0 < 90:
    time.sleep(2)
    if app() == "host":
        break
else:
    sys.exit("the host did not come up in 90 s")
time.sleep(2)
st, b = raw("GET", "/v1/status")
menu = json.loads(b).get("menu", [])
idx = [i for i, e in enumerate(menu) if str(e.get("path", "")).lower().endswith("/" + a.cor.lower())]
if not idx:
    sys.exit("the host's menu has no entry for " + a.cor + ": " + ", ".join(str(e.get("path")) for e in menu))
e = menu[idx[0]]
n = e.get("index", idx[0])
print("host entry", n, e.get("name"), e.get("path"), e.get("state"), "startable" if e.get("startable", True) else "NOT startable")
st, b = raw("POST", "/v1/boot", data=urllib.parse.urlencode({"index": n}).encode())
print("boot:", st, b[:160].decode("utf-8", "replace"))
t0 = time.time()
while time.time() - t0 < 120:
    time.sleep(3)
    if app() == "core":
        break
else:
    sys.exit("the core did not come up in 120 s")
# the application is up; the machine is released a little later
time.sleep(12)
st, b = c64u.call("GET", "/v1/state")
ms = [s["value"] for s in json.loads(b)["state"] if s["name"] == "machine.state"]
print("core up, machine", ms[0] if ms else "?")
