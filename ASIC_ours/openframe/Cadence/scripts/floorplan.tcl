### Floorplan for nanosoc in the ChipFoundry OpenFrame wrapper (experiment).
### The die and the pins are the frame's: openframe_project_wrapper is 3166.63 x
### 4766.63 um, its 887 pins sit on the die edge on met3 where the template DEF
### puts them (../inputs/openframe_pins.def, from chipfoundry/openframe_user_project).
### There is no pad ring here: the GPIO cells live in the frame.

source ../scripts/dont_use.tcl

lassign $OF_DIE  _dx1 _dy1 _dx2 _dy2
lassign $OF_CORE _cx1 _cy1 _cx2 _cy2
# die, IO box (= die, no IO ring), core. -no_snap_to_grid keeps the template's
# row origin (40.02, 40.8): 6710 unithd sites by 1722 rows.
create_floorplan -site unithd -no_snap_to_grid -box_size [list $_dx1 $_dy1 $_dx2 $_dy2  $_dx1 $_dy1 $_dx2 $_dy2  $_cx1 $_cy1 $_cx2 $_cy2]
set core_bbox [get_db current_design .core_bbox]
puts "floorplan.tcl: die [get_db current_design .bbox] core $core_bbox, [llength [get_db rows]] rows"

### The frame's pins. The DEF carries only the PINS section; every pin is on its
### own net (the template binds some to the frame's constants), placed and fixed.
read_def ../inputs/openframe_pins.def
set _unplaced {}
foreach _p [get_db ports] { if {[catch {get_db $_p .place_status} _st] || $_st ne "fixed" && $_st ne "placed"} { lappend _unplaced [get_db $_p .name] } }
puts "floorplan.tcl: [llength [get_db ports]] ports, [llength $_unplaced] not placed/fixed: [lrange $_unplaced 0 9]"
if {[llength $_unplaced]} { error "floorplan.tcl: ports without a placement from the template DEF" }

### Outputs to the frame that are constant. Genus leaves "assign gpio_oeb[1] = 1'b0"
### (P1[1] is always an output), and Innovus puts such a port straight on the ground
### net, where nothing would ever route it. The frame provides a constant per pad
### for this, gpio_loopback_zero/one[i] next to the pad's other pins (CF_gpio_config
### uses them for the static pad configuration), so the port goes on that net.
set _n 0
foreach _p [get_db ports -if {.direction == out}] {
    set _nn [get_db $_p .net.name]
    if {[lsearch -exact $ground_nets $_nn] >= 0} { set _lb gpio_loopback_zero
    } elseif {[lsearch -exact $power_nets $_nn] >= 0} { set _lb gpio_loopback_one
    } else { continue }
    set _pn [get_db $_p .name]
    if {![regexp {^gpio_\w+\[(\d+)\]$} $_pn -> _i]} { error "floorplan.tcl: output port $_pn is tied to $_nn and is not a per-pad gpio_* output" }
    set _lbn [get_db [get_db ports "${_lb}\[$_i\]"] .net]
    if {[llength $_lbn] != 1} { error "floorplan.tcl: no net on ${_lb}\[$_i\] for constant output $_pn" }
    disconnect $_p
    connect $_p -net $_lbn
    puts "floorplan.tcl: constant output $_pn moved from $_nn to [get_db $_p .net.name]"
    incr _n
}
puts "floorplan.tcl: $_n constant outputs moved to the frame's loopback constants"

### The frame's power-connection blocks: physical-only instances at the template's
### positions (def/openframe_project_wrapper.def COMPONENTS). Their GDS joins the
### frame's vccd1/vssd1 pins (met3, right edge) to the core ring that power_plan.tcl
### draws at the template's coordinates.
create_inst -inst vccd1_connection -cell vccd1_connection -location {3122.515 4327.51} -orient r0 -physical -status fixed
create_inst -inst vssd1_connection -cell vssd1_connection -location {3122.515 2088.51} -orient r0 -physical -status fixed

