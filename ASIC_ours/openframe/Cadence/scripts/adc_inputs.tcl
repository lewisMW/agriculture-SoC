# =====================================================================
# adc_inputs.tcl -- the ADC's two analog inputs, from the frame's pads to the sar_afe
# macro's vinp and vinn pins, drawn here as fixed wires: wide, and the two of the
# same resistance and nearly the same capacitance. Sourced by power_plan.tcl, after
# the grid and before its DRC check; the nets are then left alone by NanoRoute
# (skip_routing) and by the optimiser (dont_touch, floorplan.tcl).
#
# Why: routed as ordinary signals (6 Dec build) the inputs were 0.14 um wires over
# 1.1 and 1.4 mm on met1 to met3, 802 and 1244 ohm from pin to pin, with 120 and
# 147 fF (signoff/run_signal_reff.sh). The frame adds 150 ohm in each pad, between
# the pad and its analog_io pin (the ESD pins are kept: these inputs come from off
# the chip).
#
# The path of each input, all wires ADC_IN_W (5 um) wide but the two ends:
#   - met2 from the pad's pin (top edge) down to the input's met3 leg, 2.4 um wide
#     where no other pin of the frame is within 2 um, else as wide as the pin;
#   - met3 along the top, above the standard-cell rows (y > 4724.64) and under the
#     core ring: in the rows a wide met3 wire would cross the rails' via stacks,
#     which have met3 pads under every met4 stripe;
#   - met4 down the free band of the grid left of the macro's rings (grid_band, the
#     last band that ends 2 um before the outer ring), the two inputs side by side;
#   - met3 from the band under the three rings' met4 sides to the macro, and the last
#     ADC_IN_TAPER um at the pin's own height (0.4 um): the macro's met3 obstruction
#     covers its whole left edge but for the two pins.
# The input whose pad is farther from the band (vinn, pad 17) runs on the band's
# left side, the nearer one (vinp, pad 16) on the right side. Both top legs start on
# the upper track, right under the pins, so that the met2 between pin and leg is a
# few um (the pins' neighbours keep it as narrow as the pin, 0.64 um: 0.2 ohm per
# um); the far one steps down to the lower track (met3, 5 um wide) before the near
# pad and runs under the near one's met2 to the band. The two are not matched: the far one is longer by the distance
# between the pads (257 um of met3 at 5 um, about 2.4 ohm, on some 14 ohm). The
# resistance of each by squares (technology LEF) is printed. The vias are arrays of
# single-cut vias under every overlap.
#
# Every rectangle is checked before it is drawn: no special wire or block of
# another net may be in its way (the signal routing comes later and goes round).
# =====================================================================
set ADC_IN_W     5.0     ;# width of the met3 and met4 wires
set ADC_IN_TAPER 1.0     ;# length of the pin-height piece at the macro
set ADC_IN_GAP   5.0     ;# between the two inputs' wires

set _ain_pins {vinp vinn}
lassign [lindex [get_db $sar_afe_inst .bbox] 0] _ax1 _ay1 _ax2 _ay2
if {[get_db $sar_afe_inst .orient] ne "r0"} { error "adc_inputs.tcl: the ADC macro is not placed r0" }

