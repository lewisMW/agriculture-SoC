`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_adc.v
//
// Synthesisable 8-bit SAR ADC of the sensing peripheral: the digital half of
// the converter around the sar_afe hard macro (ASIC_ours/macros/sar_afe). It
// has dummy_adc's digital interface (clk rstn en cal valid result) plus the
// two analog inputs, and replaces dummy_adc in adc_apb_wrapper_rev2.
//
//   clk -> divider -> sar_clk -> u_logic (sarlogic)
//                                  | sample, ctlp/ctln, trima/trimb, clkc
//                                  v
//   vinp/vinn ----------------> u_afe (sar_afe macro) -- outp/outn --> u_latch
//                                  ^                                     |
//                                  +-------------- comp <----------------+
//
// Instances (stable names, referenced by sar_adc.sdc and the physical flow).
// In the nanosoc chip this module is
//   u_nanosoc_chip/u_system/u_ss_expansion/u_region_exp/u_ss_accelerator/sensor_wrapper/u_adc
//   sar_clk_reg  the divider's output flop: sar_clk = clk / (2*CLK_DIV)
//   u_logic      sarlogic, the SAR state machine
//                (analog/cadence/sar_adc/sarlogic/functional/verilog.v);
//                Genus may flatten it, and nothing refers inside it
//   u_latch      sar_comp_latch: NAND SR latch of two sky130_fd_sc_hd__nand2_1,
//                u_latch/u_nand_q and u_latch/u_nand_qn (dont_touch)
//   u_afe        sar_afe hard macro: bootstrapped switches, CDACs, comparator
//                (dont_touch). Place it at the bottom-left of the core, with the
//                SAR logic and the latch to its right, next to its right-edge
//                digital pins (see the macro README).
// sar_adc.sdc finds the instance from u_afe, so it also works on a netlist in
// which synthesis has flattened this level (names then become u_adc_<name>);
// u_latch keeps its level because it is dont_touch.
//
// Several converters (NUM_ADC_INSTANCES, 1..4; design notes in
// extra_adc_instances.md next to this file). Each instance is a sarlogic, a
// latch and a macro; the clock divider is shared, so all run on one sar_clk
// and share rstn, en and the supplies. The analog inputs are two pairs,
// vinp[1:0]/vinn[1:0]: instance i takes pair i/2 (instances 0 and 1 pair 0,
// instances 2 and 3 pair 1), whatever NUM_ADC_INSTANCES is; with fewer than
// three instances pair 1 is unused. Instance 0 keeps the
// names above (u_logic, u_latch, u_afe), so with NUM_ADC_INSTANCES = 1 the
// design is the single-ADC one, instance names included. Instance i >= 1 is
// g_adc[i].u_logic, g_adc[i].u_latch, g_adc[i].u_afe.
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
//   cal[i]      instance i's next conversion is a calibration (42 sar_clk
//               instead of 10).
//   result      instance i's result in bits 8*i+7:8*i.
//   valid       all active instances have valid high (0 if none is active).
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
//     what sar_adc.sdc constrains.
//   - sar_clk is a divided clk, so the two domains are
//     related. Running the divider on the falling edge puts every sar_clk edge
//     half a clk period away from the clk-domain logic: en and cal (clk domain)
//     reach sarlogic with half a period of setup and hold, and the RTL
//     simulation has no same-time-step race between the two domains.
//   - clkc = ~sar_clk & en_co_clk (inside sarlogic) clocks the comparator. The
//     enable changes just after the rising edge of sar_clk, while ~sar_clk is
//     low, so clkc cannot glitch. The comparator decides on the rising edge of
//     clkc (falling edge of sar_clk) and sarlogic samples comp on the next
//     rising edge of sar_clk, half a sar_clk period later.
//   - valid and result change on sar_clk. The wrapper synchronises valid into
//     the clk domain (3 flops) and captures result on its synchronised rising
//     edge; result then holds until the next conversion completes.
//
// Conversion timing (sarlogic, PR #130): sSample + 8 x sConv + sDone = 10
// sar_clk periods back to back, 11 when started from idle; calibration takes
// 1 + 40 + 1. With en still high at sDone the next conversion starts at once,
// so valid is high for one sar_clk period (2*N clk cycles).
//
// Supplies
//   The macro has three supply pins and no others: vdda (1.8 V analog supply:
//   the bootstrapped switches AND the comparator), vssa (its only ground, and
//   its substrate) and vref (the CDAC reference, the bit-driver inverters'
//   supply; a pin of its own so it can be decoupled on its own). On the chip
//   vdda is the frame's vccd2, vssa its vssd2 and vref the net of pad 15. The
//   comparator latch's two standard cells are on the core rail like all other
//   logic (vccd1/vssd1), so outp/outn cross from vccd2 to vccd1 and clk,
//   sample, ctlp/ctln, trima/trimb the other way; both rails are 1.8 V.
//
//   How the supplies reach the macro: NOT through this module's ports.
//   Synthesis and plain RTL simulation read this file without USE_POWER_PINS
//   and without SAR_AMS, so the module has no supply ports and the u_afe
//   instance no supply connections; the power intent (connect_supply_net on
//   <u_afe>/vdda, vssa, vref) and connect_global_net in the power plan connect
//   the macro's pins, and the powered netlist Innovus writes then carries
//   them. The ports below exist only
//     - with SAR_AMS (the mixed-signal flow): vdda/vssa/vref, driven by
//       sar_ams_shim for the SPICE-bound macro;
//     - with USE_POWER_PINS (a simulation of this RTL with powered cell
//       models): those three, and vdd/vss for the latch's standard cells.
//       Whatever instantiates sar_adc must then drive all five: the macro's
//       behavioural model stops the simulation when it is clocked without
//       vdda = 1, vssa = 0 and vref = 1.
//
// Analog inputs
//   vinp[k]/vinn[k] (pair k = instance / 2) go straight to the macros and
//   carry no logic. In the chip each pair comes from two analog pads
//   through the hierarchy as ADC_VINP[1:0]/ADC_VINN[1:0]
//   (nanosoc_chip -> nanosoc_system -> nanosoc_ss_expansion ->
//   nanosoc_region_exp -> accelerator_subsystem -> adc_apb_wrapper_rev2).
//   Plain RTL simulation uses the sim-only behavioural model of the macro
//   (ADC/sim/sar_afe_model.v), which makes its own input from parameters and
//   plusargs and ignores these wires.
// -----------------------------------------------------------------------------

// The macro's supply pins: powered simulation, or the AMS flow (see "Supplies" above).
`ifdef USE_POWER_PINS
  `define SAR_ADC_PG
`elsif SAR_AMS
  `define SAR_ADC_PG
`endif

