// -----------------------------------------------------------------------------
// GENERATED FILE: do not edit. Written by agriculture_soc_main/Wrapper/mk_2nd.py
// from agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v; change that file or the script and run the
// script again (mk_2nd.py --check fails while this copy is stale).
//
// Module adc_apb_wrapper_2nd: the logic of the SECOND sensing peripheral, which is the
// first one's line for line. The text below is the source's; what differs:
//   - the module name, and its ADC is sar_adc_2nd (ADC/sar_adc_2nd.v): one or two
//     converters, each on an input pair of its own, ADC_VINP[i]/ADC_VINN[i]
//     for converter i;
//   - the parameter ADC_INST_EN_RESET: the reset value of adc_inst_en (0x11C).
//     Its default, all ones, is the first peripheral's reset value;
//   - pll_control (0x100) holds the control bits of the improved macros of ADC
//     instances 0 and 1 (sar_macro_zg4, sar_macro_zg4: ADC/sar_adc_2nd.v), three a converter:
//     bit 0 instance 0's zero, bits [3:2] its lift; bits [9:8] instance 1's lift,
//     bit 10 its zero;
//   - its RTC control u_rtc is rtc_control_2nd (RTC/rtc_control_2nd.v): the first
//     team's RTC of 2025 (RTC/rtc_control.v) with its adapter, no licensed block.
//     At 0x200-0x21C a program sees that RTC's registers (the adapter's header);
//   - with SAR_AMS defined (the mixed-signal flow) the shim is sar_ams_shim_2nd,
//     which must hold sar_adc_2nd and take aux (agriculture_soc_main/AMS); without it
//     the elaboration stops on the missing module instead of building the first
//     peripheral's sar_adc here;
// Everything the text below says of the source's module holds for this one,
// read with those differences.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
// Module inspired by fpu_apb_wrapper.v
// >>> added: what this file is
// -----------------------------------------------------------------------------
// Wrapper/adc_apb_wrapper_rev1.v: holds module adc_apb_wrapper_rev2, not adc_apb_wrapper_rev1
//
// The APB slave of the sensing peripheral: the FIFO version of the first
// wrapper (adc_apb_wrapper_rev1.v) carried forward to today's function. It has
// the module name, parameters, ports, register map and behaviour of
// adc_apb_wrapper_rev2.v, so the file list chooses between the two files.
//
// The lines of adc_apb_wrapper_rev1.v are kept as they were, in their order.
// What today's function needs on top of them is in blocks between
// "// >>> added: ..." and "// <<< added"; a line of the first wrapper that had
// to change ends in "// [changed] ...". Lines of the first wrapper that today's
// function has no use for are left out (the dummy ADC, its signals, and the
// status case after a FIFO pop: the FIFO itself refuses writes while full, so
// it cannot be full in that cycle).
//
// Ties together (as adc_apb_wrapper_rev2.v):
//   - rtc_control_2  : autonomous PL031-based RTC [this copy: rtc_control_2nd, the
//                    first team's RTC, no PL031]. Arms a periodic alarm (period
//                    = alarm_offset seconds) and pulses rtc_trig. Also exposes
//                    the PL031 registers to firmware via APB passthrough.
//   - wrapper_control_2 (FSM) : on each trigger runs one ADC conversion and
//                    pushes the sample into the FIFO. Lets the CPU sleep between
//                    polls.
//   - sar_adc      : the 8-bit SAR ADC (agriculture_soc_main/ADC): sarlogic and
//                    the ADC hard macro (sar_macro / sar_macro_hv: the analog
//                    team's core, comparator latch inside) per instance, on a clock
//                    divided from PCLK. Its analog inputs are ADC_VINP[1:0]/ADC_VINN[1:0]:
//                    pair k feeds ADC instances 2k and 2k+1.
//   - dummy_amux / dummy_pll : behavioural stand-ins.
//   - fifo_apb_adc : buffers samples until firmware drains them.
//
// Register map (byte offsets from the peripheral base) — keep in sync with
// software/.../sensing_ip.h:
//   0x004 status        (RO) [1:0]=FIFO [3:2]=ADC [4]=fifo-drop [5]=rtc-intr
//                            [6]=ADC conversion timeout (FIX-2)
//                            [7]=the last read of measurement_lo found the FIFO
//                            empty: what it returned (0) is not a sample. Set
//                            and cleared only by a read of 0x00C (set: the
//                            FIFO was empty; cleared: a sample was read),
//                            cleared also by fifo_clear and by reset; reading
//                            status does not change it.
//                            [8]=the last trigger (a write of adc_trigger or the
//                            RTC's alarm) was not taken: it came while a
//                            capture was under way and was dropped. Set by a
//                            trigger that is dropped, cleared by a trigger that
//                            is taken, by fifo_clear and by reset; reading
//                            status does not change it. [31:9] = 0
//   0x008 measurement_hi(RO) upper sample bits (0: at most 4 x 8 bits)
//   0x00C measurement_lo(RO) sample: ADC instance i in [8i+7:8i], all from the
//                            same capture (a disabled instance's lane is 0);
//                            reading it pops the FIFO
//   0x100 pll_control   (RW)
//                            [this copy: the improved macros' control bits:
//                            bit 0 converter 0's zero, [3:2] its lift; [9:8]
//                            converter 1's lift, bit 10 its zero; reset 0]
//   0x104 amux          (RW) [1:0] input select
//   0x108 adc_trigger   (WO) bit0=1 -> manual one-shot sample
//   0x10C adc_cal       (RW) [NUM_ADC_INSTANCES-1:0] a level, not a one-shot: while
//                            bit i = 1, every conversion instance i starts is a
//                            calibration (its lane reads 0x00; a trigger runs
//                            two), so clear the bit after the calibration (one
//                            instance: bit0, as before)
//   0x110 adc_clkdiv    (RW) [7:0] PCLK cycles per half period of the ADC clock
//                            (reset ADC_CLK_DIV; 0 selects ADC_CLK_DIV as well)
//   0x114 adc_samplediv (RW) [7:0] the same while the ADC is sampling: the
//                            sampling phase is 2 x adc_samplediv PCLK cycles
//                            (adc_samplediv + 1 when adc_clkdiv is 1); 0 = as
//                            adc_clkdiv (reset ADC_SAMPLE_DIV: 8, 16 cycles).
//                            While one instance calibrates, it also sets the
//                            others' half period. Board rule: the sampling
//                            phase and every half period at least 400 ns (at
//                            10 MHz adc_clkdiv >= 4 and adc_samplediv 0 or
//                            >= 4; the reset values hold up to 10 MHz only)
//   0x118 irq_enable    (RW) [0] interrupt while the FIFO holds a sample
//                            [1] interrupt while the FIFO is full (reset 0)
//   0x11C adc_inst_en   (RW) [NUM_ADC_INSTANCES-1:0] ADC instance enables (reset
//                            all 1); the other bits read 0. An instance enabled
//                            during a capture joins the others' next conversion:
//                            its lane never holds a result from before
//   0x120 adc_inst_num  (RO) NUM_ADC_INSTANCES
//   0x124 adc_inst_rst  (RW) [NUM_ADC_INSTANCES-1:0] bit i = 1 holds ADC instance i
//                            in reset (its state, result and calibration trim);
//                            meanwhile it takes no part in captures, lane 0,
//                            and its trim read-back is 31 (0x130) and 0 (0x134),
//                            which is not a calibration end stop; 15 and 16
//                            after the release until it calibrates (reset 0)
//   0x130 adc_trima     (RO) instance i in [8i+4:8i]: the code on ADC instance i's
//                            trima pin, in the macro's sense: sarlogic's trimb,
//                            or, while its adc_trim_ovr bit is set, the override
//                            (the calibration's own code cannot be read then)
//   0x134 adc_trimb     (RO) the same for trimb: sarlogic's trima, the code its
//                            calibration found (16 after reset; 0 or 31 after a
//                            calibration: it ran to an end stop), or the
//                            override. Read both with the instance idle: during
//                            a calibration they change on the ADC clock, and a
//                            read can be torn. Idle here and below means the
//                            converters have STOPPED, which status[3:2] = 0
//                            does not say (next paragraph)
//   0x138 adc_trima_ovr (RW) instance i in [8i+4:8i]: the trima code instance i's
//                            macro takes while its adc_trim_ovr bit is set (reset 0)
//   0x13C adc_trimb_ovr (RW) the same for trimb (reset 0)
//   0x140 adc_trim_ovr  (RW) [NUM_ADC_INSTANCES-1:0] bit i = 1: instance i's macro
//                            takes adc_trima_ovr/adc_trimb_ovr instead of its
//                            calibration's codes (reset 0)
//   0x200-0x21C RTC     (RW) PL031 regs via passthrough (address-translated)
//                            [this copy: the first team's RTC, at the PL031's
//                            offsets and names, with the differences listed in
//                            RTC/rtc_control_2nd.v's header]
//   0x220 fifo_clear    (WO) any write flushes the FIFO
//   0x224 rtc_alarm_off (RW) polling period in RTC seconds (default below)
//   0x228 rtc_ctrl      (RW) bit0 = autonomous-polling enable (reset = 1)
//   0x22C rtc_prescale  (RW) PCLK cycles per half period of the RTC's 1 Hz tick,
//                            i.e. half the PCLK frequency in Hz (reset
//                            RTC_PRESCALE_RESET). The tick itself is divided
//                            from PCLK outside this block, from RTC_PRESCALE.
//                            [this copy: on the chip RTC_PRESCALE drives nothing;
//                            the tick is the first peripheral's, whose
//                            rtc_prescale must stay at 16 or more]
// Change adc_clkdiv, adc_samplediv and the trim override (0x138-0x140) only while
// the ADC is idle (autonomous polling off, rtc_ctrl bit0 = 0, and then
// status[3:2] = 0: otherwise a trigger can start a capture between the two).
// status[3:2] = 0 is NOT that the converters have stopped: wrapper_control holds
// adc_en until it sees valid, so each trigger runs a second conversion (with
// adc_cal set a second calibration, which searches the trims again) that status
// does not show and no register tells the end of. After status reads 0 wait
// 2 x s + 20 x c PCLK cycles (a calibration: 82 x s + 4 x c; c = adc_clkdiv,
// s = adc_samplediv or c when 0) before changing these registers or the inputs,
// or reading 0x130 / 0x134 (sens_quiet_tb.sv; the firmware's
// sensing_adc_wait_quiet()).
// adc_inst_en and adc_inst_rst: change them only as the board rule says (polling
// paused and the converters stopped, as for the registers above). A converter
// disabled or put in reset DURING a capture reads 0 in that sample only while
// another converter is still active; if it was the last active one, the capture
// ends in the conversion time-out (status bit 6) and stores nothing.
// adc_inst_rst written as a pulse is taken: the wrapper holds it for the
// converters (INST_RST_STRETCH).
//
// NUM_ADC_INSTANCES (1..4) converters sample together as one unit (sar_adc;
// agriculture_soc_main/ADC/extra_adc_instances.md); a FIFO entry holds all
// their results, SAMPLE_WIDTH = 8 * NUM_ADC_INSTANCES bits. The first
// wrapper's 64-bit measurement word holds them as it is: the sample in its low
// SAMPLE_WIDTH bits, measurement_hi reads its upper 32 bits (0).
// DATA_WIDTH must be 32 (APB with four byte lanes), as in adc_apb_wrapper_rev2.v.
// -----------------------------------------------------------------------------
// <<< added
module adc_apb_wrapper_2nd #(
    parameter ADDR_WIDTH = 12,
    parameter DATA_WIDTH = 32,  // [changed] today's parameters follow
    // >>> added: today's parameters
    parameter NUM_ADC_INSTANCES = 1,                // ADC instances, 1..4
    parameter [31:0] DEFAULT_ALARM_OFFSET = 32'd5,  // seconds between polls
    parameter ADC_CLK_DIV  = 4,                     // PCLK cycles per ADC clock half
                                                    // period at reset (adc_clkdiv)
    parameter ADC_SAMPLE_DIV = 8,                   // the same while sampling, at
                                                    // reset (adc_samplediv)
    parameter [31:0] RTC_PRESCALE_RESET = 32'd5_000_000,  // rtc_prescale at reset:
                                                    // 1 Hz from a 10 MHz PCLK
    // The switches of the fixes made after the review of build 17m, one a fix.
    // 1 (the default, the chip): the fix is in. 0: the logic as it was, which is
    // adc_apb_wrapper_rev2.v's: the equivalence runs against that file build this
    // file with every switch at 0 (Makefile: equiv-prep, lec).
    parameter INST_RST_STRETCH = 1,  // [fix switch] a converter's reset is held long enough to be taken
    parameter PRESCALE_SYSRST = 1,  // [fix switch] rtc_prescale is reset by the system reset too
    parameter STATUS_EMPTY_RD = 1,  // [fix switch] status bit 7: the last sample read found the FIFO empty
    parameter STATUS_TRIG_DROP = 1,  // [fix switch] status bit 8: the last trigger was not taken
    parameter ADC_CLK_DIV_MAX = 255,                // slowest ADC clock (same unit as
                                                    // ADC_CLK_DIV) the conversion
                                                    // timeout must allow for
    parameter [3:0] ADC_INST_EN_RESET = 4'b1111     // adc_inst_en (0x11C) at reset, bit i
                                                    // for ADC instance i (default: all
                                                    // enabled, as the first peripheral)
    // <<< added
)
(
    // Clock and reset signals
    // Clock signal which synchronises bus operations
    input  wire                  PCLK, 
    // Active-low reset signal, used to initialise bus peripherals.
    input  wire                  PRESETn,
    // >>> added: the RTC's tick, its prescale and the power-on reset
    input  wire                  CLK1HZ,     // ~1 Hz RTC tick
    output wire [31:0]           RTC_PRESCALE, // for the divider that makes CLK1HZ:
                                             // PCLK cycles per half period
    input  wire                  nPOR,       // power-on reset (survives APB reset) for RTC
    // <<< added

    // Address and control signals
    // Clock signal which synchronises bus operations
    input  wire                  PSEL,
    // Address bus that specifies peripheral memory location
    input  wire [ADDR_WIDTH-1:0] PADDR,
    // Indicates start of accessing phase. 
    input  wire                  PENABLE,
    // Indicates direction of data transfer. High is a write, low is read.
    input  wire                  PWRITE,

    // Other signals
    input wire                   APBACTIVE, //TODO
    input wire [2:0]             PPROT,     //TODO
    input wire [3:0]             PSTRB,     //TODO
    // >>> added: the interrupt and the ADC's analog inputs
    // (PSTRB is in use now: byte-lane writes, see strb_merge below.)
    // Interrupt: level, high while a condition enabled in irq_enable holds
    // (FIFO not empty, FIFO full). Reading the samples out clears it.
    output wire                  IRQ,
    // SAR ADC analog inputs: analog nets from the pads, straight to the macros' vp/vn
    input  wire [1:0]            ADC_VINP,
    input  wire [1:0]            ADC_VINN,
    // <<< added

    // Data Signals
    // Write data bus. Carries data from master to peripheral during write transaction.
    input  wire [DATA_WIDTH-1:0] PWDATA,
    // Read data bus. Peripheral places data on bus during read transaction.
    output reg  [DATA_WIDTH-1:0] PRDATA,
    // Handshake signals
    // Slave indicates ready to complete data transfer.
    output reg                   PREADY,
    // Signal that indicates if an error occured during transaction.
    output wire                  PSLVERR
);

    // --------------------------------------------------------------------------
    // ADC related registers
    // --------------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] pll_reg;
    reg [DATA_WIDTH-1:0] amux_reg;
    // reg [DATA_WIDTH-1:0] trig_reg;
    // status_reg is used to reflect the FIFO status and ADC data validity.
    reg [DATA_WIDTH-1:0] status_reg;
    // >>> added: today's registers
    reg [NUM_ADC_INSTANCES-1:0] cal_reg;    // ADC calibration enable, per instance
    reg [7:0]            adc_clkdiv_reg;    // ADC clock divider
    reg [7:0]            adc_samplediv_reg; // ADC clock divider while sampling
    reg [1:0]            irq_enable_reg;    // interrupt enables: [0] sample ready, [1] FIFO full
    reg [NUM_ADC_INSTANCES-1:0] adc_inst_en_reg; // ADC instance enables (reset all 1)
    reg [NUM_ADC_INSTANCES-1:0] adc_inst_rst_reg; // ADC instance resets (level, reset 0)
    wire [NUM_ADC_INSTANCES-1:0] adc_inst_rst_hold; // what the converters get: the register, held (below)
    wire [NUM_ADC_INSTANCES-1:0] adc_inst_act = adc_inst_en_reg & ~adc_inst_rst_hold; // in captures
    reg [5*NUM_ADC_INSTANCES-1:0] trima_ovr_reg; // trim override codes, instance i in [5i+4:5i]
    reg [5*NUM_ADC_INSTANCES-1:0] trimb_ovr_reg;
    reg [NUM_ADC_INSTANCES-1:0]   trim_ovr_reg;  // trim override enables (reset 0)
    wire [5*NUM_ADC_INSTANCES-1:0] adc_mac_trima; // the codes on the macros' trim pins (sar_adc)
    wire [5*NUM_ADC_INSTANCES-1:0] adc_mac_trimb;
    // The five-bit codes in byte lanes, instance i in [8i+4:8i], for the read mux
    wire [8*NUM_ADC_INSTANCES-1:0] trima_lanes, trimb_lanes, trima_ovr_lanes, trimb_ovr_lanes;
    genvar tl;
    generate
        for (tl = 0; tl < NUM_ADC_INSTANCES; tl = tl + 1) begin : g_trim_lane
            assign trima_lanes[8*tl +: 8]     = {3'b000, adc_mac_trima[5*tl +: 5]};
            assign trimb_lanes[8*tl +: 8]     = {3'b000, adc_mac_trimb[5*tl +: 5]};
            assign trima_ovr_lanes[8*tl +: 8] = {3'b000, trima_ovr_reg[5*tl +: 5]};
            assign trimb_ovr_lanes[8*tl +: 8] = {3'b000, trimb_ovr_reg[5*tl +: 5]};
        end
    endgenerate
    reg [DATA_WIDTH-1:0] rtc_prescale_reg;  // RTC tick prescaler
    reg [DATA_WIDTH-1:0] alarm_offset_reg;  // polling period (RTC seconds)
    reg                  poll_enable_reg;   // autonomous-polling enable (bit0, reset 1)
    // <<< added

    // Signal used to trigger FIFO reset (generated by ADC triggering write operation)
    reg                  adc_trig;
    // >>> added: today's name of this one-shot trigger, as the trigger logic
    // below and the verification benches, assertions and coverage use it
    wire                 manual_trig = adc_trig;
    // <<< added

    // --------------------------------------------------------------------------
    // FIFO signals
    // --------------------------------------------------------------------------
    wire                 fifo_full, fifo_empty;
    wire [63:0]          fifo_data_out;
    reg                  fifo_rd_en;   // Used to trigger FIFO read out
    // >>> added: FIFO clear and write; the FIFO holds SAMPLE_WIDTH-bit samples,
    // the rest of the 64-bit measurement reads 0
    // One FIFO entry: every ADC instance's 8-bit result
    localparam SAMPLE_WIDTH = 8 * NUM_ADC_INSTANCES;
    reg                  fifo_clear;       // 1-cycle pulse on a write to fifo_clear
    wire                 fifo_write_en;    // from the state machine
    assign fifo_data_out[63:SAMPLE_WIDTH] = {(64-SAMPLE_WIDTH){1'b0}};
    // <<< added

    // --------------------------------------------------------------------------
    // ADC data and valid signals generated by sar_adc
    // --------------------------------------------------------------------------
    // >>> added: the ADC, the state machine and the trigger
    wire [SAMPLE_WIDTH-1:0]  adc_result;     // raw result from ADC (its clock domain)
    wire                    adc_raw_valid;
    wire                    adc_en;          // from FSM

    wire err_fifo_full;
    wire err_adc_timeout;                    // FIX-2: sticky, status[6]
    wire rtc_trig;                           // periodic alarm pulse from RTC
    wire sample_trig = rtc_trig | manual_trig;

    // ADC valid CDC: sar_adc runs on PCLK / (2*adc_clkdiv), so synchronise its
    // valid into PCLK and capture the result on the synchronised rising edge.
    // sar_adc holds result until its next conversion completes, >= 10 ADC
    // clocks later (constraints: agriculture_soc_main/ADC/sar_adc.sdc).
    reg  adc_valid_s1, adc_valid_s2, adc_valid_s3;
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            adc_valid_s1 <= 1'b0;
            adc_valid_s2 <= 1'b0;
            adc_valid_s3 <= 1'b0;
        end else begin
            adc_valid_s1 <= adc_raw_valid;
            adc_valid_s2 <= adc_valid_s1;
            adc_valid_s3 <= adc_valid_s2;
        end
    end
    wire adc_valid_sync = adc_valid_s2;
    wire adc_valid_rise = adc_valid_s2 & ~adc_valid_s3;

    reg [SAMPLE_WIDTH-1:0] adc_sample;
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)          adc_sample <= {SAMPLE_WIDTH{1'b0}};
        else if (adc_valid_rise) adc_sample <= adc_result;
    end
    // <<< added

    // --------------------------------------------------------------------------
    // APB addresses for various ADC functionality
    // --------------------------------------------------------------------------
    // These are address offsets (base + offset)
    // ADC Reads
    localparam STATUS_REG_ADDR     = 12'h004;
    localparam MEASUREMENT_HI_ADDR = 12'h008;
    localparam MEASUREMENT_LO_ADDR = 12'h00C;
    // ADC Writes
    localparam PLL_CONTROL_ADDR    = 12'h100;
    localparam AMUX_ADDR           = 12'h104;
    localparam ADC_TRIGGER_ADDR    = 12'h108;
    // >>> added: today's registers and the RTC region
    localparam ADC_CAL_ADDR      = 12'h10C;
    localparam ADC_CLKDIV_ADDR   = 12'h110;
    localparam ADC_SAMPLEDIV_ADDR = 12'h114;
    localparam IRQ_ENABLE_ADDR   = 12'h118;
    localparam ADC_INST_EN_ADDR  = 12'h11C;
    localparam ADC_INST_NUM_ADDR = 12'h120;
    localparam ADC_INST_RST_ADDR = 12'h124;
    localparam ADC_TRIMA_ADDR     = 12'h130;
    localparam ADC_TRIMB_ADDR     = 12'h134;
    localparam ADC_TRIMA_OVR_ADDR = 12'h138;
    localparam ADC_TRIMB_OVR_ADDR = 12'h13C;
    localparam ADC_TRIM_OVR_ADDR  = 12'h140;
    localparam FIFO_CLEAR_ADDR   = 12'h220;
    localparam ALARM_OFFSET_ADDR = 12'h224;
    localparam RTC_CTRL_ADDR     = 12'h228;
    localparam RTC_PRESCALE_ADDR = 12'h22C;

    // RTC region: 0x200-0x21F. Forwarded to rtc_control_2 with the address
    // translated down to PL031 word space (0x200 -> RTCDR, 0x204 -> RTCMR, ...).
    // Decode on the FULL PADDR width: a 12-bit mask on a wider PADDR aliased the
    // RTC region at every 0x?200 (0x1200, 0x2200, ...) while every other
    // register correctly reads as unmapped there (bug F5).
    localparam [ADDR_WIDTH-1:0] RTC_REGION_BASE = 'h200;
    wire rtc_region = (PADDR[ADDR_WIDTH-1:5] == RTC_REGION_BASE[ADDR_WIDTH-1:5]);

    wire        ctrl_intr_flag;
    wire [11:0] rtc_paddr   = {4'h0, PADDR[7:0]};   // 0x2xx -> 0x0xx
    // The PL031 has no PSTRB, so a sub-word write can't be merged: it is
    // dropped (the access still completes normally, like an unmapped write —
    // no PSLVERR, by design) instead of writing the stray lanes.
    wire        rtc_partial_wr = PWRITE & (PSTRB != 4'hF);
    wire        rtc_psel    = PSEL & rtc_region & ~rtc_partial_wr;
    // RTCCR.start is set-only at this interface (FIX-3, 2026-11-16): a firmware
    // write to 0x20C (RTCCR) is forwarded with bit 0 forced to 1, so writing 0
    // is a no-op and RTCCR keeps reading 1. The real ARM PL031 clears start on
    // a write of 0 (measured on the ARM PL031: RTCCR then reads 0) and stops the counter,
    // while rtc_control_2 still believes the RTC is running (rtc_enabled stays
    // set until nPOR): the alarm can then never match and sampling silently
    // falls back to the watchdog against a frozen RTCDR. Firmware sets the time
    // with RTCLR and pauses sampling with RTC_CTRL; it never needs to stop the
    // counter. Only nPOR stops/resets the RTC. Deliberate deviation from the
    // PL031 - documented in sensing_ip.h.
    wire        rtc_wr_ccr  = PWRITE & (PADDR[4:2] == 3'd3);
    wire [DATA_WIDTH-1:0] rtc_pwdata = rtc_wr_ccr ? (PWDATA | {{(DATA_WIDTH-1){1'b0}}, 1'b1}) : PWDATA;
    wire [31:0] rtc_prdata;
    wire        rtc_pready;
    wire        rtc_pslverr;
    // <<< added

    // --------------------------------------------------------------------------
    // APB control signals
    // --------------------------------------------------------------------------
    wire read_enable;
    assign read_enable = PSEL & ~PWRITE & PENABLE;
    wire write_enable;
    assign write_enable = PSEL & PWRITE & PENABLE;
    // >>> added: byte-lane write strobes
    // Byte-lane write strobes (bug F6: PSTRB used to be ignored, so a STRB/STRH
    // rewrote all 32 bits from whatever was on the other lanes). Multi-byte
    // registers (pll, amux, alarm_offset, rtc_prescale) update only the strobed
    // lanes; the byte-0 registers (cal, rtc_ctrl, adc_trigger, adc_clkdiv,
    // adc_samplediv, irq_enable, adc_inst_en, adc_inst_rst, adc_trim_ovr) act only when byte lane 0 is strobed;
    // the trim override codes (one instance per byte lane) update only the strobed lanes;
    // fifo_clear (write-any-value) acts on any strobed lane.
    wire strb0 = PSTRB[0];
    function [DATA_WIDTH-1:0] strb_merge;
        input [DATA_WIDTH-1:0] cur;
        input [DATA_WIDTH-1:0] wdata;
        input [3:0]            strb;
        integer b;
        begin
            strb_merge = cur;
            for (b = 0; b < DATA_WIDTH/8; b = b + 1)
                if (strb[b]) strb_merge[8*b +: 8] = wdata[8*b +: 8];
        end
    endfunction
    // <<< added

    // --------------------------------------------------------------------------
    // Instantiate FIFO module
    // --------------------------------------------------------------------------
    // >>> added: today's FIFO width and depth, and its instance name
    fifo_apb_adc #(
        .DATA_WIDTH(SAMPLE_WIDTH),
        .DEPTH(16)
    ) u_fifo (
    // <<< added
        .clk          (PCLK),
        .rst_n        (PRESETn),
        .adc_wr_en    (fifo_write_en),  // [changed] the state machine writes the FIFO
        .adc_data     (adc_sample),     // [changed] the captured ADC sample
        .fifo_full    (fifo_full),
        .apb_rd_en    (fifo_rd_en),
        .apb_rd_data  (fifo_data_out[SAMPLE_WIDTH-1:0]),  // [changed] SAMPLE_WIDTH bits
        .fifo_empty   (fifo_empty),
        .fifo_clear   (fifo_clear)      // [changed] connected
    );

    // --------------------------------------------------------------------------
    // APB Read Logic
    // --------------------------------------------------------------------------
    // When read enabled, return status register or FIFO data based on address
    always @(*) begin
        PRDATA = 32'b0; // Default value
        if (read_enable) begin
            case (PADDR)
                STATUS_REG_ADDR:     PRDATA = status_reg;
                MEASUREMENT_HI_ADDR: PRDATA = {fifo_data_out[63:32]}; 
                MEASUREMENT_LO_ADDR: PRDATA = fifo_data_out[31:0];
                // >>> added: the registers are readable, and today's registers
                PLL_CONTROL_ADDR:    PRDATA = pll_reg;
                AMUX_ADDR:           PRDATA = amux_reg;
                ADC_CAL_ADDR:        PRDATA[NUM_ADC_INSTANCES-1:0] = cal_reg;
                ADC_CLKDIV_ADDR:     PRDATA = {{(DATA_WIDTH-8){1'b0}}, adc_clkdiv_reg};
                ADC_SAMPLEDIV_ADDR:  PRDATA = {{(DATA_WIDTH-8){1'b0}}, adc_samplediv_reg};
                IRQ_ENABLE_ADDR:     PRDATA = {{(DATA_WIDTH-2){1'b0}}, irq_enable_reg};
                ADC_INST_EN_ADDR:    PRDATA[NUM_ADC_INSTANCES-1:0] = adc_inst_en_reg;
                ADC_INST_NUM_ADDR:   PRDATA = NUM_ADC_INSTANCES;
                ADC_INST_RST_ADDR:   PRDATA[NUM_ADC_INSTANCES-1:0] = adc_inst_rst_reg;
                ADC_TRIMA_ADDR:      PRDATA[8*NUM_ADC_INSTANCES-1:0] = trima_lanes;
                ADC_TRIMB_ADDR:      PRDATA[8*NUM_ADC_INSTANCES-1:0] = trimb_lanes;
                ADC_TRIMA_OVR_ADDR:  PRDATA[8*NUM_ADC_INSTANCES-1:0] = trima_ovr_lanes;
                ADC_TRIMB_OVR_ADDR:  PRDATA[8*NUM_ADC_INSTANCES-1:0] = trimb_ovr_lanes;
                ADC_TRIM_OVR_ADDR:   PRDATA[NUM_ADC_INSTANCES-1:0] = trim_ovr_reg;
                ALARM_OFFSET_ADDR:   PRDATA = alarm_offset_reg;
                RTC_CTRL_ADDR:       PRDATA = {{(DATA_WIDTH-1){1'b0}}, poll_enable_reg};
                RTC_PRESCALE_ADDR:   PRDATA = rtc_prescale_reg;
                default:             PRDATA = {DATA_WIDTH{1'b0}};
                // <<< added
            endcase
            // >>> added: the RTC region reads the PL031 (no address above is in it)
            if (rtc_region)
                PRDATA = rtc_prdata;
            // <<< added
        end
    end

    // --------------------------------------------------------------------------
    // Generate FIFO read enable pulse:
    // When APB read address is MEASUREMENT_LO_ADDR and FIFO is not empty,
    // generate a one-cycle high pulse.
    // --------------------------------------------------------------------------
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)
            fifo_rd_en <= 1'b0;
        else begin
            if (read_enable && (PADDR == MEASUREMENT_LO_ADDR) && !fifo_empty)
                fifo_rd_en <= 1'b1;
            else
                fifo_rd_en <= 1'b0;
        end
    end

    // >>> added: status bit 7 (STATUS_EMPTY_RD = 1), the last read of measurement_lo
    // found the FIFO empty. An empty FIFO reads 0, which is also a code a
    // converter can give; this bit tells the two apart after the read. It changes
    // only at a read of measurement_lo (the same access and the same fifo_empty
    // that decide the pop above), at fifo_clear and at reset: a read of the
    // status register, by a program or by a debugger's memory window, has no
    // effect on it.
    // Status bit 8 (STATUS_TRIG_DROP = 1), the last trigger was not taken. The
    // state machine takes a trigger in its idle state only and drops any other
    // without a sign. Whether it is idle is followed here from what it exports
    // (m_state: its states in five groups): a trigger taken, then fifo_full in
    // the next cycle (full: one more cycle and idle again; else the capture),
    // adc_en high for the whole capture, and in the cycle adc_en has fallen
    // fifo_write_en (the sample's cycle; with fifo_full one more cycle) or not
    // (the time-out's cycle). m_state is idle in exactly the cycles the state
    // machine is (sens_flags_tb compares the two in every cycle).
    wire st_trig_drop;
    generate
        if (STATUS_TRIG_DROP != 0) begin : g_st_trig_drop
            localparam [2:0] M_IDLE = 3'd0, M_PRE = 3'd1, M_FAIL = 3'd2, M_RUN = 3'd3, M_FULL = 3'd4;
            reg [2:0] m_state;
            reg       trig_drop;
            always @(posedge PCLK or negedge PRESETn) begin
                if (!PRESETn) begin
                    m_state   <= M_IDLE;
                    trig_drop <= 1'b0;
                end else begin
                    case (m_state)
                        M_IDLE:  if (sample_trig) m_state <= M_PRE;
                        M_PRE:   m_state <= fifo_full ? M_FAIL : M_RUN;
                        M_FAIL:  m_state <= M_IDLE;
                        M_RUN:   if (!adc_en) m_state <= (fifo_write_en && fifo_full) ? M_FULL : M_IDLE;
                        M_FULL:  m_state <= M_IDLE;
                        default: m_state <= M_IDLE;
                    endcase
                    if (fifo_clear)       trig_drop <= 1'b0;
                    else if (sample_trig) trig_drop <= (m_state != M_IDLE);
                end
            end
            assign st_trig_drop = trig_drop;
        end else begin : g_no_st_trig_drop
            assign st_trig_drop = 1'b0;
        end
    endgenerate

    wire st_empty_rd;
    generate
        if (STATUS_EMPTY_RD != 0) begin : g_st_empty_rd
            reg empty_rd;
            always @(posedge PCLK or negedge PRESETn) begin
                if (!PRESETn)        empty_rd <= 1'b0;
                else if (fifo_clear) empty_rd <= 1'b0;
                else if (read_enable && (PADDR == MEASUREMENT_LO_ADDR)) empty_rd <= fifo_empty;
            end
            assign st_empty_rd = empty_rd;
        end else begin : g_no_st_empty_rd
            assign st_empty_rd = 1'b0;
        end
    endgenerate
    // <<< added

    // --------------------------------------------------------------------------
    // Status register update: reflects FIFO status and ADC data validity
    // --------------------------------------------------------------------------
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            status_reg <= 32'b0;
        end else begin
                status_reg[1:0] <= fifo_empty ? 2'b00 : (fifo_full ? 2'b10 : 2'b01);
            status_reg[3:2] <= adc_en ? 2'b01 : 2'b00;  // [changed] ADC running vs idle
            status_reg[31:4] <= 28'b0;
            // >>> added: today's status bits (they override the zero above)
            status_reg[4]    <= err_fifo_full;            // last sample dropped (FIFO full)
            status_reg[5]    <= ctrl_intr_flag;           // RTC interrupt pending
            status_reg[6]    <= err_adc_timeout;          // last conversion timed out (FIX-2)
            status_reg[7]    <= st_empty_rd;              // last read of measurement_lo: FIFO empty
            status_reg[8]    <= st_trig_drop;             // last trigger not taken (dropped)
            // <<< added
        end
    end

    // --------------------------------------------------------------------------
    // APB write operation: Write to PLL, AMUX, and ADC trigger registers
    // --------------------------------------------------------------------------
    // TODO: Consider combining these into one always block.
    // PLL control write
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)
            pll_reg <= {DATA_WIDTH{1'b0}};
        else if (write_enable && (PADDR == PLL_CONTROL_ADDR))
            pll_reg <= strb_merge(pll_reg, PWDATA, PSTRB);  // [changed] strobed byte lanes only
    end

    // AMUX control write
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn)
            amux_reg <= {DATA_WIDTH{1'b0}};
        else if (write_enable && (PADDR == AMUX_ADDR))
            amux_reg <= strb_merge(amux_reg, PWDATA, PSTRB);  // [changed] strobed byte lanes only
    end

    // ADC trigger write: When APB write address is ADC_TRIGGER_ADDR,
    // update the trigger register and generate a FIFO clear pulse.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            // trig_reg <= {DATA_WIDTH{1'b0}};
            adc_trig <= 1'b0;
        end else begin
            if (write_enable && strb0 && (PADDR == ADC_TRIGGER_ADDR)) begin  // [changed] needs byte lane 0
                // trig_reg <= PWDATA;
                adc_trig <= PWDATA[0]; // Use the lowest bit as the trigger signal
            end else begin
                adc_trig <= 1'b0;
            end
        end
    end

    // >>> added: today's registers
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) cal_reg <= {NUM_ADC_INSTANCES{1'b0}};
        else if (write_enable && strb0 && (PADDR == ADC_CAL_ADDR)) cal_reg <= PWDATA[NUM_ADC_INSTANCES-1:0];
    end

    // ADC clock: PCLK cycles per half period of sar_clk, in general and while
    // the ADC samples. sar_adc reads both on the falling edge of PCLK.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) adc_clkdiv_reg <= ADC_CLK_DIV;
        else if (write_enable && strb0 && (PADDR == ADC_CLKDIV_ADDR)) adc_clkdiv_reg <= PWDATA[7:0];
    end

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) adc_samplediv_reg <= ADC_SAMPLE_DIV;
        else if (write_enable && strb0 && (PADDR == ADC_SAMPLEDIV_ADDR)) adc_samplediv_reg <= PWDATA[7:0];
    end

    // ADC instance enables (sar_adc inst_en): a disabled instance takes no part
    // in a capture and its lane of the sample reads 0. Change only while idle
    // (the header: disabling the last active one during a capture times it out).
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) adc_inst_en_reg <= ADC_INST_EN_RESET[NUM_ADC_INSTANCES-1:0];
        else if (write_enable && strb0 && (PADDR == ADC_INST_EN_ADDR)) adc_inst_en_reg <= PWDATA[NUM_ADC_INSTANCES-1:0];
    end

    // ADC instance resets (sar_adc inst_rst, sarlogic's synchronous srst: it acts
    // at the next ADC clock edge), level: bit i holds instance i's
    // sarlogic in reset until it is cleared. Meanwhile the instance takes no
    // part in captures (as if disabled). Its calibration trim is lost: run a
    // calibration of it after the release. Change it as the header says; an
    // instance put in reset during a capture reads 0 in that sample while another
    // instance is still active (the last active one: the capture times out).
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) adc_inst_rst_reg <= {NUM_ADC_INSTANCES{1'b0}};
        else if (write_enable && strb0 && (PADDR == ADC_INST_RST_ADDR)) adc_inst_rst_reg <= PWDATA[NUM_ADC_INSTANCES-1:0];
    end

    // The reset the converters get (INST_RST_STRETCH = 1). sarlogic takes it only
    // at a rising edge of the ADC clock, whose period is up to 2 x 255 PCLK
    // cycles, so a bit written and cleared at once was missed at most phases.
    // Here a bit that goes to 1 is kept for the converters (rst_keep) until
    // 2 x max(adc_clkdiv, adc_samplediv) + 4 PCLK cycles have passed since it
    // rose (a divider register at 0 counts as what it selects): one whole ADC
    // clock period and more, at any phase. A write of a divider register inside
    // that time starts the count again with the new value, so the period that
    // is counted is always the one the ADC clock has. A bit held by the program
    // for that long (the firmware's sensing_adc_inst_reset()) is not held
    // longer: the converter leaves reset with the register, as before. 0x124
    // reads the register (what was written), not the held value; the trim
    // read-back (0x130 / 0x134: 31 / 0) shows the reset for as long as the
    // converter has it. One counter for the peripheral: a bit that rises while
    // another is kept holds both for the new count.
    generate
        if (INST_RST_STRETCH != 0) begin : g_rst_stretch
            localparam integer RST_DIV_PARAM = (ADC_CLK_DIV < 1) ? 1 : ADC_CLK_DIV;
            wire [7:0] rst_div_c = (adc_clkdiv_reg == 8'd0) ? RST_DIV_PARAM[7:0] : adc_clkdiv_reg;
            wire [7:0] rst_div_m = (adc_samplediv_reg > rst_div_c) ? adc_samplediv_reg : rst_div_c;
            wire [9:0] rst_need  = {1'b0, rst_div_m, 1'b0} + 10'd4;       // 6 .. 514
            reg  [9:0] rst_cnt;
            reg  [NUM_ADC_INSTANCES-1:0] rst_keep;
            wire       rst_wr   = write_enable && strb0 && (PADDR == ADC_INST_RST_ADDR);
            wire [NUM_ADC_INSTANCES-1:0] rst_set = rst_wr ? (PWDATA[NUM_ADC_INSTANCES-1:0] & ~adc_inst_rst_reg)
                                                          : {NUM_ADC_INSTANCES{1'b0}};   // bits that rise
            wire       rst_div_wr = write_enable && strb0 &&
                                    ((PADDR == ADC_CLKDIV_ADDR) || (PADDR == ADC_SAMPLEDIV_ADDR));
            wire       rst_done = (rst_cnt >= rst_need);
            always @(posedge PCLK or negedge PRESETn) begin
                if (!PRESETn) begin
                    rst_cnt  <= 10'd0;
                    rst_keep <= {NUM_ADC_INSTANCES{1'b0}};
                end else begin
                    if ((|rst_set) || ((|rst_keep) && rst_div_wr)) rst_cnt <= 10'd0;
                    else if ((|rst_keep) && !rst_done)             rst_cnt <= rst_cnt + 10'd1;
                    rst_keep <= rst_set | (rst_keep & ~{NUM_ADC_INSTANCES{rst_done & ~rst_div_wr}});
                end
            end
            assign adc_inst_rst_hold = adc_inst_rst_reg | rst_keep;
        end else begin : g_rst_plain
            assign adc_inst_rst_hold = adc_inst_rst_reg;
        end
    endgenerate

    // Trim override (sar_adc trim_ovr_en, trima_ovr, trimb_ovr): with bit i of
    // adc_trim_ovr set, instance i's macro takes these codes instead of its
    // calibration's, so a calibration that fails in silicon need not cost the
    // converter. The codes update in the strobed byte lanes (instance i in
    // lane i); adc_trim_ovr is a byte-0 register. Change them only while idle.
    integer tw;
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            trima_ovr_reg <= {(5*NUM_ADC_INSTANCES){1'b0}};
            trimb_ovr_reg <= {(5*NUM_ADC_INSTANCES){1'b0}};
        end else if (write_enable) begin
            for (tw = 0; tw < NUM_ADC_INSTANCES; tw = tw + 1) begin
                if (PSTRB[tw] && (PADDR == ADC_TRIMA_OVR_ADDR)) trima_ovr_reg[5*tw +: 5] <= PWDATA[8*tw +: 5];
                if (PSTRB[tw] && (PADDR == ADC_TRIMB_OVR_ADDR)) trimb_ovr_reg[5*tw +: 5] <= PWDATA[8*tw +: 5];
            end
        end
    end

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) trim_ovr_reg <= {NUM_ADC_INSTANCES{1'b0}};
        else if (write_enable && strb0 && (PADDR == ADC_TRIM_OVR_ADDR)) trim_ovr_reg <= PWDATA[NUM_ADC_INSTANCES-1:0];
    end

    // Interrupt enables, and the interrupt itself: registered, so it falls
    // three PCLK cycles after the read of measurement_lo that empties the FIFO.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) irq_enable_reg <= 2'b00;
        else if (write_enable && strb0 && (PADDR == IRQ_ENABLE_ADDR)) irq_enable_reg <= PWDATA[1:0];
    end

    reg irq_reg;
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) irq_reg <= 1'b0;
        else          irq_reg <= (irq_enable_reg[0] & ~fifo_empty) | (irq_enable_reg[1] & fifo_full);
    end
    assign IRQ = irq_reg;

    // RTC tick prescaler. The divider is outside (it also has to exist where
    // this block is used with an external CLK1HZ). Reset by nPOR like the RTC
    // itself, and (PRESCALE_SYSRST = 1) by PRESETn as well: polling and the
    // converters' enables come back at every system reset, so a small prescale
    // left by a program made every converter convert at that rate while the
    // boot ROM ran. The RTC's time and the divider's count are still reset by
    // nPOR alone: the time is kept through a system reset, only the tick's rate
    // returns to its reset value (a program that wants another writes it again).
    wire prescale_rstn;
    generate
        if (PRESCALE_SYSRST != 0) begin : g_prescale_sysrst
            assign prescale_rstn = nPOR & PRESETn;
        end else begin : g_prescale_por
            assign prescale_rstn = nPOR;
        end
    endgenerate
    always @(posedge PCLK or negedge prescale_rstn) begin
        if (!prescale_rstn) rtc_prescale_reg <= RTC_PRESCALE_RESET;
        else if (write_enable && (PADDR == RTC_PRESCALE_ADDR)) rtc_prescale_reg <= strb_merge(rtc_prescale_reg, PWDATA, PSTRB);
    end
    assign RTC_PRESCALE = rtc_prescale_reg;

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) alarm_offset_reg <= DEFAULT_ALARM_OFFSET;
        else if (write_enable && (PADDR == ALARM_OFFSET_ADDR)) alarm_offset_reg <= strb_merge(alarm_offset_reg, PWDATA, PSTRB);
    end

    // Autonomous-polling enable. Resets to 1 (polling on). Firmware clears bit0
    // to pause autonomous sampling (RTC counter keeps running); sets it to resume.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) poll_enable_reg <= 1'b1;
        else if (write_enable && strb0 && (PADDR == RTC_CTRL_ADDR)) poll_enable_reg <= PWDATA[0];
    end

    // FIFO clear (1-cycle pulse) on a write to fifo_clear.
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) fifo_clear <= 1'b0;
        else          fifo_clear <= (write_enable && (|PSTRB) && (PADDR == FIFO_CLEAR_ADDR));  // write-any-value: any strobed lane
    end
    // <<< added

    // --------------------------------------------------------------------------
    // APB response logic: Always ready for transmission, no errors occur
    // --------------------------------------------------------------------------
    // >>> added: why the RTC region is the exception
    // Wrapper-local registers never stall. The RTC passthrough inserts wait
    // states (PREADY low) when an access collides with an autonomous arm cycle,
    // instead of returning PSLVERR — so an unguarded RTC access can no longer
    // fault/hang the CPU. Forward rtc_pready for RTC-region accesses; everything
    // else completes immediately. PSLVERR is tied off in rtc_control_2 (never
    // errors) but kept wired for interface parity.
    // A dropped partial RTC write never reaches rtc_control_2: complete it here.
    // <<< added
    always @(*) begin  // [changed] combinational: the RTC passthrough can stall
        PREADY = (rtc_region & ~rtc_partial_wr) ? rtc_pready : 1'b1;  // [changed]
    end
    assign PSLVERR = (rtc_region & ~rtc_partial_wr) ? rtc_pslverr : 1'b0;  // [changed]

    // --------------------------------------------------------------------------
    // Debug Output
    // --------------------------------------------------------------------------
`ifdef SIMULATION
    always @(posedge PCLK) begin
        if (write_enable && (PADDR == PLL_CONTROL_ADDR))
            $display("PLL_CONTROL: %h", PWDATA);
        if (write_enable && (PADDR == AMUX_ADDR))
            $display("AMUX: %h", PWDATA);
        if (write_enable && (PADDR == ADC_TRIGGER_ADDR))
            $display("ADC_TRIGGER: %h", PWDATA);
    end
`endif
    // >>> added: today's simulation-only trace and checks
`ifdef SENSING_DEBUG
    // Trace of the sampling path. Enable with EXTRA_DEFINES=+define+SENSING_DEBUG.
    always @(posedge PCLK) if (PRESETn) begin
        if (write_enable)
            $display("[SENS %0t] APB WR  addr=0x%03h data=0x%08h", $time, PADDR, PWDATA);
        if (read_enable && (PADDR == STATUS_REG_ADDR))
            $display("[SENS %0t] APB RD  status=0x%08h (fifo=%0d adc=%0d) cnt=%0d",
                     $time, status_reg, status_reg[1:0], status_reg[3:2], u_fifo.count);
        if (rtc_trig)
            $display("[SENS %0t] rtc_trig      poll_en=%b cnt=%0d", $time, poll_enable_reg, u_fifo.count);
        if (manual_trig)
            $display("[SENS %0t] manual_trig   cnt=%0d", $time, u_fifo.count);
        if (fifo_clear)
            $display("[SENS %0t] fifo_clear    (cnt was %0d)", $time, u_fifo.count);
        if (fifo_write_en)
            $display("[SENS %0t] fifo_push     data=0x%0h cnt=%0d full=%b", $time, adc_sample, u_fifo.count, fifo_full);
    end
`endif

`ifdef SENSING_CHECK
    // ------------------------------------------------------------------------
    // Automatic plausibility checks on the ADC output stream.
    //
    // WHY: the sensing firmware tests only assert that the FIFO becomes
    // non-empty after a trigger - they never look at the sample VALUE. A run
    // with a completely dead converter (every code 0x00) still printed
    // "Test Passed!". These checks validate the ANALOG result instead: driven
    // by a differential sine (VCM 0.9 V, +/-0.4 V; sar_ams_shim's in the AMS
    // flow, the behavioural macro model's in plain RTL simulation) the codes
    // must stay inside a plausible band, move smoothly between samples, and
    // never sit at a rail.
    //
    // Enable with EXTRA_DEFINES=+define+SENSING_CHECK. Any violation prints a
    // line starting "SENSING_CHECK FAIL", so a run is clean iff that string is
    // absent from the log.
    //
    // Bounds are deliberately loose - they are here to catch a broken or
    // stuck converter, not to grade linearity. Observed good runs sit in
    // 0x73..0xb7 with steps <= ~26 LSB.
    // ------------------------------------------------------------------------
    localparam [7:0]  CHK_LO      = 8'h20;  // plausible code band
    localparam [7:0]  CHK_HI      = 8'hE0;
    localparam integer CHK_MAXSTEP = 48;    // max |delta| between consecutive samples
    localparam integer CHK_STUCK   = 12;    // identical samples in a row => stuck

    // Each ADC instance's lane is checked on its own; a disabled instance's
    // lane (0) is skipped, and its history restarts when it is enabled again.
    reg [7:0] chk_prev [0:NUM_ADC_INSTANCES-1];
    reg [NUM_ADC_INSTANCES-1:0] chk_have_prev;
    integer   chk_same [0:NUM_ADC_INSTANCES-1];
    integer   chk_n, chk_fail, chk_delta, chk_l;
    reg [7:0] chk_s;

    initial begin
        chk_have_prev = {NUM_ADC_INSTANCES{1'b0}};
        chk_n = 0; chk_fail = 0;
        for (chk_l = 0; chk_l < NUM_ADC_INSTANCES; chk_l = chk_l + 1) chk_same[chk_l] = 0;
    end

    always @(posedge PCLK) if (PRESETn && fifo_write_en) begin
        chk_n = chk_n + 1;

        for (chk_l = 0; chk_l < NUM_ADC_INSTANCES; chk_l = chk_l + 1) begin
            chk_s = adc_sample[8*chk_l +: 8];
            if (!adc_inst_act[chk_l]) begin
                chk_have_prev[chk_l] = 1'b0;
                chk_same[chk_l]      = 0;
            end else begin
                if (chk_s == 8'h00 || chk_s == 8'hFF) begin
                    $display("SENSING_CHECK FAIL [%0t] sample %0d lane %0d at rail: 0x%02h",
                             $time, chk_n, chk_l, chk_s);
                    chk_fail = chk_fail + 1;
                end else if (chk_s < CHK_LO || chk_s > CHK_HI) begin
                    $display("SENSING_CHECK FAIL [%0t] sample %0d lane %0d outside band 0x%02h..0x%02h: 0x%02h",
                             $time, chk_n, chk_l, CHK_LO, CHK_HI, chk_s);
                    chk_fail = chk_fail + 1;
                end

                if (chk_have_prev[chk_l]) begin
                    chk_delta = (chk_s > chk_prev[chk_l]) ? (chk_s - chk_prev[chk_l])
                                                          : (chk_prev[chk_l] - chk_s);
                    if (chk_delta > CHK_MAXSTEP) begin
                        $display("SENSING_CHECK FAIL [%0t] sample %0d lane %0d jumped %0d LSB (0x%02h -> 0x%02h)",
                                 $time, chk_n, chk_l, chk_delta, chk_prev[chk_l], chk_s);
                        chk_fail = chk_fail + 1;
                    end
                    if (chk_s == chk_prev[chk_l]) chk_same[chk_l] = chk_same[chk_l] + 1;
                    else                          chk_same[chk_l] = 0;
                    if (chk_same[chk_l] == CHK_STUCK) begin
                        $display("SENSING_CHECK FAIL [%0t] lane %0d stuck: %0d identical samples at 0x%02h",
                                 $time, chk_l, CHK_STUCK + 1, chk_s);
                        chk_fail = chk_fail + 1;
                    end
                end

                chk_prev[chk_l]      = chk_s;
                chk_have_prev[chk_l] = 1'b1;
            end
        end

        if ((chk_n % 8) == 0)
            $display("SENSING_CHECK: %0d samples, %0d failures so far (last 0x%0h)",
                     chk_n, chk_fail, adc_sample);
    end
`endif
    // <<< added

    // --------------------------------------------------------------------------
    // Instantiate ADC and AMUX modules.
    // --------------------------------------------------------------------------
    wire analog_passthrough;
    // >>> added: the SAR ADC, in place of the first wrapper's dummy_adc
    // The SAR ADC: sarlogic and the ADC macro (sar_macro / sar_macro_hv) per
    // instance, on a clock divided from PCLK inside sar_adc. Instance path for the physical
    // flow and sar_adc.sdc: <this instance>/u_adc.
    //
    // With SAR_AMS defined (Xcelium AMS flow) sar_ams_shim takes its place. The
    // shim supplies the macro, drives a differential sine onto its inputs and
    // instantiates this same sar_adc, whose macros the amsd file binds to a
    // SPICE netlist (or leaves on its Verilog-AMS view).
`ifdef SAR_AMS
    sar_ams_shim_2nd #(
        .RESULT_WIDTH(SAMPLE_WIDTH),
        .CLK_DIV(ADC_CLK_DIV),
        .NUM_ADC_INSTANCES(NUM_ADC_INSTANCES)
    ) u_adc (
        .clk       (PCLK),
        .rstn      (PRESETn),
        .en        (adc_en),
        .cal       (cal_reg),
        .clk_div    (adc_clkdiv_reg),
        .sample_div (adc_samplediv_reg),
        .inst_en   (adc_inst_en_reg),
        .inst_rst  (adc_inst_rst_hold),
        .trim_ovr_en (trim_ovr_reg),
        .trima_ovr (trima_ovr_reg),
        .trimb_ovr (trimb_ovr_reg),
        .mac_trima (adc_mac_trima),
        .mac_trimb (adc_mac_trimb),
        .ANALOG_IN (analog_passthrough),
        .valid     (adc_raw_valid),
        .result    (adc_result),
        .aux       ({pll_reg[9:8], pll_reg[10], pll_reg[3:2], pll_reg[0]})
    );
`else
    sar_adc_2nd #(
        .CLK_DIV(ADC_CLK_DIV),
        .NUM_ADC_INSTANCES(NUM_ADC_INSTANCES)
    ) u_adc (
        .clk    (PCLK),
        .rstn   (PRESETn),
        .en     (adc_en),
        .cal    (cal_reg),
        .clk_div    (adc_clkdiv_reg),
        .sample_div (adc_samplediv_reg),
        .inst_en    (adc_inst_en_reg),
        .inst_rst   (adc_inst_rst_hold),
        .trim_ovr_en (trim_ovr_reg),
        .trima_ovr  (trima_ovr_reg),
        .trimb_ovr  (trimb_ovr_reg),
        .mac_trima  (adc_mac_trima),
        .mac_trimb  (adc_mac_trimb),
        .valid  (adc_raw_valid),
        .result (adc_result),
        .vinp   (ADC_VINP),
        .vinn   (ADC_VINN),
        // the improved macros' control bits, three a converter (zero, lift[1:0]):
        // pll_control (0x100) bit 0 (zero) and bits [3:2] (lift) for ADC instance
        // 0's macro, bit 10 (zero) and bits [9:8] (lift) for instance 1's (reset 0:
        // as sar_macro_hv). Bit 0 and bits [9:8] are where the build with
        // sar_macro_z / sar_macro_g had that converter's zero / lift
        .aux    ({pll_reg[9:8], pll_reg[10], pll_reg[3:2], pll_reg[0]})
    );
`endif
    // <<< added

    dummy_amux amux_inst (
        // >>> added: today's port list of dummy_amux
        .clk                (PCLK),
        .reset              (~PRESETn),
        // <<< added
        .INPUT_SEL          (amux_reg[1:0]), 
        .ANALOG_PASSTHROUGH (analog_passthrough)
    );

dummy_pll pll(
    .PLL_CONTROL(pll_reg),
    .clk(PCLK),
    .reset(PRESETn)
);

    // >>> added: the sampling state machine and the RTC control
    // CONV_TIMEOUT (FIX-2): 4x a calibration (42 sar_clk, the longest legal
    // conversion) at 2*TMO_DIV PCLK per sar_clk. TMO_DIV is the slowest ADC
    // clock the timeout allows for: ADC_CLK_DIV_MAX (default 255, the largest
    // value an 8-bit divider register can hold), never less than ADC_CLK_DIV.
    // Sizing it for the slowest clock rather than for ADC_CLK_DIV keeps the
    // timeout correct if the ADC clock divider is made firmware-programmable:
    // a timeout sized for the default divider would fire on every conversion
    // at a slower ADC clock and drop every sample. The cost is detection
    // latency for a dead ADC only: 85680 PCLK at the default (2.6 ms at
    // 33 MHz), against poll periods of seconds.
    localparam integer TMO_DIV      = (ADC_CLK_DIV_MAX > ADC_CLK_DIV) ? ADC_CLK_DIV_MAX : ADC_CLK_DIV;
    localparam integer CONV_TIMEOUT = 4 * 42 * 2 * TMO_DIV;
    wrapper_control_2 #(.CONV_TIMEOUT(CONV_TIMEOUT)) u_ctrl (
        .clk           (PCLK),
        .rstn          (PRESETn),
        .sample_trig   (sample_trig),
        .fifo_full     (fifo_full),
        .fifo_write_en (fifo_write_en),
        .adc_en        (adc_en),
        .adc_valid     (adc_valid_sync),
        .err_fifo_full (err_fifo_full),
        .err_adc_timeout(err_adc_timeout)
    );

    rtc_control_2nd #(
        .DATA_WIDTH(32),
        .ADDR_WIDTH(12)
    ) u_rtc (
        .PCLK            (PCLK),
        .PRESETn         (PRESETn),
        .CLK1HZ          (CLK1HZ),
        .nPOR            (nPOR),
        .alarm_offset    (alarm_offset_reg),
        .poll_enable     (poll_enable_reg),
        .ctrl_time_value (),                 // firmware reads live time via passthrough (RTCDR)
        .ctrl_intr_flag  (ctrl_intr_flag),
        .rtc_trig        (rtc_trig),
        // APB passthrough (address-translated RTC region)
        .PSEL            (rtc_psel),
        .PENABLE         (PENABLE),
        .PWRITE          (PWRITE),
        .PADDR           (rtc_paddr),
        .PWDATA          (rtc_pwdata),
        .PRDATA          (rtc_prdata),
        .PREADY          (rtc_pready),
        .PSLVERR         (rtc_pslverr)
    );
    // <<< added

endmodule
