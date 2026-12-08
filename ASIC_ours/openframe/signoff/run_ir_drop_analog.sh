#!/usr/bin/env bash
# =====================================================================
# run_ir_drop_analog.sh -- static IR drop and effective resistance of the ADC's
# supplies (whichever frame nets its vdda and ground pins are on: vccd2 and vssd2
# since 28 Nov; and the reference net, pad 15's analog_noesd_io[15] or analog_io[15], and with
# config.tcl's adc_vref2 pad 14's for the second sensing peripheral's macros: each reference
# net carries its own macros' current and is judged for them), from the
# wrapper's pins to the ADC macros, every instance (../Cadence/scripts/ir_drop_analog.tcl).
#
# Usage: ./run_ir_drop_analog.sh <out_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   IVDDA_MA=  each macro's average current from its vdda supply, mA (default 0.0002: the
#              measured 0.16 uA of a converting core, rounded up)
#   IVREF_MA=  each macro's average current from the reference, mA (default 0.0035: the
#              measured 3.3 uA at the fastest legal rate, rounded up)
#   LIMIT_MV=  the static drop allowed per net (default 3.5: the reference's drop plus the
#              ground's rise must stay within 7 mV, half an LSB of gain at full scale, and
#              3.5 mV is a quarter LSB, the budget at a decision)
#   CPUS=      the rail engine's processes (default 1: with several, its report task fails on
#              the "[15]" in the reference net's name, PRL-404, and the exit status then
#              depends on whether its worker survives; any PRL-404 is a tool failure here)
#   R_PAD_OHM= the pad's series resistor on the reference, outside the database (default 150,
#              the nominal value; its tolerance is a question to the shuttle): the reference's
#              mean drop at the pad, all macros drawing, judged only within STATIC_TOTAL_MV
#   STATIC_TOTAL_MV= the reference's drop + the ground's rise + the pad term together
#              (default 7: half an LSB of gain at full scale)
#   VDDA= VREF= TEMP= QRC=   as in ir_drop_analog.tcl
#   VREF_REFF_LIMIT=  ohm, the limit on the effective resistance from the reference pad's
#              pin to EACH macro's vref pin (Voltus report_resistance, pin to pin; default
#              10). The 8 Dec decision's 15 ohm is a different figure, the route to the
#              worst node with all four drawing (simulated without effect up to 11.4 ohm),
#              about twice this one; 10 ohm here is the same bound. The pad's resistor, not
#              the route, sets the error.
#   SUPPLY_REFF_LIMIT= ohm, the same pin-to-pin limit for vdda and vss to each macro
#              (default 10: the peaks are delivered by each macro's own 245 pF, which 10 ohm
#              refills in 2.5 ns, within what the vdda benches simulated)
#   IR_JUDGE_ONLY=1  judge an earlier run's <out_dir> again (no tool run)
# The macros analysed must be as many as the configuration names (config.tcl's
# adc_macros, adc_macros.py count: 4 on the four-converter chip, 6 with six): the rail
# script finds them by their pins, and a macro it did not find draws no current here.
# An empty analysis cannot pass: on each of the three nets every voltage source must be
# placed, the current taps and instances matched must equal the number of macros, the
# drop must be above 0 with drop / current between 0.1 and 20 ohm, and no per-macro
# resistance may be missing (IR_REFF_ERROR).
# Dynamic accuracy (the drop at a decision instant) comes from the transistor-level
# reference and vdda benches, not from this static check.
#
# Prints <out_dir>/ir_analog_summary.txt: per net the current, the worst drop at the
# macro, drop / current (the pad-to-macro resistance with the current spread over
# the macro's pins) and Voltus' effective resistance to the macro's best and worst
# pin (all the current at that one pin); then, per macro, the effective resistance
# from each supply's pad pin to that macro's pin (Voltus' report_resistance, run by
# ir_drop_analog_reff.tcl after ir_drop_analog.tcl in the same session), with the
# reference judged against VREF_REFF_LIMIT and the supplies against SUPPLY_REFF_LIMIT.
# Exit 0 if every drop is within LIMIT_MV, their sum with the pad term within
# STATIC_TOTAL_MV, every resistance within its limit and the analysis complete, 1 if not, 2 if
# the analysis did not finish or the tool reported a failure (the per-macro rows
# are printed in every case).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 2; }
OUT="$1"; shift
DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$1"; shift; fi
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"
NADC="$(python3 "$SD/adc_macros.py" count)" || { echo "adc_macros.py failed"; exit 2; }
OUT="${OUT%/}"
if [ "${IR_JUDGE_ONLY:-0}" = 1 ]; then
    [ -f "$OUT/IR_ANALOG_DONE" ] || { echo "IR_JUDGE_ONLY: no finished run in $OUT"; exit 2; }
