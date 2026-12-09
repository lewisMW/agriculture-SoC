# =====================================================================
# adcedge_start.tcl -- the START of a sampling at the ADC macros' pins: how late
# does `sample` rise after the control words reset?
#
# sarlogic launches both on ONE rising edge of sar_clk (its start_conv):
#   sample   a decode of the state flops: it rises when state_reg[1] has risen AND
#            state_reg[0] has fallen (a start from the waiting state) or
#            state_reg[2] has fallen (a start back to back): the later of the two;
#   words    ctlp = result | mask, ctln = the inverse: ctlp[7] rises and ctln[7]
#            falls with mask_reg[7]; ctlp[6:0] fall and ctln[6:0] rise with
#            dig_result_reg[6:0] (where the last result had the bit set).
# While a word bit has moved and `sample` is still low the capacitor plates float;
# how long the macro tolerates that is the macro builder's figure (LIMIT below).
# The pins have no timing arc, so no check of the flow sees the lag: it is
# measured here, on a database with a clock tree (after CTS, after routing or the
# sign-off one), as the database is (its extraction, crosstalk and derates).
#
# For every ADC macro and every functional analysis view that is active in the
# database (the scan views are left out: no conversion runs in them), the latest
# and the earliest arrival of each of those transitions, taken through the flop
# that makes it at the start of a sampling, and the same through any path (a
# bound). With VIEWMODE both (the default) every such view is made a setup AND a
# hold view first, in memory, so that one view gives both; with VIEWMODE db the
# views stay as the database has them.
#   LATENESS            latest `sample` rise - earliest arrival of the first word
#                       bit to move, in one view. The flow's derate is then on
#                       both whole paths from the clock pad, shared clock tree
#                       included: an upper bound.
#   WITHOUT THE SHARED  the same with each data path counted from its own flop's
#   CLOCK PATH          clock pin and the clock at the two flops taken of one
#                       kind: what is judged against LIMIT.
#   THE MSB'S GLITCH    when the last result had bit 7 set, dig_result_reg[7] falls
#                       while mask_reg[7] rises: ctlp[7] may dip (and ctln[7] rise)
#                       before it stands: reported with how long before `sample`.
# Set with -execute: DB (the database), OUT (a directory), and optionally LIMIT
# (ns; a macro-and-view line beyond it is a FAIL), VIEWS (only these views),
# VIEWMODE (both | db), NW (paths looked at per pin and flop, default 4), XPINS
# (other pins of the macros to report beside sample; default samplep samplez).
# Lines ADCEDGE ...; ADCEDGE_ROW|... one per macro and view. The last line says
# PASS, FAIL, MEASURED (no limit given) or NONE (no ADC macro).
# Names are printed only from inside the accelerator (our own logic).
# =====================================================================
set t0 [clock seconds]
proc T {} { global t0; return [expr {[clock seconds] - $t0}] }
read_db $DB
# no layer-independent RC estimate on a routed design (Cadence/scripts/route_setup.tcl says why)
set_db extract_rc_layer_independent 0
puts "adcedge_start.tcl: extract_rc_layer_independent [get_db extract_rc_layer_independent]"
puts "ADCEDGE_T read_db [T] s"
catch { set_multi_cpu_usage -local_cpu 4 }
if {![info exists NW]} { set NW 4 }
if {![info exists VIEWMODE]} { set VIEWMODE both }
if {![info exists LIMIT]} { set LIMIT "" }
# pins that move with sample on some macros (the zero on the input side): reported only
if {![info exists XPINS]} { set XPINS {samplep samplez} }
proc tryrun {tag body} { if {[catch {uplevel 1 $body} e]} { puts "ADCEDGE_ERR $tag: [string range $e 0 300]" } }
proc pprop {q name} { if {[catch {get_property $q $name} v]} { return "" }; return $v }
proc pname {n} {
    if {[regexp {u_ss_accelerator[/_](.*)$} $n -> r]} { return $r }
    return "(not in the accelerator: name withheld)"
}
proc f3 {x} { if {$x eq ""} { return "-" }; return [format %.3f $x] }
proc dif {a b} { if {$a eq "" || $b eq ""} { return "" }; return [expr {$a - $b}] }

# ---- what the database analyses with -------------------------------------------
foreach a {timing_analysis_type timing_analysis_cppr delaycal_enable_si extract_rc_engine extract_rc_effort_level extract_rc_coupled} {
    if {![catch {get_db $a} x]} { puts "ADCEDGE: setting $a = $x" }
}

