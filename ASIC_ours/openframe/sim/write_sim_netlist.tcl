# =====================================================================
# write_sim_netlist.tcl -- netlist and SDF of the routed wrapper for
# gate-level simulation.
#
#   innovus -stylus -no_gui -batch \
#     -execute "set DB <routed db dir>; set OUT <output dir>" \
#     -files write_sim_netlist.tcl < /dev/null
#
# Writes into OUT:
#   <TOP>.sim.v     flat netlist with power pins on every cell and macro, no
#                   fill/tap/decap cells, no module hierarchy (so that no module
#                   name can clash with a testbench model). Power pins on every
#                   cell, because without -include_pg Innovus still writes them
#                   for the cells that came from synthesis and not for the ones
#                   it added itself; simulate with the USE_POWER_PINS models.
#   <TOP>.sim.sdf   delays of the same netlist as min:typ:max triplets = fast
#                   corner : typical : slow corner (for a timing-annotated run)
#   SIM_NETLIST_OK  written last
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "SIM_NETLIST_ERROR: set $v with -execute"; exit 1 } }
file mkdir $OUT
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "write_sim_netlist.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
set TOP [get_db current_design .name]
write_netlist $OUT/$TOP.sim.v -flat -include_pg -exclude_leaf_cells
# One triplet per corner: min = the fast corner (the hold view), typ = the typical
# view, max = the slow corner (the setup view). The typical view is the one that
# is active for both setup and hold. A simulator picks one of the three
# ($sdf_annotate's MINIMUM / TYPICAL / MAXIMUM; run_gl_sim.sh's SDF_CORNER).
set setup_views [lsearch -all -inline -not -glob [get_db [get_db analysis_views -if {.is_setup}] .name] scan_*]
set hold_views  [lsearch -all -inline -not -glob [get_db [get_db analysis_views -if {.is_hold}] .name] scan_*]
puts "SIM_NETLIST views: setup=$setup_views hold=$hold_views"
set typ {}; set slow {}; set fast {}
# the flow's own names first (openframe_project_wrapper.mmmc has five hold views,
# two of them at the slow corner, so the order of the lists must not decide);
# the rules after that are for a database of the earlier flow
if {[lsearch -exact $setup_views typical_analysis_view] >= 0 && [lsearch -exact $hold_views typical_analysis_view] >= 0} { set typ typical_analysis_view }
if {[lsearch -exact $setup_views default_analysis_view_setup] >= 0} { set slow default_analysis_view_setup }
if {[lsearch -exact $hold_views cold_analysis_view_hold] >= 0}      { set fast cold_analysis_view_hold }
if {$typ eq ""} { foreach v $setup_views { if {[lsearch -exact $hold_views $v] >= 0} { set typ $v } } }
foreach v $setup_views { if {$v ne $typ && $slow eq ""} { set slow $v } }
foreach v $hold_views  { if {$v ne $typ && $fast eq ""} { set fast $v } }
if {$slow eq ""} { set slow [lindex $setup_views 0] }
if {$fast eq ""} { set fast [lindex $hold_views 0] }
if {$typ  eq ""} { set typ $slow }
puts "SIM_NETLIST sdf triplets: min=$fast typ=$typ max=$slow"
# -no_derate: the flow's views carry sign-off derates (5 % early and late); with
# them the file's min would be 5 % faster than the fast library and its max 5 %
# slower than the slow one, on every cell and wire alike, which is a margin for
# the timer and not a delay for a simulator
if {[catch {write_sdf -min_view $fast -typical_view $typ -max_view $slow -recompute_delaycal -no_derate $OUT/$TOP.sim.sdf} e]} {
    puts "SIM_NETLIST_WARNING: write_sdf failed: $e"
}
set fh [open $OUT/SIM_NETLIST_OK w]; puts $fh "[clock format [clock seconds]] $DB"; close $fh
puts "SIM_NETLIST_DONE $OUT"
exit 0
