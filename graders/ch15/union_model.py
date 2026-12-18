#!/usr/bin/env python3
"""Judge real Lyric type identities, analysis retirement and IR validation."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


EXPECTED = {
    'union.kind': True,
    'union.default': False,
    'tuple.default': False,
    'array.default': True,
    'wider.components': 3,
    'identity.reorder': True,
    'identity.flatten': True,
    'identity.singleton': True,
    'identity.nested': True,
    'identity.tuple-order': False,
    'identity.after-refusal': True,
    'Empty union must reject.': True,
    'Foreign alternative must reject.': True,
    'refusal.table': True,
    'refusal.local': True,
    'refusal.foreign': True,
    'first.ready': True,
    'first.live': True,
    'retire.detached': True,
    'retire.occurrence': True,
    'retire.container': True,
    'retire.target': True,
    'retire.reverse': True,
    'retire.unrelated': True,
    'recheck.ready': True,
    'recheck.identity': True,
    'recheck.live': True,
    'recheck.union': True,
    'fresh.ready': True,
    'fresh.identity': False,
    'fresh.union': False,
    'fresh.live': True,
    'fresh.old-link': False,
    'owned.cleanup-present': True,
    'owned.input-kind': True,
}
for fixture in ('ir', 'owned'):
    for field in ('parse', 'check', 'lower', 'construction-kind', 'repaired'):
        EXPECTED[f'{fixture}.{field}'] = True

for fault in (
    'Negative union index must reject.',
    'Past-end union index must reject.',
    'Extraction type must match alternative.',
    'Tag test must return bool.',
    'Construction payload must match alternative.',
    'Scalar union drop must reject.',
    'Owned union construction without transfer must reject.',
):
    EXPECTED[fault] = True  # StatusCode.Internal, not just any failure.
    EXPECTED[fault + ' message'] = 'Invalid scalar IR operation'


def record(pairs):
    fields = dict(pairs)
    if len(pairs) != 2 or fields.keys() != {'name', 'value'}:
        raise ValueError(f'invalid observation fields: {pairs!r}')
    return fields


def judge(output):
    pending = EXPECTED.copy()
    for line in output.splitlines():
        item = json.loads(line, object_pairs_hook=record)
        if not isinstance(item, dict) or not isinstance(item['name'], str):
            raise ValueError(f'invalid observation: {line!r}')
        name = item['name']
        if name not in pending:
            raise ValueError(f'unexpected or duplicate observation: {name!r}')
        expected = pending.pop(name)
        actual = item['value']
        # Python compares 1 equal to True. The wire types must match too.
        if type(actual) is not type(expected) or actual != expected:
            raise ValueError(f'{name}: expected {expected!r}, got {actual!r}')
    if pending:
        raise ValueError(f'missing observations: {sorted(pending)}')


def run(command, root, seconds):
    result = subprocess.run(command, cwd=root, timeout=seconds, capture_output=True)
    if result.returncode or result.stderr:
        raise RuntimeError(f'{command}: exit {result.returncode}\n'
                           f'stdout: {result.stdout!r}\nstderr: {result.stderr!r}')
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('candidate', type=Path)
    args = parser.parse_args()
    root = args.candidate.resolve(strict=True)
    opt = os.environ['OPT']
    if opt not in ('0', '2'):
        parser.error('set OPT=0 or OPT=2')
    inventory = run(['git', '--no-pager', 'ls-files', '-z', '--', 'src', 'build.sh'], root, 60)
    with tempfile.TemporaryDirectory(prefix='union-model-') as directory:
        work = Path(directory)
        for entry in inventory.split(b'\0'):
            if not entry:
                continue
            relative = Path(os.fsdecode(entry))
            target = work / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            if relative == Path('src/main.ly'):
                shutil.copyfile(Path(__file__).with_name('union_probe.ly'), target)
            else:
                shutil.copyfile(root / relative, target)
        run(['bash', 'build.sh'], work, 180)
        output = run([f'build/O{opt}/lyric'], work, 60)
        judge(output.decode('utf-8'))
    print(f'O{opt}: {len(EXPECTED)} union model/IR observations passed')


if __name__ == '__main__':
    main()
