#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
image=ghcr.io/librelane/librelane@sha256:02d50f259d483979e126ef188a50f5b61e1d285b9d538312f280b087439b0302
pdk=${PDK_ROOT:-$HOME/.ciel/ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71}
run=build/sky130/${TAG:-$(date +%Y%m%d-%H%M%S)}
mkdir -p build/sky130
mkdir "$run"
cp -r src physical/sky130/config.json "$run/"
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD/$run:/work" -v "$pdk:/pdk:ro" -w /work "$image" \
    python3 -m librelane --manual-pdk --pdk-root /pdk -p sky130A -s sky130_fd_sc_hd \
    -j 8 --hide-progress-bar --run-tag soc config.json 2>&1 | tee "$run/flow.log"
layout="$run/runs/soc/final/gds/tiny_soc.gds"
GDS="$layout" klayout -b -r physical/check_gds.py
mkdir -p build/gds
cp "$layout" build/gds/tiny_soc_sky130.gds
