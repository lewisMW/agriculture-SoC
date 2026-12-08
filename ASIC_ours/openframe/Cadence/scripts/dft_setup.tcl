# names are switched around for openframe!
# TEST - 18
# SE - 19
# CLK - 38
# NRST - resetb_l
# P0[0-3] - 24-27
# P1[0-3] - 0, 7, 8, 9
set TEST gpio_in[18]
set SE   gpio_in[19]
set CLK  gpio_in[38]
set NRST resetb_l
set P0_0 gpio_in[24]
set P0_1 gpio_in[25]
set P0_2 gpio_in[26]
set P0_3 gpio_in[27]
set P1_0 gpio_out[0]
set P1_1 gpio_out[7]
set P1_2 gpio_out[8]
set P1_3 gpio_out[9]

set_db dft_scan_style muxed_scan
set_db design:openframe_project_wrapper .dft_min_number_of_scan_chains 4
set_db hinst:openframe_project_wrapper/u_nanosoc_chip_cfg .dft_dont_scan true
# The reset-hold shift register in the wrapper (nrst_hold) MAKES the chip's reset: its
# last stage is pad_nrst_i of u_nanosoc_chip_cfg, which clears that block's reset
# synchroniser and with it cfg_scan. It stays out of scan, like the configuration block:
#  - in a chain its last stage would carry shift data: every 0 passing through would
#    reset the chip and drop it out of scan mode in the middle of a shift;
#  - its asynchronous clear (nrst_raw, a gate on the reset pins) is "not controllable"
#    to the rule check, and the fix for that puts the test-mode signal into the clear's
#    path. The test-mode signal is cfg_scan, which this very reset clears: a chip that
#    powered up with cfg_scan and the register's last stages at 1 could then not be
#    reset at all, by the power-on reset or the reset pin.
# Not scanned, it works in test mode as it always does: with NRST held high it fills
# with ones (64 clocks after NRST rises) and stays there.
# All of them, exactly: NRST_HOLD is 64 (../../rtl/openframe_project_wrapper.v). A match
# by name that found some and missed others would leave the rest to scan (until 8 Dec
# only "none found" stopped the run).
set hold_flops [get_db insts -if {.name == nrst_hold_reg* && .is_flop}]
if {[llength $hold_flops] != 64} { error "dft_setup.tcl: [llength $hold_flops] nrst_hold flops found at the top of the wrapper, not the 64 of NRST_HOLD" }
puts "dft_setup.tcl: [llength $hold_flops] nrst_hold flops kept out of scan"
set_db $hold_flops .dft_dont_scan true
define_test_signal -name TEST  -active high -shared_input -hookup_pin u_nanosoc_chip/test_i -function test_mode -index 0 $TEST
# a test clock's hookup must be a driver: u_gpio_cfg_38/io_in drives pad_clk_i (u_nanosoc_chip/clk_i is a load)
define_test_clock -name CLK -hookup_pin u_gpio_cfg_38/io_in $CLK
# The debug port's clock, SWDCK (gpio 20), clocks the debug logic's flops, which make
# up chain_TOP_1 (107 flops on build 6; constraints_scan.sdc times it as scan_swdclk).
# Defined here as CLK is; until 8 Dec Genus inferred it from the flops it reaches, as
# a test clock domain named after the port ("gpio_in[20]"): the same port and chain,
# now under its own name.
set SWDCK gpio_in[20]
define_test_clock -name SWDCK $SWDCK
# NRST is held high (test_mode), not async_set_reset: pulsing it clears cfg_scan in
# u_nanosoc_chip_cfg and drops the chip out of scan mode (DFT-320 on SE). Reset tree is not ATPG-covered.
define_test_signal -name NRST  -active high -hookup_pin u_nanosoc_chip/nrst_i -function test_mode -index 1 $NRST
define_test_signal -name SE  -active high -shared_input -hookup_pin u_nanosoc_chip_cfg/soc_scan_enable -hookup_polarity non_inverted -function shift_enable -default -index 0 $SE

# fix_pad_cfg omitted: gpio_in/gpio_out are primary ports of the openframe wrapper;
# the actual pad cells live in the hardened frame outside this synthesis scope.

