#------------------------------------------------------------------------------------
# The sign-off stage (run_flow.sh stage 5): post-route DRC check and repair on the
# routed and filled design, then timing with the sign-off settings, repaired if it
# does not hold, then an antenna repair of the routing as it is left, then the final
# checks and reports.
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
# Timing here is what the chip is signed off with (../../signoff/timing_margins.tcl
# and ../inputs/constraints.sdc have the numbers and their reasons): every clock
# propagated, 5 % early / late derates with the shared clock path's pessimism
# removed, 0.1 ns of clock uncertainty (0.5 ns for hold at the memory blocks),
# setup in the slow and typical views, hold in five views (fast at -40 C and
# 100 C, typical, slow at 100 C and -40 C), and scan shift at the same corners; no pin over its max_transition limit
# in any setup view. The wires are extracted as they were
# on 19 Nov, from the LEF's capacitance table at effort low: timing_margins.tcl
# says why, and what that leaves uncovered.
#
# The stage ends with one line, "route_drc.tcl: SIGNOFF PASS" or "... SIGNOFF FAIL:
# <why>", the same in ../reports/signoff_summary_06_signoff.txt, and a stamp beside
# the database (${block_name}_signoff.stamp: the commit, and checks=pass or fail)
# that ../../signoff/run_stream_out.sh reads. It fails when a check could not be
# run or its report is missing, when DRC or antenna violations remain, when
# setup or hold slack is negative in any view, when a pin is over its max_transition
# limit, and when the tool has warned that a
# generated clock lost its source latency. The database is written either way, so that a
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
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "route_drc.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
source $env(SOCLABS_ASIC_FLOW_DIR)/Cadence/procs.tcl
# the memory blocks' orientation and the mirrored cell's symmetry (config.tcl) in this session
of_mem_orient_check route_drc.tcl

# the sign-off margins: analysis mode and derates
source ../../signoff/timing_margins.tcl
of_timing_margins signoff
# Every clock propagated. Clock-tree synthesis leaves the generated clocks
# (sar_clk, clk1hz) ideal, and the 19 Nov database was signed off that way; the
# route stage now sets them too (route_setup.tcl). How many the tool had to
# convert here is in the summary: 0 on a database of the current flow.
set n_ideal0 0; catch { set n_ideal0 [get_message -id TCLCMD-1126 -count] }
set_interactive_constraint_modes [get_db constraint_modes .name]
set_propagated_clock [all_clocks]
set n_ideal 0; catch { set n_ideal [expr {[get_message -id TCLCMD-1126 -count] - $n_ideal0}] }
puts "route_drc.tcl: clocks converted from ideal to propagated here: $n_ideal"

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

