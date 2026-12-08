# Scan capture (MMMC constraint mode scan_capture_mode, read after constraints_scan.sdc):
# SE low, every scan flop takes its functional D on the capture pulse. The views are
# active while the design is optimised, so a capture hold race is repaired in the
# layout (the first one, found on 7 Dec by ATPG's timing simulation: the RTC tick
# synchroniser's first flop, whose D is the clk1hz clock net, captured the new value).
#
# The tester's timing, as run_atpg.sh has Modus write the patterns: a 100 ns test
# cycle, the inputs changed at 0 ns, both clocks (CLK, SWDCK) rising at 45 ns for
# 45 ns, the outputs strobed at 92 ns.
set_case_analysis 0 [get_ports {gpio_in[19]}]          ;# SE
if {![info exists SCAN_PERIOD]} { set SCAN_PERIOD 100.0 }
set CAP_CLOCK_RISE 45.0
set CAP_STROBE     92.0
# Inputs change 45 ns before the capture edge: 55 ns after the edge before it, for
# both clocks (this replaces constraints_scan.sdc's 0.1 ns on the scan-in pins, which
# is the shift's figure).
set cap_in [remove_from_collection [get_ports {gpio_in[*]}] [get_ports {gpio_in[38] gpio_in[20]}]]
set_input_delay [expr {$SCAN_PERIOD - $CAP_CLOCK_RISE}] -clock [get_clocks scan_clk] $cap_in
set_input_delay [expr {$SCAN_PERIOD - $CAP_CLOCK_RISE}] -clock [get_clocks scan_swdclk] -add_delay $cap_in
# Outputs are strobed 47 ns after the capture edge (CAP_STROBE). No output delay is
# set beyond constraints_scan.sdc's 0.1 ns on the scan-out pins: with the input delay
# above it would count the tester's 92 ns from input change to strobe twice on the
# input-to-output paths, and every path from a flop settles well within 47 ns.
# The SWD domain and the main domain are not timed against each other in capture.
# Functionally they are asynchronous (the DAP's synchronisers); in the patterns the
# two clocks pulse in the same cycle in a minority of cycles (120 of 3181 on the
# 11032f4 patterns). Timed as one clock these paths showed ~430 hold violations of up
# to 1.7 ns, while every pattern set passes its timing simulation at the fast-cold
# corner with no miscompare (run_atpg.sh simulates each one there), so they are
# left to that simulation rather than delayed in the layout.
set_clock_groups -asynchronous -name scan_capture_swd -group [get_clocks scan_clk] -group [get_clocks scan_swdclk]