# ---- the views -------------------------------------------------------------------
set act_s {}; set act_h {}
foreach v [get_db analysis_views] {
    set n [get_db $v .name]
    if {![catch {get_db $v .is_setup} x] && ($x eq "true" || $x eq "1")} { lappend act_s $n }
    if {![catch {get_db $v .is_hold} x] && ($x eq "true" || $x eq "1")} { lappend act_h $n }
}
set fv {}; set left {}
foreach n [concat $act_s $act_h] {
    if {[lsearch -exact $fv $n] >= 0 || [lsearch -exact $left $n] >= 0} continue
    if {[string match scan* $n]} { lappend left $n } else { lappend fv $n }
}
puts "ADCEDGE: [llength $fv] functional views active in the database; [llength $left] scan views left out"
if {[info exists VIEWS] && [llength $VIEWS]} {
    set keep {}
    foreach n $VIEWS { if {[lsearch -exact $fv $n] >= 0} { lappend keep $n } else { puts "ADCEDGE_ERR view $n is not an active functional view of this database" } }
    set fv $keep
}
foreach n $fv {
    set dc ""; set cm ""
    catch { set dc [get_db [get_db analysis_views $n] .delay_corner.name] }
    catch { set cm [get_db [get_db analysis_views $n] .constraint_mode.name] }
    puts "ADCEDGE: view $n: delay corner $dc, constraint mode $cm, in the database[expr {[lsearch -exact $act_s $n] >= 0 ? " setup" : ""}][expr {[lsearch -exact $act_h $n] >= 0 ? " hold" : ""}]"
}
if {[llength $fv] == 0} { puts "ADCEDGE_ERR no functional view"; puts ADCEDGE_DONE; exit }
if {$VIEWMODE eq "both"} {
    set_analysis_view -setup $fv -hold $fv
    set late_v $fv; set early_v $fv
    puts "ADCEDGE: VIEWMODE both: each of these views is now a setup and a hold view (latest and earliest arrivals from one view)"
} else {
    set late_v {}; set early_v {}
    foreach n $fv { if {[lsearch -exact $act_s $n] >= 0} { lappend late_v $n }; if {[lsearch -exact $act_h $n] >= 0} { lappend early_v $n } }
    puts "ADCEDGE: VIEWMODE db: latest arrivals in {$late_v}, earliest in {$early_v}"
}
# the derates the database carries, on the delay corners of the views now active
tryrun derate {
    report_timing_derate > $OUT/adcedge_derate.rep
    set fh [open $OUT/adcedge_derate.rep]; set dtxt [read $fh]; close $fh
    set dc ""; array unset der
    foreach l [split $dtxt \n] {
        if {[regexp {DC Corner:\s*(\S+)} $l -> dc]} continue
        if {$dc ne "" && [regexp {^\s*(Cell Delay|Net Delay Static)\s+(.*)$} $l -> what vals]} { lappend der([lsort -unique $vals]) "$dc $what" }
    }
    foreach k [array names der] { puts "ADCEDGE: derates in the database (early late, clock and data): {$k} on [llength $der($k)] corner-and-delay kinds, e.g. [lindex $der($k) 0]" }
}
puts "ADCEDGE_T views [T] s"

