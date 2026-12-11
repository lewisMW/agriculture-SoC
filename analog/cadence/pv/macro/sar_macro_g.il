; sar_macro_g.il -- the schematics below `sar_macro_g`, the converter for a sensor near ground (SKILL, batch).
;
;   MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_g.il
;
; `sar_macro_g` is `sar_macro_hv` (the analog team's core `sar` with the thick-oxide sampling switch, and the
; vdda decoupling) with a common-mode lift made on the core's OWN capacitor arrays. While `sample` is high, and
; for a delay made inside the macro after it falls, some bit drivers are held in a "sampling" state; when they
; are released, both top plates rise by the same step, and the conversion goes on from 0x80 / 0x7F as always:
;
;   lift<1:0>   sampling state (P / N)   released to    both top plates rise by
;   00          0x80 / 0x7F              0x80 / 0x7F    0 (exactly sar_macro_hv)
;   01          0xC0 / 0xBF              0x80 / 0x7F    64/256 of vref  (0.45 V)
;   1x          0xFF / 0xFE              0x80 / 0x7F    127/256 of vref (0.89 V)
;
; A control word bit at 1 puts its bottom plate at 0 (the bit drivers invert), so P is lifted by its bits 6..0
; (or bit 6) going from 1 to 0, and N by its bit 7 going from 1 to 0 with bit 0 (or bit 6) going back from 0 to 1.
; No capacitor is added, so the gain and the codes do not change.
;
;   hold  = sample | (sample delayed)     rises with `sample`, falls a delay after `sample` has fallen
;   hla   = hold & (lift1 | lift0)        hlh = hold & lift1        hlq = hold & lift0 & !lift1
;   P:  core ctlp<6> = ctlp<6> | hla      core ctlp<5:0> = ctlp<5:0> | hlh
;   N:  core ctln<7> = ctln<7> | hla      core ctln<6> = ctln<6> & !hlq      core ctln<0> = ctln<0> & !hlh
;
; The delay line (six `sarg_dly`) is made of the sampling switch's own thick-oxide devices at the same gate
; drive, so it follows the switch's turn-off over process, supply and temperature: the lift cannot start before
; the switch has opened.
;
; Cells written here, all new and ours, in the library sar_adc. The analog team's cells are instantiated as
; they are (`cdac_8b`, `comparator`, `RS_latch`, `inverter_V2`, and `inverter` for every inverter of the lift):
;   sarg_nor2     two-input NOR of the devices of the team's `inverter` (0.42/0.15 n, 0.55/0.15 p)
;   sarg_dly      one stage of the delay line
;   sar_g         the core: the instances of `sar`, as `sar` connects them, behind the lift gates
; The layouts of these cells come from macro/sar_g_lay.py. The macro `sar_macro_g` (the core, the decoupling
; devices, the pins) is made, layout and schematic, by macro/sar_macro.il with MACRO_CORE=sar_g (pv/README.md).

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib src insts conns pins y gate isP)
lib = "sar_adc"
; one FET: instance spec with the parameters the pcell's callback would set (per finger, one finger)
procedure(sgFet(nm cell x y d g s b w l)
  let((wn)
    wn = cdfParseFloatString(w) * 1e6       ; um
    list(nm "sky130_fd_pr_main" cell x y
         ; stubs point away from the symbol: the n-channel symbols have D on top, the p-channel ones S
         if(rexMatchp("^pfet" cell)
           list(list("D" d "down") list("G" g "left") list("S" s "up") list("B" b "right"))
           list(list("D" d "up") list("G" g "left") list("S" s "down") list("B" b "right")))
         list(list("l" "string" l) list("fw" "string" w) list("fingers" "string" "1")
              list("w" "string" w) list("m" "string" "1")
              list("as" "string" sprintf(nil "%gp" wn * 0.265)) list("ad" "string" sprintf(nil "%gp" wn * 0.265))
              list("ps" "string" sprintf(nil "%gu" 2.0 * (wn + 0.265)))
              list("pd" "string" sprintf(nil "%gu" 2.0 * (wn + 0.265)))))))

