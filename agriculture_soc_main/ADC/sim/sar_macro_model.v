`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_macro_model.v -- SIMULATION ONLY. Never list it in a synthesis filelist:
// Genus takes the cells from the .lib files in ASIC_ours/macros/sar_macro and
// ASIC_ours/macros/sar_macro_hv.
//
// Behavioural model of the ADC hard macros built on the analog team's core
// sar_adc/sar: sar_macro (1.8 V sampling switch) and sar_macro_hv (5 V
// switch). To the digital design the two are the same circuit; sar_macro_hv
// below is sar_macro under the other name, and so are the mirrored cells
// sar_macro_r and sar_macro_hv_r. Port lists as the macros' stubs
// (ASIC_ours/macros/sar_macro*/<cell>.v). The model of the earlier macro,
// sar_afe (sar_afe_model.v), stays as it is.
//
// The boundary, against sar_afe's:
//   - inputs vp/vn (sar_afe: vinp/vinn);
//   - one output, latch_out: the core holds the SR latch behind the
//     comparator, with two inverters on each comparator output before it and
//     an output inverter after it (sar_afe exported the comparator's outp/outn
//     and the digital design held the latch, sar_comp_latch). latch_out is the comparator
//     decision, 1 when the vp side wins, held while clk is low;
//   - TRIM SENSE: the core's trima loads its vn-side node, so raising trima
//     LOWERS the decision threshold on vp - vn (favours vp), and trimb the
//     opposite; sar_afe's trima lowered the vinp side. With the tape-out
//     branch's sarlogic the chip must connect .trima(<sarlogic trimb>),
//     .trimb(<sarlogic trima>) at this macro. The model behaves as the core
//     does: with the buses uncrossed a simulation calibrates the wrong way,
//     as the core does (the trim walks to its end and the codes stay offset).
//
// Input. Digital wires cannot carry a voltage: vp/vn are ignored and the
// model makes its own input, as sar_afe_model does, with plusargs prefixed
// sar_macro_ (defaults as sar_ams_shim: sine, VCM 0.9 V, 0.4 V per side, 5 kHz):
//   +sar_macro_mode=<n>  0 sine (default), 1 ramp (sawtooth), 2 dc, 3 external (the testbench
//                        writes vext_p/vext_n)
//   +sar_macro_vcm=<V> +sar_macro_vamp=<V> +sar_macro_fin=<Hz>
//   +sar_macro_vdc=<V>   dc mode: vp - vn
//   +sar_macro_vos=<V>   comparator offset, on the vp side
//   +sar_macro_ramp_lo=<V> +sar_macro_ramp_hi=<V> +sar_macro_ramp_t=<s>
//                        ramp mode: vp - vn from lo to hi in t, repeating
//                        (-1.8, 1.8, 1e-3; ramp_t0, the start in s, is written
//                        hierarchically)
//   +sar_macro_cpar=<x>  top-plate parasitic / CDAC capacitance (0; the
//                        coupled extraction of the core gives about 0.015)
//   +sar_macro_trim_law=<n>  1 (default, TRIM_LAW): the core's law,
//                        ceil(code/2) trim units on each side, VTRIM_UNIT
//                        (2.1 mV, the extraction of the final macros at tt) a
//                        unit: codes 2k-1 and 2k give the same threshold, and
//                        the complementary codes sarlogic drives span about
//                        +/-34 mV; 0: linear, VTRIM_LSB (5 mV) a code on each
//                        side, +/-155 mV (the default until 8 Dec)
//   +sar_macro_vtrim_unit=<v>  VTRIM_UNIT
//   (TRIM_LAW 2 is the law of comparator_bin, the comparator of sar_macro_zg2,
//   which those cells set for themselves: +sar_macro_trim_law does not change
//   it; +sar_macro_bin_law=<n> does, for a control: see sar_macro_zg2 below)
//   +sar_macro_verbose   print every decision
//   +sar_macro_report    print each conversion's code: the first eight
//                        decisions after sample falls, MSB first (sarlogic
//                        sets result bit k when decision k is 1), so a
//                        gate-level run shows what every converter converted
//
// CDAC and comparator as in sar_afe_model: 256 Cu a side; while sample is high
// bottom plate k sits at VREF*(1 - ctl[k]); when sample falls the top plates
// hold vin + VREF*(ctl_sampled - ctl)/(256*(1 + CPAR)) (while sample is high the comparator
// sees the inputs themselves). A clean rising edge of clk starts a decision,
// taken TDEC later if clk has had no edge since:
//     vp side wins  <=>  vtop_p + VOS + vt(trima) > vtop_n + vt(trimb)
// with vt(c) = c*VTRIM_LSB (TRIM_LAW 0) or ceil(c/2)*VTRIM_UNIT (TRIM_LAW 1)
// (TRIM_LAW 2: see sar_macro_zg2 below),
// and latch_out follows it TLATCH after that; a clk pulse shorter than TDEC
// gives no decision and latch_out keeps its value. A clk edge to or from X/Z
// makes latch_out X until the next decision.
//
// The improved macros for converters 4 and 5 (hardening round, 8 Dec) are this
// model under their own names, each with its new control (the core below has
// them as internal regs, zvar/sp_c/sz_c and lift_c, which only the variants'
// modules write; in sar_macro and the four cells above they stay 0 and nothing
// changes):
//   sar_macro_z (and sar_macro_z_r): sar_macro_hv + an on-chip zero. Pins as
//     sar_macro_hv, with sample NOT gated (high for every sampling, zero or
//     not), and two more inputs, active high, that choose what the P array
//     samples: samplep (the vp pad: a normal conversion) and samplez (the vn pad
//     instead: both arrays then hold the same voltage, a true zero at the
//     sensor's own common mode). The logic drives sample = s, samplep = s &
//     ~zero, samplez = s & zero. The model's rule, the macro's owner's:
//       - when sample falls the N plate takes vn, as ever; the P plate takes vp
//         if samplep was high during that sampling, vn (+ VZ_RES, what the
//         switches leave, default 0) if samplez was;
//       - neither high during a sampling: the P plate is NOT refreshed (it keeps
//         what it held) and the model prints "sar_macro_model: ERROR";
//       - both high during a sampling: "sar_macro_model: ERROR", and the
//         decisions are X until the next good sampling;
//       - while sample is high (the calibration clocks the comparator then) the
//         comparator sees vn on the N side and, on the P side, vp, vn or the
//         held plate by the same rule.
//     Parameter ZERO_DEAD = 1 (or +sar_macro_zero_dead): samplez is ignored, as
//     if the pin were stuck at 0: with zero = 1 the P plate is then never
//     refreshed and the code repeats the last conversion's. It is the negative
//     control of a bench that uses the zero (no ERROR line is printed for it,
//     so that the bench's own check has to find it).
//     For a bench, the cell counts its samplings by kind: n_norm, n_zero,
//     n_neither, n_mixed (both pins in turn within one sampling) and n_both
//     (the two pins high at the same instant).
//   sar_macro_zb (and sar_macro_zb_r): sar_macro_z with a booster on the P array's
//     MSB plate; the same pins and, here, the same model under its own names.
//   sar_macro_g (and sar_macro_g_r): sar_macro_hv + a common-mode lift, pins
//     lift[1:0]. Once sample has fallen both top plates are lifted by VREF/4
//     (lift = 01) or VREF/2 (1x); 00 is sar_macro_hv exactly. The differential
//     voltage and the codes do not change; the comparator's common mode does.
//     WHEN the pins act, as in the macro (its reviewer, from the delivered
//     netlist): only while sample is high and for LIFT_HOLD (30 ns) after it
//     falls. The lift of a conversion is the pins' value then; a change later,
//     during the bit trials or while the converter waits, moves nothing and
//     first acts at the next sampling. The logic must therefore move lift only
//     while the converter waits. A change while sample is high or within
//     LIFT_HOLD of its falling edge breaks that rule: the model prints
//     "sar_macro_model: ERROR" (once), counts it (the cell's n_lift_bad) and
//     decides X for that conversion (in silicon: one wrong code at most).
//   sar_macro_zg (and sar_macro_zg_r): both of the above on one core, pins of both
//     (lift[1:0], samplep, samplez), each rule as it is: the sampling by samplep /
//     samplez, then the lift on whatever the plates took (a zero with a lift is
//     both plates at vn + the lift). LIFT_DEAD / +sar_macro_lift_dead: the lift
//     pins ignored (stuck at 00), a bench's control; ZERO_DEAD as sar_macro_z's.
//   sar_macro_zg2 (and sar_macro_zg2_r): the revision of sar_macro_zg with the same
//     pins and the same rules; in the model the one difference is its comparator,
//     comparator_bin (ASIC_ours/macros/sar_macro_zg2/README.md; the law in
//     analog/cadence/pv/README.md, section "comparator_bin"): TRIM_LAW 2, 32 levels.
//     A side's shift is the sum over its code's set bits of the extracted effective
//     weights 9.09, 4.49, 2.21, 1, 0.69 (bits 4..0) times a unit, and the comparator
//     has an offset of its own at the trims' balance (on the vp side); both grow
//     with the common mode of the comparator's inputs at the decision (cm: the two
//     plates' mean, lift included; the inputs' while sample is high, as in a
//     calibration). WHERE THE FIGURES COME FROM: the trim cell's own extracted table,
//     i.e. comparator_bin alone, extracted, at the typical corner (tt 27 C 1.8 V),
//     its threshold bisected at each of the logic's 32 complementary codes at two
//     common modes, 0.9 and 1.2 V (analog/cadence/pv/README.md, "comparator_bin";
//     ends +34.1 / -38.3 mV at 0.9 V, +66.0 / -73.7 mV at 1.2 V). The unit and the
//     offset are the least-squares fit of the law (the weights fixed) to those
//     thresholds: VTRIM2_U09 2.048 mV and VTRIM2_VOS09 +2.03 mV at 0.9 V, VTRIM2_U12
//     3.957 mV and VTRIM2_VOS12 +3.68 mV at 1.2 V (largest error against the measured
//     thresholds 0.44 / 0.87 mV). BETWEEN the two common modes the model
//     INTERPOLATES linearly in cm; BEYOND them it HOLDS the nearer end value (nothing
//     is measured below 0.9 V or above 1.2 V; a straight line would reach a zero unit
//     at about 0.6 V). (The unit is quoted elsewhere as about 2.2 / 4.2 mV, from the
//     bit steps; with those and no offset the logic's calibration against a 28.1 mV
//     offset at 1.2 V ends on 21, where the measured thresholds and the macro's own
//     closed-loop runs end on 22; the fit ends on 22.) The own offset is a property of
//     the typical extracted cell, a parameter of its own beside the bench's injected
//     VOS: set VTRIM2_VOS09 / _VOS12 to 0 for a comparator without it. A LIFTED
//     conversion's comparator common mode is neither 0.9 nor 1.2 V (inputs near ground
//     plus VREF/2: about 0.9 V); the macro's builder and its reviewer measured that
//     after a calibration at 1.2 V the lifted conversions read ONE CODE HIGH (the trim
//     corrects less at the lower common mode): this law gives the same sign and size
//     (ADC/tb/sar_adc_2nd_cal_tb.sv, ZC4: 0x81 for 0x80; with the figures held at
//     their 1.2 V values, its control, 0x80). Per instance: parameters of the core, or
//     +sar_macro_vtrim2_u09= / _u12= / _vos09= / _vos12= for all.
//     +sar_macro_bin_law=<n> gives these cells TRIM_LAW n instead (the negative
//     control: 1 is sar_macro_zg's law). The helper drivers are not modelled (they
//     change settling, which the model does not have).
//   sar_macro_zg4 (and sar_macro_zg4_r): sar_macro_zg2 with the comparator's input pair
//     at low threshold and W 2 um, comparator_binw (ASIC_ours/macros/sar_macro_zg4/
//     README.md): the same pins and rules, the same law form (TRIM_LAW 2, the same five
//     weights), ITS OWN figures, fitted the same way to comparator_binw's 32 extracted
//     thresholds at tt 27 C (its builder's table law32_binw_tt27, ends +37.1 / -41.3 mV at
//     0.9 V, +59.8 / -67.0 mV at 1.2 V): unit 2.228 mV and own offset +2.18 mV at 0.9 V,
//     3.600 mV and +3.75 mV at 1.2 V (largest error 0.34 / 0.60 mV); with them the logic's
//     calibration against +28.1 mV ends on 23 at 1.2 V and 27 at 0.9 V, against -40 mV on 6
//     at 1.2 V (the extracted macro's own calibration: 6).
// THE FIGURES PER KIND sit in ONE place each, the block "TRIM-LAW FIGURES BY MACRO KIND"
// just above module sar_macro (one `define a kind; the core's VTRIM2_* defaults are
// sar_macro_zg2's figures, kept equal to that block's for a TRIM_LAW 2 core made without a kind;
// both kinds pass theirs from the block). Two switches for the benches' controls, both for
// every TRIM_LAW 2 cell whatever its kind: compiled with SAR_MACRO_LAW_SWAP each kind
// takes the OTHER kind's figures (sar_macro_zg2 sar_macro_zg4's and the reverse: a bench
// that checks a kind's measured figures must then fail on that kind, by name); the
// run-time +sar_macro_law_cmflat holds each cell's 1.2 V figures at every common mode
// (no common-mode dependence: the lifted conversions after a calibration at 1.2 V then
// read as if calibrated at their own common mode).
// The comparator and the common mode (CM_LAW, +sar_macro_cm_law=1; default 0 =
// off, as the model was until this round): the core's comparator takes longer to
// decide the lower the common mode of its inputs (study adc-cm: 13 ns at 0.70 V,
// 74 ns at 0.60 V, 0.7 us at 0.50 V, 9 us at 0.40 V at tt 27 C). With CM_LAW 1 a
// decision takes TDEC + CM_T70 * exp((0.70 - cm) / CM_EFOLD), cm the mean of the
// two top plates (lift included); if clk falls first there is no decision and
// latch_out keeps its value, as for a short pulse: a converter whose inputs sit
// near ground then gives wrong codes at a 400 ns half period, and right ones
// with the lift or a longer half period. Each such missed decision is counted
// (n_cm_miss) and the first one printed.
// The report (+sar_macro_report) is unchanged; +sar_macro_report_ideal adds the
// ideal code of the sampled input to each line ("... code 0x<cc> ideal 0x<ii>").
//
// Supplies. With USE_POWER_PINS the model has vdda, vssa and vref and reads
// them: at a rising clk edge they must be 1, 0 and 1; otherwise latch_out is X
// and the first such edge prints "sar_macro_model: ERROR" and ends the
// simulation (+sar_macro_supply_nofatal: report and carry on with X).
// -----------------------------------------------------------------------------
`ifndef SAR_AMS
// ---- TRIM-LAW FIGURES BY MACRO KIND (TRIM_LAW 2 cells): the ONE place of each kind's figures.
// unit and own offset (vp side) at a comparator common mode of 0.9 V and of 1.2 V, in V; the
// weights 9.09 / 4.49 / 2.21 / 1 / 0.69 are the law's form (bin_units below), common to both.
//   sar_macro_zg2: comparator_bin, fitted to macro-trim's extracted thresholds (tt 27 C)
`define SAR_MACRO_LAW_ZG2  .VTRIM2_U09(2.048e-3), .VTRIM2_VOS09(2.03e-3), .VTRIM2_U12(3.957e-3), .VTRIM2_VOS12(3.68e-3)
//   sar_macro_zg4: comparator_binw, fitted to its builder's extracted thresholds (tt 27 C)
`define SAR_MACRO_LAW_ZG4  .VTRIM2_U09(2.228e-3), .VTRIM2_VOS09(2.18e-3), .VTRIM2_U12(3.600e-3), .VTRIM2_VOS12(3.75e-3)
`ifdef SAR_MACRO_LAW_SWAP      // a bench's negative control: each kind takes the OTHER kind's figures
`define SAR_MACRO_LAW_OF_ZG2 `SAR_MACRO_LAW_ZG4
`define SAR_MACRO_LAW_OF_ZG4 `SAR_MACRO_LAW_ZG2
`else
`define SAR_MACRO_LAW_OF_ZG2 `SAR_MACRO_LAW_ZG2
`define SAR_MACRO_LAW_OF_ZG4 `SAR_MACRO_LAW_ZG4
`endif
module sar_macro #(
    parameter integer MODE      = 0,
    parameter real    VREF      = 1.8,
    parameter real    VCM       = 0.9,
    parameter real    VAMP      = 0.4,
    parameter real    FIN_HZ    = 5.0e3,
    parameter real    VDC       = 0.0,
    parameter real    VOS       = 0.0,
    parameter real    VTRIM_LSB = 5.0e-3,
    parameter integer TRIM_LAW  = 1,       // 1 the core's (VTRIM_UNIT), 0 linear (VTRIM_LSB)
    parameter real    VTRIM_UNIT = 2.1e-3,  // the extracted final macros: about 2.1 mV a unit
    parameter real    VTRIM2_U09   = 2.048e-3, // TRIM_LAW 2 (comparator_bin): the unit at a common mode of 0.9 V
    parameter real    VTRIM2_U12   = 3.957e-3, //   and at 1.2 V (fitted to the extracted thresholds; see sar_macro_zg2)
    parameter real    VTRIM2_VOS09 = 2.03e-3,  //   its own offset at the trims' balance, vp side, at 0.9 V
    parameter real    VTRIM2_VOS12 = 3.68e-3,  //   and at 1.2 V
    parameter real    RAMP_LO   = -1.8,
    parameter real    RAMP_HI   = 1.8,
    parameter real    RAMP_T    = 1.0e-3,
    parameter real    CPAR      = 0.0,
    parameter real    TDEC      = 2.3,     // ns, clk rise -> decision
    parameter real    TLATCH    = 0.5,     // ns, decision -> latch_out through the
                                           // buffers, latch and driver: TDEC + TLATCH
                                           // = about the .lib's tt arc (3.1 / 2.9 ns)
    parameter integer CM_LAW    = 0,       // 1: the decision time depends on the common mode
    parameter real    CM_T70    = 13.0,    // ns, the extra decision time at a common mode of 0.70 V
    parameter real    CM_EFOLD  = 0.047,   // V of common mode per factor e of decision time
    parameter real    VZ_RES    = 0.0,     // V, sar_macro_z: what its zero leaves on vp - vn
    parameter real    LIFT_HOLD = 30.0     // ns, sar_macro_g: after sample falls its lift pins still act this long
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,       // ignored (see "Input")
    input  wire       vn,       // ignored
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out
);
`ifdef USE_POWER_PINS
    wire      sup_ok = (vdda === 1'b1) && (vssa === 1'b0) && (vref === 1'b1);
`else
    wire      sup_ok = 1'b1;
