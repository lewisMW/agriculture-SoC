; sar_zg2_core.il -- two cells of OUR own for the macro sar_macro_zg2:
;
;   sar_adc/cdac_8b_k  a copy of the analog team's capacitor-array cell cdac_8b
;                      (layout_hv, schematic, symbol) with devices ADDED in the
;                      empty column between the capacitor array and its row of
;                      bit drivers; the team's devices and wires are kept as
;                      they are, no pin is added or moved:
;                        - helper drivers for the top bits (ZG2_HELP): per bit
;                          an nfet_01v8 and a pfet_01v8 pcell (the pfet at
;                          L 0.18 um: ZG2_PL) in parallel with
;                          the bit's own minimum inverter: gate on the bit's
;                          control line ctl<b>, drain on its bottom-plate line
;                          vbottom<b>, source and body on vssa / vref;
;                        - a block of substrate tie (p-tap) on the cell's own
;                          vssa (ZG2_TAPS, default on): the antenna item of the
;                          termination driver XI9 (see below).
;   sar_adc/sar_zg2    a copy of sar_zg (sar_zg_core.il; layout, schematic,
;                      symbol) whose two arrays I0 / I1 are cdac_8b_k and
;                      whose comparator I2 is comparator_bin (the binary trim,
;                      another builder's copy of the team's comparator: the
;                      same terminals, the same place; ZG2_CMP).
;
; Why the helpers. The eight bit drivers of the team's array are equal minimum
; inverters (nfet 0.42 / pfet 0.55 um, L 0.15). At the start of every sampling
; after a code under 128 the MSB (128 units, half the array) must move against
; the seven lower bits through ONE such inverter: the plates jump (the kick,
; ASIC_ours/macros/sar_macro/README.md) and the MSB's bottom plate goes below
; ground (substrate) or above vref; with a lift the held MSB plate is dragged
; below ground at every sampling start. Bits 7, 6 and 5 must be scaled together
; (scaling bit 7 alone moves the excursion to bits 6 and 5 at the first trial):
; the choice and its proof are in the macro's README.
;
; Why the taps. The gate of the array's termination driver XI9 (input ctl_dum)
; is tied by the core to the cell's vssa met2 (the drivers' source bus and the
; capacitor array's ground), which joins the rest of vssa only at met4: the
; antenna ratio of that gate is 35,971 at met2 / 34,369 at met3 against a limit
; of 2200 + 400 x 5.761 um2 of diffusion = 4504. A p-tap of 180 um2 on that same
; net (joined at met2) raises the limit to 2200 + 400 x 185.8 = 76,500 (ZG2_TAPS).
; The tie is electrically neutral: the net is vssa, the substrate is vssa.
;
; Geometry (cell frame of cdac_8b): the column x 163.1 .. 168.4 (A, left of the
; vdda rail) and x 169.55 .. 172.7 (B, between the vdda and the vref rails) is
; empty on every layer from 0 to 140 um except the met2 bottom-plate lines that
; cross it (checked again here before drawing). Per helped bit b:
;   column B: the pfet, its top tap (n-tap, vref) and source strips joined to
;             the vref rail in met1; column A: the nfet, its top tap (p-tap)
;             and sources joined in met1 to a vssa strap (x 167.85 .. 168.3)
;             that meets the cell's vssa met2 at y 140.3;
;   drains: an M1M2 via on every drain strip, a met2 bar across them and a
;           met2 riser down onto the bit's met2 bottom-plate line;
;   gates:  the pcell's gate bar (met1, below the device) carried left, a via,
;           a met2 riser up to a met2 jumper above the devices that runs right
;           to an M1M2 via on the bit's ctl met1 line at x 176.6.
; The antenna tap: x 163.6 .. 166.6, y 3 .. 63, met1 over it down to the cell's
; vssa met2 line at y 0.76 .. 1.76, with M1M2 vias.
; Every new shape, grown by its layer's spacing, is checked against everything
; in the cell (through the hierarchy) before drawing: it may touch only
; top-level metal of its own net; the script stops naming the conflict.
;
;   ZG2_HELP="7:n:3:0.98,7:p:4:2.58,..."  per helped bit and type: fingers and
;             finger width (um). Default (the balanced set of the macro's README):
;             bit 7 n 3 x 0.98 + p 4 x 2.58, bit 6 n 3 x 0.42 + p 4 x 1.205, bit 5
;             n 1 x 0.42 + p 3 x 0.69: with the team's own inverter (n 0.42, p 0.55)
;             8 / 16, 4 / 8 and 2 / 4 inverter units (the pfets at L 0.18 and 1.25
;             times the width of the L 0.15 set 4 x 2.065 / 4 x 0.965 / 3 x 0.55,
;             which drives the same and leaks 13 times less from vref when hot).
;             "none": no helpers.
;   ZG2_TAPS=0  leaves the antenna tap out.
;   ZG2_CMP=<cell>  the core's comparator I2 (layout and schematic): default comparator_bin
;             (the comparator with 32 distinct trim levels, hd/macro-trim); "none" keeps
;             the team's comparator.
;   ZG2_ARR / ZG2_CORE  override the two cell names (scratch runs).
;   ZG2_PMODEL=pfet_01v8_hvt  the helper pfets' device (layout pcell and schematic
;             symbol, same pcell family and finger pitch at L 0.15): default pfet_01v8.
;   ZG2_PL=<um>  the helper pfets' gate length (finger pitch L + 0.28): default 0.18.
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after
; sar_zg_core.il:
;   MACRO_DIR=<this dir> virtuoso -nograph -replay sar_zg2_core.il -log sar_zg2_core.log
; It overwrites both cells each time.

