# =====================================================================
# signal_reff.tcl -- the routed wires of the ADC's analog inputs: from the
# wrapper's pins (the frame's analog_io pads) to the ADC macros' analog input pins:
# vp and vn on sar_macro* (sar_macro, sar_macro_hv, their _r variants), vinp and vinn
# on the earlier sar_afe. These are signal nets (dont_touch, never buffered), so the rail analysis
# of ir_drop_analog.tcl does not see them; their resistance comes from the
# router's extraction instead.
#
#   innovus -stylus -no_gui -batch -execute "set DB <routed db>; set OUT <dir>" -files signal_reff.tcl
#   (run_signal_reff.sh does this and solves the network for the effective resistance)
#
# Writes OUT/<pin>.spef (the net's resistor and capacitor network), OUT/nets.txt
# (per macro pin: the net, its two ends as SPEF names, wire length and width per
# layer, vias by kind) and SIGNAL_REFF_DONE last.
#
# The extraction is the flow's own (timing_margins.tcl): effort low, from the
# technology LEF's sheet resistance per layer and its via resistances (or the
# technology file OF_QRC_TECH names). The frame is not in it: the pad, and the
# 150 ohm the frame puts between each analog_io pad and its pin, come on top.
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "SIGNAL_REFF_ERROR: set $v with -execute"; exit 1 } }
file mkdir $OUT
set OUT [file normalize $OUT]
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "signal_reff.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
source [file dirname [info script]]/timing_margins.tcl

# the ADC macros: every block with a pair of analog input pins (vp/vn, or vinp/vinn on
# the earlier macro; one block per ADC instance), in the order of their instance number
# (u_afe, then g_adc[1].u_afe, ...). One generation per chip: the pin names are those
# of the macros found.
set AFES {}; set PINS {}
foreach _i [get_db insts -if {.base_cell.class == block}] {
    foreach _pair {{vp vn} {vinp vinn}} {
        if {[get_db $_i .pins */[lindex $_pair 0]] ne "" && [get_db $_i .pins */[lindex $_pair 1]] ne ""} {
            if {$PINS ne "" && $PINS ne $_pair} { puts "SIGNAL_REFF_ERROR: ADC macros with inputs $PINS and with $_pair"; exit 1 }
            set PINS $_pair; lappend AFES $_i; break
        }
    }
}
if {[llength $AFES] == 0} { puts "SIGNAL_REFF_ERROR: no ADC macro (a block with vp and vn, or vinp and vinn pins)"; exit 1 }
# The chip's converters are numbered through the sensing peripheral instances (one sar_adc
# each: <peripheral>u_adc/u_afe is its converter 0, <peripheral>u_adc/g_adc[i].u_afe its
# converter i): the first peripheral's converters first, the first peripheral being the one
# with the shortest instance path, then by name (as signoff/adc_macros.py's peripherals).
proc afe_key {name} {
    if {[regexp {^(.*)g_adc\[([0-9]+)\]\.u_afe$} $name -> pre k]} { return [list [string length $pre] $pre $k] }
    if {[regexp {^(.*)u_afe$} $name -> pre]} { return [list [string length $pre] $pre 0] }
    puts "SIGNAL_REFF_ERROR: the ADC macro $name is not <sar_adc>u_afe or <sar_adc>g_adc\[i\].u_afe"; exit 1
}
proc afe_cmp {a b} {
    lassign [afe_key [get_db $a .name]] la pa ka
    lassign [afe_key [get_db $b .name]] lb pb kb
    if {$la != $lb} { return [expr {$la - $lb}] }
    if {$pa ne $pb} { return [string compare $pa $pb] }
    return [expr {$ka - $kb}]
}
set AFES [lsort -command afe_cmp $AFES]
proc afe_index {name} { return [lsearch -exact [get_db $::AFES .name] $name] }

