# Timing constraints for nanosoc in the OpenFrame wrapper. Same clocks and
# clock-domain exceptions as ../../../Cadence/inputs/constraints.sdc, with the
# pad-cell paths replaced by the wrapper's gpio_in/gpio_out ports.
set EXTCLK "clk";
set SWDCLK "swdclk";
set_units -time ns;
set_units -capacitance pF;
# 50 ns, the period the layout is built to; the chip is signed off for the board's
# 100 ns clock (10 MHz), not for 20 MHz: set-up is timed here at the slow hot corner
# only, and at the slow cold corner (ss -40 C, where many cells are slower at 1.60 V)
# build 6 met about 57 ns (8 Dec review); the sign-off timing script times that corner
# at 100 ns. It was 30 ns up to and including the 19 Nov build. Re-timed with the sign-off margins, that build
# does not meet 30 ns: the slow view goes from +0.094 ns to -1.532 ns once the
# 5 % derates are on, 52 endpoints, and the hold repair leaves alone any path
# whose setup fails. The paths are the half-cycle ones into the memory blocks'
# address pins (the blocks take the address on the falling edge: up to 4.2 ns of
# setup at the pin, a 14.1 ns path). On 19 Nov they fitted 15 ns only because the
# tool had skewed the memories' clocks 3.25 ns late, which is what made hold at
# the same blocks a race. The memory clocks are now brought EARLY by the blocks'
# internal clock delay (3.0 ns, cts_setup.tcl: what their hold wants), which
# takes that much from the half cycle:
#   - at 40 ns the half cycle is 20 ns and the path has 12.8 ns with the full
#     advance, about 2 ns short (it fits only with the memory clocks level with
#     the flops', 15.8 ns, which gives the hold protection up);
#   - at 50 ns it has 17.8 ns, 3 ns to spare with the full advance. A trial
#     build of 28 Nov closed at 50 ns with the full advance: set-up +0.25 ns in
#     the slow view with the derates on, hold positive in all five views.
# The board's clock is 100 ns, so the chip is constrained twice as fast as it
# will be run (at the slow hot corner; see above for the cold one). OF_CLK_PERIOD (below) tries another value; 40 ns needs
# OF_MEM_PID_SCALE (cts_setup.tcl) reduced with it.
set EXTCLK_PERIOD 50.0;
# OF_CLK_PERIOD (environment, ns) overrides the period for a trial run; it has to be
# set for synthesis and for every place-and-route stage alike.
if {[info exists ::env(OF_CLK_PERIOD)]} { set EXTCLK_PERIOD $::env(OF_CLK_PERIOD) }
set SWDCLK_PERIOD [expr 4*$EXTCLK_PERIOD];

# Clock uncertainty, applied to every clock once they are all defined (below).
# It used to be 0.001 ns for setup and hold alike ("50 ppm crystal": a frequency
# tolerance, which is not an uncertainty between two edges).
#   hold 0.1 ns: a hold check is between two arrivals of the SAME clock edge, so
#     this is not jitter; it is margin for what the timing model gets wrong about
#     the skew between two branches of a tree with 3.1 to 3.5 ns of insertion
#     delay, on top of the derates of ../../signoff/timing_margins.tcl. A hold
#     failure cannot be repaired on the bench. 0.1 ns is what ChipFoundry's
#     sign-off constraints for this frame use (openframe_user_project,
#     openlane/openframe_project_wrapper/signoff.sdc; their place-and-route file
#     uses 0.8 ns as a repair margin, OpenLane's default is 0.25 ns).
#   setup 0.1 ns: the same source. Here it is period jitter of the board's
#     oscillator and of the 3 ns clock tree. The clock is constrained well
#     inside the 100 ns the board supplies (EXTCLK_PERIOD above), so more than
#     this would only make the build harder without making the chip safer.
#   between clk and swdclk (two pins, two sources): both jitters, 0.2 ns. Those
#     paths are multicycle (below).
#   hold at the memory blocks, 0.5 ns: 0.4 ns more than anywhere else, for every
#     check against a block's CLK pin. That is where hold is tightest and the
#     models are least sure: a block wants its data held 1 to 3 ns after the CLK
#     pin at the slow corner (its storage is clocked through a tree of its own),
#     and whatever padding makes up for that is delay cells racing clock buffers.
#     From ff to ss the library's delay cell (clkdlybuf4s50) slows by 2.45, its
#     clock buffers by 2.7, its flops by 3.2: about a tenth apart, and on 19 Nov
#     it was 4 ns of one against 4 ns of the other, hence 0.4 ns. (The clock
#     tree is now told about the blocks' inside delay, cts_setup.tcl, which
#     takes most of that race away; the margin stays.) A pin's uncertainty takes
#     the place of the clock's there, so the figure is the whole 0.5 ns.
set SETUP_UNCERTAINTY 0.1
set HOLD_UNCERTAINTY  0.25
set HOLD_UNCERTAINTY_MEMORY 0.5
set INTER_CLOCK_UNCERTAINTY 0.2

