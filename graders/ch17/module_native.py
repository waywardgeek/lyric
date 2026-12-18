"""Observe the candidate's real module relationships in a disposable build."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe


def judge(output, work):
    expected = [b'1'*7, b'0'*6, b'1'*13, b'1'*6, b'1'*5, b'1'*5]
    if output != b'\n'.join(expected) + b'\n':
        raise AssertionError(f'initial/refused/unchanged/module/source/owner: {output!r}')


if __name__ == '__main__':
    opt = build_probe('../ch17/module_probe.ly', judge)
    print(f'O{opt}: 36 endpoint observations and 6 refused operations passed')
