# Sensing peripheral verification

This directory holds the sign-off flow for the sensing peripheral: the RTC
controller (`RTC/rtc_control_2.v`), the sampling FSM (`FSM/wrapper_control.v`,
module `wrapper_control_2`), the sample FIFO (`FIFO/fifo_apb_adc.v`) and the
APB wrapper that ties them to the SAR ADC (`Wrapper/adc_apb_wrapper_rev1.v`,
module `adc_apb_wrapper_rev2`). The same RTL is used by the standalone SoC in
`agriculture_soc_main/` and by the NanoSoC integration in
`nanosoc/system/src/accelerator_subsystem.v`.

The FSM and the wrapper are the first digital team's files carried forward to
the function of the modules written in 2026, `FSM/wrapper_control_2.v` and
`Wrapper/adc_apb_wrapper_rev2.v`, which stay in the tree for comparison and
are proved equivalent to them ([`../README.md`](../README.md)). Every step
below builds the present chip's files; `SENS_CFG=ref2026` builds the 2026
files instead (`sens_rtl.mk`; for `make`, `lint_check.py`,
`sva_mut/run_mutations.py` and `signoff.py` alike).

## Design decisions the checks rely on

1. **The RTC polls autonomously.** `rtc_control_2` arms a PL031 alarm every
   `rtc_alarm_offset` seconds and triggers one ADC conversion per alarm.
   Firmware can also force a one-shot trigger.
2. **A firmware RTC access that collides with an autonomous arm cycle is
   stalled, never errored.** The wrapper holds `PREADY` low (13 PCLK at most)
   instead of signalling `PSLVERR`. On the Cortex-M0, `PSLVERR` becomes a
   HardFault that firmware cannot retry from.
3. **The RTC counter resets from `nPOR`, not `PRESETn`**, so RTC time survives
   a warm reset in the standalone SoC.
4. **Samples are 8 bits**, as produced by the SAR ADC, zero-extended on read.
5. **Firmware cannot stop the RTC counter.** The wrapper forces bit 0 of every
   firmware RTCCR write to 1 (FIX-3 below); polling is paused with `RTC_CTRL`
   instead.
6. **Byte strobes follow one rule.** Multi-byte registers update only the
   strobed lanes; byte-0 registers (`ADC_CAL`, `RTC_CTRL`, `ADC_TRIGGER`,
   `ADC_CLKDIV`, `ADC_SAMPLEDIV`, `IRQ_ENABLE`) change only when lane 0 is
   strobed; `FIFO_CLEAR` acts on any lane; sub-word RTC writes are dropped.
7. **The interrupt is a registered level**: high while an enabled condition
   holds (`IRQ_ENABLE` bit 0: FIFO not empty, bit 1: FIFO full), cleared by
   reading the samples out, a FIFO clear or clearing the enable.

The register map is defined in `Wrapper/adc_apb_wrapper_rev1.v` (and, the
same, in `Wrapper/adc_apb_wrapper_rev2.v`) and
`nanosoc/system/testcodes/sensing_ip.h`.

## Running it

From `agriculture_soc_main/`:

```bash
make verify-free             # benches that need no ARM IP (FIFO, FSM, ADC, FIFO UVM)
make verify                  # every bench
make signoff                 # every bench + lint + SVA mutation + coverage gates
OPEN_BUGS_OK=1 make signoff  # exit 0 if the only failures are known open bugs
python3 verif/signoff.py --list           # the steps
python3 verif/signoff.py --only gap,clo   # a subset
```

Most steps need the licensed ARM IP (Cortex-M0, CMSDK, PL031), found through
`ARM_IP_LIBRARY_PATH`. There is no PL031 stand-in in the repository (the
`STUB_RTC=1` option that named one is refused); without the licensed RTC block,
`SENS_CFG=open` builds the first team's RTC control, which needs no PL031 (the
acceptance regression's `--config open`). `BUILD_ROOT=<dir>` puts build
directories on a local disk.
Builds are single-core by design (`verif/verilator_1core.mk`).

