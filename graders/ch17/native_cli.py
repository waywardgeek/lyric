#!/usr/bin/env python3
"""Retained native CLI checks; pass --compiler APPHOST and optional --dotnet-root.

Requires a C compiler named cc on PATH. Python owns fixtures and comparisons.
Compilation must exit 0 with empty streams and must not execute the result.
Generated programs are run separately with exact stdout and empty stderr/exit 0.
All subprocesses have a 60-second bound. Rejections require the stated diagnostic,
not merely any nonzero exit. All files live in a disposable workspace.
"""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--compiler', required=True, type=Path)
    parser.add_argument('--dotnet-root', type=Path)
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    environment = os.environ.copy()
    if args.dotnet_root:
        environment['DOTNET_ROOT'] = str(args.dotnet_root.resolve())
    total = 0
    with tempfile.TemporaryDirectory(prefix='lyric-native-') as directory:
        root = Path(directory)

        def invoke(arguments, env=None):
            return subprocess.run([str(compiler), *map(str, arguments)], cwd=root,
                                  env=environment if env is None else env,
                                  capture_output=True, text=True, timeout=60)

        def clean():
            assert not list(root.rglob('.lyric-*')), 'temporary compiler files remain'

        def success(arguments, executable, expected):
            nonlocal total
            compiled = invoke(arguments)
            assert (compiled.returncode, compiled.stdout, compiled.stderr) == (0, '', ''), compiled
            assert executable.is_file(), executable
            clean()
            executed = subprocess.run([str(executable)], cwd=root, capture_output=True,
                                      text=True, timeout=60)
            assert (executed.returncode, executed.stdout, executed.stderr) == (0, expected, ''), executed
            total += 1

        source = root / 'single file.ly'
        source.write_text('package app\nfunc main() { print("RUN") }\n')
        original = source.read_bytes()
        success([source], source.with_suffix(''), 'RUN')
        success([source, '-o', root / 'named output'], root / 'named output', 'RUN')
        assert source.read_bytes() == original

        nested = root / 'nested'
        nested.mkdir()
        dotted = nested / 'name.part.ly'
        dotted.write_bytes(original)
        success([dotted], nested / 'name.part', 'RUN')
        assert dotted.read_bytes() == original

        project = root / 'program directory'
        project.mkdir()
        (project / 'common').mkdir()
        (project / 'common' / 'code.ly').write_text(
            'package common\npub func say() { print("MODULE") }\n')
        (project / 'a.ly').write_text('package other\nfunc main() { print("wrong") }\n')
        (project / 'z.ly').write_text('import common\nfunc main() { common.say() }\n')
        success([project], root / 'a.out', 'MODULE')
        success([project, '-o', root / 'module output'], root / 'module output', 'MODULE')

        # A failed compiler launch must neither replace an existing destination
        # nor leave staged source/output behind. Empty PATH supplies no cc.
        destination = root / 'preserved output'
        destination.write_bytes(b'keep this output')
        no_tool = environment.copy()
        no_tool['PATH'] = str(root / 'no-tools')
        failed = invoke([source, '-o', destination], no_tool)
        assert (failed.returncode, failed.stdout, failed.stderr) == (
            1, '', 'error LYC006: Cannot produce executable.\n'), failed
        assert destination.read_bytes() == b'keep this output'
        clean()
        total += 1

        bad = root / 'bad.ly'
        bad.write_text('func main() { absent() }\n')
        rejected = invoke([bad, '-o', destination])
        assert rejected.returncode == 1 and rejected.stdout == '', rejected
        assert ': error LYC301:' in rejected.stderr and 'Unhandled exception' not in rejected.stderr, rejected
        assert destination.read_bytes() == b'keep this output'
        clean()
        total += 1

        # Both argument orders must teach the same binding syntax. Check the
        # useful facts independently, not a frozen inventory of every option.
        help_result = invoke(['--help'])
        assert (help_result.returncode, help_result.stderr) == (0, ''), help_result
        usage = help_result.stdout
        for fragment in ('usage: lyric INPUT ', '--bind FROM NAME TO',
                         'INPUT first', "without '='", 'lyric main.ly --bind . json'):
            assert fragment in usage, help_result
        total += 1
        assert '--root' not in usage, usage
        for arguments in (['--bind', '.', 'json', './json', 'main.ly'],
                          ['--bind=./json', 'main.ly'],
                          [source, '--root', 'json', '.']):
            refusal = invoke(arguments)
            assert (refusal.returncode, refusal.stdout, refusal.stderr) == (2, '', usage), refusal
            total += 1

        # A recognized but incomplete option deserves a diagnosis, not the manual.
        for arguments in (['main.ly', '--bind', '.'],
                          ['main.ly', '--bind', './json', 'utf8']):
            refusal = invoke(arguments)
            assert (refusal.returncode, refusal.stdout) == (2, ''), refusal
            assert '--bind FROM NAME TO' in refusal.stderr and '--bind . json ./json' in refusal.stderr, refusal
            assert 'usage: lyric INPUT' not in refusal.stderr, refusal
            total += 1

        invalid = invoke([source, '-o'])
        assert invalid.returncode == 2 and invalid.stdout == '', invalid
        assert invalid.stderr.startswith('usage: lyric INPUT '), invalid
        total += 1
    print(f'PASS ch17-native-cli: {total} cases; 5 separately executed programs')


if __name__ == '__main__':
    main()
