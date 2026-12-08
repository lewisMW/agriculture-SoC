; sar_zb_core.il -- two cells of OUR own for the macro sar_macro_zb:
;
;   sar_adc/cdac_8b_b  a copy of the analog team's capacitor-array cell cdac_8b
;                      (layout_hv) with ONE more pin: the bottom plate of its MSB
;                      bank, vbottom<7>, the output of its MSB bit driver. The
;                      pin is a label on existing met2 (the last 0.9 um of the
;                      driver's output line); no conductor is added or moved.
;   sar_adc/sar_zb     a copy of sar_z (sar_z_core.il: the core with its inputs
;                      ending at the arrays) whose P array is cdac_8b_b, with
;                      that net out as the pin vb7p.
;
; Why. sar_macro_zb adds one PMOS from vref to the P array's MSB bottom plate
; (sar_macro_zb.il). That plate is an internal net of the team's cell; for the
; macro to be compared cell by cell the net must be a pin at each level, in
; layout and schematic. The team's cells are not touched: cdac_8b itself is
; still what the N array uses, and everything below either copy is the
; team's, referenced as it is.
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after
; sar_z_core.il:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay sar_zb_core.il -log sar_zb_core.log
; It overwrites both cells each time.

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib cv arr pinBox)
lib = "sar_adc"
procedure(zbCopy(src dst view)
  let((s d) s = dbOpenCellViewByType(lib src view nil "r")
    unless(s error("no %s/%s/%s" lib src view))
    d = dbCopyCellView(s lib dst view nil nil t)
    unless(d error("cannot copy %s/%s to %s" src view dst))
    dbClose(s) d))
; a schematic pin for an existing net, placed left of everything
procedure(zbSchPin(cv name net y)
  let((x pm) x = caar(cv~>bBox) - 1.0
    pm = dbOpenCellViewByType("basic" "iopin" "symbol" nil "r")
    schCreatePin(cv pm name "inputOutput" nil x:y "R0")
    m1Stub(cv list(x y) "right" net)))
