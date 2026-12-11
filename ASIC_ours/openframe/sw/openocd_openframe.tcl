# openocd_openframe.tcl -- OpenOCD procedures for bringing up the OpenFrame chip over SWD, including a chip whose
# memories do not work (../BOARD.md, "A chip whose memories do not work"; ./README.md has the probe set-up).
#
#   openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; halt; of_memscreen; shutdown"
#
# Needs OpenOCD 0.12 or later (read_memory / write_memory) and a 3.3 V SWD probe on J10.21 (SWDCK) and J10.20
# (SWDIO, the probe pulls it up), ground J10.28, at 1 MHz or slower. A CMSIS-DAP or J-Link probe; an ST-Link only
# with interface/stlink-dap.cfg (dapdirect_swd), not interface/stlink.cfg (hla) (OpenOCD parses the file with each;
# no probe has been tried). Run in OpenOCD 0.12.0 against build
# 17m's routed netlist in simulation (unit delay; OpenOCD's remote_bitbang adapter with SWD, 11 Dec): connect, halt,
# memory, of_start_romless, of_screen_block on the data memory (and its stuck-bit control), of_adc_inst_reset, step,
# breakpoints, watchpoint, reset halt; with the board's flash model (11 Dec, second check): of_start_xip as of commit
# 752c70d1 (1 MHz) with of_logger_xip in the flash, from a booting chip and from the ROM's HardFault handler with every
# data-memory flop at 0, of_start_romless with of_logger_expram_sim on that chip, and of_start_xip with the memaccess
# setting at 4 MHz on a healthy chip (this form and its first form); its failure paths against stand-ins only. NOT
# with a probe on silicon.
#
# Hardware breakpoints: the processor's breakpoint unit matches only addresses below 0x20000000, i.e. the boot ROM
# (0x10000000) and the instruction memory at its address-0 alias (REMAP 0; openframe.ld links there). Code run at
# 0x20000000, from the expansion RAMs or from the flash at 0x70000000 cannot take a hardware breakpoint: use a soft
# breakpoint (bp addr 2, without hw) in RAM; none is possible in the flash (single step still works).
#
#   of_memscreen                 march test (March C-) plus address and checkerboard passes over the five memory
#                                blocks; prints one line a block and returns the number of bad blocks
#   of_adc_quiet                 polling off, ADC idle, FIFO cleared
#   of_adc_convert               one manual trigger; returns the sample word (converter i in [8i+7:8i])
#   of_adc_calibrate mask        calibrate the converters in mask (their pair's inputs held equal!); returns 0x134
#   of_adc_override i a b        give converter i the trim codes a (trima pin) and b (trimb pin)
#   of_adc_inst_reset mask [base] reset the converters in mask: polling off, adc_inst_rst HELD 1 ms (a converter
#                                takes it only on an ADC clock edge: >= 52 us), 0; returns {0x130 0x134} read while
#                                held (31 / 0 in each lane reset); then recalibrate or restore (BOARD.md C4, F4)
#   of_adc_drain                 read the FIFO until it is empty; returns the samples
#   of_start_romless image.bin   start a program without the boot ROM: reset halt (the ROM runs no instruction), load
#                                at 0x20000000, REMAP 0, SP and PC from the image's first two words, resume
#   of_start_xip                 start the program that stands in the flash to be run from there (mkflashimg.py
#                                --xip): reset halt (as of_start_romless), the flash read block's hand-over on,
#                                header checked, SP and PC from the
#                                program's first two words, resume. Needs no memory block (a chip with the block)

if {[catch {transport select swd}]} {
    # an ST-Link through interface/stlink-dap.cfg has no plain SWD transport
    transport select dapdirect_swd
}
adapter speed 1000
swd newdap chip cpu -enable
dap create chip.dap -chain-position chip.cpu
target create chip.cpu cortex_m -dap chip.dap
# The only system reset the chip takes from a probe is the processor's SYSRESETREQ (it resets the system, not the
# debug port); RESET is not on the probe header and the port is off while it is held (no connect-under-reset).
# ARMv6-M has no VECTRESET: without this line every reset prints a warning and falls back to SYSRESETREQ anyway.
chip.cpu cortex_m reset_config sysresetreq

