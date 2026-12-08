; sar_macro_s.il -- the schematic of `sar_s`, the core of `sar_macro_s` (SKILL, batch).
;
;   MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_s.il        (after macro/sar_macro_g.il: it makes
;                                                                                the leaf cells sarg_nor2 and sarg_dly)
;
; `sar_macro_s` is `sar_macro_g` (the common-mode lift on the core's own arrays) with two single-ended modes in
; place of the quarter lift. In them the N array is lifted by 128 units and then held still for the whole
; conversion, whatever the chip's logic drives on ctln; only the P array searches, so a code is vref/256 (7 mV)
; instead of vref/128.
;
;   lift<1:0>   sampling state (P / N)   after the release               code
;   00          0x80 / 0x7F              as the logic drives them        128 + 128 (vp - vn) / vref  (sar_macro_hv)
;   10          0xFF / 0xFE              as the logic drives them        128 + 128 (vp - vn) / vref  (both lifted by 127)
;   11          0xC0 / 0xFF              P as driven, N stays 0x7F        64 + 256 (vp - vn) / vref  (P +64, N +128)
;   01          0x80 / 0xFF              P as driven, N stays 0x7F             256 (vp - vn) / vref  (P not lifted, N +128)
;
;   hold = sample | (sample delayed)        se = lift0 (static, buffered)
;   hla  = hold & (lift1 | lift0)    hl6 = hold & lift1    hlhp = hold & lift1 & !lift0
;   P:  (ctlp<6> & ctlp<6> delayed by eleven stages) | hl6           ctlp<5:0> | hlhp
;   N:  (ctln<7> & !se) | hla   ctln<6:1> | se   (ctln<0> | se) & !hlhp
;
; The cell written here, new and ours: sar_s, every instance of the analog team's `sar` connected as `sar`
; connects it, behind these gates (sarg_nor2, the team's inverter, six sarg_dly). Its layout: macro/sar_s_lay.py.
; The macro (layout and schematic of sar_macro_s): macro/sar_macro.il with MACRO_CORE=sar_s.

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib src insts conns pins y gate isP k core nd6)
lib = "sar_adc"
; SARS_CORE: the cell to write (default sar_s). SARS_D6: the number of delay cells on ctlp<6> (odd; default 11;
; 0 = none): bit 6 of the P array is SET that much after the logic asks for it (and cleared at once).
; Why: when the first decision is 0 the logic clears bit 7 and sets bit 6 at the same instant. Bit 7's bottom plate
; (128 units on one small inverter) takes some 60 ns to rise, bit 6's falls in 10 ns, and the top plate of an input
; near ground is dragged 0.5 to 0.7 V below ground meanwhile: the sampling switch's junction conducts and the plate
; comes back up to 37 mV too high (the plain macro's error at the bottom of its range; in the single-ended mode 01
; it was 4 to 5 codes at the sf corners). With bit 6 set about 40 ns late the plate stays above the level at which
; charge is gained: trials with 3, 9 and 11 cells at sf 125 C 1.95 V and sf -40 C 1.6 V: 3 halve the error,
; 9 and 11 remove it; 11 leave the most room. Bit 6's own trial has 800 ns, so the delay costs nothing.
core = getShellEnvVar("SARS_CORE") || "sar_s"
nd6 = if(getShellEnvVar("SARS_D6") atoi(getShellEnvVar("SARS_D6")) 11)
when(nd6 > 0 && evenp(nd6) error("SARS_D6 must be odd"))
src = dbOpenCellViewByType(lib "sar" "schematic" nil "r")
unless(src error("no sar_adc/sar/schematic"))
unless(ddGetObj(lib "sarg_nor2" "symbol") && ddGetObj(lib "sarg_dly" "symbol") error("run macro/sar_macro_g.il first: no sarg_nor2 / sarg_dly"))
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
                                  "nc7,nc6,nc5,nc4,nc3,nc2,nc1,nc0")
                                 (t it~>net~>name))))
                     i~>instTerms)
      when(i~>cellName == "cdac_8b" && !assoc("ctl<7:0>" conns) error("cdac_8b %s has no ctl<7:0>" i~>name))
      insts = cons(list(i~>name i~>libName i~>cellName 10.0 * mod(n 6) 12.0 * (n / 6) conns
                        mapcar(lambda((p) list(p~>name p~>valueType p~>value)) i~>prop))
                   insts)
      n = n + 1))
  printf("SARS %s: %d instances taken from sar; %d delay cells on ctlp<6>\n" core n nd6))
