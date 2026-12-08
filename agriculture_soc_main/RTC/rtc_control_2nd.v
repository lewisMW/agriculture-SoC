// -----------------------------------------------------------------------------
// GENERATED FILE: do not edit. Written by agriculture_soc_main/Wrapper/mk_2nd.py
// from agriculture_soc_main/RTC/rtc_control_v1core.v; change that file or the script and run the
// script again (mk_2nd.py --check fails while this copy is stale).
//
// Module rtc_control_2nd: the adapter of the first team's RTC (rtc_control,
// RTC/rtc_control.v) a second time, for the SECOND sensing peripheral. The text
// below is the source's; what differs:
//   - the module name: rtc_control_2nd. (RTC/rtc_control_2.v, the first peripheral's
//     RTC control, declares rtc_control_2 as well; this one is the second
//     peripheral's when mk_2nd.py's RTC is "first_team", and is not instantiated
//     otherwise.) The core it drives, rtc_control of RTC/rtc_control.v, is the first
//     team's file as it is.
//   - a passthrough read whose two samples differ is re-run at most three times
//     (rr_n; the fourth run completes with its last sample), so that a tick faster
//     than the rule (rtc_prescale 0 or 1) cannot hold the bus for ever. Within the
//     rule no read is re-run twice and the copy behaves as the source, cycle for
//     cycle.
// Everything the text below says of the source's module holds for this one,
// read with those differences.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// rtc_control_v1core.v
//
// rtc_control_2 (the module name, parameters and ports of RTC/rtc_control_2.v,
// as adc_apb_wrapper_rev2 instantiates it) built on the RTC control that the
// first digital team wrote in 2025, RTC/rtc_control.v, instantiated as u_core.
// The time (its seconds counter on CLK1HZ, with load), the alarm match (its
// match register and comparator), the alarm interrupt (its flag, mask and
// clear) and the firmware-visible registers are that module's. No licensed
// block. This file is the "control unit" the core was designed to be driven
// by, through its control-unit interface (ctrl_read_time_en/ctrl_time_value,
// ctrl_set_match_en/ctrl_match_value, ctrl_clear_intr, ctrl_intr_flag), plus
// the resets, the clock-domain discipline and the APB passthrough.
//
// Behaviour given to the wrapper (as rtc_control_2.v):
//   - the time: the core's counter, +1 per CLK1HZ rising edge ("tick");
//   - a periodic alarm: arming reads the time T (control-unit read) and writes
//     the match T + n - 1, so the core's flag rises at the tick on which the
//     counter reaches T + n (n = alarm_offset, 0 counts as 1). While
//     poll_enable is high a seen alarm is served at once: one-PCLK rtc_trig
//     (one ADC sample) and a re-arm from that tick, so samples come every
//     alarm_offset ticks. While poll_enable is low a seen alarm is held
//     pending (ctrl_intr_flag) and served when poll_enable returns (one
//     sample at once, then the period from the last tick).
//   - the match is against the time of day, as today's chip: if firmware
//     loads a time that reaches the match early the alarm comes early; if no
//     match comes, the alarm is served one tick after it was due (watchdog),
//     so a sample is never later than alarm_offset + 1 ticks after the arm.
//   - a changed alarm_offset re-arms at the next tick (the new period counted
//     from the last tick), without a sample: an alarm of the old period due on
//     that tick is cancelled, a pending alarm is served first.
//   - resets: the core (counter, registers, flag) is on the power-on reset
//     nPOR only, so the time and the core's registers survive a system reset
//     (PRESETn). This file's own logic is reset by PRESETn or nPOR and re-arms
//     against the kept time.
//
// Firmware registers through the passthrough: the core's own map. Byte
// offsets in the wrapper's RTC region (the wrapper passes 0x000-0x01C, this
// file presents them to the core at 0x200-0x21C, the core's addresses):
//   0x200 RTCDR   RO  the time (seconds counter)
//   0x204 RTCMR   RO  the armed match value (time + period - 1); written only
//                     by this file's alarm logic, firmware writes are ignored
//   0x208 RTCLR   RW  a write loads the time: the counter takes the value on
//                     the second tick after the write (the core's request/
//                     acknowledge handshake) and counts on from there. Reads
//                     the last value written. A further write within six
//                     ticks of a load is held here and forwarded when that
//                     load is complete (reads show the previous value until
//                     then).
//   0x20C RTCCR   RW  [0] counter enable: reads 1; written 1 at reset by this
//                     file, and bit 0 of every write is forced to 1 (as the
//                     wrapper also does), so firmware cannot stop the time
//   0x210 RTCIMSC RW  [0] alarm interrupt mask; this file writes 1 at every
//                     arm (a 0 from firmware masks at most one alarm, which
//                     is then served by the watchdog)
//   0x214 RTCRIS  RO  [0] raw alarm flag (set on the alarm tick; this file
//                     clears it one tick later, or keeps it while the alarm
//                     is pending if polling was off two ticks before)
//   0x218 RTCMIS  RO  [0] flag AND mask
//   0x21C RTCICR  WO  write 1: the flag clears within a few ticks (through
//                     the core's 1 Hz synchroniser); a pending (paused) alarm
//                     is dropped at once without a sample and re-armed
// PADDR[4:2] selects the word; an address with PADDR[11:5] not 0 (not
// reachable through the wrapper) reads 0 and ignores writes: there are no
// PrimeCell ID registers, this is not a PL031. Every access completes with
// wait states (4 typical, under 20 with a collision or a re-read), never
// PSLVERR.
// Compared with today's chip (PL031 programmer's model): same offsets and
// names; RTCMR is read-only here (the alarm logic owns it, as the chip's
// controller in practice does); a load takes effect on the second tick after
// the write; RTCRIS/RTCMIS stay set for one tick after a served alarm and an
// RTCICR write clears them a few ticks later (the core's clear goes through
// two CLK1HZ flops), and RTCICR also drops a pending alarm; 4 wait states per
// access instead of 0 (13 on a collision). Compared with the open
// version of 5 Dec (TIME/ALARM/LOAD/CTRL/STATUS/ELAPSED): only TIME (0x200)
// and LOAD (0x208) sit at the same offsets; 0x204 reads the match (absolute
// time), not the period; there is no STATUS/ELAPSED word; LOAD is not
// immediate. The core itself has two marked 2026 edits: a declaration moved
// above its first use, and its counter loads once per request (it loaded
// twice and so lost a second on every RTCLR write).
//
// Clock domains. The core keeps its counter and flag on CLK1HZ and its APB
// side on PCLK, with the crossings below. This file makes each one safe from
// outside the core, without changing the core's text:
//   C1 counter -> PCLK (32 bit, 2-flop copy, can tear for one PCLK): every
//      read is double-sampled: the time is used only when two consecutive
//      PCLK samples agree (control-unit reads at each tick; passthrough reads
//      are re-run when the READ and RESP cycle values differ; at most three
//      times in this copy, see fw_ok).
//   C2 load request -> CLK1HZ (one flop): its output is used one whole 1 Hz
//      period later, which is its resolution time (MTBF beyond any concern).
//   C3 load acknowledge -> PCLK (no flop): feeds only the request flop, which
//      is itself used a 1 Hz period later; the lost-request case (a write
//      while acknowledge is high) is avoided by holding back a write for six
//      ticks after a load (see RTCLR).
//   C4 RTCLR value -> counter (32 bit): held stable by the same rule while a
//      load is in flight; the core's PCLK side and the six-tick count are on
//      nPOR, so a system reset cannot clear either mid-load.
//   C5 RTCCR enable -> counter/flag enable: changes once per power-on (0 -> 1,
//      while the counter is still 0, so it cannot tear), forced 1 afterwards.
//   C6 RTCMR value -> comparator, C7 clear request -> 2-flop synchroniser:
//      driven only by this file and changed only in the first few PCLK after
//      a tick is seen, so they are stable at every CLK1HZ edge (edge-aligned
//      handshake; the minimum below keeps that true). The clear is a level
//      held across a known edge, not the core's one-PCLK pulse.
//   C8 flag -> PCLK: a 2-flop synchroniser here (fl_s1/fl_s2).
//   C9 flag -> read data (RTCRIS/RTCMIS): read data is captured in flops and
//      used a cycle later (rd_a/rd_b), with the C1 re-read.
//   Resets: nRTCRST and the core's PCLK reset are made here from nPOR (assert
//   at once, release in step with CLK1HZ / PCLK).
// The clear request and the match must not change near a CLK1HZ edge: this
// needs a CLK1HZ period of at least 32 PCLK (rtc_prescale >= 16).
//
// Alarm and the core's clear latency. The core clears its flag on the second
// CLK1HZ edge after the request is held across an edge, and a clear wins over
// a match on the same edge. So this file asks for a clear across the edge
// before each due tick (the flag is cleared one tick after it rises) and
// never on the due ticks that the current period will reach; it trusts a set
// flag before the due tick only after a clear has landed since the arm; and
// it keeps the history of its clear requests, edge by edge (on the power-on
// reset, so a system reset does not lose it). After a re-arm between ticks a
// clear requested for the old period can land on the new due tick and hide
// its match: that tick is then served on the count. With a period of 1 the
// flag cannot fall between two ticks: it stays set and each due tick takes
// it as that tick's alarm.
// -----------------------------------------------------------------------------

