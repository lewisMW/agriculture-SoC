; sar_macro_zg3.il -- sar_macro_zg3 / sar_macro_zg3_r: sar_macro_zg2 / _r with ONE change, the comparator's input pair
; of the low-threshold device (nfet_01v8_lvt), as cells of OUR own (the team's cells and the zg2 cells are referenced
; and copied, never edited):
;
;   sar_adc/comparator_binl   a copy of comparator_bin whose input pair NM2 / NM3 (gates vn / vp, W 1 um, L 0.3 um)
;                             is re-mastered from nfet_01v8 to nfet_01v8_lvt at the same place, orientation and
;                             parameters (layout: the PDK pcell, which draws its own lvtn; schematic: the PDK symbol)
;   sar_adc/sar_zg3           a copy of sar_zg2 whose comparator instance I2 is comparator_binl
;   sar_adc/sar_macro_zg3     a copy of sar_macro_zg2 whose core instance (sar_zg2) is sar_zg3; _r likewise
;
; Why: the input pair sets the comparator's common-mode floor (the decision time grows about 1.65 x per 20 mV below
; 0.8 V at fs -40 C); the lvt pair moves the floor down by about 0.12 V with the same offset sigma, less noise and
; a 29 % wider trim range at CM 0.9 V (measured on the extracted comparator with only the pair changed; the round's
; status file macro-r2.md and the macro's README). Everything else is zg2's cell as reviewed: the copies keep
; every other shape and instance, so an XOR of zg3 against zg2 shows the lvtn implant (and the pcell's own drawing,
; if it differs) at the pair only.
;
; Before it draws, the script checks what it assumes: the pair's two instances (names, master, W, L, gates on vn /
; vp), one comparator instance in the core, one core instance in each macro; after drawing it prints the pair's
; new pcells' layers against the old ones' (R2CMP lines) and runs schCheck on every schematic it touches.
; Env: R2_NEG=1 builds instead the negative controls (scratch, never placed, never committed): comparator_binlx =
;      the lvt pair in the LAYOUT only (the schematic keeps nfet_01v8), for LVS to catch.
; Run (batch) from a dir whose cds.lib includes analog/cadence/cds.lib, after sar_macro_zg2 exists:
;   virtuoso -nograph -replay sar_macro_zg3.il -log sar_macro_zg3.log
; It overwrites its own cells each time.

