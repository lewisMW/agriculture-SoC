#!/usr/bin/env python3
"""mk_2nd.py: write the sources of the SECOND sensing peripheral.

The chip can hold a second sensing peripheral beside the first (two more
converters, each on an input pair of its own). It is the first one's logic,
line for line, under other module names, so that nothing of the first has to
change for it:

    ADC/sar_adc.v                     ->  ADC/sar_adc_2nd.v             module sar_adc_2nd
    Wrapper/adc_apb_wrapper_rev1.v    ->  Wrapper/adc_apb_wrapper_2nd.v module adc_apb_wrapper_2nd

Why copies and not parameters of the one module: the macro of converter 0 is an
instance at module level (u_afe). Its cell can follow a parameter only inside a
generate block, and a generate block's name becomes part of the instance name
(<block>.u_afe); the first peripheral's macro would be renamed in the netlist,
or the second's would not be <sar_adc>/u_afe as the constraints and the
physical flow expect. Here the cell is a name in the copy's text.

This script makes the copies: each source is read, a short list of
substitutions is made (every one must match exactly the number of times stated,
or the script stops), and a notice is put at the top. What differs from the
originals is therefore this list and nothing else:

  sar_adc_2nd
    - the module name; at most two converters;
    - the macro of each converter: KINDS below (first peripheral: sar_macro
      for converter 0, sar_macro_hv for converter 1). <kind>_r is the mirrored
      cell, chosen by SAR_ADC_2ND_MIRROR_<i> (the first's SAR_ADC_MIRROR_<i>
      does not act here);
    - converter 1 takes input pair 1, vinp[1]/vinn[1] (first peripheral: pair
      0, shared with converter 0): each converter has a pair of its own;
  adc_apb_wrapper_2nd
    - the module name, and sar_adc_2nd in place of sar_adc;
    - a parameter ADC_INST_EN_RESET, the reset value of adc_inst_en (0x11C).
      Its default, all ones, is the first peripheral's.

Usage (from anywhere):
    mk_2nd.py            write the two copies
    mk_2nd.py --check    write nothing; exit 1 if a copy in the tree is not
                         what this script would write (a source changed and
                         the copy was not made again, or a copy was edited).
                         A step of the peripheral's "make verify" (verif/signoff.py,
                         step second_src; "make check2nd" in Wrapper/)
For the benches of the second peripheral (Wrapper/Makefile), files written into
a build directory, never into the tree:
    mk_2nd.py --sva <assertions.sv> <out>   the assertions' bind statements to
                         the first peripheral's two modules, repeated for the
                         second's (the checker modules stay in <assertions.sv>)
    mk_2nd.py --bench <sens_multi_adc_tb.sv> <out>   that bench with the second
                         peripheral's wrapper as its DUT (and the path to
                         converter 0's macro model: sar_macro_hv holds it as u_core)
    mk_2nd.py --dut <adc_apb_wrapper_2nd.v> <out>   the second's wrapper under the
                         module name the equivalence benches give their second
                         DUT (adc_apb_wrapper_rev1_dut)
"""
import re
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
AGRI = os.path.normpath(os.path.join(HERE, ".."))

# The macro of each converter of the second peripheral (the cell's name).
KINDS = ("sar_macro_hv", "sar_macro_hv")


def notice(src, module, what):
    lines = [
        "// -----------------------------------------------------------------------------",
        "// GENERATED FILE: do not edit. Written by agriculture_soc_main/Wrapper/mk_2nd.py",
        "// from agriculture_soc_main/%s; change that file or the script and run the" % src,
        "// script again (mk_2nd.py --check fails while this copy is stale).",
        "//",
        "// Module %s: the logic of the SECOND sensing peripheral, which is the" % module,
        "// first one's line for line. The text below is the source's; what differs:",
    ]
    for item in what:              # one item: its first line, then its continuation lines
        lines += ["//   - " + item[0]] + ["//     " + more for more in item[1:]]
    lines += [
        "// Everything the text below says of the first peripheral's module holds for",
        "// this one, read with those differences.",
        "// -----------------------------------------------------------------------------",
        "",
    ]
    return "\n".join(lines)


