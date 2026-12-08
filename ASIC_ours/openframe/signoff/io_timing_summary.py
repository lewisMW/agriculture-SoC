#!/usr/bin/env python3
"""io_timing_summary.py -- tabulate the paths io_timing.tcl wrote.

Usage: io_timing_summary.py <out_dir>      (reads <out_dir>/paths, prints the table)

For each pin, relative to the clock edge AT THE WRAPPER'S CLOCK PIN (GPIO 38; GPIO
20 for the debug port), in ns:
  outputs  valid by   = clock network delay to the launching flop + data path, latest
           holds till = the same, earliest (the output cannot change before this)
  inputs   setup      = data path + the flop's setup time - clock network delay
                        (negative: the pin may change that long after the edge)
           hold       = clock network delay + the flop's hold time - data path
                        (positive: the pin must be held that long after the edge)
each the worse of the slow and the fast corner.
The frame's pads come on top of this: the clock's input buffer delays the edge, an
input pin's buffer delays the data by about as much, an output pin's driver adds
its delay into the load on the board.

The flash read block's round trip (a chip that runs a program straight from the flash):
the flash's clock leaves on gpio_out[40] (a flop on the system clock), the part puts its
bit out when that clock falls, and the bit comes back on gpio_in[42] to be taken by the
system clock's next rising edge: one system clock period for the whole loop. When the
table has both pins, one judged line adds up
    valid-by of gpio_out[40]        (clock tree and data path to the pin, latest)
  + the output pad                  15.0 ns  (FLASH_PAD_OUT_NS: the frame's pad into 90 pF)
  + the flash's clock to output      7.0 ns  (FLASH_TCO_NS: W25Q32JV 6 ns max, 3.0 to 3.6 V)
  + the board                        1.0 ns  (FLASH_BOARD_NS)
  + the input pad                    2.1 ns  (FLASH_PAD_IN_NS)
  + set-up of gpio_in[42]           (data path and set-up less the clock tree)
against the board's period (BOARD_NS, default 100): over it the exit status is 1
(FLASH_ROUND_TRIP: FAIL). The same sum is reported against the 50 ns constraint clock,
with the highest system clock a read from the flash allows (1 / the sum). The two legs
are each pin's worst over ALL its paths, so the line is an upper bound if another
function of the pad is slower than the flash block's own flops. A second line gives the
clock-to-pad delays of the three flash outputs (chip select 39, clock 40, data 41) and
their spread: the part's set-up and hold against its clock are one period less, or plus,
that spread (it needs 5 ns at most: informative).
"""
import collections
import os
import re
import sys


