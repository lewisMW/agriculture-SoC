###-----------------------------------------------------------------------------
### NanoSoC over JTAG: Vivado Hardware Manager driver for the Zybo Z7-10 target
###
### The zybo_z7_10 bitstream has a JTAG-to-AXI master where a Zynq PS would
### be, on the AXI bus of the NanoSoC debug socket. This file drives that
### master from Vivado's Tcl, so the PC talks to the SoC over the board's
### USB-JTAG cable alone:
###   - axi_stream_io at 0x43C0_0000 is the ADP debug link (uartlite-shaped:
###     RX 0x0, TX 0x4, STAT 0x8, CTRL 0xC);
###   - ADP (SoC Labs debug protocol) is an AHB master inside the SoC, so it
###     reads and writes anything the Cortex-M0 can see (the sensing
###     peripheral at 0x6000_0000, the SRAM at 0x2000_0000) with no firmware;
###   - the same byte stream carries the SoC's stdout.
###
### ADP commands: A <addr> set address, R read word (addr++), W <data> write
### word (addr++), U <count> binary upload, C <ctrl> system control
### (C 0x200 then C 0x201 releases the core), ESC enters monitor mode,
### EOT (0x04) leaves it.
###
### Interactive, in the Vivado Tcl Console (or `vivado -mode tcl`):
###     source nanosoc_jtag.tcl
###     nj::connect nanosoc_design.bit       ;# program the PL (omit to reuse it)
###     nj::status                           ;# sensing status register
###     nj::rtc_time                         ;# RTC seconds, twice, 2 s apart
###     nj::run_test firmware/sensing_regmap_test.bin
###     nj::run_suite firmware                 ;# every .bin there, then a table
###     nj::run_suite firmware {rtc_time_test fifo_drain_test}
###
### Batch, one command per Vivado run (exit code 0 PASSED, 2 FAILED, 3 no verdict):
###     vivado -mode batch -nojournal -nolog -source nanosoc_jtag.tcl -tclargs \
###         -bit nanosoc_design.bit run firmware/sensing_regmap_test.bin
###     vivado -mode batch -nojournal -nolog -source nanosoc_jtag.tcl -tclargs status
###   commands: run <image> [timeout_s] [idle_s] | suite <dir> [test ...] |
###             status | time | trigger |
###             drain | peek <off> | poke <off> <val> | prescale [val]
###   -bit reprograms the PL first, which also resets the SoC (as does BTN0).
###-----------------------------------------------------------------------------

namespace eval nj {
    variable ADP_BASE   0x43C00000
    variable SENS_BASE  0x60000000
    variable IRAM_BASE  0x20000000
    # IMEM is 16 KB (IMEM_RAM_ADDR_W 14). The parking code (nj::park) and its
    # mailbox sit in the last 64 bytes, so images must stay below PARK_OFF.
    variable PARK_OFF   0x3FC0
    variable MBOX_OFF   0x3FF0
    # Cortex-M0 parking code, assembled with arm-none-eabi-as (Thumb):
    #   ldr r0,[pc,#16]   ; r0 = &mailbox
    # 1:ldr r1,[r0]       ; wait until the host writes the mailbox
    #   cmp r1,#0
    #   beq 1b
    #   movs r2,#0
    #   str r2,[r0]       ; clear it again
    #   ldr r1,[r2]       ; SP from the vector table at 0 (remapped IMEM)
    #   mov sp,r1
    #   ldr r1,[r2,#4]    ; reset vector of the uploaded image
    #   bx r1
    #   .word IMEM+MBOX_OFF
    variable PARK_CODE  {0x68014804 0xD0FC2900 0x60022200 0x468D6811 0x47086851 0x20003FF0}
    # sysctrl RESETINFO (write 1 to clear); bit 0 records a SYSRESETREQ
    variable RESETINFO  0x4001F010
    variable RX_FIFO    0x0
    variable TX_FIFO    0x4
    variable STAT_REG   0x8
    variable CTRL_REG   0xC
    variable RX_VALID   0x1
    variable TX_FULL    0x8
    variable axi        ""
    # Wait for the single-byte TX register to drain before every Nth byte of
    # an upload (1 = every byte, always safe). The SoC drains a byte in well
    # under a microsecond and a JTAG transaction takes milliseconds, so 16
    # roughly halves upload time; the upload is read back and checked either way.
    variable TX_CHECK_EVERY 1