# gpio 38 is CLK, gpio 20 is SWDCK (see ../../rtl/openframe_project_wrapper.v)
set CLK_PORT   [get_ports {gpio_in[38]}]
set SWDCK_PORT [get_ports {gpio_in[20]}]
create_clock -name "$EXTCLK" -period "$EXTCLK_PERIOD" -waveform "0 [expr $EXTCLK_PERIOD/2]" $CLK_PORT
create_clock -name "$SWDCLK" -period "$SWDCLK_PERIOD" -waveform "0 [expr $SWDCLK_PERIOD/2]" $SWDCK_PORT
set_clock_uncertainty -setup $INTER_CLOCK_UNCERTAINTY -rise_from [get_clocks $SWDCLK] -rise_to [get_clocks $EXTCLK]
set_clock_uncertainty -setup $INTER_CLOCK_UNCERTAINTY -rise_from [get_clocks $EXTCLK] -rise_to [get_clocks $SWDCLK]

# the ADC's generated clocks; its master clock is defined on the frame's gpio_in[38]
# here, not on a chip pin called CLK
set SAR_ADC_SOURCE {gpio_in[38]}
source $::env(ACCELERATOR_DIR)/ADC/sar_adc.sdc

# The RTC's tick. clk1hz_reg in nanosoc/system/src/accelerator_subsystem.v toggles
# every rtc_prescale system clocks (a register of the sensing peripheral) and
# clocks the RTC's counter and its reset synchroniser. Without a clock defined on
# it those flops are not timed at all and get no clock tree: a routed build had a
# removal violation of 0.1 ns on the counter's reset that only the gate-level
# simulation showed. The constraint is for the fastest setting, a toggle every
# cycle. The RTC meets the bus side through its own synchronisers, so the two
# clocks are declared asynchronous.
set CLK1HZ_DIV 1       ;# system clocks per half period, at the fastest rtc_prescale
set clk1hz_c [get_cells -quiet -hierarchical *clk1hz_reg_reg]
if {[sizeof_collection $clk1hz_c] != 1} {
    error "constraints.sdc: expected one clk1hz_reg_reg flop, found [sizeof_collection $clk1hz_c]"
}
set clk1hz_q [get_pins -quiet [get_object_name $clk1hz_c]/Q]
if {[sizeof_collection $clk1hz_q] == 0} {
    set clk1hz_q [get_pins -quiet [get_object_name $clk1hz_c]/q]    ;# Genus, before mapping
}
if {[sizeof_collection $clk1hz_q] != 1} {
    error "constraints.sdc: no Q pin on [get_object_name $clk1hz_c]"
}
create_generated_clock -name clk1hz -source $CLK_PORT -divide_by [expr {2 * $CLK1HZ_DIV}] $clk1hz_q
# (every ADC instance's comparator clock: sar_clkc, sar_clkc_1, ...; every sar_adc's
# divider clock, sar_adc_div_clocks: sar_clk, and sar_clk_p1 of the second sensing
# peripheral; sar_adc.sdc)
set_clock_groups -asynchronous -name clk1hz_async -group [get_clocks clk1hz] \
    -group [add_to_collection [get_clocks [concat [list $EXTCLK] $sar_adc_div_clocks]] [get_clocks sar_clkc*]]

