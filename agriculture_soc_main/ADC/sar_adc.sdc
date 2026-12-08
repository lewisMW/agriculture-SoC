#-----------------------------------------------------------------------------
# sar_adc.sdc -- timing constraints of the SAR ADC (agriculture_soc_main/ADC/sar_adc.v)
#
# A fragment: source it from the chip constraints AFTER the master clock (the
# clock at sar_adc's clk: PCLK = HCLK) has been created. For the nanosoc chip,
# add one line to ASIC_ours/Cadence/inputs/constraints.sdc, after its
# create_clock commands (ACCELERATOR_DIR comes from env/dependency_env.sh):
#
#     source $::env(ACCELERATOR_DIR)/ADC/sar_adc.sdc
#
# The defaults below match that file and the nanosoc chip. To override one,
# set it before sourcing:
#   SAR_ADC_INST     hierarchical path of the sar_adc instance; "" when sar_adc
#                    is the top (default: found from its macros, below)
#   SAR_ADC_MACROS   the ADC hard macros' cell names (default: the chip flow's
#                    adc_macros, ASIC_ours/openframe/Cadence/scripts/config.tcl, if
#                    that is defined, else every macro on the core: sar_macro,
#                    sar_macro_hv, the improved sar_macro_z and sar_macro_g, and the
#                    mirrored sar_macro_r and sar_macro_hv_r)
#   SAR_ADC_MASTER   name of the clock at sar_adc/clk   (default $EXTCLK, else clk)
#   SAR_ADC_SOURCE   port that clock is defined on      (default CLK, the chip pin)
#   SAR_ADC_PERIOD   its period in ns                   (default $EXTCLK_PERIOD, else 30)
#   SAR_ADC_CLK_DIV  master cycles per sar_clk half period (default 1). The
#                    divider is set at run time (sar_adc's clk_div port, the
#                    peripheral's adc_clkdiv register), so the constraint is for
#                    the fastest setting, 1; every slower one has the same edge
#                    relation to the master and longer periods
#
# Genus reads this file on the RTL, Innovus on the synthesised netlist, where
# Genus may have flattened levels above or at the sar_adc instance (it names a
# flattened child <parent>_<child>). So by default the instance is found from
# its macros: the prefix of every object below is a macro's name minus its final
# "u_afe", e.g.
#   RTL:      .../sensor_wrapper/u_adc/
#   netlist:  .../sensor_wrapper_u_adc_    (both levels flattened), or
#             .../sensor_wrapper_u_adc/    (u_adc kept, ungroup_ok false)
# sar_adc has NUM_ADC_INSTANCES converters (ADC/extra_adc_instances.md): instance
# 0 is u_afe and u_logic, instance i > 0 g_adc[i].u_afe and g_adc[i].u_logic (the
# generate block's name is part of the instance name, so their prefix is
# .../u_adc/g_adc[i].). The macro is the ADC on the analog team's core
# (ASIC_ours/macros/sar_macro/README.md): sampling switches, DACs, comparator and
# the comparator's SR latch with its output driver, so the decision leaves the
# macro on one pin, latch_out, and there is no latch of standard cells beside it
# (the old macro sar_afe had one, u_latch). Everything below that concerns the
# macro is done for every instance; sar_clk and its divider (sar_clk_reg) are
# shared. The file stops with an error if an object is missing, rather than
# leaving the ADC unconstrained.
#
# Several sar_adc instances (8 Dec: the chip has a second sensing peripheral, with
# a sar_adc of two converters, beside the first with four). The macros found are
# grouped by the sar_adc they belong to (a macro's name less u_afe or
# g_adc[i].u_afe) and each sar_adc is constrained as above with its own divider:
#   - the sar_adc with the most converters comes first (then by name), and keeps
#     the names a single sar_adc has: clock sar_clk, comparator clocks sar_clkc,
#     sar_clkc_1, ... So with one sar_adc nothing here differs from before;
#   - sar_adc number p > 0 has the divider clock sar_clk_p<p> on its own
#     sar_clk_reg/Q; the comparator clocks are numbered through all macros
#     (sar_clkc_<g>: the second sar_adc's converters 0 and 1 are sar_clkc_4 and
#     sar_clkc_5 beside a first of four), each generated from its own divider.
# For the chip constraints: sar_adc_n_inst is the number of macros and
# sar_adc_ip(g) macro g's prefix, as before, through all sar_adc instances;
# sar_adc_div_clocks lists the divider clocks' names.
#
# Nothing here constrains the analog pins vp/vn: they have no timing arcs.
#-----------------------------------------------------------------------------

