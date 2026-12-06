`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_afe_model.v -- SIMULATION ONLY. Never list it in a synthesis filelist:
// Genus takes the sar_afe cell from ASIC_ours/macros/sar_afe/*.lib.
//
// Behavioural Verilog model of the sar_afe hard macro (two bootstrapped
// sampling switches, two 8-bit CDACs with their bit-driver inverters, and the
// clocked comparator), for plain-digital RTL and gate-level simulation of
// sar_adc. Same port list as ASIC_ours/macros/sar_afe/sar_afe.v (the macro's
// port list; ASIC_ours/openframe/signoff/check_macro_supplies.py compares the two).
//
// Not compiled in the AMS flow (SAR_AMS): there sar_afe is the Verilog-AMS
// view or the SPICE netlist bound by the amsd file.
//
// Input. Digital wires cannot carry a voltage, so vinp/vinn are ignored and
// the model makes its own input. Defaults match sar_ams_shim (differential
// sine, VCM 0.9 V, +/-0.4 V per side, 5 kHz), so the SENSING_CHECK bounds in
// adc_apb_wrapper_rev2 apply unchanged. Parameters set the defaults, plusargs
// override them at time 0, and a testbench may write the variables below
// hierarchically at any time (e.g. dut.u_afe.vdc = 0.1):
//   +sar_afe_mode=<n>     0 sine (default), 1 ramp (sawtooth), 2 dc,
//                         3 external: the testbench drives vext_p/vext_n
//   +sar_afe_vcm=<V>      common mode                      (0.9)
//   +sar_afe_vamp=<V>     sine amplitude per side          (0.4)
//   +sar_afe_fin=<Hz>     sine frequency                   (5e3)
//   +sar_afe_vdc=<V>      dc mode: vinp - vinn             (0)
//   +sar_afe_ramp_lo=<V>, +sar_afe_ramp_hi=<V>, +sar_afe_ramp_t=<s>
//                         ramp mode: vinp - vinn from lo to hi in t, repeating
//                                                          (-1.8, 1.8, 1e-3)
//                         (ramp_t0, the start time in s, is set hierarchically)
//   +sar_afe_vos=<V>      comparator offset, added to the vinp side (0)
//   +sar_afe_cpar=<x>     top-plate parasitic / CDAC capacitance  (0)
//   +sar_afe_verbose      print every comparator decision
//
// Supplies. The macro's supply pins are vdda (1.8 V: switches and comparator),
// vssa (its only ground, and its substrate) and vref (the CDAC reference); it
// has no vdd or vss. With USE_POWER_PINS (gate-level simulation of a powered
// netlist) the model has those three pins and READS them: it works only while
// vdda is 1, vssa is 0 and vref is 1. Otherwise (a pin left open, on the wrong
// rail, on a tie cell that is not powered, a reference nobody drives)
//   - outp and outn are X for as long as that lasts, and
//   - the first comparator clock in that state prints a line starting
//     "sar_afe_model: ERROR" with the three values and ends the simulation, so
//     the test's pass line never appears. This is deliberate: the SAR logic
//     turns an X decision into a 0 bit in RTL, and the firmware tests do not
//     look at sample values, so an unpowered converter would otherwise pass.
// On silicon an unpowered comparator holds both outputs low, the latch reads
// that as 1 on every bit and every code is 0xFF; the model gives X instead,
// as the standard-cell models do without their supplies.
// Without USE_POWER_PINS (plain RTL simulation) there are no supply nets and
// the three are taken as good. A test can take one away in either case:
//   +sar_afe_no_vdda  +sar_afe_no_vssa  +sar_afe_no_vref
//                         that supply is absent (or write sup_off hierarchically:
//                         bit 0 vdda, bit 1 vssa, bit 2 vref)
//   +sar_afe_supply_nofatal
//                         report, keep the outputs at X, do not end the simulation
//
// CDAC (charge redistribution). Each side has binary caps 1..128 Cu plus a
// 1 Cu dummy (256 Cu in all), top plates at the comparator inputs. While
// sample is high the top plate tracks its input and bottom plate k sits at
// VREF*(1 - ctl[k]) (the bit drivers are inverters; the dummy's driver input
// is tied low). When sample falls the top-plate charge is held, so
//     vtop = vin(sampled) + VREF * (ctl_sampled - ctl) / (256 * (1 + CPAR))
// with the 8-bit codes taken as unsigned integers. With sarlogic's codes
// (ctlp = D | mask, ctln = ~ctlp, ctlp = 0x80 while sampling) and CPAR = 0,
// the result is the largest code D below
//     x = 128 + 128 * (vinp - vinn + VOS - (trima - trimb)*VTRIM_LSB) / VREF
// i.e. floor(x) clamped to 0..255; the reset trim (trima 16, trimb 15) gives
// a -5 mV offset.
//
// Comparator. Mirrors the AMS behavioural comparator's trim convention:
//     vinp side wins  <=>  vtop_p + VOS - trima*VTRIM_LSB > vtop_n - trimb*VTRIM_LSB
// so raising trima lowers the vinp side. Its outputs follow the macro's
// latch: both HIGH while clk is low (TRST after the falling edge); on the
// rising edge ONE output falls after TDEC: outn when the vinp side wins
// (bit = 1), outp otherwise. These are the .lib's clk -> outp/outn arcs
// (decision 1.0 ns, reset 0.3 ns). A clock pulse shorter than TDEC gives no
// decision (its falling edge cancels it), so the outputs are never both low
// and never low after a reset; a clk edge to or from X/Z makes them X until
// clk is next low. Without this, an X on clk in a gate-level scan shift
// (0 -> X -> 1: two rising edges and no reset) left both outputs low, and
// their release together set the zero-delay NAND latch oscillating.
// -----------------------------------------------------------------------------
`ifndef SAR_AMS
module sar_afe #(
    parameter integer MODE      = 0,
    parameter real    VREF      = 1.8,     // CDAC reference = bit-driver supply
    parameter real    VCM       = 0.9,
    parameter real    VAMP      = 0.4,
    parameter real    FIN_HZ    = 5.0e3,
    parameter real    VDC       = 0.0,
    parameter real    RAMP_LO   = -1.8,
    parameter real    RAMP_HI   = 1.8,
    parameter real    RAMP_T    = 1.0e-3,
    parameter real    VOS       = 0.0,
    parameter real    VTRIM_LSB = 5.0e-3,  // per trim code, as the AMS behavioural comparator
    parameter real    CPAR      = 0.0,
    parameter real    TDEC      = 1.0,     // ns, clk rise -> one output falls
    parameter real    TRST      = 0.3      // ns, clk fall -> both outputs high
)(
`ifdef USE_POWER_PINS
    inout  wire       vdda,     // read: see "Supplies"
    inout  wire       vssa,
    inout  wire       vref,
`endif
    input  wire       vinp,     // ignored (see "Input")
    input  wire       vinn,     // ignored
    input  wire       sample,
    input  wire       clk,
    input  wire [7:0] ctlp,
    input  wire [7:0] ctln,
    input  wire [4:0] trima,
    input  wire [4:0] trimb,
    output wire       outp,
    output wire       outn
);

    // ---- supplies (see the header) --------------------------------------------
    reg [2:0] sup_off;           // a test's switch: bit 0 vdda, 1 vssa, 2 vref absent
    reg       sup_nofatal;
    integer   n_sup_err;         // comparator clocks seen without the supplies