# ---- timing with the sign-off settings --------------------------------------------
# Extract again, explicitly, at the effort asked for (of_extract falls back from
# the integrated Quantus engine to TQuantus if the tool cannot run the first, and
# says so). The last optimisation pass of 4_pnr_route.tcl ends within a few ps of
# its target, rerouting moves the worst paths, and that stage may have extracted
# at a lower effort: if setup or hold is not met in every view here, optimise
# again, twice at most, and repair what that disturbs.
proc slack_line {pairs} {
    set t {}; foreach {v x} $pairs { lappend t "$v [format %.3f $x]" }; return [join $t {, }]
}
set signoff_effort [of_extract]
# the optimiser's aims, as in route_setup.tcl (hold and set-up 0.30 ns since 10 Dec).
# This stage optimises again only where a slack is below zero (below); it does not
# chase the targets into a filled layout.
set_db opt_hold_target_slack 0.30
set_db opt_setup_target_slack 0.30
set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
set trans [of_max_transition $REPORT_DIR/max_transition_06_route_in.rpt]
puts "route_drc.tcl: setup slack per view (ns): [slack_line $setup_slacks]"
puts "route_drc.tcl: hold slack per view (ns):  [slack_line $hold_slacks]"
puts "route_drc.tcl: pins over max_transition: $trans"
# ---- room for the design-rule repair (10 Dec) ------------------------------------
# When the first check finds pins over max_transition (an antenna diode's pin is
# already left out by of_max_transition), the passes below may have to put buffers
# into rows the fill has closed: one trial's stage 5 left a 5.8 ns net unrepaired,
# "could not be fixed because of exceeding max local density". The fill (the cells
# of_is_fill_cell names: decap and filler masters only, never a tap, a hold cell or
# logic) is then taken out before the passes and put back after them with
# filler.tcl's own recipe. A stage whose first check is clean never enters this.
set _fill_out 0
if {[dict get $trans ALL] > 0} {
    set _fill_masters {}
    foreach _c [lsort -unique [get_db [get_db insts] .base_cell.name]] { if {[of_is_fill_cell $_c]} { lappend _fill_masters $_c } }
    set _nfill 0; set _ndecap 0
    foreach _c $_fill_masters {
        set _is [get_db insts -if ".base_cell.name == $_c"]
        if {$_c eq "sky130_ef_sc_hd__decap_40_12"} { set _ndecap [llength $_is] }
        incr _nfill [llength $_is]
        if {[llength $_is]} { delete_inst -inst [get_db $_is .name] }
    }
    set _fill_out 1
    puts "route_drc.tcl: pins over max_transition at the start: the fill taken out before the passes ($_nfill instances of [llength $_fill_masters] masters, $_ndecap of them sky130_ef_sc_hd__decap_40_12)"
}
# (opt_design repairs design-rule violations, max_transition among them, with setup)
for {set pass 1} {$pass <= 2 && ([dict get $setup_slacks ALL] < 0 || [dict get $hold_slacks ALL] < 0 || [dict get $trans ALL] != 0)} {incr pass} {
    opt_design -post_route -setup -hold
    set n [drc_count $REPORT_DIR/drc_06_post_opt$pass.rpt]
    if {$n > 0} {
        delete_routes -regular_wire_with_drc
        route_design -global_detail
    }
    # The fillers are already in, and the pass leaves the sites free where it
    # made a cell smaller: a gap of one or two sites between n-wells, which
    # check_drc does not look at and ChipFoundry's deck does (MR_nwell.SP.1).
    if {!$_fill_out} { of_add_fill FILLOPT$pass }
    set signoff_effort [of_extract]
    set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
    set trans [of_max_transition $REPORT_DIR/max_transition_06_post_opt$pass.rpt]
    puts "route_drc.tcl: after optimisation pass $pass: setup [slack_line $setup_slacks]"
    puts "route_drc.tcl: after optimisation pass $pass: hold  [slack_line $hold_slacks]"
    puts "route_drc.tcl: after optimisation pass $pass: pins over max_transition $trans"
}

