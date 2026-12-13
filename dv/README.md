# Tiny SoC verification

Run these targets from the project root.

| Command | Scope |
|---|---|
| `make -j3 dv-fast` | CPU and SoC RTL tests, CPU assertions, C++ differential checks and three-mode trace comparison |
| `make -j3 dv` | Fast checks plus both SystemVerilog benches, priority functional bins and all nine formal tasks |
| `make dv-report` | Summarize saved outputs in `build/dv/report.md` without running tests |

Use the full target before accepting changes. It checks the report after all suites finish. A saved report may be from an earlier run if a build fails. The simulation targets use Verilator, a C++ compiler and RISC-V bare-metal GCC and objcopy. Formal uses SymbiYosys, Yosys, Bitwuzla and ABC.

## Testbench organization

The benches use a local [UVM-style class library](uvm/env/tiny_uvm_pkg.sv). Tests run sequences and call the drivers directly. There is no separate sequencer or dependency on Accellera UVM.

| Role | CPU | SoC |
|---|---|---|
| Simulation top | [tb_cpu](uvm/tb_cpu.sv) | [tb_soc](uvm/tb_soc.sv) |
| Interface | [cpu_if](uvm/agents/cpu_if.sv) | [soc_if](uvm/agents/soc_if.sv) |
| Agent, driver and monitor | [cpu_agent](uvm/agents/cpu_agent.sv) | [soc_agent](uvm/agents/soc_agent.sv) |
| Stimulus | [CPU sequences](uvm/sequences/cpu_sequences.sv) | [Firmware and pin checks](uvm/sequences/soc_sequences.sv) |
| Scoreboard | [Retirement comparison](uvm/scoreboard/cpu_scoreboard.sv) | [Protocol checks](uvm/scoreboard/soc_scoreboard.sv) |

Both tops share [tests](uvm/tests/tiny_tests.sv), an [environment](uvm/env/tiny_env.sv) and [coverage](uvm/coverage/tiny_coverage.sv). The C++ runner and CPU scoreboard share the same [RV32E model](differential/rv32e_model.cpp). Cross-mode agreement tests consistency across configurations. A reference-model error can affect both comparisons.

## Reading the results

- Functional coverage counts selected bins per configuration. It does not measure code coverage or establish ISA compliance.
- The [formal tasks](formal/run_formal.sh) prove selected boot and PIO properties. The CPU and ADDI folding checks are bounded to 14 and 19 steps respectively. Covers demonstrate reachability. The overflow cover assumes a nearly full transfer. The SoC simulation also serially uploads 513 words.
- The full target covers the default memory implementation. Use `make sram-test` separately for the SKY130 macro models.
