#!/usr/bin/env python3
"""Check the boundary between borrowing storage and storing a borrow."""
import sys
from tuples import main

CASES = [
    ('borrow-struct-parameter', '''struct Point { x:i32 }
struct Row { point:Point; values:[i32] }
func update(row:Row) {
    row.point.x=9
    row.values[0]=8
}
func main() {
    var row=Row { point:Point { x:1 }, values:[2] }
    let saved=copy row
    update(row)
    assert(row.point.x==9 && row.values[0]==8)
    assert(saved.point.x==1 && saved.values[0]==2)
    print("ok")
}
''', b'ok'),
]

# No construction or escape is necessary: the declaration itself is illegal.
NEGATIVE_CASES = [
    ('stored-ref-' + name, 'struct Holder { slot:' + annotation + ' }\nfunc main() {}\n', 'LYC343')
    for name, annotation in [
        ('scalar', 'ref i32'),
        ('readonly', 'const ref i32'),
        ('array', 'ref [u8]'),
        ('recursive', 'ref Holder'),
        ('tuple', '(i32, ref i32)'),
        ('element', '[ref i32]'),
        ('default', 'ref i32=7'),
    ]
]

if __name__ == '__main__':
    sys.exit(main(CASES, NEGATIVE_CASES, 'struct-storage'))
