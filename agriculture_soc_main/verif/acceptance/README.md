# Acceptance tests for the sensing peripheral

This directory holds a regression that tests the sensing peripheral
(module `adc_apb_wrapper_rev2` and everything under it) only from the outside,
so that it stays valid when the state machine, the RTC control or the wrapper
is replaced by another implementation with the same interface. It was the
yardstick by which the first team's state machine, wrapper and RTC control
were brought back into the chips (see `../../README.md`), and it runs in three
named configurations.

| File | What it is |
|---|---|
| `acceptance.sh` | level 1: builds the peripheral with replacement files and runs every test |
| `acc_tb.sv` | the black-box bench: one test per run, selected with `+test=<name>` |
| `chip_level.sh` | level 2: the open SoC's own tests with the same replacements |
| `count_lines.sh`, `count_lines.py` | code lines per author of the files the chip builds read |
| `fault_demo.py` | shows that every test of `acc_tb.sv` fails on a deliberate fault |

## Level 1: the peripheral

```bash
export ARM_IP_LIBRARY_PATH=<licensed IP kit>     # only for rtc_control_2.v, see below
verif/acceptance/acceptance.sh <worktree> [--config present|open|ref2026] \
    [--fsm <file>] [--rtc <file>] [--wrap <file>] [--add <file>]... \
    --run <run directory> [--only <test,test,...>] [--label <text>] [--list] [--clean]
```

The configurations (files under `agriculture_soc_main/`):

| `--config` | State machine | Wrapper | RTC control | Expected |
|---|---|---|---|---|
| `present` (default): the present chip | `FSM/wrapper_control.v` | `Wrapper/adc_apb_wrapper_rev1.v` | `RTC/rtc_control_2.v` + the licensed block | 42 of 42 pass |
| `open`: the open SoC | `FSM/wrapper_control.v` | `Wrapper/adc_apb_wrapper_rev1.v` | `RTC/rtc_control_v1core.v` + `RTC/rtc_control.v` | 38 pass; 4 known differences |
| `ref2026`: the modules written in 2026 | `FSM/wrapper_control_2.v` | `Wrapper/adc_apb_wrapper_rev2.v` | `RTC/rtc_control_2.v` + the licensed block | 42 of 42 pass |

The four known differences of the `open` configuration are those of the first
team's RTC control, each listed in `acceptance.sh` (`KNOWN_WHY`, `KNOWN_PAT`)
with its reason and the failing checks it may cause: `acc:reset_sys` and
`acc:reset_por` (an RTCLR load lands later), `acc:rtc_pl031` (RTCMR reads the
alarm time minus one; RTCRIS/RTCMIS clear up to three ticks late) and
`exist_rtc_rand` (no identification registers at 0xFE0-0xFFC of the RTC
control's own port, which the wrapper's window does not reach). They are
reported as `KNOWN` with the reason. Any other failing test, a failing check
in one of them that is not listed, or a listed difference that no longer shows
fails the run.

`--fsm`, `--rtc` and `--wrap` name files to use in place of the
configuration's state machine, RTC control and wrapper. A replacement must keep
the module name, parameters and ports of the file it replaces. `--add` names a further file to
compile with the design, for a replacement that needs one (for example an
original module that a new top wraps); repeat it for several. The script needs
Verilator 5 (it was written with 5.054) and prints one line per test and a
total:

```
PASS acc:poll_sequence (36 checks)
FAIL acc:bug_fix2: 6 of 22 checks failed; first: #145 FIX-2 valid stuck at 0: STATUS[6] after the timeout: expected 0x00000001, actual 0x00000000
ACCEPTANCE <label>: 32 passed, 1 failed, 0 skipped of 33
KNOWN acc:rtc_pl031: 4 failing check(s), all as listed: <reason>     (--config open)
ACCEPTANCE open: 38 passed, 4 known differences, 0 failed, 0 skipped of 42
```

Each failing test names its first failing check with the expected and actual
values; the full log is `<run directory>/acc_<test>.log`. The exit status is 0
only if nothing failed and nothing was skipped. A whole run takes about ten
minutes on a lightly loaded machine: six Verilator builds (the two of the bench
take one to three minutes each), then the simulations; `--only` cuts it down.
The build directories (`obj_*`, about 1 GB for a whole run) stay in the run
directory so that single tests can be rerun; `--clean` deletes them at the end.

