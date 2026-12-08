#!/usr/bin/env python3
"""ffscan_struct_check.py <flat netlist.v> [--expect on|off] [--rtl <sl_sram_dffram.v>]
                          [--off-chain PATTERN[,PATTERN...]]

Structural check of the flip-flop memories' scan structure (the memory wrapper's
switch OF_HARDEN_FF_SCAN, rtl/sl_sram_dffram.v), text only, on a flat gate netlist
(sim/write_sim_netlist.tcl's <TOP>.sim.v of a routed database, or a flat synthesis
netlist). What is expected comes from --expect, else from the `define line of the
RTL file (--rtl, default ../rtl/sl_sram_dffram.v beside this script).

A flip-flop memory writes through one clock gate per word and byte lane. On scan,
each gate has a test enable (pin SCE of sky130_fd_sc_hd__sdlclkp) that opens it;
a test enable that is not low in mission mode would open every gate, and each
clock edge would then change every word. So with the switch ON this requires:
  F1 every clock gate of a flip-flop memory (instances ...g_cg.u_cg) is a gate WITH
     a test enable, and none of its pins is a constant
  F2 the scan enables of all scan flops that are on a chain come from ONE driver,
     through buffers and inverter pairs only (the chip's scan enable, which the
     configuration block holds at 0 outside scan mode)
  F3 every such gate's SCE comes from that SAME driver, through buffers and
     inverter pairs only: the memories' gates open exactly when the chip's scan
     flops shift, and never otherwise
  F4 every storage flop of a flip-flop memory (...RAM_reg[w][b]) is a scan flop on
     a chain, and its clock comes, through clock buffers and inverter pairs only,
     from the GCLK of a gate of F1: no multiplexer or other gate in a gated clock
and with the switch OFF (the default):
  N1 no clock gate of a flip-flop memory has a test enable
  N2 no storage flop of a flip-flop memory is on a scan chain
The scan flops on no chain (the mode-capture block's self-looped cells) are not
part of F2; --off-chain names what their instance names must contain when given.
Prints one line per check and FFSCAN_STRUCT: PASS or FAIL; exit 0 only on PASS.
A netlist without a flip-flop memory passes with a line saying so.
"""
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scan_membership as sm  # noqa: E402

GATE_TE = re.compile(r"sky130_fd_sc_hd__sdlclkp_\d+$")
GATE_NOTE = re.compile(r"sky130_fd_sc_hd__dlclkp_\d+$")
MEMGATE = re.compile(r"g_cg\.u_cg$")
MEMBIT = re.compile(r"RAM_reg\[(\d+)\]\[(\d+)\]$")
CONST = re.compile(r"^(1'b[01]|1'h[01])$")


def read_netlist(path):
    """{instance: (cell, {pin: net})} of the standard cells of a flat netlist, as
    scan_membership.read_netlist, for a netlist written by Innovus (".A(net)") or by
    Genus (".A (net)")"""
    txt = open(path, errors="replace").read()
    inst = {}
    for m in re.finditer(r"^\s*(sky130_fd_sc_hd__\w+)\s+(\\\S+|\S+)\s*\((.*?)\);", txt, re.M | re.S):
        pins = {p: sm.name(n) for p, n in re.findall(r"\.(\w+)\s*\(\s*([^()]*?)\s*\)", m.group(3))}
        inst[sm.name(m.group(2))] = (m.group(1), pins)
    return inst


def build_pass(inst):
    """net -> (input net, inverts) for every one-input, one-output cell"""
    out = {}
    for i, (cell, pins) in inst.items():
        sig = set(pins) - sm.PG
        if sm.SFF.match(cell):
            continue
        if sig in ({"A", "X"}, {"A", "Y"}):
            out[pins["X" if "X" in sig else "Y"]] = (pins["A"], 1 if sm.INV.match(cell) else 0)
    return out


def root(net, passes):
    """(the net a pin's net comes from through buffers and inverters, inversions mod 2)"""
    par, seen = 0, set()
    while net in passes and net not in seen:
        seen.add(net)
        net, inv = passes[net]
        par ^= inv
    return net, par