# ---- the macros, their pins and their converter's flops ----------------------------
# thr: the output pins of sarlogic's flop <reg> of the converter whose macro's name less
# u_afe is P, each with the transition that goes with <dir> at Q: {collection rise|fall} ...
# (the flop's level may be flattened into the name, u_logic_<reg>, or kept, u_logic/<reg>)
proc thr {P reg dir} {
    set out {}
    foreach sep {_ /} {
        foreach {pn inv} {Q 0 Q_N 1} {
            set c [get_pins -quiet [string map {[ \\[ ] \\]} "${P}u_logic${sep}${reg}/$pn"]]
            if {[sizeof_collection $c] == 1} { lappend out [list $c [expr {$inv ? ($dir eq "rise" ? "fall" : "rise") : $dir}]] }
        }
        if {[llength $out]} break
    }
    return $out
}
# M: {full name, short name, cell, events}; an event: {key label transition pin-name
# through role}; role a = any path, s = sample's rise through one state flop, w = a word
# pin through the flop that moves it at the start, g = the MSB's glitch, x = reported only
set M {}
foreach m [get_db insts -if {.base_cell.name == sar_macro*}] {
    set mn [get_db $m .name]; set short [pname $mn]
    set d [dict create]
    foreach p [get_db $m .pins] { dict set d [get_db $p .base_name] [get_db $p .name] }
    if {![dict exists $d sample]} { puts "ADCEDGE_ERR macro $short: no pin sample"; continue }
    set P [string range $mn 0 end-5]
    set ev {}; set miss {}; set nofl {}
    set sp [dict get $d sample]
    lappend ev [list any:sample sample rise $sp {} a] [list any:sample sample fall $sp {} a]
    foreach {k reg dir} {s1 state_reg[1] rise s0 state_reg[0] fall s2 state_reg[2] fall} {
        set t [thr $P $reg $dir]
        if {[llength $t]} { lappend ev [list $k sample rise $sp $t s] } else { lappend nofl $reg }
    }
    foreach b $XPINS {
        if {[dict exists $d $b]} { lappend ev [list any:$b $b rise [dict get $d $b] {} x] [list any:$b $b fall [dict get $d $b] {} x] }
    }
    for {set i 7} {$i >= 0} {incr i -1} {
        foreach {bus tr} [list ctlp [expr {$i == 7 ? "rise" : "fall"}] ctln [expr {$i == 7 ? "fall" : "rise"}]] {
            set b "$bus\[$i\]"
            if {![dict exists $d $b]} { lappend miss $b; continue }
            lappend ev [list any:$b $b $tr [dict get $d $b] {} a]
            if {$i == 7} { set t [thr $P {mask_reg[7]} rise]; set reg {mask_reg[7]} } else { set t [thr $P "dig_result_reg\[$i\]" fall]; set reg "dig_result_reg\[$i\]" }
            if {[llength $t]} { lappend ev [list w:$b $b $tr [dict get $d $b] $t w] } else { lappend nofl $reg }
        }
    }
    set t [thr $P {dig_result_reg[7]} fall]
    if {[llength $t] && [dict exists $d {ctlp[7]}] && [dict exists $d {ctln[7]}]} {
        lappend ev [list g:ctlp\[7\] {ctlp[7]} fall [dict get $d {ctlp[7]}] $t g] [list g:ctln\[7\] {ctln[7]} rise [dict get $d {ctln[7]}] $t g]
    }
    if {[llength $miss]} { puts "ADCEDGE_ERR macro $short: missing pins {$miss}"; continue }
    if {[llength $nofl]} { puts "ADCEDGE_ERR macro $short: sarlogic's flops not found by name: [lsort -unique $nofl] (their pins are measured through any path only)" }
    lappend M [list $mn $short [get_db $m .base_cell.name] $ev]
}
puts "ADCEDGE: [llength $M] ADC macro(s)"
if {[llength $M] == 0} { puts "ADCEDGE: NONE: no ADC macro in this database; nothing to measure"; puts ADCEDGE_DONE; exit }

