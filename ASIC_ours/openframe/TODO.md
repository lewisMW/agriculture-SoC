# To do before tape-out

Open items found while putting nanosoc in the OpenFrame wrapper and checking it
(`README.md` has the background for each). Recorded 17 Nov 2026, worked
through on 20 Nov and again on 28 Nov after the red-team review and the rebuild
(README, "Red-team review, fixes and rebuild"). Tick an item when it is settled,
or delete it with a line in the commit message saying why. A ticked item says in
one line what settled it.

## After the review and the rebuild (28 Nov)

The layout of 19 and 20 Nov is superseded. The results that count are those of
the build of 28 Nov (README, "Result" under "Red-team review, fixes and
rebuild").

- [x] **Rebuild with everything on main and run the whole sign-off again.**
      Done on 28 Nov with the peripheral's RTL fixes (#145, #146), a power plan
      for the ADC's supplies that builds, the macro without `vdd`, and the fixes
      from the review: Innovus, Pegasus DRC and LVS, gate-level simulation and
      ChipFoundry's native decks. Not yet on it: ChipFoundry's container
      precheck (see "Submission").
- [x] **The ADC macro's `vdd` pin.** Gone: the macro has `vdda`, `vssa` and
      `vref`, on the frame's `vccd2`, `vssd2` and pad 15.
- [x] **The two open items in the ADC's control logic** (ADC-CAL, ADC-CLKC):
      fixed in `sarlogic` (calibration counts its seven steps; `clkc` is a
      plain gate). The peripheral's benches pass with no bug excused, and
      calibration converges onto mid-scale from both sides in mixed-signal runs
      of the macro's schematic and extracted netlists.
- [ ] **Confirm the clock constraint of 50 ns** (it was 30 ns). With the memory
      blocks' clocks advanced, 40 ns does not fit; the board's clock is 100 ns.
      `Cadence/inputs/constraints.sdc` has the reasoning.
- [ ] **Ask ChipFoundry about fill over the ADC macro.** The macro carries
      fill-block shapes (datatype 98) over its capacitor arrays. The open PDK
      their tools ship may not honour them; if it does, the density window
      there may fail, and they do not waive density. Ask which PDK version
      their fill step uses, or try a submission early.
- [ ] **SWDIO has no pull-up** (left out on purpose: its pad would change drive
      mode at every turn-round of every debug session, which no simulation
      here covers). The probe has to supply one. Decide whether that stays.
- [ ] **Scan chain.** `Cadence/scripts/dft_setup.tcl` stops in Genus (DFT-320
      at `define_scan_chain`), so `DFT` is 0 in `config.tcl`. A scan chain
      changes the netlist and puts test functions on some pads.
- [ ] **The comparator wrapper's schematic and layout no longer match** on main
      since #138 (LVS mismatch for `comparator`). The chip's macro instantiates
      `comparator_core` directly and is not affected; the cell should be put
      right by its owners.
- [ ] **One switch transistor (`MM4` in `bootstrap_sw`) can see about 3.5 V**
      across its oxide while sampling, even for a legal input. For the analog
      team to judge.
- [x] The switch on the `bootstrap-sw` branch after its commit of 24 Nov
      (086c4aa): the same geometry as the switch of 15 Nov that the macro has
      (flat XOR 0 um2 on every layer). That commit moved the cell into
      `sar_adc` and added extracted views.

## Decisions that change the chip

These change the layout, so they come before the final sign-off run.

- [x] **Program storage.** The boot ROM now copies the program from the
      development board's SPI flash, and the flash can be written from the
      board's USB port with the FLASH_PROG strap high (README, "Booting from
      the board's flash"). Port bits P1[8..11] are on GPIO 39-42.
- [x] **Sensing interrupt.** `adc_apb_wrapper_rev2` has `irq_enable` (0x118) and
      an interrupt output on `EXP_IRQ[0]`, the processor's interrupt 11:
      "FIFO holds a sample" and "FIFO full". `sensing_irq_test`.
- [x] **ADC supply.** The frame's `vccd2` and `vssd2` since 28 Nov (`vdda1` is
      a 3.3 V rail in ChipFoundry's documents). The board's wiring for it is in
      the README's pad map and has to be confirmed on the board in hand.
- [x] **Reset value of the RTC prescaler:** 5,000,000, 1 Hz from the board's
      10 MHz oscillator. The boot ROM's UART2 divider is for 10 MHz too.
- [x] **Reset values of the ADC dividers:** `adc_clkdiv` 4 and `adc_samplediv`
      8, from the mixed-signal runs (README, "Mixed-signal runs with the clock
      registers"): a sampling phase of 480 ns at 33 MHz and 1.6 us at 10 MHz.
      The sensor's source impedance is still to come; firmware can lengthen
      the sampling phase to 51 us at 10 MHz.
- [x] **RTC power-on reset.** `PORESETn` reaches the sensing subsystem; the RTC,
      its tick divider and `rtc_prescale` are reset by it alone, so the time is
      kept through a system reset. `rtc_warm_reset_test`.
- [ ] **A 32.768 kHz input for the RTC tick** (optional; GPIO 12, 13 and 22 are
      spare). Only worth it if the system clock will change at run time. It can
      be sampled by the system clock and used as the prescaler's count enable,
      which avoids a second clock domain.

## The ADC macro

- [x] **The team's current cells in the macro** (20 Nov): the capacitor array
      of #135 and the resized sampling switch of the `bootstrap-sw` branch. The
      macro's outline and pins are the same, so the routed layout is kept.
- [x] `MR_capm.SP.2` in `sar_afe__bootstrap_sw`: a via stack narrowed from 3 x 2
      to 2 x 2 cuts, made again on the resized switch. ChipFoundry's FEOL deck
      has no violation on the chip.
- [x] The solid met2 plate in `sar_afe__carray_8b`: gone with the new array,
      whose shield is not one plane. The largest solid met2 square is 4.8 um.
- [ ] **#135 still has the earlier switch** in `sar_adc/bootstrap_sw`, though
      its last commit says the resized one was pulled in. The resized switch is
      in `sar_adc` on this branch (with the via-stack change); #135 should take
      it from here or from `bootstrap-sw`.
- [x] **#135's own top level, `sar`:** the chip's macro is now the same in its
      supplies (comparator on `vdda`, its own `vssa`), since 28 Nov.
- [ ] The switch's extracted views in `sar_adc` (`av_extracted`,
      `bsw_extracted`) predate the resize.
- [ ] **The comparator trim's capacitor is 1.00 fF, not 1.25 fF.** The unit
      `sarcta__C0` is plain metal fingers; every netlist so far, the extracted
      one included, had it as an ideal 1.25 fF. Extracted from the layout it is
      1.00 fF (ratios 8.02 : 3.99 : 2.00 : 1 : 1), so a trim step is 2.8 mV and
      the range 36 mV where the schematic says 4.0 mV and 49 mV. Decide whether
      the schematic value or the layout changes (README, "The comparator
      trim's capacitor").
- [ ] Trim bits 0 and 1 are one unit each, so the 32 trim codes give 17 levels.
      Intended?
- [ ] The reference reaches the macro through an `analog_io` pad, which has a
      150 ohm series resistor; `analog_noesd_io` is the direct path. Decide
      which the reference should use.
- [ ] **+1.4 % gain in the extracted macro** (+1.5 % before the supply change,
      +2.2 % before the new array), at the reset setting. The extraction has 0.14 pF between each capacitor
      array's top plate and `vss` and `vref` (0.20 pF before), which accounts
      for it. (The "+3 % on back-to-back conversions" open since October was
      this plus 1.4 % of the previous sample carried over by a 240 ns sampling
      phase; the sampling phase is now 480 ns or more by default. The resized
      switch leaves that carry-over as it was.)

## Checks not yet run

- [x] **Mixed-signal (AMS) flow with the clock-register RTL**, at 30 ns and at
      the board's 100 ns: the codes are within 1 LSB with the schematic macro
      and 2 LSB with the extracted one at every setting with 400 ns or more of
      sampling. The same on the rebuilt macro (20 Nov).
- [ ] **Mixed-signal flow, the rest:** the team's test suite on the extracted
      macro; a source with real impedance; mismatch and noise. Corners were
      run on the schematic macro on 28 Nov for the input common mode (next
      item).
- [ ] **The input common mode must be 0.7 V or above** (slow, cold silicon;
      typical works from 0.55 V). A single-ended sensor goes on VINP with VINN
      held at about 1.2 V; with VINN at ground the codes are wrong. This is a
      property of the comparator, to be stated wherever the chip's use is
      described. Not measured on the extracted macro.
- [ ] **The harness for the mixed-signal runs is not all in the repository:**
      the switch that gives the bench the board's 100 ns clock
      (`TB_CLK_HALF_NS` in the testbench's clock generator) and the test
      `ams_clk_test` are local files. Without the switch the bench clocks the
      chip at 10 ns and the results mean nothing.
- [x] **IR drop.** Static, Innovus early rail analysis: 4.4 mV on vccd1 and
      4.2 mV on vssd1 at 41.5 mW, twice that with every current doubled, against
      a 90 mV limit; largest wire current 6 % of the technology's DC limit
      (`signoff/run_ir_drop.sh`). Not covered: inside the macros, dynamic drop,
      RMS and peak current limits.
- [ ] **IR drop on the ADC's supplies** has not been analysed: `vssd2` reaches
      the macro over about 5 mm of strap (about 10 ohm by hand), `vccd2` over
      3 mm (about 4 ohm). The macro draws little; the figure to check is the
      ground bounce at the comparator's decision.
- [ ] **A directed test of back-to-back writes at the stack's words** in the
      data memory, on the netlist with the memories as gates, at every corner.
      The memory test and the flash boot pass there at slow, typical and fast;
      this would aim at the paths that failed hold in the 19 Nov layout.
- [ ] **Power.** 41.5 mW at 33.33 MHz, typical (the 19 Nov layout; not measured
      again at the 50 ns constraint): 18 mW of logic and 24 mW of
      memory, whose latch arrays clock a gate per byte every cycle. The memory
      blocks' libraries carry no power data, so the tools report 18 mW. Not
      measured at 10 MHz or with the clock gated.
- [x] **Process antennas in the pad-ring flow.** It has the OpenFrame flow's
      antenna settings; a full run went from 86 violations after routing to
      none with the diodes.
- [ ] **Timing to the outside.** The input and output delays in the constraints
      are nominal. README, "Timing at the pins", has what the layout does.
- [x] **Instruction memory's write path.** The boot ROM writes the whole program
      through it in the gate-level simulations with the memories as gates
      (`FLASH=boot`).
- [ ] **The DFFRAM compiler's blocks** (the 10 kbyte builds) have not been
      simulated as gates, and carry unrepaired antenna violations of their own
      (61 to 295 nets a block). Only matters if that option is taken up.
- [ ] **Transistor level** (optional). One 512 byte block (300,000
      transistors) runs 16 clock cycles in Spectre X in about 80 s and reads
      back correctly; scaled to the whole chip that is about a minute a cycle.
      Schematic level only, no wire parasitics.
- [ ] **On hardware:** nothing here has been. The flash loader and the
      pass-through were simulated against a flash model written for the
      purpose.

## Firmware and board

- [x] `sensing_driver_test` waits for a conversion under way before it clears
      the FIFO.
- [x] **Linker script for the real memories:** `sw/openframe.ld` (4 kbyte and
      1 kbyte, the stack at the top of the data memory).
- [ ] **The application's size** against 4 kbyte. The eleven test programs are
      1.3 to 2.8 kbyte built small, with under 160 bytes of data.
- [x] **A program that runs with no host connected must print on UART2**, not
      on the stream port (the SoC Labs `UartPutc` waits there for ever):
      `sw/board_uart.h`, and `sim/run_board_sim.sh` runs a program the way the
      board does. The pull-down on GPIO 8 that this list used to offer does not
      drain the stream port (README, "Pad map").
- [ ] **None of the SoC Labs test programs prints on the board:** they call
      `UartStdOutInit()`, which sets UART2's divider for 240 MHz and prints on
      the stream port. A program for the board uses `sw/board_uart.h`.
- [ ] **Build flags for the real memories** (4 kbyte and 1 kbyte) exist only
      inside `sim/run_gl_sim.sh` (`SMALL_SW=1`); a program built the documented
      SoC Labs way overruns the data memory. Thirteen of the test programs set
      the fast RTC tick unconditionally.
- [ ] **Flash images have to be made again** with `sw/mkflashimg.py`: the boot
      ROM's sum is now a CRC-32, and it refuses images made before 28 Nov.
- [ ] **Pulls on the board** for every port pin the firmware leaves as an input:
      a bidirectional pad has none. Pads with the pad's own pull-up while
      undriven: 0, 3, 8, 39, the mode strap 11, and 5 with the strap high.
- [ ] **Check the pad map against the board:** which of GPIO 5 and 6 the FTDI
      transmits on (taken as the chip receiving on 5), the LED's polarity, and
      whether the flash's IO2 and IO3 have pull-ups or the part ignores them
      (the chip drives both high while it reads the flash, and not otherwise;
      a Caravel chip's pass-through does not drive them either).
- [ ] **Writing the flash from the USB port:** ChipFoundry's own flashing tool
      cannot (it speaks to the Caravel housekeeping SPI). A generic FTDI SPI
      tool has to drive the FTDI's ACBUS0 high first (the board's UART buffer
      sits on the data line), run at 1 to 5 MHz, and handle the image's size.
      The script is still to write and to try.
- [ ] **A host adapter** on the header pins for the host link (HOSTIO4 or
      FT1248): the board has none. A host that uploads a program while the
      flash holds one must also write 0x50494B53 to 0x30000000, or the boot
      ROM loads the flash's program over it, and should wait for REMAP to read
      0 before it uploads (the ROM may still be copying). A debug probe on
      GPIO 20 and 21 needs neither; it must bring its own pull-up for SWDIO.

## The pad-ring flow (#137)

- [ ] In "use VDDA pad for VDDIO_Q/VSSIO_Q" (e38d4a6), each pad's VDDA pin and
      its quiet-rail pin are on single-pin nets of their own. The strap that is
      planned will short them in the layout, so LVS will not match unless the
      netlist puts them on one net.
- [ ] Decide whether the pad-ring flow is kept, now that the tape-out goes
      through the OpenFrame wrapper. It still has the SoC Labs boot ROM (no
      flash loader; UART2 divider for 240 MHz).

## Submission

- [ ] Confirm that the processor IP's licence terms cover sending the layout and
      the gate netlist to the foundry.
- [ ] The foundry's export-compliance classification, which is the customer's
      responsibility.
- [ ] ChipFoundry account, `cf init`, and a slot on a shuttle. The submission
      repository has to be private: the GDS and the gate netlist contain the
      synthesised processor.
- [x] `cf precheck` in ChipFoundry's container: passes on the layout of 19 Nov,
      12 of 12 checks, in the local rehearsal directory. Run it again after any
      change to the layout, and from the registered project before submitting.
- [x] The same on the layout with the rebuilt ADC macro (20 Nov): passes, 12 of
      12 checks, and the ten decks pass run natively as well.
- [ ] **`cf precheck` in the container on the build of 28 Nov.** The ten
      checks that run natively pass on its GDS; their LVS and output-enable
      check need the container and have not been run on this build.
