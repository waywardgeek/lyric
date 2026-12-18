"""Observe the six global_ir.py cases on real native compiler objects."""
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run


def judge(command, work):
    (work / 'globals.ly').write_bytes(
        b'var total:i32\nvar flag:bool\nfunc main() { total = 1i32 }\n')
    actual = run(command, work, 60)
    # Valid, missing, function, wrong type, foreign refusal, restored.
    expected = (b'ok\n' + b'Invalid global IR address\n' * 3 +
                b'Invalid IR symbol:true\nok\n')
    if actual != expected:
        raise ValueError(f'global IR: {actual!r} != {expected!r}')


if __name__ == '__main__':
    opt = build_probe('../ch18/global_probe.ly', judge, interactive=True)
    print(f'O{opt}: global IR: 6 validation observations PASS')