    # Sensing peripheral offsets (sensing_ip.h)
    variable STATUS       0x004
    variable MEAS_LO      0x00C
    variable TRIGGER      0x108
    variable IRQ_ENABLE   0x118
    variable RTC_DR       0x200
    variable RTC_LR       0x208
    variable FIFO_CLEAR   0x220
    variable ALARM_OFFSET 0x224
    variable RTC_CTRL     0x228
    variable RTC_PRESCALE 0x22C
}

# ------------------------------------------------------------- connection
proc nj::connect {{bitfile ""}} {
    variable axi
    # current_hw_server only warns (it does not raise) when no server is
    # connected, so test for a server with get_hw_servers instead.
    catch {open_hw_manager}
    if {[get_hw_servers -quiet] eq ""} {
        puts "nj: starting hw_server"
        connect_hw_server -allow_non_jtag
    }
    if {[get_hw_devices -quiet xc7z010*] eq ""} {
        set targets [get_hw_targets -quiet]
        puts "nj: JTAG targets seen: [expr {$targets eq "" ? "none" : $targets}]"
        if {$targets ne "" && [catch {open_hw_target [lindex $targets 0]} err]} {
            puts "nj: open_hw_target failed: $err"
        }
    }
    set dev [lindex [get_hw_devices -quiet xc7z010*] 0]
    if {$dev eq ""} {
        error "no xc7z010 on the JTAG chain (devices seen: [get_hw_devices -quiet]): is the board on and its PROG/UART USB connected?"
    }
    current_hw_device $dev
    if {$bitfile ne ""} {
        puts "nj: programming $dev with $bitfile"
        set_property PROGRAM.FILE [file normalize $bitfile] $dev
        set ::nj::last_bitfile [file normalize $bitfile]   ;# for run_suite's recovery
        set_property PROBES.FILE {} $dev
        program_hw_devices $dev
        after 100 ;# power-on reset in the wrapper: 2.6 ms
    }
    refresh_hw_device $dev
    set axi [lindex [get_hw_axis -quiet] 0]
    if {$axi eq ""} {
        error "no JTAG-to-AXI master found: is the zybo_z7_10 NanoSoC bitstream loaded?"
    }
    reset_hw_axi $axi
    nj::make_txns
    nj::wr $::nj::ADP_BASE+$::nj::CTRL_REG 0    ;# no flush, no interrupt
    after 200
    puts "nj: connected via $axi"
}

# The transactions used per byte are created once and re-run: creating a
# transaction costs far more than running one.
proc nj::make_txns {} {
    variable axi
    variable ADP_BASE
    create_hw_axi_txn -force nj_rd_stat $axi -type read \
        -address [format %08X [expr {$ADP_BASE + $::nj::STAT_REG}]] -len 1
    create_hw_axi_txn -force nj_rd_rx $axi -type read \
        -address [format %08X [expr {$ADP_BASE + $::nj::RX_FIFO}]] -len 1
    for {set b 0} {$b < 256} {incr b} {
        create_hw_axi_txn -force [format nj_tx_%02X $b] $axi -type write \
            -address [format %08X [expr {$ADP_BASE + $::nj::TX_FIFO}]] \
            -data [format %08X $b] -len 1
    }
}

# --------------------------------------------------------------- AXI access
proc nj::txn_value {txn} {
    scan [lindex [get_property DATA [get_hw_axi_txns $txn]] 0] %x v
    return $v
}

