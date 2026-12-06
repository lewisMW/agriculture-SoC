# =====================================================================
# adc_inputs.tcl -- the ADC's two analog inputs, from the frame's pads to every ADC
# macro's vinp and vinn pins, drawn here as fixed wires: wide, and for each macro
# the two inputs of the same resistance. Sourced by power_plan.tcl, after the grid
# and before its DRC check; the nets are then left alone by NanoRoute
# (skip_routing) and by the optimiser (dont_touch, floorplan.tcl).
#
# Why: routed as ordinary signals (6 Dec build) the inputs were 0.14 um wires over
# 1.1 and 1.4 mm on met1 to met3, 802 and 1244 ohm from pin to pin, with 120 and
# 147 fF (signoff/run_signal_reff.sh). The frame adds 150 ohm in each pad, between
# the pad and its analog_io pin (the ESD pins are kept: these inputs come from off
# the chip).
#
# The layout (the user's plan for several macros, 6 Dec), every input alike:
#   - from the pad's pin (top edge): met2 down to a met3 patch right under it, above
#     the rows and under the core ring (y 4755.02-4765.02), and the patch across to
#     a free band of the grid near the pad;
#   - met4 down that band (ADC_IN_DROP_W wide) to the trunk;
#   - the trunk: two met5 wires, one per input, ADC_IN_TRUNK_W wide, side by side in
#     one free met5 band (ADC_IN_TRUNK_BAND) between the macros' rings (tops at
#     y 4200.92) and the vccd2/vssd2 runs (from band 107), above the reference's
#     trunk (power_plan.tcl, band 104); each runs from the leftmost macro's stems to
#     its pad's drop. A wire on met5 blocks no signal routing (signals stop at met4);
#   - for each macro, two met4 stems in the free band of the grid left of its rings
#     (the last band that ends 2 um before its outer ring), from the trunk down to
#     the heights of the macro's vinp and vinn pins (read from its LEF: they must be
#     on the macro's left edge), then met3 under its three rings' met4 sides into
#     the pins, ADC_IN_LEG_W wide, the last ADC_IN_TAPER um at the pin's own height
#     (the macro's met3 obstruction covers its whole left edge but the pins).
# Matching, for each macro on its own (the user's plan: within one ADC only): the
# two inputs' paths differ in their trunk runs (the pads are 257 um apart, and each
# macro taps the trunk at its own place), their stems (the pins' heights differ;
# the trunk's two wires too) and their legs. By squares (the technology LEF's sheet
# resistances), the input with the smaller resistance gets the narrower stem, so
# that the two come out equal; the other's stem is ADC_IN_STEM_W. Vias are arrays
# of single-cut vias under every overlap and not counted in the matching (each
# array is a fraction of an ohm, the same arrays on both inputs).
#
# Every rectangle is checked before it is drawn: no special wire of another net may
# be in its way (the signal routing comes later and goes round).
# =====================================================================
set ADC_IN_TRUNK_BAND 105     ;# met5, y 4278.43-4298.43
set ADC_IN_TRUNK_W    8.0     ;# the two trunk wires, 4 um apart in the 20 um band
set ADC_IN_DROP_W     10.0    ;# the pads' met4 drops
set ADC_IN_STEM_W     7.0     ;# the stems (the wider of a macro's two), two in one 20 um band
set ADC_IN_LEG_W      5.0     ;# the met3 legs into the pins
set ADC_IN_TAPER      1.0     ;# length of the pin-height piece at the macro
set ADC_IN_STEM_MIN   2.0     ;# the narrowest a stem may be made for matching

set _ain_pins {vinp vinn}
lassign [lindex [get_db $sar_afe_inst .bbox] 0] _a0x1

