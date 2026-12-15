"""Native observations for the shared package fixtures and C execution checks."""
import os
from pathlib import Path
import subprocess
import sys

from package_check import check_packages
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'ch16'))
from scope_model import build_probe


def retirement(name, result):
    retired = result['retired']
    assert retired and all(retired), (name, result)
    for attached, separate, published, linked in result['instances']:
        assert attached and published == linked, (name, result)
        if result['code'] is None:
            assert separate == published, (name, result)


def judge(command, work):
    def run(argv):
        proc = subprocess.run(argv, cwd=work, capture_output=True, timeout=180)
        assert proc.returncode == 0 and not proc.stderr, (argv, proc.returncode, proc.stderr)
        return proc.stdout

    def observe(root, emitted=None):
        raw = run([*command, str(root)] + (['emit'] if emitted else []))
        rows, marker, document = raw.partition(b'document\n')
        assert marker, (root, raw[:500])
        result = dict(classes=[], packages=[], retired=[], instances=[])
        for line in rows.decode().splitlines():
            fields = line.split()
            if fields[0] == 'code':
                result['code'] = None if fields[1] == 'ok' else fields[1]
            elif fields[0] == 'file':
                _, package, scoped, path = line.split(' ', 3)
                result['packages'].append(dict(file=Path(path).name, package=package,
                                               hasScope=scoped == 'true'))
            elif fields[0] == 'class':
                _, name, count, reciprocal, contains = fields
                result['classes'].append(dict(name=name, declarations=int(count),
                                              reciprocal=reciprocal == 'true', contains=contains == 'true'))
            elif fields[0] == 'instance':
                assert len(fields) == 5 and set(fields[1:]) <= {'true', 'false'}
                result['instances'].append(tuple(x == 'true' for x in fields[1:]))
            elif fields[0] == 'retired':
                result['retired'].append(fields == ['retired', 'true'])
            else:
                raise AssertionError((root, line))
        result['packages'].sort(key=lambda row: row['file'])
        if emitted:
            retirement(root, result)
            assert any(linked for _, _, _, linked in result['instances']), result
            emitted.write_bytes(document)
        print(root.name, result['code'], len(result['retired']), result['instances'])
        return result

    check_packages(work, os.environ, run, observe, retirement)


if __name__ == '__main__':
    build_probe(Path(__file__).with_name('package_check_probe.ly').resolve(), judge, interactive=True)
