//-----------------------------------------------------------------------------
// The open SoC (opensoc: Hazard3 RISC-V, the team's sensing peripheral and ADC)
// in the ChipFoundry OpenFrame user-project wrapper (SKY130).
//
// The port list is the one from chipfoundry/openframe_user_project
// verilog/rtl/openframe_project_wrapper.v (Efabless, Apache-2.0) and must not
// change: the padframe is fixed and the wrapper's pins are placed from its DEF
// template. Inside: the reset with its 64-edge hold, one CF_gpio_config
// (ChipFoundry's pad-configuration block) per pad, the FLASH_PROG pass-through,
// the scan-test mode and pads (u_scan_cfg, opensoc_scan_cfg.v) and one instance
// u_soc of opensoc.
//
// GPIO map (index: wrapper edge). It is laid out for ChipFoundry's Caravel
// development board, which an OpenFrame chip fits: on that board GPIO 1-4 go to
// the FTDI chip's SPI lines, 5 and 6 to its UART through switches, 36 and 37 to
// the SPI flash's IO2/IO3, 38 to the clock generator, 39-42 to the flash's CSB,
// CLK, IO0 and IO1, and 43 to the LED; the rest reach header pins only.
//   38      bottom  CLK            the board's clock generator (10 MHz)
//   5       right   UART RX        input with the pad's pull-up (idles high with
//                                  nothing connected)
//   6       right   UART TX        output
//   39-42   bottom  flash CSB, CLK, IO0 (to the flash), IO1 (from the flash),
//                                  the SPI controller (u_soc/u_spi). CSB is high
//                                  (not selected) while the chip is in reset.
//   36, 37  left    flash IO2/IO3  driven high always (the flash's write-protect
//                                  and hold inputs in plain SPI mode)
//   14      right   FLASH_PROG     input with the pad's pull-down. High: the chip
//                                  is held in reset and the FTDI's SPI lines are
//                                  passed straight through to the flash, so the
//                                  board's USB port can program it: GPIO 3 (CSB)
//                                  -> 39, 4 (SCK) -> 40, 2 (SDI) -> 41, and 42
//                                  (IO1) -> 1 (SDO, driven only while GPIO 3 is
//                                  low)
//   43      bottom  LED            output, GPIO bit 22 (low after reset)
//   20      top     JTAG TCK       input with the pad's pull-down
//   21      top     JTAG TMS       input with the pad's pull-up
//   22      top     JTAG TDI       input with the pad's pull-up
//   23      top     JTAG TDO       output
//   0-4     right   GPIO bits 0-4  (1-4 are also the FTDI's SPI lines: leave
//                                  them inputs while the FTDI is in use)
//   7-11    right   GPIO bits 5-9
//   24-35   left    GPIO bits 10-21
//                   All general GPIO are inputs after reset. Pads 0, 3, 8 and 11
//                   have the pad's pull-up whenever the chip does not drive them
//                   (as in the nanosoc chip; pad 3, the FTDI's CSB, also while
//                   FLASH_PROG is high).
//   15-17   top     ADC_VREF, ADC_VINP, ADC_VINN (analog_io)
//   18, 19  top     TEST, SE (scan test): inputs with the pad's pull-down
//   12, 13          unused: analog mode, input buffer off (ChipFoundry's setting
//                   for an unused OpenFrame pad)
// Reset: nrst = resetb_l AND porb_l AND NOT FLASH_PROG: the frame's 1.8 V master
// reset and its power-on reset (both active low), and the programming strap,
// held low for 64 more edges of the clock (the frame's pads may pass no clock
// while its power-on reset is active). That is u_soc's system reset (held
// inactive in scan mode, below); u_soc's debug logic is reset by porb_l alone
// (see opensoc.v), and also on leaving scan mode (below).
// Scan test (the present (nanosoc) OpenFrame design's scan insertion and pads,
// ../Cadence/scripts/dft_setup.tcl): TEST (pad 18) held high through a reset puts
// the chip in scan mode when its reset is released; any reset with TEST low
// (power-on, the reset pad, FLASH_PROG) takes it out again. In scan mode SE
// (pad 19) is the shift enable, pads 24-27 are the scan inputs of chains 0-3
// (inputs whatever the GPIO block says), pads 0, 7, 8, 9 drive the scan outputs
// (strongly), and the flash's select (pad 39) is held high, so that shifting
// cannot send the board's flash a command. The clock (pad 38) and TCK (pad 20)
// are the test clocks. With TEST low every pad behaves as without scan.
// porb_h, por_l, resetb_h, gpio_in_h, mask_rev and analog_noesd_io are left
// unconnected.
// Supplies: as the present (nanosoc) OpenFrame design: vccd1/vssd1 are the core
// rails; the sar_afe macro's supplies and its vref pin are connected in the
// power plan and the power intent of the flow (ADC_VREF is analog_io[15]), not
// in this RTL.
//-----------------------------------------------------------------------------
// The frame's port list declares its ports without a net type: read this file
// with implicit nets allowed, whatever the file before it left set.
`default_nettype wire
`ifndef OPENFRAME_IO_PADS
`define OPENFRAME_IO_PADS 44
`endif
// The chip flow reads RTL with -define POWER_PINS; the OpenFrame template guards
// its supply ports with USE_POWER_PINS.
`ifdef POWER_PINS
`ifndef USE_POWER_PINS
`define USE_POWER_PINS
`endif
`endif

/* verilator lint_off UNUSEDSIGNAL */
// The frame's port list is fixed: the inputs this design does not use (porb_h,
// por_l, resetb_h, gpio_in_h, mask_rev, the loopback constants of pads whose
// configuration block does not take them) stay unconnected.
module openframe_project_wrapper (
`ifdef USE_POWER_PINS
    inout vdda,		// User area 0 3.3V supply
    inout vdda1,	// User area 1 3.3V supply
    inout vdda2,	// User area 2 3.3V supply
    inout vssa,		// User area 0 analog ground
    inout vssa1,	// User area 1 analog ground
    inout vssa2,	// User area 2 analog ground
    inout vccd,		// Common 1.8V supply
    inout vccd1,	// User area 1 1.8V supply
    inout vccd2,	// User area 2 1.8v supply
    inout vssd,		// Common digital ground
    inout vssd1,	// User area 1 digital ground
    inout vssd2,	// User area 2 digital ground
    inout vddio,	// Common 3.3V ESD supply
    inout vssio,	// Common ESD ground
