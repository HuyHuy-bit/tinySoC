#!/usr/bin/env bash
set -euo pipefail
yosys -ql build/models.log -p 'read_liberty -ignore_miss_func build/typ.lib; write_verilog -noattr build/cells.v'
for mode in dual nofold scalar; do
    CCACHE_DISABLE=1 verilator --cc --exe --build -j 6 --top-module core \
        --Mdir "build/gates-$mode" "build/$mode/net.v" build/cells.v sim/test.cpp
    "build/gates-$mode/Vcore" --stress | tee "build/gates-$mode/results.txt"
    diff -u "build/sim-$mode/results.txt" "build/gates-$mode/results.txt"
done
