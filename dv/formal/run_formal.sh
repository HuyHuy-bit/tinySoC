#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

if ! command -v sby >/dev/null 2>&1; then
    if [ -n "${OSS_CAD_SUITE:-}" ] && [ -d "$OSS_CAD_SUITE/bin" ]; then
        export PATH="$OSS_CAD_SUITE/bin:$PATH"
    else
        for d in "$HOME"/tools/oss-cad-suite*/oss-cad-suite/bin; do
            if [ -d "$d" ]; then
                export PATH="$d:$PATH"
                break
            fi
        done
    fi
fi
OUT_DIR="build/dv/formal"
REPORT="build/dv/formal_report.md"
mkdir -p "$OUT_DIR"

if ! command -v sby >/dev/null 2>&1; then
    echo "ERROR: sby not found in PATH" >&2
    exit 1
fi

cat > "$REPORT" <<'EOF'
# Formal Verification Report

| Target | Task | Mode | Depth | Result | Notes |
|---|---|---|---:|---|---|
EOF

FAILS=0

run_task() {
    local sby_file="$1"
    local task="$2"
    local mode_label="$3"
    local depth_label="$4"
    local notes="$5"
    local base
    base="$(basename "$sby_file" .sby)"
    local workdir="$OUT_DIR/${base}_${task}"

    rm -rf "$workdir"
    local status="FAILED"
    if sby -d "$workdir" -f "$sby_file" "$task" > "$OUT_DIR/${base}_${task}.log" 2>&1; then
        if grep -q "DONE (PASS" "$OUT_DIR/${base}_${task}.log"; then
            if [ "$mode_label" = "prove" ]; then
                status="PROVEN"
            elif [ "$mode_label" = "cover" ]; then
                status="COVER PASSED"
            else
                status="BOUNDED PASS"
            fi
        else
            status="INCONCLUSIVE"
            FAILS=$((FAILS + 1))
        fi
    else
        if grep -q "DONE (UNKNOWN" "$OUT_DIR/${base}_${task}.log"; then
            status="INCONCLUSIVE"
        else
            status="FAILED"
        fi
        FAILS=$((FAILS + 1))
        find "$workdir" -name "*.vcd" -exec cp {} "$OUT_DIR/cex_${base}_${task}.vcd" \; 2>/dev/null || true
    fi

    printf "| \`%s\` | \`%s\` | %s | %s | **%s** | %s |\n" \
        "$base" "$task" "$mode_label" "$depth_label" "$status" "$notes" >> "$REPORT"
    printf "[FORMAL] %-12s %-10s %-14s (%s)\n" "$base" "$task" "$status" "$mode_label/$depth_label"
}

run_task "dv/formal/fold_proof.sby" "bmc" "bmc" "19" "Full 2^32 base + 12b extremes + rd overlap on core"
run_task "dv/formal/fold_proof.sby" "cover" "cover" "19" "Extremes, same/distinct rd, rd1=x0"
run_task "dv/formal/boot_formal.sby" "prove" "prove" "k=10" "BOOT-01 unbounded inductive proof"
run_task "dv/formal/boot_formal.sby" "cover" "cover" "90" "1-word valid upload and invalid image reject"
run_task "dv/formal/boot_formal.sby" "cover_ovf" "cover" "12" "Pre-state words=512 invariant assumption -> overflow"
run_task "dv/formal/pio_formal.sby" "prove" "prove" "PDR" "PIO-01 unbounded IC3/PDR proof"
run_task "dv/formal/pio_formal.sby" "cover" "cover" "25" "Running write-ignore, CTRL stop, PC=15"
run_task "dv/formal/cpu_formal.sby" "bmc" "bmc" "14" "CPU-01..03 on unconstrained instruction/data streams"
run_task "dv/formal/cpu_formal.sby" "cover" "cover" "12" "Dual retirement, canceled partner, pred hit/miss, halt"

if [ "$FAILS" -ne 0 ]; then
    echo "FAIL: $FAILS formal task(s) did not pass. See $REPORT"
    exit 1
fi
echo "PASS: all formal verification tasks succeeded. Report written to $REPORT"
