# =====================================================================
# hold_whatif.tcl -- re-time a routed database with the sign-off margins,
# without touching the layout: what do hold and setup look like once the
# views, the memory models, the uncertainty and the derates are the ones of
# timing_margins.tcl, openframe_project_wrapper.mmmc and constraints.sdc?
#
#   innovus -stylus -no_gui -batch \
#     -execute "set DB <routed db dir>; set OUT <dir>; set SIGNOFF_DIR <this dir>; ..." \
#     -files hold_whatif.tcl < /dev/null
#   (run_hold_whatif.sh does this, checks the files first and prints the summary)
#
# Written for the 19 Nov 2026 sign-off database, which was built before any of
# the margins existed (two hold views, 1 ps of uncertainty, no derate, generated
# clocks ideal); it also re-times a database of the new flow. Nothing is
# optimised, moved or saved.
#
# The margins go on one at a time and every step's numbers are written before
# the next one starts:
#   1 as_built     the database as it was signed off, but with every clock
#                  propagated (the 19 Nov one had sar_clk and clk1hz ideal)
#   2 views        + hold at ss 100 C, ff -40 C and ss -40 C (five hold views)
#   3 models       + the extracted models of the two small memory blocks in place
#                    of their scalar libraries, in every view (only if the wrapper
#                    found them and the database is of the old flow)
#   4 constraints  + the constraints' own clock uncertainties (read from constraints.sdc:
#                    0.1 ns set-up, 0.25 ns hold, 0.5 ns for hold at the memory
#                    blocks, the pins' transitions and loads, the 15 ns limit to
#                    every ADC macro's control pins (27 a macro)
#   5 derates      + 5 % early / late on-chip-variation derates, with the shared
#                    clock path's pessimism removed
#   then, for step 5: histograms, the 200 worst hold endpoints by kind, the
#   memories' pins, the ADC macro's control pins, and the sign-off reports
#   6 rc_res_0.8, rc_res_1.2   (only with RC_SENS=1) step 5 again with every wire's
#                    resistance scaled: the spread between the PDK's min and max
#                    technology LEFs, for which there is no corner. Extraction
#                    stays what it is (the LEF table, effort low).
#   7 extraction   (only if OF_QRC_TECH names an extraction technology file) step
#                    5 with wires extracted from it. LAST, because a file the tool
#                    rejects (the Cadence SKY130 PDK's is one) leaves the session
#                    without parasitics: nothing is computed after this step.
# The clock period is the database's own throughout (30 ns on 19 Nov).
#
# Views and clock latencies. Clock-tree synthesis gives each view that is active
# at the time its clock latencies (the offset that keeps paths from the pins and
# between clocks consistent with the clock tree's insertion delay); a view made
# or activated later has none, and those paths then come out wrong by 1 to 5 ns.
# So, for a database of the old flow:
#   - slow hold is taken in the database's own slow view,
#     default_analysis_view_setup, which has its latencies;
#   - the ff -40 C and ss -40 C views have to be made here. They are given the
#     latency file of the 100 C view of the same process corner if the database
#     has one where it is looked for; the summary says whether it did. Borrowed
#     latencies are off by what the clock tree differs between the two
#     temperatures (a few per cent of 3 to 4 ns), which register-to-register
#     paths on one clock do not see.
# Every step is therefore reported twice per hold view: all paths, and the paths
# launched by registers on the system clock `clk` only, which need no latency
# and are valid in any view. Believe the second where the summary says a view's
# latencies are borrowed or missing.
#
# Variables, set with -execute:
#   DB OUT SIGNOFF_DIR   required
#   COLD_LIBS            library files of the ff -40 C view  } needed only if the
#   SLOWCOLD_LIBS        library files of the ss -40 C view  } database lacks them
#   SLOW_LIBS TYPICAL_LIBS FAST_LIBS   the three old library sets again, with the
#                        extracted memory models: given, step 3 runs
#   RC_SENS              1 to run step 6 (about 5 minutes more)
#   ADC_COUNT            the ADC macros the configuration has (run_hold_whatif.sh gives
#                        adc_macros.py count): the control-pin step fails if the design
#                        has another number
#   ADC_STEP_ONLY        1: only the ADC control pins' step (limit and report), in the
#                        database's own views
#   CPUS                 threads (8)
#
# Output in OUT:
#   summary.txt              per step and view: worst slack, number of failing
#                            endpoints and their sum, for all paths and for
#                            clk-register-launched ones; then the detail of step 5
#   steps/<step>_{hold,setup}_<view>.txt   every endpoint under the listing limit:
#                            slack, endpoint, startpoint
#   histogram_{hold,setup}.txt, worst200_hold.txt, adc_control_pins.txt
#   reports/                 timing_margins.tcl's sign-off reports, tag "whatif"
#   HOLD_WHATIF_DONE         written last
# =====================================================================
foreach v {DB OUT SIGNOFF_DIR} { if {![info exists $v]} { puts "HOLD_WHATIF_ERROR: set $v with -execute"; exit 1 } }
if {![info exists CPUS]} { set CPUS 8 }
if {![info exists RC_SENS]} { set RC_SENS 0 }
file mkdir $OUT/steps $OUT/reports
set OUT [file normalize $OUT]
source $SIGNOFF_DIR/timing_margins.tcl

