# openocd_openframe.tcl -- OpenOCD procedures for bringing up the OpenFrame chip over SWD, including a chip whose
# memories do not work (../BOARD.md, "A chip whose memories do not work"; ./README.md has the probe set-up).
#
#   openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; halt; of_memscreen; shutdown"
#
# Needs OpenOCD 0.12 or later (read_memory / write_memory) and a 3.3 V SWD probe on J10.21 (SWDCK) and J10.20
# (SWDIO, the probe pulls it up), ground J10.28, at 1 MHz or slower. Run only in plain Tcl against a stand-in for
# OpenOCD's memory commands (README.md): NOT in OpenOCD, not with a probe, and the SWD path is not simulated (the same
# register accesses over the host link were simulated at gate level).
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
#   of_start_romless image.bin   start a program without the boot ROM: load at 0x20000000, REMAP 0, SP and PC from
#                                the image's first two words, resume
#   of_start_xip                 start the program that stands in the flash to be run from there (mkflashimg.py
#                                --xip): the flash read block's hand-over on, header checked, SP and PC from the
#                                program's first two words, resume. Needs no memory block (a chip with the block)

transport select swd
adapter speed 1000
swd newdap chip cpu -enable
dap create chip.dap -chain-position chip.cpu
target create chip.cpu cortex_m -dap chip.dap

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

# one march element over a block: for each word (up or down) read and compare with r (unless r is ""), then write w
proc of_march_el {base n dir r w} {
    set bad 0
    set words [expr {$n / 4}]
    for {set k 0} {$k < $words} {incr k} {
        set i [expr {$dir eq "up" ? $k : $words - 1 - $k}]
        set a [expr {$base + 4 * $i}]
        if {$r ne ""} { if {[of_rd $a] != $r} { incr bad } }
        if {$w ne ""} { of_wr $a $w }
    }
    return $bad
}

proc of_screen_block {name base n} {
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
    for {set i 0} {$i < $words} {incr i} { if {[lindex $back $i] != [lindex $data $i]} { incr bad } }
    foreach p {0x55555555 0xAAAAAAAA} {
        write_memory $base 32 [lrepeat $words $p]
        foreach v [read_memory $base 32 $words] { if {$v != $p} { incr bad } }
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
proc of_adc_wait_idle {} {
    global OF_SENS
    for {set n 0} {$n < 1000} {incr n} { if {([of_rd [expr {$OF_SENS + 0x004}]] & 0x0C) == 0} { return 0 } }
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
    sleep 1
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
proc of_start_romless {image} {
    halt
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
    halt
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
    resume
}
