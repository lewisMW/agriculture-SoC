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
#   SAR_ADC_MACROS   the analog front-end macros' cell names (default: the chip
#                    flow's adc_macros, ASIC_ours/openframe/Cadence/scripts/
#                    config.tcl, if that is defined, else sar_afe)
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
# 0 is u_afe, u_latch, u_logic, instance i > 0 g_adc[i].u_afe, g_adc[i].u_latch,
# g_adc[i].u_logic (the generate block's name is part of the instance name, so
# their prefix is .../u_adc/g_adc[i].). Everything below that concerns the macro
# and its latch is done for every instance; sar_clk and its divider (sar_clk_reg)
# are shared. The latch keeps its own level because it is dont_touch. The file
# stops with an error if an object is missing, rather than leaving the ADC
# unconstrained.
#
# Nothing here constrains the analog pins vinp/vinn: they have no timing arcs.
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
    if {[info exists adc_macros]} { set SAR_ADC_MACROS [lsort -unique $adc_macros] } else { set SAR_ADC_MACROS sar_afe }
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
# each one's prefix and index: instance 0's prefix ends in / (or is empty), the
# others' in g_adc[i].
set sar_adc_p {}
array unset sar_adc_ip
foreach sar_adc_x $sar_adc_m {
    if {![string match *u_afe $sar_adc_x]} {
        error "sar_adc.sdc: the ADC macro $sar_adc_x is not <sar_adc>/u_afe or <sar_adc>/g_adc\[i\].u_afe"
    }
    set sar_adc_xp [string range $sar_adc_x 0 end-5]
    if {[regexp {g_adc\[([0-9]+)\]\.$} $sar_adc_xp -> sar_adc_i]} {
        if {$sar_adc_i == 0} { error "sar_adc.sdc: $sar_adc_x: g_adc\[0\]" }
    } else {
        set sar_adc_i 0
        if {$sar_adc_p ne "" || [info exists sar_adc_ip(0)]} { error "sar_adc.sdc: two instances 0: $sar_adc_p and $sar_adc_xp" }
        set sar_adc_p $sar_adc_xp
    }
    if {[info exists sar_adc_ip($sar_adc_i)]} { error "sar_adc.sdc: two instances $sar_adc_i" }
    set sar_adc_ip($sar_adc_i) $sar_adc_xp
}
if {![info exists sar_adc_ip(0)]} { error "sar_adc.sdc: no instance 0 (<sar_adc>/u_afe) among $sar_adc_m" }
set sar_adc_n_inst [llength [array names sar_adc_ip]]
for {set sar_adc_i 0} {$sar_adc_i < $sar_adc_n_inst} {incr sar_adc_i} {
    if {![info exists sar_adc_ip($sar_adc_i)]} { error "sar_adc.sdc: instance $sar_adc_i missing (found [lsort -integer [array names sar_adc_ip]])" }
}

