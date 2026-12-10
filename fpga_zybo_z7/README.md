# Running the agriculture SoC on the Zybo Z7-10 over JTAG

This kit puts the NanoSoC with the sensing peripherals (Cortex-M0, plus the
ADC/FIFO/FSM/RTC wrappers in `accelerator_subsystem.v`) onto a **Digilent Zybo Z7-10**
(`xc7z010clg400-1`), and runs the firmware tests on it from a Windows PC.

It builds one of two configurations (`FPGA_CFG`, section "Configurations"): by
default the taped-out one, with both sensing peripherals.

It uses the NanoSoC FPGA flow (`make build_fpga`) with a new board target,
`FPGA=zybo_z7_10`. The NanoSoC's PYNQ targets reach the SoC from software on the
Zynq's ARM cores. This target **uses only the FPGA fabric (PL)**:
- The Zynq PS is not used, so there is no Linux and no SD card.
- A Xilinx **JTAG-to-AXI master** takes the PS's place on the same AXI bus, at the same addresses.
- Vivado's Hardware Manager drives the NanoSoC debug link over the board's USB-JTAG cable.
- That one USB cable also powers the board.

```
WSL (build)                                   Windows: Vivado Hardware Manager (run)
-----------                                   ----------------------------------------
host/build_zybo_z7.sh  -> nanosoc_design.bit  jtag/nanosoc_jtag.tcl
host/build_firmware.sh -> firmware/*.bin        program the PL  ──USB-JTAG──►  Zybo Z7-10
                                                JTAG-to-AXI ─► debug link (0x43C0_0000)
                                                  ─► ADP ─► M0 bus: sensing regs, SRAM, stdout
```

## Files

| File | Runs on | Purpose |
|---|---|---|
| `host/build_zybo_z7.sh` | WSL | Checks the environment, then runs `make build_fpga FPGA=zybo_z7_10 ACCELERATOR=yes` (Windows or Linux Vivado) |
| `host/build_firmware.sh` | WSL | Builds the firmware tests with this board's clock constants |
| `jtag/nanosoc_jtag.tcl` | Vivado (Windows) | JTAG driver. It programs the PL, reads and writes the sensing registers with no firmware, and uploads and runs tests. |

The flow-side pieces are:
- the board target `nanosoc/nanosoc_tech/fpga/targets/zybo_z7_10/`;
- `nanosoc/nanosoc_tech/flows/vivado_windows.sh`, which runs Windows Vivado from WSL.

## Configurations

`FPGA_CFG` chooses what the bitstream holds. The firmware must be built with the same value: `build_firmware.sh` takes the same variable and writes it into `firmware/FPGA_CFG`.

