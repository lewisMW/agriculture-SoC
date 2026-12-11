# =====================================================================
# adc_vref2.tcl -- the second ADC reference (config.tcl's adc_vref2, 9 Dec): from
# pad 14's pin to the reference rings of the second sensing peripheral's two macros
# (instances 4 and 5, the second row). Sourced by power_plan.tcl after adc_inputs.tcl
# (it needs the grid, the rails' via stacks and the input routes in place, and goes
# round them: the first peripheral's routes are not moved), before the power plan's
# own checks of the net and its DRC. Procedures and variables are named vr2 / _v2.
#
# The route, all fixed special wires of the reference's net:
#   - pad 14's pin is met3 on the RIGHT edge, beside the top row (y 4564.51 for the
#     ESD pin). A met3 leg from the pin under the core ring's met4 sides to the riser,
#     as adc_inputs.tcl draws the right-edge inputs' legs: a neck at the pin, then
#     through the windows between the rails' via pads where it crosses a via column
#     (the core ring's rail ends, the grid's met4 stripes);
#   - a met4 riser down the channel between the macros' rings (instance 0 and 5, to
#     x 3066.5) and the core ring, from the pin's height to the second row: the
#     channel's free met4 is read from the database, slab by slab in y (the grid's
#     stripes, the right-edge inputs' risers of pads 10 to 13, the rings), keeping
#     ADC_VREF2_CLEAR from the analog inputs' met4 and ADC_VREF2_CLEAR_S from supply
#     metal (9 Dec: with 2 um from everything the second row's worst pin was 9.84 ohm
#     from the pad's pin, against the sign-off's 10); the riser takes every free column
#     of ADC_VREF2_MINW or more that joins the pin's level to the second row's, so it
#     narrows where the inputs' risers stand and widens where they do not;
#   - ADC_VREF2_STRAPS met5 straps from the riser's left-most column to the reference
#     ring's right side of the second-row macro nearest the edge, in the highest free
#     met5 bands of the grid level with that side (crossing that macro's vccd2 and
#     vssd2 rings' sides, met4 of other nets, and nothing else: checked);
#   - from that macro's reference ring to the next second-row macro's, ring side to
#     ring side, ADC_VREF2_LINKS met5 straps in free bands level with both (as the
#     vssd2 ties between the two, power_plan.tcl).
# Vias are ViaGen arrays (feed_via: at least half the cuts of a full array). The
# resistance of each piece by squares is printed; the effective resistance from the
# pin to each macro's pin is the rail analysis' (signoff/run_ir_drop_analog.sh).
#
# The two references apart: no shape of this net within ADC_VREF_APART of a shape of
# the other reference's net on the same layer (checked at the end; the nearest
# distance is printed). On the way the riser runs beside the right-edge inputs'
# risers (pads 10 and 12) at ADC_VREF2_CLEAR: printed with the run lengths.
# =====================================================================
set ADC_VREF2_CLEAR   2.0    ;# met4 kept from the analog inputs' met4 (as the grid bands keep from the stripes)
set ADC_VREF2_CLEAR_S 1.0    ;# met4 kept from supply metal (the grid, the rings, the core ring: AC ground beside the reference)
set ADC_VREF2_MINW    2.5    ;# the narrowest riser column used
set ADC_VREF2_MINJ    2.0    ;# the least overlap in x of two columns joined across a slab boundary
set ADC_VREF2_NECK_W  2.0    ;# met3 at the pin (the pin's own height where other pins are near)
set ADC_VREF2_NECK_L  12.0
set ADC_VREF2_CROSS_W 4.0    ;# the widest crossing of a via column
set ADC_VREF2_LEG_W   6.0    ;# the leg between via columns
set ADC_VREF2_STRAPS  2      ;# met5 straps from the riser to the first macro's reference ring
set ADC_VREF2_LINKS   2      ;# met5 straps between two second-row macros' reference rings
set ADC_VREF_APART    10.0   ;# um: the two references' shapes kept apart on a layer