set OF_SENS 0x60000000

proc of_rd {a} { return [lindex [read_memory $a 32 1] 0] }
proc of_wr {a v} { write_memory $a 32 [list $v] }

# ------------------------------------------------------------------------------------------- memories
# The expansion memories' size: 2 kbyte each on a chip built with config.tcl's of_expram_2k 1 (the default here),
# 512 bytes on one built without it: give -c "set OF_EXPRAM_SIZE 0x200" before -f for such a chip (each region
# repeats its memory, so a 2 kbyte screen of a 512 byte memory fails its address pass).
if {![info exists OF_EXPRAM_SIZE]} { set OF_EXPRAM_SIZE 0x800 }
proc of_blocks {} {
    global OF_EXPRAM_SIZE
    return [list {imem_lo 0x20000000 0x800} {imem_hi 0x20000800 0x800} {dmem 0x30000000 0x400} \
            [list expram_l 0x80000000 $OF_EXPRAM_SIZE] [list expram_h 0x90000000 $OF_EXPRAM_SIZE]]
}

# the first 8 mismatches of a block are printed: address, expected, read, and the bits that differ
set OF_NMISS 0
proc of_miss {a e v} {
    global OF_NMISS
    if {[incr OF_NMISS] <= 8} {
        echo [format "  mismatch at 0x%08x: expected 0x%08x read 0x%08x (bits 0x%08x)" $a $e $v [expr {($e ^ $v) & 0xFFFFFFFF}]]
    }
}

# one march element over a block: for each word (up or down) read and compare with r (unless r is ""), then write w
proc of_march_el {base n dir r w} {
    set bad 0
    set words [expr {$n / 4}]
    for {set k 0} {$k < $words} {incr k} {
        set i [expr {$dir eq "up" ? $k : $words - 1 - $k}]
        set a [expr {$base + 4 * $i}]
        if {$r ne ""} { set v [of_rd $a]; if {$v != $r} { incr bad; of_miss $a $r $v } }
        if {$w ne ""} { of_wr $a $w }
    }
    return $bad
}

proc of_screen_block {name base n} {
    global OF_NMISS
    set OF_NMISS 0
    set z 0x00000000; set o 0xFFFFFFFF
    set bad 0
    incr bad [of_march_el $base $n up   ""  $z]
    incr bad [of_march_el $base $n up   $z  $o]
    incr bad [of_march_el $base $n up   $o  $z]
    incr bad [of_march_el $base $n down $z  $o]
    incr bad [of_march_el $base $n down $o  $z]
    incr bad [of_march_el $base $n up   $z  ""]
    # each word its own address (address decoding), then a checkerboard (neighbouring bits)
    set words [expr {$n / 4}]
    set data {}
    for {set i 0} {$i < $words} {incr i} { lappend data [expr {$base + 4 * $i}] }
    write_memory $base 32 $data
    set back [read_memory $base 32 $words]
    for {set i 0} {$i < $words} {incr i} {
        if {[lindex $back $i] != [lindex $data $i]} { incr bad; of_miss [lindex $data $i] [lindex $data $i] [lindex $back $i] }
    }
    foreach p {0x55555555 0xAAAAAAAA} {
        write_memory $base 32 [lrepeat $words $p]
        set i 0
        foreach v [read_memory $base 32 $words] {
            if {$v != $p} { incr bad; of_miss [expr {$base + 4 * $i}] $p $v }
            incr i
        }
    }
    echo [format "memscreen %-9s 0x%08x %5d bytes: %s" $name $base $n [expr {$bad ? "BAD ($bad mismatches)" : "ok"}]]
    return [expr {$bad != 0}]
}

