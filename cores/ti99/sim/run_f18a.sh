#!/bin/sh
# The F18A benches (tb_f18a.sv, Verilator): the F18A behind its bridge (rtl/trx/ti99_f18a.v) next to the machine's TMS9918A, driven by the same CPU accesses;
# sim/f18a_bench.py writes the op files and checks the dumps. Needs ghdl, verilator, python3.
#   sh cores/ti99/sim/run_f18a.sh [SCENARIO...]      (default: all)       OUT=<dir> for the build/output folder
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out/dumps"
new=$(find "$c/rtl/src/f18a" "$here/f18a_version_stub.vhd" "$here/f18a_netlist.sh" -newer "$out/f18a_core.v" 2>/dev/null | head -1)
if [ ! -f "$out/f18a_core.v" ] || [ -n "$new" ]; then sh "$here/f18a_netlist.sh" "$out"; fi
cd "$out"
if [ ! -x vl_f18a/Vtb_f18a ] || [ "$here/tb_f18a.sv" -nt vl_f18a/Vtb_f18a ] || [ "$c/rtl/trx/ti99_f18a.v" -nt vl_f18a/Vtb_f18a ] || [ f18a_core.v -nt vl_f18a/Vtb_f18a ] || [ "$c/rtl/src/tms9918/tms9918_vdp.v" -nt vl_f18a/Vtb_f18a ]; then
  verilator --binary --timing -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD --x-initial 0 --top-module tb_f18a -Mdir vl_f18a -o Vtb_f18a \
    f18a_core.v $c/rtl/trx/ti99_f18a.v $c/rtl/src/tms9918/tms9918_wrapper.v $c/rtl/src/tms9918/tms9918_vdp.v $c/rtl/src/tms9918/tms9918_cpuifc.v $c/rtl/src/tms9918/tms9918_vdpram.v \
    $here/tb_f18a.sv > verilator.log 2>&1
fi
python3 "$here/f18a_bench.py" gen ops
list=${*:-$(python3 "$here/f18a_bench.py" list)}
fail=0
for sc in $list; do
  ./vl_f18a/Vtb_f18a +ops=ops/$sc.ops +out=dumps > dumps/$sc.log 2>&1
  python3 "$here/f18a_bench.py" check dumps $sc || fail=1
done
exit $fail
