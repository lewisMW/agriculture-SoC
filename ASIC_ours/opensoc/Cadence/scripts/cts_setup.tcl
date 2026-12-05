# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/cts_setup.tcl):
# sign-off margins from CTS on (../../signoff/timing_margins.tcl, which
# here is ASIC_ours/opensoc/signoff/timing_margins.tcl), the DFFRAM blocks' clock pin
# insertion delay, the clock-tree cells.
# It refers to nothing of the present design by instance name; the variables and
# procedures it uses come from this directory's config.tcl and floorplan.tcl.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/cts_setup.tcl
