#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e RESUME \
    -v "$PWD:/project" -w /project/build/ng45 \
    ghcr.io/librelane/librelane@sha256:02d50f259d483979e126ef188a50f5b61e1d285b9d538312f280b087439b0302 \
    openroad -threads 8 -exit -no_init ../../physical/nangate45/flow.tcl 2>&1 | tee "build/ng45/${RESUME:-start}.log"