# ---- the nets and the pads ------------------------------------------------------
foreach _pin $_ain_pins {
    set _p [get_db $sar_afe_inst .pins */$_pin]
    if {$_p eq ""} { error "adc_inputs.tcl: ADC macro 0 has no $_pin pin" }
    set _net [get_db $_p .net.name]
    set AIN($_pin,net) $_net
    foreach _inst $adc_insts {
        if {[get_db [get_db $_inst .pins */$_pin] .net.name] ne $_net} { error "adc_inputs.tcl: [get_db $_inst .name]/$_pin is not on $_net" }
    }
    # the port: the frame's pin, met2 on the top edge
    set _port [get_db ports $_net]
    if {[llength $_port] != 1} { error "adc_inputs.tcl: $_pin's net $_net is not a port's own net" }
    set _rq {}
    foreach _ls [get_db $_port .physical_pins.layer_shapes] {
        if {[get_db $_ls .layer.name] eq "met2"} { set _rq [lindex [get_db $_ls .shapes.rect] 0] }
    }
    if {$_rq eq ""} { error "adc_inputs.tcl: port $_net has no met2 pin" }
    lassign $_rq AIN($_pin,qx1) _qy1 AIN($_pin,qx2) _qy2
    if {$_qy1 < $_die_y2 - 1.0} { error "adc_inputs.tcl: port $_net is not on the top edge (y $_qy1)" }
    set AIN($_pin,qxc) [expr {($AIN($_pin,qx1) + $AIN($_pin,qx2)) / 2.0}]
}
set _rowtop [lindex $OF_CORE 3]

# ---- sheet resistances ------------------------------------------------------------
# from the technology LEF (config.tcl's BASE_LEF, first file: RESISTANCE RPERSQ of
# each layer; the database does not keep it)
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
foreach _l {met2 met3 met4 met5} { set RS($_l) [ain_rsq $_l] }

