#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Keep the alternative netlist and simulation separate from the default build.
out=build/predecode
mkdir -p "$out/src" "$out/build"
cp -r src sim synth Makefile "$out/"
cp build/typ.lib "$out/build/"
sed -i '1i`define BANK_PREDECODE' "$out/src/word_bank.sv"
make -C "$out" soc-test soc-timing
