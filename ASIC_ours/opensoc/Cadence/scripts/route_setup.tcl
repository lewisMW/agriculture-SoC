# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/route_setup.tcl):
# sign-off margins, every clock propagated, hold/setup target slack,
# out_of_die off, extra spacing on the clock root net (gpio_in[38], the same pad
# here), antenna repair with diodes.
# It refers to nothing of the present design by instance name; the variables and
# procedures it uses come from this directory's config.tcl and floorplan.tcl.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/route_setup.tcl
