`timescale 1ns/1ps
// adc_glitch_mon.sv -- a monitor bound into every ADC macro model in the gate-level
// runs (run_gl_sim.sh adds it as a second top, adc_glitch_bind): module sar_macro,
// and so the u_core of every sar_macro_hv and of the mirrored cells. After the
// monitor of review round 4 (glitch-4): nothing in sign-off checks the macro's
// inputs against its comparator clock (the library has no timing arc on them, no
// minimum pulse width), so the gate-level runs check them at the pins.
//
// Per macro:
//   - every high and low pulse on clk (the comparator clock): a pulse under
//     RUNT_NS (+glitch_runt_ns=, default 5) is a RUNT; a clk edge to or from X/Z;
//   - every change of sample, ctlp, ctln, trima, trimb, with the clk level then
//     and its distance to the clk edges around it; a change while clk is HIGH (the
//     core deciding, or holding its decision) is counted;
//   - X or Z on any input (supplies included) after all were first known;
//   - a data input bit that changes back within RUNT_NS (a data glitch).
// At the end one summary block per macro, lines starting "GLITCH_MON:";
// run_gl_sim.sh adds the counts up and fails the run on any runt, X/Z, change
// while clk is high or data glitch.
// A macro with the on-chip zero (sar_macro_z, sar_macro_z_r; sar_macro_zg, sar_macro_zg_r) has two more inputs,
// samplep and samplez, on the cell around the core: adc_glitch_mon_z below is
// bound into those cells and watches the two the same way (X/Z, a change while
// clk is high, a change back within RUNT_NS), with the same summary lines under
// the names samplep and samplez, so adc_glitch_check.py adds them to its sums;
// and it counts every time the two are high together ("HIGH TOGETHER"), which
// the logic must never do (samplep = sample & ~zero, samplez = sample & zero).
module adc_glitch_mon (
  input wire       clk,
  input wire       sample,
  input wire [7:0] ctlp,
  input wire [7:0] ctln,
  input wire [4:0] trima,
  input wire [4:0] trimb,
  input wire       latch_out,
  input wire       vdda,
  input wire       vref,
  input wire       vssa
);
  string  me;
  integer inst;
  real    runt_ns;
  integer maxprint;
  initial begin
    string s;
    s = $sformatf("%m");
    inst = 0;
    for (int k = 0; k + 8 < s.len(); k++)
      if (s.substr(k, k + 6) == "g_adc[1") inst = 1;
      else if (s.substr(k, k + 6) == "g_adc[2") inst = 2;
      else if (s.substr(k, k + 6) == "g_adc[3") inst = 3;
    // a second sensing peripheral's converters (g_adc2nd.sensor2_wrapper): adc4, adc5
    for (int k = 0; k + 14 < s.len(); k++)
      if (s.substr(k, k + 14) == "sensor2_wrapper") begin inst = inst + 4; break; end
    me = $sformatf("adc%0d", inst);
    runt_ns = 5.0;
    maxprint = 12;
    if ($value$plusargs("glitch_runt_ns=%f", runt_ns)) ;
    if ($value$plusargs("glitch_maxprint=%d", maxprint)) ;
    $display("GLITCH_MON: %s monitoring %s (runt limit %.2f ns)", me, s, runt_ns);
  end

  // ---------------- clk pulses ----------------
  realtime t_rise = -1.0, t_fall = -1.0;
  reg      clk_prev = 1'bx;
  realtime min_hi = 1.0e18, min_hi_at = 0, max_hi = 0;
  realtime min_lo = 1.0e18, min_lo_at = 0;
  integer  n_hi = 0, n_lo = 0, n_runt = 0, n_clkx = 0, n_rise = 0;
  integer  hi_bins [int];        // width in ns (rounded) -> count
  integer  lo_bins [int];        // low widths under 20 us only
  realtime first_rise = -1.0;
  realtime first_hi_w = -1.0;

  // ---------------- X/Z ----------------
  reg      armed = 1'b0;
  realtime t_known = -1.0;
  integer  n_xz = 0;
  realtime last_xz = -1.0;
  wire     anyx = $isunknown({clk, sample, ctlp, ctln, trima, trimb, vdda, vref, vssa});

  // ---------------- input changes ----------------
  // groups: 0 sample, 1 ctlp, 2 ctln, 3 trima, 4 trimb
  localparam int NG = 5;
  string   gname [NG] = '{"sample", "ctlp", "ctln", "trima", "trimb"};
  integer  n_chg [NG], n_hi_chg [NG], n_pr [NG];
  realtime lo_after_fall_min [NG];    // change in the low phase: time since clk fell (min)
  realtime lo_before_rise_min [NG];   // ... and to the next rise (min), from the last such change
  realtime hi_after_rise_min [NG];    // change in the high phase: time since clk rose (min)
  realtime hi_after_rise_max [NG];
  realtime hi_before_fall_min [NG];   // ... and to the fall (min over the phases, from the last change)
  realtime hi_before_fall_max [NG];   // ... from the first change in the phase (how long it was visible)
  realtime last_lo [NG], first_hi [NG], last_hi [NG];
  realtime idle_change_cnt [NG];
  initial for (int g = 0; g < NG; g++) begin
    n_chg[g] = 0; n_hi_chg[g] = 0; n_pr[g] = 0; idle_change_cnt[g] = 0;
    lo_after_fall_min[g] = 1.0e18; lo_before_rise_min[g] = 1.0e18;
    hi_after_rise_min[g] = 1.0e18; hi_after_rise_max[g] = -1.0;
    hi_before_fall_min[g] = 1.0e18; hi_before_fall_max[g] = -1.0;
    last_lo[g] = -1.0; first_hi[g] = -1.0; last_hi[g] = -1.0;
  end

  task automatic try_arm;
    if (!armed && !anyx && $realtime > 0) begin
      armed = 1'b1; t_known = $realtime;
      $display("GLITCH_MON: %s all inputs known from %0.3f ns", me, t_known);
    end
  endtask
  always @(anyx) begin
    if (!armed) try_arm;
    else if (anyx) begin
      n_xz++; last_xz = $realtime;
      if (n_xz <= maxprint)
        $display("GLITCH_MON: %s X/Z ON AN INPUT at %0.3f ns: clk=%b sample=%b ctlp=%b ctln=%b trima=%b trimb=%b vdda=%b vref=%b vssa=%b",
                 me, $realtime, clk, sample, ctlp, ctln, trima, trimb, vdda, vref, vssa);
    end
  end

  always @(clk) begin : clkproc
    realtime now, w;
    now = $realtime;
    try_arm;
    if (clk === 1'b1) begin
      if (clk_prev === 1'b0 && t_fall >= 0) begin
        w = now - t_fall; n_lo++;
        if (w < min_lo) begin min_lo = w; min_lo_at = now; end
        if (w < 20000.0) begin
          if (lo_bins.exists(int'(w))) lo_bins[int'(w)]++; else lo_bins[int'(w)] = 1;
        end
        if (w < runt_ns) begin
          n_runt++;
          if (n_runt <= maxprint) $display("GLITCH_MON: %s RUNT LOW pulse %.3f ns on clk ending at %0.3f ns", me, w, now);
        end
      end
      n_rise++;
      if (first_rise < 0 && armed) first_rise = now;
      // inputs that changed in the low phase: their distance to this rise
      for (int g = 0; g < NG; g++) if (last_lo[g] >= 0) begin
        if (now - last_lo[g] < lo_before_rise_min[g]) lo_before_rise_min[g] = now - last_lo[g];
        last_lo[g] = -1.0;
      end
      t_rise = now;
    end else if (clk === 1'b0) begin
      if (clk_prev === 1'b1 && t_rise >= 0) begin
        w = now - t_rise; n_hi++;
        if (first_hi_w < 0 && armed) first_hi_w = w;
        if (w < min_hi) begin min_hi = w; min_hi_at = now; end
        if (w > max_hi) max_hi = w;
        if (hi_bins.exists(int'(w))) hi_bins[int'(w)]++; else hi_bins[int'(w)] = 1;
        if (w < runt_ns) begin
          n_runt++;
          if (n_runt <= maxprint) $display("GLITCH_MON: %s RUNT HIGH pulse %.3f ns on clk ending at %0.3f ns", me, w, now);
        end
      end
      // inputs that changed in the high phase: their distance to this fall
      for (int g = 0; g < NG; g++) if (last_hi[g] >= 0) begin
        if (now - last_hi[g] < hi_before_fall_min[g]) hi_before_fall_min[g] = now - last_hi[g];
        if (now - first_hi[g] > hi_before_fall_max[g]) hi_before_fall_max[g] = now - first_hi[g];
        if (n_pr[g] <= maxprint)
          $display("GLITCH_MON: %s   (%s: the last change in that high phase was %.3f ns before clk fell at %0.3f ns)",
                   me, gname[g], now - last_hi[g], now);
        last_hi[g] = -1.0; first_hi[g] = -1.0;
      end
      t_fall = now;
    end else begin
      n_clkx++;
      if (armed && n_clkx <= maxprint) $display("GLITCH_MON: %s clk went to %b at %0.3f ns", me, clk, now);
    end
    clk_prev = clk;
  end

  task automatic chg(input int g);
    realtime now;
    now = $realtime;
    try_arm;
    if (!armed) return;
    n_chg[g]++;
    if (clk === 1'b1) begin
      n_hi_chg[g]++;
      if (now - t_rise < hi_after_rise_min[g]) hi_after_rise_min[g] = now - t_rise;
      if (now - t_rise > hi_after_rise_max[g]) hi_after_rise_max[g] = now - t_rise;
      if (first_hi[g] < 0) first_hi[g] = now;
      last_hi[g] = now;
      n_pr[g]++;
      if (n_pr[g] <= maxprint)
        $display("GLITCH_MON: %s %s CHANGED WHILE clk HIGH at %0.3f ns, %.3f ns after clk rose",
                 me, gname[g], now, now - t_rise);
    end else if (clk === 1'b0) begin
      if (t_fall >= 0 && now - t_fall < lo_after_fall_min[g]) lo_after_fall_min[g] = now - t_fall;
      last_lo[g] = now;
    end
  endtask
  always @(sample) chg(0);
  always @(ctlp)   chg(1);
  always @(ctln)   chg(2);
  always @(trima)  chg(3);
  always @(trimb)  chg(4);


  // ---------------- glitches on the data inputs: a bit that changes back within runt_ns ----------------
  wire [26:0] dvec = {trimb, trima, ctln, ctlp, sample};
  reg  [26:0] dprev = 27'bx;
  realtime    dlast [27];
  integer     n_dg [NG];
  realtime    dg_min [NG], dg_min_at [NG];
  initial for (int b = 0; b < 27; b++) dlast[b] = -1.0;
  initial for (int g = 0; g < NG; g++) begin n_dg[g] = 0; dg_min[g] = 1.0e18; dg_min_at[g] = 0; end
  function automatic int grp_of(input int b);
    return (b == 0) ? 0 : (b <= 8) ? 1 : (b <= 16) ? 2 : (b <= 21) ? 3 : 4;
  endfunction
  always @(dvec) begin : dglitch
    realtime now; int g;
    now = $realtime;
    for (int b = 0; b < 27; b++) if (dvec[b] !== dprev[b]) begin
      if (armed && dlast[b] >= 0 && now - dlast[b] < runt_ns) begin
        g = grp_of(b);
        n_dg[g]++;
        if (now - dlast[b] < dg_min[g]) begin dg_min[g] = now - dlast[b]; dg_min_at[g] = now; end
        if (n_dg[g] <= maxprint)
          $display("GLITCH_MON: %s DATA GLITCH on %s bit %0d: %.3f ns pulse ending at %0.3f ns (clk=%b)",
                   me, gname[g], b, now - dlast[b], now, clk);
      end
      dlast[b] = now;
    end
    dprev = dvec;
  end

  function automatic string ns(input realtime t);
    return (t > 1.0e17 || t < 0) ? "-" : $sformatf("%.3f", t);
  endfunction

  // ---------------- per conversion (+glitch_conv_log; off by default, so other runs print what they did) -------
  // One line per conversion, printed when the next sampling begins (and at the end for the last), from this
  // monitor's own time stamps (sim/run_adc_clkdiv.sh reads them): the sampling's length (sample high); the
  // comparator clock's pulses that rose while sample was high (the sampling phase: the logic clocks the
  // comparator there at the sampling's half period); those that rose after it fell (the conversion's trials),
  // their high widths without the last one, and the last one apart (a setting written as soon as the converter
  // is idle can end that pulse early); the low widths of the conversion. The peripheral: "1st", or "2nd" for an
  // instance path with sensor2. Also per conversion: the shortest clk high and low pulse of the whole record
  // (sampling phase included), and for three classes of input, ctl (ctlp, ctln: the control words), sample, trim
  // (trima, trimb): the changes, their least distance after the clk fall before them and before the clk rise after
  // them (both in the low phase), and how many came while clk was high.
  reg      conv_log = 1'b0;
  string   periph;
  integer  n_conv = 0, cv_sn = 0, cv_cn = 0;
  realtime cv_start = -1.0, cv_sw = -1.0, cv_smin = 1.0e18, cv_smax = -1.0, cv_cmin = 1.0e18, cv_cmax = -1.0;
  realtime cv_last = -1.0, cv_lmin = 1.0e18, cv_lmax = -1.0, cv_rise = -1.0, cv_fall = -1.0;
  reg      cv_rise_s = 1'b0;                         // the pulse under way rose while sample was high
  realtime cv_hmin = 1.0e18, cv_lomin = 1.0e18, cv_t_r = -1.0, cv_t_f = -1.0;
  integer  cd_n [3], cd_hi [3];                       // classes: 0 ctl, 1 sample, 2 trim
  realtime cd_af [3], cd_br [3], cd_lo [3];           // after fall (min), before rise (min), last change in the low phase
  string   cd_name [3] = '{"ctl", "sample", "trim"};
  function automatic void cd_clear();
    for (int k = 0; k < 3; k++) begin cd_n[k] = 0; cd_hi[k] = 0; cd_af[k] = 1.0e18; cd_br[k] = 1.0e18; cd_lo[k] = -1.0; end
    cv_hmin = 1.0e18; cv_lomin = 1.0e18;
  endfunction
  initial cd_clear();
  function automatic string cd_text();
    string t;
    t = $sformatf("; shortest clk high %s low %s ns", ns(cv_hmin), ns(cv_lomin));
    for (int k = 0; k < 3; k++)
      t = {t, $sformatf("; %s %0d changes, after clk fall >= %s ns, before clk rise >= %s ns, while clk high %0d",
                        cd_name[k], cd_n[k], ns(cd_af[k]), ns(cd_br[k]), cd_hi[k])};
    return t;
  endfunction
  function automatic void cd_chg(input int k);       // an input of class k changed
    realtime now;
    now = $realtime;
    if (!(conv_log && armed && cv_start >= 0)) return;
    cd_n[k]++;
    if (clk === 1'b1) cd_hi[k]++;
    else if (clk === 1'b0) begin
      if (cv_t_f >= 0 && now - cv_t_f < cd_af[k]) cd_af[k] = now - cv_t_f;
      cd_lo[k] = now;
    end
  endfunction
  initial begin
    string s;
    s = $sformatf("%m");
    conv_log = $test$plusargs("glitch_conv_log");
    periph = "1st";
    for (int k = 0; k + 7 <= s.len(); k++) if (s.substr(k, k + 6) == "sensor2") periph = "2nd";
  end
  function automatic void conv_report();     // (a function: a final block may not enable a task)
    if (conv_log && cv_start >= 0)
      $display("GLITCH_MON: %s CONV %s %0d from %0.3f ns: sample high %s ns; sampling clk %0d pulses %s..%s ns; conversion clk %0d pulses %s..%s ns, the last %s ns; low %s..%s ns%s",
               me, periph, n_conv, cv_start, ns(cv_sw), cv_sn, ns(cv_smin), ns(cv_smax), cv_cn,
               ns(cv_cmin), ns(cv_cmax), ns(cv_last), ns(cv_lmin), ns(cv_lmax), cd_text());
  endfunction
  always @(sample) if (conv_log) begin
    try_arm;                                          // (in whatever order the processes run)
    if (armed)
    if (sample === 1'b1) begin                        // a sampling begins: the previous conversion is complete
      conv_report();
      n_conv++;
      cv_start = $realtime; cv_sw = -1.0; cv_sn = 0; cv_cn = 0;
      cv_smin = 1.0e18; cv_smax = -1.0; cv_cmin = 1.0e18; cv_cmax = -1.0; cv_last = -1.0;
      cv_lmin = 1.0e18; cv_lmax = -1.0;
      cd_clear();
      cd_chg(1);                                      // the sampling's start belongs to the new record
    end else if (sample === 1'b0 && cv_start >= 0) begin
      if (cv_sw < 0) cv_sw = $realtime - cv_start;
      cd_chg(1);
    end
  end
  always @(ctlp or ctln) cd_chg(0);
  always @(trima or trimb) cd_chg(2);
  always @(negedge clk) if (clk === 1'b0) cv_t_f = $realtime;   // every fall (the record's own pulses or not)
  always @(clk) if (conv_log && armed && cv_start >= 0) begin
    realtime w;
    if (clk === 1'b1) begin
      if (cv_t_f >= cv_start && $realtime - cv_t_f < cv_lomin) cv_lomin = $realtime - cv_t_f;
      for (int k = 0; k < 3; k++) if (cd_lo[k] >= 0) begin
        if ($realtime - cd_lo[k] < cd_br[k]) cd_br[k] = $realtime - cd_lo[k];
        cd_lo[k] = -1.0;
      end
      cv_t_r = $realtime;
      if (cv_fall >= cv_start && cv_sw >= 0 && !cv_rise_s) begin
        if ($realtime - cv_fall < cv_lmin) cv_lmin = $realtime - cv_fall;
        if ($realtime - cv_fall > cv_lmax) cv_lmax = $realtime - cv_fall;
      end
      cv_rise = $realtime;
      cv_rise_s = (sample === 1'b1);
    end else if (clk === 1'b0 && cv_rise >= cv_start) begin
      w = $realtime - cv_rise;
      if (w < cv_hmin) cv_hmin = w;
      if (cv_rise_s) begin
        cv_sn++;
        if (w < cv_smin) cv_smin = w;
        if (w > cv_smax) cv_smax = w;
      end else begin
        cv_cn++;
        if (cv_last >= 0) begin                       // the previous pulse was not the last
          if (cv_last < cv_cmin) cv_cmin = cv_last;
          if (cv_last > cv_cmax) cv_cmax = cv_last;
        end
        cv_last = w;
      end
      cv_fall = $realtime;
    end
  end

  function automatic void report(input int ph);
    string s;
    $display("GLITCH_MON: ===== %s summary of phase %0d, ending at %0.3f ns =====", me, ph, $realtime);
    $display("GLITCH_MON: %s clk: %0d rising edges, %0d high pulses, %0d low pulses, RUNTS(<%.1f ns) %0d, clk X/Z edges %0d",
             me, n_rise, n_hi, n_lo, runt_ns, n_runt, n_clkx);
    $display("GLITCH_MON: %s clk narrowest HIGH %s ns (ending %s ns), widest HIGH %s ns; narrowest LOW %s ns (ending %s ns)",
             me, ns(min_hi), ns(min_hi_at), ns(max_hi), ns(min_lo), ns(min_lo_at));
    $display("GLITCH_MON: %s first clk rise after the inputs were known at %s ns, its high pulse %s ns",
             me, ns(first_rise), ns(first_hi_w));
    s = "";
    foreach (hi_bins[k]) s = {s, $sformatf(" %0d:%0d", k, hi_bins[k])};
    $display("GLITCH_MON: %s HIGH widths ns:count%s", me, s);
    s = "";
    foreach (lo_bins[k]) s = {s, $sformatf(" %0d:%0d", k, lo_bins[k])};
    $display("GLITCH_MON: %s LOW widths under 20 us, ns:count%s", me, s);
    $display("GLITCH_MON: %s inputs known from %s ns; X/Z after that: %0d", me, ns(t_known), n_xz);
    $display("GLITCH_MON: %s at %0.3f ns: clk=%b sample=%b ctlp=%b ctln=%b trima=%b trimb=%b; last X/Z seen at %s ns; last clk edges rise %s fall %s ns",
             me, $realtime, clk, sample, ctlp, ctln, trima, trimb, ns(last_xz), ns(t_rise), ns(t_fall));
    for (int g = 0; g < NG; g++)
      $display("GLITCH_MON: %s %-6s changes %0d; while clk HIGH %0d (after rise %s..%s ns, before fall %s..%s ns); while low: after fall >= %s ns, before rise >= %s ns",
               me, gname[g], n_chg[g], n_hi_chg[g], ns(hi_after_rise_min[g]), ns(hi_after_rise_max[g]),
               ns(hi_before_fall_min[g]), ns(hi_before_fall_max[g]), ns(lo_after_fall_min[g]), ns(lo_before_rise_min[g]));
    for (int g = 0; g < NG; g++)
      $display("GLITCH_MON: %s %-6s data glitches (a bit back within %.1f ns): %0d, narrowest %s ns (at %s ns)",
               me, gname[g], runt_ns, n_dg[g], ns(dg_min[g]), ns(dg_min_at[g]));
  endfunction

  final begin conv_report(); report(0); end
endmodule

// The two enables of a macro with the on-chip zero (see the header).
module adc_glitch_mon_z (
  input wire clk,
  input wire sample,
  input wire samplep,
  input wire samplez
);
  string  me;
  integer inst;
  real    runt_ns;
  integer maxprint;
  initial begin
    string s;
    s = $sformatf("%m");
    inst = 0;
    for (int k = 0; k + 8 < s.len(); k++)
      if (s.substr(k, k + 6) == "g_adc[1") inst = 1;
      else if (s.substr(k, k + 6) == "g_adc[2") inst = 2;
      else if (s.substr(k, k + 6) == "g_adc[3") inst = 3;
    for (int k = 0; k + 14 < s.len(); k++)
      if (s.substr(k, k + 14) == "sensor2_wrapper") begin inst = inst + 4; break; end
    me = $sformatf("adc%0d", inst);
    runt_ns = 5.0;
    maxprint = 12;
    if ($value$plusargs("glitch_runt_ns=%f", runt_ns)) ;
    if ($value$plusargs("glitch_maxprint=%d", maxprint)) ;
    $display("GLITCH_MON: %s monitoring the enables samplep and samplez of %s", me, s);
  end

  localparam int NZ = 2;
  string   zname [NZ] = '{"samplep", "samplez"};
  wire [NZ-1:0] zvec = {samplez, samplep};
  reg  [NZ-1:0] zprev = 2'bxx;
  reg      armed = 1'b0;
  realtime t_known = -1.0, t_rise = -1.0;
  integer  n_xz = 0, n_both = 0;
  integer  n_chg [NZ], n_hi_chg [NZ], n_dg [NZ];
  realtime zlast [NZ], dg_min [NZ], dg_min_at [NZ], hi_after_rise_min [NZ];
  initial for (int g = 0; g < NZ; g++) begin
    n_chg[g] = 0; n_hi_chg[g] = 0; n_dg[g] = 0; zlast[g] = -1.0;
    dg_min[g] = 1.0e18; dg_min_at[g] = 0; hi_after_rise_min[g] = 1.0e18;
  end
  wire anyx = $isunknown({clk, sample, samplep, samplez});
  always @(posedge clk) t_rise = $realtime;
  always @(anyx or zvec) begin : zproc
    realtime now;
    now = $realtime;
    if (!armed) begin
      if (!anyx && now > 0) begin
        armed = 1'b1; t_known = now;
      end
    end else if ($isunknown(zvec) && !$isunknown(zprev)) begin
      n_xz++;
      if (n_xz <= maxprint)
        $display("GLITCH_MON: %s X/Z ON AN INPUT at %0.3f ns: samplep=%b samplez=%b (clk=%b sample=%b)", me, now, samplep, samplez, clk, sample);
    end
    for (int g = 0; g < NZ; g++) if (zvec[g] !== zprev[g]) begin
      // a change between two known levels (the first value out of X is not one)
      if (armed && !$isunknown(zvec[g]) && !$isunknown(zprev[g])) begin
        n_chg[g]++;
        if (clk === 1'b1) begin
          n_hi_chg[g]++;
          if (now - t_rise < hi_after_rise_min[g]) hi_after_rise_min[g] = now - t_rise;
          if (n_hi_chg[g] <= maxprint)
            $display("GLITCH_MON: %s %s CHANGED WHILE clk HIGH at %0.3f ns, %.3f ns after clk rose", me, zname[g], now, now - t_rise);
        end
        if (zlast[g] >= 0 && now - zlast[g] < runt_ns) begin
          n_dg[g]++;
          if (now - zlast[g] < dg_min[g]) begin dg_min[g] = now - zlast[g]; dg_min_at[g] = now; end
          if (n_dg[g] <= maxprint)
            $display("GLITCH_MON: %s DATA GLITCH on %s bit 0: %.3f ns pulse ending at %0.3f ns (clk=%b)", me, zname[g], now - zlast[g], now, clk);
        end
      end
      zlast[g] = now;
    end
    if (armed && zvec === 2'b11 && zprev !== 2'b11) begin
      n_both++;
      if (n_both <= maxprint)
        $display("GLITCH_MON: %s samplep and samplez HIGH TOGETHER at %0.3f ns (sample=%b clk=%b): the two pads joined", me, now, sample, clk);
    end
    zprev = zvec;
  end

  function automatic string ns(input realtime t);
    return (t > 1.0e17 || t < 0) ? "-" : $sformatf("%.3f", t);
  endfunction
  final begin
    $display("GLITCH_MON: %s inputs known from %s ns (the two enables); X/Z after that: %0d", me, ns(t_known), n_xz);
    for (int g = 0; g < NZ; g++)
      $display("GLITCH_MON: %s %-7s changes %0d; while clk HIGH %0d (soonest %s ns after clk rose)",
               me, zname[g], n_chg[g], n_hi_chg[g], ns(hi_after_rise_min[g]));
    for (int g = 0; g < NZ; g++)
      $display("GLITCH_MON: %s %-7s data glitches (a bit back within %.1f ns): %0d, narrowest %s ns (at %s ns)",
               me, zname[g], runt_ns, n_dg[g], ns(dg_min[g]), ns(dg_min_at[g]));
    $display("GLITCH_MON: %s samplep and samplez high together: %0d", me, n_both);
  end
endmodule

// The bind: every sar_macro (and so the u_core of every sar_macro_hv).
module adc_glitch_bind;
`ifdef USE_POWER_PINS
  bind sar_macro adc_glitch_mon u_glitch_mon (.clk(clk), .sample(sample), .ctlp(ctlp), .ctln(ctln),
      .trima(trima), .trimb(trimb), .latch_out(latch_out), .vdda(vdda), .vref(vref), .vssa(vssa));
`else
  bind sar_macro adc_glitch_mon u_glitch_mon (.clk(clk), .sample(sample), .ctlp(ctlp), .ctln(ctln),
      .trima(trima), .trimb(trimb), .latch_out(latch_out), .vdda(1'b1), .vref(1'b1), .vssa(1'b0));
`endif
  // the cells with the on-chip zero: their two enables (a bind to a module no design holds is ignored)
  bind sar_macro_z   adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_z_r adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  // sar_macro_zg (the zero and the lift on one macro): the same two enables. Its lift pins are
  // watched by the macro's model (a change while sample is high or just after: an ERROR line)
  bind sar_macro_zg   adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_zg_r adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_zg2   adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_zg2_r adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_zg4   adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
  bind sar_macro_zg4_r adc_glitch_mon_z u_glitch_mon_z (.clk(clk), .sample(sample), .samplep(samplep), .samplez(samplez));
endmodule
