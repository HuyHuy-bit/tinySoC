"""Allow only STA warnings for output bits tied to constants in the netlist."""
import json
import os
import re
from pathlib import Path

log = Path('sta.log').read_text()
for line in log.splitlines():
    if not line.startswith(('Error:', 'Warning:')):
        continue
    match = re.fullmatch(r'Warning: There are (\d+) unconstrained endpoints\.', line)
    if not match:
        raise SystemExit(line)
    ports = json.loads(Path('net.json').read_text())['modules'][os.environ['TOP']]['ports']
    endpoints = log.split(line, 1)[1].strip().splitlines()[:int(match[1])]
    for endpoint in endpoints:
        name, _, index = endpoint.strip().rstrip(']').partition('[')
        port = ports.get(name)
        if not port or port['direction'] != 'output' or port['bits'][int(index or 0)] not in ('0', '1'):
            raise SystemExit(f'Unconstrained signal {endpoint}')
    print(f'Confirmed {len(endpoints)} constant output bits')