/* verilator lint_off UNUSEDPARAM */
module rtc_control_2nd #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 12
)(
/* verilator lint_on UNUSEDPARAM */
    // System
    input  wire                  PCLK,
    input  wire                  PRESETn,
    input  wire                  CLK1HZ,

    // Power-on reset: survives the system reset
    input  wire                  nPOR,

    // Control interface from the wrapper
    input  wire [DATA_WIDTH-1:0] alarm_offset,     // ticks between alarms (0 = 1)
    input  wire                  poll_enable,      // 1 = serve alarms (sample)

    // Status outputs to the wrapper
    output reg  [DATA_WIDTH-1:0] ctrl_time_value,  // the time at the last arm
    output reg                   ctrl_intr_flag,   // an alarm is pending (polling off)
    output reg                   rtc_trig,         // one PCLK per served alarm

    // APB passthrough (the wrapper's RTC region, 0x000-0x01C)
    input  wire        PSEL,
    input  wire        PENABLE,
    input  wire        PWRITE,
    // byte offset in the 32-byte RTC region; [1:0] are not decoded
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [11:0] PADDR,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire [31:0] PWDATA,
    output wire [31:0] PRDATA,
    output wire        PREADY,
    output wire        PSLVERR
);

localparam [11:0] A_DR   = 12'h200,
                  A_LR   = 12'h208,
                  A_CR   = 12'h20C,
                  A_IMSC = 12'h210,
                  A_ICR  = 12'h21C;

