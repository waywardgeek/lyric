"""Retained: python3 graders/ch38/spawn.py /path/to/lyric"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile


def node(kind, text, *children):
    return dict(kind=kind, text=text, children=list(children))


def call(name, *inputs):
    return node('call', None, node('name', name), *inputs)


def statement(value):
    return node('expression-statement', None, value)


def run(path, source, operation):
    path.write_bytes(source.encode())
    return subprocess.run([sys.argv[1], operation, str(path)],
                          capture_output=True, timeout=15)


# Compare the entire block: crossing a newline would merge two statements.
trees = [
    ('spawn f(y: g(), x: 1)', [node('spawn', 'spawn', call('f',
        node('named-argument', 'y', call('g')),
        node('named-argument', 'x', node('integer', '1'))))]),
    ('spawn(f())', [statement(call('spawn', call('f')))]),
    ('spawn\nf()', [statement(node('name', 'spawn')), statement(call('f'))]),
]

# Mark the offending token with @. A blanket refusal at spawn must fail.
owned = 'A spawned call needs an owned aggregate. Use copy.'
slot = "A spawned call cannot borrow a caller's slot."
errors = [
    ('items: [i32]', '[1,2]', '@a', owned),
    ('items: [i32]', '[1,2]', 'items: @a', owned),
    ('var items: i32', '3', '@a', slot),
    ('var items: [i32]', '[1,2]', '@a', slot),
]

with tempfile.TemporaryDirectory() as directory:
    path = Path(directory).resolve() / 'spawn.ly'
    for body, statements in trees:
        result = run(path, 'func main() { ' + body + ' }\n', '--inspect-syntax')
        expected = node('file', None, node('function', None, node('name', 'main'),
            node('parameters', None), node('block', None, *statements)))
        if result.returncode or result.stderr or json.loads(result.stdout) != expected:
            sys.exit(f'{body}: expected exact tree; got {result}')
    for formal, initial, argument, message in errors:
        prefix = f'func work({formal}) {{}}\nfunc main() {{\n    var a = {initial}\n'
        line = f'    spawn work({argument})'
        column = line.index('@') + 1
        offset = len(prefix.encode()) + column - 1
        result = run(path, prefix + line.replace('@', '') + '\n}\n', '--emit-c')
        expected = (f'{json.dumps(str(path))}:4:{column}: error LYC306: '
                    f'{message} (byte {offset})\n').encode()
        if result.returncode != 1 or result.stdout or result.stderr != expected:
            sys.exit(f'{formal}, {argument}: expected {expected!r}, no C; got {result}')
    for kind, value in [('i32', '1'), ('Status', 'Status.ok()'),
                        ('Result<unit>', 'Result<unit>.Ok(())')]:
        prefix = f'func work() -> {kind} {{ return {value} }}\nfunc main() {{\n    spawn '
        result = run(path, prefix + 'work()\n}\n', '--emit-c')
        expected = (f'{json.dumps(str(path))}:3:11: error LYC306: '
                    f'A spawned function must return unit. (byte {len(prefix.encode())})\n').encode()
        if result.returncode != 1 or result.stdout or result.stderr != expected:
            sys.exit(f'{kind}: expected {expected!r}, no C; got {result}')
print('Chapter 38: 3 spawn trees, 4 capture and 3 result refusals passed')
