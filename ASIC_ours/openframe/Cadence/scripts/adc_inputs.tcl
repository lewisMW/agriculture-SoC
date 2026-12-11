# =====================================================================
# adc_inputs.tcl -- the ADCs' analog inputs, from the frame's pads to every ADC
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
# Input pairs (7 Dec): the macros' vinp/vinn nets group them into pairs, a pair per
# two pads (RTL: ADC_VINP[k]/ADC_VINN[k], pair k feeding instances 2k and 2k+1):
# pair 0 is analog_io[16]/[17] on the top edge, pair 1 analog_io[12]/[13] on the
# right edge. Each pair has its own met5 trunk (ADC_IN_TRUNK_BANDS, in the order the
# pairs first appear among the instances), and its pads' end is drawn by the pads'
# side:
#   top edge (met2 pins): met2 down to a met3 patch right under the pin, above the
#     rows and under the core ring (y 4755.02-4765.02), the patch across to a free
#     met4 band of the grid near the pad, and met4 (ADC_IN_DROP_W) down that band to
#     the trunk;
#   right edge (met3 pins, beside the rows): met3 from the pin, ADC_IN_NECK_W at the
#     pin's height for ADC_IN_NECK_L, then ADC_IN_LEG_W, to a met4 riser up to the
#     trunk. The rows reach the core edge there, and the rails' via stacks put met3
#     pads (0.48 um tall, one per rail of the net) on every met4 stripe of the grid
#     and on the core ring's rail ends: where the leg crosses such a column it
#     narrows (ADC_IN_NECK_W, at least ADC_IN_CROSS_MIN) into a window between the
#     pads, read from the database. The risers take the free met4 gaps between the
#     macros' rings and the core ring, nearest the pads first, the upper pad's
#     nearest; so no leg passes under the other input's riser.
# The trunk: two met5 wires, one per input, ADC_IN_TRUNK_W wide, side by side in a
# free met5 band between the macros' rings (tops at y 4200.92) and the vccd2/vssd2
# runs (from band 107), above the reference's trunk (power_plan.tcl, band 104); each
# runs from the pair's leftmost macro's stems to its pad's drop or riser. A wire on
# met5 blocks no signal routing (signals stop at met4).
# For each macro: two met4 stems in the free band of the grid left of its rings (the
# last band that ends 2 um before its outer ring), from its pair's trunk down to the
# heights of the macro's vinp and vinn pins (read from its LEF: they must be on the
# macro's left edge), then met3 under its three rings' met4 sides into the pins,
# ADC_IN_LEG_W wide, the last ADC_IN_TAPER um at the pin's own height (the macro's
# met3 obstruction covers its whole left edge but the pins).
# Matching, for each macro on its own (the user's plan: within one ADC only): the
# two inputs' paths differ in their pads' ends, their trunk runs (each macro taps the
# trunk at its own place), their stems (the pins' heights differ; the trunk's two
# wires too) and their legs. By squares (the technology LEF's sheet resistances),
# the input with the smaller resistance gets the narrower stem, so that the two come
# out equal; the other's stem is ADC_IN_STEM_W. Vias are arrays of single-cut vias
# under every overlap and not counted in the matching (each array is a fraction of
# an ohm, the same arrays on both inputs).
#
#
# Six converters (8 Dec): instances 4 and 5 have a pair each (pads 22/23 on the top
# edge, pads 10/11 on the right edge) and stand under instances 1 and 0
# (floorplan.tcl's ADC_BELOW). The trunk of a pair whose macros stand under others
# is not above the top row but in the gap between the two rows: the free met5 band
# there that is 20 um from the rings above and below (band 84, y 3438.43-3458.43).
# Everything else is as for the top row, and drawn by the same code: a top pad's
# met4 drop runs on down to that band (pads 22/23: bands 4 and 10, left of every
# macro and above the instruction memory), a right pad's leg and riser reach it from
# beside the lower macro (pad 11 stands at the gap's own height), the stems run from
# it down the lower macro's own band. The two pairs share the band: they are 580 um
# apart along it, and every rectangle is checked against the other's.
#
# Every rectangle is checked before it is drawn: no special wire or special via of
# another net may be in its way (the signal routing comes later and goes round).
# =====================================================================
set ADC_IN_TRUNK_BANDS {105 106} ;# met5 band of each pair's trunk (the top row's pairs); 105: y 4278.43-4298.43
set ADC_IN_TRUNK_W    8.0     ;# the two trunk wires, 4 um apart in the 20 um band
set ADC_IN_DROP_W     10.0    ;# the pads' met4 drops and risers (risers: at most)
set ADC_IN_STEM_W     7.0     ;# the stems (the wider of a macro's two), two in one 20 um band
set ADC_IN_LEG_W      5.0     ;# the met3 legs into the pins, and from the right-edge pads
set ADC_IN_TAPER      1.0     ;# length of the pin-height piece at the macro
set ADC_IN_STEM_MIN   2.0     ;# the narrowest a stem may be made for matching
set ADC_IN_NECK_W     2.0     ;# right-edge pads: met3 at the pin, and across a via column
set ADC_IN_NECK_L     12.0    ;# right-edge pads: length of the pin-height piece
set ADC_IN_CROSS_MIN  1.0     ;# the narrowest a crossing of a via column may be
set ADC_IN_SPACE      0.4     ;# met3/met4 kept from other nets' shapes (rules: 0.3, 0.4 beside 3 um)

