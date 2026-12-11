#!/usr/bin/env python3
"""ams_chip_prep.py: the per-run files of a mixed-signal chip run (run_ams_chip.sh), written into the test's
simulation directory (run_gl_sim.sh's OPENFRAME_GL_RUN, which is on the include path before the RTL):

  ams_chip_amsd.scs   the SPICE side: the models at a corner, the converters' macros (schematic or extracted
                      netlists) and the amsd block that binds them; for RTL, wrappers of the macros whose
                      supplies are SPICE globals (the RTL has no supply pins) and the tap that joins the globals
                      to the board model's vccd2 and pad-15 core node
  ams_chip_acf.scs    the analog control: the transient's length and error control
  ams_chip_paths.vh   the monitor's signal paths (sample pins, adc_en, valid, result), RTL or the netlist's
  ams_chip_scn.vh     the board and the sensors: the scenario (an initial block of of_ams_chip_board.vams)
  openframe_project_wrapper.v   (RTL only) the wrapper with its four analog assigns replaced by
                      of_ams_chip_alias instances, as the layout joins those nets in metal

Usage: ams_chip_prep.py --out <dir> --mode rtl|gl [--net <netlist dir>] [--macros sch|pex|<4 kinds>]
                        [--corner tt] [--temp 27] [--stop 2.0] [--scn <name>] [--list]
--macros: one word for all, or four comma-separated (converters 0..3), each sch or pex; the cells of a
netlist that mixes them are renamed per converter (a copy of the netlist, ams_chip_net.v).
The second sensing peripheral (gl, converters 4 and 5): each converter is bound to its own macro kind as the
netlist instantiates it (KINDS2 below: sar_macro_zg2, sar_macro_zg4, either on either converter); --zg2 sch
(AMS/spice/<kind>.sch.scs) or pex (the kind's extracted netlist: --zg2-pex / AMS_CHIP_ZG2_PEX for
sar_macro_zg2, --zg4-pex / AMS_CHIP_ZG4_PEX for sar_macro_zg4). A kind without an entry stops the script.
"""
import argparse
import os
import re
import sys

TB = "nanosoc_tb.u_nanosoc_chip_pads.u_openframe."
RTL_W = TB + "u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper"
GL_W = "u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper"
SUPPLIES = ("vdda", "vref", "vssa")


def die(msg):
    sys.exit("ams_chip_prep.py: " + msg)


# ---------------------------------------------------------------------------------------------- SPICE side
def subckt_ports(text, cell):
    m = re.search(r"^subckt %s ((?:[^\n]*\\\n)*[^\n]*)$" % re.escape(cell), text, re.M)
    if not m:
        die("no subckt %s" % cell)
    return m.group(1).replace("\\\n", " ").split()


def rtl_wrapper(src_text, cell, out_path):
    """the netlist with subckt <cell> renamed <cell>__full and a wrapper <cell> with the signal pins only"""
    ports = subckt_ports(src_text, cell)
    for p in SUPPLIES:
        if p not in ports:
            die("%s has no %s pin" % (cell, p))
    n_head = len(re.findall(r"^subckt %s " % re.escape(cell), src_text, re.M))
    n_ends = len(re.findall(r"^ends %s\s*$" % re.escape(cell), src_text, re.M))
    if n_head != 1 or n_ends != 1:
        die("%s: %d headers, %d ends" % (cell, n_head, n_ends))
    t = re.sub(r"^subckt %s " % re.escape(cell), "subckt %s__full " % cell, src_text, flags=re.M)
    t = re.sub(r"^ends %s\s*$" % re.escape(cell), "ends %s__full" % cell, t, flags=re.M)
    # the mirrored cells instantiate the macro with its supply pins: not used on build 7, dropped
    t = re.sub(r"^subckt %s_r .*?^ends %s_r\s*$" % (re.escape(cell), re.escape(cell)), "", t, flags=re.M | re.S)
    sig = [p for p in ports if p not in SUPPLIES]
    inst = [{"vdda": "ams_vdda", "vref": "ams_vref", "vssa": "0"}.get(p, p) for p in ports]
    with open(out_path, "w") as f:
        f.write("// written by ams_chip_prep.py: %s with its supplies on SPICE globals (RTL has no supply pins)\n" % cell)
        f.write(t)
        f.write("\nsubckt %s %s\n    XF (%s) %s__full\nends %s\n" % (cell, " ".join(sig), " ".join(inst), cell, cell))


def renamed_copy(src_text, cell, new, out_path):
    n = len(re.findall(r"^subckt %s " % re.escape(cell), src_text, re.M))
    if n != 1:
        die("%s: %d headers" % (cell, n))
    t = re.sub(r"^subckt %s " % re.escape(cell), "subckt %s " % new, src_text, flags=re.M)
    t = re.sub(r"^ends %s\s*$" % re.escape(cell), "ends %s" % new, t, flags=re.M)
    t = re.sub(r"^subckt %s_r .*?^ends %s_r\s*$" % (re.escape(cell), re.escape(cell)), "", t, flags=re.M | re.S)
    with open(out_path, "w") as f:
        f.write(t)


CORNERS = {
    "tt": ("tt", "res_typical__cap_typical"),
    "ss": ("ss", "res_high__cap_high"),
    "ff": ("ff", "res_low__cap_low"),
    "sf": ("sf", "res_typical__cap_typical"),
    "fs": ("fs", "res_typical__cap_typical"),
}


