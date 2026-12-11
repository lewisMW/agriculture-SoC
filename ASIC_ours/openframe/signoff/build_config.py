#!/usr/bin/env python3
"""build_config.py -- what the build under check is made of, read from the BUILD'S OWN
records, so that no sign-off step judges a database against the configuration of the tree
its scripts happen to be in (run_chain.sh's CHAIN_DB makes the two different), and so that
a build whose memory fell back to another arrangement, or to the other hardening of the
512-word block, cannot pass unnoticed.

The records (each written by the build, none by the sign-off):
  <db>/libs/lef/DFFRAM512x32.lef        the LEF the database was built with. Its SIZE line
                                        says which hardening it is (the test config.tcl
                                        itself applies): repository or release
  <outputs>/../logs/01_synth.log        the build's echo of config.tcl's line
                                        "set of_dffram512 <kind>" (when the log is there)
  <outputs>/of_mem_config.vh            the address width of each memory region; an
                                        OF_HARDEN_* line there would override the RTL's
  <outputs>/../../rtl/sl_sram_dffram.v  the build tree's memory wrapper: the defaults of its
                                        switches OF_HARDEN_DMEM_128, _DMEM_FF, _IMEM_FF,
                                        _EXPRAM_FF and _FF_SCAN (are the flip-flop memories
                                        on the scan chains; a tree from before a switch
                                        has none: 0)
  <outputs>/of_adc_macros.txt           the macro of each converter, as config.tcl resolved
                                        it (adc_macros.py reads it: OF_BUILD_OUTPUTS)
  <outputs>/../../rtl/openframe_project_wrapper.v   the build tree's wrapper: the flash read
                                        block's one switch, "localparam OF_HARDEN_XIP = 0|1;"
                                        (a tree from before the feature has no such line: 0)
  <outputs>/of_mem_config.vh            `define OF_HARDEN_ADC2ND: the second sensing peripheral

  build_config.py dffram512 --db <db> [--outputs <dir>] [--other-build]
      the 512-word block's hardening, from the database; exit 1 if the build's synthesis
      log, OF_DFFRAM512 in the environment or (without --other-build) this tree's
      config.tcl says otherwise. --other-build: the database is another build's than this
      tree's (CHAIN_DB): a different line in this tree's config.tcl is then stated, not
      failed, and the database's is used.
  build_config.py memories [--outputs <dir>]
      the memory arrangement the build's records give: per region its blocks and its
      flip-flop words, then the totals as "<cell>=<n> ..." (block_census.py judges the
      layout's netlist against it, region by region)
  build_config.py offchain [--outputs <dir>]
      the scan cells that may be on NO scan chain, as scan_membership.py --off-chain takes
      them: the configuration block's 16 self-looped cells and, for each memory the records
      give as flip-flops (kept off the chains: OF_HARDEN_FF_SCAN 0), that array's ADDRESS
      REGISTER by its name and its width, log2 of the array's words: 6 for 64 words, 7 for
      128, 8 for 256, 9 for 512 (a 1 kword instruction memory is two 512-word arrays: 9
      and 9; the wrapper builds no larger array). They are scan-type cells because
      synthesis used the scan multiplexer as the register's enable; they are on no chain
      because the array's level is kept out of scan. No scan test can load or observe
      them. (The one enable flop of an expansion RAM's array has no enable of its own to
      fold into a scan multiplexer: synthesis makes it a PLAIN flop, which the census
      counts; it is not in this list.)
  build_config.py ffscan [--outputs <dir>]
      on or off: are the flip-flop memories of the build on the scan chains, as its records
      say (the switch OF_HARDEN_FF_SCAN of the build tree's rtl/sl_sram_dffram.v; off for a
      tree without the switch). For ffscan_struct_check.py --expect.
  build_config.py chain --db <db> --outputs <dir> [--other-build] [--env <file>]
      both of the above and the macro list, as run_chain.sh states them at the head of a
      chain; with --env the variables the steps need are written to <file> (sh syntax):
      OF_DFFRAM512, OF_BUILD_OUTPUTS.
<outputs> defaults to OF_BUILD_OUTPUTS, else ../Cadence/outputs of this tree.
"""
import os
import re
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
TREE_CONFIG = os.path.join(HERE, "..", "Cadence", "scripts", "config.tcl")
TREE_OUTPUTS = os.path.join(HERE, "..", "Cadence", "outputs")

