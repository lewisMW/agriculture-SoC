# read_rtl.tcl -- Genus reads the open design's RTL: every file of ../../rtl/opensoc.f
# but the top level, in the list's order, in one read_hdl call. config.tcl names this
# file as hdl_file_list; nanosoc/asic_flow/Cadence/1_synthesis.tcl sources it, then
# ../inputs/custom_hdl_file_list.tcl, then reads $top_level_hdl itself with
# `read_hdl -sv -define POWER_PINS` and elaborates.
#
# The top level (the file of the list that declares module openframe_project_wrapper)
# is read through ../outputs/opensoc_top.v, which this script writes: the list's
# +define+ lines, then an `include of the real file, so that the last read_hdl, which
# this flow cannot give options to, still sees the list's defines.
#
# Every file read and every include directory is printed here with the prefix
# "read_rtl.tcl: read", and opensoc_flist.tcl stops the build on a path under
# the Arm IP directory or nanosoc/; run_flow.sh checks the log and the list of files Genus
# says it elaborated from (custom_hdl_file_list.tcl writes it) once more.

set _rr_dir [file dirname [file normalize [info script]]]
source $_rr_dir/opensoc_flist.tcl

# config.tcl parsed the list already (opensoc_flist); parse again here so that a
# list edited since config.tcl was sourced cannot be half-used
set _rr [opensoc_flist_parse $opensoc_flist_file $opensoc_dir $hazard3_dir $repo_root]

# Genus' information level 2 prints, for every module, the file it is elaborated
# from (ELAB-2), so the log says what went into the netlist
set_db information_level 2

# include directories: the list's, then whatever is set already
set_db init_hdl_search_path [concat [dict get $_rr incdirs] [get_db init_hdl_search_path]]
foreach _d [dict get $_rr incdirs] { puts "read_rtl.tcl: read incdir $_d" }

set _rr_defs {}
foreach _d [dict get $_rr defines] {
    lassign $_d _n _v
    if {$_v eq ""} { lappend _rr_defs -define $_n } else { lappend _rr_defs -define "$_n=$_v" }
}

# the top level's file: the one that declares the block
set _rr_top ""
set _rr_rest {}
foreach _f [dict get $_rr files] {
    set _fh [open $_f r]; set _t [read $_fh]; close $_fh
    if {[regexp -line "^\\s*module\\s+${block_name}\\M" $_t]} {
        if {$_rr_top ne ""} { error "read_rtl.tcl: two files declare module $block_name: $_rr_top and $_f" }
        set _rr_top $_f
    } else {
        lappend _rr_rest $_f
    }
}
if {$_rr_top eq ""} { error "read_rtl.tcl: no file of $opensoc_flist_file declares module $block_name" }

foreach _f $_rr_rest { puts "read_rtl.tcl: read $_f" }
puts "read_rtl.tcl: read [llength $_rr_rest] files, defines: $_rr_defs"
read_hdl -sv {*}$_rr_defs $_rr_rest

# the top level, with the list's defines in front of it
file mkdir $OUT_DIR
set _fh [open $top_level_hdl w]
puts $_fh "// written by ASIC_ours/opensoc/Cadence/scripts/read_rtl.tcl: the defines of rtl/opensoc.f, then the top level"
foreach _d [dict get $_rr defines] {
    lassign $_d _n _v
    puts $_fh "`ifndef $_n"
    puts $_fh "`define $_n $_v"
    puts $_fh "`endif"
}
puts $_fh "`include \"$_rr_top\""
close $_fh
puts "read_rtl.tcl: read $_rr_top (top level, through $top_level_hdl)"
