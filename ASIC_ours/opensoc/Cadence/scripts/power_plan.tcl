# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/power_plan.tcl):
# the frame's core rings and stripe grid, the ADC macro's block ring and its
# vccd2/vssd2/reference feeders, the DFFRAM straps' vias, the rails, and the checks
# (one connected piece per ADC supply, clearances, check_drc), and through
# ./adc_inputs.tcl the ADC's two analog inputs as fixed 5 um wires. Uses of_mem_insts,
# sar_afe_inst and sar_afe_name (floorplan.tcl), vref_net, power_nets, ground_nets.
# It refers to nothing of the present design by instance name; the variables and
# procedures it uses come from this directory's config.tcl and floorplan.tcl.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/power_plan.tcl
