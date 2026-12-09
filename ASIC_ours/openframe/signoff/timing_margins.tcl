# =====================================================================
# timing_margins.tcl -- the margins the OpenFrame wrapper is optimised and
# signed off with, in one place.
#
# Sourced (it only defines values and procedures) by
#   ../Cadence/scripts/openframe_project_wrapper.mmmc   the extraction file
#   ../Cadence/scripts/cts_setup.tcl, route_setup.tcl   of_timing_margins
#   ../Cadence/scripts/route_drc.tcl                    all of it (sign-off)
#   hold_whatif.tcl                                     the same, on an old database
# The clock uncertainty, the pins' transitions and loads are in
# ../Cadence/inputs/constraints.sdc, which synthesis reads too; this tool's
# set_timing_derate cannot be read from an SDC file, so the derates are here.
#
# Why: the 19 Nov build was signed off with +0.049 ns of worst hold slack at
# the fast 100 C corner, with 1 ps of clock uncertainty, no derate, parasitics
# from the LEF's capacitance table, and no hold analysis at -40 C or at the slow
# corner. A hold failure cannot be repaired on the bench: no clock is slow
# enough.
#
# What the margins do NOT cover. The wires are still extracted from the LEF's
# capacitance table at effort low, as on 19 Nov: the one extraction technology
# file there is for this process cannot be used with this LEF (see of_qrc_tech).
# So the sign-off has
#   - no coupling capacitance worth the name: the LEF gives each layer an area
#     and a fringe capacitance to ground and nothing between wires, so crosstalk
#     delay is not credibly modelled;
#   - no real via resistance: every via counts as 4 ohm (the LEF's own figures,
#     0.4 to 9.3 ohm, are not in a form the tool takes);
#   - no min or max wire corner: one typical one. The open PDK's min and max
#     technology LEFs put wire resistance at -16 to -26 % and +16 to +33 %
#     (met1 to met5). signoff/run_hold_whatif.sh RC_SENS=1 re-times a routed
#     database with every wire's resistance at 0.8 and 1.2 times, which is the
#     only evidence there is of what that spread does.
# The 5 % derate applies to net delays too, and that is all that stands for these.
# =====================================================================

# ---- on-chip variation: early paths 5 % faster, late paths 5 % slower --------
# Applied to cell and net delays, clock and data, in every view, as a flat
# derate with the pessimism of the shared part of the clock path taken out again
# (timing_analysis_cppr both). For a hold check the capturing clock is "late"
# and the launching clock and the data are "early".
#   5 %: the figure ChipFoundry's own sign-off constraints for this frame use
#   (openframe_user_project, openlane/openframe_project_wrapper/signoff.sdc:
#   `set derate 0.05`; their place-and-route file uses 15 % as a repair margin),
#   and OpenLane's default for this cell library. The PDK has no variation
#   tables for the standard cells (no AOCV/LVF), so a flat figure it is. The
#   liberty corners carry the global process, voltage and temperature spread;
#   this covers what differs between two paths on one die: local mismatch,
#   supply drop that is not the same at the launching and the capturing flop
#   (the static IR drop analysis allows 5 % of the supply), and model error.
#   What it does to a hold path here: clock insertion delay is 3.1 to 3.5 ns, so
#   two branches that share nothing are pulled apart by up to 0.35 ns.
set OF_DERATE 0.05