`ifdef USE_POWER_PINS
    wire      sup_pins_ok = (vdda === 1'b1) && (vssa === 1'b0) && (vref === 1'b1);
`else
    wire      sup_pins_ok = 1'b1;
`endif
    wire      sup_ok = sup_pins_ok && (sup_off == 3'b000);

    reg       outp_r, outn_r;    // the comparator's outputs when it is powered
    assign outp = sup_ok ? outp_r : 1'bx;
    assign outn = sup_ok ? outn_r : 1'bx;

    // ---- configuration (see the header) -------------------------------------
    integer mode;
    real    vref_v, vcm, vamp, fin_hz, vdc, ramp_lo, ramp_hi, ramp_t, ramp_t0;
    real    vos, vtrim_lsb, cpar, tdec, trst;
    reg     verbose;
    real    vext_p, vext_n;      // mode 3: driven by the testbench

    // ---- state, readable by testbenches -------------------------------------
    real    vsp, vsn;            // input held on each side when sample fell
    reg [7:0] csp, csn;          // ctlp/ctln while sampling
    real    vtp, vtn;            // comparator inputs at the last decision
    reg     dec;                 // last decision: 1 = vinp side won (bit 1)
    integer n_samples, n_decisions;
    reg     sample_q;

    initial begin
        mode = MODE;   vref_v = VREF;    vcm = VCM;         vamp = VAMP;
        fin_hz = FIN_HZ; vdc = VDC;    ramp_lo = RAMP_LO; ramp_hi = RAMP_HI;
        ramp_t = RAMP_T; ramp_t0 = 0.0; vos = VOS; vtrim_lsb = VTRIM_LSB; cpar = CPAR;
        tdec = TDEC;   trst = TRST;
        vext_p = VCM;  vext_n = VCM;
        vsp = VCM;     vsn = VCM;      vtp = VCM;  vtn = VCM;
        csp = 8'h80;   csn = 8'h7f;    dec = 1'b0;
        n_samples = 0; n_decisions = 0; sample_q = 1'b0;
        verbose = $test$plusargs("sar_afe_verbose");
        sup_off[0]  = $test$plusargs("sar_afe_no_vdda");
        sup_off[1]  = $test$plusargs("sar_afe_no_vssa");
        sup_off[2]  = $test$plusargs("sar_afe_no_vref");
        sup_nofatal = $test$plusargs("sar_afe_supply_nofatal");
        n_sup_err   = 0;
        if ($value$plusargs("sar_afe_mode=%d",    mode))    ;
        if ($value$plusargs("sar_afe_vcm=%f",     vcm))     ;
        if ($value$plusargs("sar_afe_vamp=%f",    vamp))    ;
        if ($value$plusargs("sar_afe_fin=%f",     fin_hz))  ;
        if ($value$plusargs("sar_afe_vdc=%f",     vdc))     ;
        if ($value$plusargs("sar_afe_ramp_lo=%f", ramp_lo)) ;
        if ($value$plusargs("sar_afe_ramp_hi=%f", ramp_hi)) ;
        if ($value$plusargs("sar_afe_ramp_t=%f",  ramp_t))  ;
        if ($value$plusargs("sar_afe_vos=%f",     vos))     ;
        if ($value$plusargs("sar_afe_cpar=%f",    cpar))    ;
        outp_r = 1'b1; outn_r = 1'b1;
        $display("sar_afe_model: behavioural sar_afe (%m): mode=%0d vcm=%.3f vamp=%.3f fin=%.1f Hz vdc=%.4f vos=%.4f vref=%.3f cpar=%.3f",
                 mode, vcm, vamp, fin_hz, vdc, vos, vref_v, cpar);
    end

    // ---- input source --------------------------------------------------------
    function real vdiff_at;                // vinp - vinn at time t (s)
        input real t;
        real x;
        begin
            case (mode)
                0: vdiff_at = 2.0 * vamp * $sin(6.283185307179586 * fin_hz * t);
                1: begin
                       x = (t - ramp_t0) / ramp_t;
                       x = x - $floor(x);
                       vdiff_at = ramp_lo + (ramp_hi - ramp_lo) * x;
                   end
                2: vdiff_at = vdc;
                default: vdiff_at = vext_p - vext_n;
            endcase
        end
    endfunction

    function real vin_p;
        input real t;
        begin vin_p = (mode == 3) ? vext_p : vcm + 0.5 * vdiff_at(t); end
    endfunction

    function real vin_n;
        input real t;
        begin vin_n = (mode == 3) ? vext_n : vcm - 0.5 * vdiff_at(t); end
    endfunction

    // ---- CDAC ------------------------------------------------------------------
    // Held top-plate voltage for a sampled input vs, sampled code cs, code c.
    function real vtop;
        input real      vs;
        input [7:0]     cs;
        input [7:0]     c;
        integer         ics, ic;
        begin
            ics = {24'd0, cs};             // integers: (cs - c) must not wrap at 8 bits
            ic  = {24'd0, c};
            vtop = vs + vref_v * (ics - ic) / (256.0 * (1.0 + cpar));
        end
    endfunction

    // Bottom-plate state while the switches are closed.
    always @(sample or ctlp or ctln)
        if (sample === 1'b1) begin
            csp = ctlp;
            csn = ctln;
        end

    // Switches open: hold the input on both top plates.
    always @(sample) begin
        if (sample === 1'b0 && sample_q === 1'b1) begin
            vsp = vin_p($realtime * 1.0e-9);
            vsn = vin_n($realtime * 1.0e-9);
            n_samples = n_samples + 1;
        end
        sample_q = sample;
    end

    // ---- comparator ----------------------------------------------------------
    // Clocked without its supplies: say so once, and stop (see "Supplies").
    always @(posedge clk) if (!sup_ok) begin
        n_sup_err = n_sup_err + 1;
        if (n_sup_err == 1) begin
`ifdef USE_POWER_PINS
            $display("sar_afe_model: ERROR at %0t (%m): comparator clocked without its supplies: vdda=%b vssa=%b vref=%b (need 1 0 1), sup_off=%b. outp/outn are X.",
                     $time, vdda, vssa, vref, sup_off);
