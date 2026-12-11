#!/usr/bin/env python3
"""ffram_gl_preload.py -- backdoor access to the flops of the memory wrapper's
flip-flop memories (rtl/sl_sram_dffram.v, sl_sram_ff) in a gate netlist: what
dffram_gl_preload.py is for the latches of the DFFRAM blocks.

In a netlist every bit of such a memory is one flop whose instance name ends
    ...<memory>...RAM_reg[<word>][<bit>]
(Genus names a flop after the RTL register, sl_sram_ff_array's RAM). The
standard-cell models keep a flop's state on the UDP output buf_Q, so a
$deposit there sets the bit.

Usage: ffram_gl_preload.py <out.vh> <netlist.v> <name>=<prefix>:<regex>:<words> ...
  <prefix>  the path of the netlist's top module as seen from the scope that
            includes the file, e.g. u_openframe (empty: the flops are local)
  <regex>   picks the memory's flops among the instance names that end in
            RAM_reg[w][b], e.g. 'region_imem_0.*u_ff_lo'
  <words>   the memory's size; every bit of every word must be found once
For each argument the file gets two tasks, to be included in that scope:
    of_dep_<name>(a, d)    deposit the 32-bit word d at word address a
    of_peek_<name>(a, d)   read word a back from the flops
and two wires, from the memory's registered address (its flops ...a_q_reg[i]):
    of_ffclk_<name>        the clock at those flops
    of_aq_<name>           the registered address: the word the memory's output shows
With --append the tasks are added to an existing file (after
dffram_gl_preload.py has written the blocks' tasks).
Exits 1, naming what is missing, if a memory's flops are not all there.
"""
import re
import sys

# an instance line of a flat netlist: "  <cell> <name> (" with the name either
# plain or an escaped identifier (which ends at the first blank)
INST = re.compile(r"^\s*(sky130_fd_sc_hd__\w+)\s+(\\\S+|\w+)\s*\(", re.M)
BIT = re.compile(r"RAM_reg\[(\d+)\]\[(\d+)\]$")
AQ = re.compile(r"a_q_reg\[(\d+)\]$")


def main():
    args = sys.argv[1:]
    append = "--append" in args
    args = [a for a in args if a != "--append"]
    if len(args) < 3:
        sys.exit(__doc__)
    out_name, netlist = args[0], args[1]
    with open(netlist) as f:
        text = f.read()
    flops = {}                                  # instance name without the backslash -> (word, bit)
    aqs = {}                                    # ... -> bit of the registered address
    for cell, name in INST.findall(text):
        plain = name[1:] if name.startswith("\\") else name
        m = BIT.search(plain)
        if m:
            flops[plain] = (int(m.group(1)), int(m.group(2)), name.startswith("\\"))
        m = AQ.search(plain)
        if m:
            aqs[plain] = (int(m.group(1)), name.startswith("\\"))
    out = ["// written by ffram_gl_preload.py: backdoor to the flip-flop memories' flops in %s" % netlist]
    for arg in args[2:]:
        name, rest = arg.split("=", 1)
        prefix, rx, words = rest.rsplit(":", 2)
        words = int(words)
        pick = re.compile(rx)
        table = {}
        for inst, (w, b, esc) in flops.items():
            if pick.search(inst):
                if (w, b) in table:
                    sys.exit("%s: word %d bit %d found twice (%s and %s): make the pattern narrower"
                             % (name, w, b, table[(w, b)][0], inst))
                table[(w, b)] = (inst, esc)
        missing = [(w, b) for w in range(words) for b in range(32) if (w, b) not in table]
        extra = [k for k in table if k[0] >= words or k[1] >= 32]
        if missing or extra:
            sys.stderr.write("%s: %d of %d flops found for /%s/ in %s; first missing %s; outside the size: %d\n"
                             % (name, len(table) - len(extra), 32 * words, rx, netlist,
                                missing[:3], len(extra)))
            sys.exit(1)

        def path(w, b):
            inst, esc = table[(w, b)]
            ref = ("\\" + inst + " ") if esc else inst
            return "%s%s.buf_Q" % (prefix + "." if prefix else "", ref)

        aq = sorted((b, inst, esc) for inst, (b, esc) in aqs.items() if pick.search(inst))
        if aq and [b for b, _, _ in aq] == list(range(len(aq))):
            def pin(inst, esc, p):
                return "%s%s.%s" % (prefix + "." if prefix else "", ("\\" + inst + " ") if esc else inst, p)
            out.append("wire of_ffclk_%s = %s;" % (name, pin(aq[0][1], aq[0][2], "CLK")))
            out.append("wire [%d:0] of_aq_%s = {%s};" % (len(aq) - 1, name, ", ".join(pin(i, e, "Q") for _, i, e in reversed(aq))))
        else:
            sys.stderr.write("%s: the registered address (a_q_reg) was not found whole for /%s/: no of_ffclk_/of_aq_ wires\n" % (name, rx))
        out.append("task of_dep_%s(input integer a, input [31:0] d);" % name)
        out.append("  case (a)")
        for w in range(words):
            out.append("    %d: begin" % w)
            for b in range(32):
                out.append("      $deposit(%s, d[%d]);" % (path(w, b), b))
            out.append("    end")
        out.append("    default: $display(\"[OPENFRAME] ERROR: of_dep_%s: no word %%0d\", a);" % name)
        out.append("  endcase")
        out.append("endtask")
        out.append("task of_peek_%s(input integer a, output [31:0] d);" % name)
        out.append("  case (a)")
        for w in range(words):
            out.append("    %d: d = {%s};" % (w, ", ".join(path(w, b) for b in range(31, -1, -1))))
        out.append("    default: d = 32'hx;")
        out.append("  endcase")
        out.append("endtask")
    with open(out_name, "a" if append else "w") as f:
        f.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
