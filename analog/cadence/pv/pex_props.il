; =====================================================================
; pex_props.il -- run by run_pex.sh between Quantus and the netlister.
;
; Quantus fills the MOS instances of the extracted view from two places:
; l and w are measured on the layout; fw (the finger width, which is what
; the Spectre netlist prints as "w"), as, ad, ps and pd are copied from
; the schematic instance of the same name. For that copy Quantus opens
; each cell's view called "schematic", whatever view the LVS netlist was
; made from. A cell whose LVS view is another one (bootstrap_sw:
; schematic_hv) then gets the other view's sizes: the sampling transistor
; was netlisted at 1 um a finger where the layout, the CDL and the LVS
; have 2.5 um.
;
; This pass walks every MOS of the extracted view to its schematic
; instance through the views the LVS netlister recorded
; (<LVS run>/ihnl/blockdirmap), copies the five properties from there, and
; fails unless every MOS then carries the finger width extracted from the
; layout.
;
; Env: PEX_LIB PEX_CELL PEX_VIEW PEX_VIEWMAP (the blockdirmap file).
; Prints lines starting PEXPROPS; "PEXPROPS OK" is the success mark.
; =====================================================================
procedure( pexpNum(v)
  cond( (floatp(v) v)
        (fixp(v) float(v))
        (stringp(v) cdfParseFloatString(v))
        (t nil)))

; the finger width the netlister will print: the instance's fw, or the CDF default where none is stored
procedure( pexpEff(i)
  let((c p)
    c = cdfGetInstCDF(i)
    p = when(c cdfFindParamByName(c "fw"))
    pexpNum(if(p p~>value i~>fw))))

procedure( pexpIsMos(i)
  floatp(i~>w) && rexMatchp("fet_" i~>cellName))

; the view the LVS netlist was made from, "schematic" for a cell not in the map
procedure( pexpOpen(lib cell vmap cache)
  let((key cv v)
    key = strcat(lib "/" cell)
    cv = cache[key]
    unless(cv
      v = or(vmap[key] "schematic")
      when(ddGetObj(lib cell v) cv = dbOpenCellViewByType(lib cell v nil "r"))
      cache[key] = or(cv 'none))
    if(cv == 'none nil cv)))

procedure( pexpFind(lib cell path vmap cache)
  let((cur i)
    cur = pexpOpen(lib cell vmap cache)
    while(cur && cdr(path)
      i = dbFindAnyInstByName(cur car(path))
      cur = when(i pexpOpen(i~>libName i~>cellName vmap cache))
      path = cdr(path))
    when(cur dbFindAnyInstByName(cur car(path)))))

procedure( pexpFix(lib cell view mapFile)
  let((cv vmap cache port line f base s sf sp ip changed kinds k
       (nMos 0) (nChg 0) (nNo 0) (nLay 0) (nBad 0))
    vmap = makeTable("vmap" nil)
    cache = makeTable("cache" nil)
    when(mapFile && isFile(mapFile)
      port = infile(mapFile)
      while(gets(line port)
        f = parseString(line " \t\n")
        when(length(f) >= 3 vmap[strcat(car(f) "/" cadr(f))] = caddr(f)))
      close(port))
    cv = dbOpenCellViewByType(lib cell view nil "a")
    unless(cv error("pex_props: cannot open %s/%s/%s for edit" lib cell view))
    kinds = makeTable("kinds" 0)
    foreach(i cv~>instances
      when(pexpIsMos(i)
        nMos = nMos + 1
        base = i~>name
        rexCompile("_[0-9]+__rcx$")
        when(rexExecute(base) base = rexReplace(base "" 1))
        rexCompile("@[0-9]+$")
        when(rexExecute(base) base = rexReplace(base "" 1))
        s = pexpFind(lib cell parseString(base "|") vmap cache)
        sf = when(s pexpNum(s~>fw))
        cond(
          ( !s nNo = nNo + 1 )
          ( sf && abs(sf - i~>w) < 1e-9
            changed = nil
            foreach(p '("fw" "as" "ad" "ps" "pd")
              sp = dbFindProp(s p)
              ip = dbFindProp(i p)
              when(sp && (!ip || ip~>value != sp~>value)
                unless(changed
                  k = sprintf(nil "%s in %s: fw %s -> %s" i~>cellName s~>cellView~>cellName
                              if(dbFindProp(i "fw") dbFindProp(i "fw")~>value "-") s~>fw)
                  kinds[k] = kinds[k] + 1)
                dbReplaceProp(i p sp~>valueType sp~>value)
                changed = t))
            when(changed nChg = nChg + 1) )
          ( t nil ))
        ; whatever the schematic said: the netlisted width is the extracted one
        unless(abs(or(pexpEff(i) 0.0) - i~>w) < 1e-9
          dbReplaceProp(i "fw" "string" sprintf(nil "%gu" i~>w * 1e6))
          nLay = nLay + 1
          printf("PEXPROPS width of %s set from the layout alone (%gu); as/ad/ps/pd left as transferred\n"
                 i~>name i~>w * 1e6))))
    foreach(i cv~>instances
      when(pexpIsMos(i)
        unless(abs(or(pexpEff(i) 0.0) - i~>w) < 1e-9 nBad = nBad + 1)))
    foreach(k kinds printf("PEXPROPS changed %d x %s\n" kinds[k] k))
    printf("PEXPROPS %s/%s/%s: %d MOS; %d given the sizes of the LVS schematic view; %d not found in the schematic; %d set from the layout alone\n"
           lib cell view nMos nChg nNo nLay)
    dbSave(cv)
    dbClose(cv)
    if(nBad == 0 && nMos > 0
      then printf("PEXPROPS OK every MOS is netlisted at its extracted finger width\n")
      else printf("PEXPROPS FAIL %d of %d MOS do not carry their extracted finger width\n" nBad nMos))
    t))

pexpFix(getShellEnvVar("PEX_LIB") getShellEnvVar("PEX_CELL")
        or(getShellEnvVar("PEX_VIEW") "av_extracted") getShellEnvVar("PEX_VIEWMAP"))
exit()
