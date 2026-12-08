### Power plan for nanosoc in the OpenFrame wrapper (experiment).
### vccd1/vssd1 come from the frame through two met3 pins on the right edge and the
### vccd1_connection/vssd1_connection blocks, which join them to the core ring. The
### ring and the stripe grid repeat the template's geometry (openlane config.json:
### 20 um rings 4 um inside the core edge, 6.4 um stripes at a 40 um pitch, met4
### vertical, met5 horizontal). The DFFRAM blocks have their vccd1/vssd1 pins as
### vertical met4 straps across the whole block and nothing on met5: the grid's
### met5 stripes run over them and drop a via on every strap they cross, and the
### grid's own met4 stripes stop at each block. The ADC macro gets a block
### ring; its supply and ground, vdda and vssa, are on the frame's second 1.8 V
### rail, vccd2/vssd2, and its reference comes from top-edge pad 15, on the net of
### the pin config.tcl's adc_vref_pin chooses (analog_noesd_io[15] or analog_io[15]);
### with config.tcl's adc_vref2 the second sensing peripheral's two macros take theirs
### from right-edge pad 14 instead, on a net of its own (adc_vref2.tcl, after the inputs).

### Global connections
connect_global_net vccd1 -type pg_pin -pin_base_name VPWR -inst_base_name *
connect_global_net vccd1 -type pg_pin -pin_base_name VPB  -inst_base_name *
connect_global_net vssd1 -type pg_pin -pin_base_name VGND -inst_base_name *
connect_global_net vssd1 -type pg_pin -pin_base_name VNB  -inst_base_name *
# the macros (config.tcl's adc_instances; floorplan.tcl's adc_insts/adc_names, by
# instance number), each by its full name (-inst_base_name only matches leaf
# names). vdda (the whole macro, the comparator too) and vssa (its only ground,
# and its substrate) repeat what the powered netlist and the UPF already say; vref
# moves from the UPF's ADC_VREF net onto the pad's net, which needs both override
# options.
foreach {_n _is} {vccd2 is_power vssd2 is_ground} {
    if {![get_db [get_db nets $_n] .$_is]} {
        error "power_plan.tcl: $_n is not a [string range $_is 3 end] net here: the UPF must give it that function, and config.tcl's power_nets/ground_nets should list it"
    }
}
# Each macro's reference net, by instance number: config.tcl's adc_vref_nets (pad 15's
# pin; with adc_vref2, pad 14's for the second peripheral's two macros).
if {![info exists adc_vref_nets] || [llength $adc_vref_nets] != [llength $adc_insts]} {
    error "power_plan.tcl: config.tcl's adc_vref_nets names [expr {[info exists adc_vref_nets] ? [llength $adc_vref_nets] : 0}] reference nets for [llength $adc_insts] ADC macros"
}
# the reference nets, pad 15's first
set adc_vref_set [list $vref_net]
foreach _vn $adc_vref_nets { if {[lsearch -exact $adc_vref_set $_vn] < 0} { lappend adc_vref_set $_vn } }
foreach _nm $adc_names _vn $adc_vref_nets {
    connect_global_net vccd2 -type pg_pin -pin_base_name vdda -single_inst $_nm
    connect_global_net vssd2 -type pg_pin -pin_base_name vssa -single_inst $_nm
    connect_global_net $_vn -type pg_pin -pin_base_name vref -single_inst $_nm -override -netlist_override
}
# Each macro's supply pins and their nets. The check goes by the macro's LEF, not by
# this list alone: every pin the LEF marks POWER or GROUND (the database's
# pg_base_pins, which also holds any pg_pin of the .lib) has to be in the list and
# on its net, and every pin in the list has to be such a pin. A supply pin that a
# macro gains, loses or renames stops the flow here instead of being left
# unconnected. (That a wire reaches each of them is checked at the end.) Every
# macro is assumed to have sar_afe's three supplies. adc_supply is instance 0's;
# adc_supply_of k gives macro k's (its own reference net).
set adc_supply [dict create vdda vccd2 vssa vssd2 vref $vref_net]
proc adc_supply_of {k} {
    global adc_vref_nets
    return [dict create vdda vccd2 vssa vssd2 vref [lindex $adc_vref_nets $k]]
}
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    set _sup [adc_supply_of $_k]
    set _lef_pins [get_db $_inst .base_cell.pg_base_pins.base_name]
    foreach _pin $_lef_pins {
        if {![dict exists $_sup $_pin]} {
            error "power_plan.tcl: ADC macro [get_db $_inst .name]'s LEF has a supply pin '$_pin' that this plan does not connect (it knows: [dict keys $_sup])"
        }
    }
    dict for {_pin _net} $_sup {
        if {[lsearch -exact $_lef_pins $_pin] < 0} {
            error "power_plan.tcl: ADC macro [get_db $_inst .name]'s LEF has no POWER or GROUND pin '$_pin' (it has: $_lef_pins)"
        }
        set _is [get_db [get_db $_inst .pg_pins -if ".base_name == $_pin"] .net.name]
        if {$_is ne $_net} { error "power_plan.tcl: ADC macro [get_db $_inst .name]'s $_pin is on '$_is', not on $_net" }
    }
}
foreach _vn $adc_vref_set {
    if {[get_db [get_db ports $_vn] .net.name] ne $_vn} { error "power_plan.tcl: port $_vn is not on its own net" }
}
if {[llength $adc_vref_set] == 1} {
    puts "power_plan.tcl: ADC macros' supplies, [llength $adc_insts] macros: $adc_supply (vref with its port)"
} else {
    puts "power_plan.tcl: ADC macros' supplies, [llength $adc_insts] macros: vdda vccd2 vssa vssd2; vref by macro: [join $adc_vref_nets { }] (each reference with its port)"
}
# Two references: on each reference net, nothing but its macros' vref pins and its port
# (a pin of another macro, or any other cell's, that the netlist or a global connection
# put there would join the two converters' groups or load the reference).
# (supply pins: every instance's, found by their net's name; signal pins and ports: the
# net's drivers and loads)
if {[llength $adc_vref_set] > 1} {
    if {[catch {get_db pg_pins -if {.net.name == analog*io*}} _pgs]} { set _pgs [get_db [get_db insts] .pg_pins -if {.net.name == analog*io*}] }
    foreach _vn $adc_vref_set {
        set _want {}
        for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} { if {[lindex $adc_vref_nets $_k] eq $_vn} { lappend _want "[lindex $adc_names $_k]/vref" } }
        set _have {}
        foreach _pg $_pgs { if {[get_db $_pg .net.name] eq $_vn} { lappend _have [get_db $_pg .name] } }
        set _have [lsort $_have]
        set _sig {}
        foreach _o [concat [get_db [get_db nets $_vn] .drivers] [get_db [get_db nets $_vn] .loads]] { lappend _sig [get_db $_o .name] }
        set _sig [lsort -unique $_sig]
        if {$_have ne [lsort $_want] || $_sig ne [list $_vn]} {
            error "power_plan.tcl: reference net $_vn carries supply pins {$_have} and signal pins and ports {$_sig}; only {[lsort $_want]} and its own port are allowed"
        }
        puts "power_plan.tcl: reference net $_vn: [llength $_have] supply pins, the vref of [join [lmap _p $_have {file dirname $_p}] {, }]; no signal pin; its port"
    }
}

### Core rings, exactly where the template has them (the connection blocks' vias
### land on the right-hand vertical segments at x 3122.62-3142.62 and 3145.02-3165.02)
foreach {_net _l _r _b _t _w} {
    vccd1 34.02 3132.62 34.80 4730.64 20.0
    vssd1 11.62 3155.02 12.40 4753.04 20.0} {
    set _h [expr {$_w / 2.0}]
    create_shape -net $_net -layer met4 -rect [list [expr {$_l-$_h}] [expr {$_b-$_h}] [expr {$_l+$_h}] [expr {$_t+$_h}]] -shape ring -status fixed
    create_shape -net $_net -layer met4 -rect [list [expr {$_r-$_h}] [expr {$_b-$_h}] [expr {$_r+$_h}] [expr {$_t+$_h}]] -shape ring -status fixed
    create_shape -net $_net -layer met5 -rect [list [expr {$_l-$_h}] [expr {$_b-$_h}] [expr {$_r+$_h}] [expr {$_b+$_h}]] -shape ring -status fixed
    create_shape -net $_net -layer met5 -rect [list [expr {$_l-$_h}] [expr {$_t-$_h}] [expr {$_r+$_h}] [expr {$_t+$_h}]] -shape ring -status fixed
}

### Stripes: the template's grid. met4 is blocked over every macro (the DFFRAM
### blocks' halos; the ADC macro plus its block ring), met5 only over the ADC.
set_db add_stripes_ignore_block_check false
set_db add_stripes_break_at none
set_db add_stripes_route_over_rows_only false
set_db add_stripes_rows_without_stripes_only false
set_db add_stripes_extend_to_closest_target none
set_db add_stripes_stop_at_last_wire_for_area false
set_db add_stripes_ignore_non_default_domains true
set_db add_stripes_trim_antenna_back_to_shape none
set_db add_stripes_remove_floating_stripe_over_block true
set_db add_stripes_spacing_type edge_to_edge
set_db add_stripes_spacing_from_block 0
set_db add_stripes_stripe_min_length stripe_width
set_db add_stripes_stacked_via_top_layer 6
set_db add_stripes_stacked_via_bottom_layer 2
set_db add_stripes_via_using_exact_crossover_size false
set_db add_stripes_split_vias false
set_db add_stripes_orthogonal_only true
set_db add_stripes_allow_jog { padcore_ring  block_ring }
set_db add_stripes_skip_via_on_pin {  standardcell }
set_db add_stripes_skip_via_on_wire_shape {  noshape   }

### The grid's pattern: used by the two add_stripes calls below, by the ADC's feeders
### (which run between its sets) and by the check of what add_stripes drew.
# Like the template: first vccd1 stripe centred 58.45 (x) / 63.63 (y), vssd1 9.6 on,
# and every stripe runs from outer ring edge to outer ring edge (x 1.62-3165.02,
# y 2.4-4763.04), not to the die edge. The offsets are from that area's edge to
# the first stripe's near edge.
set _pdn_area {1.62 2.4 3165.02 4763.04}
set _g_width 6.4
set _g_space 3.2
set _g_pitch 40
set _g_off(met4) 53.63
set _g_off(met5) 58.03

