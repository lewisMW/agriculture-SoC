# To do before tape-out

Open items found while putting nanosoc in the OpenFrame wrapper and checking it
(`README.md` has the background for each). Recorded 17 Nov 2026, worked
through on 20 Nov, again on 28 Nov after the red-team review and the rebuild
(README, "Red-team review, fixes and rebuild"), and on 5 Dec after the scan
chains were merged (README, "Scan chains"). **Made the tracker again on 9 Dec**,
after two audits of the five design reviews (28 Nov to 8 Dec) found that it had
stopped being kept: settled boxes were left open, and findings that were open,
accepted or decided lived only in review files, a ledger or an e-mail draft. Tick
an item when it is settled, or delete it with a line in the commit message saying
why. A ticked item says in one line what settled it.

## How this list is kept

1. **A finding is closed only by a line here**: a ticked box that says what settled it (a commit, a build and its
   figure, or a decision and whose), or a box removed with the reason in the commit message. A review file, a
   ledger, a status file or an e-mail draft is not a record.
2. **Every review round ends with its open items added here**, each with its origin (the round and the finding's
   handle), whether it bears on the layout being submitted, and what would settle it. An item that is nobody's
   gets an owner when it is added; "one README sentence" is an item like any other.
3. **A decision is written where it will be read**: "accepted", "parked" and "not proposed" go here, and where a
   user of the chip or the next reader must know them, into README ("Known gaps") or `BOARD.md` as well.
