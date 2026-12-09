// =====================================================================
// nanosoc_chip_pads_openframe.v -- the OpenFrame wrapper behind the pad-level
// port list of nanosoc_chip_pads, for gate-level simulation (and, with OF_RTL_SIM,
// for simulation of the wrapper's RTL: the same frame around the RTL design).
//
// The SoC Labs testbench instantiates a module called nanosoc_chip_pads and
// talks to its pads (CLK, NRST, P0, P1, SWDIO, SWDCK, TEST, SE). This file
// provides that module: it holds the gate netlist of openframe_project_wrapper
// (instance u_openframe) and a model of what ChipFoundry's frame does around
// it: the 44 GPIO pads, the loopback constants, the reset pad and the
// power-on reset, and of the development board's SPI flash on GPIO 39-42, 36
// and 37 (spiflash_model.v). The testbench is used unchanged.
//
// It also
//   - preloads the instruction memory (the memory macro models) from image.hex,
//     as the RTL simulation's IMEM_0_RAM_PRELOAD does with a ROM;
//   - checks, once reset is over, that every pad's static configuration is
//     what ../README.md's pad map says;
//   - gives the first word of the data memory a value: the boot ROM reads it
//     before anything has written it (sw/bootrom/of_boot.c), and an unknown
//     there would spread through the processor model. Silicon has some value.
//
// The memory instances' names come from openframe_gl_paths.vh, which
// run_gl_sim.sh writes from the netlist, each a path below this module:
//   OF_MEM_DFFRAM defined: ChipFoundry's DFFRAM blocks (dffram_pg_models.v),
//                 OF_IMEM_LO and OF_IMEM_HI (512 words each), OF_DMEM (256;
//                 or OF_DMEM_LO and OF_DMEM_HI, 128 words each, when the
//                 data memory is two blocks; OF_DMEM_HI is not there when
//                 flip-flops are its upper half). In an RTL run a path may
//                 be a memory of flip-flops (rtl/sl_sram_dffram.v, sl_sram_ff):
//                 same pins and the same array m.RAM as a block's model. In a
//                 NETLIST such a memory is flops among the cells: there is no
//                 path then, OF_<name>_FLOPS is defined instead, and the
//                 memory is reached through openframe_ff_preload.vh
//                 (ffram_gl_preload.py: of_dep_<name>, of_peek_<name>,
//                 of_aq_<name>, of_ffclk_<name>),
//                 OF_EXPRAM_L and OF_EXPRAM_H (128 each; 512 each, DFFRAM512x32,
//                 when OF_EXPRAM_2K is defined: config.tcl's of_expram_2k);
//   OF_MEM_COMPILER defined: blocks from the DFFRAM compiler (same file), OF_IMEM
//                 (1024 words), OF_DMEM, OF_EXPRAM_L and OF_EXPRAM_H (512 each);
//   otherwise:    the OpenRAM macro, OF_IMEM, OF_DMEM, OF_EXPRAM_L, OF_EXPRAM_H
//                 (2048 words each).
//   OF_MEM_GATES defined as well as OF_MEM_DFFRAM: the DFFRAM blocks are their
//                 gate netlists (OL-DFFRAM hdl/gl), not models. The backdoor is
//                 then a deposit into each storage latch, through the tasks of
//                 openframe_mem_preload.vh (dffram_gl_preload.py), and with
//                 OF_SDF each block gets ChipFoundry's SDF for it (OF_SDF_512,
//                 OF_SDF_256, OF_SDF_128 in openframe_gl_paths.vh).
// Defines: OF_SDF annotates the netlist with openframe_project_wrapper.sim.flat.sdf
//          (looked for in the directory the simulation runs in), taking the
//          corner OF_SDF_MTM names: "MINIMUM" fast, "TYPICAL", "MAXIMUM" slow
//          (the default; write_sim_netlist.tcl writes the three);
//          OF_ZERO_RAM starts the three data memories at 0 and not X;
//          OF_FLASH gives the flash the contents of flash.hex (bytes, one a line;
//          sw/mkflashimg.py --hex; looked for in the directory the simulation
//          runs in) in place of an erased flash;
//          OF_NO_IMEM_PRELOAD leaves the instruction memory as it powers up:
//          the program then has to come from the flash;
//          OF_FLASH_PROG starts with the FLASH_PROG strap (GPIO 14; GPIO 35 with
//          OF_HARDEN_ADC2ND, where pad 14 is the second reference) high and
//          writes flash.hex's bytes to an erased flash the way the board's
//          USB chip would, over GPIO 1-4 through the chip, reads them back,
//          then lets the strap go (the chip starts);
//          OF_BOOT_SKIP puts the boot ROM's "do not load from the flash" word
//          in the data memory's first word, as an uploading host would;
//          OF_NO_HOST takes the host-link pads (GPIO 0, 7-11) off the testbench:
//          the board with nothing on those header pins. The data line is held
//          high, which the chip reads as "the host cannot take a character", so
//          everything sent to the stream port stalls. The run ends, with a
//          message, when the processor fetches the program's first word;
//          OF_TIMEOUT_NS=<n> ends the run with an error after n ns;
//          OF_HEARTBEAT_NS=<n> prints the simulation time every n ns;
//          OF_PADLOG writes every change on the P1[7:0] pads (the host link) and
//          their output enables to padlog.txt, for comparing two runs.
//          OF_NO_VCCD2, OF_NO_ADC_VREF leave the ADC macros' supply or reference
//          out (below; run_supply_missing.sh); OF_NO_ADC_VREF2 the second
//          sensing peripheral's reference (pad 14, with OF_HARDEN_ADC2ND);
//          OF_AMS_CHIP puts the board's analog side and its sensors (of_ams_chip_board.vams) on the
//          analog pads' core side and on vccd2/vssd2, for the mixed-signal runs (run_ams_chip.sh, which
//          binds the converters' macros to their transistor-level netlists): the reference and vccd2
//          below are then the board model's, and the macros' models are not used;
//          OF_AMS_CHIP_SWAP (with it) wires the board's pair 0 to pads 12/13 and pair 1 to 16/17;
//          OF_VCCD_LATE_NS=<n> brings the 1.8 V rails up n ns after the 3.3 V,
//          after the frame's power-on reset has released, so that no reset
//          reaches the wrapper; OF_RESET_PRESS_NS=<t> then presses RESET for
//          20 us at t (below).
// =====================================================================
`timescale 1ns/1ps
`include "openframe_gl_paths.vh"
// the expansion memories' words and, with OF_MEM_GATES, their SDF (OF_EXPRAM_2K: a
// DFFRAM512x32 each in place of a DFFRAM128x32)
`ifdef OF_EXPRAM_2K
`define OF_EXPRAM_WORDS 512
`define OF_SDF_EXPRAM `OF_SDF_512
`else
`define OF_EXPRAM_WORDS 128
`define OF_SDF_EXPRAM `OF_SDF_128
`endif

// One frame pad, reduced to what the wrapper uses of sky130_fd_io gpiov2:
// drive modes 000 (analog, output off), 001 (input only), 110 (strong
// push-pull) and 111 (weak drive: the pull-down of an input, which anything
// else on the pad overrides); the input buffer reads 0 when it is disabled.
// enh is the pad's ENABLE_H, which the frame ties to its power-on reset
// (porb_h, chip_io_openframe.v): while the power-on reset is active the pad
// does not drive, whatever the wrapper asks for. What its input does then, the
// two published descriptions of the pad do not agree on:
//   - SkyWater's I/O user guide ("Input buffer enable during reset"): with
//     ENABLE_INP_H tied low, as the frame has it, the input buffer is off.
//     Nothing reaches the wrapper before the power-on reset ends, the clock
//     included. This is what the model does unless told otherwise: it is the
//     reading under which the wrapper's reset gets no clock edge of its own.
//   - the PDK's Verilog model of the pad (sky130_fd_io__gpiov2, IN): the
//     1.8 V input follows the pad whenever ENABLE_VDDIO is 1, which the frame
//     ties high, whatever ENABLE_H is. With OF_PADS_READ_IN_POR defined the
//     model does that: every input passes during the power-on reset.
// The chip may do either, so the wrapper has to start correctly under both
// (run_por_mode.sh runs both).
// The input buffer comes on 1 ns after the driver, so that a pad with its own
// pull is read at the pulled level, not as the floating pad it was until then.
// (A real pad reads whatever level it floated at until its 5 kohm pull has
// moved it, a fraction of a microsecond: the wrapper's reset hold covers that,
// and of_por_mon.sv measures by how much.)
module openframe_gpio_pad_model (
  inout  wire PAD,
  input  wire enh,
  input  wire out,
  input  wire oeb,
  input  wire inp_dis,
  input  wire dm2,
  input  wire dm1,
  input  wire dm0,
  output wire in
);
  wire weak  = ({dm2, dm1, dm0} === 3'b111);
  wire drive = (enh === 1'b1) && (oeb === 1'b0) && ({dm2, dm1, dm0} !== 3'b000) && ({dm2, dm1, dm0} !== 3'b001);
  wire #1 enh_in = enh;
  bufif1                (PAD, out, drive && !weak);
  bufif1 (weak1, weak0) (PAD, out, drive && weak);
`ifdef OF_PADS_READ_IN_POR
  assign in = (enh_in !== 1'b1 || inp_dis === 1'b0) ? PAD : 1'b0;
