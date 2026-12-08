;; sar_macro_zg2.il -- sar_macro_zg2: sar_macro_zg (the ADC macro with the
; on-chip zero and the common-mode lift: sar_macro_zg.il, from which this file
; is made, and everything said there holds) on the core sar_adc/sar_zg2
; (sar_zg2_core.il): sar_zg with its two capacitor arrays replaced by our copy
; cdac_8b_k (helper drivers for the top bits beside the team's own, against
; the kick at the start of every sampling; a substrate tie on the array's own
; ground for the termination driver's antenna item) and, with ZG2_CMP, its
; comparator replaced by the binary-trim copy. Every pin, the outline and every
; shape outside the core are sar_macro_zg's.
;
; The other changes against sar_macro_zg.il: (1) the substrate tie strips of
; sar_guard.il are drawn BY DEFAULT (MACRO_GUARD=0 leaves them out), and the
; cell keeps its name either way (sar_macro_zg2, sar_macro_zg2_r); (2) the vdda
; decoupling fingers are 14.5 um, not 15.5 um (latch-up spacing to their tap
; rows); (3) the zero's three switches get a met5 fill block too; (4) our array
; copy cdac_8b_k counts as an array for the comparator's fill block.
;
;   MACRO_VARIANT=r   -> sar_macro_zg2_r: mirrored, analog inputs on the right
;   MACRO_GUARD=0     -> without the tie strips (same name: scratch only)
;   MACRO_NAME=<cell> overrides the name; MACRO_OLD_FILLBLOCK=0 as sar_macro.il
;   MACRO_CORE=<cell> another core than sar_zg2 (scratch runs and controls only)
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after
; sar_zg_core.il and sar_zg2_core.il:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay sar_macro_zg2.il -log sar_macro_zg2.log

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))
load(strcat(getShellEnvVar("MACRO_DIR") "/sar_guard.il"))   ; MACRO_GUARD=1: tie strips, cell name + "s"

