#!/usr/bin/env python3
"""adc_scan_map.py -- the Verilog include for ../sim/tb_adc_scan.v: where the flops
the bench uses sit in the routed scan chains, and read-only probes of every scan flop.

Usage: adc_scan_map.py <chain order> <synthesis scan-chain report> <sim netlist> <out.vh> [<peripheral>]
       adc_scan_map.py --peripherals <sim netlist>     how many sensing peripherals hold ADC macros

<peripheral>: which sensing peripheral instance the map is for, 0 (default) the first. A
chip may hold more than one (each a sar_adc with its own converters, FIFO and control;
adc_macros.py peripherals groups the macros by it): the bench tests one peripheral a
run, so run_adc_scan_test.sh makes one map and one run per peripheral. NADC, the P_*
positions and the ADC_* macros below are those of that peripheral; ACC is the chain that
holds its flops.

<chain order> is scan_membership.py --order's output for the same netlist (chain,
position from the head, flop, polarity). The report gives each chain's scan pins and
the test clock pins. Writes:
  - NCH, and per chain (in the report's order) its scan-in and scan-out pin and length;
  - CLKPINS, the gpio_in pins the test clock drives;
  - probes q<i>[k] = the Q of chain i's flop at position k (0 = nearest the scan input),
    used to keep a chain's other flops as they are when the bench loads a new state, and
    to check every load and unload; nothing is set through them;
  - the positions in chain_ACCEL of the sensing wrapper's flops the bench sets or reads
    (P_* localparams; arrays for buses), and each ADC instance's macro and the net
    carrying its comparator decision, as macros for the comparator mock.
The ADC macros, either generation (adc_macros.py):
  - sar_macro* (sar_macro, sar_macro_hv and their _r variants; the latch is inside):
    ADC_COMP_<i> is the net on macro i's latch_out pin (sarlogic's comp, 1 when vp
    > vn), ADC_AFE_<i> the macro instance, ADC_MACRO_<i> its cell name as a string.
    There is no ADC_COMPN_<i>: no second latch output exists.
  - sar_afe (outputs outp/outn, latched outside by sar_comp_latch's two NAND cells):
    ADC_COMP_<i> and ADC_COMPN_<i> are the NAND cells' outputs, as before.
With several ADC instances (NUM_ADC_INSTANCES, ADC/extra_adc_instances.md): NADC is
their number (the peripheral's ADC macros); the macros above name instance i's (0 to 3; an
instance that does not exist gets instance 0's, unused);
the chip's macros must be the configuration's, converter by converter through the
peripherals (config.tcl's adc_macros as the build resolved it, adc_macros.py: a converter
missing, one too many, or on another macro kind than configured stops here);
P_CAL is the per-instance cal bus; P_INST_EN the per-instance enable bits (P_INST_EN_W of
them: NADC, or 0 for a wrapper without the register), which the bench sets in every load; P_TRIM_ALL / P_RESQ_ALL hold every instance's trim
(5 bits) and result (8 bits) at [5*i + b] / [8*i + b]; a FIFO entry is FIFO_W = 8 * NADC
bits, entry e bit b at P_FIFO[FIFO_W*e + b]. P_TRIM, P_RESQ, P_SARSTATE stay instance 0's.
Every chain must have polarity 0 throughout (no inverting link); the bench assumes it.
Chip-wide (every peripheral's macros, whichever peripheral the map is for), marked by
`define ADC_SCAN_MAP_V2 (a bench reading a map without it keeps its old behaviour):
  - ADC_VREF_PADS, the pads that carry a reference (both pins of each are driven by the
    bench), from the build's own record of each converter's reference port
    (adc_macros.py vref: of_adc_vref.txt of OF_BUILD_OUTPUTS, else config.tcl), and the
    task adc_vref_check, which names every converter whose macro's vref pin is not 1;
  - the tasks adc_pin_hold and adc_pin_release for the macros with sampling-enable pins
    (samplep/samplez: the zero) or a lift: while the chains shift, what reaches those
    pins is whatever passes through the flops, which the macros' model rightly flags
    (a sampling with neither enable, or both; a lift moved near a sampling). The bench
    holds the MODEL's copies of those pins through each shift (its sp_c/sz_c as a normal
    sampling, or as a zero if one is in progress; its lift_c as it stands), never a net of
    the netlist (a pin's net may also be a scan flop's scan input), and gives them back
    the pins' values before the first capture edge, so that everything the model sees in
    a capture window is the logic's own.
"""
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adc_macros  # noqa: E402  (config.tcl's ADC macros, one place)

