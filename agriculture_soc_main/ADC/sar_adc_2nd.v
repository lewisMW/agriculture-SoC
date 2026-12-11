// -----------------------------------------------------------------------------
// GENERATED FILE: do not edit. Written by agriculture_soc_main/Wrapper/mk_2nd.py
// from agriculture_soc_main/ADC/sar_adc.v; change that file or the script and run the
// script again (mk_2nd.py --check fails while this copy is stale).
//
// Module sar_adc_2nd: the logic of the SECOND sensing peripheral, which is the
// first one's line for line. The text below is the source's; what differs:
//   - the module name; one or two converters (the blocks of converters 2 and 3
//     below are never built);
//   - converter 0's macro is sar_macro_zg4, converter 1's sar_macro_zg4 (the mirrored
//     cells sar_macro_zg4_r and sar_macro_zg4_r with SAR_ADC_2ND_MIRROR_0 / _1;
//     SAR_ADC_MIRROR_<i> does not act here);
//   - converter 1 takes input pair 1 (vinp[1]/vinn[1]), not pair 0: each
//     converter has an input pair of its own.
//   - an input aux[5:0]: the control bits of the improved macros, three a
//     converter: aux[3i] converter i's zero, aux[3i+2:3i+1] its lift (0: as
//     sar_macro_hv). A converter takes its bits into flops on sar_clk only while
//     it waits (sWait) and does not start, and no instance starts while a changed
//     bit has not been taken (aux_hold in front of the barrier);
//   - converter 0's macro has the pins samplep, samplez and lift[1:0]: aux[0] is
//     its zero bit, taken into the flops afe0_selp / afe0_selz (samplep = sample &
//     selp, samplez = sample & selz; never both), aux[2:1] its lift, taken into the
//     flops afe0_lift;
//   - converter 1's macro has the pins samplep, samplez and lift[1:0]: aux[3] is
//     its zero bit, taken into the flops afe1_selp / afe1_selz (samplep = sample &
//     selp, samplez = sample & selz; never both), aux[5:4] its lift, taken into the
//     flops afe1_lift;
// Everything the text below says of the source's module holds for this one,
// read with those differences.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_adc.v
//
// Synthesisable 8-bit SAR ADC of the sensing peripheral: the digital half of
// the converters around the ADC hard macros sar_macro and sar_macro_hv
// (ASIC_ours/macros/sar_macro, sar_macro_hv: the analog team's core with its
// bootstrapped switches, CDACs, comparator and the SR latch behind it). It has
// dummy_adc's digital interface (clk rstn en cal valid result) plus the
// analog inputs, and replaces dummy_adc in adc_apb_wrapper_rev2.
//
//   clk -> divider -> sar_clk -> u_logic (sarlogic)
//                                  | sample, ctlp/ctln, clkc,
//                                  | trima/trimb (crossed at the macro)
//                                  v
//   vinp/vinn ----------------> u_afe (sar_macro / sar_macro_hv)
//                                  |
//                                  +-- latch_out --> comp of u_logic
//
// Instances (stable names, referenced by sar_adc.sdc and the physical flow).
// In the nanosoc chip this module is
//   u_nanosoc_chip/u_system/u_ss_expansion/u_region_exp/u_ss_accelerator/sensor_wrapper/u_adc
//   sar_clk_reg  the divider's output flop: sar_clk = clk / (2*CLK_DIV)
//   u_logic      sarlogic, the SAR state machine
//                (analog/cadence/sar_adc/sarlogic/functional/verilog.v);
//                Genus may flatten it, and nothing refers inside it
//   u_afe        the ADC hard macro (dont_touch): sampling switches, CDACs,
//                comparator and its latch. latch_out is the decision, 1 when
//                the vp side wins, from the rising edge of the macro's clk
//                until the next one (it holds while clk is low), so it goes
//                straight to sarlogic's comp: there is no latch outside the
//                macro any more (sar_comp_latch, the two-NAND latch the
//                earlier macro sar_afe needed, is not instantiated).
// sar_adc.sdc finds the instances from u_afe, so it also works on a netlist in
// which synthesis has flattened this level (names then become u_adc_<name>).
//
// Several converters (NUM_ADC_INSTANCES, 1..4; design notes in
// extra_adc_instances.md next to this file). Each instance is a sarlogic and
// a macro; the clock divider is shared, so all run on one sar_clk and share
// rstn, en and the supplies. The analog inputs are two pairs,
// vinp[1:0]/vinn[1:0] [this copy: instance i takes pair i, a pair of its own;
// what follows is the first peripheral's]: instance i takes pair i/2 (instances 0 and 1 pair 0,
// instances 2 and 3 pair 1), whatever NUM_ADC_INSTANCES is; with fewer than
// three instances pair 1 is unused. Instance 0 keeps the names above
// (u_logic, u_afe), so with NUM_ADC_INSTANCES = 1 the design is the
// single-ADC one, instance names included. Instance i >= 1 is g_adc[i].u_logic
// and g_adc[i].u_afe.
//
// [this copy: converter 0 is sar_macro_zg4, converter 1 sar_macro_zg4; what follows is the first
// peripheral's.]
// Which macro each instance is: even instances (0, 2) sar_macro, the 1.8 V
// sampling switch; odd instances (1, 3) sar_macro_hv, the 5 V thick-oxide
// switch. So each input pair feeds one converter of each kind, and the two
// switches can be compared on one signal. The two are the same circuit to the
// logic: the same pins, the same trim sense, the same timing.
//
// Mirrored cells. Each macro also exists mirrored (sar_macro_r,
// sar_macro_hv_r: analog pins on the right edge, digital on the left). The
// netlist names one cell per instance and placement cannot swap them, so the
// choice is made here, per instance, by a define the flow can set: with
// SAR_ADC_MIRROR_<i> defined (i = 0..3), instance i is the mirrored cell of its
// kind. Default (none defined): unmirrored everywhere.
//
// How the names are kept. A module chosen per instance inside the g_adc loop
// would need a generate-if there, and that adds a scope: synthesis would name
// the macro g_adc[i].genblk1.u_afe. So the loop g_adc holds each instance's
// sarlogic and wires, and the macro of instance i >= 1 is in a block of its own
// named \g_adc[i] (an escaped identifier). Synthesis names its macro
// g_adc[i].u_afe, as before. In a simulation it is u_adc.\g_adc[i] .u_afe;
// the instance's sarlogic and its wires (ctlp, trima, comp, ...) are still
// u_adc.g_adc[i].<name>.
//
//   inst_en[i]  enables instance i.
//   inst_rst[i] holds instance i's sarlogic in reset (level; its state,
//               valid, result and calibration trim). Nothing else is reset.
//               It is sarlogic's synchronous reset (srst): it acts at the
//               next rising edge of sar_clk (the divider runs meanwhile), and
//               rstn, the asynchronous reset, stays the system's alone, so the
//               reset tree and the scan configuration are as with one ADC.
//               An instance is active when it is enabled and not held in
//               reset. One that is not gets no en (it stays in, or after its
//               current conversion returns to, sWait; or it sits in reset), is
//               left out of the barrier, valid and sample below, and its lane
//               of result reads 0.
//   cal[i]      a level: while it is 1, every conversion instance i starts
//               is a calibration (42 sar_clk instead of 10); sarlogic reads
//               it at each start, so a trigger with en held runs two.
//   result      instance i's result in bits 8*i+7:8*i.
//   valid       all active instances have valid high from a conversion they
//               sampled since they last became active (0 if none is active).
//   sample      (to the divider) any active instance is sampling.
//   Barrier     an instance's en is held low unless every active instance is
//               where it is: all in sWait, or all in sDone (sarlogic reads en
//               only in these two states). One that finishes early (a
//               conversion while another calibrates) so waits in sWait with
//               valid high and its result held, and the others join it there;
//               in step, all start together from sWait or, back to back, from
//               sDone. Mixed sWait/sDone must not start: the one in sWait would
//               drop valid on the edge where the one in sDone raises it, and
//               the combined valid would never rise. With one instance it
//               passes en through in both states.
//
// Comparator trim: crossed at the macro. sarlogic's calibration raises its
// trima to lower the vinp side's threshold (the sense of the earlier macro,
// sar_afe). The core's trima loads its vn side instead, so raising it LOWERS
// the threshold on vp - vn. Each macro therefore gets .trima(<sarlogic
// trimb>) and .trimb(<sarlogic trima>). Uncrossed, the calibration walks the
// trim to its end stop and the codes read about 6 LSB high.
//
// Trim read-back and override (test access). mac_trima/mac_trimb are the
// codes on each macro's trima/trimb pins, instance i in [5i+4:5i], in the
// macro's sense (so mac_trimb is sarlogic's trima, the code its calibration
// found: 16 after reset, 0 or 31 when a calibration ran to an end stop; while
// inst_rst holds the instance, mac_trima reads 31 and mac_trimb 0). With
// trim_ovr_en[i] set, instance i's macro takes trima_ovr/trimb_ovr instead of
// sarlogic's codes, so a calibration that fails in silicon need not cost the
// converter: firmware can set the trims itself. The override is a static
// control from the clk domain, off the decision path (the trim pins carry no
// timing arc in the macro's library): change it only while the converter is
// idle. sarlogic still runs its own calibration when asked; with the override
// on, its result is neither used nor visible here (mac_trima/mac_trimb show the
// override).
//
// Pin registers (the macros' sample, trima and trimb pins). sarlogic makes
// these three combinationally after its flops (trima = trim_val | trim_mask,
// sample decoded from three state bits), and the override mux below adds a
// level. Two flops that change in opposite directions on one edge (trim_val
// falls and trim_mask rises in bit 4 at a calibration's start; all three state
// bits flip from sSample to sCal) can then put a short pulse on a line that
// logically stands still, and no choice of gates removes that. So each of
// these pins is driven by a flop of its own, AFTER the override mux, and by
// nothing else:
//   mac_trima_q_reg[5i+4:5i], mac_trimb_q_reg[5i+4:5i], mac_sample_q_reg[i]
//   (11 flops a converter), on the RISING edge of clk, reset by rstn to what
//   the pins show in reset (trima 31, trimb 0, sample 0).
// Why this edge. sar_clk toggles on the FALLING edge of clk and sarlogic moves
// on sar_clk's rising edge, so the next rising edge of clk comes half a clk
// period later: sar_clk is high there (clkc = ~sar_clk & en low: the
// comparator in reset), and it is half a clk period or more before sar_clk
// falls (the decision), for every half period N >= 1. So every decision sees
// the same values as before, each pin now changes half a clk period AFTER the
// comparator clock falls (not at the same instant, by gate delay), and the
// sampling window is as long as before, half a clk period later at both ends.
// The divider still reads sarlogic's own sample (unchanged), and the read-back
// (mac_trima, mac_trimb) is the registers' output: the codes on the pins.
// ctlp/ctln are NOT registered: they are flop outputs behind one OR (a pulse
// on a driven bottom plate settles; and half a clk period less would be taken
// from every bit's settling time). sample falls half a clk period after the
// edge into sConv and the bit controls first move a whole sar_clk period after
// that edge (sarlogic sets the MSB trial on ENTERING sSample), so the plates
// are still sampled with the MSB trial word; at the start of a sampling the
// words are reset half a clk period BEFORE the switch closes (it used to be
// the same instant).
// PIN_REG_TRIM / PIN_REG_SAMPLE = 0 take a half back out (the pins are then
// driven as before the registers existed). THE CHIP BUILDS WITH PIN_REG_TRIM = 1
// AND PIN_REG_SAMPLE = 0 (the defaults below): a transistor-level comparison of
// the three macro kinds found the start of sampling worse with sample half a
// clk period after the words' reset than with both on one edge, so sample (and
// the second peripheral's samplep / samplez, made from it) is driven exactly as
// in the submitted build: by sarlogic's own decode, with no flop of this file.
// What the text above says about the sample register holds only with
// PIN_REG_SAMPLE = 1 (kept for a bench and a later build; its flops are
// unloaded at 0 and synthesis removes them).
//
// Clocking (constraints in sar_adc.sdc)
//   - sar_clk comes from ONE flop, toggled every N cycles of clk, on the
//     FALLING edge of clk. N is set at run time:
//       clk_div     N for an ordinary half period. 0 selects the CLK_DIV
//                   parameter, so an instance that ties the port to 0 behaves
//                   as before the port existed.
//       sample_div  N while sarlogic's sample output is high (the sampling
//                   state, and calibration); 0 means "as clk_div". It lengthens
//                   the time the sampling switch is closed without slowing the
//                   bit decisions: the sampling state lasts one sar_clk period,
//                   so about 2 * sample_div cycles of clk.
//     Both are static controls from the clk domain (wrapper registers); change
//     them only while the converter is idle. The fastest setting, N = 1, is
//     what sar_adc.sdc constrains. The macros need half a sar_clk period of at
//     least 300 ns (at a 10 MHz clk, N >= 3; the reset value 4 gives 400 ns).
//   - sar_clk is a divided clk, so the two domains are
//     related. Running the divider on the falling edge puts every sar_clk edge
//     half a clk period away from the clk-domain logic: en and cal (clk domain)
//     reach sarlogic with half a period of setup and hold, and the RTL
//     simulation has no same-time-step race between the two domains.
//   - clkc = ~sar_clk & en_co_clk (inside sarlogic) clocks the comparator. The
//     enable changes just after the rising edge of sar_clk, while ~sar_clk is
//     low, so clkc cannot glitch. The comparator decides on the rising edge of
//     clkc (falling edge of sar_clk); latch_out follows a few ns later (the
//     macro's clk-to-latch_out arc: 2 to 5 ns over the corners) and sarlogic
//     samples it on the next rising edge of sar_clk, half a sar_clk period
//     after the decision.
//   - valid and result change on sar_clk. The wrapper synchronises valid into
//     the clk domain (two flops; the state machine takes the second, and a
//     third gives the rising edge on which result is captured); result then
//     holds until the next conversion completes.
//
// Conversion timing (sarlogic, PR #130): sSample + 8 x sConv + sDone = 10
// sar_clk periods back to back, 11 when started from idle; calibration takes
// 1 + 40 + 1. With en still high at sDone the next conversion starts at once,
// so valid is high for one sar_clk period (2*N clk cycles).
//
// Supplies
//   Each macro has three supply pins and no others: vdda (1.8 V analog
//   supply: the sampling switches, the comparator and its latch), vssa (its
//   only ground, and its substrate) and vref (the CDAC reference, the
//   bit-driver inverters' supply; a pin of its own so it can be decoupled on
//   its own). On the chip vdda is the frame's vccd2, vssa its vssd2 and vref
//   the net of pad 15; the macros' vssa must be one net, joined in metal. The
//   logic is on the core rail (vccd1/vssd1), so latch_out crosses from vccd2
//   to vccd1 and clk, sample, ctlp/ctln, trima/trimb the other way; both
//   rails are 1.8 V.
//
//   How the supplies reach the macros: NOT through this module's ports.
//   Synthesis and plain RTL simulation read this file without USE_POWER_PINS
//   and without SAR_AMS, so the module has no supply ports and the u_afe
//   instances no supply connections; the power intent (connect_supply_net on
//   <u_afe>/vdda, vssa, vref) and connect_global_net in the power plan connect
//   the macros' pins, and the powered netlist Innovus writes then carries
//   them. The ports below exist only
//     - with SAR_AMS (the mixed-signal flow): vdda/vssa/vref, driven by
//       sar_ams_shim for the SPICE-bound macros;
//     - with USE_POWER_PINS (a simulation of this RTL with powered models):
//       the same three. Whatever instantiates sar_adc must then drive them:
//       the macros' behavioural model stops the simulation when it is clocked
//       without vdda = 1, vssa = 0 and vref = 1.
//
// Analog inputs
//   vinp[k]/vinn[k] (pair k = instance / 2) [this copy: pair k is instance k's]
//   go straight to the macros' vp/vn
//   and carry no logic. In the chip each pair comes from two analog pads
//   through the hierarchy as ADC_VINP[1:0]/ADC_VINN[1:0]
//   (nanosoc_chip -> nanosoc_system -> nanosoc_ss_expansion ->
//   nanosoc_region_exp -> accelerator_subsystem -> adc_apb_wrapper_rev2).
//   Plain RTL simulation uses the sim-only behavioural model of the macros
//   (ADC/sim/sar_macro_model.v), which makes its own input from parameters
//   and plusargs and ignores these wires.
// -----------------------------------------------------------------------------

