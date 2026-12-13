#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=build/tiny_soc
CCACHE_DISABLE=1 verilator --cc --exe --build -j 8 --top-module tiny_soc \
    --output-groups 0 --output-split 8000 --output-split-cfuncs 500 -MAKEFLAGS OPT_FAST=-O1 \
    --Mdir "$dir/gates" "$dir/net.v" build/cells.v sim/soc/test.cpp
"$dir/gates/Vtiny_soc" build/soc/{uart,pwm,spi,ram}.bin | tee "$dir/gates.txt"
diff -u build/soc/results.txt "$dir/gates.txt"