# config.tcl's own test of which DFFRAM512x32 a LEF is (the two hardenings have one name)
SIZE512 = {"repository": "SIZE 1199.160 BY 1031.665", "release": "SIZE 1186.960 BY 1021.295"}

# the memory regions: (name, the define of its address width in of_mem_config.vh, what its
# instances are named by in a flat netlist)
REGIONS = [("instruction memory", "OF_IMEM_AW", "u_region_imem"),
           ("data memory", "OF_DMEM_AW", "u_region_dmem"),
           ("expansion RAM L", "OF_EXPRAM_L_AW", "u_region_expram_l"),
           ("expansion RAM H", "OF_EXPRAM_H_AW", "u_region_expram_h")]
SWITCHES = ("OF_HARDEN_DMEM_128", "OF_HARDEN_DMEM_FF", "OF_HARDEN_IMEM_FF", "OF_HARDEN_EXPRAM_FF", "OF_HARDEN_FF_SCAN")
MEM_CELLS = ("DFFRAM512x32", "DFFRAM256x32", "DFFRAM128x32")
FF_SLACK = 64       # flops a flip-flop memory may hold beyond its 32 per word (its address register)


class Bad(Exception):
    pass


def outputs_dir(given=None):
    return os.path.normpath(given or os.environ.get("OF_BUILD_OUTPUTS") or TREE_OUTPUTS)


# ---- the 512-word block ---------------------------------------------------------------
def lef_kind(lef):
    """repository | release from a DFFRAM512x32 LEF's SIZE line"""
    head = open(lef, errors="replace").read(4000)
    for kind, size in SIZE512.items():
        if size in head:
            return kind
    raise Bad("%s is neither hardening of DFFRAM512x32 (%s)" % (lef, " / ".join(SIZE512.values())))


def db_dffram512(db):
    """(kind or None, the LEF) from the database: None if it was built without that LEF"""
    lef = os.path.join(db, "libs", "lef", "DFFRAM512x32.lef")
    if not os.path.exists(lef):
        return None, lef
    return lef_kind(lef), lef


def config_line(path):
    """config.tcl's own "set of_dffram512 <kind>" (None: a tree from before the switch)"""
    if not os.path.exists(path):
        return None
    m = re.search(r"^set of_dffram512\s+(\w+)", open(path).read(), re.M)
    return m.group(1) if m else None


def log_dffram512(outputs):
    """(kind or None, the log) from the build's synthesis log: the echo of config.tcl's line"""
    log = os.path.normpath(os.path.join(outputs, "..", "logs", "01_synth.log"))
    if not os.path.exists(log):
        return None, log
    kinds = set()
    with open(log, errors="replace") as fh:
        for line in fh:
            if "set of_dffram512" in line:
                m = re.search(r"^@file(?:\(config\.tcl\))? \d+: set of_dffram512\s+(\w+)\s*$", line)
                if m:
                    kinds.add(m.group(1))
    if len(kinds) > 1:
        raise Bad("%s echoes config.tcl's of_dffram512 as %s" % (log, " and ".join(sorted(kinds))))
    return (kinds.pop() if kinds else None), log


