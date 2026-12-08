`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// FSM/wrapper_control.v: holds module wrapper_control_2, not wrapper_control  (v1core: this header block is added)
//
// The sampling FSM of the sensing peripheral: module wrapper_control_2, with
// the name, parameter and ports of FSM/wrapper_control_2.v, so either file
// can be put in the file list. Its working logic is the project's first state
// machine, FSM/wrapper_control.v as at commit d46e869 (May 2025), by the
// author of the first state machine: same states, same arcs, same outputs,
// in its own text. What the peripheral needs today and that machine did not
// have is added in marked blocks:
//   - its ports carry today's names; the original's signal names stay inside
//     (rst, rtc_trig, adc_ready, adc_done, adc_enable, adc_start,
//     apb_fifo_ready) and are tied to the ports in the first added block;
//   - the ADC stays enabled from ENABLE_ADC to the end of MEASUREMENT_START
//     (the SAR needs en until its conversion is done), and the FIFO write is
//     the one cycle after completion (POST_CHECK_FIFO), when the wrapper holds
//     the new sample;
//   - the reviewed fixes of the present FSM: the conversion timeout (FIX-2),
//     the stale-conversion guard (FSM-STALE, FSM-STALE-2) and the two sticky
//     error flags, as in wrapper_control_2.v.
// Original lines that had to change carry a "v1core:" comment that gives the
// original text. Every other line between the define block and endmodule that
// is not inside a "v1core added" block is the original's, unchanged.
//
// One difference from wrapper_control_2, by design of the original: after the
// write the FIFO is checked again (POST_CHECK_FIFO); if it is full then, the
// FIFO has dropped the push, and the machine spends one cycle in
// SIGNAL_FIFO_FULL and sets err_fifo_full. In the wrapper this cannot happen
// (only this FSM pushes, and it pushes only after a pre-check found room), so
// there the two modules behave identically, cycle for cycle.
// -----------------------------------------------------------------------------
`define IDLE 5'd0   //waiting for trigger
`define PRE_CHECK_FIFO 5'd1
`define ENABLE_ADC 5'd2
`define ADC_WARMUP 5'd3
`define MEASUREMENT_START 5'd4
`define POST_CHECK_FIFO 5'd5
`define SIGNAL_FIFO_FULL 5'd6
`define ERR_FIFO_PRE_CHECK_FAIL 5'd7
// v1core added (FIX-2): the timeout state. It needs no case item of its own:
// the original's default arm (ADC off, no write, back to IDLE) is exactly it.
`define ERR_ADC_TIMEOUT 5'd8

module wrapper_control_2 #(  // v1core: was "module wrapper_control("
    parameter CONV_TIMEOUT = 1344   // v1core added: PCLK; the wrapper passes 4 calibrations' worth
) (                                 // v1core added
    input  wire clk,
    input  wire rstn,            // v1core: was "input  wire rst," (now active low, as PRESETn)

    input wire sample_trig,      // v1core: was "input wire rtc_trig," (RTC alarm or firmware trigger)

    input wire fifo_full,
    output reg fifo_write_en,

    output wire adc_en,          // v1core: was "output reg adc_enable," (now adc_enable | adc_start)
    input wire adc_valid,        // v1core: was "input wire adc_ready," (adc_ready and adc_done come from it)
                                 // v1core: "output reg adc_start," and "input wire adc_done," are inside now

    output reg err_fifo_full,    // v1core: was "output reg apb_fifo_ready" (now set by it, sticky)
    output reg err_adc_timeout   // v1core added (FIX-2)
);

reg [4:0] current_state, next_state;

// ---- v1core added: today's ports on the original's signal names -------------
wire rst = ~rstn;                            // the original's reset, active high
wire rtc_trig = sample_trig;                 // begin one sampling cycle
reg  adc_enable, adc_start, apb_fifo_ready;  // the original's outputs, now internal
reg  adc_quiet;    // FSM-STALE: no conversion nobody asked for is in flight
reg  adc_valid_q;  // adc_valid last cycle, for its rising edge
reg  tmo_q;        // FSM-STALE-2: the state was ERR_ADC_TIMEOUT last cycle
wire adc_ready = !adc_valid && adc_quiet;    // our conversion has started
wire adc_done = adc_valid;                   // and has completed
assign adc_en = adc_enable | adc_start;      // the ADC is held enabled throughout
// FIX-2: cycles spent waiting for the ADC (ADC_WARMUP, MEASUREMENT_START)
localparam          TW       = (CONV_TIMEOUT > 1) ? $clog2(CONV_TIMEOUT) : 1;
localparam integer  TMO_MAX  = CONV_TIMEOUT - 1;
localparam [TW-1:0] TMO_LAST = TMO_MAX[TW-1:0];    // last allowed waiting cycle
reg  [TW-1:0] tmo_cnt;
wire          tmo_hit = (tmo_cnt == TMO_LAST);
// ---- end of v1core added ----------------------------------------------------

