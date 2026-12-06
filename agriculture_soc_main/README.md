# The sensing peripheral

The sensing peripheral is the APB slave that samples the SAR ADC on a period
kept by the RTC, buffers the samples in a FIFO and raises an interrupt. Its
parts, by directory:

| Directory | What |
|---|---|
| `Wrapper/` | the APB slave (module `adc_apb_wrapper_rev2`): register map, byte strobes, the RTC window, the interrupt, the ADC clocking |
| `FSM/` | the sampling state machine (module `wrapper_control_2`): one ADC conversion per trigger, into the FIFO |
| `RTC/` | the RTC control (module `rtc_control_2`): the polling period, the time-keeping RTC behind the RTC window |
| `FIFO/` | the sample FIFO (`fifo_apb_adc`) |
| `ADC/` | the SAR ADC's digital part (`sar_adc`) and its behavioural models |
| `Dummy/` | stand-ins for the analog multiplexer and the PLL |
| `verif/` | the verification: benches' shared rules, assertions, coverage, lint gate, acceptance regression ([`verif/README.md`](verif/README.md)) |

## Which file is which generation

The peripheral was designed in 2024-25 by the first digital team; their design
as last integrated by them is commit `d46e869` (31 May 2025). In 2026 the state
machine, the RTC control and the wrapper were rewritten as new files (pull
request #72, with fixes in #145 and #146), and the chip was built from those.
In December 2026 the first team's state machine and FIFO wrapper were carried
forward to today's function, in place, and both chips build them again.

| File | Module it holds | Generation | Built by |
|---|---|---|---|
| `FSM/wrapper_control.v` | `wrapper_control_2` | the first team's state machine (2025), carried forward: its states, arcs and outputs in its own text, today's interface, the fixes of #145 added in marked blocks (`v1core:` comments) | the present chip and the open SoC |
| `FSM/wrapper_control_2.v` | `wrapper_control_2` | written in 2026 | nothing by default (comparison) |
| `Wrapper/adc_apb_wrapper_rev1.v` | `adc_apb_wrapper_rev2` | the first team's FIFO wrapper (2025), carried forward: its lines kept in their order, today's function added in marked blocks (`// >>> added` ... `// <<< added`, `[changed]`) | the present chip and the open SoC |
| `Wrapper/adc_apb_wrapper_rev2.v` | `adc_apb_wrapper_rev2` | written in 2026 | nothing by default (comparison) |
| `Wrapper/adc_apb_wrapper_rev0.v` | `adc_apb_wrapper_rev0` | the first team's first wrapper (2024-25) | nothing |
| `RTC/rtc_control_2.v` | `rtc_control_2` | written in 2026, around the licensed RTC block | the present chip |
| `RTC/rtc_control.v` | `rtc_control` | the first team's RTC control (2025): its own seconds counter, match and interrupt; two marked one-line edits | the open SoC, under `RTC/rtc_control_v1core.v` |
| `RTC/rtc_control_v1core.v` | `rtc_control_2` | 2026: the control unit the first team's RTC control was designed to be driven by (period, re-arm, resets, clock-domain discipline, APB passthrough); no licensed block | the open SoC |
| `FIFO/fifo_apb_adc.v` | `fifo_apb_adc` | the first team's FIFO (2025), with later fixes | both chips |
| `Dummy/dummy_amux.v`, `dummy_pll.v` | as named | the first team's stand-ins | both chips (no gates) |

The file names of the first team's files were kept although the modules in them
now carry today's names, so that `git blame` keeps their lines with their
authors. Each such file says so in its header.

**Two files declare each of `wrapper_control_2`, `adc_apb_wrapper_rev2` and
`rtc_control_2`.** A build reads exactly one file of each pair; never glob the
block directories. The present chip's file list is
`nanosoc/flist/project/accelerator_digital.flist` (included by
`accelerator.flist` and `accelerator_FPGA.flist`); the open SoC's is
`ASIC_ours/opensoc/rtl/opensoc.f`.

What differs between the generations, seen from outside:

- State machine: nothing in the wrapper. By the first team's design the machine
  checks the FIFO again after its write and, if it is full then, spends one
  cycle in `SIGNAL_FIFO_FULL` and sets the drop flag; in the wrapper only this
  machine fills the FIFO and only after a check that found room, so that cannot
  happen there (the unit bench's case FSM-4 shows it).
- Wrapper: nothing (proved equivalent, below). In a netlist one flop is named
  `adc_trig_reg` instead of `manual_trig_reg`, and the empty stand-in instances
  `amux_inst` and `pll` instead of `u_amux` and `u_pll`.
- RTC control (open SoC only): four firmware-visible differences from the
  present chip's RTC, listed with their reasons in
  `verif/acceptance/acceptance.sh` (`KNOWN_*`): an RTCLR load lands a tick or
  two later; RTCMR reads the alarm time minus one; RTCRIS/RTCMIS clear up to
  three ticks after a service or an RTCICR write; there are no identification
  registers at 0xFE0-0xFFC of its own port (the wrapper's window does not reach
  them).

## Selecting the 2026 modules for comparison

Every bench target, the coverage runs, the UVM bench, the lint gate, the SVA
mutation proofs and the AMS script build what the present chip builds unless
told otherwise (`verif/sens_rtl.mk`):

```bash
make -C Wrapper clo                      # the present chip's files
make -C Wrapper clo SENS_CFG=ref2026     # the 2026 files
make -C Wrapper clo FSM_RTL=../FSM/wrapper_control_2.v   # one module only
SENS_CFG=ref2026 python3 verif/lint_check.py
SENS_CFG=ref2026 python3 verif/sva_mut/run_mutations.py
SENS_CFG=ref2026 ./run_all_tests.sh --only unit           # from the repository root
```

For the chip itself, change the two lines `FSM/wrapper_control.v` and
`Wrapper/adc_apb_wrapper_rev1.v` of `accelerator_digital.flist` to
`FSM/wrapper_control_2.v` and `Wrapper/adc_apb_wrapper_rev2.v`.

## Equivalence of each pair

| Command | What it shows |
|---|---|
| `make -C FSM equiv-states` | the two state machines, exhaustively: every reachable state of the product machine, every input and an asynchronous reset from each, outputs and the state/counter/flag correspondence compared (`FSM/equiv/bfs.cpp`), for conversion timeouts 1 to 1344; no difference when the FIFO fills only by the machine's own writes, none before the documented one when it fills freely |
| `make -C FSM equiv-rand` | the two state machines in random co-simulation, with asynchronous resets and reset glitches, outputs and registers compared three times a cycle (`FSM/equiv/eq_rand_tb.sv`) |
| `make -C Wrapper lec LEC=<Conformal lec>` | the two wrappers by Conformal RTL-to-RTL equivalence, their submodules as black boxes, at `ADDR_WIDTH` 12 and 16 with `NUM_ADC_INSTANCES` 1, 2 and 4 (`LEC_NUMS`): every output, flop and black-box input |
| `make -C Wrapper equiv` | the two wrappers side by side in one simulation on the same inputs: the directed and the random wrapper benches and a long random run (also with 2 and 4 ADC instances), every output and 21 registers compared twice a cycle (`Wrapper/equiv/`) |

## Acceptance regression

`verif/acceptance/acceptance.sh` tests the whole peripheral from its pins only
(APB, interrupt, the ADC macro's pins), so it applies to any implementation of
the modules ([`verif/acceptance/README.md`](verif/acceptance/README.md)):

```bash
verif/acceptance/acceptance.sh <repository> --config present --run <dir>   # 42 of 42 pass
verif/acceptance/acceptance.sh <repository> --config ref2026 --run <dir>   # 42 of 42 pass
verif/acceptance/acceptance.sh <repository> --config open    --run <dir>   # 38 pass, the 4 known RTC differences
```

`present` and `ref2026` need the licensed RTC block (`ARM_IP_LIBRARY_PATH`);
`open` needs nothing outside the repository. In the `open` configuration a
test outside the four known differences, a failing check inside them that is
not one of the listed ones, or a listed difference that no longer shows, fails
the run.

## The first team's own benches

`make -C verif/first_team all` runs the first team's 2025 benches unchanged on
the modules they were written for, taken from git history (the state machine
and RTC control as at `d46e869`, the FIFO wrapper as at `2cf7c1f`);
`make -C FSM orig` runs the state machine's alone. The FIFO bench
`FIFO/fifo_apb_adc_tb.v` (`make -C FIFO all`) is the first team's, in its
original text, on today's FIFO.

## Line counts

`verif/acceptance/count_lines.sh <repository> --list nanosoc` counts the code
lines per author of the files the present chip's list reads, by
`git blame -w -M -C -C -C`; `--plain` counts by `git blame -w` alone, `--rev
<commit>` at an earlier commit.