# ---- extraction ----------------------------------------------------------------
# The LEF's capacitance table at effort low, unless OF_QRC_TECH (environment)
# names an extraction technology file.
#
# The Cadence SKY130 PDK has one ($SKY130/quantus/extraction/typical/qrcTechFile),
# and Innovus 22.10 rejects it with this design's technology LEF: the file has
# five metal layers and the local interconnect as a second poly layer, the LEF
# has six routing layers, li1 first (IMPEXT-1220, IMPEXT-1226, and IMPEXT-6189
# for the pre-route estimate; at effort medium the router's engine maps metal1 to
# li1, ..., metal5 to met4 and stops with NREX-94; at effort high the layer map
# that would be needed is not supported). Found by running
# signoff/run_hold_whatif.sh on the 19 Nov database, 28 Nov 2026. So the default
# is no technology file. The option stays for a file that does match the LEF (one
# compiled with li as a routing metal): a file that is named has to exist, and a
# stage that cannot extract with it fails rather than falling back.
proc of_qrc_tech {} {
    if {![info exists ::env(OF_QRC_TECH)]} { return "" }
    set f $::env(OF_QRC_TECH)
    if {$f eq "none" || $f eq ""} { return "" }
    if {![file exists $f]} { error "timing_margins.tcl: OF_QRC_TECH names no file: $f" }
    return $f
}
# Post-route extraction effort. Without a technology file it is low, the native
# engine with the LEF table, of which the tool itself says it is not for sign-off
# (IMPEXT-2523 in every log). With one: `high` (the integrated Quantus engine,
# which needs a Quantus licence) at sign-off, falling back to `medium` (TQuantus)
# if the tool cannot run it (of_extract); `medium` for the route stage, whose
# extraction is called from inside opt_design in a script this flow does not
# own and cannot fall back. OF_EXTRACT_EFFORT (environment) overrides both:
# low, medium or high.
proc of_route_effort {} {
    if {[of_qrc_tech] eq ""} { return low }
    if {[info exists ::env(OF_EXTRACT_EFFORT)]} { return [of_extract_effort] }
    return medium
}
proc of_extract_effort {} {
    if {[of_qrc_tech] eq ""} { return low }
    if {[info exists ::env(OF_EXTRACT_EFFORT)]} {
        if {[lsearch -exact {low medium high} $::env(OF_EXTRACT_EFFORT)] < 0} {
            error "timing_margins.tcl: OF_EXTRACT_EFFORT is '$::env(OF_EXTRACT_EFFORT)'; use low, medium or high"
        }
        return $::env(OF_EXTRACT_EFFORT)
    }
    return high
}

# The delay corners of openframe_project_wrapper.mmmc.
set OF_DELAY_CORNERS {default_delay_corner_max default_delay_corner_min typical_delay_corner
                      cold_delay_corner_min slowcold_delay_corner_max}

# of_timing_margins <stage>: analysis mode, derates and extraction effort.
# Idempotent. stage is cts (clock tree and post-CTS optimisation: the pre-route
# extraction engine is the tool's business), route (before route_design: the
# effort set here is for the optimisation after it) or signoff (a routed design).
proc of_timing_margins {stage} {
    global OF_DERATE OF_DELAY_CORNERS
    # early and late delays on one path, and the shared clock path counted once
    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    # Every active view is optimised. opt_design prunes the views it takes to be
    # dominated (adaptive view pruning) and keeps only its "persistent" lists, which
    # had default_analysis_view_setup alone for setup: on 6 Dec the sign-off stage's
    # repair pass never saw a max_transition violation that exists in the typical
    # view only (the instruction memory's do_lo[3], 1.517 ns against 1.5), and after
    # the pass the pruned views had no timed paths at all.
    foreach side {setup hold} {
        set vs [get_db [get_db analysis_views -if ".is_$side"] .name]
        set_db opt_view_pruning_${side}_views_persistent_list $vs
    }
    set n 0
    foreach dc $OF_DELAY_CORNERS {
        # (a corner whose views are not active cannot take a derate)
        if {[catch {
            set_timing_derate -delay_corner $dc -early [expr {1.0 - $OF_DERATE}]
            set_timing_derate -delay_corner $dc -late  [expr {1.0 + $OF_DERATE}]
        } e]} {
            puts "timing_margins.tcl: no derate on $dc: $e"
        } else { incr n }
    }
    if {$n == 0} { error "timing_margins.tcl: the derate could not be set on any delay corner" }
    puts "timing_margins.tcl: derate -[expr {100*$OF_DERATE}] % early / +[expr {100*$OF_DERATE}] % late on $n delay corners, CPPR on"
    if {$stage eq "route"} {
        # The extraction effort for the optimisation after routing. Nothing to set
        # without a technology file: the tool's default after routing is low, with
        # the LEF table. With one, the effort is asked for here, before
        # route_design; run_flow.sh prints which effort the stage really used.
        set eff [of_route_effort]
        if {$eff eq "low"} {
            puts "timing_margins.tcl: post-route extraction at effort low from the LEF capacitance table (no technology file)"
        } elseif {[catch { set_db extract_rc_effort_level $eff; set_db extract_rc_coupled true } e]} {
            puts "timing_margins.tcl: the extraction effort could not be set before routing: $e"
        } else {
            puts "timing_margins.tcl: post-route extraction effort $eff asked for, technology file '[of_qrc_tech]'"
        }
    }
}

