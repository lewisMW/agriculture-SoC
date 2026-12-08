# The flip-flop memories ON the scan chains: the scan set-up's side of the memory
# wrapper's switch OF_HARDEN_FF_SCAN (../../rtl/sl_sram_dffram.v; 0 = off, the default:
# then nothing here is called and dft_setup.tcl keeps the arrays out of scan as before).
# Sourced by dft_setup.tcl, which calls
#   ffscan_switch              the switch's value, read from the RTL file's `define line
#   ffscan_hookup <pin>        before check_dft_rules
#   ffscan_check               after check_dft_rules, before fix_dft_violations
#
# What the switch asks of the scan set-up. A flip-flop memory writes through one clock
# gate per word and byte lane; to the rule check each gated clock is a clock the tester
# cannot control, and the flow's repair (fix_dft_violations -clock) would put a test
# multiplexer into every one of them (6,144 with all three memories). With the switch
# the gates are the library's gate with a test enable (sky130_fd_sc_hd__sdlclkp_1, pin
# SCE, ORed with the write enable in front of the gate's latch), and all SCE pins of an
# array hang on one net behind the array's cell g_te.u_te, whose input i is 0 in the
# RTL. ffscan_hookup moves that ONE pin per array from the constant onto the chip's
# scan enable: the pin given, which must be the hookup pin of the shift-enable test
# signal (u_nanosoc_chip_cfg/soc_scan_enable: the configuration block's output that
# also feeds every scan flop's SCE and is 0 whenever the chip is not in scan mode).
# In a shift every gate is then open and the memory's flops shift like any others; in
# a capture (scan enable low) a gate opens only for the word and byte lane written, so
# the patterns test the write decode as well as the flops.
#
# THE RISK this carries, and what guards it: a test enable that is not low in mission
# mode opens every gate, and every clock edge then changes every word. The pin put on
# it is the scan flops' own enable, so the memory is exactly as safe as every other
# register of the chip; signoff/ffscan_struct_check.py requires in the routed netlist
# that every such gate's SCE and every scan flop's SCE come from one and the same
# driver, and the scan check's last step (the scan enable alone, outside scan mode,
# changes nothing) covers the memories with it.
#
# Each proc stops the run (error) rather than let a memory go half-way on scan.

