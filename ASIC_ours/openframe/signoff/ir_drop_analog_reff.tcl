# =====================================================================
# ir_drop_analog_reff.tcl -- ../Cadence/scripts/ir_drop_analog.tcl (the ADC supplies'
# static IR drop), then the effective resistance from each supply's pad pin to EACH
# ADC macro's pin on it, one row per macro (run_ir_drop_analog.sh reads the rows).
#
#   innovus -stylus -no_gui -batch -execute "set DB <db>; set OUT <dir>; ..." \
#       -files ir_drop_analog_reff.tcl < /dev/null
#
# The rail analysis' own effective-resistance summary gives the best and worst over all
# the macros together; the reference has a limit per macro (10 ohm from the pad's pin
# to every macro, decided 8 Dec), so each is asked for here: Voltus' report_resistance
# per net with the macros' pins on it as the instance list. Its report is
# <net>.effr under the run directory it makes in the current directory.
# Prints IR_REFF lines: IR_REFF: <net> <pin> <instance> <ohm>, and IR_REFF_DONE.
# =====================================================================
# (always this design's script, as run_ir_drop_analog.sh used before: the open variant's
# wrapper calls run_ir_drop_analog.sh with its own database and this script)
set _ir [file join [file dirname [file normalize [info script]]] .. Cadence scripts ir_drop_analog.tcl]
# ir_drop_analog.tcl ends with "exit": keep the session for the per-macro reports
rename exit __of_ir_exit
proc exit {args} { set ::OF_IR_EXIT [expr {[llength $args] ? [lindex $args 0] : 0}]; return -code return }
set ::OF_IR_EXIT 0
source $_ir
rename exit {}
rename __of_ir_exit exit
if {$::OF_IR_EXIT ne "0"} { exit $::OF_IR_EXIT }

# one report per net: the reference's per reference net (two with config.tcl's
# adc_vref2: VREFS and VREF_INSTS from ir_drop_analog.tcl), with the macros on it
set _jobs {}
if {[info exists VREFS]} {
    foreach _v $VREFS { lappend _jobs [list vref $_v $VREF_INSTS($_v)] }
} else {
    lappend _jobs [list vref $NET(vref) [get_db $AFES .name]]
}
lappend _jobs [list vdda $NET(vdda) [get_db $AFES .name]] [list vss $NET(vss) [get_db $AFES .name]]
foreach _job $_jobs {
    lassign $_job _p _net _names
    set NET($_p) $_net
    set _list {}
    foreach _a $AFES {
        if {[lsearch -exact $_names [get_db $_a .name]] < 0} continue
        set _pg [get_db $_a .pg_pins -if ".base_name == $_p"]
        if {$_pg eq "" && $_p eq "vss"} { set _pg [get_db $_a .pg_pins -if {.base_name == vssa}] }
        lappend _list [list [get_db $_a .name] [get_db $_pg .base_name]]
    }
    # a file, one "<instance> <pin>" a line: as a Tcl list, the names with "[i]" in them
    # (g_adc[1].u_afe) get braces that the tool reads as part of the name. The rail
    # engine also skips such a name as written (7 Dec, build 1: only u_afe reported), so
    # each is given a second time with its brackets escaped, as in a DEF; the rows are
    # matched back to the instances below, once each.
    set _lf [file normalize reff_list_[string map {[ _ ] _} $_net].txt]
    set _fh [open $_lf w]
    foreach _e $_list {
        set _i [lindex $_e 0]
        puts $_fh "$_i [lindex $_e 1]"
        if {[string first {[} $_i] >= 0} { puts $_fh "[string map {[ \\[ ] \\]} $_i] [lindex $_e 1]" }
    }
    close $_fh
    if {[catch { report_resistance -net_name $NET($_p) -instance_list_file $_lf } _e]} {
        puts "IR_REFF_ERROR: $_p ($NET($_p)): $_e"; continue
    }
    # the newest report of this net
    # (glob would read the net's "[15]" as a character class)
    set _g [string map {[ \\[ ] \\]} $NET($_p)]
    set _rs [lsort -command {apply {{a b} { expr {[file mtime $a] - [file mtime $b]} }}} \
                 [glob -nocomplain [file join * Reports $_g "$_g.effr"]]]
    if {$_rs eq ""} { puts "IR_REFF_ERROR: $_p ($NET($_p)): no .effr report"; continue }
    set _fh [open [lindex $_rs end] r]; set _txt [read $_fh]; close $_fh
    set _n 0
    array unset _seen
    foreach _l [split $_txt \n] {
        if {[regexp {^\s*\S+\s+([0-9.eE+-]+|D/C)\s+(\S+)\s+(\S+)\s*$} $_l -> _r _i _pin]} {
            set _i [string map {\\[ [ \\] ]} $_i]
            if {[info exists _seen($_i)]} continue
            set _seen($_i) 1
            puts "IR_REFF: $NET($_p) $_p $_i $_r"; incr _n
        }
    }
    if {$_n != [llength $_list]} { puts "IR_REFF_ERROR: $_p ($NET($_p)): $_n of [llength $_list] macros in the report" }
}
puts "IR_REFF_DONE"
exit 0
