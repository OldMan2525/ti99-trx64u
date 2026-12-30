# TI-99/4A for TRX64U-MultiCore

TI-99/4A core for the "TRX64U-MultiCore" host by Alex Damhuis (Jondalar) on the C64 Ultimate / U64 Elite II, ported from
[zeldin/Mega99](https://github.com/zeldin/Mega99) (LGPL-3.0) by OldMan2525. Design notes: [`cores/ti99/README.md`](cores/ti99/README.md).

From host 0.3.3 the TI-99/4A lives here, as a **large core** with its own app (Jondalar/TRX64U-MultiCore#372); MultiCore's DFX TI-99/4A
(0.3.0 to 0.3.3) is retired. **Status: experimental.**

## Install
Download the file for your FPGA from the [Releases](../../releases/latest) page: `ti99.cor` for the XC7A50T (C64 Ultimate), `ti99_100T.cor` for the XC7A100T (not tested on hardware yet; the host refuses the
other one). Copy it as `ti99.cor` to the stick's cores folder, in place of any earlier TI-99/4A build. Built for host 0.4.0.

## ROMs (not included)
No ROM is in this repository or in the `.cor`. Put your own in `/cores/ti99/roms/` on the stick, with the names of MAME's sets:

| File | Size | Needed for |
|---|---|---|
| `994a_rom_hb.u610`, `994a_rom_lb.u611` | 4 KB each | the console (required) |
| `994a_grom0.u500`, `994a_grom1.u501`, `994a_grom2.u502` | 6 KB each | the console (required) |
| `fdc_dsr.u26`, `fdc_dsr.u27` (MAME set `ti99_fdc`) | 4 KB each | disks (optional; without them DSK1-3 don't exist) |
| `cd2325a.vsm`, `cd2326a.vsm` (MAME set `ti99_speech`) | 16 KB each | speech (optional; without them programs find no speech synthesizer). One 32 KB `spchrom.bin` works too |

## What it does
- Cartridges `.rpk` (MAME), `.m99` (MiSTer) and `.bin` sets, up to 2 MB of ROM (FinalGROM-sized images), kept in DDR2 behind a 4 KB cache.
- Disk drives DSK1-DSK3: V9T9 `.dsk` images (90-360 KB), read and write; "Create blank TI disk".
- Cassette CS1: plays `.tap` and `.wav`; `SAVE CS1` is recorded and "Tape: Save recording" writes a `.tap`.
- Video system setting: NTSC (60 Hz, default) or PAL (50 Hz) on HDMI; the A/V port's menu is 60 Hz either way.
- Video chip setting: the TMS9918A (default, as before) or the **F18A** (see below).
- Speech synthesizer setting: On (default) or Off, taken at the next reset. The TI speech module's TMS5200, from Mega99; its vocabulary ROM is yours to add (above) and is kept in DDR2. Heard on a C64 Ultimate in the F18A Karts demo (0.3.10).
- Joysticks: the C64U's two DB9 ports and USB pads (Xbox-style; "Pad map", "Map buttons" in the Input tab).

Known limits: cartridges over 2 MB are refused; no GROM-emulating boards (`gromemu`), nothing written back to a cartridge's flash; the F18A has the limits
listed under "F18A" below; "CPU speed: Fast" breaks tape loading and saving.

## F18A
The F18A is Matthew Hagerty's enhanced replacement for the TMS9918A video chip. For you it means:
- **A sharper picture.** The F18A draws its own 640x480 picture at 60 Hz (the TMS9918A's is 280x240); software written for the TMS9918A looks the same, drawn twice as large
  inside a border. The Scale setting of the core menu works as for every core (Integer, Fit, Fill).
- **Programs written for the F18A run.** Once a program unlocks the F18A's extra registers (it writes register 57 twice with a value from >1C to >1F; a program that does not stays in
  TMS9918A mode) it gets the F18A's features: 64 palette entries of 12 bit, enhanced colour modes with 2, 4 and 8 colours per tile or
  sprite, a second tile layer, scrolling, a bitmap layer, 30 text rows, 80 column text, up to 32 sprites on a line, and the GPU (a small TMS9900-like processor in the chip).
- **Where it is.** Core menu, Settings, Video tab: **Video chip**, TMS9918A or F18A. The chip is chosen while the machine resets, so a change takes effect at the next
  reset (Reset, Reload ROMs, loading a cartridge that resets). The TMS9918A stays the default. With it the machine does what 0.3.3 does (the TMS9918A's logic is the same
  netlist, the F18A is held in reset). The F18A is in the bitstream whichever chip is chosen, and that costs 3,052 LUTs (17,731 to 20,783 of 32,600), 9 block RAM tiles (68 of 75, 7 left)
  and the worst setup slack went from 0.137 to 0.160 ns (docs/f18a.md, section 6).
- **Up to 32 sprites on a line.** The F18A board's factory setting (jumper USR1 on), which F18A programs may count on: all sprites of a line are shown, in programs for the TMS9918A too,
  and the fifth-sprite flag is still set as the TMS9918A sets it. A program can set a lower limit with register 30.
- **A reset brings the default colours back**, whatever palette the program before it had loaded (the original board keeps the palette until it is switched off).
- **Not supported.** The F18A's SPI flash is not there (its reads return zeros; the flash updater tools and anything that boots from that flash do not work); the
  "simulated scan lines" option is off; the F18A keeps its own 59.97 Hz raster and does not follow the Video system setting (NTSC / PAL changes the HDMI rate only); the
  F18A's own power-on banner (version text, top left) shows for about six seconds after every reset (the banner of the original, unchanged).
- **Limits with the F18A.** The still picture of Freeze and of the overlay shows an old buffer of the picture ring (the SDK cannot be told which buffer the F18A's picture is in; docs/f18a.md section 8,
  item 9). The A/V port shows every second line of the 640x480 picture (each line of the machine once, 240 lines, as sharp as the TMS9918A's); a program with 480 different lines (the F18A's 9938 modes) shows half of them there. A CRT hides the outermost lines behind its bezel (about 8 at the top and 8 at the bottom on a Commodore 1702): only border for the usual 192 line picture, but a program that
  fills all 240 lines (the F18A's 30 rows, F18A Karts) loses them there; HDMI shows them all. The setting **F18A on A/V port** (Video tab): Sharp (default) as described, or Fit, which leaves out one line in 15 so that the whole picture is seen (nothing is averaged, but text looks slightly uneven).
  The core menu's report page shows the TMS9918A's VDP address, which does not move with the F18A.
  Freeze stops the CPU but not the F18A: a GPU program that is running goes on and can change the picture and the video memory while the machine is frozen.
- **Tested so far.** A first test on a C64 Ultimate (2026-12-23): TI BASIC runs with the F18A and all 15 screen colours are right; F18A Karts runs; the title screen is sharp on the A/V port (Commodore 1702) with either chip,
  in the same colours. The rest is checked in simulation (docs/f18a.md sections 6 to 9); more F18A software, repeated switches between the chips and Freeze are on the board test list, `cores/ti99/docs/f18a-board-test.md`.

## Building
This repository is an overlay, not a full checkout. You need a [TRX64U-MultiCore](https://github.com/Jondalar/TRX64U-MultiCore) checkout at tag
`v0.4.0` and the host's build tools (Vivado 2024.1), then, from the root of that checkout:

```
cp -r <this repo>/cores/ti99 cores/                 # the core, its own app (cores/ti99/app) and its large-core build (cores/ti99/mono)
python3 cores/ti99/tools/register_ti99.py           # registers the large core in the v0.4.0 tree; idempotent
cores/ti99/mono/build.sh                            # bitstream for the XC7A50T (see its header for --pack-cor and the .cor); for the XC7A100T tools/mono_part.py of the tree exchanges the chip
```
`cores/ti99/mono/host/` is a copy of the host's large-core files (`cores/vc20/mono/host` of v0.3.2, unchanged up to v0.3.7, the last host tree with a VC-20; see its `FROM`);
it keeps the host's terms.

## Versioning
Tag `vX.Y.Z` = built and tested against host `X.Y.Z`.

## Credits and licence
See [PROVENANCE.md](PROVENANCE.md) and [NOTICE](cores/ti99/rtl/NOTICE) (upstream URL and commit, changes, sha256 of every vendored file).
The machine (`cores/ti99/rtl/src`) is zeldin's Mega99 under LGPL-3.0 (`cores/ti99/rtl/src/LICENSE-Mega99.txt`). The F18A (`cores/ti99/rtl/src/f18a`) is Matthew Hagerty's, 3-Clause BSD (`cores/ti99/rtl/src/f18a/LICENSE-F18A.txt`; the text goes with every release, in its notes). The rest of the repository
(the port, its app, the copy of the host's large-core files) is GPL-3.0-or-later ([LICENSE](LICENSE)), the host project's terms.
No ROM is part of this repository: rights holders who see a problem with any part listed here, please contact us and we remove it.