proc of_memscreen {} {
    halt
    set nbad 0
    foreach b [of_blocks] { incr nbad [of_screen_block {*}$b] }
    echo "memscreen: $nbad of 5 blocks bad (the program in the instruction memory is overwritten: load it again)"
    return $nbad
}

# ------------------------------------------------------------------------------------------- converters
# Status [3:2] reads 0 while a trigger's second conversion (with adc_cal: a second calibration) still runs (README,
# "The ADC idle"): after it, wait the longest run's bound, 82 x s + 4 x c PCLK cycles = 2.2 ms at the largest
# dividers (255), before 0x130 / 0x134 are read or adc_cal, the dividers or adc_inst_en are written.
proc of_adc_wait_idle {} {
    global OF_SENS
    for {set n 0} {$n < 1000} {incr n} { if {([of_rd [expr {$OF_SENS + 0x004}]] & 0x0C) == 0} { sleep 3; return 0 } }
    echo "ADC busy"; return -1
}

proc of_adc_quiet {} {
    global OF_SENS
    of_wr [expr {$OF_SENS + 0x228}] 0
    of_adc_wait_idle
    of_wr [expr {$OF_SENS + 0x220}] 1
}

proc of_adc_convert {} {
    global OF_SENS
    of_wr [expr {$OF_SENS + 0x108}] 1
    for {set n 0} {$n < 1000} {incr n} {
        if {([of_rd [expr {$OF_SENS + 0x004}]] & 0x03) != 0} {
            set s [of_rd [expr {$OF_SENS + 0x00C}]]
            of_adc_wait_idle
            return $s
        }
    }
    echo "no sample"; return -1
}

proc of_adc_calibrate {mask} {
    global OF_SENS
    of_wr [expr {$OF_SENS + 0x10C}] $mask
    of_adc_convert
    of_wr [expr {$OF_SENS + 0x10C}] 0
    of_adc_convert
    return [of_rd [expr {$OF_SENS + 0x134}]]
}

proc of_adc_override {i a b} {
    global OF_SENS
    set sh [expr {8 * $i}]
    set m [expr {~(0x1F << $sh) & 0xFFFFFFFF}]
    of_wr [expr {$OF_SENS + 0x138}] [expr {([of_rd [expr {$OF_SENS + 0x138}]] & $m) | (($a & 0x1F) << $sh)}]
    of_wr [expr {$OF_SENS + 0x13C}] [expr {([of_rd [expr {$OF_SENS + 0x13C}]] & $m) | (($b & 0x1F) << $sh)}]
    of_wr [expr {$OF_SENS + 0x140}] [expr {[of_rd [expr {$OF_SENS + 0x140}]] | (1 << $i)}]
}

proc of_adc_inst_reset {mask {base ""}} {
    global OF_SENS
    if {$base eq ""} { set base $OF_SENS }
    of_wr [expr {$base + 0x228}] 0
    for {set n 0} {$n < 1000} {incr n} { if {([of_rd [expr {$base + 0x004}]] & 0x0C) == 0} { break } }
    sleep 3
    of_wr [expr {$base + 0x124}] $mask
    sleep 1
    set held [list [of_rd [expr {$base + 0x130}]] [of_rd [expr {$base + 0x134}]]]
    of_wr [expr {$base + 0x124}] 0
    sleep 1
    return $held
}

proc of_adc_drain {} {
    global OF_SENS
    set out {}
    while {([of_rd [expr {$OF_SENS + 0x004}]] & 0x03) != 0} { lappend out [of_rd [expr {$OF_SENS + 0x00C}]] }
    return $out
}

