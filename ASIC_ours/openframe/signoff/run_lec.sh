#!/usr/bin/env bash
# =====================================================================
# run_lec.sh -- logic equivalence (Conformal LEC) of the OpenFrame wrapper:
#   lec1  RTL -> synthesis netlist   (Genus' dofile, ../Cadence/scripts/lec.dofile,
#                                     as write_do_lec wrote it, adjusted below)
#   lec2  synthesis netlist -> signoff netlist (routed database, written here)
#
# Usage: ./run_lec.sh <out_dir> [lec1|lec2|both] [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#
# Scan is held off in both: cfg_scan (nanosoc_chip_cfg) is constrained to 0 in golden
# and revised. It selects the scan-out pads, the DFT clock and test muxes and, through
# soc_scan_enable, every scan flop's SE; held at 0 the scan logic is functional-mode
# only, so the scan chains (and their reordering in P&R) are out of the comparison
# while every output, the four scan-out pads' functional values included, is compared.
# (Genus' dofile instead ignores those four outputs, gpio_out[0,7,8,9], altogether.)
# TOOL_LOCK_CONFORMAL, TOOL_LOCK_INNOVUS (environment; run_chain.sh sets them): a command
# prefix, "flock <lock file>", under which each Conformal run and the Innovus run that
# writes the routed netlist are started, each for its own run only: no slot is held while
# another is waited for. Without them nothing is locked here.
# Output: <out_dir>/lec1, lec2 (dofile, log, reports); lec_summary.txt.
# Exit 0 only if every compare run passes.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,19p' "$0"; exit 2; }
OUT="$1"; WHAT="${2:-both}"; DB="${3:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it); OF_LEC_CFG its scan-select flop
S="$(cd "${OF_FLOW_DIR:-$SD/../Cadence}/scripts" && pwd)"; O="$(cd "${OF_FLOW_DIR:-$SD/../Cadence}/outputs" && pwd)"
DOF="$S/lec.dofile"; TOP=openframe_project_wrapper; CFG=${OF_LEC_CFG:-u_nanosoc_chip_cfg/cfg_scan_reg}
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
source "$S/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
[ -f "$DOF" ] || { echo "no $DOF (synthesis writes it)"; exit 2; }
: > "$OUT/lec_summary.txt"
rc=0

result () {  # <name> <log>: PASS only if the dofile ran to its end, every flat compare
    # passed, the hierarchical one (Genus' RTL stage) has compare points, all equivalent,
    # and no key point is left not mapped
    local n=$1 log=$2 r h ok=1
    r=$(grep -aE "^[0-9]+\. Compare Results:\s+\S+" "$log" | sed -E 's/.*Compare Results:\s+//' | tr '\n' ' ')
    h=$(grep -aE "^No of (compare|diff|abort|unknown) points\s*=" "$log" | sed -E 's/^No of (\w+) points\s*=\s*/\1=/' | tr '\n' ' ')
    if grep -aq "is aborted at line" "$log"; then
        ok=0; r="${r}DOFILE ABORTED: $(grep -a -m1 '^// Error' "$log") "
    fi
    [ -n "$r$h" ] || { ok=0; r="NO RESULT "; }
    [ -z "$r" ] || [ "$(echo $r | tr ' ' '\n' | grep -vc '^PASS$')" -eq 0 ] || ok=0
    if [ -n "$h" ]; then
        [[ " $h" =~ " compare="([0-9]+) ]] && [ "${BASH_REMATCH[1]}" -gt 0 ] || ok=0
        for k in diff abort unknown; do [[ " $h" =~ " $k=0 " ]] || ok=0; done
    fi
    # unmapped key points, by side and class, from the last unmapped summary of the log
    # (the final compare): listed; a Not-mapped key point of the REVISED (gate-level) side
    # fails, as the netlist then has state the reference has not. On the golden side
    # Not-mapped flops are ones synthesis removed (constant or unobservable): listed only.
    local um; um=$(python3 - "$log" <<'PY'
import re, sys
txt = open(sys.argv[1], errors="replace").read()
# the last unmapped summary the dofile asked for, up to the next command
parts = re.split(r"^// Command: report[ _]unmapped[ _]points? -summary\s*$", txt, flags=re.M)
sect = parts[-1].split("\n// Command:")[0] if len(parts) > 1 else ""
out, bad, side = [], 0, None
for l in sect.splitlines():
    l = l.rstrip()
    if l in ("Golden:", "Revised:"):
        side = l[:-1].lower()
        continue
    m = re.match(r"^(Unreachable|Not-mapped|Extra)\s+.*?(\d+)\s*$", l)
    if m and side:
        out.append("%s %s %s" % (side, m.group(1), m.group(2)))
        bad += side == "revised" and m.group(1) == "Not-mapped" and int(m.group(2)) > 0
print(", ".join(out) or "none", "REVISED-NOT-MAPPED" if bad else "")
PY
)
    [[ "$um" == *REVISED-NOT-MAPPED* ]] && ok=0
    echo "$n: $([ $ok = 1 ] && echo PASS || echo FAIL): flat compare ${r:-none }hierarchical ${h:-none} unmapped ${um:-none }(log $log)" | tee -a "$OUT/lec_summary.txt"
    grep -aE "^\s*(Equivalent|Non-equivalent|Aborted|Not-compared)\s+[0-9]+\s+[0-9]" "$log" | sed "s/^/$n:   /" | tee -a "$OUT/lec_summary.txt"
    [ $ok = 1 ]
}

