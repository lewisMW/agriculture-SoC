//-----------------------------------------------------------------------------
// NanoSoC top-level wrapper for the Digilent Zybo Z7-10 (xc7z010clg400-1),
// PL-only, debugged over JTAG
//
// The Zynq PS is not used. The block design (vivado_script/.../nanosoc_design.tcl)
// replaces it with a JTAG-to-AXI master on the same AXI bus, so the Vivado
// Hardware Manager reaches the NanoSoC debug link (axi_stream_io at 0x43C0_0000)
// over the board's USB-JTAG port.
//
// Clock : the 125 MHz PL clock (sysclk, K17) through an MMCM to 25 MHz.
//         The sensing RTC prescale and the firmware assume 25 MHz.
// Reset : held low until the MMCM locks, then for 2^16 clocks; BTN0 resets the
//         whole design (SoC, debug socket and JTAG-to-AXI master) while pressed.
// LEDs  : LD0 heartbeat (25 MHz / 2^24, about 1.5 Hz), LD1 out of reset,
//         LD2 MMCM locked, LD3 off.
//
// The block design's pmoda port (the optional external-debugger route on a Pmod
// header) is tied to the values the pynq_z2 pull resistors give an unconnected
// header: bit 7 = 1 selects the internal (non-RPi) debug path.
//-----------------------------------------------------------------------------
`timescale 1 ps / 1 ps

module nanosoc_design_wrapper (
  input  wire       sysclk,   // 125 MHz
  input  wire       btn0,     // active high
  output wire [3:0] led
);

  // 125 MHz -> 25 MHz: VCO = 125 * 8 = 1000 MHz, / 40 = 25 MHz
  wire clkfb, clkfb_buf, clk25_unbuf, clk25, locked;

  MMCME2_BASE #(
    .CLKIN1_PERIOD    (8.000),
    .DIVCLK_DIVIDE    (1),
    .CLKFBOUT_MULT_F  (8.000),
    .CLKOUT0_DIVIDE_F (40.000)
  ) u_mmcm (
    .CLKIN1   (sysclk),
    .CLKFBIN  (clkfb_buf),
    .CLKFBOUT (clkfb),
    .CLKFBOUTB(),
    .CLKOUT0  (clk25_unbuf),
    .CLKOUT0B (),
    .CLKOUT1  (), .CLKOUT1B (),
    .CLKOUT2  (), .CLKOUT2B (),
    .CLKOUT3  (), .CLKOUT3B (),
    .CLKOUT4  (),
    .CLKOUT5  (),
    .CLKOUT6  (),
    .LOCKED   (locked),
    .PWRDWN   (1'b0),
    .RST      (1'b0)
  );

  BUFG u_bufg_fb  (.I(clkfb),       .O(clkfb_buf));
  BUFG u_bufg_clk (.I(clk25_unbuf), .O(clk25));

  // Power-on / button reset, synchronous release
  reg [1:0]  btn_sync = 2'b00;
  reg [15:0] por_cnt  = 16'd0;
  reg        resetn   = 1'b0;

  always @(posedge clk25)
    btn_sync <= {btn_sync[0], btn0};

  always @(posedge clk25 or negedge locked) begin
    if (!locked) begin
      por_cnt <= 16'd0;
      resetn  <= 1'b0;
    end else if (btn_sync[1]) begin
      por_cnt <= 16'd0;
      resetn  <= 1'b0;
    end else if (por_cnt != 16'hFFFF) begin
      por_cnt <= por_cnt + 16'd1;
    end else begin
      resetn  <= 1'b1;
    end
  end

  reg [23:0] beat = 24'd0;
  always @(posedge clk25)
    beat <= beat + 24'd1;

  assign led = {1'b0, locked, resetn, beat[23]};

  wire [7:0] pmoda_tri_o;   // unused: no Pmod header on this target
  wire [7:0] pmoda_tri_z;   // unused

  nanosoc_design nanosoc_design_i
       (.clk_25     (clk25),
        .resetn     (resetn),
        .pmoda_tri_i(8'b1111_1100),
        .pmoda_tri_o(pmoda_tri_o),
        .pmoda_tri_z(pmoda_tri_z)
        );

endmodule
