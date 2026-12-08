#!/usr/bin/env bash
# =====================================================================
# make_cf_project.sh -- lay a stream-out out as a ChipFoundry project
# directory (the layout of their openframe_user_project template), ready
# for `cf precheck`.
#
# Usage: ./make_cf_project.sh <stream_dir> <project_dir>
#   <stream_dir>   output of run_stream_out.sh (GDS and .pg.flat.v)
#   <project_dir>  created or updated; keep it OUT of any public repository:
#                  the GDS and the gate netlist contain the synthesised design.
#
# What goes where (sources in ../cf):
#   gds/openframe_project_wrapper.gds      the stream GDS with the ADC macros' bus
#                                          texts as [n] (cf_relabel_gds.py)
#   verilog/gl/openframe_project_wrapper.v the flat netlist with power pins and
#                                          physical cells
#   verilog/gl/macros_blackbox.v           port-only modules for the DFFRAM blocks and the
#                                          ADC macros (black boxes in their LVS): ../cf's
#                                          file, completed from the LEF for an ADC macro
#                                          kind it does not have (cf_blackbox.py), and
#                                          every ADC macro the netlist instantiates then
#                                          checked against its LEF; a memory block
#                                          without a module there stops the script
#   verilog/gl/v*_connection.v             empty modules for the connection blocks
#   lvs/openframe_project_wrapper/         lvs_config.json (the macros the netlist
#                                          instantiates as abstracts, EXTRACT_TYPE
#                                          analog as in the template)
#                                          and a CVC power file that adds the
#                                          macros' outputs as driven inputs (for
#                                          running CVC by hand: cf-precheck 1.3.7
#                                          does not read a project power file)
#   .cf/project.json                       only if absent: the two fields the local
#                                          precheck reads (`cf init` writes the real one)
#
# The PDK copy the precheck uses comes from `cf setup --only-pdk` in the project
# directory. Stream out with PDK_ROOT=<project_dir>/dependencies/pdks/sky130A so
# that the standard-cell layouts are the version their LVS netlists describe
# (five cells differ from older PDK copies, conb_1 among them).
#
# First of all the netlist's hard blocks are counted (block_census.py): its ADC macros
# must be the configuration's, converter by converter (config.tcl's adc_macros as the
# build resolved it), or nothing is written: a project made from another build's
# stream-out than this tree's would be sent under this tree's name.
# =====================================================================
set -euo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -eq 2 ] || { sed -n '2,28p' "$0"; exit 2; }
ST="$(cd "$1" && pwd)"; PRJ="$2"
TOP=openframe_project_wrapper
CF="$SD/../cf"
[ -f "$ST/$TOP.gds" ] && [ -f "$ST/$TOP.pg.flat.v" ] || { echo "no $TOP.gds / $TOP.pg.flat.v in $ST"; exit 2; }
python3 "$SD/block_census.py" "$ST/$TOP.pg.flat.v" || { echo "make_cf_project.sh: the netlist's blocks are not the configuration's: no project made"; exit 1; }
# the macro cells the netlist instantiates
ADC_USED="$(sed -n -E 's/^\s*((sar_afe|sar_macro)[A-Za-z0-9_]*)\s+\S+\s*\(.*$/\1/p' "$ST/$TOP.pg.flat.v" | sort -u | tr '\n' ' ')"
MEM_USED="$(sed -n -E 's/^\s*((DFFRAM|RAM[0-9])[A-Za-z0-9_]*)\s+\S+\s*\(.*$/\1/p' "$ST/$TOP.pg.flat.v" | sort -u | tr '\n' ' ')"
[ -n "$ADC_USED" ] || { echo "make_cf_project.sh: no ADC macro instance in $ST/$TOP.pg.flat.v"; exit 1; }
mkdir -p "$PRJ/.cf" "$PRJ/gds" "$PRJ/verilog/gl" "$PRJ/verilog/rtl" "$PRJ/lvs/$TOP"
PRJ="$(cd "$PRJ" && pwd)"