### Memory macros (config.tcl, OF_MEM). All unrotated: the DFFRAM LEFs declare no
### symmetry, so Innovus places them in no other orientation, and their supply
### pins are vertical met4 straps that the grid's horizontal met5 stripes cross and
### feed (power_plan.tcl). Every block has a channel on each side that has pins.
### The ADC front end sits in the top right corner, under the top-edge pads chosen
### for its analog signals and its reference (gpio 15/16/17 at x 2982/2473/2216).
### Its supply rail, vccd2/vssd2, is on the frame's left edge only; power_plan.tcl
### brings it across the die.
proc of_mem_insts {} {
    global dffram_macros
    set r {}
    foreach i [get_db insts] { if {[lsearch -exact $dffram_macros [get_db $i .base_cell.name]] >= 0} { lappend r $i } }
    return $r
}
proc of_macro {cell pattern} {
    set m [get_db insts -if ".base_cell.name == $cell && .name == $pattern"]
    if {[llength $m] != 1} { error "floorplan.tcl: expected one $cell matching $pattern, found [llength $m]" }
    return [get_db $m .name]
}
# on the placement grid: site 0.46, row 2.72, from the core origin
proc of_snap {x y} {
    global _cx1 _cy1
    return [list [expr {$_cx1 + round(($x - $_cx1) / 0.46) * 0.46}] [expr {$_cy1 + round(($y - $_cy1) / 2.72) * 2.72}]]
}
proc of_cell_size {cell} {
    lassign [lindex [get_db [get_db base_cells $cell] .bbox] 0] x1 y1 x2 y2
    return [list [expr {$x2 - $x1}] [expr {$y2 - $y1}]]
}
if {$of_mem eq "prebuilt"} {
    # ChipFoundry's pre-hardened blocks: data pins on the right edge, address, clock
    # and control on the bottom edge (the 512 byte block DFFRAM128x32 and the released
    # 2 kbyte block, config.tcl's of_dffram512 release: address and data out on the
    # top edge). Two columns: the instruction memory's two 2 kbyte blocks on
    # the left, the small ones 400 um to the right of their data pins.
    #
    # Which blocks there are is the RTL's choice (../../rtl/sl_sram_dffram.v: each
    # memory is built from blocks or from flip-flops, by its OF_HARDEN_* switches), and
    # this table follows the netlist, not a setting that could disagree with it: every
    # place below is taken by the block named for it if the netlist has that block,
    # ANY subset of them, none included; a place without its block is left to the rows
    # (the flip-flops of that memory need about that area). Every
    # memory block of the netlist must find a place here (checked after the table), and
    # no two may overlap (checked after placing: the data memory's two arrangements
    # share their place).
    #   instruction memory  two 2 kbyte blocks (ram_lo, ram_hi), either, or none
    #   data memory         one 1 kbyte block DFFRAM256x32; or two 512 byte blocks
    #                       (g_1k.u_ram_lo, g_1k.u_ram_hi) side by side where it
    #                       stood, placed as the expansion pair above them is, one row
    #                       lower so that the channel between the two rows (their top
    #                       pins, the expansion pair's bottom pins) is as wide as the
    #                       one the 1 kbyte block left; or none
    #   expansion memories  a 512 byte block each, or none; or a 2 kbyte block each
    #                       (config.tcl's of_expram_2k: DFFRAM512x32 g_2k.u_ram), in a
    #                       column of their own right of the logic channel, built as the
    #                       instruction memory's is: the same 140 um channel between the
    #                       two (the lower block's top pins, the upper one's bottom pins),
    #                       the lower block 100.6 um above the core's bottom edge, the
    #                       upper one's halo 223 um below the second ADC row's keep-out
    #                       box (y 2557); they take the places of the data memory's
    #                       blocks and of the 512 byte pair (a netlist with both stops at
    #                       the overlap check below)
    set col_1 190.0
    set col_2 1789.0
    set col_3 [expr {$col_2 + 551.115 + 110.0}]
    #                 cell          instance            llx      lly
    set _mem_table [list \
        DFFRAM512x32 *imem*ram_lo*      $col_1   1100.0 \
        DFFRAM512x32 *imem*ram_hi*      $col_1   2260.0 \
        DFFRAM256x32 *dmem*             $col_2   1100.0 \
        DFFRAM128x32 *dmem*ram_lo*      $col_2   1072.0 \
        DFFRAM128x32 *dmem*ram_hi*      $col_3   1072.0 \
        DFFRAM128x32 *expram_h*         $col_2   1760.0 \
        DFFRAM128x32 *expram_l*         $col_3   1760.0 \
        DFFRAM512x32 *expram_h*         $col_2   1302.88 \
        DFFRAM512x32 *expram_l*         $col_2   141.44]
    set of_mem_place {}
    set _have {}
    set _absent {}
    foreach {cell pat x y} $_mem_table {
        set _m [get_db insts -if ".base_cell.name == $cell && .name == $pat"]
        if {[llength $_m] > 1} { error "floorplan.tcl: [llength $_m] blocks $cell match $pat; one place is planned" }
        if {[llength $_m] == 1} { lappend of_mem_place $cell $pat $x $y; lappend _have "$cell $pat" } else { lappend _absent "$cell $pat" }
    }
    # a block of the netlist that none of the places is for (said by name; the count
    # check below would only give numbers)
    set _lost {}
    foreach _i [of_mem_insts] {
        set _hit 0
        foreach {cell pat x y} $of_mem_place {
            if {[get_db $_i .base_cell.name] eq $cell && [string match $pat [get_db $_i .name]]} { set _hit 1 }
        }
        if {!$_hit} { lappend _lost "[get_db $_i .base_cell.name] [get_db $_i .name]" }
    }
    if {[llength $_lost]} { error "floorplan.tcl: [llength $_lost] memory block(s) of the netlist have no place in the table: [join $_lost {; }]" }
    puts "floorplan.tcl: memory blocks in the netlist, [llength $_have] of the [expr {[llength $_mem_table] / 4}] places (DFFRAM512x32: the $of_dffram512 block): [join $_have {, }]"
    puts "floorplan.tcl: places without a block (that memory is flip-flops, or in its other arrangement): [join $_absent {, }]"
} else {
    # Blocks from the DFFRAM compiler: address, clock and control pins on the right
    # edge, data in on the bottom edge, data out on the top edge. Three rows from
    # the left, with 250 um between rows for the data buses and 300 um to the right
    # of each block for its address pins; the sizes come from the LEFs.
    lassign [of_cell_size RAM1024] _w4 _h4
    lassign [of_cell_size RAM512]  _w2 _h2
    set _x0 190.0
    set _y1 700.0
    set _y2 [expr {$_y1 + $_h4 + 250.0}]
    set _y3 [expr {$_y2 + $_h2 + 250.0}]
    set of_mem_place [list \
        RAM1024 *imem*      $_x0                          $_y1 \
        RAM512  *dmem*      $_x0                          $_y2 \
        RAM512  *expram_l*  [expr {$_x0 + $_w2 + 300.0}]  $_y2 \
        RAM512  *expram_h*  $_x0                          $_y3]
}
set _n_mem [llength [of_mem_insts]]
if {$_n_mem * 4 != [llength $of_mem_place]} { error "floorplan.tcl: [llength $of_mem_place] placement entries for $_n_mem memory macros" }
foreach {cell pat x y} $of_mem_place {
    set n [of_macro $cell $pat]
    set xy [of_snap $x $y]
    # orientation: config.tcl's of_mem_orient (the 2 kbyte expansion blocks mirrored, my; every other r0)
    set _or [of_mem_orient $cell $n]
    if {$_or ne "r0"} { set_db [get_db base_cells $cell] .symmetry xy }
    place_inst $n $xy $_or -fixed
    lassign [lindex [get_db [get_db insts $n] .bbox] 0] _bx _by _bx2 _by2
    if {abs($_bx - [lindex $xy 0]) > 0.01 || abs($_by - [lindex $xy 1]) > 0.01 || [get_db [get_db insts $n] .place_status] ne "fixed"} {
        error "floorplan.tcl: $n was not placed at $xy (it is at $_bx $_by, [get_db [get_db insts $n] .place_status])"
    }
    if {$_bx < $_cx1 + 100 || $_by < $_cy1 + 100 || $_bx2 > $_cx2 - 100 || $_by2 > $_cy2 - 100} {
        error "floorplan.tcl: $n at $_bx $_by $_bx2 $_by2 is less than 100 um from the core edge"
    }
    create_place_halo -halo_deltas {9.6 9.6 9.6 9.6} -insts $n
    create_route_halo -bottom_layer $bottom_routing_layer -space 4.8 -top_layer $top_routing_layer -insts $n
    # Signals stay off the block. Its LEF obstructs met1 to met4 only over the
    # cell rows: a strip of 4 to 18 um inside each edge is free on every layer,
    # and met4 is free between the supply straps. NanoRoute uses those to reach
    # the pins sideways or as a channel for other nets, and in four builds wires
    # there stayed shorted through every repair pass: met4 over a block; met3
    # along the top of a 512 byte block; met1 along the same strip; met3 along
    # the bottom of a 2 kbyte block.
    create_route_blockage -layers met4 -rects [list [list $_bx $_by $_bx2 $_by2]] -except_pg_nets
    if {[string match "DFFRAM*x32" $cell]} {
        # The pre-hardened blocks' pins are 4 um stubs on the edges: met2 on the
        # bottom (and on the top of the blocks that have pins there: the 512 byte
        # block and the released 2 kbyte block), met3 on the right. So
        # no signal on met1 anywhere over the block; met3 only in the 4.5 um at
        # the right edge; met2 only in the 4.5 um at the bottom edge (and at the
        # top of a block with pins there). The pins are then reached from outside.
        # Read from the block's LEF, not assumed: every shape of every signal pin
        # must lie in one of those strips, or the blockages below would shut the pin
        # in (the two hardenings of DFFRAM512x32 differ exactly in this).
        set _m2top $_by2
        set _npin 0
        set _pg [get_db [get_db insts $n] .base_cell.pg_base_pins.base_name]
        foreach _bp [get_db [get_db insts $n] .base_cell.base_pins] {
            if {[lsearch -exact $_pg [get_db $_bp .base_name]] >= 0} continue   ;# (the supply straps: power_plan.tcl)
            foreach _ls [get_db $_bp .physical_pins.layer_shapes] {
                set _ly [get_db $_ls .layer.name]
                foreach _r [get_db $_ls .shapes.rect] {
                    lassign $_r _p1 _q1 _p2 _q2
                    set _w [expr {$_bx2 - $_bx}]; set _h [expr {$_by2 - $_by}]
                    if {$_ly eq "met2" && $_q1 >= -0.001 && $_q2 <= 4.5} {
                    } elseif {$_ly eq "met2" && $_q1 >= $_h - 4.5 && $_q2 <= $_h + 0.001} { set _m2top [expr {$_by2 - 4.5}]
                    } elseif {$_ly eq "met3" && $_p1 >= $_w - 4.5 && $_p2 <= $_w + 0.001} {
                    } else { error "floorplan.tcl: $cell pin [get_db $_bp .base_name] has a shape on $_ly at $_r: not met2 within 4.5 um of the bottom or top edge, nor met3 within 4.5 um of the right edge" }
                    incr _npin
                }
            }
        }
        if {$_npin == 0} { error "floorplan.tcl: no signal pin shapes found for $cell" }
        create_route_blockage -layers met1 -rects [list [list $_bx $_by $_bx2 $_by2]] -except_pg_nets
        # (the met3 pin strip on the cell's right edge: on the instance's left edge when it is mirrored)
        if {$_or eq "my"} {
            create_route_blockage -layers met3 -rects [list [list [expr {$_bx + 4.5}] $_by $_bx2 $_by2]] -except_pg_nets
        } else {
            create_route_blockage -layers met3 -rects [list [list $_bx $_by [expr {$_bx2 - 4.5}] $_by2]] -except_pg_nets
        }
        create_route_blockage -layers met2 -rects [list [list $_bx [expr {$_by + 4.5}] $_bx2 $_m2top]] -except_pg_nets
        puts "floorplan.tcl: $cell $n: $_npin signal pin shapes, all in the edge strips; met2 [expr {$_m2top < $_by2 ? {open at the bottom and the top edge} : {open at the bottom edge only}}]"
    }
    puts "floorplan.tcl: $cell $n at [get_db [get_db insts $n] .bbox][expr {$_or ne "r0" ? " $_or" : ""}]"
}
# no two memory blocks overlap, halos included (two arrangements of one memory in the
# netlist at once, or a place that a block of another size does not fit)
set _mems [of_mem_insts]
for {set _i 0} {$_i < [llength $_mems]} {incr _i} {
    lassign [lindex [get_db [lindex $_mems $_i] .place_halo_bbox] 0] _a1 _b1 _a2 _b2
    for {set _j [expr {$_i + 1}]} {$_j < [llength $_mems]} {incr _j} {
        lassign [lindex [get_db [lindex $_mems $_j] .place_halo_bbox] 0] _c1 _d1 _c2 _d2
        if {$_a1 < $_c2 && $_a2 > $_c1 && $_b1 < $_d2 && $_b2 > $_d1} {
            error "floorplan.tcl: memory blocks [get_db [lindex $_mems $_i] .name] and [get_db [lindex $_mems $_j] .name] overlap (halos [list $_a1 $_b1 $_a2 $_b2] and [list $_c1 $_d1 $_c2 $_d2])"
        }
    }
}
puts "floorplan.tcl: [llength $_mems] memory blocks placed, no two overlapping"
of_mem_orient_check floorplan.tcl

