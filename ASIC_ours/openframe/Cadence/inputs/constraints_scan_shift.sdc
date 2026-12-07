# Scan shift (MMMC constraint mode scan_shift_mode, read after constraints_scan.sdc):
# SE high, every scan flop takes its scan input; the views time the chains.
set_case_analysis 1 [get_ports {gpio_in[19]}]          ;# SE