# the uncertainty, on every clock: clk, swdclk and the generated sar_clk, sar_clkc
# and clk1hz (which had none)
set_clock_uncertainty -setup $SETUP_UNCERTAINTY [all_clocks]
set_clock_uncertainty -hold  $HOLD_UNCERTAINTY  [all_clocks]
# ... and the memory blocks' own (the prebuilt blocks are DFFRAM..., the
# compiler-built ones RAM...; OF_MEM is the flow's switch between them)
set mem_ref "DFFRAM*"
if {[info exists ::env(OF_MEM)] && [string match compiler_* $::env(OF_MEM)]} { set mem_ref "RAM*" }
set mem_cells [get_cells -quiet -hierarchical -filter "ref_name =~ $mem_ref"]
# (Any number of them, none included: ../../rtl/sl_sram_dffram.v builds each memory from
# blocks or from flip-flops, by its OF_HARDEN_* switches. Five on build 7. Until 8 Dec
# fewer than 4 stopped here; what the netlist has is now reported by floorplan.tcl, which
# stops on a block it has no place for.)
if {[sizeof_collection $mem_cells] > 0} {
    set mem_clk_pins {}
    foreach_in_collection mem_c $mem_cells { lappend mem_clk_pins [get_object_name $mem_c]/CLK }
    set_clock_uncertainty -hold $HOLD_UNCERTAINTY_MEMORY [get_pins $mem_clk_pins]
}

# The ADC macro's 27 control inputs: sample, ctlp[7:0], ctln[7:0] (the DAC
# switches) and trima[4:0], trimb[4:0] (the comparator trim; at the macros on the
# core the RTL crosses the two buses, which changes nothing here). The macro's
# library gives them no timing check, so nothing bounded their delay or how far
# apart they arrive. sarlogic's flops change them just after a rising edge of
# sar_clk and the comparator decides on the falling edge, half a sar_clk period
# later. That half period is all the DAC has to settle in, and whatever the
# digital path takes comes out of it. The macros on the core need it to be 300 ns
# or more (adc_clkdiv >= 3 on the board's 10 MHz; ASIC_ours/macros/sar_macro); the
# divider can be set as fast as one system clock (100 ns on the board), which is
# what this bound was sized for. 15 ns bounds the digital part to 5 % of 300 ns
# (15 % of 100), and the 27 arrivals to within 15 ns of each other. (The check is
# from the launching clock edge, so where the tool counts the clock's insertion
# delay in it, about 4 ns of the 15 are that; on the 19 Nov database the pins
# had 11.3 to 12.5 ns of slack against it.) Not scaled with EXTCLK_PERIOD: the
# requirement is the DAC's, in ns. On every ADC instance (sar_adc.sdc found them:
# sar_adc_ip(i) is instance i's prefix, sar_adc_n_inst their number).
set ADC_DAC_MAX_DELAY 15.0
for {set adc_i 0} {$adc_i < $sar_adc_n_inst} {incr adc_i} {
    set adc_pp [sar_adc_pat $sar_adc_ip($adc_i)]
    # (one pattern per get_pins: see sar_adc_pat in sar_adc.sdc)
    set adc_ctl_pins [get_pins ${adc_pp}u_afe/sample]
    set adc_ctl_n 27
    foreach adc_bus {ctlp ctln trima trimb} {
        set adc_ctl_pins [add_to_collection $adc_ctl_pins [get_pins ${adc_pp}u_afe/${adc_bus}\[*\]]]
    }
    # (the improved variants have more control pins, bounded with the others where a
    # macro has them: sar_macro_z's samplep and samplez, which move with sample, for
    # its zero on the input side; sar_macro_g's lift[1:0], static while a conversion
    # runs)
    foreach adc_ctl_x {samplep samplez lift\[*\]} {
        set adc_ctl_z [get_pins -quiet ${adc_pp}u_afe/$adc_ctl_x]
        if {[sizeof_collection $adc_ctl_z] > 0} { set adc_ctl_pins [add_to_collection $adc_ctl_pins $adc_ctl_z]; incr adc_ctl_n [sizeof_collection $adc_ctl_z] }
    }
    if {[sizeof_collection $adc_ctl_pins] != $adc_ctl_n} {
        error "constraints.sdc: expected $adc_ctl_n control pins on $sar_adc_ip($adc_i)u_afe, found [sizeof_collection $adc_ctl_pins]"
    }
    set_max_delay $ADC_DAC_MAX_DELAY -to $adc_ctl_pins
}

