#!/usr/bin/env python3
"""Summarize saved DV results and optionally require a complete regression."""

import argparse
import re
from pathlib import Path

BUILD = Path(__file__).resolve().parents[1] / "build"
DV = BUILD / "dv"
MODES = ("dual", "nofold", "scalar")


def read(path):
    return path.read_text() if path.is_file() else ""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check", action="store_true", help="fail on incomplete results"
    )
    args = parser.parse_args()
    lines = ["# TinySoC verification", "", "## RTL simulation", ""]

    complete = True

    def result(label, passed, details):
        nonlocal complete
        complete &= passed
        status = "PASS" if passed else "FAILED OR INCOMPLETE"
        lines.append(f"- **{label} — {status}**")
        lines.extend(f"  - `{line}`" for line in details)

    for mode in (*MODES, "soc"):
        folder = "soc" if mode == "soc" else f"sim-{mode}"
        log = read(BUILD / folder / "results.txt")
        checks = [line for line in log.splitlines() if line.startswith("PASS ")]
        markers = (
            ("loader", "RAM, MMIO", "reload", "full-duplex", "RAM sweep")
            if mode == "soc"
            else ("6 differential", "5 pipeline")
        )
        passed = all(
            any(line.startswith(f"PASS {mark}") for line in checks) for mark in markers
        )
        result(mode, passed and "FAIL" not in log, checks)

    lines += ["", "## Differential and UVM-style simulation", ""]
    for label, name, count in [
        ("C++ differential", "diff", 0),
        ("CPU", "uvm_cpu", 3),
        ("SoC", "uvm_soc", 1),
    ]:
        log = read(DV / f"{name}.log")
        passed = not re.search(r"FAIL|%Error|\[UVM_(ERROR|FATAL)\]", log)
        if count:
            passed &= (
                log.count("[UVM_SUMMARY]") == count
                and log.count("UVM_ERROR=0") == count
            )
        else:
            passed &= all(f"PASS diff [{mode}]" in log for mode in MODES)
        if name != "uvm_soc":
            passed &= bool(
                re.search(
                    r"PASS cross-mode architectural equivalence \([1-9]\d* events matched across 3 modes\)",
                    log,
                )
            )
        details = [
            line
            for line in log.splitlines()
            if line.startswith(("PASS ", "FAIL ", "[UVM_"))
        ]
        result(label, passed, details)

    lines += [
        "",
        "## Priority functional bins",
        "",
        "| Configuration | Covered | Total | Missing |",
        "|---|---:|---:|---|",
    ]
    for mode in (*MODES, "soc"):
        log = read(DV / f"cov_{mode}.txt")
        counts = dict(re.findall(r"^(covered|total)=(\d+)$", log, re.M))
        missing = re.findall(r"^uncovered=(.*)$", log, re.M)
        hits, total = counts.get("covered", "-"), counts.get("total", "-")
        ok = hits == total and total != "-" and int(total) > 0 and not missing
        complete &= ok
        gaps = "None" if ok else ", ".join(missing) or "Incomplete"
        lines.append(f"| {mode} | {hits} | {total} | {gaps} |")

    formal = read(DV / "formal_report.md")
    lines += ["", "## Formal", ""] + (formal.splitlines()[2:] or ["No results"])
    tasks = re.findall(r"^\| `(\w+)` \| `(\w+)` .*?\*\*([A-Z ]+)\*\*", formal, re.M)
    expected = {
        "bmc": "BOUNDED PASS",
        "prove": "PROVEN",
        "cover": "COVER PASSED",
        "cover_ovf": "COVER PASSED",
    }
    required = {
        (base, task)
        for base in ("fold_proof", "cpu_formal")
        for task in ("bmc", "cover")
    }
    required.update(
        (base, task)
        for base in ("boot_formal", "pio_formal")
        for task in ("prove", "cover")
    )
    required.add(("boot_formal", "cover_ovf"))
    complete &= {(base, task) for base, task, _ in tasks} == required
    complete &= all(expected.get(task) == status for _, task, status in tasks)
    status = "PASS" if complete else "FAILED OR INCOMPLETE"
    lines.insert(1, f"\n**Saved results — {status}**")
    DV.mkdir(parents=True, exist_ok=True)
    report = DV / "report.md"
    report.write_text("\n".join(lines) + "\n")
    print(f"{status} — {report}")
    if args.check and not complete:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
