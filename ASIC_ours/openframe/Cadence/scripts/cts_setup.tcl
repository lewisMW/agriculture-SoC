source ../scripts/dont_use.tcl
# the memory blocks' orientation and the mirrored cell's symmetry (config.tcl) in this session
of_mem_orient_check cts_setup.tcl

### Sign-off margins from here on: the clock tree is built, and hold is repaired
### after it, with the on-chip-variation derates and with the pessimism of the
### shared clock path removed (../../signoff/timing_margins.tcl has the numbers
### and the reasons). The views, five of them for hold, come from the .mmmc.
source ../../signoff/timing_margins.tcl
of_timing_margins cts

### Hold target for the repair after clock-tree synthesis (3_pnr_clock.tcl's
### opt_design -post_cts -hold): 0.10 ns above the hold requirement in every hold
### view. Until 8 Dec this stage repaired to the tool's default target. It stays at
### 0.10 when the routed design's target is 0.30 (route_setup.tcl, 10 Dec): hold cells
### put in before routing are routed later around the cells that came first, and with
### 0.30 here (about 6,900 cells against 394) the route stage's ECO routing took 0.56 ns
### from the memory blocks' half-cycle paths. The margin is bought after routing.
set_db opt_hold_target_slack 0.10
### Set-up target, 10 Dec: 0.30 ns, as in the route and sign-off stages. It is also
### the floor the hold repair keeps (the tool inserts no hold cell that takes set-up
### below it); unset here it was 0, and the hold cells could take the half-cycle paths'
### slack down to +0.005 ns.
set_db opt_setup_target_slack 0.30

### The memory blocks' clock pins: tell clock-tree synthesis how much clock path
### there is INSIDE each block, so that it brings the clock to the block's CLK
### pin that much earlier than to the flops (a pin insertion delay; the user
### guide's "Macro Clock Input Pins"). A block's storage is clocked through its
### own internal tree, which is why its library wants the data held 1 to 3 ns
### after the CLK pin at the slow corner. On 19 Nov nothing told the tool, and to
### meet the half-cycle address setup at 30 ns it even made the blocks' clocks
### LATER than the launching flops' (1.9 ns at the slow corner at the data
### memory): about 4 ns of delay cells on every data and address bit then raced
### about 4 ns of clock path, in cells that do not track each other over corners.
### With the pin insertion delay the clock inside the block is level with the
### flops', the hold requirement at the pins is met by the clock tree's shape,
### and little or no padding is needed.
###
### The values are each block's internal clock latency at the slow corner, which
### is the corner the clock tree is built in: max_clock_tree_path of pin CLK in
###   DFFRAM512x32  timing/lib/max_ss_100C_1v60/..._max_ss_100C_1v60.lib   2.86-3.00 ns
###   DFFRAM256x32  timing/pt-etm/DFFRAM256x32/ss/DFFRAM256x32.max.lib      2.3-3.4 ns
###   DFFRAM128x32  timing/pt-etm/DFFRAM128x32/ss/DFFRAM128x32.max.lib      1.9-3.2 ns
### (ranges over the clock's transition and edge; the figure used is the one for
### a transition of 0.2 to 0.6 ns). At the fast corner the same files give 1.2,
### 0.9-1.6 and 0.8-1.5 ns, and the tree itself is 2.7 times faster there, so the
### advance scales about as the blocks' insides do. The compiler-built blocks
### (RAM1024, RAM512) are not listed: their libraries were not looked at.
### What the tool does with it: each listed pin is balanced as if it had that
### much delay under it, so its clock arrives that much EARLIER than at an
### ordinary sink of the same tree (within what the tree's depth allows; the
### tree was 3.8 ns deep at slow on 19 Nov). Its later useful-skew moves count
### from there. In 3_cts.log: the pin insertion delay tables that
### ccopt_design prints, with these five pins under "Positive (advancing)";
### after the stage: reports/pin_insertion_delays_04.rpt (route_setup.tcl), and
### in any timing report the clock's arrival at a memory's CLK pin against the
### launching flop's.
###
### The price is paid by the half-cycle paths into the same blocks' address pins,
### which lose what the clock is advanced by: at the 40 ns of constraints.sdc
### the 19 Nov address path is about 2 ns short with the full advance, and fits
### with none. OF_MEM_PID_SCALE (environment) scales all three figures, 0 leaves
### the pins as ordinary sinks. The default is 0.6 since 10 Dec: the half-cycle
### checks of the blocks' address, enable and write-enable pins set the design's
### set-up slack (+0.055 ns at sign-off) and gain the advance back ns for ns, while
### the data-in pins' hold, which the smaller advance costs, is repaired by delay
### cells on paths with 25-30 ns of set-up slack (the hold targets, above and in
### route_setup.tcl). 3.0 -> 1.8 ns on the instruction blocks, 2.6 -> 1.56 ns on the
### expansion blocks.
set _pid_scale 0.6
if {[info exists ::env(OF_MEM_PID_SCALE)]} { set _pid_scale $::env(OF_MEM_PID_SCALE) }
### The 2 kbyte expansion memories (config.tcl's of_expram_2k 1: a DFFRAM512x32 in each
### expansion region) are 512-word blocks in a column of their own, whose address pins
### (the block's top right corner) are about 1 mm further from the processor than the
### instruction blocks' are; their address and enable paths are half-cycle paths like
### the instruction blocks'. They keep the clock the 512 byte blocks they replace had:
### 2.6 ns of advance in place of the cell's 3.0 (0.4 ns more for those paths, taken
### from the hold margin at their inputs, which the hold repair restores where needed).
### OF_EXPRAM_PID (environment) overrides the figure for these two blocks only.
set _expram_pid 2.6
if {[info exists ::env(OF_EXPRAM_PID)]} { set _expram_pid $::env(OF_EXPRAM_PID) }
foreach {_cell _delay} {DFFRAM512x32 3.0 DFFRAM256x32 2.9 DFFRAM128x32 2.6} {
    set _delay0 $_delay
    foreach _i [get_db insts -if ".base_cell.name == $_cell"] {
        set _delay $_delay0
        if {$_cell eq "DFFRAM512x32" && [string match "*expram_*" [get_db $_i .name]]} { set _delay $_expram_pid }
        set _delay [format %.2f [expr {$_delay * $_pid_scale}]]
        if {$_delay <= 0} { continue }
        foreach _p [get_db $_i .pins -if {.base_name == CLK}] {
            set_db $_p .cts_pin_insertion_delay ${_delay}ns
            puts "cts_setup.tcl: pin insertion delay $_delay ns on [get_db $_p .name] ($_cell)"
        }
    }
}