`else
  assign in = (enh_in === 1'b1 && inp_dis === 1'b0) ? PAD : 1'b0;
`endif
endmodule

module nanosoc_chip_pads (
`ifdef POWER_PINS
  inout  wire          VDDIO,
  inout  wire          VSSIO,
  inout  wire          VDD,
  inout  wire          VSS,
  inout  wire          VDDACC,
`endif
  input  wire          SE,
  input  wire          CLK,
  input  wire          TEST,
  input  wire          NRST,   // active low
  inout  wire  [15:0]  P0,
  inout  wire  [15:0]  P1,
  inout  wire          SWDIO,
  input  wire          SWDCK
);

  // ---------------------------------------------------------------- frame
  wire [43:0] gpio_in, gpio_out, gpio_oeb, gpio_inp_dis;
  wire [43:0] gpio_ib_mode_sel, gpio_vtrip_sel, gpio_slow_sel, gpio_holdover;
  wire [43:0] gpio_analog_en, gpio_analog_sel, gpio_analog_pol;
  wire [43:0] gpio_dm2, gpio_dm1, gpio_dm0;
  wire [43:0] analog_io, analog_noesd_io;
  wire [43:0] pad;                      // the pads that the testbench does not reach

  supply1 vpwr;
  supply0 vgnd;
  // The ADC macro's supplies as the board gives them: vccd2/vssd2 (a jumper on the
  // board) and the reference on pad 15. The macro's model reads its supply pins
  // and ends the simulation when it is clocked without them, so these three have
  // to be driven here. OF_NO_VCCD2 and OF_NO_ADC_VREF leave one out: the macros'
  // model then reports "sar_macro_model: ERROR" (and ends the run unless told to
  // carry on, +sar_macro_supply_nofatal); run_supply_missing.sh runs both.
`ifdef OF_NO_VCCD2
  wire vccd2_brd;                       // jumper not fitted: floating
`else
  wire vccd2_brd = 1'b1;
`endif
`ifdef OF_AMS_CHIP
  // the reference comes from the board model (below)
`elsif OF_NO_ADC_VREF
`else
  // both of pad 15's analog pins: the reference is on one of them, as config.tcl's
  // adc_vref_pin chose (analog_noesd_io straight from the pad, analog_io through its
  // 150 ohm); the other is not connected inside the wrapper
  assign analog_io[15] = 1'b1;
  assign analog_noesd_io[15] = 1'b1;
`endif
`ifdef OF_HARDEN_ADC2ND
`ifndef OF_AMS_CHIP
`ifndef OF_NO_ADC_VREF2
  // the second sensing peripheral's reference, pad 14 (its own, for its two macros;
  // the power plan puts them on analog_io[14]): both pins, as for pad 15
  assign analog_io[14] = 1'b1;
  assign analog_noesd_io[14] = 1'b1;
`endif
`endif
`endif
`ifdef OF_AMS_CHIP
  // (the macros are transistor-level netlists: no model to watch; the board model drives both references)
`elsif OF_RTL_SIM
  // In an RTL run the macros' models have no supply pins (the supplies are connected in
  // the power plan, not in RTL), so a missing reference cannot show there. This stands
  // in for the power plan's connection: each converter needs its peripheral's reference
  // pad driven (the first peripheral's four pad 15, the second's two pad 14) whenever
  // its macro is clocked; the first clock edge without it is reported once a converter,
  // as the model reports a missing supply at gate level. A netlist (no OF_RTL_SIM) has
  // the real connection, and the models check it themselves.
`ifdef OF_HARDEN_ADC2ND
  wire of_vref2_ok = (analog_io[14] === 1'b1) || (analog_noesd_io[14] === 1'b1);
`endif
  wire of_vref1_ok = (analog_io[15] === 1'b1) || (analog_noesd_io[15] === 1'b1);
  `define OF_VREF_WATCH(K, MODEL, OK, PAD, REP) \
    reg REP = 1'b0; \
    always @(posedge MODEL.clk) if (!(OK) && !REP) begin \
      REP = 1'b1; \
      $display("[OPENFRAME] ERROR: ADC macro %0d clocked at %0t with its reference pad %0d not driven", K, $time, PAD); \
    end