# SWD <-> system clock crossings are multicycle, as in the chip-level constraints
set_multicycle_path 2 -setup -end -from [get_clocks $SWDCLK] -to [get_clocks $EXTCLK]
set_multicycle_path 1 -hold  -end -from [get_clocks $SWDCLK] -to [get_clocks $EXTCLK]
set_multicycle_path 2 -setup -end -from [get_clocks $EXTCLK] -to [get_clocks $SWDCLK]
set_multicycle_path 1 -hold  -end -from [get_clocks $EXTCLK] -to [get_clocks $SWDCLK]
set_false_path -hold -from [get_clocks $EXTCLK] -to [get_clocks $SWDCLK]

# the GPIO ports: the pad is outside the wrapper now, so the port is the boundary
set_multicycle_path 2 -setup -through [get_ports {gpio_in[*]}]
set_multicycle_path 1 -hold  -through [get_ports {gpio_in[*]}]
# gpio_dm0 with them: a pad that has its pull-up while the chip does not drive it
# (OF_GPIO_PU in the wrapper: GPIO 0, 3, 5, 39 and others) changes drive mode
# between 110 and 111 with the chip's output enable, so that bit of its mode is a
# signal like gpio_oeb, not a constant. The other mode bits are constants.
set_multicycle_path 2 -setup -through [get_ports {gpio_out[*] gpio_oeb[*] gpio_dm0[*]}]
set_multicycle_path 1 -hold  -through [get_ports {gpio_out[*] gpio_oeb[*] gpio_dm0[*]}]

# reset from the frame; static pad configuration from the frame's constants
# (the wrapper's reset is resetb_l AND porb_l AND NOT FLASH_PROG, the reset pad,
# the frame's power-on reset and the flash-programming strap, held for
# NRST_HOLD more clock edges after its release by the wrapper's nrst_hold flops)
set_false_path -setup -from [get_ports {resetb_l porb_l}]
# and its removal check: both are asynchronous to clk and go to the wrapper's
# reset-hold flops (nrst_hold, which feed nanosoc_chip_cfg's reset synchroniser
# sync_nrst_sr), so a hold-side check against clk at
# the port means nothing. The chip-level constraints do not need this line only
# because the reset pad's delay happens to cover the 0.36 ns removal time.
set_false_path -hold -from [get_ports {resetb_l porb_l}]
set_ideal_network [get_ports {resetb_l porb_l}]
set_false_path -from [get_ports {gpio_loopback_one[*] gpio_loopback_zero[*]}]

# Flash programming (openframe_project_wrapper.v). The strap FLASH_PROG is static:
# it holds the chip in reset and switches four pads to the pass-through. The
# pass-through itself is combinational, pad to pad (the FTDI's CSB, SCK and SDI to
# the flash, the flash's IO1 back): 15 ns each way leaves an SPI clock of several
# MHz, the pads' own delays included.
# The strap's pad follows the build: GPIO 14, or GPIO 35 on a chip with the second
# sensing peripheral (config.tcl's adc_2nd, which writes `define OF_HARDEN_ADC2ND for
# the RTL: the wrapper then makes pad 14 that peripheral's reference, an analog pad
# with no load, and puts the strap on pad 35, where P0[11] was). Only the strap's port
# is cut here: on a chip without the second peripheral gpio_in[35] is P0[11], an
# ordinary input that is timed. config.tcl is sourced before this file by synthesis
# and by the place stage (the saved databases keep the constraints as resolved here),
# and the switch is cross-checked against the netlist (the number of sensing
# peripherals sar_adc.sdc found above). constraints_scan.sdc holds the same port off.
# One command: if either check fails, the tools report the error (Genus and Innovus go
# on reading, SDC-202) and NO port is cut, so neither pad is left untimed by mistake.
if {![info exists ::adc_2nd]} {
    error "constraints.sdc: config.tcl's adc_2nd is not set (source ../scripts/config.tcl first): the strap FLASH_PROG's port depends on it; no port cut"
} elseif {$sar_adc_n_per != ($::adc_2nd ? 2 : 1)} {
    error "constraints.sdc: config.tcl's adc_2nd is $::adc_2nd, but the netlist has $sar_adc_n_per sensing peripheral(s) with ADC macros: the strap FLASH_PROG's port cannot be told; no port cut"
} else {
    if {$::adc_2nd} { set FLASH_PROG_PAD 35 } else { set FLASH_PROG_PAD 14 }
    puts "constraints.sdc: the strap FLASH_PROG is gpio_in\[$FLASH_PROG_PAD\] (config.tcl's adc_2nd $::adc_2nd; $sar_adc_n_per sensing peripheral(s) in the netlist)"
    set_false_path -from [get_ports "gpio_in\[$FLASH_PROG_PAD\]"]
}
set_max_delay 15 -from [get_ports {gpio_in[2] gpio_in[3] gpio_in[4] gpio_in[42]}] \
                 -to   [get_ports {gpio_out[1] gpio_oeb[1] gpio_out[39] gpio_out[40] gpio_out[41]}]
