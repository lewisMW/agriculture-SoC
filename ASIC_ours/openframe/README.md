# nanosoc in the ChipFoundry OpenFrame wrapper (experiment)

OpenFrame is ChipFoundry's bare-padframe template for SKY130: the frame supplies
the pad ring, the user gets a 3166.63 x 4766.63 um area and 44 GPIO pads, and the
user design must be a block called `openframe_project_wrapper` with the template's
exact port list and pin positions. This directory places the SKY130 nanosoc chip
(the `chip-afe-pnr` design) in that wrapper with the Cadence flow, to see how it
fits and what changes it needs. It began as an experiment; it is now the design
being prepared for submission (`TODO.md` has what is still owed).

Sources: `chipfoundry/openframe_user_project` (wrapper RTL, DEF template, LEFs,
OpenLane config) and `chipfoundry/CF_gpio_config` (pad-configuration block), both
Apache-2.0; `chipfoundry/cf-precheck` for the submission checks.

## The candidate (8 Dec 2026): build 6, commit bbf4ba1

(Build 7, the rebuild this section speaks of, and the builds after it are in "The
hardening round" below, which names the newest signed-off build; what follows here is
build 6 as it was written up. **Build 6 is superseded: on 9 Dec the project lead decided
to submit build 7, a829971** ("The newest signed-off build", below; build 7's own tree,
the pull request's branch, has its sign-off table and its rules).)

**The layout to submit was build 6 of 8 Dec, commit bbf4ba1** (the macros of
994ffbc), signed off by the flow and by the chain below. A rebuild with the fixes of
review round 4 that touch the layout (an antenna repair pass after the last hold
repair, antenna data for the memory blocks' pins, the stale-lane fix in the ADC
logic, small items) is being prepared; until it is signed off, every result in this
section is build 6's unless a row names another build. The sections after this one
are of earlier layouts (each names its date and commit), mostly on the earlier ADC
macro `sar_afe`. `TODO.md` has what is still owed. **The board and firmware rules**
(what may be wired to each pin, the reference, the ADC's clock settings, the
calibration, the bring-up steps) are in [`BOARD.md`](BOARD.md), each with where it
was measured; they are not repeated here.

The builds of 8 Dec and what each proved:

| Build | Commit | What it showed |
| --- | --- | --- |
| 1 | 55006e9 | the flow and the sign-off scripts run on the new macros; hold failed at the comparators' clock gates |
| 2 | 76dde1d | the same hold failure; the full LVS needs each macro's substrate isolated (below) |
| 3 | 1606a27 | the hold fix: the first layout on the new macros through the flow's sign-off (DRC 0, set-up +0.101 ns, hold +0.094 ns; the PDK's antenna rules); its chain passed; met1 density failed round two macros after fill |
| 4 | c9a1cd3 | the antenna rules of our own: set-up +0.138, hold +0.101 ns, but one antenna violation left by a hold buffer added after routing (the repair pass of the rebuild) |
| 5 | | a hedge with the macros 506 um apart, stopped in synthesis: not needed |
| 6 | bbf4ba1 | the candidate (build 4's tree plus the final macros, whose grounded met1 under the unit capacitors cures the density): below |

What the candidate is:

- **Four converters** (`NUM_ADC_INSTANCES` 4, config.tcl's `adc_instances`) on two
  input pairs: pads 16/17 for instances 0 and 1, pads 12/13 for 2 and 3 (pad map).
  Instance 0 is `u_adc/u_afe` and `u_adc/u_logic`, instance i > 0
  `u_adc/g_adc[i].u_afe` and `.u_logic`.
- **Two macro kinds, one of each per pair**: even instances `sar_macro` (1.8 V
  sampling switch), odd instances `sar_macro_hv` (thick-oxide switch), so the two
  switches see the same signal. Both are the analog team's core under a top cell
  of ours (`../macros/sar_macro/README.md`): 293.795 x 569.32 um, pins `clk sample
  ctlp[7:0] ctln[7:0] trima[4:0] trimb[4:0] vp vn latch_out vdda vref vssa`, about
  245 pF of `vdda` and 49 pF of `vref` decoupling inside each. config.tcl's
  `adc_macros` names the macro of each instance and every sign-off script takes it
  from there (`signoff/adc_macros.py`).
- **The comparator's latch is inside the macro.** Its output `latch_out` is the SAR
  logic's `comp`; the NAND latch of standard cells is gone from the chip.
- **The trims are crossed at each macro**: the macro's `trima` takes the logic's
  `trimb` and the other way round.
- **The reference** comes in on pad 15's ESD-protected pin (`analog_io[15]`,
  config.tcl's `adc_vref_pin esd`) through the pad's series resistor (about 150 ohm
  nominal; its real value and tolerance are a question to the shuttle), then the
  chip's route: 4.3 to 5.8 ohm from the pad's pin to each macro's pin, checked
  against 10 ohm (`signoff/run_ir_drop_analog.sh`; the decision's 15 ohm is the
  route to the worst node with all four drawing, about twice this pin-to-pin
  figure). Simulated on the routed network
  with all four converting on one clock, ss 100 C (the figures are the reference's
  own error at a bit decision in units of Vref/256 = 7.03 mV; a converter at full
  scale reads half of that in codes, one at mid-scale almost none): 0.015 with
  the resistor at 150 ohm and a 300 ns half period of the ADC clock, under 0.001
  at 400 ns; about 0.1 at 300 ohm and 400 ns; the route matters far less (the
  same with it scaled to 11.4 ohm).
  **On a chip with the second peripheral (six converters, two ADC clock dividers)
  this holds only while the two peripherals' ADC clocks are in phase** (simulated
  9 Dec, six cores at schematic level on the routed six-macro network): six on
  one clock 0.018 at 150 ohm and 0.62 at 300 ohm; the two peripherals in phase at
  most 0.18 at 150 ohm in the slowest corner (0.09 code). But a decision of one
  peripheral that falls 10 to 100 ns after the other's arrays switch moves by up
  to 3 codes at 150 ohm and 4 at 300 ohm: the macros' own decoupling shares the
  charge within nanoseconds and the resistor then takes some 100 to 300 ns to
  bring the reference back, so no value of the resistor, no longer half period
  and no larger board capacitor cures it. On the pad's direct pin
  (`adc_vref_pin noesd`) the same case is 0.06 code. The firmware rule that
  follows for the builds to date, which use the ESD pin: `BOARD.md`, T6.
  **From this tree on (9 Dec) the second peripheral has a reference pad of its
  own: pad 14's ESD-protected pin, `analog_io[14]`**, on its two macros' `vref`
  pins (the power plan's connection; in RTL the wrapper only sets pad 14 to analog
  mode, as pad 15). The first peripheral's four macros stay on pad 15 as above.
  The two peripherals then share no reference pin and no reference route, so the
  figures of the paragraph above (and `BOARD.md` T6's discipline) are for the
  one-pin chips (the builds up to the trial build of 8 December). Simulated
  (9 Dec, schematic level, ss 100 C, 150 ohm on each ESD pin): each pin from its
  own source, 0.0001 code between the peripherals in or out of phase; both pins
  from ONE 100 ohm source with 100 nF + 1 uF at each pin, 0.03 code at worst and
  no code wrong; the same source WITHOUT the capacitors, 2.2 codes (so each pin
  has its own, `BOARD.md` A3); the capacitors at the header rather than at the
  pin change nothing behind the 150 ohm. Not simulated: the six macros' shared
  ground return (`vssa` on `vssd2`), extracted netlists, clock skew between the
  peripherals. The FLASH_PROG strap that was on pad 14 is on pad 35 then.
  Converters on one reference pad must share their clock (their bit drivers
  switch on the edge opposite to the decisions, so a neighbour's reference dip,
  up to 0.24 V for an instant with `sar_macro_zg2`, cannot meet a decision; from
  unrelated clocks it could: up to 0.87 LSB on a decision, extracted, ff -40 C):
  on a chip from this tree that holds by construction,
  each peripheral having its own pad and one ADC clock divider for its converters.
  **The ADC clock's half period must be at least 400 ns** (`adc_clkdiv` at least 4
  at 10 MHz, the reset value; `BOARD.md`, T2).
- **Timing: signed off at the board's 100 ns clock (10 MHz) at every corner.** The
  constraint is 50 ns, which holds at ss 100 C (+0.145 ns as stored, -0.107 ns with
  one clock source latency for both edges); at ss -40 C, a corner the flow does not
  time set-up at, 50 ns is missed by 6.1 ns. The fastest clock this layout meets at
  the worst corner is about 57 ns (17.5 MHz): do not clock the chip above 10 MHz
  without a new sign-off. The sign-off STA judges ss -40 C set-up at 100 ns
  (`signoff/run_sta.sh`). Hold is +0.100 ns or more in every view (the flow's target),
  the comparators' clock gates +0.53 ns or more.
- **Registers of the four converters** (the wrapper's header and
  `sw/sensing_trim.h` have the bit-level text): `adc_cal` (0x10C) is a level: while
  bit i is set, every conversion instance i starts is a calibration (a trigger
  runs two), and firmware clears it afterwards. `adc_inst_en` (0x11C) and
  `adc_inst_rst` (0x124): change them only with polling paused and the converters
  idle (`BOARD.md` T4, corrected 9 Dec): an instance enabled during a capture joins
  the next conversion (the stale-lane fix, from build 7 on), and one switched off or
  reset during a capture reads 0 in its lane only while another instance stays
  active; if the last active one leaves during a capture, the capture ends in the
  time-out (status bit 6). (This text said they "may change at any time", as the
  wrapper's header still does.) `adc_samplediv` (0x114) is 0 or at least 4 at 10 MHz
  (`BOARD.md` T3, corrected 9 Dec). An instance held
  in reset reads trim 31/0, not a calibration end stop. 0x130/0x134 read the codes
  on each macro's trim pins (the override while it is on); 0x138/0x13C hold the
  override codes and 0x140 turns the override on per instance.

The sign-off of build 6 (the chain `signoff/run_chain.sh` runs these in order):

| Check | Result |
| --- | --- |
| Flow sign-off stage | DRC 0; process antenna 0 under the rules of our own; set-up +0.145 ns, hold +0.100 ns |
| Stream-out, `check_gds` | PASS, every macro pin reached |
| Pegasus LVS, macros as black boxes; macro supplies; port ties | MATCH; PASS; PASS |
| Pegasus LVS, `--full adc` (every macro at transistor level) | MATCH, with the substrate-isolation marker of `run_lvs.sh` (below) |
| `antenna_adc.py` (in and round the ADC macros) | PASS: the known XI9 item only, found 8 times as it must be |
| Whole-chip antenna (`run_antenna_chip.sh`, KLayout) | fails only on five of our routes into memory pins at met3: two into the 128-word memory's data pins (531 and 593 against 400) and three into the 512-word instruction memory's pins, over our 2200 + 400 A rule only (2,378 to 2,535); the rebuild's antenna data for those pins is to remove them. Inside the blocks only the known items (below) |
| `adc_macro_gds_check.py` | PASS |
| Scan check, reset structure, ADC through scan | PASS, PASS, PASS (four chains) |
| Equivalence (`run_lec.sh both`) | PASS, 5,750 points |
| Timing (`run_sta.sh`) | every view PASS; ss -40 C set-up at 100 ns +21.4 ns; the four comparator gates named, hold +0.53 ns or more |
| Input routes; reference; rails | inputs 9.5 to 21.0 ohm (pair 1's vp 1.3 ohm above its vn); reference 4.3 to 5.8 ohm, `vccd2` 3.5 to 4.5, `vssd2` 4.7 to 5.0 ohm (10 allowed); drops 0.001 / 0.040 / 0.032 mV at the measured currents (3.5 mV allowed), 2.17 mV with the pad term (7 allowed) |
| Chip DRC before and after fill | only the known standard-cell and memory-internal results; after fill every windowed density rule passes; whole-chip met1 32.1 % and met3 30.3 % against 33 % |
| ATPG (Modus), patterns simulated with SDF at two corners | full 98.65 % static coverage, ADC part 99.92 %; 0 miscompares |
| ChipFoundry's container precheck (1.4.0, local) | 14 of 14 |

**Full LVS with two grounds.** The chip has two grounds on one p-substrate, `vssd1`
under the standard cells and `vssd2` (the macros' `vssa`) under the macros. The PDK
deck stamps the whole substrate from every tap, so both grounds stamp one net and,
compared at transistor level, every macro cell shows its devices' bulk as a pin of
its own. `run_lvs.sh --full adc` therefore compares a copy of the GDS with the PDK's
substrate-isolation marker (areaid.st, GDS 81/53) over each macro
(`signoff/lvs_isolate_macros.py`): the substrate under each macro is then a region of
its own, as the design means it. The marker is an identification layer, not a mask,
and only that LVS copy has it. The shuttle's LVS configuration lists the macros for
the same cut (`cf/lvs_config.json`, `EXTRACT_CREATE_SUBCUT`).

**Antenna rules.** The flow and both antenna checks of ours use OUR rule: a metal
layer's side area against the gate area at most 400 without diffusion on the net,
2200 + 400 x (diffusion um2) with it. That is stricter than the PDK's tech LEF and
Magic, which agree with each other (2600 + 400 A). On via1 the checks take Magic's 3
(+18 A); the flow took the PDK LEF's 6 on build 6 (none of its via1 cuts is over 3)
and takes 3 from the rebuild on. Two checks
look at the layout itself, not at the LEFs: `antenna_adc.py` in and round the ADC
macros, and `run_antenna_chip.sh` over the whole chip, the memory blocks' insides
included (Magic's whole-chip check does not finish on this chip, misses violations
when hierarchical and counts a diode as a gate).
- **Thick-oxide gates**: `antenna_adc.py` judges a net that has thin-oxide and
  thick-oxide gates by its thin-oxide gate area alone, and lists what it left out
  (the model it follows counts every gate alike, which understates the ratio the thin
  gates see: on `sar_macro_g`'s `sample` pin, 1.0 of 2.7455 um2 is one thick-oxide
  gate).
- **The ADC macros' known item**: the arrays' termination-capacitor driver (`XI9`
  in each `cdac_8b`, a 0.15 um2 gate tied to a ground-plane fragment of met2 before
  met4 joins it to `vssa`), 35,973 at met2 against 3,748. A damaged oxide there costs
  at worst a static load on the reference, not the conversion. Our judgment, not a
  waiver from anyone (`TODO.md`); a check by the letter of the rule may still flag it.
- **The memory blocks' own wiring** (the pre-built DFFRAM blocks, unmodified)
  carries violations no other check sees: at met1 84 items over 400 (worst 819), at
  met2 9 (worst 532), at met3 35 (worst 1,802 without diffusion, 4,215 against
  2,200 + 400 A), at met4 5 (worst 3,120). A known risk of those blocks, which we
  cannot repair; the whole-chip check lists them, counted, so that a new one fails.

## The hardening round (8 Dec 2026): a train of builds

**Added 11 Dec 2026: the layout submitted is build 17m, commit 3138e337 of this tree** (the project lead's choice of
10 Dec; it replaced build 7, which the shuttle operator turned back for poly and diffusion density). Its census, from
its routed netlist: six converters (`sar_macro`, `sar_macro_hv`, `sar_macro`, `sar_macro_hv` in the first sensing
peripheral, on pads 16/17 and 12/13 with the reference on pad 15; `sar_macro_zg4` twice in the second, on pads 22/23
and 10/11 with the reference on pad 14); four DFFRAM512x32 blocks (the instruction memory's two 2 kbyte halves and the
two 2 kbyte expansion RAMs); the 1 kbyte data memory of flip-flops; the flash read block; FLASH_PROG on pad 35.
**The review of 11 Dec** (`REVIEW_11DEC.md`) checked it again from the primary files and found no reason to
resubmit; what it corrected in the record is listed there, and the board and firmware rules it added are in
`BOARD.md` (marked 11 Dec). The text below still names build 7 as "the newest signed-off build" and speaks of the
builds of this tree as trial builds: read it as written before 10 Dec.

After build 7 the chip is hardened feature by feature, each behind a switch, and the
integration branch is built and signed off again and again with whatever has been
merged. **The layout to submit is the newest build whose sign-off chain has passed**
(`signoff/chain_verdict.sh <chain output>`: `CHAIN: PASS`, and the shuttle's precheck).
**On 9 Dec the project lead decided to submit build 7**, which has none of this round's
features; the builds of this tree are the next trial builds.
This section says what that build holds; it is brought up to date build by build, and
only from what was measured on the build: the chain's census (`<chain output>/census.out`,
`signoff/block_census.py`) names the hard blocks and the round's features as the
layout's own netlist shows them, whatever the switches say.

### The newest signed-off build

**Build 7 of 8 Dec, commit a829971**: the tree of build 6 with the layout fixes of
review round 4, and none of this round's features. Its census: four converters
(`sar_macro`, `sar_macro_hv`, `sar_macro`, `sar_macro_hv`) in one sensing peripheral, on
pads 16/17 and 12/13; memory blocks DFFRAM512x32 twice (the 4 kbyte instruction
memory), DFFRAM256x32 (the 1 kbyte data memory) and DFFRAM128x32 twice (the expansion
RAMs); 5003 scan flops, 4987 of them on the four chains and 16 in the mode-capture
block; no second peripheral, no flash read block, no flip-flop memory.

- The flow's own sign-off: DRC 0, antenna 0, set-up +0.157 ns, hold +0.073 ns.
- The chain (8 Dec, 13:36 to 15:08, one step after another, the scripts of 28d137d;
  every step passed, the DRC and the fill with the known results of build 6): stream-out; LVS with the
  macros as black boxes and at transistor level (MATCH; macro supplies and port ties
  pass); the macro antenna check (the known item 8 times of 8) and the whole-chip one
  (179 items, each a hard block's recorded one, none in our routing; the worst memory
  item at 4.50 times its limit in the 256-word block, 2.05 in the 512-word, 1.50 in the
  128-word); the scan check (chains of 1544, 107, 1668 and 1668 bits); the ROM read-back
  (512 words); the reset structure; the ADC scan test; both equivalence checks; timing
  (no failing endpoint in any view; the four comparator gates within their floors);
  the inputs' routes 9.5 to 21.0 ohm; the rails 2.17 mV with the pad's term, the
  reference 4.3 to 5.8 ohm and the supplies 3.5 to 5.0 ohm to each macro; the DRC (only
  the known classes); the fill (every windowed density rule passes after it; the
  whole-chip met1 32.1 % and met3 30.3 % of 33 % stay short, as on every layout).
- The re-timing with the sign-off margins (`signoff/run_hold_whatif.sh`, after the
  chain, to 15:27): no failing endpoint in any view; worst hold +0.073 ns (the cold
  view), worst set-up +0.157 ns. One of its steps stopped on a stale expectation, not on
  timing: it set the 15 ns limit to "the ADC macro's 27 control pins" and found 108 (four
  macros). That step now takes the macros from the configuration and reports each macro
  on its own; run alone on build 7's database: 108 of 108 pins timed, the worst slack
  against the limit +8.70 ns, a macro's 27 arrivals within 3.47 ns of each other. (The
  limit is each macro's own: the digital part of the half ADC clock period in which
  that macro's DAC settles, 5 % of the 300 ns the macros need; it does not change with
  the number of macros.)
- Judged again with this round's verdicts on the same outputs (the census, the DRC
  classes before and after the fill, each converter's pads, the macro count of the rail
  analysis, the scan flops off the chains): all pass.
- Done on build 7 after the chain (8 Dec): the shuttle's container precheck, 14 of 14 on the GDS staged for
  submission; ATPG on the routed netlist (whole chip 518 tests, 98.82 %; ADC block 74 tests, 99.98 %; 0
  miscompares); the wire-resistance sensitivity of the re-timing (hold +0.067 / +0.080 ns at 0.8 / 1.2 times);
  the essential gate-level set, 18 of 18. On 9 Dec: the static IR drop on the core supply (worst drop on `vccd1`
  4.49 mV, rise on `vssd1` 4.28 mV, against 90 mV; the largest wire current 5.6 % of the DC limit) and a geometric
  XOR of the staged GDS against the chain-verified one (no differences). **On 9 Dec the project lead decided to
  submit build 7.** Its own tree (the pull request's branch) has its sign-off table, its board rules and its open
  questions; build 7's hold, +0.073 ns in the cold view, is under the flow's 0.10 ns target, which build 6 met.

### The features and their switches

Every feature can be left out: with its switch off the RTL, the netlist's function, the
pads and the boot are those of build 7.

| Feature | Switch, and where | In the newest signed-off build | On the integration branch (as merged; not signed off until a build says so) |
| --- | --- | --- | --- |
| The 1 kbyte data memory from two 128-word blocks instead of the 256-word block (whose own wiring has the worst antenna ratio of the chip, 4.5 times its limit) | `OF_HARDEN_DMEM_128` in `rtl/sl_sram_dffram.v` | no: one 256-word block | merged, on; built in build 8 (not signed off as this is written); superseded on the branch's tip by the all-flip-flop data memory (next row) |
| A memory, or part of it, from flip-flops (`sl_sram_ff`), so that the chip does not depend on a pre-built block | `OF_HARDEN_DMEM_FF`, `OF_HARDEN_IMEM_FF`, `OF_HARDEN_EXPRAM_FF` (bytes from flip-flops) in `rtl/sl_sram_dffram.v` | no | merged; the data memory all flip-flops (`OF_HARDEN_DMEM_FF` 1024: no data-memory block, its flops kept off the scan chains), the other two at 0 |
| The shuttle's released 512-word block (27 antenna items, the worst 1.79 times its limit) in place of the repository's later one (89 items, 2.05 times) | `of_dffram512` in `Cadence/scripts/config.tcl` (`repository` or `release`) | no: the repository's block | merged, at `release` ("The released 512-word block" under Memories) |
| Two more converters, each on a pad pair of its own (pads 22/23 and 10/11), as a second instance of the sensing peripheral | `adc_2nd` in `Cadence/scripts/config.tcl` (`OF_HARDEN_ADC2ND`) | no: four converters | merged, on: the second peripheral (`g_adc2nd.sensor2_wrapper`, at offset 0x1000 of the first, its converters off at reset), two `sar_macro_hv` in a second row (on this branch two `sar_macro_zg2`, next row); six macros, six comparator clock gates, two ADC clock dividers. The four pads cost port 1 bit 12 (it reads 0); in build 10 they also cost the host link's HOSTIO4 mode (the strap tied high inside). On this branch the peripheral also has its own reference on pad 14, FLASH_PROG moves to pad 35 (port 0 bit 11 then reads 0), and the host link's data 3 and mode strap move to pads 32 and 33 (port 0 bits 8 and 9 then read 0; HOSTIO4 as on a chip without the peripheral): "Pad map" |
| A program run straight from the board's flash, and the boot ROM falling back to it when the instruction memory fails | `localparam OF_HARDEN_XIP` in `rtl/openframe_project_wrapper.v` (the boot ROM's variant follows it) | no | merged, on: the flash read block (`g_xip.*`, 160 flops on the scan chains) at 0x70000000, its hand-over register at 0x78000000, the ROM with the fallback (`sw/bootrom/of_bootrom_xip.ref`); the flash pads' round trip is bounded in the constraints (30 ns each way) and judged in the pin timing against the board's period; in build 10 (not signed off as this is written) |
| The second peripheral's RTC from the first team's own source instead of a second copy of the licensed block | the second peripheral's source (`RTC/rtc_control_2nd.v`) | no | merged; 39 flops on the 1 Hz tick, brought onto a scan chain by the flow's scan set-up; five register differences at 0x200 and up against the first peripheral (`sw/README.md`); in build 10 (its counter's crossing: below). On this branch a read of its time is bounded: a tick faster than its rule (the first peripheral's `rtc_prescale` below 16) cannot hold the bus (`BOARD.md` T5) |
| Improved converter macros for the two added converters: `sar_macro_zg4` on both (`sar_macro_zg2` with the comparator's input pair at low threshold and W 2 um, `comparator_binw`: a common-mode floor about 0.16 V lower, 0.53 V against 0.69 V at the worst corner and `adc_clkdiv` 4; `sar_macro_zg2` is the other choice of the same line), the zero of `sar_macro_z` (an on-chip zero for the offset) and the lift of `sar_macro_g` (a sensor near ground) in one macro, with helper drivers on the top bits, clamp diodes at the inputs and a comparator with a 32-level trim (`sar_macro_zg4`'s `comparator_binw`: unit 2.23 mV at a common mode of 0.9 V and 3.60 mV at 1.2 V, range +37 / -41 mV at 0.9 V and +60 / -67 mV at 1.2 V; `sar_macro_zg2`'s `comparator_bin`: steps 1.3 to 3.1 mV, range +34.1 / -38.3 mV at 0.9 V; `BOARD.md` C3, U5; corrected 11 Dec: this cell gave `comparator_bin`'s figures for both) | the macro cells named in the second peripheral's source (`KINDS` in `agriculture_soc_main/Wrapper/mk_2nd.py`: `sar_macro_zg4` twice on this branch, one kind per converter; `sar_macro_zg2` twice gives the copies of the build before it, the cell name apart; `sar_macro_zg` twice the copies before that, byte for byte) | no | the macros' views are merged (`ASIC_ours/macros/sar_macro_zg2`, and `sar_macro_zg`, `sar_macro_z`, `sar_macro_g`); instantiated on this branch: both converters of the second peripheral are `sar_macro_zg4` (views `ASIC_ours/macros/sar_macro_zg4`, beside `sar_macro_zg2`'s), neither mirrored, with three control bits each in that peripheral's register 0x100 (bit 0 converter 0's zero, [3:2] its lift, [9:8] converter 1's lift, bit 10 its zero; reset 0). Before this branch: `sar_macro_z` and `sar_macro_g` (bits 0 and [9:8], which keep their meaning); build 10 has `sar_macro_hv` for both |

**What no constraint times: the second RTC's 32-bit count read on the system clock.**
The counter runs on the 1 Hz tick and its 32 bits are read on the system clock; the two
clocks are an asynchronous group, so nothing times the crossing (a `set_max_delay` put
there times nothing under that group: tried by the flow's owner). Measured instead, on
build 10's routed layout: the 32 bits arrive within 0.09 to 0.37 ns of each other and
change 0.23 ns or more after the edge that captures them. A read that falls on a count
is covered by the adapter reading twice until two reads agree (`sw/README.md`). It is a
measurement of one layout, to be read again on every build with the peripheral, not a
check of the chain.

**Build 10 after routing, the flash pads** (the flow's own figures; the chain's pin
timing judges the round trip again, with the flash part's numbers, in its `io` step): the
three outputs 6.7, 6.5 and 9.5 ns after the clock pin, the data input 2.9 ns before it
(each bounded at 30); the round trip 28.7 ns of the board's 100, of which 19 ns outside
the chip is assumed.

## Open questions to the shuttle operator

**The project lead's decision of 9 Dec:** of the questions prepared for the shuttle operator only two were asked,
fill and antenna. The operator's answer on antenna (relayed by the project lead, 9 Dec): **antenna violations up
to ten times the limit are acceptable, and the memory blocks (OL-DFFRAM) are used on the operator's own chips.**
Build 7 (the layout submitted) against that: the memory blocks' own wiring at worst 4.5 times its limit (met3,
1,802 against 400, in the 256-word block); the ADC arrays' known item (`XI9`, 35,973 against 3,748 at met2) 9.6
times: just inside. A chip from this tree is judged by the chain at twice the limit for the memory blocks
(`MEMORY_LIMIT_FACTOR` 2) and carries other blocks ("The hardening round"). **The other questions are NOT to be asked by e-mail; they are to be checked against the files the operator returns after
a submission** (the filled chip and its checks): for build 7 after its submission, and again for any later chip.
Each, with what to look for and what it could cost:

| Question | Status | What to look for in the returned files | What it could cost |
| --- | --- | --- | --- |
| Density after the operator's own fill (which fill, which check, which limits) | open | the operator's density report on the filled chip, per layer, whole-chip and per window; above all met1 and met3 whole-chip (32.1 % and 30.3 % against 33 % after our Cadence fill on a copy) and the windows round the four macros and the memory blocks; diffusion (FOM), which the open PDK's own check fails widely on this layout | a density rejection after their fill: the one known way this submission could bounce (both audits of 9 Dec); the operator's knowledge base says there are no density waivers |
| Whether their fill kept out of the macros' fill-block boxes, and which block layers it honours | open for 17m; for build 7 answered on 11 Dec: yes, on every fill layer (`REVIEW_11DEC.md`, correction 3) | in the returned filled GDS, fill shapes inside each ADC macro's blocked boxes, layer by layer; the macros carry both block sets (65/98 to 72/98 and the older 22/24, 62/24, 105/52, 107/24, 112/4, 117/4); the older set has no li1 block, so li1 fill under the arrays is possible with a PDK that reads only it | fill near the comparator or its trim adds capacitance no extraction has seen: about 2.8 mV of offset per fF of imbalance (review round 3), inside the trim if calibrated; fill over the arrays changes their parasitics (gain, U2 in `BOARD.md`). On a chip from this tree it matters more: `sar_macro_g`/`_zg` leave their lift's gates under no fill block, and met5 fill may lie over `sar_macro_z`/`_zg`'s switches (their READMEs; `signoff/fill_in_macros.py` on our own filled layout is owed: `TODO.md`) |
| The 5 V NMOS of the thick-oxide switch drawn without the `hvntm` layer (125/20) | open | whether the mask-level data they return (if any) carries `hvntm` over the 5 V NMOS of `sar_macro_hv`; the returned layout itself will hold only what we drew. The PDK's rule text says the layer "can be drawn" and its deck that the drawn layer is combined with a computed one (review rounds 3 and 4): likely harmless, not confirmed | converters 1 and 3, the ones `BOARD.md` U1 tells users to log on, and on a chip from this tree also the second peripheral's two (`sar_macro_zg`: more 5 V NMOS drawn the same way, review of `sar_macro_g`): if the implant is not generated, those 5 V NMOS are made without it and behave unlike every simulation (how much was not estimated) |
| Their LVS takes the ADC macros (and the memory blocks) as black boxes | open | their LVS report: which cells were abstracted, and that each macro's pins meet the right nets (`vp`/`vn` on `analog_io[12, 13, 16, 17]`, and on a chip with the second peripheral `[10, 11, 22, 23]`; `vref` on `analog_io[15]`, and `[14]` for the second peripheral on a chip from this tree; `vdda`/`vssa` on `vccd2`/`vssd2`) | their check cannot see inside the macros or show that the analog pads reach the converters; our transistor-level LVS (`--full adc`, MATCH on build 7; owed on a build from this tree) is the only check of that |
| The pad's series resistor on `analog_io` (its value and tolerance, contacts included) | open | the frame's analog pad cell in the returned full-chip layout: the resistor bodies and contacts between the pad and `analog_io[15]` (and `[14]`, the same cell) (150 ohm nominal; 215 to 290 ohm estimated with contacts, review round 4) | at 300 ohm the reference error at a decision with a 400 ns half period is about 0.1 LSB (`BOARD.md` T2); much above that, T2's 400 ns would have to grow; on one-pin chips with six converters T6's figures grow with it |
| Antenna inside user macros and the memory blocks | **answered** (above) | nothing | none at the figures above |
| The memory blocks' silicon history | **answered**: used on the operator's own chips | nothing | none known |

## What is here

| Path | Content |
| --- | --- |
| `rtl/openframe_project_wrapper.v` | the template's port list around `nanosoc_chip_cfg` + `nanosoc_chip`, one `CF_gpio_config` per pad |
| `rtl/CF_gpio_config.v` | ChipFoundry's pad-configuration block, unchanged |
| `rtl/sl_sram_dffram.v` | `sl_sram` with ChipFoundry's pre-hardened DFFRAM blocks (see "Memories") |
| `rtl/sl_ahb_sram_hold.v` | `sl_ahb_sram` for blocks built with the DFFRAM compiler: a bridge that holds the address (see "Memories") |
| `fetch_dffram.sh` | fetches the pre-hardened DFFRAM blocks into `ip/` (not in git) |
| `Cadence/inputs/openframe_pins.def` | the template's 887 pins, each on its own net (derived from the template DEF) |
| `Cadence/inputs/openframe_project_wrapper.upf` | one power domain, primary supply vccd1/vssd1; the ADC macro's `vdda` on vccd2, its `vssa` on vssd2 and its `vref` on the supply net ADC_VREF (since 28 Nov; see "Known gaps" for the reference's name in the layout) |
| `Cadence/inputs/constraints.sdc` | the chip constraints with the pad-cell paths replaced by `gpio_in`/`gpio_out`; `cfg_scan` held at 0, so the scan logic is out of the functional analysis |
| `Cadence/inputs/constraints_scan.sdc` | the scan-shift constraint mode: `cfg_scan`, TEST and SE at 1, the two test clocks (GPIO 38 and 20) at 10 MHz (see "Scan chains") |
| `Cadence/inputs/v*_connection.lef`, `.gds` | the frame's power-connection blocks (from the template, unchanged) |
| `Cadence/scripts/` | `config.tcl`, `floorplan.tcl`, `power_plan.tcl` for the wrapper, `dft_setup.tcl` (scan insertion in synthesis, see "Scan chains") and `ir_drop_analog.tcl` (IR drop on the ADC's supplies, see "Sign-off"); the rest copied from `ASIC_ours/Cadence/scripts` |
| `signoff/` | GDS stream-out, LVS and ChipFoundry's layout checks for the wrapper (see "Sign-off") |
| `cf/` | inputs for ChipFoundry's own LVS (see "Sign-off") |
| `sim/` | gate-level simulation of the routed wrapper, and RTL simulation of the wrapper in the same frame model (see "Gate-level simulation") |
| `sw/` | `small_puts.c` and `openframe.ld`, for building programs for the real memory sizes (see "Firmware size"); `bootrom/`, the boot ROM, and `mkflashimg.py` (see "Booting from the board's flash") |

The generic stage scripts are the usual `nanosoc/asic_flow/Cadence/*.tcl`.

## Pad map

Laid out for ChipFoundry's Caravel development board, which takes an OpenFrame
chip unchanged (their knowledge-base article "OpenFrame I/O Mapping"). On that
board GPIO 1-4 go to the FTDI chip's SPI lines, 5 and 6 to its UART behind
switches, 38 to the clock generator, 39-42 to the flash's CSB, CLK, IO0 and IO1,
and 43 to the LED. GPIO 0, 7-35, 36 and 37 reach header pins only (the flash's
write-protect and hold inputs have pull-ups of their own on the board, not these
pads). `BOARD.md` section 2 has the header pins.

**With `OF_HARDEN_ADC2ND`** (`adc_2nd 1` in `Cadence/scripts/config.tcl`; build 10 has
it) four pads change, and the table says so row by row: pads 22/23 and 10/11 are the
second sensing peripheral's converter inputs (VINP, VINN of its converter 0 and of its
converter 1), and port 1 bit 12 has no pad (it reads 0). **On this branch four more
change with it** (not in build 10): pad 14 is the second peripheral's reference
(analog); FLASH_PROG is pad 35 (port 0 bit 11 has no pad and reads 0); and the host
link's HOSTIO4 data 3 and mode strap (port 1 bits 6 and 7), which were pads 10 and 11,
are pads 32 and 33, set as they were there (port 0 bits 8 and 9 have no pad and read 0).
Build 10, and this branch until the strap moved, had the strap tied high inside the
chip: FT1248 + UART2 only, no HOSTIO4 mode.

| GPIO | Edge | Function | On the board |
| --- | --- | --- | --- |
| 38 | bottom | CLK | the clock generator, 10 MHz |
| 5, 6 | right | P1[4], P1[5]: UART2 RXD, TXD when P1[7] is high (HOSTIO4 data 1, 2 when low). GPIO 5 has the pad's pull-up while it is UART2 RXD and the chip does not drive it; with the strap low it is a host-link data line with no pull, and UART2's receiver then sees port 1's own output bit 4, as in the SoC Labs chip | the FTDI's UART, so program output can arrive over USB |
| 0 | right | P1[0]: FT1248 MISO, an input that is low when the host has data, or HOSTIO4 req1, an output. The pad has its pull-up while the chip does not drive it. In scan mode: the scan output of `chain_ACCEL`, driven strongly | header pin, for the host adapter |
| 7, 8, 9, 10 | right | P1[1], P1[2], P1[3], P1[6]: the rest of the host link (FT1248 clock, data, select; HOSTIO4 req2, ack, data 0, data 3). GPIO 8 (FT1248 data, HOSTIO4 acknowledge) has the pad's pull-up while the chip does not drive it: with no host it reads 1 and the stream port takes nothing. In scan mode GPIO 7, 8 and 9 are the scan outputs of `chain_TOP_1`, `chain_TOP_2` and `chain_TOP_3`, driven strongly. **With `OF_HARDEN_ADC2ND` GPIO 10 is an ADC input (row 10, 11 below) and P1[6] is GPIO 32** | header pins, for the host adapter |
| 11 | right | P1[7]: host-link mode strap, 0 HOSTIO4, 1 FT1248 + UART2. Input with the pad's pull-up, so 1 unless tied low; P1[7] cannot drive it. **With `OF_HARDEN_ADC2ND` GPIO 11 is an ADC input with no pull-up (row 10, 11 below) and the strap is GPIO 33, set the same way (row 32, 33 below)** | header pin |
| 39, 40, 41, 42 | bottom | P1[8], P1[9], P1[10], P1[11]. The CSB pad has its pull-up while nothing drives it. Port 1's INPUTS 8 and 9 (the timers' external inputs) are not read from 39 and 40 but from pads 30 and 31 (the timer tap, `OF_TIMER_TAP` in the wrapper): the outputs stay here | the flash's CSB, CLK, IO0 (to the flash), IO1 (from it) |
| 36, 37 | left | P1[13], P1[14] | header pins J10.5, J10.4 (not the flash: its IO2/IO3 are pulled up on the board) |
| 14 | right | FLASH_PROG: input with the pad's pull-down. High holds the chip in reset and passes the FTDI's SPI lines straight to the flash. **With `OF_HARDEN_ADC2ND` on this branch: ADC_VREF2 (next to last rows), and FLASH_PROG is pad 35** | header pin J10.27. **Only on a chip WITHOUT the second peripheral's own reference (build 10 and earlier): tie high to program the flash. On a chip from this tree J10.27 is the second reference: never tie or drive it high (3.3 V there breaks `BOARD.md` A1); FLASH_PROG is pad 35, J10.6 on revision B of the board (find it on a revision A board)** |
| 1-4 | right | P0[12..15]; with FLASH_PROG high, 1 is the flash's IO1 coming back (SDO) and 2, 3, 4 (SDI, CSB, SCK) go on to the flash. GPIO 3 (the USB chip's CSB) has the pad's pull-up while the chip does not drive it, always with FLASH_PROG high, and GPIO 1 then drives the flash's IO1 back only while GPIO 3 is low | the FTDI's SPI lines: leave them inputs while the FTDI drives |
| 23 | top | P1[12]. **With `OF_HARDEN_ADC2ND` an ADC input (row 22, 23 below) and P1[12] reads 0** | header pin |
| 24-27 | left | P0[0..3]. In scan mode: inputs, the scan inputs of `chain_ACCEL`, `chain_TOP_1`, `chain_TOP_2` and `chain_TOP_3` | header pins |
| 28-35 | left | P0[4..11]. Pads 30 and 31 are also port 1's inputs 8 and 9: timer 0's and timer 1's external inputs and port 1's interrupts on those bits (the timer tap; one pad's input seen by two port bits). **With `OF_HARDEN_ADC2ND` on this branch pads 32 and 33 are the host link's P1[6] and P1[7] (next row) and pad 35 is FLASH_PROG** (input with the pad's pull-down, the function above); P0[8], P0[9] and P0[11] have no pad: they read 0 | header pins (35: J10.6 on revision B of the board; revision A wires J10.1-J10.7 differently) |
| 43 | bottom | P1[15] | the LED |
| 18, 19 | top | TEST, SE: inputs with the pad's pull-down, low unless driven. **TEST must be low at every release of reset or of FLASH_PROG in normal use**: held high through a release it puts the chip in scan mode (see "Scan chains"). SE is the scan enable in scan mode and is ignored in every other mode | header pins: leave open or tie low |
| 20, 21 | top | SWDCK (pull-down), SWDIO. SWDIO has no pull of its own and floats with no probe attached; SWDCK's pull-down means nothing is clocked in. The probe supplies the pull-up. In scan mode SWD is off and GPIO 20 is the test clock of `chain_TOP_1` (the 107 flops clocked by SWDCK) | header pins, for a debug probe |
| 15, 16, 17 | top | ADC_VREF, ADC_VINP[0], ADC_VINN[0] (`analog_io`): input pair 0, ADC instances 0 and 1. ADC_VREF is the reference of all the converters, except, with `OF_HARDEN_ADC2ND` on this branch, the second peripheral's two (pad 14) | header pins |
| 12, 13 | right | ADC_VINP[1], ADC_VINN[1] (`analog_io`): input pair 1, ADC instances 2 and 3 | header pins |
| 22 | top | unused: analog mode, input buffer off. **With `OF_HARDEN_ADC2ND` an ADC input (next row)** | header pin |
| 22, 23 (`OF_HARDEN_ADC2ND`) | top | ADC_VINP[2], ADC_VINN[2] (`analog_io`), analog mode, input buffer off: input pair 2, the second sensing peripheral's converter 0 (`sar_macro_zg` on this branch; `sar_macro_hv` in build 10) | header pins J10.19, J10.18 |
| 14 (`OF_HARDEN_ADC2ND`, this branch) | right | ADC_VREF2 (`analog_io[14]`), analog mode, input buffer off: the second sensing peripheral's reference, on its two macros' `vref` (a supply net, connected in the power plan) | header pin J10.27 |
| 32, 33 (`OF_HARDEN_ADC2ND`, this branch) | left | P1[6] (HOSTIO4 data 3; bidirectional) and P1[7], the host-link mode strap: an input with the pad's pull-up, 1 (FT1248 + UART2) unless tied low (HOSTIO4), as pads 10 and 11 were on a chip without the second peripheral. Moved here from 10 and 11; P0[8] and P0[9] have no pad. Not 33/34: pad 34's header pin J10.7 is in the range revision A wires differently, and it is next to FLASH_PROG (35) | header pins J10.9, J10.8 (revision B, by the count of section 2 of `BOARD.md`) |
| 10, 11 (`OF_HARDEN_ADC2ND`) | right | ADC_VINP[3], ADC_VINN[3] (`analog_io`), analog mode, input buffer off: input pair 3, the second sensing peripheral's converter 1 (`sar_macro_zg` on this branch; `sar_macro_hv` in build 10) | header pins J11.5, J11.4 |

Why this way:

- **Nothing the chip needs at a fixed level can float.** TEST, SE, SWDCK and
  FLASH_PROG have the pad's pull-down; the mode strap has its pull-up (pad 11, or
  pad 33 with `OF_HARDEN_ADC2ND` on this branch), and so
  has the host link's "host has data" input whenever the chip is not driving that
  pin. A board with nothing on the header pins therefore starts in FT1248 +
  UART2 mode, with a host link that sees no data. The flash's select (GPIO 39)
  is treated the same way: a Caravel chip always drives that pin, so the board
  need not pull it up, and here it would float while the chip is in reset or
  P1[8] is an input. (GPIO 0 and 39 are the two pads not configured by a
  `CF_gpio_config`: none of its modes is "output, or input with a pull". Their
  drive-mode bit follows the output enable, which changes with the mode strap
  for GPIO 0 and when the boot ROM or a program takes or releases the flash for
  GPIO 39.) Since 28 Nov the same arrangement is on GPIO 3, on GPIO 8, and on
  GPIO 5 while the mode strap is high. A driver that holds one of these pads low
  supplies 0.66 mA into the 5 kohm pull-up. GPIO 8's drive mode changes at every
  turn-round of the host link's data line when a host is attached in FT1248
  mode; SWDIO was left without the arrangement for that reason (it would change
  mode in every debug session, which nothing here can simulate).
- **The program can live in the board's flash** ("Booting from the board's
  flash"). The flash's six pins are port bits, all in the upper byte of port 1, so
  the boot ROM (and any program) can drive them with single masked writes.
- **The flash can be written from the board's USB port.** An OpenFrame chip has
  no housekeeping SPI, which is how a Caravel board's FTDI reaches the flash. With
  FLASH_PROG high the wrapper connects the FTDI's four SPI pads to the flash's
  pads directly (four multiplexers at the pads), and holds the chip in reset.
- **The host link is on header pins**, because it needs an adapter the board does
  not have: HOSTIO4 is seven wires and the strap (on a chip with `OF_HARDEN_ADC2ND` data 3
  and the strap are on the left edge, pads 32 and 33, the rest on the right), and in
  FT1248 mode the chip drives the clock
  and select, as the board's FTDI does on its SPI lines. Only the two UART pins
  line up with something on the board, and they are placed on it.
- **The pads next to the three analog ones** (14 on one side, 18-21 on the
  other) carry signals that do not toggle in normal operation.
- The three analog pads are the top-edge pads nearest the top right corner, where
  the ADC macro sits. The corner was chosen while the macro was on the frame's
  `vdda1`/`vssa1`, whose pins are there; since 28 Nov the macro is on `vccd2`/`vssd2`,
  fed from the frame's pins on the left edge (see "How it differs from the
  chip-level flow").

**The ADC's supply is the frame's `vccd2`, its ground `vssd2`, and the macro's
devices are 1.8 V** (since 28 Nov; until then it was `vdda1`, which ChipFoundry's
documents treat as a 3.3 V rail: their board powers it from +3V3 and its pads
clamp to the high-voltage supply). The macro has one supply pin, `vdda`, one
ground, `vssa`, which is also its substrate, and the reference `vref`; the
standard cells stay on `vccd1`/`vssd1`. On the development board `vccd2` is fed
by a jumper on header J11, pins 21-22 (to be confirmed on the board in hand
before power), never 20-21: J11 pin 20 is GPIO 43, the LED's line, which the
pad drives at 3.3 V. Nothing else feeds `vccd2`, so the ADC is unpowered without
the jumper. Never put 3.3 V on it, and keep the analog inputs and the
reference at or below 1.8 V: the analog pads clamp to the 3.3 V supply, not to
the macro's.

Reset is the frame's `resetb_l` ANDed with its power-on reset `porb_l` and with
FLASH_PROG low, held by the wrapper for 64 more clock edges after its release
(since 28 Nov). The frame's pads pass nothing while its power-on reset is active,
so without the hold the chip would decide its pin configuration from TEST and SE
before they had been read once. They float until then and settle through the
pads' pull-downs; the chip takes the system configuration if they are low from
61 clock edges after the release (6.1 us at 10 MHz), and it starts 72 clocks
after the release. With TEST high from the 59th to the 68th edge after the
release it takes the scan configuration instead (see "Scan chains"), so TEST
must be low at every release of reset or of FLASH_PROG in normal use. `porb_h`,
`por_l`, `resetb_h`, `gpio_in_h`, `mask_rev` and `analog_noesd_io` are unused.

To check against the board before relying on it: which of GPIO 5 and 6 the FTDI
transmits on (taken here as Caravel's convention, the chip receiving on 5), the
LED's polarity, and that port pins the firmware leaves as inputs have pulls: a
bidirectional pad has no pull of its own. With no host adapter fitted, GPIO 8,
the host link's data line, reads 1 through its pad pull-up, which the chip takes
as "the host cannot take a character": characters a program sends to the stream
port (the SoC Labs `UartPutc`) wait for ever. **A program meant to run alone
must print on UART2** (`sw/board_uart.h`; `sim/run_board_sim.sh` runs one the
way the board does). An earlier version of this file advised a pull-down on
GPIO 8. That does not drain the stream port: with GPIO 0 at its pull-up every
write is refused and retried for ever (shown in simulation on 28 Nov: 8,380
selects, 8,379 refusals, no byte out in 59 ms). Draining needs GPIO 8 low and
GPIO 0 low, each through 1 kohm or less against the pads' 5 kohm pull-ups.
Board revision 5B differs from the wiring assumed at the top of this section in
at least this: GPIO 36 and 37 are not the flash's IO2 and IO3 there (red-team
review, 28 Nov; the board's schematic decides).

## Running

```
./fetch_dffram.sh                  # once: the memory blocks, into ip/ (not in git)
cd Cadence/scripts
export CDS_LIC_FILE=port@host      # as for the chip flow
./run_flow.sh                      # inputs, synthesis, place, CTS, route, DRC repair
./run_flow.sh synth                # stop after synthesis
./run_flow.sh pnr                  # place and route only
OF_MEM=compiler_dff ./run_flow.sh  # another memory set (see "Memories"); default prebuilt
```


`run_flow.sh` is the chip flow's script: each stage is its own Genus/Innovus
process. About 10 minutes of synthesis and 20 minutes of place and route.

## How it differs from the chip-level flow

- No pad ring, no IO libraries, no level shifter, POR or reference pad cells: the
  frame owns the pads. Each used pad gets a `CF_gpio_config`, which wires the pad's
  static configuration pins to the frame's `gpio_loopback_one/zero` constants. An
  output that synthesis reduces to a constant (`gpio_oeb[1]`: P1[1] is always an
  output) is put on the same constants in `floorplan.tcl`; Innovus would otherwise
  tie that port straight to the ground net and never route it.
- Die, core rows and all 887 pins come from the template DEF. The pins reach 2 um
  beyond the die edge by design, so `check_drc` runs with the `out_of_die` rule off
  (`route_setup.tcl`, `route_drc.tcl`; the setting is not stored in the database).
- Power grid as the template has it: 20 um core rings, 6.4 um stripes every 40 um
  (met4 vertical, met5 horizontal), `vccd1_connection`/`vssd1_connection` at the
  template's positions. The standard-cell rails are drawn by `route_special` and
  their via stacks by `update_power_vias`: about 100k stacks in seconds, where one
  `route_special` call for both would need over an hour.
- SRAM rows at lly = 13.16 (mod 40) so that the met5 straps feeding each SRAM pass
  between the grid's horizontal stripes.
- ADC macro in the top right corner (since 28 Nov, `power_plan.tcl`). Its `vdda`
  is on the frame's `vccd2` and its `vssa` on `vssd2`; it has no other supply pin,
  and the standard cells stay on `vccd1`/`vssd1`. A block ring of three 20 um
  rings (the reference, `vssd2`, `vccd2`; met4 sides, met5 top and bottom) goes
  round the macro, and the core grid's stripes are kept clear of it. The frame has
  `vccd2`/`vssd2` on the left edge only: each comes from its own pad's pins on
  20 um feeders, across the die on met5 and down to the ring on met4, in the gaps
  between the grid's stripes. The reference comes in on pad 15: net
  `analog_io[15]` is declared a power net, the macro's `vref` pin is moved onto it
  (`config.tcl`, `power_plan.tcl`), and a 2.4 um met2 strap (about 61 um) and a
  22.4 um met3 strap (about 634 um) join the pad's pin to the reference ring.
- All supply nets get `skip_routing`: NanoRoute otherwise joins each supply port to
  the nearest rail with a minimum-width signal wire.
- Constraints: clocks on `gpio_in[38]`/`gpio_in[39]`, `SAR_ADC_SOURCE` set to match,
  and the removal check from the asynchronous `resetb_l` is a false path like its
  recovery check.
- `nanosoc/asic_flow/Cadence/1_synthesis.tcl` gained two things any pad-less block
  needs: `lp_check_nonfatal` (config.tcl) lets the low-power rule checks report
  without stopping, and the `uPAD*` dont_touch is skipped when there are no pads.
- Scan chains (`DFT` 1 in `config.tcl` since 5 Dec; see "Scan chains"):
  `1_synthesis.tcl` passes a project's `scandef_options` (here the accelerator
  chain's own partitions) to `write_scandef`; `2_pnr_setup.tcl` reads the scan
  DEF after `init_design`; `3_pnr_clock.tcl` reorders the chains right after
  clock-tree synthesis and before optimisation, so that hold fixing sees the
  final scan connections.

## Result (10 Nov 2026, Genus/Innovus 22.10)

This is the first version, with the four OpenRAM macros. The results with DFFRAM
memories are under "Memories".

| | |
| --- | --- |
| Synthesis | 23,535 cells, 3.56 mm2 with the four SRAMs and the ADC macro, +9.0 ns slack at 30 ns |
| After place and route | 26,088 logic instances, 2.4 % of the 14.5 mm2 core; plus 296,773 well taps, 276,352 decaps, 903,499 fill cells |
| Setup, post-route | WNS +0.239 ns, TNS 0 |
| Hold, post-route | WNS +0.112 ns, no violating path |
| Design-rule violations in timing | 60 max-transition (worst 36 ps over), 1 max-fanout |
| `check_drc` | 6 markers, none in the design: the frame's `vccd1`/`vssd1` pins against the met3 obstruction of the connection blocks they sit in |
| `check_connectivity` | no open signal net; 16 expected markers: the 10 frame supplies this design does not use, and the three spare pins each of `vdda1` and `vssa1` |

This is the second run of the day, with the unused pads in analog mode and the
power-on reset added. The first (pull-down unused pads, reset pad only) gave 23,534
cells, 26,035 logic instances, setup +0.020 ns and hold +0.060 ns with the same
`check_drc` and connectivity markers. The worst path is register-to-register in
both runs (the reset paths have 4.7 ns of slack), so the slack differs because the
placement and optimisation came out differently, not because of the added gate.

The frame's `vccd1`/`vssd1` pins show as unconnected in Innovus: the connection
blocks' GDS joins them to the core ring, and their LEF holds only an obstruction.
LVS on the merged GDS confirms the join (below).

## Sign-off

`signoff/` wraps the chip flow's scripts (`ASIC_ours/Cadence/signoff`, whose README
explains them) for the wrapper. `signoff/run_chain.sh <build tree> $R` runs them all in
order on a build (its header has each step's time, memory and pass; in lanes, with a
verdict: "The chain in lanes" below); one by one, with run output outside the repo, in
any directory `$R`:

```
signoff/run_stream_out.sh $R/stream PDK_ROOT=<sky130A directory>   # merged GDS + netlists, ~1 min
../Cadence/signoff/run_chip_drc.sh $R/stream/openframe_project_wrapper.gds \
        openframe_project_wrapper $R/drc               # Pegasus DRC, ~1 min
signoff/run_scan_check.sh $R/scan                      # scan chains, gate-level shift test, ~3 min
python3 signoff/reset_struct_check.py $R/scan/net/openframe_project_wrapper.sim.v   # reset and test-mode capture path, structure
signoff/run_sta.sh $R/sta                              # timing in every view; slow-cold set-up at 100 ns; the comparator gates; ~8 min
signoff/run_lec.sh $R/lec both                         # equivalence: RTL to synthesis, synthesis to routed, ~8 min
NET_DIR=$R/scan/net signoff/run_atpg.sh $R/atpg        # Modus stuck-at ATPG, every test simulated with SDF at two corners, about 8 min of tool time
NET_DIR=$R/scan/net signoff/run_adc_scan_test.sh $R/adcconv   # ADC: 16 conversions, 6 calibrations through scan, ~5 min
signoff/run_ir_drop_analog.sh $R/irdrop_analog          # the ADC's rails and reference at the measured currents, one CPU, ~14 min
signoff/run_signal_reff.sh $R/signal_reff               # the ADC inputs' route resistance, pad pin to macro pin
klayout -b -r signoff/antenna_adc.py -rd gds=$R/stream/openframe_project_wrapper.gds \
        -rd out=$R/antenna_adc.txt                     # antenna ratios in and round the ADC macros, ~5 min
signoff/run_antenna_chip.sh $R/stream/openframe_project_wrapper.gds $R/antenna_chip   # the whole chip, ~25 min
klayout -b -r signoff/adc_macro_gds_check.py -rd gds=$R/stream/openframe_project_wrapper.gds \
        -rd out=$R/adc_macro_gds.txt                   # the macros in the GDS: fill blocks, cell names, gaps
signoff/run_lvs.sh $R/stream $R/lvs/run1               # Pegasus LVS, ~1.5 min
signoff/lvs_port_ties.py $R/stream/openframe_project_wrapper.pg.v \
        $R/lvs/run1/openframe_project_wrapper.lvsrpt.shorts
CF_PRECHECK=<cf-precheck checkout> GOLDEN=<openframe_project_wrapper_empty.gds> \
signoff/run_precheck_native.sh $R/stream/openframe_project_wrapper.gds $R/precheck

# ChipFoundry's own precheck (needs Docker and their `cf` tool):
signoff/make_cf_project.sh $R/stream <project_dir>     # their template's layout
cf setup --only-pdk --project-root <project_dir>       # once: their PDK copy
cf precheck --project-root <project_dir>
```

Use a new `$R` for each run: `run_scan_check.sh` reuses a netlist it finds in its
output directory. (`run_sta.sh` removes an earlier run's summary first; several
runners move an existing output directory aside.)

### The chain in lanes, its verdict, and what each check expects (8 Dec 2026)

The chip is built in variants (four or six converters, several memory arrangements,
with or without the flash read block), so no check may carry a count of its own.
Each check that counts or names something takes its expectation from the
configuration, prints it, and fails on a difference. The one place is
`signoff/adc_macros.py`: the converters of the build (the build's own record
`Cadence/outputs/of_adc_macros.txt` when the flow wrote one, else as `config.tcl`
resolves them: `adc_instances` names of `adc_macros` for the first sensing peripheral
and, with `adc_2nd 1` and a tree whose RTL has it, the second peripheral's two), how
they are spread over the peripherals (`groups`: 4, or 4 2), and the pads of each
converter's inputs (`pads`).

The configuration is the BUILD's, not that of the tree the scripts are run from. Every
`run_chain.sh` begins with `signoff/build_config.py`, which reads what the build under
check is made of from the build's own records and stops the lane if they contradict
each other: the 512-word block's hardening from the database's own
`libs/lef/DFFRAM512x32.lef` (its SIZE line, the test `config.tcl` applies), cross-checked
with the synthesis log's echo of `of_dffram512` and with the tree; the macro of each
converter from `outputs/of_adc_macros.txt`; the memory arrangement from
`outputs/of_mem_config.vh` and the switches of the build tree's `rtl/sl_sram_dffram.v`;
the flash read block from the wrapper's `localparam OF_HARDEN_XIP` and the second
peripheral from `OF_HARDEN_ADC2ND`. The steps then take the block's views
(`OF_DFFRAM512`), the macro list and the expectations (`OF_BUILD_OUTPUTS`) from those
records. So a chain run with a newer tree's scripts on an earlier build's database
(`CHAIN_DB=<database>`; the outputs and the flow directory follow it) judges that build
as it was built. Only the stream-out stays with the build's own tree: it refuses a
database whose build inputs are not its checkout's.

| Step (`<out>/<step>.out`) | What it expects | A difference it now catches |
| --- | --- | --- |
| `config` (`build_config.py`, the head of every lane) | the build's records agree with each other and, for the tree's own build, with the tree; the released block's views are where `DFFRAM512_ROOT` says | a database checked against another build's configuration; LVS taking a block's pins from the other hardening's LEF |
| `census` (`block_census.py`, after the stream-out) | the netlist's ADC macros are the build's, converter by converter and peripheral by peripheral; each memory region holds exactly the blocks, or the flip-flops (32 a word), its records give; the flash read block and the second peripheral are there exactly when the build's switches say so; every flop that is not a scan cell is the reset hold register's (64), the configuration block's (6) or a flip-flop memory array's; at every macro with the zero on the input side (`sar_macro_z` kinds) `samplep` and `samplez` are each driven by one two-input AND gate of the macro's own `sample` net and a flop's output, through buffers only, in the routed netlist and in the synthesis netlist (`sample_struct_check.py`); `CENSUS_EXPECT="<cell>=<n> ..."` adds more | a memory that fell back to another arrangement; logic the scan set-up did not bring onto a chain (the scan check follows scan cells only); an enable rebuilt by a tool from other nets, which could move where `sample` does not (the `sampleedges` step judges the edges' times, this their source) |
| `lvs` (`check_macro_supplies.py`), `lvsfull` (`lvs_isolate_macros.py`) | as many placements of each macro kind as configured; each supply pin on its rail; the substrate marker over every macro | a macro left without the marker; a kind too many |
| `antenna` (`antenna_adc.py`), `macrogds` (`adc_macro_gds_check.py`) | the placements per kind; the known item per macro kind (a kind without an entry has none: every net of it over a limit fails) | a macro the check did not find, and so did not check |
| `antchip` (`antenna_chip_judge.py`) | in each hard block exactly its recorded items (`antenna_chip_known.json`, `antenna_chip_known_adc.json`; DFFRAM512x32 by the hardening the database holds); a block without a record: none; nothing in our routing; no item of a memory block over twice its limit (`MEMORY_LIMIT_FACTOR`, default 2; `none` judges by the records alone and does not pass the verdict) | a new block or macro kind with items nobody judged; a memory block that does not meet the hardened chip's criterion |
| `scan` (`scan_membership.py`, `tb_scan_gl.v`) | the chains of synthesis's report, flop for flop; the scan cells on no chain are exactly the build's list (`build_config.py offchain`): the mode-capture block's 16 and, for each flip-flop memory kept off the chains, its address register by name and width (8 cells for 256 words: synthesis uses their scan multiplexer as the register's enable) | a scan cell stitched nowhere, by name |
| `rom` (`run_romcheck.sh`) | the image's sha256 is the recorded one; every word of the synthesised ROM (as many as its address width gives) equals the image | a ROM that changed without its record |
| `adcscan` (`adc_scan_map.py`, `tb_adc_scan.v`) | the macros are the configuration's; one run per sensing peripheral, each with its converters enabled | a peripheral that was never exercised |
| `sta` (`run_sta.sh`) | one comparator clock gate per converter, each with its check lines; one ADC clock divider per sensing peripheral; every expected view | a gate or a divider that was not timed |
| `io`, `iojudge` (`io_timing_summary.py`) | a table, and on a chip with the flash read block one judged line: clock to `gpio_out[40]`, the output pad (15 ns into 90 pF), the flash's clock to output (7 ns), the board (1 ns), the input pad (2.1 ns) and the set-up of `gpio_in[42]` within the board's 100 ns period; the same sum against the 50 ns constraint clock and the system clock it allows | a read from the flash that cannot close on the board |
| `sampleedges` (`run_adc_sample_edges.sh`) | at each macro with the zero on the input side (`sar_macro_z` kinds) the falling edges of `sample`, `samplep` and `samplez` within 5 ns of each other in every view, and the order they come in (the measurement script comes with the first build that has such a macro); `NONE`, with no run made, on a build without one | the two enables ending the sampling apart from the core's own switch |
| `sigreff`, `iranalog` | one row per configured converter, each input on its pads (16/17, 16/17, 12/13, 12/13, then 22/23 and 10/11); as many macros in the rail analysis as configured; limits 3.5 mV per net, 7 mV with the pad, 10 ohm reference and supplies | a converter on the wrong pads; a macro that drew no current |
| `lvs`, `lvsfull`: the extraction (`lvs_stamping.py`, run by `run_lvs.sh`; `lvsjudge` reads runs already made) | no stamping conflict in any cell of either run (none is known: with the macros as black boxes only the core's taps are extracted; in the full run the substrate cut round each macro keeps the analog ground's taps on a region of their own), no extraction error; other warnings listed by class | two nets joined through a well or the substrate, which the comparison's `MATCH` does not show (a tie on the wrong net, a macro left without its cut, two supplies in one well) |
| `drcclass`, `fillclass` (`drc_classes.py`) | no REAL rule in our routing; in standard-cell layout only the library's own `CDR.li.5` and `licon.8a`; inside blocks only the memory and connection blocks' known rules; after the fill every windowed density rule passes | a new rule, or a known rule in a new place (the DRC's own status is 1 on every build) |
| `fillmacros` (`fill_in_macros.py`, run by `fill`) | on the filled layout, in every ADC macro's box: no fill shape under a fill block of its own layer, and no fill poly over drawn diffusion or drawn poly over fill diffusion (reported: the fill under no block by layer; the met5 fill where a macro blocks met4 and not met5; a place a macro's builder named, such as `sar_macro_g`'s lift row, with the fill and the new devices in it) | a fill block that was not read; a device made by fill, which the LVS, run before fill, would not see |
| `atpg` (`atpg_cutpoints.py`, `atpg_ffmem.py`) | one stand-in per configured converter; one block per sensing peripheral; a flip-flop memory's cells set apart from the fault model exactly as its size predicts; every generated test simulated | a converter whose decision ATPG saw as unknown; logic hidden in the memory's exclusion |
| the precheck (`run_precheck_cf.sh`: `cf_blackbox.py`, `oeb_expect.py`) | every ADC macro of the netlist has a black box that is its LEF's pin list; the output-enable report has no error, the analog pads are the configuration's, and each pad has exactly its known warnings | a pad whose configuration changed by accident (the shuttle's own check passes with any warnings) |

`signoff/chain_verdict.sh <out>` reads the result: one line per step, from the status
file and from the pass mark in the step's own output (a tool that ended with status 0
without judging does not pass), then `CHAIN: PASS`, `FAIL` or `INCOMPLETE`.
`--before-submission` requires only what nothing may be sent without (below).

The steps need not run one after another. With `CHAIN_JOIN=1` several `run_chain.sh`
share one output directory, each with its own steps; `wait:<step>` holds a lane until
a step of another lane has passed; `CHAIN_LOCK_INNOVUS=innovus2` and
`CHAIN_LOCK_XCELIUM=xcelium2` give a lane the second lock of a pair. No step holds
one tool's lock while it waits for another's: a step with one tool runs under that
tool's lock, and the steps with two (`scan`: Innovus for the netlist, then the
simulator; `lec`: Conformal, Innovus, Conformal; `atpg`) take each lock for that
tool's run only, so that a slot is free again before the next is waited for. The lanes
(`$T` the build tree, `$O` a new directory per build; `DRC_MIN_FREE_GB=12` in the
environment so that neither DRC waits for 20 GB):

```
export CHAIN_JOIN=1 DRC_MIN_FREE_GB=12
signoff/run_chain.sh $T $O stream lvs drc lvsfull fill                 # P: the stream-out, then Pegasus (one lock)
signoff/run_chain.sh $T $O scan rom reset adcscan sta io holdwhatif    # A: the Innovus lock
CHAIN_LOCK_INNOVUS=innovus2 CHAIN_LOCK_XCELIUM=xcelium2 \
    signoff/run_chain.sh $T $O reff lec                                # B: the second Innovus lock
signoff/run_chain.sh $T $O wait:stream antenna                         # K1: KLayout
ANTENNA_JOBS=4 signoff/run_chain.sh $T $O wait:stream antchip          # K2: four KLayout runs, about 3 GB each
ATPG_TIMEOUT_H=10 signoff/run_chain.sh $T $O wait:scan atpg            # ATPG (atpgfull and atpgadc: its halves, for two lanes)
PRECHECK_PDK_FROM=<an existing project's dependencies> \
    signoff/run_precheck_cf.sh $O <new project directory> <new staging directory>   # the shuttle's precheck
signoff/chain_verdict.sh $O
```

The short verdicts can be run again on an earlier run's outputs with a newer tree's
judges (`census`, `antjudge`, `iojudge`, `drcclass`, `fillclass`, with `CHAIN_JOIN=1`,
`CHAIN_DB=<that build's database>` and that run's `$O`): the earlier output file is
moved aside, the new status line is the one the verdict reads.

One after another the chain took 110 minutes on build 7 (8 Dec, a loaded machine:
stream 1, lvs 2, lvsfull 2, antenna 4, antchip 17.5, scan 2.7, adcscan 0.4, lec 4,
sta 9.5, the input check 1, the rail check 17, drc 6 and fill 25, of which 18 were
waiting for 20 GB to be free, the hold what-if 19). By those step times the lanes are:
P about 18 minutes (lvs 10 GB, lvsfull up to 12, fill 9; 8 Pegasus threads a run),
A about 34 (the hold what-if last; 6 GB), B about 22 (5 GB), K1 4 (5.3 GB), K2 not
yet timed on the chip (one run of every stage: 17.5 minutes, 2.9 GB; in four groups it
gave the same counts and records on a macro's layout). The bound is Innovus: 56 minutes
of it on two locks. About 45 GB if every lane peaked together; the lanes have not yet
been run side by side on a build, so 35 minutes is a sum of measured steps, not a
measurement. More Pegasus threads buy little: the chip DRC of build 7's layout took
1 min 52 s with 8 threads, 1 min 25 s with 16 and 2 min 4 s with 32 on the loaded
machine, with identical results; the runners keep 8 (`CHAIN_DRC_ARGS`, `CHAIN_LVS_ARGS`,
`CHAIN_FILL_ARGS` take `--dp <n>`). The DRC, the fill's DRC and the precheck each wait
for free memory before they start, so under pressure the lanes fall back to one after
another instead of failing. One chain run leaves 4.7 GB (the fill 2.0, lvs 1.0, the
stream-out 0.7).

What must have passed before anything is sent: the stream-out with its census, the
black-box LVS with the macro supplies and the port ties, both antenna checks, the scan
check, the ROM read-back, the reset structure, the ADC scan test, the equivalence
checks, the timing verdict, the input and rail checks, the DRC classes, and the
shuttle's precheck with the output-enable list (131 minutes one check after another
on build 6: the long pole, so it starts the minute the LVS has passed). What may end
after: the transistor-level LVS of the macros (two minutes: in practice it is there),
our own fill (a what-if: the shuttle fills), ATPG and the hold what-if.

Without ATPG the chain still shows, on the routed netlist: every scan chain shifts
exactly its length with the scan entry as on silicon and holds the flops synthesis
gave it; no scan flop is off the chains; the scan-out pads drive; SE alone shifts
nothing after a functional reset; every reset source recovers the chip from scan and
from each test mode; each sensing peripheral converts and calibrates through capture
clocks with its comparators mocked; and the timing verdict covers shift and capture,
set-up and hold, at three corners. ATPG adds the stuck-at coverage figure (floors
95 % for the chip, 99 % for an ADC block) and the patterns simulated with the slow
and the fast-cold delays. No function of the chip depends on it.

How the ATPG step runs since 8 Dec (`signoff/run_atpg.sh`). It took about an hour, and
nearly all of that was two simulations of the ADC block's tests with every bit shifted
through the scan pins, one SDF corner after the other (27 of 33 minutes on build 6; the
tool itself generates the whole chip's 500 tests in under a minute). Now every test is
simulated with parallel scan load (the flops loaded and unloaded directly, so a test
costs its capture cycles: the ADC block's 74 tests are 898 cycles, under a minute), and
the first tests are also simulated serially, every bit through the scan pins (three for
an ADC block: the scan chain test, which shifts both transitions through every flop of
every chain, and two logic tests with their load, capture and unload hand-overs: 8601
cycles, three to five minutes on a loaded machine). Both sets run at both corners, the
corners side by side, each simulation under the first simulator licence slot it gets.
The verdict is as strict as it was: the coverage floors, every generated test simulated
(the count is compared), no miscompare, no corner left out. On build 7's routed netlist the whole step passes in 17
minutes on a loaded machine, about 7 of them the tools' own time and the rest waiting
for a simulator slot: the chip 518 tests at 98.82 %, 4904 cycles a corner; the ADC block
74 tests at 99.98 %, 898 cycles a corner, and its first three tests serially; no
miscompare anywhere. The same tests simulated on a copy of the netlist with one gate of
the ADC block changed fail in the parallel set (13 failed tests, 41 miscompares at each
corner). A simulation takes the simulator lock its lane has (`CHAIN_LOCK_XCELIUM`); two
corners run side by side only when `ATPG_XCELIUM_LOCKS` names two locks.

A memory built from flip-flops is off the scan chains, and scan can neither load nor
observe it: left in the whole-chip ATPG, the 256-word data memory is 110,000 faults no
scan test can reach, and the coverage stops near 67 %. `signoff/atpg_ffmem.py` gives it
the treatment a memory block has always had, openly: the storage flops, their clock
gates and the read multiplexer (found by the wiring: the cells between the storage
flops and the 32 read-data nets) are set apart from the fault model by a fault rule,
counted, and checked against the memory's size so that nothing else can hide in the
exclusion (the storage flops must be exactly the records' 32 a word; every cell of the
read multiplexer and of the write paths is verified after the search; an ordinary cell
put into either set fails; the tool must have taken out exactly the rule's instances and
the predicted faults, 2 a connected pin). The write paths into the array, the address
register with its decode and the pins that take the read data stay in the fault model
and their coverage is printed apart. The floor of 95 % is judged on the tool's own
test-mode figure, as for a chip with memory blocks, whose write-side logic the tool
holds inactive in the same way; the figure with the write paths counted in is printed
beside it and has no floor. The tool generates on a copy of the netlist in which the
storage flops are black boxes (on the netlist as it is the generation does not end in
15 minutes); every test is simulated on the true netlist, the first two serially as
well. On the synthesis netlist of build 10 (Modus only, no routed netlist yet): 14,688
cells and 109,888 faults set apart, to the fault as predicted; 98.58 % by the tool's
figure, 95.92 % with the write paths (7,786 faults, none testable by scan) counted in;
the address decode 15.5 % tested. What tests the array, its write paths, the rest of
the decode and the read data is what tests the memory blocks: the boot ROM's read-back
sum of the program it loads (the instruction memory), the firmware memory test and the
gate-level runs: a functional test, not a scan test. (Putting the array on the scan
chains instead, which would test those faults by scan, is being tried behind a switch of
its own and is not merged as this is written.)

`run_stream_out.sh` has no default for `PDK_ROOT=` and stops without it: it merges
the standard cells' GDS from that PDK copy. For the ChipFoundry run it is
`<project_dir>/dependencies/pdks/sky130A`: their LVS compares against their PDK
copy's standard-cell netlists, and five cells (`conb_1` among them) differ in
layout from older PDK copies. The LEFs are identical, so place and route is
unaffected.

- **Stream-out** is the chip's, plus the two connection blocks' GDS and the die box
  on 235/4 (prBoundary), which ChipFoundry's density check takes as the chip area.
  The GDS of the 28 Nov build is 357 MB (58 MB gzipped), with one top cell.
- **Scan chains** (`run_scan_check.sh`, `../sim/tb_scan_gl.v`): a unit-delay
  simulation of the routed netlist enters scan mode as on silicon (TEST held high
  through reset, which sets `cfg_scan`), shifts a pseudo-random stream through every
  chain and requires each scan-out pad to give its scan-in back delayed by exactly
  the chain's length (from synthesis's scan-chain report), with the pad's driver on
  (and on GPIO 0 and 8, whose output enable is always on, drive mode 110). It then
  resets with TEST low and checks that SE alone shifts nothing. Before the
  simulation, `scan_membership.py` traces every chain through the routed netlist and
  requires exactly the flops synthesis put in it, and `chain_ACCEL` to be the
  accelerator subsystem only (P&R's scan reorder swaps flops between the chains of
  one partition; `dft_setup.tcl` gives `chain_ACCEL` partitions of its own).
  *Shows:* every chain shifts end to end on the routed netlist with its synthesised
  length and members, and SE does nothing outside scan mode. *Does not show:*
  capture, any timing (unit delay, no SDF, GPIO 20 and 38 pulsed together), or the
  order of the flops in a chain. The report must list four chains (`SCAN_CHAINS`).
- **Timing** (`run_sta.sh`, `sta_signoff.tcl`): worst slack and failing endpoints in
  every active view: set-up at slow, typical and scan shift; hold at cold, fast,
  typical, slow, slow and cold, and scan shift. The functional constraints
  (`Cadence/inputs/constraints.sdc`) hold `cfg_scan` at 0, so the scan-out muxes and
  the DFT clock muxes are out of the functional analysis. Scan shift has its own
  constraint mode (`constraints_scan.sdc`, views `scan_shift_setup`/`scan_shift_hold`
  in the MMMC file): `cfg_scan`, TEST and SE at 1, the two tester clocks at 10 MHz, so
  place and route also fixes the shift paths' hold. *Shows:* no failing endpoint in
  any of those views, with the margins the database stores. Since 8 Dec it also
  makes the slow-cold hold view a set-up view and judges it at the board's 100 ns
  (one clock source latency for both edges; the 50 ns figures as information),
  names the comparators' clock gates with their checks in every view (hold +0.3 ns
  or more in the functional views), writes the per-check-type reports, and times
  scan capture hold at three more corners (ss 100 C, ss -40 C, tt) beside the
  flow's two capture views. A view with no timed path fails, and an earlier run's
  summary in the same directory is removed first. *Does not show:* the design-rule
  checks other than max_transition (`timing_summary.rep` reports them; the
  exit status ignores them).
- **Equivalence** (`run_lec.sh`, Conformal): `lec1` compares the RTL with the
  synthesis netlist (Genus' dofile), `lec2` the synthesis netlist with the routed
  one, both with `cfg_scan` held at 0. *Shows:* in functional mode the netlists do
  what the RTL does, every output compared (the scan-out pads' functional values
  included), so scan insertion and the scan reorder changed no function; it covers
  all the logic, not only the paths the simulations exercise. *Does not show:* scan
  mode, or a test-mode gate on a reset path (`cfg_scan` at 0 makes such a gate
  transparent). A stage fails on non-equivalent, aborted or unknown points and on a
  gate-level key point left not mapped; `lec_summary.txt` lists the unmapped points
  by side and class.
- **IR drop on the ADC's supplies** (`run_ir_drop_analog.sh`,
  `Cadence/scripts/ir_drop_analog.tcl`): static drop and effective resistance from
  the wrapper's pins to the macros on the nets their `vdda`, `vssa` and `vref` pins
  are on (`vccd2`, `vssd2`, `analog_io[15]`), each source on its own pad's pins. The
  macros' library has no power data, so their currents are inputs: by default the
  measured averages at the fastest legal rate, rounded up (0.0002 mA from `vdda`,
  0.0035 mA from the reference, per macro). *Shows:* each net's static drop against
  3.5 mV, and the reference's drop, the ground's rise and the pad resistor's share
  (150 ohm x the macros' current) together against 7 mV (half an LSB of gain); the
  pin-to-pin resistance from each supply's pad pin to each macro against 10 ohm
  (the reference: the bound of the 8 Dec decision; `vccd2` and `vssd2`: what the
  macros' own 245 pF refill through in 2.5 ns). An empty analysis fails: every
  source placed, the current taps and instances matched on all four macros, a
  drop above 0.
  *Does not show:* dynamic drop at a decision (the transistor-level benches cover
  it), the frame's pads, bond wires and package. Exit 0 within the limits, 1 over
  them, 2 if the analysis did not finish or the rail tool reported a failure. It runs
  on one CPU (about 14 minutes): with several, the tool's report task trips on the
  "[15]" in the reference net's name (PRL-404), which now counts as a failure.
- **LVS** uses the frame's supply names. Each frame supply has several pins on the
  wrapper's edge that the frame joins outside it, so texts of one supply name count
  as one net; the core grid has no text of its own and gets its name only through
  the metal from a frame pin.
- **Port ties.** Each pad's static configuration ports are wired straight to that
  pad's `gpio_loopback_one`/`zero` port, with no device on the wire. Pegasus cannot
  compare such wires: it lists them as label shorts and still reports MATCH.
  `lvs_port_ties.py` compares them with the netlist's `assign` statements.
- **`run_precheck_native.sh`** runs the checks of ChipFoundry's precheck that need
  only KLayout and Magic, with cf-precheck's own decks and command lines, without
  Docker. Run one check at a time on a shared machine (`klayout_beol` holds 9 GB).
  The decks are those of the checkout in `CF_PRECHECK`: use the version the
  container runs. The native results of 28 Nov used 1.3.7's decks; 1.4.0's FEOL
  deck (release 2026.11.05) has rules 1.3.7's did not (`lvtn.ENC.2`, and poly
  contacts touching p+ implant under `MR_licon.SP.6`). The script does not run
  1.4.0's two new checks (below).
- **`cf precheck` 1.4.0** (ChipFoundry's container image as pulled on 5 Dec) runs
  14 checks: the 12 of the table under "Sign-off result (10 Nov 2026)", and two new
  ones. `openram_sram_check` fails a layout that has any cell whose name contains
  `openram` or starts with `sky130_sram_`: ChipFoundry no longer accepts OpenRAM
  memories, and this chip has none since 16 Nov (see "Memories"). `rom_image_check`
  requires ROM images for any `CF_ROM_SYNC_core` cell; the boot ROM here is
  standard cells, not that block. No cell of the 28 Nov stream-out matches either
  check's names (checked by cell name on 5 Dec). The image has only a `latest` tag,
  so a later run may get a newer precheck: note the version each log prints.
- **`make_cf_project.sh`** lays a stream-out out as ChipFoundry's template does,
  with the inputs in `cf/` that their Magic/netgen LVS needs:
  - `lvs_config.json`: the three DFFRAM blocks and the ADC macros as abstracts (black
    boxes; `make_cf_project.sh` writes the project's list from the macro cells the
    netlist instantiates: `sar_macro`, `sar_macro_hv`, their `_r` variants, or the
    earlier `sar_afe`), the
    connection blocks flattened, and `"EXTRACT_TYPE": "analog"` as in their
    template, which joins same-named top-level supply pins. Without that line the
    core supplies come out as `vccd1_uq0` and nothing downstream finds them.
  - `macros_blackbox.v`: port-only modules for those macros (the three DFFRAM blocks,
    the four new ADC cells and `sar_afe`). They must be Verilog with bus ranges; a
    SPICE stub gets the buses reversed.
  - the flat netlist (`.pg.flat.v`): their hierarchy check compares the netlist's
    module hierarchy with the layout's, and the layout is flat.
  - `cf_relabel_gds.py`: the ADC macros' bus texts are `ctln<7>` in their GDS and
    their tools need `ctln[7]`; the submitted GDS is a copy with those texts (52 per
    macro) changed in every ADC macro's top cell and nothing else.
  - `cvc.power.openframe_project_wrapper`: cf-precheck's default plus lines that
    declare the macros' outputs as driven (the DFFRAM blocks' `Do0`, the ADC macros'
    `latch_out`, and `sar_afe`'s `outp`/`outn` for the layouts built on it). With it their electrical-rule
    check (CVC) reports 0 errors; without it, 516 floating inputs, which are
    exactly the gates fed by the black boxes' outputs. cf-precheck (1.3.7, and
    1.4.0 still) does not read a project power file, so in the precheck the
    floating inputs remain as a warning that does not fail the check; the file is
    for running CVC by hand.

### Sign-off result (10 Nov 2026)

| | |
| --- | --- |
| Stream-out, `check_gds.py` | PASS: 208 masters, none empty; 913 pin labels, all on metal; 36 of 36 ADC macro pins and every used SRAM pin reached by routing |
| Perimeter against ChipFoundry's empty wrapper | identical outside the die boundary on met2 and met3, drawing and pin |
| Pegasus DRC (Cadence sky130 deck), before fill | nothing in our routing: 15 rules fire only inside the SRAM macro, `CDR.li.5` and `licon.8a` only inside standard cells, as on the chip |
| Density, before fill | every maximum passes; the minimum-density rules fail (met1 19.8 %, met2 9.6 %, met3 3.9 %, met4 27.1 %, met5 25.9 %), as expected without metal fill |
| Pegasus LVS | MATCH, 201 of 201 cells; SRAMs and ADC macro as black boxes |
| Supplies in the extracted layout | core grid and SRAMs on `vccd1`/`vssd1` (through the connection blocks); ADC macro `vdd` on `vccd1`, `vdda` on `vdda1`, `vss` on `vssa1`, `vref` on `analog_io[15]`, `vinp`/`vinn` on `analog_io[16]`/`[17]` |
| Port ties | PASS: 507 ties in 88 groups (two constants for each of 44 pads), the same in netlist and layout |

ChipFoundry's checks. The same outcomes from the native run (cf-precheck of 28 Oct
2026, KLayout 0.30.9) and from `cf precheck` in their container (cf-precheck 1.3.7);
LVS and the output-enable check only in the container:

| Check | Result |
| --- | --- |
| `topcell_check`, `illegal_cellname_check` | PASS |
| `xor` against `openframe_project_wrapper_empty` | PASS, 0 differences |
| `klayout_feol` | FAIL, 29: 28 inside the SRAM macro (`MR_psdm.SP.1` 25, `MR_licon.SP.6` 3), 1 inside the ADC macro (`MR_capm.SP.2`) |
| `klayout_beol` | FAIL, 522, all inside the SRAM macro (`MR_mcon.CON.10` 520, `m2.2` 2) |
| `klayout_offgrid` | PASS |
| `klayout_met_min_ca_density` | PASS: clear area li1 65.4 %, met1 80.1 %, met2 90.4 %, met3 96.1 %, met4 72.8 %, met5 74.1 % (minimum 40 %) |
| `klayout_pin_label_purposes_overlapping_drawing`, `klayout_zeroarea`, `spike_check` | PASS |
| `lvs` | PASS: hierarchy check passed, "Circuits match uniquely", SRAMs and ADC macro as abstracts; 49 min, of which Magic's single-threaded extraction of 1.5 M instances is most |
| `oeb` | PASS |

ChipFoundry's own unmodified template passes `lvs` and `oeb` in the same container
in about a minute, which is a useful first test of an installation.

Nothing is flagged in the routing or the standard cells. The two failures are in
macros:

- **SRAM.** `sky130_sram_8kbyte_1rw_32x2048_8` (OpenRAM) has contacts not covered by
  li1 in its replica columns and bit cells, implant spacings under 0.38 um in its
  delay chain and predecoders, and one met2 spacing. The Cadence deck reports the
  same rules inside the macro with the same counts (`CDR.mcon.cover.1` 520,
  `CDR.psd.2` 25, `CDR.m2.2` 1). ChipFoundry's deck has an
  `sram_exclude` switch for the implant rules, which their precheck leaves off, and
  no exemption for the contact rule, so this macro cannot pass their precheck as it
  runs today. Their knowledge base offers their own SRAM through their IP manager
  (`CF_SRAM_1024x32`). Whether they waive OpenRAM-internal results is a question for
  ChipFoundry.
- **ADC macro.** In `sar_afe__bootstrap_sw` a separate met3 via landing at local
  (0.06-1.26, 18.675-19.59) is 0.75 um from the bottom plate of the top MIM capacitor
  as the deck defines it (capm outline grown by 0.14 um); the deck wants 1.2 um
  between a bottom plate and any met3 not connected to it. The landing is 0.89 um
  from the capm itself, so the deck's 0.5 um rule for capm against unrelated met3
  passes, and the Cadence deck does not flag the spot.

## Gate-level simulation

`sim/` runs the routed netlist under the SoC Labs testbench with Xcelium. The
testbench (`nanosoc_tb_GATE.v`), the software build, the program upload over the
host link and the pass message are those of the RTL simulation (`make run_xr`), so
the two logs compare line for line.

```
# 1. netlist and SDF from the routed database (Innovus, about a minute)
innovus -stylus -no_gui -batch -execute "set DB <signoff db>; set OUT $R/simnet" \
        -files sim/write_sim_netlist.tcl
# 2. simulate (seconds)
sim/run_gl_sim.sh $R/simnet $R/sim_gl hello            # unit-delay cells, power-aware
sim/run_gl_sim.sh $R/simnet $R/sim_gl_sdf hello sdf    # the netlist's delays (slow corner), 30 ns clock
SMALL_SW=1 sim/run_gl_sim.sh $R/simnet $R/sim_gl adc_trigger_test   # a project test, built to fit
# 3. the same with the memory blocks as their gate netlists and their own SDF
#    (pre-hardened DFFRAM only; ./fetch_dffram.sh --sim first; about a minute for hello)
MEM_GATES=1 SDF_CORNER=slow sim/run_gl_sim.sh $R/simnet $R/sim_mem hello sdf
MEM_GATES=1 SDF_CORNER=fast SMALL_SW=1 MAKE_ARGS=PROJ_SW_DIR=$PWD/sw/testcodes \
        sim/run_gl_sim.sh $R/simnet $R/sim_mem of_mem_test sdf
# one memory block on its own, gate netlist + SDF, random traffic
sim/run_dffram_gl_unit.sh $R/unit 512 slow
# 4. the board's flash (see "Booting from the board's flash"): the program in the
#    flash only; written through the chip first; and with no host connected
FLASH=boot sim/run_gl_sim.sh $R/simnet $R/sim_flash hello
FLASH=prog sim/run_gl_sim.sh $R/simnet $R/sim_prog hello
FLASH=boot NOHOST=1 sim/run_gl_sim.sh $R/simnet $R/sim_nohost hello
# 5. any of these on the wrapper's RTL in place of a netlist (no netlist directory needed)
RTL=1 FLASH=boot sim/run_gl_sim.sh - $R/sim_rtl hello
# 6. the chip inside ChipFoundry's own frame RTL with the open PDK's pad models: power-up
#    with no button (A), the 1.8 V rails after the frame's power-on reset, then RESET (C).
#    OF_FRAME_RTL is their frame (not in this repository: from their precheck image,
#    docker run --rm chipfoundry/mpw_precheck:latest tar -C /opt/caravel -cf - verilog/rtl)
OF_FRAME_RTL=<dir>/verilog/rtl sim/run_frame_sim.sh $R/simnet $R/frame A C
# 7. power: the ADC's supply or reference missing; the 1.8 V rails up after the frame's
#    power-on reset, RESET pressed at 50 us
sim/run_supply_missing.sh $R/supply $R/simnet
XRUN_OPTS="+define+OF_VCCD_LATE_NS=2000 +define+OF_RESET_PRESS_NS=50000" \
        sim/run_gl_sim.sh $R/simnet $R/late hello
# 8. UART2 receiving from a sender 3 % fast and 3 % slow; the board with every
#    floating header pin at 0
RX_SCALE=0.97 RX_ONLY=1 sim/run_uart2_rx.sh $R/uart_fast $R/simnet
RX_SCALE=1.03 RX_ONLY=1 sim/run_uart2_rx.sh $R/uart_slow $R/simnet
BOARD_FLOAT=0 sim/run_board_sim.sh $R/simnet $R/board0
```

`SDF_CORNER` is `slow` (the default), `typical` or `fast`: the SDF holds the three
as each delay's three values.

`SMALL_SW=1` builds the program as "Firmware size" describes; without it a project
test needs `MAKE_ARGS=TOOL_CHAIN=gcc` and is too large for the instruction memory.

| File | Does |
| --- | --- |
| `write_sim_netlist.tcl` | Flat netlist with power pins on every cell (no fill, tap or decap cells) and an SDF file with the fast, typical and slow corners as each delay's three values. Flat, so that no module name can clash with a testbench model: the hierarchical netlist still has modules named like RTL ones. |
| `nanosoc_chip_pads_openframe.v` | A module called `nanosoc_chip_pads`, which is what the testbench instantiates: the netlist inside a model of ChipFoundry's frame (44 pads, loopback constants, reset pad, power-on reset). It preloads the instruction memory from `image.hex` as the RTL run's preload does, and checks every pad's static configuration against the pad map once reset is over. |
| `openframe_gl.flist` | The file list: testbench and verification IP, the frame model, the netlist, the standard-cell, SRAM and ADC models. |
| `spiflash_model.v` | A model of the board's SPI flash, on GPIO 36, 37 and 39-42 in the frame model: read, program, erase, ID, power-down. |
| `openframe_rtl.flist`, `genus_flist_to_xrun.py`, `openframe_project_wrapper_rtl.sv` | For `RTL=1`: the same testbench and frame model around the wrapper's RTL, from the file list synthesis reads. |
| `sdf_flat_names.py` | Rewrites the SDF's instance names for the flat netlist (below). |
| `run_gl_sim.sh` | Runs it. Exits 0 only if the test passed, the frame model and the ADC macros' model reported no error, the ADC lane and glitch checks found nothing and, with `sdf`, the whole SDF was applied. |
| `adc_lane_check.py` | Every ADC sample word the program printed against the codes the macros' models converted (`+sar_macro_report`): each lane must hold its own converter's code from one capture. The frame model gives each converter its own input frequency (5 kHz + 700 Hz per converter; `OF_ADC_LANES_SAME` keeps them equal), so a dead or swapped converter fails. |
| `adc_glitch_mon.sv`, `adc_glitch_check.py` | Bound into every macro model: runt pulses on the comparator clock, X/Z on an input, an input change while the clock is high, data glitches. Any count fails the run (`NO_GLITCH_MON=1` leaves it out). |
| `tb_frame.v`, `run_frame_sim.sh` | The netlist inside ChipFoundry's own frame RTL (`caravel_openframe`, its power-on reset, the reset pad and level shifters) with the open PDK's pad models and the development board around it: the logger from the flash, UART2 decoded at 38,400 baud and at -3 % and +3 %, every pad watched for X, the flash pins' timing. Functional pad models and unit-delay cells: no pad or cell delays, no analog or electrical behaviour, no 15 ms power-on reset. |
| `run_supply_missing.sh` | `adc_trigger_test` with `vccd2` (`OF_NO_VCCD2`) and then the reference (`OF_NO_ADC_VREF`) left out: the macros' model must report the fault and the test must still end. |
| `dffram_gl_preload.py` | For `MEM_GATES=1`: writes the tasks that put a word into, or read it from, the 32 storage latches that hold it in a DFFRAM block's gate netlist. |
| `tb_dffram_gl.v`, `run_dffram_gl_unit.sh` | One DFFRAM block on its own as gate netlist plus SDF, against a reference array. |
| `../sw/testcodes/of_mem_test/` | A test program that writes and reads the data memory and both expansion memories with every kind of access (the other programs write a few words of stack). |

Things that are easy to get wrong:

- **The SDF and the flat netlist name instances differently.** Innovus writes
  `u_a/g123` with `/` as hierarchy divider; the flat netlist has one escaped name
  `\u_a/g123 `. Xcelium then finds none of those instances, gives one warning per
  block (`SDFINF`, four in all) and leaves 99.5 % of the cells at zero delay. The
  run still starts and then fails in confusing ways. `sdf_flat_names.py` escapes
  the dividers; `run_gl_sim.sh` fails if any `SDFINF` remains.
- **Power pins.** Without `-include_pg` Innovus still writes power pins for the
  cells that came from synthesis, and none for the ones it added itself. The netlist
  is therefore written with `-include_pg` and simulated with the `USE_POWER_PINS`
  cell models, which also checks every cell's supply connection.
- **The testbench's clock is fixed at 20 ns.** With `sdf` the script makes a copy
  of the testbench with a 30 ns clock, the period the design is constrained to.
- **Timing violations at synchronisers are expected.** The host link's inputs are
  asynchronous to the clock, so the first flop of their synchronisers reports
  setup and hold violations. The run uses `xrun -nonotifier`, which reports
  violations without corrupting state.

### Gate-level result (11 Nov 2026, Xcelium 24.09)

| Run | Result |
| --- | --- |
| RTL `hello` (baseline) | passes at 92.8 us |
| Gate level, unit delay, `hello` | passes; host-link and UART output byte-identical to the RTL run; all 44 pads configured as the pad map says |
| Gate level, SDF (typical, 1.8 V, 100 C), 30 ns clock, `hello` | passes at 267.8 us; 97.5 % of path delays and all timing checks annotated; 146 timing violations, all on the first flop of the host link's two data synchronisers |
| Gate level, `adc_trigger_test`, default build (12 kbytes) | **does not run: the program does not fit** (below) |
| Gate level, unit delay, `adc_trigger_test`, small build (1.3 kbytes, 16 Nov) | **loads and boots, then never ends: the ADC's control logic is never reset** (below) |
| The same with the control logic's 47 flops given their reset values until the first `sar_clk` edge | passes at 656.5 us; all four output logs byte-identical to the RTL run |

**The memories are half the size the RTL says.** Each of the four memory regions
is declared 16 kbytes (`*_RAM_ADDR_W = 14`), but the SKY130 `sl_sram` wrapper
(`nanosoc/asic_lib_tech/sram/SKY130/verilog/sl_sram.v`) instantiates one 8 kbyte
macro and leaves the top address bit unconnected, so the upper half of each region
mirrors the lower half. `hello` is 1 kbyte and runs. `adc_trigger_test` built with
gcc is 12 kbytes: it passes at RTL, where the preload replaces the instruction
memory with a 16 kbyte ROM model, and cannot run on the netlist. Whatever replaces
the OpenRAM macros should be sized from the software, and the wrapper should stop
the build when the macro is smaller than the region.

**The ADC's control logic has no working reset (found 16 Nov 2026).** `sarlogic`
(`analog/cadence/sar_adc/sarlogic/functional/verilog.v`) is clocked by `sar_clk`,
which `sar_adc` divides from the system clock with flops that are reset
asynchronously, so `sar_clk` stands still for as long as reset is asserted. Commit
bf3fd66 changed `sarlogic`'s reset from asynchronous
(`always @(posedge clk or negedge rstn)`) to synchronous (`always @(posedge clk)`).
A synchronous reset needs a clock edge while reset is low, and there is none, so the
block is never reset. In the netlist its 47 flops have no reset pin
(`dfxtp`, where the divider's four are `dfrtn`), and in the gate-level run `sample`,
`ctlp`, `ctln` and the comparator clock stay unknown for the whole test, which then
waits for a conversion for ever. RTL simulation does not show it, because `sarlogic`
also has an `initial` block that sets the same registers at time zero. On silicon
the flops would power up in an arbitrary state, and some states never leave:
`state` 6 or 7 (the `case` has no default), conversion with `mask` zero, calibration
with `trim_mask` zero. Giving the flops their reset values until the first `sar_clk`
edge, which is what the asynchronous reset did, makes the test pass (third row
above; the forcing was a temporary file, not part of `sim/`). The fix belongs in the
RTL: the asynchronous reset back, or a reset held until `sar_clk` has run.
(Fixed since: `sarlogic` has its asynchronous reset again, on main through #137;
the later gate-level ADC runs below pass without forcing.)

Also found on the way: the ADC's behavioural model
(`agriculture_soc_main/ADC/sim/sar_afe_model.v`) did not compile with
`USE_POWER_PINS`, because an internal variable had the same name as the `vref`
port. The variable is now `vref_v` (and so is the one reference to it in
`ADC/tb/sar_adc_tb.v`).

Not covered at the time: the slow and fast corners (the SDF then was the typical
view only; see "Whole-chip simulation with the memories as gates" for all three),
the upper halves of P0 and P1 (the testbench connects bits 7..0 only), the debug
port beyond what `hello` uses, the ADC test with SDF delays, and the other project
tests.

### Firmware size (16 Nov 2026)

The test programs are small; the C library is what fills the memory. Image size
(code plus initialised data, gcc 10.3, Cortex-M0), built in place with the tests'
own makefiles and only `GNU_CC_FLAGS` replaced:

| Program | Default (`-O3`, full newlib) | Small build |
| --- | --- | --- |
| `adc_trigger_test` | 12,072 | 1,272 |
| `adc_autonomous_test` | 4,968 | 2,224 |
| `fifo_drain_test` | 4,948 | 2,228 |
| `rtc_time_test` | 3,444 | 1,400 |
| `sensing_driver_test` | 5,384 | 2,636 |
| `fault_recovery_test` | 3,884 | 1,856 |
| `pslverr_test` | 5,072 | 2,244 |

The small build is `-Os --specs=nano.specs -ffunction-sections -fdata-sections
-Wl,--gc-sections` plus `sw/small_puts.c` on the compile line. In
`adc_trigger_test` the steps give 12,072 -> 12,020 (`-Os`) -> 4,848 (newlib-nano)
-> 4,144 (unused sections dropped) -> 1,272 (`small_puts.c`): the program calls
`puts()`, and the library's `puts()` brings buffered stdio and `malloc` with it,
9 kbytes of code and 2 kbytes of data in full newlib. `main` itself is 128 bytes.
The other tests already print through their own UART routines
(`sensing_print.h`), which is why they start smaller.

RAM use of every small build is under 150 bytes of data plus the 512-byte stack,
and no heap. The small `adc_trigger_test` passes the RTL simulation with the same
output as the default build; the only difference in the accelerator access log is
the FIFO status it reads, because it reaches that read sooner.

So an instruction memory of 4 kbytes holds any of these with room to spare, and a
data memory of 1 kbyte is enough. What is still to settle before sizing the
memories from this is the size of the application the chip is meant to run, which
these tests only indicate.

`sw/openframe.ld` (18 Nov) is a linker script for exactly these sizes: 4 kbyte at
address 0, 1 kbyte at 0x30000000, the stack growing down from the top of the data
memory, 384 bytes kept free for it. A program that does not fit is a link error.
`sim/run_gl_sim.sh` uses it for the small build. With the SoC Labs script
(64 kbyte and 15 kbyte) the programs ran here only because addresses wrap, which
happened to put the stack at the top of the 1 kbyte memory.

## Memories (16 Nov 2026)

ChipFoundry does not accept OpenRAM macros, so the four 8 kbyte OpenRAM blocks are
replaced by DFFRAM: memory made of standard cells only. `OF_MEM` (environment,
read by `Cadence/scripts/config.tcl`; the same value for synthesis and for place
and route) picks the set:

| `OF_MEM` | Blocks | imem / dmem / expram_l / expram_h | Macro area |
| --- | --- | --- | --- |
| `prebuilt` (default) | ChipFoundry's pre-hardened OL-DFFRAM blocks (github.com/efabless/OL-DFFRAM, Apache-2.0, commit 8aaa518; `./fetch_dffram.sh`) | 4 k (2 x DFFRAM512x32) / 1 k (DFFRAM256x32) / 512 (DFFRAM128x32) / 512 = 6 kbyte | 3.71 mm2 |
| `compiler_latch`, `compiler_dff` | built here with the DFFRAM compiler (github.com/AUCOHL/DFFRAM, commit ba52684), latch or flip-flop storage | 4 k (RAM1024) / 2 k / 2 k / 2 k (RAM512) = 10 kbyte | 4.28 mm2 (latch), 4.84 mm2 (flip-flop) |

The four OpenRAM macros were 3.22 mm2 for a nominal 32 kbyte (81.5 kbit/mm2).

The region sizes are no longer hidden: `config.tcl` writes them to
`Cadence/outputs/of_mem_config.vh`, `rtl/openframe_project_wrapper.v` sets them on
`nanosoc_system` with `defparam` (`nanosoc_chip` passes no parameters down), and the
memory wrapper stops elaboration for a size it has no macro for.

### The blocks

| Block | Size (um) | Area | Density | Clock to Do0, slow corner | Inputs sampled |
| --- | --- | --- | --- | --- | --- |
| OpenRAM 8 kbyte (for comparison) | 1110.5 x 723.9 | 0.804 mm2 | 81.5 kbit/mm2 | | |
| DFFRAM512x32, pre-hardened, 2 kbyte | 1199.2 x 1031.7 | 1.237 mm2 | 13.2 kbit/mm2 | 7.8 ns | falling and rising edge |
| DFFRAM256x32, pre-hardened, 1 kbyte | 1152.8 x 535.6 | 0.617 mm2 | 13.3 kbit/mm2 | 11.6 ns | falling and rising edge |
| DFFRAM128x32, pre-hardened, 512 byte | 551.1 x 561.8 | 0.310 mm2 | 13.2 kbit/mm2 | 6.7 ns | falling and rising edge |
| RAM512, compiler, latch, 2 kbyte | 811.0 x 1052.6 | 0.854 mm2 | 19.2 kbit/mm2 | 17.8 ns | falling and rising edge |
| RAM512, compiler, flip-flop, 2 kbyte | 917.7 x 1052.6 | 0.966 mm2 | 17.0 kbit/mm2 | 16.5 ns | rising edge |
| RAM1024, compiler, latch, 4 kbyte | 1618.3 x 1060.8 | 1.717 mm2 | 19.1 kbit/mm2 | 25.0 ns | falling and rising edge |
| RAM1024, compiler, flip-flop, 4 kbyte | 1831.7 x 1060.8 | 1.943 mm2 | 16.9 kbit/mm2 | 24.6 ns | rising edge |

- All three pre-hardened blocks pass ChipFoundry's FEOL, BEOL, off-grid and
  zero-area decks with 0 violations (the OpenRAM macro had 550). Their standard
  cells are geometrically identical to the ones in ChipFoundry's PDK copy.
- The compiler's blocks pass the same decks on their own (FEOL, BEOL, off-grid; 0
  violations for the 2 kbyte and the 4 kbyte block in both variants). KLayout
  0.30.9 crashed twice on these decks with several threads, once after writing a
  complete report; `THREADS=2` avoided it.
- The compiler's README quotes 26 kbit/mm2 for its blocks at every size. Built
  here (LibreLane 2.4.2, its pinned PDK) the latch blocks come out at 19.1-19.2,
  the 2 kbyte and the 4 kbyte block alike. The README figure is out of date, not
  something this build missed:
  - It is a macro-level figure (the table gives width by height, 792.6 x 786.1 um
    for 2 kbyte) and was entered in September 2022.
  - The macros in the compiler's own latest release (2025.11.10) are at 19 as
    well: 406.2 x 525.0 um for 512 byte (19.2) and 809.6 x 533.1 um for 1 kbyte
    (19.0), the README's width and about 35 % more height.
  - Between the two, in early 2023, the compiler's 32-word block was reorganised
    for timing into two 16-word halves, each with its own row of output
    registers. In the 2 kbyte latch block built here every 16 words (8 rows of
    storage) are followed by two partly used rows of output buffers and
    registers and three rows holding two or three buffers each, filled to full
    width with decap. Decap and fill are 0.215 mm2, a quarter of the block.
  - There is nothing to turn: the block's size is whatever the compiler's own
    placer produces (cells cover 74 % of the core as a result, not as a
    target), and its only options are the halo, 1.2 % of the block, and a
    minimum height.
  - Storage rows alone, with their gates and taps, are at 29 kbit/mm2 for
    latches and 26 for flip-flops, so a flip-flop block could not reach the
    README figure with no periphery at all.
  - That this build's cell area (0.628 mm2 for 2 kbyte) is close to the README's
    macro area (0.623 mm2) is a coincidence.

  A 2 kbyte block took 25 minutes, a 4 kbyte block 50; all four finished with 0
  DRC errors and a clean LVS in the compiler's own flow, and with antenna
  violations it does not repair (61 to 295 nets per block).
- The compiler's blocks are slow: a 4 kbyte block needs 25 ns from clock to data
  at the slow corner, and its data input has to hold for 7.5 to 8 ns after the
  clock.
- Latch storage is written while the clock is low, so the latch blocks check
  their address, enable, write-enable and data inputs against the FALLING clock
  edge as well: those paths get half a period.
- The two smaller pre-hardened blocks have old-format timing libraries: no clock
  flag on CLK, and all three "corners" state 1.60 V and 100 C with nearly the same
  clock-to-output delay. Their hold numbers are not to be relied on.

**The compiler's blocks are not drop-in synchronous RAMs.** They keep an output
register per 16 words and select among those registers with the address pins as
they are at that moment (`models/ram/model.v`: the output muxes take `A0` itself).
Read data is only right while that read's address is still on the pins. An AHB
bridge for a synchronous SRAM presents the next address in the cycle in which it
takes the previous read's data, so a read into another 16-word block returns that
block's register, which holds zero. With the standard bridge on a compiler block,
930 of 2,196 random reads return wrong data (`sim/tb_sl_ahb_sram_hold.v`, control
run). ChipFoundry's pre-hardened blocks register the select inside the macro and
do not have this.

`rtl/sl_ahb_sram_hold.v` is the bridge for the compiler's blocks: it latches each
transfer, holds address, data and controls on the macro until the access is over
and takes the read data into its own register. A read costs two wait states, a
write one. With it the same test passes: 2,196 reads, 1,804 writes, 3,217 of the
transfers back to back, 0 failures, for both block sizes.

### The released 512-word block; the netlist decides which blocks there are (8 Dec 2026)

**Two hardenings of DFFRAM512x32.** The blocks' repository has the 512-word block
twice under one name: at its main branch a re-hardening of March 2024 (commit
6757e22), which `fetch_dffram.sh` fetched and every build up to build 7 used, and
the release that the shuttle's IP manager installs, tag `DFFRAM512x32-v1.0.1`
(commit 02f2636, December 2023; the installed LEF, GDS, gate netlist and libraries
have the tag's git blob hashes).

| | repository (main branch) | release (v1.0.1) |
| --- | --- | --- |
| Size (um) | 1199.160 x 1031.665 | 1186.960 x 1021.295 |
| Pins | address, clock, enables on the bottom edge; data in and out on the right | clock and enables on the bottom; data in on the right; address and data out on the TOP edge (as DFFRAM128x32) |
| Supply straps (met4) | 20 VPWR, 20 VGND | 20 VPWR, 19 VGND |
| Nets over the process-antenna limit inside the block (our whole-chip deck) | 89; worst 2.05 times its limit (819 against 400 on met1; 4215 against 2952 on met3) | 27; worst 1.79 times (718 against 400 on met1; 2972 against 2904 on met3) |
| A pin's net inside the block (side area, overlay generator) | up to 302.8 um2 (A0[0], met2) | at most 25.4 um2: every pin is buffered at the edge |
| Clock to Do0, slow corner (scalar libraries, over the output load) | 7.5 to 16.5 ns | 13.3 to 23.0 ns |
| A0 set-up, slow corner, to the falling / rising clock (the scalar libraries' worst pin) | 5.44 / 6.6 ns | 5.90 / 8.1 ns (its extracted model, which the flow uses: 3.2 to 6.4 / 4.7 to 8.6 ns over the data and clock transitions) |
| Clock path inside the block, slow corner | 2.9 to 3.0 ns | 3.1 to 4.5 ns |
| Timing libraries | one per corner (`timing/lib/<corner>/`) | as the two small blocks: `timing/lib` Slowest/Typical/Fastest scalars, and extracted models `timing/pt-etm` (the files main still carries for this block are the release's) |
| Behavioural model (`hdl/sim`) | the same file | the same file |

`Cadence/scripts/config.tcl` has ONE line for it, `set of_dffram512 repository|release`.
With `release` the block's views come from a directory of their own,
`ip/DFFRAM512x32-v1.0.1` beside `ip/OL-DFFRAM` (`fetch_dffram.sh` puts them there;
`DFFRAM512_ROOT` overrides), config.tcl stops if the LEF there is the other
hardening's, the flow reads `Cadence/inputs/antenna/dffram_antenna_release512.lef`
as the antenna overlay, the views time the block with its extracted models as they
do the small blocks, `signoff/dffram512.sh` tells the scripts after the build
(stream-out: that directory first; LVS: its LEF), and the whole-chip antenna judge
takes the released block's record. The RTL, the module name and the benches'
behavioural model do not change; a gate-level run with the memories as gates needs
the release's gate netlist and SDF (`fetch_dffram.sh --sim`). The block's clock pin
keeps its 3.0 ns pin insertion delay (`cts_setup.tcl`).

**The floorplan follows the netlist.** `rtl/sl_sram_dffram.v` builds each memory
from blocks or from flip-flops (its `OF_HARDEN_*` switches); no flow setting names
the result. `floorplan.tcl` has seven places and gives each to its block if the
netlist has it: the instruction memory's `ram_lo` and `ram_hi` (DFFRAM512x32), the
data memory as one DFFRAM256x32 or as two DFFRAM128x32 (`g_1k.u_ram_lo`,
`g_1k.u_ram_hi`, side by side where the 256-word block stood, one row lower so
that the channel to the expansion pair above stays 126 um), and the two expansion
memories. Any subset may be there, none included; a block without a place, or two
blocks that overlap, stop the flow. The pin edges are read from each block's LEF
(met2 stays open at the top edge only for a block with pins there). All three
blocks' LEFs and libraries stay loaded whatever the netlist has; stream-out merges
only the masters used; the antenna judge skips a block that is not in the layout
and fails an item in a block the layout does not have.

**Twice the limit.** `signoff/antenna_chip_judge.py` prints each memory block's
worst item as a multiple of its limit and, with `--memory-limit-factor <f>`, fails
above it; `signoff/run_antenna_chip.sh` passes 2 unless `MEMORY_LIMIT_FACTOR` gives
another factor or `none` (reported only). Build 7's layout fails it (DFFRAM256x32
4.50 times, the repository's DFFRAM512x32 2.05), a layout on the released 512-word
block and 128-word blocks only does not (1.79 and 1.50).

**The release's models misspell the ground pin.** Its nine extracted models declare
`pin("VNGD")`; read as they are, each DFFRAM512x32 instance gets a signal input pin
VNGD that no netlist connects and no layout has. `fetch_dffram.sh` writes copies with
only that name corrected to `timing/pt-etm-vgnd`, and the views take those when they
are there (the first build with them: every block has its 79 signal pins, VGND and
VPWR are taken as supplies).

**First builds on it (8 Dec 2026).** The build with the released block and the data
memory as two 128-word blocks went through the flow's sign-off stage: DRC 0 (the
frame's six pin markers only), antenna 0, max_transition 0, set-up +0.102 ns, hold
+0.118 ns (the build before it, repository block and one 256-word data block:
+0.157 and +0.073). The chip's worst set-up path is still a half-cycle path into
the instruction memory (the upper block's A0, set-up at the pin 5.71 ns against
5.44); the release's enable and clock pins are at its bottom left, a millimetre from
the logic, and the enable was the worst path after the clock tree (-0.001 ns)
before the optimisation after routing took it to +0.20. Data-out keeps +17.6 ns.

**Flip-flop memories and the placer.** A memory built from flip-flops has no block in
its place; `floorplan.tcl` prints each array's cell count and area. `OF_FF_GUIDES`
(in `floorplan.tcl`) says what the placer is told: `0` nothing (the default: a
1 kbyte array alone was placed where its block had stood); `guide` a soft guide over
the memory's free places (it brings the arrays home but lets them overflow: in a
trial with every memory an array, 2,287 cells of the 4 kbyte array ended under the
top ADC row); `region` a hard region over those places less the keep-out round the
ADC macros (200 um from the macros' edges, one box per row: the ADC section's
`adc_ff_keepout`), which is the setting for a chip with every memory as flip-flops.
Trial figures for that chip (a stand-in, 122,624 array cells): it places, with the
early global route overflow of the chips that route clean (0.14 % H, 0.18 % V).

### The flip-flop memories (8 Dec 2026)

`rtl/sl_sram_dffram.v` can build each memory, or the part of one that a boot needs,
from flip-flops in place of a pre-built block (`sl_sram_ff`). The switches
`OF_HARDEN_DMEM_FF`, `OF_HARDEN_IMEM_FF` and `OF_HARDEN_EXPRAM_FF` (bytes from
flip-flops) and their values are in that file's header, the one place where they are
set. As merged, the 1 kbyte data memory is all flip-flops (`g_1k.u_ff`, 256 words)
and the other memories are blocks.

**What it is.** One 32-bit register per word, without a reset. The address is
registered when the memory is selected and a multiplexer reads the addressed word, so
the read data comes as a block's does, in the cycle after the access. Each byte lane
of each word has a clock gate (`sky130_fd_sc_hd__dlclkp_1`, instantiated in the RTL)
with plain flops behind it (`OF_HARDEN_FF_CG` 1; 0 gives flops with a write enable on
the one clock: larger, and eight times the clock loads). Every path into the array is
checked at the rising edge: a memory built this way has none of the blocks'
half-cycle address and enable paths. The flops are kept off the scan chains
(`Cadence/scripts/dft_setup.tcl`, before the rule check; it stops if the switches ask
for an array and the netlist has none). The address register is the exception in
kind, not in function: Genus builds a register with an enable that is off the chains
from a scan cell, with the cell's multiplexer as the enable, so a netlist has eight
`sdfxtp_1` per array on no chain.

**The same at the pins.** `sim/run_sram_harden.sh <run_dir> <case>` runs the wrapper
with a setting beside the wrapper with every switch 0, cycle by cycle (20,399 to
23,087 random cycles a case, the blocks as ChipFoundry's gate netlists): no
difference in the cycle after an access for any case, flip-flops with clock gates or
with enables; a fourth argument `NEG` changes one side and must fail. Two things
differ from what a reader of the benches' block model might expect, and neither is
the flip-flops': after a cycle without an access the 128-word block returns 0 where
the larger blocks hold their last word (the flip-flop expansion memory copies that;
the bus bridge takes read data only in the cycle after a read, shown at chip level
with `sim/of_mem_harden_mon.sv` and `+OF_IDLE_X +OF_WRITE_X`, which make the read data
unknown in every other cycle), and after a write the gate netlists and the flip-flop
memory both show the word as written, where `sim/dffram_pg_models.v` shows the old
one. `sim/run_ffram_gl_unit.sh <run_dir> <netlist.v> <AW>` repeats the check on a
mapped netlist of the wrapper (1 kbyte: 6,775 checks, 512 byte: 6,391, 4 kbyte:
9,079; none failed; with one bit deposited wrong, its fourth argument, the run
fails: shown for 1 kbyte and 512 byte).

**What it costs** (Genus, slow corner, 50 ns clock; flops, clock gates, cell area
with the read multiplexer): 512 byte 0.114 mm2; 1 kbyte 8,200 flops, 1,024 gates,
0.231 mm2 (0.265 mm2 and 8,200 clock loads in place of 1,032 with enable flops);
4 kbyte 32,787 flops, 4,096 gates, 67,787 cells, 0.923 mm2.

**In a layout.** The first routed layout with the 1 kbyte array (commit ea2510e, no
placement guide): the placer puts its 9,224 flops and gates (0.182 mm2) into
0.81 mm2 where the data memory's blocks stood; the clock tree (14,449 sinks, the
array's 1,024 clock gates in it) meets its skew target (0.349 ns against 0.362); the
router ends with 0 DRC violations. On the routed database the array has +22.14 ns of
set-up slack at its clock gates' enables, +30.04 ns at its data pins and +23.85 ns on
the way out to the processor; hold +0.916, +0.427 and +0.175 ns (the chip's worst:
set-up +0.103 ns at an instruction-memory block's address pin, hold +0.074 ns). The
4 kbyte array is another matter: in a trial without a guide the placer spread its
36,882 cells over 3.3 mm2 as far as the rows under the converters, a congestion
hotspot stayed after placement and the clock tree as built (37,871 sinks, 4,096
gates) missed the skew target (0.488 ns). It needs the guide of
`Cadence/scripts/floorplan.tcl` (`OF_FF_GUIDES`) before a build takes it.

**Simulating it.** At RTL, `HARDEN="DMEM_FF=0"` or
`HARDEN="IMEM_FF=4096 DMEM_FF=1024 EXPRAM_FF=512"` on `sim/run_gl_sim.sh` (with
`RTL=1`) sets the switches for one run. In a gate netlist a flip-flop memory has no
instance to load: the runner finds its flops by name (`...RAM_reg[word][bit]`) and
`sim/ffram_gl_preload.py` writes a back door that puts each word on its flops 16 clock
cycles in and reads it back 4 cycles later: "n words put into flip-flop memories by
the back door are in their flops at ...". That is how the host's skip word, and a
program for an instruction memory of flip-flops, get into a netlist. Its control is
`XRUN_OPTS=+define+OF_FF_CONTROL` (one bit wrong: the read-back says so and the ROM
does not skip). Run at unit delay on the synthesis, placed, clock-tree and routed
netlists of that layout: hello under the host link, the control (fails as it must),
hello loaded from the flash, `of_mem_test`. Not run to its end as this is written:
the same with the netlist's delays (a chip with the second peripheral prints its
ROM's lines on UART2 first: 150,000 clock cycles, hours of simulation with delays).

**A chip whose blocks are all dead** (RTL only; no build has this setting). With
`OF_HARDEN_IMEM_FF` 2048 and `OF_HARDEN_DMEM_FF` 512, a program of at most 2 kbyte
linked with `sw/openframe_ffram.ld` (data and stack in the top 512 bytes of the data
memory; the ROM and `of_logger` use 92 bytes of stack each) never reads a block:
with every block's read data held at 0 (`+OF_DFFRAM_DEAD` of the monitor) the ROM
loads `of_logger` from the flash and it prints. The controls fail: no flip-flops (the
banner only), the data memory's alone ("memory: BAD SUM, stopped"), and the same
program linked the ordinary way (silent).

### Using a block in the layout

- The LEFs declare no symmetry: Innovus places the blocks unrotated only
  (`place_inst ... my` fails, and without a check the block stays at the origin).
- Supplies are vertical met4 straps across the block and nothing on met5. The
  grid's horizontal met5 stripes run over the blocks and `add_stripes` drops a
  via4 on every strap they cross; the grid's own met4 stripes stop at each block.
  `power_plan.tcl` requires at least one via per strap and net.
- Signal routing is kept off met4 over the blocks (`create_route_blockage
  -except_pg_nets`). The LEFs leave met4 free between the straps; NanoRoute used
  it to reach the data pins and left one short that three repair passes did not
  remove.
- Stream-out takes the standard-cell library GDS first: the blocks carry their own
  copies of the standard cells under the same names.
- Signals are also kept off met3 over the 512 byte block, apart from the strip
  where its right-edge pins are: see "Dev-board pad map and clock registers".

### Result with the pre-hardened blocks (`OF_MEM=prebuilt`)

The final build: cells on the PDK's DRC-exclude list excluded from synthesis on,
50 ps hold margin in routing, the RTC's clock constrained.

| Step | Result |
| --- | --- |
| Synthesis | the three region sizes elaborate as `sl_sram_AW12`, `AW10`, `AW9`; no cell of the DRC-exclude list |
| Place and route, 30 ns | 27,745 instances; setup WNS +0.048 ns, hold WNS +0.050 ns, recovery +4.88 ns; no violating path; `clk1hz` has a clock tree of 35 sinks |
| Post-route DRC (Innovus) | 6 markers, all the frame-pin ones of the reference run |
| Stream-out | PASS, 0 warnings; every macro pin touched by routing |
| Pegasus LVS | MATCH, 215 cells; the DFFRAM blocks and the ADC macro as black boxes; port ties PASS (88 groups) |
| Gate level, unit delay | `hello` and `adc_trigger_test` pass, output identical to RTL |
| Gate level, SDF, 30 ns clock | both pass, output identical to RTL, 0 timing violations reported |
| ChipFoundry FEOL deck, whole chip | 1 violation: `MR_capm.SP.2` in the ADC macro (known, with the analog team). The OpenRAM version had 29. |
| ChipFoundry BEOL deck | PASS, 0 violations (the OpenRAM version: 522) |
| ChipFoundry off-grid, pin-label, zero-area, spike, top cell, cell names | PASS |
| ChipFoundry density (clear area) | PASS: li1 58.9 %, m1 79.2 %, m2 94.1 %, m3 96.1 %, m4 72.9 %, m5 67.2 % |
| ChipFoundry XOR against the empty frame | PASS, 0 differences |
| ChipFoundry's own LVS and OEB, in their container (cf-precheck 1.3.7) | LVS PASS (58 min), OEB PASS; the DFFRAM blocks and the ADC macro as abstracts |

On the build before it (the same without the RTC clock constraint), the same
decks and ChipFoundry's container LVS and OEB gave the same results, and in
addition:

| Step | Result |
| --- | --- |
| Gate level, unit delay, the other project tests (small builds) | `rtc_time_test`, `fifo_drain_test`, `adc_autonomous_test`, `fault_recovery_test`, `pslverr_test`: all pass, output identical to the RTL run of the same build |
| Gate level, SDF | passes; 36 removal violations on the RTC counter's flops (below) |
| `sensing_driver_test` | fails with the small build, at RTL and identically on the netlist; passes at RTL with the default build (below) |

And on the build before that (194 cells of the DRC-exclude list still in it, six
`and2_0` swapped by ECO), the same decks and ChipFoundry's container LVS and OEB
with the same results.

**The 1 Hz RTC clock is not constrained.** `clk1hz` is divided from the system
clock by a counter in `nanosoc/system/src/accelerator_subsystem.v` and clocks the
RTC's counter and its reset synchroniser. No constraint file defines a clock on
it, so static timing analysis sees no clock on those 60 flops (`check_timing`:
68 "clock not found where clock is expected", `report_timing` to them: "no
constrained timing paths"), checks nothing there and builds no clock tree: the
net is buffered like data. In the SDF simulation of the build before the final one the counter's reset is
released 0.48 ns after its clock edge where the flop needs 0.59 ns (36 removal
violations, at the two reset releases of the run); in the other builds the same
unchecked paths happened to come out wide enough. A hold or removal failure does
not depend on the clock rate. With the clock defined in a scratch timing session
on the routed database,

```
create_generated_clock -name clk1hz -source [get_ports {gpio_in[38]}] -divide_by 100 \
    [get_pins <...>u_ss_accelerator_clk1hz_reg_reg/Q]
set_clock_groups -asynchronous -group [get_clocks clk1hz] -group [get_clocks clk]
set_propagated_clock [get_clocks clk1hz]
```

static timing analysis sees the same thing as the simulation: removal -0.099 ns on
the counter's reset, hold +0.089 ns, set-up and recovery wide. The constraint is
now in `Cadence/inputs/constraints.sdc` (with the divide ratio as a variable, see
the next paragraph), and the final build was made with it: `clk1hz` gets its own
clock tree, timing is met and the SDF simulation reports no violation. The
chip-level constraints (`ASIC_ours/Cadence/inputs/constraints.sdc`) have the same
block since the clock-register change below.

**The 1 Hz divider is still at its simulation value.** The same file sets
`localparam CLK1HZ_DIV = 32'd50`, with the comment "this value is sim-friendly.
For real hardware set it to (HCLK_hz / 2)". Every netlist built so far, here and
in the chip-level flow, therefore has an RTC tick of the system clock divided by
100 (333 kHz at 33.3 MHz), not 1 Hz. It is a `localparam`, so nothing outside the
file can override it. The value for silicon and a way to keep the simulation
value for tests (a parameter or a define) have to be decided before tape-out.
(Done since: the divide is now a register, see "Dev-board pad map and clock
registers".)

**Cells with known DRC problems were in use.** The first FEOL run on this layout
reported three `npc.2` errors (NPC spacing 0.16 um, 0.27 um needed), each where a
`sky130_fd_sc_hd__and2_0` stood left of a `decap_12`. `and2_0` is on the PDK's
list of cells with known DRC problems (open_pdks,
`libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells`), which this flow never
applied: 200 instances of listed cells were in the design. They only show with
ChipFoundry's copy of the standard cells, which their LVS needs.
`Cadence/scripts/dont_use.tcl` now marks the 53 listed cells unusable in Genus and
in every Innovus stage, and the final build has none. The build before it, on
which ChipFoundry's decks were run, still held 194 listed cells in positions the
deck does not object to; its six `and2_0` were swapped by ECO.

**`sensing_driver_test` clears the FIFO while a conversion may still be under
way.** Built the default way (5.4 kbyte, `-O3`, full newlib) it passes at RTL.
Built small (2.6 kbyte, see "Firmware size") the same source fails at RTL: "FIFO
not empty after clear", and five samples drained after four triggers. The netlist
gives exactly the same output, so this is neither the memories nor the layout.

Traced at RTL with the peripheral's own trace (`EXTRA_DEFINES=+define+SENSING_DEBUG`).
Autonomous polling is on from reset, so with the simulation's RTC divider a
conversion starts every 500 clocks and delivers its sample 85 or 89 clocks later
(which of the two depends on the phase of the ADC's divided clock). The
test turns polling off and writes `fifo_clear` 8 clocks after that, then waits.
Turning polling off stops new conversions; it does not stop one already started,
and that one's sample lands in the FIFO after the clear:

| Build | Last autonomous trigger | Its sample reaches the FIFO | `fifo_clear` | Result |
| --- | --- | --- | --- | --- |
| small | 79,546 ns | 80,436 ns | 80,016 ns, 42 clocks before the sample | one stray sample; fails |
| default | 99,546 ns | 100,436 ns | 100,816 ns, 38 clocks after the sample | passes |

So the default build passes by 38 clocks, and any change in how long start-up
takes (compiler options, memory wait states, the text printed first) moves the
clear in or out of that window of up to 89 clocks in each 500. The settle delay in the test
is on the wrong side of the clear. With `sensing_delay(CONV_SETTLE)` moved to
between `sensing_polling_disable()` and `sensing_clear_fifo()` the small build
passes (checked at RTL, in a copy of the test; the test in the repository is
unchanged). The same order matters to any firmware that pauses polling and then
clears the FIFO, so it may belong in the driver rather than in each caller. On
silicon the window is the same number of clocks in every polling period, which
makes it rare, not absent.

The half-period input checks of the latch blocks are met at 30 ns: in the first
routed build the worst one (CPU address register to the instruction memory's
`A0`) had 12.2 ns of logic, the block's 5.2 ns set-up and a clock that reaches
the block 2.2 ns after it reaches the CPU.

### Whole-chip simulation with the memories as gates (16 Nov 2026)

The pre-hardened blocks store their bits in latches, written through gated
clocks during the low half of the clock and read through tri-state lines. The
DFFRAM compiler's README marks the SKY130 latch variant silicon-proven and adds
that this "does not imply that you should use it without whole-system,
timing-annotated simulation". The gate-level runs above had models in place of
the memories, and their SDF was the typical corner only. So, on the final build:

- `MEM_GATES=1` puts ChipFoundry's gate netlist of each block (OL-DFFRAM
  `hdl/gl`) in place of the model, and gives each of the five block instances
  ChipFoundry's SDF for that block at the corner being run. The rest of the chip
  has the Innovus SDF for the same corner. 30 ns clock.
- 99.1 % of the path delays are annotated (the rest are edge-specific paths the
  PDK's cell models do not have, as before), and every setup/hold (125,888) and
  recovery/removal (3,907) check. ChipFoundry's SDF carries no pulse-width
  checks for the blocks' cells, which keep the cell models' defaults.
- The chip-level wire delay to a block's pin and the block's own wire delay
  behind the pin add up, as they should (probed on the clock of one block:
  0.044 ns to the pin, 0.101 ns to the first cell inside, the block's SDF giving
  0.057 ns for that wire).
- The program is deposited into the instruction memory's latches once reset has
  made every block's write enables low, and read back from them before the
  processor starts (`sim/dffram_gl_preload.py`).

| Test | Slow | Typical | Fast |
| --- | --- | --- | --- |
| `hello` | passes | passes | passes |
| `adc_trigger_test` | passes | | passes |
| `of_mem_test` (below) | passes | passes | passes |
| `rtc_time_test` | passes | | |
| `fault_recovery_test` | passes | | |
| `adc_autonomous_test` | passes | | |
| `fifo_drain_test` | passes | | |
| `pslverr_test` | passes | | |
| `hello` with a 16 ns clock (control) | does not boot, as expected | | |

- Host-link, UART and accelerator logs are byte-identical to the earlier run
  with memory models (`hello`, `adc_trigger_test`) or to the RTL run of the same
  program (the others), with one kind of exception: three programs print an RTC
  reading that is one count away from the RTL run's (`rtc_time_test` 0x11A5 for
  0x11A4, `pslverr_test` 0xDE7 for 0xDE8, `adc_autonomous_test` 0x6E for 0x6F).
  `rtc_time_test` run again with memory models gives the same value as with the
  gates, so this comes with the delays and the 30 ns clock, not with the
  memories; the unit-delay runs matched RTL exactly.
- Timing violations reported: none at the slow and typical corners. At the fast
  corner only on the first flop of the host link's data synchroniser, whose
  input is asynchronous to the clock.
- `sensing_driver_test` was not run: it fails for the reason given above.

**`of_mem_test`** (`sw/testcodes/of_mem_test`) exists because the other programs
write a few words of stack and nothing else. It writes words, single byte lanes
and halfwords and reads them back, on both expansion memories (all 128 words of
each), the free part of the data memory (64 words) and the instruction memory:
its 32 interrupt vectors, saved and restored, and its top 256 words. The
instruction memory matters most: on the chip a program gets into it by writes
over the host link, and the simulation's deposit goes around that path.

**The blocks on their own** (`sim/run_dffram_gl_unit.sh`: one block as gate
netlist with its SDF, the preload read back, 6000 random cycles, every word
checked at the end):

| Block | Inputs change 3 ns after the rising edge (30 ns clock) | Inputs change 0.05 to 0.1 ns after it | Inputs change 12 ns after it |
| --- | --- | --- | --- |
| DFFRAM128x32 | passes, slow and fast | passes | fails (slow) |
| DFFRAM256x32 | passes, slow and fast | fails (fast: 2975 of 3395 checks) | not run |
| DFFRAM512x32 | passes, slow and fast | fails (slow: 1838 of 4163; fast: 1308) | fails (slow: 2170 of 4163) |

So the two requirements in the blocks' timing libraries are real ones: the
inputs must hold for a time after the rising edge (0.4 ns fast, up to 1.4 ns
slow in the 512-word block's library), and must be there some nanoseconds
before the falling edge. Static timing checks both on every path into the
blocks, and the whole-chip runs agree with it. A bus that changes its outputs
on the clock edge with no delay would corrupt the two larger blocks.

What this does not show: it is three corners with ChipFoundry's SDF for the
blocks taken as given, not a replacement for the static timing; the write path
of the lower instruction-memory block is exercised on 32 words only; and the
compiler-built blocks have not been run this way.

### Result with the compiler's latch blocks (`OF_MEM=compiler_latch`, 10 kbyte)

One RAM1024 and three RAM512 behind `sl_ahb_sram_hold.v`; 4.28 mm2 of memory.

| Step | Result |
| --- | --- |
| Place and route, 30 ns | 25,881 instances; setup met (the worst check is a latch time-borrowing check on the 4 kbyte block's address, at 0.000 ns; flop-to-flop +0.077 ns), hold WNS +0.005 ns, recovery +4.69 ns |
| Post-route DRC (Innovus) | the 6 frame-pin markers only |
| Stream-out | PASS; 4 warnings: the compiler's GDS labels its internal nets, which the pin check counts as pins |
| Pegasus LVS | MATCH, 208 cells, the memory blocks and the ADC macro as black boxes; port ties PASS. Run on a copy of the GDS in which the blocks keep only their pin labels (`signoff/gds_pin_texts_only.py`); with the compiler's 31,000 to 62,000 internal labels per block the black boxes get the wrong ports and the run reports a mismatch. |
| Gate level, unit delay | `hello` and `adc_trigger_test` pass, output identical to RTL; they take 1.4 and 1.8 times as long as with single-cycle memories, which is the wait states |
| Gate level, SDF, 30 ns clock | both pass; the program output is identical, the boot monitor's echo of the last host-link command is three characters short (`] 0x50c1ab04` for `]<#> 0x50c1ab04`), see below |

### Result with the compiler's flip-flop blocks (`OF_MEM=compiler_dff`, 10 kbyte)

The same four blocks with flip-flop storage; 4.84 mm2 of memory.

| Step | Result |
| --- | --- |
| Place and route, 30 ns | 26,302 instances; setup WNS +0.042 ns (the 4 kbyte block's data out into the bridge's read register), recovery +3.68 ns; hold WNS -0.007 ns on one path in the debug logic, nothing to do with the memories |
| Post-route DRC (Innovus) | the 6 frame-pin markers only |
| Stream-out, Pegasus LVS | stream-out PASS (same 4 label warnings); LVS MATCH, 212 cells, on the pin-labels-only copy; port ties PASS |
| Gate level, unit delay | `hello` and `adc_trigger_test` pass, output identical to RTL |
| Gate level, SDF, 30 ns clock | both pass, 0 timing violations reported; the same three characters missing from the boot monitor's echo |

**The three missing characters.** With SDF delays, both compiler-block versions
print `] 0x50c1ab04` where every other run prints `]<#> 0x50c1ab04`, in the debug
controller's reply to the testbench's last scripted command (`C 201`) before the
program starts. The program's own output is identical in all runs. The `<#>` is
not part of the reply: the debug controller wraps any character the CPU prints
while it is in command mode in `<` `>` (`socdebug_adp_control.v`, state
`ADP_STDOUT`), and `#` is the first character the boot code prints. In the other
runs the first boot gets as far as that `#` before `C 201` restarts the CPU; here
it does not, the boot code being slower through the holding bridge (its stack is
in the data memory). So the likely reading is a harmless race between the
testbench's script and the first boot. It was not confirmed in a waveform, and it
does not appear with unit delays at a 20 ns or a 30 ns clock.

The memory models in these runs (`sim/dffram_pg_models.v`) reproduce the blocks'
live-address output select, so the passing tests do exercise the holding bridge.

## Dev-board pad map and clock registers (16 Nov 2026, evening)

One rebuild with three changes: the pad map above, three clock registers in the
sensing peripheral, and two fixes to the flow that the rebuild itself showed to
be needed.

### The clock registers

| Register | Offset | Reset | Does |
| --- | --- | --- | --- |
| `adc_clkdiv` | 0x110 | 4 | system-clock cycles per half period of the ADC clock (8 bits; 0 also means 4). Was the parameter `ADC_CLK_DIV`. |
| `adc_samplediv` | 0x114 | 0 (8 since 19 Nov) | the same, but only while the ADC is in its sampling state; 0 means "as `adc_clkdiv`". Lengthens the time the sampling switch is closed without slowing the bit decisions. |
| `rtc_prescale` | 0x22C | 5,000,000 | system-clock cycles per half period of the RTC's 1 Hz tick: half the clock frequency in Hz. Was `localparam CLK1HZ_DIV = 50`. The reset value is for the development board's 10 MHz clock since 18 Nov (16,666,667, for 33.33 MHz, in the build described here). **Never below 16** (since 8 Dec): with `OF_HARDEN_ADC2ND` the tick is also the second peripheral's, and at 0 or 1 a read of the second peripheral's time register (0x60001200) never completes in build 10, so the processor waits on the bus until a reset; a build from this branch bounds that read (about 50 cycles at most), but the floor stays: below it the time read is not reliable and the second's alarm stops (`BOARD.md` T5, `sw/README.md`) |

- `sar_adc` has two new ports for the first two; its divider compares with `>=`
  and reads `sample` back from `sarlogic`, which is unchanged. With both ports at
  0 the block behaves as before.
- The constraints are for the fastest setting of each divider (`sar_adc.sdc`:
  half period of one clock; `clk1hz`: divide by 2), which covers every slower
  one. Timing is met at 30 ns with them.
- Change the two ADC registers only while the ADC is idle.
- A program that counts RTC seconds in simulation writes
  `SENSING_RTC_PRESCALE_FAST` (50) to `rtc_prescale` first: the four tests that
  do have that line now, and `clock_ctrl_test` checks all three registers.
- ADC testbench (`sar_adc_tb`, new section 7): 1830 checks pass. At every setting
  tried (half periods of 2, 4, 9 and 255 clocks, sampling stretched to 20 and
  255 or shortened to 3) the clock period, the sampling time and the code are
  the expected ones.

### What the rebuild showed

- **A short at the 512 byte block's pins.** The first run ended with one met3
  short between two wires going to an expansion memory's top-edge pins, which
  three repair passes did not clear, and a 57 ps hold violation on the net the
  repair had rerouted. The block's LEF leaves 12 um of met3 free just inside its
  top edge and the router used that strip to reach 39 pins sideways.
  `floorplan.tcl` now keeps signals off met3 over that block, apart from the
  strip at its right edge where its met3 pins are. The rerun routed clean.
- **Process antennas had never been checked.** `check_process_antenna` on that
  first run gave 11 violations, seven on the wrapper's own input pins (a long
  met2 run from the pin to the first gate, with only that gate on the net inside
  the wrapper). The build described as final under "Memories" has seven.
  ChipFoundry's precheck has no antenna check. `route_setup.tcl` now lets
  NanoRoute insert diodes (`sky130_fd_sc_hd__diode_2`), and the last flow stage
  writes `reports/antenna_06_signoff.rpt`. The rerun has no violation and 82
  diode cells.

### Result

| Step | Result |
| --- | --- |
| Place and route, 30 ns | setup WNS +0.018 ns, hold WNS +0.051 ns |
| Post-route DRC (Innovus) | the 6 frame-pin markers only |
| Process antennas | no violations |
| Stream-out | PASS, 0 warnings |
| Pegasus LVS | MATCH, 220 cells; port ties PASS (88 groups) |
| RTL, the seven project tests and `clock_ctrl_test` | all pass |
| Gate level, unit delay: the same eight, `hello`, `of_mem_test` | all pass; the eight's logs identical to their RTL runs |
| Gate level, SDF, memories as gates, 30 ns | `hello` at slow, typical and fast; `adc_trigger_test`, `of_mem_test` and `clock_ctrl_test` at slow and fast; `rtc_time_test` at slow: all pass, no timing violation reported at any corner, logs identical to the RTL runs |
| ChipFoundry FEOL deck | 1 violation: `MR_capm.SP.2` in the ADC macro (known) |
| ChipFoundry's other decks | BEOL 0 violations; off-grid, top cell, cell names, density (clear area li1 58.9 %, m1 79.1 %, m2 94.1 %, m3 96.1 %, m4 72.9 %, m5 67.2 %), pin labels, zero-area, spike: PASS; XOR against the empty frame: 0 differences |
| ChipFoundry's own LVS and OEB, in their container (cf-precheck 1.3.7) | LVS PASS (53 min), OEB PASS; the DFFRAM blocks and the ADC macro as abstracts |

### The RTC reading that differs by one

Three tests print an RTC reading one count away from the RTL run's when they run
on the netlist with SDF (see "Whole-chip simulation with the memories as gates").
It is not a timing problem:

- The three SDF corners agree with each other (`rtc_time_test`: 0x11A5 at slow,
  typical and fast), and RTL and the unit-delay netlist agree with each other
  (0x11A4, at a 20 ns and at a 30 ns clock).
- The program's timeline is not the same in the two kinds of run: the host link
  is asynchronous to the clock, and the same test ends about 350 clocks apart. A
  tick is 100 clocks, so a read can land on either side of one.
- Timed as the synchronous paths they physically are (the tick is divided from
  the system clock; the constraints declare the two asynchronous), the paths
  between the two domains meet setup by 21 ns and hold by 0.2 ns in both
  directions on the routed layout.
- With the prescaler register the difference is gone: the tick now starts when
  the program writes `rtc_prescale`, so it is aligned to the program and not to
  the host link, and `rtc_time_test` on this build prints the same reading at
  RTL and on the netlist with SDF.

## Booting from the board's flash (18 Nov 2026)

The instruction memory is RAM. Until now a host had to upload the program after
every power-up (the simulations preload it). The chip can now start on its own:
the boot ROM copies the program from the development board's SPI flash, and the
flash can be written from the board's USB port.

### What the boot ROM does

**The ROM described here is the first one (832 bytes). It was hardened on 28 Nov:
"Red-team review, fixes and rebuild" below has the ROM that is in the chip now,
its decision table, its messages and its timings. Flash images made for this
first ROM are refused by the new one ("flash: BAD SUM" three times, then
"flash: BAD SUM, stopped"): make them again with `sw/mkflashimg.py`.**

`sw/bootrom/of_boot.c` replaces the SoC Labs boot loader in this build only
(`run_flow.sh` builds it and synthesis reads it last; the project's own
`system/src/bootrom` is untouched, so the pad-ring flow keeps the SoC Labs ROM).
It was 832 bytes of the 2 kbyte ROM. At every reset it:

1. sets up the stream port and, with the mode strap high, UART2 at 38,400 baud
   for a 10 MHz clock (the SoC Labs loader does the same with a divider for
   240 MHz);
2. reads the first 16 bytes of the flash, through port pins P1[8..11] (plain SPI,
   commands 0xAB and 0x03), and if they are a valid header copies the program
   that follows them to the instruction memory, summing it;
3. clears REMAP and starts the program in the instruction memory.

| Flash holds | Reset was | The ROM |
| --- | --- | --- |
| nothing valid (an erased flash reads all ones) | any | starts what the instruction memory holds, as before |
| a program | power-on, the reset pin, FLASH_PROG released | copies it, checks the sum, starts it |
| a program whose sum is wrong | the same | stops with "flash: BAD SUM" (the instruction memory is then half written) |
| a program | the system's own: SYSRESETREQ from a debugger or the program, watchdog, lockup (`RSTINFO` not 0) | does not copy: starts what the instruction memory holds |
| a program | any, with 0x50494B53 in the data memory's first word (0x30000000) | does not copy |

The last two rows keep the other ways of loading a program working with a
programmed flash on the board. A debugger loads the instruction memory and
resets with SYSRESETREQ. A host on the host link resets the system with ADP's
reset bit, which the reset-cause register does not record: it writes that one
word as well as the program before it lets the reset go.

The header is `"NSOC"`, the length in bytes, the 32-bit sum of the program's
words, and the length inverted. `sw/mkflashimg.py PROGRAM.bin --bin flash.bin`
makes the flash contents from a program linked for address 0.

A 4 kbyte program takes about 1.2 million clock cycles to load: 0.12 s at
10 MHz (measured in simulation: 286 clock cycles a byte).

Messages (`nanosoc OpenFrame boot`, `flash: loaded` and so on) go to the stream
port and, in FT1248 + UART2 mode, to UART2: the board's USB serial port, GPIO 6.
The stream port stops taking characters when no host is connected, and the SoC
Labs loader would wait there for ever. This ROM gives a character 20,000 polls
(about 25 ms at 10 MHz, measured in simulation) and then leaves the stream port
alone.

### Writing the flash

With FLASH_PROG (GPIO 14; GPIO 35 with `OF_HARDEN_ADC2ND` from 9 Dec) high the chip is in reset and the wrapper passes four
pads straight through: the FTDI's CSB (GPIO 3), SCK (4) and SDI (2) to the
flash's CSB (39), CLK (40) and IO0 (41), and the flash's IO1 (42) back to the
FTDI's SDO (1). The flash is then an ordinary SPI flash on the FTDI's SPI port.
Letting FLASH_PROG go starts the chip from what was written.

The tool and its recipes (through the chip with FLASH_PROG, or on header J7 with
the chip held in reset) are `sw/flashprog.py` and `sw/README.md`; `BOARD.md` has
the bring-up steps. Not tried on hardware yet; the pass-through's delay is
constrained to 15 ns each way inside the chip.

### A program on its own

Two things differ when no host is connected:

- **Where it prints.** `UartPutc` in the SoC Labs retarget code writes to the
  stream port and waits while it is full. With no host the port takes nothing
  (GPIO 8 reads 1 through its pad pull-up; a pull-down there alone does not
  help, see "Pad map"). Print on UART2: `sw/board_uart.h`.
- **Pins left as inputs** need a level from the board: a bidirectional pad has
  no pull.

## Sensing interrupt, reset values, and the rebuild (18 and 19 Nov 2026)

### Sensing interrupt

| Register | Offset | Reset | Does |
| --- | --- | --- | --- |
| `irq_enable` | 0x118 | 0 | bit 0: interrupt while the FIFO holds a sample; bit 1: interrupt while the FIFO is full |

The interrupt is level and registered: it falls three clock cycles after the
read of `measurement_lo` that removes the condition. It is `EXP_IRQ[0]` of the
accelerator subsystem, the processor's interrupt 11 (`EXP0_Handler`); the other
three lines stay low. `sensing_irq_test` checks the register, that nothing
interrupts with both bits clear, that each of three conversions wakes the
processor from WFI exactly once, and that with bit 1 alone the interrupt waits
for the sixteenth sample.

The RTC prescaler's reset value is now 5,000,000, for the board's 10 MHz clock,
and `adc_samplediv` resets to 8: with the extracted ADC in the mixed-signal
flow a 240 ns sampling phase carries 1.4 % of the previous sample into the next,
and 480 ns does not. `sensing_driver_test` waits for a conversion under way
before it clears the FIFO.

### RTL simulation of the wrapper

Until now the wrapper's own RTL (pad configuration, memory sizes, reset) was only
ever simulated as gates. `sim/run_gl_sim.sh` with `RTL=1` runs the same
testbench and frame model on the RTL: the file list synthesis reads
(`sim/genus_flist_to_xrun.py`), the defines synthesis has, the OpenFrame boot
ROM, and models of the pre-hardened memory blocks. A change to the wrapper or
the boot ROM can be tried in a minute, and the gate-level logs can be compared
with RTL logs of the same design.

### What the rebuilds showed

Five place-and-route runs were needed before one ended clean. Each of the first
four found something the flow now handles:

- **Shorts in the memory blocks' edge strips.** A block's LEF obstructs met1 to
  met4 only over its cell rows, which leaves 4 to 18 um free inside every edge
  on every layer. NanoRoute used those strips to reach the pins sideways and as
  a channel for other nets. One run ended with three met1 shorts at a 512 byte
  block's top edge, the next with a met3 short at a 2 kbyte block's bottom
  edge; no repair pass removed them, ripping the nets up whole included.
  `floorplan.tcl` now keeps signals off met1 over the pre-hardened blocks, off
  met3 except in the 4.5 um at the right edge, and off met2 except at the edges
  with met2 pins. (The same file already kept them off met4, and off met3 over
  the 512 byte block, for the same reason.)
- **Setup at zero.** Three builds ended at +18, +3 and -11 ps on the half-cycle
  path into a memory block's address pins (the blocks take the address on the
  falling edge too). `route_setup.tcl` asks for 0.1 ns of setup margin, and
  `route_drc.tcl` now reports the worst setup and hold slack after its repairs
  and optimises once more if either is negative. On the final run that pass was
  needed (-14 ps before it, +13 ps after).
- **An antenna on a clock net.** The clock tree's nets are kept to met2 and
  met3, so NanoRoute cannot move one up a layer, and it does not put diodes on
  clock nets unless told to. One run ended with a single violation, on a clock
  buffer's input. `route_setup.tcl` now allows diodes on clock nets.
- **Two n-well gaps.** The extra optimisation pass made two cells smaller after
  the fillers were in, which left one free site in one row and two in another:
  gaps between n-wells that Innovus' `check_drc` does not look at and
  ChipFoundry's FEOL deck reports (`MR_nwell.SP.1`). `route_drc.tcl` fills the
  gaps again after the pass and writes `reports/filler_06_signoff.rpt`.

### Result

Final layout of 19 Nov (28,470 logic cells, 95 of them antenna diodes):

| Step | Result |
| --- | --- |
| Place and route, 30 ns | setup WNS +0.013 ns, hold WNS +0.034 ns |
| Post-route DRC (Innovus) | the 6 frame-pin markers only |
| Process antennas | no violations |
| Free sites in the rows (`check_filler`) | none |
| Stream-out | PASS, 0 warnings |
| Pegasus LVS | MATCH, 218 cells; port ties PASS (88 groups) |
| RTL, pad-ring design: `hello` and the nine project tests | all pass |
| RTL of the wrapper (`RTL=1`): those ten, `of_mem_test`, `of_boot_test`, and `hello` with `FLASH=boot`, `prog`, `skip`, `badsum` and with `NOHOST=1` | 17 runs, all as expected |
| Gate level, unit delay: the same 17 | all as expected; the host-side logs of every run identical to its RTL run |
| Gate level, SDF, memories as gates, 30 ns | `hello` at slow, typical and fast; `FLASH=boot`, `FLASH=prog`, `of_mem_test`, `sensing_irq_test` and `adc_trigger_test` at slow and fast; `NOHOST=1`, `rtc_time_test` and `clock_ctrl_test` at slow: all pass, no timing violation reported. Logs identical to RTL, but for one line of `sensing_irq_test`: the value of an ADC sample it prints, taken at a different instant (the host link is asynchronous). `of_boot_test` at slow and fast: pass as well, 18 runs in all |
| ChipFoundry FEOL deck | 1 violation: `MR_capm.SP.2` in the ADC macro (known) |
| ChipFoundry's other decks | BEOL 0 violations; off-grid, top cell, cell names, density, pin labels, zero-area, spike: PASS; XOR against the empty frame: 0 differences |
| ChipFoundry's own LVS and OEB, in their container | LVS PASS (77 min), OEB PASS |

"As expected" for `badsum` is the ROM stopping with "flash: BAD SUM" and the
program not running; for `NOHOST=1` it is the processor fetching the program's
first word with the stream port stalled.

## Checks (19 Nov 2026)

### IR drop and power

`signoff/run_ir_drop.sh` runs Innovus' early rail analysis on the routed
database: static drop on vccd1/vssd1, with six ideal sources on the met4 ring
where the frame's connection blocks strap its pins, wire resistance from the
PDK's extraction file (typical only), and a technology-only grid library.

The memory blocks' libraries have no power data, so the tools count the five
blocks as 0.3 mW. Their latch arrays clock an inverter and a clock gate per
byte every cycle. Genus on each block's gate netlist (33.33 MHz, typical, no
wire capacitance) gives 7.4, 3.9 and 2.5 mW for the 512-, 256- and 128-word
blocks: 23.7 mW for the five, against 18.1 mW for all the logic. The chip is
therefore about 41.5 mW at 33.33 MHz (23 mA), not the 14 mW estimated before.

| Case | Power | vccd1 drop | vssd1 rise | Largest wire current against the LEF's DC limit |
| --- | --- | --- | --- | --- |
| build of 16 Nov, libraries as they are | 18.1 mW | 1.85 mV | 1.83 mV | not run |
| build of 16 Nov, with the memories' power | 41.5 mW | 4.39 mV | 4.20 mV | 5.8 % |
| this build, with the memories' power | 41.8 mW | 4.54 mV | 4.35 mV | 5.8 % |
| this build, every current doubled | 83.6 mW | 9.07 mV | 8.70 mV | 11.5 % |

The worst point is the lower instruction-memory block, farthest from the
right-edge feeds. No node is near the 90 mV limit (5 % of 1.8 V). Not covered:
the grids inside the macros, the ADC's analog supply, pads and package, dynamic
drop, RMS and peak current limits. The extraction file ignores temperature:
allow a third more for hot wires.

### The comparator trim's capacitor

The comparator's offset trim is two arrays of `sarcta__C0`, a unit capacitor
made of met2 fingers, 8, 4, 2, 1 and 1 units on the five trim bits. No device
rule recognises it, and its schematic is an ideal 1.25 fF capacitor. LVS treats
it as a black box, which checks the array's wiring. Extraction did the same,
and a black box is netlisted from its schematic: so the extracted macro, like
the schematic, had ideal 1.25 fF units, and the metal of the units themselves
was never extracted.

Extracted from the layout (`analog/cadence/pv/run_pex.sh` with
`--filter-source "C (CP)"` and no black box; see `analog/cadence/pv/README.md`):

| Per array | As netlisted before | From the layout |
| --- | --- | --- |
| unit, plate to plate | 1.25 fF | 1.00 fF |
| bits 4 to 0 | 10 / 5 / 2.5 / 1.25 / 1.25 fF | 8.03 / 4.00 / 2.01 / 1.00 / 1.00 fF |
| common plate to the supplies | 2.3 fF | 3.8 fF |

| Comparator (extracted, Spectre, 27 C, 1.8 V) | Ideal units | Layout units |
| --- | --- | --- |
| one unit of trim, ss / tt / ff | 3.4 / 4.0 / 4.7 mV | 2.4 / 2.8 / 3.4 mV |
| full trim on one side, ss / tt / ff | 43 / 49 / 57 mV | 31 / 36 / 42 mV |
| decision delay at 10 mV, trim 0 / both sides at 31 | 1.95 / 2.53 ns | 1.97 / 2.37 ns |

The ratios are right (8.02 : 3.99 : 2.00 : 1 : 1); the absolute value is 20 %
low, and the trim's step and range are about 28 % smaller than every simulation
so far has shown. Whether that range still covers the comparator's offset is
for the analog team to judge. Two more things the extraction showed: bits 0 and
1 are one unit each, so the 32 codes give 17 levels; and only Quantus' typical
corner exists in the PDK, so there is no process spread on these numbers.

### Mixed-signal runs with the clock registers

The mixed-signal flow (the chip's own `sar_adc` RTL around the `sar_afe` macro
in Spectre) was rerun with the clock-register RTL, at the 30 ns clock the
constraints are for and at the board's 100 ns. The shim that stands in for
`sar_adc` there passes the two divider ports through, and the sample time
stamps match the digital runs at every setting.

Error of the code against an ideal 8-bit conversion of the same input, a 5 kHz
sine, typical corner, ideal input source:

| Clock | `adc_clkdiv` | `adc_samplediv` | Sampling | Schematic macro | Extracted macro | Extracted: gain | Extracted: previous sample carried over |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 30 ns | 4 | 0 | 240 ns | -1..+1 LSB | -2..+2 LSB | +3.1 % | 1.4 % |
| 30 ns | 4 | 8 | 480 ns | 0..+1 | -1..+2 | +2.3 % | 0.3 % |
| 30 ns | 4 | 16 | 960 ns | 0..+1 | -1..+2 | +2.2 % | 0.4 % |
| 30 ns | 8 | 0 | 480 ns | 0..+1 | -1..+2 | +2.6 % | 0.5 % |
| 100 ns | 4 | 0 | 800 ns | 0..+1 | -1..+2 | +2.2 % | 0.1 % |
| 100 ns | 2 | 0 | 400 ns | 0..+1 | -1..+2 | +2.5 % | 0.1 % |
| 100 ns | 1 | 0 | 200 ns | -1..+1 | -3..+2 | +4.0 % | 2.8 % |
| 100 ns | 4 | 40 | 8 us | 0..+1 | -1..+2 | +2.2 % | 0.1 % |
| 100 ns | 4 | 8 | 1.6 us | not run | -1..+2 | +2.2 % | 0.2 % |

The last row is the reset setting on the board. With the comparator's trim
capacitors taken from the layout (see "The comparator trim's capacitor") the
same run gives -1..+2 LSB, +2.4 % and 0.1 %: at trim code 0 the capacitors'
value does not show in the codes.

Carry-over up to about 0.5 % is noise: the schematic macro shows as much.

This explains the defect open since October ("+3 % gain on conversions that
follow each other within 10 us, in the extracted macro only"). It is two things:

- **A constant gain error of about +2.2 %** in the extracted macro. No clock or
  sampling setting removes it, and it is there after a 126 us idle as well. The
  extraction has 0.21 pF of parasitic on each capacitor array's top plate, which
  gives an error of this size.
- **1.4 % of the previous sample carried over** when the sampling phase is
  240 ns, which is too short for the sampling switch. From 400 ns up it is gone.
  The October analysis fitted a gain only, so the carry-over showed up as extra
  gain on back-to-back conversions.

Hence the reset value of `adc_samplediv`: 8, which makes the sampling phase
480 ns at a 30 ns clock and 1.6 us at the board's 100 ns, whatever the firmware
does. `adc_clkdiv` stays 4. At 10 MHz a divider of 1 needs `adc_samplediv` of 3
or more. Not run: process corners other than typical, and a source with real
impedance, which lengthens the sampling time needed.

### Timing at the pins

The constraints give every pin 0.1 ns of input or output delay and two clock
cycles, so the flow's reports only say that no pin is critical.
`signoff/run_io_timing.sh` reads the routed database with propagated clocks and
reports what the layout does at the wrapper's pins, the worse of the slow and
the fast corner, relative to the clock edge at the wrapper's clock pin:

| At the wrapper's pins (final layout) | |
| --- | --- |
| outputs (61 that a flop on the system clock drives) | valid 13.0 ns after the edge at the latest; none changes before 2.3 ns |
| inputs to flops on the system clock, the mode strap aside | setup at most 3.7 ns (GPIO 6); hold at most 3.9 ns |
| the mode strap (GPIO 11) | 12.7 ns of setup: it is combinational to several pads' enables, and static in use |
| debug port, against SWDCK (GPIO 20) | SWDIO valid 7.1 ns after the edge and not before 2.2 ns; SWDIO needs 0.4 ns of setup. The constraints give SWDIO no hold check against SWDCK |
| flash pass-through, pin to pin | 2.2 to 5.5 ns at the slow corner, 0.8 to 1.2 ns at the fast one |

The frame's pads come on top. From the PDK's library for the pad (fast, typical,
slow): the input buffer adds 0.7, 1.3 and 2.2 ns; the output driver in the
strong, fast-slew mode adds 3.3, 5.5 and 8.4 ns into 15 pF. The clock goes
through an input buffer too, so for an input the two largely cancel, and an
output is valid about 24 ns after the clock edge at the package pin in the worst
case (2.2 + 13.0 + 8.4).

What it means:

- Every input the processor reads goes through a two-flop synchroniser or is a
  strap, and the host link and the UARTs are asynchronous to anything outside,
  so the hold figure constrains nothing on the board. A device that wanted to
  share the chip's clock would have to respect it.
- The pass-through is 13 to 16 ns each way with the pads at the slow corner
  (13 for the clock, 15 for the data coming back). With a flash that answers
  within 7 ns, a programming clock of 8 MHz leaves a wide margin; above about
  14 MHz the read data is late at the slow corner.

## RTC through a system reset, the ADC macro's two layout items, final layout (19 Nov 2026)

### The RTC keeps the time through a system reset

The RTC's power-on reset was tied to the system reset, because only `HRESETn`
reached `accelerator_subsystem`: every reset, a debugger's or the program's own
included, put the time back to zero. `PORESETn` now reaches it (one port added
on `nanosoc_region_exp` and on `nanosoc_ss_expansion`, connected to
`SYS_PORESETn` in `nanosoc_system`). The reset pin and power-on assert it;
SYSRESETREQ, the watchdog and lockup do not. The RTC, the divider that makes
its tick and the `rtc_prescale` register are reset by it alone, so the time goes
on counting at the same rate through a system reset. `rtc_warm_reset_test`
loads a time, asks for a system reset, and checks afterwards that the prescale
register kept its value and that the time has gone on from where it was.

### The ADC macro's two layout items

Both were in ChipFoundry's way and both are fixed in the cells' layouts, with
the smallest change that does it (`analog/cadence/pv/README.md` has the
coordinates).

| Item | Was | Is |
| --- | --- | --- |
| `MR_capm.SP.2` in `bootstrap_sw`: ChipFoundry's FEOL deck wants 1.2 um between a MIM capacitor's bottom plate and met3 that does not touch it | the met3 pad of a 3 x 2 via stack 0.75 um from a boost capacitor's plate: 1 violation, a hard precheck failure | the stack is 2 x 2 cuts (+0.6 ohm): 0 violations |
| solid met2 in `carray_8b`: ChipFoundry asks for no solid metal wider than 30 um | the `vssa` shield under the capacitor array: a 76.4 um solid square fits | five more 1.0 um slots in the same polygon: 27.3 um. No other layer of the macro is above 6.9 um |

- Pegasus DRC and LVS of the changed cells and of the macro: as before (no real
  violation; match, with the trim capacitor as a black box and extracted).
- Extraction against the previous one: the same 656 MIM capacitors and 98
  transistors; each top plate 0.6 to 0.7 % less capacitance to everything else,
  the bottom plates of bits 7 to 4 0.4 to 1.0 % less, nothing beyond 1 %. Slots
  3.4 um wide, tried first, put 8.4 fF of each top plate onto the substrate and
  moved the upper bits' bottom plates by up to 2 %; at 1.0 um it is 0.5 fF.
- Mixed-signal run at the reset setting on the board's clock: codes within
  -1..+2 LSB, gain +2.1 %, carry-over 0.1 %, as before the fixes.
- The macro's LEF is unchanged (outline, pins, obstructions), so the fixed
  macro goes into the routed layout at stream-out, with no new place and route.
  Its timing libraries change by 0.2 fF on one pin; timing of the routed layout
  with them is unchanged.

### Antenna repair in the pad-ring flow

`ASIC_ours/Cadence/scripts/route_setup.tcl` has the antenna settings of the
OpenFrame flow. In a full run of the pad-ring flow with them, routing left 86
violations after its layer changes and the diodes removed all of them; the run
ended with no DRC violation and timing met.

### Result

Final layout: the RTC change built with the flow as it now is, which ended clean
on its first run, and the corrected ADC macro.

| Step | Result |
| --- | --- |
| Place and route, 30 ns | setup WNS +0.170 ns, hold WNS +0.049 ns |
| Post-route DRC (Innovus), process antennas, free sites | the 6 frame-pin markers only; none; none |
| Stream-out with the corrected macro | PASS, 0 warnings |
| Pegasus LVS | MATCH, 224 cells; port ties PASS (88 groups) |
| RTL of the wrapper: the tests of 18 Nov, `rtc_warm_reset_test`, and the five flash scenarios | 18 runs, all as expected |
| Gate level, unit delay: the same 18 | all as expected; the host-side logs of every run identical to its RTL run |
| Gate level, SDF, memories as gates, 30 ns | 20 runs, all pass: `hello` at slow, typical and fast; `FLASH=boot`, `FLASH=prog`, `of_mem_test`, `sensing_irq_test`, `adc_trigger_test`, `rtc_warm_reset_test` and `of_boot_test` at slow and fast; `NOHOST=1`, `rtc_time_test` and `clock_ctrl_test` at slow. Logs identical to RTL, but for one line of `sensing_irq_test` (the value of an ADC sample it prints, taken at a different instant). No timing violation reported at slow or typical. Each fast-corner run reports the same 16 setup warnings, all at the first flop of the host link's input synchroniser, where the testbench's asynchronous input changes near the clock edge |
| ChipFoundry's ten decks, run natively | all PASS: FEOL 0 violations (the first build with none), BEOL 0; off-grid, top cell, cell names, density (clear area li1 58.9 %, m1 79.1 %, m2 94.1 %, m3 96.0 %, m4 72.7 %, m5 67.2 %), pin labels, zero-area, spike; XOR against the empty frame: 0 differences |
| `cf precheck` in ChipFoundry's container, every check | **passed**: 12 of 12, their LVS and OEB included (the optional Magic DRC was not run) |

The precheck ran in the local rehearsal project directory. Nothing has been
registered with or sent to ChipFoundry.

## The ADC macro on the team's current cells (20 Nov 2026)

The ADC macro was rebuilt on the two cells the team had redesigned since it was
made: the capacitor array of #135 and the resized sampling switch of the
`bootstrap-sw` branch. `analog/cadence/pv/README.md` has what came from where
and the checks on the macro itself.

- **The array** has no solid met2 plane any more, so the slots cut into that
  plane on 19 Nov are gone with it. The largest solid square of metal in the
  macro is 6.9 um (met3), and 4.8 um on met2.
- **The switch** has a larger enable inverter. ChipFoundry's FEOL deck still
  reported `MR_capm.SP.2` on it, in metal that had not changed, so the via-stack
  change of 19 Nov was made on it again.
- **For the chip nothing moves.** The macro's outline, pins and obstructions
  are the same. In its LEF only the `sample` pin's gate area changes, and in
  its timing libraries that pin's capacitance (57 to 79 fF). So the routed
  layout of 19 Nov is kept, and the new macro goes in at stream-out, as the
  corrected one did then.

### Result

| Step | Result |
| --- | --- |
| Timing of the routed layout with the new macro's libraries | setup WNS +0.170 ns, hold WNS +0.049 ns, as before; no transition or capacitance violation. The slew of `sample` at the macro, slow corner, goes from 0.96 to 1.13 ns (the limit is 1.5 ns) |
| Stream-out with the new macro | PASS, 0 warnings |
| Pegasus LVS | MATCH, 224 cells; port ties PASS (88 groups) |
| SDF written with the new libraries | the gate netlist is the same; 12 of 452,491 SDF lines differ from the file simulated on 19 Nov: the date, and the delays of the `sample` net and its driver |
| Gate level, that SDF, memories as gates: `adc_trigger_test` at slow and fast | pass; logs identical to RTL and to the 19 Nov runs. The fast run has the same 16 setup warnings at the host link's input synchroniser, the slow run none |
| ChipFoundry's ten decks, run natively | all PASS: FEOL 0 violations, BEOL 0; off-grid, top cell, cell names, density (clear area li1 58.9 %, m1 79.1 %, m2 94.3 %, m3 96.0 %, m4 72.7 %, m5 67.2 %), pin labels, zero-area, spike; XOR against the empty frame: 0 differences |
| `cf precheck` in ChipFoundry's container, every check | **passed**: 12 of 12, their LVS and OEB included (the optional Magic DRC was not run) |

The other simulations of 19 Nov were not run again: the RTL, the gate netlist
and every delay outside the `sample` net are the same.

### The ADC with the new cells

The mixed-signal runs of "Mixed-signal runs with the clock registers" again,
on the rebuilt macro (the chip's `sar_adc` RTL around the macro in Spectre, a
5 kHz sine, typical corner, ideal input source):

| Clock | `adc_clkdiv` | `adc_samplediv` | Sampling | Schematic macro | Extracted macro | Extracted: gain | Extracted: previous sample carried over | Extracted, macro of 19 Nov |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 100 ns | 4 | 8 | 1.6 us | 0..+1 LSB | -1..+2 LSB | +1.5 % | 0.3 % | -1..+2 LSB, +2.1 %, 0.1 % |
| 30 ns | 4 | 0 | 240 ns | -1..+1 LSB | -2..+2 LSB | +2.3 % | 1.4 % | -2..+2 LSB, +3.1 %, 1.4 % |
| 30 ns | 4 | 8 | 480 ns | 0..+1 LSB | -1..+1 LSB | +1.4 % | 0.5 % | -1..+2 LSB, +2.3 %, 0.3 % |
| 100 ns | 4 | 0 | 800 ns | 0..+1 LSB | -1..+2 LSB | +1.5 % | 0.2 % | -1..+2 LSB, +2.2 %, 0.1 % |
| 100 ns | 1 | 0 | 200 ns | -1..+1 LSB | -3..+1 LSB | +3.4 % | 2.5 % | -3..+2 LSB, +4.0 %, 2.8 % |

The first row is the reset setting on the board. The 240 ns row is 120
conversions, the others 52. All ten runs end with Spectre reporting no error
and the firmware test passing.

- **At the reset setting the codes are within -1..+2 LSB, as before, and the
  gain error falls from +2.1 to +1.5 %.** The new array's top plates have less
  capacitance to `vss` and `vref` (198 to 139 fF in the extraction), and the
  gain error falls by the same factor. That fits the explanation of 19 Nov; the
  item stays open at +1.5 %.
- **The gain error is 0.6 to 0.9 of a percentage point lower at every
  setting**, for the same reason.
- **The schematic macro gives the same codes as before**, conversion for
  conversion, at the four settings that had a schematic run on 19 Nov. The
  inverter's new sizes change no code.
- **The carry-over at a short sampling phase is not changed by the resized
  switch.** With the extracted macro it is 1.4 % at 240 ns, as before, and
  2.5 % at 200 ns (2.8 %); a difference under about 0.5 % is within the fit's
  scatter. With the schematic macro 200 ns gives 1.4 % before and after. So a
  short sampling phase still carries over part of the previous sample, and the
  reset value of `adc_samplediv` (8, a sampling phase of 480 ns at 30 ns and
  1.6 us on the board) is still what keeps it out.
- **The extracted runs take two to three times as long** as on 19 Nov (41 to
  99 minutes each): the extraction of the new array is larger (18.7k
  resistors, from 10.2k).

## After the merge into main (28 Nov 2026)

Every result above is for the layout built on 19 Nov with the ADC macro of
20 Nov. This work was then rebased onto main, which had taken other work in the
meantime:

| Now on main | In the signed-off layout |
| --- | --- |
| Ten fixes to the sensing peripheral's RTL, a conversion timeout (`status[6]`), byte strobes on the clock registers and `irq_enable` (#145, #146) | no |
| A new power plan for the ADC macro's supplies: 20 um rings for `vdda1`, `vssa1` and the reference, none for `vccd1`, and the macro's `vdd` pin no longer wired (#142) | no (replaced on 28 Nov by the plan on `vccd2`/`vssd2`, below) |
| A scan-chain script, `Cadence/scripts/dft_setup.tcl`, off on main at the time (`DFT 0`) | no (on since 5 Dec, see "Scan chains") |
| The new capacitor array (#135) | yes, since 20 Nov |

- **Checked on the rebased RTL:** the 16 firmware tests pass in RTL simulation
  of the pad-ring chip's testbench (Xcelium), `rtc_warm_reset_test` and
  `sensing_reset_test` among them; that is not the OpenFrame wrapper's bench
  (`sim/run_gl_sim.sh` with `RTL=1`), which was run on this RTL only later (next
  section). The
  peripheral's block and wrapper benches (`make verify` in
  `agriculture_soc_main`) pass apart from its two open ADC items; its two UVM
  benches were not run.
- **Not run again:** synthesis, place and route, the sign-off, gate-level
  simulation, the mixed-signal runs, ChipFoundry's checks. main's flow does not
  reproduce the layout above: its power plan expects an ADC macro without a
  `vdd` pin.
- **Where the two lines of work met:** `rtc_prescale` keeps its reset by the
  power-on reset alone and takes the byte strobes; `sensing_reset_test` now
  expects it to keep its value through a system reset.
- `rtc_control_2.v` read `pt_setup_done` above its declaration, which Xcelium
  and Genus reject (Verilator and Icarus do not). The declaration moved up in
  #145.

`TODO.md` has the rebuild and what has to be settled before it.

## Red-team review, fixes and rebuild (28 Nov 2026)

The design was reviewed end to end on 28 Nov, from the files to be submitted to
a sensor reading on the development board, by reviewers working independently
of the people who built it. What they found that could be fixed in the chip was
fixed on separate branches, each change was reviewed again by someone other than
its author (the boot ROM three times), and the branches were combined and
rebuilt. This section is what changed. Everything above it describes the layout
of 19 and 20 Nov unless it says otherwise.

### What changed in the chip

| Change | Why | Checked by |
| --- | --- | --- |
| **The ADC macro has one supply, one ground and the reference** (`vdda`, `vssa`, `vref`; no `vdd`, no `vss`), on the frame's `vccd2`, `vssd2` and the net of pad 15. No wire inside the macro moved. Its views are generated from one supply table, and it carries fill-block shapes over the capacitor arrays and substrate taps of its own (`../macros/sar_afe/README.md`) | `vdda1` is a 3.3 V rail in ChipFoundry's documents; the macro's old `vdd` pin was left open by the power plan; a supply could be open and every check still pass | macro LVS and DRC; `signoff/check_macro_supplies.py` on the chip's extracted layout; the model stops a simulation if a supply is missing |
| **Power plan for `vccd2`, `vssd2` and the reference** (`Cadence/scripts/power_plan.tcl`): rings round the macro fed from the frame's pins on the left edge, the core grid kept clear of them, the standard cells on `vccd1`/`vssd1` | the plan on main named the cells' pins `vccd`/`vssd`, its stripe blockage was smaller than the rings, and it had never been run | the script checks itself and stops: both ends of every macro strap connected, every feeder via a full array, every grid stripe present, each net one connected piece |
| **Reset held 64 clock edges after the frame releases it** (`rtl/openframe_project_wrapper.v`) | the frame's pads pass nothing during its power-on reset, so the chip decided its pin configuration from TEST and SE before reading them; seven of eight power-up states gave a test configuration | `sim/run_por_mode.sh`: 24 power-up cases, and TEST or SE still high for up to 61 edges after the release |
| **UART2 receives from its pad** (GPIO 5) with the mode strap high, and the timers' external inputs come from their pads | they were looped back from the chip's own outputs, as in the SoC Labs chip | `sim/run_uart2_rx.sh`, both strap settings |
| **Pull-ups while undriven on GPIO 3, GPIO 8, and GPIO 5 with the strap high; GPIO 1 driven during flash programming only while the flash is selected** | floating inputs on a bare board; GPIO 1 fought the USB chip | `sim/run_pad_pullups.sh`, `FLASH=prog` |
| **Boot ROM hardened** (below) | a watchdog or lockup reset never reloaded the program; one bad read stopped the chip; a blank flash started whatever the memory held | the scenarios below; three review rounds |
| **ADC control logic:** calibration counts its seven steps, `clkc` is a plain gate (the peripheral verification's ADC-CAL and ADC-CLKC), and a time-out that coincides with a finishing conversion no longer stores a stale sample | found by the peripheral's verification and by review | the peripheral's benches with no open bug left; mixed-signal runs of calibration on the macro's schematic and extracted netlists |
| **Timing sign-off with margins:** hold in five views (fast and slow, hot and cold, typical), 5 % derates, 0.1 ns of clock uncertainty and 0.5 ns for hold at the memory blocks, the memory blocks' clocks advanced by their internal clock delay, every clock propagated, the ADC macro's control pins timed. Clock period 50 ns (it was 30 ns) | the 19 Nov layout met hold by 0.049 ns with no margin at all, was never checked at the slow corner, and fails there by 0.115 ns at the data memory's data pins | `signoff/timing_margins.tcl`, the `.mmmc`, `Cadence/inputs/constraints.sdc`; `signoff/run_hold_whatif.sh` re-times an existing database |
| **A build is tied to a commit** (`Cadence/scripts/run_flow.sh`, `signoff/git_state.sh`): every stage is stamped, the stream-out refuses a database whose inputs differ from the checkout, and the boot ROM that is synthesised must be the reference image | a setup script can switch the checkout to another branch without saying so; it happened during the review | the stamps in `Cadence/outputs` and beside the sign-off database |

Not changed, and to know: SWDIO has no pull-up (see "Pad map"); the comparator
needs the common mode of the two inputs at 0.7 V or above, so a single-ended
sensor goes on VINP with VINN held at about 1.2 V, never with VINN at ground.
Full scale is plus or minus the reference across the two inputs (code = 128 +
128 (VINP - VINN) / VREF in the ideal model), so with VINN at 1.2 V and a 1.8 V
reference VINP from 0 to 1.8 V gives codes 42 to 170: about 7 of the 8 bits;
calibration nulls whatever the input pins present while it runs, so firmware runs
it only with the inputs shorted or at rest, and a triggered calibration is
followed by a second, unrequested one (clear the calibration bit and take one
more conversion before using the result).

### The boot ROM now

`sw/bootrom/of_boot.c`, 1,440 bytes of 2,048. Its sha256 is in
`sw/bootrom/of_bootrom.ref`; `make check` there compares a build with it, and
`sim/run_gl_sim.sh` and `Cadence/scripts/run_flow.sh` stop on any other image
(`BOOTROM_UNCHECKED=1` lets a simulation try a change). At every reset:

| Flash holds | Reset was | Instruction memory | The ROM |
| --- | --- | --- | --- |
| a program | power-on, reset pin, FLASH_PROG, or ADP's reset without the skip word (RSTINFO 0) | any | copies it with word 0 held at 0, checks the sum from the flash and again over what the memory itself returns, writes word 0 and compares it with what the memory returns, starts it: "flash: loaded" |
| a program | watchdog or lockup (RSTINFO bit 1 or 2) | any | clears those bits, prints which, copies again |
| a program | SYSRESETREQ only (RSTINFO exactly 1) | a vector table | does not copy: "flash: skipped, warm reset" |
| a program | RSTINFO 0 and 0x50494B53 at 0x30000000 | a vector table | does not copy: "flash: skipped, host" |
| a program | either of the last two | not a vector table (including any interrupted or rejected copy) | copies from the flash |
| a program read wrong | any that reads | any | "flash: BAD SUM", waits 20 ms, reads again, three times in all |
| a program the memory does not hold | the same | any | "memory: BAD SUM", the same retries, then "memory: BAD SUM, stopped" |
| a program whose sum stays wrong | the same | word 0 is 0 | "flash: BAD SUM, stopped" |
| nothing valid in three looks 20 ms apart | any | a vector table | "flash: no image", starts it |
| nothing valid | any | not a vector table | "flash: no image, memory: no program, stopped" |

- The skip word is cleared at every reset at which it is found, whether or not
  it is used.
- Stopped, the ROM has REMAP cleared and repeats its line every 0.12 s.
- The sum is the CRC-32 of the program's bytes (`zlib.crc32`); `sw/mkflashimg.py`
  writes it.
- At 10 MHz a 4 kbyte program takes 0.175 s to load and a blank flash costs
  41 ms. With UART2 on, the ROM waits 0.65 ms (25 bit times) after its last line
  before it starts the program, so the line arrives whole.
- The top 100 bytes of the data memory's first kilobyte (0x3000039C to
  0x300003FF) are overwritten at every reset: the ROM's stack.
- A program never sees the watchdog or lockup bits of RSTINFO (the ROM clears
  them), and a SYSRESETREQ never reloads from the flash: a program that has
  rewritten the flash and wants the new image resets by the watchdog.
- A debugger, in any of the stopped states (REMAP is 0, address 0 is the
  instruction memory): halt, load the whole image at 0, request a system reset;
  the ROM prints "flash: skipped, warm reset" and starts it. If the probe
  attaches before the ROM has stopped (REMAP still 1, address 0 is the ROM and
  ignores writes): halt, load at 0x20000000, or write 0 to 0x4001F000 and load
  at 0, then request the reset.
- A host that uploads over the host link while the flash holds a program should
  wait for REMAP to read 0 first: the ROM may still be copying.
- Once REMAP reads 0 a program is running out of the instruction memory, and an
  upload overwrites it while it runs. **Halt the processor before uploading over
  a running program** (a debug probe on GPIO 20 and 21), or first make it run a
  parking loop that the upload does not overwrite. The FPGA build (pull request
  #156) parks the processor before every upload for this reason: without it, an
  image with its own reset, run while half written, rebooted the system, its debug
  controller (ADP) included, in a loop, and the debug link did not recover from a
  reconnect alone. ADP is reset by the system reset on the chip as well; this is
  inferred from the FPGA kit, not seen in a simulation here.

### Result (28 Nov 2026, Genus/Innovus 22.10, Pegasus 23.2, Xcelium 24.09)

The build of commit 64c2be6 of the combined branch: every change above, the boot
ROM checked against its reference by the flow, clock period 50 ns, the memory
blocks fetched fresh by `fetch_dffram.sh`. Synthesis 13 min, place and route
28 min; every stage stamped with that commit on an unmodified tree. Two trial
builds earlier in the day, of the same tree before its last review round,
closed the same way.

| Check | Result |
| --- | --- |
| Innovus DRC, antenna | 0, 0 |
| Set-up, slow view, 5 % derates | +0.130 ns (typical +10.8 ns) |
| Hold with 0.1 ns of uncertainty (0.5 ns at the memory blocks) and 5 % derates | fast +0.058 ns, cold +0.050, typical +0.093, slow +0.132, slow and cold +0.100 |
| Hold at the data memory's data pins, which failed by 0.115 ns at the slow corner in the 19 Nov layout | after the 0.5 ns margin and the derates: cold +0.097 ns, fast +0.170, typical +0.555, slow +1.41, slow and cold +2.00. The instruction memory's pins have +0.38 ns or more in every view |
| Stream-out with ChipFoundry's PDK copy, GDS check | pass |
| Pegasus DRC, before fill | nothing in our routing, nothing on the ADC macro: `CDR.li.5` and `licon.8a` inside standard cells, `x.prBndry` inside the memory blocks and the connection blocks, as before. Minimum-density rules open (no fill here) |
| Pegasus LVS | match: 216 cells compared, none mismatching |
| ADC macro's supplies in the extracted layout | `vdda` on `vccd2`, `vssa` on `vssd2`, `vref` on `analog_io[15]`, nothing else on those nets at the macro |
| Port ties (`signoff/lvs_port_ties.py`, run with `python3`) | 88 groups identical |
| ChipFoundry's decks run natively (`signoff/run_precheck_native.sh`, cf-precheck 1.3.7's decks) | 10 of 10 pass: top cell, cell names, XOR against the empty frame (0 differences), FEOL, BEOL, off-grid, metal density, pin labels, zero-area, spikes |
| ChipFoundry's container precheck (`cf precheck` 1.4.0, 14 checks: adds their LVS, the output-enable check and the two new checks), run on 5 Dec on this build's GDS | all 14 pass: top cell, XOR (0 differences), FEOL (the 1.4.0 deck), BEOL, off-grid, metal density, pin labels, zero-area, spikes, cell names, OpenRAM, their LVS, the output-enable check (0 errors, 17 warnings) and the ROM image check; the optional Magic DRC was not asked for. The 17 warnings: the five pads that switch drive mode at run time (GPIO 0, 3, 5, 8, 39), GPIO 7 (always an output), the unused analog pads 12, 13 and 22, the ADC pads 15 to 17 (their connection is inside the black-boxed macro) and GPIO 19 (scan enable, with no load in a layout without scan). The recorded hash is that of the checked GDS. |

Simulation of this tree and this build:

| What | Result |
| --- | --- |
| RTL, the wrapper in the frame model (`RTL=1`), 44 scenarios | 42 pass; the other two are the bench's small memories (`debug_tests`' lockup sub-test, `sensing_reset_test`; see below) |
| The sensing peripheral's own benches (`make verify` in `agriculture_soc_main`) | 21 of 23 steps pass with no bug excused; its two UVM benches need a UVM library the build machine does not have |
| Gate level, unit delay: `hello`, the ADC trigger test, calibration, the sensing interrupt, the RTC through a warm reset | pass |
| Gate level, the debug port (`debug_tests`) | power-up, CPU, DP and AP identification, base address, wake from deep sleep by the debugger, word, halfword and byte access, power-down pass; the lockup sub-test fails as at RTL (the test image's stack) |
| Gate level with SDF and the memory blocks as their own gate netlists and SDF (`MEM_GATES=1`), 50 ns clock: `hello`, the memory test `of_mem_test`, at the slow, typical and fast corners; the ADC trigger test and the flash boot at slow and fast | all pass. No timing violation at the slow corner; at the typical and fast corners only on the first stage of the host link's input synchronisers, which the bench's host drives asynchronously |
| Gate level: UART2 from its pad, the flash written through the chip, the pad pull-ups, `hello` over the host link in both strap settings | pass |
| Gate level: the boot ROM's 19 scenarios (`FLASH=`, `BOARD=1`, `PINRESET=`, the three memory faults, `of_boot_test`) | all as the table above says |
| Gate level: the board run (`sim/run_board_sim.sh`: strap high, no host, program from the flash, 100 ns clock) | pass: the ROM's three lines and the logger's lines on UART2 |
| Mixed-signal, whole chip with the new macro, board's reset setting | schematic netlist: codes within 0 to +1 of ideal, gain +0.02 %; extracted netlist: -1 to +1, gain +1.36 % (the top-plate parasitic known since 20 Nov) |
| Mixed-signal, calibration with +20 mV, 0 and -20 mV across the inputs | converges onto 0x80 from every start, schematic and extracted |
| Mixed-signal, input common mode (schematic macro) | correct from 0.55 V at the typical corner and from 0.7 V slow and cold, up to 1.55 V; single-ended with the second input at 1.2 V correct, with it at ground wrong |

To know when repeating these:

- **An SDF run means something only with `MEM_GATES=1`.** The bench's own memory
  model has no delay from clock to output, and the layout now brings the memory
  blocks' clocks about 3 ns ahead of the flops' (the blocks have that delay
  inside). With the netlist's delays the model's read data can be captured a
  cycle early: `hello` with fast-corner SDF and the model does not finish, and
  passes with the blocks as gates. `run_gl_sim.sh` warns.
- The SDF runs' clock is the constraint, 50 ns. The script's default limit of
  3.3 ms then suits `hello` and the ADC trigger test only: give the longer
  tests `TIMEOUT_NS` (40 ms for the sensing tests at unit delay, 100 ms for
  `of_mem_test` with SDF).
- The SDF is written without the sign-off derates (`sim/write_sim_netlist.tcl`).
- The memory blocks' own `timing/lib` files draw four TECHLIB-1204 messages
  (their voltage unit is written `1v`); the tools ignore the attribute, as they
  did on 19 Nov. The synthesis log's one error line, RCLP-203 (a low-power rule
  check that does not finish), is in the 19 Nov log as well, with the same
  counts.
- The timing check at sign-off lists 583 unconstrained endpoints in each view:
  508 are the frame's static pad-configuration ports and outputs tied to its
  constants, 65 are pins of the wrapper's 64-stage reset-hold register behind
  the asynchronous reset ports, 10 first stages of synchronisers. (With scan
  chains: 9,340 in each functional view, the same 583 plus the scan-data and
  scan-enable pins of the 4,378 scan flops, constant in functional mode, and one
  test-point flop on the RTC; 9,423 in the scan-shift view, which does not time
  capture.)
- Not covered by anything above: ChipFoundry's fill and what it does to the ADC
  macro; coupling and real via resistance in timing (the wires are extracted
  from the LEF's capacitance table); IR drop on the ADC's supplies; the debug
  port and the peripheral tests with SDF; mismatch and noise in the ADC; any
  hardware.

### New in `sim/` and `sw/`

| File | Does |
| --- | --- |
| `sim/run_board_sim.sh`, `sim/of_board_mon.sv` | a program run the way the board runs it: strap high by the pad's pull-up, no host, program from the flash, 100 ns clock, UART2's pad decoded at 38,400 baud |
| `sw/board_uart.h`, `sw/testcodes/of_logger*` | printing on UART2 for a program that runs alone; a logger that prints a sample every 10 s |
| `sim/run_por_mode.sh`, `sim/of_por_mon.sv` | the pin configuration after reset for every power-up state, under both readings of the pads during the power-on reset (`OF_PADS_READ_IN_POR`) |
| `sim/run_uart2_rx.sh`, `sim/of_uart2_rx_mon.sv`, `sim/of_uart2_idle_mon.sv` | UART2's receiver from its pad (strap high) and unchanged from the SoC Labs chip (strap low) |
| `sim/run_pad_pullups.sh`, `sim/of_strap_high.sv` | GPIO 8 with no host; `hello` over the host link in both strap settings |
| `sim/run_gl_sim.sh` | new `FLASH=` scenarios: `blank`, `glitch`, `none`, `upload`, `rescue`, `swapped`, `memfault` (with `MEMFAULT="<word> [<bit>]"`), `busy`, `staleskip`; `BOARD=1`, `PINRESET=`, `DBGRESET=`. With no `FLASH` the run now carries the skip word and prints "flash: skipped, host". The hardened ROM's scenarios need their own time limits: do not force one on all of them |
| `signoff/check_macro_supplies.py` | every ADC macro's supply pins in the extracted layout against what its views say, for each kind config.tcl's `adc_macros` names |
| `signoff/run_hold_whatif.sh`, `signoff/hold_whatif.tcl` | re-times an existing database under the new views and margins, read-only |

`sensing_regmap_test` is 884 bytes too big for the 4 kbyte instruction memory
even built small, and its build then waits for ever: leave it out of a
regression in this bench. `debug_tests`' last sub-test (lockup) fails here
because the prebuilt image puts its stack above the 1 kbyte data memory; its ten
debug-port checks pass, and the whole test passes on the SoC Labs bench with the
same glue. `sensing_reset_test` keeps state in words that alias into the stack
here.

## Scan chains (5 Dec 2026)

A teammate's scan-chain branch (pull request #157, made on the tree before the
28 Nov fixes) was merged onto the 28 Nov tree (merge commit 19a6416), with three
follow-ups: the reset-hold register kept out of scan (103e5dd), and the IR-drop
script, the equivalence runner and the scan bench brought onto the macro's
`vdda`/`vssa`/`vref` pins and the reference on pad 15 (5e1174e, aa2fcb3). `DFT` is 1
in `Cadence/scripts/config.tcl`, and `Cadence/scripts/dft_setup.tcl` inserts muxed
scan in synthesis.

**Two layouts exist.** The layout of 28 Nov (commit 64c2be6, no scan chains;
"Red-team review, fixes and rebuild") is signed off, ChipFoundry's container
precheck included. The layout with scan chains passed the sign-off chain in the
table further down on 5 Dec, ChipFoundry's container precheck and the
gate-level simulations included. `TODO.md`, "Owed for the layout with scan chains", has the list. Which
of the two is submitted is the project lead's decision.

The build of 5e1174e (5 Dec, every stage stamped with that commit on an unmodified
tree) passed the flow's own sign-off stage. The commit after it, aa2fcb3, changes
only the scan bench and the equivalence runner, which are not build inputs.

| Check | Result |
| --- | --- |
| Innovus DRC, antenna | 0, 0 |
| Set-up, 5 % derates | slow +0.262 ns, typical +10.536, scan shift +23.414 |
| Hold with the 28 Nov margins (scan shift: 0.05 ns of uncertainty) | cold +0.050 ns, fast +0.071, typical +0.122, slow +0.237, slow and cold +0.149, scan shift +0.054 |

Two timing items from the review of this build are open (`TODO.md`): five
max-transition violations at sign-off that the sign-off stage does not count,
and a set-up slack on rising-to-falling-edge paths that is probably overstated.

Sign-off of that build on 5 Dec (routed database of 5e1174e; check scripts of aa2fcb3):

| Check | Result |
| --- | --- |
| Stream-out with ChipFoundry's PDK copy | pass |
| Scan check (`signoff/run_scan_check.sh`) | membership pass; all four chains shift with the expected latency and drive their pads; nothing shifts after a functional reset; from scan mode, and from the test mode that TEST falling near the end of the reset hold selects, each of the three reset sources with TEST low brings the pads back to the system configuration |
| Timing in every view (`signoff/run_sta.sh`) | no failing endpoint; the same slacks as the build's own stage |
| The links between scan flops at the corners the flow does not check (read-only re-time, 0.05 ns of uncertainty) | fast (as built) +0.054 ns; slow: none failing; cold: one link at -0.015 ns; slow and cold: the same link at -0.078 ns (from the 1 Hz divider into the RTC's control logic, where the chain passes onto the muxed clock). Paths from the scan-in pins are left out: they depend on when the tester changes its data |
| Set-up at the slow corner with one clock source latency for both edges (read-only re-time) | -0.052 ns at one endpoint, where the flow reports +0.262 ns; the 28 Nov layout -0.164 ns at seven endpoints, where the flow reported +0.130 ns. Clock-tree synthesis stores different latencies for the two edges of the clock and the tightest path is a half-cycle path, so both layouts really close at 50.1 to 50.3 ns and not at 50. At the board's 100 ns there are about 25 ns to spare |
| Transitions | five load pins of the instruction memory's data outputs, each driven by the memory block over 1.4 to 1.5 mm of wire with no buffer: typical view only, up to 1.69 ns against a limit of 1.5 ns (the 28 Nov layout has none). Set-up slack through them is +27.9 ns at the slow corner. The flow's pass rule does not count them |
| Clock-gating checks (the scan clock muxes among them) | set-up +0.437 ns, hold +0.094 ns |
| Pegasus DRC, before fill | nothing in our routing or on the macro; `CDR.li.5` and `licon.8a` inside standard cells and `x.prBndry` in the DFFRAM and connection blocks, as on 28 Nov |
| Fill with the Cadence fill deck, then DRC of the filled layout (`../Cadence/signoff/run_fill.sh`) | every windowed density rule of the Cadence deck passes after fill, diffusion at 28 % or more in every 700 um window included; two whole-chip minimums of 33 % are missed for the wrapper alone (met1 32.2 %, met3 29.9 %). ChipFoundry fills with their own tool: this shows the layout can be filled to these rules, not what their fill will give |
| The open PDK's own fill generator and density script (`generate_fill.py`, `check_density.py`), on the 1.8 x 2.0 mm round the macro | against that script's limits: diffusion fails in every 700 um window (20 to 23 % in plain core, limit 33 %); met4 is over 60 % in a third of the windows; the windows holding the macro fall short on li1, met1, met2, met3 and met5. ChipFoundry's own example design, filled and checked the same way over the same region, fails those limits as widely (123 to 247 of 340 windows on every layer but poly), so they cannot be the deciding check as they stand |
| Pegasus LVS | match, 218 cells; `vdda` on `vccd2`, `vssa` on `vssd2`, `vref` on `analog_io[15]`; port ties: 88 groups identical |
| IR drop, core | worst drop plus bounce 2.5 mV; no current-limit violation |
| IR drop, ADC supplies (`signoff/run_ir_drop_analog.sh`, sources on each pad's own pins, 15 uA on `vdda` and on the reference) | `vccd2` 4.9 ohm from pad to macro, the reference 2.5 ohm on chip, `vssd2` 10.7 ohm; drops of 0.07, 0.04 and 0.32 mV against half an LSB of 7 mV. The first run of the day, before the sources were corrected, gave 5.3 ohm on `vssd2` |
| Equivalence (`signoff/run_lec.sh <dir> both`, `cfg_scan` held at 0) | RTL against the synthesis netlist: pass, no non-equivalent point; synthesis against the routed netlist: pass, 5,143 points |
| Structure of the reset path on the routed netlist | pass: the 64 reset-hold flops are not scan cells and their clear depends only on the three pins; the configuration block's reset synchroniser is cleared only by the last hold stage, and its mode flops only by that synchroniser; no other flop at the wrapper's top level. The same check fails on the first synthesis of the merge, which had the hold register in a chain |
| Gate level, unit delay | `hello`, the ADC trigger, calibration, interrupt and warm-reset tests pass; `debug_tests` fails only its lockup sub-test, as on 28 Nov |
| Gate level, memories as gates, with SDF | `hello` and `of_mem_test` at slow, typical and fast, the ADC trigger test at slow and fast: pass |
| Gate level: flash boot with the memories as gates and SDF | slow and fast: the program is loaded from the flash and runs |
| Gate level: the checks of the 28 Nov wrapper changes (reset hold, UART2 receive, pull-ups, mode strap) | all pass |
| Gate level: the 19 boot scenarios and the board run | all 19 scenarios behave as the boot ROM's decision table says (blank flash, good image, programming through the pass-through, skip word, no host, pin reset, a glitch and a busy flash, upload, rescue, no flash, bad sum, swapped image, the three memory faults, the boot test); the board run passes: the ROM's lines and then the logger's samples (`t=10 adc=132` ...) arrive on UART2 |
| ChipFoundry's container precheck 1.4.0 on this build's GDS | all 14 pass, their LVS included; the output-enable check gives 0 errors and 16 warnings, the same pads as on the 28 Nov layout less GPIO 19 (scan enable now has its load). The recorded hash is that of the checked GDS |
| The five firmware tests added by the FPGA work (#156), on this RTL in the OpenFrame bench | pass (2.3 to 3.2 kbyte images) |


### The chains

As synthesised at 5e1174e (`Cadence/outputs/openframe_project_wrapper_scan_chains_44pin.rep`;
on build 6 of 8 Dec `chain_ACCEL` has 1,540 flops, the others as below, 4,983 scan
flops in all: the four converters' logic):

| Chain | Scan in | Scan out | Test clock | Length |
| --- | --- | --- | --- | --- |
| `chain_ACCEL` | GPIO 24 (P0[0]) | GPIO 0 (P1[0]) | CLK, GPIO 38: 10 flops on the falling edge, then 925 on the rising edge | 935 (934 clocks from scan in to scan out) |
| `chain_TOP_1` | GPIO 25 (P0[1]) | GPIO 7 (P1[1]) | SWDCK, GPIO 20 (the flops clocked by SWDCK) | 107 |
| `chain_TOP_2` | GPIO 26 (P0[2]) | GPIO 8 (P1[2]) | CLK, GPIO 38 | 1,668 |
| `chain_TOP_3` | GPIO 27 (P0[3]) | GPIO 9 (P1[3]) | CLK, GPIO 38 | 1,668 |

- 4,378 scan flops. Not scanned: the configuration block (`nanosoc_chip_cfg`, 22
  flops), which decides the mode, and the wrapper's 64-stage reset-hold register,
  whose last stage is that block's reset (scanned, shift data would reset the chip
  and end scan mode in the middle of a shift).
- `chain_ACCEL` is the accelerator subsystem alone (the ADC's control logic, the
  sensing peripheral, the RTC), with scan partitions of its own.
- Synthesis added test points, all selected by the scan-mode signal: the ADC's
  divided clock and the RTC's 1 Hz tick are taken from CLK, and the RTC's reset is
  held off. With `cfg_scan` at 0 they pass the functional signals.
- **Place and route reorders the flops within a chain** (`reorder_scan` after
  clock-tree synthesis), so the bit order of a routed layout is not that of the
  synthesis report. The flow does not write the routed order out: take it from
  the routed database before using the chains on a tester. The lengths and the
  flops in each chain are those of the report: `run_scan_check.sh` requires it.

### Entering scan mode

From `nanosoc_chip_cfg.v` and the wrapper's reset hold; `sim/tb_scan_gl.v` does
the same:

1. CLK running on GPIO 38; FLASH_PROG (GPIO 14; 35 with the second peripheral from 9 Dec) low or open; SE (GPIO 19) low;
   TEST (GPIO 18) high.
2. Hold the frame's reset low (or power up), then release it.
3. Keep TEST high until at least the 72nd rising edge of CLK after the release.
   The wrapper holds the chip's reset for 64 edges and the configuration block
   needs 8 more: it decides the mode from TEST as sampled at edges 59 to 68 (TEST
   must be high at all of them), sets `cfg_scan` at edge 71 and releases the
   system at edge 72. Do not shift before edge 73 (the bench waits 100).
4. Shift: SE high, scan data on GPIO 24-27, CLK (GPIO 38) and SWDCK (GPIO 20)
   pulsed, scan data out on GPIO 0, 7, 8 and 9, read before the next rising edge.
5. Scan mode ends only with a reset: the frame's reset, its power-on reset or
   FLASH_PROG high clears `cfg_scan`. TEST has no effect after edge 72.

SE and the scan inputs reach the chains only through gates with `cfg_scan`:
outside scan mode SE changes nothing (in the netlist it has no other load), and
GPIO 24-27 are ordinary port pins.

**In normal use TEST must be low at every release of reset or of FLASH_PROG.** The
pad's pull-down does that while nothing drives GPIO 18. A chip that leaves reset
in scan mode by mistake still boots and prints (UART2, the flash and the boot ROM
are not touched by scan), but the ADC and the RTC tick are clocked from CLK, the
RTC's reset is held off, GPIO 0, 7, 8 and 9 carry the chain outputs, and SWD is
off: readings are wrong with no other sign.

### What scan does on the development board

From the RTL; not simulated with the board's parts.

- During a shift every port register is a scan flop. The configuration block
  overrides only P0[0..3] and P1[0..3]; every other port pad follows shift data.
  GPIO 36, 37 and 39-42 then send random SPI traffic to the board's flash, which
  can include a write enable followed by an erase or a program: **reprogram the
  flash after any scan session.** GPIO 1 can fight the USB chip (FTDI), which
  drives that line when it is not in SPI mode; GPIO 0 an attached host adapter;
  GPIO 43 the LED.
- GPIO 38 is driven by the board's 10 MHz oscillator: a tester has to use that
  clock, or the oscillator has to be disabled (the board's schematic decides
  whether it can be).
- Apart from GPIO 38 the board has nothing on the scan pads (24-27, 0, 7-9, 18-20).
- (9 Dec) During a shift the converters are clocked hard (round 4, dft-8, measured on build 6's netlist, four
  converters): `sample` pulses as short as 100 ns high and 100 ns low, the comparator clock and the DAC words
  changing on most cycles. Every pin state also occurs in normal operation, and no mode touches the supplies or the
  analog pads (they are fixed in analog mode), so no damage is expected; that a bootstrapped switch with 100 ns
  phases only boosts less was not simulated, nor was the second peripheral's macros' behaviour in a shift. A sensor
  on an analog input sees the sampling switches open and close at that rate. The flash: `BOARD.md` S9.

### What can be tested

**Since 7 Dec: stuck-at patterns from Modus** (`signoff/run_atpg.sh`): on build 6
the full chip at 98.65 % static test coverage and the ADC block at 99.92 % (its
comparators mocked by pseudo-inputs), every pattern simulated with SDF at two
corners, 0 miscompares; scan capture is timed in the sign-off (two views in the
flow, three more in `signoff/sta_signoff.tcl`). The rest of this section is as of
5 Dec, before that, and says why synthesis's own pattern-generation output is not
used:

- The test protocol (`.testproc`) only forces TEST and the reset input at time 0,
  with no reset pulse and no clocks. The three test-mode hookups (`cfg_scan`, the
  reset synchroniser's last stage, and `cfg_scan` AND SE) come from non-scan flops
  that reach their test values only after the 72-edge sequence above, so to an
  ATPG tool scan enable and test mode are unknown. The protocol does not hold the
  power-on reset or FLASH_PROG either.
- `1_synthesis.tcl` redirects Genus' pattern-generation export, which Genus does
  not support for that format: `Cadence/outputs/openframe_project_wrapper_atpg_44pin`
  is empty, and the protocol and the tool's command file land in
  `Cadence/scripts/` instead, untracked.
- (5 Dec) Capture was not timed in any view; it is now (above).

None of this needs a silicon change. To use the chains for more than a flush test:
a hand-written test setup (the reset low then high with TEST at 1, then 80 CLK
pulses), pin constraints holding `porb_l` at 1 and FLASH_PROG at 0, a 100 ns
period (the protocol has 50 ns; timing was checked at 100 ns), a capture-timing
check, and an ATPG tool.

## Known gaps

`TODO.md` beside this file is the list of open items; the ones below are the
background for some of them.

**Decided or accepted without a written record until 9 Dec** (found by the audits of the five design reviews;
each was judged in a review or a ledger, one line each here so that the next reader sees it):

- **No second ESD stage on the analog pads.** Each analog pad reaches the macros' sampling switches (one of them
  thin-oxide, `sar_macro`) and, on pad 15, the bit drivers, behind only the frame's 150 ohm and primary diodes; no
  diode or clamp on the chip side, no closed guard ring round the pad-connected diffusion (latch-up and ESD review,
  9 Dec, from build 7's layout; pads 10, 11, 22, 23 have the same pad setting). The project lead's decision of
  9 Dec: none on build 7's four converters, and none on the first peripheral's four on the next trial build (the
  team's macros); an improved combined macro, in work, adds clamp diodes at the second peripheral's two converters'
  inputs. The board's handling rule and current limit stand for every analog pin of every build (`BOARD.md`,
  "Handling the analog pins", A9).
- **The 5 V NMOS of the thick-oxide switches have no `hvntm` layer** (converters 1 and 3; on a chip from this tree
  also the second peripheral's `sar_macro_zg2`): "Open questions to the shuttle operator".
- **The shuttle's LVS abstracts the ADC macros** (and the memory blocks): "Open questions to the shuttle operator";
  our own transistor-level LVS is the only check of their insides.
- **The controls to each macro are decoded from the SAR logic's state, not registered** (round 2, 5 Dec,
  rv2-adc-digital-L5): they can glitch for 0.2 to 1 ns while the comparator's clock is low (round 4, glitch-3), and
  nothing in the sign-off checks a macro's inputs against its clock (the macro's library has no such arc). Accepted
  for this tape-out: the measured margins are large; a glitch monitor at every macro's inputs runs in every
  gate-level simulation (round 4, glitch-4). (Measured on build 6's four macros; the second peripheral's were not.)
- **The toggle of `clk1hz_reg` (the RTC's 1 Hz tick) is not hold-checked**: its loop on one flop is cut in the
  constraints (round 2, rv2-cdc-reset-L1). A loop on a single flop is safe by cell design; a later revision may
  retime it as `sar_adc` does its divider.
- **The macros' LEF obstructs met5 over most of the macro** (270 x 422 um of 294 x 569 um in `sar_macro.lef`), the
  fill-block shape counted as metal. Judged harmless in the round-4 ledger: the chip's power plan keeps met5 off
  the macros anyway.
- **Every digital pad is set to fast slew and full drive** (round 3, pads-6). Its consequence, ringing on 2 to 4 ns
  edges on the board's traces, is in `BOARD.md` section 5 item 6.
- **An asynchronous system reset during a conversion cuts the comparator's evaluate pulse short** (round 4,
  glitch-1: 4.6 to 4.9 ns left at the fast corner, a runt by the 5 ns rule) and, landing while the ADC clock is
  high, can leave a 0.33 ns runt on converter 1's clock pin at the slow corner (glitch-2: two branches of the reset
  buffering). Harmless: the conversion is abandoned and the next one starts with the sampling phase.
- **What the macros' timing model cannot see** (round 4, clocks-5): the DAC's settling within the half period, the
  comparator's slow decision at a low common mode, and the order of `sample` and the comparator's reset are not
  timed; they are covered by the half-period rule and the firmware rules (`BOARD.md` T2, A5, T4), not by static
  timing.
- **ATPG reports `[Severe]` contention warnings on the ADC pads** (round 4, dft-6: TSV-093 and TTC-078 on
  `analog_io[12, 13, 16, 17]` on build 6; the second peripheral's pads were not run): a modelling artefact (the macros reach Modus as black boxes with no port
  directions, so their inputs look like drivers); there is no real contention. A test house would stop on them:
  give Modus the macros' port lists or hand this sentence over as the waiver.
- **The ADC block's production coverage** (round 4, dft-5) counts the comparators as pseudo-inputs: a tester cannot
  reproduce those mocks, so the analog part is tested only by converting known inputs at bring-up (`BOARD.md`
  steps 7 and 9).
- **The macro LEF understates the met3 partial antenna area on the control pins by about 5 %** (round 4, macro-3):
  accepted for this tape-out (the macros are frozen); for the next export.
- **The reference's narrowest metal is a 0.64 um met2 at pad 15** (round 4, emir-4): no fix needed; the live-fitting
  rule (`BOARD.md` S2) covers the case where it could matter.
- **The two whole-chip density minimums come from our fill deck's patterns** (round 4, physev-2): the optional fix
  was not taken; the operator's own fill decides ("Open questions to the shuttle operator").
- **Unconstrained endpoints**: "Red-team review, fixes and rebuild" gives 9,340 in each functional view and 4,378
  scan flops for the layout of that section; build 6 has 10,550 (4,983 scan-data and 4,983 scan-enable pins plus
  584 others; round 4, clocks-4). Not counted on any build of this tree.

**Earlier gaps** (the background of older items):

- **No process-antenna check existed** before the rebuild of 16 Nov (see
  "Dev-board pad map and clock registers"); the builds described under "Memories"
  each have a handful of violations.
- **The ADC macro's supply is the frame's `vccd2`** since 28 Nov (it was
  `vdda1`). The macro's devices are 1.8 V (see "Pad map").
- **Nothing here has run on hardware.** In particular the flash loader and the
  programming pass-through ("Booting from the board's flash") are verified in
  simulation against a model of the flash written for the purpose
  (`sim/spiflash_model.v`), not against the part on the board.

- **The memories have changed** to DFFRAM (see "Memories"); what follows is why.
  ChipFoundry has told us that they do not waive
  DRC results inside SRAM macros and do not accept OpenRAM macros from their
  December 2026 run on: the relaxed bit-cell rules are allowed only under the core
  area ID layer, and only for pre-approved macros. The routes they give are their
  own SRAM (shipped as a pin-only outline, which passes their deck) or DFFRAM
  (standard cells only). DFFRAM's 8 kbyte block is 1.59 x 1.57 mm, so four do not
  fit this 3.09 mm-wide core; its 4 kbyte block is 1.58 x 0.79 mm (1.25 mm2), 2 kbytes
  0.79 x 0.79 mm, 1 kbyte 0.79 x 0.40 mm. The four OpenRAM macros then took 3.2 mm2
  (1.11 x 0.72 mm each). The test programs fit 4 kbytes when built for size (see
  "Firmware size"), so a 4 kbyte instruction memory and a 1 kbyte data memory in
  DFFRAM would take about half the area the memories take now. The PDK's own
  `sky130_sram_macros` fail the deck in the same rule families as ours.
- The memory blocks are ChipFoundry's pre-hardened DFFRAM (OL-DFFRAM), unmodified,
  and a black box in every LVS above (theirs included). No OpenRAM macro is left:
  cf-precheck 1.4.0's `openram_sram_check` fails any layout with a cell whose name
  contains `openram` or starts with `sky130_sram_`, and no cell of this chip matches.
- At transistor level the four macros match in the chip (builds 6 and 7, `run_lvs.sh
  --full adc`), on an LVS-only copy with each macro's substrate isolated (see "The
  candidate"); the shuttle's LVS takes them as abstracts.
- ChipFoundry's container precheck (1.4.0, run locally) passes 14 of 14 on builds 6 and 7,
  the layout with scan chains and the four converters. ChipFoundry runs the
  official precheck again on every submission. With ChipFoundry's standard-cell
  version the Cadence deck adds two library-internal results (`CDR.npc.2`, one
  more `licon.8a`).
- No metal fill in the submitted layout: ChipFoundry fills the chip when they
  integrate it. Our chain fills a copy with the Cadence fill deck only to check
  density: on builds 6 and 7 every windowed rule then passes, and the whole-chip met1
  (32.1 %) and met3 (30.3 %) minimums of 33 % are short. Judged by the open PDK's
  own window limits the same filled layout fails met1 almost everywhere; which
  check and which fill ChipFoundry apply is to be read from the files they return after a submission ("Open questions to the shuttle operator"). Their precheck
  checks only the maximum density. Their knowledge-base article on fill and density
  (23 Nov 2026) says: their fill honours the fill-block layers DIFFBLOCK (65/98),
  LIBLOCK (67/98) and MET1BLOCK to MET5BLOCK (68/98 to 72/98), the layers of the
  ADC macro's fill blocks; the density rules are checked on the filled chip and there are no
  density waivers; the blocked area still counts. It asks designers to run the
  PDK's density check (700 um windows) with no fill inside blocked areas, and to
  submit an intermediate version early to get the filled chip and its DRC back.
  The open_pdks version that ChipFoundry's
  OpenFrame template pins (3e0e31dc, Magic 1.0.493) takes only the older
  fill-obstruction layers (22/24, 33/24, 62/24, 105/52, 107/24, 112/4, 117/4) and
  none of the 98 set. The macros of 994ffbc carry both sets (that version has no
  li1 block from GDS, so its li1 fill could still land under the arrays, shielded
  from the top plates). Which PDK their fill step uses is not published.
- The low-power checks still report 96 errors by design: 86 unused analog inout pads
  have no driver, and the 10 frame supplies this design does not use have no
  power/ground function in the UPF. Five of those (the unused grounds) therefore
  carry `USE POWER` on their pins.
- The UPF's `ADC_VREF` supply net is empty in the layout (the reference is net
  `analog_io[15]`), so the UPF and the layout name the reference differently.
- Analog routes on builds 6 and 7 (the same figures): the reference comes in on the `analog_io` path, with
  the pad's series ESD resistor (about 150 ohm), then 4.3 to 5.8 ohm of route to the
  four macros; inside each macro about 245 pF decouple `vdda` and 49 pF the
  reference. The inputs are two-pin nets, pad to macro, with no buffer or diode, as
  ChipFoundry requires: 9.5 to 21.0 ohm, pair 1's `vp` 1.3 ohm above its `vn`.
  Supply and ground come from the frame's `vccd2`/`vssd2` pins: 3.5 to 4.5 and 4.7
  to 5.0 ohm to each macro. Dynamic accuracy is from the transistor-level benches,
  not from these static figures.
- ChipFoundry asks for no solid metal wider than 30 um anywhere in the die (their
  article on large metal polygons; above 100 um they call it high risk). No design
  rule checks this. The rings, stripes and straps drawn by this flow are at most
  24 um wide but one: on build 17m a 60 x 60 um met3 plate on the reference net
  under pad 15, a stripe of that net (above the 30 um and below the 100 um; to be
  split on the next build: `TODO.md`). In the ADC macro the largest solid square is 6.9 um (met3), and
  4.8 um on met2, since the new capacitor array of 20 Nov (the 76 um square of
  solid met2 in the earlier array is gone); the macros of 994ffbc and the memory
  blocks have not been measured.
- The chip made the ADC reference with `sky130_fd_io__top_gpiovrefv2` and
  `vrefcapv2` pad cells. The frame has no equivalent: the reference has to be
  supplied on the pad or generated in the user area.
- The frame's `vdda1` is not used since 28 Nov (the ADC is on `vccd2`).
- The logic occupies about 1 mm2 in the middle of a 14.5 mm2 core, far from the
  pads; the floorplan has not been tuned for wire length.