Each run writes `verif/cov/SIGNOFF_REPORT.txt` and
[`verif/cov/OPEN_BUGS_REPORT.md`](cov/OPEN_BUGS_REPORT.md).

## What fails a run

- any bench that exits non-zero or prints `N FAILED` with N > 0
- a bench that does not print all of its expected summary lines (an SVA
  failure stops the simulation before the summary)
- an assertion failure or `%Error` in a log
- a functional coverage bin that is neither hit nor waived, any `viol_*`
  (must-never-happen) bin that is hit, or a code coverage hole
- lint warnings that are not waived in [`cov/waivers.txt`](cov/waivers.txt)
- an SVA assertion that a deliberate mutation of the RTL does not trip

Checks that fail because of a suspected bug in RTL owned by another team are
tagged `[SUSPECTED RTL BUG <ID>]`. They still count as failures. With
`OPEN_BUGS_OK=1` the run exits 0 only if every failure carries an ID listed in
[`cov/open_bugs.txt`](cov/open_bugs.txt).

## Benches

| Step | Bench | Covers |
|---|---|---|
| `fifo_rand` | `FIFO/fifo_apb_adc_rand_tb.v` | FIFO against a reference model, invariants, random traffic |
| `fsm`, `fsm_seq` | `FSM/wrapper_control_2_tb.v`, `FSM/wrapper_control_seq_tb.v` | FSM states and sequencing, FSM-1..5 (trigger in every busy state, stuck ADC, FIFO full, no stale sample after a timeout) |
| `adc`, `adc_cal`, `adc_div` | `ADC/tb/` | SAR ADC digital with a behavioural analog model, ADC-1..5, clock dividers 1/2/4/8 |
| `adc_model` | `ADC/tb/sar_afe_model_tb.v` (Icarus) | the old analog macro's (sar_afe, no longer in the chip) behavioural model alone: decision and reset times, no decision from a clock pulse shorter than the decision time, never both outputs low (also with X on its clock) |
| `adc_macro_model` | `ADC/tb/sar_macro_model_tb.v` (Icarus) | the model of the macros on the analog team's core (`ADC/sim/sar_macro_model.v`: sar_macro, sar_macro_hv and their mirrored cells side by side): decision and hold times, the core's trim sense (raising trima lowers the threshold), short pulses, X on the clock, held top plates and code steps, supply pins |
| `adc_quad` | `ADC/tb/sar_adc_quad_tb.sv` | sar_adc with four converters on the macros: each pair's inputs reach its two macros, the trims are crossed at every macro, a calibration of all four against offsets ends where a correct one ends, the sar_macro and the sar_macro_hv of a pair agree on one signal over a sweep, an instance held in reset leaves the others alone, the trim read-back outputs are the macros' pins, the trim override reaches only the instances enabled and their decisions, and a calibration with it on leaves their pins alone. With the trims connected straight it fails (the calibration runs to a rail) |
| `uvm_fifo`, `uvm_sensing` | `verif/uvm/` | UVM benches for the FIFO and the whole peripheral |
| `rtc`, `rtc_rand`, `rtc_clo` | `RTC/` | RTC controller: directed, random, and closure tests RTC-1..14 |
| `wrap`, `wrap_rand`, `wrap_sva` | `Wrapper/` | wrapper directed and constrained-random traffic, with bound SVA |
| `gap`, `params` | `Wrapper/sens_gap_tb.sv` | APB4 protocol, byte strobes, register map, reset behaviour, the interrupt and the clock registers (T14); `params` reruns it at other parameter values |
| `clo`, `adcdiv` | `Wrapper/sens_closure_tb.sv` | WRP-1..5 and ADC-6 at wrapper level; `adcdiv` repeats ADC-6 at ADC clock dividers 1, 2, 8 and 255 (the slowest clock the conversion timeout is sized for) |
| `trim` | `Wrapper/sens_trim_tb.sv` | the trim registers at NUM_ADC_INSTANCES = 4: read-back (0x130, 0x134) after reset, after a calibration and under the override; override codes and enables (0x138, 0x13C, 0x140) per byte lane; a conversion follows the codes the macro gets |
| `multi` | `Wrapper/sens_multi_adc_tb.sv` | MA-1..6: NUM_ADC_INSTANCES = 1..4 at wrapper level: the instance registers, every lane of every sample, the enable mask, no instance enabled, the barrier (one instance calibrates while the others convert) and the per-instance reset ([ADC/extra_adc_instances.md](../ADC/extra_adc_instances.md)) |
| `soak` | `Wrapper/sens_soak_tb.sv` | WRP-6: 2000+ sample periods per seed under random firmware traffic, including the clock registers and the interrupt enables |
| `rob` | `Wrapper/sens_rob_tb.sv` | ROB-1: recovery from illegal FSM states |
| `xsafe` | `Wrapper/` (directed bench, random initial values) | ROB-2: no X propagation from uninitialised registers, 5 seeds |
| `soc_check`, `soc_reset` | `agriculture_soc_checked_tb.v`, `agriculture_soc_reset_rand_tb.v` | full standalone SoC, including random reset timing |
| (runner `acceptance-*`) | `verif/acceptance/` | black-box acceptance regression of the whole peripheral in three configurations: the present chip, the open SoC, the 2026 modules |
| (runner `first-team`) | `verif/first_team/` | the first team's own 2025 benches on the modules they were written for, from git history |
| (runner `rtc-v1core`) | `RTC/tb_rtc_control_v1core.v` | the open SoC's RTC control (`RTC/rtc_control_v1core.v` over `RTC/rtc_control.v`) |
| `make -C FSM equiv`, `make -C Wrapper equiv lec` | `FSM/equiv/`, `Wrapper/equiv/` | equivalence of each pair of files (exhaustive state comparison, random co-simulation, Conformal, side-by-side simulation) |