def substitute(text, subs, src):
    for old, new, count in subs:
        n = text.count(old)
        if n != count:
            sys.exit("mk_2nd.py: %s: expected %d of %r, found %d (the source has changed: "
                     "bring this script's list up to date)" % (src, count, old, n))
        text = text.replace(old, new)
    return text


def make_sar_adc():
    src = "ADC/sar_adc.v"
    k0, k1 = KINDS
    subs = [
        # the module
        ("module sar_adc #(\n", "module sar_adc_2nd #(\n", 1),
        ("    parameter NUM_ADC_INSTANCES = 1 // converters, 1..4 (see the header)\n",
         "    parameter NUM_ADC_INSTANCES = 1 // converters, 1 or 2 (second peripheral)\n", 1),
        ("        if (NADC < 1 || NADC > 4) begin : g_bad_num_adc_instances\n",
         "        if (NADC < 1 || NADC > 2) begin : g_bad_num_adc_instances\n", 1),
        ("            NUM_ADC_INSTANCES_must_be_1_to_4 u_error ();\n",
         "            NUM_ADC_INSTANCES_must_be_1_or_2 u_error ();\n", 1),
        # converter 0's macro
        ("`ifdef SAR_ADC_MIRROR_0\n"
         "    sar_macro_r u_afe (\n"
         "`else\n"
         "    sar_macro u_afe (\n"
         "`endif\n",
         "`ifdef SAR_ADC_2ND_MIRROR_0\n"
         "    %s_r u_afe (\n"
         "`else\n"
         "    %s u_afe (\n"
         "`endif\n" % (k0, k0), 1),
        # converter 1's macro, and its own input pair
        ("`ifdef SAR_ADC_MIRROR_1\n"
         "            sar_macro_hv_r u_afe (\n"
         "`else\n"
         "            sar_macro_hv u_afe (\n"
         "`endif\n"
         "`ifdef SAR_ADC_PG\n"
         "                .vdda      (vdda),\n"
         "                .vssa      (vssa),\n"
         "                .vref      (vref),\n"
         "`endif\n"
         "                .vp        (vinp[0]),            // pair 0\n"
         "                .vn        (vinn[0]),\n",
         "`ifdef SAR_ADC_2ND_MIRROR_1\n"
         "            %s_r u_afe (\n"
         "`else\n"
         "            %s u_afe (\n"
         "`endif\n"
         "`ifdef SAR_ADC_PG\n"
         "                .vdda      (vdda),\n"
         "                .vssa      (vssa),\n"
         "                .vref      (vref),\n"
         "`endif\n"
         "                .vp        (vinp[1]),            // pair 1: a pair of its own\n"
         "                .vn        (vinn[1]),\n" % (k1, k1), 1),
    ]
    what = [
        ["the module name; one or two converters (the blocks of converters 2 and 3",
         "below are never built);"],
        ["converter 0's macro is %s, converter 1's %s (the mirrored" % (k0, k1),
         "cells %s_r and %s_r with SAR_ADC_2ND_MIRROR_0 / _1;" % (k0, k1),
         "SAR_ADC_MIRROR_<i> does not act here);"],
        ["converter 1 takes input pair 1 (vinp[1]/vinn[1]), not pair 0: each",
         "converter has an input pair of its own."],
    ]
    with open(os.path.join(AGRI, src)) as f:
        text = f.read()
    return "ADC/sar_adc_2nd.v", notice(src, "sar_adc_2nd", what) + substitute(text, subs, src)


