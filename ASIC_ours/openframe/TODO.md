# To do before tape-out

Open items found while putting nanosoc in the OpenFrame wrapper and checking it
(`README.md` has the background for each). Recorded 17 Nov 2026, worked
through on 20 Nov, again on 28 Nov after the red-team review and the rebuild
(README, "Red-team review, fixes and rebuild"), and on 5 Dec after the scan
chains were merged (README, "Scan chains"). Tick an item when it is settled,
or delete it with a line in the commit message saying why. A ticked item says in
one line what settled it.

## Which layout

The candidate is **build 6 of 8 Dec, commit bbf4ba1** (README, "The candidate"):
four converters on `sar_macro` and `sar_macro_hv` (the macros of 994ffbc), signed
off by the flow and by the chain. A rebuild with the layout fixes of review round 4
(antenna repair after the last hold repair, antenna data for the memory blocks'
pins, the stale-lane fix, small items) is being prepared; it replaces build 6 once
the list below passes on it. Every earlier layout (the 28 Nov one, 64c2be6, no
scan; the scan layouts of 5 to 7 Dec on `sar_afe`; builds 1 to 5 of 8 Dec) is
superseded. The sections after the next are kept for their history.

**8 Dec, afternoon:** the rebuild is build 7 (a829971), and after it comes a train of
builds of the hardening round (README, "The hardening round": it names the newest
signed-off build and what it holds). The list below was worked through on build 7 by
the chain (README, the same section, for what each step showed); the sections after it
are kept for their history.

## The hardening round (8 Dec): owed on the first build that has each feature

The sign-off chain takes its counts from the configuration and can be run in lanes
(README, "The chain in lanes"); every check was tried on build 7's outputs and on
doctored copies. What no layout has shown yet, each with what a failure looks like:

- [ ] **The chain on a layout with a feature on.** Expected lines: census `memory
      block DFFRAM128x32 x4` and no 256-word block with the two-block data memory;
      the whole-chip antenna judge `recorded blocks not in this layout (skipped):
      DFFRAM256x32`, and `DFFRAM512x32: the released block's record` with 27 items when
      `of_dffram512` is `release` (then `MEMORY_LIMIT_FACTOR=2` must pass); with the
      second peripheral six macros, six comparator gates, two dividers, converters 4
      and 5 on pads 22/23 and 10/11, the ADC scan test run twice. A count that is not
      the configuration's fails in the step that counts it, with both numbers.
- [ ] **The lanes side by side** on one build: the times in the README are sums of
      steps measured one after another.
- [ ] **The shuttle's precheck through `signoff/run_precheck_cf.sh`**, a whole run (131
      min on build 6 by hand; the runner was tried with three quick checks), and the
      output-enable list on a build with more analog pads: 20 warnings are predicted
      with pads 10, 11, 22, 23 analog (16 today); the flash read block's pads (36, 37,
      39 to 42) are expected unchanged (pad 39 its two known warnings, the others
      none): a difference there is a finding against the wrapper, not a new list.
- [x] **The antenna records of the two new macro kinds** (`sar_macro_z`, `sar_macro_g`
      and their mirrors): each cell alone has the thick-oxide macro's four known items
      to the digit and bare control pins only besides (16 on `sar_macro_z`, 6 on
      `sar_macro_g`); both are in `antenna_adc.py`'s table, in
      `signoff/antenna_chip_known_adc.json` and in `cf/macros_blackbox.v`. A further kind
      goes the same way: `signoff/run_antenna_chip.sh <macro.gds> <out> <macro>` and
      `antenna_adc.py` on the macro's own GDS, the items looked at, then one entry and
      one record (`antenna_chip_judge.py --print-record`). Until then every net of that
      kind over a limit fails, on purpose.
