"""Retained: python3 graders/ch38/cooperate.py /path/to/lyric"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


# Each count resumes inside the loop, not at the beginning of its caller.
counters = '''func count(name: [u8]) {
    var i = 1
    while i <= 3 {
        println(f"{name}: {i}")
        cooperate()
        i += 1
    }
}

func first() { count("A") }
func second() { count("B") }

func main() {
    spawn first()
    spawn second()
}
'''

# A finalizer can queue a suspending helper, but cannot call it synchronously.
hook = '''class Item {
    func Item(self) {}
    final func @retire(self) { ACTION }
}
HELPERS
func main() {
    Item().destroy()
    println("returned")
}
'''
cycle = '''func alpha() { beta() }
func beta() {
    if false { alpha() }
    cooperate()
}'''
queued = '''func pause() {
    cooperate()
    println("resumed")
}'''

# Compile only: even initializing shared in main would introduce a second
# possible writer. Change only the queued helper, declared after the borrower.
sibling = '''var shared: [[i32]]
func pause() { cooperate() }
func main() {
    spawn job()
    if len(shared) > 0 {
        let row = shared[0]
        pause()
        println(@row[0])
    }
}
func job() { change() }
func change() { ACTION }
'''

private_row = '''var shared: [[i32]]
func grow() { shared.push([2]) }
func pause() { cooperate() }
func main() {
    shared = [[1]]
    var private_items = [[1]]
    spawn grow()
    let row = private_items[0]
    pause()
    println(row[0])
    println(len(shared))
}
'''


def execute(path, source, expected):
    path.write_bytes(source.encode())
    for opt, layout in [('-O0', '--aos'), ('-O2', '--soa')]:
        program = path.parent / (path.stem + opt)
        build = subprocess.run([sys.argv[1], str(path), opt, layout, '--debug',
                                '-o', str(program)], capture_output=True, timeout=30)
        if build.returncode or build.stdout or build.stderr or not program.is_file():
            sys.exit(f'{path.name}: expected silent build and executable; got {build}')
        result = subprocess.run([str(program)], capture_output=True, timeout=10)
        if result.returncode or result.stderr or result.stdout != expected:
            sys.exit(f'Expected exit 0, {expected!r}, no stderr; got {result}')


def inspect(path, marked, diagnostic=None):
    # Remove the single marker before compiling. Compare both the 1-based
    # location and the zero-based byte offset, without normalizing stderr.
    prefix, suffix = marked.split('@')
    path.write_bytes((prefix + suffix).encode())
    result = subprocess.run([sys.argv[1], '--emit-c', str(path)],
                            capture_output=True, timeout=30)
    if diagnostic is None:
        if result.returncode or result.stderr or not result.stdout:
            sys.exit(f'{path.name}: expected C and no diagnostic; got {result}')
        return
    line = prefix.count('\n') + 1
    column = len(prefix.rsplit('\n', 1)[-1]) + 1
    offset = len(prefix.encode())
    expected = (f'{json.dumps(str(path))}:{line}:{column}: error '
                f'{diagnostic} (byte {offset})\n').encode()
    if result.returncode != 1 or result.stdout or result.stderr != expected:
        sys.exit(f'Expected exit 1, no C, {expected!r}; got {result}')


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory).resolve()
    execute(root / 'count.ly', counters, b'A: 1\nB: 1\nA: 2\nB: 2\nA: 3\nB: 3\n')
    message = 'LYC343: A final hook cannot suspend: final -> '
    inspect(root / 'direct.ly', hook.replace('ACTION', 'cooperate()').replace('HELPERS', ''),
            message + 'cooperate')
    inspect(root / 'cycle.ly', hook.replace('ACTION', 'alpha()').replace('HELPERS', cycle),
            message + 'alpha -> beta -> cooperate')
    deferred = hook.replace('ACTION', 'spawn pause()').replace('HELPERS', queued)
    execute(root / 'queued.ly', deferred.replace('@', ''), b'returned\nresumed\n')
    inspect(root / 'quiet.ly', sibling.replace('ACTION', ''))
    inspect(root / 'grow.ly', sibling.replace('ACTION', 'shared.push([2])'),
            'LYC326: Borrowed storage may have been invalidated.')
    execute(root / 'private.ly', private_row, b'1\n2\n')
print('Chapter 38: 6 native runs, quiet sibling and 3 exact suspension refusals passed')
