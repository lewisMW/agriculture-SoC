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

foreach _p {vref vdda vss} {
    set _list {}
    foreach _a $AFES {
        set _pg [get_db $_a .pg_pins -if ".base_name == $_p"]
        if {$_pg eq "" && $_p eq "vss"} { set _pg [get_db $_a .pg_pins -if {.base_name == vssa}] }
        lappend _list [list [get_db $_a .name] [get_db $_pg .base_name]]
    }
    if {[catch { report_resistance -net_name $NET($_p) -instance_list $_list } _e]} {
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
    foreach _l [split $_txt \n] {
        if {[regexp {^\s*\S+\s+([0-9.eE+-]+|D/C)\s+(\S+)\s+(\S+)\s*$} $_l -> _r _i _pin]} {
            puts "IR_REFF: $NET($_p) $_p $_i $_r"; incr _n
        }
    }
    if {$_n != [llength $_list]} { puts "IR_REFF_ERROR: $_p ($NET($_p)): $_n of [llength $_list] macros in the report" }
}
puts "IR_REFF_DONE"
exit 0