set_multi_cpu_usage -local_cpu $CPUS
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "hold_whatif.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
set TOP [get_db current_design .name]
set n_ideal0 0; catch { set n_ideal0 [get_message -id TCLCMD-1126 -count] }
set_interactive_constraint_modes [get_db constraint_modes .name]
set_propagated_clock [all_clocks]
set n_ideal 0; catch { set n_ideal [expr {[get_message -id TCLCMD-1126 -count] - $n_ideal0}] }

set SUM [open $OUT/summary.txt w]
proc say {msg} { global SUM; puts "HOLD_WHATIF $msg"; puts $SUM $msg; flush $SUM }
say "# hold_whatif.tcl on $DB ([clock format [clock seconds] -format {%Y-%m-%d %H:%M}])"
say "# design $TOP; slack in ns; 'failing' counts endpoints with negative slack (at most 5000 listed per view)"
say "# clocks the database had ideal, set propagated here: $n_ideal (count of the tool's messages; one per clock and view)"
say "# 'clk regs' columns: only paths launched by registers on the system clock clk (valid whatever a view's clock latencies)"
say ""
say [format "%-12s %-5s %-30s %9s %8s %10s   %9s %8s" step side view worst failing sum "clk regs" failing]

# ---- one step's numbers ---------------------------------------------------------
# Every endpoint with slack under the limit, one path each: hold under 0.3 ns,
# setup under 1 ns. Returns the worst hold slack over the views.
proc wi_count {paths} {
    set n 0; set sum 0.0; set worst ""
    foreach_in_collection p $paths {
        set s [get_property $p slack]
        if {$worst eq "" || $s < $worst} { set worst $s }
        if {$s < 0} { incr n; set sum [expr {$sum + $s}] }
    }
    return [list $worst $n $sum]
}
proc wi_step {step} {
    global OUT
    set worst_hold 999.0
    foreach side {early late} {
        set which [expr {$side eq "early" ? ".is_hold" : ".is_setup"}]
        set word  [expr {$side eq "early" ? "hold" : "setup"}]
        set limit [expr {$side eq "early" ? 0.3 : 1.0}]
        foreach v [lsort [get_db [get_db analysis_views -if $which] .name]] {
            set paths [report_timing -collection -$side -view $v -max_paths 5000 -nworst 1 -max_slack $limit]
            set fh [open $OUT/steps/${step}_${word}_$v.txt w]
            foreach_in_collection p $paths {
                puts $fh "[get_property $p slack] [get_property $p capturing_point_name] <- [get_property $p launching_point_name]"
            }
            close $fh
            lassign [wi_count $paths] worst n sum
            if {$worst eq ""} {
                # nothing under the limit: the worst path, whatever it is
                set p [report_timing -collection -$side -view $v -max_paths 1]
                if {[sizeof_collection $p]} { set worst [get_property $p slack] } else { set worst 999.0 }
            }
            set extra ""
            if {$side eq "early"} {
                # the same from the system clock's registers only
                set regs [all_registers -clock clk -clock_pins]
                lassign [wi_count [report_timing -collection -early -view $v -from $regs -max_paths 5000 -nworst 1 -max_slack $limit]] rw rn rsum
                if {$rw eq ""} { set extra [format "   %9s %8d" ">$limit" 0] } else { set extra [format "   %9.3f %8d" $rw $rn] }
                if {$worst < $worst_hold} { set worst_hold $worst }
            }
            say "[format "%-12s %-5s %-30s %9.3f %8d %10.3f" $step $word $v $worst $n $sum]$extra"
        }
    }
    return $worst_hold
}
proc wi_try {what body} {
    if {[catch {uplevel 1 $body} e]} { say "# STEP FAILED: $what: $e"; return 0 }
    return 1
}