# ---- one arrival -------------------------------------------------------------------
# what is kept of a path: its arrival, where it starts (ours), its launching clock and
# edge, the arrival at its first point (the launching flop's clock pin), the slew at
# its end, and its points with their cells
proc pinfo {q} {
    set d [dict create arr [get_property $q arrival]]
    set sp ""; catch { set sp [pname [get_object_name [get_property $q launching_point]]] }
    set ck ""; catch { set ck [get_object_name [get_property $q launching_clock]] }
    dict set d sp $sp; dict set d clk $ck
    dict set d etype [pprop $q launching_clock_open_edge_type]
    set txt {}; set cka ""; set slew ""
    catch {
        set i 0
        foreach_in_collection tp [get_property $q timing_points] {
            set pin [get_property $tp pin]
            set a [pprop $tp arrival]
            if {$i == 0} { set cka $a }
            set cell ""
            catch { set cell [get_property [get_cells -of_objects $pin] ref_name] }
            if {$cell eq ""} { catch { set cell [get_property [get_cells -of_objects $pin] ref_lib_cell_name] } }
            regsub {^sky130_fd_sc_hd__} $cell {} cell
            lappend txt "[pname [get_object_name $pin]] ($cell) [f3 $a]"
            set slew [pprop $tp slew]
            incr i
        }
    }
    dict set d cka $cka; dict set d slew $slew; dict set d text [join $txt " > "]
    return $d
}
# TOSTYLE: -to_rise/-to_fall if the tool takes them, else -rise/-fall with -to
set TOSTYLE to
array set optfirst {}
set nreorder 0
proc rt {how tr pin extra view n} {
    global TOSTYLE
    if {$TOSTYLE eq "to"} { return [report_timing $how {*}$extra -to_$tr $pin -view $view -max_paths $n -nworst $n -collection] }
    return [report_timing $how -$tr {*}$extra -to $pin -view $view -max_paths $n -nworst $n -collection]
}
# the extreme arrival at a pin for one transition (through the given flop outputs, if
# any): the latest of the late paths, the earliest of the early ones; the constrained
# path if the pin has one in this view (the control pins' max-delay bound), else the
# unconstrained one
proc arr {pin tr view how thrus} {
    global optfirst NW nreorder
    set key "$view,$how"
    set opts {{} -unconstrained}
    if {[info exists optfirst($key)] && $optfirst($key) eq "-unconstrained"} { set opts {-unconstrained {}} }
    if {[llength $thrus] == 0} { set thrus {{}} }
    set best ""; set info ""; set n 0; set used ""
    foreach opt $opts {
        foreach th $thrus {
            set extra {}
            if {[llength $th]} { set extra [list -through_[lindex $th 1] [lindex $th 0]] }
            if {$opt ne ""} { lappend extra $opt }
            set first ""
            foreach_in_collection q [rt $how $tr $pin $extra $view $NW] {
                set a [get_property $q arrival]
                if {$a eq ""} continue
                if {$first eq ""} { set first $a }
                incr n
                if {$best eq "" || ($how eq "-late" && $a > $best) || ($how eq "-early" && $a < $best)} { set best $a; set info [pinfo $q] }
            }
            if {$first ne "" && (($how eq "-late" && $first < $best) || ($how eq "-early" && $first > $best)) && [llength $thrus] == 1} { incr nreorder }
        }
        if {$n} { set optfirst($key) $opt; set used [expr {$opt eq "" ? "constrained" : "unconstrained"}]; break }
    }
    return [list $best $info $n $used]
}
# does the tool take -to_rise? and does it mean what -rise -to means?
tryrun probe {
    set pn [lindex [lindex [lindex [lindex $M 0] 3] 0] 3]; set v [lindex $late_v 0]
    if {[catch { set c [report_timing -late -to_rise $pn -view $v -max_paths 1 -collection] } er]} {
        set TOSTYLE rf
        puts "ADCEDGE: -to_rise is not taken ([string range $er 0 80]); using -rise -to"
    } else {
        set a1 ""; set a2 ""; set a3 ""
        foreach_in_collection q $c { set a1 [get_property $q arrival] }
        catch { foreach_in_collection q [report_timing -late -rise -to $pn -view $v -max_paths 1 -collection] { set a2 [get_property $q arrival] } }
        catch { foreach_in_collection q [report_timing -late -to_fall $pn -view $v -max_paths 1 -collection] { set a3 [get_property $q arrival] } }
        puts "ADCEDGE: probe at [pname $pn] in $v: -to_rise [f3 $a1], -rise -to [f3 $a2], -to_fall [f3 $a3] ns"
    }
}
puts "ADCEDGE_T probe [T] s"

# ---- all the latest arrivals first, then all the earliest (a change between the two
# makes the tool time the design again) ----------------------------------------------
array unset A; array unset I; array unset U
foreach how {-late -early} {
    foreach v [expr {$how eq "-late" ? $late_v : $early_v}] {
        foreach e $M {
            lassign $e mn short cell ev
            foreach x $ev {
                lassign $x key label tr pinname thrus role
                tryrun "arr $short $key $tr $v $how" {
                    lassign [arr $pinname $tr $v $how $thrus] a info n used
                    if {$a eq ""} {
                        if {$role ne "g" && $role ne "s"} { puts "ADCEDGE_ERR no arrival: $short $key $tr in $v ($how)" }
                    } else {
                        set A($short,$v,$how,$key,$tr) $a; set I($short,$v,$how,$key,$tr) $info; set U($how,$used) 1
                    }
                }
            }
        }
        puts "ADCEDGE_T $how $v [T] s"
    }
}
puts "ADCEDGE: path kinds: [lsort [array names U]]; pins whose first path was not the extreme one: $nreorder (of up to $NW looked at per pin)"

