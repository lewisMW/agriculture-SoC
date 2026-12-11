#!/usr/bin/env python3
"""mk_2nd.py: write the sources of the SECOND sensing peripheral.

The chip can hold a second sensing peripheral beside the first (two more
converters, each on an input pair of its own). It is the first one's logic,
line for line, under other module names, so that nothing of the first has to
change for it:

    ADC/sar_adc.v                     ->  ADC/sar_adc_2nd.v             module sar_adc_2nd
    Wrapper/adc_apb_wrapper_rev1.v    ->  Wrapper/adc_apb_wrapper_2nd.v module adc_apb_wrapper_2nd
    RTC/rtc_control_v1core.v          ->  RTC/rtc_control_2nd.v         module rtc_control_2nd
                                          (used only with RTC = "first_team", below)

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
      does not act here). An improved macro's extra pins, and the register
      bits that drive them: EXTRA below;
    - converter 1 takes input pair 1, vinp[1]/vinn[1] (first peripheral: pair
      0, shared with converter 0): each converter has a pair of its own;
  adc_apb_wrapper_2nd
    - the module name, and sar_adc_2nd in place of sar_adc;
    - a parameter ADC_INST_EN_RESET, the reset value of adc_inst_en (0x11C).
      Its default, all ones, is the first peripheral's;
    - its RTC control: RTC below;
  rtc_control_2nd
    - the module name (RTC/rtc_control_2.v and RTC/rtc_control_v1core.v both
      declare rtc_control_2: the first peripheral keeps the first of them);
    - a passthrough read is re-run at most three times (the source re-runs it
      until its two samples agree), so that a tick faster than its rule cannot
      hold the bus for ever; within the rule nothing changes;
  and in all three, comments that describe the first peripheral where the copy
  differs get a line marked "[this copy: ...]".

Usage (from anywhere):
    mk_2nd.py            write the copies
    mk_2nd.py --check    write nothing; exit 1 if a copy in the tree is not
                         what this script would write (a source changed and
                         the copy was not made again, or a copy was edited),
                         or if the firmware header's kind of each converter
                         (sw/sensing_adc.h, SENSING_ADC_2ND_KIND0 / _KIND1:
                         KIND_NUM below) is not KINDS' (the script writes
                         those two lines with the copies)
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
    mk_2nd.py --as-first <adc_apb_wrapper_2nd.v> <out>   the second's wrapper under the
                         first's module name (adc_apb_wrapper_rev2), for the
                         acceptance regression, which builds a peripheral of
                         that name
    mk_2nd.py --trial <cell 0>,<cell 1>,<rtc> <dir>   the copies with these macros
                         and this RTC in place of KINDS and RTC, written into
                         <dir>: to try a choice before the tables below change
    mk_2nd.py --rtc      print RTC (for the benches)
    mk_2nd.py --kinds    print KINDS, comma-separated (for the benches)
"""
import re
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
AGRI = os.path.normpath(os.path.join(HERE, ".."))

# The macro of each converter of the second peripheral (the cell's name),
# converter 0 first. To give a converter another macro: change the name here,
# run this script, and commit the two copies with it.
KINDS = ("sar_macro_zg4", "sar_macro_zg4")

