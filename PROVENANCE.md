# Provenance

| Part | From | Terms |
|---|---|---|
| `cores/ti99/rtl/src` | [zeldin/Mega99](https://github.com/zeldin/Mega99) commit `82ce2157f62688eb0cd58332b52eba0eeed77538`; changes in `cores/ti99/rtl/mega99-trims.patch`, per-file sha256 in `cores/ti99/rtl/NOTICE` | LGPL-3.0 |
| `cores/ti99` (rtl/trx, app, sim, mono, tools, layer2) | the TI-99/4A port by OldMan2525 in his fork of TRX64U-MultiCore, branch `ti99-peripherals` commit `aad4aecb` (test build 5), moved onto host tag `v0.3.3` (`4bcf94c0`) | GPL-3.0-or-later |
| `cores/ti99/rtl/src/f18a` | [dnotq/f18a](https://github.com/dnotq/f18a) commit `431896319fb64fa1b42811222f7a19c9b594669b` (V1.9, Matthew Hagerty); changes in `cores/ti99/rtl/f18a-changes.patch`, licence `cores/ti99/rtl/src/f18a/LICENSE-F18A.txt`, description in `cores/ti99/rtl/NOTICE` | BSD-3-Clause |
| `cores/ti99/mono/host` | TRX64U-MultiCore `cores/vc20/mono/host` (release v0.3.2, identical in v0.3.3 and v0.3.7; v0.3.10 has no VC-20 any more), edits listed in its `FROM` | GPL-3.0-or-later (host project) |

Changes for v0.3.3: `cores/ti99/tools/register_ti99.py` (registers the large core in a v0.3.3 tree); the app's unit tests merged with v0.3.3's
(Power cycle / Power off in F8, T305) and their goldens regenerated; `mono/core.toml` version 0.3.3.

Changes after 0.3.7 (speech, Fit): `rtl/trx/ti99_vsp.v`, `rtl/trx/ti99_drvmux.v` (ours), Mega99's `tms5200_crom.v` and `tms5200_prom.v` with their tables inline, `mainboard.v` INCLUDE_VSP = 2; `mono/host/av_rgb.v`, `hdmi_out.v`,
`top.v` (r_fit). No speech ROM is included.

Changes for 0.3.7: the overlay moved from host v0.3.3 to v0.3.7 (d33b827f, SDK 0.7.2): `register_ti99.py` for that tree, `mono/core.toml` without `contract`, `app/sdk.toml` without the block `partition`, the app's
tests follow the host's (`menu_build`, `screensvc.cc`; no `ti99_romreq`, the host has no table rows of this core any more). The version is the host's, as README.md "Versioning" says; the F18A was prepared as 0.3.4.

Changes for 0.3.10: the overlay moved from host v0.3.7 to v0.3.10 (2395b4d8), the app linked from SDK 0.9.0: `register_ti99.py` for that tree (its anchor is `cores/diag`, the VC-20 has left the tree), version, the speech ROMs' names in
`mono/core.toml`. No change of the core's own gateware for the move; the host's vendored `slip_encoder.vhd` (WiFi, `tools/patches/gideon/0008`) is new in a build on v0.3.10.

Changes for 0.4.0: the overlay moved to host v0.4.0 (bc311c3b), the app linked from SDK 0.10.0, files for the XC7A50T and the XC7A100T. No change of the gateware.

Changes for the F18A (Jondalar/TRX64U-MultiCore#442): `cores/ti99/rtl/src/f18a` (the F18A), `rtl/trx/ti99_f18a.v` (the bridge, ours), `ti99_pixw.v` / `ti99_core.v` / `mainboard.v`
(the second picture writer, the chip choice, the chip's ports), `tms9918_vdp.v` (sprite task written inline), the app's Video chip setting, the benches in `cores/ti99/sim`;
`mega99-trims.patch` is regenerated against Mega99 `82ce2157f62688eb0cd58332b52eba0eeed77538`.

## F18A files: sha256 of the original (dnotq/f18a `431896319fb64fa1b42811222f7a19c9b594669b`, line ends as in the clone: CRLF) and of the file as vendored

| File | Original | As vendored |
|---|---|---|
| `f18a_color.vhd` | `653e7d4ea126aae81823a13c8b961b0e8ca7d8fe5627af4a71c0272b02a2aca0` | `2738e141f9d6ce8847b1641f9a20be58a4f761cd4ac926278a7c558e33dafe3e` |
| `f18a_core.vhd` | `db88999b903b68eeb2d108c57be3fcef671c9085ae7273e9da66e219a498bb0b` | `bd75032dc4adb5b69ca7c3a0e0585236511f11dadc70c8c18c96eedbf88981ee` |
| `f18a_counters.vhd` | `0d50b99601e7ee295fad4d6702b0795f250329fefaff431f45fc43dc6da683a1` | `34532dd32ac2c97f93900d14eccd67c4f44c9352ddb8e4396d00573bb78e4f68` |
| `f18a_cpu.vhd` | `3174d112976286f3caa0062e15e6bb51841af1f409ef7753bc47692002f36391` | `10aacc2e53974d8dad409863c20115f1623e4f96247868a45ee594173d9cacd5` |
| `f18a_div32x16.vhd` | `5e4a00a8385a8622ba57d107c8cb1d6fdaae4d56bcc9f3f461666649f3def2f3` | unchanged |
| `f18a_gpu.vhd` | `ffea6c5a5557e06a4089f549710a166d8677e1035d143352ce52a23f49e55471` | unchanged |
| `f18a_single_port_ram.vhd` | `58efa919b54153a7a07dab346bec1bf401552289a01d4a6018e555d34e139b25` | unchanged |
| `f18a_sprites.vhd` | `717162a0b3a2dff78c5d7904090587dfe914939297c05e0a604ebb398704650e` | unchanged |
| `f18a_tile_linebuf.vhd` | `4a32b6df5822c611b3dc570af9dafc33f669e93d9b0c57a8f894daeff6cfc0f1` | `afc71f53116d8d895bb20aa9d71f81938675c416407215b010c3fb1bbd3b90b0` |
| `f18a_tiles.vhd` | `8725073cb8f2e99ce06dce4baaa3eb0eee83fedf6e7bd63dd493cf1517910a07` | unchanged |
| `f18a_version.vhd` | `4e8aee5d54380f241f7c8ff990e189b7ff3e4cc8e3c593fe30df15f47c87586c` | `54a8be66f944bd2d23e1325198d163317abf1897b01d74021ef9660285c63ad3` |
| `f18a_vga_cont_640_60.vhd` | `2553e9e2ba1751a185c357c6c1ca5ef1dfb1fce8182700c0b3d9f5035428a46b` | `ed727420250441e3454f40ad39b46febac9f75f604bde8f9d1a51a047984ba74` |
| `f18a_vram.vhd` | `018c8adc79c96e08dc8c0b54b9642a928ed5bfdb96555ce36210c2976db4dc10` | unchanged |

Not vendored: `f18a_top.vhd`, `f18a_brd_v13.ucf`, `README.md` (the stand-alone board's wrapper, pins and text).
