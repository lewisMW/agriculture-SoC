#!/usr/bin/env python3
"""run_mutations.py - prove every bound SVA assertion can fail.

For each assertion in verif/sensing_assertions.sv there is one deliberate
mutation below: a single text replacement in ONE source file (RTL, or the
bench for the master-side checks). The script copies that file to
$BUILD_ROOT/sva_mut/<id>/, applies the replacement there (the checkout is
never modified), builds the named bench with the mutated copy and --assert,
runs it with +verilator+error+limit+1000 so every failing assertion is
reported rather than only the first, and checks that the TARGET assertion
fired ("Assertion failed in ...<name>").

    python3 verif/sva_mut/run_mutations.py            all mutations
    python3 verif/sva_mut/run_mutations.py fifo_ptr   only some (by id)
    BUILD_ROOT=dir as for the other targets (defaults to /tmp/sens_build).
    (STUB_RTC=1 is refused: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open.)
    SENS_CFG=present (default) / ref2026 as verif/sens_rtl.mk: the state
    machine and the wrapper mutated and built are the present chip's
    (FSM/wrapper_control.v, Wrapper/adc_apb_wrapper_rev1.v) or the 2026 files
    (FSM/wrapper_control_2.v, Wrapper/adc_apb_wrapper_rev2.v). Each mutation
    of those two has its text in both (ANCHORS_PRESENT below for the present
    chip's files); the target assertion is the same.

Writes verif/sva_mut/MUTATION_REPORT.txt. Exit 1 unless every mutation is
PROVEN. One core, nice'd, memory-capped (see verif/verilator_1core.mk);
MUT_JOBS=n builds and runs n mutants at a time (about 1.5 GB each).
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
AGRI = os.path.dirname(os.path.dirname(HERE))
REPO = os.path.dirname(AGRI)
BUILD = os.path.join(os.environ.get("BUILD_ROOT") or "/tmp/sens_build", "sva_mut")
STUB = os.environ.get("STUB_RTC") == "1"

def P(*a):
    return os.path.join(AGRI, *a)

SARLOGIC = os.path.join(REPO, "analog/cadence/sar_adc/sarlogic/functional/verilog.v")
ADC = [P("ADC/sar_adc.v"), SARLOGIC, P("ADC/sim/sar_macro_model.v")]
if STUB:
    sys.exit("run_mutations: STUB_RTC=1: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open")
else:
    arm = os.environ.get("ARM_IP_LIBRARY_PATH", "")
    ipdir = os.path.join(arm, "PL031/PL031-r1p3-00rel0/PL031-BU-00000-r1p3-00rel0/PL031_VC/rtc_pl031/verilog/rtl_source")
    RTC_IP = sorted(os.path.join(ipdir, f) for f in os.listdir(ipdir) if f.endswith(".v")) if os.path.isdir(ipdir) else []
    RTC_DEF = ["-I" + ipdir]
CFG = os.environ.get("SENS_CFG", "present")
if CFG == "present":
    W, CT = P("Wrapper/adc_apb_wrapper_rev1.v"), P("FSM/wrapper_control.v")
elif CFG == "ref2026":
    W, CT = P("Wrapper/adc_apb_wrapper_rev2.v"), P("FSM/wrapper_control_2.v")
else:
    sys.exit("run_mutations: SENS_CFG must be present or ref2026, not %s" % CFG)
RTC = [P("RTC/rtc_control_2.v")] + RTC_IP
SENS = [W, CT, P("FIFO/fifo_apb_adc.v")] + ADC + \
       [P("Dummy/dummy_amux.v"), P("Dummy/dummy_pll.v")] + RTC
SVA = P("verif/sensing_assertions.sv")

BENCHES = {
    "fifo":   ("fifo_apb_adc_rand_tb", [P("FIFO/fifo_apb_adc_rand_tb.v"), P("FIFO/fifo_apb_adc.v")], [], []),
    "fsm":    ("wrapper_control_seq_tb", [P("FSM/wrapper_control_seq_tb.v"), CT, P("Dummy/dummy_adc.v")],
               ["-DSVA_FSM_UNIT"], []),
    "clo":    ("sens_closure_tb", [P("Wrapper/sens_closure_tb.sv")] + SENS, RTC_DEF, []),
    "gap":    ("sens_gap_tb", [P("Wrapper/sens_gap_tb.sv")] + SENS, RTC_DEF, []),
    "soak":   ("sens_soak_tb", [P("Wrapper/sens_soak_tb.sv")] + SENS, RTC_DEF, ["+seed=1", "+periods=300"]),
    "rtc":    ("tb_rtc_closure", [P("RTC/tb_rtc_closure.sv")] + RTC, RTC_DEF, []),
    "adccal": ("sar_adc_cal_tb", [P("ADC/tb/sar_adc_cal_tb.sv")] + ADC, [], []),
}

F, R = P("FIFO/fifo_apb_adc.v"), P("RTC/rtc_control_2.v")
SA = P("ADC/sar_adc.v")

# id, assertion, bench, file, old, new
MUTS = [
    # ---- FIFO
    ("fifo_le_depth", "a_count_le_depth", "fifo", F, "assign fifo_full  = (count == DEPTH);", "assign fifo_full  = (count == DEPTH + 1);"),
    ("fifo_full",     "a_full_iff",       "fifo", F, "assign fifo_full  = (count == DEPTH);", "assign fifo_full  = (count >= DEPTH - 1);"),
    ("fifo_empty",    "a_empty_iff",      "fifo", F, "assign fifo_empty = (count == 0);", "assign fifo_empty = (count <= 1);"),
    ("fifo_ptr",      "a_ptr_count",      "fifo", F, "rd_ptr <= rd_ptr + 1;", "rd_ptr <= rd_ptr + 2;"),
    ("fifo_step",     "a_count_step",     "fifo", F, "count <= count + 1'b1;", "count <= count + 2'd2;"),
    ("fifo_clear",    "a_clear",          "fifo", F, "end else if (fifo_clear) begin\n            rd_ptr <= 0;",
                                                     "end else if (fifo_clear) begin\n            rd_ptr <= rd_ptr;"),
    ("fifo_data",     "a_empty_data",     "fifo", F, "assign apb_rd_data = fifo_empty ? {DATA_WIDTH{1'b0}} : fifo_mem[rd_ptr];",
                                                     "assign apb_rd_data = fifo_mem[rd_ptr];"),
    # ---- sampling FSM
    ("fsm_en_bound",  "a_adc_en_bounded", "fsm", CT, "wire          tmo_hit = (tmo_cnt == TMO_LAST);",
                                                     "wire          tmo_hit = 1'b0;"),
    ("fsm_arc_tmo",   "a_arc_timeout",    "fsm", CT, "S_ERR_TIMEOUT: next_state = S_IDLE;", "S_ERR_TIMEOUT: next_state = S_ERR_FULL;"),
    ("fsm_full_wr",   "a_no_write_when_full", "clo", CT, "S_CHECK_FIFO: next_state = fifo_full ? S_ERR_FULL : S_ENABLE;",
                                                         "S_CHECK_FIFO: next_state = S_ENABLE;"),
    ("fsm_wr_1cyc",   "a_write_one_cycle", "fsm", CT, "S_WRITE:                             fifo_write_en = 1'b1;",
                                                      "S_WRITE, S_IDLE:                     fifo_write_en = 1'b1;"),
    ("fsm_en_states", "a_adc_en_states",  "fsm", CT, "S_ENABLE, S_WAIT_START, S_WAIT_DONE: adc_en        = 1'b1;",
                                                     "S_CHECK_FIFO, S_ENABLE, S_WAIT_START, S_WAIT_DONE: adc_en = 1'b1;"),
    ("fsm_arc_idle",  "a_arc_idle",       "fsm", CT, "S_IDLE:       if (sample_trig) next_state = S_CHECK_FIFO;",
                                                     "S_IDLE:       if (sample_trig) next_state = S_ENABLE;"),
    ("fsm_arc_check", "a_arc_check",      "fsm", CT, "S_CHECK_FIFO: next_state = fifo_full ? S_ERR_FULL : S_ENABLE;",
                                                     "S_CHECK_FIFO: next_state = fifo_full ? S_ERR_FULL : S_WAIT_START;"),
    ("fsm_arc_enable", "a_arc_enable",    "fsm", CT, "S_ENABLE:     next_state = S_WAIT_START;", "S_ENABLE:     next_state = S_WAIT_DONE;"),
    ("fsm_arc_wstart", "a_arc_wstart",    "fsm", CT, "if (!adc_valid && adc_quiet) next_state = S_WAIT_DONE;",
                                                     "if (!adc_valid && adc_quiet) next_state = S_WRITE;"),
    ("fsm_arc_wdone", "a_arc_wdone",      "fsm", CT, "S_WAIT_DONE:  if (adc_valid)                next_state = S_WRITE;",
                                                     "S_WAIT_DONE:  if (adc_valid)                next_state = S_IDLE;"),
    ("fsm_arc_write", "a_arc_write",      "fsm", CT, "S_WRITE:      next_state = S_IDLE;", "S_WRITE:      next_state = S_CHECK_FIFO;"),
    ("fsm_arc_err",   "a_arc_err",        "fsm", CT, "S_ERR_FULL:   next_state = S_IDLE;", "S_ERR_FULL:   next_state = S_CHECK_FIFO;"),
    ("fsm_tmo_quiet", "a_timeout_not_quiet", "fsm", CT, "if (state == S_WRITE || state == S_ERR_TIMEOUT) adc_quiet <= 1'b0;",
                                                         "if (state == S_WRITE)                          adc_quiet <= 1'b0;"),
    ("fsm_err_rise",  "a_err_rise",       "fsm", CT, "if (state == S_ERR_FULL)\n                err_fifo_full <= 1'b1;",
                                                     "if (state == S_CHECK_FIFO && fifo_full)\n                err_fifo_full <= 1'b1;"),
    # ---- APB slave
    ("apb_stall",     "a_stall_bounded",  "clo", R, "|| (state == S_WAITING)) && !fsm_psel;",
                                                    "|| (state == S_WAITING && wd_ticks != 0)) && !fsm_psel;"),
    ("apb_en_sel",    "a_enable_needs_sel", "clo", P("Wrapper/sens_closure_tb.sv"),
                      "        @(posedge PCLK); #1;\n        PSEL = 1'b0; PENABLE = 1'b0; PWRITE = 1'b0; PSTRB = 4'h0;\n        last_stall = st;",
                      "        @(posedge PCLK); #1;\n        PSEL = 1'b0; PWRITE = 1'b0; PSTRB = 4'h0;\n        last_stall = st;"),
    ("apb_pslverr",   "a_no_pslverr",     "clo", R, "assign PSLVERR = 1'b0;", "assign PSLVERR = PSEL;"),
    ("apb_pready",    "a_pready_non_rtc", "clo", W, "assign PREADY  = (rtc_region & ~rtc_partial_wr) ? rtc_pready  : 1'b1;",
                                                    "assign PREADY  = (rtc_region & ~rtc_partial_wr) ? rtc_pready  : ~(PSEL & ~PENABLE);"),
    ("apb_prdata",    "a_prdata_idle_zero", "clo", W, "PRDATA = {DATA_WIDTH{1'b0}};\n        if (read_enable) begin",
                                                      "PRDATA = {DATA_WIDTH{1'b0}};\n        if (PSEL & ~PWRITE) begin"),
    ("apb_reserved",  "a_reserved_reads_zero", "gap", W, "default:           PRDATA = {DATA_WIDTH{1'b0}};",
                                                         "default:           PRDATA = 32'h0000_DEAD;"),
    # ---- wrapper internals
    ("wrap_trig",     "a_manual_trig_pulse", "clo", W, "manual_trig <= (write_enable && strb0",
                                                       "manual_trig <= (PSEL && PWRITE && strb0"),
    ("wrap_clear",    "a_fifo_clear_pulse",  "clo", W, "fifo_clear <= (write_enable && (|PSTRB)",
                                                       "fifo_clear <= (PSEL && PWRITE && (|PSTRB)"),
    ("wrap_rd_en",    "a_fifo_rd_en_pulse",  "clo", W, "fifo_rd_en <= (read_enable && (PADDR == MEASUREMENT_LO) && !fifo_empty);",
                                                       "fifo_rd_en <= (PSEL && !PWRITE && (PADDR == MEASUREMENT_LO) && !fifo_empty);"),
    ("wrap_pop_empty", "a_no_pop_when_empty", "soak", W, "fifo_rd_en <= (read_enable && (PADDR == MEASUREMENT_LO) && !fifo_empty);",
                                                         "fifo_rd_en <= (read_enable && (PADDR == MEASUREMENT_LO));"),
    ("wrap_capture",  "a_sample_capture",  "clo", W, "else if (adc_valid_rise) adc_sample <= adc_result;", "else adc_sample <= adc_result;"),
    ("wrap_rtccr",    "a_rtccr_never_cleared", "gap", W, "rtc_wr_ccr ? (PWDATA | {{(DATA_WIDTH-1){1'b0}}, 1'b1}) : PWDATA;",
                                                         "rtc_wr_ccr ? PWDATA : PWDATA;"),
    ("wrap_irq",      "a_irq_def",           "gap", W, "irq_reg <= (irq_enable_reg[0] & ~fifo_empty) | (irq_enable_reg[1] & fifo_full);",
                                                       "irq_reg <= (irq_enable_reg[0] & ~fifo_empty) | (irq_enable_reg[1] & ~fifo_empty);"),
    ("wrap_byte0",    "a_byte0_need_lane0",  "gap", W, "write_enable && strb0 && (PADDR == ADC_SAMPLEDIV_ADDR)",
                                                       "write_enable && (PADDR == ADC_SAMPLEDIV_ADDR)"),
    ("wrap_presc",    "a_prescale_lanes",    "gap", W, "rtc_prescale_reg <= strb_merge(rtc_prescale_reg, PWDATA, PSTRB);",
                                                       "rtc_prescale_reg <= PWDATA;"),
    ("wrap_status",   "a_status_reserved", "clo", W, "status_reg[DATA_WIDTH-1:7] <= {(DATA_WIDTH-7){1'b0}};",
                                                     "status_reg[DATA_WIDTH-1:7] <= {(DATA_WIDTH-7){adc_en}};"),
    # ---- RTC controller / PL031 port
    ("rtc_legal",     "a_legal_state",     "rtc", R, "rtc_trig <= 1'b1;\n                state    <= S_IDLE;",
                                                     "rtc_trig <= 1'b1;\n                state    <= 5'd15;"),
    ("rtc_trig_1cyc", "a_trig_one_cycle",  "rtc", R, "        rtc_trig    <= 1'b0;\n", "        rtc_trig    <= rtc_trig && (state == S_IDLE);\n"),
    ("rtc_trig_src",  "a_trig_source",     "rtc", R, "S_IDLE: begin\n                if (nrtcrst_pclk) begin",
                                                     "S_IDLE: begin\n                rtc_trig <= rtc_enabled;\n                if (nrtcrst_pclk) begin"),
    ("rtc_bus_excl",  "a_bus_exclusive",   "rtc", R, "wire grant = PSEL & (bus_free | (pt_setup_done & ~fsm_psel));",
                                                     "wire grant = PSEL & (bus_free | pt_setup_done | (state == S_MATCH_ACCESS));"),
    ("rtc_acc_setup", "a_pl031_access_after_setup", "rtc", R, "wire ext_penable = PENABLE & pt_setup_done;", "wire ext_penable = PENABLE;"),
    ("rtc_setup_acc", "a_pl031_setup_then_access",  "rtc", R, "wire grant = PSEL & (bus_free | (pt_setup_done & ~fsm_psel));",
                                                              "wire grant = PSEL & bus_free;"),
    ("rtc_wd_frozen", "a_wd_frozen_paused", "rtc", R, "if (poll_enable && clk1hz_tick && (wd_ticks != 32'hFFFF_FFFF))",
                                                      "if (clk1hz_tick && (wd_ticks != 32'hFFFF_FFFF))"),
    ("rtc_rearm_trig", "a_rearm_no_trig",  "rtc", R, "                    state <= S_READ_SETUP;\n            end",
                                                      "                    begin state <= S_READ_SETUP; rtc_trig <= 1'b1; end\n            end"),
    ("rtc_warm_clr",  "a_warm_arm_clears", "rtc", R, "arm_clr  <= need_clr && rtc_enabled;",
                                                      "arm_clr  <= 1'b0;"),
    ("rtc_one_extra", "a_arm_one_extra_write", "rtc", R, "arm_clr  <= need_clr && rtc_enabled;",
                                                          "arm_clr  <= need_clr;"),
    ("rtc_npor_rearm", "a_npor_rearm",     "rtc", R, "if (!rtc_enabled && nrtcrst_pclk && !PSEL)\n                    state <= S_IDLE;",
                                                      "if (1'b0)\n                    state <= S_IDLE;"),
    ("rtc_npor_enable", "a_npor_enable",   "rtc", R, "if (!rtc_enabled)\n                        state <= S_ENABLE_SETUP;",
                                                      "if (!rtc_enabled && need_clr)\n                        state <= S_ENABLE_SETUP;"),
    ("rtc_offset_armed", "a_offset_armed", "rtc", R, "else if ((eff_offset != armed_offset) && !PSEL)",
                                                     "else if (1'b0)"),
    ("rtc_setup_psel", "a_setup_done_needs_psel", "rtc", R, "else if (ext_done) pt_setup_done <= 1'b0;", "else if (1'b0)     pt_setup_done <= 1'b0;"),
    # ---- SAR ADC
    ("sar_legal",     "a_legal_state",     "adccal", SARLOGIC, "if (en) start_conv;\n\t\t\t\t\telse state <= sWait;",
                                                               "if (en) start_conv;\n\t\t\t\t\telse state <= 6;"),
    ("sar_result",    "a_result_only_in_done", "adccal", SARLOGIC, "res_valid <= 0; // valid is a 1-cycle pulse in back-to-back mode",
                                                                   "res_valid <= 0; result_q <= ~result_q; // MUTATION"),
    ("sar_valid",     "a_valid_falls",     "adccal", SARLOGIC, "res_valid <= 0; // valid is a 1-cycle pulse in back-to-back mode",
                                                               "res_valid <= res_valid; // MUTATION"),
    ("sar_clkc",      "a_clkc_gated",      "adccal", SARLOGIC, "assign clkc = (~clk & en_co_clk);", "assign clkc = ~clk;"),
]

# The same mutations in the text of the present chip's state machine
# (FSM/wrapper_control.v: the first team's machine, its 5-bit state with the
# `define names; SVA reads its view `state` in the 2026 encoding) and wrapper
# (Wrapper/adc_apb_wrapper_rev1.v). id -> (old, new); used with SENS_CFG=present.
ANCHORS_PRESENT = {
    # ---- sampling FSM
    "fsm_en_bound":   ("wire          tmo_hit = (tmo_cnt == TMO_LAST);", "wire          tmo_hit = 1'b0;"),
    "fsm_arc_tmo":    ("        default: begin\n            next_state <= `IDLE;",
                       "        default: begin\n            next_state <= `ERR_FIFO_PRE_CHECK_FAIL;"),
    "fsm_full_wr":    ("if (!fifo_full)\n                next_state <= `ENABLE_ADC;",
                       "if (1'b1)\n                next_state <= `ENABLE_ADC;"),
    "fsm_wr_1cyc":    ("            fifo_write_en  <= 1'b0;\n            apb_fifo_ready <= 1'b0;\n\n            if (rtc_trig)",
                       "            fifo_write_en  <= 1'b1;\n            apb_fifo_ready <= 1'b0;\n\n            if (rtc_trig)"),
    "fsm_en_states":  ("        `PRE_CHECK_FIFO: begin\n            if (!fifo_full)",
                       "        `PRE_CHECK_FIFO: begin\n            adc_enable <= 1;\n            if (!fifo_full)"),
    "fsm_arc_idle":   ("            if (rtc_trig)\n                next_state <= `PRE_CHECK_FIFO;",
                       "            if (rtc_trig)\n                next_state <= `ENABLE_ADC;"),
    "fsm_arc_check":  ("if (!fifo_full)\n                next_state <= `ENABLE_ADC;",
                       "if (!fifo_full)\n                next_state <= `ADC_WARMUP;"),
    "fsm_arc_enable": ("next_state <= `ADC_WARMUP;", "next_state <= `MEASUREMENT_START;"),
    "fsm_arc_wstart": ("            if (adc_ready)\n                next_state <= `MEASUREMENT_START;",
                       "            if (adc_ready)\n                next_state <= `POST_CHECK_FIFO;"),
    "fsm_arc_wdone":  ("            if (adc_done)\n                next_state <= `POST_CHECK_FIFO;",
                       "            if (adc_done)\n                next_state <= `IDLE;"),
    "fsm_arc_write":  ("            else\n                next_state <= `IDLE;",
                       "            else\n                next_state <= `PRE_CHECK_FIFO;"),
    "fsm_arc_err":    ("            apb_fifo_ready <= 1;\n            \n            next_state <= `IDLE;",
                       "            apb_fifo_ready <= 1;\n            \n            next_state <= `PRE_CHECK_FIFO;"),
    "fsm_tmo_quiet":  ("if (fifo_write_en || current_state == `ERR_ADC_TIMEOUT) adc_quiet <= 1'b0;",
                       "if (fifo_write_en)                                      adc_quiet <= 1'b0;"),
    "fsm_err_rise":   ("if (apb_fifo_ready)                     err_fifo_full <= 1'b1;",
                       "if (current_state == `PRE_CHECK_FIFO && fifo_full) err_fifo_full <= 1'b1;"),
    # ---- APB slave and wrapper internals (the ones whose text differs)
    "apb_pready":     ("PREADY = (rtc_region & ~rtc_partial_wr) ? rtc_pready : 1'b1;",
                       "PREADY = (rtc_region & ~rtc_partial_wr) ? rtc_pready : ~(PSEL & ~PENABLE);"),
    "apb_prdata":     ("PRDATA = 32'b0; // Default value\n        if (read_enable) begin",
                       "PRDATA = 32'b0; // Default value\n        if (PSEL & ~PWRITE) begin"),
    "apb_reserved":   ("default:             PRDATA = {DATA_WIDTH{1'b0}};",
                       "default:             PRDATA = 32'h0000_DEAD;"),
    "wrap_trig":      ("if (write_enable && strb0 && (PADDR == ADC_TRIGGER_ADDR))",
                       "if (PSEL && PWRITE && strb0 && (PADDR == ADC_TRIGGER_ADDR))"),
    "wrap_rd_en":     ("if (read_enable && (PADDR == MEASUREMENT_LO_ADDR) && !fifo_empty)",
                       "if (PSEL && !PWRITE && (PADDR == MEASUREMENT_LO_ADDR) && !fifo_empty)"),
    "wrap_pop_empty": ("if (read_enable && (PADDR == MEASUREMENT_LO_ADDR) && !fifo_empty)",
                       "if (read_enable && (PADDR == MEASUREMENT_LO_ADDR))"),
    "wrap_status":    ("status_reg[31:4] <= 28'b0;", "status_reg[31:4] <= {28{adc_en}};"),
}
if CFG == "present":
    MUTS = [(m[0], m[1], m[2], m[3]) + ANCHORS_PRESENT[m[0]] if m[0] in ANCHORS_PRESENT else m for m in MUTS]

VL = ["verilator", "--binary", "--timing", "-j", "1", "--output-groups", "20", "-CFLAGS", "-O0",
      "-Wno-fatal", "-Wno-lint", "-Wno-style", "--assert", "-DSIMULATION"]


def run(mid, aname, bench, src, old, new):
    d = os.path.join(BUILD, mid)
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    text = open(src).read()
    if text.count(old) != 1:
        return "NOT APPLIED", "anchor text found %d times in %s" % (text.count(old), os.path.relpath(src, REPO))
    mfile = os.path.join(d, os.path.basename(src))
    with open(mfile, "w") as f:
        f.write(text.replace(old, new))
    top, files, defs, plus = BENCHES[bench]
    files = [mfile if os.path.abspath(x) == os.path.abspath(src) else x for x in files] + [SVA]
    cmd = ["nice", "-n", "19"] + VL + defs + ["--Mdir", os.path.join(d, "obj"), "--top", top, "-o", "Vmut"] + files
    b = subprocess.run("ulimit -v 3000000; " + " ".join("'%s'" % c for c in cmd), shell=True, cwd=d,
                       capture_output=True, text=True)
    if b.returncode != 0:
        open(os.path.join(d, "build.log"), "w").write(b.stdout + b.stderr)
        return "BUILD FAILED", "see " + os.path.join(d, "build.log")
    try:
        r = subprocess.run([os.path.join(d, "obj", "Vmut"), "+verilator+error+limit+1000"] + plus, cwd=d,
                           capture_output=True, text=True, timeout=1200)
        out = r.stdout + r.stderr
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or b"").decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
    open(os.path.join(d, "run.log"), "w").write(out)
    shutil.rmtree(os.path.join(d, "obj"), ignore_errors=True)   # ~90 MB per mutant; keep only the logs
    fired = sorted(set(re.findall(r"Assertion failed in \S*?\.(a_\w+)", out)))
    if aname in fired:
        return "PROVEN", "fired: " + ", ".join(fired)
    return "NOT FIRED", "fired: " + (", ".join(fired) or "none") + "; log " + os.path.join(d, "run.log")


def main():
    want = sys.argv[1:]
    sel = [m for m in MUTS if not want or m[0] in want]
    # MUT_JOBS mutants at a time (default 1: one core, as the other targets)
    jobs = max(1, int(os.environ.get("MUT_JOBS", "1")))
    rows = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=jobs) as ex:
        for m, (st, info) in zip(sel, ex.map(lambda m: run(*m), sel)):
            rows.append((m[0], m[1], m[2], st, info))
            print("%-15s %-28s %-7s %-12s %s" % (m[0], m[1], m[2], st, info), flush=True)
    ok = all(r[3] == "PROVEN" for r in rows)
    lines = ["SVA MUTATION REPORT (%s, SENS_CFG=%s: %s, %s)" % ("PL031 stand-in" if STUB else "real PL031", CFG,
                                                            os.path.relpath(W, AGRI), os.path.relpath(CT, AGRI)),
             "Each assertion with one deliberate mutation; PROVEN = the target assertion fired.", ""]
    lines += ["%-15s %-28s %-7s %-12s %s" % r for r in rows]
    lines += ["", "RESULT: %d/%d PROVEN" % (sum(r[3] == "PROVEN" for r in rows), len(rows))]
    if not want:
        open(os.path.join(HERE, "MUTATION_REPORT.txt"), "w").write("\n".join(lines) + "\n")
    print(lines[-1])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
