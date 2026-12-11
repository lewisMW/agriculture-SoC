# =====================================================================
# ir_drop_analog.tcl -- static IR drop and resistance of the ADC's supplies (the frame
# nets its vdda and ground pins are on, vccd2 and vssd2, and the reference net,
# pad 15's analog_noesd_io[15] or analog_io[15], and pad 14's for the second sensing
# peripheral's macros with config.tcl's adc_vref2) of the routed
# OpenFrame wrapper, with Innovus' early rail analysis.
#
#   innovus -stylus -no_gui -batch \
#     -execute "set DB <routed db dir>; set OUT <output dir>; set IVDDA_MA 1.0; set IVREF_MA 0.1" \
#     -files ir_drop_analog.tcl < /dev/null
#   (../../signoff/run_ir_drop_analog.sh does this and prints the summary)
#
# The only load on these nets is the sar_afe macro. Its library has no power data,
# so the ADC's own figures go in as currents: IVDDA_MA from vdda1 and IVREF_MA from
# the reference net (set_power on the macro instance, per supply net, as V x I); they
# return on vssa1. The sources are ideal, one at each of the wrapper's pin shapes of
# each net (the pad edge); the frame's pads, bond wires and package are not modelled.
# Besides the drop, the effective resistance from the pins to the macro's pins is
# reported per net, from Voltus' Reff analysis and as drop / current.
#
# Optional variables: QRC (as ir_drop.tcl), VDDA (1.8), VREF (1.8), TEMP (25),
# LIMIT_MV (per net, default 1 % of 1.8 V), CPUS (8).
# =====================================================================
foreach v {DB OUT} { if {![info exists $v]} { puts "IR_ANALOG_ERROR: set $v with -execute"; exit 1 } }
if {![info exists QRC]} {
    if {![info exists ::env(SKY130)]} { puts "IR_ANALOG_ERROR: set QRC (or the SKY130 environment variable) to find the extraction technology file"; exit 1 }
    set QRC [file join $::env(SKY130) quantus extraction typical qrcTechFile]
}
if {![file exists $QRC]} { puts "IR_ANALOG_ERROR: no extraction technology file $QRC"; exit 1 }
foreach {v d} {IVDDA_MA 1.0 IVREF_MA 1.0 VDDA 1.8 VREF 1.8 TEMP 25 LIMIT_MV 18.0 CPUS 8} { if {![info exists $v]} { set $v $d } }
file mkdir $OUT
set OUT [file normalize $OUT]

read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "ir_drop_analog.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
set_multi_cpu_usage -local_cpu $CPUS
set VIEW ""
set _hold [get_db [get_db analysis_views -if {.is_hold}] .name]
foreach _v [get_db [get_db analysis_views -if {.is_setup}] .name] { if {[lsearch -exact $_hold $_v] >= 0} { set VIEW $_v; break } }

