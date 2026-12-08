# Sourced by 1_synthesis.tcl after read_rtl.tcl (config.tcl: custom_hdl_file_list) and
# before the top level is read and elaborated. No RTL is read here: the file list
# (../../rtl/opensoc.f, through read_rtl.tcl) names everything, the boot ROM included
# (a checked-in module, so there is no ROM build step in this flow).

# cells with known DRC problems are not to be used (the libraries are loaded by now)
source ../scripts/dont_use.tcl

# After elaboration: the files the design was elaborated from, as Genus records them
# (the design's hdl_filelist: language, options, files, include directories), into
# ../reports/syn_hdl_files.rep. run_flow.sh fails the build if that report is missing
# or names anything under the Arm IP directory or nanosoc/.
proc opensoc_after_elaborate {args} {
    global REPORT_DIR
    file mkdir $REPORT_DIR
    set fh [open $REPORT_DIR/syn_hdl_files.rep w]
    puts $fh "# files and include directories each elaborated design was read from (Genus hdl_filelist)"
    foreach d [get_db designs] {
        puts $fh "design [get_db $d .name]"
        foreach entry [get_db $d .hdl_filelist] {
            # {library language defines files include-directories ...}
            lassign $entry lib lang defs files incdirs
            foreach f $files   { puts $fh "file $f" }
            foreach i $incdirs { puts $fh "incdir $i" }
            puts $fh "read $lib $lang defines {$defs}"
        }
    }
    close $fh
    puts "custom_hdl_file_list.tcl: elaborated from the files in $REPORT_DIR/syn_hdl_files.rep"
}
trace add execution elaborate leave opensoc_after_elaborate