else
# an earlier output directory is moved aside (<out>.prev-<time>), never removed
[ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
SETS="set DB {$DB}; set OUT {$OUT}"
VREF_REFF_LIMIT=10; SUPPLY_REFF_LIMIT=10; R_PAD_OHM=150; STATIC_TOTAL_MV=7
declare -A DEF=([CPUS]=1 [IVDDA_MA]=0.0002 [IVREF_MA]=0.0035 [LIMIT_MV]=3.5)
for kv in "$@"; do
    case "$kv" in
      VREF_REFF_LIMIT=*) VREF_REFF_LIMIT="${kv#*=}"; continue ;;
      R_PAD_OHM=*) R_PAD_OHM="${kv#*=}"; continue ;;
      SUPPLY_REFF_LIMIT=*) SUPPLY_REFF_LIMIT="${kv#*=}"; continue ;;
      STATIC_TOTAL_MV=*) STATIC_TOTAL_MV="${kv#*=}"; continue ;;
    esac
    unset "DEF[${kv%%=*}]"
    SETS="$SETS; set ${kv%%=*} {${kv#*=}}"
done
for k in ${DEF[@]+"${!DEF[@]}"}; do SETS="$SETS; set $k {${DEF[$k]}}"; done
cd "$OUT/work" || exit 2
[ "${IR_JUDGE_ONLY:-0}" = 1 ] || \
innovus -stylus -no_gui -batch -execute "$SETS" -files "$SD/ir_drop_analog_reff.tcl" \
    -log "$OUT/ir_analog" < /dev/null > /dev/null 2>&1
[ -f "$OUT/IR_ANALOG_DONE" ] || { echo "the analysis did not finish: see $OUT/ir_analog.log"; grep -a "IR_ANALOG" "$OUT/ir_analog.log"; exit 2; }
# The rail engine can fail on a task (it does on the reference net's name, with its [15],
# in its report step) and still leave result files behind: say so, and do not call it a pass.
TOOLFAIL=0
if grep -a -q -E "VOLTUS-1055|PRL-387|PRL-404" "$OUT/ir_analog.log"; then
    TOOLFAIL=1
    echo "WARNING: the rail analysis reported a failure ($(grep -a -c -E 'VOLTUS-1055|PRL-387|PRL-404' "$OUT/ir_analog.log") messages; first: $(grep -a -m1 -E 'PRL-404|PRL-387|VOLTUS-1055' "$OUT/ir_analog.log" | cut -c1-120))."
    echo "         (PRL-404 is the reference net's name tripping a report task run in parallel: run with CPUS=1.)"
    echo "         The figures below are what it wrote before that; do not rely on them without reading the log."
fi
python3 - "$OUT" "$VREF_REFF_LIMIT" "$R_PAD_OHM" "$SUPPLY_REFF_LIMIT" "$STATIC_TOTAL_MV" "$NADC" <<'EOF'
import glob, json, os, re, sys
out, reff_lim, r_pad, sup_lim, tot_lim = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5])
want_mac = int(sys.argv[6])
log = open(os.path.join(out, "ir_analog.log"), errors="replace").read()
m = re.search(r"^IR_ANALOG: (\S+): vdda on (\S+), vref on (\S+), vss on (\S+); currents ([\d.]+) mA \(vdda\), ([\d.]+) mA \(vref\)", log, re.M)
if not m:
    sys.exit("no IR_ANALOG line in the log")