# DO the ADC first.
### The ADC macros: a block ring round each (innermost first), then its pins to the ring
# (net lists as plain strings: these commands do not strip the braces Tcl puts round a
# name with brackets in it)
# adc_ring_nets: every net of the ADC's rings (both references when there are two);
# adc_ring_nets_of k: macro k's three, innermost first (its own reference)
set adc_ring_nets [concat $adc_vref_set vssd2 vccd2]
proc adc_ring_nets_of {k} {
    global adc_vref_nets
    return [list [lindex $adc_vref_nets $k] vssd2 vccd2]
}
set _adc_blockages {}
set _adc_gap_blockages {}
array unset _adc_blk
if {![array exists adc_above]} { array set adc_above {} }
for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
    set _inst [lindex $adc_insts $_k]
    set _nm   [lindex $adc_names $_k]
    if {[get_db $_inst .orient] ne "r0"} { error "power_plan.tcl: ADC macro $_nm is not placed r0, which the supply-pin checks assume" }
    lassign [lindex [get_db $_inst .bbox] 0] _ax1 _ay1 _ax2 _ay2
    # what is this macro's: inside the box its rings can reach
    set _mine [list [expr {$_ax1 - 80}] [expr {$_ay1 - 80}] [expr {$_ax2 + 80}] [expr {$_ay2 + 80}]]
    set _rnets [adc_ring_nets_of $_k]
    deselect_obj -all
    select_obj $_inst
    add_rings -nets [join $_rnets] -type block_rings -around selected -layer {top met5 bottom met5 left met4 right met4} -width 20 -spacing 4.8 -offset 2
    deselect_obj -all
    route_special -connect {block_pin} -inst $_nm -nets [join $_rnets] -block_pin all -block_pin_target nearest_target -layer_change_range {met1 met5} -crossover_via_layer_range {met1 met5} -target_via_layer_range {met1 met5} -allow_jogging 1 -allow_layer_change 1

    # route_special has to join every strap of the macro's supply pins to its ring at
    # each end that reaches the macro's edge. (On 19 Nov it joined one end only of each
    # 429 um strap, which leaves up to 5 ohm of 4 um met4 inside the macro.) For every
    # port of every supply pin: a met4 block wire of the pin's net, at least as wide as
    # the strap and on it, leaving the macro at the top, and one at the bottom. And no
    # block wire besides these (counted within this macro's reach).
    set _nbw 0
    set _nbw_drawn 0
    dict for {_pin _net} [adc_supply_of $_k] {
        set _bws {}
        foreach _w [get_db [get_db nets $_net] .special_wires -if {.shape == blockwire}] {
            lassign [lindex [get_db $_w .rect] 0] _x1 _y1 _x2 _y2
            lassign $_mine _m1 _n1 _m2 _n2
            if {$_x2 < $_m1 || $_x1 > $_m2 || $_y2 < $_n1 || $_y1 > $_n2} continue
            if {[get_db $_w .layer.name] ne "met4"} {
                error "power_plan.tcl: route_special drew a block wire of $_net on [get_db $_w .layer.name] at [get_db $_w .rect] (macro $_nm); met4 only is expected"
            }
            lappend _bws [list $_x1 $_y1 $_x2 $_y2]
            incr _nbw_drawn
        }
        foreach _pp [get_db [get_db $_inst .base_cell.pg_base_pins -if ".base_name == $_pin"] .physical_pins] {
            foreach _r [get_db $_pp .layer_shapes.shapes.rect] {
                lassign $_r _x1 _y1 _x2 _y2
                set _px1 [expr {$_x1 + $_ax1}]
                set _px2 [expr {$_x2 + $_ax1}]
                foreach _end {top bottom} {
                    # an end counts if the strap comes within 2 um of that edge of the macro
                    if {$_end eq "top"    && $_y2 + $_ay1 < $_ay2 - 2.0} continue
                    if {$_end eq "bottom" && $_y1 > 2.0} continue
                    set _ok 0
                    foreach _b $_bws {
                        lassign $_b _p1 _q1 _p2 _q2
                        if {$_p1 > $_px1 + 0.001 || $_p2 < $_px2 - 0.001} continue
                        if {$_end eq "top"    && $_q2 > $_ay2 + 1.0 && $_q1 < $_ay2} { set _ok 1 }
                        if {$_end eq "bottom" && $_q1 < $_ay1 - 1.0 && $_q2 > $_ay1} { set _ok 1 }
                    }
                    if {!$_ok} {
                        error "power_plan.tcl: route_special left the $_end end of ADC macro $_nm's $_pin strap at x $_px1-$_px2 without a met4 block wire of the strap's width to the $_net ring"
                    }
                    incr _nbw
                }
            }
        }
    }
    if {$_nbw_drawn != $_nbw} { error "power_plan.tcl: route_special drew $_nbw_drawn block wires at ADC macro $_nm; $_nbw are expected, one for each end of each supply strap" }
    puts "power_plan.tcl: ADC macro $_k: route_special: $_nbw_drawn block wires, all met4, one at each end of every supply strap"

    ### The stripe blockage (used by add_stripes below). A macro's box is its block ring
    ### as add_rings drew it and 4 um more, which is what the 2 um rings had to their
    ### box of 20 um round the macro. The 20 um rings reach 71.6 um from the macro: a
    ### 20 um box lets the grid's met4 stripes run on through the ring's met4 sides.
    set _rb [list $_ax1 $_ay1 $_ax2 $_ay2]
    set _nring 0
    foreach _w [get_db [get_db nets $adc_ring_nets] .special_wires -if {.shape == blockring}] {
        lassign [lindex [get_db $_w .rect] 0] _x1 _y1 _x2 _y2
        lassign $_mine _m1 _n1 _m2 _n2
        if {$_x2 < $_m1 || $_x1 > $_m2 || $_y2 < $_n1 || $_y1 > $_n2} continue
        lassign $_rb _bx1 _by1 _bx2 _by2
        set _rb [list [expr {min($_bx1,$_x1)}] [expr {min($_by1,$_y1)}] [expr {max($_bx2,$_x2)}] [expr {max($_by2,$_y2)}]]
        incr _nring
    }
    if {$_nring < 4 * [llength $_rnets]} {
        error "power_plan.tcl: $_nring block-ring segments round ADC macro $_nm, expected [expr {4 * [llength $_rnets]}]"
    }
    set adc_ringbox($_k) $_rb
    puts "power_plan.tcl: ADC macro $_k's block ring ($_nring segments) reaches $_rb"
    # On the left the box reaches to 1 um from the free met4 band where adc_inputs.tcl
    # runs the macro's input stems (the last band that ends 2 um or more before the
    # outer ring): the stripe pair between that band and the ring would otherwise be
    # drawn where it does not overlap the 4 um, with a via stack down to every rail,
    # and the inputs' met3 legs from the stems to the pins cross under it. (At the old
    # macro's place, x 2737.12, that pair overlapped the 4 um by 0.13 um and was cut;
    # 8 Dec, macros on the core at x 2701.12: it did not, and the legs ran into it.)
    set _stem_end [expr {[lindex $_pdn_area 0] + $_g_off(met4) + 2 * $_g_width + $_g_space + 2.0 + 20.0}]
    set _stem_end [expr {$_stem_end + $_g_pitch * floor(([lindex $_rb 0] - 2.0 - $_stem_end) / $_g_pitch)}]
    set _bl_x1 [expr {min([lindex $_rb 0] - 4, $_stem_end + 1.0)}]
    set _adc_blk($_k) [list $_bl_x1 [expr {[lindex $_rb 1]-4}] [expr {[lindex $_rb 2]+4}] [expr {[lindex $_rb 3]+4}]]
    lappend _adc_blockages $_adc_blk($_k)
    # A macro that stands under another (floorplan.tcl's adc_above; six converters,
    # 8 Dec): the rings' met4 sides are joined across the gap between the two macros'
    # boxes (below), so the grid's met4 stripes are also kept out of the gap where
    # those sides run: one strip on the left, from the boxes' left edge to 2 um inside
    # the macro's left edge, and one on the right likewise. Between the two strips,
    # over the macro's own width, the gap stays open: the stripes there are short
    # pieces (the gap's height) that the grid's met5 stripes crossing the gap tie into
    # the grid, and they carry the via stacks of the rows in the gap, which would
    # otherwise have none over the boxes' whole width. met5 is not blocked in the gap:
    # the grid's met5 stripes run through it, and the lower macro's input trunk
    # between them.
    if {[info exists adc_above($_k)]} {
        lassign $_adc_blk($adc_above($_k)) _u1 _u2 _u3 _u4
        lassign $_adc_blk($_k) _l1 _l2 _l3 _l4
        if {$_u2 - $_l4 < 40.0} { error "power_plan.tcl: ADC macro $_k's box (top $_l4) is less than 40 um under macro $adc_above($_k)'s (bottom $_u2)" }
        lappend _adc_gap_blockages [list [expr {min($_l1, $_u1)}] $_l4 [expr {$_ax1 + 2.0}] $_u2]
        lappend _adc_gap_blockages [list [expr {$_ax2 - 2.0}] $_l4 [expr {max($_l3, $_u3)}] $_u2]
    }
}
set power_stripes_blockage {}
foreach _m [of_mem_insts] {
    lappend power_stripes_blockage {*}[get_db $_m .place_halo_bbox]
}
lappend power_stripes_blockage {*}$_adc_blockages
if {[llength $_adc_gap_blockages]} { lappend power_stripes_blockage {*}$_adc_gap_blockages }
puts "power_plan.tcl: met4 stripe blockage: $power_stripes_blockage"
puts "power_plan.tcl: met5 stripe blockage: $_adc_blockages"
set power_stripes_blockage_str [join [list $power_stripes_blockage]]
set power_stripes_blockage_m5_str [join [list $_adc_blockages]]
# instance 0's box, as the code below has always used it
lassign [lindex [get_db $sar_afe_inst .bbox] 0] _ax1 _ay1 _ax2 _ay2

# a block-ring segment of a net round ADC macro k (default 0): side left/right -> the
# vertical met4 segment with the smallest/largest x; side top/bottom -> the horizontal
# met5 segment with the largest/smallest y
proc blockring_seg {net side {k 0}} {
    global adc_ringbox
    lassign $adc_ringbox($k) b1 c1 b2 c2
    set best ""
    foreach w [get_db [get_db nets $net] .special_wires -if {.shape == blockring}] {
        lassign [lindex [get_db $w .rect] 0] x1 y1 x2 y2
        if {$x1 < $b1 - 0.01 || $x2 > $b2 + 0.01 || $y1 < $c1 - 0.01 || $y2 > $c2 + 0.01} continue
        switch $side {
            left  { if {[get_db $w .layer.name] eq "met4" && ($best eq "" || $x1 < [lindex $best 0])} { set best [list $x1 $y1 $x2 $y2] } }
            right { if {[get_db $w .layer.name] eq "met4" && ($best eq "" || $x1 > [lindex $best 0])} { set best [list $x1 $y1 $x2 $y2] } }
            top   { if {[get_db $w .layer.name] eq "met5" && ($best eq "" || $y1 > [lindex $best 1])} { set best [list $x1 $y1 $x2 $y2] } }
            bottom { if {[get_db $w .layer.name] eq "met5" && ($best eq "" || $y1 < [lindex $best 1])} { set best [list $x1 $y1 $x2 $y2] } }
        }
    }
    if {$best eq ""} { error "blockring_seg: no $side block-ring segment of $net round ADC macro $k" }
    return $best
}
set _die_x2 [lindex [lindex [get_db current_design .bbox] 0] 2]
set _die_y2 [lindex [lindex [get_db current_design .bbox] 0] 3]


