# =====================================================================
# sta_signoff.tcl -- timing of the routed wrapper in every active analysis view
# (functional and scan shift, at the same corners: setup slow and typical, hold at
# five corners), and the pins over their max_transition
# limit in every setup view. Then:
#   - the comparators' clock gates by name: the gate that drives each ADC macro's clk
#     pin, its worst hold and set-up check in every view (review round 4, clocks-3);
#     the clock-gating checks per view in reports of their own; and the ADC clock
#     dividers, one per sensing peripheral that holds macros;
#   - set-up at the slow COLD corner (ss -40 C 1.60 V, the slowcold hold view made a
#     set-up view here: at 1.60 V many sky130 cells are slower cold than hot, and the
#     flow never times set-up there), with one clock source latency per clock for both
#     edges (rv-timing M1), judged at the board's 100 ns clock (clocks-1). The design's
#     constraint is 50 ns; slack grows linearly with the period, so a path that fails
#     at 50 ns gains its own clock-edge separation (the path's period property: 50 ns
#     full-cycle, 25 ns half-cycle) at 100 ns, when both its clocks are the board's
#     clock or divided from it and that separation is the path's whole allowance (a
#     path constrained otherwise gains nothing here). The 50 ns figures are printed as
#     information;
#   - scan capture hold at the three corners the flow does not time (ss 100 C, ss -40 C,
#     tt; review round 4, dft-2): views of the scan-capture mode made here at those
#     delay corners, judged like the others.
#
#   innovus -stylus -no_gui -batch -execute "set DB <db>; set OUT <dir>" -files sta_signoff.tcl
#   optional: set BOARD_NS (default 100), set GATE_HOLD_FLOOR (ns, default 0.3)
#
# Writes OUT/sta_summary.txt (one line per view and check: worst slack, number of
# failing endpoints; one line per setup view with the pins over max_transition; one
# line per comparator gate and view; the slow-cold lines), OUT/paths_<view>_<setup|hold>.rep
# (worst paths), OUT/max_transition.rep, OUT/gates_<view>.rep, OUT/checks_<view>_<type>.rep,
# OUT/slowcold_*.rep, OUT/timing_summary.rep and STA_DONE last. Fails nothing itself:
# run_sta.sh reads the summary.
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "STA_ERROR: set $v with -execute"; exit 1 } }
if {![info exists BOARD_NS]} { set BOARD_NS 100.0 }
if {![info exists GATE_HOLD_FLOOR]} { set GATE_HOLD_FLOOR 0.3 }
file mkdir $OUT
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "sta_signoff.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
# of_max_transition
source [file dirname [info script]]/timing_margins.tcl
set fh [open $OUT/sta_summary.txt w]
proc check {fh view side} {
    set kind [expr {$side eq "late" ? "setup" : "hold"}]
    set p [report_timing -collection -$side -view $view -max_paths 1]
    set ws [expr {[sizeof_collection $p] ? [get_property $p slack] : "none"}]
    set nf [sizeof_collection [report_timing -collection -$side -view $view -max_slack 0 -max_paths 100000]]
    report_timing -$side -view $view -max_paths 20 > $::OUT/paths_${view}_$kind.rep
    puts $fh [format "%-6s %-28s WNS %-10s failing endpoints %d" $kind $view $ws $nf]
}
set SETUP_VIEWS [get_db [get_db analysis_views -if {.is_setup}] .name]
set HOLD_VIEWS  [get_db [get_db analysis_views -if {.is_hold}] .name]
foreach v $SETUP_VIEWS { check $fh $v late }
foreach v $HOLD_VIEWS  { check $fh $v early }
foreach {v n} [of_max_transition $OUT/max_transition.rep] {
    if {$v eq "ALL"} { continue }
    puts $fh [format "%-6s %-28s pins over max_transition %s" drv $v [expr {$n < 0 ? "unchecked" : $n}]]
}