# ---- shapes -------------------------------------------------------------------------
# A rectangle of a net, after checking that no special wire of another net is on that
# layer within 1 um of it (the bands keep 2 um from the stripes; the rule itself, 0.4 um
# beside a wire 3 um or wider on met3/met4, 1.6 um on met5, is check_drc's, in
# power_plan.tcl after this script).
proc ain_rect {net layer x1 y1 x2 y2} {
    set box [list [expr {$x1 - 1.0}] [expr {$y1 - 1.0}] [expr {$x2 + 1.0}] [expr {$y2 + 1.0}]]
    foreach o [get_obj_in_area -areas [list $box] -layers $layer -obj_type special_wire] {
        if {[get_db $o .net.name] ne $net} {
            error "adc_inputs.tcl: $net $layer [list $x1 $y1 $x2 $y2]: [get_db $o .net.name] [get_db $o .shape] at [get_db $o .rect] is in the way"
        }
    }
    create_shape -net $net -layer $layer -rect [list $x1 $y1 $x2 $y2] -shape stripe -status fixed
}
# An array of single-cut vias filling the box, `edge` um in from its edges, `pitch`
# apart; returns the number placed.
proc ain_vias {net viadef x1 y1 x2 y2 {pitch 0.6} {edge 0.3}} {
    set n 0
    for {set x [expr {$x1 + $edge}]} {$x <= $x2 - $edge + 1e-6} {set x [expr {$x + $pitch}]} {
        for {set y [expr {$y1 + $edge}]} {$y <= $y2 - $edge + 1e-6} {set y [expr {$y + $pitch}]} {
            create_via -net $net -via_def $viadef -location [list [format %.3f $x] [format %.3f $y]] -shape stripe -status fixed
            incr n
        }
    }
    if {$n == 0} { error "adc_inputs.tcl: no $viadef fits in $x1 $y1 $x2 $y2" }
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
set _v45 [ain_viadef met4 met5]
# via4 (met4-met5): 0.8 um cut, 0.8 um apart, 0.31 um enclosure (technology LEF)
set _v45_pitch 1.6; set _v45_edge 0.8

# ---- the bands -------------------------------------------------------------------------
# every met4 band already used by the ADC's wires (instance 0's: reference 72, vccd2
# 65, vssd2 66, stems 64, and the same 14 bands per 560 um for the others), so that
# the pads' drops take free ones
lassign [grid_band met4 0] _b0 _b0e
set _stem_band {}
set _used {}
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    lassign [lindex [get_db $_inst .bbox] 0] _kx1 _ky1 _kx2 _ky2
    set _dk [expr {int(round(($_a0x1 - $_kx1) / 40.0))}]
    lassign [blockring_seg vccd2 left $_k] _ox1
    # the stems' band: the last one that ends 2 um or more before the outer ring
    set _bk [expr {int(floor(($_ox1 - 2.0 - $_b0e) / 40.0))}]
    lappend _stem_band $_bk
    foreach _u [list $_bk [expr {65 - $_dk}] [expr {66 - $_dk}] [expr {72 - $_dk}]] { lappend _used $_u }
    # the macro's pins: met3, on its left edge
    foreach _pin $_ain_pins {
        set _rq {}
        foreach _ls [get_db [get_db $_inst .pins */$_pin] .base_pin.physical_pins.layer_shapes] {
            if {[get_db $_ls .layer.name] eq "met3"} { set _rq [lindex [get_db $_ls .shapes.rect] 0] }
        }
        if {$_rq eq ""} { error "adc_inputs.tcl: ADC macro $_k's $_pin has no met3 shape" }
        lassign $_rq _x1 _y1 _x2 _y2
        if {$_x1 != 0.0} { error "adc_inputs.tcl: ADC macro $_k's $_pin is not on its left edge (x $_x1)" }
        set AIN($_k,$_pin,py1) [expr {$_ky1 + $_y1}]
        set AIN($_k,$_pin,py2) [expr {$_ky1 + $_y2}]
        set AIN($_k,$_pin,px2) [expr {$_kx1 + $_x2}]
        set AIN($_k,$_pin,yc)  [expr {($AIN($_k,$_pin,py1) + $AIN($_k,$_pin,py2)) / 2.0}]
    }
    set AIN($_k,ax1) $_kx1
}
# the pads' drops: the free band whose middle is nearest the pin, not in _used
foreach _pin $_ain_pins {
    set _cb [expr {round(($AIN($_pin,qxc) - $_b0 - 10.0) / 40.0)}]
    set _pick ""
    foreach _d {0 -1 1 -2 2 -3 3} {
        set _kb [expr {$_cb + $_d}]
        if {[lsearch -exact $_used $_kb] < 0} { set _pick $_kb; break }
    }
    if {$_pick eq ""} { error "adc_inputs.tcl: no free met4 band near $_pin's pad (x $AIN($_pin,qxc))" }
    lappend _used $_pick
    lassign [grid_band met4 $_pick] _d1 _d2
    set _dc [expr {($_d1 + $_d2) / 2.0}]
    set AIN($_pin,dx1) [expr {$_dc - $ADC_IN_DROP_W / 2.0}]
    set AIN($_pin,dx2) [expr {$_dc + $ADC_IN_DROP_W / 2.0}]
    set AIN($_pin,dxc) $_dc
    set AIN($_pin,dband) $_pick
}
# the trunk's two wires: the input whose pad is further left on the lower one
lassign [grid_band met5 $ADC_IN_TRUNK_BAND] _t1 _t2
if {$AIN(vinn,qxc) < $AIN(vinp,qxc)} { set _lo vinn; set _hi vinp } else { set _lo vinp; set _hi vinn }
set AIN($_lo,ty1) $_t1;                                   set AIN($_lo,ty2) [expr {$_t1 + $ADC_IN_TRUNK_W}]
set AIN($_hi,ty1) [expr {$_t2 - $ADC_IN_TRUNK_W}];        set AIN($_hi,ty2) $_t2
if {$AIN($_lo,ty2) + 1.6 > $AIN($_hi,ty1)} { error "adc_inputs.tcl: the trunk's two wires do not fit band $ADC_IN_TRUNK_BAND" }
foreach _pin $_ain_pins { set AIN($_pin,tyc) [expr {($AIN($_pin,ty1) + $AIN($_pin,ty2)) / 2.0}] }
if {$_t1 < 4200.92 + 20.0} { error "adc_inputs.tcl: the trunk band (y $_t1) comes within 20 um of the rings' tops" }

