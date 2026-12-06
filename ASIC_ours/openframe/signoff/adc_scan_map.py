#!/usr/bin/env python3
"""adc_scan_map.py -- the Verilog include for ../sim/tb_adc_scan.v: where the flops
the bench uses sit in the routed scan chains, and read-only probes of every scan flop.

Usage: adc_scan_map.py <chain order> <synthesis scan-chain report> <sim netlist> <out.vh>

<chain order> is scan_membership.py --order's output for the same netlist (chain,
position from the head, flop, polarity). The report gives each chain's scan pins and
the test clock pins. Writes:
  - NCH, and per chain (in the report's order) its scan-in and scan-out pin and length;
  - CLKPINS, the gpio_in pins the test clock drives;
  - probes q<i>[k] = the Q of chain i's flop at position k (0 = nearest the scan input),
    used to keep a chain's other flops as they are when the bench loads a new state, and
    to check every load and unload; nothing is set through them;
  - the positions in chain_ACCEL of the sensing wrapper's flops the bench sets or reads
    (P_* localparams; arrays for buses), and the comparator latch's outputs and the ADC
    macro's instance, as macros for the comparator mock.
Every chain must have polarity 0 throughout (no inverting link); the bench assumes it.
"""
import re
import sys

ACC = "chain_ACCEL"
WRAP = "u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_"
# each: the names the flop has had (the first one present counts): the trigger flop is
# manual_trig in the 2026 wrapper and adc_trig in the first wrapper carried forward, and the
# calibration bit became a vector, one bit per ADC instance (bit 0 = the first instance)
SINGLE = {"P_MANUAL_TRIG": ("manual_trig_reg", "adc_trig_reg"), "P_POLL_EN": ("poll_enable_reg_reg",),
          "P_CAL": ("cal_reg_reg", "cal_reg_reg[0]")}