# ---- lec1: RTL -> synthesis netlist, from Genus' dofile ------------------------
if [ "$WHAT" = lec1 ] || [ "$WHAT" = both ]; then
    D="$OUT/lec1"; [ -e "$D" ] && mv "$D" "$D.prev-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D"   # an earlier run moved aside, not removed
    python3 - "$DOF" "$D/rtl2gate.do" "$S" "$O" "$D" "$CFG" <<'EOF'
import os, re, sys
src, dst, s, o, d, cfg = sys.argv[1:]
t = open(src).read()
t = t.replace("fv/openframe_project_wrapper", s + "/fv/openframe_project_wrapper")
t = t.replace("../outputs/", o + "/")
# every other relative path (RTL files, search paths) is from Genus' run directory
t = re.sub(r"(?<=[\s{])(\.\.?/[^\s}]+)", lambda m: os.path.normpath(os.path.join(s, m.group(1))), t)
t = re.sub(r"(?m)^set logfile .*$", "set logfile %s/lec.log" % d, t)
# scan held off by its select flop instead of ignoring the four scan-out pads
t = re.sub(r"(?m)^add_ignored_outputs .*\n", "", t)
con = ("add_instance_constraints 0 %s -golden\nadd_instance_constraints 0 %s -revised\n" % (cfg, cfg))
# once per compare: before the first 'set_system_mode lec' after each design read
# (a compare may go back to setup and into lec again; the constraint stays)
parts = t.split("\nreset\n")
n = 0
for k, p in enumerate(parts):
    # the RTL stage compares through write_hier_compare_dofile/run_hier_compare
    # (-constraint carries setup constraints into every module compare), before any lec mode
    p2, c = re.subn(r"(?m)^(set_system_mode lec$|write_hier_compare_dofile )", lambda m: con + m.group(0), p, count=1)
    parts[k] = p2; n += c
t = "\nreset\n".join(parts)
if n == 0:
    sys.exit("no set_system_mode lec in the dofile")
open(dst, "w").write(t)
print("lec1 dofile: %d constraint insertions" % n)
EOF
    ( cd "$D" && ${TOOL_LOCK_CONFORMAL:-} lec -XL -nogui -dofile "$D/rtl2gate.do" > "$D/lec.out" 2>&1 )
    result lec1 "$D/lec.out" || rc=1
fi

