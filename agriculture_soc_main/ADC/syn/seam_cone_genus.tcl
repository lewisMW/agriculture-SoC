#-----------------------------------------------------------------------------
# seam_cone_genus.tcl -- a block-level netlist of the converter control for the
# structural check of the macros' control pins (seam_cone.py, next to this file).
#
# Synthesises one sar_adc (or sar_adc_2nd) on its own, generic + mapped, no
# constraints (the check is structural: no timing is read), flattens it and
# writes ONE flat module. A few minutes; no licensed block is read.
#
# From an empty run directory:
#   SEAM_TOP=sar_adc SEAM_NADC=4 SEAM_SRC="<sar_adc.v> <sarlogic verilog.v>" \
#     genus -no_gui -batch -files <repo>/agriculture_soc_main/ADC/syn/seam_cone_genus.tcl
#   python3 <repo>/agriculture_soc_main/ADC/syn/seam_cone.py --trim-only --pins 44 seam_netlist.v
# (the build's setting: PIN_REG_TRIM = 1, PIN_REG_SAMPLE = 0; 44 control pins on
# the first peripheral's four macros, 30 on the second's two; --ref <the same
# synthesis of the logic before the pin registers> also compares the sample
# pins' logic with that netlist's. Without --trim-only the sample pins are
# held to the registered rule too.)
# SEAM_SRC defaults to this tree's files for SEAM_TOP (sar_adc: ADC/sar_adc.v;
# sar_adc_2nd: ADC/sar_adc_2nd.v) plus the SAR state machine.
#-----------------------------------------------------------------------------
set REPO [file normalize [file join [file dirname [info script]] .. .. ..]]
set PDK  [expr {[info exists ::env(PDK_ROOT)] ? "$::env(PDK_ROOT)/sky130A" : "/opt/pdk/sky130A"}]
set TOP  [expr {[info exists ::env(SEAM_TOP)]  ? $::env(SEAM_TOP)  : "sar_adc"}]
set NADC [expr {[info exists ::env(SEAM_NADC)] ? $::env(SEAM_NADC) : ($TOP eq "sar_adc" ? 4 : 2)}]
if {[info exists ::env(SEAM_SRC)]} {
    set SRC [split [string trim $::env(SEAM_SRC)]]
} else {
    set SRC [list $REPO/agriculture_soc_main/ADC/$TOP.v \
                  $REPO/analog/cadence/sar_adc/sarlogic/functional/verilog.v]
}

# the standard cells and every ADC macro's tt view (so that each macro resolves
# and its pins have a direction)
set _libs [list $PDK/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib]
foreach f [lsort [glob -nocomplain $REPO/ASIC_ours/macros/sar_macro*/sar_macro*__tt_025C_1v80.lib]] {
    if {![string match "*_r__tt_*" $f]} { lappend _libs $f }
}
read_libs $_libs
set_db use_scan_seqs_for_non_dft false

read_hdl $SRC
elaborate $TOP -parameters [list [list NUM_ADC_INSTANCES $NADC]]
check_design -unresolved
syn_generic
syn_map
# one flat module: the check walks nets, not hierarchy
while {[llength [get_db hinsts]] > 0} { ungroup [lindex [get_db hinsts] 0] }
write_hdl > seam_netlist.v
puts "seam_cone_genus: wrote seam_netlist.v for $TOP ($NADC converters)"
exit
