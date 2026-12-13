# Tiny SoC

A five-stage RV32E processor in SystemVerilog for learning how a CPU can issue two instructions per cycle with just two register read ports.

The [SoC](src/tiny_soc.sv) loads programs over serial into 2 KiB of instruction memory. It has 1 KiB of data RAM and four programmable pins. Try [UART](sim/soc/uart.S), [SPI](sim/soc/spi.S) or [PWM](sim/soc/pwm.S). PWM keeps running after the CPU halts.

![Serial boot, instruction banks, CPU, RAM and programmable I/O](docs/diagrams/soc.png)

## How dual issue works

The [first lane](src/execute_stage.sv) handles general instructions. The second handles ADDI. For a dependent pair, [decode](src/decode_stage.sv) adds the offsets so both lanes can start from the same register.

```asm
addi x3, x2,  2    # x3 = x2 + 2
addi x4, x3, -4    # x4 = x2 - 2
```

![CPU pipeline with pairing, forwarding and offset folding](docs/diagrams/cpu.png)

## Performance

Run `make test` with Verilator, Make and a C++ compiler. Compare instructions per cycle (IPC) on the [same programs](sim/test.cpp).

| Workload | Scalar | Dual | Dual + folding |
|---|---:|---:|---:|
| ADDI chain | 0.856 | 0.998 | 1.197 |
| Compute | 0.908 | 1.248 | 1.248 |
| Memory and branches | 0.657 | 0.776 | 0.776 |
| Random | 0.779 | 0.790 | 0.790 |

Folding saved **512 cycles** on the ADDI chain, one per loop iteration. It saved two on the random program.

## Verification

[`make dv`](dv/README.md) runs differential tests, UVM-style simulations, assertions and formal checks.

![CPU and SoC testbenches with shared coverage and an RV32E reference model](docs/diagrams/uvm.png)

## Physical design

The [archived Nangate45 layout](docs/README.md) met **1 GHz after routing** at the typical corner. Setup slack was +24.1 ps and hold slack was +57.6 ps. Five antenna markers remain. Nangate45 is a research library.

[![Full routed GDSII layout, 753.655 µm square](docs/nangate45/die.png)](docs/nangate45/die.png)

| [Critical path cells](docs/nangate45/setup.rpt) | Metal layers and vias |
|:---:|:---:|
| [![Launch, logic and capture cells](docs/nangate45/path.png)](docs/nangate45/path.png) | [![Routing around the capture register](docs/nangate45/detail.png)](docs/nangate45/detail.png) |