# ---- the pads' ends: met2, the met3 patch, the drop ------------------------------
# the patch: a 10 um strip right under the pins (the met2 from the pin is as narrow as
# the pin, 0.64 um: 0.2 ohm per um), its top where the reference's is (4765.02)
set _py2 [expr {$_die_y2 - 1.61}]; set _py1 [expr {$_py2 - 10.0}]
foreach _pin $_ain_pins {
    set _n $AIN($_pin,net)
    # met2 at the pin: 2.4 um round it where no other port's met2 pin is within 2 um
    set _qc $AIN($_pin,qxc)
    set _m1 [expr {min($AIN($_pin,qx1), $_qc - 1.2)}]
    set _m2 [expr {max($AIN($_pin,qx2), $_qc + 1.2)}]
    foreach _p [get_db ports] {
        if {[get_db $_p .name] eq $_n} continue
        foreach _ls [get_db $_p .physical_pins.layer_shapes] {
            if {[get_db $_ls .layer.name] ne "met2"} continue
            foreach _rr [get_db $_ls .shapes.rect] {
                lassign $_rr _px1 _qy1 _px2 _qy2
                if {$_qy2 > $_rowtop && $_px2 > $_m1 - 2.0 && $_px1 < $_m2 + 2.0} { set _m1 $AIN($_pin,qx1); set _m2 $AIN($_pin,qx2) }
            }
        }
    }
    ain_rect $_n met2 $_m1 $_py1 $_m2 $_die_y2
    ain_rect $_n met3 [expr {min($_m1, $AIN($_pin,dx1))}] $_py1 [expr {max($_m2, $AIN($_pin,dx2))}] $_py2
    ain_rect $_n met4 $AIN($_pin,dx1) $AIN($_pin,ty1) $AIN($_pin,dx2) $_py2
    set _c23 [ain_vias $_n $_v23 $_m1 $_py1 $_m2 $_py2]
    set _c34 [ain_vias $_n $_v34 $AIN($_pin,dx1) $_py1 $AIN($_pin,dx2) $_py2]
    set _c45 [ain_vias $_n $_v45 $AIN($_pin,dx1) $AIN($_pin,ty1) $AIN($_pin,dx2) $AIN($_pin,ty2) $_v45_pitch $_v45_edge]
    # its resistance by squares, from the pin to the trunk's centre line (the met2 down
    # to the patch's middle; the patch across; the drop)
    set _pyc [expr {($_py1 + $_py2) / 2.0}]
    set AIN($_pin,r_pad) [expr {$RS(met2) * ($_die_y2 - $_pyc) / ($_m2 - $_m1)
        + $RS(met3) * abs($AIN($_pin,dxc) - $_qc) / ($_py2 - $_py1)
        + $RS(met4) * ($_pyc - $AIN($_pin,tyc)) / $ADC_IN_DROP_W}]
    puts "adc_inputs.tcl: $_pin ($_n): pad met2 x $_m1-$_m2, met3 patch y $_py1-$_py2, met4 drop in band $AIN($_pin,dband) (x $AIN($_pin,dx1)-$AIN($_pin,dx2)) to the trunk at y $AIN($_pin,ty1)-$AIN($_pin,ty2); vias $_v23 x$_c23, $_v34 x$_c34, $_v45 x$_c45"
    set_db [get_db nets $_n] .skip_routing true
}