# ---- the comparators' clock gates, by name ----------------------------------------
# the gate of each ADC macro's clk pin; its worst check in every view. The gate is the
# first cell with more than one input on the way back from the pin: clock-tree synthesis
# may put buffers or inverters (cells with one input) between the gate and the macro,
# and such a cell has no check of its own. Two macros that reach the same gate count once,
# so a gate shared by two converters shows as a wrong count (run_sta.sh expects one each).
set gates {}; set gbufs {}
foreach m [get_db insts -if {.base_cell.name == sar_macro* || .base_cell.name == sar_afe*}] {
    set g [get_db [get_db $m .pins -if {.base_name == clk}] .net.drivers.inst]
    set between {}
    while {[llength $g] == 1 && [llength [get_db $g .pins -if {.direction == in}]] == 1 && [llength $between] < 64} {
        lappend between [get_db $g .base_name]
        set g [get_db [get_db $g .pins -if {.direction == in}] .net.drivers.inst]
    }
    if {[llength $between]} { lappend gbufs [format "%s<-%s" [get_db $m .base_cell.name] [join $between "<-"]] }
    if {[llength $g] == 1 && [lsearch -exact $gates $g] < 0} { lappend gates $g }
}
set gnames {}; foreach g $gates { lappend gnames [get_db $g .base_name] }
puts $fh [format "%-6s %d comparator clock gate(s): %s" gates [llength $gates] [join $gnames " "]]
# (information) the one-input cells between a gate and its macro's clk pin, macro kind first
puts $fh [format "%-6s %d macro(s) with one-input cells between the gate and the clk pin%s" gatebuf [llength $gbufs] \
    [expr {[llength $gbufs] ? ": [join $gbufs { }]" : ""}]]
# the ADC clock dividers: each sensing peripheral (a sar_adc: its macros are <sar_adc>u_afe
# and <sar_adc>g_adc[i].u_afe) has a divider flop of its own, <sar_adc>sar_clk_reg, the
# source of its comparator clocks (sar_adc.sdc). One line: how many peripherals hold
# macros, and how many of them have their divider (run_sta.sh expects the configuration's).
set _pers {}
foreach m [get_db insts -if {.base_cell.name == sar_macro* || .base_cell.name == sar_afe*}] {
    set _n [get_db $m .name]
    if {![regexp {^(.*)g_adc\[[0-9]+\]\.u_afe$} $_n -> _pre] && ![regexp {^(.*)u_afe$} $_n -> _pre]} { set _pre $_n }
    if {[lsearch -exact $_pers $_pre] < 0} { lappend _pers $_pre }
}
set _ndiv 0; set _dnames {}
foreach _pre $_pers {
    # (the name as a pattern: the generate block's brackets taken literally)
    set _d [get_db insts [string map {[ \\[ ] \\]} ${_pre}sar_clk_reg]]
    if {[llength $_d] == 1} { incr _ndiv; lappend _dnames [get_db $_d .base_name] }
}
puts $fh [format "%-6s %d ADC clock divider(s) for %d sensing peripheral(s) with macros%s" dividers $_ndiv [llength $_pers] \
    [expr {$_ndiv == [llength $_pers] ? "" : ": FAIL, a peripheral without its sar_clk_reg"}]]
