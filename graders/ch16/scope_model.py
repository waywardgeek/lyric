#!/usr/bin/env python3
"""Check one-shot boundaries in native Lyric IR and run only validated examples."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


EXPECTED = b"""nested:ok
outer-exit:ok
fallthrough:ok
refused-return:Invalid IR transfer target
refusal-unchanged:true
nonancestor:IR leave target does not enclose leave
restored:ok
private-value:IR definition has not executed
restored-again:ok
pending-structure:ok
pending-operations:ok
pending-transfer:IR leave changes transfers
pending-restored:ok
destroy-detaches:true
"""


def judge(output, work):
    observations = bytearray()
    programs = []
    for name in (b'nested', b'outer-exit', b'fallthrough'):
        prefix = name + b':ok\nBEGIN C\n'
        if not output.startswith(prefix):
            raise ValueError(f'missing validated {name!r}: {output[:128]!r}')
        observations.extend(name + b':ok\n')
        program, end, output = output[len(prefix):].partition(b'\nEND C\n')
        if not end or not program:
            raise ValueError(f'missing C program for {name!r}')
        programs.append(program)
    observations.extend(output)
    if observations != EXPECTED:
        raise ValueError(f'unexpected scope observations: {observations!r}')
    for program, expected in zip(programs, (b'4', b'3', b'4'), strict=True):
        (work / 'case.c').write_bytes(program)
        for opt in ('-O0', '-O2'):
            run(['clang', '-std=c11', opt, 'case.c', '-o', 'case'], work, 60)
            actual = run(['./case'], work, 10)
            if actual != expected:
                raise ValueError(f'{opt}: expected {expected!r}, got {actual!r}')


def run(command, root, seconds):
    result = subprocess.run(command, cwd=root, timeout=seconds, capture_output=True)
    if result.returncode or result.stderr:
        raise RuntimeError(f'{command}: exit {result.returncode}\n'
                           f'stdout: {result.stdout!r}\nstderr: {result.stderr!r}')
    return result.stdout


def build_probe(probe, compare, *, interactive=False):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('candidate', type=Path)
    args = parser.parse_args()
    root = args.candidate.resolve(strict=True)
    opt = os.environ['OPT']
    if opt not in ('0', '2'):
        parser.error('set OPT=0 or OPT=2')
    inventory = run(['git', '--no-pager', 'ls-files', '-z', '--', 'src', 'build.sh'], root, 60)
    with tempfile.TemporaryDirectory(prefix='scope-model-') as directory:
        work = Path(directory)
        for entry in inventory.split(b'\0'):
            if not entry:
                continue
            relative = Path(os.fsdecode(entry))
            target = work / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            if relative == Path('src/main.ly'):
                shutil.copyfile(Path(__file__).parent / probe, target)
            else:
                shutil.copyfile(root / relative, target)
        run(['bash', 'build.sh'], work, 180)
        command = [f'build/O{opt}/lyric']
        if interactive:
            compare(command, work)
        else:
            compare(run(command, work, 60), work)
    return opt


def main():
    opt = build_probe('scope_probe.ly', judge)
    print(f'O{opt}: 14 scope IR observations and 6 emitted-C executions passed')


if __name__ == '__main__':
    main()
