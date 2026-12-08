#!/usr/bin/env bash
# =====================================================================
# run_magic_checks.sh -- Magic's checks of the merged GDS, the ones nothing else in
# the sign-off runs:
#   antenna     extraction of the whole chip, macros' own layout included, and
#               Magic's antenna check against the sky130 tech file's rules (ratio
#               400 on metal sidewall, more with a diode; via limits). The flow's
#               only other antenna checks: Innovus' check_process_antenna in the
#               sign-off stage judges a macro's pin by its LEF, and the ADC macros'
#               LEFs give their analog inputs (vp/vn; vinp/vinn on sar_afe) a
#               diffusion area: whatever metal the ADC's inputs carry, that check
#               cannot fail on them; antenna_adc.py (KLayout) reports the ratios of
#               the nets in and round the ADC macros, the macros' own included.
#               Neither the Pegasus deck (run_chip_drc.sh) nor ChipFoundry's
#               precheck has antenna rules for sky130.
#               A self-test runs first: an inverter whose input carries 1000 um of
#               met1 must be reported (about 2900 against 400), the same with
#               1.5 um must not. If it does not come out so, the check fails.
#               NOT the whole-chip antenna sign-off (review round 4, antenna-4): on
#               this chip it does not finish, it misses violations when it reads the
#               GDS hierarchically, and it counts an antenna diode as a gate. The
#               whole-chip check is run_antenna_chip.sh (KLayout); keep this one for
#               flattened clips.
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
#   ANT_TIMEOUT_MIN  for the chip's antenna check itself (default 60)
# Writes <out_dir>/magic_summary.txt; exit 0 only if every check asked for passed.
# =====================================================================
set -uo pipefail
[ $# -ge 2 ] || { sed -n '2,30p' "$0"; exit 2; }
GDS="$1"; OUT="$2"; shift 2
CHECKS="antenna extraction"; TIMEOUT_MIN=240; ANT_TIMEOUT_MIN=60; PDK_ROOT=""; NETLIST=""
for kv in "$@"; do case "$kv" in
    PDK_ROOT=*) PDK_ROOT="${kv#*=}" ;; CHECKS=*) CHECKS="${kv#*=}" ;; TIMEOUT_MIN=*) TIMEOUT_MIN="${kv#*=}" ;;
    NETLIST=*) NETLIST="${kv#*=}" ;; ANT_TIMEOUT_MIN=*) ANT_TIMEOUT_MIN="${kv#*=}" ;;
    *) echo "unknown argument $kv"; exit 2 ;; esac; done
[ -f "$GDS" ] || { echo "no GDS $GDS"; exit 2; }
RC="$PDK_ROOT/libs.tech/magic/sky130A.magicrc"
[ -n "$PDK_ROOT" ] && [ -f "$RC" ] || { echo "PDK_ROOT=<sky130A dir> needed (no $RC)"; exit 2; }
# The magicrc loads $env(PDK_ROOT)/sky130A/libs.tech/magic/sky130A.tech, i.e. it wants the
# directory above sky130A; the flow exports the sky130A directory itself (stream-out wants
# that), which left Magic without a technology on 7 Dec. Hand Magic the parent.
export PDK_ROOT="$(cd "$PDK_ROOT/.." && pwd)"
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
    D="$OUT/antenna_selftest"; [ -e "$D" ] && mv "$D" "$D.prev-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"   # an earlier run moved aside, not removed
    cat > "$D/t.tcl" <<'EOF'