if {[llength $_adc_vref_later] != 1} { error "adc_vref2.tcl: [llength $_adc_vref_later] further reference nets ($_adc_vref_later); one is supported" }
set _v2net [lindex $_adc_vref_later 0]
# its macros, from the edge inwards (largest ring x first)
set _v2mac {}
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    if {[lindex $adc_vref_nets $_k] eq $_v2net} { lappend _v2mac [list $_k [lindex $adc_ringbox($_k) 2]] }
}
set _v2mac [lmap _e [lsort -real -decreasing -index 1 $_v2mac] {lindex $_e 0}]
if {![llength $_v2mac]} { error "adc_vref2.tcl: no ADC macro on $_v2net" }
# the pin: met3 on the right edge
set _v2pin {}
foreach _ls [get_db [get_db ports $_v2net] .physical_pins.layer_shapes] {
    lassign [lindex [get_db $_ls .shapes.rect] 0] _x1 _y1 _x2 _y2
    if {[get_db $_ls .layer.name] eq "met3" && $_x1 >= $_die_x2 - 1.0} { set _v2pin [list $_x1 $_y1 $_x2 $_y2] }
}
if {$_v2pin eq ""} { error "adc_vref2.tcl: the reference port $_v2net has no met3 pin on the right edge (this script draws from the right edge only)" }
lassign $_v2pin _v2qx1 _v2qy1 _v2qx2 _v2qy2
set _v2yc [expr {($_v2qy1 + $_v2qy2) / 2.0}]
# every macro's rings end left of the channel
set _v2rx 0.0
foreach _q [array names adc_ringbox] { set _v2rx [expr {max($_v2rx, [lindex $adc_ringbox($_q) 2])}] }
set _v2k0 [lindex $_v2mac 0]
lassign [blockring_seg $_v2net right $_v2k0] _v2sx1 _v2sy1 _v2sx2 _v2sy2
puts "adc_vref2.tcl: second reference $_v2net: pin met3 y [format %.2f-%.2f $_v2qy1 $_v2qy2] on the right edge; macros [join $_v2mac {, }] (from the edge); macro $_v2k0's reference ring's right side x $_v2sx1-$_v2sx2, y $_v2sy1-$_v2sy2; the rings end at x $_v2rx"

# ---- the channel's free met4, slab by slab ---------------------------------------
# other nets' met4 in the box, each grown by its clearance (clear for the nets in `near`,
# clear_s for the rest): {x1 y1 x2 y2}
proc vr2_obstacles {net box clear near clear_s} {
    set out {}
    foreach s [ain_shapes met4 $box] {
        lassign $s n a b c d
        if {$n eq $net} continue
        set g [expr {[lsearch -exact $near $n] >= 0 ? $clear : $clear_s}]
        lappend out [list [expr {$a - $g}] [expr {$b - $g}] [expr {$c + $g}] [expr {$d + $g}]]
    }
    return $out
}
# slabs of the box in y: {y1 y2 {free intervals {x1 x2} ...}}, bottom first
proc vr2_slabs {obs x1 x2 y1 y2 minw} {
    set ys [list $y1 $y2]
    foreach o $obs {
        foreach y [list [lindex $o 1] [lindex $o 3]] { if {$y > $y1 && $y < $y2} { lappend ys $y } }
    }
    set ys [lsort -real -unique $ys]
    set out {}
    for {set i 0} {$i < [llength $ys] - 1} {incr i} {
        set a [lindex $ys $i]; set b [lindex $ys [expr {$i + 1}]]
        if {$b - $a < 0.005} continue
        set occ {}
        foreach o $obs {
            lassign $o p q r s
            if {$q < $b && $s > $a && $r > $x1 && $p < $x2} { lappend occ [list [expr {max($p, $x1)}] [expr {min($r, $x2)}]] }
        }
        set free {}; set x $x1
        foreach o [lsort -real -index 0 $occ] {
            lassign $o p r
            if {$p - $x >= $minw} { lappend free [list $x $p] }
            set x [expr {max($x, $r)}]
        }
        if {$x2 - $x >= $minw} { lappend free [list $x $x2] }
        lappend out [list $a $b $free]
    }
    return $out
}
proc vr2_ov {a b} { return [expr {min([lindex $a 1], [lindex $b 1]) - max([lindex $a 0], [lindex $b 0])}] }

