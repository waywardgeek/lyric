"""Retained: python3 graders/ch38/channels.py /path/to/lyric"""
from pathlib import Path
import subprocess
import sys
import tempfile


# Park the reader first. Sending the old array leaves the caller empty.
receive = '''alias std.fibers as fibers
func reader(c: fibers.Channel<[i32]>) {
    match c.receive() {
        Message(values) => { println(values[0]) }
        Closed => { println("unexpected") }
    }
}
func main() {
    let c = fibers.Channel<[i32]>()
    spawn reader(c)
    cooperate()
    var items = [7, 8]
    println(c.send(replace(items, [])))
    println(len(items))
    c.close()
}
'''


# Close twice before either sender resumes. Only the matched send succeeds.
send = '''alias std.fibers as fibers
func offer(c: fibers.Channel<i32>, n: i32) {
    println(c.send(n))
}
func main() {
    let c = fibers.Channel<i32>()
    spawn offer(c, 7)
    spawn offer(c, 8)
    cooperate()
    match c.receive() {
        Message(n) => { println(n) }
        Closed => { println("unexpected") }
    }
    c.close()
    c.close()
}
'''


# Free one slot for 3, then close before 3 resumes. Offer 4 never enters.
ring = '''alias std.fibers as fibers
func offer(c: fibers.Channel<i32>, n: i32) {
    println(c.send(n))
}
func take(c: fibers.Channel<i32>) {
    match c.receive() {
        Message(n) => { println(n) }
        Closed => { println("closed") }
    }
}
func main() {
    let c = fibers.Channel<i32>(2u64)
    println(c.send(1))
    println(c.send(2))
    spawn offer(c, 3)
    spawn offer(c, 4)
    cooperate()
    take(c)
    c.close()
    c.close()
    take(c)
    take(c)
    take(c)
}
'''


# Truncating the copy must leave the transferred payload alive until its last use.
own = '''value class Ticket {
    func Ticket(self) {}
    final func done(self) { println("released") }
}
enum Item { Empty; Full(nums: [i32], ticket: Ticket) }
func main() {
    var a = [Item.Full([7], Ticket())]
    a.reserve(32)
    var b = copy a
    let old = replace(a[0], Item.Empty)
    b.truncate(0)
    match old {
        Full(nums, ticket) => { println(nums[0]) }
        Empty => { println("wrong") }
    }
}
'''


# With only a waiting receiver, even an unchecked build must report deadlock.
block = '''alias std.fibers as fibers
func main() {
    let c = fibers.Channel<i32>()
    println(c.receive())
}
'''


def check(directory, flags, name, source, expected):
    path = directory / (name + '.ly')
    path.write_text(source, encoding='utf-8')
    program = directory / name
    command = [sys.argv[1], str(path), *flags, '-o', str(program)]
    build = subprocess.run(command, capture_output=True, timeout=30)
    if build.returncode or build.stdout or build.stderr or not program.is_file():
        sys.exit(f'{name} {flags}: expected silent build and executable; got {build}')
    result = subprocess.run([str(program)], capture_output=True, timeout=10)
    if name == 'block':
        site = b':2:6: runtime error LYR018: deadlock'
        if result.returncode != 1 or result.stdout or site not in result.stderr:
            sys.exit(f'{name} {flags}: expected exit 1 and deadlock at main; got {result}')
    elif result.returncode or result.stderr or result.stdout != expected:
        sys.exit(f'{name} {flags}: expected exit 0, {expected!r}, no stderr; got {result}')


for flags in [('--debug', '--aos', '-O0'), ('--unsafe', '--soa', '-O2')]:
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory).resolve()
        check(root, flags, 'receive', receive, b'true\n0\n7\n')
        check(root, flags, 'send', send, b'7\ntrue\nfalse\n')
        check(root, flags, 'ring', ring, b'true\ntrue\n1\n2\n3\nclosed\ntrue\nfalse\n')
        check(root, flags, 'own', own, b'7\nreleased\n')
        check(root, flags, 'block', block, b'')
print('Chapter 38: rendezvous, buffered FIFO, enum ownership and deadlock passed in both layouts')
