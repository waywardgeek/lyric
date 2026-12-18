"""Retained Chapter 37 checks: python3 graders/ch37/binding.py /path/to/lyric"""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


program = '''func mark(n: i32) -> i32 {
    println(n)
    return n
}
func pair(x: i32, y: i32) -> i32 {
    return 10 * x + y
}
func store(value: i32, var slot: i32) {
    slot = value
}
value class Number {
    digits: i32
    func Number(self, high: i32, low: i32) {
        self.digits = pair(high, low)
    }
    func add(self, tens: i32, ones: i32) -> i32 {
        return self.digits + pair(tens, ones)
    }
}
func first<X, Y>(x: X, y: Y) -> X {
    return x
}
func digits(x: i32, y: i32) -> gen i32 {
    let values = [x, y]
    for digit in values {
        yield digit
    }
}
func array_pair(x: i32, y: i32) -> [i32] {
    return [x, y]
}
func main() {
    println(pair(y: mark(2), x: mark(1)))
    println(pair(y: pair(y: 4, x: 3), x: 5))
    var items = [7, 8]
    store(slot: items[mark(1)], value: mark(9))
    println(items)
    let number = Number(low: 3, high: 4)
    println(number.add(ones: 1, tens: 2))
    println(pair(6, y: 7))
    println(first(y: true, x: 7))
    for digit in digits(y: mark(2), x: mark(1)) {
        println(digit)
    }
    for digit in array_pair(y: 4, x: 3) {
        println(digit)
    }
}
'''
expected = b'2\n1\n12\n84\n1\n9\n[7, 9]\n64\n67\n7\n2\n1\n1\n2\n3\n4\n'

# Mark the offending label, or the selection invalidated by a later argument.
def pair_call(call):
    return 'func pair(x: i32, y: i32) {}\nfunc main() { ' + call + ' }\n'


stale = """func grow(items: [i32]) -> i32 {
    items.push(3)
    return 9
}
func store(value: i32, var slot: i32) {
    slot = value
}
func main() {
    var items = [7, 8]
    store(slot: @items[1], value: grow(items))
}
"""
rejections = [
    (pair_call('pair(x: 1, @x: 2)'), 302),
    (pair_call('pair(1, @x: 2)'), 302),
    (pair_call('pair(1, @missing: 2)'), 303),
    (stale, 326),
]


def run(*args):
    return subprocess.run(args, capture_output=True, timeout=30)


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory).resolve()
    path = root / 'binding.ly'
    binary = root / 'client'
    path.write_bytes(program.encode())
    build = run(sys.argv[1], path, '-o', binary)
    if build.returncode or build.stdout or build.stderr or not binary.is_file():
        sys.exit(f'expected silent successful compilation; got {build}')
    client = run(binary)
    if client.returncode or client.stderr or client.stdout != expected:
        sys.exit(f'expected {expected!r}; got {client}')
    for source, code in rejections:
        offset = source.index('@')
        line = source.count('\n', 0, offset) + 1
        column = offset - source.rindex('\n', 0, offset)
        path.write_bytes(source.replace('@', '').encode())
        result = run(sys.argv[1], '--emit-c', path)
        prefix = f'{json.dumps(str(path))}:{line}:{column}: error LYC{code}: '
        diagnostic = re.escape(prefix) + rf'[^\n]+ \(byte {offset}\)\n'
        if result.returncode != 1 or result.stdout or not re.fullmatch(diagnostic, result.stderr.decode()):
            sys.exit(f'{source}: expected LYC{code} at byte {offset} and no C; got {result}')
print('Chapter 37: named calls and 4 located rejections passed')
