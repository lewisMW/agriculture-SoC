#!/bin/bash
# =====================================================================
# run_swd_gl.sh -- the debug port from an outside SWD probe, on a build's
# routed netlist, with Icarus Verilog (no licence): tb_swd.v.
#
# Usage: ./run_swd_gl.sh <netlist_dir> [<run_dir>]
#   <netlist_dir>  the sign-off's simulation netlist (write_sim_netlist.tcl:
#                  openframe_project_wrapper.sim.v); its SDF is not used
#   <run_dir>      compile and run output (default: a new directory under
#                  ${TMPDIR:-/tmp}); outside the repository
# Runs, side by side (on build 7, 6 to 12 minutes of wall time in all, by the machine's load):
#   ok      regs                    the probe's register session, memories healthy   must PASS
#   dead    regs, data memory dead  the same with the data memory reading 0          must PASS
#   vc      vc                      halt at the ROM's reset vector, then resume      must PASS
#   rl      romless, dmem dead      the ROM-free start through the probe             must PASS
#   fprog   regs, FLASH_PROG high   CONTROL: the chip in reset, no answer            must FAIL
#   rlctl   romless, no resume      CONTROL: the program's two checks                must FAIL
# and on a netlist whose data memory is FLIP-FLOPS (the newer design: g_1k.u_ff),
# where "dead" is its array held at 0 (tb_swd.v +FF_DMEM_DEAD, one force a flop
# from the list this runner writes, swd_dmem_ff.vh) and the instruction memory
# is two 512-word blocks:
#   idead   regs, both instruction-memory blocks dead (+OF_DEAD_DFFRAM=DFFRAM512x32): the two
#           instruction-memory words read 0                                       must PASS
#   dctl    regs expecting a dead data memory, nothing killed: CONTROL           must FAIL
#           on exactly the data-memory check
#   ictl    regs expecting dead instruction-memory blocks, nothing killed:
#           CONTROL                                                               must FAIL
#           on exactly the two instruction-memory checks
# A run passes on "[SWD] END <test>: 0 errors", no MISMATCH, every one of its
# checks printed "ok" (their number is fixed per test), no timeout. A control
# must fail for its own reason: fprog with the identity read unanswered (ack
# 111), rlctl with exactly the two ROM-FREE checks failing and nothing else.
# The dead-memory runs need the data memory to be exactly one 256-word block
# (the four-converter chip: one "[DEADMEM]" line) or flip-flops (one "[DEADMEM]
# the flip-flop data memory" line); a netlist with another arrangement stops
# the runner (exit 2).
# Exit 0 only when the runs pass and the controls fail as they must.
# FP_PAD (default 35): FLASH_PROG's pad (14 on build 10 and earlier).
# DFFRAM512_KIND (default release): which 512-word block the design has (the
# released block's read data is 0 after an idle edge; repository: it holds).
#
# Env: OPENFRAME_PDK (default /opt/pdk/sky130A): sky130_fd_sc_hd's verilog
#      models; iverilog and vvp on PATH. KEEP=1 keeps the compiled image.
# Prints the bench's own [SWD] verdict lines only: never the compiler's lines
# (on a failed compile, only their count) nor the converter models' lines.
# What the bench does not model: tb_swd.v's header (unit delay, a simple pad
# model, no frame, no flash, no host, no OpenOCD or real probe).
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,33p' "$0"; exit 2; }
TOP=openframe_project_wrapper
NET="$(cd "$1" && pwd)" || exit 2
[ -f "$NET/$TOP.sim.v" ] || { echo "no $TOP.sim.v in $NET"; exit 2; }
if [ -n "${2:-}" ]; then mkdir -p "$2" && RUN="$(cd "$2" && pwd)" || exit 2
else RUN="$(mktemp -d "${TMPDIR:-/tmp}/run_swd_gl.XXXXXX")" || exit 2; fi
PDKV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
[ -f "$PDKV/sky130_fd_sc_hd.v" ] || { echo "no sky130_fd_sc_hd verilog models under $PDKV"; exit 2; }
ADC="$SD/../../../agriculture_soc_main/ADC/sim/sar_macro_model.v"
[ -f "$ADC" ] || { echo "no converter model $ADC"; exit 2; }
command -v iverilog > /dev/null && command -v vvp > /dev/null || { echo "iverilog and vvp must be on PATH"; exit 2; }
echo "run_swd_gl: netlist $NET, run directory $RUN"