klayout -b -r "$SD/cf_relabel_gds.py" -rd gds="$ST/$TOP.gds" -rd out="$PRJ/gds/$TOP.gds.new"
mv -f "$PRJ/gds/$TOP.gds.new" "$PRJ/gds/$TOP.gds"
ln -f "$ST/$TOP.pg.flat.v" "$PRJ/verilog/gl/$TOP.v" 2>/dev/null || cp -f "$ST/$TOP.pg.flat.v" "$PRJ/verilog/gl/$TOP.v"
# the black boxes: ../cf's file, an ADC macro kind it lacks added from the macro's LEF, then
# every ADC macro used checked against its LEF, and every memory block used must be there
python3 "$SD/cf_blackbox.py" complete "$CF/macros_blackbox.v" "$PRJ/verilog/gl/macros_blackbox.v" $ADC_USED
python3 "$SD/cf_blackbox.py" check "$PRJ/verilog/gl/macros_blackbox.v" $ADC_USED
for m in $MEM_USED; do
    grep -q -E "^module $m \(" "$PRJ/verilog/gl/macros_blackbox.v" \
        || { echo "make_cf_project.sh: no module $m in ../cf/macros_blackbox.v (a memory block the netlist instantiates)"; exit 1; }
done
echo "black boxes: ADC macros $ADC_USED; memory blocks $MEM_USED"
for c in vccd1_connection vssd1_connection; do
    printf 'module %s ();\nendmodule\n' "$c" > "$PRJ/verilog/gl/$c.v"
done
# the wrapper's RTL of the BUILD: from the build's own tree when the chain checks another
# build's database with this tree's scripts (OF_FLOW_DIR, its Cadence directory)
RTL="$SD/../rtl"; [ -n "${OF_FLOW_DIR:-}" ] && RTL="$OF_FLOW_DIR/../rtl"
[ -f "$RTL/$TOP.v" ] || { echo "make_cf_project.sh: no $RTL/$TOP.v"; exit 1; }
echo "RTL of the wrapper from $(cd "$RTL" && pwd)"
cp -f "$RTL/$TOP.v" "$RTL/CF_gpio_config.v" "$PRJ/verilog/rtl/"
cp -f "$CF/cvc.power.$TOP" "$PRJ/lvs/$TOP/"
# lvs_config.json with EXTRACT_ABSTRACT naming exactly the macro cells this netlist
# instantiates (the DFFRAM blocks and the ADC macros, whichever kinds and variants
# config.tcl's adc_macros chose); the precheck's own filter would drop names that
# are not in the layout, but a stale name should not get that far. The ADC macros are
# also listed in EXTRACT_CREATE_SUBCUT: the shuttle's flow then draws its substrate cut
# (81/53) round each one, as our own full LVS does (lvs_isolate_macros.py), so that a
# comparison at device level would not join the chip's two grounds through the one
# substrate (review round 4, physev-4; harmless while the macros are abstract)
python3 - "$CF/lvs_config.json" "$ST/$TOP.pg.flat.v" "$PRJ/lvs/$TOP/lvs_config.json" <<'PY'
import json, re, sys
cfg, net, out = sys.argv[1:]
c = json.load(open(cfg))
used = sorted(set(re.findall(r"^\s*((?:DFFRAM\w+|sar_afe\w*|sar_macro\w*))\s+\S+\s*\(", open(net, errors="replace").read(), re.M)))
if not any(u.startswith(("sar_afe", "sar_macro")) for u in used):
    sys.exit("make_cf_project.sh: no ADC macro instance in %s" % net)
c["EXTRACT_ABSTRACT"] = used
c["EXTRACT_CREATE_SUBCUT"] = [u for u in used if u.startswith(("sar_afe", "sar_macro"))]
open(out, "w").write(json.dumps(c, indent="\t") + "\n")
print("lvs_config.json: EXTRACT_ABSTRACT %s; EXTRACT_CREATE_SUBCUT %s" % (" ".join(used), " ".join(c["EXTRACT_CREATE_SUBCUT"])))
PY
[ -f "$PRJ/.cf/project.json" ] || cp "$CF/project.json" "$PRJ/.cf/project.json"
echo "project directory ready: $PRJ"
[ -d "$PRJ/dependencies/pdks/sky130A" ] || echo "note: no PDK there yet: run  cf setup --only-pdk --project-root $PRJ"