always @(*) begin
    adc_enable     <= 1'b0;
    adc_start      <= 1'b0;
    fifo_write_en  <= 1'b0;
    apb_fifo_ready <= 1'b0;

    next_state <= current_state ;

    case (current_state)
        `IDLE: begin
            adc_enable     <= 1'b0;
            adc_start      <= 1'b0;
            fifo_write_en  <= 1'b0;
            apb_fifo_ready <= 1'b0;

            if (rtc_trig)
                next_state <= `PRE_CHECK_FIFO;
        end

        `PRE_CHECK_FIFO: begin
            if (!fifo_full)
                next_state <= `ENABLE_ADC;
            else
                next_state <= `ERR_FIFO_PRE_CHECK_FAIL;
        end

        `ENABLE_ADC: begin
            adc_enable <= 1;  // v1core: was "adc_enable = 1;" (blocking: under event-driven simulators the default "<= 1'b0" above overrode it)

            next_state <= `ADC_WARMUP;
        end

        `ADC_WARMUP: begin
            if (adc_ready)
                next_state <= `MEASUREMENT_START;
            // ---- v1core added: keep the ADC enabled; FIX-2 timeout (wins) ----
            adc_enable <= 1;
            if (tmo_hit)
                next_state <= `ERR_ADC_TIMEOUT;
            // ---- end of v1core added ----
        end

        `MEASUREMENT_START: begin
            adc_start <= 1;
            // v1core: "fifo_write_en <= 1;" moved to POST_CHECK_FIFO, the cycle after completion
            // ---- v1core added: FIX-2 timeout (a completion in the same cycle wins) ----
            if (tmo_hit)
                next_state <= `ERR_ADC_TIMEOUT;
            // ---- end of v1core added ----

            if (adc_done)
                next_state <= `POST_CHECK_FIFO;
        end

        `POST_CHECK_FIFO: begin 
            fifo_write_en <= 1;  // v1core: moved here from MEASUREMENT_START
            if (fifo_full)
                next_state <= `SIGNAL_FIFO_FULL;
            else
                next_state <= `IDLE;
        end

        `SIGNAL_FIFO_FULL: begin
            apb_fifo_ready <= 1;

            next_state <= `IDLE;
        end

        `ERR_FIFO_PRE_CHECK_FAIL: begin
            // TODO: Error handling
            apb_fifo_ready <= 1;
            
            next_state <= `IDLE;
        end

        default: begin
            next_state <= `IDLE;
        end
    endcase
end

always @(posedge clk or posedge rst) begin  // v1core: was "always @(posedge clk) begin" (reset now asynchronous, as in the rest of the peripheral)
    if (rst) begin
        current_state <= `IDLE;
    end else begin
        current_state <= next_state;
    end
end

// ---- v1core added: the registers of the present FSM that the original has no
// counterpart for (from wrapper_control_2.v; FIX-2, FSM-STALE, FSM-STALE-2,
// the sticky error flags). fifo_write_en marks POST_CHECK_FIFO, adc_start
// MEASUREMENT_START and apb_fifo_ready the two FIFO-full states.
always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
        err_fifo_full   <= 1'b0;
        err_adc_timeout <= 1'b0;
        tmo_cnt         <= {TW{1'b0}};
        adc_quiet       <= 1'b1;     // out of reset the ADC is idle
        adc_valid_q     <= 1'b0;
        tmo_q           <= 1'b0;
    end else begin
        adc_valid_q <= adc_valid;
        tmo_q       <= (current_state == `ERR_ADC_TIMEOUT);
        // a conversion nobody will use may be in flight after a write (the ADC
        // saw en at its done edge and restarted) or a timeout (a slow ADC may
        // still be converting); a rise of valid ends it, except the rise seen
        // just after the timeout state, which belongs to a restarted ADC
        if (fifo_write_en || current_state == `ERR_ADC_TIMEOUT) adc_quiet <= 1'b0;
        else if (adc_valid && !adc_valid_q && !tmo_q)           adc_quiet <= 1'b1;
        if (current_state == `ADC_WARMUP || adc_start) tmo_cnt <= tmo_cnt + 1'b1;
        else                                            tmo_cnt <= {TW{1'b0}};
        if (current_state == `ERR_ADC_TIMEOUT) err_adc_timeout <= 1'b1;
        else if (fifo_write_en)                 err_adc_timeout <= 1'b0;   // the next written sample clears it
        if (apb_fifo_ready)                     err_fifo_full <= 1'b1;     // a sample was dropped
        else if (current_state == `PRE_CHECK_FIFO && !fifo_full)
                                                err_fifo_full <= 1'b0;     // clear on a successful new cycle
    end
end

// v1core added, for the benches only (not synthesised): the state in the
// encoding of wrapper_control_2, which the benches and the bound assertions
// read as uut.state. SIGNAL_FIFO_FULL shows as S_ERR_FULL (a dropped sample).
// synopsys translate_off
reg [2:0] state;
always @(*) begin
    case (current_state)
        `IDLE:                    state = 3'd0;
        `PRE_CHECK_FIFO:          state = 3'd1;
        `ENABLE_ADC:              state = 3'd2;
        `ADC_WARMUP:              state = 3'd3;
        `MEASUREMENT_START:       state = 3'd4;
        `POST_CHECK_FIFO:         state = 3'd5;
        `SIGNAL_FIFO_FULL,
        `ERR_FIFO_PRE_CHECK_FAIL: state = 3'd6;
        default:                  state = 3'd7;   // ERR_ADC_TIMEOUT, or an unused code
    endcase
end
// synopsys translate_on
// ---- end of v1core added ----------------------------------------------------

endmodule
// v1core added: keep the state names local to this file
`undef IDLE
`undef PRE_CHECK_FIFO
`undef ENABLE_ADC
`undef ADC_WARMUP
`undef MEASUREMENT_START
`undef POST_CHECK_FIFO
`undef SIGNAL_FIFO_FULL
`undef ERR_FIFO_PRE_CHECK_FAIL
`undef ERR_ADC_TIMEOUT