`endif

    /* Signals exported from the frame area to the user project */
    /* The user may elect to use any of these inputs.		*/

    input	 porb_h,	// power-on reset, sense inverted, 3.3V domain
    input	 porb_l,	// power-on reset, sense inverted, 1.8V domain
    input	 por_l,		// power-on reset, noninverted, 1.8V domain
    input	 resetb_h,	// master reset, sense inverted, 3.3V domain
    input	 resetb_l,	// master reset, sense inverted, 1.8V domain
    input [31:0] mask_rev,	// 32-bit user ID, 1.8V domain

    /* GPIOs.  There are 44 GPIOs (19 left, 19 right, 6 bottom). */
    /* These must be configured appropriately by the user project. */

    /* Basic bidirectional I/O.  Input gpio_in_h is in the 3.3V domain;  all
     * others are in the 1.8v domain.  OEB is output enable, sense inverted.
     */
    input  [`OPENFRAME_IO_PADS-1:0] gpio_in,
    input  [`OPENFRAME_IO_PADS-1:0] gpio_in_h,
    output [`OPENFRAME_IO_PADS-1:0] gpio_out,
    output [`OPENFRAME_IO_PADS-1:0] gpio_oeb,
    output [`OPENFRAME_IO_PADS-1:0] gpio_inp_dis,	// a.k.a. ieb

    /* Pad configuration.  These signals are usually static values.
     * See the documentation for the sky130_fd_io__gpiov2 cell signals
     * and their use.
     */
    output [`OPENFRAME_IO_PADS-1:0] gpio_ib_mode_sel,
    output [`OPENFRAME_IO_PADS-1:0] gpio_vtrip_sel,
    output [`OPENFRAME_IO_PADS-1:0] gpio_slow_sel,
    output [`OPENFRAME_IO_PADS-1:0] gpio_holdover,
    output [`OPENFRAME_IO_PADS-1:0] gpio_analog_en,
    output [`OPENFRAME_IO_PADS-1:0] gpio_analog_sel,
    output [`OPENFRAME_IO_PADS-1:0] gpio_analog_pol,
    output [`OPENFRAME_IO_PADS-1:0] gpio_dm2,
    output [`OPENFRAME_IO_PADS-1:0] gpio_dm1,
    output [`OPENFRAME_IO_PADS-1:0] gpio_dm0,

    /* These signals correct directly to the pad.  Pads using analog I/O
     * connections should keep the digital input and output buffers turned
     * off.  Both signals connect to the same pad.  The "noesd" signal
     * is a direct connection to the pad;  the other signal connects through
     * a series resistor which gives it minimal ESD protection.  Both signals
     * have basic over- and under-voltage protection at the pad.  These
     * signals may be expected to attenuate heavily above 50MHz.
     */
    inout  [`OPENFRAME_IO_PADS-1:0] analog_io,
    inout  [`OPENFRAME_IO_PADS-1:0] analog_noesd_io,

    /* These signals are constant one and zero in the 1.8V domain, one for
     * each GPIO pad, and can be looped back to the control signals on the
     * same GPIO pad to set a static configuration at power-up.
     */
    input  [`OPENFRAME_IO_PADS-1:0] gpio_loopback_one,
    input  [`OPENFRAME_IO_PADS-1:0] gpio_loopback_zero
);
/* verilator lint_on UNUSEDSIGNAL */