- [ ] **A chip with `sar_macro_z` or `sar_macro_g`**: no build instantiates them yet.
      Written and proven on stand-ins, owed on the first layout: the census, the macro
      GDS check and the macro antenna check with their known items (six macros of four
      kinds); the step `sampleedges` (at a `sar_macro_z` kind the falling edges of
      `sample`, `samplep` and `samplez` within 5 ns in every view, the order reported:
      the flow's `run_adc_sample_edges.sh`; the verdict requires `ADC_EDGES: PASS`);
      `fill_in_macros.py` on the filled layout (no fill under a fill block of its
      layer, no new device from fill poly or fill diffusion: `sar_macro_g` leaves gates
      under no block; the met5 fill over `sar_macro_z`'s three switches is reported, as
      its builder decided); the hold what-if's `166 control pins ... 4 extra`; the
      macro antenna check's row for `sar_macro_g`'s `sample` pin, judged on its 1.7455
      um2 of thin-oxide gate (the 1.0 um2 thick-oxide gate left out and listed); the
      step `ffscan` (the flip-flop memories on or off the scan chains as the build's
      records say).
- [ ] **ATPG on a routed build of the round.** Done so far: the per-peripheral loop
      and the fast path on build 7's routed netlist (one peripheral: 74 tests, every one
      with parallel scan load and the first three serially, both SDF corners, no
      miscompare); the cut points on build 9's synthesis netlist (4 + 2 in two blocks);
      the flip-flop memory's treatment on build 9's synthesis netlist, Modus only
      (`signoff/atpg_ffmem.py`: 14,688 cells set apart, the coverage 95.74 % with the
      write paths counted in, 98.48 % by the tool's own figure). Owed: the second
      peripheral's block through Modus (its instance name holds a dot), the whole-chip
      part on a routed netlist with the flip-flop memory and its simulation, and the
      decision whether the write paths count against the floor if the routed netlist
      falls under 95 % with them.
- [ ] **The chain's tool steps from another tree** (`CHAIN_DB`, `OF_FLOW_DIR`): the
      judges were run so on builds 7 and 8; the equivalence check, the timing and the
      rail checks through that path have not been.
- [ ] **The flash read block on a build**: the census's count of its flops (the RTL has
      160), the six flash pads in the shuttle's output-enable report (expected
      unchanged), the ROM read-back against `of_bootrom_xip.ref`, and the pin timing's
      judged round trip (expected within the board's 100 ns; each leg is bounded at
      30 ns in the constraints).
- [ ] **The timing script to its end from the round's tree** (`run_sta.sh` with the
      divider line: stopped by a time limit on a loaded machine after the gate lines;
      the first chain run from the merged tree is its test).

## Sign-off of a layout on the new ADC macros (done on build 6; owed on the rebuild)

`signoff/run_chain.sh <tree> <out>` runs these in order on one build, each into the
new output directory; each line says what build 6 showed.

- [ ] **The build** (`Cadence/scripts/run_flow.sh`) to the end of its sign-off
      stage: no failing endpoint in any view at the hold target (0.10 ns), Innovus
      DRC and process antennas 0 under the rules of our own, no pin over
      max_transition. (Build 6: DRC 0, antenna 0, set-up +0.145, hold +0.100 ns.
      Build 4 showed that a hold buffer added after routing can leave one antenna
      violation: the rebuild's sign-off stage repairs antennas after its last
      optimisation.)
- [ ] **Stream-out** (`signoff/run_stream_out.sh`): every master found, the
      four macros' GDS merged, every macro pin reached. (Build 6: PASS.)
- [ ] **Pegasus DRC** before and after fill (`../Cadence/signoff/run_chip_drc.sh`,
      `run_fill.sh`): nothing in our routing or on a macro. (Build 6: the known
      standard-cell and memory-internal results only; after fill every windowed
      density rule passes, the met1 rule round the macros included, which builds 2
      and 3 failed: the macros of 994ffbc draw grounded met1 under their unit
      capacitors; the whole-chip met1 32.1 % and met3 30.3 % minimums of 33 % are
      short, as on every layout.)
- [ ] **Pegasus LVS** (`signoff/run_lvs.sh`): MATCH with the macros as black
      boxes, `check_macro_supplies.py` PASS, port ties PASS; and `--bb-default
      --full adc` (every macro at transistor level, on an LVS-only copy with the
      substrate-isolation marker over each macro). (Build 6: all PASS, MATCH.)
- [ ] **ChipFoundry's precheck** in their container on exactly the GDS to be
      submitted (`signoff/make_cf_project.sh`). (Build 6: 14 of 14, 1.4.0, local.
      Since 8 Dec the project's LVS configuration also lists the macros for the
      substrate cut, `EXTRACT_CREATE_SUBCUT`: not yet run in the container.)
