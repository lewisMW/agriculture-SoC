# Configuration of the open design (Hazard3 RISC-V SoC, no Arm IP) in the ChipFoundry
# OpenFrame wrapper. Adapted from ASIC_ours/openframe/Cadence/scripts/config.tcl: the
# same frame, libraries, ADC macro, supplies, reference-pin switch and scan chains
# (DFT 1, the present design's scan set-up: dft_setup.tcl); the RTL from the open
# design's own file list instead of the SoC Labs project's generated one; one memory
# block type (ChipFoundry's pre-hardened DFFRAM512x32).
# Sourced by every stage (Genus and Innovus) from this directory, and by the .mmmc.
set process_node 130

set sky130_open_dir    /opt/pdk/sky130A
set sky130_digital_dir ${sky130_open_dir}/libs.ref/sky130_fd_sc_hd
set sc_dir             ${sky130_digital_dir}

set sc_lib_dir      ${sc_dir}/lib
set lib_search_path_list "$sc_lib_dir"

set BASE_LIB sky130_fd_sc_hd__tt_025C_1v80.lib

# ---- the RTL ---------------------------------------------------------------------
# ../../rtl/opensoc.f (format: opensoc_flist.tcl), with $HAZARD3 = ../../ip/hazard3
# (fetch_hazard3.sh). read_rtl.tcl reads it in Genus; the top level goes through
# ../outputs/opensoc_top.v, which read_rtl.tcl writes (the list's defines + the file).
set opensoc_dir [file normalize ../..]
set repo_root   [file normalize ../../../..]
set hazard3_dir [file normalize ../../ip/hazard3]
set opensoc_flist_file $opensoc_dir/rtl/opensoc.f
source [file normalize ../scripts/opensoc_flist.tcl]
set opensoc_flist [opensoc_flist_parse $opensoc_flist_file $opensoc_dir $hazard3_dir $repo_root]

# ---- memories ----------------------------------------------------------------------
# ChipFoundry's pre-hardened OL-DFFRAM blocks, DFFRAM512x32 only (2 kbyte each; the
# only one of their blocks with proper timing libraries). They are not in git: the
# present design's fetch script puts them in ASIC_ours/openframe/ip/OL-DFFRAM
# (ASIC_ours/openframe/fetch_dffram.sh); DFFRAM_ROOT overrides.
# The number of blocks is the RTL's (rtl/opensoc_ram.v): 4 (8 kbyte), or 2 (4 kbyte)
# when the file list has +define+OPENSOC_RAM_2BLK.
set of_mem prebuilt
set dffram_dir [file normalize ../../../openframe/ip/OL-DFFRAM]
if {[info exists ::env(DFFRAM_ROOT)]} { set dffram_dir $::env(DFFRAM_ROOT) }
set dffram_macros {DFFRAM512x32}
set ram_blocks_define OPENSOC_RAM_2BLK
set ram_blocks [expr {[opensoc_flist_define $opensoc_flist $ram_blocks_define NONE] eq "NONE" ? 4 : 2}]
if {![file exists $dffram_dir/layout/lef/DFFRAM512x32.lef]} {
    error "config.tcl: no DFFRAM512x32 in $dffram_dir (run ASIC_ours/openframe/fetch_dffram.sh, or set DFFRAM_ROOT)"
}
proc dffram_lef {macro} { global dffram_dir; return $dffram_dir/layout/lef/$macro.lef }
proc dffram_gds {macro} { global dffram_dir; return $dffram_dir/layout/gds/$macro.gds }
proc dffram_lib {macro corner} {
    global dffram_dir
    set d [dict get {slow max_ss_100C_1v60 typical nom_tt_025C_1v80 fast min_ff_n40C_1v95 cold max_ff_n40C_1v95} $corner]
    return $dffram_dir/timing/lib/$d/${macro}__$d.lib
}
set DFFRAM_LIBS      [list [dffram_lib DFFRAM512x32 typical]]
set DFFRAM_LIBS_SLOW [list [dffram_lib DFFRAM512x32 slow]]
set DFFRAM_LIBS_FAST [list [dffram_lib DFFRAM512x32 fast]]