def main():
    args, expect, rtl, offchain = sys.argv[1:], None, None, None
    rest, i = [], 0
    while i < len(args):
        if args[i] == "--expect":
            expect = args[i + 1]; i += 2
        elif args[i] == "--rtl":
            rtl = args[i + 1]; i += 2
        elif args[i] == "--off-chain":
            offchain = [x for x in args[i + 1].split(",") if x]; i += 2
        else:
            rest.append(args[i]); i += 1
    if len(rest) != 1:
        sys.exit(__doc__)
    if expect is None:
        rtl = rtl or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "rtl", "sl_sram_dffram.v")
        m = re.search(r"(?m)^\s*`define\s+OF_HARDEN_FF_SCAN\s+(\d+)", open(rtl).read())
        expect = "on" if m and m.group(1) != "0" else "off"
    if expect not in ("on", "off"):
        sys.exit("--expect on|off")
    inst = read_netlist(rest[0])
    gates = {i: v for i, v in inst.items() if MEMGATE.search(i) and (GATE_TE.match(v[0]) or GATE_NOTE.match(v[0]))}
    bits = {i: v for i, v in inst.items() if MEMBIT.search(i)}
    chains = sm.trace(inst)
    on_chain = set()
    for ch in chains:
        on_chain.update(ch)
    print("FFSCAN_STRUCT: OF_HARDEN_FF_SCAN expected %s; flip-flop memories: %d storage flops, %d clock gates; %d scan chains traced (%s flops)"
          % (expect.upper(), len(bits), len(gates), len(chains), " ".join(str(len(c)) for c in chains)))
    if not bits:
        print("FFSCAN_STRUCT: no flip-flop memory in this netlist: nothing to check")
        print("FFSCAN_STRUCT: PASS")
        return 0
    fails = 0

    def verdict(tag, bad, ok_text, what):
        nonlocal fails
        if bad:
            fails += 1
            print("FFSCAN_STRUCT: %s FAIL: %d %s (e.g. %s)" % (tag, len(bad), what, "; ".join(str(b) for b in bad[:2])))
        else:
            print("FFSCAN_STRUCT: %s PASS: %s" % (tag, ok_text))

    with_te = [i for i, (c, _) in gates.items() if GATE_TE.match(c)]
    mem_on = [i for i in bits if i in on_chain]
    if expect == "off":
        verdict("N1", sorted(with_te), "none of the %d clock gates has a test enable" % len(gates), "clock gates of a flip-flop memory have a test enable")
        verdict("N2", sorted(mem_on), "none of the %d storage flops is on a scan chain" % len(bits), "storage flops of a flip-flop memory are on a scan chain")
        print("FFSCAN_STRUCT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
        return 0 if fails == 0 else 1

    passes = build_pass(inst)
    # F1
    bad = sorted(i for i, (c, _) in gates.items() if not GATE_TE.match(c))
    bad += sorted("%s pin %s = %s" % (i, p, n) for i, (c, pins) in gates.items() for p, n in pins.items()
                  if p in ("CLK", "GATE", "SCE") and CONST.match(n))
    bad += sorted("%s has no SCE pin" % i for i in with_te if "SCE" not in gates[i][1])
    verdict("F1", bad, "%d clock gates, all with a test enable, no pin constant" % len(gates),
            "clock gates without a test enable, or with a constant pin")
    # F2: the scan flops on a chain
    roots = {}
    for f in on_chain:
        if f == "<branch>" or f not in inst:
            continue
        r = root(inst[f][1].get("SCE"), passes)
        roots.setdefault(r, []).append(f)
    off = sorted(i for i, (c, _) in inst.items() if sm.SFF.match(c) and i not in on_chain)
    if not roots:
        fails += 1
        print("FFSCAN_STRUCT: F2 FAIL: no scan chain was traced in this netlist (is it flat?)")
        print("FFSCAN_STRUCT: FAIL (%d)" % fails)
        return 1
    if len(roots) == 1:
        (se_root, se_par), = roots.keys()
        verdict("F2", [], "the scan enable of all %d flops on the chains comes from one driver, net %s%s"
                % (len(on_chain), se_root, " (inverted)" if se_par else ""), "")
    else:
        se_root, se_par = max(roots, key=lambda r: len(roots[r]))
        others = ["%d flops from %s%s (e.g. %s)" % (len(v), r[0], " inverted" if r[1] else "", v[0])
                  for r, v in sorted(roots.items(), key=lambda kv: -len(kv[1])) if r != (se_root, se_par)]
        verdict("F2", others, "", "other scan-enable sources on the chains beside %s" % se_root)
    if offchain is not None:
        stray = [f for f in off if not any(p in f for p in offchain)]
        verdict("F2b", stray, "%d scan flops on no chain, all in %s" % (len(off), " ".join(offchain)), "scan flops on no chain outside %s" % " ".join(offchain))
    # F3
    bad = []
    for i in sorted(with_te):
        r = root(gates[i][1].get("SCE"), passes)
        if r != (se_root, se_par):
            bad.append("%s: SCE from %s%s" % (i, r[0], " inverted" if r[1] != se_par else ""))
    verdict("F3", bad, "the test enable of all %d clock gates comes from the same driver as the scan flops' (net %s)"
            % (len(with_te), se_root), "clock gates whose test enable is not the chip's scan enable")
    # F4
    gclk = {pins.get("GCLK"): i for i, (c, pins) in gates.items() if GATE_TE.match(c)}
    bad, per_gate = [], {}
    for i in sorted(bits):
        cell, pins = bits[i]
        if not sm.SFF.match(cell):
            bad.append("%s is a %s, not a scan flop" % (i, cell)); continue
        if i not in on_chain:
            bad.append("%s is on no chain" % i); continue
        net, par = root(pins.get("CLK"), passes)
        if net not in gclk or par:
            bad.append("%s: clock from %s%s, not from a memory clock gate" % (i, net, " inverted" if par else "")); continue
        per_gate[gclk[net]] = per_gate.get(gclk[net], 0) + 1
    idle = sorted(set(gclk.values()) - set(per_gate))
    bad += ["%s clocks no storage flop" % g for g in idle]
    sizes = sorted(set(per_gate.values()))
    verdict("F4", bad, "all %d storage flops are scan flops on a chain, each clocked from a memory clock gate through buffers only (%s flops a gate)"
            % (len(bits), "/".join(str(s) for s in sizes)), "storage flops not on scan or not behind a memory clock gate")
    print("FFSCAN_STRUCT: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