def write_amsd(a, kinds, cells):
    """kinds: per converter sch|pex; cells: per converter the cell name the design instantiates"""
    ams = a.ams_dir
    pex = a.pex_dir
    src = {("sar_macro", "sch"): os.path.join(ams, "spice/sar_macro.sch.scs"),
           ("sar_macro_hv", "sch"): os.path.join(ams, "spice/sar_macro_hv.sch.scs"),
           ("sar_macro", "pex"): os.path.join(pex, "sar_macro/joined.scs"),
           ("sar_macro_hv", "pex"): os.path.join(pex, "sar_macro_hv/joined.scs")}
    mod, rc = CORNERS[a.corner]
    lines = ["// written by ams_chip_prep.py: the converters' macros at transistor level, corner %s, %s C" % (a.corner, a.temp),
             "simulator lang=spectre",
             "simulator lang=spice",
             '.include "$SKY130/models/corners/%s.spice"' % mod,
             '.include "$SKY130/models/r+c/%s.spice"' % rc,
             '.include "$SKY130/models/r+c/%s__lin.spice"' % rc,
             "simulator lang=spectre"]
    if a.mode == "rtl":
        lines.append("global 0 ams_vdda ams_vref")
    done = {}
    binds = []
    for i in range(4):
        base = "sar_macro_hv" if i % 2 else "sar_macro"
        key = (base, kinds[i])
        path = src[key]
        if not os.path.isfile(path):
            die("no netlist %s" % path)
        cell = cells[i]
        if cell in done:
            continue
        if a.mode == "rtl":
            out = os.path.join(a.out, "ams_chip_%s_%s.scs" % (cell, kinds[i]))
            rtl_wrapper(open(path).read(), base, out)
            if cell != base:
                die("RTL: the cell is %s" % base)
            lines.append('include "%s"' % out)
        elif cell == base:
            lines.append('include "%s"' % path)
        else:
            out = os.path.join(a.out, "ams_chip_%s.scs" % cell)
            renamed_copy(open(path).read(), base, cell, out)
            lines.append('include "%s"' % out)
        done[cell] = kinds[i]
        binds.append(cell)
    # the second peripheral: each cell its converters instantiate (a kind of KINDS2, or its mirrored <kind>_r,
    # which the committed schematic netlists define too), the kind's netlist included once
    inc2 = set()
    for c in getattr(a, "cells2", None) or []:
        base = c[:-2] if c.endswith("_r") else c
        if base not in inc2:
            zsrc = os.path.join(ams, "spice/%s.sch.scs" % base) if a.zg2 == "sch" else a.pex2.get(base, "")
            if not zsrc or not os.path.isfile(zsrc):
                die("no netlist '%s' for %s (the second peripheral, --zg2 %s)" % (zsrc, base, a.zg2))
            lines.append('include "%s"' % zsrc)
            inc2.add(base)
        binds.append(c)
    if a.mode == "rtl":
        lines += ["subckt ams_chip_gtap vdda vref",
                  "    VTD (vdda ams_vdda) vsource dc=0",
                  "    VTR (vref ams_vref) vsource dc=0",
                  "ends ams_chip_gtap"]
        binds.append("ams_chip_gtap")
    lines.append("amsd {")
    for c in binds:
        lines.append("    portmap subckt=%s porttype=name" % c)
        lines.append("    config  cell=%s use=spice" % c)
    lines.append("}")
    with open(os.path.join(a.out, "ams_chip_amsd.scs"), "w") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(a.out, "ams_chip_acf.scs"), "w") as f:
        f.write("// written by ams_chip_prep.py\nsimulator lang=spectre\n"
                "ams_chip_opts options temp=%s tnom=27%s\n"
                "tran1 tran start=0 stop=%s method=trap errpreset=%s annotate=no\n" % (a.temp, " reltol=%s" % a.reltol if a.reltol else "",
                                                                                 a.stop, a.errpreset))
    return done


# ---------------------------------------------------------------------------------------------- paths
def gl_paths(net_path, kinds):
    """the netlist's macro instances, their sample nets, and the wrapper's nets; a copy with renamed cells
    when the converters' netlists differ within one cell kind"""
    text = open(net_path).read()
    insts = {}
    for m in re.finditer(r"^( *)(sar_macro[a-z_]*) +(\\\S+) +\(", text, re.M):
        name = m.group(3)
        if "u_adc/u_afe" in name:
            i = 0
        else:
            g = re.search(r"u_adc/g_adc\[(\d)\]\.u_afe", name)
            if not g:
                die("macro instance %s: which converter?" % name)
            i = int(g.group(1))
        end = text.index(");", m.end())
        blk = text[m.end():end]
        s = re.search(r"\.sample\((\\\S+) \)", blk)
        if not s:
            die("no .sample( for %s" % name)
        insts[i] = (m.group(2), name, s.group(1), m.start(2))
    if sorted(insts) != [0, 1, 2, 3]:
        die("the netlist's converters: %s" % sorted(insts))
    for nm in ["adc_raw_valid", "adc_en"] + ["adc_result[%d]" % b for b in range(32)]:
        if not re.search(r"^ *wire \\%s_%s ;" % (re.escape(GL_W), re.escape(nm)), text, re.M):
            die("no wire %s_%s in the netlist" % (GL_W, nm))
    cells = {}
    for i in range(4):
        cells[i] = insts[i][0]
    # one kind per cell: if converters of one cell kind ask for different netlists, rename the pex ones
    rename = {}
    for i in range(4):
        same = [j for j in range(4) if insts[j][0] == insts[i][0]]
        if len(set(kinds[j] for j in same)) > 1 and kinds[i] == "pex":
            rename[i] = insts[i][0] + "_x%d" % i
    return text, insts, cells, rename


def pin_expr(blk, pin):
    """the netlist's connection of a macro pin, with every net given its full hierarchical path"""
    m = re.search(r"\.%s\((.*?)\)\s*[,)]" % pin, blk + ",", re.S)
    if not m:
        die("no .%s(" % pin)
    e = m.group(1).lstrip()
    e = re.sub(r"(\\\S+ )", lambda x: TB + x.group(1), e)
    e = re.sub(r"(?<![\w\\./])(analog_io\[\d+\]|vccd2|vssd2)", lambda x: TB + x.group(1), e)
    return e