`endif
    reg       q;                 // the latch
    reg       sup_bad, sup_nofatal, verbose, sample_q, clk_q, armed;
    reg       report;            // +sar_macro_report
    reg [7:0] conv_code;         // decisions of the conversion under way
    integer   conv_bits, n_conv;
    integer   mode, n_samples, n_decisions, n_sup_err, gen, trim_law;
    real      vref_v, vcm, vamp, fin_hz, vdc, vos, vtrim_lsb, vtrim_unit;
    real      vt2_u09, vt2_u12, vt2_vos09, vt2_vos12, cm_trim;   // TRIM_LAW 2; cm_trim: the common mode it is taken at
    reg       law_cmflat;        // +sar_macro_law_cmflat: TRIM_LAW 2's 1.2 V figures at every common mode (a control)
    real      ramp_lo, ramp_hi, ramp_t, ramp_t0, cpar;
    real      vext_p, vext_n, vsp, vsn, vtp, vtn;
    reg [7:0] csp, csn;
    // the variants' controls: written only by sar_macro_z* (zvar: the cell is one;
    // sp_c, sz_c: its samplep and samplez pins; zdead: its ZERO_DEAD)
    // and sar_macro_g* (gvar: the cell is one; lift_c: its lift pins; lift_q: the lift
    // the macro has taken, the pins as they stood at the last sampling); 0 in every other cell
    reg       zvar = 1'b0, sp_c = 1'b0, sz_c = 1'b0, zdead = 1'b0;
    reg       sp_seen, sz_seen, p_bad, z_err_none, z_err_both;
    reg [1:0] lift_c = 2'b00, lift_q = 2'b00, lift_prev = 2'b00;
    reg       gvar = 1'b0, g_fell = 1'b0, g_bad = 1'b0, g_err = 1'b0, g_sq = 1'b0;
    integer   n_glift_bad;
    real      lift_hold, g_trise, g_tfall;
    reg       report_ideal;
    integer   cm_law, n_cm_miss, n_zero, ideal_code;
    integer   n_znorm, n_zneither, n_zmixed, n_zboth;   // sar_macro_z's samplings by kind, for a bench
    real      cm_t70, cm_efold, vz_res, cm_now, t_dec, vn_now;

    assign latch_out = (sup_ok && !sup_bad) ? q : 1'bx;

    initial begin
        mode = MODE; vref_v = VREF; vcm = VCM; vamp = VAMP; fin_hz = FIN_HZ;
        vdc = VDC; vos = VOS; vtrim_lsb = VTRIM_LSB; trim_law = TRIM_LAW; vtrim_unit = VTRIM_UNIT;
        vt2_u09 = VTRIM2_U09; vt2_u12 = VTRIM2_U12; vt2_vos09 = VTRIM2_VOS09; vt2_vos12 = VTRIM2_VOS12; cm_trim = VCM;
        ramp_lo = RAMP_LO; ramp_hi = RAMP_HI; ramp_t = RAMP_T; ramp_t0 = 0.0; cpar = CPAR;
        vext_p = VCM; vext_n = VCM; vsp = VCM; vsn = VCM; vtp = VCM; vtn = VCM;
        // the latch has no reset: it starts unknown, as in silicon, until the
        // first decision (no bench may read it before that)
        csp = 8'h80; csn = 8'h7f; q = 1'bx; sup_bad = 1'b0;
        sample_q = 1'bx; clk_q = 1'b0; armed = 1'b0; gen = 0;
        n_samples = 0; n_decisions = 0; n_sup_err = 0;
        verbose     = $test$plusargs("sar_macro_verbose");
        report      = $test$plusargs("sar_macro_report");
        conv_code = 8'h00; conv_bits = 8; n_conv = 0;
        sup_nofatal = $test$plusargs("sar_macro_supply_nofatal");
        if ($value$plusargs("sar_macro_mode=%d", mode))   ;
        if ($value$plusargs("sar_macro_vcm=%f",  vcm))    ;
        if ($value$plusargs("sar_macro_vamp=%f", vamp))   ;
        if ($value$plusargs("sar_macro_fin=%f",  fin_hz)) ;
        if ($value$plusargs("sar_macro_vdc=%f",  vdc))    ;
        if ($value$plusargs("sar_macro_vos=%f",  vos))    ;
        if ($value$plusargs("sar_macro_ramp_lo=%f", ramp_lo)) ;
        if ($value$plusargs("sar_macro_ramp_hi=%f", ramp_hi)) ;
        if ($value$plusargs("sar_macro_ramp_t=%f",  ramp_t))  ;
        if ($value$plusargs("sar_macro_cpar=%f",    cpar))    ;
        // a comparator_bin cell (TRIM_LAW 2) keeps its law under +sar_macro_trim_law; +sar_macro_bin_law sets it
        if (TRIM_LAW == 2) begin if ($value$plusargs("sar_macro_bin_law=%d", trim_law)) ; end
        else if ($value$plusargs("sar_macro_trim_law=%d", trim_law)) ;
        if ($value$plusargs("sar_macro_vtrim_unit=%f", vtrim_unit)) ;
        if ($value$plusargs("sar_macro_vtrim2_u09=%f", vt2_u09)) ;
        if ($value$plusargs("sar_macro_vtrim2_u12=%f", vt2_u12)) ;
        if ($value$plusargs("sar_macro_vtrim2_vos09=%f", vt2_vos09)) ;
        if ($value$plusargs("sar_macro_vtrim2_vos12=%f", vt2_vos12)) ;
        law_cmflat  = $test$plusargs("sar_macro_law_cmflat");
        sp_seen = 1'b0; sz_seen = 1'b0; p_bad = 1'b0; z_err_none = 1'b0; z_err_both = 1'b0;
        n_cm_miss = 0; n_zero = 0; ideal_code = 0;
        n_znorm = 0; n_zneither = 0; n_zmixed = 0; n_zboth = 0;
        n_glift_bad = 0; lift_hold = LIFT_HOLD; g_trise = 0.0; g_tfall = 0.0;
        cm_law = CM_LAW; cm_t70 = CM_T70; cm_efold = CM_EFOLD; vz_res = VZ_RES;
        report_ideal = $test$plusargs("sar_macro_report_ideal");
        if ($value$plusargs("sar_macro_cm_law=%d", cm_law)) ;
        if ($value$plusargs("sar_macro_vz_res=%f", vz_res)) ;
        $display("sar_macro_model: behavioural %m: mode=%0d vcm=%.3f vamp=%.3f fin=%.1f Hz vdc=%.4f vos=%.4f trim_law=%0d",
                 mode, vcm, vamp, fin_hz, vdc, vos, trim_law);
    end

    // TRIM_LAW 2 (comparator_bin): a figure measured at common modes 0.9 and 1.2 V, at cm_trim
    // (linear between the two, the nearer one outside them)
    function real at_cm;
        input real f09, f12;
        real x;
        begin
            x = (cm_trim - 0.9) / 0.3;
            if (x < 0.0) x = 0.0;
            if (x > 1.0) x = 1.0;
            if (law_cmflat) x = 1.0;
            at_cm = f09 + (f12 - f09) * x;
        end
    endfunction
    // its effective weights, bits 4..0: 9.09, 4.49, 2.21, 1, 0.69 units
    function real bin_units;
        input [4:0] c;
        bin_units = (c[4] ? 9.09 : 0.0) + (c[3] ? 4.49 : 0.0) + (c[2] ? 2.21 : 0.0) + (c[1] ? 1.0 : 0.0) + (c[0] ? 0.69 : 0.0);
    endfunction

    // the threshold shift a trim code gives its side (TRIM_LAW 2: at the common mode cm_trim)
    function real vt;
        input [4:0] c;
        vt = (trim_law == 2) ? bin_units(c) * at_cm(vt2_u09, vt2_u12)
           : (trim_law == 1) ? ((c + 1) / 2) * vtrim_unit : c * vtrim_lsb;
    endfunction
    // the comparator's own offset at the trims' balance, vp side (TRIM_LAW 2 only; at cm_trim)
    function real vos_own;
        input integer law;
        vos_own = (law == 2) ? at_cm(vt2_vos09, vt2_vos12) : 0.0;
    endfunction

    function real vdiff_at;            // vp - vn at time t (s)
        input real t;
        real x;
        begin
            if (mode == 0)      vdiff_at = 2.0 * vamp * $sin(6.283185307179586 * fin_hz * t);
            else if (mode == 1) begin
                x = (t - ramp_t0) / ramp_t;
                x = x - $floor(x);
                vdiff_at = ramp_lo + (ramp_hi - ramp_lo) * x;
            end
            else if (mode == 2) vdiff_at = vdc;
            else                vdiff_at = vext_p - vext_n;
        end
    endfunction

    function real vtop;                // held top plate: sampled vs, code cs then c
        input real  vs;
        input [7:0] cs;
        input [7:0] c;
        integer     ics, ic;
        begin
            ics = {24'd0, cs};
            ic  = {24'd0, c};
            vtop = vs + vref_v * (ics - ic) / (256.0 * (1.0 + cpar));
        end
    endfunction

    // the lift of both top plates once the switches are open (sar_macro_g)
    function real vlift;
        input [1:0] l;
        vlift = l[1] ? vref_v / 2.0 : l[0] ? vref_v / 4.0 : 0.0;
    endfunction

    // the ideal code of a sampled vp - vn (the report's "ideal")
    function integer ideal_of;
        input real vd;
        integer c;
        begin
            c = $rtoi($floor(vd / (2.0 * vref_v / 256.0) + 128.0));
            ideal_of = (c < 0) ? 0 : (c > 255) ? 255 : c;
        end
    endfunction

    // bottom plates while the switches are closed
    always @(sample or ctlp or ctln)
        if (sample === 1'b1) begin csp = ctlp; csn = ctln; end

    // sar_macro_z: which of its two P-side switches were on during this sampling
    // (they rise and fall with sample, a few ns either way at gate level)
    always @(sp_c or sz_c or sample) if (zvar && sample === 1'b1) begin
        if (sp_c === 1'b1) sp_seen = 1'b1;
        if (sz_c === 1'b1) sz_seen = 1'b1;
    end
    always @(sp_c or sz_c) if (sp_c === 1'b1 && sz_c === 1'b1) n_zboth = n_zboth + 1;   // at the same instant

    // sar_macro_g: the lift the macro acts on. Its pins act only while sample is high and
    // for lift_hold after it falls (before the first sampling: at any time); a change of the
    // pins outside that moves nothing until the next sampling, and a change inside it (the
    // pins known before it) breaks the logic's rule. One block for both events, with its own
    // record of sample's edges, so that a change at the very instant sample rises is in time
    // and one at the instant it falls is not, in whatever order a simulator takes the two.
    always @(lift_c or sample or gvar) if (gvar) begin
        if (sample !== g_sq) begin
            if (sample === 1'b1) begin g_trise = $realtime; g_bad = 1'b0; end   // a sampling begins
            if (sample === 1'b0 && g_sq === 1'b1) begin g_tfall = $realtime; g_fell = 1'b1; end
            g_sq = sample;
        end
        if (lift_c !== lift_prev) begin
            if ((^lift_prev !== 1'bx) && ((sample === 1'b1 && $realtime > g_trise)
                                          || (sample !== 1'b1 && g_fell && ($realtime - g_tfall) < lift_hold))) begin
                n_glift_bad = n_glift_bad + 1; g_bad = 1'b1;
                if (!g_err) begin
                    g_err = 1'b1;
                    $display("sar_macro_model: ERROR at %0t (%m): lift changed while sample was high or within %0.0f ns of its falling edge (the macro takes its lift then; the logic must move lift only while the converter waits); the decisions of that conversion are X", $time, lift_hold);
                end
            end
            lift_prev = lift_c;
        end
        if (!g_fell || sample === 1'b1 || ($realtime - g_tfall) < lift_hold) lift_q = lift_c;
    end

    // switches open: hold the inputs
    always @(sample) begin
        if (sample === 1'b1 && sample_q !== 1'b1 && zvar) begin   // a sampling begins
            sp_seen = (sp_c === 1'b1); sz_seen = (sz_c === 1'b1);
        end
        if (sample === 1'b0 && sample_q !== 1'b0) begin   // fell (from 1, or from unknown at the start)
            vsn = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at($realtime * 1.0e-9);
            if (!zvar || sample_q !== 1'b1)               // (an ordinary cell; or the fall from unknown at the start)
                vsp = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at($realtime * 1.0e-9);
            else if (sp_seen && sz_seen) begin
                p_bad = 1'b1; n_zmixed = n_zmixed + 1;
                if (!z_err_both) begin
                    z_err_both = 1'b1;
                    $display("sar_macro_model: ERROR at %0t (%m): samplep and samplez were both high during a sampling (the vp and vn pads joined through the two switches); decisions are X until a good sampling", $time);
                end
            end else if (sp_seen) begin                   // a normal conversion: the vp pad
                vsp = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at($realtime * 1.0e-9);
                p_bad = 1'b0; n_znorm = n_znorm + 1;
            end else if (sz_seen) begin                   // the zero: the vn pad on both arrays
                vsp = vsn + vz_res;
                p_bad = 1'b0; n_zero = n_zero + 1;
            end else begin                                // neither: the P plate keeps what it held
                n_zneither = n_zneither + 1;
                if (!zdead && !z_err_none) begin
                    z_err_none = 1'b1;
                    $display("sar_macro_model: ERROR at %0t (%m): neither samplep nor samplez was high during a sampling: the P plate is not refreshed (the logic must raise one of them with sample)", $time);
                end
            end
            n_samples = n_samples + 1;
            ideal_code = ideal_of(vsp - vsn);
        end
        sample_q = sample;
    end

    // comparator + latch. The clk process never waits: a decision is scheduled
    // as an event TDEC after its rising edge and taken only if no clk edge came
    // in between, so every edge is seen (a pulse shorter than TDEC gives no
    // decision; an edge to X/Z in the meantime cancels it).
    integer dec_tok = -1;              // the edge number of a decision now due
    reg     dec_pend = 1'b0;           // CM_LAW: a decision is under way
    reg     q_new;
    always @(clk) begin
        gen = gen + 1;                 // any edge cancels a decision in flight
        // CM_LAW: clk falls before the comparator has decided: no decision, latch_out kept
        if (clk === 1'b0 && clk_q === 1'b1 && dec_pend) begin
            dec_pend = 1'b0;
            n_cm_miss = n_cm_miss + 1;
            if (n_cm_miss == 1)
                $display("sar_macro_model: %0t %m the comparator had not decided when clk fell (common mode %.3f V, it needs %.0f ns): latch_out kept; counted from here on (n_cm_miss)", $time, cm_now, t_dec);
        end
        if (clk === 1'b1 && clk_q === 1'b0) begin
            if (!sup_ok) begin
                n_sup_err = n_sup_err + 1;
                if (n_sup_err == 1) begin
                    $display("sar_macro_model: ERROR at %0t (%m): clocked without its supplies (vdda 1, vssa 0, vref 1 needed); latch_out is X", $time);
                    if (!sup_nofatal) $finish;
                end
            end else if (cm_law == 0)
                dec_tok <= #(TDEC) gen;
            else begin
                // the common mode the comparator sees at this edge sets its decision time
                if (sample === 1'b1) begin
                    cm_now = (mode == 3) ? 0.5 * (vext_p + vext_n) : vcm;
                    // sar_macro_z: its P side is what the two switches choose (as in the decision below)
                    if (zvar && !(sp_c === 1'b1)) begin
                        vn_now = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at($realtime * 1.0e-9);
                        cm_now = (sz_c === 1'b1) ? vn_now + 0.5 * vz_res : 0.5 * (vsp + vn_now);
                    end
                end
                else cm_now = 0.5 * (vtop(vsp, csp, ctlp) + vtop(vsn, csn, ctln)) + vlift(lift_q);
                t_dec = TDEC + cm_t70 * $exp((0.70 - cm_now) / cm_efold);
                if (t_dec > 1.0e9) t_dec = 1.0e9;
                dec_pend = 1'b1;
                dec_tok <= #(t_dec) gen;
            end
        end else if (clk !== 1'b0 && clk !== 1'b1)
            q = 1'bx;
        clk_q = clk;
    end

    always @(dec_tok)
        if (dec_tok == gen && clk === 1'b1) begin
            dec_pend = 1'b0;
            if (sample === 1'b1) begin     // switches closed: the top plates are the inputs
                vtp = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at($realtime * 1.0e-9);
                vtn = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at($realtime * 1.0e-9);
                // sar_macro_z: the P side by its two switches: vp, the vn pad, or the held plate
                if (zvar && !(sp_c === 1'b1)) vtp = (sz_c === 1'b1) ? vtn + vz_res : vsp;
            end else begin
                vtp = vtop(vsp, csp, ctlp) + vlift(lift_q);
                vtn = vtop(vsn, csn, ctln) + vlift(lift_q);
            end
            n_decisions = n_decisions + 1;
            cm_trim = 0.5 * (vtp + vtn);   // the common mode TRIM_LAW 2 is taken at
            q_new = ((zvar && ((sample === 1'b1 && sp_c === 1'b1 && sz_c === 1'b1) || (sample !== 1'b1 && p_bad)))
                     || (g_bad && sample !== 1'b1))
                    ? 1'bx : (vtp + vos + vos_own(trim_law) + vt(trima) > vtn + vt(trimb));
            q <= #(TLATCH) q_new;      // through the buffers, the latch and its driver
            if (sample === 1'b0 && conv_bits < 8) begin
                conv_code = {conv_code[6:0], q_new};
                conv_bits = conv_bits + 1;
                if (conv_bits == 8) begin
                    n_conv = n_conv + 1;
                    if (report && report_ideal)
                        $display("sar_macro_model: %0t %m conversion %0d code 0x%02h ideal 0x%02h", $time, n_conv, conv_code, ideal_code[7:0]);
                    else if (report)
                        $display("sar_macro_model: %0t %m conversion %0d code 0x%02h", $time, n_conv, conv_code);
                end
            end
            if (verbose)
                $display("sar_macro_model: %0t %m vtop_p=%.4f vtop_n=%.4f latch_out=%b", $time, vtp, vtn, q_new);
        end

    // a conversion starts when the switches open
    always @(negedge sample) begin conv_code = 8'h00; conv_bits = 0; end
endmodule

// The macro with the 5 V sampling switch: the same circuit to the digital design.
module sar_macro_hv (
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
endmodule

// The mirrored cells (analog inputs on the right edge, digital pins on the
// left): the same circuits under other names, for an instance the floorplan
// wants mirrored. The netlist names one cell per instance, so each name needs
// a module.
module sar_macro_r (
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
endmodule

// The mirrored 5 V-switch cell.
module sar_macro_hv_r (
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
endmodule

// ---------------------------------------------------------------------------
// The improved macros of the hardening round (converters 4 and 5): the core
// model with its extra control (see the header). sar_macro_z: the on-chip zero.
// sar_macro_g: the common-mode lift. Each with its mirrored cell.
// ---------------------------------------------------------------------------
module sar_macro_z #(
    parameter integer ZERO_DEAD = 0        // 1: samplez ignored (the pin stuck at 0): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    // its samplings by kind, for a bench that looks at the cell (u_afe.n_zero ...): normal, zero, neither
    // pin, both in turn within one sampling, and the times both pins were high at the same instant
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth;
endmodule

module sar_macro_z_r #(
    parameter integer ZERO_DEAD = 0        // 1: samplez ignored (the pin stuck at 0): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    // its samplings by kind, for a bench that looks at the cell (u_afe.n_zero ...): normal, zero, neither
    // pin, both in turn within one sampling, and the times both pins were high at the same instant
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth;
endmodule

// sar_macro_zb (and sar_macro_zb_r): the zero macro with a booster on the P array's MSB plate
// (it cures an error at the bottom of the input range on slow-n fast-p silicon, far below what
// this model resolves): the same pins as sar_macro_z and, in the model's terms, the same cell:
// the two modules below are sar_macro_z's and sar_macro_z_r's text under the other names.
module sar_macro_zb #(
    parameter integer ZERO_DEAD = 0        // 1: samplez ignored (the pin stuck at 0): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    // its samplings by kind, for a bench that looks at the cell (u_afe.n_zero ...): normal, zero, neither
    // pin, both in turn within one sampling, and the times both pins were high at the same instant
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth;
endmodule

module sar_macro_zb_r #(
    parameter integer ZERO_DEAD = 0        // 1: samplez ignored (the pin stuck at 0): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    // its samplings by kind, for a bench that looks at the cell (u_afe.n_zero ...): normal, zero, neither
    // pin, both in turn within one sampling, and the times both pins were high at the same instant
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth;
endmodule

module sar_macro_g (
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift      // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    initial u_core.gvar = 1'b1;
    always @(lift) u_core.lift_c = lift;
    // the times lift moved where it must not (see the header), for a bench at the cell
    wire [31:0] n_lift_bad = u_core.n_glift_bad;
endmodule

module sar_macro_g_r (
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift      // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    initial u_core.gvar = 1'b1;
    always @(lift) u_core.lift_c = lift;
    // the times lift moved where it must not (see the header), for a bench at the cell
    wire [31:0] n_lift_bad = u_core.n_glift_bad;
endmodule

// sar_macro_zg (and sar_macro_zg_r): the zero of sar_macro_z on the core of sar_macro_g, in one
// cell (ASIC_ours/macros/sar_macro_zg/README.md). Pins: sar_macro_hv's, plus samplep and samplez
// (sar_macro_z's) and lift[1:0] (sar_macro_g's); sample NOT gated. In the model both variants'
// rules act on the one core, each as it is in its parent's module:
//   - the sampling is sar_macro_z's: when sample falls the N plate takes vn, the P plate vp if
//     samplep was high during the sampling, the vn pad (+ VZ_RES) if samplez was; neither or both
//     is an ERROR, as there;
//   - the lift is sar_macro_g's, applied after the sampling to whatever the plates took: taken at
//     the sampling (LIFT_HOLD), a change while sample is high or within LIFT_HOLD of its fall an
//     ERROR and X for that conversion, as there;
//   - together: a zero with a lift is both plates at vn + the lift. With CM_LAW on, a zero with
//     lift 1x and vn at ground decides at a common mode of VREF/2 and reads mid-scale; the same
//     with lift 00 decides at a common mode of 0 V and misses its decisions (the bench's control).
// Parameters ZERO_DEAD (or +sar_macro_zero_dead): samplez ignored, as in sar_macro_z; LIFT_DEAD
// (or +sar_macro_lift_dead): the lift pins ignored, as if stuck at 00 (a bench's control that the
// lift reaches the cell; no ERROR line is printed for either). The counters of both parents.
module sar_macro_zg #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

module sar_macro_zg_r #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

// sar_macro_zg2 / sar_macro_zg2_r: sar_macro_zg's text on comparator_bin's trim law (TRIM_LAW 2; see the header).
// A later kind with the same pins and logic is these two modules again under its name, with the TRIM_LAW of
// ITS comparator (2 if it is comparator_bin; a new law if not).
module sar_macro_zg2 #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro #(.TRIM_LAW(2), `SAR_MACRO_LAW_OF_ZG2) u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

