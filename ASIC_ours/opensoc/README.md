# opensoc: an open-source variant of the OpenFrame chip

A small RISC-V system for the same ChipFoundry OpenFrame user area (SKY130) as the
nanosoc design in `../openframe`, built only from open-source parts and the team's own
RTL, so that the whole design can be published. It keeps the team's sensing peripheral
(`adc_apb_wrapper_rev2`) with its SAR ADC and the same `sar_afe` analog macro, DFFRAM
memories and a synthesised boot ROM, and replaces the Arm processor and the Arm real-time
clock:

- processor: [Hazard3](https://github.com/Wren6991/Hazard3) (RV32IMC), with its RISC-V
  debug module and JTAG transport on four pads;
- bus parts, UART and SPI controller: Hazard3's example-SoC library
  ([libfpga](https://github.com/Wren6991/libfpga));
- the RTC behind the sensing peripheral: a new `rtc_control_2` (this directory), built on
  the team's own counter-and-match logic, in place of the version that wraps a licensed RTC.

This directory holds the RTL, the boot ROM, the simulations and (in `Cadence/` and
`signoff/`) the build flow. Third-party sources are fetched, not copied in.

## Parts and where they come from

| Part | Source | Licence |
|---|---|---|
| `hazard3_cpu_1port`, `hazard3_dm`, `hazard3_jtag_dtm`, `hazard3_reset_sync`, `hazard3_sync_1bit`, `hazard3_riscv_timer` | Hazard3 v1.1.1 (commit 8af99293), fetched by `fetch_hazard3.sh` into `ip/hazard3` | Apache-2.0 |
| `ahbl_splitter`, `ahbl_to_apb`, `apb_splitter`, `uart_mini`, `spi_mini` and helpers | libfpga (commit 9d50e12e, Hazard3's `example_soc/libfpga` submodule) | WTFPL-style "do what you want" |
| `CF_gpio_config` | ChipFoundry, used from `../openframe/rtl/` | Apache-2.0 |
| `DFFRAM512x32` | ChipFoundry's pre-hardened OL-DFFRAM blocks (`../openframe/fetch_dffram.sh`) | Apache-2.0 |
| `adc_apb_wrapper_rev2`, `wrapper_control_2`, `fifo_apb_adc`, `sar_adc`, `sar_comp_latch`, `sarlogic`, `dummy_amux`, `dummy_pll` | the team's RTL in `agriculture_soc_main/` and `analog/`, unchanged | the repository's |
| `sar_afe` | the analog team's macro, `ASIC_ours/macros/sar_afe` | the repository's |
| `openframe_project_wrapper`, `opensoc`, `opensoc_rom`, `opensoc_bootrom`, `opensoc_ram`, `opensoc_gpio`, `rtc_control_2`; boot ROM; benches | this directory | the repository's |

The port list of `openframe_project_wrapper` is ChipFoundry's OpenFrame template's
(Apache-2.0).

## Hierarchy

```
openframe_project_wrapper
  nrst_hold            64-flop reset hold
  u_gpio_cfg_<n>       CF_gpio_config, one per pad (pads 0, 3, 8, 11 are wired by hand)
  u_soc  opensoc
    u_rst_dbg, u_rst_dmi, u_rst_sys, u_rst_cpu   reset synchronisers
    u_dtm      hazard3_jtag_dtm        u_dm   hazard3_dm
    u_cpu      hazard3_cpu_1port
    u_ahb      ahbl_splitter -> u_rom (opensoc_rom), u_ram (opensoc_ram), u_apb_br (ahbl_to_apb)
    u_ram/u_blk0 .. u_blk3             DFFRAM512x32 macros
    u_apb      apb_splitter -> u_uart, u_timer, u_gpio, u_spi, u_sensing
    clk1hz_reg                         the RTC's 1 Hz tick
    u_sensing  adc_apb_wrapper_rev2
      u_adc/u_afe                      sar_afe macro
      u_rtc                            rtc_control_2 (open version)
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

### RTC (`rtl/rtc_control_2.v`), in the sensing peripheral's window at `0x200`

The time is a seconds counter advanced by the 1 Hz tick; the alarm fires every
`rtc_alarm_off` seconds (the sensing peripheral's register `0x224`) and, while polling is
on (`rtc_ctrl`, `0x228`), starts one conversion. The tick's half period in clock cycles
is the sensing peripheral's `rtc_prescale` (`0x22C`, reset 5,000,000 for 10 MHz).

| Address | Register | |
|---|---|---|
| `0x4000_4200` | TIME | seconds since power-on or the last LOAD (read only) |
| `0x4000_4204` | ALARM | the armed alarm period in seconds (`rtc_alarm_off`, 0 counts as 1) |
| `0x4000_4208` | LOAD | write: set the time; read: the time |
| `0x4000_420C` | CTRL | reads 1 (the counter always runs); writes are ignored |
| `0x4000_4210` | STATUS | bit 0 alarm pending, bit 1 polling enabled |
| `0x4000_4214` | ELAPSED | seconds since the alarm was armed |

Behaviour, the same as the team's version from the sensing peripheral's side: the time
survives a system (APB) reset and is cleared only by the power-on reset (here: the reset
pad, power-on, FLASH_PROG; not a debugger's system reset); a pending alarm is serviced
with one sample as soon as polling is on; a changed period re-arms from the change. All
of it runs on the system clock; the tick is sampled through a two-flop synchroniser. The
alarm counts ticks since it was armed rather than matching the time of day, so setting
the time cannot skip or delay an alarm.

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
| 15, 16, 17 | ADC_VREF, ADC_VINP, ADC_VINN (analog) |
| 18, 19 | reserved: inputs with pull-down |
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
system clock inside (Hazard3's asynchronous APB bridge). The 1 Hz tick is a flop of the
system clock domain that the RTC samples through a synchroniser, not a clock.

The system reset is the frame's master reset AND its power-on reset AND NOT FLASH_PROG,
held for 64 clock edges in the wrapper. Inside `opensoc` the debug module and the JTAG
transport are reset by the frame's power-on reset only, so the debugger stays connected
through every other reset; the debug module's `ndmreset` resets the processor, the bus and
the peripherals (not the RTC's time), and `hartreset` the processor. Each reset is released
through a two-flop synchroniser.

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
RTC alone) print `TEST <name> PASS` or `FAIL`:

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
| `sensing` | a program from the flash sets a fast RTC tick, checks the time runs and LOAD, enables polling and the sensing interrupt; RTC alarms start conversions, the samples reach the FIFO, the interrupt handler reads them and the program prints them |
| `ram` | `opensoc_ram` alone with an AHB master: every word written, then directed cases (back-to-back reads, read after write to the same word and to another block, byte and halfword writes, a write straight after a read, idle cycles) and 20,000 random pipelined transfers, all checked against a shadow copy; a read must take exactly one wait state, a write none |
| `rtc` | `rtc_control_2` alone: power-on, registers, alarm period, period change, offset 0, polling paused and resumed, LOAD, the time kept through an APB reset, cleared by power-on |

The team's own benches of the sensing peripheral (`agriculture_soc_main/Wrapper`) can be
built with this `rtc_control_2` in place of the licensed one where they do not look inside
the RTC: `adc_apb_wrapper_rev2_tb` (11 checks) and `adc_apb_wrapper_rand_tb` (20 checks, also
with the team's assertions on the FIFO, control FSM, APB and wrapper) pass. The others refer
to signals inside the licensed version and do not build with this one.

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

## What is verified, and what is not

Verified in RTL simulation (Icarus Verilog 13, behavioural models of the DFFRAM block, the
`sar_afe` macro and the board's flash): the tests above. Lint: Verilator 5.054 `-Wall`
clean (waivers for unchanged third-party and team files in `sim/lint_waivers.vlt`, each
with its reason). Elaboration: Xcelium 24.09 and Genus 22.10 (`read_hdl -sv`) without
errors.

Gate level: see "Build and sign-off results" below (the routed netlist with its SDF).

Not verified: the sensing interrupt together with the UART one; a real debugger (OpenOCD) on
the JTAG port; the ADC's analog behaviour (the model makes its own input); the flash
programming flow end to end; anything on hardware. The team's four closure benches of the
sensing peripheral (sens_gap, sens_closure, sens_soak, sens_rob) do not build against the
RTC of this design: they probe signals inside the other one.

## Build and sign-off results (6 Dec 2026)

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
