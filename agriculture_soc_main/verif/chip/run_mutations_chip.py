#!/usr/bin/env python3
"""run_mutations_chip.py: show that every assertion of chip_fix_assertions.sv can fail.

usage (from agriculture_soc_main/Wrapper, with BUILD_ROOT set):
    python3 ../verif/chip/run_mutations_chip.py [--only name,name] [--jobs n] [--list]

For each entry of MUTS a copy of Wrapper/adc_apb_wrapper_rev1.v is written into
$BUILD_ROOT/chip_mut/ with one deliberate change (the text to change must be in the file
exactly once), one bench is built on it with the assertions bound (Makefile.chip, target
"one") and the named assertion must fail: its "CHIP-SVA <name>" line in the run. The tree is
not changed. Exit 0 only if every change trips its assertion; the last line is
    === CHIP-SVA-MUT: n of m changes trip their assertion ===
The team's sva_mut/run_mutations.py and its list are not touched: this list is for the logic
added after the review of build 17m only.
"""
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
WRAP = os.path.join(HERE, "..", "..", "Wrapper", "adc_apb_wrapper_rev1.v")

# name, the assertion it must trip, the bench, what the change is, old text, new text
MUTS = [
    ("hold_off", "a_rst_hold_is", "rstpulse", "the converters get the register alone, not the held bits",
     "assign adc_inst_rst_hold = adc_inst_rst_reg | rst_keep;", "assign adc_inst_rst_hold = adc_inst_rst_reg;"),
    ("keep_not_set", "a_rst_rise_kept", "rstpulse", "a bit that rises is not taken into the kept bits",
     "rst_keep <= rst_set | (rst_keep & ~{NUM_ADC_INSTANCES{rst_done & ~rst_div_wr}});",
     "rst_keep <= (rst_keep & ~{NUM_ADC_INSTANCES{rst_done & ~rst_div_wr}});"),
    ("hold_half", "a_rst_hold_len", "rstpulse", "the hold lasts max(divider) + 4 cycles, half an ADC clock period",
     "wire [9:0] rst_need  = {1'b0, rst_div_m, 1'b0} + 10'd4;", "wire [9:0] rst_need  = {2'b0, rst_div_m} + 10'd4;"),
    ("no_div_restart", "a_rst_hold_len", "rstpulse", "a divider write inside the hold does not start the count again",
     "if ((|rst_set) || ((|rst_keep) && rst_div_wr)) rst_cnt <= 10'd0;", "if (|rst_set) rst_cnt <= 10'd0;"),
    ("hold_forever", "a_rst_hold_ends", "rstpulse", "the hold never ends",
     "wire       rst_done = (rst_cnt >= rst_need);", "wire       rst_done = 1'b0;"),
    ("empty_value", "a_empty_rd_value", "flags", "bit 7 is set by every sample read",
     "else if (read_enable && (PADDR == MEASUREMENT_LO_ADDR)) empty_rd <= fifo_empty;",
     "else if (read_enable && (PADDR == MEASUREMENT_LO_ADDR)) empty_rd <= 1'b1;"),
    ("empty_no_clear", "a_empty_rd_clear", "flags", "fifo_clear does not clear bit 7",
     "else if (fifo_clear) empty_rd <= 1'b0;", "else if (1'b0) empty_rd <= 1'b0;"),
    ("empty_any_read", "a_empty_rd_stable", "flags", "bit 7 follows the FIFO at a read of any register",
     "else if (read_enable && (PADDR == MEASUREMENT_LO_ADDR)) empty_rd <= fifo_empty;",
     "else if (read_enable) empty_rd <= fifo_empty;"),
    ("drop_value", "a_trig_drop_value", "flags", "bit 8 is never set",
     "else if (sample_trig) trig_drop <= (m_state != M_IDLE);", "else if (sample_trig) trig_drop <= 1'b0;"),
    ("drop_no_clear", "a_trig_drop_clear", "flags", "fifo_clear does not clear bit 8",
     "if (fifo_clear)       trig_drop <= 1'b0;", "if (1'b0)             trig_drop <= 1'b0;"),
    ("drop_any_cycle", "a_trig_drop_stable", "flags", "bit 8 follows the follower in every cycle, not only at a trigger",
     "else if (sample_trig) trig_drop <= (m_state != M_IDLE);", "else                  trig_drop <= (m_state != M_IDLE);"),
    ("follower_idle", "a_follower_busy", "flags", "the follower goes back to idle when a capture starts",
     "M_PRE:   m_state <= fifo_full ? M_FAIL : M_RUN;", "M_PRE:   m_state <= fifo_full ? M_FAIL : M_IDLE;"),
    ("follower_code", "a_follower_codes", "flags", "the follower leaves a refused trigger through an unused code",
     "default: m_state <= M_IDLE;", "default: m_state <= 3'd5;"),
    ("status_bit", "a_status_flags", "flags", "the empty-read flag is put into status bit 9",
     "status_reg[7]    <= st_empty_rd;", "status_reg[9]    <= st_empty_rd;"),
    ("prescale_por", "a_prescale_sysrst", "prescale", "rtc_prescale is reset by the power-on reset only",
     "assign prescale_rstn = nPOR & PRESETn;", "assign prescale_rstn = nPOR;"),
]


