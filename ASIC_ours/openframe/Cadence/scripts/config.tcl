# Configuration for nanosoc in the ChipFoundry OpenFrame wrapper (experiment).
# Derived from ../../../Cadence/scripts/config.tcl without the sky130 pad ring:
# the padframe belongs to the frame, the user area is 3166.63 x 4766.63 um.
set process_node 130

set sky130_open_dir    /opt/pdk/sky130A
set sky130_digital_dir ${sky130_open_dir}/libs.ref/sky130_fd_sc_hd
set sc_dir             ${sky130_digital_dir}

set sc_lib_dir      ${sc_dir}/lib
set lib_search_path_list "$sc_lib_dir"

set BASE_LIB sky130_fd_sc_hd__tt_025C_1v80.lib

# Memories: DFFRAM blocks (standard cells only; OpenRAM macros are not accepted for
# fabrication). OF_MEM (environment) picks the set; it has to be the same for
# synthesis and every place-and-route stage.
#   prebuilt        ChipFoundry's pre-hardened OL-DFFRAM blocks (../../fetch_dffram.sh
#                   puts them in ../../ip/OL-DFFRAM; DFFRAM_ROOT overrides):
#                   4 kbyte + 1 kbyte + 512 byte + 512 byte = 6 kbyte. Default.
#   compiler_latch  blocks built here with the DFFRAM compiler, latch storage
#   compiler_dff    the same with flip-flop storage
#                   (../../ip/DFFRAM_latch, ../../ip/DFFRAM_dff: the compiler's
#                   products directory; DFFRAM_COMPILER_ROOT overrides):
#                   4 + 2 + 2 + 2 kbyte = 10 kbyte, behind the holding bridge
#                   ../../rtl/sl_ahb_sram_hold.v.
# of_mem_aw is the address width in bytes of imem, dmem, expram_l, expram_h; it is
# written to ../outputs/of_mem_config.vh for openframe_project_wrapper.v.
set of_mem prebuilt
if {[info exists ::env(OF_MEM)]} { set of_mem $::env(OF_MEM) }
# The 512-word block of the instruction memory (OF_MEM prebuilt). ONE switch, here;
# the sign-off scripts read this line (signoff/dffram512.sh), the RTL does not
# change with it (same module name, ports and behavioural model):
#   repository  DFFRAM512x32 as the blocks' repository has it at its main branch
#               (re-hardened in March 2024, commit 6757e22: 1199.160 x 1031.665 um,
#               data in and out on the right edge, address on the bottom), in
#               dffram_dir with the two small blocks. The arrangement of every build
#               up to build 7.
#   release     the block the shuttle's IP manager installs: tag DFFRAM512x32-v1.0.1
#               of the same repository (commit 02f2636, December 2023: 1186.960 x
#               1021.295 um, data in on the right edge, address and data out on the
#               top edge, as DFFRAM128x32 has them). 27 nets over the process-antenna
#               limit inside it against 89, none over twice the limit (worst 718
#               against 400 on met1, 2972 against 2904 on met3; the repository's:
#               819 against 400 and 4215 against 2952). Slower: clock to output about
#               7 ns more at the slow corner, address set-up 0.5 to 1.5 ns more.
#               Its views are in a directory of their own, ../../ip/DFFRAM512x32-v1.0.1
#               beside dffram_dir (../../fetch_dffram.sh puts them there);
#               DFFRAM512_ROOT (environment) overrides. Its libraries are of the same
#               two kinds as the small blocks': timing/lib max|nom|min /
#               Slowest|Typical|Fastest and the extracted models timing/pt-etm, and
#               are chosen as theirs are (openframe_project_wrapper.mmmc).
# The block's clock pin keeps its pin insertion delay of 3.0 ns in cts_setup.tcl in
# both cases, so the clock reaches the block as on build 7 (the release's own clock
# path is 3.1 to 4.5 ns at the slow corner against 2.9 to 3.0: the difference shows
# as hold margin at its inputs, and the larger address set-up is not made worse by
# an earlier clock).
set of_dffram512 repository
switch -- $of_mem {
    prebuilt {
        set dffram_dir [file normalize ../../ip/OL-DFFRAM]
        if {[info exists ::env(DFFRAM_ROOT)]} { set dffram_dir $::env(DFFRAM_ROOT) }
        set dffram_macros {DFFRAM512x32 DFFRAM256x32 DFFRAM128x32}
        set of_mem_aw {12 10 9 9}
        set _probe $dffram_dir/layout/lef/DFFRAM512x32.lef
        switch -- $of_dffram512 {
            repository { set dffram512_dir $dffram_dir; set _size512 "SIZE 1199.160 BY 1031.665" }
            release {
                set dffram512_dir [file dirname $dffram_dir]/DFFRAM512x32-v1.0.1
                if {[info exists ::env(DFFRAM512_ROOT)]} { set dffram512_dir $::env(DFFRAM512_ROOT) }
                set _size512 "SIZE 1186.960 BY 1021.295"
            }
            default { error "config.tcl: of_dffram512 is '$of_dffram512'; repository or release" }
        }
        # the LEF in that directory must be that hardening's (the two have one name)
        set _l512 $dffram512_dir/layout/lef/DFFRAM512x32.lef
        if {![file exists $_l512]} {
            error "config.tcl: of_dffram512 is $of_dffram512 and there is no $_l512 (ASIC_ours/openframe/fetch_dffram.sh fetches it; DFFRAM512_ROOT names the released block's directory)"
        }
        set _f [open $_l512 r]; set _t [read $_f 4000]; close $_f
        if {[string first $_size512 $_t] < 0} {
            error "config.tcl: $_l512 is not the $of_dffram512 block ($_size512 expected in its LEF)"
        }
    }
    compiler_latch - compiler_dff {
        set dffram_dir [file normalize ../../ip/DFFRAM_[string range $of_mem 9 end]]
        if {[info exists ::env(DFFRAM_COMPILER_ROOT)]} { set dffram_dir $::env(DFFRAM_COMPILER_ROOT) }
        set dffram_macros {RAM1024 RAM512}
        set dffram512_dir $dffram_dir
        set of_mem_aw {12 11 11 11}
        set _probe $dffram_dir/RAM512/lef/RAM512.lef
    }
    default { error "config.tcl: OF_MEM is '$of_mem'; use prebuilt, compiler_latch or compiler_dff" }
}
if {![file exists $_probe]} {
    error "config.tcl: no DFFRAM macros for OF_MEM=$of_mem in $dffram_dir (see ASIC_ours/openframe/README.md, \"Memories\")"
}
# LEF, GDS and one timing library per macro and corner (slow, typical, fast).
# Of the pre-hardened blocks only the repository's 512-word one has libraries named
# by corner; the two smaller ones and the released 512-word block come from an older
# run and are called Slowest/Typical/Fastest (all three state 1.60 V, 100 C, and
# their clock-to-output delays hardly differ: their hold numbers are not to be
# relied on).
# dffram_dir_of: the directory that holds a block's views; dffram_corner_libs: has
# the block the libraries named by corner (else the older kind, with extracted
# models beside them).
proc dffram_dir_of {macro} {
    global dffram_dir dffram512_dir
    if {$macro eq "DFFRAM512x32"} { return $dffram512_dir }
    return $dffram_dir
}
proc dffram_corner_libs {macro} {
    global of_mem of_dffram512
    return [expr {$of_mem eq "prebuilt" && $macro eq "DFFRAM512x32" && $of_dffram512 eq "repository"}]
}
proc dffram_lef {macro} {
    global dffram_dir of_mem
    if {$of_mem eq "prebuilt"} { return [dffram_dir_of $macro]/layout/lef/$macro.lef }
    return $dffram_dir/$macro/lef/$macro.lef
}
proc dffram_gds {macro} {
    global dffram_dir of_mem
    if {$of_mem eq "prebuilt"} { return [dffram_dir_of $macro]/layout/gds/$macro.gds }
    return $dffram_dir/$macro/gds/$macro.gds
}
proc dffram_lib {macro corner} {
    global dffram_dir of_mem
    set d [dict get {slow max_ss_100C_1v60 typical nom_tt_025C_1v80 fast min_ff_n40C_1v95} $corner]
    if {$of_mem ne "prebuilt"} { return $dffram_dir/$macro/lib/$d/${macro}__$d.lib }
    if {[dffram_corner_libs $macro]} { return [dffram_dir_of $macro]/timing/lib/$d/${macro}__$d.lib }
    lassign [dict get {slow {max Slowest} typical {nom Typical} fast {min Fastest}} $corner] d n
    return [dffram_dir_of $macro]/timing/lib/$d/$macro.$n.lib
}
set DFFRAM_LIBS {}; set DFFRAM_LIBS_SLOW {}; set DFFRAM_LIBS_FAST {}
foreach _m $dffram_macros {
    lappend DFFRAM_LIBS      [dffram_lib $_m typical]
    lappend DFFRAM_LIBS_SLOW [dffram_lib $_m slow]
    lappend DFFRAM_LIBS_FAST [dffram_lib $_m fast]
}
# ADC instances (agriculture_soc_main/ADC/extra_adc_instances.md): the sensing
# peripheral's NUM_ADC_INSTANCES, 1 to 4, all sampling as one unit. Instance 0 is
# u_adc/u_afe (and u_logic), instance i > 0 u_adc/g_adc[i].u_afe and so on.
# adc_macros names the hard macro of each instance, instance 0 first. They are the
# ADC on the analog team's core (ASIC_ours/macros/sar_macro/README.md): comparator,
# its SR latch and output driver are inside the macro, so there is no comparator
# latch of standard cells beside it any more. Instance i takes input pair i/2 (pads
# 16/17 for instances 0-1, pads 12/13 for 2-3); even instances are sar_macro (the
# 1.8 V sampling switch), odd ones sar_macro_hv (the thick-oxide switch), so each
# pair feeds one of each and the two switches can be compared on one signal. This
# list has to name, per instance, the cell the netlist has there (the RTL's choice
# in agriculture_soc_main/ADC/sar_adc.v); floorplan.tcl stops if they differ. A
# macro is found by name under ../../../macros/*/ (adc_macro_file): <macro>.lef,
# .gds, .cdl and <macro>__<corner>.lib. Its pins are assumed to be the core's
# (vp/vn on its left edge, its digital pins on its right edge, latch_out out,
# supplies vdda/vssa/vref); the mirrored variants (sar_macro_r, sar_macro_hv_r: the
# inputs on the right edge) are not used here. The scripts also still take the old
# macro sar_afe (vinp/vinn), for layouts made with it (the open variant now uses the
# same macros as this flow).
# The floorplan puts the instances in a row, instance 0 at the top right and the
# others to its left (floorplan.tcl).
# Written to the RTL as `OF_ADC_INSTANCES (of_mem_config.vh, below).
set adc_instances 4
set adc_macros {sar_macro sar_macro_hv sar_macro sar_macro_hv}
if {$adc_instances < 1 || $adc_instances > 4} { error "config.tcl: adc_instances is $adc_instances; 1 to 4" }
if {[llength $adc_macros] != $adc_instances} { error "config.tcl: adc_macros names [llength $adc_macros] macros for $adc_instances instances" }
proc adc_macro_file {macro suffix} {
    set f [glob -nocomplain [file normalize ../../../macros]/*/$macro$suffix]
    if {[llength $f] != 1} { error "config.tcl: [llength $f] files $macro$suffix under ASIC_ours/macros (one expected)" }
    return [lindex $f 0]
}
set adc_macro_set [lsort -unique $adc_macros]
# With more than one instance a module may be instantiated several times (on the
# old macro: the comparator latch sar_comp_latch, kept by dont_touch), and Innovus'
# reorder_scan refuses a netlist that is not unique (IMPSP-9027; the 6 Dec build
# stopped in placement). Kept for whatever Genus leaves shared.
# Innovus makes its own copy of each such module when the design is read: set here,
# before 2_pnr_setup.tcl's init_design (Innovus only, and only while no design is
# loaded; Genus reads this file too).
if {[llength [info commands place_design]] && [llength [info commands init_design]] && [get_db current_design] eq ""} {
    set_db init_design_uniquify true
}

# the region sizes and the ADC instances for the RTL (written only when they change)
set _vh "// written by config.tcl for OF_MEM=$of_mem: address width in bytes of each memory region,\n// and the number of ADC instances (adc_instances)\n"
foreach _n {OF_IMEM_AW OF_DMEM_AW OF_EXPRAM_L_AW OF_EXPRAM_H_AW} _v $of_mem_aw { append _vh "`define $_n $_v\n" }
append _vh "`define OF_ADC_INSTANCES $adc_instances\n"
file mkdir ../outputs
set _old ""
if {[file exists ../outputs/of_mem_config.vh]} { set _f [open ../outputs/of_mem_config.vh r]; set _old [read $_f]; close $_f }
if {$_old ne $_vh} { set _f [open ../outputs/of_mem_config.vh w]; puts -nonewline $_f $_vh; close $_f }

set sar_afe_dir [file normalize ../../../macros/sar_afe]
lappend lib_search_path_list $sar_afe_dir [file normalize ../inputs]
# the ADC macros' libraries, one file per macro in adc_macros (synthesis: tt 25 C)
set SAR_AFE_LIBS {}
foreach _m $adc_macro_set {
    set _l [adc_macro_file $_m __tt_025C_1v80.lib]
    lappend SAR_AFE_LIBS [file tail $_l]
    if {[lsearch -exact $lib_search_path_list [file dirname $_l]] < 0} { lappend lib_search_path_list [file dirname $_l] }
}

set syn_lib_list [list $BASE_LIB {*}$DFFRAM_LIBS {*}$SAR_AFE_LIBS]

set block_name openframe_project_wrapper
set LOG_DIR ../logs
set REPORT_DIR ../reports
set OUT_DIR ../outputs

set hdl_file_list $::env(SOCLABS_PROJECT_DIR)/imp/ASIC/nanosoc/flist/genus_flist.tcl
set custom_hdl_file_list ../inputs/custom_hdl_file_list.tcl
set top_level_hdl ../../rtl/openframe_project_wrapper.v
set constraints_file ../inputs/constraints.sdc
set DFT 1

# the frame's supplies as named in the wrapper template. The ADC reference comes in
# on pad 15, on one of the pad's two analog pins (adc_vref_pin, below): that port's
# own net is made a power net here and the macro's vref pin is put on it in
# power_plan.tcl (the UPF's ADC_VREF net stays empty in the layout; a port cannot be
# moved onto another supply net in a way that survives write_db/read_db, but a power
# pin can be moved onto the port's net).
#   noesd  analog_noesd_io[15], straight to the pad: no series resistance, and no
#          ESD protection on a pin that is wired by hand on the board
#   esd    analog_io[15], through the 150 ohm the frame puts between the pad and this
#          pin (ESD protection). The macros' reference currents are microamps on
#          average; at each decision the charge comes from the macros' own decoupling
#          (about 52 pF of vref per macro) and the board's capacitor at the pin.
#          Spectre with four macros converting together on one pad, 300 ns half
#          period: reference error at every decision <= 0.015 LSB with this pin at
#          the pad resistor's nominal 150 ohm, about 0.5 LSB if it were 300 ohm (its
#          real value and tolerance are a question for the shuttle); the on-chip
#          route matters far less: its limit per macro is 15 ohm (decided 8 Dec;
#          until then 10), and power_plan.tcl's route measures 4.3 to 5.8 ohm
#          (build 3).
# Chosen 8 Dec: esd (until then noesd).
# The choice is a tracked input of the build (signoff/check_macro_supplies.py reads it
# from here too); the bench models drive both pins.
set adc_vref_pin esd
switch -- $adc_vref_pin {
    noesd   { set vref_net {analog_noesd_io[15]} }
    esd     { set vref_net {analog_io[15]} }
    default { error "config.tcl: adc_vref_pin is \"$adc_vref_pin\"; noesd or esd" }
}
set power_nets  [list vccd1 vccd2 ADC_VREF $vref_net]
set ground_nets {vssd1 vssd2}

set BASE_LEF      [list ${sky130_digital_dir}/techlef/sky130_fd_sc_hd__nom.tlef ${sky130_digital_dir}/lef/sky130_fd_sc_hd.lef]
# The process-antenna rules the router works to and the sign-off stage checks
# (8 Dec). They are this flow's own, stricter than the open PDK's tools: the first
# build on the new ADC macros passed Innovus' antenna repair and check with the PDK's
# two LEFs and had chip routes into the macros over the limit (a control pin's route
# at 3030 against 2552 by ours and 2952 by Magic's and the PDK's, on met4; another at
# 407 against 400 on met2):
#   - the cell LEF gives sky130_fd_sc_hd__diode_2's pin a GATE area (0.4347 um2)
#     besides its diffusion, so every diode the router inserts counts as gate and
#     divides the net's ratio (the met4 route above: 0.1455 um2 of real gate counted
#     as 0.5802, ratio 719 in Innovus' eyes);
#   - with diffusion A on the net, the technology LEF allows 2600 + 400 A, as Magic
#     does; ours is 2200 + 400 A, 400 stricter, with the side area at Magic's metal
#     thicknesses, which are higher than the LEF's.
# Innovus' antenna factor cannot cover that (it takes 0.96 to 1.0 only). With
# OF_ANTENNA_RULES magic (the default) the flow therefore reads two files of its own,
# ../inputs/antenna/ (each with a header saying what differs from the PDK's file):
#   sky130_fd_sc_hd__nom_antenna.tlef   in place of the PDK's technology LEF: the five
#                                       routing layers' side-area limits set to ours
#                                       times (LEF thickness / Magic thickness), and
#                                       via1 at 3 + 18 A (Magic's; the LEF has 6 + 36 A);
#   sky130_fd_sc_hd__diode_2_antenna.lef  read after the PDK's cell LEF: the diode's
#                                       antenna data without the gate area (Innovus
#                                       keeps the rest of the cell from the PDK's LEF).
#   dffram_antenna.lef                  (with of_dffram512 release:
#   dffram_antenna_release512.lef,      the same data with the released 512-word
#                                       block's in place of the repository's)
#                                       read after the memory blocks' LEFs (OF_MEM
#                                       prebuilt): each pin's partial metal and cut
#                                       areas inside the block, measured from the
#                                       blocks' GDS by dffram_antenna_lef.py; their
#                                       LEFs have none, so the router could not see a
#                                       block's own metal between its pin and its gate
#                                       (8 Dec: two routes into DFFRAM128x32 data pins
#                                       at 531 and 593 against 400 by the layout).
# They reach Innovus through lef_file_list (below) in 2_pnr_setup.tcl's read_physical,
# from placement on; synthesis and the MMMC do not read LEF. A saved database links
# the LEFs it was built with (its libs/lef/), so it links these files of ours.
# OF_ANTENNA_RULES pdk reads the PDK's files as they are. (The value "magic" is the
# name these rules got first; they are ours, as above.)
set of_antenna_rules magic
if {[info exists ::env(OF_ANTENNA_RULES)]} { set of_antenna_rules $::env(OF_ANTENNA_RULES) }
set ANTENNA_BLOCK_LEF {}
switch -- $of_antenna_rules {
    magic {
        set _ant_dir [file normalize ../inputs/antenna]
        set BASE_LEF [list $_ant_dir/sky130_fd_sc_hd__nom_antenna.tlef ${sky130_digital_dir}/lef/sky130_fd_sc_hd.lef $_ant_dir/sky130_fd_sc_hd__diode_2_antenna.lef]
        if {$of_mem eq "prebuilt"} {
            set ANTENNA_BLOCK_LEF [list $_ant_dir/[expr {$of_dffram512 eq "release" ? "dffram_antenna_release512.lef" : "dffram_antenna.lef"}]]
        }
    }
    pdk {}
    default { error "config.tcl: OF_ANTENNA_RULES is '$of_antenna_rules'; magic or pdk" }
}
set DFFRAM_LEF {}
foreach _m $dffram_macros { lappend DFFRAM_LEF [dffram_lef $_m] }
# the frame's two power-connection blocks (met3 obstructions in LEF; their GDS
# joins the frame's vccd1/vssd1 pins to the core ring at fixed positions)
set OPENFRAME_LEF [list [file normalize ../inputs/vccd1_connection.lef] [file normalize ../inputs/vssd1_connection.lef]]
set ADC_LEF {}
foreach _m $adc_macro_set { lappend ADC_LEF [adc_macro_file $_m .lef] }
set lef_file_list [list {*}${BASE_LEF} {*}${DFFRAM_LEF} {*}${ANTENNA_BLOCK_LEF} {*}${OPENFRAME_LEF} {*}$ADC_LEF]

set bottom_routing_layer 2   ;# met1
set top_routing_layer    5   ;# met4; met5 is for the power grid only

# OpenFrame wrapper geometry, from chipfoundry/openframe_user_project
# def/openframe_project_wrapper.def and openlane/openframe_project_wrapper/config.json
set OF_DIE  {0 0 3166.63 4766.63}
set OF_CORE {40.02 40.8 3126.62 4724.64}   ;# the template's rows: 6710 unithd sites x 1722 rows

# the frame's 86 unused analog inout pads are undriven by design; let the
# low-power rule check report that without stopping synthesis (1_synthesis.tcl)
set lp_check_nonfatal 1