module sar_adc #(
    parameter CLK_DIV  = 4, // clk cycles per sar_clk half period (>= 1) when the
                            // clk_div port is 0
    parameter DIV_BITS = 8, // width of clk_div, sample_div and the divider
    parameter NUM_ADC_INSTANCES = 1 // converters, 1..4 (see the header)
)(
`ifdef USE_POWER_PINS
    inout  wire       vdd,      // core rail: the comparator latch's two cells
    inout  wire       vss,
`endif
`ifdef SAR_ADC_PG
    inout  wire       vdda,     // macro supply: sampling switches and comparator
    inout  wire       vssa,     // macro ground and substrate
    inout  wire       vref,     // macro CDAC reference: bit-driver inverters
`endif
    input  wire       clk,      // PCLK
    input  wire       rstn,     // active-low, asynchronous
    input  wire       en,       // start / hold conversions (wrapper_control_2 adc_en)
    input  wire [NUM_ADC_INSTANCES-1:0] cal, // per instance: next conversion is a calibration
    input  wire [DIV_BITS-1:0] clk_div,     // clk cycles per sar_clk half period; 0 = CLK_DIV
    input  wire [DIV_BITS-1:0] sample_div,  // the same while sampling; 0 = as clk_div
    input  wire [NUM_ADC_INSTANCES-1:0] inst_en, // instance enables (static, clk domain)
    input  wire [NUM_ADC_INSTANCES-1:0] inst_rst, // hold instance in reset (level, clk domain)
    output wire       valid,    // conversion complete: all enabled instances (sar_clk domain)
    output wire [8*NUM_ADC_INSTANCES-1:0] result, // last results, instance i in [8i+7:8i],
                                // held until the next ones (sar_clk domain)
    input  wire [1:0] vinp,     // analog inputs, + side: pair k feeds instances 2k, 2k+1
    input  wire [1:0] vinn      // analog inputs, - side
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
        if (NADC < 1 || NADC > 4) begin : g_bad_num_adc_instances
            // elaboration fails here, in simulation and in synthesis
            NUM_ADC_INSTANCES_must_be_1_to_4 u_error ();
        end
    endgenerate

    wire [NADC-1:0]   inst_valid, inst_sample, inst_wait, inst_done, inst_go;
    wire [8*NADC-1:0] inst_result;
    // inst_rst is each sarlogic's synchronous reset (srst, below); rstn goes
    // to every sarlogic as it is.
    wire [NADC-1:0] inst_act  = inst_en & ~inst_rst;        // takes part in captures
    wire           all_wait = &(inst_wait | ~inst_act);   // inactive ones count as there
    wire           all_done = &(inst_done | ~inst_act);
    assign inst_go = {NADC{en}} & inst_act &
                     ((inst_wait & {NADC{all_wait}}) | (inst_done & {NADC{all_done}}));
    assign valid   = (|inst_act) & (&(inst_valid | ~inst_act));
    assign sample  = |(inst_sample & inst_act);
    genvar g;
    generate
        for (g = 0; g < NADC; g = g + 1) begin : g_lane
            assign result[8*g +: 8] = inst_act[g] ? inst_result[8*g +: 8] : 8'h00;
        end
    endgenerate

    // ------------------------------------------------------------------------
    // Instance 0: SAR state machine
    // ------------------------------------------------------------------------
    wire       comp;            // latched comparator decision
    wire       comp_n;
    wire [7:0] ctlp, ctln;
    wire [4:0] trima, trimb;
    wire       clkc;            // comparator clock
    wire       outp, outn;      // comparator outputs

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

    // ------------------------------------------------------------------------
    // Comparator latch (two sky130 nand2, dont_touch in sar_adc.sdc)
    // ------------------------------------------------------------------------
    sar_comp_latch u_latch (
`ifdef USE_POWER_PINS
        .vdd  (vdd),
        .vss  (vss),
`endif
        .outp (outp),
        .outn (outn),
        .q    (comp),
        .qn   (comp_n)
    );

    // ------------------------------------------------------------------------
    // Analog front end: the sar_afe hard macro
    // ------------------------------------------------------------------------
    sar_afe u_afe (
`ifdef SAR_ADC_PG
        .vdda   (vdda),
        .vssa   (vssa),
        .vref   (vref),
`endif
        .vinp   (vinp[0]),
        .vinn   (vinn[0]),
        .sample (inst_sample[0]),
        .clk    (clkc),
        .ctlp   (ctlp),
        .ctln   (ctln),
        .trima  (trima),
        .trimb  (trimb),
        .outp   (outp),
        .outn   (outn)
    );

    // ------------------------------------------------------------------------
    // Instances 1 .. N-1: the same three blocks, on the same sar_clk, rstn,
    // cal, inputs and supplies
    // ------------------------------------------------------------------------
    generate
        for (g = 1; g < NADC; g = g + 1) begin : g_adc
            wire       comp, comp_n;
            wire [7:0] ctlp, ctln;
            wire [4:0] trima, trimb;
            wire       clkc;
            wire       outp, outn;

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

            sar_comp_latch u_latch (
`ifdef USE_POWER_PINS
                .vdd  (vdd),
                .vss  (vss),
`endif
                .outp (outp),
                .outn (outn),
                .q    (comp),
                .qn   (comp_n)
            );

            // STUB: the analog front end of instance g. Every instance uses
            // sar_afe until the other topologies' macros exist; select them
            // here by index (if (g == 1) <macro> u_afe (...); else ...), with
            // the same pins.
            sar_afe u_afe (
`ifdef SAR_ADC_PG
                .vdda   (vdda),
                .vssa   (vssa),
                .vref   (vref),
`endif
                .vinp   (vinp[g / 2]),   // pair g/2
                .vinn   (vinn[g / 2]),
                .sample (inst_sample[g]),
                .clk    (clkc),
                .ctlp   (ctlp),
                .ctln   (ctln),
                .trima  (trima),
                .trimb  (trimb),
                .outp   (outp),
                .outn   (outn)
            );
        end
    endgenerate

endmodule

`ifdef SAR_ADC_PG
  `undef SAR_ADC_PG
`endif
