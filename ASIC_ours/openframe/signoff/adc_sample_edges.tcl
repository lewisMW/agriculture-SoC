# =====================================================================
# adc_sample_edges.tcl -- the end of sampling at the ADC macros that have the
# zero on the input side (pins sample, samplep, samplez: sar_macro_z and its kin),
# on a database with a clock tree (after CTS, after routing or the sign-off one).
#
# The macro builder's contract for the FALLING edges at the macro's three pins:
#   REQUIRED  the three within 5 ns of each other (nothing beyond that was
#             simulated): a view in which they are not is a FAIL;
#   WANTED    samplep and samplez not earlier than sample, or at least both on
#             the same side of it. The case is reported with its simulated cost:
#               both after    the offset moves by +0.2 to +0.7 mV (0.05 LSB) and
#                             the zero sees the same
#               both before   -0.2 to -1.3 mV (0.09 LSB), 0.8 mV of it with the input
#               split         the zero misses the conversions' offset by up to
#                             2.0 mV (0.14 LSB)
#             An edge within 1 ns of sample's can fall on either side of it.
# The pins have no timing arc of their own, so no constraint can hold this: it is
# measured, in every functional setup view (the latest arrivals) and every functional
# hold view (the earliest), each view by itself (the scan views are left out). Set with -execute: DB (the database), OUT (a
# directory for the lines), optionally PINS {reference a b} to try the measurement
# on three other pins of every macro.
# Lines ADC_EDGES ...; the last says PASS, FAIL or that no macro has the pins.
# =====================================================================
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "adc_sample_edges.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
if {![info exists PINS]} { set PINS {sample samplep samplez} }
lassign $PINS skr ska skb
proc tryrun {tag body} { if {[catch {uplevel 1 $body} e]} { puts "ADC_EDGES_ERR $tag: [string range $e 0 200]" } }
# the arrival of the falling edge at a pin: the constrained path if the pin has one in
# this view (the control pins' bound), else the unconstrained one
proc fall_arr {pin view how} {
    set a ""
    foreach opt {{} -unconstrained} {
        set c [report_timing $how -fall {*}$opt -to $pin -view $view -max_paths 1 -collection]
        foreach_in_collection q $c { set a [get_property $q arrival] }
        if {$a ne ""} break
    }
    return $a
}
# the views: by what the database says of each; if it does not say, by their names
set sv {}; set hv {}
foreach v [get_db analysis_views] {
    if {![catch {get_db $v .is_setup} x] && $x eq "true"} { lappend sv [get_db $v .name] }
    if {![catch {get_db $v .is_hold} x] && $x eq "true"} { lappend hv [get_db $v .name] }
}
if {[llength $sv] == 0 && [llength $hv] == 0} {
    foreach n [get_db analysis_views .name] {
        if {[string match *setup* $n]} { lappend sv $n } elseif {[string match *hold* $n]} { lappend hv $n }
    }
}
# the scan views are left out: the contract is about conversions, and in a test mode a pin
# may stand still
set left {}
foreach l {sv hv} {
    set keep {}
    foreach n [set $l] { if {[string match scan* $n]} { lappend left $n } else { lappend keep $n } }
    set $l $keep
}
if {[llength $left]} { puts "ADC_EDGES: scan views left out: [lsort -unique $left]" }
if {[llength $sv] == 0 || [llength $hv] == 0} { puts "ADC_EDGES_ERR: the setup views {$sv} or the hold views {$hv} were not found among [get_db analysis_views .name]"; puts ADC_EDGES_DONE; exit }
set todo {}
foreach v $sv { lappend todo $v -late }
foreach v $hv { lappend todo $v -early }
set found {}
foreach m [get_db insts -if {.base_cell.name == sar_macro*}] {
    set pr [get_db $m .pins -if ".base_name == $skr"]; set pa [get_db $m .pins -if ".base_name == $ska"]; set pb [get_db $m .pins -if ".base_name == $skb"]
    if {$pr eq "" || $pa eq "" || $pb eq ""} continue
    lappend found [list $m $pr $pa $pb]
}
puts "ADC_EDGES: [llength $found] ADC macro(s) with the pins $PINS; views: setup {$sv}, hold {$hv}"
set nbad 0; set nline 0; set nmiss 0
array unset seen
foreach {v how} $todo {
    foreach e $found {
        lassign $e m pr pa pb
        set name [get_db $m .name]
        regexp {u_ss_accelerator[/_](.*)$} $name -> name
        set tr ""; set ta ""; set tb ""
        tryrun arr { set tr [fall_arr [get_db $pr .name] $v $how]; set ta [fall_arr [get_db $pa .name] $v $how]; set tb [fall_arr [get_db $pb .name] $v $how] }
        if {$tr eq "" || $ta eq "" || $tb eq ""} { puts "ADC_EDGES: $name ([get_db $m .base_cell.name]) in $v ($how): NO ARRIVAL ($skr '$tr', $ska '$ta', $skb '$tb')"; incr nmiss; continue }
        incr nline
        set d1 [expr {$ta - $tr}]; set d2 [expr {$tb - $tr}]
        set spread [expr {max($tr, $ta, $tb) - min($tr, $ta, $tb)}]
        set ok [expr {$spread <= 5.0}]
        if {!$ok} { incr nbad }
        if {$d1 >= 0 && $d2 >= 0} { set case "both after (wanted; 0.05 LSB)" } elseif {$d1 <= 0 && $d2 <= 0} { set case "both before (0.09 LSB)" } else { set case "SPLIT (the zero off by up to 0.14 LSB)" }
        if {abs($d1) < 1.0 || abs($d2) < 1.0} { append case ", within 1 ns of the step" }
        set seen($case) 1
        puts [format "ADC_EDGES: %s (%s) in %s (%s): falling at %s %.3f, %s %.3f, %s %.3f ns; spread %.3f (limit 5): %s; %s after %s by %+.3f, %s by %+.3f: %s" $name [get_db $m .base_cell.name] $v $how $skr $tr $ska $ta $skb $tb $spread [expr {$ok ? "ok" : "FAIL"}] $ska $skr $d1 $skb $d2 $case]
    }
}
if {[llength $found] == 0} {
    puts "ADC_EDGES: NONE: no ADC macro of this build has the pins $PINS; nothing to measure"
} elseif {$nbad || $nmiss} {
    puts "ADC_EDGES: FAIL: $nbad of $nline view lines have the three edges more than 5 ns apart, $nmiss could not be measured"
} else {
    puts "ADC_EDGES: PASS: the three edges are within 5 ns in all $nline view lines; cases seen: [join [lsort [array names seen]] {; }]"
}
puts ADC_EDGES_DONE
exit