### The ring's supplies from the frame. Pin geometry from the template DEF.
# vccd2/vssd2. The frame has this rail on the left edge only, as two pads, each with
# three met3 pins: the pad's own net on the outer two and the other net, for the
# pad's clamp, on the middle one (sky130_ef_io__vccd/vssd_lvc_clamped3_pad):
#   vccd2 pad   y 4349.82-4373.82 vccd2   4375.27-4398.58 vssd2   4400.07-4424.02 vccd2
#   vssd2 pad   y 1993.81-2017.81 vssd2   2019.31-2042.57 vccd2   2044.07-2068.02 vssd2
# Outside the wrapper the frame joins each middle pin to the other pad only by a thin
# met5 line (about 4 um by 2.3 mm, some 16 ohm; read off the frame's layout in
# review, not measured here). So each net is taken from its own pad, on that pad's
# two outer pins: vccd2 at the top, vssd2 2.3 mm further down the edge. The middle
# pins are joined to the same wires, each pin by a strap of its own: metal laid
# across the three pins of one pad would short the rail. The macro is in
# the top right corner, so both nets cross the die: on met5, 20 um wide, each in the
# free 24 um between two sets of the grid's horizontal stripes (set k covers
# y 60.43+40k to 76.43+40k, and met5 carries nothing but the grid), then down to the
# ring on met4 in the free 24 um between two sets of vertical stripes (x 55.25+40k to
# 71.25+40k), left of the macro, where route_special has drawn nothing. vssd2 first
# comes 2.4 mm up the left margin on met4, in the first such band: no memory block
# is nearer than x 180. Every wire is 2 um from the stripes beside it. The met3 of a
# pin ends where its met4 begins: under the grid's met4 stripes a met3 strap takes
# the place of the rails' via stacks (the vssd2 pins' met3 does so under the first
# set, for some nine rows each).
# By squares (technology LEF) the metal drawn here is 4.3 ohm for vccd2 and 10.0 ohm
# for vssd2, about 8.5 with the frame's line sharing the riser's current. Estimated
# in review, not simulated: the macro takes some 35 pC a conversion (about 15 uA at
# the fastest back-to-back rate), which makes 10 to 20 mV of ground rise for
# nanoseconds at the DAC's steps, before any decision, and about 5 mV of common mode
# at the comparator's strobe, against an LSB of 14 mV. If a mixed-signal run with
# 10 ohm and 5 nH in the ground return says that is too much, the remedy is a second
# vssd2 riser, in the third band of the left margin (x 153.25-173.25).
proc grid_band {layer k} {
    global _pdn_area _g_width _g_space _g_pitch _g_off
    # the far edge of set k (71.25 + 40 k on met4, 76.43 + 40 k on met5), and 2 um on
    set lo [expr {[lindex $_pdn_area [expr {$layer eq "met4" ? 0 : 1}]] + $_g_off($layer) + 2 * $_g_width + $_g_space + $_g_pitch * $k + 2.0}]
    if {$_g_pitch - 2 * $_g_width - $_g_space < 24.0} { error "power_plan.tcl: the grid leaves less than 24 um between its sets; the ADC's 20 um feeders do not fit" }
    return [list [expr {round($lo * 1000) / 1000.0}] [expr {round(($lo + 20.0) * 1000) / 1000.0}]]
}
proc feed_wire {net layer x1 y1 x2 y2} {
    create_shape -net $net -layer $layer -rect [list $x1 $y1 $x2 $y2] -shape stripe -status fixed
}
# vias where two wires of the net cross in the box. ViaGen leaves a crossing empty,
# or trims the array, rather than break a rule, so the vias and their cuts are
# counted: there must be at least half the cuts of an array that fills the box (cut
# size, cut spacing and the larger metal enclosure from the technology LEF: via3
# 0.2/0.2/0.09, via4 0.8/0.8/0.31; a 20 x 20 um met4-met5 crossing takes 144 cuts).
proc feed_via {net lo hi x1 y1 x2 y2} {
    update_power_vias -add_vias 1 -nets $net -area [list [list $x1 $y1 $x2 $y2]] -bottom_layer $lo -top_layer $hi
    if {$lo eq "met3"} { set pat M3M4*; set cut 0.2; set enc 0.09 } else { set pat M4M5*; set cut 0.8; set enc 0.31 }
    set full [expr {int(($x2 - $x1 - 2*$enc + $cut) / (2*$cut)) * int(($y2 - $y1 - 2*$enc + $cut) / (2*$cut))}]
    set n 0
    set cuts 0
    set how ""
    foreach v [get_db [get_db nets $net] .special_vias] {
        lassign [lindex [get_db $v .point] 0] vx vy
        if {$vx > $x1 && $vx < $x2 && $vy > $y1 && $vy < $y2 && [string match $pat [get_db $v .via_def.name]]} {
            incr n
            # the cuts of this via, three ways, the largest counts: its cut rectangles; rows
            # x columns of its master; what fits in its metal pad (a trimmed array has a
            # small pad). The first two attributes have not been seen from Innovus yet.
            set a [llength [get_db $v .cut_rects]]
            set b [expr {[get_db $v .via_def.cut_rows] * [get_db $v .via_def.cut_columns]}]
            set c 0
            foreach r [get_db $v .top_rects] {
                lassign $r p1 q1 p2 q2
                set c [expr {max($c, int(($p2 - $p1 - 2*$enc + $cut) / (2*$cut)) * int(($q2 - $q1 - 2*$enc + $cut) / (2*$cut)))}]
            }
            incr cuts [expr {max($a, $b, $c)}]
            append how " cut_rects $a, master [get_db $v .via_def.cut_rows] x [get_db $v .via_def.cut_columns], pad fits $c;"
        }
    }
    if {$n == 0} { error "power_plan.tcl: no $lo-$hi via of $net in $x1 $y1 $x2 $y2" }
    if {2 * $cuts < $full} { error "power_plan.tcl: the $lo-$hi via of $net in $x1 $y1 $x2 $y2 has $cuts cuts ($how); an array filling the crossing has $full" }
    puts "power_plan.tcl: $net $lo-$hi via in $x1 $y1 $x2 $y2: $cuts cuts ($how a full array: $full)"
}
set _die_x1 [lindex [lindex [get_db current_design .bbox] 0] 0]
lassign {45.13 54.13}        _ex1 _ex2   ;# vccd2 pins onto met4: between the core ring's vccd1 side (to x 44.02) and the first met4 stripe (from 55.25)
lassign [grid_band met4 0]   _sx1 _sx2   ;# vssd2 up the left margin, x 73.25-93.25
lassign [grid_band met5 107] _cy1 _cy2   ;# vccd2 across, y 4358.43-4378.43
lassign [grid_band met5 108] _sy1 _sy2   ;# vssd2 across, y 4398.43-4418.43
# instance 0's drops: vccd2 in the free band that overlaps the vccd2 ring's left side
# (x - 71.6 to x - 51.6, x the macro's left edge) by 10 um or more, vssd2 in the next
# band to its right (old macro at x 2737.12: bands 65 and 66; the macros on the core
# at x 2701.12: 64 and 65). The checks below hold the result to that.
lassign [grid_band met4 0] _gb0 _gb0e
set _cd_k0 [expr {int(round(($_ax1 - 61.6 - $_gb0) / $_g_pitch))}]
set _sd_k0 [expr {$_cd_k0 + 1}]
lassign [grid_band met4 $_cd_k0] _cd1 _cd2   ;# vccd2 down
lassign [grid_band met4 $_sd_k0] _sd1 _sd2   ;# vssd2 down
puts "power_plan.tcl: instance 0's drops: vccd2 in met4 band $_cd_k0 (x $_cd1-$_cd2), vssd2 in band $_sd_k0 (x $_sd1-$_sd2)"
# Each drop has to come down left of the macro (2 um at least: nothing of
# route_special's is there), not left of its own ring's left side (the rings further
# out are 4.8 um beyond that) and onto its ring's top side; the rings further in end
# 4.8 um below that. These hold for the macro where floorplan.tcl puts it.
foreach {_n _d1 _d2} [list vccd2 $_cd1 $_cd2 vssd2 $_sd1 $_sd2] {
    lassign [blockring_seg $_n left] _lx1 _ly1 _lx2 _ly2
    lassign [blockring_seg $_n top]  _tx1 _ty1 _tx2 _ty2
    if {$_d1 < $_lx1 || $_d1 < $_tx1 || $_d2 > $_ax1 - 2.0 || $_ty2 > $_cy1 - 20.0} {
        error "power_plan.tcl: the $_n drop at x $_d1-$_d2 does not fit the ADC's $_n ring (left side from x $_lx1, top side $_tx1 $_ty1 $_tx2 $_ty2, macro from x $_ax1): the macro or the ring has moved"
    }
}
# vccd2: both pins of its pad on met3 to x 54.13, joined on met4; met5 from there to
# the drop. The drop ends on the ring's left side, also met4 (the two overlap over at
# least 10 um of width; the ring's own corner vias go on to its met5 top side).
lassign [blockring_seg vccd2 left] _lx1 _ly1 _lx2 _ly2
lassign [blockring_seg vccd2 top]  _tx1 _ty1 _tx2 _ty2
if {min($_cd2,$_lx2) - max($_cd1,$_lx1) < 10.0} { error "power_plan.tcl: the vccd2 drop (x $_cd1-$_cd2) overlaps the ring's left side (x $_lx1-$_lx2) by less than 10 um" }
foreach {_y1 _y2} {4349.82 4373.82 4400.07 4424.02} { feed_wire vccd2 met3 $_die_x1 $_y1 $_ex2 $_y2 }
feed_wire vccd2 met4 $_ex1 4349.82 $_ex2 4424.02
feed_wire vccd2 met5 $_ex1 $_cy1 $_cd2 $_cy2
feed_wire vccd2 met4 $_cd1 $_ty1 $_cd2 $_cy2
foreach {_y1 _y2} {4349.82 4373.82 4400.07 4424.02} { feed_via vccd2 met3 met4 $_ex1 $_y1 $_ex2 $_y2 }
feed_via vccd2 met4 met5 $_ex1 $_cy1 $_ex2 $_cy2
feed_via vccd2 met4 met5 $_cd1 $_cy1 $_cd2 $_cy2
puts "power_plan.tcl: vccd2: met3 from its pad's two pins, met5 y $_cy1-$_cy2 across to x $_cd2, met4 x $_cd1-$_cd2 down onto the ring's left side (to y $_ly2)"
# vssd2: both pins of its pad, and the vccd2 pad's clamp pin, on met3 to the met4 in
# the left margin; met5 from its top end to the drop; the drop onto the ring's top side.
lassign [blockring_seg vssd2 top] _tx1 _ty1 _tx2 _ty2
set _vssd2_pins {1993.81 2017.81 2044.07 2068.02 4375.27 4398.58}
foreach {_y1 _y2} $_vssd2_pins { feed_wire vssd2 met3 $_die_x1 $_y1 $_sx2 $_y2 }
feed_wire vssd2 met4 $_sx1 1993.81 $_sx2 $_sy2
feed_wire vssd2 met5 $_sx1 $_sy1 $_sd2 $_sy2
feed_wire vssd2 met4 $_sd1 $_ty1 $_sd2 $_sy2
foreach {_y1 _y2} $_vssd2_pins { feed_via vssd2 met3 met4 $_sx1 $_y1 $_sx2 $_y2 }
feed_via vssd2 met4 met5 $_sx1 $_sy1 $_sx2 $_sy2
feed_via vssd2 met4 met5 $_sd1 $_sy1 $_sd2 $_sy2
feed_via vssd2 met4 met5 $_sd1 $_ty1 $_sd2 $_ty2
puts "power_plan.tcl: vssd2: met3 from three pins, met4 x $_sx1-$_sx2 up the left margin, met5 y $_sy1-$_sy2 across to x $_sd2, met4 x $_sd1-$_sd2 down onto the ring's top side (y $_ty1-$_ty2)"