# The ADC macros: every block with a vdda and a vref supply pin (one per ADC
# instance: sar_afe today, any macro of the same supplies later). Each draws IVDDA_MA
# and IVREF_MA; they share the nets.
set AFES {}
foreach _i [get_db insts -if {.base_cell.class == block}] {
    set _pgn [get_db $_i .base_cell.pg_base_pins.base_name]
    if {[lsearch -exact $_pgn vdda] >= 0 && [lsearch -exact $_pgn vref] >= 0} { lappend AFES $_i }
}
if {[llength $AFES] == 0} { puts "IR_ANALOG_ERROR: no ADC macro (a block with vdda and vref pins)"; exit 1 }
set AFE [lindex $AFES 0]
set AFE_NAME [get_db $AFE .name]
set AFE_NAMES [get_db $AFES .name]
# the macros' supply pins and the nets they are on. The ground pin is vssa on the
# macro without a digital supply (28 Nov) and vss on the earlier one; either way it
# is kept under the name vss below. Every macro on the same vdda and vss nets; the
# reference may be on two nets (config.tcl's adc_vref2, 9 Dec: the second sensing
# peripheral's macros on pad 14's pin): VREFS lists them, the first macro's first, and
# VREF_INSTS(<net>) the macros on each. NET(vref) is the first macro's.
set VREFS {}
array unset VREF_INSTS
foreach _a $AFES {
    foreach _p {vdda vref vss} {
        set _pg [get_db $_a .pg_pins -if ".base_name == $_p"]
        if {$_pg eq "" && $_p eq "vss"} { set _pg [get_db $_a .pg_pins -if {.base_name == vssa}] }
        if {$_pg eq ""} { puts "IR_ANALOG_ERROR: ADC macro [get_db $_a .name] has no $_p pin"; exit 1 }
        set _nn [get_db $_pg .net.name]
        if {$_p eq "vref"} {
            if {[lsearch -exact $VREFS $_nn] < 0} { lappend VREFS $_nn }
            lappend VREF_INSTS($_nn) [get_db $_a .name]
            if {![info exists NET(vref)]} { set NET(vref) $_nn }
            continue
        }
        if {[info exists NET($_p)] && $NET($_p) ne $_nn} { puts "IR_ANALOG_ERROR: ADC macro [get_db $_a .name]'s $_p is on $_nn, the first macro's on $NET($_p)"; exit 1 }
        set NET($_p) $_nn
    }
}
puts "IR_ANALOG: $AFE_NAME: vdda on $NET(vdda), vref on $NET(vref), vss on $NET(vss); currents $IVDDA_MA mA (vdda), $IVREF_MA mA (vref)"
if {[llength $VREFS] > 1} { puts "IR_ANALOG: vref nets: [join [lmap _v $VREFS {string cat $_v : [llength $VREF_INSTS($_v)]}] { }]" }
puts "IR_ANALOG: macros [llength $AFES]: $AFE_NAMES (each draws those currents)"
puts "IR_ANALOG: limit $LIMIT_MV mV"

# ---- 1. the ADC's currents, as power on each of its supply nets ---------------
set_db power_method static
set_db power_write_static_currents true
set_db power_output_dir $OUT/power
foreach _a $AFE_NAMES {
    set_power [expr {$VDDA * $IVDDA_MA}] -insts $_a -pg_net $NET(vdda)
}
foreach _v $VREFS {
    foreach _a $VREF_INSTS($_v) { set_power [expr {$VREF * $IVREF_MA}] -insts $_a -pg_net $_v }
}
report_power -view $VIEW -out_file $OUT/power.rpt
set _cur {}
foreach _n [concat [list $NET(vdda)] $VREFS [list $NET(vss)]] {
    set _f $OUT/static_$_n.ptiavg
    if {![file exists $_f]} { puts "IR_ANALOG_ERROR: report_power wrote no current file for $_n"; exit 1 }
    lappend _cur $_f
}

# ---- 2. technology-only power-grid library (as ir_drop.tcl) -------------------
set _fh [open $OUT/lef_qrc.map w]
foreach {_k _q _l} {metal metal1 met1  metal metal2 met2  metal metal3 met3  metal metal4 met4  metal metal5 met5
                    via via1 via  via via2 via2  via via3 via3  via via4 via4} { puts $_fh "$_k $_q lefdef $_l" }
close $_fh
set_pg_library_mode -cell_type techonly -extraction_tech_file $QRC -lef_layer_map $OUT/lef_qrc.map \
    -power_pins [list vdda $VDDA vref $VREF VPWR 1.8 VPB 1.8 vdd 1.8] -ground_pins {vss vssa VGND VNB} \
    -default_area_capacitance 0.01 -temperature $TEMP
write_pg_library -out_dir $OUT/pgv
if {![file exists $OUT/pgv/techonly.cl]} { puts "IR_ANALOG_ERROR: no power-grid library (see $OUT/pgv/*.log)"; exit 1 }