set _ain_pins {vinp vinn}
# The two inputs by these names here (the pairs' keys); a macro's own pin of each:
# vp/vn on the macros on the core (sar_macro*), vinp/vinn on the old sar_afe.
proc ain_mpin {inst pin} {
    if {[llength [get_db $inst .pins */vp]] == 1} { return [dict get {vinp vp vinn vn} $pin] }
    return $pin
}
lassign [lindex [get_db $sar_afe_inst .bbox] 0] _a0x1
set _rowtop [lindex $OF_CORE 3]

# ---- shapes -------------------------------------------------------------------------
# Every special wire and special via shape on a layer in a box: {net x1 y1 x2 y2}.
proc ain_shapes {layer box} {
    set out {}
    foreach o [get_obj_in_area -areas [list $box] -layers $layer -obj_type special_wire] {
        set r [get_db $o .rect]
        if {[llength $r] == 1} { set r [lindex $r 0] }
        lappend out [concat [list [get_db $o .net.name]] $r]
    }
    foreach o [get_obj_in_area -areas [list $box] -layers $layer -obj_type special_via] {
        set vd [get_db $o .via_def]
        if {[get_db $vd .bottom_layer.name] eq $layer} { set rs [get_db $vd .bottom_rects] } elseif {[get_db $vd .top_layer.name] eq $layer} { set rs [get_db $vd .top_rects] } else continue
        set pt [get_db $o .point]
        if {[llength $pt] == 1} { set pt [lindex $pt 0] }
        lassign $pt px py
        foreach r $rs {
            lassign $r a b c d
            lappend out [list [get_db $o .net.name] [expr {$px + $a}] [expr {$py + $b}] [expr {$px + $c}] [expr {$py + $d}]]
        }
    }
    return $out
}
# A rectangle of a net, after checking that no special wire of another net is on that
# layer within `margin` um of it (the bands keep 2 um from the stripes), nor a special
# via's shape within ADC_IN_SPACE (the rule itself, 0.4 um beside a wire 3 um or wider
# on met3/met4, 1.6 um on met5, is check_drc's, in power_plan.tcl after this script).
proc ain_rect {net layer x1 y1 x2 y2 {margin 1.0}} {
    global ADC_IN_SPACE
    # (less 1 nm: a clearance of exactly the margin is allowed, whatever the float rounding)
    set m [expr {max($margin, $ADC_IN_SPACE) - 0.001}]
    foreach s [ain_shapes $layer [list [expr {$x1 - $m}] [expr {$y1 - $m}] [expr {$x2 + $m}] [expr {$y2 + $m}]]] {
        lassign $s n a b c d
        if {$n eq $net} continue
        if {$a < $x2 + $m && $c > $x1 - $m && $b < $y2 + $m && $d > $y1 - $m} {
            error "adc_inputs.tcl: $net $layer [list $x1 $y1 $x2 $y2]: a shape of $n at [list $a $b $c $d] is in the way"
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
# to the manufacturing grid (5 nm)
proc ain_g {v} { return [expr {round($v * 200.0) / 200.0}] }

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

# ---- the pairs, their nets and pads -------------------------------------------------
# AIN(p<p>,<pin>,...) a pair's input; AIN(<k>,<pin>,...) macro k's pin.
array unset AIN
set _ai_keys {}
array unset _ai_mac
array unset _ai_pair
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    set _nets {}
    foreach _pin $_ain_pins {
        set _p [get_db $_inst .pins */[ain_mpin $_inst $_pin]]
        if {$_p eq ""} { error "adc_inputs.tcl: ADC macro $_k has no [ain_mpin $_inst $_pin] pin" }
        lappend _nets [get_db $_p .net.name]
    }
    set _pp [lsearch -exact $_ai_keys $_nets]
    if {$_pp < 0} {
        foreach _n $_nets { foreach _kk $_ai_keys { if {[lsearch -exact $_kk $_n] >= 0} { error "adc_inputs.tcl: net $_n is in two input pairs ($_kk, $_nets)" } } }
        lappend _ai_keys $_nets; set _pp [expr {[llength $_ai_keys] - 1}]; set _ai_mac($_pp) {}
        foreach _pin $_ain_pins _n $_nets { set AIN(p$_pp,$_pin,net) $_n }
    }
    lappend _ai_mac($_pp) $_k
    set _ai_pair($_k) $_pp
}
set _npairs [llength $_ai_keys]
# Each pair's trunk band. A pair of the top row takes the next of ADC_IN_TRUNK_BANDS.
# A pair whose macros stand under others (adc_above, floorplan.tcl) takes the highest
# free met5 band of the grid that lies 20 um or more above its macros' rings and
# 20 um or more below the rings of the macros above them.
if {![array exists adc_above]} { array set adc_above {} }
set _ai_next 0
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    set _low {}
    foreach _k $_ai_mac($_pp) { lappend _low [info exists adc_above($_k)] }
    if {[llength [lsort -unique $_low]] != 1} { error "adc_inputs.tcl: input pair $_pp feeds macros of both rows ($_ai_mac($_pp)); one trunk cannot serve them" }
    if {[lindex $_low 0]} {
        set _ylo -1e9; set _yhi 1e9
        foreach _k $_ai_mac($_pp) {
            set _ylo [expr {max($_ylo, [lindex $adc_ringbox($_k) 3])}]
            set _yhi [expr {min($_yhi, [lindex $adc_ringbox($adc_above($_k)) 1])}]
        }
        lassign [grid_band met5 0] _m0 _m0e
        set _kb [expr {int(floor(($_yhi - 20.0 - $_m0e) / 40.0))}]
        lassign [grid_band met5 $_kb] _t1 _t2
        if {$_t1 < $_ylo + 20.0} { error "adc_inputs.tcl: input pair $_pp (macros $_ai_mac($_pp), under others): no free met5 band 20 um from the rings below (to y $_ylo) and above (from y $_yhi)" }
        set AIN(p$_pp,band) $_kb
    } else {
        if {$_ai_next >= [llength $ADC_IN_TRUNK_BANDS]} { error "adc_inputs.tcl: more input pairs in the top row than ADC_IN_TRUNK_BANDS has trunk bands ($ADC_IN_TRUNK_BANDS)" }
        set AIN(p$_pp,band) [lindex $ADC_IN_TRUNK_BANDS $_ai_next]
        incr _ai_next
    }
}
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    set _sides {}
    foreach _pin $_ain_pins {
        set _net $AIN(p$_pp,$_pin,net)
        set _port [get_db ports $_net]
        if {[llength $_port] != 1} { error "adc_inputs.tcl: $_pin's net $_net is not a port's own net" }
        set _side ""
        foreach _ls [get_db $_port .physical_pins.layer_shapes] {
            set _ly [get_db $_ls .layer.name]
            lassign [lindex [get_db $_ls .shapes.rect] 0] _qx1 _qy1 _qx2 _qy2
            if {$_ly eq "met2" && $_qy1 >= $_die_y2 - 1.0} {
                set _side top
                set AIN(p$_pp,$_pin,qx1) $_qx1; set AIN(p$_pp,$_pin,qx2) $_qx2
                set AIN(p$_pp,$_pin,qxc) [expr {($_qx1 + $_qx2) / 2.0}]
            } elseif {$_ly eq "met3" && $_qx1 >= $_die_x2 - 1.0} {
                set _side right
                set AIN(p$_pp,$_pin,qy1) $_qy1; set AIN(p$_pp,$_pin,qy2) $_qy2
                set AIN(p$_pp,$_pin,qyc) [expr {($_qy1 + $_qy2) / 2.0}]
            }
        }
        if {$_side eq ""} { error "adc_inputs.tcl: port $_net has no met2 pin on the top edge nor a met3 pin on the right edge" }
        set AIN(p$_pp,side) $_side
        lappend _sides $_side
    }
    if {[lindex $_sides 0] ne [lindex $_sides 1]} { error "adc_inputs.tcl: pair $_pp's pads are on two edges ($_sides)" }
    puts "adc_inputs.tcl: input pair $_pp: $AIN(p$_pp,vinp,net) / $AIN(p$_pp,vinn,net), $AIN(p$_pp,side) edge, ADC macros $_ai_mac($_pp), trunk in met5 band $AIN(p$_pp,band)"
}

