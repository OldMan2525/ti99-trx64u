#!/bin/sh
# The A/V port's scan-out of the F18A's picture (tb_avscan.v): this core's mono/host/av_rgb.v against the host's file. Run from the root of a TRX64U-MultiCore tree with the overlay in it, or with
# TRX=<that tree>. sh cores/ti99/sim/run_avscan.sh   (Verilator 5: under a minute; iverilog: more than ten)
set -e
here=$(cd "$(dirname "$0")" && pwd)
T=${TRX:-$here/../../..}
out=${OUT:-$(mktemp -d)}
sed 's/^module av_rgb /module av_rgb_ref /' "$T/host/av_rgb.v" > "$out/av_rgb_ref.v"
grep -q '^module av_rgb_ref ' "$out/av_rgb_ref.v"
f="$here/tb_avscan.v $here/../mono/host/av_rgb.v $out/av_rgb_ref.v $T/cores/common/av_port.v"
if verilator --version 2>/dev/null | grep -q 'Verilator [5-9]'; then
  verilator --binary --timing -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --top-module tb -Mdir "$out/o" $f > "$out/build.log" 2>&1 || { tail -20 "$out/build.log"; exit 1; }
  "$out/o/Vtb" | grep -v finish | tee "$out/log"
else
  iverilog -g2012 -s tb -o "$out/tb" $f
  vvp -n "$out/tb" | grep -v finish | tee "$out/log"
fi
grep -q '^PASS' "$out/log"