// -----------------------------------------------------------------------------
// Declarations
// -----------------------------------------------------------------------------
// resets
reg         npor_s1, npor_s2, nrst_s1, nrst_s2;
wire        npor_pclk, nRTCRST, rst_n;
// the core's ports
reg         core_psel, core_penable, core_pwrite;
reg  [11:0] core_paddr;
reg  [31:0] core_pwdata;
wire [31:0] core_prdata;
wire        core_pready;
wire        core_intr;          // its ctrl_intr_flag: the flag AND the mask
wire [31:0] core_time;          // its ctrl_time_value
wire        read_time;          // its ctrl_read_time_en
reg         match_en;           // its ctrl_set_match_en
reg  [31:0] match_val;          // its ctrl_match_value
reg         clr_req;            // its ctrl_clear_intr: a level, changed only after a tick
// synchronisers and the tick sequence
reg         ck_s1, ck_s2, ck_s3, fl_s1, fl_s2, rr_s1, rr_s2;
wire        tick, flag, cnt_up;
reg  [2:0]  tseq;
reg  [31:0] time_q;
wire        decide, time_stable;
// alarm
wire [31:0] eff_offset;
reg         armed;              // a match is armed and its alarm not yet seen
reg         overdue;            // the due tick passed without the flag: serve at the next tick
reg         arm_req;            // arm at the next tick (reset, resume, dropped alarm)
reg         fresh;              // a clear has landed since the arm
reg  [31:0] rem;                // the due tick is rem ticks after the last decided tick
reg  [31:0] armed_p;            // the period of the current arm
reg         h1, h2, h3;         // clr_req as held across the last edge, the one before, ...
reg         imsc_req;           // RTCIMSC = 1 to be written (each arm)
// the core's APB port
reg  [1:0]  cb_st, cb_src;
reg         cb_defer;           // firmware access answered here (held-back RTCLR, outside the map)
reg  [1:0]  cb_hold;            // PCLK to wait after a reset before the first transfer
reg         fw_taken;           // the transfer on PSEL is being served
reg         last_fw;            // the last transfer served was the firmware's
reg  [31:0] rd_a, rd_b;         // read data in the core's READ and RESP cycles
reg  [31:0] lr_buf;             // a held-back RTCLR value
reg         lr_pend;
reg  [2:0]  lr_ticks;           // ticks still to wait after a load write
reg         init_ccr;           // RTCCR = 1 still to be written (after a reset)
reg         icr_evt;            // firmware wrote 1 to RTCICR
reg  [1:0]  rr_n;               // re-runs of the passthrough read under way
wire [2:0]  fw_word;
wire        fw_req, own_req, lr_busy, cb_fw, cb_done, fw_ok, cb_imsc_done;

