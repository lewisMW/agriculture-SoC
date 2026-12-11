;; sar_macro_zb.il -- sar_macro_zb: sar_macro_z (the thick-oxide ADC macro with
; the on-chip zero on the input side, sar_macro_z.il: this file is that one,
; and everything said there holds) plus a cure for the error at the bottom of
; the input range.
;
; The error. At the first bit, when vp < vn, the P array's MSB bottom plate
; rises (its driver's PMOS lifts 128 unit capacitors) while bit 6's falls (an
; NMOS drops 64): the fall is three to five times quicker, so the P top plate
; first dips by up to 0.45 V below what it sampled, and only then rises. With
; vp near 0 V the plate goes below ground and the array's sampling switch
; conducts: the code reads high (2 LSB at the sf corner with vp = 0 V).
; The cure. One more PMOS, PMB, from vref to that bottom plate, its gate on
; ctlp<7>, in parallel with the driver's own: the rise keeps pace with the
; fall and the plate no longer dips below ground. Where PMOS is fast the plate
; then overshoots instead for some ns; nothing on a top plate conducts upward.
; Its width (BOOST_W um, default below) is chosen between the two.
;
; What is added to sar_macro_z.il:
;   - the core is sar_adc/sar_zb (sar_zb_core.il): sar_z with the P array's MSB
;     bottom plate out as the pin vb7p (through cdac_8b_b, our copy of the
;     array cell with that one pin more);
;   - PMB: a pfet_01v8 pcell right of the P array's MSB driver, its gate on the
;     core's ctlp<7> met3 line, its drain on vb7p over met3, source and well on
;     the right-hand vref strap; a fill block over it.
;
;   MACRO_VARIANT=r   -> sar_macro_zb_r: mirrored, analog inputs on the right
;   MACRO_NAME=<cell> overrides the name; MACRO_OLD_FILLBLOCK=0 as sar_macro.il
;   BOOST_W=<um>      PMB's width (length 0.15 um); 0 leaves PMB out (the macro
;                     is then sar_macro_z on the core with the extra pin: for
;                     comparisons of the extraction only)
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after
; sar_z_core.il and sar_zb_core.il:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay sar_macro_zb.il -log sar_macro_zb.log

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))
load(strcat(getShellEnvVar("MACRO_DIR") "/sar_guard.il"))   ; MACRO_GUARD=1: tie strips, cell name + "s"