`ifdef OF_ADC_MODEL_0
  `OF_VREF_WATCH(0, `OF_ADC_MODEL_0, of_vref1_ok, 15, of_vref_rep0)
`endif
`ifdef OF_ADC_MODEL_1
  `OF_VREF_WATCH(1, `OF_ADC_MODEL_1, of_vref1_ok, 15, of_vref_rep1)
`endif
`ifdef OF_ADC_MODEL_2
  `OF_VREF_WATCH(2, `OF_ADC_MODEL_2, of_vref1_ok, 15, of_vref_rep2)
`endif
`ifdef OF_ADC_MODEL_3
  `OF_VREF_WATCH(3, `OF_ADC_MODEL_3, of_vref1_ok, 15, of_vref_rep3)
`endif
`ifdef OF_HARDEN_ADC2ND
`ifdef OF_ADC_MODEL_4
  `OF_VREF_WATCH(4, `OF_ADC_MODEL_4, of_vref2_ok, 14, of_vref_rep4)
  `OF_VREF_WATCH(5, `OF_ADC_MODEL_5, of_vref2_ok, 14, of_vref_rep5)
`endif
`endif
`endif

  // power-on reset of the frame: released well before the testbench's NRST.
  // It also enables the pads (enh above).
  reg porb;
  initial begin porb = 1'b0; #53 porb = 1'b1; end
`ifdef OF_VCCD_LATE_NS
  // The 1.8 V rails (vccd, vccd1) up OF_VCCD_LATE_NS after the 3.3 V, after the
  // frame's power-on reset has released: ChipFoundry's POR watches the 3.3 V
  // only. The frame hands the 1.8 V domain its POR and the reset pin through
  // level shifters on vccd, which give X while vccd is down and the pin's level
  // once it is up: the wrapper sees no reset at all, only X and then 1, and its
  // pads' inputs are X until then. Nobody presses RESET at power-up here: the
  // testbench's NRST resets the testbench's models only, the reset pin stays on
  // the pad's pull-up. OF_RESET_PRESS_NS presses it for 20 us at that time
  // (the board's rule: RESET after every power-up, or a supervisor), and the
  // frame's checks start once it is released; the pads still unknown just
  // before the press are counted. ChipFoundry's frame RTL shows the same
  // (run_frame_sim.sh, run C). What silicon does without the press is unknown.
  reg of_v18 = 1'b0, of_press = 1'b0, of_chk = 1'b0;
  wire of_porb_l = of_v18 ? porb : 1'bx;
  wire of_resetb = of_press ? 1'b0 : (of_v18 ? 1'b1 : 1'bx);
  integer of_nx, of_k;
  initial begin
    #(`OF_VCCD_LATE_NS) of_v18 = 1'b1;
    $display("[OPENFRAME] 1.8 V rails up at %0t, after the frame's power-on reset (released at 53 ns): no reset reaches the wrapper", $time);
  end
`ifdef OF_RESET_PRESS_NS
  initial begin
    #(`OF_RESET_PRESS_NS);
    of_nx = 0;
    for (of_k = 0; of_k < 44; of_k = of_k + 1)
      if (of_k != 38 && gpio_oeb[of_k] === 1'b0 && gpio_out[of_k] !== 1'b0 && gpio_out[of_k] !== 1'b1) of_nx = of_nx + 1;
    for (of_k = 0; of_k < 44; of_k = of_k + 1)
      if (gpio_oeb[of_k] !== 1'b0 && gpio_oeb[of_k] !== 1'b1) of_nx = of_nx + 1;
    $display("[OPENFRAME] RESET pressed at %0t; pads with an unknown output or output enable just before it: %0d", $time, of_nx);
    of_press = 1'b1;
    #20000 of_press = 1'b0;
    $display("[OPENFRAME] RESET released at %0t", $time);
    of_chk = 1'b1;
  end
`endif
`else
  wire of_porb_l = porb;
  wire of_chk = 1'b1;
  // The reset pad as the frame hands it to the wrapper. A net of its own, so
  // that a test can hold the pad high from time zero (run_por_mode.sh) while
  // the testbench's NRST still resets the testbench's own models.
  wire of_resetb = NRST;
`endif
  // TEST and SE likewise: a test can hold the pads high (floating, until the
  // pads' pull-downs win) without touching the testbench's own nets
  wire of_test = TEST;
  wire of_se   = SE;

  // The testbench's own pull-ups and pull-downs (pull strength) override these.
  // They stand for the board: a pad nothing drives must not float into the logic.
  // P1[8], the flash's select, gets none: the board may have none, and the pad's
  // own pull-up has to hold it (checked below). Nor does P0[14], GPIO 3, the
  // USB chip's select for the flash: that chip drives it only in SPI mode.
  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin : g_weak
      if (i != 14) begin : g_p0
        pullup (weak1) (P0[i]);
      end
      if (i != 8) begin : g_p1
        pullup (weak1) (P1[i]);
      end
    end
  endgenerate
  // GPIO 3 must never float or be unknown once the pads are on
  always @(P0[14] or porb or of_chk) #2 if (porb === 1'b1 && of_chk === 1'b1 && P0[14] !== 1'b0 && P0[14] !== 1'b1)
    $display("[OPENFRAME] ERROR: GPIO 3 (the USB chip's select for the flash) is %b at %0t", P0[14], $time);
  // the flash's select must never float or be unknown once the supplies are up
  // (while the power-on reset is active the pads are off and nothing holds it)
  always @(P1[8] or of_chk) if (porb === 1'b1 && of_chk === 1'b1 && $time > 60 && P1[8] !== 1'b0 && P1[8] !== 1'b1)
    $display("[OPENFRAME] ERROR: the flash's CSB (GPIO 39) is %b at %0t", P1[8], $time);
  pullup (weak1) (SWDIO);

  // ------------------------------------------------------------- the pads
  // pad map: ../README.md
  // the host link's mode strap P1[7]: GPIO 11, or GPIO 33 on a chip with the second
  // sensing peripheral (whose converter 1 has GPIO 10 and 11)
`ifdef OF_HARDEN_ADC2ND
  `define OF_STRAP_PAD 33
`else
  `define OF_STRAP_PAD 11
`endif
  `define OF_PAD(inst, n, net) \
    openframe_gpio_pad_model inst ( .PAD(net), .enh(porb), .out(gpio_out[n]), .oeb(gpio_oeb[n]), \
      .inp_dis(gpio_inp_dis[n]), .dm2(gpio_dm2[n]), .dm1(gpio_dm1[n]), .dm0(gpio_dm0[n]), .in(gpio_in[n]) );

  // input-only pads: the pad is an input of this module, so it is read directly
  // (TEST, SE and SWDCK also have the pad's weak pull-down, which the testbench's
  // driver overrides)
`ifdef OF_PADS_READ_IN_POR
  `define OF_PAD_IN(n, net) \
    assign gpio_in[n] = (porb !== 1'b1 || gpio_inp_dis[n] === 1'b0) ? net : 1'b0;
`else
  `define OF_PAD_IN(n, net) \
    assign gpio_in[n] = (porb === 1'b1 && gpio_inp_dis[n] === 1'b0) ? net : 1'b0;
`endif

  // the host link and UART2: P1[7:0] (GPIO 11, the mode strap P1[7], is an input
  // with the pad's pull-up, which the testbench's driver overrides; GPIO 0 and
  // GPIO 8, the data line, have the pull-up while the chip does not drive them)
`ifdef OF_FF_PRELOAD
  // Memories that are flops in the netlist (the memory wrapper's flip-flop
  // memories; run_gl_sim.sh marks them OF_<name>_FLOPS): of_dep_<name> and
  // of_peek_<name> as the blocks' gate netlists have them further down, and the
  // memory's registered address of_aq_<name> and clock of_ffclk_<name>. (Here,
  // before their first use: a wire has to be declared first.)
  `include "openframe_ff_preload.vh"
  reg [31:0] of_ffrb;
  integer    of_ffbad, of_ffn;
  reg [31:0] of_vec;
  // A deposit into a flop stays only while its clock is quiet, and the flops'
  // clock gates start unknown: wait for the clock to have run under reset.
`ifdef OF_IMEM_LO_FLOPS
`define OF_FF_CLK of_ffclk_OF_IMEM_LO
`elsif OF_IMEM_HI_FLOPS
`define OF_FF_CLK of_ffclk_OF_IMEM_HI
`elsif OF_DMEM_FLOPS
`define OF_FF_CLK of_ffclk_OF_DMEM
`else
`define OF_FF_CLK of_ffclk_OF_EXPRAM_L
`endif
`endif
`ifdef OF_NO_HOST
  wire [7:0] of_nh;             // the host-link pads with nothing connected
  // The data line gets no pull here: the board has none. Its pad's own pull-up
  // holds it high, which the chip reads as "the host cannot take a character".
  always @(of_nh[2] or porb) #2 if (porb === 1'b1 && of_nh[2] === 1'bz)
    $display("[OPENFRAME] ERROR: the host link's data line (GPIO 8) floats at %0t", $time);
  `OF_PAD(u_pad0, 0, of_nh[0])  `OF_PAD(u_pad7, 7, of_nh[1])  `OF_PAD(u_pad8, 8, of_nh[2])  `OF_PAD(u_pad9, 9, of_nh[3])
`ifdef OF_HARDEN_ADC2ND
  // (the second peripheral: data 3 and the mode strap on GPIO 32 and 33, below)
  `OF_PAD(u_pad5, 5, P1[ 4])    `OF_PAD(u_pad6, 6, P1[ 5])
`else
  `OF_PAD(u_pad5, 5, P1[ 4])    `OF_PAD(u_pad6, 6, P1[ 5])    `OF_PAD(u_pad10, 10, of_nh[6])  `OF_PAD(u_pad11, 11, of_nh[7])
`endif
  // the program has started when the processor reads word 0 of the instruction
  // memory after the boot ROM's dealings with the flash are over
  initial begin
    wait (u_flash.reads >= 1 && P1[8] === 1'b1);
`ifdef OF_IMEM_LO_FLOPS
    // flops in a netlist: no enable pin to watch. Once the flash is deselected the
    // ROM leaves the instruction memory alone until it starts the program: it then
    // reads the two vector words and the processor fetches from the memory without
    // a pause. Eight changes of the memory's registered address are that start (one
    // change, a write the bus bridge still held back, is not).
    repeat (8) @(of_aq_OF_IMEM_LO);
`elsif OF_MEM_DFFRAM
    wait (`OF_IMEM_LO .EN0 === 1'b1 && `OF_IMEM_LO .WE0 === 4'b0 && `OF_IMEM_LO .A0 === 0);
`else
    wait (0);                   // only written for the pre-hardened DFFRAM blocks
`endif
    $display("[OPENFRAME] no host: the program started at %0t (mode strap reads %b, flash reads %0d)", $time, gpio_in[`OF_STRAP_PAD], u_flash.reads);
    if (of_nh[2] === 1'b1) $display("[OPENFRAME] no host: the data line (GPIO 8) reads 1 with nothing attached");
    else                   $display("[OPENFRAME] ERROR: no host: the data line (GPIO 8) is %b with nothing attached", of_nh[2]);
    #2000 $finish;
  end
`else
  `OF_PAD(u_pad0, 0, P1[ 0])    `OF_PAD(u_pad7, 7, P1[ 1])    `OF_PAD(u_pad8, 8, P1[ 2])    `OF_PAD(u_pad9, 9, P1[ 3])
`ifdef OF_HARDEN_ADC2ND
  // the second peripheral's converter 1 is on GPIO 10 and 11 (analog, with the other
  // pads the testbench does not reach, below); data 3 and the strap are on 32 and 33
  `OF_PAD(u_pad5, 5, P1[ 4])    `OF_PAD(u_pad6, 6, P1[ 5])
`else
  `OF_PAD(u_pad5, 5, P1[ 4])    `OF_PAD(u_pad6, 6, P1[ 5])    `OF_PAD(u_pad10, 10, P1[ 6])  `OF_PAD(u_pad11, 11, P1[ 7])
`endif
`endif
  // the board's flash: P1[8..11] on GPIO 39-42 (CSB, CLK, IO0, IO1), P1[13], P1[14] on 36, 37 (IO2, IO3)
  `OF_PAD(u_pad39, 39, P1[ 8])  `OF_PAD(u_pad40, 40, P1[ 9])  `OF_PAD(u_pad41, 41, P1[10])  `OF_PAD(u_pad42, 42, P1[11])
  `OF_PAD(u_pad23, 23, P1[12])  `OF_PAD(u_pad36, 36, P1[13])  `OF_PAD(u_pad37, 37, P1[14])  `OF_PAD(u_pad43, 43, P1[15])

  `OF_PAD(u_pad24, 24, P0[ 0])  `OF_PAD(u_pad25, 25, P0[ 1])  `OF_PAD(u_pad26, 26, P0[ 2])  `OF_PAD(u_pad27, 27, P0[ 3])
  `OF_PAD(u_pad28, 28, P0[ 4])  `OF_PAD(u_pad29, 29, P0[ 5])  `OF_PAD(u_pad30, 30, P0[ 6])  `OF_PAD(u_pad31, 31, P0[ 7])
`ifdef OF_HARDEN_ADC2ND
  // GPIO 32 and 33: the host link's data 3 (P1[6]) and its mode strap (P1[7]), moved from
  // GPIO 10 and 11; P0[8] and P0[9] reach no pad. Pads 10 and 11 are analog (pad[]).
`ifdef OF_NO_HOST
  `OF_PAD(u_pad32, 32, of_nh[6])  `OF_PAD(u_pad33, 33, of_nh[7])
`else
  `OF_PAD(u_pad32, 32, P1[ 6])  `OF_PAD(u_pad33, 33, P1[ 7])
`endif
  `OF_PAD(u_pad10, 10, pad[10])  `OF_PAD(u_pad11, 11, pad[11])
`else
  `OF_PAD(u_pad32, 32, P0[ 8])  `OF_PAD(u_pad33, 33, P0[ 9])
`endif
  `OF_PAD(u_pad34, 34, P0[10])
`ifndef OF_HARDEN_ADC2ND
  `OF_PAD(u_pad35, 35, P0[11])
`endif
  `OF_PAD(u_pad1, 1, P0[12])    `OF_PAD(u_pad2, 2, P0[13])    `OF_PAD(u_pad3, 3, P0[14])    `OF_PAD(u_pad4, 4, P0[15])

  `OF_PAD(u_pad21, 21, SWDIO)

  `OF_PAD_IN(38, CLK)
  `OF_PAD_IN(20, SWDCK)
  `OF_PAD_IN(18, of_test)
  `OF_PAD_IN(19, of_se)

  // analog pads (15 reference, 16/17 ADC inputs), unused pads (12, 13, 22) and the
  // programming strap FLASH_PROG (14: the pad's pull-down unless driven below).
  // With OF_HARDEN_ADC2ND pad 14 is the second reference (analog) and the strap is
  // pad 35, which is then no port pin: the testbench's P0[11] reaches no pad.
  `OF_PAD(u_pad15, 15, pad[15])  `OF_PAD(u_pad16, 16, pad[16])  `OF_PAD(u_pad17, 17, pad[17])
  `OF_PAD(u_pad12, 12, pad[12])  `OF_PAD(u_pad13, 13, pad[13])  `OF_PAD(u_pad22, 22, pad[22])  `OF_PAD(u_pad14, 14, pad[14])
`ifdef OF_HARDEN_ADC2ND
  `OF_PAD(u_pad35, 35, pad[35])
`ifdef OF_FP_NEG_PAD14
  // a negative control: the programming strap driven on the OLD pad (14, analog on this
  // chip): the chip is not held and passes nothing through, the programming must fail
`define OF_FP_PAD pad[14]
`else
`define OF_FP_PAD pad[35]
`endif
`else
`define OF_FP_PAD pad[14]
`endif

`ifdef OF_AMS_CHIP
  // The board's analog side and its sensors (of_ams_chip_board.vams), on the core side of pads 12, 13,
  // 15, 16 and 17 (the pad's 150 ohm is in the board model), on vccd2/vssd2, and the zero switches on
  // P0[0] and P0[1] as the board monitor (of_board_mon.sv) has those pins; P0[5:2] tell a scenario the
  // program's phase (a test fixture on header pins, ams_chip_sw/of_ams_chip_campaign).
  wire of_ams_vccd2, of_ams_vssd2;
`ifdef OF_RTL_SIM
  localparam integer OF_AMS_RTL = 1;
`else
  localparam integer OF_AMS_RTL = 0;
`endif
`ifdef OF_AMS_CHIP_SWAP
  of_ams_chip_board #(.RTL(OF_AMS_RTL)) u_ams_board (.a16(analog_io[12]), .a17(analog_io[13]), .a12(analog_io[16]),
    .a13(analog_io[17]), .a15(analog_io[15]), .vccd2(of_ams_vccd2), .vssd2(of_ams_vssd2), .zsw0(P0[0]), .zsw1(P0[1]),
    .phase(P0[5:2])
`ifdef OF_HARDEN_ADC2ND
    , .a22(analog_io[22]), .a23(analog_io[23]), .a10(analog_io[10]), .a11(analog_io[11]), .a14(analog_io[14])
`endif
    );
`else
  of_ams_chip_board #(.RTL(OF_AMS_RTL)) u_ams_board (.a16(analog_io[16]), .a17(analog_io[17]), .a12(analog_io[12]),
    .a13(analog_io[13]), .a15(analog_io[15]), .vccd2(of_ams_vccd2), .vssd2(of_ams_vssd2), .zsw0(P0[0]), .zsw1(P0[1]),
    .phase(P0[5:2])
`ifdef OF_HARDEN_ADC2ND
    , .a22(analog_io[22]), .a23(analog_io[23]), .a10(analog_io[10]), .a11(analog_io[11]), .a14(analog_io[14])
`endif
    );
`endif
`endif

  // ------------------------------------------------------- the board's flash
`ifdef OF_FLASH
`define OF_FLASH_FILE "flash.hex"
`else
`define OF_FLASH_FILE ""
`endif
`ifdef OF_FLASH_PROG
  spiflash_model u_flash (                          // erased: written below
`else
  spiflash_model #(.FILE(`OF_FLASH_FILE)) u_flash (
`endif
    .csb(P1[8]), .clk(P1[9]), .io0(P1[10]), .io1(P1[11]), .io2(P1[13]), .io3(P1[14]));

`ifdef OF_FLASH_PROG
  // The board's USB chip (GPIO 1 SDO, 2 SDI, 3 CSB, 4 SCK) writing the flash
  // through the chip, with FLASH_PROG high. SPI mode 0, OF_FT_HALF_NS a half
  // clock period.
`ifndef OF_FT_HALF_NS
`define OF_FT_HALF_NS 50
`endif
  reg        of_prog = 1'b1, of_prog_drv = 1'b1;
  reg        ft_drv = 1'b0, ft_csb = 1'b1, ft_sck = 1'b0, ft_sdi = 1'b0;
  assign `OF_FP_PAD = of_prog_drv ? of_prog : 1'bz;
  assign P0[13]  = ft_drv ? ft_sdi : 1'bz;
  assign P0[14]  = ft_drv ? ft_csb : 1'bz;
  assign P0[15]  = ft_drv ? ft_sck : 1'bz;
  wire       ft_sdo = P0[12];
  reg [7:0]  of_fl [0:65535];
  reg [7:0]  ft_rx;
  integer    ft_i, ft_n, ft_a, ft_bad;

  task ft_byte (input [7:0] o);     // one byte out, ft_rx in
    integer b;
    begin
      for (b = 7; b >= 0; b = b - 1) begin
        ft_sdi = o[b];
        #(`OF_FT_HALF_NS) ft_rx = {ft_rx[6:0], ft_sdo};
        ft_sck = 1'b1;
        #(`OF_FT_HALF_NS) ft_sck = 1'b0;
      end
    end
  endtask
  // GPIO 1 carries the flash's data to the USB chip. On the board that chip
  // drives the same net itself whenever it is not in SPI mode, so the pad may
  // drive only while the USB chip selects the flash (GPIO 3 low). Checked half
  // a clock after every change of the select, when the path has settled.
  integer    ft_oe_n = 0, ft_oe_bad = 0;
  task ft_oe_check (input want_oeb);
    begin
      ft_oe_n = ft_oe_n + 1;
      if (gpio_oeb[1] !== want_oeb) begin
        ft_oe_bad = ft_oe_bad + 1;
        if (ft_oe_bad <= 4)
          $display("[OPENFRAME] ERROR: GPIO 1's oeb is %b with FLASH_PROG high and the USB chip's select %b at %0t", gpio_oeb[1], ft_csb, $time);
      end
    end
  endtask
  task ft_start; begin ft_csb = 1'b0; #(`OF_FT_HALF_NS); ft_oe_check(1'b0); end endtask
  task ft_stop;  begin #(`OF_FT_HALF_NS) ft_csb = 1'b1; #(2 * `OF_FT_HALF_NS); ft_oe_check(1'b1); end endtask

`ifdef OF_FLASH_PROG_TRACE
  reg [7:0] ft_out [0:2047];
  task ft_tool_replay;
    integer fd, r, nout, nin, chk, k, v, nt, nchk;
    begin
      ft_bad = 0; nt = 0; nchk = 0;
      fd = $fopen("flash_trace.txt", "r");
      if (fd == 0) $display("[OPENFRAME] ERROR: no flash_trace.txt for OF_FLASH_PROG_TRACE");
      while (fd != 0 && $fscanf(fd, "%d %d %d", nout, nin, chk) == 3) begin
        for (k = 0; k < nout; k = k + 1) begin r = $fscanf(fd, "%h", v); ft_out[k] = v; end
        ft_start;
        for (k = 0; k < nout; k = k + 1) ft_byte(ft_out[k]);
        for (k = 0; k < nin; k = k + 1) begin
          ft_byte(8'h00);
          if (chk) begin
            r = $fscanf(fd, "%h", v); nchk = nchk + 1;
            if (ft_rx !== v[7:0]) begin
              ft_bad = ft_bad + 1;
              if (ft_bad <= 4) $display("[OPENFRAME] ERROR: tool transfer %0d, byte %0d read %h, the tool's model %h", nt, k, ft_rx, v[7:0]);
            end
          end
        end
        ft_stop;
        nt = nt + 1;
      end
      if (fd != 0) $fclose(fd);
      if (ft_bad == 0 && nchk > 0)
        $display("[OPENFRAME] flash written through the chip by the programming tool's transfers: %0d transfers, %0d bytes read back as the tool expects, %0d page programs, at %0t", nt, nchk, u_flash.programs, $time);
      else
        $display("[OPENFRAME] ERROR: the programming tool's transfers through the chip: %0d of %0d bytes read back wrong (%0d transfers)", ft_bad, nchk, nt);
    end
  endtask
`endif

  initial begin
    for (ft_i = 0; ft_i < 65536; ft_i = ft_i + 1) of_fl[ft_i] = 8'hxx;
    $readmemh(`OF_FLASH_FILE, of_fl);
    ft_n = 0;
    for (ft_i = 0; ft_i < 65536; ft_i = ft_i + 1) if (of_fl[ft_i] !== 8'hxx) ft_n = ft_i + 1;
    #500;
    // The USB chip is not in SPI mode yet and drives none of its lines. GPIO 3's
    // own pull-up has to keep the flash deselected and GPIO 1's driver off.
    if (P0[14] === 1'b1 && P1[8] === 1'b1 && gpio_oeb[1] === 1'b1)
      $display("[OPENFRAME] FLASH_PROG high with GPIO 3 undriven: it reads 1, the flash is not selected, GPIO 1 does not drive");
    else
      $display("[OPENFRAME] ERROR: FLASH_PROG high with GPIO 3 undriven: GPIO 3 is %b, the flash's CSB %b, GPIO 1's oeb %b", P0[14], P1[8], gpio_oeb[1]);
    ft_drv = 1'b1;
    #(`OF_FT_HALF_NS);
    ft_oe_check(1'b1);              // FLASH_PROG high, the flash not yet selected
`ifdef OF_FLASH_PROG_TRACE
    // The transfers of the programming tool (sw/flashprog.py --trace, made against
    // its own flash model), replayed byte for byte through the chip into this
    // flash model. A line of flash_trace.txt: "<bytes out> <bytes in> <check>",
    // the bytes out, then (check 1) the bytes the tool read back: its identity
    // and data reads are checked here, its status reads are not (this model
    // erases and programs at once).
    ft_tool_replay;
`else
    // the part's identity, read through the chip
    ft_start; ft_byte(8'h9F); ft_byte(8'h00); ft_a = ft_rx; ft_byte(8'h00); ft_a = {ft_a[7:0], ft_rx}; ft_byte(8'h00); ft_a = {ft_a[15:0], ft_rx}; ft_stop;
    if (ft_a[23:0] === 24'hEF4016) $display("[OPENFRAME] flash identity through the chip: %06h", ft_a[23:0]);
    else $display("[OPENFRAME] ERROR: flash identity through the chip reads %06h, expected ef4016", ft_a[23:0]);
    // erase what the image covers, then write it a page at a time
    for (ft_a = 0; ft_a < ft_n; ft_a = ft_a + 4096) begin
      ft_start; ft_byte(8'h06); ft_stop;
      ft_start; ft_byte(8'h20); ft_byte(ft_a[23:16]); ft_byte(ft_a[15:8]); ft_byte(ft_a[7:0]); ft_stop;
    end
    for (ft_a = 0; ft_a < ft_n; ft_a = ft_a + 256) begin
      ft_start; ft_byte(8'h06); ft_stop;
      ft_start; ft_byte(8'h02); ft_byte(ft_a[23:16]); ft_byte(ft_a[15:8]); ft_byte(ft_a[7:0]);
      for (ft_i = ft_a; ft_i < ft_a + 256 && ft_i < ft_n; ft_i = ft_i + 1) ft_byte(of_fl[ft_i]);
      ft_stop;
    end
    // read it back
    ft_bad = 0;
    ft_start; ft_byte(8'h03); ft_byte(8'h00); ft_byte(8'h00); ft_byte(8'h00);
    for (ft_i = 0; ft_i < ft_n; ft_i = ft_i + 1) begin ft_byte(8'h00); if (ft_rx !== of_fl[ft_i]) ft_bad = ft_bad + 1; end
    ft_stop;
    if (ft_bad == 0 && ft_n > 0) $display("[OPENFRAME] flash written and read back through the chip: %0d bytes, %0d page programs, at %0t", ft_n, u_flash.programs, $time);
    else $display("[OPENFRAME] ERROR: flash written through the chip: %0d of %0d bytes read back wrong", ft_bad, ft_n);
`endif
    if (ft_oe_bad == 0) $display("[OPENFRAME] GPIO 1 drove only while the USB chip selected the flash: %0d checks", ft_oe_n);
    else $display("[OPENFRAME] ERROR: GPIO 1's driver was in the wrong state at %0d of %0d checks", ft_oe_bad, ft_oe_n);
    // the USB chip lets go, the strap falls: the chip starts
    ft_drv = 1'b0;
    of_prog = 1'b0; #20 of_prog_drv = 1'b0;
  end
`endif

  // ------------------------------------------------------------ the design
  openframe_project_wrapper u_openframe (
`ifdef USE_POWER_PINS
    .vdda (vpwr), .vdda1 (vpwr), .vdda2 (vpwr), .vssa (vgnd), .vssa1 (vgnd), .vssa2 (vgnd),
`ifdef OF_AMS_CHIP
    .vccd (vpwr), .vccd1 (vpwr), .vccd2 (of_ams_vccd2), .vssd (vgnd), .vssd1 (vgnd), .vssd2 (of_ams_vssd2),
`else
    .vccd (vpwr), .vccd1 (vpwr), .vccd2 (vccd2_brd), .vssd (vgnd), .vssd1 (vgnd), .vssd2 (vgnd),
`endif
    .vddio (vpwr), .vssio (vgnd),
`endif
    .porb_h             (porb),
    .porb_l             (of_porb_l),
    .por_l              (~of_porb_l),
    .resetb_h           (of_resetb),
    .resetb_l           (of_resetb),
    .mask_rev           (32'h0),
`ifdef OF_VCCD_LATE_NS
    .gpio_in            (of_v18 ? gpio_in : {44{1'bx}}),
`else
    .gpio_in            (gpio_in),
`endif
    .gpio_in_h          (gpio_in),
    .gpio_out           (gpio_out),
    .gpio_oeb           (gpio_oeb),
    .gpio_inp_dis       (gpio_inp_dis),
    .gpio_ib_mode_sel   (gpio_ib_mode_sel),
    .gpio_vtrip_sel     (gpio_vtrip_sel),
    .gpio_slow_sel      (gpio_slow_sel),
    .gpio_holdover      (gpio_holdover),
    .gpio_analog_en     (gpio_analog_en),
    .gpio_analog_sel    (gpio_analog_sel),
    .gpio_analog_pol    (gpio_analog_pol),
    .gpio_dm2           (gpio_dm2),
    .gpio_dm1           (gpio_dm1),
    .gpio_dm0           (gpio_dm0),
    .analog_io          (analog_io),
    .analog_noesd_io    (analog_noesd_io),
    .gpio_loopback_one  ({44{1'b1}}),
    .gpio_loopback_zero ({44{1'b0}})
  );

`ifdef OF_SDF
`ifndef OF_SDF_MTM
`define OF_SDF_MTM "MAXIMUM"
`endif
  initial $sdf_annotate("openframe_project_wrapper.sim.flat.sdf", u_openframe, , "sdf_annotate.log", `OF_SDF_MTM);
`ifdef OF_MEM_GATES
  // The memory blocks' own delays: one SDF per block and corner, each value in
  // it given three times, so the choice of column does not matter here.
  initial begin
`ifndef OF_IMEM_LO_FLOPS
    $sdf_annotate(`OF_SDF_512, `OF_IMEM_LO , , "sdf_imem_lo.log", "MAXIMUM");
`endif
`ifndef OF_IMEM_HI_FLOPS
    $sdf_annotate(`OF_SDF_512, `OF_IMEM_HI , , "sdf_imem_hi.log", "MAXIMUM");
`endif
`ifdef OF_DMEM_LO
    $sdf_annotate(`OF_SDF_128, `OF_DMEM_LO , , "sdf_dmem_lo.log", "MAXIMUM");
`ifdef OF_DMEM_HI
    $sdf_annotate(`OF_SDF_128, `OF_DMEM_HI , , "sdf_dmem_hi.log", "MAXIMUM");
`endif
`elsif OF_DMEM_FLOPS
`else
    $sdf_annotate(`OF_SDF_256, `OF_DMEM , , "sdf_dmem.log", "MAXIMUM");
`endif
`ifndef OF_EXPRAM_L_FLOPS
    $sdf_annotate(`OF_SDF_EXPRAM, `OF_EXPRAM_L , , "sdf_expram_l.log", "MAXIMUM");
`endif
`ifndef OF_EXPRAM_H_FLOPS
    $sdf_annotate(`OF_SDF_EXPRAM, `OF_EXPRAM_H , , "sdf_expram_h.log", "MAXIMUM");
`endif
  end
`endif
`endif

`ifdef OF_TIMEOUT_NS
  initial begin
    #(`OF_TIMEOUT_NS);
    $display("[OPENFRAME] ERROR: no end of test after %0d ns", `OF_TIMEOUT_NS);
    $finish;
  end
`endif
`ifdef OF_HEARTBEAT_NS
  always #(`OF_HEARTBEAT_NS) $display("[OPENFRAME] t = %0t", $time);
`endif

`ifdef OF_PADLOG
  // P1[7:0] are GPIO 11, 10, 6, 5, 9, 8, 7, 0; oeb low = the chip drives the pad
  integer of_padlog;
  wire [7:0] of_p1_oeb = {gpio_oeb[11], gpio_oeb[10], gpio_oeb[6], gpio_oeb[5], gpio_oeb[9], gpio_oeb[8], gpio_oeb[7], gpio_oeb[0]};
  wire [7:0] of_p1_out = {gpio_out[11], gpio_out[10], gpio_out[6], gpio_out[5], gpio_out[9], gpio_out[8], gpio_out[7], gpio_out[0]};
  initial of_padlog = $fopen("padlog.txt", "w");
  always @(P1[7:0] or of_p1_oeb or of_p1_out)
    $fdisplay(of_padlog, "%0t pad=%b oeb=%b out=%b", $time, P1[7:0], of_p1_oeb, of_p1_out);
`endif

  // --------------------------------------------------------------- memories
  // image.hex: one byte per line, little-endian words (as sl_ahb_rom reads it).
  // An image that does not fit the instruction memory is an error here: the
  // RTL simulation would run it, in a 16 kbyte ROM model.
`ifdef OF_MEM_COMPILER
  localparam integer IMEM_WORDS = 1024;    // one 1024-word block
`elsif OF_MEM_DFFRAM
  localparam integer IMEM_WORDS = 1024;    // two 512-word blocks
`else
  localparam integer IMEM_WORDS = 2048;    // one OpenRAM macro; the region's top address bit is unconnected
  // The OpenRAM model prints every access unless VERBOSE is 0.
  defparam `OF_IMEM .VERBOSE     = 0;
  defparam `OF_DMEM .VERBOSE     = 0;
  defparam `OF_EXPRAM_L .VERBOSE = 0;
  defparam `OF_EXPRAM_H .VERBOSE = 0;
`endif
  // The data memory is one block (OF_DMEM) or two of 128 words (OF_DMEM_LO:
  // words 0-127, OF_DMEM_HI: 128-255, and no OF_DMEM; the memory wrapper's
  // OF_HARDEN_DMEM_128). OF_DMEM0 is the block that holds word 0.
`ifdef OF_DMEM_LO
`define OF_DMEM0 `OF_DMEM_LO
`else
`define OF_DMEM0 `OF_DMEM
`endif
  localparam integer IMG_BYTES = 1 << 14;
  reg [7:0]  of_image [0:IMG_BYTES-1];
  reg [31:0] of_word;
  integer k, of_last;
`ifdef OF_MEM_GATES
  // of_dep_<block>(word, data) and of_peek_<block>(word, data) for each block
  `include "openframe_mem_preload.vh"
  reg [31:0] of_rb;
  integer    of_bad_img;
`endif
  initial begin
    for (k = 0; k < IMG_BYTES; k = k + 1) of_image[k] = 8'hxx;
    $readmemh("image.hex", of_image);
    of_last = -1;
    for (k = 0; k < IMG_BYTES; k = k + 1) if (of_image[k] !== 8'hxx) of_last = k;
    for (k = 0; k < IMG_BYTES; k = k + 1) if (of_image[k] === 8'hxx) of_image[k] = 8'h00;
`ifdef OF_MEM_GATES
    // A value deposited into a latch stays only while the latch's write clock is
    // idle, and the blocks' clock gates start unknown. So wait until every
    // block's write enables are low and its clock has run, which is the case
    // during reset, long before the boot code hands over to this program.
    // (A memory that is flops has no pin to watch: OF_<name>_FLOPS, below.)
    wait (1'b1
`ifndef OF_IMEM_LO_FLOPS
          && (`OF_IMEM_LO .WE0 === 4'b0)
`endif
`ifndef OF_IMEM_HI_FLOPS
          && (`OF_IMEM_HI .WE0 === 4'b0)
`endif
`ifndef OF_DMEM_FLOPS
          && (`OF_DMEM0 .WE0 === 4'b0)
`endif
`ifdef OF_DMEM_HI
          && (`OF_DMEM_HI .WE0 === 4'b0)
`endif
`ifndef OF_EXPRAM_L_FLOPS
          && (`OF_EXPRAM_L .WE0 === 4'b0)
`endif
`ifndef OF_EXPRAM_H_FLOPS
          && (`OF_EXPRAM_H .WE0 === 4'b0)
`endif
          );
`ifndef OF_FF_PRELOAD
    repeat (8) @(posedge `OF_IMEM_LO .CLK);
    #1;
`endif
`endif
`ifdef OF_FF_PRELOAD
    repeat (16) @(posedge `OF_FF_CLK);
    #1;
`endif
    // the first word of the data memory: some value, or the boot ROM's skip word
`ifdef OF_BOOT_SKIP
    of_word = 32'h50494B53;
`else
    of_word = 32'h00000000;
`endif
`ifdef OF_DMEM_FLOPS
`ifdef OF_FF_CONTROL          // (a control, +define+OF_FF_CONTROL: one bit of the word goes in wrong;
    of_dep_OF_DMEM(0, of_word ^ 32'h00000001);      //  the read-back below and the ROM must both see it)
`else
    of_dep_OF_DMEM(0, of_word);
`endif
`elsif OF_MEM_GATES
`ifdef OF_DMEM_LO
    of_dep_OF_DMEM_LO(0, of_word);
`else
    of_dep_OF_DMEM(0, of_word);
`endif
`elsif OF_MEM_COMPILER
    `OF_DMEM .m.RAM[0] = of_word;
`elsif OF_MEM_DFFRAM
    `OF_DMEM0 .m.RAM[0] = of_word;
`else
    `OF_DMEM .mem[0] = of_word;
`endif
`ifdef OF_NO_IMEM_PRELOAD
    $display("[OPENFRAME] the instruction memory is not preloaded: the program has to come from the flash");
`ifdef OF_IMEM_VECTORS
    // (run_gl_sim.sh, where the ROM reads the memory's first two words before anything
    // wrote them and the lower half is flops in the netlist: the two words by the back door)
    if ($value$plusargs("OF_IMEM_VEC0=%h", of_vec)) of_dep_OF_IMEM_LO(0, of_vec);
    if ($value$plusargs("OF_IMEM_VEC1=%h", of_vec)) of_dep_OF_IMEM_LO(1, of_vec);
`endif
`else
    for (k = 0; k < IMEM_WORDS; k = k + 1) begin
      of_word = {of_image[4*k+3], of_image[4*k+2], of_image[4*k+1], of_image[4*k]};
`ifdef OF_MEM_COMPILER
      `OF_IMEM .m.RAM[k] = of_word;
`elsif OF_MEM_GATES
      if (k < 512) of_dep_OF_IMEM_LO(k, of_word); else of_dep_OF_IMEM_HI(k - 512, of_word);
`elsif OF_MEM_DFFRAM
      if (k < 512) begin
`ifdef OF_IMEM_LO_FLOPS
        of_dep_OF_IMEM_LO(k, of_word);
`else
        `OF_IMEM_LO .m.RAM[k] = of_word;
`endif
      end else begin
`ifdef OF_IMEM_HI_FLOPS
        of_dep_OF_IMEM_HI(k - 512, of_word);
`else
        `OF_IMEM_HI .m.RAM[k-512] = of_word;
`endif
      end
`else
      `OF_IMEM .mem[k] = of_word;
`endif
    end
    $display("[OPENFRAME] image.hex: %0d bytes loaded into the instruction memory (%0d available)", of_last + 1, 4 * IMEM_WORDS);
`ifdef OF_MEM_GATES
    #1;
    of_bad_img = 0;
    for (k = 0; k < IMEM_WORDS; k = k + 1) begin
      of_word = {of_image[4*k+3], of_image[4*k+2], of_image[4*k+1], of_image[4*k]};
      if (k < 512) of_peek_OF_IMEM_LO(k, of_rb); else of_peek_OF_IMEM_HI(k - 512, of_rb);
      if (of_rb !== of_word) of_bad_img = of_bad_img + 1;
    end
    if (of_bad_img == 0) $display("[OPENFRAME] the image is in the instruction memory's latches at %0t", $time);
    else $display("[OPENFRAME] ERROR: %0d words of the image did not stay in the instruction memory's latches", of_bad_img);
`endif
`endif
    if (of_last >= 4 * IMEM_WORDS)
      $display("[OPENFRAME] ERROR: the image is larger than the %0d byte instruction memory", 4 * IMEM_WORDS);
`ifdef OF_FF_PRELOAD
    // what went into flops by the back door: is it still there four clock cycles on?
    repeat (4) @(posedge `OF_FF_CLK);
    #1;
    of_ffbad = 0; of_ffn = 0;
`ifndef OF_NO_IMEM_PRELOAD
    for (k = 0; k < IMEM_WORDS; k = k + 1) begin
      of_word = {of_image[4*k+3], of_image[4*k+2], of_image[4*k+1], of_image[4*k]};
`ifdef OF_IMEM_LO_FLOPS
      if (k < 512) begin of_peek_OF_IMEM_LO(k, of_ffrb); of_ffn = of_ffn + 1; if (of_ffrb !== of_word) of_ffbad = of_ffbad + 1; end
`endif
`ifdef OF_IMEM_HI_FLOPS
      if (k >= 512) begin of_peek_OF_IMEM_HI(k - 512, of_ffrb); of_ffn = of_ffn + 1; if (of_ffrb !== of_word) of_ffbad = of_ffbad + 1; end
`endif
    end
`endif
`ifdef OF_DMEM_FLOPS
`ifdef OF_BOOT_SKIP
    of_word = 32'h50494B53;
`else
    of_word = 32'h00000000;
`endif
    of_peek_OF_DMEM(0, of_ffrb); of_ffn = of_ffn + 1; if (of_ffrb !== of_word) of_ffbad = of_ffbad + 1;
`endif
    if (of_ffbad == 0) $display("[OPENFRAME] %0d words put into flip-flop memories by the back door are in their flops at %0t", of_ffn, $time);
    else $display("[OPENFRAME] ERROR: %0d of %0d words put into flip-flop memories by the back door did not stay in their flops", of_ffbad, of_ffn);
`endif
`ifdef OF_ZERO_RAM
`ifdef OF_MEM_COMPILER
    for (k = 0; k < 512; k = k + 1) begin
      `OF_DMEM .m.RAM[k]     = 32'h0;
      `OF_EXPRAM_L .m.RAM[k] = 32'h0;
      `OF_EXPRAM_H .m.RAM[k] = 32'h0;
    end
`elsif OF_MEM_GATES
`ifdef OF_DMEM_LO
    for (k = 0; k < 128; k = k + 1) begin
      of_dep_OF_DMEM_LO(k, 32'h0);
`ifdef OF_DMEM_HI
      of_dep_OF_DMEM_HI(k, 32'h0);
`endif
    end
`else
    for (k = 0; k < 256; k = k + 1) of_dep_OF_DMEM(k, 32'h0);
`endif
    for (k = 0; k < `OF_EXPRAM_WORDS; k = k + 1) begin
      of_dep_OF_EXPRAM_L(k, 32'h0);
      of_dep_OF_EXPRAM_H(k, 32'h0);
    end
`elsif OF_MEM_DFFRAM
`ifdef OF_DMEM_LO
    for (k = 0; k < 128; k = k + 1) begin
      `OF_DMEM_LO .m.RAM[k] = 32'h0;
`ifdef OF_DMEM_HI
      `OF_DMEM_HI .m.RAM[k] = 32'h0;
`endif
`ifdef OF_DMEM_WIN
      `OF_DMEM_WIN .m.RAM[k] = 32'h0;      // (64 or 128 words: a write past its end does nothing)
`endif
    end
`else
    for (k = 0; k < 256; k = k + 1) begin
      `OF_DMEM .m.RAM[k] = 32'h0;
`ifdef OF_DMEM_WIN
      `OF_DMEM_WIN .m.RAM[k] = 32'h0;
`endif
    end
`endif
    for (k = 0; k < `OF_EXPRAM_WORDS; k = k + 1) begin
      `OF_EXPRAM_L .m.RAM[k] = 32'h0;
      `OF_EXPRAM_H .m.RAM[k] = 32'h0;
    end
`else
    for (k = 0; k < 2048; k = k + 1) begin
      `OF_DMEM .mem[k]     = 32'h0;
      `OF_EXPRAM_L .mem[k] = 32'h0;
      `OF_EXPRAM_H .mem[k] = 32'h0;
    end
`endif
`endif
  end

  // ------------------------------------------------- pad configuration check
  // kind: 0 = bidirectional (strong push-pull, input on), 1 = input only,
  //       2 = analog or unused (output off, input buffer off),
  //       3 = input with the pad's pull-down (weak drive of 0, input on),
  //       4 = input with the pad's pull-up (weak drive of 1, input on),
  //       5 = GPIO 0, 3, 8 and 39, and GPIO 5 while the mode strap is high: strong
  //           push-pull while the chip drives, the pull-up while it does not
  //           (drive mode 110, or 111 with the output value 1)
  function [0:0] of_cfg_ok (input integer n, input integer kind);
    reg [2:0] dm;
    begin
      dm = {gpio_dm2[n], gpio_dm1[n], gpio_dm0[n]};
      case (kind)
        0: of_cfg_ok = (dm === 3'b110) && (gpio_inp_dis[n] === 1'b0) && (gpio_analog_en[n] === 1'b0);
        1: of_cfg_ok = (dm === 3'b001) && (gpio_inp_dis[n] === 1'b0) && (gpio_oeb[n] === 1'b1)
                                       && (gpio_analog_en[n] === 1'b0);
        3: of_cfg_ok = (dm === 3'b111) && (gpio_inp_dis[n] === 1'b0) && (gpio_oeb[n] === 1'b0)
                                       && (gpio_out[n] === 1'b0) && (gpio_analog_en[n] === 1'b0);
        4: of_cfg_ok = (dm === 3'b111) && (gpio_inp_dis[n] === 1'b0) && (gpio_oeb[n] === 1'b0)
                                       && (gpio_out[n] === 1'b1) && (gpio_analog_en[n] === 1'b0);
        5: of_cfg_ok = ((dm === 3'b110) || ((dm === 3'b111) && (gpio_out[n] === 1'b1)))
                       && (gpio_inp_dis[n] === 1'b0) && (gpio_oeb[n] === 1'b0) && (gpio_analog_en[n] === 1'b0);
        default: of_cfg_ok = (dm === 3'b000) && (gpio_inp_dis[n] === 1'b1) && (gpio_oeb[n] === 1'b1)
                                             && (gpio_analog_en[n] === 1'b0);
      endcase
    end
  endfunction

  integer p, of_bad;
  initial begin
`ifdef OF_VCCD_LATE_NS
    wait (of_chk === 1'b1);          // the reset press's release (none: no check)
`else
    @(posedge NRST);
`endif
    // past the wrapper's reset hold (64 clocks) and nanosoc_chip_cfg's own (8)
    repeat (100) @(posedge CLK);
    #1;
    of_bad = 0;
    for (p = 0; p < 44; p = p + 1) begin : chk
      integer kind;
      if (p == 38)                                           kind = 1;
`ifdef OF_HARDEN_ADC2ND
      // the second sensing peripheral: its inputs, pads 22/23 and 10/11, and its
      // reference, pad 14, are analog; the programming strap is pad 35; the mode
      // strap is pad 33 (and HOSTIO4 data 3 pad 32, a bidirectional pad)
      else if ((p >= 18 && p <= 20) || p == 35)              kind = 3;
      else if (p == 10 || p == 11 || p == 22 || p == 23 || p == 14) kind = 2;
`else
      else if ((p >= 18 && p <= 20) || p == 14)              kind = 3;
`endif
      else if (p == `OF_STRAP_PAD)                           kind = 4;
      else if (p == 0 || p == 3 || p == 8 || p == 39)        kind = 5;
      else if (p == 5)                                       kind = (gpio_in[`OF_STRAP_PAD] === 1'b1) ? 5 : 0;
      else if ((p >= 15 && p <= 17) || p == 12 || p == 13 || p == 22) kind = 2;
      else                                                   kind = 0;
      if (!of_cfg_ok(p, kind)) begin
        of_bad = of_bad + 1;
        $display("[OPENFRAME] ERROR: pad %0d configuration: dm=%b%b%b inp_dis=%b oeb=%b analog_en=%b (expected kind %0d)",
                 p, gpio_dm2[p], gpio_dm1[p], gpio_dm0[p], gpio_inp_dis[p], gpio_oeb[p], gpio_analog_en[p], kind);
      end
    end
    if (of_bad == 0) $display("[OPENFRAME] pad configuration check PASSED for all 44 pads at %0t", $time);
    else             $display("[OPENFRAME] pad configuration check FAILED for %0d pads", of_bad);
  end

  // Every ADC converter its own input. The macros' behavioural model makes its
  // own input (a 5 kHz sine; it ignores vp/vn), so all four lanes would carry
  // the same code and a dead or swapped converter could not be told apart.
  // Each model gets its own frequency at time 1 ns (converter i: 5 kHz + i x
  // 700 Hz; a second sensing peripheral's two converters are i = 4 and 5), so
  // the lanes differ at nearly every sample; adc_lane_check.py
  // then checks every word the firmware prints against what each converter
  // converted. OF_ADC_LANES_SAME keeps the old, equal inputs. The paths are
  // run_gl_sim.sh's (openframe_gl_paths.vh).
`ifndef OF_ADC_LANES_SAME
`ifndef OF_AMS_CHIP
`ifdef OF_ADC_MODEL_0
  initial begin
    #1;
    `OF_ADC_MODEL_0.fin_hz = 5000.0;
`ifdef OF_ADC_MODEL_1
    `OF_ADC_MODEL_1.fin_hz = 5700.0;
`endif
`ifdef OF_ADC_MODEL_2
    `OF_ADC_MODEL_2.fin_hz = 6400.0;
`endif
`ifdef OF_ADC_MODEL_3
    `OF_ADC_MODEL_3.fin_hz = 7100.0;
`endif
`ifdef OF_ADC_MODEL_4
    // the second sensing peripheral's two converters
    `OF_ADC_MODEL_4.fin_hz = 7800.0;
    `OF_ADC_MODEL_5.fin_hz = 8500.0;
    $display("[OPENFRAME] the second peripheral's converters' inputs: 7.8 kHz and 8.5 kHz");
`endif
    $display("[OPENFRAME] ADC converters' inputs: 5 kHz + 700 Hz per converter (OF_ADC_LANES_SAME keeps them equal)");
  end
`endif
`endif
`endif

endmodule