proc nj::rd {addr} {
    variable axi
    create_hw_axi_txn -force nj_rd $axi -type read \
        -address [format %08X [expr $addr]] -len 1
    run_hw_axi -quiet nj_rd
    return [nj::txn_value nj_rd]
}

proc nj::wr {addr data} {
    variable axi
    create_hw_axi_txn -force nj_wr $axi -type write \
        -address [format %08X [expr $addr]] \
        -data [format %08X [expr {$data & 0xFFFFFFFF}]] -len 1
    run_hw_axi -quiet nj_wr
}

proc nj::stat {} {
    run_hw_axi -quiet nj_rd_stat
    return [nj::txn_value nj_rd_stat]
}

# ---------------------------------------------------------- the byte stream
# The TX register holds a single byte, so wait for it to drain before each write
proc nj::put_byte {b {timeout_ms 1000}} {
    set deadline [expr {[clock milliseconds] + $timeout_ms}]
    while {[nj::stat] & $::nj::TX_FULL} {
        if {[clock milliseconds] > $deadline} {
            error "ADP TX stuck full: is the SoC out of reset (LD1 on)?"
        }
    }
    run_hw_axi -quiet [format nj_tx_%02X [expr {$b & 0xFF}]]
}

proc nj::put {s} {
    foreach ch [split $s ""] {
        scan $ch %c b
        nj::put_byte $b
    }
}

# Read up to `length` chars; returns after `timeout_ms` of silence, or as soon
# as the buffer ends with the ADP prompt (newline then "]") when `prompt` is set
proc nj::get {{length 4096} {timeout_ms 1000} {prompt 0}} {
    set buf ""
    set deadline [expr {[clock milliseconds] + $timeout_ms}]
    while {[string length $buf] < $length} {
        if {[nj::stat] & $::nj::RX_VALID} {
            run_hw_axi -quiet nj_rd_rx
            append buf [format %c [expr {[nj::txn_value nj_rd_rx] & 0xFF}]]
            if {$prompt && [string match "*\n\]" $buf]} break
            set deadline [expr {[clock milliseconds] + $timeout_ms}]
        } elseif {[clock milliseconds] > $deadline} {
            break
        }
    }
    return $buf
}

# ------------------------------------------------------------------ ADP
# EOT first: ESC is only the entry character in stdio mode. Inside monitor
# mode it would start a bogus command that swallows the next line (an "A"
# would be lost and the following R/W hit the old address). In stdio mode the
# EOT just goes to the SoC's stdin, which the tests never read.
proc nj::monitor_enter {} {
    nj::put_byte 0x04
    nj::get 4096 100
    nj::put_byte 0x1B
    return [nj::get 256 500 1]
}
proc nj::monitor_exit {}  { nj::put_byte 0x04 }

proc nj::cmd {line {timeout_ms 1000}} {
    nj::put "$line\n"
    return [nj::get 512 $timeout_ms 1]
}

# ADP sizes an access by the number of hex digits in the parameter (1-2 byte,
# 3-4 halfword, 5+ word), so reads and writes always send 8 digits. The reply
# is "<cmd> 0x<data>", with "!" in place of the space when the bus access
# errored.
namespace eval nj { variable debug 0 }  ;# 1: print every ADP reply

proc nj::adp_reply {cmd reply what} {
    if {$::nj::debug} { puts "nj: ADP [list $cmd] -> [list $reply]" }
    if {![regexp "${cmd}(\[ !\])0\[xX\](\[0-9a-fA-F\]+)" $reply -> sep hex]} {
        error "no '$cmd' reply from ADP for $what: [list $reply]"
    }
    if {$sep eq "!"} {
        error "AHB bus error on $what (ADP reply [list $reply])"
    }
    scan $hex %x v
    return $v
}

proc nj::read_word {addr} {
    set a [format "0x%08X" [expr $addr]]
    nj::adp_reply A [nj::cmd "A $a"] "address $a"
    return [nj::adp_reply R [nj::cmd "R 0x00000001"] "read of $a"]
}