let((lib view variant name oldBlocks core cb sch dx dy ext W H G cv tf pinsOut dirs edgeR edgeL straps decaps decInfo zInfo)
lib = "sar_adc"
view = "layout_hv"
variant = lowerCase(getShellEnvVar("MACRO_VARIANT") || "l")
unless(member(variant '("l" "r")) error("MACRO_VARIANT must be l or r"))
name = getShellEnvVar("MACRO_NAME") || strcat("sar_macro_zb" if(getShellEnvVar("MACRO_GUARD") == "1" "s" "") if(variant == "r" "_r" ""))
oldBlocks = getShellEnvVar("MACRO_OLD_FILLBLOCK") != "0"

core = dbOpenCellViewByType(lib "sar_zb" view nil "r")
unless(core error("no sar_adc/sar_zb/%s: run sar_z_core.il and sar_zb_core.il first" view))
cb = core~>prBoundary~>bBox
edgeL = caar(cb)  edgeR = caadr(cb)            ; -6.7 and 265.525 (7 Dec)
procedure(smSnap(v) round(v / 0.005) * 0.005)
dx = smSnap(-edgeL)
dy = smSnap(0.68 * ceiling(-cadar(cb) / 0.68 - 1e-9))
ext = 2.0
W = smSnap(edgeR + dx + ext)
H = smSnap(0.01 * ceiling((cadadr(cb) + dy) * 100.0 - 1e-6))
G = if(variant == "r" list(W:0 "MY" 1.0) list(0:0 "R0" 1.0))
printf("SARMACRO %s: core sar_zb/%s at (%g, %g), outline %g x %g, variant %s\n" name view dx dy W H variant)

; pin directions from the core's schematic (the layout calls latch_out inputOutput)
sch = dbOpenCellViewByType(lib "sar_zb" "schematic" nil "r")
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
            ; sar_z's inputs (met1 stubs at the arrays): the nets vpi and vni
            ; of the macro; the macro's own vp and vn pins are made with the zero
            (member(tn '("vp" "vn"))
              net = dbMakeNet(cv if(tn == "vp" "vpi" "vni")))
            ; sar_zb's MSB bottom-plate pin: a net of the macro (PMB's drain)
            (tn == "vb7p"
              net = dbMakeNet(cv "vb7p"))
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
  ; cell of the core that is not an array or a decap, plus 2 um (x) / 3 um (y)
  let((u)
    u = nil
    foreach(i core~>instances
      unless(member(i~>cellName '("cdac_8b" "cdac_8b_b")) || i~>libName != lib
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

; ------------------------------------------------------------------ zero --
; Three more of the team's thick-oxide bootstrapped switches, in series with
; the inputs (all numbers in the core's frame):
;   XMA  vp  -> vpi   enabled by samplep   (the P input, normal conversions)
;   XMN  vn  -> vni   enabled by sample    (the N input, every conversion)
;   XMB  vn  -> vpi   enabled by samplez   (the zero: the P array samples vn)
; vpi and vni are the inputs of the two arrays' own sampling switches (the
; pins vp and vn of sar_z, met1 stubs at x 23.7 .. 26.898). The macro's vp and
; vn pins are met3 on the left edge where sar_macro_hv has them.
; XMA sits in the free block above the comparator (between the `sample` met3,
; y 253.5, and ctlp<7>, y 293.9), XMN is its mirror image below it (about
; y = ym, the middle of the gap between the arrays), XMB sits above XMA in the
; block over ctlp<4> (y 353.5). All three are mirrored in x so that their in
; and out pins face the arrays.
; The four input wires run on met3 along the gap between the arrays (which is
; empty on every layer), 2.8 um and 4.0 um from the top-plate lines, the pad
; side on the inner tracks; vn reaches XMB on met4 over the P-side wires.
let((sw ym X YP YC DC P yo yi e0 xs xa xb xc xe plan vddR vssR sel allow sp half zk idf bw bx by byd vrfR)
  sw = dbOpenCellViewByType(lib "bootstrap_sw" "layout_hv" nil "r")
  unless(sw error("no sar_adc/bootstrap_sw/layout_hv"))
  ym = 214.655
  X = 241.0  YP = 255.0  YC = 356.0     ; XMA: MY at (X, YP); XMN: R180 at (X, 2 ym - YP); XMB: MY at (X, YC)
  DC = YC - YP
  procedure(zM(y) smSnap(2.0 * ym - y))
  idf = lambda((y) y)
  ; a pin of the switch, in the core's frame, for XMA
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
  ; the block each switch goes into must hold nothing of the core
  let((b) b = sw~>bBox
    foreach(yy list(list(YP + cadar(b) YP + cadadr(b)) list(zM(YP + cadadr(b)) zM(YP + cadar(b))) list(YC + cadar(b) YC + cadadr(b)))
      foreach(lay '("nwell" "diff" "tap" "poly" "li1" "met1" "met2" "met3" "met4" "capm")
        when(dbGetTrueOverlaps(core list(X - caadr(b) - 0.3:car(yy) - 0.3 X - caar(b) + 0.3:cadr(yy) + 0.3) list(lay "drawing") 32)
          error("zero: the core has %s where a switch goes, y %L" lay yy)))))
  ; sar_z's inputs must be the met1 stubs
  foreach(nm '("vp" "vn")
    let((tm) tm = dbFindTermByName(core nm)
      unless(tm && length(tm~>pins) == 1 && car(tm~>pins)~>fig~>layerName == "met1" &&
             abs(caar(car(tm~>pins)~>fig~>bBox) - 23.7) < 1e-4
        error("zero: sar_z's pin %s is not the met1 stub at x 23.7 (run sar_z_core.il)" nm))))
  ; the right-hand supply straps (macro frame in `straps`)
  sel = lambda((net) car(sort(setof(s straps car(s) == net) lambda((a b) cadr(a) > cadr(b)))))
  vddR = funcall(sel "vdda")  vssR = funcall(sel "vssa")
  unless(vddR && vssR && caddr(vddR) - cadr(vddR) > 3.9 && caddr(vssR) - cadr(vssR) > 3.9
    error("zero: unexpected supply straps %L" straps))
  vrfR = funcall(sel "vref")
  unless(vrfR && caddr(vrfR) - cadr(vrfR) > 3.9 && caddr(vrfR) < cadr(vddR) error("booster: unexpected vref strap %L" straps))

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
  ; the macro's own inputs: met3 from the left edge (where sar's line was), a
  ; step into the gap, a track along it, then up (vp) or down (vn) to the in pin
  xa = 199.4  xb = 198.2  xc = 200.6     ; risers: pad side, array side, vn to XMB (met4)
  foreach(spec list(list("vp" 221.01 222.61 idf) list("vn" 206.71 208.31 'zM))
    let((net y0 y1 f) net = nth(0 spec) y0 = nth(1 spec) y1 = nth(2 spec) f = nth(3 spec)
      zR(net "met3" edgeL y0 20.6 y1)
      zR(net "met3" 20.0 funcall(f 217.4) 20.6 (y0 + y1) / 2.0)
      zR(net "met3" 20.0 funcall(f 217.4) xa + 0.3 funcall(f 218.0))
      zR(net "met3" xa - 0.3 funcall(f 217.4) xa + 0.3 funcall(f yi + 0.3))
      zR(net "met3" xa - 0.3 funcall(f yi - 0.3) xs + 0.3 funcall(f yi + 0.3))
      zToPin(net "in" funcall(f yi))))
  zR("vn" "met3" xa - 0.3 zM(218.0) xc + 0.3 zM(217.4))
  zStk("vn" 3 4 xc zM(217.7))
  zR("vn" "met4" xc - 0.3 zM(217.7) - 0.45 xc + 0.3 yi + DC + 0.45)
  zStk("vn" 3 4 xc yi + DC)
  zR("vn" "met3" xc - 0.3 yi + DC - 0.3 xs + 0.3 yi + DC + 0.3)
  zToPin("vn" "in" yi + DC)
  ; the arrays' inputs: met1 off the stub, up to met3, a track along the gap, then
  ; up (vpi) or down (vni) to the out pin; vpi also on up to XMB's out
  foreach(spec list(list("vpi" 221.31 idf) list("vni" 208.01 'zM))
    let((net ys f) net = nth(0 spec) ys = nth(1 spec) f = nth(2 spec)
      zR(net "met1" 24.4 funcall(f 218.3) 25.6 ys)
      zStk(net 1 3 25.0 funcall(f 218.9))
      zR(net "met3" 24.7 funcall(f 218.6) xb + 0.3 funcall(f 219.2))
      zR(net "met3" xb - 0.3 funcall(f 218.6) xb + 0.3 funcall(f yo + 0.3))
      zR(net "met3" xb - 0.3 funcall(f yo - 0.3) xs + 0.3 funcall(f yo + 0.3))
      zToPin(net "out" funcall(f yo))))
  zR("vpi" "met3" xb - 0.3 yo xb + 0.3 yo + DC + 0.3)
  zR("vpi" "met3" xb - 0.3 yo + DC - 0.3 xs + 0.3 yo + DC + 0.3)
  zToPin("vpi" "out" yo + DC)
  ; the enables. samplep and samplez: a met3 track from the right edge, met2 up
  ; to the en pin. sample: from the core's own met3 line to the N array
  ; (y 175.58 .. 175.98) down to XMN's en.
  xe = 227.5
  unless(zP("en" 0) + 0.5 < xe && xe < zP("en" 2) - 0.5 error("zero: en pin moved: %L" assoc("en" P)))
  zInfo = list(list("samplep" 247.18 0.0) list("samplez" 345.1 DC))
  foreach(spec zInfo
    let((net yp d) net = nth(0 spec) yp = nth(1 spec) d = nth(2 spec)
      unless(abs((yp + dy - 0.34) / 0.68 - round((yp + dy - 0.34) / 0.68)) < 1e-6
        error("zero: %s is not on a met3 track" net))
      zR(net "met3" xe - 0.3 yp - 0.2 W - dx yp + 0.2)
      zR(net "met1" xe - 0.3 e0 + d - 1.5 xe + 0.3 e0 + d + 0.3)
      zV(net "M1M2_C" xe e0 + d - 1.15)
      zR(net "met2" xe - 0.15 yp - 0.2 xe + 0.15 e0 + d - 0.85)
      zV(net "M2M3_C" xe yp)
      zR(net "met3" xe - 0.3 yp - 0.3 xe + 0.3 yp + 0.3)))
  zR("sample" "met1" xe - 0.3 zM(e0 + 0.3) xe + 0.3 zM(e0 - 1.5))
  zV("sample" "M1M2_C" xe zM(e0 - 1.15))
  zR("sample" "met2" xe - 0.15 zM(e0 - 0.85) xe + 0.15 175.98)
  zV("sample" "M2M3_C" xe 175.78)
  ; vdda and vssa of each switch: met1 to the right-hand straps
  foreach(spec list(list(idf 0.0) list('zM 0.0) list(idf DC))
    let((f d y1 y0 x0 x1) f = car(spec) d = cadr(spec)
      y1 = zP("vdd" 3) + d  x0 = smSnap(cadr(vddR) - dx + 0.23)  x1 = smSnap(caddr(vddR) - dx - 0.27)
      zR("vdda" "met1" 230.0 funcall(f y1 - 0.3) 232.0 funcall(f y1 + 2.41))
      zR("vdda" "met1" 230.0 funcall(f y1 + 1.41) x1 funcall(f y1 + 2.41))
      foreach(lay '("met2" "met3") zR("vdda" lay x0 funcall(f y1 + 1.41) x1 funcall(f y1 + 2.41)))
      foreach(xv list(x0 + 0.6 (x0 + x1) / 2.0 x1 - 0.6)
        foreach(vn '("M1M2_C" "M2M3_C" "M3M4_C") zV("vdda" vn smSnap(xv) funcall(f y1 + 1.91))))
      y0 = zP("vss" 1) + d - 7.415  x0 = smSnap(cadr(vssR) - dx + 0.23)  x1 = smSnap(caddr(vssR) - dx - 0.27)
      zR("vssa" "met1" 214.0 funcall(f y0) 216.0 funcall(f zP("vss" 1) + d + 0.3))
      zR("vssa" "met1" 214.0 funcall(f y0) x1 funcall(f y0 + 1.0))
      foreach(lay '("met2" "met3") zR("vssa" lay x0 funcall(f y0) x1 funcall(f y0 + 1.0)))
      foreach(xv list(x0 + 0.6 (x0 + x1) / 2.0 x1 - 0.6)
        foreach(vn '("M1M2_C" "M2M3_C" "M3M4_C") zV("vssa" vn smSnap(xv) funcall(f y0 + 0.5))))))
  ; ---- the booster PMB (pfet_01v8, w bw, l 0.15, gate contact below, well tap above)
  ; at (bx, by): its source strip is x bx - 0.255 .. bx - 0.025, its drain strip
  ; bx + 0.175 .. bx + 0.405 (y by .. by + bw), its gate pad bx - 0.09 .. bx + 0.24
  ; (y by - 0.46 .. by - 0.19), its well tap bx - 0.255 .. bx + 0.405
  ; (y by + bw + 0.35 .. by + bw + 0.62).
  bw = atof(getShellEnvVar("BOOST_W") || "1.0")
  unless(bw == 0.0 || (bw >= 0.42 && bw <= 4.0 && abs(bw / 0.005 - round(bw / 0.005)) < 1e-6) error("booster: BOOST_W %L" bw))
  bx = 209.0  by = 295.6
  ; sar_zb's pin vb7p: met2 at the P array's MSB driver
  when(bw > 0.0 let((tm b) tm = dbFindTermByName(core "vb7p")
    unless(tm && length(tm~>pins) == 1 && car(tm~>pins)~>fig~>layerName == "met2"
      error("booster: sar_zb has no met2 pin vb7p (run sar_zb_core.il)"))
    b = car(tm~>pins)~>fig~>bBox
    byd = smSnap((cadar(b) + cadadr(b)) / 2.0)
    unless(caadr(b) < bx - 5.0 && byd > by + bw + 0.2 && byd < by + bw + 2.5
      error("booster: vb7p %L is not where PMB expects it" b))
    ; gate: met1 down from the pad onto the core's ctlp<7> met3 line (y 293.9 .. 294.3)
    zR("ctlp7" "met1" bx - 0.075 293.8 bx + 0.225 by - 0.2)
    zStk("ctlp7" 1 3 bx + 0.075 294.1)
    ; drain: met2 up from the strip, met3 to the pin
    zV("vb7p" "M1M2_C" bx + 0.29 by + bw / 2.0)
    zR("vb7p" "met2" bx + 0.14 by + bw / 2.0 - 0.2 bx + 0.44 byd + 0.3)
    zV("vb7p" "M2M3_C" bx + 0.29 byd)
    zR("vb7p" "met3" caar(b) + 0.135 byd - 0.3 bx + 0.59 byd + 0.3)
    zV("vb7p" "M2M3_C" caar(b) + 0.45 byd)
    ; source and well: met1 from the strip over the tap, on to the right vref strap
    let((x0 x1) x0 = smSnap(cadr(vrfR) - dx + 0.23)  x1 = smSnap(caddr(vrfR) - dx - 0.27)
      zR("vref" "met1" bx - 0.255 by + bw - 0.1 bx - 0.025 by + bw + 0.62)
      zR("vref" "met1" bx - 0.255 by + bw + 0.35 x1 by + bw + 0.95)
      foreach(lay '("met2" "met3") zR("vref" lay x0 by + bw + 0.35 x1 by + bw + 0.95))
      foreach(xv list(x0 + 0.6 (x0 + x1) / 2.0 x1 - 0.6)
        foreach(vn '("M1M2_C" "M2M3_C" "M3M4_C") zV("vref" vn smSnap(xv) by + bw + 0.65))))))
  plan = reverse(plan)

  ; ---- the three switches
  foreach(spec list(list("XMA" YP "MY") list("XMN" zM(YP) "R180") list("XMB" YC "MY"))
    let((xf) xf = dbConcatTransform(list(X + dx:cadr(spec) + dy caddr(spec) 1.0) G)
      unless(dbCreateInst(cv sw car(spec) car(xf) cadr(xf)) error("cannot place %s" car(spec)))))

  ; ---- the booster's device
  when(bw > 0.0 let((xf)
    xf = dbConcatTransform(list(bx + dx:by + dy "R0" 1.0) G)
    unless(dbCreateParamInstByMasterName(cv "sky130_fd_pr_main" "pfet_01v8" "layout" "PMB" car(xf) cadr(xf) 1
             list(list("l" "string" "0.15u") list("fw" "string" sprintf(nil "%gu" bw)) list("fingers" "float" 1.0)
                  list("connectGates" "string" "Bottom") list("sdMetSwitch" "boolean" t)
                  list("tap" "string" "Detached") list("topTap" "boolean" t)))
      error("cannot place PMB"))))

  ; ---- before anything is drawn: every shape of the plan, grown by its layer's
  ; spacing, may touch or come near only metal of its own net, anywhere in the
  ; hierarchy (the core, its cells, the three switches). A hit at the macro's
  ; own level is allowed only for the supply stacks on the straps' met4.
  sp = '(("met1" 0.14) ("met2" 0.14) ("met3" 0.3) ("met4" 0.3))
  half = '(("M1M2_C" "met1" "met2" 0.16) ("M2M3_C" "met2" "met3" 0.185) ("M3M4_C" "met3" "met4" 0.19))
  allow = '(("vp" ("XMA" "in")) ("vn" ("XMN" "in") ("XMB" "in"))
            ("vpi" ("XCORE" "vp") ("XCORE" "vin") ("XMA" "out") ("XMB" "out"))
            ("vni" ("XCORE" "vn") ("XCORE" "vin") ("XMN" "out"))
            ("samplep" ("XMA" "en")) ("samplez" ("XMB" "en")) ("sample" ("XCORE" "sample") ("XMN" "en"))
            ("ctlp7" ("XCORE" "ctlp<7>") ("PMB" "G_gcb_1"))
            ("vb7p" ("XCORE" "vb7p") ("XCORE" "vbottom<7>") ("PMB" "D_drain_1"))
            ("vref" ("XCORE" "vref") ("PMB" "S_source_0") ("PMB" "B"))
            ("vdda" ("XCORE" "vdda") ("XMA" "vdd") ("XMN" "vdd") ("XMB" "vdd"))
            ("vssa" ("XCORE" "vssa") ("XMA" "vss") ("XMN" "vss") ("XMB" "vss")))
  procedure(zChain(h) if(listp(h) cons(car(h) zChain(car(last(h)))) list(h)))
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
                         lay == "met4" && member(net '("vdda" "vssa" "vref"))
                         dbobjectp(top) && member(list(top~>name nn) cdr(assoc(net allow))))
                  bad = cons(sprintf(nil "%s %s %L: %s %L in %L" net lay bx
                                     car(last(ch))~>objType nn mapcar(lambda((o) if(dbobjectp(o) o~>name || o~>objType o)) ch)) bad))))))))
    when(bad error("zero: the plan touches other metal; nothing was drawn:\n  %s" buildString(bad "\n  "))))
  ; ---- draw
  foreach(e plan
    if(cadr(e) == "rect"
      smRect(caddr(e) nth(3 e) + dx nth(4 e) + dy nth(5 e) + dx nth(6 e) + dy)
      smVia(caddr(e) nth(3 e) + dx nth(4 e) + dy)))
  ; ---- the pins: vp and vn on the left edge where sar_macro_hv has them, the
  ; two new enables on the right edge
  foreach(spec append(list(list("vp" smBox(0.0 221.01 + dy 0.6 222.61 + dy)) list("vn" smBox(0.0 206.71 + dy 0.6 208.31 + dy)))
                      mapcar(lambda((z) list(car(z) smBox(W - 0.6 cadr(z) + dy - 0.2 W cadr(z) + dy + 0.2))) zInfo))
    let((net fig)
      net = dbMakeNet(cv car(spec))
      when(net~>term error("zero: %s is a terminal already" car(spec)))
      dbCreateTerm(net car(spec) "input")
      fig = dbCreateRect(cv list("met3" "pin") cadr(spec))
      dbCreatePin(net fig car(spec))
      dbCreateLabel(cv list("met3" "pin") centerBox(cadr(spec)) car(spec) "centerCenter" "R0" "roman" 0.2)))
  ; fill blocks over the three switches (met5 is left open: nothing of the zero
  ; is on met5, and the LEF's met5 obstruction stays as sar_macro_hv's)
  let((b layers) b = sw~>bBox
    layers = list(list("diff" "fill_block") list("poly" "fill_block") list("li1" "fill_block") list("met1" "fill_block")
                  list("met2" "fill_block") list("met3" "fill_block") list("met4" "fill_block"))
    when(oldBlocks
      layers = append(layers list(list("cfom" "waffleDrop") list("cmm1" "waffleDrop") list("cmm2" "waffleDrop")
                                  list("cmm3" "waffleDrop") list("cmm4" "waffleDrop"))))
    foreach(yy list(list(YP + cadar(b) - 1.0 YP + cadadr(b) + 1.0) list(zM(YP + cadadr(b) + 1.0) zM(YP + cadar(b) - 1.0))
                    list(YC + cadar(b) - 1.0 YC + cadadr(b) + 1.0))
      foreach(lp layers
        dbCreateRect(cv lp smBox(X - caadr(b) - 1.0 + dx car(yy) + dy X - caar(b) + 1.0 + dx cadr(yy) + dy)))))
  let((layers)
    layers = list(list("diff" "fill_block") list("poly" "fill_block") list("li1" "fill_block") list("met1" "fill_block")
                  list("met2" "fill_block") list("met3" "fill_block") list("met4" "fill_block"))
    when(oldBlocks
      layers = append(layers list(list("cfom" "waffleDrop") list("cmm1" "waffleDrop") list("cmm2" "waffleDrop")
                                  list("cmm3" "waffleDrop") list("cmm4" "waffleDrop"))))
    when(bw > 0.0 foreach(lp layers
      dbCreateRect(cv lp smBox(bx - 1.5 + dx 293.0 + dy bx + 2.0 + dx by + bw + 1.5 + dy)))))
  zInfo = append(zInfo list(bw))
  if(bw > 0.0
    printf("SARMACRO booster: PMB pfet_01v8 %g/0.15 at (%g, %g) (core frame), gate on ctlp<7>, drain on vb7p (y %g)\n" bw bx by byd)
    printf("SARMACRO booster: none (BOOST_W 0)\n"))
  printf("SARMACRO zero: XMA MY at (%g, %g), XMN R180 at (%g, %g), XMB MY at (%g, %g) (core frame); %d shapes and vias, %d boxes checked; samplep pin at y %g, samplez pin at y %g\n"
         X YP X zM(YP) X YC length(plan) zk cadr(car(zInfo)) + dy cadr(cadr(zInfo)) + dy)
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
when(getShellEnvVar("MACRO_GUARD") == "1" sarGuardStrips())
printf("SARMACRO %s: %d shapes, bbox %L, prBoundary %L\n" name length(cv~>shapes) cv~>bBox cv~>prBoundary~>bBox)
dbSave(cv) dbClose(cv)

; ------------------------------------------------------------- schematic --
let((conns pins y)
  ; the core's vp and vn (its arrays' inputs) are the nets vpi and vni of the macro
  conns = mapcar(lambda((t0) list(t0~>name cond((t0~>name == "vp" "vpi") (t0~>name == "vn" "vni") (t t0~>name))))
                 dbOpenCellViewByType(lib "sar_zb" "symbol" nil "r")~>terminals)
  y = 3.0
  pins = mapcar(lambda((t0) y = y - 0.25 list(t0~>name t0~>direction -4.0 y))
                setof(t0 sch~>terminals t0~>name != "vb7p"))
  foreach(nm '("samplep" "samplez") y = y - 0.25 pins = append(pins list(list(nm "input" -4.0 y))))
  m1SymDropStale(lib name mapcar('car pins))
  m1SchBuild(lib name
    append(list(list("XCORE" lib "sar_zb" 0.0 0.0 conns))
      append(
           ; the booster on the P array's MSB bottom plate
           let((bw) bw = caddr(zInfo)
             when(bw > 0.0
               list(list("PMB" "sky130_fd_pr_main" "pfet_01v8" 26.0 -6.0
                         ; stubs outward from the side each pin is on (PMB's four pins are on three nets)
                         list(list("D" "vb7p") list("G" "ctlp<7>") list("S" "vref") list("B" "vref"))
                         list(list("l" "string" "150n") list("fw" "string" sprintf(nil "%gu" bw))
                              list("fingers" "string" "1") list("w" "string" sprintf(nil "%gu" bw)) list("m" "string" "1")
                              list("as" "string" sprintf(nil "%gf" bw * 265.0)) list("ad" "string" sprintf(nil "%gf" bw * 265.0))
                              list("ps" "string" sprintf(nil "%gu" 2.0 * (bw + 0.265)))
                              list("pd" "string" sprintf(nil "%gu" 2.0 * (bw + 0.265))))))))
        append(
           list(
                ; the zero: three of the team's switches in series with the inputs
                list("XMA" lib "bootstrap_sw" 20.0 8.0
                     list(list("en" "samplep") list("in" "vp") list("out" "vpi") list("vdd" "vdda") list("vss" "vssa")))
                list("XMN" lib "bootstrap_sw" 20.0 0.0
                     list(list("en" "sample") list("in" "vn") list("out" "vni") list("vdd" "vdda") list("vss" "vssa")))
                list("XMB" lib "bootstrap_sw" 20.0 16.0
                     list(list("en" "samplez") list("in" "vn") list("out" "vpi") list("vdd" "vdda") list("vss" "vssa"))))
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
             reverse(decaps)))))
    pins))
dbClose(core)
)
exit()