def write_glitch(a, text, insts, insts2=None):
    """adc_glitch_mon.sv's monitor, one instance a converter on the netlist's pin nets (the macros are SPICE
    cells here: nothing can be bound into them)"""
    out = ["// written by ams_chip_prep.py: adc_glitch_mon on each macro's pins (gate level)",
           "module ams_chip_glitch;", "  genvar gi;", "  generate for (gi = 0; gi < 4; gi = gi + 1) begin : g_adc"]
    for i in range(4):
        start = insts[i][3]
        end = text.index(");", start)
        blk = text[start:end + 1]
        con = ", ".join(".%s(%s)" % (p, pin_expr(blk, p)) for p in
                        ("clk", "sample", "ctlp", "ctln", "trima", "trimb", "latch_out", "vdda", "vref", "vssa"))
        out.append("    if (gi == %d) begin : g_m%d\n      adc_glitch_mon u_mon (%s);\n    end" % (i, i, con))
    out += ["  end endgenerate"]
    for i in sorted(insts2 or {}):
        blk = insts2[i][2]
        con = ", ".join(".%s(%s)" % (p, pin_expr(blk, p)) for p in
                        ("clk", "sample", "ctlp", "ctln", "trima", "trimb", "latch_out", "vdda", "vref", "vssa"))
        conz = ", ".join(".%s(%s)" % (p, pin_expr(blk, p)) for p in ("clk", "sample", "samplep", "samplez"))
        out.append("  adc_glitch_mon u_mon%d (%s);" % (i, con))
        out.append("  adc_glitch_mon_z u_monz%d (%s);" % (i, conz))
    out += ["endmodule"]
    with open(os.path.join(a.out, "ams_chip_glitch.sv"), "w") as f:
        f.write("\n".join(out) + "\n")


GL_W2 = "u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_g_adc2nd.sensor2_wrapper"
# the second peripheral's macro kinds this script binds (the cell, or <cell>_r): the environment variable that
# names the kind's extracted netlist (its schematic one is AMS/spice/<kind>.sch.scs)
KINDS2 = {"sar_macro_zg2": "AMS_CHIP_ZG2_PEX", "sar_macro_zg4": "AMS_CHIP_ZG4_PEX"}


def gl_paths2(text):
    """the second sensing peripheral (two converters of a kind of KINDS2 each): converter 4 = its u_adc/u_afe, 5 = its
    g_adc[1]; None without it. A converter of the zero-and-lift family (sar_macro_zg*) of another kind stops it."""
    insts = {}
    for m in re.finditer(r"^( *)(sar_macro_zg\w*) +(\\\S+) +\(", text, re.M):
        name = m.group(3)
        if "sensor2_wrapper_u_adc/u_afe" in name:
            i = 4
        elif "sensor2_wrapper_u_adc/g_adc[1].u_afe" in name:
            i = 5
        else:
            die("which converter is %s?" % name)
        kind = m.group(2)[:-2] if m.group(2).endswith("_r") else m.group(2)
        if kind not in KINDS2:
            die("the second peripheral's converter %d is %s: no netlist known for that kind (KINDS2: %s)"
                % (i, m.group(2), ", ".join(sorted(KINDS2))))
        end = text.index(");", m.end())
        insts[i] = (m.group(2), name, text[m.start(2):end + 1], m.start(2))
    if not insts:
        return None
    if sorted(insts) != [4, 5]:
        die("the second peripheral's converters: %s" % sorted(insts))
    for nm in ["adc_raw_valid", "adc_en"] + ["adc_result[%d]" % b for b in range(16)]:
        if not re.search(r"^ *wire \\%s_%s ;" % (re.escape(GL_W2), re.escape(nm)), text, re.M):
            die("no wire %s_%s in the netlist" % (GL_W2, nm))
    return insts


def write_paths(a, insts=None, insts2=None):
    p = []
    if a.mode == "rtl":
        for i in range(4):
            p.append("`define AMSC_SAMPLE%d %s.u_adc.inst_sample[%d]" % (i, RTL_W, i))
        p.append("`define AMSC_EN %s.adc_en" % RTL_W)
        p.append("`define AMSC_VALID %s.adc_raw_valid" % RTL_W)
        p.append("`define AMSC_RESULT %s.adc_result" % RTL_W)
    else:
        for i in range(4):
            p.append("`define AMSC_SAMPLE%d %s%s " % (i, TB, insts[i][2]))
        p.append("`define AMSC_EN %s\\%s_adc_en " % (TB, GL_W))
        p.append("`define AMSC_VALID %s\\%s_adc_raw_valid " % (TB, GL_W))
        bits = ", ".join("%s\\%s_adc_result[%d] " % (TB, GL_W, b) for b in range(31, -1, -1))
        p.append("`define AMSC_RESULT {%s}" % bits)
        if insts2:
            for i in (4, 5):
                blk = insts2[i][2]
                one = lambda e: " ".join(e.split()) + " "         # a define is one line
                p.append("`define AMSC_SAMPLE%d %s" % (i, one(pin_expr(blk, "sample"))))
                p.append("`define AMSC_SZ%d %s" % (i, one(pin_expr(blk, "samplez"))))
                p.append("`define AMSC_LIFT%d %s" % (i, one(pin_expr(blk, "lift"))))
            p.append("`define AMSC_EN2 %s\\%s_adc_en " % (TB, GL_W2))
            p.append("`define AMSC_VALID2 %s\\%s_adc_raw_valid " % (TB, GL_W2))
            bits2 = ", ".join("%s\\%s_adc_result[%d] " % (TB, GL_W2, b) for b in range(15, -1, -1))
            p.append("`define AMSC_RESULT2 {%s}" % bits2)
    with open(os.path.join(a.out, "ams_chip_paths.vh"), "w") as f:
        f.write("// written by ams_chip_prep.py (%s)\n" % a.mode + "\n".join(p) + "\n")


# ---------------------------------------------------------------------------------------------- RTL copy
ASSIGNS = [("pad_adc_vinp[1]", "analog_io[12]"), ("pad_adc_vinn[1]", "analog_io[13]"),
           ("pad_adc_vinp[0]", "analog_io[16]"), ("pad_adc_vinn[0]", "analog_io[17]")]


