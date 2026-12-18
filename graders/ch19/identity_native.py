"""Observe live fallible identities and retirement through permanent types."""
from pathlib import Path
import shutil
import sys

from fallible_identity import PROGRAM

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run


def judge(command, work):
    (work / 'program').mkdir()
    (work / 'program/main.ly').write_text(PROGRAM)
    (work / 'stdlib').mkdir()
    shutil.copyfile(Path(__file__).resolve().parents[2] / 'edition-1/stdlib/errors.ly',
                    work / 'stdlib/errors.ly')
    actual = run(command, work, 60)
    if actual != b'true\n' * 5:
        raise ValueError(f'canonicalStatus, canonicalResult, unitResult, controls, retired: {actual!r}')


if __name__ == '__main__':
    opt = build_probe('../ch19/identity_probe.ly', judge, interactive=True)
    print(f'O{opt}: 5 canonical fallible identity observations PASS')
