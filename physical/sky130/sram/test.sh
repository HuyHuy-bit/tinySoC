#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
pdk=${PDK_ROOT:-$HOME/.ciel/ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71}
model="$pdk/sky130A/libs.ref/sky130_sram_macros/verilog/sky130_sram_1kbyte_1rw1r_32x256_8.v"
make soc-test
mkdir -p build/sram
verilator --cc --exe --build -j 4 --timing -CFLAGS -DSKY130_SRAM --top-module tiny_soc -DSKY130_SRAM \
    --Mdir build/sram/sim src/*.sv \
    "$model" sim/soc/test.cpp
build/sram/sim/Vtiny_soc build/soc/{uart,pwm,spi,ram}.bin >build/sram/sim.log
grep '^PASS ' build/sram/sim.log | tee build/sram/results.txt
diff -u build/soc/results.txt build/sram/results.txt