| `FPGA_CFG` | Sensing logic | Proven |
|---|---|---|
| `tapeout` (default) | As taped out: the first peripheral with four converters, the second peripheral (two converters, `0x6000_1000`) with its own FIFO, RTC and interrupt, and the flash read block at `0x7000_0000`. | In simulation: the 21 tests of the board suite and the chip's `of_adc2nd_test`, on this build's design files (section "Check in simulation"). Not yet on a board. |
| `first` | The first peripheral alone with one converter, no flash read block. | On a board: 20 of 20 firmware tests on the design of 5 December (the target's first hardware run). In simulation on today's design: 21 of 21. |

On the chip the OpenFrame wrapper sets these choices with `defparam`. That wrapper is not in an FPGA build, so `FPGA_CFG=tapeout` sets a define, `FPGA_TAPEOUT_CFG`, which makes them the defaults in `accelerator_subsystem.v` (`fpga/makefile.targets`).

What an FPGA build is **not**, in either configuration:
- **The converters** are digital stand-ins (below): nothing analog is tested.
- **The memories** are block RAMs of 16 kbyte each, not the chip's 4 + 1 + 2 + 2 kbyte blocks.
- **The boot ROM** is the NanoSoC boot loader, not the chip's (`ASIC_ours/openframe/sw/bootrom`), which reads the board's flash through port pins.
- **No flash** is connected: the flash read block's data input is 0, so its region reads as an absent flash does.
- **The pads, the pad ring's wiring and the scan chains** are not in the build; the host link is the debug socket over JTAG, not FT1248 or the UART.

## What is specific to this target

- **Clock:** the board's 125 MHz PL clock (pin K17) goes through an MMCM in
  `nanosoc_design_wrapper.v`, which outputs **25 MHz**.
  - The build sets the `SENSING_HCLK_25MHZ` define (from `fpga/makefile.targets`), so `rtc_prescale` (`0x22C`) resets to **12,500,000** and the RTC ticks at 1 Hz.
  - `host/build_firmware.sh` builds the tests to expect that reset value.
  - Simulations never set the define and keep 5,000,000.
- **Reset:** the design is held in reset until the MMCM locks, then for 2.6 ms. **BTN0** resets the whole design while it is pressed. Reprogramming the bitstream also resets it.
- **LEDs:**

  | LED | Meaning |
  |---|---|
  | LD0 | Heartbeat, about 1.5 Hz |
  | LD1 | Out of reset |
  | LD2 | MMCM locked |
  | LD3 | Off |
- **ADC:** an FPGA has no analog front end, so FPGA builds replace the SAR ADC with a digital stand-in (`agriculture_soc_main/ADC/fpga/sar_adc_fpga.v`, listed in `nanosoc/flist/project/accelerator_FPGA.flist`).
  - It has the same handshake as the real converter, but the samples are pseudo-random (an LFSR), not measured.
  - Conversions take as long as on the real converter: `adc_clkdiv` and `adc_samplediv` set the time, and a conversion that ends with the enable still high is followed straight away by another, as in `sarlogic`.
  - A calibration returns `0x00` and does no trim search.
  - Simulation, AMS and ASIC synthesis still use the real converter (`accelerator.flist`).
  - Several converters in one peripheral (`FPGA_CFG=tapeout`: four) share one engine, as the real ones run in step; each has its own lane in the sample word, its own enable, reset and trim registers.
  - The second peripheral's converter block is the same stand-in under its module name (`ADC/fpga/sar_adc_2nd_fpga.v`) with another LFSR seed. The control bits of its improved macros (zero, lift) are stored and read back but change nothing: those are analog functions.
- **Address map seen from JTAG:** the same as the pynq_z2 target.
  - ADP debug link: `0x43C0_0000`
  - second stream: `0x43C1_0000`
  - GPIO: `0x4120_0000` and `0x4121_0000`
- **Size:** the xc7z010 has 17,600 LUTs and 60 block RAMs.
  - The SoC memories use about 20 block RAMs.
  - The first hardware run (`FPGA_CFG=first`) used 9,370 LUTs (53 %) and 19 block RAMs, with a worst set-up slack of +18.0 ns. `FPGA_CFG=tapeout` adds the second peripheral, three more converter lanes and the flash read block; its fit has not been measured yet.
  - The DMA controllers are off in `nanosoc.config`.
  - `build_zybo_z7.sh` prints LUT and block-RAM use and the timing summary when it finishes.
- **Speed of the link:** every byte to the SoC takes JTAG transactions, so uploading an 11 KB test takes roughly one to a few minutes. This is unmeasured.
  - Each upload is read back and checked.
  - `set nj::TX_CHECK_EVERY 16` skips most of the per-byte "TX full" checks and roughly halves the time.
- **The UART pin:** the firmware's `CLKFREQ` (`uart_stdout.c`) only sets the baud rate of the M0's physical UART2 pin, which is not routed out. Firmware stdout reaches the PC through the debug link's stream, which does not depend on `CLKFREQ`.

## 1. Board setup

- **Power from USB:** set the power-select jumper **JP6 to USB** and connect the **PROG/UART** micro-USB port to the PC. Use a USB 3 port or a powered hub.
- **Boot mode:** set **JP5 to JTAG**. The ARM cores then stay idle in their boot ROM and draw little power.
- Windows needs the Digilent USB-JTAG driver. The Vivado installer can install the cable drivers.
- To check the connection, open Vivado → Open Hardware Manager → Open Target → Auto Connect. The chain should show `xc7z010_1` and `arm_dap_0`.

## 2. Build (in WSL)

The checkout, the ARM IP library and the build directory must all be on Windows
drives (`/mnt/<d>/...`) so that Windows Vivado can reach them.

- Put the build directory on the external drive, with a short path. Vivado on Windows fails on paths longer than 260 characters.
- WSL's Windows interop must be on. It is by default, and the build calls `vivado.bat` through `cmd.exe`.

```
export VIVADO_WIN=/mnt/d/Vivado/2026.1/Vivado/bin/vivado.bat
export IMPLEMENTATION_DIR=/mnt/d/nsimp
export FPGA_CFG=tapeout                 # the default; "first" for the first peripheral alone
fpga_zybo_z7/host/build_zybo_z7.sh      # -> /mnt/d/nsimp/output/zybo_z7_10/nanosoc_design.bit
fpga_zybo_z7/host/build_firmware.sh     # -> /mnt/d/nsimp/output/zybo_z7_10/firmware/*.bin
```

With no test names `build_firmware.sh` builds the tests of `testcodes/software_list.txt` (and `of_adc2nd_test` with `FPGA_CFG=tapeout`). The board suite also has three tests that are not in that list; to build all 22:

```
fpga_zybo_z7/host/build_firmware.sh $(cat nanosoc/system/testcodes/software_list.txt) \
    pslverr_test fault_recovery_test sensing_driver_test of_adc2nd_test
```

A bitstream and firmware of different configurations do not go together: `sensing_regmap_test` and `of_adc2nd_test` fail on the other one.

- Vivado runs 2 parallel jobs by default (`VIVADO_JOBS=N` to change it).
- A full build takes about 30–90 minutes.
- `build_firmware.sh` needs `arm-none-eabi-gcc` with newlib (the toolchain socsim uses), and it builds in a copy of the testcodes folder.

**Newer Vivado:** the block-design script was written for Vivado 2021.1. It creates each Xilinx IP at whatever version the running Vivado has, but a newer IP version can rename a configuration parameter. If the build stops in the block design, the first error in `vivado.log` names the IP and the parameter.

## 3. Run (in Windows)

There are two ways to run the driver.

**Interactive:** open Vivado, then Window → Tcl Console:

```
cd D:/nsimp/output/zybo_z7_10
source C:/<path to checkout>/fpga_zybo_z7/jtag/nanosoc_jtag.tcl
nj::connect nanosoc_design.bit      ;# program the PL (omit the file to reuse what is loaded)
nj::status                          ;# sensing status register, no firmware needed
nj::prescale                        ;# expect 12500000
nj::rtc_time                        ;# RTC vs the PC clock over 10 s: expect "RTC rate OK"
nj::trigger; nj::drain              ;# one manual ADC sample, then read it out
nj::run_test firmware/sensing_regmap_test.bin
nj::run_suite firmware                                  ;# every .bin in the folder, then a PASS/FAIL table
nj::run_suite firmware {pslverr_test sensing_reset_test} ;# just these, in this order
```

`nj::run_suite` saves each test's output to `firmware/logs/<test>.log` and the table to `firmware/logs/suite_<date>_<time>.txt`. If one test fails or errors, the suite carries on with the next one. Pass a bitstream as the third argument to reprogram the PL before every test. Running `set nj::TX_CHECK_EVERY 16` first roughly halves upload time. Each upload is read back and checked either way.

**Batch:** one command per run, from a Windows Command Prompt. The exit code is 0 for PASSED, 2 for FAILED and 3 when the test gives no verdict:

```
D:\Vivado\2026.1\Vivado\bin\vivado.bat -mode batch -nojournal -nolog ^
  -source C:\<path to checkout>\fpga_zybo_z7\jtag\nanosoc_jtag.tcl ^
  -tclargs -bit D:/nsimp/output/zybo_z7_10/nanosoc_design.bit run D:/nsimp/output/zybo_z7_10/firmware/sensing_regmap_test.bin
```

The available commands are:
- `run <image> [timeout_s] [idle_s]`
- `suite <dir> [test ...]` (exit code 0 if every test passed, 2 otherwise)
- `status`
- `time`
- `trigger`
- `drain`
- `peek <off>`
- `poke <off> <val>`
- `prescale [val]`

`-bit` reprograms the PL first, so the test starts from a freshly reset SoC.

How a test is started: before the upload, `nj::park` resets the SoC with the CPU pointed at a small wait loop in the last 64 bytes of IMEM, so the previous image is no longer running while the new one is written over it. Images must therefore be under 16,320 bytes. Autonomous polling is paused while the CPU is parked, so the FIFO cannot fill during a long upload and leave the sample-dropped flag set. After the upload, `nj::release_core` turns polling back on, empties the FIFO, clears `RESETINFO` and writes the loop's mailbox. The CPU then jumps to the new image without another reset, so each test sees a clean boot. `nj::rerun` starts the image already in IMEM with a plain reset instead, so `RESETINFO` bit 0 is set when the image boots.

Notes:
- Only one program can use the JTAG cable at a time. Close the Hardware Manager in the Vivado GUI before a batch run.
- Tests that wait for real RTC alarms need a larger `idle_s`.

**Suggested bring-up order:**
1. Program the PL and check the LEDs (LD2, then LD1, then LD0 blinking).
2. `nj::status`
3. `nj::prescale`
4. `nj::rtc_time`
5. `nj::trigger` and `nj::drain`
6. The firmware tests, starting with `sensing_regmap_test`.

## Debugging

| Symptom | Check |
|---|---|
| `no xc7z010 on the JTAG chain` | USB cable on PROG/UART, board switched on, cable driver installed; Hardware Manager → Auto Connect |
| `no JTAG-to-AXI master found` | The PL is not programmed with this bitstream: `nj::connect nanosoc_design.bit` |
| LD2 off | No 125 MHz clock reaching the MMCM: check the sysclk pin (K17) against Digilent's `Zybo-Z7-Master.xdc` |
| LD2 on, LD1 off | BTN0 held or stuck; check its pin (K18) |
| `ADP TX stuck full` | SoC in reset (LD1), or the bitstream is not the one built from this target |
| `upload check failed` | Bytes were dropped: `set nj::TX_CHECK_EVERY 1` and retry |
| RTC time does not move | `nj::prescale` (expect 12500000); LD0 blinking shows the 25 MHz clock is alive |
| RTC runs about 2.5× fast | The bitstream was built without `SENSING_HCLK_25MHZ` (prescale reads 5000000): rebuild with `FPGA=zybo_z7_10` |
| `sensing_regmap_test` / `clock_ctrl_test` fail on the prescale reset value | Firmware built for simulation instead of with `host/build_firmware.sh` |
| Build fails in `vivado_windows.sh` | The message names the path that is not on a Windows drive, or the missing `cmd.exe` |

## Check in simulation

The design files of an FPGA build can be run in the simulation bench before the build (`nanosoc/flist/project/top_FPGA_sim.flist`: `top.flist` with the FPGA build's system list). The board's wrapper, the block design and the debug socket are not in it; the bench drives the SoC at its pads. From `nanosoc/`, with the environment set (`source set_env.sh` twice):

```
make -C $SOCLABS_NANOSOC_TECH_DIR run_xr ACCELERATOR=yes TOOL_CHAIN=gcc XRUN_EXTRA_SRC=-exit \
    TBENCH_VC=$SOCLABS_PROJECT_DIR/flist/project/top_FPGA_sim.flist \
    EXTRA_DEFINES=+define+FPGA_TAPEOUT_CFG \
    USER_DEFINE="-DCORTEX_M0 -DSENSING_ADC_STANDIN -DSENSING_ADC_INSTANCES=4u -DSENSING_HAS_2ND" \
    TESTNAME=sensing_regmap_test SIM_DIR=$SOCLABS_PROJECT_DIR/simulate/sim/sensing_regmap_test
```

Leave out `EXTRA_DEFINES` and the last two `-D` for `FPGA_CFG=first`. For `of_adc2nd_test` add `PROJ_SW_DIR=<checkout>/ASIC_ours/openframe/sw/testcodes`.

## What has been tried on hardware

- `FPGA_CFG=first`, on the design of 5 December, with Vivado 2026.1 on Windows: the block design, the fit, the Windows path conversion, the JTAG-to-AXI driver and the pin assignments all worked, and 20 of 20 firmware tests passed on the board.
- `FPGA_CFG=tapeout` has not been built or run on a board yet. It changes no file of the board target (wrapper, block design, pin map, driver): only the sensing logic inside the SoC grows.
