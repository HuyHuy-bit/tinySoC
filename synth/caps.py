"""Pin-only load check for Nangate45 with the same 5 fF output loads as STA."""
import collections
import json
import os
import re
import sys
from pathlib import Path

pins = {}
for cell in re.split(r'\n\s*cell \(', Path(os.environ['LIB']).read_text())[1:]:
    for pin in re.split(r'\n\s*pin \(', cell)[1:]:
        key = cell.split(')')[0], pin.split(')')[0]
        pins[key] = dict(re.findall(r'\n\s*(max_capacitance|capacitance)\s*:\s*([^;]+);', pin))

module = json.loads(Path("net.json").read_text())["modules"][os.environ["TOP"]]
loads = collections.Counter()
limits = {}
for port in module["ports"].values():
    if port["direction"] == "output":
        for bit in port["bits"]:
            loads[bit] += 5
for name, cell in module["cells"].items():
    for pin, (bit,) in cell["connections"].items():
        values = pins[cell["type"], pin]
        if cell["port_directions"][pin] == "output":
            limits[bit] = float(values["max_capacitance"]), name, cell["type"]
        else:
            loads[bit] += float(values["capacitance"])
bad = 0
for bit, (limit, name, kind) in limits.items():
    if loads[bit] > limit:
        print(name, kind, loads[bit], limit)
        bad += 1
print("Checked", len(limits), "outputs, violations", bad)
sys.exit(bool(bad))