### Flip-flop memories (../../rtl/sl_sram_dffram.v's OF_HARDEN_*_FF switches). A memory,
### or a part of one, built from flip-flops has its array as standard cells inside the
### memory's wrapper (instance u_ff* of sl_sram: ..._u_sram_g_*.u_ff* in the flattened
### netlist) and no block in the place planned above. The placer is free to put those
### cells anywhere: a 1 kbyte array alone it put where the block had stood (build 9);
### with every memory an array (a stand-in, 8 Dec) it spread the 4 kbyte one over the
### lower half of the core, ran 1,450 cells of another under an ADC macro's rings, whose
### rows have rails without via stacks, and centred a third where the second ADC row
### stands. OF_FF_GUIDES says what the placer is told about each array:
###   0       nothing (the script prints the array's cell count and area)
###   guide   (or 1) a SOFT guide, an Innovus group of type guide, over the planned
###           places of its memory that hold no block: its cells are preferred inside,
###           may overflow, and other cells may come in. It promises nothing.
###   region  a HARD region, a group of type region, over the same places less the
###           keep-out round the ADC macros (the end of this file, where the macros
###           are placed): every cell of the array MUST lie inside; other cells are
###           not affected, the converters' own logic included. An array whose
###           memory has a block in every place (a flip-flop window beside the
###           blocks) gets the whole core less the keep-out and the blocks.
### preplace.tcl caps the placer's local density at 0.4; the real arrays fill their
### places to 35-37 % (0.923 mm2 for the 4 kbyte memory by synthesis), so they fit.
### OF_FF_GUIDES_MIN: fewer array cells than this are left alone (guide only; a region
### holds every array, however small).
set OF_FF_GUIDES 0
set OF_FF_GUIDES_MIN 1000
set _ff_mode [expr {$OF_FF_GUIDES eq "1" ? "guide" : $OF_FF_GUIDES}]
if {[lsearch -exact {0 guide region} $_ff_mode] < 0} { error "floorplan.tcl: OF_FF_GUIDES is '$OF_FF_GUIDES'; 0, guide (or 1) or region" }
set _ff_regions {}
if {$of_mem eq "prebuilt"} {
    #         memory    its array's cells              the places it may take
    set _ff_table [list \
        imem     *region_imem_0*u_sram_g_*.u_ff*   [list [list $col_1 1100.0 [expr {$col_1 + 1200.0}] 2250.0] [list $col_1 2250.0 [expr {$col_1 + 1200.0}] 3300.0]] \
        dmem     *region_dmem_0*u_sram_g_*.u_ff*   [list [list $col_2 1072.0 [expr {$col_2 + 606.0}] 1634.0] [list [expr {$col_2 + 606.0}] 1072.0 [expr {$col_3 + 552.0}] 1634.0]] \
        expram_h *region_expram_h*u_sram_g_*.u_ff* [list [list $col_2 1760.0 [expr {$col_2 + 552.0}] 2322.0]] \
        expram_l *region_expram_l*u_sram_g_*.u_ff* [list [list $col_3 1760.0 [expr {$col_3 + 552.0}] 2322.0]]]
    foreach {_mem _pat _places} $_ff_table {
        set _cells [get_db insts -if ".name == $_pat"]
        if {[llength $_cells] == 0} continue
        set _area 0.0
        foreach _a [get_db $_cells .area] { set _area [expr {$_area + $_a}] }
        # the places of this memory that no block (halo included) stands in
        set _free {}
        set _farea 0.0
        foreach _r $_places {
            lassign $_r _p1 _q1 _p2 _q2
            set _taken 0
            foreach _m [of_mem_insts] {
                lassign [lindex [get_db $_m .place_halo_bbox] 0] _c1 _d1 _c2 _d2
                if {$_p1 < $_c2 && $_p2 > $_c1 && $_q1 < $_d2 && $_q2 > $_d1} { set _taken 1 }
            }
            if {!$_taken} { lappend _free $_r; set _farea [expr {$_farea + ($_p2 - $_p1) * ($_q2 - $_q1)}] }
        }
        set _what "no guide"
        if {$_ff_mode eq "0"} { set _what "no guide (OF_FF_GUIDES 0)"
        } elseif {$_ff_mode eq "region"} {
            # made at the end of this file, when the ADC macros stand
            lappend _ff_regions [list $_mem $_cells $_free $_area]
            set _what "a region follows (OF_FF_GUIDES region)"
        } elseif {[llength $_cells] < $OF_FF_GUIDES_MIN} { set _what "no guide (fewer than $OF_FF_GUIDES_MIN cells)"
        } elseif {[llength $_free] == 0} { set _what "no guide (a block stands in every place of this memory)"
        } else {
            create_group -name ffmem_$_mem -type guide -rects $_free
            update_group -name ffmem_$_mem -add -objs [get_db $_cells .name]
            set _what [format "soft guide ffmem_%s over %s (%.3f mm2: %.0f %% of it if all inside)" $_mem $_free [expr {$_farea / 1e6}] [expr {100.0 * $_area / $_farea}]]
        }
        puts [format "floorplan.tcl: flip-flop memory %s: %d cells, %.3f mm2; %s" $_mem [llength $_cells] [expr {$_area / 1e6}] $_what]
    }
}

