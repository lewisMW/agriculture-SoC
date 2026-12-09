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
set of_dffram512 release
# The two expansion memories' size (OF_MEM prebuilt). ONE switch, here; the RTL takes it
# through of_mem_config.vh (OF_EXPRAM_L_AW, OF_EXPRAM_H_AW, below), the simulation runners
# read this line:
#   0  512 byte each: one DFFRAM128x32 per region (address width 9). Every build up to
#      build 15.
#   1  2 kbyte each: one DFFRAM512x32 per region (address width 11; the 512-word block of
#      of_dffram512), floorplan.tcl's column right of the logic channel. RAM for data
#      2 -> 5 kbyte, 9 kbyte on the chip. The regions (0x80000000, 0x90000000), the rest
#      of the memory map and the boot ROM do not change; a program linked for 512 byte
#      runs unchanged (each region repeats its memory above its size).
set of_expram_2k 1
if {$of_expram_2k ne "0" && $of_expram_2k ne "1"} { error "config.tcl: of_expram_2k is '$of_expram_2k'; 0 or 1" }
switch -- $of_mem {
    prebuilt {
        set dffram_dir [file normalize ../../ip/OL-DFFRAM]
        if {[info exists ::env(DFFRAM_ROOT)]} { set dffram_dir $::env(DFFRAM_ROOT) }
        set dffram_macros {DFFRAM512x32 DFFRAM256x32 DFFRAM128x32}
        set of_mem_aw [expr {$of_expram_2k ? {12 10 11 11} : {12 10 9 9}}]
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
# The memory blocks' orientation (Innovus only; every P&R stage sources this file and calls of_mem_orient_check
# once its design is loaded). The 2 kbyte expansion blocks (DFFRAM512x32 in an expansion region, of_expram_2k 1)
# are MIRRORED about the vertical axis (my): their data-in pins, on the cell's right edge, then face the logic
# channel on the column's left; r0, they face a dead-end channel at the core's right edge, which on build 16's
# placement held the chip's congestion hotspot (590 of 591). Every other block is r0.
# The block's LEF has no SYMMETRY statement, so Innovus allows only r0 (IMPFP-3929), and a LEF read after it cannot
# add one (IMPLF-58); the cell's symmetry is set in the session (xy: the error reference's own advice), in every
# stage, before anything checks or moves a placement.
proc of_mem_orient {cell name} {
    if {$cell eq "DFFRAM512x32" && [string match *expram_* $name]} { return my }
    return r0
}
proc of_mem_orient_check {where} {
    global dffram_macros
    set _bad {}; set _mir 0
    foreach _i [get_db insts -if {.base_cell.name == DFFRAM*}] {
        set _c [get_db $_i .base_cell.name]
        if {[lsearch -exact $dffram_macros $_c] < 0} continue
        set _want [of_mem_orient $_c [get_db $_i .name]]
        if {$_want ne "r0"} {
            incr _mir
            set _bc [get_db $_i .base_cell]
            if {[get_db $_bc .symmetry] ne "xy"} { set_db $_bc .symmetry xy }
        }
        if {[get_db $_i .place_status] ne "unplaced" && [get_db $_i .orient] ne $_want} { lappend _bad "[get_db $_i .name] is [get_db $_i .orient], not $_want" }
    }
    if {[llength $_bad]} { error "$where: memory block orientation: [join $_bad {; }]" }
    puts "$where: memory blocks' orientation as of_mem_orient says ($_mir mirrored; DFFRAM512x32 symmetry [expr {$_mir ? [get_db [get_db base_cells DFFRAM512x32] .symmetry] : {as its LEF}}])"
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
# Six converters (8 Dec, the hardening round): a SECOND sensing peripheral in the
# accelerator subsystem (g_adc2nd.sensor2_wrapper: module adc_apb_wrapper_2nd with
# its own sar_adc_2nd, copies of the first's sources made by
# agriculture_soc_main/Wrapper/mk_2nd.py) with two converters, each on a pad pair of
# its own (converter 0 on pads 22/23, top edge; converter 1 on pads 10/11, right
# edge). The first peripheral and its four macros are untouched by it: adc_instances
# stays the FIRST peripheral's number of converters.
# adc_2nd is THE SWITCH of that feature (OF_HARDEN_ADC2ND): 1 = the second
# peripheral is built, six ADC macros on the chip; 0 = the chip as it was built
# until then (with 0 every script here does what it did, and the file written for
# the RTL is the same byte for byte). OF_ADC2ND (environment, 0 or 1) sets it for a
# build without an edit. With 1 the line `define OF_HARDEN_ADC2ND goes into
# of_mem_config.vh (below), which is what makes the RTL build the second peripheral
# and turn its four pads into analog inputs. A tree whose RTL has no second
# peripheral (no ADC/sar_adc_2nd.v, or a wrapper that does not know the define) is
# built without it whatever this says, with a line in the log.
# adc_macros names the macro of each converter: the first peripheral's 0 to 3, then
# the second's 0 and 1 (always six names here; without the second peripheral the
# list is cut to the first four below). The second peripheral's two are what its RTL
# instantiates (sar_adc_2nd.v, written from mk_2nd.py's KINDS): the names are read
# from that file, so this list follows the RTL, and the last two names here are only
# what is expected (sar_macro_hv; or an improved variant with sar_macro_hv's outline
# and pin places: sar_macro_z, two more control pins samplep and samplez for a
# zero on the input side; sar_macro_g, two more, lift[1:0], for a common-mode lift). OF_ADC_MACRO_4 /
# OF_ADC_MACRO_5 (environment) name the cell outright. The list as resolved is
# printed, and written to ../outputs/of_adc_macros.txt for the scripts after the
# build. floorplan.tcl finds the macros in the netlist and stops if they are not
# these. A mirrored cell (sar_macro_r, sar_macro_hv_r: inputs on the right edge)
# may be named for any instance, as before; the input routes here are drawn for
# inputs on the left edge and stop otherwise.
# adc_periphs: each peripheral's wrapper instance in the accelerator subsystem and
# its number of converters, in order. The UPF names the macros by these (RTL paths:
# .../u_ss_accelerator/<wrapper>/u_adc/u_afe and .../u_adc/g_adc[i].u_afe), and
# floorplan.tcl tells the peripherals apart by them.
# The floorplan puts the second peripheral's macros in a second row, each under one
# of the first's (floorplan.tcl).
set adc_macros {sar_macro sar_macro_hv sar_macro sar_macro_hv sar_macro_hv sar_macro_hv}
set adc_2nd 1
if {[info exists ::env(OF_ADC2ND)]} { set adc_2nd $::env(OF_ADC2ND) }
if {$adc_instances < 1 || $adc_instances > 4} { error "config.tcl: adc_instances is $adc_instances; 1 to 4" }
if {[llength $adc_macros] != 6} { error "config.tcl: adc_macros names [llength $adc_macros] macros; six are expected (the first peripheral's four, the second's two)" }
if {$adc_2nd ne "0" && $adc_2nd ne "1"} { error "config.tcl: adc_2nd is '$adc_2nd'; 0 or 1" }
set _acc [file normalize ../../../../agriculture_soc_main]
if {[info exists ::env(ACCELERATOR_DIR)]} { set _acc $::env(ACCELERATOR_DIR) }
if {$adc_2nd} {
    # does this tree's RTL have the second peripheral? Its ADC source, and the wrapper
    # that acts on the define (../../rtl/openframe_project_wrapper.v: the pads and the
    # subsystem's parameter)
    set _has2 [file exists $_acc/ADC/sar_adc_2nd.v]
    if {$_has2} {
        set _has2 0
        if {[file exists ../../rtl/openframe_project_wrapper.v]} {
            set _f [open ../../rtl/openframe_project_wrapper.v r]; set _has2 [expr {[string first OF_HARDEN_ADC2ND [read $_f]] >= 0}]; close $_f
        }
    }
    if {!$_has2} {
        puts "config.tcl: adc_2nd is 1, but this tree's RTL has no second sensing peripheral (no $_acc/ADC/sar_adc_2nd.v, or no OF_HARDEN_ADC2ND in ../../rtl/openframe_project_wrapper.v): built without it"
        set adc_2nd 0
    } else {
        # the second peripheral's macros as its source instantiates them: the cells of
        # the u_afe instances in file order, the mirrored alternatives (_r) left out;
        # the first two are converters 0 and 1
        set _f [open $_acc/ADC/sar_adc_2nd.v r]; set _txt [read $_f]; close $_f
        set _kinds {}
        foreach {_all _c} [regexp -all -inline -line {^\s*(sar_macro\w*)\s+u_afe\s*\(} $_txt] {
            if {![string match *_r $_c]} { lappend _kinds $_c }
        }
        if {[llength $_kinds] >= 2} {
            foreach _k {4 5} _c [lrange $_kinds 0 1] {
                if {$_c ne [lindex $adc_macros $_k]} { puts "config.tcl: ADC macro $_k is a $_c in ADC/sar_adc_2nd.v ([lindex $adc_macros $_k] expected here): $_c taken" }
                set adc_macros [lreplace $adc_macros $_k $_k $_c]
            }
        } else {
            puts "config.tcl: the macros of ADC/sar_adc_2nd.v were not found by their u_afe lines; adc_macros kept as it is here"
        }
        foreach _k {4 5} {
            if {[info exists ::env(OF_ADC_MACRO_$_k)]} { set adc_macros [lreplace $adc_macros $_k $_k $::env(OF_ADC_MACRO_$_k)] }
        }
    }
}
# (from here on adc_macros is the chip's list: one name per macro, [llength $adc_macros]
# of them, the first peripheral's adc_instances and then the second's two)
set adc_periphs [list sensor_wrapper $adc_instances]
set _second [lrange $adc_macros 4 5]
set adc_macros [lrange $adc_macros 0 [expr {$adc_instances - 1}]]
if {$adc_2nd} { lappend adc_periphs g_adc2nd.sensor2_wrapper 2; lappend adc_macros {*}$_second }
if {$adc_2nd} { puts "config.tcl: [llength $adc_macros] ADC macros: $adc_macros; sensing peripherals $adc_periphs" }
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
if {$adc_2nd} { append _vh "`define OF_HARDEN_ADC2ND\n" }
file mkdir ../outputs
set _old ""
if {[file exists ../outputs/of_mem_config.vh]} { set _f [open ../outputs/of_mem_config.vh r]; set _old [read $_f]; close $_f }
if {$_old ne $_vh} { set _f [open ../outputs/of_mem_config.vh w]; puts -nonewline $_f $_vh; close $_f }
# the ADC macros as resolved above, instance 0 first (for the scripts after the build)
set _old ""
if {[file exists ../outputs/of_adc_macros.txt]} { set _f [open ../outputs/of_adc_macros.txt r]; set _old [read $_f]; close $_f }
if {$_old ne "$adc_macros\n"} { set _f [open ../outputs/of_adc_macros.txt w]; puts $_f $adc_macros; close $_f }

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
    noesd   { set vref_net {analog_noesd_io[15]}; set vref2_net {analog_noesd_io[14]} }
    esd     { set vref_net {analog_io[15]};       set vref2_net {analog_io[14]} }
    default { error "config.tcl: adc_vref_pin is \"$adc_vref_pin\"; noesd or esd" }
}
# A second reference (9 Dec, the next trial build): the second sensing peripheral's two
# macros (instances 4 and 5) take their vref from pad 14, on that pad's pin of the kind
# adc_vref_pin names for pad 15 (esd: analog_io[14]; noesd: analog_noesd_io[14]); the
# first peripheral's four stay on pad 15's pin as before. The two nets are never joined
# on the chip: power_plan.tcl gives the second row its own reference rings (no ring
# links to the row above for that net) and adc_vref2.tcl its own route from pad 14
# (right edge, top-most pad), and both power_plan.tcl and the sign-off check each
# macro's vref by its own net.
# adc_vref2 is THE SWITCH of it: 1 = so; 0 = all six on pad 15's net, as built until
# then (with 0 the flow does what it did, line for line). OF_ADC_VREF2 (environment,
# 0 or 1) sets it for a build. It acts only with the second peripheral (adc_2nd), and
# only on a tree whose wrapper makes pad 14 an analog pad with it (of_wrapper_pad14_analog
# below: the wrapper's own pad line for pad 14 under OF_HARDEN_ADC2ND, comments ignored;
# signoff/adc_macros.py reads it the same way). Without that the pad is the FLASH_PROG
# strap (an input with a pull-down: a reference on it would read high and hold the chip
# in reset), and the tree is built with all six on pad 15, with a line in the log. After
# synthesis signoff/strap_pad_check.py checks the same in the netlist (run_flow.sh stops
# on it): pad 14's input has no load and its configuration is the analog one.
#
# of_wrapper_pad14_analog <wrapper.v>: {1 <why>} if the wrapper configures pad 14 as an
# analog pad whenever OF_HARDEN_ADC2ND is defined, else {0 <why>}. Comments are taken out
# first (// to the end of the line, /* ... */). The lines that hold with the define are
# those outside any `ifdef/`ifndef, in an `ifdef OF_HARDEN_ADC2ND branch, or in the `else
# of an `ifndef OF_HARDEN_ADC2ND (and nested so); a line in the other branch does not
# count, and a pad-14 line under any other condition (or an `elsif) makes the answer no.
# Among the lines that hold there must be exactly one that names pad 14 (a macro whose
# first argument is 14, or any gpio_*[14]), and it must be `OF_GPIO(14, 3'd0, <out>, ,
# <oeb>): mode 0 (analog: input buffer off, no driver) with NOTHING on its input. There is
# no other way to a yes: until 9 Dec the word OF_ADC_VREF2_PAD14 anywhere in the file also
# gave one, and a comment could hold it.
proc of_strip_comments {text} {
    set out {}; set inb 0
    foreach l [split $text \n] {
        set o ""
        while {$l ne ""} {
            if {$inb} {
                set e [string first "*/" $l]
                if {$e < 0} { set l ""; break }
                set l [string range $l [expr {$e + 2}] end]; set inb 0; continue
            }
            set a [string first "//" $l]; set b [string first "/*" $l]
            if {$a < 0 && $b < 0} { append o $l; break }
            if {$b < 0 || ($a >= 0 && $a < $b)} { append o [string range $l 0 [expr {$a - 1}]]; break }
            append o [string range $l 0 [expr {$b - 1}]] " "
            set l [string range $l [expr {$b + 2}] end]; set inb 1
        }
        lappend out $o
    }
    return $out
}
proc of_wrapper_pad14_analog {path} {
    if {![file exists $path]} { return [list 0 "no $path"] }
    set f [open $path r]; set text [read $f]; close $f
    set stack {}; set n 0; set hold {}; set unsure {}
    foreach l [of_strip_comments $text] {
        incr n
        if {[regexp {^\s*`(ifdef|ifndef)\s+(\w+)} $l -> kind name]} { lappend stack [list $kind $name then]; continue }
        if {[regexp {^\s*`elsif\M} $l]} { if {[llength $stack]} { lset stack end 1 "(elsif)" }; continue }
        if {[regexp {^\s*`else\M} $l]} { if {[llength $stack]} { lset stack end 2 else }; continue }
        if {[regexp {^\s*`endif\M} $l]} { set stack [lrange $stack 0 end-1]; continue }
        if {![regexp {`\w+\s*\(\s*14\s*,|\mgpio_\w+\s*\[\s*14\s*\]} $l]} { continue }
        # a line that names pad 14: does it hold when OF_HARDEN_ADC2ND is defined?
        set st hold
        foreach fr $stack {
            lassign $fr kind name br
            if {$name eq "OF_HARDEN_ADC2ND"} {
                if {($kind eq "ifdef") != ($br eq "then")} { set st off; break }
            } else { set st unsure }
        }
        if {$st eq "hold"}   { lappend hold [list $n [string trim $l]] }
        if {$st eq "unsure"} { lappend unsure [list $n [string trim $l]] }
    }
    if {[llength $unsure]} { return [list 0 "pad 14 is named under a condition other than OF_HARDEN_ADC2ND (line [lindex $unsure 0 0]: [lindex $unsure 0 1])"] }
    if {[llength $hold] != 1} {
        set lns {}; foreach h $hold { lappend lns [lindex $h 0] }
        return [list 0 "[llength $hold] lines name pad 14 with OF_HARDEN_ADC2ND defined ([join $lns {, }]); exactly one expected"]
    }
    lassign [lindex $hold 0] ln line
    if {![regexp {^`OF_GPIO\(\s*14\s*,\s*3'd0\s*,[^,]*,\s*,[^,]*\)$} $line]} {
        return [list 0 "pad 14's line with OF_HARDEN_ADC2ND (line $ln: $line) is not `OF_GPIO(14, 3'd0, <out>, , <oeb>): not mode 0 with nothing on its input"]
    }
    return [list 1 "line $ln: $line"]
}
set adc_vref2 1
if {[info exists ::env(OF_ADC_VREF2)]} { set adc_vref2 $::env(OF_ADC_VREF2) }
if {$adc_vref2 ne "0" && $adc_vref2 ne "1"} { error "config.tcl: adc_vref2 is '$adc_vref2'; 0 or 1" }
if {!$adc_2nd} { set adc_vref2 0 }
if {$adc_vref2} {
    lassign [of_wrapper_pad14_analog ../../rtl/openframe_project_wrapper.v] _p14 _why
    if {!$_p14} {
        puts "config.tcl: adc_vref2 is 1, but this tree's wrapper does not make pad 14 an analog pad with the second peripheral ($_why; ../../rtl/openframe_project_wrapper.v): all [llength $adc_macros] ADC macros on $vref_net"
        set adc_vref2 0
    } else {
        puts "config.tcl: pad 14 is an analog pad with the second peripheral (the wrapper's $_why)"
    }
}
# adc_vref_nets: the net of each converter's vref, converter 0 first (the first
# peripheral's adc_instances, then the second's two)
set adc_vref_nets {}
for {set _k 0} {$_k < [llength $adc_macros]} {incr _k} {
    lappend adc_vref_nets [expr {$adc_vref2 && $_k >= $adc_instances ? $vref2_net : $vref_net}]
}
if {$adc_vref2} { puts "config.tcl: two ADC references: macros 0-[expr {$adc_instances - 1}] on $vref_net (pad 15), macros $adc_instances-[expr {[llength $adc_macros] - 1}] on $vref2_net (pad 14)" }
# the same, for the scripts after the build (adc_macros.py vref): one line, converter 0
# first, the names as they are (join: a Tcl list would brace them for their brackets)
set _old ""
if {[file exists ../outputs/of_adc_vref.txt]} { set _f [open ../outputs/of_adc_vref.txt r]; set _old [read $_f]; close $_f }
if {$_old ne "[join $adc_vref_nets { }]\n"} { set _f [open ../outputs/of_adc_vref.txt w]; puts $_f [join $adc_vref_nets { }]; close $_f }
set power_nets  [list vccd1 vccd2 ADC_VREF $vref_net]
if {$adc_vref2} { lappend power_nets $vref2_net }
set ground_nets {vssd1 vssd2}

# sky130_ef_sc_hd.lef: the filler recipe's cells (of_fill_cells below; physical only, no
# Liberty view). It must be in the list when the design is created: added to a loaded
# database (read_physical -add_lefs), add_fillers ignores its cells (IMPSP-5184).
set BASE_LEF      [list ${sky130_digital_dir}/techlef/sky130_fd_sc_hd__nom.tlef ${sky130_digital_dir}/lef/sky130_fd_sc_hd.lef ${sky130_digital_dir}/lef/sky130_ef_sc_hd.lef]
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
        set BASE_LEF [list $_ant_dir/sky130_fd_sc_hd__nom_antenna.tlef ${sky130_digital_dir}/lef/sky130_fd_sc_hd.lef $_ant_dir/sky130_fd_sc_hd__diode_2_antenna.lef ${sky130_digital_dir}/lef/sky130_ef_sc_hd.lef]
        if {$of_mem eq "prebuilt"} {
            set ANTENNA_BLOCK_LEF [list $_ant_dir/[expr {$of_dffram512 eq "release" ? "dffram_antenna_release512.lef" : "dffram_antenna.lef"}]]
        }
    }
    pdk {}
    default { error "config.tcl: OF_ANTENNA_RULES is '$of_antenna_rules'; magic or pdk" }
}
# Filler and decap cells (filler.tcl, and route_drc.tcl's refills after its repairs):
# sky130_ef_sc_hd__decap_40_12 wherever 12 sites are free, the ef family's diffusion-only
# fill_8 / fill_4 in the shorter gaps, plain fill_2 / fill_1 for the last sites. Largest
# first: add_fillers fills each gap from the front of the list. filler.tcl says why.
set of_fill_cells [list sky130_ef_sc_hd__decap_40_12 sky130_ef_sc_hd__fill_8 sky130_ef_sc_hd__fill_4 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_1]
# of_add_fill <prefix> [-fix_drc | other add_fillers options]: the recipe in the core's
# power domain, combining cells so that no single site is left (-fill_gap); with no
# option, -check_drc true (no filler against existing routing)
proc of_add_fill {prefix args} {
    global of_fill_cells
    if {[llength $args] == 0} { set args {-check_drc true} }
    add_fillers -base_cells $of_fill_cells -prefix $prefix -fill_gap -power_domain PD_TOP {*}$args
}
# of_is_fill_cell <master>: a filler or decap master (of this recipe or of an older one),
# which a repair may take out round a cell it moves or adds
proc of_is_fill_cell {c} {
    expr {[string match sky130_fd_sc_hd__fill_* $c] || [string match sky130_fd_sc_hd__decap_* $c] || [string match sky130_ef_sc_hd__decap_* $c] || [string match sky130_ef_sc_hd__fill_* $c]}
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