# ---- the ADC macros' control pins: the procs of two steps further down (the limit in step 4, the report after
# step 5), defined here so that ADC_STEP_ONLY can run them alone
# the ADC macros' control pins (sar_macro* or the earlier sar_afe): on their own, so that a tool that will not take a
# limit to a pin with no timing check does not cost the rest of the step.
# The limit is each macro's own (constraints.sdc, ADC_DAC_MAX_DELAY: the digital part of the half ADC clock period in
# which that macro's DAC settles, and its 27 arrivals within 15 ns of each other), so it is set per macro and does not
# change with the number of macros: every macro of the chip must have its 27 control pins (sample, ctlp[7:0],
# ctln[7:0], trima[4:0], trimb[4:0]; an improved macro's samplep, samplez or lift[1:0] are bounded with them, as in
# constraints.sdc), and the macros must be as many as the configuration has (ADC_COUNT, from run_hold_whatif.sh:
# adc_macros.py count; not checked if it is not given).
proc adc_macro_insts {} {
    return [concat [get_db insts -if {.base_cell.name == sar_afe*}] [get_db insts -if {.base_cell.name == sar_macro*}]]
}
# {the macro's 27 control pins} {its extra control pins}
proc adc_ctl_pins_of {i} {
    set base {}; set extra {}
    foreach pat {sample ctlp* ctln* trima* trimb*} {
        foreach p [get_db $i .pins -if ".base_name == $pat"] { lappend base $p }
    }
    foreach pat {samplep samplez lift*} {
        foreach p [get_db $i .pins -if ".base_name == $pat"] { lappend extra $p }
    }
    return [list $base $extra]
}
proc adc_ctl_pins {} {
    set pins {}
    foreach i [adc_macro_insts] { lassign [adc_ctl_pins_of $i] b x; set pins [concat $pins $b $x] }
    return $pins
}
proc adc_ctl_limit {} {
    global adc_limit ADC_COUNT
    set adc_insts [adc_macro_insts]
    if {[llength $adc_insts] == 0} { error "no ADC macro (sar_macro*, sar_afe*) in the design" }
    if {[info exists ADC_COUNT] && $ADC_COUNT ne "" && [llength $adc_insts] != $ADC_COUNT} {
        error "found [llength $adc_insts] ADC macros, the configuration has $ADC_COUNT"
    }
    set adc_n_extra 0
    foreach i $adc_insts {
        lassign [adc_ctl_pins_of $i] b x
        if {[llength $b] != 27} { error "found [llength $b] control pins on [get_db $i .name], not 27" }
        incr adc_n_extra [llength $x]
    }
    set adc_pins [adc_ctl_pins]
    set_max_delay 15.0 -to $adc_pins
    set adc_limit 1
    say "# the 15 ns limit is set to [llength $adc_pins] control pins: [llength $adc_insts] ADC macro(s) (expected: [expr {[info exists ADC_COUNT] && $ADC_COUNT ne {} ? $ADC_COUNT : {not given}}]), 27 each, $adc_n_extra extra (samplep, samplez, lift)"
}