def write_rtl_copy(a):
    src = os.path.join(a.of_dir, "rtl/openframe_project_wrapper.v")
    t = open(src).read()
    for k, (lhs, rhs) in enumerate(ASSIGNS):
        pat = r"^assign %s = %s;" % (re.escape(lhs), re.escape(rhs))
        n = len(re.findall(pat, t, re.M))
        if n != 1:
            die("the wrapper has %d lines 'assign %s = %s;'" % (n, lhs, rhs))
        t = re.sub(pat, "of_ams_chip_alias u_ams_alias%d (.a(%s), .b(%s));   // ams_chip_prep.py: was assign" % (k, lhs, rhs), t, flags=re.M)
    marker = "endmodule"
    i = t.rindex(marker)
    t = t[:i] + "initial $display(\"AMSC RTLCOPY the wrapper's analog pads joined by of_ams_chip_alias (4)\");\n" + t[i:]
    with open(os.path.join(a.out, "openframe_project_wrapper.v"), "w") as f:
        f.write("// written by ams_chip_prep.py from %s: the four analog assigns replaced by 0-V aliases\n" % "rtl/openframe_project_wrapper.v")
        f.write(t)


# ---------------------------------------------------------------------------------------------- scenarios
# Each input k: 0 VINP pair 0 (pad 16), 1 VINN pair 0 (pad 17), 2 VINP pair 1 (pad 12), 3 VINN pair 1 (pad 13).
# A network: dict(emf=V, r=source ohm, rt=top ohm to the reference pin, rb=bottom ohm to ground, a1=ohm, a9=ohm)
R_A1, R_A9 = 1.0e3, 10.0e3          # BOARD.md A1 (section 3: "sensor -> 1 kohm -> VINP"), A9


def net(emf=0.9, r=None, rt=None, rb=None, a1=None, a9=None):
    return dict(emf=emf, r=r, rt=rt, rb=rb, a1=a1, a9=a9)


def diff_driver(d, cm=0.9):
    """section 3, 'all 256 codes': an op-amp per pair, VINP = cm + d/2, VINN = cm - d/2, each output through
    about 100 ohm into the pin's 100 nF"""
    return net(cm + d / 2.0, r=100.0), net(cm - d / 2.0, r=100.0)


def bias(v=1.20):
    """A5: VINN from the 1.8 V rail, 100 k / 200 k (1.20 V) or 100 k / 357 k (1.40 V); 100 nF at the pin"""
    rt, rb = (100e3, 200e3) if abs(v - 1.20) < 1e-6 else (100e3, 357e3)
    vth = 1.8 * rb / (rt + rb)
    return net(vth, r=rt * rb / (rt + rb))


def single(v, rs):
    """a single-ended sensor: an EMF behind its own resistance, then A1 (1 kohm, clamps) and A9 (10 kohm)"""
    return net(v, r=rs, a1=R_A1, a9=R_A9)


def divider(rtop, rbot):
    """section 3, a resistive sensor: a divider from the reference node (ratiometric), then A1 and A9"""
    return net(0.0, rt=rtop, rb=rbot, a1=R_A1, a9=R_A9)


def tau(n):
    """the input's settling time constant with its 100 nF (A2): the source's Thevenin resistance + A1 + A9"""
    gs = sum(1.0 / r for r in (n["r"], n["rt"], n["rb"]) if r)
    return ((1.0 / gs if gs else 1e12) + (n["a1"] or 0.0) + (n["a9"] or 0.0) + 150.0) * 100e-9


def assign(k, n):
    g = lambda r: "0.0" if r is None else "%.9g" % (1.0 / r)
    out = ['    $display("AMSC TAU input %d tau_s %.6g");' % (k, tau(n)),
           "    eb[%d] = %.6f; es[%d] = 0.0; et0[%d] = 0.0; er[%d] = 0; lopen[%d] = 0; sa[%d] = 0.0; sf[%d] = 1.0; st0[%d] = 0.0;"
           % (k, n["emf"], k, k, k, k, k, k, k),
           "    ge[%d] = %s; gt[%d] = %s; gb[%d] = %s;" % (k, g(n["r"]), k, g(n["rt"]), k, g(n["rb"])),
           "    ga1[%d] = %s; ga9[%d] = %s;" % (k, g(n["a1"]) if n["a1"] else "1.0e3", k, g(n["a9"]) if n["a9"] else "1.0e3")]
    return out


SCN = {}


def scenario(name):
    def deco(f):
        SCN[name] = f
        return f
    return deco


@scenario("plumb")
def scn_plumb(first=1):
    """A: a differential driver on each pair (CM 0.9 V), pair 0 at +0.50 V and pair 1 at -0.70 V; half a period
    after the first polled sample pair 0 steps to -0.30 V and pair 1 to +0.20 V"""
    p0 = diff_driver(+0.50)
    p1 = diff_driver(-0.70)
    init = ['    sname0 = "differential driver (section 3), CM 0.9 V, +0.50 V, then -0.30 V";',
            '    sname1 = "differential driver (section 3), CM 0.9 V, -0.70 V, then +0.20 V";']
    for k, n in enumerate(p0 + p1):
        init += assign(k, n)
    ev = ["    wait (n_en >= %d); #%d;" % (first, HALF),
          "    eb[0] = 0.9 - 0.15; eb[1] = 0.9 + 0.15; eb[2] = 0.9 + 0.10; eb[3] = 0.9 - 0.10;",
          '    $display("AMSC SEG t=%0.1f pair 0 -> -0.30 V, pair 1 -> +0.20 V", $realtime);']
    return init, ev


# the polled samples: with the calibrating program (of_ams_chip_logger and its variants) the state machine's
# first two starts are the calibration and the zero; the first polled sample is start 3. With
# of_ams_chip_plumb (no calibration) it is start 1. --first gives it.
HALF = 7500000           # ns: half the program's sampling period (15 RTC seconds of 1 ms)


