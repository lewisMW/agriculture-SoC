; sar_ant_bridge.il -- an edit INSIDE the analog team's core sar_adc/sar (views
; layout and layout_hv): the comparator's two input gates reach their capacitor
; array's top plate over a met5 bridge.
;
; Why. Each comparator input gate (nfet_01v8, W 1 L 0.3, 0.30 um2) is wired to
; its array's top plate on met1/met2. From the met4 etch on, the gate therefore
; carries the array's met4 top-plate grid: a partial side-area ratio of about
; 23,600 against SkyWater's limit of 2600 + 400 x (diffusion on the net), about
; 2,700 here. With the bridge the gate meets that met4 only once met5 exists;
; at met5 it sees only the bridge.
;
; What changes, per top plate (P: cdac_pout, N: cdac_nout), at sar's own level:
;   - the M1M2 via that joins the array's met1 stub to the met2 riser of the
;     comparator input is removed, so below met5 the two are apart;
;   - array side: a met1 strap from the stub into the 12 um gap between the two
;     arrays, and a met1 -> met5 stack there;
;   - comparator side: the met2 riser carried on into the gap, and a met2 ->
;     met5 stack;
;   - a met5 bridge, 1.6 um wide, between the two stacks.
; The N bridge sits at y 211, the P bridge at y 218.3 (sar's frame), both clear
; of the comparator clock's met5 (y <= 207.775). No device changes, so the
; schematic stays as it is. Both layout views get the same edit; the script
; stops if either view's wiring is not where it expects.
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib:
;   virtuoso -nograph -replay sar_ant_bridge.il -log sar_ant_bridge.log
; Running it twice is refused (the vias it removes are gone). Before drawing it
; checks that every new shape is clear of other metal (abClear) and stops,
; naming what is in the way, if not.

let((tf)
procedure(abSame(a b) abs(caar(a) - caar(b)) < 1e-4 && abs(cadar(a) - cadar(b)) < 1e-4 &&
                      abs(caadr(a) - caadr(b)) < 1e-4 && abs(cadadr(a) - cadadr(b)) < 1e-4)
procedure(abRect(cv lay net x0 y0 x1 y1)
  let((r) r = dbCreateRect(cv list(lay "drawing") list(x0:y0 x1:y1))
    dbAddFigToNet(r dbFindNetByName(cv net)) r))
procedure(abVia(cv net name x y)
  let((v) v = dbCreateVia(cv techFindViaDefByName(tf name) x:y "R0" nil)
    unless(v error("cannot place %s at (%g, %g)" name x y))
    dbAddFigToNet(v dbFindNetByName(cv net)) v))
procedure(abStack(cv net from to x y)
  let((names) names = '("M1M2_C" "M2M3_C" "M3M4_C" "M4M5_C")
    for(i from to - 1 abVia(cv net nth(i - 1 names) x y))
    ; the stack's own pads on met3 and met4 are under the minimum area
    when(from <= 3 && to >= 4 abRect(cv "met3" net x - 0.3 y - 0.3 x + 0.3 y + 0.3))
    abRect(cv "met4" net x - 0.45 y - 0.45 x + 0.45 y + 0.45)))

;; Before anything is drawn, every new shape (grown by 0.3 um) must be clear of
;; all metal and vias of other nets: at the core's own level by net name, and
;; inside its instances by a hierarchical overlap query, where the only metal
;; allowed is that of an array's own `vout` net (the stub the strap lands on).
;; Anything else stops the script with the offending object, before any edit.
procedure(abClear(cv net plan view)
  let((bad)
    bad = nil
    foreach(e plan
      let((lay b g)
        lay = car(e) b = cadr(e)
        g = list(caar(b) - 0.3:cadar(b) - 0.3 caadr(b) + 0.3:cadadr(b) + 0.3)
        ; the core's own level
        foreach(x cv~>shapes
          when(x~>layerName == lay && x~>purpose == "drawing" && !(x~>net && x~>net~>name == net) &&
               caar(x~>bBox) < caadr(g) && caadr(x~>bBox) > caar(g) && cadar(x~>bBox) < cadadr(g) && cadadr(x~>bBox) > cadar(g)
            bad = cons(sprintf(nil "%s: %s %s net %L at %L" lay x~>objType x~>layerName x~>net && x~>net~>name x~>bBox) bad)))
        foreach(v cv~>vias
          when(!(v~>net && v~>net~>name == net) &&
               member(lay list(v~>viaHeader~>viaDef~>layer1Name v~>viaHeader~>viaDef~>layer2Name)) &&
               caar(v~>bBox) < caadr(g) && caadr(v~>bBox) > caar(g) && cadar(v~>bBox) < cadadr(g) && cadadr(v~>bBox) > cadar(g)
            bad = cons(sprintf(nil "%s: via %s net %L at %L" lay v~>viaHeader~>viaDefName v~>net && v~>net~>name v~>bBox) bad)))
        ; inside the instances
        foreach(h dbGetTrueOverlaps(cv g list(lay "drawing") 32)
          when(listp(h)
            let((inst obj)
              inst = car(h) obj = car(last(h))
              ; allowed: an array's own vout metal, and the pads of the core-level
              ; vias of this net (the query returns a via's own shapes as (via shape))
              unless((dbobjectp(inst) && inst~>objType == "inst" && inst~>cellName == "cdac_8b" &&
                      obj~>net && obj~>net~>name == "vout") ||
                     (dbobjectp(inst) && member(inst~>objType '("stdVia" "customVia")) &&
                      inst~>net && inst~>net~>name == net)
                bad = cons(sprintf(nil "%s: inside %L (%L): %L net %L at %L" lay
                                   if(dbobjectp(inst) inst~>name inst) if(dbobjectp(inst) inst~>cellName "")
                                   obj~>objType obj~>net && obj~>net~>name obj~>bBox) bad)))))))
    when(bad
      error("sar/%s %s: the bridge would touch other metal; nothing was drawn:\n  %s" view net buildString(bad "\n  ")))
    t))

foreach(view '("layout" "layout_hv")
  let((cv)
    cv = dbOpenCellViewByType("sar_adc" "sar" view nil "a")
    unless(cv error("cannot open sar_adc/sar/%s for edit" view))
    tf = techGetTechFile(cv)
    ; per top plate: net, the M1M2 via to remove, its met1 stub, the met2 riser,
    ; and where the bridge goes (y of the bridge; the riser is carried to it)
    foreach(s list(
        list("cdac_nout" list(206.56:207.35 206.82:207.67) list(203.29:207.21 206.99:207.81) 206.69 211.0)
        list("cdac_pout" list(206.56:221.65 206.82:221.97) list(203.29:221.51 206.99:222.11) 206.69 218.3))
      let((net vb sb xr yb vias stubs xa)
        net = nth(0 s) vb = nth(1 s) sb = nth(2 s) xr = nth(3 s) yb = nth(4 s)
        vias = setof(v cv~>vias v~>net && v~>net~>name == net && abSame(v~>bBox vb))
        stubs = setof(x cv~>shapes x~>layerName == "met1" && x~>net && x~>net~>name == net && abSame(x~>bBox sb))
        unless(length(vias) == 1 && length(stubs) == 1
          error("sar/%s: %s: expected one via at %L and one met1 stub at %L, found %d and %d"
                view net vb sb length(vias) length(stubs)))
        xa = 204.3
        ; what is about to be drawn, per layer (stack pads taken as 1.6 um squares)
        abClear(cv net
          append(list(list("met1" list(xa - 0.3:min(yb cadar(sb)) - 0.45 xa + 0.3:max(yb cadadr(sb)) + 0.45))
                      list("met2" if(net == "cdac_nout" list(xr - 0.15:207.7 xr + 0.15:yb + 0.45)
                                                        list(xr - 0.15:yb - 0.45 xr + 0.15:221.65)))
                      list("met5" list(xa - 0.8:yb - 0.8 xr + 0.8:yb + 0.8)))
                 foreach(mapcan lay '("met1" "met2" "met3" "met4" "met5")
                   list(list(lay list(xa - 0.8:yb - 0.8 xa + 0.8:yb + 0.8))
                        list(lay list(xr - 0.8:yb - 0.8 xr + 0.8:yb + 0.8)))))
          view)
        dbDeleteObject(car(vias))
        ; array side: met1 strap from the stub into the gap, stack 1 -> 5 at x 204.3
        abRect(cv "met1" net xa - 0.3 min(yb cadar(sb)) - 0.45 xa + 0.3 max(yb cadadr(sb)) + 0.45)
        abStack(cv net 1 5 xa yb)
        ; comparator side: the met2 riser carried on to the bridge, stack 2 -> 5
        if(net == "cdac_nout"
          abRect(cv "met2" net xr - 0.15 207.5 xr + 0.15 yb + 0.45)     ; riser ends at y 207.67
          abRect(cv "met2" net xr - 0.15 yb - 0.45 xr + 0.15 221.8))   ; riser starts at y 221.66
        abStack(cv net 2 5 xr yb)
        ; the bridge
        abRect(cv "met5" net xa - 0.8 yb - 0.8 xr + 0.8 yb + 0.8)
        printf("SARANT %s %s: via at %L removed; stacks at (%g, %g) and (%g, %g), met5 bridge\n"
               view net vb xa yb xr yb)))
    dbSave(cv) dbClose(cv)))
printf("SARANT done\n")
)
exit()