# the ADC macros' control pins: when they arrive, and how far apart, macro by macro (the limit is each macro's own)
proc adc_ctl_report {} {
    global OUT adc_limit
    say ""
    if {!$adc_limit} { say "# the ADC macros' control pins: the 15 ns limit could not be set (see above)"; return }
    set fh [open $OUT/adc_control_pins.txt w]
    puts $fh "# slack against the 15 ns limit, slow setup view: slack path_delay pin <- startpoint"
    set n_all 0; set n_timed_all 0; set worst ""; set widest 0.0; set n_macro 0
    foreach i [adc_macro_insts] {
        lassign [adc_ctl_pins_of $i] b x
        set lo ""; set hi ""; set n_timed 0; set n_pins [expr {[llength $b] + [llength $x]}]
        foreach pin [concat $b $x] {
            set p [report_timing -collection -late -view default_analysis_view_setup -to $pin -max_paths 1]
            if {![sizeof_collection $p]} { puts $fh "untimed [get_db $pin .name]"; continue }
            set s [get_property $p slack]; incr n_timed
            puts $fh "$s [get_property $p path_delay] [get_db $pin .name] <- [get_property $p launching_point_name]"
            if {$lo eq "" || $s < $lo} { set lo $s }; if {$hi eq "" || $s > $hi} { set hi $s }
        }
        incr n_all $n_pins; incr n_timed_all $n_timed; incr n_macro
        if {$n_timed} {
            say "#   [get_db $i .name]: $n_timed of $n_pins timed; slack [format %.3f $lo] to [format %.3f $hi] ns, arriving within [format %.3f [expr {$hi - $lo}]] ns of each other"
            if {$worst eq "" || $lo < $worst} { set worst $lo }
            if {$hi - $lo > $widest} { set widest [expr {$hi - $lo}] }
        } else { say "#   [get_db $i .name]: NONE of its $n_pins control pins is timed" }
    }
    close $fh
    if {$n_timed_all == 0} { say "# the ADC macros' control pins: NONE is timed: the tool does not take a limit to these pins"
    } elseif {$n_timed_all != $n_all} { error "the ADC macros' control pins: only $n_timed_all of $n_all are timed against the 15 ns limit ($n_macro macros)"
    } else { say "# the ADC macros' control pins: $n_timed_all of $n_all timed against the 15 ns limit ($n_macro macros); worst slack [format %.3f $worst] ns; within one macro the arrivals are at most [format %.3f $widest] ns apart (adc_control_pins.txt)" }
}

# ---- the ADC control pins' steps alone (ADC_STEP_ONLY 1): the limit set in the database's own views and the
# per-macro report, nothing else: to try them in a few minutes (the whole what-if takes twenty)
if {[info exists ADC_STEP_ONLY] && $ADC_STEP_ONLY} {
    set adc_limit 0
    wi_try "the 15 ns limit to the ADC macros' control pins" { adc_ctl_limit }
    wi_try "ADC control pins" { adc_ctl_report }
    close $SUM
    set fh [open $OUT/HOLD_WHATIF_DONE w]; puts $fh "[clock format [clock seconds]] $DB (ADC_STEP_ONLY)"; close $fh
    puts "HOLD_WHATIF_DONE $OUT"
    exit 0
}

# ---- 1. as built -----------------------------------------------------------------
wi_try "as built" { wi_step as_built }