- [ ] **The rails and the reference's route** (`signoff/run_ir_drop_analog.sh`,
      one CPU, the measured currents): every drop within 3.5 mV, with the pad term
      within 7 mV; each supply's route from its pad pin to each macro's pin within
      10 ohm (for the reference the bound of the 8 Dec decision, whose 15 ohm is
      the route to the worst node, about twice the pin-to-pin figure; the pad's
      resistor sets the error, the route does not); an empty analysis fails.
      (Build 6: 0.001 / 0.040 / 0.032 mV, 2.17 mV with the pad; reference 4.3 to
      5.8, `vccd2` 3.5 to 4.5, `vssd2` 4.7 to 5.0 ohm.)
- [ ] **The inputs' routes** (`signoff/run_signal_reff.sh`): `vp`/`vn` per
      converter. (Build 6: 9.5 to 21.0 ohm, pair 1's `vp` 1.3 ohm above its `vn`.)
- [ ] **Antenna in and round the macros** (`signoff/antenna_adc.py`):
      `ANTENNA_ADC: PASS` with the known item below found exactly eight times.
      (Build 6: PASS with the script of e020717.)
- [ ] **Antenna over the whole chip** (`signoff/run_antenna_chip.sh`):
      `ANTENNA_CHIP_JUDGE: PASS`: nothing in our own routing, the memory blocks'
      and the macros' known items exactly as recorded. (Build 6: FAIL on exactly
      five of our routes into memory pins at met3: two into the 128-word memory's
      data pins, 531 and 593 against 400, three into the 512-word instruction
      memory's pins over our 2200 + 400 A rule only: the rebuild's antenna data for
      the memories' pins is to remove them.)
- [x] **Antenna, one known item: our judgment (8 Dec), not a waiver from anyone
      else.** In every new macro (both arrays, both switch kinds, mirrored or
      not), the gate of the termination-capacitor driver `XI9` in each
      `cdac_8b` is tied to a 9,452 um2 ground-plane fragment of met2 before met4
      joins it to `vssa`: partial side-area ratio met2 35,973, met3 34,369,
      against the sky130 rule's 3,748 for its 3.9 um2 (5.8 um2 with the
      thick-oxide switch) of diffusion. We accept it: the plane has substrate
      taps; a damaged oxide cannot disturb a conversion (the dummy plate is
      static), at worst it loads the reference. `antenna_adc.py` prints it as
      KNOWN and fails on any other net, on this one if its ratio leaves the
      recorded band, and if it is not found exactly twice per layer per macro
      kind (eight times on a chip with both kinds). Since the macros of 994ffbc
      the same net is named in the macro's top cell rather than in
      `<macro>__sar`: grounded met1 squares under the unit capacitors join the
      plane through via1 cuts drawn there. Same gate, same plane, same ratios
      (measured on the builds of 76dde1d and bbf4ba1); the squares reach the gate
      only through met2 and add nothing. A rule-by-the-letter antenna check at
      the shuttle or the foundry may still flag it. The array's owner has been
      told in #163.
