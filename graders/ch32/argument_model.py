#!/usr/bin/env python3
"""Observe real dependencies across two native analyses of one fixture."""
import json
from pathlib import Path
import sys

from relationship_parameters import CONTRACT, PROGRAM

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run

EXPECTED = {
    'live-type-dependency-detach-refused-without-mutation': True,
    'analysis-retirement-detaches-only-its-arguments': True,
}


def judge(command, work):
    fixture = CONTRACT + PROGRAM[:PROGRAM.index('func main')]
    fixture += 'func main() { var graph = Graph(); graph.destroy() }'
    (work / 'fixture.ly').write_text(fixture)
    raw = run(command, work, 60)
    actual = json.loads(raw)
    if actual != EXPECTED or not all(value is True for value in actual.values()):
        raise ValueError(f'unexpected model observations: {raw!r}')
    for name in EXPECTED:
        print('PASS ' + name)


if __name__ == '__main__':
    opt = build_probe('../ch32/argument_probe.ly', judge, interactive=True)
    print(f'O{opt}: 2/2 argument dependency observations passed')