# ---- the ADC's analog front end ----------------------------------------------------
set sar_afe_dir [file normalize ../../../macros/sar_afe]
lappend lib_search_path_list $sar_afe_dir [file normalize ../inputs]
set SAR_AFE_LIB sar_afe__tt_025C_1v80.lib

set syn_lib_list [list $BASE_LIB {*}$DFFRAM_LIBS $SAR_AFE_LIB]

# ---- the block and the flow's files --------------------------------------------------
set block_name openframe_project_wrapper
set LOG_DIR ../logs
set REPORT_DIR ../reports
set OUT_DIR ../outputs

set hdl_file_list        [file normalize ../scripts/read_rtl.tcl]
set custom_hdl_file_list ../inputs/custom_hdl_file_list.tcl
set top_level_hdl        [file normalize ../outputs/opensoc_top.v]
set constraints_file     ../inputs/constraints.sdc
# Scan chains (1_synthesis.tcl sources ./dft_setup.tcl, which runs the present
# design's set-up): four chains, test signals and pads as on the present chip:
#   TEST gpio_in[18] (test mode, high through reset)  SE gpio_in[19] (shift enable)
#   scan in gpio_in[24..27], scan out gpio_out[0], [7], [8], [9] (chains 0-3)
#   test clocks gpio_in[38] (the clock) and gpio_in[20] (TCK)
#   held during test: resetb_l and porb_l high (inactive)
# chain 0 (chain_ACCEL) is the sensing peripheral alone. The scan DEF and the chain
# report go to ../outputs (openframe_project_wrapper.def, ..._scan_chains_44pin.rep).
set DFT 1

# the frame's supplies as named in the wrapper template. The ADC reference comes in
# on pad 15, on one of the pad's two analog pins (adc_vref_pin, below): that port's
# own net is made a power net here and the macro's vref pin is put on it in
# power_plan.tcl (the present design's, sourced unchanged; the UPF's ADC_VREF net
# stays empty in the layout). The switch and its two values are the present
# design's (its config.tcl):
#   noesd  analog_noesd_io[15], straight to the pad: no series resistance
#   esd    analog_io[15], through the 150 ohm the frame puts between the pad and this
#          pin (ESD protection): a reference current of 0.8 mA would lose 120 mV there
# This design keeps esd, the pin of its signed-off layouts, until the analog team
# decides (the present design's default is noesd). To change it, change the word
# below: it is a tracked input of the build, so the whole build and sign-off are
# then due again; the benches drive both pins, so they need no change.
set adc_vref_pin esd
switch -- $adc_vref_pin {
    noesd   { set vref_net {analog_noesd_io[15]} }
    esd     { set vref_net {analog_io[15]} }
    default { error "config.tcl: adc_vref_pin is \"$adc_vref_pin\"; noesd or esd" }
}
set power_nets  [list vccd1 vccd2 ADC_VREF $vref_net]
set ground_nets {vssd1 vssd2}

# The frame's pin template and power-connection blocks: the present design's files,
# used unchanged (from chipfoundry/openframe_user_project).
set openframe_inputs [file normalize ../../../openframe/Cadence/inputs]
set openframe_pins_def $openframe_inputs/openframe_pins.def

set BASE_LEF      [list ${sky130_digital_dir}/techlef/sky130_fd_sc_hd__nom.tlef ${sky130_digital_dir}/lef/sky130_fd_sc_hd.lef]
set DFFRAM_LEF    [list [dffram_lef DFFRAM512x32]]
set OPENFRAME_LEF [list $openframe_inputs/vccd1_connection.lef $openframe_inputs/vssd1_connection.lef]
set lef_file_list [list {*}${BASE_LEF} {*}${DFFRAM_LEF} {*}${OPENFRAME_LEF} $sar_afe_dir/sar_afe.lef]

set bottom_routing_layer 2   ;# met1
set top_routing_layer    5   ;# met4; met5 is for the power grid only

# OpenFrame wrapper geometry, from chipfoundry/openframe_user_project
set OF_DIE  {0 0 3166.63 4766.63}
set OF_CORE {40.02 40.8 3126.62 4724.64}   ;# the template's rows: 6710 unithd sites x 1722 rows

# the frame's unused analog inout pads are undriven by design; let the low-power
# rule check report that without stopping synthesis (1_synthesis.tcl)
set lp_check_nonfatal 1
