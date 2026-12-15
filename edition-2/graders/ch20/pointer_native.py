"""Observe permanent components separately from live declaration authority."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run

EXPECTED = b'''shared true
kind true
element true
numeric false
nested false
foreign false
foreign-linked false
repeat true
cross false
unchanged true
reverse true
duplicate false
array true
array-reverse true
same-spelling false
attached false
retired false
chain true
survivor true
second-attached false
'''


def judge(command, work):
    (work / 'fixture.ly').write_text('package main\nextern "C" opaque Resource\n')
    actual = run(command, work, 60)
    if actual != EXPECTED:
        raise ValueError(f'pointer model: expected {EXPECTED!r}, got {actual!r}')


if __name__ == '__main__':
    opt = build_probe('../ch20/pointer_probe.ly', judge, interactive=True)
    print(f'O{opt}: 20/20 native-pointer model observations passed')
