# 5-Stage RV32IM Processor with Dynamic Branch Prediction

A pipelined RISC-V processor core in Verilog, simulated and implemented in Vivado.

**Full project report:** [PDF](docs/RV32IM_Report.pdf) | [Word](docs/RV32IM_Report.docx)

![Block diagram](results/block_diagram.png)

## Features
- Five stages: IF, ID, EX, MEM, WB
- Data forwarding and load-use stall
- Multiply/divide unit with a 32-iteration divider
- 64-entry branch target buffer with 2-bit saturating counters
- Predictor can be switched off with the parameter `BP`

## Results
Artix-7 xc7a35t, 10 ns clock, out-of-context (core only).

| Metric | Baseline | Final |
|---|---|---|
| WNS (ns) | -0.229 | -0.017 |
| Estimated Fmax (MHz) | 97.8 | 99.8 |
| LUT / FF / DSP | 1481 / 541 / 4 | 1768 / 607 / 4 |
| Estimated power (W) | 0.098 | 0.103 |

The final version adds the branch predictor and a flush timing fix.

### Branch prediction (sum of 1 to 100 loop, 304 instructions)
| | Without | With |
|---|---|---|
| Cycles | 505 | 311 |
| CPI | 1.66 | 1.02 |

![Predictor result](results/predictor_result.png)

## Verification
All 59 directed instruction checks passed: arithmetic, logic, M extension, loads, stores, branches and jumps.

![Instruction tests](results/isa_tests.png)

The basic test (`tb_core`) passed in 50 cycles on the first version of the core.

![Basic test](results/basic_test.png)

### Waveforms
Basic test (first version of the core)

![Basic waveform](results/waveform_basic.png)

Instruction test

![Instruction test waveform](results/waveform_isa.png)

## Implementation
### Timing
![Baseline](results/timing_baseline.png)
![Final](results/timing_final.png)

### Utilization and power
![Utilization](results/utilization.png)
![Power](results/power.png)

First version of the core, for comparison

![First utilization](results/utilization_first.png)

### Early critical path (first version, unconstrained run)
![Critical path](results/critical_path_first.png)

### Schematic and placement
![Schematic](results/schematic.png)
![Floorplan](results/floorplan.png)

## Repository layout
    rtl/          design sources
    tb/           testbenches
    constraints/  clock constraint
    results/      screenshots and block diagram
    docs/         project report

## How to run
1. Create a Vivado project for `xc7a35tcpg236-1`.
2. Add `rtl/` as design sources and `tb/` as simulation sources.
3. Set `tb_isa`, `tb_loop` or `tb_core` as the simulation top.
4. Run behavioral simulation, then **Run All**.

For timing, add the constraint file, set `rv32im_core` as top, use `-mode out_of_context` for synthesis and the `Performance_ExplorePostRoutePhysOpt` implementation strategy.

## Limitations
- No CSRs, traps or misaligned access; FENCE and ECALL act as no-operations
- Misses 100 MHz by 0.017 ns
- Official riscv-tests not run
- Not tested on FPGA hardware
