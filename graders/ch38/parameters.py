"""Retained: python3 graders/ch38/parameters.py /path/to/lyric"""
from pathlib import Path
import subprocess
import sys
import tempfile


# Two live records for one function: default and named override.
count = '''func count(name: [u8], limit: i32 = 3) {
    var i = 1
    while i <= limit {
        println(f"{name}: {i}")
        cooperate()
        i += 1
    }
}
func main() {
    spawn count("A")
    spawn count("B", limit: 5)
}
'''

# The caller changes its original and exits before the queued body runs.
owned = '''value class Ticket {
    n: i32
    func Ticket(self, n: i32) { self.n = n }
    final func done(self) { println("released") }
}
func work(items: [i32], ticket: Ticket) {
    cooperate()
    println(items[0])
    println(ticket.n)
}
func main() {
    var items = [7]
    let ticket = Ticket(42)
    spawn work(copy items, ticket)
    items[0] = 9
    println(items[0])
}
'''


def check(directory, name, source, optimization, expected):
    path = directory / (name + '.ly')
    path.write_text(source, encoding='utf-8')
    program = directory / name
    command = [sys.argv[1], str(path), '--debug', optimization, '-o', str(program)]
    build = subprocess.run(command, capture_output=True, timeout=30)
    if build.returncode or build.stdout or build.stderr or not program.is_file():
        sys.exit(f'{name}: expected silent build and executable; got {build}')
    result = subprocess.run([str(program)], capture_output=True, timeout=10)
    if result.returncode or result.stderr or result.stdout != expected:
        sys.exit(f'{name}: expected exit 0, {expected!r}, no stderr; got {result}')


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory).resolve()
    check(root, 'count', count, '-O0', b'A: 1\nB: 1\nA: 2\nB: 2\nA: 3\nB: 3\nB: 4\nB: 5\n')
    check(root, 'owned', owned, '-O2', b'9\n7\n42\nreleased\n')
print('Chapter 38: parameterized counters and owned arguments passed')
