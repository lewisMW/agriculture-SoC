`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// rtc_control_2.v (open version)
//
// The RTC behind the sensing peripheral (adc_apb_wrapper_rev2), for the open
// SoC. Same module name, parameters and port list as the team's
// agriculture_soc_main/RTC/rtc_control_2.v, which wraps a licensed RTC; this one
// is built only on the team's own counter-and-match idea of
// agriculture_soc_main/RTC/rtc_control.v (a seconds counter, a value it is
// matched against, an interrupt flag) and gives the wrapper the same behaviour:
//
//   - a seconds counter (the time), advanced by the 1 Hz tick;
//   - a periodic alarm: alarm_offset seconds after it is armed it becomes
//     pending (ctrl_intr_flag); while poll_enable is high a pending alarm is
//     serviced at once with a one-cycle rtc_trig pulse (one ADC sample) and
//     the alarm is re-armed from that moment. While poll_enable is low the
//     alarm still becomes pending but is not serviced; it is serviced (one
//     sample) as soon as poll_enable returns. An alarm_offset of 0 counts as 1.
//     A changed alarm_offset re-arms the alarm at once (now + new offset)
//     without a sample, unless an alarm is pending, which is serviced first;
//   - firmware access to the time through the APB passthrough (below).
//
// Clock domains. Everything here runs on PCLK. CLK1HZ is only sampled: a
// two-flop synchroniser and an edge detector turn each rising edge into a
// one-PCLK tick that advances the counter. There is no multi-bit crossing at
// all (the team's rtc_control.v kept the counter on CLK1HZ and copied all 32
// bits through a two-flop synchroniser, which can tear a value that changes
// during the copy).
//
// Resets, as the team's version: the time counter and the tick synchroniser
// are reset by nPOR only, so the time survives an APB (PRESETn) reset; only
// a power-on reset clears it. The alarm logic is reset by PRESETn and re-arms
// against the kept time.
//
// The alarm is counted in elapsed ticks since the arm (the "match" is that
// count reaching the armed period), not as a match against the time of day,
// so firmware setting the time can neither skip an alarm nor delay one: the
// cases the team's version needed a watchdog for (offset 0, a tick between
// reading the time and arming, the time set past the alarm) cannot occur.
//
// APB passthrough, register map of this block (byte offsets as the wrapper
// passes them: its RTC region 0x200-0x21C maps to 0x000-0x01C here). Every
// access completes at once (PREADY 1) and never errors:
//   0x000 TIME    (RO) the time: seconds counted since power-on, or since the
//                      last write to LOAD
//   0x004 ALARM   (RO) the armed alarm period in seconds (alarm_offset, 0 -> 1)
//   0x008 LOAD    (RW) a write sets the time to the written value; reads the
//                      time, like TIME
//   0x00C CTRL    (RO) reads 1 (the counter always runs); writes are ignored
//                      (the wrapper forces bit 0 of a write to this word to 1)
//   0x010 STATUS  (RO) [0] alarm pending, [1] poll_enable
//   0x014 ELAPSED (RO) seconds since the alarm was armed
//   0x018, 0x01C       read 0
// TIME and LOAD are at the offsets of the team's rtc_control.v map.
// -----------------------------------------------------------------------------

// ADDR_WIDTH is kept for the port-list compatibility with the team's version;
// the passthrough address is 12 bits as there.
/* verilator lint_off UNUSEDPARAM */
module rtc_control_2 #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 12
)(
/* verilator lint_on UNUSEDPARAM */
    // System
    input  wire                  PCLK,
    input  wire                  PRESETn,
    input  wire                  CLK1HZ,

    // Power-on reset: must survive the APB reset
    input  wire                  nPOR,

    // Control interface from the wrapper
    input  wire [DATA_WIDTH-1:0] alarm_offset,     // seconds between alarms
    input  wire                  poll_enable,      // 1 = autonomous polling on

    // Status outputs to the wrapper
    output reg  [DATA_WIDTH-1:0] ctrl_time_value,  // the time at the last arm
    output reg                   ctrl_intr_flag,   // alarm pending
    output reg                   rtc_trig,         // 1-cycle pulse when an alarm is serviced

    // APB passthrough (external master)
    input  wire        PSEL,
    input  wire        PENABLE,
    input  wire        PWRITE,
    // only the word index inside the 32-byte RTC region is decoded: the
    // wrapper selects this block for that region only
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [11:0] PADDR,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire [31:0] PWDATA,
    output reg  [31:0] PRDATA,
    output wire        PREADY,
    output wire        PSLVERR
);

localparam [2:0] W_TIME    = 3'd0,
                 W_ALARM   = 3'd1,
                 W_LOAD    = 3'd2,
                 W_CTRL    = 3'd3,
                 W_STATUS  = 3'd4,
                 W_ELAPSED = 3'd5;

// word index inside the 32-byte window; the wrapper only selects this block
// for its RTC region, so PADDR[11:5] is always 0 here
wire [2:0] word = PADDR[4:2];
wire       load_wr = PSEL && PENABLE && PWRITE && (word == W_LOAD);

// -----------------------------------------------------------------------------
// The 1 Hz tick: synchronised into PCLK, one PCLK pulse per rising edge.
// Reset by nPOR, so an APB reset neither loses a tick nor makes one up.
// -----------------------------------------------------------------------------
reg tick_s1, tick_s2, tick_s3;
always @(posedge PCLK or negedge nPOR) begin
    if (!nPOR) {tick_s1, tick_s2, tick_s3} <= 3'b000;
    else       {tick_s1, tick_s2, tick_s3} <= {CLK1HZ, tick_s1, tick_s2};
end
wire tick = tick_s2 & ~tick_s3;

// -----------------------------------------------------------------------------
// The time: reset by nPOR only. A LOAD write takes precedence over a tick in
// the same cycle.
// -----------------------------------------------------------------------------
reg [31:0] rtc_time;
always @(posedge PCLK or negedge nPOR) begin
    if (!nPOR)        rtc_time <= 32'd0;
    else if (load_wr) rtc_time <= PWDATA;
    else if (tick)    rtc_time <= rtc_time + 32'd1;
end

// -----------------------------------------------------------------------------
// The alarm: reset by PRESETn. elapsed counts ticks since the arm; when it
// reaches armed_offset the alarm is pending until serviced.
// -----------------------------------------------------------------------------
wire [31:0] eff_offset = (alarm_offset[31:0] == 32'd0) ? 32'd1 : alarm_offset[31:0];
reg  [31:0] armed_offset;
reg  [31:0] elapsed;
reg         alarm_pend;
wire        elapsed_due = ({1'b0, elapsed} + 33'd1 >= {1'b0, armed_offset});

always @(posedge PCLK or negedge PRESETn) begin
    if (!PRESETn) begin
        armed_offset    <= 32'd0;       // differs from any eff_offset: arms at once
        elapsed         <= 32'd0;
        alarm_pend      <= 1'b0;
        rtc_trig        <= 1'b0;
        ctrl_time_value <= 32'd0;
    end else begin
        rtc_trig <= 1'b0;
        if (alarm_pend) begin
            // service a pending alarm while polling is on: one sample, and
            // re-arm from now with the current offset
            if (poll_enable) begin
                rtc_trig        <= 1'b1;
                alarm_pend      <= 1'b0;
                elapsed         <= 32'd0;
                armed_offset    <= eff_offset;
                ctrl_time_value <= rtc_time;
            end
        end else if (eff_offset != armed_offset) begin
            // new period (or the first arm after reset): arm from now, no sample
            elapsed         <= 32'd0;
            armed_offset    <= eff_offset;
            ctrl_time_value <= rtc_time;
        end else if (tick) begin
            if (elapsed_due) begin
                alarm_pend <= 1'b1;
                elapsed    <= 32'd0;
            end else begin
                elapsed    <= elapsed + 32'd1;
            end
        end
    end
end

always @(posedge PCLK or negedge PRESETn) begin
    if (!PRESETn) ctrl_intr_flag <= 1'b0;
    else          ctrl_intr_flag <= alarm_pend;
end

// -----------------------------------------------------------------------------
// APB passthrough
// -----------------------------------------------------------------------------
always @(*) begin
    case (word)
        W_TIME:    PRDATA = rtc_time;
        W_ALARM:   PRDATA = armed_offset;
        W_LOAD:    PRDATA = rtc_time;
        W_CTRL:    PRDATA = 32'd1;
        W_STATUS:  PRDATA = {30'd0, poll_enable, alarm_pend};
        W_ELAPSED: PRDATA = elapsed;
        default:   PRDATA = 32'd0;
    endcase
end

assign PREADY  = 1'b1;
assign PSLVERR = 1'b0;

endmodule