// The macros' supply pins: powered simulation, or the AMS flow (see "Supplies" above).
`ifdef USE_POWER_PINS
  `define SAR_ADC_PG
`elsif SAR_AMS
  `define SAR_ADC_PG
`endif

module sar_adc_2nd #(
    parameter CLK_DIV  = 4, // clk cycles per sar_clk half period (>= 1) when the
                            // clk_div port is 0
    parameter DIV_BITS = 8, // width of clk_div, sample_div and the divider
    parameter PIN_REG_TRIM   = 1, // 1: the macros' trima/trimb pins come from flops (header, "Pin registers")
    parameter PIN_REG_SAMPLE = 0, // 1: the macros' sample pin comes from a flop; 0 (the build): as before the registers
    parameter NUM_ADC_INSTANCES = 1 // converters, 1 or 2 (second peripheral)
)(
`ifdef SAR_ADC_PG
    inout  wire       vdda,     // macro supply: sampling switches, comparator, latch
    inout  wire       vssa,     // macro ground and substrate
    inout  wire       vref,     // macro CDAC reference: bit-driver inverters
`endif
    input  wire       clk,      // PCLK
    input  wire       rstn,     // active-low, asynchronous
    input  wire       en,       // start / hold conversions (wrapper_control_2 adc_en)
    input  wire [NUM_ADC_INSTANCES-1:0] cal, // per instance, a level: conversions started while 1 calibrate
    input  wire [DIV_BITS-1:0] clk_div,     // clk cycles per sar_clk half period; 0 = CLK_DIV
    input  wire [DIV_BITS-1:0] sample_div,  // the same while sampling; 0 = as clk_div
    input  wire [NUM_ADC_INSTANCES-1:0] inst_en, // instance enables (static, clk domain)
    input  wire [NUM_ADC_INSTANCES-1:0] inst_rst, // hold instance in reset (level, clk domain)
    input  wire [NUM_ADC_INSTANCES-1:0] trim_ovr_en, // per instance: the macro takes trima_ovr/trimb_ovr
    input  wire [5*NUM_ADC_INSTANCES-1:0] trima_ovr, // override of the macros' trima, instance i in [5i+4:5i]
    input  wire [5*NUM_ADC_INSTANCES-1:0] trimb_ovr, // override of the macros' trimb
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trima, // the codes on the macros' trima pins (read-back)
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trimb, // the codes on the macros' trimb pins
    output wire       valid,    // conversion complete: all enabled instances (sar_clk domain)
    output wire [8*NUM_ADC_INSTANCES-1:0] result, // last results, instance i in [8i+7:8i],
                                // held until the next ones (sar_clk domain)
    input  wire [1:0] vinp,     // analog inputs, + side: pair i is converter i's
    input  wire [1:0] vinn,     // analog inputs, - side
    input  wire [5:0] aux       // control bits of the improved macros (static levels from
                                // the clk domain, 0 at reset), three a converter:
                                // aux[3i] converter i's zero, aux[3i+2:3i+1] its lift
);

    // ------------------------------------------------------------------------
    // Clock divider: sar_clk = clk / (2*N), from one flop (sar_clk_reg) on the
    // falling edge of clk. div_ph is the divider's phase; sar_clk_reg retimes
    // it, so the clock flop's D is plain data rather than its own (clock)
    // output fed back. rstn holds the divider, so sar_clk stands still (low)
    // for as long as rstn is low: sarlogic sees no clock edge during reset and
    // has to be reset asynchronously (sar_adc_tb, section 6).
    //
    // N is div_now: clk_div (or CLK_DIV when that is 0), replaced by sample_div
    // while sample is high and sample_div is not 0. sample comes from sarlogic's
    // state, which changes just after a rising edge of sar_clk, itself launched
    // by a falling edge of clk; the divider reads it on the next falling edge,
    // a full clk period later. The count is compared with >=, so a smaller N
    // taking effect in mid-count ends the half period at once instead of
    // letting the counter run on.
    // ------------------------------------------------------------------------
    wire              sample;                      // any enabled instance sampling, below
    localparam integer DIV_PARAM = (CLK_DIV < 1) ? 1 : CLK_DIV;
    wire [DIV_BITS-1:0] div_base = (clk_div == {DIV_BITS{1'b0}}) ? DIV_PARAM[DIV_BITS-1:0] : clk_div;
    wire [DIV_BITS-1:0] div_now  = (sample && (sample_div != {DIV_BITS{1'b0}})) ? sample_div : div_base;

    reg [DIV_BITS-1:0] div_cnt;
    reg                div_ph;
    reg                sar_clk;

    always @(negedge clk or negedge rstn) begin
        if (!rstn) begin
            div_cnt <= {DIV_BITS{1'b0}};
            div_ph  <= 1'b0;
            sar_clk <= 1'b0;
        end else begin
            sar_clk <= div_ph;
            if ({1'b0, div_cnt} + 1'b1 >= {1'b0, div_now}) begin
                div_cnt <= {DIV_BITS{1'b0}};
                div_ph  <= ~div_ph;
            end else begin
                div_cnt <= div_cnt + 1'b1;
            end
        end
    end

    // ------------------------------------------------------------------------
    // The instances together: barrier, valid, sample, result lanes (header)
    // ------------------------------------------------------------------------
    localparam integer NADC = NUM_ADC_INSTANCES;
    generate
        if (NADC < 1 || NADC > 2) begin : g_bad_num_adc_instances
            // elaboration fails here, in simulation and in synthesis
            NUM_ADC_INSTANCES_must_be_1_or_2 u_error ();
        end
    endgenerate

    wire [NADC-1:0]   inst_valid, inst_sample, inst_wait, inst_done, inst_go;
    wire [8*NADC-1:0] inst_result;
    // inst_rst is each sarlogic's synchronous reset (srst, below); rstn goes
    // to every sarlogic as it is.
    wire [NADC-1:0] inst_act  = inst_en & ~inst_rst;        // takes part in captures
    wire           all_wait = &(inst_wait | ~inst_act);   // inactive ones count as there
    wire           all_done = &(inst_done | ~inst_act);
    // (second peripheral) aux_pend[i]: converter i has a control bit of its improved
    // macro that it has not taken yet (at the macros, below). No instance starts
    // meanwhile: the converter then stays in, or after its conversion returns to,
    // sWait, where it takes the bit on the next edge. An instance that is not
    // active does not hold the others up.
    wire [NADC-1:0] aux_pend;
    wire            aux_hold = |aux_pend;
    assign inst_go = {NADC{en & ~aux_hold}} & inst_act &
                     ((inst_wait & {NADC{all_wait}}) | (inst_done & {NADC{all_done}}));
    // inst_fresh[i]: instance i has sampled since it last became active. An
    // instance that was disabled (inst_en) keeps valid and its last result in
    // sWait; enabled again while a capture waits, it would count as valid with
    // that old result, and when the others finished, the capture would store
    // the old result in its lane. Counted only once fresh, it joins the
    // others' next conversion and its lane is new. inst_act is a
    // clk-domain level, read here on sar_clk like srst and en (half a clk
    // period). One flop per instance.
    reg  [NADC-1:0] inst_fresh;
    always @(posedge sar_clk or negedge rstn) begin
        if (!rstn) inst_fresh <= {NADC{1'b0}};
        else       inst_fresh <= inst_act & (inst_fresh | inst_sample);
    end
    assign valid   = (|inst_act) & (&((inst_valid & inst_fresh) | ~inst_act));
    assign sample  = |(inst_sample & inst_act);
    genvar g;
    generate
        for (g = 0; g < NADC; g = g + 1) begin : g_lane
            assign result[8*g +: 8] = inst_act[g] ? inst_result[8*g +: 8] : 8'h00;
        end
    endgenerate

    // Each instance's connections between its sarlogic and its macro, all
    // instances in one bus each (instance i at [8i+7:8i], [5i+4:5i], [i]):
    // instances i >= 1 have their sarlogic in g_adc[i] and their macro in
    // \g_adc[i] (header, "How the names are kept"), so the two meet here.
    wire [8*NADC-1:0] inst_ctlp, inst_ctln;
    wire [5*NADC-1:0] inst_trima, inst_trimb;  // sarlogic's trim codes (its sense)
    wire [NADC-1:0]   inst_clkc;               // comparator clocks
    wire [NADC-1:0]   inst_comp;               // the macros' latch_out

    // The codes each macro gets: sarlogic's, crossed (header), or the override
    wire [5*NADC-1:0] mac_trima_d, mac_trimb_d;   // in front of the pin registers
    generate
        for (g = 0; g < NADC; g = g + 1) begin : g_trim
            assign mac_trima_d[5*g +: 5] = trim_ovr_en[g] ? trima_ovr[5*g +: 5] : inst_trimb[5*g +: 5];
            assign mac_trimb_d[5*g +: 5] = trim_ovr_en[g] ? trimb_ovr[5*g +: 5] : inst_trima[5*g +: 5];
        end
    endgenerate

    // The pin registers (header, "Pin registers"): the macros' trima, trimb and
    // sample pins, each from a flop of its own on the rising edge of clk, after
    // the override mux. Reset: what the pins show in reset (sarlogic's trima 0
    // and trimb 31, crossed; sample 0). Nothing but buffers may stand between
    // one of these flops and its pin.
    reg  [5*NADC-1:0] mac_trima_q, mac_trimb_q;
    reg  [NADC-1:0]   mac_sample_q;
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            mac_trima_q  <= {5*NADC{1'b1}};
            mac_trimb_q  <= {5*NADC{1'b0}};
            mac_sample_q <= {NADC{1'b0}};
        end else begin
            mac_trima_q  <= mac_trima_d;
            mac_trimb_q  <= mac_trimb_d;
            mac_sample_q <= inst_sample;
        end
    end
    assign mac_trima = (PIN_REG_TRIM != 0) ? mac_trima_q : mac_trima_d;
    assign mac_trimb = (PIN_REG_TRIM != 0) ? mac_trimb_q : mac_trimb_d;
    wire [NADC-1:0] mac_sample = (PIN_REG_SAMPLE != 0) ? mac_sample_q : inst_sample;  // the macros' sample pins

    // ------------------------------------------------------------------------
    // Instance 0: SAR state machine
    // ------------------------------------------------------------------------
    wire       comp;            // the comparator decision: the macro's latch_out
    wire [7:0] ctlp, ctln;
    wire [4:0] trima, trimb;    // sarlogic's trim codes (crossed at the macro)
    wire       clkc;            // comparator clock

    sarlogic u_logic (
        .clk    (sar_clk),
        .rstn   (rstn),
        .srst   (inst_rst[0]),
        .en     (inst_go[0]),
        .comp   (comp),
        .cal    (cal[0]),
        .valid  (inst_valid[0]),
        .result (inst_result[7:0]),
        .sample (inst_sample[0]),
        .ctlp   (ctlp),
        .ctln   (ctln),
        .trima  (trima),
        .trimb  (trimb),
        .clkc   (clkc),
        .in_wait(inst_wait[0]),
        .in_done(inst_done[0])
    );
    assign inst_ctlp[7:0]  = ctlp;
    assign inst_ctln[7:0]  = ctln;
    assign inst_trima[4:0] = trima;
    assign inst_trimb[4:0] = trimb;
    assign inst_clkc[0]    = clkc;
    assign comp            = inst_comp[0];

    // ------------------------------------------------------------------------
    // Instance 0's macro: [this copy: sar_macro_zg4] (pair 0), or mirrored with
    // [this copy: SAR_ADC_2ND_MIRROR_0]
    // ------------------------------------------------------------------------
    // sar_macro_zg4: the zero on the input side AND the common-mode lift, on one macro: the
    // two blocks of sar_macro_z and sar_macro_g as they are, side by side. sample goes
    // to the macro as it is; samplep closes the switch from vp to the P input,
    // samplez the one from vn (the zero); lift[1:0] lifts both top plates once the
    // switches are open. The zero bit (aux[0]) and the two lift bits (aux[2:1]),
    // levels from the clk domain read on sar_clk like en and cal, are taken into four
    // flops on sar_clk only on an edge where this converter waits (sWait); aux_hold
    // keeps it from starting on that edge while any of them differs from its bit.
    // So they change only between two edges at which sample is low: samplep and
    // samplez are never high together, not for a gate delay either; both fall one
    // gate after sample (the macro's rule: both enables after sample); lift stands
    // still through every sampling and conversion. Reset: selp, selz 0 (neither
    // switch closes, and no start), lift 00. With the zero bit 0 and lift 00 the
    // macro is sar_macro_hv behind one more switch a side.
    // sample here is mac_sample[0] (sar_adc.v, "Pin registers"): with PIN_REG_SAMPLE = 0,
    // the build's setting, it is sarlogic's own sample output, as before the pin
    // registers, and the macro's sample pin is that net; with 1 it is the sample
    // pin's own register. Either way samplep / samplez are ONE AND behind the net
    // that drives the sample pin, so that both enables still fall one
    // gate after sample (flops of their own on the same edge would leave the order
    // to clock skew and routing). The AND cannot make a pulse: its other input, selp
    // or selz, moves only on an edge where this converter waits, at least a whole
    // sar_clk period away from any edge of sample.
    reg  afe0_selp, afe0_selz;
    wire afe0_zero = aux[0];
    always @(posedge sar_clk or negedge rstn) begin
        if (!rstn) begin
            afe0_selp <= 1'b0;
            afe0_selz <= 1'b0;
        end else if (inst_wait[0]) begin
            afe0_selp <= ~afe0_zero;
            afe0_selz <=  afe0_zero;
        end
    end
    wire afe0_samplep = mac_sample[0] & afe0_selp;
    wire afe0_samplez = mac_sample[0] & afe0_selz;
    reg  [1:0] afe0_lift;
    always @(posedge sar_clk or negedge rstn) begin
        if (!rstn)              afe0_lift <= 2'b00;
        else if (inst_wait[0])  afe0_lift <= aux[2:1];
    end
    assign aux_pend[0] = inst_act[0] & ((afe0_selz ^ afe0_zero) | ~(afe0_selp ^ afe0_zero)
                                         | (afe0_lift != aux[2:1]));
    `ifdef SAR_AMS
    // (the mixed-signal flow binds the macros to SPICE: their control pins take
    // module-level nets, not a reg or a net declared in a generate block; simulation only)
    wire       afe0_samplep_m = afe0_samplep, afe0_samplez_m = afe0_samplez;
    wire [1:0] afe0_lift_m = afe0_lift;
    wire       afe1_samplep_m, afe1_samplez_m;   // driven in converter 1's block
    wire [1:0] afe1_lift_m;
    `endif
`ifdef SAR_ADC_2ND_MIRROR_0
    sar_macro_zg4_r u_afe (
`else
    sar_macro_zg4 u_afe (
`endif
`ifdef SAR_ADC_PG
        .vdda      (vdda),
        .vssa      (vssa),
        .vref      (vref),
`endif
        .vp        (vinp[0]),            // pair 0
        .vn        (vinn[0]),
        .sample    (mac_sample[0]),      // from its pin register
    `ifdef SAR_AMS
        .samplep   (afe0_samplep_m),
        .samplez   (afe0_samplez_m),
        .lift      (afe0_lift_m),
    `else
        .samplep   (afe0_samplep),
        .samplez   (afe0_samplez),
        .lift      (afe0_lift),
    `endif
        .clk       (inst_clkc[0]),
        .ctlp      (inst_ctlp[7:0]),
        .ctln      (inst_ctln[7:0]),
        .trima     (mac_trima[4:0]),     // sarlogic's trimb (crossed, header) or the override
        .trimb     (mac_trimb[4:0]),
        .latch_out (inst_comp[0])
    );

    // ------------------------------------------------------------------------
    // Instances 1 .. N-1: their SAR state machines, on the same sar_clk, rstn
    // and en; their macros follow below
    // ------------------------------------------------------------------------
    generate
        for (g = 1; g < NADC; g = g + 1) begin : g_adc
            wire       comp;
            wire [7:0] ctlp, ctln;
            wire [4:0] trima, trimb;
            wire       clkc;

            sarlogic u_logic (
                .clk    (sar_clk),
                .rstn   (rstn),
                .srst   (inst_rst[g]),
                .en     (inst_go[g]),
                .comp   (comp),
                .cal    (cal[g]),
                .valid  (inst_valid[g]),
                .result (inst_result[8*g +: 8]),
                .sample (inst_sample[g]),
                .ctlp   (ctlp),
                .ctln   (ctln),
                .trima  (trima),
                .trimb  (trimb),
                .clkc   (clkc),
                .in_wait(inst_wait[g]),
                .in_done(inst_done[g])
            );
            assign inst_ctlp[8*g +: 8]  = ctlp;
            assign inst_ctln[8*g +: 8]  = ctln;
            assign inst_trima[5*g +: 5] = trima;
            assign inst_trimb[5*g +: 5] = trimb;
            assign inst_clkc[g]         = clkc;
            assign comp                 = inst_comp[g];
        end
    endgenerate

    // ------------------------------------------------------------------------
    // The macros of instances 1 .. 3, one block each, named \g_adc[i] so that
    // the netlist names the macro g_adc[i].u_afe (header). [this copy: only
    // instance 1 is built: sar_macro_zg4 on input pair 1; SAR_ADC_2ND_MIRROR_1 picks
    // the mirrored cell.] Trims crossed as for instance 0.
    // ------------------------------------------------------------------------
    generate
        if (NADC > 1) begin : \g_adc[1]
            // sar_macro_zg4: the zero on the input side AND the common-mode lift, on one macro: the
            // two blocks of sar_macro_z and sar_macro_g as they are, side by side. sample goes
            // to the macro as it is; samplep closes the switch from vp to the P input,
            // samplez the one from vn (the zero); lift[1:0] lifts both top plates once the
            // switches are open. The zero bit (aux[3]) and the two lift bits (aux[5:4]),
            // levels from the clk domain read on sar_clk like en and cal, are taken into four
            // flops on sar_clk only on an edge where this converter waits (sWait); aux_hold
            // keeps it from starting on that edge while any of them differs from its bit.
            // So they change only between two edges at which sample is low: samplep and
            // samplez are never high together, not for a gate delay either; both fall one
            // gate after sample (the macro's rule: both enables after sample); lift stands
            // still through every sampling and conversion. Reset: selp, selz 0 (neither
            // switch closes, and no start), lift 00. With the zero bit 0 and lift 00 the
            // macro is sar_macro_hv behind one more switch a side.
            // sample here is mac_sample[1] (sar_adc.v, "Pin registers"): with PIN_REG_SAMPLE = 0,
            // the build's setting, it is sarlogic's own sample output, as before the pin
            // registers, and the macro's sample pin is that net; with 1 it is the sample
            // pin's own register. Either way samplep / samplez are ONE AND behind the net
            // that drives the sample pin, so that both enables still fall one
            // gate after sample (flops of their own on the same edge would leave the order
            // to clock skew and routing). The AND cannot make a pulse: its other input, selp
            // or selz, moves only on an edge where this converter waits, at least a whole
            // sar_clk period away from any edge of sample.
            reg  afe1_selp, afe1_selz;
            wire afe1_zero = aux[3];
            always @(posedge sar_clk or negedge rstn) begin
                if (!rstn) begin
                    afe1_selp <= 1'b0;
                    afe1_selz <= 1'b0;
                end else if (inst_wait[1]) begin
                    afe1_selp <= ~afe1_zero;
                    afe1_selz <=  afe1_zero;
                end
            end
            wire afe1_samplep = mac_sample[1] & afe1_selp;
            wire afe1_samplez = mac_sample[1] & afe1_selz;
            reg  [1:0] afe1_lift;
            always @(posedge sar_clk or negedge rstn) begin
                if (!rstn)              afe1_lift <= 2'b00;
                else if (inst_wait[1])  afe1_lift <= aux[5:4];
            end
            assign aux_pend[1] = inst_act[1] & ((afe1_selz ^ afe1_zero) | ~(afe1_selp ^ afe1_zero)
                                                 | (afe1_lift != aux[5:4]));
            `ifdef SAR_AMS
            assign afe1_samplep_m = afe1_samplep;   // the module-level nets of the mixed-signal flow
            assign afe1_samplez_m = afe1_samplez;
            assign afe1_lift_m = afe1_lift;
            `endif
`ifdef SAR_ADC_2ND_MIRROR_1
            sar_macro_zg4_r u_afe (
`else
            sar_macro_zg4 u_afe (
`endif
`ifdef SAR_ADC_PG
                .vdda      (vdda),
                .vssa      (vssa),
                .vref      (vref),
`endif
                .vp        (vinp[1]),            // pair 1: a pair of its own
                .vn        (vinn[1]),
                .sample    (mac_sample[1]),      // from its pin register
            `ifdef SAR_AMS
                .samplep   (afe1_samplep_m),
                .samplez   (afe1_samplez_m),
                .lift      (afe1_lift_m),
            `else
                .samplep   (afe1_samplep),
                .samplez   (afe1_samplez),
                .lift      (afe1_lift),
            `endif
                .clk       (inst_clkc[1]),
                .ctlp      (inst_ctlp[15:8]),
                .ctln      (inst_ctln[15:8]),
                .trima     (mac_trima[9:5]),     // crossed, or the override
                .trimb     (mac_trimb[9:5]),
                .latch_out (inst_comp[1])
            );
        end
        if (NADC > 2) begin : \g_adc[2]
`ifdef SAR_ADC_MIRROR_2
            sar_macro_r u_afe (
`else
            sar_macro u_afe (
`endif
`ifdef SAR_ADC_PG
                .vdda      (vdda),
                .vssa      (vssa),
                .vref      (vref),
`endif
                .vp        (vinp[1]),            // pair 1
                .vn        (vinn[1]),
                .sample    (mac_sample[2]),      // from its pin register
                .clk       (inst_clkc[2]),
                .ctlp      (inst_ctlp[23:16]),
                .ctln      (inst_ctln[23:16]),
                .trima     (mac_trima[14:10]),     // crossed, or the override
                .trimb     (mac_trimb[14:10]),
                .latch_out (inst_comp[2])
            );
        end
        if (NADC > 3) begin : \g_adc[3]
`ifdef SAR_ADC_MIRROR_3
            sar_macro_hv_r u_afe (
`else
            sar_macro_hv u_afe (
`endif
`ifdef SAR_ADC_PG
                .vdda      (vdda),
                .vssa      (vssa),
                .vref      (vref),
`endif
                .vp        (vinp[1]),            // pair 1
                .vn        (vinn[1]),
                .sample    (mac_sample[3]),      // from its pin register
                .clk       (inst_clkc[3]),
                .ctlp      (inst_ctlp[31:24]),
                .ctln      (inst_ctln[31:24]),
                .trima     (mac_trima[19:15]),     // crossed, or the override
                .trimb     (mac_trimb[19:15]),
                .latch_out (inst_comp[3])
            );
        end
    endgenerate

endmodule

`ifdef SAR_ADC_PG
  `undef SAR_ADC_PG
`endif
