"""Retained Chapter 37 checks: python3 graders/ch37/arguments.py /path/to/lyric"""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def node(kind, text, *children):
    return dict(kind=kind, text=text, children=list(children))


def call(name, *arguments):
    return node('call', None, node('name', name), *arguments)


def named(label, value):
    return node('named-argument', label, value)


# A nested call gets its own positional prefix. Neither call sorts its inputs.
positive = [
    ('f(3, y: 4)', call('f', node('integer', '3'), named('y', node('integer', '4')))),
    ('f(y: g(1, z: 2), x: 3)', call('f',
        named('y', call('g', node('integer', '1'), named('z', node('integer', '2')))),
        named('x', node('integer', '3')))),
]
# Byte offsets are zero-based; columns on these ASCII lines are one-based.
negative = [('f(y: 4, 3)', 8), ('[x: 3]', 2), ('f(x:)', 4)]


defaults = 'func f(x: i32 = 3, const y: i32 = 4) {}'
parameters = node('parameters', None,
    node('parameter', 'x', node('type-name', 'i32'), node('integer', '3')),
    node('parameter', 'y', node('modifier', 'const', node('type-name', 'i32')),
         node('integer', '4')))
file_tree = node('file', None, node('function', None, node('name', 'f'),
                                   parameters, node('block', None)))


def inspect(path, source, mode):
    path.write_bytes(source.encode())
    return subprocess.run([sys.argv[1], mode, str(path)],
                          capture_output=True, timeout=15)


with tempfile.TemporaryDirectory() as directory:
    path = Path(directory).resolve() / 'expression.ly'
    trees = [('--inspect-expression', source, node('expression', None, tree))
             for source, tree in positive]
    trees.append(('--inspect-syntax', defaults, file_tree))
    for mode, source, expected in trees:
        run = inspect(path, source, mode)
        if run.returncode != 0 or run.stderr or json.loads(run.stdout) != expected:
            sys.exit(f'{source}: expected success and exact syntax tree; got {run}')
    errors = [('--inspect-expression', source, offset) for source, offset in negative]
    writable = 'func f(var x: i32 = 3) {}'
    errors.append(('--inspect-syntax', writable, writable.index('=')))
    for mode, source, offset in errors:
        run = inspect(path, source, mode)
        prefix = f'{json.dumps(str(path))}:1:{offset + 1}: error LYC201: '
        diagnostic = re.escape(prefix) + rf'[^\n]+ \(byte {offset}\)\n'
        if run.returncode != 1 or run.stdout or not re.fullmatch(diagnostic, run.stderr.decode()):
            sys.exit(f'{source}: expected LYC201 at byte {offset}; got {run}')
print('Chapter 37: 3 trees and 4 syntax rejections passed')
