# F18A: board test

A C64 Ultimate or U64 Elite II with host 0.3.10 or later, the ROMs in `/cores/ti99/roms/` as in the README, `ti99.cor` (0.3.10; the core menu shows the version, an older one means the old file was started) copied over the old one in `/SD/cores/`. Done with 0.3.10 (C64 Ultimate,
2026-12-28): F18A Karts with its voice, Zaxxon plays well. Done with a 0.3.7 build (2026-12-23): TI BASIC with the F18A and a loop over the 15 screen colours; F18A Karts on HDMI and the A/V port (no voice: that build had no speech synthesizer);
the title screen on the A/V port (Commodore 1702) with both chips, sharp and in the same colours. No single results were noted for the other steps. Free programs (found by search, not opened by us; check the licence on each page):
- Riptide DX, a 16 KB cartridge with a TMS9918A mode and F18A day and dusk modes: https://github.com/jakeharvey/riptide-dx
- the F18A demos disk and the register documents in the AtariAge thread "F18A programming, info, and resources": https://forums.atariage.com/topic/207586-f18a-programming-info-and-resources
- F18A Karts: https://forums.atariage.com/topic/365566-f18a-karts-demo (source: Rasmus-M/f18a-karts on GitHub)
- Christmas Demo 99: https://github.com/StriderTR/XMAS99/releases/tag/v1.1

Steps (write down what you see after each; "ok" is enough):
1. Start the core with the default setting. The TI title screen comes up as in 0.3.3 (280 x 240 picture). Type a line in TI BASIC.
2. Core menu, Settings, Video tab: **Video chip** to F18A. The menu says the change takes effect at the next reset. Reset. The title screen comes back larger and sharper
   (640 x 480 raster, 2 x 2 per TI pixel, a border), and a small green banner with the F18A version shows at the top left for about six seconds.
3. Open and close the core menu, change Scale (Integer, Fit, Fill): the picture comes back every time, no stripe, no frame stuck. For up to a hundredth of a second after the menu closes the
   picture may be an older frame.
4. Freeze, as you use it with the other cores. **Expected with the F18A: the still picture behind the overlay may be an old frame or a frame that is being drawn**
   (docs/f18a.md section 8, item 9). Freeze stops the CPU, not the F18A: a running GPU program goes on. Say what you see (the current screen, an earlier one, a picture torn in two), then release Freeze: the picture must be live again.
5. Insert the cartridge Riptide DX and reset. Play a few seconds with the joystick: the picture moves smoothly, no tearing, no flicker of the sprites (up to 32 on a line
   are drawn unless the program sets a lower limit with register 30).
6. Start a program of the demos disk (mount the `.dsk` as DSK1, load it as its readme says): scrolling, the second tile layer, the 80 column screen and the enhanced colours
   each come up as the demo describes. Say which demo, and what looks wrong if anything.
   Then the F18A Zaxxon demo (issue #5): objects stay whole when several are on the same lines, no tile or sprite flickers. After a program that changes the palette, core menu, **Reset**
   (issue #4): the title screen has its normal colours (black text on cyan).
7. The switch between the chips. Set Video chip back to TMS9918A, reset: the 280 x 240 picture again, the same title screen as in step 1. Then F18A and reset, TMS9918A and reset, F18A and reset,
   TMS9918A and reset (five switches in a row, each with a reset). After each reset the picture of the chosen chip must be there within a second or two. A black or stuck picture, a picture of the
   other chip, or a flash of garbage lines after a switch is a failure; say after which switch. Do one of the switches while a program draws a lot (Riptide DX running) and one at the title screen.
8. With the F18A chosen, change Video system (NTSC / PAL): the HDMI picture rate changes, the picture stays the F18A's.
9. The A/V port (analogue out, a TV or a capture device): with the TMS9918A chosen, the picture as in 0.3.3. Then with the F18A chosen: the same title screen, as sharp as the
   TMS9918A's (every line of the machine once, 240 lines; a TV hides the outermost border lines and most of the version banner). Say whether the text is sharp, the picture steady and the colours
   right. Open the core menu with the F18A chosen, also with HDMI at 480p: the menu on the A/V port is whole, top and bottom.
10. Sound, keyboard and joystick work as in step 1 (the F18A touches the video path only).
11. **F18A on A/V port** (Settings, Video tab, takes effect at once), with the F18A chosen: Sharp as in step 9; Fit shows the whole height of F18A Karts on the 1702, nothing cut at the top or bottom, text a
    little uneven but not blurred. HDMI and the core menu do not change; with the TMS9918A the setting does nothing.
12. **Speech** (setting "Speech synthesizer", On by default, taken at the next reset). Needs your own `cd2325a.vsm` and `cd2326a.vsm`, or one `spchrom.bin`, in `/cores/ti99/roms/`. With a cartridge that speaks
    from the synthesizer's own vocabulary (Extended BASIC: `CALL SAY("HELLO")`): the word is clear, at the right pitch, not cut. F18A Karts: its voice is heard. Then with a large banked cartridge that speaks, if
    you have one: no crackle, no hang (the cartridge and the speech ROM share one DDR2 port). Setting Off and reset, and once with the ROM files taken away: no voice, and the program does not hang.

What to send back: the steps with ok or a sentence, the program names, and for a failure a photo of the screen and the core menu's report page. The report page's "VDP address" is the
TMS9918A's, so with the F18A it does not move: read nothing into it. PC, GROM address and the CPU registers are the machine's own and are of use.