# A memory built from flip-flops (8 Dec: sl_sram_ff, in place of a DFFRAM block where the
# RTL's OF_HARDEN_*_FF switches ask for it) stays out of scan: 2,000 to 20,000 storage
# flops with write enables, which to the test are what the block they replace is, a
# memory behind the same wrapper. In the chains they would make them several times
# longer for no logic gained. Nothing happens here when the netlist has no such array.
# And the other way round: where the memory wrapper's switches ask for flip-flops
# (a value above 0 on a `define OF_HARDEN_<memory>_FF line of ../../rtl/sl_sram_dffram.v)
# and no such array is found, the run stops: an array under another module name would
# go on the chains without a word.
# The other way (the memory wrapper's switch OF_HARDEN_FF_SCAN 1, off by default; the
# code for it is in dft_ffscan.tcl beside this file): the arrays go ON the chains.
# Their clock gates then have a test enable, which is put on the scan enable below, so
# that no gated clock is left for fix_dft_violations to repair with a multiplexer. The
# guard that follows holds either way.
source [file dirname [info script]]/dft_ffscan.tcl
set _ff_scan [ffscan_switch]
set _ff_mem [get_db hinsts -if {.module.name == sl_sram_ff*}]
if {[llength $_ff_mem] && !$_ff_scan} {
    set_db $_ff_mem .dft_dont_scan true
    puts "dft_setup.tcl: [llength $_ff_mem] flip-flop memory arrays kept out of scan: [get_db $_ff_mem .name]"
}
set _ff_asked {}
if {[file exists ../../rtl/sl_sram_dffram.v]} {
    set _f [open ../../rtl/sl_sram_dffram.v r]; set _txt [read $_f]; close $_f
    foreach {_all _sw _val} [regexp -all -inline -line {^\s*`define\s+(OF_HARDEN_[A-Z0-9]+_FF)\s+([0-9]+)} $_txt] {
        if {$_val > 0} { lappend _ff_asked "$_sw $_val" }
    }
}
if {[llength $_ff_asked] && ![llength $_ff_mem]} {
    error "dft_setup.tcl: ../../rtl/sl_sram_dffram.v asks for flip-flop memories ([join $_ff_asked {, }]) but the design has no instance of a module sl_sram_ff*: their flops would go on the scan chains"
}
puts "dft_setup.tcl: flip-flop memories asked for by sl_sram_dffram.v: [expr {[llength $_ff_asked] ? [join $_ff_asked {, }] : {none}}]; arrays found: [llength $_ff_mem]"

# (the scan enable's pin is the one SE's define_test_signal names above)
if {$_ff_scan} { ffscan_hookup u_nanosoc_chip_cfg/soc_scan_enable }
check_dft_rules
if {$_ff_scan} { ffscan_check }
fix_dft_violations -test_control TEST -clock -async_reset -add_observe_scan -scan_clock_pin $CLK
fix_dft_violations -test_control TEST -async_set

# chain_ACCEL holds the whole accelerator subsystem and nothing else. Its clock divider
# runs on the falling edge of CLK, the rest on the rising edge, so this chain mixes
# edges (one edge change, a half-cycle shift path; no lockup latch, as it is one clock).
# Defined after fix_dft_violations, which brings the ADC and RTC flops onto CLK.
set_db design:openframe_project_wrapper .dft_mix_clock_edges_in_scan_chains true
# (a floating segment takes flops, not a hierarchical instance)
set accel_flops [get_db insts -if {.name == u_nanosoc_chip/u_system/u_ss_expansion/u_region_exp/u_ss_accelerator/* && .is_flop}]
if {[llength $accel_flops] == 0} { error "dft_setup.tcl: no flops found in the accelerator subsystem" }
puts "dft_setup.tcl: seg_accel has [llength $accel_flops] flops"
define_scan_segment -name seg_accel -type floating $accel_flops
define_scan_chain -name chain_ACCEL -sdi $P0_0 -hookup_pin_sdi u_nanosoc_chip_cfg/soc_scan_in[0] -sdo $P1_0 -hookup_pin_sdo u_nanosoc_chip_cfg/soc_scan_out[0] -shared_output -shared_input -body seg_accel -complete
# In the scan DEF chain_ACCEL gets partitions of its own (p_accel_CLK_falling/_rising),
# so P&R's reorder_scan, which swaps flops between the chains of one partition, keeps
# it the accelerator alone (1_synthesis.tcl passes these to write_scandef).
set scandef_options {-partition accel -chains chain_ACCEL}
define_scan_chain -name chain_TOP_1 -sdi $P0_1 -hookup_pin_sdi u_nanosoc_chip_cfg/soc_scan_in[1] -sdo $P1_1 -hookup_pin_sdo u_nanosoc_chip_cfg/soc_scan_out[1] -shared_output -shared_input
define_scan_chain -name chain_TOP_2 -sdi $P0_2 -hookup_pin_sdi u_nanosoc_chip_cfg/soc_scan_in[2] -sdo $P1_2 -hookup_pin_sdo u_nanosoc_chip_cfg/soc_scan_out[2] -shared_output -shared_input
define_scan_chain -name chain_TOP_3 -sdi $P0_3 -hookup_pin_sdi u_nanosoc_chip_cfg/soc_scan_in[3] -sdo $P1_3 -hookup_pin_sdo u_nanosoc_chip_cfg/soc_scan_out[3] -shared_output -shared_input

# The ADC's own level (sar_adc: the converters, their sarlogic and the clock divider)
# stays a module of its own in the netlist (8 Dec). The sign-off scripts find the ADC
# by it: ATPG's ADC part, the scan map (adc_scan_map.py) and the constraints take the
# instances under it by their names (u_afe, u_logic, g_adc[i].u_afe, sar_clk_reg),
# which stay the same only while that level is kept. Genus' automatic ungrouping
# flattened it in one build of the merged tree (8 Dec, build 2: no "module sar_adc"
# in its netlist) and kept it in the one before. (Sourced here because this is the
# flow's step between elaboration and syn_generic; it is not a DFT setting.)
set _sar_adc_h [get_db hinsts -if {.module.name == sar_adc*}]
if {[llength $_sar_adc_h] == 0} { error "dft_setup.tcl: no instance of module sar_adc* to keep" }
foreach _h $_sar_adc_h {
    set_db $_h .ungroup_ok false
    puts "dft_setup.tcl: [get_db $_h .name] (module [get_db $_h .module.name]) kept as a level: ungroup_ok [get_db $_h .ungroup_ok]"
}