# the box: from the rings' right end to the die edge, from the bottom of the first
# macro's ring side (less 20 um) to above the pin
set _v2ytop [expr {$_v2yc + 8.0}]
set _v2ybox [expr {$_v2sy1 + 20.0}]
# (the query reaches 5 um left of the rings' end, so that the outer ring is one of them)
# (the clearance from supply metal: only nets that are supplies here; anything else, an
# analog input or a net this script does not know, keeps ADC_VREF2_CLEAR)
set _v2near {}
foreach _s [ain_shapes met4 [list [expr {$_v2rx - 5.0}] [expr {$_v2ybox - 5.0}] $_die_x2 [expr {$_v2ytop + 5.0}]]] {
    set _sn [lindex $_s 0]
    if {[lsearch -exact [concat $adc_ring_nets {vccd1 vssd1}] $_sn] < 0 && [lsearch -exact $_v2near $_sn] < 0} { lappend _v2near $_sn }
}
set _v2obs [vr2_obstacles $_v2net [list [expr {$_v2rx - 5.0}] [expr {$_v2ybox - 5.0}] $_die_x2 [expr {$_v2ytop + 5.0}]] $ADC_VREF2_CLEAR $_v2near $ADC_VREF2_CLEAR_S]
puts "adc_vref2.tcl: in the channel, met4 kept $ADC_VREF2_CLEAR um from [expr {[llength $_v2near] ? [join $_v2near {, }] : {no other net}}], $ADC_VREF2_CLEAR_S um from the supplies' metal"

set _v2sl [vr2_slabs $_v2obs $_v2rx $_die_x2 $_v2ybox $_v2ytop $ADC_VREF2_MINW]
if {![llength $_v2sl]} { error "adc_vref2.tcl: no slab between y $_v2ybox and $_v2ytop" }

# ---- the straps' bands ---------------------------------------------------------------
# a met5 band of the grid, level with the ring's side (20 um from its ends), from the
# highest down: the left-most free column of every slab the band overlaps, their
# common x (ADC_VREF2_MINW or more) is where the strap lands on the riser; the strap's
# met5 is free of other nets' met5 (1.6 um, the wide-metal rule) from the ring's side
# to the column, and under it is no met4 of another net than vssd2 and vccd2 (the
# rings it crosses).
lassign [grid_band met5 0] _v2m0 _v2m0e
set _v2bands {}
for {set _b [expr {int(floor(($_v2sy2 - 20.0 - 20.0 - [lindex [grid_band met5 0] 0]) / 40.0))}]} {$_b >= 0 && [llength $_v2bands] < $ADC_VREF2_STRAPS} {incr _b -1} {
    lassign [grid_band met5 $_b] _t1 _t2
    if {$_t1 < $_v2sy1 + 20.0} break
    if {$_t2 > $_v2sy2 - 20.0} continue
    set _col {}
    set _why ""
    foreach _s $_v2sl {
        lassign $_s _a _c _free
        if {$_c <= $_t1 || $_a >= $_t2} continue
        if {![llength $_free]} { set _why "a slab at y $_a-$_c has no free column"; break }
        set _f [lindex $_free 0]
        if {$_col eq ""} { set _col $_f } else { set _col [list [expr {max([lindex $_col 0], [lindex $_f 0])}] [expr {min([lindex $_col 1], [lindex $_f 1])}]] }
    }
    if {$_why eq "" && ($_col eq "" || [lindex $_col 1] - [lindex $_col 0] < $ADC_VREF2_MINW)} { set _why "no common free column ($_col)" }
    if {$_why eq ""} {
        set _m5 [list $_v2sx1 $_t1 [lindex $_col 1] $_t2]
        foreach _s [ain_shapes met5 [list [expr {$_v2sx1 - 1.6}] [expr {$_t1 - 1.6}] [expr {[lindex $_col 1] + 1.6}] [expr {$_t2 + 1.6}]]] {
            if {[lindex $_s 0] ne $_v2net} { set _why "met5 of [lindex $_s 0] at [lrange $_s 1 4]"; break }
        }
    }
    if {$_why eq ""} {
        foreach _s [ain_shapes met4 [list $_v2sx2 $_t1 [lindex $_col 0] $_t2]] {
            if {[lsearch -exact {vssd2 vccd2} [lindex $_s 0]] < 0 && [lindex $_s 0] ne $_v2net} { set _why "it would cross met4 of [lindex $_s 0] at [lrange $_s 1 4]"; break }
        }
    }
    if {$_why ne ""} { puts "adc_vref2.tcl: no strap in met5 band $_b (y $_t1-$_t2): $_why"; continue }
    lappend _v2bands [list $_b $_t1 $_t2 {*}$_col]
}
if {[llength $_v2bands] < $ADC_VREF2_STRAPS} { error "adc_vref2.tcl: [llength $_v2bands] of $ADC_VREF2_STRAPS met5 bands found for the straps onto macro $_v2k0's reference ring ($_v2bands)" }
set _v2ybot [tcl::mathfunc::min {*}[lmap _e $_v2bands {lindex $_e 1}]]

