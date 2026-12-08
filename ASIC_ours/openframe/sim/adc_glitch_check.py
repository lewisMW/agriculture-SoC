#!/usr/bin/env python3
"""adc_glitch_check.py <run log>: the counts of adc_glitch_mon.sv's summaries.

Fails (exit 1) on any of, summed over the macros: a runt pulse on the comparator
clock, X or Z on a macro input after all its inputs were first known, a change of
sample/ctlp/ctln/trima/trimb (and, on a macro with the on-chip zero, of
samplep/samplez) while clk is high, a data glitch, samplep and samplez of one
macro high together. Exit 0 also when the log has no summary (no macro, or the
monitor not bound).
"""
import re
import sys

macros, runts, xz, hi, dg, both = set(), 0, 0, 0, 0, 0
for line in open(sys.argv[1], errors='replace'):
    if not line.startswith('GLITCH_MON: '):
        continue
    m = re.match(r'GLITCH_MON: (adc\d) clk: .*RUNTS\(<[\d.]+ ns\) (\d+),', line)
    if m:
        macros.add(m.group(1)); runts += int(m.group(2)); continue
    m = re.match(r'GLITCH_MON: (adc\d) inputs known from .*X/Z after that: (\d+)', line)
    if m:
        xz += int(m.group(2)); continue
    m = re.match(r'GLITCH_MON: (adc\d) +\w+ +changes \d+; while clk HIGH (\d+)', line)
    if m:
        hi += int(m.group(2)); continue
    m = re.match(r'GLITCH_MON: (adc\d) +\w+ +data glitches \(.*\): (\d+)', line)
    if m:
        dg += int(m.group(2)); continue
    m = re.match(r'GLITCH_MON: (adc\d) samplep and samplez high together: (\d+)', line)
    if m:
        both += int(m.group(2))
if not macros:
    print("    ADC glitch monitor: no summary in the log")
    sys.exit(0)
print("    ADC glitch monitor: %d macros, runts %d, X/Z on inputs %d, input changes while clk high %d, data glitches %d%s"
      % (len(macros), runts, xz, hi, dg, ", samplep and samplez high together %d" % both if both else ""))
sys.exit(1 if runts or xz or hi or dg or both else 0)