# of_extract: post-route extraction of a routed design at the effort asked for
# (low, from the LEF table, unless there is a technology file), falling back
# from high to medium if the tool cannot do it (no Quantus licence, say), never
# to low unless low was asked for. Returns the effort used.
proc of_error_counts {} {
    set d [dict create]
    if {![catch {report_messages -errors -count} r]} { foreach e $r { catch { dict set d [lindex $e 0] [lindex $e 1] } } }
    return $d
}
proc of_extract {} {
    set want [of_extract_effort]
    if {$want eq "high"} { set tries {high medium} } else { set tries [list $want] }
    foreach eff $tries {
        set before [of_error_counts]
        set_db extract_rc_engine post_route
        set_db extract_rc_effort_level $eff
        set_db extract_rc_coupled true
        set bad [catch {extract_rc} e]
        if {!$bad} {
            # an extraction that printed errors without raising one did not succeed either
            dict for {id n} [of_error_counts] {
                if {[string match IMPEXT* $id] && (![dict exists $before $id] || [dict get $before $id] < $n)} {
                    set bad 1; set e "error message $id"
                }
            }
        }
        if {!$bad} { puts "timing_margins.tcl: extracted at effort $eff, [expr {[of_qrc_tech] eq "" ? "from the LEF capacitance table" : "technology file [of_qrc_tech]"}]"; return $eff }
        puts "timing_margins.tcl: extraction at effort $eff failed: $e"
    }
    error "timing_margins.tcl: post-route extraction failed at effort [join $tries { and }]"
}

# of_view_slacks <early|late>: {view slack ...} of the active views of that side,
# and the worst of them as the last pair, under the name ALL.
proc of_view_slacks {side} {
    set which [expr {$side eq "early" ? ".is_hold" : ".is_setup"}]
    set out {}; set worst ""
    foreach v [get_db [get_db analysis_views -if $which] .name] {
        set p [report_timing -collection -$side -view $v -max_paths 1]
        if {[sizeof_collection $p] == 0} { continue }
        set s [get_property $p slack]
        lappend out $v $s
        if {$worst eq "" || $s < $worst} { set worst $s }
    }
    if {$worst eq ""} { set worst 0.0 }
    lappend out ALL $worst
    return $out
}

