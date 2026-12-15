"""Compare native scan observations after compilation teardown (diagnostics.py)."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe


def judge(output, work):
    # Code 0 is success, 1 is LYC001. Each failure reports offset, line, column.
    expected = b'0\nparser/first.ly\n1 0 1 1\nchecker/second.ly\n1 1 2 1\n'
    if output != expected:
        raise AssertionError(f'Unexpected scan results: {output!r}')


if __name__ == '__main__':
    opt = build_probe('../ch17/diagnostics_probe.ly', judge)
    print(f'O{opt}: valid control and both post-teardown scan diagnostics passed')