//------------------------------------
// internal wires

wire        pad_clk_i;          // GPIO 38
wire        pad_nrst_i;         // the held system reset
wire        flash_prog;         // GPIO 14

wire        jtag_tck, jtag_tms, jtag_tdi, jtag_tdo;
wire        uart_rx, uart_tx;
wire        flash_csb, flash_sck, flash_mosi, flash_miso;

wire [22:0] soc_gpio_in;
wire [22:0] soc_gpio_out;
wire [22:0] soc_gpio_oe;
// bit 22 (the LED pad) is always an output: its enable is not used
/* verilator lint_off UNUSEDSIGNAL */
wire [22:0] soc_gpio_hiz = ~soc_gpio_oe;
/* verilator lint_on UNUSEDSIGNAL */
wire        soc_por_n;          // u_soc's power-on reset (the debug logic's)
wire        soc_rst_n;          // u_soc's system reset: the held reset (below)

// SAR ADC analog inputs: analog pad -> u_soc adc_vinp/adc_vinn ->
// u_sensing ADC_VINP/ADC_VINN -> sar_adc u_adc -> sar_afe u_afe vinp/vinn.
// Analog nets: P&R must not buffer them.
wire pad_adc_vinp;
wire pad_adc_vinn;

opensoc #(
    .CLK_MHZ (10)
) u_soc (
    .clk        (pad_clk_i),
    .por_n      (soc_por_n),
    .rst_n      (soc_rst_n),
    .tck        (jtag_tck),
    .tms        (jtag_tms),
    .tdi        (jtag_tdi),
    .tdo        (jtag_tdo),
    .uart_rx    (uart_rx),
    .uart_tx    (uart_tx),
    .flash_csb  (flash_csb),
    .flash_sck  (flash_sck),
    .flash_mosi (flash_mosi),
    .flash_miso (flash_miso),
    .gpio_in    (soc_gpio_in),
    .gpio_out   (soc_gpio_out),
    .gpio_oe    (soc_gpio_oe),
    .adc_vinp   (pad_adc_vinp),
    .adc_vinn   (pad_adc_vinn)
);

