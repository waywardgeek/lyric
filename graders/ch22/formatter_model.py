#!/usr/bin/env python3
"""Observe real formatter dependencies in a disposable native compiler."""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe

EXPECTED = {name: True for name in ('attached', 'cross_analysis_atomic', 'duplicate_atomic', 'detached', 'fact_destroy_detaches', 'formatter_destroy_invalidates')}
IDENTITIES = {}


def judge(command, work):
    result = subprocess.run(command, cwd=work, timeout=60, text=True, capture_output=True)
    if result.returncode != 0:
        raise SystemExit(f"observer failed ({result.returncode}): {result.stderr}")
    if result.stderr:
        raise ValueError(f'unexpected observer stderr: {result.stderr}')
    observations = {}
    for line in result.stdout.splitlines():
        record = json.loads(line)
        if set(record) != {'name', 'value'} or record['name'] in observations:
            raise ValueError('malformed or duplicate observation')
        observations[record['name']] = record['value']
    if set(observations) != set(EXPECTED) | set(IDENTITIES):
        raise ValueError('observation coverage mismatch')
    for name, expected in EXPECTED.items():
        if json.dumps(observations[name]) != json.dumps(expected):
            raise ValueError(f'{name}: expected {expected!r}, got {observations[name]!r}')
    for name, equal in IDENTITIES.items():
        pair = observations[name]
        if (not isinstance(pair, list) or len(pair) != 2
                or any(type(value) is not int or value <= 0 for value in pair)
                or (pair[0] == pair[1]) != equal):
            raise ValueError(f'{name}: unexpected identity observation {pair!r}')
    print(f'{len(observations)}/{len(observations)} formatter model observations passed')


if __name__ == '__main__':
    build_probe('../ch22/formatter_probe.ly', judge, interactive=True)
