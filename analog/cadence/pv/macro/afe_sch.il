; afe_sch.il -- schematics (and symbols) of the ADC macro sar_adc/sar_afe and
; its placement variants.
; Run from a dir whose cds.lib includes analog/cadence/cds.lib:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay afe_sch.il -log afe_sch.log
load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

; ---------------------------------------------------------------------------
; sar_adc/sar_afe: the ADC analog front end (the hard macro), and its
; placement variants sar_afe_r and sar_afe_b (same circuit, see afe_lay.il).
;   2 x cdac_8b + comparator_core
; cdac_8b is Hee's: carray_8b + 9 bit-driver inverters + Jaime's bootstrap
; switch, LVS-clean on its own (20 Oct). Supplies, as in the team's top cell
; sar (28 Nov; before that the comparator had a pin of its own, vdd, and the
; ground pin was vss):
;   vdda  1.8 V: the sampling switches and the comparator
;   vref  the CDAC reference (the bit-driver inverters), a pin of its own so
;         that the reference can be decoupled on its own
;   vssa  the only ground: the cdacs' vssa, the comparator's vss, every
;         substrate tap
; That is the analog content of sar/verilogams (cdacp, cdacn, comp); sr_latch
; and sarlogic stay digital. The dummy inverter's input ctl_dum is tied to
; vssa inside the macro (sar.vams drives ctl_dum = 1'b0). The team's sar
; takes it to a pin, vss, that reaches nothing but those two gates.
;
; The comparator is comparator_core, connected here the way the layout of
; its wrapper sar_adc/comparator connects it (cmp_lay.il; the macro's layout
; places that wrapper, which adds no metal). Two deliberate crossings give
; the core the lowercase interface of the behavioural comparator:
;   - output polarity: the core's latch pulls the WINNER low, so Vp > Vn
;     gives Out_P = 0. The SAR (sr_latch/sarlogic) and the behavioural model
;     expect outp = 1 then, hence outp <- Out_N, outn <- Out_P.
;   - trim side: the behavioural model's trima lowers the effective vp.
;     Extra cap on a branch's drain node slows that branch, so the trim that
;     lowers vp must load net3 (the Vp transistor's drain) -- that is the
;     core's Trimb array. Hence trima -> Trimb, trimb -> Trima.
; Until 28 Nov 2026 this script also wrote the wrapper's schematic and the
; macro instantiated it. The wrapper is the analog team's cell now, and the
; schematic it has on main since then crosses the inputs and the trims
; instead of the outputs, which inverts the output and does not match its
; own layout (LVS). The macro's schematic no longer depends on it.
; ---------------------------------------------------------------------------
let((insts pins)
  insts = nil
  foreach(sfx '("p" "n")
    insts = cons(list(strcat("XC" upperCase(sfx)) "sar_adc" "cdac_8b"
      if(sfx == "p" 0.0 40.0) 0.0
      list(list("vin" strcat("vin" sfx)) list("vout" strcat("vtop" sfx))
           list("ctl<7:0>" strcat("ctl" sfx "<7:0>")) list("ctl_dum" "vssa")
           list("sample" "sample") list("vdda" "vdda") list("vref" "vref")
           list("vssa" "vssa"))) insts))
  insts = cons(list("XCMP" "sar_adc" "comparator_core" 20.0 30.0
    list(list("Vp" "vtopp") list("Vn" "vtopn") list("Clk" "clk")
         list("Out_N" "outp") list("Out_P" "outn")
         list("Trimb<4:0>" "trima<4:0>") list("Trima<4:0>" "trimb<4:0>")
         list("Vdd" "vdda") list("Vss" "vssa"))) insts)
  pins = list(
    list("vinp" "input" -4.0 6.0) list("vinn" "input" -4.0 5.0)
    list("sample" "input" -4.0 4.0) list("clk" "input" -4.0 3.0)
    list("ctlp<7:0>" "input" -4.0 2.0) list("ctln<7:0>" "input" -4.0 1.0)
    list("trima<4:0>" "input" -4.0 0.0) list("trimb<4:0>" "input" -4.0 -1.0)
    list("outp" "output" 80.0 6.0) list("outn" "output" 80.0 5.0)
    list("vdda" "inputOutput" -4.0 -3.0) list("vref" "inputOutput" -4.0 -3.5)
    list("vssa" "inputOutput" -4.0 -4.0))
  foreach(cell '("sar_afe" "sar_afe_r" "sar_afe_b")
    ; m1SchBuild makes a symbol only for a cell that has none, and
    ; schViewToView cannot overwrite one in batch mode. A symbol whose
    ; terminals are not the schematic's pins (a pin was added, removed or
    ; renamed) is therefore deleted first and generated again.
    m1SymDropStale("sar_adc" cell mapcar('car pins))
    m1SchBuild("sar_adc" cell reverse(insts) pins)))
exit()