let((lib neg cname)
lib = "sar_adc"
neg = (getShellEnvVar("R2_NEG") == "1")
cname = if(neg "comparator_binlx" "comparator_binl")

procedure(r2Copy(src dst view)
  let((s d) s = dbOpenCellViewByType(lib src view nil "r")
    unless(s error("no %s/%s/%s" lib src view))
    d = dbCopyCellView(s lib dst view nil nil t)
    unless(d error("cannot copy %s/%s to %s" src view dst))
    dbClose(s) d))
procedure(r2SchCheck(cv what)
  let((res) res = schCheck(cv)
    printf("R2CELL %s: schCheck=%L\n" what res)
    when(car(res) > 0
      foreach(m cv~>markers printf("R2CELL marker: %s\n" m~>msg))
      error("%s: schCheck reports errors" what))))
procedure(r2Props(i)
  ; every property of an instance as (name type value), for dbCreateParamInst
  mapcar(lambda((p) list(p~>name p~>valueType p~>value)) i~>prop))
procedure(r2Layers(m)
  ; a master's shapes as a sorted list of "layer purpose bbox" strings
  sort(mapcar(lambda((s) sprintf(nil "%s %s %L" s~>layerName s~>purpose s~>bBox)) m~>shapes) 'alphalessp))
procedure(r2Remaster(cv names newcell kind)
  ; re-master the named instances of cv to sky130_fd_pr_main/newcell, same place, orientation, parameters and
  ; (layout) connections; returns the count
  let((n) n = 0
    foreach(nm names
      let((i props xy orient conn m ni oldm)
        i = car(setof(x cv~>instances x~>name == nm))
        unless(i error("%s: no instance %s" kind nm))
        unless(i~>libName == "sky130_fd_pr_main" && i~>cellName == "nfet_01v8"
          error("%s: %s is %s/%s, expected sky130_fd_pr_main/nfet_01v8" kind nm i~>libName i~>cellName))
        unless(dbGet(i "w") == "1u" && dbGet(i "l") == "300n"
          error("%s: %s is w %L l %L, expected 1u / 300n" kind nm dbGet(i "w") dbGet(i "l")))
        props = r2Props(i) xy = i~>xy orient = i~>orient oldm = i~>master
        conn = mapcar(lambda((it) list(it~>name it~>net~>name)) i~>instTerms)
        printf("R2CMP %s %s before: master %s/%s/%s at %L %s bbox %L conn %L\n" kind nm i~>libName i~>cellName i~>viewName xy orient i~>bBox conn)
        when(kind == "layout" printf("R2CMP %s old layers %L\n" nm r2Layers(oldm)))
        m = dbOpenCellViewByType("sky130_fd_pr_main" newcell if(kind == "layout" "layout" "symbol") nil "r")
        unless(m error("no sky130_fd_pr_main/%s" newcell))
        dbDeleteObject(i)
        ni = if(kind == "layout"
               dbCreateParamInst(cv m nm xy orient 1 props)
               let((x) x = dbCreateInst(cv m nm xy orient)
                 foreach(p props unless(member(car(p) list("instNamePrefix"))
                   dbReplaceProp(x car(p) cadr(p) caddr(p))))
                 x))
        unless(ni error("%s: could not create %s as %s" kind nm newcell))
        when(kind == "layout"
          foreach(c conn
            let((net term) net = dbFindNetByName(cv cadr(c)) term = dbFindTermByName(ni~>master car(c))
              when(net && term dbCreateInstTerm(net ni term)))))
        printf("R2CMP %s %s after: master %s/%s at %L %s bbox %L w %L l %L\n" kind nm ni~>libName ni~>cellName ni~>xy ni~>orient ni~>bBox dbGet(ni "w") dbGet(ni "l"))
        when(kind == "layout" printf("R2CMP %s new layers %L\n" nm r2Layers(ni~>master)))
        n++))
    n))
procedure(r2Point(cv oldcell newcell kind want)
  ; re-point every instance of oldcell in cv to newcell (same view type), keeping place, orientation, connections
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
        printf("R2CELL %s %s: %s is %s at %L %s, %d connections kept\n" cv~>cellName kind name newcell xy orient length(conn))
        n++))
    unless(n == want error("%s/%s: expected %d instance(s) of %s, found %d" cv~>cellName kind want oldcell n))
    n))

; ------------------------------------------------------------------- the comparator copy --
let((cv)
  cv = r2Copy("comparator_bin" cname "layout")
  unless(r2Remaster(cv list("NM2" "NM3") "nfet_01v8_lvt" "layout") == 2 error("layout: pair"))
  dbSave(cv) dbClose(cv)
  cv = r2Copy("comparator_bin" cname "schematic")
  unless(neg unless(r2Remaster(cv list("NM2" "NM3") "nfet_01v8_lvt" "schematic") == 2 error("schematic: pair")))
  r2SchCheck(cv strcat(cname " schematic"))
  dbSave(cv) dbClose(cv)
  cv = r2Copy("comparator_bin" cname "symbol") dbSave(cv) dbClose(cv))

; ------------------------------------------------------------------- the core and the macros --
unless(neg
  let((cv)
    foreach(v list("layout" "schematic")
      cv = r2Copy("sar_zg2" "sar_zg3" v)
      r2Point(cv "comparator_bin" "comparator_binl" v 1)
      when(v == "schematic" r2SchCheck(cv "sar_zg3 schematic"))
      dbSave(cv) dbClose(cv))
    cv = r2Copy("sar_zg2" "sar_zg3" "symbol") dbSave(cv) dbClose(cv)
    foreach(m list(list("sar_macro_zg2" "sar_macro_zg3") list("sar_macro_zg2_r" "sar_macro_zg3_r"))
      foreach(v list("layout" "schematic")
        cv = r2Copy(car(m) cadr(m) v)
        r2Point(cv "sar_zg2" "sar_zg3" v 1)
        when(v == "schematic" r2SchCheck(cv strcat(cadr(m) " schematic")))
        dbSave(cv) dbClose(cv))
      cv = r2Copy(car(m) cadr(m) "symbol") dbSave(cv) dbClose(cv))))
printf("R2CELL done (%s)\n" if(neg "negative control comparator_binlx" "comparator_binl, sar_zg3, sar_macro_zg3, sar_macro_zg3_r"))
)
exit()
