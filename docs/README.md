# Tiny SoC on Nangate45

**1 GHz after routing** · 753.655 × 753.655 µm · 26,111 clocked registers

[SoC architecture](#soc-architecture) · [CPU pipeline](#cpu-pipeline) · [UVM-style verification](#uvm-style-verification)

[![Full KLayout view of the routed Tiny SoC, with teal signal routing and copper power straps](nangate45/die.png)](nangate45/die.png)

The full block includes the dual-issue RV32E core, 2 KiB of instruction memory, 1 KiB of data memory, serial boot and programmable I/O. KLayout rendered the metal layers directly from `tiny_soc_nangate45.gds`. Click the image for the 3000 × 3000 capture.

## What recovered 118.6 ps

Timing-driven placement and a second round of sizing and buffering after global routing kept the balanced read logic and the same pipeline. OpenROAD used extracted parasitics at the Nangate45 typical corner, 1.10 V and 25 °C, with a 1 ns clock and 50 ps setup uncertainty.

| Full SoC configuration | Worst setup | Worst hold |
|---|---:|---:|
| Balanced reads | −94.5 ps | +54.0 ps |
| Address predecode | −81.7 ps | +40.3 ps |
| **Balanced reads with timing-driven placement and repair** | **+24.1 ps** | **+57.6 ps** |

## Where the margin is smallest

![Placed cells along the worst setup path, from lower left to upper right](nangate45/path.png)

The **mint** launch register `_216054_` drives a path through **22 amber cells** to the **pink** capture register `_216179_`. The highlights mark cell footprints from the routed DEF. The blue background shows surrounding routing. The [setup report](nangate45/setup.rpt) gives 1.3120 ns arrival and 1.3361 ns required time. The [hold report](nangate45/hold.rpt) covers the separate worst hold path.

![Lower metal and via detail around the capture register](nangate45/detail.png)

This 36 × 18 µm window is centered on the capture register. It shows M1–M5 and their connecting vias with the timing highlights removed. Colors distinguish layers. Both layout views are digital design data captured before fabrication.

## Verification boundary

The [run evidence](nangate45/evidence.txt) includes the GDSII SHA-256, clock coverage, power connectivity and routing checks. Setup TNS was zero. OpenROAD reported zero detailed routing violations. The independent flat FreePDK45 check found **five Metal 5 antenna markers**. Nangate45 is a research library and this single-corner result does not establish silicon signoff.

Open the original layout from the project root with `klayout build/gds/tiny_soc_nangate45.gds`. The [physical flow](../physical/nangate45/flow.tcl) and [clock constraints](../physical/nangate45/constraints.sdc) describe the run.

## SoC architecture

[![Serial loader, banked instruction memory, dual-issue core, data RAM and programmable I/O](diagrams/soc.png)](diagrams/soc.png)

[Edit in draw.io](diagrams/soc.drawio) · [Top-level RTL](../src/tiny_soc.sv)

## CPU pipeline

[![Five stages with separate ADDI execution, load stalls, branch recovery and register forwarding](diagrams/cpu.png)](diagrams/cpu.png)

[Edit in draw.io](diagrams/cpu.drawio) · [Core RTL](../src/core.sv)

## UVM-style verification

[![CPU and SoC testbench paths with shared coverage, a C++ reference model and protocol checks](diagrams/uvm.png)](diagrams/uvm.png)

[Edit in draw.io](diagrams/uvm.drawio) · [Verification guide](../dv/README.md) · [Environment](../dv/uvm/env/tiny_env.sv)