# ---- the riser: the columns that join the pin's level to the lowest strap ------------
# up from the lowest strap's column, then down from the column nearest the pin
# (the slabs above the lowest strap's bottom; the lowest cut there)
set _v2tmp {}
foreach _s $_v2sl { if {[lindex $_s 1] > $_v2ybot + 0.005} { lappend _v2tmp [lreplace $_s 0 0 [expr {max([lindex $_s 0], $_v2ybot)}]] } }
set _v2sl $_v2tmp
set _n [llength $_v2sl]
set _lowb [lindex [lsort -real -index 1 $_v2bands] 0]
set _up {}
for {set _i 0} {$_i < $_n} {incr _i} { lappend _up {} }
for {set _i 0} {$_i < $_n} {incr _i} {
    lassign [lindex $_v2sl $_i] _a _c _free
    set _keep {}
    foreach _f $_free {
        if {$_a < [lindex $_lowb 2]} {
            # a slab of the lowest strap's band: its column
            if {[vr2_ov $_f [lrange $_lowb 3 4]] >= $ADC_VREF2_MINW} { lappend _keep $_f }
        } elseif {$_i > 0} {
            foreach _g [lindex $_up [expr {$_i - 1}]] { if {[vr2_ov $_f $_g] >= $ADC_VREF2_MINJ} { lappend _keep $_f; break } }
        }
    }
    lset _up $_i $_keep
}
# the top slab: the joined column nearest the pin
set _top [lindex $_up end]
if {![llength $_top]} { error "adc_vref2.tcl: no free met4 column joins the second row (y $_v2ybot) to the pin's level (y $_v2yc) between x $_v2rx and the die edge" }
set _land [lindex [lsort -real -decreasing -index 1 $_top] 0]
set _down {}
for {set _i 0} {$_i < $_n} {incr _i} { lappend _down {} }
lset _down end [list $_land]
for {set _i [expr {$_n - 2}]} {$_i >= 0} {incr _i -1} {
    set _keep {}
    foreach _f [lindex $_up $_i] {
        foreach _g [lindex $_down [expr {$_i + 1}]] { if {[vr2_ov $_f $_g] >= $ADC_VREF2_MINJ} { lappend _keep $_f; break } }
    }
    lset _down $_i $_keep
}
# under each strap the riser must hold the strap's column in every slab the band overlaps
foreach _e $_v2bands {
    lassign $_e _b _t1 _t2 _c1 _c2
    for {set _i 0} {$_i < $_n} {incr _i} {
        lassign [lindex $_v2sl $_i] _a _c
        if {$_c <= $_t1 || $_a >= $_t2} continue
        set _cov 0
        foreach _f [lindex $_down $_i] { if {[lindex $_f 0] <= $_c1 + 0.001 && [lindex $_f 1] >= $_c2 - 0.001} { set _cov 1 } }
        if {!$_cov} { error "adc_vref2.tcl: the riser does not hold the strap's column x $_c1-$_c2 (band $_b) in the slab y $_a-$_c ([lindex $_down $_i])" }
    }
}
# rectangles: a column's slabs merged while its x stays the same
set _v2rects {}
for {set _i 0} {$_i < $_n} {incr _i} {
    lassign [lindex $_v2sl $_i] _a _c
    foreach _f [lindex $_down $_i] {
        lassign $_f _x1 _x2
        set _hit -1
        for {set _r 0} {$_r < [llength $_v2rects]} {incr _r} {
            lassign [lindex $_v2rects $_r] _p1 _q1 _p2 _q2
            if {abs($_p1 - $_x1) < 0.001 && abs($_p2 - $_x2) < 0.001 && abs($_q2 - $_a) < 0.001} { set _hit $_r; break }
        }
        if {$_hit >= 0} { lset _v2rects $_hit 3 $_c } else { lappend _v2rects [list $_x1 $_a $_x2 $_c] }
    }
}
# joints across slab boundaries where two rectangles of different x meet: the overlap in
# x, 1 um either side (free in both slabs: inside both columns)
set _v2joints {}
foreach _r1 $_v2rects {
    foreach _r2 $_v2rects {
        lassign $_r1 _a1 _b1 _c1 _d1
        lassign $_r2 _a2 _b2 _c2 _d2
        if {abs($_d1 - $_b2) > 0.001} continue
        if {abs($_a1 - $_a2) < 0.001 && abs($_c1 - $_c2) < 0.001} continue
        set _o1 [expr {max($_a1, $_a2)}]; set _o2 [expr {min($_c1, $_c2)}]
        if {$_o2 - $_o1 < $ADC_VREF2_MINJ} continue
        lappend _v2joints [list $_o1 [expr {$_d1 - 1.0}] $_o2 [expr {$_d1 + 1.0}]]
    }
}
foreach _r $_v2rects { feed_wire $_v2net met4 {*}$_r }
foreach _r $_v2joints { feed_wire $_v2net met4 {*}$_r }
# by squares: each slab's columns in parallel, the slabs in series (to the top strap)
set _v2rr 0.0
set _v2ytopstrap [tcl::mathfunc::max {*}[lmap _e $_v2bands {lindex $_e 2}]]
for {set _i 0} {$_i < $_n} {incr _i} {
    lassign [lindex $_v2sl $_i] _a _c
    set _a [expr {max($_a, $_v2ytopstrap)}]
    if {$_c <= $_a} continue
    set _v2w 0.0; foreach _f [lindex $_down $_i] { set _v2w [expr {$_v2w + [lindex $_f 1] - [lindex $_f 0]}] }
    if {$_v2w <= 0.0} { error "adc_vref2.tcl: the riser has no column in the slab y $_a-$_c" }
    set _v2rr [expr {$_v2rr + $RS(met4) * ($_c - $_a) / $_v2w}]
}
puts [format "adc_vref2.tcl: riser: %d met4 rectangles and %d joints in %d slabs, x %.2f-%.2f, y %.2f-%.2f; by squares %.3f ohm from the pin's level to the top strap" \
    [llength $_v2rects] [llength $_v2joints] $_n [tcl::mathfunc::min {*}[lmap _r $_v2rects {lindex $_r 0}]] [tcl::mathfunc::max {*}[lmap _r $_v2rects {lindex $_r 2}]] $_v2ybot $_v2ytop $_v2rr]