proc ffscan_switch {} {
    set f ../../rtl/sl_sram_dffram.v
    if {![file exists $f]} { return 0 }
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {![regexp -line {^\s*`define\s+OF_HARDEN_FF_SCAN\s+([0-9]+)} $txt -> v]} { return 0 }
    if {$v ne "0" && $v ne "1"} { error "dft_ffscan.tcl: OF_HARDEN_FF_SCAN is $v in $f; 0 or 1" }
    return $v
}

proc ffscan_hookup {se_pin} {
    set arrays [get_db hinsts -if {.module.name == sl_sram_ff_array*}]
    if {![llength $arrays]} { error "dft_ffscan.tcl: OF_HARDEN_FF_SCAN is 1 and the design has no flip-flop memory (module sl_sram_ff_array*)" }
    set drv [get_db hpins $se_pin]
    if {[llength $drv] != 1} { set drv [get_db pins $se_pin] }
    if {[llength $drv] != 1} { set drv [get_db ports $se_pin] }
    if {[llength $drv] != 1} { error "dft_ffscan.tcl: the scan-enable hookup pin $se_pin was not found" }
    set n_te 0; set n_gate 0
    foreach an [get_db $arrays .name] {
        # the array's gates, as the RTL instantiates them: all with a test enable, or none at all
        # (OF_HARDEN_FF_CG 0: enable flops, nothing to hook up)
        set plain [get_db insts -if ".name == $an/*g_cg.u_cg && .base_cell.name == sky130_fd_sc_hd__dlclkp*"]
        set gates [get_db insts -if ".name == $an/*g_cg.u_cg && .base_cell.name == sky130_fd_sc_hd__sdlclkp*"]
        if {[llength $plain]} {
            error "dft_ffscan.tcl: $an has [llength $plain] clock gates without a test enable (sky130_fd_sc_hd__dlclkp): the RTL read was not built with OF_HARDEN_FF_SCAN 1"
        }
        set te [get_db hpins -if ".name == $an/g_te.u_te/i"]
        if {![llength $gates]} {
            if {[llength $te]} { error "dft_ffscan.tcl: $an has a test-enable cell and no clock gate" }
            puts "dft_ffscan.tcl: $an: no clock gates (enable flops): nothing to hook up"
            continue
        }
        if {[llength $te] != 1} { error "dft_ffscan.tcl: $an has [llength $gates] clock gates and [llength $te] test-enable pins g_te.u_te/i (one expected)" }
        # every gate's SCE must be on one net: the one behind this cell
        set nets [lsort -unique [get_db [get_db $gates .pins -if {.base_name == SCE}] .net]]
        if {[llength $nets] != 1} { error "dft_ffscan.tcl: $an: the [llength $gates] clock gates' SCE pins are on [llength $nets] nets (one expected, behind g_te.u_te)" }
        # A connection through the hierarchy needs every level on the way to be the only
        # instance of its module (TUI-290). Two memories of one size are two instances of
        # one module (the two expansion RAMs, the instruction memory's two halves, and
        # this cell itself), so each level from the top down to the cell gets a module
        # of its own where it shares one (dedicate_module; instance names do not change).
        set te_name [get_db $te .name]
        set path {}
        for {set h [get_db $te .hinst]} {[get_db $h .obj_type] eq "hinst"} {set h [get_db $h .parent]} { set path [linsert $path 0 [get_db $h .name]] }
        set n_ded 0
        foreach hn $path {
            set h [get_db hinsts -if ".name == $hn"]
            if {[llength $h] != 1} { error "dft_ffscan.tcl: level $hn on the way to $te_name was not found" }
            if {[llength [get_db [get_db $h .module] .hinsts]] > 1} { dedicate_module $h; incr n_ded }
        }
        set te [get_db hpins -if ".name == $te_name"]
        if {[llength $te] != 1} { error "dft_ffscan.tcl: $te_name was not found again after giving its levels modules of their own" }
        disconnect $te
        connect $drv $te
        if {$n_ded} { puts "dft_ffscan.tcl: $an: $n_ded of [llength $path] levels on the way given a module of their own" }
        incr n_te; incr n_gate [llength $gates]
        puts "dft_ffscan.tcl: $an: [llength $gates] clock gates' test enable (g_te.u_te/i) put on $se_pin"
    }
    puts "dft_ffscan.tcl: OF_HARDEN_FF_SCAN 1: [llength $arrays] flip-flop memory arrays go ON the scan chains; $n_gate clock gates in $n_te arrays hooked to the scan enable"
    return $n_gate
}

# after check_dft_rules: no violation may have its root in a flip-flop memory (a gated
# clock left uncontrolled would be given a test multiplexer by fix_dft_violations), and
# no flop of a memory may have failed the rules
proc ffscan_check {} {
    set bad {}
    foreach v [get_db violations] {
        set r [get_db $v .root_node]
        if {[string match *g_cg.u_cg* $r] || [string match *RAM_reg* $r]} { lappend bad "[get_db $v .description] at $r" }
    }
    if {[llength $bad]} {
        error "dft_ffscan.tcl: [llength $bad] scan rule violations inside the flip-flop memories (first: [lindex $bad 0]): the clock gates' test enable is not on the scan enable"
    }
    set arrays [get_db hinsts -if {.module.name == sl_sram_ff_array*}]
    set nflop 0; set nfail 0
    foreach a $arrays {
        foreach i [get_db insts -if ".name == [get_db $a .name]/* && .is_flop"] {
            incr nflop
            if {[get_db $i .dft_status] ne "Passes DFT rules"} { incr nfail }
        }
    }
    if {$nfail} { error "dft_ffscan.tcl: $nfail of $nflop flops of the flip-flop memories do not pass the scan rules" }
    puts "dft_ffscan.tcl: no scan rule violation in the flip-flop memories; $nflop flops of [llength $arrays] arrays pass the rules"
}
