#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
image=ghcr.io/librelane/librelane@sha256:02d50f259d483979e126ef188a50f5b61e1d285b9d538312f280b087439b0302
pdk=${PDK_ROOT:-$HOME/.ciel/ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71}
run=build/sram/${TAG:-$(date +%Y%m%d-%H%M%S)}
mkdir -p build/sram
mkdir "$run"
cp -r src physical/sky130/sram/config.json "$run/"
lib="$pdk/sky130A/libs.ref/sky130_sram_macros"
cell=sky130_sram_1kbyte_1rw1r_32x256_8
mkdir "$run/macro"
for view in lef gds spice; do cp "$lib/$view/$cell.$view" "$run/macro/"; done
cp "$lib/lib/${cell}_TT_1p8V_25C.lib" "$run/macro/"
# Use the model's port declarations for macro-aware lint and synthesis.
sed '/^  reg /,$d' "$lib/verilog/$cell.v" > "$run/macro/$cell.vh"
echo endmodule >> "$run/macro/$cell.vh"
status=0
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD/$run:/work" -v "$pdk:/pdk:ro" -w /work "$image" \
    python3 -m librelane --manual-pdk --pdk-root /pdk -p sky130A -s sky130_fd_sc_hd \
    -j 4 --hide-progress-bar --run-tag soc config.json 2>&1 | tee "$run/flow.log" || status=$?
# Keep the KLayout stream for inspection even when a deferred check fails.
layouts=("$run"/runs/soc/*-klayout-streamout/tiny_soc.klayout.gds)
layout=${layouts[0]}
if [[ ! -s "$layout" ]]; then
    echo "No KLayout stream produced in $run" >&2
    exit 1
fi
GDS="$layout" klayout -b -r physical/check_gds.py
mkdir -p build/gds
cp "$layout" build/gds/tiny_soc_sky130_sram.gds
if (( status )); then
    echo "SRAM layout exported for inspection only. Check $run/runs/soc/error.log" >&2
fi
exit "$status"