def dffram512(db, outputs, other_build, say=print):
    """the hardening the database holds, cross-checked; raises Bad on a contradiction"""
    kind, lef = db_dffram512(db)
    if kind is None:
        say("DFFRAM512x32: the database has no %s (built without the block's LEF): nothing to cross-check" % lef)
        return None
    say("DFFRAM512x32: the %s block (the database's own LEF, %s: %s)" % (kind, lef, SIZE512[kind]))
    lk, log = log_dffram512(outputs)
    if lk is None:
        say("  the build's synthesis log: no of_dffram512 line (%s): a build from before the switch, or no log" % log)
    elif lk != kind:
        raise Bad("the database holds the %s DFFRAM512x32, the build's synthesis log says of_dffram512 %s (%s): the database and the outputs are not one build's" % (kind, lk, log))
    else:
        say("  the build's synthesis log agrees (set of_dffram512 %s)" % lk)
    env = os.environ.get("OF_DFFRAM512")
    if env and env != kind:
        raise Bad("OF_DFFRAM512=%s in the environment, the database holds the %s block" % (env, kind))
    tk = config_line(TREE_CONFIG) or "repository"
    if tk != kind:
        if not other_build:
            raise Bad("the database holds the %s DFFRAM512x32, this tree's config.tcl says of_dffram512 %s: the database is not this tree's build (give it as CHAIN_DB, another build's, if that is meant)" % (kind, tk))
        say("  NOTE: this tree's config.tcl says of_dffram512 %s; the database is another build's and ITS block (%s) is used by every step" % (tk, kind))
    else:
        say("  this tree's config.tcl agrees")
    return kind


# ---- the memories ---------------------------------------------------------------------
def defines(path, numeric=True):
    """{name: value} of the `define lines of a Verilog header"""
    out = {}
    for m in re.finditer(r"^\s*`define\s+(\w+)[ \t]*(\S*)", open(path, errors="replace").read(), re.M):
        v = m.group(2)
        out[m.group(1)] = int(v) if (numeric and v.isdigit()) else v
    return out


def memory_records(outputs):
    """(address widths {define: bits}, switches {name: value}, [where each came from])"""
    vh = os.path.join(outputs, "of_mem_config.vh")
    if not os.path.exists(vh):
        raise Bad("no %s: the build recorded no memory configuration (OF_BUILD_OUTPUTS, or --outputs, names the build's Cadence/outputs)" % vh)
    d = defines(vh)
    aw = {}
    for _, key, _ in REGIONS:
        if not isinstance(d.get(key), int):
            raise Bad("%s has no `define %s <bits>" % (vh, key))
        aw[key] = d[key]
    rtl = os.path.normpath(os.path.join(outputs, "..", "..", "rtl", "sl_sram_dffram.v"))
    if not os.path.exists(rtl):
        raise Bad("no %s: the memory switches of the build's tree cannot be read (the outputs directory must be the build tree's own Cadence/outputs)" % rtl)
    r = defines(rtl)
    sw, src = {}, ["%s (address widths)" % vh]
    for s in SWITCHES:
        if isinstance(d.get(s), int):
            sw[s] = d[s]
            src.append("%s from of_mem_config.vh" % s)
        elif isinstance(r.get(s), int):
            sw[s] = r[s]
        else:
            sw[s] = 0       # a tree from before this switch: the feature is not in its RTL
    src.append("%s (switches: %s)" % (rtl, ", ".join("%s %d%s" % (s[10:], sw[s], "" if s in r or s in d else " (not in this tree's RTL)") for s in SWITCHES)))
    return aw, sw, src


def memory_plan(aw, sw):
    """[(region, tag, {cell: instances}, flip-flop words)]: sl_sram_dffram.v's generate, restated"""
    plan = []
    for region, key, tag in REGIONS:
        a, blocks, ff = aw[key], {}, 0
        if a == 12:
            f = sw["OF_HARDEN_IMEM_FF"]
            if f == 4096:
                ff = 1024
            elif f == 2048:
                blocks, ff = {"DFFRAM512x32": 1}, 512
            elif f == 0:
                blocks = {"DFFRAM512x32": 2}
            else:
                raise Bad("OF_HARDEN_IMEM_FF is %d: 0, 2048 or 4096" % f)
        elif a == 11:
            blocks = {"DFFRAM512x32": 1}
        elif a == 10:
            f, s = sw["OF_HARDEN_DMEM_FF"], sw["OF_HARDEN_DMEM_128"]
            if f == 1024:
                ff = 256
            elif f == 512 and s:
                blocks, ff = {"DFFRAM128x32": 1}, 128
            elif f == 256 and s:
                blocks, ff = {"DFFRAM128x32": 2}, 64
            elif f in (256, 512):
                blocks, ff = {"DFFRAM256x32": 1}, f // 4
            elif f == 0 and s:
                blocks = {"DFFRAM128x32": 2}
            elif f == 0:
                blocks = {"DFFRAM256x32": 1}
            else:
                raise Bad("OF_HARDEN_DMEM_FF is %d: 0, 256, 512 or 1024" % f)
        elif a == 9:
            f = sw["OF_HARDEN_EXPRAM_FF"]
            if f == 512:
                ff = 128
            elif f == 0:
                blocks = {"DFFRAM128x32": 1}
            else:
                raise Bad("OF_HARDEN_EXPRAM_FF is %d: 0 or 512" % f)
        else:
            raise Bad("%s: no arrangement of blocks for an address width of %d (%s)" % (region, a, key))
        plan.append((region, tag, blocks, ff))
    return plan