# ------------------------------------------------------------------------------------------- start without the ROM
# A system reset with the reset-vector catch first (reset halt: SYSRESETREQ, DEMCR.VC_CORERESET; the debug port
# survives it): the processor then starts the image as from reset. A plain halt is NOT enough: on a chip whose data
# memory is dead the ROM ends in its HardFault handler, and an image started from there runs with HardFault still
# active, so no interrupt is ever taken (a WFI never wakes) and its first SVC or fault locks the processor up
# (simulated on 17m's netlist with OpenOCD, 11 Dec). verify_image prints "Error: No working memory available" (this
# file gives the target no work area, so that it works with every memory dead): it then reads the memory back
# instead, and only a "verify failed" or "contents differ" line means a mismatch.
proc of_start_romless {image} {
    reset halt
    load_image $image 0x20000000 bin
    verify_image $image 0x20000000 bin
    of_wr 0x4001F000 0
    set sp [of_rd 0x20000000]
    set pc [expr {[of_rd 0x20000004] & ~1}]
    reg msp $sp
    reg pc $pc
    reg xPSR 0x01000000
    resume
}

# ----------------------------------------------------------------------- start the program that runs from the flash
# The flash read block (../rtl/of_xip_flash.v, the chip's OF_HARDEN_XIP): 0x58495001 to 0x78000000 hands the flash's
# pads to it, and the flash is then memory at 0x70000000. The program stands at flash 0x2010 behind its header at
# 0x2000 (mkflashimg.py --xip, flashprog.py --xip). This is what the boot ROM does where it cannot start a program
# from the instruction memory; the ROM also checks the program's CRC-32, which this does not (read the flash back
# with flashprog.py --verify). REMAP is written 1 first, so that address 0 is the boot ROM, whose vectors stop in a
# loop (if the register does not take the write, address 0 stays the instruction memory: the same for a program
# that takes no exception). Such a program uses no interrupts.
proc of_start_xip {} {
    reset halt
    # The flash reads below go slowly: a read through the block after a jump waits about 130 clock cycles (13 us at
    # 10 MHz), long enough for the debug port to answer WAIT. With OpenOCD 0.12.0's bit-banging SWD driver (it writes
    # ABORT to clear the sticky flags, then repeats the read) the repeated read returned 0 with no error: on 17m's
    # netlist in simulation (remote_bitbang, 4 MHz SWCLK) the header read as 0x00000000 and the procedure stopped. 255
    # idle clocks after each access let the block answer first (up to about 15 MHz SWCLK at a 10 MHz clock). OpenOCD's
    # CMSIS-DAP driver ignores the setting: keep such a probe at the 1 MHz set above, at which no WAIT came. The
    # setting goes back to 8, the value OpenOCD's cortex_m target sets when it examines the processor, on every way out.
    chip.dap memaccess 255
    set r [catch {of_xip_handover} e]
    chip.dap memaccess 8
    if {$r} { error $e }
    resume
}
# of_start_xip's checks and hand-over, without the resume (the processor halted, REMAP and the block as below)
proc of_xip_handover {} {
    of_wr 0x4001F000 1
    of_wr 0x78000000 0x58495001
    if {[of_rd 0x78000000] != 1} {
        error "0x78000000 does not read 1: no flash read block (a chip built without OF_HARDEN_XIP)"
    }
    # A first read that is thrown away: if a program left the flash in its power-down, the block's own wake-up
    # command is followed too closely by its first read command, which the flash then does not hear (and nothing
    # read in sequence after it either). The header's address is not the next word, so reading it starts a new
    # command, long after the flash's 3 us wake-up time on any probe.
    of_rd 0x70000000
    set magic [of_rd 0x70002000]
    set n [of_rd 0x70002004]
    if {$magic != 0x5049584E || [of_rd 0x7000200C] != (~$n & 0xFFFFFFFF) || $n < 8 || ($n & 3) != 0} {
        of_wr 0x78000000 0x58495000
        error [format "no program to run from the flash: header 0x%08x, length 0x%08x at flash 0x2000" $magic $n]
    }
    reg msp [of_rd 0x70002010]
    reg pc [expr {[of_rd 0x70002014] & ~1}]
    reg xPSR 0x01000000
}
