// =====================================================================
// of_rtc_wd_mon.sv -- a bus watchdog on the sensing peripheral's RTC
// passthrough, for the RTL run of ../sw/testcodes/of_rtc_prescale (the first
// peripheral's RTC read at a small rtc_prescale). RTL of the wrapper only: it
// reaches into the design by name (rtc_control_2, ours; never into the PL031).
//
// A second top module beside the SoC Labs testbench. Every PCLK it looks at
// rtc_control_2's passthrough port:
//   - a transfer whose ACCESS phase holds PREADY low for more than
//     +rtcwd_limit=<n> PCLK (default 2000; the design's bound is about 13)
//     prints "[RTCWD] BUS HUNG: ..." and "[RTCWD] ERROR ..." and ends the run
//     ($finish): a hung bus never just runs into the testbench's time-out;
//   - per value of rtc_prescale (the wrapper's register, 0x22C) it counts the
//     passthrough reads (and those of RTCDR), how many were stalled and the
//     longest stall, the PL031's interrupt rising (an alarm), the FSM's
//     missed-alarm watchdog services, and rtc_trig pulses (the samples
//     started), and prints them when rtc_prescale changes and at the end:
//     "[RTCWD] prescale <p>: ...".
// CONTROL, +rtcwd_force_hang: once rtc_prescale is 0, rtc_control_2's
// pt_setup_done is forced to 0, so the passthrough never reaches its ACCESS
// phase and the next RTC transfer can never complete: the run must end with
// "[RTCWD] BUS HUNG".
// =====================================================================
`timescale 1ns/1ps

module of_rtc_wd_mon;
`define RWM nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper

  integer limit, stall, max_stall, n_stalled, n_reads, n_dr, n_writes, n_trig, n_intr, n_wd;
  integer t_reads;
  reg     force_hang, forced, intr_q, started, hung;
  reg [31:0] phase;
  time    t_phase;

  function void summary();
      $display("[RTCWD] prescale %0d: %0d reads (%0d of RTCDR), %0d writes, %0d stalled, longest stall %0d PCLK; alarms (PL031 interrupt rising) %0d, watchdog services %0d, rtc_trig %0d (from %0t to %0t)",
               phase, n_reads, n_dr, n_writes, n_stalled, max_stall, n_intr, n_wd, n_trig, t_phase, $time);
  endfunction

  task clear_counts;
    begin
      max_stall = 0; n_stalled = 0; n_reads = 0; n_dr = 0; n_writes = 0; n_trig = 0; n_intr = 0; n_wd = 0;
    end
  endtask

  initial begin
    limit = 2000;
    if ($value$plusargs("rtcwd_limit=%d", limit)) ;
    force_hang = $test$plusargs("rtcwd_force_hang");
    forced = 1'b0; intr_q = 1'b0; started = 1'b0; hung = 1'b0; stall = 0; t_reads = 0;
    phase = 32'hFFFF_FFFF; t_phase = 0;
    clear_counts;
    $display("[RTCWD] watching the RTC passthrough: a transfer held with PREADY low for %0d PCLK ends the run%s",
             limit, force_hang ? " (CONTROL: forced to hang once rtc_prescale is 0)" : "");
  end

  always @(posedge `RWM.PCLK) begin
    if (`RWM.PRESETn === 1'b1) begin
      if (`RWM.rtc_prescale_reg !== phase) begin
        if (started) summary;
        clear_counts;
        phase = `RWM.rtc_prescale_reg; t_phase = $time; started = 1'b1;
        $display("[RTCWD] rtc_prescale is now %0d at %0t", phase, $time);
        if (force_hang && phase == 0 && !forced) begin
          force `RWM.u_rtc.pt_setup_done = 1'b0;
          forced = 1'b1;
          $display("[RTCWD] CONTROL: rtc_control_2's pt_setup_done forced to 0 at %0t: the next RTC transfer cannot complete", $time);
        end
      end
      // the passthrough (rtc_control_2's port: PSEL is the wrapper's rtc_psel)
      if (`RWM.u_rtc.PSEL === 1'b1 && `RWM.u_rtc.PENABLE === 1'b1) begin
        if (`RWM.u_rtc.PREADY !== 1'b1) begin
          stall = stall + 1;
          if (stall > limit) begin
            summary;
            $display("[RTCWD] BUS HUNG: the RTC %s of 0x%03h (wrapper offset 0x%03h) has held PREADY low for %0d PCLK at %0t; rtc_prescale %0d, FSM state %0d, fsm_psel %b",
                     `RWM.u_rtc.PWRITE ? "write" : "read", `RWM.u_rtc.PADDR, `RWM.PADDR, stall, $time,
                     phase, `RWM.u_rtc.state, `RWM.u_rtc.fsm_psel);
            $display("[RTCWD] ERROR: bus hang on the RTC passthrough; run ended by the watchdog");
            hung = 1'b1;
            $finish;
          end
        end else begin
          if (`RWM.u_rtc.PWRITE === 1'b1) n_writes = n_writes + 1;
          else begin
            n_reads = n_reads + 1; t_reads = t_reads + 1;
            if (`RWM.u_rtc.PADDR[11:2] == 10'h000) n_dr = n_dr + 1;
          end
          if (stall > 0) n_stalled = n_stalled + 1;
          if (stall > max_stall) max_stall = stall;
          stall = 0;
        end
      end
      if (`RWM.u_rtc.rtc_trig === 1'b1) n_trig = n_trig + 1;
      if (`RWM.u_rtc.RTCINTR === 1'b1 && intr_q !== 1'b1) n_intr = n_intr + 1;
      intr_q = `RWM.u_rtc.RTCINTR;
      // the FSM leaves WAITING for a service by its missed-alarm watchdog in this cycle
      if (`RWM.u_rtc.state == 5'd10 && `RWM.u_rtc.wd_expired && `RWM.u_rtc.RTCINTR !== 1'b1 &&
          `RWM.u_rtc.PSEL !== 1'b1 && `RWM.u_rtc.poll_enable === 1'b1 &&
          !(`RWM.u_rtc.rtc_enabled !== 1'b1 && `RWM.u_rtc.nrtcrst_pclk === 1'b1))
        n_wd = n_wd + 1;
    end
  end

  final begin
    if (started && !hung) summary;
    $display("[RTCWD] end: %0d RTC reads completed in the run; %s", t_reads, hung ? "ENDED BY A BUS HANG" : "no bus hang");
  end
endmodule
