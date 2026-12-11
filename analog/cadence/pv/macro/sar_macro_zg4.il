; sar_macro_zg4.il -- sar_macro_zg4 / sar_macro_zg4_r: sar_macro_zg2 / _r with ONE change, the comparator's input pair
; of the low-threshold device (nfet_01v8_lvt) at TWICE the width (W 2 um, L 0.3 um, one finger), as cells of OUR own
; (the team's cells, the zg2 cells and the zg3 cells are referenced and copied, never edited):
;
;   sar_adc/comparator_binw   a copy of comparator_bin (sar_macro_zg2's comparator) whose input pair NM2 / NM3 (gates
;                             vn / vp) is re-mastered from nfet_01v8 W 1 um to nfet_01v8_lvt W 2 um. The row is NOT
;                             widened: each device grows DOWNWARD by 1 um inside the comparator's NMOS guard ring, its
;                             gate contact staying where it is (NM2 is placed R180 with its gate contact at the
;                             pcell's bottom, so it grows down at the same origin; NM3 is placed R0 with its gate
;                             contact on top, so its origin moves down 1 um). Three li1 patches join each grown
;                             source / drain strip to the wires it already met (net19, net18, net17: the same nets,
;                             so no new connection), filling the 0.05 to 0.1 um gaps the longer strips would leave.
;   sar_adc/sar_zg4           a copy of sar_zg2 whose comparator instance I2 is comparator_binw
;   sar_adc/sar_macro_zg4     a copy of sar_macro_zg2 whose core instance (sar_zg2) is sar_zg4; _r likewise
;
; Why: the low-threshold pair at W 2 um measured (round 2, extracted comparator with only the pair changed) the lowest
; common-mode floor of the variants (about 0.51 V at a 400 ns half period, fs -40 C) WITHOUT the offset-sigma cost of
; the W 1 um low-threshold pair (12.8 mV against 13.5 mV for comparator_bin and 16.6 mV for comparator_binl).
; Everything else is zg2's cell as reviewed; an XOR of zg4 against zg2 shows the pair, its lvtn and the three li1
; patches inside the comparator's NMOS ring only.
;
; Before it draws, the script checks what it assumes (the pair's instances: names, master, W, L, places, gate-contact
; sides; the three li1 shapes it patches, by net and box; one comparator instance in the core, one core instance in
; each macro); after drawing it prints the new pcells' bounding boxes and runs schCheck on every schematic it touches.
; Env: R3_NEG=1 builds instead a scratch negative control comparator_binwx (the W 2 um lvt pair in the LAYOUT only, the
;      schematic keeps comparator_bin's pair), never placed, never committed.
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after sar_macro_zg2 exists:
;   virtuoso -nograph -replay sar_macro_zg4.il -log sar_macro_zg4.log
; It overwrites its own cells each time.

let((lib neg cname wnew)
lib = "sar_adc"
neg = (getShellEnvVar("R3_NEG") == "1")
cname = if(neg "comparator_binwx" "comparator_binw")
wnew = "2u"

procedure(r3Copy(src dst view)
  let((s d) s = dbOpenCellViewByType(lib src view nil "r")
    unless(s error("no %s/%s/%s" lib src view))
    d = dbCopyCellView(s lib dst view nil nil t)
    unless(d error("cannot copy %s/%s to %s" src view dst))
    dbClose(s) d))
procedure(r3SchCheck(cv what)
  let((res) res = schCheck(cv)
    printf("R3CELL %s: schCheck=%L\n" what res)
    when(car(res) > 0
      foreach(m cv~>markers printf("R3CELL marker: %s\n" m~>msg))
      error("%s: schCheck reports errors" what))))
procedure(r3Props(i)
  mapcar(lambda((p) list(p~>name p~>valueType p~>value)) i~>prop))
procedure(r3SetW(props)
  ; the same properties with the width doubled: w and fw 2u, junctions of one 2 um finger (0.265 um S/D extension)
  mapcar(lambda((p)
      cond((member(car(p) list("w" "fw")) list(car(p) "string" wnew))
           (member(car(p) list("as" "ad")) list(car(p) "string" "530f"))
           (member(car(p) list("ps" "pd")) list(car(p) "string" "4.53u"))
           (t p)))
    props))
procedure(r3Remaster(cv specs kind)
  ; specs: list of (name xyOld orient connectGates xyNew); re-master each to sky130_fd_pr_main/nfet_01v8_lvt at W 2 um,
  ; same orientation and connections; returns the count
  let((n) n = 0
    foreach(sp specs
      let((nm i props xy orient conn m ni)
        nm = car(sp)
        i = car(setof(x cv~>instances x~>name == nm))
        unless(i error("%s: no instance %s" kind nm))
        unless(i~>libName == "sky130_fd_pr_main" && i~>cellName == "nfet_01v8"
          error("%s: %s is %s/%s, expected sky130_fd_pr_main/nfet_01v8" kind nm i~>libName i~>cellName))
        unless(dbGet(i "w") == "1u" && dbGet(i "l") == "300n"
          error("%s: %s is w %L l %L, expected 1u / 300n" kind nm dbGet(i "w") dbGet(i "l")))
        when(kind == "layout"
          unless(abs(car(i~>xy) - car(cadr(sp))) < 0.0005 && abs(cadr(i~>xy) - cadr(cadr(sp))) < 0.0005 && i~>orient == caddr(sp)
            error("layout: %s at %L %s, expected %L %s" nm i~>xy i~>orient cadr(sp) caddr(sp)))
          unless(dbGet(i "connectGates") == cadddr(sp)
            error("layout: %s connectGates %L, expected %L" nm dbGet(i "connectGates") cadddr(sp))))
        props = r3SetW(r3Props(i)) xy = if(kind == "layout" nth(4 sp) i~>xy) orient = i~>orient
        conn = mapcar(lambda((it) list(it~>name it~>net~>name)) i~>instTerms)
        printf("R3CMP %s %s before: %s/%s at %L %s bbox %L conn %L\n" kind nm i~>libName i~>cellName i~>xy orient i~>bBox conn)
        m = dbOpenCellViewByType("sky130_fd_pr_main" "nfet_01v8_lvt" if(kind == "layout" "layout" "symbol") nil "r")
        unless(m error("no sky130_fd_pr_main/nfet_01v8_lvt"))
        dbDeleteObject(i)
        ni = if(kind == "layout"
               dbCreateParamInst(cv m nm xy orient 1 props)
               let((x) x = dbCreateInst(cv m nm xy orient)
                 foreach(p props unless(member(car(p) list("instNamePrefix"))
                   dbReplaceProp(x car(p) cadr(p) caddr(p))))
                 x))
        unless(ni error("%s: could not create %s" kind nm))
        when(kind == "layout"
          foreach(c conn
            let((net term) net = dbFindNetByName(cv cadr(c)) term = dbFindTermByName(ni~>master car(c))
              when(net && term dbCreateInstTerm(net ni term)))))
        printf("R3CMP %s %s after: %s/%s at %L %s bbox %L w %L fw %L l %L as %L ps %L\n" kind nm ni~>libName ni~>cellName ni~>xy ni~>orient ni~>bBox
          dbGet(ni "w") dbGet(ni "fw") dbGet(ni "l") dbGet(ni "as") dbGet(ni "ps"))
        n++))
    n))
procedure(r3Patch(cv netName box mustTouch)
  ; one li1 rectangle on an existing net; mustTouch: the box of an existing li1 shape of that net it must overlap
  let((net hit r)
    net = dbFindNetByName(cv netName)
    unless(net error("layout: no net %s" netName))
    hit = setof(s cv~>shapes s~>layerName == "li1" && s~>net == net
                && abs(car(car(s~>bBox)) - car(car(mustTouch))) < 0.0005 && abs(cadr(car(s~>bBox)) - cadr(car(mustTouch))) < 0.0005
                && abs(car(cadr(s~>bBox)) - car(cadr(mustTouch))) < 0.0005 && abs(cadr(cadr(s~>bBox)) - cadr(cadr(mustTouch))) < 0.0005)
    unless(hit error("layout: net %s has no li1 shape %L to patch" netName mustTouch))
    r = dbCreateRect(cv list("li1" "drawing") box)
    dbAddFigToNet(r net)
    printf("R3PATCH li1 %L on %s (joins %L)\n" box netName mustTouch)
    r))
procedure(r3Point(cv oldcell newcell kind want)
  let((nm n) n = 0 nm = dbOpenCellViewByType(lib newcell if(kind == "layout" "layout" "symbol") nil "r")
    unless(nm error("no %s/%s %s" lib newcell kind))
    foreach(ti setof(i cv~>instances i~>cellName == oldcell)
      let((conn xy orient name ni)
        conn = mapcar(lambda((it) list(it~>name it~>net~>name)) ti~>instTerms)
        xy = ti~>xy orient = ti~>orient name = ti~>name
        dbDeleteObject(ti)
        ni = dbCreateInst(cv nm name xy orient)
        when(kind == "layout"
          foreach(c conn
            let((net term) net = dbFindNetByName(cv cadr(c)) term = dbFindTermByName(nm car(c))
              when(net && term dbCreateInstTerm(net ni term)))))
        printf("R3CELL %s %s: %s is %s at %L %s, %d connections kept\n" cv~>cellName kind name newcell xy orient length(conn))
        n++))
    unless(n == want error("%s/%s: expected %d instance(s) of %s, found %d" cv~>cellName kind want oldcell n))
    n))

; ------------------------------------------------------------------- the comparator copy --
let((cv)
  cv = r3Copy("comparator_bin" cname "layout")
  ; NM2: R180 at (9.0, 6.12), gate contact 'Bottom' (drawn on top after the rotation): grows down at the same origin
  ; NM3: R0 at (9.81, 5.12), gate contact 'Top': its origin moves to (9.81, 4.12) so that it grows down too
  unless(r3Remaster(cv list(list("NM2" list(9.0 6.12) "R180" "Bottom" list(9.0 6.12))
                           list("NM3" list(9.81 5.12) "R0" "Top" list(9.81 4.12))) "layout") == 2
    error("layout: pair"))
  ; the li1 strips of the grown sources / drains (now y 4.12 .. 6.12) joined to the wires they met:
  r3Patch(cv "net19" list(list(8.115 4.075) list(8.645 6.12)) list(list(8.115 5.12) list(8.475 6.12)))   ; NM1 S / NM2 D bridge + its riser
  r3Patch(cv "net18" list(list(9.055 4.12) list(9.755 6.12)) list(list(9.32 2.955) list(9.49 6.12)))     ; NM2 S / NM3 S + the tail riser
  r3Patch(cv "net17" list(list(10.165 4.11) list(10.695 6.12)) list(list(10.335 5.12) list(10.695 6.12))) ; NM3 D / NM0 S bridge + its riser
  dbSave(cv) dbClose(cv)
  cv = r3Copy("comparator_bin" cname "schematic")
  unless(neg unless(r3Remaster(cv list(list("NM2") list("NM3")) "schematic") == 2 error("schematic: pair")))
  r3SchCheck(cv strcat(cname " schematic"))
  dbSave(cv) dbClose(cv)
  cv = r3Copy("comparator_bin" cname "symbol") dbSave(cv) dbClose(cv))

; ------------------------------------------------------------------- the core and the macros --
unless(neg
  let((cv)
    foreach(v list("layout" "schematic")
      cv = r3Copy("sar_zg2" "sar_zg4" v)
      r3Point(cv "comparator_bin" "comparator_binw" v 1)
      when(v == "schematic" r3SchCheck(cv "sar_zg4 schematic"))
      dbSave(cv) dbClose(cv))
    cv = r3Copy("sar_zg2" "sar_zg4" "symbol") dbSave(cv) dbClose(cv)
    foreach(m list(list("sar_macro_zg2" "sar_macro_zg4") list("sar_macro_zg2_r" "sar_macro_zg4_r"))
      foreach(v list("layout" "schematic")
        cv = r3Copy(car(m) cadr(m) v)
        r3Point(cv "sar_zg2" "sar_zg4" v 1)
        when(v == "schematic" r3SchCheck(cv strcat(cadr(m) " schematic")))
        dbSave(cv) dbClose(cv))
      cv = r3Copy(car(m) cadr(m) "symbol") dbSave(cv) dbClose(cv))))
printf("R3CELL done (%s)\n" if(neg "negative control comparator_binwx" "comparator_binw, sar_zg4, sar_macro_zg4, sar_macro_zg4_r"))
)
exit()
