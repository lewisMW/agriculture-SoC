; macro_trim_cells.il -- the comparator with 32 distinct offset-trim levels (binary-coded trim), as cells of OUR
; own (the analog team's cells are referenced, never edited):
;
;   sar_adc/sarcta__C0b            a copy of the team's trim unit sarcta__C0 (one met2 finger between two
;                                  shared plate fingers) with its finger cut short: bit 0's unit, 3/4 of a unit
;   sar_adc/sarct__trim_array_bin  a copy of sarct__trim_array whose bit-0 unit is sarcta__C0b:
;                                  8 / 4 / 2 / 1 / 3/4 units on n4..n0 (+2 dummies), the same 18 slots
;   sar_adc/trim_bin               a copy of trim (the five switches, unchanged) holding that array
;   sar_adc/comparator_bin         a copy of comparator whose two trims are trim_bin
;
; Today the units are 8 / 4 / 2 / 1 / 1: bits 1 and 0 weigh the same, so the 32 codes give 17 levels.
; Why 3/4 and not 1/2: an off switch leaves C.Cs/(C+Cs) of its unit on the comparator's node (Cs: the bottom
; plate's junction and wiring), largest per unit on the single-finger bits, so the team's bits act as
; 9.0 : 4.5 : 2.2 : 1 (bits 4..1) and a half unit on bit 0's 1 um switch acts as 0.41 of bit 1. A 3/4 unit acts as
; 0.69 of bit 1, which splits the big bits' excess evenly: 32 strictly monotonic levels with the evenest steps
; this array allows (extracted, tt: 1.3 .. 3.1 mV at CM 0.9 V; today 0 .. 4.4). MT_FRAC 0.5 MT_YTOP 2.01 MT_W0 0.5 builds
; the textbook half unit on a 0.5 um switch instead (acts as 0.49 of bit 1; steps 1.9 .. 3.9 mV).
; Same footprint, pins and pin places as the parents.
;
; Before it draws, the script checks the parents against what it assumes: the unit's finger, the array's
; 18 instances, and which unit each trim bit's switch reaches (traced through the trim cell's own met2
; stubs onto the units' cn pins: a count per bit from the layout); after drawing it counts again on the copy.
;
; Env: MT_YTOP (the cut finger's top, um, in the unit's frame; the full finger ends at 3.93; default 2.985:
;      0.75 fF of 1.00, extracted), MT_FRAC (the nominal fraction, default 0.75: the schematic's capacitor and
;      the counts), MT_W0 (um, optional): bit 0's switch at that width (default: the team's 1 um),
;      MT_NEG=1 builds instead the negative control sarct__trim_array_binx / trim_binx (bit 0's and bit 1's
;      units exchanged IN THE LAYOUT ONLY: the short unit on bit 1's stub, the schematic as intended) for LVS
;      and for the count to catch. Scratch cells: never placed, never committed.
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib:
;   virtuoso -nograph -replay macro_trim_cells.il -log macro_trim_cells.log
; It overwrites its own cells each time.

let((lib ytop neg sfx unit cv arr trim cmp map0 map1 half full w0 frac)
lib = "sar_adc"
ytop = if(getShellEnvVar("MT_YTOP") evalstring(getShellEnvVar("MT_YTOP")) 2.985)
frac = if(getShellEnvVar("MT_FRAC") evalstring(getShellEnvVar("MT_FRAC")) 0.75)
neg = (getShellEnvVar("MT_NEG") == "1")
w0 = if(getShellEnvVar("MT_W0") evalstring(getShellEnvVar("MT_W0")) nil)
when(w0 unless(w0 >= 0.42 && w0 < 1.0 error("MT_W0 %g outside 0.42 .. 1" w0)))
sfx = if(neg "_binx" "_bin")

procedure(mtCopy(src dst view)
  let((s d) s = dbOpenCellViewByType(lib src view nil "r")
    unless(s error("no %s/%s/%s" lib src view))
    d = dbCopyCellView(s lib dst view nil nil t)
    unless(d error("cannot copy %s/%s to %s" src view dst))
    dbClose(s) d))
procedure(mtNear(a b) abs(a - b) < 1e-4)
procedure(mtBoxEq(b1 b2)
  mtNear(caar(b1) caar(b2)) && mtNear(cadar(b1) cadar(b2)) && mtNear(caadr(b1) caadr(b2)) && mtNear(cadadr(b1) cadadr(b2)))
procedure(mtOverlap(b1 b2)
  caar(b1) < caadr(b2) - 1e-4 && caar(b2) < caadr(b1) - 1e-4 && cadar(b1) < cadadr(b2) - 1e-4 && cadar(b2) < cadadr(b1) - 1e-4)
procedure(mtSchCheck(cv what)
  let((res) res = schCheck(cv)
    printf("MTCELL %s: schCheck=%L\n" what res)
    when(car(res) > 0
      foreach(m cv~>markers printf("MTCELL marker: %s\n" m~>msg))
      error("%s: schCheck reports errors" what))))

; which array unit each bit's switch reaches, from the trim cell's layout: the met2 shapes of the switch
; drains (and of Vss) that overlap a unit's cn pin. Returns a list (slot_x unit_cell bit) sorted by x.
procedure(mtUnitMap(tcv)
  let((ai acv sw bitOf out)
    ai = setof(i tcv~>instances member(i~>cellName '("sarct__trim_array" "sarct__trim_array_bin" "sarct__trim_array_binx")))
    unless(length(ai) == 1 error("%s: expected one trim array instance, found %d" tcv~>cellName length(ai)))
    ai = car(ai) acv = ai~>master
    ; the switch drain nets -> the bit of their gate
    bitOf = makeTable("b" nil)
    foreach(i setof(x tcv~>instances x~>cellName == "nfet_01v8")
      let((g d) g = nil d = nil
        foreach(it i~>instTerms
          when(it~>name == "G" g = it~>net~>name)
          when(member(it~>name '("D" "D_drain_3" "D_drain_5" "D_drain_7")) d = it~>net~>name))
        unless(g && d error("%s: switch %s without gate or drain net" tcv~>cellName i~>name))
        bitOf[d] = g))
    bitOf["Vss"] = "Vss"
    out = nil
    foreach(u acv~>instances
      let((cn pb hits)
        cn = car(dbFindTermByName(u~>master "cn")~>pins)~>fig~>bBox
        pb = dbTransformBBox(dbTransformBBox(cn u~>transform) ai~>transform)
        hits = nil
        foreach(s tcv~>shapes
          when(s~>layerName == "met2" && s~>purpose == "drawing" && s~>net && mtOverlap(s~>bBox pb)
            unless(member(s~>net~>name hits) hits = cons(s~>net~>name hits))))
        unless(length(hits) == 1 error("%s: unit %s (%s at %L) reached by %d nets %L" tcv~>cellName u~>name u~>cellName u~>xy length(hits) hits))
        unless(bitOf[car(hits)] error("%s: unit %s reached by net %s, which is no switch drain" tcv~>cellName u~>name car(hits)))
        out = cons(list(car(u~>xy) u~>cellName bitOf[car(hits)] u~>name) out)))
    sort(out lambda((a b) car(a) < car(b)))))
procedure(mtCount(map what)
  let((tab) tab = makeTable("c" 0.0)
    foreach(e map tab[nth(2 e)] = tab[nth(2 e)] + if(nth(1 e) == "sarcta__C0b" frac 1.0))
    printf("MTCELL %s units per bit: d<4> %g, d<3> %g, d<2> %g, d<1> %g, d<0> %g, Vss (dummies) %g; slots: %s\n" what
      tab["d<4>"] tab["d<3>"] tab["d<2>"] tab["d<1>"] tab["d<0>"] tab["Vss"]
      buildString(mapcar(lambda((e) sprintf(nil "%g:%s%s" car(e) nth(2 e) if(nth(1 e) == "sarcta__C0b" "(b)" ""))) map) " "))
    tab))

; ------------------------------------------------------------------ checks on the parents --
unit = dbOpenCellViewByType(lib "sarcta__C0" "layout" nil "r")
let((fing) fing = setof(s unit~>shapes s~>layerName == "met2" && s~>purpose == "drawing" && s~>net && s~>net~>name == "cn"
                         && mtBoxEq(s~>bBox list(0.72:0.12 0.86:3.93)))
  unless(length(fing) == 1 error("sarcta__C0/layout: the cn finger (0.72 0.12) (0.86 3.93) is not where expected"))
  unless(ytop > 0.6 && ytop < 3.9 error("MT_YTOP %g outside 0.6 .. 3.9" ytop)))
dbClose(unit)
trim = dbOpenCellViewByType(lib "trim" "layout" nil "r")
map0 = mtUnitMap(trim)
let((tc) tc = mtCount(map0 "trim (the team's)")
  unless(tc["d<4>"] == 8.0 && tc["d<3>"] == 4.0 && tc["d<2>"] == 2.0 && tc["d<1>"] == 1.0 && tc["d<0>"] == 1.0 && tc["Vss"] == 2.0
    error("trim/layout: the units per bit are not 8/4/2/1/1 + 2 dummies")))
half = car(setof(e map0 nth(2 e) == "d<0>"))   ; (x cell bit name) of bit 0's unit
full = car(setof(e map0 nth(2 e) == "d<1>"))
printf("MTCELL parent: bit 0's unit is %s at x %g, bit 1's is %s at x %g\n" nth(3 half) car(half) nth(3 full) car(full))
dbClose(trim)

; --------------------------------------------------------------------------- sarcta__C0b --
unless(neg
  cv = mtCopy("sarcta__C0" "sarcta__C0b" "layout")
  let((f) f = car(setof(s cv~>shapes s~>layerName == "met2" && s~>purpose == "drawing" && s~>net && s~>net~>name == "cn"
                       && mtBoxEq(s~>bBox list(0.72:0.12 0.86:3.93))))
    f~>bBox = list(0.72:0.12 0.86:ytop)
    printf("MTCELL sarcta__C0b layout: cn finger now %L (was to 3.93)\n" f~>bBox))
  dbSave(cv) dbClose(cv)
  cv = mtCopy("sarcta__C0" "sarcta__C0b" "schematic")
  let((c) c = setof(i cv~>instances i~>cellName == "cap")
    unless(length(c) == 1 error("sarcta__C0/schematic: expected one cap"))
    dbReplaceProp(car(c) "c" "string" sprintf(nil "%gf" 1.25 * frac))
    printf("MTCELL sarcta__C0b schematic: c = %L\n" car(c)~>c))
  mtSchCheck(cv "sarcta__C0b schematic")
  dbSave(cv) dbClose(cv)
  cv = mtCopy("sarcta__C0" "sarcta__C0b" "symbol") dbSave(cv) dbClose(cv))

; ------------------------------------------------------------------------ the array copy --
cv = mtCopy("sarct__trim_array" strcat("sarct__trim_array" sfx) "layout")
let((h f hm fm xy0 xy1)
  hm = dbOpenCellViewByType(lib "sarcta__C0b" "layout" nil "r")
  fm = dbOpenCellViewByType(lib "sarcta__C0" "layout" nil "r")
  h = car(setof(i cv~>instances i~>name == nth(3 half)))
  f = car(setof(i cv~>instances i~>name == nth(3 full)))
  unless(h && f && h~>orient == "R0" && f~>orient == "R0" error("array copy: the bit-0 / bit-1 units are not R0 instances"))
  xy0 = h~>xy xy1 = f~>xy
  dbDeleteObject(h)
  if(neg then
    ; the control: bit 0's slot keeps a full unit, bit 1's slot gets the half
    dbCreateInst(cv fm nth(3 half) xy0 "R0")
    dbDeleteObject(f)
    dbCreateInst(cv hm nth(3 full) xy1 "R0")
  else
    dbCreateInst(cv hm nth(3 half) xy0 "R0"))
  printf("MTCELL %s layout: %d instances, the half unit at %L\n" cv~>cellName length(cv~>instances)
    car(setof(i cv~>instances i~>cellName == "sarcta__C0b"))~>xy))
dbSave(cv) dbClose(cv)
cv = mtCopy("sarct__trim_array" strcat("sarct__trim_array" sfx) "schematic")
let((sym u xy orient)
  ; the schematic instance on n0 (the control: on n1)
  u = setof(i cv~>instances i~>cellName == "sarcta__C0" &&
            car(setof(it i~>instTerms it~>name == "cn"))~>net~>name == "n0")
  unless(length(u) == 1 error("array schematic: expected one unit on %s, found %d" "n0" length(u)))
  u = car(u) xy = u~>xy orient = u~>orient
  printf("MTCELL %s schematic: %s (on %s) becomes sarcta__C0b\n" cv~>cellName u~>name "n0")
  sym = dbOpenCellViewByType(lib "sarcta__C0b" "symbol" nil "r")
  let((nm) nm = u~>name dbDeleteObject(u) dbCreateInst(cv sym nm xy orient)))
mtSchCheck(cv strcat("sarct__trim_array" sfx " schematic"))
let((cnt) cnt = makeTable("c" 0)
  foreach(i cv~>instances when(member(i~>cellName '("sarcta__C0" "sarcta__C0b"))
    cnt[sprintf(nil "%s:%s" car(setof(it i~>instTerms it~>name == "cn"))~>net~>name i~>cellName)] =
    cnt[sprintf(nil "%s:%s" car(setof(it i~>instTerms it~>name == "cn"))~>net~>name i~>cellName)] + 1))
  foreach(k sort(cnt~>? 'alphalessp) printf("MTCELL schematic count %s = %d\n" k cnt[k])))
dbSave(cv) dbClose(cv)
cv = mtCopy("sarct__trim_array" strcat("sarct__trim_array" sfx) "symbol") dbSave(cv) dbClose(cv)

; ------------------------------------------------------------------------- the trim copy --
cv = mtCopy("trim" strcat("trim" sfx) "layout")
let((ai am xy orient nm)
  ai = car(setof(i cv~>instances i~>cellName == "sarct__trim_array"))
  xy = ai~>xy orient = ai~>orient nm = ai~>name
  dbDeleteObject(ai)
  am = dbOpenCellViewByType(lib strcat("sarct__trim_array" sfx) "layout" nil "r")
  dbCreateInst(cv am nm xy orient))
; bit 0's switch at a smaller width (MT_W0, um): the pcell keeps its bottom edge (gate contact and tap below the
; diffusion), so its drain and source li1 end lower; two li1 pieces join them to the cell's routing, which starts at
; the old diffusion top. Checked before drawing: the switch, its place, and the two routing li1 it must reach.
when(w0
  let((i org dtop ntop rs rd ws)
    i = setof(x cv~>instances x~>name == "NM4" && x~>cellName == "nfet_01v8")
    unless(length(i) == 1 error("trim copy: no single NM4"))
    i = car(i) org = i~>xy
    unless(i~>orient == "R0" && mtNear(car(org) 6.185) && mtNear(cadr(org) 2.055) && i~>w == "1u" && i~>fw == "1u"
      error("trim copy: NM4 is not the 1 um switch at (6.185 2.055) R0: %L %s w %L fw %L" org i~>orient i~>w i~>fw))
    unless(car(setof(it i~>instTerms it~>name == "G"))~>net~>name == "d<0>" error("trim copy: NM4's gate is not d<0>"))
    dtop = cadr(org) + 1.0 ntop = cadr(org) + w0
    ; the routing li1 that sit on the old diffusion top: source (Vss) at x -0.225..-0.055, drain at 0.355..0.525
    rs = setof(s cv~>shapes s~>layerName == "li1" && s~>net && s~>net~>name == "Vss" &&
               mtNear(caar(s~>bBox) car(org) - 0.225) && mtNear(caadr(s~>bBox) car(org) - 0.055) && mtNear(cadar(s~>bBox) dtop))
    rd = setof(s cv~>shapes s~>layerName == "li1" && s~>net && s~>net~>name != "Vss" &&
               mtNear(caar(s~>bBox) car(org) + 0.355) && mtNear(caadr(s~>bBox) car(org) + 0.525) && mtNear(cadar(s~>bBox) dtop))
    unless(length(rs) == 1 && length(rd) == 1 error("trim copy: the routing li1 on NM4's source / drain top not found (%d / %d)" length(rs) length(rd)))
    ws = sprintf(nil "%gu" w0)
    dbReplaceProp(i "w" "string" ws) dbReplaceProp(i "fw" "string" ws)
    dbReplaceProp(i "as" "string" sprintf(nil "%gf" 265.0 * w0)) dbReplaceProp(i "ad" "string" sprintf(nil "%gf" 265.0 * w0))
    dbReplaceProp(i "ps" "string" sprintf(nil "%gu" 2.0 * (w0 + 0.265))) dbReplaceProp(i "pd" "string" sprintf(nil "%gu" 2.0 * (w0 + 0.265)))
    let((f1 f2)
      f1 = dbCreateRect(cv list("li1" "drawing") list(car(org) - 0.225:ntop - 0.1 car(org) - 0.055:dtop + 0.05))
      dbAddFigToNet(f1 car(rs)~>net)
      f2 = dbCreateRect(cv list("li1" "drawing") list(car(org) + 0.355:ntop - 0.1 car(org) + 0.525:dtop + 0.05))
      dbAddFigToNet(f2 car(rd)~>net)
      printf("MTCELL %s layout: NM4 (d<0>) now w %s fw %s (pcell bBox %L); li1 joins %L (%s) and %L (%s)\n" cv~>cellName
        i~>w i~>fw i~>bBox f1~>bBox car(rs)~>net~>name f2~>bBox car(rd)~>net~>name))))
map1 = mtUnitMap(cv)
let((tc) tc = mtCount(map1 strcat("trim" sfx " (the copy)"))
  if(neg
    unless(tc["d<1>"] == frac && tc["d<0>"] == 1.0 error("control: the exchange did not happen"))
    unless(tc["d<4>"] == 8.0 && tc["d<3>"] == 4.0 && tc["d<2>"] == 2.0 && tc["d<1>"] == 1.0 && tc["d<0>"] == frac && tc["Vss"] == 2.0
      error("trim_bin/layout: the units per bit are not 8/4/2/1/%g + 2 dummies" frac))))
dbSave(cv) dbClose(cv)
cv = mtCopy("trim" strcat("trim" sfx) "schematic")
let((ai sym xy orient nm)
  ai = car(setof(i cv~>instances i~>cellName == "sarct__trim_array"))
  xy = ai~>xy orient = ai~>orient nm = ai~>name
  dbDeleteObject(ai)
  sym = dbOpenCellViewByType(lib strcat("sarct__trim_array" sfx) "symbol" nil "r")
  dbCreateInst(cv sym nm xy orient))
when(w0
  let((i ws) i = car(setof(x cv~>instances x~>name == "NM4"))
    unless(i && i~>w == "1u" error("trim copy schematic: NM4 is not the 1 um switch"))
    ws = sprintf(nil "%gu" w0)
    dbReplaceProp(i "w" "string" ws) dbReplaceProp(i "fw" "string" ws)
    dbReplaceProp(i "as" "string" sprintf(nil "%gf" 265.0 * w0)) dbReplaceProp(i "ad" "string" sprintf(nil "%gf" 265.0 * w0))
    dbReplaceProp(i "ps" "string" sprintf(nil "%gu" 2.0 * (w0 + 0.265))) dbReplaceProp(i "pd" "string" sprintf(nil "%gu" 2.0 * (w0 + 0.265)))
    printf("MTCELL schematic NM4: w %s fw %s as %s ps %s\n" i~>w i~>fw i~>as i~>ps)))
mtSchCheck(cv strcat("trim" sfx " schematic"))
dbSave(cv) dbClose(cv)
cv = mtCopy("trim" strcat("trim" sfx) "symbol") dbSave(cv) dbClose(cv)

; ------------------------------------------------------------------- the comparator copy --
unless(neg
  cv = mtCopy("comparator" "comparator_bin" "layout")
  let((tm n) tm = dbOpenCellViewByType(lib "trim_bin" "layout" nil "r") n = 0
    foreach(ti setof(i cv~>instances i~>cellName == "trim")
      let((conn xy orient nm ni)
        conn = mapcar(lambda((it) list(it~>name it~>net~>name)) ti~>instTerms)
        xy = ti~>xy orient = ti~>orient nm = ti~>name
        dbDeleteObject(ti)
        ni = dbCreateInst(cv tm nm xy orient)
        foreach(c conn dbCreateInstTerm(dbFindNetByName(cv cadr(c)) ni dbFindTermByName(tm car(c))))
        printf("MTCELL comparator_bin layout: %s is trim_bin at %L %s, %d connections kept %L\n" nm xy orient length(conn) conn)
        n++))
    unless(n == 2 error("comparator/layout: expected two trim instances, found %d" n)))
  dbSave(cv) dbClose(cv)
  cv = mtCopy("comparator" "comparator_bin" "schematic")
  let((sym n) sym = dbOpenCellViewByType(lib "trim_bin" "symbol" nil "r") n = 0
    foreach(ti setof(i cv~>instances i~>cellName == "trim")
      let((xy orient nm) xy = ti~>xy orient = ti~>orient nm = ti~>name
        dbDeleteObject(ti) dbCreateInst(cv sym nm xy orient) n++))
    unless(n == 2 error("comparator/schematic: expected two trim instances, found %d" n)))
  mtSchCheck(cv "comparator_bin schematic")
  dbSave(cv) dbClose(cv)
  cv = mtCopy("comparator" "comparator_bin" "symbol") dbSave(cv) dbClose(cv))
printf("MTCELL done (%s, MT_YTOP %g, MT_W0 %L)\n" if(neg "negative control" "cells") ytop w0)
)
exit()