proc nj::write_word {addr value} {
    set a [format "0x%08X" [expr $addr]]
    nj::adp_reply A [nj::cmd "A $a"] "address $a"
    nj::adp_reply W [nj::cmd [format "W 0x%08X" [expr {$value & 0xFFFFFFFF}]]] "write of $a"
}

# Firmware image bytes from a .bin, or a .hex in either form: objcopy's
# Verilog hex (the gcc testcode build: '@addr' lines, 16 bytes a line) or one
# byte a line
proc nj::load_image {path} {
    if {[string tolower [file extension $path]] ne ".hex"} {
        set f [open $path rb]
        set data [read $f]
        close $f
        binary scan $data cu* bytes
        return $bytes
    }
    set mem [dict create]
    set addr 0
    set f [open $path r]
    while {[gets $f line] >= 0} {
        set line [string trim $line]
        if {$line eq ""} continue
        if {[string index $line 0] eq "@"} {
            scan [string range $line 1 end] %x addr
            continue
        }
        foreach tok $line {
            scan $tok %x v
            dict set mem $addr $v
            incr addr
        }
    }
    close $f
    set addrs [lsort -integer [dict keys $mem]]
    set bytes {}
    for {set a [lindex $addrs 0]} {$a <= [lindex $addrs end]} {incr a} {
        lappend bytes [expr {[dict exists $mem $a] ? [dict get $mem $a] : 0}]
    }
    return $bytes
}

proc nj::upload {path {base ""}} {
    if {$base eq ""} { set base $::nj::IRAM_BASE }
    set bytes [nj::load_image $path]
    set n [llength $bytes]
    if {$base == $::nj::IRAM_BASE && $n > $::nj::PARK_OFF} {
        error "image is $n bytes: overlaps the parking loop at IMEM +$::nj::PARK_OFF"
    }
    puts [format "nj: uploading %d bytes to 0x%08X" $n $base]
    nj::adp_reply A [nj::cmd [format "A 0x%08X" $base]] "upload address"
    nj::put [format "U 0x%X\n" $n]
    nj::get 64 500    ;# the echo, before the raw bytes
    set t0 [clock milliseconds]
    set i 0
    foreach b $bytes {
        if {$i % $::nj::TX_CHECK_EVERY == 0} {
            nj::put_byte $b
        } else {
            run_hw_axi -quiet [format nj_tx_%02X $b]
        }
        incr i
        if {$i % 1024 == 0} {
            puts [format "  %d / %d  (%.1f s)" $i $n [expr {([clock milliseconds] - $t0) / 1000.0}]]
        }
    }
    puts [format "nj: upload done in %.1f s" [expr {([clock milliseconds] - $t0) / 1000.0}]]
    set reply [nj::get 256 500]
    nj::verify_upload $bytes $base
    return $reply
}

# Read back the first and last whole words of an upload
proc nj::verify_upload {bytes base} {
    set n [llength $bytes]
    set last [expr {($n / 4 - 1) * 4}]
    foreach off [lsort -unique -integer [list 0 $last]] {
        if {$off < 0} continue
        set want 0
        for {set k 3} {$k >= 0} {incr k -1} {
            set want [expr {($want << 8) | [lindex $bytes [expr {$off + $k}]]}]
        }
        set got [nj::read_word [expr {$base + $off}]]
        if {$got != $want} {
            error [format "upload check failed at 0x%08X: read 0x%08X, expected 0x%08X (bytes dropped? set nj::TX_CHECK_EVERY 1)" \
                [expr {$base + $off}] $got $want]
        }
    }
    puts "nj: upload read back OK"
}

