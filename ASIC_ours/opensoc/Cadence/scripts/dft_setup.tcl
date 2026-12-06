# Scan set-up of the open design, sourced by 1_synthesis.tcl when config.tcl has
# DFT 1. It runs the present design's scan set-up,
# ../../../openframe/Cadence/scripts/dft_setup.tcl, as that file stands: the same
# pads (TEST 18, SE 19, scan in 24-27, scan out 0, 7, 8, 9), test clock, four
# chains (chain_ACCEL the sensing peripheral alone), reset-hold flops kept out of
# scan, rule check, fixes (test points on the generated clocks and the asynchronous
# resets) and scan-DEF partitions. Only the instances it hooks onto are that
# design's, so each of their names is replaced by this design's before the text is
# evaluated:
#   u_nanosoc_chip_cfg              -> u_scan_cfg (../../rtl/opensoc_scan_cfg.v: the
#                                      same hookup pins soc_scan_enable, soc_scan_in[i],
#                                      soc_scan_out[i]; kept out of scan the same way)
#   u_nanosoc_chip/test_i           -> u_scan_cfg/soc_scan_mode (the test-mode signal)
#   u_nanosoc_chip/nrst_i           -> u_soc/rst_n (the reset hold's last stage)
#   u_nanosoc_chip/u_system/u_ss_expansion/u_region_exp/u_ss_accelerator/
#                                   -> u_soc/u_sensing/ (chain_ACCEL's flops)
# Nothing is added to it. The frame's power-on reset, which here also resets the
# debug module and the JTAG TAP directly, is held inactive in test by ATPG's pin
# assignment, as in the present design (../../../openframe/signoff/atpg/
# pinassign_extra); the rule check finds it controllable from its pin.
# Each replacement must be made exactly as often as that file has the name today,
# and no name of the present design may be left outside a comment, so a change to
# that file stops the synthesis here instead of hooking onto the wrong pin. The
# text is evaluated at the top level, as a plain source of it would be (it sets
# scandef_options for 1_synthesis.tcl). After it, the ADC is kept from ungrouping
# (below: why).
set _dft_file [file normalize ../../../openframe/Cadence/scripts/dft_setup.tcl]
set _dft_fh [open $_dft_file r]; set _dft_txt [read $_dft_fh]; close $_dft_fh
foreach {_dft_from _dft_to _dft_n} [list \
    u_nanosoc_chip_cfg       u_scan_cfg               12 \
    u_nanosoc_chip/test_i    u_scan_cfg/soc_scan_mode 1 \
    u_nanosoc_chip/nrst_i    u_soc/rst_n              1 \
    u_nanosoc_chip/u_system/u_ss_expansion/u_region_exp/u_ss_accelerator/ u_soc/u_sensing/ 1] {
    set _dft_k [regsub -all -- "***=$_dft_from" $_dft_txt {} _dft_x]
    if {$_dft_k != $_dft_n} {
        error "dft_setup.tcl: [string trim $_dft_from] occurs $_dft_k times in $_dft_file, expected $_dft_n: the present design's scan set-up has changed; check the mapping here"
    }
    set _dft_txt [string map [list $_dft_from $_dft_to] $_dft_txt]
}
foreach _dft_line [split $_dft_txt "\n"] {
    if {[string match *u_nanosoc_chip* $_dft_line] && ![regexp {^\s*#} $_dft_line]} {
        error "dft_setup.tcl: a name of the present design is left in a command: $_dft_line"
    }
}
puts "dft_setup.tcl: running $_dft_file with this design's hookups"
eval $_dft_txt
unset _dft_file _dft_fh _dft_txt _dft_from _dft_to _dft_n _dft_k _dft_x _dft_line

# The ADC (u_soc/u_sensing/u_adc) is kept as a level of hierarchy: the present
# design's ATPG runs its ADC part on that block (run_atpg.sh, Modus -hierblock), so
# it has to be a block of its own in the netlist, as it is in the present design's.
set _dft_hi [get_db hinsts u_soc/u_sensing/u_adc]
if {[llength $_dft_hi] != 1} { error "dft_setup.tcl: no hierarchical instance u_soc/u_sensing/u_adc" }
set_db $_dft_hi .ungroup_ok false
puts "dft_setup.tcl: u_soc/u_sensing/u_adc kept as a level of hierarchy (ungroup_ok false)"
unset _dft_hi