def ramp_ev(k, v0, v1, dur_s, n_start):
    return ["    wait (n_en >= %d);" % n_start,
            "    et0[%d] = $realtime * 1.0e-9; es[%d] = %.6g; er[%d] = 1;" % (k, k, (v1 - v0) / dur_s, k),
            '    $display("AMSC SEG t=%%0.1f input %d ramp %.3f V -> %.3f V over %.0f ms", $realtime);' % (k, v0, v1, dur_s * 1e3),
            "    #%d;" % int(dur_s * 1e9),
            "    er[%d] = 0; eb[%d] = %.6f;" % (k, k, v1),
            '    $display("AMSC SEG t=%%0.1f input %d ramp ends at %.3f V", $realtime);' % (k, v1)]


@scenario("uc1")
def scn_uc1(first=3):
    """C, the main use case: pair 0 a single-ended sensor of 10 kohm source (A1, A9, 100 nF) that MOVES, a slow
    ramp 0.75 -> 0.95 V over 90 ms from the first polled sample (codes 96 -> 110); pair 1 a resistive sensor, a
    divider 20 k / 20 k from the reference pin (ratiometric, 10 kohm source), whose lower resistor STEPS to 12 k
    half a period after the third polled sample (codes 106.7 -> 90.7); both VINN at 1.20 V (A5: 100 k / 200 k)"""
    p0, n0 = single(0.75, 10e3), bias(1.20)
    p1, n1 = divider(20e3, 20e3), bias(1.20)
    init = ['    sname0 = "single-ended 10 kohm source, ramp 0.75 -> 0.95 V; VINN 1.20 V bias (A5)";',
            '    sname1 = "resistive divider 20 k / 20 k from the reference pin, lower one steps to 12 k; VINN 1.20 V bias";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    ev = ["  fork", "  begin"] + ramp_ev(0, 0.75, 0.95, 0.090, first) + ["  end", "  begin",
          "    wait (n_en >= %d); #%d;" % (first + 2, HALF),
          "    gb[2] = %.9g;" % (1.0 / 12e3),
          '    $display("AMSC SEG t=%0.1f input 2 divider\'s lower resistor 20 k -> 12 k", $realtime);',
          "  end", "  join"]
    return init, ev


@scenario("golden")
def scn_golden(first=3):
    """C, the golden run's board: pair 0 a single-ended 10 kohm sensor that MOVES (a ramp 0.75 -> 0.95 V over 60 ms
    from the first polled sample); pair 1 first a resistive divider 20 k / 20 k from the reference pin
    (ratiometric, 10 kohm), then, half a period after the second polled sample, a 3.3 V sensor at 2.80 V through
    a 10 k / 10 k divider (section 3: 1.40 V behind 5 kohm); both VINN at 1.20 V (A5)"""
    p0, n0 = single(0.75, 10e3), bias(1.20)
    p1, n1 = divider(20e3, 20e3), bias(1.20)
    init = ['    sname0 = "single-ended 10 kohm source, ramp 0.75 -> 0.95 V; VINN 1.20 V bias (A5)";',
            '    sname1 = "divider 20 k / 20 k from the reference pin, then a 3.3 V sensor at 2.80 V halved by 10 k / 10 k; VINN 1.20 V";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    ev = ["  fork", "  begin"] + ramp_ev(0, 0.75, 0.95, 0.060, first) + ["  end", "  begin",
          "    wait (n_en >= %d); #%d;" % (first + 1, HALF),
          "    eb[2] = 1.40; ge[2] = %.9g; gt[2] = 0.0; gb[2] = 0.0;" % (1.0 / 5e3),
          '    $display("AMSC SEG t=%0.1f input 2 now a 3.3 V sensor at 2.80 V through 10 k / 10 k: 1.40 V behind 5 kohm", $realtime);',
          '    $display("AMSC TAU input 2 tau_s %.6g");' % ((5e3 + 1e3 + 10e3 + 150.0) * 100e-9),
          "  end", "  join"]
    return init, ev