# ---- the macros' bands and pins ---------------------------------------------------------
# every met4 band already used by the ADC's wires (instance 0's: reference 72 and 73, the
# vccd2 and vssd2 drops (power_plan.tcl's _cd_k0 and _sd_k0: 64 and 65 for the macros
# on the core, 65 and 66 for the old macro's place), its stems, and the bands in the
# same places relative to the others), so that the top pads' drops take free ones
lassign [grid_band met4 0] _b0 _b0e
if {[info exists _cd_k0]} { set _ain_cd0 $_cd_k0; set _ain_sd0 $_sd_k0 } else { set _ain_cd0 65; set _ain_sd0 66 }
# the reference's feeder bands (power_plan.tcl: instance 0 has two since 8 Dec, 72 and 73;
# the same places are kept free beside the other macros too)
set _ain_ref {72}
if {[info exists ADC_VREF_FEEDERS] && [info exists _vk]} { set _ain_ref {}; foreach _o $ADC_VREF_FEEDERS { lappend _ain_ref [expr {$_vk + $_o}] } }
set _stem_band {}
set _used {}
# (and the vccd2/vssd2 risers of power_plan.tcl, which run the whole height: the left
# margin's bands 0 to 2 and the pair between two macros)
if {[info exists _vssd2_riser_bands] && [info exists _vssd2_mid_risers]} { set _used [concat 0 1 $_vssd2_riser_bands $_vssd2_mid_risers] }
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    lassign [lindex [get_db $_inst .bbox] 0] _kx1 _ky1 _kx2 _ky2
    set _dk [expr {int(round(($_a0x1 - $_kx1) / 40.0))}]
    lassign [blockring_seg vccd2 left $_k] _ox1
    # the stems' band: the last one that ends 2 um or more before the outer ring
    set _bk [expr {int(floor(($_ox1 - 2.0 - $_b0e) / 40.0))}]
    lappend _stem_band $_bk
    foreach _u [list $_bk [expr {$_ain_cd0 - $_dk}] [expr {$_ain_sd0 - $_dk}]] { lappend _used $_u }
    foreach _r $_ain_ref { lappend _used [expr {$_r - $_dk}] }
    # the macro's pins: met3, on its left edge
    foreach _pin $_ain_pins {
        set _rq {}
        foreach _ls [get_db [get_db $_inst .pins */[ain_mpin $_inst $_pin]] .base_pin.physical_pins.layer_shapes] {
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

# ---- the trunks' wires --------------------------------------------------------------
# two per pair in its band: for a top pair the input whose pad is further left on the
# lower one; for a right pair the lower pad's
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    lassign [grid_band met5 $AIN(p$_pp,band)] _t1 _t2
    if {$AIN(p$_pp,side) eq "top"} {
        if {$AIN(p$_pp,vinn,qxc) < $AIN(p$_pp,vinp,qxc)} { set _lo vinn; set _hi vinp } else { set _lo vinp; set _hi vinn }
    } else {
        if {$AIN(p$_pp,vinn,qyc) < $AIN(p$_pp,vinp,qyc)} { set _lo vinn; set _hi vinp } else { set _lo vinp; set _hi vinn }
    }
    set AIN(p$_pp,$_lo,ty1) $_t1;                             set AIN(p$_pp,$_lo,ty2) [expr {$_t1 + $ADC_IN_TRUNK_W}]
    set AIN(p$_pp,$_hi,ty1) [expr {$_t2 - $ADC_IN_TRUNK_W}];  set AIN(p$_pp,$_hi,ty2) $_t2
    if {$AIN(p$_pp,$_lo,ty2) + 1.6 > $AIN(p$_pp,$_hi,ty1)} { error "adc_inputs.tcl: the trunk's two wires do not fit band $AIN(p$_pp,band)" }
    foreach _pin $_ain_pins { set AIN(p$_pp,$_pin,tyc) [expr {($AIN(p$_pp,$_pin,ty1) + $AIN(p$_pp,$_pin,ty2)) / 2.0}] }
    foreach _q [array names adc_ringbox] {
        lassign $adc_ringbox($_q) _r1 _s1 _r2 _s2
        if {$_t1 < $_s2 + 20.0 && $_t2 > $_s1 - 20.0} { error "adc_inputs.tcl: the trunk band $AIN(p$_pp,band) (y $_t1-$_t2) comes within 20 um of ADC macro $_q's rings (y $_s1-$_s2)" }
    }
    set AIN(p$_pp,lo) $_lo; set AIN(p$_pp,hi) $_hi
}

# ---- top-edge pads: met2, the met3 patch, the drop ------------------------------------
# the drops: the free band whose middle is nearest the pin, not in _used
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    if {$AIN(p$_pp,side) ne "top"} continue
    foreach _pin $_ain_pins {
        set _cb [expr {round(($AIN(p$_pp,$_pin,qxc) - $_b0 - 10.0) / 40.0)}]
        set _pick ""
        foreach _d {0 -1 1 -2 2 -3 3} {
            set _kb [expr {$_cb + $_d}]
            if {[lsearch -exact $_used $_kb] < 0} { set _pick $_kb; break }
        }
        if {$_pick eq ""} { error "adc_inputs.tcl: no free met4 band near $_pin's pad (x $AIN(p$_pp,$_pin,qxc))" }
        lappend _used $_pick
        lassign [grid_band met4 $_pick] _d1 _d2
        set _dc [expr {($_d1 + $_d2) / 2.0}]
        set AIN(p$_pp,$_pin,dx1) [expr {$_dc - $ADC_IN_DROP_W / 2.0}]
        set AIN(p$_pp,$_pin,dx2) [expr {$_dc + $ADC_IN_DROP_W / 2.0}]
        set AIN(p$_pp,$_pin,dxc) $_dc
        set AIN(p$_pp,$_pin,dband) $_pick
    }
    # the patch: a 10 um strip right under the pins (the met2 from the pin is as narrow
    # as the pin, 0.64 um: 0.2 ohm per um), its top where the reference's is (4765.02)
    set _py2 [expr {$_die_y2 - 1.61}]; set _py1 [expr {$_py2 - 10.0}]
    foreach _pin $_ain_pins {
        set _n $AIN(p$_pp,$_pin,net)
        # met2 at the pin: 2.4 um round it where no other port's met2 pin is within 2 um
        set _qc $AIN(p$_pp,$_pin,qxc)
        set _m1 [expr {min($AIN(p$_pp,$_pin,qx1), $_qc - 1.2)}]
        set _m2 [expr {max($AIN(p$_pp,$_pin,qx2), $_qc + 1.2)}]
        foreach _p [get_db ports] {
            if {[get_db $_p .name] eq $_n} continue
            foreach _ls [get_db $_p .physical_pins.layer_shapes] {
                if {[get_db $_ls .layer.name] ne "met2"} continue
                foreach _rr [get_db $_ls .shapes.rect] {
                    lassign $_rr _px1 _qy1 _px2 _qy2
                    if {$_qy2 > $_rowtop && $_px2 > $_m1 - 2.0 && $_px1 < $_m2 + 2.0} { set _m1 $AIN(p$_pp,$_pin,qx1); set _m2 $AIN(p$_pp,$_pin,qx2) }
                }
            }
        }
        ain_rect $_n met2 $_m1 $_py1 $_m2 $_die_y2
        ain_rect $_n met3 [expr {min($_m1, $AIN(p$_pp,$_pin,dx1))}] $_py1 [expr {max($_m2, $AIN(p$_pp,$_pin,dx2))}] $_py2
        ain_rect $_n met4 $AIN(p$_pp,$_pin,dx1) $AIN(p$_pp,$_pin,ty1) $AIN(p$_pp,$_pin,dx2) $_py2
        set _c23 [ain_vias $_n $_v23 $_m1 $_py1 $_m2 $_py2]
        set _c34 [ain_vias $_n $_v34 $AIN(p$_pp,$_pin,dx1) $_py1 $AIN(p$_pp,$_pin,dx2) $_py2]
        set _c45 [ain_vias $_n $_v45 $AIN(p$_pp,$_pin,dx1) $AIN(p$_pp,$_pin,ty1) $AIN(p$_pp,$_pin,dx2) $AIN(p$_pp,$_pin,ty2) $_v45_pitch $_v45_edge]
        # its resistance by squares, from the pin to the trunk's centre line (the met2
        # down to the patch's middle; the patch across; the drop)
        set _pyc [expr {($_py1 + $_py2) / 2.0}]
        set AIN(p$_pp,$_pin,r_pad) [expr {$RS(met2) * ($_die_y2 - $_pyc) / ($_m2 - $_m1)
            + $RS(met3) * abs($AIN(p$_pp,$_pin,dxc) - $_qc) / ($_py2 - $_py1)
            + $RS(met4) * ($_pyc - $AIN(p$_pp,$_pin,tyc)) / $ADC_IN_DROP_W}]
        puts "adc_inputs.tcl: $_pin ($_n): pad met2 x $_m1-$_m2, met3 patch y $_py1-$_py2, met4 drop in band $AIN(p$_pp,$_pin,dband) (x $AIN(p$_pp,$_pin,dx1)-$AIN(p$_pp,$_pin,dx2)) to the trunk at y $AIN(p$_pp,$_pin,ty1)-$AIN(p$_pp,$_pin,ty2); vias $_v23 x$_c23, $_v34 x$_c34, $_v45 x$_c45"
        set_db [get_db nets $_n] .skip_routing true
    }
}