foreach _r $_v2rects { puts [format "adc_vref2.tcl:   riser x %.2f-%.2f (%.2f um) y %.2f-%.2f" [lindex $_r 0] [lindex $_r 2] [expr {[lindex $_r 2] - [lindex $_r 0]}] [lindex $_r 1] [lindex $_r 3]] }

# ---- the leg: met3 from the pin to the riser's top column ----------------------------
# (adc_inputs.tcl's right-edge leg, for one net: the neck at the pin, the windows
# through the via columns, the stretches between them)
proc vr2_leg {net qy1 qy2 xr1 xr2 die_x2} {
    global ADC_VREF2_NECK_W ADC_VREF2_NECK_L ADC_VREF2_CROSS_W ADC_VREF2_LEG_W ADC_IN_SPACE ADC_IN_CROSS_MIN RS
    set yc [expr {($qy1 + $qy2) / 2.0}]
    set n1 [expr {min($qy1, $yc - $ADC_VREF2_NECK_W / 2.0)}]
    set n2 [expr {max($qy2, $yc + $ADC_VREF2_NECK_W / 2.0)}]
    foreach p [get_db ports] {
        if {[get_db $p .name] eq $net} continue
        foreach ls [get_db $p .physical_pins.layer_shapes] {
            if {[get_db $ls .layer.name] ne "met3"} continue
            foreach rr [get_db $ls .shapes.rect] {
                lassign $rr px1 py1 px2 py2
                if {$px2 > $die_x2 - $ADC_VREF2_NECK_L - 2.0 && $py2 > $n1 - 2.0 && $py1 < $n2 + 2.0} { set n1 $qy1; set n2 $qy2 }
            }
        }
    }
    # the via columns between the riser and the neck, within 12 um of the pin
    set box [list $xr1 [expr {$yc - 12.0}] [expr {$die_x2 - $ADC_VREF2_NECK_L}] [expr {$yc + 12.0}]]
    set obs {}
    foreach s [ain_shapes met3 $box] { if {[lindex $s 0] ne $net} { lappend obs [lrange $s 1 4] } }
    set cols {}
    foreach o [lsort -real -decreasing -index 2 $obs] {
        lassign $o a b c d
        if {[llength $cols] && $c >= [lindex $cols end 0] - $ADC_IN_SPACE * 2.0} {
            lassign [lindex $cols end] cx1 cx2 ys
            set cols [lreplace $cols end end [list [expr {min($cx1, $a)}] $cx2 [concat $ys [list [list $b $d]]]]]
        } else {
            lappend cols [list $a $c [list [list $b $d]]]
        }
    }
    if {[llength $cols] && [lindex $cols end 0] < $xr2 + 1.0} { error "adc_vref2.tcl: $net: other nets' met3 shapes at x [lindex $cols end 0] over the riser (x $xr1-$xr2)" }
    set r 0.0
    set w1 $n1; set w2 $n2
    set xa [expr {$die_x2 - $ADC_VREF2_NECK_L}]
    ain_rect $net met3 $xa $n1 $die_x2 $n2 0.4
    set r [expr {$r + $RS(met3) * $ADC_VREF2_NECK_L / ($n2 - $n1)}]
    set desc "neck y [format %.2f-%.2f $n1 $n2]"
    # (the pieces overlap by 0.5 um where they meet, so that the power plan's piece check,
    # which counts shapes that only touch at an edge as apart, sees one wire: a crossing
    # reaches 0.5 um into the pieces either side of it, within its own height, which is
    # inside theirs; the first stretch reaches 0.5 um into the neck's place)
    set first 1
    foreach col $cols {
        lassign $col cx1 cx2 ys
        set free {}; set y [expr {$yc - 12.0}]
        foreach iv [lsort -real -index 0 $ys] {
            lassign $iv b d
            if {$b - $ADC_IN_SPACE - $y >= $ADC_IN_CROSS_MIN} { lappend free [list $y [expr {$b - $ADC_IN_SPACE}]] }
            set y [expr {max($y, $d + $ADC_IN_SPACE)}]
        }
        if {$yc + 12.0 - $y >= $ADC_IN_CROSS_MIN} { lappend free [list $y [expr {$yc + 12.0}]] }
        set t [expr {($w1 + $w2) / 2.0}]; set best ""; set cost 1e9
        foreach f $free {
            lassign $f f1 f2
            set h [expr {min($ADC_VREF2_CROSS_W, $f2 - $f1)}]
            set c [expr {min(max($t, $f1 + $h / 2.0), $f2 - $h / 2.0)}]
            if {abs($c - $t) < $cost} { set cost [expr {abs($c - $t)}]; set best [list [ain_g [expr {$c - $h / 2.0}]] [ain_g [expr {$c + $h / 2.0}]]] }
        }
        if {$best eq ""} { error "adc_vref2.tcl: $net: no window of $ADC_IN_CROSS_MIN um through the shapes at x $cx1-$cx2 near y $yc" }
        lassign $best v1 v2
        set sx1 [expr {$cx2 + $ADC_IN_SPACE}]
        if {$xa - $sx1 > 0.01} {
            set mid [expr {($w1 + $w2 + $v1 + $v2) / 4.0}]
            set s1 [ain_g [expr {min($w1, $v1, $mid - $ADC_VREF2_LEG_W / 2.0)}]]
            set s2 [ain_g [expr {max($w2, $v2, $mid + $ADC_VREF2_LEG_W / 2.0)}]]
            ain_rect $net met3 $sx1 $s1 [expr {$xa + ($first ? 0.5 : 0.0)}] $s2 0.4
            set r [expr {$r + $RS(met3) * ($xa - $sx1) / ($s2 - $s1)}]
        } else {
            set sx1 $xa
        }
        set xa [expr {$cx1 - $ADC_IN_SPACE}]
        ain_rect $net met3 [expr {$xa - 0.5}] $v1 [expr {$sx1 + 0.5}] $v2 0.4
        set first 0
        set r [expr {$r + $RS(met3) * ($sx1 - $xa) / ($v2 - $v1)}]
        append desc ", across x [format %.2f-%.2f $cx1 $cx2] at y [format %.2f-%.2f $v1 $v2]"
        set w1 $v1; set w2 $v2
    }
    set mid [expr {($w1 + $w2) / 2.0}]
    set l1 [ain_g [expr {min($w1, $mid - $ADC_VREF2_LEG_W / 2.0)}]]
    set l2 [ain_g [expr {max($w2, $mid + $ADC_VREF2_LEG_W / 2.0)}]]
    ain_rect $net met3 $xr1 $l1 $xa $l2 0.4
    set r [expr {$r + $RS(met3) * ($xa - $xr2) / ($l2 - $l1)}]
    return [list $l1 $l2 $r $desc]
}
lassign $_land _v2lx1 _v2lx2
lassign [vr2_leg $_v2net $_v2qy1 $_v2qy2 $_v2lx1 $_v2lx2 $_die_x2] _v2l1 _v2l2 _v2rleg _v2desc
# the top rectangle must take the leg
set _v2ok 0
foreach _r $_v2rects { lassign $_r _p1 _q1 _p2 _q2; if {abs($_p1 - $_v2lx1) < 0.001 && $_q1 <= $_v2l1 && $_q2 >= $_v2l2} { set _v2ok 1 } }
if {!$_v2ok} { error "adc_vref2.tcl: the leg (y $_v2l1-$_v2l2) does not land inside the riser's top column (x $_v2lx1-$_v2lx2)" }
feed_via $_v2net met3 met4 $_v2lx1 $_v2l1 $_v2lx2 $_v2l2
puts [format "adc_vref2.tcl: leg: %s; met3 onto the riser at x %.2f-%.2f, y %.2f-%.2f; by squares %.3f ohm" $_v2desc $_v2lx1 $_v2lx2 $_v2l1 $_v2l2 $_v2rleg]

