; sar_macro.il -- the ADC hard macros the chip places, built on the analog
; team's core sar_adc/sar AS IT IS: a thin top cell that places one layout view
; of `sar` and adds, at its own level, only what the chip's place and route
; needs. The core is not modified by this script.
;
;   MACRO_VIEW=layout     (default) -> sar_macro    on sar:layout    (1.8 V switch)
;   MACRO_VIEW=layout_hv            -> sar_macro_hv on sar:layout_hv (5 V switch)
;   MACRO_VARIANT=r                 -> <name>_r: mirrored, analog inputs on the
;                                      right edge, digital pins on the left
;   MACRO_NAME=<cell>               overrides the name
;   MACRO_OLD_FILLBLOCK=0           leaves out the older fill-obstruction layers
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay sar_macro.il -log sar_macro.log
;
; What the top cell adds (frame of the unmirrored macro, origin bottom-left):
;   - the core at (dx, dy): dx puts its left edge (its analog input pins) on
;     x = 0; dy is the smallest multiple of 0.68 um that lifts its lowest shape
;     (the vref decaps) above y = 0, so the core's met3 pins stay on the
;     sky130_fd_sc_hd met3 tracks (0.34 + 0.68 k);
;   - a 2 um strip right of the core: each of the core's met3 pins on its right
;     edge carries on to the macro's edge, and latch_out, a met1 pin on the
;     core's edge, steps up to met3 on the nearest track there;
;   - the macro's pins over the core's pins, with their names: met3 on the
;     edges, the supplies on the core's six met4 straps (vssa, vdda, vref from
;     each edge inward), carried on over the decap rows to the top and bottom
;     edges;
;   - fill blocks (diffusion, poly, li1, met1 .. met5 fill_block; and cfom,
;     cmm1 .. cmm5 waffleDrop, the older layers the open PDK's Magic reads)
;     over the two arrays with the gap between them, the inputs' corridor, and
;     the comparator with the latch;
;   - the PR boundary (the LEF's SIZE).
; The schematic is the core's symbol with a pin per core pin.

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib view variant name oldBlocks core cb sch dx dy ext W H G cv tf pinsOut dirs edgeR edgeL)
lib = "sar_adc"
view = getShellEnvVar("MACRO_VIEW") || "layout"
variant = lowerCase(getShellEnvVar("MACRO_VARIANT") || "l")
unless(member(variant '("l" "r")) error("MACRO_VARIANT must be l or r"))
name = getShellEnvVar("MACRO_NAME") ||
       strcat(if(view == "layout_hv" "sar_macro_hv" "sar_macro") if(variant == "r" "_r" ""))
oldBlocks = getShellEnvVar("MACRO_OLD_FILLBLOCK") != "0"

core = dbOpenCellViewByType(lib "sar" view nil "r")
unless(core error("no sar_adc/sar/%s" view))
cb = core~>prBoundary~>bBox
edgeL = caar(cb)  edgeR = caadr(cb)            ; -6.7 and 265.525 (7 Dec)
procedure(smSnap(v) round(v / 0.005) * 0.005)
dx = smSnap(-edgeL)
dy = smSnap(0.68 * ceiling(-cadar(cb) / 0.68 - 1e-9))
ext = 2.0
W = smSnap(edgeR + dx + ext)
H = smSnap(0.01 * ceiling((cadadr(cb) + dy) * 100.0 - 1e-6))
G = if(variant == "r" list(W:0 "MY" 1.0) list(0:0 "R0" 1.0))
printf("SARMACRO %s: core sar/%s at (%g, %g), outline %g x %g, variant %s\n" name view dx dy W H variant)

; pin directions from the core's schematic (the layout calls latch_out inputOutput)
sch = dbOpenCellViewByType(lib "sar" "schematic" nil "r")
dirs = mapcar(lambda((t0) list(t0~>name t0~>direction)) sch~>terminals)

cv = dbOpenCellViewByType(lib name "layout" "maskLayout" "w")
tf = techGetTechFile(cv)

procedure(smBox(x0 y0 x1 y1)
  dbTransformBBox(list(min(x0 x1):min(y0 y1) max(x0 x1):max(y0 y1)) G))
procedure(smRect(lay x0 y0 x1 y1) dbCreateRect(cv list(lay "drawing") smBox(x0 y0 x1 y1)))
procedure(smVia(vname x y)
  dbCreateVia(cv techFindViaDefByName(tf vname) dbTransformPoint(x:y G) "R0" nil))
procedure(smDir(tn)
  let((d) d = cadr(assoc(car(parseString(tn "<")) mapcar(lambda((x) list(car(parseString(car(x) "<")) cadr(x))) dirs)))
    d || "inputOutput"))
; a pin of the macro on box b (core frame + offset already applied), layer lay
procedure(smPin(tn lay b pinName)
  let((net fig bb)
    bb = smBox(caar(b) cadar(b) caadr(b) cadadr(b))
    net = dbMakeNet(cv tn)
    unless(net~>term dbCreateTerm(net tn smDir(tn)))
    fig = dbCreateRect(cv list(lay "pin") bb)
    dbCreatePin(net fig pinName)
    dbCreateLabel(cv list(lay "pin") centerBox(bb) tn "centerCenter" "R0" "roman" 0.2)
    dbCreateRect(cv list(lay "drawing") bb)
    net))

; the core
let((xf inst)
  xf = dbConcatTransform(list(dx:dy "R0" 1.0) G)
  inst = dbCreateInst(cv core "XCORE" car(xf) cadr(xf))
  ; ------------------------------------------------------------- pins --
  foreach(tm core~>terminals
    let((tn k)
      tn = tm~>name k = 0
      foreach(p tm~>pins
        let((b lay x0 y0 x1 y1 net)
          b = p~>fig~>bBox lay = p~>fig~>layerName
          x0 = caar(b) + dx  y0 = cadar(b) + dy  x1 = caadr(b) + dx  y1 = cadadr(b) + dy
          k++
          cond(
            ; met3 on the core's right edge: carry on to the macro's edge
            (lay == "met3" && abs(caadr(b) - edgeR) < 1e-4
              smRect("met3" x0 y0 W y1)
              net = smPin(tn "met3" list(W - 0.6:y0 W:y1) tn))
            ; met3 on the core's left edge (vp, vn): the macro's edge already
            (lay == "met3" && abs(caar(b) - edgeL) < 1e-4
              net = smPin(tn "met3" list(x0:y0 x1:y1) tn))
            ; met4 supply straps: carried on over the decap rows to the macro's
            ; top and bottom edges (the rows have no metal of another net under
            ; them: only the vref decaps' own met4 under the inner right strap)
            (lay == "met4"
              smRect("met4" x0 0.0 x1 H)
              net = smPin(tn "met4" list(x0:0.0 x1:H) sprintf(nil "%s_%d" tn k)))
            ; latch_out: met1 on the core's edge -> met1 out, met2, met3 on a track
            (lay == "met1" && abs(caadr(b) - edgeR) < 1e-4
              let((xs ym yt)
                xs = smSnap(edgeR + dx + 1.0)
                ym = smSnap((y0 + y1) / 2.0)
                yt = smSnap(0.34 + 0.68 * round((ym - 0.34) / 0.68))
                smRect("met1" x0 y0 xs + 0.3 y1)
                smVia("M1M2_C" xs ym)
                smRect("met2" xs - 0.2 min(ym yt) - 0.2 xs + 0.2 max(ym yt) + 0.2)
                smVia("M2M3_C" xs yt)
                smRect("met3" xs - 0.3 yt - 0.2 W yt + 0.2)
                net = smPin(tn "met3" list(W - 0.6:yt - 0.2 W:yt + 0.2) tn)))
            (t error("core pin %s on %s at %L: no rule for it" tn lay b)))
          when(net && !member(tn mapcar(lambda((it) it~>name) inst~>instTerms))
            dbCreateInstTerm(net inst dbFindTermByName(core tn))))))))

; ------------------------------------------------------------ fill blocks --
; boxes in the core's frame (arrays + gap, inputs' corridor, comparator + latch)
let((boxes layers)
  ; poly has a block of its own: the PDK's fill deck keeps poly fill out of
  ; poly fill_block (66/98) only, not out of the diffusion block
  layers = list(list("diff" "fill_block") list("poly" "fill_block") list("li1" "fill_block") list("met1" "fill_block")
                list("met2" "fill_block") list("met3" "fill_block") list("met4" "fill_block")
                list("met5" "fill_block"))
  when(oldBlocks
    layers = append(layers list(list("cfom" "waffleDrop") list("cmm1" "waffleDrop") list("cmm2" "waffleDrop")
                                list("cmm3" "waffleDrop") list("cmm4" "waffleDrop") list("cmm5" "waffleDrop"))))
  ; the third box: the comparator, its output buffers and the latch, i.e. every
  ; cell of the core that is not an array or a decap, plus 2 um (x) / 3 um (y)
  let((u)
    u = nil
    foreach(i core~>instances
      unless(i~>cellName == "cdac_8b" || i~>libName != lib
        u = if(u list(min(caar(u) caar(i~>bBox)):min(cadar(u) cadar(i~>bBox))
                      max(caadr(u) caadr(i~>bBox)):max(cadadr(u) cadadr(i~>bBox)))
                 i~>bBox)))
    boxes = list(list(23.0 5.5 208.19 423.82)
                 list(edgeL 203.01 23.0 226.31)
                 list(208.19 smSnap(cadar(u) - 3.0) smSnap(caadr(u) + 2.0) smSnap(cadadr(u) + 3.0)))
    printf("SARMACRO fill block over the comparator and latch: %L\n" car(last(boxes))))
  foreach(b boxes
    foreach(lp layers
      unless(dbCreateRect(cv lp smBox(nth(0 b) + dx nth(1 b) + dy nth(2 b) + dx nth(3 b) + dy))
        error("cannot draw %L" lp)))))

let((b) b = smBox(0.0 0.0 W H)
  dbCreatePRBoundary(cv list(caar(b):cadar(b) caadr(b):cadar(b) caadr(b):cadadr(b) caar(b):cadadr(b))))
printf("SARMACRO %s: %d shapes, bbox %L, prBoundary %L\n" name length(cv~>shapes) cv~>bBox cv~>prBoundary~>bBox)
dbSave(cv) dbClose(cv)

; ------------------------------------------------------------- schematic --
let((conns pins y)
  conns = mapcar(lambda((t0) list(t0~>name t0~>name)) dbOpenCellViewByType(lib "sar" "symbol" nil "r")~>terminals)
  y = 3.0
  pins = mapcar(lambda((t0) y = y - 0.25 list(t0~>name t0~>direction -4.0 y)) sch~>terminals)
  m1SymDropStale(lib name mapcar('car pins))
  m1SchBuild(lib name list(list("XCORE" lib "sar" 0.0 0.0 conns)) pins))
dbClose(core)
)
exit()
