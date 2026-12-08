//Verilog HDL for "SoC_AFE", "sarlogic" "functional"

`timescale 1ns/10ps

module sarlogic (
	input clk,
	input rstn,
	input en,
	input comp,
	input cal,
	// Synchronous reset, active high: on a rising edge of clk with srst high
	// everything goes to its reset value, as with rstn (the calibration trim
	// too). For the firmware's reset of one ADC instance (sar_adc inst_rst);
	// rstn stays the system's asynchronous reset. Tie low if unused.
	input srst,
	output valid,
	output [7:0] result,
	output sample,
	output [7:0] ctlp,
	output [7:0] ctln,
	output [4:0] trima,
	output [4:0] trimb,
	output clkc,
	// Where a conversion can start, for the barrier between several ADC
	// instances in sar_adc (agriculture_soc_main/ADC/extra_adc_instances.md).
	// en is read only in these two states.
	output in_wait,   // in sWait: idle, valid and result held
	output in_done);  // in sDone: the edge leaving it raises valid, and starts
	                  // the next conversion if en is high (back-to-back)

	reg calibrate;
	reg [2:0] state;
	reg [7:0] mask;
	reg [4:0] trim_mask;
	reg [4:0] trim_val;
	reg co_clk;
	reg en_co_clk;
	reg [3:0] cal_count;
	reg [3:0] cal_itt;
	reg res_valid;
	reg [7:0] dig_result;
	reg [7:0] result_q; // holds last result until next conversion is done

	parameter sInit = 0, sWait=1, sSample=2, sConv=3, sDone=4, sCal=5;

	// Setup for a new conversion, shared by sWait and sDone (back-to-back)
	task start_conv;
		begin
			dig_result <= 0;
			cal_itt <= 0;
			cal_count <= 7;
			state <= sSample;
			calibrate <= cal; // 1 -> sCal after sSample, otherwise sConv
			mask <= 8'b10000000; // mask for ctl buses
			en_co_clk <= 1; // enabling clkn
		end
	endtask

	initial begin
        state <= sInit;
        mask <= 0;
        trim_mask <= 0;
        dig_result <= 0;
        result_q <= 0;
        co_clk <= 0;
        en_co_clk <= 0;
        cal_itt <= 0;
        cal_count <= 7;
        trim_val <= 0;
        calibrate <= 0;
        res_valid <= 0;
    end

	// Comparator clock: the low half of clk, gated. A continuous assignment,
	// so that it also follows en_co_clk when rstn clears it between clock edges
	// (an always @(clk) block does not, and synthesis builds this gate anyway).
	// en_co_clk changes just after clk rises, while ~clk is low: no glitch.
	assign clkc = (~clk & en_co_clk);

	// Reset values, shared by the asynchronous rstn and the synchronous srst
	task reset_regs;
		begin
			state <= sInit;
			mask <= 0;
			trim_mask <= 0;
			dig_result <= 0;
			result_q <= 0;
			co_clk <= 0;
			en_co_clk <= 0;
			cal_itt <= 0;
			cal_count <= 7;
			trim_val <= 0;
			calibrate <= 0;
			res_valid <= 0;
		end
	endtask

	// The system reset must be asynchronous. In sar_adc, clk is sar_clk, which
	// comes from a divider that rstn holds still, so no clock edge arrives while
	// rstn is low and a synchronous reset would never take effect. srst is
	// different: the divider runs while it is high, so it acts at the next edge.
	always @(posedge clk or negedge rstn) begin
		if (!rstn) begin
			reset_regs;
		end else if (srst) begin
			reset_regs;
		end else begin
			case (state)
				// Initial state of fsm.
				sInit : begin
					trim_val <= 5'b10000; 
					state <= sWait;
				end

				// Waiting for trigger at en input.
				sWait : begin
					if(en) begin
						start_conv;
						res_valid <= 0;
					end
					else state <= sWait;
				end

				// Sampling signal from input. clk should be 100kHz
				sSample : begin
					res_valid <= 0; // valid is a 1-cycle pulse in back-to-back mode
					if (calibrate) begin
						state <= sCal; 
						trim_val <= 5'b00000; // resetting
						trim_mask <= 5'b10000; // resetting
					end else begin
						state <= sConv;
					end
				end

				// Conversion stage. 
				// dig_result bus changes depending on comp input
				sConv : begin
					if (comp) dig_result <= dig_result | mask;
					mask <= mask >> 1;
					if (mask[0]) begin
						state <= sDone;
						en_co_clk <= 0;
					end
					if (mask == 0) reset_regs; // no bit left (a corrupted state): back to sInit, as srst
				end

				// Calibrate comparator adding a voltage offset
				// depending on trm value
				sCal : begin
					if(cal_itt == 7) begin // after 7 iterations
						// Keep the trial bit when comp was 1 in most of the 7 samples
						// (cal_count ends below 7). comp = 1 means the vinp side still
						// wins; raising trima (trimb is its complement) lowers that side
						// in the sar_afe comparator, so the bit is still needed.
						if (cal_count < 7) begin
							trim_val <= trim_val | trim_mask;
						end
						trim_mask <= trim_mask >> 1;
						if (trim_mask[0]) begin // finish calibrating
							state <= sDone; 
							en_co_clk <= 0;
							calibrate <= 0;
						end else begin
							cal_itt <= 0;
							state <= sCal;
						end
						cal_count <= 7;
					end else begin
						if (comp) begin
							cal_count <= cal_count - 1; // vinp side won: a vote to keep the bit
						end else begin
							cal_count <= cal_count + 1; // vinn side won: a vote to drop it
						end
						cal_itt <= cal_itt + 1; // adding iterations
					end
					if (trim_mask == 0) reset_regs; // no trim bit left (a corrupted state): back to sInit, as srst
				end

				// Finished either calibrating or converting
				// result can be read while valid is high.
				// If en is still high, start the next conversion right away
				// (10 cycles per conversion instead of 11 through sWait).
				sDone : begin
					result_q <= dig_result;
					res_valid <= 1;
					if (en) start_conv;
					else state <= sWait;
				end

				// State values 6 and 7 are no state (a corrupted state): back to sInit, as srst
				default : reset_regs;
			endcase
		end
	end

	assign result = result_q;
	assign trima = (trim_val | trim_mask); // adding an extra 1 in n-1 after each itt.
	assign trimb = ~(trim_val | trim_mask); // complement of trim
	assign sample = (state==sSample) || (state==sCal); // sample trigger (remain on during cal)
	assign in_wait = (state == sWait);
	assign in_done = (state == sDone);
	assign valid = (1 && res_valid); // result is valid and ready to be read
	assign ctlp = dig_result | mask; // ctl signals for non inverter dac. extra 1 in n-1
	assign ctln = ~(dig_result | mask); // ctl signals for inverter dac
endmodule
