#-----------------------------------------------------------------------------
# sar_adc_genus.tcl -- synthesise sar_adc on its own (Genus 22.1)
#
# sky130_fd_sc_hd at tt_025C_1v80 plus the tt 25 C corner of each ADC macro the
# instances use (sar_adc.v: sar_macro for even instances, sar_macro_hv for odd
# ones; ASIC_ours/macros/sar_macro*), constrained by sar_adc_top.sdc (which
# sources ../sar_adc.sdc). It checks that every macro resolves to its .lib cell
# and is the kind its instance number calls for, that no latch is inferred, that
# there is no loop breaker (the comparator's latch is inside the macro, not of
# standard cells beside it), check_timing_intent, and the timing at the chip's
# PCLK (30 ns).
#
# On the Cadence box, from an empty run directory:
#   genus -no_gui -batch -files <repo>/agriculture_soc_main/ADC/syn/sar_adc_genus.tcl
# NUM_ADC_INSTANCES=<n> in the environment elaborates n converters (default 1).
# Reports go to ./reports (summary.rpt first), the netlist and SDC to ./outputs.
#-----------------------------------------------------------------------------
set REPO [file normalize [file join [file dirname [info script]] .. .. ..]]
if {![info exists ::env(ACCELERATOR_DIR)]} { set ::env(ACCELERATOR_DIR) $REPO/agriculture_soc_main }
set PDK /opt/pdk/sky130A
file mkdir reports outputs

set NADC [expr {[info exists ::env(NUM_ADC_INSTANCES)] ? $::env(NUM_ADC_INSTANCES) : 1}]
# the macro of each instance as sar_adc.v chooses it (no mirrored cell here); also
# the macro list sar_adc.sdc takes, as from the chip flow's config.tcl
set adc_macros {}
for {set i 0} {$i < $NADC} {incr i} { lappend adc_macros [expr {$i % 2 ? "sar_macro_hv" : "sar_macro"}] }
set _libs [list sky130_fd_sc_hd__tt_025C_1v80.lib]
foreach m [lsort -unique $adc_macros] { lappend _libs ${m}__tt_025C_1v80.lib }
set_db init_lib_search_path [list $PDK/libs.ref/sky130_fd_sc_hd/lib $REPO/ASIC_ours/macros/sar_macro $REPO/ASIC_ours/macros/sar_macro_hv]
read_libs $_libs
set_db use_scan_seqs_for_non_dft false      ;# as ASIC_ours' 1_synthesis.tcl without DFT

read_hdl [list \
    $REPO/agriculture_soc_main/ADC/sar_adc.v \
    $REPO/analog/cadence/sar_adc/sarlogic/functional/verilog.v]
elaborate sar_adc -parameters [list [list NUM_ADC_INSTANCES $NADC]]
check_design -unresolved > reports/check_design_unresolved.rpt
read_sdc $REPO/agriculture_soc_main/ADC/syn/sar_adc_top.sdc

syn_generic
syn_map
syn_opt

# ---- reports -----------------------------------------------------------------
check_design -all                       > reports/check_design.rpt
check_timing_intent -verbose            > reports/check_timing_intent.rpt
report_clocks                           > reports/clocks.rpt
report_clocks -generated               >> reports/clocks.rpt
report_qor                              > reports/qor.rpt
report_timing -max_paths 10             > reports/timing.rpt
report_timing -through [get_pins u_afe/latch_out] > reports/timing_comparator.rpt
report_timing -from [get_clocks clk] -to [get_clocks sar_clk] -max_paths 3 > reports/timing_pclk_to_sar.rpt
report_timing -from [get_clocks sar_clk] -to [get_clocks clk] -max_paths 3 > reports/timing_sar_to_pclk.rpt
report_timing -from [get_clocks sar_clk] -to [get_clocks sar_clk] -max_paths 3 > reports/timing_sar_internal.rpt
report_area                             > reports/area.rpt
report_gates                            > reports/gates.rpt
write_hdl                               > outputs/sar_adc_gate.v
write_sdc                               > outputs/sar_adc_syn.sdc

# ---- summary -------------------------------------------------------------------
set fh [open reports/summary.rpt w]
set macros [get_db insts -if {.is_macro == true}]
puts $fh "macros: [llength $macros] for $NADC instances"
foreach afe $macros {
    set n [get_db $afe .name]
    if {[regexp {g_adc\[([0-9]+)\]\.u_afe$} $n -> i]} {
    } elseif {$n eq "u_afe"} { set i 0 } else { set i -1 }
    set cell [get_db $afe .lib_cell.base_name]
    set want [expr {$i >= 0 && $i < $NADC ? [lindex $adc_macros $i] : "?"}]
    puts $fh "  $n: instance $i, lib_cell $cell ([expr {$cell eq $want ? "as expected" : "EXPECTED $want"}]), preserve [get_db $afe .preserve]"
}
puts $fh "standard-cell comparator latches (u_latch): [llength [get_db hinsts -if {.name == *u_latch*}]]"
set seq [get_db insts -if {.is_sequential == true}]
set lat [get_db insts -if {.is_latch == true}]
puts $fh "sequential cells [llength $seq], of which latches [llength $lat]: [get_db $lat .name]"
set cells {}
foreach i $seq { lappend cells [get_db $i .lib_cell.base_name] }
foreach c [lsort -unique $cells] { puts $fh "  [format %4d [llength [lsearch -all $cells $c]]] x $c" }
puts $fh "loop breakers: [llength [get_db insts -if {.name == *cdn_loop_breaker*}]]"
foreach c [get_db clocks] { puts $fh "clock [get_db $c .base_name]: period [get_db $c .period] ps, waveform [get_db $c .waveform]" }
close $fh
exit