let((coreName lib view variant name oldBlocks core cb sch dx dy ext W H G cv tf pinsOut dirs edgeR edgeL straps decaps decInfo zInfo)
lib = "sar_adc"
view = "layout"
variant = lowerCase(getShellEnvVar("MACRO_VARIANT") || "l")
unless(member(variant '("l" "r")) error("MACRO_VARIANT must be l or r"))
name = getShellEnvVar("MACRO_NAME") || strcat("sar_macro_zg2" if(variant == "r" "_r" ""))
oldBlocks = getShellEnvVar("MACRO_OLD_FILLBLOCK") != "0"

coreName = getShellEnvVar("MACRO_CORE") || "sar_zg2"
core = dbOpenCellViewByType(lib coreName view nil "r")
unless(core error("no sar_adc/sar_zg2/%s: run sar_zg_core.il and sar_zg2_core.il first" view))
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
            ; sar_zg's inputs (met1 stubs at the arrays): the nets vpi and vni
            ; of the macro; the macro's own vp and vn pins are made with the zero
            (member(tn '("vp" "vn"))
              net = dbMakeNet(cv if(tn == "vp" "vpi" "vni")))
            ; met3 on the core's right edge: carry on to the macro's edge
            (lay == "met3" && abs(caadr(b) - edgeR) < 1e-4
              smRect("met3" x0 y0 W y1)
              net = smPin(tn "met3" list(W - 0.6:y0 W:y1) tn))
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
  ; cell of the core that is not an array or a decap, plus 2 um (x) / 3 um (y);
  ; the lift's gates (instances X..., sar_g_lay.py) are left out, as in
  ; sar_macro_g: its delay row has its own blocks inside the core
  let((u)
    u = nil
    foreach(i core~>instances
      ; (our array copy cdac_8b_k is an array too: a name test for cdac_8b alone would widen this box over the lift)
      unless(rexMatchp("^cdac_8b" i~>cellName) || i~>libName != lib || rexMatchp("^X" i~>name)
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
; nfet_01v8 pcells, l 4 um, 62 fingers of 14.5 um (sar_macro_zg: 15.5 um), gates joined at one end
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
  ; 14.5 um, not sar_macro_zg's 15.5: a finger's far end (at the gate bar) is then 14.85 um from its tap row,
  ; inside the open PDK's latch-up spacing (n+ to a contacted p-tap under 15 um; 15.85 um with 15.5)
  decL = 4.0  decFW = 14.5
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
  params = list(list("l" "string" "4u") list("fw" "string" sprintf(nil "%gu" decFW)) list("fingers" "float" float(decN))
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

; ------------------------------------------------------------------ zero --
; Three of the team's thick-oxide bootstrapped switches, in series with the
; inputs (all numbers in the core's frame):
;   XMA  vp  -> vpi   enabled by samplep   (the P input, normal conversions)
;   XMN  vn  -> vni   enabled by sample    (the N input, every conversion)
;   XMB  vn  -> vpi   enabled by samplez   (the zero: the P array samples vn)
; vpi and vni are the inputs of the two arrays' own sampling switches (the
; pins vp and vn of sar_zg, met1 stubs at x 23.7 .. 26.898). The macro's vp and
; vn pins are met3 on the left edge where sar_macro_hv has them.
; Places. (X, YP) is where sar_macro_z has XMA; the lift's control block stands
; there, so nothing is placed at it: it is the reference the pin boxes are
; taken from. XMN is its mirror image below the comparator (about y = ym, the
; middle of the gap between the arrays), as in sar_macro_z. XMB sits above
; ctlp<4> (y 353.5), as in sar_macro_z. XMA sits above XMB, as XMB's mirror
; image about y = yq, the middle of XMB's vdda run, which the two share. All
; three are mirrored in x so that their in and out pins face the arrays.
; The four input wires run on met3 along the gap between the arrays (which is
; empty on every layer), 2.8 um and 4.0 um from the top-plate lines, the pad
; side on the inner tracks. On the P side vpi goes up on met3 (x 198.2) to
; both switches; vn (x 200.6) and vp (x 202.0) go up on met4 over vpi's stubs.
let((sw ym X YP YC DC P yo yi e0 xs xa xb xc xd xe xr yq yiA yoA yeA plan vddR vssR sel allow sp half zk idf)
  sw = dbOpenCellViewByType(lib "bootstrap_sw" "layout_hv" nil "r")
  unless(sw error("no sar_adc/bootstrap_sw/layout_hv"))
  ym = 214.655
  X = 241.0  YP = 255.0  YC = 356.0     ; XMN: R180 at (X, 2 ym - YP); XMB: MY at (X, YC); XMA: R180 at (X, 2 yq - YC)
  DC = YC - YP
  procedure(zM(y) smSnap(2.0 * ym - y))
  idf = lambda((y) y)
  ; a pin of the switch, in the core's frame, for a switch MY at (X, YP)
  procedure(zPinBox(nm)
    let((tm b) tm = dbFindTermByName(sw nm)
      unless(tm && length(tm~>pins) == 1 && car(tm~>pins)~>fig~>layerName == "met1"
        error("bootstrap_sw/layout_hv: pin %s is not one met1 shape" nm))
      b = car(tm~>pins)~>fig~>bBox
      list(smSnap(X - caadr(b)) smSnap(YP + cadar(b)) smSnap(X - caar(b)) smSnap(YP + cadadr(b)))))
  P = mapcar(lambda((nm) list(nm zPinBox(nm))) '("en" "in" "out" "vdd" "vss"))
  procedure(zP(nm k) nth(k cadr(assoc(nm P))))
  yo = smSnap((zP("out" 1) + zP("out" 3)) / 2.0)
  yi = smSnap((zP("in" 1) + zP("in" 3)) / 2.0)
  e0 = zP("en" 1)
  yq = smSnap(zP("vdd" 3) + DC + 1.91)          ; the middle of XMB's vdda run
  procedure(zQ(y) smSnap(2.0 * yq - y))
  yiA = zQ(yi + DC)  yoA = zQ(yo + DC)          ; XMA's in and out pins
  yeA = zQ(e0 + DC - 1.15)                      ; the via above XMA's en pin
  ; the block each switch goes into must hold nothing of the core
  let((b) b = sw~>bBox
    foreach(yy list(list(zQ(YC + cadadr(b)) zQ(YC + cadar(b))) list(zM(YP + cadadr(b)) zM(YP + cadar(b))) list(YC + cadar(b) YC + cadadr(b)))
      foreach(lay '("nwell" "diff" "tap" "poly" "li1" "met1" "met2" "met3" "met4" "capm")
        when(dbGetTrueOverlaps(core list(X - caadr(b) - 0.3:car(yy) - 0.3 X - caar(b) + 0.3:cadr(yy) + 0.3) list(lay "drawing") 32)
          error("zero: the core has %s where a switch goes, y %L" lay yy)))))
  ; sar_zg's inputs must be the met1 stubs
  foreach(nm '("vp" "vn")
    let((tm) tm = dbFindTermByName(core nm)
      unless(tm && length(tm~>pins) == 1 && car(tm~>pins)~>fig~>layerName == "met1" &&
             abs(caar(car(tm~>pins)~>fig~>bBox) - 23.7) < 1e-4
        error("zero: sar_zg2's pin %s is not the met1 stub at x 23.7 (run sar_zg_core.il, sar_zg2_core.il)" nm))))
  ; the right-hand supply straps (macro frame in `straps`)
  sel = lambda((net) car(sort(setof(s straps car(s) == net) lambda((a b) cadr(a) > cadr(b)))))
  vddR = funcall(sel "vdda")  vssR = funcall(sel "vssa")
  unless(vddR && vssR && caddr(vddR) - cadr(vddR) > 3.9 && caddr(vssR) - cadr(vssR) > 3.9
    error("zero: unexpected supply straps %L" straps))

  ; ---- the plan: (net kind layer-or-via x0 y0 x1 y1), core frame
  plan = nil
  procedure(zR(net lay x0 y0 x1 y1) plan = cons(list(net "rect" lay x0 min(y0 y1) x1 max(y0 y1)) plan))
  procedure(zV(net via x y) plan = cons(list(net "via" via x y x y) plan))
  ; a via stack from metal a up to metal b, with the pads the minimum areas need
  procedure(zStk(net a b x y)
    let((names) names = '("M1M2_C" "M2M3_C" "M3M4_C")
      for(i a b - 1 zV(net nth(i - 1 names) x y))
      when(a <= 2 && b >= 2 zR(net "met2" x - 0.3 y - 0.3 x + 0.3 y + 0.3))
      when(a <= 3 && b >= 3 zR(net "met3" x - 0.3 y - 0.3 x + 0.3 y + 0.3))
      when(a <= 4 && b >= 4 zR(net "met4" x - 0.45 y - 0.45 x + 0.45 y + 0.45))))
  ; a met3 -> met1 stack beside a switch and met1 to its pin; y: the pin's middle
  xs = 209.0
  procedure(zToPin(net pin y)
    zStk(net 1 3 xs y)
    zR(net "met1" xs - 0.3 y - 0.3 zP(pin 0) + 0.33 y + 0.3))
  ; a met3 stub from a riser at x to the stack beside the switch, and on to the pin
  procedure(zStub(net pin x y)
    zR(net "met3" x - 0.3 y - 0.3 xs + 0.3 y + 0.3)
    zToPin(net pin y))
  xa = 199.4  xb = 198.2  xc = 200.6  xd = 202.0   ; risers: vn down to XMN (met3), vpi / vni (met3), vn up to XMB (met4), vp up to XMA (met4)
  ; the macro's own inputs: met3 from the left edge (where sar's line was), a
  ; step into the gap and a track along it
  ; vn: the track, down on met3 to XMN's in; and up on met4 to XMB's in
  zR("vn" "met3" edgeL 206.71 20.6 208.31)
  zR("vn" "met3" 20.0 zM(217.4) 20.6 207.51)
  zR("vn" "met3" 20.0 zM(217.4) xc + 0.3 zM(218.0))
  zR("vn" "met3" xa - 0.3 zM(217.4) xa + 0.3 zM(yi + 0.3))
  zStub("vn" "in" xa zM(yi))
  zStk("vn" 3 4 xc zM(217.7))
  zR("vn" "met4" xc - 0.3 zM(217.7) - 0.45 xc + 0.3 yi + DC + 0.45)
  zStk("vn" 3 4 xc yi + DC)
  zStub("vn" "in" xc yi + DC)
  ; vp: the track, then up on met4 to XMA's in
  zR("vp" "met3" edgeL 221.01 20.6 222.61)
  zR("vp" "met3" 20.0 217.4 20.6 221.81)
  zR("vp" "met3" 20.0 217.4 xd + 0.3 218.0)
  zStk("vp" 3 4 xd 217.7)
  zR("vp" "met4" xd - 0.3 217.7 - 0.45 xd + 0.3 yiA + 0.45)
  zStk("vp" 3 4 xd yiA)
  zStub("vp" "in" xd yiA)
  ; the arrays' inputs: met1 off the stub, up to met3, a track along the gap, then
  ; down (vni) to XMN's out, or up (vpi) to XMB's out and on to XMA's
  foreach(spec list(list("vpi" 221.31 idf) list("vni" 208.01 'zM))
    let((net ys f) net = nth(0 spec) ys = nth(1 spec) f = nth(2 spec)
      zR(net "met1" 24.4 funcall(f 218.3) 25.6 ys)
      zStk(net 1 3 25.0 funcall(f 218.9))
      zR(net "met3" 24.7 funcall(f 218.6) xb + 0.3 funcall(f 219.2))))
  zR("vni" "met3" xb - 0.3 zM(218.6) xb + 0.3 zM(yo + 0.3))
  zStub("vni" "out" xb zM(yo))
  zR("vpi" "met3" xb - 0.3 218.6 xb + 0.3 yoA + 0.3)
  zStub("vpi" "out" xb yo + DC)
  zStub("vpi" "out" xb yoA)
  ; the enables.
  xe = 227.5
  unless(zP("en" 0) + 0.5 < xe && xe < zP("en" 2) - 0.5 error("zero: en pin moved: %L" assoc("en" P)))
  zInfo = list(list("samplep" 247.18) list("samplez" 345.1))
  foreach(spec zInfo
    unless(abs((cadr(spec) + dy - 0.34) / 0.68 - round((cadr(spec) + dy - 0.34) / 0.68)) < 1e-6
      error("zero: %s is not on a met3 track" car(spec))))
  ; samplez: a met3 track from the right edge, met2 up to XMB's en (as sar_macro_z)
  let((yp) yp = cadr(assoc("samplez" zInfo))
    zR("samplez" "met3" xe - 0.3 yp - 0.2 W - dx yp + 0.2)
    zR("samplez" "met1" xe - 0.3 e0 + DC - 1.5 xe + 0.3 e0 + DC + 0.3)
    zV("samplez" "M1M2_C" xe e0 + DC - 1.15)
    zR("samplez" "met2" xe - 0.15 yp - 0.2 xe + 0.15 e0 + DC - 0.85)
    zV("samplez" "M2M3_C" xe yp)
    zR("samplez" "met3" xe - 0.3 yp - 0.3 xe + 0.3 yp + 0.3))
  ; samplep: its met3 track only from the right edge to a met2 riser at x = xr,
  ; right of everything the lift has on met2; up past the lift, the control
  ; lines and both switches; across above XMA on met2; down to XMA's en
  xr = 282.8
  let((yp) yp = cadr(assoc("samplep" zInfo))
    zR("samplep" "met3" xr - 0.3 yp - 0.2 W - dx yp + 0.2)
    zV("samplep" "M2M3_C" xr yp)
    zR("samplep" "met3" xr - 0.3 yp - 0.3 xr + 0.3 yp + 0.3)
    zR("samplep" "met2" xr - 0.15 yp - 0.2 xr + 0.15 yeA + 0.15)
    zR("samplep" "met2" xe - 0.15 yeA - 0.15 xr + 0.15 yeA + 0.15)
    zV("samplep" "M1M2_C" xe yeA)
    zR("samplep" "met1" xe - 0.3 zQ(e0 + DC + 0.3) xe + 0.3 zQ(e0 + DC - 1.5)))
  ; sample: from the core's own met3 line to the N array (y 175.58 .. 175.98) down to XMN's en
  zR("sample" "met1" xe - 0.3 zM(e0 + 0.3) xe + 0.3 zM(e0 - 1.5))
  zV("sample" "M1M2_C" xe zM(e0 - 1.15))
  zR("sample" "met2" xe - 0.15 zM(e0 - 0.85) xe + 0.15 175.98)
  zV("sample" "M2M3_C" xe 175.78)
  ; vdda and vssa of each switch: met1 to the right-hand straps (XMN, XMB as
  ; sar_macro_z; XMA takes XMB's vdda run and has its vssa run above it, 2 um
  ; further out than the mirror image would be: the core's own vias from its
  ; vssa met3 line into the strap are at the mirror image's place)
  foreach(spec list(list('zM 0.0 t 0.0) list(idf DC t 0.0) list('zQ DC nil 2.0))
    let((f d own dv y1 y0 x0 x1) f = car(spec) d = cadr(spec) own = caddr(spec) dv = nth(3 spec)
      y1 = zP("vdd" 3) + d  x0 = smSnap(cadr(vddR) - dx + 0.23)  x1 = smSnap(caddr(vddR) - dx - 0.27)
      zR("vdda" "met1" 230.0 funcall(f y1 - 0.3) 232.0 funcall(f y1 + 2.41))
      when(own
        zR("vdda" "met1" 230.0 funcall(f y1 + 1.41) x1 funcall(f y1 + 2.41))
        foreach(lay '("met2" "met3") zR("vdda" lay x0 funcall(f y1 + 1.41) x1 funcall(f y1 + 2.41)))
        foreach(xv list(x0 + 0.6 (x0 + x1) / 2.0 x1 - 0.6)
          foreach(vn '("M1M2_C" "M2M3_C" "M3M4_C") zV("vdda" vn smSnap(xv) funcall(f y1 + 1.91)))))
      y0 = zP("vss" 1) + d - 7.415 - dv  x0 = smSnap(cadr(vssR) - dx + 0.23)  x1 = smSnap(caddr(vssR) - dx - 0.27)
      zR("vssa" "met1" 214.0 funcall(f y0) 216.0 funcall(f zP("vss" 1) + d + 0.3))
      zR("vssa" "met1" 214.0 funcall(f y0) x1 funcall(f y0 + 1.0))
      foreach(lay '("met2" "met3") zR("vssa" lay x0 funcall(f y0) x1 funcall(f y0 + 1.0)))
      foreach(xv list(x0 + 0.6 (x0 + x1) / 2.0 x1 - 0.6)
        foreach(vn '("M1M2_C" "M2M3_C" "M3M4_C") zV("vssa" vn smSnap(xv) funcall(f y0 + 0.5))))))
  plan = reverse(plan)

  ; ---- the three switches
  foreach(spec list(list("XMA" zQ(YC) "R180") list("XMN" zM(YP) "R180") list("XMB" YC "MY"))
    let((xf) xf = dbConcatTransform(list(X + dx:cadr(spec) + dy caddr(spec) 1.0) G)
      unless(dbCreateInst(cv sw car(spec) car(xf) cadr(xf)) error("cannot place %s" car(spec)))))

  ; ---- before anything is drawn: every shape of the plan, grown by its layer's
  ; spacing, may touch or come near only metal of its own net, anywhere in the
  ; hierarchy (the core, its cells, the three switches). A hit at the macro's
  ; own level is allowed only for the supply stacks on the straps' met4. The
  ; lift's own wires in the core carry no net name (sar_g_lay.py draws plain
  ; rectangles): of those only its two supply trunks under the right-hand vdda
  ; and vssa straps may be met, by the stacks of the same supply.
  sp = '(("met1" 0.14) ("met2" 0.14) ("met3" 0.3) ("met4" 0.3))
  half = '(("M1M2_C" "met1" "met2" 0.16) ("M2M3_C" "met2" "met3" 0.185) ("M3M4_C" "met3" "met4" 0.19))
  allow = '(("vp" ("XMA" "in")) ("vn" ("XMN" "in") ("XMB" "in"))
            ("vpi" ("XCORE" "vp") ("XCORE" "vin") ("XMA" "out") ("XMB" "out"))
            ("vni" ("XCORE" "vn") ("XCORE" "vin") ("XMN" "out"))
            ("samplep" ("XMA" "en")) ("samplez" ("XMB" "en")) ("sample" ("XCORE" "sample") ("XMN" "en"))
            ("vdda" ("XCORE" "vdda") ("XMA" "vdd") ("XMN" "vdd") ("XMB" "vdd"))
            ("vssa" ("XCORE" "vssa") ("XMA" "vss") ("XMN" "vss") ("XMB" "vss")))
  procedure(zChain(h) if(listp(h) cons(car(h) zChain(car(last(h)))) list(h)))
  ; a shape of the core's own level without a net, wholly under the right-hand strap of `net`
  procedure(zTrunk(net ch)
    let((o s) o = car(last(ch)) s = if(net == "vdda" vddR vssR)
      length(ch) == 2 && dbobjectp(car(ch)) && car(ch)~>name == "XCORE" && dbobjectp(o) && !o~>net &&
      member(net '("vdda" "vssa")) && member(o~>layerName || "via" '("met2" "met3" "via")) &&
      caar(o~>bBox) > cadr(s) - dx - 0.01 && caadr(o~>bBox) < caddr(s) - dx + 0.01))
  zk = 0
  let((bad)
    foreach(e plan
      let((net boxes)
        net = car(e)
        boxes = if(cadr(e) == "rect" list(list(caddr(e) nth(3 e) nth(4 e) nth(5 e) nth(6 e)))
                  let((v) v = assoc(caddr(e) half)
                    list(list(nth(1 v) nth(3 e) - nth(3 v) nth(4 e) - nth(3 v) nth(3 e) + nth(3 v) nth(4 e) + nth(3 v))
                         list(nth(2 v) nth(3 e) - nth(3 v) nth(4 e) - nth(3 v) nth(3 e) + nth(3 v) nth(4 e) + nth(3 v)))))
        foreach(bx boxes
          let((lay s g) lay = car(bx) s = cadr(assoc(lay sp))
            g = smBox(nth(1 bx) + dx - s nth(2 bx) + dy - s nth(3 bx) + dx + s nth(4 bx) + dy + s)
            zk++
            foreach(h dbGetTrueOverlaps(cv g list(lay "drawing") 32)
              let((ch top nn) ch = zChain(h) top = car(ch)
                nn = car(setof(x mapcar(lambda((o) dbobjectp(o) && o~>net && o~>net~>name) reverse(ch)) x))
                unless(if(length(ch) == 1
                         lay == "met4" && member(net '("vdda" "vssa"))
                         (dbobjectp(top) && member(list(top~>name nn) cdr(assoc(net allow)))) || zTrunk(net ch))
                  bad = cons(sprintf(nil "%s %s %L: %s %L %L in %L" net lay bx
                                     car(last(ch))~>objType nn car(last(ch))~>bBox mapcar(lambda((o) if(dbobjectp(o) o~>name || o~>objType o)) ch)) bad))))))))
    when(bad error("zero: the plan touches other metal; nothing was drawn:\n  %s" buildString(bad "\n  "))))
  ; ---- draw
  foreach(e plan
    if(cadr(e) == "rect"
      smRect(caddr(e) nth(3 e) + dx nth(4 e) + dy nth(5 e) + dx nth(6 e) + dy)
      smVia(caddr(e) nth(3 e) + dx nth(4 e) + dy)))
  ; ---- the pins: vp and vn on the left edge where sar_macro_hv has them, the
  ; two enables on the right edge where sar_macro_z has them
  foreach(spec append(list(list("vp" smBox(0.0 221.01 + dy 0.6 222.61 + dy)) list("vn" smBox(0.0 206.71 + dy 0.6 208.31 + dy)))
                      mapcar(lambda((z) list(car(z) smBox(W - 0.6 cadr(z) + dy - 0.2 W cadr(z) + dy + 0.2))) zInfo))
    let((net fig)
      net = dbMakeNet(cv car(spec))
      when(net~>term error("zero: %s is a terminal already" car(spec)))
      dbCreateTerm(net car(spec) "input")
      fig = dbCreateRect(cv list("met3" "pin") cadr(spec))
      dbCreatePin(net fig car(spec))
      dbCreateLabel(cv list("met3" "pin") centerBox(cadr(spec)) car(spec) "centerCenter" "R0" "roman" 0.2)))
  ; fill blocks over the three switches, met5 included (sar_macro_zg leaves met5
  ; open; here the switches' boost capacitors get the met5 block that the core's
  ; own switches have under the arrays' block)
  let((b layers) b = sw~>bBox
    layers = list(list("diff" "fill_block") list("poly" "fill_block") list("li1" "fill_block") list("met1" "fill_block")
                  list("met2" "fill_block") list("met3" "fill_block") list("met4" "fill_block") list("met5" "fill_block"))
    when(oldBlocks
      layers = append(layers list(list("cfom" "waffleDrop") list("cmm1" "waffleDrop") list("cmm2" "waffleDrop")
                                  list("cmm3" "waffleDrop") list("cmm4" "waffleDrop") list("cmm5" "waffleDrop"))))
    foreach(yy list(list(zQ(YC + cadadr(b) + 1.0) zQ(YC + cadar(b) - 1.0)) list(zM(YP + cadadr(b) + 1.0) zM(YP + cadar(b) - 1.0))
                    list(YC + cadar(b) - 1.0 YC + cadadr(b) + 1.0))
      foreach(lp layers
        dbCreateRect(cv lp smBox(X - caadr(b) - 1.0 + dx car(yy) + dy X - caar(b) + 1.0 + dx cadr(yy) + dy)))))
  printf("SARMACRO zero: XMA R180 at (%g, %g), XMN R180 at (%g, %g), XMB MY at (%g, %g) (core frame); %d shapes and vias, %d boxes checked; samplep pin at y %g, samplez pin at y %g\n"
         X zQ(YC) X zM(YP) X YC length(plan) zk cadr(car(zInfo)) + dy cadr(cadr(zInfo)) + dy)
  dbClose(sw))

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
; MACRO_GUARD=1: substrate tie bars on vssa left and right of everything (sar_guard.il)
unless(getShellEnvVar("MACRO_GUARD") == "0" sarGuardStrips())
; -------------------------------------------------------- input clamps --
; (drawn after the guard strips: their bridges onto the left strip's met1 must
; not be read by sar_guard.il as a crossing to step over)
; A second ESD stage at each analog input, ahead of the sampling switches, at
; the pins (the frame's pad and 150 ohm are the first): per input a 5 V diode
; pair, diode_pw2nd_05v5 (n+ in the substrate: the pin to vssa) and
; diode_pd2nw_05v5 (p+ in an n-well: the pin to vdda), each a pcell of
; 10 x 2 um (its own tap of the same size beside it). The n+ diode, the
; pad-connected diffusion in the substrate, stands inside a closed p-tap ring
; on vssa (joined in met1 to the left guard strip); the p+ diode's own n-well
; (tied to vdda by its tap) stands between that ring and everything else. In
; the free margin between the vssa strap and the arrays (x 7.5 .. 30.3: the
; guard strip's own margin, x 0.5 .. 7.4, stays as sar_guard.il wants it;
; nothing there below met3 but the two input lines): vn's pair below its line
; (y 276.75 .. 278.35), vp's above its line (y 291.05 .. 292.65). The pin side
; of both diodes joins a met2 bus at x 9.5 that lands on the input's met3 line
; with a via2; the p+ diode's well tap (right half) reaches the vdda strap
; (met4, x 13.7 .. 17.7) by met2 to x 17.3 and a via stack there.
; MACRO_CLAMPS=0 leaves them out.
unless(getShellEnvVar("MACRO_CLAMPS") == "0"
let((x0 lays hits)
  x0 = 8.625
  ; the margin must hold nothing below met3 (the guard strip ends at x 5.0)
  lays = '("nwell" "diff" "tap" "poly" "li1" "met1" "met2" "licon1" "mcon" "nsdm" "psdm")
  foreach(lay lays
    hits = dbGetTrueOverlaps(cv smBox(7.4 258.0 30.25 309.0) list(lay "drawing") 32)
    when(hits error("clamps: the margin x 7.4 .. 30.25, y 258 .. 309 holds %s" lay)))
  procedure(scCuts(lay xa ya xb yb)               ; 0.17 um cuts, pitch 0.5, 0.1 um from the edges
    smCuts(lay xa ya xb yb 0.17 0.5 0.1))
  ; one input: line = its met3 line's middle y; yN / yP = the two pcells' origins
  foreach(spec list(list("vn" 277.55 265.0 270.5) list("vp" 291.85 300.0 294.5))
    let((pin yl yN yP ri ro xf)
      pin = car(spec) yl = cadr(spec) yN = caddr(spec) yP = cadddr(spec)
      ; the two pcells (w 10 um, l 2 um: diode x0 .. x0+10, its tap x0+10.27 .. x0+20.27, y 0 .. 2)
      foreach(d list(list("diode_pw2nd_05v5" sprintf(nil "DN%s" upperCase(pin)) yN)
                     list("diode_pd2nw_05v5" sprintf(nil "DP%s" upperCase(pin)) yP))
        xf = dbConcatTransform(list(x0:caddr(d) "R0" 1.0) G)
        unless(dbCreateParamInstByMasterName(cv "sky130_fd_pr_main" car(d) "layout" cadr(d) car(xf) cadr(xf) 1
                 list(list("w" "float" 10e-6) list("l" "float" 2e-6)))
          error("clamps: cannot place %s" cadr(d))))
      ; met1 over each half of each pcell (li1 x0+0.2 .. x0+9.8 and x0+10.47 .. x0+20.07, y +0.12 .. +1.88), with mcon
      foreach(y list(yN yP)
        foreach(xx list(list(x0 + 0.2 x0 + 9.8) list(x0 + 10.47 x0 + 20.07))
          smRect("met1" car(xx) y + 0.12 cadr(xx) y + 1.88)
          scCuts("mcon" car(xx) y + 0.12 cadr(xx) y + 1.88)))
      ; the pin side: the n+ diode's left half and the p+ diode's left half, via1 onto a met2 bus at x 8.0, via2 onto the line
      smVia("M1M2_C" 9.5 yN + 1.0)  smVia("M1M2_C" 9.5 yP + 1.0)
      smRect("met2" 9.35 min(yl min(yN yP)) - 0.2 9.65 max(yl max(yN yP) + 1.0) + 0.2)
      smVia("M2M3_C" 9.5 yl)
      ; the p+ diode's well tap (right half, x0 + 10.47 ..) to the vdda strap: via1 at x0 + 11.9, met2 left to
      ; x 17.3 (over the diode's own p+ half's met1: met2 over met1), via2 and via3 there onto the strap
      smVia("M1M2_C" x0 + 11.9 yP + 1.0)
      smRect("met2" 17.1 yP + 0.84 x0 + 12.1 yP + 1.16)
      smVia("M2M3_C" 17.3 yP + 1.0)  smVia("M3M4_C" 17.3 yP + 1.0)
      smRect("met3" 17.05 yP + 0.65 17.55 yP + 1.35)
      ; an n-tap of the TAP layer in the p+ diode's well, on the side away from the n+ diode (the pcell ties
      ; its well with an n+ DIFFUSION; latch-up checks count taps): tap 0.5 um, the well carried over it, met1
      ; joined to the well tap half's met1 (vdda)
      let((ty0 ty1)
        ; 0.63 um from the pcell's diffusion: its n-implant then 0.38 um from the pcell's own (psd.2)
        if(yP < yN
          then ty1 = yP - 0.63 ty0 = ty1 - 0.5
          else ty0 = yP + 2.63 ty1 = ty0 + 0.5)
        smRect("tap" x0 ty0 x0 + 20.27 ty1)
        smRect("nsdm" x0 - 0.125 ty0 - 0.125 x0 + 20.395 ty1 + 0.125)
        smRect("nwell" x0 - 0.18 min(ty0 - 0.18 yP - 0.18) x0 + 20.45 max(ty1 + 0.18 yP + 2.18))
        smRect("li1" x0 ty0 x0 + 20.27 ty1)
        scCuts("licon1" x0 ty0 x0 + 20.27 ty1)
        smRect("met1" x0 ty0 x0 + 20.27 ty1)
        scCuts("mcon" x0 ty0 x0 + 20.27 ty1)
        if(yP < yN
          then smRect("met1" x0 + 15.0 ty0 x0 + 16.0 yP + 0.5)
          else smRect("met1" x0 + 15.0 yP + 1.5 x0 + 16.0 ty1)))
      ; the closed p-tap ring round the n+ diode (its pcell box grown by 0.6 um, 0.5 um wide), on vssa
      ; (0.6: the ring's p-implant then stands 0.475 um from the pcell's own, against psd.2's 0.38)
      ri = list(x0 - 0.725 yN - 0.725 x0 + 20.995 yN + 2.725)
      ro = list(nth(0 ri) - 0.5 nth(1 ri) - 0.5 nth(2 ri) + 0.5 nth(3 ri) + 0.5)
      foreach(r list(list(nth(0 ro) nth(1 ro) nth(2 ro) nth(1 ri)) list(nth(0 ro) nth(3 ri) nth(2 ro) nth(3 ro))
                     list(nth(0 ro) nth(1 ri) nth(0 ri) nth(3 ri)) list(nth(2 ri) nth(1 ri) nth(2 ro) nth(3 ri)))
        smRect("tap" nth(0 r) nth(1 r) nth(2 r) nth(3 r))
        smRect("li1" nth(0 r) nth(1 r) nth(2 r) nth(3 r))
        smRect("met1" nth(0 r) nth(1 r) nth(2 r) nth(3 r))
        scCuts("licon1" nth(0 r) nth(1 r) nth(2 r) nth(3 r))
        scCuts("mcon" nth(0 r) nth(1 r) nth(2 r) nth(3 r)))
      smRect("psdm" nth(0 ro) - 0.125 nth(1 ro) - 0.125 nth(2 ro) + 0.125 nth(1 ri) + 0.125)
      smRect("psdm" nth(0 ro) - 0.125 nth(3 ri) - 0.125 nth(2 ro) + 0.125 nth(3 ro) + 0.125)
      smRect("psdm" nth(0 ro) - 0.125 nth(1 ri) - 0.125 nth(0 ri) + 0.125 nth(3 ri) + 0.125)
      smRect("psdm" nth(2 ri) - 0.125 nth(1 ri) - 0.125 nth(2 ro) + 0.125 nth(3 ri) + 0.125)
      ; the n+ diode's own tap (right half, vssa) to the ring: met1 down (vn) or up (vp) to the ring's side away from the line
      if(yN < yl
        then smRect("met1" x0 + 15.0 nth(1 ro) x0 + 16.0 yN + 0.5)
        else smRect("met1" x0 + 15.0 yN + 1.5 x0 + 16.0 nth(3 ro)))
      ; the ring to the left guard strip (met1 x 2 .. 5)
      smRect("met1" 4.8 yN + 0.5 nth(0 ro) + 0.2 yN + 1.5)
      printf("SARMACRO clamps: %s: DN%s at y %g (ring %L), DP%s at y %g, bus to the line at y %g\n"
             pin upperCase(pin) yN ro upperCase(pin) yP yl)))))
printf("SARMACRO %s: %d shapes, bbox %L, prBoundary %L\n" name length(cv~>shapes) cv~>bBox cv~>prBoundary~>bBox)
dbSave(cv) dbClose(cv)

; ------------------------------------------------------------- schematic --
let((conns pins y)
  ; the core's vp and vn (its arrays' inputs) are the nets vpi and vni of the macro
  conns = mapcar(lambda((t0) list(t0~>name cond((t0~>name == "vp" "vpi") (t0~>name == "vn" "vni") (t t0~>name))))
                 dbOpenCellViewByType(lib coreName "symbol" nil "r")~>terminals)
  y = 3.0
  pins = mapcar(lambda((t0) y = y - 0.25 list(t0~>name t0~>direction -4.0 y)) sch~>terminals)
  foreach(nm '("samplep" "samplez") y = y - 0.25 pins = append(pins list(list(nm "input" -4.0 y))))
  m1SymDropStale(lib name mapcar('car pins))
  m1SchBuild(lib name
    append(list(list("XCORE" lib coreName 0.0 0.0 conns)
                ; the zero: three of the team's switches in series with the inputs
                list("XMA" lib "bootstrap_sw" 20.0 8.0
                     list(list("en" "samplep") list("in" "vp") list("out" "vpi") list("vdd" "vdda") list("vss" "vssa")))
                list("XMN" lib "bootstrap_sw" 20.0 0.0
                     list(list("en" "sample") list("in" "vn") list("out" "vni") list("vdd" "vdda") list("vss" "vssa")))
                list("XMB" lib "bootstrap_sw" 20.0 16.0
                     list(list("en" "samplez") list("in" "vn") list("out" "vpi") list("vdd" "vdda") list("vss" "vssa"))))
      append(
      ; the input clamps (the layout's pcells: 10 x 2 um)
      unless(getShellEnvVar("MACRO_CLAMPS") == "0"
        mapcar(lambda((d)
                 list(nth(0 d) "sky130_fd_pr_main" nth(1 d) nth(4 d) -16.0
                      list(list("PLUS" nth(2 d)) list("MINUS" nth(3 d)))
                      list(list("w" "string" "10u") list("l" "string" "2u") list("area" "string" "20") list("pj" "string" "24")
                           list("m" "string" "1"))))
               list(list("DNVN" "diode_pw2nd_05v5" "vssa" "vn" 30.0) list("DPVN" "diode_pd2nw_05v5" "vn" "vdda" 32.0)
                    list("DNVP" "diode_pw2nd_05v5" "vssa" "vp" 34.0) list("DPVP" "diode_pd2nw_05v5" "vp" "vdda" 36.0))))
      ; the decoupling devices, as placed (decaps: their names, last first)
      mapcar(lambda((nm)
               list(nm "sky130_fd_pr_main" "nfet_01v8" 10.0 + 1.5 * atoi(substring(nm 5)) -10.0
                    list(list("D" "vssa" "up") list("G" "vdda" "left") list("S" "vssa" "down") list("B" "vssa" "right"))
                    list(list("l" "string" "4u") list("fw" "string" sprintf(nil "%gu" cadr(decInfo)))
                         list("fingers" "string" sprintf(nil "%d" car(decInfo)))
                         list("w" "string" sprintf(nil "%gu" car(decInfo) * cadr(decInfo))) list("m" "string" "1")
                         ; per finger, as the pcell's callback would set them
                         list("as" "string" sprintf(nil "%gp" cadr(decInfo) * 0.265))
                         list("ad" "string" sprintf(nil "%gp" cadr(decInfo) * 0.265))
                         list("ps" "string" sprintf(nil "%gu" 2.0 * (cadr(decInfo) + 0.265)))
                         list("pd" "string" sprintf(nil "%gu" 2.0 * (cadr(decInfo) + 0.265))))))
             reverse(decaps))))
    pins))
dbClose(core)
)
exit()