# ---- 2. the slow and cold hold views -----------------------------------------------
# a view's latency file in the database, if it is where the tool's own copy has it
proc db_latency_file {view} {
    global DB
    foreach pat [list $DB/*/views/$view/latency.sdc $DB/views/$view/latency.sdc $DB/*/*/views/$view/latency.sdc] {
        set f [glob -nocomplain $pat]
        if {[llength $f]} { return [lindex $f 0] }
    }
    return ""
}
# the constraint modes of the active setup and hold views
proc wi_active_modes {} {
    set m {}
    foreach v [concat [get_db analysis_views -if {.is_setup}] [get_db analysis_views -if {.is_hold}]] {
        set n [get_db $v .constraint_mode.name]
        if {[lsearch -exact $m $n] < 0} { lappend m $n }
    }
    return $m
}
set have [get_db analysis_views .name]
set old_flow [expr {[lsearch -exact $have cold_analysis_view_hold] < 0}]
wi_try "views" {
    if {$old_flow} {
        foreach {v what} {COLD_LIBS {ff -40 C} SLOWCOLD_LIBS {ss -40 C}} {
            if {![info exists $v] || [llength [set $v]] == 0} { error "the database has no $what view: set $v" }
            foreach f [set $v] { if {![file exists $f]} { error "$v: no file $f" } }
        }
        create_library_set -name cold_libset_min -timing $COLD_LIBS
        create_library_set -name slowcold_libset_max -timing $SLOWCOLD_LIBS
        create_timing_condition -name cold_mapping_tc -library_sets [list cold_libset_min]
        create_timing_condition -name slowcold_mapping_tc -library_sets [list slowcold_libset_max]
        create_delay_corner -name cold_delay_corner_min -timing_condition cold_mapping_tc -rc_corner default_rc_corner
        create_delay_corner -name slowcold_delay_corner_max -timing_condition slowcold_mapping_tc -rc_corner default_rc_corner
        create_analysis_view -name cold_analysis_view_hold -constraint_mode default_constraint_mode -delay_corner cold_delay_corner_min
        create_analysis_view -name slowcold_analysis_view_hold -constraint_mode default_constraint_mode -delay_corner slowcold_delay_corner_max
        say "# database of the old flow. Views and their clock latencies:"
        say "#   default_analysis_view_hold, typical_analysis_view, default_analysis_view_setup (slow; used for slow hold too): the database's own"
        foreach {v from dc} {cold_analysis_view_hold default_analysis_view_hold cold_delay_corner_min
                             slowcold_analysis_view_hold default_analysis_view_setup slowcold_delay_corner_max} {
            set f [db_latency_file $from]
            if {$f ne "" && ![catch {update_analysis_view -name $v -delay_corner $dc -latency_file $f} e]} {
                say "#   $v (made here): BORROWED from $from; paths from pins and between clocks are approximate there"
            } else {
                say "#   $v (made here): NONE ([expr {$f eq "" ? "no latency file found for $from" : $e}]); only the 'clk regs' columns mean anything there"
            }
        }
        set_analysis_view -setup {default_analysis_view_setup typical_analysis_view} \
                          -hold  {cold_analysis_view_hold default_analysis_view_hold typical_analysis_view default_analysis_view_setup slowcold_analysis_view_hold}
    } else {
        say "# database of the new flow: its five hold views, each with the latencies clock-tree synthesis gave it"
        set_analysis_view -setup {default_analysis_view_setup typical_analysis_view} \
                          -hold  {cold_analysis_view_hold default_analysis_view_hold typical_analysis_view slow_analysis_view_hold slowcold_analysis_view_hold}
    }
    # only the constraint modes of the views now active: the database also has the
    # scan-shift mode, and naming a mode no active view uses is an error (TCLCMD-1047),
    # after which no mode is interactive and every later constraint fails
    set_interactive_constraint_modes [wi_active_modes]
    set_propagated_clock [all_clocks]
    wi_step views
}

# ---- 3. the two small memory blocks' extracted models --------------------------------
if {$old_flow && [info exists SLOW_LIBS] && [info exists TYPICAL_LIBS] && [info exists FAST_LIBS]} {
    wi_try "models" {
        foreach {set libs} [list default_libset_max $SLOW_LIBS typical_libset $TYPICAL_LIBS default_libset_min $FAST_LIBS] {
            foreach f $libs { if {![file exists $f]} { error "no file $f" } }
            update_library_set -name $set -timing $libs
        }
        set_interactive_constraint_modes [wi_active_modes]
        set_propagated_clock [all_clocks]
        say "# the memory blocks' extracted models are now in every view (step 2 already had them in the two views made here)"
        wi_step models
    }
}