if {![info exists SAR_ADC_MASTER]} {
    if {[info exists EXTCLK]} { set SAR_ADC_MASTER $EXTCLK } else { set SAR_ADC_MASTER clk }
}
if {![info exists SAR_ADC_SOURCE]} { set SAR_ADC_SOURCE CLK }
if {![info exists SAR_ADC_PERIOD]} {
    if {[info exists EXTCLK_PERIOD]} { set SAR_ADC_PERIOD $EXTCLK_PERIOD } else { set SAR_ADC_PERIOD 30.0 }
}
if {![info exists SAR_ADC_CLK_DIV]} { set SAR_ADC_CLK_DIV 1 }

if {![info exists SAR_ADC_MACROS]} {
    if {[info exists adc_macros]} { set SAR_ADC_MACROS [lsort -unique $adc_macros] } else { set SAR_ADC_MACROS {sar_macro sar_macro_hv sar_macro_z sar_macro_g sar_macro_r sar_macro_hv_r} }
}
# a name as a get_cells/get_pins pattern: the generate block's [i] taken literally.
# (Pass one pattern per get_* call: Genus re-reads the elements of a list given to
# get_pins, which undoes the escaping, and g_adc\[1\] becomes a call of "1".)
proc sar_adc_pat {name} { return [string map {[ \\[ ] \\]} $name] }

# ---- the instances -------------------------------------------------------------
# every macro cell, under SAR_ADC_INST if that is set
set sar_adc_m {}
foreach sar_adc_c $SAR_ADC_MACROS {
    if {[info exists SAR_ADC_INST]} {
        set sar_adc_pp [expr {$SAR_ADC_INST eq "" ? "" : "[sar_adc_pat $SAR_ADC_INST]/"}]
        set sar_adc_f [get_cells -quiet ${sar_adc_pp}* -filter "ref_name == $sar_adc_c"]
    } else {
        set sar_adc_f [get_cells -quiet -hierarchical -filter "ref_name == $sar_adc_c"]
    }
    foreach_in_collection sar_adc_x $sar_adc_f { lappend sar_adc_m [get_object_name $sar_adc_x] }
}
if {[llength $sar_adc_m] == 0} {
    error "sar_adc.sdc: no instance of $SAR_ADC_MACROS found; set SAR_ADC_INST or SAR_ADC_MACROS"
}
# each one's sar_adc (the name less u_afe or g_adc[i].u_afe: it ends in / or _, or
# is empty when sar_adc is the top) and its converter number there
array unset sar_adc_ip
array unset sar_adc_g
array unset sar_adc_cnt
set sar_adc_ps {}
foreach sar_adc_x $sar_adc_m {
    if {[regexp {^(.*)g_adc\[([0-9]+)\]\.u_afe$} $sar_adc_x -> sar_adc_xs sar_adc_i]} {
        if {$sar_adc_i == 0} { error "sar_adc.sdc: $sar_adc_x: g_adc\[0\]" }
    } elseif {[regexp {^(.*)u_afe$} $sar_adc_x -> sar_adc_xs]} {
        set sar_adc_i 0
    } else {
        error "sar_adc.sdc: the ADC macro $sar_adc_x is not <sar_adc>/u_afe or <sar_adc>/g_adc\[i\].u_afe"
    }
    if {[info exists sar_adc_g($sar_adc_xs,$sar_adc_i)]} { error "sar_adc.sdc: two instances $sar_adc_i under '$sar_adc_xs'" }
    # (the macro's own prefix: its name less u_afe)
    set sar_adc_g($sar_adc_xs,$sar_adc_i) [string range $sar_adc_x 0 end-5]
    if {[lsearch -exact $sar_adc_ps $sar_adc_xs] < 0} { lappend sar_adc_ps $sar_adc_xs; set sar_adc_cnt($sar_adc_xs) 0 }
    incr sar_adc_cnt($sar_adc_xs)
}
# the sar_adc instances in order: most converters first, then by name
set sar_adc_o {}
foreach sar_adc_xs $sar_adc_ps { lappend sar_adc_o [list $sar_adc_cnt($sar_adc_xs) $sar_adc_xs] }
set sar_adc_ps {}
foreach sar_adc_x [lsort -integer -decreasing -index 0 [lsort -dictionary -index 1 $sar_adc_o]] { lappend sar_adc_ps [lindex $sar_adc_x 1] }
# numbered through: sar_adc_ip(g) macro g's prefix, sar_adc_per(g) its sar_adc's
# number, sar_adc_sp(p) sar_adc p's prefix; sar_adc_p stays the first's
set sar_adc_n_inst 0
set sar_adc_n_per [llength $sar_adc_ps]
array unset sar_adc_per
array unset sar_adc_sp
for {set sar_adc_k 0} {$sar_adc_k < $sar_adc_n_per} {incr sar_adc_k} {
    set sar_adc_xs [lindex $sar_adc_ps $sar_adc_k]
    set sar_adc_sp($sar_adc_k) $sar_adc_xs
    if {![info exists sar_adc_g($sar_adc_xs,0)]} { error "sar_adc.sdc: no instance 0 (<sar_adc>/u_afe) under '$sar_adc_xs' among $sar_adc_m" }
    for {set sar_adc_i 0} {[info exists sar_adc_g($sar_adc_xs,$sar_adc_i)]} {incr sar_adc_i} {
        set sar_adc_ip($sar_adc_n_inst) $sar_adc_g($sar_adc_xs,$sar_adc_i)
        set sar_adc_per($sar_adc_n_inst) $sar_adc_k
        incr sar_adc_n_inst
    }
}
if {$sar_adc_n_inst != [llength $sar_adc_m]} { error "sar_adc.sdc: an instance is missing: [llength $sar_adc_m] macros found ($sar_adc_m), $sar_adc_n_inst numbered without a gap from each sar_adc's instance 0" }
set sar_adc_p $sar_adc_sp(0)

