#-----------------------------------------------------------------------------
# ASIC Flow gate synthesis script for Cadence Genus
# A joint work commissioned on behalf of SoC Labs, under Arm Academic Access license.
#
# run: genus -f 1_synthesis.tcl
# Contributors
#
# Daniel Newbrook (d.newbrook@soton.ac.uk)
# David Flynn (d.w.flynn@soton.ac.uk)
# Srimanth Tenneti
#
# Copyright (C) 2025, SoC Labs (www.soclabs.org)
#-----------------------------------------------------------------------------
set_multi_cpu_usage -local_cpu 8

source ../scripts/config.tcl

## -- Setup libraries -- ##
set_db init_lib_search_path $lib_search_path_list
create_library_domain domain1
set_db -verbose [get_db library_domains domain1] .library $syn_lib_list
check_library > $LOG_DIR/syn_lib_check.log

## -- Read in RTL and elaborate top level
source $hdl_file_list
source $custom_hdl_file_list
read_hdl -sv -define POWER_PINS $top_level_hdl
# set_db hdl_track_filename_row true
elaborate $block_name

## -- Load power intent for top and accelerator power domains -- ##
read_power_intent -module $block_name ../inputs/${block_name}.upf

## -- Uncomment if you want to preserve hierarchy -- ##
#set_db auto_ungroup none

## -- Apply power intent and check library and CPF -- ##
apply_power_intent
## TODO no more warnings for unconnected things, BUT check the gpio connections
## -- The low-power rule checks stop the script on an Error (RCLP-203). A block
## -- whose port list is fixed by its frame (OpenFrame: 86 unused analog inout
## -- pads are undriven by design) sets lp_check_nonfatal 1 in its config.tcl;
## -- the errors are then only reported, in syn_cpf_check.log / syn_pow_check.log.
set _lp_nonfatal [expr {[info exists lp_check_nonfatal] && $lp_check_nonfatal}]
if {$_lp_nonfatal} {
    check_cpf -detail -license lpgxl -continue_on_error > $LOG_DIR/syn_cpf_check.log
} else {
    check_cpf -detail -license lpgxl > $LOG_DIR/syn_cpf_check.log
}
commit_power_intent

# might still have some errors from lack of level shifters, but as long as they remain at ctln + ctlp of the adc it should be good
#check_power_intent

## -- Preserve power pad instances / macros from optimization -- ##
## -- (a block with no pad ring of its own, e.g. inside OpenFrame, has none)
set _pad_cells [get_cells -quiet -hierarchical -filter {name =~ "uPAD*"}]
if {[llength $_pad_cells] > 0} {
    set_dont_touch $_pad_cells
}

if {$_lp_nonfatal} {
    if {[catch {check_power_structure -detail -license lpgxl > $LOG_DIR/syn_pow_check.log} _lp_err]} {
        puts "WARNING: check_power_structure reported errors, see $LOG_DIR/syn_pow_check.log ($_lp_err)"
    }
} else {
    check_power_structure -detail -license lpgxl > $LOG_DIR/syn_pow_check.log
}

## -- Read constraints -- ##
read_sdc $constraints_file

## -- Setup DFT -- ##
if {$DFT == 1} {
    source ../scripts/dft_setup.tcl
}

## -- Synthesis -- ##
set_db syn_generic_effort high
set_db syn_map_effort high
if {$DFT != 1} {
    # new flops: don't use scan version
    set_db use_scan_seqs_for_non_dft false
    # existing scans (e.g. from the pregenerated RAMs): don't use them
    # set_db dft_connect_scan_data_pins_during_mapping ground
    # set_db dft_connect_shift_enable_during_mapping tie_off
}

syn_generic
syn_map

if {$DFT == 1} {
    convert_to_scan
    connect_scan_chains
}

syn_opt

## -- Report Final -- ##
report_area > $REPORT_DIR/syn_area.rep
report_timing > $REPORT_DIR/syn_timing.rep
report_gates > $REPORT_DIR/syn_gates.rep

## -- Fail loudly on unresolved references. Genus black-boxes undefined modules
## -- at zero area by default, so an unreadable read_hdl path silently yields a
## -- netlist missing whole blocks while still reporting success. The 2 Aug sky130
## -- run lost the entire Arm Corstone-101 peripheral set this way: 28 unresolved
## -- references at 0.000 area, 8,799 instances reported instead of 21,192.
set _fh [open $REPORT_DIR/syn_gates.rep r]
set _rpt [read $_fh]
close $_fh
if {[regexp {unresolved\s+(\d+)} $_rpt -> _nunres] && $_nunres > 0} {
    puts "ERROR: $_nunres unresolved reference(s) in the netlist - aborting before write_hdl."
    puts "       Every read_hdl path must resolve; check \$env(ARM_IP_LIBRARY_PATH) first."
    exit 1
}
report_power > $REPORT_DIR/syn_power.rep

write_hdl > $OUT_DIR/${block_name}_gate.v
write_hdl -pg > $OUT_DIR/${block_name}_gate_power.v
write_power_intent -cpf -design $block_name -base_name $OUT_DIR/${block_name}_gate
# upf read, has more info
write_power_intent -1801 -design $block_name -base_name $OUT_DIR/${block_name}_gate -overwrite

write_sdf -timescale ns > $OUT_DIR/${block_name}_gate.sdf

write_do_lec -revised_design $OUT_DIR/${block_name}_gate.v -no_lp -top ${block_name} -logfile $LOG_DIR/lec.log > lec.dofile  

if {$DFT == 1} {
    report_scan_chains > $OUT_DIR/${block_name}_scan_chains_44pin.rep
    report_scan_setup > $OUT_DIR/${block_name}_scan_setup_44pin.rep
    report_scan_registers > $OUT_DIR/${block_name}_scan_registers_44pin.rep
    write_dft_abstract_model > $OUT_DIR/${block_name}_dft_abstract_model_44pin
    write_dft_atpg_other_vendor -mentor > $OUT_DIR/${block_name}_atpg_44pin
    # a project's dft_setup.tcl may set scandef_options, e.g. user-defined scan
    # partitions (-partition <name> -chains <chains>) that P&R must not mix
    if {![info exists scandef_options]} { set scandef_options {} }
    write_scandef {*}$scandef_options > $OUT_DIR/$block_name.def
}

write_sdc > $OUT_DIR/${block_name}_syn.sdc

write_db ${block_name}_syn_session

exit