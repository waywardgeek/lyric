"""Disposable Chapter 15 walkthrough; run from the Edition 2 root.

Requires a native Lyric compiler and CC.
No network, installation, or persistent application state is used.
"""
import os
import re
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

if len(sys.argv) != 2:
    raise SystemExit('usage: python3 tools/spin15.py COMPILER')

compiler = [sys.argv[1]]
cc = shlex.split(os.environ.get('CC', 'cc'))
source_text = '''enum TaggedCopy<T> { Ok(value: T); Error }
func demonstrate() {
    var original: TaggedCopy<([u8], bool)> = Ok(("abc", true))
    let saved = original
    original = Error
    match saved {
        Ok((bytes, true)) if false => { println("wrong guard") };
        Ok((bytes, _)) => {
            var changed = copy bytes
            changed[0] = 120u8
            println(changed)
            println(bytes)
        };
        Error => { println("wrong variant") }
    }
    let tagged: i32 | bool = 7
    let number = match tagged {
        selected: i32 => { selected };
        _ => { return }
    }
    assert(number == 7)
    println("typed payload selected")
}
func main() {
    demonstrate()
    println("tagged copies complete")
}
'''
expected = (
    b'xbc\n'
    b'abc\n'
    b'typed payload selected\n'
    b'tagged copies complete\n'
)
# A rejected source is only checked. Its failure is specifically nonexhaustiveness.
rejected_source = '''enum Choice { Yes; No }
func main() {
    let choice = Choice.Yes
    match choice { Yes => { println("yes") } }
}
'''


def run(command):
    return subprocess.run(command, capture_output=True, timeout=30)


print('=== Source ===', flush=True)
print(source_text, flush=True)
with tempfile.TemporaryDirectory(prefix='lyric-spin15-') as directory:
    folder = Path(directory)
    source = folder / 'tagged.ly'
    source.write_text(source_text, encoding='utf-8')
    for label, flags in [
        ('AoS-production', []),
        ('SoA-production', ['--soa']),
        ('AoS-debug', ['--debug']),
        ('SoA-debug', ['--soa', '--debug']),
    ]:
        emitted = run(compiler + ['--emit-c'] + flags + [str(source)])
        if emitted.returncode != 0 or emitted.stderr or not emitted.stdout:
            raise SystemExit(f'{label} emission failed: {emitted}')
        c_source = folder / f'{label}.c'
        binary = folder / label
        c_source.write_bytes(emitted.stdout)
        built = run(cc + ['-std=c11', '-O2', str(c_source), '-o', str(binary)])
        if built.returncode != 0:
            raise SystemExit(f'{label} C compilation failed: {built.stderr!r}')
        result = run([str(binary)])
        if (result.returncode, result.stdout, result.stderr) != (0, expected, b''):
            raise SystemExit(f'{label} unexpected execution: {result}')
        print(f'=== {label} executed C ===', flush=True)
        print(result.stdout.decode(), end='', flush=True)

    invalid = folder / 'nonexhaustive.ly'
    invalid.write_text(rejected_source, encoding='utf-8')
    print('=== Compile-only rejected source ===', flush=True)
    print(rejected_source, flush=True)
    checked = run(compiler + ['--check', str(invalid)])
    diagnostic = (
        re.escape(f'"{invalid}"'.encode())
        + rb':[1-9][0-9]*:[1-9][0-9]*: error LYC304: Match must cover every possible value; '
        + rb'guarded arms do not establish coverage\. \(byte [0-9]+\)\n'
    )
    if (checked.returncode != 1 or checked.stdout
            or not re.fullmatch(diagnostic, checked.stderr)):
        raise SystemExit(f'Expected nonexhaustive-match rejection: {checked}')
    print(checked.stderr.decode(), end='', flush=True)
    print('Nonexhaustive match rejected; program was not executed.', flush=True)
print('Temporary source, C, and executables removed.', flush=True)