# ---- lec2: synthesis netlist -> signoff netlist ---------------------------------
if [ "$WHAT" = lec2 ] || [ "$WHAT" = both ]; then
    D="$OUT/lec2"; [ -e "$D" ] && mv "$D" "$D.prev-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$D/work"   # an earlier run moved aside, not removed
    [ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
    # the routed netlist, logic only (no supply pins, no physical-only cells)
    ( cd "$D/work" && ${TOOL_LOCK_INNOVUS:-} innovus -stylus -no_gui -batch -execute \
        "read_db {$DB}; write_netlist {$D/signoff.v}; exit" -log "$D/netlist" < /dev/null > /dev/null 2>&1 )
    [ -s "$D/signoff.v" ] || { echo "lec2: no netlist from $DB (see $D/netlist.log)"; exit 2; }
    # Innovus keeps the supply connections the powered synthesis netlist gave its cells;
    # the libraries define those as pg pins, not ports, and a logic compare needs none
    python3 - "$D/signoff.v" "$D/signoff_logic.v" <<'EOF'
import re, sys
t = open(sys.argv[1]).read()
t = re.sub(r",?\s*\.(VPWR|VGND|VPB|VNB)\(\s*[^()]*?\s*\)", "", t)
def afe(m):
    return re.sub(r",?\s*\.(vdd|vssa|vss|vdda|vref)\(\s*[^()]*?\s*\)", "", m.group(0))
# the ADC macros, either generation (sar_afe*, sar_macro*: sar_macro, sar_macro_hv
# and their _r variants), however many instances
t = re.sub(r"(?ms)^\s*(?:sar_afe|sar_macro)\w*\s+\S+\s*\(.*?\);", afe, t)
t = re.sub(r"\(\s*,", "(", t)
open(sys.argv[2], "w").write(t)
EOF
    # libraries, macro black boxes and flatten settings as in Genus' dofile
    python3 - "$DOF" "$D/gate2signoff.do" "$O/${TOP}_gate.v" "$D/signoff_logic.v" "$D" "$CFG" "$TOP" <<'EOF'
import re, sys
src, dst, golden, revised, d, cfg, top = sys.argv[1:]
t = open(src).read()
first = t[:t.index("reset")] if "reset" in t else t
lib = re.search(r"(?ms)^set_undefined_cell .*?(?=^read_design)", first).group(0)
flat = "".join(re.findall(r"(?m)^set_flatten_model .*\n", first))
# floorplan.tcl moves constant outputs (Genus' "assign gpio_oeb[7] = 1'b0") onto the
# frame's per-pad constants gpio_loopback_zero/one[i]; the frame holds those at 0/1
g = open(golden).read()
pins = ""
for name, v in (("gpio_loopback_zero", 0), ("gpio_loopback_one", 1)):
    m = re.search(r"\b(?:input|wire)\s*\[(\d+):(\d+)\][^;]*\b%s\b" % name, g)
    if not m:
        sys.exit("no input port %s in %s" % (name, golden))
    hi, lo = int(m.group(1)), int(m.group(2))
    for i in range(min(hi, lo), max(hi, lo) + 1):
        pins += "add_pin_constraints %d {%s[%d]} -both\n" % (v, name, i)
open(dst, "w").write("""tclmode
set_screen_display -noprogress
set_dofile_abort exit
set_log_file %(d)s/lec.log -replace
usage -auto -elapse
set_parallel_option -threads 1,4 -norelease_license
set_compare_options -threads 1,4
%(lib)s
read_design -verilog95 -golden  -lastmod -noelab %(golden)s
elaborate_design -golden  -root {%(top)s}
read_design -verilog95 -revised -lastmod -noelab %(revised)s
elaborate_design -revised -root {%(top)s}
report_design_data
report_black_box
%(flat)s
add_instance_constraints 0 %(cfg)s -golden
add_instance_constraints 0 %(cfg)s -revised
%(pins)sset_analyze_option -auto
set_system_mode lec
report_unmapped_points -summary
report_unmapped_points -notmapped > %(d)s/unmapped.rpt
add_compared_points -all
compare
report_compare_data -class nonequivalent -class abort -class notcompared > %(d)s/noneq.rpt
report_verification -verbose
report_statistics
exit
""" % dict(d=d, lib=lib, golden=golden, revised=revised, top=top, flat=flat, cfg=cfg, pins=pins))
print("lec2 dofile written")
EOF
    ( cd "$D" && ${TOOL_LOCK_CONFORMAL:-} lec -XL -nogui -dofile "$D/gate2signoff.do" > "$D/lec.out" 2>&1 )
    result lec2 "$D/lec.out" || rc=1
fi
exit $rc