# ---- 4. the constraints' new numbers (constraints.sdc has the reasons) -----------------
wi_try "constraints" {
    # The four uncertainties are the constraints' own (Cadence/inputs/constraints.sdc), read here and not
    # repeated: a copy of them in this script stayed at 0.1 ns for hold when the constraints went to 0.25 ns,
    # and this step would then have put a database built with the larger margin BACK to the smaller one.
    set wi_sdc [file join $SIGNOFF_DIR .. Cadence inputs constraints.sdc]
    set wi_fh [open $wi_sdc r]; set wi_txt [read $wi_fh]; close $wi_fh
    foreach wi_v {SETUP_UNCERTAINTY HOLD_UNCERTAINTY HOLD_UNCERTAINTY_MEMORY INTER_CLOCK_UNCERTAINTY} {
        if {[llength [regexp -all -inline -line "^set\\s+$wi_v\\s+\\S+" $wi_txt]] != 1 ||
            ![regexp -line "^set\\s+$wi_v\\s+(\[0-9.\]+)\\s*\$" $wi_txt -> wi_unc($wi_v)]} {
            error "constraints.sdc: no single plain 'set $wi_v <number>' line"
        }
    }
    say "# uncertainties from constraints.sdc: setup $wi_unc(SETUP_UNCERTAINTY), hold $wi_unc(HOLD_UNCERTAINTY), hold at the memory blocks $wi_unc(HOLD_UNCERTAINTY_MEMORY), between the two clocks $wi_unc(INTER_CLOCK_UNCERTAINTY) ns"
    set_clock_uncertainty -setup $wi_unc(SETUP_UNCERTAINTY) [all_clocks]
    set_clock_uncertainty -hold  $wi_unc(HOLD_UNCERTAINTY)  [all_clocks]
    set_clock_uncertainty -setup $wi_unc(INTER_CLOCK_UNCERTAINTY) -rise_from [get_clocks swdclk] -rise_to [get_clocks clk]
    set_clock_uncertainty -setup $wi_unc(INTER_CLOCK_UNCERTAINTY) -rise_from [get_clocks clk] -rise_to [get_clocks swdclk]
    set mem_clk {}
    foreach pat {DFFRAM* RAM*} { foreach i [get_db insts -if ".base_cell.name == $pat"] { lappend mem_clk [get_db $i .name]/CLK } }
    if {[llength $mem_clk] < 4} { error "found [llength $mem_clk] memory blocks" }
    set_clock_uncertainty -hold $wi_unc(HOLD_UNCERTAINTY_MEMORY) [get_pins $mem_clk]
    set in_ports [get_ports {gpio_in[*] resetb_l porb_l por_l mask_rev[*] gpio_loopback_one[*] gpio_loopback_zero[*]}]
    set_input_transition -min 0.05 $in_ports
    set_input_transition -max 1.19 $in_ports
    set_input_transition 0.5 [get_ports {gpio_in[38] gpio_in[20]}]
    set out_ports [get_ports {gpio_out[*] gpio_oeb[*] gpio_inp_dis[*] gpio_ib_mode_sel[*] gpio_vtrip_sel[*] gpio_slow_sel[*] gpio_holdover[*] gpio_analog_en[*] gpio_analog_sel[*] gpio_analog_pol[*] gpio_dm2[*] gpio_dm1[*] gpio_dm0[*]}]
    set_load -min 0.005 $out_ports
    set_load -max 0.075 $out_ports
    wi_step constraints
}
set adc_limit 0
wi_try "the 15 ns limit to the ADC macros' control pins" { adc_ctl_limit }

# ---- 5. derates and pessimism removal -----------------------------------------------------
wi_try "derates" {
    of_timing_margins signoff
    wi_step derates
}
say ""
say "# what follows is of step 5 (derates): wires from the LEF capacitance table at effort low, as the database was built"

