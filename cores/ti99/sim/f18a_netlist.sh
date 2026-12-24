#!/bin/sh
# The F18A (rtl/src/f18a, VHDL) as a Verilog netlist for the benches: GHDL's --synth. f18a_version.vhd is replaced by sim/f18a_version_stub.vhd (its 1024-element
# initial-value aggregate does not elaborate in GHDL; the stub is what the original's outputs are once the banner is over). Needs ghdl (7.0 dev, oss-cad-suite).
#   sh cores/ti99/sim/f18a_netlist.sh [OUTDIR]     -> OUTDIR/f18a_core.v (default sim/build)
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-${OUT:-$here/build}}
mkdir -p "$out"
wk=$(mktemp -d)
S=$here/../rtl/src/f18a
files="$(ls $S/*.vhd | grep -v f18a_version.vhd) $here/f18a_version_stub.vhd"
cd "$wk"
ghdl -i --std=08 -fsynopsys --workdir="$wk" $files
ghdl -m --std=08 -fsynopsys --workdir="$wk" f18a_core > /dev/null
# --latches: f18a_tiles.vhd infers two latches (tpgoffset_s, t40_hpo_s) as the original does
ghdl --synth --latches --std=08 -fsynopsys --workdir="$wk" --out=verilog f18a_core > "$out/f18a_core.v" 2> "$out/f18a_netlist.log"
# a signal named after a SystemVerilog keyword (VHDL "byte" in the GPU): renamed so that -g2012 / Verilator read the netlist
sed -i 's/\bbyte\b/byte_s/g' "$out/f18a_core.v"
# a Xilinx FPGA starts every register at 0 (the original relies on it: power_on_trig, the GPU's state); a 4-state simulator starts them at x, so every plain reg gets "= 0"
sed -i -E 's/^(  reg (\[[^]]*\] )?[A-Za-z_0-9]+);/\1 = 0;/' "$out/f18a_core.v"
rm -rf "$wk"
echo "f18a netlist: $(wc -l < "$out/f18a_core.v") lines in $out/f18a_core.v"