### Buffer Cells 
### The ADC macros' comparator clock pins (8 Dec). Each macro's clk is driven by a
### gate, clkc = ~sar_clk & en_co_clk (a nor2b; its B_N input is the enable from
### sarlogic's en_co_clk_reg, a flop on the same sar_clk), and the gate is safe only
### if sar_clk reaches its clock input no later than the enable flop's CLK: the
### enable changes one clock-to-output after that edge, and must find the gate
### already shut by the clock (its clock-gating hold check). The clock-tree tool
### does not recognise the gate as a clock gate, so it balanced the macro pin like
### any sink: in the first build on the new macros the gate's clock input arrived up
### to 1.49 ns AFTER the flop's (sar_clk tree 2.3 to 3.8 ns deep across the
### four instances, which stand 2.3 mm apart). What protects the gate is first
### sar_adc.sdc: its comparator clocks are generated -combinational, so the enable
### is data to the tools and the hold repair pads it where needed (without that the
### repair had refused it as a clock net); do not drop -combinational trusting the
### delay here. A pin insertion delay on each macro's clk pin then brings the clock
### to it, and so to the gate just before it, earlier than to the flops at the
### corner the tree is built at (slow): on build 6 the gate's clock led the flop's
### by 1.6 to 2.3 ns there, but only by about 0.08 ns at ff -40 C, where the margin
### (0.53 ns) is the flop's clock-to-output and a buffer on the enable. The macro's
### decision launched from that pin (latch_out) goes into a half-period path, which
### the advance does not touch noticeably, and its hold check there is half a
### period long. OF_ADC_CLK_PID (environment, ns; default 0.5, 0 leaves the pins
### as ordinary sinks).
set _adc_pid 0.5
if {[info exists ::env(OF_ADC_CLK_PID)]} { set _adc_pid $::env(OF_ADC_CLK_PID) }
# Every ADC macro of the netlist, whichever sensing peripheral it belongs to (8 Dec: the
# second peripheral's two macros have their own divider and gates of the same form).
if {[info exists adc_macros]} { set _adc_cells [lsort -unique $adc_macros] } else { set _adc_cells {sar_macro sar_macro_hv sar_macro_z sar_macro_g sar_macro_zg sar_macro_zg2 sar_macro_zg4 sar_macro_r sar_macro_hv_r sar_macro_zg_r sar_macro_zg2_r sar_macro_zg4_r sar_afe} }
if {$_adc_pid > 0} {
    foreach _cell $_adc_cells {
        foreach _i [get_db insts -if ".base_cell.name == $_cell"] {
            foreach _p [get_db $_i .pins -if {.base_name == clk}] {
                set_db $_p .cts_pin_insertion_delay ${_adc_pid}ns
                puts "cts_setup.tcl: pin insertion delay $_adc_pid ns on [get_db $_p .name] ($_cell)"
            }
        }
    }
}

set_db cts_buffer_cells {*clkbuf*}
### Inverter Cells 
set_db cts_inverter_cells {*clkinv*} 

### Design-rule margin: the optimiser repairs max_transition with a 25 % margin
### (it aims at 1.125 ns where the libraries' limit is 1.5 ns; the sign-off check
### in route_drc.tcl still uses the libraries' 1.5 ns). Why: the optimiser repairs
### design rules in the primary view only (the slow corner), and the memory
### blocks' data outputs, which the blocks drive themselves over long nets, rise
### slower in the typical view than in the slow one (the blocks' typical library
### against their slow one). Builds that passed at the slow corner ended with pins
### over the limit in the typical views (four in the open variant, six in the
### 6 Dec build of this design), which the sign-off stage cannot repair, its rows
### being full of fillers. The setting is kept in the database, so the later
### stages use it too.
set_db opt_drv_margin 0.25