# ---- the straps onto the first macro's reference ring ------------------------------
proc vr2_via45 {net x1 y1 x2 y2} {
    set_db generate_special_via_area_only true
    if {[catch {update_power_vias -add_vias 1 -nets $net -area [list $x1 $y1 $x2 $y2] -bottom_layer met4 -top_layer met5} err]} {
        puts "adc_vref2.tcl: the area-only via call failed: $err"
    }
    set_db generate_special_via_area_only false
    feed_via $net met4 met5 $x1 $y1 $x2 $y2
}
set _v2rs {}
foreach _e $_v2bands {
    lassign $_e _b _t1 _t2 _c1 _c2
    feed_wire $_v2net met5 $_v2sx1 $_t1 $_c2 $_t2
    vr2_via45 $_v2net $_v2sx1 $_t1 $_v2sx2 $_t2
    vr2_via45 $_v2net $_c1 $_t1 $_c2 $_t2
    lappend _v2rs [expr {$RS(met5) * ($_c2 - $_v2sx1) / ($_t2 - $_t1)}]
    puts [format "adc_vref2.tcl: strap in met5 band %d, y %.2f-%.2f, from the riser's column x %.2f-%.2f onto macro %d's reference ring's right side x %.2f-%.2f; by squares %.3f ohm" $_b $_t1 $_t2 $_c1 $_c2 $_v2k0 $_v2sx1 $_v2sx2 [lindex $_v2rs end]]
}

