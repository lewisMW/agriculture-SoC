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
# The extraction technology file of the Cadence SKY130 PDK (typical; it is the
# only one there is, see "RC corners" in the .mmmc). OF_QRC_TECH (environment)
# names another file, or `none` to go back, knowingly, to the LEF's capacitance
# table. A missing file is an error, not a fallback.
proc of_qrc_tech {} {
    if {[info exists ::env(OF_QRC_TECH)]} {
        set f $::env(OF_QRC_TECH)
        if {$f eq "none"} { return "" }
    } elseif {[info exists ::env(SKY130)]} {
        set f [file join $::env(SKY130) quantus extraction typical qrcTechFile]
    } else {
        error "timing_margins.tcl: set SKY130 (the Cadence SKY130 PDK) or OF_QRC_TECH to find the extraction technology file; OF_QRC_TECH=none uses the LEF's capacitance table instead"
    }
    if {![file exists $f]} { error "timing_margins.tcl: no extraction technology file $f (OF_QRC_TECH=none uses the LEF's capacitance table instead)" }
    return $f
}
# Post-route extraction effort. `high` is the integrated Quantus engine, the most
# accurate one tried here (`signoff`, the stand-alone tool, is not); it needs a
# Quantus licence. `medium`
# (TQuantus) needs only the technology file. `low` is the native engine: all
# there is without a technology file, and the tool itself says it is not for
# sign-off (IMPEXT-2523 in every log of the 19 Nov build).
# OF_EXTRACT_EFFORT (environment) overrides: low, medium or high.
#
# The sign-off stage and the re-timing script ask for high and fall back to
# medium by themselves if the tool cannot run it (of_extract). The route stage's
# optimiser cannot fall back: its extraction is called from inside opt_design,
# in a script this flow does not own, and a failure there stops the stage. So
# unless OF_EXTRACT_EFFORT says otherwise the route stage asks for medium, and
# the sign-off stage extracts again at high and repairs what differs. Once a
# run has shown that high works here (signoff/run_hold_whatif.sh prints the
# effort it got), build with OF_EXTRACT_EFFORT=high to have both stages on it.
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
    if {$stage eq "signoff"} {
        # crosstalk-aware delays, as the post-route optimiser uses them
        if {[catch { set_db delaycal_enable_si true } e]} { puts "timing_margins.tcl: delaycal_enable_si: $e" }
    }
    if {$stage eq "route"} {
        # Before route_design the pre-route engine is still the current one, and the
        # tool may only note the effort for later (IMPEXT-1081). If it does not keep
        # it, the optimisation after routing runs at the default effort, low; the
        # sign-off stage extracts again at the effort asked for and repairs what
        # that shows, and run_flow.sh prints which effort each stage really used.
        set eff [of_route_effort]
        if {[catch { set_db extract_rc_effort_level $eff; set_db extract_rc_coupled true } e]} {
            puts "timing_margins.tcl: the extraction effort could not be set before routing: $e"
        } else {
            puts "timing_margins.tcl: post-route extraction effort $eff asked for, technology file '[of_qrc_tech]'"
        }
    }
}

# of_extract: post-route extraction of a routed design at the effort asked for,
# falling back from high to medium if the tool cannot do it (no Quantus licence,
# say), never to low unless low was asked for. Returns the effort used.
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
        if {!$bad} { puts "timing_margins.tcl: extracted at effort $eff, technology file '[of_qrc_tech]'"; return $eff }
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

# of_signoff_reports <dir> <tag>: the timing reports of a routed design. The
# shared report_end_step (the flow's procs.tcl) calls report_timing_summary with
# no -checks, which is an error outside simultaneous setup/hold mode
# (TCLCMD-1130 in every stage log) and leaves one table in the file; and
# nothing wrote the constraint checks at all. Every command is caught: the
# caller decides from the returned list of failures.
proc of_signoff_reports {dir tag} {
    set failed {}
    set t $dir/timing
    foreach {name cmd} [list \
        summary_${tag}.rep        "report_timing_summary -checks setup -expand_views > ${t}_summary_${tag}.rep" \
        summary_${tag}.rep(hold)  "report_timing_summary -checks hold -expand_views >> ${t}_summary_${tag}.rep" \
        summary_${tag}.rep(drv)   "report_timing_summary -checks drv >> ${t}_summary_${tag}.rep" \
        check_${tag}.rep          "check_timing -verbose > ${t}_check_${tag}.rep" \
        coverage_${tag}.rep       "report_analysis_coverage > ${t}_coverage_${tag}.rep" \
        clocks_${tag}.rep         "report_clocks > ${t}_clocks_${tag}.rep" \
        clocks_${tag}.rep(unc)    "report_clocks -uncertainty_table >> ${t}_clocks_${tag}.rep" \
        derate_${tag}.rep         "report_timing_derate > ${t}_derate_${tag}.rep" \
    ] {
        if {[catch {uplevel #0 $cmd} e]} { puts "timing_margins.tcl: timing_$name failed: $e"; lappend failed timing_$name }
    }
    # the worst paths of every path group (reg2reg, in2reg, reg2out, in2out,
    # clock gating, recovery/removal), full clock paths, both sides
    foreach side {late early} {
        set f ${t}_groups_${tag}_$side.rep
        file delete -force $f
        if {[catch {
            foreach_in_collection g [get_path_groups *] {
                set gn [get_object_name $g]
                report_timing -$side -group $gn -max_paths 20 -path_type full_clock >> $f
            }
        } e]} { puts "timing_margins.tcl: [file tail $f] failed: $e"; lappend failed [file tail $f] }
    }
    # hold and setup at the memory blocks' pins, view by view
    set f ${t}_memories_${tag}.rep
    file delete -force $f
    if {[catch {
        set fh [open $f w]
        puts $fh "# worst slack at the memory blocks' input pins, per view (ns); the paths follow"
        puts $fh [format "%-6s %-30s %-5s %10s  %s" side view pins slack endpoint]
        foreach side {early late} {
            set which [expr {$side eq "early" ? ".is_hold" : ".is_setup"}]
            foreach v [get_db [get_db analysis_views -if $which] .name] {
                foreach kind {Di0 A0 EN0 WE0} {
                    set pins [of_memory_pins $kind]
                    if {[llength $pins] == 0} { continue }
                    set p [report_timing -collection -$side -view $v -to $pins -max_paths 1]
                    if {[sizeof_collection $p] == 0} { puts $fh [format "%-6s %-30s %-5s %10s" $side $v $kind none]; continue }
                    puts $fh [format "%-6s %-30s %-5s %10.3f  %s" $side $v $kind [get_property $p slack] [get_property $p capturing_point_name]]
                }
            }
        }
        close $fh
        foreach v [get_db [get_db analysis_views -if {.is_hold}] .name] {
            foreach kind {Di0 A0 EN0 WE0} {
                set pins [of_memory_pins $kind]
                if {[llength $pins]} { report_timing -early -view $v -to $pins -max_paths 3 -path_type full_clock >> $f }
            }
        }
    } e]} { catch {close $fh}; puts "timing_margins.tcl: [file tail $f] failed: $e"; lappend failed [file tail $f] }
    return $failed
}