# Wider feeders: more straps in parallel with the ones above. A strap cannot be wider
# than 20 um (it lives in the 24 um between two sets of the grid), so the runs that
# make most of the resistance get more of them, each in a free band of its own, tied
# to the first at both ends. By squares (technology LEF, met4 0.047, met5 0.0285 ohm):
# with one more of each, vssd2 goes from about 10 to about 5.5 ohm (two risers up the
# left margin, two runs across the top) and vccd2 from about 4.3 to about 2.4 ohm (two
# runs across). The lists give the bands (grid_band numbers); the drops onto the ring
# and the pad's met4 are extended to reach the highest. Constraints, checked by hand
# for the bands below: the across runs must lie above the ADC's rings (checked above:
# the top ring ends 20 um under band 107) and below the core ring; the risers must stay
# left of the memory blocks (none nearer than x 180: met4 bands 0 and 2 only); the
# bridge band must be within the vssd2 pins' met4 and below the vccd2 clamp riser
# (band 1, from y 2019.31).
set _vssd2_riser_bands  {2}     ;# met4, besides band 0
set _vssd2_across_bands {109 111 113 115}   ;# met5, besides band 108 (111, 113, 115: for 4 ADC macros)
set _vccd2_across_bands {110 112}       ;# met5, besides band 107 (112: for 4 ADC macros)
set _vssd2_bridge_band  48      ;# met5, y 1998.43-2018.43: joins the risers at the pad
lassign [grid_band met5 $_vssd2_bridge_band] _by1 _by2
if {$_by1 < 1993.81 || $_by2 > 2019.31} { error "power_plan.tcl: the vssd2 bridge band (y $_by1-$_by2) is not between the vssd2 pin's bottom (1993.81) and the vccd2 clamp riser (2019.31)" }
set _vssd2_top $_sy2
foreach _k $_vssd2_across_bands { set _vssd2_top [expr {max($_vssd2_top, [lindex [grid_band met5 $_k] 1])}] }
set _vccd2_top $_cy2
foreach _k $_vccd2_across_bands { set _vccd2_top [expr {max($_vccd2_top, [lindex [grid_band met5 $_k] 1])}] }
if {max($_vssd2_top, $_vccd2_top) > 4700.0} { error "power_plan.tcl: an ADC feeder band reaches y [expr {max($_vssd2_top, $_vccd2_top)}], into the core ring" }
# vssd2: the first riser and the drop run on up to the highest across band; each riser
# starts at the bridge (the first already does, from its pins)
feed_wire vssd2 met4 $_sx1 $_sy2 $_sx2 $_vssd2_top
feed_wire vssd2 met4 $_sd1 $_sy2 $_sd2 $_vssd2_top
set _risers [list [list $_sx1 $_sx2]]
foreach _k $_vssd2_riser_bands {
    lassign [grid_band met4 $_k] _r1 _r2
    if {$_r2 > 178.0} { error "power_plan.tcl: vssd2 riser band $_k (x $_r1-$_r2) runs into the memory blocks' side of the margin" }
    feed_wire vssd2 met4 $_r1 $_by1 $_r2 $_vssd2_top
    lappend _risers [list $_r1 $_r2]
}
set _rmax [lindex [lindex $_risers end] 1]
feed_wire vssd2 met5 $_sx1 $_by1 $_rmax $_by2
foreach _r $_risers { lassign $_r _r1 _r2; feed_via vssd2 met4 met5 $_r1 $_by1 $_r2 $_by2 }
foreach _k [concat 108 $_vssd2_across_bands] {
    lassign [grid_band met5 $_k] _a1 _a2
    if {$_k != 108} { feed_wire vssd2 met5 $_sx1 $_a1 $_sd2 $_a2; feed_via vssd2 met4 met5 $_sd1 $_a1 $_sd2 $_a2 }
    foreach _r $_risers {
        lassign $_r _r1 _r2
        if {$_k == 108 && $_r1 == $_sx1} continue   ;# made above
        feed_via vssd2 met4 met5 $_r1 $_a1 $_r2 $_a2
    }
}
puts "power_plan.tcl: vssd2: [llength $_risers] risers ([join $_risers {, }]), joined at the pad on met5 y $_by1-$_by2; across on met5 bands [concat 108 $_vssd2_across_bands]; the drop up to y $_vssd2_top"
# A second way up for vssd2 (four ADC macros, 6 Dec: 6.4 mA of return current made
# 25 mV across the two margin risers and the runs above, against the 18 mV limit).
# More met5 bridges at the pad's height carry the return over the memory blocks (they
# have nothing on met5; the grid's met5 stripes cross them the same way) to risers in
# the grid's free met4 bands between two of the ADC macros' rings, which run up
# to every across band. A riser must keep clear of the memory blocks' halos and of
# every ADC macro's rings (checked); the bridges must stay below the memory blocks'
# top (they cross them on met5 only) and between the two vssd2 pins' pad and the
# vccd2 clamp pin's riser where they meet the margin risers (met5 over met3: no
# contact).
set _vssd2_bridge_extra {46 47 49 50}  ;# met5, besides band 48: y 1918.43-1978.43 and 2038.43-2098.43
# met4, x 1673.25-1693.25, 1713.25-1733.25: in the memory-free channel between the
# instruction memory's column (halo to x 1398.74) and the other blocks' (from x
# 1779.34), in the gap floorplan.tcl leaves there between ADC macros 2 and 1 (the
# macros on the core, 8 Dec; for the old macro's row this was bands 34 and 35)
set _vssd2_mid_risers   {40 41}
set _bridges [concat 48 $_vssd2_bridge_extra]
set _ylo 1e9
foreach _k $_bridges { set _ylo [expr {min($_ylo, [lindex [grid_band met5 $_k] 0])}] }
# the margin risers reach down to the lowest bridge
foreach _r $_risers { lassign $_r _r1 _r2; feed_wire vssd2 met4 $_r1 $_ylo $_r2 [expr {$_by1 + 1.0}] }
set _mids {}
foreach _k $_vssd2_mid_risers {
    lassign [grid_band met4 $_k] _r1 _r2
    foreach _m [of_mem_insts] {
        lassign [lindex [get_db $_m .place_halo_bbox] 0] _m1 _n1 _m2 _n2
        if {$_r1 < $_m2 + 2.0 && $_r2 > $_m1 - 2.0 && $_vssd2_top > $_n1 && $_ylo < $_n2} {
            error "power_plan.tcl: vssd2 riser band $_k (x $_r1-$_r2) runs into memory block [get_db $_m .name]'s halo ([list $_m1 $_n1 $_m2 $_n2])"
        }
    }
    for {set _q 0} {$_q < [llength $adc_insts]} {incr _q} {
        lassign $adc_ringbox($_q) _m1 _n1 _m2 _n2
        if {$_r1 < $_m2 + 2.0 && $_r2 > $_m1 - 2.0} {
            error "power_plan.tcl: vssd2 riser band $_k (x $_r1-$_r2) runs into ADC macro $_q's rings ([list $_m1 $_n1 $_m2 $_n2])"
        }
    }
    feed_wire vssd2 met4 $_r1 $_ylo $_r2 $_vssd2_top
    lappend _mids [list $_r1 $_r2]
}
set _xmid [lindex [lindex $_mids end] 1]
foreach _k $_bridges {
    lassign [grid_band met5 $_k] _a1 _a2
    feed_wire vssd2 met5 $_sx1 $_a1 $_xmid $_a2
    foreach _r [concat $_risers $_mids] {
        lassign $_r _r1 _r2
        if {$_k == 48 && [lsearch -exact $_risers $_r] >= 0} continue   ;# made above
        feed_via vssd2 met4 met5 $_r1 $_a1 $_r2 $_a2
    }
}
foreach _k [concat 108 $_vssd2_across_bands] {
    lassign [grid_band met5 $_k] _a1 _a2
    foreach _r $_mids { lassign $_r _r1 _r2; feed_via vssd2 met4 met5 $_r1 $_a1 $_r2 $_a2 }
}
puts "power_plan.tcl: vssd2: bridges on met5 bands $_bridges from the margin to x $_xmid; risers [join $_mids {, }] from y $_ylo to $_vssd2_top, joined to every across band"
# vccd2: the pad's met4 and the drop run on up to the highest across band
feed_wire vccd2 met4 $_ex1 4349.82 $_ex2 $_vccd2_top
feed_wire vccd2 met4 $_cd1 $_cy2 $_cd2 $_vccd2_top
foreach _k $_vccd2_across_bands {
    lassign [grid_band met5 $_k] _a1 _a2
    feed_wire vccd2 met5 $_ex1 $_a1 $_cd2 $_a2
    feed_via vccd2 met4 met5 $_ex1 $_a1 $_ex2 $_a2
    feed_via vccd2 met4 met5 $_cd1 $_a1 $_cd2 $_a2
}
puts "power_plan.tcl: vccd2: across on met5 bands [concat 107 $_vccd2_across_bands]; the pad's met4 and the drop up to y $_vccd2_top"
# The other ADC macros (instance k > 0, left of instance 0): a vccd2 and a vssd2 drop
# each, in the bands that stand where instance 0's do relative to the macro
# (floorplan.tcl keeps every macro a whole number of grid pitches, 40 um, from
# instance 0), from the across runs above down onto its rings, as for instance 0:
# vccd2 onto the ring's left side (met4 on met4), vssd2 onto the ring's top side
# (via array). The across runs reach every one of them: they run from the left
# margin to instance 0's drops.
lassign [lindex [get_db $sar_afe_inst .bbox] 0] _a0x1
# instance 0's drop bands: _cd_k0, _sd_k0 (above)
for {set _k 1} {$_k < [llength $adc_insts]} {incr _k} {
    if {[info exists adc_above($_k)]} continue   ;# fed from the macro above it (below)
    lassign [lindex [get_db [lindex $adc_insts $_k] .bbox] 0] _kx1 _ky1 _kx2 _ky2
    set _dk [expr {($_a0x1 - $_kx1) / 40.0}]
    if {abs($_dk - round($_dk)) > 0.001} { error "power_plan.tcl: ADC macro $_k (x $_kx1) is not a whole number of grid pitches from instance 0 (x $_a0x1)" }
    set _dk [expr {int(round($_dk))}]
    lassign [grid_band met4 [expr {$_cd_k0 - $_dk}]] _c1 _c2
    lassign [grid_band met4 [expr {$_sd_k0 - $_dk}]] _s1 _s2
    foreach {_n _d1 _d2} [list vccd2 $_c1 $_c2 vssd2 $_s1 $_s2] {
        lassign [blockring_seg $_n left $_k] _lx1 _ly1 _lx2 _ly2
        lassign [blockring_seg $_n top $_k]  _tx1 _ty1 _tx2 _ty2
        if {$_d1 < $_lx1 || $_d1 < $_tx1 || $_d2 > $_kx1 - 2.0 || $_ty2 > $_cy1 - 20.0} {
            error "power_plan.tcl: the $_n drop of ADC macro $_k at x $_d1-$_d2 does not fit its $_n ring (left side from x $_lx1, top side $_tx1 $_ty1 $_tx2 $_ty2, macro from x $_kx1)"
        }
    }
    lassign [blockring_seg vccd2 left $_k] _lx1 _ly1 _lx2 _ly2
    lassign [blockring_seg vccd2 top $_k]  _tx1 _ty1 _tx2 _ty2
    if {min($_c2,$_lx2) - max($_c1,$_lx1) < 10.0} { error "power_plan.tcl: the vccd2 drop of ADC macro $_k (x $_c1-$_c2) overlaps the ring's left side (x $_lx1-$_lx2) by less than 10 um" }
    feed_wire vccd2 met4 $_c1 $_ty1 $_c2 $_vccd2_top
    foreach _b [concat 107 $_vccd2_across_bands] {
        lassign [grid_band met5 $_b] _a1 _a2
        feed_via vccd2 met4 met5 $_c1 $_a1 $_c2 $_a2
    }
    lassign [blockring_seg vssd2 top $_k] _tx1 _ty1 _tx2 _ty2
    feed_wire vssd2 met4 $_s1 $_ty1 $_s2 $_vssd2_top
    foreach _b [concat 108 $_vssd2_across_bands] {
        lassign [grid_band met5 $_b] _a1 _a2
        feed_via vssd2 met4 met5 $_s1 $_a1 $_s2 $_a2
    }
    feed_via vssd2 met4 met5 $_s1 $_ty1 $_s2 $_ty2
    puts "power_plan.tcl: ADC macro $_k: vccd2 drop x $_c1-$_c2 onto its ring's left side, vssd2 drop x $_s1-$_s2 onto its ring's top side (y $_ty1-$_ty2)"
}
# The sixth pin, vccd2 in the middle of the vssd2 pad (y 2019.31-2042.57): the
# supply side of that pad's clamp, which the frame joins to the vccd2 pad by its
# thin line only. It carries none of the ADC's current. It is joined to the vccd2
# wire across the top so that this pad's clamp, too, is across the rail through
# 20 um of metal, as the template's connection blocks do for vccd1/vssd1, and so
# that every pin of the rail is wired in this database: met3 to the second band of
# the left margin (passing under the vssd2 riser, which is met4), met4 from there up.
lassign [grid_band met4 1] _cx1 _cx2   ;# x 113.25-133.25
feed_wire vccd2 met3 $_die_x1 2019.31 $_cx2 2042.57
feed_wire vccd2 met4 $_cx1 2019.31 $_cx2 $_cy2
feed_via vccd2 met3 met4 $_cx1 2019.31 $_cx2 2042.57
feed_via vccd2 met4 met5 $_cx1 $_cy1 $_cx2 $_cy2
puts "power_plan.tcl: vccd2: the clamp pin of the vssd2 pad joined on met4 x $_cx1-$_cx2"
# The reference ($vref_net: pad 15's analog_noesd_io or analog_io pin, config.tcl's
# adc_vref_pin). Both pins are met2 on the top edge, above the macro's right-hand
# side (analog_noesd_io[15] x 2972.39-2973.46, analog_io[15] x 2981.80-2982.44).
# Like vccd2 and vssd2 the feeder runs on met4 in a free band between two sets of the
# grid, 20 um wide: the band nearest the pin (met4 band 72, x 2953.25-2973.25, for
# either pin). It stops 2 um short of the grid's stripes and 0.9 um short of the
# macro's vdda block wires (from x 2974.12), and crosses the vccd2 and vssd2 rings'
# top sides (met5, other nets) on its way down to the reference ring's top side,
# which it joins with a via array. At the top, 60 um of met2 down from the pin and a
# met3 patch from the pin across to the band join it, each overlap covered with vias
# (y 4705.02-4765.02, under the core rings, where the earlier met3 strap was): the
# met2's own length hardly counts. The met2 is 2.4 um wide where no other pin of the
# frame is within 2 um of it, else as wide as the pin.
lassign [blockring_seg $vref_net top] _rx1 _ry1 _rx2 _ry2
set _vpin {}
foreach _ls [get_db [get_db ports $vref_net] .physical_pins.layer_shapes] {
    if {[get_db $_ls .layer.name] eq "met2"} { set _vpin [lindex [get_db $_ls .shapes.rect] 0] }
}
if {$_vpin eq ""} { error "power_plan.tcl: the reference port $vref_net has no met2 pin" }
lassign $_vpin _vx1 _vy1 _vx2 _vy2
set _vxc [expr {($_vx1 + $_vx2) / 2.0}]
# the band whose middle is nearest the pin
lassign [grid_band met4 0] _b0 _b0e
set _vk [expr {round(($_vxc - $_b0 - 10.0) / 40.0)}]
lassign [grid_band met4 $_vk] _vb1 _vb2
if {$_vb1 < $_rx1 || $_vb2 > $_rx2} { error "power_plan.tcl: the reference band $_vk (x $_vb1-$_vb2) is not over the reference ring's top side (x $_rx1-$_rx2)" }
# Width (8 Dec, four macros on the core). The macro agent's condition: the route from
# the pad to each macro at or below about 10 ohm, all four converting together. With
# one 20 um feeder and one 20 um trunk the worst macro saw 15.1 ohm (Voltus, the
# drop with all four drawing over one macro's current: the feeder and the trunk's
# first segments carry the others' current too). So instance 0's feeder is two met4
# bands side by side (ADC_VREF_FEEDERS: offsets from the band nearest the pin) and the
# trunk two met5 bands (ADC_VREF_TRUNK_BANDS, below). The second feeder band (73)
# lies over the reference ring's top side, clear of the right-hand vssa strap's
# block wire (6.9 um) and of the vssd2 ring's right side.
set ADC_VREF_FEEDERS {0 1}
set _vfeed {}
foreach _o $ADC_VREF_FEEDERS {
    lassign [grid_band met4 [expr {$_vk + $_o}]] _f1 _f2
    if {$_f1 < $_rx1 || $_f2 > $_rx2} { error "power_plan.tcl: the reference feeder band [expr {$_vk + $_o}] (x $_f1-$_f2) is not over the reference ring's top side (x $_rx1-$_rx2)" }
    lappend _vfeed [list $_f1 $_f2]
}
set _vfx1 [lindex [lindex [lsort -real -index 0 $_vfeed] 0] 0]
set _vfx2 [lindex [lindex [lsort -real -index 1 $_vfeed] end] 1]
# the met2 strap: 2.4 um round the pin if no other port's pin comes within 2 um
set _m1 [expr {min($_vx1, $_vxc - 1.2)}]
set _m2 [expr {max($_vx2, $_vxc + 1.2)}]
foreach _p [get_db ports] {
    # (compared here, not in -if: the name has brackets, which an -if string would run)
    if {[get_db $_p .name] eq $vref_net} continue
    foreach _ls [get_db $_p .physical_pins.layer_shapes] {
        if {[get_db $_ls .layer.name] ne "met2"} continue
        foreach _r [get_db $_ls .shapes.rect] {
            lassign $_r _px1 _py1 _px2 _py2
            if {$_py2 > 4700.0 && $_px2 > $_m1 - 2.0 && $_px1 < $_m2 + 2.0} { set _m1 $_vx1; set _m2 $_vx2 }
        }
    }
}
create_shape -net $vref_net -layer met2 -rect [list $_m1 4705.02 $_m2 $_die_y2] -shape stripe -status fixed
create_shape -net $vref_net -layer met3 -rect [list [expr {min($_vfx1, $_m1)}] 4705.02 [expr {max($_vfx2, $_m2)}] 4765.02] -shape stripe -status fixed
foreach _f $_vfeed {
    lassign $_f _f1 _f2
    create_shape -net $vref_net -layer met4 -rect [list $_f1 $_ry1 $_f2 4765.02] -shape stripe -status fixed
}
update_power_vias -add_vias 1 -orthogonal_only 0 -nets $vref_net -area [list [list $_m1 4705.02 $_m2 4765.02]] -bottom_layer met2 -top_layer met3
if {[llength [get_db [get_db nets $vref_net] .special_vias -if {.via_def.name == M2M3*}]] == 0} { error "power_plan.tcl: no met2-met3 via from the reference pin's strap" }
# (the met3 patch is taller than wide, so ViaGen takes it for a vertical wire like the
# met4 strap and, by default, joins crossing wires only: IMPPP-532 and no via. The
# via is made without that restriction first; feed_via then counts its cuts.)
foreach _f $_vfeed {
    lassign $_f _f1 _f2
    update_power_vias -add_vias 1 -orthogonal_only 0 -nets $vref_net -area [list [list $_f1 4705.02 $_f2 4765.02]] -bottom_layer met3 -top_layer met4
    feed_via $vref_net met3 met4 $_f1 4705.02 $_f2 4765.02
}
# onto the ring: ViaGen given -area drops vias wherever wires of the net cross in the
# box and as large as the crossing allows; generate_special_via_area_only holds them
# to the box (and then -area has to be four numbers: a list of boxes gives IMPPP-183
# and no via at all)
foreach _f $_vfeed {
    lassign $_f _f1 _f2
    set_db generate_special_via_area_only true
    if {[catch {update_power_vias -add_vias 1 -nets $vref_net -area [list $_f1 $_ry1 $_f2 $_ry2] -bottom_layer met4 -top_layer met5} _err]} {
        puts "power_plan.tcl: reference: the area-only via call failed: $_err"
    }
    set_db generate_special_via_area_only false
    feed_via $vref_net met4 met5 $_f1 $_ry1 $_f2 $_ry2
}
puts "power_plan.tcl: reference $vref_net: met2 x $_m1-$_m2 from the pin, met3 across to met4 bands [lmap _o $ADC_VREF_FEEDERS {expr {$_vk + $_o}}] ([join $_vfeed {, }]), down onto the ring's top side y $_ry1-$_ry2"
# The other macros' reference (the user's plan, 6 Dec): 20 um met5 trunks across
# (ADC_VREF_TRUNK_BANDS; two since 8 Dec, see above), in free met5 bands between the
# rings' tops (y to 4200.92) and the core ring, from instance 0's feeders (which they
# cross with via arrays) to the leftmost macro; from them a met4 stem per macro, in
# the band that stands where instance 0's first feeder does relative to that macro,
# down onto the macro's reference ring's top side, crossing its vccd2 and vssd2 rings'
# tops and the other ADC wires that run across on met5 (other nets: no via).
set ADC_VREF_TRUNK_BANDS {104 114}    ;# met5, y 4238.43-4258.43 and 4638.43-4658.43
if {[llength $adc_insts] > 1} {
    set _vtop 0.0
    foreach _tb $ADC_VREF_TRUNK_BANDS {
        lassign [grid_band met5 $_tb] _vt1 _vt2
        if {$_vt1 < $_ry2 + 20.0 || $_vt2 > 4700.0} { error "power_plan.tcl: the reference trunk (band $_tb, y $_vt1-$_vt2) is not between the rings' tops and the core ring" }
        foreach _ob [concat 107 108 $_vssd2_across_bands $_vccd2_across_bands $_vssd2_bridge_extra 48] {
            if {$_ob == $_tb} { error "power_plan.tcl: the reference trunk's band $_tb is a vccd2/vssd2 band" }
        }
        set _vtop [expr {max($_vtop, $_vt2)}]
    }
    set _stems {}
    foreach _f $_vfeed { lappend _stems [list 0 {*}$_f] }
    for {set _k 1} {$_k < [llength $adc_insts]} {incr _k} {
        if {[info exists adc_above($_k)]} continue   ;# fed from the macro above it (below)
        lassign [lindex [get_db [lindex $adc_insts $_k] .bbox] 0] _kx1
        set _dk [expr {int(round(($_a0x1 - $_kx1) / 40.0))}]
        lassign [grid_band met4 [expr {$_vk - $_dk}]] _t1 _t2
        lassign [blockring_seg $vref_net top $_k] _qx1 _qy1 _qx2 _qy2
        if {$_t1 < $_qx1 || $_t2 > $_qx2} { error "power_plan.tcl: the reference stem of ADC macro $_k (x $_t1-$_t2) is not over its reference ring's top side (x $_qx1-$_qx2)" }
        create_shape -net $vref_net -layer met4 -rect [list $_t1 $_qy1 $_t2 $_vtop] -shape stripe -status fixed
        set_db generate_special_via_area_only true
        catch {update_power_vias -add_vias 1 -nets $vref_net -area [list $_t1 $_qy1 $_t2 $_qy2] -bottom_layer met4 -top_layer met5}
        set_db generate_special_via_area_only false
        feed_via $vref_net met4 met5 $_t1 $_qy1 $_t2 $_qy2
        lappend _stems [list $_k $_t1 $_t2]
    }
    set _tl [lindex [lindex $_stems end] 1]
    foreach _tb $ADC_VREF_TRUNK_BANDS {
        lassign [grid_band met5 $_tb] _vt1 _vt2
        create_shape -net $vref_net -layer met5 -rect [list $_tl $_vt1 $_vfx2 $_vt2] -shape stripe -status fixed
        foreach _st $_stems {
            lassign $_st _k _t1 _t2
            feed_via $vref_net met4 met5 $_t1 $_vt1 $_t2 $_vt2
        }
    }
    puts "power_plan.tcl: reference trunks met5 bands $ADC_VREF_TRUNK_BANDS, x $_tl-$_vfx2; stems (macro, x) [join $_stems {, }], up to y $_vtop"
}