ACC = "chain_ACCEL"      # the first peripheral's chain; another peripheral's is found by its flops
WRAP = "u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_"
MACRO_INST = re.compile(r"^\s*((?:sar_afe|sar_macro)\w*)\s+(\\\S+|[A-Za-z_][\w\[\].]*)\s*\((.*?)\);", re.M | re.S)


def macro_groups(nl):
    """[(peripheral prefix, [(cell, instance, connections) of its converter 0, 1, ...])],
    the first peripheral first (adc_macros.py peripherals)"""
    found = {m.group(2): (m.group(1), m.group(2), m.group(3)) for m in MACRO_INST.finditer(nl)}
    per = adc_macros.peripherals(list(found))
    return [(pre, [found[i] for i in insts]) for pre, insts in per]
# each: the names the flop has had (the first one present counts): the trigger flop is
# manual_trig in the 2026 wrapper and adc_trig in the first wrapper carried forward
SINGLE = {"P_MANUAL_TRIG": ("manual_trig_reg", "adc_trig_reg"), "P_POLL_EN": ("poll_enable_reg_reg",)}
BUSES = {   # name -> (flop pattern with {b} for the bit, width, required); the pattern
            # may be a tuple of (pattern, width) alternatives, the first present counting
    "P_TRIM":      ("u_adc/u_logic_trim_val_reg[{b}]", 5, True),
    "P_RESQ":      ("u_adc/u_logic_result_q_reg[{b}]", 8, True),
    "P_SARSTATE":  ("u_adc/u_logic_state_reg[{b}]", 3, True),
    # the first state machine carried forward (FSM/wrapper_control.v) keeps its state in
    # current_state[4:0] (codes 0..8; synthesis removes bit 4 as constant); its "state" is a
    # translate_off mirror for the benches, not a flop. IDLE is 0 in both machines.
    # (the 2026 machine, FSM/wrapper_control_2.v, kept its 3-bit state in state_reg: still
    # found, for the layouts built on it)
    "P_CTRLSTATE": ((("u_ctrl/current_state_reg[{b}]", 4), ("u_ctrl/state_reg[{b}]", 3)), None, True),
    "P_FIFOCOUNT": ("u_fifo_count_reg[{b}]", 5, True),
    "P_WRPTR":     ("u_fifo_wr_ptr_reg[{b}]", 4, True),
    "P_RDPTR":     ("u_fifo_rd_ptr_reg[{b}]", 4, True),
    "P_CLKDIV":    ("adc_clkdiv_reg_reg[{b}]", 8, False),
    "P_SDIV":      ("adc_samplediv_reg_reg[{b}]", 8, False),
    "P_IRQEN":     ("irq_enable_reg_reg[{b}]", 2, False),
}


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--peripherals":
        print(len(macro_groups(open(sys.argv[2], errors="replace").read())))
        return
    if len(sys.argv) not in (5, 6):
        sys.exit(__doc__)
    order, rep, net, out = sys.argv[1:5]
    which = int(sys.argv[5]) if len(sys.argv) == 6 else 0
    global ACC, WRAP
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
    # the peripherals that hold ADC macros, and the one this map is for
    nl = open(net, errors="replace").read()
    groups = macro_groups(nl)
    if not groups:
        sys.exit("adc_scan_map: no ADC macro (sar_macro*, sar_afe*) in %s" % net)
    if not 0 <= which < len(groups):
        sys.exit("adc_scan_map: peripheral %d asked, %d found in %s" % (which, len(groups), net))
    # the chip's macros against the configuration, converter by converter
    want = adc_macros.instances()
    got_all = [c for _, ms in groups for c, _, _ in ms]
    if got_all != want:
        sys.exit("adc_scan_map: the netlist's ADC macros, converter 0 first, are %s; %s names %s"
                 % (" ".join(got_all), adc_macros.source(), " ".join(want)))
    prefix, mine = groups[which]
    # <peripheral>u_adc/ or <peripheral>u_adc_ : the flops' names start with <peripheral>
    wrap = re.sub(r"u_adc[/_]$", "", prefix.lstrip("\\"))
    if wrap == prefix.lstrip("\\"):
        sys.exit("adc_scan_map: the macros of peripheral %d are not under a u_adc instance (%s)" % (which, prefix))
    WRAP = wrap
    # its chain: the one that holds its trigger flop
    trig = [WRAP + s for s in SINGLE["P_MANUAL_TRIG"]]
    holders = [n for n, _, _ in rep_chains if any(f in trig for f in chains[n])]
    if len(holders) != 1:
        sys.exit("adc_scan_map: the trigger flop of peripheral %d (%s) is on %d chains of the report" % (which, " or ".join(trig), len(holders)))
    ACC = holders[0]
    acc = chains[ACC]
    where = {f: k for k, f in enumerate(acc)}
    # the same with every hierarchy separator written "_": synthesis keeps a level of the
    # hierarchy in one build or peripheral and dissolves it in another (.../u_adc/u_logic_x
    # or .../u_adc_u_logic_x; .../u_ctrl/state or .../u_ctrl_state)
    flat = {}
    for f, k in where.items():
        flat.setdefault(f.replace("/", "_"), []).append(k)

    def find(suffix, required=True):
        names = suffix if isinstance(suffix, (tuple, list)) else (suffix,)
        for s in names:
            # synthesis keeps the sar_adc level (.../u_adc/u_logic_...) or flattens it
            # (.../u_adc_u_logic_...): one build of 8 Dec did each
            for s2 in (s, s.replace("u_adc/", "u_adc_")):
                k = where.get(WRAP + s2)
                if k is not None:
                    return k
            ks = flat.get((WRAP + s).replace("/", "_"), [])
            if len(ks) == 1:
                return ks[0]
        if required:
            sys.exit("adc_scan_map: no %s%s in %s" % (WRAP, " or ".join(names), ACC))
        return None

    # this peripheral's converters: each one's macro and the net(s) of its comparator decision
    def inst_of(name):
        m = re.search(r"g_adc\[(\d+)\]\.[^/]*$", name)
        return int(m.group(1)) if m else 0
    comp, compn, afe, cell = {}, {}, {}, {}
    for i, (c, name, conns) in enumerate(mine):
        afe[i], cell[i] = name, c
        lo = re.search(r"\.latch_out\s*\(\s*(\\\S+|[A-Za-z_][\w\[\]]*)\s*\)", conns)
        if lo:
            comp[i] = lo.group(1)
    gens = {"sar_afe" if c.startswith("sar_afe") else "sar_macro" for c in cell.values()}
    if len(gens) > 1:
        sys.exit("adc_scan_map: ADC macros of both generations in %s: %s" % (net, sorted(cell.items())))
    old_gen = gens == {"sar_afe"}
    if old_gen:
        # sar_afe: the decision is latched outside the macro, by sar_comp_latch's NAND
        # cells: instance 0 <peripheral>u_adc/comp, instance i <peripheral>u_adc/g_adc[i].comp
        pre = re.escape(prefix.lstrip("\\"))
        for m in re.finditer(r"\.Y\((\\%s(?:g_adc\[\d+\]\.)?comp)\s*\)" % pre, nl):
            comp[inst_of(m.group(1))] = m.group(1)
        for m in re.finditer(r"\.Y\((\\%s(?:g_adc\[\d+\]\.)?comp_n)\s*\)" % pre, nl):
            compn[inst_of(m.group(1))] = m.group(1)
    nadc = len(afe)
    if (nadc == 0 or sorted(comp) != sorted(afe) or (old_gen and sorted(compn) != sorted(afe))):
        sys.exit("adc_scan_map: the ADC macros and their decision nets not found consistently in %s "
                 "(macros %s, decision %s, comp_n %s)" % (net, sorted(cell.items()), sorted(comp), sorted(compn)))

    o = ["// written by signoff/adc_scan_map.py from %s and %s" % (order, rep)]
    o.append("// sensing peripheral %d of %d: %s (the chip's converters %d to %d)" % (
        which, len(groups), WRAP, sum(len(ms) for _, ms in groups[:which]), sum(len(ms) for _, ms in groups[:which + 1]) - 1))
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
        if isinstance(pat, tuple):
            pat, w = next(((pt, wd) for pt, wd in pat if find(pt.format(b=0), False) is not None), pat[0])
        ks = [find(pat.format(b=b), req) for b in range(w)]
        if None in ks:
            o.append("localparam integer %s_W = 0;   // not found" % p)
            o.append("integer %s [0:0];" % p)
            continue
        o.append("localparam integer %s_W = %d;" % (p, w))
        o.append("integer %s [0:%d];" % (p, w - 1))
        o.append("initial begin %s end" % " ".join("%s[%d] = %d;" % (p, b, k) for b, k in enumerate(ks)))
    o.append("localparam integer NADC = %d;   // ADC instances" % nadc)
    # cal: one flop per instance (a bus), or a single flop in a netlist of one instance
    cal = [find("cal_reg_reg[%d]" % i, False) for i in range(nadc)]
    if None in cal:
        cal = [find("cal_reg_reg")] if nadc == 1 else sys.exit("adc_scan_map: no cal_reg_reg[i] for every instance")
    o.append("integer P_CAL [0:%d];   // instance i's cal bit" % (nadc - 1))
    o.append("initial begin %s end" % " ".join("P_CAL[%d] = %d;" % (i, k) for i, k in enumerate(cal)))
    # the per-converter enables (adc_inst_en, 0x11C): all 1 after reset in the first peripheral,
    # all 0 in a second one (its converters take part in nothing until firmware enables
    # them), so the bench sets them in every state it loads. Not in older wrappers: width 0.
    en = [find("adc_inst_en_reg_reg[%d]" % i, False) for i in range(nadc)]
    if None in en:
        en = [find("adc_inst_en_reg_reg", False)] if nadc == 1 else []
        en = [] if None in en else en
    o.append("localparam integer P_INST_EN_W = %d;   // converter enables found (0: a wrapper without them)" % len(en))
    o.append("integer P_INST_EN [0:%d];   // instance i's enable bit" % max(len(en) - 1, 0))
    if en:
        o.append("initial begin %s end" % " ".join("P_INST_EN[%d] = %d;" % (i, k) for i, k in enumerate(en)))
    # every instance's trim and result
    def pre(i):
        return "u_adc/u_logic_" if i == 0 else "u_adc/g_adc[%d].u_logic_" % i
    trims = [find(pre(i) + "trim_val_reg[%d]" % b) for i in range(nadc) for b in range(5)]
    resq = [find(pre(i) + "result_q_reg[%d]" % b) for i in range(nadc) for b in range(8)]
    stt = [find(pre(i) + "state_reg[%d]" % b) for i in range(nadc) for b in range(3)]
    o.append("integer P_STATE_ALL [0:%d];   // instance i's sarlogic state, bit b at [3*i + b]" % (3 * nadc - 1))
    o.append("initial begin %s end" % " ".join("P_STATE_ALL[%d] = %d;" % (j, k) for j, k in enumerate(stt)))
    o.append("integer P_TRIM_ALL [0:%d];   // instance i, bit b at [5*i + b]" % (5 * nadc - 1))
    o.append("integer P_RESQ_ALL [0:%d];   // instance i, bit b at [8*i + b]" % (8 * nadc - 1))
    o.append("initial begin")
    o.append("  " + " ".join("P_TRIM_ALL[%d] = %d;" % (j, k) for j, k in enumerate(trims)))
    o.append("  " + " ".join("P_RESQ_ALL[%d] = %d;" % (j, k) for j, k in enumerate(resq)))
    o.append("end")
    fw = 8 * nadc
    fifo = [find("u_fifo_fifo_mem_reg[%d][%d]" % (e, b)) for e in range(16) for b in range(fw)]
    o.append("localparam integer FIFO_W = %d;   // bits per FIFO entry: 8 per instance" % fw)
    o.append("integer P_FIFO [0:%d];   // entry e, bit b at [FIFO_W*e + b]" % (16 * fw - 1))
    o.append("initial begin")
    for j in range(0, 16 * fw, 8):
        o.append("  " + " ".join("P_FIFO[%d] = %d;" % (j + b, fifo[j + b]) for b in range(8)))
    o.append("end")
    for i in range(4):
        k = i if i < nadc else 0
        o.append("`define ADC_COMP_%d  dut.%s " % (i, comp[k]))
        if old_gen:
            o.append("`define ADC_COMPN_%d dut.%s " % (i, compn[k]))
        o.append("`define ADC_AFE_%d   dut.%s " % (i, afe[k]))
        o.append("`define ADC_MACRO_%d \"%s\"" % (i, cell[k]))
    # ---- chip-wide: the references, and the macros whose pins the bench holds while shifting
    allm = [(c, name, conns) for _, ms in groups for c, name, conns in ms]
    vnets = adc_macros.vref_nets()
    pads = []
    for v in vnets:
        mv = re.match(r"^analog(?:_noesd)?_io\[(\d+)\]$", v)
        if not mv:
            sys.exit("adc_scan_map: reference port %s (adc_macros.py vref) is not a pad's analog pin" % v)
        pads.append(int(mv.group(1)))
    o.append("`define ADC_SCAN_MAP_V2")
    mask = 0
    for pd in pads:
        mask |= 1 << pd
    o.append("localparam [43:0] ADC_VREF_PADS = 44'h%x;   // reference pads, converter by converter: %s"
             % (mask, " ".join(str(pd) for pd in pads)))
    o.append("localparam integer ADC_NMACRO = %d;   // the chip's ADC macros, all peripherals" % len(allm))
    o.append("task adc_vref_check(output integer nbad); begin")
    o.append("  nbad = 0;")
    for i, (c, name, conns) in enumerate(allm):
        if not re.search(r"\.vref\s*\(", conns):
            continue
        o.append("  if (dut.%s .vref !== 1'b1) begin nbad = nbad + 1; $display(\"ADC_SCAN: FAIL, converter %d (%s %s): its reference, pad %d (%s), reads %%b, not 1\", dut.%s .vref); end"
                 % (name, i, c, name.lstrip("\\"), pads[i], vnets[i], name))
    o.append("end endtask")
    # The holds act on the macros' MODEL only (its variables sp_c, sz_c, lift_c, which its own
    # always blocks copy from the pins), never on a net of the netlist: a pin's net may also feed
    # a scan flop (on the rehearsal a lift bit's net is a scan flop's SCD), and a force on it
    # would cut the chain.
    hold, rel, regs = [], [], []
    nh = 0
    for i, (c, name, conns) in enumerate(allm):
        zp = re.search(r"\.samplep\s*\(", conns) is not None
        lf = re.search(r"\.lift\s*\(", conns) is not None
        if not (zp or lf):
            continue
        nh += 1
        d = "dut.%s " % name
        if lf:
            regs.append("reg [1:0] hold_lift_%d;" % i)
            hold.append("  hold_lift_%d = %s.u_core.lift_c; force %s.u_core.lift_c = hold_lift_%d;" % (i, d, d, i))
            rel.append("  release %s.u_core.lift_c; %s.u_core.lift_c = %s.lift;" % (d, d, d))
        if zp:
            # a zero's sampling in progress stays a zero; anything else is held as a normal one
            # (one in progress with neither enable counted: nheld)
            hold.append("  if (%s.sample === 1'b1 && %s.u_core.sz_seen === 1'b1 && %s.u_core.sp_seen !== 1'b1) begin force %s.u_core.sp_c = 1'b0; force %s.u_core.sz_c = 1'b1; end"
                        % (d, d, d, d, d))
            hold.append("  else begin if (%s.sample === 1'b1 && %s.u_core.sp_seen !== 1'b1 && %s.u_core.sz_seen !== 1'b1) nheld = nheld + 1; force %s.u_core.sp_c = 1'b1; force %s.u_core.sz_c = 1'b0; end"
                        % (d, d, d, d, d))
            rel.append("  release %s.u_core.sp_c; release %s.u_core.sz_c; %s.u_core.sp_c = %s.samplep; %s.u_core.sz_c = %s.samplez;"
                       % (d, d, d, d, d, d))
    # The lift flops on this map's chain (both peripherals' converters share it on the chips built
    # so far): every trigger load sets them to 0, the lift the logic holds with the register's lift
    # bits at their reset value, and the value the model is held at from the first shift on (the
    # scan entry's reset does not reach them in scan mode, so after the alignment's random loads
    # they would hold anything, and the model would see the lift move at the first capture)
    lifts = [k for k, f in enumerate(acc) if re.search(r"(?:^|[/_.])afe\d_lift_reg\[\d\]$", f)]
    o.append("localparam integer P_LIFT_N = %d;   // lift flops on chain %s, set to 0 by every trigger load" % (len(lifts), ACC))
    o.append("integer P_LIFT [0:%d];" % max(len(lifts) - 1, 0))
    if lifts:
        o.append("initial begin %s end" % " ".join("P_LIFT[%d] = %d;" % (j, k) for j, k in enumerate(lifts)))
    o.extend(regs)
    o.append("localparam integer ADC_NHOLD = %d;   // macros with a zero or a lift (their model held while the chains shift)" % nh)
    o.append("integer nheld = 0;   // samplings in progress with neither enable at a hold")
    o.append("task adc_pin_hold; begin")
    o.extend(hold)
    o.append("end endtask")
    o.append("task adc_pin_release; begin")
    o.extend(rel)
    o.append("end endtask")
    open(out, "w").write("\n".join(o) + "\n")
    print("adc_scan_map: peripheral %d of %d (%s): %d chains, %s %d flops, %d ADC instance(s) (%s); the chip's %d macro(s) as %s names them; references on pads %s; %d macro(s) with a zero or a lift held while shifting; written %s"
          % (which, len(groups), re.sub(r"^.*u_region_exp_", "", WRAP), len(rep_chains), ACC, len(acc), nadc,
             " ".join(cell[i] for i in range(nadc)), len(want), adc_macros.source(),
             " ".join(sorted(set(str(pd) for pd in pads), key=int)), nh, out))


if __name__ == "__main__":
    main()
