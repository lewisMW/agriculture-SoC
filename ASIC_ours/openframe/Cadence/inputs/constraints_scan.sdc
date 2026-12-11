# Scan-mode timing for nanosoc in the OpenFrame wrapper, common to the two scan
# constraint modes of openframe_project_wrapper.mmmc: scan_shift_mode (with
# constraints_scan_shift.sdc: SE high) and scan_capture_mode (with
# constraints_scan_capture.sdc: SE low, the tester's capture timing). Everything
# below holds in both; SE itself is set in those two files.
#
# Scan mode as the tester sets it up (dft_setup.tcl): TEST held high through reset
# latches cfg_scan in nanosoc_chip_cfg, NRST is then held high, and SE is high while
# shifting. With cfg_scan = 1 the DFT clock muxes put the divided clocks (sar_clk,
# clk1hz) onto the test clock, so the only clocks are the two tester clocks: CLK
# (gpio 38) and SWDCK (gpio 20), whose flops form their own chain. With SE = 1
# (shift) every scan flop takes its scan input, with SE = 0 (capture) its functional
# D; in both, hold is what a clock tree with skew can break.
set_units -time ns;
set_units -capacitance pF;
set SCAN_PERIOD 100.0;  # 10 MHz shift
if {[info exists ::env(OF_SCAN_PERIOD)]} { set SCAN_PERIOD $::env(OF_SCAN_PERIOD) }
set SCAN_UNCERTAINTY 0.05

create_clock -name scan_clk    -period $SCAN_PERIOD -waveform "0 [expr $SCAN_PERIOD/2]" [get_ports {gpio_in[38]}]
create_clock -name scan_swdclk -period $SCAN_PERIOD -waveform "0 [expr $SCAN_PERIOD/2]" [get_ports {gpio_in[20]}]
set_clock_uncertainty $SCAN_UNCERTAINTY [get_clocks {scan_clk scan_swdclk}]

# scan mode: cfg_scan set, SE high, resets released, flash programming off
set cfg_scan_c [get_cells -quiet -hierarchical *cfg_scan_reg]
if {[sizeof_collection $cfg_scan_c] != 1} {
    error "constraints_scan.sdc: expected one cfg_scan_reg flop, found [sizeof_collection $cfg_scan_c]"
}
set cfg_scan_q [get_pins -quiet [get_object_name $cfg_scan_c]/Q]
if {[sizeof_collection $cfg_scan_q] != 1} {
    error "constraints_scan.sdc: no Q pin on [get_object_name $cfg_scan_c]"
}
set_case_analysis 1 $cfg_scan_q
set_case_analysis 1 [get_ports {gpio_in[18]}]          ;# TEST
set_case_analysis 1 [get_ports {resetb_l porb_l}]
# FLASH_PROG: held off, below (its port follows the build)

# The ADC macros (config.tcl's adc_macros): one per instance, found and counted. The
# macros on the core hold the comparator's latch inside (their latch_out is timed
# from their clk pin, a register-like arc), so there is no latch loop of standard
# cells to cut any more, as there was beside the old macro sar_afe (u_latch, whose
# u_nand_qn B -> Y arc was disabled here). That is still done if the netlist has
# such a latch.
if {[info exists adc_macros]} { set scan_adc_cells [lsort -unique $adc_macros] } else { set scan_adc_cells {sar_macro sar_macro_hv sar_macro_z sar_macro_g sar_macro_zg sar_macro_zg2 sar_macro_zg4 sar_macro_r sar_macro_hv_r sar_macro_zg_r sar_macro_zg2_r sar_macro_zg4_r sar_afe} }
set scan_adc_n 0
set scan_adc_n2 0
foreach scan_adc_c $scan_adc_cells {
    foreach_in_collection scan_adc_m [get_cells -quiet -hierarchical -filter "ref_name == $scan_adc_c"] {
        set scan_adc_p [string map {[ \\[ ] \\]} [string range [get_object_name $scan_adc_m] 0 end-5]]
        set scan_adc_nqn [get_cells -quiet ${scan_adc_p}u_latch/u_nand_qn]
        if {$scan_adc_c eq "sar_afe"} {
            if {[sizeof_collection $scan_adc_nqn] != 1} { error "constraints_scan.sdc: no u_latch/u_nand_qn beside [get_object_name $scan_adc_m]" }
            set_disable_timing -from B -to Y $scan_adc_nqn
        } elseif {[sizeof_collection $scan_adc_nqn] != 0} {
            error "constraints_scan.sdc: a comparator latch of standard cells beside [get_object_name $scan_adc_m] ($scan_adc_c has its own)"
        }
        incr scan_adc_n
        if {[string match *sensor2_wrapper* [get_object_name $scan_adc_m]]} { incr scan_adc_n2 }
    }
}
if {[info exists adc_macros] && $scan_adc_n != [llength $adc_macros]} {
    error "constraints_scan.sdc: $scan_adc_n ADC macros found, config.tcl has [llength $adc_macros]"
}
if {$scan_adc_n == 0} { error "constraints_scan.sdc: no ADC macro found ($scan_adc_cells)" }

# FLASH_PROG: GPIO 14, or GPIO 35 on a chip with the second sensing peripheral
# (config.tcl's adc_2nd; constraints.sdc says why), cross-checked against the netlist
# (the second peripheral's macros, under its sensor2_wrapper, counted above). The other
# pad is not held: without the second peripheral gpio_in[35] is P0[11]; with it
# gpio_in[14] has no load. One command: if a check fails, nothing is held.
if {![info exists ::adc_2nd]} {
    error "constraints_scan.sdc: config.tcl's adc_2nd is not set (source ../scripts/config.tcl first): the strap FLASH_PROG's port depends on it; nothing held"
} elseif {($scan_adc_n2 > 0) != ($::adc_2nd != 0)} {
    error "constraints_scan.sdc: config.tcl's adc_2nd is $::adc_2nd, but the netlist has $scan_adc_n2 ADC macro(s) of the second sensing peripheral: the strap FLASH_PROG's port cannot be told; nothing held"
} else {
    if {$::adc_2nd} { set FLASH_PROG_PAD 35 } else { set FLASH_PROG_PAD 14 }
    set_case_analysis 0 [get_ports "gpio_in\[$FLASH_PROG_PAD\]"]   ;# FLASH_PROG
    puts "constraints_scan.sdc: the strap FLASH_PROG gpio_in\[$FLASH_PROG_PAD\] held at 0 (config.tcl's adc_2nd $::adc_2nd; $scan_adc_n2 macro(s) of the second sensing peripheral in the netlist)"
}

# scan data: P0[0..3] in (gpio 24-27), P1 out (gpio 0, 7, 8, 9); the frame's pads
# are outside the wrapper, so the ports are the boundary, as in constraints.sdc
# the frame's GPIO pad slew on gpio_in, as in constraints.sdc
set_input_transition -max 0.3  [get_ports {gpio_in[*]}]
set_input_transition -min 0.06 [get_ports {gpio_in[*]}]
set_input_delay  -clock [get_clocks scan_clk] 0.1 [get_ports {gpio_in[24] gpio_in[25] gpio_in[26] gpio_in[27]}]
set_output_delay -clock [get_clocks scan_clk] 0.1 [get_ports {gpio_out[0] gpio_out[7] gpio_out[8] gpio_out[9]}]
set_max_capacitance 3 [all_outputs]
set_max_fanout 10 [all_inputs]