CFG_OFFCHAIN = ("u_nanosoc_chip_cfg/", 16)      # the mode-capture block's self-looped scan cells


def ff_arrays(aw, sw):
    """[(region, tag, array instance, words, has an enable flop)]: the flip-flop arrays of sl_sram_dffram.v"""
    out = []
    for region, key, tag in REGIONS:
        a = aw[key]
        if a == 12 and sw["OF_HARDEN_IMEM_FF"] in (2048, 4096):
            out.append((region, tag, "u_ff_lo", 512, False))
            if sw["OF_HARDEN_IMEM_FF"] == 4096:
                out.append((region, tag, "u_ff_hi", 512, False))
        elif a == 10 and sw["OF_HARDEN_DMEM_FF"] in (256, 512, 1024):
            out.append((region, tag, "u_ff", sw["OF_HARDEN_DMEM_FF"] // 4, False))
        elif a == 9 and sw["OF_HARDEN_EXPRAM_FF"] == 512:
            out.append((region, tag, "u_ff", 128, True))
    return out


def offchain_spec(outputs):
    """the --off-chain items of scan_membership.py for this build: [(item text, what it is)]"""
    aw, sw, _ = memory_records(outputs)
    items = [("%s=%d" % CFG_OFFCHAIN, "the configuration block's mode-capture cells")]
    if not sw.get("OF_HARDEN_FF_SCAN", 0):
        for region, tag, arr, words, en in ff_arrays(aw, sw):
            bits = words.bit_length() - 1
            items.append((r"re:%s\w*u_sram[_/]g_\w+\.%s[_/]m[_/]a_q_reg\[=%d" % (tag, arr, bits),
                          "the address register of the %s's %d-word flip-flop array %s" % (region, words, arr)))
    return items


def totals(plan):
    t = dict.fromkeys(MEM_CELLS, 0)
    for _, _, blocks, _ in plan:
        for c, n in blocks.items():
            t[c] += n
    return t


def plan_text(plan):
    out = []
    for region, tag, blocks, ff in plan:
        what = ["%s x%d" % kv for kv in sorted(blocks.items())]
        if ff:
            what.append("flip-flops for %d words (%d flops)" % (ff, 32 * ff))
        out.append("  %-18s %s" % (region + ":", " + ".join(what)))
    out.append("  in all: %s" % " ".join("%s=%d" % (c, n) for c, n in totals(plan).items()))
    return out


def memories(outputs, say=print):
    aw, sw, src = memory_records(outputs)
    plan = memory_plan(aw, sw)
    say("memories, from the build's records:")
    for s in src:
        say("  record: %s" % s)
    for line in plan_text(plan):
        say(line)
    return plan


# ---- the features ---------------------------------------------------------------------
XIP_FLOPS = 160         # the flash read block's flops in the RTL (159 in g_xip.u_xip_flash, 1 g_xip.dph_xip)


def features(outputs):
    """{'xip': 0|1, 'adc2nd': bool, 'src': [...]}: the round's switches as the build's tree has them"""
    wr = os.path.normpath(os.path.join(outputs, "..", "..", "rtl", "openframe_project_wrapper.v"))
    if not os.path.exists(wr):
        raise Bad("no %s: the build tree's wrapper cannot be read (the outputs directory must be the build tree's own Cadence/outputs)" % wr)
    m = re.search(r"^localparam OF_HARDEN_XIP\s*=\s*([01]);", open(wr, errors="replace").read(), re.M)
    xip = int(m.group(1)) if m else 0
    vh = os.path.join(outputs, "of_mem_config.vh")
    second = os.path.exists(vh) and "OF_HARDEN_ADC2ND" in defines(vh, numeric=False)
    return {"xip": xip, "adc2nd": second,
            "src": ["flash read block %s (%s)" % ("ON" if xip else "off", "localparam OF_HARDEN_XIP = %d in %s" % (xip, wr) if m else "no OF_HARDEN_XIP line in %s" % wr),
                    "second sensing peripheral %s (%s`define OF_HARDEN_ADC2ND in %s)" % ("ON" if second else "off", "" if second else "no ", vh)]}


# ---- the macros -----------------------------------------------------------------------
def macros(outputs, other_build, say=print):
    f = os.path.join(outputs, "of_adc_macros.txt")
    env = os.environ.get("ADC_MACROS", "").split()
    rec = open(f).read().split() if os.path.exists(f) else []
    if env:
        say("ADC macros: ADC_MACROS (environment): %s" % " ".join(env))
        if rec and rec != env:
            raise Bad("ADC_MACROS in the environment (%s) is not the build's own record (%s: %s)" % (" ".join(env), f, " ".join(rec)))
        return env
    if rec:
        say("ADC macros: %s (the build's record, %s)" % (" ".join(rec), f))
        return rec
    if other_build:
        raise Bad("the build recorded no macro list (no %s: a build from before that record) and the database is another build's than this tree's: give its macros as ADC_MACROS=\"<macro of converter 0> ...\"" % f)
    say("ADC macros: no record of the build (%s); this tree's config.tcl is used (adc_macros.py)" % f)
    return None


def args_of(argv):
    a = {"other": False}
    i = 0
    while i < len(argv):
        if argv[i] == "--other-build":
            a["other"] = True
            i += 1
        elif argv[i] in ("--db", "--outputs", "--env") and i + 1 < len(argv):
            a[argv[i][2:]] = argv[i + 1]
            i += 2
        else:
            sys.exit(__doc__)
    return a


def main(argv):
    if not argv:
        sys.exit(__doc__)
    cmd, a = argv[0], args_of(argv[1:])
    outs = outputs_dir(a.get("outputs"))
    try:
        if cmd == "dffram512" and "db" in a:
            k = dffram512(a["db"], outs, a["other"], say=lambda s: print(s, file=sys.stderr))
            print(k or "none")
        elif cmd == "memories":
            memories(outs)
        elif cmd == "offchain":
            print(",".join(i for i, _ in offchain_spec(outs)))
            for i, w in offchain_spec(outs):
                print("  %s: %s" % (i, w), file=sys.stderr)
        elif cmd == "ffscan":
            print("on" if memory_records(outs)[1].get("OF_HARDEN_FF_SCAN", 0) else "off")
        elif cmd == "chain" and "db" in a:
            print("build_config.py: database %s" % a["db"])
            print("                 outputs  %s%s" % (outs, " (another build's than this tree's: CHAIN_DB)" if a["other"] else ""))
            kind = dffram512(a["db"], outs, a["other"])
            macros(outs, a["other"])
            memories(outs)
            for s in features(outs)["src"]:
                print("feature: %s" % s)
            if "env" in a:
                with open(a["env"], "w") as fh:
                    if kind:
                        fh.write("export OF_DFFRAM512=%s\n" % kind)
                    fh.write("export OF_BUILD_OUTPUTS='%s'\n" % outs)
            print("BUILD_CONFIG: PASS (the build's own records agree with each other%s)" % ("" if a["other"] else " and with this tree"))
        else:
            sys.exit(__doc__)
    except Bad as e:
        print("FAIL: %s" % e)
        print("BUILD_CONFIG: FAIL")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
