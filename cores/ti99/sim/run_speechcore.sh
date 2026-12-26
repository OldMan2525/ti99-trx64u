#!/bin/sh
# The whole ti99_core talking to its speech synthesizer, with speech on and off (tb_speechcore.v). sh cores/ti99/sim/run_speechcore.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
cd "$out"
for on in 1 0; do
  iverilog -g2005 -s tb_speechcore -Ptb_speechcore.ON=$on -o speechcore.vvp $(ls $c/rtl/src/*.v $c/rtl/src/*/*.v) $here/f18a_core_stub.v $c/rtl/trx/*.v "$here/tb_speechcore.v"
  vvp -n speechcore.vvp > speechcore$on.log
  grep -E "^speech|FAIL|PASS" speechcore$on.log
  grep -q "^PASS speech" speechcore$on.log
done