def make_wrapper():
    src = "Wrapper/adc_apb_wrapper_rev1.v"
    subs = [
        ("module adc_apb_wrapper_rev2 #(  // [changed] the module name of today's wrapper\n",
         "module adc_apb_wrapper_2nd #(\n", 1),
        ("    parameter ADC_CLK_DIV_MAX = 255                 // slowest ADC clock (same unit as\n"
         "                                                    // ADC_CLK_DIV) the conversion\n"
         "                                                    // timeout must allow for\n",
         "    parameter ADC_CLK_DIV_MAX = 255,                // slowest ADC clock (same unit as\n"
         "                                                    // ADC_CLK_DIV) the conversion\n"
         "                                                    // timeout must allow for\n"
         "    parameter [3:0] ADC_INST_EN_RESET = 4'b1111     // adc_inst_en (0x11C) at reset, bit i\n"
         "                                                    // for ADC instance i (default: all\n"
         "                                                    // enabled, as the first peripheral)\n", 1),
        ("        if (!PRESETn) adc_inst_en_reg <= {NUM_ADC_INSTANCES{1'b1}};\n",
         "        if (!PRESETn) adc_inst_en_reg <= ADC_INST_EN_RESET[NUM_ADC_INSTANCES-1:0];\n", 1),
        ("    sar_adc #(\n", "    sar_adc_2nd #(\n", 1),
    ]
    what = [
        ["the module name, and its ADC is sar_adc_2nd (ADC/sar_adc_2nd.v): one or two",
         "converters, each on an input pair of its own, ADC_VINP[i]/ADC_VINN[i]",
         "for converter i;"],
        ["the parameter ADC_INST_EN_RESET: the reset value of adc_inst_en (0x11C).",
         "Its default, all ones, is the first peripheral's reset value;"],
        ["(with SAR_AMS defined the shim below still holds the first peripheral's",
         "sar_adc: the mixed-signal flow is not set up for this module.)"],
    ]
    with open(os.path.join(AGRI, src)) as f:
        text = f.read()
    return "Wrapper/adc_apb_wrapper_2nd.v", notice(src, "adc_apb_wrapper_2nd", what) + substitute(text, subs, src)


def bench_files():
    """The --sva, --bench and --dut modes (see the usage)."""
    mode, src, dst = sys.argv[1:4]
    with open(src) as f:
        text = f.read()
    if mode == "--sva":
        binds = re.findall(r"^bind (adc_apb_wrapper_rev2|sar_adc) (.*?)\);\n", text, re.M | re.S)
        names = [b[0] for b in binds]
        if names.count("adc_apb_wrapper_rev2") != 2 or names.count("sar_adc") != 2:
            sys.exit("mk_2nd.py --sva: %s does not hold the four binds expected (found %s)" % (src, names))
        new = {"adc_apb_wrapper_rev2": "adc_apb_wrapper_2nd", "sar_adc": "sar_adc_2nd"}
        out = ("// written by mk_2nd.py --sva from %s: its binds to the first sensing\n"
               "// peripheral's two modules, for the second's\n" % os.path.basename(src))
        out += "".join("bind %s %s);\n" % (new[m], body) for m, body in binds)
    elif mode == "--bench":
        out = substitute(text, [
            ("adc_apb_wrapper_rev2 #(", "adc_apb_wrapper_2nd #(", 1),
            ("uut.u_adc.u_afe.mode", "uut.u_adc.u_afe.u_core.mode", 1),
            ("uut.u_adc.u_afe.vdc", "uut.u_adc.u_afe.u_core.vdc", 2),
        ], src)
    elif mode == "--dut":
        out = substitute(text, [("module adc_apb_wrapper_2nd #(\n", "module adc_apb_wrapper_rev1_dut #(\n", 1)], src)
    else:
        sys.exit(__doc__)
    with open(dst, "w") as f:
        f.write(out)


def main():
    if len(sys.argv) == 4 and sys.argv[1] in ("--sva", "--bench", "--dut"):
        bench_files()
        return
    check = sys.argv[1:] == ["--check"]
    if sys.argv[1:] and not check:
        sys.exit(__doc__)
    stale = 0
    for name, text in (make_sar_adc(), make_wrapper()):
        path = os.path.join(AGRI, name)
        if check:
            try:
                with open(path) as f:
                    have = f.read()
            except OSError:
                have = None
            if have != text:
                stale += 1
                print("mk_2nd.py: STALE: agriculture_soc_main/%s is not what the script writes" % name)
            else:
                print("mk_2nd.py: up to date: agriculture_soc_main/%s" % name)
        else:
            with open(path, "w") as f:
                f.write(text)
            print("mk_2nd.py: wrote agriculture_soc_main/%s" % name)
    if check:
        # (the form the peripheral's sign-off script reads: a copy up to date passes, a stale one fails)
        print("=== MK-2ND: %d PASSED, %d FAILED ===" % (2 - stale, stale))
    sys.exit(1 if stale else 0)


if __name__ == "__main__":
    main()
