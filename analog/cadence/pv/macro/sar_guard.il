; =====================================================================
; sar_guard.il -- substrate tie strips for our macros with the on-chip zero.
; Loaded by sar_macro_z.il and sar_macro_zb.il; with MACRO_GUARD=1 they call
; sarGuardStrips() at the end of the layout and name the cell with an "s":
; sar_macro_zs(_r), sar_macro_zbs(_r).
;
; The macro's circuit band has body taps on vssa above and below it (the
; decoupling rows), and nothing left and right of it: the margins outside the
; two outer vssa straps hold no shape below met3. sarGuardStrips() draws one
; bar of substrate tie in each margin, over the macro's full height:
;   tap + psdm (p-tap in the substrate), licon1, li1, mcon, met1,
; and joins each bar in met1 to the vssa strap stacks that the decoupling
; rows already have (met1 .. met4), at the top and at the bottom. With the
; rows' own taps this closes a ring of ties on the macro's ground round the
; band. No device, nothing on met2 or above, no pin: schematic, CDL and LEF
; are the parent's.
;
; Uses the generator's own names by dynamic scope: cv, straps, W, H, G, smRect,
; smBox, smSnap. All coordinates in the unmirrored frame.
; GUARD_NEG=1 (a negative control for LVS): the lower left joint is drawn one
; strap too far, onto the vdda strap's stack with cuts, which shorts vdda to
; vssa. (G, the variant's placement transform, is its own inverse: identity,
; or a mirror about the macro's width.)
; =====================================================================
; cuts of `cut` um on a grid of px by py, centred in the box, `enc` from its edges; returns how many
procedure( sarGuardCuts(lay x0 y0 x1 y1 cut px py enc)
  let((nx ny ox oy)
    nx = floor((x1 - x0 - 2.0 * enc - cut) / px + 1e-6) + 1
    ny = floor((y1 - y0 - 2.0 * enc - cut) / py + 1e-6) + 1
    ox = smSnap(x0 + (x1 - x0 - (nx - 1) * px - cut) / 2.0)
    oy = smSnap(y0 + (y1 - y0 - (ny - 1) * py - cut) / 2.0)
    for(i 0 nx - 1
      for(j 0 ny - 1
        smRect(lay ox + i * px oy + j * py ox + i * px + cut oy + j * py + cut)))
    nx * ny))

procedure( sarGuardStrips()
  let((vss vdd vssL vssR vddL bars gw gm yb yt stacks n neg)
    gw = 3.0                      ; width of a bar (met1 not above 3 um: no wide-metal spacing)
    gm = 2.0                      ; from the outline to the bar
    yb = 1.0  yt = smSnap(H - 1.0)
    neg = getShellEnvVar("GUARD_NEG") == "1"
    vss = sort(setof(s straps car(s) == "vssa") lambda((a b) cadr(a) < cadr(b)))
    vdd = sort(setof(s straps car(s) == "vdda") lambda((a b) cadr(a) < cadr(b)))
    vssL = car(vss)  vssR = car(last(vss))  vddL = car(vdd)
    unless(length(vss) == 2 && cadr(vssL) > gm + gw + 1.0 && W - caddr(vssR) > gm + gw + 1.0 && caddr(vssL) < cadr(vddL)
      error("guard: unexpected supply straps %L" straps))
    bars = list(list(gm gm + gw vssL) list(smSnap(W - gm - gw) smSnap(W - gm) vssR))
    ; the margins must hold nothing below met1, from 0.5 um inside the outline to the strap
    ; (met1 may cross: latch_out leaves the macro on met1; the bars' met1 and mcon step over it)
    foreach(m list(list(0.5 cadr(vssL) - 0.3) list(caddr(vssR) + 0.3 W - 0.5))
      foreach(lay '("nwell" "diff" "tap" "poly" "licon1" "li1" "mcon")
        when(dbGetTrueOverlaps(cv smBox(car(m) 0.0 cadr(m) H) list(lay "drawing") 32)
          error("guard: %s in the margin x %g .. %g" lay car(m) cadr(m)))))
    n = 0
    foreach(b bars
      let((x0 x1 s obs ys y segs) x0 = car(b)  x1 = cadr(b)  s = caddr(b)
        ; met1 of other nets that crosses the bar (latch_out leaves the core on met1), at any level:
        ; found by slices of 0.25 um, joined into intervals
        ys = nil
        let((ya open) ya = yb  open = nil
          while(ya < yt
            if(dbGetTrueOverlaps(cv smBox(x0 - 0.3 ya x1 + 0.3 min(ya + 0.25 yt)) list("met1" "drawing") 32)
              then unless(open open = ya)
              else when(open ys = cons(list(open ya) ys) open = nil))
            ya = smSnap(ya + 0.25))
          when(open ys = cons(list(open yt) ys)))
        ys = reverse(ys)
        obs = ys
        y = yb  segs = nil
        foreach(o ys
          when(car(o) - 1.0 > y + 2.0 segs = cons(list(y smSnap(car(o) - 1.0)) segs))
          y = max(y smSnap(cadr(o) + 1.0)))
        when(yt > y + 2.0 segs = cons(list(y yt) segs))
        smRect("tap" x0 yb x1 yt)
        smRect("psdm" x0 - 0.125 yb - 0.125 x1 + 0.125 yt + 0.125)
        smRect("li1" x0 yb x1 yt)
        ; five cuts across, one row every 2.4 um: a tie needs no more, and every cut is a resistor in the
        ; extracted netlist
        n = n + sarGuardCuts("licon1" x0 yb x1 yt 0.17 0.6 2.4 0.12)
        foreach(sg segs
          smRect("met1" x0 car(sg) x1 cadr(sg))
          n = n + sarGuardCuts("mcon" x0 car(sg) x1 cadr(sg) 0.17 0.6 2.4 0.12))
        when(obs printf("SARMACRO guard: the bar at x %g .. %g steps over %d met1 crossing(s) at y %L: met1 and mcon in %d pieces, tap and li1 in one\n"
                        x0 x1 length(obs) ys length(segs)))
        ; the joints: onto every met1 stack the rows drew on this strap
        stacks = setof(sh cv~>shapes sh~>layerName == "met1" && sh~>purpose == "drawing" && sh~>objType == "rect"
                       && let((bb) bb = dbTransformBBox(sh~>bBox G)   ; back to the unmirrored frame (G is its own inverse)
                            abs(caar(bb) - cadr(s)) < 0.003 && abs(caadr(bb) - caddr(s)) < 0.003))
        unless(length(stacks) == 2 error("guard: %d met1 stacks on the vssa strap at x %g (2 expected)" length(stacks) cadr(s)))
        foreach(sh stacks
          let((bb j0 j1) bb = dbTransformBBox(sh~>bBox G)
            j0 = smSnap(cadar(bb) + 1.0)  j1 = smSnap(cadadr(bb) - 1.0)
            if(x1 < cadr(s) then smRect("met1" x1 - 0.5 j0 cadr(s) + 1.0 j1)
                            else smRect("met1" caddr(s) - 1.0 j0 x0 + 0.5 j1))
            when(neg && x1 < cadr(s) && cadar(bb) < H / 2.0
              ; the joint drawn one strap too far: met1 on under the vdda strap, with cuts into its stack
              smRect("met1" cadr(s) j0 caddr(vddL) smSnap(j0 + 1.0))
              smCuts("via" cadr(vddL) j0 caddr(vddL) smSnap(j0 + 1.0) 0.15 0.5 0.1)
              printf("SARMACRO guard: NEGATIVE CONTROL, the lower left joint also cut into the vdda stack at y %g\n" j0))))))
    printf("SARMACRO guard: two tie bars %g um wide, x %g .. %g and %g .. %g, y %g .. %g, on vssa; %d cuts; joined to the rows' vssa stacks at top and bottom\n"
           gw caar(bars) cadar(bars) caadr(bars) cadadr(bars) yb yt n)
    t))
