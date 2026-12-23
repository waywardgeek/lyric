"""CH39-ROOTS: exercise an independently supplied native compiler."""
from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    return subprocess.run(args, capture_output=True, timeout=120)


def reject(output, options, code, path):
    result = run(compiler, entry, *options, '-o', output)
    if (result.returncode != 1 or result.stdout or code not in result.stderr
            or bytes(path) not in result.stderr or output.exists()):
        raise AssertionError(result)
    return result.stderr


if len(sys.argv) != 2:
    raise SystemExit('usage: python3 graders/ch39/roots.py COMPILER')
compiler = Path(sys.argv[1]).resolve(strict=True)
with tempfile.TemporaryDirectory(prefix='source trees ') as temp:
    root = Path(temp).resolve()
    app, lib, shared = root / 'app', root / 'external library', root / 'shared'
    for folder in (app / 'common', lib / 'common', shared):
        folder.mkdir(parents=True)
    entry = app / 'main.ly'
    entry.write_text('''import common
import data
import other
func main() {
    println(customer.part() + records.total() + numbers.one())
    println(1.25f64)
}
''')
    (app / 'common/a.ly').write_text('package customer\npub func part() -> i32 { return 10 }\n')
    (lib / 'common/b.ly').write_text('package records\nfunc part() -> i32 { return 30 }\n')
    (lib / 'read.ly').write_text('''package records
import common
import digits
pub func total() -> i32 {
    return part() + numbers.one()
}
''')
    (shared / 'one.ly').write_text('package numbers\npub func one() -> i32 { return 1 }\n')
    # Name the library's dependency before declaring the library itself.
    direct = ['--bind', app, 'data', lib, '--bind', app, 'other', shared]
    options = ['--bind', lib, 'digits', shared, *direct]
    output = root / 'program'
    built = run(compiler, entry, *options, '-o', output)
    if built.returncode or built.stderr or not output.is_file():
        raise AssertionError(built)
    result = run(output)
    if (result.returncode, result.stdout, result.stderr) != (0, b'42\n1.25\n', b''):
        raise AssertionError(result)
    wrong = reject(root / 'wrong', [*direct, '--bind', app, 'digits', shared], b'LYC009:', lib / 'digits')
    # An application alias cannot satisfy an import from the library.
    if (bytes(lib / 'read.ly') + b'":3:8: error LYC009: Cannot resolve import "digits".' not in wrong
            or b'--bind "' + bytes(lib) + b'" digits PATH' not in wrong):
        raise AssertionError(wrong)

    # The name is already bound. A second binding would be a conflict.
    original = entry.read_text()
    entry.write_text('import data.missing\n')
    bound = reject(root / 'missing', options, b'LYC009:', lib / 'missing')
    if (b':1:8: error LYC009: Cannot resolve import "data.missing".' not in bound
            or b'Check the existing binding' not in bound
            or b'--root' in bound or b'--bind' in bound):
        raise AssertionError(bound)
    entry.write_text(original)
    (app / 'data').mkdir()
    reject(root / 'collision', options, b'LYC008:', app / 'data')
print('PASS CH39-ROOTS')