# The ADC macros. They are found in the netlist by their cell (config.tcl's
# adc_macro_set) and grouped by the sar_adc instance they belong to, which is the
# macro's name less its last part: <sar_adc>u_afe is that sar_adc's converter 0,
# <sar_adc>g_adc[i].u_afe its converter i (<sar_adc> ends in / where synthesis kept
# the level, in _ where it flattened it). One sar_adc per sensing peripheral: the
# first peripheral (.../sensor_wrapper/u_adc) has four converters; with six
# converters (8 Dec) a second peripheral in the accelerator subsystem
# (.../g_adc2nd.sensor2_wrapper/u_adc) has two more.
# config.tcl's adc_periphs names the peripherals' wrapper instances in order with
# their numbers of converters; the groups found here have to be those. The macros
# are then numbered through, the first peripheral's first: adc_insts and adc_names
# list them by that number k (k = 0 to 3 the first peripheral's converters 0 to 3,
# as before; 4 and 5 the second's 0 and 1), adc_periph_of(k) and adc_conv_of(k) say
# which peripheral and converter k is. sar_afe_inst and sar_afe_name stay k = 0's.
array unset _adc_grp
foreach _i [get_db insts -if ".base_cell.name == [join $adc_macro_set { || .base_cell.name == }]"] {
    set _n [get_db $_i .name]
    if {[regexp {^(.*)g_adc\[([0-9]+)\]\.u_afe$} $_n -> _pfx _k]} {
        if {$_k == 0} { error "floorplan.tcl: ADC macro $_n: g_adc\[0\]" }
    } elseif {[regexp {^(.*[/_])u_afe$} $_n -> _pfx]} {
        set _k 0
    } else {
        error "floorplan.tcl: ADC macro $_n is not <sar_adc>/u_afe or <sar_adc>/g_adc\[i\].u_afe"
    }
    if {[info exists _adc_grp($_pfx,$_k)]} { error "floorplan.tcl: two ADC macros are converter $_k of $_pfx" }
    set _adc_grp($_pfx,$_k) $_i
    lappend _adc_grp(of,$_pfx) $_k
}
# each sar_adc found, by the wrapper instance its name ends with (the longest of
# config.tcl's names that fits: <wrapper>/u_adc/ or, flattened, <wrapper>_u_adc/;
# the second peripheral's is g_adc2nd.sensor2_wrapper, a generate block's instance)
array unset _adc_pfx_of
foreach _key [array names _adc_grp of,*] {
    set _pfx [string range $_key 3 end]
    set _best ""
    foreach {_w _nw} $adc_periphs {
        set _wre [regsub -all {[^A-Za-z0-9_]} $_w {\\&}]
        if {[regexp "(^|\[/_.\])${_wre}\[/_\]u_adc\[/_\]\$" $_pfx] && [string length $_w] > [string length $_best]} { set _best $_w }
    }
    if {$_best eq ""} { error "floorplan.tcl: the ADC macros under $_pfx ([llength $_adc_grp($_key)]) belong to none of the sensing peripherals config.tcl's adc_periphs names ($adc_periphs)" }
    if {[info exists _adc_pfx_of($_best)]} { error "floorplan.tcl: two sar_adc instances fit the wrapper name $_best: $_adc_pfx_of($_best) and $_pfx" }
    set _adc_pfx_of($_best) $_pfx
}
set adc_insts {}
set adc_sar_pfx {}   ;# each sar_adc's name as its cells' names begin (the converters' own logic)
array unset adc_periph_of
array unset adc_conv_of
set _p 0
foreach {_w _nw} $adc_periphs {
    if {![info exists _adc_pfx_of($_w)]} { error "floorplan.tcl: no ADC macro of the sensing peripheral $_w in the netlist (found: [array get _adc_pfx_of]); config.tcl's adc_2nd ($adc_2nd) and what the RTL built must agree" }
    set _pfx $_adc_pfx_of($_w)
    lappend adc_sar_pfx $_pfx
    if {[llength $_adc_grp(of,$_pfx)] != $_nw} { error "floorplan.tcl: [llength $_adc_grp(of,$_pfx)] ADC macros under $_pfx, config.tcl's adc_periphs says $_nw" }
    for {set _c 0} {$_c < $_nw} {incr _c} {
        if {![info exists _adc_grp($_pfx,$_c)]} { error "floorplan.tcl: no ADC macro of converter $_c under $_pfx" }
        set _k [llength $adc_insts]
        set _cell [get_db $_adc_grp($_pfx,$_c) .base_cell.name]
        if {$_cell ne [lindex $adc_macros $_k]} { error "floorplan.tcl: ADC macro $_k (peripheral $_w, converter $_c) is a $_cell, config.tcl's adc_macros says [lindex $adc_macros $_k]" }
        lappend adc_insts $_adc_grp($_pfx,$_c)
        set adc_periph_of($_k) $_p
        set adc_conv_of($_k) $_c
    }
    incr _p
}
if {[llength $adc_insts] != [llength $adc_macros]} { error "floorplan.tcl: [llength $adc_insts] ADC macros, config.tcl has [llength $adc_macros]" }
set adc_n_macros [llength $adc_insts]
array unset _adc_grp
array unset _adc_pfx_of
set adc_names [get_db $adc_insts .name]
set sar_afe_inst [lindex $adc_insts 0]
set sar_afe_name [lindex $adc_names 0]
# Instance 0 at the top right: well above the memory blocks, and pad 15's reference
# pins (analog_io[15] x 2982.12, analog_noesd_io[15] x 2972.92) are above the
# macro's right-hand side; power_plan.tcl brings the reference down in the met4 band
# beside them (band 72, x 2953.25-2973.25) onto the reference ring.
# power_plan.tcl draws three 20 um rings round each macro, the outermost reaching
# 71.6 um from it.
# The other instances stand in a row to its left (the user's floorplan, 6 Dec):
#   - top edges aligned at y ADC_TOP (4129.32, the old macro's top): a taller macro
#     grows down, and every ring's top side stays where the feeders, the reference
#     trunk and the input trunks above expect it;
#   - each one's rings ADC_GAP or more from the rings of the one to its right: room
#     for the routing between them (the digital pins are on a macro's right edge,
#     its analog inputs on its left), and no two macros abut (their facing edge pins
#     would touch: the two-macro LVS, analog/cadence/pv/README.md);
#   - each one's x a whole number of grid pitches (40 um) from instance 0's, so the
#     power grid's free bands fall at the same place relative to every macro and
#     power_plan.tcl's bands for instance 0 carry over.
# Instance 0's x (the macros on the core, 293.795 x 569.32 um, 8 Dec): 2701.12. The
# limits, for this macro's outline and supply straps (vssa, vdda, vref from each edge
# inward: right-hand straps at x + 269.27 to x + 285.27):
#   - its outer ring 30 um or more inside the core's right edge (3126.62): x <= 2731.2;
#   - the vccd2 drop (power_plan.tcl, met4 band 64 x 2633.25-2653.25) starts on the
#     vccd2 ring's left side (x - 71.6 to x - 51.6) and overlaps it by 10 um or more:
#     2694.85 to 2704.85;
#   - the vssd2 drop (band 65, x 2673.25-2693.25) 2 um or more left of the macro:
#     x >= 2695.25;
#   - the reference's feeder (band 72, to x 2973.25) 0.9 um or more short of the
#     macro's right-hand vdda strap's block wire (x + 275.27), a wire of another net
#     it runs beside: x >= 2698.88.
# So 2698.88 to 2704.85; 2701.12 is 36 um left of the old macro's place (power_plan.tcl
# derives the drop bands from it).
# The others (ADC_X_SKIP): each at the nearest whole number of grid pitches that
# leaves ADC_GAP between its rings and its right-hand neighbour's (600 um for this
# macro), except that the gap left of instance 1 is widened by ADC_X_SKIP pitches
# where that leaves the memory-free channel between the instruction memory's column
# (to x 1398.74 with its halo) and the other blocks' column (from x 1779.34) open:
# power_plan.tcl's second vssd2 riser pair runs up that channel from the pad's height
# (met4 bands 40 and 41, x 1673.25-1733.25), and with 600 um everywhere the rings of
# instance 2 would cover it. The row: x 2701.12, 2101.12, 1301.12, 701.12; rings
# y 3488.40-4200.92, gaps between the rings 163, 363 and 163 um.
set ADC_X_SKIP {0 0 5 0}       ;# extra 40 um pitches left of instance k's right-hand neighbour
# The vccd2/vssd2 wires come down onto each ring's top left corner in the grid's
# free met4 bands (instance 0: bands 64 and 65); power_plan.tcl stops if a macro is
# moved and they no longer fit.
# The halo is 9.6 um, less than the ring: cells may be placed under the ring, where
# the grid's met4 stripes are blocked and the rails have no via stack (for up to
# 464 um in the rows directly above and below each macro).
#
# A second row (8 Dec, six converters). The row above has no room for a fifth macro
# with its rings (437 um) and its input stems' band (24 um): beside the four it has
# 416 um on the left (between the vssd2 risers of the left margin, to x 175.25, and
# instance 3's stems, from x 593.25), 125 um between instances 3 and 2 and between 1
# and 0, and 256 um between 2 and 1 (363 um less the vssd2 risers of bands 40/41 and
# instance 1's stems); making room would move instances 1 to 3 and their routes. So
# the second peripheral's macros stand BELOW one of the row (adc_above(k) = j, set
# below from ADC_BELOW_OF: instance k under instance j), at the same x (the grid's
# bands then stand to it as they do to j), its top ADC_ROW_DROP lower. ADC_ROW_DROP
# is a whole number of the grid's met5
# pitches (40 um) and leaves, between the upper macro's rings and the lower one's, a
# free met5 band 20 um from both for the lower macro's input trunk (800 um: rings
# y 2688.40-3400.92 under 3488.40-4200.92, band 84 at y 3438.43-3458.43;
# adc_inputs.tcl finds the band and stops if there is none). power_plan.tcl joins the
# lower macro's three rings to the upper one's by extending the rings' met4 sides
# across the gap, which is why the two must have the same width; the grid's met4
# stripes are kept out of the gap. Below instances 1 and 0 the core is free of memory
# blocks from y 2331 up (checked below against whatever blocks are placed).
set ADC_BELOW_OF {top 1 right 0}   ;# a second-row macro whose pads are on this edge stands under this instance
set ADC_ROW_DROP 800.0
set sar_afe_x 2701.12
set ADC_TOP   4129.32
set ADC_RING_EXT 71.6          ;# power_plan.tcl's three 20 um rings, 4.8 apart, 2 um off
set ADC_GAP      150.0         ;# least space between two instances' outer rings
# Flip-flop memory arrays keep this far (um) from an ADC macro's edge; 0: no keep-out.
# The macro has no guard ring and no deep n-well (its substrate is the chip's), its
# circuit is 29 um inside its right edge, and the chip that was signed off without any
# flip-flop memory had no clocked cell but the converters' own logic within 200 um of
# a macro: an array may come no nearer than that. The boxes (adc_ff_keepout, below)
# are for whatever holds the arrays in place; postplace.tcl checks the distance itself
# after placement, in every build.
set ADC_FF_KEEPOUT 200.0
# ADC_KEEPOUT_CLOCKED 1 closes the same boxes to EVERY clocked standard cell
# (flip-flop, latch, clock gate) that is not the converters' own logic (the cells under
# a sar_adc level: sarlogic, the dividers, the comparator clock gates, which must
# stand at the macros). Left to itself the placer puts the sensing peripherals'
# registers and result FIFO round a second row of macros (8 Dec, six macros: 791
# flip-flops within 100 um of macro 4, the FIFO 14 um from it; the chip with one row
# had none but the converters' own within 200 um). The tool is a group of type region
# for each power domain, holding those cells, its rectangles the core less the boxes:
# a member must be placed inside them; combinational logic, buffers and the
# converters' own logic are not touched. Cells that another group holds already (a
# flip-flop memory's guide or region) are left to it. ON: measured through placement,
# clock tree, optimisation and hold repair on the six-macro chip's netlist, it leaves
# no flip-flop but the converters' own within 200 um of a macro and costs about 6 % of
# wire, with every timing figure within a few tenths of a nanosecond of the chip
# without it; routing and sign-off with it are the next build's to show. Env
# OF_ADC_KEEPOUT_CLOCKED=0 turns it off for a build without a change here. Either way
# postplace.tcl counts the clocked cells near each macro after placement.
set ADC_KEEPOUT_CLOCKED 1
if {[info exists ::env(OF_ADC_KEEPOUT_CLOCKED)]} { set ADC_KEEPOUT_CLOCKED $::env(OF_ADC_KEEPOUT_CLOCKED) }
# ADC_ROW2_CELL_HALO (9 Dec, the project lead): the placement halo, in um on each of the
# four sides, of the SECOND ROW's macros (the second peripheral's two: the instances that
# stand under one of the row, adc_above below). NO standard cell of any kind stands in it:
# not the converters' own logic, nor combinational logic, buffers, clock buffers, tie
# cells, well taps or fillers (every stage after this one keeps out of a place halo: the
# placer, add_well_taps (preplace.tcl), add_tieoffs, the clock tree, the optimisers and
# the filler and fill steps). The first row keeps 9.6 um, the route halo stays as it is
# for both. With 9.6 on the earlier build's routed layout 32 and 89 logic cells and 10
# and 6 clock-buffer cells stood within 50 um of the two macros, the converters' own
# flip-flops from 48 um. Env OF_ADC_ROW2_CELL_HALO overrides it; 0 (or anything below
# 9.6) or 9.6 gives the second row the first row's 9.6 um, the layout before this
# variable. postplace.tcl checks after placement that no cell stands inside the halo's
# box of a second-row macro (adc_row2_halo_check, below).
# DEFAULT 9.6 (10 Dec, the project lead: no wider halo in the final build): the same placement halo as the
# first row, i.e. the layout as it was before the switch existed. The placement trials of 9 Dec on one
# netlist: 9.6 reproduces the build without the switch exactly; 30 um costs +0.5 % wire and a congestion
# hotspot about twice as high, 50 um +1.3 % and about three times; neither was shown to buy a code.
set ADC_ROW2_CELL_HALO 9.6
if {[info exists ::env(OF_ADC_ROW2_CELL_HALO)]} { set ADC_ROW2_CELL_HALO $::env(OF_ADC_ROW2_CELL_HALO) }
if {![string is double -strict $ADC_ROW2_CELL_HALO]} { error "floorplan.tcl: ADC_ROW2_CELL_HALO is '$ADC_ROW2_CELL_HALO', not a number of um" }
if {$ADC_ROW2_CELL_HALO < 9.6} { set ADC_ROW2_CELL_HALO 9.6 }
proc adc_cell_size {inst} {
    lassign [lindex [get_db $inst .base_cell.bbox] 0] x1 y1 x2 y2
    return [list [expr {$x2 - $x1}] [expr {$y2 - $y1}]]
}
# the macros on the core call their inputs vp/vn, the old sar_afe vinp/vinn
proc adc_vin_pins {inst} {
    if {[llength [get_db $inst .pins */vp]] == 1} { return {vp vn} }
    return {vinp vinn}
}
# The second row: every macro that is not of the first peripheral. Which of the row's
# macros it stands under goes by the edge its own input pads are on (ADC_BELOW_OF),
# read from the netlist: its first input's net is a pad's analog_io port, whose pin
# is met2 on the top edge or met3 on the right edge. So the macro fed from pads 10/11
# (right edge) stands under instance 0, beside those pads, and the one fed from pads
# 22/23 (top edge) under instance 1, whichever converter of the second peripheral
# the RTL gives which pair.
array unset adc_above
lassign [lindex [get_db current_design .bbox] 0] _fx1 _fy1 _fx2 _fy2
for {set _k 0} {$_k < $adc_n_macros} {incr _k} {
    if {$adc_periph_of($_k) == 0} continue
    set _inst [lindex $adc_insts $_k]
    set _net [get_db [get_db $_inst .pins */[lindex [adc_vin_pins $_inst] 0]] .net.name]
    set _port [get_db ports $_net]
    if {[llength $_port] != 1} { error "floorplan.tcl: ADC macro $_k's input net $_net is not a port's own net" }
    set _edge ""
    foreach _ls [get_db $_port .physical_pins.layer_shapes] {
        lassign [lindex [get_db $_ls .shapes.rect] 0] _qx1 _qy1 _qx2 _qy2
        if {[get_db $_ls .layer.name] eq "met2" && $_qy1 >= $_fy2 - 1.0} { set _edge top }
        if {[get_db $_ls .layer.name] eq "met3" && $_qx1 >= $_fx2 - 1.0} { set _edge right }
    }
    if {![dict exists $ADC_BELOW_OF $_edge]} { error "floorplan.tcl: ADC macro $_k's input $_net has no pin on the top or the right edge: no place for it in the second row" }
    set _j [dict get $ADC_BELOW_OF $_edge]
    foreach _q [array names adc_above] { if {$adc_above($_q) == $_j} { error "floorplan.tcl: ADC macros $_q and $_k would both stand under instance $_j (their pads are both on the $_edge edge)" } }
    if {$_j >= $adc_n_macros || $adc_periph_of($_j) != 0} { error "floorplan.tcl: ADC_BELOW_OF puts macro $_k under instance $_j, which is not of the first peripheral" }
    set adc_above($_k) $_j
}
set _x $sar_afe_x
set _adc_x {}
for {set _k 0} {$_k < $adc_n_macros} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    set _name [lindex $adc_names $_k]
    lassign [adc_cell_size $_inst] _w _h
    set _top $ADC_TOP
    if {[info exists adc_above($_k)]} {
        # under instance adc_above(k): its x, the top ADC_ROW_DROP lower
        set _j $adc_above($_k)
        set _kx [lindex $_adc_x $_j]
        set _top [expr {$ADC_TOP - $ADC_ROW_DROP}]
        if {abs($ADC_ROW_DROP / 40.0 - round($ADC_ROW_DROP / 40.0)) > 1e-6} { error "floorplan.tcl: ADC_ROW_DROP ($ADC_ROW_DROP) is not a whole number of 40 um pitches" }
        lassign [adc_cell_size [lindex $adc_insts $_j]] _wj _hj
        if {abs($_w - $_wj) > 0.001} { error "floorplan.tcl: ADC instance $_k ([get_db $_inst .base_cell.name], $_w um wide) stands under instance $_j ($_wj um wide): the two must have the same width (their rings' sides are joined)" }
        if {$_top + $ADC_RING_EXT > $ADC_TOP - $_hj - $ADC_RING_EXT - 60.0} { error "floorplan.tcl: ADC instance $_k's rings (top [expr {$_top + $ADC_RING_EXT}]) leave less than 60 um to instance $_j's (bottom [expr {$ADC_TOP - $_hj - $ADC_RING_EXT}]): no room for its input trunk" }
    } else {
        if {$_k > 0} {
            # right of the previous one's left ring, ADC_GAP, this one's ring, this one
            set _want [expr {$_x - $ADC_RING_EXT - $ADC_GAP - $ADC_RING_EXT - $_w}]
            set _x [expr {$sar_afe_x - 40.0 * ceil(($sar_afe_x - $_want) / 40.0 - 1e-6)}]
            set _skip [expr {$_k < [llength $ADC_X_SKIP] ? [lindex $ADC_X_SKIP $_k] : 0}]
            set _x [expr {$_x - 40.0 * $_skip}]
        }
        set _kx $_x
    }
    lappend _adc_x $_kx
    set _y [expr {$_top - $_h}]
    place_inst $_name [list $_kx $_y] r0 -fixed
    # the placement halo: 9.6 um, or ADC_ROW2_CELL_HALO for a second-row macro (above)
    set _halo [expr {[info exists adc_above($_k)] ? $ADC_ROW2_CELL_HALO : 9.6}]
    create_place_halo -insts $_name -halo_deltas [list $_halo $_halo $_halo $_halo]
    puts "floorplan.tcl: ADC instance $_k: placement halo $_halo um on each side[expr {[info exists adc_above($_k)] ? " (second row: ADC_ROW2_CELL_HALO; no standard cell of any kind within it)" : " (first row)"}], place_halo_bbox [get_db [get_db insts $_name] .place_halo_bbox]"
    create_route_halo -insts $_name -space 4.8 -bottom_layer met1 -top_layer met4
    # the rings must stay inside the core and clear of the memory blocks' halos
    set _rb [list [expr {$_kx - $ADC_RING_EXT}] [expr {$_y - $ADC_RING_EXT}] [expr {$_kx + $_w + $ADC_RING_EXT}] [expr {$_top + $ADC_RING_EXT}]]
    lassign $_rb _r1 _s1 _r2 _s2
    lassign $OF_CORE _c1 _d1 _c2 _d2
    if {$_r1 < $_c1 + 30.0 || $_r2 > $_c2 - 30.0 || $_s1 < $_d1 || $_s2 > $_d2 - 400.0} {
        error "floorplan.tcl: ADC instance $_k's rings ($_rb) leave the core ($OF_CORE), or come within 400 um of its top (the feeders run there)"
    }
    foreach _m [of_mem_insts] {
        lassign [lindex [get_db $_m .place_halo_bbox] 0] _m1 _n1 _m2 _n2
        if {$_r1 < $_m2 && $_r2 > $_m1 && $_s1 < $_n2 && $_s2 > $_n1} {
            error "floorplan.tcl: ADC instance $_k's rings ($_rb) overlap memory block [get_db $_m .name] ([list $_m1 $_n1 $_m2 $_n2])"
        }
    }
    puts "floorplan.tcl: ADC instance $_k: [get_db $_inst .base_cell.name] $_name at [get_db $_inst .bbox], rings to $_rb[expr {[info exists adc_above($_k)] ? ", under instance $adc_above($_k) (peripheral $adc_periph_of($_k), converter $adc_conv_of($_k))" : ""}]"
    # The ring's sides are met4, 2 um from the macro, and its top and bottom met5: a
    # signal pin of the macro gets out underneath, on met3 or lower (in the present LEF
    # all 32 are met3, on the left and right edges). One with shapes on met4 or met5
    # only would be shut in.
    foreach _bp [get_db $_inst .base_cell.base_pins] {
        set _low 0
        foreach _ly [get_db $_bp .physical_pins.layer_shapes.layer.name] {
            if {$_ly ne "met4" && $_ly ne "met5"} { set _low 1 }
        }
        if {!$_low} { error "floorplan.tcl: ADC instance $_k's signal pin [get_db $_bp .base_name] has no shape below met4; the block ring would shut it in" }
    }
}