@scenario("window")
def scn_window(first=1):
    """the short window with delays (of_ams_chip_window): pair 0 a single-ended 10 kohm sensor at 0.75 V against VINN
    1.20 V (its zero switch closed for converter 1's calibration and zero), pair 1 a differential driver (section 3)
    at +0.35 V, CM 0.9 V (code 152.9 on converter 2)"""
    p0, n0 = single(0.75, 10e3), bias(1.20)
    p1, n1 = diff_driver(+0.35)
    init = ['    sname0 = "single-ended 10 kohm source at 0.75 V; VINN 1.20 V bias (A5); the zero switch for converter 1";',
            '    sname1 = "differential driver (section 3), CM 0.9 V, +0.35 V";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    return init, []


@scenario("uc1open")
def scn_uc1open(first=3):
    """D, an open line: uc1, and pair 0's sensor line opens at the first polled sample (the pin floats behind its
    100 nF, 10 kohm and the clamps; the sensor goes on ramping)"""
    init, ev = scn_uc1(first)
    ev = ev[:2] + ["    wait (n_en >= %d); lopen[0] = 1;" % first,
                   '    $display("AMSC SEG t=%0.1f input 0 sensor line OPEN", $realtime);'] + ev[2:]
    return init, ev


@scenario("uc2")
def scn_uc2(first=3):
    """C, high-impedance sensors on the same network: pair 0 a 100 kohm source at 1.50 V (code 149.3), pair 1 a
    1 Mohm source at 0.60 V (code 85.3); A1, A9, 100 nF; both VINN at 1.20 V (A5). A2 asks the samples spaced
    by several times R x 100 nF: 10 ms and 101 ms a time constant"""
    p0, n0 = single(1.50, 100e3), bias(1.20)
    p1, n1 = single(0.60, 1e6), bias(1.20)
    init = ['    sname0 = "single-ended 100 kohm source at 1.50 V; VINN 1.20 V bias (A5)";',
            '    sname1 = "single-ended 1 Mohm source at 0.60 V; VINN 1.20 V bias (A5)";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    return init, []


@scenario("ends")
def scn_ends(first=1):
    """C, a sensor at each end of the range: differential drivers (section 3, CM 0.9 V) at +1.75 V on pair 0
    (code 252.4) and -1.75 V on pair 1 (code 3.6)"""
    p0, n0 = diff_driver(+1.75)
    p1, n1 = diff_driver(-1.75)
    init = ['    sname0 = "differential driver (section 3), CM 0.9 V, +1.75 V";',
            '    sname1 = "differential driver (section 3), CM 0.9 V, -1.75 V";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    return init, []


@scenario("lowcm")
def scn_lowcm(first=3):
    """C, single-ended near both ends of the range, VINN at 1.40 V (A5: 100 k / 357 k) with adc_clkdiv 8 (the floor
    with mismatch margin, 0.683 V at the reset clock, macro-r2 9 Dec): pair 0 a 10 kohm source at 0.05 V (CM
    0.725 V, code 32.0), pair 1 a 10 kohm source at 1.75 V (code 152.9)"""
    p0, n0 = single(0.05, 10e3), bias(1.40)
    p1, n1 = single(1.75, 10e3), bias(1.40)
    init = ['    sname0 = "single-ended 10 kohm source at 0.05 V; VINN 1.40 V bias (A5)";',
            '    sname1 = "single-ended 10 kohm source at 1.75 V; VINN 1.40 V bias (A5)";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    return init, []


@scenario("drvzero")
def scn_drvzero(first=3):
    """C, section 3's differential driver WITH A7's zero switch (section 3: every circuit has one): pair 0 a driver
    at +0.35 V, pair 1 a single-ended 10 kohm source at 0.90 V against VINN 1.20 V (the working case beside it)"""
    p0, n0 = diff_driver(+0.35)
    p1, n1 = single(0.90, 10e3), bias(1.20)
    init = ['    sname0 = "differential driver (section 3), CM 0.9 V, +0.35 V, with the zero switch (A7)";',
            '    sname1 = "single-ended 10 kohm source at 0.90 V; VINN 1.20 V bias (A5)";']
    for k, n in enumerate((p0, n0, p1, n1)):
        init += assign(k, n)
    return init, []


CAMPAIGN = r"""
  // ---- the campaign (part G): the program's phase on P0[5:2]; the stepped phases move after each trigger's
  // first conversion (the first valid after adc_en rises)
  integer cph, ck, cseed, cnstep;
  real    cd, ccm, cu, clo, chi;
  reg     cfirst;
  task drv (input integer q, input real d, input real cm);   // section 3's differential driver on pair q
    begin
      eb[2*q] = cm + d / 2.0; eb[2*q+1] = cm - d / 2.0;
      ge[2*q] = 0.01; ge[2*q+1] = 0.01; gt[2*q] = 0.0; gt[2*q+1] = 0.0; gb[2*q] = 0.0; gb[2*q+1] = 0.0;
      ga1[2*q] = 1.0e3; ga1[2*q+1] = 1.0e3; ga9[2*q] = 1.0e3; ga9[2*q+1] = 1.0e3;
      sa[2*q] = 0.0; sa[2*q+1] = 0.0; lopen[2*q] = 0; lopen[2*q+1] = 0;
    end
  endtask
  task sen (input integer k, input real v, input real rs);   // a single-ended source behind A1 and A9
    begin
      eb[k] = v; ge[k] = 1.0 / rs; gt[k] = 0.0; gb[k] = 0.0; ga1[k] = 1.0e-3; ga9[k] = 1.0e-4; sa[k] = 0.0; lopen[k] = 0;
    end
  endtask
  task bia (input integer k, input real v);                  // A5's bias, 100 k / 200 k (1.20 V)
    begin
      eb[k] = v; ge[k] = 1.0 / 66666.7; gt[k] = 0.0; gb[k] = 0.0; ga1[k] = 1.0e3; ga9[k] = 1.0e3; sa[k] = 0.0; lopen[k] = 0;
    end
  endtask
  task div (input integer k, input real rt, input real rb);  // a resistive divider from the reference pin, A1, A9
    begin
      eb[k] = 0.0; ge[k] = 0.0; gt[k] = 1.0 / rt; gb[k] = 1.0 / rb; ga1[k] = 1.0e-3; ga9[k] = 1.0e-4; sa[k] = 0.0; lopen[k] = 0;
    end
  endtask
  function real urand (input integer dummy);                  // [0, 1) from the seeded generator
    begin urand = ($random(cseed) & 32'h7fffffff) / 2147483648.0; end
  endfunction
  task rpair (input integer q);                               // a random point inside the documented ranges
    begin
      cd  = -1.2 + 2.4 * urand(0);
      clo = (cd < 0 ? -cd : cd) / 2.0 + 0.02; if (clo < 0.70) clo = 0.70;
      chi = 1.78 - (cd < 0 ? -cd : cd) / 2.0;  if (chi > 1.30) chi = 1.30;
      ccm = clo + (chi - clo) * urand(0);
      drv(q, cd, ccm);
    end
  endtask
  task cstep;                                                 // after a trigger's first conversion
    begin
      ck = ck + 1; cnstep = cnstep + 1;
      if (cph == 1) begin cd = -1.75 + 3.5 * ck / (%(K)d - 1.0); drv(0, cd, 0.9); drv(1, -cd, 0.9); end
      if (cph == 2) begin rpair(0); rpair(1); end
      if (cph == 4) begin cd = -1.5 + 0.2 * ck; if (cd > 1.5) cd = cd - 3.0; drv(0, cd, 0.9); end
      if (cph == 9) begin drv(0, 0.3 - 0.05 * ck, 0.9); drv(1, -0.4 + 0.07 * ck, 0.9); end
    end
  endtask
  task centry;                                                // the sensors of a phase
    begin
      ck = 0;
      case (cph)
        0: begin drv(0, 0.5, 0.9); drv(1, -0.7, 0.9); end
        1: begin drv(0, -1.75, 0.9); drv(1, 1.75, 0.9); end
        2: begin rpair(0); rpair(1); end
        3: begin drv(0, 0.0, 0.9); drv(1, 0.0, 0.9);
                 sa[0] = 0.8; sa[1] = -0.8; sf[0] = %(F0)s; sf[1] = %(F0)s; st0[0] = $realtime * 1.0e-9; st0[1] = st0[0];
                 sa[2] = 0.6; sa[3] = -0.6; sf[2] = %(F1)s; sf[3] = %(F1)s; st0[2] = st0[0]; st0[3] = st0[0]; end
        4: begin drv(0, -1.5, 0.9); div(2, 20.0e3, 20.0e3); bia(3, 1.2); end
        5: begin sen(2, 0.8978, 1.0e6); end
        6: begin drv(0, 0.175, 0.9); sen(2, 0.90117, 1.0e4); bia(3, 1.2); end
        7: begin drv(0, 0.5, 0.9); drv(1, -0.7, 0.9); end
        8: begin sen(0, 0.75, 1.0e4); bia(1, 1.2); sen(2, 0.95, 1.0e4); bia(3, 1.2); end
        9: begin drv(0, 0.3, 0.9); drv(1, -0.4, 0.9); end
      endcase
      $display("AMSC SEG t=%%0.1f campaign phase %%0d", $realtime, cph);
    end
  endtask
  initial begin
    cph = 0; ck = 0; cnstep = 0; cfirst = 1'b0; cseed = %(SEED)d;
    vrail = 1.8; vrefsrc_v = %(VREF)s; gref = %(GREF)s; gtie[0] = 0.0; gtie[1] = 0.0; zstuck0 = %(ZS)d; zstuck1 = %(ZS)d;
    for (k = 0; k < 4; k = k + 1) begin es[k] = 0.0; et0[k] = 0.0; er[k] = 0; sf[k] = 1.0; st0[k] = 0.0; end
    sname0 = "campaign: by phase (drivers, staircase, random, sine, a moving driver, 10 k / 1 M / single-ended)";
    sname1 = "campaign: by phase (drivers, staircase, random, sine, ratiometric divider, 1 Mohm, bias)";
    centry;
    $display("AMSC SCN campaign seed %%0d K %(K)d sine %(F0)s Hz / %(F1)s Hz vref %(VREF)s", cseed);
    $display("AMSC TAU input 0 tau_s 1.0e-5");
    $display("AMSC TAU input 1 tau_s 1.0e-5");
    $display("AMSC TAU input 2 tau_s 1.0e-5");
    $display("AMSC TAU input 3 tau_s 1.0e-5");
  end
  always @(phase) begin
    #1;
    if (phase !== 4'bxxxx && phase != cph) begin cph = phase; centry; end
  end
  always @(posedge `AMSC_EN) cfirst = 1'b1;
  always @(posedge `AMSC_VALID) if (cfirst) begin cfirst = 1'b0; #500; cstep; end
"""


def write_campaign(a):
    with open(os.path.join(a.out, "ams_chip_scn.vh"), "w") as f:
        f.write("// written by ams_chip_prep.py: scenario campaign (part G); seed %d\n" % a.seed)
        f.write(CAMPAIGN % dict(K=a.k, F0=a.f0, F1=a.f1, SEED=a.seed, VREF=a.vref,
                                GREF="0.0" if a.vref_absent else "1.0 / RREF", ZS=a.zstuck))


def divbias(rtop, rbot, v=1.8):
    """a bias from the 1.8 V rail by a divider (Thevenin), 100 nF at the pin (A5's form)"""
    return net(v * rbot / (rtop + rbot), r=rtop * rbot / (rtop + rbot))


def ref2_init(a):
    return ["    vrefsrc2_v = %s; gref2 = %s;" % (a.vref, "0.0" if a.vref_absent else "1.0 / RREF")]


@scenario("plumb6")
def scn_plumb6(first=1):
    """E, plumbing on six converters: plumb's two pairs; pair 2 (pads 22/23, converter 4) a differential driver at
    +0.30 V and pair 3 (pads 10/11, converter 5) at -0.40 V (CM 0.9 V), stepping to -0.20 / +0.50 V with the others"""
    init, ev = scn_plumb(first)
    init2 = ['    $display("AMSC BOARD pair 2 (pads 22/23): differential driver, CM 0.9 V, +0.30 V, then -0.20 V");',
             '    $display("AMSC BOARD pair 3 (pads 10/11): differential driver, CM 0.9 V, -0.40 V, then +0.50 V");']
    for k, n in zip((4, 5, 6, 7), diff_driver(+0.30) + diff_driver(-0.40)):
        init2 += assign(k, n)
    ev = ev[:-1] + ["    eb[4] = 0.9 - 0.10; eb[5] = 0.9 + 0.10; eb[6] = 0.9 + 0.25; eb[7] = 0.9 - 0.25;"] + ev[-1:]
    return init, ev, init2


@scenario("golden6")
def scn_golden6(first=3):
    """E, the golden run's board on the newer design: pairs 0 and 1 as 'golden' (build 7's); pair 2 (pads 22/23,
    converter 4, lift 1x) a sensor near ground, 0.10 V behind 10 kohm (A1, A9, 100 nF) against VINN at ground (A5 on
    a lifted converter: no bias needed); pair 3 (pads 10/11, converter 5, lift 01) a sensor at 0.05 V behind 10 kohm
    against VINN at 0.40 V (a divider 100 k / 28.6 k from the 1.8 V rail, 100 nF)"""
    init, ev = scn_golden(first)
    init2 = ['    $display("AMSC BOARD pair 2 (pads 22/23): 10 kohm sensor at 0.10 V against VINN at ground (converter 4, lift 1x)");',
             '    $display("AMSC BOARD pair 3 (pads 10/11): 10 kohm sensor at 0.05 V against VINN 0.40 V (converter 5, lift 01)");']
    for k, n in zip((4, 5, 6, 7), (single(0.10, 10e3), net(0.0, r=100.0), single(0.05, 10e3), divbias(100e3, 28.6e3))):
        init2 += assign(k, n)
    return init, ev, init2


def write_scn(a):
    if a.scn == "campaign":
        return write_campaign(a)
    if a.scn not in SCN:
        die("no scenario %s (have %s)" % (a.scn, ", ".join(sorted(SCN))))
    r = SCN[a.scn]() if a.first is None else SCN[a.scn](a.first)
    init, ev = r[0], r[1]
    if getattr(a, "adc2", False):
        init2 = r[2] if len(r) > 2 else (['    $display("AMSC BOARD pairs 2 and 3: differential drivers +0.30 V / -0.40 V (the scenario names none)");']
                                          + sum((assign(k, n) for k, n in zip((4, 5, 6, 7), diff_driver(+0.30) + diff_driver(-0.40))), []))
        init = init + init2 + ref2_init(a)
    common = ["    vrail = 1.8; vrefsrc_v = %s; gref = %s;" % (a.vref, "0.0" if a.vref_absent else "1.0 / RREF"),
              "    gtie[0] = 0.0; gtie[1] = 0.0; zstuck0 = %d; zstuck1 = %d;" % (a.zstuck, a.zstuck)]
    with open(os.path.join(a.out, "ams_chip_scn.vh"), "w") as f:
        f.write("// written by ams_chip_prep.py: scenario %s\n// %s\n" % (a.scn, SCN[a.scn].__doc__.replace("\n", "\n// ")))
        f.write("  initial begin\n" + "\n".join(common + init) + "\n")
        f.write('    $display("AMSC SCN %s vref %s%s%s");\n' % (a.scn, a.vref, " ABSENT" if a.vref_absent else "",
                                                                  " ZSW-STUCK-OPEN" if a.zstuck else ""))
        f.write("  end\n  initial begin\n" + "\n".join(ev) + "\n  end\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out")
    ap.add_argument("--mode", choices=["rtl", "gl"])
    ap.add_argument("--net")
    ap.add_argument("--macros", default="sch")
    ap.add_argument("--corner", default="tt", choices=sorted(CORNERS))
    ap.add_argument("--temp", default="27")
    ap.add_argument("--stop", default="2.0")
    ap.add_argument("--errpreset", default="conservative")
    ap.add_argument("--reltol", default="")
    ap.add_argument("--scn", default="plumb")
    ap.add_argument("--vref", default="1.8")
    ap.add_argument("--vref-absent", action="store_true")
    ap.add_argument("--zstuck", type=int, default=0)
    ap.add_argument("--first", type=int, default=None, help="the state machine's start that is the first polled sample")
    ap.add_argument("--zg2", default="sch", choices=["sch", "pex"])
    ap.add_argument("--zg2-pex", default=os.environ.get("AMS_CHIP_ZG2_PEX", ""))
    ap.add_argument("--zg4-pex", default=os.environ.get("AMS_CHIP_ZG4_PEX", ""))
    ap.add_argument("--seed", type=int, default=20261209)
    ap.add_argument("--k", type=int, default=64)
    ap.add_argument("--f0", default="187.5")
    ap.add_argument("--f1", default="312.5")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    if a.list:
        print("%-12s %s" % ("campaign", "G: the sample campaign, its sensors set by the program's phase (P0[5:2])"))
        for k in sorted(SCN):
            print("%-12s %s" % (k, " ".join(SCN[k].__doc__.split())))
        return 0
    if not a.out or not a.mode:
        die("--out and --mode")
    here = os.path.dirname(os.path.abspath(__file__))
    a.of_dir = os.path.dirname(here)
    a.ams_dir = os.path.join(os.path.dirname(os.path.dirname(a.of_dir)), "agriculture_soc_main", "AMS")
    a.pex_dir = os.environ.get("AMS_CHIP_PEX_DIR", "")
    kinds = a.macros.split(",")
    if len(kinds) == 1:
        kinds = kinds * 4
    if len(kinds) != 4 or any(k not in ("sch", "pex") for k in kinds):
        die("--macros: sch, pex, or four of them")
    if "pex" in kinds and not os.path.isdir(a.pex_dir):
        die("pex asked for and AMS_CHIP_PEX_DIR is not a directory")
    os.makedirs(a.out, exist_ok=True)
    if a.mode == "rtl":
        if any(k != kinds[0] for k in kinds):
            die("RTL: one kind for all converters")
        cells = {i: ("sar_macro_hv" if i % 2 else "sar_macro") for i in range(4)}
        write_amsd(a, kinds, cells)
        write_paths(a)
        write_rtl_copy(a)
    else:
        npath = os.path.join(a.net, "openframe_project_wrapper.sim.v")
        text, insts, cells, rename = gl_paths(npath, kinds)
        if rename:
            die("mixed netlists within one cell kind: not written yet (%s)" % rename)
        insts2 = gl_paths2(text)
        a.cells2 = sorted(set(v[0] for v in insts2.values())) if insts2 else []
        a.pex2 = {"sar_macro_zg2": a.zg2_pex, "sar_macro_zg4": a.zg4_pex}
        for i in range(4):
            print("ams_chip_prep: converter %d: %s (%s)" % (i, cells[i], kinds[i]))
        for i in sorted(insts2 or {}):
            print("ams_chip_prep: converter %d (second peripheral): %s (%s)" % (i, insts2[i][0], a.zg2))
        write_amsd(a, kinds, cells)
        write_paths(a, insts, insts2)
        write_glitch(a, text, insts, insts2)
        a.adc2 = bool(insts2)
    write_scn(a)
    print("ams_chip_prep: %s, macros %s, corner %s %s C, scenario %s -> %s" % (a.mode, ",".join(kinds), a.corner, a.temp, a.scn, a.out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