if {$_fill_out} {
    # the fill back, as filler.tcl puts it in after routing
    of_add_fill REFILL
    check_filler > $REPORT_DIR/check_filler_06_refill.rpt
    of_add_fill REFILLX -fix_drc
    set _ndecap2 [llength [get_db insts -if {.base_cell.name == sky130_ef_sc_hd__decap_40_12}]]
    set _fh [open $REPORT_DIR/check_filler_06_refill.rpt r]; set _cf [read $_fh]; close $_fh
    set _gaps "?"; regexp {Total number of gaps found: (\d+)} $_cf -> _gaps
    puts "route_drc.tcl: the fill put back after the passes: sky130_ef_sc_hd__decap_40_12 $_ndecap -> $_ndecap2; check_filler: $_gaps gap(s)"
    set signoff_effort [of_extract]
    set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
    set trans [of_max_transition $REPORT_DIR/max_transition_06_refilled.rpt]
    puts "route_drc.tcl: after the refill: setup [slack_line $setup_slacks]"
    puts "route_drc.tcl: after the refill: hold  [slack_line $hold_slacks]"
    puts "route_drc.tcl: after the refill: pins over max_transition $trans"
}
# ---- max_transition left on a net a memory block drives ----------------------------
# opt_design does not buffer them: the instruction memory's data outputs (do_lo[...])
# reach their loads over 1.4 to 1.6 mm with no buffer, and in the typical view their
# transition ends a few tens of ps over the libraries' 1.5 ns (5 Dec: five pins, 6 Dec:
# two, then three in the build of a100c5a, unchanged by two optimisation passes).
# Each such net gets one strong buffer near its driver: eco_add_repeater puts it on
# the net (one tenth of the way from the driver), the filler and decap cells within
# 10 um of it are taken out (the rows are full here), place_detail legalises the
# buffer alone, the changed nets are rerouted in ECO mode and the gaps filled as after
# an optimisation pass. Only nets whose driver is a block's pin, only while a
# violation remains; everything is checked again below as for the rest of the stage.
# (Tried on the a100c5a database, 6 Dec: both nets cleared, 0 pins over, setup and
# hold unchanged, no new placement violation.)
if {[dict get $trans ALL] > 0} {
    set _bnets {}
    set fh [open $REPORT_DIR/max_transition_06_buffer_in.rpt w]; close $fh
    of_max_transition $REPORT_DIR/max_transition_06_buffer_in.rpt
    set fh [open $REPORT_DIR/max_transition_06_buffer_in.rpt r]; set _txt [read $fh]; close $fh
    foreach {- _pin} [regexp -all -inline -line {^\s*(\S+)\s+[-0-9.]+\s+[-0-9.]+\s+-[0-9.]+\s+\S+\s*$} $_txt] {
        set _n [get_db pin:$_pin .net]
        if {$_n eq ""} continue
        set _d [get_db $_n .drivers]
        if {[llength $_d] == 1 && [get_db $_d .obj_type] eq "pin" && [get_db $_d .inst.base_cell.class] eq "block"} {
            lappend _bnets [get_db $_n .name]
        }
    }
    set _bnets [lsort -unique $_bnets]
    puts "route_drc.tcl: nets driven by a block still over max_transition: [llength $_bnets] $_bnets"
    if {[llength $_bnets]} {
        # placement legality before and after: the buffers must add no violation (the
        # database has two from earlier stages, cells partly outside the core area)
        proc _place_viol {rpt} {
            check_place $rpt
            set fh [open $rpt r]; set t [read $fh]; close $fh
            if {[regexp {Total instances with placement violations: (\d+)} $t -> n]} { return $n }
            return 0
        }
        set _pv0 [_place_viol $REPORT_DIR/check_place_06_buffer_in.rpt]
        set _before [get_db insts -if {.name == *FE_ECOC*}]
        foreach _n $_bnets {
            if {[catch {eco_add_repeater -net $_n -cells sky130_fd_sc_hd__buf_8 -relative_distance_to_sink 0.9} _e]} {
                puts "route_drc.tcl: eco_add_repeater on $_n failed: $_e"
                lappend signoff_fail "no buffer could be added on $_n"
            }
        }
        set _bufs {}
        foreach _i [get_db insts -if {.name == *FE_ECOC*}] { if {[lsearch -exact $_before $_i] < 0} { lappend _bufs $_i } }
        set _gone 0
        foreach _b $_bufs {
            lassign [lindex [get_db $_b .bbox] 0] _x1 _y1 _x2 _y2
            foreach _o [get_obj_in_area -areas [list [list [expr {$_x1 - 10}] [expr {$_y1 - 10}] [expr {$_x2 + 10}] [expr {$_y2 + 10}]]] -obj_type inst] {
                set _c [get_db $_o .base_cell.name]
                if {[of_is_fill_cell $_c]} {
                    delete_inst -inst [get_db $_o .name]; incr _gone
                }
            }
        }
        if {[llength $_bufs]} { place_detail -inst [get_db $_bufs .name] }
        puts "route_drc.tcl: [llength $_bufs] buffer(s) added ([get_db $_bufs .name] at [get_db $_bufs .location]); $_gone filler/decap cells taken out round them"
        route_design -global_detail
        of_add_fill FILLBUF
        set _pv1 [_place_viol $REPORT_DIR/check_place_06_buffered.rpt]
        puts "route_drc.tcl: placement violations before the buffers $_pv0, after $_pv1"
        if {$_pv1 > $_pv0} { lappend signoff_fail "the buffers on block-driven nets left [expr {$_pv1 - $_pv0}] placement violation(s) (reports/check_place_06_buffered.rpt)" }
        set signoff_effort [of_extract]
        set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
        set trans [of_max_transition $REPORT_DIR/max_transition_06_buffered.rpt]
        puts "route_drc.tcl: after the buffers: setup [slack_line $setup_slacks]"
        puts "route_drc.tcl: after the buffers: hold  [slack_line $hold_slacks]"
        puts "route_drc.tcl: after the buffers: pins over max_transition $trans"
    }
}