def source_latency(path):
    """the launching clock's source latency in a full report (second column)"""
    try:
        text = open(path, errors="replace").read()
    except OSError:
        return 0.0
    m = re.search(r"^\s*Src Latency:\+\s*(-?[\d.]+)\s+(-?[\d.]+)", text, re.M)
    return float(m.group(2)) if m else 0.0


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    d = os.path.join(sys.argv[1], "paths")
    if not os.path.isfile(f"{d}/paths.txt"):
        sys.exit(f"no {d}/paths.txt")
    src = {}                                # (clock, view) -> source latency
    out = collections.defaultdict(dict)     # (port, clock) -> {late: t, early: t}
    inp = collections.defaultdict(dict)     # (port, clock) -> {late: setup, early: hold}
    pt = collections.defaultdict(dict)      # (from, to) -> {late: d, early: d}
    for line in open(f"{d}/paths.txt"):
        f = line.split()
        if len(f) < 8:
            continue
        kind, view, start, end = f[0], f[1], f[2], f[3]
        delay, chk, cap, launch = (float(x) if x not in ("", "NA") else 0.0 for x in f[4:8])
        lclk = f[8] if len(f) > 8 else ""
        cclk = f[9] if len(f) > 9 else ""
        for c in (lclk, cclk):
            if c and (c, view) not in src:
                src[(c, view)] = source_latency(f"{d}/sample_{c}_{view}.txt")
        side = "late" if kind.endswith("late") else "early"
        pick = max if side == "late" else min
        if start.startswith("gpio_in[") and end.startswith("gpio_o"):
            k = (start, end)
            pt[k][side] = pick(pt[k].get(side, delay), delay)
        elif kind.startswith("out_") and lclk:
            t = (launch - src.get((lclk, view), 0.0)) + delay
            k = (end, lclk)
            out[k][side] = pick(out[k].get(side, t), t)
        elif kind.startswith("in_") and start.startswith("gpio_in[") and cclk:
            net = cap - src.get((cclk, view), 0.0)
            t = delay + chk - net if side == "late" else net + chk - delay
            k = (start, cclk)
            inp[k][side] = max(inp[k].get(side, t), t)

    def fmt(x):                             # a side the constraints do not time is left blank
        return f"{x:7.2f}" if x is not None else "      -"

    def num(port):
        return int(re.search(r"\[(\d+)\]", port).group(1))

    for clock, pin in (("clk", "GPIO 38"), ("swdclk", "GPIO 20")):
        rows = sorted(((p, v) for (p, c), v in out.items() if c == clock), key=lambda r: (num(r[0]), r[0]))
        if rows:
            print(f"Outputs, after the clock edge at {pin} (ns)            valid by          may change from")
            for p, v in rows:
                print(f"  {p:<52}{fmt(v.get('late'))}           {fmt(v.get('early'))}")
            print(f"  all {len(rows)}: valid by {max(v.get('late', 0) for _, v in rows):.2f} at the latest, "
                  f"change from {min(v.get('early', 99) for _, v in rows):.2f} at the earliest\n")
        rows = sorted(((p, v) for (p, c), v in inp.items() if c == clock), key=lambda r: num(r[0]))
        if rows:
            print(f"Inputs, against the clock edge at {pin} (ns)              setup             hold")
            for p, v in rows:
                print(f"  {p:<52}{fmt(v.get('late'))}           {fmt(v.get('early'))}")
            su = [v['late'] for _, v in rows if 'late' in v]
            ho = [v['early'] for _, v in rows if 'early' in v]
            print(f"  all {len(rows)}: setup at most {fmt(max(su) if su else None).strip()}, "
                  f"hold at most {fmt(max(ho) if ho else None).strip()}\n")
    if pt:
        print("Pin to pin (ns)                                           longest           shortest")
        for (a, b), v in sorted(pt.items(), key=lambda r: num(r[0][1])):
            if len(v) == 2:
                print(f"  {a + ' -> ' + b:<52}{v['late']:7.2f}           {v['early']:7.2f}")
    # the flash read block's round trip
    o40 = out.get(("gpio_out[40]", "clk"), {}).get("late")
    i42 = inp.get(("gpio_in[42]", "clk"), {}).get("late")
    if o40 is not None and i42 is not None:
        def env(name, default):
            return float(os.environ.get(name, default))
        board = env("BOARD_NS", "100")
        off = [("output pad", env("FLASH_PAD_OUT_NS", "15.0")), ("flash", env("FLASH_TCO_NS", "7.0")),
               ("board", env("FLASH_BOARD_NS", "1.0")), ("input pad", env("FLASH_PAD_IN_NS", "2.1"))]
        rt = o40 + sum(v for _, v in off) + i42
        ok = rt <= board
        print(f"\nFLASH_ROUND_TRIP: {'PASS' if ok else 'FAIL'}: gpio_out[40] valid by {o40:.2f} + "
              + " + ".join(f"{n} {v:.2f}" for n, v in off)
              + f" + gpio_in[42] set-up {i42:.2f} = {rt:.2f} ns; the board's period {board:g} ns: "
              f"{'within, ' + format(board - rt, '.2f') + ' ns to spare' if ok else 'OVER by ' + format(rt - board, '.2f') + ' ns'}; "
              f"the 50 ns constraint clock: {'within' if rt <= 50 else 'over'}; highest system clock for a read from the flash: "
              f"{1000.0 / rt:.1f} MHz (matters on a chip with the flash read block; each leg is the pin's worst path)")
        c2p = [(n, out.get((f"gpio_out[{n}]", "clk"), {}).get("late")) for n in (39, 40, 41)]
        if all(v is not None for _, v in c2p):
            vals = [v for _, v in c2p]
            print("flash outputs, clock to pin, latest: " + ", ".join(f"gpio_out[{n}] {v:.2f}" for n, v in c2p)
                  + f" ns; spread {max(vals) - min(vals):.2f} ns (the part's set-up and hold against its clock are one period less, or plus, the spread)")
        return 0 if ok else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