# The keep-out boxes of ADC_FF_KEEPOUT: one for each row of macros (the macros whose
# y ranges overlap, in one box, so that no slot between two of a row stays open),
# grown by the distance and cut at the core.
set adc_ff_keepout {}
if {$ADC_FF_KEEPOUT > 0} {
    set _rows {}
    foreach _inst $adc_insts {
        lassign [lindex [get_db $_inst .bbox] 0] _a1 _b1 _a2 _b2
        set _hit -1
        for {set _r 0} {$_r < [llength $_rows]} {incr _r} { lassign [lindex $_rows $_r] _p1 _q1 _p2 _q2; if {$_b1 < $_q2 && $_b2 > $_q1} { set _hit $_r } }
        if {$_hit < 0} { lappend _rows [list $_a1 $_b1 $_a2 $_b2] } else {
            lassign [lindex $_rows $_hit] _p1 _q1 _p2 _q2
            lset _rows $_hit [list [expr {min($_p1, $_a1)}] [expr {min($_q1, $_b1)}] [expr {max($_p2, $_a2)}] [expr {max($_q2, $_b2)}]]
        }
    }
    lassign $OF_CORE _c1 _d1 _c2 _d2
    foreach _row $_rows {
        lassign $_row _p1 _q1 _p2 _q2
        lappend adc_ff_keepout [list [expr {max($_c1, $_p1 - $ADC_FF_KEEPOUT)}] [expr {max($_d1, $_q1 - $ADC_FF_KEEPOUT)}] [expr {min($_c2, $_p2 + $ADC_FF_KEEPOUT)}] [expr {min($_d2, $_q2 + $ADC_FF_KEEPOUT)}]]
    }
}
puts "floorplan.tcl: flip-flop memory arrays keep $ADC_FF_KEEPOUT um from an ADC macro's edge: [llength $adc_ff_keepout] row box(es) $adc_ff_keepout"