foreach {sides views} [list late $SETUP_VIEWS early $HOLD_VIEWS] {
    foreach v $views {
        set kind [expr {$sides eq "late" ? "setup" : "hold"}]
        set functional [expr {[get_db [get_db analysis_views $v] .constraint_mode.name] eq "default_constraint_mode"}]
        foreach g $gates {
            set ins [get_db $g .pins -if {.direction == in}]
            set p [report_timing -collection -$sides -view $v -to $ins -max_paths 1]
            if {![sizeof_collection $p]} {
                puts $fh [format "gate   %-28s %-5s %-8s %s" $v $kind [get_db $g .base_name] [expr {$functional ? "NO CHECK (a functional view)" : "no check (not a functional view)"}]]
                continue
            }
            set s [get_property $p slack]
            set floor [expr {$kind eq "hold" && $functional ? $GATE_HOLD_FLOOR : 0.0}]
            set end [get_db [get_property $p capturing_point] .base_name]
            puts $fh [format "gate   %-28s %-5s %-8s %-4s slack %8.3f  floor %.2f  %s" $v $kind [get_db $g .base_name] $end $s $floor [expr {$s >= $floor ? "ok" : "FAIL"}]]
            report_timing -$sides -view $v -to $ins -max_paths 1 -path_type full_clock >> $OUT/gates_$v.rep
        }
    }
}
close $fh

# the per-check-type reports (one view at a time, setup and hold together)
set_db timing_enable_simultaneous_setup_hold_mode true
foreach v $SETUP_VIEWS {
    foreach ct {setup clock_gating_setup recovery} {
        if {[catch { report_timing -check_type $ct -view $v -max_paths 10 > $OUT/checks_${v}_$ct.rep } e]} {
            set f [open $OUT/checks_${v}_$ct.rep w]; puts $f "REPORT_ERROR: $e"; close $f
        }
    }
}
foreach v $HOLD_VIEWS {
    foreach ct {hold clock_gating_hold removal} {
        if {[catch { report_timing -check_type $ct -view $v -max_paths 10 > $OUT/checks_${v}_$ct.rep } e]} {
            set f [open $OUT/checks_${v}_$ct.rep w]; puts $f "REPORT_ERROR: $e"; close $f
        }
    }
}
report_timing_summary > $OUT/timing_summary.rep
set_db timing_enable_simultaneous_setup_hold_mode false