# of_max_transition <report>: the pins over their max_transition limit, in every
# active setup view (the tool checks design rules in the late views only; it
# refuses a hold view), all into <report>. Returns {view count ...} with the total
# as the last pair, under the name ALL. A view whose check cannot be run counts as
# -1 and makes ALL -1: a check that did not run must not read as none found.
# The limit is the libraries' (1.5 ns for sky130_fd_sc_hd). The 5 Dec build ended
# with five violations in the typical view and the 6 Dec one with two, on the
# instruction memory's data outputs (do_lo[...]: driven by the block itself over
# 1.4 to 1.6 mm with no buffer), while the route stage had ended with none; the
# sign-off stage did not look.
# An antenna diode's pin is not counted (it is printed, in the report and on a log line):
# sky130_fd_sc_hd__diode_2 is a junction with no input stage and no timing arc, and its
# 1.5 ns is only the limit the library gives every input pin. It is counted after all
# when any other load on its net is above 90 % of its own max_transition, so a slow net
# still fails through its real receivers. (10 Dec: a build ended with one violation,
# the diode that route_design put at the only receiver of the pad input gpio_in[27],
# 2.65 mm from the pad: 2.197 ns at the diode against 1.5, at the receiver, a buf_8 1.6
# um away, the same 2.197 ns against that pin's 5.0; the optimiser may not buffer
# between an input port and a diode.)
proc of_diode_exempt {{frac 0.9}} {
    set ex {}
    foreach p [get_db [get_db insts -if {.base_cell.name == sky130_fd_sc_hd__diode_2}] .pins -if {.base_name == DIODE}] {
        set ok 1; set worst ""
        foreach q [get_db [get_db $p .net] .loads] {
            if {$q eq $p || [get_db $q .obj_type] ne "pin"} continue
            if {[get_db $q .inst.base_cell.name] eq "sky130_fd_sc_hd__diode_2"} continue
            set lim ""; catch {set lim [get_db $q .max_transition]}
            if {![string is double -strict $lim] || $lim <= 0} continue
            set sl 0.0
            foreach a {slew_max_rise slew_max_fall} { set v ""; catch {set v [get_db $q .$a]}; if {[string is double -strict $v] && $v > $sl} { set sl $v } }
            set r [expr {$sl / $lim}]
            if {$worst eq "" || $r > [lindex $worst 0]} { set worst [list $r $sl $lim [get_db $q .inst.base_cell.name]] }
            if {$r > $frac} { set ok 0 }
        }
        if {$ok} { dict set ex [get_db $p .name] $worst }
    }
    return $ex
}
proc of_max_transition {rpt {frac 0.9}} {
    set fh [open $rpt w]; close $fh
    set out {}; set all 0
    set exempt [of_diode_exempt $frac]
    foreach v [get_db [get_db analysis_views -if {.is_setup}] .name] {
        set tmp $rpt.$v
        file delete -force $tmp
        if {[catch { report_constraint -drv_violation_type max_transition -all_violators -view $v > $tmp } e]
            || ![file exists $tmp]} {
            puts "timing_margins.tcl: max_transition in $v could not be checked: $e"
            lappend out $v -1; set all -1; continue
        }
        set fh [open $tmp r]; set txt [read $fh]; close $fh
        file delete -force $tmp
        # a view that times no path checks nothing (after an optimisation that pruned it)
        if {[sizeof_collection [report_timing -collection -late -view $v -max_paths 1]] == 0} {
            puts "timing_margins.tcl: max_transition in $v not checked: the view times no path"
            lappend out $v -1; set all -1; continue
        }
        # one violation = one "<pin> <required> <actual> <slack> <view>" line, slack negative;
        # an antenna diode's pin is not counted when of_diode_exempt clears it (above)
        set n 0; set dl {}
        foreach {line pin} [regexp -all -inline -line {^\s*(\S+)\s+[-0-9.]+\s+[-0-9.]+\s+-[0-9.]+\s+\S+\s*$} $txt] {
            if {[dict exists $exempt $pin]} {
                lassign [dict get $exempt $pin] _r _s _l _c
                lappend dl [format "%s (%s; the net's other loads at most %.0f %% of their limit: %s at %s ns against %s)" $pin [string trim $line] [expr {100.0 * ($_r eq "" ? 0 : $_r)}] $_c $_s $_l]
            } else { incr n }
        }
        set fh [open $rpt a]
        puts $fh "## view $v: $n pins over max_transition[expr {[llength $dl] ? ", and [llength $dl] antenna-diode pin(s) not counted" : ""}]"
        foreach d $dl { puts $fh "## not counted: antenna diode $d" }
        puts $fh $txt; close $fh
        if {[llength $dl]} { puts "timing_margins.tcl: max_transition in $v: [llength $dl] antenna-diode pin(s) not counted: [join $dl {; }]" }
        lappend out $v $n
        if {$all >= 0} { incr all $n }
    }
    lappend out ALL $all
    return $out
}

# The memory blocks' input pins, by kind: where the 19 Nov build's worst hold
# and setup paths end, and where the hold requirement grows fastest from the
# fast corner to the slow one (data-in hold 0.5 to 0.8 ns fast, 1.3 to 2.3 ns
# slow in the blocks' libraries, while the padding cells slow down by 2.5).
# Returns pin objects of every memory block (the prebuilt DFFRAM... cells or the
# compiler's RAM... cells).
proc of_memory_pins {kind} {
    set pins {}
    foreach pat {DFFRAM* RAM*} {
        foreach i [get_db insts -if ".base_cell.name == $pat"] {
            foreach p [get_db $i .pins -if ".base_name == ${kind}*"] { lappend pins $p }
        }
    }
    return $pins
}

# Where a path into a memory starts: the hold paths that matter come from the
# bus bridge's registers (address, write data and strobes, a few gates away) and
# from the processor's own registers; anything else is listed apart.
proc of_startpoint_class {name} {
    if {[string first / $name] < 0}          { return port }
    if {[string match *ahb_to_sram* $name]}  { return bridge }
    if {[string match *u_cpu_0_* $name]}     { return processor }
    return other
}