# ---- right-edge pads: met3 legs through the rails' via columns, met4 risers ----------
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    if {$AIN(p$_pp,side) ne "right"} continue
    # the strip between the macros' rings and the die edge, from below the lower pad
    # to the trunk: its free met4 gaps (other nets' met4 wires and via pads, ADC_IN_SPACE
    # and 2 um kept), right to left
    set _rx 0.0
    foreach _k [array names adc_ringbox] { set _rx [expr {max($_rx, [lindex $adc_ringbox($_k) 2])}] }
    set _ylo [expr {min($AIN(p$_pp,vinp,qyc), $AIN(p$_pp,vinn,qyc)) - $ADC_IN_LEG_W}]
    set _yhi [expr {max($AIN(p$_pp,vinp,ty2), $AIN(p$_pp,vinn,ty2))}]
    set _occ {}
    foreach _s [ain_shapes met4 [list $_rx $_ylo $_die_x2 $_yhi]] {
        lassign $_s _n _a _b _c _d
        if {$_c > $_rx && $_a < $_die_x2} { lappend _occ [list [expr {max($_a, $_rx)}] [expr {min($_c, $_die_x2)}]] }
    }
    lappend _occ [list [expr {$_rx - 1.0}] $_rx]
    set _occ [lsort -real -index 0 $_occ]
    set _gaps {}; set _xe [lindex $_occ 0 1]
    foreach _o [lrange $_occ 1 end] {
        lassign $_o _a _c
        if {$_a - $_xe >= 4.0 + 2.0 * $ADC_IN_SPACE + $ADC_IN_CROSS_MIN} { lappend _gaps [list [expr {$_xe + 2.0}] [expr {$_a - 2.0}]] }
        set _xe [expr {max($_xe, $_c)}]
    }
    set _gaps [lreverse $_gaps]
    if {[llength $_gaps] < 2} { error "adc_inputs.tcl: pair $_pp: [llength $_gaps] free met4 gap(s) between the rings (x $_rx) and the die edge for two risers: $_gaps" }
    # the upper pad takes the gap nearest the edge
    set _hi $AIN(p$_pp,hi); set _lo $AIN(p$_pp,lo)
    foreach _pin [list $_hi $_lo] _g [lrange $_gaps 0 1] {
        lassign $_g _g1 _g2
        set _w [expr {min($ADC_IN_DROP_W, $_g2 - $_g1)}]
        set _gc [expr {($_g1 + $_g2) / 2.0}]
        set AIN(p$_pp,$_pin,dx1) [ain_g [expr {$_gc - $_w / 2.0}]]
        set AIN(p$_pp,$_pin,dx2) [ain_g [expr {$_gc + $_w / 2.0}]]
        set AIN(p$_pp,$_pin,dxc) [expr {($AIN(p$_pp,$_pin,dx1) + $AIN(p$_pp,$_pin,dx2)) / 2.0}]
        set AIN(p$_pp,$_pin,dw) [expr {$AIN(p$_pp,$_pin,dx2) - $AIN(p$_pp,$_pin,dx1)}]
    }
    foreach _pin $_ain_pins {
        set _n $AIN(p$_pp,$_pin,net)
        set _yc $AIN(p$_pp,$_pin,qyc)
        set _xr1 $AIN(p$_pp,$_pin,dx1); set _xr2 $AIN(p$_pp,$_pin,dx2)
        # the neck's height: ADC_IN_NECK_W round the pin where no other port's met3 pin
        # is within 2 um, else the pin's own
        set _n1 [expr {min($AIN(p$_pp,$_pin,qy1), $_yc - $ADC_IN_NECK_W / 2.0)}]
        set _n2 [expr {max($AIN(p$_pp,$_pin,qy2), $_yc + $ADC_IN_NECK_W / 2.0)}]
        foreach _p [get_db ports] {
            if {[get_db $_p .name] eq $_n} continue
            foreach _ls [get_db $_p .physical_pins.layer_shapes] {
                if {[get_db $_ls .layer.name] ne "met3"} continue
                foreach _rr [get_db $_ls .shapes.rect] {
                    lassign $_rr _qx1 _qy1 _qx2 _qy2
                    if {$_qx2 > $_die_x2 - $ADC_IN_NECK_L - 2.0 && $_qy2 > $_n1 - 2.0 && $_qy1 < $_n2 + 2.0} { set _n1 $AIN(p$_pp,$_pin,qy1); set _n2 $AIN(p$_pp,$_pin,qy2) }
                }
            }
        }
        # the via columns between the riser and the neck, within 12 um of the pin: other
        # nets' met3 shapes grouped by x
        set _box [list $_xr1 [expr {$_yc - 12.0}] [expr {$_die_x2 - $ADC_IN_NECK_L}] [expr {$_yc + 12.0}]]
        set _obs {}
        foreach _s [ain_shapes met3 $_box] { if {[lindex $_s 0] ne $_n} { lappend _obs [lrange $_s 1 4] } }
        set _cols {}
        foreach _o [lsort -real -decreasing -index 2 $_obs] {
            lassign $_o _a _b _c _d
            if {[llength $_cols] && $_c >= [lindex $_cols end 0] - $ADC_IN_SPACE * 2.0} {
                lassign [lindex $_cols end] _cx1 _cx2 _ys
                set _cols [lreplace $_cols end end [list [expr {min($_cx1, $_a)}] $_cx2 [concat $_ys [list [list $_b $_d]]]]]
            } else {
                lappend _cols [list $_a $_c [list [list $_b $_d]]]
            }
        }
        if {[llength $_cols] && [lindex $_cols end 0] < $_xr2 + 1.0} { error "adc_inputs.tcl: $_pin ($_n): other nets' met3 shapes at x [lindex $_cols end 0] over the riser (x $_xr1-$_xr2)" }
        # the path, right to left: the window [w1 w2] at each step
        set _r 0.0
        set _w1 $_n1; set _w2 $_n2
        set _xa [expr {$_die_x2 - $ADC_IN_NECK_L}]
        ain_rect $_n met3 $_xa $_n1 $_die_x2 $_n2 0.4
        set _r [expr {$_r + $RS(met3) * $ADC_IN_NECK_L / ($_n2 - $_n1)}]
        set _desc "neck y [format %.2f-%.2f $_n1 $_n2]"
        foreach _col $_cols {
            lassign $_col _cx1 _cx2 _ys
            # the free windows of the column, ADC_IN_SPACE from its pads
            set _free {}; set _y [expr {$_yc - 12.0}]
            foreach _iv [lsort -real -index 0 $_ys] {
                lassign $_iv _b _d
                if {$_b - $ADC_IN_SPACE - $_y >= $ADC_IN_CROSS_MIN} { lappend _free [list $_y [expr {$_b - $ADC_IN_SPACE}]] }
                set _y [expr {max($_y, $_d + $ADC_IN_SPACE)}]
            }
            if {$_yc + 12.0 - $_y >= $ADC_IN_CROSS_MIN} { lappend _free [list $_y [expr {$_yc + 12.0}]] }
            # the window nearest the current one's middle, ADC_IN_NECK_W at most
            set _t [expr {($_w1 + $_w2) / 2.0}]; set _best ""; set _cost 1e9
            foreach _f $_free {
                lassign $_f _f1 _f2
                set _h [expr {min($ADC_IN_NECK_W, $_f2 - $_f1)}]
                set _c [expr {min(max($_t, $_f1 + $_h / 2.0), $_f2 - $_h / 2.0)}]
                if {abs($_c - $_t) < $_cost} { set _cost [expr {abs($_c - $_t)}]; set _best [list [ain_g [expr {$_c - $_h / 2.0}]] [ain_g [expr {$_c + $_h / 2.0}]]] }
            }
            if {$_best eq ""} { error "adc_inputs.tcl: $_pin ($_n): no window of $ADC_IN_CROSS_MIN um through the shapes at x $_cx1-$_cx2 near y $_yc" }
            lassign $_best _v1 _v2
            # the free stretch before the column: wide, joining the two windows
            set _sx1 [expr {$_cx2 + $ADC_IN_SPACE}]
            if {$_xa - $_sx1 > 0.01} {
                set _mid [expr {($_w1 + $_w2 + $_v1 + $_v2) / 4.0}]
                set _s1 [ain_g [expr {min($_w1, $_v1, $_mid - $ADC_IN_LEG_W / 2.0)}]]
                set _s2 [ain_g [expr {max($_w2, $_v2, $_mid + $ADC_IN_LEG_W / 2.0)}]]
                ain_rect $_n met3 $_sx1 $_s1 $_xa $_s2 0.4
                set _r [expr {$_r + $RS(met3) * ($_xa - $_sx1) / ($_s2 - $_s1)}]
            } else {
                set _sx1 $_xa
            }
            # the crossing
            set _xa [expr {$_cx1 - $ADC_IN_SPACE}]
            ain_rect $_n met3 $_xa $_v1 $_sx1 $_v2 0.4
            set _r [expr {$_r + $RS(met3) * ($_sx1 - $_xa) / ($_v2 - $_v1)}]
            append _desc ", across x [format %.2f-%.2f $_cx1 $_cx2] at y [format %.2f-%.2f $_v1 $_v2]"
            set _w1 $_v1; set _w2 $_v2
        }
        # the last stretch, onto the riser
        set _mid [expr {($_w1 + $_w2) / 2.0}]
        set _l1 [ain_g [expr {min($_w1, $_mid - $ADC_IN_LEG_W / 2.0)}]]
        set _l2 [ain_g [expr {max($_w2, $_mid + $ADC_IN_LEG_W / 2.0)}]]
        ain_rect $_n met3 $_xr1 $_l1 $_xa $_l2 0.4
        set _r [expr {$_r + $RS(met3) * ($_xa - $_xr2) / ($_l2 - $_l1)}]
        # the riser, from the leg's bottom to the trunk wire's top
        ain_rect $_n met4 $_xr1 $_l1 $_xr2 $AIN(p$_pp,$_pin,ty2)
        set _c34 [ain_vias $_n $_v34 $_xr1 $_l1 $_xr2 $_l2]
        set _c45 [ain_vias $_n $_v45 $_xr1 $AIN(p$_pp,$_pin,ty1) $_xr2 $AIN(p$_pp,$_pin,ty2) $_v45_pitch $_v45_edge]
        set AIN(p$_pp,$_pin,r_pad) [expr {$_r + $RS(met4) * ($AIN(p$_pp,$_pin,tyc) - ($_l1 + $_l2) / 2.0) / ($_xr2 - $_xr1)}]
        puts [format "adc_inputs.tcl: %s (%s): %s; met3 to the riser at y %.2f-%.2f; met4 riser x %.2f-%.2f to the trunk at y %.2f-%.2f; vias %s x%d, %s x%d; %.3f ohm to the trunk" \
            $_pin $_n $_desc $_l1 $_l2 $_xr1 $_xr2 $AIN(p$_pp,$_pin,ty1) $AIN(p$_pp,$_pin,ty2) $_v34 $_c34 $_v45 $_c45 $AIN(p$_pp,$_pin,r_pad)]
        set_db [get_db nets $_n] .skip_routing true
    }
}

