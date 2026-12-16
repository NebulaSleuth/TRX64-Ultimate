# C64 with VIC-X: a core for the Commodore 64 Ultimate under MultiCore

**This repository is TRX64 Ultimate with VIC-X added, released as a core of its own.** It is based on
[Jondalar/TRX64-Ultimate](https://github.com/Jondalar/TRX64-Ultimate) and keeps that repository's whole
history: it started from commit `bd6e682` (`main` is that commit) and has upstream's release 0.4.2 (`1157c2e`)
merged in. Everything below the line is TRX64 Ultimate's own README, unchanged.

What the fork adds: [VIC-X](https://github.com/NebulaSleuth/VIC-X) version 1 (tile and bitmap layers, 64 sprites
with 16 on a line, the DMA engine and blitter, 128 KB of video RAM, XRAM with CPU windows) inside the `c64_basic`
core for the XC7A50T of the Commodore 64 Ultimate, with some of TRX64's own functions cut to make room
(the Timewarp ring, the UDP streams, the sampler, the cartridge write-back models, part of the debugger, the
analogue picture on the A/V port). It is tested on one board.

The core is released from two branches, because only one network fits next to VIC-X:

| Branch | Network | Bundle |
|---|---|---|
| `eth` | Ethernet (no WiFi) | `c64vicx-eth.cor` |
| `wifi` | WiFi (no Ethernet) | `c64vicx-wifi.cor` |

Both come from the common branch `c64vicx` and differ in `vicx.env` (and in the build reports kept under
`docs/vicx/builds/`). The bundle carries its own name ("C64 with VIC-X", id `c64vicx`, tile `VICX`) and is built
from this repository alone: bitstream, application and bundle by one command, `tools/vicx_release.sh`.

- Building and releasing, and keeping in step with upstream: `docs/vicx/RELEASE.md`.
- Notes: `docs/vicx/trx64u-port.md` (the study before the port),
  `docs/vicx/trx64u-50t-trial.md` (the builds, what was cut, what was measured on the board) and
  `docs/vicx/scaled-start-fraction.md` (the scaled copy's start fractions, CAP_BLIT bit 6).
- Origin and licence of the added files: `PROVENANCE.md` ("VIC-X") and `LICENSING.md`.
  VIC-X and this fork's own files are GPL-3.0-or-later, like TRX64 Ultimate's own code.
- Tools that drive a board over its REST service (`tools/c64u.py`, `run_demo.py`,
  `run_vicx_tests.py`, `core_restart.py`) take the board's address from the environment
  variable `C64U_HOST`.

---

# TRX64 Ultimate

A free, alternative firmware for the Ultimate 64 Elite II board and the Commodore 64 Ultimate
(Artix-7 XC7A50T): its own FPGA bitstream plus the Ultimate application on top of it.

**Not supported for now:** the new C64C Ultimate and the C77, with the Artix-7 XC7A100T. We are working on it.

This is *only* the firmware, *not* my [MultiCore project](https://github.com/Jondalar/TRX64U-MultiCore). You can flash this to your C64U / UE2 board
and use it instead of the original firmware. MultiCore will offer this as a guest core also.

Please be aware *DOING SO YOU ARE LEAVING THE WARRANTY SPACE OF COMMODORE & Gideon* !!! This is a choice you make.
I will by no means be responsible for a bricked board! If you want to be safe, get a USB Blaster or FT232H device.

# Reason for this Firmware

It is built to serve as a hardware-based runtime for [C64RE](https://github.com/Jondalar/C64ReverseEngineeringMCP)
in C64 projects: the real machine, with the inside view a reverse engineer needs from an emulator.

## Core features

- **Timewarp ring**: the machine state of every frame in DDR2; rewind, scrub, run forward from any frame.
- **State access and dump**: every core (CPU, VIC-II, SID, CIA, drive) readable while the machine runs or is paused.
- **Monitor** at machine level: breakpoints, stepping, memory and register access, locally and over RPC.
  It is part of the firmware: its RPC server (WebSocket JSON-RPC, TCP 4312) answers from boot, with no
  application loaded, and breakpoints stay armed while anything else runs.
- **App loader**: further functions come as loadable apps (`.u2a`) instead of being built into the firmware.
- **Cartridge abstraction**: a generic cartridge decoder driven by a mapping descriptor runs `.crt` images.
  A real cartridge in the expansion port runs live on the port, as on a C64; the `trex_crt` app dumps it
  to a `.crt` when you ask it to.
- **Turbo**: the 6510 at up to 63 cycles per C64 cycle.
- **8 SIDs** on Dag Lem's reDIP SID, with our own mixer and our own sampler, compatible with the Ultimate Audio interface.

## Compatibility

Where TRX64 Ultimate aims for the behaviour of Gideon Zweijtzer's Ultimate firmware, measured on his core:

- the C64 itself: CPU, VIC-II, CIAs, timing, PAL/NTSC, palettes, open bus;
- the Ultimate functions: 1541 emulation and D64, CRT cartridges, REU up to 16 MB, UCI, USB, SD,
  Ethernet (REST, FTP, telnet), the freeze menu on HDMI, audio and debug streams over UDP;
- booting from flash, the keyboard, joysticks, the case and keyboard LEDs.

Where it deliberately differs:

- **Video**: HDMI only, no analog video out.
- **Sound**: Dag Lem's reDIP SID instead of UltiSID. In many places it is closer to the real
  6581 and 8580 than UltiSID, so the sound differs from the original firmware's.
- **Lighting**: no LED strip or lighting effects (keyboard and case LEDs stay).
- **Cartridge I/O**: no internal I/O devices (UCI, REU, Ultimate Audio) in `$DE00-$DFFF` while a
  cartridge is active.
- **Gideon's unmodified application** does not run on this bitstream; it runs with its own app.

## More

- User manual: every menu, function and app: [docs/manual](docs/manual/README.md)
- Installing, backup and going back: [INSTALL.md](INSTALL.md)
- Building, loading, designs and board tests: [BUILD.md](BUILD.md)
- Reporting a fault, asking for a function, sending a patch: [CONTRIBUTING.md](CONTRIBUTING.md)
- Licences: [LICENSING.md](LICENSING.md); origin of every gateware block: [PROVENANCE.md](PROVENANCE.md)
- C64 Reverse Engineering (C64RE): https://github.com/Jondalar/C64ReverseEngineeringMCP
- Thanks: [THANKYOU.md](THANKYOU.md)
