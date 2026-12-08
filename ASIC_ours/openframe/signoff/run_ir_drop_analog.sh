#!/usr/bin/env bash
# =====================================================================
# run_ir_drop_analog.sh -- static IR drop and effective resistance of the ADC's
# supplies (whichever frame nets its vdda and ground pins are on: vccd2 and vssd2
# since 28 Nov; and the reference net, pad 15's analog_noesd_io[15] or analog_io[15]), from the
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
#              the nominal value; its tolerance is a question to the shuttle): printed as the
#              reference's mean drop at the pad, all macros drawing, not judged
#   VDDA= VREF= TEMP= QRC=   as in ir_drop_analog.tcl
#   VREF_REFF_LIMIT=  ohm, the limit on the reference's effective resistance from the
#              pad's pin to EACH macro's vref pin, all four drawing (default 15, decided
#              8 Dec 04:24: simulated without effect on the conversion up to 11.4 ohm; the
#              pad's resistor, not the route, sets the error)
# Dynamic accuracy (the drop at a decision instant) comes from the transistor-level
# reference and vdda benches, not from this static check.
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
VREF_REFF_LIMIT=15; R_PAD_OHM=150
declare -A DEF=([CPUS]=1 [IVDDA_MA]=0.0002 [IVREF_MA]=0.0035 [LIMIT_MV]=3.5)
for kv in "$@"; do
    case "$kv" in
      VREF_REFF_LIMIT=*) VREF_REFF_LIMIT="${kv#*=}"; continue ;;
      R_PAD_OHM=*) R_PAD_OHM="${kv#*=}"; continue ;;
    esac
    unset "DEF[${kv%%=*}]"
    SETS="$SETS; set ${kv%%=*} {${kv#*=}}"
done
for k in ${DEF[@]+"${!DEF[@]}"}; do SETS="$SETS; set $k {${DEF[$k]}}"; done
cd "$OUT/work" || exit 2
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
python3 - "$OUT" "$VREF_REFF_LIMIT" "$R_PAD_OHM" <<'EOF'
import glob, json, os, re, sys
out, reff_lim, r_pad = sys.argv[1], float(sys.argv[2]), float(sys.argv[3])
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
    rows.append("%-14s %-13s %9.5f mA  worst %s %8.4f mV  drop/I %6.3f ohm  Reff %s ohm  %s"
                % (net, kind, cur, "drop  " if nom > 0 else "bounce", drop, drop / cur if cur else 0.0,
                   "%.3f-%.3f" % (rb, rw) if rb is not None else "n/a", "OVER LIMIT" if drop > lim else "ok"))
hdr = ["%d ADC macro(s) (first %s), each with the given currents; limit %.2f mV per net; state %s" % (nmac, inst, lim, st),
       "Reff: effective resistance from the wrapper's pins to the macro's best and worst pin;",
       "drop/I: the same with the current spread over the macro's pins, as drawn"]
# per macro: the effective resistance from each supply's pad pin (ir_drop_analog_reff.tcl)
per = re.findall(r"^IR_REFF: (\S+) (\S+) (\S+) (\S+)$", log, re.M)
errs = re.findall(r"^IR_REFF_ERROR: .*$", log, re.M)
rows.append("reference at the pad (outside the database, not judged): %.0f ohm x %.4f mA = %.2f mV mean"
            % (r_pad, ivref, r_pad * ivref))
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
