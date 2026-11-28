#------------------------------------------------------------------------------------
# Post-route DRC check and repair, on the routed and filled design (run_flow.sh stage 5).
#
# 4_pnr_route.tcl repairs DRCs twice, but before its last opt_design passes and the
# fillers, and nothing checked the database that is handed on: the 23 Sep chip went
# to sign-off with ~45 met1/met3 shorts that Pegasus LVS then found as real signal shorts,
# and a tie net lying across a VDD via stack shorted VDD to VSS. This stage runs check_drc
# (regular and special wires) on the final database, rips up and reroutes the nets with
# violations a few times while any remain, and writes ${block_name}_signoff.
#
# It only touches regular (signal) routing: no route_special or add_stripes here, so no
# power via can land on a routed signal after the fact.
#
# The stage ends with one line, "route_drc.tcl: SIGNOFF PASS" or "... SIGNOFF FAIL:
# <why>", the same in ../reports/signoff_summary_06_signoff.txt, and a stamp beside
# the database (${block_name}_signoff.stamp: the commit, and checks=pass or fail)
# that ../../signoff/run_stream_out.sh reads. It fails when a check could not be
# run or its report is missing, when DRC or antenna violations remain, and when
# setup or hold slack is negative. The database is written either way, so that a
# failure can be looked at. Nothing of an earlier run survives: this stage's
# reports are moved to ../reports/previous and the old database to
# ${block_name}_signoff.prev before anything else happens.
#
# run: innovus -stylus -no_gui -files ../scripts/route_drc.tcl   (from this directory)
#------------------------------------------------------------------------------------
source ../scripts/config.tcl

# ---- nothing of an earlier run may pass for this one's ---------------------------
# (run_flow.sh does the same for every stage; this is for a run by hand)
file mkdir $REPORT_DIR/previous
foreach _f [glob -nocomplain -directory $REPORT_DIR -types f *_06_*] {
    file rename -force $_f $REPORT_DIR/previous/[file tail $_f]
}
file delete -force ${block_name}_signoff.stamp
if {[file exists ${block_name}_signoff]} {
    file delete -force ${block_name}_signoff.prev
    file rename ${block_name}_signoff ${block_name}_signoff.prev
}
# why the stage fails, if it does: one entry per failed check
set signoff_fail {}

set_multi_cpu_usage -local_cpu 8
read_db ${block_name}_route
source $env(SOCLABS_ASIC_FLOW_DIR)/Cadence/procs.tcl

# The frame's pins reach 2 um beyond the die edge by design (template DEF): not a
# violation here.
set_db check_drc_disable_rules out_of_die

