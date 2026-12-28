#!/usr/bin/env python3
"""Registers the TI-99/4A (a LARGE core, Jondalar/TRX64U-MultiCore#372) of this overlay in a TRX64U-MultiCore 0.3.10 tree (tag v0.3.10, 2395b4d8).
Run from the root of the tree the overlay was copied into:  python3 cores/ti99/tools/register_ti99.py
Idempotent: an edit already made is skipped; otherwise it must match exactly once (else the script stops naming the file and the text, and writes nothing).
From 0.3.5 on the host's tree holds no TI-99/4A any more (T315: the core lives in its own repository), so nothing of an old one has to go and the ROM rows
come from the .cor. The one edit:
  host/layers.txt   ignore: cores/ti99 (a large core is in no layer key, as cores/diag)
cores/ti99/mono/core.toml is the core's only descriptor (delivery cfw, lane large-ti99).
cores/ti99/mono/host is a copy of cores/vc20/mono/host (the same in v0.3.2, v0.3.3 and v0.3.7; v0.3.10 has no VC-20 any more): see its FROM."""
import os
import sys

ME = "register_ti99"
LAYERS = "host/layers.txt"

if not os.path.isfile("tools/core_toml.py") or not os.path.isfile(LAYERS):
    sys.exit("%s: run from the root of the TRX64U-MultiCore tree (v0.3.10)" % ME)
if os.path.isfile("contract/VERSION") or os.path.exists("cores/ti99/core.toml"):
    sys.exit("%s: this is a tree older than 0.3.5 (it has the partial cores' contract/VERSION or a TI-99/4A of its own); this overlay needs v0.3.10" % ME)
for p in ("cores/ti99/mono/core.toml", "cores/ti99/mono/build_mono.tcl", "cores/ti99/mono/host/FROM", "cores/ti99/app/sdk.toml",
          "cores/ti99/layer2_ti99.v", "cores/ti99/rtl/trx/ti99_crom_cache.v"):
    if not os.path.isfile(p):
        sys.exit("%s: missing %s (overlay not copied in?)" % (ME, p))

with open(LAYERS, encoding="utf-8", newline="") as f:
    t = f.read()
lines = t.splitlines()
if "cores/ti99" in lines:
    print("no changes")
    sys.exit(0)
if lines.count("cores/diag") != 1:
    sys.exit("%s: %s: the line cores/diag is there %d times (want 1)" % (ME, LAYERS, lines.count("cores/diag")))
i = lines.index("cores/diag")
lines.insert(i + 1, "cores/ti99")
with open(LAYERS, "w", encoding="utf-8", newline="") as f:
    f.write("\n".join(lines) + "\n")
print("changed:", LAYERS, sep="\n  ")