# ADP "C 0x2nn" sets bits nn of ADP's GPO byte; bit 0 is the system reset
# request. Setting it resets the SoC, ADP included (on hardware the bit clears
# itself and ADP comes back in stdio mode, so no "C" reply or prompt follows).
# The bootloader then prints its banner, remaps IMEM to 0 and runs the image,
# so everything after the command is SoC output for nj::stream to collect.
proc nj::start_core {} {
    nj::put "C 0x201\n"
}

# Restart the image already in IMEM (reset pulse, then stream the output),
# without uploading it again
proc nj::rerun {{seconds 120} {idle_s 10}} {
    nj::monitor_enter
    puts "\[adp \] releasing core"
    nj::start_core
    return [nj::report [nj::stream $seconds $idle_s]]
}

# Same rule as run_all_tests.sh applies to the socsim uart2.log: any "FAIL"
# fails; otherwise one of the tests' pass lines passes; else no verdict ("")
proc nj::verdict {out} {
    regsub -all {<(.)>} $out {\1} out   ;# in case any output arrived framed
    if {[string first FAIL $out] >= 0} { return FAILED }
    if {[regexp {Test Passed!|: PASS|\*\* TEST PASSED \*\*} $out]} { return PASSED }
    return ""
}

proc nj::report {out} {
    switch -- [nj::verdict $out] {
        PASSED  { puts "RESULT: PASSED"; return 0 }
        FAILED  { puts "RESULT: FAILED"; return 2 }
        default { puts "RESULT: no verdict (timeout or silent test)"; return 3 }
    }
}

# Relay SoC stdout; stop at a pass line (a failing test runs on, so all its
# FAIL lines are shown), after `idle_s` of silence, or at
# `seconds`. Returns the captured text.
proc nj::stream {{seconds 120} {idle_s 10}} {
    set buf ""
    set end      [expr {[clock milliseconds] + int($seconds * 1000)}]
    set deadline [expr {[clock milliseconds] + int($idle_s * 1000)}]
    while {[clock milliseconds] < $end} {
        if {[nj::stat] & $::nj::RX_VALID} {
            run_hw_axi -quiet nj_rd_rx
            set ch [format %c [expr {[nj::txn_value nj_rd_rx] & 0xFF}]]
            append buf $ch
            puts -nonewline $ch
            flush stdout
            set deadline [expr {[clock milliseconds] + int($idle_s * 1000)}]
            if {$ch eq "\n" && [nj::verdict $buf] eq "PASSED"} {
                set tail [nj::get 4096 1000]
                append buf $tail
                puts -nonewline $tail
                break
            }
        } elseif {[clock milliseconds] > $deadline} {
            break
        }
    }
    puts ""
    return $buf
}

# Stop the CPU running the previous image before a new one is uploaded over
# it. Otherwise the CPU executes the new bytes as they land: usually it just
# faults, but an image with its own reset (fault_recovery_test's HardFault
# handler resets the SoC) then reboots the SoC, ADP included, in a loop, and
# every later ADP command is lost. So: put the parking code past the end of
# any image, point the IMEM reset vector at it, reset, and let the bootloader
# start it. The CPU then waits on the mailbox (nj::release_core). Retried,
# since a resetting image can kick ADP out of monitor mode part-way. Leaves
# ADP in monitor mode.
#
# Autonomous polling is paused while the CPU is parked (rtc_ctrl = 0). The
# peripheral is not reset again before the test starts, and an upload takes a
# minute or more: at the reset period (a sample every 5 s) the FIFO would fill
# and set the sample-dropped flag (STATUS[4]), which only the next trigger
# that finds room clears, so the test would start with a stale drop.
proc nj::park {} {
    variable IRAM_BASE
    variable PARK_OFF
    variable MBOX_OFF
    variable PARK_CODE
    set code [expr {$IRAM_BASE + $PARK_OFF}]
    set vec  [expr {$code | 1}]
    for {set try 1} {$try <= 5} {incr try} {
        nj::get 4096 200          ;# whatever the old image printed
        nj::monitor_enter
        if {![catch {
            set a $code
            foreach w $PARK_CODE { nj::write_word $a $w; incr a 4 }
            nj::write_word [expr {$IRAM_BASE + $MBOX_OFF}] 0
            nj::write_word $IRAM_BASE 0x30000400                  ;# SP (DMEM)
            nj::write_word [expr {$IRAM_BASE + 4}] $vec           ;# reset vector
        } err]} {
            nj::put "C 0x201\n"  ;# reset: bootloader banner, remap, then the code
            nj::get 4096 1000
            nj::monitor_enter
            if {![catch {nj::read_word [expr {$IRAM_BASE + 4}]} v] && $v == $vec} {
                nj::write_word [expr {$::nj::SENS_BASE + 0x228}] 0   ;# rtc_ctrl: pause polling
                return
            }
            set err "reset vector did not stick"
        }
        puts "nj: park attempt $try: $err"
        catch {nj::monitor_exit}
        after 500
    }
    error "could not park the CPU: try nj::connect <bitfile> to reprogram"
}

