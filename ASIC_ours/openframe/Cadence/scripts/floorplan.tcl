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
    #   expansion memories  a 512 byte block each, or none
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
        DFFRAM128x32 *expram_l*         $col_3   1760.0]
    set of_mem_place {}
    set _have {}
    set _absent {}
    foreach {cell pat x y} $_mem_table {
        set _m [get_db insts -if ".base_cell.name == $cell && .name == $pat"]
        if {[llength $_m] > 1} { error "floorplan.tcl: [llength $_m] blocks $cell match $pat; one place is planned" }
        if {[llength $_m] == 1} { lappend of_mem_place $cell $pat $x $y; lappend _have "$cell $pat" } else { lappend _absent "$cell $pat" }
    }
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
    place_inst $n $xy r0 -fixed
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
        create_route_blockage -layers met3 -rects [list [list $_bx $_by [expr {$_bx2 - 4.5}] $_by2]] -except_pg_nets
        create_route_blockage -layers met2 -rects [list [list $_bx [expr {$_by + 4.5}] $_bx2 $_m2top]] -except_pg_nets
        puts "floorplan.tcl: $cell $n: $_npin signal pin shapes, all in the edge strips; met2 [expr {$_m2top < $_by2 ? {open at the bottom and the top edge} : {open at the bottom edge only}}]"
    }
    puts "floorplan.tcl: $cell $n at [get_db [get_db insts $n] .bbox]"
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

# The ADC macros, one per instance (config.tcl's adc_instances and adc_macros):
# instance 0 is .../u_adc/u_afe, instance i > 0 .../u_adc/g_adc[i].u_afe.
# adc_insts and adc_names list them by instance number; sar_afe_inst and
# sar_afe_name stay instance 0's.
set adc_insts {}
foreach _i [get_db insts -if ".base_cell.name == [join $adc_macro_set { || .base_cell.name == }]"] {
    set _n [get_db $_i .name]
    if {[regexp {g_adc\[([0-9]+)\]\.u_afe$} $_n -> _k]} {
    } elseif {[string match */u_afe $_n] || [string match *_u_afe $_n]} {
        set _k 0
    } else {
        error "floorplan.tcl: ADC macro $_n is not u_adc/u_afe or u_adc/g_adc\[i\].u_afe"
    }
    if {[info exists _adc_by($_k)]} { error "floorplan.tcl: two ADC macros of instance $_k" }
    set _adc_by($_k) $_i
}
for {set _k 0} {$_k < $adc_instances} {incr _k} {
    if {![info exists _adc_by($_k)]} { error "floorplan.tcl: no ADC macro of instance $_k ([array size _adc_by] found, config.tcl has $adc_instances)" }
    set _cell [get_db $_adc_by($_k) .base_cell.name]
    if {$_cell ne [lindex $adc_macros $_k]} { error "floorplan.tcl: instance $_k is a $_cell, config.tcl's adc_macros says [lindex $adc_macros $_k]" }
    lappend adc_insts $_adc_by($_k)
}
if {[array size _adc_by] != $adc_instances} { error "floorplan.tcl: [array size _adc_by] ADC macros, config.tcl has $adc_instances" }
array unset _adc_by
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
set sar_afe_x 2701.12
set ADC_TOP   4129.32
set ADC_RING_EXT 71.6          ;# power_plan.tcl's three 20 um rings, 4.8 apart, 2 um off
set ADC_GAP      150.0         ;# least space between two instances' outer rings
proc adc_cell_size {inst} {
    lassign [lindex [get_db $inst .base_cell.bbox] 0] x1 y1 x2 y2
    return [list [expr {$x2 - $x1}] [expr {$y2 - $y1}]]
}
set _top $ADC_TOP
set _x $sar_afe_x
for {set _k 0} {$_k < $adc_instances} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    set _name [lindex $adc_names $_k]
    lassign [adc_cell_size $_inst] _w _h
    if {$_k > 0} {
        # right of the previous one's left ring, ADC_GAP, this one's ring, this one
        set _want [expr {$_x - $ADC_RING_EXT - $ADC_GAP - $ADC_RING_EXT - $_w}]
        set _x [expr {$sar_afe_x - 40.0 * ceil(($sar_afe_x - $_want) / 40.0 - 1e-6)}]
        set _skip [expr {$_k < [llength $ADC_X_SKIP] ? [lindex $ADC_X_SKIP $_k] : 0}]
        set _x [expr {$_x - 40.0 * $_skip}]
    }
    set _y [expr {$_top - $_h}]
    place_inst $_name [list $_x $_y] r0 -fixed
    create_place_halo -insts $_name -halo_deltas {9.6 9.6 9.6 9.6}
    create_route_halo -insts $_name -space 4.8 -bottom_layer met1 -top_layer met4
    # the rings must stay inside the core and clear of the memory blocks' halos
    set _rb [list [expr {$_x - $ADC_RING_EXT}] [expr {$_y - $ADC_RING_EXT}] [expr {$_x + $_w + $ADC_RING_EXT}] [expr {$_top + $ADC_RING_EXT}]]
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
    puts "floorplan.tcl: ADC instance $_k: [get_db $_inst .base_cell.name] $_name at [get_db $_inst .bbox], rings to $_rb"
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

# the analog nets from the frame's analog_io pads to the macros: never buffered.
# The macros on the core call their inputs vp/vn, the old sar_afe vinp/vinn.
proc adc_vin_pins {inst} {
    if {[llength [get_db $inst .pins */vp]] == 1} { return {vp vn} }
    return {vinp vinn}
}
# (one net per input of each input pair, shared by that pair's instances: pads
# 16/17 for instances 0-1, pads 12/13 for 2-3)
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
