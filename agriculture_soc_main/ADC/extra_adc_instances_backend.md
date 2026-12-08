## Extra ADC instances: handover to the backend

> **Update (8 Dec 2026).** The chip now uses the ADC macros on the analog team's
> core: `sar_macro` for even instances, `sar_macro_hv` for odd ones
> (`ASIC_ours/macros/sar_macro*`). The core holds the comparator latch, so every
> `u_latch` below (and its `u_nand_q`/`u_nand_qn` cells, dont_touch and loop
> breaker) no longer exists; the decision net is each macro's `latch_out`. The
> macro names are unchanged (`u_afe`, `g_adc[i].u_afe`); see `sar_adc.v`'s
> header and `extra_adc_instances.md`. The text below is the handover as written
> for `sar_afe`.

Frontend change: up to 4 SAR ADC instances in the sensing peripheral, sampling as
one unit (design: [extra_adc_instances.md](extra_adc_instances.md)). Branch
`extra_adc_instances.md`, commits `ea76daa` (design), `ee0b4cf` (benches) and the
commit that adds this note (FPGA stand-in, Genus script, regmap test). Built in `~/agriculture-SoC-fe` on the build
machine; nothing in `~/agriculture-SoC-syn` was touched.

The parameter `NUM_ADC_INSTANCES` defaults to 1 everywhere, and the chip still
instantiates the wrapper with the default. **Part 1 is what changes for the chip as
it is. Part 2 is only for when a second instance is enabled** (that needs the second
topology's macro, which does not exist yet, and a one-line frontend change).

### Files changed by the frontend

| File | Change |
| --- | --- |
| `analog/cadence/sar_adc/sarlogic/functional/verilog.v` | two new outputs, `in_wait`, `in_done` (state decodes); a synchronous reset input `srst` |
| `agriculture_soc_main/ADC/sar_adc.v` | `NUM_ADC_INSTANCES`; ports `inst_en`, `inst_rst`; `cal` and `result` per instance; barrier, combined valid/sample |
| `agriculture_soc_main/Wrapper/adc_apb_wrapper_rev2.v` | registers `adc_inst_en` 0x11C, `adc_inst_num` 0x120, `adc_inst_rst` 0x124; `adc_cal` per instance; FIFO 8*N bits |
| `agriculture_soc_main/ADC/fpga/sar_adc_fpga.v` | FPGA stand-in: same new ports |
| `agriculture_soc_main/AMS/sar_ams_shim.vams` | same new ports (AMS flow; not simulated) |
| `agriculture_soc_main/ADC/syn/sar_adc_genus.tcl` | optional `NUM_ADC_INSTANCES` from the environment |
| `nanosoc/system/testcodes/sensing_ip.h`, `sensing_regmap_test.c` | register map; the regmap test's "unmapped" offset 0x11C is now 0x128 |
| benches and SVA under `agriculture_soc_main/` | see the design doc, "Verification" |

No file under `ASIC_ours/` was changed.

---

### Part 1: needed now (NUM_ADC_INSTANCES = 1)

Instance names are unchanged: `.../sensor_wrapper/u_adc/u_logic`, `u_latch`,
`u_afe`, `sar_clk_reg`. `sar_adc.sdc`, `constraints.sdc`, `constraints_scan.sdc`,
the UPF, the floorplan and the power plan need no edit. The netlist changes, so the
full chain runs again: synthesis, P&R, STA, LEC, ATPG and the scan tests, DRC/LVS,
IR drop, precheck, and the gate-level simulations.

1. **Synthesis.** New logic, all small:
   - sarlogic: `in_wait`/`in_done` (two state decodes) and a synchronous reset
     input `srst` (a reset term in front of its flops' D inputs);
   - sar_adc: the barrier (a few gates on `en`), `valid` and `sample` gated by the
     instance's active bit, the result lane gated to 0 when inactive;
   - wrapper: `adc_inst_en` (1 flop, reset 1), `adc_inst_rst` (1 flop, reset 0),
     their read mux. `adc_cal` stays one flop. FIFO width unchanged (8 bits).
   Trial synthesis of `sar_adc` alone (`ADC/syn/sar_adc_genus.tcl`, tt corner):
   no latch inferred, no loop breaker, `u_afe` bound to the macro cell and
   preserved, `u_latch` preserved, clocks `clk`, `sar_clk`, `sar_clkc` as before.
2. **Resets: unchanged.** sarlogic's asynchronous reset is still `PRESETn`
   directly; the reset tree and the scan reset handling see no change. The
   firmware's reset of one instance (`adc_inst_rst`) is sarlogic's synchronous
   reset `srst`: a data path from a PCLK flop to sarlogic's flops (`sar_clk`),
   the same half-PCLK relation as `en` and `cal` (`sar_adc.sdc`, "Master ->
   sar_clk"). Nothing to add to the constraints; make sure none false-paths it.
3. **LEC** (`run_lec.sh`): RTL vs netlist as usual. The new outputs and registers
   are ordinary logic.
4. **ATPG and scan** (`run_atpg.sh`, `run_scan_check.sh`, `run_adc_scan_test.sh`):
   two more scan flops in the wrapper; chains and patterns change. The `adc` part's
   names (`$ADC.comp`, `u_adc/u_logic_*_reg` in `adc_scan_map.py`) are unchanged.
5. **Gate-level simulations** (`sim/run_gl_sim.sh`, `tb_adc_scan.v`): rerun on the
   new netlist. Rebuild the firmware: `sensing_ip.h` changed (the struct gains
   `adc_inst_en`, `adc_inst_num`, `adc_inst_rst`; offsets from 0x200 are unchanged).
   The README's settings apply (`SMALL_SW=1`; `TIMEOUT_NS=40000000` for the sensing
   tests at unit delay). RTL results with the change, same settings, are under
   "Verification" below; the gate-level runs should match them.

### Part 2: when NUM_ADC_INSTANCES > 1

Instances 1..N-1 are `u_adc/g_adc[i].u_logic`, `g_adc[i].u_latch`, `g_adc[i].u_afe`
(flattened, Genus writes them as `g_adc[i].u_latch` etc.; the trial netlist has
`\g_adc[1].u_latch_cdn_loop_breaker`). All instances share `sar_clk` (one divider,
`sar_clk_reg`), `en`, PCLK and `vref`; the analog inputs are shared per pair of
instances (7 Dec: `vinp[1:0]`/`vinn[1:0]`, pair k on instances 2k and 2k+1; pads
16/17 and 12/13, see extra_adc_instances.md).

1. **`sar_adc.sdc` must handle several instances.** Today it stops with "expected
   one sar_afe instance" when it finds more than one, and with `SAR_ADC_INST` set it
   constrains only that one. The trial synthesis at N = 2 (with `SAR_ADC_INST`)
   shows what is then missing for instance 1:
   - its comparator latch's loop is not broken: Genus inserted a
     `cdn_loop_breaker` on `g_adc[1].u_latch` (none at N = 1);
   - its comparator clock (`clkc` on `g_adc[1].u_afe/clk`) has no generated clock:
     only `sar_clkc` (instance 0) exists;
   - `dont_touch` on its `u_latch` cells, and the comparator -> latch -> sarlogic
     timing through `outp`/`outn`.
   Per instance: everything `sar_adc.sdc` does for `u_afe`/`u_latch` today. Shared:
   `sar_clk`, the sar_clk <-> PCLK crossings.
2. **`constraints.sdc`** (`adc_ctl_pins`, 27 control pins of `u_afe`) and
   **`constraints_scan.sdc`** (`u_latch/u_nand_qn` beside the `sar_afe`): per
   instance; both assume one macro.
3. **Power intent** (`openframe_project_wrapper.upf`, `sar_afe_inst`):
   `connect_supply_net` for `vdda`, `vssa`, `vref` of every `u_afe`.
4. **Floorplan and power plan:** one more 260 x 429.32 um macro per instance, each
   in its block ring, with its sarlogic and latch next to its digital pins (macro
   README). `sar_afe_r` (mirrored) and `sar_afe_b` (rotated) are the same circuit
   for other positions; the second topology's macro is not known yet. `config.tcl`:
   LEF and libs of any variant used (today only `sar_afe.lef`). USER NOTE: ask me how to floorplan and route it.
5. **Analog nets:** `vref` now goes to every macro, each input pair's `vinp`/`vinn`
   to its two macros. They stay plain
   wires (`dont_touch`), longer and branched; each input samples 9.65 pF per
   instance, 19.3 pF per pad with both instances of a pair (the analog team has
   the note on the sampling time). The analog-input
   routing (`adc_inputs.tcl`) and `ir_drop_analog.tcl` (vccd2, vssd2, the reference)
   cover every macro.
6. **New timing paths:**
   - the barrier: `in_wait`/`in_done` of every instance into the `en` gating of
     every instance (sar_clk -> sar_clk), and the PCLK -> sar_clk half-period path of
     `en` now goes through that gating to every instance, which may be far apart;
   - `valid` into the wrapper's synchroniser is the AND of the instances' `valid`
     flops (all on `sar_clk`). The `set_max_delay` from `sar_clk` covers it; a CDC
     review will see logic before the first synchroniser flop: the inputs come from
     flops on one clock and, by the barrier's design, change together.
7. **ATPG:** `run_atpg.sh` `adc` part cuts `$ADC.comp`/`comp_n` (instance 0) and
   checks for one `sar_comp_latch u_latch`; each instance's `g_adc[i].comp` needs the
   same cut point. `adc_scan_map.py` maps instance 0's flops only.
8. **Sign-off scripts that assume one macro:** `check_macro_supplies.py` (`--macro`),
   `cf/macros_blackbox.v`, `cf/lvs_config.json`, `cf_relabel_gds.py`,
   `stream_out.tcl` and the CVC power file, for every macro (and variant) instance.
9. **Gate-level simulation:** `sar_afe_model.v` models `sar_afe`; it serves every
   instance of that cell. A different macro needs its own model. `tb_adc_scan.v`
   mocks one comparator.

---

### Verification (frontend), Xcelium on the build machine

- New bench `Wrapper/sens_multi_adc_tb.sv` (MA-1..6) at N = 1, 2, 3, 4: 61 / 201 /
  318 / 459 checks pass, no SVA error. With the barrier forced off it fails
  (38 checks, SVA `a_start_together` 11,837 times).
- Unchanged benches at N = 1: wrapper directed, random + SVA, gap, robustness,
  closure (also at ADC clock dividers 1, 2, 8), soak seeds 1-5, `sar_adc_tb`,
  `sar_adc_cal_tb` at dividers 1, 2, 4, 8: all pass.
- FPGA stand-in: wrapper directed and random benches pass; elaborates at N = 4.
- Genus, `sar_adc` alone: N = 1 and N = 2 synthesise (results in Part 1 and Part 2).
- Chip RTL in the frame model (`run_gl_sim.sh`, `RTL=1 SMALL_SW=1`,
  `TIMEOUT_NS=40000000`): the README's chip set `adc_trigger_test`,
  `adc_autonomous_test`, `fifo_drain_test`, `rtc_time_test`, `sensing_driver_test`,
  `fault_recovery_test`, `pslverr_test`, and `sensing_cal_test`,
  `sensing_cal_poll_test`: all pass. (`sensing_regmap_test` and the other larger
  sensing tests do not fit the 4 kbyte instruction memory even as small builds.)

### Contacts and owners

- `sarlogic`'s Cadence symbol and compiled functional view (`symbol.oa`,
  `netlist.oa`) still have the old pins (new: outputs `in_wait`, `in_done`; input
  `srst`): the analog team updates them, and ties `srst` low in their own benches
  (`tb_sarlogic`, `sar_adc/top`). No backend
  input reads them.
- Enabling N > 1 at chip level, and the macro choice per instance: frontend, once
  the second topology's macro exists.
- USER NOTE: currently the second ADC's macro doesn't exist. We can use the same macro for now,
  BUT you should add support for it targetting different macros in the future.
  although you can assume that the power rails, and input pins to sar_afe remains the same.