#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
revision=290a1acd1cca80d45b415e93c4576986bb4967dd
mkdir -p build/ng45 build/gds
if [[ ! -d build/orfs/.git ]]; then
    git clone --filter=blob:none --no-checkout https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts.git build/orfs
    git -C build/orfs sparse-checkout set flow/platforms/nangate45 flow/util
    git -C build/orfs checkout --detach "$revision"
fi
test "$(git -C build/orfs rev-parse HEAD)" = "$revision"
if [[ -z ${RESUME:-} ]]; then
    unset RESUME
    make soc-timing
    cmp build/typ.lib build/orfs/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
    yosys -ql build/ng45/ties.log -p '
        read_liberty -lib -ignore_miss_func build/typ.lib
        read_verilog build/tiny_soc/net.v
        hierarchy -top tiny_soc
        hilomap -hicell LOGIC1_X1 Z -locell LOGIC0_X1 Z -singleton
        write_verilog -noattr -noexpr build/ng45/mapped.v'
else
    case "$RESUME" in
        floor|placed|cts|grt|routed|final) test -f "build/ng45/$RESUME.odb" ;;
        *) echo "Unknown checkpoint" >&2; exit 1 ;;
    esac
fi
# Reload checkpoints at the same boundaries as the measured flow.
case "${RESUME:-}" in
    ""|floor|placed)
        bash physical/nangate45/openroad.sh
        export RESUME=cts ;;
esac
if [[ $RESUME == cts ]]; then
    bash physical/nangate45/openroad.sh
    export RESUME=grt
fi
bash physical/nangate45/openroad.sh
klayout -b -r physical/nangate45/stream.py 2>&1 | tee build/ng45/stream.log
GDS=build/ng45/tiny_soc.gds klayout -b -r physical/check_gds.py
cp build/ng45/tiny_soc.gds build/gds/tiny_soc_nangate45.gds