# the data memory: the netlist's one 256-word block (four-converter chip), or flip-flops (the newer design)
n256=$(grep -c -E '^ *DFFRAM256x32 ' "$NET/$TOP.sim.v")
nff=$(grep -c -E '^ *sky130_fd_sc_hd__[a-z0-9_]+ +\\[^ ]*g_1k\.u_ff[^ ]*RAM_reg\[' "$NET/$TOP.sim.v")
n512=$(grep -c -E '^ *DFFRAM512x32 ' "$NET/$TOP.sim.v")
FFDEF=()
if [ "$n256" = 1 ] && [ "$nff" = 0 ]; then MEMK=block
elif [ "$n256" = 0 ] && [ "$nff" -gt 0 ] && [ "$n512" = 2 ]; then
    MEMK=ff
    # one force a flop of the data memory's array: its output held at 0 (the names are escaped identifiers: each
    # ends at a space); the file is the bench's include, never printed
    grep -o -E '^ *sky130_fd_sc_hd__[a-z0-9_]+ +\\[^ ]*g_1k\.u_ff[^ ]*RAM_reg\[[^ ]* ' "$NET/$TOP.sim.v" \
        | awk '{print "    force tb_swd.u_wrap." $2 " .Q = 1'"'"'b0;"}' > "$RUN/swd_dmem_ff.vh"
    [ "$(wc -l < "$RUN/swd_dmem_ff.vh")" = "$nff" ] || { echo "the force list does not hold the $nff flops"; exit 2; }
    FFDEF=(-DSWD_DMEM_FF=$nff -I"$RUN")
else
    echo "the netlist's data memory is neither one DFFRAM256x32 block nor flip-flops with two DFFRAM512x32 instruction blocks ($n256 256-word blocks, $nff data-memory flops, $n512 512-word blocks): the dead-memory cases do not apply as written"; exit 2
fi
case "${DFFRAM512_KIND:-release}" in release) I512=1;; repository) I512=0;; *) echo "DFFRAM512_KIND: release or repository"; exit 2;; esac
echo "run_swd_gl: data memory: $([ $MEMK = ff ] && echo "$nff flip-flops" || echo "one 256-word block"); FLASH_PROG on pad ${FP_PAD:-35}; 512-word block: ${DFFRAM512_KIND:-release}"

if ! iverilog -g2012 -DFUNCTIONAL -DUNIT_DELAY=#1 -DUSE_POWER_PINS -DOF_DFFRAM512_IDLE0=$I512 "${FFDEF[@]}" -Ptb_swd.FP_PAD=${FP_PAD:-35} -s tb_swd -o "$RUN/swd.vvp" \
        "$SD/tb_swd.v" "$SD/dffram_pg_models.v" "$NET/$TOP.sim.v" "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" \
        "$ADC" > "$RUN/compile.log" 2>&1; then
    echo "compile FAILED ($(wc -l < "$RUN/compile.log") lines in $RUN/compile.log)"; exit 2
fi
[ -s "$RUN/compile.log" ] && echo "compile: $(wc -l < "$RUN/compile.log") warning lines (in $RUN/compile.log)"

if [ $MEMK = ff ]; then DEAD="+FF_DMEM_DEAD"; DEADRE='^\[DEADMEM\] the flip-flop data memory reads 0'
else DEAD="+KILL_DMEM +OF_DEAD_DFFRAM=DFFRAM256x32"; DEADRE='^\[DEADMEM\] a DFFRAM256x32 block reads 0$'; fi
declare -A ARGS=( [ok]="+SWD_TEST=regs" [dead]="+SWD_TEST=regs $DEAD" [vc]="+SWD_TEST=vc"
                  [rl]="+SWD_TEST=romless $DEAD" [fprog]="+SWD_TEST=regs +FLASH_PROG_HIGH"
                  [rlctl]="+SWD_TEST=romless $DEAD +NO_RESUME"
                  [idead]="+SWD_TEST=regs +OF_DEAD_DFFRAM=DFFRAM512x32 +EXPECT_IMEM_DEAD"
                  [dctl]="+SWD_TEST=regs +EXPECT_DMEM_DEAD" [ictl]="+SWD_TEST=regs +EXPECT_IMEM_DEAD" )
declare -A NOK=( [regs]=14 [vc]=8 [romless]=10 )   # the checks each test makes
ORDER=(ok dead vc rl fprog rlctl); [ $MEMK = ff ] && ORDER+=(idead dctl ictl)
for t in "${ORDER[@]}"; do
    # shellcheck disable=SC2086
    ( cd "$RUN" && vvp -n swd.vvp ${ARGS[$t]} > "$RUN/$t.log" 2>&1; echo $? > "$RUN/$t.rc" ) &