def one(job):
    idx, (name, sva, bench, what, old, new), text, mdir = job
    if text.count(old) != 1:
        return "ERROR  %-15s the text to change is not (exactly once) in adc_apb_wrapper_rev1.v" % name, False
    path = os.path.join(mdir, "%s.v" % name)
    with open(path, "w") as f:
        f.write(text.replace(old, new))
    p = subprocess.run(["make", "--no-print-directory", "-f", os.path.join(HERE, "Makefile.chip"), "one",
                        "BENCH=" + bench, "WRAP_RTL=" + path, "CHIP_TAG=mut_" + name],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, universal_newlines=True)
    hits = [l for l in p.stdout.split("\n") if "CHIP-SVA" in l]
    if any(("CHIP-SVA %s:" % sva) in l for l in hits):
        return "CAUGHT %-15s %-18s %-8s %s" % (name, sva, bench, what), True
    first = hits[0][:160] if hits else (p.stdout.strip().split("\n")[-1][:160] if p.stdout.strip() else "no output")
    return "MISSED %-15s %-18s %-8s %s | %s" % (name, sva, bench, what, first), False


def main():
    a = sys.argv[1:]
    only, jobs = None, 1
    i = 0
    while i < len(a):
        if a[i] == "--only":
            only = set(a[i + 1].split(",")); i += 2
        elif a[i] == "--jobs":
            jobs = int(a[i + 1]); i += 2
        elif a[i] == "--list":
            for name, sva, bench, what, _, _ in MUTS:
                print("%-15s %-18s %-8s %s" % (name, sva, bench, what))
            return 0
        else:
            sys.exit(__doc__)
    root = os.environ.get("BUILD_ROOT")
    if not root:
        sys.exit("run_mutations_chip: set BUILD_ROOT (the changed copies and the builds go under it)")
    mdir = os.path.join(os.path.abspath(root), "chip_mut")
    os.makedirs(mdir, exist_ok=True)
    with open(WRAP) as f:
        text = f.read()
    todo = [(i, m, text, mdir) for i, m in enumerate(MUTS) if not only or m[0] in only]
    ok = 0
    with ThreadPoolExecutor(max_workers=max(1, jobs)) as ex:
        for line, good in ex.map(one, todo):
            print(line, flush=True)
            ok += good
    names = set(m[1] for _, m, _, _ in todo)
    print("=== CHIP-SVA-MUT: %d of %d changes trip their assertion (%d assertions) ===" % (ok, len(todo), len(names)))
    return 0 if ok == len(todo) else 1


if __name__ == "__main__":
    sys.exit(main())
