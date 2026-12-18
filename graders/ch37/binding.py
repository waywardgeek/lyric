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
func choose<T>(value: T = 0) -> T { return value }
func pick<T>(count: i32 = 3, value: T) -> T {
    println(count)
    return value
}
func first<X, Y>(x: X, y: Y) -> X {
    return x
}
struct Point {
    x: i32 = 0
    y: i32 = 0
}
func total(n: i32 = -1, p: Point = Point(1, y: 2)) -> i32 {
    return n + p.x + p.y
}
struct Triple {
    a: i32 = mark(1)
    b: i32 = mark(2)
    c: i32 = mark(3)
}
func show(point: Point) {
    println(pair(point.x, point.y))
}
func digits(x: i32 = 5, y: i32 = 6) -> gen i32 {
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
    println(choose<i64>())
    println(choose(42))
    println(pick(value: true))
    println(total())
    println(total(p: Point(3, 4)))
    show(Point())
    show(Point(3, 4))
    show(Point(3, y: 4))
    show(Point(y: 4, x: 3))
    show(Point(y: 4))
    let left = Triple(b: mark(8))
    let right = Triple(b: mark(9))
    println(left.a * 100 + left.b * 10 + left.c)
    println(right.a * 100 + right.b * 10 + right.c)
    for digit in digits(y: mark(2), x: mark(1)) {
        println(digit)
    }
    for digit in digits() {
        println(digit)
    }
    for digit in digits(y: 8) {
        println(digit)
    }
    for digit in array_pair(y: 4, x: 3) {
        println(digit)
    }
}
'''
expected = b'2\n1\n12\n84\n1\n9\n[7, 9]\n64\n67\n7\n0\n42\n3\ntrue\n2\n6\n0\n34\n34\n34\n4\n8\n1\n3\n9\n1\n3\n183\n193\n2\n1\n1\n2\n5\n6\n5\n8\n3\n4\n'

# Mark the offending label, or the selection invalidated by a later argument.
def pair_call(call):
    return 'func pair(x: i32, y: i32) {}\nfunc main() { ' + call + ' }\n'


def point_call(call):
    return 'struct Point { x: i32; y: i32 }\nfunc main() { let p = ' + call + ' }\n'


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
uninferred = """func choose<T>(value: T = 0) -> T { return value }
func main() { println(@choose()) }
"""
rejections = [
    (uninferred, 303),
    (pair_call('pair(x: 1, @x: 2)'), 302),
    (pair_call('pair(1, @x: 2)'), 302),
    (pair_call('pair(1, @missing: 2)'), 303),
    (point_call('Point(1, @x: 2)'), 302),
    (point_call('Point(y: 1, @y: 2)'), 302),
    (point_call('Point(1, @z: 2)'), 329),
    (point_call('@Point(y: 2)'), 304),
    (point_call('Point(1, 2, @3)'), 303),
    (stale, 326),
    # Even an overridden default must not hide a direct or implicit call.
    ('''func compute() -> i32 { return 7 }
func use_number(n: i32 = @compute()) {}
func main() { use_number(1) }
''', 306),
    ('''func compute() -> i32 { return 7 }
struct Row { n: i32 = compute() }
func use_row(row: Row = @Row()) {}
func main() { use_row(Row(1)) }
''', 306),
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
        if source == uninferred and b'infer' not in result.stderr.lower():
            sys.exit(f'expected missing type inference, not a value-count error: {result}')
        prefix = f'{json.dumps(str(path))}:{line}:{column}: error LYC{code}: '
        diagnostic = re.escape(prefix) + rf'[^\n]+ \(byte {offset}\)\n'
        if result.returncode != 1 or result.stdout or not re.fullmatch(diagnostic, result.stderr.decode()):
            sys.exit(f'{source}: expected LYC{code} at byte {offset} and no C; got {result}')

# Only Common declares the default. The next literal belongs to the caller.
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory).resolve()
    (root / 'common').mkdir()
    (root / 'display').mkdir()
    driver = root / 'main.ly'
    contract = root / 'common/window.ly'
    body = root / 'display/show.ly'
    binary = root / 'client'
    driver.write_text("""package demo
import "common"
import "display"
func main() {
    let window = Window()
    window.show()
    println("from caller")
}
""", encoding="utf-8")
    contract.write_text("""package demo
value class Window {
    func Window(self) {}
    func show(self, const title: [u8] = "from Common")
}
""", encoding="utf-8")
    body.write_text("""package demo
import "common"
func Window.show(self, const title: [u8]) {
    println(title)
}
""", encoding="utf-8")
    build = run(sys.argv[1], driver, '-o', binary)
    if build.returncode or build.stdout or build.stderr or not binary.is_file():
        sys.exit(f'separate declaration failed: {build}')
    client = run(binary)
    if client.returncode or client.stderr or client.stdout != b'from Common\nfrom caller\n':
        sys.exit(f'wrong source for default or caller: {client}')

    # Do not let a missing input mask an illegal implementation default.
    driver.write_text(driver.read_text().replace('window.show()', 'window.show("explicit")'))
    default = ' = "from Common"'
    text = body.read_text().replace('title: [u8]', 'title: [u8]' + default)
    body.write_text(text)
    offset = text.index('func Window.show')
    prefix = f'{json.dumps(str(body))}:3:1: error LYC342: '
    diagnostic = re.escape(prefix) + rf'[^\n]+ \(byte {offset}\)\n'
    for case in ('repeated', 'implementation only'):
        if case == 'implementation only':
            contract.write_text(contract.read_text().replace(default, ''))
        result = run(sys.argv[1], '--emit-c', driver)
        if result.returncode != 1 or result.stdout or not re.fullmatch(diagnostic, result.stderr.decode()):
            sys.exit(f'{case}: expected LYC342 on the implementation and no C; got {result}')
print(f'Chapter 37: calls, structs, separate declarations and {len(rejections) + 2} located rejections passed')