# ---- objects ---------------------------------------------------------------
# the shared divider
set sar_adc_q   [get_pins  -quiet [sar_adc_pat $sar_adc_p]sar_clk_reg/Q]
if {[sizeof_collection $sar_adc_q] == 0} {
    set sar_adc_q [get_pins -quiet [sar_adc_pat $sar_adc_p]sar_clk_reg/q]    ;# Genus, before mapping
}
if {[sizeof_collection $sar_adc_q] == 0} {
    error "sar_adc.sdc: ${sar_adc_p}sar_clk_reg/Q not found (sar_adc prefix '${sar_adc_p}')"
}
# per instance: the macro, the latch and its two NANDs
for {set sar_adc_i 0} {$sar_adc_i < $sar_adc_n_inst} {incr sar_adc_i} {
    set sar_adc_ipp [sar_adc_pat $sar_adc_ip($sar_adc_i)]
    set sar_adc_afe($sar_adc_i) [get_cells -quiet ${sar_adc_ipp}u_afe]
    set sar_adc_lat($sar_adc_i) [get_cells -quiet ${sar_adc_ipp}u_latch]
    set sar_adc_nq($sar_adc_i)  [get_cells -quiet ${sar_adc_ipp}u_latch/u_nand_q]
    set sar_adc_nqn($sar_adc_i) [get_cells -quiet ${sar_adc_ipp}u_latch/u_nand_qn]
    foreach {sar_adc_what sar_adc_obj} [list u_afe $sar_adc_afe($sar_adc_i) u_latch $sar_adc_lat($sar_adc_i) \
            u_latch/u_nand_q $sar_adc_nq($sar_adc_i) u_latch/u_nand_qn $sar_adc_nqn($sar_adc_i)] {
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
# instance.
set sar_adc_n [expr {2 * $SAR_ADC_CLK_DIV}]
create_generated_clock -name sar_clk -source [get_ports $SAR_ADC_SOURCE] \
    -edges [list 2 [expr {2 + $sar_adc_n}] [expr {2 + 2 * $sar_adc_n}]] $sar_adc_q

for {set sar_adc_i 0} {$sar_adc_i < $sar_adc_n_inst} {incr sar_adc_i} {
    set sar_adc_ipp [sar_adc_pat $sar_adc_ip($sar_adc_i)]
    set sar_adc_ck [expr {$sar_adc_i == 0 ? "sar_clkc" : "sar_clkc_$sar_adc_i"}]

    # sar_clkc (instance i: sar_clkc_<i>): the comparator clock, clkc = ~sar_clk &
    # en_co_clk (that instance's sarlogic), an inverted, gated sar_clk. Defined on
    # the macro's clk pin because the gate that drives it has a synthesis-generated
    # name. The enable changes just after sar_clk rises, while ~sar_clk is low, so
    # clkc cannot glitch.
    create_generated_clock -name $sar_adc_ck -source $sar_adc_q -divide_by 1 -invert \
        [get_pins ${sar_adc_ipp}u_afe/clk]

    # ---- comparator -> latch -> sarlogic ------------------------------------
    # The .lib's combinational clk -> outp/outn arcs model the comparator: on the
    # rising edge of clkc (the falling edge of sar_clk) one output falls (the
    # decision, 1.0 ns typical), on the falling edge both rise (reset). The
    # decision goes through the NAND latch into sarlogic's flops (dig_result,
    # cal_count), which capture it on the next rising edge of sar_clk: a
    # half-period path launched by the comparator clock. Stopping the clock at
    # outp/outn makes that a data path, so no clock reaches the flops' data pins.
    set_sense -type clock -stop_propagation -clocks [get_clocks $sar_adc_ck] [get_pins ${sar_adc_ipp}u_afe/outp]
    set_sense -type clock -stop_propagation -clocks [get_clocks $sar_adc_ck] [get_pins ${sar_adc_ipp}u_afe/outn]

    # Break the latch's loop at u_nand_qn B -> Y (q -> qn). Both decisions stay
    # timed to q: outn -> u_nand_q A -> Y, and outp -> u_nand_qn A -> Y ->
    # u_nand_q B -> Y.
    set_disable_timing -from B -to Y $sar_adc_nqn($sar_adc_i)

    # The latch must stay exactly two NANDs, and the macro is a hard block.
    set_dont_touch $sar_adc_afe($sar_adc_i)
    set_dont_touch $sar_adc_lat($sar_adc_i)
    set_dont_touch $sar_adc_nq($sar_adc_i)
    set_dont_touch $sar_adc_nqn($sar_adc_i)
}

# ---- clock-domain crossings --------------------------------------------------
# Master -> sar_clk: en, cal and rstn into sarlogic. Timed as they are: half a
# master period, the setup the falling-edge divider leaves them.
#
# sar_clk -> master: valid and result into adc_apb_wrapper_rev2. valid goes
# through a 3-flop synchroniser, and result is captured on the synchronised
# rising edge, at least 2 master periods after the sar_clk edge that changed
# both; result then holds for at least 10 sar_clk periods. The functional
# budget is therefore 2 master periods, and the first synchroniser flop
# tolerates metastability by design. One master period of set_max_delay
# replaces the half-period check of the clock relationship: well inside that
# budget, still a bound that keeps P&R from stretching the paths, and valid if
# sar_clk is ever made asynchronous to the master. sar_adc's valid and result
# are the only sar_clk-launched paths into the master domain.
set_max_delay $SAR_ADC_PERIOD -from [get_clocks sar_clk] -to [get_clocks $SAR_ADC_MASTER]
