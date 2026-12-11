#!/usr/bin/env python3
"""timing_violation_judge.py <flat sim netlist (.sim.v)> <simulator log (plain or .gz)> [<scope prefix>]

The verdict on the timing checks of a gate-level run with delays (run_gl_sim.sh ... sdf). The run uses
-nonotifier, so a violated check prints a warning and corrupts nothing: without this judgement a hold or set-up
failure would pass the run. Every "Timing violation" block of the log is classified by the checked pin of the
cell its Scope line names (the scope prefix, default "u_openframe.", is the netlist's instance in the bench):

  ASYNC  the checked pin (D, SCD, SCE, RESET_B, SET_B, ...: of the check's two pins the one that is not the
         clock) is fed, through buffers, inverters and delay cells and at most ONE other COMBINATIONAL gate, ONLY
         by input ports of the netlist's top module (gpio_in[*], porb_l, resetb_l, ...): the first stage of a
         synchroniser on an asynchronous pad or reset. Allowed: its input is asynchronous by design.
  OTHER  anything else: a pin fed by a flop, by logic, by a macro's output, a check inside a memory block's gate
         netlist (its scope is not a cell of the flat netlist), a check that cannot be parsed or has no single
         data pin. A real violation: the run FAILS.

Prints classes and counts only (the check, the pin, the cell type and, for ASYNC, the port names). An instance
name is printed only when it lies in our own logic (the sensing wrapper outside its licensed RTC, or the wrapper's
top level outside the nanosoc system); never one from inside a module that is not ours.
Exit 0 iff OTHER == 0 (also when the log has no violation at all); 2 on a missing file.
"""
import collections
import gzip
import re
import sys

if len(sys.argv) < 3:
    sys.exit(__doc__)
netf, logf = sys.argv[1], sys.argv[2]
prefix = sys.argv[3] if len(sys.argv) > 3 else "u_openframe."
try:
    net = open(netf, errors="replace").read()
    txt = (gzip.open(logf, "rt", errors="replace") if logf.endswith(".gz") else open(logf, errors="replace")).read()
except OSError as e:
    print("TIMING_JUDGE: cannot read %s" % e)
    sys.exit(2)

# the top module's input ports
top = re.search(r"\bmodule\s+(\w+)\s*\((.*?)\);(.*?)\bendmodule", net, re.S)
if not top:
    print("TIMING_JUDGE: no module in %s" % netf)
    sys.exit(2)
ports = set(re.findall(r"^\s*input\s+(?:wire\s+)?(?:\[[^\]]*\]\s*)?(\w+)\s*;", top.group(3), re.M))
ports |= set(re.findall(r"\binput\s+(?:wire\s+)?(?:\[[^\]]*\]\s*)?(\w+)", top.group(2)))

inst_re = re.compile(r"\n\s*(sky130_\w+|\w+)\s+(\\\S+|\w+)\s*\((.*?)\);", re.S)
pin_re = re.compile(r"\.(\w+)\s*\(\s*(\\\S+\s|[^()\s]+(?:\[\d+\])?)\s*\)")
OUT = {"X", "Y", "Q", "Q_N", "HI", "LO", "COUT", "SUM", "GCLK"}
drv, inst = {}, {}
for m in inst_re.finditer(net):
    cell, name, body = m.group(1), m.group(2).strip(), m.group(3)
    pins = {p: n.strip() for p, n in pin_re.findall(body)}
    inst[name] = (cell, pins)
    for p, n in pins.items():
        if p in OUT:
            drv[n] = (cell, name, p)
PASS = re.compile(r"__(buf|inv|clkbuf|clkinv|dlygate|dlymetal|clkdlybuf|bufbuf|clkinvlp|probe)")
SEQ = re.compile(r"__(sdf|sedf|edf|df|dlx|dlr|dlclkp|sdlclkp)")
CLKPINS, GATEPINS = {"CLK", "CLK_N"}, {"GATE", "GATE_N"}


def ours(name):
    if "sensor_wrapper" in name and "u_rtc" not in name:
        return True
    return not name.lstrip("\\").startswith("u_nanosoc_chip")


def back(n):
    """Through buffers, inverters and delay cells."""
    seen = 0
    while n in drv and PASS.search(drv[n][0]) and "A" in inst[drv[n][1]][1] and seen < 1000:
        n = inst[drv[n][1]][1]["A"]
        seen += 1
    return n


def is_port(n):
    return n not in drv and re.sub(r"\[\d+\]$", "", n) in ports


res = collections.Counter()
bad = tot = 0
for b in txt.split("Warning!  Timing violation")[1:]:
    b = b[:800]
    tot += 1
    chk = re.search(r"\$(\w+)(?:<(\w+)>)?\(\s*(\w+)\s+(\w+)\s*:[^,]*,\s*(\w+)\s+(\w+)", b)
    sc = re.search(r"Scope: (\S+)", b)
    if not chk or not sc or prefix not in sc.group(1):
        res[("OTHER", "a check not parsed, or outside the netlist")] += 1
        bad += 1
        continue
    kind = chk.group(1) + ("<%s>" % chk.group(2) if chk.group(2) else "")
    cand = [p for p in (chk.group(4), chk.group(6)) if p not in CLKPINS]
    if len(cand) > 1:
        cand = [p for p in cand if p not in GATEPINS]
    if len(cand) != 1:
        res[("OTHER", "%s on %s/%s: no single data pin" % (kind, chk.group(4), chk.group(6)))] += 1
        bad += 1
        continue
    pin = cand[0]
    s = sc.group(1).split(prefix, 1)[1]
    key = s if s.startswith("\\") else "\\" + s
    if key not in inst:
        key = s
    if key not in inst:
        res[("OTHER", "%s on %s: scope not a cell of the netlist (inside a memory block or a model)" % (kind, pin))] += 1
        bad += 1
        continue
    cell, pins = inst[key]
    ct = re.sub(r"^sky130_fd_sc_hd__", "", cell)
    n = pins.get(pin)
    if n is None:
        res[("OTHER", "%s on %s of %s: pin not connected in the netlist" % (kind, pin, ct))] += 1
        bad += 1
        continue
    n = back(n)
    srcs = None
    if is_port(n):
        srcs = [n]
    elif n in drv and not SEQ.search(drv[n][0]):
        ins = [v for k2, v in inst[drv[n][1]][1].items() if k2 not in OUT and not k2.startswith("V")]
        b2 = [back(v) for v in ins]
        if b2 and all(is_port(v) for v in b2):
            srcs = sorted(set(b2))
    who = key if ours(key) else "(not our module)"
    if srcs is not None:
        res[("ASYNC", "%s on %s of %s, from ports %s" % (kind, pin, ct, " ".join(srcs)))] += 1
    else:
        res[("OTHER", "%s on %s of %s %s" % (kind, pin, ct, who))] += 1
        bad += 1
for (cl, k), v in sorted(res.items()):
    print("TIMING_JUDGE %s %d x %s" % (cl, v, k))
print("TIMING_JUDGE: %d violations, %d at asynchronous first stages, %d elsewhere: %s"
      % (tot, tot - bad, bad, "PASS" if bad == 0 else "FAIL"))
sys.exit(0 if bad == 0 else 1)
