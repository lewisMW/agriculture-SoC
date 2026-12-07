# The sign-off stage (run_flow.sh stage 5_drc). Used unchanged from the present design
# (ASIC_ours/openframe/Cadence/scripts/route_drc.tcl): check_drc and ECO reroute, timing
# with the sign-off margins (repaired if needed), check_connectivity, process antenna,
# the timing reports, hold in five views, the database openframe_project_wrapper_signoff
# and its stamp. Its relative paths resolve in this directory: ../scripts/config.tcl is
# this design's, ../../signoff/timing_margins.tcl and ../../signoff/git_state.sh are
# ASIC_ours/opensoc/signoff's.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/route_drc.tcl
