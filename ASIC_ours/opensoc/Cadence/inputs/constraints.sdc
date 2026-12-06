# Timing constraints of the open design in the OpenFrame wrapper. Adapted from the
# present design's ASIC_ours/openframe/Cadence/inputs/constraints.sdc, whose comments
# give the reasons for each number kept here: the same system clock, uncertainties,
# ADC and RTC clocks, pin transitions and loads, reset and flash-programming
# exceptions. What differs:
#   - the debug port is JTAG on pads 20-23 (TCK, TMS, TDI, TDO) with its own clock,
#     asynchronous to the system clock, in place of SWD's two-pin port;
#   - the multicycle exceptions on the pins leave the JTAG pins out (their paths
#     are timed against TCK, below).
# The scan chains are the present design's (dft_setup.tcl): this file is the
# functional mode, with scan mode held off as there (cfg_scan at 0, below); scan
# shift is timed in its own mode with the present design's constraints_scan.sdc,
# used unchanged (openframe_project_wrapper.mmmc).
# Genus reads this file on the RTL, Innovus on the netlist (and every later read of
# a saved database reads it again: $ACCELERATOR_DIR has to be set, setup_env.sh).
set EXTCLK "clk";
set JTAGCLK "tck";
set_units -time ns;
set_units -capacitance pF;

# The system clock: 50 ns (20 MHz) as in the present design (the board gives 100 ns;
# the half-cycle paths into the DFFRAM blocks' address pins, which take the address
# on the falling edge, are what limits it). OF_CLK_PERIOD (environment, ns)
# overrides it for a trial run; it has to be the same for synthesis and every
# place-and-route stage.
set EXTCLK_PERIOD 50.0;
if {[info exists ::env(OF_CLK_PERIOD)]} { set EXTCLK_PERIOD $::env(OF_CLK_PERIOD) }

# TCK: 100 ns (10 MHz), more than a USB JTAG probe on this board's header normally
# runs. The TAP shifts on the rising edge and the DTM retimes TDO onto the falling
# edge (hazard3_jtag_dtm); its requests reach the system clock domain through a
# two-flop asynchronous bridge (hazard3_apb_async_bridge), hence asynchronous clocks.
set JTAGCLK_PERIOD 100.0;
if {[info exists ::env(OS_TCK_PERIOD)]} { set JTAGCLK_PERIOD $::env(OS_TCK_PERIOD) }

# clock uncertainty: as in the present design (its comments give the reasons)
set SETUP_UNCERTAINTY 0.1
set HOLD_UNCERTAINTY  0.1
set HOLD_UNCERTAINTY_MEMORY 0.5

# gpio 38 is CLK, gpio 20 is TCK, 21 TMS, 22 TDI, 23 TDO (../../rtl/openframe_project_wrapper.v)
set CLK_PORT  [get_ports {gpio_in[38]}]
set TCK_PORT  [get_ports {gpio_in[20]}]
set JTAG_IN   [get_ports {gpio_in[21] gpio_in[22]}]
set JTAG_OUT  [get_ports {gpio_out[23] gpio_oeb[23]}]
create_clock -name "$EXTCLK"  -period "$EXTCLK_PERIOD"  -waveform "0 [expr $EXTCLK_PERIOD/2]"  $CLK_PORT
create_clock -name "$JTAGCLK" -period "$JTAGCLK_PERIOD" -waveform "0 [expr $JTAGCLK_PERIOD/2]" $TCK_PORT

# the ADC's generated clocks; its master clock is defined on the frame's gpio_in[38]
set SAR_ADC_SOURCE {gpio_in[38]}
source $::env(ACCELERATOR_DIR)/ADC/sar_adc.sdc

