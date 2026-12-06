#!/usr/bin/env bash
# =====================================================================
# run_magic_checks.sh -- Magic's checks of the merged GDS, the ones nothing else in
# the sign-off runs:
#   antenna     extraction of the whole chip, macros' own layout included, and
#               Magic's antenna check against the sky130 tech file's rules (ratio
#               400 on metal sidewall, more with a diode; via limits). The flow's
#               only other antenna check, Innovus' check_process_antenna in the
#               sign-off stage, judges a macro's pin by its LEF, and sar_afe's LEF
#               gives vinp/vinn a diffusion area: whatever metal the ADC's inputs
#               carry (the met5 trunks to four macros), that check cannot fail on
#               them. Neither the Pegasus deck (run_chip_drc.sh) nor ChipFoundry's
#               precheck has antenna rules for sky130.
#               A self-test runs first: an inverter whose input carries 1000 um of
#               met1 must be reported (about 2900 against 400), the same with
#               1.5 um must not. If it does not come out so, the check fails.
#   drc         Magic's DRC of the whole chip (the sky130 tech file's full rule set,
#               ChipFoundry's optional Magic DRC): count per rule. Slow.
#   extraction  what the extraction of the antenna step reports about the layout
#               itself. The wrapper ties many of the frame's pins together on
#               purpose (constants: lvs_port_ties.py checks them against Pegasus);
#               Magic reports those as "Ports ... are electrically shorted". Every
#               short it reports must be one the stream-out's netlist (NETLIST=,
#               default <gds dir>/openframe_project_wrapper.pg.v) also has, within
#               one of its tie groups; a short between two groups, or of a port the
#               netlist does not tie, fails, and so does a cell Magic could not read.
#
# Usage: ./run_magic_checks.sh <gds> <out_dir> PDK_ROOT=<sky130A dir> [CHECKS="antenna extraction drc"]
#   PDK_ROOT     the sky130A directory (its libs.tech/magic/sky130A.magicrc); for a
#                ChipFoundry submission <project_dir>/dependencies/pdks/sky130A
#   CHECKS       which to run (default: antenna extraction)
#   TIMEOUT_MIN  per Magic run (default 240)
# Writes <out_dir>/magic_summary.txt; exit 0 only if every check asked for passed.
# =====================================================================
set -uo pipefail
[ $# -ge 2 ] || { sed -n '2,30p' "$0"; exit 2; }
GDS="$1"; OUT="$2"; shift 2
CHECKS="antenna extraction"; TIMEOUT_MIN=240; PDK_ROOT=""; NETLIST=""
for kv in "$@"; do case "$kv" in
    PDK_ROOT=*) PDK_ROOT="${kv#*=}" ;; CHECKS=*) CHECKS="${kv#*=}" ;; TIMEOUT_MIN=*) TIMEOUT_MIN="${kv#*=}" ;;
    NETLIST=*) NETLIST="${kv#*=}" ;;
    *) echo "unknown argument $kv"; exit 2 ;; esac; done
[ -f "$GDS" ] || { echo "no GDS $GDS"; exit 2; }
RC="$PDK_ROOT/libs.tech/magic/sky130A.magicrc"
[ -n "$PDK_ROOT" ] && [ -f "$RC" ] || { echo "PDK_ROOT=<sky130A dir> needed (no $RC)"; exit 2; }
command -v magic > /dev/null || { echo "no magic on PATH"; exit 2; }
GDS="$(cd "$(dirname "$GDS")" && pwd)/$(basename "$GDS")"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
TOP=openframe_project_wrapper
[ -n "$NETLIST" ] || NETLIST="$(dirname "$GDS")/$TOP.pg.v"
SUM="$OUT/magic_summary.txt"; : > "$SUM"
say () { echo "$*" | tee -a "$SUM"; }
mrun () {   # mrun <dir> <tcl>: Magic in batch, log <dir>/magic.log
    ( cd "$1" && timeout $((TIMEOUT_MIN * 60)) magic -dnull -noconsole -rcfile "$RC" "$2" < /dev/null > magic.log 2>&1 ); return $?
}
say "Magic $(magic -dnull -noconsole --version 2>/dev/null | head -1), $RC"
say "GDS $GDS"
fail=0

case " $CHECKS " in *" antenna "*|*" extraction "*)
    # ---- self-test ----------------------------------------------------------------
    D="$OUT/antenna_selftest"; rm -rf "$D"; mkdir -p "$D"
    cat > "$D/t.tcl" <<'EOF'
crashbackups stop
drc off
snap internal
foreach {cell len} {ant_long 1000um ant_short 1.5um} {
    load $cell
    box 0um 0um 0um 0um
    getcell sky130_fd_sc_hd__inv_1
    # input A (li1, 0.32-0.65 x 1.075-1.315 um): an mcon, and met1 from it; no diode
    box 0.40um 1.11um 0.57um 1.28um
    paint mcon
    box 0.33um 1.04um $len 1.35um
    paint metal1
    select top cell
    extract all
    puts "SELFTEST $cell"
    antennacheck
}
quit -noprompt
EOF
    mrun "$D" t.tcl
    nl=$(awk '/^SELFTEST ant_long/{f=1;next} /^SELFTEST/{f=0} f && /Antenna violation detected/' "$D/magic.log" | wc -l)
    ns=$(awk '/^SELFTEST ant_short/{f=1;next} f && /Antenna violation detected/' "$D/magic.log" | wc -l)
    if [ "$nl" -ge 1 ] && [ "$ns" -eq 0 ]; then
        say "antenna self-test: PASS (1000 um on an inverter input reported: $(grep -m1 'Effective antenna ratio' "$D/magic.log"); 1.5 um not)"
    else
        say "antenna self-test: FAIL (long wire: $nl violation(s), expected 1 or more; short wire: $ns, expected 0) -- see $D/magic.log"
        fail=1
    fi

    # ---- the chip: extraction and antenna check -------------------------------------
    D="$OUT/antenna"; rm -rf "$D"; mkdir -p "$D"
    cat > "$D/a.tcl" <<EOF