`else
            $display("sar_afe_model: ERROR at %0t (%m): comparator clocked without its supplies: sup_off=%b (bit 0 vdda, 1 vssa, 2 vref). outp/outn are X.",
                     $time, sup_off);
`endif
            if (!sup_nofatal) begin
                $display("sar_afe_model: ending the simulation (+sar_afe_supply_nofatal to go on with X outputs)");
                $finish;
            end
        end
    end

    // The comparator as the macro has it: a clean rising edge of clk (0 to 1)
    // starts a decision, and ONE output falls TDEC later if clk is still high
    // then: a falling edge before that cancels it (a pulse shorter than the
    // decision time gives no decision), so an output can never fall after a
    // reset, and the two outputs are never low together. clk low resets: both
    // outputs high TRST after clk went low. An edge to or from X/Z is no known
    // edge: the outputs are X until clk is next low. (Clean clock pulses of at
    // least TDEC behave exactly as before.)
    integer gen     = 0;      // clk events so far: a decision is due only if none came since its edge
    integer n_rst   = 0;      // resets started so far
    integer dec_tok = -1;     // the event number of a decision now due (set TDEC after its edge)
    integer rst_tok = -1;     // set TRST after clk went low
    reg     clk_prev = 1'b0;      // the model starts in reset (outputs high), as with clk low

    always @(clk) begin
        gen = gen + 1;
        if (clk === 1'b1 && clk_prev === 1'b0) begin    // rising edge: decide
            if (sample === 1'b1) begin     // switches closed: compare the inputs
                vtp = vin_p($realtime * 1.0e-9);
                vtn = vin_n($realtime * 1.0e-9);
            end else begin
                vtp = vtop(vsp, csp, ctlp);
                vtn = vtop(vsn, csn, ctln);
            end
            dec = (vtp + vos - trima * vtrim_lsb) > (vtn - trimb * vtrim_lsb);
            n_decisions = n_decisions + 1;
            if (verbose)
                $display("sar_afe_model %0t: ctlp=%02h trima=%02h vtp=%.4f vtn=%.4f -> %0d",
                         $time, ctlp, trima, vtp, vtn, dec);
            dec_tok <= #(tdec) gen;
        end else if (clk === 1'b0) begin                 // low (from 1 or X): reset
            n_rst = n_rst + 1;
            rst_tok <= #(trst) n_rst;
        end else begin                                   // to or from X/Z: unknown
            outp_r = 1'bx;
            outn_r = 1'bx;
        end
        clk_prev = clk;
    end

    always @(rst_tok)                      // reset: both outputs high (not while clk is X)
        if (clk === 1'b0 || clk === 1'b1) begin
            outp_r = 1'b1;
            outn_r = 1'b1;
        end

    always @(dec_tok)                      // the decision, if clk has not moved since its edge
        if (dec_tok == gen) begin
            if (outp_r === 1'b1 && outn_r === 1'b1) begin
                if (dec) outn_r = 1'b0;
                else     outp_r = 1'b0;
            end else begin                 // not reset before it (TDEC < TRST): unknown
                outp_r = 1'bx;
                outn_r = 1'bx;
            end
        end

endmodule
`endif // SAR_AMS