# ---- per macro: the stems and the legs, matched ---------------------------------
array unset _ai_xmin
array unset _ai_tap
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _pp $_ai_pair($_k)
    lassign [grid_band met4 [lindex $_stem_band $_k]] _sb1 _sb2
    # the stem on the band's left side carries the input whose pin is lower: each leg
    # then passes under the other's stem only away from that stem's own leg
    if {$AIN($_k,vinn,yc) < $AIN($_k,vinp,yc)} { set _left vinn; set _right vinp } else { set _left vinp; set _right vinn }
    set _xend [expr {$AIN($_k,ax1) - $ADC_IN_TAPER}]
    # by squares at full width, then the smaller one narrowed
    foreach _pin $_ain_pins {
        set _ai_sxc($_pin) [expr {$_pin eq $_left ? $_sb1 + $ADC_IN_STEM_W / 2.0 : $_sb2 - $ADC_IN_STEM_W / 2.0}]
        set _ai_lstem($_pin) [expr {$AIN(p$_pp,$_pin,tyc) - $AIN($_k,$_pin,yc)}]
        set _ai_rest($_pin) [expr {$AIN(p$_pp,$_pin,r_pad)
            + $RS(met5) * abs($AIN(p$_pp,$_pin,dxc) - $_ai_sxc($_pin)) / $ADC_IN_TRUNK_W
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
        set _n $AIN(p$_pp,$_pin,net)
        set _ly1 [expr {$AIN($_k,$_pin,yc) - $ADC_IN_LEG_W / 2.0}]
        set _ly2 [expr {$AIN($_k,$_pin,yc) + $ADC_IN_LEG_W / 2.0}]
        # the stem: from the trunk wire's top down to the leg's bottom
        ain_rect $_n met4 $_ai_sx1($_pin) $_ly1 $_ai_sx2($_pin) $AIN(p$_pp,$_pin,ty2)
        set _c45 [ain_vias $_n $_v45 $_ai_sx1($_pin) $AIN(p$_pp,$_pin,ty1) $_ai_sx2($_pin) $AIN(p$_pp,$_pin,ty2) $_v45_pitch $_v45_edge]
        # the leg under the rings, and the pin-height piece into the pin
        ain_rect $_n met3 $_ai_sx1($_pin) $_ly1 $_xend $_ly2
        set _c34 [ain_vias $_n $_v34 $_ai_sx1($_pin) $_ly1 $_ai_sx2($_pin) $_ly2]
        create_shape -net $_n -layer met3 -rect [list [expr {$_xend - 0.5}] $AIN($_k,$_pin,py1) $AIN($_k,$_pin,px2) $AIN($_k,$_pin,py2)] -shape stripe -status fixed
        set AIN($_k,$_pin,r) [expr {$_ai_rest($_pin) + $RS(met4) * $_ai_lstem($_pin) / $_ai_sw($_pin)}]
        lappend _ai_xmin($_pp,$_pin) $_ai_sx1($_pin)
        set _ai_tap($_k,$_pin) [list $_ai_sx1($_pin) $_ai_sx2($_pin)]
        puts [format "adc_inputs.tcl: ADC macro %d %s (%s): stem x %.2f-%.2f (%.2f um wide) from y %.2f, met3 into the pin at y %.2f; vias %s x%d, %s x%d" \
            $_k $_pin $_n $_ai_sx1($_pin) $_ai_sx2($_pin) $_ai_sw($_pin) $AIN(p$_pp,$_pin,ty2) $AIN($_k,$_pin,yc) $_v45 $_c45 $_v34 $_c34]
    }
    puts [format "adc_inputs.tcl: ADC macro %d (input pair %d): by squares from the wrapper's pin (sheet resistance only; vias, the pin-height end and the frame's 150 ohm not counted): vinp %.3f ohm, vinn %.3f ohm" \
        $_k $_pp $AIN($_k,vinp,r) $AIN($_k,vinn,r)]
}
# the trunks' wires: from the pair's leftmost stem to the pad's drop or riser, or its
# rightmost stem
set adc_input_nets {}
for {set _pp 0} {$_pp < $_npairs} {incr _pp} {
    foreach _pin $_ain_pins {
        set _n $AIN(p$_pp,$_pin,net)
        set _x1 [tcl::mathfunc::min {*}$_ai_xmin($_pp,$_pin) $AIN(p$_pp,$_pin,dx1)]
        set _x2 $AIN(p$_pp,$_pin,dx2)
        foreach _k $_ai_mac($_pp) { set _x2 [expr {max($_x2, [lindex $_ai_tap($_k,$_pin) 1])}] }
        ain_rect $_n met5 $_x1 $AIN(p$_pp,$_pin,ty1) $_x2 $AIN(p$_pp,$_pin,ty2)
        puts [format "adc_inputs.tcl: pair %d %s (%s) trunk: met5 x %.2f-%.2f, y %.2f-%.2f" $_pp $_pin $_n $_x1 $_x2 $AIN(p$_pp,$_pin,ty1) $AIN(p$_pp,$_pin,ty2)]
        lappend adc_input_nets $_n
    }
}