# The flash read block's pads (../../rtl/of_xip_flash.v, the wrapper's OF_HARDEN_XIP; 8 Dec).
# The block clocks the flash from the system clock: the flash's clock (pad 40) falls on a
# system clock edge, the flash answers within its clock-to-output time (7 ns for the
# board's part), and the block takes the answer (pad 42) on the next system clock edge.
# So the way out to pad 40, the flash and the way back from pad 42 have ONE system clock
# period together (100 ns on the board), and the two cycles the port lines above allow each
# leg are too many: each leg inside the wrapper is bounded here at XIP_PAD_MAX_DELAY, 30 ns,
# which with 7 ns of flash and some 12 ns of the frame's two pads and the board leaves 20 ns
# at 100 ns. Select (pad 39) and data out (pad 41) get the same bound, so that they stay
# within it of the clock at the flash (set-up before its rising edge, one period after
# they change; hold after it). The pads' other uses are far inside 30 ns; the pass-through
# while FLASH_PROG is high keeps its own 15 ns (a bound from port to port is the more
# specific one). In ns, not scaled with EXTCLK_PERIOD: it is the board's clock that sets it.
# Only where the netlist has the block.
if {[sizeof_collection [get_cells -quiet -hierarchical -filter {name =~ *g_xip.u_xip_flash*}]] > 0} {
    set XIP_PAD_MAX_DELAY 30.0
    set_max_delay $XIP_PAD_MAX_DELAY -from [get_clocks $EXTCLK] -to [get_ports {gpio_out[39] gpio_out[40] gpio_out[41]}]
    set_max_delay $XIP_PAD_MAX_DELAY -from [get_ports {gpio_in[42]}] -to [get_clocks $EXTCLK]
    puts "constraints.sdc: the flash read block's pads: $XIP_PAD_MAX_DELAY ns to gpio_out\[39\], \[40\], \[41\] and from gpio_in\[42\]"
}
set_false_path -setup -through [get_nets soc_scan_mode]

# Functional mode: scan off. cfg_scan (nanosoc_chip_cfg) selects the scan-out pads and,
# through TEST's hookup on the same net, the DFT clock muxes on the generated clocks.
# Left open, a scan chain ending in a clock-divider flop (sar_clk_reg) takes that clock
# to a pad, and the pad's output OR is timed as a clock gate (a false 25 ns hold
# violation that hold fixing pads with delay cells). Scan shift needs its own mode.
set cfg_scan_c [get_cells -quiet -hierarchical *cfg_scan_reg]
if {[sizeof_collection $cfg_scan_c] != 1} {
    error "constraints.sdc: expected one cfg_scan_reg flop, found [sizeof_collection $cfg_scan_c]"
}
set cfg_scan_q [get_pins -quiet [get_object_name $cfg_scan_c]/Q]
if {[sizeof_collection $cfg_scan_q] == 0} {
    set cfg_scan_q [get_pins -quiet [get_object_name $cfg_scan_c]/q]   ;# Genus, before mapping
}
if {[sizeof_collection $cfg_scan_q] != 1} {
    error "constraints.sdc: no Q pin on [get_object_name $cfg_scan_c]"
}
set_case_analysis 0 $cfg_scan_q