# The RTC's tick, as in the present design (its constraints.sdc gives the
# reasons): the divider flop clk1hz_reg (../../rtl/opensoc.v) clocks the RTC's
# seconds counter and its reset synchroniser (agriculture_soc_main/RTC/
# rtc_control.v and rtc_control_v1core.v), so it is a generated clock, for the
# fastest setting (a toggle every cycle), asynchronous to the system clock: the
# RTC meets the bus side through its own synchronisers. (Until 6 Dec this design's
# RTC only sampled the tick on the system clock and this block was left out.)
set CLK1HZ_DIV 1       ;# system clocks per half period, at the fastest rtc_prescale
set clk1hz_c [get_cells -quiet -hierarchical *clk1hz_reg_reg]
if {[sizeof_collection $clk1hz_c] != 1} {
    error "constraints.sdc: expected one clk1hz_reg_reg flop, found [sizeof_collection $clk1hz_c]"
}
set clk1hz_q [get_pins -quiet [get_object_name $clk1hz_c]/Q]
if {[sizeof_collection $clk1hz_q] == 0} {
    set clk1hz_q [get_pins -quiet [get_object_name $clk1hz_c]/q]    ;# Genus, before mapping
}
if {[sizeof_collection $clk1hz_q] != 1} {
    error "constraints.sdc: no Q pin on [get_object_name $clk1hz_c]"
}
create_generated_clock -name clk1hz -source $CLK_PORT -divide_by [expr {2 * $CLK1HZ_DIV}] $clk1hz_q
set_clock_groups -asynchronous -name clk1hz_async -group [get_clocks clk1hz] \
    -group [get_clocks [list $EXTCLK sar_clk sar_clkc]]

# clock groups: the system clock with the ADC clocks derived from it, and TCK,
# asynchronous to each other
set_clock_groups -asynchronous -name tck_async -group [get_clocks $JTAGCLK] \
    -group [get_clocks [list $EXTCLK sar_clk sar_clkc clk1hz]]

# the uncertainty, on every clock
set_clock_uncertainty -setup $SETUP_UNCERTAINTY [all_clocks]
set_clock_uncertainty -hold  $HOLD_UNCERTAINTY  [all_clocks]
# ... and the memory blocks' own, at their clock pins
set mem_cells [get_cells -quiet -hierarchical -filter "ref_name =~ DFFRAM*"]
if {[sizeof_collection $mem_cells] < 1} {
    error "constraints.sdc: expected the memory blocks (DFFRAM*), found none"
}
set mem_clk_pins {}
foreach_in_collection mem_c $mem_cells { lappend mem_clk_pins [get_object_name $mem_c]/CLK }
set_clock_uncertainty -hold $HOLD_UNCERTAINTY_MEMORY [get_pins $mem_clk_pins]

# The ADC macro's 27 control inputs: at most 15 ns from the launching edge (the
# present design's reasons: the DAC's settling budget, in ns, not scaled).
set ADC_DAC_MAX_DELAY 15.0
set adc_ctl_pins [get_pins [list ${sar_adc_p}u_afe/sample ${sar_adc_p}u_afe/ctlp\[*\] ${sar_adc_p}u_afe/ctln\[*\] \
                                 ${sar_adc_p}u_afe/trima\[*\] ${sar_adc_p}u_afe/trimb\[*\]]]
if {[sizeof_collection $adc_ctl_pins] != 27} {
    error "constraints.sdc: expected 27 control pins on ${sar_adc_p}u_afe, found [sizeof_collection $adc_ctl_pins]"
}
set_max_delay $ADC_DAC_MAX_DELAY -to $adc_ctl_pins

# ---- the pins -------------------------------------------------------------------
# The GPIO ports, the pads being outside the wrapper: two cycles, as in the present
# design. Not the clock pins and not the JTAG pins (timed against TCK below).
set gpio_in_sys  [remove_from_collection [get_ports {gpio_in[*]}] [add_to_collection [add_to_collection $CLK_PORT $TCK_PORT] $JTAG_IN]]
set gpio_out_sys [remove_from_collection [get_ports {gpio_out[*] gpio_oeb[*] gpio_dm0[*]}] $JTAG_OUT]
set_multicycle_path 2 -setup -through $gpio_in_sys
set_multicycle_path 1 -hold  -through $gpio_in_sys
set_multicycle_path 2 -setup -through $gpio_out_sys
set_multicycle_path 1 -hold  -through $gpio_out_sys

# reset from the frame (the wrapper's reset is resetb_l AND porb_l AND NOT FLASH_PROG,
# held for 64 more clock edges by the wrapper's nrst_hold flops; the debug module and
# the JTAG logic are reset by porb_l only): asynchronous, no recovery or removal
# check at the port
set_false_path -setup -from [get_ports {resetb_l porb_l}]
set_false_path -hold  -from [get_ports {resetb_l porb_l}]
set_ideal_network [get_ports {resetb_l porb_l}]
set_false_path -from [get_ports {gpio_loopback_one[*] gpio_loopback_zero[*]}]