# ---- step 5 in detail ------------------------------------------------------------------
proc histogram {side lo step limit} {
    global OUT
    set which [expr {$side eq "early" ? ".is_hold" : ".is_setup"}]
    set word  [expr {$side eq "early" ? "hold" : "setup"}]
    set fh [open $OUT/histogram_$word.txt w]
    puts $fh "# $word slack, endpoints per bin of $step ns (one path per endpoint, endpoints under $limit ns, at most 20000 per view; empty bins left out)"
    set views [lsort [get_db [get_db analysis_views -if $which] .name]]
    array set cnt {}
    foreach v $views {
        set paths [report_timing -collection -$side -view $v -max_paths 20000 -nworst 1 -max_slack $limit]
        foreach_in_collection p $paths {
            set s [get_property $p slack]
            set b [expr {int(floor(($s - $lo) / $step))}]
            if {$b < 0} { set b -1 }
            if {![info exists cnt($v,$b)]} { set cnt($v,$b) 0 }
            incr cnt($v,$b)
        }
    }
    puts $fh [format "%-18s %s" "bin (ns)" [join $views "  "]]
    set nb [expr {int(ceil(($limit - $lo) / $step))}]
    for {set b -1} {$b < $nb} {incr b} {
        set row {}; set any 0
        foreach v $views { set c [expr {[info exists cnt($v,$b)] ? $cnt($v,$b) : 0}]; lappend row [format "%[string length $v]d" $c]; incr any $c }
        if {$b < 0} { set name [format "< %.2f" $lo] } else { set name [format "%.2f .. %.2f" [expr {$lo + $b*$step}] [expr {$lo + ($b+1)*$step}]] }
        if {$any} { puts $fh [format "%-18s %s" $name [join $row "  "]] }
    }
    close $fh
}
wi_try "histograms" { histogram early -1.0 0.05 0.5; histogram late -5.0 0.5 5.0 }

# the 200 worst hold endpoints, by kind
wi_try "worst 200 hold endpoints" {
    foreach pat {DFFRAM* RAM*} { foreach i [get_db [get_db insts -if ".base_cell.name == $pat"] .name] { set kind_of($i) memory } }
    foreach i [get_db [concat [get_db insts -if {.base_cell.name == sar_afe*}] [get_db insts -if {.base_cell.name == sar_macro*}]] .name] { set kind_of($i) adc_macro }
    array set worst_of {}
    foreach v [get_db [get_db analysis_views -if {.is_hold}] .name] {
        set paths [report_timing -collection -early -view $v -max_paths 2000 -nworst 1 -max_slack 1.0]
        foreach_in_collection p $paths {
            set e [get_property $p capturing_point_name]; set s [get_property $p slack]
            if {![info exists worst_of($e)] || $s < [lindex $worst_of($e) 0]} { set worst_of($e) [list $s $v [get_property $p launching_point_name]] }
        }
    }
    set rows {}
    foreach e [array names worst_of] { lappend rows [list [lindex $worst_of($e) 0] $e {*}[lrange $worst_of($e) 1 end]] }
    set rows [lrange [lsort -real -index 0 $rows] 0 199]
    set fh [open $OUT/worst200_hold.txt w]
    puts $fh "# the [llength $rows] worst hold endpoints (each in its worst view): slack, kind of endpoint and class of startpoint, view, endpoint <- startpoint"
    array set k_n {}; array set k_neg {}; array set k_worst {}
    foreach r $rows {
        lassign $r s e v from
        set i [string range $e 0 [expr {[string last / $e] - 1}]]; set pin [string range $e [expr {[string last / $e] + 1}] end]
        if {[string first / $e] < 0} { set k "output pin" } elseif {[info exists kind_of($i)]} {
            set k $kind_of($i); if {$k eq "memory"} { set k "memory [regsub {\[.*} $pin {}]" }
        } else { set k "flop [regsub {\[.*} $pin {}]" }
        set k "$k from [of_startpoint_class $from]"
        puts $fh [format "%8.3f  %-28s %-28s %s <- %s" $s $k $v $e $from]
        if {![info exists k_n($k)]} { set k_n($k) 0; set k_neg($k) 0; set k_worst($k) $s }
        incr k_n($k); if {$s < 0} { incr k_neg($k) }; if {$s < $k_worst($k)} { set k_worst($k) $s }
    }
    close $fh
    say ""
    say "# the [llength $rows] worst hold endpoints, by kind of endpoint and class of startpoint (worst200_hold.txt has them)"
    say [format "%-30s %9s %8s %9s" "to ... from" endpoints failing worst]
    foreach k [lsort [array names k_n]] { say [format "%-30s %9d %8d %9.3f" $k $k_n($k) $k_neg($k) $k_worst($k)] }
}