# the extraction, at the effort the flow signs off with
set_db extract_rc_engine post_route
if {[of_qrc_tech] eq ""} { set_db extract_rc_effort_level low } else { set_db extract_rc_effort_level [of_extract_effort] }
extract_rc

set fh [open $OUT/nets.txt w]
puts $fh "INPUTS $PINS"
set _k 0
foreach a $AFES { puts $fh "AFE $_k [get_db $a .name] CELL [get_db $a .base_cell.name]"; incr _k }
# one net per input pin per input pair (the pairs: the macros' distinct nets on that
# pin, in instance order; 7 Dec: pads 16/17 for ADC 0-1, pads 12/13 for ADC 2-3)
foreach pin $PINS {
  set pnets {}
  foreach a $AFES {
    set p [get_db $a .pins */$pin]
    if {$p eq ""} { puts "SIGNAL_REFF_ERROR: [get_db $a .name] has no $pin pin"; exit 1 }
    if {[lsearch -exact $pnets [get_db $p .net.name]] < 0} { lappend pnets [get_db $p .net.name] }
  }
  for {set pp 0} {$pp < [llength $pnets]} {incr pp} {
    set nname [lindex $pnets $pp]
    set net [get_db nets $nname]
    set tag $pin.$pp
    set ports [get_db $net .drivers -if {.obj_type == port}]
    if {$ports eq ""} { set ports [get_db [get_db ports -if ".net.name == $nname"]] }
    if {[llength $ports] != 1} { puts "SIGNAL_REFF_ERROR: $pin: net $nname has [llength $ports] wrapper ports"; exit 1 }
    set loads [concat [get_db $net .drivers] [get_db $net .loads]]
    foreach a $AFES {
        set ap [get_db $a .pins */$pin]
        if {[get_db $ap .net.name] ne $nname} continue
        puts $fh "PIN $pin PAIR $pp NET $nname PORT [get_db $ports .name] INSTPIN [get_db $ap .name] ADC [afe_index [get_db $a .name]] TERMS [llength $loads]"
    }
    # wire length and width per layer: routed wires, and the fixed ones drawn in the
    # power plan (special wires: the inputs since 6 Dec, Cadence/scripts/adc_inputs.tcl),
    # each rectangle counted as its long side by its short side
    array unset len; array unset wid
    foreach w [concat [get_db $net .wires] [get_db $net .special_wires]] {
        set ly [get_db $w .layer.name]
        lassign [lindex [get_db $w .rect] 0] x1 y1 x2 y2
        set _l [expr {max($x2 - $x1, $y2 - $y1)}]
        set _w [format %.2f [expr {min($x2 - $x1, $y2 - $y1)}]]
        if {![info exists len($ly)]} { set len($ly) 0.0; set wid($ly) {} }
        set len($ly) [expr {$len($ly) + $_l}]
        if {[lsearch -exact $wid($ly) $_w] < 0} { lappend wid($ly) $_w }
    }
    foreach ly [lsort [array names len]] { puts $fh "WIRE $tag $ly length_um [format %.2f $len($ly)] widths_um [lsort -real $wid($ly)]" }
    array unset nv
    foreach v [concat [get_db $net .vias] [get_db $net .special_vias]] {
        set k [get_db $v .via_def.name]
        if {![info exists nv($k)]} { set nv($k) 0 }
        incr nv($k)
    }
    foreach k [lsort [array names nv]] { puts $fh "VIA $tag $k $nv($k)" }
    if {[catch { write_parasitics -spef_file $OUT/$tag.spef -net_name $nname } e]} {
        puts "SIGNAL_REFF_ERROR: write_parasitics for $nname: $e"; exit 1
    }
    if {![file exists $OUT/$tag.spef]} { puts "SIGNAL_REFF_ERROR: no SPEF written for $nname"; exit 1 }
  }
}
close $fh
set fh [open $OUT/SIGNAL_REFF_DONE w]; puts $fh $DB; close $fh
puts SIGNAL_REFF_DONE
exit 0
