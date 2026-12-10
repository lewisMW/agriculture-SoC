source ../scripts/dont_use.tcl
# the memory blocks' orientation and the mirrored cell's symmetry (config.tcl) in this session
of_mem_orient_check route_setup.tcl

### Sign-off margins (../../signoff/timing_margins.tcl): derates, pessimism
### removal, and the extraction effort for the optimisation after routing.
source ../../signoff/timing_margins.tcl
of_timing_margins route

### Every clock propagated, the generated ones included. Clock-tree synthesis
### leaves sar_clk and clk1hz ideal (the 19 Nov sign-off database still had them
### so: the tool reports "converted from ideal to propagated mode", TCLCMD-1126,
### when it is told), and an ideal clock is timed as if it had no tree. The
### route stage optimises, and the sign-off stage signs off, with all of them
### propagated.
set_interactive_constraint_modes [get_db constraint_modes .name]
set_propagated_clock [all_clocks]

### what clock-tree synthesis did at the memory blocks' clock pins (cts_setup.tcl)
if {[catch {report_pin_insertion_delays -out_file $REPORT_DIR/pin_insertion_delays_04.rpt} _e]} {
    puts "route_setup.tcl: report_pin_insertion_delays: $_e"
}

### Hold margin. Hold was optimised to exactly zero, and the routing that follows
### the last optimisation pass moved the worst path a few ps either way: four runs
### ended at -7, -5, -3 and +4 ps. 50 ps of target slack kept the result positive,
### and the builds of 5-7 Dec signed off at +0.044 to +0.051 ns in the cold view
### (ff -40 C), +0.058 in scan capture at the cold corner and +0.065 at ff 100 C,
### all within 0.02 ns of the target. The margin for variation is the 0.1 ns
### of hold uncertainty in constraints.sdc and the derates above, which every hold
### number already includes; on top of that the optimiser now aims at 0.10 ns
### (8 Dec, as cts_setup.tcl for the hold repair after clock-tree synthesis): the
### extraction here is the technology LEF's capacitance table at low effort, not
### the PDK's Quantus deck (../../signoff/timing_margins.tcl), and a race at the
### fast-cold corner is the failure a board cannot work around. The cost is hold
### buffers on the short paths that sit between 0.05 and 0.10 ns.
### 10 Dec: 0.30 ns. With 0.10 the last hold pass reached +0.100 by its own estimate
### and the ECO routing of its 185 cells brought that to +0.056; the sign-off margin
### also fell 2-4 times faster with derate than an older design's (its 10 % derate /
### 0.1 ns row at -0.051, its 8 % / 0.25 ns row at -0.037). With 0.30 every row of
### that variation ladder passed (cold +0.178 / +0.151 / +0.131 / +0.132).
set_db opt_hold_target_slack 0.30
### Setup margin, for the same reason: three builds ended at +18, +3 and -11 ps
### on the half-cycle path into a memory block's address pins (the blocks take the
### address on the falling edge too). 10 Dec: 0.30 ns, in all three stages, which is
### also the floor the hold repair keeps (it inserts no cell that would take set-up
### below the set-up target).
set_db opt_setup_target_slack 0.30

### Design-rule margin: the optimiser repairs max_transition with a 25 % margin
### (it aims at 1.125 ns where the libraries' limit is 1.5 ns; the sign-off check
### in route_drc.tcl still uses the libraries' 1.5 ns). Why: the optimiser repairs
### design rules in the primary view only (the slow corner), and the memory
### blocks' data outputs, which the blocks drive themselves over long nets, rise
### slower in the typical view than in the slow one (the blocks' typical library
### against their slow one). Builds that passed at the slow corner ended with pins
### over the limit in the typical views (four in the open variant, six in the
### 6 Dec build of this design), which the sign-off stage cannot repair, its rows
### being full of fillers. The setting is kept in the database, so the later
### stages use it too.
set_db opt_drv_margin 0.25

### check_drc: the frame's pins reach 2 um beyond the die edge by design (template
### DEF), which check_drc reports as ~880 "Out Of Die" shorts
set_db check_drc_disable_rules out_of_die

### Clock Net Spacing: the system clock's root net (the frame's gpio_in[38] here)
set _clk_root [get_db [get_db ports {gpio_in[38]}] .net.name]
set_route_attributes -nets $_clk_root -preferred_extra_space_tracks 2

### Multi Cut Via Effort 
set_db route_design_detail_use_multi_cut_via_effort medium

### Timing Driven Route
set_db route_design_with_timing_driven 1 

### SI Driven Route 
set_db route_design_with_si_driven 1 

### Antenna: let NanoRoute add a diode where changing layers is not enough. A
### build without this had 11 process-antenna violations (check_process_antenna),
### seven of them on the wrapper's own input pins: a long met2 run from the pin to
### the first gate, with nothing but that gate on it inside the wrapper.
set_db route_design_detail_fix_antenna true
set_db route_design_antenna_diode_insertion true
set_db route_design_antenna_cell_name {sky130_fd_sc_hd__diode_2}
### ... on clock nets too. NanoRoute leaves them alone by default, and the clock
### tree's nets are kept to met2 and met3, so it cannot move one up a layer
### either: one build ended with a single violation, on a clock buffer's input.
set_db route_design_diode_insertion_for_clock_nets true

### RC extraction WITHOUT the layer-independent estimate (extract_rc_layer_independent 0, from this stage on; the
### placement and the clock tree keep the tool's default, 1, with which they were tuned). On 10 Dec the first
### extraction after route_design (4_pnr_route.tcl's 04_route report) killed the tool on build 15's routed design
### every time (SEGV in the RC grid's layer bucketing, computeLIELayerBucketing; pre-route and post-route low engine
### alike: this flow has no cap table and no extraction technology file, so both build that grid); build 14's same
### line had passed. Every later session that reads a routed database sets it again after its read_db (route_drc.tcl,
### the sign-off scripts, ../../sim/write_sim_netlist.tcl), whether or not the database carries it.
set_db extract_rc_layer_independent 0
puts "route_setup.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
