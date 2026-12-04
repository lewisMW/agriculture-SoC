# =====================================================================
# sta_signoff.tcl -- timing of the routed wrapper in every active analysis view
# (functional: slow, fast, typical; scan shift: scan_shift_setup/_hold).
#
#   innovus -stylus -no_gui -batch -execute "set DB <db>; set OUT <dir>" -files sta_signoff.tcl
#
# Writes OUT/sta_summary.txt (one line per view and check: worst slack, number of
# failing endpoints), OUT/paths_<view>_<setup|hold>.rep (worst paths),
# OUT/timing_summary.rep (setup, hold and design-rule checks together) and
# STA_DONE last. Fails nothing itself: run_sta.sh reads the summary.
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "STA_ERROR: set $v with -execute"; exit 1 } }
file mkdir $OUT
read_db $DB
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
close $fh
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary > $OUT/timing_summary.rep
set fh [open $OUT/STA_DONE w]; puts $fh $DB; close $fh
puts "STA_DONE"
exit 0