; ---- sarg_nor2: y = !(a | b); the n-channel pair in parallel, the p-channel pair in series (a next to vdd)
m1SymDropStale(lib "sarg_nor2" '("a" "b" "y" "vdd" "vss"))
m1SchBuild(lib "sarg_nor2"
  list(sgFet("NM0" "nfet_01v8" 0.0 0.0 "y" "a" "vss" "vss" "420n" "150n")
       sgFet("NM1" "nfet_01v8" 4.0 0.0 "y" "b" "vss" "vss" "420n" "150n")
       sgFet("PM0" "pfet_01v8" 8.0 0.0 "n1" "a" "vdd" "vdd" "550n" "150n")
       sgFet("PM1" "pfet_01v8" 12.0 0.0 "y" "b" "n1" "vdd" "550n" "150n"))
  '(("a" "input" -4.0 6.0) ("b" "input" -4.0 5.0) ("y" "output" 18.0 5.5)
    ("vdd" "inputOutput" -4.0 8.0) ("vss" "inputOutput" -4.0 -4.0)))

; ---- sarg_dly: an inverter of the sampling switch's thick-oxide devices (the sizes of its Ms1, Ms2, M3, M4),
;      loaded by a thick-oxide MOS capacitor of 5 x 4 um
m1SymDropStale(lib "sarg_dly" '("a" "y" "vdd" "vss"))
m1SchBuild(lib "sarg_dly"
  list(sgFet("NM0" "nfet_g5v0d10v5" 0.0 0.0 "y" "a" "vss" "vss" "1u" "500n")
       sgFet("PM0" "pfet_g5v0d10v5" 4.0 0.0 "y" "a" "vdd" "vdd" "1u" "500n")
       sgFet("NC0" "nfet_g5v0d10v5" 8.0 0.0 "vss" "y" "vss" "vss" "5u" "4u"))
  '(("a" "input" -4.0 6.0) ("y" "output" 14.0 5.5)
    ("vdd" "inputOutput" -4.0 8.0) ("vss" "inputOutput" -4.0 -4.0)))

; ---- sar_g: every instance of the team's `sar`, connected as `sar` connects it, except that the two
;      arrays' control words come from the lift gates
src = dbOpenCellViewByType(lib "sar" "schematic" nil "r")
unless(src error("no sar_adc/sar/schematic"))
insts = nil
let((n)
  n = 0
  foreach(i src~>instances
    unless(i~>libName == "basic"
      isP = nil
      when(i~>cellName == "cdac_8b"
        foreach(it i~>instTerms
          when(it~>name == "vin"
            isP = case(it~>net~>name ("vp" 'p) ("vn" 'n) (t error("cdac_8b %s: vin is on %s" i~>name it~>net~>name)))))
        unless(isP error("cdac_8b %s has no vin" i~>name)))
      conns = mapcar(lambda((it)
                       list(it~>name
                            cond((isP == 'p && it~>name == "ctl<7:0>"
                                  unless(it~>net~>name == "ctlp<7:0>" error("P array's ctl is on %s" it~>net~>name))
                                  "ctlp<7>,pc<6:0>")
                                 (isP == 'n && it~>name == "ctl<7:0>"
                                  unless(it~>net~>name == "ctln<7:0>" error("N array's ctl is on %s" it~>net~>name))
                                  "nc7,nc6,ctln<5:1>,nc0")
                                 (t it~>net~>name))))
                     i~>instTerms)
      when(i~>cellName == "cdac_8b" && !assoc("ctl<7:0>" conns) error("cdac_8b %s has no ctl<7:0>" i~>name))
      insts = cons(list(i~>name i~>libName i~>cellName 10.0 * mod(n 6) 12.0 * (n / 6) conns
                        mapcar(lambda((p) list(p~>name p~>valueType p~>value)) i~>prop))
                   insts)
      n = n + 1))
  printf("SARG sar_g: %d instances taken from sar\n" n))