# ---- antenna repair on the final routing -----------------------------------------
# 4_pnr_route.tcl ends with opt_design -post_route -hold, whose ECO route repairs
# antennas only as far as it gets, and nothing above reroutes for antennas (the passes
# here reroute for DRC). Build 4 ended that ECO with one net over the rule (pad 1's
# input, gpio_in[1], into a hold buffer that pass had added: met2 4384 against 3998)
# and failed below; build 6 closed the same way by chance (9, 1, 0). So, after the last
# step that changes the routing (the optimisation passes and the block-net buffers
# above), the nets over the rule are rerouted, four times at most and while a pass
# leaves fewer than it found: the filler and decap
# cells within 10 um of each of their loads (30 um of a memory block's pin) are taken
# out (the rows are full and a diode needs a site), the nets' routes deleted and routed again in ECO mode with
# route_setup.tcl's antenna repair and diode insertion (saved in the database; set
# again here if not), the gaps filled. A pass that leaves DRC violations has them
# rerouted as after an optimisation pass. Then the wires are extracted and timed again
# and the final checks below judge the result: DRC, connectivity, antennas, setup,
# hold and max_transition, as for any other change. (Tried 8 Dec: this stage on a copy of
# build 4's route database: gpio_in[1] rerouted in one pass, 82 filler/decap cells taken
# out round its load, no diode needed; DRC unchanged (the 6 frame-pin markers); setup
# +0.138 and hold +0.101 ns as before; SIGNOFF PASS where build 4 had failed.)
# check_process_antenna's report: the number of nets it found over the rule (0 for "No
# Violations Found", -1 when it says neither) and their names (each violation block
# starts with "<net> (<n>)" at the start of a line)
proc ant_report {rpt} {
    if {![file exists $rpt]} { return [list -1 {}] }
    set fh [open $rpt r]; set t [read $fh]; close $fh
    set nets {}
    foreach l [split $t \n] { if {[regexp {^(\S+) \(\d+\)$} $l -> nn]} { lappend nets $nn } }
    set nets [lsort -unique $nets]
    if {[regexp {No Violations Found} $t]} { return [list 0 {}] }
    if {[regexp {Number of nets violated:\s+(\d+)} $t -> nn]} { return [list $nn $nets] }
    return [list -1 $nets]
}
foreach {_a _v} {route_design_detail_fix_antenna true route_design_antenna_diode_insertion true
                 route_design_antenna_cell_name sky130_fd_sc_hd__diode_2 route_design_diode_insertion_for_clock_nets true} {
    if {[get_db $_a] ne $_v} { puts "route_drc.tcl: $_a was '[get_db $_a]', set to $_v as in route_setup.tcl"; set_db $_a $_v }
}
set_db route_with_eco true
set n_ant_repaired 0
set _aprev -1
for {set _ap 1} {$_ap <= 4} {incr _ap} {
    file delete -force $REPORT_DIR/antenna_06_repair$_ap.rpt
    check_process_antenna -out_file $REPORT_DIR/antenna_06_repair$_ap.rpt
    lassign [ant_report $REPORT_DIR/antenna_06_repair$_ap.rpt] _an _anets
    puts "route_drc.tcl: antenna repair pass $_ap: $_an net(s) over the rule: $_anets"
    if {$_an == 0 || ![llength $_anets]} { break }
    # a pass that left as many nets as it found ends the loop
    if {$_aprev >= 0 && $_an >= $_aprev} { puts "route_drc.tcl: antenna repair: no progress ($_aprev -> $_an), stopping"; break }
    set _aprev $_an
    # the nets by their exact names (a bus bit such as gpio_in[1] is a pattern to get_db)
    set _all [get_db nets]; set _allnames [get_db $_all .name]; set _ao {}; set _lost {}
    foreach _nn $_anets { set _i [lsearch -exact $_allnames $_nn]; if {$_i >= 0} { lappend _ao [lindex $_all $_i] } else { lappend _lost $_nn } }
    unset _all _allnames
    # a name the report gives and the design does not have: nothing to reroute, so stop
    # here and fail (the check below would still count the net)
    if {[llength $_lost]} {
        puts "route_drc.tcl: antenna repair pass $_ap: net(s) of the report not found in the design: $_lost"
        lappend signoff_fail "antenna repair: net(s) of the report not found: $_lost"
        break
    }
    set _gone 0
    foreach _on $_ao {
        foreach _p [get_db $_on .loads] {
            if {[catch {set _xy [get_db $_p .location]}] || $_xy eq ""} { continue }
            if {[llength $_xy] == 1} { set _xy [lindex $_xy 0] }
            lassign $_xy _x _y
            # 10 um round a cell's pin; 30 um round a memory block's, whose rows begin
            # only past its 9.6 um placement halo
            set _w 10
            if {![catch {get_db $_p .inst.base_cell.class} _cl] && $_cl eq "block"} { set _w 30 }
            foreach _o [get_obj_in_area -areas [list [expr {$_x - $_w}] [expr {$_y - $_w}] [expr {$_x + $_w}] [expr {$_y + $_w}]] -obj_type inst] {
                set _c [get_db $_o .base_cell.name]
                if {[of_is_fill_cell $_c]} {
                    delete_inst -inst [get_db $_o .name]; incr _gone
                }
            }
        }
    }
    set _d0 [llength [get_db insts -if {.base_cell.name == sky130_fd_sc_hd__diode_2}]]
    delete_routes -net $_ao
    route_design -global_detail
    of_add_fill FILLANT$_ap
    set _d1 [llength [get_db insts -if {.base_cell.name == sky130_fd_sc_hd__diode_2}]]
    incr n_ant_repaired [llength $_ao]
    puts "route_drc.tcl: antenna repair pass $_ap: [llength $_ao] net(s) rerouted, $_gone filler/decap cells taken out round their loads, diodes $_d0 -> $_d1"
    set _n [drc_count $REPORT_DIR/drc_06_antenna$_ap.rpt]
    if {$_n > 0} {
        puts "route_drc.tcl: antenna repair pass $_ap left $_n DRC violations: rerouting them"
        delete_routes -regular_wire_with_drc
        route_design -global_detail
        of_add_fill FILLANTD$_ap
    }
}
if {$n_ant_repaired > 0} {
    set signoff_effort [of_extract]
    set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
    set trans [of_max_transition $REPORT_DIR/max_transition_06_antenna.rpt]
    puts "route_drc.tcl: after the antenna repair: setup [slack_line $setup_slacks]"
    puts "route_drc.tcl: after the antenna repair: hold  [slack_line $hold_slacks]"
    puts "route_drc.tcl: after the antenna repair: pins over max_transition $trans"
}