// ---- scan test: mode and pads ------------------------------------------------
wire       nrst_raw;            // the raw reset (below)
wire       pad_test_i;          // GPIO 18
wire       pad_se_i;            // GPIO 19
wire       soc_scan_mode;
wire       soc_scan_seen;
// hookup pins only: the scan insertion connects them
/* verilator lint_off UNUSEDSIGNAL */
wire       soc_scan_enable;
wire [3:0] soc_scan_in;
/* verilator lint_on UNUSEDSIGNAL */
wire [3:0] pad_scan_out;
opensoc_scan_cfg #(
    .N (4)
) u_scan_cfg (
    .clk             (pad_clk_i),
    .nrst_raw        (nrst_raw),
    .porb_n          (porb_l),
    .rst_released    (pad_nrst_i),
    .pad_test_i      (pad_test_i),
    .pad_se_i        (pad_se_i),
    .pad_scan_in     (soc_gpio_in[13:10]),      // pads 24-27
    .soc_scan_mode   (soc_scan_mode),
    .soc_scan_enable (soc_scan_enable),
    .soc_scan_in     (soc_scan_in),
    .soc_scan_out    (4'b0000),                 // the chains' ends, after scan insertion
    .pad_scan_out    (pad_scan_out),
    .soc_scan_seen   (soc_scan_seen)
);
// The debug logic's reset: the power-on reset, and after a scan test until the
// chip comes out of a reset with scan mode off (opensoc_scan_cfg.v says why).
assign soc_por_n = porb_l & (soc_scan_mode | ~soc_scan_seen);
// The system reset, held inactive in scan mode. Some flops take it directly as
// their asynchronous reset (the sensing peripheral's nPOR: the 1 Hz divider,
// rtc_prescale, the RTC's reset synchronisers), and the reset hold that makes it
// is not scanned, so without this the scan rule check finds those resets
// uncontrollable once the design is mapped. It is the test point the scan
// insertion puts on every other reset made by logic. Scan mode itself is cleared
// by the raw reset, so a reset with TEST low still reaches every flop.
assign soc_rst_n = pad_nrst_i | soc_scan_mode;
// What the general GPIO pads get: the GPIO block's values, except in scan mode,
// where bits 0, 5, 6, 7 (pads 0, 7, 8, 9) drive the scan outputs and bits 10-13
// (pads 24-27) are inputs. (Bits 1-4, 9 and 22 are used through soc_gpio_* by
// pads of their own kind, below.)
/* verilator lint_off UNUSEDSIGNAL */
wire [22:0] pad_gpio_out = soc_scan_mode
    ? {soc_gpio_out[22:8], pad_scan_out[3:1], soc_gpio_out[4:1], pad_scan_out[0]}
    : soc_gpio_out;
wire [22:0] pad_gpio_hiz = soc_scan_mode
    ? {soc_gpio_hiz[22:14], 4'b1111, soc_gpio_hiz[9:8], 3'b000, soc_gpio_hiz[4:1], 1'b0}
    : soc_gpio_hiz;
/* verilator lint_on UNUSEDSIGNAL */

// Pads whose input this design does not use leave io_in open.
/* verilator lint_off PINCONNECTEMPTY */
//------------------------------------
// OpenFrame GPIOs. CF_gpio_config MODE: 0 ANALOG, 1 INPUT, 2 INPUT_PD, 3 INPUT_PU,
// 4 OUTPUT, 5 BIDIR (direction from io_oeb, 1 = high impedance, like the pad OE_N).
//------------------------------------
// (The instance name is an argument: building it from IDX would need the
// SystemVerilog `` operator, and this file is plain Verilog-2005.)
`define OF_GPIO(INST, IDX, MODEV, OUTV, INV, OEBV) \
  CF_gpio_config #(.MODE(MODEV)) INST ( \
    .io_out(OUTV), .io_in(INV), .io_oeb(OEBV), \
    .gpio_zero(gpio_loopback_zero[IDX]), .gpio_one(gpio_loopback_one[IDX]), .gpio_in(gpio_in[IDX]), \
    .gpio_dm({gpio_dm2[IDX], gpio_dm1[IDX], gpio_dm0[IDX]}), .gpio_inp_dis(gpio_inp_dis[IDX]), \
    .gpio_oeb_out(gpio_oeb[IDX]), .gpio_out_val(gpio_out[IDX]), \
    .gpio_analog_en(gpio_analog_en[IDX]), .gpio_analog_sel(gpio_analog_sel[IDX]), .gpio_analog_pol(gpio_analog_pol[IDX]), \
    .gpio_ib_mode_sel(gpio_ib_mode_sel[IDX]), .gpio_vtrip_sel(gpio_vtrip_sel[IDX]), .gpio_slow_sel(gpio_slow_sel[IDX]), \
    .gpio_holdover(gpio_holdover[IDX]));

// a pad whose input this design does not use
`define OF_GPIO_NOIN(INST, IDX, MODEV, OUTV, OEBV) \
  CF_gpio_config #(.MODE(MODEV)) INST ( \
    .io_out(OUTV), .io_in(), .io_oeb(OEBV), \
    .gpio_zero(gpio_loopback_zero[IDX]), .gpio_one(gpio_loopback_one[IDX]), .gpio_in(gpio_in[IDX]), \
    .gpio_dm({gpio_dm2[IDX], gpio_dm1[IDX], gpio_dm0[IDX]}), .gpio_inp_dis(gpio_inp_dis[IDX]), \
    .gpio_oeb_out(gpio_oeb[IDX]), .gpio_out_val(gpio_out[IDX]), \
    .gpio_analog_en(gpio_analog_en[IDX]), .gpio_analog_sel(gpio_analog_sel[IDX]), .gpio_analog_pol(gpio_analog_pol[IDX]), \
    .gpio_ib_mode_sel(gpio_ib_mode_sel[IDX]), .gpio_vtrip_sel(gpio_vtrip_sel[IDX]), .gpio_slow_sel(gpio_slow_sel[IDX]), \
    .gpio_holdover(gpio_holdover[IDX]));

// a general GPIO pad: bidirectional, direction from u_soc's GPIO block (in scan
// mode from the scan muxing above)
`define OF_IO(INST, IDX, B) `OF_GPIO(INST, IDX, 3'd5, pad_gpio_out[B], soc_gpio_in[B], pad_gpio_hiz[B])

// Flash programming. With FLASH_PROG high the chip is in reset (below) and four
// pads carry the FTDI's SPI lines to the board's flash and back, so that the flash
// can be written from the board's USB port; the other FTDI pads are inputs.
// With it low (the pad's pull-down) every pad has its normal function.
// The paths are combinational, pad to pad.
wire ftdi_sdi = soc_gpio_in[2];         // GPIO 2, FTDI -> chip
wire ftdi_csb = soc_gpio_in[3];         // GPIO 3
wire ftdi_sck = soc_gpio_in[4];         // GPIO 4
wire flash_do = flash_miso;             // GPIO 42, the flash's IO1
// a GPIO pad that is an input while FLASH_PROG is high
`define OF_PT_IN(INST, IDX, B) `OF_GPIO(INST, IDX, 3'd5, soc_gpio_out[B], soc_gpio_in[B], (flash_prog | soc_gpio_hiz[B]))
// a flash pad driven by the chip, or by the FTDI's line SRC while FLASH_PROG is high
`define OF_PT_OUT(INST, IDX, CHIPV, SRC) `OF_GPIO_NOIN(INST, IDX, 3'd4, (flash_prog ? SRC : CHIPV), 1'b0)

// A GPIO pad that has the pad's pull-up while PU is 1: drive mode 111, the weak
// one (5 kohm to either rail), with the output value 1 and the driver enabled.
// Whatever drives the pad from the board overrides it, and supplies 0.66 mA
// while it holds the pad low. While PU is 0 the pad has the bidirectional
// setting (drive mode 110) and OEBV is its oeb. PU must be 0 while the chip
// drives the pad.
`define OF_GPIO_PU(IDX, OUTV, INV, OEBV, PU) \
  assign INV                   = gpio_in[IDX]; \
  assign gpio_dm2[IDX]         = gpio_loopback_one[IDX]; \
  assign gpio_dm1[IDX]         = gpio_loopback_one[IDX]; \
  assign gpio_dm0[IDX]         = PU; \
  assign gpio_out[IDX]         = (PU) | (OUTV); \
  assign gpio_oeb[IDX]         = OEBV; \
  assign gpio_inp_dis[IDX]     = gpio_loopback_zero[IDX]; \
  assign gpio_analog_en[IDX]   = gpio_loopback_zero[IDX]; \
  assign gpio_analog_sel[IDX]  = gpio_loopback_zero[IDX]; \
  assign gpio_analog_pol[IDX]  = gpio_loopback_zero[IDX]; \
  assign gpio_ib_mode_sel[IDX] = gpio_loopback_zero[IDX]; \
  assign gpio_vtrip_sel[IDX]   = gpio_loopback_zero[IDX]; \
  assign gpio_slow_sel[IDX]    = gpio_loopback_zero[IDX]; \
  assign gpio_holdover[IDX]    = gpio_loopback_zero[IDX];

// right edge
// GPIO 0, bit 0: the pull-up while the chip does not drive it
`OF_GPIO_PU(0, pad_gpio_out[0], soc_gpio_in[0], gpio_loopback_zero[0], pad_gpio_hiz[0])
// GPIO 1, bit 1, or the flash's data out to the FTDI while FLASH_PROG is high.
// The FTDI drives this net itself whenever it is not in SPI mode, so the pad
// then drives only while the FTDI selects the flash (its CSB low), as a
// flash's own data output does.
`OF_GPIO(u_gpio_cfg_1, 1, 3'd5, (flash_prog ? flash_do : soc_gpio_out[1]), soc_gpio_in[1], (flash_prog ? ftdi_csb : soc_gpio_hiz[1]))
`OF_PT_IN(u_gpio_cfg_2, 2, 2)
// GPIO 3, bit 3, or the FTDI's CSB while FLASH_PROG is high. The FTDI drives
// this net only while a programming tool has it in SPI mode, and with
// FLASH_PROG high the flash's select (GPIO 39) and GPIO 1's driver follow this
// pad. So it has the pad's pull-up whenever the chip does not drive it, which
// with FLASH_PROG high is always: an undriven select reads "not selected".
wire ftdi_csb_pu = flash_prog | soc_gpio_hiz[3];
`OF_GPIO_PU(3, soc_gpio_out[3], soc_gpio_in[3], gpio_loopback_zero[3], ftdi_csb_pu)
`OF_PT_IN(u_gpio_cfg_4, 4, 4)
// UART: RX with the pad's pull-up, TX an output (high while idle and in reset)
`OF_GPIO(u_gpio_cfg_5, 5, 3'd3, 1'b1, uart_rx, 1'b1)
`OF_GPIO_NOIN(u_gpio_cfg_6, 6, 3'd4, uart_tx, 1'b0)
`OF_IO(u_gpio_cfg_7, 7, 5)
`OF_GPIO_PU(8, pad_gpio_out[6], soc_gpio_in[6], gpio_loopback_zero[8], pad_gpio_hiz[6])
`OF_IO(u_gpio_cfg_9, 9, 7)
`OF_IO(u_gpio_cfg_10, 10, 8)
`OF_GPIO_PU(11, soc_gpio_out[9], soc_gpio_in[9], gpio_loopback_zero[11], soc_gpio_hiz[9])
// unused pads: analog mode (DM 000, input buffer off, output off), the setting
// ChipFoundry's knowledge base asks for on every unused OpenFrame pad
`OF_GPIO_NOIN(u_gpio_cfg_12, 12, 3'd0, 1'b0, 1'b1)
`OF_GPIO_NOIN(u_gpio_cfg_13, 13, 3'd0, 1'b0, 1'b1)
// the programming strap: low unless driven
`OF_GPIO(u_gpio_cfg_14, 14, 3'd2, 1'b0, flash_prog, 1'b1)

// top edge. Analog pads: digital buffers off, the pad reaches the core on analog_io
`OF_GPIO_NOIN(u_gpio_cfg_15, 15, 3'd0, 1'b0, 1'b1)
`OF_GPIO_NOIN(u_gpio_cfg_16, 16, 3'd0, 1'b0, 1'b1)
`OF_GPIO_NOIN(u_gpio_cfg_17, 17, 3'd0, 1'b0, 1'b1)
assign pad_adc_vinp = analog_io[16];
assign pad_adc_vinn = analog_io[17];
// analog_io[15] carries ADC_VREF. That is a supply net in the power intent (the
// macro's vref is a power pin), so the port is put on it in the power plan
// (connect_global_net -type net), not in RTL.

// TEST and SE (scan test): inputs with the pad's pull-down, low unless driven
`OF_GPIO(u_gpio_cfg_18, 18, 3'd2, 1'b0, pad_test_i, 1'b1)
`OF_GPIO(u_gpio_cfg_19, 19, 3'd2, 1'b0, pad_se_i, 1'b1)
// JTAG. TCK has the pad's pull-down, TMS and TDI the pull-up, so that with no
// debugger connected the TAP stays in its reset state.
`OF_GPIO(u_gpio_cfg_20, 20, 3'd2, 1'b0, jtag_tck, 1'b1)
`OF_GPIO(u_gpio_cfg_21, 21, 3'd3, 1'b1, jtag_tms, 1'b1)
`OF_GPIO(u_gpio_cfg_22, 22, 3'd3, 1'b1, jtag_tdi, 1'b1)
`OF_GPIO_NOIN(u_gpio_cfg_23, 23, 3'd4, jtag_tdo, 1'b0)

// left edge
`OF_IO(u_gpio_cfg_24, 24, 10)
`OF_IO(u_gpio_cfg_25, 25, 11)
`OF_IO(u_gpio_cfg_26, 26, 12)
`OF_IO(u_gpio_cfg_27, 27, 13)
`OF_IO(u_gpio_cfg_28, 28, 14)
`OF_IO(u_gpio_cfg_29, 29, 15)
`OF_IO(u_gpio_cfg_30, 30, 16)
`OF_IO(u_gpio_cfg_31, 31, 17)
`OF_IO(u_gpio_cfg_32, 32, 18)
`OF_IO(u_gpio_cfg_33, 33, 19)
`OF_IO(u_gpio_cfg_34, 34, 20)
`OF_IO(u_gpio_cfg_35, 35, 21)
// the flash's IO2 (write protect) and IO3 (hold): held high
`OF_GPIO_NOIN(u_gpio_cfg_36, 36, 3'd4, 1'b1, 1'b0)
`OF_GPIO_NOIN(u_gpio_cfg_37, 37, 3'd4, 1'b1, 1'b0)

// bottom edge: the clock, the board's flash, the LED
`OF_GPIO(u_gpio_cfg_38, 38, 3'd1, 1'b0, pad_clk_i, 1'b1)
// (the flash's select is held high in scan mode: shifting must not reach the flash)
`OF_PT_OUT(u_gpio_cfg_39, 39, (flash_csb | soc_scan_mode), ftdi_csb)
`OF_PT_OUT(u_gpio_cfg_40, 40, flash_sck,  ftdi_sck)
`OF_PT_OUT(u_gpio_cfg_41, 41, flash_mosi, ftdi_sdi)
`OF_GPIO(u_gpio_cfg_42, 42, 3'd1, 1'b0, flash_miso, 1'b1)
// the LED: an output, GPIO bit 22 (its output-enable bit has no effect). The
// pad's input buffer is off in output mode, so nothing may hang on its input
// (ChipFoundry's output-enable check stops on that): the bit reads back the
// value driven.
`OF_GPIO_NOIN(u_gpio_cfg_43, 43, 3'd4, soc_gpio_out[22], 1'b0)
assign soc_gpio_in[22] = soc_gpio_out[22];
/* verilator lint_on PINCONNECTEMPTY */
// GPIO bits whose pads are not general GPIO read 0 from the GPIO block
// (bit 22, the LED, reads back the value driven, see above)

// reset from the frame (1.8 V domain, active low): the reset pad, and the
// frame's power-on reset so that the chip is in reset from power-up without
// anything driving the reset pad. The programming strap holds the chip in reset
// as well: its release starts the chip from the flash it has just had written.
assign nrst_raw = resetb_l & porb_l & ~flash_prog;

// The chip's reset is held for NRST_HOLD edges of the pad clock after that.
// While the frame's power-on reset is active its pads may pass nothing, the
// clock included, so with the reset pad high the first clock edge may arrive
// as the reset is released.
// A shift register, cleared asynchronously and filled with ones by the clock:
// each stage's only input is the stage before, so a release at any moment of a
// running clock (the reset pad, FLASH_PROG) or a short first clock pulse can
// upset the first stage at most, and the stages after it take that up.
localparam NRST_HOLD = 64;
// (Its last stage is the next stages' data and u_soc's asynchronous reset:
// the usual reset-synchroniser structure.)
/* verilator lint_off SYNCASYNCNET */
reg [NRST_HOLD-1:0] nrst_hold;
/* verilator lint_on SYNCASYNCNET */
always @(posedge pad_clk_i or negedge nrst_raw)
  if (!nrst_raw) nrst_hold <= {NRST_HOLD{1'b0}};
  else           nrst_hold <= {nrst_hold[NRST_HOLD-2:0], 1'b1};
assign pad_nrst_i = nrst_hold[NRST_HOLD-1];

endmodule