- [x] **The memory blocks' own antenna violations: a known risk, not ours to
      repair (8 Dec, review round 4, antenna-1).** The pre-built DFFRAM blocks
      carry violations inside them: at met1 84 items over 400 (worst 819), met2 9
      (worst 532), met3 35 (worst 1,802 without diffusion; 4,215 against 2,200 +
      400 A, 10 of them over the PDK's own 2,600 + 400 A), met4 5 (worst 3,120).
      Nothing but the whole-chip check looks inside the blocks; a cure means other
      memory blocks, not proposed for this tape-out. `antenna_chip_judge.py` lists
      them counted per block, so that a new one fails. For the shuttle: question in
      the email.
- [ ] **Scan** (`signoff/run_scan_check.sh`), **the reset structure**
      (`signoff/reset_struct_check.py`) and **the ADC through scan**
      (`signoff/run_adc_scan_test.sh`). (Build 6: PASS, PASS, PASS.)
- [ ] **Equivalence** (`signoff/run_lec.sh <dir> both`): the unmapped points are
      listed by class, and a gate-level one left not mapped fails. (Build 6: PASS.)
- [ ] **Timing** in every view (`signoff/run_sta.sh`), the slow-cold corner's
      set-up at the board's 100 ns, the comparators' clock gates by name, scan
      capture at five corners. (Build 6: every view PASS; slow-cold +21.4 ns at
      100 ns; gates +0.53 ns or more.)
- [ ] **ATPG** (`signoff/run_atpg.sh`). (Build 6: full part 98.65 %, ADC part
      99.92 % with the force-point fix of 136ac8a, the one aborted fault tested in
      the second pass; every pattern simulated at two corners, 0 miscompares.)
- [ ] **Gate level** with the macros' model, with SDF: the boot, the ADC trigger
      and calibration tests, the board run. (Build 6: verif's batch.)
- [x] **`sensing_cal_test` failed 2 of its 4 checks with four converters**
      (found by the RTL package, 8 Dec): `adc_inst_en` resets with all four
      converters on, and the test expected one lane. Fixed in the test (8 Dec):
      it reads the number of converters (`adc_inst_num`), switches them all on,
      calibrates every one at the same trigger and checks that the calibration
      sample is 0 in every lane and that nothing is set above the converters'
      lanes. It passes with four converters (chip RTL, `run_gl_sim.sh RTL=1
      SMALL_SW=1`) and with one (the project's Xcelium entry point).
- [x] **Board and firmware conditions** (8 Dec): in `BOARD.md`, each with where it
      was measured (the reference from a stiff 1.8 V source with 10 uF and 100 nF at
      the pin; half an ADC clock period at least 400 ns, `adc_clkdiv` at least 4 at
      10 MHz; inputs' common mode at least 0.70 V; ...). Kept in the firmware by
      its own rules.

## Owed for the layout with scan chains

Each on the routed database of one build of the scan tree, each into a new output
directory (a check run into an old one can report the old result).

- [x] **The build itself:** the build of 5e1174e passed its sign-off stage on
      5 Dec: no failing endpoint in the three set-up and six hold views, Innovus
      DRC and process antennas at 0 (README, "Scan chains").
- [ ] **Five max-transition violations at sign-off** in that build (worst
      0.187 ns over; the 28 Nov build had none, and the route stage ended with
      none): find the nets and the view (`report_constraint -drv_violation_type
      max_transition -all_violators` on the database), repair if they are on a
      functional net, and add these violations to `route_drc.tcl`'s fail list.
      **5 Dec:** found: the pins are loads of the instruction memory's data outputs
      (`do_lo[2]`, `do_lo[11]` and others), each driven by the memory block
      itself over 1.4 to 1.5 mm of wire with no buffer, typical view only, up
      to 1.69 ns against 1.5 ns. Set-up slack through them is +27.9 ns at the
      slow corner, so nothing functional hangs on it. Not repaired; the pass
      rule is not yet extended.
- [ ] **Outputs of the same build:** check that the scan DEF, the scan-chain
      report and `lec.dofile` in `Cadence/outputs` and `Cadence/scripts` are
      from the build checked:
      `run_flow.sh` neither removes nor stamps them, and the scan check and
      the equivalence check read them.
- [x] **Equivalence** (`signoff/run_lec.sh <dir> both`): lec1 and lec2 pass with
      no non-equivalent point. Read the not-compared and unmapped counts too:
      the pass rule ignores them. The teammate's own lec1, on the tree before
      the 28 Nov fixes, had one non-equivalent point (SWDIO, `gpio_out[21]`),
      probably from that tree's wrapper, which drove one signal twice; the
      28 Nov round removed the second driver. This check is what lets the RTL
      simulations (44 scenarios, `sim/run_por_mode.sh`) stand for this netlist.
      **5 Dec:** both compares pass with no non-equivalent point (README, "Scan chains").
- [ ] **Timing** (`signoff/run_sta.sh`): no failing endpoint in any view. Then
      the links between scan flops again at cold, slow and slow-cold
      (`scan_shift_hold` is the fast corner at 100 C only): a read-only Innovus
      re-time of the database with `scan_shift_mode` on those corners, as
      `signoff/hold_whatif.tcl` does for the functional views. The set-up slack
      at 50 ns is itself in question ("Confirm the clock constraint of 50 ns",
      below).
      **5 Dec:** no failing endpoint in any view. The chain links re-timed: one link fails
      hold by 0.015 ns at cold and 0.078 ns at slow and cold (README, "Scan
      chains"); to repair it the flow needs scan-shift hold views at those
      corners, which means a new place and route.
- [x] **Physical sign-off and ChipFoundry's checks:** stream-out with
      ChipFoundry's PDK copy, Pegasus DRC and LVS, `signoff/check_macro_supplies.py`,
      `signoff/lvs_port_ties.py`, the native decks from a cf-precheck 1.4.0
      checkout (`CF_PRECHECK`; 1.3.7's FEOL deck lacks rules), and the container
      precheck (1.4.0, 14 checks) on exactly the GDS to be submitted.
      **5 Dec:** stream-out, Pegasus DRC and LVS, the macro supplies and the port ties
      pass, and so does the container precheck (1.4.0, 14 of 14; 0 errors and
      16 warnings in the output-enable check). The native decks were not run
      (the container run has all of them).
- [x] **Gate-level simulation on the routed netlist with scan:** `hello`, the
      ADC trigger test, `FLASH=boot`, `BOARD=1`, `debug_tests`,
      `rtc_warm_reset_test`, `sim/run_board_sim.sh`, and the `MEM_GATES=1` SDF
      runs. The ADC's and the RTC's clocks now pass through the scan muxes.
      `debug_tests`' lockup sub-test fails in this bench, as on 28 Nov (the
      test image's stack). `sim/run_por_mode.sh` (24 power-up cases) on the
      merged RTL.
      **5 Dec:** everything behaves as on 28 Nov (README, "Scan chains"): the unit-delay
      tests, the SDF runs with the memories as gates, the flash boot with SDF,
      the checks of the 28 Nov wrapper changes, the 19 boot scenarios and the
      board run. `sim/run_por_mode.sh` was not rerun: the RTL is the same as
      on 28 Nov apart from a comment, and the equivalence check ties this
      netlist to it.
- [x] **Scan check** (`signoff/run_scan_check.sh`): `SCAN_MEMBERSHIP: PASS` and
      `SCAN_CHECK: PASS` on all four chains (check that the summary names four:
      a report with no chains passes).
      **5 Dec:** pass, four chains named.
- [x] **Recovery from scan and BIST mode at gate level**: from
      each mode, the power-on reset with TEST low must bring back the system
      configuration (GPIO 24-27, 7 and 9 inputs again, SE shifting nothing).
      **5 Dec:** written as a third phase of `sim/tb_scan_gl.v` and run on the
      routed netlist: from scan mode by each of the three reset sources, and
      from the test mode that TEST falling 62 to 72 clocks after the reset pin
      rises selects (11 positions), the pads come back to the system
      configuration and SE shifts nothing.
- [x] **No reset clear depends on the test-mode signal** (not in the sign-off
      yet): neither the 64 reset-hold flops nor the configuration block's flops
      are scan cells, and `cfg_scan` is not in the fan-in of their resets.
      Equivalence cannot see this (it holds `cfg_scan` at 0), and the scan
      bench starts from a clean reset. 103e5dd keeps the reset-hold register
      out of scan by name only.
      **5 Dec:** a structural check of the routed netlist now does this (README, "Scan
      chains") and passes. **8 Dec:** it is in the repository
      (`signoff/reset_struct_check.py`) and a step of `signoff/run_chain.sh`
      (PASS on build 6); not run by `run_flow.sh` after synthesis.
- [ ] **IR drop on the ADC's supplies** (`signoff/run_ir_drop_analog.sh`) with
      the ADC's currents given (`IVDDA_MA`, `IVREF_MA`); read the result as
      resistance from pad to macro, not as a pass. First fix the script's
      sources on `vssd2` (only that pad's own pins, not the `vccd2` pad's clamp
      ground) and make it fail on `VOLTUS-1055`/`PRL-387` (README, "Sign-off").

## After the review and the rebuild (28 Nov)

      **5 Dec:** the script's sources are fixed (only the pad's own pins) and a
      tool failure is no longer printed as a pass; result above.
- [x] **Rebuild with everything on main and run the whole sign-off again.**
      Done on 28 Nov with the peripheral's RTL fixes (#145, #146), a power plan
      for the ADC's supplies that builds, the macro without `vdd`, and the fixes
      from the review: Innovus, Pegasus DRC and LVS, gate-level simulation and
      ChipFoundry's native decks. ChipFoundry's container precheck on it was
      started on 5 Dec (see "Submission").
- [x] **The ADC macro's `vdd` pin.** Gone: the macro has `vdda`, `vssa` and
      `vref`, on the frame's `vccd2`, `vssd2` and pad 15.
- [x] **The two open items in the ADC's control logic** (ADC-CAL, ADC-CLKC):
      fixed in `sarlogic` (calibration counts its seven steps; `clkc` is a
      plain gate). The peripheral's benches pass with no bug excused, and
      calibration converges onto mid-scale from both sides in mixed-signal runs
      of the macro's schematic and extracted netlists.
- [x] **Confirm the clock constraint of 50 ns** (8 Dec, review round 4, clocks-1:
      the chip is signed off at the board's 100 ns at every corner; 50 ns holds
      at ss 100 C only to -0.107 ns with one source latency and is missed by
      6.1 ns at ss -40 C, which the flow does not time for set-up; the fastest
      clock this layout meets at the worst corner is about 57 ns. Do not clock it
      above 10 MHz without a new sign-off; `signoff/run_sta.sh` judges ss -40 C
      set-up at 100 ns.) It was 30 ns. With the memory
      blocks' clocks advanced, 40 ns does not fit; the board's clock is 100 ns.
      `Cadence/inputs/constraints.sdc` has the reasoning. Review of 5 Dec: after
      clock-tree synthesis `clk` has a different source latency on each edge
      (slow view -4.444 / -4.130 ns), and the difference adds about 0.31 ns to
      the set-up slack of paths from the rising to the falling edge, the binding
      one included (to the instruction memory's address). Without it the slow
      view's set-up at 50 ns is about -0.05 ns on the scan build and -0.16 ns on
      the 28 Nov build. To confirm by re-timing the database with one source
      latency for both edges; it costs nothing at the board's 100 ns, where that
      path has about 25 ns to spare.
- [ ] **Fill and density round the ADC macro.** (8 Dec: the new macros carry
      both fill-block sets, 65/98 to 72/98 and the older 22/24 ... 117/4; the
      poly block 66/98 was added on 8 Dec, macro branch 248c561. Their outline is larger, four of them: the
      density windows round them are to be measured again on the new layout.)
      **8 Dec, trial build of 76dde1d (Cadence fill and DRC decks):** one rule the
      one-macro layouts passed now fails after fill: `CDR.m1.local.min` (met1
      grown by 0.6 um must cover 80 % of every 700 um window), 30 windows, worst
      76.3 %, all of them holding parts of TWO macros: the pairs placed 306 um
      apart (x 701 and 1301 um, x 2101 and 2701 um); the windows round the middle
      pair, 506 um apart, pass. A macro covers 13.7 % by that measure (met1 4.9 %)
      and the chip's fill cannot enter it (met1 fill block). Ways out: place the
      macros so that no 700 um window holds two of them (gaps of 506 um passed),
      or met1 fill inside the macros where the analog team allows it. The other
      results after fill are as on the earlier layouts (whole-wrapper met1 31.8 %
      and met3 30.3 % against 33 %). **Taken: the second way.** The macros of
      994ffbc draw grounded met1 under their unit capacitors; on build 6 every
      windowed rule passes after the Cadence fill, and no fill landed in the
      macros' blocked boxes. Still open: density after ChipFoundry's own fill
      (judged by the open PDK's window limits our filled layout fails met1 almost
      everywhere; a question to them).
      Their knowledge base says
      their fill honours the fill-block layers the macro carries (65/98 to
      72/98), density is checked on the filled chip, the blocked area counts,
      and there are no density waivers (README, "Known gaps"). But the PDK their
      OpenFrame template pins reads only the older fill-block layers, and which
      PDK their fill uses is not published: ask them, or add the older layers
      over the same three boxes as well (no li1 block is possible in that
      version). A 700 um window holding the macro needs the rest of the
      window at 53.7 % on met5 (rule 45 %) and 39.3 % on diffusion (rule 33 %).
      Either estimate the windows here, or submit an intermediate version early
      so that ChipFoundry return the filled chip and its DRC. Shortening the
      fill-block layer list is the analog team's call.
      **5 Dec, measured three ways on the layout with scan chains** (the
      28 Nov layout has the same floorplan):
      - *Cadence fill deck, Cadence DRC deck, whole wrapper:* every windowed
        density rule passes after fill (diffusion at 28 % or more in every
        700 um window); two whole-wrapper minimums of 33 % are missed (met1
        32.2 %, met3 29.9 %).
      - *The open PDK's `generate_fill.py` and `check_density.py` (the version
        that honours the macro's fill blocks), on the 1.8 x 2.0 mm round the
        macro:* against that script's limits, diffusion fails in every window
        (20 to 23 % in plain core, limit 33 %), met4 is over its 60 % maximum
        in a third of the windows (plain core, the power grid), and the
        windows that hold the macro fall short on li1, met1, met2, met3 and
        met5 (for example met1 19 to 26 % and met5 32 to 38 %, limits 35 and
        45 %).
      - *The same open-PDK fill and check on ChipFoundry's own example design
        (their template's wrapper), same region:* it fails that script's
        limits as widely: 123 to 247 of the 340 windows on every layer except
        poly (ours: 33 to 340).
      So that script's limits, as they stand, cannot be what decides a
      tape-out, and which check ChipFoundry does apply is still the question
      for them. The scripts and logs of the open-PDK runs are not in the
      repository.
- [ ] **SWDIO has no pull-up** (left out on purpose: its pad would change drive
      mode at every turn-round of every debug session, which no simulation
      here covers). The probe has to supply one. Decide whether that stays.
- [x] **Scan chain.** In since 5 Dec: the teammate's scan-chain branch (#157)
      merged, `DFT` 1 in `config.tcl`, four chains, test functions on GPIO
      0, 7-9, 18-20 and 24-27 (README, "Scan chains"). Its sign-off is owed
      (above).
- [x] **Pattern generation for the scan chains** (7-8 Dec: Modus,
      `signoff/run_atpg.sh`, with its own test setup, pin constraints and a
      100 ns period; scan capture timed in the sign-off. Build 6: full 98.65 %,
      ADC part 99.92 %, 0 miscompares at two SDF corners. For a production tester
      the routed chain order still has to be taken from the database.)
- [ ] **The comparator wrapper's schematic and layout no longer match** on main
      since #138 (LVS mismatch for `comparator`). The chip's macro instantiates
      `comparator_core` directly and is not affected; the cell should be put
      right by its owners.
- [ ] **One switch transistor (`MM4` in `bootstrap_sw`) can see about 3.5 V**
      across its oxide while sampling, even for a legal input. For the analog
      team to judge.
- [x] The switch on the `bootstrap-sw` branch after its commit of 24 Nov
      (086c4aa): the same geometry as the team's switch of 15 Nov (flat XOR
      0 um2 on every layer), which the macro has with the via-stack change
      added. That commit moved the cell into `sar_adc` and added extracted
      views.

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
- [ ] **A 32.768 kHz input for the RTC tick** (optional; GPIO 22 is spare: 12
      and 13 are the second ADC pair since 7 Dec). Only worth it if the system clock will change at run time. It can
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
- [ ] **The switch's layout on #155 (`bootstrap-sw`) lacks the via-stack
      change.** The macro's switch is the resized one with the 2 x 2 stack
      (`sar_adc/bootstrap_sw` in this tree). Neither copy of the switch on #155
      is that layout: the one in `sar_adc/bootstrap_sw` is the resized layout
      without the stack (flat XOR, item of 24 Nov below), and the one in
      `bootstrap_switch_lib` was not compared. A macro made from the first fails
      ChipFoundry's FEOL deck (`MR_capm.SP.2`), which the PDK's Pegasus deck does
      not check. #155 conflicts with main on that very layout: keep this tree's
      layout when resolving it, or carry the 2 x 2 stack into both copies first,
      and do not regenerate the macro from #155. (main has the earlier switch
      there, from #135.)
- [ ] **Two new switch variants on #155** (3.3 V thick-oxide and regular-Vt
      devices, schematics only, no reason given): ask the switch's owner what
      they fix, and whether the all-low-Vt 1.8 V switch in the macro has that
      problem (hold droop at the fast corner and 100 C, input at the rails). No
      change can make this tape-out; if the answer is yes, record it as a known
      limitation.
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
- [x] The reference reaches the macro through an `analog_io` pad, which has a
      150 ohm series resistor; `analog_noesd_io` is the direct path. Decide
      which the reference should use.
      **8 Dec:** the ESD-protected pin (`adc_vref_pin esd`). The chip's route to
      each macro's pin is checked against 10 ohm (4.3 to 5.8 ohm on build 6); the pad's
      resistor sets the error: 0.015 LSB at 150 ohm, about 0.1 LSB at 300 ohm with
      a 400 ns half period (its real value and tolerance are asked of the shuttle).
      The board's part is in `BOARD.md`.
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
      described. Not measured on the extracted macro. That hook-up uses about
      7 of the 8 bits: full scale is plus or minus the reference across the
      inputs, so with a 1.8 V reference VINP from 0 to 1.8 V gives codes 42
      to 170.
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
- [ ] **IR drop on the ADC's supplies:** `vssd2` reaches the macro over about
      5 mm of strap (about 10 ohm by hand), `vccd2` over 3 mm (about 4 ohm).
      A static runner exists since 5 Dec (`signoff/run_ir_drop_analog.sh`,
      README "Sign-off"); it gives the resistance from pad to macro, and needs
      the ADC's currents to give a drop. The macro draws little; the figure to
      check is the ground bounce at the comparator's decision, which a static
      analysis does not give (a mixed-signal run with the ground return's
      resistance and inductance would).
      **Result, 5 Dec, layout with scan chains, sources on each pad's own pins, 15 uA
      on `vdda` and on the reference (the plan's estimate of the ADC's average
      current is 2 to 15 uA):** `vccd2` 4.9 ohm from pad to macro (0.07 mV),
      the reference 2.5 ohm on chip (0.04 mV; the pad adds its 150 ohm),
      `vssd2` 10.7 ohm (0.32 mV for both currents returning). All far inside
      half an LSB (7 mV). The rail engine's report task for the reference net
      still logs an error on the net's name; the analysis itself finishes.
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
      FT1248; FT1248 only on a chip with the second sensing peripheral,
      whose pads 10 and 11 are converter inputs): the board has none. A
      host that uploads a program while the
      flash holds one must also write 0x50494B53 to 0x30000000, or the boot
      ROM loads the flash's program over it, and should wait for REMAP to read
      0 before it uploads (the ROM may still be copying). Once REMAP is 0 a
      program is running: halt the processor (over SWD) or park it before
      uploading over it (README, "The boot ROM now"; inferred from the FPGA
      build, where an upload over a running image could wedge the debug link).
      A debug probe on GPIO 20 and 21 needs neither the skip word nor the wait;
      it must bring its own pull-up for SWDIO.
- [ ] **TEST (GPIO 18) low at every release of reset or FLASH_PROG** on the
      board: the pad's pull-down does it if nothing drives the pin; held high
      through a release, the chip starts in scan mode, boots and prints, and
      reads the ADC and the RTC wrongly (README, "Scan chains"). Whether GPIO 18
      and 19 reach header pins on board revision 5B is to be checked against
      its schematic.
- [ ] **After any scan session on the board, reprogram the flash:** during a
      shift the port pads follow shift data, the flash's pins included.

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
      synthesised processor. ChipFoundry has not published the hour or time zone
      of the 7 Dec cut-off: ask them.
- [ ] **`cf` 2.8.0 for the push** (2.7.2 is installed). In 2.7.2, `cf push`
      with `--project-root` names the uploaded folder after the local directory
      while `cf confirm` uses the name in `project.json`, and ChipFoundry's
      importer then fails ("Wrapper file not found"; fixed in 2.7.3). Name the
      project directory after the platform project and run every `cf` command
      from inside it. Push with `--force-overwrite` every time: without it a
      repeat push skips files already uploaded and still reports success.
- [ ] **Notes for ChipFoundry's reviewer**, one line each: the four macros their
      LVS takes as abstracts (the DFFRAM blocks are their own OL-DFFRAM at
      commit 8aaa518, unmodified; the ADC macro has its own Pegasus LVS and
      `signoff/check_macro_supplies.py`); the high-impedance-input warnings of
      their CVC, which are the gates on the abstracts' outputs; and each
      output-enable warning: drive mode on GPIO 0, 3, 5, 8 and 39 (pull-up while
      undriven), no analog connection seen on GPIO 12, 13 and 15-17 (the ADC's
      pads, inside an abstract), the warnings on GPIO 7 and 22 (present on 5 Dec
      too), SE's input on GPIO 19 on a layout without scan.
- [x] `cf precheck` in ChipFoundry's container: passes on the layout of 19 Nov,
      12 of 12 checks, in the local rehearsal directory. Run it again after any
      change to the layout, and from the registered project before submitting.
- [x] The same on the layout with the rebuilt ADC macro (20 Nov): passes, 12 of
      12 checks, and the ten decks pass run natively as well.
- [x] **`cf precheck` in the container on the build of 28 Nov.** Run on 5 Dec in
      the local rehearsal directory with cf-precheck 1.4.0: all 14 checks pass
      (their LVS and output-enable check, and the new OpenRAM and ROM checks
      among them); the output-enable check gives 0 errors and 17 warnings, each
      of them an intended pad setting (listed in the README's results table).
- [ ] **The precheck that counts:** ChipFoundry runs the official precheck again
      on every submission, and `cf push` sends only `gds/` and the project file.
      Run the container precheck in the registered project directory on exactly
      the GDS to be pushed, and push without touching `gds/` in between.