# free sites left in the rows: none is expected between cells, and the passes above
# take filler cells out and put them back, so a gap left is a failure (a gap of one or
# two sites between n-wells is a DRC check_drc does not see and ChipFoundry's deck
# does). The report lists one line per gap under its header and "Checking Power
# Domain" lines.
if {[catch {check_filler -out_file $REPORT_DIR/filler_06_signoff.rpt} _e] || ![file exists $REPORT_DIR/filler_06_signoff.rpt]} {
    puts "route_drc.tcl: check_filler failed or wrote no report"
    lappend signoff_fail "check_filler could not be run"
} else {
    set fh [open $REPORT_DIR/filler_06_signoff.rpt r]; set _txt [read $fh]; close $fh
    set n_gaps 0
    foreach _l [split $_txt \n] {
        if {[string trim $_l] eq "" || [string match "#*" $_l] || [string match "Checking Power Domain*" $_l]} continue
        incr n_gaps
    }
    puts "route_drc.tcl: free sites left in the rows: $n_gaps line(s) in reports/filler_06_signoff.rpt"
    if {$n_gaps > 0} { lappend signoff_fail "$n_gaps gap(s) left in the rows (reports/filler_06_signoff.rpt)" }
}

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
    # (the count from the report's "Number of nets violated: N"; until 8 Dec it was read
    # from lines the 22.1 report never writes, so a failing stamp said antenna=1 whatever
    # the number)
    lassign [ant_report $REPORT_DIR/antenna_06_signoff.rpt] n_ant _anets
    if {$n_ant != 0} {
        lappend signoff_fail "process antenna violations (reports/antenna_06_signoff.rpt)"
    }
}
puts "route_drc.tcl: process antenna violations: [expr {$n_ant == 0 ? "none" : $n_ant < 0 ? "not counted" : "$n_ant net(s)"}] (antenna rules: [expr {[info exists of_antenna_rules] ? $of_antenna_rules : "?"}], config.tcl OF_ANTENNA_RULES; nets rerouted by the repair above: $n_ant_repaired)"

