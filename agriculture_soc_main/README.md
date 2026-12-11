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
| `RTC/rtc_control.v` | `rtc_control` | the first team's RTC control (2025): its own seconds counter, match and interrupt; two marked one-line edits | the open SoC, under `RTC/rtc_control_v1core.v`; the present chip's second sensing peripheral, under `RTC/rtc_control_2nd.v` |
| `RTC/rtc_control_v1core.v` | `rtc_control_2` | 2026: the control unit the first team's RTC control was designed to be driven by (period, re-arm, resets, clock-domain discipline, APB passthrough); no licensed block | the open SoC |
| `FIFO/fifo_apb_adc.v` | `fifo_apb_adc` | the first team's FIFO (2025), with later fixes | both chips |
| `Wrapper/adc_apb_wrapper_2nd.v`, `ADC/sar_adc_2nd.v` | `adc_apb_wrapper_2nd`, `sar_adc_2nd` | 8 Dec 2026: copies of `Wrapper/adc_apb_wrapper_rev1.v` and `ADC/sar_adc.v` under other module names, written by `Wrapper/mk_2nd.py` (never edited by hand) | the present chip's second sensing peripheral, when it is built with one (below) |
| `RTC/rtc_control_2nd.v` | `rtc_control_2nd` | 8 Dec 2026: a copy of `RTC/rtc_control_v1core.v` under another module name, written by `Wrapper/mk_2nd.py` (never edited by hand) | the same: the second peripheral's RTC control, around the first team's `rtc_control` |
| `Wrapper/sens_apb_split.v` | `sens_apb_split` | 8 Dec 2026: the block that lets two peripherals share the subsystem's APB port | the same |
| `Dummy/dummy_amux.v`, `dummy_pll.v` | as named | the first team's stand-ins | both chips (no gates) |

## The second sensing peripheral