### What the bench can see

The bench drives and watches only:

- the APB port: register values, wait states (`PREADY`) and errors (`PSLVERR`);
- the `IRQ` output and the `RTC_PRESCALE` output;
- the clock, the two resets (`PRESETn`, the system reset, and `nPOR`, the
  power-on reset) and the 1 Hz tick, which the bench divides from the clock by
  `RTC_PRESCALE` exactly as the chip does;
- the pins of the ADC's analog macro (`sample`, `clk`, `trima`, `trimb`) and the
  input voltage of the macro's behavioural model.

It never reads a signal inside the state machine, the RTC control, the FIFO or
the wrapper. The one instance name it uses is that of the ADC, `u_adc` (with
its macro `u_adc/u_afe`), which the physical flow and the ADC's timing
constraints already fix; another name can be given with
`+define+ACC_ADC=<path>`. To make a dead ADC, one test forces the ADC's `valid`
output; to make a slow one, another holds the ADC's `en` input low for a while.

The peripheral is built with the parameters the chip uses (only `ADDR_WIDTH`
and `DATA_WIDTH` set). Most tests run with a 16-bit `PADDR`, as in the nanosoc
chip; the register tests run a second time with the 12-bit `PADDR` of the open
SoC. One RTC second is 1000 clock cycles in the tests (`RTC_PRESCALE` = 500).

### The tests