# Flash programming, as in the present design: the strap FLASH_PROG (GPIO 14) is
# static; the pass-through (FTDI CSB/SCK/SDI on GPIO 3/4/2 to the flash on 39/40/41,
# the flash's IO1 on 42 back to GPIO 1) is combinational, 15 ns each way.
set_false_path -from [get_ports {gpio_in[14]}]
set_max_delay 15 -from [get_ports {gpio_in[2] gpio_in[3] gpio_in[4] gpio_in[42]}] \
                 -to   [get_ports {gpio_out[1] gpio_oeb[1] gpio_out[39] gpio_out[40] gpio_out[41]}]

# Functional mode: scan off, as in the present design's constraints.sdc (the same
# lines; its comments give the reasons). cfg_scan (u_scan_cfg, ../../rtl/
# opensoc_scan_cfg.v) selects the scan-out pads and, through TEST's hookup on the
# same net, the DFT clock muxes on the generated clocks and the test points on the
# asynchronous resets. Scan shift has its own mode (openframe_project_wrapper.mmmc).
set_false_path -setup -through [get_nets soc_scan_mode]
set cfg_scan_c [get_cells -quiet -hierarchical *cfg_scan_reg]
if {[sizeof_collection $cfg_scan_c] != 1} {
    error "constraints.sdc: expected one cfg_scan_reg flop, found [sizeof_collection $cfg_scan_c]"
}
set cfg_scan_q [get_pins -quiet [get_object_name $cfg_scan_c]/Q]
if {[sizeof_collection $cfg_scan_q] == 0} {
    set cfg_scan_q [get_pins -quiet [get_object_name $cfg_scan_c]/q]   ;# Genus, before mapping
}
if {[sizeof_collection $cfg_scan_q] != 1} {
    error "constraints.sdc: no Q pin on [get_object_name $cfg_scan_c]"
}
set_case_analysis 0 $cfg_scan_q

# the system clock's I/O timing, as in the present design
set_input_delay  -clock [get_clocks $EXTCLK] -add_delay 0.1 $gpio_in_sys
set_input_delay  -clock [get_clocks $EXTCLK] -add_delay 0.1 [get_ports {resetb_l porb_l}]
set_output_delay -clock [get_clocks $EXTCLK] -add_delay 0.1 $gpio_out_sys

# JTAG. A probe changes TMS and TDI on TCK's falling edge and samples TDO on the
# rising edge; the TAP samples TMS/TDI on the rising edge and the DTM changes TDO
# on the falling edge. So each direction has half a TCK period, less the probe's
# and the board's share, put at 10 ns in (after the falling edge) and 20 ns out
# (before the rising edge): 40 ns for TMS/TDI to the TAP's flops, 30 ns from the
# falling edge to TDO at the pin, at 100 ns. Hold: the probe holds TMS/TDI to
# the next falling edge, half a period after the TAP samples them.
set_input_delay  -clock [get_clocks $JTAGCLK] -clock_fall -max 10.0 $JTAG_IN
set_input_delay  -clock [get_clocks $JTAGCLK] -clock_fall -min 0.0  $JTAG_IN
set_output_delay -clock [get_clocks $JTAGCLK] -max 20.0 $JTAG_OUT
set_output_delay -clock [get_clocks $JTAGCLK] -min 0.0  $JTAG_OUT

# What is on the other side of the pins: the frame's gpiov2 pads, as in the present
# design (its comments give the figures' sources). The two clock pins get one
# transition for both sides.
set of_in_ports [get_ports {gpio_in[*] resetb_l porb_l por_l mask_rev[*] gpio_loopback_one[*] gpio_loopback_zero[*]}]
set_input_transition -min 0.05 $of_in_ports
set_input_transition -max 1.19 $of_in_ports
set_input_transition 0.5 [get_ports {gpio_in[38] gpio_in[20]}]
set of_out_ports [get_ports {gpio_out[*] gpio_oeb[*] gpio_inp_dis[*] gpio_ib_mode_sel[*] gpio_vtrip_sel[*] gpio_slow_sel[*] gpio_holdover[*] gpio_analog_en[*] gpio_analog_sel[*] gpio_analog_pol[*] gpio_dm2[*] gpio_dm1[*] gpio_dm0[*]}]
set_load -min 0.005 $of_out_ports
set_load -max 0.075 $of_out_ports
set_max_capacitance 3 [all_outputs]
set_max_fanout 10 [all_inputs]