# What each cell needs beyond sar_macro_hv's pins (every cell has those, with
# the same sense; <cell>_r is its mirrored variant). The control bits of an
# improved macro come from the second peripheral's own pll_control register
# (0x100: 32 bits, read/write, reset 0, which otherwise drives only the
# behavioural stand-in dummy_pll). All 0 (the reset value): the macro behaves
# as sar_macro_hv. Two layouts of that register, chosen by KINDS:
#   PAIRS (no "zerolift" kind in KINDS; the layout until 9 Dec, and with it the
#     copies are byte for byte what they were): converter 0 has bits [1:0],
#     converter 1 bits [9:8], which reach sar_adc_2nd as aux[1:0] and aux[3:2];
#     a "zero" macro takes the lower bit of its pair, a "lift" macro both.
#   TRIPLES (a "zerolift" kind in KINDS: sar_macro_zg or a revision of it): three bits a converter, zero and
#     lift[1:0]: converter 0 its zero in bit 0 and its lift in bits [3:2],
#     converter 1 its lift in bits [9:8] and its zero in bit 10. Bit 0 and bits
#     [9:8] keep the meaning they had with KINDS (sar_macro_z, sar_macro_g), so
#     a program written for that build does the same here; the two new fields
#     are in bits that were plain storage. They reach sar_adc_2nd as aux[5:0]:
#     aux[3i] is converter i's zero, aux[3i+2:3i+1] its lift. A "zero" macro
#     takes its zero bit, a "lift" macro its lift bits, a "zerolift" macro both.
# A macro must not see its control change during a conversion, and a program
# cannot know when a polled conversion runs. So the bits are not wired to the
# macro: each converter TAKES its bits into flops of its own on the ADC clock
# (sar_clk, the clock of the SAR state machine) and only on an edge where it
# waits (sWait) and does not start; while a converter has not yet taken a
# changed bit, no conversion of this peripheral starts (aux_hold: at most the
# conversion under way and two sar_clk periods). A conversion triggered after
# the bits were written therefore always runs with them, and none sees them
# change.
#   None    nothing more (sar_macro_hv, and sar_macro, the first peripheral's)
#   "zero"  sar_macro_z, the zero on the input side: pins samplep and samplez.
#           The lower bit of the converter's pair is "zero". Two flops, selp
#           and selz (reset 0; selp = ~zero, selz = zero once taken):
#           samplep = sample & selp, samplez = sample & selz; sample itself
#           goes to the macro as it is. With zero set a conversion converts
#           the vn input against itself (0 V: the converter's own offset).
#           samplep and samplez are never high together, not for a gate delay:
#           the flops change only while sample is low and stays low
#   "lift"  sar_macro_g, the common-mode lift: pins lift[1:0] = the converter's
#           two bits as taken (two flops, reset 00)
#   "zerolift" sar_macro_zg, the zero of sar_macro_z on the core of sar_macro_g:
#           both of the above on one macro, each as it is (samplep, samplez and
#           lift[1:0]; four flops), and the converter holds the start while
#           either differs from its bits (aux_pend the OR of the two). Its
#           README: both enables fall after sample, which the one AND after
#           sample gives, as for sar_macro_z.
#   sar_macro_zb is sar_macro_z with a booster on its input switches: the same
#   pins and the same logic, so the choice between the two is the name in KINDS.
#   sar_macro_zg2 is the revision of sar_macro_zg (helper drivers on the top bits,
#   input clamps, comparator_bin's 32-level trim): the same pins and the same logic,
#   so the switch between the two is the name in KINDS (both entries). A later
#   revision with the same pins (sar_macro_zg3, ...): one more "zerolift" entry here;
#   what else names a kind: the files outside ASIC_ours/macros that name sar_macro_zg2.
#   sar_macro_zg4 is sar_macro_zg2 with the comparator's input pair at low threshold and
#   W 2 um (comparator_binw: a lower common-mode floor, the same trim form with its own
#   figures): the same pins and the same logic, so one converter or both take it by its
#   name in KINDS (one kind per converter: the two need not be the same).
EXTRA = {"sar_macro": None, "sar_macro_hv": None, "sar_macro_z": "zero", "sar_macro_zb": "zero",
         "sar_macro_g": "lift", "sar_macro_zg": "zerolift", "sar_macro_zg2": "zerolift",
         "sar_macro_zg4": "zerolift"}


# The firmware's number for a converter's macro kind (ASIC_ours/openframe/sw/sensing_adc.h,
# SENSING_ADC_2ND_KIND0 / _KIND1: the header takes every constant that depends on the macro,
# per converter, from it): the kinds with comparator_bin's 32-level trim and its revisions;
# 0 for every other kind (the team's comparator: units). The script writes the two lines
# with the copies; --check fails if they are not KINDS'. MK2ND_SENSING_H names another
# header (a control).
KIND_NUM = {"sar_macro_zg2": 2, "sar_macro_zg4": 4}
SENSING_H = os.environ.get("MK2ND_SENSING_H") or os.path.normpath(
    os.path.join(AGRI, "..", "ASIC_ours", "openframe", "sw", "sensing_adc.h"))


def sensing_kind_lines(text):
    """The header with its two kind lines set to KINDS' numbers (each line must be there once)."""
    for i, k in enumerate(KINDS):
        pat = re.compile(r"^#define SENSING_ADC_2ND_KIND%d [0-9]+u$" % i, re.M)
        if len(pat.findall(text)) != 1:
            sys.exit("mk_2nd.py: %s has not exactly one line '#define SENSING_ADC_2ND_KIND%d <n>u'" % (SENSING_H, i))
        text = pat.sub("#define SENSING_ADC_2ND_KIND%d %du" % (i, KIND_NUM.get(k, 0)), text)
    return text


def triples():
    """True when the register has three control bits a converter (a "zerolift" kind in KINDS)."""
    return any(EXTRA.get(k) == "zerolift" for k in KINDS)


def aux_bits(i):
    """Converter i's bits in aux: (its zero bit, the high and the low bit of its lift)."""
    if triples():
        return 3 * i, 3 * i + 2, 3 * i + 1
    return 2 * i, 2 * i + 1, 2 * i

# The RTC control of the second peripheral (its instance u_rtc). To change it:
# change the name here, run this script, and commit the copies with it.
#   "pl031"       the first peripheral's: module rtc_control_2 of
#                 RTC/rtc_control_2.v, around the licensed RTC block
#   "first_team"  the first team's own RTC of 2025, RTC/rtc_control.v (module
#                 rtc_control, used as that file is), driven by its adapter
#                 RTC/rtc_control_v1core.v. The adapter has rtc_control_2's
#                 name, parameters and ports, so it is written here a second
#                 time as module rtc_control_2nd (RTC/rtc_control_2nd.v) and
#                 the second peripheral's wrapper instantiates that. No
#                 licensed block in the second peripheral then. What a program
#                 sees differently at 0x200 and up is in the adapter's header
#                 (the match register read-only, a time load taking effect on
#                 the second tick, a second load within six ticks held back,
#                 the alarm flags lingering a tick, four wait states an access).
#                 Its tick is the first peripheral's: rtc_prescale >= 16.
# RTC/rtc_control_2nd.v is written, checked and listed for synthesis whichever
# is chosen, so that the choice is this one line.
RTC = "first_team"
RTC_MODULE = {"pl031": "rtc_control_2", "first_team": "rtc_control_2nd"}