# A macro that stands under another (floorplan.tcl's ADC_BELOW: instances 4 and 5
# under 1 and 0; six converters, 8 Dec) takes its three supplies from the rings of
# the macro above. The two have the same x and the same width (floorplan.tcl checks
# it), so each ring's met4 sides stand exactly over the lower macro's ring of the
# same net: both sides of each ring are drawn on down across the gap, 20 um of met4
# onto 20 um of met4, no via. On the way a side crosses only the outer rings' top
# and bottom sides, which are met5 and other nets (no via, as where the drops cross
# them at the top row), and the gap, where the grid's met4 is blocked over the
# sides' own strips (above).
# By squares (technology LEF, met4 0.047 ohm): what the lower macro's supply has
# more than the upper one's is the upper ring's own two sides in parallel (each
# about 712 um of 20 um met4, 1.7 ohm; 0.85 ohm the pair) and the two links (0.1 to
# 0.2 ohm the pair): about 1 ohm on each of the three nets; printed below.
# With two references (config.tcl's adc_vref2) the lower macro's reference ring is on
# the other reference's net: that ring is NOT joined to the one above (the two nets
# must stay apart), only vssd2 and vccd2 are, and adc_vref2.tcl brings the second
# reference to it from pad 14. A ring's side not drawn on leaves its strip of the gap
# empty (the grid's met4 stays out of it all the same).
foreach _k [lsort -integer [array names adc_above]] {
    set _j $adc_above($_k)
    set _msg {}
    set _apart {}
    foreach _n [adc_ring_nets_of $_k] _nu [adc_ring_nets_of $_j] {
        if {$_n ne $_nu} { lappend _apart "$_n (macro $_j's: $_nu)"; continue }
        set _rpar 0.0
        foreach _side {left right} {
            lassign [blockring_seg $_n $_side $_k] _l1 _m1 _l2 _m2
            lassign [blockring_seg $_n $_side $_j] _u1 _v1 _u2 _v2
            if {abs($_l1 - $_u1) > 0.001 || abs($_l2 - $_u2) > 0.001} {
                error "power_plan.tcl: ADC macro $_k's $_n ring's $_side side (x $_l1-$_l2) is not under macro $_j's (x $_u1-$_u2); the two macros must have the same x and width"
            }
            if {$_v1 - $_m2 < 1.0} { error "power_plan.tcl: ADC macro $_k's $_n ring ($_side side to y $_m2) is not below macro $_j's (from y $_v1)" }
            feed_wire $_n met4 $_l1 [expr {$_m2 - 1.0}] $_l2 [expr {$_v1 + 1.0}]
            # by squares: the link, and the upper ring's side it hangs from
            set _rpar [expr {$_rpar + 1.0 / (0.047 * (($_v1 - $_m2) + ($_v2 - $_v1)) / ($_l2 - $_l1))}]
        }
        lappend _msg [format "%s +%.2f ohm" $_n [expr {1.0 / $_rpar}]]
    }
    puts "power_plan.tcl: ADC macro $_k: its rings joined to macro $_j's above it, both met4 sides of each ring drawn on across the gap; by squares over macro $_j's own figure (that ring's two sides and the two links, in parallel): [join $_msg {, }]"
    if {[llength $_apart]} { puts "power_plan.tcl: ADC macro $_k: NOT joined to macro $_j's ring, another net: [join $_apart {, }]" }
}

