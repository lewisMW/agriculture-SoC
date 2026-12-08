### Floorplan of the open design in the ChipFoundry OpenFrame wrapper. Adapted from
### ASIC_ours/openframe/Cadence/scripts/floorplan.tcl: the frame (die, rows, the
### template's 887 pins, the two power-connection blocks), the constant-output fix and
### the ADC macro are exactly as there; the memory is 2 or 4 DFFRAM512x32 blocks
### (config.tcl: ram_blocks) with the same halo, channel and route-blockage rules the
### present design uses for its DFFRAM blocks.
### Defines what the present design's power_plan.tcl (sourced unchanged) uses:
### of_mem_insts, sar_afe_inst, sar_afe_name.

source ../scripts/dont_use.tcl

lassign $OF_DIE  _dx1 _dy1 _dx2 _dy2
lassign $OF_CORE _cx1 _cy1 _cx2 _cy2
# die, IO box (= die, no IO ring), core. -no_snap_to_grid keeps the template's
# row origin (40.02, 40.8): 6710 unithd sites by 1722 rows.
create_floorplan -site unithd -no_snap_to_grid -box_size [list $_dx1 $_dy1 $_dx2 $_dy2  $_dx1 $_dy1 $_dx2 $_dy2  $_cx1 $_cy1 $_cx2 $_cy2]
set core_bbox [get_db current_design .core_bbox]
puts "floorplan.tcl: die [get_db current_design .bbox] core $core_bbox, [llength [get_db rows]] rows"

### The frame's pins (the present design's pin DEF, unchanged: config.tcl)
read_def $openframe_pins_def
set _unplaced {}
foreach _p [get_db ports] { if {[catch {get_db $_p .place_status} _st] || $_st ne "fixed" && $_st ne "placed"} { lappend _unplaced [get_db $_p .name] } }
puts "floorplan.tcl: [llength [get_db ports]] ports, [llength $_unplaced] not placed/fixed: [lrange $_unplaced 0 9]"
if {[llength $_unplaced]} { error "floorplan.tcl: ports without a placement from the template DEF" }

### Outputs to the frame that are constant go on the frame's per-pad constants
### gpio_loopback_zero/one[i], as in the present design (Innovus would otherwise
### put such a port straight on a supply net, where nothing would route it).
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

### The frame's power-connection blocks, at the template's positions
create_inst -inst vccd1_connection -cell vccd1_connection -location {3122.515 4327.51} -orient r0 -physical -status fixed
create_inst -inst vssd1_connection -cell vssd1_connection -location {3122.515 2088.51} -orient r0 -physical -status fixed

### Memory blocks. All unrotated (the DFFRAM LEFs declare no symmetry), supplies on
### vertical met4 straps that the grid's met5 stripes feed (power_plan.tcl).
### DFFRAM512x32 (1199.16 x 1031.665 um): data pins on the right edge (met3),
### address, clock and control on the bottom edge (met2). Two columns, the present
### design's: x 190 (its instruction memory's column) and x 1789, with 400 um
### between them for the left column's data pins and 138 um from the right column
### to the core edge; two rows, y 1100 and 2260 (128 um between them for the upper
### block's address pins; the lower ones face the 1060 um band at the bottom of the
### core). The upper row ends at y 3291.7, 337 um below the ADC macro's rings.
### With 2 blocks, the left column only (exactly the present imem blocks' places).
### Instance names: <...>u_ram<...>u_blk<i> (the brief; the RTL's status confirms).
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
set col_1 190.0
set col_2 1789.0
set row_1 1100.0
set row_2 2260.0
set of_mem_place [list \
    DFFRAM512x32 *u_ram*u_blk0 $col_1 $row_1 \
    DFFRAM512x32 *u_ram*u_blk1 $col_1 $row_2 \
    DFFRAM512x32 *u_ram*u_blk2 $col_2 $row_1 \
    DFFRAM512x32 *u_ram*u_blk3 $col_2 $row_2]
set of_mem_place [lrange $of_mem_place 0 [expr {4 * $ram_blocks - 1}]]
set _n_mem [llength [of_mem_insts]]
if {$_n_mem != $ram_blocks} { error "floorplan.tcl: the netlist has $_n_mem DFFRAM512x32 blocks, the file list says $ram_blocks (+define+$ram_blocks_define: 2)" }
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
    # Signals stay off the block, as in the present design (where, in four builds,
    # wires in the blocks' free edge strips stayed shorted through every repair):
    # no met4 or met1 over it; met3 only in the 4.5 um at the right edge (data pins),
    # met2 only in the 4.5 um at the bottom edge (address, clock, control pins).
    create_route_blockage -layers met4 -rects [list [list $_bx $_by $_bx2 $_by2]] -except_pg_nets
    create_route_blockage -layers met1 -rects [list [list $_bx $_by $_bx2 $_by2]] -except_pg_nets
    create_route_blockage -layers met3 -rects [list [list $_bx $_by [expr {$_bx2 - 4.5}] $_by2]] -except_pg_nets
    create_route_blockage -layers met2 -rects [list [list $_bx [expr {$_by + 4.5}] $_bx2 $_by2]] -except_pg_nets
    puts "floorplan.tcl: $cell $n at [get_db [get_db insts $n] .bbox]"
}

### The ADC's analog front end: exactly the present design's place and orientation
### (its block rings, its vccd2/vssd2 feeders and its reference strap in
### power_plan.tcl are drawn for this position and stop the run if it moves).
set sar_afe_inst [get_db insts -if {.base_cell.name == sar_afe}]
if {[llength $sar_afe_inst] != 1} {
    error "floorplan.tcl: expected one sar_afe instance, found [llength $sar_afe_inst]"
}
set sar_afe_name [get_db $sar_afe_inst .name]
set sar_afe_x 2737.12
set sar_afe_y 3700.0
place_inst $sar_afe_name [list $sar_afe_x $sar_afe_y] r0 -fixed
create_place_halo -insts $sar_afe_name -halo_deltas {9.6 9.6 9.6 9.6}
create_route_halo -insts $sar_afe_name -space 4.8 -bottom_layer met1 -top_layer met4
puts "floorplan.tcl: sar_afe $sar_afe_name at [get_db $sar_afe_inst .bbox]"
# every signal pin of the macro must have a shape below met4, or the block ring shuts it in
foreach _bp [get_db $sar_afe_inst .base_cell.base_pins] {
    set _low 0
    foreach _ly [get_db $_bp .physical_pins.layer_shapes.layer.name] {
        if {$_ly ne "met4" && $_ly ne "met5"} { set _low 1 }
    }
    if {!$_low} { error "floorplan.tcl: the ADC macro's signal pin [get_db $_bp .base_name] has no shape below met4; the block ring would shut it in" }
}

# the analog nets from the frame's analog_io pads to the macro: never buffered
foreach sar_afe_pin {vinp vinn} {
    set sar_afe_net [get_db [get_db $sar_afe_inst .pins */$sar_afe_pin] .net]
    set_dont_touch $sar_afe_net true
    puts "floorplan.tcl: analog net [get_db $sar_afe_net .name] dont_touch [get_db $sar_afe_net .dont_touch]: [get_db [concat [get_db $sar_afe_net .drivers] [get_db $sar_afe_net .loads]] .name]"
}
