# =====================================================================
# sta_signoff.tcl -- timing of the routed wrapper in every active analysis view
# (functional and scan shift, at the same corners: setup slow and typical, hold at
# five corners), and the pins over their max_transition
# limit in every setup view.
#
#   innovus -stylus -no_gui -batch -execute "set DB <db>; set OUT <dir>" -files sta_signoff.tcl
#
# Writes OUT/sta_summary.txt (one line per view and check: worst slack, number of
# failing endpoints; one line per setup view with the pins over max_transition),
# OUT/paths_<view>_<setup|hold>.rep (worst paths), OUT/max_transition.rep,
# OUT/timing_summary.rep (setup, hold and design-rule checks together) and
# STA_DONE last. Fails nothing itself: run_sta.sh reads the summary.
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "STA_ERROR: set $v with -execute"; exit 1 } }
file mkdir $OUT
read_db $DB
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
foreach v [get_db [get_db analysis_views -if {.is_setup}] .name] { check $fh $v late }
foreach v [get_db [get_db analysis_views -if {.is_hold}] .name]  { check $fh $v early }
foreach {v n} [of_max_transition $OUT/max_transition.rep] {
    if {$v eq "ALL"} { continue }
    puts $fh [format "%-6s %-28s pins over max_transition %s" drv $v [expr {$n < 0 ? "unchecked" : $n}]]
}
close $fh
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary > $OUT/timing_summary.rep
set fh [open $OUT/STA_DONE w]; puts $fh $DB; close $fh
puts "STA_DONE"
exit 0