// -----------------------------------------------------------------------------
// Resets
// -----------------------------------------------------------------------------
// The core's PCLK half: nPOR, released in step with PCLK.
always @(posedge PCLK or negedge nPOR) begin
    if (!nPOR) {npor_s1, npor_s2} <= 2'b00;
    else       {npor_s1, npor_s2} <= {1'b1, npor_s1};
end
assign npor_pclk = npor_s2;

// The core's 1 Hz half (nRTCRST): nPOR, released in step with CLK1HZ (the
// second CLK1HZ edge after nPOR; the PCLK copy is released long before). The
// AND with the PCLK copy only matters in simulation: one that starts with
// nPOR already low and CLK1HZ stopped (as the divider holds it in reset) has
// no edge to reset the two CLK1HZ flops, but PCLK gives one.
always @(posedge CLK1HZ or negedge nPOR) begin
    if (!nPOR) {nrst_s1, nrst_s2} <= 2'b00;
    else       {nrst_s1, nrst_s2} <= {1'b1, nrst_s1};
end
assign nRTCRST = nrst_s2 & npor_pclk;

// This file's alarm and bus logic: the system reset or the power-on reset.
assign rst_n = PRESETn & npor_pclk;

// -----------------------------------------------------------------------------
// The core: the first team's RTC control
// -----------------------------------------------------------------------------
// Its PSLVERR (always 0), RTCINTR and rtc_trig (both equal ctrl_intr_flag)
// are not needed here.
/* verilator lint_off PINCONNECTEMPTY */
rtc_control #(
    .DATA_WIDTH (32),
    .ADDR_WIDTH (12)
) u_core (
    .PCLK              (PCLK),
    .PRESETn           (npor_pclk),
    .PSEL              (core_psel),
    .PENABLE           (core_penable),
    .PWRITE            (core_pwrite),
    .PADDR             (core_paddr),
    .PWDATA            (core_pwdata),
    .PRDATA            (core_prdata),
    .PREADY            (core_pready),
    .PSLVERR           (),
    .CLK1HZ            (CLK1HZ),
    .nRTCRST           (nRTCRST),
    .nPOR              (nPOR),
    .RTCINTR           (),
    .rtc_trig          (),
    .ctrl_read_time_en (read_time),
    .ctrl_time_value   (core_time),
    .ctrl_set_match_en (match_en),
    .ctrl_match_value  (match_val),
    .ctrl_clear_intr   (clr_req),
    .ctrl_intr_flag    (core_intr),
    .test_mask_enable  (1'b0)
);
/* verilator lint_on PINCONNECTEMPTY */

// -----------------------------------------------------------------------------
// Synchronisers into PCLK
// -----------------------------------------------------------------------------
// CLK1HZ: one PCLK "tick" per rising edge, 2-3 PCLK after it. On the
// power-on reset, so a system reset neither loses nor invents a tick.
always @(posedge PCLK or negedge npor_pclk) begin
    if (!npor_pclk) {ck_s1, ck_s2, ck_s3} <= 3'b000;
    else            {ck_s1, ck_s2, ck_s3} <= {CLK1HZ, ck_s1, ck_s2};
end
assign tick = ck_s2 & ~ck_s3;

// The core's flag (C8) and its counter reset (counter running; nRTCRST is
// an asynchronous reset of the core and is sampled here on purpose).
/* verilator lint_off SYNCASYNCNET */
always @(posedge PCLK or negedge rst_n) begin
    if (!rst_n) begin
        {fl_s1, fl_s2} <= 2'b00;
        {rr_s1, rr_s2} <= 2'b00;
    end else begin
        {fl_s1, fl_s2} <= {core_intr, fl_s1};
        {rr_s1, rr_s2} <= {nRTCRST, rr_s1};
    end
end
/* verilator lint_on SYNCASYNCNET */
assign flag   = fl_s2;
assign cnt_up = rr_s2;

// -----------------------------------------------------------------------------
// The tick sequence. Everything this file sends to the core's 1 Hz half
// changes in the first PCLK after a tick, never near a CLK1HZ edge:
//   tseq[0], tseq[1]  read the time (two samples, C1)
//   tseq[2]           decide: alarm, arm, clear request; the match write
//                     (ctrl_set_match_en) follows in the next PCLK
// -----------------------------------------------------------------------------
always @(posedge PCLK or negedge rst_n) begin
    if (!rst_n) begin
        tseq   <= 3'b000;
        time_q <= 32'd0;
    end else begin
        tseq   <= {tseq[1:0], tick};
        time_q <= core_time;
    end
end
assign read_time   = tseq[0] | tseq[1];
assign decide      = tseq[2];
assign time_stable = (core_time == time_q);

// -----------------------------------------------------------------------------
// The clear request and its history. The flag rises on edge k when the
// counter equals the match before k and no clear lands on k; a clear lands on
// edge k when clr_req was held across edge k-2. At a decide step (after tick
// k): h1 = held across k (lands on k+2), h2 = across k-1 (lands on k+1),
// h3 = across k-2 (landed on k); the new clr_req is held across k+1 and lands
// on k+3. On the power-on reset: a system reset keeps the request as it is
// and the history exact.
// -----------------------------------------------------------------------------
reg d_clr;   // from the decision below
always @(posedge PCLK or negedge npor_pclk) begin
    if (!npor_pclk) begin
        {h3, h2, h1} <= 3'b000;
        clr_req      <= 1'b0;
    end else begin
        if (tick)   {h3, h2, h1} <= {h2, h1, clr_req};
        if (decide) clr_req      <= d_clr;
    end
end

// -----------------------------------------------------------------------------
// Alarm decision, once per tick (combinational, used when decide is high)
// -----------------------------------------------------------------------------
assign eff_offset = (alarm_offset[31:0] == 32'd0) ? 32'd1 : alarm_offset[31:0];

// A clear requested now lands three ticks on: never on a due tick of the
// current period (r ticks after this tick, then every p).
function automatic prot3;
    input [31:0] r;
    input [31:0] p;
    begin
        prot3 = (r == 32'd3) ||
                (r == 32'd2 && p == 32'd1) ||
                (r == 32'd1 && (p == 32'd1 || p == 32'd2));
    end
endfunction

reg         d_alarm, d_arm, d_trig, d_pend, d_armed, d_overdue, d_armreq;
reg  [31:0] d_rem, d_p;
always @(*) begin
    d_alarm   = 1'b0;
    d_arm     = 1'b0;
    d_trig    = 1'b0;
    d_pend    = ctrl_intr_flag;
    d_armed   = armed;
    d_overdue = overdue;
    d_armreq  = arm_req;
    d_rem     = rem;
    d_p       = armed_p;

    // 1. the alarm on this tick? (a period changed since the last tick re-arms
    //    instead, below: the old alarm is cancelled, as a change between ticks
    //    re-arms at once in the PL031 version)
    if (armed) begin
        if (overdue)
            d_alarm = 1'b1;                     // watchdog: one tick after due
        else if (eff_offset != armed_p)
            d_alarm = 1'b0;
        else if (flag && (fresh || rem == 32'd1))
            d_alarm = 1'b1;                     // the core's match
        else if (rem == 32'd1 && h3)
            d_alarm = 1'b1;                     // due, match hidden by our clear
        else if (rem == 32'd1) begin
            d_overdue = 1'b1;                   // due, no match
            d_rem     = 32'd0;
        end else
            d_rem     = rem - 32'd1;
    end

    // 2. serve it or hold it; (re-)arm
    if (d_alarm) begin
        d_armed   = 1'b0;
        d_overdue = 1'b0;
        if (poll_enable) begin
            d_trig = 1'b1;
            d_arm  = 1'b1;
            d_rem  = eff_offset;                // due eff_offset ticks from this one
        end else
            d_pend = 1'b1;
    end else if (!ctrl_intr_flag && (arm_req || (armed && eff_offset != armed_p))) begin
        d_arm  = 1'b1;                          // from the last tick (event between ticks)
        d_rem  = (eff_offset == 32'd1) ? 32'd1 : eff_offset - 32'd1;
    end

    if (d_arm) begin
        if (time_stable && cnt_up && !init_ccr) begin
            d_armed   = 1'b1;
            d_overdue = 1'b0;
            d_armreq  = 1'b0;
            d_p       = eff_offset;
        end else begin
            d_arm     = 1'b0;                   // time not readable yet: next tick
            d_armed   = 1'b0;
            d_armreq  = 1'b1;
        end
    end

    // 3. the clear request for the next edge: to clear a set flag, or (while
    //    polling) one tick after an alarm due on the next two ticks; never
    //    while an alarm is pending (RTCRIS then stays set)
    d_clr = !d_pend &&
            (flag || (poll_enable && d_armed && (d_rem == 32'd1 || d_rem == 32'd2))) &&
            !(d_armed && prot3(d_rem, d_p));
end

always @(posedge PCLK or negedge rst_n) begin
    if (!rst_n) begin
        armed           <= 1'b0;
        overdue         <= 1'b0;
        arm_req         <= 1'b1;
        fresh           <= 1'b0;
        rem             <= 32'd0;
        armed_p         <= 32'd1;
        match_en        <= 1'b0;
        match_val       <= 32'd0;
        ctrl_time_value <= 32'd0;
        ctrl_intr_flag  <= 1'b0;
        rtc_trig        <= 1'b0;
        imsc_req        <= 1'b1;
    end else begin
        rtc_trig <= 1'b0;
        match_en <= 1'b0;
        if (cb_imsc_done) imsc_req <= 1'b0;
        if (decide) begin
            armed          <= d_armed;
            overdue        <= d_overdue;
            arm_req        <= d_armreq;
            rem            <= d_rem;
            armed_p        <= d_p;
            ctrl_intr_flag <= d_pend;
            rtc_trig       <= d_trig;
            fresh          <= d_arm ? 1'b0 : (fresh | h3);
            if (d_arm) begin
                match_en        <= 1'b1;
                match_val       <= core_time + d_rem - 32'd1;
                ctrl_time_value <= core_time;
                imsc_req        <= 1'b1;
            end
        end else if (ctrl_intr_flag && poll_enable) begin
            // polling resumed: serve the pending alarm now, re-arm at the next tick
            rtc_trig       <= 1'b1;
            ctrl_intr_flag <= 1'b0;
            arm_req        <= 1'b1;
        end else if (icr_evt && ctrl_intr_flag) begin
            // firmware cleared the alarm: drop the pending one, re-arm
            ctrl_intr_flag <= 1'b0;
            arm_req        <= 1'b1;
        end
    end
end

// -----------------------------------------------------------------------------
// The core's APB port: one master for the firmware passthrough, this file's
// own writes (RTCCR, RTCIMSC) and a held-back RTCLR write. Every transfer is
// SETUP, then ACCESS until the core's PREADY.
// -----------------------------------------------------------------------------
localparam [1:0] CB_IDLE = 2'd0, CB_SETUP = 2'd1, CB_ACCESS = 2'd2, CB_END = 2'd3;
localparam [1:0] SRC_FW = 2'd0, SRC_CCR = 2'd1, SRC_IMSC = 2'd2, SRC_LR = 2'd3;

assign fw_word      = PADDR[4:2];
assign fw_req       = PSEL & ~fw_taken;
assign lr_busy      = (lr_ticks != 3'd0);
assign own_req      = init_ccr | imsc_req | (lr_pend & ~lr_busy);
assign cb_fw        = (cb_src == SRC_FW);
assign cb_done      = (cb_st == CB_END);
// A read is re-run at most three times: the fourth run completes with the
// sample of the core's RESP cycle (rd_b, the time as it stood a few PCLK
// earlier) even if its two samples differ. Within the rule above (a tick of
// at least 32 PCLK) no read is re-run twice, so the bound is never reached;
// with a faster tick (rtc_prescale 0 or 1 makes the time change every two
// PCLK) the samples may never agree, and the bus must not wait for ever.
assign fw_ok        = cb_done & cb_fw & (core_pwrite | cb_defer | (rd_a == rd_b) | (rr_n == 2'd3));
// (a deferred or outside-the-map read has rd_a = rd_b = 0)
assign cb_imsc_done = cb_done & (cb_src == SRC_IMSC);

always @(posedge PCLK or negedge rst_n) begin
    if (!rst_n) begin
        cb_st        <= CB_IDLE;
        cb_src       <= SRC_FW;
        cb_defer     <= 1'b0;
        cb_hold      <= 2'd3;
        fw_taken     <= 1'b0;
        last_fw      <= 1'b0;
        core_psel    <= 1'b0;
        core_penable <= 1'b0;
        core_pwrite  <= 1'b0;
        core_paddr   <= A_DR;
        core_pwdata  <= 32'd0;
        rd_a         <= 32'd0;
        rd_b         <= 32'd0;
        lr_buf       <= 32'd0;
        lr_pend      <= 1'b0;
        init_ccr     <= 1'b1;
        icr_evt      <= 1'b0;
        rr_n         <= 2'd0;
    end else begin
        if (cb_hold != 2'd0)   cb_hold  <= cb_hold - 2'd1;
        if (!decide && icr_evt) icr_evt <= 1'b0;   // taken by the alarm logic
        case (cb_st)
        CB_IDLE: if (cb_hold == 2'd0) begin
            cb_defer <= 1'b0;
            if (fw_req && !(own_req && last_fw)) begin
                fw_taken <= 1'b1;
                cb_src   <= SRC_FW;
                core_pwrite <= PWRITE;
                if (PADDR[11:5] != 7'd0) begin
                    rd_a     <= 32'd0;              // outside the map: read 0, write nothing
                    rd_b     <= 32'd0;
                    cb_defer <= 1'b1;
                    cb_st    <= CB_END;
                end else if (PWRITE && fw_word == 3'd2 && (lr_busy || lr_pend)) begin
                    lr_buf   <= PWDATA;             // a load in flight: hold it back
                    lr_pend  <= 1'b1;
                    cb_defer <= 1'b1;
                    cb_st    <= CB_END;
                end else begin
                    core_psel    <= 1'b1;
                    core_penable <= 1'b0;
                    core_paddr   <= {7'b0010000, fw_word, 2'b00};
                    core_pwdata  <= (fw_word == 3'd3) ? (PWDATA | 32'd1) : PWDATA;
                    cb_st        <= CB_SETUP;
                end
            end else if (own_req) begin
                core_psel    <= 1'b1;
                core_penable <= 1'b0;
                core_pwrite  <= 1'b1;
                cb_st        <= CB_SETUP;
                if (init_ccr) begin
                    cb_src <= SRC_CCR;  core_paddr <= A_CR;   core_pwdata <= 32'd1;
                end else if (imsc_req) begin
                    cb_src <= SRC_IMSC; core_paddr <= A_IMSC; core_pwdata <= 32'd1;
                end else begin
                    cb_src <= SRC_LR;   core_paddr <= A_LR;   core_pwdata <= lr_buf;
                end
            end
        end
        CB_SETUP: begin
            core_penable <= 1'b1;
            cb_st        <= CB_ACCESS;
        end
        CB_ACCESS: begin
            if (!core_pready)
                rd_a <= core_prdata;             // the core's READ cycle
            else begin
                rd_b         <= core_prdata;     // its RESP cycle
                core_psel    <= 1'b0;
                core_penable <= 1'b0;
                cb_st        <= CB_END;
            end
        end
        default: begin   // CB_END
            cb_st   <= CB_IDLE;
            last_fw <= cb_fw;
            if (cb_fw) begin
                fw_taken <= 1'b0;   // done, or re-run a read whose two samples differ
                rr_n     <= fw_ok ? 2'd0 : rr_n + 2'd1;
                if (core_pwrite && !cb_defer && core_paddr == A_ICR && core_pwdata[0])
                    icr_evt <= 1'b1;
            end else begin
                if (cb_src == SRC_CCR) init_ccr <= 1'b0;
                if (cb_src == SRC_LR) lr_pend <= 1'b0;
            end
        end
        endcase
    end
end

// Six ticks from an RTCLR write to the core (its load request, the two load
// edges and the acknowledge are over by then), on the power-on reset like the
// core's load: no further RTCLR write reaches the core before (C3, C4).
always @(posedge PCLK or negedge npor_pclk) begin
    if (!npor_pclk)                                     lr_ticks <= 3'd0;
    else if (core_psel && core_pwrite && core_paddr == A_LR) lr_ticks <= 3'd6;
    else if (tick && lr_busy)                           lr_ticks <= lr_ticks - 3'd1;
end

// To the wrapper: wait states until the core has answered; read data from the
// flops of the core's RESP cycle.
assign PREADY  = (PSEL & PENABLE) ? fw_ok : 1'b1;
assign PRDATA  = (fw_ok & ~core_pwrite) ? rd_b : 32'd0;
assign PSLVERR = 1'b0;

endmodule
