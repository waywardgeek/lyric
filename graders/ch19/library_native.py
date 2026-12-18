"""Check the native loader's failure paths and surviving graph on retry."""
from pathlib import Path
import sys

from library_lifecycle import fixtures

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe, run


def judge(command, work):
    retry, cases = fixtures(work)
    actual = run(command, work, 60).decode().splitlines()
    expected = []
    for library, diagnostic, error in cases:
        if diagnostic:
            code, path = diagnostic['code'][3:], diagnostic['path']
        else:
            # Native I/O errors retain the failed directory rather than a CLR exception.
            code = '4'
            path = {'DirectoryNotFoundException': 'bad-io/missing',
                    'IOException': 'program'}[error]
        expected.extend([code, str(work.resolve() / path), 'modules', 'end', '0', ''])
        for source in retry['sources']:
            expected.extend(str(work.resolve() / source[k]) for k in ('path', 'module'))
        expected.append('modules')
        for module in retry['modules']:
            expected.extend([str(work.resolve() / module['path']),
                             'library' if module['library'] else 'program'])
        expected.append('end')
    if actual != expected:
        raise ValueError(f'loader: {actual!r} != {expected!r}')
    for library, _, _ in cases:
        print(f'PASS: {library} rollback and same-compilation retry')


if __name__ == '__main__':
    opt = build_probe('../ch19/library_probe.ly', judge, interactive=True)
    print(f'O{opt}: 3 library lifecycle scenarios PASS')