| Test | What it checks |
|---|---|
| `regmap_reset` | the reset value of every register, unmapped offsets read 0 with no wait state, `IRQ` low, the `RTC_PRESCALE` pin, RTCCR reads 1 once the RTC runs |
| `regmap_rw` | read and write behaviour and width of every register; read-only and write-only registers; writes to unmapped offsets change nothing |
| `strobes` | byte-lane rules: multi-byte registers change only the strobed lanes, byte-0 registers only with lane 0, `FIFO_CLEAR` on any lane, sub-word RTC writes dropped (the fix of pull request #146, CLK-STRB, is here) |
| `addr_alias` | the register map is decoded on the whole `PADDR`: no alias at `0x1200`, `0x1004` and so on |
| `poll_sequence` | RTC alarm, then one conversion, then the sample in the FIFO, then `IRQ`; the period in RTC seconds and in clock cycles; sample values; `MEASUREMENT_HI` |
| `alarm_change` | a new alarm period applies at once (#145 FIX-1), longer and shorter periods, period 0 behaves as 1 |
| `poll_enable` | polling off: no conversion, the RTC keeps counting, STATUS[5] shows the pending alarm, manual triggers still work; polling on again: the pending alarm is served at once |
| `manual` | `ADC_TRIGGER`: one sample per write of 1, nothing for 0 or bit 0 clear, a trigger during a conversion is not queued, STATUS[3:2] while converting |
| `fifo` | 16 samples fill the FIFO, the 17th is dropped and sets STATUS[4], the order of the samples, reading an empty FIFO, the drop flag cleared by the next sample, `FIFO_CLEAR`, an autonomous sample with the FIFO full |
| `irq` | `IRQ` with each enable, its rise and fall, `FIFO_CLEAR`, a system reset, an autonomous sample |
| `clock_regs` | `ADC_CLKDIV` and `ADC_SAMPLEDIV` seen at the macro (comparator clock period, sampling time) and the codes still right, 0 meaning the default; divider 255 and a calibration at divider 255 without a timeout (#145 TMO-DIV) |
| `calibration` | `ADC_CAL` = 1 runs the calibration (decisions with the sampling switch closed, trims moving), a 30 mV comparator offset is cancelled afterwards |
| `reset_sys` | a system reset: every register back to its reset value, the FIFO empty, `RTC_PRESCALE` kept, the RTC keeps its time and rate, polling resumes |
| `reset_por` | a power-on reset: `RTC_PRESCALE` back to its reset value, the RTC time restarts |
| `rtc_time` | RTCDR counts one per tick, RTCLR loads the time, RTCCR reads 1 and a write of 0 does not stop the counter or the sampling (#145 FIX-3) |
| `rtc_pl031` | the RTC registers as firmware sees them: RTCMR holds the armed alarm, RTCIMSC, RTCRIS, RTCMIS, RTCICR; sampling continues when firmware moves the time or the match |
| `rtc_stall` | RTC reads back to back while the peripheral arms its alarm: at most 13 wait states, never `PSLVERR`, the time never goes back |
| `bug_rtc_npor` | #145 RTC-NPOR: after a power-on reset of the RTC alone the counter runs and sampling continues |
| `bug_rtc_npor2` | #145 RTC-NPOR-2: the same with an alarm-period write at eight delays after that reset |
| `bug_rtc_rstrel` | #145 RTC-RSTREL: RTC accesses across the release of the RTC's reset complete within the stall bound and the time stays consistent; after a full power-on, a read and an RTCLR write started at each of 12 cycles after the release tick: stall at most 13 cycles, the write loads the time. With today's RTC block the bug itself has no effect visible from outside (see below) |
| `bug_fix4` | #145 FIX-4: a system reset a few cycles after an alarm gives no duplicate sample |
| `bug_fix2` | #145 FIX-2: a dead ADC (valid stuck at 0 or 1) times out (not yet 1000 cycles before the documented 85680, done 200 cycles after), STATUS[6] sets, nothing is written, a new trigger runs the ADC again, sampling recovers and clears the flag, the RTC keeps triggering meanwhile |
| `bug_fsm_stale` | #145 FSM-STALE: a trigger soon after a sample (70 delays) stores a conversion started after the trigger, with the `ADC_CAL` setting of that trigger |
| `bug_fsm_stale2` | #145 FSM-STALE-2: a slow ADC (its enable held low after the trigger and let go at 81 different times) whose conversion ends around the timeout; when it ends just before it, the ADC starts another conversion nobody asked for, and the sample of a trigger given at once must still be fresh (the test also checks that the sweep reaches that case) |
| `bug_fix1` | #145 FIX-1 on its own: a period cut from 40 s to 2 s gives a sample within 3 s; one raised from 2 s to 6 s replaces the armed alarm |
| `bug_fix3` | #145 FIX-3 on its own: RTCCR reads 1 after writes with bit 0 clear, the counter and the sampling run on |
| `bug_tmo_div` | #145 TMO-DIV on its own: a conversion and a calibration at ADC_CLKDIV = ADC_SAMPLEDIV = 255 complete without a timeout |
| `bug_clk_strb` | #146 CLK-STRB on its own: ADC_CLKDIV, ADC_SAMPLEDIV and IRQ_ENABLE change only with lane 0, RTC_PRESCALE only in the strobed lanes |
| `bug_f5` | #145 F5 (the register map decoded on the whole `PADDR`): the `addr_alias` test under this name |
| `bug_f6` | #145 F6: byte strobes on PLL_CONTROL, AMUX and RTC_ALARM_OFF, lane 0 for ADC_CAL, RTC_CTRL and ADC_TRIGGER, any lane for FIFO_CLEAR, sub-word RTC writes dropped |
| `bug_f8` | #145 F8-OFFSET0/1: alarm periods 0 and 1 give one sample a second for 10 s |
| `bug_rtclr_fwd` | #145 RTCLR-FWD: the time set forward past the alarm or back by 1000 s, or RTCMR in the past: sampling within the period + 1 s |
| `bug_f18` | #145 F18: an empty FIFO reads 0 after draining, after FIFO_CLEAR and after a system reset, never a stale sample |
| `soak` | 6000 random firmware operations (reads, pops, strobed writes, alarm and polling changes, triggers, clears, RTC reads, unmapped writes): STATUS well-formed, every sample right, registers read back as written, the time follows the tick, stalls within 13 cycles, sampling afterwards; `+seed=<n>` picks another sequence |
| `reset_storm` | 40 resets at random moments (system resets with short random lengths, and power-on resets of the RTC alone) during activity: registers at their reset values after each system reset, `IRQ` low, the time never going back over a system reset, the RTC counting and sampling afterwards |

Every test also checks, over its whole run, that no access was answered with
`PSLVERR` and that the wrapper's own registers never inserted a wait state.

The `bug_*` tests are one per fix of pull requests #145 and #146 (named as in
`verif/README.md` and the pull requests). #145 was a squash of its branch, which
also carried earlier fixes of the same peripheral (F5, F6, F8-OFFSET0/1,
RTCLR-FWD, PL031-APB and the FIFO's F18); those have tests too, except
PL031-APB (see below).
Some of the same checks also appear in the broader tests above.

`acceptance.sh` also runs four existing benches that see their block only from
its own interface (which a replacement must keep): `FSM/wrapper_control_2_tb.v`
(the state machine alone), `RTC/tb_rtc_control_rand.v` (the RTC control alone),
`Wrapper/adc_apb_wrapper_rev2_tb.v` (the peripheral; it waits on the wrapper's
`fifo_empty` net, the only internal name it uses) and
`FIFO/fifo_apb_adc_rand_tb.v` (the FIFO, which is not replaced). Part of the
RTC bench (its section R6) reads the licensed block's identification registers
at offsets 0xFE0-0xFFC of the RTC control's own port; the wrapper's RTC window
(0x200-0x21F) does not reach them, so firmware cannot see them, and a failure
there alone does not change the chip's behaviour. The other benches in
`Wrapper/`, `RTC/` and `FSM/` and the assertions in
`verif/sensing_assertions.sv` look at internal signals; they remain useful for a
replacement that keeps those names, but they are not part of this regression.

### The licensed RTC block

`RTC/rtc_control_2.v` (the present chip's RTC control) instantiates a licensed RTC block (module `Rtc`)
that is not in the repository. When the chosen files instantiate `Rtc` and none
of them defines it, `acceptance.sh` takes its sources from
`ARM_IP_LIBRARY_PATH`, as the project's makefiles do, and only the simulator
reads them; the script never prints them and shows only those error lines of a
failed build that do not come from them. Without `ARM_IP_LIBRARY_PATH` those
tests are reported as skipped. A replacement RTC control that does not
instantiate `Rtc` needs nothing outside the repository, and neither do the
state machine and FIFO benches. The results of the `present` and `ref2026`
configurations therefore come from the real design, licensed block included.

### Behaviour of the present chip's design that the tests allow but do not require

(Seen with the 2026 modules when the regression was written; the present
chip's state machine and wrapper are equivalent to them, see `../../README.md`.)

- When the RTC starts after a power-on reset, today's design takes one sample at
  once, and RTCDR reads 0 for the first second and then 2. The tests that
  measure periods start after the RTC has run for a few seconds, and the RTC
  tests accept that one step of 2.
- Each trigger runs two conversions at the macro (the state machine holds the
  enable until the synchronised `valid` arrives, so the ADC starts another).
  The tests accept one or two.
- A calibration conversion writes a sample (of value 0) into the FIFO.
- RTCDR can read one second behind for a whole second: seen after the
  peripheral re-armed its alarm a few cycles before a tick (the time itself was
  right, and the next read after the following tick was right again). The
  random-traffic test therefore allows RTCDR to be one tick behind, but never
  ahead and never going back.

### What the regression does not see

- PL031-APB (#145): a firmware access granted in the controller's idle state
  after the RTC's reset had released could be split by the controller's own
  transfers. It concerns the order of transfers at the licensed block's port,
  like RTC-RSTREL below, and has no test of its own: with the fix undone,
  neither `rtc_stall` nor `soak` (which both meet the controller's transfers)
  sees a difference.
- RTC-RSTREL (#145): with the fix undone, an RTC access whose setup phase is
  granted in the last cycle before the RTC's reset releases loses the bus for
  12 cycles and reaches the RTC block as an access phase without a setup phase.
  The 12 cycles are within the documented 13-cycle bound and the licensed block
  accepts the access, so nothing differs on the APB port; only the existing
  benches that watch the block's own port see it.
- Clock-domain crossings, metastability and gate-level timing; the analog
  behaviour of the real ADC (the macro is a behavioural model, its input a DC
  level set by the bench); `AMUX` and `PLL_CONTROL` beyond their read-back (the
  analog stand-ins have no visible effect); `PPROT` and `APBACTIVE` (ignored);
  parameter values other than the chip's; the `ADC_VINP`/`ADC_VINN` pins (the
  model ignores them).
- Exact cycle timing beyond what is documented: the bench allows the interrupt
  to fall up to three cycles after the read that empties the FIFO, accepts one
  or two conversions per trigger, and bounds periods and latencies rather than
  fixing them to the cycle.

## Level 2: the whole chip

### The open SoC

```bash
verif/acceptance/chip_level.sh <worktree> --run <run directory> \
    [--fsm <file>] [--wrap <file>] [--rtc <file>] [--rtc-open <file>] [--add <file>]... \
    [--hazard3 <fetched tree> | --hazard3-from <local clone>] [test ...]
```

This copies the open SoC (`ASIC_ours/opensoc`) and the team files it reads into
the run directory, puts the replacement files in the copy and runs the open
SoC's own runner, `sim/run_rtl_sim.sh` (Icarus Verilog), with every test by
default. The worktree is not written to. The open SoC has its own RTC control
(`ASIC_ours/opensoc/rtl/rtc_control_2.v`, no licensed block, a different
register map in the RTC window); `--rtc-open` replaces it, and `--rtc` replaces
it too when the file does not instantiate the licensed block; `--add` puts a
further file into the copy's file list, with the team's files. The test programs
need the RISC-V clang and lld (`TOOLCHAIN`), as for the runner itself. Each test
takes several minutes in Icarus; the ones that use the sensing peripheral are
`sensing` and `irq` (and `rtc`, the open RTC control's own unit test).

### The nanosoc chip's firmware tests

These are run by the project's own runner and use the licensed processor and
peripherals, so they need the licensed kit and the nanosoc environment. They
build what the file list names (today the present chip's files). To run them
on a candidate:

1. In a scratch worktree (not one in use), point the file list
   `nanosoc/flist/project/accelerator_digital.flist` (included by
   `accelerator.flist`) at the replacement files: the lines
   `$(ACCELERATOR_DIR)/FSM/wrapper_control.v`,
   `$(ACCELERATOR_DIR)/RTC/rtc_control_2.v` and
   `$(ACCELERATOR_DIR)/Wrapper/adc_apb_wrapper_rev1.v`. A replacement RTC control
   that does not instantiate the licensed block makes the `-y` and `+incdir+`
   lines of that block unnecessary, but they do no harm; a file it needs besides
   (what `--add` names above) gets a line of its own.
2. In that worktree, create `nanosoc/.socinit` first (otherwise the first
   `set_env.sh` checks the worktree out to another branch), then
   `cd nanosoc && source set_env.sh; source set_env.sh` (twice: the first pass can
   print errors).
3. From the worktree's top: `SOCSIM_ONLY="<tests>" bash run_all_tests.sh --only socsim`
   for the firmware tests (the list is `SOCSIM_TESTS` in `run_all_tests.sh`;
   20 tests, all of them by default; the runner's preflight needs an SMT solver,
   z3 or cvc5, in `PATH`), and `bash run_all_tests.sh --only nsccov`
   for the debug-port bus tests. Results are in `test_results/<time>/summary.txt`.
   One test can also be run under Xcelium with the nanosoc makefile's `run_xr`
   target (`ACCELERATOR=yes TESTNAME=<test> TOOL_CHAIN=gcc XRUN_EXTRA_SRC=-exit`).

The test sources themselves are not needed to run them.

## Line counts

```bash
verif/acceptance/count_lines.sh <worktree> [--fsm F] [--rtc F] [--wrap F] [--rtc-open F] [--add F]... \
    [--list nanosoc|opensoc|both] [--same <file> <commit>:<path>] ... [--plain] [--rev <commit>]
```

For the files the chip builds read (the nanosoc `accelerator.flist` with the
lists it includes, and the open SoC's `opensoc.f`, with the replacement files
in place of the listed ones), the code lines (no comments, no blank lines) of
each file per author, by `git blame -w -M -C -C -C` (`--plain`: `git blame -w`
alone, which gives a moved or copied line to the commit that moved it);
`--rev <commit>` counts the lists and files as they were at that commit. Lines
not committed yet, and files git does not
track, count as "not committed". Simulation-only models are listed apart and not
counted; third-party files fetched from outside the repository and the licensed
block are not counted. `--same` gives, for a replacement file, how many of its
code lines are identical to code lines of an original at a commit (in order, as
a diff keeps them; exact and ignoring whitespace) and whose those original
lines are by `git blame` at that commit.

## Showing that the tests can fail

```bash
verif/acceptance/fault_demo.py <worktree> --run <run directory> [--only <name,...>] [--list]
```

For each test of `acc_tb.sv` this makes a faulty copy of one of the three files
(a one-line change, or the file as it was before one of the fixes of pull
request #145, taken from git history), runs `acceptance.sh` on it with only that
test, and reports CAUGHT or MISSED. `--list` shows the faults. On today's design
every fault is caught except those for RTC-RSTREL and PL031-APB, which have no
effect visible from outside (see "What the regression does not see") and are
reported as "MISSED (expected)".