# ---- per macro: the stems and the legs, matched ---------------------------------
array unset _ai_xmin
array unset _ai_tap
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    lassign [grid_band met4 [lindex $_stem_band $_k]] _sb1 _sb2
    # the stem on the band's left side carries the input whose pin is lower: each leg
    # then passes under the other's stem only away from that stem's own leg
    if {$AIN($_k,vinn,yc) < $AIN($_k,vinp,yc)} { set _left vinn; set _right vinp } else { set _left vinp; set _right vinn }
    set _xend [expr {$AIN($_k,ax1) - $ADC_IN_TAPER}]
    # by squares at full width, then the smaller one narrowed
    foreach _pin $_ain_pins {
        set _ai_sxc($_pin) [expr {$_pin eq $_left ? $_sb1 + $ADC_IN_STEM_W / 2.0 : $_sb2 - $ADC_IN_STEM_W / 2.0}]
        set _ai_lstem($_pin) [expr {$AIN($_pin,tyc) - $AIN($_k,$_pin,yc)}]
        set _ai_rest($_pin) [expr {$AIN($_pin,r_pad)
            + $RS(met5) * abs($AIN($_pin,dxc) - $_ai_sxc($_pin)) / $ADC_IN_TRUNK_W
            + $RS(met3) * ($_xend - $_ai_sxc($_pin)) / $ADC_IN_LEG_W}]
        set _ai_rtot($_pin) [expr {$_ai_rest($_pin) + $RS(met4) * $_ai_lstem($_pin) / $ADC_IN_STEM_W}]
    }
    if {$_ai_rtot(vinp) < $_ai_rtot(vinn)} { set _sm vinp; set _bg vinn } else { set _sm vinn; set _bg vinp }
    # R_sm = rest_sm + rs4 * L_sm / w = R_bg
    set _w [expr {$RS(met4) * $_ai_lstem($_sm) / ($_ai_rtot($_bg) - $_ai_rest($_sm))}]
    if {$_w < $ADC_IN_STEM_MIN} { error "adc_inputs.tcl: ADC macro $_k: matching would need a [format %.2f $_w] um stem for $_sm ($ADC_IN_STEM_MIN at least): the routes need another shape" }
    # on the manufacturing grid (5 nm): to 0.01 um, which moves the match by milliohms
    set _w [expr {round(min($_w, $ADC_IN_STEM_W) * 100.0) / 100.0}]
    set _ai_sw($_sm) $_w; set _ai_sw($_bg) $ADC_IN_STEM_W
    # each stem stays on its side of the band
    set _ai_sx1($_left)  $_sb1;                              set _ai_sx2($_left)  [expr {$_sb1 + $_ai_sw($_left)}]
    set _ai_sx2($_right) $_sb2;                              set _ai_sx1($_right) [expr {$_sb2 - $_ai_sw($_right)}]
    foreach _pin $_ain_pins {
        set _n $AIN($_pin,net)
        set _ly1 [expr {$AIN($_k,$_pin,yc) - $ADC_IN_LEG_W / 2.0}]
        set _ly2 [expr {$AIN($_k,$_pin,yc) + $ADC_IN_LEG_W / 2.0}]
        # the stem: from the trunk wire's top down to the leg's bottom
        ain_rect $_n met4 $_ai_sx1($_pin) $_ly1 $_ai_sx2($_pin) $AIN($_pin,ty2)
        set _c45 [ain_vias $_n $_v45 $_ai_sx1($_pin) $AIN($_pin,ty1) $_ai_sx2($_pin) $AIN($_pin,ty2) $_v45_pitch $_v45_edge]
        # the leg under the rings, and the pin-height piece into the pin
        ain_rect $_n met3 $_ai_sx1($_pin) $_ly1 $_xend $_ly2
        set _c34 [ain_vias $_n $_v34 $_ai_sx1($_pin) $_ly1 $_ai_sx2($_pin) $_ly2]
        create_shape -net $_n -layer met3 -rect [list [expr {$_xend - 0.5}] $AIN($_k,$_pin,py1) $AIN($_k,$_pin,px2) $AIN($_k,$_pin,py2)] -shape stripe -status fixed
        set AIN($_k,$_pin,r) [expr {$_ai_rest($_pin) + $RS(met4) * $_ai_lstem($_pin) / $_ai_sw($_pin)}]
        lappend _ai_xmin($_pin) $_ai_sx1($_pin)
        set _ai_tap($_k,$_pin) [list $_ai_sx1($_pin) $_ai_sx2($_pin)]
        puts [format "adc_inputs.tcl: ADC macro %d %s: stem x %.2f-%.2f (%.2f um wide) from y %.2f, met3 into the pin at y %.2f; vias %s x%d, %s x%d" \
            $_k $_pin $_ai_sx1($_pin) $_ai_sx2($_pin) $_ai_sw($_pin) $AIN($_pin,ty2) $AIN($_k,$_pin,yc) $_v45 $_c45 $_v34 $_c34]
    }
    puts [format "adc_inputs.tcl: ADC macro %d: by squares from the wrapper's pin (sheet resistance only; vias, the pin-height end and the frame's 150 ohm not counted): vinp %.3f ohm, vinn %.3f ohm" \
        $_k $AIN($_k,vinp,r) $AIN($_k,vinn,r)]
}
# the trunk's wires: from the leftmost stem to the pad's drop or the rightmost stem
foreach _pin $_ain_pins {
    set _n $AIN($_pin,net)
    set _x1 [tcl::mathfunc::min {*}$_ai_xmin($_pin) $AIN($_pin,dx1)]
    set _x2 $AIN($_pin,dx2)
    for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} { set _x2 [expr {max($_x2, [lindex $_ai_tap($_k,$_pin) 1])}] }
    ain_rect $_n met5 $_x1 $AIN($_pin,ty1) $_x2 $AIN($_pin,ty2)
    puts [format "adc_inputs.tcl: %s trunk: met5 x %.2f-%.2f, y %.2f-%.2f" $_pin $_x1 $_x2 $AIN($_pin,ty1) $AIN($_pin,ty2)]
}
set adc_input_nets [list $AIN(vinp,net) $AIN(vinn,net)]
