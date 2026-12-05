# timing_margins.tcl -- the margins the open design is optimised and signed off with:
# those of the present design, used unchanged (ASIC_ours/openframe/signoff/timing_margins.tcl:
# 5 % OCV derates with CPPR, extraction from the LEF capacitance table unless
# OF_QRC_TECH names a file, of_view_slacks, of_signoff_reports, of_memory_report).
#
# Sourced as ../../signoff/timing_margins.tcl from ASIC_ours/opensoc/Cadence/scripts
# (the .mmmc, and the present design's cts_setup.tcl, route_setup.tcl and
# route_drc.tcl, which this flow sources unchanged), so it resolves here.
#
# One procedure is replaced: of_startpoint_class, which only labels the startpoints
# in timing_memories_06_signoff.rep, by the open design's instance names (the
# processor u_cpu, the RAM's bus bridge inside u_ram) instead of nanosoc's.
source [file join [file dirname [file normalize [info script]]] ../../openframe/signoff/timing_margins.tcl]

proc of_startpoint_class {name} {
    if {[string first / $name] < 0}            { return port }
    if {[string match *u_ram* $name]}          { return bridge }
    if {[string match *u_cpu* $name]}          { return processor }
    return other
}