# ---- timing, as it is left -----------------------------------------------------
# The flow's own end-of-step reports (timing_06_signoff_late/early.rep, power, qor;
# its timing summary comes out with one table only, see of_signoff_reports), then
# the sign-off set, which writes timing_summary_06_signoff.rep again with the
# setup, hold and design-rule tables per view, and adds
#   timing_check_06_signoff.rep      check_timing -verbose
#   timing_coverage_06_signoff.rep   report_analysis_coverage
#   timing_clocks_06_signoff.rep     report_clocks, with the uncertainties
#   timing_derate_06_signoff.rep     the derates in force
#   timing_groups_06_signoff_{late,early}.rep   20 paths per path group, full clock
#   timing_memories_06_signoff.rep   hold and setup at the memories' Di0, A0, EN0
#                                    and WE0 pins, view by view
if {[catch {report_end_step 06_signoff $REPORT_DIR} _e]} {
    puts "route_drc.tcl: the flow's end-of-step reports failed: $_e"
    lappend signoff_fail "the end-of-step reports could not be written"
}
foreach _r [of_signoff_reports $REPORT_DIR 06_signoff] { lappend signoff_fail "$_r could not be written" }
set setup_slacks [of_view_slacks late]; set hold_slacks [of_view_slacks early]
set ws [dict get $setup_slacks ALL]; set wh [dict get $hold_slacks ALL]
puts "route_drc.tcl: final setup slack per view (ns): [slack_line $setup_slacks]"
puts "route_drc.tcl: final hold slack per view (ns):  [slack_line $hold_slacks]"
foreach {_v _x} $setup_slacks { if {$_v ne "ALL" && $_x < 0} { lappend signoff_fail "setup slack [format %.3f $_x] ns in $_v" } }
foreach {_v _x} $hold_slacks  { if {$_v ne "ALL" && $_x < 0} { lappend signoff_fail "hold slack [format %.3f $_x] ns in $_v" } }
# hold has to have been analysed in the fast, cold and slow views, functional, scan
# shift and scan capture: a database with fewer views would otherwise pass on what it
# never looked at
set n_hold_views [expr {[llength $hold_slacks]/2 - 1}]
if {$n_hold_views < 12} { lappend signoff_fail "hold was analysed in $n_hold_views views, not 12" }
foreach _v {scan_capture_hold scan_capture_hold_cold} { if {![dict exists $hold_slacks $_v]} { lappend signoff_fail "hold was not analysed in $_v" } }
if {![dict exists $setup_slacks scan_capture_setup]} { lappend signoff_fail "setup was not analysed in scan_capture_setup" }
# pins over their max_transition limit (reports/max_transition_06_signoff.rpt)
set trans [of_max_transition $REPORT_DIR/max_transition_06_signoff.rpt]
set n_trans [dict get $trans ALL]
puts "route_drc.tcl: pins over max_transition per view: $trans"
if {$n_trans < 0} {
    lappend signoff_fail "max_transition could not be checked in every setup view"
} elseif {$n_trans > 0} {
    lappend signoff_fail "$n_trans pins over max_transition (reports/max_transition_06_signoff.rpt)"
}
# The timer's warning that it could not trace a generated clock (sar_clk, sar_clkc,
# clk1hz) back to its source in some view and used a source latency of 0: every
# hold number of that clock in that view is then wrong. Seen during post-CTS hold
# repair on 19 Nov; it must not happen on the routed design. (The message's
# number is put together here so that this script's own text, which the tool
# echoes into the log, cannot be taken for the warning.)
set _ta_id "TA-[expr {1000 + 18}]"
set n_ta1018 0
catch { set n_ta1018 [get_message -id $_ta_id -count] }
if {$n_ta1018 > 0} { lappend signoff_fail "$_ta_id issued $n_ta1018 times: a generated clock lost its source latency" }

