# Out of context synthesis of the TMS9918A (tms9918_wrapper) with one version of tms9918_vdp.v, and a listing of the netlist: every primitive cell with its type, its LUT contents
# (INIT) and the net on each of its pins. Used to compare the sprite Y match of origin/main (a task, `sprite_ymatch`) with the inline version: the listings of the two versions are the same
# cell for cell (docs/f18a.md section 8, item 1).
#   VDP=<tms9918_vdp.v to try> OUT=<listing> vivado -mode batch -nojournal -source cores/ti99/sim/tms9918_netlist.tcl      (Vivado 2024.1; the other TMS9918A files are read from rtl/src/tms9918)
#   sort the two listings after  sed -E 's/offset0/sprite_yoffs0/g; s/valid_out/new_sprite_i_2_n_0/g'  (the names of the old task's variable and of the match's LUT output) and diff them
set here [file dirname [file normalize [info script]]]
set src $here/../rtl/src/tms9918
read_verilog $src/tms9918_color_to_rgb.v $src/tms9918_cpuifc.v $src/tms9918_vdpram.v $src/tms9918_wrapper.v $::env(VDP)
synth_design -top tms9918_wrapper -part xc7a50tfgg484-1 -mode out_of_context -flatten_hierarchy rebuilt
set out [open $::env(OUT) w]
foreach c [lsort [get_cells -hier -filter {IS_PRIMITIVE}]] {
    set s "[get_property NAME $c] [get_property REF_NAME $c]"
    if {[lsearch [list_property $c] INIT] >= 0} { append s " INIT=[get_property INIT $c]" }
    foreach p [lsort [get_pins -of $c]] {
        set n [get_nets -quiet -of $p]
        append s " [get_property REF_PIN_NAME $p]=[expr {$n eq "" ? "-" : [get_property NAME $n]}]"
    }
    puts $out $s
}
close $out