procedure(sgGate(nm cell x y nets)
  ; nets: in pin order (a [b] y), supplies vdda / vssa
  let((names)
    names = case(cell ("inverter" '("in" "out")) ("sarg_dly" '("a" "y")) (t '("a" "b" "y")))
    list(nm "sar_adc" cell x y
         append(mapcar(lambda((t0 n0) list(t0 n0)) names nets) '(("vdd" "vdda") ("vss" "vssa"))))))
gate = list(
  sgGate("XD0" "sarg_dly" 0.0 -10.0 '("sample" "d0"))  sgGate("XD1" "sarg_dly" 4.0 -10.0 '("d0" "d1"))
  sgGate("XD2" "sarg_dly" 8.0 -10.0 '("d1" "d2"))      sgGate("XD3" "sarg_dly" 12.0 -10.0 '("d2" "d3"))
  sgGate("XD4" "sarg_dly" 16.0 -10.0 '("d3" "d4"))     sgGate("XD5" "sarg_dly" 20.0 -10.0 '("d4" "d5"))
  sgGate("XHB" "sarg_nor2" 24.0 -10.0 '("d5" "sample" "holdb"))
  sgGate("XL0B" "inverter" 0.0 -14.0 '("lift<0>" "l0b"))
  sgGate("XQ" "sarg_nor2" 4.0 -14.0 '("l0b" "lift<1>" "q"))
  sgGate("XQB" "inverter" 8.0 -14.0 '("q" "qb"))
  sgGate("XHQ" "sarg_nor2" 12.0 -14.0 '("qb" "holdb" "hlq"))
  sgGate("XL1B" "inverter" 16.0 -14.0 '("lift<1>" "l1b"))
  sgGate("XHH" "sarg_nor2" 20.0 -14.0 '("l1b" "holdb" "hlh"))
  sgGate("XLN" "sarg_nor2" 24.0 -14.0 '("lift<0>" "lift<1>" "lnone"))
  sgGate("XHA" "sarg_nor2" 28.0 -14.0 '("lnone" "holdb" "hla"))
  sgGate("XGP6" "sarg_nor2" 0.0 -18.0 '("ctlp<6>" "hla" "pb6")) sgGate("XIP6" "inverter" 0.0 -22.0 '("pb6" "pc<6>"))
  sgGate("XGN7" "sarg_nor2" 28.0 -18.0 '("ctln<7>" "hla" "nb7")) sgGate("XIN7" "inverter" 28.0 -22.0 '("nb7" "nc7"))
  sgGate("XIN6" "inverter" 32.0 -18.0 '("ctln<6>" "nb6"))        sgGate("XGN6" "sarg_nor2" 32.0 -22.0 '("nb6" "hlq" "nc6"))
  sgGate("XIN0" "inverter" 36.0 -18.0 '("ctln<0>" "nb0"))        sgGate("XGN0" "sarg_nor2" 36.0 -22.0 '("nb0" "hlh" "nc0")))
for(i 0 5
  gate = append(gate list(
    sgGate(sprintf(nil "XGP%d" i) "sarg_nor2" 4.0 * (i + 1) -18.0
           list(sprintf(nil "ctlp<%d>" i) "hlh" sprintf(nil "pb%d" i)))
    sgGate(sprintf(nil "XIP%d" i) "inverter" 4.0 * (i + 1) -22.0
           list(sprintf(nil "pb%d" i) sprintf(nil "pc<%d>" i))))))
y = 40.0
pins = append(mapcar(lambda((t0) y = y - 0.5 list(t0~>name t0~>direction -8.0 y)) src~>terminals)
              list(list("lift<1:0>" "input" -8.0 y - 0.5)))
m1SymDropStale(lib "sar_g" mapcar('car pins))
m1SchBuild(lib "sar_g" append(insts gate) pins)
dbClose(src)
)
exit()