# check_drc into a report; returns the number of violations in it. Not counted: the
# frame's vccd1/vssd1 pins against the met3 obstruction of the power-connection
# blocks they sit in (6 markers; the blocks' GDS is what joins those pins to the
# core ring, their LEF shows only an obstruction).
proc drc_count {rpt} {
    file delete -force $rpt
    check_drc -limit 100000 -out_file $rpt
    if {![file exists $rpt]} { error "route_drc.tcl: check_drc wrote no report ($rpt)" }
    set fh [open $rpt r]; set txt [read $fh]; close $fh
    # one marker = one "<TYPE>: ( <rule> ) ..." line; the "Bounds : ( x, y ) ..." line under it is not another
    set all   [regexp -all -line {^(?!Bounds)[A-Za-z][A-Za-z ]*: \( } $txt]
    set frame [regexp -all -line {^SHORT: .*Special Wire of Net v(cc|ss)d1 & Blockage of Cell v(cc|ss)d1_connection} $txt]
    puts "route_drc.tcl: $rpt: $all markers, $frame of them frame pin / connection block"
    return [expr {$all - $frame}]
}

set n [drc_count $REPORT_DIR/drc_06_route_in.rpt]
puts "route_drc.tcl: $n DRC violations in ${block_name}_route"

# ECO reroute of the nets with violations, as 4_pnr_route.tcl does, until clean or
# three passes; a pass that removes nothing ends the loop.
set_db route_with_eco true
for {set pass 1} {$n > 0 && $pass <= 3} {incr pass} {
    delete_routes -regular_wire_with_drc
    route_design -global_detail
    set m [drc_count $REPORT_DIR/drc_06_route_pass$pass.rpt]
    puts "route_drc.tcl: pass $pass: $n -> $m DRC violations"
    if {$m >= $n} { set n $m; break }
    set n $m
}

# Timing after the rerouting. The last optimisation pass of 4_pnr_route.tcl ends
# within a few ps of its target and rerouting moves the worst paths; if either
# check is not met here, optimise once more and repair what that disturbs.
proc worst_slack {side} {
    set p [report_timing -collection -$side -max_paths 1]
    if {[sizeof_collection $p] == 0} { return 0.0 }
    return [get_property $p slack]
}
set ws [worst_slack late]; set wh [worst_slack early]
puts "route_drc.tcl: worst setup slack $ws ns, worst hold slack $wh ns"
if {$ws < 0 || $wh < 0} {
    opt_design -post_route -setup -hold
    set n [drc_count $REPORT_DIR/drc_06_post_opt.rpt]
    if {$n > 0} {
        delete_routes -regular_wire_with_drc
        route_design -global_detail
    }
    puts "route_drc.tcl: after one more optimisation pass: setup [worst_slack late] ns, hold [worst_slack early] ns"
    # The fillers are already in, and the pass leaves the sites free where it
    # made a cell smaller: a gap of one or two sites between n-wells, which
    # check_drc does not look at and ChipFoundry's deck does (MR_nwell.SP.1).
    add_fillers -base_cells {sky130_fd_sc_hd__fill_8 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_1} \
        -prefix FILLOPT -fill_gap -power_domain PD_TOP
}
# free sites left in the rows (the report lists them; none is expected between cells)
check_filler -out_file $REPORT_DIR/filler_06_signoff.rpt

# ---- the final checks -----------------------------------------------------------
# Each one is caught so that the others still run and the database is still
# written, but a check that could not be run, or that left no report, fails the
# stage: its report of an earlier run was moved away above, so there is nothing
# old to mistake for a result.
if {[catch {set n [drc_count $REPORT_DIR/drc_06_signoff.rpt]} _e]} {
    puts "route_drc.tcl: check_drc failed: $_e"
    lappend signoff_fail "check_drc could not be run"
    set n -1
} elseif {$n > 0} {
    lappend signoff_fail "$n DRC violations"
}
puts "route_drc.tcl: $n DRC violations in ${block_name}_signoff (reports/drc_06_signoff.rpt)"

# (the frame's supply pins that nothing here connects are listed in this report:
# 16 entries on the 19 Nov build; it is not part of the pass/fail)
if {[catch {check_connectivity -type regular -error 100000 -warning 100000 -out_file $REPORT_DIR/conn_06_signoff_regular.rpt} _e]
    || ![file exists $REPORT_DIR/conn_06_signoff_regular.rpt]} {
    puts "route_drc.tcl: check_connectivity failed or wrote no report"
    lappend signoff_fail "check_connectivity could not be run"
}

# process antennas: a clean report says "No Violations Found"
set n_ant -1
if {[catch {check_process_antenna -out_file $REPORT_DIR/antenna_06_signoff.rpt} _e]} {
    puts "route_drc.tcl: check_process_antenna failed: $_e"
    lappend signoff_fail "check_process_antenna could not be run"
} elseif {![file exists $REPORT_DIR/antenna_06_signoff.rpt]} {
    puts "route_drc.tcl: check_process_antenna wrote no report"
    lappend signoff_fail "check_process_antenna wrote no report"
} else {
    set fh [open $REPORT_DIR/antenna_06_signoff.rpt r]; set _txt [read $fh]; close $fh
    if {[regexp {No Violations Found} $_txt]} {
        set n_ant 0
    } else {
        set n_ant [regexp -all -line {^\s*Net\s} $_txt]
        if {$n_ant < 1} { set n_ant 1 }
        lappend signoff_fail "process antenna violations (reports/antenna_06_signoff.rpt)"
    }
}
puts "route_drc.tcl: process antenna violations: [expr {$n_ant < 0 ? "not checked" : $n_ant == 0 ? "none" : "about $n_ant"}]"

# timing after any rerouting
if {[catch {report_end_step 06_signoff $REPORT_DIR} _e]} {
    puts "route_drc.tcl: the timing reports failed: $_e"
    lappend signoff_fail "the timing reports could not be written"
}
set ws [worst_slack late]; set wh [worst_slack early]
if {$ws < 0} { lappend signoff_fail "setup slack $ws ns" }
if {$wh < 0} { lappend signoff_fail "hold slack $wh ns" }

write_db ${block_name}_signoff

# ---- the result, in the log, in the reports and beside the database ---------------
set _result [expr {[llength $signoff_fail] ? "FAIL" : "PASS"}]
set _commit unknown; set _dirty 1
if {[info exists ::env(OF_GIT_COMMIT)]} { set _commit $::env(OF_GIT_COMMIT) }
if {[info exists ::env(OF_GIT_DIRTY)]}  { set _dirty  $::env(OF_GIT_DIRTY) }
set _lines [list "db=${block_name}_signoff" "commit=$_commit" "dirty=$_dirty" \
    "time=[clock seconds]" "date=[clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %z}]" \
    "drc=$n" "antenna=$n_ant" "setup_wns=$ws" "hold_wns=$wh" \
    "checks=[string tolower $_result]" "why=[join $signoff_fail {; }]"]
foreach _f [list $REPORT_DIR/signoff_summary_06_signoff.txt ${block_name}_signoff.stamp] {
    set fh [open $_f w]; puts $fh [join $_lines "\n"]; close $fh
}
if {$_result eq "PASS"} {
    puts "route_drc.tcl: SIGNOFF PASS (DRC 0, antenna 0, setup $ws ns, hold $wh ns; commit $_commit)"
    exit 0
}
puts "route_drc.tcl: SIGNOFF FAIL: [join $signoff_fail {; }]"
exit 2