At chip level, the NanoSoC firmware tests in `nanosoc/system/testcodes/`
(`sensing_*_test`, FW-1..6, `clock_ctrl_test`, `sensing_irq_test`, and the
earlier `adc_*`, `fifo_drain`, `rtc_time`, `pslverr`, `fault_recovery` tests) and the debug-port (ADP) bus tests in
`nanosoc/system/verif/cov/adp_tests/` exercise the peripheral through the
Cortex-M0 and the AHB bus.

## Current results

Full sign-off with the real ARM PL031, 2026-11-22, including the interrupt
and the clock registers:

| Gate | Result |
|---|---|
| All benches | pass, apart from the two ADC bugs open at the time (fixed since, below) |
| Functional coverage | 730 / 730 goal bins, no `viol_*` bin hit |
| Code coverage | 100 % line and branch on the peripheral RTL (waivers in `cov/waivers.txt`) |
| SVA mutation | 55 / 55 assertions shown to fail on a deliberate RTL mutation |
| Lint | clean apart from waived warnings |
| NanoSoC ADP bus tests | 801 passed, 0 failed |
| NanoSoC firmware tests | 15 / 15 pass |

28 Nov 2026, on the tape-out RTL after the two `sarlogic` fixes (ADC-CAL,
ADC-CLKC, below): `make verify` passes 21 of 23 steps with no failure excused,
and `verif/cov/open_bugs.txt` lists no open bug. The two UVM benches
(`uvm_fifo`, `uvm_sensing`) were not run, because the build machine has no UVM
library. The coverage, mutation and lint figures in the table are those of
22 Nov.