# The second row's own way to the vssd2 pad (six converters, 8 Dec). With six macros
# returning through the risers that four had, the part of the vssd2 path they all
# share weighs half as much again (rail analysis, every macro drawing: 14.5 ohm seen
# by one macro against 8.5 with four). The middle risers (bands 40 and 41) pass the
# second row on their way up from the pad's bridges, 300 um to its left: met5 straps
# (ADC_VSSD2_LOW_BANDS, free met5 bands level with the rings' sides) run from them
# to the left side of the vssd2 ring of the second-row macro nearest them, a via
# array on each riser and on the ring's side, and on from that macro's ring to the
# next second-row macro's, ring side to ring side. Through the rings' links (above)
# the top row's macros have that way down as well.
# met5 only, on purpose: it carries no signal. (Tried first, 8 Dec: two met4 risers
# of the second row's own up the channel between the two expansion memories. Lower
# still, 7.7 ohm against the straps' figure below, but the last full build routes
# 12 mm of signal wire of 130 nets in each of those two bands.)
# None of it is needed for a macro to be supplied (the piece check below passes
# without), so a strap that does not fit is left out with a line here, not an error.
set ADC_VSSD2_LOW_BANDS {67 70}    ;# met5 bands of the straps (y 2758.43-2778.43, 2878.43-2898.43); {}: none
if {[array size adc_above] && [llength $ADC_VSSD2_LOW_BANDS]} {
    # the second-row macros from the left
    set _low {}
    foreach _k [array names adc_above] { lappend _low [list [lindex $adc_ringbox($_k) 0] $_k] }
    set _low [lsort -real -index 0 $_low]
    set _k [lindex [lindex $_low 0] 1]
    lassign [blockring_seg vssd2 left $_k] _u1 _v1 _u2 _v2
    set _mx1 [lindex [lindex $_mids 0] 0]
    foreach _b $ADC_VSSD2_LOW_BANDS {
        lassign [grid_band met5 $_b] _t1 _t2
        set _why ""
        if {$_t1 < $_v1 + 20.0 || $_t2 > $_v2 - 20.0} { set _why "it is not level with ADC macro $_k's vssd2 ring's left side (y $_v1-$_v2)" }
        if {$_u1 - $_xmid < 20.0} { set _why "ADC macro $_k's ring (from x $_u1) is not right of the middle risers (to x $_xmid)" }
        for {set _q 0} {$_q < [llength $adc_insts]} {incr _q} {
            if {$_q == $_k} continue
            lassign $adc_ringbox($_q) _m1 _n1 _m2 _n2
            if {$_mx1 < $_m2 + 2.0 && $_u2 > $_m1 - 2.0 && $_t1 < $_n2 + 2.0 && $_t2 > $_n1 - 2.0} { set _why "ADC macro $_q's rings are in its way" }
        }
        if {$_why ne ""} { puts "power_plan.tcl: vssd2: no strap from the middle risers to the second row in met5 band $_b (y $_t1-$_t2): $_why"; continue }
        feed_wire vssd2 met5 $_mx1 $_t1 $_u2 $_t2
        foreach _r $_mids { lassign $_r _r1 _r2; feed_via vssd2 met4 met5 $_r1 $_t1 $_r2 $_t2 }
        feed_via vssd2 met4 met5 $_u1 $_t1 $_u2 $_t2
        puts "power_plan.tcl: vssd2: a met5 strap from the middle risers ([join $_mids {, }]) to ADC macro $_k's ring's left side, x $_mx1-$_u2, y $_t1-$_t2"
        # the other second-row macros: ring side to ring side, at the same height
        for {set _i 1} {$_i < [llength $_low]} {incr _i} {
            set _ka [lindex [lindex $_low [expr {$_i - 1}]] 1]
            set _kc [lindex [lindex $_low $_i] 1]
            lassign [blockring_seg vssd2 right $_ka] _p1 _q1 _p2 _q2
            lassign [blockring_seg vssd2 left $_kc]  _w1 _z1 _w2 _z2
            if {$_t1 < max($_q1, $_z1) + 20.0 || $_t2 > min($_q2, $_z2) - 20.0 || $_w1 - $_p2 < 20.0} {
                puts "power_plan.tcl: vssd2: no strap between ADC macros $_ka and $_kc in met5 band $_b (y $_t1-$_t2): it is not level with both rings' sides (y $_q1-$_q2, $_z1-$_z2)"
                continue
            }
            feed_wire vssd2 met5 $_p1 $_t1 $_w2 $_t2
            feed_via vssd2 met4 met5 $_p1 $_t1 $_p2 $_t2
            feed_via vssd2 met4 met5 $_w1 $_t1 $_w2 $_t2
            puts "power_plan.tcl: vssd2: ADC macros $_ka and $_kc: their rings tied by a met5 strap, x $_p1-$_w2, y $_t1-$_t2"
        }
    }
}

# The grid (pattern and area: see above, before the ADC's ring)
add_stripes -nets {vccd1 vssd1} -layer met4 -direction vertical   -width $_g_width -spacing $_g_space -set_to_set_distance $_g_pitch -start_from left   -start_offset $_g_off(met4) -stop_offset 0 -area $_pdn_area -switch_layer_over_obs false -max_same_layer_jog_length 2 -pad_core_ring_top_layer_limit 6 -pad_core_ring_bottom_layer_limit 2 -block_ring_top_layer_limit 6 -block_ring_bottom_layer_limit 2 -use_wire_group 0 -snap_wire_center_to_grid none -area_blockage $power_stripes_blockage_str
add_stripes -nets {vccd1 vssd1} -layer met5 -direction horizontal -width $_g_width -spacing $_g_space -set_to_set_distance $_g_pitch -start_from bottom -start_offset $_g_off(met5) -stop_offset 0 -area $_pdn_area -switch_layer_over_obs false -max_same_layer_jog_length 2 -pad_core_ring_top_layer_limit 6 -pad_core_ring_bottom_layer_limit 2 -block_ring_top_layer_limit 6 -block_ring_bottom_layer_limit 2 -use_wire_group 0 -snap_wire_center_to_grid none -area_blockage $power_stripes_blockage_m5_str