# Start the image uploaded under a parked CPU, without a reset: resume
# autonomous polling (rtc_ctrl back to its reset value 1) and empty the FIFO
# (a sample for an alarm that fell due during the pause lands at once, before
# the clear), clear RESETINFO (so the image sees a clean boot; the parking
# reset set bit 0), then write the mailbox. The parking code loads SP and PC
# from the image's vector table. Then leave monitor mode so the output arrives
# raw.
proc nj::release_core {} {
    nj::write_word [expr {$::nj::SENS_BASE + 0x228}] 1   ;# rtc_ctrl: polling on
    nj::write_word [expr {$::nj::SENS_BASE + 0x220}] 1   ;# fifo_clear
    nj::write_word $::nj::RESETINFO 0x7
    nj::adp_reply A [nj::cmd [format "A 0x%08X" [expr {$::nj::IRAM_BASE + $::nj::MBOX_OFF}]]] "mailbox address"
    nj::put "W 0x00000001\n"
    nj::monitor_exit
}

# One firmware test: optional reprogram (resets the SoC), upload, run.
# Returns 0 PASSED, 2 FAILED, 3 no verdict.
proc nj::run_test {image {bitfile ""} {seconds 120} {idle_s 10}} {
    if {$bitfile ne ""} { nj::connect $bitfile }
    set banner [nj::get 512 1000]
    if {$banner ne ""} { puts "\[boot\] $banner" }
    puts "\[adp \] monitor: [nj::monitor_enter]"
    nj::park
    puts "\[adp \] CPU parked"
    nj::upload $image
    puts "\[adp \] releasing core"
    nj::release_core
    puts "---- SoC output ---------------------------------------------"
    set out [nj::stream $seconds $idle_s]
    set ::nj::last_out $out
    puts "-------------------------------------------------------------"
    return [nj::report $out]
}

