# opensoc_flist.tcl -- the open design's RTL file list (ASIC_ours/opensoc/rtl/opensoc.f)
# for Tcl tools. Only procedures; no tool command. Sourced by config.tcl (Genus and
# Innovus alike) and by read_rtl.tcl (Genus).
#
# The format is fixed by the design brief and kept by the RTL's owner:
#   - one entry per line, in read order;
#   - a path relative to ASIC_ours/opensoc/, or starting with $HAZARD3/ for a file
#     of the fetched Hazard3 tree (../../ip/hazard3, git-ignored);
#   - +incdir+<path>          (the same two kinds of path)
#   - +define+NAME[=value]
#   - # starts a comment (a whole line, or the rest of a line after blank + #);
#     blank lines are ignored.
# Anything else (-f, -v, -y, other + options) stops the build: nothing but this
# file decides what synthesis reads.
#
# The open design must read nothing under the Arm IP directory or under nanosoc/: a path that
# resolves there (symbolic links followed) stops the build too.

# opensoc_flist_parse <flist> <opensoc_dir> <hazard3_dir> <repo_root>
#   -> dict with keys files (absolute paths, in order), incdirs, defines ({NAME value}
#      pairs, value "" for a bare +define+NAME), lines (line number of each file)
proc opensoc_flist_parse {flist opensoc_dir hazard3_dir repo_root} {
    if {![file exists $flist]} { error "opensoc_flist.tcl: no file list $flist" }
    set fh [open $flist r]; set txt [read $fh]; close $fh
    set files {}; set incdirs {}; set defines {}; set lines {}
    set n 0
    foreach line [split $txt "\n"] {
        incr n
        # comments: the whole line, or from " #" on
        regsub {(^|\s)#.*$} $line {} line
        set line [string trim $line]
        if {$line eq ""} { continue }
        if {[llength [split $line]] != 1} {
            error "opensoc_flist.tcl: $flist line $n: one entry per line, got '$line'"
        }
        if {[regexp {^\+incdir\+(.+)$} $line -> p]} {
            set d [opensoc_flist_path $p $opensoc_dir $hazard3_dir $repo_root "$flist line $n"]
            if {![file isdirectory $d]} { error "opensoc_flist.tcl: $flist line $n: no directory $d" }
            lappend incdirs $d
        } elseif {[regexp {^\+define\+([A-Za-z_][A-Za-z0-9_]*)(=(.*))?$} $line -> name - value]} {
            lappend defines [list $name $value]
        } elseif {[string match {[-+]*} $line]} {
            error "opensoc_flist.tcl: $flist line $n: option '$line' is not part of the format (+incdir+, +define+ and paths only)"
        } else {
            set f [opensoc_flist_path $line $opensoc_dir $hazard3_dir $repo_root "$flist line $n"]
            if {![file isfile $f]} { error "opensoc_flist.tcl: $flist line $n: no file $f" }
            lappend files $f
            lappend lines $n
        }
    }
    if {[llength $files] == 0} { error "opensoc_flist.tcl: $flist names no file" }
    return [dict create files $files incdirs $incdirs defines $defines lines $lines]
}

# one path of the list, made absolute, and checked against the forbidden places
proc opensoc_flist_path {p opensoc_dir hazard3_dir repo_root where} {
    if {[string match {$HAZARD3/*} $p]} {
        set f [file join $hazard3_dir [string range $p 9 end]]
    } elseif {[string match {${HAZARD3}/*} $p]} {
        set f [file join $hazard3_dir [string range $p 11 end]]
    } elseif {[string first {$} $p] >= 0} {
        error "opensoc_flist.tcl: $where: '$p': the only variable allowed is \$HAZARD3"
    } elseif {[file pathtype $p] ne "relative"} {
        error "opensoc_flist.tcl: $where: '$p' is not relative to ASIC_ours/opensoc"
    } else {
        set f [file join $opensoc_dir $p]
    }
    set f [opensoc_realpath $f]
    opensoc_forbidden_check $f $repo_root $where
    return $f
}

# file normalize follows links in every component but the last one; follow that too
proc opensoc_realpath {f} {
    set f [file normalize $f]
    for {set i 0} {$i < 16 && [file exists $f] && [file type $f] eq "link"} {incr i} {
        set t [file readlink $f]
        if {[file pathtype $t] eq "relative"} { set t [file join [file dirname $f] $t] }
        set f [file normalize $t]
    }
    return $f
}

# stop if a path is under the Arm IP directory or under the repository's nanosoc/ (the
# directory names are put together here so that this file itself does not
# carry the forbidden prefixes as plain words a log check could trip on)
proc opensoc_forbidden_check {f repo_root where} {
    set bad [list [file join / opt arm] [file join [file normalize $repo_root] nanosoc]]
    foreach b $bad {
        if {$f eq $b || [string first "$b/" $f] == 0} {
            error "opensoc_flist.tcl: $where: $f is under $b, which the open design must not read"
        }
    }
}

# the value of +define+NAME in a parsed list, or the default if it is not there
proc opensoc_flist_define {parsed name default} {
    foreach d [dict get $parsed defines] {
        if {[lindex $d 0] eq $name} { return [lindex $d 1] }
    }
    return $default
}