4. **A tree that has been built still gets the documents' corrections.** What is found after a tree was cut is
   written into that tree's documents too, on its own branch, documents only (`signoff/git_state.sh same <build
   commit> HEAD` must stay 0), not only into the newer branch, which describes another chip.
5. **A build's sign-off boxes are ticked with that build's figures** when its chain has passed; a later build
   opens them again.
6. **Questions to outside parties** are listed in README, "Open questions to the shuttle operator", with their
   status; an answer is written there with its date, and its box here ticked.
7. **A finding on a part that is replaced is checked again on the replacement**, or carried as a box for it.

## Which layout

**Added 11 Dec 2026: the layout submitted is build 17m, commit 3138e337 of this tree** (the project lead's choice of
10 Dec), in place of build 7; README, "The hardening round", has its census. The paragraph below was written before
that choice. The review of 11 Dec (`REVIEW_11DEC.md`) found no reason to resubmit; its open items are in "After the
review of 11 Dec" at the end of this file.

**The layout submitted is build 7 of 8 Dec, commit a829971** (the project lead's decision of 9 Dec): four
converters on `sar_macro` and `sar_macro_hv`, none of the hardening round's features. Its own tree (the pull
request's branch) has its sign-off table, its board rules and its own `TODO.md`; README here, "The newest signed-off
build", summarises it. **This tree builds the next trial builds** (README, "The hardening round": a second sensing
peripheral with two `sar_macro_zg` on pads 22/23 and 10/11 and its own reference on pad 14, FLASH_PROG on pad 35,
the flip-flop data memory, a program run from the flash). No layout of this tree has passed the sign-off chain yet
(trial build 11t passed the flow only, on an earlier commit; a rehearsal of this tree's tip is running). Every
earlier layout is superseded. The sections after "Later builds" are kept for their history.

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
- [ ] **A chip with `sar_macro_z`, `sar_macro_g` or `sar_macro_zg`** (this tree: two `sar_macro_zg`; trial build
      11t carried `sar_macro_g` through the flow only): no build has been through the chain with them.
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
      30 ns in the constraints). Also the gate-level boot set with this ROM (the
      boot from the flash and the no-image stop at least: review of the waiting
      ROM, C1) and the essential set with the switch on, on a routed netlist with
      SDF (review of the flash read block, C1/C2: so far on build 10's synthesis
      netlist at unit delay only).
- [ ] **The timing script to its end from the round's tree** (`run_sta.sh` with the
      divider line: stopped by a time limit on a loaded machine after the gate lines;
      the first chain run from the merged tree is its test).

## Sign-off of build 7 (8 Dec), the list every build of this tree owes again

`signoff/run_chain.sh <tree> <out>` runs these in order on one build, each into a
new output directory; each line says what build 7 showed (the chain's stored results; build 7's own README has
the table). **Owed again, every box, on the first build of this tree that is to be submitted** (next box).

- [ ] **The whole list below on a build of this tree**, with the hardening round's own items above; until then
      no build of this tree is signed off.

- [x] **The build** (`Cadence/scripts/run_flow.sh`) to the end of its sign-off
      stage: Innovus DRC and process antennas 0 under the rules of our own (the
      repair pass after the last optimisation found 0 nets), no pin over
      max_transition, no failing endpoint in any view. (Build 7: DRC 0, antenna
      0, max transition 0, set-up +0.157 ns at 50 ns, hold +0.073 ns. The hold
      target of 0.10 ns was not met in the cold view: next item.)
- [ ] **Build 7's hold is +0.073 ns in the cold view, under the flow's own 0.10 ns target** (build 6: +0.100;
      trial 11t of this tree +0.092).
      Positive after every sign-off margin and with every wire resistance at 0.8 and 1.2 times (+0.067 /
      +0.080 ns), so not a failure; but no record says whether the target was relaxed or the shortfall
      accepted. Origin: audit of 9 Dec (observation on round 1's R1-1.2). Bears on build 7: yes (as built).
      Settles it: one line from the project lead (accepted for build 7, or the target kept for later builds).
      (11 Dec: not so on 17m, the layout submitted: every hold view of its chain passes at +0.164 ns or more, the
      functional typical view the worst, so the 0.10 ns target is met; hold with the shuttle's fill is in
      `REVIEW_11DEC.md`, the ninth round. The line is owed only for a later build of build 7's tree.)
- [x] **Stream-out** (`signoff/run_stream_out.sh`): every master found, the
      four macros' GDS merged, every macro pin reached. (Build 7: PASS, "database of commit a829971".)
- [x] **Pegasus DRC** before and after fill (`../Cadence/signoff/run_chip_drc.sh`,
      `run_fill.sh`): nothing in our routing or on a macro. (Build 7: the known
      standard-cell and block-internal results only; the step ends non-zero on them,
      as on every layout. After fill every windowed density rule passes; the
      whole-chip met1 32.1 % and met3 30.3 % minimums of 33 % are short, as on
      every layout: "Fill and density round the ADC macro", below.)
- [x] **Pegasus LVS** (`signoff/run_lvs.sh`): MATCH with the macros as black
      boxes, `check_macro_supplies.py` PASS, port ties PASS; and `--bb-default
      --full adc` (every macro at transistor level, on an LVS-only copy with the
      substrate-isolation marker over each macro). (Build 7: all PASS, MATCH;
      88 port-tie groups identical.)
- [x] **ChipFoundry's precheck** in their container on exactly the GDS to be
      submitted (`signoff/make_cf_project.sh`). (Build 7: 14 of 14, cf-precheck
      1.4.0 with cf 2.8.0, on the staged GDS, sha1 0ec267c8; the precheck's own
      Magic DRC step reported SKIP. The macros are abstract there, so the substrate
      cut that `EXTRACT_CREATE_SUBCUT` asks for was not exercised.)
- [x] **The rails and the reference's route** (`signoff/run_ir_drop_analog.sh`,
      one CPU, the measured currents): every drop within 3.5 mV, with the pad term
      within 7 mV; each supply's route from its pad pin to each macro's pin within
      10 ohm; an empty analysis fails. (Build 7: 0.001 / 0.040 / 0.032 mV, 2.17 mV
      with the pad; reference 4.3 to 5.8, `vccd2` 3.5 to 4.5, `vssd2` 4.7 to 5.0 ohm.)
- [x] **The inputs' routes** (`signoff/run_signal_reff.sh`): `vp`/`vn` per
      converter. (Build 7: 9.5 to 21.0 ohm, pair 1's two sides within 7 %.)
- [x] **Antenna in and round the macros** (`signoff/antenna_adc.py`):
      `ANTENNA_ADC: PASS` with the known item below found exactly eight times.
      (Build 7: PASS, 0 over the limit, 8 of 8.)
- [x] **Antenna over the whole chip** (`signoff/run_antenna_chip.sh`):
      `ANTENNA_CHIP_JUDGE: PASS`: nothing in our own routing, the memory blocks'
      and the macros' known items exactly as recorded. (Build 7: PASS. Build 6
      had failed on five of our routes into memory pins; build 7's antenna data
      for the memories' pins removed them.)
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
      only through met2 and add nothing. The array's owner has been told in #163.
      **9 Dec: the shuttle operator's answer, relayed by the project lead: antenna
      violations up to ten times the limit are acceptable. This item is 9.6 times
      (35,973 against 3,748): just inside.** (11 Dec: build 7's figures. On 17m, the layout
      submitted, all three macro kinds join a contacted p-tap to the same plane, so the net
      carries 184-188 um2 of diffusion and its limit is 75,748-77,290: the chain's macro
      antenna check finds 0 nets over the limit and 0 known items (met2 35,973 against
      75,748). Antenna is not on the foundry's published list of acceptance checks, whose
      one antenna row is for the top via: the shuttle's answer above is the yardstick.)
- [x] **The memory blocks' own antenna violations: a known risk, not ours to
      repair (8 Dec, review round 4, antenna-1).** The pre-built DFFRAM blocks
      carry violations inside them: at met1 84 items over 400 (worst 819), met2 9
      (worst 532), met3 35 (worst 1,802 without diffusion; 4,215 against 2,200 +
      400 A, 10 of them over the PDK's own 2,600 + 400 A), met4 5 (worst 3,120).
      Nothing but the whole-chip check looks inside the blocks; a cure means other
      memory blocks, not proposed for this tape-out. `antenna_chip_judge.py` lists
      them counted per block, so that a new one fails. **Answered 9 Dec (the shuttle
      operator, relayed by the project lead): up to ten times the limit is
      acceptable, and these blocks are used on the operator's own chips. Build 7's
      worst is 4.5 times (met3, 1,802 against 400).** (11 Dec: 17m carries the released
      `DFFRAM512x32` only: 27 recorded items, worst 1.79 times its limit (met1, 400 without
      diffusion), all as recorded; the judge's factor of 2 is ours, the shuttle's ten times
      the yardstick.)
- [x] **Scan** (`signoff/run_scan_check.sh`), **the reset structure**
      (`signoff/reset_struct_check.py`) and **the ADC through scan**
      (`signoff/run_adc_scan_test.sh`). (Build 7: PASS, PASS, PASS; chains of 107,
      1,544, 1,668 and 1,668 flops.)
- [x] **Equivalence** (`signoff/run_lec.sh <dir> both`): the unmapped points are
      listed by class, and a gate-level one left not mapped fails. (Build 7: PASS, both compares.)
- [x] **Timing** in every view (`signoff/run_sta.sh`), the slow-cold corner's
      set-up at the board's 100 ns, the comparators' clock gates by name, scan
      capture at five corners. (Build 7: no failing endpoint in any view;
      slow-cold +21.5 ns at 100 ns; capture hold +0.29 ns or more; the gates within
      their floors.)
- [x] **ATPG** (`signoff/run_atpg.sh`). (Build 7: whole chip 518 tests, 98.82 %
      (floor 95 %); ADC part 74 tests, 99.98 % (floor 99 %); every test simulated
      with parallel scan load at both delay corners and the first three serially,
      0 miscompares.)
- [x] **Gate level** with the macros' model, with SDF: the boot, the ADC trigger
      and calibration tests, the board run. (Build 7: the essential set, 18 of 18,
      the negative controls caught.)
- [x] **The boot ROM read back from the netlist** (`signoff/run_romcheck.sh` in the chain). (Build 7: 512
      words, 0 mismatches.)
- [x] **The staged GDS is the verified GDS.** The GDS-shaping scripts after the chain are not build inputs and
      are not stamped (round 4, merge-5(b)); for build 7 a geometric XOR of the staged GDS against the
      chain-verified one found no differences (9 Dec). The process gap: "Sign-off and flow", below.
- [x] **Static IR drop on the core supply** (9 Dec, build 7's database, typical view): worst drop on `vccd1`
      4.49 mV and rise on `vssd1` 4.28 mV against 90 mV, 0 violations; the largest wire current 5.6 % of the
      LEF's DC limit.
- [x] **`sensing_cal_test` failed 2 of its 4 checks with four converters**
      (found by the RTL package, 8 Dec): `adc_inst_en` resets with all four
      converters on, and the test expected one lane. Fixed in the test (8 Dec):
      it reads the number of converters (`adc_inst_num`), switches them all on,
      calibrates every one at the same trigger and checks that the calibration
      sample is 0 in every lane and that nothing is set above the converters'
      lanes. It passes with four converters (chip RTL, `run_gl_sim.sh RTL=1
      SMALL_SW=1`) and with one (the project's Xcelium entry point).
- [x] **Board and firmware conditions** (8 Dec; more on 9 Dec): in `BOARD.md`, each with where it
      was measured (the reference from a stiff 1.8 V source with 10 uF and 100 nF at
      the pin; half an ADC clock period at least 400 ns, `adc_clkdiv` at least 4 at
      10 MHz; the inputs' common mode above the floor of A5; ...). Kept in the firmware by
      its own rules.

## Found by the audits of 9 Dec: open, accepted or decided with no record until now

Each box: its origin (the round and the finding's handle: "R1" the red team of 28 Nov, "round 2" the red team of
5 Dec, "round 3" the review of 7 Dec, "round 4" the review of 8 Dec, "hardening" the reviews of 8 and 9 Dec),
whether it bears on build 7 (the layout submitted) and on this tree, and what would settle it.

### Analog inputs, ESD and the converters

- [x] **No second ESD stage behind the pad's 150 ohm on any analog pad; no closed guard ring round the
      pad-connected diffusion** (round 3 pads-3; round 4 pads-4; latch-up and ESD review, 9 Dec, finding 1).
      Bears on build 7 and on this tree: yes. **Decided by the project lead, 9 Dec:** none on build 7's four
      converters, and none on the first peripheral's four on the next trial build; an improved combined macro, in
      work, adds clamp diodes at the second peripheral's two converters' inputs; the board rule stands for every
      analog pin of every build: `BOARD.md` "Handling the analog pins" and A9, A3's diode on each reference pin;
      README "Known gaps".
- [ ] **The 5 V NMOS of the thick-oxide switch are drawn without `hvntm`** (round 3 adc-phys-3 = hvmacro-3; round
      4 macro-2, ledger-7). Bears on build 7: yes, converters 1 and 3; on this tree also the second peripheral's
      `sar_macro_zg` (more 5 V NMOS drawn the same way, review of `sar_macro_g`). Settles it: the shuttle operator's
      returned files (README, "Open questions to the shuttle operator"), not an e-mail (the project lead, 9 Dec).
      (11 Dec: the foundry's public tables mark the HVNTM mask as created by CAD for the 5 V n-FET, a drawn layer
      being only OR-ed with it, and the open PDK's own pad and RF n-FET cells draw none: leave the layout as it is,
      the operator's files being the formal confirmation (`REVIEW_11DEC.md`, "Open"). By their text the hvntm
      rules of the foundry's acceptance list would flag the thick-oxide n-FETs of those pad cells as well: they
      apply to the created layer, not to drawn data.)
- [x] **The kick at the start of every sampling** (hardening: the macro-timing study of 9 Dec; reviews of
      `sar_macro_zb` C2 and `sar_macro_zg` F1). Bears on build 7: yes, both kinds. No flow fix (decided 9 Dec by
      the round's coordinator: the timing at the pins is not the cause); written 9 Dec in the macros' README and
      `BOARD.md` ("nothing is required", as a judgement with the figures). What stays open is the next item.
- [ ] **The kick's cure is in the array: MSB bit drivers scaled to their load** (same origin). Not build 7. For
      the array's owner, in a later macro; and what the substrate does with the injected charge is not modelled.
- [ ] **LU.2 by the letter: 504 decoupling fingers per macro on `vssa` stand 15.85 um from a substrate tap
      against 15 um** (latch-up and ESD review, finding 3). Our own top cell's. Bears on build 7: yes, as built
      (judged a small practical risk). Settles it: split the rows or shorten the fingers in the next macro export.
      (11 Dec, 17m: the same 504 in each `sar_macro` and `sar_macro_hv`, four placements; none in `sar_macro_zg4`.
      The foundry's published list of acceptance checks has no latch-up or tap-distance row and no shuttle deck
      codes one: not a rejection item; the rating stands. `REVIEW_11DEC.md`, the ninth round.)
- [ ] **The 5 V PMOS of the bootstrapped switch sit 0.18 um inside their well against hvdifftap.17's 0.33 um**;
      `sar_macro`'s boosted wells lack `hvi` (hvnwell.11 by the letter) (latch-up and ESD review, finding 5).
      Teammates' cell, in every thick-oxide kind. Bears on build 7 and this tree: yes, as built. Settles it: a
      question to the switch's owner.
- [ ] **No deck that ran on build 7 checks latch-up or ESD; round 4's "Magic LU.2/LU.3: 0" was not evidence**
      (its invocation reports 0 on a control with a 20 um violation) (latch-up and ESD review, finding 4). Not
      build 7's silicon. Settles it: a latch-up check that fails its control (Magic without `flatglob`, or the
      review's KLayout script) as a chain step on later builds.
- [ ] **Tap ties on the left and right sides of build 7's macro kinds: none within 13 um** (latch-up and ESD
      review, finding 6). Closed in the guard-strip kinds (`zs`, `zbs`, `zg2`); build 7 as built, and this tree's
      `sar_macro_zg` as delivered; in `sar_macro_z`/`_zg` the zero switches also stand about 30 um nearer the
      logic. Settles it: the guard strips in a later macro. (11 Dec: not on the foundry's acceptance list; the
      next build's list in "After the review of 11 Dec" asks a perimeter p-tap ring round every macro.)
- [ ] **`sar_macro`'s boosted wells against the foundry's rules** (the second half of the 5 V PMOS item above;
      11 Dec, review of the tracker's items against the foundry's acceptance list). The four n-wells of each
      `sar_macro`'s bootstrapped switches (eight on 17m) are on the boosted node, up to about 3.7 V while sampling
      (simulated in earlier rounds: 3.5-3.7 V), with no `hvi`; their thin-oxide p+ sits 0.18 um inside the well on
      three sides (measured on 17m's macro GDS), the spacing drawn for a 1.8 V well. The foundry's n-well rules say
      every n-well above 1.8 V is enclosed by `hvi`, but check it only in a latch-up run that takes the high-voltage
      nets from the designer (hvnwell.11): the rule is not on the published acceptance list, and no geometric deck
      can see it (no marker or text on these wells): not expected to be a rejection item (the foundry's own screen
      is not public). Electrically the well-to-substrate junction is far from breakdown (16.8 V in the PDK's diode
      model): no junction risk; whether 0.18 um leaves margin to the p+ at up to about 3.7 V was not simulated.
      Rated LOW (the review of the tracker, 11 Dec). Bears on 17m: yes, as built (converters 0 and 2). Settles it:
      nothing for 17m; `hvi` over these wells with 0.33 um round the p+ in a later macro.
- [x] **The offset moves with the input common mode** (round 3 adc-comp-9; accepted in the round-4 ledger
      only). Written 9 Dec: `BOARD.md` U6.
- [x] **The stale-sample guard needs each converter's `valid` at its first synchroniser flop within half a
      clock period** (the 5 December review; measured then on two older layouts only). **Measured 9 Dec on the
      routed databases, every functional view, the flow's derates:** build 7: `valid` arrives at most 4.30 ns
      (converter 2, slow cold view; 4.28 / 4.22 ns under the Quantus extraction) against the bound of 25 ns at
      the constraint's clock (50 ns on the board): at least 19.8 ns in hand for every converter and view; the
      trial layout of 8 Dec with six converters: at most 5.27 ns, at least 19.2 ns in hand. The bound is in the
      ADC's constraints (`sar_adc.sdc`), so the flow times it on every build.
- [ ] **GPIO 7 carries the host link's clock during conversions** (R1-4.4; accepted as the sign of life, its
      effect on the converters never judged). Bears on build 7: yes. Settles it: a coupling estimate (pad 7 is
      on the right edge with pair 1, five pads away), a mixed-signal run with an aggressor, or the bench check
      in `BOARD.md` section 5 item 9. (11 Dec, 17m: the clock runs only while a host on the link has data or
      room, and is no sign of life; with no host it is still: `BOARD.md` section 5 item 9. Its effect on the
      converters is still not estimated; the ninth round's substrate and supply estimate does not cover a pad.)
- [ ] **No gate-level test of the trim registers 0x130-0x140, and no gate-level run at ss -40 C** (round 4
      evidence-3, ledger-4). Bears on build 7: yes, low (equivalence carries the RTL benches to the netlist).
      Settles it: `of_adc_dither` at gate level on build 7's netlist (a run was started on 9 Dec: write its
      result here). (Written 11 Dec: that run passed on 9 Dec on build 7's routed netlist at unit delay,
      `of_adc_dither` 19 of 19, all 40 trim pin bits seen at 0 and at 1, the calibration result at 0x134 equal to
      the codes on the pins; the program alone misses most tied trim bits, the bench's trim-pin watch names each,
      and the runner does not yet turn the watch's verdict into an exit code. Not run on 17m's netlist. Still
      none: a gate-level run at ss -40 C.)
- [x] **`rtc_prescale` 0 or 1: does a read of the FIRST peripheral's RTC time complete?** (hardening, review of
      the second peripheral, C1: the second's read is bounded on this tree, 673aa7f; the first's was never tried).
      Bears on build 7 and this tree: possibly (firmware only; `BOARD.md` T5's floor of 16 meanwhile). Settles it:
      the RTL run on build 7 started on 9 Dec; its result goes into both trees' `BOARD.md` T5 and here.
      **Settled 9 Dec, written here 11 Dec:** the RTL run on build 7 found no hang at 16, 2, 1 or 0 (66 reads, the
      longest stall 13 clocks, a forced-hang control caught), but that RTC's alarm fires every time only at 16
      (about half the time at 2, never at 1 or 0): the floor of 16 stands, `BOARD.md` T5 on every chip.
- [ ] **The ADC scan test cannot tell the lanes apart** (round 4 evidence-1, its scan half: `tb_adc_scan.v`
      loads the same code into every lane, so a swap of a pair's converters passes). Not build 7's silicon; a
      test gap. Settles it: a code per lane in the bench, with a swapped control that fails.
- [ ] **The firmware test suite in the mixed-signal flow ran at the typical corner only** (round 4 ams-2; the
      calibration was run at ss 100 C and ff -40 C, the suite was not). Settles it: the suite at those corners.
      (11 Dec, 17m: plain conversions and the calibration passed at chip level with the analog side at ss -40 C,
      `vccd2` 1.60 V, and at ff 125 C, 1.95 V, the digital netlist at unit delay (`REVIEW_11DEC.md`, "Runs made
      during the review"); the rest of the suite was not run at corners.)
- [ ] **The analog team's review of b8aa07a** (the SAR logic leaves its three states with no exit), committed
      "for the logic's author to review": no record of that review (round 4, FIXLIST A5). Bears on build 7: yes
      (process; the change is proven by reachability, equivalence and the regression). Settles it: the
      logic's author's review, recorded here.
- [ ] **The notes to the cells' owners from round 4** (FIXLIST C: the 1.8 V switch's oxide stress, `adc_cal` a
      level, two conversions per trigger, the stuck states; the trim's schematic value): no record that the
      owners were told, except the XI9 note in #163. Settles it: tell them, and write here when.

### Board and firmware (written into `BOARD.md` on 9 Dec)

- [x] **The board's current-measurement link for `vccd1` left open with power on** (round 2 rv2-pads-L5): `BOARD.md` S7.
- [x] **The mode strap low on revision 5B: two drivers on GPIO 5** (round 2 rv2-pads-L2 = rv2-board-M3), and
      **the strap is used raw: change it only under reset** (round 2 rv2-cdc-reset-L3): `BOARD.md` S8, checked
      against the wrapper's pad table. Moot on a chip with the second peripheral (the strap is tied high inside).
- [x] **Build 7's boot ROM gives up on a busy flash after about 41 ms** (round 2 rv2-bootrom-L2): fixed in this
      tree's ROM (9172885: it waits up to about 1 s for a flash that answers busy, with `OF_XIP`); the firmware
      rule for build 7 and for block or chip erases: `BOARD.md` F6.
- [x] **A late interrupt with an empty FIFO reads 0x00; a trigger during a conversion is dropped without a flag**
      (round 3 periph-7, periph-6): `BOARD.md` F7.
- [x] **`adc_samplediv` 2 allowed by T3 against the header's "0 or >= 4"** (round 4 rtl-5): the header is right
      (`sar_adc.v`: one divider, `adc_samplediv` while any converter samples); `BOARD.md` T3 corrected.
- [x] **`adc_inst_en` / `adc_inst_rst` "may change at any time" against T4** (round 3 periph-5): `BOARD.md` T4
      and README corrected. The wrapper header's text is a build input of build 7: next item.
- [ ] **The wrapper header's text on `adc_inst_en` / `adc_inst_rst`** (`adc_apb_wrapper_rev1.v`, and the
      generated `adc_apb_wrapper_2nd.v`: "may change at any time"; "reads 0 in that sample", false when the last
      active converter leaves: a time-out). A build input in both trees. Settles it: correct the comment with a
      build after the rehearsal's (the generator's source first).
- [x] **A scan session sends random SPI traffic to the flash; protection bits may lock** (hardening, review of
      the flip-flop scan option, M4): `BOARD.md` S9 (a CS# link on a board of one's own).
- [x] **The reference never above `vccd1` at the chip** (hardening, review of `sar_macro_zb`, C1 and finding 5):
      `BOARD.md` A3 (8 Dec), and in build 7's tree since 9 Dec.
- [x] **The plan to compare the two switch kinds on silicon** (round 4 pair-7; the project lead's reason for
      having both kinds): `BOARD.md` section 4.
- [ ] **The boot ROM drives pads 36 and 37 high while it reads the flash, and `sw/bootrom/of_boot.c` still says
      the flash's IO2/IO3 are on them** (round 2 rv2-bootrom-L1): on the board they are header pins J10.5 and
      J10.4 only. Bears on build 7 and this tree: yes (documents). The `BOARD.md` section 2 row is written (9 Dec);
      open: the comment in `of_boot.c` (a build input; with a build after the rehearsal's).
- [x] **A duty-cycled sensor** (round 3 sensors-7: the RTC's polling cannot power a sensor first) and **a sensor
      powered from a GPIO** (sensors-8: its high is 3.3 V, not ratiometric and above A1's 1.8 V): two lines in
      `BOARD.md` section 3 (9 Dec).

### Sign-off and flow

- [ ] **Scan enable is never timed; `chain_TOP_1`'s scan-in and scan-out are constrained to `scan_clk` though
      its flops are clocked by SWDCK** (round 2 rv-scan-use-L4, rv-timing-L4; round 3 evidence-7;
      `Cadence/inputs/constraints_scan.sdc`, the `gpio_in[25]` / `gpio_out[7]` lines). Bears on build 7: tester
      timing only (harmless at 10 MHz by round 2's judgement). Settles it: the right clock and a timed SE in a
      later build, before a tester uses the patterns.
- [ ] **Post-CTS optimisation runs on lumped wire models after `reorder_scan`** (round 2 rv-timing-L7: 8,949
      IMPESI-3014 in build 7's clock-tree log). Optimisation quality only (sign-off timing is extracted).
      Settles it: re-extract after the scan reorder in a later build, or a decision to keep it.
- [x] **The per-check sections of the sign-off timing reports were empty** (round 2 rv-timing-L5; build 7's DRC
      log has 12 TCLCMD-393/1045). Fixed in this tree (7c20dcc, `timing_margins.tcl`); to be seen on its first
      build's reports.
- [ ] **`max_fanout` is not judged** (round 4 evidence-6; build 7's `sta.out` reports it unjudged). Optional.
- [ ] **The DRC step ends non-zero on every build** (round 4 physev-6: after fill `x.prBndry` grows from 34 to
      304 results, judged by reading classes). Settles it: classify by layer and cell so that the step passes on
      the known classes and fails on a new one. (11 Dec, 17m: 68 markers (hierarchical) before fill, all inside
      standard cells, the memory blocks or the connection blocks, none in our routing or macros; the chain's
      class step sorts them by rule and cell, three known classes, and passes. Their li and licon classes are
      rules of the foundry's acceptance list by name, drawn by the kit's own standard cells and by the memory
      block's release, not by us.)
- [ ] **No baseline of the flow logs' accepted warnings** (R1-F2): a new warning would pass unseen. The DRC and
      antenna known lists are counted (since 8 Dec). Settles it: a counted list per log, or a decision to drop it.
- [ ] **The GDS-shaping scripts after the chain (`stream_out.tcl`, `cf_relabel_gds.py`, `make_cf_project.sh`)
      are not build inputs and not stamped** (round 4 merge-5(b)). Settled for build 7 by the XOR (above);
      for later builds: stamp their hashes with the stream-out, or XOR every staged GDS.
- [x] **The hold what-if expected one macro's 27 control pins** (build 7's chain: the step ended non-zero on
      that expectation; it found 108). Fixed in this tree: the step takes the macros from the configuration;
      run alone on build 7's database, 108 of 108 pins timed (README, "The newest signed-off build").
- [ ] **The regression's step `adc_model` still tests the earlier macro's model and counts in "25 of 27"**
      (round 4 merge-6; still so in this tree's `agriculture_soc_main/verif/signoff.py`). Settles it: test the
      current models, or drop the step from the count.
- [ ] **The Modus launcher shim that `run_atpg.sh` needs is not in the repository** (round 4 dft-3; the
      header explains it). Settles it: commit it, or a recipe.
- [ ] **No tester-ready (serial / STIL) pattern file; the full set never simulated as shifted** (round 4 dft-7;
      allowed after tape-out). Settles it: `write_vectors -scanformat serial`, the first tests simulated with SDF.
- [ ] **Modus's [Severe] contention warnings on the ADC pads** (round 4 dft-6): written as a waiver sentence in
      README "Known gaps" (9 Dec); open: give Modus the macros' port lists so that they disappear (this tree has
      four more analog input pads, each on one macro: not run).
- [ ] **The CVC power file `cf/cvc.power.openframe_project_wrapper` says "vdda power 3.3"**, misleading for this
      chip (round 2 rv-precheck-LOW). A precheck input, not changed here. Settles it: correct it with the next
      build's submission files.
- [ ] **`.gitignore` for generated files** (`nanosoc/autoconfig`, the Genus `.dofile` / `.testproc` /
      `antenna.lef` outputs) (round 2 rv-landing-3). Settles it: the entries.
- [ ] **Stale comments in build inputs**: `rtc_control_2.v` (round 2 rv-rtl-fw-L4), the list of round 2
      rv2-docs-1 (not re-audited since), round 3 periph-9, `of_boot.c` (above), the wrapper header (above), the
      flow comments of round 4 clocks-4. Not build 7 (build inputs). Settles it: one comment commit with the
      next build, after a line-by-line pass.
- [ ] **`sw/mkflashimg.py` edges** (round 2 rv2-bootrom-L4: an image over 4,096 bytes reads as no image; the
      high-address allocation): not re-checked. Settles it: a test of both edges.
- [ ] **The top-level `README.md` still tells a user to run `subtree_pull.sh`**, which must not be run before
      tape-out (R1-4.9; the upstream items of that finding have no record either). Not build 7's silicon.
      Settles it: one line in the top-level README (for the project lead: that file has another item of his).

### Submission, the shuttle operator and the repository

- [x] **The questions to the shuttle operator** (rounds 1 to 4; their only carrier was an e-mail draft outside
      the repository). **The project lead's decision of 9 Dec:** only fill and antenna were asked; antenna is
      answered (above); density after their fill, fill in the macros' blocks, `hvntm`, their LVS's black boxes
      and the pad's series resistor are to be checked against the files the operator returns after the
      submission: README, "Open questions to the shuttle operator", lists what to look for. The next box tracks it.
- [ ] **Check the shuttle operator's returned files** for the five questions above, and write each answer into
      README with its date. Bears on build 7: yes.
- [ ] **When #160 is squash-merged, write the message by hand**: no co-author trailer, name, e-mail address or
      machine path from the branch's commits (round 4 merge-4). For the project lead.
- [ ] **Teammates' first names in public files under `analog/cadence/pv/`** (round 2 rv-landing-2; round 4
      ledger-8). For the project lead.
- [x] **The licence of the first team's RTC source** (round 2, open-variant c1; it is the second peripheral's
      RTC in this tree, `RTC/rtc_control_2nd.v`, not on build 7). **Closed by the project lead, 9 Dec:** it is
      the project's own work, under the repository's terms.
- [x] **The open variant** (round 4: the decision of 8 Dec to rebuild and sign it off too was never carried out
      or withdrawn). **Parked by the project lead, 9 Dec:** not pursued for now; the work stays on the Arm chip.
      Nothing about it is owed until he says so.
- [ ] **What terms a contribution to SoC Labs' upstream carries** (R1-X1: ask before the first merge request
      upstream). No silicon cost.

## Later builds: the reviews' conditions not yet met (this tree)

The conditions the reviews of the hardening round (8 and 9 Dec) set on later builds, not met in this tree's tip
(audit of 9 Dec, item 13, and the review of the two-reference-pad integration). With "The hardening round" above.

- [ ] **No flip-flop-memory build is to be called signed off before a chip-level gate-level run with SDF passes
      and its control fails** (review of the flip-flop memories, 1). The runner exists (`sim/`); this tree keeps
      `OF_HARDEN_DMEM_FF` 1024 (an all-flip-flop data memory); build 10 has unit-delay synthesis runs only.
- [ ] **Nothing after mapping proven for the flip-flop memory on a chain** (same review, 2): builds 10 and 11t
      passed their flow (11t: DRC 0, antenna 0, set-up +0.021, hold +0.092 ns; its digital IR drop passed); no
      sign-off chain on any such build.
- [ ] **The macro keep-out re-checked after clock-tree synthesis and after routing** (review of the keep-out
      zone, C3): today the check runs from `postplace.tcl` only. Also its exemption, which covers any converter's
      logic beside any macro (M2), and README's description of the clocked-logic keep-out and its limits (M3;
      README describes only the memory region). The fallback `OF_ADC_KEEPOUT_CLOCKED` 0 is valid only while
      `OF_HARDEN_EXPRAM_FF` is 0 (M4): write it where the switch is.
- [ ] **The second sensing peripheral at gate level with SDF** (review of the second peripheral, C4): only
      unit-delay runs on build 10's synthesis netlist so far.
- [ ] **The sampling-edge check on this tree's build** (review of the second peripheral, C3; `sar_macro_zg`'s
      review, C3: both enables after `sample`, within 5 ns): passed on trial 11t (a7a3ddf); this tree has moved
      since.
- [ ] **The rehearsal's checks** (review of the two-reference-pad integration, condition 2, its list E): the
      macros' supply check judging each `sar_macro_zg`'s `vref` on `analog_io[14]`, the rail analysis within 10
      ohm on both references, the sampling edges, the reset-structure check with `gpio_in[35]` as the one strap,
      the pad reader on the final netlist, antenna and filled DRC over the lift window, and the supply-missing
      run's split at gate level.
- [ ] **The timing constraints name pad 14 as the strap; on this tree the strap is pad 35** (the same review,
      condition 1 and M1: `constraints.sdc` false-paths `gpio_in[14]`, `constraints_scan.sdc` holds it at 0).
      Settles it: the constraints follow the build, or the rehearsal's reports show the timed `gpio_in[35]` paths
      clean and a written waiver.
- [ ] **The flow's pad-14 guard can be fooled by a comment** (the same review, L1: the word it looks for anywhere
      in the wrapper). Settles it: drop the word escape; optionally assert from the netlist that `gpio_in[14]`
      has no load whenever pad 14 is the reference.
- [ ] **The scan bench pulses both strap pads** (the same review, L3), so it passes whichever is the strap.
- [ ] **`sw/flashprog.py` drives 3.3 V on whatever J12.2 is wired to, with no notion of which chip it talks to**
      (the same review, M3, its tool part; the documents now warn: `BOARD.md` section 2, `sw/README.md`). A tool
      change, for the coordinator.
- [ ] **With `OF_HARDEN_FF_SCAN` on**: nothing beyond the clock tree has run (review of the flip-flop scan option,
      M1), it costs the clock tree's skew (M2), and its "dump" claim is overstated (M3). Off in this tree.
- [ ] **Smaller items of the hardening reviews not checked since**: the released block's models' supply pins
      (review of the memories, 6); `run_sram_harden.sh`'s waiver after idle (5, likely met); the model applying
      a lift change mid-conversion where silicon waits for the next sampling (review of `sar_macro_g`, F8); the
      second peripheral's RTC's fifth register difference (review of the second peripheral, F8).

## Owed for the layout with scan chains

Each on the routed database of one build of the scan tree, each into a new output
directory (a check run into an old one can report the old result).

- [x] **The build itself:** the build of 5e1174e passed its sign-off stage on
      5 Dec: no failing endpoint in the three set-up and six hold views, Innovus
      DRC and process antennas at 0 (README, "Scan chains").
- [x] **Five max-transition violations at sign-off** in that build (worst
      0.187 ns over; the 28 Nov build had none, and the route stage ended with
      none): find the nets and the view (`report_constraint -drv_violation_type
      max_transition -all_violators` on the database), repair if they are on a
      functional net, and add these violations to `route_drc.tcl`'s fail list.
      **5 Dec:** found: the pins are loads of the instruction memory's data outputs
      (`do_lo[2]`, `do_lo[11]` and others), each driven by the memory block
      itself over 1.4 to 1.5 mm of wire with no buffer, typical view only, up
      to 1.69 ns against 1.5 ns. Set-up slack through them is +27.9 ns at the
      slow corner, so nothing functional hangs on it. Not repaired; the pass
      rule is not yet extended. **Superseded (9 Dec):** `route_drc.tcl` now fails
      on a pin over its max_transition (round 2 rv-timing-M2), and build 7 has none.
- [x] **Outputs of the same build:** check that the scan DEF, the scan-chain
      report and `lec.dofile` in `Cadence/outputs` and `Cadence/scripts` are
      from the build checked:
      `run_flow.sh` neither removes nor stamps them, and the scan check and
      the equivalence check read them. **Done (205de4d):** `run_flow.sh` retires
      synthesis's DFT outputs with its netlists.
- [x] **Equivalence** (`signoff/run_lec.sh <dir> both`): lec1 and lec2 pass with
      no non-equivalent point. Read the not-compared and unmapped counts too:
      the pass rule ignores them. The teammate's own lec1, on the tree before
      the 28 Nov fixes, had one non-equivalent point (SWDIO, `gpio_out[21]`),
      probably from that tree's wrapper, which drove one signal twice; the
      28 Nov round removed the second driver. This check is what lets the RTL
      simulations (44 scenarios, `sim/run_por_mode.sh`) stand for this netlist.
      **5 Dec:** both compares pass with no non-equivalent point (README, "Scan chains").
- [x] **Timing** (`signoff/run_sta.sh`): no failing endpoint in any view. Then
      the links between scan flops again at cold, slow and slow-cold
      (`scan_shift_hold` is the fast corner at 100 C only): a read-only Innovus
      re-time of the database with `scan_shift_mode` on those corners, as
      `signoff/hold_whatif.tcl` does for the functional views. The set-up slack
      at 50 ns is itself in question ("Confirm the clock constraint of 50 ns",
      below).
      **5 Dec:** no failing endpoint in any view. The chain links re-timed: one link fails
      hold by 0.015 ns at cold and 0.078 ns at slow and cold (README, "Scan
      chains"); to repair it the flow needs scan-shift hold views at those
      corners, which means a new place and route. **Superseded:** the flow and the
      sign-off STA have scan-shift hold views at cold, typical, slow and slow-cold
      since 8 Dec; on build 7 every view passes.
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
- [x] **IR drop on the ADC's supplies** (`signoff/run_ir_drop_analog.sh`) with
      the ADC's currents given (`IVDDA_MA`, `IVREF_MA`); read the result as
      resistance from pad to macro, not as a pass. First fix the script's
      sources on `vssd2` (only that pad's own pins, not the `vccd2` pad's clamp
      ground) and make it fail on `VOLTUS-1055`/`PRL-387` (README, "Sign-off").

      **5 Dec:** the script's sources are fixed (only the pad's own pins) and a
      tool failure is no longer printed as a pass. **8 Dec:** measured currents,
      3.5 mV per net, 7 mV with the pad (29ec48f, ad324b3); build 7: 2.17 mV.

## After the review and the rebuild (28 Nov)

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
      macros' blocked boxes (build 7: the same). Still open: density after
      ChipFoundry's own fill (judged by the open PDK's window limits our filled
      layout fails met1 almost everywhere). **9 Dec, the project lead's decision:**
      not asked by e-mail; to be checked against the filled chip and its checks
      that the operator returns after the submission (README, "Open questions to
      the shuttle operator", says what to look for). (11 Dec, 17m: the shuttle's
      density checks emulated on 17m with their fill pass, poly at most 33.6 %,
      diffusion at least 31.3 %, whole-chip met1 38 % or more; our own fill's
      whole-chip shortfall does not bear on the submission, their fill replaces
      it. The foundry's published acceptance list has no minimum-density row; its
      only density rows, maximum density under the waffle-drop marker, apply to
      700 um windows at least 30 % covered by it, and 17m's most blocked window is
      25.7 %. Still to be seen: the returned integrated layout.)
      Their knowledge base says
      their fill honours the fill-block layers the macro carries (65/98 to
      72/98), density is checked on the filled chip, the blocked area counts,
      and there are no density waivers (README, "Known gaps"). But the PDK their
      OpenFrame template pins reads only the older fill-block layers, and which
      PDK their fill uses is not published: (9 Dec) read it from their returned files, or add the older layers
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
      team to judge. (Accepted for users: `BOARD.md` U1 puts sensors on the
      thick-oxide converters 1 and 3 and says the lifetime is not known; no answer
      from the switch's owner is recorded. Bears on build 7: converters 0 and 2.)
      (11 Dec: the same on 17m, converters 0 and 2. The lifetime is now estimated, not known: `BOARD.md` U1
      gives the envelope in which converters 0 and 2 may run, a reading rate per pin voltage at
      `adc_samplediv` 4 with `vccd2` from the 1.8 V regulator, on an assumed oxide limit and wear-out law
      (`REVIEW_11DEC.md`, the ninth round). Still no answer from the switch's owner. The same switch's
      boosted wells carry no `hvi`: the item on `sar_macro`'s boosted wells, above.)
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
- [ ] **A 32.768 kHz input for the RTC tick** (optional; GPIO 22 was spare on build 7, but on a chip with the
      second peripheral it is that peripheral's converter 0 input: no pad is free there; 12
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
- [x] **The switch's layout on #155 (`bootstrap-sw`) lacks the via-stack
      change.** (Superseded for build 7: its macros are built on #163's core, and
      the shuttle's FEOL deck passes on build 7. The text is kept for anyone who
      regenerates a macro from #155.) The macro's switch is the resized one with the 2 x 2 stack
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
      limitation. (9 Dec: no record that the owner was asked. The thick-oxide
      kind is now converters 1 and 3, `sar_macro_hv`.)
- [x] **#135's own top level, `sar`:** the chip's macro is now the same in its
      supplies (comparator on `vdda`, its own `vssa`), since 28 Nov.
- [x] The switch's extracted views in `sar_adc` (`av_extracted`,
      `bsw_extracted`) predate the resize. (No longer bears on the chip: build
      7's macros are extracted from their own layouts; the library's views are
      the owners' to refresh.)
- [ ] **The comparator trim's capacitor is 1.00 fF, not 1.25 fF.** The unit
      `sarcta__C0` is plain metal fingers; every netlist so far, the extracted
      one included, had it as an ideal 1.25 fF. Extracted from the layout it is
      1.00 fF (ratios 8.02 : 3.99 : 2.00 : 1 : 1), so a trim step is 2.8 mV and
      the range 36 mV where the schematic says 4.0 mV and 49 mV. Decide whether
      the schematic value or the layout changes (README, "The comparator
      trim's capacitor"). (9 Dec: measured on the old macro. Build 7 is
      characterised as built, `BOARD.md` C3 and U5: about +/-34 mV, 2.1 mV a unit,
      extracted; the model's default follows it, c1d2fd5. The schematic's value
      is still the array owner's to decide; no decision recorded.)
- [ ] Trim bits 0 and 1 are one unit each, so the 32 trim codes give 17 levels.
      Intended? (A question to the array's owner; bears on build 7 as built:
      `BOARD.md` C3 and U5 use the levels as they are.)
- [x] The reference reaches the macro through an `analog_io` pad, which has a
      150 ohm series resistor; `analog_noesd_io` is the direct path. Decide
      which the reference should use.
      **8 Dec:** the ESD-protected pin (`adc_vref_pin esd`). The chip's route to
      each macro's pin is checked against 10 ohm (4.3 to 5.8 ohm on build 6); the pad's
      resistor sets the error: 0.015 LSB at 150 ohm, about 0.1 LSB at 300 ohm with
      a 400 ns half period (its real value and tolerance are asked of the shuttle).
      The board's part is in `BOARD.md`.
- [x] **+1.4 % gain in the extracted macro** (accepted and written: `BOARD.md`
      U2, +1.46 % on build 7's two kinds, with the conversion formula) (+1.5 % before the supply change,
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
      item). (9 Dec: the source impedance and the comparator's mismatch are done
      in Spectre, `BOARD.md` A2 and C3; transient noise has never been simulated;
      the firmware suite's corners: "Found by the audits of 9 Dec".)
- [x] **The input common mode must be 0.7 V or above** (settled: `BOARD.md` A5
      gives the floor per `adc_clkdiv` on the extracted core, about 0.65 V at 4 and
      0.60 V from 16; the text below is of 28 Nov) (slow, cold silicon;
      typical works from 0.55 V). A single-ended sensor goes on VINP with VINN
      held at about 1.2 V; with VINN at ground the codes are wrong. This is a
      property of the comparator, to be stated wherever the chip's use is
      described. Not measured on the extracted macro. That hook-up uses about
      7 of the 8 bits: full scale is plus or minus the reference across the
      inputs, so with a 1.8 V reference VINP from 0 to 1.8 V gives codes 42
      to 170.
- [x] **The harness for the mixed-signal runs is not all in the repository:**
      (superseded: the suite sets the chip's ADC timing itself, 96c1a7e and b6e241c)
      the switch that gives the bench the board's 100 ns clock
      (`TB_CLK_HALF_NS` in the testbench's clock generator) and the test
      `ams_clk_test` are local files. Without the switch the bench clocks the
      chip at 10 ns and the results mean nothing.
- [x] **IR drop.** (Build 7, 9 Dec: 4.49 mV on vccd1 and 4.28 mV on vssd1 at
      36.9 mW, typical view; above.) Static, Innovus early rail analysis: 4.4 mV on vccd1 and
      4.2 mV on vssd1 at 41.5 mW, twice that with every current doubled, against
      a 90 mV limit; largest wire current 6 % of the technology's DC limit
      (`signoff/run_ir_drop.sh`). Not covered: inside the macros, dynamic drop,
      RMS and peak current limits. (11 Dec, 17m: the dynamic drop at the board's
      10 MHz, worst instance 80.9 mV on the die, and the signal and clock nets
      against their current limits, worst 31 % of the DC limit at 125 C and the
      20 MHz constraint, single-cut vias with no published RMS limit:
      `REVIEW_11DEC.md`, the ninth round. Still not covered: inside the macros.)
- [x] **IR drop on the ADC's supplies:** (settled: the rail check with the
      measured currents on build 7, above; round 4 modelled the ground bounce at a
      decision with the macros' decoupling: about 0.02 mV) `vssd2` reaches the macro over about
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
      (11 Dec, 17m: its data memory is flip-flops, not a memory block; the data-memory check passed with
      delays at both corners (`REVIEW_11DEC.md`, "Runs made during the review"). For the four memory
      blocks a bring-up test of the input race (back-to-back writes and reads of every word, with controls
      that fail) was written in the ninth round and corrected by a second check; at unit delay the corrected
      version passes in its short form on all four blocks; a delay sweep of its first version passed its first
      step (`REVIEW_11DEC.md`, the paragraph on the memory pins). It is not yet in the tree.)
- [ ] **Power.** 41.5 mW at 33.33 MHz, typical (the 19 Nov layout; not measured
      again at the 50 ns constraint): 18 mW of logic and 24 mW of
      memory, whose latch arrays clock a gate per byte every cycle. The memory
      blocks' libraries carry no power data, so the tools report 18 mW. Not
      measured at 10 MHz or with the clock gated. (11 Dec, 17m: estimated at the board's 10 MHz,
      `BOARD.md` section 1, "Supply current": about 8.6-9.2 mA on `vccd1` in every running state,
      about two thirds of it the memory blocks' clock trees, which no power report sees; about
      1 uA at 25 C with the clock stopped, from the libraries. Not measured; an idle processor
      not simulated.)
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
      `sensing_regmap_test` is 884 bytes over and cannot run on the chip (round 4
      firmware-3): take it off the chip's list or make it smaller.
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
- [x] **Writing the flash from the USB port:** (the script exists: `sw/flashprog.py`,
      188ac06, tried against models of the USB chip and the flash only; on hardware:
      "On hardware", above, and `BOARD.md` section 5 item 2) ChipFoundry's own flashing tool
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
- [x] **TEST (GPIO 18) low at every release of reset or FLASH_PROG** (the rule is
      `BOARD.md` S4; GPIO 18 and 19 reach J10.23 and J10.22 on revision 5B, `BOARD.md`
      section 2) on the
      board: the pad's pull-down does it if nothing drives the pin; held high
      through a release, the chip starts in scan mode, boots and prints, and
      reads the ADC and the RTC wrongly (README, "Scan chains"). Whether GPIO 18
      and 19 reach header pins on board revision 5B is to be checked against
      its schematic.
- [x] **After any scan session on the board, reprogram the flash:** during a
      shift the port pads follow shift data, the flash's pins included. (9 Dec:
      stronger, `BOARD.md` S9: the status register's protection may lock; a CS#
      link on a board of one's own.)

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
      the gate netlist to the foundry. (9 Dec: the project lead decided to submit
      build 7 through SoC Labs, who hold the processor's licence; the confirmation
      itself is not recorded here. For the project lead.)
- [ ] The foundry's export-compliance classification, which is the customer's
      responsibility. (No record that anyone has it. For the project lead.)
- [x] ChipFoundry account, `cf init`, and a slot on a shuttle. (Settled: the
      account and project were set up on 8 Dec, and on 9 Dec the project lead
      decided to submit through SoC Labs, who push with `cf`.) The submission
      repository has to be private: the GDS and the gate netlist contain the
      synthesised processor. ChipFoundry has not published the hour or time zone
      of the 7 Dec cut-off: ask them.
- [x] **`cf` 2.8.0 for the push** (build 7's precheck record names cf 2.8.0; the
      rules below stand for whoever pushes). In 2.7.2, `cf push`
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
      the GDS to be pushed, and push without touching `gds/` in between. (Build 7:
      the record and the GDS were staged together, sha1 0ec267c8, and the staged
      GDS matches the chain-verified one by XOR; SoC Labs push. Tick when the
      operator's own precheck of the pushed GDS is back.)

## After the review of 11 Dec (build 17m, the layout submitted)

Origin: `REVIEW_11DEC.md` (the review's rounds 1-9). "Bears on 17m" says whether the item could change the layout
submitted; none of the review's findings did.

- [x] `BOARD.md` described the second peripheral's converters as `sar_macro_zg2`, the memories of the builds before,
      GPIO 7 as the sign of life and a pulse of `adc_inst_rst`; README and this file named build 7 as submitted.
      Corrected on 11 Dec, documents only (rule 4 above).
- [x] **The shuttle operator's answer on "special created layers" rule 1** (12 hierarchical markers, all coincident
      n-well / low-threshold-implant edges in the sampling switches): waived by the shuttle's reviewer on 11 Dec.
      The high-voltage implant check must still pass: we draw no `hvntm`, so 0 markers are expected. The prepared
      fix (the n-well grown in four p-FET cells) is kept, not needed. (The foundry's own rule for this geometry,
      lvtn.10, excludes coincident edges by its text: no exposure at the foundry either.)
- [ ] **Whether `hvntm` is generated** for the thick-oxide n-FETs at mask making. Bears on 17m: yes (converters 1
      and 3 and the second peripheral's two). Settled by the operator's answer. (The foundry's public tables already
      say it is: the item on the 5 V NMOS without `hvntm`, above.)
- [ ] **The precheck's LVS takes the converter macros and the memory blocks as abstracts:** say so in the
      submission notes, or rerun it with the netlists (about 1.7 h). To decide with the project lead. (Known since
      5 Dec: "Notes for ChipFoundry's reviewer", in "Submission" above, has the line for it.)
- [ ] **The hand-over package's evidence files** (outside this repository) over-read some runs and give the supply
      figures of the wrong feed points: correct them (the review's errata list).
- [x] **The supply figures at the measured activity** with the charge reconciled, and the package resonance
      (`REVIEW_11DEC.md`, item 1): the worst cell at about 1.63-1.65 V with the package at a busy program's activity
      at 10 MHz, above the 1.60 V of the slow timing corner (about 1.60 V for under a nanosecond with an 8-9 nH loop;
      changed 11 Dec: this said 1.62-1.68 V, `REVIEW_11DEC.md` correction 19). Bears on 17m: no (at 10 MHz the critical half-cycle check keeps +14.8 ns at
      1.60 V). Board rules: 10 MHz only; 100 nF + 1 nF at QFN pins 49 and 39 on a board of your own (`BOARD.md` T1,
      S10). Bring-up: the memory check while lowering `vccd1` (step 14).
- [ ] **Not simulated with delays:** the SWD clock domain, the RTC tick crossings, UART2 receive, the host-link
      upload, interrupts, the watchdog. **Not simulated at all:** single step, breakpoints, watchpoints and a lockup
      seen by the debugger; ESD at the analog pads; digital noise at the converters; a real FTDI adapter restarting
      the stopped host link. Bring-up tests in `BOARD.md` step 14. (Changed 11 Dec, later: with delays the debug
      port at both corners, the host-link upload and the interrupts at the slow corner and UART2 receive at the
      fast corner have passed; single step, breakpoints, a watchpoint and a lockup ran through the real debug
      tool at unit delay; ESD at the analog pads and digital noise at the converters were estimated, the latter
      with a first simulation (`REVIEW_11DEC.md`, "Open" and the ninth round). Still not with delays: the RTC
      tick crossings and the watchdog; not simulated: a real FTDI adapter.)
- [x] **The software of 11 Dec** (applied with these documents): `sensing_adc_inst_reset()` in `sw/sensing_adc.h`
      and the OpenOCD procedure `of_adc_inst_reset` hold `adc_inst_rst` (`BOARD.md` F4); `sensing_init(period, 1)` is
      a one-shot calibration of converters 1 and 3, and `sensing_calibrate(mask)` is new (C2); `flashprog.py` refuses
      `--strap-pin J10.27` (self-test 29 cases); the RTC notes are in `sensing_ip.h` / `sensing_driver.h`; four
      simulation-only ADC tests say so; `of_memcheck` covers all 2 kbyte of each expansion RAM; `of_bringup` is the
      first program for silicon. Passed on 17m's routed netlist at unit delay (the reset helper, the calibration,
      `of_bringup`, `of_memcheck`); not run with delays or on a board; the OpenOCD procedure only against a stand-in.
- [x] **The analog board rules checked by simulation** (the extracted macros behind the prescribed network) and the
      first peripheral's comparator over mismatch: the zero switch is a changeover ahead of VINP's 10 kohm, the
      calibration is at VINN's 1.30 V, section 3 has one reference circuit, U1a's 1 kohm source withdrawn
      (`BOARD.md`, the paragraph above C1). The bring-up plan: `BRINGUP_PLAN_11DEC.md`.
- [ ] **For the next build** (tools and comments; none changes 17m): the supply-drop script's sources at the real
      feed points only; a per-layer XOR of every macro in the chain (the `macrogds` step compares no geometry); the
      memory block's own LVS and the wrapper-against-frame pin checks in the chain; the LVS's joins by name
      reported; glitch analysis in the fast corners and maximum transition in the slow-cold corner in the sign-off
      timing; the 60 um reference plate under pad 15 split (60 x 60 um on met3, the one piece of 17m above the
      shuttle's 30 um recommendation for metal inside the die and below its 100 um "high risk"; no rule checks it,
      the foundry found such plates on another run by inspection: worth a line in the notes to the shuttle); the
      comments that call pads 36 / 37 the flash's IO2 /
      IO3, call `adc_inst_rst` "safe at any time" or give 512-byte expansion RAMs corrected; the gate-level runner's
      stale-image and endless-wait cases; `flashprog.py` to accept revision A's J10.3 as a strap-pin name;
      `of_memscreen` to write byte lanes; the relabel step to keep the placement boundary a box; the dynamic supply scripts' memory
      waveform with `-sticky`; the shuttle's precheck pulls its latest checker at every run (not repeatable).
- [ ] **For the next build, from the review's ninth round** (`REVIEW_11DEC.md`, "The ninth round"; none changes 17m):
      - double-cut vias and wider routes (a non-default rule) on the clock trunks: every signal and clock net of
        17m uses single-cut vias and minimum-width wires, and 421 nets carry more RMS current than one cut's DC
        limit at the 20 MHz constraint (174 at the board's 10 MHz);
      - fill-aware timing: per-net capacitance factors for the shuttle's fill (5-47 % by area, 84 % on the worst
        net), hold fixing with a fill allowance, and the transition limits checked with fill (21 pins over the
        slow-cold limit without fill, 743 with it by per-net factors, worst 1.21 times the limit);
      - fill blocks over the memory blocks, or timing models of the memory blocks with the fill inside (the
        shuttle's fill adds 7-10 % to their internal wires, which their models leave out);
      - the supply-drop sources at the real feed points, the 16 ohm frame strap at each core supply pad's middle
        port included;
      - guard rings round `sar_macro_zg4`'s input diodes (an unringed p+ diode on pads 10, 11, 22 and 23 whose
        current goes partly into the substrate, 19-22 um from the core's diffusions behind a p-tap strip on one side:
        the latch-up review and its second check; its electron path was not modelled) and a
        perimeter p-tap ring on every macro; taps in the decap strips of `sar_macro` and `sar_macro_hv`;
      - a latch-up rule deck in the chain: Magic's full check on every macro and a diode-aware tap-distance check
        (no latch-up rule ran on 17m; SkyWater's public layer table documents a 6 um default);
      - the memory pins' hold allowance: about 0.9 ns, or the memory blocks timed with fill-scaled parasitics at
        max wires (in the pessimistic fill case the fill inside the blocks uses the whole 0.5 ns);
      - the trim bus of the converter macros routed away from, or shielded from, the comparator clock (the clock
        lifts a low trim bit at every decision);
      - a minimum-delay constraint at the seam (from each macro's clock pin to its controls, or a data check), so
        that "controls change after the comparator's clock falls" is signed off, not held by delay only;
      - the comment in `signoff/timing_margins.tcl` that says crosstalk delay is not credibly modelled is wrong
        (coupling is extracted; sign-off timing includes crosstalk delta delay): to correct in a later flow
        commit, not in 17m's tree (the file is a build input);
      - a secondary clamp or series element at the reference inputs (behind the pad's 150 ohm the bit drivers'
        whole channel follows the pin);
      - the bench gaps closed in the review's copies, put in the tree: the converters' supply value and the connect
        rules' supply per corner in the chip-level mixed-signal bench; a tighter simulator tolerance for the pad
        decks (all but the second and third pad-latch checks ran at reltol 1e-3; abstol and gmin matter as much:
        1e-13 resolves the pads' latches, the defaults do not);
      - the seam with the logic's delays (slow and fast) and the glitch monitor bound for a calibration, the second
        peripheral's zero and lift and `adc_samplediv` 4 (the gate-level runs with delays so far used the macros'
        behavioural models and plain conversions), and a mixed-signal run of the seam with the logic's delays
        (11 Dec, later: a calibration has run with delays: passed at the slow corner; at the fast corner the glitch
        criterion failed: the next two items);
      - every macro-facing control registered: the trim lines (today the calibration's value OR its mask, after the
        last registers) and `sample` from registers whose outputs reach the macro pins through buffers only, the trim
        override's selection before that register; hold-fix delay cells kept off the functional branch of a net that
        feeds an analog pin (on the scan branch instead); and in the next macro a defined voltage for an off trim
        capacitor's plate, which floats today (the seam-glitch review, a first estimate: a two-input hazard at every
        calibration's start whose hidden half may bias a calibration by about one trim step on some dies: `BOARD.md` C7);
      - in the gate-level bench, the seam's glitch criterion S3 amended: a lift (low, high, low) of any switch-enable
        line (a trim bit, `sample`, `samplep`, `samplez`) fails the run at any time; a dip (high, low,
        high) of a trim or sample line, or a glitch of a bit control, lying wholly in the comparator clock's low phase
        at least 0.2 ns after its fall and 185 ns before the next rise, is reported with its polarity, line and step,
        not failed (any other glitch fails as today); the glitch monitor to print the line's level before the pulse; and a structural check beside it:
        every macro-facing pin whose cone back to the last registers holds two or more registers that change on one
        edge, listed with the skew at the gate where they meet and the polarity it would produce, a possible lift of
        a low switch line reported as a finding whatever the simulation shows (the gate-level simulator drops pulses
        shorter than a gate's delay, so it hides hazards near that limit);
      - a Magic rule judge in the chain that deletes the fill-block layers first (Magic reads them as obstructions
        that erase the taps under them: on our macros 13 of its message classes vanish with them and nothing else changes)
        and lists the diode-band and continuous-metal classes as classified; the open KLayout deck's floating-metal
        check run with its back-end switch on (the check sits inside the back-end block and checks nothing without
        it); `sar_macro_zg4`'s input-diode cell's four well and substrate contacts moved from the diffusion layer to
        the tap layer, then its LVS and Magic rerun (an unresolved low item: read as taps they pass every tap rule; no
        foundry rule found that covers the layer choice).
