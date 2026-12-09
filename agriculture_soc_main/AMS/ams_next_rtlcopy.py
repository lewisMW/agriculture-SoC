#!/usr/bin/env python3
"""ams_next_rtlcopy.py IN OUT -- the copy of ADC/sar_adc_2nd.v the mixed-signal benches compile.

Xcelium AMS refuses to elaborate the generated sar_adc_2nd.v with converter 1's macro bound to a
SPICE netlist:
  xmelab: *E,FGINNS (sar_adc_2nd.v,564|39): A net that is defined locally within a generate block
  cannot be connected to a port with different discipline or net type via an interface element.
Converter 1's macro is in the block \\g_adc[1], and three of its connections (samplep, samplez, lift)
are nets declared in that block (afe1_samplep, afe1_samplez, afe1_lift); every other connection is a
module-level net. This copy declares three module-level nets (afe1_samplep_m, afe1_samplez_m,
afe1_lift_m) before the block, assigns them from the block's nets, and connects the macro to them:
the same connections, one assign each further. And converter 0's lift pins are connected to the reg
afe0_lift itself, which xmelab refuses on a SPICE port (inout):
  xmelab: *E,CUVRSP (sar_adc_2nd.v,463|28): Illegal connection of variable to inout port of SPICE instance.
so the copy puts a module-level wire afe0_lift_m (= afe0_lift) between them. Nothing else changes; every edit is asserted to occur
exactly once, and the script prints the diff. Plain RTL and synthesis read the generated file itself.
"""
import difflib
import sys

src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
EDITS = [
    ("    generate\n        if (NADC > 1) begin : \\g_adc[1]\n",
     "    // [ams copy, ams_next_rtlcopy.py] converter 1's macro pins from module-level nets (FGINNS)\n"
     "    wire       afe1_samplep_m, afe1_samplez_m;\n"
     "    wire [1:0] afe1_lift_m;\n"
     "    generate\n        if (NADC > 1) begin : \\g_adc[1]\n"),
    ("            assign aux_pend[1] = inst_act[1] & ((afe1_selz ^ afe1_zero) | ~(afe1_selp ^ afe1_zero)\n"
     "                                                 | (afe1_lift != aux[5:4]));\n",
     "            assign aux_pend[1] = inst_act[1] & ((afe1_selz ^ afe1_zero) | ~(afe1_selp ^ afe1_zero)\n"
     "                                                 | (afe1_lift != aux[5:4]));\n"
     "            assign afe1_samplep_m = afe1_samplep;   // [ams copy]\n"
     "            assign afe1_samplez_m = afe1_samplez;   // [ams copy]\n"
     "            assign afe1_lift_m    = afe1_lift;      // [ams copy]\n"),
    ("                .samplep   (afe1_samplep),\n", "                .samplep   (afe1_samplep_m),   // [ams copy]\n"),
    ("                .samplez   (afe1_samplez),\n", "                .samplez   (afe1_samplez_m),   // [ams copy]\n"),
    ("                .lift      (afe1_lift),\n",    "                .lift      (afe1_lift_m),      // [ams copy]\n"),
    # converter 0's lift: a reg on the macro's port; a SPICE port is inout (CUVRSP)
    ("    assign aux_pend[0] = inst_act[0] &",
     "    wire [1:0] afe0_lift_m = afe0_lift;          // [ams copy] (CUVRSP)\n    assign aux_pend[0] = inst_act[0] &"),
    ("        .lift      (afe0_lift),\n", "        .lift      (afe0_lift_m),      // [ams copy]\n"),
]
t = s
for a, b in EDITS:
    n = t.count(a)
    if n != 1:
        sys.exit("ams_next_rtlcopy.py: expected one occurrence, found %d of:\n%s" % (n, a))
    t = t.replace(a, b)
open(dst, "w").write("// [ams copy of %s written by agriculture_soc_main/AMS/ams_next_rtlcopy.py: see its header]\n"
                     % src.split("/")[-1] + t)
d = [l for l in difflib.unified_diff(s.splitlines(), t.splitlines(), lineterm="", n=0)
     if l.startswith(("+", "-")) and not l.startswith(("+++", "---"))]
print("ams_next_rtlcopy.py: %s -> %s, %d lines added, %d removed:" % (
    src.split("/")[-1], dst, sum(l[0] == "+" for l in d), sum(l[0] == "-" for l in d)))
for l in d:
    print("  " + l)