# the inputs' nets, ports and pins
foreach _pin $_ain_pins {
    set _p [get_db $sar_afe_inst .pins */$_pin]
    if {$_p eq ""} { error "adc_inputs.tcl: the ADC macro has no $_pin pin" }
    set _net [get_db $_p .net.name]
    set AIN($_pin,net) $_net
    # the macro pin: met3, on the macro's left edge
    set _r {}
    foreach _ls [get_db $_p .base_pin.physical_pins.layer_shapes] {
        if {[get_db $_ls .layer.name] eq "met3"} { set _r [lindex [get_db $_ls .shapes.rect] 0] }
    }
    if {$_r eq ""} { error "adc_inputs.tcl: $_pin has no met3 shape" }
    lassign $_r _x1 _y1 _x2 _y2
    if {$_x1 != 0.0} { error "adc_inputs.tcl: $_pin is not on the macro's left edge (x $_x1)" }
    set AIN($_pin,py1) [expr {$_ay1 + $_y1}]
    set AIN($_pin,py2) [expr {$_ay1 + $_y2}]
    set AIN($_pin,px2) [expr {$_ax1 + $_x2}]
    set AIN($_pin,yc)  [expr {($AIN($_pin,py1) + $AIN($_pin,py2)) / 2.0}]
    # the port: the frame's pin, met2 on the top edge
    set _port [get_db ports $_net]
    if {[llength $_port] != 1} { error "adc_inputs.tcl: $_pin's net $_net is not a port's own net" }
    set _r {}
    foreach _ls [get_db $_port .physical_pins.layer_shapes] {
        if {[get_db $_ls .layer.name] eq "met2"} { set _r [lindex [get_db $_ls .shapes.rect] 0] }
    }
    if {$_r eq ""} { error "adc_inputs.tcl: port $_net has no met2 pin" }
    lassign $_r AIN($_pin,qx1) _qy1 AIN($_pin,qx2) _qy2
    if {$_qy1 < $_die_y2 - 1.0} { error "adc_inputs.tcl: port $_net is not on the top edge (y $_qy1)" }
    set AIN($_pin,qxc) [expr {($AIN($_pin,qx1) + $AIN($_pin,qx2)) / 2.0}]
}

# the band: the last one of the grid that ends 2 um or more before the outer ring's left side
lassign [blockring_seg vccd2 left] _ox1 _oy1 _ox2 _oy2
lassign [grid_band met4 0] _b0 _b0e
set _bk [expr {int(floor(($_ox1 - 2.0 - $_b0e) / 40.0))}]
lassign [grid_band met4 $_bk] _bb1 _bb2
# which input is the far one
if {$AIN(vinp,qxc) > $_bb1 || $AIN(vinn,qxc) > $_bb1} { error "adc_inputs.tcl: a pad is not left of band $_bk (x $_bb1)" }
if {$AIN(vinp,qxc) > $AIN(vinn,qxc)} { set _near vinp; set _far vinn } else { set _near vinn; set _far vinp }

set _w $ADC_IN_W
set _g $ADC_IN_GAP
# x of the met4 wires: far on the band's left edge, near on its right edge
set AIN($_far,x1)  $_bb1;                         set AIN($_far,x2)  [expr {$_bb1 + $_w}]
set AIN($_near,x1) [expr {$_bb2 - $_w}];          set AIN($_near,x2) $_bb2
if {$AIN($_far,x2) + $_g > $AIN($_near,x1)} { error "adc_inputs.tcl: band $_bk is too narrow for two $_w um wires $_g um apart" }
# y of the top legs: above the rows (core y2) and the far one higher, both under the die's top
set _rowtop [lindex $OF_CORE 3]
set _lt [expr {$_die_y2 - 1.61}]                  ;# the met3's top, as the reference's (4765.02)
# upper track: under the pins (both inputs at their pads, and the near one to the band)
set _uy1 [expr {$_lt - $_w}]; set _uy2 $_lt
# lower track: the far one from its step to the band
set _dy2 [expr {$_uy1 - $_g}]; set _dy1 [expr {$_dy2 - $_w}]
if {$_dy1 < $_rowtop + 2.0} { error "adc_inputs.tcl: the lower track (y $_dy1) comes within 2 um of the rows (y $_rowtop)" }
set AIN($_near,ly1) $_uy1; set AIN($_near,ly2) $_uy2
set AIN($_far,ly1)  $_dy1; set AIN($_far,ly2)  $_dy2
# the met2 pieces: 2.4 um round the pin where no other port's met2 pin is within 2 um
foreach _pin $_ain_pins {
    set _qc $AIN($_pin,qxc)
    set _m1 [expr {min($AIN($_pin,qx1), $_qc - 1.2)}]
    set _m2 [expr {max($AIN($_pin,qx2), $_qc + 1.2)}]
    foreach _p [get_db ports] {
        if {[get_db $_p .name] eq $AIN($_pin,net)} continue
        foreach _ls [get_db $_p .physical_pins.layer_shapes] {
            if {[get_db $_ls .layer.name] ne "met2"} continue
            foreach _r [get_db $_ls .shapes.rect] {
                lassign $_r _px1 _py1 _px2 _py2
                if {$_py2 > $_rowtop && $_px2 > $_m1 - 2.0 && $_px1 < $_m2 + 2.0} { set _m1 $AIN($_pin,qx1); set _m2 $AIN($_pin,qx2) }
            }
        }
    }
    set AIN($_pin,m1) $_m1; set AIN($_pin,m2) $_m2
}