module sar_macro_zg2_r #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro #(.TRIM_LAW(2), `SAR_MACRO_LAW_OF_ZG2) u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

// sar_macro_zg4 / sar_macro_zg4_r: sar_macro_zg2's text on comparator_binw (TRIM_LAW 2 with ITS OWN figures: the
// block "TRIM-LAW FIGURES BY MACRO KIND" above module sar_macro; see the header).
module sar_macro_zg4 #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro #(.TRIM_LAW(2), `SAR_MACRO_LAW_OF_ZG4) u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

module sar_macro_zg4_r #(
    parameter integer ZERO_DEAD = 0,       // 1: samplez ignored (the pin stuck at 0): a bench's negative control
    parameter integer LIFT_DEAD = 0        // 1: lift ignored (the pins stuck at 00): a bench's negative control
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,
    inout  wire       vref,
    inout  wire       vssa,
`endif
    input  wire       vp,
    input  wire       vn,
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       latch_out,
    input  wire [1:0] lift,     // common-mode lift once sample has fallen: 01 VREF/4, 1x VREF/2 (taken at the sampling)
    input  wire       samplep,  // with sample: the P array samples the vp pad (a normal conversion)
    input  wire       samplez   // with sample: the P array samples the vn pad instead (the zero)
);
    sar_macro #(.TRIM_LAW(2), `SAR_MACRO_LAW_OF_ZG4) u_core (
`ifdef USE_POWER_PINS
        .vdda(vdda), .vref(vref), .vssa(vssa),
`endif
        .vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
        .trima(trima), .trimb(trimb), .latch_out(latch_out));
    reg zdead, ldead;
    initial begin
        zdead = (ZERO_DEAD != 0) || $test$plusargs("sar_macro_zero_dead");
        ldead = (LIFT_DEAD != 0) || $test$plusargs("sar_macro_lift_dead");
        u_core.zvar = 1'b1; u_core.zdead = zdead;
        u_core.gvar = 1'b1;
    end
    always @(samplep) u_core.sp_c = samplep;
    always @(samplez) u_core.sz_c = zdead ? 1'b0 : samplez;
    always @(lift)    u_core.lift_c = ldead ? 2'b00 : lift;
    wire [31:0] n_norm = u_core.n_znorm, n_zero = u_core.n_zero, n_neither = u_core.n_zneither,
                n_mixed = u_core.n_zmixed, n_both = u_core.n_zboth, n_lift_bad = u_core.n_glift_bad;
endmodule

`endif
