#!/usr/bin/env bash
# =====================================================================
# run_ir_drop_analog.sh -- static IR drop and effective resistance of the ADC's
# supplies (whichever frame nets its vdda and ground pins are on: vccd2 and vssd2
# since 28 Nov; and the reference net, pad 15's analog_noesd_io[15] or analog_io[15]), from the
# wrapper's pins to the ADC macros, every instance (../Cadence/scripts/ir_drop_analog.tcl).
#
# Usage: ./run_ir_drop_analog.sh <out_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   IVDDA_MA=  the ADC's largest current from its vdda supply, mA (default 1.0, a placeholder)
#   IVREF_MA=  its largest current from the reference, mA (default 1.0, a placeholder)
#   VDDA= VREF= LIMIT_MV= TEMP= QRC=   as in ir_drop_analog.tcl
#   VREF_REFF_LIMIT=  ohm, the limit on the reference's effective resistance from the
#              pad's pin to EACH macro's vref pin (default 10: decided 8 Dec with the
#              reference on pad 15's ESD-protected pin)
#
# Prints <out_dir>/ir_analog_summary.txt: per net the current, the worst drop at the
# macro, drop / current (the pad-to-macro resistance with the current spread over
# the macro's pins) and Voltus' effective resistance to the macro's best and worst
# pin (all the current at that one pin); then, per macro, the effective resistance
# from each supply's pad pin to that macro's pin (Voltus' report_resistance, run by
# ir_drop_analog_reff.tcl after ir_drop_analog.tcl in the same session), with the
# reference judged against VREF_REFF_LIMIT. Exit 0 if every drop is within LIMIT_MV
# and the reference's resistance to every macro within its limit, 1 if not, 2 if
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
# an earlier output directory is moved aside (<out>.prev-<time>), never removed
OUT="${OUT%/}"; [ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
SETS="set DB {$DB}; set OUT {$OUT}"
VREF_REFF_LIMIT=10
for kv in "$@"; do
    case "$kv" in VREF_REFF_LIMIT=*) VREF_REFF_LIMIT="${kv#*=}"; continue ;; esac
    SETS="$SETS; set ${kv%%=*} {${kv#*=}}"
done
cd "$OUT/work" || exit 2
innovus -stylus -no_gui -batch -execute "$SETS" -files "$SD/ir_drop_analog_reff.tcl" \
    -log "$OUT/ir_analog" < /dev/null > /dev/null 2>&1
[ -f "$OUT/IR_ANALOG_DONE" ] || { echo "the analysis did not finish: see $OUT/ir_analog.log"; grep -a "IR_ANALOG" "$OUT/ir_analog.log"; exit 2; }
# The rail engine can fail on a task (it does on the reference net's name, with its [15],
# in its report step) and still leave result files behind: say so, and do not call it a pass.
TOOLFAIL=0
if grep -a -q -E "VOLTUS-1055|PRL-387" "$OUT/ir_analog.log"; then
    TOOLFAIL=1
    echo "WARNING: the rail analysis reported a failure ($(grep -a -c -E 'VOLTUS-1055|PRL-387|PRL-404' "$OUT/ir_analog.log") messages; first: $(grep -a -m1 -E 'PRL-404|PRL-387|VOLTUS-1055' "$OUT/ir_analog.log" | cut -c1-120))."
    echo "         The figures below are what it wrote before that; do not rely on them without reading the log."
fi
if [ "$TOOLFAIL" = 0 ] && grep -a -q "PRL-404" "$OUT/ir_analog.log"; then
    echo "NOTE: one report task had errors (PRL-404; it is the reference net, whose name (pad 15's analog_noesd_io or analog_io pin) the rail engine's"
    echo "      scripts trip over). The analysis itself finished; read the reference net's figure with that in mind."