# ---- set-up at the slow cold corner, judged at the board's clock -------------------
set fh [open $OUT/sta_summary.txt a]
set SC [lindex [get_db [get_db analysis_views -if {.name == slowcold_analysis_view* && .is_hold}] .name] 0]
set SL ""
foreach v $SETUP_VIEWS {
    set av [get_db analysis_views $v]
    if {$SL eq "" && [get_db $av .constraint_mode.name] eq "default_constraint_mode" && [get_db $av .delay_corner.name] eq "default_delay_corner_max"} { set SL $v }
}
if {$SC eq "" || $SL eq ""} {
    puts $fh "slowcold: NO VIEW (slow-cold hold view '$SC', slow setup view '$SL'): not checked"
} elseif {[catch {
    # one clock source latency for both edges: the rising edge's (rv-timing M1)
    proc one_edge {db v out} {
        set lf $db/mmmc/views/$v/latency.sdc
        set f [open $lf]; set txt [read $f]; close $f
        array set rise {}
        foreach l [split $txt \n] { if {[regexp {^(set_clock_latency -source -\S+ -\S+) -rise\s+(\S+)\s+(.*)$} $l -> a val rest]} { set rise($a,$rest) $val } }
        set o {}
        foreach l [split $txt \n] {
            if {[regexp {^(set_clock_latency -source -\S+ -\S+) -fall\s+(\S+)\s+(.*)$} $l -> a val rest] && [info exists rise($a,$rest)]} {
                lappend o "$a -fall  $rise($a,$rest) $rest"
            } else { lappend o $l }
        }
        set nf $out/latency_one_edge_$v.sdc
        set f [open $nf w]; puts $f [join $o \n]; close $f
        return $nf
    }
    set_analysis_view -setup [concat $SETUP_VIEWS $SC] -hold $HOLD_VIEWS
    foreach v [list $SL $SC] { update_analysis_view -name $v -latency_file [one_edge $DB $v $OUT] }
    set_interactive_constraint_modes [get_db constraint_modes .name]
    set_propagated_clock [all_clocks]
    # the board's clock family: clk and every clock divided from it
    set fam {clk}
    for {set i 0} {$i < 4} {incr i} {
        foreach c [get_db clocks -if {.is_generated}] {
            if {[lsearch -exact $fam [get_db $c .master_clock.base_name]] >= 0 && [lsearch -exact $fam [get_db $c .base_name]] < 0} { lappend fam [get_db $c .base_name] }
        }
    }
    set scale [expr {$BOARD_NS / [get_db [lindex [get_db clocks -if {.base_name == clk}] 0] .period] - 1.0}]
    foreach v [list $SL $SC] {
        set p [report_timing -collection -late -view $v -max_paths 1]
        set ws [expr {[sizeof_collection $p] ? [format %.3f [get_property $p slack]] : "none"}]
        set ps [report_timing -collection -late -view $v -max_slack 0 -max_paths 100000]
        set n50 [sizeof_collection $ps]; set n100 0; set w100 "none"
        foreach_in_collection q $ps {
            set s [get_property $q slack]
            set lc [get_property [get_property $q launching_clock] hierarchical_name]
            set cc [get_property [get_property $q capturing_clock] hierarchical_name]
            set sep [expr {[get_property $q capturing_clock_close_edge_time] - [get_property $q launching_clock_open_edge_time]}]
            set per [get_property $q period]
            set gain 0.0
            if {[lsearch -exact $fam $lc] >= 0 && [lsearch -exact $fam $cc] >= 0 && $per ne "" && abs($per - $sep) < 0.001} { set gain [expr {$scale * $per}] }
            set s100 [expr {$s + $gain}]
            if {$w100 eq "none" || $s100 < $w100} { set w100 $s100 }
            if {$s100 < 0} {
                incr n100
                puts $fh [format "setup100 %-28s FAIL %8.3f at %g ns (%8.3f at 50 ns, %s -> %s, allowance %s): %s" $v $s100 $BOARD_NS $s $lc $cc $per [get_db [get_property $q capturing_point] .name]]
            }
        }
        puts $fh [format "%-6s %-28s one latency: WNS %-10s failing endpoints %d at %g ns (information); at the board's %g ns: worst of those %s, failing %d" setup $v $ws $n50 [get_db [lindex [get_db clocks -if {.base_name == clk}] 0] .period] $BOARD_NS [expr {$w100 eq "none" ? "none failing at 50 ns" : [format %.3f $w100]}] $n100]
        report_timing -late -view $v -max_paths 20 -nworst 1 -path_type summary > $OUT/slowcold_${v}_summary.rep
        report_timing -late -view $v -max_paths 1 -path_type full_clock > $OUT/slowcold_${v}_worst.rep
    }
} e]} {
    puts $fh "slowcold: ERROR $e"
}

# ---- scan capture hold at the three corners the flow does not time ------------------
set cap {}
foreach {n dc} {signoff_capture_hold_slow default_delay_corner_max signoff_capture_hold_slowcold slowcold_delay_corner_max signoff_capture_hold_typical typical_delay_corner} {
    if {[llength [get_db delay_corners $dc]] && [llength [get_db constraint_modes scan_capture_mode]]} {
        if {[catch { create_analysis_view -name $n -constraint_mode scan_capture_mode -delay_corner $dc } e]} {
            puts $fh "hold   $n WNS none failing endpoints 0 (view not made: $e)"
        } else { lappend cap $n }
    }
}
if {[llength $cap]} {
    if {[catch {
        set_analysis_view -setup [get_db [get_db analysis_views -if {.is_setup}] .name] -hold [concat $HOLD_VIEWS $cap]
        foreach v $cap { check $fh $v early }
    } e]} { puts $fh "hold   capture-corners WNS none failing endpoints 0 (ERROR $e)" }
} else {
    puts $fh "capture: no scan-capture mode in this design: capture hold not checked"
}
close $fh
set fh [open $OUT/STA_DONE w]; puts $fh $DB; close $fh
puts "STA_DONE"
exit 0
