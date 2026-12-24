#!/bin/sh
# The whole ti99_core with the F18A as the video chip (tb_core_f18a.sv, Verilator): the 640 x 480 picture path into the frame buffer ring, whole frames, no tearing at the flip,
# switching to the TMS9918A and back at a reset, also at every phase of a line of the chip in force (the DDR2 port changes hands between whole lines only). Needs ghdl, verilator, python3. sh cores/ti99/sim/run_f18a_core.sh   OUT=<dir>
set -e
here=$(cd "$(dirname "$0")" && pwd)
c=$here/..
out=${OUT:-$here/build}
mkdir -p "$out"
new=$(find "$c/rtl/src/f18a" "$here/f18a_version_stub.vhd" "$here/f18a_netlist.sh" -newer "$out/f18a_core.v" 2>/dev/null | head -1)
if [ ! -f "$out/f18a_core.v" ] || [ -n "$new" ]; then sh "$here/f18a_netlist.sh" "$out"; fi
cd "$out"
cp "$c/rtl/src/cartridge_rom.v" cartridge_rom_sv.sv      # $fatal in a generate block: SystemVerilog; the other sources have a port called "int" (tms5200_wrapper.v), Verilog-2005
if [ ! -x vl_core/Vtb_core_f18a ] || [ -n "$(find $c/rtl $here/tb_core_f18a.sv f18a_core.v -newer vl_core/Vtb_core_f18a 2>/dev/null | head -1)" ]; then
  verilator --binary --timing +1364-2005ext+v +1800-2017ext+sv -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD --x-initial 0 --top-module tb_core_f18a -Mdir vl_core -o Vtb_core_f18a \
    f18a_core.v $(ls $c/rtl/src/*.v $c/rtl/src/*/*.v | grep -v cartridge_rom.v) cartridge_rom_sv.sv $c/rtl/trx/*.v $here/tb_core_f18a.sv > verilator_core.log 2>&1
fi
./vl_core/Vtb_core_f18a > core_f18a.log 2>&1
grep -E "^phase|ok  |FAIL|PASS|^  announce" core_f18a.log
grep -q "^PASS ti99_core_f18a" core_f18a.log