# of_memory_report <file>: for every hold view, the transition at each memory
# block's CLK pin, then the worst hold slack at EVERY input pin of every block
# with the class of the startpoint behind it, from the 50 worst paths to each pin
# (so that a bridge-launched path is seen even where a port-launched one is worse).
# The two small blocks' scalar libraries were characterised for one clock
# transition; above about 0.2 ns at the CLK pin they are optimistic (the
# extracted models, which the .mmmc prefers, have the dependence: data-in hold
# of the 256-word block 1.82 to 2.34 ns at the slow corner).
proc of_memory_report {file} {
    set fh [open $file w]
    puts $fh "# hold at the memory blocks' input pins, per view (ns). Startpoint classes: bridge = the bus bridge's"
    puts $fh "# registers (*ahb_to_sram*), processor = the processor's (*u_cpu_0_*), other = any other register, port."
    set insts {}
    foreach pat {DFFRAM* RAM*} { foreach i [get_db insts -if ".base_cell.name == $pat"] { lappend insts $i } }
    foreach v [lsort [get_db [get_db analysis_views -if {.is_hold}] .name]] {
        puts $fh ""
        puts $fh "## view $v: transition at the CLK pins (ns; rise, fall), and the clock's latest arrival there"
        foreach i $insts {
            set ck [lindex [get_db $i .pins -if {.base_name == CLK}] 0]
            set vals {}
            foreach prop {slew_max_rise slew_max_fall arrival_max_rise} {
                if {[catch {set x [get_property [get_pins [get_db $ck .name]] $prop -view $v]} e]} { set x ? }
                lappend vals $x
            }
            set flag ""
            catch { if {[lindex $vals 0] > 0.2 || [lindex $vals 1] > 0.2} { set flag "  (over 0.2 ns)" } }
            puts $fh [format "   %-9s %-9s %-9s %-14s %s%s" {*}$vals [get_db $i .base_cell.name] [get_db $i .name] $flag]
        }
        puts $fh "## view $v: worst hold slack per pin, the class of its startpoint, and the worst per class"
        puts $fh [format "   %9s  %-9s  %-44s %s" slack from "worst per class" pin]
        foreach kind {Di0 A0 EN0 WE0} {
            set pins [of_memory_pins $kind]
            if {[llength $pins] == 0} { continue }
            array unset w; array set w {}
            set paths [report_timing -collection -early -view $v -to $pins -max_paths 20000 -nworst 50]
            foreach_in_collection p $paths {
                set e [get_property $p capturing_point_name]; set x [get_property $p slack]
                set c [of_startpoint_class [get_property $p launching_point_name]]
                if {![info exists w($e,all)] || $x < [lindex $w($e,all) 0]} { set w($e,all) [list $x $c] }
                if {![info exists w($e,$c)]  || $x < $w($e,$c)} { set w($e,$c) $x }
            }
            set rows {}
            foreach k [array names w *,all] {
                set e [string range $k 0 end-4]; set per {}
                foreach c {bridge processor other port} { if {[info exists w($e,$c)]} { lappend per "$c [format %.3f $w($e,$c)]" } }
                lappend rows [list [lindex $w($k) 0] [lindex $w($k) 1] [join $per {, }] $e]
            }
            foreach r [lsort -real -index 0 $rows] { puts $fh [format "   %9.3f  %-9s  %-44s %s" {*}$r] }
        }
    }
    close $fh
}