# ---- 3. voltage sources: one at the centre of each of the net's wrapper pins --
# Only the pins of the net's OWN pad get a source. Each of the frame's clamped supply
# pads has three pins on the wrapper's edge: its own net on the outer two and the other
# net of the pair on the middle one, for the pad's clamp. That middle pin is joined to
# its real pad only by a thin line in the frame (some 16 ohm), so an ideal source on it
# would stand in for a path that is not there (it bypassed most of the vssd2 route and
# roughly halved the figure). The pad's own pins lie within about 50 um of each other
# and the clamp pin millimetres away: the pin shapes are grouped by distance and the
# largest group is kept. A net with one pin, or with pins that all lie apart, keeps all.
proc pin_sources {net file} {
    set port [get_db ports $net]
    if {$port eq ""} { error "no port $net" }
    set shapes {}
    foreach ps [get_db $port .physical_pins.layer_shapes] {
        set lay [get_db $ps .layer.name]
        foreach r [get_db $ps .shapes.rect] {
            lassign $r x1 y1 x2 y2
            lappend shapes [list [expr {($x1 + $x2) / 2.0}] [expr {($y1 + $y2) / 2.0}] $lay]
        }
    }
    if {[llength $shapes] == 0} { error "port $net has no pin shape" }
    # groups: a shape joins a group if it is within 100 um (in x and in y) of one of its members
    set groups {}
    foreach sh $shapes {
        lassign $sh x y lay
        set hit -1; set gi 0
        foreach g $groups {
            foreach m $g { lassign $m mx my ml; if {abs($x - $mx) <= 100.0 && abs($y - $my) <= 100.0} { set hit $gi } }
            if {$hit >= 0} break
            incr gi
        }
        if {$hit >= 0} { lset groups $hit [concat [lindex $groups $hit] [list $sh]] } else { lappend groups [list $sh] }
    }
    set best {}; foreach g $groups { if {[llength $g] > [llength $best]} { set best $g } }
    if {[llength $best] == 1} { set keep $shapes } else { set keep $best }
    set fh [open $file w]; set n 0; set out {}
    foreach sh $keep {
        lassign $sh x y lay
        incr n
        puts $fh [format "%s_%d %.3f %.3f %s" [string map {[ _ ] _} $net] $n $x $y $lay]
        lappend out [format "(%.2f, %.2f) %s" $x $y $lay]
    }
    close $fh
    if {[llength $keep] < [llength $shapes]} {
        puts "IR_ANALOG: $net: [expr {[llength $shapes] - [llength $keep]}] pin shape(s) away from the net's own pad get no source (the other pad's clamp pin)"
    }
    return $out
}
foreach _n [concat [list $NET(vdda)] $VREFS [list $NET(vss)]] {
    set PP($_n) $OUT/[string map {[ _ ] _} $_n].pp
    puts "IR_ANALOG: sources on $_n: [join [pin_sources $_n $PP($_n)] {, }]"
}

# ---- 4. rail analysis, with effective resistance ------------------------------
set _lim [expr {$LIMIT_MV / 1000.0}]
# the effective-resistance report covers the instances listed in this file: the ADC macros
set _fh [open $OUT/reff_insts.txt w]; foreach _a $AFE_NAMES { puts $_fh $_a }; close $_fh
set_rail_analysis_config -method era_static -accuracy xd -analysis_view $VIEW \
    -power_grid_libraries [list $OUT/pgv/techonly.cl] -temperature $TEMP -report_voltage_drop true \
    -enable_reff_analysis true -write_instance_reff_report $OUT/reff_insts.txt
set_pg_nets -net $NET(vdda) -voltage $VDDA -threshold [expr {$VDDA - $_lim}]
foreach _v $VREFS { set_pg_nets -net $_v -voltage $VREF -threshold [expr {$VREF - $_lim}] }
set_pg_nets -net $NET(vss)  -voltage 0.0   -threshold $_lim
# (a plain string: a Tcl list would brace the reference's name, analog_noesd_io[15] or
# analog_io[15], which the rail engine rejects)
set_rail_analysis_domain -domain_name analog -power_nets "$NET(vdda) [join $VREFS { }]" -ground_nets $NET(vss)
foreach _n [concat [list $NET(vdda)] $VREFS [list $NET(vss)]] { set_power_pads -net $_n -format xy -file $PP($_n) }
set_power_data -format current $_cur
report_rail -type domain -output_dir $OUT/rail analog

puts "IR_ANALOG_DONE"
set _fh [open $OUT/IR_ANALOG_DONE w]; puts $_fh $DB; close $_fh
exit 0