6 Dec 2026, with the first team's state machine and wrapper in the present
chip (the default of every step since; Verilator 5.054, real PL031): every
bench passes with the same check counts as on the 2026 modules; SVA mutation
55 / 55 on the present chip's files and on the 2026 files (after the two
three-way successor checks of the FSM were given named nets, see
`sensing_assertions.sv`); code coverage 100 % of lines on the six gated files
(this Verilator reports no branch points); the functional gate gives the same
hits and holes for both configurations on that machine (no UVM runs there);
lint has no unwaived warning in either configuration, apart from the stale
waiver L-10 with this Verilator; the acceptance regression passes 42 / 42 for
the present chip and for the 2026 modules, and 38 + the 4 known RTC
differences for the open SoC; the 20 NanoSoC firmware tests pass under
Xcelium; the full-SoC `check` and `reset_rand` pass.

## RTL fixes made during verification

Each fix has a regression test that failed before the fix.

| ID | File | Problem fixed |
|---|---|---|
| RTC-NPOR | `rtc_control_2.v` | after a power-on reset without a bus reset the RTC counter stayed stopped |
| FSM-STALE | `wrapper_control_2.v` | a trigger soon after a sample could store the result of a conversion that started before the trigger |
| RTC-RSTREL | `rtc_control_2.v` | a firmware RTC access could lose its bus grant when the RTC reset was released mid-transfer |
| FIX-1 | `rtc_control_2.v` | a new `rtc_alarm_offset` only applied after the current, possibly very long, period ended; it now re-arms immediately |
| FIX-2 | `wrapper_control_2.v` | the FSM waited forever for a dead ADC; it now times out and sets `status[6]` |
| FIX-3 | `adc_apb_wrapper_rev2.v` | firmware could stop the RTC counter by writing 0 to RTCCR, silently stopping sampling |
| FIX-4 | `rtc_control_2.v` | a warm reset just after an alarm could produce a duplicate sample |
| RTC-NPOR-2 | `rtc_control_2.v` | after a power-on reset of the RTC alone (`nPOR` without `PRESETn`), any alarm-register write before the next idle (a FIX-1 offset re-arm, an arm already in progress, a watchdog service) left the counter stopped for good; with a long offset it stayed stopped for the whole period. The enable flag is now reset by `nPOR` only, and the controller re-enables as soon as the counter reset releases (RTC-14) |
| FSM-STALE-2 | `wrapper_control_2.v` | after a FIX-2 timeout of a slow (not dead) ADC, the next trigger could store the result of the conversion that was still running (FSM-5) |
| CLK-STRB | `adc_apb_wrapper_rev2.v` | the clock registers and `IRQ_ENABLE` ignored `PSTRB`: a byte or halfword store to another lane rewrote `ADC_CLKDIV`, `ADC_SAMPLEDIV` or `IRQ_ENABLE` from that lane's data, and `RTC_PRESCALE` took all 32 bits (gap T5, `sensing_regmap_test`, SVA `a_byte0_need_lane0`, `a_prescale_lanes`) |
| TMO-DIV | `adc_apb_wrapper_rev2.v` | the FIX-2 timeout was sized for the default ADC clock, so a slower ADC clock (a programmable divider) would time out every conversion; it is now sized for the slowest divider, `ADC_CLK_DIV_MAX` = 255 (85680 PCLK) |

FIX-1 to FIX-4 went into main with pull request #145 on 28 Nov, after its
review. RTC-NPOR-2 and FSM-STALE-2 correct FIX-4 and FIX-2.

The two suspected bugs in the SAR ADC controller (`sarlogic`, the analog team's
RTL) that were open until then are fixed in the tape-out tree (28 Nov), and the
`adc`, `adc_cal` and `adc_div` benches pass with no failure excused:

| ID | File | Problem fixed |
|---|---|---|
| ADC-CAL | `analog/cadence/sar_adc/sarlogic/functional/verilog.v` | offset calibration ended on a trim limit; it now keeps a trim bit when the comparator reads 1 and counts its seven steps |
| ADC-CLKC | the same | `clkc` could stay high through a reset in RTL simulation, unlike the synthesised gates; it is now a continuous assignment |

## Open issues

- **Not covered here:** clock-domain-crossing analysis, gate-level simulation
  of this flow's netlist, the analog behaviour of the real ADC (needs
  mixed-signal simulation), and hardware runs.
