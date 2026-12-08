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
;   MACRO_CORE=<cell>               the core cell (default sar): a copy of the
;                                   team's core with something added, e.g. sar_g
;   MACRO_FILL_SKIP=<regexp>        instances of the core, by name, that the
;                                   fill block over the comparator leaves out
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
;   - vdda decoupling: thin-oxide nfet_01v8 capacitors (gate vdda; source,
;     drain and body vssa) in the core's two vref decap rows, which hold only
;     the core's met3/capm/via3/met4: met1 vssa plates on the taps and strip
;     ends, met2 vdda strips on the gate bars, via stacks up to the vssa and
;     vdda met4 straps where the rows have no met3 of the core;
;   - met1 under each unit capacitor of both arrays: a grounded square below
;     the unit's own vssa met2 shield (the fill blocks keep the chip's fill
;     out of the arrays, and the deck's met1 oxide density needs the metal);
;   - fill blocks (diffusion, poly, li1, met1 .. met5 fill_block; and cfom,
;     cmm1 .. cmm5 waffleDrop, the older layers the open PDK's Magic reads)
;     over the two arrays with the gap between them, the inputs' corridor, and
;     the comparator with the latch;
;   - the PR boundary (the LEF's SIZE).
; The schematic is the core's symbol with a pin per core pin, and the
; decoupling devices, one per layout instance.

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib coreName fillSkip view variant name oldBlocks core cb sch dx dy ext W H G cv tf pinsOut dirs edgeR edgeL straps decaps decInfo)
lib = "sar_adc"
coreName = getShellEnvVar("MACRO_CORE") || "sar"
fillSkip = getShellEnvVar("MACRO_FILL_SKIP")
view = getShellEnvVar("MACRO_VIEW") || "layout"
variant = lowerCase(getShellEnvVar("MACRO_VARIANT") || "l")
unless(member(variant '("l" "r")) error("MACRO_VARIANT must be l or r"))
name = getShellEnvVar("MACRO_NAME") ||
       strcat(if(view == "layout_hv" "sar_macro_hv" "sar_macro") if(variant == "r" "_r" ""))
oldBlocks = getShellEnvVar("MACRO_OLD_FILLBLOCK") != "0"

core = dbOpenCellViewByType(lib coreName view nil "r")
unless(core error("no sar_adc/%s/%s" coreName view))
cb = core~>prBoundary~>bBox
edgeL = caar(cb)  edgeR = caadr(cb)            ; -6.7 and 265.525 (7 Dec)
procedure(smSnap(v) round(v / 0.005) * 0.005)
dx = smSnap(-edgeL)
dy = smSnap(0.68 * ceiling(-cadar(cb) / 0.68 - 1e-9))
ext = 2.0
W = smSnap(edgeR + dx + ext)
H = smSnap(0.01 * ceiling((cadadr(cb) + dy) * 100.0 - 1e-6))
G = if(variant == "r" list(W:0 "MY" 1.0) list(0:0 "R0" 1.0))
printf("SARMACRO %s: core %s/%s at (%g, %g), outline %g x %g, variant %s\n" name coreName view dx dy W H variant)

; pin directions from the core's schematic (the layout calls latch_out inputOutput)
sch = dbOpenCellViewByType(lib coreName "schematic" nil "r")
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
            ; top and bottom edges (in the rows the core has no metal under
            ; them; the decoupling below runs its met1 .. met3 there)
            (lay == "met4"
              straps = cons(list(tn x0 x1) straps)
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
      unless(i~>cellName == "cdac_8b" || i~>libName != lib || (fillSkip && rexMatchp(fillSkip i~>name))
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

; ------------------------------------------------------- vdda decoupling --
; nfet_01v8 pcells, l 4 um, 62 fingers of 15.5 um, gates joined at one end
; (connectGates Top), source/drain strips in met1, a body tap along the other
; end. Per row two mirrored pairs share their gate bars and their taps:
;   tap | A (R0) | gate bar | B (MX) | tap | A (R0) | gate bar | B (MX) | tap
; met1 vssa plates over each tap and the strips' ends, out to the vssa straps;
; a met2 vdda strip over each gate bar, out to the vdda straps; and at each
; strap a full-height stack (met1/via/met2/via2/met3/via3 for vssa,
; met2/via2/met3/via3 for vdda) into the core's met4 strap. In the pcell's own
; frame: strips y 0 .. fw, gate bar fw + 0.19 .. fw + 0.46, tap met1
; -0.63 .. -0.36, implants -0.78 .. fw + 0.51; finger pitch l + 0.28.
procedure(smCuts(lay x0 y0 x1 y1 cut pitch enc)
  let((nx ny ox oy)
    nx = floor((x1 - x0 - 2.0 * enc - cut) / pitch + 1e-6) + 1
    ny = floor((y1 - y0 - 2.0 * enc - cut) / pitch + 1e-6) + 1
    ox = smSnap(x0 + (x1 - x0 - (nx - 1) * pitch - cut) / 2.0)
    oy = smSnap(y0 + (y1 - y0 - (ny - 1) * pitch - cut) / 2.0)
    for(i 0 nx - 1
      for(j 0 ny - 1
        smRect(lay ox + i * pitch oy + j * pitch ox + i * pitch + cut oy + j * pitch + cut)))
    nx * ny))
let((decL decFW decN pitchX vssL vssR vddL vddR sel xi polyEnd params rows k)
  decL = 4.0  decFW = 15.5
  pitchX = decL + 0.28
  ; the straps: vssa outermost, then vdda, from each edge
  sel = lambda((net pick) car(sort(setof(s straps car(s) == net) pick)))
  vssL = funcall(sel "vssa" lambda((a b) cadr(a) < cadr(b)))
  vssR = funcall(sel "vssa" lambda((a b) cadr(a) > cadr(b)))
  vddL = funcall(sel "vdda" lambda((a b) cadr(a) < cadr(b)))
  vddR = funcall(sel "vdda" lambda((a b) cadr(a) > cadr(b)))
  unless(vssL && vddL && caddr(vssL) + 1.0 < cadr(vddL) && caddr(vddR) + 1.0 < cadr(vssR)
    error("decoupling: unexpected supply straps %L" straps))
  ; fingers between the vssa straps, 1 um clear of them, centred
  decN = 2 * floor((cadr(vssR) - caddr(vssL) - 2.0 - 0.51 + 0.28) / pitchX / 2.0)
  xi = smSnap((caddr(vssL) + cadr(vssR)) / 2.0 - (decN * pitchX - 0.28) / 2.0)
  polyEnd = xi + decN * pitchX - 0.28
  decInfo = list(decN decFW decL)
  params = list(list("l" "string" "4u") list("fw" "string" "15.5u") list("fingers" "float" float(decN))
                list("connectGates" "string" "Top") list("connectSD" "string" "None")
                list("sdMetSwitch" "boolean" t) list("tap" "string" "Detached") list("bottomTap" "boolean" t))
  ; the rows in the core's frame: under its arrays and over them; they must
  ; hold nothing of the core below met3, and the stacks' columns no met3
  rows = list(list(cadar(cb) 0.0) list(429.32 cadadr(cb)))
  foreach(r rows
    foreach(lay '("nwell" "diff" "tap" "poly" "li1" "met1" "met2")
      when(dbGetTrueOverlaps(core list(edgeL:car(r) edgeR:cadr(r)) list(lay "drawing") 32)
        error("decoupling: the core has %s in its decap row %L" lay r)))
    foreach(s list(vssL vssR vddL vddR)
      when(dbGetTrueOverlaps(core list(cadr(s) - dx - 0.5:car(r) caddr(s) - dx + 0.5:cadr(r)) list("met3" "drawing") 32)
        error("decoupling: the core has met3 at the %s strap in row %L" car(s) r))))
  k = 0
  foreach(r rows
    let((r0 r1 ext yA0 yB0 yA1 yB1 lo hi ncut)
      r0 = car(r) + dy  r1 = cadr(r) + dy
      ext = 4.0 * decFW + 3.85
      yA0 = smSnap(r0 + (r1 - r0 - ext) / 2.0 + 0.78)
      yB0 = smSnap(yA0 + 2.0 * decFW + 0.65)
      yA1 = smSnap(yB0 + 0.99)
      yB1 = smSnap(yA1 + 2.0 * decFW + 0.65)
      foreach(p list(list(yA0 "R0") list(yB0 "MX") list(yA1 "R0") list(yB1 "MX"))
        let((xf nm)
          nm = sprintf(nil "DCAP%d" k)  k++
          xf = dbConcatTransform(list(xi:car(p) cadr(p) 1.0) G)
          unless(dbCreateParamInstByMasterName(cv "sky130_fd_pr_main" "nfet_01v8" "layout" nm car(xf) cadr(xf) 1 params)
            error("cannot place %s" nm))
          decaps = cons(nm decaps)))
      ; vssa plates: outer ones 1 um wider outwards
      lo = yA0 - 1.63  hi = yB1 + 1.63
      foreach(pl list(list(lo yA0 + 0.3) list(yB0 - 0.3 yA1 + 0.3) list(yB1 - 0.3 hi))
        smRect("met1" cadr(vssL) car(pl) caddr(vssR) cadr(pl)))
      ; vdda strips over the two gate bars, with a via1 every 1 um on the bar
      foreach(yc list(yA0 + decFW + 0.325 yA1 + decFW + 0.325)
        smRect("met2" cadr(vddL) yc - 6.0 caddr(vddR) yc + 6.0)
        smCuts("via" xi + 0.2 yc - 0.135 polyEnd - 0.2 yc + 0.135 0.15 1.0 0.06))
      ; the stacks into the straps
      ncut = 0
      foreach(s list(vssL vssR)
        smRect("met1" cadr(s) lo caddr(s) hi)
        smRect("met2" cadr(s) lo caddr(s) hi)
        smRect("met3" cadr(s) lo caddr(s) hi)
        ncut = ncut + smCuts("via" cadr(s) lo caddr(s) hi 0.15 0.5 0.1))
      foreach(s list(vssL vssR vddL vddR)
        unless(member(s list(vssL vssR)) smRect("met2" cadr(s) lo caddr(s) hi) smRect("met3" cadr(s) lo caddr(s) hi))
        ncut = ncut + smCuts("via2" cadr(s) lo caddr(s) hi 0.2 0.6 0.12)
        ncut = ncut + smCuts("via3" cadr(s) lo caddr(s) hi 0.2 0.6 0.12))
      printf("SARMACRO decoupling row y %g .. %g: 4 x nfet_01v8 %d x %g/%g um at x %g, %d stack cuts\n"
             lo hi decN decFW decL xi ncut)))
  printf("SARMACRO decoupling: %d devices, gate area %g um2\n" k k * decN * decFW * decL))

; --------------------------------------------------- met1 under the arrays --
; The met1 fill block keeps the chip's fill out of the arrays, where the core
; has almost no met1 (2.5 % of the blocked area; 6 % as the deck's measure,
; met1 grown by 0.6 um), and two macros in one 700 um window then fail the
; deck's 80 % (CDR.m1.local.min). Each unit capacitor (mim_cap_adc: 4 x 4 um
; of capm over a met3 bottom plate over a solid 4.8 um vssa met2 shield; 648
; units with the dummies, pitch 8.8 um) gets the same met1 square, 4.4 um,
; centred under its shield and 0.2 um inside the shield's solid part, tied to
; the shield by four via1 cuts. So the pattern is grounded, regular and the
; same in both arrays, and the met2 shield lies between it and the top plate
; everywhere; the gaps between units, where top-plate met4 runs with nothing
; under it, get no met1.
procedure(smUnits(master xf)
  let((res)
    foreach(i master~>instances
      let((tr)
        tr = dbConcatTransform(i~>transform xf)
        cond(
          (i~>cellName == "mim_cap_adc" res = cons(tr res))
          (i~>libName == lib res = append(smUnits(i~>master tr) res)))))
    res))
let((units)
  units = smUnits(core list(0:0 "R0" 1.0))
  foreach(tr units
    let((c cx cy)
      c = dbTransformPoint(2.0:2.0 tr)          ; the unit's centre, core frame
      unless(dbGetTrueOverlaps(core list(car(c) - 0.6:cadr(c) - 0.6 car(c) + 0.6:cadr(c) + 0.6) list("met2" "drawing") 32)
        error("met1 under the arrays: no met2 shield under the unit at %L" c))
      when(dbGetTrueOverlaps(core list(car(c) - 2.7:cadr(c) - 2.7 car(c) + 2.7:cadr(c) + 2.7) list("met1" "drawing") 32)
        error("met1 under the arrays: the core has met1 within 0.5 um of the square at %L" c))
      cx = car(c) + dx  cy = cadr(c) + dy
      smRect("met1" cx - 2.2 cy - 2.2 cx + 2.2 cy + 2.2)
      smCuts("via" cx - 0.5 cy - 0.5 cx + 0.5 cy + 0.5 0.15 0.5 0.1)))
  printf("SARMACRO met1 under the arrays: %d unit squares of 4.4 um\n" length(units)))

let((b) b = smBox(0.0 0.0 W H)
  dbCreatePRBoundary(cv list(caar(b):cadar(b) caadr(b):cadar(b) caadr(b):cadadr(b) caar(b):cadadr(b))))
printf("SARMACRO %s: %d shapes, bbox %L, prBoundary %L\n" name length(cv~>shapes) cv~>bBox cv~>prBoundary~>bBox)
dbSave(cv) dbClose(cv)

; ------------------------------------------------------------- schematic --
let((conns pins y)
  conns = mapcar(lambda((t0) list(t0~>name t0~>name)) dbOpenCellViewByType(lib coreName "symbol" nil "r")~>terminals)
  y = 3.0
  pins = mapcar(lambda((t0) y = y - 0.25 list(t0~>name t0~>direction -4.0 y)) sch~>terminals)
  m1SymDropStale(lib name mapcar('car pins))
  m1SchBuild(lib name
    append(list(list("XCORE" lib coreName 0.0 0.0 conns))
      ; the decoupling devices, as placed (decaps: their names, last first)
      mapcar(lambda((nm)
               list(nm "sky130_fd_pr_main" "nfet_01v8" 10.0 + 1.5 * atoi(substring(nm 5)) -10.0
                    list(list("D" "vssa" "up") list("G" "vdda" "left") list("S" "vssa" "down") list("B" "vssa" "right"))
                    list(list("l" "string" "4u") list("fw" "string" "15.5u")
                         list("fingers" "string" sprintf(nil "%d" car(decInfo)))
                         list("w" "string" sprintf(nil "%gu" car(decInfo) * cadr(decInfo))) list("m" "string" "1")
                         ; per finger, as the pcell's callback would set them
                         list("as" "string" sprintf(nil "%gp" cadr(decInfo) * 0.265))
                         list("ad" "string" sprintf(nil "%gp" cadr(decInfo) * 0.265))
                         list("ps" "string" sprintf(nil "%gu" 2.0 * (cadr(decInfo) + 0.265)))
                         list("pd" "string" sprintf(nil "%gu" 2.0 * (cadr(decInfo) + 0.265))))))
             reverse(decaps)))
    pins))
dbClose(core)
)
exit()