# ---- from ring to ring along the second row ------------------------------------------
for {set _i 1} {$_i < [llength $_v2mac]} {incr _i} {
    set _ka [lindex $_v2mac [expr {$_i - 1}]]   ;# nearer the edge (right)
    set _kb [lindex $_v2mac $_i]
    lassign [blockring_seg $_v2net left $_ka]  _p1 _q1 _p2 _q2
    lassign [blockring_seg $_v2net right $_kb] _w1 _z1 _w2 _z2
    if {$_p1 - $_w2 < 20.0} { error "adc_vref2.tcl: macro $_kb's reference ring (to x $_w2) is not left of macro $_ka's (from x $_p1)" }
    set _lo [expr {max($_q1, $_z1) + 20.0}]; set _hi [expr {min($_q2, $_z2) - 20.0}]
    set _nl 0
    for {set _b [expr {int(floor(($_hi - 20.0 - [lindex [grid_band met5 0] 0]) / 40.0))}]} {$_b >= 0 && $_nl < $ADC_VREF2_LINKS} {incr _b -1} {
        lassign [grid_band met5 $_b] _t1 _t2
        if {$_t1 < $_lo} break
        if {$_t2 > $_hi} continue
        set _why ""
        foreach _s [ain_shapes met5 [list [expr {$_w1 - 1.6}] [expr {$_t1 - 1.6}] [expr {$_p2 + 1.6}] [expr {$_t2 + 1.6}]]] {
            if {[lindex $_s 0] ne $_v2net} { set _why "met5 of [lindex $_s 0] at [lrange $_s 1 4]"; break }
        }
        if {$_why ne ""} { puts "adc_vref2.tcl: no link between macros $_kb and $_ka in met5 band $_b (y $_t1-$_t2): $_why"; continue }
        # what it crosses on met4 (other nets): printed
        set _x {}
        foreach _s [ain_shapes met4 [list $_w2 $_t1 $_p1 $_t2]] {
            if {[lindex $_s 0] ne $_v2net} { lappend _x [lindex $_s 0] }
        }
        set _xc [lsort -unique $_x]
        feed_wire $_v2net met5 $_w1 $_t1 $_p2 $_t2
        vr2_via45 $_v2net $_w1 $_t1 $_w2 $_t2
        vr2_via45 $_v2net $_p1 $_t1 $_p2 $_t2
        incr _nl
        puts [format "adc_vref2.tcl: link in met5 band %d, y %.2f-%.2f, from macro %d's reference ring's right side (x %.2f) to macro %d's left side (x %.2f); by squares %.3f ohm; crosses on met4: %s" \
            $_b $_t1 $_t2 $_kb $_w1 $_ka $_p2 [expr {$RS(met5) * ($_p2 - $_w1) / ($_t2 - $_t1)}] [join $_xc {, }]]
    }
    if {$_nl < $ADC_VREF2_LINKS} { error "adc_vref2.tcl: $_nl of $ADC_VREF2_LINKS links between the reference rings of macros $_kb and $_ka" }
}

