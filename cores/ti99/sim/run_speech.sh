#!/bin/sh
# The speech synthesizer with its ROM in DDR2 against Mega99's own with block RAM (tb_speech.v). sh cores/ti99/sim/run_speech.sh   (Verilator 5: two minutes; iverilog: much longer)
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
f="$(ls $c/rtl/src/tms5200/*.v) $c/rtl/trx/ti99_vsp.v $c/rtl/trx/ti99_drvmux.v $here/tb_speech.v"     # Verilog 2005: tms5200_vsp.v has a port called "int"
if verilator --version 2>/dev/null | grep -q 'Verilator [5-9]'; then
  verilator --binary --timing -O3 +1364-2005ext+v -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN -Wno-TIMESCALEMOD --x-initial 0 --top-module tb -Mdir "$out/speech_o" -o Vtb $f \
    > "$out/speech_build.log" 2>&1 || { tail -20 "$out/speech_build.log"; exit 1; }
  "$out/speech_o/Vtb" | grep -v finish | tee "$out/speech.log"
else
  iverilog -g2005 -s tb -o "$out/speech.vvp" $f
  vvp -n "$out/speech.vvp" | grep -v finish | tee "$out/speech.log"
fi
grep -q '^PASS speech' "$out/speech.log"
