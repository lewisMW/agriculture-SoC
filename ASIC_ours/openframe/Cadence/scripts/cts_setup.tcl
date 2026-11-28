source ../scripts/dont_use.tcl

### Sign-off margins from here on: the clock tree is built, and hold is repaired
### after it, with the on-chip-variation derates and with the pessimism of the
### shared clock path removed (../../signoff/timing_margins.tcl has the numbers
### and the reasons). The views, five of them for hold, come from the .mmmc.
source ../../signoff/timing_margins.tcl
of_timing_margins cts

### Buffer Cells 
set_db cts_buffer_cells {*clkbuf*}
### Inverter Cells 
set_db cts_inverter_cells {*clkinv*} 