The present chip can be built with a second sensing peripheral beside the first (`accelerator_subsystem`,
parameter `ADC2ND`; the chip's switch `OF_HARDEN_ADC2ND`): two more converters, each on an input pair of its
own, with its own registers, FIFO, state machine, RTC and ADC clock, at offset `0x1000` of the subsystem's
address range, and with no converter enabled at reset. It is the first peripheral's logic line for line: its
two modules are copies of the first's wrapper and ADC logic under other names, so that not one line of the
first has to change. `Wrapper/mk_2nd.py` writes the copies and says in its header what differs (the module
names, the macro of each converter, converter 1's own input pair, a parameter for the reset value of the
enables) and why copies are needed (a macro's cell cannot follow a parameter without renaming the instance
the constraints and the physical flow know).

**Its macros (from 9 Dec, late): both converters are `sar_macro_zg4`** (`ASIC_ours/macros/sar_macro_zg4/README.md`):
`sar_macro_zg2` (`ASIC_ours/macros/sar_macro_zg2/README.md`) with the comparator's input pair at low threshold and
W 2 um (`comparator_binw`, a common-mode floor about 0.16 V lower), the same pins and logic; `sar_macro_zg2` is
the other choice of the same line of `KINDS` in `Wrapper/mk_2nd.py`, and one kind per converter is allowed.
Both are revisions of `sar_macro_zg` (`ASIC_ours/macros/sar_macro_zg/README.md`) with the same pins and logic:
the zero of `sar_macro_z` and the lift of `sar_macro_g`, described below, in one macro, so each converter has
both, set by three bits of the second peripheral's register 0x100 (reset 0 = `sar_macro_hv` behind one more
switch a side): **bit 0 converter 0's zero, bits [3:2] its lift; bits [9:8] converter 1's lift, bit 10 its
zero.** Bit 0 and bits [9:8] are where the earlier build (below) had converter 0's zero and converter 1's lift,
so a program written for it does the same here; bits 2, 3 and 10 were plain storage there. In the logic each
converter has both blocks below side by side (the selection flops and the lift flops, all taken only while the
converter waits, the start held while any of them differs from its bit), and the macro gets `.samplep`,
`.samplez` and `.lift` (`Wrapper/mk_2nd.py`, kind "zerolift"; the script writes the earlier kinds as before).
`sar_macro_zg2` and `sar_macro_zg4` differ for the logic only in their comparators, `comparator_bin` and
`comparator_binw`: a trim of 32 levels (bits weighted
9.09, 4.49, 2.21, 1, 0.69 in effect) where `sar_macro_zg`'s has 17. The model (`ADC/sim/sar_macro_model.v`,
TRIM_LAW 2) takes that law with a unit and the comparator's own offset fitted to the trim cell's extracted
thresholds (tt 27 C, common modes 0.9 and 1.2 V: 2.048 mV and +2.03 mV, 3.957 mV and +3.68 mV; linear between
the two, the end value held beyond them); its steps are 1.3 to 3.1 mV and its range +34.1 / -38.3 mV at 0.9 V,
about twice at 1.2 V. `comparator_binw` (`sar_macro_zg4`) has the same form with its own figures, fitted the same
way: 2.228 mV and +2.18 mV at 0.9 V, 3.600 mV and +3.75 mV at 1.2 V; range +37.1 / -41.3 mV at 0.9 V. The figures
of each kind sit in one place, the model's block "TRIM-LAW FIGURES BY MACRO KIND". `make -C ADC cal2nd` (with
`cal2nd-neg`, `cal2nd-cmneg`, `cal2nd-lawneg`, `cal2nd-swapneg`) runs the logic's calibration on each converter
against the codes measured for its kind (the bench's table, one row a kind): `sar_macro_zg2` against +28.1 mV at
1.2 V ends on trim 22, as in the macro, and lifted conversions after it read a code high, as measured;
`sar_macro_zg4` ends on 23 there, and against -40 mV on 6, after which a lifted 49.2 mV reads 130, as its
extracted macro did. The switch between the two kinds is `KINDS` alone (`sar_macro_zg` twice gives the copies of 8 Dec
byte for byte); the firmware's dither must know which comparator a lane has (`sw/README.md`).
Everything asked below by `sar_macro_z` and by `sar_macro_g` is asked by `sar_macro_zg4` (and `sar_macro_zg2`) on each converter; and
with both set at once a zero works with the vn pad at ground (inside the lift's range), giving the offset at the
lifted common mode: a calibration at the lifted level needs that zero, taken with the same lift (`sw/README.md`).
**Its reference (from 9 Dec) is pad 14**, its own; the first peripheral's four converters keep pad 15. In RTL
nothing changes for that (the reference is a supply net, connected in the power plan); the chip's wrapper sets
pad 14 to analog mode and moves the FLASH_PROG strap to pad 35 with the same switch, `OF_HARDEN_ADC2ND`.

**Its macros until 9 Dec.** Converter 0 was `sar_macro_z`, the thick-oxide macro with a zero on the input side
(`ASIC_ours/macros/sar_macro_z/README.md`): with bit 0 of the second peripheral's register 0x100 set, its
sampling takes the vn pad on both sides (the macro's pin `samplez` follows `sample` in place of `samplep`;
`sample` itself is not gated), so a conversion reads the converter's own offset about mid-scale and a
calibration trims against a true zero, with no switch on the board. Converter 1 was `sar_macro_g`, the first
peripheral's thick-oxide macro with a common-mode lift for a sensor whose outputs sit near ground
(`ASIC_ours/macros/sar_macro_g/README.md`): its pins `lift[1:0]` are bits [9:8] of the same register; 00, the
reset value, is `sar_macro_hv` exactly. Each converter takes its bits only while it waits
(`ADC/extra_adc_instances.md`, "An improved macro"). One line of `Wrapper/mk_2nd.py` (`KINDS`) names the two
cells (`sar_macro_zb`, the zero macro with a booster, has the same pins and is a name the table knows: the same
one line); the physical flow reads them from `ADC/sar_adc_2nd.v`. What `sar_macro_z` asks:
- of a build: the falling edges of `sample`, `samplep` and `samplez` within 5 ns of each other at the macro's
  pins, and the two enables on the same side of `sample`, best after it. In the logic the enables are the
  `sample` net (`u_adc/inst_sample[0]`) through one AND gate each, so they leave one gate after it; at the pins
  the order is the routing's (a buffer in front of the heavier `sample` pin alone turns it round). The flow's
  check after clock-tree synthesis (`cts6_check2.tcl`) reports the three arrivals and the case for every build;
- of a program: the sampling phase. **Keep `adc_samplediv` (0x114) at its reset value 8 (1.6 us at 10 MHz) or
  more with a real sensor**: with 15 kohm in the source and no capacitor at the pin, 0.8 us is not enough for
  either thick-oxide macro (the macro's README: 1 to 6 LSB off). 4 (0.8 us) only for a source well under
  15 kohm or with the pin capacitor the board note asks for, and **never under 4 on this peripheral**: there are
  two switches in series with each input of `sar_macro_z`. The logic does not refuse a smaller value: the limit
  is a time and the logic counts clock cycles, no other timing rule of the converters is refused by logic
  either, a floor would have to be 4 and not 8 (a bench supply is a stiff source), and the cost of breaking it
  is a wrong code of that conversion; `sensing_adc_set_timing()` in the firmware header never lowers the
  register and raises it to 4 for this peripheral.
- the longest the logic holds `sample` (and the enable that follows it) high: a conversion's sampling is one ADC
  clock period at the sampling divider, 2 x `adc_samplediv` clock cycles: 1.6 us at reset, 51 us at the
  register's maximum (255) and 10 MHz. The team's switch may stay closed 80 us at 125 C and 350 us at 85 C with
  an input that still moves (the macro's measurements), so every setting is inside that at 10 MHz; a clock under
  about 6 MHz with the register near 255 would pass the 80 us. A calibration holds it for 41 periods, 82 x
  `adc_samplediv` cycles: 65.6 us at reset, 262 us at 32. Nothing is held while a converter waits.

What `sar_macro_g` asks:
- of the logic: `lift[1:0]` must not move while `sample` is high or just after it falls (the macro takes its lift
  at the sampling). The two flops that drive the pins change only while converter 1 waits, and no conversion
  starts before a changed value is taken, so a conversion always runs with the bits written before its trigger
  and none needs discarding;
- of a program (`sw/README.md` has the list): a lift only for inputs inside its range (above it the top plates
  rise over the supply while the comparator decides: stress, not only a wrong code); with a lift set,
  `adc_clkdiv` (0x110) at 4 (8 at most), not the slow ADC clock the board note advises for a low common mode; no calibration
  of this converter while its inputs sit near ground; a reference of 1.5 V or more for inputs at ground.

**Its RTC is the first team's.** The second peripheral keeps time with the first team's RTC control of 2025
(`RTC/rtc_control.v`, module `rtc_control`, the file as it is), driven by the control unit written for it
(`RTC/rtc_control_v1core.v`, here under the module name `rtc_control_2nd`, since its own name is the first
peripheral's RTC control's). The first peripheral keeps its RTC control and the licensed block, which is
still instantiated once on the chip. One line of `Wrapper/mk_2nd.py` chooses (`RTC = "first_team"`; `"pl031"`
gives the second peripheral the first's RTC control again). Both peripherals count the same 1 Hz tick, the
one the first peripheral's `rtc_prescale` register sets; each has its own time, alarm period and polling
switch. What firmware sees at the second peripheral's 0x200 to 0x21C, against the first's (same offsets and
names): a time load (RTCLR) lands on the second tick after the write; RTCMR is read-only and shows the armed
match (time + period - 1); RTCRIS and RTCMIS stay 1 for up to three ticks after an alarm is served or RTCICR
is written, and RTCICR drops a held alarm; no identification registers; about 4 wait states per access. The
tick must be at least 32 bus clock cycles long (`rtc_prescale` of 16 or more). Its clock-domain crossings and
resets are described in the header of `RTC/rtc_control_v1core.v`.

**Change `ADC/sar_adc.v`, `Wrapper/adc_apb_wrapper_rev1.v` or `RTC/rtc_control_v1core.v`, then run
`python3 Wrapper/mk_2nd.py`** and commit the copies with the change. `make verify` fails while a copy is stale
(step `second_src`).

| Command | What it shows |
|---|---|
| `make -C Wrapper check2nd` | the copies in the tree are what `mk_2nd.py` writes from the sources |
| `make -C Wrapper second` | both peripherals behind one APB port as the subsystem holds them, the first peripheral alone beside them (`Wrapper/sens_2nd_tb.sv`, 2ND-1..8): the second's reset values, that it does nothing until enabled, the address window, six converters on six inputs, the input pairs at the macros' pins, its own interrupt, both peripherals' wait states reaching the bridge, its sampling on its own alarm (left alone: exactly one period apart), and in every cycle of the run the first peripheral's state and bus answers equal to the first alone |
| `make -C Wrapper second-neg` | the same bench on seven changed designs (`Wrapper/second_neg.sh`): each must fail |
| `make -C Wrapper multi2nd` | the multi-converter bench as it is, on the second peripheral's modules, with 1 and 2 converters: the same counts as `make -C Wrapper multi` |
| `make -C Wrapper equiv2nd` | the first peripheral's wrapper and the second's side by side on the same inputs (the benches of `make -C Wrapper equiv`), with 1 and 2 converters: every output and 21 registers twice a cycle |
| `make -C Wrapper aux2nd` | the control bits of the improved macros (`Wrapper/sens_2nd_aux_tb.sv`, AUX-1..7, and AUX-9 with `sar_macro_zg`): the second peripheral as `mk_2nd.py` writes it with `sar_macro_zg` on both converters when its table has that kind (`AUX_ZG=1`, the default then; three bits each: the third bit of each converter, each field moving its own pins only, zero and lift together), or with `sar_macro_z` and `sar_macro_g` (`AUX_ZG=0`), on cells of the bench's own. In every time step: `samplep` and `samplez` never high together, exactly one of them with `sample`, moving only when `sample` moves; a converter's selection and lift change only while it waits. A zero bit written and a trigger at once gives a zero conversion; written during a sampling it leaves that conversion alone; random writes under polling; a converter in reset does not hold the other up; a reset during a zero sampling |
| `make -C Wrapper aux2nd-neg` | the same bench on six changed designs (`Wrapper/aux_neg.sh`), eleven with `sar_macro_zg` (five more on the third bit: converter 0's lift wired, taken on any edge, or not holding the start; converter 1's zero taken on any edge, or from a lift bit): each must fail |
| `make -C Wrapper aux2nd-model` | the same bench with the macros' own cells, on their models in `ADC/sim/sar_macro_model.v` (`Wrapper/aux_model.sh`): a zero conversion's code is read through the peripheral (mid-scale whatever the input), a calibration in place with the zero bit set cancels an offset put into the comparator's model (and runs to an end stop with the bit clear), the model reports no sampling with both enables or with neither and no lift moved inside its sampling window; then with the model's zero pin dead, where the bench must fail. With `sar_macro_zg` also AUX-10 on the models' common-mode law: a zero with lift 1x and the vn pad at ground reads mid-scale with no decision of the conversion missed, a lifted conversion near ground reads its ideal code, the same zero without the lift misses decisions; and with the model's lift pins dead (`+sar_macro_lift_dead`) the bench must fail |
| `make -C Wrapper aux2nd-model-neg` | a control for the lift on the macros' own models (`Wrapper/aux_model_neg.sh`): the lift pins wired to the register bits: the model of `sar_macro_g` must report a lift moved inside its sampling window, and `aux2nd-model` must fail |
| `make -C Wrapper acc2nd` | the peripheral's acceptance regression (`verif/acceptance`) on the second peripheral's modules (its wrapper under the first's module name, its ADC logic, its RTC control): the verdicts of the regression's `open` configuration, which has the same RTC, its four known differences included |
| `make -C Wrapper lec2nd LEC=<Conformal lec>` | Conformal (`Wrapper/lec_2nd.sh`): the second's wrapper, as the script writes it with the first peripheral's macros and RTC, equivalent to the first's at its default parameters (its converters off at reset: the enable flops and nothing else differ); the RTC control's copy equivalent to `RTC/rtc_control_v1core.v`; the second's ADC logic equivalent to the first's with both input pairs on the same nets, and with separate pairs different in converter 1's macro alone; with `SUB_GOLDEN` and `SUB_GENDEF` set, the subsystem without the second peripheral equivalent to the subsystem before it existed, and with it different only in what the bridge reads back and in the second's interrupt output (every input of the first peripheral unchanged) |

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