fi
python3 - "$OUT" "$VREF_REFF_LIMIT" <<'EOF'
import glob, json, os, re, sys
out, reff_lim = sys.argv[1], float(sys.argv[2])
log = open(os.path.join(out, "ir_analog.log"), errors="replace").read()
m = re.search(r"^IR_ANALOG: (\S+): vdda on (\S+), vref on (\S+), vss on (\S+); currents ([\d.]+) mA \(vdda\), ([\d.]+) mA \(vref\)", log, re.M)
if not m:
    sys.exit("no IR_ANALOG line in the log")
inst, nvdda, nvref, nvss, ivdda, ivref = m.groups()
# every macro draws the given currents: the nets carry their sum
mm = re.search(r"^IR_ANALOG: macros (\d+):", log, re.M)
nmac = int(mm.group(1)) if mm else 1
ivdda, ivref = nmac * float(ivdda), nmac * float(ivref)
lim = float(re.search(r"^IR_ANALOG: limit ([\d.]+) mV", log, re.M).group(1))
states = sorted(glob.glob(os.path.join(out, "rail", "analog_*")), key=os.path.getmtime)
if not states:
    sys.exit("no rail state directory")
st = states[-1]
reff = {}
rf = os.path.join(st, "Reports", "REFFDB", "dbinfo.summary.json")
if os.path.exists(rf):
    for r in json.load(open(rf)).get("reff_results", []):
        reff.setdefault(r["net"], {})[r["analysis_mode"]] = float(r["max"])
rows, bad = [], 0
for net, kind, cur in ((nvdda, "vdda", ivdda), (nvref, "vref", ivref), (nvss, "vss (return)", ivdda + ivref)):
    res = json.load(open(os.path.join(st, net, "results.json")))
    r0, nom = res["results"][0], float(res["nominal_voltage"])
    drop = 1000.0 * (nom - float(r0["min_node_voltage"]) if nom > 0 else float(r0["max_node_voltage"]))
    bad += drop > lim
    rb, rw = reff.get(net, {}).get("Best"), reff.get(net, {}).get("Worst")
    rows.append("%-14s %-13s %7.3f mA  worst %s %8.3f mV  drop/I %6.3f ohm  Reff %s ohm  %s"
                % (net, kind, cur, "drop  " if nom > 0 else "bounce", drop, drop / cur if cur else 0.0,
                   "%.3f-%.3f" % (rb, rw) if rb is not None else "n/a", "OVER LIMIT" if drop > lim else "ok"))
hdr = ["%d ADC macro(s) (first %s), each with the given currents; limit %.1f mV per net; state %s" % (nmac, inst, lim, st),
       "Reff: effective resistance from the wrapper's pins to the macro's best and worst pin;",
       "drop/I: the same with the current spread over the macro's pins, as drawn"]
# per macro: the effective resistance from each supply's pad pin (ir_drop_analog_reff.tcl)
per = re.findall(r"^IR_REFF: (\S+) (\S+) (\S+) (\S+)$", log, re.M)
errs = re.findall(r"^IR_REFF_ERROR: .*$", log, re.M)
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
    rows.append("  %-6s %-20s %8s ohm  %s%s" % (kind, net, "%.3f" % rv if rv is not None else r, inst, judge))
for e in errs:
    rows.append("  " + e)
if vref_rows < nmac:
    rows.append("  VREF_REFF: FAIL, the reference's resistance found for %d of %d macros" % (vref_rows, nmac))
    bad += 1
else:
    rows.append("  VREF_REFF: %s, every macro's reference within %.1f ohm of the pad's pin"
                % ("PASS" if all(float(r) <= reff_lim for _, k, _, r in per if k == "vref" and r != "D/C") and all(r != "D/C" for _, k, _, r in per if k == "vref") else "FAIL", reff_lim))
open(os.path.join(out, "ir_analog_summary.txt"), "w").write("\n".join(hdr + rows) + "\n")
print("\n".join(hdr + rows))
sys.exit(1 if bad else 0)
EOF
rc=$?
[ "$TOOLFAIL" = 1 ] && exit 2
exit $rc
