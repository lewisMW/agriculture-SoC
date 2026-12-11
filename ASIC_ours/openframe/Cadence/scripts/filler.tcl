# Filler recipe: the whole free core tiled with sky130_ef_sc_hd__decap_40_12, the gaps
# under its 12 sites with the same family's diffusion-only fill (sky130_ef_sc_hd__fill_8,
# _4) and the last one or two sites with plain fill (sky130_fd_sc_hd__fill_2, _1).
# The list and the procs are config.tcl's (of_fill_cells, of_add_fill, of_is_fill_cell),
# so that route_drc.tcl refills with the same cells after its repairs.
#
# Why (ChipFoundry's review of an earlier submission, 9 Dec): that chip failed the
# front-end density rules exactly where this script used to put its decaps. The old
# recipe (sky130_fd_sc_hd__decap_12 .. _3 over 40 % of the free space, plain fill_*,
# which holds no diffusion or poly, in the rest) left the decaps in vertical strips:
# poly per 700 um window (step 70 um) measured 25.6-46.0 % against 8-38 % (1,067 of
# 2,730 windows too high), diffusion + tap (FOM) 20.0-44.0 % against 28-62 % (1,289
# windows too low), and per 2000 um window 25.1-38.3 % (20 windows too low). Their
# advice: the ef decap_40_12, filling the entire area. Per cell area (from the PDK's
# layout): ef decap_40_12 poly 28.8 %, FOM 49.7 %; fd decap_12 poly 72.0 %, FOM 49.7 %;
# ef fill_8 / fill_4 poly 0, FOM 56.9 / 51.7 %; fd fill_* nothing but n-well.
# (Earlier history: fill_* alone failed the low-density rules, 23 Sep; fd decaps
# everywhere failed the poly maximum at up to 64.5 %, 1157 windows.)
#
# The decaps contain transistors, so the LVS netlist includes physical instances
# (write_netlist -include_phys_inst); the ef cells have no Liberty view (physical only,
# CLASS CORE SPACER; their LEF is in config.tcl's BASE_LEF, their layout in the
# standard-cell GDS, their netlists in the PDK's spice directory, which the chip LVS
# source takes, ../../Cadence/signoff/chip_lvs_src.py).
of_add_fill DECAP
check_filler > check_filler.log
of_add_fill FILLER -fix_drc

# add_filler_gaps 0.8 -effort high
# Not after routing: it refine-places cells to close small gaps, and here, after
# route_design, it moved 2,376 routed cells by up to 9.6 um without rerouting them,
# leaving ~19,500 check_drc violations (li1/met1 shorts at the moved pins). The fillers
# above fill every gap down to one site anyway.