### What add_stripes drew, against what the pattern and the blockages say it must:
### one stripe per net and set across the whole area, cut where it crosses a
### blockage. A stripe that the tool leaves out or breaks beside one of the ADC's
### feeders (it works round other nets' wires without saying much) stops the script.
### Not judged: the stripes that run along a side of the core ring, of which the tool
### draws some and not others (IMPPP-354).
# the expected pieces of a layer as {net x1 y1 x2 y2}, and the core ring's sides on
# that layer as {lo hi} pairs across the stripes' direction
proc grid_expect {layer blockages} {
    global _pdn_area _g_width _g_space _g_pitch _g_off
    lassign $_pdn_area ax1 ay1 ax2 ay2
    set vert [expr {$layer eq "met4"}]
    if {$vert} { set lo $ax1; set hi $ax2; set s1 $ay1; set s2 $ay2 } else { set lo $ay1; set hi $ay2; set s1 $ax1; set s2 $ax2 }
    set ring {}
    foreach w [get_db [get_db nets {vccd1 vssd1}] .special_wires -if ".shape == ring && .layer.name == $layer"] {
        lassign [lindex [get_db $w .rect] 0] x1 y1 x2 y2
        if {$vert} { lappend ring $x1 $x2 } else { lappend ring $y1 $y2 }
    }
    set pieces {}
    for {set p [expr {$lo + $_g_off($layer)}]} {$p < $hi} {set p [expr {$p + $_g_pitch}]} {
        set a $p
        foreach net {vccd1 vssd1} {
            set b [expr {$a + $_g_width}]
            set onring [expr {$b > $hi}]
            foreach {ra rb} $ring { if {$a < $rb && $b > $ra} { set onring 1 } }
            if {!$onring} {
                set segs [list $s1 $s2]
                foreach blk $blockages {
                    lassign $blk bx1 by1 bx2 by2
                    if {$vert} { set ba $bx1; set bb $bx2; set c1 $by1; set c2 $by2 } else { set ba $by1; set bb $by2; set c1 $bx1; set c2 $bx2 }
                    if {$a >= $bb || $b <= $ba} continue
                    set ns {}
                    foreach {u v} $segs {
                        if {$c2 <= $u || $c1 >= $v} { lappend ns $u $v; continue }
                        if {$c1 > $u} { lappend ns $u $c1 }
                        if {$c2 < $v} { lappend ns $c2 $v }
                    }
                    set segs $ns
                }
                foreach {u v} $segs {
                    if {$vert} { lappend pieces [list $net $a $u $b $v] } else { lappend pieces [list $net $u $a $v $b] }
                }
            }
            set a [expr {$b + $_g_space}]
        }
    }
    return [list $pieces $ring]
}
foreach {_ly _blk} [list met4 $power_stripes_blockage met5 $_adc_blockages] {
    lassign [grid_expect $_ly $_blk] _want _ring
    set _have {}
    foreach _w [get_db [get_db nets {vccd1 vssd1}] .special_wires -if ".shape == stripe && .layer.name == $_ly"] {
        lappend _have [list [get_db $_w .net.name] {*}[lindex [get_db $_w .rect] 0]]
    }
    # every expected piece is there: same net, same place across (0.01 um), ends within 1 um
    set _left $_have
    foreach _e $_want {
        lassign $_e _en _e1 _f1 _e2 _f2
        set _i 0
        set _found -1
        foreach _h $_left {
            lassign $_h _hn _h1 _k1 _h2 _k2
            if {$_hn eq $_en && abs($_h1-$_e1) < ($_ly eq "met4" ? 0.01 : 1.0) && abs($_h2-$_e2) < ($_ly eq "met4" ? 0.01 : 1.0)
                             && abs($_k1-$_f1) < ($_ly eq "met4" ? 1.0 : 0.01) && abs($_k2-$_f2) < ($_ly eq "met4" ? 1.0 : 0.01)} { set _found $_i; break }
            incr _i
        }
        if {$_found < 0} { error "power_plan.tcl: add_stripes did not leave the $_ly stripe of $_en at $_e1 $_f1 $_e2 $_f2 (left out, or cut short or in two)" }
        set _left [lreplace $_left $_found $_found]
    }
    # and nothing else, except along the core ring's sides
    set _on 0
    foreach _h $_left {
        lassign $_h _hn _h1 _k1 _h2 _k2
        set _ok 0
        foreach {_ra _rb} $_ring {
            if {($_ly eq "met4" && $_h1 < $_rb && $_h2 > $_ra) || ($_ly eq "met5" && $_k1 < $_rb && $_k2 > $_ra)} { set _ok 1 }
        }
        if {!$_ok} { error "power_plan.tcl: add_stripes drew a $_ly stripe of $_hn at $_h1 $_k1 $_h2 $_k2 that the pattern and the blockages do not explain" }
        incr _on
    }
    puts "power_plan.tcl: $_ly stripes: [llength $_have] drawn; all [llength $_want] that the pattern and the blockages call for are there, $_on more along the core ring"
}

### DFFRAM supplies: a via4 wherever a met5 stripe crosses one of a block's met4
### straps of the same net (add_stripes leaves block pins alone here)
foreach _m [of_mem_insts] {
    update_power_vias -add_vias 1 -nets {vccd1 vssd1} -area [get_db $_m .bbox] -bottom_layer met4 -top_layer met5 \
        -skip_via_on_pin {pad cover standardcell} -skip_via_on_wire_shape {noshape}
}

### vccd1 (the macro's vdd) from the grid: the grid's vccd1 met5 stripes stop at the
### stripe blockage, 20 um from the macro. Those level with the macro are extended
### over the outer rings' met4 sides (vdda1, vssa1: other layer, no via) onto the
### vccd1 ring's left and right sides. No met5 ring segment is in their way there.
#lassign [blockring_seg vccd1 left]  _lx1 _ly1 _lx2 _ly2
#lassign [blockring_seg vccd1 right] _rx1 _ry1 _rx2 _ry2
#set _n 0
#foreach _w [get_db [get_db nets vccd1] .special_wires -if {.layer.name == met5 && .shape == stripe}] {
#    lassign [lindex [get_db $_w .rect] 0] _wx1 _wy1 _wx2 _wy2
#    if {$_wy1 < $_ay1 || $_wy2 > $_ay2} continue
#    if {abs($_wx2 - ($_ax1 - 20)) < 1.0} {
#        create_shape -net vccd1 -layer met5 -rect [list [expr {$_wx2 - 0.5}] $_wy1 $_lx2 $_wy2] -shape stripe -status fixed; incr _n
#    } elseif {abs($_wx1 - ($_ax2 + 20)) < 1.0} {
#        create_shape -net vccd1 -layer met5 -rect [list $_rx1 $_wy1 [expr {$_wx1 + 0.5}] $_wy2] -shape stripe -status fixed; incr _n
#    }
#}
#if {$_n < 4} { error "power_plan.tcl: only $_n vccd1 stripes reach the ADC's vccd1 ring" }
#update_power_vias -add_vias 1 -nets vccd1 -area [list [list $_lx1 $_ay1 $_lx2 $_ay2] [list $_rx1 $_ay1 $_rx2 $_ay2]] -bottom_layer met4 -top_layer met5
#puts "power_plan.tcl: $_n vccd1 met5 stripes extended onto the ADC's vccd1 ring (x $_lx1-$_lx2 and $_rx1-$_rx2)"

### Stripe/ring vias and the standard-cell rails
update_power_vias -add_vias 1 -nets {vccd1 vssd1} -bottom_layer met4 -top_layer met5
### Standard-cell rails: route_special draws the met1 followpins only, and
### update_power_vias then drops the via stacks from the rails to the met4 stripes.
### One route_special call doing both, as the chip-level plan has it, needs well over
### an hour here: the template's 40 um stripe pitch gives ~100k rail/stripe crossings
### (it took 16 min for 26k on the chip). ViaGen does the same in seconds.
route_special -connect {core_pin} -core_pin_target none -nets {vccd1 vssd1} -layer_change_range {met1 met1} -crossover_via_layer_range {met1 met1} -target_via_layer_range {met1 met1} -allow_jogging 0 -allow_layer_change 0
set _rails [llength [get_db [get_db nets {vccd1 vssd1}] .special_wires -if {.shape == followpin}]]
if {$_rails == 0} { error "power_plan.tcl: route_special drew no standard-cell rails" }
update_power_vias -add_vias 1 -nets {vccd1 vssd1} -bottom_layer met1 -top_layer met4
set _v1 [llength [get_db [get_db nets {vccd1 vssd1}] .special_vias -if {.via_def.name == M1M2*}]]
puts "power_plan.tcl: $_rails rail segments, $_v1 rail via stacks to the met4 grid"
if {$_v1 < $_rails} { error "power_plan.tcl: only $_v1 via stacks for $_rails rail segments" }