inst, nvdda, nvref, nvss, ivdda, ivref = m.groups()
# every macro draws the given currents: the nets carry their sum
mm = re.search(r"^IR_ANALOG: macros (\d+):", log, re.M)
nmac = int(mm.group(1)) if mm else 1
ivref_each = float(ivref)
ivdda, ivref = nmac * float(ivdda), nmac * ivref_each
# the reference nets and their macros: one net (all macros), or two with config.tcl's
# adc_vref2 ("IR_ANALOG: vref nets: <net>:<macros> ..."); each net carries its macros' current
mv = re.search(r"^IR_ANALOG: vref nets: (.*)$", log, re.M)
vrefs = [(e.rsplit(":", 1)[0], int(e.rsplit(":", 1)[1])) for e in mv.group(1).split()] if mv else [(nvref, nmac)]
if sum(n for _, n in vrefs) != nmac:
    sys.exit("the reference nets' macros (%s) are not the %d macros" % (vrefs, nmac))
lim = float(re.search(r"^IR_ANALOG: limit ([\d.]+) mV", log, re.M).group(1))
# the rail tool's own counts per net, from its first data preparation (one "Net <name>"
# block per net): sources placed, current taps and instances matched
counts, cur_net = {}, None
for l in log.splitlines():
    m = re.match(r"^Net (\S+)\s*$", l)
    if m:
        cur_net = m.group(1) if m.group(1) not in counts else None
        if cur_net: counts[cur_net] = {}
        continue
    if cur_net is None:
        continue
    m = re.search(r"# Voltage Source Added/Total \(%\): (\d+)/(\d+)", l)
    if m: counts[cur_net]["src"] = (int(m.group(1)), int(m.group(2)))
    m = re.search(r"# Current Taps Matched/Total \(%\): (\d+)/(\d+)", l)
    if m: counts[cur_net]["taps"] = (int(m.group(1)), int(m.group(2)))
    m = re.search(r"# Instances Matched: (\d+)", l)
    if m: counts[cur_net]["inst"] = int(m.group(1)); cur_net = None
states = sorted(glob.glob(os.path.join(out, "rail", "analog_*")), key=os.path.getmtime)
if not states:
    sys.exit("no rail state directory")
st = states[-1]
reff = {}
rf = os.path.join(st, "Reports", "REFFDB", "dbinfo.summary.json")
if os.path.exists(rf):
    for r in json.load(open(rf)).get("reff_results", []):
        reff.setdefault(r["net"], {})[r["analysis_mode"]] = float(r["max"])
rows, bad, drops = [], 0, {}
nets = [(nvdda, "vdda", ivdda, nmac)] + [(v, "vref", n * ivref_each, n) for v, n in vrefs] + [(nvss, "vss (return)", ivdda + ivref, nmac)]
for net, kind, cur, nn in nets:
    try:
        res = json.load(open(os.path.join(st, net, "results.json")))
        r0, nom = res["results"][0], float(res["nominal_voltage"])
        drop = 1000.0 * (nom - float(r0["min_node_voltage"]) if nom > 0 else float(r0["max_node_voltage"]))
    except (OSError, ValueError, KeyError, IndexError):
        rows.append("%-14s %-13s no result for this net: FAIL" % (net, kind)); bad += 1; continue
    # (the reference: each net's drop kept, and the worst under "vref")
    drops[kind] = max(drops.get(kind, 0.0), drop)
    if kind == "vref":
        drops.setdefault("vref_by_net", {})[net] = drop
    bad += drop > lim
    c = counts.get(net, {})
    src, taps, inst = c.get("src", (0, 0)), c.get("taps", (0, 0)), c.get("inst", 0)
    empty = not (src[1] >= 1 and src[0] == src[1] and taps[0] == taps[1] == nn and inst == nn
                 and drop > 0 and cur > 0 and 0.1 <= drop / cur <= 20.0)
    bad += empty
    rows.append("%-14s %-13s sources %d/%d, current taps %d/%d, instances %d of %d macros%s"
                % (net, kind, src[0], src[1], taps[0], taps[1], inst, nn,
                   ": INCOMPLETE ANALYSIS (FAIL)" if empty else ""))
    rb, rw = reff.get(net, {}).get("Best"), reff.get(net, {}).get("Worst")
    rows.append("%-14s %-13s %9.5f mA  worst %s %8.4f mV  drop/I %6.3f ohm  Reff %s ohm  %s"
                % (net, kind, cur, "drop  " if nom > 0 else "bounce", drop, drop / cur if cur else 0.0,
                   "%.3f-%.3f" % (rb, rw) if rb is not None else "n/a", "OVER LIMIT" if drop > lim else "ok"))