# ---- per macro and view ----------------------------------------------------------------
proc getA {short v how key tr} { global A; if {[info exists A($short,$v,$how,$key,$tr)]} { return $A($short,$v,$how,$key,$tr) }; return "" }
set rows {}; set nbad 0; set nline 0; set nmiss 0
set worst ""; set worstkey ""
foreach v $fv {
    foreach e $M {
        lassign $e mn short cell ev
        array unset wa; array unset wc; array unset wk
        set note {}
        foreach how {-late -early} {
            set k [expr {$how eq "-late" ? "l" : "e"}]
            # sample's rise: the later of its two flops' changes, for a start from the waiting
            # state (s1 with s0) and for a start back to back (s1 with s2); the latest is the
            # later of the two starts, the earliest the earlier
            foreach s {s1 s0 s2} { set sa($s) [getA $short $v $how $s rise] }
            set sr($k) ""; set srk($k) ""
            set cand {}
            foreach o {s0 s2} {
                if {$sa(s1) ne "" && $sa($o) ne ""} { if {$sa(s1) >= $sa($o)} { lappend cand [list $sa(s1) s1] } else { lappend cand [list $sa($o) $o] } }
            }
            if {[llength $cand] == 2} {
                set cand [lsort -real -index 0 $cand]
                lassign [lindex $cand [expr {$k eq "l" ? 1 : 0}]] sr($k) srk($k)
            } else {
                set sr($k) [getA $short $v $how any:sample rise]; set srk($k) any:sample
                if {$sr($k) ne ""} { lappend note "sample's rise through any path ($how)" }
            }
            set sany($k) [getA $short $v $how any:sample rise]
            set sf($k) [getA $short $v $how any:sample fall]
            set cksr($k) ""; if {$sr($k) ne ""} { set cksr($k) [dict get $I($short,$v,$how,$srk($k),rise) cka] }
            # the words: each pin through the flop that moves it at the start (else through any path)
            set wmin($k) ""; set wmax($k) ""; set pmin($k) ""; set pmax($k) ""; set cks {}; set launch {}; set wany($k) ""
            if {$sr($k) ne ""} { set inf $I($short,$v,$how,$srk($k),rise); lappend launch "[dict get $inf clk] [dict get $inf etype]" }
            foreach x $ev {
                lassign $x key label tr pinname thrus role
                if {$role ne "a" || $label eq "sample"} continue
                set aa [getA $short $v $how any:$label $tr]
                if {$aa ne "" && ($wany($k) eq "" || $aa < $wany($k))} { set wany($k) $aa }
                set kk w:$label; set a [getA $short $v $how $kk $tr]
                if {$a eq ""} { set kk any:$label; set a $aa; if {$a ne ""} { lappend note "$label through any path ($how)" } }
                if {$a eq ""} continue
                set inf $I($short,$v,$how,$kk,$tr)
                lappend launch "[dict get $inf clk] [dict get $inf etype]"
                lappend cks [dict get $inf cka]
                set wa($k,$label) $a; set wc($k,$label) [dict get $inf cka]; set wk($k,$label) [list $kk $tr]
                if {$wmin($k) eq "" || $a < $wmin($k)} { set wmin($k) $a; set pmin($k) $label }
                if {$wmax($k) eq "" || $a > $wmax($k)} { set wmax($k) $a; set pmax($k) $label }
            }
            set lu($k) [lsort -unique $launch]
            set ckw($k) [lsort -real [lsearch -all -inline -not -exact $cks ""]]
        }
        # lateness of sample's rise: against the first and the last word bit, latest against
        # latest, earliest against earliest, and the hazard: latest sample against earliest words
        set ll1 [dif $sr(l) $wmin(l)]; set ll2 [dif $sr(l) $wmax(l)]
        set ee1 [dif $sr(e) $wmin(e)]; set ee2 [dif $sr(e) $wmax(e)]
        set x1 [dif $sr(l) $wmin(e)]; set x2 [dif $sr(l) $wmax(e)]; set opp [dif $sr(e) $wmax(l)]
        set x1any [dif $sany(l) $wany(e)]
        # the same without the clock path the two share (the flow's derate makes the one clock edge
        # arrive at the flops later for a latest arrival than for an earliest one): sample's latest
        # data delay and the words' earliest, each from its own flop's clock pin, with the clock at
        # the flops taken of one kind (earliest for both, or latest for both: the larger result)
        set xc ""
        if {$x1 ne "" && $cksr(l) ne "" && $cksr(e) ne ""} {
            set xc [expr {$sr(l) - $cksr(l) + $cksr(e) - $wmin(e)}]
            set mm ""
            foreach n [array names wa e,*] {
                set label [string range $n 2 end]
                if {![info exists wa(l,$label)] || $wc(e,$label) eq "" || $wc(l,$label) eq ""} continue
                set t [expr {$wa(e,$label) - $wc(e,$label) + $wc(l,$label)}]
                if {$mm eq "" || $t < $mm} { set mm $t }
            }
            if {$mm ne "" && $sr(l) - $mm > $xc} { set xc [expr {$sr(l) - $mm}] }
        }
        # the MSB's glitch: ctlp[7] may fall (ctln[7] rise) with dig_result_reg[7] before
        # mask_reg[7] has raised it again
        set ge [getA $short $v -early {g:ctlp[7]} fall]; set gn [getA $short $v -early {g:ctln[7]} rise]
        set gwin ""; if {$ge ne "" && [info exists wa(l,ctlp\[7\])]} { set gwin [expr {$wa(l,ctlp\[7\]) - $ge}] }
        set gfirst $ge; if {$gn ne "" && ($gfirst eq "" || $gn < $gfirst)} { set gfirst $gn }
        set xg [dif $sr(l) $gfirst]
        set judged $xc; set jk "without the shared clock path"
        if {$judged eq ""} { foreach {c t} [list $x1 "latest sample against earliest words" $ll1 "latest against latest: no earliest arrivals in this view" $ee1 "earliest against earliest: no latest arrivals in this view"] { if {$c ne ""} { set judged $c; set jk $t; break } } }
        if {$judged eq ""} { incr nmiss; puts "ADCEDGE: $short ($cell) in $v: NO ARRIVAL of sample or of the words"; continue }
        incr nline
        set slew ""; catch { set slew [dict get $I($short,$v,-late,$srk(l),rise) slew] }
        set bad [expr {$LIMIT ne "" && $judged > $LIMIT}]
        if {$bad} { incr nbad }
        if {$worst eq "" || $judged > $worst} { set worst $judged; set worstkey [list $short $v $cell] }
        if {[llength [lsort -unique [concat $lu(l) $lu(e)]]] > 1} { puts "ADCEDGE_ERR $short in $v: the paths do not all start at one edge of one clock: late {$lu(l)} early {$lu(e)}" }
        # where the two paths of the lateness start (our flops)
        set spl ""; set spe ""; set wkk ""; set wtr ""
        catch { set spl [regsub {^.*/([^/]+)/[^/]+$} [dict get $I($short,$v,-late,$srk(l),rise) sp] {\1}] }
        catch { lassign $wk(e,$pmin(e)) wkk wtr; set spe [regsub {^.*/([^/]+)/[^/]+$} [dict get $I($short,$v,-early,$wkk,$wtr) sp] {\1}] }
        lappend rows [list $short $v $judged $bad $x1 $srk(l) $pmin(e) $wkk $wtr]
        puts [format "ADCEDGE: %s (%s) in %s: sample rises %s (latest) / %s (earliest), falls %s / %s ns; the words' start transitions arrive %s (%s) to %s (%s) latest, %s (%s) to %s (%s) earliest; LATENESS of sample's rise: latest sample - earliest first word bit %s ns (- earliest last bit %s), WITHOUT THE SHARED CLOCK PATH %s ns; through any path %s; latest-latest %s (first bit) %s (last bit); earliest-earliest %s / %s; earliest sample - latest last bit %s; the MSB's glitch: ctlp\[7\] may dip from %s (earliest) for up to %s ns, %s ns before sample's latest rise; slew of sample's rise %s ns; launch {%s}, clock at the launching flops: sample's %s (latest) %s (earliest), the words' %s to %s (latest) %s to %s (earliest)%s%s" \
            $short $cell $v [f3 $sr(l)] [f3 $sr(e)] [f3 $sf(l)] [f3 $sf(e)] \
            [f3 $wmin(l)] $pmin(l) [f3 $wmax(l)] $pmax(l) [f3 $wmin(e)] $pmin(e) [f3 $wmax(e)] $pmax(e) \
            [f3 $x1] [f3 $x2] [f3 $xc] [f3 $x1any] [f3 $ll1] [f3 $ll2] [f3 $ee1] [f3 $ee2] [f3 $opp] [f3 $ge] [f3 $gwin] [f3 $xg] [f3 $slew] \
            [join [lsort -unique [concat $lu(l) $lu(e)]] "; "] [f3 $cksr(l)] [f3 $cksr(e)] [f3 [lindex $ckw(l) 0]] [f3 [lindex $ckw(l) end]] [f3 [lindex $ckw(e) 0]] [f3 [lindex $ckw(e) end]] \
            [expr {[llength $note] ? "; NOTE: [join [lsort -unique $note] {, }]" : ""}] \
            [expr {$bad ? "; BEYOND THE LIMIT $LIMIT ($jk)" : ""}]]
        puts "ADCEDGE_ROW|$short|$cell|$v|[f3 $sr(l)]|[f3 $sr(e)]|[f3 $sf(l)]|[f3 $sf(e)]|[f3 $wmin(l)]|$pmin(l)|[f3 $wmax(l)]|$pmax(l)|[f3 $wmin(e)]|$pmin(e)|[f3 $wmax(e)]|$pmax(e)|[f3 $x1]|[f3 $x2]|[f3 $ll1]|[f3 $ll2]|[f3 $ee1]|[f3 $ee2]|[f3 $opp]|[f3 $slew]|$jk|[f3 $xc]|[f3 $cksr(l)]|[f3 $cksr(e)]|$spl|$spe|[f3 $x1any]|[f3 $ge]|[f3 $gwin]|[f3 $xg]"
        foreach b $XPINS {
            if {[getA $short $v -late any:$b rise] eq "" && [getA $short $v -early any:$b rise] eq ""} continue
            tryrun "xpin $b" { puts [format "ADCEDGE: %s in %s: %s rises %s (latest) / %s (earliest), %s ns after sample's rise latest-latest; falls %s / %s" $short $v $b [f3 [getA $short $v -late any:$b rise]] [f3 [getA $short $v -early any:$b rise]] [f3 [dif [getA $short $v -late any:$b rise] $sr(l)]] [f3 [getA $short $v -late any:$b fall]] [f3 [getA $short $v -early any:$b fall]]] }
        }
    }
}
# the paths (our own cells) of the worst line and of every line beyond the limit (four at most)
proc show {r} {
    global I
    lassign $r short v judged bad x1 srk pmin wkk wtr
    catch { puts "ADCEDGE_PATH $short in $v: sample's rise, latest: [dict get $I($short,$v,-late,$srk,rise) text]" }
    catch { puts "ADCEDGE_PATH $short in $v: $pmin's $wtr, earliest: [dict get $I($short,$v,-early,$wkk,$wtr) text]" }
}
set shown 0
foreach r $rows { if {[lindex $r 0] eq [lindex $worstkey 0] && [lindex $r 1] eq [lindex $worstkey 1]} { show $r; incr shown } }
foreach r $rows {
    if {![lindex $r 3] || $shown >= 4 || ([lindex $r 0] eq [lindex $worstkey 0] && [lindex $r 1] eq [lindex $worstkey 1])} continue
    show $r; incr shown
}
foreach {col what} {2 "judged (without the shared clock path)" 4 "as the tool gives it (latest sample - earliest words)"} {
    set cnt {}; set w ""
    foreach th {0 0.5 1 2 5} { set n 0; foreach r $rows { set c [lindex $r $col]; if {$c ne "" && $c > $th} { incr n } }; lappend cnt "> $th ns: $n" }
    foreach r $rows { set c [lindex $r $col]; if {$c ne "" && ($w eq "" || $c > $w)} { set w $c; set wk2 "[lindex $r 0] in [lindex $r 1]" } }
    if {$w ne ""} { puts [format "ADCEDGE: lateness %s: of %d macro-and-view lines %s; worst %.3f ns: %s" $what $nline [join $cnt {, }] $w $wk2] }
}
if {$nmiss} {
    puts "ADCEDGE: FAIL: $nmiss macro-and-view lines could not be measured"
} elseif {$LIMIT eq ""} {
    puts "ADCEDGE: MEASURED: no limit given, nothing judged"
} elseif {$nbad} {
    puts "ADCEDGE: FAIL: $nbad of $nline macro-and-view lines have sample's rise more than $LIMIT ns after the first control-word bit"
} else {
    puts "ADCEDGE: PASS: sample's rise is within $LIMIT ns of the first control-word bit in all $nline macro-and-view lines"
}
puts "ADCEDGE_T end [T] s"
puts ADCEDGE_DONE
exit
