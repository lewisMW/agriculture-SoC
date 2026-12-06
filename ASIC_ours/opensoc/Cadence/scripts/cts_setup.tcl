# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/cts_setup.tcl):
# sign-off margins from CTS on (../../signoff/timing_margins.tcl, which
# here is ASIC_ours/opensoc/signoff/timing_margins.tcl), the DFFRAM blocks' clock pin
# insertion delay, the clock-tree cells.
# It refers to nothing of the present design by instance name; the variables and
# procedures it uses come from this directory's config.tcl and floorplan.tcl.
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/cts_setup.tcl

# This design's addition: the optimiser repairs max_transition with a 25 % margin
# (it aims at 1.125 ns where the libraries' limit is 1.5 ns; the sign-off check,
# route_drc.tcl, still checks the libraries' 1.5 ns). Why: the optimiser repairs
# design rules in the primary view only (the slow corner, default_analysis_view_setup),
# and the RAM blocks' data outputs (Do0, driven by the blocks themselves over up to
# 1.4 mm) rise 1.27 times slower in the typical view than in the slow one (the
# blocks' typical library against their slow one: 1.582 ns against 1.246 ns at the
# worst load in the 25c56dd build). That build passed the slow corner and ended with
# four pins over the limit in the typical view, two nets (u_soc_u_ram_do0[0], [3]);
# the sign-off stage cannot repair them, its rows being full of fillers. A margin of
# 25 % keeps the slow corner at 1.125 ns, so the typical one at 1.43 ns. (A re-run of
# that build's post-CTS optimisation with it buffers those nets: 1.339 ns -> 0.877 ns.)
# The setting is kept in the database, so the later stages use it too.
set_db opt_drv_margin 0.25
