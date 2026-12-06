#!/usr/bin/env python3
"""Show that each test of the acceptance bench can fail.

usage: fault_demo.py <worktree> --run <dir> [--only name,name,...] [--list]

For each entry of FAULTS below, makes a faulty copy of one of the three files
of the 2026 reference configuration (a small edit, or the file as it was
before a fix, from git history), runs acceptance.sh --config ref2026 with that
copy and only the test the fault is meant for,
and reports CAUGHT (the test failed) or MISSED. The worktree is not changed:
the copies go to <dir>/faults/. Exit status 0 only if every fault is caught,
apart from those marked as having no effect visible from outside (reported as
"MISSED (expected)", with the reason).

The faults are written against the 2026 modules (FSM/wrapper_control_2.v,
RTC/rtc_control_2.v, Wrapper/adc_apb_wrapper_rev2.v), where the fixes of
#145 and #146 were made; they show that the bench sees each fault from the
outside, whichever implementation of a module is built.
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
F = {"fsm": "agriculture_soc_main/FSM/wrapper_control_2.v",
     "rtc": "agriculture_soc_main/RTC/rtc_control_2.v",
     "wrap": "agriculture_soc_main/Wrapper/adc_apb_wrapper_rev2.v",
     "fifo": "agriculture_soc_main/FIFO/fifo_apb_adc.v"}

# name, test it is for, file, what the fault is, edit: ("sub", old, new) or ("git", "<commit>")
# A fault named in NOT_VISIBLE has no effect on the peripheral's pins with
# today's RTC block; it is run to show that, and does not count as missed.
NOT_VISIBLE = {
    "rstrel": "with the fix undone the access waits 12 cycles (within the 13-cycle bound) and the "
              "licensed RTC block accepts its access phase without a setup phase; only its own port shows it",
    "pl031_apb": "the split transfer reaches the licensed RTC block in an order it accepts; nothing differs on the APB port",
    "pl031_apb_s": "as pl031_apb",
}
FAULTS = [
    ("rst_sdiv", "regmap_reset", "wrap", "ADC_SAMPLEDIV resets to the clock divider's value",
     ("sub", "if (!PRESETn) adc_samplediv_reg <= ADC_SAMPLE_DIV;", "if (!PRESETn) adc_samplediv_reg <= ADC_CLK_DIV;")),
    ("rw_amux", "regmap_rw", "wrap", "AMUX reads back only bits [1:0]",
     ("sub", "AMUX_ADDR:         PRDATA = amux_reg;", "AMUX_ADDR:         PRDATA = {30'h0, amux_reg[1:0]};")),
    ("clk_strb", "strobes", "wrap", "#146 CLK-STRB undone: ADC_CLKDIV written without byte lane 0",
     ("sub", "else if (write_enable && strb0 && (PADDR == ADC_CLKDIV_ADDR))", "else if (write_enable && (PADDR == ADC_CLKDIV_ADDR))")),
    ("f5_alias", "addr_alias", "wrap", "F5 undone: the RTC region decoded on 12 address bits",
     ("sub", "wire rtc_region = (PADDR[ADDR_WIDTH-1:5] == RTC_REGION_BASE[ADDR_WIDTH-1:5]);", "wire rtc_region = (PADDR[11:5] == 7'h10);")),
    ("period_p1", "poll_sequence", "rtc", "the alarm comes one second after the period",
     ("sub", "alarm_target <= ctrl_time_value + eff_offset;", "alarm_target <= ctrl_time_value + eff_offset + 32'd1;")),
    ("fix1", "alarm_change", "rtc", "#145 FIX-1 undone: a new period applies only after the armed one",
     ("sub", "else if ((eff_offset != armed_offset) && !PSEL)", "else if (1'b0 && (eff_offset != armed_offset) && !PSEL)")),
    ("poll_off", "poll_enable", "rtc", "alarms serviced while polling is off",
     ("sub", "else if ((RTCINTR || wd_expired) && !PSEL && poll_enable)", "else if ((RTCINTR || wd_expired) && !PSEL)")),
    ("trig_bit0", "manual", "wrap", "any write to ADC_TRIGGER triggers (bit 0 ignored)",
     ("sub", "manual_trig <= (write_enable && strb0 && (PADDR == ADC_TRIGGER_ADDR) && PWDATA[0]);",
      "manual_trig <= (write_enable && strb0 && (PADDR == ADC_TRIGGER_ADDR));")),
    ("no_full", "fifo", "fsm", "no FIFO-full check before a conversion (no drop flag)",
     ("sub", "S_CHECK_FIFO: next_state = fifo_full ? S_ERR_FULL : S_ENABLE;", "S_CHECK_FIFO: next_state = S_ENABLE;")),
    ("irq_sticky", "irq", "wrap", "IRQ stays high once raised",
     ("sub", "else          irq_reg <= (irq_enable_reg[0] & ~fifo_empty) | (irq_enable_reg[1] & fifo_full);",
      "else          irq_reg <= irq_reg | (irq_enable_reg[0] & ~fifo_empty) | (irq_enable_reg[1] & fifo_full);")),
    ("sdiv_port", "clock_regs", "wrap", "the ADC's sampling divider takes ADC_CLKDIV",
     ("sub", "        .sample_div (adc_samplediv_reg),\n        .valid  (adc_raw_valid),",
      "        .sample_div (adc_clkdiv_reg),\n        .valid  (adc_raw_valid),")),
    ("tmo_div", "clock_regs", "wrap", "#145 TMO-DIV undone: the timeout sized for the default ADC clock",
     ("sub", "localparam integer TMO_DIV      = (ADC_CLK_DIV_MAX > ADC_CLK_DIV) ? ADC_CLK_DIV_MAX : ADC_CLK_DIV;",
      "localparam integer TMO_DIV      = ADC_CLK_DIV;")),
    ("cal_tied", "calibration", "wrap", "ADC_CAL does not reach the ADC",
     ("sub", "        .cal    (cal_reg),", "        .cal    (1'b0),")),
    ("time_presetn", "reset_sys", "rtc", "the RTC's reset follows the system reset (time lost)",
     ("sub", "always @(posedge CLK1HZ or negedge nPOR) begin\n    if (!nPOR) begin\n        nRTCRST_ff1",
      "always @(posedge CLK1HZ or negedge PRESETn) begin\n    if (!PRESETn) begin\n        nRTCRST_ff1")),
    ("presc_presetn", "reset_sys", "wrap", "RTC_PRESCALE reset by the system reset (the change of #149 undone)",
     ("sub", "always @(posedge PCLK or negedge nPOR) begin\n        if (!nPOR) rtc_prescale_reg <= RTC_PRESCALE_RESET;",
      "always @(posedge PCLK or negedge PRESETn) begin\n        if (!PRESETn) rtc_prescale_reg <= RTC_PRESCALE_RESET;")),
    ("presc_keep", "reset_por", "wrap", "a power-on reset does not restore RTC_PRESCALE",
     ("sub", "if (!nPOR) rtc_prescale_reg <= RTC_PRESCALE_RESET;", "if (!nPOR) rtc_prescale_reg <= rtc_prescale_reg;")),
    ("fix3", "rtc_time", "wrap", "#145 FIX-3 undone: an RTCCR write of 0 reaches the RTC",
     ("sub", "wire [DATA_WIDTH-1:0] rtc_pwdata = rtc_wr_ccr ? (PWDATA | {{(DATA_WIDTH-1){1'b0}}, 1'b1}) : PWDATA;",
      "wire [DATA_WIDTH-1:0] rtc_pwdata = PWDATA;")),
    ("rtc_addr", "rtc_pl031", "wrap", "RTC window address translation drops bit 2",
     ("sub", "wire [11:0] rtc_paddr   = {4'h0, PADDR[7:0]};", "wire [11:0] rtc_paddr   = {4'h0, PADDR[7:3], 1'b0, PADDR[1:0]};")),
    ("no_stall", "rtc_stall", "rtc", "a colliding RTC access completes at once instead of waiting",
     ("sub", "assign PREADY  = (PSEL & PENABLE) ? ext_done : 1'b1;", "assign PREADY  = 1'b1;")),
    ("npor", "bug_rtc_npor", "rtc", "#145 RTC-NPOR undone: the enable flag reset by the system reset, not nPOR",
     ("sub", "always @(posedge PCLK or negedge nPOR) begin\n    if (!nPOR)\n        rtc_enabled <= 1'b0;",
      "always @(posedge PCLK or negedge PRESETn) begin\n    if (!PRESETn)\n        rtc_enabled <= 1'b0;")),
    ("npor2", "bug_rtc_npor2", "rtc", "#145 RTC-NPOR-2: rtc_control_2.v as it was before the fix (commit ca92df9)",
     ("git", "ca92df9")),
    ("rstrel", "bug_rtc_rstrel", "rtc", "#145 RTC-RSTREL undone: a granted SETUP loses the bus when the RTC reset releases",
     ("sub", "wire grant = PSEL & (bus_free | (pt_setup_done & ~fsm_psel));", "wire grant = PSEL & bus_free;")),
    ("fix4", "bug_fix4", "rtc", "#145 FIX-4 undone: no interrupt clear on the first arm after a system reset",
     ("sub", "arm_clr  <= need_clr && rtc_enabled;", "arm_clr  <= 1'b0;")),
    ("fix2", "bug_fix2", "fsm", "#145 FIX-2 undone: the state machine never times out",
     ("sub", "wire          tmo_hit = (tmo_cnt == TMO_LAST);", "wire          tmo_hit = 1'b0;")),
    ("stale", "bug_fsm_stale", "fsm", "#145 FSM-STALE undone: any low valid counts as the start of our conversion",
     ("sub", "else if (!adc_valid && adc_quiet) next_state = S_WAIT_DONE;", "else if (!adc_valid) next_state = S_WAIT_DONE;")),
    ("stale2", "bug_fsm_stale2", "fsm", "#145 FSM-STALE-2: wrapper_control_2.v before the fix (commit 34e487f^)",
     ("git", "34e487f^")),
    ("fix1b", "bug_fix1", "rtc", "#145 FIX-1 undone: a new period applies only after the armed one",
     ("sub", "else if ((eff_offset != armed_offset) && !PSEL)", "else if (1'b0 && (eff_offset != armed_offset) && !PSEL)")),
    ("fix3b", "bug_fix3", "wrap", "#145 FIX-3 undone: an RTCCR write of 0 reaches the RTC",
     ("sub", "wire [DATA_WIDTH-1:0] rtc_pwdata = rtc_wr_ccr ? (PWDATA | {{(DATA_WIDTH-1){1'b0}}, 1'b1}) : PWDATA;",
      "wire [DATA_WIDTH-1:0] rtc_pwdata = PWDATA;")),
    ("tmo_divb", "bug_tmo_div", "wrap", "#145 TMO-DIV undone: the timeout sized for the default ADC clock",
     ("sub", "localparam integer TMO_DIV      = (ADC_CLK_DIV_MAX > ADC_CLK_DIV) ? ADC_CLK_DIV_MAX : ADC_CLK_DIV;",
      "localparam integer TMO_DIV      = ADC_CLK_DIV;")),
    ("clk_strbb", "bug_clk_strb", "wrap", "#146 CLK-STRB undone: ADC_SAMPLEDIV written without byte lane 0",
     ("sub", "else if (write_enable && strb0 && (PADDR == ADC_SAMPLEDIV_ADDR))", "else if (write_enable && (PADDR == ADC_SAMPLEDIV_ADDR))")),
    ("f5", "bug_f5", "wrap", "#145 F5 undone: the RTC region decoded on 12 address bits",
     ("sub", "wire rtc_region = (PADDR[ADDR_WIDTH-1:5] == RTC_REGION_BASE[ADDR_WIDTH-1:5]);", "wire rtc_region = (PADDR[11:5] == 7'h10);")),
    ("f6", "bug_f6", "wrap", "#145 F6 undone for AMUX: a store rewrites all four lanes",
     ("sub", "amux_reg <= strb_merge(amux_reg, PWDATA, PSTRB);", "amux_reg <= PWDATA;")),
    ("f8", "bug_f8", "rtc", "#145 F8-OFFSET: rtc_control_2.v before the fix (commit 9df5461^, no clamp, no watchdog)",
     ("git", "9df5461^")),
    ("rtclr_fwd", "bug_rtclr_fwd", "rtc", "#145 RTCLR-FWD undone: the missed-alarm watchdog disabled",
     ("sub", "wire        wd_expired = (wd_ticks > armed_offset);", "wire        wd_expired = 1'b0;")),
    ("f18", "bug_f18", "fifo", "#145 F18: fifo_apb_adc.v before the fix (commit 9df5461^): an empty FIFO reads a stale entry",
     ("git", "9df5461^")),
    ("pl031_apb", "rtc_stall", "rtc", "#145 PL031-APB undone: the bus granted in the idle state after the RTC reset released",
     ("sub", "wire bus_free   = (((state == S_IDLE) && !nrtcrst_pclk) || (state == S_WAITING)) && !fsm_psel;",
      "wire bus_free   = ((state == S_IDLE) || (state == S_WAITING)) && !fsm_psel;")),
    ("pl031_apb_s", "soak", "rtc", "#145 PL031-APB undone (as above), seen by the random-traffic test",
     ("sub", "wire bus_free   = (((state == S_IDLE) && !nrtcrst_pclk) || (state == S_WAITING)) && !fsm_psel;",
      "wire bus_free   = ((state == S_IDLE) || (state == S_WAITING)) && !fsm_psel;")),
    ("pll_strb", "soak", "wrap", "PLL_CONTROL ignores the byte strobes (F6 undone for that register)",
     ("sub", "pll_reg <= strb_merge(pll_reg, PWDATA, PSTRB);", "pll_reg <= PWDATA;")),
    ("irqen_npor", "reset_storm", "wrap", "IRQ_ENABLE reset by the power-on reset instead of the system reset",
     ("sub", "always @(posedge PCLK or negedge PRESETn) begin\n        if (!PRESETn) irq_enable_reg <= 2'b00;",
      "always @(posedge PCLK or negedge nPOR) begin\n        if (!nPOR) irq_enable_reg <= 2'b00;")),
]


def main():
    a = sys.argv[1:]
    if not a or a[0] in ("-h", "--help"):
        sys.exit(__doc__)
    wt = os.path.abspath(a[0])
    run = None
    only = None
    lst = False
    i = 1
    while i < len(a):
        if a[i] == "--run":
            run = os.path.abspath(a[i + 1]); i += 2
        elif a[i] == "--only":
            only = set(a[i + 1].split(",")); i += 2
        elif a[i] == "--list":
            lst = True; i += 1
        else:
            sys.exit("fault_demo: unknown option %s" % a[i])
    if lst:
        for name, test, kind, what, _ in FAULTS:
            print("%-14s %-16s %-5s %s" % (name, test, kind, what))
        return 0
    if not run:
        sys.exit("fault_demo: --run <dir> is required")
    fdir = os.path.join(run, "faults")
    os.makedirs(fdir, exist_ok=True)
    caught = missed = 0
    out = open(os.path.join(run, "fault_results.txt"), "a")
    for name, test, kind, what, edit in FAULTS:
        if only and name not in only and test not in only:
            continue
        rel = F[kind]
        if edit[0] == "git":
            text = subprocess.run(["git", "-C", wt, "show", "%s:%s" % (edit[1], rel)],
                                  stdout=subprocess.PIPE, check=True, universal_newlines=True).stdout
        else:
            with open(os.path.join(wt, rel)) as f:
                text = f.read()
            if text.count(edit[1]) != 1:
                line = "ERROR  %-14s the text to change is not (exactly once) in %s" % (name, rel)
                print(line); out.write(line + "\n"); out.flush()
                missed += 1
                continue
            text = text.replace(edit[1], edit[2])
        fpath = os.path.join(fdir, "%s_%s" % (name, os.path.basename(rel)))
        with open(fpath, "w") as f:
            f.write(text)
        rdir = os.path.join(run, "run_" + name)
        p = subprocess.run([os.path.join(HERE, "acceptance.sh"), wt, "--" + kind, fpath,
                            "--config", "ref2026", "--run", rdir, "--only", test, "--no-existing", "--label", "fault-" + name],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
        lines = [l for l in p.stdout.split("\n") if l.startswith(("PASS ", "FAIL ", "SKIP "))]
        failed = [l for l in lines if l.startswith("FAIL ")]
        if failed:
            caught += 1
            line = "CAUGHT %-14s %-16s %s | %s" % (name, test, what, failed[0][:300])
        elif name in NOT_VISIBLE:
            line = "MISSED (expected) %-14s %-16s %s | %s" % (name, test, what, NOT_VISIBLE[name])
        else:
            missed += 1
            line = "MISSED %-14s %-16s %s | %s" % (name, test, what, (lines[0] if lines else "no result")[:300])
        print(line, flush=True)
        out.write(line + "\n"); out.flush()
    line = "FAULTS: %d caught, %d missed" % (caught, missed)
    print(line); out.write(line + "\n")
    return 0 if missed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
