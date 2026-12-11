#!/usr/bin/env python3
"""mk_dual.py <bench.v> <out.v>: copy a wrapper bench and add, beside its `uut`
(adc_apb_wrapper_rev2 = the reference, adc_apb_wrapper_rev2.v), a second instance
`uut_x` of adc_apb_wrapper_rev1_dut (adc_apb_wrapper_rev1.v with its module renamed)
on the same inputs, plus the comparator include equiv_cmp.vh."""
import re, sys
src, dst = sys.argv[1], sys.argv[2]
t = open(src).read()
m = re.search(r'adc_apb_wrapper_rev2\s*#\s*\((?:[^;]*?)\)\s*uut\s*\((.*?)\);', t, re.S)
assert m, "no uut instance"
inst = m.group(0)
# make sure the reference connects every output
ref = inst
for port, net in (('IRQ', 'R_IRQ'), ('RTC_PRESCALE', 'R_PRESC')):
    if not re.search(r'\.%s\s*\(' % port, ref):
        ref = re.sub(r'\)\s*;\s*$', ', .%s(%s));' % (port, net), ref)
outs = {'PRDATA': 'X_PRDATA', 'PREADY': 'X_PREADY', 'PSLVERR': 'X_PSLVERR', 'IRQ': 'X_IRQ',
        'RTC_PRESCALE': 'X_PRESC'}
x = ref.replace('adc_apb_wrapper_rev2', 'adc_apb_wrapper_rev1_dut', 1)
x = re.sub(r'\)\s*uut\s*\(', ') uut_x (', x, 1)
for p, n in outs.items():
    x = re.sub(r'\.%s\s*\(\s*[^()]*?\s*\)' % p, '.%s(%s)' % (p, n), x)
# the reference's own IRQ/RTC_PRESCALE nets, whatever the bench calls them
def net_of(port, s):
    mm = re.search(r'\.%s\s*\(\s*([^()]*?)\s*\)' % port, s)
    return mm.group(1)
decl = ("\n    // ---- equivalence harness (added by mk_dual.py) ----\n"
        "    wire [31:0] R_PRESC, X_PRESC; wire R_IRQ, X_IRQ;\n"
        "    wire [31:0] X_PRDATA; wire X_PREADY, X_PSLVERR;\n")
cmp_ = ("\n    `define EQ_R_PRDATA %s\n    `define EQ_R_PREADY %s\n    `define EQ_R_PSLVERR %s\n"
        "    `define EQ_R_IRQ %s\n    `define EQ_R_PRESC %s\n    `include \"equiv_cmp.vh\"\n"
        % (net_of('PRDATA', ref), net_of('PREADY', ref), net_of('PSLVERR', ref),
           net_of('IRQ', ref), net_of('RTC_PRESCALE', ref)))
t = t.replace(inst, decl + ref + "\n" + x + cmp_, 1)
open(dst, 'w').write(t)