crashbackups stop
drc off
snap internal
# Magic 8.3.638 prints a violation ("Antenna violation detected ...") only in debug mode;
# without it the check reports nothing at all. The feedback count is a second tally.
antennacheck debug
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
    feedback clear
    antennacheck
    puts "SELFTEST_FEEDBACK $cell [feedback count]"
}
quit -noprompt
EOF
    mrun "$D" t.tcl
    nl=$(awk '/^SELFTEST ant_long/{f=1;next} /^SELFTEST/{f=0} f && /Antenna violation detected/' "$D/magic.log" | wc -l)
    ns=$(awk '/^SELFTEST ant_short/{f=1;next} f && /Antenna violation detected/' "$D/magic.log" | wc -l)
    fl=$(awk '$1=="SELFTEST_FEEDBACK" && $2=="ant_long"{print $3}' "$D/magic.log"); fs=$(awk '$1=="SELFTEST_FEEDBACK" && $2=="ant_short"{print $3}' "$D/magic.log")
    if [ "$nl" -ge 1 ] && [ "$ns" -eq 0 ] && [ "${fl:-0}" -ge 1 ] && [ "${fs:-1}" -eq 0 ]; then
        say "antenna self-test: PASS (1000 um on an inverter input reported: $(grep -m1 'Effective antenna ratio' "$D/magic.log"); 1.5 um not)"
    else
        say "antenna self-test: FAIL (long wire: $nl violation(s) / feedback ${fl:-none}, expected 1 or more; short wire: $ns / ${fs:-none}, expected 0) -- see $D/magic.log"
        fail=1
    fi

    # ---- the chip: extraction and antenna check -------------------------------------
    D="$OUT/antenna"; [ -e "$D" ] && mv "$D" "$D.prev-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"   # an earlier run moved aside, not removed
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
quit -noprompt
EOF
    # (Extraction and the antenna check run as two Magic sessions: on the whole chip the
    # check itself took over 9 hours unfinished on 6-7 Dec, so it has a time limit of its
    # own, ANT_TIMEOUT_MIN, and the extraction's results stand without it.)
    t0=$(date +%s); mrun "$D" a.tcl; mrc=$?; t1=$(date +%s)
    say "extraction: $(grep -q 'MAGIC: extraction done' "$D/magic.log" && echo done || echo 'NOT done') ($(( (t1 - t0) / 60 )) min)"
    cat > "$D/b.tcl" <<EOF
crashbackups stop
drc off
snap internal
gds readonly true
gds read $GDS
load $TOP -dereference
select top cell
antennacheck debug
feedback clear
antennacheck
puts "MAGIC: antenna feedback [feedback count]"
puts "MAGIC: antenna check done"
quit -noprompt
EOF
    t0=$(date +%s)
    grep -q "MAGIC: extraction done" "$D/magic.log" && ( cd "$D" && timeout $((ANT_TIMEOUT_MIN * 60)) magic -dnull -noconsole -rcfile "$RC" b.tcl < /dev/null > antenna.log 2>&1 ); mrc=$?
    t1=$(date +%s)
    if ! grep -q "MAGIC: extraction done" "$D/magic.log"; then
        say "antenna: FAIL -- not checked: the extraction did not finish, and without it Magic's check reads nothing and reports nothing"; fail=1
    elif ! grep -q "MAGIC: antenna check done" "$D/antenna.log" || ! grep -q "^antennacheck finished" "$D/antenna.log"; then
        say "antenna: FAIL -- the check did not finish (exit $mrc after $(( (t1 - t0) / 60 )) min, limit ANT_TIMEOUT_MIN=$ANT_TIMEOUT_MIN; $(grep -c 'Antenna violation detected' "$D/antenna.log") violation(s) reported so far; $D/antenna.log)"; fail=1
    else
        n=$(grep -c "Antenna violation detected" "$D/antenna.log")
        # each violation: the cell (instance) line before it, the plane, the ratio
        awk '/^Cell: /{c=$2} /Antenna violation detected/{p=$NF} /Effective antenna ratio/{print c, p, $4, $6}' "$D/antenna.log" > "$D/violations.txt"
        nf=$(awk '/^MAGIC: antenna feedback/{print $4}' "$D/antenna.log")
        # (Magic draws several feedback boxes per violation, so the two counts differ; only
        # "none printed but feedback drawn" is a contradiction)
        case "$nf" in ''|*[!0-9]*) say "antenna: FAIL -- no feedback count from Magic ($D/antenna.log)"; fail=1; nf=0 ;; esac
        if [ "$n" -eq 0 ] && [ "$nf" -gt 0 ]; then say "antenna: FAIL -- no violation printed, but $nf feedback area(s) drawn ($D/antenna.log)"; fail=1; n=$nf; fi
        if [ "$n" -eq 0 ]; then say "antenna: PASS (0 violations; $(( (t1 - t0) / 60 )) min)"
        else say "antenna: FAIL ($n violations; $D/violations.txt: instance, plane, ratio, limit)"; head -10 "$D/violations.txt" | sed 's/^/    /' | tee -a "$SUM"; fail=1; fi
    fi
    ;;
esac

case " $CHECKS " in *" extraction "*)
    D="$OUT/antenna"
    if [ ! -f "$D/magic.log" ]; then
        say "extraction: FAIL -- no extraction log (the antenna step did not run)"; fail=1
    elif ! grep -q "MAGIC: extraction done" "$D/magic.log"; then
        say "extraction: FAIL -- the extraction did not finish ($D/magic.log)"; fail=1
    elif grep -q "Could not find file .*\.tech" "$D/magic.log"; then
        say "extraction: FAIL -- Magic found no technology file ($D/magic.log)"; fail=1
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
    D="$OUT/drc"; [ -e "$D" ] && mv "$D" "$D.prev-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"   # an earlier run moved aside, not removed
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
