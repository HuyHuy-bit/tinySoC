SHELL = /bin/bash
.SHELLFLAGS = -eo pipefail -c
RTL = $(wildcard src/*.sv)
.PHONY: test lint timing dual scalar nofold
test: lint dual scalar nofold

lint:
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL --top-module core $(RTL)

scalar: FLAGS = "-GDUAL=1'b0" "-GFOLD=1'b0"
nofold: FLAGS = "-GFOLD=1'b0"
dual scalar nofold:
	mkdir -p build/sim-$@
	+CCACHE_DISABLE=1 verilator --cc --exe --build -j 4 --top-module core $(FLAGS) \
		--Mdir build/sim-$@ $(RTL) sim/test.cpp
	build/sim-$@/Vcore --stress | tee build/sim-$@/results.txt
	grep -q '^PASS ' build/sim-$@/results.txt

timing: build/typ.lib
	bash synth/run.sh dual
	bash synth/run.sh nofold
	bash synth/run.sh scalar

.PHONY: gates
gates: test timing
	bash sim/gates.sh

RISCV_PREFIX ?= riscv64-unknown-elf-
.PHONY: predecode sram-test sram-layout
predecode: build/typ.lib
	+bash synth/predecode.sh

sram-test:
	bash physical/sky130/sram/test.sh

sram-layout: sram-test
	bash physical/sky130/sram/run.sh

.PHONY: soc soc-test soc-synth
soc: soc-test soc-synth

build/soc/%.bin: sim/soc/%.S
	mkdir -p build/soc
	$(RISCV_PREFIX)gcc -march=rv32e -mabi=ilp32e -nostdlib -Wl,-Ttext=0,--no-relax -o $@.elf $<
	$(RISCV_PREFIX)objcopy -O binary -j .text $@.elf $@

soc-test: build/soc/uart.bin build/soc/pwm.bin build/soc/spi.bin build/soc/ram.bin
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL --top-module tiny_soc $(RTL)
	+CCACHE_DISABLE=1 verilator --cc --exe --build -j 4 --top-module tiny_soc \
		--Mdir build/soc/sim $(RTL) sim/soc/test.cpp
	build/soc/sim/Vtiny_soc $^ | tee build/soc/results.txt

soc-synth:
	mkdir -p build/soc
	yosys -ql build/soc/synth.log synth/soc.ys

# Full 1 GHz checks
.PHONY: ghz ghz-test ghz-timing ghz-gates soc-timing
ghz: ghz-test ghz-timing
ghz-test: test soc-test
ghz-timing: timing soc-timing

soc-timing: build/typ.lib
	bash synth/run.sh tiny_soc

ghz-gates: gates soc-test soc-timing
	bash sim/soc/gates.sh

build/typ.lib:
	mkdir -p build
	curl -fsSL https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/master/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib -o $@

# Verification plan targets (dv/)
CPU_RTL = src/fetch_stage.sv src/decode_stage.sv src/register_file.sv \
          src/execute_stage.sv src/execute.sv src/core.sv
DIFF_SRCS = $(CPU_RTL) dv/sva/cpu_sva.sv dv/sva/bind_cpu.sv \
            dv/differential/rv32e_model.cpp dv/differential/diff_runner.cpp
UVM_SRCS = dv/uvm/env/tiny_uvm_pkg.sv dv/uvm/coverage/tiny_coverage.sv \
           dv/uvm/agents/cpu_if.sv dv/uvm/agents/cpu_agent.sv \
           dv/uvm/scoreboard/cpu_scoreboard.sv dv/uvm/sequences/cpu_sequences.sv \
           dv/uvm/agents/soc_if.sv dv/uvm/agents/soc_agent.sv \
           dv/uvm/scoreboard/soc_scoreboard.sv dv/uvm/sequences/soc_sequences.sv \
           dv/uvm/env/tiny_env.sv dv/uvm/tests/tiny_tests.sv
UVM_CPU_SRCS = $(CPU_RTL) dv/sva/cpu_sva.sv dv/sva/bind_cpu.sv $(UVM_SRCS) \
               dv/uvm/tb_cpu.sv dv/differential/rv32e_model.cpp dv/differential/diff_dpi.cpp
UVM_WARN = -Wall -Wno-UNUSEDSIGNAL -Wno-IGNOREDRETURN -Wno-DECLFILENAME -Wno-UNDRIVEN -Wno-VARHIDDEN

.PHONY: dv dv-diff dv-uvm-cpu dv-uvm-soc dv-formal dv-report

build/dv/pio_cov.bin: dv/uvm/sequences/pio_cov.S
	mkdir -p build/dv
	$(RISCV_PREFIX)gcc -march=rv32e -mabi=ilp32e -nostdlib -Wl,-Ttext=0,--no-relax -o build/dv/pio_cov.elf $<
	$(RISCV_PREFIX)objcopy -O binary -j .text build/dv/pio_cov.elf $@

build/dv/diff-dual/Vcore: $(DIFF_SRCS) dv/differential/rv32e_model.hpp Makefile
	mkdir -p build/dv/diff-dual
	+CCACHE_DISABLE=1 verilator --cc --exe --build --assert -j 4 --top-module core \
		--Mdir build/dv/diff-dual $(DIFF_SRCS)

dv-diff: build/dv/diff-dual/Vcore
	mkdir -p build/dv/diff-nofold build/dv/diff-scalar
	+CCACHE_DISABLE=1 verilator --cc --exe --build --assert -j 4 --top-module core "-GFOLD=1'b0" \
		--Mdir build/dv/diff-nofold $(DIFF_SRCS)
	+CCACHE_DISABLE=1 verilator --cc --exe --build --assert -j 4 --top-module core "-GDUAL=1'b0" "-GFOLD=1'b0" \
		--Mdir build/dv/diff-scalar $(DIFF_SRCS)
	{ build/dv/diff-dual/Vcore --mode dual && \
	  build/dv/diff-nofold/Vcore --mode nofold && \
	  build/dv/diff-scalar/Vcore --mode scalar && \
	  build/dv/diff-dual/Vcore --compare build/dv/trace_scalar.bin build/dv/trace_nofold.bin build/dv/trace_dual.bin; } | tee build/dv/diff.log

dv-uvm-cpu: build/dv/diff-dual/Vcore
	mkdir -p build/dv/uvm-dual build/dv/uvm-nofold build/dv/uvm-scalar
	+CCACHE_DISABLE=1 verilator --binary --timing --assert $(UVM_WARN) -j 4 --top-module tb_cpu \
		--Mdir build/dv/uvm-dual $(UVM_CPU_SRCS)
	+CCACHE_DISABLE=1 verilator --binary --timing --assert $(UVM_WARN) "-GFOLD=1'b0" -j 4 --top-module tb_cpu \
		--Mdir build/dv/uvm-nofold $(UVM_CPU_SRCS)
	+CCACHE_DISABLE=1 verilator --binary --timing --assert $(UVM_WARN) "-GDUAL=1'b0" "-GFOLD=1'b0" -j 4 --top-module tb_cpu \
		--Mdir build/dv/uvm-scalar $(UVM_CPU_SRCS)
	{ build/dv/uvm-dual/Vtb_cpu +SEED=1 +NUM_SEEDS=8 && \
	  build/dv/uvm-nofold/Vtb_cpu +SEED=1 +NUM_SEEDS=8 && \
	  build/dv/uvm-scalar/Vtb_cpu +SEED=1 +NUM_SEEDS=8 && \
	  build/dv/diff-dual/Vcore --compare build/dv/uvm_trace_scalar.bin build/dv/uvm_trace_nofold.bin build/dv/uvm_trace_dual.bin; } | tee build/dv/uvm_cpu.log

dv-uvm-soc: build/soc/uart.bin build/soc/pwm.bin build/soc/spi.bin build/soc/ram.bin build/dv/pio_cov.bin
	mkdir -p build/dv/uvm-soc
	+CCACHE_DISABLE=1 verilator --binary --timing --assert $(UVM_WARN) -j 4 --top-module tb_soc \
		--Mdir build/dv/uvm-soc $(RTL) dv/sva/cpu_sva.sv dv/sva/boot_sva.sv dv/sva/pio_sva.sv \
		dv/sva/bind_cpu.sv dv/sva/bind_soc.sv $(UVM_SRCS) dv/uvm/tb_soc.sv \
		dv/differential/rv32e_model.cpp dv/differential/diff_dpi.cpp
	build/dv/uvm-soc/Vtb_soc | tee build/dv/uvm_soc.log

dv-formal:
	bash dv/formal/run_formal.sh

dv-report:
	python3 dv/gen_report.py

.PHONY: dv-fast
dv-fast: test soc-test dv-diff

dv: dv-fast dv-uvm-cpu dv-uvm-soc dv-formal
	python3 dv/gen_report.py --check