### ADC keep-out procs: begin
# (procs, so that nothing here depends on, or disturbs, the names the flow's scripts use)
# adc_is_own: a cell of the converters' own logic (its name begins with a sar_adc's)
proc adc_is_own {name} {
    global adc_sar_pfx
    foreach p $adc_sar_pfx { if {[string first $p $name] == 0} { return 1 } }
    return 0
}
# adc_clocked_others: the clocked standard cells (flip-flop, latch, clock gate, by
# their library cell) that are not the converters' own, as {name box kind instance}
# with kind array for a cell of a flip-flop memory array and other for the rest; the
# number of the converters' own clocked cells is left in adc_n_own_clocked
proc adc_clocked_others {} {
    global adc_n_own_clocked
    foreach bc [get_db base_cells -if {.base_class == core}] {
        foreach a {is_flop is_latch is_integrated_clock_gating is_sequential} {
            if {![catch {get_db $bc .$a} v] && $v eq "true"} { set seq([get_db $bc .name]) 1; break }
        }
    }
    if {![array exists seq]} { error "floorplan.tcl: adc_clocked_others: no library cell is known as a flip-flop, a latch or a clock gate" }
    set insts [get_db insts -if {.base_cell.base_class == core}]
    set out {}
    set adc_n_own_clocked 0
    foreach i $insts n [get_db $insts .name] c [get_db $insts .base_cell.name] b [get_db $insts .bbox] {
        if {![info exists seq($c)]} continue
        if {[adc_is_own $n]} { incr adc_n_own_clocked; continue }
        lappend out [list $n $b [expr {[string match *u_sram_g_*.u_ff* $n] ? "array" : "other"}] $i]
    }
    return $out
}
# adc_core_less_boxes: the core less the boxes, as rectangles: slabs between the boxes'
# y edges, in each the x intervals that no box covers; slabs with the same interval
# joined. The boxes are first grown by margin: the tool snaps a region's rectangles to
# the placement grid, by up to a row or a site, and a cell at the region's edge must
# still be the whole keep-out away.
proc adc_core_less_boxes {core boxes margin} {
    lassign $core c1 d1 c2 d2
    set grown {}
    foreach b $boxes { lassign $b p1 q1 p2 q2; lappend grown [list [expr {$p1 - $margin}] [expr {$q1 - $margin}] [expr {$p2 + $margin}] [expr {$q2 + $margin}]] }
    set boxes $grown
    set ys [list $d1 $d2]
    foreach b $boxes { lappend ys [lindex $b 1] [lindex $b 3] }
    set ys [lsort -real -unique $ys]
    set free {}
    for {set s 0} {$s < [llength $ys] - 1} {incr s} {
        set y1 [lindex $ys $s]
        set y2 [lindex $ys [expr {$s + 1}]]
        if {$y1 < $d1 || $y2 > $d2} continue
        set iv [list [list $c1 $c2]]
        foreach b $boxes {
            lassign $b p1 q1 p2 q2
            if {$q1 >= $y2 || $q2 <= $y1} continue
            set nv {}
            foreach e $iv {
                lassign $e e1 e2
                if {$p1 > $e1} { lappend nv [list $e1 [expr {min($e2, $p1)}]] }
                if {$p2 < $e2} { lappend nv [list [expr {max($e1, $p2)}] $e2] }
            }
            set iv $nv
        }
        foreach e $iv {
            lassign $e e1 e2
            if {$e2 - $e1 < 1.0} continue
            set joined 0
            for {set f 0} {$f < [llength $free]} {incr f} {
                lassign [lindex $free $f] f1 g1 f2 g2
                if {$f1 == $e1 && $f2 == $e2 && $g2 == $y1} { lset free $f [list $f1 $g1 $f2 $y2]; set joined 1 }
            }
            if {!$joined} { lappend free [list $e1 $y1 $e2 $y2] }
        }
    }
    return $free
}
# adc_keepout_region: the region groups of ADC_KEEPOUT_CLOCKED, one for each power
# domain, over the rectangles given: every clocked cell that is not the converters'
# own and that no other group holds; with skip_arrays the cells of flip-flop memory
# arrays are left out too (the memory section's own guide or region takes them, and
# it makes its groups after this)
proc adc_keepout_region {rects nboxes skip_arrays} {
    global adc_n_own_clocked
    set area 0.0
    foreach r $rects { lassign $r f1 g1 f2 g2; set area [expr {$area + ($f2 - $f1) * ($g2 - $g1)}] }
    foreach g [get_db groups] { foreach m [get_db $g .members] { set held([get_db $m .name]) 1 } }
    set nheld 0
    foreach e [adc_clocked_others] {
        lassign $e n b t i
        if {[info exists held($n)] || ($skip_arrays && $t eq "array")} { incr nheld; continue }
        # (the instance itself is given to the group, not its name: a name with [ ] in
        # it would be read as a pattern)
        set pd all
        catch { set pd [get_db $i .power_domain.name] }
        if {$pd eq ""} { set pd all }
        lappend mem($pd) $i
    }
    if {![array exists mem]} { error "floorplan.tcl: ADC_KEEPOUT_CLOCKED is on and no clocked cell was found to hold" }
    set nmem 0
    foreach pd [lsort [array names mem]] {
        create_group -name adc_clocked_out_$pd -type region -rects $rects
        if {[catch {update_group -name adc_clocked_out_$pd -add -objs $mem($pd)} err]} {
            puts "floorplan.tcl: ADC_KEEPOUT_CLOCKED: the group did not take the instances as objects ($err): given by name"
            update_group -name adc_clocked_out_$pd -add -objs [get_db $mem($pd) .name]
        }
        set got [llength [get_db [get_db groups adc_clocked_out_$pd] .members]]
        if {$got != [llength $mem($pd)]} { error "floorplan.tcl: ADC_KEEPOUT_CLOCKED: region adc_clocked_out_$pd has $got members, [llength $mem($pd)] were given to it" }
        incr nmem $got
        puts "floorplan.tcl: ADC_KEEPOUT_CLOCKED: region adc_clocked_out_$pd holds $got clocked cells of power domain $pd outside the ADC rows' boxes"
    }
    puts [format "floorplan.tcl: ADC_KEEPOUT_CLOCKED 1: %d flip-flops, latches and clock gates may stand only in %s (%.2f mm2, the core less the %d row box(es)); the converters' own %d clocked cells are free; %d cells are left to the groups that hold them or will (a flip-flop memory's guide or region)" $nmem $rects [expr {$area / 1e6}] $nboxes $adc_n_own_clocked $nheld]
}
# adc_keepout_check (postplace.tcl calls it after placement): for each macro the
# nearest clocked cell that is not the converters' own and how many stand within 50 um,
# 100 um and the keep-out, the same for the cells of flip-flop memory arrays. An error
# when an array cell stands nearer than the keep-out and, with clocked on, when a cell
# that the region holds does (the region was not obeyed). The clocked cells no region
# holds (those of the wrapper's top level, which the power domain's own group has) are
# counted and reported, not stopped for.
proc adc_keepout_check {insts keepout clocked} {
    set all [adc_clocked_others]
    set na 0
    foreach e $all { if {[lindex $e 2] eq "array"} { incr na } }
    foreach g [get_db groups adc_clocked_out_*] { foreach n [get_db [get_db $g .members] .name] { set inreg($n) 1 } }
    set lims [list 50.0 100.0 $keepout]
    set bad(array) 0
    set bad(held) 0
    set bad(free) 0
    set k 0
    foreach inst $insts {
        lassign [lindex [get_db $inst .bbox] 0] a1 b1 a2 b2
        foreach t {array other} { set near($t) 1e9; foreach l $lims { set in($t,$l) 0 } }
        set held 0
        set free 0
        foreach e $all {
            lassign $e n b t
            lassign $b c1 d1 c2 d2
            set d [expr {hypot(max(0.0, $c1 - $a2, $a1 - $c2), max(0.0, $d1 - $b2, $b1 - $d2))}]
            if {$d < $near($t)} { set near($t) $d }
            foreach l $lims { if {$d < $l} { incr in($t,$l) } }
            if {$t eq "other" && $d < $keepout} { if {[info exists inreg($n)]} { incr held } else { incr free } }
        }
        puts [format "postplace.tcl: ADC macro %d: clocked cells other than the converters' own: nearest %.1f um from its edge; %d within 50 um, %d within 100 um, %d within %.0f um" $k $near(other) $in(other,50.0) $in(other,100.0) $in(other,$keepout) $keepout]
        if {$na} { puts [format "postplace.tcl: ADC macro %d: flip-flop memory arrays (%d clocked cells): nearest %.1f um from its edge; %d within %.0f um" $k $na $near(array) $in(array,$keepout) $keepout] }
        if {$clocked && ($held || $free)} { puts [format "postplace.tcl: ADC macro %d: of the %d within %.0f um, %d are cells the region holds and %d are cells no region holds" $k $in(other,$keepout) $keepout $held $free] }
        incr bad(array) $in(array,$keepout)
        incr bad(held) $held
        incr bad(free) $free
        incr k
    }
    if {!$na} { puts "postplace.tcl: no flip-flop memory array in this netlist" }
    if {$bad(array)} { error "postplace.tcl: flip-flop memory array cells stand nearer than $keepout um (floorplan.tcl's ADC_FF_KEEPOUT) to an ADC macro: hold the arrays in place (floorplan.tcl's OF_FF_GUIDES) or move them" }
    if {$na} { puts "postplace.tcl: every flip-flop memory array cell is $keepout um or more from every ADC macro" }
    if {$clocked} {
        if {![array exists inreg]} { error "postplace.tcl: ADC_KEEPOUT_CLOCKED is on and the design has no region adc_clocked_out_*" }
        if {$bad(held)} { error "postplace.tcl: ADC_KEEPOUT_CLOCKED is on and cells that its region holds stand nearer than $keepout um to an ADC macro (the region was not obeyed)" }
        puts "postplace.tcl: ADC_KEEPOUT_CLOCKED: no cell of the region ([array size inreg] clocked cells) within $keepout um of an ADC macro; clocked cells that no region holds within it: $bad(free) (macro by macro above)"
    }
}
# adc_row2_halo_check: after placement, every standard cell (any instance that is not a
# block or a pad) whose box overlaps the placement-halo box of a second-row ADC macro
# (ADC_ROW2_CELL_HALO), counted by library cell; the build stops if there is any. Cells
# that touch the box's edge only are outside it.
proc adc_row2_halo_check {} {
    global adc_insts adc_above ADC_ROW2_CELL_HALO
    if {![info exists ADC_ROW2_CELL_HALO] || ![array exists adc_above]} {
        puts "postplace.tcl: ADC_ROW2_CELL_HALO: no second row in this design: nothing to check"
        return
    }
    set bad 0
    foreach k [lsort -integer [array names adc_above]] {
        set m [lindex $adc_insts $k]
        set mn [get_db $m .name]
        lassign [lindex [get_db $m .bbox] 0] a1 b1 a2 b2
        set h $ADC_ROW2_CELL_HALO
        set box [list [expr {$a1 - $h}] [expr {$b1 - $h}] [expr {$a2 + $h}] [expr {$b2 + $h}]]
        lassign $box x1 y1 x2 y2
        if {[catch {get_obj_in_area -areas [list $box] -obj_type inst} cand]} {
            set cand [get_db insts]
        }
        array unset by
        set n 0
        foreach i $cand {
            if {[get_db $i .name] eq $mn} continue
            set cl [get_db $i .base_cell.class]
            if {$cl eq "block" || $cl eq "pad"} continue
            lassign [lindex [get_db $i .bbox] 0] c1 d1 c2 d2
            if {min($c2, $x2) - max($c1, $x1) > 0.001 && min($d2, $y2) - max($d1, $y1) > 0.001} {
                incr n
                incr by([get_db $i .base_cell.name])
            }
        }
        set l {}
        foreach c [lsort [array names by]] { lappend l "$c $by($c)" }
        puts [format "postplace.tcl: ADC_ROW2_CELL_HALO: ADC macro %d (second row): %d standard cell(s) inside its %.1f um halo box (%.2f %.2f %.2f %.2f)%s" \
                  $k $n $h $x1 $y1 $x2 $y2 [expr {$n ? ": [join $l {, }]" : ""}]]
        incr bad $n
    }
    if {$bad} { error "postplace.tcl: ADC_ROW2_CELL_HALO: $bad standard cell(s) stand inside the placement halo of a second-row ADC macro (the halo was not obeyed)" }
    puts "postplace.tcl: ADC_ROW2_CELL_HALO $ADC_ROW2_CELL_HALO: no standard cell of any kind inside the halo box of either second-row macro"
}
### ADC keep-out procs: end