# ---- the two references apart --------------------------------------------------------
# the nearest shapes of this net and of the other reference on one layer (wires and via
# pads; met3 to met5)
proc vr2_shapes {net} {
    set out {}
    foreach w [get_db [get_db nets $net] .special_wires] { lappend out [list [get_db $w .layer.name] {*}[lindex [get_db $w .rect] 0]] }
    foreach v [get_db [get_db nets $net] .special_vias] {
        foreach {side rects} {bottom_layer bottom_rects top_layer top_rects} {
            foreach r [get_db $v .$rects] { lappend out [list [get_db $v .via_def.$side.name] {*}$r] }
        }
    }
    return $out
}
set _v2a [vr2_shapes $_v2net]
set _v2b [vr2_shapes $vref_net]
set _v2near 1e9; set _v2at ""
foreach _s $_v2a {
    lassign $_s _l _x1 _y1 _x2 _y2
    if {[lsearch -exact {met3 met4 met5} $_l] < 0} continue
    foreach _t $_v2b {
        lassign $_t _m _p1 _q1 _p2 _q2
        if {$_m ne $_l} continue
        set _dx [expr {max(0.0, max($_p1 - $_x2, $_x1 - $_p2))}]
        set _dy [expr {max(0.0, max($_q1 - $_y2, $_y1 - $_q2))}]
        set _d [expr {sqrt($_dx * $_dx + $_dy * $_dy)}]
        if {$_d < $_v2near} { set _v2near $_d; set _v2at "$_l {$_x1 $_y1 $_x2 $_y2} and {$_p1 $_q1 $_p2 $_q2}" }
    }
}
if {$_v2near < $ADC_VREF_APART} { error "adc_vref2.tcl: $_v2net and $vref_net come within [format %.2f $_v2near] um on $_v2at ($ADC_VREF_APART um at least)" }
puts [format "adc_vref2.tcl: the two references apart: their nearest shapes on one layer are %.2f um apart (%s); %.1f um at least" $_v2near $_v2at $ADC_VREF_APART]
# beside the inputs: every analog input net's met4 wire within 2.5 x the clearance of the
# riser (via pads left out), per net: the length they run side by side and the least gap
set _v2bes {}
foreach _in $adc_input_nets {
    set _len 0.0; set _gap 1e9
    foreach _r $_v2rects {
        lassign $_r _x1 _y1 _x2 _y2
        set _g [expr {2.5 * $ADC_VREF2_CLEAR}]
        foreach _o [get_obj_in_area -areas [list [list [expr {$_x1 - $_g}] $_y1 [expr {$_x2 + $_g}] $_y2]] -layers met4 -obj_type special_wire] {
            if {[get_db $_o .net.name] ne $_in} continue
            lassign [lindex [get_db $_o .rect] 0] _a _b _c _d
            set _l [expr {min($_y2, $_d) - max($_y1, $_b)}]
            if {$_l <= 0} continue
            set _len [expr {$_len + $_l}]
            set _gap [expr {min($_gap, max($_a - $_x2, $_x1 - $_c))}]
        }
    }
    if {$_len > 0} { lappend _v2bes [format "%s %.0f um, %.2f um apart at the least" $_in $_len $_gap] }
}
puts "adc_vref2.tcl: the riser beside analog inputs' met4 (within [expr {2.5 * $ADC_VREF2_CLEAR}] um; a column on either side counts twice): [expr {[llength $_v2bes] ? [join $_v2bes {; }] : {none}}]"
puts [format "adc_vref2.tcl: by squares, pin to macro %d's ring: leg %.3f + riser %.3f + one strap %.3f ohm (the rings and the vias not counted)" $_v2k0 $_v2rleg $_v2rr [lindex $_v2rs 0]]
