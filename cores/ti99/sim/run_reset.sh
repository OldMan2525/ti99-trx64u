#!/bin/sh
# Issue #280: the whole ti99_core with a stand-in console ROM, reset with and without the menu's hold (tb_reset.v). sh cores/ti99/sim/run_reset.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
cd "$out"
iverilog -g2005 -s tb_reset -o reset.vvp $(ls $c/rtl/src/*.v $c/rtl/src/*/*.v) $here/f18a_core_stub.v $c/rtl/trx/*.v "$here/tb_reset.v"
vvp -n reset.vvp > reset.log
grep -E "FAIL|PASS|before|after" reset.log
grep -q "^PASS reset" reset.log
