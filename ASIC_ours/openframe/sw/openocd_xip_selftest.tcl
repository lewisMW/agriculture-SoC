# openocd_xip_selftest.tcl -- of_start_xip (openocd_openframe.tcl) in plain Tcl against a stand-in for OpenOCD's
# commands and for the chip: `tclsh openocd_xip_selftest.tcl`. Five cases, each a line PASS or FAIL: a chip with the
# flash read block and a program in the flash; an erased flash; a chip without the block; a flash that was asleep
# when the hand-over was switched on (its first read command is not heard: the procedure's first read is a dummy).
# A fifth case: a probe read that fails half-way. Every case also checks that `chip.dap memaccess` is 255 before the
# first flash read and back at 8 at the end, whatever the way out.
# Not OpenOCD, not a probe: it shows the sequence of accesses and the refusals, nothing about the SWD path.
# stand-in for OpenOCD: a memory array, the commands the procedures use
foreach c {transport adapter swd dap target chip.cpu} { proc $c {args} {} }
set MA 8; set FAILAT -1
proc chip.dap {args} { global MA LOG
    if {[lindex $args 0] eq "memaccess" && [llength $args] > 1} { set MA [lindex $args 1]; lappend LOG "memaccess $MA" } }
proc ma_ok {} { global MA LOG
    set i [lsearch $LOG "memaccess 255"]; set j [lsearch -glob $LOG "r 7000*"]
    return [expr {$MA == 8 && $i >= 0 && ($j < 0 || $i < $j)}] }
array set M {}; set LOG {}
set ASLEEP 0; set LASTA -1
proc read_memory {a w n} { global M ASLEEP LASTA LOG FAILAT
    lappend LOG [format "r %08x" $a]
    if {$a == $FAILAT} { error [format "failed to read memory at 0x%08x" $a] }
    if {$a >= 0x70000000 && $a < 0x78000000} {
        if {$ASLEEP == 2 && $a != $LASTA + 4 && $LASTA != -1} { set ASLEEP 0 }
        if {$ASLEEP == 1} { set ASLEEP 2 }
        set LASTA $a
        if {$ASLEEP == 2} { return [list 0] }
    }
    set o {}; for {set i 0} {$i < $n} {incr i} { set k [expr {$a + 4*$i}]; lappend o [expr {[info exists M($k)] ? $M($k) : 0xFFFFFFFF}] }; return $o }
proc write_memory {a w v} { global M LOG XIPBLOCK
    lappend LOG [format "w %08x %08x" $a [lindex $v 0]]
    if {$a == 0x78000000} { if {$XIPBLOCK && ([lindex $v 0] >> 8) == 0x584950} { set M(2013265920) [expr {[lindex $v 0] & 1}] }; return }
    set M($a) [lindex $v 0] }
proc halt {} { global LOG; lappend LOG halt }
proc reset {args} { global LOG; lappend LOG [concat reset $args] }
proc resume {} { global LOG; lappend LOG resume }
proc reg {r v} { global LOG; lappend LOG [format "reg %s %08x" $r $v] }
source [file join [file dirname [info script]] openocd_openframe.tcl]
proc case {name ok} { puts "[expr {$ok ? {PASS} : {FAIL}}] $name" }
# 1. a chip with the block and a program in the flash
set XIPBLOCK 1; array unset M; set LOG {}; set M(2013265920) 0
set M([expr 0x70002000]) 0x5049584E; set M([expr 0x70002004]) 0x740; set M([expr 0x7000200C]) [expr {~0x740 & 0xFFFFFFFF}]
set M([expr 0x70002010]) 0x90000200; set M([expr 0x70002014]) 0x70002199
set r [catch {of_start_xip} e]
case "block and program: started with the hand-over on, MSP and PC from the image, Thumb bit" [expr {$r == 0 && [lsearch $LOG "w 78000000 58495001"] >= 0 && [lsearch $LOG "reg msp 90000200"] >= 0 && [lsearch $LOG "reg pc 70002198"] >= 0 && [lsearch $LOG "reg xPSR 01000000"] >= 0 && [lindex $LOG end] eq "resume" && $M(2013265920) == 1 && [ma_ok]}]
# 2. no program: an error, hand-over off again, not resumed
array unset M; set LOG {}; set M(2013265920) 0
set r [catch {of_start_xip} e]
case "block, erased flash: refused ($e), hand-over off, not resumed" [expr {$r == 1 && $M(2013265920) == 0 && [lsearch $LOG resume] < 0 && [lsearch -glob $LOG "reg *"] < 0 && [ma_ok]}]
# 3. a chip without the block (0x78000000 is then the sensing peripheral's alias: reads something else)
set XIPBLOCK 0; array unset M; set LOG {}; set M(2013265920) 0x4C4B40
set r [catch {of_start_xip} e]
case "no block: refused ($e), not resumed" [expr {$r == 1 && [lsearch $LOG resume] < 0 && [ma_ok]}]

# 4. the flash was asleep at the hand-over: its first read command is not heard; the procedure's first read is a
#    dummy and the header is read by a new command
set XIPBLOCK 1; array unset M; set LOG {}; set M(2013265920) 0; set ASLEEP 1; set LASTA -1
set M([expr 0x70002000]) 0x5049584E; set M([expr 0x70002004]) 0x740; set M([expr 0x7000200C]) [expr {~0x740 & 0xFFFFFFFF}]
set M([expr 0x70002010]) 0x90000200; set M([expr 0x70002014]) 0x70002199
set r [catch {of_start_xip} e]
case "flash asleep at the hand-over: started all the same (a dummy read first) $e" [expr {$r == 0 && [lsearch $LOG "reg pc 70002198"] >= 0 && [lindex $LOG end] eq "resume" && [ma_ok]}]

# 5. a probe read that fails half-way (the header's length word): the error comes through, not resumed, and the
#    memory-access setting is back at 8
set XIPBLOCK 1; array unset M; set LOG {}; set M(2013265920) 0; set ASLEEP 0; set LASTA -1; set FAILAT 0x70002004
set M([expr 0x70002000]) 0x5049584E; set M([expr 0x70002004]) 0x740; set M([expr 0x7000200C]) [expr {~0x740 & 0xFFFFFFFF}]
set r [catch {of_start_xip} e]
set FAILAT -1
case "a read that fails: refused ($e), not resumed, memaccess back at 8" [expr {$r == 1 && [lsearch $LOG resume] < 0 && [ma_ok]}]