# hold at the memories' pins, view by view
wi_try "memory pins" {
    say ""
    say "# hold at the memory blocks' pins, per view (reports/timing_memories_whatif.rep: every pin, the startpoint classes, the CLK pins' transitions)"
    say [format "%-30s %9s %9s %9s %9s" view Di0 A0 EN0 WE0]
    foreach v [lsort [get_db [get_db analysis_views -if {.is_hold}] .name]] {
        set row {}
        foreach kind {Di0 A0 EN0 WE0} {
            set pins [of_memory_pins $kind]
            set cell [format %9s none]
            if {[llength $pins]} {
                set p [report_timing -collection -early -view $v -to $pins -max_paths 1]
                if {[sizeof_collection $p]} { set cell [format %9.3f [get_property $p slack]] }
            }
            lappend row $cell
        }
        say [format "%-30s %s" $v [join $row " "]]
    }
}

# the ADC macros' control pins: when they arrive, and how far apart (adc_ctl_report, above)
wi_try "ADC control pins" { adc_ctl_report }

# the constraint checks and the paths per kind of check
wi_try "reports" {
    set bad [of_signoff_reports $OUT/reports whatif]
    say ""
    say "# reports in $OUT/reports[expr {[llength $bad] ? "; NOT written: $bad" : ""}]"
}
set n_ta 0; catch { set n_ta [get_message -id "TA-[expr {1000 + 18}]" -count] }
say "# the timer's warning that a generated clock was timed without its source latency: issued $n_ta times in this session"

# ---- 6. how much the wires' resistance matters ----------------------------------------
if {$RC_SENS} {
    say ""
    say "# wire resistance scaled (extraction otherwise unchanged); the 'derates' rows above are the same at 1.0"
    foreach f {0.8 1.2} {
        wi_try "wire resistance x $f" {
            update_rc_corner -name default_rc_corner -post_route_res [list $f $f $f]
            of_extract
            set_interactive_constraint_modes [wi_active_modes]
            wi_step rc_res_$f
        }
    }
    wi_try "wire resistance back to 1.0" { update_rc_corner -name default_rc_corner -post_route_res {1 1 1}; of_extract }
}

# ---- 7. extraction with a technology file, if one was named ----------------------------
if {[of_qrc_tech] ne ""} {
    say ""
    say "# extraction with the technology file [of_qrc_tech] (OF_QRC_TECH). Nothing is computed after this step."
    if {![wi_try "extraction" {
        update_rc_corner -name default_rc_corner -qrc_tech [of_qrc_tech]
        set eff [of_extract]
        say "# extracted at effort $eff"
        foreach f [glob -nocomplain extLogDir/*/*.layermap.log] {
            say "# layer map the tool made ($f; li1 must be on the file's local interconnect, met1-met5 on its metals 1-5):"
            set fh [open $f r]; foreach l [split [read $fh] "\n"] { if {[string trim $l] ne ""} { say "#   $l" } }; close $fh
        }
        wi_step extraction
    }]} {
        # put the RC corner back, if the tool lets it be put back
        set ::env(OF_QRC_TECH) none
        if {[catch { update_rc_corner -name default_rc_corner -qrc_tech {}; of_extract } e]} {
            say "# the RC corner could not be put back on the LEF table ($e): this session has no parasitics any more"
        } else {
            say "# the RC corner is back on the LEF table (extraction at effort low works again)"
        }
    }
}

say ""
say "# done [clock format [clock seconds] -format {%H:%M}]"
close $SUM
set fh [open $OUT/HOLD_WHATIF_DONE w]; puts $fh "[clock format [clock seconds]] $DB"; close $fh
puts "HOLD_WHATIF_DONE $OUT"
exit 0
