# -----------------------------------------------------------------------------
# FSM/makefile - sampling FSM (module wrapper_control_2) unit benches (no ARM IP).
#   make        wrapper_control_2_tb    hand-driven adc_valid handshake
#   make seq    wrapper_control_seq_tb  sequencing / coverage / random, FSM-1..4
#               Both run on the FSM the present chip builds, FSM/wrapper_control.v
#               (the first team's state machine carried forward); the 2026 FSM:
#               make SENS_CFG=ref2026 all seq   (or FSM_RTL=./wrapper_control_2.v)
#   make orig   the first state machine and its own bench as at d46e869, run
#               from git history (../verif/first_team, target fsm)
#   make equiv  the two equivalence checks between FSM/wrapper_control.v and
#               FSM/wrapper_control_2.v (renamed copies wc_v1core / wc_2026 in
#               the build directory; benches in equiv/):
#     make equiv-states  exhaustive comparison of the reachable states of the
#               product machine (equiv/bfs.cpp, Verilator C++): every input and
#               an asynchronous reset from every reachable state, outputs and the
#               state/counter/flag correspondence compared; mode 0 (the FIFO
#               fills only by the FSM's writes, as in the wrapper): no difference
#               allowed; mode 1 (FIFO free): none before the first write with the
#               FIFO full, the documented difference. EQ_TMOS: CONV_TIMEOUT values.
#     make equiv-rand    random co-simulation (equiv/eq_rand_tb.sv): asynchronous
#               resets including glitches, outputs and internal registers
#               compared three times a cycle; EQ_RAND_TMOS, EQ_SEEDS, EQ_CYCLES.
# Explicit lists (do NOT glob - the dir holds several testbenches and both
# files of module wrapper_control_2). One core / BUILD_ROOT: ../verif/block_tb.mk.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

ALL_FILES = ./wrapper_control_2_tb.v $(FSM_RTL)
SEQ_FILES = ./wrapper_control_seq_tb.v $(FSM_RTL) ../Dummy/dummy_adc.v

EQ_DIR       = $(OBJ)/fsm_equiv
EQ_TMOS     ?= 1 2 3 4 7 13 60 1344
EQ_RAND_TMOS ?= 1 2 13 1344
EQ_SEEDS    ?= 1 2 3
EQ_CYCLES   ?= 1000000
EQ_VL        = $(VERILATOR) -Wno-fatal -Wno-lint -Wno-style -DSIMULATION

.PHONY: all seq orig equiv equiv-copies equiv-states equiv-rand clean

all:
	$(call tb_run,fsm,wrapper_control_2_tb,$(ALL_FILES),--trace,)

seq:
	$(call tb_run,fsm_seq,wrapper_control_seq_tb,$(SEQ_FILES) $(SVA_FILE),--trace --assert -DSVA_FSM_UNIT,)

# The 2025 bench prints "Test Case N Failed" for a failure and nothing for a
# pass. Verilator only, as the first team ran it: under an event-driven
# simulator (Icarus, Xcelium) the machine's `adc_enable = 1;` (blocking) is
# overridden by the default `adc_enable <= 1'b0;` (non-blocking) and Test Case 1
# fails, a simulation/synthesis mismatch that FSM/wrapper_control.v corrects.
orig:
	$(MAKE) -C ../verif/first_team fsm

equiv: equiv-states equiv-rand

# Both files declare module wrapper_control_2: renamed copies for one build.
equiv-copies:
	@mkdir -p $(EQ_DIR)
	sed 's/^module wrapper_control_2 #(/module wc_2026 #(/'   ./wrapper_control_2.v > $(EQ_DIR)/wc_2026.v
	sed 's/^module wrapper_control_2 #(/module wc_v1core #(/' ./wrapper_control.v   > $(EQ_DIR)/wc_v1core.v
	@grep -q '^module wc_2026 ' $(EQ_DIR)/wc_2026.v && grep -q '^module wc_v1core ' $(EQ_DIR)/wc_v1core.v

equiv-states: equiv-copies
	@np=0; nf=0; for t in $(EQ_TMOS); do \
	    ( $(RUN_LIMITED) $(EQ_VL) --cc --exe --build -j $(JOBS) -O3 -GTMO=$$t --Mdir $(EQ_DIR)/obj_bfs_$$t \
	        --top prod -o Vbfs equiv/prod.sv $(EQ_DIR)/wc_2026.v $(EQ_DIR)/wc_v1core.v $(CURDIR)/equiv/bfs.cpp ) \
	        > build_fsm_bfs_$$t.log 2>&1 || { tail -20 build_fsm_bfs_$$t.log; exit 1; }; \
	    for m in 0 1; do \
	        $(EQ_DIR)/obj_bfs_$$t/Vbfs $$m 2>/dev/null > run_fsm_bfs_$${t}_$$m.log; \
	        l="$$(grep '^=== BFS' run_fsm_bfs_$${t}_$$m.log)"; echo "TMO $$t $$l"; \
	        if echo "$$l" | grep -q ' 0 output mismatches, 0 relation breaks'; then np=$$((np+1)); \
	        else nf=$$((nf+1)); grep -E 'MISMATCH|BROKEN' run_fsm_bfs_$${t}_$$m.log | head -5; fi; \
	    done; \
	    rm -rf $(EQ_DIR)/obj_bfs_$$t; \
	done; echo "=== FSM-EQUIV-STATES: $$np PASSED, $$nf FAILED ==="; [ $$nf = 0 ]

equiv-rand: equiv-copies
	@np=0; nf=0; for m in 0 1; do for t in $(EQ_RAND_TMOS); do \
	    ( $(RUN_LIMITED) $(EQ_VL) --binary --timing -j $(JOBS) --output-groups 20 -CFLAGS -O1 -GMODE=$$m -GTMO=$$t \
	        --Mdir $(EQ_DIR)/obj_rand_$${m}_$$t --top eq_rand_tb -o Vr equiv/eq_rand_tb.sv \
	        $(EQ_DIR)/wc_2026.v $(EQ_DIR)/wc_v1core.v ) > build_fsm_eqrand_$${m}_$$t.log 2>&1 \
	        || { tail -20 build_fsm_eqrand_$${m}_$$t.log; exit 1; }; \
	    for s in $(EQ_SEEDS); do \
	        $(EQ_DIR)/obj_rand_$${m}_$$t/Vr +seed=$$s +cycles=$(EQ_CYCLES) > run_fsm_eqrand_$${m}_$${t}_$$s.log 2>&1; \
	        l="$$(grep '^=== EQUIV-RAND' run_fsm_eqrand_$${m}_$${t}_$$s.log)"; echo "$$l"; \
	        if echo "$$l" | grep -q ' 0 output mismatches, 0 internal mismatches' && \
	           { [ $$m = 1 ] || echo "$$l" | grep -q 'SIGNAL_FIFO_FULL entries 0,'; }; then np=$$((np+1)); \
	        else nf=$$((nf+1)); grep -E 'EQUIV (MISMATCH|INTERNAL)' run_fsm_eqrand_$${m}_$${t}_$$s.log | head -5; fi; \
	    done; \
	    rm -rf $(EQ_DIR)/obj_rand_$${m}_$$t; \
	done; done; echo "=== FSM-EQUIV-RAND: $$np PASSED, $$nf FAILED ==="; [ $$nf = 0 ]

clean:
	rm -rf $(OBJ)/obj_fsm* $(EQ_DIR) obj_dir build_*.log run_fsm_*.log waveform.vcd