### Checks, as in the chip-level plan
set _li1 [get_db [get_db nets [concat {vccd1 vssd1} $adc_ring_nets]] .special_wires -if {.layer.name == li1}]
if {[llength $_li1]} {
  error "power_plan.tcl: [llength $_li1] power wires on li1, e.g. [get_db [lindex $_li1 0] .net.name] [get_db [lindex $_li1 0] .rect]"
}
puts "power_plan.tcl: no power wires on li1"
# One piece per supply. Sign-off LVS joins the frame's supplies by name, so it cannot
# tell a wired pin from an open one, nor notice a missing wire or via; this has to.
# For each of the ADC's supply nets the special wires and vias must form a single
# connected piece, and overlapping it must lie every pin of the net on the frame's
# boundary and every port of the macro's supply pin (the LEF gives a supply pin one
# PORT per strap, and the straps of a pin need not be joined inside the macro).
# two shapes of one layer are joined if they overlap, by 0.05 um at least each way:
# shapes that only meet at an edge or a corner do not count
proc pg_touch {la a lb b} {
    if {$la ne $lb} { return 0 }
    lassign $a x1 y1 x2 y2
    lassign $b p1 q1 p2 q2
    return [expr {min($x2,$p2) - max($x1,$p1) >= 0.05 && min($y2,$q2) - max($y1,$q1) >= 0.05}]
}
# The pieces of a net: its special wires and the bottom and top pads of its special
# vias, each as {layer rect}, grouped by what overlaps on a layer or is one via.
proc pg_pieces {net} {
    set nodes {}
    set link {}
    foreach w [get_db [get_db nets $net] .special_wires] {
        lappend nodes [list [get_db $w .layer.name] [lindex [get_db $w .rect] 0]]
    }
    foreach v [get_db [get_db nets $net] .special_vias] {
        set first [llength $nodes]
        foreach r [get_db $v .bottom_rects] { lappend nodes [list [get_db $v .via_def.bottom_layer.name] $r] }
        foreach r [get_db $v .top_rects]    { lappend nodes [list [get_db $v .via_def.top_layer.name] $r] }
        for {set i [expr {$first + 1}]} {$i < [llength $nodes]} {incr i} { lappend link $first $i }
    }
    set n [llength $nodes]
    for {set i 0} {$i < $n} {incr i} { set p($i) $i }
    for {set i 0} {$i < $n} {incr i} {
        lassign [lindex $nodes $i] la ra
        for {set j [expr {$i + 1}]} {$j < $n} {incr j} {
            lassign [lindex $nodes $j] lb rb
            if {[pg_touch $la $ra $lb $rb]} { lappend link $i $j }
        }
    }
    foreach {i j} $link {
        while {$p($i) != $i} { set i $p($i) }
        while {$p($j) != $j} { set j $p($j) }
        if {$i != $j} { set p($j) $i }
    }
    for {set i 0} {$i < $n} {incr i} {
        set r $i
        while {$p($r) != $r} { set r $p($r) }
        lappend piece($r) [lindex $nodes $i]
    }
    set out {}
    foreach r [array names piece] { lappend out $piece($r) }
    return $out
}
# adc_one_piece net: the check above for one of the ADC's supply nets (the macros'
# ports on it: each macro's pins whose net, adc_supply_of, is this one)
proc adc_one_piece {_net} {
    global adc_insts
    set _pieces [pg_pieces $_net]
    if {[llength $_pieces] != 1} {
        set _d {}
        foreach _p $_pieces { lappend _d "[llength $_p] shapes with [lindex $_p 0]" }
        error "power_plan.tcl: the special wires and vias of $_net are in [llength $_pieces] separate pieces, not one: [join $_d {; }]"
    }
    set _piece [lindex $_pieces 0]
    # what has to lie on it: {description {layer rect layer rect ...}}, one entry per
    # pin of the frame and per port of the macro's pin
    set _must {}
    foreach _pp [get_db [get_db ports $_net] .physical_pins] {
        set _alt {}
        foreach _ls [get_db $_pp .layer_shapes] {
            foreach _r [get_db $_ls .shapes.rect] { lappend _alt [get_db $_ls .layer.name] $_r }
        }
        lappend _must [list "the frame's pin of $_net" $_alt]
    }
    set _nframe [llength $_must]
    set _nmac 0
    for {set _k 0} {$_k < [llength $adc_insts]} {incr _k} {
        set _inst [lindex $adc_insts $_k]
        lassign [lindex [get_db $_inst .bbox] 0] _ox _oy
        set _on 0
        dict for {_pin _pnet} [adc_supply_of $_k] {
            if {$_pnet ne $_net} continue
            set _on 1
            foreach _pp [get_db [get_db $_inst .base_cell.pg_base_pins -if ".base_name == $_pin"] .physical_pins] {
                set _alt {}
                foreach _ls [get_db $_pp .layer_shapes] {
                    foreach _r [get_db $_ls .shapes.rect] {
                        lassign $_r _x1 _y1 _x2 _y2
                        lappend _alt [get_db $_ls .layer.name] [list [expr {$_x1 + $_ox}] [expr {$_y1 + $_oy}] [expr {$_x2 + $_ox}] [expr {$_y2 + $_oy}]]
                    }
                }
                lappend _must [list "port [get_db $_pp .port_number] of ADC macro [get_db $_inst .name]'s $_pin" $_alt]
            }
        }
        incr _nmac $_on
    }
    if {$_nframe == 0 || [llength $_must] == $_nframe} { error "power_plan.tcl: $_net: $_nframe pins on the frame's boundary and [expr {[llength $_must] - $_nframe}] ports on the macro found; there must be both" }
    foreach _m $_must {
        lassign $_m _what _alt
        set _hit 0
        foreach {_ly _r} $_alt {
            foreach _nd $_piece {
                if {[pg_touch $_ly $_r [lindex $_nd 0] [lindex $_nd 1]]} { set _hit 1; break }
            }
            if {$_hit} break
        }
        if {!$_hit} { error "power_plan.tcl: $_what, $_alt, is not reached by the special wires of $_net" }
    }
    puts "power_plan.tcl: $_net: one connected piece ([llength $_piece] wires and via pads) with $_nframe pins of the frame and [expr {[llength $_must] - $_nframe}] ports of the $_nmac macros on it"
}
# (a second reference, config.tcl's adc_vref2, is routed after the analog inputs, by
# adc_vref2.tcl, and checked there)
set _adc_vref_later [lrange $adc_vref_set 1 end]
foreach _net $adc_ring_nets {
    if {[lsearch -exact $_adc_vref_later $_net] >= 0} continue
    adc_one_piece $_net
}
# The grid keeps clear of the ADC's ring and feeders: no wire of vccd1/vssd1, and no
# wire or via pad of another of the ADC's supplies, within the spacing for wide metal
# (0.4 um on met3 and met4, 1.6 um on met5) of a wire or via pad of one of the ADC's
# supply nets. A stripe that the blockage does not stop is caught here, and so is a
# via stack of one supply that ViaGen spreads towards another's strap.
proc adc_spacing_check {adc_ring_nets} {
    foreach {_ly _sp} {met3 0.4 met4 0.4 met5 1.6} {
        set _adc {}
        set _all {}
        foreach _n [concat $adc_ring_nets {vccd1 vssd1}] {
            foreach _w [get_db [get_db nets $_n] .special_wires -if ".layer.name == $_ly"] {
                set _e [list $_n {*}[lindex [get_db $_w .rect] 0]]
                lappend _all $_e
                if {[lsearch -exact $adc_ring_nets $_n] >= 0} { lappend _adc $_e }
            }
        }
        foreach _n $adc_ring_nets {
            foreach _v [get_db [get_db nets $_n] .special_vias] {
                foreach {_side _rects} {bottom_layer bottom_rects top_layer top_rects} {
                    if {[get_db $_v .via_def.$_side.name] ne $_ly} continue
                    foreach _r [get_db $_v .$_rects] {
                        set _e [list $_n {*}$_r]
                        lappend _all $_e
                        lappend _adc $_e
                    }
                }
            }
        }
        foreach _a $_adc {
            lassign $_a _an _p1 _q1 _p2 _q2
            foreach _b $_all {
                lassign $_b _bn _r1 _s1 _r2 _s2
                if {$_an eq $_bn} continue
                # (0.001 um short of the spacing: shapes exactly at it are legal, and sums of decimals are not exact)
                if {$_r1 < $_p2 + $_sp - 0.001 && $_r2 > $_p1 - $_sp + 0.001 && $_s1 < $_q2 + $_sp - 0.001 && $_s2 > $_q1 - $_sp + 0.001} {
                    error "power_plan.tcl: $_ly: $_bn wire or via pad {$_r1 $_s1 $_r2 $_s2} is within $_sp um of $_an wire or via pad {$_p1 $_q1 $_p2 $_q2}"
                }
            }
        }
        puts "power_plan.tcl: $_ly: [llength $_adc] wires and via pads of the ADC's supplies, no other net's within $_sp um"
    }
}
set _now {}
foreach _n $adc_ring_nets { if {[lsearch -exact $_adc_vref_later $_n] < 0} { lappend _now $_n } }
adc_spacing_check $_now
# every DFFRAM strap must be fed: at least one via4 per strap and net would be
# strap count x stripe count; require a via on each net for each block and report
foreach _m [of_mem_insts] {
    lassign [lindex [get_db $_m .bbox] 0] _x1 _y1 _x2 _y2
    foreach _n {vccd1 vssd1} {
        set _k 0
        foreach _v [get_db [get_db nets $_n] .special_vias] {
            lassign [lindex [get_db $_v .point] 0] _vx _vy
            if {$_vx > $_x1 && $_vx < $_x2 && $_vy > $_y1 && $_vy < $_y2 && [string match M4M5* [get_db $_v .via_def.name]]} { incr _k }
        }
        set _straps [llength [get_db [get_db $_m .base_cell.pg_base_pins -if ".base_name == [expr {$_n eq {vccd1} ? {VPWR} : {VGND}}]"] .physical_pins.layer_shapes.shapes.rect]]
        if {$_k < $_straps} { error "power_plan.tcl: only $_k $_n met4-met5 vias on [get_db $_m .name], which has $_straps straps" }
        puts "power_plan.tcl: DFFRAM [get_db $_m .name]: $_k $_n via4 on $_straps straps"
    }
}

### The ADC's two analog inputs, pad to macro: fixed 5 um wires on met3 and met4,
### drawn here, after the grid, and left alone by the router (adc_inputs.tcl). Sets
### adc_input_nets.
source ../scripts/adc_inputs.tcl

### The second reference (config.tcl's adc_vref2): from pad 14's pin to the second
### row's reference rings, drawn after the inputs, round what they and the grid took
### (adc_vref2.tcl); then the checks above for its net, and the spacing check again
### over all the ADC's supply nets.
if {[llength $_adc_vref_later]} {
    source ../scripts/adc_vref2.tcl
    foreach _net $_adc_vref_later { adc_one_piece $_net }
    adc_spacing_check $adc_ring_nets
}

### The tool's own DRC of what is in the database now: special wires and vias, macros
### and pins (cells are not placed yet and are skipped). The loops above see neither
### the vias of vccd1/vssd1 (the rails' stacks have met2 and met3 pads, and they pass
### the ADC's met3 straps) nor cut spacing. A marker that names one of the ADC's
### supply nets or its inputs stops the script. The others are counted: the frame's vccd1/vssd1 pins
### against the connection blocks' met3 obstruction are expected, six of them
### (route_drc.tcl leaves them out in the same way).
file mkdir $REPORT_DIR
set_db check_drc_disable_rules out_of_die
check_drc -limit 100000 -out_file $REPORT_DIR/drc_power_plan.rpt
set _f [open $REPORT_DIR/drc_power_plan.rpt r]; set _txt [read $_f]; close $_f
set _all   [regexp -all -line {^(?!Bounds)[A-Za-z][A-Za-z ]*: \( } $_txt]
set _frame [regexp -all -line {^SHORT: .*Special Wire of Net v(cc|ss)d1 & Blockage of Cell v(cc|ss)d1_connection} $_txt]
set _names {}
foreach _n [concat $adc_ring_nets $adc_input_nets] { lappend _names [string map [list \[ \\\[ \] \\\]] $_n] }
set _re [format {^(?!Bounds)[A-Za-z][A-Za-z ]*: \( .*Net (%s)( |$).*$} [join $_names |]]
set _mine [regexp -all -line -inline $_re $_txt]
puts "power_plan.tcl: check_drc: $_all markers, $_frame of them frame pin / connection block, [expr {[llength $_mine] / 3}] naming an ADC supply or input ($REPORT_DIR/drc_power_plan.rpt)"
if {[llength $_mine]} {
    error "power_plan.tcl: check_drc: [expr {[llength $_mine] / 3}] markers name an ADC supply or input net, the first: [lindex $_mine 0]"
}
if {[catch {delete_markers -all} _err]} { puts "power_plan.tcl: the check's markers stay in the database ($_err)" }

### The supply nets are finished here. Each also has a port (the frame's pin), and
### NanoRoute otherwise "connects" that port with a minimum-width signal wire to the
### nearest rail: 44 um of 0.14 um met1 from the vccd1 and vssd1 pins, across the
### connection block. skip_routing is stored in the database. (config.tcl's lists,
### and the ADC's rail whether it is in them or not: vccd2 and vssd2 have three pins
### each on the left edge.)
set _skip [lsort -unique [concat $power_nets $ground_nets $adc_ring_nets]]
foreach _n $_skip {
    set_db [get_db nets $_n] .skip_routing true
}
puts "power_plan.tcl: skip_routing on $_skip"
