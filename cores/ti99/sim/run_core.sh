#!/bin/sh
# T259 D38: the whole ti99_core (no console ROM) at a System Mode (default 1 = NTSC): pix_y's raster as av_rgb.v reads it, the frame writer's rows. sh cores/ti99/sim/run_core.sh [MODE 0..3]
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
cd "$out"
iverilog -g2005 -s tb_core -Ptb_core.MODE=${1:-1} -o core.vvp $(ls $c/rtl/src/*.v $c/rtl/src/*/*.v) $here/f18a_core_stub.v $c/rtl/trx/*.v "$here/tb_core.v"
vvp -n core.vvp > core.log
grep -E "^ok|FAIL|PASS|T259|^frame" core.log
grep -q "^PASS ti99_core" core.log
