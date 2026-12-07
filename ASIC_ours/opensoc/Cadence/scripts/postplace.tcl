# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/postplace.tcl):
# tie cells (power domain PD_TOP, as in this design's UPF).
# It refers to nothing of the present design by instance name; the variables and
# procedures it uses come from this directory's config.tcl and floorplan.tcl.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/postplace.tcl