# ---- the database -----------------------------------------------------------------
# Saved with every view still active: a view's clock latencies are kept only
# while it is active, and one switched on again later is timed without them.
# (Three scripts that read this database pick "slow", "typical" and "fast" by
# position among the active views and have to name them instead: see the .mmmc.)
write_db ${block_name}_signoff

# ---- the result, in the log, in the reports and beside the database ---------------
set _result [expr {[llength $signoff_fail] ? "FAIL" : "PASS"}]
# The commit and whether the build's inputs are as committed: asked of git now, by
# ../../signoff/git_state.sh, not taken from the environment (which only says
# what was true when somebody last set it up). Then what the earlier stages'
# stamps in ../outputs say, as they are: the stream-out compares them.
set _commit unknown; set _dirty 1
if {![catch {exec ../../signoff/git_state.sh 2>/dev/null} _g]} {
    set _g [lindex [split [string trim $_g] "\n"] end]
    if {[llength $_g] == 3} { lassign $_g _commit _dirty }
}
set _allow 0
if {[info exists ::env(OF_ALLOW_DIRTY)] && $::env(OF_ALLOW_DIRTY) ne "0" && $::env(OF_ALLOW_DIRTY) ne ""} { set _allow 1 }
set _stages {}
foreach _st {1_synth 2_place 3_cts 4_route} {
    set _v "none"
    if {[file exists $OUT_DIR/stamp_$_st.txt]} {
        set fh [open $OUT_DIR/stamp_$_st.txt r]; set _txt [read $fh]; close $fh
        set _v {}
        foreach _k {commit dirty allow_dirty} {
            if {[regexp -line "^$_k=(.*)\$" $_txt -> _x]} { lappend _v $_x } else { lappend _v ? }
        }
    }
    lappend _stages "stage_$_st=[join $_v { }]"
}
set _lines [list "db=${block_name}_signoff" "commit=$_commit" "dirty=$_dirty" "allow_dirty=$_allow" {*}$_stages \
    "time=[clock seconds]" "date=[clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S %z}]" \
    "drc=$n" "antenna=$n_ant" "antenna_rules=[expr {[info exists of_antenna_rules] ? $of_antenna_rules : "?"}]" "max_transition=$n_trans" "setup_wns=$ws" "hold_wns=$wh" \
    "setup_views=[slack_line $setup_slacks]" "hold_views=[slack_line $hold_slacks]" \
    "extraction_effort=$signoff_effort" "extraction_tech=[expr {[of_qrc_tech] eq "" ? "LEF capacitance table" : [of_qrc_tech]}]" \
    "derate=$OF_DERATE" "generated_clock_latency_warnings=$n_ta1018" "clocks_made_propagated_here=$n_ideal" \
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