# ---- resistance by squares (centre lines) ---------------------------------------
# by squares, from the technology LEF (config.tcl's BASE_LEF, first file: RESISTANCE
# RPERSQ of each layer; the database does not keep it)
proc ain_rsq {layer} {
    global BASE_LEF
    set fh [open [lindex $BASE_LEF 0] r]; set txt [read $fh]; close $fh
    set r 0
    if {![regexp -indices "LAYER $layer\\s" $txt at]
        || ![regexp {RESISTANCE RPERSQ ([0-9.]+)} [string range $txt [lindex $at 0] end] -> r] || $r <= 0} {
        error "adc_inputs.tcl: no sheet resistance for $layer in [lindex $BASE_LEF 0]"
    }
    return $r
}
set _rs2 [ain_rsq met2]; set _rs3 [ain_rsq met3]; set _rs4 [ain_rsq met4]
set _xend [expr {$_ax1 - $ADC_IN_TAPER}]
set _hw [expr {$_w / 2.0}]
foreach _pin $_ain_pins {
    set _xc  [expr {($AIN($_pin,x1) + $AIN($_pin,x2)) / 2.0}]
    set _lyc [expr {($AIN($_pin,ly1) + $AIN($_pin,ly2)) / 2.0}]
    set AIN($_pin,r) [expr {$_rs2 * ($_die_y2 - $_uy1) / ($AIN($_pin,m2) - $AIN($_pin,m1))
                           + ($_pin eq $_far ? $_rs3 * ($_uy2 - $_dy1 - $_w) / $_w : 0.0)
                           + $_rs3 * ($_xc - $AIN($_pin,qxc)) / $_w
                           + $_rs4 * ($_lyc - $AIN($_pin,yc)) / $_w
                           + $_rs3 * ($_xend - $_xc) / $_w}]
}
puts [format "adc_inputs.tcl: band %d (x %.2f-%.2f); %s far (pad x %.2f), %s near (pad x %.2f); by squares (sheet %.4f/%.4f/%.4f ohm per square, met2/3/4, vias and the pin-height ends not counted): vinp %.2f ohm, vinn %.2f ohm"     $_bk $_bb1 $_bb2 $_far $AIN($_far,qxc) $_near $AIN($_near,qxc) $_rs2 $_rs3 $_rs4 $AIN(vinp,r) $AIN(vinn,r)]

# ---- the shapes -----------------------------------------------------------------
# A rectangle of a net, after checking that no special wire of another net is on that
# layer within 1 um of it (the bands keep 2 um from the stripes; the rule itself, 0.4 um
# beside a wire 3 um or wider, is check_drc's, in power_plan.tcl after this script).
proc ain_rect {net layer x1 y1 x2 y2} {
    set box [list [expr {$x1 - 1.0}] [expr {$y1 - 1.0}] [expr {$x2 + 1.0}] [expr {$y2 + 1.0}]]
    foreach o [get_obj_in_area -areas [list $box] -layers $layer -obj_type special_wire] {
        if {[get_db $o .net.name] ne $net} {
            error "adc_inputs.tcl: $net $layer [list $x1 $y1 $x2 $y2]: [get_db $o .net.name] [get_db $o .shape] at [get_db $o .rect] is in the way"
        }
    }
    create_shape -net $net -layer $layer -rect [list $x1 $y1 $x2 $y2] -shape stripe -status fixed
}
# An array of single-cut vias filling the box, 0.3 um in from its edges, pitch 0.6 um;
# returns the number placed.
proc ain_vias {net viadef x1 y1 x2 y2} {
    set n 0
    for {set x [expr {$x1 + 0.3}]} {$x <= $x2 - 0.3 + 1e-6} {set x [expr {$x + 0.6}]} {
        for {set y [expr {$y1 + 0.3}]} {$y <= $y2 - 0.3 + 1e-6} {set y [expr {$y + 0.6}]} {
            create_via -net $net -via_def $viadef -location [list [format %.3f $x] [format %.3f $y]] -shape stripe -status fixed
            incr n
        }
    }
    return $n
}
proc ain_viadef {lo hi} {
    foreach v [get_db via_defs *_PR] {
        if {[get_db $v .bottom_layer.name] eq $lo && [get_db $v .top_layer.name] eq $hi
            && [get_db $v .cut_rows] == 1 && [get_db $v .cut_columns] == 1} { return [get_db $v .name] }
    }
    error "adc_inputs.tcl: no single-cut $lo-$hi via definition (*_PR)"
}
set _v23 [ain_viadef met2 met3]
set _v34 [ain_viadef met3 met4]

