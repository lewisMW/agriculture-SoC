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
// with vt(c) = c*VTRIM_LSB (TRIM_LAW 0) or ceil(c/2)*VTRIM_UNIT (TRIM_LAW 1),
// and latch_out follows it TLATCH after that; a clk pulse shorter than TDEC
// gives no decision and latch_out keeps its value. A clk edge to or from X/Z
// makes latch_out X until the next decision.
//
// Supplies. With USE_POWER_PINS the model has vdda, vssa and vref and reads
// them: at a rising clk edge they must be 1, 0 and 1; otherwise latch_out is X
// and the first such edge prints "sar_macro_model: ERROR" and ends the
// simulation (+sar_macro_supply_nofatal: report and carry on with X).
// -----------------------------------------------------------------------------
`ifndef SAR_AMS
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
    parameter real    RAMP_LO   = -1.8,
    parameter real    RAMP_HI   = 1.8,
    parameter real    RAMP_T    = 1.0e-3,
    parameter real    CPAR      = 0.0,
    parameter real    TDEC      = 2.3,     // ns, clk rise -> decision
    parameter real    TLATCH    = 0.5      // ns, decision -> latch_out through the
                                           // buffers, latch and driver: TDEC + TLATCH
                                           // = about the .lib's tt arc (3.1 / 2.9 ns)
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
    real      ramp_lo, ramp_hi, ramp_t, ramp_t0, cpar;
    real      vext_p, vext_n, vsp, vsn, vtp, vtn;
    reg [7:0] csp, csn;

    assign latch_out = (sup_ok && !sup_bad) ? q : 1'bx;

    initial begin
        mode = MODE; vref_v = VREF; vcm = VCM; vamp = VAMP; fin_hz = FIN_HZ;
        vdc = VDC; vos = VOS; vtrim_lsb = VTRIM_LSB; trim_law = TRIM_LAW; vtrim_unit = VTRIM_UNIT;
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
        if ($value$plusargs("sar_macro_trim_law=%d", trim_law))   ;
        if ($value$plusargs("sar_macro_vtrim_unit=%f", vtrim_unit)) ;
        $display("sar_macro_model: behavioural %m: mode=%0d vcm=%.3f vamp=%.3f fin=%.1f Hz vdc=%.4f vos=%.4f trim_law=%0d",
                 mode, vcm, vamp, fin_hz, vdc, vos, trim_law);
    end

    // the threshold shift a trim code gives its side
    function real vt;
        input [4:0] c;
        vt = (trim_law == 1) ? ((c + 1) / 2) * vtrim_unit : c * vtrim_lsb;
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

    // bottom plates while the switches are closed
    always @(sample or ctlp or ctln)
        if (sample === 1'b1) begin csp = ctlp; csn = ctln; end

    // switches open: hold the inputs
    always @(sample) begin
        if (sample === 1'b0 && sample_q !== 1'b0) begin   // fell (from 1, or from unknown at the start)
            vsp = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at($realtime * 1.0e-9);
            vsn = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at($realtime * 1.0e-9);
            n_samples = n_samples + 1;
        end
        sample_q = sample;
    end

    // comparator + latch. The clk process never waits: a decision is scheduled
    // as an event TDEC after its rising edge and taken only if no clk edge came
    // in between, so every edge is seen (a pulse shorter than TDEC gives no
    // decision; an edge to X/Z in the meantime cancels it).
    integer dec_tok = -1;              // the edge number of a decision now due
    reg     q_new;
    always @(clk) begin
        gen = gen + 1;                 // any edge cancels a decision in flight
        if (clk === 1'b1 && clk_q === 1'b0) begin
            if (!sup_ok) begin
                n_sup_err = n_sup_err + 1;
                if (n_sup_err == 1) begin
                    $display("sar_macro_model: ERROR at %0t (%m): clocked without its supplies (vdda 1, vssa 0, vref 1 needed); latch_out is X", $time);
                    if (!sup_nofatal) $finish;
                end
            end else
                dec_tok <= #(TDEC) gen;
        end else if (clk !== 1'b0 && clk !== 1'b1)
            q = 1'bx;
        clk_q = clk;
    end

    always @(dec_tok)
        if (dec_tok == gen && clk === 1'b1) begin
            if (sample === 1'b1) begin     // switches closed: the top plates are the inputs
                vtp = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at($realtime * 1.0e-9);
                vtn = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at($realtime * 1.0e-9);
            end else begin
                vtp = vtop(vsp, csp, ctlp);
                vtn = vtop(vsn, csn, ctln);
            end
            n_decisions = n_decisions + 1;
            q_new = (vtp + vos + vt(trima) > vtn + vt(trimb));
            q <= #(TLATCH) q_new;      // through the buffers, the latch and its driver
            if (sample === 1'b0 && conv_bits < 8) begin
                conv_code = {conv_code[6:0], q_new};
                conv_bits = conv_bits + 1;
                if (conv_bits == 8) begin
                    n_conv = n_conv + 1;
                    if (report)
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
`endif