procedure(ssGate(nm cell x y nets)
  ; nets: in pin order (a [b] y), supplies vdda / vssa
  let((names)
    names = case(cell ("inverter" '("in" "out")) ("sarg_dly" '("a" "y")) (t '("a" "b" "y")))
    list(nm "sar_adc" cell x y
         append(mapcar(lambda((t0 n0) list(t0 n0)) names nets) '(("vdd" "vdda") ("vss" "vssa"))))))
gate = list(
  ssGate("XD0" "sarg_dly" 0.0 -10.0 '("sample" "d0"))  ssGate("XD1" "sarg_dly" 4.0 -10.0 '("d0" "d1"))
  ssGate("XD2" "sarg_dly" 8.0 -10.0 '("d1" "d2"))      ssGate("XD3" "sarg_dly" 12.0 -10.0 '("d2" "d3"))
  ssGate("XD4" "sarg_dly" 16.0 -10.0 '("d3" "d4"))     ssGate("XD5" "sarg_dly" 20.0 -10.0 '("d4" "d5"))
  ssGate("XHB" "sarg_nor2" 24.0 -10.0 '("d5" "sample" "holdb"))
  ; the decode
  ssGate("XL1B" "inverter" 0.0 -14.0 '("lift<1>" "l1b"))
  ssGate("XH6" "sarg_nor2" 4.0 -14.0 '("l1b" "holdb" "hl6"))
  ssGate("XHF" "sarg_nor2" 8.0 -14.0 '("l1b" "lift<0>" "half"))
  ssGate("XHFB" "inverter" 12.0 -14.0 '("half" "halfb"))
  ssGate("XHH" "sarg_nor2" 16.0 -14.0 '("halfb" "holdb" "hlhp"))
  ssGate("XLN" "sarg_nor2" 20.0 -14.0 '("lift<0>" "lift<1>" "lnone"))
  ssGate("XHA" "sarg_nor2" 24.0 -14.0 '("lnone" "holdb" "hla"))
  ssGate("XSB1" "inverter" 28.0 -14.0 '("lift<0>" "l0b"))
  ssGate("XSB2" "inverter" 32.0 -14.0 '("l0b" "se"))
  ; P: bit 6 on hl6, bits 5..0 on hlhp
  ssGate("XIP6" "inverter" 0.0 -22.0 '("pb6" "pc<6>"))
  ; N
  ssGate("XIN7" "inverter" 28.0 -18.0 '("ctln<7>" "n7b"))    ssGate("XGN7A" "sarg_nor2" 28.0 -22.0 '("n7b" "se" "t7"))
  ssGate("XGN7B" "sarg_nor2" 28.0 -26.0 '("t7" "hla" "nb7")) ssGate("XIN7B" "inverter" 28.0 -30.0 '("nb7" "nc7"))
  ssGate("XGN0A" "sarg_nor2" 36.0 -18.0 '("ctln<0>" "se" "x0")) ssGate("XGN0B" "sarg_nor2" 36.0 -22.0 '("x0" "hlhp" "nc0")))
; P bit 6: pc<6> = ctlp<6> | hl6, or with the delay (ctlp<6> & ctlp<6> delayed) | hl6
if(nd6 == 0
  gate = append(gate list(ssGate("XGP6" "sarg_nor2" 0.0 -18.0 '("ctlp<6>" "hl6" "pb6"))))
  progn(
    gate = append(gate list(
      ssGate("XIP6A" "inverter" -4.0 -18.0 '("ctlp<6>" "p6b"))
      ssGate("XGP6A" "sarg_nor2" -4.0 -22.0 '("p6b" "ndl6" "t6"))
      ssGate("XGP6" "sarg_nor2" 0.0 -18.0 '("t6" "hl6" "pb6"))))
    for(i 0 nd6 - 1
      gate = append(gate list(
        ssGate(sprintf(nil "XE%d" i) "sarg_dly" -8.0 - 4.0 * i -26.0
               list(if(i == 0 "ctlp<6>" sprintf(nil "e%d" i - 1)) if(i == nd6 - 1 "ndl6" sprintf(nil "e%d" i))))))))) 
for(i 0 5
  gate = append(gate list(
    ssGate(sprintf(nil "XGP%d" i) "sarg_nor2" 4.0 * (i + 1) -18.0
           list(sprintf(nil "ctlp<%d>" i) "hlhp" sprintf(nil "pb%d" i)))
    ssGate(sprintf(nil "XIP%d" i) "inverter" 4.0 * (i + 1) -22.0
           list(sprintf(nil "pb%d" i) sprintf(nil "pc<%d>" i))))))
for(i 1 6
  gate = append(gate list(
    ssGate(sprintf(nil "XGN%d" i) "sarg_nor2" 40.0 + 4.0 * i -18.0
           list(sprintf(nil "ctln<%d>" i) "se" sprintf(nil "nb%d" i)))
    ssGate(sprintf(nil "XIN%d" i) "inverter" 40.0 + 4.0 * i -22.0
           list(sprintf(nil "nb%d" i) sprintf(nil "nc%d" i))))))
y = 40.0
pins = append(mapcar(lambda((t0) y = y - 0.5 list(t0~>name t0~>direction -8.0 y)) src~>terminals)
              list(list("lift<1:0>" "input" -8.0 y - 0.5)))
m1SymDropStale(lib core mapcar('car pins))
m1SchBuild(lib core append(insts gate) pins)
dbClose(src)
)
exit()