# ---- objects ---------------------------------------------------------------
# each sar_adc's divider
for {set sar_adc_k 0} {$sar_adc_k < $sar_adc_n_per} {incr sar_adc_k} {
    set sar_adc_qp($sar_adc_k) [get_pins -quiet [sar_adc_pat $sar_adc_sp($sar_adc_k)]sar_clk_reg/Q]
    if {[sizeof_collection $sar_adc_qp($sar_adc_k)] == 0} {
        set sar_adc_qp($sar_adc_k) [get_pins -quiet [sar_adc_pat $sar_adc_sp($sar_adc_k)]sar_clk_reg/q]    ;# Genus, before mapping
    }
    if {[sizeof_collection $sar_adc_qp($sar_adc_k)] != 1} {
        error "sar_adc.sdc: $sar_adc_sp($sar_adc_k)sar_clk_reg/Q found [sizeof_collection $sar_adc_qp($sar_adc_k)] times (sar_adc prefix '$sar_adc_sp($sar_adc_k)')"
    }
}
set sar_adc_q $sar_adc_qp(0)
# per instance: the macro, and its comparator clock pin and decision pin
for {set sar_adc_i 0} {$sar_adc_i < $sar_adc_n_inst} {incr sar_adc_i} {
    set sar_adc_ipp [sar_adc_pat $sar_adc_ip($sar_adc_i)]
    set sar_adc_afe($sar_adc_i) [get_cells -quiet ${sar_adc_ipp}u_afe]
    foreach {sar_adc_what sar_adc_obj} [list u_afe $sar_adc_afe($sar_adc_i) \
            u_afe/clk [get_pins -quiet ${sar_adc_ipp}u_afe/clk] u_afe/latch_out [get_pins -quiet ${sar_adc_ipp}u_afe/latch_out]] {
        if {[sizeof_collection $sar_adc_obj] != 1} {
            error "sar_adc.sdc: instance $sar_adc_i: $sar_adc_ip($sar_adc_i)$sar_adc_what found [sizeof_collection $sar_adc_obj] times"
        }
    }
}

# ---- clocks ----------------------------------------------------------------
# sar_clk: sar_clk_reg toggles every N master cycles on the master's FALLING
# edge, so it rises on master edge 2 (edge 1 = the first rising edge) and falls
# 2*N edges later; N = SAR_ADC_CLK_DIV here, the fastest the divider can be set.
# Being a divided master it is a related clock, and every sar_clk edge sits half
# a master period from the master-domain logic. sarlogic's sample output goes
# back into the divider (a longer sampling phase): a sar_clk -> master path,
# covered by the set_max_delay at the end of this file. One divider for every
# instance of a sar_adc; each sar_adc has its own (sar_clk the first's, sar_clk_p<p>
# sar_adc p's).
set sar_adc_n [expr {2 * $SAR_ADC_CLK_DIV}]
set sar_adc_div_clocks {}
for {set sar_adc_k 0} {$sar_adc_k < $sar_adc_n_per} {incr sar_adc_k} {
    set sar_adc_ck [expr {$sar_adc_k == 0 ? "sar_clk" : "sar_clk_p$sar_adc_k"}]
    create_generated_clock -name $sar_adc_ck -source [get_ports $SAR_ADC_SOURCE] \
        -edges [list 2 [expr {2 + $sar_adc_n}] [expr {2 + 2 * $sar_adc_n}]] $sar_adc_qp($sar_adc_k)
    lappend sar_adc_div_clocks $sar_adc_ck
}