if {$ADC_KEEPOUT_CLOCKED} {
    if {[llength $adc_ff_keepout] == 0} { error "floorplan.tcl: ADC_KEEPOUT_CLOCKED is on with no keep-out box (ADC_FF_KEEPOUT $ADC_FF_KEEPOUT)" }
    adc_keepout_region [adc_core_less_boxes $OF_CORE $adc_ff_keepout 3.0] [llength $adc_ff_keepout] [expr {[info exists OF_FF_GUIDES] && $OF_FF_GUIDES ne "0"}]
} else {
    puts "floorplan.tcl: ADC_KEEPOUT_CLOCKED 0: the boxes are closed to flip-flop memory arrays only (postplace.tcl's check); the chip's other clocked cells may stand in them"
}

# the analog nets from the frame's analog_io pads to the macros: never buffered.
# (adc_vin_pins, above: the macros on the core call their inputs vp/vn, the old
# sar_afe vinp/vinn)
# (one net per input of each input pair, shared by that pair's instances: pads
# 16/17 for instances 0-1, pads 12/13 for 2-3; instances 4 and 5 have a pair each,
# pads 22/23 and 10/11)
set _done {}
foreach _inst $adc_insts {
    foreach sar_afe_pin [adc_vin_pins $_inst] {
        set sar_afe_net [get_db [get_db $_inst .pins */$sar_afe_pin] .net]
        if {[lsearch -exact $_done [get_db $sar_afe_net .name]] >= 0} continue
        lappend _done [get_db $sar_afe_net .name]
        set_dont_touch $sar_afe_net true
        puts "floorplan.tcl: analog net [get_db $sar_afe_net .name] dont_touch [get_db $sar_afe_net .dont_touch]: [get_db [concat [get_db $sar_afe_net .drivers] [get_db $sar_afe_net .loads]] .name]"
    }
}