BUSES = {   # name -> (flop pattern with {b} for the bit, width, required)
    "P_TRIM":      ("u_adc/u_logic_trim_val_reg[{b}]", 5, True),
    "P_RESQ":      ("u_adc/u_logic_result_q_reg[{b}]", 8, True),
    "P_SARSTATE":  ("u_adc/u_logic_state_reg[{b}]", 3, True),
    # the first state machine carried forward (FSM/wrapper_control.v) keeps its state in
    # current_state[4:0] (codes 0..8; synthesis removes bit 4 as constant); its "state" is a
    # translate_off mirror for the benches, not a flop. IDLE is 0 in both machines.
    "P_CTRLSTATE": ("u_ctrl/current_state_reg[{b}]", 4, True),
    "P_FIFOCOUNT": ("u_fifo_count_reg[{b}]", 5, True),
    "P_WRPTR":     ("u_fifo_wr_ptr_reg[{b}]", 4, True),
    "P_RDPTR":     ("u_fifo_rd_ptr_reg[{b}]", 4, True),
    "P_CLKDIV":    ("adc_clkdiv_reg_reg[{b}]", 8, False),
    "P_SDIV":      ("adc_samplediv_reg_reg[{b}]", 8, False),
    "P_IRQEN":     ("irq_enable_reg_reg[{b}]", 2, False),
}


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    order, rep, net, out = sys.argv[1:]
    chains = {}
    for line in open(order):
        c, pos, flop, par = line.split()
        if par != "0":
            sys.exit("adc_scan_map: %s position %s (%s) has polarity 1; the bench assumes none" % (c, pos, flop))
        chains.setdefault(c, []).append(flop)
    txt = open(rep).read()
    pin = lambda s: int(re.search(r"gpio_(?:in|out)\[(\d+)\]", s).group(1))
    rep_chains, clk = [], 0
    for c in re.split(r"(?m)^Chain \d+: ", txt)[1:]:
        name = c.split()[0]
        si = pin(re.search(r"scan_in:\s+(\S+)", c).group(1))
        so = pin(re.search(r"scan_out:\s+(\S+)", c).group(1))
        for p in re.findall(r"<(gpio_in\[\d+\]) \((?:rise|fall)\)>", c):
            clk |= 1 << pin(p)
        rep_chains.append((name, si, so))
    for name, _, _ in rep_chains:
        if name not in chains:
            sys.exit("adc_scan_map: chain %s of the report was not traced in the netlist" % name)
    acc = chains[ACC]
    where = {f: k for k, f in enumerate(acc)}

    def find(suffix, required=True):
        names = suffix if isinstance(suffix, (tuple, list)) else (suffix,)
        for s in names:
            k = where.get(WRAP + s)
            if k is not None:
                return k
        if required:
            sys.exit("adc_scan_map: no %s%s in %s" % (WRAP, " or ".join(names), ACC))
        return None

    nl = open(net, errors="replace").read()
    comp = re.search(r"\.Y\((\\\S*_u_adc/comp)\s*\)", nl)
    compn = re.search(r"\.Y\((\\\S*_u_adc/comp_n)\s*\)", nl)
    afe = re.search(r"^\s*sar_afe\s+(\\\S+)\s", nl, re.M)
    if not (comp and compn and afe):
        sys.exit("adc_scan_map: the comparator latch outputs or the ADC macro not found in %s" % net)

    o = ["// written by signoff/adc_scan_map.py from %s and %s" % (order, rep)]
    o.append("localparam integer NCH = %d;" % len(rep_chains))
    o.append("localparam integer ACC = %d;   // %s" % ([n for n, _, _ in rep_chains].index(ACC), ACC))
    o.append("localparam integer LMAX = %d;" % max(len(chains[n]) for n, _, _ in rep_chains))
    o.append("localparam [43:0] CLKPINS = 44'h%x;" % clk)
    o.append("integer si_pin [0:NCH-1], so_pin [0:NCH-1], len [0:NCH-1];")
    o.append("initial begin")
    for i, (n, si, so) in enumerate(rep_chains):
        o.append("  si_pin[%d] = %d; so_pin[%d] = %d; len[%d] = %d;   // %s" % (i, si, i, so, i, len(chains[n]), n))
    o.append("end")
    for i, (n, _, _) in enumerate(rep_chains):
        L = len(chains[n])
        o.append("wire [%d:0] q%d;   // %s" % (L - 1, i, n))
        for k, f in enumerate(chains[n]):
            o.append("assign q%d[%d] = dut.\\%s .Q;" % (i, k, f))
    for p, suf in SINGLE.items():
        o.append("localparam integer %s = %d;" % (p, find(suf)))
    for p, (pat, w, req) in BUSES.items():
        ks = [find(pat.format(b=b), req) for b in range(w)]
        if None in ks:
            o.append("localparam integer %s_W = 0;   // not found" % p)
            o.append("integer %s [0:0];" % p)
            continue
        o.append("localparam integer %s_W = %d;" % (p, w))
        o.append("integer %s [0:%d];" % (p, w - 1))
        o.append("initial begin %s end" % " ".join("%s[%d] = %d;" % (p, b, k) for b, k in enumerate(ks)))
    fifo = [find("u_fifo_fifo_mem_reg[%d][%d]" % (e, b)) for e in range(16) for b in range(8)]
    o.append("integer P_FIFO [0:127];   // entry e, bit b at [8*e + b]")
    o.append("initial begin")
    for j in range(0, 128, 8):
        o.append("  " + " ".join("P_FIFO[%d] = %d;" % (j + b, fifo[j + b]) for b in range(8)))
    o.append("end")
    o.append("`define ADC_COMP  dut.%s " % comp.group(1))
    o.append("`define ADC_COMPN dut.%s " % compn.group(1))
    o.append("`define ADC_AFE   dut.%s " % afe.group(1))
    open(out, "w").write("\n".join(o) + "\n")
    print("adc_scan_map: %d chains, %s %d flops; written %s" % (len(rep_chains), ACC, len(acc), out))


if __name__ == "__main__":
    main()