procedure(zbCheck(cv what)
  let((res) res = schCheck(cv)
    printf("SARZB %s: schCheck=%L, terminals %L\n" what res sort(copy(cv~>terminals~>name) 'alphalessp))
    when(car(res) > 0
      foreach(m cv~>markers printf("SARZB marker: %s\n" m~>msg))
      error("%s: schCheck reports errors" what))))

; ------------------------------------------------------------- cdac_8b_b --
cv = zbCopy("cdac_8b" "cdac_8b_b" "layout_hv")
let((net m2 b fig)
  net = dbFindNetByName(cv "vbottom<7>")
  unless(net error("cdac_8b_b/layout_hv: no net vbottom<7>"))
  when(net~>term error("cdac_8b_b/layout_hv: vbottom<7> is a terminal already"))
  m2 = setof(x cv~>shapes x~>layerName == "met2" && x~>purpose == "drawing" && x~>net == net)
  unless(length(m2) == 1 error("cdac_8b_b/layout_hv: expected one met2 shape on vbottom<7>, found %d" length(m2)))
  b = car(m2)~>bBox
  unless(caadr(b) - caar(b) > 5.0 && abs((cadadr(b) - cadar(b)) - 0.3) < 1e-4
    error("cdac_8b_b/layout_hv: the met2 of vbottom<7> is not the driver's output line: %L" b))
  ; the driver's end of the line (the end with the M1M2 via)
  pinBox = list(caadr(b) - 0.9:cadar(b) caadr(b):cadadr(b))
  unless(setof(v cv~>vias v~>net == net && caar(v~>bBox) > caar(pinBox) - 1e-4 && caadr(v~>bBox) < caadr(pinBox) + 1e-4)
    error("cdac_8b_b/layout_hv: no via of vbottom<7> at the end of its met2 line %L" pinBox))
  dbCreateTerm(net "vbottom<7>" "inputOutput")
  fig = dbCreateRect(cv list("met2" "pin") pinBox)
  dbCreatePin(net fig "vbottom<7>")
  dbCreateLabel(cv list("met2" "pin") centerBox(pinBox) "vbottom<7>" "centerCenter" "R0" "roman" 0.1)
  printf("SARZB cdac_8b_b layout_hv: pin vbottom<7> on met2 %L; %d terminals\n" pinBox length(cv~>terminals)))
dbSave(cv) dbClose(cv)
cv = zbCopy("cdac_8b" "cdac_8b_b" "schematic")
unless(dbFindNetByName(cv "vbottom<7>") error("cdac_8b_b/schematic: no net vbottom<7>"))
zbSchPin(cv "vbottom<7>" "vbottom<7>" cadar(cv~>bBox) - 0.5)
zbCheck(cv "cdac_8b_b schematic")
dbSave(cv) dbClose(cv)
; the symbol: cdac_8b's with one more pin in the supply row (the pins the copy
; shares with cdac_8b stay where they are, so an instance can be re-pointed)
cv = zbCopy("cdac_8b" "cdac_8b_b" "symbol") dbSave(cv) dbClose(cv)
m1SymAddPin(lib "cdac_8b_b" "vbottom<7>" "vref" 0.25)

; ---------------------------------------------------------------- sar_zb --
cv = zbCopy("sar_z" "sar_zb" "layout_hv")
arr = dbOpenCellViewByType(lib "cdac_8b_b" "layout_hv" nil "r")
let((i1 conn xy orient net pb fig)
  ; the P array: the cdac_8b whose vin is the core's vp
  i1 = setof(i cv~>instances i~>cellName == "cdac_8b" && i~>name == "I1")
  unless(length(i1) == 1 error("sar_zb/layout_hv: no instance I1 of cdac_8b"))
  i1 = car(i1)
  conn = mapcar(lambda((it) list(it~>name it~>net~>name)) i1~>instTerms)
  unless(cadr(assoc("vin" conn)) == "vp"
    error("sar_zb/layout_hv: I1 is not the P array (its vin is on %L)" cadr(assoc("vin" conn))))
  xy = i1~>xy orient = i1~>orient
  dbDeleteObject(i1)
  i1 = dbCreateInst(cv arr "I1" xy orient)
  unless(i1 error("sar_zb/layout_hv: cannot place cdac_8b_b"))
  foreach(c conn
    dbCreateInstTerm(dbFindNetByName(cv cadr(c)) i1 dbFindTermByName(arr car(c))))
  net = dbMakeNet(cv "vb7p")
  dbCreateInstTerm(net i1 dbFindTermByName(arr "vbottom<7>"))
  dbCreateTerm(net "vb7p" "inputOutput")
  ; the pin: a met2 shape of the core's own over the array's pin
  pb = dbTransformBBox(car(dbFindTermByName(arr "vbottom<7>")~>pins)~>fig~>bBox i1~>transform)
  fig = dbCreateRect(cv list("met2" "drawing") pb)
  dbAddFigToNet(fig net)
  fig = dbCreateRect(cv list("met2" "pin") pb)
  dbCreatePin(net fig "vb7p")
  dbCreateLabel(cv list("met2" "pin") centerBox(pb) "vb7p" "centerCenter" "R0" "roman" 0.1)
  printf("SARZB sar_zb layout_hv: I1 is cdac_8b_b (%d connections kept); pin vb7p on met2 %L; %d terminals, %d instances\n"
         length(conn) pb length(cv~>terminals) length(cv~>instances)))
dbSave(cv) dbClose(cv)
cv = zbCopy("sar_z" "sar_zb" "schematic")
let((i1 xy orient sym p)
  i1 = setof(i cv~>instances i~>cellName == "cdac_8b" && i~>name == "I1")
  unless(length(i1) == 1 error("sar_zb/schematic: no instance I1 of cdac_8b"))
  i1 = car(i1) xy = i1~>xy orient = i1~>orient
  dbDeleteObject(i1)
  sym = dbOpenCellViewByType(lib "cdac_8b_b" "symbol" nil "r")
  i1 = dbCreateInst(cv sym "I1" xy orient)
  unless(i1 error("sar_zb/schematic: cannot place cdac_8b_b"))
  p = dbTransformPoint(centerBox(car(dbFindTermByName(sym "vbottom<7>")~>pins)~>fig~>bBox) i1~>transform)
  m1Stub(cv p m1PinDir(i1 p) "vb7p")
  zbSchPin(cv "vb7p" "vb7p" cadar(cv~>bBox) - 0.5)
  printf("SARZB sar_zb schematic: I1 is cdac_8b_b at %L %s; its vbottom<7> at %L is the net vb7p\n" xy orient p))
zbCheck(cv "sar_zb schematic")
dbSave(cv) dbClose(cv)
cv = zbCopy("sar_z" "sar_zb" "symbol") dbSave(cv) dbClose(cv)
m1SymAddPin(lib "sar_zb" "vb7p" "vref" 0.25)
printf("SARZB done\n")
)
exit()