# Several firmware tests in a row: each image is uploaded and run as by
# nj::run_test (the reset pulse that starts each one also resets the sensing
# peripheral), its SoC output saved to <dir>/logs/<test>.log, and a PASS/FAIL
# table printed and saved to <dir>/logs/suite_<time>.txt. An error in one
# test (upload check, JTAG) is recorded and the suite carries on.
#   dir      the firmware folder build_firmware.sh wrote
#   names    test names (no .bin) to run, in order; "" = every *.bin in dir
#   bitfile  reprogram the PL before each test (slower, fully clean); "" = no
# Returns the number of tests that did not pass.
proc nj::run_suite {dir {names ""} {bitfile ""} {seconds 120} {idle_s 10}} {
    set dir [file normalize $dir]
    if {$names eq ""} {
        foreach f [lsort [glob -nocomplain -directory $dir *.bin]] {
            lappend names [file rootname [file tail $f]]
        }
    }
    if {[llength $names] == 0} { error "no .bin files in $dir" }
    set logdir [file join $dir logs]
    file mkdir $logdir
    set t_suite [clock seconds]
    set rows {}
    set n 0
    foreach name $names {
        incr n
        set image [file join $dir $name.bin]
        puts [format "\n==== \[%d/%d\] %s ====" $n [llength $names] $name]
        set ::nj::last_out ""
        set t0 [clock seconds]
        if {![file exists $image]} {
            set res MISSING; set note "no $image"
        } elseif {[catch {nj::run_test $image $bitfile $seconds $idle_s} rc]} {
            set res ERROR; set note [lindex [split $rc \n] 0]
            puts "nj: $name: $rc"
            # Leave ADP in a known state for the next test: reprogram with the
            # bitstream last loaded (a wedged debug link does not recover from
            # a reconnect alone), or just reconnect if none is known.
            catch {nj::monitor_exit}
            set rb $bitfile
            if {$rb eq "" && [info exists ::nj::last_bitfile]} { set rb $::nj::last_bitfile }
            if {$rb ne ""} { puts "nj: reprogramming to recover the debug link" }
            catch {nj::connect $rb}
        } else {
            set res [lindex {PASS ? FAIL "NO VERDICT"} $rc]
            set note ""
            foreach line [split $::nj::last_out \n] {
                if {[regexp {FAIL|Test Passed!|: PASS|\*\* TEST PASSED \*\*} $line]} {
                    set note [string trim $line]; break
                }
            }
        }
        set dt [expr {[clock seconds] - $t0}]
        set f [open [file join $logdir $name.log] w]
        puts $f "# $name: $res ($dt s)  [clock format $t0]"
        puts $f $::nj::last_out
        close $f
        lappend rows [list $name $res $dt $note]
    }
    set fails 0
    set table [format "\n%-26s %-10s %6s  %s" TEST RESULT TIME NOTE]
    foreach r $rows {
        lassign $r name res dt note
        if {$res ne "PASS"} { incr fails }
        append table [format "\n%-26s %-10s %5ds  %s" $name $res $dt $note]
    }
    append table [format "\n\n%d/%d passed in %d s; logs in %s" \
        [expr {[llength $rows] - $fails}] [llength $rows] \
        [expr {[clock seconds] - $t_suite}] $logdir]
    puts $table
    set f [open [file join $logdir [clock format $t_suite -format suite_%Y%m%d_%H%M%S.txt]] w]
    puts $f $table
    close $f
    return $fails
}

# ------------------------------------------------ sensing peripheral helpers
proc nj::srd {off}     { return [nj::read_word [expr {$::nj::SENS_BASE + $off}]] }
proc nj::swr {off val} { nj::write_word [expr {$::nj::SENS_BASE + $off}] $val }

proc nj::status {} {
    nj::monitor_enter
    set v [nj::srd $::nj::STATUS]
    nj::monitor_exit
    set fifo [expr {$v & 3}]
    set names {EMPTY "READY (has samples)" FULL ?}
    puts [format "status = 0x%08X" $v]
    puts [format "  \[1:0\] FIFO       : %d (%s)" $fifo [lindex $names $fifo]]
    puts [format "  \[3:2\] ADC        : %d (%s)" [expr {($v >> 2) & 3}] \
        [expr {(($v >> 2) & 3) == 1 ? "converting" : "idle"}]]
    puts [format "  \[4\]   drop flag  : %d" [expr {($v >> 4) & 1}]]
    puts [format "  \[5\]   RTC intr   : %d" [expr {($v >> 5) & 1}]]
    puts [format "  \[6\]   ADC timeout: %d" [expr {($v >> 6) & 1}]]
    return $v
}

