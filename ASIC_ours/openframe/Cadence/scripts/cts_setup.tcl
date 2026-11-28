source ../scripts/dont_use.tcl

### Sign-off margins from here on: the clock tree is built, and hold is repaired
### after it, with the on-chip-variation derates and with the pessimism of the
### shared clock path removed (../../signoff/timing_margins.tcl has the numbers
### and the reasons). The views, five of them for hold, come from the .mmmc.
source ../../signoff/timing_margins.tcl
of_timing_margins cts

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
### and little or no padding is needed. The address setup loses the same amount
### (it is why the clock period was relaxed; see constraints.sdc).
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
foreach {_cell _delay} {DFFRAM512x32 3.0 DFFRAM256x32 2.9 DFFRAM128x32 2.6} {
    foreach _i [get_db insts -if ".base_cell.name == $_cell"] {
        foreach _p [get_db $_i .pins -if {.base_name == CLK}] {
            set_db $_p .cts_pin_insertion_delay ${_delay}ns
            puts "cts_setup.tcl: pin insertion delay $_delay ns on [get_db $_p .name] ($_cell)"
        }
    }
}

### Buffer Cells 
set_db cts_buffer_cells {*clkbuf*}
### Inverter Cells 
set_db cts_inverter_cells {*clkinv*} 