for {set sar_adc_i 0} {$sar_adc_i < $sar_adc_n_inst} {incr sar_adc_i} {
    set sar_adc_ipp [sar_adc_pat $sar_adc_ip($sar_adc_i)]
    set sar_adc_ck [expr {$sar_adc_i == 0 ? "sar_clkc" : "sar_clkc_$sar_adc_i"}]

    # sar_clkc (instance i: sar_clkc_<i>): the comparator clock, clkc = ~sar_clk &
    # en_co_clk (that instance's sarlogic), an inverted, gated sar_clk. Defined on
    # the macro's clk pin because the gate that drives it has a synthesis-generated
    # name. The enable changes just after sar_clk rises, while ~sar_clk is low, so
    # clkc cannot glitch, provided sar_clk reaches the gate no later than the
    # enable's flop (the gate's clock-gating hold check; cts_setup.tcl advances the
    # macro's clk pin in the clock tree for it).
    # -combinational: the clock is sar_clk through the gate's clock input only. Without
    # it the tools also take the path through the enable flop (sar_clk -> CLK -> Q ->
    # the gate) as part of the clock: Innovus' clock-tree synthesis then treats
    # en_co_clk_reg as a clock generator, puts a clock buffer on the enable and calls
    # the enable net a clock net, which the hold repair may not touch ("Could not be
    # fixed because it is clock net"), and the 8 Dec build failed the gates'
    # clock-gating hold by up to 0.725 ns with no repair attempted.
    create_generated_clock -name $sar_adc_ck -source $sar_adc_qp($sar_adc_per($sar_adc_i)) -divide_by 1 -invert -combinational \
        [get_pins ${sar_adc_ipp}u_afe/clk]

    # ---- comparator -> sarlogic ------------------------------------------------
    # The macro's library times the decision as a register: latch_out changes only
    # after a RISING edge of clk (the comparator decides there and the latch inside
    # takes the decision), a rising_edge arc of 3.1 / 2.9 ns typical, 5.1 / 4.7 ns
    # slow, 2.0 / 1.8 ns fast, and holds while clk is low (the comparator's reset).
    # clk is clkc, so the decision is launched by the rising edge of this clock (the
    # falling edge of sar_clk) and goes straight into sarlogic's comp input
    # (dig_result, cal_count), which captures it on the next rising edge of sar_clk:
    # an ordinary half-period path from this clock to sar_clk, nothing to set here.
    # The library has no check on the macro's inputs (constraints.sdc bounds them).

    # The macro is a hard block.
    set_dont_touch $sar_adc_afe($sar_adc_i)
}

# ---- clock-domain crossings --------------------------------------------------
# Master -> sar_clk: en, cal and rstn into sarlogic. Timed as they are: half a
# master period, the setup the falling-edge divider leaves them.
#
# sar_clk -> master: sar_clk's edges are the master clock's falling edges (the
# divider runs on them), so a flop on the master's rising edge has half a master
# period after a sar_clk edge, a falling-edge flop one period. The paths:
#   - valid into adc_apb_wrapper_rev2: two synchroniser flops (adc_valid_s1,
#     adc_valid_s2; the state machine takes the second) and a third (adc_valid_s3)
#     that gives the edge on which result is captured. The first, on the rising
#     edge, must see valid within half a period for the state machine's
#     stale-result guard to hold; result is captured at least 2 master periods
#     after the sar_clk edge that changed both, and then holds for at least 10
#     sar_clk periods;
#   - the trim read-back: sarlogic's trim value and mask through the override
#     multiplexer (mac_trima/mac_trimb) into the combinational read data, captured
#     by the APB bridge's read-data register on the rising edge;
#   - sample into the divider's flops (falling edge).
# Each is bounded by its real window: half a period to rising-edge captures, one
# period to falling-edge ones (until 8 Dec one period for all, twice the window of
# the first two; build 6 had them at 3.9 and 9.5 ns). The bounds replace the
# clock relationship's own check, stay valid if sar_clk is ever made asynchronous
# to the master, and keep P&R from stretching the paths.
# (from every sar_adc's divider clock)
set_max_delay $SAR_ADC_PERIOD -from [get_clocks $sar_adc_div_clocks] -fall_to [get_clocks $SAR_ADC_MASTER]
set_max_delay [expr {$SAR_ADC_PERIOD / 2.0}] -from [get_clocks $sar_adc_div_clocks] -rise_to [get_clocks $SAR_ADC_MASTER]