# An ADP read over JTAG takes around a second, so the RTC is compared against
# the PC's clock between the two reads rather than against the `after` delay.
proc nj::rtc_time {{seconds 10}} {
    nj::monitor_enter
    set t0 [nj::srd $::nj::RTC_DR]
    set ms0 [clock milliseconds]
    after [expr {$seconds * 1000}]
    set t1 [nj::srd $::nj::RTC_DR]
    set ms1 [clock milliseconds]
    set ps [nj::srd $::nj::RTC_PRESCALE]
    nj::monitor_exit
    set wall [expr {($ms1 - $ms0) / 1000.0}]
    set dt [expr {$t1 - $t0}]
    puts [format "RTCDR = %d s, then %d s: RTC +%d s in %.1f s of PC time; rtc_prescale = %d" \
        $t0 $t1 $dt $wall $ps]
    if {$dt == 0} {
        puts "WARNING: RTC not advancing: check rtc_prescale (12500000 expected) and LD0/LD1"
    } elseif {abs($dt - $wall) > 1.5} {
        puts [format "WARNING: RTC runs at %.2fx real time: rtc_prescale should be 12500000 for 25 MHz" \
            [expr {$dt / $wall}]]
    } else {
        puts "RTC rate OK (1 Hz within the 1 s read granularity)"
    }
}

proc nj::trigger {} {
    nj::monitor_enter
    nj::swr $::nj::TRIGGER 1
    after 100
    nj::monitor_exit
    nj::status
}

proc nj::drain {{max 64}} {
    nj::monitor_enter
    set n 0
    while {([nj::srd $::nj::STATUS] & 3) != 0 && $n < $max} {
        # the whole word: one byte lane a converter (four in the taped-out configuration)
        puts [format "sample\[%d\] = 0x%08X" $n [expr {[nj::srd $::nj::MEAS_LO] & 0xFFFFFFFF}]]
        incr n
    }
    nj::monitor_exit
    puts "$n sample(s) drained"
}

proc nj::peek {off} {
    nj::monitor_enter
    set v [nj::srd $off]
    nj::monitor_exit
    puts [format "\[0x%08X\] = 0x%08X" [expr {$::nj::SENS_BASE + $off}] $v]
    return $v
}

proc nj::poke {off val} {
    nj::monitor_enter
    nj::swr $off $val
    nj::monitor_exit
    puts [format "\[0x%08X\] <= 0x%08X" [expr {$::nj::SENS_BASE + $off}] $val]
}

proc nj::prescale {{val ""}} {
    if {$val ne ""} { nj::poke $::nj::RTC_PRESCALE $val }
    return [nj::peek $::nj::RTC_PRESCALE]
}

# ------------------------------------------------------- batch entry point
# -tclargs [-bit <file>] <command> [args...]
#   run <image> [timeout_s] [idle_s]   suite <dir> [test ...]   status   time   trigger   drain
#   peek <off>   poke <off> <val>   prescale [val]
proc nj::main {argv} {
    set bit ""
    if {[lindex $argv 0] eq "-bit"} {
        set bit [lindex $argv 1]
        set argv [lrange $argv 2 end]
    }
    set cmd  [lindex $argv 0]
    set args [lrange $argv 1 end]
    nj::connect $bit
    if {$cmd eq "run"} {
        set image [lindex $args 0]
        set secs  [expr {[llength $args] > 1 ? [lindex $args 1] : 120}]
        set idle  [expr {[llength $args] > 2 ? [lindex $args 2] : 10}]
        return [nj::run_test $image "" $secs $idle]
    }
    if {$cmd eq "suite"} {
        return [expr {[nj::run_suite [lindex $args 0] [lrange $args 1 end]] ? 2 : 0}]
    }
    switch -- $cmd {
        status   { nj::status }
        time     { nj::rtc_time }
        trigger  { nj::trigger }
        drain    { nj::drain }
        peek     { nj::peek [lindex $args 0] }
        poke     { nj::poke [lindex $args 0] [lindex $args 1] }
        prescale { nj::prescale [lindex $args 0] }
        ""       { }
        default  { error "unknown command '$cmd'" }
    }
    return 0
}

if {[info exists argv] && [llength $argv] > 0} {
    set rc [nj::main $argv]
    exit $rc
}