crashbackups stop
drc off
snap internal
gds readonly true
gds read $GDS
load $TOP -dereference
select top cell
expand
extract do local
extract no all
extract all
puts "MAGIC: extraction done"
antennacheck
puts "MAGIC: antenna check done"
quit -noprompt
EOF
    t0=$(date +%s); mrun "$D" a.tcl; mrc=$?; t1=$(date +%s)
    if ! grep -q "MAGIC: antenna check done" "$D/magic.log"; then
        say "antenna: FAIL -- Magic did not finish (exit $mrc, $(( (t1 - t0) / 60 )) min; see $D/magic.log)"; fail=1
    else
        n=$(grep -c "Antenna violation detected" "$D/magic.log")
        # each violation: the cell (instance) line before it, the plane, the ratio
        awk '/^Cell: /{c=$2} /Antenna violation detected/{p=$NF} /Effective antenna ratio/{print c, p, $4, $6}' "$D/magic.log" > "$D/violations.txt"
        if [ "$n" -eq 0 ]; then say "antenna: PASS (0 violations; $(( (t1 - t0) / 60 )) min)"
        else say "antenna: FAIL ($n violations; $D/violations.txt: instance, plane, ratio, limit)"; head -10 "$D/violations.txt" | sed 's/^/    /' | tee -a "$SUM"; fail=1; fi
    fi
    ;;
esac

case " $CHECKS " in *" extraction "*)
    D="$OUT/antenna"
    if [ ! -f "$D/magic.log" ]; then
        say "extraction: FAIL -- no extraction log (the antenna step did not run)"; fail=1
    elif [ ! -f "$NETLIST" ]; then
        say "extraction: FAIL -- no netlist $NETLIST to compare the port shorts with"; fail=1
    else
        nmiss=$(grep -i -c "couldn't be read" "$D/magic.log")
        python3 - "$D/magic.log" "$NETLIST" "$TOP" "$(dirname "$0")" > "$D/port_shorts.txt" <<'EOF'
import re, sys
log, net, top, sd = sys.argv[1:]
sys.path.insert(0, sd)
import lvs_port_ties as L
pairs = re.findall(r'Ports "([^"]+)" and "([^"]+)" are electrically shorted', open(log, errors="replace").read())
mg = L.groups(pairs) if pairs else set()
r = L.netlist_pairs(net, top)
ng = L.groups(r[0] if isinstance(r, tuple) else r)
of = {p: g for g in ng for p in g}
untied = sorted({p for g in mg for p in g if p not in of})
joins = [sorted(g) for g in mg if len({of.get(p) for p in g}) != 1]
print("magic: %d port-short messages, %d groups, %d ports; netlist: %d tie groups, %d ports"
      % (len(pairs), len(mg), sum(len(g) for g in mg), len(ng), sum(len(g) for g in ng)))
print("ports shorted in the layout but not tied in the netlist: %d %s" % (len(untied), untied[:20]))
print("layout groups joining two netlist tie groups: %d %s" % (len(joins), joins[:5]))
sys.exit(1 if untied or joins else 0)
EOF
        prc=$?
        if [ $prc -eq 0 ] && [ "$nmiss" -eq 0 ]; then
            say "extraction: PASS (every port short Magic reports is a tie the netlist has: $(head -1 "$D/port_shorts.txt"); every cell read)"
        else
            say "extraction: FAIL ($nmiss cell(s) not read; port shorts: $D/port_shorts.txt)"; sed 's/^/    /' "$D/port_shorts.txt" | tee -a "$SUM"; fail=1
        fi
    fi
    ;;
esac

case " $CHECKS " in *" drc "*)
    D="$OUT/drc"; rm -rf "$D"; mkdir -p "$D"
    cat > "$D/d.tcl" <<EOF
crashbackups stop
snap internal
gds readonly true
gds read $GDS
load $TOP -dereference
select top cell
expand
drc style drc(full)
drc euclidean on
drc check
drc catchup
set n [drc list count total]
puts "MAGIC_DRC: total \$n"
set fh [open drc_why.txt w]
foreach {why boxes} [drc listall why] { puts \$fh "[llength \$boxes]\t\$why" }
close \$fh
puts "MAGIC_DRC: done"
quit -noprompt
EOF
    t0=$(date +%s); mrun "$D" d.tcl; mrc=$?; t1=$(date +%s)
    if ! grep -q "MAGIC_DRC: done" "$D/magic.log"; then
        say "drc: FAIL -- Magic did not finish (exit $mrc, $(( (t1 - t0) / 60 )) min; see $D/magic.log)"; fail=1
    else
        n=$(sed -n 's/^MAGIC_DRC: total //p' "$D/magic.log")
        if [ "${n:-1}" -eq 0 ]; then say "drc: PASS (0 errors; $(( (t1 - t0) / 60 )) min)"
        else say "drc: FAIL ($n errors; per rule in $D/drc_why.txt)"; sort -rn "$D/drc_why.txt" | head -15 | sed 's/^/    /' | tee -a "$SUM"; fail=1; fi
    fi
    ;;
esac

[ $fail -eq 0 ] && say "MAGIC CHECKS: PASS" || say "MAGIC CHECKS: FAIL"
exit $fail
