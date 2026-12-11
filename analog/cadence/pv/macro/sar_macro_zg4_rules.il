; sar_macro_zg4_rules.il -- two foundry rules that the PDK's 5 V device cells break at their default settings, repaired
; in sar_macro_zg4 / sar_macro_zg4_r by ADDED rectangles only (no shape is moved, no device, wire, pin or text changes):
;
;   difftap.17 (a p+ diffusion under the thick-oxide marker lies at least 0.33 um inside its n-well): the 5 V p-FET
;     pcell draws its well 0.18 um from the diffusion on the gate-end edge. 16 devices per macro:
;       6 in OUR delay cell sarg_dly (one p-FET a cell, six cells): ONE n-well rectangle in sarg_dly itself, which
;         grows the well by 0.15 um past that edge (the cell is shared by the family's library cells);
;      10 in the five bootstrapped switches (a teammate's cell, used as drawn): TEN n-well rectangles in the macro's
;         own top cell, one over each device's gate-end well edge.
;   difftap.22 (a p+ body tap under the thick-oxide marker is enclosed by the marker by at least 0.18 um): the 5 V
;     n-FET pcell draws its body tap with an edge on the marker's edge. 25 taps per macro, all in the five switches:
;     25 hvi rectangles in the macro's own top cell.
;
; Geometry: the union with the existing layout is exactly the layout proven on the whole chip on 11 Dec (a strip of
; 1.69 x 0.15 um of n-well a device; 0.18 um of hvi along each tap edge, 1.69 or 3.16 um long). Each rectangle is drawn
; WIDER than its strip, reaching back into the material that is already there (n-well 0.84 um, hvi 0.60 um: the
; layers' minimum widths), so that it is a legal shape in its own cell; the added mask area is the strip alone.
; Neither layer is a conductor in the extraction and no rectangle crosses a gate or another well: the extracted
; devices are unchanged (shown by both LVS flows and the device census after the change).
;
; Every rectangle carries the property ruleFix (the rule's name); a second run removes them first and draws them
; again (the same result). sar_macro_zg4.il overwrites the macros' cells, sar_macro_g.il the delay cell: run this
; script AFTER them. Guards: each macro's outline and the place of its core are the expected ones; sarg_dly holds
; exactly one 5 V p-FET and the new rectangle touches it.
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib:
;   virtuoso -nograph -replay sar_macro_zg4_rules.il -log sar_macro_zg4_rules.log

let((lib dlyNw nwU nwR hvU hvR)
lib = "sar_adc"
; boxes: x1 y1 x2 y2 in um, in the frame of the cell they are drawn in (U: sar_macro_zg4, R: sar_macro_zg4_r, the
; mirror x -> 293.795 - x)
dlyNw = list(
  list(1.005 3.270 2.695 4.110)
)
nwU = list(
  list(105.795 260.005 106.635 261.695) list(105.795 307.705 106.635 309.395) list(110.335 258.735 112.025 259.575)
  list(110.335 309.825 112.025 310.665) list(233.430 222.020 235.120 222.860) list(233.430 447.530 235.120 448.370)
  list(233.430 467.710 235.120 468.550) list(235.550 216.630 236.390 218.320) list(235.550 452.070 236.390 453.760)
  list(235.550 462.320 236.390 464.010)
)
nwR = list(
  list(187.160 260.005 188.000 261.695) list(187.160 307.705 188.000 309.395) list(181.770 258.735 183.460 259.575)
  list(181.770 309.825 183.460 310.665) list(58.675 222.020 60.365 222.860) list(58.675 447.530 60.365 448.370)
  list(58.675 467.710 60.365 468.550) list(57.405 216.630 58.245 218.320) list(57.405 452.070 58.245 453.760)
  list(57.405 462.320 58.245 464.010)
)
hvU = list(
  list(89.970 272.570 93.130 273.170) list(89.970 296.230 93.130 296.830) list(91.735 266.875 92.335 268.565)
  list(91.735 300.835 92.335 302.525) list(93.285 264.565 94.975 265.165) list(93.285 304.235 94.975 304.835)
  list(104.690 268.925 105.290 270.615) list(104.690 298.785 105.290 300.475) list(104.705 266.125 105.305 267.815)
  list(104.705 301.585 105.305 303.275) list(221.955 235.525 222.555 238.685) list(221.955 431.705 222.555 434.865)
  list(221.955 481.215 222.555 484.375) list(224.510 223.365 226.200 223.965) list(224.510 446.425 226.200 447.025)
  list(224.510 469.055 226.200 469.655) list(226.560 236.320 228.250 236.920) list(226.560 433.470 228.250 434.070)
  list(226.560 482.010 228.250 482.610) list(227.310 223.350 229.000 223.950) list(227.310 446.440 229.000 447.040)
  list(227.310 469.040 229.000 469.640) list(229.960 233.680 230.560 235.370) list(229.960 435.020 230.560 436.710)
  list(229.960 479.370 230.560 481.060)
)
hvR = list(
  list(200.665 272.570 203.825 273.170) list(200.665 296.230 203.825 296.830) list(201.460 266.875 202.060 268.565)
  list(201.460 300.835 202.060 302.525) list(198.820 264.565 200.510 265.165) list(198.820 304.235 200.510 304.835)
  list(188.505 268.925 189.105 270.615) list(188.505 298.785 189.105 300.475) list(188.490 266.125 189.090 267.815)
  list(188.490 301.585 189.090 303.275) list(71.240 235.525 71.840 238.685) list(71.240 431.705 71.840 434.865)
  list(71.240 481.215 71.840 484.375) list(67.595 223.365 69.285 223.965) list(67.595 446.425 69.285 447.025)
  list(67.595 469.055 69.285 469.655) list(65.545 236.320 67.235 236.920) list(65.545 433.470 67.235 434.070)
  list(65.545 482.010 67.235 482.610) list(64.795 223.350 66.485 223.950) list(64.795 446.440 66.485 447.040)
  list(64.795 469.040 66.485 469.640) list(63.235 233.680 63.835 235.370) list(63.235 435.020 63.835 436.710)
  list(63.235 479.370 63.835 481.060)
)

procedure(zrNear(a b) abs(a - b) < 0.0005)
procedure(zrApply(cell specs want)
  ; specs: list of (layer ruleName boxes); want: the macro's outline (x1 y1 x2 y2) and its core's place (x y orient),
  ; or nil for the delay cell
  let((cv bb old n)
    cv = dbOpenCellViewByType(lib cell "layout" "maskLayout" "a")
    unless(cv error("cannot open %s/%s/layout for edit" lib cell))
    old = setof(s cv~>shapes s~>ruleFix)
    foreach(s old dbDeleteObject(s))
    when(want
      ; the macro: its outline, and its core where the rectangles expect the switches
      bb = cv~>prBoundary~>bBox
      unless(bb && zrNear(xCoord(car(bb)) nth(0 want)) && zrNear(yCoord(car(bb)) nth(1 want)) &&
             zrNear(xCoord(cadr(bb)) nth(2 want)) && zrNear(yCoord(cadr(bb)) nth(3 want))
        error("%s: outline %L is not the expected %L" cell bb want))
      let((core) core = setof(i cv~>instances i~>cellName == "sar_zg4")
        unless(length(core) == 1 && zrNear(xCoord(car(core)~>xy) nth(4 want)) && zrNear(yCoord(car(core)~>xy) nth(5 want)) &&
               car(core)~>orient == nth(6 want)
          error("%s: the core sar_zg4 is not once at (%L %L) %s" cell nth(4 want) nth(5 want) nth(6 want)))))
    n = 0
    foreach(spec specs
      foreach(b nth(2 spec)
        let((r) r = dbCreateRect(cv list(nth(0 spec) "drawing") list(nth(0 b):nth(1 b) nth(2 b):nth(3 b)))
          unless(r error("%s: no rectangle on %s" cell nth(0 spec)))
          dbReplaceProp(r "ruleFix" "string" nth(1 spec))
          n = n + 1)))
    unless(want
      ; the delay cell: exactly one 5 V p-FET, and the rectangle touches it
      let((pf pb b) pf = setof(i cv~>instances i~>cellName == "pfet_g5v0d10v5")
        unless(length(pf) == 1 error("%s: %d 5 V p-FETs, expected 1" cell length(pf)))
        pb = car(pf)~>bBox  b = car(nth(2 car(specs)))
        unless(nth(0 b) < xCoord(cadr(pb)) && nth(2 b) > xCoord(car(pb)) && nth(1 b) < yCoord(cadr(pb)) && nth(3 b) > yCoord(car(pb))
          error("%s: the rectangle %L does not touch the p-FET at %L" cell b pb))))
    printf("ZRULES %s: removed %d earlier, drew %d\n" cell length(old) n)
    dbSave(cv) dbClose(cv) n))

zrApply("sarg_dly" list(list("nwell" "difftap.17" dlyNw)) nil)
zrApply("sar_macro_zg4" list(list("nwell" "difftap.17" nwU) list("hvi" "difftap.22" hvU)) list(0.0 0.0 293.795 569.32 6.7 70.04 "R0"))
zrApply("sar_macro_zg4_r" list(list("nwell" "difftap.17" nwR) list("hvi" "difftap.22" hvR)) list(0.0 0.0 293.795 569.32 287.095 70.04 "MY"))
printf("ZRULES done (sarg_dly 1, sar_macro_zg4 and _r 10 n-well + 25 hvi each)\n")
)
exit()
