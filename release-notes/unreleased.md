Changes since v0.3.7-rc1 (the version number is set at the release)

1. **Speech synthesizer** (TMS5200, from Mega99), with either video chip. Setting "Speech synthesizer" (On by default, taken at the next reset). Needs your own `cd2325a.vsm` and `cd2326a.vsm` (MAME set `ti99_speech`,
   16 KB each), or one 32 KB `spchrom.bin`, in `/cores/ti99/roms/`; without them programs find no synthesizer. The ROM is kept in DDR2 and takes no block RAM; about 850 LUTs more (Yosys estimate).
2. **F18A on A/V port** (Video tab): Sharp (default, as in rc1) or Fit, which shows all of a full-height picture on a CRT by leaving out one line in 15. HDMI, the TMS9918A and the menu do not change.

Tested in simulation only: the synthesizer against Mega99's own, clock by clock; the TMS9900 reading the ROM through the whole core; both A/V modes. Not yet built with Vivado or tried on a board.