# of_signoff_reports <dir> <tag>: the timing reports of a routed design. The
# shared report_end_step (the flow's procs.tcl) calls report_timing_summary with
# no -checks, which is an error outside simultaneous setup/hold mode
# (TCLCMD-1130 in every stage log) and leaves one table in the file; and
# nothing wrote the constraint checks at all.
#   timing_summary_<tag>.rep    setup, hold and design-rule tables, per view
#   timing_check_<tag>.rep      check_timing -verbose
#   timing_coverage_<tag>.rep   report_analysis_coverage
#   timing_clocks_<tag>.rep     report_clocks, with the uncertainty table
#       Those four are returned in the list of failures if they cannot be written
#       (each ran on the 19 Nov database, 28 Nov 2026); the rest are reported on
#       the console if they fail, and the caller is not told:
#   timing_derate_<tag>.rep     the derates in force
#   timing_views_<tag>.rep      the active views with the library files each uses
#                               (which model each memory block is timed with)
#   timing_clock_modes_<tag>.rep   every clock: propagated or ideal
#   timing_pin_insertion_<tag>.rep the clock tree's pin insertion delays (the
#                               memory blocks' CLK pins, see cts_setup.tcl)
#   timing_checks_<tag>_{late,early}.rep   20 paths, with the full clock path, per
#                               kind of check: setup, recovery, clock-gating setup
#                               / hold, removal, clock-gating hold; then from the
#                               input pins and to the output pins
#   timing_memories_<tag>.rep   of_memory_report
proc of_signoff_reports {dir tag} {
    set failed {}
    set t $dir/timing
    foreach {name must cmd} [list \
        summary_${tag}.rep        1 "report_timing_summary -checks setup -expand_views > ${t}_summary_${tag}.rep" \
        summary_${tag}.rep(hold)  1 "report_timing_summary -checks hold -expand_views >> ${t}_summary_${tag}.rep" \
        summary_${tag}.rep(drv)   1 "report_timing_summary -checks drv >> ${t}_summary_${tag}.rep" \
        check_${tag}.rep          1 "check_timing -verbose > ${t}_check_${tag}.rep" \
        coverage_${tag}.rep       1 "report_analysis_coverage > ${t}_coverage_${tag}.rep" \
        clocks_${tag}.rep         1 "report_clocks > ${t}_clocks_${tag}.rep" \
        clocks_${tag}.rep(unc)    1 "report_clocks -uncertainty_table >> ${t}_clocks_${tag}.rep" \
        derate_${tag}.rep         0 "report_timing_derate > ${t}_derate_${tag}.rep" \
        views_${tag}.rep          0 "report_analysis_views -type active > ${t}_views_${tag}.rep" \
        pin_insertion_${tag}.rep  0 "report_pin_insertion_delays -out_file ${t}_pin_insertion_${tag}.rep" \
    ] {
        if {[catch {uplevel #0 $cmd} e]} {
            puts "timing_margins.tcl: timing_$name failed: $e"
            if {$must} { lappend failed timing_$name }
        }
    }
    # every clock: propagated or ideal
    if {[catch {
        set fh [open ${t}_clock_modes_${tag}.rep w]
        puts $fh "# clock, is_propagated_clock (a clock that is not propagated is timed with no clock tree: ideal)"
        foreach_in_collection c [all_clocks] { puts $fh [format "%-12s %s" [get_object_name $c] [get_property $c is_propagated_clock]] }
        close $fh
    } e]} { catch {close $fh}; puts "timing_margins.tcl: timing_clock_modes_${tag}.rep failed: $e" }
    # the worst paths per kind of check, then at the pins. The tool refuses -check_type
    # together with -late / -early ("incompatible options": the six sections were empty
    # on the chip of 8 Dec), and without a side it takes the hold-side check types only
    # in simultaneous setup/hold mode: so the six are written in that mode, without a
    # side (on that chip's database: 20 paths each), and the mode is put back after.
    # The cost is two more timing updates, into the mode and out of it (about four
    # minutes each on that chip).
    set _sim [get_db timing_enable_simultaneous_setup_hold_mode]
    set_db timing_enable_simultaneous_setup_hold_mode true
    foreach {side types} {late {setup recovery clock_gating_setup} early {hold removal clock_gating_hold}} {
        set f ${t}_checks_${tag}_$side.rep
        file delete -force $f
        foreach ct $types {
            set fh [open $f a]; puts $fh "\n######## check type: $ct ########"; close $fh
            if {[catch { report_timing -check_type $ct -max_paths 20 -path_type full_clock >> $f } e]} {
                puts "timing_margins.tcl: [file tail $f], $ct: $e"
                set fh [open $f a]; puts $fh "REPORT_ERROR: $e"; close $fh
            }
        }
    }
    set_db timing_enable_simultaneous_setup_hold_mode $_sim
    foreach {side types} {late {setup recovery clock_gating_setup} early {hold removal clock_gating_hold}} {
        set f ${t}_checks_${tag}_$side.rep
        foreach {what args} [list "from the input pins" [list -from [all_inputs]] "to the output pins" [list -to [all_outputs]]] {
            set fh [open $f a]; puts $fh "\n######## $what ########"; close $fh
            if {[catch { report_timing -$side {*}$args -max_paths 20 -path_type full_clock >> $f } e]} {
                puts "timing_margins.tcl: [file tail $f], $what: $e"
            }
        }
    }
    if {[catch { of_memory_report ${t}_memories_${tag}.rep } e]} {
        puts "timing_margins.tcl: timing_memories_${tag}.rep failed: $e"
    }
    return $failed
}
