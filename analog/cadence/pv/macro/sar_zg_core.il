; sar_zg_core.il -- sar_adc/sar_zg: OUR copy of the core of the macro with the
; common-mode lift, sar_adc/sar_g (view layout: sar_g_lay.py, itself a copy of
; the analog team's core `sar:layout_hv` with the lift's gates in the strip
; right of the arrays), with its two analog inputs ending at the capacitor
; arrays instead of at the core's left edge. It is sar_z_core.il's edit made on
; sar_g: `sar_g`, `sar_z` and the team's `sar` are not touched; every cell
; below the copy is referenced as it is.
;
; Why. The macro sar_macro_zg (sar_macro_zg.il) has the on-chip zero of
; sar_macro_z on the lift's core: a switch in series with each input, at the
; macro's own level, between the macro's vp/vn pins on the left edge and the
; core. For that the core's own input wires must not reach the edge.
;
; What the copy changes, and nothing else:
;   layout     per input (vp at y 221.01 .. 222.61, vn at y 206.71 .. 208.31):
;              the met3 line from the left edge to x 24.3, its pin and label,
;              and the three M1M2 and three M2M3 vias that join it to the met1
;              stub on the array's `vin` pin are removed; the met1 stub
;              (x 23.7 .. 26.898) becomes the pin. Nothing else moves; the top
;              plates and everything right of x 23.7 are those of `sar_g`;
;   schematic  a copy of sar_g's (the same pins: vp and vn are now the inputs
;              of the arrays' own sampling switches);
;   symbol     a copy of sar_g's.
;
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after
; sar_g exists (sar_macro_g.il, sar_g_lay.py):
;   virtuoso -nograph -replay sar_zg_core.il -log sar_zg_core.log
; It overwrites sar_zg each time from the current `sar_g`.

let((lib src dst ins cv)
lib = "sar_adc" src = "sar_g" dst = "sar_zg"
; net, its met3 line, its met1 stub
ins = list(list("vn" list(-6.7:206.71 24.3:208.31) list(23.7:206.71 26.898:208.31))
           list("vp" list(-6.7:221.01 24.3:222.61) list(23.7:221.01 26.898:222.61)))
procedure(szSame(a b) abs(caar(a) - caar(b)) < 1e-4 && abs(cadar(a) - cadar(b)) < 1e-4 &&
                      abs(caadr(a) - caadr(b)) < 1e-4 && abs(cadadr(a) - cadadr(b)) < 1e-4)
procedure(szIn(a b) caar(a) > caar(b) - 1e-4 && cadar(a) > cadar(b) - 1e-4 &&
                    caadr(a) < caadr(b) + 1e-4 && cadadr(a) < cadadr(b) + 1e-4)

; ---------------------------------------------------------------- layout --
let((s)
  s = dbOpenCellViewByType(lib src "layout" nil "r")
  unless(s error("no %s/%s/layout" lib src))
  cv = dbCopyCellView(s lib dst "layout" nil nil t)
  unless(cv error("cannot copy %s/layout to %s" src dst))
  dbClose(s))
foreach(sp ins
  let((nm line stub net m3 vias stubs labels fig)
    nm = nth(0 sp) line = nth(1 sp) stub = nth(2 sp)
    net = dbFindNetByName(cv nm)
    unless(net && net~>term error("sar_zg/layout: no terminal %s" nm))
    ; what must be there: the line (drawn twice: whole, and its end at the edge),
    ; its pin shape, six vias at x 23.7 .. 24.3, one met1 stub
    m3 = setof(x cv~>shapes x~>layerName == "met3" && x~>net == net && x~>objType != "label" && szIn(x~>bBox line))
    vias = setof(v cv~>vias v~>net == net && szIn(v~>bBox list(23.7:cadar(line) 24.3:cadadr(line))))
    stubs = setof(x cv~>shapes x~>layerName == "met1" && x~>purpose == "drawing" && x~>net == net && szSame(x~>bBox stub))
    labels = setof(x cv~>shapes x~>objType == "label" && x~>layerName == "met3" && x~>theLabel == nm)
    unless(length(m3) == 3 && length(vias) == 6 && length(stubs) == 1 && length(net~>pins) == 1 &&
           length(setof(x cv~>shapes x~>net == net && x~>objType != "label")) == 4 && length(setof(v cv~>vias v~>net == net)) == 6
      error("sar_zg/layout: %s: expected 3 met3 shapes, 6 vias and 1 met1 stub on the net; found %d, %d, %d (%d shapes, %d vias on the net)"
            nm length(m3) length(vias) length(stubs) length(setof(x cv~>shapes x~>net == net && x~>objType != "label")) length(setof(v cv~>vias v~>net == net))))
    foreach(p net~>pins dbDeleteObject(p))
    foreach(x m3 dbDeleteObject(x))
    foreach(v vias dbDeleteObject(v))
    foreach(x labels dbDeleteObject(x))
    fig = dbCreateRect(cv list("met1" "pin") stub)
    dbCreatePin(net fig nm)
    dbCreateLabel(cv list("met1" "pin") centerBox(stub) nm "centerCenter" "R0" "roman" 0.2)
    printf("SARZG layout: %s: met3 line %L, its pin, %d label(s) and 6 vias removed; pin now on the met1 stub %L\n"
           nm line length(labels) stub)))
printf("SARZG layout: %d terminals, %d instances, %d shapes, bBox %L, prBoundary %L\n"
       length(cv~>terminals) length(cv~>instances) length(cv~>shapes) cv~>bBox cv~>prBoundary~>bBox)
dbSave(cv) dbClose(cv)

; ---------------------------------------------- schematic and symbol: copies --
foreach(v '("schematic" "symbol")
  let((s d)
    s = dbOpenCellViewByType(lib src v nil "r")
    unless(s error("no %s/%s/%s" lib src v))
    d = dbCopyCellView(s lib dst v nil nil t)
    unless(d error("cannot copy %s/%s to %s" src v dst))
    printf("SARZG %s: copied, terminals %L\n" v sort(copy(d~>terminals~>name) 'alphalessp))
    dbSave(d) dbClose(d) dbClose(s)))
printf("SARZG done\n")
)
exit()