load(strcat(getShellEnvVar("MACRO_DIR") "/schgen.il"))

let((lib arrName coreName cmpName help taps pModel pL cv tf plan insts bits nets colA colB xP xN ySt sp)
lib = "sar_adc"
arrName = getShellEnvVar("ZG2_ARR") || "cdac_8b_k"
coreName = getShellEnvVar("ZG2_CORE") || "sar_zg2"
cmpName = getShellEnvVar("ZG2_CMP") || "comparator_bin"
when(cmpName == "none" cmpName = nil)
taps = getShellEnvVar("ZG2_TAPS") != "0"
pModel = getShellEnvVar("ZG2_PMODEL") || "pfet_01v8"
pL = atof(getShellEnvVar("ZG2_PL") || "0.18")
unless(pL >= 0.15 && pL <= 0.5 && abs(pL / 0.005 - round(pL / 0.005)) < 1e-6 error("ZG2_PL: 0.15 .. 0.5 um on the 5 nm grid, not %L" pL))
procedure(zgL(ty) if(ty == "p" pL 0.15))
unless(member(pModel '("pfet_01v8" "pfet_01v8_hvt")) error("ZG2_PMODEL: pfet_01v8 or pfet_01v8_hvt, not %s" pModel))
procedure(zkSnap(v) round(v / 0.005) * 0.005)
procedure(zkCopy(src dst view)
  let((s d) s = dbOpenCellViewByType(lib src view nil "r")
    unless(s error("no %s/%s/%s" lib src view))
    d = dbCopyCellView(s lib dst view nil nil t)
    unless(d error("cannot copy %s/%s to %s" src view dst))
    dbClose(s) d))

; ---- the helpers: (bit type fingers fw)
help = nil
let((spec) spec = getShellEnvVar("ZG2_HELP") || "7:n:3:0.98,7:p:4:2.58,6:n:3:0.42,6:p:4:1.205,5:n:1:0.42,5:p:3:0.69"
  unless(spec == "none"
    foreach(f parseString(spec ",")
      let((p) p = parseString(f ":")
        unless(length(p) == 4 && member(car(p) '("7" "6" "5")) && member(cadr(p) '("n" "p"))
          error("ZG2_HELP: bad item %s" f))
        help = cons(list(atoi(car(p)) cadr(p) atoi(caddr(p)) atof(cadddr(p))) help)))))
help = reverse(help)
foreach(h help
  unless(caddr(h) >= 1 && cadddr(h) >= 0.42 && cadddr(h) <= 3.0 && abs(cadddr(h) / 0.005 - round(cadddr(h) / 0.005)) < 1e-6
    error("ZG2_HELP: fingers >= 1, fw 0.42 .. 3.0 on the 5 nm grid: %L" h))
  when(cadr(h) == "p" && caddr(h) > 4 error("ZG2_HELP: at most 4 pfet fingers fit column B: %L" h))
  when(cadr(h) == "n" && caddr(h) > 7 error("ZG2_HELP: at most 7 nfet fingers fit column A: %L" h)))
printf("ZG2 helpers %L (pfets %s L %g), antenna tap %L, array %s, core %s, comparator %L\n" help pModel pL taps arrName coreName cmpName)

; ---------------------------------------------------------- array layout --
cv = zkCopy("cdac_8b" arrName "layout_hv")
tf = techGetTechFile(cv)
colA = list(163.1 168.4)  colB = list(169.55 172.7)
xP = 170.55  xN = 164.3          ; pcell origins (the first gate's left edge) in columns B and A
; the cell as expected: rails, lines, the empty columns
let((r)
  procedure(zkOne(net lay box)
    let((s) s = setof(x cv~>shapes x~>layerName == lay && x~>purpose == "drawing" && x~>net && x~>net~>name == net &&
                      abs(caar(x~>bBox) - caar(box)) < 1e-4 && abs(cadar(x~>bBox) - cadar(box)) < 1e-4 &&
                      abs(caadr(x~>bBox) - caadr(box)) < 1e-4 && abs(cadadr(x~>bBox) - cadadr(box)) < 1e-4)
      unless(length(s) == 1 error("%s: expected one %s shape of %s at %L, found %d" arrName lay net box length(s)))
      car(s)))
  zkOne("vref" "met1" list(172.765:0.0 173.765:133.99))
  zkOne("vdda" "met1" list(168.48:0.0 169.48:160.125))
  zkOne("vssa" "met2" list(0.0:0.76 178.635:1.76))
  zkOne("vssa" "met2" list(162.305:139.795 178.635:140.795))
  bits = list(list(7 list(162.6:122.785 175.915:123.085) list(175.685:126.145 180.19:126.295))
              list(6 list(162.6:114.01 175.885:114.31) list(175.685:117.345 180.19:117.495))
              list(5 list(162.605:105.205 175.915:105.505) list(175.685:108.545 180.19:108.695)))
  foreach(b bits
    zkOne(sprintf(nil "vbottom<%d>" car(b)) "met2" cadr(b))
    zkOne(sprintf(nil "ctl<%d>" car(b)) "met1" caddr(b)))
  foreach(col list(colA colB)
    foreach(lay '("nwell" "diff" "tap" "poly" "li1" "met1" "licon1" "mcon" "npc" "nsdm" "psdm")
      r = dbGetTrueOverlaps(cv list(car(col):0.0 cadr(col):140.0) list(lay "drawing") 32)
      when(r error("%s: column x %L is not empty: %d %s shape(s)" arrName col length(r) lay)))))

; ---- the plan: (net layer x0 y0 x1 y1) rects, (net "via" name x y) vias, (net "pcell" ...) devices
plan = nil  insts = nil
procedure(zR(net lay x0 y0 x1 y1)
  plan = cons(list(net lay zkSnap(min(x0 x1)) zkSnap(min(y0 y1)) zkSnap(max(x0 x1)) zkSnap(max(y0 y1))) plan))
procedure(zV(net name x y) plan = cons(list(net "via" name zkSnap(x) zkSnap(y)) plan))
procedure(zCuts(net lay x0 y0 x1 y1 cut px py enc)
  let((nx ny ox oy)
    nx = floor((x1 - x0 - 2.0 * enc - cut) / px + 1e-6) + 1
    ny = floor((y1 - y0 - 2.0 * enc - cut) / py + 1e-6) + 1
    ox = zkSnap(x0 + (x1 - x0 - (nx - 1) * px - cut) / 2.0)
    oy = zkSnap(y0 + (y1 - y0 - (ny - 1) * py - cut) / 2.0)
    for(i 0 nx - 1 for(j 0 ny - 1
      zR(net lay ox + i * px oy + j * py ox + i * px + cut oy + j * py + cut)))
    nx * ny))
ySt = nil                         ; the lowest nfet tap row: where the vssa strap starts
foreach(b bits
  let((bit line ctl yl0 yl1 yc y0 fwmax yj hs xgs)
    bit = car(b) line = cadr(b) ctl = caddr(b)
    yl0 = cadar(line) yl1 = cadadr(line) yc = (cadar(ctl) + cadadr(ctl)) / 2.0
    hs = setof(h help car(h) == bit)
    when(hs
      y0 = zkSnap(yl1 + 0.75)
      fwmax = 0.0 foreach(h hs fwmax = max(fwmax cadddr(h)))
      yj = zkSnap(y0 + fwmax + 0.95)
      xgs = nil
      foreach(h hs
        let((ty f fw x0 net vnet xs xd xg ym tapy)
          ty = cadr(h) f = caddr(h) fw = cadddr(h)
          x0 = if(ty == "p" xP xN)
          net = sprintf(nil "vbottom<%d>" bit)
          vnet = if(ty == "p" "vref" "vssa")
          ; strips: k = 0 .. f, centre x0 - 0.14 + (L + 0.28) k; even = source, odd = drain
          xd = nil xs = nil
          for(k 0 f if(oddp(k) xd = cons(x0 - 0.14 + (zgL(ty) + 0.28) * k xd) xs = cons(x0 - 0.14 + (zgL(ty) + 0.28) * k xs)))
          xd = reverse(xd) xs = reverse(xs)
          insts = cons(list(ty bit f fw x0 y0 net sprintf(nil "ctl<%d>" bit) vnet) insts)
          ; drains: a via on every strip at mid-height, a met2 bar, a met2 riser down onto the line
          ym = zkSnap(y0 + fw / 2.0)
          foreach(x xd zV(net "M1M2_C" x ym))
          zR(net "met2" car(xd) - 0.13 ym - 0.16 car(last(xd)) + 0.13 ym + 0.16)
          zR(net "met2" car(xd) - 0.15 yl0 car(xd) + 0.15 ym + 0.16)
          ; sources: each strip up into the top tap row (met1 y0 + fw + 0.35 .. + 0.62), the row on to the supply
          tapy = y0 + fw
          foreach(x xs zR(vnet "met1" x - 0.115 tapy - 0.01 x + 0.115 tapy + 0.62))
          if(ty == "p"
            then zR("vref" "met1" x0 - 0.255 tapy + 0.35 172.8 tapy + 0.62)
            else zR("vssa" "met1" x0 - 0.255 tapy + 0.35 168.3 tapy + 0.62)
                 ySt = if(ySt min(ySt tapy + 0.35) tapy + 0.35))
          ; gate: the pcell's met1 bar (x0 .. last gate, y0 - 0.46 .. y0 - 0.19) carried left to a via, met2 riser up
          xg = x0 - 0.75
          zR(sprintf(nil "ctl<%d>" bit) "met1" xg - 0.13 y0 - 0.46 x0 + 0.05 y0 - 0.19)
          zV(sprintf(nil "ctl<%d>" bit) "M1M2_C" xg y0 - 0.325)
          zR(sprintf(nil "ctl<%d>" bit) "met2" xg - 0.15 y0 - 0.485 xg + 0.15 yj + 0.15)
          xgs = cons(xg xgs)))
      ; the jumper above the devices, to a via on the ctl line at x 176.6
      zR(sprintf(nil "ctl<%d>" bit) "met2" apply('min xgs) - 0.15 yj - 0.15 176.75 yj + 0.15)
      zV(sprintf(nil "ctl<%d>" bit) "M1M2_C" 176.6 yc)
      zR(sprintf(nil "ctl<%d>" bit) "met2" 176.45 min(yc yj) - 0.16 176.75 max(yc yj) + 0.16)
      printf("ZG2 bit %d: devices at y %g (line %g .. %g), jumper y %g, ctl via (176.6, %g)\n" bit y0 yl0 yl1 yj yc))))
; the vssa strap of the nfets: met1 x 167.85 .. 168.3 from the lowest tap row up to a via on the cell's vssa met2 at y 140.3
when(ySt
  zR("vssa" "met1" 167.85 ySt 168.3 140.62)
  zV("vssa" "M1M2_C" 168.075 140.295))
; the antenna tap on vssa
when(taps
  zR("vssa" "tap" 163.6 3.0 166.6 63.0)
  zR("vssa" "psdm" 163.475 2.875 166.725 63.125)
  zR("vssa" "li1" 163.6 3.0 166.6 63.0)
  zCuts("vssa" "licon1" 163.6 3.0 166.6 63.0 0.17 0.6 1.2 0.12)
  zR("vssa" "met1" 163.6 0.86 166.6 63.0)
  zCuts("vssa" "mcon" 163.6 3.0 166.6 63.0 0.17 0.6 1.2 0.12)
  for(i 0 4 zV("vssa" "M1M2_C" 163.9 + 0.6 * i 1.26)))
plan = reverse(plan)

; ---- before anything is drawn: every planned shape, grown by its layer's spacing, may touch only TOP-LEVEL metal
; of its own net; a planned device's box, grown by 0.3, nothing on the device layers
sp = '(("met1" 0.14) ("met2" 0.14) ("li1" 0.17) ("tap" 0.27) ("psdm" 0.13) ("licon1" 0.17) ("mcon" 0.19))
let((bad lays)
  bad = 0
  procedure(zHits(box lay)
    dbGetTrueOverlaps(cv box list(lay "drawing") 32))
  foreach(p plan
    let((net lay box g hits)
      net = car(p)
      if(cadr(p) == "via"
        then lay = list("met1" "met2") box = list(cadddr(p) - 0.13:nth(4 p) - 0.16 cadddr(p) + 0.13:nth(4 p) + 0.16)
        else lay = list(cadr(p)) box = list(caddr(p):cadddr(p) nth(4 p):nth(5 p)))
      foreach(l lay
        g = or(cadr(assoc(l sp)) 0.14)
        hits = zHits(list(caar(box) - g:cadar(box) - g caadr(box) + g:cadadr(box) + g) l)
        foreach(h hits
          unless(dbobjectp(h) && h~>net && h~>net~>name == net
            bad = bad + 1
            printf("ZG2 CONFLICT: planned %s %L of %s meets %L\n" l box net
                   if(dbobjectp(h) list(h~>layerName h~>net && h~>net~>name h~>bBox) h)))))))
  lays = '("nwell" "diff" "tap" "poly" "li1" "met1" "licon1" "mcon" "npc" "nsdm" "psdm")
  foreach(d insts
    let((x0 y0 f fw w wm)
      x0 = nth(4 d) y0 = nth(5 d) f = nth(2 d) fw = nth(3 d)
      w = list(x0 - 0.445 - 0.3:y0 - 0.51 - 0.3 x0 + (zgL(nth(0 d)) + 0.28) * (f - 1) + zgL(nth(0 d)) + 0.445 + 0.3:y0 + fw + 0.81 + 0.3)
      ; the pcell's contacts and metal end at its last source/drain strip (centre x0 - 0.14 + (L + 0.28) f, 0.23 wide):
      ; for those layers the box ends 0.3 beyond it (the well and implants reach 0.445 beyond the last gate)
      wm = list(car(w) x0 - 0.14 + (zgL(nth(0 d)) + 0.28) * f + 0.115 + 0.3:cadadr(w))
      foreach(l lays
        let((hits) hits = zHits(if(member(l '("li1" "met1" "licon1" "mcon")) wm w) l)
          when(hits bad = bad + 1 printf("ZG2 CONFLICT: device %L: %s in its box %L: %L\n" d l w
                                         mapcar(lambda((h) if(dbobjectp(h) h~>bBox h)) hits)))))))
  unless(bad == 0 error("%s: %d conflict(s): nothing drawn" arrName bad))
  printf("ZG2 checked: %d planned shapes and vias, %d devices: no conflict\n" length(plan) length(insts)))

; ---- draw
nets = nil
procedure(zkNet(n) let((x) x = dbFindNetByName(cv n) unless(x x = dbMakeNet(cv n)) x))
foreach(p plan
  let((fig)
    if(cadr(p) == "via"
      then fig = dbCreateVia(cv techFindViaDefByName(tf caddr(p)) cadddr(p):nth(4 p) "R0" nil)
      else fig = dbCreateRect(cv list(cadr(p) "drawing") list(caddr(p):cadddr(p) nth(4 p):nth(5 p))))
    unless(fig error("cannot draw %L" p))
    unless(member(cadr(p) '("psdm" "tap" "licon1" "mcon")) dbAddFigToNet(fig zkNet(car(p))))))
foreach(d insts
  let((ty bit f fw x0 y0 i nm)
    ty = nth(0 d) bit = nth(1 d) f = nth(2 d) fw = nth(3 d) x0 = nth(4 d) y0 = nth(5 d)
    nm = sprintf(nil "H%d%s" bit upperCase(ty))
    i = dbCreateParamInstByMasterName(cv "sky130_fd_pr_main" if(ty == "p" pModel "nfet_01v8") "layout" nm x0:y0 "R0" 1
          list(list("l" "string" sprintf(nil "%gu" zgL(ty))) list("fw" "string" sprintf(nil "%gu" fw)) list("fingers" "float" float(f))
               list("w" "string" sprintf(nil "%gu" f * fw))
               list("connectGates" "string" "Bottom") list("sdMetSwitch" "boolean" t)
               list("tap" "string" "Detached") list("topTap" "boolean" t)))
    unless(i error("cannot place %s" nm))
    foreach(tc list(list("D" nth(6 d)) list("G" nth(7 d)) list("S" nth(8 d)) list("B" nth(8 d)))
      let((tm) tm = dbFindTermByName(i~>master car(tc))
        when(tm dbCreateInstTerm(zkNet(cadr(tc)) i tm))))
    printf("ZG2 device %s: %s %d x %g um (W %g) at (%g, %g), D %s G %s S/B %s, box %L\n" nm
           if(ty == "p" pModel "nfet_01v8") f fw f * fw x0 y0 nth(6 d) nth(7 d) nth(8 d) i~>bBox)))
printf("ZG2 %s/layout_hv: %d shapes, %d instances, bBox %L\n" arrName length(cv~>shapes) length(cv~>instances) cv~>bBox)
dbSave(cv) dbClose(cv)

; ------------------------------------------------- array schematic, symbol --
cv = zkCopy("cdac_8b" arrName "schematic")
let((x y)
  x = caadr(cv~>bBox) + 3.0  y = cadar(cv~>bBox) - 3.0
  foreach(d reverse(insts)
    let((ty bit f fw nm master i)
      ty = nth(0 d) bit = nth(1 d) f = nth(2 d) fw = nth(3 d)
      nm = sprintf(nil "H%d%s" bit upperCase(ty))
      master = dbOpenCellViewByType("sky130_fd_pr_main" if(ty == "p" pModel "nfet_01v8") "symbol" nil "r")
      i = dbCreateInst(cv master nm x:y "R0")
      unless(i error("cannot place %s in the schematic" nm))
      ; parameters as the pcell's callbacks set them (per finger: fw x 0.265 um2, 2 (fw + 0.265) um)
      foreach(pr list(list("l" "string" sprintf(nil "%dn" round(zgL(ty) * 1000.0))) list("fw" "string" sprintf(nil "%gu" fw)) list("w" "string" sprintf(nil "%gu" f * fw))
                      list("fingers" "string" sprintf(nil "%d" f)) list("m" "string" "1")
                      list("as" "string" sprintf(nil "%gf" fw * 265.0)) list("ad" "string" sprintf(nil "%gf" fw * 265.0))
                      list("ps" "string" sprintf(nil "%gu" 2.0 * (fw + 0.265))) list("pd" "string" sprintf(nil "%gu" 2.0 * (fw + 0.265))))
        unless(dbCreateProp(i nth(0 pr) nth(1 pr) nth(2 pr)) error("%s: cannot set %s" nm nth(0 pr))))
      foreach(tc list(list("D" nth(6 d)) list("G" nth(7 d)) list("S" nth(8 d)) list("B" nth(8 d)))
        let((tm xy) tm = dbFindTermByName(master car(tc))
          unless(tm error("%s: no terminal %s" nm car(tc)))
          xy = dbTransformPoint(centerBox(car(tm~>pins)~>fig~>bBox) i~>transform)
          ; stubs away from the symbol (its body pin B sits between S and D: a guessed direction would cross one)
          m1Stub(cv xy cond((car(tc) == "G" "left") (car(tc) == "B" "right")
                            (cadr(xy) > cadr(dbTransformPoint(0.0:0.0 i~>transform)) "up") (t "down")) cadr(tc))))
      x = x + 3.0)))
let((res) res = schCheck(cv)
  printf("ZG2 %s schematic: schCheck=%L, %d instances\n" arrName res length(cv~>instances))
  when(car(res) > 0 foreach(m cv~>markers printf("ZG2 marker: %s\n" m~>msg)) error("%s schematic: errors" arrName)))
dbSave(cv) dbClose(cv)
cv = zkCopy("cdac_8b" arrName "symbol") dbSave(cv) dbClose(cv)

; ------------------------------------------------------------------ core --
foreach(v '("layout" "schematic" "symbol")
  cv = zkCopy("sar_zg" coreName v)
  unless(v == "symbol"
    foreach(rp append(list(list("I0" "cdac_8b" arrName if(v == "layout" "layout_hv" "symbol"))
                           list("I1" "cdac_8b" arrName if(v == "layout" "layout_hv" "symbol")))
                      when(cmpName list(list("I2" "comparator" cmpName if(v == "layout" "layout" "symbol")))))
      let((old conn xy orient master new)
        old = setof(i cv~>instances i~>name == car(rp) && i~>cellName == cadr(rp))
        unless(length(old) == 1 error("%s/%s: no instance %s of %s" coreName v car(rp) cadr(rp)))
        old = car(old)
        conn = mapcar(lambda((it) list(it~>name it~>net && it~>net~>name)) old~>instTerms)
        xy = old~>xy orient = old~>orient
        master = dbOpenCellViewByType(lib caddr(rp) cadddr(rp) nil "r")
        unless(master error("no %s/%s/%s" lib caddr(rp) cadddr(rp)))
        unless(equal(sort(copy(master~>terminals~>name) 'alphalessp)
                     sort(copy(old~>master~>terminals~>name) 'alphalessp))
          error("%s/%s and %s have different terminals" lib caddr(rp) cadr(rp)))
        dbDeleteObject(old)
        new = dbCreateInst(cv master car(rp) xy orient)
        unless(new error("%s/%s: cannot place %s" coreName v caddr(rp)))
        when(v == "layout"
          foreach(c conn when(cadr(c)
            dbCreateInstTerm(dbFindNetByName(cv cadr(c)) new dbFindTermByName(master car(c))))))
        printf("ZG2 %s/%s: %s is %s/%s at %L %s (%d connections)\n" coreName v car(rp) caddr(rp) cadddr(rp) xy orient length(conn)))))
  when(v == "schematic"
    let((res) res = schCheck(cv)
      printf("ZG2 %s schematic: schCheck=%L\n" coreName res)
      when(car(res) > 0 foreach(m cv~>markers printf("ZG2 marker: %s\n" m~>msg)) error("%s schematic: errors" coreName))))
  dbSave(cv) dbClose(cv))
printf("ZG2 done\n")
)
exit()