if nmac != want_mac:
    rows.append("MACROS: FAIL, the analysis found %d ADC macro(s), the configuration names %d (adc_macros.py count)" % (nmac, want_mac)); bad += 1
else:
    rows.append("MACROS: %d analysed, %d expected (adc_macros.py count): ok" % (nmac, want_mac))
hdr = ["%d ADC macro(s) (first %s), each with the given currents; limit %.2f mV per net; state %s" % (nmac, inst, lim, st),
       "Reff: effective resistance from the wrapper's pins to the macro's best and worst pin;",
       "drop/I: the same with the current spread over the macro's pins, as drawn"]
# per macro: the effective resistance from each supply's pad pin (ir_drop_analog_reff.tcl)
per = re.findall(r"^IR_REFF: (\S+) (\S+) (\S+) (\S+)$", log, re.M)
errs = re.findall(r"^IR_REFF_ERROR: .*$", log, re.M)
# per reference net: its pad's resistor carries that net's macros' current; the worst net is judged
tot, pad_mv = 0.0, 0.0
for v, n in vrefs:
    pm = r_pad * n * ivref_each
    tv = drops.get("vref_by_net", {}).get(v, 0.0) + drops.get("vss (return)", 0.0) + pm
    rows.append("reference %s at the pad (outside the database): %.0f ohm x %.4f mA = %.2f mV mean" % (v, r_pad, n * ivref_each, pm))
    if tv >= tot:
        tot, pad_mv = tv, pm
bad += tot > tot_lim
rows.append("static total, reference drop + ground rise + pad term (the worst reference net): %.2f mV, limit %.1f mV: %s" % (tot, tot_lim, "OVER" if tot > tot_lim else "ok"))
rows.append("per macro, effective resistance from the supply's pad pin to the macro's pin (Voltus report_resistance):")
vref_rows = 0
for net, kind, inst, r in per:
    try:
        rv = float(r)
    except ValueError:
        rv = None
    judge = ""
    if kind == "vref":
        vref_rows += 1
        over = rv is None or rv > reff_lim
        bad += over
        judge = "  limit %.1f ohm: %s" % (reff_lim, "OVER" if over else "ok")
    elif kind in ("vdda", "vss"):
        over = rv is None or rv > sup_lim
        bad += over
        judge = "  limit %.1f ohm: %s" % (sup_lim, "OVER" if over else "ok")
    rows.append("  %-6s %-20s %8s ohm  %s%s" % (kind, net, "%.3f" % rv if rv is not None else r, inst, judge))
for e in errs:
    rows.append("  " + e + "  (FAIL)")
    bad += 1
for k in ("vdda", "vss"):
    n = sum(1 for _, kk, _, _ in per if kk == k)
    if n < nmac:
        rows.append("  %s: resistance found for %d of %d macros: FAIL" % (k, n, nmac)); bad += 1
if vref_rows < nmac:
    rows.append("  VREF_REFF: FAIL, the reference's resistance found for %d of %d macros" % (vref_rows, nmac))
    bad += 1
else:
    rows.append("  VREF_REFF: %s, every macro's reference within %.1f ohm of the pad's pin"
                % ("PASS" if all(float(r) <= reff_lim for _, k, _, r in per if k == "vref" and r != "D/C") and all(r != "D/C" for _, k, _, r in per if k == "vref") else "FAIL", reff_lim))
rows.append("IR_ANALOG: %s (%d macro(s); limits %.1f mV per net, %.1f mV with the pad, reference %.1f ohm, supplies %.1f ohm)"
            % ("FAIL, %d item(s)" % bad if bad else "PASS", nmac, lim, tot_lim, reff_lim, sup_lim))
open(os.path.join(out, "ir_analog_summary.txt"), "w").write("\n".join(hdr + rows) + "\n")
print("\n".join(hdr + rows))
sys.exit(1 if bad else 0)
EOF
rc=$?
[ "$TOOLFAIL" = 1 ] && exit 2
exit $rc
