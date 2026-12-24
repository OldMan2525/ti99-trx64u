#!/bin/sh
# The whole ti99_core running a bank-switched cartridge from DDR2 (tb_cartcore.v). sh cores/ti99/sim/run_cartcore.sh
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
cd "$out"
iverilog -g2005 -s tb_cartcore -o cartcore.vvp $(ls $c/rtl/src/*.v $c/rtl/src/*/*.v) $here/f18a_core_stub.v $c/rtl/trx/*.v "$here/tb_cartcore.v"
vvp -n cartcore.vvp > cartcore.log
grep -E "FAIL|PASS|fetched" cartcore.log
grep -q "^PASS cartridge" cartcore.log