foreach _pin $_ain_pins {
    set _n $AIN($_pin,net)
    set _vx1 $AIN($_pin,x1); set _vx2 $AIN($_pin,x2)
    set _ly1 $AIN($_pin,ly1); set _ly2 $AIN($_pin,ly2)
    # met2 from the pin down onto the upper track
    ain_rect $_n met2 $AIN($_pin,m1) $_uy1 $AIN($_pin,m2) $_die_y2
    set _lx1 [expr {min($AIN($_pin,m1), $AIN($_pin,qx1))}]
    if {$_pin eq $_near} {
        ain_rect $_n met3 $_lx1 $_uy1 $_vx2 $_uy2
    } else {
        # along the upper track to 'gap' before the near one's met2, down, along the lower
        set _sx2 [expr {$AIN($_near,m1) - $_g}]; set _sx1 [expr {$_sx2 - $_w}]
        if {$_sx1 < $_lx1 + $_w} { error "adc_inputs.tcl: the pads are too close for the far input's step down" }
        ain_rect $_n met3 $_lx1 $_uy1 $_sx2 $_uy2
        ain_rect $_n met3 $_sx1 $_dy1 $_sx2 $_uy2
        ain_rect $_n met3 $_sx1 $_dy1 $_vx2 $_dy2
    }
    set _vc(23) [ain_vias $_n $_v23 $AIN($_pin,m1) $_uy1 $AIN($_pin,m2) $_uy2]
    set _vc(34t) [ain_vias $_n $_v34 $_vx1 $_ly1 $_vx2 $_ly2]
    set _py1 [expr {$AIN($_pin,yc) - $_hw}]; set _py2 [expr {$AIN($_pin,yc) + $_hw}]
    ain_rect $_n met4 $_vx1 $_py1 $_vx2 $_ly2
    set _bx1 $_vx1; set _bx2 $_vx2
    # the bottom leg to the macro, and the pin-height piece into the pin
    ain_rect $_n met3 $_bx1 $_py1 $_xend $_py2
    set _vc(34b) [ain_vias $_n $_v34 $_bx1 $_py1 $_bx2 $_py2]
    create_shape -net $_n -layer met3 -rect [list [expr {$_xend - 0.5}] $AIN($_pin,py1) $AIN($_pin,px2) $AIN($_pin,py2)] -shape stripe -status fixed
    set AIN($_pin,vias) [list $_vc(23) $_vc(34t) $_vc(34b)]
    puts "adc_inputs.tcl: $_pin ($_n): met2 x $AIN($_pin,m1)-$AIN($_pin,m2); met3 y $_ly1-$_ly2; met4 x $_vx1-$_vx2; met3 into the pin at y $AIN($_pin,yc); vias $_v23 x$_vc(23), $_v34 x$_vc(34t) and x$_vc(34b)"
    set_db [get_db nets $_n] .skip_routing true
}
# the same number of cuts at each layer change on both, or the vias would differ
foreach _i {0 1 2} {
    if {[lindex $AIN(vinp,vias) $_i] != [lindex $AIN(vinn,vias) $_i]} {
        puts "adc_inputs.tcl: note: via counts differ between the inputs: vinp $AIN(vinp,vias), vinn $AIN(vinn,vias)"
        break
    }
}
set adc_input_nets [list $AIN(vinp,net) $AIN(vinn,net)]