### Flip-flop memories kept away from the ADC macros (OF_FF_GUIDES region, above).
### The keep-out is the ADC section's: adc_ff_keepout, one box per ROW of ADC macros,
### ADC_FF_KEEPOUT (200 um) from the macros' edges, cut at the core (agreed with the
### ADC flow, 8 Dec: 200 um is the stand-off the signed-off chip had by itself; with
### six macros {501.12 3360.0 3126.62 4329.32} and {1901.12 2560.0 3126.62 3529.32}).
### Where the ADC section does not give the list (an older one), the same boxes are
### made here from the macros' places. Each array's region is its memory's free places
### less the keep-out, in horizontal slabs (the places end 260 um under the top row's
### macros and 438 um under the second row's, so nothing is cut today); an array with
### no free place gets the core less the keep-out and the memory blocks. The script
### stops if a region comes out empty or too small for its cells.
# a rectangle less a list of boxes, as rectangles (slabs between the boxes' y edges)
proc of_rect_minus {rect boxes} {
    lassign $rect x1 y1 x2 y2
    set ys [list $y1 $y2]
    foreach b $boxes { lassign $b a c d e; foreach v [list $c $e] { if {$v > $y1 && $v < $y2} { lappend ys $v } } }
    set ys [lsort -real -unique $ys]
    set out {}
    for {set i 0} {$i < [llength $ys] - 1} {incr i} {
        set ya [lindex $ys $i]; set yb [lindex $ys [expr {$i + 1}]]
        set segs [list $x1 $x2]
        foreach b $boxes {
            lassign $b a c d e
            if {$c >= $yb || $e <= $ya} continue
            set ns {}
            foreach {u v} $segs {
                if {$d <= $u || $a >= $v} { lappend ns $u $v; continue }
                if {$a > $u} { lappend ns $u $a }
                if {$d < $v} { lappend ns $d $v }
            }
            set segs $ns
        }
        foreach {u v} $segs { if {$v - $u > 5.0 && $yb - $ya > 5.0} { lappend out [list $u $ya $v $yb] } }
    }
    return $out
}
if {[llength $_ff_regions]} {
    if {[info exists adc_ff_keepout]} {
        set _keep $adc_ff_keepout
        set _kfrom "the ADC section's adc_ff_keepout"
    } else {
        set _kd 200.0
        if {[info exists ADC_FF_KEEPOUT]} { set _kd $ADC_FF_KEEPOUT }
        array unset _row
        foreach _inst $adc_insts {
            lassign [lindex [get_db $_inst .bbox] 0] _a1 _b1 _a2 _b2
            set _key [format %.1f $_b2]         ;# a row: the macros whose tops are level
            if {![info exists _row($_key)]} { set _row($_key) [list $_a1 $_b1 $_a2 $_b2]
            } else { lassign $_row($_key) _p1 _q1 _p2 _q2; set _row($_key) [list [expr {min($_p1,$_a1)}] [expr {min($_q1,$_b1)}] [expr {max($_p2,$_a2)}] [expr {max($_q2,$_b2)}]] }
        }
        set _keep {}
        foreach _key [lsort -real -decreasing [array names _row]] {
            lassign $_row($_key) _p1 _q1 _p2 _q2
            lappend _keep [list [expr {max($_cx1, $_p1 - $_kd)}] [expr {max($_cy1, $_q1 - $_kd)}] [expr {min($_cx2, $_p2 + $_kd)}] [expr {min($_cy2, $_q2 + $_kd)}]]
        }
        set _kfrom "made here, $_kd um round each row of ADC macros"
    }
    set _blocks {}
    foreach _m [of_mem_insts] { lappend _blocks [lindex [get_db $_m .place_halo_bbox] 0] }
    puts "floorplan.tcl: flip-flop memories: keep-out round the [llength $adc_insts] ADC macros ($_kfrom): $_keep"
    foreach _e $_ff_regions {
        lassign $_e _mem _cells _free _area
        set _rects {}
        if {[llength $_free]} {
            foreach _r $_free { lappend _rects {*}[of_rect_minus $_r $_keep] }
            set _how "its memory's free places less the keep-out"
        } else {
            set _rects [of_rect_minus [list $_cx1 $_cy1 $_cx2 $_cy2] [concat $_keep $_blocks]]
            set _how "the core less the keep-out and the memory blocks (no free place of its memory)"
        }
        set _rarea 0.0
        foreach _r $_rects { lassign $_r _p1 _q1 _p2 _q2; set _rarea [expr {$_rarea + ($_p2 - $_p1) * ($_q2 - $_q1)}] }
        if {[llength $_rects] == 0 || $_area > 0.8 * $_rarea} {
            error [format "floorplan.tcl: flip-flop memory %s: its region (%s) is %.3f mm2 for %.3f mm2 of cells: it does not fit" $_mem $_how [expr {$_rarea / 1e6}] [expr {$_area / 1e6}]]
        }
        create_group -name ffmem_$_mem -type region -rects $_rects
        update_group -name ffmem_$_mem -add -objs [get_db $_cells .name]
        puts [format "floorplan.tcl: flip-flop memory %s: HARD region ffmem_%s, %d cells, %s: %d rectangle(s), %.3f mm2 (%.0f %% full): %s" $_mem $_mem [llength $_cells] $_how [llength $_rects] [expr {$_rarea / 1e6}] [expr {100.0 * $_area / $_rarea}] [lrange $_rects 0 3]]
    }
}
