# TI-99/4A core (experimental)

**Large core** (from v0.3.2 on, T284 / issue #321): one full bitstream with its own copy of the host (`mono/`, built by `mono/build.sh`,
descriptor `mono/core.toml`), started by the host menu like the other large cores; no partition, so it no longer depends on the host's key.

A community-built core, ported from [zeldin/Mega99](https://github.com/zeldin/Mega99) (LGPL-3.0) by [OldMan2525](https://github.com/OldMan2525) with Claude's help,
as an early effort and a proof that a core can be built on this host without the maintainers' involvement.
It is **experimental**: it boots to the TI title screen and TI BASIC and takes keyboard input on a C64 Ultimate. Everything
else below is untested or not done. No support is promised (see CONTRIBUTING.md).

## ROMs (not in the repository)
Copy the console ROM and the three GROMs to the stick, with the names of MAME's `ti99_4a` set:
`994a_rom_hb.u610`, `994a_rom_lb.u611` (console ROM, high and low bytes, 4096 bytes each),
`994a_grom0.u500`, `994a_grom1.u501`, `994a_grom2.u502` (6144 bytes each). A wrong size or a read-back mismatch is
reported in the core menu.

## What works (C64 Ultimate on release 0.2.0, 1920x1080 HDMI)
- Boot to the title screen, TI BASIC, typing and running programs; TMS9918 picture (280x240, 3x by default; the Scale setting fits or fills the screen).
- Keyboard, mapped by the symbols printed on the C64 keys: `Shift+2` is `"`, `Shift+7` is `'`, `Shift+8` / `Shift+9` are `(` `)`,
  `Shift+/` is `?`, `Shift+:` / `Shift+;` are `[` `]`, `:` and `+ - * @ ^` as printed. C= is FCTN (C= + P is also `"`),
  CTRL is CTRL, left-arrow is QUIT (FCTN+=), DEL / Shift+DEL are DEL / INS, HOME is BEGIN, RUN/STOP is CLEAR, cursor keys as FCTN+S/D/E/X.
- Host features of the generic application: reset, reload ROMs, settings menu, hotkey to the host menu.

## Loading and saving programs (new in this branch, not yet tried on a board)
- **Disk (DSK1-DSK3):** Mega99's TI disk controller (FD1771) with the app as its service processor. Needs the controller's DSR from MAME's `ti99_fdc`
  set on the stick: `fdc_dsr.u26` and `fdc_dsr.u27` (4,096 bytes each; optional, without them the console does not see the controller). Images are V9T9
  sector dumps (`.dsk`, SSSD 90 KB to DSDD 360 KB, read as Mega99 reads them); writes go straight into the file. In the Library a `.dsk` offers
  Mount DSK1 / DSK1 and reset / DSK2 / DSK3; "Create blank TI disk" makes an initialised 90 KB SSSD disk. Setting "Disk controller" (On by default).
  In BASIC: `SAVE DSK1.NAME`, `OLD DSK1.NAME`; Editor/Assembler and Extended BASIC load from disk as on the real machine.
- **Cassette (CS1):** `.tap` (the byte stream Mega99 records, leader added on play) and `.wav` (PCM 8/16 bit, mono/stereo, 2-48 kHz). "Insert tape (CS1)"
  makes it ready; it runs only while the TI's motor is on, so `OLD CS1` and pressing ENTER at "PRESS CASSETTE PLAY" is all. `SAVE CS1` is recorded
  (the cassette output decoded into bytes); when the TI stops the motor the menu says how many bytes were recorded and "Tape: Save recording" writes a
  `.tap` (answer N to "CHECK TAPE"). "Tape: Rewind" plays the tape from the start again.
- **Cartridges:** "Insert cartridge and reset" on any of
  - `.bin` sets: `...C.bin` (ROM bank 0), `...D.bin` (bank 1), `...8.bin` / `...9.bin` (banked ROM, 9 = inverted order), `...G.bin` (GROMs 3-7,
    8 KB per GROM in the file); the other files of the set with the same name are loaded with the one picked.
  - MAME `.rpk` (zip with `layout.xml`; boards standard, paged, paged377, paged378, paged379i, minimem, mbx), read as Mega99 reads them.
  - MiSTer `.m99` (Tools/createImage.py: 100-byte header with the board type, then ROM and GROM).
  The ROM is kept in DDR2 (up to 2 MB, 256 banks: the FinalGROM 99 images fit) behind a 4 KB line cache in the core (`rtl/trx/ti99_crom_cache.v`, after the
  cartridge path of TRX64-Ultimate); the GROMs are the core's GROMs 3-7. "Remove cartridge" empties it.

## Not tested yet / not done
- The turbo and 32K RAM card settings. (Sound, joysticks, USB pad and speech work on the board; a report of 2026-12-17 calls the volume low.)
- Cartridges over 2 MB of ROM, GROM-emulating boards (gromemu), writing back to a cartridge's flash, the p-code card; the TIPI part is left out of the build.
- Speech (CFG b6): Mega99's TMS5200 with the vocabulary ROM in DDR2 at byte 0x1A00000 (`rtl/trx/ti99_vsp.v`), behind the cartridge cache's port (`rtl/trx/ti99_drvmux.v`). `sim/run_speech.sh` compares it clock by clock
  with Mega99's own block RAM version, `sim/run_speechcore.sh` lets the TMS9900 read the ROM's header in the whole core. Heard on a C64 Ultimate in F18A Karts (0.3.10, 2026-12-28).
- Disk, cassette and `.bin` cartridges are built and checked in simulation and in the app's unit tests only (see above).
- PAL / NTSC timing in all four System Modes (the clock follows the System Mode, but only one mode was run on a screen).

## How it is built
`cores/ti99/rtl/src` is Mega99 trimmed to fit the 13,600 LUT / 40 BRAM partition (diff in `rtl/mega99-trims.patch`, files and sha256 in `rtl/NOTICE`).
`rtl/trx` is ours: `ti99_win.v` (the app's ROM aperture to Mega99's wishbone map), `ti99_regs.v`, `ti99_keys.v`,
`ti99_pixw.v` (picture into the DDR2 frame buffer), `clkgen_nco.v` (clock enables that follow the System Mode), `ti99_tape.v` (the cassette deck at wishbone 0x7F0000), `ti99_core.v`.
The benches are in `sim/` (`iverilog -g2012`; the F18A's, `run_f18a.sh` and `run_f18a_core.sh`, take GHDL and Verilator, see docs/f18a.md section 7). The application side is the core's own app, `app/` (T280): `app/lib/ti99.cc` (ROM operations, hooks), `app/desc.toml` (menu data), `app/gateware.toml` (the register map), `app/sdk.toml` (what it is linked from), tests in `app/tests/`.

The host's ROM aperture hands the core block-relative addresses (CHAR 0x0000, KERNAL 0x2000, BASIC 0x4000); `ti99_win.v` undoes that and
the register `WBADD` (0x0A2) selects which GROM slot an image goes to. Anyone porting another core will meet this.

## Licence
Mega99 files: LGPL-3.0 (`rtl/src/LICENSE-Mega99.txt`). Our files: as in LICENSING.md. See `rtl/NOTICE` and PROVENANCE.md.

## F18A
What it is for a person, where the setting is and what is not supported: the repository's README.md. How it is built, what it costs and how it was tested: docs/f18a.md; rtl/NOTICE (licence and
changes); PROVENANCE.md (upstream commit, sha256 of every file).
`rtl/src/f18a` is dnotq/f18a with the changes in `rtl/f18a-changes.patch`; `rtl/trx/ti99_f18a.v` is the bridge between the machine's clock (sys_clk) and the F18A's 100 MHz clock (the CPU is held
until the F18A has taken the access); `ti99_pixw.v` has a second mode (640 x 480 straight from the F18A's RGB) and `ti99_core.v` picks the writer and the chip at reset (CFG b5). With
`INCLUDE_F18A = 0` in `mainboard.v` the machine is upstream's.

### App side
Settings, Video tab: **Video chip**, "TMS9918A" (default) or "F18A". The gateware reads it while the machine is in reset, so a change takes effect at the next reset (Reset, Reload ROMs, or a cartridge or disk that resets); the menu says so.
- TMS9918A: as before, the 280x240 picture, 3x.
- F18A: a 640x480 picture (the F18A's own 60 Hz VGA raster; 256x192 software is drawn 2x inside it with a border, the 80 column text mode fills the 640 width). The Scale setting works as for any core: Integer shows it 2x (1280x960) on 1080p and 1x on 720p, Fit and Fill scale it to the screen. The app puts the picture on the layer when the machine is released after a reset, and flips the four frame buffers itself (`ti99.service`, every 10 ms: the layer's back buffer follows FB_LATEST / FRAME_SEQ as for the TMS9918A's picture), so the menu, Freeze and a reset bring the right picture back.
- Not covered by the app: Video system (NTSC / PAL) is the HDMI rate only, as before; the F18A runs its own 60 Hz raster. When the menu closes the layer shows buffer 0 of the ring for up to one service tick (10 ms) before the newest frame is put on it (the video service cannot be told which buffer it showed).
- Limit: the still picture of Freeze and of the overlay is read from the buffer the video service believes is shown, which with the F18A is buffer 0 of the ring and not the newest frame. The SDK's `Video::poll` does not flip an alternative picture (`ti99.service` does it by writing the layer's back buffer, which the service's own record of the shown buffer does not follow); a change in the SDK is needed, docs/f18a.md section 8, item 9.
- A/V port: it shows the layer's buffer as for every core, so with the F18A the 640x480 picture, of which this core's scan-out sends every second line (240 lines, each line of the machine once). Seen sharp on a Commodore 1702; the monitor hides about 8 lines at the top and at the bottom. With "F18A on A/V port" = Fit (CFG b7, read by `mono/host/top.v`) the 240 lines go into 224 rows, one line in 15 left out.
- The report page's "VDP address" (`TI99_VDP_ADDR`) is the TMS9918A's address register; with the F18A chosen the TMS9918A gets no access and the value does not move.