def notice(src, module, what, intro=None):
    lines = [
        "// -----------------------------------------------------------------------------",
        "// GENERATED FILE: do not edit. Written by agriculture_soc_main/Wrapper/mk_2nd.py",
        "// from agriculture_soc_main/%s; change that file or the script and run the" % src,
        "// script again (mk_2nd.py --check fails while this copy is stale).",
        "//",
    ] + (intro or [
        "// Module %s: the logic of the SECOND sensing peripheral, which is the" % module,
        "// first one's line for line. The text below is the source's; what differs:",
    ])
    for item in what:              # one item: its first line, then its continuation lines
        lines += ["//   - " + item[0]] + ["//     " + more for more in item[1:]]
    lines += [
        "// Everything the text below says of the source's module holds for this one,",
        "// read with those differences.",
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


def kinds_checked():
    for k in KINDS:
        if k not in EXTRA:
            sys.exit("mk_2nd.py: no macro %r in the table EXTRA (known: %s)" % (k, ", ".join(sorted(EXTRA))))
    return KINDS


def make_sar_adc():
    src = "ADC/sar_adc.v"
    k0, k1 = kinds_checked()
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
    # the comments that describe the first peripheral's pairs and macros, where
    # they stand (comments only; each new line is marked "[this copy: ...]")
    subs += [
        ("// vinp[1:0]/vinn[1:0]: instance i takes pair i/2 (instances 0 and 1 pair 0,\n",
         "// vinp[1:0]/vinn[1:0] [this copy: instance i takes pair i, a pair of its own;\n"
         "// what follows is the first peripheral's]: instance i takes pair i/2 (instances 0 and 1 pair 0,\n", 1),
        ("// Which macro each instance is: even instances (0, 2) sar_macro, the 1.8 V\n",
         "// [this copy: converter 0 is %s, converter 1 %s; what follows is the first\n"
         "// peripheral's.]\n"
         "// Which macro each instance is: even instances (0, 2) sar_macro, the 1.8 V\n" % (k0, k1), 1),
        ("//   vinp[k]/vinn[k] (pair k = instance / 2) go straight to the macros' vp/vn\n",
         "//   vinp[k]/vinn[k] (pair k = instance / 2) [this copy: pair k is instance k's]\n"
         "//   go straight to the macros' vp/vn\n", 1),
        ("    // Instance 0's macro: sar_macro (pair 0), or mirrored with SAR_ADC_MIRROR_0\n",
         "    // Instance 0's macro: [this copy: %s] (pair 0), or mirrored with\n"
         "    // [this copy: SAR_ADC_2ND_MIRROR_0]\n" % k0, 1),
        ("    // the netlist names the macro g_adc[i].u_afe (header). Odd instances are\n"
         "    // sar_macro_hv, even ones sar_macro; SAR_ADC_MIRROR_<i> picks the mirrored\n"
         "    // cell. Instance i takes input pair i/2. Trims crossed as for instance 0.\n",
         "    // the netlist names the macro g_adc[i].u_afe (header). [this copy: only\n"
         "    // instance 1 is built: %s on input pair 1; SAR_ADC_2ND_MIRROR_1 picks\n"
         "    // the mirrored cell.] Trims crossed as for instance 0.\n" % k1, 1),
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
    # an improved macro's extra pins (EXTRA above)
    if (EXTRA[k0] or EXTRA[k1]) and not triples():
        subs.append((
            "    input  wire [1:0] vinp,     // analog inputs, + side: pair k feeds instances 2k, 2k+1\n"
            "    input  wire [1:0] vinn      // analog inputs, - side\n"
            ");\n",
            "    input  wire [1:0] vinp,     // analog inputs, + side: pair i is converter i's\n"
            "    input  wire [1:0] vinn,     // analog inputs, - side\n"
            "    input  wire [3:0] aux       // control bits of the improved macros (static levels from\n"
            "                                // the clk domain, 0 at reset): [1:0] converter 0's,\n"
            "                                // [3:2] converter 1's\n"
            ");\n", 1))
        what.append(["an input aux[3:0]: the control bits of the improved macros, [1:0] for",
                     "converter 0's and [3:2] for converter 1's (0: as sar_macro_hv). A converter",
                     "takes its bits into flops on sar_clk only while it waits (sWait) and does",
                     "not start, and no instance starts while a changed bit has not been taken",
                     "(aux_hold in front of the barrier);"])
    elif EXTRA[k0] or EXTRA[k1]:
        subs.append((
            "    input  wire [1:0] vinp,     // analog inputs, + side: pair k feeds instances 2k, 2k+1\n"
            "    input  wire [1:0] vinn      // analog inputs, - side\n"
            ");\n",
            "    input  wire [1:0] vinp,     // analog inputs, + side: pair i is converter i's\n"
            "    input  wire [1:0] vinn,     // analog inputs, - side\n"
            "    input  wire [5:0] aux       // control bits of the improved macros (static levels from\n"
            "                                // the clk domain, 0 at reset), three a converter:\n"
            "                                // aux[3i] converter i's zero, aux[3i+2:3i+1] its lift\n"
            ");\n", 1))
        what.append(["an input aux[5:0]: the control bits of the improved macros, three a",
                     "converter: aux[3i] converter i's zero, aux[3i+2:3i+1] its lift (0: as",
                     "sar_macro_hv). A converter takes its bits into flops on sar_clk only while",
                     "it waits (sWait) and does not start, and no instance starts while a changed",
                     "bit has not been taken (aux_hold in front of the barrier);"])
    if EXTRA[k0] or EXTRA[k1]:
        subs.append((
            "    assign inst_go = {NADC{en}} & inst_act &\n",
            "    // (second peripheral) aux_pend[i]: converter i has a control bit of its improved\n"
            "    // macro that it has not taken yet (at the macros, below). No instance starts\n"
            "    // meanwhile: the converter then stays in, or after its conversion returns to,\n"
            "    // sWait, where it takes the bit on the next edge. An instance that is not\n"
            "    // active does not hold the others up.\n"
            "    wire [NADC-1:0] aux_pend;\n"
            "    wire            aux_hold = |aux_pend;\n"
            "    assign inst_go = {NADC{en & ~aux_hold}} & inst_act &\n", 1))
    for i, k, sample, head, ind in (
            (0, k0, "        .sample    (mac_sample[0]),      // from its pin register\n", "`ifdef SAR_ADC_2ND_MIRROR_0\n", "    "),
            (1, k1, "                .sample    (mac_sample[1]),      // from its pin register\n", "`ifdef SAR_ADC_2ND_MIRROR_1\n", "            ")):
        if not (EXTRA[k0] or EXTRA[k1]):
            break
        # (these substitutions act on the text the list above has already made)
        zb, lh, lb = aux_bits(i)
        if EXTRA[k] == "zero":
            t = ("// @K@: the zero on the input side. sample goes to the macro as it is; samplep\n"
                 "// closes the switch from vp to the P input, samplez the one from vn (the zero).\n"
                 "// Which of the two follows sample is held in two flops on sar_clk, sarlogic's\n"
                 "// own clock: all three nets are launched by the same edge of the same clock,\n"
                 "// the two new ones one gate after sample. The flops take the zero bit (aux[@ZB@],\n"
                 "// a level from the clk domain, read on sar_clk like en and cal) only on an edge\n"
                 "// where this converter waits (sWait); aux_hold keeps it from starting on that\n"
                 "// edge while they differ from the bit. So they change only between two edges\n"
                 "// at which sample is low, and samplep and samplez are never high together, not\n"
                 "// for a gate delay either. Reset: both 0 (neither switch closes, and no start).\n"
                 "// sample here is mac_sample[@I@] (sar_adc.v, \"Pin registers\"): with PIN_REG_SAMPLE = 0,\n"
                 "// the build's setting, sarlogic's own sample output as before the pin registers;\n"
                 "// with 1, the sample pin's own register. samplep / samplez are one AND behind it.\n"
                 "reg  afe@I@_selp, afe@I@_selz;\n"
                 "wire afe@I@_zero = aux[@ZB@];\n"
                 "always @(posedge sar_clk or negedge rstn) begin\n"
                 "    if (!rstn) begin\n"
                 "        afe@I@_selp <= 1'b0;\n"
                 "        afe@I@_selz <= 1'b0;\n"
                 "    end else if (inst_wait[@I@]) begin\n"
                 "        afe@I@_selp <= ~afe@I@_zero;\n"
                 "        afe@I@_selz <=  afe@I@_zero;\n"
                 "    end\n"
                 "end\n"
                 "assign aux_pend[@I@] = inst_act[@I@] & ((afe@I@_selz ^ afe@I@_zero) | ~(afe@I@_selp ^ afe@I@_zero));\n"
                 "wire afe@I@_samplep = mac_sample[@I@] & afe@I@_selp;\n"
                 "wire afe@I@_samplez = mac_sample[@I@] & afe@I@_selz;\n")
            pins = "    .samplep   (afe@I@_samplep),\n" + ind + "    .samplez   (afe@I@_samplez),\n"
            what.append(["converter %d's macro has the pins samplep and samplez: aux[%d] is its zero" % (i, zb),
                         "bit, taken into the flops afe%d_selp / afe%d_selz (samplep = sample & selp," % (i, i),
                         "samplez = sample & selz; never both);"])
        elif EXTRA[k] == "lift":
            t = ("// @K@: the common-mode lift. lift[1:0] must stand still during a conversion:\n"
                 "// the macro gets the two bits (aux[@LH@:@LB@], levels from the clk domain, read on\n"
                 "// sar_clk like en and cal) as this converter took them on an edge where it\n"
                 "// waited (sWait); aux_hold keeps it from starting on that edge while they\n"
                 "// differ from the bits. Reset: 00 (the macro is then sar_macro_hv).\n"
                 "reg  [1:0] afe@I@_lift;\n"
                 "always @(posedge sar_clk or negedge rstn) begin\n"
                 "    if (!rstn)              afe@I@_lift <= 2'b00;\n"
                 "    else if (inst_wait[@I@])  afe@I@_lift <= aux[@LH@:@LB@];\n"
                 "end\n"
                 "assign aux_pend[@I@] = inst_act[@I@] & (afe@I@_lift != aux[@LH@:@LB@]);\n")
            pins = "    .lift      (afe@I@_lift),\n"
            what.append(["converter %d's macro has the pins lift[1:0]: aux[%d:%d] as taken into the" % (i, lh, lb),
                         "flops afe%d_lift;" % i])
        elif EXTRA[k] == "zerolift":
            t = ("// @K@: the zero on the input side AND the common-mode lift, on one macro: the\n"
                 "// two blocks of sar_macro_z and sar_macro_g as they are, side by side. sample goes\n"
                 "// to the macro as it is; samplep closes the switch from vp to the P input,\n"
                 "// samplez the one from vn (the zero); lift[1:0] lifts both top plates once the\n"
                 "// switches are open. The zero bit (aux[@ZB@]) and the two lift bits (aux[@LH@:@LB@]),\n"
                 "// levels from the clk domain read on sar_clk like en and cal, are taken into four\n"
                 "// flops on sar_clk only on an edge where this converter waits (sWait); aux_hold\n"
                 "// keeps it from starting on that edge while any of them differs from its bit.\n"
                 "// So they change only between two edges at which sample is low: samplep and\n"
                 "// samplez are never high together, not for a gate delay either; both fall one\n"
                 "// gate after sample (the macro's rule: both enables after sample); lift stands\n"
                 "// still through every sampling and conversion. Reset: selp, selz 0 (neither\n"
                 "// switch closes, and no start), lift 00. With the zero bit 0 and lift 00 the\n"
                 "// macro is sar_macro_hv behind one more switch a side.\n"
                 "// sample here is mac_sample[@I@] (sar_adc.v, \"Pin registers\"): with PIN_REG_SAMPLE = 0,\n"
                 "// the build's setting, it is sarlogic's own sample output, as before the pin\n"
                 "// registers, and the macro's sample pin is that net; with 1 it is the sample\n"
                 "// pin's own register. Either way samplep / samplez are ONE AND behind the net\n"
                 "// that drives the sample pin, so that both enables still fall one\n"
                 "// gate after sample (flops of their own on the same edge would leave the order\n"
                 "// to clock skew and routing). The AND cannot make a pulse: its other input, selp\n"
                 "// or selz, moves only on an edge where this converter waits, at least a whole\n"
                 "// sar_clk period away from any edge of sample.\n"
                 "reg  afe@I@_selp, afe@I@_selz;\n"
                 "wire afe@I@_zero = aux[@ZB@];\n"
                 "always @(posedge sar_clk or negedge rstn) begin\n"
                 "    if (!rstn) begin\n"
                 "        afe@I@_selp <= 1'b0;\n"
                 "        afe@I@_selz <= 1'b0;\n"
                 "    end else if (inst_wait[@I@]) begin\n"
                 "        afe@I@_selp <= ~afe@I@_zero;\n"
                 "        afe@I@_selz <=  afe@I@_zero;\n"
                 "    end\n"
                 "end\n"
                 "wire afe@I@_samplep = mac_sample[@I@] & afe@I@_selp;\n"
                 "wire afe@I@_samplez = mac_sample[@I@] & afe@I@_selz;\n"
                 "reg  [1:0] afe@I@_lift;\n"
                 "always @(posedge sar_clk or negedge rstn) begin\n"
                 "    if (!rstn)              afe@I@_lift <= 2'b00;\n"
                 "    else if (inst_wait[@I@])  afe@I@_lift <= aux[@LH@:@LB@];\n"
                 "end\n"
                 "assign aux_pend[@I@] = inst_act[@I@] & ((afe@I@_selz ^ afe@I@_zero) | ~(afe@I@_selp ^ afe@I@_zero)\n"
                 "                                     | (afe@I@_lift != aux[@LH@:@LB@]));\n")
            # (the mixed-signal flow, Xcelium AMS, binds the macros to SPICE: a SPICE port takes a net
            # declared at module level, not a reg (afe0_lift) nor a net declared inside a generate block
            # (converter 1's): there the pins take module-level wires _m; all of it under `ifdef SAR_AMS,
            # so synthesis and plain simulation read the same text as before)
            if i == 0:
                t += ("`ifdef SAR_AMS\n"
                      "// (the mixed-signal flow binds the macros to SPICE: their control pins take\n"
                      "// module-level nets, not a reg or a net declared in a generate block; simulation only)\n"
                      "wire       afe0_samplep_m = afe0_samplep, afe0_samplez_m = afe0_samplez;\n"
                      "wire [1:0] afe0_lift_m = afe0_lift;\n")
                if EXTRA[k1] == "zerolift":
                    t += ("wire       afe1_samplep_m, afe1_samplez_m;   // driven in converter 1's block\n"
                          "wire [1:0] afe1_lift_m;\n")
                t += "`endif\n"
            elif EXTRA[k0] == "zerolift":
                t += ("`ifdef SAR_AMS\n"
                      "assign afe1_samplep_m = afe1_samplep;   // the module-level nets of the mixed-signal flow\n"
                      "assign afe1_samplez_m = afe1_samplez;\n"
                      "assign afe1_lift_m = afe1_lift;\n"
                      "`endif\n")
            if i == 0 or EXTRA[k0] == "zerolift":
                pins = ("`ifdef SAR_AMS\n"
                        + ind + "    .samplep   (afe@I@_samplep_m),\n" + ind + "    .samplez   (afe@I@_samplez_m),\n"
                        + ind + "    .lift      (afe@I@_lift_m),\n" + ind + "`else\n"
                        + ind + "    .samplep   (afe@I@_samplep),\n" + ind + "    .samplez   (afe@I@_samplez),\n"
                        + ind + "    .lift      (afe@I@_lift),\n" + ind + "`endif\n")
            else:
                pins = ("    .samplep   (afe@I@_samplep),\n" + ind + "    .samplez   (afe@I@_samplez),\n"
                        + ind + "    .lift      (afe@I@_lift),\n")
            what.append(["converter %d's macro has the pins samplep, samplez and lift[1:0]: aux[%d] is" % (i, zb),
                         "its zero bit, taken into the flops afe%d_selp / afe%d_selz (samplep = sample &" % (i, i),
                         "selp, samplez = sample & selz; never both), aux[%d:%d] its lift, taken into the" % (lh, lb),
                         "flops afe%d_lift;" % i])
        else:
            t = "assign aux_pend[@I@] = 1'b0;   // @K@: no control bit\n"
            pins = ""
        t = "".join(ind + line + "\n" for line in t.split("\n")[:-1])
        for a, b in (("@K@", k), ("@I@", str(i)), ("@ZB@", str(zb)), ("@LH@", str(lh)), ("@LB@", str(lb))):
            t = t.replace(a, b); pins = pins.replace(a, b)
        subs.append((head, t + head, 1))
        if pins:
            subs.append((sample, sample + ind + pins, 1))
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
    if RTC not in RTC_MODULE:
        sys.exit("mk_2nd.py: RTC is %r (known: %s)" % (RTC, ", ".join(sorted(RTC_MODULE))))
    # the second peripheral's tick is the first's (accelerator_subsystem.v leaves
    # this copy's RTC_PRESCALE open): said at the register (comment only)
    subs.append(("//                            from PCLK outside this block, from RTC_PRESCALE.\n",
                 "//                            from PCLK outside this block, from RTC_PRESCALE.\n"
                 "//                            [this copy: on the chip RTC_PRESCALE drives nothing;\n"
                 "//                            the tick is the first peripheral's, whose\n"
                 "//                            rtc_prescale must stay at 16 or more]\n", 1))
    if RTC == "first_team":
        subs.append(("    rtc_control_2 #(\n", "    rtc_control_2nd #(\n", 1))
        subs.append(("//   - rtc_control_2  : autonomous PL031-based RTC. Arms a periodic alarm (period\n",
                     "//   - rtc_control_2  : autonomous PL031-based RTC [this copy: rtc_control_2nd, the\n"
                     "//                    first team's RTC, no PL031]. Arms a periodic alarm (period\n", 1))
        subs.append(("//   0x200-0x21C RTC     (RW) PL031 regs via passthrough (address-translated)\n",
                     "//   0x200-0x21C RTC     (RW) PL031 regs via passthrough (address-translated)\n"
                     "//                            [this copy: the first team's RTC, at the PL031's\n"
                     "//                            offsets and names, with the differences listed in\n"
                     "//                            RTC/rtc_control_2nd.v's header]\n", 1))
        what.insert(2, ["its RTC control u_rtc is rtc_control_2nd (RTC/rtc_control_2nd.v): the first",
                        "team's RTC of 2025 (RTC/rtc_control.v) with its adapter, no licensed block.",
                        "At 0x200-0x21C a program sees that RTC's registers (the adapter's header);"])
    k0, k1 = kinds_checked()
    if (EXTRA[k0] or EXTRA[k1]) and triples():
        subs.append(("        .vinp   (ADC_VINP),\n"
                     "        .vinn   (ADC_VINN)\n"
                     "    );\n",
                     "        .vinp   (ADC_VINP),\n"
                     "        .vinn   (ADC_VINN),\n"
                     "        // the improved macros' control bits, three a converter (zero, lift[1:0]):\n"
                     "        // pll_control (0x100) bit 0 (zero) and bits [3:2] (lift) for ADC instance\n"
                     "        // 0's macro, bit 10 (zero) and bits [9:8] (lift) for instance 1's (reset 0:\n"
                     "        // as sar_macro_hv). Bit 0 and bits [9:8] are where the build with\n"
                     "        // sar_macro_z / sar_macro_g had that converter's zero / lift\n"
                     "        .aux    ({pll_reg[9:8], pll_reg[10], pll_reg[3:2], pll_reg[0]})\n"
                     "    );\n", 1))
        # (the mixed-signal flow: a shim of its own, holding sar_adc_2nd and taking aux, in place of
        # the first peripheral's sar_ams_shim, which holds sar_adc: simulation-only text)
        subs.append(("    sar_ams_shim #(\n", "    sar_ams_shim_2nd #(\n", 1))
        subs.append(("        .valid     (adc_raw_valid),\n"
                     "        .result    (adc_result)\n"
                     "    );\n",
                     "        .valid     (adc_raw_valid),\n"
                     "        .result    (adc_result),\n"
                     "        .aux       ({pll_reg[9:8], pll_reg[10], pll_reg[3:2], pll_reg[0]})\n"
                     "    );\n", 1))
        what[[w[0] for w in what].index("(with SAR_AMS defined the shim below still holds the first peripheral's")] = [
                   "with SAR_AMS defined (the mixed-signal flow) the shim is sar_ams_shim_2nd,",
                   "which must hold sar_adc_2nd and take aux (agriculture_soc_main/AMS); without it",
                   "the elaboration stops on the missing module instead of building the first",
                   "peripheral's sar_adc here;"]
        subs.append(("//   0x100 pll_control   (RW)\n",
                     "//   0x100 pll_control   (RW)\n"
                     "//                            [this copy: the improved macros' control bits:\n"
                     "//                            bit 0 converter 0's zero, [3:2] its lift; [9:8]\n"
                     "//                            converter 1's lift, bit 10 its zero; reset 0]\n", 1))
        what.insert(2, ["pll_control (0x100) holds the control bits of the improved macros of ADC",
                        "instances 0 and 1 (%s, %s: ADC/sar_adc_2nd.v), three a converter:" % (k0, k1),
                        "bit 0 instance 0's zero, bits [3:2] its lift; bits [9:8] instance 1's lift,",
                        "bit 10 its zero;"])
    elif EXTRA[k0] or EXTRA[k1]:
        subs.append(("        .vinp   (ADC_VINP),\n"
                     "        .vinn   (ADC_VINN)\n"
                     "    );\n",
                     "        .vinp   (ADC_VINP),\n"
                     "        .vinn   (ADC_VINN),\n"
                     "        // the improved macros' control bits: pll_control (0x100) [1:0] for ADC\n"
                     "        // instance 0's macro, [9:8] for instance 1's (reset 0: as sar_macro_hv)\n"
                     "        .aux    ({pll_reg[9:8], pll_reg[1:0]})\n"
                     "    );\n", 1))
        what.insert(2, ["pll_control (0x100) bits [1:0] and [9:8] are the control bits of the improved",
                        "macros of ADC instances 0 and 1 (%s, %s: ADC/sar_adc_2nd.v);" % (k0, k1)])
    with open(os.path.join(AGRI, src)) as f:
        text = f.read()
    return "Wrapper/adc_apb_wrapper_2nd.v", notice(src, "adc_apb_wrapper_2nd", what) + substitute(text, subs, src)


def make_rtc():
    src = "RTC/rtc_control_v1core.v"
    subs = [
        ("module rtc_control_2 #(\n", "module rtc_control_2nd #(\n", 1),
        # A passthrough read is re-run while its two samples differ. With a tick
        # faster than the rule (the first peripheral's rtc_prescale 0 or 1: the
        # time changes every two PCLK) they may never agree, and the bus bridge has
        # no time-out: the processor would wait for ever (review of 8 Dec, finding
        # 1). So the re-runs are counted and bounded. Within the rule (a tick of at
        # least 32 PCLK, rtc_prescale >= 16) the time changes at most once in 32
        # PCLK and two runs of a read are at most about 12 PCLK apart, so no read is
        # ever re-run twice and the bound is never reached: nothing changes there.
        ("//      are re-run when the READ and RESP cycle values differ).\n",
         "//      are re-run when the READ and RESP cycle values differ; at most three\n"
         "//      times in this copy, see fw_ok).\n", 1),
        ("reg         icr_evt;            // firmware wrote 1 to RTCICR\n",
         "reg         icr_evt;            // firmware wrote 1 to RTCICR\n"
         "reg  [1:0]  rr_n;               // re-runs of the passthrough read under way\n", 1),
        ("assign fw_ok        = cb_done & cb_fw & (core_pwrite | cb_defer | (rd_a == rd_b));\n",
         "// A read is re-run at most three times: the fourth run completes with the\n"
         "// sample of the core's RESP cycle (rd_b, the time as it stood a few PCLK\n"
         "// earlier) even if its two samples differ. Within the rule above (a tick of\n"
         "// at least 32 PCLK) no read is re-run twice, so the bound is never reached;\n"
         "// with a faster tick (rtc_prescale 0 or 1 makes the time change every two\n"
         "// PCLK) the samples may never agree, and the bus must not wait for ever.\n"
         "assign fw_ok        = cb_done & cb_fw & (core_pwrite | cb_defer | (rd_a == rd_b) | (rr_n == 2'd3));\n", 1),
        ("        icr_evt      <= 1'b0;\n"
         "    end else begin\n",
         "        icr_evt      <= 1'b0;\n"
         "        rr_n         <= 2'd0;\n"
         "    end else begin\n", 1),
        ("                fw_taken <= 1'b0;   // done, or re-run a read whose two samples differ\n",
         "                fw_taken <= 1'b0;   // done, or re-run a read whose two samples differ\n"
         "                rr_n     <= fw_ok ? 2'd0 : rr_n + 2'd1;\n", 1),
    ]
    what = [
        ["the module name: rtc_control_2nd. (RTC/rtc_control_2.v, the first peripheral's",
         "RTC control, declares rtc_control_2 as well; this one is the second",
         "peripheral's when mk_2nd.py's RTC is \"first_team\", and is not instantiated",
         "otherwise.) The core it drives, rtc_control of RTC/rtc_control.v, is the first",
         "team's file as it is."],
        ["a passthrough read whose two samples differ is re-run at most three times",
         "(rr_n; the fourth run completes with its last sample), so that a tick faster",
         "than the rule (rtc_prescale 0 or 1) cannot hold the bus for ever. Within the",
         "rule no read is re-run twice and the copy behaves as the source, cycle for",
         "cycle."],
    ]
    with open(os.path.join(AGRI, src)) as f:
        text = f.read()
    intro = ["// Module rtc_control_2nd: the adapter of the first team's RTC (rtc_control,",
             "// RTC/rtc_control.v) a second time, for the SECOND sensing peripheral. The text",
             "// below is the source's; what differs:"]
    return "RTC/rtc_control_2nd.v", notice(src, "rtc_control_2nd", what, intro) + substitute(text, subs, src)


def bench_files():
    """The --sva, --bench, --dut and --as-first modes (see the usage)."""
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
    elif mode == "--as-first":
        out = substitute(text, [("module adc_apb_wrapper_2nd #(\n", "module adc_apb_wrapper_rev2 #(\n", 1)], src)
    else:
        sys.exit(__doc__)
    with open(dst, "w") as f:
        f.write(out)


def main():
    global KINDS, RTC
    if len(sys.argv) == 4 and sys.argv[1] in ("--sva", "--bench", "--dut", "--as-first"):
        bench_files()
        return
    if sys.argv[1:] == ["--rtc"]:
        print(RTC)
        return
    if sys.argv[1:] == ["--kinds"]:
        print(",".join(KINDS))
        return
    if len(sys.argv) == 4 and sys.argv[1] == "--trial":
        # the copies with other choices, written somewhere else (never into the tree)
        choice = sys.argv[2].split(",")
        if len(choice) != 3:
            sys.exit(__doc__)
        KINDS, RTC = tuple(choice[:2]), choice[2]
        os.makedirs(sys.argv[3], exist_ok=True)
        for name, text in (make_sar_adc(), make_wrapper(), make_rtc()):
            path = os.path.join(sys.argv[3], os.path.basename(name))
            with open(path, "w") as f:
                f.write(text)
            print("mk_2nd.py: wrote %s (trial: %s, %s, %s)" % (path, KINDS[0], KINDS[1], RTC))
        return
    check = sys.argv[1:] == ["--check"]
    if sys.argv[1:] and not check:
        sys.exit(__doc__)
    stale = 0
    with open(SENSING_H) as f:
        hdr = f.read()
    want = sensing_kind_lines(hdr)
    if check:
        if hdr != want:
            stale += 1
            print("mk_2nd.py: STALE: %s: SENSING_ADC_2ND_KIND0 / _KIND1 are not KINDS' (%s -> %s)"
                  % (os.path.basename(SENSING_H), ", ".join(KINDS), ", ".join(str(KIND_NUM.get(k, 0)) for k in KINDS)))
        else:
            print("mk_2nd.py: up to date: the firmware header's kind of each converter (%s)"
                  % ", ".join(str(KIND_NUM.get(k, 0)) for k in KINDS))
    elif hdr != want:
        with open(SENSING_H, "w") as f:
            f.write(want)
        print("mk_2nd.py: wrote the kind lines of %s" % SENSING_H)
    for name, text in (make_sar_adc(), make_wrapper(), make_rtc()):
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
        print("=== MK-2ND: %d PASSED, %d FAILED ===" % (4 - stale, stale))
    sys.exit(1 if stale else 0)


if __name__ == "__main__":
    main()