# (the transitions at the input pins are set further down, with the loads)
set_input_delay  -clock [get_clocks $EXTCLK] -add_delay 0.1 [remove_from_collection [remove_from_collection [get_ports {gpio_in[*]}] $CLK_PORT] $SWDCK_PORT]
set_input_delay  -clock [get_clocks $EXTCLK] -add_delay 0.1 [get_ports {resetb_l porb_l}]
set_output_delay -clock [get_clocks $EXTCLK] -add_delay 0.1 [get_ports {gpio_out[*] gpio_oeb[*] gpio_dm0[*]}]

# What is on the other side of the pins: the frame's gpiov2 pads. The file had
# neither a transition on the inputs (so the tool assumed ideal, zero-rise-time
# edges) nor a load on the outputs (so it assumed none).
#
# Inputs are driven by a pad's input buffer (its IN pin). From the PDK's pad
# library (sky130_ef_io__gpiov2_pad_wrapped), IN's transition does not depend on
# the edge at the pad, only on the load: 0.05-0.06 ns into 10 fF at ff -40 C,
# 0.25 ns into 0.1 pF and 0.6-0.8 ns into 0.4 pF at ss 100 C.
#   early (hold) 0.05 ns: the fastest edge the pad can make.
#   late (setup) 1.19 ns: ChipFoundry's figure for this frame (openframe_user_project,
#     openlane/openframe_project_wrapper/signoff.sdc: 1.0 to 1.19 ns), slower than
#     the pad library gives for any load below 0.7 pF. Their minimum of 1.0 ns
#     is not used for the early side: a slow edge is the optimistic one for hold.
# The two clock pins get one value for both sides, 0.5 ns (the pad at the slow
# corner into about 0.3 pF): the same edge launches and captures, so two values
# would only add a difference at the root of the clock tree for the pessimism
# removal to take out again.
set of_in_ports [get_ports {gpio_in[*] resetb_l porb_l por_l mask_rev[*] gpio_loopback_one[*] gpio_loopback_zero[*]}]
set_input_transition -min 0.05 $of_in_ports
set_input_transition -max 1.19 $of_in_ports
set_input_transition 0.5 [get_ports {gpio_in[38] gpio_in[20]}]
# Outputs drive pad inputs. Pin capacitances in the same library: OUT 0.037 pF,
# OE_N 0.025 pF, the configuration pins 0.005 to 0.033 pF; the frame's wire from
# this block's pin to the pad is on top.
#   early 0.005 pF: the lightest pad pin and no wire.
#   late 0.075 pF: the heaviest pad pin (OUT, 0.037 pF) and as much again for the
#     frame's wire to it (about 250 um of met2 or met3). ChipFoundry's sign-off
#     file for this frame has 0.04 pF, the pad pin alone (signoff.sdc); their
#     wrapper file 0.19 pF and their place-and-route file 0.5 to 1.0 pF are
#     repair margins. The figure also matters for what it makes the tool build:
#     0.075 pF is within what a flop (0.10 pF) or a buf_1 (0.081 pF) may drive at
#     the slow corner, so no output driver is upsized for it; 0.19 pF is beyond
#     buf_1 and at buf_2's limit (0.199 pF) and would upsize the driver of each
#     of the 572 outputs, and 0.5 pF would put a buf_8 there. Raise this one
#     number if the frame's wires turn out longer than assumed.
set of_out_ports [get_ports {gpio_out[*] gpio_oeb[*] gpio_inp_dis[*] gpio_ib_mode_sel[*] gpio_vtrip_sel[*] gpio_slow_sel[*] gpio_holdover[*] gpio_analog_en[*] gpio_analog_sel[*] gpio_analog_pol[*] gpio_dm2[*] gpio_dm1[*] gpio_dm0[*]}]
set_load -min 0.005 $of_out_ports
set_load -max 0.075 $of_out_ports
set_max_capacitance 3 [all_outputs]
set_max_fanout 10 [all_inputs]