done
wait
[ -n "${KEEP:-}" ] || rm -f "$RUN/swd.vvp"

RC=0
for t in "${ORDER[@]}"; do
    L="$RUN/$t.log"; test="${ARGS[$t]%% *}"; test="${test#+SWD_TEST=}"
    grep -a -E '^\[SWD\] (ok|MISMATCH|END|TIMEOUT|PARITY|test|NO_RESUME|FLASH_PROG|the data memory dead)|^\[DEADMEM\]' "$L" > "$RUN/$t.txt"
    nok=$(grep -a -c '^\[SWD\] ok ' "$L"); nmis=$(grep -a -c '^\[SWD\] MISMATCH ' "$L")
    end=$(sed -n -E 's/^\[SWD\] END [a-z]+: (.*)$/\1/p' "$L" | tail -1)
    ndead=$(grep -a -c -E "$DEADRE" "$L"); ndeadall=$(grep -a -c '^\[DEADMEM\]' "$L")
    n512d=$(grep -a -c '^\[DEADMEM\] a DFFRAM512x32 block reads 0$' "$L")
    why=""
    case "$t" in
    fprog)
        grep -a -q -E '^\[SWD\] [0-9.]+ us read DPIDR: ack 111 ' "$L" || why="the identity read was answered"
        [ "$nmis" -gt 0 ] && [ "$end" != "0 errors" ] || why="$why; it did not fail"
        [ -z "$why" ] && v="FAILS as it must (no answer from the port; $end)" ;;
    rlctl)
        m=$(grep -a '^\[SWD\] MISMATCH ' "$L" | grep -a -c 'ROM-FREE:')
        [ "$end" = "2 errors" ] && [ "$nmis" = 2 ] && [ "$m" = 2 ] || why="expected exactly the two ROM-FREE mismatches, got $nmis mismatches ($m ROM-FREE), END $end"
        [ "$ndead" = 1 ] && [ "$ndeadall" = 1 ] || why="$why; $ndeadall [DEADMEM] lines, not one dead data memory"
        [ -z "$why" ] && v="FAILS as it must (the program did not run without the resume)" ;;
    dctl|ictl)
        k=data; [ $t = ictl ] && k=instruction; want=1; [ $t = ictl ] && want=2
        m=$(grep -a '^\[SWD\] MISMATCH ' "$L" | grep -a -c "^\[SWD\] MISMATCH $k memory")
        [ "$end" = "$want errors" ] && [ "$nmis" = "$want" ] && [ "$m" = "$want" ] || why="expected exactly the $want $k-memory mismatch(es), got $nmis mismatches ($m of the $k memory), END $end"
        [ "$ndeadall" = 0 ] || why="$why; a block dead that should not be"
        [ -z "$why" ] && v="FAILS as it must (the check sees a working $k memory)" ;;
    *)
        [ "$end" = "0 errors" ] || why="END: ${end:-none}"
        [ "$nmis" = 0 ] || why="$why; $nmis mismatches"
        [ "$nok" = "${NOK[$test]}" ] || why="$why; $nok checks ok of ${NOK[$test]}"
        case "$t" in
        dead|rl) [ "$ndead" = 1 ] && [ "$ndeadall" = 1 ] || why="$why; $ndeadall [DEADMEM] lines, not one dead data memory";;
        idead)   [ "$n512d" = 2 ] && [ "$ndeadall" = 2 ] || why="$why; $ndeadall [DEADMEM] lines, not the two DFFRAM512x32 blocks";;
        *)       [ "$ndeadall" = 0 ] || why="$why; a block dead that should not be";;
        esac
        [ -z "$why" ] && v="PASS ($nok checks ok)" ;;
    esac
    grep -a -q '^\[SWD\] TIMEOUT' "$L" && why="$why; TIMEOUT"
    echo "--- $t (${ARGS[$t]}; vvp exit $(cat "$RUN/$t.rc"))"
    grep -a -E '^\[SWD\] (MISMATCH|END)|^\[DEADMEM\]' "$RUN/$t.txt" | sed 's/^/    /' | head -12
    if [ -n "$why" ]; then echo "    $t: WRONG: ${why#; }"; RC=1; else echo "    $t: $v"; fi
done
NP=4; NC=2; [ $MEMK = ff ] && { NP=5; NC=4; }
[ $RC = 0 ] && echo "SWD: PASSED ($NP runs pass, $NC controls fail as they must)" || echo "SWD: FAILED"
exit $RC
