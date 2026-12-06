# opensoc: an open-source variant of the OpenFrame chip

A small RISC-V system for the same ChipFoundry OpenFrame user area (SKY130) as the
nanosoc design in `../openframe`, built only from open-source parts and the team's own
RTL, so that the whole design can be published. It keeps the team's sensing peripheral
(`adc_apb_wrapper_rev2`) with its SAR ADC and the same `sar_afe` analog macro, DFFRAM
memories, a synthesised boot ROM and the present design's scan chains, and replaces the
Arm processor and the Arm real-time clock:

- processor: [Hazard3](https://github.com/Wren6991/Hazard3) (RV32IMC), with its RISC-V
  debug module and JTAG transport on four pads;
- bus parts, UART and SPI controller: Hazard3's example-SoC library
  ([libfpga](https://github.com/Wren6991/libfpga));
- the RTC behind the sensing peripheral: the first digital team's RTC control of 2025
  (`agriculture_soc_main/RTC/rtc_control.v`, its own seconds counter and match), given
  today's interface by `RTC/rtc_control_v1core.v`, in place of the version that wraps a
  licensed RTC.

The sensing peripheral's state machine and wrapper are the first digital team's too
(`FSM/wrapper_control.v`, `Wrapper/adc_apb_wrapper_rev1.v`, brought up to today's
function and interfaces in place; the headers of the files say what changed). Their
firmware-visible behaviour is that of the 2026 modules, apart from the RTC's registers
(below).

This directory holds the RTL, the boot ROM, the simulations and (in `Cadence/` and
`signoff/`) the build flow. Third-party sources are fetched, not copied in.

## Parts and where they come from

| Part | Source | Licence |
|---|---|---|
| `hazard3_cpu_1port`, `hazard3_dm`, `hazard3_jtag_dtm`, `hazard3_reset_sync`, `hazard3_sync_1bit`, `hazard3_riscv_timer` | Hazard3 v1.1.1 (commit 8af99293), fetched by `fetch_hazard3.sh` into `ip/hazard3` | Apache-2.0 |
| `ahbl_splitter`, `ahbl_to_apb`, `apb_splitter`, `uart_mini`, `spi_mini` and helpers | libfpga (commit 9d50e12e, Hazard3's `example_soc/libfpga` submodule) | WTFPL-style "do what you want" |
| `CF_gpio_config` | ChipFoundry, used from `../openframe/rtl/` | Apache-2.0 |
| `DFFRAM512x32` | ChipFoundry's pre-hardened OL-DFFRAM blocks (`../openframe/fetch_dffram.sh`) | Apache-2.0 |
| `adc_apb_wrapper_rev2` (`Wrapper/adc_apb_wrapper_rev1.v`), `wrapper_control_2` (`FSM/wrapper_control.v`), `rtc_control_2` (`RTC/rtc_control_v1core.v`) with `rtc_control` (`RTC/rtc_control.v`), `fifo_apb_adc`, `sar_adc`, `sar_comp_latch`, `sarlogic`, `dummy_amux`, `dummy_pll` | the team's RTL in `agriculture_soc_main/` and `analog/` | the repository's |
| `sar_afe` | the analog team's macro, `ASIC_ours/macros/sar_afe` | the repository's |
| `openframe_project_wrapper`, `opensoc`, `opensoc_rom`, `opensoc_bootrom`, `opensoc_ram`, `opensoc_gpio`, `opensoc_scan_cfg`; boot ROM; benches | this directory | the repository's |
| scan insertion, scan-shift constraints, power plan, scan check, ATPG, sign-off scripts | the present design's flow in `../openframe` (used unchanged; see "Build flow and sign-off") | the repository's |

The port list of `openframe_project_wrapper` is ChipFoundry's OpenFrame template's
(Apache-2.0).

## Hierarchy

```
openframe_project_wrapper
  nrst_hold            64-flop reset hold
  u_scan_cfg           opensoc_scan_cfg: scan-test mode and scan pads
  u_gpio_cfg_<n>       CF_gpio_config, one per pad (pads 0, 3, 8, 11 are wired by hand)
  u_soc  opensoc
    u_rst_dbg, u_rst_dmi, u_rst_sys, u_rst_cpu   reset synchronisers
    u_dtm      hazard3_jtag_dtm        u_dm   hazard3_dm
    u_cpu      hazard3_cpu_1port
    u_ahb      ahbl_splitter -> u_rom (opensoc_rom), u_ram (opensoc_ram), u_apb_br (ahbl_to_apb)
    u_ram/u_blk0 .. u_blk3             DFFRAM512x32 macros
    u_apb      apb_splitter -> u_uart, u_timer, u_gpio, u_spi, u_sensing
    clk1hz_reg                         the RTC's 1 Hz tick
    u_sensing  adc_apb_wrapper_rev2    (Wrapper/adc_apb_wrapper_rev1.v)
      u_ctrl                           wrapper_control_2 (FSM/wrapper_control.v)
      u_fifo                           fifo_apb_adc
      u_adc/u_afe                      sar_afe macro
      u_rtc                            rtc_control_2 (RTC/rtc_control_v1core.v)
        u_core                         rtc_control (RTC/rtc_control.v)
```

## Processor configuration

RV32IMC with Zicsr and Zifencei, machine mode only, debug support (`DEBUG_SUPPORT 1`, no
hardware breakpoints), Hazard3's external interrupt controller (Xh3irq) with two
interrupts, no atomics, no bit-manipulation extensions, no PMP, no counters, sequential
multiply/divide (one bit per cycle), register file without reset, no branch predictor, no
clock gating (both clock inputs on the system clock). Reset vector `0x0000_0000`, trap
vector at reset `0x0000_0004`. The debug module has no system-bus access: the processor is
the only bus master, and the debugger reaches memory through the program buffer. JTAG
IDCODE `0x10001001` (no JEDEC manufacturer code).

## Memory map

| Address | Size | |
|---|---|---|
| `0x0000_0000` | 4 kbyte window | boot ROM (576 bytes used; the rest reads 0) |
| `0x2000_0000` | 8 kbyte | RAM: four DFFRAM512x32 blocks of 2 kbyte (`u_blk0` at the bottom). With `+define+OPENSOC_RAM_2BLK` two blocks, 4 kbyte. A read takes two cycles (one wait state), a write one |
| `0x4000_0000` | 4 kbyte | UART (libfpga `uart_mini`) |
| `0x4000_1000` | 4 kbyte | timer (`hazard3_riscv_timer`: `mtime`/`mtimecmp`, counting microseconds at 10 MHz) |
| `0x4000_2000` | 4 kbyte | GPIO (below) |
| `0x4000_3000` | 4 kbyte | SPI controller for the board's flash (libfpga `spi_mini`) |
| `0x4000_4000` | 4 kbyte | sensing peripheral (`adc_apb_wrapper_rev2`; its register map is in its source) |

Any other address, and the unused APB slots up to `0x4000_FFFF`, answers with a bus error.
Interrupts: external IRQ 0 is the sensing peripheral, IRQ 1 the UART (enable them in
Hazard3's `meiea` CSR, `0xbe0`); the timer drives `mip.mtip`.

The register maps of the UART, timer and SPI controller are those of their sources
(libfpga's `uart_regs.h`, `spi_regs.h`; the timer's source). In short: UART and SPI have
CSR `+0x0`, DIV `+0x4`, FSTAT `+0x8`, TX `+0xC`, RX `+0x10`.

### GPIO (`0x4000_2000`, `rtl/opensoc_gpio.v`)

| Offset | Register | |
|---|---|---|
| `0x000` | OUT | value driven on pins whose output is enabled |
| `0x004` | OE | 1 = output enabled |
| `0x008` | IN | pin levels, through a two-flop synchroniser (read only) |

23 bits: bits 0-4 are pads 0-4, bits 5-9 pads 7-11, bits 10-21 pads 24-35, bit 22 the LED
(pad 43, always an output, low after reset). All other bits are inputs after reset.

### RTC (`agriculture_soc_main/RTC/rtc_control_v1core.v` around `RTC/rtc_control.v`), in the sensing peripheral's window at `0x200`

The first digital team's RTC control of 2025: a seconds counter clocked by the 1 Hz tick
(`CLK1HZ`), a match register and comparator, an interrupt flag with mask and clear, and an
APB register block with the PL031's offsets. The adapter around it (`rtc_control_v1core.v`,
module `rtc_control_2`) is the control unit it was designed to be driven by: it arms the
match every `rtc_alarm_off` seconds (the sensing peripheral's register `0x224`; 0 counts as
1) and, while polling is on (`rtc_ctrl`, `0x228`), starts one conversion per alarm; it also
makes the RTC's resets and makes each of its clock-domain crossings safe (the file's header
lists them). The tick's half period in clock cycles is the sensing peripheral's
`rtc_prescale` (`0x22C`, reset 5,000,000 for 10 MHz); it must be at least 16 (a tick period
of 32 clock cycles or more).

| Address | Register | |
|---|---|---|
| `0x4000_4200` | RTCDR | the time: seconds since power-on or the last load (read only) |
| `0x4000_4204` | RTCMR | the armed alarm match: the time of the last arm + period - 1 (read only; the alarm logic owns it, writes are ignored) |
| `0x4000_4208` | RTCLR | write: load the time; the counter takes the value on the second tick after the write and counts on from there (a further write within six ticks of a load waits until that load is done). Read: the last value written |
| `0x4000_420C` | RTCCR | bit 0 counter enable: reads 1; writes cannot stop the counter |
| `0x4000_4210` | RTCIMSC | bit 0 alarm interrupt mask (set to 1 at every arm) |
| `0x4000_4214` | RTCRIS | bit 0 the raw alarm flag (read only) |
| `0x4000_4218` | RTCMIS | bit 0 the flag AND the mask (read only) |
| `0x4000_421C` | RTCICR | write 1: clear the flag (it clears within a few ticks, through the core's 1 Hz synchroniser); also drops a pending alarm without a sample |

Behaviour from the sensing peripheral's side, as with the team's 2026 RTC: the time
survives a system (APB) reset and is cleared only by the power-on reset (here: the reset
pad, power-on, FLASH_PROG; not a debugger's system reset), and counts again within three
ticks of it; the alarm matches the time of day (a load that reaches the match early brings
the alarm early; a match that does not come is served one tick late, so a sample is never
more than `rtc_alarm_off` + 1 ticks after the arm); while polling is off an alarm stays
pending and is served with one sample as soon as polling is on; a changed period re-arms
from the next tick without a sample. Every access to the region takes wait states (4
typically, under 20), never an error. Firmware: `sw/tests/opensoc.h` (`RTC_DR` ...
`RTC_ICR`); `sw/tests/sensing.c` loads the time and waits for it to land.

## Pads

| Pad | Function |
|---|---|
| 38 | clock in (the board's 10 MHz) |
| 5, 6 | UART RX (pad pull-up), TX |
| 39, 40, 41, 42 | flash CSB, CLK, IO0 (to the flash), IO1 (from the flash) |
| 36, 37 | flash IO2, IO3: driven high |
| 14 | FLASH_PROG (pad pull-down): high holds the chip in reset and passes the board's FTDI SPI lines to the flash: GPIO 3 -> 39 (CSB), 4 -> 40 (CLK), 2 -> 41 (IO0), 42 -> 1 (driven only while GPIO 3 is low) |
| 43 | LED |
| 20, 21, 22, 23 | JTAG TCK (pad pull-down), TMS (pull-up), TDI (pull-up), TDO |
| 0-4, 7-11, 24-35 | general GPIO; pads 0, 3, 8, 11 have the pad's pull-up while not driven |
| 15, 16, 17 | ADC_VREF, ADC_VINP, ADC_VINN (analog). The reference is on pad 15's `analog_io` pin (through the frame's 150 ohm) by default, or on its `analog_noesd_io` pin: `adc_vref_pin` in `Cadence/scripts/config.tcl` |
| 18, 19 | TEST, SE of the scan test (pad pull-down; see "Scan test"). Leave them low on a board |
| 12, 13 | unused (analog mode) |

## RAM timing

The DFFRAM block's library checks its address, enable and write-enable inputs (and
Di0) against the falling clock edge, and its output comes from a register loaded at the
rising edge. So `opensoc_ram` drives A0, EN0 (one flop per block) and WE0 straight from
flops loaded in the AHB address phase, and uses the block in the following cycle: a write
in its data phase with HWDATA on Di0 (no wait state), a read with one wait state, its data
on Do0 in the cycle after. HWDATA comes from the processor's pipeline flops through the
store-data forwarding multiplexer and byte replication only.

## Clocks and resets

One system clock from pad 38. TCK is asynchronous to it; the JTAG transport crosses to the
system clock inside (Hazard3's asynchronous APB bridge). The 1 Hz tick (`clk1hz_reg`, a
divider of the system clock) clocks the RTC's seconds counter, as in the present chip: a
generated clock, asynchronous to the system clock, that the RTC meets through its own
synchronisers. The ADC's divided clocks are generated clocks as in the present chip.

The system reset is the frame's master reset AND its power-on reset AND NOT FLASH_PROG,
held for 64 clock edges in the wrapper. Inside `opensoc` the debug module and the JTAG
transport are reset by the frame's power-on reset only, so the debugger stays connected
through every other reset (except the first reset after a scan test, below); the debug
module's `ndmreset` resets the processor, the bus and the peripherals (not the RTC's time),
and `hartreset` the processor. Each reset is released through a two-flop synchroniser.

## Scan test

The present design's scan chains, with its DFT set-up used unchanged
(`../openframe/Cadence/scripts/dft_setup.tcl`, run by `Cadence/scripts/dft_setup.tcl` with
this design's instance names; `../openframe/README.md` has a section on the chains). Muxed
scan, four chains on the same pads as the present chip; chain 0 (`chain_ACCEL`) is the
sensing peripheral alone, chains 1-3 the rest. The 64-flop reset hold and `u_scan_cfg` stay
out of the chains (the present design's `dft_setup.tcl` says why); synthesis adds test
points that put the ADC's divided clocks and the RTC's tick onto the test clock and hold the
asynchronous resets that logic makes (the four reset synchronisers, the debugger's resets,
the RTC's) inactive in scan mode.

| Pad | In scan mode |
|---|---|
| 18 TEST | held high through a reset: scan mode from the release of the reset on |
| 19 SE | shift enable (no effect outside scan mode) |
| 24, 25, 26, 27 | scan inputs of chains 0-3 (inputs whatever the GPIO block says) |
| 0, 7, 8, 9 | scan outputs of chains 0-3 (driven strongly) |
| 38, 20 | the test clocks: the system clock, and TCK for the JTAG transport's flops |
| 39 | the flash's select, held high: shifting cannot send the board's flash a command |
| reset pad, power-on reset | held inactive (`resetb_l`, `porb_l` high) |

Entering and leaving: `u_scan_cfg` takes TEST through a two-flop synchroniser and sets scan
mode at the release of the 64-edge reset hold, from TEST as it was about two clocks before
(so TEST has to stay high until about 63 clocks after the reset pad rises and may fall any
time after that: the scan-pad test moves the fall from clock 56 to 72); any reset with TEST
low (power-on, the reset pad, FLASH_PROG) clears it, and with TEST low every pad behaves as
without scan. ATPG's scan entry
(`../openframe/signoff/atpg/scan_entry.seq`) holds TEST high through 20 clocks of reset and
waits 100 clocks after it.

What scan mode does on this chip that it does not on the present one:
- the JTAG transport's flops (TCK) form their own clock domain in the chains, like the
  present chip's SWD port; the debug module, its reset synchronisers and the TAP are reset
  by the frame's power-on reset, which the tester holds inactive (`porb_l` in ATPG's pin
  assignment, as on the present chip);
- the debug logic after a scan test: shifting leaves its flops with whatever was shifted
  in (a halt request, `ndmreset` ...), and the usual way out of scan mode, the reset pad,
  does not reset it. So the first reset after scan mode also resets the debug module and
  the TAP (`soc_scan_seen` in `rtl/opensoc_scan_cfg.v`), and the chip boots as after a
  power-on; at every other reset the debugger stays connected as before;
- the 64-flop reset hold is out of the chains, as on the present chip, but here its last
  stage also resets some flops directly (the sensing peripheral's nPOR: the 1 Hz divider,
  `rtc_prescale`, the RTC's reset synchronisers), so u_soc's system reset is held
  inactive in scan mode in the wrapper (`soc_rst_n`), the same test point the scan
  insertion puts on every other reset made by logic; scan mode is itself cleared by the
  raw reset, so a reset with TEST low still reaches every flop;
- the ADC (`u_soc/u_sensing/u_adc`) is kept as a level of hierarchy in synthesis, so that
  the present design's ATPG can run its ADC part on it;
- the RAM blocks are not in the chains (hard macros); during shifting their enable and
  write-enable flops shift too, so the blocks are written at random (their contents after
  a scan test are garbage, as after power-up) at most once per clock each;
- the boot ROM is logic, so its table is covered by the chains like any other logic.

On a board: TEST and SE have the pad's pull-down, so a board that leaves pads 18 and 19
open always boots normally. With TEST high at reset the chip comes up in scan mode: it
still runs the boot ROM, but the ADC's clock and the RTC's tick run at the system clock,
pads 0, 7, 8 and 9 drive the chains' outputs, pads 24-27 are inputs, the flash's select
stays high (so the boot finds no image), and a debugger's resets have no effect. A reset
with TEST low ends it.

## Boot ROM (`sw/bootrom`)

At reset the ROM sets the UART to 115200 baud (from 10 MHz), prints `opensoc boot rom`,
turns the LED on, wakes the board's flash from deep power-down (`ABh`, harmless otherwise)
and reads it with the plain read command (`03h`) from address 0: a 16-byte header (magic
`0x434F534F` "OSOC", program length in bytes (4 to the RAM size of the build, 8192 or 4096,
a multiple of 4), checksum = sum of the program's 32-bit words modulo 2^32, a reserved word)
and the program, which it copies to `0x2000_0000`. If the magic, the length and the checksum
are right it prints `flash: booting` and jumps to `0x2000_0000`; otherwise it prints why
(`flash: no image`, `bad length`, `bad checksum`) and tries again: three attempts in all,
about 31 ms apart at 10 MHz (a flash still busy with its last write, or one bad read, then
costs one attempt). After the third it prints `waiting for debugger` and loops; with no
flash at all that line comes 68 ms after the reset (simulated); a debugger can halt the
processor at any time before or after. A trap before the program sets
its own trap vector prints `trap` and loops as well. The ROM uses no RAM; it is 576 bytes.
The ROM module holds two images that differ only in the largest program length accepted:
`+define+OPENSOC_RAM_2BLK` selects the one for 4 kbyte of RAM.

`sw/bootrom/mkflashimg.py program.bin image.hex` makes a flash image from a program linked
for `0x2000_0000` (`sw/tests/ram.ld` and `crt0.S` show how; the test programs keep code,
data and stack in the first RAM block and test the blocks above it).

Build (needs clang and ld.lld with the RISC-V target, for example conda-forge's `clang`,
`lld` and `llvm-tools`):

```
make -C sw/bootrom          # rebuilds bootrom.hex, bootrom_2blk.hex and rtl/opensoc_bootrom.v
make -C sw/bootrom check    # rebuilds into build/ and compares with the checked-in files
```

## Fetching, lint and simulation

```
./fetch_hazard3.sh                         # Hazard3 + libfpga into ip/hazard3
sim/run_lint.sh                            # Verilator -Wall lint of the whole design
sim/run_rtl_sim.sh <test>                  # Icarus Verilog; tests below; "all" runs them all
DEFINES=+define+OPENSOC_RAM_2BLK sim/run_rtl_sim.sh <test>   # the two-block build
```

`rtl/opensoc.f` is the file list for synthesis and simulation (paths relative to this
directory or to `$HAZARD3`, the fetched tree), `rtl/opensoc_sim.f` adds the simulation
models (DFFRAM block, `sar_afe`, the latch's standard cell). Read `opensoc.f` in its order:
some third-party files leave `` `default_nettype none `` set, and the team's files, which
rely on implicit nets, come first. Hazard3 needs SystemVerilog parsing in synthesis
(`read_hdl -sv`).

The benches (`sim/tb_opensoc.v` from the wrapper's pads, `sim/tb_rtc_control_2.v` for the
RTC alone, `sim/tb_opensoc_scan_pads.v` for the scan pads) print `TEST <name> PASS` or
`FAIL`:

| Test | What it checks |
|---|---|
| `boot` | power-on, the 64-edge reset hold, the banner on the UART pad, the LED pad high, "no image" three times with an erased flash, the debugger loop |
| `flash_none` | no flash on the board: "no image" three times, then the debugger loop |
| `flash_bad` | an image with a wrong checksum: "bad checksum" three times, then the debugger loop |
| `flash_busy` | a flash that answers nothing for its first 3 ms: the first attempt fails, the second boots the program |
| `flash_long` | an image whose header claims one word more than the RAM of the build: "bad length", three attempts, then the debugger loop |
| `ramirq` | a RAM test running from RAM while the bench forces the timer interrupt line in the address phase or the wait state of RAM reads, 100 times: the handler runs exactly once for each and the RAM test holds (RTL only, 4-block build) |
| `flash_ok` | a program loaded from the flash runs from RAM and prints |
| `memtest` | a RAM test program from the flash: word, halfword and byte accesses over blocks 1-3, store-then-load |
| `io` | a program from the flash drives two patterns on the 22 general GPIO pads (checked pad by pad), reads a pattern driven on them, and echoes characters sent to the UART receiver |
| `irq` | a program from the flash takes the machine timer interrupt, then the UART's receive interrupt on external IRQ 1 (checked through `meinext`) |
| `flashprog` | FLASH_PROG: the chip is held in reset, the flash's JEDEC ID is read through the pass-through from the FTDI's pads, the chip boots after the release |
| `jtag` | over the JTAG pads: IDCODE, DTMCS, `dmstatus`, halt, a register read, RAM words written and read back through the program buffer (first and last block), resume, then `ndmreset`: the system restarts and the debug link stays up; "reset halt" (the processor stops at the reset vector, the ROM does not run); a program written to RAM over JTAG and started by writing `dpc` and resuming |
| `sensing` | a program from the flash sets a fast RTC tick, checks the time runs and that a load (RTCLR) lands, enables polling and the sensing interrupt; RTC alarms start conversions, the samples reach the FIFO, the interrupt handler reads them and the program prints them; the armed match (RTCMR) is near the time |
| `ram` | `opensoc_ram` alone with an AHB master: every word written, then directed cases (back-to-back reads, read after write to the same word and to another block, byte and halfword writes, a write straight after a read, idle cycles) and 20,000 random pipelined transfers, all checked against a shadow copy; a read must take exactly one wait state, a write none |
| `rtc` | the RTC (`rtc_control_v1core.v` with `rtc_control.v`) alone: power-on (the time counts within three ticks), the registers of its map, alarm period, period change, offset 0, polling paused and resumed, a load landing on the second tick, the time kept through an APB reset, cleared by power-on |
| `scanpads` | the scan pads before scan insertion: with TEST low the system configuration and no effect of SE, and the reset pad leaves the debug logic alone; with TEST high scan mode at the release, the scan-out pads driven, pads 24-27 reaching the scan inputs, SE the shift enable, the flash's select high, the debug logic's reset inactive; each reset source with TEST low leaves scan mode and resets the debug logic once; TEST falling at each clock round the end of the reset hold |

The team's own benches of the sensing peripheral (`agriculture_soc_main/Wrapper`) can be
built with this RTC in place of the licensed one where they do not look inside the RTC:
`adc_apb_wrapper_rev2_tb` (11 checks) and `adc_apb_wrapper_rand_tb` (20 checks, also with the
team's assertions on the FIFO, control FSM, APB and wrapper) pass. The others refer to
signals inside the licensed version and do not build with this one.

## Gate-level simulation

`sim/run_gl_sim.sh <netlist.v> <test> [<sdf> [max|typ|min]]` runs the same bench on a
netlist with Xcelium (the bench then makes no reference into the design and drives the
supply ports and ADC_VREF): the flat netlist with supply pins of the routed design (from
`signoff/write_sim_netlist.sh`), or with `KIND=synth` Genus's netlist with supply pins.
It needs `PDK_ROOT` (the sky130A directory) for the standard-cell models. With SDF, set
`MEM_GATES=1`: the four DFFRAM blocks are then simulated as ChipFoundry's gate netlists
(OL-DFFRAM `hdl/gl`, from `DFFRAM_ROOT`, fetched by `../openframe/fetch_dffram.sh --sim`),
each annotated with the block's own SDF for the corner. The behavioural block model changes
its output with no delay at its clock pin, which the layout clocks 3 ns early (the blocks
have their own clock tree and a clock-to-output delay of several ns), so with SDF and the
model the read data races the processor's clock (setup messages on the fetch buffer's
flops, harmless there but noise); with the gate netlists it does not. A run with them at
the typical corner (flash_ok) takes about 8.5 minutes and 0.75 GB. Every flop and
latch of the design starts with a random 0 or 1 (`SEED`, default 1): without that the
cells without reset (the processor's register file, the FIFOs' data) start as X, and the
gate models' X-pessimism stops the processor in its first instructions, which the RTL and
the chip do not do.

## Known behaviour

- The debug module and the JTAG transport are reset by the power-on reset only, so debug
  state survives the reset pad and FLASH_PROG: a debugger that leaves a halt request or
  "halt on reset" set makes the chip halt after every reset-pad press until power-off or
  until a debugger clears it.
- The debug module's `hartreset` resets the processor only, not the bus (as in Hazard3's
  example SoC): a slave may finish a transfer that the reset processor no longer expects.
  Any reset during a RAM write can leave that word half-written (latch RAM); nothing relies
  on RAM contents after a reset.
- The general GPIO pads 1, 2, 4, 7, 9, 10 and 24-35, and pad 42 (the flash's IO1 while its
  select is high) are inputs without a pull after reset: floating on a bare header (input
  leakage only), as in the nanosoc chip. Pads 36/37 (the flash's IO2/IO3) are driven high
  at all times, which suits single-SPI use of the flash.
- JTAG IDCODE `0x10001001` has manufacturer field 0 (OpenOCD reports an invalid
  manufacturer but works). There are no hardware breakpoints (`BREAKPOINT_TRIGGERS 0`), so
  no breakpoints in the ROM; software breakpoints in RAM work (Zifencei is on).
- The UART runs at 114,943 baud from 10 MHz (-0.2 %).
- The RTC (the first team's, see "RTC"): a load lands on the second tick after the RTCLR
  write, not at once; RTCMR is the armed match (absolute time), read only; RTCRIS/RTCMIS
  stay set for a tick after a served alarm, and an RTCICR write clears them a few ticks
  later; every access has wait states; `rtc_prescale` must be at least 16. Its register
  map is the PL031's offsets, not the 5 Dec open RTC's (TIME/ALARM/LOAD/CTRL/STATUS/ELAPSED:
  only 0x200 and 0x208 kept their meaning, and the load is no longer immediate).
- With TEST (pad 18) high at a reset the chip is in scan mode ("Scan test").

## What is verified, and what is not

Verified in RTL simulation (Icarus Verilog 13, behavioural models of the DFFRAM block, the
`sar_afe` macro and the board's flash): the tests above. Lint: Verilator 5.054 `-Wall`
clean (waivers for third-party and team files in `sim/lint_waivers.vlt`, each with its
reason). Elaboration: Xcelium 24.09 and Genus 22.10 (`read_hdl -sv`) without errors. The
present design's scan bench (`../openframe/sim/tb_scan_gl.v`) on the RTL, before scan
insertion: its pad and reset phases pass (the shift phase needs a scan-inserted netlist).

Synthesis with scan insertion (`run_flow.sh synth`, about 7 minutes): the scan rule check
finds 14 violations before the fixes (the ADC's and the RTC's divided clocks, twelve resets
made by logic) and none after them (51 test points); 3,560 scan flops in four chains,
`chain_ACCEL` 909 (the sensing peripheral, both clock edges), `chain_TOP_1` 137 (the JTAG
transport, on TCK), `chain_TOP_2` and `chain_TOP_3` 1,257 each; 69 flops out of scan (the
64-flop reset hold and `u_scan_cfg`), 98.1 % scannable. On that netlist (floorplanned and
power-planned in Innovus, not placed): the present design's scan check
(`signoff/run_scan_check.sh`) passes, membership and shift test of every chain and the
recovery phases; the merged power plan's own checks pass (each ADC supply one connected
piece, every grid stripe, no DRC marker on an ADC supply); equivalence of the RTL and that
netlist with scan held off (`signoff/run_lec.sh`, lec1) passes; and the chip-level bench
runs `flash_ok` and `sensing` on it at gate level (`KIND=synth`, unit delay) with TEST low.

Gate level: see "Build and sign-off results" below (the routed netlist with its SDF), which
are of the design before the first team's peripheral and the scan chains came in.

Not verified: the sensing interrupt together with the UART one; a real debugger (OpenOCD) on
the JTAG port; the ADC's analog behaviour (the model makes its own input); the flash
programming flow end to end; anything on hardware. The team's four closure benches of the
sensing peripheral (sens_gap, sens_closure, sens_soak, sens_rob) do not build against the
RTC of this design: they probe signals inside the other one.

## Build flow and sign-off

`Cadence/scripts/run_flow.sh` builds the design (file-list check and ATPG cell library,
synthesis with scan insertion, place, clock tree, route, sign-off stage). The sign-off
scripts in `signoff/` run on the routed database; those that are the present design's are
called unchanged with this design's flow directory (`OF_FLOW_DIR`, set by the wrappers):

| Script here | Runs |
|---|---|
| `run_sta.sh <out>` | `../openframe/signoff/run_sta.sh`: every view (functional and scan shift, each with setup at two corners and hold at five), and the pins over their max_transition limit in every setup view |
| `run_lec.sh <out> both` | `../openframe/signoff/run_lec.sh`: RTL to synthesis to routed, scan held off (`u_scan_cfg/cfg_scan_reg` at 0) |
| `run_scan_check.sh <out>` | `../openframe/signoff/run_scan_check.sh`: chain membership against synthesis, then `../openframe/sim/tb_scan_gl.v` on the routed netlist |
| `run_atpg.sh <out>` | `../openframe/signoff/run_atpg.sh`: Modus stuck-at patterns for the whole chip and for the ADC, simulated in Xcelium with the SDF |
| `run_ir_drop_analog.sh <out>` | `../openframe/signoff/run_ir_drop_analog.sh`: the ADC's supplies |
| `run_signal_reff.sh <out>` | `../openframe/signoff/run_signal_reff.sh`: the ADC's two analog inputs, resistance from the wrapper's pin to the macro's pin, capacitance, wires and vias |
| `run_lvs.sh <stream> <out>` | `../openframe/signoff/run_lvs.sh`, with this design's expectation for the ADC reference pin |
| `write_sim_netlist.sh`, `run_io_timing.sh`, `run_stream_out.sh` | this design's (the first two run the present design's Tcl) |

The sign-off stage of the flow (the present design's `route_drc.tcl`) requires hold in ten
views (the five corners for function and for scan shift) and fails on any pin over its
max_transition limit in a setup view, after up to two repair passes (`opt_design
-post_route`), as in the present design. Those passes cannot buffer anything here (the rows
are full of fillers by then), and the optimiser repairs design rules in the slow view only,
while the RAM blocks' data outputs rise 1.27 times slower in the typical view (the blocks'
typical library against their slow one): the build of 6 Dec ended with four pins over the
limit in the typical view, on two of block 0's outputs. So this design's `cts_setup.tcl`
and `route_setup.tcl` give the optimiser a 25 % margin on max_transition and max
capacitance (`opt_drv_margin 0.25`: it aims at 1.125 ns, the check stays at 1.5 ns), which
makes the clock-tree and route stages buffer those outputs.

The ADC's analog inputs (pads 16 and 17 to the macro's vinp and vinn) are drawn in the power
plan as fixed 5 um wires on met2, met3 and met4 (the present design's `adc_inputs.tcl`,
through `Cadence/scripts/adc_inputs.tcl`), and the router leaves them alone; routed as
ordinary signals in the build of 6 Dec they were 0.14 um wires of 802 and 1,244 ohm.

The ADC reference pin: `set adc_vref_pin esd` in `Cadence/scripts/config.tcl` puts the
macro's reference on pad 15's `analog_io[15]` (through the frame's 150 ohm series
resistor; the pin of the signed-off layouts), `noesd` on `analog_noesd_io[15]` (straight to
the pad). The power plan, the IR-drop analysis and the benches follow it; changing it is a
change of a build input, so the whole build and sign-off are due again.

## Build and sign-off results (6 Dec 2026)

(Of the design before the first team's peripheral, the scan chains and the merged power
plan; the next build repeats all of it.)

The build of the commit that changed the LED pad's hookup (`Cadence/scripts/run_flow.sh`, all
inputs committed; about 25 minutes), and the checks run on it. 14,252 cells and five macros
(four RAM blocks, the ADC).

| Check | Result |
|---|---|
| The flow's sign-off stage (Innovus) | DRC 0, antenna 0; set-up +0.386 ns at the slow corner with a 50 ns clock; hold +0.051 ns, worst of five views |
| Static timing, 2 set-up and 5 hold views (`signoff/run_sta.sh`) | no failing endpoint in any view. The hold figure is a removal check (a reset synchroniser's release); recovery has 11.7 ns at the slow corner |
| TCK / system-clock crossing, which the constraints leave untimed (asynchronous clock groups) | timed as a what-if with the bound Hazard3's own constraints use (one period of the capturing clock, latency left out): 47.8 ns of 50 left from TCK to the system clock, 98.1 ns of 100 the other way |
| Pins (`signoff/run_io_timing.sh`) | TMS and TDI need 4.3 ns and 3.9 ns before the TCK edge and nothing after it; TDO is valid 6.8 ns after its edge. Against the system clock: inputs 2.0 ns before the edge and held 4.6 ns after it at most; outputs valid within 14.1 ns |
| Pegasus DRC on the stream-out | nothing at the top level; only the results inside standard cells (li.5, licon.8a) and at the RAM blocks' boundary that the present chip's layouts also have |
| LVS (Pegasus) | match, 154 cells; the ADC macro's supplies on vccd2, vssd2 and pad 15 as intended; the 88 groups of tied pad-control pins as in the netlist |
| IR drop | core 4.6 mV worst against a 90 mV limit; the ADC's supply routes 4.9, 2.5 and 10.7 ohm from pad to macro, as in the present chip's layouts (same macro, place and hookup) |
| Equivalence (Conformal) | RTL against the synthesis netlist (3,871 points) and the synthesis netlist against the routed one: pass |
| ChipFoundry's container precheck 1.4.0 | all 14 checks pass (their LVS and the output-enable check included; that check has 17 warnings: the four pull-up pads, the unused, analog and reserved pads, the two flash pins held high) |
| Fill and density (the Cadence fill deck, `../Cadence/signoff/run_fill.sh`) | every windowed rule passes after fill; over the whole wrapper met1 reaches 32.4 % and met3 30.1 % against 33 %, as on the present chip's layouts (the frame adds its own metal; ChipFoundry fills the whole chip themselves) |
| RTL simulation | all 15 tests pass |
| Gate level, routed netlist with its SDF, behavioural RAM model (`sim/run_gl_sim.sh`) | 23 runs pass: the twelve chip-level tests at the slow corner, five at the fast one, six with other initial states |
| The same with the RAM blocks as gate netlists with their own SDF (`MEM_GATES=1`) | flash boot at the slow corner passes with no timing-check message after 10 ns; the remaining runs of this set (three corners) had not finished when this was written |

On the timing-check messages of the gate-level runs: with the behavioural RAM model the runs
that execute from RAM print set-up or hold messages on the processor's fetch buffer
(thousands at the fast corner). The clock tree brings the clock to the RAM blocks 3 ns early,
to allow for the blocks' own clock tree; the model has no clock-to-output delay, so its read
data moves just before the processor's clock, during the read's wait state, when the bus is
not sampled. With the gate netlists and their SDF the messages after time zero are gone.

An earlier build of the same design failed one check of the container precheck: the
output-enable check stops on logic connected to the input of an output-only pad, and the
GPIO block read the LED pad's input. The wrapper was changed (bit 22 reads back the value
driven) and everything above is from the build after that change.
